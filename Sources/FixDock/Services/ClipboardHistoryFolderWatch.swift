// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation

/// "Add new screenshots" as Settings shows it.
enum ClipboardHistoryScreenshotFolderState: Equatable {
    /// Not consented to, switched off, or the history is not recording.
    case off
    /// macOS saves screenshots outside the home folder, which is not watched.
    case outsideHome(URL)
    /// The folder could not be listed: Files and Folders, or its permissions.
    case noAccess(URL)
    case on(URL)
}

/// The folder macOS saves screenshots in, and how a screenshot there is told
/// from any other file.
enum ClipboardHistoryScreenshotFolder {
    /// macOS sets it on each screenshot it saves; Spotlight's
    /// `kMDItemIsScreenCapture` is read from it.
    static let markerAttribute = "com.apple.metadata:kMDItemIsScreenCapture"

    /// The Screenshot app's choice (`com.apple.screencapture` `location`),
    /// else the Desktop. A developer run may pass
    /// `-clipboardHistoryScreenshotFolderOverride <path>`; it is read from the
    /// launch arguments only, so it is never saved.
    static func current() -> URL {
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        let home = NSHomeDirectory()
        if let override = arguments[DefaultsKey.clipboardHistoryScreenshotFolderOverride] as? String,
           !override.isEmpty {
            return resolve(location: override, home: home)
        }
        let location = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString)
        return resolve(location: location as? String, home: home)
    }

    /// A `~` stands for `home`; a relative path is taken inside it.
    static func resolve(location: String?, home: String) -> URL {
        let homeURL = URL(fileURLWithPath: home, isDirectory: true)
        let path = location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !path.isEmpty else { return homeURL.appendingPathComponent("Desktop", isDirectory: true) }
        let expanded: String
        if path == "~" {
            expanded = home
        } else if path.hasPrefix("~/") {
            expanded = home + path.dropFirst()
        } else {
            expanded = path
        }
        return URL(fileURLWithPath: expanded, isDirectory: true, relativeTo: homeURL).standardizedFileURL
    }

    /// The home folder itself or a folder in it, after symlinks, so a link
    /// to another disk counts as outside.
    static func isInsideHome(_ folder: URL, home: String) -> Bool {
        let path = folder.resolvingSymlinksInPath().standardizedFileURL.path
        let root = URL(fileURLWithPath: home, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL.path
        return path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    /// Whether macOS marked the file at `path` as a screenshot. Reads the
    /// attribute only, never a link's target.
    static func isMarkedScreenshot(path: String) -> Bool {
        let size = getxattr(path, markerAttribute, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0, size <= 1_024 else { return false }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(path, markerAttribute, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        guard read == size,
              let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        else { return false }
        return (value as? NSNumber)?.boolValue == true
    }

    enum Look {
        case picture(ClipboardImagePayload)
        /// Not a marked, readable picture yet: macOS may still be writing it.
        case notYet
        /// Never one: not a plain file, or too large.
        case skip
    }

    /// Opens the file for reading only, never through a link.
    static func look(at path: String) -> Look {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return .skip }
        guard info.st_size <= Int64(ClipboardImagePayload.maxBytes) else { return .skip }
        guard info.st_size > 0, isMarkedScreenshot(path: path) else { return .notYet }
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return .notYet }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        guard let bytes = try? handle.readToEnd(), let payload = ClipboardImagePayload.prepare(bytes: bytes)
        else { return .notYet }
        return .picture(payload)
    }
}

/// The names a folder held at the last look. Only a name that was not there
/// then is new, so nothing the folder held when watching began is collected.
struct ClipboardHistoryFolderScan {
    private(set) var known: Set<String>

    init(baseline: [String]) {
        known = Set(baseline)
    }

    /// New names, hidden ones aside (macOS writes a screenshot under a
    /// hidden name and then renames it), in name order.
    mutating func arrivals(in listing: [String]) -> [String] {
        let current = Set(listing)
        let new = current.subtracting(known).filter { !$0.hasPrefix(".") }.sorted()
        known = current
        return new
    }
}

/// Watches one folder and hands each new screenshot's picture to `found`, on
/// main. It lists the folder, reads the marker and reads the file, and
/// nothing else: no file there is moved, renamed, changed or deleted.
final class ClipboardHistoryFolderWatch {
    let folder: URL
    /// A file that was not a marked picture yet gets one more look after this.
    static let retryDelay: TimeInterval = 1

    private let found: (ClipboardImagePayload) -> Void
    private let queue = DispatchQueue(label: "io.github.qaws81877.fixdock.clipboard-history.screenshot-folder",
                                      qos: .utility)
    /// Main thread: nothing is handed over once cancelled.
    private var isActive = true
    // The queue's own.
    private var source: DispatchSourceFileSystemObject?
    private var scan = ClipboardHistoryFolderScan(baseline: [])
    private var cancelled = false

    init(folder: URL, found: @escaping (ClipboardImagePayload) -> Void) {
        self.folder = folder
        self.found = found
    }

    /// `ready` hears on main whether it watches (`.on`) or why not. Listing
    /// a folder macOS protects may wait for its permission prompt, so this
    /// runs off main.
    func start(home: String = NSHomeDirectory(), ready: @escaping (ClipboardHistoryScreenshotFolderState) -> Void) {
        queue.async { [weak self] in
            guard let self, !self.cancelled else { return }
            let state = self.begin(home: home)
            DispatchQueue.main.async { ready(state) }
        }
    }

    func cancel() {
        isActive = false
        queue.async { [weak self] in
            guard let self else { return }
            self.cancelled = true
            self.source?.cancel()
            self.source = nil
        }
    }

    private func begin(home: String) -> ClipboardHistoryScreenshotFolderState {
        guard ClipboardHistoryScreenshotFolder.isInsideHome(folder, home: home) else { return .outsideHome(folder) }
        let fd = open(folder.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return .noAccess(folder) }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else {
            close(fd)
            return .noAccess(folder)
        }
        scan = ClipboardHistoryFolderScan(baseline: names)
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: queue)
        source.setEventHandler { [weak self] in self?.rescan() }
        source.setCancelHandler { close(fd) }
        self.source = source
        source.resume()
        return .on(folder)
    }

    private func rescan() {
        guard !cancelled, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in scan.arrivals(in: names) { look(at: name, retry: true) }
    }

    private func look(at name: String, retry: Bool) {
        guard !cancelled else { return }
        switch ClipboardHistoryScreenshotFolder.look(at: folder.appendingPathComponent(name).path) {
        case .picture(let payload):
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isActive else { return }
                self.found(payload)
            }
        case .notYet where retry:
            queue.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
                self?.look(at: name, retry: false)
            }
        case .notYet, .skip:
            return
        }
    }
}
