// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
import XCTest
@testable import FixDock

final class LayoutFixBroadTests: XCTestCase {
    override func setUp() {
        super.setUp()
        executionTimeAllowance = 3600
    }

    func testWordEndMatchesBaseline() {
        let result = layoutFixBroadMeasure(.wordEnd)
        assertBroadClean(result, "word end")
        pin(result.total.words, 836, "word end words")
        pin(result.total.wrongLayoutWords, 820, "word end wrong layout")
        pin(result.total.fixed, 694, "word end fixed")
        pin(result.total.missedCount, 126, "word end missed")
        pin(result.total.edits, 58, "word end edits")
        pin(result.total.editsFixed, 44, "word end edits fixed")
        pin(result.total.editsCorrect, 6, "word end already right")
        pin(result.total.editMisses.count, 8, "word end edits missed")
        pin(result.total.editAccepted.count, 0, "word end accepted @!")
        expect(result.total.editMisses.contains { $0.hasPrefix("{en}rkatk{click}gkqslek ->") },
               "D2: {en}rkatk{click}gkqslek is no word start after the click, so it stays as typed")
        assertBroadCategories(result, layoutFixBroadWordEndPins(), "word end")
    }

    func testWhileTypingMatchesBaseline() {
        let result = layoutFixBroadMeasure(.whileTyping)
        assertBroadClean(result, "3.4 on")
        pin(result.total.words, 836, "3.4 on words")
        pin(result.total.wrongLayoutWords, 820, "3.4 on wrong layout")
        pin(result.total.fixed, 725, "3.4 on fixed")
        pin(result.total.missedCount, 95, "3.4 on missed")
        pin(result.total.edits, 58, "3.4 on edits")
        pin(result.total.editsFixed, 48, "3.4 on edits fixed")
        pin(result.total.editsCorrect, 6, "3.4 on already right")
        pin(result.total.editMisses.count, 3, "3.4 on edits missed")
        pin(result.total.editAccepted.count, 0, "3.4 on accepted @!")
        assertBroadCategories(result, layoutFixBroadWhileTypingPins(), "3.4 on")
    }
}

private struct LayoutFixBroadTally {
    var words = 0
    var wrongChanges: [String] = []
    var wrongLayoutWords = 0
    var fixed = 0
    var missed: [String: [String]] = [:]
    var otherText: [String] = []
    var editsFixed = 0, editsCorrect = 0, edits = 0
    var editMisses: [String] = []
    var editWrong: [String] = []
    var editNative: [String] = []
    var editAccepted: [String] = []

    var missedCount: Int { missed.values.reduce(0) { $0 + $1.count } }
}

private struct LayoutFixBroadResult {
    var total: LayoutFixBroadTally
    var byCategory: [String: LayoutFixBroadTally]
    var simMismatch: [String]
}

private struct LayoutFixBroadCategoryPin {
    var fixed: Int
    var missed: Int
    var editsFixed: Int
}

private func pin(_ measured: Int, _ expected: Int, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(measured, expected, "\(what) (update this pin only with a measured reason)", file: file, line: line)
}

private func assertBroadClean(_ result: LayoutFixBroadResult, _ mode: String, file: StaticString = #filePath, line: UInt = #line) {
    pin(result.total.wrongChanges.count, 0, "\(mode) wrong changes", file: file, line: line)
    for change in result.total.wrongChanges { expect(false, "WRONG CHANGE \(change)", file: file, line: line) }
    pin(result.total.otherText.count, 0, "\(mode) other text", file: file, line: line)
    for change in result.total.otherText { expect(false, "OTHER TEXT \(change)", file: file, line: line) }
    pin(result.total.editWrong.count, 0, "\(mode) edit wrong", file: file, line: line)
    for change in result.total.editWrong { expect(false, "EDIT WRONG \(change)", file: file, line: line) }
    pin(result.simMismatch.count, 0, "\(mode) simulation mismatch", file: file, line: line)
    for mismatch in result.simMismatch {
        expect(false, "SIMULATION MISMATCH (the tool-off run did not type the word): \(mismatch)", file: file, line: line)
    }
}

private func assertBroadCategories(_ result: LayoutFixBroadResult, _ pins: [String: LayoutFixBroadCategoryPin], _ mode: String,
                                   file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(Set(result.byCategory.keys), Set(pins.keys),
                   "\(mode) categories (update this pin only with a measured reason)", file: file, line: line)
    for (category, expected) in pins {
        let tally = result.byCategory[category]
        pin(tally?.fixed ?? -1, expected.fixed, "\(category) \(mode) fixed", file: file, line: line)
        pin(tally?.missedCount ?? -1, expected.missed, "\(category) \(mode) missed", file: file, line: line)
        pin(tally?.editsFixed ?? -1, expected.editsFixed, "\(category) \(mode) edits fixed", file: file, line: line)
    }
}

/// base-broad.log, word end, per-category fixed / missed / edits fixed.
private func layoutFixBroadWordEndPins() -> [String: LayoutFixBroadCategoryPin] {
    [
        "everyday": .init(fixed: 121, missed: 9, editsFixed: 0),
        "counter": .init(fixed: 135, missed: 18, editsFixed: 0),
        "loanwords": .init(fixed: 71, missed: 0, editsFixed: 0),
        "names": .init(fixed: 56, missed: 3, editsFixed: 0),
        "english": .init(fixed: 175, missed: 24, editsFixed: 0),
        "technical": .init(fixed: 34, missed: 32, editsFixed: 0),
        "mixed": .init(fixed: 51, missed: 13, editsFixed: 0),
        "short": .init(fixed: 42, missed: 20, editsFixed: 0),
        "edits": .init(fixed: 0, missed: 0, editsFixed: 12),
        "code-switch": .init(fixed: 9, missed: 7, editsFixed: 28),
        "context": .init(fixed: 0, missed: 0, editsFixed: 4),
    ]
}

/// base-broad.log, 3.4 on, per-category fixed / missed / edits fixed.
private func layoutFixBroadWhileTypingPins() -> [String: LayoutFixBroadCategoryPin] {
    [
        "everyday": .init(fixed: 123, missed: 7, editsFixed: 0),
        "counter": .init(fixed: 138, missed: 15, editsFixed: 0),
        "loanwords": .init(fixed: 71, missed: 0, editsFixed: 0),
        "names": .init(fixed: 56, missed: 3, editsFixed: 0),
        "english": .init(fixed: 181, missed: 18, editsFixed: 0),
        "technical": .init(fixed: 48, missed: 18, editsFixed: 0),
        "mixed": .init(fixed: 55, missed: 9, editsFixed: 0),
        "short": .init(fixed: 42, missed: 20, editsFixed: 0),
        "edits": .init(fixed: 0, missed: 0, editsFixed: 16),
        "code-switch": .init(fixed: 11, missed: 5, editsFixed: 28),
        "context": .init(fixed: 0, missed: 0, editsFixed: 4),
    ]
}

private func layoutFixBroadCorpus() -> (categories: [String], lines: [String: [String]]) {
    var categories: [String] = []
    var lines: [String: [String]] = [:]
    var current = "uncategorised"
    for raw in LayoutFixFixture.corpus("broad.txt").split(separator: "\n", omittingEmptySubsequences: true) {
        let line = String(raw)
        if line.hasPrefix("# category:") {
            current = line.dropFirst("# category:".count).trimmingCharacters(in: .whitespaces)
            categories.append(current)
            continue
        }
        if line.hasPrefix("#") || line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
        lines[current, default: []].append(line)
    }
    return (categories, lines)
}

private func layoutFixBroadMeasure(_ mode: LayoutFixSimMode) -> LayoutFixBroadResult {
    let (categories, lines) = layoutFixBroadCorpus()
    var total = LayoutFixBroadTally()
    var byCategory: [String: LayoutFixBroadTally] = [:]
    var simMismatch: [String] = []
    for category in categories {
        var tally = LayoutFixBroadTally()
        for line in lines[category] ?? [] {
            if line.hasPrefix("@ ") || line.hasPrefix("@! ") {
                // '@! ': a wrong change accepted by design (D12), reported but not a failure.
                let accepted = line.hasPrefix("@! ")
                let parts = line.dropFirst(accepted ? 3 : 2).components(separatedBy: " => ")
                let script = parts[0], meant = parts[1].trimmingCharacters(in: .whitespaces) + " "
                let asTyped = layoutFixRunScript(script, .off).shown
                let native = layoutFixRunScript(script.replacingOccurrences(of: "{en}", with: "{tmp}")
                    .replacingOccurrences(of: "{ko}", with: "{en}").replacingOccurrences(of: "{tmp}", with: "{ko}"), .off).shown
                let result = layoutFixRunScript(script, mode)
                tally.edits += 1
                if result.shown == meant {
                    if asTyped == meant { tally.editsCorrect += 1 } else { tally.editsFixed += 1 }
                } else if result.shown == asTyped {
                    tally.editMisses.append("\(script) -> \"\(result.shown)\" [\(layoutFixDescribe(result.skips))]")
                } else if result.shown == native {
                    tally.editNative.append("\(script) -> \"\(result.shown)\" (the same keys typed in the right source give this; meant \"\(meant)\")")
                } else if accepted {
                    tally.editAccepted.append("\(script) -> \"\(result.shown)\" (as typed \"\(asTyped)\", meant \"\(meant)\")")
                } else {
                    tally.editWrong.append("\(script) -> \"\(result.shown)\" (as typed \"\(asTyped)\", meant \"\(meant)\")")
                }
                continue
            }
            let words = line.split(separator: " ").map(String.init)
            let right = layoutFixRunWords(words, mode, wrong: false)
            let rightOff = layoutFixRunWords(words, .off, wrong: false)
            for (index, word) in words.enumerated() {
                tally.words += 1
                if rightOff[index].delta != word + " " {
                    simMismatch.append("\(word) typed right shows \"\(rightOff[index].delta)\"")
                }
                if right[index].delta != rightOff[index].delta {
                    tally.wrongChanges.append("\(word) -> \(right[index].delta.trimmingCharacters(in: .whitespaces))  [line: \(line)]")
                }
            }
            guard words.contains(where: { layoutFixScript($0) != nil }) else { continue }
            let wrong = layoutFixRunWords(words, mode, wrong: true)
            let wrongOff = layoutFixRunWords(words, .off, wrong: true)
            for (index, word) in words.enumerated() {
                let got = wrong[index].delta, asTyped = wrongOff[index].delta
                if layoutFixScript(word) == nil {
                    if got != asTyped {
                        tally.wrongChanges.append("\(word) (typed right among wrong words) -> \(got)  [line: \(line)]")
                    }
                    continue
                }
                tally.wrongLayoutWords += 1
                if got == word + " " {
                    tally.fixed += 1
                } else if got == asTyped {
                    tally.missed[layoutFixDescribe(wrong[index].skips), default: []].append("\(word)(\(asTyped.trimmingCharacters(in: .whitespaces)))")
                } else {
                    tally.otherText.append("\(word): typed \"\(asTyped.trimmingCharacters(in: .whitespaces))\" -> \"\(got.trimmingCharacters(in: .whitespaces))\"")
                }
            }
        }
        byCategory[category] = tally
        total.words += tally.words
        total.wrongChanges += tally.wrongChanges
        total.wrongLayoutWords += tally.wrongLayoutWords
        total.fixed += tally.fixed
        total.otherText += tally.otherText
        total.edits += tally.edits
        total.editsFixed += tally.editsFixed
        total.editsCorrect += tally.editsCorrect
        total.editMisses += tally.editMisses
        total.editWrong += tally.editWrong
        total.editNative += tally.editNative
        total.editAccepted += tally.editAccepted
        for (reason, words) in tally.missed { total.missed[reason, default: []] += words }
    }
    return LayoutFixBroadResult(total: total, byCategory: byCategory, simMismatch: simMismatch)
}

private func layoutFixIsHangul(_ character: Character) -> Bool {
    character.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } || HangulTwoSet.isJamo(character)
}

private func layoutFixIsLatin(_ character: Character) -> Bool { character.isASCII && character.isLetter }

private func layoutFixSegments(_ word: String) -> [(keys: String, source: TypedSource?)] {
    var out: [(keys: String, source: TypedSource?)] = []
    for character in word {
        let keys: String, source: TypedSource?
        if HangulTwoSet.isJamo(character), let key = HangulTwoSet.key(typing: character) {
            (keys, source) = (String(key), .hangul2)
        } else if layoutFixIsHangul(character) {
            (keys, source) = (HangulTwoSet.keySpace(ofHangul: String(character)) ?? String(character), .hangul2)
        } else if layoutFixIsLatin(character) {
            (keys, source) = (String(character), .latin)
        } else {
            (keys, source) = (String(character), nil)
        }
        if let last = out.last, last.source == source || source == nil {
            out[out.count - 1].keys += keys
        } else {
            out.append((keys, source))
        }
    }
    return out
}

private func layoutFixScript(_ word: String) -> TypedSource? {
    let hangul = word.contains(where: layoutFixIsHangul), latin = word.contains(where: layoutFixIsLatin)
    return hangul == latin ? nil : (hangul ? .hangul2 : .latin)
}

private func layoutFixDescribe(_ skips: [LayoutFixSkip]) -> String {
    skips.isEmpty ? "no word end" : skips.map { skip -> String in
        switch skip {
        case .ignoredApp: return "ignoredApp"
        case .rule(let reason): return "\(reason)"
        case .stopped: return "stopped"
        }
    }.joined(separator: ",")
}

private func layoutFixRunWords(_ line: [String], _ mode: LayoutFixSimMode, wrong: Bool) -> [(delta: String, skips: [LayoutFixSkip])] {
    var live = LayoutFixLive(mode)
    var out: [(delta: String, skips: [LayoutFixSkip])] = []
    for word in line {
        let before = live.field.shown
        live.skips = []
        if wrong, let meant = layoutFixScript(word) {
            live.personSwitches(to: meant == .latin ? .hangul2 : .latin)
            live.type(layoutFixSegments(word).map(\.keys).joined())
        } else {
            for segment in layoutFixSegments(word) {
                if let source = segment.source { live.personSwitches(to: source) }
                live.type(segment.keys)
            }
        }
        live.type(" ")
        let shown = live.field.shown
        out.append((shown.hasPrefix(before) ? String(shown.dropFirst(before.count)) : "<earlier text changed: \(shown)>", live.skips))
    }
    // Rule C10 changes the word before once the next one ends, so each word
    // is judged by what the field finally shows in its place.
    let final = live.field.shown.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    if final.count == line.count + 1, final.last == "", !final.dropLast().contains("") {
        for index in out.indices { out[index].delta = final[index] + " " }
    }
    return out
}

private func layoutFixRunScript(_ script: String, _ mode: LayoutFixSimMode) -> (shown: String, skips: [LayoutFixSkip]) {
    var live = LayoutFixLive(mode)
    var rest = Substring(script)
    while !rest.isEmpty {
        if rest.first == "{", let close = rest.firstIndex(of: "}") {
            let name = rest[rest.index(after: rest.startIndex)..<close]
            switch name {
            case "ko", "tmp": live.personSwitches(to: .hangul2)
            case "en": live.personSwitches(to: .latin)
            case "bs": live.backspace()
            case "obs": live.optionBackspace()
            case "ca": live.commandA()
            case "left": live.arrow(0x7B)
            case "right": live.arrow(0x7C)
            case "click": live.click()
            default: preconditionFailure("unknown step {\(name)}")
            }
            rest = rest[rest.index(after: close)...]
        } else {
            live.type(String(rest.first!))
            rest = rest.dropFirst()
        }
    }
    live.type(" ")
    return (live.field.shown, live.skips)
}
