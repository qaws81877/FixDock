// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import CoreGraphics
import XCTest
@testable import FixDock

/// When a key tap is no longer put back: timeouts that come too often park
/// it, a refused `tapCreate` is retried at growing intervals up to a limit,
/// and each of those ends writes one line naming the tool, never a key.
/// Times are seconds of uptime passed in.
final class KeyTapGuardTests: XCTestCase {
    private func parked(at start: TimeInterval) -> KeyTapGuard {
        var tapGuard = KeyTapGuard()
        XCTAssertEqual(tapGuard.timedOut(at: start), .rearm)
        XCTAssertEqual(tapGuard.timedOut(at: start + 1), .rearm)
        XCTAssertEqual(tapGuard.timedOut(at: start + 2), .park)
        return tapGuard
    }

    // MARK: Timeouts

    func testThirdTimeoutWithinAMinuteParksTheTap() {
        var tapGuard = KeyTapGuard()
        XCTAssertEqual(tapGuard.timedOut(at: 100), .rearm)
        XCTAssertEqual(tapGuard.timedOut(at: 110), .rearm)
        XCTAssertEqual(tapGuard.timedOut(at: 125), .park)
        XCTAssertEqual(tapGuard.attempt(at: 126), .wait(299))
        XCTAssertEqual(tapGuard.idleState, .parked)
        XCTAssertEqual(tapGuard.attempt(at: 425), .now, "one retry once the pause is over")
    }

    func testOneOrTwoTimeoutsAreReArmed() {
        var tapGuard = KeyTapGuard()
        XCTAssertEqual(tapGuard.timedOut(at: 0), .rearm)
        XCTAssertEqual(tapGuard.timedOut(at: 30), .rearm)
        XCTAssertEqual(tapGuard.attempt(at: 31), .now)
        XCTAssertNil(tapGuard.hold)
    }

    func testTimeoutsSpreadWiderThanTheWindowAreReArmed() {
        var tapGuard = KeyTapGuard()
        for second in [0.0, 40, 70, 110, 140, 200, 260] {
            XCTAssertEqual(tapGuard.timedOut(at: second), .rearm, "at \(second) s")
        }
        XCTAssertNil(tapGuard.hold)
    }

    func testATimeoutSoonAfterTheRetryParksAgainAndTheThirdParkStops() {
        var tapGuard = parked(at: 0)
        tapGuard.created(at: 302)
        XCTAssertEqual(tapGuard.timedOut(at: 330), .park, "within a minute of the retry")
        XCTAssertEqual(tapGuard.attempt(at: 331), .wait(299))
        tapGuard.created(at: 631)
        XCTAssertEqual(tapGuard.timedOut(at: 640), .stop)
        XCTAssertEqual(tapGuard.attempt(at: 100_000), .never)
        XCTAssertEqual(tapGuard.idleState, .stopped)
    }

    func testATapThatOutlastsItsRetryWindowStartsCountingAfresh() {
        var tapGuard = parked(at: 0)
        tapGuard.created(at: 302)
        XCTAssertEqual(tapGuard.timedOut(at: 400), .rearm)
        XCTAssertEqual(tapGuard.timedOut(at: 401), .rearm)
        XCTAssertEqual(tapGuard.timedOut(at: 402), .park, "a park again, not a stop: the earlier one is forgiven")
        tapGuard.created(at: 703)
        XCTAssertEqual(tapGuard.timedOut(at: 710), .park)
    }

    // MARK: tapCreate refused

    func testRefusedCreatesWaitLongerEachTimeThenStop() {
        var tapGuard = KeyTapGuard()
        var now: TimeInterval = 0
        var delays: [TimeInterval] = []
        while let delay = tapGuard.refused(at: now) {
            XCTAssertEqual(tapGuard.attempt(at: now), .wait(delay))
            XCTAssertEqual(tapGuard.idleState, .failed)
            delays.append(delay)
            now += delay
            XCTAssertEqual(tapGuard.attempt(at: now), .now)
        }
        XCTAssertEqual(delays, KeyTapGuard.createDelays)
        XCTAssertTrue(zip(delays, delays.dropFirst()).allSatisfy { $0 < $1 }, "\(delays)")
        XCTAssertEqual(tapGuard.attempt(at: now + 100_000), .never)
        XCTAssertEqual(tapGuard.idleState, .stopped)
    }

    func testACreatedTapStartsTheWaitsOver() {
        var tapGuard = KeyTapGuard()
        _ = tapGuard.refused(at: 0)
        _ = tapGuard.refused(at: 3)
        tapGuard.created(at: 9)
        XCTAssertNil(tapGuard.hold)
        XCTAssertEqual(tapGuard.refused(at: 20), KeyTapGuard.createDelays[0])
    }

    // MARK: What is written

    func testParkAndStopEachWriteOneLineNamingOnlyTheTool() {
        var tapGuard = KeyTapGuard()
        var lines: [String] = []
        var rearmed: [Bool] = []
        let times: [TimeInterval] = [0, 1, 2, 302, 330, 631, 640]
        for (index, second) in times.enumerated() {
            if index == 3 || index == 5 { tapGuard.created(at: second); continue }
            rearmed.append(KeyTapHealth.tapDisabled(.textSnippets, type: .tapDisabledByTimeout, wanted: true,
                                                    guard: &tapGuard, now: second, note: { lines.append($0) }))
        }
        XCTAssertEqual(rearmed, [true, true, false, false, false])
        XCTAssertEqual(lines, [
            "text snippets: tap disabled by timeout; re-armed true",
            "text snippets: tap disabled by timeout; re-armed true",
            "text snippets: tap disabled by timeout too often; left off, next try in 300 s",
            "text snippets: tap disabled by timeout too often; left off, next try in 300 s",
            "text snippets: tap disabled by timeout too often after 2 tries; left off until the tool is turned off or FixDock restarts",
        ])
    }

    func testTheRetryLimitWritesOneLine() {
        var tapGuard = KeyTapGuard()
        var lines: [String] = []
        var now: TimeInterval = 0
        while let delay = KeyTapHealth.tapRefused(.inputSwitch, guard: &tapGuard, now: now, note: { lines.append($0) }) {
            now += delay
        }
        XCTAssertEqual(lines, ["input switch: tapCreate refused 8 times; stopped retrying until the tool is turned off or FixDock restarts"])
    }

    func testUserInputDisablesAndUnwantedTapsLeaveTheGuardAlone() {
        var tapGuard = KeyTapGuard()
        var lines: [String] = []
        for second in [0.0, 1, 2, 3] {
            XCTAssertTrue(KeyTapHealth.tapDisabled(.quitProtection, type: .tapDisabledByUserInput, wanted: true,
                                                   guard: &tapGuard, now: second, note: { lines.append($0) }))
            XCTAssertFalse(KeyTapHealth.tapDisabled(.quitProtection, type: .tapDisabledByTimeout, wanted: false,
                                                    guard: &tapGuard, now: second, note: { lines.append($0) }))
        }
        XCTAssertEqual(tapGuard, KeyTapGuard())
        XCTAssertEqual(lines.count, 8)
        XCTAssertEqual(lines.first, "quit protection: tap disabled by user input; re-armed true")
        XCTAssertEqual(lines.last, "quit protection: tap disabled by timeout; re-armed false")
    }
}
