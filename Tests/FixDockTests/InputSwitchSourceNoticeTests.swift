// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// The diagnostics line for a source-change notice: whether a pulse of ours
// went out within 0.5 s, the front app, at most one line every 10 s, and
// nothing in the line but its fixed words, a bundle id and numbers.

import Foundation
import XCTest
@testable import FixDock

final class InputSwitchSourceNoticeTests: XCTestCase {
    private let shape = try! NSRegularExpression(
        pattern: #"^input switch: source notice, our pulse within 0\.5 s: (yes|no), front app [A-Za-z0-9._-]+( \(\+[0-9]+ more\))?$"#)

    private func matchesShape(_ line: String) -> Bool {
        shape.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    func testPulseWithinHalfASecondReadsYes() {
        var notice = InputSwitchSourceNotice()
        notice.pulseSent(at: 100)
        XCTAssertEqual(notice.notice(at: 100.3, frontApp: "com.hnc.Discord"),
                       "input switch: source notice, our pulse within 0.5 s: yes, front app com.hnc.Discord")
    }

    func testPulseExactlyHalfASecondBeforeReadsYes() {
        var notice = InputSwitchSourceNotice()
        notice.pulseSent(at: 100)
        XCTAssertEqual(notice.notice(at: 100.5, frontApp: "com.apple.TextEdit"),
                       "input switch: source notice, our pulse within 0.5 s: yes, front app com.apple.TextEdit")
    }

    func testOlderPulseReadsNo() {
        var notice = InputSwitchSourceNotice()
        notice.pulseSent(at: 100)
        XCTAssertEqual(notice.notice(at: 100.6, frontApp: "com.apple.TextEdit"),
                       "input switch: source notice, our pulse within 0.5 s: no, front app com.apple.TextEdit")
    }

    func testNoPulseReadsNo() {
        var notice = InputSwitchSourceNotice()
        XCTAssertEqual(notice.notice(at: 5, frontApp: "com.apple.Safari"),
                       "input switch: source notice, our pulse within 0.5 s: no, front app com.apple.Safari")
    }

    func testPulseAfterTheNoticeTimeReadsNo() {
        var notice = InputSwitchSourceNotice()
        notice.pulseSent(at: 100.2)
        XCTAssertEqual(notice.notice(at: 100, frontApp: "com.apple.Safari"),
                       "input switch: source notice, our pulse within 0.5 s: no, front app com.apple.Safari")
    }

    func testMissingFrontAppReadsUnknown() {
        var notice = InputSwitchSourceNotice()
        XCTAssertEqual(notice.notice(at: 0, frontApp: nil),
                       "input switch: source notice, our pulse within 0.5 s: no, front app unknown")
    }

    func testOneLineEveryTenSecondsWithTheRestCounted() {
        var notice = InputSwitchSourceNotice()
        XCTAssertNotNil(notice.notice(at: 0, frontApp: "a.b"))
        for now in [1.0, 5, 9.9] {
            XCTAssertNil(notice.notice(at: now, frontApp: "a.b"), "a line at \(now)")
        }
        XCTAssertEqual(notice.notice(at: 10, frontApp: "a.b"),
                       "input switch: source notice, our pulse within 0.5 s: no, front app a.b (+3 more)")
        // The count starts again after a line.
        XCTAssertNil(notice.notice(at: 19.9, frontApp: "a.b"))
        XCTAssertEqual(notice.notice(at: 20, frontApp: "a.b"),
                       "input switch: source notice, our pulse within 0.5 s: no, front app a.b (+1 more)")
        XCTAssertEqual(notice.notice(at: 31, frontApp: "a.b"),
                       "input switch: source notice, our pulse within 0.5 s: no, front app a.b")
    }

    func testAnHourOfNoticesWritesNoMoreThanOneLineInTenSeconds() {
        var notice = InputSwitchSourceNotice()
        var written: [TimeInterval] = []
        var now: TimeInterval = 0
        while now < 3600 {
            if notice.notice(at: now, frontApp: "a.b") != nil { written.append(now) }
            now += 0.37
        }
        XCTAssertFalse(written.isEmpty)
        for (earlier, later) in zip(written, written.dropFirst()) {
            XCTAssertGreaterThanOrEqual(later - earlier, InputSwitchSourceNotice.interval)
        }
    }

    func testLineHoldsOnlyFixedWordsABundleIDAndNumbers() {
        let apps: [String?] = [nil, "", "com.hnc.Discord", "org.example.my-app_2",
                               "이렇게", "com.x secret", "com.x\nwindow title", "a/b", "(+9 more)", "com.x,typed"]
        var notice = InputSwitchSourceNotice()
        var now: TimeInterval = 0
        for app in apps {
            notice.pulseSent(at: now - 0.2)
            for step in 0..<3 {
                if let line = notice.notice(at: now + Double(step), frontApp: app) {
                    XCTAssertTrue(matchesShape(line), "\(String(reflecting: app)) gave \(String(reflecting: line))")
                }
            }
            now += InputSwitchSourceNotice.interval
        }
    }

    func testOddFrontAppsReadUnknown() {
        for app in ["", "이렇게", "com.x secret", "com.x\nwindow title", "a/b"] {
            var notice = InputSwitchSourceNotice()
            XCTAssertEqual(notice.notice(at: 0, frontApp: app),
                           "input switch: source notice, our pulse within 0.5 s: no, front app unknown",
                           String(reflecting: app))
        }
    }
}
