// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

#if FIXDOCK_DEVELOPER
import AppKit

/// Developer build only (`build.sh --dev`), so the person can check the
/// scanner receiver's typing on their own Mac before a phone can send:
///
///     open -n "FixDock (Developer).app" --args -scannerReceiverTypingCheck 5
///
/// Every 5 seconds it types one test record (`TEST-0001`, Tab, `ABCD1234EF01`,
/// Return; the serial counts up) through the same checks a received record
/// gets, into TextEdit, Excel, Numbers or Safari only. A record that is held
/// back is tried again at the next tick. One that stops partway, the focus
/// having left the field, ends the check, so nothing goes where it moved. It
/// stops after 30 typed records (`-scannerReceiverTypingCheckCount` lowers
/// that) or 300 tries. `-scannerReceiverTypingCheckValue` replaces
/// `TEST-0001`. Results go to the diagnostics log by number and outcome, with
/// the focus reading of a focus block, never the typed text.
enum ScannerReceiverTypingCheck {
    static let allowedApps: Set<String> = [
        "com.apple.TextEdit", "com.microsoft.Excel", "com.apple.Safari",
        // Numbers.app and Numbers Creator Studio.app, which can be installed
        // side by side, carry different IDs.
        "com.apple.iWork.Numbers", "com.apple.Numbers",
    ]
    static let maxRecords = 30
    static let maxTries = 300

    static func startIfAsked(defaults: UserDefaults = .standard) {
        let interval = defaults.double(forKey: "scannerReceiverTypingCheck")
        guard interval >= 1 else { return }
        let asked = defaults.integer(forKey: "scannerReceiverTypingCheckCount")
        let count = asked > 0 ? min(asked, maxRecords) : maxRecords
        let value = defaults.string(forKey: "scannerReceiverTypingCheckValue") ?? "TEST-0001"
        DiagnosticsJournal.shared.record("scanner typing check: start, \(count) records")
        tick(number: 1, count: count, triesLeft: maxTries, interval: interval, value: value)
    }

    private static func tick(number: Int, count: Int, triesLeft: Int, interval: TimeInterval, value: String) {
        guard number <= count, triesLeft > 0 else {
            DiagnosticsJournal.shared.record("scanner typing check: stop after \(number - 1) records")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + interval) {
            let fields = [ScannerLinkField(kind: "part", value: value),
                          ScannerLinkField(kind: "serial", value: String(format: "ABCD1234EF%02d", number))]
            let focus = ScannerFocusTracker()
            ScannerReceiverTyping.typeWhenReady(fields, between: .tab, end: .enter, conditions: { part, afterValue in
                let front = NSWorkspace.shared.frontmostApplication
                let focusInPlace = front.map {
                    focus.allows(part: part, afterValue: afterValue, processID: $0.processIdentifier)
                } ?? false
                return ScannerReceiverTyping.conditions(receiving: true, paused: false,
                                                        frontAppAllowed: allowedApps.contains(front?.bundleIdentifier ?? ""),
                                                        focusInPlace: focusInPlace)
            }, sink: HIDEventSink()) { outcome in
                let reading = focus.last.map {
                    "focus start \($0.isStart), text \($0.isText), near \($0.nearStart), window \($0.sameWindow), toolbar \($0.inToolbar)"
                } ?? "no focused element"
                switch outcome {
                case .typed:
                    DiagnosticsJournal.shared.record("scanner typing check \(number): typed")
                    tick(number: number + 1, count: count, triesLeft: triesLeft - 1, interval: interval, value: value)
                case .held(let block):
                    DiagnosticsJournal.shared.record("scanner typing check \(number): \(block)\(block == .focusBlocked ? ", \(reading)" : "")")
                    tick(number: number, count: count, triesLeft: triesLeft - 1, interval: interval, value: value)
                case .stopped(let block, let part):
                    DiagnosticsJournal.shared.record(
                        "scanner typing check \(number): \(block) before part \(part + 1), \(reading); stop after \(number - 1) records")
                }
            }
        }
    }
}
#endif
