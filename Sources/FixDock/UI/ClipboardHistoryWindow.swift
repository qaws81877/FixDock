// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import Combine
import SwiftUI

/// The Command-Shift-V window: a non-activating key panel. It never activates
/// FixDock, so the app the person was in stays frontmost, gets its key
/// window back when this orders out, and receives the paste. What a key, a
/// click or a dismissal does is the service's call.
final class ClipboardHistoryWindow {
    let model: ClipboardHistoryWindowModel
    private unowned let service: ClipboardHistoryService
    private let media: ClipboardHistoryMedia
    private lazy var panel: ClipboardHistoryPanel = makePanel()
    private var keyMonitor: Any?
    private var localClickMonitor: Any?
    private var outsideClickMonitor: Any?
    private var activationObserver: NSObjectProtocol?
    private var dragMonitor: Any?
    /// The row a left press began on, and where, until it ends or drags.
    private var press: (item: ClipboardHistoryItem, at: CGPoint)?
    private let dragSource = ClipboardHistoryDragSource()
    private var menuIsOpen = false
    /// Menu items hold their target weakly.
    private var menuHandler: ClipboardHistoryMenuHandler?

    init(service: ClipboardHistoryService) {
        self.service = service
        model = ClipboardHistoryWindowModel(service: service)
        media = ClipboardHistoryMedia { [unowned service] in service.imageLocator }
    }

    var isVisible: Bool { panel.isVisible }
    var isKey: Bool { panel.isKeyWindow }

    func present() {
        model.reset()
        let frame = ClipboardHistoryPlacement.frame(
            pointer: NSEvent.mouseLocation,
            screens: NSScreen.screens.map { (frame: $0.frame, visible: $0.visibleFrame) })
        panel.setFrame(frame, display: true, animate: false)
        panel.layoutIfNeeded()
        installMonitors()
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    /// Only `ClipboardHistoryService.hideWindow()` calls this, after its
    /// closing check.
    func orderOut() {
        removeMonitors()
        panel.orderOut(nil)
        model.dismiss()
        media.dropPreviews()
    }

    private func popUp(_ menu: NSMenu, from anchor: NSView?, above: Bool) {
        guard let anchor, anchor.window === panel, panel.isVisible, !menuIsOpen else { return }
        let size = menu.size
        let bounds = anchor.bounds
        let gap: CGFloat = 4
        let y: CGFloat
        switch (above, anchor.isFlipped) {
        case (false, false): y = bounds.minY - gap
        case (false, true): y = bounds.maxY + gap
        case (true, false): y = bounds.maxY + gap + size.height
        case (true, true): y = bounds.minY - gap - size.height
        }
        menuIsOpen = true
        menu.popUp(positioning: nil, at: NSPoint(x: bounds.maxX - size.width, y: y), in: anchor)
        menuIsOpen = false
    }

    private func showTypeMenu() {
        let handler = ClipboardHistoryMenuHandler()
        let menu = NSMenu()
        menu.autoenablesItems = false
        let s = L10n.shared.s
        for filter in ClipboardHistoryFilter.menu {
            let item = handler.item(filter.title(s)) { [weak self] in self?.model.filter = filter }
            item.image = NSImage(systemSymbolName: filter.symbol, accessibilityDescription: nil)
            item.state = filter == model.filter ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(handler.closingItem(key: "p"))
        menuHandler = handler
        popUp(menu, from: model.typeMenuAnchor, above: false)
    }

    private func showActionsMenu() {
        guard let selected = model.selected else {
            NSSound.beep()
            return
        }
        let handler = ClipboardHistoryMenuHandler()
        let menu = NSMenu()
        menu.autoenablesItems = false
        let s = L10n.shared.s
        for action in ClipboardHistoryAction.allCases where action.applies(to: selected.entry.content) {
            if action == .delete || action == .showInFinder { menu.addItem(.separator()) }
            let item = handler.item(action.title(for: selected.entry, s)) { [weak self] in
                self?.service.perform(action, on: selected)
            }
            if let key = action.keyEquivalent {
                item.keyEquivalent = key.key
                item.keyEquivalentModifierMask = key.modifiers
            }
            menu.addItem(item)
        }
        menu.addItem(handler.closingItem(key: "k"))
        menuHandler = handler
        popUp(menu, from: model.actionsAnchor, above: false)
    }

    private func installMonitors() {
        removeMonitors()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel, !self.menuIsOpen else { return event }
            if let field = self.panel.firstResponder as? NSTextView,
               ClipboardHistoryFocus.textViewOwnsKeys(isComposing: field.hasMarkedText(),
                                                      isFieldEditor: field.isFieldEditor,
                                                      isEditable: field.isEditable) {
                return event
            }
            guard let action = ClipboardHistoryKeyAction.action(
                keyCode: event.keyCode,
                modifiers: Self.modifiers(event.modifierFlags),
                key: event.charactersIgnoringModifiers?.lowercased()) else { return event }
            // With nothing to take back, Command-Z stays the search field's.
            if action == .undo, !self.service.canUndoRemoval { return event }
            switch action {
            case .choose(let how): self.perform(how == .paste ? .paste : .copyOnly)
            case .move(let step): self.model.move(step)
            case .togglePin: self.perform(.togglePin)
            case .remove: self.model.removeSelected()
            case .undo: self.model.undoRemoval()
            case .close: self.service.hideWindow()
            case .showActions: DispatchQueue.main.async { self.showActionsMenu() }
            case .showTypeMenu: DispatchQueue.main.async { self.showTypeMenu() }
            }
            return nil
        }
        let mouseEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseEvents) { [weak self] event in
            guard let self, self.panel.isVisible, !self.menuIsOpen else { return event }
            if event.window !== self.panel, !self.mouseIsInside { self.service.hideWindow() }
            return event
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { [weak self] event in
            guard let self, self.panel.isVisible, !self.menuIsOpen else { return }
            if event.windowNumber != self.panel.windowNumber, !self.mouseIsInside { self.service.hideWindow() }
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            self?.service.hideWindow()
        }
        // A press on a row that moves becomes a drag out of the window. The
        // row never sees the release, so its tap neither selects nor pastes.
        let leftMouse: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: leftMouse) { [weak self] event in
            guard let self else { return event }
            switch event.type {
            case .leftMouseDown:
                self.press = nil
                if event.window === self.panel, !self.menuIsOpen,
                   let item = self.model.row(at: event.locationInWindow) {
                    self.press = (item, event.locationInWindow)
                }
            case .leftMouseDragged:
                guard let press = self.press, event.window === self.panel,
                      ClipboardHistoryDrag.startsDrag(from: press.at, to: event.locationInWindow) else { break }
                self.press = nil
                if self.beginDrag(press.item, with: event) { return nil }
            default:
                self.press = nil
            }
            return event
        }
    }

    /// False when the picture or file is gone; the press then stays a click.
    private func beginDrag(_ item: ClipboardHistoryItem, with event: NSEvent) -> Bool {
        guard let view = panel.contentView else { return false }
        guard let writer = ClipboardHistoryDrag.writer(for: item.entry, locator: service.imageLocator,
                                                       strings: L10n.shared.s) else {
            NSSound.beep()
            return false
        }
        let picture = ClipboardHistoryDrag.picture(for: item, media: media)
        let point = view.convert(event.locationInWindow, from: nil)
        let dragged = NSDraggingItem(pasteboardWriter: writer)
        dragged.setDraggingFrame(CGRect(x: point.x - picture.size.width / 2, y: point.y - picture.size.height / 2,
                                        width: picture.size.width, height: picture.size.height),
                                 contents: picture)
        view.beginDraggingSession(with: [dragged], event: event, source: dragSource)
        return true
    }

    private func perform(_ action: ClipboardHistoryAction) {
        guard let selected = model.selected, action.applies(to: selected.entry.content) else { return }
        service.perform(action, on: selected)
    }

    private func removeMonitors() {
        for monitor in [keyMonitor, localClickMonitor, outsideClickMonitor, dragMonitor].compactMap({ $0 }) {
            NSEvent.removeMonitor(monitor)
        }
        keyMonitor = nil
        localClickMonitor = nil
        outsideClickMonitor = nil
        dragMonitor = nil
        press = nil
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
    }

    private var mouseIsInside: Bool {
        panel.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
    }

    private static func modifiers(_ flags: NSEvent.ModifierFlags) -> ClipboardHistoryModifiers {
        var modifiers: ClipboardHistoryModifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        return modifiers
    }

    private func makePanel() -> ClipboardHistoryPanel {
        let panel = ClipboardHistoryPanel(contentRect: CGRect(origin: .zero, size: ClipboardHistoryPlacement.contentSize),
                                          styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                                          backing: .buffered,
                                          defer: false)
        panel.title = L10n.shared.s.featureClipboardHistoryName
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let view = ClipboardHistoryWindowView(
            model: model, service: service, media: media,
            showTypeMenu: { [weak self] in self?.showTypeMenu() },
            showActions: { [weak self] in self?.showActionsMenu() })
        let host = NSHostingController(rootView: view)
        // AppKit owns the window size; SwiftUI fills it.
        host.sizingOptions = []
        panel.contentViewController = host
        return panel
    }
}

private final class ClipboardHistoryPanel: OverlayPanel {
    override var canBecomeKey: Bool { true }
}

private final class ClipboardHistoryMenuHandler: NSObject {
    private var actions: [() -> Void] = []

    func item(_ title: String, action: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(run(_:)), keyEquivalent: "")
        item.target = self
        item.tag = actions.count
        actions.append(action)
        return item
    }

    func closingItem(key: String) -> NSMenuItem {
        let item = self.item("") {}
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = [.command]
        item.isHidden = true
        item.allowsKeyEquivalentWhenHidden = true
        return item
    }

    @objc private func run(_ sender: NSMenuItem) {
        guard actions.indices.contains(sender.tag) else { return }
        DispatchQueue.main.async(execute: actions[sender.tag])
    }
}

final class ClipboardHistoryWindowModel: ObservableObject {
    @Published var query = "" {
        didSet { if query != oldValue { selectionID = nil } }
    }
    @Published var filter: ClipboardHistoryFilter = .all {
        didSet { if filter != oldValue { selectionID = nil } }
    }
    @Published var scope: ClipboardHistoryScope = .history {
        didSet { if scope != oldValue { selectionID = nil } }
    }
    /// The detail takes the list's room too; keys still move the selection.
    @Published var isExpanded = false
    @Published private(set) var selectionID: UUID?
    @Published private(set) var presentationID = UUID()
    @Published private(set) var isPresented = false
    /// One marker per row on screen, for finding the row a press began on.
    let rowMarkers = NSHashTable<ClipboardHistoryRowMarker>.weakObjects()
    weak var typeMenuAnchor: NSView?
    weak var actionsAnchor: NSView?
    private unowned let service: ClipboardHistoryService

    init(service: ClipboardHistoryService) {
        self.service = service
    }

    var results: [ClipboardHistoryItem] {
        let results = service.results(matching: query, filter: filter)
        guard scope != .history else { return results }
        return results.filter { scope.admits($0.entry) }
    }

    /// The highlighted entry, or the first result when it left the results.
    var selected: ClipboardHistoryItem? {
        let results = results
        return results.first { $0.id == selectionID } ?? results.first
    }

    func move(_ step: Int) {
        let results = results
        guard !results.isEmpty else { return }
        let current = results.firstIndex { $0.id == selected?.id } ?? 0
        selectionID = results[min(max(current + step, 0), results.count - 1)].id
    }

    func select(_ id: UUID?) {
        selectionID = id
    }

    /// The row whose visible part holds `point`, in window coordinates.
    func row(at point: CGPoint) -> ClipboardHistoryItem? {
        rowMarkers.allObjects.lazy.compactMap { marker in
            // `visibleRect` here is the list's visible area, not clipped to
            // the marker, so the row's own bounds narrow it.
            guard let item = marker.item, marker.window != nil,
                  marker.bounds.intersection(marker.visibleRect).contains(marker.convert(point, from: nil))
            else { return nil }
            return item
        }.first
    }

    /// The highlight stays where the removed entry was.
    func removeSelected() {
        guard let item = selected else { return }
        let position = results.firstIndex { $0.id == item.id } ?? 0
        service.perform(.delete, on: item)
        let remaining = results
        selectionID = remaining.isEmpty ? nil : remaining[min(position, remaining.count - 1)].id
    }

    /// The highlight goes to what came back.
    func undoRemoval() {
        let restored = service.undoRemoval()
        if let first = results.first(where: { restored.contains($0.id) }) { selectionID = first.id }
    }

    func reset() {
        query = ""
        filter = .all
        scope = .history
        isExpanded = false
        selectionID = nil
        presentationID = UUID()
        isPresented = true
    }

    func dismiss() {
        isPresented = false
    }
}

struct ClipboardHistoryWindowView: View {
    @ObservedObject var model: ClipboardHistoryWindowModel
    @ObservedObject var service: ClipboardHistoryService
    let media: ClipboardHistoryMedia
    let showTypeMenu: () -> Void
    let showActions: () -> Void
    @ObservedObject private var l10n = L10n.shared
    @FocusState private var searchFocused: Bool

    private static let topID = "clipboard-history-top"

    private var s: Strings { l10n.s }

    var body: some View {
        VStack(spacing: 0) {
            header
            chips
            Divider()
            if model.isPresented {
                content
            } else {
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) {
            if model.isPresented, let notice = service.removalNotice {
                // Above the detail's footer, so the paste button stays in view.
                ClipboardHistoryNoticeBar(notice: notice, strings: s) { model.undoRemoval() }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 56)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: service.removalNotice)
        .background(.regularMaterial)
        .ignoresSafeArea(.container, edges: .top)
        .onAppear { DispatchQueue.main.async { searchFocused = true } }
        .onChange(of: model.presentationID) { _, _ in
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(s.clipboardHistorySearchPlaceholder, text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($searchFocused)
                Button(action: showTypeMenu) {
                    HStack(spacing: 5) {
                        Image(systemName: model.filter.symbol)
                        Text(model.filter.title(s))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .background(ClipboardHistoryMenuAnchor { model.typeMenuAnchor = $0 })
                }
                .buttonStyle(.plain)
                .help("⌘P")
            }
            .padding(.leading, 11)
            .padding(.trailing, 3)
            .frame(height: 34)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            HStack(spacing: 0) {
                ClipboardHistoryIconButton(symbol: "ellipsis", help: "\(s.clipboardHistoryActions)  ⌘K",
                                           action: showActions)
                    .background(ClipboardHistoryMenuAnchor { model.actionsAnchor = $0 })
                    .disabled(model.selected == nil)
                Divider()
                    .frame(height: 16)
                ClipboardHistoryIconButton(
                    symbol: model.isExpanded ? "arrow.down.forward.and.arrow.up.backward"
                        : "arrow.up.backward.and.arrow.down.forward",
                    help: model.isExpanded ? s.clipboardHistoryShowList : s.clipboardHistoryExpand
                ) {
                    model.isExpanded.toggle()
                    searchFocused = true
                }
            }
            .frame(height: 34)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    /// One chip per scope; snippet and Finder folder chips join this row.
    private var chips: some View {
        HStack(spacing: 6) {
            ForEach(ClipboardHistoryScope.allCases, id: \.self) { scope in
                ClipboardHistoryChip(title: scope.title(s), symbol: scope.symbol, isOn: model.scope == scope) {
                    model.scope = scope
                    searchFocused = true
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var content: some View {
        if let problem = service.storeProblem {
            ClipboardHistoryProblemView(problem: problem, fileURL: service.storeProblemItemURL)
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let results = model.results
            if let selected = model.selected {
                HStack(spacing: 0) {
                    if !model.isExpanded {
                        list(results, selectedID: selected.id)
                            .frame(width: ClipboardHistoryPlacement.listWidth)
                    }
                    ClipboardHistoryPreviewPane(item: selected, media: media) { pasteButton }
                        .id(selected.id)
                        .background(Color.primary.opacity(0.035),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08)))
                        .padding(.leading, model.isExpanded ? 10 : 2)
                        .padding([.top, .trailing, .bottom], 10)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: emptySymbol)
                        .font(.system(size: 27, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(emptyMessage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var emptySymbol: String {
        if model.scope != .history { return model.scope.symbol }
        switch model.filter {
        case .all: return "doc.on.clipboard"
        case .only(let kind): return kind.symbol
        }
    }

    private var emptyMessage: String {
        if !ClipboardHistorySearch.searchTokens(for: model.query).isEmpty { return s.clipboardHistoryNoMatches }
        if model.scope == .pinned { return s.clipboardHistoryEmptyPinned }
        switch model.filter {
        case .all: return s.clipboardHistoryEmpty
        case .only(let kind): return kind.empty(s)
        }
    }

    private func list(_ results: [ClipboardHistoryItem], selectedID: UUID) -> some View {
        let tokens = ClipboardHistorySearch.searchTokens(for: model.query)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id(Self.topID)
                    if tokens.isEmpty {
                        ForEach(Self.sections(results)) { group in
                            Text(group.section.title(s))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.top, 8)
                                .padding(.bottom, 4)
                            rows(group.items, tokens: tokens, selectedID: selectedID)
                        }
                    } else {
                        rows(results, tokens: tokens, selectedID: selectedID)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
            .onChange(of: model.selectionID) { _, _ in
                if let id = model.selected?.id { proxy.scrollTo(id) }
            }
            .onChange(of: model.presentationID) { _, _ in
                proxy.scrollTo(Self.topID, anchor: .top)
            }
            // Back from the expanded detail, the list is new: show the selection.
            .onAppear {
                if let id = model.selected?.id { proxy.scrollTo(id) }
            }
        }
    }

    private func rows(_ items: [ClipboardHistoryItem], tokens: [String], selectedID: UUID) -> some View {
        ForEach(items) { item in
            ClipboardHistoryRow(item: item, tokens: tokens, isSelected: item.id == selectedID,
                                strings: s, media: media,
                                select: { model.select(item.id) },
                                perform: { service.perform($0, on: item) })
                .background(ClipboardHistoryRowMarkerView(item: item, markers: model.rowMarkers))
                .id(item.id)
        }
    }

    private struct SectionGroup: Identifiable {
        let section: ClipboardHistorySection
        let items: [ClipboardHistoryItem]
        var id: ClipboardHistorySection { section }
    }

    private static func sections(_ items: [ClipboardHistoryItem]) -> [SectionGroup] {
        let now = Date()
        let calendar = Calendar.current
        var buckets: [ClipboardHistorySection: [ClipboardHistoryItem]] = [:]
        for item in items {
            buckets[ClipboardHistorySections.section(for: item.entry, now: now, calendar: calendar), default: []]
                .append(item)
        }
        return ClipboardHistorySection.allCases.compactMap { section in
            buckets[section].map { SectionGroup(section: section, items: $0) }
        }
    }

    private var pasteButton: some View {
        Button {
            if let selected = model.selected { service.perform(.paste, on: selected) }
        } label: {
            HStack(spacing: 6) {
                Text(service.pasteTargetName.map { String(format: s.clipboardHistoryPasteToFormat, $0) }
                     ?? s.clipboardHistoryCopy)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                ClipboardHistoryKeyCap(text: "↵")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.08), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

private struct ClipboardHistoryIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct ClipboardHistoryChip: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(isOn ? Color.primary : Color.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(isOn ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.05), in: Capsule())
            .overlay(Capsule().strokeBorder(isOn ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Marks a row's frame. It takes no clicks: they stay the row's.
private struct ClipboardHistoryRowMarkerView: NSViewRepresentable {
    let item: ClipboardHistoryItem
    let markers: NSHashTable<ClipboardHistoryRowMarker>

    func makeNSView(context: Context) -> ClipboardHistoryRowMarker {
        let marker = ClipboardHistoryRowMarker()
        marker.item = item
        markers.add(marker)
        return marker
    }

    func updateNSView(_ marker: ClipboardHistoryRowMarker, context: Context) {
        marker.item = item
    }

    static func dismantleNSView(_ marker: ClipboardHistoryRowMarker, coordinator: ()) {
        marker.item = nil
    }
}

final class ClipboardHistoryRowMarker: NSView {
    var item: ClipboardHistoryItem?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct ClipboardHistoryMenuAnchor: NSViewRepresentable {
    let register: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        register(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// After a delete: how many went, and Undo (also Command-Z) while the window
/// is open. After an undo: how many came back, or why the pins kept them out.
private struct ClipboardHistoryNoticeBar: View {
    let notice: ClipboardHistoryRemovalNotice
    let strings: Strings
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: notice == .pinsFull ? "pin.slash" : notice.offersUndo ? "trash" : "arrow.uturn.backward")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(notice == .pinsFull ? Color.orange : Color.secondary)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            if notice.offersUndo {
                Button(action: undo) {
                    HStack(spacing: 5) {
                        Text(strings.clipboardHistoryUndo)
                            .font(.system(size: 12, weight: .semibold))
                        ClipboardHistoryKeyCap(text: "⌘Z")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
    }

    private var message: String {
        switch notice {
        case .removed(let count):
            return count == 1 ? strings.clipboardHistoryRemovedOne
                : String(format: strings.clipboardHistoryRemovedFormat, count.formatted())
        case .restored(let count):
            return count == 1 ? strings.clipboardHistoryRestoredOne
                : String(format: strings.clipboardHistoryRestoredFormat, count.formatted())
        case .pinsFull:
            return strings.clipboardHistoryUndoPinsFull
        }
    }
}

private struct ClipboardHistoryKeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(minWidth: 17, minHeight: 17)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.4)))
    }
}

private struct ClipboardHistoryRow: View {
    let item: ClipboardHistoryItem
    let tokens: [String]
    let isSelected: Bool
    let strings: Strings
    let media: ClipboardHistoryMedia
    let select: () -> Void
    let perform: (ClipboardHistoryAction) -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            leading
                .frame(width: 22, height: 22)
            highlighted(title)
                .font(.system(size: 12.5))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if item.entry.isPinned, !tokens.isEmpty {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            ClipboardHistoryAgeText(copiedAt: item.entry.copiedAt, strings: strings)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(minHeight: 36)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.12)
                      : isHovered ? Color.primary.opacity(0.05) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .gesture(TapGesture(count: 2).onEnded { perform(.paste) })
        .simultaneousGesture(TapGesture().onEnded(select))
        .contextMenu {
            ForEach(ClipboardHistoryAction.allCases.filter { $0.applies(to: item.entry.content) }, id: \.self) { action in
                if action == .delete || action == .showInFinder { Divider() }
                Button(action.title(for: item.entry, strings), role: action == .delete ? .destructive : nil) {
                    perform(action)
                }
            }
        }
    }

    private var sourceIcon: NSImage? {
        item.entry.source.map { ClipboardHistorySourceApp.info(for: $0).icon }
    }

    /// Text shows the app it was copied from; a picture, a file or a colour
    /// keeps its own look and wears that app as a badge.
    @ViewBuilder
    private var leading: some View {
        switch item.entry.content {
        case .image:
            ClipboardHistoryPictureView(item: item, size: .row, media: media, contentMode: .fill)
                .frame(width: 22, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(alignment: .bottomTrailing) { badge }
        case .file:
            ClipboardHistoryPictureView(item: item, size: .row, media: media)
                .overlay(alignment: .bottomTrailing) { badge }
        case .text(let text):
            if item.kind == .color, let color = ClipboardHistoryColor.parse(text) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(color.swiftUIColor)
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.15)))
                    .frame(width: 18, height: 18)
                    .frame(width: 22, height: 22)
                    .overlay(alignment: .bottomTrailing) { badge }
            } else if let sourceIcon {
                Image(nsImage: sourceIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: item.kind.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var badge: some View {
        if let sourceIcon {
            Image(nsImage: sourceIcon)
                .resizable()
                .interpolation(.high)
                .frame(width: 13, height: 13)
                .offset(x: 4, y: 4)
        }
    }

    private var title: String {
        if case .image = item.entry.content { return item.kind.title(strings) }
        return item.entry.preview
    }

    /// Searched and styled only as far as a row can show, so typing in a
    /// history of long texts stays cheap.
    private func highlighted(_ string: String) -> Text {
        guard !tokens.isEmpty else { return Text(string) }
        let visible = string.count > 500 ? String(string.prefix(500)) + "…" : string
        var attributed = AttributedString(visible)
        for range in ClipboardHistorySearch.highlightRanges(in: visible, tokens: tokens) {
            guard let attributedRange = Range(range, in: attributed) else { continue }
            attributed[attributedRange].foregroundColor = .accentColor
            attributed[attributedRange].font = .system(size: 12.5, weight: .semibold)
        }
        return Text(attributed)
    }
}

/// Shown in the window and in Settings while the history file cannot be
/// used. The only action is to show the file; FixDock never repairs, moves
/// or deletes it.
struct ClipboardHistoryProblemView: View {
    let problem: ClipboardHistoryStoreProblem
    let fileURL: URL?
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let s = l10n.s
        VStack(alignment: .leading, spacing: 8) {
            Label(s.clipboardHistoryStoreProblemTitle, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(problem.message(s))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let fileURL, problem != .noContainer {
                Button(s.clipboardHistoryRevealFile) {
                    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                }
            }
        }
    }
}

extension ClipboardHistoryStoreProblem {
    func message(_ s: Strings) -> String {
        switch self {
        case .noContainer: return s.clipboardHistoryProblemNoContainer
        case .unreadable(let reason): return String(format: s.clipboardHistoryProblemUnreadableFormat, reason)
        case .notARegularFile: return s.clipboardHistoryProblemNotAFile
        case .tooLarge: return s.clipboardHistoryProblemTooLarge
        case .newerFormat: return s.clipboardHistoryProblemNewerFormat
        case .undecodable: return s.clipboardHistoryProblemDamaged
        case .imagesWithoutHistory: return s.clipboardHistoryProblemImagesWithoutHistory
        case .imageFolderNotAFolder: return s.clipboardHistoryProblemImageFolderNotAFolder
        }
    }
}

extension ClipboardHistoryRetention {
    func label(_ s: Strings) -> String {
        switch self {
        case .forever: return s.clipboardHistoryRetentionForever
        case .oneDay: return s.clipboardHistoryRetentionOneDay
        case .week, .month, .quarter: return String(format: s.clipboardHistoryRetentionDaysFormat, rawValue)
        }
    }
}
