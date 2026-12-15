// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import SwiftUI

/// What a pin or Copy All action confirms with a toast, the warning a
/// scrolling capture leaves when it stopped at its limit, and the overlay's
/// text mode: reading, then a preview of the copied text or no text found.
enum ScreenshotToast: Equatable {
    case copied, saved, scrollingLimited
    case readingText, noText
    /// The preview, already shortened by `ScreenshotSupport.textPreview`.
    case textCopied(String)

    var text: String {
        let s = L10n.shared.s
        switch self {
        case .copied: return s.screenshotToastCopied
        case .saved: return s.screenshotToastSaved
        case .scrollingLimited:
            return String(format: s.screenshotScrollingLimited,
                          ScreenshotSupport.scrollMaximumHeight.formatted(),
                          Int(ScreenshotSupport.scrollMaximumDuration / 60))
        case .readingText: return s.screenshotTextReading
        case .noText: return s.screenshotPreviewNoText
        case .textCopied(let preview): return String(format: s.screenshotTextCopied, preview)
        }
    }

    fileprivate var isWarning: Bool { self == .scrollingLimited || self == .noText }

    fileprivate var symbolName: String {
        if self == .readingText { return "text.viewfinder" }
        return isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
    }

    /// Long enough to read a sentence, not only a word. Reading stays until
    /// its result replaces it.
    fileprivate var duration: TimeInterval {
        switch self {
        case .scrollingLimited: return 5
        case .readingText: return 15
        case .textCopied, .noText: return 3
        case .copied, .saved: return 1.5
        }
    }
}

/// A short line at the bottom centre of a display after a pin's Copy, Save,
/// Save As or Copy All, moved off the frames it is told to avoid. It never
/// takes key status or clicks, so the pin keeps Command-C and Command-S
/// while it shows. A new toast replaces the one on screen.
final class ScreenshotToastController {
    static let shared = ScreenshotToastController()

    private static let fade: TimeInterval = 0.18
    private static let bottomInset: CGFloat = 80

    private var panel: OverlayPanel?
    private var hideWork: DispatchWorkItem?

    private init() {}

    func show(_ toast: ScreenshotToast, on screen: NSScreen?, avoiding: [CGRect] = []) {
        show(text: toast.text, symbolName: toast.symbolName, warning: toast.isWarning, duration: toast.duration,
             on: screen, avoiding: avoiding)
    }

    /// Any tool's one-line confirmation, such as the clipboard history's.
    func show(text: String, on screen: NSScreen?) {
        show(text: text, symbolName: "checkmark.circle.fill", warning: false, duration: 1.5, on: screen,
             avoiding: [])
    }

    private func show(text: String, symbolName: String, warning: Bool, duration: TimeInterval,
                      on screen: NSScreen?, avoiding: [CGRect]) {
        hideWork?.cancel()
        panel?.orderOut(nil)

        let host = NSHostingController(rootView: ScreenshotToastView(text: text, symbolName: symbolName,
                                                                     warning: warning))
        host.view.layoutSubtreeIfNeeded()
        let size = host.view.fittingSize
        let panel = OverlayPanel(contentRect: CGRect(origin: .zero, size: size),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.contentViewController = host
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        panel.setFrame(ScreenshotPinLayout.noticeFrame(size: size, avoiding: avoiding, visibleFrame: visible,
                                                       inset: Self.bottomInset),
                       display: false)
        panel.alphaValue = 0
        self.panel = panel
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fade
            panel.animator().alphaValue = 1
        }

        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Self.fade
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
                if self?.panel === panel { self?.panel = nil }
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}

private struct ScreenshotToastView: View {
    let text: String
    let symbolName: String
    let warning: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbolName)
                .foregroundStyle(warning ? .orange : .green)
            Text(text)
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        .fixedSize()
    }
}
