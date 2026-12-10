// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
import XCTest
@testable import FixDock

/// What the layout fix tests share: the app's own word lists, read from
/// Resources/Lexicon in this checkout, the corpora in Corpus/, and the 2-Set
/// key table. Each test file keeps its own key helpers private.
enum LayoutFixFixture {
    static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func text(_ relativePath: String) -> String {
        guard let text = try? String(contentsOf: repository.appendingPathComponent(relativePath), encoding: .utf8) else {
            preconditionFailure("cannot read \(relativePath)")
        }
        return text
    }

    static func corpus(_ name: String) -> String {
        text("Tests/FixDockTests/Corpus/\(name)")
    }

    static let thresholds = LayoutFixThresholds()
    static let enText = text("Resources/Lexicon/en.txt")
    static let koText = text("Resources/Lexicon/ko.txt")
    static let latin = lexicon(enText, .latin, whileTypingMaxRank: thresholds.whileTypingMaxRank)
    static let hangul = lexicon(koText, .hangul2, whileTypingMaxRank: thresholds.whileTypingMaxRank)

    static func lexicon(_ text: String, _ language: TypedSource, whileTypingMaxRank: Int) -> Lexicon {
        guard let lexicon = Lexicon.load(text, as: language, whileTypingMaxRank: whileTypingMaxRank) else {
            preconditionFailure("the \(language) list did not load")
        }
        return lexicon
    }

    /// The jamo each QWERTY letter types on 2-Set; the seven capitals are the shifted jamo.
    static let jamoFor: [Character: Character] = [
        "q": "ㅂ", "w": "ㅈ", "e": "ㄷ", "r": "ㄱ", "t": "ㅅ", "y": "ㅛ", "u": "ㅕ", "i": "ㅑ", "o": "ㅐ", "p": "ㅔ",
        "a": "ㅁ", "s": "ㄴ", "d": "ㅇ", "f": "ㄹ", "g": "ㅎ", "h": "ㅗ", "j": "ㅓ", "k": "ㅏ", "l": "ㅣ",
        "z": "ㅋ", "x": "ㅌ", "c": "ㅊ", "v": "ㅍ", "b": "ㅠ", "n": "ㅜ", "m": "ㅡ",
        "Q": "ㅃ", "W": "ㅉ", "E": "ㄸ", "R": "ㄲ", "T": "ㅆ", "O": "ㅒ", "P": "ㅖ",
    ]
    static let shiftFlag: UInt64 = 1 << 17
    static let optionFlag: UInt64 = 1 << 19
}

/// One fixture check: a false `ok` fails the running test with `what`.
func expect(_ ok: Bool, _ what: @autoclosure () -> String, file: StaticString = #filePath, line: UInt = #line) {
    if !ok { XCTFail(what(), file: file, line: line) }
}
