// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import CoreGraphics
import Foundation

enum QuitProtectionShortcut: String, CaseIterable, Identifiable {
    case quit
    case close
    case escape

    static let escapeKeyCode: Int64 = 53

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .quit: return "⌘Q"
        case .close: return "⌘W"
        case .escape: return "Esc"
        }
    }
    /// Esc is pressed bare; the other two are Command shortcuts.
    var usesCommand: Bool { self != .escape }
    /// A slip on Esc is a short tap, and only some apps lose work to it.
    var defaultMode: QuitProtectionMode { self == .escape ? .doublePress : .hold }
    var defaultScope: QuitProtectionScope { self == .escape ? .selectedOnly : .all }
}

enum QuitProtectionMode: String, CaseIterable, Identifiable {
    case hold
    case doublePress
    case extraModifier

    var id: String { rawValue }
}

enum QuitProtectionExtraModifier: String, CaseIterable, Identifiable {
    case shift
    case option
    case control

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .shift: return "⇧"
        case .option: return "⌥"
        case .control: return "⌃"
        }
    }
    var flag: CGEventFlags {
        switch self {
        case .shift: return .maskShift
        case .option: return .maskAlternate
        case .control: return .maskControl
        }
    }
}

enum QuitProtectionScope: String, CaseIterable, Identifiable {
    case all
    case selectedOnly
    case allExceptSelected

    var id: String { rawValue }
}

struct QuitProtectionConfiguration: Equatable {
    var enabled: Bool
    var mode: QuitProtectionMode
    var holdDurationMilliseconds: Double
    var doublePressIntervalMilliseconds: Double
    var extraModifier: QuitProtectionExtraModifier
    var scope: QuitProtectionScope
    var exceptions: [String]
    var showFeedback: Bool

    func protects(bundleIdentifier: String?) -> Bool {
        enabled && QuitProtectionSupport.scopeAllows(scope, bundleIdentifier: bundleIdentifier, exceptions: exceptions)
    }
}

extension QuitProtectionConfiguration {
    init(for shortcut: QuitProtectionShortcut, defaults: UserDefaults) {
        let keys = shortcut.keys
        enabled = defaults.bool(forKey: keys.enabled)
        mode = QuitProtectionSupport.modeFor(defaults.string(forKey: keys.mode), shortcut: shortcut)
        holdDurationMilliseconds = QuitProtectionSupport.sanitizedHoldDuration(defaults.double(forKey: keys.holdDuration))
        doublePressIntervalMilliseconds = QuitProtectionSupport.sanitizedDoublePressInterval(defaults.double(forKey: keys.doubleInterval))
        extraModifier = QuitProtectionSupport.extraModifierFor(defaults.string(forKey: keys.extraModifier))
        scope = QuitProtectionSupport.scopeFor(defaults.string(forKey: keys.scope), shortcut: shortcut)
        exceptions = QuitProtectionSupport.exceptions(for: shortcut, defaults: defaults)
        showFeedback = defaults.bool(forKey: keys.showFeedback)
    }
}

extension QuitProtectionShortcut {
    struct Keys {
        let enabled, mode, holdDuration, doubleInterval, extraModifier, scope, exceptions, showFeedback: String
    }

    var keys: Keys {
        switch self {
        case .quit:
            return Keys(enabled: DefaultsKey.quitProtectionQuitEnabled,
                        mode: DefaultsKey.quitProtectionQuitMode,
                        holdDuration: DefaultsKey.quitProtectionQuitHoldDurationMs,
                        doubleInterval: DefaultsKey.quitProtectionQuitDoubleIntervalMs,
                        extraModifier: DefaultsKey.quitProtectionQuitExtraModifier,
                        scope: DefaultsKey.quitProtectionQuitScope,
                        exceptions: DefaultsKey.quitProtectionQuitExceptions,
                        showFeedback: DefaultsKey.quitProtectionQuitShowFeedback)
        case .close:
            return Keys(enabled: DefaultsKey.quitProtectionCloseEnabled,
                        mode: DefaultsKey.quitProtectionCloseMode,
                        holdDuration: DefaultsKey.quitProtectionCloseHoldDurationMs,
                        doubleInterval: DefaultsKey.quitProtectionCloseDoubleIntervalMs,
                        extraModifier: DefaultsKey.quitProtectionCloseExtraModifier,
                        scope: DefaultsKey.quitProtectionCloseScope,
                        exceptions: DefaultsKey.quitProtectionCloseExceptions,
                        showFeedback: DefaultsKey.quitProtectionCloseShowFeedback)
        case .escape:
            return Keys(enabled: DefaultsKey.quitProtectionEscapeEnabled,
                        mode: DefaultsKey.quitProtectionEscapeMode,
                        holdDuration: DefaultsKey.quitProtectionEscapeHoldDurationMs,
                        doubleInterval: DefaultsKey.quitProtectionEscapeDoubleIntervalMs,
                        extraModifier: DefaultsKey.quitProtectionEscapeExtraModifier,
                        scope: DefaultsKey.quitProtectionEscapeScope,
                        exceptions: DefaultsKey.quitProtectionEscapeExceptions,
                        showFeedback: DefaultsKey.quitProtectionEscapeShowFeedback)
        }
    }
}

enum QuitProtectionSupport {
    static let holdDurationRange = 250.0...2_000.0
    static let doublePressIntervalRange = 200.0...1_500.0
    static let defaultHoldDurationMilliseconds = 800.0
    static let defaultDoublePressIntervalMilliseconds = 600.0

    /// The apps Esc protection starts with, by bundle id. The names stand in
    /// for the ones this Mac does not have.
    static let browserNames: [String: String] = [
        "com.apple.Safari": "Safari",
        "com.google.Chrome": "Google Chrome",
        "com.microsoft.edgemac": "Microsoft Edge",
        "org.mozilla.firefox": "Firefox",
        "com.naver.Whale": "NAVER Whale",
        "company.thebrowser.Browser": "Arc",
        "com.brave.Browser": "Brave Browser",
    ]

    static func exceptions(for shortcut: QuitProtectionShortcut, defaults: UserDefaults) -> [String] {
        (defaults.array(forKey: shortcut.keys.exceptions) as? [String] ?? [])
            .filter { !$0.isEmpty }
            .sorted()
    }

    static func sanitizedHoldDuration(_ value: Double) -> Double {
        guard value.isFinite else { return defaultHoldDurationMilliseconds }
        return min(max(value, holdDurationRange.lowerBound), holdDurationRange.upperBound)
    }

    static func sanitizedDoublePressInterval(_ value: Double) -> Double {
        guard value.isFinite else { return defaultDoublePressIntervalMilliseconds }
        return min(max(value, doublePressIntervalRange.lowerBound), doublePressIntervalRange.upperBound)
    }

    /// CGEvent timestamps are monotonic nanoseconds. Confirmation uses them
    /// directly so a busy main run loop cannot make a valid second press miss
    /// its configured interval.
    static func isWithinDoublePressInterval(firstTimestamp: UInt64,
                                            secondTimestamp: UInt64,
                                            intervalMilliseconds: Double) -> Bool {
        guard secondTimestamp >= firstTimestamp else { return false }
        let allowedNanoseconds = UInt64(
            sanitizedDoublePressInterval(intervalMilliseconds) * 1_000_000
        )
        return secondTimestamp - firstTimestamp <= allowedNanoseconds
    }

    static func usesNativeQuitRequest(for shortcut: QuitProtectionShortcut,
                                      bundleIdentifier: String? = nil,
                                      confirmedWithExtraModifier: Bool = false) -> Bool {
        guard shortcut == .quit else { return false }
        guard let bundleIdentifier else { return true }
        if requiresSyntheticQuit(bundleIdentifier: bundleIdentifier) {
            return false
        }
        // These send each held key on its own, not the flags of the replayed
        // press, so with the extra modifier still down the other computer
        // would get ⇧⌘Q or ⌃⌘Q. Quitting the app itself does less harm.
        if keyForwardingBundleIdentifiers.contains(bundleIdentifier) {
            return confirmedWithExtraModifier
        }
        return true
    }

    static func requiresSyntheticQuit(bundleIdentifier: String) -> Bool {
        bundleIdentifier == "com.valvesoftware.steam"
    }

    /// Remote screens and virtual machines pass ⌘Q on to the computer they
    /// show, which quits its own app. Terminating one of them instead quits
    /// the local window onto that computer.
    static let keyForwardingBundleIdentifiers: Set<String> = [
        // Remote screens
        "com.apple.ScreenSharing",
        "com.apple.RemoteDesktop",
        "com.microsoft.rdc.macos",
        "com.p5sys.jump.mac.viewer",
        "com.p5sys.jump.mac.viewer.web",
        "com.edovia.screens.5",
        "com.realvnc.rvncconnect",
        "com.realvnc.vncviewer",
        "com.teamviewer.TeamViewer",
        "com.philandro.anydesk",
        "com.carriez.rustdesk",
        "com.splashtop.stb.macosx",
        "com.splashtop.stp.macosx",
        "com.2X.Client.Mac",
        "com.lemonmojo.RoyalTSX.App",
        "com.devolutions.remotedesktopmanager",
        "com.citrix.receiver.icaviewer.mac",
        "com.omnissa.horizon.client.mac",
        "com.vmware.horizon",
        "tv.parsec.www",
        "com.moonlight-stream.Moonlight",
        // Virtual machines
        "com.parallels.desktop.console",
        "com.parallels.desktop.appstore",
        "com.vmware.fusion",
        "com.utmapp.UTM",
        "org.virtualbox.app.VirtualBoxVM",
        "codes.rambo.VirtualBuddy",
    ]

    /// Whether a key down opens or steps macOS's own app switcher. Upstream
    /// reads the WindowServer's hotkey table to follow a remapped switcher;
    /// FixDock has no switcher of its own and assumes the factory ⌘Tab,
    /// forward or back.
    static func opensNativeSwitcher(keyCode: Int64, flags: CGEventFlags) -> Bool {
        keyCode == 48 && !flags.contains(.maskControl) && !flags.contains(.maskAlternate)
    }

    static func scopeAllows(_ scope: QuitProtectionScope,
                            bundleIdentifier: String?,
                            exceptions: [String]) -> Bool {
        let contains = bundleIdentifier.map { exceptions.contains($0) } ?? false
        switch scope {
        case .all: return true
        case .selectedOnly: return contains
        case .allExceptSelected: return !contains
        }
    }

    /// Only the exact shortcut is protected by hold/double press.
    /// Extra-modifier mode deliberately claims the bare shortcut too, so a
    /// user cannot bypass protection by pressing plain Command-Q/Command-W.
    static func isBaseShortcut(_ flags: CGEventFlags, _ shortcut: QuitProtectionShortcut) -> Bool {
        flags.contains(.maskCommand) == shortcut.usesCommand
            && !flags.contains(.maskControl) && !flags.contains(.maskAlternate) && !flags.contains(.maskShift)
    }

    static func isExtraShortcut(_ flags: CGEventFlags,
                                _ shortcut: QuitProtectionShortcut,
                                extraModifier: QuitProtectionExtraModifier) -> Bool {
        flags.contains(extraModifier.flag)
            && isBaseShortcut(flags.subtracting(extraModifier.flag), shortcut)
    }

    /// Which Command shortcut a key is. `commandLabel` is what the layout's
    /// Command table types on this key, the table macOS resolves Command-Q
    /// through; `keyCharacter` is the bare one, "й" on Russian and ";" on
    /// Greek for the very key that quits. The key code is the US position,
    /// used only while no layout and no character can be read.
    static func commandShortcut(keyCharacter: String?,
                                keyCode: Int64,
                                commandLabel: String?) -> QuitProtectionShortcut? {
        if let label = commandLabel ?? keyCharacter {
            switch label.lowercased() {
            case "q": return .quit
            case "w": return .close
            default: return nil
            }
        }
        switch keyCode {
        case 12: return .quit
        case 13: return .close
        default: return nil
        }
    }

    static func modeFor(_ rawValue: String?, shortcut: QuitProtectionShortcut) -> QuitProtectionMode {
        guard let rawValue, let value = QuitProtectionMode(rawValue: rawValue) else { return shortcut.defaultMode }
        return value
    }

    static func extraModifierFor(_ rawValue: String?) -> QuitProtectionExtraModifier {
        guard let rawValue, let value = QuitProtectionExtraModifier(rawValue: rawValue) else { return .shift }
        return value
    }

    static func scopeFor(_ rawValue: String?, shortcut: QuitProtectionShortcut) -> QuitProtectionScope {
        guard let rawValue, let value = QuitProtectionScope(rawValue: rawValue) else { return shortcut.defaultScope }
        return value
    }
}

/// Decides what the tap does with each key, free of events, timers and
/// windows. The service reads the key, does what the verdict says and tells
/// the gate when a hold ran its time or a wait ran out.
struct QuitProtectionGate {
    struct Key {
        var keyCode: Int64
        var flags: CGEventFlags
        var isRepeat: Bool
        /// Monotonic nanoseconds, as CGEvent stamps them.
        var timestamp: UInt64
    }

    struct Pending: Equatable {
        let shortcut: QuitProtectionShortcut
        let mode: QuitProtectionMode
        let timestamp: UInt64
        let targetProcessIdentifier: pid_t?
    }

    enum Verdict: Equatable {
        case pass
        /// The person's own event goes on, without the modifier that confirmed it.
        case passRemoving(QuitProtectionExtraModifier)
        case swallow
        /// Swallowed, and `pending` now waits for the confirmation.
        case ask
        /// Swallowed, and the service carries the shortcut out.
        case confirm(QuitProtectionShortcut, targetProcessIdentifier: pid_t?, removing: QuitProtectionExtraModifier?)
    }

    /// The Esc press that is physically down, when protection dealt with it.
    /// Its repeats never reach the app, and its release goes where its key
    /// down went, so an app never sees one without the other.
    private enum EscapePress: Equatable {
        case held
        case delivered(removing: QuitProtectionExtraModifier?)
    }

    private(set) var pending: Pending?
    /// A confirmed Command shortcut whose release is still to come.
    private var swallowed: QuitProtectionShortcut?
    private var escapePress: EscapePress?

    /// A press this service took over: either waiting for the confirmation
    /// that lets it through, or waiting for the release that closes it. Both
    /// make the keys that follow this service's business.
    private var hasPressInFlight: Bool { pending != nil || swallowed != nil }

    /// `commandShortcut` costs a layout lookup and `configuration` a read of
    /// the preferences, so both are asked only for a key that may need them.
    /// `configuration` answers nil where the shortcut is not protected.
    mutating func keyDown(_ key: Key,
                          targetProcessIdentifier: pid_t?,
                          commandShortcut: () -> QuitProtectionShortcut?,
                          configuration: (QuitProtectionShortcut) -> QuitProtectionConfiguration?) -> Verdict {
        if key.keyCode == QuitProtectionShortcut.escapeKeyCode {
            if let pending, pending.shortcut != .escape {
                self.pending = nil
                return .swallow
            }
            return escapeDown(key, targetProcessIdentifier: targetProcessIdentifier,
                              configuration: configuration(.escape))
        }
        // Typing went on after a first Esc: the next Esc is a first one again.
        if pending?.shortcut == .escape { pending = nil }

        // Every branch below either needs Command held or belongs to a press
        // already in flight, and reading which key this is costs an NSEvent
        // plus a layout lookup on a tap that sees every keystroke on the Mac.
        // Ordinary typing stops here.
        let command = key.flags.contains(.maskCommand)
        guard command || hasPressInFlight else { return .pass }

        let shortcut = commandShortcut()
        if let swallowed, shortcut == swallowed || key.isRepeat { return .swallow }
        if let pending, shortcut != pending.shortcut { self.pending = nil }
        guard let shortcut, let configuration = configuration(shortcut) else { return .pass }
        if key.isRepeat, command { return .swallow }

        if configuration.mode == .extraModifier,
           QuitProtectionSupport.isExtraShortcut(key.flags, shortcut, extraModifier: configuration.extraModifier) {
            pending = nil
            swallowed = shortcut
            return .confirm(shortcut, targetProcessIdentifier: targetProcessIdentifier,
                            removing: configuration.extraModifier)
        }
        guard QuitProtectionSupport.isBaseShortcut(key.flags, shortcut) else { return .pass }
        if let first = pending, confirms(key, after: first, configuration) {
            pending = nil
            swallowed = shortcut
            return .confirm(shortcut, targetProcessIdentifier: first.targetProcessIdentifier, removing: nil)
        }
        pending = Pending(shortcut: shortcut, mode: configuration.mode, timestamp: key.timestamp,
                          targetProcessIdentifier: targetProcessIdentifier)
        return .ask
    }

    /// A confirmed Esc is the person's own event let through, not a copy:
    /// nothing is posted that could arrive late or twice. Only a hold, which
    /// has no key event at its end, is posted by the service.
    private mutating func escapeDown(_ key: Key,
                                     targetProcessIdentifier: pid_t?,
                                     configuration: @autoclosure () -> QuitProtectionConfiguration?) -> Verdict {
        if key.isRepeat { return escapePress == nil ? .pass : .swallow }
        escapePress = nil
        let first = pending
        pending = nil
        guard let configuration = configuration() else { return .pass }

        if configuration.mode == .extraModifier,
           QuitProtectionSupport.isExtraShortcut(key.flags, .escape, extraModifier: configuration.extraModifier) {
            escapePress = .delivered(removing: configuration.extraModifier)
            return .passRemoving(configuration.extraModifier)
        }
        guard QuitProtectionSupport.isBaseShortcut(key.flags, .escape) else { return .pass }
        if let first, confirms(key, after: first, configuration) {
            escapePress = .delivered(removing: nil)
            return .pass
        }
        escapePress = .held
        pending = Pending(shortcut: .escape, mode: configuration.mode, timestamp: key.timestamp,
                          targetProcessIdentifier: targetProcessIdentifier)
        return .ask
    }

    private func confirms(_ key: Key, after first: Pending, _ configuration: QuitProtectionConfiguration) -> Bool {
        configuration.mode == .doublePress && first.mode == .doublePress
            && QuitProtectionSupport.isWithinDoublePressInterval(
                firstTimestamp: first.timestamp,
                secondTimestamp: key.timestamp,
                intervalMilliseconds: configuration.doublePressIntervalMilliseconds
            )
    }

    mutating func keyUp(_ key: Key, commandShortcut: () -> QuitProtectionShortcut?) -> Verdict {
        if key.keyCode == QuitProtectionShortcut.escapeKeyCode {
            defer { escapePress = nil }
            switch escapePress {
            case nil, .delivered(removing: nil): return .pass
            case .delivered(let modifier?): return .passRemoving(modifier)
            case .held:
                if pending?.shortcut == .escape { releasePending() }
                return .swallow
            }
        }
        // A release only matters to a press this service is holding. Command
        // cannot be required here the way it is above: the release of Q may
        // well arrive after Command was let go.
        guard hasPressInFlight else { return .pass }
        let shortcut = commandShortcut()
        if let swallowed, shortcut == swallowed {
            self.swallowed = nil
            return .swallow
        }
        guard let pending, shortcut == pending.shortcut else { return .pass }
        releasePending()
        return .swallow
    }

    /// The first of two presses goes on waiting; a hold or a reminder ends.
    private mutating func releasePending() {
        if pending?.mode != .doublePress { pending = nil }
    }

    mutating func flagsChanged(_ flags: CGEventFlags) {
        if pending?.shortcut.usesCommand == true, !flags.contains(.maskCommand) { pending = nil }
    }

    /// The hold ran its time. Answers what to carry out, if it is still held.
    mutating func holdCompleted() -> Pending? {
        guard let held = pending, held.mode == .hold else { return nil }
        pending = nil
        if held.shortcut.usesCommand { swallowed = held.shortcut }
        return held
    }

    mutating func appActivated(_ processIdentifier: pid_t) {
        if let pending, pending.targetProcessIdentifier != processIdentifier { self.pending = nil }
    }

    mutating func cancelPending() { pending = nil }

    /// Drops the presses in flight: macOS's switcher took over, or the tap
    /// missed events. An Esc that is held stays held until its release or the
    /// next press; its repeats would otherwise reach the app as an Esc.
    mutating func yield() {
        pending = nil
        swallowed = nil
    }
}

extension Strings {
    func quitProtectionHoldHUDFormat(for shortcut: QuitProtectionShortcut) -> String {
        switch shortcut {
        case .quit: return quitProtectionHoldQuitHUDFormat
        case .close: return quitProtectionHoldCloseHUDFormat
        case .escape: return quitProtectionHoldEscapeHUDFormat
        }
    }

    func quitProtectionDoubleHUDFormat(for shortcut: QuitProtectionShortcut) -> String {
        switch shortcut {
        case .quit: return quitProtectionDoubleQuitHUDFormat
        case .close: return quitProtectionDoubleCloseHUDFormat
        case .escape: return quitProtectionDoubleEscapeHUDFormat
        }
    }

    func quitProtectionExtraHUDFormat(for shortcut: QuitProtectionShortcut) -> String {
        switch shortcut {
        case .quit: return quitProtectionExtraQuitHUDFormat
        case .close: return quitProtectionExtraCloseHUDFormat
        case .escape: return quitProtectionExtraEscapeHUDFormat
        }
    }
}
