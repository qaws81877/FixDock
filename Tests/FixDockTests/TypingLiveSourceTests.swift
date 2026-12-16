// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// live-source: keys macOS stamps in a layout other than the selected source
// (seen in Spotlight after a Command chord: ㅋ typed in 2-Set arrived as "z").
// The gate reads a letter key as the source macOS says is selected, as the
// input method does, and trusts the stamp while it does not know (an unknown
// source, or right after the person's own switch). Then what a selection back
// over the trigger covers (shownLength) and what a run of backspaces erases
// (charactersErased), for Spotlight, which selects back instead of erasing.

import Foundation
import XCTest
@testable import FixDock

private func snippet(_ trigger: String, _ out: String) -> TextSnippet {
    var s = TextSnippet(); s.trigger = trigger; s.replacement = out; s.expansion = .immediate; return s
}
private let config = SnippetConsumer.Config([snippet("ㅋ1", "K1OK"), snippet(";em", "EMOK"), snippet("한글", "HGOK")])
private let codes: [Character: UInt16] = ["g": 5, "r": 15, "f": 3, "ㅎ": 5, "ㄱ": 15, "ㄹ": 3, "z": 6, "1": 18, ";": 41, "e": 14, "m": 46,
                                          "d": 2, "k": 40, "s": 1, "u": 32, "ㅋ": 6, "ㅇ": 2, "ㅏ": 40, "ㄴ": 1, "ㅕ": 32, "ㄷ": 14, "ㅡ": 46,
                                          "A": 0, "a": 0]

private func key(_ c: Character, flags: UInt64 = 0) -> RawKey {
    RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: codes[c]!, rawFlags: flags),
           isRepeat: false, characters: String(c))
}

private func fresh(_ live: TypedSource?) -> TypingGate {
    var g = TypingGate(); g.snippets = SnippetConsumer(config: config)
    if let live { g.sourceDidChange(to: live) }
    return g
}

/// The snippet step the keys claimed, if any.
private func claim(_ gate: inout TypingGate, _ keys: [RawKey]) -> SnippetInsert? {
    for k in keys {
        if let start = gate.receive(k, secureInput: false, now: 0).start, case .snippet(let insert)? = start.plan.steps.first { return insert }
    }
    return nil
}

private func keys(_ text: String) -> [RawKey] { text.map { key($0) } }

final class TypingLiveSourceTests: XCTestCase {
    func testLetterKeysReadInTheSelectedSource() {
        var g = fresh(.hangul2)
        XCTAssertEqual(claim(&g, keys("z1"))?.template, "K1OK", "2-Set, z1 stamped Latin completes ㅋ1")
        g = fresh(.hangul2)
        XCTAssertEqual(claim(&g, keys("ㅋ1"))?.template, "K1OK", "2-Set, ㅋ1 stamped as jamo completes ㅋ1")
        g = fresh(.latin)
        XCTAssertNil(claim(&g, keys("z1")), "ABC, z1 is not ㅋ1")
        g = fresh(.latin)
        XCTAssertNil(claim(&g, keys("ㅋ1")), "ABC, a key stamped ㅋ reads z: no ㅋ1")
        g = fresh(nil)
        XCTAssertEqual(claim(&g, keys("ㅋ1"))?.template, "K1OK", "unknown source: the stamp decides")
        g = fresh(.latin)
        _ = g.sourceMayChange(now: 0)
        XCTAssertEqual(claim(&g, keys("ㅋ1"))?.template, "K1OK", "after the person's switch, before the notice: the stamp decides")
        g = fresh(.latin)
        _ = g.sourceMayChange(now: 0)
        g.sourceDidChange(to: .hangul2)
        XCTAssertEqual(claim(&g, keys("z1"))?.template, "K1OK", "the notice after a switch: 2-Set again reads z as ㅋ")
        g = fresh(.hangul2)
        XCTAssertEqual(claim(&g, keys(";em"))?.template, "EMOK", "2-Set, Latin trigger ;em by key position")

        g = fresh(.hangul2)
        for c in "dkssud" { _ = g.receive(key(c), secureInput: false, now: 0) }
        XCTAssertEqual(g.state.chunk.typedText, "ㅇㅏㄴㄴㅕㅇ", "2-Set, Latin-stamped dkssud is read as jamo")
        g = fresh(.hangul2)
        _ = g.receive(key("A", flags: 0x10000), secureInput: false, now: 0)
        XCTAssertEqual(g.state.chunk.typedText, "A", "2-Set with Caps Lock on: an uppercase stamp stays as typed")
    }

    func testShownLengthLeavesOutTheSwallowedKey() {
        func shown(_ typed: String, live: TypedSource = .hangul2) -> Int? {
            var g = fresh(live)
            return claim(&g, keys(typed))?.shownLength
        }
        XCTAssertEqual(shown("z1"), 1, "ㅋ1 shows ㅋ")
        XCTAssertEqual(shown("zz1"), 1, "ㅋㅋ1 selects only the trigger's ㅋ")
        XCTAssertEqual(shown(";em"), 2, ";em in 2-Set shows ;ㄷ")
        XCTAssertEqual(shown("gksrmf"), 2, "한글 shows 한그 before its last key")
        XCTAssertEqual(shown(";em", live: .latin), 2, ";em in ABC shows ;e")
    }

    func testCharactersErasedByBackspaces() {
        XCTAssertEqual(HangulTwoSet.charactersErased(by: 4, from: "ㅗ디ㅣㅐ"), 4)
        XCTAssertEqual(HangulTwoSet.charactersErased(by: 4, from: "안녕"), 2, "녕 open: 4 backspaces take 2 characters")
        XCTAssertEqual(HangulTwoSet.charactersErased(by: 3, from: "안녕 ㅗ디"), 2, "the word only")
        XCTAssertEqual(HangulTwoSet.charactersErased(by: 2, from: "뭐 ㅅㄷ"), 2)
        XCTAssertNil(HangulTwoSet.charactersErased(by: 5, from: "안녕"), "no end takes 5 of 안녕")
        XCTAssertEqual(HangulTwoSet.charactersErased(by: HangulTwoSet.backspaces(erasing: "ㄱㅏㅆ"), from: "갔"), 1,
                       "갔 (ㄱㅏㅆ open, Shift-T counts 2)")
    }
}
