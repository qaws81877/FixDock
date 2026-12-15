// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import SwiftUI

/// Where the text goes once the editor has closed.
enum TextEditingDelivery: Equatable {
    case copy
    case paste
    case openLink(URL)
}

enum TextEditingSaveResult: Equatable {
    case saved
    /// Not kept, and why; the editor stays open with the text.
    case failed(String)
}

/// Everything the editor knows about whoever opened it. It holds no history
/// item: the clipboard history passes its entry's text and a save into it,
/// and editing a selection in another app can pass its own.
struct TextEditingConfiguration {
    var title: String
    var text: String
    /// What was first copied, for Restore Original; nil when unchanged.
    var original: String?
    /// The app a paste goes to; nil copies instead.
    var pasteTargetName: String?
    /// Nil when there is nothing to save into: the save buttons go.
    var save: ((String) -> TextEditingSaveResult)?
    /// Runs after the window closed.
    var deliver: (String, TextEditingDelivery) -> Void
    /// Runs once, when the window has closed for good.
    var closed: () -> Void
}

final class TextEditingModel: ObservableObject {
    enum Notice: Equatable {
        case info(String)
        case problem(String)
    }

    @Published var characters = 0
    /// Differs from what was opened or last saved.
    @Published var isChanged = false
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var canRevert = false
    @Published var link: URL?
    @Published var notice: Notice?
}

/// A text in its own window: find, undo, trim, restore the original, and
/// save, paste, copy or open it as a link. A non-activating panel like the
/// history window, so the app that was in front stays in front and gets the
/// paste once this closes.
final class TextEditingWindow: NSObject, NSWindowDelegate, NSTextViewDelegate {
    let model = TextEditingModel()
    let textView: NSTextView
    private let scrollView: NSScrollView
    private let configuration: TextEditingConfiguration
    private(set) lazy var panel: TextEditingPanel = makePanel()
    /// What Save last kept, or what was opened.
    private var savedText: String
    private var isFinished = false
    private var observers: [NSObjectProtocol] = []
    private var refreshQueued = false

    static let contentSize = CGSize(width: 680, height: 460)

    init(_ configuration: TextEditingConfiguration) {
        self.configuration = configuration
        savedText = configuration.text
        scrollView = NSTextView.scrollableTextView()
        textView = scrollView.documentView as? NSTextView ?? NSTextView()
        super.init()
        configureTextView()
        observeChanges()
        refresh()
    }

    var text: String { textView.string }

    func show() {
        guard !isFinished else { return }
        if !panel.isVisible {
            let frame = ClipboardHistoryPlacement.frame(
                size: Self.contentSize, pointer: NSEvent.mouseLocation,
                screens: NSScreen.screens.map { (frame: $0.frame, visible: $0.visibleFrame) })
            panel.setFrame(panel.frameRect(forContentRect: frame), display: true)
        }
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(textView)
    }

    func perform(_ command: TextEditingCommand) {
        guard !isFinished else { return }
        switch command {
        case .save:
            guard configuration.save != nil, commit() else { return }
            finish()
        case .saveAndPaste:
            guard commit() else { return }
            let text = text
            finish()
            configuration.deliver(text, .paste)
        case .copy:
            let text = text
            finish()
            configuration.deliver(text, .copy)
        case .openLink:
            guard let url = model.link, commit() else { return NSSound.beep() }
            let text = text
            finish()
            configuration.deliver(text, .openLink(url))
        case .trim:
            guard let trimmed = TextEditingRules.trimmed(text) else {
                model.notice = .info(L10n.shared.s.textEditorNothingToTrim)
                return
            }
            replaceAll(with: trimmed)
        case .revertToOriginal:
            guard let original = configuration.original, original != text else { return NSSound.beep() }
            replaceAll(with: original)
        case .find:
            finder(.showFindInterface)
        case .findNext:
            finder(.nextMatch)
        case .findPrevious:
            finder(.previousMatch)
        case .undo:
            textView.undoManager?.undo()
            refresh()
        case .redo:
            textView.undoManager?.redo()
            refresh()
        case .close:
            requestClose()
        }
    }

    // MARK: Text

    private func configureTextView() {
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textContainerInset = NSSize(width: 8, height: 10)
        textView.string = configuration.text
        textView.delegate = self
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
    }

    /// One undoable step, like typing it.
    private func replaceAll(with replacement: String) {
        let range = NSRange(location: 0, length: (textView.string as NSString).length)
        textView.breakUndoCoalescing()
        guard textView.shouldChangeText(in: range, replacementString: replacement) else { return }
        textView.replaceCharacters(in: range, with: replacement)
        textView.didChangeText()
        textView.breakUndoCoalescing()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
        refresh()
    }

    private func finder(_ action: NSTextFinder.Action) {
        panel.makeFirstResponder(textView)
        let sender = NSMenuItem()
        sender.tag = action.rawValue
        textView.performTextFinderAction(sender)
    }

    /// Typing, undo, redo and replacing alike change the storage; undo and
    /// redo also change what can be undone without a change of their own.
    private func observeChanges() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSTextStorage.didProcessEditingNotification,
                                            object: textView.textStorage, queue: nil) { [weak self] note in
            guard let storage = note.object as? NSTextStorage, storage.editedMask.contains(.editedCharacters) else { return }
            self?.model.notice = nil
            self?.queueRefresh()
        })
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self, note.object as? UndoManager === self.textView.undoManager else { return }
                self.queueRefresh()
            })
        }
    }

    /// After the edit in progress has ended, once per turn.
    private func queueRefresh() {
        guard !refreshQueued else { return }
        refreshQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshQueued = false
            self.refresh()
        }
    }

    /// Escape closes the find bar first, then the window. A composing input
    /// method keeps its Escape: it never reaches this.
    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        if scrollView.isFindBarVisible {
            finder(.hideFindInterface)
        } else {
            requestClose()
        }
        return true
    }

    private func refresh() {
        let text = text
        model.characters = text.count
        model.isChanged = text != savedText
        model.canUndo = textView.undoManager?.canUndo ?? false
        model.canRedo = textView.undoManager?.canRedo ?? false
        model.canRevert = configuration.original.map { $0 != text } ?? false
        model.link = TextEditingRules.webURL(in: text)
    }

    // MARK: Save and close

    /// True when there is nothing to save into, nothing changed, or Save kept it.
    private func commit() -> Bool {
        guard let save = configuration.save, text != savedText else { return true }
        switch save(text) {
        case .saved:
            savedText = text
            refresh()
            return true
        case .failed(let message):
            NSSound.beep()
            model.notice = .problem(message)
            return false
        }
    }

    private func requestClose() {
        guard !isFinished else { return }
        guard model.isChanged, configuration.save != nil else { return finish() }
        guard panel.attachedSheet == nil else { return }
        let s = L10n.shared.s
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = s.textEditorDiscardTitle
        alert.informativeText = s.textEditorDiscardMessage
        alert.addButton(withTitle: s.textEditorKeepEditing)
        alert.addButton(withTitle: s.textEditorDiscard)
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard response == .alertSecondButtonReturn else { return }
            self?.finish()
        }
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if let sheet = panel.attachedSheet { panel.endSheet(sheet) }
        panel.delegate = nil
        panel.close()
        configuration.closed()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        requestClose()
        return false
    }

    // MARK: Window

    private func makePanel() -> TextEditingPanel {
        let panel = TextEditingPanel(contentRect: CGRect(origin: .zero, size: Self.contentSize),
                                     styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
        panel.title = configuration.title
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isFloatingPanel = false
        panel.level = .normal
        panel.collectionBehavior = [.fullScreenAuxiliary]
        panel.contentMinSize = CGSize(width: 520, height: 280)
        panel.delegate = self
        panel.commands = { [weak self] command in self?.perform(command) }
        let view = TextEditingView(model: model, scrollView: scrollView,
                                   hasOriginal: configuration.original != nil,
                                   canSave: configuration.save != nil,
                                   pasteTargetName: configuration.pasteTargetName) { [weak self] command in
            self?.perform(command)
        }
        let host = NSHostingView(rootView: view)
        panel.contentView = host
        return panel
    }
}

final class TextEditingPanel: NSPanel {
    var commands: ((TextEditingCommand) -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// The editor's keys, and the standard editing keys sent to whichever
    /// field has the keys, so they work while FixDock is not the active app.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, isKeyWindow, attachedSheet == nil else {
            return super.performKeyEquivalent(with: event)
        }
        var modifiers: ClipboardHistoryModifiers = []
        let flags = event.modifierFlags
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        if let command = TextEditingKeys.command(keyCode: event.keyCode, modifiers: modifiers) {
            commands?(command)
            return true
        }
        if let selector = Self.editingSelector(keyCode: event.keyCode, modifiers: modifiers),
           NSApp.sendAction(selector, to: nil, from: self) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private static func editingSelector(keyCode: UInt16, modifiers: ClipboardHistoryModifiers) -> Selector? {
        switch (keyCode, modifiers) {
        case (6, [.command]): return Selector(("undo:"))
        case (6, [.shift, .command]): return Selector(("redo:"))
        case (7, [.command]): return #selector(NSText.cut(_:))
        case (8, [.command]): return #selector(NSText.copy(_:))
        case (9, [.command]): return #selector(NSText.paste(_:))
        case (0, [.command]): return #selector(NSText.selectAll(_:))
        default: return nil
        }
    }
}

private struct TextEditingScrollHost: NSViewRepresentable {
    let scrollView: NSScrollView

    func makeNSView(context: Context) -> NSScrollView { scrollView }
    func updateNSView(_ view: NSScrollView, context: Context) {}
}

struct TextEditingView: View {
    @ObservedObject var model: TextEditingModel
    let scrollView: NSScrollView
    let hasOriginal: Bool
    let canSave: Bool
    let pasteTargetName: String?
    let perform: (TextEditingCommand) -> Void
    @ObservedObject private var l10n = L10n.shared

    private var s: Strings { l10n.s }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            Divider()
            TextEditingScrollHost(scrollView: scrollView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
        }
        .frame(minWidth: 520, minHeight: 280)
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            iconButton("arrow.uturn.backward", help: "\(s.menuUndo)  ⌘Z", enabled: model.canUndo) { perform(.undo) }
            iconButton("arrow.uturn.forward", help: "\(s.menuRedo)  ⇧⌘Z", enabled: model.canRedo) { perform(.redo) }
            Divider()
                .frame(height: 16)
            Button { perform(.find) } label: {
                Label(s.textEditorFind, systemImage: "magnifyingglass")
            }
            .help("\(s.textEditorFind)  ⌘F")
            Button { perform(.trim) } label: {
                Label(s.textEditorTrim, systemImage: "arrow.right.and.line.vertical.and.arrow.left")
            }
            .help(s.textEditorTrimHelp)
            if hasOriginal {
                Button { perform(.revertToOriginal) } label: {
                    Label(s.textEditorRevert, systemImage: "arrow.counterclockwise")
                }
                .help(s.textEditorRevertHelp)
                .disabled(!model.canRevert)
            }
            Spacer(minLength: 8)
            Text(model.characters == 1 ? s.clipboardHistoryOneCharacter
                 : String(format: s.clipboardHistoryCharactersFormat, model.characters.formatted()))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if canSave, model.isChanged {
                Text(s.textEditorNotSaved)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .labelStyle(.titleAndIcon)
    }

    private func iconButton(_ symbol: String, help: String, enabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .help(help)
        .disabled(!enabled)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let notice = model.notice {
                switch notice {
                case .info(let text):
                    Label(text, systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                case .problem(let text):
                    Label(text, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            HStack(spacing: 8) {
                if let link = model.link {
                    Button { perform(.openLink) } label: {
                        Label(s.textEditorOpenLink, systemImage: "safari")
                    }
                    .help("\(canSave ? s.textEditorOpenLinkHelp : link.absoluteString)  ⌘O")
                }
                Spacer(minLength: 8)
                Button(canSave ? s.textEditorCopy : s.clipboardHistoryCopy) { perform(.copy) }
                    .help("\(s.textEditorCopyHelp)  ⇧⌘C")
                if canSave {
                    Button(s.textEditorSave) { perform(.save) }
                        .help("\(s.textEditorSaveHelp)  ⌘S")
                }
                Button { perform(.saveAndPaste) } label: {
                    HStack(spacing: 6) {
                        Text(primaryTitle)
                        Text("⌘↩")
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .font(.system(size: 12))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var primaryTitle: String {
        switch (canSave, pasteTargetName) {
        case (true, let name?): return String(format: s.textEditorSavePasteFormat, name)
        case (true, nil): return s.textEditorSaveCopy
        case (false, let name?): return String(format: s.clipboardHistoryPasteToFormat, name)
        case (false, nil): return s.clipboardHistoryCopy
        }
    }
}
