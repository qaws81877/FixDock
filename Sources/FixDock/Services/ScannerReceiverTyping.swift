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
    /// list come from its settings.
    static func conditions(receiving: Bool, paused: Bool, frontAppAllowed: Bool) -> ScannerTypingConditions {
        ScannerTypingConditions(
            receiving: receiving, paused: paused,
            sessionOnScreen: SessionActivity.shared.isActive,
            screenLocked: SessionActivitySupport.isScreenLocked(CGSessionCopyCurrentDictionary() as? [String: Any]),
            secureInput: IsSecureEventInputEnabled(),
            accessibility: AXIsProcessTrusted(),
            frontAppAllowed: frontAppAllowed,
            modifiersHeld: CGEventSource.flagsState(.combinedSessionState).rawValue & ScannerTyping.modifierMask != 0)
    }

    /// Types `fields` once every condition holds. A held modifier is waited
    /// out, re-reading every condition on each check; anything else answers
    /// at once. `done(nil)` after posting, `done(block)` with nothing posted.
    static func typeWhenReady(_ fields: [ScannerLinkField], between: ScannerLinkOutputKey, end: ScannerLinkOutputKey,
                              conditions: @escaping () -> ScannerTypingConditions, sink: ScannerKeySink,
                              after: @escaping (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
                                  DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
                              },
                              polls: Int = ScannerTyping.modifierPolls,
                              done: @escaping (ScannerTypingConditions.Block?) -> Void) {
        let block = conditions().block(for: fields)
        if block == .modifierHeld, polls > 0 {
            after(ScannerTyping.modifierPoll) {
                typeWhenReady(fields, between: between, end: end, conditions: conditions, sink: sink,
                              after: after, polls: polls - 1, done: done)
            }
            return
        }
        if let block { return done(block) }
        for event in events(for: ScannerTyping.output(fields, between: between, end: end)) {
            sink.post(event)
        }
        done(nil)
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
                // The receiver never holds a key; `ScannerTyping.output` makes neither.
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
