// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import CoreGraphics
import XCTest
@testable import FixDock

/// What reaches the app in front for each press of ⌘Q, ⌘W and Esc. Keys go
/// through `QuitProtectionGate` with their times passed in, and the verdicts
/// are carried out the way the service does.
final class QuitProtectionTests: XCTestCase {
    private static let esc = QuitProtectionShortcut.escapeKeyCode
    private static let q: Int64 = 12, w: Int64 = 13, a: Int64 = 0
    private static let browser: pid_t = 100

    /// The app in front: `received` is every key it got, as "down 53" or
    /// "up 53 ⇧" with the modifiers it came with.
    private struct Keyboard {
        var gate = QuitProtectionGate()
        var configuration: QuitProtectionConfiguration?
        var received: [String] = []

        mutating func down(_ code: Int64, _ flags: CGEventFlags = [], at milliseconds: UInt64 = 0, isRepeat: Bool = false) {
            let configuration = configuration
            let verdict = gate.keyDown(Self.key(code, flags, milliseconds, isRepeat), targetProcessIdentifier: browser,
                                       commandShortcut: { Self.shortcut(code) }, configuration: { _ in configuration })
            carryOut(verdict, "down", code, flags)
        }

        mutating func up(_ code: Int64, _ flags: CGEventFlags = []) {
            carryOut(gate.keyUp(Self.key(code, flags, 0, false), commandShortcut: { Self.shortcut(code) }), "up", code, flags)
        }

        mutating func press(_ code: Int64, _ flags: CGEventFlags = [], at milliseconds: UInt64 = 0) {
            down(code, flags, at: milliseconds)
            up(code, flags)
        }

        mutating func holdRunsOut() {
            guard let held = gate.holdCompleted() else { return }
            carryOut(.confirm(held.shortcut, targetProcessIdentifier: held.targetProcessIdentifier, removing: nil), "",
                     held.shortcut == .escape ? esc : held.shortcut == .quit ? q : w,
                     held.shortcut == .escape ? [] : .maskCommand)
        }

        private static func shortcut(_ code: Int64) -> QuitProtectionShortcut? {
            XCTAssertNotEqual(code, esc, "Esc is told by its key code, without a layout lookup")
            return QuitProtectionSupport.commandShortcut(keyCharacter: nil, keyCode: code, commandLabel: nil)
        }

        private static func key(_ code: Int64, _ flags: CGEventFlags, _ milliseconds: UInt64, _ isRepeat: Bool) -> QuitProtectionGate.Key {
            QuitProtectionGate.Key(keyCode: code, flags: flags, isRepeat: isRepeat, timestamp: milliseconds * 1_000_000)
        }

        private mutating func carryOut(_ verdict: QuitProtectionGate.Verdict, _ kind: String, _ code: Int64, _ flags: CGEventFlags) {
            func line(_ kind: String, _ flags: CGEventFlags) -> String {
                let held = [(CGEventFlags.maskControl, "⌃"), (.maskAlternate, "⌥"), (.maskShift, "⇧"), (.maskCommand, "⌘")]
                    .filter { flags.contains($0.0) }.map(\.1).joined()
                return "\(kind) \(code)" + (held.isEmpty ? "" : " \(held)")
            }
            switch verdict {
            case .pass: received.append(line(kind, flags))
            case .passRemoving(let modifier): received.append(line(kind, flags.subtracting(modifier.flag)))
            case .swallow: break
            case .ask: XCTAssertNotNil(gate.pending)
            case .confirm(_, let target, let modifier):
                XCTAssertEqual(target, browser)
                let flags = modifier.map { flags.subtracting($0.flag) } ?? flags
                received += [line("down", flags), line("up", flags)]
            }
        }
    }

    private static func configuration(_ mode: QuitProtectionMode) -> QuitProtectionConfiguration {
        QuitProtectionConfiguration(enabled: true, mode: mode, holdDurationMilliseconds: 800,
                                    doublePressIntervalMilliseconds: 600, extraModifier: .shift,
                                    scope: .selectedOnly, exceptions: ["com.apple.Safari"], showFeedback: true)
    }

    private func keyboard(_ mode: QuitProtectionMode?) -> Keyboard { Keyboard(configuration: mode.map(Self.configuration)) }

    private let oneEsc = ["down 53", "up 53"]

    // MARK: Esc, double press

    func testSecondEscWithinTheIntervalArrivesOnce() {
        var keys = keyboard(.doublePress)
        keys.press(Self.esc, at: 0)
        XCTAssertEqual(keys.received, [], "one press goes nowhere")
        keys.press(Self.esc, at: 600)
        XCTAssertEqual(keys.received, oneEsc)
        keys.press(Self.esc, at: 700)
        XCTAssertEqual(keys.received, oneEsc, "a third press is a first one again")
    }

    func testSecondEscAfterTheIntervalDoesNotArrive() {
        var keys = keyboard(.doublePress)
        keys.press(Self.esc, at: 0)
        keys.press(Self.esc, at: 601)
        XCTAssertEqual(keys.received, [])
        keys.press(Self.esc, at: 900)
        XCTAssertEqual(keys.received, oneEsc, "the late press counts as a first one")
    }

    func testHeldEscNeverConfirmsItselfAndArrivesOnce() {
        var keys = keyboard(.doublePress)
        keys.down(Self.esc, at: 0)
        for time in stride(from: UInt64(250), to: 550, by: 30) { keys.down(Self.esc, at: time, isRepeat: true) }
        keys.gate.cancelPending()
        keys.down(Self.esc, at: 900, isRepeat: true)
        keys.up(Self.esc)
        XCTAssertEqual(keys.received, [], "neither its repeats nor its release, also once the wait is over")

        keys.press(Self.esc, at: 2_000)
        keys.down(Self.esc, at: 2_200)
        keys.down(Self.esc, at: 2_500, isRepeat: true)
        keys.up(Self.esc)
        XCTAssertEqual(keys.received, oneEsc, "holding the second press adds none")
    }

    func testTypingOrAnotherAppInBetweenStartsOver() {
        var keys = keyboard(.doublePress)
        keys.press(Self.esc, at: 0)
        keys.press(Self.a, at: 100)
        keys.press(Self.esc, at: 200)
        XCTAssertEqual(keys.received, ["down 0", "up 0"])

        keys = keyboard(.doublePress)
        keys.press(Self.esc, at: 0)
        keys.gate.appActivated(Self.browser)
        XCTAssertNotNil(keys.gate.pending, "the same app again changes nothing")
        keys.gate.appActivated(Self.browser + 1)
        keys.press(Self.esc, at: 200)
        XCTAssertEqual(keys.received, [])
    }

    /// The tap missed events, or ⌘Tab took over, with Esc still down.
    func testHeldEscStaysHeldWhenPressesAreDropped() {
        var keys = keyboard(.doublePress)
        keys.down(Self.esc)
        keys.gate.yield()
        keys.down(Self.esc, at: 300, isRepeat: true)
        keys.up(Self.esc)
        XCTAssertEqual(keys.received, [])
    }

    // MARK: Esc, hold and extra modifier

    func testEscHeldLongEnoughArrivesOnce() {
        var keys = keyboard(.hold)
        keys.down(Self.esc)
        keys.down(Self.esc, at: 400, isRepeat: true)
        keys.holdRunsOut()
        keys.down(Self.esc, at: 900, isRepeat: true)
        keys.up(Self.esc)
        XCTAssertEqual(keys.received, oneEsc)
    }

    func testEscLetGoEarlyDoesNotArrive() {
        var keys = keyboard(.hold)
        keys.press(Self.esc, at: 0)
        keys.press(Self.esc, at: 100)
        keys.holdRunsOut()
        XCTAssertEqual(keys.received, [])
    }

    func testChosenModifierSendsABareEscOnce() {
        var keys = keyboard(.extraModifier)
        keys.press(Self.esc, at: 0)
        keys.press(Self.esc, at: 100)
        XCTAssertEqual(keys.received, [], "Esc alone never arrives, however often")
        keys.down(Self.esc, .maskShift, at: 200)
        keys.down(Self.esc, .maskShift, at: 500, isRepeat: true)
        keys.up(Self.esc, .maskShift)
        XCTAssertEqual(keys.received, oneEsc)
        keys.press(Self.esc, .maskAlternate, at: 600)
        XCTAssertEqual(keys.received, oneEsc + ["down 53 ⌥", "up 53 ⌥"], "another modifier is not the confirmation")
    }

    // MARK: Esc that is nobody's slip

    func testCombinationsWithEscPass() {
        let combinations: [CGEventFlags] = [[.maskCommand, .maskAlternate], .maskCommand, .maskControl, .maskAlternate,
                                            [.maskCommand, .maskShift], [.maskAlternate, .maskShift]]
        for mode in QuitProtectionMode.allCases {
            for flags in combinations {
                var keys = keyboard(mode)
                keys.press(Self.esc, flags)
                XCTAssertEqual(keys.received.count, 2, "\(mode) \(flags)")
                XCTAssertNil(keys.gate.pending)
            }
        }
    }

    func testUnprotectedEscPassesWithItsRepeats() {
        var keys = keyboard(nil)
        keys.down(Self.esc)
        keys.down(Self.esc, isRepeat: true)
        keys.up(Self.esc)
        XCTAssertEqual(keys.received, ["down 53", "down 53", "up 53"])
    }

    func testOnlyPickedAppsAreProtectedAndOnlyWhileOn() {
        var configuration = Self.configuration(.doublePress)
        XCTAssertTrue(configuration.protects(bundleIdentifier: "com.apple.Safari"))
        XCTAssertFalse(configuration.protects(bundleIdentifier: "com.apple.TextEdit"))
        XCTAssertFalse(configuration.protects(bundleIdentifier: nil))
        configuration.enabled = false
        XCTAssertFalse(configuration.protects(bundleIdentifier: "com.apple.Safari"))
    }

    // MARK: Command-Q and Command-W

    func testCommandShortcutsConfirmOnceInEveryMode() {
        for (code, name) in [(Self.q, "12"), (Self.w, "13")] {
            let once = ["down \(name) ⌘", "up \(name) ⌘"]

            var keys = keyboard(.doublePress)
            keys.press(code, .maskCommand, at: 0)
            XCTAssertEqual(keys.received, [])
            keys.down(code, .maskCommand, at: 500)
            keys.down(code, .maskCommand, at: 900, isRepeat: true)
            keys.up(code)
            XCTAssertEqual(keys.received, once)

            keys = keyboard(.hold)
            keys.press(code, .maskCommand)
            keys.holdRunsOut()
            XCTAssertEqual(keys.received, [], "let go early")
            keys.down(code, .maskCommand)
            keys.down(code, .maskCommand, isRepeat: true)
            keys.holdRunsOut()
            keys.up(code, .maskCommand)
            XCTAssertEqual(keys.received, once)

            keys = keyboard(.extraModifier)
            keys.press(code, .maskCommand)
            XCTAssertEqual(keys.received, [])
            keys.press(code, [.maskCommand, .maskShift])
            XCTAssertEqual(keys.received, once)
        }
    }

    func testEscCancelsAWaitingCommandShortcut() {
        for mode in QuitProtectionMode.allCases {
            var keys = keyboard(mode)
            keys.down(Self.q, .maskCommand)
            keys.down(Self.esc, .maskCommand)
            XCTAssertNil(keys.gate.pending)
            keys.holdRunsOut()
            XCTAssertEqual(keys.received, [], "\(mode): the shortcut is off and this Esc is used up")
        }
    }

    func testLettingGoOfCommandOrAnotherShortcutCancels() {
        var keys = keyboard(.doublePress)
        keys.press(Self.q, .maskCommand, at: 0)
        keys.gate.flagsChanged([])
        keys.press(Self.q, .maskCommand, at: 100)
        XCTAssertEqual(keys.received, [])
        keys.press(Self.w, .maskCommand, at: 200)
        keys.press(Self.q, .maskCommand, at: 300)
        XCTAssertEqual(keys.received, [])

        keys = keyboard(.doublePress)
        keys.press(Self.esc, at: 0)
        keys.gate.flagsChanged([])
        XCTAssertNotNil(keys.gate.pending, "Esc needs no Command, so its release means nothing")
    }

    func testOrdinaryTypingPassesWithoutALookup() {
        var gate = QuitProtectionGate()
        let key = QuitProtectionGate.Key(keyCode: Self.q, flags: [], isRepeat: false, timestamp: 0)
        let verdict = gate.keyDown(key, targetProcessIdentifier: nil,
                                   commandShortcut: { XCTFail("no layout lookup"); return nil },
                                   configuration: { _ in XCTFail("no preferences read"); return nil })
        XCTAssertEqual(verdict, .pass)
    }

    func testCommandKeyFollowsTheLayout() {
        func shortcut(_ character: String?, _ code: Int64, _ label: String?) -> QuitProtectionShortcut? {
            QuitProtectionSupport.commandShortcut(keyCharacter: character, keyCode: code, commandLabel: label)
        }
        XCTAssertEqual(shortcut("й", 12, "Q"), .quit, "the Command table wins over the bare character")
        XCTAssertEqual(shortcut("a", 12, "A"), nil, "AZERTY")
        XCTAssertEqual(shortcut("W", 6, nil), .close)
        XCTAssertEqual(shortcut(nil, 13, nil), .close)
    }

    // MARK: Settings

    private func withDefaults(_ body: (UserDefaults, String) throws -> Void) rethrows {
        let suite = "QuitProtectionTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        Defaults.register()
        try body(defaults, suite)
    }

    func testEscStartsOffWithTheBrowsers() {
        withDefaults { defaults, _ in
            let start = QuitProtectionConfiguration(for: .escape, defaults: defaults)
            XCTAssertEqual(start, QuitProtectionConfiguration(
                enabled: false, mode: .doublePress, holdDurationMilliseconds: 800, doublePressIntervalMilliseconds: 600,
                extraModifier: .shift, scope: .selectedOnly,
                exceptions: ["com.apple.Safari", "com.brave.Browser", "com.google.Chrome", "com.microsoft.edgemac",
                             "com.naver.Whale", "company.thebrowser.Browser", "org.mozilla.firefox"],
                showFeedback: true))
            for shortcut in [QuitProtectionShortcut.quit, .close] {
                let command = QuitProtectionConfiguration(for: shortcut, defaults: defaults)
                XCTAssertEqual(command.mode, .hold)
                XCTAssertEqual(command.scope, .all)
                XCTAssertEqual(command.exceptions, [])
            }
        }
    }

    func testAnEmptiedListStaysEmptyAndTravelsInABackup() throws {
        try withDefaults { defaults, suite in
            defaults.set(true, forKey: DefaultsKey.quitProtectionEscapeEnabled)
            defaults.set(QuitProtectionMode.hold.rawValue, forKey: DefaultsKey.quitProtectionEscapeMode)
            defaults.set([String](), forKey: DefaultsKey.quitProtectionEscapeExceptions)
            Defaults.register()
            let saved = QuitProtectionConfiguration(for: .escape, defaults: defaults)
            XCTAssertEqual(saved.exceptions, [])

            let domain = try XCTUnwrap(defaults.persistentDomain(forName: suite))
            let file = try SettingsBackup.exportData(.full, domain: domain, layoutFixWords: [], appVersion: "0.0.0",
                                                     exportedAt: Date(timeIntervalSince1970: 0))
            let contents = try SettingsBackup.parse(file).get()
            withDefaults { other, _ in
                contents.plain.forEach { other.set($0.value, forKey: $0.key) }
                XCTAssertEqual(QuitProtectionConfiguration(for: .escape, defaults: other), saved)
            }
        }
    }
}
