// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import Combine
import os

/// The Korean/English layout fix: a word typed on the wrong layout is typed
/// again in the other one when it is finished. This service turns the
/// preferences and what it can see of the Mac into a mode, loads the word
/// lists while the tool is on, and hands the shared typing tap what it
/// judges with. It reads no key and posts none; `TypingTap` does both.
/// Requires Accessibility (the tap).
final class LayoutFixService: ObservableObject {
    static let shared = LayoutFixService()

    /// What the settings page and the panel row show.
    @Published private(set) var mode = LayoutFixMode.off
    /// Apps the person turned the tool off for, by bundle identifier.
    @Published private(set) var ignoredApps: [String] = []
    /// Words undone often enough to be left as typed (5.8), in the order
    /// they were learned.
    @Published private(set) var learnedWords: [LearnedKey] = []
    /// The words added on the settings page, in the order they were added.
    @Published private(set) var words: [LayoutFixWord] = []
    /// False while `LayoutFix.json` cannot be read whole: nothing can be
    /// added or removed then, so nothing is written over it.
    @Published private(set) var wordsEditable = true
    /// Changes and ⌘Z reverts in the last `LayoutFixTally.window` days on this
    /// Mac (D5): counts only, shown on the settings page and sent nowhere.
    @Published private(set) var recent = LayoutFixTally.Counts()

    private let tallyStore = LayoutFixTallyStore(defaults: .standard)
    private lazy var tally = tallyStore.load()
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "io.github.qaws81877.fixdock",
                                    category: "layoutFix")

    private let learnedStore = LayoutFixLearnedStore(
        fileURL: PrivateFileStore.containerURL?.appendingPathComponent(LayoutFixLearnedStore.fileName))

    private var lists: (latin: Lexicon, hangul: Lexicon)?
    private var listsState = LayoutFixListsState.notLoaded
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var permissionWatch: AnyCancellable?
    private var otherFixerWatch: AnyCancellable?
    private let hud = QuitProtectionHUD()
    private var hudGeneration = 0
    /// Whether the toggle shortcut was last synced for an installed tool.
    private var toggleInstalled: Bool?
    /// Chromium and Electron apps give their text to Accessibility only when
    /// asked to, and a field that does not answer is never erased in. While
    /// the tool is active, such an app in front is asked (owner decision,
    /// 2026-11-13, after Discord); the attribute set, by process, is set
    /// back when the tool stops being active or FixDock quits.
    private var textAccess: [pid_t: CFString] = [:]
    /// Apps asked once already, switched on or not: never asked again.
    private var textAsked: Set<pid_t> = []
    /// The attribute that switches a bundle's text on, nil for an app that
    /// gives it anyway.
    private var textSwitches: [URL: CFString?] = [:]

    private init() {
        TypingTap.shared.layoutFixNotices = { [weak self] notices in
            guard let self else { return }
            let today = LayoutFixTally.day(of: Date(), in: .current)
            for notice in notices {
                switch notice {
                case .reverted(let key):
                    self.learnedStore.countRevert(key, now: Date())
                    self.tally.countRevert(on: today)
                case .changed:
                    self.tally.countChange(on: today)
                }
            }
            do {
                try self.tallyStore.save(self.tally)
            } catch {
                Self.log.error("layout fix: tally not saved, \(String(describing: error), privacy: .public)")
            }
            self.syncWithPreferences()
        }
        // The other fixer starting or quitting. The launch and terminate
        // notices skip menu bar (LSUIElement) apps, so the running list
        // itself is watched (owner list A, 2026-11-13).
        otherFixerWatch = NSWorkspace.shared.publisher(for: \.runningApplications)
            .map { $0.contains { $0.bundleIdentifier == LayoutFixPolicy.otherFixerBundleID } }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncWithPreferences() }
        let workspace = NSWorkspace.shared.notificationCenter
        let activated = workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                              queue: .main) { [weak self] note in
            guard let self, self.mode == .active,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self.openTextAccess(app)
        }
        let terminated = workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil,
                                               queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.textAccess[app.processIdentifier] = nil
            self?.textAsked.remove(app.processIdentifier)
        }
        observers += [(workspace, activated), (workspace, terminated)]
        // A change of input source.
        let distributed = DistributedNotificationCenter.default()
        let token = distributed.addObserver(
            forName: InputSwitchCapsLock.sourceChangedNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.syncWithPreferences()
        }
        observers.append((distributed, token))
        permissionWatch = Permissions.shared.$accessibility
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncWithPreferences() }
        closeLeftTextAccess()
    }

    /// Main thread.
    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let stored = defaults.stringArray(forKey: DefaultsKey.layoutFixIgnoredApps) ?? []
        if stored != ignoredApps { ignoredApps = stored }
        let counted = tally.total(upTo: LayoutFixTally.day(of: Date(), in: .current))
        if counted != recent { recent = counted }

        let wanted = AppFeature.layoutFix.isAvailable && defaults.bool(forKey: DefaultsKey.layoutFixEnabled)
        if wanted, listsState == .notLoaded {
            loadLists()
        } else if !wanted, listsState != .loading {
            // Off means nothing lives: the lists are a few megabytes.
            lists = nil
            listsState = .notLoaded
        }

        let otherFixer = NSRunningApplication
            .runningApplications(withBundleIdentifier: LayoutFixPolicy.otherFixerBundleID).first
        let facts = LayoutFixFacts(
            installed: AppFeature.layoutFix.isAvailable,
            enabled: defaults.bool(forKey: DefaultsKey.layoutFixEnabled),
            accessibility: AXIsProcessTrusted(),
            mayRun: !AppInfo.isDeveloperBuild || defaults.bool(forKey: DefaultsKey.layoutFixDeveloperClaim),
            otherFixer: otherFixer.map { $0.localizedName ?? LayoutFixPolicy.otherFixerBundleID },
            layoutKnown: InputSwitchCapsLock.currentSourceID().map(LayoutFixPolicy.knownSourceIDs.contains) ?? false,
            lists: listsState)
        let newMode = LayoutFixPolicy.mode(facts)
        if newMode != mode {
            KeyTapHealth.note("layout fix: mode \(mode.logName) -> \(newMode.logName)")
            mode = newMode
        }

        var learned: [LearnedKey] = []
        var added: [LayoutFixWord] = []
        var editable = false
        if case .ready(let records) = learnedStore.state {
            let threshold = LayoutFixThresholds().learnAfterReverts
            learned = records.entries.filter { $0.reverts >= threshold }.sorted { $0.updatedAt < $1.updatedAt }
                .map { LearnedKey(keys: $0.keys, source: $0.source) }
            added = records.words
            editable = true
        }
        if learned != learnedWords { learnedWords = learned }
        if added != words { words = added }
        if editable != wordsEditable { wordsEditable = editable }

        let installed = AppFeature.layoutFix.isAvailable
        if installed != toggleInstalled {
            toggleInstalled = installed
            HotkeyManager.shared.actions[.layoutFixToggle] = installed ? { [weak self] in self?.toggleFromShortcut() } : nil
            HotkeyManager.shared.sync()
        }

        if newMode == .active {
            if let front = NSWorkspace.shared.frontmostApplication { openTextAccess(front) }
        } else {
            closeTextAccess()
        }

        if newMode == .active, let lists {
            var rules = LayoutFixRules(latin: lists.latin, hangul: lists.hangul)
            rules.learned = Set(learned)
            rules.use(added)
            // While typing only where the fast switch can hand the source over (D3).
            let whileTyping = defaults.bool(forKey: DefaultsKey.layoutFixWhileTyping) && AppFeature.inputSwitch.isAvailable
            TypingTap.shared.setLayoutFix(LayoutFixConsumer.Config(rules: rules, ignoredApps: Set(stored),
                                                                   whileTyping: whileTyping))
        } else {
            TypingTap.shared.setLayoutFix(nil)
        }
    }

    /// The settings page's reset: the counts start again from nothing.
    func resetTally() {
        tally = LayoutFixTally()
        tallyStore.reset()
        recent = LayoutFixTally.Counts()
    }

    func ignore(_ bundleID: String) {
        guard !ignoredApps.contains(bundleID) else { return }
        UserDefaults.standard.set(ignoredApps + [bundleID], forKey: DefaultsKey.layoutFixIgnoredApps)
        syncWithPreferences()
    }

    func stopIgnoring(_ bundleID: String) {
        UserDefaults.standard.set(ignoredApps.filter { $0 != bundleID }, forKey: DefaultsKey.layoutFixIgnoredApps)
        syncWithPreferences()
    }

    /// The word is fixed again, and has to be undone as often again to be
    /// learned. Does nothing while the store is unavailable.
    func forget(_ key: LearnedKey) {
        learnedStore.forget(key)
        syncWithPreferences()
    }

    /// Every count, learned or not. Does nothing while the store is unavailable.
    func forgetAll() {
        learnedStore.forgetAll()
        syncWithPreferences()
    }

    /// Why `text` cannot go on the `kind` list; nil once it is added. The
    /// field's text is normalized first.
    func add(_ text: String, as kind: LayoutFixWord.Kind) -> LayoutFixWord.Problem? {
        let text = LayoutFixWord.normalized(text)
        if let problem = LayoutFixWord.problem(adding: text, as: kind, to: words, learned: learnedWords) { return problem }
        learnedStore.mutate { $0.add(LayoutFixWord(text: text, kind: kind)) }
        syncWithPreferences()
        return nil
    }

    func remove(_ word: LayoutFixWord) {
        learnedStore.mutate { $0.remove(word) }
        syncWithPreferences()
    }

    /// The added words as the file holds them, for a settings export; none
    /// while the store is unavailable.
    func savedWords() -> [LayoutFixWord] {
        guard case .ready(let records) = learnedStore.state else { return [] }
        return records.words
    }

    /// A settings import's words in place of these. False while the store
    /// is unavailable, which leaves the file as it is.
    @discardableResult
    func replaceWords(with imported: [LayoutFixWord]) -> Bool {
        let done = learnedStore.mutate { $0.replaceWords(with: imported) }
        syncWithPreferences()
        return done
    }

    /// The toggle shortcut: the tool's own switch, flipped and kept, as the
    /// settings page's switch would, with a moment of HUD to say which way.
    private func toggleFromShortcut() {
        let defaults = UserDefaults.standard
        let enabled = !defaults.bool(forKey: DefaultsKey.layoutFixEnabled)
        defaults.set(enabled, forKey: DefaultsKey.layoutFixEnabled)
        syncWithPreferences()
        let s = L10n.shared.s
        hud.show(title: enabled ? s.layoutFixToggleOnHUD : s.layoutFixToggleOffHUD,
                 detail: HotkeyRole.layoutFixToggle.saved.keyCaps.joined())
        hudGeneration += 1
        let generation = hudGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.hudGeneration == generation else { return }
            self.hud.hide()
        }
    }

    /// Main thread. Asks a Chromium or Electron app for its text, once.
    private func openTextAccess(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard !textAsked.contains(pid), !ignoredApps.contains(app.bundleIdentifier ?? ""),
              let bundle = app.bundleURL, let attribute = textSwitch(bundle) else { return }
        textAsked.insert(pid)
        let element = AXUIElementCreateApplication(pid)
        // A stuck app must not hold the main thread, where the plans run.
        AXUIElementSetMessagingTimeout(element, 0.15)
        // Already on (an assistive app turned it on): left alone, and left on.
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, attribute, &value) == .success, (value as? Bool) == true { return }
        // Electron takes its switch but always reads it back as off; Chrome
        // answers "not implemented" and switches it on all the same. Either
        // one counts.
        let set = AXUIElementSetAttributeValue(element, attribute, kCFBooleanTrue)
        var after: CFTypeRef?
        let readOn = AXUIElementCopyAttributeValue(element, attribute, &after) == .success && (after as? Bool) == true
        guard set == .success || readOn else { return }
        textAccess[pid] = attribute
        rememberTextAccess()
    }

    /// Main thread. Sets back what `openTextAccess` set, in the apps still running.
    func closeTextAccess() {
        for (pid, attribute) in textAccess {
            let element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element, 0.15)
            AXUIElementSetAttributeValue(element, attribute, kCFBooleanFalse)
        }
        textAccess = [:]
        textAsked = []
        rememberTextAccess()
    }

    /// What is switched on, by process and launch time, so that a FixDock
    /// that crashed sets it back on its next start.
    private func rememberTextAccess() {
        let running = NSWorkspace.shared.runningApplications
        let entries: [String] = textAccess.compactMap { pid, attribute in
            guard let launched = running.first(where: { $0.processIdentifier == pid })?.launchDate else { return nil }
            return "\(pid) \(launched.timeIntervalSinceReferenceDate) \(attribute)"
        }
        UserDefaults.standard.set(entries, forKey: DefaultsKey.layoutFixTextAccess)
    }

    /// At start: sets back what an earlier run left on in apps still running.
    private func closeLeftTextAccess() {
        let entries = UserDefaults.standard.stringArray(forKey: DefaultsKey.layoutFixTextAccess) ?? []
        let running = NSWorkspace.shared.runningApplications
        for entry in entries {
            let parts = entry.split(separator: " ")
            guard parts.count == 3, let pid = pid_t(parts[0]), let launched = Double(parts[1]),
                  let app = running.first(where: { $0.processIdentifier == pid }),
                  let started = app.launchDate?.timeIntervalSinceReferenceDate,
                  abs(started - launched) < 0.01 else { continue }
            let element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element, 0.15)
            AXUIElementSetAttributeValue(element, String(parts[2]) as CFString, kCFBooleanFalse)
        }
        UserDefaults.standard.removeObject(forKey: DefaultsKey.layoutFixTextAccess)
    }

    /// Electron's own switch for an Electron app; the one assistive apps
    /// use for a Chromium browser, which does not take Electron's back. A
    /// Chromium browser is told by its framework, not its name: it keeps its
    /// renderer helper inside, as Chrome's "Google Chrome Framework" and
    /// Aside's "Aside Framework" do (owner, 2026-11-14: Aside was never
    /// asked, so nothing was fixed there).
    private func textSwitch(_ bundle: URL) -> CFString? {
        if let known = textSwitches[bundle] { return known }
        let folder = bundle.appendingPathComponent("Contents/Frameworks")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let frameworks = names.filter { $0.hasSuffix(" Framework.framework") }
        let found: CFString?
        if frameworks.contains(where: { $0.contains("Electron") }) {
            found = "AXManualAccessibility" as CFString
        } else if frameworks.contains(where: { name in
            ["Chrom", "Edge", "Brave"].contains { name.contains($0) }
                || ((try? FileManager.default.contentsOfDirectory(
                    atPath: folder.appendingPathComponent("\(name)/Versions/Current/Helpers").path)) ?? [])
                    .contains { $0.hasSuffix(" Helper (Renderer).app") }
        }) {
            found = "AXEnhancedUserInterface" as CFString
        } else {
            found = nil
        }
        textSwitches[bundle] = found
        return found
    }

    /// Reads and sorts both lists off the main thread; until it is done the
    /// tool rests.
    private func loadLists() {
        listsState = .loading
        let whileTypingMaxRank = LayoutFixThresholds().whileTypingMaxRank
        DispatchQueue.global(qos: .utility).async { [weak self] in
            func list(_ name: String, _ language: TypedSource) -> Lexicon? {
                guard let url = Bundle.main.url(forResource: name, withExtension: "txt", subdirectory: "Lexicon"),
                      let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                return Lexicon.load(text, as: language, whileTypingMaxRank: whileTypingMaxRank)
            }
            let latin = list("en", .latin)
            let hangul = list("ko", .hangul2)
            DispatchQueue.main.async {
                guard let self, self.listsState == .loading else { return }
                if let latin, let hangul {
                    self.lists = (latin, hangul)
                    self.listsState = .ready
                } else {
                    self.listsState = .missing
                }
                self.syncWithPreferences()
            }
        }
    }
}