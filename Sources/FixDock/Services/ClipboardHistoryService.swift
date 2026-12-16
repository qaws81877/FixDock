// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import Combine

/// The clipboard history.
///
/// It runs its own poll on the shared pasteboard lane. FixDock's own writes
/// are left out two ways: the source mark every FixDock writer sets, and the
/// change count every writer reports through
/// `URLCleanerService.ignoreChanges(upTo:)`, which forwards here. The second
/// also covers `TransientPaste`, whose paste and restore carry no mark. Both
/// reports are enqueued on main from inside the writer's lane job, so they
/// run before the completion of any history read queued after that write.
final class ClipboardHistoryService: ObservableObject {
    static let shared = ClipboardHistoryService()

    /// True while the poll runs: installed, switched on, and the file read.
    @Published private(set) var isRecording = false

    @Published private(set) var pasteTargetName: String?

    /// The window's line after a delete or an undo; it clears itself.
    @Published private(set) var removalNotice: ClipboardHistoryRemovalNotice?

    /// Text in images: consented to, switched on, and the history recording.
    @Published private(set) var readsImageText = false

    /// Keep formatting: consented to, switched on, and the history recording.
    @Published private(set) var keepsFormatting = false

    /// Add new screenshots: whether the screenshot folder is watched, or why not.
    @Published private(set) var screenshotFolderState = ClipboardHistoryScreenshotFolderState.off

    /// Temporary history is on: the history and its pins stay on disk as they
    /// are, out of sight, and new copies go to temporary history until it ends.
    @Published private(set) var isTemporary = false

    var entries: [ClipboardHistoryEntry] { store.entries }
    var imageLocator: ClipboardImageLocator? { store.imageLocator }
    var storeProblem: ClipboardHistoryStoreProblem? { store.problem }
    var storeProblemItemURL: URL? { store.problemItemURL }

    /// What a Clear confirmation counts: only these go when it is confirmed.
    /// An entry open in the editor is not among them.
    var unpinnedSnapshot: [UUID: Date] {
        let editing = editingIDs
        return Dictionary(uniqueKeysWithValues: entries.filter { !$0.isPinned && !editing.contains($0.id) }
            .map { ($0.id, $0.copiedAt) })
    }

    /// Entries open in an editor; none of them can be deleted meanwhile.
    var editingIDs: Set<UUID> { Set(editors.keys).union(imageEditors.keys) }

    /// The service that exists, if any, so a FixDock write or quitting never
    /// creates it.
    private static var live: ClipboardHistoryService?
    private static let pasteboardTimeout: TimeInterval = 5
    private static let urlType = NSPasteboard.PasteboardType("public.url")
    private static let gifType = NSPasteboard.PasteboardType("com.compuserve.gif")

    private let historyStore: ClipboardHistoryStore
    /// Set while temporary history is on.
    private var temporaryStore: ClipboardHistoryStore?
    /// The one everything reads and writes: temporary history while it is
    /// on, so the history's file is not written meanwhile.
    private var store: ClipboardHistoryStore { temporaryStore ?? historyStore }
    private var window: ClipboardHistoryWindow?
    /// The last change count accounted for: this service's reads and every
    /// FixDock write reported through `ownWriteSettled`.
    private var lastChangeCount = 0
    private var captureState = ClipboardHistoryCaptureState()
    private var timer: Timer?
    /// Entries age out with nothing new copied, so retention also runs on
    /// its own clock.
    private var retentionTimer: Timer?
    /// At most one write queued or running, even after its caller timed out,
    /// so a stuck provider cannot pile up choices.
    private var writeInFlight = false
    private var pasteTarget: NSRunningApplication? {
        didSet { pasteTargetName = pasteTarget.map { $0.localizedName ?? $0.bundleIdentifier ?? "" } }
    }
    private var index = ClipboardHistoryIndex()
    private var resultsCache: (query: String, filter: ClipboardHistoryFilter, revision: Int,
                               items: [ClipboardHistoryItem])?
    private let mediaQueue = DispatchQueue(label: "io.github.qaws81877.fixdock.clipboard-history.media",
                                           qos: .utility)
    private var imageTextQueue = ClipboardImageTextQueue()
    private var screenshotFolderWatch: ClipboardHistoryFolderWatch?
    /// One editor window per entry being edited, until it closes.
    private var editors: [UUID: TextEditingWindow] = [:]
    /// One screenshot editor per picture entry being edited, until it closes.
    private var imageEditors: [UUID: ScreenshotEditorController] = [:]
    /// Text in images is read here, off the main thread, one picture at a
    /// time (`ClipboardImageTextQueue.limit`).
    private let imageTextReader = DispatchQueue(label: "io.github.qaws81877.fixdock.clipboard-history.image-text",
                                                qos: .utility)

    /// A launch keeps temporary history on and deletes nothing: only
    /// `endTemporary`, after the owner confirmed it, does.
    private init() {
        let container = PrivateFileStore.containerURL
        historyStore = ClipboardHistoryStore(fileURL: ClipboardHistoryGeneration.history.fileURL(in: container))
        if ClipboardHistoryTemporaryMode.isOn(in: container) {
            temporaryStore = ClipboardHistoryStore(fileURL: ClipboardHistoryGeneration.temporary.fileURL(in: container),
                                                   generation: .temporary)
            isTemporary = true
        }
        Self.live = self
    }

    // MARK: Binding, funnel, quit

    func syncWithPreferences() {
        let hotkeys = HotkeyManager.shared
        if AppFeature.clipboardHistory.isAvailable,
           UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryEnabled) {
            hotkeys.actions[.clipboardHistory] = { [weak self] in self?.shortcutPressed() }
            // An unreadable file leaves nothing to record into; the window
            // and Settings say why.
            if store.problem == nil { start() } else { stop() }
        } else {
            hotkeys.actions[.clipboardHistory] = nil
            stop()
            hideWindow()
        }
        hotkeys.sync()
        syncImageText()
        syncScreenshotFolder()
        syncFormatting()
        syncLinkPreview()
    }

    /// Main thread. Raises the live service's watermark past a FixDock write.
    static func ownWriteSettled(upTo changeCount: Int) {
        guard let live else { return }
        live.lastChangeCount = max(live.lastChangeCount, changeCount)
    }

    /// Quitting ends the undo, so the save that lands now also sweeps the
    /// images of what was deleted.
    static func flushIfLoaded() {
        live?.store.endUndo()
        live?.store.flush()
    }

    static func ownCopy(_ copy: ClipboardHistoryOwnCopy) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let live, live.isRecording, let own = Bundle.main.bundleIdentifier,
              !ClipboardIgnoredApps.shared.apps.contains(own) else { return }
        let observedAt = Date()
        switch copy {
        case .text(let raw):
            guard let text = ClipboardHistoryCapturePolicy.recordedText(plain: raw, webURL: nil,
                                                                        cleanLink: cleanerRule) else { return }
            live.record(.text(text), source: own, observedAt: observedAt)
        case .png(let bytes), .gif(let bytes):
            guard live.recordsMedia, bytes.count <= ClipboardImagePayload.maxBytes else { return }
            live.recordImage(bytes, source: own, observedAt: observedAt)
        }
    }

    // MARK: Entries

    /// Ranked for the window. SwiftUI asks many times per render, so the last
    /// result is reused until the query, the filter or the history changes.
    func results(matching query: String, filter: ClipboardHistoryFilter) -> [ClipboardHistoryItem] {
        let revision = store.revision
        if let cache = resultsCache, cache.query == query, cache.filter == filter, cache.revision == revision {
            return cache.items
        }
        let entries = entries
        if entries.isEmpty { index.clear() }
        let items = index.results(entries, query: query, filter: filter, stamp: revision)
            .compactMap { position -> ClipboardHistoryItem? in
                guard entries.indices.contains(position) else { return nil }
                let entry = entries[position]
                return ClipboardHistoryItem(entry: entry, kind: index.kind(of: entry))
            }
        resultsCache = (query, filter, revision, items)
        return items
    }

    /// The entries with these ids still in the history, in this order.
    func items(_ ids: [UUID]) -> [ClipboardHistoryItem] {
        let wanted = Set(ids)
        var byID: [UUID: ClipboardHistoryEntry] = [:]
        for entry in entries where wanted.contains(entry.id) { byID[entry.id] = entry }
        return ids.compactMap { id in
            byID[id].map { ClipboardHistoryItem(entry: $0, kind: index.kind(of: $0)) }
        }
    }

    func perform(_ action: ClipboardHistoryAction, on item: ClipboardHistoryItem) {
        switch action {
        case .paste: choose(item.entry, .paste)
        case .pasteFormatted: pasteFormatted(item.entry)
        case .copyOnly: choose(item.entry, .copyOnly)
        case .edit: edit(item.entry)
        case .editColor:
            guard let current = entries.first(where: { $0.id == item.id }), case .text(let text) = current.content
            else { return NSSound.beep() }
            editColor(text: text)
        case .swapLayout:
            guard case .text(let text) = item.entry.content else { return }
            choose(item.entry, .paste, writing: .text(HangulTwoSet.swappedLayout(text)))
        case .togglePin: togglePin(item.entry)
        case .namePin: window?.model.beginNaming(item.id)
        case .movePinUp: movePin(item.id, step: -1)
        case .movePinDown: movePin(item.id, step: 1)
        case .showInFinder: showInFinder(item.entry)
        case .delete: remove(item.entry)
        }
    }

    /// Several entries at once, in the order they were picked.
    func perform(_ action: ClipboardHistoryAction, onSeveral items: [ClipboardHistoryItem]) {
        let entries = items.map(\.entry)
        switch action {
        case .paste: chooseSeveral(entries, .paste)
        case .copyOnly: chooseSeveral(entries, .copyOnly)
        case .togglePin: togglePins(entries)
        case .delete: remove(Set(entries.map(\.id)))
        case .pasteFormatted, .edit, .editColor, .swapLayout, .namePin, .movePinUp, .movePinDown, .showInFinder:
            return
        }
    }

    /// An empty name takes the pin's name away. False when it is no longer a
    /// pin or the pins would not fit the file.
    @discardableResult
    func setPinName(_ name: String, for id: UUID) -> Bool {
        var named = false
        mutate { named = $0.setPinName(name, id: id) }
        if !named { NSSound.beep() }
        return named
    }

    /// Drag: the pin takes `target`'s place.
    func movePin(_ id: UUID, to target: UUID) {
        var moved = false
        mutate { moved = $0.movePin(id, to: target) }
        if !moved { NSSound.beep() }
    }

    /// Option-Command-Up or Down: one place among the pins.
    private func movePin(_ id: UUID, step: Int) {
        var moved = false
        mutate { records in
            guard let target = records.neighbourPin(of: id, step: step) else { return }
            moved = records.movePin(id, to: target)
        }
        if !moved { NSSound.beep() }
    }

    private func togglePin(_ entry: ClipboardHistoryEntry) {
        let pinned = entries.first { $0.id == entry.id }?.isPinned ?? entry.isPinned
        let now = Date()
        var fits = true
        mutate { fits = $0.setPinned(!pinned, id: entry.id, now: now) }
        if !fits { NSSound.beep() }
    }

    /// All pinned when any of them was not, else all unpinned. Each keeps its
    /// order among the others. Pins that no longer fit are left out and the
    /// window says how many.
    private func togglePins(_ picked: [ClipboardHistoryEntry]) {
        let ids = Set(picked.map(\.id))
        let current = entries.filter { ids.contains($0.id) }
        let pin = current.contains { !$0.isPinned }
        let now = Date()
        var refused = 0
        mutate { records in
            // Last first: a new pin goes on top.
            for (offset, entry) in current.enumerated().reversed() where entry.isPinned != pin {
                if !records.setPinned(pin, id: entry.id, now: Self.stepped(now, offset)) { refused += 1 }
            }
        }
        if refused > 0 {
            NSSound.beep()
            notify(.pinsLeftOut(count: refused))
        }
    }

    /// A millisecond apart per entry, so entries changed together keep a
    /// strict order by date, which an undo sorts them back by.
    private static func stepped(_ now: Date, _ offset: Int) -> Date {
        now.addingTimeInterval(-Double(offset) / 1_000)
    }

    private func remove(_ entry: ClipboardHistoryEntry) {
        remove([entry.id])
    }

    /// One undoable step, however many entries it takes. Refused whole while
    /// any of them is open in the editor.
    func remove(_ ids: Set<UUID>) {
        guard ids.isDisjoint(with: editingIDs) else {
            NSSound.beep()
            notify(.beingEdited)
            return
        }
        objectWillChange.send()
        let count = store.remove(ids)
        if count > 0 { notify(.removed(count: count)) }
    }

    var canUndoRemoval: Bool { store.canUndoRemoval }

    /// Command-Z or the notice's Undo button, while the window is open.
    /// Returns the entries put back.
    @discardableResult
    func undoRemoval() -> [UUID] {
        objectWillChange.send()
        switch store.undoRemoval() {
        case .restored(let ids):
            notify(.restored(count: ids.count))
            scheduleImageText()
            return ids
        case .pinsFull:
            NSSound.beep()
            notify(.pinsFull)
        case .nothing:
            NSSound.beep()
        }
        return []
    }

    private var noticeGeneration = 0

    private func notify(_ notice: ClipboardHistoryRemovalNotice) {
        removalNotice = notice
        noticeGeneration &+= 1
        let generation = noticeGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + notice.duration) { [weak self] in
            guard let self, self.noticeGeneration == generation else { return }
            self.removalNotice = nil
        }
    }

    // MARK: Text in images

    static var imageTextGranted: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: DefaultsKey.clipboardHistoryImageText)
            && defaults.object(forKey: DefaultsKey.clipboardHistoryImageTextConsentAt) is Date
    }

    /// Reads while the option is granted and the history records; with the
    /// option off, no text read from a picture stays in the history.
    func syncImageText() {
        let granted = Self.imageTextGranted
        let reads = granted && isRecording
        if readsImageText != reads { readsImageText = reads }
        if !reads { imageTextQueue.cancelAll() }
        if !granted, entries.contains(where: { $0.imageText != nil }) {
            mutate { $0.clearImageText() }
        }
        if reads { scheduleImageText() }
    }

    /// The text read from this picture goes on the clipboard; the window
    /// stays open and the entry keeps its place.
    func copyImageText(of entry: ClipboardHistoryEntry) {
        guard let text = entries.first(where: { $0.id == entry.id })?.imageText?.text else { return NSSound.beep() }
        write([.text(text)]) { [weak self] outcome in
            guard case .written = outcome else { return NSSound.beep() }
            self?.notify(.imageTextCopied)
        }
    }

    /// After the image writes queued so far, so a picture just recorded is
    /// on disk before it is read.
    private func scheduleImageText() {
        guard readsImageText else { return }
        store.afterQueuedImageWrites { [weak self] in self?.readNextImages() }
    }

    private func readNextImages() {
        guard readsImageText, let locator = store.imageLocator else { return }
        let refs = imageTextQueue.next(from: entries)
        guard !refs.isEmpty else { return }
        let generation = imageTextQueue.generation
        let languages = ScreenshotRecognition.preferredLanguages(for: L10n.shared.language)
        for ref in refs {
            imageTextReader.async { [weak self] in
                let reading = autoreleasepool { () -> ClipboardImageText in
                    guard let bytes = locator.verifiedBytes(ref.name),
                          let image = ScreenshotRecognition.recognitionImage(from: bytes) else { return .failed }
                    return .recognized(clipping: ScreenshotRecognition.readMixedText(image, languages: languages))
                }
                DispatchQueue.main.async {
                    guard let self, self.imageTextQueue.finish(ref.name, generation: generation) else { return }
                    self.mutate { $0.setImageText(reading, for: ref.name) }
                    self.readNextImages()
                }
            }
        }
    }

    // MARK: Formatting

    static var formattingGranted: Bool {
        ConsentToggle.isGranted(key: DefaultsKey.clipboardHistoryFormatting,
                                consentKey: DefaultsKey.clipboardHistoryFormattingConsentAt)
    }

    /// New copies keep their formatting while the option is granted and the
    /// history records. Turning it off keeps what was kept: it goes with its
    /// entry.
    func syncFormatting() {
        let keeps = Self.formattingGranted && isRecording
        if keepsFormatting != keeps { keepsFormatting = keeps }
    }

    /// The text with the RTF and HTML it was copied with, pasted as Return
    /// pastes. Beeps for a text without formatting.
    private func pasteFormatted(_ entry: ClipboardHistoryEntry) {
        guard let current = entries.first(where: { $0.id == entry.id }), let formatting = current.formatting
        else { return NSSound.beep() }
        choose(current, .paste, formatting: formatting)
    }

    // MARK: Link previews

    static var linkPreviewGranted: Bool {
        ConsentToggle.isGranted(key: DefaultsKey.clipboardHistoryLinkPreview,
                                consentKey: DefaultsKey.clipboardHistoryLinkPreviewConsentAt)
    }

    /// Made while the option is granted and the history records, dropped
    /// otherwise: while it is off no session exists and nothing is fetched.
    /// Previews already kept stay with their entries.
    private(set) var linkPreviewFetcher: LinkPreviewFetcher?
    private var linkPreviewsInFlight: Set<UUID> = []

    func syncLinkPreview() {
        let fetches = Self.linkPreviewGranted && isRecording
        if fetches, linkPreviewFetcher == nil {
            linkPreviewFetcher = LinkPreviewFetcher()
        } else if !fetches, let fetcher = linkPreviewFetcher {
            fetcher.invalidate()
            linkPreviewFetcher = nil
            linkPreviewsInFlight.removeAll()
        }
    }

    /// A link just recorded, once: an entry that has a preview (an empty one
    /// too) or a fetch under way is left alone.
    private func fetchLinkPreview(for text: String) {
        guard let fetcher = linkPreviewFetcher, ClipboardHistoryClassifier.kind(ofText: text) == .link,
              let url = LinkPreviewPolicy.url(forLink: text),
              let entry = entries.first(where: { $0.text == text }), entry.linkPreview == nil,
              linkPreviewsInFlight.insert(entry.id).inserted else { return }
        let id = entry.id
        fetcher.fetch(url) { [weak self, weak fetcher] preview in
            guard let self, let fetcher, self.linkPreviewFetcher === fetcher else { return }
            self.linkPreviewsInFlight.remove(id)
            guard let preview else { return }
            self.mutate { $0.setLinkPreview(preview, for: id, link: text) }
        }
    }

    // MARK: Screenshot folder

    /// Shown as the source of a collected screenshot: the Screenshot app.
    private static let screenshotSource = "com.apple.screenshot.launcher"

    static var screenshotFolderGranted: Bool {
        ConsentToggle.isGranted(key: DefaultsKey.clipboardHistoryScreenshotFolder,
                                consentKey: DefaultsKey.clipboardHistoryScreenshotFolderConsentAt)
    }

    /// Watches while the option is granted and the history records. Each
    /// call also picks up a folder newly chosen in the Screenshot app, or
    /// access granted since the last try.
    func syncScreenshotFolder() {
        guard Self.screenshotFolderGranted, isRecording else {
            screenshotFolderWatch?.cancel()
            screenshotFolderWatch = nil
            if screenshotFolderState != .off { screenshotFolderState = .off }
            return
        }
        let folder = ClipboardHistoryScreenshotFolder.current()
        if let watch = screenshotFolderWatch, watch.folder == folder { return }
        screenshotFolderWatch?.cancel()
        let watch = ClipboardHistoryFolderWatch(folder: folder) { [weak self] payload in
            self?.collectScreenshot(payload)
        }
        screenshotFolderWatch = watch
        watch.start { [weak self, weak watch] state in
            guard let self, let watch, self.screenshotFolderWatch === watch else { return }
            self.screenshotFolderState = state
            // Only a running watch is kept; the next sync tries again.
            if case .on = state { return }
            watch.cancel()
            self.screenshotFolderWatch = nil
        }
    }

    /// A new screenshot goes in as a copied picture would, unless the
    /// history already holds this picture (a FixDock capture copies its
    /// picture before or while it saves the file), which is left as it is.
    private func collectScreenshot(_ payload: ClipboardImagePayload) {
        guard isRecording, recordsMedia, Self.screenshotFolderGranted,
              !ClipboardIgnoredApps.shared.apps.contains(Self.screenshotSource),
              !entries.contains(where: { $0.blobNames.contains(payload.ref.name) }) else { return }
        record(.image(payload), source: Self.screenshotSource, observedAt: Date())
    }

    /// Returns how many entries went.
    @discardableResult
    func applyRetention() -> Int {
        let policy = retentionPolicy
        let now = Date()
        var removed = 0
        mutate { records in
            let before = records.entries.count
            records.applyRetention(policy, now: now)
            removed = before - records.entries.count
        }
        return removed
    }

    /// What `policy` would delete now, counted by the cleanup's own pass; nil
    /// while the history cannot be read, so nothing can be counted.
    func retentionLoss(under policy: ClipboardHistoryRetentionPolicy) -> ClipboardHistoryRetentionLoss? {
        guard case .ready(let records) = store.state else { return nil }
        return records.retentionLoss(policy, now: Date())
    }

    /// An entry open in the editor stays, whatever was confirmed. Not while
    /// temporary history is on: ending it is how that is emptied.
    func clearUnpinned(confirmed: [UUID: Date]) {
        guard !isTemporary else { return NSSound.beep() }
        let editing = editingIDs
        mutate { $0.clearUnpinned(confirmed: confirmed.filter { !editing.contains($0.key) }) }
    }

    // MARK: Temporary history

    enum TemporarySwitch: Equatable {
        case switched
        /// An entry is open in an editor, whose save would land in the other
        /// history, or Text Snippets settings are open; `closeEditors()` first.
        case editorsOpen
        /// Nothing changed: temporary history could not be read or written.
        case failed
    }

    /// What ending temporary history deletes; nil while it is off.
    var temporaryCounts: (entries: Int, pins: Int)? {
        guard isTemporary else { return nil }
        let entries = entries
        return (entries.count, entries.filter(\.isPinned).count)
    }

    /// What keeps a switch waiting: an editor opened from the history, or
    /// the Text Snippets page of Settings on screen.
    var isSwitchBlocked: Bool { !editingIDs.isEmpty || snippetSettingsWindow != nil }

    private var snippetSettingsWindow: NSWindow? {
        guard case .feature(let page) = SettingsNavigator.shared.destination, page.feature == .textSnippets
        else { return nil }
        return NSApp.windows.first { $0 is SettingsWindow && $0.isVisible }
    }

    /// The history's last change lands first; its file is not written again
    /// until temporary history ends.
    func beginTemporary() -> TemporarySwitch {
        guard !isTemporary else { return .switched }
        guard !isSwitchBlocked else { return .editorsOpen }
        let container = PrivateFileStore.containerURL
        historyStore.endUndo()
        historyStore.flush()
        let temporary = ClipboardHistoryStore(fileURL: ClipboardHistoryGeneration.temporary.fileURL(in: container),
                                              generation: .temporary)
        guard temporary.problem == nil, ClipboardHistoryTemporaryMode.set(true, in: container) else {
            NSSound.beep()
            return .failed
        }
        switchStore(to: temporary)
        return .switched
    }

    /// After the owner confirmed it: temporary history's entries, pins and
    /// pictures go (`ClipboardHistoryStore.discardTemporary`, which refuses
    /// unless it is sure what goes) and the history comes back as it was.
    func endTemporary() -> TemporarySwitch {
        guard let temporaryStore else { return .switched }
        guard !isSwitchBlocked else { return .editorsOpen }
        guard case .discarded = temporaryStore.discardTemporary() else {
            NSSound.beep()
            return .failed
        }
        // Not written means on after a relaunch, with nothing in it.
        _ = ClipboardHistoryTemporaryMode.set(false, in: PrivateFileStore.containerURL)
        switchStore(to: nil)
        return .switched
    }

    /// "Close and switch": Settings showing Text Snippets close, and each
    /// editor opened from the history closes as its own Close would, so a
    /// changed text still asks first. A picture with unsaved changes comes
    /// forward instead, for its owner to keep or drop. The switch waits
    /// until none is left open.
    func closeEditors() {
        snippetSettingsWindow?.performClose(nil)
        for editor in editors.values { editor.panel.performClose(nil) }
        for editor in imageEditors.values {
            if editor.model.isDirty { editor.bringToFront() } else { editor.closeWithoutAsking() }
        }
    }

    private func switchStore(to temporary: ClipboardHistoryStore?) {
        objectWillChange.send()
        temporaryStore = temporary
        isTemporary = temporary != nil
        index.clear()
        resultsCache = nil
        imageTextQueue.cancelAll()
        noticeGeneration &+= 1
        removalNotice = nil
        syncWithPreferences()
    }

    private func mutate(_ change: (inout ClipboardHistoryRecords) -> Void) {
        objectWillChange.send()
        store.mutate(change)
    }

    private var join: ClipboardHistoryJoin {
        let defaults = UserDefaults.standard
        return ClipboardHistoryJoin(
            storedSeparator: defaults.string(forKey: DefaultsKey.clipboardHistoryJoinSeparator),
            custom: defaults.string(forKey: DefaultsKey.clipboardHistoryJoinCustom),
            customOnOwnLine: defaults.bool(forKey: DefaultsKey.clipboardHistoryJoinCustomOwnLine),
            trimsLines: defaults.bool(forKey: DefaultsKey.clipboardHistoryJoinTrimsLines))
    }

    private var recordsMedia: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryRecordsMedia)
    }

    private func record(_ capture: ClipboardHistoryCapture, source: String?, observedAt: Date) {
        let policy = retentionPolicy
        objectWillChange.send()
        store.record(capture, source: source, now: observedAt)
        let now = Date()
        store.mutate { $0.applyRetention(policy, now: now) }
        switch capture {
        case .image: scheduleImageText()
        case .text(let text, _): fetchLinkPreview(for: text)
        case .files: break
        }
    }

    private func recordImage(_ bytes: Data, source: String?, observedAt: Date) {
        mediaQueue.async { [weak self] in
            let payload = ClipboardImagePayload.prepare(bytes: bytes)
            DispatchQueue.main.async {
                guard let self, let payload, self.isRecording, self.recordsMedia else { return }
                self.record(.image(payload), source: source, observedAt: observedAt)
            }
        }
    }

    var retentionPolicy: ClipboardHistoryRetentionPolicy {
        let defaults = UserDefaults.standard
        return ClipboardHistoryRetentionPolicy(
            period: ClipboardHistoryRetention(storedDays: defaults.object(
                forKey: DefaultsKey.clipboardHistoryRetentionDays) as? Int),
            imageBudget: ClipboardHistoryImageBudget(storedMegabytes: defaults.object(
                forKey: DefaultsKey.clipboardHistoryImageBudgetMB) as? Int))
    }

    // MARK: Capture

    private func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in
            self?.captureIfChanged()
        }
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        let retentionTimer = Timer(timeInterval: 3_600, repeats: true) { [weak self] _ in
            self?.applyRetention()
        }
        retentionTimer.tolerance = 600
        RunLoop.main.add(retentionTimer, forMode: .common)
        self.retentionTimer = retentionTimer
        isRecording = true
        ClipboardIgnoredApps.shared.setHistoryRunning(true)
        captureState.restart()
        applyRetention()
        captureIfChanged()
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        retentionTimer?.invalidate()
        retentionTimer = nil
        if isRecording { isRecording = false }
        ClipboardIgnoredApps.shared.setHistoryRunning(false)
        captureState.invalidate()
    }

    /// `historyPanelClosing` is the window's last check as it closes, so a
    /// copy made in it is known as the window's.
    private func captureIfChanged(historyPanelClosing: Bool = false) {
        guard isRecording, let generation = captureState.begin() else { return }
        // On start, a fresh baseline before anything is recorded, so what was
        // on the clipboard before is not taken as a new copy.
        let baseline = captureState.needsBaseline
        let since = lastChangeCount
        // Taken before the read, which may answer only after the window took
        // the keys: a copy made before it opened came from the app behind.
        let historyPanelIsKey = historyPanelClosing || window?.isKey == true
        let recordsMedia = recordsMedia
        let readsFormatting = keepsFormatting
        GeneralPasteboardAccess.shared.async(timeout: Self.pasteboardTimeout, { isExpired in
            Self.readPasteboard(since: since, baseline: baseline, recordsMedia: recordsMedia,
                                readsFormatting: readsFormatting, isExpired: isExpired)
        }, then: { [weak self] read in
            guard let self else { return }
            guard let read else {
                // A deadline invalidates now; the in-flight slot is held
                // until the read really ends (didFinish).
                self.captureState.expire(generation)
                return
            }
            guard self.isRecording, self.captureState.accepts(generation) else { return }
            if baseline {
                self.lastChangeCount = max(self.lastChangeCount, read.changeCount)
                self.captureState.didBaseline()
                return
            }
            let observedAt = Date()
            let origin = read.origin
            // Called on every check: it also closes the window of apps that
            // were in front since the last one.
            let source = ClipboardIgnoredApps.shared.sourceSinceLastCheck(
                declared: origin?.sourceMark, remote: origin?.remote ?? false,
                historyPanelIsKey: historyPanelIsKey, historyPanelClosing: historyPanelClosing)
            guard let accepted = ClipboardHistoryChangeCount.accepted(
                read: read.changeCount, since: since, last: self.lastChangeCount) else { return }
            self.lastChangeCount = accepted
            guard let origin,
                  !ClipboardHistoryCapturePolicy.isOwnWrite(sourceMark: origin.sourceMark,
                                                            ownBundleID: Bundle.main.bundleIdentifier),
                  !source.fromHistoryPanel, !source.excluded else { return }
            switch read {
            case .text(_, let plain, let webURL, let formatting, _):
                guard let text = ClipboardHistoryCapturePolicy.recordedText(plain: plain, webURL: webURL,
                                                                           cleanLink: Self.cleanerRule)
                else { return }
                let kept = ClipboardHistoryCapturePolicy.recordedFormatting(formatting, plain: plain, recorded: text)
                self.record(.text(text, formatting: kept), source: source.bundleID, observedAt: observedAt)
            case .files(_, let refs, _):
                guard self.recordsMedia, !refs.isEmpty else { return }
                self.record(.files(refs), source: source.bundleID, observedAt: observedAt)
            case .image(_, let bytes, _):
                guard self.recordsMedia else { return }
                self.recordImage(bytes, source: source.bundleID, observedAt: observedAt)
            case .unchanged, .skipped:
                return
            }
        }, didFinish: { [weak self] _ in
            self?.captureState.finish()
        })
    }

    private static func readPasteboard(since: Int, baseline: Bool, recordsMedia: Bool, readsFormatting: Bool,
                                       isExpired: () -> Bool) -> ClipboardHistoryRead? {
        let pasteboard = NSPasteboard.general
        let changeCount = pasteboard.changeCount
        guard !isExpired() else { return nil }
        if baseline || changeCount == since { return .unchanged(changeCount: changeCount) }
        let types = (pasteboard.types ?? []).map(\.rawValue)
        var plan = ClipboardHistoryCapturePolicy.plan(forTypes: types, recordsMedia: recordsMedia)
        if case .skip(let skip) = plan { return .skipped(changeCount: changeCount, skip) }
        let origin = ClipboardHistoryOrigin(
            sourceMark: pasteboard.string(forType: .source),
            remote: types.contains(NSPasteboard.PasteboardType.remoteClipboard.rawValue))
        if plan != .text, ClipboardHistoryCapturePolicy.isOwnWrite(sourceMark: origin.sourceMark,
                                                                    ownBundleID: Bundle.main.bundleIdentifier) {
            return .skipped(changeCount: changeCount, .ownWrite, origin: origin)
        }
        if plan == .files {
            let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                              options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            let refs = ClipboardHistoryCapturePolicy.fileRefs(urls.map { ($0.path, $0.hasDirectoryPath) },
                                                              home: NSHomeDirectory())
            guard !isExpired() else { return nil }
            if !refs.isEmpty { return .files(changeCount: changeCount, refs, origin: origin) }
            plan = ClipboardHistoryCapturePolicy.plan(forTypes: types, recordsMedia: recordsMedia, realFiles: false)
        }
        switch plan {
        case .image(let type):
            guard let bytes = pasteboard.data(forType: NSPasteboard.PasteboardType(type)) else {
                return .skipped(changeCount: changeCount, .notRecorded, origin: origin)
            }
            guard bytes.count <= ClipboardImagePayload.maxBytes else {
                return .skipped(changeCount: changeCount, .tooLarge, origin: origin)
            }
            guard !isExpired() else { return nil }
            return .image(changeCount: changeCount, bytes, origin: origin)
        case .text:
            let plain = pasteboard.string(forType: .string)
            let webURL = webURLString(from: pasteboard)
            let formatting = readsFormatting ? ClipboardTextFormatting(pasteboard: pasteboard) : nil
            guard !isExpired() else { return nil }
            return .text(changeCount: changeCount, plain: plain, webURL: webURL, formatting: formatting, origin: origin)
        case .skip(let skip):
            return .skipped(changeCount: changeCount, skip, origin: origin)
        case .files:
            return .skipped(changeCount: changeCount, .notRecorded, origin: origin)
        }
    }

    /// The link as written first, as the URL cleaner reads it, so both clean
    /// the same spelling; the URL object only when there is no such text.
    private static func webURLString(from pasteboard: NSPasteboard) -> String? {
        for type in [urlType, NSPasteboard.PasteboardType("NSURLPboardType")] {
            if let value = pasteboard.string(forType: type), let url = URL(string: value), isWebURL(url) {
                return value
            }
        }
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]
        return urls?.first(where: isWebURL)?.absoluteString
    }

    private static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && url.host != nil
    }

    /// The URL cleaner's own rule while it runs; nil keeps the link as copied.
    private static func cleanerRule(_ text: String) -> String? {
        let cleaner = URLCleanerService.shared
        guard cleaner.isRunning, let result = cleaner.clean(text), !result.removed.isEmpty else { return nil }
        return result.url
    }

    // MARK: Window

    /// The history shortcut: quick cycle paste takes a press while it is on
    /// and the window is closed (#185); otherwise the window opens or closes.
    private func shortcutPressed() {
        if window?.isVisible != true,
           ClipboardHistoryQuickCycle.shared.pressed(HotkeyRole.clipboardHistory.saved, entries: { [weak self] in
               self?.entries ?? []
           }, openWindow: { [weak self] in
               self?.showWindow()
           }, paste: { [weak self] in
               self?.pasteCycled($0)
           }) { return }
        toggleWindow()
    }

    /// The item a quick cycle stopped on goes to the app in front, as Return
    /// in the window would paste it.
    private func pasteCycled(_ id: UUID?) {
        guard let id, let entry = entries.first(where: { $0.id == id }) else {
            NSSound.beep()
            return
        }
        rememberPasteTarget()
        choose(entry, .paste)
    }

    func toggleWindow() {
        if window?.isVisible == true {
            hideWindow()
        } else {
            showWindow()
        }
    }

    func hideWindow() {
        guard let window, window.isVisible else { return }
        // What was copied in the window is read now, as the window's, so a
        // copy made right after in the app behind is credited to that app.
        captureIfChanged(historyPanelClosing: true)
        window.orderOut()
        // Undo lives as long as the window: what is still deleted now is gone.
        store.endUndo()
        noticeGeneration &+= 1
        removalNotice = nil
    }

    /// Return or Command-Return. The window leaves at once; the paste waits
    /// for the write, or it would paste whatever was on the clipboard before.
    /// `writing` replaces what goes on the pasteboard; the entry stays as copied.
    /// `formatting` goes with a text written alone.
    private func choose(_ entry: ClipboardHistoryEntry, _ how: ClipboardHistoryChoice,
                        writing content: ClipboardHistoryContent? = nil, formatting: ClipboardTextFormatting? = nil) {
        choose([entry], how, writing: [content ?? entry.content], formatting: formatting)
    }

    /// A Finder folder's file (`ClipboardHistoryRecentFolders`), pasted or
    /// copied the way a file item is: only its URL goes on the pasteboard.
    func chooseRecentFile(_ file: ClipboardHistoryRecentFile, _ how: ClipboardHistoryChoice) {
        guard let content = file.content else { return NSSound.beep() }
        choose([], how, writing: [content])
    }

    /// `contents` go on the pasteboard in one write; every entry counts as
    /// just copied, the first one picked on top.
    private func choose(_ entries: [ClipboardHistoryEntry], _ how: ClipboardHistoryChoice,
                        writing contents: [ClipboardHistoryContent], formatting: ClipboardTextFormatting? = nil) {
        let target = pasteTarget
        pasteTarget = nil
        hideWindow()
        choose(entries, how, writing: contents, formatting: formatting, into: target)
    }

    /// `target` is the app a paste goes to; nil copies only.
    private func choose(_ entries: [ClipboardHistoryEntry], _ how: ClipboardHistoryChoice,
                        writing contents: [ClipboardHistoryContent], formatting: ClipboardTextFormatting? = nil,
                        into target: NSRunningApplication?) {
        pasteRun &+= 1
        write(contents, formatting: formatting) { [weak self] outcome in
            guard let self else { return }
            let changeCount: Int
            switch outcome {
            case .written(let count):
                changeCount = count
            case .gone:
                NSSound.beep()
                Self.toast(L10n.shared.s.clipboardHistoryToastUnavailable)
                return
            case nil:
                NSSound.beep()
                return
            }
            let now = Date()
            self.mutate { records in
                for (offset, entry) in entries.enumerated() {
                    records.touch(entry.id, now: Self.stepped(now, offset))
                }
            }
            // No target: the window opened over FixDock or an app without a
            // Dock icon, where a choice is only a copy.
            guard how == .paste, let target else {
                if entries.count > 1 {
                    Self.toast(String(format: L10n.shared.s.clipboardHistoryToastCopiedSeveralFormat,
                                      entries.count.formatted()))
                }
                return
            }
            guard AXIsProcessTrusted() else {
                Self.toast(L10n.shared.s.clipboardHistoryToastNeedsAccessibility)
                return
            }
            self.paste(into: target, expecting: changeCount)
        }
    }

    /// Text joins into one paste. Pictures and files go one at a time when
    /// they can be pasted, else all in one write. Text with pictures or files
    /// is refused and the window, still open, says why.
    private func chooseSeveral(_ entries: [ClipboardHistoryEntry], _ how: ClipboardHistoryChoice) {
        switch ClipboardHistoryMultiPaste.plan(entries.map(\.content), join: join) {
        case .mixed:
            NSSound.beep()
            notify(.mixedKinds)
        case .text(let text):
            guard !text.isEmpty else {
                NSSound.beep()
                return
            }
            choose(entries, how, writing: [.text(text)])
        case .each(let contents):
            if how == .paste, let target = pasteTarget, AXIsProcessTrusted() {
                pasteInTurn(entries, into: target)
            } else {
                choose(entries, how, writing: contents)
            }
        }
    }

    /// A new choice ends a paste in turn that is still running.
    private var pasteRun = 0
    /// Long enough for the app in front to read one paste before the next
    /// write replaces it.
    private static let pasteInTurnGap: TimeInterval = 0.45

    private func pasteInTurn(_ entries: [ClipboardHistoryEntry], into target: NSRunningApplication) {
        pasteRun &+= 1
        let run = pasteRun
        pasteTarget = nil
        hideWindow()
        pasteNext(entries, at: 0, into: target, run: run)
    }

    /// One write and one Command-V, then the next. A failure stops the rest
    /// and says how far it got.
    private func pasteNext(_ entries: [ClipboardHistoryEntry], at index: Int, into target: NSRunningApplication,
                           run: Int) {
        guard index < entries.count, run == pasteRun else { return }
        let entry = entries[index]
        let stopped = String(format: L10n.shared.s.clipboardHistoryToastPasteStoppedFormat,
                             index.formatted(), entries.count.formatted())
        write([entry.content]) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .written(let changeCount):
                let now = Date()
                self.mutate { $0.touch(entry.id, now: now) }
                self.paste(into: target, expecting: changeCount) { [weak self] posted in
                    guard posted else { return Self.toast(stopped) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.pasteInTurnGap) {
                        self?.pasteNext(entries, at: index + 1, into: target, run: run)
                    }
                }
            case .gone:
                NSSound.beep()
                Self.toast(L10n.shared.s.clipboardHistoryToastUnavailable)
            case nil:
                NSSound.beep()
            }
        }
    }

    private func showWindow() {
        rememberPasteTarget()
        let window = window ?? ClipboardHistoryWindow(service: self)
        self.window = window
        // A copy made just before opening is read while the window does not
        // hold the keys yet, so it keeps the app it came from.
        captureIfChanged()
        window.present()
    }

    private func rememberPasteTarget() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier,
              app.activationPolicy == .regular,
              !app.isTerminated
        else {
            pasteTarget = nil
            return
        }
        pasteTarget = app
    }

    // MARK: Editing

    /// Command-E or Edit in the actions: a text in its own window, a picture
    /// in the screenshot editor. An entry already open comes forward.
    private func edit(_ entry: ClipboardHistoryEntry) {
        guard let current = entries.first(where: { $0.id == entry.id }) else { return NSSound.beep() }
        switch current.content {
        case .text(let text): editText(text, of: current)
        case .image(let ref): editImage(ref, of: current.id)
        case .file: NSSound.beep()
        }
    }

    /// The text opens in its own window and the history window closes. The
    /// app that was in front stays in front and is where Save and Paste goes.
    private func editText(_ text: String, of current: ClipboardHistoryEntry) {
        let id = current.id
        let target = pasteTarget
        hideWindow()
        if let open = editors[id] { return open.show() }
        let s = L10n.shared.s
        let editor = TextEditingWindow(TextEditingConfiguration(
            title: s.textEditorTitle,
            text: text,
            original: current.original?.text,
            pasteTargetName: target.map { $0.localizedName ?? $0.bundleIdentifier ?? "" },
            save: { [weak self] text in
                guard let self else { return .failed(L10n.shared.s.textEditorSaveFailed) }
                return self.saveEdit(text, for: id)
            },
            deliver: { [weak self] text, delivery in self?.deliverEdit(text, delivery, for: id, into: target) },
            closed: { [weak self] in
                self?.objectWillChange.send()
                self?.editors[id] = nil
            }))
        objectWillChange.send()
        editors[id] = editor
        editor.show()
    }

    /// The picture opens in the screenshot editor, as a pin's does, and the
    /// history window closes. Done, Copy, Save, Save As and Export each keep
    /// the edit in the entry, the first picture kept as its original; Copy
    /// also puts it on the clipboard, as for a capture.
    private func editImage(_ ref: ClipboardImageRef, of id: UUID) {
        guard AppFeature.screenshot.isAvailable else { return NSSound.beep() }
        hideWindow()
        if let open = imageEditors[id] { return open.bringToFront() }
        guard let bytes = store.imageLocator?.verifiedBytes(ref.name),
              let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            NSSound.beep()
            return Self.toast(L10n.shared.s.clipboardHistoryToastUnavailable)
        }
        let editor = ScreenshotService.shared.openEditor(
            image: image, scale: NSScreen.main?.backingScaleFactor ?? 2) { [weak self] outcome in
            guard let self else { return }
            let changed = self.imageEditors[id]?.handedBackChanges ?? false
            self.objectWillChange.send()
            self.imageEditors[id] = nil
            if case .edited(let display, let output) = outcome, changed {
                self.saveEditedImage((output ?? display).image, for: id)
            }
        }
        guard let editor else { return }
        objectWillChange.send()
        imageEditors[id] = editor
    }

    /// The edit is encoded off the main thread, the way the editor's Copy
    /// encodes it, so a Copy that lands next finds this entry and counts it
    /// as just copied instead of adding the same picture again.
    private func saveEditedImage(_ image: CGImage, for id: UUID) {
        mediaQueue.async { [weak self] in
            let payload = ScreenshotService.pngData(image).flatMap(ClipboardImagePayload.prepare(bytes:))
            DispatchQueue.main.async {
                guard let self else { return }
                let s = L10n.shared.s
                guard let payload else {
                    NSSound.beep()
                    return Self.toast(s.clipboardHistoryImageEditFailed)
                }
                self.objectWillChange.send()
                switch self.store.setEditedImage(payload, for: id, now: Date()) {
                case .saved:
                    self.scheduleImageText()
                    Self.toast(s.clipboardHistoryImageEditSaved)
                case .unchanged:
                    break
                case .missing, .notImage:
                    NSSound.beep()
                    Self.toast(s.clipboardHistoryImageEditItemGone)
                case .pinsFull:
                    NSSound.beep()
                    Self.toast(s.clipboardHistoryImageEditPinsFull)
                case .notText, .empty, .tooLong, .unavailable:
                    NSSound.beep()
                    Self.toast(s.clipboardHistoryImageEditFailed)
                }
            }
        }
    }

    /// Edit Colour in the detail or the actions: the colour opens in the
    /// colour editor and the history window closes. The item stays as it is;
    /// a Copy in the editor comes back as a new colour item.
    func editColor(text: String) {
        guard let opening = ColorEditorSupport.open(historyText: text) else { return NSSound.beep() }
        hideWindow()
        ColorEditorController.shared.show(opening, from: .history)
    }

    /// The editor's Save: the entry takes the text in place, its original kept.
    func saveEdit(_ text: String, for id: UUID) -> TextEditingSaveResult {
        var outcome = ClipboardHistoryEditOutcome.unavailable
        mutate { outcome = $0.setEditedText(text, for: id, now: Date()) }
        let s = L10n.shared.s
        switch outcome {
        case .saved, .unchanged: return .saved
        case .missing, .notText, .notImage: return .failed(s.textEditorItemGone)
        case .empty: return .failed(s.textEditorEmpty)
        case .tooLong:
            return .failed(String(format: s.textEditorTooLongFormat, ClipboardHistoryStore.maxCharacters.formatted()))
        case .pinsFull: return .failed(s.textEditorPinsFull)
        case .unavailable: return .failed(s.textEditorSaveFailed)
        }
    }

    /// After the editor closed. A paste or a link also counts the entry as
    /// just copied; Copy and Close leaves the history as it was.
    private func deliverEdit(_ text: String, _ delivery: TextEditingDelivery, for id: UUID,
                             into target: NSRunningApplication?) {
        let entry = entries.first { $0.id == id }
        switch delivery {
        case .paste:
            guard let entry else { return copyEdit(text) }
            choose([entry], .paste, writing: [.text(text)], into: target)
        case .copy:
            copyEdit(text)
        case .openLink(let url):
            if let entry {
                choose([entry], .copyOnly, writing: [.text(text)], into: nil)
            } else {
                copyEdit(text)
            }
            NSWorkspace.shared.open(url)
        }
    }

    private func copyEdit(_ text: String) {
        write([.text(text)]) { outcome in
            guard case .written = outcome else { return NSSound.beep() }
            Self.toast(L10n.shared.s.clipboardHistoryToastCopied)
        }
    }

    // MARK: Write and paste back

    private enum WriteOutcome {
        case written(changeCount: Int)
        case gone
    }

    private enum WritePayload {
        case text(String)
        case formattedText(String, ClipboardTextFormatting)
        case data(Data, NSPasteboard.PasteboardType, tiff: Data?)
        case file(URL)
        /// One pasteboard item each.
        case several([WritePayload])
    }

    /// Gone when any of `contents` is. `formatting` goes with a text written alone.
    private func write(_ contents: [ClipboardHistoryContent], formatting: ClipboardTextFormatting? = nil,
                       completion: @escaping (WriteOutcome?) -> Void) {
        guard !writeInFlight else {
            completion(nil)
            return
        }
        writeInFlight = true
        if contents.count == 1, case .text(let text) = contents[0] {
            writeToPasteboard(formatting.map { .formattedText(text, $0) } ?? .text(text), completion: completion)
            return
        }
        let locator = store.imageLocator
        mediaQueue.async { [weak self] in
            let payloads = contents.map { Self.payload(for: $0, locator: locator) }
            let payload: WritePayload?
            if payloads.contains(where: { $0 == nil }) {
                payload = nil
            } else {
                payload = payloads.count == 1 ? payloads[0] : .several(payloads.compactMap { $0 })
            }
            DispatchQueue.main.async {
                guard let self else { return }
                guard let payload else {
                    self.writeInFlight = false
                    completion(.gone)
                    return
                }
                self.writeToPasteboard(payload, completion: completion)
            }
        }
    }

    private static func payload(for content: ClipboardHistoryContent, locator: ClipboardImageLocator?) -> WritePayload? {
        switch content {
        case .text(let text):
            return .text(text)
        case .image(let ref):
            guard let bytes = locator?.verifiedBytes(ref.name) else { return nil }
            if ref.name.format == .gif { return .data(bytes, gifType, tiff: nil) }
            return .data(bytes, .png, tiff: NSBitmapImageRep(data: bytes)?.tiffRepresentation)
        case .file(let file):
            guard FileManager.default.fileExists(atPath: file.path) else { return nil }
            return .file(URL(fileURLWithPath: file.path, isDirectory: file.isDirectory))
        }
    }

    private func writeToPasteboard(_ payload: WritePayload, completion: @escaping (WriteOutcome?) -> Void) {
        GeneralPasteboardAccess.shared.async(timeout: Self.pasteboardTimeout, { isExpired -> (changeCount: Int, written: Bool)? in
            guard !isExpired() else { return nil }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            let written: Bool
            switch payload {
            case .text(let text):
                pasteboard.declareAppSource()
                written = pasteboard.setString(text, forType: .string)
            case .formattedText(let text, let formatting):
                pasteboard.declareAppSource()
                written = formatting.write(text, to: pasteboard)
            case .data(let bytes, let type, let tiff):
                pasteboard.declareAppSource()
                written = pasteboard.setData(bytes, forType: type)
                if written, let tiff { _ = pasteboard.setData(tiff, forType: .tiff) }
            case .file(let url):
                written = pasteboard.writeObjects([url as NSURL])
                pasteboard.declareAppSource()
            case .several(let payloads):
                written = pasteboard.writeObjects(payloads.compactMap(Self.pasteboardObject))
                pasteboard.declareAppSource()
            }
            return (pasteboard.changeCount, written)
        }, then: { result in
            completion(result?.written == true ? result.map { .written(changeCount: $0.changeCount) } : nil)
        }, didFinish: { [weak self] result in
            self?.writeInFlight = false
            if let result { URLCleanerService.shared.ignoreChanges(upTo: result.changeCount) }
        })
    }

    private static func pasteboardObject(_ payload: WritePayload) -> NSPasteboardWriting? {
        switch payload {
        case .text(let text):
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            return item
        case .data(let bytes, let type, let tiff):
            let item = NSPasteboardItem()
            item.setData(bytes, forType: type)
            if let tiff { item.setData(tiff, forType: .tiff) }
            return item
        case .file(let url):
            return url as NSURL
        case .formattedText, .several:
            return nil
        }
    }

    private func showInFinder(_ entry: ClipboardHistoryEntry) {
        let url: URL
        switch entry.content {
        case .text:
            return
        case .image(let ref):
            guard let locator = store.imageLocator else {
                NSSound.beep()
                return
            }
            url = locator.url(for: ref.name)
        case .file(let file):
            url = URL(fileURLWithPath: file.path, isDirectory: file.isDirectory)
        }
        mediaQueue.async {
            let exists = FileManager.default.fileExists(atPath: url.path)
            DispatchQueue.main.async {
                guard exists else {
                    NSSound.beep()
                    Self.toast(L10n.shared.s.clipboardHistoryToastUnavailable)
                    return
                }
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
    }

    /// The window never activates FixDock, so the target is normally still
    /// in front. It is asked to come forward only when it is not; macOS 14's
    /// cooperative activation may refuse that, and the gate then leaves the
    /// entry copied.
    ///
    /// `done`, when given, hears whether Command-V was posted and says
    /// nothing itself.
    private func paste(into target: NSRunningApplication, expecting changeCount: Int,
                       done: ((Bool) -> Void)? = nil) {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != target.processIdentifier {
            target.activate()
        }
        waitToPaste(into: target, expecting: changeCount, attempt: 0, done: done)
    }

    private func waitToPaste(into target: NSRunningApplication, expecting changeCount: Int, attempt: Int,
                             done: ((Bool) -> Void)?) {
        let decision = ClipboardHistoryPasteGate.decide(
            frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
            targetPID: target.processIdentifier,
            targetTerminated: target.isTerminated,
            ownWindowIsKey: NSApp.keyWindow != nil,
            attempt: attempt)
        switch decision {
        case .post:
            TransientPaste.postPaste(expectingChangeCount: changeCount) { posted in
                if let done { return done(posted) }
                if !posted { Self.toast(L10n.shared.s.clipboardHistoryToastCopied) }
            }
        case .wait:
            DispatchQueue.main.asyncAfter(deadline: .now() + ClipboardHistoryPasteGate.pollInterval) { [weak self] in
                self?.waitToPaste(into: target, expecting: changeCount, attempt: attempt + 1, done: done)
            }
        case .giveUp:
            if let done { return done(false) }
            Self.toast(L10n.shared.s.clipboardHistoryToastCopied)
        }
    }

    private static func toast(_ text: String) {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
        ScreenshotToastController.shared.show(text: text, on: screen)
    }
}

extension ClipboardTextFormatting {
    /// The RTF and HTML on the pasteboard, within `maxBytes`.
    init?(pasteboard: NSPasteboard) {
        self.init(rtf: pasteboard.data(forType: .rtf), html: pasteboard.data(forType: .html))
    }

    /// Adds the plain text and this formatting to the pasteboard's item,
    /// after `clearContents`: an app takes the richest it reads, and the
    /// plain text where it reads none.
    func write(_ text: String, to pasteboard: NSPasteboard) -> Bool {
        var written = pasteboard.setString(text, forType: .string)
        if let rtf { written = pasteboard.setData(rtf, forType: .rtf) && written }
        if let html { written = pasteboard.setData(html, forType: .html) && written }
        return written
    }
}
