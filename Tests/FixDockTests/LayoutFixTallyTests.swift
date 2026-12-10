// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
import XCTest
@testable import FixDock

final class LayoutFixTallyTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suite = "LayoutFixTallyTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testCountsTheLastFourteenDays() {
        var tally = LayoutFixTally()
        let today = 1_000
        tally.countChange(on: today - 14)
        tally.countChange(on: today - 13)
        tally.countChange(on: today)
        tally.countChange(on: today)
        tally.countRevert(on: today)
        XCTAssertEqual(tally.total(upTo: today), LayoutFixTally.Counts(changes: 3, reverts: 1),
                       "13 days ago and today count, 14 days ago does not")
        XCTAssertEqual(tally.total(upTo: today + 13), LayoutFixTally.Counts(changes: 2, reverts: 1),
                       "13 days later only today's counts are left in the window")
        XCTAssertEqual(tally.total(upTo: today + 14), LayoutFixTally.Counts(), "14 days later nothing is left")
    }

    func testOlderDaysAreDropped() {
        var tally = LayoutFixTally()
        tally.countChange(on: 1)
        tally.countRevert(on: 10)
        tally.countChange(on: 15)
        XCTAssertEqual(Set(tally.days.keys), [10, 15], "a day out of the window is not kept")
    }

    func testRevertRate() {
        XCTAssertNil(LayoutFixTally.Counts().revertRate, "no change yet: no rate")
        XCTAssertEqual(LayoutFixTally.Counts(changes: 50, reverts: 1).revertRate, 0.02)
    }

    func testDayStartsAtLocalMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        let late = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 23, minute: 59)))
        let early = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 0, minute: 1)))
        XCTAssertEqual(LayoutFixTally.day(of: early, in: calendar), LayoutFixTally.day(of: late, in: calendar) + 1)
    }

    func testStoreKeepsCountsAndResets() throws {
        let store = LayoutFixTallyStore(defaults: defaults)
        XCTAssertEqual(store.load(), LayoutFixTally(), "nothing stored: an empty tally")
        var tally = LayoutFixTally()
        tally.countChange(on: 500)
        tally.countRevert(on: 500)
        try store.save(tally)
        XCTAssertEqual(store.load(), tally)
        store.reset()
        XCTAssertNil(defaults.object(forKey: DefaultsKey.layoutFixTally), "reset leaves nothing behind")
        XCTAssertEqual(store.load(), LayoutFixTally())
    }

    func testStoredFormHoldsNumbersOnly() throws {
        var tally = LayoutFixTally()
        tally.countChange(on: 739_000)
        tally.countRevert(on: 739_001)
        try LayoutFixTallyStore(defaults: defaults).save(tally)
        let stored = try XCTUnwrap(defaults.data(forKey: DefaultsKey.layoutFixTally))
        let text = try XCTUnwrap(String(data: stored, encoding: .utf8))
        let strings = text.split(separator: "\"", omittingEmptySubsequences: false).enumerated()
            .filter { $0.offset % 2 == 1 }.map { String($0.element) }
        let names = Set(strings.filter { !$0.allSatisfy(\.isNumber) })
        XCTAssertEqual(names, ["days", "changes", "reverts"], "the only text stored is field names and day numbers: \(text)")
    }

    func testLeftOutOfSettingsBackup() {
        XCTAssertFalse(SettingsBackup.isPortable(DefaultsKey.layoutFixTally))
    }
}
