// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import XCTest
@testable import FixDock

final class RecorderWindowAudioTests: XCTestCase {
    func testAWindowWhoseAppCannotBeHeardAloneIsTold() {
        XCTAssertTrue(RecorderSupport.windowRecordingHearsWholeMac(recordsWindow: true, writesTapAudio: true,
                                                                   tapHearsOneApp: false))
    }

    func testAWindowWhoseAppIsHeardIsNotTold() {
        XCTAssertFalse(RecorderSupport.windowRecordingHearsWholeMac(recordsWindow: true, writesTapAudio: true,
                                                                    tapHearsOneApp: true))
    }

    /// A display or an area hears the whole Mac by design.
    func testADisplayOrAreaIsNotTold() {
        XCTAssertFalse(RecorderSupport.windowRecordingHearsWholeMac(recordsWindow: false, writesTapAudio: true,
                                                                    tapHearsOneApp: false))
    }

    /// Until the tap is trusted the stream's sound is written, and the
    /// stream filters sound by app, so the window's app is what is heard.
    func testAWindowWritingTheStreamsSoundIsNotTold() {
        XCTAssertFalse(RecorderSupport.windowRecordingHearsWholeMac(recordsWindow: true, writesTapAudio: false,
                                                                    tapHearsOneApp: false))
    }
}
