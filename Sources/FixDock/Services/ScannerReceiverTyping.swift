// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Where the receiver's key events go: the HID stream in the app, a counter
/// in a harness.
protocol ScannerKeySink {
    func post(_ event: CGEvent)
}

/// Posts into the HID stream, so the typing tap sees the receiver's marker
/// and leaves the events alone.
struct HIDEventSink: ScannerKeySink {
    func post(_ event: CGEvent) {
        event.post(tap: .cghidEventTap)
    }
}

/// Types a scanned record into the focused field as Unicode-string key
/// events, the way text snippets type, so the input source does not matter.
enum ScannerReceiverTyping {
    /// The live half of the conditions. The receiver's switch, pause and app
    /// list come from its settings, the focus from a `ScannerFocusTracker`.
    static func conditions(receiving: Bool, paused: Bool, frontAppAllowed: Bool,
                           focusInPlace: Bool) -> ScannerTypingConditions {
        ScannerTypingConditions(
            receiving: receiving, paused: paused,
            sessionOnScreen: SessionActivity.shared.isActive,
            screenLocked: SessionActivitySupport.isScreenLocked(CGSessionCopyCurrentDictionary() as? [String: Any]),
            secureInput: IsSecureEventInputEnabled(),
            accessibility: AXIsProcessTrusted(),
            frontAppAllowed: frontAppAllowed,
            focusInPlace: focusInPlace,
            modifiersHeld: CGEventSource.flagsState(.combinedSessionState).rawValue & ScannerTyping.modifierMask != 0)
    }

    /// Types `fields` one part at a time (`ScannerTyping.parts`), each once
    /// every condition for that part (`conditions(part, afterValue)`, the
    /// second true when the part before it was a value) holds, with
    /// `ScannerTyping.partPause` after each. A held modifier is waited out,
    /// re-reading every condition on each check; anything else answers at
    /// once: `held` before the first part, `stopped` before a later one, and
    /// nothing more of the record is typed.
    static func typeWhenReady(_ fields: [ScannerLinkField], between: ScannerLinkOutputKey, end: ScannerLinkOutputKey,
                              quoteDigits: Bool = false,
                              conditions: @escaping (_ part: Int, _ afterValue: Bool) -> ScannerTypingConditions,
                              sink: ScannerKeySink,
                              after: @escaping (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
                                  DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
                              },
                              done: @escaping (ScannerTypingOutcome) -> Void) {
        typePart(0, of: ScannerTyping.parts(fields, between: between, end: end, quoteDigits: quoteDigits), fields: fields,
                 conditions: conditions, sink: sink, after: after, polls: ScannerTyping.modifierPolls, done: done)
    }

    private static func typePart(_ part: Int, of parts: [[OutputEvent]], fields: [ScannerLinkField],
                                 conditions: @escaping (Int, Bool) -> ScannerTypingConditions, sink: ScannerKeySink,
                                 after: @escaping (TimeInterval, @escaping () -> Void) -> Void,
                                 polls: Int, done: @escaping (ScannerTypingOutcome) -> Void) {
        guard part < parts.count else { return done(.typed) }
        let afterValue = part > 0 && parts[part - 1].contains { if case .text = $0 { return true } else { return false } }
        let block = conditions(part, afterValue).block(for: fields)
        if block == .modifierHeld, polls > 0 {
            after(ScannerTyping.modifierPoll) {
                typePart(part, of: parts, fields: fields, conditions: conditions, sink: sink,
                         after: after, polls: polls - 1, done: done)
            }
            return
        }
        if let block { return done(part == 0 ? .held(block) : .stopped(block, beforePart: part)) }
        for event in events(for: parts[part]) {
            sink.post(event)
        }
        after(ScannerTyping.partPause) {
            typePart(part + 1, of: parts, fields: fields, conditions: conditions, sink: sink,
                     after: after, polls: ScannerTyping.modifierPolls, done: done)
        }
    }

    /// A key down and up for each output event, from a source carrying the
    /// receiver's marker, with every modifier flag cleared.
    static func events(for output: [OutputEvent]) -> [CGEvent] {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.userData = OwnKeyEvent.scannerReceiverMarker
        var events: [CGEvent] = []
        for item in output {
            switch item {
            case .text(let text):
                let units = Array(text.utf16)
                for down in [true, false] {
                    guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                    event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    events.append(withoutModifiers(event))
                }
            case .key(let stroke):
                for down in [true, false] {
                    guard let event = CGEvent(keyboardEventSource: source, virtualKey: stroke.keyCode, keyDown: down) else { continue }
                    events.append(withoutModifiers(event))
                }
            case .keyDown, .keyUp:
                // The receiver never holds a key; `ScannerTyping.parts` makes neither.
                continue
            }
        }
        return events
    }

    /// A source in the HID state carries the modifiers held right now.
    static func withoutModifiers(_ event: CGEvent) -> CGEvent {
        event.flags = []
        return event
    }
}

/// The focus of the front app before each part of one record, compared with
/// the elements the record typed into so far. Asks a role only of the
/// window's child holding the focus (`ScannerFocusReading`).
final class ScannerFocusTracker {
    /// The record's start first, then each element an allowed move reached.
    private var typedInto: [AXUIElement] = []
    /// The latest reading, for the diagnostics log; nil with no focused element.
    private(set) var last: ScannerFocusReading?

    /// Whether part `part` may go where the focus is now. Part 0 starts the
    /// record afresh; an allowed element joins those the record typed into.
    func allows(part: Int, afterValue: Bool, processID: pid_t) -> Bool {
        if part == 0 { typedInto = [] }
        guard let result = read(processID: processID) else {
            last = nil
            return false
        }
        let (focused, reading) = result
        last = reading
        guard reading.allowsTyping(afterValue: afterValue) else { return false }
        if !typedInto.contains(where: { CFEqual($0, focused) }) { typedInto.append(focused) }
        return true
    }

    private func read(processID: pid_t) -> (AXUIElement, ScannerFocusReading)? {
        let app = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(app, Self.timeout)
        guard let focused = Self.element(app, kAXFocusedUIElementAttribute), !CFEqual(focused, app) else { return nil }
        AXUIElementSetMessagingTimeout(focused, Self.timeout)
        let isText = Self.value(focused, kAXSelectedTextRangeAttribute) != nil
        // Parents strictly below the window (or the app, for an element without one).
        func ancestors(_ element: AXUIElement) -> [AXUIElement] {
            let top = Self.element(element, kAXWindowAttribute) ?? app
            var chain: [AXUIElement] = [], current = element
            while chain.count < Self.maxDepth, let parent = Self.element(current, kAXParentAttribute),
                  !CFEqual(parent, top), !CFEqual(parent, app) {
                AXUIElementSetMessagingTimeout(parent, Self.timeout)
                chain.append(parent)
                current = parent
            }
            return chain
        }
        let mine = ancestors(focused)
        // The window's child holding the focus: a toolbar, or a native view even in a browser.
        let inToolbar = mine.last.flatMap { Self.value($0, kAXRoleAttribute) as? String } == kAXToolbarRole
        guard let start = typedInto.first, !typedInto.contains(where: { CFEqual($0, focused) }) else {
            return (focused, ScannerFocusReading(isStart: true, isText: isText, nearStart: true, sameWindow: true,
                                                 inToolbar: inToolbar))
        }
        let near = typedInto.contains { typed in
            let theirs = ancestors(typed)
            return mine.contains { parent in theirs.contains { CFEqual($0, parent) } }
        }
        func window(_ element: AXUIElement) -> AXUIElement? {
            if let window = Self.element(element, kAXWindowAttribute) ?? Self.element(element, kAXTopLevelUIElementAttribute) {
                return window
            }
            var current = element
            for _ in 0..<Self.maxDepth {
                guard let parent = Self.element(current, kAXParentAttribute) else {
                    // No parent at all, as Excel's cell editor: it is in the window that has the app's focus.
                    return CFEqual(current, element) ? Self.element(app, kAXFocusedWindowAttribute) : current
                }
                if CFEqual(parent, app) { return current }
                AXUIElementSetMessagingTimeout(parent, Self.timeout)
                current = parent
            }
            return nil
        }
        let sameWindow = window(focused).flatMap { mineWindow in window(start).map { CFEqual(mineWindow, $0) } } ?? false
        return (focused, ScannerFocusReading(isStart: false, isText: isText, nearStart: near, sameWindow: sameWindow,
                                             inToolbar: inToolbar))
    }

    private static let timeout: Float = 0.25
    private static let maxDepth = 64

    private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let raw = value(element, attribute), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }
}
