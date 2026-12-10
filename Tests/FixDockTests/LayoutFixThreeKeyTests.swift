// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
import XCTest
@testable import FixDock

// One test per configuration, so `swift test --parallel` runs them side by side.
final class LayoutFixThreeKeyTests: XCTestCase {
    func testToday() { checkConfiguration(configs[0], pinsMisses: true) }
    func testEnglishStartUpTo1000() { checkConfiguration(configs[1], pinsMisses: true) }
    func testEnglishStartUpTo5000() { checkConfiguration(configs[2], pinsMisses: false) }
    func testEnglishStartUpTo20000() { checkConfiguration(configs[3], pinsMisses: false) }
    func testFourKeysBothWays() { checkConfiguration(configs[4], pinsMisses: false) }
}

private func checkConfiguration(_ config: Config, pinsMisses: Bool) {
    let dictionary = systemDictionaryLines()
    if dictionary == nil {
        XCTFail("system dictionary is missing at /usr/share/dict/words; the dictionary pin is not skipped")
    }
    let lists = corpora.map { ($0, corpusWords($0)) }
    let rules = rules(for: config)
    var tallies: [String: Tally] = [:]
    var seenSides: Set<String> = []
    var gateFailed = false
    for (name, list) in lists {
        let tally = replay(list, rules)
        tallies[name] = tally
        for side in [Direction.ko, .en] where (tally.words[side] ?? 0) > 0 {
            let key = "\(config.name)|\(name)|\(side.rawValue)"
            seenSides.insert(key)
            guard let expected = sidePins.first(where: { $0.0 == config.name && $0.1 == name && $0.2 == side }) else {
                XCTFail("\(key) has no pin (update this pin only with a measured reason)")
                continue
            }
            pinSide(key, tally, side, expected.3)
            if name != "risk.txt", config.short != nil,
               (tally.wrongChanges[side] ?? 0) > 0 || (tally.changedWrongly[side] ?? 0) > 0 {
                gateFailed = true
            }
        }
    }
    if let expectedSweep = sweepPins.first(where: { $0.0 == config.name }) {
        pinSweep(config.name, measureSweep(rules, lists), expectedSweep.1, dictionary)
    } else {
        XCTFail("\(config.name) sweep has no pin")
    }
    for pin in sidePins where pin.0 == config.name && !seenSides.contains("\(pin.0)|\(pin.1)|\(pin.2.rawValue)") {
        XCTFail("\(pin.0) \(pin.1) \(pin.2.rawValue) was not measured (update this pin only with a measured reason)")
    }
    expect(!gateFailed, "GATE: \(config.name): a wrong change on the corpora with a 3-key configuration")
    if pinsMisses { pinMisses(config.name, tallies) }
}

private let corpora = ["sentences-ko.txt", "sentences-en.txt", "broad.txt", "risk.txt"]
private let systemDictionaryPath = "/usr/share/dict/words"

private struct Config {
    let name: String
    let short: Int?
    let korean: Int
    var english: Int? = nil
}

private let configs: [Config] = [
    Config(name: "today (M8 ABC only)", short: 3, korean: 5_000),
    Config(name: "M8c 2-Set en start <=1000", short: 3, korean: 5_000, english: 1_000),
    Config(name: "M8c 2-Set en start <=5000", short: 3, korean: 5_000, english: 5_000),
    Config(name: "M8c 2-Set en start <=20000", short: 3, korean: 5_000, english: 20_000),
    Config(name: "4 keys both ways", short: nil, korean: 0),
]

private enum Direction: String {
    case ko = "Korean meant"
    case en = "English meant"
}

private struct CorpusWord {
    let text: String
    let category: String
    var reason = ""
}

private struct SidePin {
    let words: Int
    let wrongChanges: Int
    let wrongAtKey3: Int
    let wrongLayout: Int
    let fixed: Int
    let whileTyping: Int
    let byKey: [Int: Int]
    let atEnd: Int
    let missed: Int
    let changedWrongly: Int
}

private struct SweepPin {
    let shiftedKept: Int
    let shiftedSyllable: Int
    let abcAt3: Int
    let abcAtEnd: Int
    let hangulAt3: Int
    let hangulAtEnd: Int
    let abcKeptButAt3: Int
    let syllableKeptButAt3: Int
    let slipVariants: Int
    let slipChanged: Int
    let slipAt3: Int
    let dictWords: Int
    let dictChanged: Int
    let dictAt3: Int
}

private struct MissPin {
    let missed: Int
    let reasons: [String: Int]
    let absent: Int
    let lookup: Int
}

private struct MeasuredSweep {
    var shiftedKept = 0
    var shiftedSyllable = 0
    var abcAt3 = 0
    var abcAtEnd = 0
    var hangulAt3 = 0
    var hangulAtEnd = 0
    var abcKeptButAt3 = 0
    var syllableKeptButAt3 = 0
    var slipVariants = 0
    var slipChanged = 0
    var slipAt3 = 0
    var dictWords = 0
    var dictChanged = 0
    var dictAt3 = 0
}

private let sidePins: [(String, String, Direction, SidePin)] = [
    ("today (M8 ABC only)", "sentences-ko.txt", .ko, SidePin(words: 1236, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 1228, fixed: 1127, whileTyping: 968, byKey: [3: 331, 4: 607, 5: 29, 6: 1], atEnd: 159, missed: 101, changedWrongly: 0)),
    ("today (M8 ABC only)", "sentences-ko.txt", .en, SidePin(words: 19, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 16, fixed: 12, whileTyping: 6, byKey: [3: 1, 4: 4, 5: 1], atEnd: 6, missed: 4, changedWrongly: 0)),
    ("today (M8 ABC only)", "sentences-en.txt", .en, SidePin(words: 921, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 896, fixed: 782, whileTyping: 514, byKey: [3: 3, 4: 498, 5: 11, 7: 2], atEnd: 268, missed: 114, changedWrongly: 0)),
    ("today (M8 ABC only)", "broad.txt", .ko, SidePin(words: 495, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 487, fixed: 434, whileTyping: 384, byKey: [3: 122, 4: 247, 5: 15], atEnd: 50, missed: 53, changedWrongly: 0)),
    ("today (M8 ABC only)", "broad.txt", .en, SidePin(words: 341, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 333, fixed: 281, whileTyping: 167, byKey: [3: 1, 4: 159, 5: 5, 7: 2], atEnd: 114, missed: 52, changedWrongly: 0)),
    ("today (M8 ABC only)", "risk.txt", .ko, SidePin(words: 246, wrongChanges: 6, wrongAtKey3: 0, wrongLayout: 246, fixed: 134, whileTyping: 71, byKey: [3: 67, 4: 4], atEnd: 63, missed: 111, changedWrongly: 1)),
    ("today (M8 ABC only)", "risk.txt", .en, SidePin(words: 531, wrongChanges: 14, wrongAtKey3: 7, wrongLayout: 531, fixed: 323, whileTyping: 122, byKey: [3: 6, 4: 111, 5: 5], atEnd: 201, missed: 208, changedWrongly: 0)),
    ("M8c 2-Set en start <=1000", "sentences-ko.txt", .ko, SidePin(words: 1236, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 1228, fixed: 1127, whileTyping: 968, byKey: [3: 331, 4: 607, 5: 29, 6: 1], atEnd: 159, missed: 101, changedWrongly: 0)),
    ("M8c 2-Set en start <=1000", "sentences-ko.txt", .en, SidePin(words: 19, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 16, fixed: 12, whileTyping: 6, byKey: [3: 2, 4: 3, 5: 1], atEnd: 6, missed: 4, changedWrongly: 0)),
    ("M8c 2-Set en start <=1000", "sentences-en.txt", .en, SidePin(words: 921, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 896, fixed: 783, whileTyping: 552, byKey: [3: 151, 4: 388, 5: 11, 7: 2], atEnd: 231, missed: 113, changedWrongly: 0)),
    ("M8c 2-Set en start <=1000", "broad.txt", .ko, SidePin(words: 495, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 487, fixed: 434, whileTyping: 384, byKey: [3: 122, 4: 247, 5: 15], atEnd: 50, missed: 53, changedWrongly: 0)),
    ("M8c 2-Set en start <=1000", "broad.txt", .en, SidePin(words: 341, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 333, fixed: 283, whileTyping: 181, byKey: [3: 57, 4: 117, 5: 5, 7: 2], atEnd: 102, missed: 50, changedWrongly: 0)),
    ("M8c 2-Set en start <=1000", "risk.txt", .ko, SidePin(words: 246, wrongChanges: 6, wrongAtKey3: 0, wrongLayout: 246, fixed: 134, whileTyping: 71, byKey: [3: 67, 4: 4], atEnd: 63, missed: 111, changedWrongly: 1)),
    ("M8c 2-Set en start <=1000", "risk.txt", .en, SidePin(words: 531, wrongChanges: 14, wrongAtKey3: 7, wrongLayout: 531, fixed: 324, whileTyping: 161, byKey: [3: 61, 4: 95, 5: 5], atEnd: 163, missed: 207, changedWrongly: 0)),
    ("M8c 2-Set en start <=5000", "sentences-ko.txt", .ko, SidePin(words: 1236, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 1228, fixed: 1127, whileTyping: 968, byKey: [3: 331, 4: 607, 5: 29, 6: 1], atEnd: 159, missed: 101, changedWrongly: 0)),
    ("M8c 2-Set en start <=5000", "sentences-ko.txt", .en, SidePin(words: 19, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 16, fixed: 12, whileTyping: 6, byKey: [3: 2, 4: 3, 5: 1], atEnd: 6, missed: 4, changedWrongly: 0)),
    ("M8c 2-Set en start <=5000", "sentences-en.txt", .en, SidePin(words: 921, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 896, fixed: 785, whileTyping: 555, byKey: [3: 182, 4: 360, 5: 11, 7: 2], atEnd: 230, missed: 111, changedWrongly: 0)),
    ("M8c 2-Set en start <=5000", "broad.txt", .ko, SidePin(words: 495, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 487, fixed: 434, whileTyping: 384, byKey: [3: 122, 4: 247, 5: 15], atEnd: 50, missed: 53, changedWrongly: 0)),
    ("M8c 2-Set en start <=5000", "broad.txt", .en, SidePin(words: 341, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 333, fixed: 283, whileTyping: 182, byKey: [3: 74, 4: 101, 5: 5, 7: 2], atEnd: 101, missed: 50, changedWrongly: 0)),
    ("M8c 2-Set en start <=5000", "risk.txt", .ko, SidePin(words: 246, wrongChanges: 6, wrongAtKey3: 0, wrongLayout: 246, fixed: 134, whileTyping: 71, byKey: [3: 67, 4: 4], atEnd: 63, missed: 111, changedWrongly: 1)),
    ("M8c 2-Set en start <=5000", "risk.txt", .en, SidePin(words: 531, wrongChanges: 14, wrongAtKey3: 7, wrongLayout: 531, fixed: 329, whileTyping: 178, byKey: [3: 88, 4: 85, 5: 5], atEnd: 151, missed: 202, changedWrongly: 0)),
    ("M8c 2-Set en start <=20000", "sentences-ko.txt", .ko, SidePin(words: 1236, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 1228, fixed: 1127, whileTyping: 968, byKey: [3: 331, 4: 607, 5: 29, 6: 1], atEnd: 159, missed: 101, changedWrongly: 0)),
    ("M8c 2-Set en start <=20000", "sentences-ko.txt", .en, SidePin(words: 19, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 16, fixed: 12, whileTyping: 6, byKey: [3: 2, 4: 3, 5: 1], atEnd: 6, missed: 4, changedWrongly: 0)),
    ("M8c 2-Set en start <=20000", "sentences-en.txt", .en, SidePin(words: 921, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 896, fixed: 785, whileTyping: 557, byKey: [3: 196, 4: 348, 5: 11, 7: 2], atEnd: 228, missed: 111, changedWrongly: 0)),
    ("M8c 2-Set en start <=20000", "broad.txt", .ko, SidePin(words: 495, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 487, fixed: 434, whileTyping: 384, byKey: [3: 122, 4: 247, 5: 15], atEnd: 50, missed: 53, changedWrongly: 0)),
    ("M8c 2-Set en start <=20000", "broad.txt", .en, SidePin(words: 341, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 333, fixed: 283, whileTyping: 182, byKey: [3: 75, 4: 100, 5: 5, 7: 2], atEnd: 101, missed: 50, changedWrongly: 0)),
    ("M8c 2-Set en start <=20000", "risk.txt", .ko, SidePin(words: 246, wrongChanges: 6, wrongAtKey3: 0, wrongLayout: 246, fixed: 134, whileTyping: 71, byKey: [3: 67, 4: 4], atEnd: 63, missed: 111, changedWrongly: 1)),
    ("M8c 2-Set en start <=20000", "risk.txt", .en, SidePin(words: 531, wrongChanges: 14, wrongAtKey3: 7, wrongLayout: 531, fixed: 333, whileTyping: 185, byKey: [3: 98, 4: 82, 5: 5], atEnd: 148, missed: 198, changedWrongly: 0)),
    ("4 keys both ways", "sentences-ko.txt", .ko, SidePin(words: 1236, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 1228, fixed: 1126, whileTyping: 900, byKey: [4: 861, 5: 38, 6: 1], atEnd: 226, missed: 102, changedWrongly: 0)),
    ("4 keys both ways", "sentences-ko.txt", .en, SidePin(words: 19, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 16, fixed: 12, whileTyping: 5, byKey: [4: 4, 5: 1], atEnd: 7, missed: 4, changedWrongly: 0)),
    ("4 keys both ways", "sentences-en.txt", .en, SidePin(words: 921, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 896, fixed: 782, whileTyping: 512, byKey: [4: 499, 5: 11, 7: 2], atEnd: 270, missed: 114, changedWrongly: 0)),
    ("4 keys both ways", "broad.txt", .ko, SidePin(words: 495, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 487, fixed: 434, whileTyping: 359, byKey: [4: 336, 5: 23], atEnd: 75, missed: 53, changedWrongly: 0)),
    ("4 keys both ways", "broad.txt", .en, SidePin(words: 341, wrongChanges: 0, wrongAtKey3: 0, wrongLayout: 333, fixed: 281, whileTyping: 166, byKey: [4: 159, 5: 5, 7: 2], atEnd: 115, missed: 52, changedWrongly: 0)),
    ("4 keys both ways", "risk.txt", .ko, SidePin(words: 246, wrongChanges: 6, wrongAtKey3: 0, wrongLayout: 246, fixed: 129, whileTyping: 9, byKey: [4: 9], atEnd: 120, missed: 116, changedWrongly: 1)),
    ("4 keys both ways", "risk.txt", .en, SidePin(words: 531, wrongChanges: 14, wrongAtKey3: 0, wrongLayout: 531, fixed: 323, whileTyping: 116, byKey: [4: 111, 5: 5], atEnd: 207, missed: 208, changedWrongly: 0)),
]

private let sweepPins: [(String, SweepPin)] = [
    ("today (M8 ABC only)", SweepPin(shiftedKept: 1, shiftedSyllable: 0, abcAt3: 143, abcAtEnd: 349, hangulAt3: 14, hangulAtEnd: 1105, abcKeptButAt3: 3, syllableKeptButAt3: 0, slipVariants: 15171, slipChanged: 154, slipAt3: 0, dictWords: 210626, dictChanged: 348, dictAt3: 49)),
    ("M8c 2-Set en start <=1000", SweepPin(shiftedKept: 131, shiftedSyllable: 12, abcAt3: 143, abcAtEnd: 349, hangulAt3: 186, hangulAtEnd: 1105, abcKeptButAt3: 3, syllableKeptButAt3: 0, slipVariants: 15171, slipChanged: 154, slipAt3: 0, dictWords: 210626, dictChanged: 348, dictAt3: 49)),
    ("M8c 2-Set en start <=5000", SweepPin(shiftedKept: 355, shiftedSyllable: 26, abcAt3: 143, abcAtEnd: 349, hangulAt3: 400, hangulAtEnd: 1105, abcKeptButAt3: 3, syllableKeptButAt3: 0, slipVariants: 15171, slipChanged: 154, slipAt3: 0, dictWords: 210626, dictChanged: 348, dictAt3: 49)),
    ("M8c 2-Set en start <=20000", SweepPin(shiftedKept: 806, shiftedSyllable: 66, abcAt3: 143, abcAtEnd: 349, hangulAt3: 755, hangulAtEnd: 1105, abcKeptButAt3: 3, syllableKeptButAt3: 0, slipVariants: 15171, slipChanged: 154, slipAt3: 0, dictWords: 210626, dictChanged: 348, dictAt3: 49)),
    ("4 keys both ways", SweepPin(shiftedKept: 0, shiftedSyllable: 0, abcAt3: 0, abcAtEnd: 349, hangulAt3: 0, hangulAtEnd: 1105, abcKeptButAt3: 0, syllableKeptButAt3: 0, slipVariants: 15171, slipChanged: 154, slipAt3: 0, dictWords: 210626, dictChanged: 316, dictAt3: 0)),
]

private let missPins: [(String, String, Direction, MissPin)] = [
    ("today (M8 ABC only)", "sentences-ko.txt", .ko, MissPin(missed: 101, reasons: ["n10": 52, "n2": 27, "n6": 10, "c13": 12], absent: 29, lookup: 2)),
    ("today (M8 ABC only)", "sentences-ko.txt", .en, MissPin(missed: 4, reasons: ["n2": 3, "n4": 1], absent: 4, lookup: 0)),
    ("today (M8 ABC only)", "sentences-en.txt", .en, MissPin(missed: 114, reasons: ["n6": 27, "n1": 24, "n10": 24, "n3": 10, "n4": 6, "n2": 4, "n8": 4, "n7": 2, "c13": 13], absent: 46, lookup: 5)),
    ("today (M8 ABC only)", "broad.txt", .ko, MissPin(missed: 53, reasons: ["n10": 26, "n2": 14, "n6": 4, "n8": 3, "c13": 6], absent: 19, lookup: 5)),
    ("today (M8 ABC only)", "broad.txt", .en, MissPin(missed: 52, reasons: ["n3": 12, "n1": 10, "n6": 7, "n8": 5, "n2": 4, "n10": 4, "n7": 3, "typedIsAWord": 1, "c13": 6], absent: 33, lookup: 7)),
    ("M8c 2-Set en start <=1000", "sentences-ko.txt", .ko, MissPin(missed: 101, reasons: ["n10": 52, "n2": 27, "n6": 10, "c13": 12], absent: 29, lookup: 2)),
    ("M8c 2-Set en start <=1000", "sentences-ko.txt", .en, MissPin(missed: 4, reasons: ["n2": 3, "n4": 1], absent: 4, lookup: 0)),
    ("M8c 2-Set en start <=1000", "sentences-en.txt", .en, MissPin(missed: 113, reasons: ["n6": 27, "n10": 24, "n1": 23, "n3": 10, "n4": 6, "n8": 4, "n2": 4, "n7": 2, "c13": 13], absent: 45, lookup: 5)),
    ("M8c 2-Set en start <=1000", "broad.txt", .ko, MissPin(missed: 53, reasons: ["n10": 26, "n2": 14, "n6": 4, "n8": 3, "c13": 6], absent: 19, lookup: 5)),
    ("M8c 2-Set en start <=1000", "broad.txt", .en, MissPin(missed: 50, reasons: ["n3": 12, "n1": 9, "n6": 7, "n10": 4, "n8": 4, "n2": 4, "n7": 3, "typedIsAWord": 1, "c13": 6], absent: 31, lookup: 6)),
]

private func pinEqual(_ measured: Int, _ expected: Int, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(measured, expected, "\(what) (update this pin only with a measured reason)", file: file, line: line)
}

private func pinSide(_ label: String, _ tally: Tally, _ side: Direction, _ expected: SidePin) {
    pinEqual(tally.words[side] ?? 0, expected.words, "base-3key.log \(label) words")
    pinEqual(tally.wrongChanges[side] ?? 0, expected.wrongChanges, "base-3key.log \(label) right-layout wrong changes")
    pinEqual(tally.wrongAtKey3[side] ?? 0, expected.wrongAtKey3, "base-3key.log \(label) wrong changes at key 3")
    pinEqual(tally.wrongLayout[side] ?? 0, expected.wrongLayout, "base-3key.log \(label) wrong-layout words")
    let early = tally.fixedWhileTyping[side] ?? 0
    let end = tally.fixedAtEnd[side] ?? 0
    pinEqual(early + end, expected.fixed, "base-3key.log \(label) fixed")
    pinEqual(early, expected.whileTyping, "base-3key.log \(label) while typing")
    pinEqual(end, expected.atEnd, "base-3key.log \(label) at end")
    pinEqual((tally.missed[side] ?? []).count, expected.missed, "base-3key.log \(label) missed")
    pinEqual(tally.changedWrongly[side] ?? 0, expected.changedWrongly, "base-3key.log \(label) changed wrongly")
    XCTAssertEqual(tally.fixedAtKey[side] ?? [:], expected.byKey, "base-3key.log \(label) by key (update this pin only with a measured reason)")
}

private func pinSweep(_ name: String, _ measured: MeasuredSweep, _ expected: SweepPin, _ dictionary: [Substring]?) {
    pinEqual(measured.shiftedKept, expected.shiftedKept, "base-3key.log \(name) shifted kept at end but changed at key 3")
    pinEqual(measured.shiftedSyllable, expected.shiftedSyllable, "base-3key.log \(name) shifted with a whole syllable")
    pinEqual(measured.abcAt3, expected.abcAt3, "base-3key.log \(name) ABC change at key 3")
    pinEqual(measured.abcAtEnd, expected.abcAtEnd, "base-3key.log \(name) ABC change at word end")
    pinEqual(measured.hangulAt3, expected.hangulAt3, "base-3key.log \(name) 2-Set change at key 3")
    pinEqual(measured.hangulAtEnd, expected.hangulAtEnd, "base-3key.log \(name) 2-Set change at word end")
    pinEqual(measured.abcKeptButAt3, expected.abcKeptButAt3, "base-3key.log \(name) ABC kept at end but changed at key 3")
    pinEqual(measured.syllableKeptButAt3, expected.syllableKeptButAt3, "base-3key.log \(name) whole syllables kept at end but changed at key 3")
    pinEqual(measured.slipVariants, expected.slipVariants, "base-3key.log \(name) Korean slip variants")
    pinEqual(measured.slipChanged, expected.slipChanged, "base-3key.log \(name) Korean slips changed while typed")
    pinEqual(measured.slipAt3, expected.slipAt3, "base-3key.log \(name) Korean slips at key 3")
    guard dictionary != nil else { return }
    pinEqual(measured.dictWords, expected.dictWords, "base-3key.log \(name) dictionary words")
    pinEqual(measured.dictChanged, expected.dictChanged, "base-3key.log \(name) dictionary changed while typed")
    pinEqual(measured.dictAt3, expected.dictAt3, "base-3key.log \(name) dictionary at key 3")
}

private func pinMisses(_ configName: String, _ tallies: [String: Tally]) {
    for name in corpora where name != "risk.txt" {
        let tally = tallies[name]!
        for side in [Direction.ko, .en] {
            let missed = tally.missed[side] ?? []
            let label = "base-3key.log \(configName) \(name) \(side.rawValue)"
            guard let expected = missPins.first(where: { $0.0 == configName && $0.1 == name && $0.2 == side }) else {
                pinEqual(missed.count, 0, "\(label) missed")
                continue
            }
            var reasons: [String: Int] = [:]
            for word in missed { reasons[word.reason, default: 0] += 1 }
            let absent = missed.filter { !inList($0.text) }
            let lookup = absent.filter { !shapeReasons.contains($0.reason) }
            pinEqual(missed.count, expected.3.missed, "\(label) missed")
            pinEqual(absent.count, expected.3.absent, "\(label) not in the list")
            pinEqual(lookup.count, expected.3.lookup, "\(label) kept by a lookup rule")
            XCTAssertEqual(reasons, expected.3.reasons, "\(label) miss reasons (update this pin only with a measured reason)")
        }
    }
}

private func rules(for config: Config) -> LayoutFixRules {
    var thresholds = LayoutFixThresholds()
    thresholds.shortKeysWhileTyping = config.short
    thresholds.shortWhileTypingKoreanRank = config.korean
    thresholds.shortWhileTypingEnglishRank = config.english
    return LayoutFixRules(latin: LayoutFixFixture.latin, hangul: LayoutFixFixture.hangul, thresholds: thresholds)
}

private struct Tally {
    var words: [Direction: Int] = [:]
    var wrongChanges: [Direction: Int] = [:]
    var wrongAtKey3: [Direction: Int] = [:]
    var wrongLayout: [Direction: Int] = [:]
    var fixedWhileTyping: [Direction: Int] = [:]
    var fixedAtKey: [Direction: [Int: Int]] = [:]
    var fixedAtEnd: [Direction: Int] = [:]
    var changedWrongly: [Direction: Int] = [:]
    var missed: [Direction: [CorpusWord]] = [:]
}

private func replay(_ list: [CorpusWord], _ rules: LayoutFixRules) -> Tally {
    var tally = Tally()
    for word in list {
        let side = direction(word.text)
        tally.words[side, default: 0] += 1
        let right = whileTyping(rightLayout(word.text), rules)
        if case .change = right.decision {
            tally.wrongChanges[side, default: 0] += 1
            if right.at == 3 { tally.wrongAtKey3[side, default: 0] += 1 }
        }
        guard let keys = wrongLayout(word.text) else { continue }
        let token = LayoutToken(keys)
        guard !token.keys.isEmpty else { continue }
        tally.wrongLayout[side, default: 0] += 1
        let meant = String(word.text.dropFirst(token.leading.count).dropLast(token.trailing.count))
        let wrong = whileTyping(keys, rules)
        switch wrong.decision {
        case .change(_, let text) where text == meant:
            if let at = wrong.at {
                tally.fixedWhileTyping[side, default: 0] += 1
                tally.fixedAtKey[side, default: [:]][at, default: 0] += 1
            } else {
                tally.fixedAtEnd[side, default: 0] += 1
            }
        case .change:
            tally.changedWrongly[side, default: 0] += 1
        case .keep(let reason):
            tally.missed[side, default: []].append(CorpusWord(text: meant, category: word.category, reason: "\(reason)"))
        }
    }
    return tally
}

private func measureSweep(_ rules: LayoutFixRules, _ lists: [(String, [CorpusWord])]) -> MeasuredSweep {
    var measured = MeasuredSweep()
    let letters = Array("abcdefghijklmnopqrstuvwxyz")
    for a in letters {
        for b in letters {
            for c in letters {
                let ascii = String([a, b, c])
                let latinKeys = ascii.map { typedKey($0, shift: false) }
                let latinToken = LayoutToken(latinKeys)
                let latinWhile = rules.decideWhileTyping(latinToken, anchored: true, earlier: .none)
                let latinEnd = rules.decideAtWordEnd(latinToken, anchored: true, earlier: .none)
                if case .change = latinWhile {
                    measured.abcAt3 += 1
                    if case .keep = latinEnd { measured.abcKeptButAt3 += 1 }
                }
                if case .change = latinEnd { measured.abcAtEnd += 1 }
                let jamoKeys = ascii.map { typedKey(LayoutFixFixture.jamoFor[$0]!, shift: false) }
                let jamoToken = LayoutToken(jamoKeys)
                let hangulWhile = rules.decideWhileTyping(jamoToken, anchored: true, earlier: .none)
                let hangulEnd = rules.decideAtWordEnd(jamoToken, anchored: true, earlier: .none)
                if case .change = hangulWhile {
                    measured.hangulAt3 += 1
                    let composed = HangulTwoSet.hangul(fromKeySpace: ascii)
                    if composed.unicodeScalars.allSatisfy({ (0xAC00...0xD7A3).contains($0.value) }), case .keep = hangulEnd {
                        measured.syllableKeptButAt3 += 1
                    }
                }
                if case .change = hangulEnd { measured.hangulAtEnd += 1 }
            }
        }
    }
    let shiftedLetters = Array("abcdefghijklmnopqrstuvwxyzQWERTOP")
    for a in shiftedLetters {
        for b in shiftedLetters {
            for c in shiftedLetters {
                let keys = String([a, b, c])
                let jamoKeys = keys.map { typedKey(LayoutFixFixture.jamoFor[$0]!, shift: $0.isUppercase) }
                let token = LayoutToken(jamoKeys)
                guard case .change = rules.decideWhileTyping(token, anchored: true, earlier: .none),
                      case .keep = rules.decideAtWordEnd(token, anchored: true, earlier: .none) else { continue }
                measured.shiftedKept += 1
                let composed = HangulTwoSet.hangul(fromKeySpace: keys)
                if composed.unicodeScalars.contains(where: { (0xAC00...0xD7A3).contains($0.value) }) {
                    measured.shiftedSyllable += 1
                }
            }
        }
    }
    for (name, list) in lists where name != "risk.txt" {
        for word in list where direction(word.text) == .ko {
            let keys = rightLayout(word.text)
            guard keys.count >= 4, keys.allSatisfy({ $0.typed.first.map(HangulTwoSet.isJamo) ?? false }) else { continue }
            var variants: [[TypedKey]] = []
            for i in 0..<4 {
                var dropped = keys
                dropped.remove(at: i)
                variants.append(dropped)
                var doubled = keys
                doubled.insert(keys[i], at: i)
                variants.append(doubled)
                if i + 1 < keys.count {
                    var swapped = keys
                    swapped.swapAt(i, i + 1)
                    variants.append(swapped)
                }
            }
            for variant in variants {
                measured.slipVariants += 1
                guard let at = whileTyping(variant, rules).at else { continue }
                measured.slipChanged += 1
                if at == 3 { measured.slipAt3 += 1 }
            }
        }
    }
    if let lines = systemDictionaryLines() {
        for line in lines {
            let word = String(line)
            guard word.count >= 3, word.allSatisfy({ $0.isASCII && $0.isLowercase }) else { continue }
            measured.dictWords += 1
            if let at = whileTyping(rightLayout(word), rules).at {
                measured.dictChanged += 1
                if at == 3 { measured.dictAt3 += 1 }
            }
        }
    }
    return measured
}

private func systemDictionaryLines() -> [Substring]? {
    guard let text = try? String(contentsOfFile: systemDictionaryPath, encoding: .utf8) else { return nil }
    return text.split(separator: "\n")
}

private let particles = ["은", "는", "이", "가", "을", "를", "에", "의", "도", "로", "와", "과", "만", "에서", "으로", "에게", "한테",
                         "까지", "부터", "처럼", "보다", "이나", "나", "랑", "이랑", "요", "이요", "야", "이야"]
private let shapeReasons: Set<String> = ["n1", "n2", "n3", "n4", "n5", "n12", "n10"]

private func inList(_ meant: String) -> Bool {
    if meant.contains(where: isHangul) {
        func known(_ text: String) -> Bool {
            guard let keys = HangulTwoSet.keySpace(ofHangul: text) else { return false }
            return LayoutFixFixture.hangul.rank(of: Array(keys.utf8)) != nil
        }
        if known(meant) { return true }
        return particles.contains { meant.count > $0.count && meant.hasSuffix($0) && known(String(meant.dropLast($0.count))) }
    }
    return LayoutFixFixture.latin.rank(of: Array(meant.lowercased().utf8)) != nil
}

private func corpusWords(_ name: String) -> [CorpusWord] {
    var category = name
    var out: [CorpusWord] = []
    for line in LayoutFixFixture.corpus(name).split(separator: "\n") {
        if line.hasPrefix("# category:") {
            category = line.dropFirst(11).trimmingCharacters(in: .whitespaces)
            continue
        }
        if line.hasPrefix("#") || line.hasPrefix("@") { continue }
        for word in line.split(separator: " ") {
            out.append(CorpusWord(text: String(word), category: category))
        }
    }
    return out
}

private func direction(_ word: String) -> Direction {
    word.contains(where: isHangul) ? .ko : .en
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
