// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// The Connect a device window: the QR with its countdown (PAIR-1, PAIR-2),
/// then the check code with Allow and Deny (PAIR-5), then how it ended.
/// Allow has no keyboard shortcut, so only a click pairs a device.
final class ScannerPairingPanel: NSObject, NSWindowDelegate {
    static let shared = ScannerPairingPanel()

    final class Model: ObservableObject {
        enum Step: Equatable {
            case qr(value: String, until: Date)
            case compare(name: String, fingerprint: String, code: String)
            case done(ScannerPairingMessage.Result)
        }

        @Published var step = Step.done(.denied)
        fileprivate var answer: ((Bool) -> Void)?

        func respond(_ allow: Bool) {
            let answer = self.answer
            self.answer = nil
            answer?(allow)
        }
    }

    private let model = Model()
    private var window: NSWindow?
    private var onClose: (() -> Void)?

    /// Main thread. `onClose` runs when the person closes the window first.
    func showQR(_ value: String, until: Date, onClose: @escaping () -> Void) {
        self.onClose = onClose
        model.answer = nil
        model.step = .qr(value: value, until: until)
        present()
    }

    /// Main thread.
    func showOffer(_ offer: ScannerPairingFlow.Offer, answer: @escaping (Bool) -> Void) {
        model.answer = answer
        model.step = .compare(name: offer.name, fingerprint: offer.fingerprint, code: offer.checkCode)
        present()
    }

    /// Main thread.
    func showResult(_ result: ScannerPairingMessage.Result) {
        onClose = nil
        model.answer = nil
        model.step = .done(result)
        present()
    }

    private func present() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: ScannerPairingView(model: model)))
            window.styleMask = [.titled, .closable]
            // The person scans it with a phone, so it stays above other
            // windows even when macOS does not bring FixDock forward.
            window.level = .floating
            window.title = L10n.shared.s.scannerPairingTitle
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        window?.orderFrontRegardless()
        window?.makeKey()
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        model.respond(false)
        let onClose = self.onClose
        self.onClose = nil
        onClose?()
    }
}

private struct ScannerPairingView: View {
    @ObservedObject var model: ScannerPairingPanel.Model
    @ObservedObject private var l10n = L10n.shared
    private var s: Strings { l10n.s }

    var body: some View {
        VStack(spacing: 14) {
            switch model.step {
            case .qr(let value, let until):
                Text(s.scannerPairingScanTitle).font(.headline)
                if let image = Self.qrImage(value) {
                    Image(nsImage: image).interpolation(.none).resizable().frame(width: 220, height: 220)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(String(format: s.scannerPairingSecondsLeftFormat,
                                max(0, Int(until.timeIntervalSince(context.date).rounded(.up)))))
                        .monospacedDigit()
                }
                Text(s.scannerPairingScanCaption).font(.caption).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            case .compare(let name, let fingerprint, let code):
                Text(s.scannerPairingCompareTitle).font(.headline)
                Text("\(name) \(fingerprint)").foregroundStyle(.secondary)
                Text(code).font(.system(size: 40, weight: .semibold, design: .monospaced))
                Text(s.scannerPairingCompareCaption).font(.caption).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(s.scannerPairingDeny) { model.respond(false) }
                    Button(s.scannerPairingAllow) { model.respond(true) }
                }
            case .done(let result):
                Text(message(result)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24)
        .frame(width: 320)
    }

    private func message(_ result: ScannerPairingMessage.Result) -> String {
        switch result {
        case .allowed: return s.scannerPairingAllowed
        case .denied: return s.scannerPairingDenied
        case .expired: return s.scannerPairingExpired
        }
    }

    /// The QR value as a crisp image, enlarged without smoothing.
    private static func qrImage(_ value: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let rep = NSCIImageRep(ciImage: output)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}
