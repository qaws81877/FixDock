// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

// The pure half of the scanner receiver's typing: what a record becomes as
// output (the typing tap's own `OutputEvent`), and the checks that must all
// pass right before anything is typed. `Services/ScannerReceiverTyping.swift`
// reads the live state and posts the events.

enum ScannerTyping {
    /// `kVK_Tab` and `kVK_Return`: the same physical keys on every layout.
    static let tabKey: UInt16 = 0x30
    static let returnKey: UInt16 = 0x24
    /// A held modifier is waited out for about a second, checked every 15 ms.
    static let modifierPoll: TimeInterval = 0.015
    static let modifierPolls = 66
    /// Shift, Control, Option and Command among `CGEventFlags`.
    static let modifierMask: UInt64 = 1 << 17 | 1 << 18 | 1 << 19 | 1 << 20

    /// Every value as Unicode text, `between` after each value but the last
    /// and `end` after the last. No key carries a modifier.
    static func output(_ fields: [ScannerLinkField], between: ScannerLinkOutputKey,
                       end: ScannerLinkOutputKey) -> [OutputEvent] {
        var events: [OutputEvent] = []
        for (index, field) in fields.enumerated() {
            events += OutputEvent.typing(field.value)
            if let key = stroke(index == fields.count - 1 ? end : between) { events.append(.key(key)) }
        }
        return events
    }

    private static func stroke(_ key: ScannerLinkOutputKey) -> KeyStroke? {
        switch key {
        case .tab: return KeyStroke(keyCode: tabKey, rawFlags: 0)
        case .enter: return KeyStroke(keyCode: returnKey, rawFlags: 0)
        case .none: return nil
        }
    }
}

/// What is true right before a record is typed. `block(for:)` checks it in
/// the order of the receiver's design: on and not paused, the session on
/// screen and unlocked, no secure input, Accessibility granted, the front app
/// allowed, the values valid, no modifier held.
struct ScannerTypingConditions: Equatable {
    var receiving: Bool
    var paused: Bool
    var sessionOnScreen: Bool
    var screenLocked: Bool
    var secureInput: Bool
    var accessibility: Bool
    var frontAppAllowed: Bool
    var modifiersHeld: Bool

    enum Block: Equatable {
        case off, paused, locked, secureInput, noPermission, focusBlocked, invalid, modifierHeld
    }

    /// Nil when `fields` may be typed now; otherwise the first check that fails.
    func block(for fields: [ScannerLinkField]) -> Block? {
        if !receiving { return .off }
        if paused { return .paused }
        if !sessionOnScreen || screenLocked { return .locked }
        if secureInput { return .secureInput }
        if !accessibility { return .noPermission }
        if !frontAppAllowed { return .focusBlocked }
        if !ScannerLink.isValidRecord(fields) { return .invalid }
        if modifiersHeld { return .modifierHeld }
        return nil
    }
}
