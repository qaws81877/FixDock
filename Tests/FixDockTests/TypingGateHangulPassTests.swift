// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// hangul-pass: with the layout fix off and snippets on, the typing tap hands
// every 2-Set key on as it came unless a trigger is typed in full. macOS 27
// can stamp 2-Set keys with Latin characters and send a notice of a change
// nobody made; neither may make the gate keep, reorder or post a key.

import Foundation
import XCTest
@testable import FixDock

private let codes: [Character: UInt16] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "q": 12, "w": 13, "e": 14,
    "r": 15, "t": 17, "o": 31, "u": 32, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, " ": 49,
]
private let jamo: [Character: Character] = [
    "a": "ㅁ", "s": "ㄴ", "d": "ㅇ", "f": "ㄹ", "h": "ㅗ", "g": "ㅎ", "z": "ㅋ", "x": "ㅌ", "c": "ㅊ", "q": "ㅂ",
    "w": "ㅈ", "e": "ㄷ", "r": "ㄱ", "t": "ㅅ", "o": "ㅐ", "u": "ㅕ", "p": "ㅔ", "l": "ㅣ", "j": "ㅓ", "k": "ㅏ",
    "n": "ㅜ", "m": "ㅡ", " ": " ",
]
/// 오케이 이렇게 보이는것처럼 테스트중 재현되면, as 2-Set keys.
private let typed = "dhzpdl dlfjgrp qhdlsmsrjtcjfja xptmxmwnd wogusehlaus"

private func snippet(_ trigger: String) -> TextSnippet {
    var s = TextSnippet(); s.trigger = trigger; s.replacement = "R"; s.expansion = .immediate; return s
}
/// The same shapes as a real library: a six-character trigger and a two-key Hangul one.
private let library = SnippetConsumer(config: SnippetConsumer.Config([snippet(";sig01"), snippet("ㅋ1")]))

private enum Stamp: CaseIterable { case jamo, latin }

private func key(_ c: Character, _ stamp: Stamp) -> RawKey {
    RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: codes[c]!, rawFlags: 0),
           isRepeat: false, characters: String(stamp == .jamo ? jamo[c]! : c))
}

private func snippetsOnly() -> TypingGate {
    var gate = TypingGate()
    gate.snippets = library
    gate.sourceDidChange(to: .hangul2)
    return gate
}

/// Every key passes untouched: nothing kept, posted or started.
private func untouched(_ response: GateResponse) -> Bool {
    response.pass && response.keep == nil && response.commands.isEmpty && response.start == nil
}

final class TypingGateHangulPassTests: XCTestCase {
    func testSnippetsOnlyPassEveryKeyOfTheReportedWords() {
        for stamp in Stamp.allCases {
            var gate = snippetsOnly()
            for (i, c) in typed.enumerated() {
                let response = gate.receive(key(c, stamp), secureInput: false, now: Double(i) * 0.08)
                XCTAssertTrue(untouched(response), "key \(i), stamped \(stamp): \(response)")
            }
            XCTAssertFalse(gate.isHolding)
        }
    }

    /// macOS's notice of a change (seen with nobody switching) before any key.
    func testANoticeBeforeAnyKeyChangesNothing() {
        let keys = Array(typed)
        for stamp in Stamp.allCases {
            for at in keys.indices {
                var gate = snippetsOnly()
                for (i, c) in keys.enumerated() {
                    if i == at { gate.sourceDidChange(to: .hangul2) }
                    let response = gate.receive(key(c, stamp), secureInput: false, now: Double(i) * 0.08)
                    XCTAssertTrue(untouched(response), "notice before key \(at), key \(i), stamped \(stamp)")
                }
            }
        }
    }

    /// Caps Lock or the fast switch's pulse mid-word: no hold, so nothing to let go.
    func testASwitchMidWordPostsNothing() {
        let keys = Array(typed)
        for at in keys.indices {
            var gate = snippetsOnly()
            for (i, c) in keys.enumerated() {
                if i == at { XCTAssertEqual(gate.sourceMayChange(now: Double(i) * 0.08), []) }
                XCTAssertTrue(untouched(gate.receive(key(c, .latin), secureInput: false, now: Double(i) * 0.08)))
            }
            // A stray kick is swallowed itself and posts nothing.
            let kick = gate.kick(secureInput: false, now: 10)
            XCTAssertTrue(kick.commands.isEmpty && kick.start == nil)
        }
    }

    /// The check above can fail: a trigger typed in full is kept.
    func testATriggerIsKept() {
        var gate = snippetsOnly()
        XCTAssertTrue(untouched(gate.receive(key("z", .jamo), secureInput: false, now: 0)))
        let one = RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 18, rawFlags: 0),
                         isRepeat: false, characters: "1")
        let response = gate.receive(one, secureInput: false, now: 0.08)
        XCTAssertFalse(response.pass)
        XCTAssertNotNil(response.start)
    }
}
