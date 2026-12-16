// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

/// A folder registered for its recent files (Finder folders), kept as a
/// read-only security-scoped bookmark so it stays reachable across launches.
struct ClipboardHistoryRecentFolder: Codable, Identifiable, Equatable {
    let id: UUID
    /// Where the folder was when last resolved; shown, never used to open it.
    var path: String
    var bookmark: Data

    var name: String { (path as NSString).lastPathComponent }
}

/// A file directly in a registered folder.
struct ClipboardHistoryRecentFile: Identifiable, Equatable {
    let url: URL
    let modified: Date
    /// Nil for a package (an app or a bundle document), which is a folder on disk.
    let byteCount: Int?

    var id: URL { url }
    var name: String { url.lastPathComponent }

    /// What a paste writes: the file's location, never its bytes.
    var content: ClipboardHistoryContent? {
        ClipboardFileRef(path: url.path, isDirectory: byteCount == nil).map { .file($0) }
    }
}

/// What a registered folder's chip shows.
enum ClipboardHistoryRecentListing: Equatable {
    /// Finder folders are off, or the folder is no longer registered.
    case off
    /// Newest first; empty when the folder holds no file.
    case files([ClipboardHistoryRecentFile])
    /// The folder exists but cannot be listed: Files and Folders, or its permissions.
    case noAccess(String)
    /// The folder was deleted or its disk is gone.
    case missing(String)
}

/// Why a picked folder is not registered.
enum ClipboardHistoryRecentFolderRefusal: Equatable {
    case notFolder
    /// An external or removable disk, including a mounted disk image.
    case removable
    case network
    case duplicate
    /// macOS would not make a bookmark for it.
    case unreadable
}

/// The disk a folder is on, as the volume resource values describe it.
struct ClipboardHistoryRecentVolume: Equatable {
    var isLocal: Bool?
    var isInternal: Bool?
    var isRemovable: Bool?
    var isEjectable: Bool?
}

/// Finder folders: the person registers folders on the Mac's internal disk,
/// and the history window lists each one's newest files to paste. Off by
/// default behind its consent sheet. While off, the folder list and its
/// bookmarks are not even read. A folder is only listed: no file in it is
/// opened, moved, renamed, changed or deleted.
final class ClipboardHistoryRecentFolders: ObservableObject {
    static let shared = ClipboardHistoryRecentFolders()
    /// Files shown per folder.
    static let limit = 50

    @Published private(set) var folders: [ClipboardHistoryRecentFolder] = []
    @Published private(set) var isOn = false
    /// Why the last folder picked was not added, until the next pick.
    @Published private(set) var refusal: ClipboardHistoryRecentFolderRefusal?

    /// The folder list, in the app's private container (never in the
    /// defaults, so never in a settings backup).
    let fileURL: URL?
    private let queue = DispatchQueue(label: "io.github.qaws81877.fixdock.clipboard-history.recent-folders",
                                      qos: .userInitiated)

    init(fileURL: URL? = PrivateFileStore.containerURL?.appendingPathComponent("ClipboardHistoryRecentFolders.json")) {
        self.fileURL = fileURL
        sync()
    }

    static var isGranted: Bool {
        ConsentToggle.isGranted(key: DefaultsKey.clipboardHistoryRecentFolders,
                                consentKey: DefaultsKey.clipboardHistoryRecentFoldersConsentAt)
    }

    /// Reads the folder list when on; forgets it when off. Turning off keeps
    /// the file, so turning on again brings the same folders back.
    func sync(isOn: Bool = isGranted) {
        self.isOn = isOn
        folders = isOn ? load() : []
        refusal = nil
    }

    /// Registers `url` unless it is refused.
    @discardableResult
    func add(_ url: URL) -> ClipboardHistoryRecentFolderRefusal? {
        guard isOn else { return nil }
        refusal = register(url)
        return refusal
    }

    private func register(_ url: URL) -> ClipboardHistoryRecentFolderRefusal? {
        if let refusal = Self.refusal(for: url) { return refusal }
        let path = Self.canonicalPath(url)
        guard !folders.contains(where: { $0.path == path }) else { return .duplicate }
        guard let bookmark = Self.bookmark(for: url) else { return .unreadable }
        folders.append(ClipboardHistoryRecentFolder(id: UUID(), path: path, bookmark: bookmark))
        save()
        return nil
    }

    func remove(_ id: UUID) {
        guard isOn else { return }
        folders.removeAll { $0.id == id }
        save()
    }

    /// Lists `folder` off main (macOS may first ask about a protected folder)
    /// and hands the result back on main.
    func listing(of folder: ClipboardHistoryRecentFolder, done: @escaping (ClipboardHistoryRecentListing) -> Void) {
        guard isOn, folders.contains(where: { $0.id == folder.id }) else {
            done(.off)
            return
        }
        queue.async { [weak self] in
            let (listing, moved) = Self.read(folder)
            DispatchQueue.main.async {
                if let moved, let self, self.isOn, let index = self.folders.firstIndex(where: { $0.id == moved.id }) {
                    self.folders[index] = moved
                    self.save()
                }
                done(listing)
            }
        }
    }

    /// Resolves the bookmark and lists the folder. `moved` is the folder with
    /// its new path and bookmark when it was moved or renamed.
    static func read(_ folder: ClipboardHistoryRecentFolder)
        -> (listing: ClipboardHistoryRecentListing, moved: ClipboardHistoryRecentFolder?) {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: folder.bookmark,
                                 options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &stale)
        else { return (.missing(folder.path), nil) }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var moved: ClipboardHistoryRecentFolder?
        let path = canonicalPath(url)
        if stale || path != folder.path {
            var updated = folder
            updated.path = path
            if let bookmark = bookmark(for: url) { updated.bookmark = bookmark }
            moved = updated
        }
        do {
            return (.files(try recentFiles(in: url)), moved)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return (.missing(path), moved)
        } catch {
            return (.noAccess(path), moved)
        }
    }

    /// The newest files directly in `folder`, by modification date: no
    /// hidden file, no subfolder or anything in one, no link, nothing inside
    /// a package (the package itself counts as a file). Reads the listing and
    /// each entry's attributes only; no file is opened.
    static func recentFiles(in folder: URL, limit: Int = limit) throws -> [ClipboardHistoryRecentFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey,
                                      .contentModificationDateKey, .fileSizeKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants, .skipsSubdirectoryDescendants])
        let files = urls.compactMap { url -> ClipboardHistoryRecentFile? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isHidden != true, values.isSymbolicLink != true, !url.lastPathComponent.hasPrefix(".")
            else { return nil }
            let isPackage = values.isPackage == true
            guard values.isRegularFile == true || isPackage else { return nil }
            return ClipboardHistoryRecentFile(url: url, modified: values.contentModificationDate ?? .distantPast,
                                              byteCount: isPackage ? nil : values.fileSize)
        }
        return Array(files.sorted {
            $0.modified != $1.modified ? $0.modified > $1.modified
                : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }.prefix(limit))
    }

    /// Why `url` cannot be registered, or nil when it can.
    static func refusal(for url: URL) -> ClipboardHistoryRecentFolderRefusal? {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .volumeIsLocalKey,
                                                             .volumeIsInternalKey, .volumeIsRemovableKey,
                                                             .volumeIsEjectableKey])
        else { return .unreadable }
        guard values.isDirectory == true, values.isPackage != true else { return .notFolder }
        return refusal(on: ClipboardHistoryRecentVolume(isLocal: values.volumeIsLocal,
                                                        isInternal: values.volumeIsInternal,
                                                        isRemovable: values.volumeIsRemovable,
                                                        isEjectable: values.volumeIsEjectable))
    }

    /// Only the Mac's internal disk: a network volume, or a disk that is not
    /// known to be internal or can be removed or ejected, is refused.
    static func refusal(on volume: ClipboardHistoryRecentVolume) -> ClipboardHistoryRecentFolderRefusal? {
        if volume.isLocal == false { return .network }
        if volume.isInternal != true || volume.isRemovable == true || volume.isEjectable == true { return .removable }
        return nil
    }

    static func canonicalPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private static func bookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                              includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private func load() -> [ClipboardHistoryRecentFolder] {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let folders = try? JSONDecoder().decode([ClipboardHistoryRecentFolder].self, from: data)
        else { return [] }
        return folders
    }

    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(folders),
              PrivateFileStore.createDirectory(at: fileURL.deletingLastPathComponent())
        else { return }
        PrivateFileStore.write(data, to: fileURL)
    }
}
