// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

#if FIXDOCK_DEVELOPER
import AppKit

/// Developer build only (`build.sh --dev`), so the person can try the scanner
/// receiver's listener and pairing on their own Mac before its settings page
/// exists:
///
///     open -n "FixDock (Developer).app" --args -scannerReceiverLinkCheck 120
///
/// For that many seconds (at most 600) it advertises `_fixdock-scan._tcp` as
/// `FixDock-` and four digits, lets in the devices paired in the developer
/// build's Keychain, and opens Connect a device with its QR. An allowed device
/// is kept in that Keychain. Records are answered `nack paused`, so nothing is
/// typed. `dns-sd -B _fixdock-scan._tcp` lists it; the diagnostics log has its lines.
final class ScannerReceiverLinkCheck: ScannerReceiverLinkDelegate {
    static let maxSeconds: TimeInterval = 600
    private static var running: ScannerReceiverLinkCheck?

    private let keychain = ScannerPairingKeychain.app
    private let receiver: ScannerLinkPeer
    private var link: ScannerReceiverLink?

    private init(receiver: ScannerLinkPeer) {
        self.receiver = receiver
    }

    static func startIfAsked(defaults: UserDefaults = .standard) {
        let seconds = min(defaults.double(forKey: "scannerReceiverLinkCheck"), maxSeconds)
        guard seconds >= 1 else { return }
        let check = ScannerReceiverLinkCheck(receiver: ScannerLink.receiver(app: "\(AppInfo.name) \(AppInfo.version)"))
        let link = ScannerReceiverLink(receiver: check.receiver, delegate: check)
        link.onListening = { [name = check.receiver.name] port in
            DiagnosticsJournal.shared.record("scanner link check: " + (port == nil ? "listener failed" : "advertised as \(name)"))
        }
        link.start(keys: check.pairedKeys())
        check.link = link
        running = check
        check.showQR()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            link.stop()
            running = nil
            DiagnosticsJournal.shared.record("scanner link check: stopped")
        }
    }

    private func pairedKeys() -> [String: Data] {
        Dictionary(keychain.devices().map { ($0.id, $0.key) }, uniquingKeysWith: { _, newer in newer })
    }

    private func showQR() {
        guard let link else { return }
        let window = link.openPairing()
        let value = ScannerPairing.qrValue(receiverId: receiver.id, secret: window.secret, name: receiver.name)
        ScannerPairingPanel.shared.showQR(value, until: window.openedAt + ScannerPairing.window) { [weak link] in
            link?.closePairing()
        }
    }

    func linkWelcome(device: String, session: String) -> ScannerLinkWelcome {
        ScannerLinkWelcome(state: .paused, lastSeq: 0, output: ScannerLinkOutput(fieldKey: .tab, endKey: .enter))
    }

    func linkRecord(device: String, session: String, seq: Int, fields: [ScannerLinkField],
                    reply: @escaping (ScannerLinkMessage) -> Void) {
        reply(.nack(session: session, seq: seq, reason: .paused, expectedSeq: nil, versions: nil))
    }

    func linkPairingOffer(_ offer: ScannerPairingFlow.Offer, answer: @escaping (Bool) -> Void) {
        DispatchQueue.main.async { ScannerPairingPanel.shared.showOffer(offer, answer: answer) }
    }

    func linkPairingFinished(_ result: ScannerPairingMessage.Result, device: ScannerPairedDevice?) {
        if let device, keychain.save(device) { link?.setKeys(pairedKeys()) }
        DiagnosticsJournal.shared.record("scanner link check: pairing \(result.rawValue)")
        DispatchQueue.main.async { ScannerPairingPanel.shared.showResult(result) }
    }
}
#endif
