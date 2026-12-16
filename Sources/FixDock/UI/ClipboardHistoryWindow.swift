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

    /// Command-K or the ... button: opens the actions for the selection (or
    /// for several picks), or closes them.
    private func toggleCommands() {
        guard model.commands == nil else {
            model.commands = nil
            return
        }
        model.lengthField = nil
        let s = L10n.shared.s
        var commands: [ClipboardHistoryCommand] = []
        let picks = model.picks
        if !picks.isEmpty {
            for action in ClipboardHistoryAction.forSeveral {
                commands.append(ClipboardHistoryCommand(title: action.title(forSeveral: picks, s),
                                                        run: .several(action, picks), startsGroup: action == .delete))
            }
            commands.append(ClipboardHistoryCommand(title: s.clipboardHistoryClearSelection, run: .clearPicks,
                                                    startsGroup: true))
        } else if let selected = model.selected {
            // With nothing selected (an empty temporary history) only the switch.
            for action in ClipboardHistoryAction.allCases where action.applies(to: selected.entry) {
                commands.append(ClipboardHistoryCommand(title: action.title(for: selected.entry, s),
                                                        run: .entry(action, selected),
                                                        startsGroup: action == .delete || action == .showInFinder,
                                                        isEnabled: action.isEnabled(for: selected.entry)))
            }
        }
        commands.append(ClipboardHistoryCommand(
            title: service.isTemporary ? s.clipboardHistoryTemporaryEnd : s.clipboardHistoryTemporaryStart,
            run: .temporarySwitch, startsGroup: true))
        model.commands = ClipboardHistoryCommandMenu(commands: commands)
    }

    private func run(_ command: ClipboardHistoryCommand) {
        guard command.isEnabled else { return NSSound.beep() }
        model.commands = nil
        // After the actions have closed, as a menu item ran, so the temporary
        // history's questions are not under them.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch command.run {
            case .entry(let action, let item): self.service.perform(action, on: item)
            case .several(let action, let items): self.service.perform(action, onSeveral: items)
            case .clearPicks: self.model.clearPicks()
            case .temporarySwitch: ClipboardHistoryTemporaryFlow.toggle(reopenWindow: true)
            }
        }
    }

    /// A key while the actions are open; false leaves it to their search
    /// field. As in a menu, a command's own shortcut runs it and the window's
    /// other keys do nothing.
    private func commandKey(_ action: ClipboardHistoryKeyAction?, keyCode: UInt16) -> Bool {
        switch action {
        case .move(let step)?:
            model.commands?.move(step)
        case .choose(.paste)?:
            guard let command = model.commands?.highlighted else {
                NSSound.beep()
                return true
            }
            run(command)
        case .close?:
            if model.commands?.escape() == true { model.commands = nil }
        case .showActions?:
            model.commands = nil
        case .undo?:
            return false
        case nil:
            // Tab would take the focus out of the search field.
            return keyCode == Self.tabKey
        case .choose(.copyOnly)?, .extend?, .togglePin?, .namePin?, .movePin?, .remove?, .edit?, .showTypeMenu?,
             .showLengthFilter?:
            if let wanted = action.flatMap(Self.commandAction),
               let command = model.commands?.commands.first(where: { $0.action == wanted }) {
                run(command)
            }
        }
        return true
    }

    private static let tabKey: UInt16 = 48

    /// The command a window key stands for in the actions' list.
    private static func commandAction(_ key: ClipboardHistoryKeyAction) -> ClipboardHistoryAction? {
        switch key {
        case .choose(.copyOnly): return .copyOnly
        case .togglePin: return .togglePin
        case .namePin: return .namePin
        case .movePin(let step): return step < 0 ? .movePinUp : .movePinDown
        case .remove: return .delete
        case .edit: return .edit
        default: return nil
        }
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
            let action = ClipboardHistoryKeyAction.action(
                keyCode: event.keyCode,
                modifiers: Self.modifiers(event.modifierFlags),
                key: event.charactersIgnoringModifiers?.lowercased())
            if self.model.commands != nil { return self.commandKey(action, keyCode: event.keyCode) ? nil : event }
            // While a pin is being named every key is the name field's but
            // Return, which keeps the name, and Escape, which leaves it.
            if self.model.naming != nil {
                switch action {
                case .choose(.paste)?: self.model.commitNaming()
                case .close?: self.model.cancelNaming()
                default: return event
                }
                return nil
            }
            // While a character count is typed, Tab goes to the other bound,
            // Return, Escape and Shift-Command-P close it, and the rest is the field's.
            if let field = self.model.lengthField {
                if event.keyCode == Self.tabKey {
                    self.model.lengthField = field == .minimum ? .maximum : .minimum
                    return nil
                }
                switch action {
                case .choose(.paste)?, .close?, .showLengthFilter?: self.model.lengthField = nil
                default: return event
                }
                return nil
            }
            // A Finder folder's files: Return and Command-Return paste or
            // copy, arrows move, Escape closes; the history's keys do nothing.
            if self.model.finderFolder != nil {
                switch action {
                case .choose(let how)?:
                    guard let file = self.model.selectedFinderFile else {
                        NSSound.beep()
                        return nil
                    }
                    self.service.chooseRecentFile(file, how)
                case .move(let step)?: self.model.moveFinder(step)
                case .close?: self.service.hideWindow()
                case nil, .undo?: return event
                default: NSSound.beep()
                }
                return nil
            }
            guard let action else { return event }
            // With nothing to take back, Command-Z stays the search field's.
            if action == .undo, !self.service.canUndoRemoval { return event }
            switch action {
            case .choose(let how): self.perform(how == .paste ? .paste : .copyOnly)
            case .move(let step): self.model.move(step)
            case .extend(let step): self.model.extend(step)
            case .togglePin: self.perform(.togglePin)
            case .namePin: self.perform(.namePin)
            case .movePin(let step): self.perform(step < 0 ? .movePinUp : .movePinDown)
            case .remove: self.model.removeSelected()
            case .undo: self.model.undoRemoval()
            case .edit: self.edit()
            // Escape first lets go of several picked entries.
            case .close:
                if self.model.picks.isEmpty { self.service.hideWindow() } else { self.model.clearPicks() }
            case .showActions: self.toggleCommands()
            case .showTypeMenu: DispatchQueue.main.async { self.showTypeMenu() }
            case .showLengthFilter: self.model.showLengthFilter()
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
        // A pin pressed while the list is not searched moves among the pins
        // instead, until the pointer leaves the window: then it is dragged out.
        let leftMouse: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: leftMouse) { [weak self] event in
            guard let self else { return event }
            switch event.type {
            case .leftMouseDown:
                self.press = nil
                if event.window === self.panel, !self.menuIsOpen, self.model.commands == nil,
                   let item = self.model.row(at: event.locationInWindow) {
                    // Command-click picks the row or lets it go; the row
                    // never sees the press.
                    if Self.modifiers(event.modifierFlags) == [.command] {
                        self.model.toggle(item.id)
                        return nil
                    }
                    self.press = (item, event.locationInWindow)
                }
            case .leftMouseDragged:
                if let drag = self.model.pinDrag {
                    if self.mouseIsInside {
                        if let row = self.model.row(at: event.locationInWindow), row.entry.isPinned {
                            self.model.dragPin(over: row.id)
                        }
                    } else {
                        self.model.cancelPinDrag()
                        if let item = self.service.items([drag.id]).first { _ = self.beginDrag(item, with: event) }
                    }
                    return nil
                }
                guard let press = self.press, event.window === self.panel,
                      ClipboardHistoryDrag.startsDrag(from: press.at, to: event.locationInWindow) else { break }
                self.press = nil
                if press.item.entry.isPinned, self.model.canMovePins {
                    self.model.beginPinDrag(press.item.id)
                    return nil
                }
                if self.beginDrag(press.item, with: event) { return nil }
            case .leftMouseUp:
                self.press = nil
                if let drag = self.model.cancelPinDrag() {
                    if drag.target != drag.id { self.service.movePin(drag.id, to: drag.target) }
                    self.model.select(drag.id)
                    return nil
                }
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
        let picks = model.picks
        if !picks.isEmpty { return service.perform(action, onSeveral: picks) }
        guard let selected = model.selected, action.applies(to: selected.entry) else { return }
        service.perform(action, on: selected)
    }

    /// Command-E: one text in its own editor window, or one picture in the
    /// screenshot editor.
    private func edit() {
        guard model.picks.isEmpty, let selected = model.selected,
              ClipboardHistoryAction.edit.applies(to: selected.entry) else { return NSSound.beep() }
        service.perform(.edit, on: selected)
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
        model.cancelPinDrag()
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
            showActions: { [weak self] in self?.toggleCommands() },
            runCommand: { [weak self] in self?.run($0) })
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
        didSet { if query != oldValue { selection.refocus() } }
    }
    @Published var filter: ClipboardHistoryFilter = .all {
        didSet { if filter != oldValue { selection.refocus() } }
    }
    @Published var scope: ClipboardHistoryScope = .history {
        didSet { if scope != oldValue { selection.refocus() } }
    }
    /// A Finder folder chip's folder, listed instead of the history while chosen.
    @Published private(set) var finderFolder: UUID?
    /// Its listing, nil while it is read.
    @Published private(set) var finderListing: ClipboardHistoryRecentListing?
    @Published private(set) var finderFocus: URL?
    /// The character-count filter; like the type, it lasts until the window closes.
    @Published var lengthRange = ClipboardHistoryLengthRange() {
        didSet { if lengthRange != oldValue { selection.refocus() } }
    }
    /// The bound being typed while the character-count editor is open.
    @Published var lengthField: ClipboardHistoryLengthField?
    private var characterCounts = ClipboardHistoryCharacterCounts()
    /// The detail takes the list's room too; keys still move the selection.
    @Published var isExpanded = false
    /// The highlight, and the entries picked with Shift-arrows or
    /// Command-click; picks outside the results stay picked.
    @Published private(set) var selection = ClipboardHistorySelection()
    @Published private(set) var presentationID = UUID()
    @Published private(set) var isPresented = false
    /// The pin being named (Command-R) and the name typed so far.
    @Published private(set) var naming: UUID?
    @Published var pinNameDraft = ""
    /// A pin dragged within the list, and the pin whose place it would take.
    @Published private(set) var pinDrag: ClipboardHistoryPinDrag?
    /// One marker per row on screen, for finding the row a press began on.
    let rowMarkers = NSHashTable<ClipboardHistoryRowMarker>.weakObjects()
    /// The actions (Command-K) while they are open.
    @Published var commands: ClipboardHistoryCommandMenu?
    weak var typeMenuAnchor: NSView?
    private unowned let service: ClipboardHistoryService

    init(service: ClipboardHistoryService) {
        self.service = service
    }

    var results: [ClipboardHistoryItem] {
        let results = service.results(matching: query, filter: filter)
        guard scope != .history || lengthRange.isActive else { return results }
        return results.filter {
            scope.admits($0.entry) && lengthRange.admits(characters: characterCounts.characters(of: $0.entry))
        }
    }

    /// A scope chip: back to the history.
    func show(_ scope: ClipboardHistoryScope) {
        finderFolder = nil
        finderListing = nil
        self.scope = scope
    }

    /// A Finder folder chip: lists the folder anew each time it is chosen.
    func show(_ folder: ClipboardHistoryRecentFolder) {
        finderFolder = folder.id
        finderListing = nil
        finderFocus = nil
        ClipboardHistoryRecentFolders.shared.listing(of: folder) { [weak self] listing in
            guard let self, self.finderFolder == folder.id else { return }
            self.finderListing = listing
        }
    }

    /// The folder's files whose names match the search.
    var finderFiles: [ClipboardHistoryRecentFile] {
        guard case .files(let files)? = finderListing else { return [] }
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? files : files.filter { $0.name.localizedStandardContains(query) }
    }

    var selectedFinderFile: ClipboardHistoryRecentFile? {
        let files = finderFiles
        return files.first { $0.url == finderFocus } ?? files.first
    }

    func selectFinderFile(_ url: URL) {
        finderFocus = url
    }

    func moveFinder(_ step: Int) {
        let files = finderFiles
        guard !files.isEmpty else { return }
        let current = files.firstIndex { $0.url == selectedFinderFile?.url } ?? 0
        finderFocus = files[min(max(current + step, 0), files.count - 1)].url
    }

    /// The type and the character count when set, each shown as a chip.
    var activeFilters: [ClipboardHistoryActiveFilter] {
        ClipboardHistoryActiveFilter.list(kind: filter, length: lengthRange)
    }

    func clear(_ active: ClipboardHistoryActiveFilter) {
        switch active {
        case .kind: filter = .all
        case .length: lengthRange = ClipboardHistoryLengthRange()
        }
    }

    /// Every filter goes; the search and the chip stay.
    func clearFilters() {
        filter = .all
        lengthRange = ClipboardHistoryLengthRange()
        lengthField = nil
    }

    /// How many entries the search and the chip find that the filters hide.
    var hiddenByFilters: Int {
        guard !activeFilters.isEmpty else { return 0 }
        let found = service.results(matching: query, filter: .all).filter { scope.admits($0.entry) }
        return found.count - results.count
    }

    /// Shift-Command-P or the character-count button: the editor, at its lower bound.
    func showLengthFilter() {
        commands = nil
        naming = nil
        lengthField = .minimum
    }

    /// The highlighted entry, or, when it left the results, the first pick
    /// shown or else the first result.
    var selected: ClipboardHistoryItem? {
        let results = results
        if let item = results.first(where: { $0.id == selection.focus }) { return item }
        if selection.isMultiple, let item = results.first(where: { selection.picked.contains($0.id) }) { return item }
        return results.first
    }

    /// Two or more picked entries still in the history, in the order picked;
    /// empty for a single selection.
    var picks: [ClipboardHistoryItem] {
        guard selection.isMultiple else { return [] }
        let items = service.items(selection.picked)
        return items.count > 1 ? items : []
    }

    func move(_ step: Int) {
        let results = results
        guard !results.isEmpty else { return }
        let current = results.firstIndex { $0.id == selected?.id } ?? 0
        selection.select(results[min(max(current + step, 0), results.count - 1)].id)
    }

    func select(_ id: UUID?) {
        naming = nil
        selection.select(id)
    }

    /// Starts naming a pin, with the name it has.
    func beginNaming(_ id: UUID) {
        guard let entry = service.entries.first(where: { $0.id == id }), entry.isPinned else { return NSSound.beep() }
        selection.select(id)
        pinNameDraft = entry.pinName ?? ""
        naming = id
    }

    func commitNaming() {
        guard let id = naming else { return }
        naming = nil
        service.setPinName(pinNameDraft, for: id)
    }

    func cancelNaming() {
        naming = nil
    }

    /// Pins move by drag only in the list as it stands, not in search results.
    var canMovePins: Bool { ClipboardHistorySearch.searchTokens(for: query).isEmpty }

    func beginPinDrag(_ id: UUID) {
        naming = nil
        pinDrag = ClipboardHistoryPinDrag(id: id, target: id)
    }

    func dragPin(over target: UUID) {
        guard let drag = pinDrag, drag.target != target else { return }
        pinDrag = ClipboardHistoryPinDrag(id: drag.id, target: target)
    }

    /// Ends the drag and hands back where it was going.
    @discardableResult
    func cancelPinDrag() -> ClipboardHistoryPinDrag? {
        defer { if pinDrag != nil { pinDrag = nil } }
        return pinDrag
    }

    /// Shift-Down or Shift-Up.
    func extend(_ step: Int) {
        prunePicks()
        selection.extend(step, in: results.map(\.id), current: selected?.id)
    }

    /// Command-click.
    func toggle(_ id: UUID) {
        prunePicks()
        selection.toggle(id, current: selected?.id)
    }

    func clearPicks() {
        selection.clear()
    }

    private func prunePicks() {
        selection.prune(existing: Set(service.entries.map(\.id)))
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

    /// The highlight stays where the removed entry was, or where the first
    /// removed pick shown was. Picks go in one step, one undo.
    func removeSelected() {
        let picks = picks
        guard let first = picks.first ?? selected else { return }
        let removed = picks.isEmpty ? [first.id] : picks.map(\.id)
        let position = results.firstIndex { removed.contains($0.id) } ?? 0
        if picks.isEmpty {
            service.perform(.delete, on: first)
        } else {
            service.perform(.delete, onSeveral: picks)
        }
        let remaining = results
        selection.select(remaining.isEmpty ? nil : remaining[min(position, remaining.count - 1)].id)
    }

    /// The highlight goes to what came back.
    func undoRemoval() {
        let restored = service.undoRemoval()
        if let first = results.first(where: { restored.contains($0.id) }) { selection.select(first.id) }
    }

    func reset() {
        query = ""
        filter = .all
        show(.history)
        lengthRange = ClipboardHistoryLengthRange()
        lengthField = nil
        characterCounts = ClipboardHistoryCharacterCounts()
        isExpanded = false
        naming = nil
        pinDrag = nil
        commands = nil
        selection = ClipboardHistorySelection()
        presentationID = UUID()
        isPresented = true
    }

    func dismiss() {
        isPresented = false
        commands = nil
        lengthField = nil
    }
}

enum ClipboardHistoryLengthField: Hashable {
    case minimum, maximum
}

struct ClipboardHistoryPinDrag: Equatable {
    let id: UUID
    let target: UUID
}

struct ClipboardHistoryWindowView: View {
    @ObservedObject var model: ClipboardHistoryWindowModel
    @ObservedObject var service: ClipboardHistoryService
    let media: ClipboardHistoryMedia
    let showTypeMenu: () -> Void
    let showActions: () -> Void
    let runCommand: (ClipboardHistoryCommand) -> Void
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var recentFolders = ClipboardHistoryRecentFolders.shared
    @FocusState private var searchFocused: Bool
    @FocusState private var nameFocused: Bool
    @FocusState private var lengthFocus: ClipboardHistoryLengthField?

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
            if model.isPresented, model.naming != nil {
                namingBar
                    .padding(.horizontal, 24)
                    .padding(.bottom, 56)
            } else if model.isPresented, let notice = service.removalNotice {
                // Above the detail's footer, so the paste button stays in view.
                ClipboardHistoryNoticeBar(notice: notice, strings: s) { model.undoRemoval() }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 56)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topTrailing) { lengthLayer }
        .overlay(alignment: .topTrailing) { commandsLayer }
        .animation(.easeOut(duration: 0.15), value: service.removalNotice)
        .background(.regularMaterial)
        .ignoresSafeArea(.container, edges: .top)
        .onAppear { DispatchQueue.main.async { searchFocused = true } }
        .onChange(of: model.presentationID) { _, _ in
            DispatchQueue.main.async { searchFocused = true }
        }
        .onChange(of: model.naming) { _, naming in
            DispatchQueue.main.async {
                if naming != nil { nameFocused = true } else { searchFocused = true }
            }
        }
        .onChange(of: model.lengthField) { _, field in
            DispatchQueue.main.async {
                if let field { lengthFocus = field } else { searchFocused = true }
            }
        }
        // A click in the other bound's field.
        .onChange(of: lengthFocus) { _, focus in
            if let focus, model.lengthField != nil, model.lengthField != focus { model.lengthField = focus }
        }
        // A click elsewhere leaves the name as it was.
        .onChange(of: nameFocused) { _, focused in
            if !focused, model.naming != nil { model.cancelNaming() }
        }
        // The actions' own field takes the typing while they are open.
        .onChange(of: model.commands == nil) { _, closed in
            if closed {
                DispatchQueue.main.async { searchFocused = true }
            } else {
                searchFocused = false
            }
        }
    }

    /// Command-K, under the ... button. A click beside the actions closes
    /// them, as beside a menu.
    @ViewBuilder
    private var commandsLayer: some View {
        if model.isPresented, let menu = model.commands {
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { model.commands = nil }
                ClipboardHistoryCommandPalette(menu: menu, strings: s,
                                               search: { model.commands?.query = $0 },
                                               highlight: { model.commands?.highlight(at: $0) },
                                               run: runCommand)
                    .padding(.top, 50)
                    .padding(.trailing, 12)
            }
        }
    }

    /// Shift-Command-P: the fewest and the most characters, under the
    /// character-count button. A click beside it closes it.
    @ViewBuilder
    private var lengthLayer: some View {
        if model.isPresented, model.lengthField != nil {
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { model.lengthField = nil }
                lengthEditor
                    .padding(.top, 50)
                    .padding(.trailing, 88)
            }
        }
    }

    private var lengthEditor: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(s.clipboardHistoryLengthTitle)
                .font(.system(size: 12, weight: .semibold))
            HStack(alignment: .bottom, spacing: 8) {
                lengthBound(s.clipboardHistoryLengthMinimum, \.minimum, field: .minimum)
                Text("–")
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 4)
                lengthBound(s.clipboardHistoryLengthMaximum, \.maximum, field: .maximum)
            }
            Text(s.clipboardHistoryLengthCaption)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 260, alignment: .leading)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
    }

    private func lengthBound(_ label: String, _ bound: WritableKeyPath<ClipboardHistoryLengthRange, Int?>,
                             field: ClipboardHistoryLengthField) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField(s.clipboardHistoryLengthNoLimit, text: Binding(
                get: { model.lengthRange[keyPath: bound].map(String.init) ?? "" },
                set: { model.lengthRange[keyPath: bound] = ClipboardHistoryLengthRange.bound(from: $0) }))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12).monospacedDigit())
                .focused($lengthFocus, equals: field)
        }
    }

    private func lengthTitle(_ range: ClipboardHistoryLengthRange) -> String {
        switch (range.minimum, range.maximum) {
        case let (minimum?, maximum?):
            return String(format: s.clipboardHistoryLengthBetweenFormat, minimum.formatted(), maximum.formatted())
        case let (minimum?, nil): return String(format: s.clipboardHistoryLengthAtLeastFormat, minimum.formatted())
        case let (nil, maximum?): return String(format: s.clipboardHistoryLengthAtMostFormat, maximum.formatted())
        case (nil, nil): return s.clipboardHistoryLengthFilter
        }
    }

    /// Command-R: the pin's name, kept with Return.
    private var namingBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "pin.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField(s.clipboardHistoryPinNamePlaceholder, text: $model.pinNameDraft)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($nameFocused)
                .onChange(of: model.pinNameDraft) { _, draft in
                    let limit = ClipboardHistoryEntry.maxPinNameCharacters
                    if draft.count > limit { model.pinNameDraft = String(draft.prefix(limit)) }
                }
            Text(s.clipboardHistoryPinNameHint)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.accentColor.opacity(0.5)))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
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
                Button {
                    if model.lengthField == nil { model.showLengthFilter() } else { model.lengthField = nil }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "textformat.size")
                        Text(lengthTitle(model.lengthRange))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(model.lengthRange.isActive ? Color.accentColor : Color.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(s.clipboardHistoryLengthTitle)  ⇧⌘P")
            }
            .padding(.leading, 11)
            .padding(.trailing, 3)
            .frame(height: 34)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            HStack(spacing: 0) {
                ClipboardHistoryIconButton(symbol: "ellipsis", help: "\(s.clipboardHistoryActions)  ⌘K",
                                           action: showActions)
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
    /// Several picked entries are counted at its end.
    private var chips: some View {
        HStack(spacing: 6) {
            ForEach(ClipboardHistoryScope.allCases, id: \.self) { scope in
                ClipboardHistoryChip(title: scope.title(s), symbol: scope.symbol,
                                     isOn: model.finderFolder == nil && model.scope == scope) {
                    model.show(scope)
                    searchFocused = true
                }
            }
            ForEach(recentFolders.folders) { folder in
                ClipboardHistoryChip(title: folder.name, symbol: "folder", isOn: model.finderFolder == folder.id) {
                    model.show(folder)
                    searchFocused = true
                }
                .help((folder.path as NSString).abbreviatingWithTildeInPath)
            }
            let active = model.activeFilters
            if !active.isEmpty {
                Divider()
                    .frame(height: 14)
                ForEach(active, id: \.self) { filter in
                    ClipboardHistoryFilterChip(title: title(of: filter), symbol: symbol(of: filter),
                                               removeTitle: s.clipboardHistoryRemoveFilter) {
                        model.clear(filter)
                        searchFocused = true
                    }
                }
                clearFiltersButton
            }
            Spacer(minLength: 0)
            if service.isTemporary {
                Label(s.clipboardHistoryTemporaryOn, systemImage: "clock.badge.exclamationmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.14), in: Capsule())
                    .help(s.clipboardHistoryTemporaryBadgeHelp)
            }
            let picks = model.picks
            if !picks.isEmpty {
                let shown = Set(model.results.map(\.id))
                ClipboardHistoryPicksLine(count: picks.count, hidden: picks.filter { !shown.contains($0.id) }.count,
                                          strings: s) {
                    model.clearPicks()
                    searchFocused = true
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var clearFiltersButton: some View {
        Button {
            model.clearFilters()
            searchFocused = true
        } label: {
            Text(s.clipboardHistoryClearFilters)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func title(of filter: ClipboardHistoryActiveFilter) -> String {
        switch filter {
        case .kind(let kind): return kind.title(s)
        case .length(let range): return lengthTitle(range)
        }
    }

    private func symbol(of filter: ClipboardHistoryActiveFilter) -> String {
        switch filter {
        case .kind(let kind): return kind.symbol
        case .length: return "textformat.size"
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.finderFolder != nil {
            finderContent
        } else if let problem = service.storeProblem {
            ClipboardHistoryProblemView(problem: problem, fileURL: service.storeProblemItemURL)
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let results = model.results
            let picks = model.picks
            if let selected = model.selected {
                HStack(spacing: 0) {
                    if !model.isExpanded {
                        list(results, selectedID: selected.id, picks: picks)
                            .frame(width: ClipboardHistoryPlacement.listWidth)
                    }
                    ClipboardHistoryPreviewPane(item: selected, media: media, readsImageText: service.readsImageText,
                                                copyImageText: { service.copyImageText(of: selected.entry) },
                                                editColor: { service.editColor(text: $0) },
                                                keepsFormatting: service.keepsFormatting,
                                                pasteFormatted: { service.perform(.pasteFormatted, on: selected) }) {
                        pasteButton(picks)
                    }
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
                    // The filters hide what the search found: say so, so nothing looks deleted.
                    let hidden = model.hiddenByFilters
                    if hidden > 0 {
                        Text(String(format: s.clipboardHistoryHiddenByFiltersFormat, hidden.formatted()))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        clearFiltersButton
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// A Finder folder's newest files, or why there are none to show.
    @ViewBuilder
    private var finderContent: some View {
        switch model.finderListing {
        case nil:
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .files?:
            if let selected = model.selectedFinderFile {
                HStack(spacing: 0) {
                    if !model.isExpanded {
                        finderList(model.finderFiles, selected: selected.url)
                            .frame(width: ClipboardHistoryPlacement.listWidth)
                    }
                    ClipboardHistoryRecentFilePane(file: selected) {
                        Button {
                            service.chooseRecentFile(selected, .paste)
                        } label: {
                            HStack(spacing: 6) {
                                Text(pasteTitle(count: 1))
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
                    .id(selected.url)
                    .background(Color.primary.opacity(0.035),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08)))
                    .padding(.leading, model.isExpanded ? 10 : 2)
                    .padding([.top, .trailing, .bottom], 10)
                }
            } else {
                finderNotice(symbol: "folder", ClipboardHistorySearch.searchTokens(for: model.query).isEmpty
                             ? s.clipboardHistoryRecentFoldersEmpty : s.clipboardHistoryNoMatches)
            }
        case .noAccess(let path)?:
            VStack(spacing: 10) {
                finderNotice(symbol: "lock.shield",
                             String(format: s.clipboardHistoryRecentFoldersNoAccessFormat,
                                    (path as NSString).abbreviatingWithTildeInPath))
                    .fixedSize(horizontal: false, vertical: true)
                Button(s.clipboardHistoryScreenshotFolderOpenSettings) {
                    Permissions.shared.openFilesAndFoldersSettings()
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .missing(let path)?:
            finderNotice(symbol: "questionmark.folder",
                         String(format: s.clipboardHistoryRecentFoldersMissingFormat,
                                (path as NSString).abbreviatingWithTildeInPath))
                .padding(24)
        case .off?:
            finderNotice(symbol: "folder", s.clipboardHistoryRecentFoldersOff)
                .padding(24)
        }
    }

    private func finderNotice(symbol: String, _ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 27, weight: .light))
                .foregroundStyle(.tertiary)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func finderList(_ files: [ClipboardHistoryRecentFile], selected: URL) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(files) { file in
                        ClipboardHistoryRecentFileRow(file: file, isSelected: file.url == selected, strings: s,
                                                      select: { model.selectFinderFile(file.url) },
                                                      paste: { service.chooseRecentFile(file, .paste) })
                            .id(file.url)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
            .onChange(of: selected) { _, url in proxy.scrollTo(url) }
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
        if !ClipboardHistorySearch.searchTokens(for: model.query).isEmpty || model.lengthRange.isActive {
            return s.clipboardHistoryNoMatches
        }
        if model.scope == .pinned { return s.clipboardHistoryEmptyPinned }
        switch model.filter {
        case .all: return s.clipboardHistoryEmpty
        case .only(let kind): return kind.empty(s)
        }
    }

    private func list(_ results: [ClipboardHistoryItem], selectedID: UUID,
                      picks: [ClipboardHistoryItem]) -> some View {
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
                            rows(group.items, tokens: tokens, selectedID: selectedID, picks: picks)
                        }
                    } else {
                        rows(results, tokens: tokens, selectedID: selectedID, picks: picks)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                // A row shown in both the day list and the search results was
                // otherwise carried over as it was, without the match marked.
                .id(tokens.isEmpty)
            }
            .onChange(of: model.selection.focus) { _, _ in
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

    private func rows(_ items: [ClipboardHistoryItem], tokens: [String], selectedID: UUID,
                      picks: [ClipboardHistoryItem]) -> some View {
        let picked = Set(picks.map(\.id))
        let drag = model.pinDrag
        let from = drag.flatMap { drag in items.firstIndex { $0.id == drag.id } }
        return ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            // Where a dragged pin would land: above this pin, or below it.
            let dropEdge: VerticalEdge? = drag.flatMap { drag in
                guard drag.target == item.id, drag.id != item.id, let from else { return nil }
                return from > index ? .top : .bottom
            }
            ClipboardHistoryRow(item: item, tokens: tokens, isSelected: item.id == selectedID,
                                picks: picked.contains(item.id) ? picks : [],
                                isDragged: drag?.id == item.id, dropEdge: dropEdge,
                                strings: s, media: media,
                                select: { model.select(item.id) },
                                perform: { service.perform($0, on: item) },
                                performOnPicks: { service.perform($0, onSeveral: picks) })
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

    private func pasteButton(_ picks: [ClipboardHistoryItem]) -> some View {
        Button {
            if !picks.isEmpty {
                service.perform(.paste, onSeveral: picks)
            } else if let selected = model.selected {
                service.perform(.paste, on: selected)
            }
        } label: {
            HStack(spacing: 6) {
                Text(pasteTitle(count: picks.count))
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

extension ClipboardHistoryWindowView {
    private func pasteTitle(count: Int) -> String {
        guard count > 1 else {
            return service.pasteTargetName.map { String(format: s.clipboardHistoryPasteToFormat, $0) }
                ?? s.clipboardHistoryCopy
        }
        let number = count.formatted()
        return service.pasteTargetName.map { String(format: s.clipboardHistoryPasteSeveralToFormat, number, $0) }
            ?? String(format: s.clipboardHistoryCopySeveralFormat, number)
    }
}

/// How many entries are picked, how many of them the list does not show,
/// and a button that lets them go (Escape does too).
private struct ClipboardHistoryPicksLine: View {
    let count: Int
    let hidden: Int
    let strings: Strings
    let clear: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.accentColor)
            Text(String(format: strings.clipboardHistorySelectedFormat, count.formatted()))
            if hidden > 0 {
                Text("·")
                    .foregroundStyle(.tertiary)
                Image(systemName: "eye.slash")
                    .foregroundStyle(.orange)
                Text(String(format: strings.clipboardHistorySelectedHiddenFormat, hidden.formatted()))
                    .foregroundStyle(.orange)
            }
            Button(action: clear) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("\(strings.clipboardHistoryClearSelection)  esc")
        }
        .font(.system(size: 11.5, weight: .medium))
        .lineLimit(1)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Color.accentColor.opacity(0.1), in: Capsule())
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

/// A filter that is on; its × turns it off.
private struct ClipboardHistoryFilterChip: View {
    let title: String
    let symbol: String
    let removeTitle: String
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(removeTitle)
            .accessibilityLabel("\(removeTitle): \(title)")
        }
        .foregroundStyle(Color.primary)
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(Color.accentColor.opacity(0.2), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.45)))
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

/// The actions (Command-K): a search field on top, then the commands that
/// match it, each with its shortcut. Keys reach them through the window's key
/// monitor; the field takes what is typed.
private struct ClipboardHistoryCommandPalette: View {
    let menu: ClipboardHistoryCommandMenu
    let strings: Strings
    let search: (String) -> Void
    let highlight: (Int) -> Void
    let run: (ClipboardHistoryCommand) -> Void

    var body: some View {
        let shown = menu.shown
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                ClipboardHistoryCommandField(placeholder: strings.clipboardHistoryActionsSearch,
                                             query: menu.query, change: search)
            }
            .padding(.horizontal, 11)
            .frame(height: 34)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                if shown.isEmpty {
                    Text(strings.clipboardHistoryActionsNoMatches)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                }
                ForEach(Array(shown.enumerated()), id: \.offset) { index, command in
                    if menu.query.isEmpty, command.startsGroup, index > 0 {
                        Divider()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                    }
                    row(command, isHighlighted: index == menu.highlightIndex)
                        .onHover { if $0 { highlight(index) } }
                }
            }
            .padding(5)
        }
        // Wide enough for the longest title, "Paste with Korean/English Keys Swapped".
        .frame(width: 330)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.2), radius: 10, y: 3)
    }

    private func row(_ command: ClipboardHistoryCommand, isHighlighted: Bool) -> some View {
        Button {
            run(command)
        } label: {
            HStack(spacing: 7) {
                if command.run == .temporarySwitch {
                    Image(systemName: "clock.badge.exclamationmark")
                        .font(.system(size: 11.5))
                }
                Text(command.title)
                    .lineLimit(1)
                Spacer(minLength: 12)
                if let shortcut = command.shortcut {
                    Text(shortcut)
                        .foregroundStyle(isHighlighted ? Color.white.opacity(0.85) : Color.secondary)
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(isHighlighted ? Color.white : Color.primary)
            // A command that cannot run here is dimmed, and highlighted
            // without the accent, as a menu shows a disabled item.
            .opacity(command.isEnabled ? 1 : 0.4)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(isHighlighted ? (command.isEnabled ? Color.accentColor : Color.primary.opacity(0.4)) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The actions' search field. It reports what the field shows, the text an
/// input method is still composing included, so a Korean syllable filters
/// the commands while it forms.
private struct ClipboardHistoryCommandField: NSViewRepresentable {
    let placeholder: String
    let query: String
    let change: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(change: change) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        // A field editor of its own reports the composing text too, which
        // controlTextDidChange does not; the window's shared one is untouched.
        let cell = ClipboardHistoryComposingCell()
        cell.isEditable = true
        cell.isScrollable = true
        field.cell = cell
        let coordinator = context.coordinator
        cell.editor.composingChanged = { [unowned editor = cell.editor] in coordinator.change(editor.string) }
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.font = .systemFont(ofSize: 13)
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.change = change
        field.placeholderString = placeholder
        // Escape cleared the search: the field follows, unless it is composing.
        let editor = field.currentEditor() as? NSTextView
        if editor?.hasMarkedText() != true, (editor?.string ?? field.stringValue) != query {
            field.stringValue = query
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var change: (String) -> Void

        init(change: @escaping (String) -> Void) {
            self.change = change
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let editor = notification.userInfo?["NSFieldEditor"] as? NSTextView else { return }
            change(editor.string)
        }
    }
}

private final class ClipboardHistoryComposingCell: NSTextFieldCell {
    let editor: ClipboardHistoryComposingEditor = {
        let editor = ClipboardHistoryComposingEditor()
        editor.isFieldEditor = true
        return editor
    }()

    override func fieldEditor(for controlView: NSView) -> NSTextView? { editor }
}

/// Tells when an input method changes the text it is composing.
private final class ClipboardHistoryComposingEditor: NSTextView {
    var composingChanged: (() -> Void)?

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        composingChanged?()
    }

    override func unmarkText() {
        super.unmarkText()
        composingChanged?()
    }
}

extension ClipboardHistoryCommand {
    var keyEquivalent: (key: String, modifiers: NSEvent.ModifierFlags)? { action?.keyEquivalent }

    /// The shortcut shown beside the command, written as a menu writes it.
    var shortcut: String? {
        guard let equivalent = keyEquivalent else { return nil }
        var text = ""
        if equivalent.modifiers.contains(.control) { text += "⌃" }
        if equivalent.modifiers.contains(.option) { text += "⌥" }
        if equivalent.modifiers.contains(.shift) { text += "⇧" }
        if equivalent.modifiers.contains(.command) { text += "⌘" }
        switch equivalent.key {
        case "\r": text += "↩"
        case "\u{8}": text += "⌫"
        case String(Character(UnicodeScalar(NSUpArrowFunctionKey)!)): text += "↑"
        case String(Character(UnicodeScalar(NSDownArrowFunctionKey)!)): text += "↓"
        default: text += equivalent.key.uppercased()
        }
        return text
    }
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
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isWarning ? Color.orange : Color.secondary)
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

    private var symbol: String {
        switch notice {
        case .removed: return "trash"
        case .restored: return "arrow.uturn.backward"
        case .pinsFull, .pinsLeftOut: return "pin.slash"
        case .mixedKinds: return "exclamationmark.triangle"
        case .imageTextCopied: return "doc.on.doc"
        case .beingEdited: return "pencil"
        }
    }

    private var isWarning: Bool {
        switch notice {
        case .removed, .restored, .imageTextCopied: return false
        case .pinsFull, .pinsLeftOut, .mixedKinds, .beingEdited: return true
        }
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
        case .pinsLeftOut(let count):
            return String(format: strings.clipboardHistoryPinsLeftOutFormat, count.formatted())
        case .mixedKinds:
            return strings.clipboardHistoryMixedKinds
        case .imageTextCopied:
            return strings.clipboardHistoryImageTextCopied
        case .beingEdited:
            return strings.clipboardHistoryBeingEdited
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
    /// All the picks when this row is one of several, else empty.
    let picks: [ClipboardHistoryItem]
    /// A pin being moved by drag, and where it would land against this row.
    let isDragged: Bool
    let dropEdge: VerticalEdge?
    let strings: Strings
    let media: ClipboardHistoryMedia
    let select: () -> Void
    let perform: (ClipboardHistoryAction) -> Void
    let performOnPicks: (ClipboardHistoryAction) -> Void
    @State private var isHovered = false

    private var isPicked: Bool { !picks.isEmpty }

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            leading
                .frame(width: 22, height: 22)
            Group {
                if let name = item.entry.pinName {
                    HStack(spacing: 6) {
                        highlighted(name)
                            .fontWeight(.semibold)
                            .layoutPriority(1)
                        highlighted(title)
                            .foregroundStyle(.secondary)
                    }
                } else if let linkTitle = item.entry.linkPreview?.title {
                    HStack(spacing: 6) {
                        Text(linkTitle)
                            .layoutPriority(1)
                        highlighted(title)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    highlighted(title)
                }
            }
                .font(.system(size: 12.5))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if item.entry.isPinned, !tokens.isEmpty {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            if item.entry.original != nil || item.entry.imageOriginal != nil {
                Image(systemName: "pencil")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .help(strings.clipboardHistoryEditedMark)
            }
            if isPicked {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.accentColor)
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
                .fill(isPicked ? Color.accentColor.opacity(isSelected ? 0.3 : 0.16)
                      : isSelected ? Color.primary.opacity(0.12)
                      : isHovered ? Color.primary.opacity(0.05) : Color.clear)
        )
        .opacity(isDragged ? 0.45 : 1)
        .overlay(alignment: dropEdge == .top ? .top : .bottom) {
            if dropEdge != nil {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(height: 2)
                    .padding(.horizontal, 4)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .gesture(TapGesture(count: 2).onEnded { perform(.paste) })
        .simultaneousGesture(TapGesture().onEnded(select))
        .contextMenu {
            if isPicked {
                ForEach(ClipboardHistoryAction.forSeveral, id: \.self) { action in
                    if action == .delete { Divider() }
                    Button(action.title(forSeveral: picks, strings), role: action == .delete ? .destructive : nil) {
                        performOnPicks(action)
                    }
                }
            } else {
                ForEach(ClipboardHistoryAction.allCases.filter { $0.applies(to: item.entry) }, id: \.self) { action in
                    if action == .delete || action == .showInFinder { Divider() }
                    Button(action.title(for: item.entry, strings), role: action == .delete ? .destructive : nil) {
                        perform(action)
                    }
                    .disabled(!action.isEnabled(for: item.entry))
                }
            }
        }
    }

    private var sourceIcon: NSImage? {
        item.entry.source.map { ClipboardHistorySourceApp.info(for: $0).icon }
    }

    /// A link's page icon, once fetched ("Show link previews").
    private var linkIcon: NSImage? {
        item.entry.linkPreview?.icon.flatMap(NSImage.init(data:))
    }

    /// Text shows the app it was copied from; a picture, a file, a colour or
    /// a link with its page icon keeps its own look and wears that app as a
    /// badge.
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
            } else if let linkIcon {
                Image(nsImage: linkIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 18, height: 18)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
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

    /// A picture found by its text shows that text while searching.
    private var title: String {
        if case .image = item.entry.content {
            guard !tokens.isEmpty, let text = item.entry.imageText?.text else { return item.kind.title(strings) }
            return text.split(whereSeparator: \.isNewline).joined(separator: " ")
        }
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

/// A Finder folder's file: its kind's icon, its name and when it was changed.
private struct ClipboardHistoryRecentFileRow: View {
    let file: ClipboardHistoryRecentFile
    let isSelected: Bool
    let strings: Strings
    let select: () -> Void
    let paste: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            Image(nsImage: file.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 22, height: 22)
            Text(file.name)
                .font(.system(size: 12.5))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            ClipboardHistoryAgeText(copiedAt: file.modified, strings: strings)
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
        .gesture(TapGesture(count: 2).onEnded(paste))
        .simultaneousGesture(TapGesture().onEnded(select))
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
