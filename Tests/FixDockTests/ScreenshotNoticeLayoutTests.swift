// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import CoreGraphics
import XCTest
@testable import FixDock

/// The scrolling capture's limit notice opens with the pin of the capture it
/// reports on, and must not cover the pin or its bar.
final class ScreenshotNoticeLayoutTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let size = CGSize(width: 420, height: 36)

    private func notice(avoiding: [CGRect]) -> CGRect {
        ScreenshotPinLayout.noticeFrame(size: size, avoiding: avoiding, visibleFrame: visible, inset: 80)
    }

    func testBottomCentreWhenNothingIsInTheWay() {
        XCTAssertEqual(notice(avoiding: []), CGRect(x: 510, y: 80, width: 420, height: 36))
        XCTAssertEqual(notice(avoiding: [CGRect(x: 0, y: 500, width: 300, height: 300)]).origin,
                       CGPoint(x: 510, y: 80))
    }

    /// A tall scrolling capture: the pin is scaled to 55 % of the height and
    /// its bar sits under it, across the usual bottom-centre spot.
    func testMovesOffAPinAndBarOverTheBottomCentre() {
        let pin = CGRect(x: 600, y: 120, width: 240, height: 495)
        let bar = CGRect(x: 520, y: 70, width: 400, height: 42)
        let frame = notice(avoiding: [pin, bar])
        XCTAssertFalse(frame.intersects(pin))
        XCTAssertFalse(frame.intersects(bar))
        XCTAssertEqual(frame.origin, CGPoint(x: 510, y: 784))
    }

    func testCornerWhenBothCentresAreTaken() {
        let column = CGRect(x: 460, y: 0, width: 520, height: 900)
        let frame = notice(avoiding: [column])
        XCTAssertFalse(frame.intersects(column))
        XCTAssertEqual(frame.origin, CGPoint(x: 8, y: 80))
    }
}
