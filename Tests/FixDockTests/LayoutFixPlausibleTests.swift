// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
import XCTest
@testable import FixDock

final class LayoutFixPlausibleTests: XCTestCase {
    func testGuardMarginFitOnOneHalfFailsTheOther() {
        let (odd, even) = halves(corpora)
        let oddFit = fittedMargin(odd)
        let evenFit = fittedMargin(even)
        let shipped = LayoutFixThresholds().plausibleGuardMargin!
        XCTAssertLessThanOrEqual(shipped, oddFit, "held-out odd fit \(oddFit)")
        XCTAssertLessThanOrEqual(shipped, evenFit, "held-out even fit \(evenFit)")
        XCTAssertEqual(wrongChanges(replay(odd, margin: evenFit)), 0, "even fit \(evenFit) on the odd half")
        XCTAssertEqual(wrongChanges(replay(even, margin: oddFit)), 0, "odd fit \(oddFit) on the even half")
    }

    func testLeaveOutRightLayoutStays() {
        for name in corpora {
            var wrong = 0
            for word in corpusWords([name]) {
                if case .change = leaveOut.decideAtWordEnd(LayoutToken(rightLayout(word)), anchored: true, earlier: .none) {
                    wrong += 1
                }
            }
            XCTAssertEqual(wrong, 0, "\(name) leave-out right-layout wrong changes")
        }
    }

    func testGuardSkipsEarlierRules() {
        let rules = LayoutFixRules(latin: LayoutFixFixture.latin, hangul: LayoutFixFixture.hangul)
        let dl = rules.decideAtWordEnd(LayoutToken(latinKeys("dl")), anchored: true, earlier: .none, previous: .hangul2)
        XCTAssertEqual(dl, .change(to: .hangul2, text: "이"))
        let replit = rules.decideAtWordEnd(LayoutToken(hangulKeys("replit")), anchored: true, earlier: .none)
        XCTAssertEqual(replit, .change(to: .latin, text: "replit"))
    }

    func testGuardSkipsJamoChat() {
        let rules = LayoutFixRules(latin: LayoutFixFixture.latin, hangul: LayoutFixFixture.hangul)
        let laugh = rules.decideAtWordEnd(LayoutToken(latinKeys("zz")), anchored: true, earlier: .none)
        XCTAssertEqual(laugh, .change(to: .hangul2, text: "ㅋㅋ"))
        let ok = rules.decideAtWordEnd(LayoutToken(latinKeys("dz")), anchored: true, earlier: .none)
        XCTAssertEqual(ok, .change(to: .hangul2, text: "ㅇㅋ"))
    }
}

private let corpora = ["sentences-ko.txt", "sentences-en.txt", "broad.txt"]

private let leaveOut: LayoutFixRules = {
    let vocab = corpusVocab(corpora)
    let (english, _) = filterLines(LayoutFixFixture.enText, drop: vocab.en, lower: true)
    let (korean, _) = filterLines(LayoutFixFixture.koText, drop: vocab.ko, lower: false)
    let rank = LayoutFixFixture.thresholds.whileTypingMaxRank
    return LayoutFixRules(
        latin: LayoutFixFixture.lexicon(english, .latin, whileTypingMaxRank: rank),
        hangul: LayoutFixFixture.lexicon(korean, .hangul2, whileTypingMaxRank: rank)
    )
}()

private func fittedMargin(_ lines: [String]) -> Double {
    let open = changingWords(lines, margin: nil)
    let blocked = changingWords(lines, margin: -Double.greatestFiniteMagnitude)
    let targets = open.subtracting(blocked)
    expect(!targets.isEmpty, "a half had no guard target")
    var lowest = Double.greatestFiniteMagnitude
    for word in targets {
        guard let probe = probeOf(LayoutToken(rightLayout(word))) else {
            XCTFail("guard target had no reading")
            continue
        }
        lowest = min(lowest, ownMinusOther(probe, leaveOut.latin, leaveOut.hangul))
    }
    return lowest
}

private func changingWords(_ lines: [String], margin: Double?) -> Set<String> {
    var rules = leaveOut
    rules.thresholds.plausibleGuardMargin = margin
    var changed: Set<String> = []
    for line in lines {
        for word in line.split(whereSeparator: { $0 == " " }).map(String.init) {
            if case .change = rules.decideAtWordEnd(LayoutToken(rightLayout(word)), anchored: true, earlier: .none) {
                changed.insert(word)
            }
        }
    }
    return changed
}

private func replay(_ lines: [String], margin: Double) -> Int {
    var rules = leaveOut
    rules.thresholds.plausibleGuardMargin = margin
    var wrong = 0
    for line in lines {
        for word in line.split(whereSeparator: { $0 == " " }).map(String.init) {
            if case .change = rules.decideAtWordEnd(LayoutToken(rightLayout(word)), anchored: true, earlier: .none) {
                wrong += 1
            }
        }
    }
    return wrong
}

private func wrongChanges(_ count: Int) -> Int { count }

private func halves(_ names: [String]) -> (odd: [String], even: [String]) {
    var odd: [String] = []
    var even: [String] = []
    for name in names {
        for (index, line) in contentLines(name).enumerated() {
            if index % 2 == 0 { even.append(line) } else { odd.append(line) }
        }
    }
    return (odd, even)
}

private func contentLines(_ name: String) -> [String] {
    LayoutFixFixture.corpus(name).split(separator: "\n", omittingEmptySubsequences: false)
        .filter { !$0.hasPrefix("#") && !$0.hasPrefix("@") }
        .map(String.init)
}

private func corpusWords(_ names: [String]) -> [String] {
    names.flatMap { contentLines($0).flatMap { $0.split(whereSeparator: { $0 == " " }).map(String.init) } }
}

private func corpusVocab(_ names: [String]) -> (en: Set<String>, ko: Set<String>) {
    var english = Set<String>()
    var korean = Set<String>()
    for word in corpusWords(names) {
        let stripped = stripEdges(word)
        if stripped.isEmpty { continue }
        if stripped.allSatisfy(isHangul) { korean.insert(stripped) }
        if stripped.allSatisfy({ $0.isASCII && $0.isLetter }) { english.insert(stripped.lowercased()) }
    }
    return (english, korean)
}

private func filterLines(_ text: String, drop: Set<String>, lower: Bool) -> (String, Int) {
    var kept: [String] = []
    var removed = 0
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
        let word = String(line)
        if drop.contains(lower ? word.lowercased() : word) { removed += 1 } else { kept.append(word) }
    }
    return (kept.joined(separator: "\n"), removed)
}

private let openingPunct: Set<Character> = ["\"", "'", "(", "[", "{", "<", "“", "‘"]
private let closingPunct: Set<Character> = [".", ",", "!", "?", ";", "\"", "'", ")", "]", "}", ">", "”", "’"]

private func stripEdges(_ word: String) -> String {
    var chars = Array(word)
    while let first = chars.first, openingPunct.contains(first) { chars.removeFirst() }
    while let last = chars.last, closingPunct.contains(last) { chars.removeLast() }
    return String(chars)
}

private func isHangul(_ character: Character) -> Bool {
    character.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } || HangulTwoSet.isJamo(character)
        || HangulTwoSet.typedJamo(String(character)) != String(character)
}

private struct Probe {
    var typedHangul: Bool
    var english: [UInt8]
}

private func ownMinusOther(_ probe: Probe, _ latin: Lexicon, _ hangul: Lexicon) -> Double {
    let english = latin.keyModel.score(probe.english)
    let korean = hangul.keyModel.score(probe.english)
    return probe.typedHangul ? korean - english : english - korean
}

private func probeOf(_ token: LayoutToken) -> Probe? {
    let keys = token.keys
    if keys.contains(where: { $0.stroke.option || $0.isRepeat }) { return nil }
    let characters = keys.map { $0.typed.count == 1 ? $0.typed.first : nil }
    if characters.contains(where: { $0?.isNumber ?? false }) { return nil }
    if characters.allSatisfy({ $0.map(HangulTwoSet.isJamo) ?? false }) {
        if keys.count >= 2, keys.allSatisfy({ $0.stroke.shift }) { return nil }
        let korean = characters.map { HangulTwoSet.key(typing: $0!)! }
        return Probe(typedHangul: true, english: Array(String(korean.map { Character($0.lowercased()) }).utf8))
    }
    guard characters.allSatisfy({ $0.map { $0.isASCII && $0.isLetter } ?? false }) else { return nil }
    let letters = characters.map { $0! }
    if letters.count >= 2, letters.allSatisfy(\.isUppercase) { return nil }
    return Probe(typedHangul: false, english: Array(String(letters).lowercased().utf8))
}

private func typedKey(_ typed: Character, shift: Bool) -> TypedKey {
    TypedKey(stroke: KeyStroke(keyCode: 0, rawFlags: shift ? LayoutFixFixture.shiftFlag : 0), isRepeat: false, typed: String(typed))
}

private func latinKeys(_ word: String) -> [TypedKey] {
    word.map { typedKey($0, shift: $0.isUppercase) }
}

private func hangulKeys(_ word: String) -> [TypedKey] {
    word.map { character in
        let jamo = LayoutFixFixture.jamoFor[character] ?? LayoutFixFixture.jamoFor[Character(character.lowercased())]!
        return typedKey(jamo, shift: character.isUppercase)
    }
}

private func rightLayout(_ word: String) -> [TypedKey] {
    var keys: [TypedKey] = []
    for character in word {
        if isHangul(character) {
            for jamo in HangulTwoSet.typedJamo(String(character)) {
                keys.append(typedKey(jamo, shift: HangulTwoSet.key(typing: jamo)?.isUppercase ?? false))
            }
        } else {
            keys.append(typedKey(character, shift: character.isUppercase))
        }
    }
    return keys
}

