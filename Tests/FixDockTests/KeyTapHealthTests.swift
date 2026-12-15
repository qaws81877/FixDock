// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import XCTest
@testable import FixDock

/// The state the fast switch and cleaning mode report after bringing their
/// tap in line: a wanted tap that macOS refused reads as failed, and a tool
/// turned off after a failure reads as off again.
final class KeyTapHealthTests: XCTestCase {
    func testWantedTapThatWasNotCreatedFails() {
        XCTAssertEqual(KeyTapHealth.TapState.after(wanted: true, created: false, held: KeyTapGuard()), .failed)
    }

    func testWantedTapThatWasCreatedRuns() {
        XCTAssertEqual(KeyTapHealth.TapState.after(wanted: true, created: true, held: KeyTapGuard()), .running)
    }

    func testUnwantedTapIsOffEvenWithoutATap() {
        XCTAssertEqual(KeyTapHealth.TapState.after(wanted: false, created: false, held: KeyTapGuard()), .off)
    }

    func testWantedTapTheGuardLeftOffReadsParked() {
        var tapGuard = KeyTapGuard()
        for second in [0.0, 1, 2] { _ = tapGuard.timedOut(at: second) }
        XCTAssertEqual(KeyTapHealth.TapState.after(wanted: true, created: false, held: tapGuard), .parked)
    }
}
