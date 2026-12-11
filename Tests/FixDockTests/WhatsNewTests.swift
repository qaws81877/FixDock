// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import XCTest
@testable import FixDock

final class WhatsNewTests: XCTestCase {
    private let entries = ["1.4.0", "1.3.1", "1.3.0", "1.2.0"].map {
        ChangelogEntry(version: $0, date: "2026-01-01", english: ["e"], korean: ["k"])
    }

    private func launch(_ running: String?, lastShown: String?, firstInstall: Bool = false,
                        unconfirmed: Bool = false) -> WhatsNew {
        Changelog.whatsNew(running: SemanticVersion(running), lastShown: SemanticVersion(lastShown),
                           firstInstall: firstInstall, unconfirmedUpdate: unconfirmed, entries: entries)
    }

    private func shown(_ whatsNew: WhatsNew) -> [String] { whatsNew.entries.map(\.version) }

    func testAnUpdateShowsItsVersionOnce() {
        let first = launch("1.3.0", lastShown: "1.2.0")
        XCTAssertEqual(shown(first), ["1.3.0"])
        XCTAssertEqual(first.record, "1.3.0")
        let second = launch("1.3.0", lastShown: first.record)
        XCTAssertEqual(shown(second), [], "the next launch of the same version shows nothing")
        XCTAssertNil(second.record)
    }

    func testAFirstInstallShowsNothingAndStoresItsVersion() {
        let install = launch("1.3.0", lastShown: nil, firstInstall: true)
        XCTAssertEqual(shown(install), [])
        XCTAssertEqual(install.record, "1.3.0")
        XCTAssertEqual(shown(launch("1.3.1", lastShown: install.record)), ["1.3.1"],
                       "the next update shows that update only")
    }

    /// The helper puts 1.2.0 back after 1.3.0 failed to confirm: neither
    /// launch shows 1.3.0, and a later update that works still does.
    func testAFailedUpdateIsNotShown() {
        let failed = launch("1.3.0", lastShown: "1.2.0", unconfirmed: true)
        XCTAssertEqual(shown(failed), [])
        XCTAssertNil(failed.record, "the failed version is not stored")
        let restored = launch("1.2.0", lastShown: "1.2.0")
        XCTAssertEqual(shown(restored), [])
        XCTAssertNil(restored.record)
        XCTAssertEqual(shown(launch("1.3.0", lastShown: "1.2.0")), ["1.3.0"])
    }

    func testSkippedVersionsShowEachNewestFirst() {
        let skipped = launch("1.4.0", lastShown: "1.2.0")
        XCTAssertEqual(shown(skipped), ["1.4.0", "1.3.1", "1.3.0"])
        XCTAssertEqual(skipped.record, "1.4.0")
    }

    func testAnUpdateWithNothingStoredShowsTheRunningVersionOnly() {
        let update = launch("1.3.1", lastShown: nil)
        XCTAssertEqual(shown(update), ["1.3.1"])
        XCTAssertEqual(update.record, "1.3.1")
    }

    func testAnOlderCopyKeepsTheStoredVersion() {
        let older = launch("1.3.0", lastShown: "1.4.0")
        XCTAssertEqual(shown(older), [])
        XCTAssertNil(older.record)
    }

    func testAVersionThatDoesNotParseShowsAndStoresNothing() {
        let bare = launch("dev", lastShown: "1.2.0")
        XCTAssertEqual(shown(bare), [])
        XCTAssertNil(bare.record)
    }

    /// An entry whose version does not parse would never be shown.
    func testEveryShippedEntryHasAVersion() {
        for entry in Changelog.entries {
            XCTAssertNotNil(SemanticVersion(entry.version), entry.version)
        }
    }
}
