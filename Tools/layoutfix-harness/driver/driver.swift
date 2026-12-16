// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation

enum Marker {
    static let harness: Int64 = 0x4841524E45535331
    static let quitProtection: Int64 = 0x464958444F434B51
    static let textSnippet: Int64 = 0x464958444F434B53
    static let inputSwitch: Int64 = 0x464958444F434B48
    static let typingRelay: Int64 = 0x464958444F434B52
    static let scannerReceiver: Int64 = 0x464958444F434B42
    static let fixdock: Set<Int64> = [quitProtection, textSnippet, inputSwitch, typingRelay, scannerReceiver]
}

enum SourceID {
    static let abc = "com.apple.keylayout.ABC"
    static let us = "com.apple.keylayout.US"
    static let hangul2 = "com.apple.inputmethod.Korean.2SetKorean"
    static let known: Set<String> = [abc, us, hangul2]
}

enum BundleID {
    static let installed = "io.github.qaws81877.fixdock"
    static let dev = "io.github.qaws81877.fixdock.dev"
}

enum Posting {
    nonisolated(unsafe) static var calls = 0
}

struct PostedKey: Equatable {
    var virtualKey: UInt16
    var keyDown: Bool
    var unicode: String?
    var flagsZero: Bool
}

struct GuardFacts: Equatable {
    var frontmost: pid_t
    var probe: pid_t
    var focusedPID: pid_t?
    var identifier: String?
    var expected: String
}

enum GuardDecision: Equatable {
    case allow
    case abort(String)
}

enum WatchKind {
    case keyDown
    case mouseDown
    case other
}

struct CaseRecord {
    var suite: String
    var field: String
    var variant: String
    var payload: String
    var passed: Bool
}

struct SuitePlan: Equatable {
    var suite: String
    var repeats: Int
    var intervals: [Int]
    var fields: [String]
    var switchKey: UInt16?
    var target = "dev"
    /// Only the cases whose keys, without the end key, are one of these.
    var words: [String]?
}

struct Parsed {
    var command = ""
    var suite: String?
    var evidence: String?
    var repeats: Int?
    var intervals: [Int]?
    var fields: [String]?
    var switchKey: UInt16?
    var target: String?
    var words: [String]?
    var stateDir: String?
    var error: String?
}

struct ProbeEndpoint {
    var app: String
    var pid: pid_t
    var port: Int
}

struct E2Case {
    var keys: String
    var expect: String
    var source: String
}

enum Catalog {
    static let e1Payloads = ["한글", "안녕", "cary", "한글입니다"]
    static let e1Variants = ["a", "b", "c"]
    static let e1Fields = ["textarea", "contenteditable", "slate", "textview", "textfield"]
    static let e2Fields = ["slate", "contenteditable", "textarea", "textview"]
    static let e2: [E2Case] = [
        E2Case(keys: "dkssud ", expect: "안녕 ", source: SourceID.abc),
        E2Case(keys: "gksrmfdlqslek ", expect: "한글입니다 ", source: SourceID.abc),
        E2Case(keys: "cary ", expect: "cary ", source: SourceID.hangul2),
    ]
    static let v3: [E2Case] = {
        let spaced = e2 + [
            E2Case(keys: "pro ", expect: "pro ", source: SourceID.hangul2),
            E2Case(keys: "qldnlxkr ", expect: "비위탁 ", source: SourceID.abc),
        ]
        let returned = spaced.map { item in
            E2Case(keys: String(item.keys.dropLast()) + "\n", expect: String(item.expect.dropLast()) + "\n", source: item.source)
        }
        return spaced + returned
    }()
    static func cases(for suite: String) -> [E2Case] { suite == "v3" ? v3 : e2 }
    static let knownFields: Set<String> = ["textarea", "contenteditable", "slate", "textview", "textfield"]
}

let usage = """
usage:
  layoutfix-harness preflight [--suite e1|e2|short|v3] [--target public|dev] [--state-dir DIR]
  layoutfix-harness run --suite e1|e2|short|v3 --evidence DIR [--repeat N] [--intervals 30,80,150] [--fields a,b] [--switch-key F19] [--target public|dev] [--words pro,qldnlxkr] [--state-dir DIR]
  layoutfix-harness selftest
"""

func ascii8(_ value: Int64) -> String {
    var n = UInt64(bitPattern: value)
    var bytes: [UInt8] = []
    for _ in 0..<8 {
        bytes.append(UInt8((n >> 56) & 0xFF))
        n <<= 8
    }
    return String(bytes: bytes, encoding: .ascii) ?? ""
}

func usCode(_ ch: Character) -> UInt16? {
    switch ch {
    case "a": return UInt16(kVK_ANSI_A)
    case "b": return UInt16(kVK_ANSI_B)
    case "c": return UInt16(kVK_ANSI_C)
    case "d": return UInt16(kVK_ANSI_D)
    case "e": return UInt16(kVK_ANSI_E)
    case "f": return UInt16(kVK_ANSI_F)
    case "g": return UInt16(kVK_ANSI_G)
    case "h": return UInt16(kVK_ANSI_H)
    case "i": return UInt16(kVK_ANSI_I)
    case "j": return UInt16(kVK_ANSI_J)
    case "k": return UInt16(kVK_ANSI_K)
    case "l": return UInt16(kVK_ANSI_L)
    case "m": return UInt16(kVK_ANSI_M)
    case "n": return UInt16(kVK_ANSI_N)
    case "o": return UInt16(kVK_ANSI_O)
    case "p": return UInt16(kVK_ANSI_P)
    case "q": return UInt16(kVK_ANSI_Q)
    case "r": return UInt16(kVK_ANSI_R)
    case "s": return UInt16(kVK_ANSI_S)
    case "t": return UInt16(kVK_ANSI_T)
    case "u": return UInt16(kVK_ANSI_U)
    case "v": return UInt16(kVK_ANSI_V)
    case "w": return UInt16(kVK_ANSI_W)
    case "x": return UInt16(kVK_ANSI_X)
    case "y": return UInt16(kVK_ANSI_Y)
    case "z": return UInt16(kVK_ANSI_Z)
    case " ": return UInt16(kVK_Space)
    case "\n": return UInt16(kVK_Return)
    default: return nil
    }
}

func keyCodes(_ text: String) -> [UInt16]? {
    var out: [UInt16] = []
    for ch in text {
        guard let code = usCode(ch) else { return nil }
        out.append(code)
    }
    return out
}

func parseSwitchKey(_ raw: String) -> UInt16? {
    if raw.allSatisfy({ $0.isNumber }), let n = UInt16(raw) { return n }
    switch raw.uppercased() {
    case "F1": return UInt16(kVK_F1)
    case "F2": return UInt16(kVK_F2)
    case "F3": return UInt16(kVK_F3)
    case "F4": return UInt16(kVK_F4)
    case "F5": return UInt16(kVK_F5)
    case "F6": return UInt16(kVK_F6)
    case "F7": return UInt16(kVK_F7)
    case "F8": return UInt16(kVK_F8)
    case "F9": return UInt16(kVK_F9)
    case "F10": return UInt16(kVK_F10)
    case "F11": return UInt16(kVK_F11)
    case "F12": return UInt16(kVK_F12)
    case "F13": return UInt16(kVK_F13)
    case "F14": return UInt16(kVK_F14)
    case "F15": return UInt16(kVK_F15)
    case "F16": return UInt16(kVK_F16)
    case "F17": return UInt16(kVK_F17)
    case "F18": return UInt16(kVK_F18)
    case "F19": return UInt16(kVK_F19)
    case "F20": return UInt16(kVK_F20)
    default: return nil
    }
}

func textEvents(variant: String, payload: String) -> [PostedKey]? {
    switch variant {
    case "a":
        return [
            PostedKey(virtualKey: 0, keyDown: true, unicode: payload, flagsZero: false),
            PostedKey(virtualKey: 0, keyDown: false, unicode: payload, flagsZero: false),
        ]
    case "b":
        return [
            PostedKey(virtualKey: 0, keyDown: true, unicode: payload, flagsZero: true),
            PostedKey(virtualKey: 0, keyDown: false, unicode: nil, flagsZero: true),
        ]
    case "c":
        return payload.flatMap { ch in
            [
                PostedKey(virtualKey: 0, keyDown: true, unicode: String(ch), flagsZero: true),
                PostedKey(virtualKey: 0, keyDown: false, unicode: nil, flagsZero: true),
            ]
        }
    default:
        return nil
    }
}

func keyPairs(_ text: String) -> [PostedKey]? {
    guard let codes = keyCodes(text) else { return nil }
    return codes.flatMap { code in
        [
            PostedKey(virtualKey: code, keyDown: true, unicode: nil, flagsZero: true),
            PostedKey(virtualKey: code, keyDown: false, unicode: nil, flagsZero: true),
        ]
    }
}

/// A contenteditable field shows a trailing space as U+00A0, as it does for
/// a person typing; that is the same text. A Return there starts a new block
/// (a div), and the probe reads textContent, which holds no newline for it, so
/// a trailing "\n" in the expectation is not part of what that field records.
func sameText(_ shown: String?, _ expected: String, field: String? = nil) -> Bool {
    var want = expected
    if field == "contenteditable", want.hasSuffix("\n") { want.removeLast() }
    return shown?.replacingOccurrences(of: "\u{00A0}", with: " ") == want
}

func decideGuard(_ facts: GuardFacts) -> GuardDecision {
    if facts.frontmost != facts.probe {
        return .abort("frontmost pid \(facts.frontmost) != probe pid \(facts.probe)")
    }
    guard let focused = facts.focusedPID else {
        return .abort("focused element pid nil != probe pid \(facts.probe)")
    }
    if focused != facts.probe {
        return .abort("focused element pid \(focused) != probe pid \(facts.probe)")
    }
    guard let identifier = facts.identifier, !identifier.isEmpty, identifier == facts.expected else {
        return .abort("focused identifier \(facts.identifier ?? "nil") != \(facts.expected)")
    }
    return .allow
}

func pickIdentifier(_ chain: [(id: String?, dom: String?)]) -> String? {
    for node in chain {
        if let id = node.id, !id.isEmpty { return id }
        if let dom = node.dom, !dom.isEmpty { return dom }
    }
    return nil
}

func ownerTouched(kind: WatchKind, userData: Int64) -> Bool {
    switch kind {
    case .mouseDown:
        return true
    case .keyDown:
        return userData != Marker.harness && !Marker.fixdock.contains(userData)
    case .other:
        return false
    }
}

func formatRate(_ pass: Int, _ total: Int) -> String {
    if total == 0 { return "0.000" }
    return String(format: "%.3f", Double(pass) / Double(total))
}

func quoted(_ text: String) -> String {
    let escaped = text
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
    return "\"\(escaped)\""
}

func summaryText(_ cases: [CaseRecord]) -> String {
    var groups: [String: (pass: Int, total: Int)] = [:]
    var order: [String] = []
    for item in cases {
        let key = "\(item.suite)\t\(item.field)\t\(item.variant)\t\(item.payload)"
        if groups[key] == nil {
            order.append(key)
            groups[key] = (0, 0)
        }
        groups[key]!.total += 1
        if item.passed { groups[key]!.pass += 1 }
    }
    var lines: [String] = []
    var pass = 0
    var total = 0
    for key in order {
        let group = groups[key]!
        let parts = key.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        let payload = parts.count > 3 ? parts[3] : ""
        lines.append("suite=\(parts[0]) field=\(parts[1]) variant=\(parts[2]) payload=\(quoted(payload)) \(group.pass)/\(group.total) \(formatRate(group.pass, group.total))")
        pass += group.pass
        total += group.total
    }
    lines.append("TOTAL \(pass)/\(total) \(formatRate(pass, total))")
    return lines.joined(separator: "\n") + "\n"
}

func concurrentBuildLines(_ lines: [String]) -> [String] {
    let pattern = #"(^|/)(swift-build|swift-test|xcodebuild) "#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    return lines.filter { line in
        let padded = line + " "
        let range = NSRange(padded.startIndex..., in: padded)
        return regex.firstMatch(in: padded, range: range) != nil
    }
}

func flagValue(_ flag: String, in line: String) -> String? {
    let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
    for (index, part) in parts.enumerated() {
        if part == flag, index + 1 < parts.count { return parts[index + 1] }
        if part.hasPrefix(flag + "=") { return String(part.dropFirst(flag.count + 1)) }
    }
    return nil
}

func stateDirs(in text: String) -> [String] {
    var found: [String] = []
    for line in text.split(separator: "\n") {
        guard let dir = flagValue("--state-dir", in: String(line)), !found.contains(dir) else { continue }
        found.append(dir)
    }
    return found
}

struct RunningCounts {
    var installed: Int
    var dev: Int
}

func suiteBlock(_ suite: String?, _ running: RunningCounts, target: String = "dev") -> String? {
    guard let suite else { return nil }
    switch suite {
    case "e1":
        if running.installed != 0 || running.dev != 0 { return "e1 requires no FixDock" }
    case "e2", "short", "v3":
        if target == "public" {
            if running.installed == 0 { return "\(suite) with --target public requires the installed app" }
            if running.dev != 0 { return "\(suite) with --target public requires the dev build to be stopped" }
        } else {
            if running.dev == 0 { return "\(suite) requires the dev build" }
            if running.installed != 0 { return "\(suite) requires the installed app to be stopped" }
        }
    default:
        return "unknown suite"
    }
    return nil
}

func probeAnswerOK(_ json: [String: Any]?, expect: String) -> Bool {
    guard let json,
          json["app"] as? String == expect,
          let pid = json["pid"] as? Int, pid > 0,
          json["fields"] is [String: Any] else { return false }
    return true
}

func sourceAbortReason(_ wanted: String) -> String {
    "set the input source to \(wanted)"
}

func defaults(for suite: String) -> (repeats: Int, intervals: [Int], fields: [String])? {
    switch suite {
    case "e1":
        return (5, [], Catalog.e1Fields)
    case "e2", "v3":
        return (20, [30, 80, 150], Catalog.e2Fields)
    case "short":
        return (3, [80], Catalog.e2Fields)
    default:
        return nil
    }
}

func parseInts(_ raw: String) -> [Int]? {
    let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    if parts.isEmpty { return nil }
    var out: [Int] = []
    for part in parts {
        guard let n = Int(part) else { return nil }
        out.append(n)
    }
    return out
}

func parseFields(_ raw: String) -> [String]? {
    let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    if parts.isEmpty || parts.contains("") { return nil }
    return parts
}

func parseArgs(_ args: [String]) -> Parsed {
    var parsed = Parsed()
    guard let command = args.first else {
        parsed.error = "missing command"
        return parsed
    }
    parsed.command = command
    var index = 1
    while index < args.count {
        let flag = args[index]
        func need() -> String? {
            guard index + 1 < args.count else { return nil }
            index += 1
            return args[index]
        }
        switch flag {
        case "--suite":
            guard let value = need() else { parsed.error = "missing --suite"; return parsed }
            parsed.suite = value
        case "--evidence":
            guard let value = need() else { parsed.error = "missing --evidence"; return parsed }
            parsed.evidence = value
        case "--repeat":
            guard let value = need(), let n = Int(value) else { parsed.error = "bad --repeat"; return parsed }
            parsed.repeats = n
        case "--intervals":
            guard let value = need(), let nums = parseInts(value) else { parsed.error = "bad --intervals"; return parsed }
            parsed.intervals = nums
        case "--fields":
            guard let value = need(), let names = parseFields(value) else { parsed.error = "bad --fields"; return parsed }
            parsed.fields = names
        case "--switch-key":
            guard let value = need(), let code = parseSwitchKey(value) else {
                parsed.error = "bad --switch-key"
                return parsed
            }
            parsed.switchKey = code
        case "--target":
            guard let value = need(), value == "public" || value == "dev" else { parsed.error = "bad --target"; return parsed }
            parsed.target = value
        case "--words":
            guard let value = need() else { parsed.error = "bad --words"; return parsed }
            let words = value.split(separator: ",").map(String.init)
            guard !words.isEmpty else { parsed.error = "bad --words"; return parsed }
            parsed.words = words
        case "--state-dir":
            guard let value = need() else { parsed.error = "missing --state-dir"; return parsed }
            parsed.stateDir = value
        default:
            parsed.error = "unknown argument \(flag)"
            return parsed
        }
        index += 1
    }
    return parsed
}

enum PlanOutcome {
    case success(SuitePlan)
    case failure(String)
    var isFailure: Bool {
        if case .failure = self { return true }
        return false
    }
}

func resolveRun(_ parsed: Parsed) -> PlanOutcome {
    if let error = parsed.error { return .failure(error) }
    guard parsed.command == "run" else { return .failure("not run") }
    guard let suite = parsed.suite else { return .failure("missing --suite") }
    guard let base = defaults(for: suite) else { return .failure("unknown suite \(suite)") }
    guard parsed.evidence != nil else { return .failure("missing --evidence") }
    if let n = parsed.repeats, n < 1 { return .failure("bad --repeat") }
    if let fields = parsed.fields {
        if fields.isEmpty || !fields.allSatisfy({ Catalog.knownFields.contains($0) }) {
            return .failure("bad --fields")
        }
    }
    if let intervals = parsed.intervals, (intervals.isEmpty || intervals.contains(where: { $0 < 1 })) {
        return .failure("bad --intervals")
    }
    if let words = parsed.words {
        let known = Set(Catalog.cases(for: suite).map { String($0.keys.dropLast()) })
        guard words.allSatisfy(known.contains) else { return .failure("bad --words") }
    }
    return .success(SuitePlan(
        suite: suite,
        repeats: parsed.repeats ?? base.repeats,
        intervals: suite == "e1" ? [] : (parsed.intervals ?? base.intervals),
        fields: parsed.fields ?? base.fields,
        switchKey: parsed.switchKey,
        target: parsed.target ?? "dev",
        words: parsed.words
    ))
}

/// The diagnostics log of the build under test: the dev build, or the
/// installed app with `--target public`.
func diagnosticsLog(target: String = "dev") -> URL? {
    guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
        return nil
    }
    return base
        .appendingPathComponent(target == "public" ? BundleID.installed : BundleID.dev, isDirectory: true)
        .appendingPathComponent("diagnostics.log")
}

struct Checks {
    var passed = 0
    var failed: [String] = []
    mutating func expect(_ cond: Bool, _ name: String) {
        if cond { passed += 1 } else { failed.append(name) }
    }
}

func commandSelfTest() -> Int32 {
    var checks = Checks()
    checks.expect(Posting.calls == 0, "posting not called")
    checks.expect(ascii8(Marker.harness) == "HARNESS1", "harness marker")
    checks.expect(ascii8(Marker.quitProtection) == "FIXDOCKQ", "quit marker")
    checks.expect(ascii8(Marker.textSnippet) == "FIXDOCKS", "snippet marker")
    checks.expect(ascii8(Marker.inputSwitch) == "FIXDOCKH", "switch marker")
    checks.expect(ascii8(Marker.typingRelay) == "FIXDOCKR", "relay marker")
    checks.expect(ascii8(Marker.scannerReceiver) == "FIXDOCKB", "scanner marker")
    checks.expect(!Marker.fixdock.contains(Marker.harness), "marker distinct")
    checks.expect(Marker.fixdock.count == 5, "five fixdock markers")
    checks.expect(UInt16(kVK_F19) == 80, "F19 is 80")
    checks.expect(parseSwitchKey("F19") == 80, "switch key name")
    checks.expect(parseSwitchKey("80") == 80, "switch key number")
    checks.expect(parseSwitchKey("nope") == nil, "switch key reject")

    checks.expect(keyCodes("dkssud ") == [2, 40, 1, 1, 32, 2, 49], "map dkssud")
    checks.expect(keyCodes("gksrmfdlqslek ") == [5, 40, 1, 15, 46, 3, 2, 37, 12, 1, 37, 14, 40, 49], "map gksrmfdlqslek")
    checks.expect(keyCodes("cary ") == [8, 0, 15, 16, 49], "map cary")
    checks.expect(keyCodes("pro ") == [35, 15, 31, 49], "map pro")
    checks.expect(keyCodes("qldnlxkr ") == [12, 37, 2, 45, 37, 7, 40, 15, 49], "map qldnlxkr")
    checks.expect(keyCodes("\n") == [36], "map return")
    checks.expect(keyCodes("안녕") == nil, "map rejects hangul")
    checks.expect(keyCodes("dkssud ")?.count == 7, "map length dkssud")

    let whole = textEvents(variant: "a", payload: "한글")
    checks.expect(whole?.count == 2, "variant a count")
    checks.expect(whole?.allSatisfy { $0.virtualKey == 0 && $0.unicode == "한글" && !$0.flagsZero } == true, "variant a shape")
    checks.expect(whole?.map(\.keyDown) == [true, false], "variant a pair")
    let downOnly = textEvents(variant: "b", payload: "안녕")
    checks.expect(downOnly?.count == 2, "variant b count")
    checks.expect(downOnly?.first?.unicode == "안녕" && downOnly?.first?.flagsZero == true, "variant b down")
    checks.expect(downOnly?.last?.unicode == nil && downOnly?.last?.flagsZero == true && downOnly?.last?.keyDown == false, "variant b up")
    let perChar = textEvents(variant: "c", payload: "한글입니다")
    checks.expect(perChar?.count == 10, "variant c count")
    checks.expect(perChar?.first?.unicode == "한" && perChar?.first?.flagsZero == true && perChar?.first?.virtualKey == 0, "variant c char")
    checks.expect(perChar?.dropFirst().first?.unicode == nil, "variant c up empty")
    checks.expect(textEvents(variant: "z", payload: "cary") == nil, "variant reject")
    checks.expect(keyPairs("cary ")?.map(\.virtualKey) == [8, 8, 0, 0, 15, 15, 16, 16, 49, 49], "key pairs")
    checks.expect(keyPairs("cary ")?.allSatisfy(\.flagsZero) == true, "key pairs hold no modifier")
    checks.expect(sameText("안녕\u{00A0}", "안녕 ") && !sameText("녕 ", "안녕 ") && !sameText(nil, "안녕 "), "same text")

    let allow = decideGuard(GuardFacts(frontmost: 7, probe: 7, focusedPID: 7, identifier: "slate", expected: "slate"))
    checks.expect(allow == .allow, "guard allow")
    let front = decideGuard(GuardFacts(frontmost: 1, probe: 7, focusedPID: 7, identifier: "slate", expected: "slate"))
    checks.expect(front != .allow, "guard frontmost")
    let missing = decideGuard(GuardFacts(frontmost: 7, probe: 7, focusedPID: nil, identifier: "slate", expected: "slate"))
    checks.expect(missing != .allow, "guard missing focus")
    let other = decideGuard(GuardFacts(frontmost: 7, probe: 7, focusedPID: 8, identifier: "slate", expected: "slate"))
    checks.expect(other != .allow, "guard other pid")
    let wrong = decideGuard(GuardFacts(frontmost: 7, probe: 7, focusedPID: 7, identifier: "textarea", expected: "slate"))
    checks.expect(wrong != .allow, "guard identifier")
    let empty = decideGuard(GuardFacts(frontmost: 7, probe: 7, focusedPID: 7, identifier: "", expected: "slate"))
    checks.expect(empty != .allow, "guard empty identifier")
    checks.expect(pickIdentifier([(nil, nil), ("", ""), (nil, "slate")]) == "slate", "walk dom id")
    checks.expect(pickIdentifier([("slate", "inner"), ("textview", nil)]) == "slate", "walk ax id first")
    checks.expect(pickIdentifier([(nil, ""), ("", nil)]) == nil, "walk empty")

    checks.expect(!ownerTouched(kind: .keyDown, userData: Marker.harness), "owner allows harness")
    for marker in Marker.fixdock {
        checks.expect(!ownerTouched(kind: .keyDown, userData: marker), "owner allows \(marker)")
    }
    checks.expect(ownerTouched(kind: .keyDown, userData: 0), "owner rejects physical")
    checks.expect(ownerTouched(kind: .keyDown, userData: 1), "owner rejects other")
    checks.expect(ownerTouched(kind: .mouseDown, userData: Marker.harness), "owner rejects mouse")
    checks.expect(ownerTouched(kind: .mouseDown, userData: Marker.textSnippet), "owner rejects marked mouse")
    checks.expect(!ownerTouched(kind: .other, userData: 0), "owner ignores other")

    let mixed = summaryText([
        CaseRecord(suite: "e1", field: "slate", variant: "a", payload: "안녕 ", passed: true),
        CaseRecord(suite: "e1", field: "slate", variant: "a", payload: "안녕 ", passed: true),
        CaseRecord(suite: "e1", field: "slate", variant: "a", payload: "안녕 ", passed: false),
        CaseRecord(suite: "e2", field: "textview", variant: "80", payload: "cary ", passed: true),
    ])
    checks.expect(mixed.contains("2/3"), "summary pass total")
    checks.expect(mixed.contains("0.667"), "summary rate")
    checks.expect(mixed.contains("payload=\"안녕 \""), "summary keeps space")
    checks.expect(mixed.contains("suite=e2 field=textview variant=80"), "summary second group")
    checks.expect(mixed.hasSuffix("TOTAL 3/4 0.750\n"), "summary total")

    checks.expect(concurrentBuildLines(["/usr/bin/swift-build test"]).count == 1, "build swift-build")
    checks.expect(concurrentBuildLines(["xcodebuild"]).count == 1, "build xcodebuild eol")
    checks.expect(concurrentBuildLines(["/tmp/swift-test "]).count == 1, "build swift-test")
    checks.expect(concurrentBuildLines(["echo swift-build test"]).isEmpty, "build not a prefix")
    checks.expect(concurrentBuildLines(["my-xcodebuild test"]).isEmpty, "build not a suffix")

    let e1 = resolveRun(parseArgs(["run", "--suite", "e1", "--evidence", "out"]))
    if case .success(let plan) = e1 {
        checks.expect(plan.repeats == 5 && plan.fields == Catalog.e1Fields && plan.intervals.isEmpty, "e1 defaults")
    } else {
        checks.expect(false, "e1 defaults")
    }
    let e2 = resolveRun(parseArgs(["run", "--suite", "e2", "--evidence", "out"]))
    if case .success(let plan) = e2 {
        checks.expect(plan.repeats == 20 && plan.intervals == [30, 80, 150] && plan.fields == Catalog.e2Fields, "e2 defaults")
    } else {
        checks.expect(false, "e2 defaults")
    }
    let short = resolveRun(parseArgs(["run", "--suite", "short", "--evidence", "out"]))
    if case .success(let plan) = short {
        checks.expect(plan.repeats == 3 && plan.intervals == [80] && plan.fields == Catalog.e2Fields, "short defaults")
    } else {
        checks.expect(false, "short defaults")
    }
    let v3 = resolveRun(parseArgs(["run", "--suite", "v3", "--evidence", "out"]))
    if case .success(let plan) = v3 {
        checks.expect(plan.repeats == 20 && plan.intervals == [30, 80, 150] && plan.fields == Catalog.e2Fields && plan.target == "dev", "v3 defaults")
    } else {
        checks.expect(false, "v3 defaults")
    }
    let v3Public = resolveRun(parseArgs(["run", "--suite", "v3", "--evidence", "out", "--target", "public"]))
    if case .success(let plan) = v3Public {
        checks.expect(plan.target == "public", "target public")
    } else {
        checks.expect(false, "target public")
    }
    checks.expect(parseArgs(["run", "--suite", "v3", "--target", "dev"]).target == "dev", "target dev parse")
    checks.expect(parseArgs(["run", "--suite", "v3", "--target", "nope"]).error == "bad --target", "bad target parse")
    checks.expect(parseArgs(["run", "--suite", "v3", "--target"]).error == "bad --target", "missing target value")
    if case .success(let plan) = resolveRun(parseArgs(["run", "--suite", "v3", "--evidence", "out", "--words", "pro,qldnlxkr"])) {
        checks.expect(plan.words == ["pro", "qldnlxkr"], "words parse")
    } else {
        checks.expect(false, "words parse")
    }
    checks.expect(resolveRun(parseArgs(["run", "--suite", "v3", "--evidence", "out", "--words", "nope"])).isFailure, "words unknown")
    checks.expect(resolveRun(parseArgs(["run", "--suite", "e2", "--evidence", "out", "--words", "pro"])).isFailure, "words not in e2")
    let over = resolveRun(parseArgs(["run", "--suite", "e2", "--evidence", "out", "--repeat", "2", "--intervals", "40,90", "--fields", "slate,textview", "--switch-key", "F19"]))
    if case .success(let plan) = over {
        checks.expect(plan.repeats == 2 && plan.intervals == [40, 90] && plan.fields == ["slate", "textview"] && plan.switchKey == 80, "run overrides")
    } else {
        checks.expect(false, "run overrides")
    }
    checks.expect(resolveRun(parseArgs(["run", "--suite", "e1"])).isFailure, "missing evidence")
    checks.expect(resolveRun(parseArgs(["run", "--suite", "nope", "--evidence", "out"])).isFailure, "bad suite")
    checks.expect(parseArgs(["run", "--suite", "e2", "--evidence", "out", "--switch-key", "nope"]).error == "bad --switch-key", "bad switch parse")
    checks.expect(parseArgs(["preflight"]).suite == nil && parseArgs(["preflight"]).error == nil, "preflight bare")
    checks.expect(parseArgs(["preflight", "--suite", "e1"]).suite == "e1", "preflight suite")
    checks.expect(sourceAbortReason(SourceID.abc) == "set the input source to com.apple.keylayout.ABC", "source abort text")
    checks.expect(suiteBlock("e1", RunningCounts(installed: 0, dev: 0)) == nil, "e1 clear")
    checks.expect(suiteBlock("e1", RunningCounts(installed: 1, dev: 0)) != nil, "e1 blocks installed")
    checks.expect(suiteBlock("e2", RunningCounts(installed: 0, dev: 1)) == nil, "e2 ready")
    checks.expect(suiteBlock("e2", RunningCounts(installed: 0, dev: 0)) != nil, "e2 needs dev")
    checks.expect(suiteBlock("short", RunningCounts(installed: 1, dev: 1)) != nil, "short blocks installed")
    checks.expect(suiteBlock("v3", RunningCounts(installed: 0, dev: 1)) == nil, "v3 dev ready")
    checks.expect(suiteBlock("v3", RunningCounts(installed: 1, dev: 0)) != nil, "v3 dev needs dev")
    checks.expect(suiteBlock("v3", RunningCounts(installed: 1, dev: 0), target: "public") == nil, "v3 public ready")
    checks.expect(suiteBlock("v3", RunningCounts(installed: 0, dev: 0), target: "public") != nil, "v3 public needs installed")
    checks.expect(suiteBlock("v3", RunningCounts(installed: 1, dev: 1), target: "public") != nil, "v3 public blocks dev")
    checks.expect(suiteBlock("e1", RunningCounts(installed: 1, dev: 0), target: "public") != nil, "e1 ignores target")
    checks.expect(probeAnswerOK(["app": "web", "pid": 4, "fields": [:]], expect: "web"), "probe ok")
    checks.expect(!probeAnswerOK(["app": "appkit", "pid": 4, "fields": [:]], expect: "web"), "probe app")
    checks.expect(flagValue("--state-dir", in: "9 /tmp/LayoutFixProbe --state-dir /tmp/state") == "/tmp/state", "state dir token")
    checks.expect(stateDirs(in: "a --state-dir /tmp/state\nb --state-dir=/tmp/other\n").count == 2, "state dir lines")
    checks.expect(Catalog.e2.map(\.expect) == ["안녕 ", "한글입니다 ", "cary "], "e2 expects")
    checks.expect(Catalog.e2.map(\.source) == [SourceID.abc, SourceID.abc, SourceID.hangul2], "e2 sources")
    checks.expect(Catalog.v3.count == 10, "v3 count")
    checks.expect(Catalog.v3.map(\.expect) == ["안녕 ", "한글입니다 ", "cary ", "pro ", "비위탁 ", "안녕\n", "한글입니다\n", "cary\n", "pro\n", "비위탁\n"], "v3 expects")
    checks.expect(Catalog.v3.map(\.keys).suffix(5) == ["dkssud\n", "gksrmfdlqslek\n", "cary\n", "pro\n", "qldnlxkr\n"], "v3 return keys")
    checks.expect(Catalog.v3[3].source == SourceID.hangul2 && Catalog.v3[4].source == SourceID.abc && Catalog.v3[8].source == SourceID.hangul2, "v3 sources")
    checks.expect(Catalog.cases(for: "e2").count == 3 && Catalog.cases(for: "short").count == 3, "e2 catalog unchanged")
    checks.expect(sameText("cary", "cary\n", field: "contenteditable") && !sameText("cary", "cary\n") && !sameText("cary", "cary\n", field: "textarea"), "return in contenteditable")
    checks.expect(sameText("cary\n", "cary\n", field: "slate") && sameText("cary\n", "cary\n", field: "textview"), "return in other fields")
    checks.expect(SourceID.known == Set(["com.apple.keylayout.ABC", "com.apple.keylayout.US", "com.apple.inputmethod.Korean.2SetKorean"]), "known sources")
    if let log = diagnosticsLog() {
        checks.expect(log.lastPathComponent == "diagnostics.log", "diagnostics name")
        checks.expect(log.deletingLastPathComponent().lastPathComponent == BundleID.dev, "diagnostics container")
        checks.expect(diagnosticsLog(target: "public")?.deletingLastPathComponent().lastPathComponent == BundleID.installed,
                      "diagnostics container public")
    } else {
        checks.expect(false, "diagnostics url")
    }
    checks.expect(Posting.calls == 0, "selftest posted nothing")

    if checks.failed.isEmpty {
        print("selftest PASS \(checks.passed) checks")
        return 0
    }
    for name in checks.failed {
        fputs("selftest FAIL \(name)\n", stderr)
    }
    fputs("selftest FAIL \(checks.passed) passed, \(checks.failed.count) failed\n", stderr)
    return 1
}

enum Evidence {
    static let lock = NSLock()
    nonisolated(unsafe) static var cases: [CaseRecord] = []
    nonisolated(unsafe) static var dir: URL?
    static func add(_ item: CaseRecord) {
        lock.lock()
        cases.append(item)
        lock.unlock()
    }
    static func snapshot() -> [CaseRecord] {
        lock.lock()
        let copy = cases
        lock.unlock()
        return copy
    }
    static func flush() {
        guard let dir else { return }
        let text = summaryText(snapshot())
        try? text.write(to: dir.appendingPathComponent("summary.txt"), atomically: true, encoding: .utf8)
    }
}

enum Watch {
    nonisolated(unsafe) static var tapPort: CFMachPort?
}

func abortProcess(_ code: Int32, _ reason: String) -> Never {
    if let dir = Evidence.dir {
        try? reason.write(to: dir.appendingPathComponent("aborted.txt"), atomically: true, encoding: .utf8)
        Evidence.flush()
    }
    fputs("ABORT \(reason)\n", stderr)
    exit(code)
}

private func ownerWatchCallback(
    _ proxy: CGEventTapProxy,
    _ type: CGEventType,
    _ event: CGEvent,
    _ userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let port = Watch.tapPort {
            CGEvent.tapEnable(tap: port, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }
    let kind: WatchKind
    switch type {
    case .keyDown:
        kind = .keyDown
    case .leftMouseDown, .rightMouseDown, .otherMouseDown:
        kind = .mouseDown
    default:
        return Unmanaged.passUnretained(event)
    }
    let userData = event.getIntegerValueField(.eventSourceUserData)
    if ownerTouched(kind: kind, userData: userData) {
        let detail = kind == .mouseDown ? "mouseDown" : "keyDown userData=\(userData)"
        abortProcess(4, "owner touched the Mac: \(detail)")
    }
    return Unmanaged.passUnretained(event)
}

final class FailureBox: @unchecked Sendable {
    var value: String?
}

func startOwnerWatch() -> String? {
    let ready = DispatchSemaphore(value: 0)
    let box = FailureBox()
    let thread = Thread {
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.otherMouseDown.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: ownerWatchCallback,
            userInfo: nil
        ) else {
            box.value = "listen-only tap was not created"
            ready.signal()
            return
        }
        Watch.tapPort = port
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            box.value = "listen-only tap source was not created"
            ready.signal()
            return
        }
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        ready.signal()
        CFRunLoopRun()
    }
    thread.name = "layoutfix-harness-watch"
    thread.start()
    ready.wait()
    return box.value
}

func postBatch(_ keys: [PostedKey]) {
    Posting.calls += 1
    guard let source = CGEventSource(stateID: .hidSystemState) else {
        abortProcess(3, "event source was not created")
    }
    source.userData = Marker.harness
    for key in keys {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: key.virtualKey, keyDown: key.keyDown) else {
            abortProcess(3, "event was not created")
        }
        event.setIntegerValueField(.eventSourceUserData, value: Marker.harness)
        if key.flagsZero {
            event.flags = CGEventFlags(rawValue: 0)
        }
        if let text = key.unicode, !text.isEmpty {
            let units = Array(text.utf16)
            units.withUnsafeBufferPointer { buffer in
                if let base = buffer.baseAddress {
                    event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: base)
                }
            }
        }
        event.post(tap: .cghidEventTap)
    }
}

func sleepMs(_ ms: Int) {
    if ms > 0 { Thread.sleep(forTimeInterval: Double(ms) / 1000) }
}

func capture(_ launch: String, _ args: [String]) -> String {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: launch)
    task.arguments = args
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    do { try task.run() } catch { return "" }
    // Read before waiting: `ps -Ao args` outgrows the pipe's buffer, and a
    // wait first never returns.
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
}

func splitHTTP(_ data: Data) -> (Int, Data)? {
    guard let marker = "\r\n\r\n".data(using: .utf8),
          let range = data.range(of: marker) else { return nil }
    let head = data.subdata(in: 0..<range.lowerBound)
    let body = data.subdata(in: range.upperBound..<data.count)
    guard let text = String(data: head, encoding: .utf8),
          let statusLine = text.split(separator: "\r\n").first else { return nil }
    let parts = statusLine.split(separator: " ")
    guard parts.count >= 2, let status = Int(parts[1]) else { return nil }
    return (status, body)
}

func http(port: Int, method: String, path: String) -> (Int, Data)? {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    if fd < 0 { return nil }
    defer { close(fd) }
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = in_port_t(UInt16(port)).bigEndian
    guard "127.0.0.1".withCString({ inet_pton(AF_INET, $0, &addr.sin_addr) }) == 1 else { return nil }
    var tv = timeval(tv_sec: 5, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    let connected = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    if connected != 0 { return nil }
    let request = "\(method) \(path) HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\nContent-Length: 0\r\n\r\n"
    let sent = request.withCString { send(fd, $0, strlen($0), 0) }
    if sent < 0 { return nil }
    var data = Data()
    var buf = [UInt8](repeating: 0, count: 8192)
    while true {
        let n = recv(fd, &buf, buf.count, 0)
        if n <= 0 { break }
        data.append(buf, count: n)
        if data.count > 8_000_000 { break }
    }
    return splitHTTP(data)
}

func readPort(_ dir: String, _ name: String) -> Int? {
    let url = URL(fileURLWithPath: dir).appendingPathComponent(name)
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
    return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
}

func fetchState(port: Int) -> [String: Any]? {
    guard let (status, body) = http(port: port, method: "GET", path: "/state"), status == 200 else { return nil }
    return (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
}

func probe(at dir: String, file: String, expect: String) -> ProbeEndpoint? {
    guard let port = readPort(dir, file), let json = fetchState(port: port), probeAnswerOK(json, expect: expect),
          let pid = json["pid"] as? Int else { return nil }
    return ProbeEndpoint(app: expect, pid: pid_t(pid), port: port)
}

func discover(stateDir: String?) -> (web: ProbeEndpoint?, appkit: ProbeEndpoint?) {
    var dirs: [String] = []
    if let stateDir { dirs.append(stateDir) }
    for dir in stateDirs(in: capture("/bin/ps", ["-Ao", "args"])) where !dirs.contains(dir) {
        dirs.append(dir)
    }
    for dir in dirs {
        let web = probe(at: dir, file: "web.port", expect: "web")
        let appkit = probe(at: dir, file: "appkit.port", expect: "appkit")
        if web != nil || appkit != nil { return (web, appkit) }
    }
    return (nil, nil)
}

/// The process keeps the source it last read until its main run loop runs
/// again, so a switch is not seen without a turn of the loop.
func currentSourceID() -> String? {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
          let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
    return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
}

func copyAttribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name, &value) == .success else { return nil }
    return value
}

func axElement(_ value: CFTypeRef) -> AXUIElement? {
    guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

func walkIdentifier(_ start: AXUIElement) -> String? {
    var chain: [(id: String?, dom: String?)] = []
    var current = start
    for _ in 0..<8 {
        let id = copyAttribute(current, kAXIdentifierAttribute as CFString) as? String
        let dom = copyAttribute(current, "AXDOMIdentifier" as CFString) as? String
        chain.append((id, dom))
        guard let parentRef = copyAttribute(current, kAXParentAttribute as CFString),
              let parent = axElement(parentRef),
              !CFEqual(parent, current) else { break }
        current = parent
    }
    return pickIdentifier(chain)
}

/// The app in front. NSWorkspace learns of an app change from a notification
/// on the main run loop, which this tool otherwise never spins.
func frontmostPID() -> pid_t? {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    return NSWorkspace.shared.frontmostApplication?.processIdentifier
}

func readGuard(probePID: pid_t, expected: String) -> GuardFacts {
    let front = frontmostPID() ?? 0
    var focusedPID: pid_t?
    var identifier: String?
    if let element = focusedElement() ?? focusedElement(in: probePID) {
        var pid: pid_t = 0
        if AXUIElementGetPid(element, &pid) == .success { focusedPID = pid }
        identifier = walkIdentifier(element)
    }
    return GuardFacts(frontmost: front, probe: probePID, focusedPID: focusedPID, identifier: identifier, expected: expected)
}

func waitGuard(probePID: pid_t, field: String) -> GuardDecision {
    // Electron builds its accessibility tree after AXManualAccessibility is
    // set, and answers nothing until then.
    let deadline = Date().addingTimeInterval(1.5)
    var decision = decideGuard(readGuard(probePID: probePID, expected: field))
    while case .abort = decision, Date() < deadline {
        Thread.sleep(forTimeInterval: 0.02)
        decision = decideGuard(readGuard(probePID: probePID, expected: field))
    }
    return decision
}

func focusedElement() -> AXUIElement? {
    let system = AXUIElementCreateSystemWide()
    guard let value = copyAttribute(system, kAXFocusedUIElementAttribute as CFString) else { return nil }
    return axElement(value)
}

/// The focused element as the app itself reports it, for when the system-wide
/// element does not answer.
func focusedElement(in pid: pid_t) -> AXUIElement? {
    guard let value = copyAttribute(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute as CFString)
    else { return nil }
    return axElement(value)
}

func jsonAny(_ value: String?) -> Any {
    if let value { return value }
    return NSNull()
}

func recordedAX() -> Any {
    if let element = focusedElement(), let text = axValueText(element) { return text }
    return NSNull()
}

func axValueText(_ element: AXUIElement) -> String? {
    guard let value = copyAttribute(element, kAXValueAttribute as CFString) else { return nil }
    if let text = value as? String { return text }
    if let number = value as? NSNumber { return number.stringValue }
    return nil
}

func enableManualAccessibility(pid: pid_t) -> Bool {
    let app = AXUIElementCreateApplication(pid)
    return AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success
}

func fieldOwner(_ field: String, web: ProbeEndpoint, appkit: ProbeEndpoint) -> ProbeEndpoint? {
    switch field {
    case "textarea", "contenteditable", "slate": return web
    case "textview", "textfield": return appkit
    default: return nil
    }
}

/// The probe's window in front, then its field focused. Accessibility raises
/// the window: an app started from a shell may not bring itself forward.
func focus(_ probe: ProbeEndpoint, _ field: String) -> Bool {
    AXUIElementSetAttributeValue(AXUIElementCreateApplication(probe.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    return control(probe, "POST", "/focus?field=\(field)")
}

func control(_ probe: ProbeEndpoint, _ method: String, _ path: String) -> Bool {
    guard let (status, _) = http(port: probe.port, method: method, path: path) else { return false }
    return status == 200
}

func fieldPayload(_ state: [String: Any], _ field: String) -> (text: String?, events: [Any]) {
    guard let fields = state["fields"] as? [String: Any],
          let one = fields[field] as? [String: Any] else { return (nil, []) }
    return (one["text"] as? String, one["events"] as? [Any] ?? [])
}

final class RunLog {
    let url: URL
    init(_ dir: URL) {
        url = dir.appendingPathComponent("run.log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
    }
    func line(_ text: String) {
        print(text)
        guard let data = (text + "\n").data(using: .utf8),
              let handle = FileHandle(forWritingAtPath: url.path) else { return }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
        try? handle.close()
    }
}

func appendCase(_ object: [String: Any], _ dir: URL) {
    guard JSONSerialization.isValidJSONObject(object),
          var data = try? JSONSerialization.data(withJSONObject: object) else { return }
    data.append(0x0A)
    let url = dir.appendingPathComponent("cases.jsonl")
    if !FileManager.default.fileExists(atPath: url.path) {
        FileManager.default.createFile(atPath: url.path, contents: nil)
    }
    guard let handle = FileHandle(forWritingAtPath: url.path) else { return }
    _ = try? handle.seekToEnd()
    try? handle.write(contentsOf: data)
    try? handle.close()
}

func fileSize(_ url: URL) -> UInt64 {
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
          let size = attrs[.size] as? NSNumber else { return 0 }
    return size.uint64Value
}

func readFrom(_ url: URL, offset: UInt64) -> String {
    let fd = open(url.path, O_RDONLY)
    if fd < 0 { return "" }
    defer { close(fd) }
    if lseek(fd, off_t(offset), SEEK_SET) < 0 { return "" }
    var data = Data()
    var buf = [UInt8](repeating: 0, count: 8192)
    while true {
        let n = Darwin.read(fd, &buf, buf.count)
        if n <= 0 { break }
        data.append(buf, count: n)
        if data.count > 1_000_000 { break }
    }
    return String(data: data, encoding: .utf8) ?? ""
}

func requireGuard(_ probe: ProbeEndpoint, _ field: String, _ log: RunLog) {
    if case .abort(let reason) = waitGuard(probePID: probe.pid, field: field) {
        log.line("ABORT \(reason)")
        abortProcess(3, reason)
    }
}

func ensureSource(_ wanted: String, switchKey: UInt16?, probe: ProbeEndpoint, field: String, log: RunLog) {
    if currentSourceID() == wanted { return }
    guard let switchKey else {
        let reason = sourceAbortReason(wanted)
        log.line("ABORT \(reason)")
        abortProcess(3, reason)
    }
    requireGuard(probe, field, log)
    postBatch([
        PostedKey(virtualKey: switchKey, keyDown: true, unicode: nil, flagsZero: false),
        PostedKey(virtualKey: switchKey, keyDown: false, unicode: nil, flagsZero: false),
    ])
    let note = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
    let sem = DispatchSemaphore(value: 0)
    let queue = OperationQueue()
    let token = DistributedNotificationCenter.default().addObserver(forName: note, object: nil, queue: queue) { _ in
        sem.signal()
    }
    let deadline = Date().addingTimeInterval(1)
    var ok = currentSourceID() == wanted
    while !ok && Date() < deadline {
        _ = sem.wait(timeout: .now() + 0.05)
        ok = currentSourceID() == wanted
    }
    DistributedNotificationCenter.default().removeObserver(token)
    if !ok {
        let actual = currentSourceID() ?? "nil"
        let reason = "input source is \(actual), wanted \(wanted)"
        log.line("ABORT \(reason)")
        abortProcess(3, reason)
    }
}

func recordCase(_ object: [String: Any], _ item: CaseRecord, _ dir: URL, _ log: RunLog) {
    Evidence.add(item)
    appendCase(object, dir)
    log.line("\(item.passed ? "PASS" : "FAIL") \(item.suite) \(item.field) \(item.variant) \(quoted(item.payload))")
}

func runE1(_ plan: SuitePlan, web: ProbeEndpoint, appkit: ProbeEndpoint, dir: URL, log: RunLog) {
    for payload in Catalog.e1Payloads {
        for variant in Catalog.e1Variants {
            guard let batch = textEvents(variant: variant, payload: payload) else { continue }
            for field in plan.fields {
                guard let probe = fieldOwner(field, web: web, appkit: appkit) else { continue }
                for n in 1...plan.repeats {
                    let resetOK = control(probe, "POST", "/reset?field=\(field)")
                    let focusOK = focus(probe, field)
                    if !resetOK || !focusOK {
                        let item = CaseRecord(suite: "e1", field: field, variant: variant, payload: payload, passed: false)
                        recordCase([
                            "suite": "e1", "field": field, "probe": probe.app, "variant": variant,
                            "payload": payload, "repeat": n, "passed": false, "text": NSNull(),
                            "expected": payload, "events": [], "ax": NSNull(), "error": "control failed",
                        ], item, dir, log)
                        continue
                    }
                    requireGuard(probe, field, log)
                    postBatch(batch)
                    sleepMs(300)
                    let state = fetchState(port: probe.port) ?? [:]
                    let payloadRead = fieldPayload(state, field)
                    let passed = sameText(payloadRead.text, payload)
                    recordCase([
                        "suite": "e1", "field": field, "probe": probe.app, "variant": variant,
                        "payload": payload, "repeat": n, "passed": passed,
                        "text": jsonAny(payloadRead.text), "expected": payload,
                        "events": payloadRead.events, "ax": recordedAX(), "source": jsonAny(currentSourceID()),
                    ], CaseRecord(suite: "e1", field: field, variant: variant, payload: payload, passed: passed), dir, log)
                }
            }
        }
    }
}

func runE2(_ plan: SuitePlan, web: ProbeEndpoint, appkit: ProbeEndpoint, dir: URL, log: RunLog) {
    let diag = diagnosticsLog(target: plan.target)
    for item in Catalog.cases(for: plan.suite) where plan.words?.contains(String(item.keys.dropLast())) ?? true {
        guard let pairs = keyPairs(item.keys) else { continue }
        for interval in plan.intervals {
            for field in plan.fields {
                guard let probe = fieldOwner(field, web: web, appkit: appkit) else { continue }
                for n in 1...plan.repeats {
                    _ = focus(probe, field)
                    ensureSource(item.source, switchKey: plan.switchKey, probe: probe, field: field, log: log)
                    let resetOK = control(probe, "POST", "/reset?field=\(field)")
                    let focusOK = focus(probe, field)
                    if !resetOK || !focusOK {
                        let row = CaseRecord(suite: plan.suite, field: field, variant: String(interval), payload: item.expect, passed: false)
                        recordCase([
                            "suite": plan.suite, "field": field, "variant": String(interval),
                            "payload": item.expect, "keys": item.keys, "repeat": n, "passed": false,
                            "error": "control failed",
                        ], row, dir, log)
                        continue
                    }
                    let before = diag.map(fileSize) ?? 0
                    let existed = diag.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
                    var index = 0
                    while index < pairs.count {
                        requireGuard(probe, field, log)
                        postBatch([pairs[index], pairs[index + 1]])
                        let last = index + 2 == pairs.count
                        sleepMs(last ? 1000 : interval)
                        index += 2
                    }
                    let state = fetchState(port: probe.port) ?? [:]
                    let payloadRead = fieldPayload(state, field)
                    let after = diag.map(fileSize) ?? 0
                    let start = after >= before ? before : 0
                    let diagnostics = diag.map { readFrom($0, offset: start) } ?? ""
                    let passed = sameText(payloadRead.text, item.expect, field: field)
                    let variant = String(interval)
                    recordCase([
                        "suite": plan.suite, "field": field, "probe": probe.app, "variant": variant,
                        "interval": interval, "payload": item.expect, "keys": item.keys, "repeat": n,
                        "passed": passed, "text": jsonAny(payloadRead.text), "expected": item.expect,
                        "events": payloadRead.events, "ax": recordedAX(), "source": jsonAny(currentSourceID()),
                        "diagnostics": diagnostics, "diagnosticsMissing": !existed,
                        "diagnosticsTrimmed": after < before,
                    ], CaseRecord(suite: plan.suite, field: field, variant: variant, payload: item.expect, passed: passed), dir, log)
                }
            }
        }
    }
}

func commandRun(_ args: [String]) -> Int32 {
    let parsed = parseArgs(args)
    switch resolveRun(parsed) {
    case .failure(let error):
        fputs("\(error)\n\(usage)\n", stderr)
        return 2
    case .success(let plan):
        guard let evidence = parsed.evidence else { return 2 }
        let dir = URL(fileURLWithPath: evidence)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            fputs("cannot create evidence dir\n", stderr)
            return 2
        }
        Evidence.dir = dir
        Evidence.cases = []
        let log = RunLog(dir)
        let found = discover(stateDir: parsed.stateDir)
        guard let web = found.web, let appkit = found.appkit else {
            log.line("ABORT probes did not answer")
            abortProcess(3, "probes did not answer")
        }
        let running = RunningCounts(
            installed: NSRunningApplication.runningApplications(withBundleIdentifier: BundleID.installed).count,
            dev: NSRunningApplication.runningApplications(withBundleIdentifier: BundleID.dev).count
        )
        if let block = suiteBlock(plan.suite, running, target: plan.target) {
            log.line("ABORT \(block)")
            abortProcess(3, block)
        }
        if let tapError = startOwnerWatch() {
            log.line("ABORT \(tapError)")
            abortProcess(3, tapError)
        }
        let armed = enableManualAccessibility(pid: web.pid)
        log.line("manual-accessibility \(armed ? "set" : "unset") pid=\(web.pid)")
        if plan.suite == "e1" {
            runE1(plan, web: web, appkit: appkit, dir: dir, log: log)
        } else {
            runE2(plan, web: web, appkit: appkit, dir: dir, log: log)
        }
        Evidence.flush()
        let cases = Evidence.snapshot()
        let failed = cases.contains { !$0.passed }
        log.line(failed ? "RESULT FAIL" : "RESULT PASS")
        return failed ? 1 : 0
    }
}

func commandPreflight(_ args: [String]) -> Int32 {
    let parsed = parseArgs(args)
    if let error = parsed.error {
        fputs("\(error)\n\(usage)\n", stderr)
        return 2
    }
    if parsed.evidence != nil || parsed.repeats != nil || parsed.intervals != nil || parsed.fields != nil || parsed.switchKey != nil
        || parsed.words != nil {
        fputs("preflight does not take run flags\n\(usage)\n", stderr)
        return 2
    }
    if let suite = parsed.suite, defaults(for: suite) == nil {
        fputs("unknown suite \(suite)\n", stderr)
        return 2
    }
    let target = parsed.target ?? "dev"
    var failed = false
    func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        let extra = detail.isEmpty ? "" : " \(detail)"
        print("\(name) \(ok ? "PASS" : "FAIL")\(extra)")
        if !ok { failed = true }
    }
    let ps = capture("/bin/ps", ["-Ao", "args"])
    let builds = concurrentBuildLines(ps.split(separator: "\n").map(String.init))
    check("concurrent-build", builds.isEmpty, builds.isEmpty ? "" : builds.joined(separator: "; "))
    let installed = NSRunningApplication.runningApplications(withBundleIdentifier: BundleID.installed)
    let dev = NSRunningApplication.runningApplications(withBundleIdentifier: BundleID.dev)
    let running = RunningCounts(installed: installed.count, dev: dev.count)
    if let suite = parsed.suite {
        let onPublic = suite != "e1" && target == "public"
        check("installed-fixdock", onPublic ? running.installed > 0 : (suiteBlock(suite, running, target: target) == nil || running.installed == 0), running.installed == 0 ? "not-running" : "running")
        check("dev-fixdock", (suite == "e1" || onPublic) ? running.dev == 0 : running.dev > 0, running.dev == 0 ? "not-running" : "running")
        check("suite", suiteBlock(suite, running, target: target) == nil, suite)
    } else {
        check("installed-fixdock", true, running.installed == 0 ? "not-running" : "running")
        check("dev-fixdock", true, running.dev == 0 ? "not-running" : "running")
        check("suite", true, "not-requested")
    }
    let found = discover(stateDir: parsed.stateDir)
    check("web-probe", found.web != nil, found.web.map { "pid=\($0.pid) port=\($0.port)" } ?? "no answer")
    check("appkit-probe", found.appkit != nil, found.appkit.map { "pid=\($0.pid) port=\($0.port)" } ?? "no answer")
    if let source = currentSourceID() {
        check("input-source", true, source)
    } else {
        check("input-source", false, "unreadable")
    }
    check("accessibility", AXIsProcessTrusted())
    check("post-event-access", CGPreflightPostEventAccess())
    check("listen-event-access", CGPreflightListenEventAccess())
    return failed ? 1 : 0
}

func dispatch(_ argv: [String]) -> Int32 {
    let args = Array(argv.dropFirst())
    guard let command = args.first else {
        fputs(usage + "\n", stderr)
        return 2
    }
    switch command {
    case "selftest":
        return commandSelfTest()
    case "preflight":
        return commandPreflight(args)
    case "run":
        return commandRun(args)
    case "help", "-h", "--help":
        fputs(usage + "\n", stdout)
        return 0
    default:
        fputs(usage + "\n", stderr)
        return 2
    }
}

exit(dispatch(CommandLine.arguments))
