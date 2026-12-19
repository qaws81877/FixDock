// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
import XCTest
@testable import FixDock

final class LayoutFixWordListTests: XCTestCase {
    private enum Source { case en, ko }

    private let shiftFlag = LayoutFixFixture.shiftFlag
    private var base = LayoutFixRules(latin: LayoutFixFixture.latin, hangul: LayoutFixFixture.hangul)

    private func rawKey(_ character: Character, _ source: Source, flags extra: UInt64 = 0, isRepeat: Bool = false) -> RawKey {
        let shift = character.isUppercase || "\"<>?!@#%&_~:{}()".contains(character)
        var typed = String(character)
        if source == .ko {
            if let jamo = LayoutFixFixture.jamoFor[character] ?? LayoutFixFixture.jamoFor[Character(character.lowercased())] {
                typed = String(jamo)
            }
        }
        let keyCode: UInt16 = character == " " ? 49 : 0
        return RawKey(kind: .keyDown, origin: .physical,
                      stroke: KeyStroke(keyCode: keyCode, rawFlags: (shift ? shiftFlag : 0) | extra),
                      isRepeat: isRepeat, characters: typed)
    }

    private func token(_ keys: String, _ source: Source) -> LayoutToken {
        var state = TypingState()
        _ = state.receive(RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0),
                                 isRepeat: false, characters: ""), secureInput: false)
        for character in keys { _ = state.receive(rawKey(character, source), secureInput: false) }
        return LayoutToken(state.chunk.keys)
    }

    private func end(_ rules: LayoutFixRules, _ keys: String, _ source: Source, earlier: EarlierClaim = .none) -> LayoutFixDecision {
        rules.decideAtWordEnd(token(keys, source), anchored: true, earlier: earlier)
    }

    private func typing(_ rules: LayoutFixRules, _ keys: String, _ source: Source) -> LayoutFixDecision {
        rules.decideWhileTyping(token(keys, source), anchored: true, earlier: .none)
    }

    private func check(_ name: String, _ got: LayoutFixDecision, _ want: LayoutFixDecision) {
        expect(got == want, "\(name): \(got)" + (got == want ? "" : "  WANT \(want)"))
    }

    private func isChange(_ decision: LayoutFixDecision) -> Bool {
        if case .change = decision { return true }
        return false
    }

    private func with(_ words: [(String, LayoutFixWord.Kind)], learned: Set<LearnedKey> = []) -> LayoutFixRules {
        var rules = base
        rules.use(words.map { LayoutFixWord(text: $0.0, kind: $0.1) })
        rules.learned = learned
        return rules
    }

    func testAlwaysFix() {
        let lists = with([("fixdock", .alwaysFix), ("qaws", .alwaysFix), ("android", .alwaysFix), ("깃독", .alwaysFix),
                          ("rkskek", .alwaysFix), ("MyApp", .alwaysFix),
                          ("dkdk", .neverChange), ("솓", .neverChange), ("deploygk", .neverChange)])
        check("W1 fixdock on 2-Set, no list: a word", end(base, "fixdock", .ko), .keep(.typedIsAWord))
        check("W1 fixdock on 2-Set, always fix", end(lists, "fixdock", .ko), .change(to: .latin, text: "fixdock"))
        check("W2 qaws on 2-Set, no list", end(base, "qaws", .ko), .keep(.n8))
        check("W2 qaws on 2-Set, always fix", end(lists, "qaws", .ko), .change(to: .latin, text: "qaws"))
        check("W3 깃독 typed on ABC, always fix", end(lists, "rltehr", .en), .change(to: .hangul2, text: "깃독"))
        check("W4 MyApp typed on 2-Set: the text as written", end(lists, "myapp", .ko), .change(to: .latin, text: "MyApp"))
        check("W5 rkskek on ABC, no list: 가나다", end(base, "rkskek", .en), .change(to: .hangul2, text: "가나다"))
        check("W5 rkskek on ABC, an always-fix word on its own layout stays", end(lists, "rkskek", .en), .keep(.ownWord))
        check("W5 rksk on ABC while typing, on its own layout", typing(lists, "rksk", .en), .keep(.ownWord))
        check("W6 a snippet claim still comes first", end(lists, "qaws", .ko, earlier: .claimed), .keep(.n11))
    }

    func testWhileTypingThreeKey() {
        let short = with([("qaw", .alwaysFix)])
        check("T1 qaw (3 keys) on 2-Set while typing: waits", typing(short, "qaw", .ko), typing(base, "qaw", .ko))
        expect(!isChange(typing(short, "qaw", .ko)), "T1 qaw (3 keys) is not changed while typing")
        check("T1 qaw (3 keys) at the word end", end(short, "qaw", .ko), .change(to: .latin, text: "qaw"))
        let threeKeys = with([("fix", .alwaysFix)])
        check("T1 fix (3 keys) on 2-Set while typing: waits", typing(threeKeys, "fix", .ko), .keep(.m1))
        check("T1 fix (3 keys) at the word end", end(threeKeys, "fix", .ko), .change(to: .latin, text: "fix"))
        let four = with([("fixdock", .alwaysFix)])
        check("T2 fi (2 keys of fixdock): not yet", typing(four, "fi", .ko), .keep(.m1))
        check("T2 fix on 2-Set, no list, while typing", typing(base, "fix", .ko), .keep(.m1))
        check("T2 fix (3rd key of fixdock): changes", typing(four, "fix", .ko), .change(to: .latin, text: "fix"))
        // Consonants alone are one key from the start of a Korean word (ㅂㅁㅈ), so qaws waits for its end.
        let consonants = with([("qaws", .alwaysFix)])
        expect(!isChange(typing(consonants, "qaw", .ko)), "T2 qaw of qaws, a Korean slip's start, waits while typing")
        let lists = with([("fixdock", .alwaysFix), ("qaws", .alwaysFix), ("android", .alwaysFix), ("깃독", .alwaysFix),
                          ("rkskek", .alwaysFix), ("MyApp", .alwaysFix),
                          ("dkdk", .neverChange), ("솓", .neverChange), ("deploygk", .neverChange)])
        check("T3 깃독 typed on ABC, 3rd key", typing(lists, "rlt", .en), .change(to: .hangul2, text: "깃"))
        expect(LayoutFixFixture.hangul.hasWord(startingWith: Array("and".utf8)), "T4 ㅁㅜㅇ (and) starts a Korean word (뭉…)")
        expect(!isChange(typing(lists, "and", .ko)), "T4 and of android on 2-Set waits: it starts a Korean word (\(typing(lists, "and", .ko)))")
        check("T4 android on 2-Set at the word end", end(lists, "android", .ko), .change(to: .latin, text: "android"))
        check("T5 MyApp, written with capitals, waits while typing", typing(lists, "myap", .ko), typing(base, "myap", .ko))
        expect(!isChange(typing(lists, "myap", .ko)), "T5 myap is not changed while typing")
    }

    func testNeverChangeWords() {
        let lists = with([("fixdock", .alwaysFix), ("qaws", .alwaysFix), ("android", .alwaysFix), ("깃독", .alwaysFix),
                          ("rkskek", .alwaysFix), ("MyApp", .alwaysFix),
                          ("dkdk", .neverChange), ("솓", .neverChange), ("deploygk", .neverChange)])
        check("N1 dkdk on ABC, no list", end(base, "dkdk", .en), .change(to: .hangul2, text: "아아"))
        check("N1 dkdk on ABC, never change", end(lists, "dkdk", .en), .keep(.n9))
        expect(isChange(typing(base, "dkd", .en)) || isChange(typing(base, "dkdk", .en)), "N2 dkd(k) on ABC changes while typing with no list")
        check("N2 dkd on ABC while typing, never change", typing(lists, "dkd", .en), .keep(.n9))
        check("N2 dkdk on ABC while typing, never change", typing(lists, "dkdk", .en), .keep(.n9))
        check("N1 Rkskek on ABC (Shift on ㄲ), no list", end(base, "Rkskek", .en), .change(to: .hangul2, text: "까나다"))
        check("N1 Rkskek on ABC, never change rkskek: case aside", end(with([("rkskek", .neverChange)]), "Rkskek", .en), .keep(.n9))
        check("N5 Githubdp on ABC (C8 with a capital), no list", end(base, "Githubdp", .en), .change(to: .hangul2, text: "Github에"))
        check("N5 Githubdp on ABC, never change githubdp", end(with([("githubdp", .neverChange)]), "Githubdp", .en), .keep(.n5))
        check("N3 솓 (the on 2-Set), no list", end(base, "the", .ko), .change(to: .latin, text: "the"))
        check("N3 솓 (the on 2-Set), never change", end(lists, "the", .ko), .keep(.n9))
        expect(base.boundaryWhileTyping(token("deploygk", .en), earlier: .none) == 6
                   && lists.boundaryWhileTyping(token("deploygk", .en), earlier: .none) == nil,
               "N4 M9 leaves a never-change word's start alone (deploygk)")
    }

    func testPrecedence() {
        let both = with([("qaws", .alwaysFix), ("ㅂㅁㅈㄴ", .neverChange)])
        check("P1 never change beats always fix, word end", end(both, "qaws", .ko), .keep(.n9))
        check("P1 never change beats always fix, while typing", typing(both, "qaw", .ko), .keep(.n9))
        let taught = with([("qaws", .alwaysFix)], learned: [LearnedKey(keys: "qaws", source: .hangul2)])
        expect(!isChange(end(taught, "qaws", .ko)), "P2 a learned word beats always fix at the word end (\(end(taught, "qaws", .ko)))")
        let taughtFix = with([("fixdock", .alwaysFix)], learned: [LearnedKey(keys: "fixdock", source: .hangul2)])
        check("P2 a learned word's start beats always fix while typing (fix)", typing(taughtFix, "fix", .ko), .keep(.m1))
        expect(!isChange(typing(taught, "qaw", .ko)), "P2 a learned word beats always fix while typing (\(typing(taught, "qaw", .ko)))")
        let lists = with([("fixdock", .alwaysFix), ("qaws", .alwaysFix), ("android", .alwaysFix), ("깃독", .alwaysFix),
                          ("rkskek", .alwaysFix), ("MyApp", .alwaysFix),
                          ("dkdk", .neverChange), ("솓", .neverChange), ("deploygk", .neverChange)])
        check("P3 always fix beats a built-in rule (rkskek, C5)", end(lists, "rkskek", .en), .keep(.ownWord))
        check("P3 never change beats a built-in rule (dkdk, C5)", end(lists, "dkdk", .en), .keep(.n9))
    }

    /// Shift held on 2-Set (owner, 2026-12-19): an always-fix English word
    /// changes with its capitals where Shift was typed; a word off the list
    /// keeps N4 and C11.
    func testShiftOn2Set() {
        let lists = with([("wur", .alwaysFix), ("fixdock", .alwaysFix), ("MyApp", .alwaysFix)])
        check("S1 WUR on 2-Set (쪆), no list: stays", end(base, "WUR", .ko), .keep(.n4))
        check("S1 WUR on 2-Set, always fix wur: all capitals", end(lists, "WUR", .ko), .change(to: .latin, text: "WUR"))
        check("S1 FIXDOCK on 2-Set, always fix fixdock", end(lists, "FIXDOCK", .ko), .change(to: .latin, text: "FIXDOCK"))
        check("S2 Wur on 2-Set: the capital where Shift was", end(lists, "Wur", .ko), .change(to: .latin, text: "Wur"))
        check("S2 MyApp typed with Shift on M and A", end(lists, "MyApp", .ko), .change(to: .latin, text: "MyApp"))
        check("S2 Myapp typed with Shift on M: as typed", end(lists, "Myapp", .ko), .change(to: .latin, text: "Myapp"))
        check("S2 wur with no Shift: the list's spelling", end(lists, "wur", .ko), .change(to: .latin, text: "wur"))
        check("S2 myapp with no Shift: the list's spelling", end(lists, "myapp", .ko), .change(to: .latin, text: "MyApp"))
        let other = with([("fixdock", .alwaysFix)])
        for keys in ["WUR", "TK", "QQ", "PP", "PR", "API"] {
            check("S3 \(keys) on 2-Set, off the list: as with no list", end(other, keys, .ko), end(base, keys, .ko))
        }
        check("S3 PR on 2-Set, off the list: C11", end(other, "PR", .ko), .change(to: .hangul2, text: "PR"))
        check("S3 WUR on ABC (all capitals), always fix wur: N4 as before", end(lists, "WUR", .en), .keep(.n4))
        expect(base.learnedKey(of: token("WUR", .ko)) == LearnedKey(keys: "WuR", source: .hangul2),
               "S4 Command-Z keeps 쪆 by its keys as typed (WuR)")
        let taught = with([("wur", .alwaysFix)], learned: [LearnedKey(keys: "WuR", source: .hangul2)])
        check("S4 WUR after Command-Z taught it: stays", end(taught, "WUR", .ko), .keep(.n4))
        check("S4 Wur is other keys than the taught WuR: changes", end(taught, "Wur", .ko), .change(to: .latin, text: "Wur"))
        expect(!isChange(end(with([("쪆", .neverChange)]), "WUR", .ko)), "S4 never change 쪆 stays")
        let both = with([("wur", .alwaysFix), ("쪆", .neverChange)])
        expect(!isChange(end(both, "WUR", .ko)), "S4 never change beats always fix with Shift held (\(end(both, "WUR", .ko)))")
        check("S4 a snippet claim still comes first", end(lists, "WUR", .ko, earlier: .claimed), .keep(.n4))
        check("S5 Fix while typing (3rd key of fixdock): the capital as typed", typing(lists, "Fix", .ko), .change(to: .latin, text: "Fix"))
        expect(!isChange(typing(lists, "FIX", .ko)), "S5 FIX with Shift held waits for the word end while typing")
        expect(!isChange(typing(lists, "fiX", .ko)), "S5 a last key with Shift waits for the word end while typing")
    }

    func testEmptyListDecidesAsNoList() {
        let empty = with([])
        var same = 0, cases = 0
        for (keys, source) in [("dkssud", Source.en), ("hello", .ko), ("rkskek", .en), ("the", .ko), ("fixdock", .ko), ("dkdk", .en),
                               ("deploygk", .en), ("qa", .ko), ("andr", .ko), ("rlt", .en), ("PR", .ko), ("QQ", .en)] {
            cases += 2
            if end(empty, keys, source) == end(base, keys, source) { same += 1 }
            if typing(empty, keys, source) == typing(base, keys, source) { same += 1 }
        }
        XCTAssertEqual(cases, 24, "E1 empty-list cases (update this pin only with a measured reason)")
        XCTAssertEqual(same, 24, "E1 decisions equal with an empty list (update this pin only with a measured reason)")
        expect(same == cases, "E1 \(same) of \(cases) decisions equal with an empty list")
    }

    func testWordKeysAndFieldChecks() {
        expect(LayoutFixWord.key(of: "주말") == LearnedKey(keys: "wnakf", source: .hangul2)
                   && LayoutFixWord.key(of: "FixDock") == LearnedKey(keys: "fixdock", source: .latin)
                   && LayoutFixWord.key(of: "ㅇㅋ") == LearnedKey(keys: "dz", source: .hangul2)
                   && LayoutFixWord.key(of: "꺼줘") == LearnedKey(keys: "Rjwnj", source: .hangul2),
               "K1 주말 wnakf, FixDock fixdock, ㅇㅋ dz, 꺼줘 Rjwnj (Shift kept)")
        expect(["fix독", "fix dock", "v2", "a.b", "주 말", "", "ㄱㅏ", "ㅎㅏㄴ"].allSatisfy { LayoutFixWord.key(of: $0) == nil },
               "K2 mixed, spaced, digits, symbols, empty, and jamo 2-Set would compose into another text (ㄱㅏ is 가) have no key")
        expect(LayoutFixWord.normalized("  주말\n") == "주말"
                   && LayoutFixWord.normalized("\u{110C}\u{116E}\u{1106}\u{1161}\u{11AF}") == "주말",
               "K3 the field's text is trimmed and composed (NFD 주말 becomes 주말)")
        let existing = [LayoutFixWord(text: "fixdock", kind: .alwaysFix), LayoutFixWord(text: "ㅂㅁㅈㄴ", kind: .neverChange)]
        let learnedKeys = [LearnedKey(keys: "dkssud", source: .latin)]
        func problem(_ text: String, _ kind: LayoutFixWord.Kind, _ words: [LayoutFixWord] = existing) -> LayoutFixWord.Problem? {
            LayoutFixWord.problem(adding: text, as: kind, to: words, learned: learnedKeys)
        }
        expect(problem("", .alwaysFix) == .empty && problem("a", .alwaysFix) == .tooShort
                   && problem(String(repeating: "a", count: 31), .alwaysFix) == .tooLong
                   && problem(String(repeating: "a", count: 30), .alwaysFix) == nil
                   && problem("fix dock", .alwaysFix) == .notTypable && problem("주", .alwaysFix) == nil,
               "V1 empty, one key, 31 letters and a space are refused; 30 letters and 주 (two keys) are not")
        expect(problem("FixDock", .alwaysFix) == .already(.alwaysFix) && problem("fixdock", .neverChange) == .already(.alwaysFix)
                   && problem("ㅂㅁㅈㄴ", .alwaysFix) == .already(.neverChange),
               "V2 the same keys twice are refused, in either list, case aside")
        expect(problem("dkssud", .neverChange) == .learned && problem("DKSSUD", .neverChange) == .learned
                   && problem("dkssud", .alwaysFix) == nil,
               "V3 the never-change list refuses a word already learned (the learned words are shown in it)")
        expect(problem("qaws", .alwaysFix) == .conflict && problem(HangulTwoSet.hangul(fromKeySpace: "fixdock"), .neverChange) == .conflict,
               "V4 the same keys read on the other layout in the other list are refused")
        let full = (0..<LayoutFixWord.limit).map { LayoutFixWord(text: "w" + String(repeating: "a", count: $0 + 1).prefix(29), kind: .neverChange) }
        expect(problem("zzz", .neverChange, full) == .full && problem("zzz", .alwaysFix, full) == nil,
               "V5 a list holds \(LayoutFixWord.limit) words; the other list is not counted")
    }

    func testSettingsBackup() {
        let words = [LayoutFixWord(text: "fixdock", kind: .alwaysFix), LayoutFixWord(text: "주말", kind: .alwaysFix),
                     LayoutFixWord(text: "dkdk", kind: .neverChange)]
        do {
            let data = try SettingsBackup.exportData(.full, domain: ["layoutFixEnabled": true], layoutFixWords: words,
                                                     appVersion: "0.0.0", exportedAt: Date(timeIntervalSince1970: 0))
            guard case .success(let contents) = SettingsBackup.parse(data) else { throw NSError(domain: "parse", code: 1) }
            expect(contents.layoutFixWords == words && contents.plain["layoutFixEnabled"] as? Bool == true,
                   "B1 the words go out and come back in order, beside the settings")
            let text = String(decoding: data, as: UTF8.self)
            expect(!text.contains("reverts") && !text.contains("dkssud"), "B2 no undo counts in the file")
            var old = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
            old["layoutFixWords"] = nil
            let oldData = try PropertyListSerialization.data(fromPropertyList: old, format: .xml, options: 0)
            guard case .success(let oldContents) = SettingsBackup.parse(oldData) else { throw NSError(domain: "parse", code: 2) }
            expect(oldContents.layoutFixWords == nil, "B3 a backup from before the word lists leaves the words as they are")
            old["layoutFixWords"] = [["text": "qaws", "kind": "alwaysFix"], ["text": 7, "kind": "alwaysFix"], ["text": "x", "kind": "sometimes"]]
            let mixedData = try PropertyListSerialization.data(fromPropertyList: old, format: .xml, options: 0)
            guard case .success(let mixed) = SettingsBackup.parse(mixedData) else { throw NSError(domain: "parse", code: 3) }
            expect(mixed.layoutFixWords == [LayoutFixWord(text: "qaws", kind: .alwaysFix)], "B4 malformed entries are dropped, good ones kept")
        } catch {
            expect(false, "backup round trip threw \(error)")
        }
    }
}
