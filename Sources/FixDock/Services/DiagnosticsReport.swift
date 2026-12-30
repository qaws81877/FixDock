// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import Carbon.HIToolbox

/// The text the feedback sheet shows and copies. Plain English so it reads
/// the same whoever receives it. It holds state and health events only:
/// no snippet triggers or texts, no exception lists, no typed keys.
/// Nothing here leaves the Mac unless the person pastes it somewhere.
enum DiagnosticsReport {
    /// The note on top of a `snapshot()`.
    static func compose(comment: String, snapshot: String) -> String {
        "FixDock feedback\n\nComment:\n\(note(comment))\n\n\(snapshot)"
    }

    /// An idea, with `systemInfo()` only when the person opted in.
    static func composeIdea(comment: String, systemInfo: String?) -> String {
        let body = "FixDock idea\n\nIdea:\n\(note(comment))\n"
        guard let systemInfo else { return body }
        return body + "\n" + systemInfo
    }

    /// Versions, model and language: the part an idea may carry.
    static func systemInfo() -> String {
        [
            "App: \(AppInfo.name) \(AppInfo.version) (\(AppInfo.buildNumber)), \(Bundle.main.bundleIdentifier ?? "no bundle id")",
            "macOS: \(ProcessInfo.processInfo.operatingSystemVersionString), \(hardwareModel() ?? "unknown model")",
            "Language: \(L10n.shared.language.rawValue)",
            "Report time: \(timestamp(Date()))",
        ].joined(separator: "\n") + "\n"
    }

    /// State and recent events, read once when the sheet opens. Main thread.
    static func snapshot() -> String {
        let health = KeyTapHealth.shared
        let defaults = UserDefaults.standard
        var out: [String] = []

        out.append(systemInfo().trimmingCharacters(in: .newlines))
        out.append("Accessibility: \(AXIsProcessTrusted() ? "granted" : "missing")")
        out.append("Session on screen: \(SessionActivity.shared.isActive ? "yes" : "no")")
        let installed = AppFeature.allCases.filter(\.isAvailable).map(\.rawValue)
        out.append("Tools installed: \(installed.isEmpty ? "none" : installed.joined(separator: ", "))")
        out.append("")

        health.refreshSecureInput()
        let quit = QuitProtectionService.shared
        out.append("Quit protection: Command-Q \(onOff(defaults.bool(forKey: DefaultsKey.quitProtectionQuitEnabled))), Command-W \(onOff(defaults.bool(forKey: DefaultsKey.quitProtectionCloseEnabled))), Esc \(onOff(defaults.bool(forKey: DefaultsKey.quitProtectionEscapeEnabled))), tap \(describe(health.state(of: .quitProtection)))\(quit.isWaitingForAccessibility ? ", waiting for Accessibility" : "")")
        let snippets = TextSnippetSupport.decode(defaults.data(forKey: DefaultsKey.textSnippets))
        out.append("Text snippets: \(onOff(defaults.bool(forKey: DefaultsKey.textSnippetsEnabled))), \(snippets.filter(\.enabled).count) of \(snippets.count) enabled, tap \(describe(health.state(of: .textSnippets)))")
        // The state only: never a word the person typed.
        out.append("Layout fix: \(onOff(defaults.bool(forKey: DefaultsKey.layoutFixEnabled))), while typing \(onOff(defaults.bool(forKey: DefaultsKey.layoutFixWhileTyping))), \(LayoutFixService.shared.mode), \(LayoutFixService.shared.learnedWords.count) learned, tap \(describe(health.state(of: .layoutFix)))")
        out.append("Input switch: \(onOff(defaults.bool(forKey: DefaultsKey.inputSwitchEnabled))), tap \(describe(health.state(of: .inputSwitch)))")
        // The state and counts only: never a value, a device or its name.
        if AppFeature.scannerReceiver.isAvailable {
            out.append(ScannerReceiverService.shared.diagnosticsLine)
        }
        let cleaning = CleaningModeManager.shared.isActive
        out.append("Cleaning mode: \(onOff(cleaning)), tap \(describe(health.state(of: .cleaningMode)))\(cleaning && health.secureInput != nil ? ", keys may pass the lock (secure input)" : "")")
        if let secure = health.secureInput {
            out.append("Secure input: ON, reported pid \(secure.processIdentifier.map(String.init) ?? "unknown") (\(secure.applicationName ?? "unknown"))\(secure.holderExited ? ", process gone" : "")")
        } else {
            out.append("Secure input: \(IsSecureEventInputEnabled() ? "ON" : "off")")
        }
        out.append("")

        let events = DiagnosticsJournal.shared.recent(100)
        out.append("Recent key tap events (oldest first, \(events.count)):")
        out.append(contentsOf: events.isEmpty ? ["(none)"] : events)
        return out.joined(separator: "\n") + "\n"
    }

    private static func note(_ comment: String) -> String {
        let note = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        return note.isEmpty ? "(none)" : note
    }

    private static func onOff(_ value: Bool) -> String { value ? "on" : "off" }

    private static func describe(_ state: KeyTapHealth.TapState) -> String {
        switch state {
        case .off: return "off"
        case .running: return "running"
        case .failed: return "FAILED to start"
        case .parked: return "left off after repeated timeouts"
        case .stopped: return "STOPPED retrying"
        }
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    private static func hardwareModel() -> String? {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }
}
