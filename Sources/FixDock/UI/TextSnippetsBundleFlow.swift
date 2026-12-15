// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import UniformTypeIdentifiers

/// The non-pure half of `TextSnippetBundle`: panels, alerts and the safety
/// copy. The snippets page writes the list this hands back, through the
/// same guarded path as every other edit.
enum TextSnippetsBundleFlow {
    static func export(_ snippets: [TextSnippet]) {
        let strings = L10n.shared.s
        let now = Date()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = TextSnippetBundle.exportFileName(on: now)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try TextSnippetBundle.exportData(snippets, appVersion: AppInfo.version, exportedAt: now)
                .write(to: url, options: .atomic)
        } catch {
            showAlert(strings.snippetsExportFailed, detail: error.localizedDescription)
        }
    }

    /// The snippets after importing a file the person picks and confirms;
    /// nil when nothing is to change.
    static func importFile(into current: [TextSnippet]) -> [TextSnippet]? {
        let strings = L10n.shared.s
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        let contents: TextSnippetBundle.Contents
        switch (try? Data(contentsOf: url)).map(TextSnippetBundle.parse) {
        case .success(let parsed)?:
            contents = parsed
        case .failure(.unsupportedVersion)?:
            showAlert(strings.snippetsImportNewer, detail: url.lastPathComponent)
            return nil
        case .failure?, nil:
            showAlert(strings.snippetsImportInvalid, detail: url.lastPathComponent)
            return nil
        }

        let merge = TextSnippetBundle.merge(contents.snippets, into: current)
        var summary = [
            String(format: strings.snippetsImportAddedFormat, merge.added),
            String(format: strings.snippetsImportOffFormat, merge.addedOff),
            String(format: strings.snippetsImportSameFormat, merge.alreadyHere),
        ]
        let skipped = merge.invalid + contents.unreadable
        if skipped > 0 { summary.append(String(format: strings.snippetsImportSkippedFormat, skipped)) }
        guard merge.adds else {
            showAlert(strings.snippetsImportNothing, detail: summary.joined(separator: "\n"), style: .informational)
            return nil
        }

        guard let container = PrivateFileStore.containerURL else { return nil }
        let folder = container.appendingPathComponent("SettingsBackups", isDirectory: true)
        let confirm = NSAlert()
        confirm.messageText = String(format: strings.snippetsImportConfirmTitleFormat, url.lastPathComponent)
        confirm.informativeText = summary.joined(separator: "\n") + "\n\n"
            + String(format: strings.snippetsImportKeepsFormat, folder.path)
        confirm.addButton(withTitle: strings.snippetsImportConfirm)
        confirm.addButton(withTitle: strings.snippetsCancelButton)
        guard confirm.runModal() == .alertFirstButtonReturn else { return nil }

        // The copy lands before the list changes, or the list does not.
        guard let data = try? TextSnippetBundle.exportData(current, appVersion: AppInfo.version, exportedAt: Date()),
              PrivateFileStore.createDirectory(at: folder),
              let safety = freshURL(in: folder),
              PrivateFileStore.writeDurably(data, to: safety)
        else {
            showAlert(strings.snippetsImportSafetyFailed, detail: folder.path)
            return nil
        }
        return merge.snippets
    }

    /// Never an existing file: the folder only ever gains copies.
    private static func freshURL(in folder: URL) -> URL? {
        let name = TextSnippetBundle.safetyFileName(at: Date())
        let base = (name as NSString).deletingPathExtension
        for attempt in 1...100 {
            let candidate = folder.appendingPathComponent(attempt == 1 ? name : "\(base)-\(attempt).json")
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    private static func showAlert(_ message: String, detail: String, style: NSAlert.Style = .warning) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
    }
}
