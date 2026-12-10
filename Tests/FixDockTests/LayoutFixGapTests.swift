// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
import XCTest
@testable import FixDock

final class LayoutFixGapTests: XCTestCase {
    override func setUp() {
        super.setUp()
        executionTimeAllowance = 3600
    }

    func testWordEndGapsClosed() {
        assertGapsClosed(.wordEnd, right: 77)
    }

    func testWhileTypingGapsClosed() {
        assertGapsClosed(.whileTyping, right: 76)
    }
}

/// G1 capitals on 2-Set, G2 a pushed syllable, G3 a kept pair, G4 Shift for a
/// double consonant, G5 a consonant chat tail.
private let layoutFixGaps: [Int: String] = [
    9: "G1", 11: "G1", 51: "G1", 52: "G1",
    13: "G2",
    41: "G3",
    66: "G4", 67: "G4", 68: "G4", 82: "G4", 83: "G4", 84: "G4",
    60: "G5", 75: "G5",
]

private struct LayoutFixGapCase {
    let id: Int
    let category: String
    let start: TypedSource
    let keys: String
    let expected: String
}

private func pinGap(_ measured: Int, _ expected: Int, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(measured, expected, "\(what) (update this pin only with a measured reason)", file: file, line: line)
}

private func layoutFixJSONString(_ field: Substring) -> String {
    guard let value = try? JSONSerialization.jsonObject(with: Data(field.utf8), options: [.fragmentsAllowed]),
          let text = value as? String else {
        preconditionFailure("gap field is not a JSON string")
    }
    return text
}

private func layoutFixGapCases() -> [LayoutFixGapCase] {
    LayoutFixFixture.corpus("gap-cases.tsv").split(separator: "\n").filter { !$0.hasPrefix("#") }.map { line in
        let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
        return LayoutFixGapCase(id: Int(fields[0])!, category: String(fields[1]),
                                 start: fields[2] == "ABC" ? .latin : .hangul2,
                                 keys: layoutFixJSONString(fields[3]), expected: layoutFixJSONString(fields[4]))
    }
}

private func layoutFixGapBaseline() -> [String: String] {
    var out: [String: String] = [:]
    for line in LayoutFixFixture.corpus("gap-baseline.txt").split(separator: "\n") where !line.hasPrefix("#") {
        let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
        precondition(fields.count == 3, "bad gap baseline line")
        out["\(fields[0]) \(fields[1])"] = layoutFixJSONString(fields[2])
    }
    return out
}

private func layoutFixGapPlay(_ item: LayoutFixGapCase, _ mode: LayoutFixSimMode) -> String {
    var live = LayoutFixLive(mode, replaysReturn: true)
    live.source = item.start
    var rest = Substring(item.keys)
    while !rest.isEmpty {
        if rest.first == "{", let close = rest.firstIndex(of: "}") {
            switch rest[rest.index(after: rest.startIndex)..<close] {
            case "left": live.arrow(0x7B)
            case "right": live.arrow(0x7C)
            case "ret":
                live.press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 36, rawFlags: 0),
                                  isRepeat: false, characters: "\n"))
            default: preconditionFailure("unknown step in \(item.keys)")
            }
            rest = rest[rest.index(after: close)...]
        } else {
            live.type(String(rest.first!))
            rest = rest.dropFirst()
        }
    }
    return live.field.shown
}

private func assertGapsClosed(_ mode: LayoutFixSimMode, right pinnedRight: Int, file: StaticString = #filePath, line: UInt = #line) {
    let tag = mode == .wordEnd ? "wordEnd" : "whileTyping"
    let cases = layoutFixGapCases()
    let baseline = layoutFixGapBaseline()
    expect(cases.contains { $0.category == "reported" }, "reported category missing", file: file, line: line)
    for id in layoutFixGaps.keys {
        expect(cases.contains { $0.id == id }, "gap id \(id) missing", file: file, line: line)
    }
    var right = 0
    var failures = 0
    for item in cases {
        let got = layoutFixGapPlay(item, mode)
        if got == item.expected { right += 1 }
        if let gap = layoutFixGaps[item.id], got != item.expected {
            failures += 1
            expect(false, "#\(item.id) \(tag) \(gap) gap still open: \(got.debugDescription)", file: file, line: line)
        }
        guard let pinned = baseline["\(item.id) \(tag)"] else {
            failures += 1
            expect(false, "#\(item.id) \(tag) has no pinned outcome", file: file, line: line)
            continue
        }
        if got != pinned {
            failures += 1
            expect(false, "#\(item.id) \(tag) differs from pinned outcome: \(got.debugDescription), pinned \(pinned.debugDescription)",
                   file: file, line: line)
        }
    }
    pinGap(cases.count, 84, "gap cases", file: file, line: line)
    pinGap(baseline.count, 168, "pinned outcomes", file: file, line: line)
    pinGap(right, pinnedRight, "\(mode.rawValue) right", file: file, line: line)
    pinGap(failures, 0, "gaps closed, no regression", file: file, line: line)
}
