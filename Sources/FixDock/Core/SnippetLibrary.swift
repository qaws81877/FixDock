// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

/// The snippet library: titled texts kept in folders and picked to paste,
/// apart from the text snippets that expand while typing. It lives in its own
/// file in FixDock's container (`SnippetLibrary.json`), never in the defaults
/// domain, so the typing snippets, their export and the settings backup never
/// see it, and it in turn never touches them.
struct SnippetLibraryItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var text: String
}

/// A folder's place in `SnippetLibraryDocument.folders` is its order.
struct SnippetLibraryFolder: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var items: [SnippetLibraryItem] = []
}

struct SnippetLibraryDocument: Codable, Equatable {
    var v = SnippetLibrary.version
    var folders: [SnippetLibraryFolder] = []
}

enum SnippetLibrary {
    static let version = 1
    static let fileName = "SnippetLibrary.json"
    /// Folder names and item titles.
    static let nameLimit = 80
    static let textLimit = 100_000

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: DefaultsKey.snippetLibraryEnabled) }

    enum Problem: Equatable {
        case empty
        /// The length it has now.
        case tooLong(Int)
        case duplicate
    }

    /// One line, trimmed: a name or title is shown on one row.
    static func cleanedName(_ raw: String) -> String {
        raw.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    static func folderNameProblem(_ raw: String, among folders: [SnippetLibraryFolder],
                                  renaming id: UUID? = nil) -> Problem? {
        let name = cleanedName(raw)
        if let problem = titleProblem(name) { return problem }
        let taken = folders.contains {
            $0.id != id && $0.name.compare(name, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
        }
        return taken ? .duplicate : nil
    }

    static func titleProblem(_ raw: String) -> Problem? {
        let name = cleanedName(raw)
        if name.isEmpty { return .empty }
        return name.count > nameLimit ? .tooLong(name.count) : nil
    }

    static func textProblem(_ text: String) -> Problem? {
        if text.isEmpty { return .empty }
        return text.count > textLimit ? .tooLong(text.count) : nil
    }

    /// Every item whose title or text holds `query`, folder by folder in
    /// order. Ignores case, width and accents, as the Finder search does.
    static func search(_ folders: [SnippetLibraryFolder], query: String)
        -> [(folder: SnippetLibraryFolder, item: SnippetLibraryItem)] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        return folders.flatMap { folder in
            folder.items
                .filter { $0.title.localizedStandardContains(needle) || $0.text.localizedStandardContains(needle) }
                .map { (folder, $0) }
        }
    }

    enum Loaded: Equatable {
        /// No file yet: an empty library.
        case missing
        case document(SnippetLibraryDocument)
        /// A file that is not a library this FixDock reads (damaged, or from
        /// a newer FixDock). It is left as it is and never written over.
        case unreadable
    }

    static func decode(_ data: Data?) -> Loaded {
        guard let data else { return .missing }
        guard let document = try? JSONDecoder().decode(SnippetLibraryDocument.self, from: data),
              document.v <= version
        else { return .unreadable }
        return .document(document)
    }

    static func encode(_ document: SnippetLibraryDocument) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(document)
    }
}

/// A delete the person asked for and has not confirmed yet. Only
/// `SnippetLibraryStore.confirmDeletion()` carries it out.
struct SnippetLibraryDeletion: Identifiable, Equatable {
    enum Target: Equatable {
        case folder(UUID)
        case item(UUID)
    }

    let target: Target
    let name: String
    /// The items that go with it: a folder's items, or 1.
    let itemCount: Int

    var id: String {
        switch target {
        case .folder(let id): "folder-\(id)"
        case .item(let id): "item-\(id)"
        }
    }

    func title(_ s: Strings) -> String {
        switch target {
        case .folder: String(format: s.snippetLibraryDeleteFolderTitleFormat, name)
        case .item: String(format: s.snippetLibraryDeleteItemTitleFormat, name)
        }
    }

    func message(_ s: Strings) -> String {
        switch target {
        case .folder: String(format: s.snippetLibraryDeleteFolderMessageFormat, itemCount)
        case .item: s.snippetLibraryDeleteItemMessage
        }
    }
}

/// The library as the manager window shows it. Loading never writes. Every
/// change reads the file again first and is refused when it cannot be read,
/// so a damaged or newer file is never replaced. Deletes run only from
/// `confirmDeletion()`, inside this one file.
final class SnippetLibraryStore: ObservableObject {
    @Published private(set) var folders: [SnippetLibraryFolder] = []
    @Published private(set) var isUnreadable = false
    @Published private(set) var saveFailed = false
    @Published var pendingDeletion: SnippetLibraryDeletion?

    let url: URL?

    static var defaultURL: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent(SnippetLibrary.fileName)
    }

    init(url: URL? = SnippetLibraryStore.defaultURL) {
        self.url = url
        reload()
    }

    func reload() {
        switch readDisk() {
        case .missing:
            folders = []
            isUnreadable = false
        case .document(let document):
            folders = document.folders
            isUnreadable = false
        case .unreadable:
            folders = []
            isUnreadable = true
        }
        saveFailed = false
    }

    func folder(_ id: UUID?) -> SnippetLibraryFolder? {
        folders.first { $0.id == id }
    }

    @discardableResult
    func addFolder(named raw: String) -> SnippetLibrary.Problem? {
        if let problem = SnippetLibrary.folderNameProblem(raw, among: folders) { return problem }
        commit(folders + [SnippetLibraryFolder(name: SnippetLibrary.cleanedName(raw))])
        return nil
    }

    @discardableResult
    func renameFolder(_ id: UUID, to raw: String) -> SnippetLibrary.Problem? {
        if let problem = SnippetLibrary.folderNameProblem(raw, among: folders, renaming: id) { return problem }
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return nil }
        var next = folders
        next[index].name = SnippetLibrary.cleanedName(raw)
        commit(next)
        return nil
    }

    /// -1 moves the folder up one place, 1 down.
    func moveFolder(_ id: UUID, by offset: Int) {
        guard let index = folders.firstIndex(where: { $0.id == id }),
              folders.indices.contains(index + offset) else { return }
        var next = folders
        next.swapAt(index, index + offset)
        commit(next)
    }

    /// Adds `item` to `folderID`, or updates it there; an item kept in another
    /// folder moves to `folderID`.
    @discardableResult
    func saveItem(_ item: SnippetLibraryItem, in folderID: UUID) -> SnippetLibrary.Problem? {
        if let problem = SnippetLibrary.titleProblem(item.title) ?? SnippetLibrary.textProblem(item.text) {
            return problem
        }
        guard folders.contains(where: { $0.id == folderID }) else { return nil }
        var saved = item
        saved.title = SnippetLibrary.cleanedName(item.title)
        var next = folders
        for index in next.indices {
            if next[index].id == folderID, let at = next[index].items.firstIndex(where: { $0.id == item.id }) {
                next[index].items[at] = saved
            } else {
                next[index].items.removeAll { $0.id == item.id }
            }
        }
        if let index = next.firstIndex(where: { $0.id == folderID }),
           !next[index].items.contains(where: { $0.id == item.id }) {
            next[index].items.append(saved)
        }
        commit(next)
        return nil
    }

    /// Asks first: sets `pendingDeletion`, deletes nothing.
    func requestFolderDeletion(_ id: UUID) {
        guard let folder = folder(id) else { return }
        pendingDeletion = SnippetLibraryDeletion(target: .folder(id), name: folder.name, itemCount: folder.items.count)
    }

    func requestItemDeletion(_ id: UUID) {
        guard let item = folders.lazy.flatMap(\.items).first(where: { $0.id == id }) else { return }
        pendingDeletion = SnippetLibraryDeletion(target: .item(id), name: item.title, itemCount: 1)
    }

    /// The person confirmed `deletion`, the one the alert showed: a folder
    /// goes with its items.
    func confirmDeletion(_ deletion: SnippetLibraryDeletion) {
        pendingDeletion = nil
        var next = folders
        switch deletion.target {
        case .folder(let id):
            next.removeAll { $0.id == id }
        case .item(let id):
            for index in next.indices { next[index].items.removeAll { $0.id == id } }
        }
        commit(next)
    }

    func cancelDeletion() {
        pendingDeletion = nil
    }

    private func readDisk() -> SnippetLibrary.Loaded {
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return .missing }
        return SnippetLibrary.decode(try? Data(contentsOf: url))
    }

    /// Writes `next` only over a file that is still missing or readable.
    @discardableResult
    private func commit(_ next: [SnippetLibraryFolder]) -> Bool {
        guard !isUnreadable, readDisk() != .unreadable else {
            isUnreadable = true
            return false
        }
        guard let url,
              let data = SnippetLibrary.encode(SnippetLibraryDocument(folders: next)),
              PrivateFileStore.createDirectory(at: url.deletingLastPathComponent()),
              PrivateFileStore.write(data, to: url)
        else {
            saveFailed = true
            return false
        }
        folders = next
        saveFailed = false
        return true
    }
}
