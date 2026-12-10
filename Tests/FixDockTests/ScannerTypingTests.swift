// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// The scanner receiver's typing (issue #133): a record is cut into parts at
// the keys that can move the focus, each part is posted on its own turn, and
// every check runs again before each part. A record stops at the first part
// whose checks fail, with nothing after it typed.

import CoreGraphics
import Foundation
import XCTest
@testable import FixDock

private final class RecordingSink: ScannerKeySink {
    var events: [CGEvent] = []
    func post(_ event: CGEvent) { events.append(event) }

    /// The key downs as text, Tab as `<tab>` and Return as `<return>`.
    var typed: [String] {
        events.filter { $0.type == .keyDown }.map { event in
            switch UInt16(event.getIntegerValueField(.keyboardEventKeycode)) {
            case ScannerTyping.tabKey: return "<tab>"
            case ScannerTyping.returnKey: return "<return>"
            default:
                var length = 0
                var units = [UniChar](repeating: 0, count: 32)
                event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
                return String(utf16CodeUnits: units, count: length)
            }
        }
    }
}

private let scanned = [ScannerLinkField(kind: "part", value: "TEST-0001"),
                       ScannerLinkField(kind: "serial", value: "ABCD1234EF17")]
private let ready = ScannerTypingConditions(receiving: true, paused: false, sessionOnScreen: true, screenLocked: false,
                                            secureInput: false, accessibility: true, frontAppAllowed: true,
                                            focusInPlace: true, modifiersHeld: false)

private func focus(start: Bool = false, text: Bool = false, near: Bool = false, window: Bool = true,
                   toolbar: Bool = false) -> ScannerFocusReading {
    ScannerFocusReading(isStart: start, isText: text, nearStart: near, sameWindow: window, inToolbar: toolbar)
}

final class ScannerTypingTests: XCTestCase {
    /// Runs `scanned` with `conditions` per part; `after` runs its work at once
    /// and notes the delay and how many events were posted by then.
    private func type(_ conditions: @escaping (Int, Bool) -> ScannerTypingConditions)
        -> (outcome: ScannerTypingOutcome?, sink: RecordingSink, waits: [(TimeInterval, Int)]) {
        let sink = RecordingSink()
        var waits: [(TimeInterval, Int)] = []
        var outcome: ScannerTypingOutcome?
        ScannerReceiverTyping.typeWhenReady(scanned, between: .tab, end: .enter, conditions: conditions, sink: sink,
                                            after: { delay, work in waits.append((delay, sink.events.count)); work() },
                                            done: { outcome = $0 })
        return (outcome, sink, waits)
    }

    func testPartsKeepEachValueWholeAndEachKeyApart() {
        let tab = OutputEvent.key(KeyStroke(keyCode: ScannerTyping.tabKey, rawFlags: 0))
        let enter = OutputEvent.key(KeyStroke(keyCode: ScannerTyping.returnKey, rawFlags: 0))
        XCTAssertEqual(ScannerTyping.parts(scanned, between: .tab, end: .enter),
                       [[.text("TEST-0001")], [tab], [.text("ABCD1234EF17")], [enter]])
        XCTAssertEqual(ScannerTyping.parts(scanned, between: .none, end: .none),
                       [[.text("TEST-0001")], [.text("ABCD1234EF17")]])
        // A value longer than one Unicode-string event stays one part.
        let long = String(repeating: "A", count: 30)
        XCTAssertEqual(ScannerTyping.parts([ScannerLinkField(kind: "serial", value: long)], between: .tab, end: .enter),
                       [OutputEvent.typing(long), [enter]])
    }

    func testFocusMayStayOrMoveToTheNextFieldOfTheSamePageOnly() {
        for afterValue in [false, true] {
            // An element the record typed into: a text field or a spreadsheet's grid.
            XCTAssertTrue(focus(start: true, near: true).allowsTyping(afterValue: afterValue))
            // The next field of the same form.
            XCTAssertTrue(focus(text: true, near: true).allowsTyping(afterValue: afterValue))
            // The address bar: a text field sharing only the window, in its toolbar.
            XCTAssertFalse(focus(text: true, toolbar: true).allowsTyping(afterValue: afterValue))
            // A button on the same page.
            XCTAssertFalse(focus(near: true).allowsTyping(afterValue: afterValue))
            // A field in another window.
            XCTAssertFalse(focus(text: true, window: false).allowsTyping(afterValue: afterValue))
        }
    }

    func testAValueMayOpenAnEditorElsewhereInTheSameWindow() {
        // Excel: the cell's editor after the value went into the grid.
        XCTAssertTrue(focus(text: true).allowsTyping(afterValue: true))
        // The same move right after a Tab or Return is refused.
        XCTAssertFalse(focus(text: true).allowsTyping(afterValue: false))
        // Not into the toolbar, even right after a value (a Tab handled late).
        XCTAssertFalse(focus(text: true, toolbar: true).allowsTyping(afterValue: true))
    }

    func testARecordNeverStartsInTheToolbar() {
        // The address bar, which has a caret.
        XCTAssertFalse(focus(start: true, text: true, near: true, toolbar: true).allowsTyping(afterValue: false))
        // A toolbar button.
        XCTAssertFalse(focus(start: true, near: true, toolbar: true).allowsTyping(afterValue: false))
    }

    func testEachPartIsPostedOnItsOwnTurnInOrder() {
        var afterValues: [Bool] = []
        let run = type { _, afterValue in
            afterValues.append(afterValue)
            return ready
        }
        XCTAssertEqual(run.outcome, .typed)
        XCTAssertEqual(run.sink.typed, ["TEST-0001", "<tab>", "ABCD1234EF17", "<return>"])
        XCTAssertEqual(afterValues, [false, true, false, true])
        // Down and up per part; the pause comes after every part, never inside one.
        XCTAssertEqual(run.waits.map(\.0), Array(repeating: ScannerTyping.partPause, count: 4))
        XCTAssertEqual(run.waits.map(\.1), [2, 4, 6, 8])
    }

    func testFocusLeavingAfterTheTabStopsTheRecordThere() {
        var askedParts: [Int] = []
        let run = type { part, _ in
            askedParts.append(part)
            var conditions = ready
            conditions.focusInPlace = part < 2
            return conditions
        }
        XCTAssertEqual(run.outcome, .stopped(.focusBlocked, beforePart: 2))
        XCTAssertEqual(run.sink.typed, ["TEST-0001", "<tab>"])
        XCTAssertEqual(askedParts, [0, 1, 2])
    }

    func testSecureInputBeforeTheReturnStopsTheRecord() {
        let run = type { part, _ in
            var conditions = ready
            conditions.secureInput = part == 3
            return conditions
        }
        XCTAssertEqual(run.outcome, .stopped(.secureInput, beforePart: 3))
        XCTAssertEqual(run.sink.typed, ["TEST-0001", "<tab>", "ABCD1234EF17"])
    }

    func testABlockBeforeTheFirstPartHoldsTheRecordWithNothingTyped() {
        for (block, change) in [(ScannerTypingConditions.Block.locked, { (c: inout ScannerTypingConditions) in c.screenLocked = true }),
                                (.focusBlocked, { $0.focusInPlace = false }),
                                (.focusBlocked, { $0.frontAppAllowed = false }),
                                (.secureInput, { $0.secureInput = true })] {
            var conditions = ready
            change(&conditions)
            let run = type { _, _ in conditions }
            XCTAssertEqual(run.outcome, .held(block))
            XCTAssertTrue(run.sink.events.isEmpty)
        }
    }

    func testAHeldModifierIsWaitedOutBeforeAPart() {
        var checks = 0
        let run = type { part, _ in
            var conditions = ready
            if part == 2 {
                checks += 1
                conditions.modifiersHeld = checks <= 3
            }
            return conditions
        }
        XCTAssertEqual(run.outcome, .typed)
        XCTAssertEqual(run.waits.filter { $0.0 == ScannerTyping.modifierPoll }.map(\.1), [4, 4, 4])
        XCTAssertEqual(run.sink.typed, ["TEST-0001", "<tab>", "ABCD1234EF17", "<return>"])
    }

    func testAModifierHeldPastTheWaitHoldsTheRecord() {
        let run = type { _, _ in
            var conditions = ready
            conditions.modifiersHeld = true
            return conditions
        }
        XCTAssertEqual(run.outcome, .held(.modifierHeld))
        XCTAssertEqual(run.waits.count, ScannerTyping.modifierPolls)
        XCTAssertTrue(run.sink.events.isEmpty)
    }
}
