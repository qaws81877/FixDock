// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
import XCTest
@testable import FixDock

final class LayoutFixCorpusTests: XCTestCase {
    func testWordEndReplay() {
        let rules = LayoutFixRules(
            latin: LayoutFixFixture.latin,
            hangul: LayoutFixFixture.hangul,
            thresholds: LayoutFixFixture.thresholds
        )
        pinWordEnd("sentences-ko.txt", replay(rules, "sentences-ko.txt"), words: 1255, wrongLayout: 1244, fixed: 1128, missed: 116)
        pinWordEnd("sentences-en.txt", replay(rules, "sentences-en.txt"), words: 921, wrongLayout: 896, fixed: 756, missed: 140)
    }

    func testWhileTypingReplay() {
        let rules = LayoutFixRules(
            latin: LayoutFixFixture.latin,
            hangul: LayoutFixFixture.hangul,
            thresholds: LayoutFixFixture.thresholds
        )
        pinWhileTyping(
            "sentences-ko.txt",
            replayWhileTyping(rules, "sentences-ko.txt"),
            words: 1255,
            wrongLayout: 1244,
            fixed: 1139,
            whileTyping: 974,
            missed: 105
        )
        pinWhileTyping(
            "sentences-en.txt",
            replayWhileTyping(rules, "sentences-en.txt"),
            words: 921,
            wrongLayout: 896,
            fixed: 783,
            whileTyping: 552,
            missed: 113
        )
    }
}

private struct WordEndTally {
    var words = 0
    var wrongChanges = 0
    var wrongLayoutWords = 0
    var fixed = 0
    var changedWrongly = 0
    var missed = 0
}

private struct TypingTally {
    var words = 0
    var wrongChanges = 0
    var wrongLayoutWords = 0
    var fixedWhileTyping = 0
    var fixedAtEnd = 0
    var changedWrongly = 0
    var missed = 0
}

private func pinEqual(_ measured: Int, _ expected: Int, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(measured, expected, "\(what) (update this pin only with a measured reason)", file: file, line: line)
}

private func pinWordEnd(_ name: String, _ tally: WordEndTally, words: Int, wrongLayout: Int, fixed: Int, missed: Int) {
    pinEqual(tally.words, words, "base-corpus.log \(name) words")
    pinEqual(tally.wrongChanges, 0, "base-corpus.log \(name) right-layout wrong changes")
    pinEqual(tally.wrongLayoutWords, wrongLayout, "base-corpus.log \(name) wrong-layout words")
    pinEqual(tally.fixed, fixed, "base-corpus.log \(name) fixed")
    pinEqual(tally.missed, missed, "base-corpus.log \(name) missed")
    pinEqual(tally.changedWrongly, 0, "base-corpus.log \(name) changed to something else")
}

private func pinWhileTyping(
    _ name: String,
    _ tally: TypingTally,
    words: Int,
    wrongLayout: Int,
    fixed: Int,
    whileTyping: Int,
    missed: Int
) {
    pinEqual(tally.words, words, "base-corpus.log \(name) 3.4 words")
    pinEqual(tally.wrongChanges, 0, "base-corpus.log \(name) 3.4 right-layout wrong changes")
    pinEqual(tally.wrongLayoutWords, wrongLayout, "base-corpus.log \(name) 3.4 wrong-layout words")
    pinEqual(tally.fixedWhileTyping + tally.fixedAtEnd, fixed, "base-corpus.log \(name) 3.4 fixed")
    pinEqual(tally.fixedWhileTyping, whileTyping, "base-corpus.log \(name) 3.4 while-typing fixed")
    pinEqual(tally.missed, missed, "base-corpus.log \(name) 3.4 missed")
    pinEqual(tally.changedWrongly, 0, "base-corpus.log \(name) 3.4 changed to something else")
}

private func replay(_ rules: LayoutFixRules, _ name: String) -> WordEndTally {
    var tally = WordEndTally()
    for word in corpusWords(name) {
        tally.words += 1
        if case .change = rules.decideAtWordEnd(LayoutToken(rightLayout(word)), anchored: true, earlier: .none) {
            tally.wrongChanges += 1
        }
        guard let keys = wrongLayout(word) else { continue }
        let token = LayoutToken(keys)
        guard !token.keys.isEmpty else { continue }
        tally.wrongLayoutWords += 1
        let meant = String(word.dropFirst(token.leading.count).dropLast(token.trailing.count))
        switch rules.decideAtWordEnd(token, anchored: true, earlier: .none) {
        case .change(_, let text):
            if text == meant { tally.fixed += 1 } else { tally.changedWrongly += 1 }
        case .keep:
            tally.missed += 1
        }
    }
    return tally
}

private func replayWhileTyping(_ rules: LayoutFixRules, _ name: String) -> TypingTally {
    var tally = TypingTally()
    for word in corpusWords(name) {
        tally.words += 1
        if case .change = whileTyping(rightLayout(word), rules).decision {
            tally.wrongChanges += 1
        }
        guard let keys = wrongLayout(word) else { continue }
        let token = LayoutToken(keys)
        guard !token.keys.isEmpty else { continue }
        tally.wrongLayoutWords += 1
        let meant = String(word.dropFirst(token.leading.count).dropLast(token.trailing.count))
        let wrong = whileTyping(keys, rules)
        switch wrong.decision {
        case .change(_, let text) where text == meant:
            if wrong.at != nil { tally.fixedWhileTyping += 1 } else { tally.fixedAtEnd += 1 }
        case .change:
            tally.changedWrongly += 1
        case .keep:
            tally.missed += 1
        }
    }
    return tally
}

private func whileTyping(_ keys: [TypedKey], _ rules: LayoutFixRules) -> (at: Int?, decision: LayoutFixDecision) {
    let full = LayoutToken(keys)
    for end in stride(from: 1, through: keys.count, by: 1) {
        let token = LayoutToken(Array(keys[..<end]))
        guard token.trailing.isEmpty, !token.keys.isEmpty else { continue }
        if case .change(let target, _) = rules.decideWhileTyping(token, anchored: true, earlier: .none) {
            return (end, .change(to: target, text: LayoutFixPlanner.render(full.keys, in: target)))
        }
    }
    return (nil, rules.decideAtWordEnd(full, anchored: true, earlier: .none))
}

private func corpusWords(_ name: String) -> [String] {
    LayoutFixFixture.corpus(name)
        .split(separator: "\n")
        .filter { !$0.hasPrefix("#") && !$0.hasPrefix("@") }
        .flatMap { $0.split(whereSeparator: { $0 == " " }) }
        .map(String.init)
}

private func typedKey(_ typed: Character, shift: Bool) -> TypedKey {
    TypedKey(stroke: KeyStroke(keyCode: 0, rawFlags: shift ? LayoutFixFixture.shiftFlag : 0), isRepeat: false, typed: String(typed))
}

private func isHangul(_ character: Character) -> Bool {
    character.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } || HangulTwoSet.isJamo(character)
        || HangulTwoSet.typedJamo(String(character)) != String(character)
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

private func wrongLayout(_ word: String) -> [TypedKey]? {
    let hasHangul = word.contains(where: isHangul)
    let hasLatin = word.contains { $0.isASCII && $0.isLetter }
    guard hasHangul != hasLatin else { return nil }
    var keys: [TypedKey] = []
    for character in word {
        if isHangul(character) {
            for jamo in HangulTwoSet.typedJamo(String(character)) {
                guard let letter = HangulTwoSet.key(typing: jamo) else { return nil }
                keys.append(typedKey(letter, shift: letter.isUppercase))
            }
        } else if character.isASCII, character.isLetter {
            let jamo = LayoutFixFixture.jamoFor[character] ?? LayoutFixFixture.jamoFor[Character(character.lowercased())]!
            keys.append(typedKey(jamo, shift: character.isUppercase))
        } else {
            keys.append(typedKey(character, shift: false))
        }
    }
    return keys
}
