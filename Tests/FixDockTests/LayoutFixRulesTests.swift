// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
import XCTest
@testable import FixDock

final class LayoutFixRulesTests: XCTestCase {
    private enum Source { case en, ko }

    private let shiftFlag = LayoutFixFixture.shiftFlag
    private let optionFlag = LayoutFixFixture.optionFlag
    private let commandFlag: UInt64 = 1 << 20
    private let thresholds = LayoutFixFixture.thresholds
    private let latin = LayoutFixFixture.latin
    private let hangul = LayoutFixFixture.hangul
    private var rules = LayoutFixRules(latin: LayoutFixFixture.latin, hangul: LayoutFixFixture.hangul)

    override func setUp() {
        super.setUp()
        rules = LayoutFixRules(latin: LayoutFixFixture.latin, hangul: LayoutFixFixture.hangul)
    }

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

    private func special(_ keyCode: UInt16, flags: UInt64 = 0, _ characters: String = "") -> RawKey {
        RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: keyCode, rawFlags: flags), isRepeat: false, characters: characters)
    }

    private var space: RawKey { rawKey(" ", .en) }
    private var backspace: RawKey { special(0x33, "\u{7F}") }

    private func atWordEnd(_ keys: String, _ source: Source, earlier: EarlierClaim = .none,
                           before: [RawKey] = [], click: Bool = true,
                           modify: (Int, RawKey) -> RawKey = { $1 }) -> LayoutFixDecision {
        var state = TypingState()
        if click {
            _ = state.receive(RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0),
                                     isRepeat: false, characters: ""), secureInput: false)
        }
        for key in before { _ = state.receive(key, secureInput: false) }
        for (index, character) in keys.enumerated() {
            _ = state.receive(modify(index, rawKey(character, source)), secureInput: false)
        }
        return rules.decideAtWordEnd(LayoutToken(state.chunk.keys), anchored: state.chunk.anchored, earlier: earlier)
    }

    private func whileTyping(_ keys: String, _ source: Source, earlier: EarlierClaim = .none) -> LayoutFixDecision {
        var state = TypingState()
        _ = state.receive(RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0),
                                 isRepeat: false, characters: ""), secureInput: false)
        for character in keys { _ = state.receive(rawKey(character, source), secureInput: false) }
        return rules.decideWhileTyping(LayoutToken(state.chunk.keys), anchored: state.chunk.anchored, earlier: earlier)
    }

    private func show(_ decision: LayoutFixDecision) -> String {
        switch decision {
        case .keep(let reason): return "keep(\(reason))"
        case .change(let source, let text): return "change(\(source.rawValue), \(text))"
        }
    }

    private func check(_ name: String, _ got: LayoutFixDecision, _ want: LayoutFixDecision) {
        expect(got == want, "\(name): \(show(got))" + (got == want ? "" : "  WANT \(show(want))"))
    }

    private func bruteForce(_ text: String, _ language: TypedSource) -> [(keys: String, rank: Int)] {
        var result: [(String, Int)] = []
        for (index, line) in text.split(separator: "\n").enumerated() {
            let word = String(line)
            if language == .latin { result.append((word, index + 1)); continue }
            if let keys = HangulTwoSet.keySpace(ofHangul: word), HangulTwoSet.hangul(fromKeySpace: keys) == word {
                result.append((keys, index + 1))
            }
        }
        return result
    }

    private func checkLexicon(_ lexicon: Lexicon, _ text: String, _ language: TypedSource, _ name: String,
                              added: [(String, Int)] = [], addedWhileTyping: Bool = true,
                              pinnedWords: Int, pinnedLines: Int, pinnedPrefixes: Int) {
        let typingKeys = Set(bruteForce(text, language).filter { $0.rank <= thresholds.whileTypingMaxRank }.map(\.keys)
                             + (addedWhileTyping ? added.map(\.0) : []))
        var best: [String: Int] = [:]
        var all: [(keys: String, rank: Int)] = []
        for entry in bruteForce(text, language) + added {
            if let rank = best[entry.keys] {
                if entry.rank < rank { best[entry.keys] = entry.rank; all = all.map { $0.keys == entry.keys ? entry : $0 } }
            } else { best[entry.keys] = entry.rank; all.append(entry) }
        }
        XCTAssertEqual(lexicon.count, pinnedWords, "\(name) words kept (update this pin only with a measured reason)")
        XCTAssertEqual(text.split(separator: "\n").count, pinnedLines, "\(name) list lines (update this pin only with a measured reason)")
        XCTAssertEqual(all.count, pinnedWords, "\(name) brute-force words (update this pin only with a measured reason)")
        expect(all.count == lexicon.count, "\(name): \(lexicon.count) words kept of \(text.split(separator: "\n").count) lines, brute force keeps \(all.count)")
        var exactWrong = 0
        for entry in all where lexicon.rank(of: Array(entry.keys.utf8)) != entry.rank { exactWrong += 1 }
        XCTAssertEqual(exactWrong, 0, "\(name) rank mismatches (update this pin only with a measured reason)")
        expect(exactWrong == 0, "\(name): every word found at its own rank (\(exactWrong) wrong)")
        var prefixes = Set<String>()
        for (index, entry) in all.enumerated() where index % 97 == 0 {
            for length in 1...entry.keys.count { prefixes.insert(String(entry.keys.prefix(length))) }
            prefixes.insert(entry.keys + "q")
            prefixes.insert("Z" + entry.keys)
        }
        var byFirst: [Character: [(String, Int)]] = [:]
        for entry in all { byFirst[entry.keys.first!, default: []].append(entry) }
        var prefixWrong = 0
        for prefix in prefixes {
            let candidates = byFirst[prefix.first!] ?? []
            let any = candidates.contains { $0.0.hasPrefix(prefix) }
            let common = candidates.contains { $0.0.hasPrefix(prefix) && typingKeys.contains($0.0) }
            let bytes = Array(prefix.utf8)
            if lexicon.hasWord(startingWith: bytes) != any || lexicon.hasCommonWord(startingWith: bytes) != common { prefixWrong += 1 }
        }
        XCTAssertEqual(prefixes.count, pinnedPrefixes, "\(name) prefix lookups (update this pin only with a measured reason)")
        XCTAssertEqual(prefixWrong, 0, "\(name) prefix mismatches (update this pin only with a measured reason)")
        expect(prefixWrong == 0, "\(name): \(prefixes.count) prefix lookups equal a scan (\(prefixWrong) wrong)")
        expect(lexicon.rank(of: Array("zzzzqqq".utf8)) == nil && lexicon.rank(of: []) == nil, "\(name): unknown and empty keys are not words")
    }

    func testLexiconLookups() {
        let enText = LayoutFixFixture.enText
        let koText = LayoutFixFixture.koText
        let addedNames = LayoutFixRules.addedEnglishWords.flatMap(\.words)
        XCTAssertEqual(addedNames.count, 299, "added English names (update this pin only with a measured reason)")
        expect(Set(addedNames).count == addedNames.count
                   && addedNames.allSatisfy { $0.count >= 3 && $0.allSatisfy { ("a"..."z").contains($0) } }
                   && addedNames.allSatisfy { (latin.rank(of: Array($0.utf8)) ?? .max) <= LayoutFixRules.addedEnglishWordRank },
               "en: all \(addedNames.count) added names are list words at rank \(LayoutFixRules.addedEnglishWordRank) or better")
        let consonantsOnly = { (text: String) in text.unicodeScalars.allSatisfy { (0x3131...0x314E).contains($0.value) } }
        let filtered = addedNames.filter { name in
            let reading = HangulTwoSet.hangul(fromKeySpace: name)
            return consonantsOnly(reading) || (reading.count == 1 && reading.unicodeScalars.allSatisfy { (0xAC00...0xD7A3).contains($0.value) })
                || hangul.rank(of: Array(name.utf8)) != nil
        }
        expect(filtered.isEmpty, "en: no added name reads on 2-Set as consonants alone, one syllable or a Korean word (\(filtered))")
        checkLexicon(latin, enText, .latin, "en", added: addedNames.map { ($0, LayoutFixRules.addedEnglishWordRank) }, addedWhileTyping: false,
                     pinnedWords: 30243, pinnedLines: 30000, pinnedPrefixes: 2186)
        let addedKeys = LayoutFixRules.addedWords.flatMap(\.words).compactMap { HangulTwoSet.keySpace(ofHangul: $0) }
        XCTAssertEqual(addedKeys.count, 102, "added Korean words (update this pin only with a measured reason)")
        expect(addedKeys.count == LayoutFixRules.addedWords.flatMap(\.words).count
                   && Set(addedKeys).count == addedKeys.count
                   && addedKeys.allSatisfy { hangul.rank(of: Array($0.utf8)) == LayoutFixRules.addedWordRank }
                   && bruteForce(koText, .hangul2).allSatisfy { !addedKeys.contains($0.keys) },
               "ko: all \(addedKeys.count) added words are list words at rank \(LayoutFixRules.addedWordRank), none already in ko.txt")
        checkLexicon(hangul, koText, .hangul2, "ko", added: addedKeys.map { ($0, LayoutFixRules.addedWordRank) },
                     pinnedWords: 49415, pinnedLines: 49313, pinnedPrefixes: 3888)
        expect(HangulTwoSet.keySpace(ofHangul: "안녕") == "dkssud" && HangulTwoSet.keySpace(ofHangul: "빠") == "Qk"
                && HangulTwoSet.keySpace(ofHangul: "꺼줘") == "Rjwnj", "key space keeps Shift: 안녕 dkssud, 빠 Qk, 꺼줘 Rjwnj")
        expect(HangulTwoSet.hangul(fromKeySpace: "Dkssud") != "안녕" && HangulTwoSet.swappedLayout("Dkssud") == "안녕",
               "a capital outside the seven is not folded (swappedLayout folds it)")
        let shiftedWords = bruteForce(koText, .hangul2).filter { $0.keys.contains(where: \.isUppercase) }
        XCTAssertEqual(shiftedWords.count, 9311, "words with shifted jamo (update this pin only with a measured reason)")
        expect(!shiftedWords.isEmpty && shiftedWords.allSatisfy { hangul.rank(of: Array($0.keys.utf8)) == $0.rank
                && hangul.rank(of: Array($0.keys.lowercased().utf8)) != $0.rank },
               "\(shiftedWords.count) words with shifted jamo are found with their capitals and not as their plain twins")
    }


    func testWorkedExamples() {
        check("E1 dkssud, English, word end", atWordEnd("dkssud", .en), .change(to: .hangul2, text: "안녕"))
        check("E2 Dkssud, English", atWordEnd("Dkssud", .en), .keep(.n5))
        check("E3 RJwnj, English: C3 folds J, 꺼줘 by C5", atWordEnd("RJwnj", .en), .change(to: .hangul2, text: "꺼줘"))
        check("E3 RJwu, English: late Shift after ㄲ, 꺼져", atWordEnd("RJwu", .en), .change(to: .hangul2, text: "꺼져"))
        check("E4 www.naver.com, English", atWordEnd("www.naver.com", .en), .keep(.n3))
        check("E4 www.naver.com, Korean", atWordEnd("www.naver.com", .ko), .keep(.n3))
        check("E5 name@host.com", atWordEnd("name@host.com", .en), .keep(.n3))
        check("E6 hell, Korean, while typing", whileTyping("hell", .ko), .change(to: .latin, text: "hell"))
        check("E6 hello, Korean, word end (no hand-off)", atWordEnd("hello", .ko), .change(to: .latin, text: "hello"))
        check("E7 dkss, English, while typing", whileTyping("dkss", .en), .change(to: .hangul2, text: "안ㄴ"))
        check("E8 gith, Korean, while typing", whileTyping("gith", .ko), .keep(.m3))
        check("E8 github.com, Korean, word end", atWordEnd("github.com", .ko), .keep(.n3))
        check("E9 git with a trigger git, 3rd key", whileTyping("git", .ko, earlier: .mayStillClaim), .keep(.m1))
        check("E9 in ABC: rkf with a trigger rkf, 3rd key (M8 would change it)", whileTyping("rkf", .en, earlier: .mayStillClaim), .keep(.n11))
        check("E9 gith, 4th key, no trigger prefix", whileTyping("gith", .ko, earlier: .none), .keep(.m3))
        expect(hangul.rank(of: Array("Qk".utf8)) != nil || HangulTwoSet.hangul(fromKeySpace: "Qk") == "빠",
               "E10 Qk reads 빠 (in the list: \(hangul.rank(of: Array("Qk".utf8)).map(String.init) ?? "no"))")
    }

    func testNeverChangeRules() {
        check("N1 no click, no whitespace seen", atWordEnd("dkssud", .en, click: false), .keep(.n1))
        check("N1 anchored after a space", atWordEnd("dkssud", .en, before: [space], click: false), .change(to: .hangul2, text: "안녕"))
        check("N1 arrow key", atWordEnd("dkssud", .en, before: [special(0x7B)]), .keep(.n1))
        check("N1 command chord", atWordEnd("dkssud", .en, before: [special(0, flags: commandFlag, "a")]), .keep(.n1))
        check("N1 backspace on an empty chunk", atWordEnd("dkssud", .en, before: [backspace]), .keep(.n1))
        check("N1 backspace that empties the chunk stays anchored (D17)",
              atWordEnd("dkssud", .en, before: [rawKey("x", .en), backspace]), .change(to: .hangul2, text: "안녕"))
        check("N1 backspace inside an English-source word", atWordEnd("dkssud", .en, before: [rawKey("d", .en), rawKey("x", .en), backspace, backspace]),
              .change(to: .hangul2, text: "안녕"))
        check("N1 any backspace in the Korean source (D17)", atWordEnd("hello", .ko, before: [rawKey("h", .ko), backspace]), .keep(.n1))
        check("N1 secure input", { () -> LayoutFixDecision in
            var state = TypingState()
            _ = state.receive(space, secureInput: false)
            _ = state.receive(rawKey("a", .en), secureInput: true)
            for character in "dkssud" { _ = state.receive(rawKey(character, .en), secureInput: false) }
            return rules.decideAtWordEnd(LayoutToken(state.chunk.keys), anchored: state.chunk.anchored, earlier: .none)
        }(), .keep(.n1))
        check("N1 two sources in one word", { () -> LayoutFixDecision in
            var state = TypingState()
            _ = state.receive(space, secureInput: false)
            for character in "dks" { _ = state.receive(rawKey(character, .en), secureInput: false) }
            for character in "sud" { _ = state.receive(rawKey(character, .ko), secureInput: false) }
            return rules.decideAtWordEnd(LayoutToken(state.chunk.keys), anchored: state.chunk.anchored, earlier: .none)
        }(), .keep(.n1))
        check("N2 digit", atWordEnd("dkssud1", .en), .keep(.n2))
        check("N3 underscore", atWordEnd("dks_sud", .en), .keep(.n3))
        check("N3 inner hyphen", atWordEnd("dks-sud", .en), .keep(.n3))
        check("N4 all capitals", atWordEnd("DKSSUD", .en), .keep(.n4))
        check("C11 all shifted, Korean source", atWordEnd("USA", .ko), .change(to: .hangul2, text: "USA"))
        check("C11 PR on 2-Set", atWordEnd("PR", .ko), .change(to: .hangul2, text: "PR"))
        check("C11 keeps one key repeated (ㅖㅖ)", atWordEnd("PP", .ko), .keep(.n4))
        check("C11 keeps double consonants as chat (ㅃㅃ)", atWordEnd("QQ", .ko), .keep(.n4))
        check("C11 keeps double consonants as chat (ㄲㅆ)", atWordEnd("RT", .ko), .keep(.n4))
        check("C11 keeps a late Shift that composes (싸)", atWordEnd("TK", .ko), .keep(.n4))
        check("C11 keeps chat with a late Shift after ㅃ (ㅃㅇ)", atWordEnd("QD", .ko), .keep(.n4))
        check("C11 keeps a chat word typed with Shift (ㅎㅇ)", atWordEnd("GD", .ko), .keep(.n4))
        check("C11 keeps whole syllables no list holds (짞)", atWordEnd("WKR", .ko), .keep(.n4))
        check("C11 plain first key with Shift: capitals (CSS)", atWordEnd("CSS", .ko), .change(to: .hangul2, text: "CSS"))
        check("G3 ㅇㄷ is chat, not de", atWordEnd("de", .ko), .keep(.n6))
        check("C12 consonant chat on ABC beats a short English word (de is ㅇㄷ)", atWordEnd("de", .en), .change(to: .hangul2, text: "ㅇㄷ"))
        check("C12 ee on ABC is ㄷㄷ", atWordEnd("ee", .en), .change(to: .hangul2, text: "ㄷㄷ"))
        check("C12 keeps two keys that are no chat word (cd)", atWordEnd("cd", .en), .keep(.typedIsAWord))
        check("C12 keeps three keys (did)", atWordEnd("did", .en), .keep(.n6))
        check("C12 Shift repeated on a double consonant in ABC (QQ is ㅃㅃ)", atWordEnd("QQ", .en), .change(to: .hangul2, text: "ㅃㅃ"))
        check("C12 PP in ABC is ㅖㅖ", atWordEnd("PP", .en), .change(to: .hangul2, text: "ㅖㅖ"))
        check("C12 WWWW in ABC is ㅉㅉㅉㅉ", atWordEnd("WWWW", .en), .change(to: .hangul2, text: "ㅉㅉㅉㅉ"))
        check("C12 keeps five repeated (QQQQQ)", atWordEnd("QQQQQ", .en), .keep(.n4))
        check("C12 keeps a key without a jamo of its own repeated (AA)", atWordEnd("AA", .en), .keep(.n4))
        check("C12 keeps different capitals (ER)", atWordEnd("ER", .en), .keep(.n4))
        check("C12 keeps OO (ㅒㅒ is no chat)", atWordEnd("OO", .en), .keep(.n4))
        check("C12 a double consonant's Shift and a vowel in ABC (Tk is 싸)", atWordEnd("Tk", .en), .change(to: .hangul2, text: "싸"))
        check("C12 Qk is 빠", atWordEnd("Qk", .en), .change(to: .hangul2, text: "빠"))
        check("C12 keeps an English word (To)", atWordEnd("To", .en), .keep(.n10))
        check("C12 keeps a rare English word (Ty)", atWordEnd("Ty", .en), .keep(.n10))
        check("C12 keeps a command (Rm)", atWordEnd("Rm", .en), .keep(.n10))
        check("C12 keeps a plain first key (Dk)", atWordEnd("Dk", .en), .keep(.n5))
        check("C12 keeps a capital that is no double consonant's key (Ak)", atWordEnd("Ak", .en), .keep(.n5))
        check("C12 keeps a consonant after the capital (Tf, no syllable)", atWordEnd("Tf", .en), .keep(.n8))
        check("C8a push가 typed on 2-Set alone", atWordEnd("pushrk", .ko), .change(to: .hangul2, text: "push가"))
        check("N5 capital on a plain key", atWordEnd("dKssud", .en), .keep(.n5))
        check("N6 both known, short (did / 양)", atWordEnd("did", .en), .keep(.n6))
        check("N6 both known, short, Korean typed (go / 해)", atWordEnd("go", .ko), .keep(.n6))
        check("N7 both known, longer (work / 재가), English typed", atWordEnd("work", .en), .keep(.n7))
        check("N7 both known, longer (dork / 애가), Korean typed", atWordEnd("dork", .ko), .keep(.n7))
        check("N8 neither known", atWordEnd("qqqqzzx", .en), .keep(.n8))
        rules.learned = [LearnedKey(keys: "dkssud", source: .latin)]
        check("N9 learned at a word end", atWordEnd("dkssud", .en), .keep(.n9))
        check("N9 learned prefix while typing", whileTyping("dkss", .en), .keep(.n9))
        check("N9 learned in the other source does not count", atWordEnd("hello", .ko), .change(to: .latin, text: "hello"))
        rules.learned = []
        check("N10 one key", atWordEnd("r", .en), .keep(.n10))
        check("N11 a snippet has the word", atWordEnd("dkssud", .en, earlier: .claimed), .keep(.n11))
        check("N11 while typing, a trigger may still complete", whileTyping("dkss", .en, earlier: .mayStillClaim), .keep(.n11))
        check("N12 a key with Option", atWordEnd("dkssud", .en, modify: { index, key in
            index == 2 ? RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: optionFlag), isRepeat: false, characters: key.characters) : key
        }), .keep(.n12))
        check("N12 an autorepeat", atWordEnd("dkssud", .en, modify: { index, key in
            index == 3 ? RawKey(kind: .keyDown, origin: .physical, stroke: key.stroke, isRepeat: true, characters: key.characters) : key
        }), .keep(.n12))
    }

    func testChangeAtWordEnd() {
        check("C1 English typed in Korean", atWordEnd("please", .ko), .change(to: .latin, text: "please"))
        check("C1 capital kept in the English reading", atWordEnd("Hello", .ko), .change(to: .latin, text: "Hello"))
        check("C1 a known word with a particle (학교 + 에서)", atWordEnd("gkrrydptj", .en), .change(to: .hangul2, text: "학교에서"))
        check("C1 punctuation around the word is not judged", atWordEnd("\"dkssud!\"", .en), .change(to: .hangul2, text: "안녕"))
        check("N10 from the Latin source: two keys stay (rm, which is also 그)", atWordEnd("rm", .en), .keep(.n10))
        check("N10 from the Latin source: cp", atWordEnd("cp", .en), .keep(.n10))
        check("three keys from the Latin source change (dks, 안)", atWordEnd("dho", .en), .change(to: .hangul2, text: "왜"))
        check("two keys from the Korean source still change (me, typed ㅡㄷ)", atWordEnd("me", .ko), .change(to: .latin, text: "me"))
        check("technical word: sudo is not 녀애", atWordEnd("sudo", .en), .keep(.typedIsAWord))
        check("technical word typed in Korean is fixed (github)", atWordEnd("github", .ko), .change(to: .latin, text: "github"))
        check("C1 chat word ㅋㅋ", atWordEnd("zz", .en), .change(to: .hangul2, text: "ㅋㅋ"))
        check("C3 capital on a seven key is its jamo", atWordEnd("Qkffl", .en), .change(to: .hangul2, text: "빨리"))
        check("C3 late Shift after P is not forgiven", atWordEnd("PHsl", .en), .keep(.n5))
        check("C4 Korean reading with a stray jamo (안녕ㅋ)", atWordEnd("dkssudz", .en), .keep(.n8))
        check("C5 whole syllables that are no list word (안녀아)", atWordEnd("dkssudk", .en), .change(to: .hangul2, text: "안녀아"))
        check("C4 stray jamo typed in Korean, English known", atWordEnd("the", .ko), .change(to: .latin, text: "the"))
        check("typed is a word, the other is not", atWordEnd("keyboard", .en), .keep(.typedIsAWord))
        check("typed Korean word stays", atWordEnd("dkssud", .ko), .keep(.typedIsAWord))

        check("own word the list lacks: 뭐", atWordEnd("anj", .en), .change(to: .hangul2, text: "뭐"))
        check("a jamo-only chat word may be two keys (gg, ㅎㅎ)", atWordEnd("gg", .en), .change(to: .hangul2, text: "ㅎㅎ"))
        do {
            let saved = rules
            rules.thresholds.wholeSyllables = nil
            check("C5 off: an inflected form the list lacks (챙겨야겠다) is kept", atWordEnd("codrudirpTek", .en), .keep(.n8))
            rules = saved
        }
        do {
            let saved = rules
            check("C5 on: whole syllables, not an English word", atWordEnd("codrudirpTek", .en), .change(to: .hangul2, text: "챙겨야겠다"))
            check("C5 on: two syllables (짬뽕)", atWordEnd("WkaQhd", .en), .change(to: .hangul2, text: "짬뽕"))
            check("C5 on: one syllable is not enough (쾅 is no list word)", atWordEnd("zhkd", .en), .keep(.n8))
            check("C5 on: an English word stays", atWordEnd("keyboard", .en), .keep(.typedIsAWord))
            check("C5 on: letters that leave a stray jamo stay (xqzvtrp)", atWordEnd("xqzvtrp", .en), .keep(.n8))
            check("C5 on: not for the Korean source", atWordEnd("zzxq", .ko), .keep(.n8))
            rules = saved
        }
        check("C7 a name no list has (replit)", atWordEnd("replit", .ko), .change(to: .latin, text: "replit"))
        check("C7 a name no list has (imagemagick)", atWordEnd("imagemagick", .ko), .change(to: .latin, text: "imagemagick"))
        check("C7 a Korean slip stays (안녕ㅎ)", atWordEnd("dkssudg", .ko), .keep(.n8))
        check("C7 a doubled key stays (감사합ㄴ니다)", atWordEnd("rkatkgkqsslek", .ko), .keep(.n8))
        check("C7 a chat tail stays (웃겨ㅋㅋ)", atWordEnd("dntruzz", .ko), .keep(.n8))
        check("C7 jamo alone stay (ㅁㄴㅇㄹ)", atWordEnd("asdf", .ko), .keep(.n8))
        check("C7 only the Korean source (replit in ABC)", atWordEnd("replit", .en), .keep(.n8))
        check("C7 low score stays (xcbeautify, no list has it)", atWordEnd("xcbeautify", .ko), .keep(.n8))
        check("added name typed on 2-Set (herdr, ㅗㄷㄱㅇㄱ)", atWordEnd("herdr", .ko), .change(to: .latin, text: "herdr"))
        check("added name typed on 2-Set (ghostty, 홴ㅅ쇼)", atWordEnd("ghostty", .ko), .change(to: .latin, text: "ghostty"))
        check("added name typed on 2-Set (terraform, two consonants first)", atWordEnd("terraform", .ko), .change(to: .latin, text: "terraform"))
        check("added name typed on 2-Set (vercel)", atWordEnd("vercel", .ko), .change(to: .latin, text: "vercel"))
        check("added name typed on 2-Set (anthropic)", atWordEnd("anthropic", .ko), .change(to: .latin, text: "anthropic"))
        check("added name typed on 2-Set with whole syllables (cursor, 쳑낵, C6)", atWordEnd("cursor", .ko), .change(to: .latin, text: "cursor"))
        check("added name typed right stays (ghostty in ABC)", atWordEnd("ghostty", .en), .keep(.typedIsAWord))
        for korean in ["밈처럼", "밈치고", "ㅈㄱ뭐해", "ㄱㄷ야", "ㅁㄱ해요", "ㅁㄱ했어", "약두개", "채냐고", "무냐고", "여창", "캣대디"] {
            let keys = korean.flatMap { HangulTwoSet.keySpace(ofHangul: String($0)) ?? "" }
            let changed = (1...keys.count).contains { end in
                if case .change = whileTyping(String(keys.prefix(end)), .ko) { return true }
                return false
            }
            expect(!changed, "added names: \(korean) typed on 2-Set is not changed while typed")
        }
        check("C7 three jamo keys stay (ㅏㄱㄹ, a swap in 갈)", atWordEnd("krf", .ko), .keep(.n8))
        check("C7 under five keys stays (ㄷ구, a slip in 두)", atWordEnd("ern", .ko), .keep(.n8))
        check("C7 shorthand before a syllable stays (ㅇㄷ야)", atWordEnd("dedi", .ko), .keep(.n8))
        check("C7 shorthand before a syllable stays (ㅂㄱㅅㄷ요)", atWordEnd("qrtedy", .ko), .keep(.n8))
        check("C7 five keys are judged (socat)", atWordEnd("socat", .ko), .change(to: .latin, text: "socat"))
        for (keys, face) in [("ndhon", "ㅜ왜ㅜ"), ("behob", "ㅠ돼ㅠ"), ("brobb", "ㅠ개ㅠㅠ"), ("brebb", "ㅠㄱ듀ㅠ"), ("brdeb", "ㅠㄱㅇ듀"),
                             ("bbdad", "ㅠㅠㅇㅁㅇ"), ("mmsdt", "ㅡㅡㄴㅇㅅ"), ("brezz", "ㅠㄱㄷㅋㅋ"), ("brozz", "ㅠ갴ㅋ")] {
            check("C7 a face stays (\(face))", atWordEnd(keys, .ko), .keep(.n8))
        }
        do {
            let saved = rules
            rules.thresholds.keyScoreMargin = nil
            check("C7 off: replit is kept", atWordEnd("replit", .ko), .keep(.n8))
            rules = saved
        }

        do {
            let filler = (0..<40_000).map { index in String("abcdefghij".map { _ in "x" }) + String(index, radix: 26).map { Character(UnicodeScalar(UInt8(ascii: "a") + UInt8($0.hexDigitValue ?? Int($0.asciiValue! - 87))))  } }
            let english = (["work"] + filler).joined(separator: "\n")
            let koreanFiller = (0..<35_000).map { _ in "가" }   // duplicates of one word keep its best rank
            let korean = (koreanFiller + ["재가"]).joined(separator: "\n")
            let small = LayoutFixRules(latin: Lexicon.load(english, as: .latin, whileTypingMaxRank: 20_000)!,
                                       hangul: Lexicon.load(korean, as: .hangul2, whileTypingMaxRank: 20_000)!)
            let saved = rules
            rules = small
            check("C2 rare typed (재가 #35001), common other (work #1)", atWordEnd("work", .ko), .change(to: .latin, text: "work"))
            check("C2 the other way is not rare enough (work #1 typed)", atWordEnd("work", .en), .keep(.n7))
            rules = saved
        }
    }

    func testPhaseFourReview() {
        check("C6: a Korean word the list lacks whose keys are an English word stays (애교 / dory)", atWordEnd("dory", .ko), .keep(.n7))
        check("C6: 해소 / goth", atWordEnd("goth", .ko), .keep(.n7))
        check("C6: one syllable (교 / ry)", atWordEnd("ry", .ko), .keep(.n7))
        check("C6: a common English word that composes into a syllable still changes (the / 솓)", atWordEnd("the", .ko), .change(to: .latin, text: "the"))
        check("C6 does not cover a stray jamo: hello still changes", atWordEnd("hello", .ko), .change(to: .latin, text: "hello"))
        check("Option-backspace takes a word: the rest is not judged", atWordEnd("dkssud", .en, before: [rawKey("g", .en), rawKey("k", .en), special(0x33, flags: optionFlag, "\u{7F}")]), .keep(.n1))
        check("a dead key (Option, no character) unanchors", atWordEnd("dkssud", .en, before: [special(14, flags: optionFlag, "")]), .keep(.n1))
        check("the fast switch's key in the middle of a word: not judged", { () -> LayoutFixDecision in
            var gate = TypingGate()
            gate.reset()
            for character in "the" { _ = gate.receive(rawKey(character, .ko), secureInput: false, now: 0) }
            _ = gate.receive(special(80, flags: 0x800000, ""), secureInput: false, now: 0)
            return rules.decideAtWordEnd(LayoutToken(gate.state.chunk.keys), anchored: gate.state.chunk.anchored, earlier: .none)
        }(), .keep(.n1))
        check("the fast switch's pulse: not judged", { () -> LayoutFixDecision in
            var gate = TypingGate()
            gate.reset()
            for character in "the" { _ = gate.receive(rawKey(character, .ko), secureInput: false, now: 0) }
            _ = gate.receive(RawKey(kind: .keyDown, origin: .otherOwn, stroke: KeyStroke(keyCode: 80, rawFlags: 0), isRepeat: false, characters: ""), secureInput: false, now: 0)
            return rules.decideAtWordEnd(LayoutToken(gate.state.chunk.keys), anchored: gate.state.chunk.anchored, earlier: .none)
        }(), .keep(.n1))
        check("the system's notice of a source change: not judged", { () -> LayoutFixDecision in
            var gate = TypingGate()
            gate.reset()
            for character in "the" { _ = gate.receive(rawKey(character, .ko), secureInput: false, now: 0) }
            gate.sourceDidChange()
            return rules.decideAtWordEnd(LayoutToken(gate.state.chunk.keys), anchored: gate.state.chunk.anchored, earlier: .none)
        }(), .keep(.n1))
        check("Caps Lock or Globe (sourceMayChange): not judged", { () -> LayoutFixDecision in
            var gate = TypingGate()
            gate.reset()
            for character in "the" { _ = gate.receive(rawKey(character, .ko), secureInput: false, now: 0) }
            _ = gate.sourceMayChange(now: 0)
            return rules.decideAtWordEnd(LayoutToken(gate.state.chunk.keys), anchored: gate.state.chunk.anchored, earlier: .none)
        }(), .keep(.n1))
        check("the word after the switch and a space is judged again", { () -> LayoutFixDecision in
            var gate = TypingGate()
            gate.reset()
            gate.sourceDidChange()
            _ = gate.receive(rawKey(" ", .en), secureInput: false, now: 0)
            for character in "dkssud" { _ = gate.receive(rawKey(character, .en), secureInput: false, now: 0) }
            return rules.decideAtWordEnd(LayoutToken(gate.state.chunk.keys), anchored: gate.state.chunk.anchored, earlier: .none)
        }(), .change(to: .hangul2, text: "안녕"))
    }

    func testChangeWhileTyping() {
        check("M1 two keys", whileTyping("dk", .en), .keep(.m1))
        check("M1 two keys, Korean source (is)", whileTyping("is", .ko), .keep(.m1))

        check("M8 qkq is 밥, a list word with a final", whileTyping("qkq", .en), .change(to: .hangul2, text: "밥"))
        check("M8 cor: core keeps the English reading alive", whileTyping("cor", .en), .keep(.m2))
        check("M8 rkf is 갈", whileTyping("rkf", .en), .change(to: .hangul2, text: "갈"))
        check("M8 dks is 안 (안녕 at key 3)", whileTyping("dks", .en), .change(to: .hangul2, text: "안"))
        check("M8 rbf is 귤 (an added word, 7.14)", whileTyping("rbf", .en), .change(to: .hangul2, text: "귤"))
        check("M8 rbfdl: 귤이 at its end", atWordEnd("rbfdl", .en), .change(to: .hangul2, text: "귤이"))
        check("M8 doq is 앱 (added)", whileTyping("doq", .en), .change(to: .hangul2, text: "앱"))
        check("7.14 gjf is 헐 at its end (added)", atWordEnd("gjf", .en), .change(to: .hangul2, text: "헐"))
        check("7.14 dkdlvhs is 아이폰 at its end (added)", atWordEnd("dkdlvhs", .en), .change(to: .hangul2, text: "아이폰"))
        check("7.14 냉ㅁ typed on 2-Set stays at key 4: the added 냉면 keeps it alive", whileTyping("soda", .ko), .keep(.m2))
        check("M8 gps: 헨 only starts 헨리", whileTyping("gps", .en), .keep(.m8))
        check("M8 rka: 감 is rarer than 5,000", whileTyping("rka", .en), .keep(.m8))
        check("M8 dhk: 와 (rank 172) has no final", whileTyping("dhk", .en), .keep(.m8))
        check("M8 dog: the typed reading is alive", whileTyping("dog", .en), .keep(.m2))
        check("M8c the on 2-Set: 솓 opens with a syllable, waits for key 4", whileTyping("the", .ko), .keep(.m1))
        check("M8c sta on 2-Set (ㄴㅅㅁ): stay starts so", whileTyping("sta", .ko), .change(to: .latin, text: "sta"))
        check("M8c get on 2-Set (ㅎㄷㅅ)", whileTyping("get", .ko), .change(to: .latin, text: "get"))
        check("M8c was on 2-Set (ㅈㅁㄴ)", whileTyping("was", .ko), .change(to: .latin, text: "was"))
        check("M8c you on 2-Set (ㅛㅐㅕ)", whileTyping("you", .ko), .change(to: .latin, text: "you"))
        check("M8c but on 2-Set (ㅠㅕㅅ)", whileTyping("but", .ko), .change(to: .latin, text: "but"))
        check("M8c Sta on 2-Set: a capital first key, last key without Shift", whileTyping("Sta", .ko), .change(to: .latin, text: "Sta"))
        check("M8c gee on 2-Set is ㅎㄷㄷ, typed on purpose", whileTyping("gee", .ko), .keep(.m1))
        check("M8c see on 2-Set (ㄴㄷㄷ): ends with the chat word ㄷㄷ", whileTyping("see", .ko), .keep(.m1))
        check("M8c dea on 2-Set (ㅇㄷㅁ): opens with the chat word ㅇㄷ", whileTyping("dea", .ko), .keep(.m1))
        check("M8c dad on 2-Set is ㅇㅁㅇ, a face", whileTyping("dad", .ko), .keep(.m1))
        check("M8c eve on 2-Set (ㄷㅍㄷ): ends as it starts", whileTyping("eve", .ko), .keep(.m1))
        check("M8c bad on 2-Set (ㅠㅁㅇ): a tear face", whileTyping("bad", .ko), .keep(.m1))
        check("M8c wat on 2-Set (ㅈㅁㅅ): 점심 with ㅓ dropped, a Korean slip", whileTyping("wat", .ko), .keep(.m1))
        check("M8c hel on 2-Set (ㅗ디): 되 with two keys swapped, a Korean slip", whileTyping("hel", .ko), .keep(.m1))
        check("M8c her on 2-Set (ㅗㄷㄱ): a Korean slip", whileTyping("her", .ko), .keep(.m1))
        check("M8c fur on 2-Set (력): a whole syllable stays", whileTyping("fur", .ko), .keep(.m1))
        check("M8c sma on 2-Set (늠 of 늠름, review B1): stays", whileTyping("sma", .ko), .keep(.m1))
        check("M8c Wis on 2-Set (쨘, review B1): stays", whileTyping("Wis", .ko), .keep(.m1))
        check("M8c Tod on 2-Set (쌩 of 쌩쌩, review B1): stays", whileTyping("Tod", .ko), .keep(.m1))
        check("M8c tooo on 2-Set (새ㅐ): opens with a syllable", whileTyping("too", .ko), .keep(.m1))
        check("M8c bbb on 2-Set (ㅠㅠㅠ): no English word starts so, stays", whileTyping("bbb", .ko), .keep(.m1))
        check("M8c bat on 2-Set (ㅠㅁㅅ): a tear face", whileTyping("bat", .ko), .keep(.m1))
        check("M8c eri on 2-Set (ㄷ갸): no English word of rank 1,000 starts so", whileTyping("eri", .ko), .keep(.m1))
        check("M8c sta after an earlier claim", whileTyping("sta", .ko, earlier: .mayStillClaim), .keep(.n11))
        check("M2 typed reading still alive", whileTyping("hell", .en), .keep(.m2))
        check("M3 other reading has no common word", whileTyping("qqqq", .en), .keep(.m3))
        check("M4 digit", whileTyping("dks1", .en), .keep(.n2))
        check("M7 deciding key with Shift", whileTyping("dksS", .en), .keep(.n5))
        check("M7 deciding key with Shift, seven key", whileTyping("dkssudgktpT", .en), .keep(.m7))
    }

    func testGateSnippetOrdering() {
        do {
            func snippet(_ trigger: String) -> TextSnippet {
                var s = TextSnippet(); s.trigger = trigger; s.replacement = "R"; s.expansion = .afterDelimiter; return s
            }
            func plan(_ keys: String, _ source: Source, frontApp: String? = "com.example.editor", ignored: Set<String> = [],
                      launcher: String? = nil, snippets: [TextSnippet] = []) -> ReplacementPlan? {
                var gate = TypingGate()
                gate.layoutFix = LayoutFixConsumer(config: .init(rules: rules, ignoredApps: ignored))
                if !snippets.isEmpty { gate.snippets = SnippetConsumer(config: .init(snippets)) }
                gate.frontApp = frontApp
                gate.launcher = launcher
                gate.reset()
                for character in keys {
                    if gate.receive(rawKey(character, source), secureInput: false, now: 0).start != nil { return nil }
                }
                return gate.receive(rawKey(" ", source), secureInput: false, now: 0).start?.plan
            }
            let spaceStroke = rawKey(" ", .en).stroke
            expect(plan("dkssud", .en) == ReplacementPlan(steps: [.expectWordStart("dkssud"), .backspaces(6, completionCheck: "dkssud"), .text("안녕"), .key(spaceStroke), .handOff(.hangul2)]),
                   "a wrong-layout word at a space claims a plan: 6 backspaces, 안녕, the space, the hand-off")
            expect(plan("hello", .ko) == ReplacementPlan(steps: [.expectWordStart("ㅗ디ㅣㅐ"), .backspaces(4, completionCheck: nil), .text("hello"), .key(spaceStroke), .handOff(.latin)]),
                   "the other direction: the composed count, hello, the space, the hand-off")
            expect(plan("keyboard", .en) == nil, "a word that is right passes with no plan")
            expect(plan("dkssud", .en, ignored: ["com.example.editor"]) == nil, "nothing in an app the person excluded")
            let spotlight = "com.apple.Spotlight"
            expect(plan("dkssud", .en, ignored: ["com.example.editor"], launcher: spotlight) != nil,
                   "P01: the app behind Spotlight's panel is excluded, the panel is not: the word there is fixed")
            expect(plan("dkssud", .en, ignored: [spotlight], launcher: spotlight) == nil, "P01: Spotlight alone can be excluded")
            expect(plan("dkssud", .en, ignored: [spotlight]) != nil, "P01: Spotlight excluded, the app in front is not")
            expect(plan("dkssud", .en, frontApp: nil) != nil, "an unknown front app does not stop it")
            if let taken = plan("dkssud", .en, snippets: [snippet("dkssud")]) {
                if case .snippet? = taken.steps.first { expect(true, "N11: a snippet trigger that is also a wrong-layout word expands, and is not fixed") }
                else { expect(false, "N11: the snippet should have had the word, got \(taken)") }
            } else { expect(false, "N11: the snippet did not claim") }
            expect(plan("dkssud", .en, snippets: [snippet("zz")]) != nil, "another trigger does not stop the fix")

            func planAfter(_ before: [RawKey], _ keys: String, _ source: Source) -> PlanStep? {
                var gate = TypingGate()
                gate.layoutFix = LayoutFixConsumer(config: .init(rules: rules, ignoredApps: []))
                gate.frontApp = "com.example.editor"
                gate.reset()
                for raw in before { _ = gate.receive(raw, secureInput: false, now: 0) }
                for character in keys { _ = gate.receive(rawKey(character, source), secureInput: false, now: 0) }
                return gate.receive(rawKey(" ", source), secureInput: false, now: 0).start?.plan.steps.first
            }
            let commandA = special(0, flags: commandFlag, "a")
            expect(planAfter([space], "dkssud", .en) == .expect("dkssud"), "7.10: a word with a seen start keeps the plain check")
            expect(planAfter([], "dkssud", .en) == .expectWordStart("dkssud"), "D2: the first word after an app change: checked from its start")
            expect(planAfter([RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false,
                                     characters: "")], "dkssud", .en) == .expectWordStart("dkssud"),
                   "D2: the first word after a click: checked from its start")
            expect(planAfter([space], "dl dkssud", .en) == .expect("dl dkssud"), "C10: the word before after a seen space, the plain check")
            expect(planAfter([], "dl dkssud", .en) == .expectWordStart("dl dkssud"),
                   "D2: C10's word before was the first after an app change: both checked from its start")
            expect(planAfter([commandA], "dkssud", .en) == .expectWordStart("dkssud"), "7.10: Command-A, then the word: checked from its start")
            expect(planAfter([special(0x31, flags: commandFlag, " ")], "dkssud", .en) == .expectWordStart("dkssud"),
                   "P01-4: Command-Space opens Spotlight, the first word there: checked from its start")
            expect(planAfter([special(0x31, flags: commandFlag | optionFlag, " ")], "dkssud", .en) == nil,
                   "Option-Command-Space is another command: no plan")
            expect(planAfter([backspace], "dkssud", .en) == .expectWordStart("dkssud"), "7.10: a backspace past the start")
            expect(planAfter([rawKey("x", .en), special(0x33, flags: optionFlag, "\u{7F}")], "dkssud", .en) == .expectWordStart("dkssud"),
                   "7.10: Option-Backspace")
            expect(planAfter([rawKey("h", .ko), backspace], "hello", .ko) == .expectWordStart("\u{3157}\u{b514}\u{3163}\u{3150}"),
                   "7.10: Korean source, a backspace inside the word: the composed word from its start")
            expect(planAfter([commandA], "\"dkssud", .en) == .expectWordStart("\"dkssud"), "7.10: punctuation in front is part of the check")
            expect(planAfter([special(0x7B)], "dkssud", .en) == nil, "7.10: an arrow key moves away, no plan")
            expect(planAfter([special(0x7B), backspace], "dkssud", .en) == nil, "7.10: a backspace after an arrow key does not start judging again")
            expect(planAfter([special(9, flags: commandFlag, "v"), backspace], "dkssud", .en) == nil,
                   "7.10: a backspace after a paste does not start judging again")
            expect(planAfter([commandA, backspace], "dkssud", .en) == .expectWordStart("dkssud"), "7.10: Command-A, Delete, then the word")
            expect(planAfter([special(9, flags: commandFlag, "v")], "dkssud", .en) == nil, "7.10: another command (paste) moves away, no plan")
            expect(planAfter([special(0, flags: commandFlag | 1 << 17, "A")], "dkssud", .en) == nil, "7.10: Shift-Command-A is not select-all")
            expect(planAfter([commandA, rawKey("d", .en), rawKey("k", .ko)], "", .en) == nil, "7.10: two sources since the edit, not judged")
        }
    }

    func testWordStart() {
        for (word, read, atStart, want) in [
            ("dkssud", " dkssud", false, true), ("dkssud", "dkssud", true, true), ("dkssud", "\ndkssud", false, true),
            ("dkssud", "\u{A0}dkssud", false, true), ("dkssud", "\u{FEFF}dkssud", false, true), ("dkssud", "\u{200B}dkssud", false, true),
            ("dkssud", "xdkssud", false, false), ("dkssud", "-dkssud", false, false), ("dkssud", "@dkssud", false, false),
            ("dkssud", " dkssux", false, false), ("dkssud", "dkssud", false, false), ("dkssud", "  dkssud", false, false),
            ("\u{c19f}", " \u{c19f}", false, true), ("\u{c19f}", "\u{c548}\u{c19f}", false, false),
            ("dkssud", String(utf16CodeUnits: [0xDE00] + Array("dkssud".utf16), count: 7), false, false),
        ] {
            expect(LayoutFixPlanner.showsWordStart(word, read: read, atFieldStart: atStart) == want,
                   "word start: \(word.debugDescription) in \(read.debugDescription)\(atStart ? " at the field start" : ""): \(want)")
        }
    }

    func testReportedCases() {
        check("reported: rkatkgkqslek in ABC is 감사합니다", atWordEnd("rkatkgkqslek", .en), .change(to: .hangul2, text: "감사합니다"))
        check("reported: dkssudgktpdy in ABC is 안녕하세요", atWordEnd("dkssudgktpdy", .en), .change(to: .hangul2, text: "안녕하세요"))
        check("reported: the in 2-Set (솓) is the", atWordEnd("the", .ko), .change(to: .latin, text: "the"))
        check("reported: carry-in has an inner hyphen, no word for the tool", atWordEnd("carry-in", .ko), .keep(.n3))
        do {
            func skip(_ keys: String, _ source: Source, ignored: Set<String> = [], click: Bool = true) -> [LayoutFixSkip] {
                var state = TypingState()
                state.layoutFix = LayoutFixConsumer(config: .init(rules: rules, ignoredApps: ignored))
                state.frontApp = "com.example.editor"
                if click { state.reset() }
                for character in keys { _ = state.receive(rawKey(character, source), secureInput: false) }
                _ = state.receive(rawKey(" ", source), secureInput: false)
                let skips = state.takeSkips()
                expect(state.takeSkips().isEmpty, "skip log: taken once (\(keys))")
                return skips
            }
            expect(skip("dkssud", .en) == [], "skip log: a change logs no skip")
            expect(skip("keyboard", .en) == [.rule(.typedIsAWord)], "skip log: a right word logs its rule")
            expect(skip("dkssud", .en, click: false) == [.rule(.n1)], "skip log: a word with no known start logs N1")
            expect(skip("dkssud", .en, ignored: ["com.example.editor"]) == [.ignoredApp], "skip log: an excluded app")
            expect(skip("carry-in", .ko) == [.rule(.n3)], "skip log: carry-in logs N3")
            var state = TypingState()
            state.layoutFix = LayoutFixConsumer(config: .init(rules: rules, ignoredApps: []))
            state.reset()
            for _ in 0..<20 { _ = state.receive(rawKey(" ", .en), secureInput: false) }
            expect(state.takeSkips().isEmpty, "skip log: spaces that end no word log nothing")
            for _ in 0..<20 { for character in "ab " { _ = state.receive(rawKey(character, .en), secureInput: false) } }
            expect(state.takeSkips().count == 8, "skip log: at most eight wait for the tap")
            _ = state.receive(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 9, rawFlags: commandFlag),
                                     isRepeat: false, characters: "v"), secureInput: false)
            _ = state.receive(rawKey(" ", .en), secureInput: false)
            expect(state.takeSkips() == [.rule(.n1)], "skip log: a space after a command still logs N1 (start unknown)")
            _ = state.receive(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: commandFlag),
                                     isRepeat: false, characters: "a"), secureInput: false)
            _ = state.receive(rawKey(" ", .en), secureInput: false)
            expect(state.takeSkips().isEmpty, "skip log: a space right after Command-A ends no word (7.10)")
        }
    }

    func testWhileTypingReducer() {
        rules.thresholds.shortKeysWhileTyping = nil // 4th-key fixtures; M8 is checked after this is put back
        do {
            func midWord(_ keys: String, _ source: Source, whileTyping: Bool = true, before: [RawKey] = [], click: Bool = true,
                         ignored: Set<String> = [], snippets: [TextSnippet] = []) -> (at: Int, plan: ReplacementPlan)? {
                var state = TypingState()
                state.layoutFix = LayoutFixConsumer(config: .init(rules: rules, ignoredApps: ignored, whileTyping: whileTyping))
                if !snippets.isEmpty { state.snippets = SnippetConsumer(config: .init(snippets)) }
                state.frontApp = "com.example.editor"
                if click { state.reset() }
                for key in before { _ = state.receive(key, secureInput: false) }
                for (index, character) in keys.enumerated() {
                    if let plan = state.receive(rawKey(character, source), secureInput: false).plan { return (index + 1, plan) }
                }
                return nil
            }
            expect(midWord("dkssud", .en, whileTyping: false) == nil, "3.4 off by default: no claim while typing")
            if let found = midWord("dkssud", .en) {
                let step = found.plan.midWord
                expect(found.at == 4 && found.plan.steps == [.expectWordStart("dks"), .backspaces(3, completionCheck: "dks")]
                           && step?.target == .hangul2 && step?.typedIn == .latin && step?.keys.count == 4
                           && step?.original == "dkss" && step?.interrupted == "\u{c548}\u{3134}" && step?.needsHandOff == true,
                       "E7 dkss (ABC): claimed at the 4th key, checked from its start, 3 backspaces, keys sent again in 2-Set: \(found.at) \(found.plan)")
            } else { expect(false, "E7 dkss (ABC): no claim while typing") }
            if let found = midWord("hello", .ko) {
                let step = found.plan.midWord
                expect(found.at == 4 && found.plan.steps == [.expectWordStart("\u{3157}\u{b514}"), .backspaces(3, completionCheck: nil)]
                           && step?.target == .latin && step?.typedIn == .hangul2 && step?.original == "\u{3157}\u{b514}\u{3163}"
                           && step?.interrupted == "hell",
                       "E6 hell (2-Set): claimed at the 4th key, the composed count: \(found.at) \(found.plan)")
            } else { expect(false, "E6 hell (2-Set): no claim while typing") }
            for (word, source, target) in [("dkssudgktpdy", Source.en, TypedSource.hangul2), ("rkatkgkqslek", .en, .hangul2),
                                           ("ghldml", .en, .hangul2), ("hello", .ko, .latin), ("github", .ko, .latin),
                                           ("please", .ko, .latin), ("the", .ko, .latin)] {
                let found = midWord(word, source)
                if let pin = ["dkssudgktpdy": (4, "안ㄴ"), "rkatkgkqslek": (4, "감ㅅ"), "ghldml": (4, "횡"), "hello": (4, "hell"), "github": (6, "github"), "please": (4, "plea")][word] {
            XCTAssertEqual(found?.at, pin.0, "O1/O2 \(word) flip key (update this pin only with a measured reason)")
            XCTAssertEqual(found?.plan.midWord?.interrupted, pin.1, "O1/O2 \(word) interrupted (update this pin only with a measured reason)")
        } else {
            XCTAssertNil(found, "O1/O2 \(word) no flip (update this pin only with a measured reason)")
        }
                if let found { expect(found.plan.midWord?.target == target, "O1/O2 \(word): flips toward \(target)") }
            }
            expect(midWord("dkssudgktpdy", .en) != nil && midWord("rkatkgkqslek", .en) != nil && midWord("hello", .ko) != nil,
                   "O1/O2: dkssudgktpdy, rkatkgkqslek and hello flip while typed")
            expect(midWord("the", .ko) == nil, "M1: the (three keys) never flips while typed; its word end does")
            expect(midWord("dkssud", .en, click: false) == nil, "N1: no known start, no claim while typing")
            expect(midWord("dkssud", .en, ignored: ["com.example.editor"]) == nil, "an excluded app: no claim while typing")
            do {
                var s = TextSnippet(); s.trigger = "dkssud"; s.replacement = "R"; s.expansion = .afterDelimiter
                expect(midWord("dkssud", .en, snippets: [s]) == nil, "N11: a trigger the word may still complete keeps it")
                s.trigger = "dkssx"
                expect(midWord("dkssud", .en, snippets: [s])?.at == 5, "N11: once the word leaves the trigger (dkssu), it may flip")
                s.trigger = "zz"
                expect(midWord("dkssud", .en, snippets: [s]) != nil, "N11: another trigger does not")
            }
            let commandA = special(0, flags: commandFlag, "a")
            expect(midWord("dkssud", .en, before: [commandA])?.plan.steps.first == .expectWordStart("dks"),
                   "7.10: after Command-A the word so far is checked from its start")
            expect(midWord("\"dkssud", .en)?.plan.steps.first == .expectWordStart("\"dks"), "punctuation in front is part of the check")
            expect(midWord("dks.sud", .en) == nil, "N3: an inner period, no claim")
            rules.learned = [LearnedKey(keys: "dkssud", source: .latin)]
            expect(midWord("dkssud", .en) == nil, "N9: a learned word's prefix is not changed while typing")
            rules.learned = []
            for word in ["rmdir", "sudo", "grep", "chmod", "mkdir", "curl", "wget", "kubectl", "docker", "github", "xcode", "figma",
                         "cursor", "localhost", "homebrew", "kakaotalk", "naver", "youtube", "stdout", "kwargs"] {
                expect(midWord(word, .en) == nil, "M2: \(word) typed in ABC does not flip while typed")
            }

            func gate(_ keys: String) -> (gate: TypingGate, claim: ClaimedPlan?) {
                var gate = TypingGate()
                gate.layoutFix = LayoutFixConsumer(config: .init(rules: rules, ignoredApps: [], whileTyping: true))
                gate.frontApp = "com.example.editor"
                gate.reset()
                var claim: ClaimedPlan?
                for character in keys { if let start = gate.receive(rawKey(character, .en), secureInput: false, now: 0).start { claim = start } }
                return (gate, claim)
            }
            do {
                var (g, claim) = gate("dkss")
                _ = g.begin(claim!.id)
                _ = g.submit(claim!.id, [], last: true, abandoned: true)
                let kick = g.kick(secureInput: false, now: 0)
                expect(kick.commands == [.sendOn(1)] && g.state.chunk.midWord == .tried, "no hand-off: the claim gives its key back, the word is marked tried")
                var again: ClaimedPlan?
                for character in "ud" { again = g.receive(rawKey(character, .en), secureInput: false, now: 0).start ?? again }
                expect(again == nil, "M6: a tried word is not tried again while typed")
                let end = g.receive(rawKey(" ", .en), secureInput: false, now: 0).start
                expect(end?.plan.steps.first == .expectWordStart("dkssud"), "a tried word is still judged at its end, from its start (D2)")
            }
            do {
                var (g, claim) = gate("dkss")
                _ = g.begin(claim!.id)
                _ = g.submit(claim!.id, [.key(KeyStroke(keyCode: 0x33, rawFlags: 0))], last: false)
                _ = g.kick(secureInput: false, now: 0)
                _ = g.submit(claim!.id, [], last: true, midWord: .keys(.hangul2))
                _ = g.kick(secureInput: false, now: 0)
                expect(g.state.chunk.midWord == .changed && g.state.chunk.keys.map(\.typed).joined() == "\u{3147}\u{314f}\u{3134}\u{3134}",
                       "after the keys went out in 2-Set the chunk reads them as jamo: \(g.state.chunk.keys.map(\.typed).joined())")
                for character in "ud" { _ = g.receive(rawKey(character, .ko), secureInput: false, now: 0) }
                let end = g.receive(rawKey(" ", .ko), secureInput: false, now: 0)
                expect(end.start == nil && g.takeSkips() == [.rule(.m6)], "M6: a word changed while typed is not judged at its end")
            }
            do {
                // The keys of dkss went out again in 2-Set; `noticed`: macOS said so.
                func landed(noticed: Bool) -> TypingGate {
                    var (g, claim) = gate("dkss")
                    _ = g.begin(claim!.id)
                    _ = g.submit(claim!.id, [.key(KeyStroke(keyCode: 0x33, rawFlags: 0))], last: false)
                    _ = g.kick(secureInput: false, now: 0)
                    _ = g.submit(claim!.id, [], last: true, midWord: .keys(.hangul2))
                    _ = g.kick(secureInput: false, now: 0)
                    if noticed { g.sourceDidChange(to: .hangul2) }
                    return g
                }
                // A with Caps Lock: 2-Set types the capital.
                let capsA = RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 1 << 16), isRepeat: false,
                                   characters: "A")
                var g = landed(noticed: true)
                expect(g.state.readingStamped(capsA) != capsA, "P5: after the notice, keys still read in the landed source")
                _ = g.receive(space, secureInput: false, now: 0)
                expect(g.state.readingStamped(capsA) != capsA, "P5: a word's end keeps the landed source")
                g.reset()
                expect(g.state.readingStamped(capsA) == capsA, "an app change after the notice: Caps Lock's capital is read as typed")
                var clicked = landed(noticed: true)
                _ = clicked.receive(RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false,
                                           characters: ""), secureInput: false, now: 0)
                expect(clicked.state.readingStamped(capsA) == capsA, "a click after the notice: the same")
                var released = landed(noticed: true)
                _ = released.release()
                expect(released.state.readingStamped(capsA) == capsA, "the tap stopped looking after the notice: the same")
                var owed = landed(noticed: false)
                owed.reset()
                expect(owed.state.readingStamped(capsA) != capsA, "an app change while the notice is owed: still the landed source (P5)")
            }
            do {
                var (g, claim) = gate("dkss")
                _ = g.begin(claim!.id)
                _ = g.submit(claim!.id, [.key(KeyStroke(keyCode: 0x33, rawFlags: 0))], last: false)
                _ = g.kick(secureInput: false, now: 0)
                _ = g.submit(claim!.id, [], last: true, midWord: .keys(.hangul2))
                _ = g.kick(secureInput: false, now: 0)
                expect(g.takeChanges() == 1 && g.takeChanges() == 0, "D5: a change while typing counts once")
                var (quiet, quietClaim) = gate("dkss")
                _ = quiet.begin(quietClaim!.id)
                _ = quiet.submit(quietClaim!.id, [], last: true, abandoned: true)
                _ = quiet.kick(secureInput: false, now: 0)
                expect(quiet.takeChanges() == 0, "D5: a change that put nothing out is not counted")
            }

            rules.thresholds.shortKeysWhileTyping = LayoutFixThresholds().shortKeysWhileTyping
            if let found = midWord("dkssud", .en) {
                let step = found.plan.midWord
                expect(found.at == 3 && found.plan.steps == [.expectWordStart("dk"), .backspaces(2, completionCheck: "dk")]
                           && step?.target == .hangul2 && step?.keys.count == 3 && step?.original == "dks" && step?.interrupted == "\u{c548}",
                       "M8 dks (ABC): claimed at the 3rd key, 2 backspaces, keys sent again in 2-Set: \(found.at) \(found.plan)")
            } else { expect(false, "M8 dks (ABC): no claim while typing") }
            expect(midWord("hello", .ko)?.at == 4, "M8c: hello is claimed at its 4th key (hel is a Korean slip of 되)")
            if let found = midWord("stay", .ko) {
                expect(found.at == 3 && found.plan.midWord?.target == .latin && found.plan.midWord?.keys.count == 3,
                       "M8c stay (2-Set): claimed at the 3rd key, keys sent again in ABC: \(found.at) \(found.plan)")
            } else { expect(false, "M8c stay (2-Set): no claim while typing") }
            expect(midWord("qkqdmf", .en).map { $0.at == 3 && $0.plan.midWord?.interrupted == "\u{bc25}" } == true,
                   "M8 qkqdmf (밥을): claimed at the 3rd key as 밥")
            expect(midWord("rbfdl", .en).map { $0.at == 3 && $0.plan.midWord?.interrupted == "\u{ade4}" } == true,
                   "M8 rbfdl (귤이): claimed at the 3rd key as 귤 (7.14)")
            expect(midWord("gpsd", .en)?.at != 3, "M8 gps is no claim at the 3rd key")
            expect(midWord("gee", .ko) == nil, "M8 ㅎㄷㄷ typed on 2-Set is left alone while typed")
            expect(gate("dks").claim?.plan.midWord?.interrupted == "\u{c548}", "M8 through the gate: dks claims at the 3rd key as 안")
            var roundTrips = 0
        var mismatches: [String] = []
            for letter in "abcdefghijklmnopqrstuvwxyzQWERTOPHJK" {
                let key = TypedKey(stroke: KeyStroke(keyCode: 0, rawFlags: letter.isUppercase ? shiftFlag : 0), isRepeat: false, typed: String(letter))
                let jamo = key.reading(in: .hangul2)
                if HangulTwoSet.isJamo(jamo.typed.first!), jamo.reading(in: .latin) == key, key.reading(in: .latin) == key,
                   jamo.reading(in: .hangul2) == jamo { roundTrips += 1 } else { mismatches.append("\(letter)->\(jamo.typed)") }
            }
            expect(roundTrips == 36 && mismatches.isEmpty, "every letter key reads as its jamo and back, Shift kept, each source idempotent (\(roundTrips) of 36)\(mismatches.isEmpty ? "" : " \(mismatches)")")
        XCTAssertEqual(roundTrips, 36, "roundTrips (update this pin only with a measured reason)")
            let comma = TypedKey(stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false, typed: ",")
            expect(comma.reading(in: .hangul2) == comma && comma.reading(in: .latin) == comma, "punctuation reads the same in both")
            func typed(_ text: String, _ source: Source) -> [TypedKey] {
                text.map { character in
                    let raw = rawKey(character, source)
                    return TypedKey(stroke: raw.stroke, isRepeat: false, typed: raw.characters)
                }
            }
            expect(LayoutFixPlanner.render(typed("dkssud", .en), in: .hangul2) == "\u{c548}\u{b155}"
                       && LayoutFixPlanner.render(typed("hello", .ko), in: .latin) == "hello"
                       && LayoutFixPlanner.render(typed("the", .ko), in: .hangul2) == "\u{c193}"
                       && LayoutFixPlanner.render(typed("Qkffl!", .en), in: .hangul2) == "빨리!"
                       && LayoutFixPlanner.render(typed("Hello", .ko), in: .latin) == "Hello",
                   "render: 안녕, hello, 솓, 빨리!, Hello: " + [("dkssud", Source.en, TypedSource.hangul2), ("hello", .ko, .latin), ("the", .ko, .hangul2),
                                                            ("Qkffl!", .en, .hangul2), ("Hello", .ko, .latin)]
                       .map { LayoutFixPlanner.render(typed($0.0, $0.1), in: $0.2).unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: ".") }
                       .joined(separator: " "))
            expect(LayoutFixPlanner.learnedKey(typed("\"dkssud!", .en), typedIn: .latin) == LearnedKey(keys: "dkssud", source: .latin)
                       && LayoutFixPlanner.learnedKey(typed("the", .ko), typedIn: .hangul2) == rules.learnedKey(of: LayoutToken(typed("the", .ko))),
                   "the learned key of a word changed while typed is spelled as the rules spell it")
            let step = MidWordStep(target: .hangul2, typedIn: .latin, keys: [KeyStroke(keyCode: 2, rawFlags: 0)], original: "d",
                                   interrupted: "\u{3147}", needsHandOff: true)
            expect(LayoutFixPlanner.afterHandOff(step, live: .hangul2) == ([.key(KeyStroke(keyCode: 2, rawFlags: 0))], .keys(.hangul2))
                       && LayoutFixPlanner.afterHandOff(step, live: .latin) == ([.key(KeyStroke(keyCode: 2, rawFlags: 0))], .keys(.latin))
                       && LayoutFixPlanner.afterHandOff(step, live: nil) == ([.text("d")], .text),
                   "after the hand-off: keys in either of the two sources, the word as typed as text in any other")
            expect(LayoutFixPolicy.source(ofID: "com.apple.keylayout.ABC") == .latin && LayoutFixPolicy.source(ofID: "com.apple.keylayout.US") == .latin
                       && LayoutFixPolicy.source(ofID: "com.apple.inputmethod.Korean.2SetKorean") == .hangul2
                       && LayoutFixPolicy.source(ofID: "com.apple.inputmethod.Korean.3SetKorean") == nil
                       && LayoutFixPolicy.source(ofID: "com.apple.keylayout.German") == nil && LayoutFixPolicy.source(ofID: nil) == nil,
                   "the live source: ABC and US are Latin, 2-Set is Korean, 3-Set and German are neither")
        }
    }

    func testKoreanTailRules() {
        check("C8 from ABC: stagingdp", atWordEnd("stagingdp", .en), .change(to: .hangul2, text: "staging에"))
        check("C8 from ABC: deploygkfrpdy", atWordEnd("deploygkfrpdy", .en), .change(to: .hangul2, text: "deploy할게요"))
        check("C8 from ABC: PRdmf, an acronym", atWordEnd("PRdmf", .en), .change(to: .hangul2, text: "PR을"))
        check("C8 from ABC: APIdptj, past N5", atWordEnd("APIdptj", .en), .change(to: .hangul2, text: "API에서"))
        check("C8 from ABC: Githubdp, past N5", atWordEnd("Githubdp", .en), .change(to: .hangul2, text: "Github에"))
        check("C8 from ABC: v2dp, past N2", atWordEnd("v2dp", .en), .change(to: .hangul2, text: "v2에"))
        check("C8 from 2-Set: stagingdp", atWordEnd("stagingdp", .ko), .change(to: .hangul2, text: "staging에"))
        check("C8 from 2-Set: serverdptj, consonants alone", atWordEnd("serverdptj", .ko), .change(to: .hangul2, text: "server에서"))
        check("C8 from 2-Set: Reactfh", atWordEnd("Reactfh", .ko), .change(to: .hangul2, text: "React로"))
        check("C8 from 2-Set: v2dp, a version name of one consonant (found live)", atWordEnd("v2dp", .ko), .change(to: .hangul2, text: "v2에"))
        check("C8 a tail many English words end with stays (bendy)", atWordEnd("bendy", .en), .keep(.n8))
        check("C8 a list word stays (cargo)", atWordEnd("cargo", .en), .keep(.typedIsAWord))
        for (keys, want) in [("v2dp", "v2에"), ("V10dp", "V10에"), ("mp3dp", "mp3에"), ("h264dp", "h264에"), ("arm64dp", "arm64에"), ("k8sdp", "k8s에")] {
            check("Q3 \(keys) from ABC: \(want)", atWordEnd(keys, .en), .change(to: .hangul2, text: want))
        }
        for keys in ["a1dp", "x2dp", "ab12dp", "q7dp"] {
            if case .change(_, let text) = atWordEnd(keys, .en) { expect(false, "Q3 \(keys) stays: changed to \(text)") }
            else { expect(true, "Q3 \(keys) stays (a short code with a digit, no version name)") }
            if case .change(_, let text) = atWordEnd(keys, .ko) { expect(false, "Q3 \(keys) on 2-Set stays: changed to \(text)") }
            else { expect(true, "Q3 \(keys) on 2-Set stays") }
        }
        check("C8 a digit stem that composes stays (vhs15dp, 폰15에)", atWordEnd("vhs15dp", .en), .keep(.n2))
        check("C8 a laugh stays (ㅋㅋㅋㅋ했어)", atWordEnd("zzzzgoTdj", .ko), .keep(.n8))
        check("C8 a short stem from a slip stays (내ㅐ가)", atWordEnd("soork", .ko), .keep(.n8))
        for (slip, korean) in [("hesdmf", "ㅗㄷㄴ을"), ("ahnfmf", "모ㅜ를"), ("ednadmf", "ㄷ움을")] {
            if case .change(_, let text) = atWordEnd(slip, .ko) {
                expect(!text.contains { $0.isASCII && $0.isLetter }, "C8 a slip on 2-Set with a three-key tail is no split (\(korean) -> \(text))")
            } else {
                expect(true, "C8 a slip on 2-Set with a three-key tail is no split (\(korean) stays)")
            }
        }
        do {
            let token = LayoutToken("stagingdp".map { let raw = rawKey($0, .ko); return TypedKey(stroke: raw.stroke, isRepeat: false, typed: raw.characters) })
            let typed = token.keys.map(\.typed).joined()
            let plan = LayoutFixPlanner.wordEnd(token, to: .hangul2, text: "staging에", delimiter: TypedKey(stroke: space.stroke, isRepeat: false, typed: " "))
            expect(plan.steps.first == .expect("ㄴㅅㅁ햐ㅜㅎ에")
                       && plan.steps.dropFirst().first == .backspaces(HangulTwoSet.backspaces(erasing: typed), completionCheck: nil),
                   "C8 plan for a word typed on 2-Set: the field shows ㄴㅅㅁ햐ㅜㅎ에, the erase counts what the input method composed")
        }
        func chunkToken(_ keys: String, _ source: Source) -> LayoutToken {
            LayoutToken(keys.map { let raw = rawKey($0, source); return TypedKey(stroke: raw.stroke, isRepeat: false, typed: raw.characters) })
        }
        expect(rules.boundaryWhileTyping(chunkToken("deploygk", .en), earlier: .none) == 6
                   && rules.boundaryWhileTyping(chunkToken("stagingdp", .en), earlier: .none) == 7,
               "M9: deploy + gk and staging + dp start a Korean tail")
        expect(rules.boundaryWhileTyping(chunkToken("stagingd", .en), earlier: .none) == nil
                   && rules.boundaryWhileTyping(chunkToken("deploy", .en), earlier: .none) == nil
                   && rules.boundaryWhileTyping(chunkToken("abusedl", .en), earlier: .none) == nil
                   && rules.boundaryWhileTyping(chunkToken("deploygk", .en), earlier: .mayStillClaim) == nil,
               "M9: one tail key, a whole word, a tail start inside English words (dl) and a snippet's start wait")
        for keys in ["therk", "fixrk"] {
            check("C13 \(keys) after a Korean word stays: the typed keys are plausible, not a split",
                  rules.decideAtWordEnd(chunkToken(keys, .en), anchored: true, earlier: .none, previous: .hangul2), .keep(.c13))
        }
        for (keys, want) in [("pushrk", "push가"), ("testsk", "test나"), ("codedy", "code요"), ("bugdi", "bug야"), ("branchrk", "branch가")] {
            check("C8a \(keys) after a Korean word", rules.decideAtWordEnd(chunkToken(keys, .en), anchored: true, earlier: .none, previous: .hangul2),
                  .change(to: .hangul2, text: want))
        }
        for (keys, previous, why) in [("pushrk", nil, "no word before"), ("pushrk", TypedSource.latin, "an English word before"),
                                      ("bendy", TypedSource.latin, "an English word before"),
                                      ("fontrk", TypedSource.hangul2, "font ranks past commonRank")] {
            let decision = rules.decideAtWordEnd(chunkToken(keys, .en), anchored: true, earlier: .none, previous: previous)
            if case .change(_, let text) = decision {
                expect(false, "C8a \(keys) stays (\(why)): changed to \(text)")
            } else {
                expect(true, "C8a \(keys) stays (\(why))")
            }
        }
        for stem in ["app", "user", "node", "diff"] {
            check("C8a \(stem)rk after a Korean word: \(stem)가 (technicalWords)",
                  rules.decideAtWordEnd(chunkToken(stem + "rk", .en), anchored: true, earlier: .none, previous: .hangul2),
                  .change(to: .hangul2, text: stem + "가"))
            if case .change(_, let text) = rules.decideAtWordEnd(chunkToken(stem, .en), anchored: true, earlier: .none, previous: .hangul2) {
                expect(false, "C8a \(stem) alone after a Korean word stays: changed to \(text)")
            } else {
                expect(true, "C8a \(stem) alone after a Korean word stays")
            }
        }
        do {
            let acceptedC9 = Set("ck->차 dh->오 dj->어 dk->아 dl->이 dm->으 dn->우 dp->에 dy->요 dP->예 ej->더 ek->다 eo->대 fh->로 fk->라 fl->리 gj->허 gk->하 gn->후 qk->바 ql->비 qo->배 rh->고 rj->거 rk->가 rp->게 sj->너 sk->나 sl->니 sp->네 tj->서 tk->사 tl->시 tn->수 tp->세 vh->포 vl->피 wh->조 wj->저 wk->자 wl->지 wn->주 wp->제 xk->타 zh->코 zj->커 zl->키".split(separator: " ").map(String.init))
            let acceptedEither = Set("bb->ㅠㅠ cz->ㅊㅋ dd->ㅇㅇ dz->ㅇㅋ gd->ㅎㅇ gg->ㅎㅎ nn->ㅜㅜ qq->ㅂㅂ rr->ㄱㄱ rt->ㄱㅅ ss->ㄴㄴ wt->ㅈㅅ zz->ㅋㅋ".split(separator: " ").map(String.init))
                .union("EE->ㄸㄸ Eb->뜌 Ej->떠 Ek->따 Eo->때 PP->ㅖㅖ QQ->ㅃㅃ Qb->쀼 Qh->뽀 Qj->뻐 Qk->빠 Ql->삐 Qm->쁘 Qn->뿌 Qo->빼 Qp->뻬 Qy->뾰 RR->ㄲㄲ Rb->뀨 Rh->꼬 Rj->꺼 Rk->까 Rl->끼 Rn->꾸 Rp->께 TT->ㅆㅆ Tb->쓔 Th->쏘 Tj->써 Tk->싸 Tl->씨 Tm->쓰 Tn->쑤 Tp->쎄 WW->ㅉㅉ Wb->쮸 Wh->쪼 Wj->쩌 Wk->짜 Wl->찌 Wm->쯔 Wn->쭈 Wp->쩨 Wy->쬬 de->ㅇㄷ ee->ㄷㄷ".split(separator: " ").map(String.init))
            var onlyAfter = Set<String>(), either = Set<String>()
            let letters = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
            for a in letters {
                for b in letters {
                    let keys = String([a, b])
                    guard case .change(_, let text) = rules.decideAtWordEnd(chunkToken(keys, .en), anchored: true, earlier: .none,
                                                                             previous: .hangul2) else { continue }
                    if case .change = rules.decideAtWordEnd(chunkToken(keys, .en), anchored: true, earlier: .none) {
                        either.insert("\(keys)->\(text)")
                    } else {
                        onlyAfter.insert("\(keys)->\(text)")
                    }
                }
            }
            XCTAssertEqual(acceptedC9.count, 47, "Q2 C9 pair count (update this pin only with a measured reason)")
            XCTAssertEqual(acceptedEither.count, 59, "Q2 C1 and C12 pair count (update this pin only with a measured reason)")
            expect(onlyAfter == acceptedC9, "Q2 C9 changes exactly the 47 accepted pairs after a Korean word (new: \(onlyAfter.subtracting(acceptedC9).sorted()), gone: \(acceptedC9.subtracting(onlyAfter).sorted()))")
            expect(either == acceptedEither, "Q2 the 59 C1 and C12 pairs change with or without a word before (new: \(either.subtracting(acceptedEither).sorted()), gone: \(acceptedEither.subtracting(either).sorted()))")
        }
        for (keys, want) in [("pushdp", "push에"), ("testdp", "test에"), ("codedp", "code에"), ("appdp", "app에"),
                             ("apidp", "api에"), ("bugdp", "bug에"), ("pushdptj", "push에서")] {
            check("P2 \(keys) on 2-Set: \(want)", atWordEnd(keys, .ko), .change(to: .hangul2, text: want))
        }
        for keys in ["gitdp", "fixdp", "tagdp", "fontdp", "forkdp"] {
            if case .change(_, let text) = atWordEnd(keys, .ko), text.contains(where: { $0.isASCII && $0.isLetter }) {
                expect(false, "P2 \(keys) on 2-Set is no split: \(text)")
            } else { expect(true, "P2 \(keys) on 2-Set is no split") }
        }
        check("P2 noderk on 2-Set after a Korean word: node가", rules.decideAtWordEnd(chunkToken("noderk", .ko), anchored: true, earlier: .none,
                                                                                       previous: .hangul2), .change(to: .hangul2, text: "node가"))
        for (slip, korean) in [("gladdmf", "힘ㅇ을"), ("hesdmf", "ㅗㄷㄴ을"), ("ahnfmf", "모ㅜ를"), ("ednadmf", "ㄷ움을"), ("soork", "내ㅐ가"),
                               ("karlrldp", "ㅏㅁ기에"), ("nahgks", "ㅜ모한"), ("tcpemfdmf", "ㅅ체들을"), ("urldpsms", "ㅕ기에는")] {
            if case .change(_, let text) = atWordEnd(slip, .ko), text.contains(where: { $0.isASCII && $0.isLetter }) {
                expect(false, "P2 slip \(korean) on 2-Set is no split: \(text)")
            } else {
                expect(true, "P2 slip \(korean) on 2-Set is no split")
            }
        }
        check("C9 dl after a Korean word", rules.decideAtWordEnd(chunkToken("dl", .en), anchored: true, earlier: .none, previous: .hangul2),
              .change(to: .hangul2, text: "이"))
        check("C9 dl with no word before", rules.decideAtWordEnd(chunkToken("dl", .en), anchored: true, earlier: .none), .keep(.n10))
        check("C9 dl after an English word", rules.decideAtWordEnd(chunkToken("dl", .en), anchored: true, earlier: .none, previous: .latin),
              .keep(.n10))
        check("C9 rm, a command, stays", rules.decideAtWordEnd(chunkToken("rm", .en), anchored: true, earlier: .none, previous: .hangul2),
              .keep(.n10))
        check("C9 go, an English word, stays", rules.decideAtWordEnd(chunkToken("go", .en), anchored: true, earlier: .none, previous: .hangul2),
              .keep(.n10))
        do {
            let token = chunkToken("deploygk", .en)
            let (plan, claim, undo) = LayoutFixPlanner.boundary(token, stem: 6, app: nil)
            let word = undo.word!
            expect(plan.steps == [.expectWordStart("deployg"), .backspaces(1, completionCheck: "g")]
                       && plan.midWord?.keys == Array(token.keys[6...]).map(\.stroke) && plan.midWord?.target == .hangul2
                       && plan.midWord?.original == "gk" && claim.lead == 6 && undo.shown == "deploy\u{d558}" && word.lead == 6
                       && claim.keys(readIn: .hangul2).map(\.typed).joined() == "deploy\u{314e}\u{314f}",
                   "M9 plan: the tail erased and sent again in Korean, the stem left; the undo shows deployㅇ")
            let (undoPlan, undoClaim) = LayoutFixPlanner.undoInWord(undo, word)
            expect(undoPlan.steps.contains(.backspaces(6 + HangulTwoSet.backspaces(erasing: "\u{314e}\u{314f}"), completionCheck: nil))
                       && undoPlan.midWord?.keys == token.keys.map(\.stroke) && undoClaim.lead == 6,
                   "M9 undo: the stem one backspace a key, the tail as composed, every key sent again in ABC")
        }

        expect(rules.learnedKey(of: chunkToken("PR", .ko)) == LearnedKey(keys: "PR", source: .hangul2),
               "C11 PR on 2-Set is learned by its keys (PR, Korean source)")
        expect(rules.learnedKey(of: chunkToken("QQ", .en)) == LearnedKey(keys: "QQ", source: .latin),
               "C12 QQ on ABC is learned by its keys (QQ, Latin source)")
        do {
            var taught = rules
            taught.learned = [LearnedKey(keys: "QQ", source: .latin), LearnedKey(keys: "Tk", source: .latin), LearnedKey(keys: "de", source: .latin)]
            for keys in ["QQ", "Tk", "de"] {
                let got = taught.decideAtWordEnd(chunkToken(keys, .en), anchored: true, earlier: .none)
                expect({ if case .keep = got { return true }; return false }(), "C12 \(keys) learned on ABC stays: \(show(got))")
            }
            for keys in ["QQ", "Tk", "de"] {
                let got = rules.decideAtWordEnd(chunkToken(keys, .en), anchored: true, earlier: .claimed)
                expect({ if case .keep = got { return true }; return false }(), "C12 \(keys) after an earlier claim stays: \(show(got))")
            }
        }
    }
}
