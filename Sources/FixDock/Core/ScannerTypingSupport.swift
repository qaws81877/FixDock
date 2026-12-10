// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

// The pure half of the scanner receiver's typing: what a record becomes as
// output (the typing tap's own `OutputEvent`), cut into the parts typed one
// at a time, and the checks that must all pass right before each part.
// `Services/ScannerReceiverTyping.swift` reads the live state and posts the
// events.

enum ScannerTyping {
    /// `kVK_Tab` and `kVK_Return`: the same physical keys on every layout.
    static let tabKey: UInt16 = 0x30
    static let returnKey: UInt16 = 0x24
    /// A held modifier is waited out for about a second, checked every 15 ms.
    static let modifierPoll: TimeInterval = 0.015
    static let modifierPolls = 66
    /// Shift, Control, Option and Command among `CGEventFlags`.
    static let modifierMask: UInt64 = 1 << 17 | 1 << 18 | 1 << 19 | 1 << 20
    /// The wait after each part, so the app has handled a Tab or Return (and
    /// moved its focus) before the next part's checks read where the focus is.
    /// Posted in one burst, a browser took the next value before the Tab.
    static let partPause: TimeInterval = 0.15

    /// Every value as Unicode text, `between` after each value but the last
    /// and `end` after the last, each value and each key a part of its own:
    /// the focus can move only between parts, never inside a value. No key
    /// carries a modifier. With `quoteDigits`, a value of digits alone goes
    /// in after a `'`, so a spreadsheet keeps it as text with its leading zeros.
    static func parts(_ fields: [ScannerLinkField], between: ScannerLinkOutputKey,
                      end: ScannerLinkOutputKey, quoteDigits: Bool = false) -> [[OutputEvent]] {
        var parts: [[OutputEvent]] = []
        for (index, field) in fields.enumerated() {
            let digitsOnly = field.value.utf8.allSatisfy { (0x30...0x39).contains($0) }
            parts.append(OutputEvent.typing(quoteDigits && digitsOnly ? "'" + field.value : field.value))
            if let key = stroke(index == fields.count - 1 ? end : between) { parts.append([.key(key)]) }
        }
        return parts
    }

    private static func stroke(_ key: ScannerLinkOutputKey) -> KeyStroke? {
        switch key {
        case .tab: return KeyStroke(keyCode: tabKey, rawFlags: 0)
        case .enter: return KeyStroke(keyCode: returnKey, rawFlags: 0)
        case .none: return nil
        }
    }
}

/// Where the focus is right before a part of a record, as Accessibility
/// answers it. The focused element and its parents are never asked their role
/// (a role query switches a Chromium app's renderers into full accessibility
/// mode); only the window's own child holding them is, which is native.
struct ScannerFocusReading: Equatable {
    /// An element the record already typed into: the one its first part went
    /// to, or one the focus moved to and was allowed (`allowsTyping`).
    var isStart: Bool
    /// It answers a selected text range: a field with a caret.
    var isText: Bool
    /// It has an ancestor in common with such an element below their window,
    /// such as the same web page. A browser's address bar shares only the window.
    var nearStart: Bool
    /// It is in the same window as the element the record started in.
    var sameWindow: Bool
    /// It sits in the window's toolbar: a browser's address bar or a toolbar button.
    var inToolbar: Bool

    /// A part goes to an element the record already typed into, or to a field
    /// next to one: the next field of a form. Right after a value, it may also
    /// go to a field anywhere in the same window: typing a value into a
    /// spreadsheet's grid opens the cell's editor, which shares no ancestor
    /// with the grid below the window. Right after a key, where that key sent
    /// the focus has to pass the stricter rule. Never a button, another
    /// window, or the toolbar, even as the start, so a Tab handled late still
    /// cannot send the next key to the address bar. The start need not have a
    /// caret: a spreadsheet's grid has none.
    func allowsTyping(afterValue: Bool) -> Bool {
        !inToolbar && (isStart || (isText && (nearStart || (afterValue && sameWindow))))
    }
}

/// How a record went: typed whole; held back with nothing typed, to be tried
/// again; or stopped before part `beforePart` (0-based), the parts before it
/// typed, so trying it again would type them twice.
enum ScannerTypingOutcome: Equatable {
    case typed
    case held(ScannerTypingConditions.Block)
    case stopped(ScannerTypingConditions.Block, beforePart: Int)
}

/// What is true right before a part of a record is typed. `block(for:)`
/// checks it in the order of the receiver's design: on and not paused, the
/// session on screen and unlocked, no secure input, Accessibility granted, the
/// front app allowed and the focus still in place, the values valid, no
/// modifier held.
struct ScannerTypingConditions: Equatable {
    var receiving: Bool
    var paused: Bool
    var sessionOnScreen: Bool
    var screenLocked: Bool
    var secureInput: Bool
    var accessibility: Bool
    var frontAppAllowed: Bool
    /// `ScannerFocusReading.allowsTyping` for this part; false with no focused element.
    var focusInPlace: Bool
    var modifiersHeld: Bool

    enum Block: Equatable {
        case off, paused, locked, secureInput, noPermission, focusBlocked, invalid, modifierHeld
    }

    /// MSG-5: the receiver's state, nil while it is off. The focus and a held
    /// modifier are not states; they are checked per part (G21).
    var linkState: ScannerLinkState? {
        if !receiving { return nil }
        if paused { return .paused }
        if !sessionOnScreen || screenLocked { return .locked }
        if secureInput { return .secureInput }
        if !accessibility { return .noPermission }
        if !frontAppAllowed { return .focusBlocked }
        return .ready
    }

    /// Nil when the next part of `fields` may be typed now; otherwise the
    /// first check that fails.
    func block(for fields: [ScannerLinkField]) -> Block? {
        switch linkState {
        case nil: return .off
        case .paused: return .paused
        case .locked: return .locked
        case .secureInput: return .secureInput
        case .noPermission: return .noPermission
        case .focusBlocked: return .focusBlocked
        case .ready: break
        }
        if !focusInPlace { return .focusBlocked }
        if !ScannerLink.isValidRecord(fields) { return .invalid }
        if modifiersHeld { return .modifierHeld }
        return nil
    }
}
