// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import UniformTypeIdentifiers

/// Dragging an entry out of the history window into another app. A drag
/// has its own pasteboard, so nothing here touches the general pasteboard:
/// the history records nothing, and the selection and paste target stay as
/// they were. Text goes as text, a picture as its image and a file promise,
/// a file as its own URL. Other apps only ever copy; nothing is moved.
enum ClipboardHistoryDrag {
    /// Movement past this many points turns a press on a row into a drag,
    /// so a click that wobbles still selects.
    static let threshold: CGFloat = 5

    static func startsDrag(from start: CGPoint, to point: CGPoint) -> Bool {
        hypot(point.x - start.x, point.y - start.y) > threshold
    }

    /// What a drop receives for `entry`, or nil when its picture or file is
    /// gone.
    static func writer(for entry: ClipboardHistoryEntry, locator: ClipboardImageLocator?,
                       strings: Strings) -> NSPasteboardWriting? {
        switch entry.content {
        case .text(let text):
            return text as NSString
        case .image(let ref):
            guard let locator, locator.isPresent(ref.name) else { return nil }
            let name = ScreenshotSupport.fileName(prefix: ClipboardHistoryKind.image.title(strings),
                                                  date: entry.copiedAt,
                                                  fileExtension: ref.name.format.fileExtension)
            return ClipboardHistoryImagePromise(locator: locator, blob: ref.name, fileName: name)
        case .file(let file):
            guard FileManager.default.fileExists(atPath: file.path) else { return nil }
            return URL(fileURLWithPath: file.path, isDirectory: file.isDirectory) as NSURL
        }
    }

    /// The picture under the pointer while dragging: the row's thumbnail,
    /// the file's icon, or the first lines of the text.
    static func picture(for item: ClipboardHistoryItem, media: ClipboardHistoryMedia) -> NSImage {
        let content = item.entry.content
        switch content {
        case .image:
            if let thumbnail = media.cached(content, .row) {
                let side: CGFloat = 96
                let ratio = CGFloat(thumbnail.width) / CGFloat(max(1, thumbnail.height))
                let size = ratio >= 1 ? CGSize(width: side, height: side / ratio)
                    : CGSize(width: side * ratio, height: side)
                return NSImage(cgImage: thumbnail, size: size)
            }
            return symbol(item.kind.symbol)
        case .file(let file):
            let icon = NSWorkspace.shared.icon(forFile: file.path)
            icon.size = CGSize(width: 64, height: 64)
            return icon
        case .text(let text):
            return textPicture(text)
        }
    }

    private static func symbol(_ name: String) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 40, weight: .regular)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) ?? NSImage(size: CGSize(width: 48, height: 48))
    }

    private static func textPicture(_ text: String) -> NSImage {
        let lines = text.prefix(400).split(separator: "\n", omittingEmptySubsequences: false).prefix(4)
        let string = NSAttributedString(
            string: lines.joined(separator: "\n"),
            attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor])
        let width: CGFloat = 240
        let inset: CGFloat = 8
        let bounds = string.boundingRect(with: CGSize(width: width - inset * 2, height: 72),
                                         options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        let size = CGSize(width: width, height: min(ceil(bounds.height), 72) + inset * 2)
        return NSImage(size: size, flipped: true) { rect in
            NSColor.windowBackgroundColor.withAlphaComponent(0.9).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
            string.draw(with: rect.insetBy(dx: inset, dy: inset),
                        options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            return true
        }
    }
}

/// A dragged picture: a file promise for Finder and folders, named after the
/// kind and the time it was copied, plus the image data for apps that take
/// an image. The image data is read when the drag starts (a promised type
/// added to a file promise is never asked for), the file when a folder takes it.
final class ClipboardHistoryImagePromise: NSFilePromiseProvider, NSFilePromiseProviderDelegate {
    private let locator: ClipboardImageLocator
    private let blob: ClipboardBlobName
    private let name: String
    private let imageType: NSPasteboard.PasteboardType
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "io.github.qaws81877.fixdock.clipboard-history.drag"
        queue.qualityOfService = .userInitiated
        return queue
    }()

    init(locator: ClipboardImageLocator, blob: ClipboardBlobName, fileName: String) {
        self.locator = locator
        self.blob = blob
        self.name = fileName
        imageType = NSPasteboard.PasteboardType(blob.format.typeIdentifier)
        super.init()
        fileType = blob.format.typeIdentifier
        delegate = self
    }

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        super.writableTypes(for: pasteboard) + [imageType]
    }

    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        type == imageType ? locator.verifiedBytes(blob) : super.pasteboardPropertyList(forType: type)
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        name
    }

    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
        queue
    }

    /// Writes a new file only. When the name is taken in the drop folder, the
    /// next free ` (2)` name is used instead of replacing anything.
    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL,
                             completionHandler: @escaping (Error?) -> Void) {
        guard let bytes = locator.verifiedBytes(blob) else {
            completionHandler(CocoaError(.fileReadNoSuchFile))
            return
        }
        let folder = url.deletingLastPathComponent()
        let manager = FileManager.default
        guard let free = ScreenshotSupport.uniqueFileName(url.lastPathComponent, exists: {
            manager.fileExists(atPath: folder.appendingPathComponent($0).path)
        }) else {
            completionHandler(CocoaError(.fileWriteFileExists))
            return
        }
        do {
            try bytes.write(to: folder.appendingPathComponent(free), options: .withoutOverwriting)
            completionHandler(nil)
        } catch {
            completionHandler(error)
        }
    }
}

/// Other apps may copy what is dragged; the window itself takes no drop.
final class ClipboardHistoryDragSource: NSObject, NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }
}
