// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import SwiftUI

/// What the library window shows besides the library itself.
final class SnippetLibraryModel: ObservableObject {
    enum Sheet: Identifiable, Equatable {
        case newFolder
        case renameFolder(UUID)
        case newItem(folderID: UUID)
        case editItem(UUID)

        var id: String {
            switch self {
            case .newFolder: "new-folder"
            case .renameFolder(let id): "rename-\(id)"
            case .newItem(let id): "new-item-\(id)"
            case .editItem(let id): "edit-\(id)"
            }
        }
    }

    let store: SnippetLibraryStore
    @Published var query = ""
    @Published var selectedFolderID: UUID?
    @Published var selectedItemID: UUID?
    @Published var sheet: Sheet?

    init(store: SnippetLibraryStore) {
        self.store = store
        selectedFolderID = store.folders.first?.id
    }

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The rows the list shows: the search's matches across every folder,
    /// or the selected folder's items.
    var rows: [(folder: SnippetLibraryFolder, item: SnippetLibraryItem)] {
        if isSearching { return SnippetLibrary.search(store.folders, query: query) }
        guard let folder = store.folder(selectedFolderID) else { return [] }
        return folder.items.map { (folder, $0) }
    }

    func item(_ id: UUID?) -> SnippetLibraryItem? {
        store.folders.lazy.flatMap(\.items).first { $0.id == id }
    }

    func folderID(holding itemID: UUID) -> UUID? {
        store.folders.first { $0.items.contains { $0.id == itemID } }?.id
    }
}

/// The snippet library window: folders on the left, their snippets (or the
/// search's matches) on the right. Picking a snippet closes the window and
/// pastes its text into the app that was in front before it.
final class SnippetLibraryWindow: NSObject, NSWindowDelegate {
    static let shared = SnippetLibraryWindow()

    private(set) var window: NSWindow?
    private(set) var model: SnippetLibraryModel?
    /// Where a picked text goes; a harness swaps in a private pasteboard.
    var deliver: (String) -> Void = SnippetLibraryWindow.pasteIntoPreviousApp

    private override init() {}

    /// Main thread. Does nothing while the library is off.
    func show() {
        guard SnippetLibrary.isEnabled else { return }
        if let window, let model {
            model.store.reload()
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let model = SnippetLibraryModel(store: SnippetLibraryStore())
        let view = SnippetLibraryView(model: model, store: model.store, pick: { [weak self] in self?.pick($0) })
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.title = L10n.shared.s.snippetLibraryTitle
        window.setContentSize(NSSize(width: 760, height: 480))
        window.contentMinSize = NSSize(width: 600, height: 360)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        self.model = model
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Turning the library off closes the window; nothing is deleted.
    func syncWithPreferences() {
        if !SnippetLibrary.isEnabled { window?.close() }
    }

    func pick(_ item: SnippetLibraryItem) {
        guard SnippetLibrary.isEnabled else { return }
        let text = item.text
        window?.close()
        deliver(text)
    }

    func windowWillClose(_ notification: Notification) {
        model = nil
        window = nil
    }

    /// The app whose window was frontmost under FixDock's, read when the
    /// snippet is picked: opening the menu bar panel activates FixDock, so
    /// the frontmost app at that point is FixDock itself.
    static func previousApp() -> NSRunningApplication? {
        let own = ProcessInfo.processInfo.processIdentifier
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                 kCGNullWindowID) as? [[String: Any]] ?? []
        for info in windows where info[kCGWindowLayer as String] as? Int == 0 {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != own,
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.activationPolicy == .regular
            else { continue }
            return app
        }
        return nil
    }

    /// Brings that app forward and pastes through `TransientPaste`, which
    /// puts the clipboard back afterwards. Without an app to paste into or
    /// without Accessibility, the text is copied instead and a toast says so.
    static func pasteIntoPreviousApp(_ text: String) {
        guard AXIsProcessTrusted(), let target = previousApp() else { return copy(text) }
        target.activate()
        waitToPaste(text, into: target, attempt: 0)
    }

    private static func waitToPaste(_ text: String, into target: NSRunningApplication, attempt: Int) {
        switch ClipboardHistoryPasteGate.decide(
            frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
            targetPID: target.processIdentifier,
            targetTerminated: target.isTerminated,
            ownWindowIsKey: NSApp.keyWindow != nil,
            attempt: attempt) {
        case .post:
            if !TransientPaste.shared.paste(text) { copy(text) }
        case .wait:
            DispatchQueue.main.asyncAfter(deadline: .now() + ClipboardHistoryPasteGate.pollInterval) {
                waitToPaste(text, into: target, attempt: attempt + 1)
            }
        case .giveUp:
            copy(text)
        }
    }

    private static func copy(_ text: String) {
        ScreenshotService.copyText(text, recordInHistory: true)
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
        ScreenshotToastController.shared.show(text: L10n.shared.s.clipboardHistoryToastCopied, on: screen)
    }
}

struct SnippetLibraryView: View {
    @ObservedObject var model: SnippetLibraryModel
    @ObservedObject var store: SnippetLibraryStore
    let pick: (SnippetLibraryItem) -> Void
    @ObservedObject private var l10n = L10n.shared
    @FocusState private var searchFocused: Bool
    private var s: Strings { l10n.s }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            if store.isUnreadable {
                notice(s.snippetLibraryUnreadable)
            } else if store.saveFailed {
                notice(s.snippetLibrarySaveFailed)
            }
            HStack(spacing: 0) {
                folderColumn
                    .frame(width: 210)
                Divider()
                itemColumn
            }
        }
        .frame(minWidth: 600, minHeight: 360)
        .onAppear {
            searchFocused = true
            keepSelection()
        }
        .onChange(of: store.folders) { _, _ in keepSelection() }
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .newFolder:
                SnippetLibraryFolderSheet(store: store, renaming: nil) { model.selectedFolderID = $0 }
            case .renameFolder(let id):
                SnippetLibraryFolderSheet(store: store, renaming: store.folder(id)) { _ in }
            case .newItem(let folderID):
                SnippetLibraryItemSheet(store: store, item: SnippetLibraryItem(title: "", text: ""),
                                        folderID: folderID, isNew: true)
            case .editItem(let id):
                if let item = model.item(id), let folderID = model.folderID(holding: id) {
                    SnippetLibraryItemSheet(store: store, item: item, folderID: folderID, isNew: false)
                }
            }
        }
        .alert(store.pendingDeletion?.title(s) ?? "",
               isPresented: Binding(get: { store.pendingDeletion != nil },
                                    set: { if !$0 { store.cancelDeletion() } }),
               presenting: store.pendingDeletion) { deletion in
            Button(s.snippetsDeleteButton, role: .destructive) { store.confirmDeletion(deletion) }
            Button(s.snippetsCancelButton, role: .cancel) { store.cancelDeletion() }
        } message: { deletion in
            Text(deletion.message(s))
        }
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(s.snippetLibrarySearchPlaceholder, text: $model.query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit { pasteSelection(fallbackToFirst: true) }
            if !model.query.isEmpty {
                Button {
                    model.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func notice(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
    }

    // MARK: Folders

    private var folderColumn: some View {
        VStack(spacing: 0) {
            Text(s.snippetLibraryFoldersHeader)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.top, 8)
            List(selection: $model.selectedFolderID) {
                ForEach(store.folders) { folder in
                    HStack {
                        Label(folder.name, systemImage: "folder")
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(folder.items.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(folder.id)
                    .contextMenu { folderCommands(folder.id) }
                }
            }
            .onChange(of: model.selectedFolderID) { _, _ in
                if model.isSearching { model.query = "" }
            }
            Divider()
            HStack(spacing: 6) {
                Button {
                    model.sheet = .newFolder
                } label: {
                    Label(s.snippetLibraryNewFolder, systemImage: "folder.badge.plus")
                }
                Spacer()
                if let id = model.selectedFolderID, store.folder(id) != nil {
                    Menu {
                        folderCommands(id)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
            .buttonStyle(.borderless)
            .disabled(store.isUnreadable)
            .padding(8)
        }
    }

    @ViewBuilder
    private func folderCommands(_ id: UUID) -> some View {
        let index = store.folders.firstIndex { $0.id == id } ?? 0
        Button(s.snippetLibraryRenameFolder) { model.sheet = .renameFolder(id) }
        Button(s.snippetLibraryMoveUp) { store.moveFolder(id, by: -1) }
            .disabled(index == 0)
        Button(s.snippetLibraryMoveDown) { store.moveFolder(id, by: 1) }
            .disabled(index == store.folders.count - 1)
        Divider()
        Button(s.snippetLibraryDeleteFolder) { store.requestFolderDeletion(id) }
    }

    // MARK: Snippets

    private var itemColumn: some View {
        VStack(spacing: 0) {
            let rows = model.rows
            if store.folders.isEmpty && !model.isSearching {
                emptyState(s.snippetLibraryEmptyNoFolders)
            } else if rows.isEmpty {
                emptyState(model.isSearching
                    ? String(format: s.snippetLibraryNoMatchesFormat, model.query)
                    : s.snippetLibraryEmptyFolder)
            } else {
                List(selection: $model.selectedItemID) {
                    ForEach(rows, id: \.item.id) { row in
                        SnippetLibraryRow(item: row.item, folderName: model.isSearching ? row.folder.name : nil)
                            .tag(row.item.id)
                    }
                }
                .contextMenu(forSelectionType: UUID.self) { ids in
                    if let id = ids.first {
                        Button(s.snippetLibraryPaste) { model.item(id).map(pick) }
                        Button(s.snippetLibraryEditItem) { model.sheet = .editItem(id) }
                        Divider()
                        Button(s.snippetsDeleteButton) { store.requestItemDeletion(id) }
                    }
                } primaryAction: { ids in
                    ids.first.flatMap(model.item).map(pick)
                }
            }
            Divider()
            itemBar
        }
    }

    private func emptyState(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var itemBar: some View {
        let selected = model.item(model.selectedItemID)
        return HStack(spacing: 8) {
            Button {
                if let folderID = model.selectedFolderID { model.sheet = .newItem(folderID: folderID) }
            } label: {
                Label(s.snippetLibraryNewItem, systemImage: "plus")
            }
            .disabled(store.isUnreadable || store.folder(model.selectedFolderID) == nil)
            Button(s.snippetLibraryEditItem) {
                if let selected { model.sheet = .editItem(selected.id) }
            }
            .disabled(store.isUnreadable || selected == nil)
            Button(s.snippetsDeleteButton) {
                if let selected { store.requestItemDeletion(selected.id) }
            }
            .disabled(store.isUnreadable || selected == nil)
            Text(s.snippetLibraryPasteHint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(s.snippetLibraryPaste) { selected.map(pick) }
                .keyboardShortcut(.defaultAction)
                .disabled(selected == nil)
        }
        .buttonStyle(.bordered)
        .padding(8)
    }

    private func pasteSelection(fallbackToFirst: Bool) {
        if let item = model.item(model.selectedItemID), model.rows.contains(where: { $0.item.id == item.id }) {
            pick(item)
        } else if fallbackToFirst, let first = model.rows.first {
            pick(first.item)
        }
    }

    private func keepSelection() {
        if store.folder(model.selectedFolderID) == nil {
            model.selectedFolderID = store.folders.first?.id
        }
        if model.item(model.selectedItemID) == nil {
            model.selectedItemID = nil
        }
    }
}

private struct SnippetLibraryRow: View {
    let item: SnippetLibraryItem
    let folderName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(item.title)
                    .fontWeight(.medium)
                    .lineLimit(1)
                if let folderName {
                    Label(folderName, systemImage: "folder")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Text(item.text.replacingOccurrences(of: "\n", with: " "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
}

private func problemText(_ problem: SnippetLibrary.Problem?, limit: Int, _ s: Strings) -> String? {
    switch problem {
    case .empty: s.snippetLibraryNameEmpty
    case .tooLong(let count): String(format: s.snippetLibraryTooLongFormat, limit, count)
    case .duplicate: s.snippetLibraryNameDuplicate
    case nil: nil
    }
}

private struct SnippetLibraryFolderSheet: View {
    @ObservedObject var store: SnippetLibraryStore
    let renaming: SnippetLibraryFolder?
    let added: (UUID?) -> Void
    @State private var name: String
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = L10n.shared
    private var s: Strings { l10n.s }

    init(store: SnippetLibraryStore, renaming: SnippetLibraryFolder?, added: @escaping (UUID?) -> Void) {
        self.store = store
        self.renaming = renaming
        self.added = added
        _name = State(initialValue: renaming?.name ?? "")
    }

    private var problem: SnippetLibrary.Problem? {
        SnippetLibrary.folderNameProblem(name, among: store.folders, renaming: renaming?.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(renaming == nil ? s.snippetLibraryNewFolder : s.snippetLibraryRenameFolder)
                .font(.headline)
            TextField(s.snippetLibraryFolderNameLabel, text: $name)
            if !name.isEmpty, let text = problemText(problem, limit: SnippetLibrary.nameLimit, s) {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button(s.snippetsCancelButton) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(s.snippetsSaveButton) {
                    if let renaming {
                        store.renameFolder(renaming.id, to: name)
                    } else if store.addFolder(named: name) == nil {
                        added(store.folders.last?.id)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(problem != nil)
            }
        }
        .padding(18)
        .frame(width: 340)
    }
}

private struct SnippetLibraryItemSheet: View {
    @ObservedObject var store: SnippetLibraryStore
    @State var item: SnippetLibraryItem
    @State var folderID: UUID
    let isNew: Bool
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = L10n.shared
    private var s: Strings { l10n.s }

    private var titleProblem: SnippetLibrary.Problem? { SnippetLibrary.titleProblem(item.title) }
    private var textProblem: SnippetLibrary.Problem? { SnippetLibrary.textProblem(item.text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew ? s.snippetLibraryNewItem : s.snippetLibraryEditItem.replacingOccurrences(of: "…", with: ""))
                .font(.headline)
            Form {
                TextField(s.snippetLibraryItemTitleLabel, text: $item.title)
                Picker(s.snippetLibraryItemFolderLabel, selection: $folderID) {
                    ForEach(store.folders) { folder in
                        Text(folder.name).tag(folder.id)
                    }
                }
            }
            .formStyle(.columns)
            if !item.title.isEmpty, let text = problemText(titleProblem, limit: SnippetLibrary.nameLimit, s) {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(s.snippetLibraryItemTextLabel)
                TextEditor(text: $item.text)
                    .font(.body)
                    .frame(minHeight: 160)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12))
                    )
                HStack {
                    if case .tooLong = textProblem,
                       let text = problemText(textProblem, limit: SnippetLibrary.textLimit, s) {
                        Text(text)
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Text(String(format: s.snippetLibraryCharacterCountFormat, item.text.count))
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
            }
            HStack {
                if !isNew {
                    Button(s.snippetsDeleteButton, role: .destructive) {
                        let id = item.id
                        dismiss()
                        store.requestItemDeletion(id)
                    }
                }
                Spacer()
                Button(s.snippetsCancelButton) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(s.snippetsSaveButton) {
                    store.saveItem(item, in: folderID)
                    dismiss()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(titleProblem != nil || textProblem != nil)
            }
        }
        .padding(18)
        .frame(width: 480)
    }
}
