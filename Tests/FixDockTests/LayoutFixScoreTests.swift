// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
import XCTest
@testable import FixDock

// seed.txt and names.txt groups are dropped: external package and product lists, not committed.

final class LayoutFixScoreTests: XCTestCase {
    func testSlipsChatAndShorthand() {
        let latin = LayoutFixFixture.lexicon(LayoutFixFixture.enText, .latin, whileTypingMaxRank: 20_000)
        let hangul = LayoutFixFixture.lexicon(LayoutFixFixture.koText, .hangul2, whileTypingMaxRank: 20_000)
        var offThresholds = LayoutFixThresholds()
        offThresholds.keyScoreMargin = nil
        let on = LayoutFixRules(latin: latin, hangul: hangul)
        let off = LayoutFixRules(latin: latin, hangul: hangul, thresholds: offThresholds)

        let pairs = korean2Set()
        let slips = tallyAdded(on, off, slipCases(pairs))
        pinEqual(slips.cases, 37155, "base-score.log slips cases")
        pinEqual(slips.inDomain, 26861, "base-score.log slips with a jamo left over")
        pinEqual(slips.added, 8, "base-score.log slips C7 adds")

        let chat = tallyAdded(on, off, chatCases(pairs))
        pinEqual(chat.cases, 18535, "base-score.log chat cases")
        pinEqual(chat.inDomain, 15203, "base-score.log chat with a jamo left over")
        pinEqual(chat.added, 0, "base-score.log chat C7 adds")

        let shorthand = tallyAdded(on, off, shorthandCases())
        pinEqual(shorthand.cases, 1571, "base-score.log shorthand cases")
        pinEqual(shorthand.inDomain, 1531, "base-score.log shorthand with a jamo left over")
        pinEqual(shorthand.added, 0, "base-score.log shorthand C7 adds")

        let slipRate = slips.inDomain == 0 ? 0 : Double(slips.added) / Double(slips.inDomain)
        expect(
            chat.added == 0 && shorthand.added == 0 && slipRate <= 0.0025,
            "RESULT: FAIL (chat and shorthand must gain no change, slips at most 0.25%)"
        )
    }
}

private struct ScoreTally {
    var cases = 0
    var inDomain = 0
    var added = 0
}

private func pinEqual(_ measured: Int, _ expected: Int, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(measured, expected, "\(what) (update this pin only with a measured reason)", file: file, line: line)
}

private func tallyAdded(_ on: LayoutFixRules, _ off: LayoutFixRules, _ cases: [(word: String, keys: String)]) -> ScoreTally {
    var tally = ScoreTally()
    for (_, keys) in cases {
        tally.cases += 1
        let shown = HangulTwoSet.hangul(fromKeySpace: keys)
        if shown.contains(where: HangulTwoSet.isJamo),
           !shown.unicodeScalars.allSatisfy({ (0x3131...0x314E).contains($0.value) }) {
            tally.inDomain += 1
        }
        if changes(on, keys) != nil, changes(off, keys) == nil { tally.added += 1 }
    }
    return tally
}

private func scoreWords(_ name: String) -> [String] {
    LayoutFixFixture.corpus(name)
        .split(separator: "\n")
        .filter { !$0.hasPrefix("#") && !$0.hasPrefix("@") }
        .flatMap { $0.split(separator: " ") }
        .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?\"'()~")) }
}

private func isSyllables(_ text: String) -> Bool {
    !text.isEmpty && text.unicodeScalars.allSatisfy { (0xAC00...0xD7A3).contains($0.value) }
}

private func korean2Set() -> [(word: String, keys: String)] {
    let korean = Array(Set(["sentences-ko.txt", "broad.txt"].flatMap { scoreWords($0) }.filter(isSyllables))).sorted()
    return korean.compactMap { word in HangulTwoSet.keySpace(ofHangul: word).map { (word, $0) } }
}

private let scoreRows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map(Array.init)

private func neighbours(_ key: Character) -> [Character] {
    let plain = Character(key.lowercased())
    for row in scoreRows {
        guard let index = row.firstIndex(of: plain) else { continue }
        return [index - 1, index + 1].filter { row.indices.contains($0) }.map { row[$0] }
    }
    return []
}

private func slipCases(_ pairs: [(word: String, keys: String)]) -> [(word: String, keys: String)] {
    var slips: [(word: String, keys: String)] = []
    for (word, keys) in pairs {
        let k = Array(keys)
        for i in k.indices {
            slips.append((word, String(k[...i] + [k[i]] + k[(i + 1)...])))
            slips.append((word, String(k[..<i] + k[(i + 1)...])))
            if i + 1 < k.count {
                slips.append((word, String(k[..<i] + [k[i + 1], k[i]] + k[(i + 2)...])))
            }
            for neighbour in neighbours(k[i]) {
                slips.append((word, String(k[...i] + [neighbour] + k[(i + 1)...])))
            }
        }
    }
    return slips.filter { !$0.keys.isEmpty }
}

private func chatCases(_ pairs: [(word: String, keys: String)]) -> [(word: String, keys: String)] {
    var chat: [(word: String, keys: String)] = []
    let vowels = ["k", "o", "i", "O", "j", "p", "u", "P", "h", "hk", "ho", "hl", "y", "n", "nj", "np", "nl", "b", "m", "ml", "l"]
    for (word, keys) in pairs {
        for tail in ["z", "g", "b", "n", "e"] {
            for count in 1...3 { chat.append((word, keys + String(repeating: tail, count: count))) }
        }
        let shown = HangulTwoSet.hangul(fromKeySpace: keys)
        if let last = shown.unicodeScalars.last, (0xAC00...0xD7A3).contains(last.value) {
            let vowel = vowels[Int((last.value - 0xAC00) % 588 / 28)]
            chat.append((word, keys + String(repeating: String(vowel.last!), count: 2)))
        }
    }
    for word in scoreWords("chat.txt") {
        if let keys = HangulTwoSet.keySpace(ofHangul: word) { chat.append((word, keys)) }
    }
    return chat
}

private func shorthandCases() -> [(word: String, keys: String)] {
    let consonants = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    let shorthands = ["ㅇㄷ", "ㄱㄷ", "ㅇㅈ", "ㄴㅇㅅ", "ㄱㅇㄷ", "ㅇㅁㅇ", "ㅂㄱㅅㄷ", "ㄴㅁ", "ㄹㅇ", "ㅇㅋ", "ㅎㅇ", "ㅂㅂ", "ㄱㅅ",
                      "ㅈㅅ", "ㅊㅋ", "ㅋㅋ", "ㅎㅎ", "ㄷㄷ", "ㅅㄱ", "ㅁㅊ", "ㅈㄴ", "ㄱㄱ", "ㅇㅇ", "ㄴㄴ", "ㅁㄹ", "ㄱㅊ", "ㅈㅂ", "ㅂㄷㅂㄷ",
                      "ㅎㄷㄷ", "ㅇㄱㄹㅇ", "ㅅㅂ", "ㄲㅂ", "ㅃㅇ", "ㅇㅂ", "ㄴㅇㄱ", "ㅁㅈ", "ㄷㅊ", "ㅊㅊ", "ㅍㅍ", "ㅋㄱ"]
    let suffixes = ["야", "임", "가", "요", "려", "이", "네", "냐", "다", "지", "고", "해", "함", "음", "용", "여", "죠", "임ㅋㅋ", "요ㅋ", "ㅋ"]
    var shorthand: [(word: String, keys: String)] = []
    for prefix in shorthands {
        for suffix in suffixes { shorthand.append((prefix + suffix, prefix + suffix)) }
    }
    for left in "ㅠㅜㅡ" {
        for middle in consonants {
            for right in "ㅠㅜㅡ" { shorthand.append(("\(left)\(middle)\(right)", "\(left)\(middle)\(right)")) }
        }
    }
    for tear in ["ㅠ", "ㅜ", "ㅡ"] {
        for middle in shorthands + ["왜", "뭐", "돼", "개", "때", "나", "너", "왜요", "미안", "흑"] {
            for face in [tear + middle + tear, tear + middle + tear + tear, tear + tear + middle, tear + middle + "ㅋㅋ"] {
                shorthand.append((face, face))
            }
        }
    }
    return shorthand.compactMap { item in
        let keys = item.keys.map { HangulTwoSet.keySpace(ofHangul: String($0)) }
        return keys.contains(nil) ? nil : (item.word, keys.map { $0! }.joined())
    }
}

private func typedOn2Set(_ keys: String) -> LayoutToken? {
    var typed: [TypedKey] = []
    for letter in keys {
        guard let jamo = LayoutFixFixture.jamoFor[letter] ?? LayoutFixFixture.jamoFor[Character(letter.lowercased())] else { return nil }
        typed.append(TypedKey(
            stroke: KeyStroke(keyCode: 0, rawFlags: letter.isUppercase ? LayoutFixFixture.shiftFlag : 0),
            isRepeat: false,
            typed: String(jamo)
        ))
    }
    return LayoutToken(typed)
}

private func changes(_ rules: LayoutFixRules, _ keys: String) -> String? {
    guard let token = typedOn2Set(keys), !token.keys.isEmpty else { return nil }
    if case .change(_, let text) = rules.decideAtWordEnd(token, anchored: true, earlier: .none) { return text }
    return nil
}
