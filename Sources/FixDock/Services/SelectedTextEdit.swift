// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import ApplicationServices

/// Edit selected text (#184). Its shortcut reads the text selected in the app
/// in front through Accessibility, never by copying it, and opens it in the
/// text editor. Paste brings that app back and puts the edit over its
/// selection with a transient paste, which puts the clipboard back after;
/// Copy puts the edit on the clipboard as any FixDock copy. Nothing else is
/// kept.
final class SelectedTextEdit {
    static let shared = SelectedTextEdit()

    /// The longest the app in front gets to answer.
    private static let readTimeout: TimeInterval = 0.5

    /// One selection at a time: the shortcut brings an open one forward.
    private(set) var editor: TextEditingWindow?
    private var isReading = false

    private init() {}

    static var isOn: Bool {
        ConsentToggle.isGranted(key: DefaultsKey.selectedTextEdit, consentKey: DefaultsKey.selectedTextEditConsentAt)
    }

    func shortcutPressed() {
        open(from: NSWorkspace.shared.frontmostApplication, trusted: AXIsProcessTrusted())
    }

    /// Reads `app`'s selection off the main thread and opens it, or says why
    /// it can't. `trusted`: FixDock has Accessibility, without which nothing
    /// can be read.
    func open(from app: NSRunningApplication?, trusted: Bool) {
        guard Self.isOn, !isReading else { return }
        if let editor { return editor.show() }
        guard trusted else { return showPermissionNotice() }
        guard let app else { return showUnreadable(nil) }
        isReading = true
        let processID = app.processIdentifier
        DispatchQueue.global(qos: .userInitiated).async {
            let text = SelectedTextReader.selectedText(processID: processID, timeout: Self.readTimeout)
            DispatchQueue.main.async {
                self.isReading = false
                guard let text else { return self.showUnreadable(app) }
                self.edit(text, from: app)
            }
        }
    }

    private func edit(_ text: String, from app: NSRunningApplication) {
        let editor = TextEditingWindow(TextEditingConfiguration(
            title: L10n.shared.s.selectedTextEditTitle,
            text: text,
            original: text,
            pasteTargetName: Self.name(of: app),
            save: nil,
            deliver: { [weak self] text, delivery in self?.deliver(text, delivery, into: app) },
            closed: { [weak self] in self?.editor = nil }))
        self.editor = editor
        editor.show()
    }

    private func deliver(_ text: String, _ delivery: TextEditingDelivery, into app: NSRunningApplication) {
        switch delivery {
        case .paste:
            pasteBack(text, into: app, attempt: 0)
        case .copy:
            ScreenshotService.copyText(text, recordInHistory: true)
        case .openLink(let url):
            ScreenshotService.copyText(text, recordInHistory: true)
            NSWorkspace.shared.open(url)
        }
    }

    /// The app is asked to come forward when it is not; once it is in front
    /// with no FixDock window key, the edit is pasted over its selection. If
    /// it never comes forward, or the paste can't start, the edit is copied
    /// instead and a toast says so. A paste that fails once started may have
    /// met a copy of the person's own, which a copy here would overwrite, so
    /// the edit opens again instead: it is never lost either way.
    private func pasteBack(_ text: String, into app: NSRunningApplication, attempt: Int) {
        if attempt == 0, NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier {
            app.activate()
        }
        let decision = ClipboardHistoryPasteGate.decide(
            frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
            targetPID: app.processIdentifier,
            targetTerminated: app.isTerminated,
            ownWindowIsKey: NSApp.keyWindow != nil,
            attempt: attempt)
        switch decision {
        case .post:
            let started = TransientPaste.shared.paste(text, didFail: { [weak self] in
                self?.edit(text, from: app)
                Self.toast(String(format: L10n.shared.s.selectedTextEditPasteReopenedFormat, Self.name(of: app)))
            })
            if !started { pasteFailed(text, into: app) }
        case .wait:
            DispatchQueue.main.asyncAfter(deadline: .now() + ClipboardHistoryPasteGate.pollInterval) { [weak self] in
                self?.pasteBack(text, into: app, attempt: attempt + 1)
            }
        case .giveUp:
            pasteFailed(text, into: app)
        }
    }

    private func pasteFailed(_ text: String, into app: NSRunningApplication) {
        ScreenshotService.copyText(text, recordInHistory: true)
        Self.toast(String(format: L10n.shared.s.selectedTextEditPasteFailedFormat, Self.name(of: app)))
    }

    private static func toast(_ text: String) {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
        ScreenshotToastController.shared.show(text: text, on: screen)
    }

    /// Without Accessibility: what it is for, and the way to System Settings.
    private func showPermissionNotice() {
        let s = L10n.shared.s
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = s.selectedTextEditPermissionTitle
        alert.informativeText = s.selectedTextEditPermissionMessage
        alert.addButton(withTitle: s.selectedTextEditOpenSettings)
        alert.addButton(withTitle: s.consentCancel)
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            Permissions.shared.request(.accessibility)
        }
    }

    /// The app gave no selected text: it keeps its selection to itself, or
    /// nothing is selected. The app comes back once the notice is closed.
    private func showUnreadable(_ app: NSRunningApplication?) {
        let s = L10n.shared.s
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = s.selectedTextEditUnreadableTitle
        alert.informativeText = String(format: s.selectedTextEditUnreadableFormat, app.map(Self.name(of:)) ?? "")
        NSApp.activate()
        alert.runModal()
        app?.activate()
    }

    private static func name(of app: NSRunningApplication) -> String {
        app.localizedName ?? app.bundleIdentifier ?? ""
    }
}
