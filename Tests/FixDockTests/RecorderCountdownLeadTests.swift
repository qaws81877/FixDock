// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import XCTest
@testable import FixDock

final class RecorderCountdownLeadTests: XCTestCase {
    /// The missing microphone's message shares the countdown's HUD.
    func testAMessageBeforeACountdownGetsItsTime() {
        XCTAssertEqual(ScreenRecorderSupport.countdownLead(countdown: 3, afterMessage: true, messageSeconds: 2.5), 2.5)
    }

    func testACountdownWithNoMessageStartsAtOnce() {
        XCTAssertEqual(ScreenRecorderSupport.countdownLead(countdown: 3, afterMessage: false, messageSeconds: 2.5), 0)
    }

    /// With no countdown nothing covers the message.
    func testNoCountdownDoesNotWait() {
        XCTAssertEqual(ScreenRecorderSupport.countdownLead(countdown: 0, afterMessage: true, messageSeconds: 2.5), 0)
    }
}
