// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import SwiftUI

/// The question the barcode scanner receiver asks before typing into an app
/// not chosen yet: a small panel in the screen's corner that never takes the
/// keyboard from the app in front, so typing there goes on. Its buttons take
/// the first click. No button has a keyboard shortcut.
final class ScannerReceiverAskPanel {
    static let shared = ScannerReceiverAskPanel()

    private var panel: OverlayPanel?
    private var answer: ((ScannerReceiverAppAnswer?) -> Void)?

    /// Main thread. A question still open is closed unanswered first.
    func ask(appName: String, answer: @escaping (ScannerReceiverAppAnswer?) -> Void) {
        dismiss()
        self.answer = answer
        let host = FirstClickHostingView(rootView: ScannerReceiverAskView(appName: appName) { [weak self] choice in
            self?.finish(choice)
        })
        let size = host.fittingSize
        let panel = OverlayPanel(contentRect: CGRect(origin: .zero, size: size),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: screen.maxX - size.width - 16, y: screen.maxY - size.height - 16))
        }
        panel.orderFrontRegardless()
        self.panel = panel
    }

    /// Main thread. Closes an open question without an answer.
    func dismiss() {
        finish(nil)
    }

    private func finish(_ choice: ScannerReceiverAppAnswer?) {
        panel?.orderOut(nil)
        panel = nil
        let answer = self.answer
        self.answer = nil
        answer?(choice)
    }
}

/// The panel is never key, so its first click has to reach the buttons.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct ScannerReceiverAskView: View {
    let appName: String
    let choose: (ScannerReceiverAppAnswer) -> Void
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let s = l10n.s
        VStack(alignment: .leading, spacing: 10) {
            Label(AppFeature.scannerReceiver.title(s), systemImage: AppFeature.scannerReceiver.symbolName)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(String(format: s.scannerReceiverAskFormat, appName))
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Text(s.scannerReceiverAskCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(s.scannerReceiverAskDeny) { choose(.deny) }
                Spacer()
                Button(s.scannerReceiverAskOnce) { choose(.once) }
                Button(s.scannerReceiverAskAlways) { choose(.always) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
