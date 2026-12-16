// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

enum ClipboardHistoryContent: Equatable {
    case text(String)
    case image(ClipboardImageRef)
    case file(ClipboardFileRef)

    var blobName: ClipboardBlobName? {
        if case .image(let ref) = self { return ref.name }
        return nil
    }

    fileprivate func isSameCopy(as other: ClipboardHistoryContent) -> Bool {
        switch (self, other) {
        case (.text(let a), .text(let b)): return a == b
        case (.image(let a), .image(let b)): return a.name == b.name
        case (.file(let a), .file(let b)): return a.path == b.path
        default: return false
        }
    }
}

struct ClipboardFileRef: Hashable, Codable {
    let path: String
    let isDirectory: Bool

    static let maxPathBytes = 1_024

    init?(path: String, isDirectory: Bool) {
        guard Self.isStandardAbsolute(path) else { return nil }
        self.path = path
        self.isDirectory = isDirectory
    }

    var name: String { (path as NSString).lastPathComponent }

    private enum CodingKeys: String, CodingKey { case path, isDirectory }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let path = try container.decode(String.self, forKey: .path)
        let isDirectory = try container.decode(Bool.self, forKey: .isDirectory)
        guard Self.isStandardAbsolute(path) else {
            throw DecodingError.dataCorruptedError(forKey: .path, in: container, debugDescription: "not a standard path")
        }
        self.path = path
        self.isDirectory = isDirectory
    }

    private static func isStandardAbsolute(_ path: String) -> Bool {
        guard path.hasPrefix("/"), path.utf8.count <= maxPathBytes, !path.utf8.contains(0) else { return false }
        if path == "/" { return true }
        return path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
            .allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}

/// What was read from a picture's pixels (the history's "text in image"),
/// kept beside the picture's entry so each picture is read once. Stored as an
/// optional `imageText` object with its own version inside the version 2
/// envelope: an older FixDock ignores the key, and this one reads an object it
/// does not understand as not read yet, so neither ever refuses the file over
/// it. Derived data: it may be dropped at any time and read again.
enum ClipboardImageText: Equatable {
    /// The text in reading order; empty when the picture holds none.
    case recognized(String)
    /// The picture could not be read (missing or undecodable).
    case failed

    static let version = 1
    /// Longest text kept for one picture, so a page of fine print cannot grow
    /// the history file without bound.
    static let maxCharacters = 10_000

    static func recognized(clipping text: String) -> ClipboardImageText {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return .recognized(trimmed.count > maxCharacters ? String(trimmed.prefix(maxCharacters)) : trimmed)
    }

    /// The text when there is some.
    var text: String? {
        if case .recognized(let text) = self, !text.isEmpty { return text }
        return nil
    }

    fileprivate var storedBytes: Int {
        if case .recognized(let text) = self { return text.utf8.count }
        return 0
    }

    fileprivate struct Stored: Codable {
        let v: Int
        var text: String?
        var failed: Bool?
    }

    /// Nil for anything but this version's shape.
    fileprivate init?(_ stored: Stored) {
        guard stored.v == Self.version else { return nil }
        switch (stored.text, stored.failed) {
        // A loose bound in bytes, so loading never walks the characters.
        case (let text?, nil) where text.utf8.count <= Self.maxCharacters * 4: self = .recognized(text)
        case (nil, true?): self = .failed
        default: return nil
        }
    }

    fileprivate var stored: Stored {
        switch self {
        case .recognized(let text): return Stored(v: Self.version, text: text, failed: nil)
        case .failed: return Stored(v: Self.version, text: nil, failed: true)
        }
    }
}

/// What a text entry held before it was first changed in the editor, kept
/// so the detail can show it beside the edit. Stored as an optional
/// `original` object with its own version inside the version 2 envelope, like
/// `imageText`: an older FixDock ignores the key and reads the entry as the
/// edited text, and this one reads an object it does not understand as no
/// original, so neither ever refuses the file over it.
struct ClipboardTextOriginal: Equatable {
    let text: String
    /// When the text last changed in the editor.
    let editedAt: Date

    static let version = 1

    fileprivate var storedBytes: Int { text.utf8.count }

    fileprivate struct Stored: Codable {
        let v: Int
        var text: String?
        var editedAt: Date?
    }

    /// Nil for anything but this version's shape.
    fileprivate init?(_ stored: Stored) {
        guard stored.v == Self.version, let text = stored.text, let editedAt = stored.editedAt,
              // A loose bound in bytes, so loading never walks the characters.
              !text.isEmpty, text.utf8.count <= ClipboardHistoryStore.maxCharacters * 4 else { return nil }
        self.text = text
        self.editedAt = editedAt
    }

    fileprivate init(text: String, editedAt: Date) {
        self.text = text
        self.editedAt = editedAt
    }

    fileprivate var stored: Stored { Stored(v: Self.version, text: text, editedAt: editedAt) }
}

/// The picture an image entry held before it was first changed in the
/// screenshot editor. Its file stays beside the edit's, referenced like any
/// entry's picture, so the detail can show it. Stored as an optional
/// `imageOriginal` object with its own version inside the version 2 envelope,
/// like `original` for text: an older FixDock ignores the key, and this one
/// reads an object it does not understand as no original.
struct ClipboardImageOriginal: Equatable {
    let image: ClipboardImageRef
    /// When the picture last changed in the editor.
    let editedAt: Date

    static let version = 1

    fileprivate struct Stored: Codable {
        let v: Int
        var image: ClipboardImageRef?
        var editedAt: Date?
    }

    /// Nil for anything but this version's shape.
    fileprivate init?(_ stored: Stored) {
        guard stored.v == Self.version, let image = stored.image, let editedAt = stored.editedAt else { return nil }
        self.image = image
        self.editedAt = editedAt
    }

    fileprivate init(image: ClipboardImageRef, editedAt: Date) {
        self.image = image
        self.editedAt = editedAt
    }

    fileprivate var stored: Stored { Stored(v: Self.version, image: image, editedAt: editedAt) }
}

/// The formatting a text came with: the RTF and HTML the app it was copied
/// from put on the clipboard beside the plain text, kept as copied so the
/// text can be pasted with it again. Kept only while "Keep formatting" is on
/// (D-003). Stored as an optional `formatting` object with its own version
/// inside the version 2 envelope: an older FixDock ignores the key, and this
/// one reads an object it does not understand as no formatting. Never
/// searched: the search reads an entry's text only.
struct ClipboardTextFormatting: Equatable {
    let rtf: Data?
    let html: Data?

    static let version = 1
    /// Most bytes kept for one text, RTF and HTML together, so a copied
    /// document cannot grow the history file without bound.
    static let maxBytes = 1_024 * 1_024

    /// RTF first (what most Mac apps paste), then HTML when it fits beside
    /// it. Nil when neither is there or neither fits.
    init?(rtf: Data?, html: Data?) {
        let rtf = rtf.flatMap { !$0.isEmpty && $0.count <= Self.maxBytes ? $0 : nil }
        let room = Self.maxBytes - (rtf?.count ?? 0)
        let html = html.flatMap { !$0.isEmpty && $0.count <= room ? $0 : nil }
        guard rtf != nil || html != nil else { return nil }
        self.rtf = rtf
        self.html = html
    }

    /// What it takes in the file, where JSON writes the bytes as base64.
    fileprivate var storedBytes: Int { [rtf, html].reduce(0) { $0 + (($1?.count ?? 0) + 2) / 3 * 4 } }

    fileprivate struct Stored: Codable {
        let v: Int
        var rtf: Data?
        var html: Data?
    }

    /// Nil for anything but this version's shape.
    fileprivate init?(_ stored: Stored) {
        guard stored.v == Self.version else { return nil }
        self.init(rtf: stored.rtf, html: stored.html)
    }

    fileprivate var stored: Stored { Stored(v: Self.version, rtf: rtf, html: html) }
}

/// A link's title and icon, fetched from its page while "Show link previews"
/// is on (D-003). Stored as an optional `linkPreview` object with its own
/// version inside the version 2 envelope, like `formatting`: an older FixDock
/// ignores the key, and this one reads an object it does not understand as
/// not fetched. A fetch that found nothing, failed or was refused keeps an
/// empty one, so each link is fetched once. Never searched: the search reads
/// an entry's text only.
struct ClipboardLinkPreview: Equatable {
    /// One line.
    let title: String?
    /// PNG, at most `maxIconBytes`.
    let icon: Data?

    static let version = 1
    static let maxTitleCharacters = 300
    static let maxIconBytes = 64 * 1_024
    static let empty = ClipboardLinkPreview(title: nil, icon: nil)

    /// The title as one line without the surrounding space, at most
    /// `maxTitleCharacters`; an icon over `maxIconBytes` is not kept.
    init(title: String?, icon: Data?) {
        let line = title.map { $0.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ") }
        self.title = line.flatMap { $0.isEmpty ? nil : String($0.prefix(Self.maxTitleCharacters)) }
        self.icon = icon.flatMap { !$0.isEmpty && $0.count <= Self.maxIconBytes ? $0 : nil }
    }

    var isEmpty: Bool { title == nil && icon == nil }

    /// What it takes in the file, where JSON writes the icon as base64.
    fileprivate var storedBytes: Int { (title?.utf8.count ?? 0) + ((icon?.count ?? 0) + 2) / 3 * 4 }

    fileprivate struct Stored: Codable {
        let v: Int
        var title: String?
        var icon: Data?
    }

    /// Nil for anything but this version's shape.
    fileprivate init?(_ stored: Stored) {
        // A loose bound in bytes, so loading never walks a long string.
        guard stored.v == Self.version, (stored.title?.utf8.count ?? 0) <= Self.maxTitleCharacters * 4,
              (stored.icon?.count ?? 0) <= Self.maxIconBytes else { return nil }
        self.init(title: stored.title, icon: stored.icon)
    }

    fileprivate var stored: Stored { Stored(v: Self.version, title: title, icon: icon) }
}

/// Why an edit was not kept. `saved` and `unchanged` keep the editor's text.
enum ClipboardHistoryEditOutcome: Equatable {
    case saved
    /// The text is what the entry already holds.
    case unchanged
    /// The entry left the history meanwhile.
    case missing
    case notText
    case notImage
    /// Nothing but space and line breaks.
    case empty
    /// Longer than the history keeps (`ClipboardHistoryStore.maxCharacters`).
    case tooLong
    /// A pinned entry would no longer fit the file.
    case pinsFull
    /// The history file cannot be used.
    case unavailable
}

struct ClipboardHistoryEntry: Codable, Equatable, Identifiable {
    let id: UUID
    /// Only an edit (`setEditedText`, `setEditedImage`) replaces it, and only
    /// with content of the same kind.
    fileprivate(set) var content: ClipboardHistoryContent
    var copiedAt: Date
    var pinnedAt: Date?
    /// Pins only: the name the list, the search and the detail show for it.
    /// Unpinning drops it. Stored as an optional `pinName` key, which an older
    /// FixDock ignores.
    fileprivate(set) var pinName: String?
    var source: String?
    /// Pictures only; nil until read (or while the option is off).
    var imageText: ClipboardImageText?
    /// Text only: what was copied, once the text was changed in the editor;
    /// nil while the entry holds what was copied.
    fileprivate(set) var original: ClipboardTextOriginal?
    /// Pictures only: what was copied, once the picture was changed in the
    /// screenshot editor; nil while the entry holds what was copied.
    fileprivate(set) var imageOriginal: ClipboardImageOriginal?
    /// Text only: the RTF and HTML it was copied with; nil for a plain copy,
    /// or while "Keep formatting" was off. An edit drops it.
    fileprivate(set) var formatting: ClipboardTextFormatting?
    /// Links only: the page's title and icon; nil until fetched (or while
    /// "Show link previews" is off). An edit drops it.
    fileprivate(set) var linkPreview: ClipboardLinkPreview?

    var isPinned: Bool { pinnedAt != nil }

    /// The image files this entry needs: its picture, and the one it was
    /// edited from.
    var blobNames: [ClipboardBlobName] {
        [content.blobName, imageOriginal?.image.name].compactMap { $0 }
    }

    var text: String? {
        if case .text(let text) = content { return text }
        return nil
    }

    static let previewCharacters = 2_000
    static let maxSourceBytes = 255
    static let maxPinNameCharacters = 100

    /// A pin's name as kept: one line without the surrounding space, at most
    /// `maxPinNameCharacters`; nil when nothing is left.
    static func storablePinName(_ raw: String) -> String? {
        let line = raw.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }
        return String(line.prefix(maxPinNameCharacters)).trimmingCharacters(in: .whitespaces)
    }

    var preview: String {
        switch content {
        case .text(let text):
            let prefix = text.prefix(Self.previewCharacters)
            let collapsed = prefix
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\t", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let visible = collapsed.isEmpty ? String(prefix) : collapsed
            return prefix.endIndex == text.endIndex ? visible : visible + "…"
        case .file(let file):
            return file.name
        case .image:
            return ""
        }
    }

    fileprivate init(id: UUID, content: ClipboardHistoryContent, copiedAt: Date, pinnedAt: Date?, source: String?,
                     imageText: ClipboardImageText? = nil, original: ClipboardTextOriginal? = nil,
                     imageOriginal: ClipboardImageOriginal? = nil, formatting: ClipboardTextFormatting? = nil,
                     linkPreview: ClipboardLinkPreview? = nil) {
        self.id = id
        self.content = content
        self.copiedAt = copiedAt
        self.pinnedAt = pinnedAt
        pinName = nil
        self.source = source
        self.imageText = imageText
        self.original = original
        self.imageOriginal = imageOriginal
        self.formatting = formatting
        self.linkPreview = linkPreview
    }

    private enum Kind: String, Codable { case text, image, file }

    private enum CodingKeys: String, CodingKey {
        case id, kind, text, image, file, copiedAt, pinnedAt, pinName, source, imageText, original, imageOriginal,
             formatting, linkPreview
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        copiedAt = try container.decode(Date.self, forKey: .copiedAt)
        pinnedAt = try container.decodeIfPresent(Date.self, forKey: .pinnedAt)
        // Leniently: a name this build cannot read, or one on an entry that is
        // not pinned, is no name.
        if pinnedAt != nil, let stored = try? container.decodeIfPresent(String.self, forKey: .pinName) {
            pinName = Self.storablePinName(stored)
        } else {
            pinName = nil
        }
        source = try container.decodeIfPresent(String.self, forKey: .source)
        if let source, source.isEmpty || source.utf8.count > Self.maxSourceBytes {
            throw DecodingError.dataCorruptedError(forKey: .source, in: container, debugDescription: "bad source")
        }
        let kind = try container.decode(Kind.self, forKey: .kind)
        let payloadKeys: [Kind: CodingKeys] = [.text: .text, .image: .image, .file: .file]
        for (other, key) in payloadKeys where other != kind && container.contains(key) {
            throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "extra payload")
        }
        switch kind {
        case .text: content = .text(try container.decode(String.self, forKey: .text))
        case .image: content = .image(try container.decode(ClipboardImageRef.self, forKey: .image))
        case .file: content = .file(try container.decode(ClipboardFileRef.self, forKey: .file))
        }
        // Leniently: a shape this build does not know reads as not read yet.
        if kind == .image, let stored = try? container.decodeIfPresent(ClipboardImageText.Stored.self, forKey: .imageText) {
            imageText = ClipboardImageText(stored)
        } else {
            imageText = nil
        }
        // Leniently too: an original this build cannot read is no original.
        if case .text(let current) = content,
           let stored = try? container.decodeIfPresent(ClipboardTextOriginal.Stored.self, forKey: .original),
           let kept = ClipboardTextOriginal(stored), kept.text != current {
            original = kept
        } else {
            original = nil
        }
        if case .image(let current) = content,
           let stored = try? container.decodeIfPresent(ClipboardImageOriginal.Stored.self, forKey: .imageOriginal),
           let kept = ClipboardImageOriginal(stored), kept.image.name != current.name {
            imageOriginal = kept
        } else {
            imageOriginal = nil
        }
        // Leniently: formatting this build cannot read is no formatting.
        if kind == .text,
           let stored = try? container.decodeIfPresent(ClipboardTextFormatting.Stored.self, forKey: .formatting) {
            formatting = ClipboardTextFormatting(stored)
        } else {
            formatting = nil
        }
        // Leniently: a preview this build cannot read is not fetched yet.
        if kind == .text,
           let stored = try? container.decodeIfPresent(ClipboardLinkPreview.Stored.self, forKey: .linkPreview) {
            linkPreview = ClipboardLinkPreview(stored)
        } else {
            linkPreview = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        switch content {
        case .text(let text):
            try container.encode(Kind.text, forKey: .kind)
            try container.encode(text, forKey: .text)
        case .image(let ref):
            try container.encode(Kind.image, forKey: .kind)
            try container.encode(ref, forKey: .image)
        case .file(let file):
            try container.encode(Kind.file, forKey: .kind)
            try container.encode(file, forKey: .file)
        }
        try container.encode(copiedAt, forKey: .copiedAt)
        try container.encodeIfPresent(pinnedAt, forKey: .pinnedAt)
        if pinnedAt != nil { try container.encodeIfPresent(pinName, forKey: .pinName) }
        try container.encodeIfPresent(source, forKey: .source)
        if case .image = content, let imageText {
            try container.encode(imageText.stored, forKey: .imageText)
        }
        if case .text = content, let original {
            try container.encode(original.stored, forKey: .original)
        }
        if case .image = content, let imageOriginal {
            try container.encode(imageOriginal.stored, forKey: .imageOriginal)
        }
        if case .text = content, let formatting {
            try container.encode(formatting.stored, forKey: .formatting)
        }
        if case .text = content, let linkPreview {
            try container.encode(linkPreview.stored, forKey: .linkPreview)
        }
    }
}

enum ClipboardHistoryCapture {
    case text(String, formatting: ClipboardTextFormatting? = nil)
    case image(ClipboardImagePayload)
    case files([ClipboardFileRef])
}

/// The owner's periods, stored as days. 0 is "forever"; an unknown stored
/// value reads as the default.
enum ClipboardHistoryRetention: Int, CaseIterable, Identifiable {
    case oneDay = 1
    case week = 7
    case month = 30
    case quarter = 90
    case forever = 0

    static let `default`: ClipboardHistoryRetention = .month
    /// Unpinned entries kept at most, oldest dropped first. Not a setting.
    static let recentCap = 1_000

    var id: Int { rawValue }

    init(storedDays: Int?) {
        self = storedDays.flatMap(Self.init(rawValue:)) ?? .default
    }
}

enum ClipboardHistoryImageBudget: Int, CaseIterable, Identifiable {
    case mb250 = 250
    case gb1 = 1_024
    case gb5 = 5_120
    case unlimited = 0

    static let `default`: ClipboardHistoryImageBudget = .gb1

    var id: Int { rawValue }
    var bytes: Int? { self == .unlimited ? nil : rawValue * 1_024 * 1_024 }

    init(storedMegabytes: Int?) {
        self = storedMegabytes.flatMap(Self.init(rawValue:)) ?? .default
    }
}

struct ClipboardHistoryRetentionPolicy: Equatable {
    var period: ClipboardHistoryRetention
    var imageBudget: ClipboardHistoryImageBudget

    /// Keeps less than `old` somewhere: a shorter period or less image
    /// space. Forever and Unlimited keep the most.
    func lowers(from old: Self) -> Bool {
        Self.reach(period.rawValue) < Self.reach(old.period.rawValue)
            || Self.reach(imageBudget.rawValue) < Self.reach(old.imageBudget.rawValue)
    }

    /// Both settings store 0 for no limit.
    private static func reach(_ stored: Int) -> Int { stored == 0 ? .max : stored }
}

/// What a retention pass deletes (`ClipboardHistoryRecords.retentionLoss`).
struct ClipboardHistoryRetentionLoss: Equatable {
    var entries: Int
    /// Of `entries`, the pictures.
    var images: Int
}

enum ClipboardHistoryStoreProblem: Equatable {
    /// No Application Support location (no bundle id).
    case noContainer
    /// Something exists at the path but could not be examined or read.
    case unreadable(String)
    /// A symlink, folder or other item that is not a plain file.
    case notARegularFile
    case tooLarge(bytes: Int)
    /// Written by a newer FixDock.
    case newerFormat(version: Int)
    /// Not the envelope, or any single entry fails to decode.
    case undecodable
    /// The history file is absent but own-named images sit beside it (the file
    /// was deleted by hand, or a path changed). An empty history must never be
    /// swept against a real image folder, so this reads as unavailable.
    case imagesWithoutHistory
    case imageFolderNotAFolder

    var concernsImageFolder: Bool { self == .imagesWithoutHistory || self == .imageFolderNotAFolder }
}

/// Order: pinned first, newest pin first; then the rest, newest copy first.
/// Moving a pin (`movePin`) dates the pins anew, so the pins always stand in
/// `pinnedAt` order, which an undo and an older FixDock both rely on.
struct ClipboardHistoryRecords: Equatable {
    fileprivate(set) var entries: [ClipboardHistoryEntry]

    fileprivate init(entries: [ClipboardHistoryEntry]) {
        self.entries = entries
    }

    var referencedBlobNames: Set<ClipboardBlobName> {
        Set(entries.flatMap(\.blobNames))
    }

    /// A copy of text already here keeps the formatting it had when this copy
    /// brings none.
    fileprivate mutating func insert(_ content: ClipboardHistoryContent, formatting: ClipboardTextFormatting? = nil,
                                     source: String?, now: Date) {
        var id = UUID()
        var keptSource = source
        if let index = entries.firstIndex(where: { $0.content.isSameCopy(as: content) }) {
            if entries[index].isPinned {
                entries[index].copiedAt = now
                if let source { entries[index].source = source }
                return
            }
            let existing = entries.remove(at: index)
            id = existing.id
            keptSource = source ?? existing.source
            entries.insert(ClipboardHistoryEntry(id: id, content: existing.content, copiedAt: now,
                                                 pinnedAt: nil, source: keptSource, imageText: existing.imageText,
                                                 original: existing.original, imageOriginal: existing.imageOriginal,
                                                 formatting: formatting ?? existing.formatting,
                                                 linkPreview: existing.linkPreview),
                           at: unpinnedIndex(for: now))
            return
        }
        entries.insert(ClipboardHistoryEntry(id: id, content: content, copiedAt: now, pinnedAt: nil, source: keptSource,
                                             formatting: formatting),
                       at: unpinnedIndex(for: now))
    }

    /// A chosen entry counts as just copied. Pinned entries keep their place.
    mutating func touch(_ id: UUID, now: Date) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        if entries[index].isPinned {
            entries[index].copiedAt = now
            return
        }
        var entry = entries.remove(at: index)
        entry.copiedAt = now
        entries.insert(entry, at: unpinnedIndex(for: now))
    }

    /// Unpinning puts the entry at the top of the rest with `copiedAt = now`,
    /// so retention cannot drop it on the spot and silently undo the unpin.
    /// A pin the file could no longer hold is refused (false), because the
    /// encoder would otherwise drop a pinned entry to fit.
    @discardableResult
    mutating func setPinned(_ pinned: Bool, id: UUID, now: Date) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        guard entries[index].isPinned != pinned else { return true }
        var next = entries
        var entry = next.remove(at: index)
        if pinned {
            entry.pinnedAt = now
            next.insert(entry, at: 0)
            guard ClipboardHistoryStore.pinnedEntriesFit(next) else { return false }
            entries = next
        } else {
            entry.pinnedAt = nil
            entry.pinName = nil
            entry.copiedAt = now
            entries = next
            entries.insert(entry, at: unpinnedIndex(for: now))
        }
        return true
    }

    /// A pin's name (`ClipboardHistoryEntry.storablePinName`); an empty one
    /// takes the name away. False, and no change, for an entry that is not a
    /// pin, or when the pins would no longer fit the file.
    @discardableResult
    mutating func setPinName(_ name: String, id: UUID) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].isPinned else { return false }
        var next = entries
        next[index].pinName = ClipboardHistoryEntry.storablePinName(name)
        guard ClipboardHistoryStore.pinnedEntriesFit(next) else { return false }
        entries = next
        return true
    }

    /// Puts a pin where another pin is: above it when moving up, below it
    /// when moving down. The pins keep their dates but are dated anew in
    /// their new order (a millisecond apart where two would tie), so the
    /// order is stored as dates too. False for anything but two different pins.
    @discardableResult
    mutating func movePin(_ id: UUID, to target: UUID) -> Bool {
        guard id != target,
              let from = entries.firstIndex(where: { $0.id == id }), entries[from].isPinned,
              let to = entries.firstIndex(where: { $0.id == target }), entries[to].isPinned else { return false }
        entries.insert(entries.remove(at: from), at: to)
        let pins = entries.indices.filter { entries[$0].isPinned }
        let dates = pins.compactMap { entries[$0].pinnedAt }.sorted(by: >)
        var previous: Date?
        for (index, date) in zip(pins, dates) {
            let dated = previous.map { min(date, $0.addingTimeInterval(-0.001)) } ?? date
            entries[index].pinnedAt = dated
            previous = dated
        }
        return true
    }

    /// The pin `step` places up (negative) or down from this one, among all
    /// pins; nil at either end or for an entry that is not a pin.
    func neighbourPin(of id: UUID, step: Int) -> UUID? {
        let pins = entries.filter(\.isPinned)
        guard let position = pins.firstIndex(where: { $0.id == id }), pins.indices.contains(position + step)
        else { return nil }
        return pins[position + step].id
    }

    /// Takes these entries out and hands them back as they were, in list
    /// order, so an undo can put them back. Nil when none of them is here.
    mutating func remove(_ ids: Set<UUID>) -> ClipboardHistoryRemoval? {
        let removed = entries.filter { ids.contains($0.id) }
        guard !removed.isEmpty else { return nil }
        entries.removeAll { ids.contains($0.id) }
        return ClipboardHistoryRemoval(entries: removed)
    }

    /// Puts a removal back where its dates sort it: pins among the pins by
    /// `pinnedAt`, the rest by `copiedAt`. An entry still here is left alone,
    /// and so is one copied again since (the newer copy stands), unless the
    /// removed one was pinned and the new copy is not: then the pin comes
    /// back in its place. All or nothing: false, and no change, when the
    /// pinned entries would no longer fit the file, as with `setPinned`.
    mutating func restore(_ removal: ClipboardHistoryRemoval) -> Bool {
        var next = entries
        for entry in removal.entries where !next.contains(where: { $0.id == entry.id }) {
            if let index = next.firstIndex(where: { $0.content.isSameCopy(as: entry.content) }) {
                guard entry.isPinned, !next[index].isPinned else { continue }
                next.remove(at: index)
            }
            let index: Int
            if let pinnedAt = entry.pinnedAt {
                index = next.firstIndex { ($0.pinnedAt).map { $0 <= pinnedAt } ?? true } ?? next.endIndex
            } else {
                index = next.firstIndex { !$0.isPinned && $0.copiedAt <= entry.copiedAt } ?? next.endIndex
            }
            next.insert(entry, at: index)
        }
        if removal.entries.contains(where: \.isPinned), !ClipboardHistoryStore.pinnedEntriesFit(next) { return false }
        entries = next
        return true
    }

    /// Only the unpinned entries a confirmation counted, as they were then
    /// (`id -> copiedAt`): a copy that lands while it is open survives, even
    /// a new copy of a counted text.
    mutating func clearUnpinned(confirmed: [UUID: Date]) {
        entries.removeAll { !$0.isPinned && confirmed[$0.id] == $0.copiedAt }
    }

    /// A reading lands on the picture's entry by name, so a picture removed
    /// and copied again meanwhile still gets it, and one already read keeps
    /// its first reading. False when no entry is waiting for it.
    @discardableResult
    mutating func setImageText(_ text: ClipboardImageText, for name: ClipboardBlobName) -> Bool {
        guard let index = entries.firstIndex(where: { $0.content.blobName == name && $0.imageText == nil })
        else { return false }
        entries[index].imageText = text
        // A pin's text must not push the pins past the file, or the encoder
        // would drop a pinned entry to fit; such a pin keeps no text.
        if entries[index].isPinned, !ClipboardHistoryStore.pinnedEntriesFit(entries) {
            entries[index].imageText = .failed
        }
        return true
    }

    /// A link preview lands on its entry while the entry still holds that
    /// link and has none yet. A pin's preview must not push the pins past the
    /// file, or the encoder would drop a pinned entry to fit; such a pin keeps
    /// an empty one. False when no entry is waiting for it.
    @discardableResult
    mutating func setLinkPreview(_ preview: ClipboardLinkPreview, for id: UUID, link: String) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id && $0.text == link && $0.linkPreview == nil })
        else { return false }
        entries[index].linkPreview = preview
        if entries[index].isPinned, !ClipboardHistoryStore.pinnedEntriesFit(entries) {
            entries[index].linkPreview = .empty
        }
        return true
    }

    /// The editor's text becomes the entry's, in place: its date, pin and
    /// source stay. The first edit keeps what was copied as the original;
    /// later ones keep that same original, and an edit back to it drops it.
    /// The formatting it was copied with goes: it no longer fits the text,
    /// and so does a link's preview.
    mutating func setEditedText(_ text: String, for id: UUID, now: Date) -> ClipboardHistoryEditOutcome {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return .missing }
        guard case .text(let current) = entries[index].content else { return .notText }
        if let problem = ClipboardHistoryStore.editProblem(text) { return problem }
        guard text != current else { return .unchanged }
        var next = entries
        let original = next[index].original?.text ?? current
        next[index].content = .text(text)
        next[index].original = text == original ? nil : ClipboardTextOriginal(text: original, editedAt: now)
        next[index].formatting = nil
        next[index].linkPreview = nil
        if next[index].isPinned, !ClipboardHistoryStore.pinnedEntriesFit(next) { return .pinsFull }
        entries = next
        return .saved
    }

    /// The screenshot editor's picture becomes the entry's, in place, as
    /// `setEditedText` does for text: its date, pin and source stay, and the
    /// first edit keeps the copied picture as the original. What was read
    /// from the old picture goes, so the new one is read.
    mutating func setEditedImage(_ image: ClipboardImageRef, for id: UUID, now: Date) -> ClipboardHistoryEditOutcome {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return .missing }
        guard case .image(let current) = entries[index].content else { return .notImage }
        guard image.name != current.name else { return .unchanged }
        var next = entries
        let original = next[index].imageOriginal?.image ?? current
        next[index].content = .image(image)
        next[index].imageText = nil
        next[index].imageOriginal = image.name == original.name
            ? nil : ClipboardImageOriginal(image: original, editedAt: now)
        if next[index].isPinned, !ClipboardHistoryStore.pinnedEntriesFit(next) { return .pinsFull }
        entries = next
        return .saved
    }

    /// The option was turned off: nothing read from a picture stays.
    mutating func clearImageText() {
        for index in entries.indices where entries[index].imageText != nil {
            entries[index].imageText = nil
        }
    }

    mutating func applyRetention(_ policy: ClipboardHistoryRetentionPolicy, now: Date) {
        let keep = retentionKeeps(policy, now: now)
        let next = entries.filter { keep.contains($0.id) }
        if next != entries { entries = next }
    }

    /// What `applyRetention` with the same policy and time deletes, from the
    /// same pass, so a confirmation's number is the number that goes.
    func retentionLoss(_ policy: ClipboardHistoryRetentionPolicy, now: Date) -> ClipboardHistoryRetentionLoss {
        let keep = retentionKeeps(policy, now: now)
        let gone = entries.filter { !keep.contains($0.id) }
        return ClipboardHistoryRetentionLoss(entries: gone.count,
                                             images: gone.filter { $0.content.blobName != nil }.count)
    }

    private func retentionKeeps(_ policy: ClipboardHistoryRetentionPolicy, now: Date) -> Set<UUID> {
        var remainingText = ClipboardHistoryStore.maxTextBytes
        var keep = Set<UUID>()
        for entry in entries where entry.isPinned {
            let cost = Self.textCost(entry)
            guard cost <= remainingText else { continue }
            remainingText -= cost
            keep.insert(entry.id)
        }
        let cutoff = policy.period == .forever
            ? nil
            : now.addingTimeInterval(-Double(policy.period.rawValue) * 86_400)
        let recent = entries.enumerated()
            .filter { candidate in
                guard !candidate.element.isPinned else { return false }
                guard let cutoff else { return true }
                return candidate.element.copiedAt >= cutoff
            }
            .sorted { $0.element.copiedAt != $1.element.copiedAt
                ? $0.element.copiedAt > $1.element.copiedAt : $0.offset < $1.offset }
            .map(\.element)
        var remainingImages = policy.imageBudget.bytes
        var imagesFull = false
        var kept = 0
        for entry in recent {
            if kept >= ClipboardHistoryRetention.recentCap { break }
            if case .image(let ref) = entry.content {
                // An edited picture keeps its original's file too.
                let cost = ref.byteCount + (entry.imageOriginal?.image.byteCount ?? 0)
                if let left = remainingImages {
                    guard !imagesFull, cost <= left else {
                        imagesFull = true
                        continue
                    }
                    remainingImages = left - cost
                }
            } else {
                let cost = Self.textCost(entry)
                guard cost <= remainingText else { continue }
                remainingText -= cost
            }
            keep.insert(entry.id)
            kept += 1
        }
        return keep
    }

    private static func textCost(_ entry: ClipboardHistoryEntry) -> Int {
        switch entry.content {
        case .text(let text):
            return text.utf8.count + (entry.original?.storedBytes ?? 0) + (entry.formatting?.storedBytes ?? 0)
                + (entry.linkPreview?.storedBytes ?? 0)
        case .file(let file): return file.path.utf8.count
        case .image: return 0
        }
    }

    private func unpinnedIndex(for copiedAt: Date) -> Int {
        entries.firstIndex { !$0.isPinned && $0.copiedAt <= copiedAt } ?? entries.endIndex
    }
}

/// What one delete took, kept in memory only while an undo can still bring
/// it back.
struct ClipboardHistoryRemoval: Equatable {
    let entries: [ClipboardHistoryEntry]

    fileprivate init(entries: [ClipboardHistoryEntry]) {
        self.entries = entries
    }

    var blobNames: Set<ClipboardBlobName> { Set(entries.flatMap(\.blobNames)) }
}

enum ClipboardHistoryUndoOutcome: Equatable {
    /// The entries put back (some may have been here already).
    case restored([UUID])
    /// Nothing was changed and the undo stays available.
    case pinsFull
    case nothing
}

/// Which history a store holds. Temporary history has a folder of its own
/// beside the history file, with its own file and image folder, so nothing
/// done to it (ending it included) ever writes the history's file or touches
/// its pictures.
enum ClipboardHistoryGeneration: Equatable {
    case history
    case temporary

    static let temporaryFolderName = "TemporaryClipboardHistory"

    func fileURL(in container: URL?) -> URL? {
        switch self {
        case .history: return container?.appendingPathComponent(ClipboardHistoryStore.fileName)
        case .temporary:
            return container?.appendingPathComponent(Self.temporaryFolderName, isDirectory: true)
                .appendingPathComponent(ClipboardHistoryStore.fileName)
        }
    }
}

/// Whether temporary history is on: `Mode` in its folder holds "on", written
/// durably, so a relaunch or a crash keeps the mode. Anything else (absent,
/// unreadable, other bytes) reads as off, which shows the history and leaves
/// temporary history on disk as it is: only ending it deletes anything.
enum ClipboardHistoryTemporaryMode {
    private static let fileName = "Mode"
    private static let on = Data("on".utf8)
    private static let off = Data("off".utf8)

    private static func url(in container: URL?) -> URL? {
        container?.appendingPathComponent(ClipboardHistoryGeneration.temporaryFolderName, isDirectory: true)
            .appendingPathComponent(fileName)
    }

    static func isOn(in container: URL?) -> Bool {
        guard let url = url(in: container) else { return false }
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 16 else { return false }
        return (try? Data(contentsOf: url)) == on
    }

    /// False, and the mode as it was, when it could not be written.
    static func set(_ isOn: Bool, in container: URL?) -> Bool {
        guard let container, let url = url(in: container) else { return false }
        guard PrivateFileStore.createDirectory(at: url.deletingLastPathComponent(), container: container) else {
            return false
        }
        return PrivateFileStore.writeDurably(isOn ? on : off, to: url)
    }
}

/// Why ending temporary history deleted nothing.
enum ClipboardHistoryDiscardOutcome: Equatable {
    /// Every entry went, pins too, and the pictures only they used.
    case discarded(entries: Int)
    /// Not a temporary history store: the history is never discarded.
    case notTemporary
    /// The file could not be read, or there is no file at all (no container).
    case unavailable
    /// The file on disk does not hold what is shown, so what would go is not
    /// known for sure.
    case notOnDisk
    /// The empty file did not land; the pictures stay.
    case notWritten
}

/// Proof that a history file write landed durably, carrying the image names
/// of the snapshot that was saved. The only way to ask
/// `ClipboardHistoryBlobs` to delete anything; made once, in `persist()`.
struct ClipboardHistoryLandedWrite {
    let referenced: Set<ClipboardBlobName>

    fileprivate init(referenced: Set<ClipboardBlobName>) {
        self.referenced = referenced
    }
}

/// Owns `ClipboardHistory.json`: its only reader and writer, the only place
/// entries are dropped, and the only holder of the image blobs. Main thread
/// only. Saves coalesce to one per main-loop turn and run on a private serial
/// queue, the same queue that writes images.
///
/// The deletion guard is `State`: `.unavailable` holds no records and no
/// blob instance, so capture, retention, remove, clear, save and the image
/// sweep all have nothing to act on.
final class ClipboardHistoryStore {
    enum State: Equatable {
        case ready(ClipboardHistoryRecords)
        case unavailable(ClipboardHistoryStoreProblem)
    }

    static let fileName = "ClipboardHistory.json"
    static let formatVersion = 2
    /// Upstream's bounds: a copied document stays available while a
    /// pathological payload still has a firm bound in memory and on disk.
    static let maxCharacters = 1_000_000
    static let maxTextBytes = 64 * 1_024 * 1_024
    static let maxEncodedBytes = 96 * 1_024 * 1_024

    let fileURL: URL?
    let generation: ClipboardHistoryGeneration
    private(set) var state: State
    /// Bumped on every change to the entries, saves that trimmed them
    /// included, so caches keyed on it cannot outlive what they describe.
    private(set) var revision = 0
    private let persistQueue: DispatchQueue
    private var saveScheduled = false
    private let blobs: ClipboardHistoryBlobs?
    /// Deletes an undo can still take back, oldest first. Memory only, so a
    /// relaunch has none. Their images count as referenced by every save
    /// until they are restored or let go (`endUndo`), so the sweep leaves
    /// them alone meanwhile and takes them with the first save after.
    private var removals: [ClipboardHistoryRemoval] = []

    var canUndoRemoval: Bool { !removals.isEmpty }

    var entries: [ClipboardHistoryEntry] {
        if case .ready(let records) = state { return records.entries }
        return []
    }

    var problem: ClipboardHistoryStoreProblem? {
        if case .unavailable(let problem) = state { return problem }
        return nil
    }

    var problemItemURL: URL? {
        guard let problem, problem.concernsImageFolder, let container = fileURL?.deletingLastPathComponent()
        else { return fileURL }
        return ClipboardHistoryBlobs.folderURL(in: container)
    }

    var imageLocator: ClipboardImageLocator? { blobs?.locator }

    init(fileURL: URL?, generation: ClipboardHistoryGeneration = .history,
         persistQueue: DispatchQueue = DispatchQueue(label: "io.github.qaws81877.fixdock.clipboard-history",
                                                     qos: .utility)) {
        self.fileURL = fileURL
        self.generation = generation
        self.persistQueue = persistQueue
        let state = Self.read(fileURL: fileURL)
        self.state = state
        if case .ready = state, let container = fileURL?.deletingLastPathComponent() {
            blobs = ClipboardHistoryBlobs(container: container, queue: persistQueue)
        } else {
            blobs = nil
        }
    }

    @discardableResult
    /// The one way to add content; nothing happens while unavailable. An
    /// image's bytes are queued in this same main turn, behind every save
    /// already queued and ahead of every save that will name it.
    ///
    /// Why a sweep never takes a blob an entry needs: a save snapshots the
    /// records on main and runs on the persist queue, as does this put. A save
    /// taken before this call does not name the image and its sweep ran before
    /// this put wrote it; any save taken after names it and runs after the put.
    /// Remove then re-copy works the same way: the older sweep takes the file,
    /// this put writes it again, the newer save keeps it.
    func record(_ capture: ClipboardHistoryCapture, source: String?, now: Date) -> Bool {
        precondition(Thread.isMainThread)
        var staged: ClipboardImagePayload?
        let ran = mutate { records in
            switch capture {
            case .text(let raw, let formatting):
                guard let text = Self.storableText(raw) else { return }
                records.insert(.text(text), formatting: formatting, source: source, now: now)
            case .image(let payload):
                records.insert(.image(payload.ref), source: source, now: now)
                staged = payload
            case .files(let refs):
                for ref in refs.reversed() { records.insert(.file(ref), source: source, now: now) }
            }
        }
        if ran, let staged, let blobs, let fileURL {
            persistQueue.async {
                guard Self.ensureHistoryFile(at: fileURL) else { return }
                blobs.put(staged)
            }
        }
        return ran
    }

    /// The screenshot editor's picture for an entry (`setEditedImage`). Its
    /// bytes are queued as `record` queues a copy's: in this same main turn,
    /// ahead of every save that will name them. The original's file is
    /// already referenced, so no sweep can take it meanwhile.
    func setEditedImage(_ payload: ClipboardImagePayload, for id: UUID, now: Date) -> ClipboardHistoryEditOutcome {
        precondition(Thread.isMainThread)
        var outcome = ClipboardHistoryEditOutcome.unavailable
        mutate { outcome = $0.setEditedImage(payload.ref, for: id, now: now) }
        if outcome == .saved, let blobs, let fileURL {
            persistQueue.async {
                guard Self.ensureHistoryFile(at: fileURL) else { return }
                blobs.put(payload)
            }
        }
        return outcome
    }

    /// The guard. Runs `change` and schedules a save only while `.ready`;
    /// returns false and changes nothing otherwise. Callers do not check
    /// first: this is the check.
    @discardableResult
    func mutate(_ change: (inout ClipboardHistoryRecords) -> Void) -> Bool {
        precondition(Thread.isMainThread)
        guard case .ready(var records) = state else { return false }
        let before = records
        change(&records)
        guard records != before else { return true }
        state = .ready(records)
        revision &+= 1
        scheduleSave()
        return true
    }

    /// Removes these entries as one undoable step; returns how many went.
    @discardableResult
    func remove(_ ids: Set<UUID>) -> Int {
        precondition(Thread.isMainThread)
        var removal: ClipboardHistoryRemoval?
        mutate { removal = $0.remove(ids) }
        guard let removal else { return 0 }
        removals.append(removal)
        return removal.entries.count
    }

    /// Takes back the last remove, unless the pins would not fit.
    func undoRemoval() -> ClipboardHistoryUndoOutcome {
        precondition(Thread.isMainThread)
        guard let last = removals.last else { return .nothing }
        var fits = true
        guard mutate({ fits = $0.restore(last) }) else { return .nothing }
        guard fits else { return .pinsFull }
        removals.removeLast()
        return .restored(last.entries.map(\.id))
    }

    /// What is still removed is gone for good: a save follows, so the sweep
    /// takes its images.
    func endUndo() {
        precondition(Thread.isMainThread)
        guard !removals.isEmpty else { return }
        removals.removeAll()
        guard case .ready = state else { return }
        scheduleSave()
    }

    /// Runs a pending save now and waits for it to land, so the last change
    /// of a session (often a Clear) is on disk before the process ends.
    func flush() {
        if saveScheduled {
            saveScheduled = false
            persist()
        }
        persistQueue.sync {}
    }

    /// Ending temporary history, once the owner confirmed it: every entry
    /// goes, pins too, and a save of the empty file lands before the image
    /// sweep takes the pictures in this store's own folder. Deletes nothing
    /// unless all hold (the deletion guard for temporary history):
    /// 1. This store holds temporary history, and its file sits in the
    ///    temporary folder, never the history's.
    /// 2. It is ready, so the file was read whole (or is absent with no
    ///    pictures beside it).
    /// 3. After pending saves land, the file read again from disk holds the
    ///    same entries as memory, so this is not a store running on a copy
    ///    in memory or on a file changed or damaged since it was read.
    /// The empty file is read back too; when it did not land, `notWritten`.
    func discardTemporary() -> ClipboardHistoryDiscardOutcome {
        precondition(Thread.isMainThread)
        guard generation == .temporary else { return .notTemporary }
        guard let fileURL, case .ready = state else { return .unavailable }
        guard fileURL.deletingLastPathComponent().lastPathComponent == ClipboardHistoryGeneration.temporaryFolderName
        else { return .notTemporary }
        flush()
        guard case .ready(let onDisk) = Self.read(fileURL: fileURL),
              onDisk.entries.map(\.id) == entries.map(\.id) else { return .notOnDisk }
        let count = entries.count
        removals.removeAll()
        state = .ready(ClipboardHistoryRecords(entries: []))
        revision &+= 1
        // Saved even when it held nothing, so the sweep also takes a picture
        // whose entry never reached the file.
        saveScheduled = false
        persist()
        persistQueue.sync {}
        guard case .ready(let after) = Self.read(fileURL: fileURL), after.entries.isEmpty else { return .notWritten }
        return .discarded(entries: count)
    }

    /// `done` runs on main once every image write queued so far has landed,
    /// so a picture recorded before this call can be read from its file.
    func afterQueuedImageWrites(_ done: @escaping () -> Void) {
        persistQueue.async { DispatchQueue.main.async(execute: done) }
    }

    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.saveScheduled else { return }
            self.saveScheduled = false
            self.persist()
        }
    }

    /// Durable, because a sweep follows: a power loss must not bring back an
    /// older file that names a swept image. The sweep keeps the names of the
    /// snapshot that was saved, not of what the encoder kept, so a trimmed
    /// entry still in memory keeps its image until memory drops it too. The
    /// same holds for a removed entry an undo can still bring back.
    private func persist() {
        guard case .ready(let records) = state, let url = fileURL else { return }
        let referenced = removals.reduce(records.referencedBlobNames) { $0.union($1.blobNames) }
        let revision = revision
        let blobs = blobs
        persistQueue.async { [weak self] in
            guard let encoded = Self.encode(records) else { return }
            PrivateFileStore.createDirectory(at: url.deletingLastPathComponent())
            guard PrivateFileStore.writeDurably(encoded.data, to: url) else { return }
            blobs?.sweep(after: ClipboardHistoryLandedWrite(referenced: referenced))
            guard encoded.kept != records.entries else { return }
            DispatchQueue.main.async {
                guard let self, self.revision == revision else { return }
                self.state = .ready(ClipboardHistoryRecords(entries: encoded.kept))
                self.revision &+= 1
            }
        }
    }

    /// An image is written only beside a history file, so a crash after the put
    /// leaves an orphan of a readable history (swept by the next landed write),
    /// never `.imagesWithoutHistory`. The empty envelope proves nothing about
    /// images, so no sweep follows it.
    private static func ensureHistoryFile(at url: URL) -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0 { return info.st_mode & S_IFMT == S_IFREG }
        guard errno == ENOENT else { return false }
        PrivateFileStore.createDirectory(at: url.deletingLastPathComponent())
        return PrivateFileStore.writeDurably(envelopePrefix + envelopeSuffix, to: url)
    }

    // MARK: Pure parts

    /// `.ready` only for an absent file with no own-named images beside it, or a
    /// whole, valid envelope of version 1 or 2. Version 1 entries read as text
    /// and are written as version 2 on the next change, never by the read.
    /// Retention is not applied here, so a read alone can never drop anything.
    static func read(fileURL: URL?) -> State {
        guard let fileURL else { return .unavailable(.noContainer) }
        let container = fileURL.deletingLastPathComponent()
        let folder = ClipboardHistoryBlobs.folderState(in: container)
        switch folder {
        case .absent, .folder: break
        case .notAFolder: return .unavailable(.imageFolderNotAFolder)
        case .unreadable(let reason): return .unavailable(.unreadable(reason))
        }
        var info = stat()
        guard lstat(fileURL.path, &info) == 0 else {
            let code = errno
            guard code == ENOENT else { return .unavailable(.unreadable(String(cString: strerror(code)))) }
            guard folder == .folder else { return .ready(ClipboardHistoryRecords(entries: [])) }
            switch ClipboardHistoryBlobs.folderHoldsOwnNames(in: container) {
            case false?: return .ready(ClipboardHistoryRecords(entries: []))
            case true?: return .unavailable(.imagesWithoutHistory)
            case nil: return .unavailable(.unreadable(String(cString: strerror(EACCES))))
            }
        }
        guard info.st_mode & S_IFMT == S_IFREG else { return .unavailable(.notARegularFile) }
        guard info.st_size <= Int64(maxEncodedBytes) else { return .unavailable(.tooLarge(bytes: Int(info.st_size))) }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            return .unavailable(.unreadable(error.localizedDescription))
        }
        guard data.count <= maxEncodedBytes else { return .unavailable(.tooLarge(bytes: data.count)) }
        let decoder = JSONDecoder()
        // The version first, so a newer file is reported as newer even when
        // its entries would not decode here.
        guard let header = try? decoder.decode(ClipboardHistoryFileVersion.self, from: data),
              header.version >= 1 else { return .unavailable(.undecodable) }
        guard header.version <= formatVersion else { return .unavailable(.newerFormat(version: header.version)) }
        let decoded: [ClipboardHistoryEntry]?
        if header.version == 1 {
            decoded = (try? decoder.decode(ClipboardHistoryFileV1.self, from: data))?.entries.map {
                ClipboardHistoryEntry(id: $0.id, content: .text($0.text), copiedAt: $0.copiedAt,
                                      pinnedAt: $0.pinnedAt, source: nil)
            }
        } else {
            decoded = (try? decoder.decode(ClipboardHistoryFileV2.self, from: data))?.entries
        }
        guard let entries = decoded, Set(entries.map(\.id)).count == entries.count
        else { return .unavailable(.undecodable) }
        return .ready(ClipboardHistoryRecords(entries: entries.filter(\.isPinned) + entries.filter { !$0.isPinned }))
    }

    private static let envelopePrefix = Data(#"{"version":2,"entries":["#.utf8)
    private static let envelopeSuffix = Data("]}".utf8)

    /// Upstream's encoder inside the envelope: entries encoded one by one,
    /// pins first, and any entry that would push the file past
    /// `maxEncodedBytes` left out. JSON escaping can make the file much
    /// larger than the text budget, so the bound is checked on the bytes.
    static func encode(_ records: ClipboardHistoryRecords) -> (data: Data, kept: [ClipboardHistoryEntry])? {
        let encoder = JSONEncoder()
        let ordered = records.entries.filter(\.isPinned) + records.entries.filter { !$0.isPinned }
        var kept: [ClipboardHistoryEntry] = []
        var encodedEntries: [Data] = []
        var size = envelopePrefix.count + envelopeSuffix.count
        for entry in ordered {
            guard let encoded = try? encoder.encode(entry) else { return nil }
            let added = encoded.count + (encodedEntries.isEmpty ? 0 : 1)
            guard size + added <= maxEncodedBytes else { continue }
            kept.append(entry)
            encodedEntries.append(encoded)
            size += added
        }
        var data = Data(capacity: size)
        data.append(envelopePrefix)
        for (index, encoded) in encodedEntries.enumerated() {
            if index > 0 { data.append(0x2C) }
            data.append(encoded)
        }
        data.append(envelopeSuffix)
        return (data, kept)
    }

    /// Without the surrounding space, non-empty, and within `maxCharacters`.
    static func storableText(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxCharacters else { return nil }
        return trimmed
    }

    /// Why the editor's text cannot be kept, or nil. Unlike a copy it is kept
    /// as written, space at the ends included.
    static func editProblem(_ text: String) -> ClipboardHistoryEditOutcome? {
        if text.allSatisfy({ $0.isWhitespace || $0.isNewline }) { return .empty }
        if text.utf8.count > maxCharacters * 4 || text.count > maxCharacters { return .tooLong }
        return nil
    }

    /// Whether the pinned entries alone still fit the file.
    static func pinnedEntriesFit(_ entries: [ClipboardHistoryEntry]) -> Bool {
        let pinned = entries.filter(\.isPinned)
        let limit = maxEncodedBytes - envelopePrefix.count - envelopeSuffix.count
        // JSON escaping turns one UTF-8 byte into at most six and an entry's
        // other fields stay under 512 bytes, so a small pinned set is never
        // encoded on the main thread just to be measured.
        let rawBound = pinned.reduce(0) { sum, entry in
            let total = sum + (entry.pinName?.utf8.count ?? 0)
            switch entry.content {
            case .text(let text):
                return total + 512 + text.utf8.count + (entry.original?.storedBytes ?? 0)
                    + (entry.formatting?.storedBytes ?? 0) + (entry.linkPreview?.storedBytes ?? 0)
            case .file(let file): return total + 512 + file.path.utf8.count
            case .image: return total + (entry.imageOriginal == nil ? 512 : 1_024) + (entry.imageText?.storedBytes ?? 0)
            }
        }
        guard rawBound > limit / 6 else { return true }
        let encoder = JSONEncoder()
        var size = 0
        for (offset, entry) in pinned.enumerated() {
            guard let encoded = try? encoder.encode(entry) else { return false }
            size += encoded.count + (offset == 0 ? 0 : 1)
            if size > limit { return false }
        }
        return true
    }
}

private struct ClipboardHistoryFileVersion: Decodable { let version: Int }

private struct ClipboardHistoryFileV1: Decodable {
    struct Entry: Decodable {
        let id: UUID
        let text: String
        let copiedAt: Date
        let pinnedAt: Date?
    }

    let version: Int
    let entries: [Entry]
}

private struct ClipboardHistoryFileV2: Decodable {
    let version: Int
    let entries: [ClipboardHistoryEntry]
}
