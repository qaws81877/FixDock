// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ClipboardHistoryPictureView: View {
    let item: ClipboardHistoryItem
    let size: ClipboardHistoryMedia.Size
    let media: ClipboardHistoryMedia
    var contentMode: ContentMode = .fit
    /// Drawn instead of the entry's own content: an edited picture's original.
    var content: ClipboardHistoryContent?
    @State private var loaded: (key: LoadID, image: CGImage?)?

    /// The picture too, so an edit that keeps the entry loads the new one.
    private struct LoadID: Hashable {
        let id: UUID
        let blob: ClipboardBlobName?
        let size: ClipboardHistoryMedia.Size
    }

    private var shownContent: ClipboardHistoryContent { content ?? item.entry.content }

    private var loadID: LoadID { LoadID(id: item.id, blob: shownContent.blobName, size: size) }

    var body: some View {
        Group {
            if let image = shown {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder
            }
        }
        .task(id: loadID) {
            let key = loadID
            let image = await media.picture(shownContent, size)
            guard !Task.isCancelled else { return }
            loaded = (key, image)
        }
    }

    private var shown: CGImage? {
        if let loaded, loaded.key == loadID { return loaded.image }
        return media.cached(shownContent, size)
    }

    @ViewBuilder
    private var placeholder: some View {
        switch shownContent {
        case .file(let file):
            Image(nsImage: ClipboardHistoryMedia.placeholderIcon(for: file))
                .resizable()
                .aspectRatio(1, contentMode: .fit)
        case .image(let ref):
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.primary.opacity(0.06))
                .aspectRatio(ref.pixelHeight > 0 ? CGFloat(ref.pixelWidth) / CGFloat(ref.pixelHeight) : 1,
                             contentMode: contentMode)
        case .text:
            Color.clear
        }
    }
}

extension ClipboardHistoryKind {
    var symbol: String {
        switch self {
        case .image: return "photo"
        case .text: return "doc.text"
        case .link: return "link"
        case .color: return "paintpalette"
        case .file: return "doc"
        case .email: return "envelope"
        }
    }

    func title(_ s: Strings) -> String {
        switch self {
        case .image: return s.clipboardHistoryKindImage
        case .text: return s.clipboardHistoryKindText
        case .link: return s.clipboardHistoryKindLink
        case .color: return s.clipboardHistoryKindColor
        case .file: return s.clipboardHistoryKindFile
        case .email: return s.clipboardHistoryKindEmail
        }
    }

    func empty(_ s: Strings) -> String {
        switch self {
        case .image: return s.clipboardHistoryEmptyImages
        case .text: return s.clipboardHistoryEmptyText
        case .link: return s.clipboardHistoryEmptyLinks
        case .color: return s.clipboardHistoryEmptyColors
        case .file: return s.clipboardHistoryEmptyFiles
        case .email: return s.clipboardHistoryEmptyEmails
        }
    }
}

extension ClipboardHistoryFilter {
    var symbol: String {
        switch self {
        case .all: return "list.bullet"
        case .only(let kind): return kind.symbol
        }
    }

    func title(_ s: Strings) -> String {
        switch self {
        case .all: return s.clipboardHistoryAllTypes
        case .only(let kind): return kind.title(s)
        }
    }
}

extension ClipboardHistoryScope {
    var symbol: String {
        switch self {
        case .history: return "clock"
        case .pinned: return "pin"
        }
    }

    func title(_ s: Strings) -> String {
        switch self {
        case .history: return s.clipboardHistoryScopeHistory
        case .pinned: return s.clipboardHistoryScopePinned
        }
    }
}

extension ClipboardHistoryAge {
    func label(_ s: Strings) -> String {
        switch self {
        case .now: return s.clipboardHistoryAgeNow
        case .minutes(let n): return String(format: s.clipboardHistoryAgeMinutesFormat, n)
        case .hours(let n): return String(format: s.clipboardHistoryAgeHoursFormat, n)
        case .days(let n): return String(format: s.clipboardHistoryAgeDaysFormat, n)
        case .weeks(let n): return String(format: s.clipboardHistoryAgeWeeksFormat, n)
        case .months(let n): return String(format: s.clipboardHistoryAgeMonthsFormat, n)
        case .years(let n): return String(format: s.clipboardHistoryAgeYearsFormat, n)
        }
    }
}

/// "5m", "3h": how long ago, kept current while the window is open.
struct ClipboardHistoryAgeText: View {
    let copiedAt: Date
    let strings: Strings
    var suffix: [String] = []

    var body: some View {
        // The schedule's date is the minute boundary before now, up to a
        // minute early; it only says when to read the clock again.
        TimelineView(.everyMinute) { _ in
            Text(([ClipboardHistoryAge(copiedAt: copiedAt, now: Date()).label(strings)] + suffix)
                .joined(separator: " · "))
        }
    }
}

extension ClipboardHistorySection {
    func title(_ s: Strings) -> String {
        switch self {
        case .pinned: return s.clipboardHistoryPinnedSection
        case .today: return s.clipboardHistoryTodaySection
        case .yesterday: return s.clipboardHistoryYesterdaySection
        case .thisWeek: return s.clipboardHistoryThisWeekSection
        case .earlier: return s.clipboardHistoryEarlierSection
        }
    }
}

extension ClipboardHistoryAction {
    func title(for entry: ClipboardHistoryEntry, _ s: Strings) -> String {
        switch self {
        case .paste: return s.clipboardHistoryPaste
        case .pasteFormatted: return s.clipboardHistoryPasteFormatted
        case .copyOnly: return s.clipboardHistoryCopy
        case .edit: return s.clipboardHistoryEdit
        case .editColor: return s.clipboardHistoryEditColor
        case .swapLayout: return s.clipboardHistorySwapLayout
        case .togglePin: return entry.isPinned ? s.clipboardHistoryUnpin : s.clipboardHistoryPin
        case .namePin: return entry.pinName == nil ? s.clipboardHistoryNamePin : s.clipboardHistoryRenamePin
        case .movePinUp: return s.clipboardHistoryMovePinUp
        case .movePinDown: return s.clipboardHistoryMovePinDown
        case .showInFinder: return s.clipboardHistoryRevealFile
        case .delete: return s.clipboardHistoryDelete
        }
    }

    /// For `forSeveral`: pin when any of them is not pinned, else unpin.
    func title(forSeveral items: [ClipboardHistoryItem], _ s: Strings) -> String {
        let count = items.count.formatted()
        switch self {
        case .paste: return String(format: s.clipboardHistoryPasteSeveralFormat, count)
        case .copyOnly: return String(format: s.clipboardHistoryCopySeveralFormat, count)
        case .togglePin:
            return String(format: items.contains { !$0.entry.isPinned } ? s.clipboardHistoryPinSeveralFormat
                          : s.clipboardHistoryUnpinSeveralFormat, count)
        case .delete: return String(format: s.clipboardHistoryDeleteSeveralFormat, count)
        case .pasteFormatted, .edit, .editColor, .swapLayout, .namePin, .movePinUp, .movePinDown, .showInFinder:
            return items.first.map { title(for: $0.entry, s) } ?? ""
        }
    }

    var keyEquivalent: (key: String, modifiers: NSEvent.ModifierFlags)? {
        switch self {
        case .paste: return ("\r", [])
        case .copyOnly: return ("\r", [.command])
        case .togglePin: return ("p", [.option])
        case .edit: return ("e", [.command])
        case .namePin: return ("r", [.command])
        case .movePinUp: return (String(Character(UnicodeScalar(NSUpArrowFunctionKey)!)), [.option, .command])
        case .movePinDown: return (String(Character(UnicodeScalar(NSDownArrowFunctionKey)!)), [.option, .command])
        case .pasteFormatted, .editColor, .swapLayout, .showInFinder: return nil
        case .delete: return ("\u{8}", [.command])
        }
    }
}

extension ClipboardHistoryColor {
    var swiftUIColor: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
}

/// The selected entry in full, with a footer line: where it came from, how
/// long ago, and its size. The rest of what is known sits in the footer's
/// help tag.
struct ClipboardHistoryPreviewPane<Accessory: View>: View {
    let item: ClipboardHistoryItem
    let media: ClipboardHistoryMedia
    /// Text in images is on: a picture shows what was read from it.
    let readsImageText: Bool
    let copyImageText: () -> Void
    /// A colour's Edit Colour, with the text shown (the edit or the original).
    let editColor: (String) -> Void
    /// Keep formatting is on: a text says whether it kept its formatting.
    let keepsFormatting: Bool
    let pasteFormatted: () -> Void
    @ViewBuilder let accessory: () -> Accessory
    @ObservedObject private var l10n = L10n.shared
    @State private var file: (id: UUID, facts: ClipboardHistoryFileFacts?)?
    @State private var counts: (key: FactsKey, characters: Int, words: Int)?
    /// An edited text: the detail shows what was first copied instead.
    @State private var showsOriginal = false

    /// What the facts were counted for: the entry, its edit, and which text.
    private struct FactsKey: Hashable {
        let id: UUID
        let token: Int
        let original: Bool
    }

    private var factsKey: FactsKey {
        FactsKey(id: item.id, token: item.entry.indexToken, original: shownOriginal != nil)
    }

    /// The original when it is the one shown.
    private var shownOriginal: ClipboardTextOriginal? {
        showsOriginal ? item.entry.original : nil
    }

    /// An edited picture's original when it is the one shown.
    private var shownImageOriginal: ClipboardImageOriginal? {
        showsOriginal ? item.entry.imageOriginal : nil
    }

    private static var previewCharacters: Int { 20_000 }

    private var s: Strings { l10n.s }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let name = item.entry.pinName {
                HStack(spacing: 6) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .textSelection(.enabled)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
            }
            preview
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)
            Divider()
            footer
                .padding(.leading, 12)
                .padding(.trailing, 6)
                .padding(.vertical, 6)
        }
        .task(id: factsKey) { await loadFacts() }
    }

    private var fileFacts: ClipboardHistoryFileFacts? {
        guard let file, file.id == item.id else { return nil }
        return file.facts
    }

    private var itemCounts: (characters: Int, words: Int)? {
        guard let counts, counts.key == factsKey else { return nil }
        return (counts.characters, counts.words)
    }

    @ViewBuilder
    private var preview: some View {
        switch item.entry.content {
        case .image:
            VStack(spacing: 10) {
                if item.entry.imageOriginal != nil {
                    originalPicker
                }
                ClipboardHistoryPictureView(item: item, size: .preview, media: media,
                                            content: shownImageOriginal.map { .image($0.image) })
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if readsImageText || item.entry.imageText != nil {
                    imageText
                }
            }
        case .file:
            if fileFacts?.exists == false {
                VStack(spacing: 8) {
                    Image(systemName: "questionmark.folder")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(s.clipboardHistoryToastUnavailable)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            } else {
                ClipboardHistoryPictureView(item: item, size: .preview, media: media)
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
            }
        case .text(let edited):
            let text = shownOriginal?.text ?? edited
            VStack(alignment: .leading, spacing: 8) {
                if item.entry.original != nil {
                    originalPicker
                }
                if let preview = item.entry.linkPreview, !preview.isEmpty {
                    linkPreviewLine(preview)
                }
                textPreview(text)
                if keepsFormatting || item.entry.formatting != nil {
                    formattingLine
                }
            }
        }
    }

    /// The edit or what was first copied, for an edited text or picture.
    private var originalPicker: some View {
        Picker(s.clipboardHistoryShowEdited, selection: $showsOriginal) {
            Text(s.clipboardHistoryShowEdited).tag(false)
            Text(s.clipboardHistoryShowOriginal).tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
    }

    @ViewBuilder
    private func textPreview(_ text: String) -> some View {
        Group {
            if ClipboardHistoryClassifier.kind(ofText: text) == .color, let color = ClipboardHistoryColor.parse(text) {
                VStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(color.swiftUIColor)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.15)))
                        .frame(width: 120, height: 120)
                    Text(text)
                        .font(.system(size: 13, design: .monospaced))
                        .textSelection(.enabled)
                    Button { editColor(text) } label: {
                        Label(s.clipboardHistoryEditColor, systemImage: "slider.horizontal.3")
                    }
                    .controlSize(.small)
                }
            } else {
                let shown = text.prefix(Self.previewCharacters)
                ScrollView {
                    Text(shown.endIndex == text.endIndex ? text : String(shown) + "…")
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A link's page title and icon, as fetched ("Show link previews").
    private func linkPreviewLine(_ preview: ClipboardLinkPreview) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let icon = preview.icon.flatMap(NSImage.init(data:)) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 16, height: 16)
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            }
            if let title = preview.title {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
    }

    /// Whether the text kept the formatting it was copied with, and its paste.
    private var formattingLine: some View {
        HStack(spacing: 8) {
            Label(item.entry.formatting == nil ? s.clipboardHistoryFormattingNone : s.clipboardHistoryFormattingKept,
                  systemImage: "textformat")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button(action: pasteFormatted) {
                Label(s.clipboardHistoryPasteFormatted, systemImage: "doc.richtext")
            }
            .controlSize(.small)
            .disabled(item.entry.formatting == nil)
        }
    }

    /// What was read from the picture: still reading, nothing found, could
    /// not read, or the text with its copy button.
    private var imageText: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label(s.clipboardHistoryImageTextTitle, systemImage: "text.viewfinder")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if item.entry.imageText?.text != nil {
                    Button(action: copyImageText) {
                        Label(s.clipboardHistoryImageTextCopy, systemImage: "doc.on.doc")
                    }
                    .controlSize(.small)
                }
            }
            switch item.entry.imageText {
            case nil:
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text(s.clipboardHistoryImageTextReading)
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            case .failed:
                Label(s.clipboardHistoryImageTextFailed, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
            case .recognized(let text):
                if text.isEmpty {
                    Text(s.clipboardHistoryImageTextNone)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        Text(text)
                            .font(.system(size: 12))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(maxHeight: 96)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                if let source = item.entry.source {
                    Image(nsImage: ClipboardHistorySourceApp.info(for: source).icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 15, height: 15)
                }
                ClipboardHistoryAgeText(copiedAt: item.entry.copiedAt, strings: s, suffix: facts)
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .help(details)
            Spacer(minLength: 8)
            accessory()
        }
        .frame(minHeight: 28)
    }

    private var locale: Locale { Locale(identifier: l10n.language.rawValue) }

    /// Shown after the age: the character count, or a picture's or file's size.
    private var facts: [String] {
        switch item.entry.content {
        case .text:
            let mark = item.entry.original == nil ? []
                : [shownOriginal == nil ? s.clipboardHistoryEditedMark : s.clipboardHistoryShowOriginal]
            guard let characters = itemCounts?.characters else { return mark }
            return [characters == 1 ? s.clipboardHistoryOneCharacter
                    : String(format: s.clipboardHistoryCharactersFormat, characters.formatted(.number.locale(locale)))]
                + mark
        case .image(let edited):
            let ref = shownImageOriginal?.image ?? edited
            let mark = item.entry.imageOriginal == nil ? []
                : [shownImageOriginal == nil ? s.clipboardHistoryEditedMark : s.clipboardHistoryShowOriginal]
            return ["\(ref.pixelWidth)×\(ref.pixelHeight)", Self.bytes(ref.byteCount, locale: locale)] + mark
        case .file:
            return [fileFacts?.kind, fileFacts?.byteCount.map { Self.bytes($0, locale: locale) }].compactMap { $0 }
        }
    }

    /// The footer's help tag: one line per fact the footer has no room for.
    private var details: String {
        let entry = item.entry
        var lines: [String] = []
        func add(_ title: String, _ value: String?) {
            guard let value else { return }
            lines.append("\(title): \(value)")
        }
        if let source = entry.source {
            add(s.clipboardHistoryInfoSource, ClipboardHistorySourceApp.info(for: source).name)
        }
        add(s.clipboardHistoryInfoPinName, entry.pinName)
        add(s.clipboardHistoryInfoKind, item.kind.title(s))
        switch entry.content {
        case .text:
            add(s.clipboardHistoryInfoWords, itemCounts.map { $0.words.formatted(.number.locale(locale)) })
        case .image:
            break
        case .file(let file):
            add(s.clipboardHistoryInfoPath, (file.path as NSString).abbreviatingWithTildeInPath)
        }
        add(s.clipboardHistoryInfoCopied, Self.copiedFormatter(locale).string(from: entry.copiedAt))
        add(s.clipboardHistoryInfoEdited, (entry.original?.editedAt ?? entry.imageOriginal?.editedAt)
            .map { Self.copiedFormatter(locale).string(from: $0) })
        return lines.joined(separator: "\n")
    }

    private func loadFacts() async {
        let id = item.id
        let key = factsKey
        switch item.entry.content {
        case .file(let ref):
            let facts = await media.facts(ref)
            guard !Task.isCancelled else { return }
            file = (id, facts)
        case .text(let edited):
            let text = shownOriginal?.text ?? edited
            let counted = await Task.detached(priority: .userInitiated) { () -> (Int, Int) in
                var words = 0
                text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in
                    words += 1
                }
                return (text.count, words)
            }.value
            guard !Task.isCancelled else { return }
            counts = (key, counted.0, counted.1)
        case .image:
            return
        }
    }

    private static func bytes(_ count: Int, locale: Locale) -> String {
        Int64(count).formatted(.byteCount(style: .file).locale(locale))
    }

    private static func copiedFormatter(_ locale: Locale) -> DateFormatter {
        if let formatter = ClipboardHistoryCopiedFormatters.byLocale[locale.identifier] { return formatter }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        formatter.doesRelativeDateFormatting = true
        ClipboardHistoryCopiedFormatters.byLocale[locale.identifier] = formatter
        return formatter
    }
}

/// A generic view cannot hold static stored properties.
private enum ClipboardHistoryCopiedFormatters {
    static var byLocale: [String: DateFormatter] = [:]
}

extension ClipboardHistoryRecentFile {
    /// From the name's extension, so the file itself is never read.
    var type: UTType { UTType(filenameExtension: url.pathExtension) ?? .data }

    var icon: NSImage { NSWorkspace.shared.icon(for: type) }
}

/// A Finder folder's file in the detail: its icon and name, with the footer
/// saying when it was changed, its kind and size, and (in the help tag) where it is.
struct ClipboardHistoryRecentFilePane<Accessory: View>: View {
    let file: ClipboardHistoryRecentFile
    @ViewBuilder let accessory: () -> Accessory
    @ObservedObject private var l10n = L10n.shared

    private var s: Strings { l10n.s }
    private var locale: Locale { Locale(identifier: l10n.language.rawValue) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 10) {
                Image(nsImage: file.icon)
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 128, maxHeight: 128)
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                Text(file.name)
                    .font(.system(size: 13, weight: .medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)
            Divider()
            HStack(spacing: 8) {
                ClipboardHistoryAgeText(copiedAt: file.modified, strings: s, suffix: facts)
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(details)
                Spacer(minLength: 8)
                accessory()
            }
            .frame(minHeight: 28)
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
        }
    }

    private var facts: [String] {
        [file.type.localizedDescription,
         file.byteCount.map { Int64($0).formatted(.byteCount(style: .file).locale(locale)) }].compactMap { $0 }
    }

    private var details: String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return ["\(s.clipboardHistoryInfoPath): \((file.url.path as NSString).abbreviatingWithTildeInPath)",
                "\(s.clipboardHistoryRecentFoldersModified): \(formatter.string(from: file.modified))"]
            .joined(separator: "\n")
    }
}
