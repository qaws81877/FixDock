// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

#if FIXDOCK_DEVELOPER
import Foundation

/// Developer build only (`build.sh --dev`), so the person can see the scanner
/// receiver's listener on their own Mac before its settings page exists:
///
///     open -n "FixDock (Developer).app" --args -scannerReceiverLinkCheck 120
///
/// For that many seconds (at most 600) it advertises `_fixdock-scan._tcp` as
/// `FixDock-` and four digits, then closes. No device is paired, so every
/// connection fails its handshake and nothing is typed. `dns-sd -B
/// _fixdock-scan._tcp` lists it; the diagnostics log has its lines.
enum ScannerReceiverLinkCheck {
    static let maxSeconds: TimeInterval = 600
    private static var link: ScannerReceiverLink?

    static func startIfAsked(defaults: UserDefaults = .standard) {
        let seconds = min(defaults.double(forKey: "scannerReceiverLinkCheck"), maxSeconds)
        guard seconds >= 1 else { return }
        let receiver = ScannerLinkPeer(id: UUID().uuidString, name: ScannerLink.instanceName(),
                                       app: "\(AppInfo.name) \(AppInfo.version)")
        let link = ScannerReceiverLink(receiver: receiver, delegate: nil)
        link.onListening = { port in
            DiagnosticsJournal.shared.record("scanner link check: " + (port == nil ? "listener failed" : "advertised as \(receiver.name)"))
        }
        link.start(keys: [:])
        self.link = link
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            link.stop()
            self.link = nil
            DiagnosticsJournal.shared.record("scanner link check: stopped")
        }
    }
}
#endif
