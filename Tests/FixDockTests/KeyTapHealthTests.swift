// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import XCTest
@testable import FixDock

/// The state the fast switch and cleaning mode report after bringing their
/// tap in line: a wanted tap that macOS refused reads as failed, and a tool
/// turned off after a failure reads as off again.
final class KeyTapHealthTests: XCTestCase {
    func testWantedTapThatWasNotCreatedFails() {
        XCTAssertEqual(KeyTapHealth.TapState.after(wanted: true, created: false), .failed)
    }

    func testWantedTapThatWasCreatedRuns() {
        XCTAssertEqual(KeyTapHealth.TapState.after(wanted: true, created: true), .running)
    }

    func testUnwantedTapIsOffEvenWithoutATap() {
        XCTAssertEqual(KeyTapHealth.TapState.after(wanted: false, created: false), .off)
    }
}
