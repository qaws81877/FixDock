// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// snippets-diff: phase 1 of docs/typo-switch.md (section 7).
// Replays seeded random key scripts through the frozen copy of the old key
// handling (SnippetFrozenHandler.swift) and through TypingGate, and compares
// after every event: pass or swallow, every argument of the expansion, and
// both buffer strings. Then the Hangul snippet cases through both.

import Carbon.HIToolbox
import CoreGraphics
import Foundation
import XCTest
@testable import FixDock

/// Random scripts replayed.
private let scripts: UInt64 = 20_000

private struct RNG {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 &+ 0x1234567 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func chance(_ percent: Int) -> Bool { below(100) < percent }
    mutating func pick<T>(_ items: [T]) -> T { items[below(items.count)] }
}

// A key is its Latin letter; Korean turns it into the jamo macOS reports.
private let jamoFor = LayoutFixFixture.jamoFor
private let letterFor: [Character: Character] = Dictionary(uniqueKeysWithValues: jamoFor.map { ($1, $0) })

private let otherOwnMarker: Int64 = 0x464958444F434B48 // the fast switch's pulse: typing, as far as phase 1 goes
private let shiftBit = CGEventFlags.maskShift.rawValue
private let noiseFlagBits: [UInt64] = [CGEventFlags.maskAlternate.rawValue, CGEventFlags.maskAlphaShift.rawValue,
                                       CGEventFlags.maskSecondaryFn.rawValue, CGEventFlags.maskNumericPad.rawValue, 0x100]
private let specialKeyCodes: [Int] = [kVK_Delete, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Escape,
                                      kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete]
private let plainKeyCodes: [Int] = [0, 1, 6, 12, 18, 36, 48, 49, 41, 80, 122, 0x34, 0x7A, 0xFFFF]

// MARK: - Script generation

private let latinPool: [String] = [";zq", ";dhk", ";gksrmf", "zz", ":+email", ":+mail", ";email", ";email2", "gks", "a",
                                   "ab", "Ab", "z1", "kk", ";;", "rk", "x;zq", "e\u{301}", "가a", "1"]
private let hangulPool: [String] = ["한글", "ㅋ1", "ㅋ2", "ㅃ1", "값;", "한", "ㅋㅋ", "가", "ㅘ", "글", "핰", "ㅎ", "안녕"]

private func makeSnippets(_ rng: inout RNG) -> [TextSnippet] {
    var snippets: [TextSnippet] = []
    let count = 1 + rng.below(10)
    for index in 0..<count {
        var snippet = TextSnippet()
        switch rng.below(20) {
        case 0..<9: snippet.trigger = rng.pick(latinPool)
        case 9..<16: snippet.trigger = rng.pick(hangulPool)
        case 16:
            // One trigger a suffix of another.
            snippet.trigger = (snippets.last?.trigger ?? "q") + rng.pick(["2", "z", "ㅋ"])
        case 17: snippet.trigger = rng.pick(["x", ";", "하"]) + (snippets.last?.trigger ?? "q")
        case 18: snippet.trigger = String(repeating: rng.pick(["ab", "zㅋ"]), count: rng.pick([20, 23, 32, 35]))
        default: snippet.trigger = rng.pick(["", "a b", "\u{A0}", "한 글"])
        }
        snippet.replacement = "R\(index)<\(snippet.trigger)>"
        snippet.expansion = rng.chance(55) ? .immediate : .afterDelimiter
        snippet.enabled = !rng.chance(8)
        snippet.ignoresCase = rng.chance(30)
        snippets.append(snippet)
    }
    return snippets
}

private struct Step {
    var event: FrozenEvent
    var expandAnswer: Bool
}

private struct ScriptMaker {
    var rng: RNG
    var korean: Bool
    var steps: [Step] = []
    let snippets: [TextSnippet]

    mutating func flags(shift: Bool) -> CGEventFlags {
        var raw: UInt64 = shift ? shiftBit : 0
        if rng.chance(12) { raw |= rng.pick(noiseFlagBits) }
        return CGEventFlags(rawValue: raw)
    }

    mutating func add(type: CGEventType = .keyDown, userData: Int64 = 0, secure: Bool = false,
                      flags: CGEventFlags, keyCode: Int, characters: String) {
        let event = FrozenEvent(type: type, userData: userData, secureInput: secure, flags: flags,
                                keyCode: keyCode, characters: Array(characters.utf16.prefix(4)))
        steps.append(Step(event: event, expandAnswer: !rng.chance(10)))
    }

    /// A key code that has nothing to do with the characters, and now and
    /// then one the old code looks at before the characters.
    mutating func keyCode() -> Int {
        rng.chance(4) ? rng.pick(specialKeyCodes) : rng.pick(plainKeyCodes)
    }

    /// One Latin letter key, as the current input source reports it.
    mutating func typeLetter(_ letter: Character) {
        if korean, let jamo = jamoFor[letter] ?? jamoFor[Character(letter.lowercased())] {
            add(flags: flags(shift: letter.isUppercase), keyCode: keyCode(), characters: String(jamo))
        } else {
            add(flags: flags(shift: letter.isUppercase || rng.chance(5)), keyCode: keyCode(), characters: String(letter))
        }
    }

    /// The keys that type `trigger`, a snippet's trigger as stored.
    mutating func typeTrigger(_ trigger: String, ignoresCase: Bool) {
        var characters = Array(HangulTwoSet.typedJamo(trigger))
        if rng.chance(12), characters.count > 1 { characters.removeLast(1 + rng.below(characters.count - 1)) }
        for character in characters {
            if let letter = letterFor[character] {
                // A jamo of the trigger: its key, in either source.
                typeLetter(letter)
            } else if character.isLetter, character.isASCII {
                let flip = ignoresCase ? rng.chance(40) : rng.chance(4)
                let cased = flip ? (character.isUppercase ? character.lowercased() : character.uppercased()) : String(character)
                typeLetter(Character(cased))
            } else {
                add(flags: flags(shift: rng.chance(10)), keyCode: keyCode(), characters: String(character))
            }
            if rng.chance(2) { noise() }
        }
    }

    mutating func delimiter() {
        let typed = rng.pick([" ", " ", " ", "\t", "\r", "\n", " x", "\r\n"])
        add(flags: flags(shift: rng.chance(10)), keyCode: rng.pick([49, 48, 36, 76, 0]), characters: typed)
    }

    mutating func noise() {
        switch rng.below(100) {
        case 0..<30: typeLetter(rng.pick(Array("zqkgsrfma;1hdAbRQ")))
        case 30..<44: delimiter()
        case 44..<56:
            add(flags: flags(shift: rng.chance(10)), keyCode: kVK_Delete, characters: rng.pick(["\u{7F}", "", "\u{8}"]))
        case 56..<61:
            add(flags: flags(shift: false), keyCode: rng.pick(specialKeyCodes.filter { $0 != kVK_Delete }),
                characters: rng.pick(["\u{F702}", "", "\u{1B}", "a"]))
        case 61..<66:
            let chord = rng.pick([CGEventFlags.maskCommand, .maskControl, [.maskCommand, .maskShift]])
            add(flags: chord, keyCode: rng.pick(plainKeyCodes + [kVK_Delete]), characters: rng.pick(["z", "v", "", " "]))
        case 66..<70:
            add(type: rng.pick([.leftMouseDown, .rightMouseDown]), userData: rng.pick([0, FrozenSnippetHandler.syntheticMarker]),
                flags: flags(shift: false), keyCode: 0, characters: "")
        case 70..<72:
            add(type: rng.pick([.keyUp, .flagsChanged, .leftMouseUp]), flags: flags(shift: false), keyCode: keyCode(), characters: "a")
        case 72..<75:
            add(secure: true, flags: flags(shift: false), keyCode: keyCode(), characters: rng.pick(["a", " ", "ㅋ", ""]))
        case 75..<79:
            // Our own output: never judged, even under secure input or with ⌘.
            add(userData: FrozenSnippetHandler.syntheticMarker, secure: rng.chance(20),
                flags: rng.chance(20) ? .maskCommand : flags(shift: false),
                keyCode: rng.pick(plainKeyCodes + [kVK_Delete, kVK_LeftArrow]), characters: rng.pick(["R0<", " ", "", "ㅋ"]))
        case 79..<82:
            add(userData: otherOwnMarker, flags: flags(shift: false), keyCode: 80, characters: rng.pick(["\u{F716}", ""]))
        case 82..<85:
            add(flags: flags(shift: false), keyCode: rng.pick([122, 80, 0x3F, 0]), characters: "")
        case 85..<93:
            // More than one unit in one event, marks that join the character
            // before them, a surrogate pair and half of one.
            let units: [[UniChar]] = [Array("ab".utf16), Array("e\u{301}".utf16), [0x301], [0x302], Array("😀".utf16),
                                      [0xD83D], [0xDE00], Array("abcd".utf16), Array("x ".utf16), Array("ㅋㅋ".utf16),
                                      [0x1100], [0x1161], [0x11A8], [0x200D]]
            let event = FrozenEvent(type: .keyDown, userData: 0, secureInput: false, flags: flags(shift: rng.chance(20)),
                                    keyCode: keyCode(), characters: rng.pick(units))
            steps.append(Step(event: event, expandAnswer: !rng.chance(10)))
        case 93..<96:
            // Past the 64 character limit, sometimes with backspaces after.
            for _ in 0..<(60 + rng.below(20)) { typeLetter(rng.pick(Array("abzk"))) }
            for _ in 0..<rng.below(30) { add(flags: flags(shift: false), keyCode: kVK_Delete, characters: "\u{7F}") }
        default:
            korean.toggle()
        }
    }

    mutating func build() {
        let actions = 20 + rng.below(60)
        for _ in 0..<actions {
            if rng.chance(55), !snippets.isEmpty {
                // Context that may or may not join a Korean trigger.
                if rng.chance(25) { typeLetter(rng.pick(Array("gkzs1;"))) }
                let snippet = rng.pick(snippets)
                typeTrigger(snippet.trigger, ignoresCase: snippet.ignoresCase)
                if snippet.expansion == .afterDelimiter ? rng.chance(80) : rng.chance(15) { delimiter() }
            } else {
                noise()
            }
        }
    }
}

// MARK: - The new side, fed exactly as TypingTap.handle feeds it

/// Mirrors the translation in Services/TypingTap.swift `handle`: keep the two in step.
private func rawKey(_ event: FrozenEvent) -> (raw: RawKey, secureInput: Bool)? {
    switch event.type {
    case .leftMouseDown, .rightMouseDown:
        return (RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false, characters: ""), false)
    case .keyDown:
        let origin = OwnKeyEvent.origin(ofUserData: event.userData)
        let own = origin != .physical
        let characters = own ? [] : event.characters
        return (RawKey(kind: .keyDown,
                       origin: origin,
                       stroke: KeyStroke(keyCode: UInt16(truncatingIfNeeded: event.keyCode), rawFlags: event.flags.rawValue),
                       isRepeat: false,
                       characters: String(utf16CodeUnits: characters, count: characters.count)),
                own ? false : event.secureInput)
    default:
        return nil
    }
}

private struct Outcome: Equatable {
    var passes: Bool
    var expand: FrozenExpand?
    var buffer: String
    var screen: String
}

private func expandArguments(_ plan: ReplacementPlan?) -> FrozenExpand? {
    guard let plan else { return nil }
    precondition(plan.steps.count == 1, "a phase 1 plan is one snippet step")
    guard case .snippet(let insert) = plan.steps[0] else { return nil }
    return FrozenExpand(replacement: insert.template,
                        deleteCount: insert.deleteCount,
                        typedTrigger: insert.typedTrigger,
                        trailingKeyCode: insert.trailing?.keyCode,
                        trailingFlags: insert.trailing?.rawFlags ?? 0,
                        trailingText: insert.trailingText,
                        failureKeyCode: insert.failure?.keyCode,
                        failureFlags: insert.failure?.rawFlags ?? 0)
}

private struct Coverage {
    var immediateClaims = 0, delimiterClaims = 0, composedErase = 0, completionSafeErase = 0
    var unsafeCompletions = 0, executorRefused = 0, ownOutput = 0, mouseResets = 0, secureResets = 0
    var chordResets = 0, caretResets = 0, backspaceOnText = 0, backspaceOnEmpty = 0, atLimit = 0
    var noCharacters = 0, joinedPrevious = 0, multiUnit = 0, ignoredCaseClaims = 0, otherTypes = 0, otherOwnPassed = 0

    var unreached: [String] {
        Mirror(reflecting: self).children.compactMap { ($0.value as? Int) == 0 ? $0.label : nil }
    }
}

private func describe(_ event: FrozenEvent) -> String {
    "type=\(event.type.rawValue) userData=\(String(event.userData, radix: 16)) secure=\(event.secureInput) "
        + "flags=\(String(event.flags.rawValue, radix: 16)) keyCode=\(event.keyCode) units=\(event.characters.map { String($0, radix: 16) })"
}

/// nil when every event of the script agreed.
private func runScript(seed: UInt64, _ coverage: inout Coverage) -> String? {
    var rng = RNG(seed: seed)
    let snippets = makeSnippets(&rng)
    var maker = ScriptMaker(rng: rng, korean: rng.chance(50), snippets: snippets)
    maker.build()

    let frozen = FrozenSnippetHandler()
    frozen.reloadSnippets(snippets)
    var gate = TypingGate()
    let config = SnippetConsumer.Config(snippets)
    // The tap only runs with something to expand; an empty set is replayed too.
    gate.snippets = SnippetConsumer(config: config)
    guard config.isEmpty == !frozen.hasWork else { return "seed \(seed): hasWork differs" }

    for (index, step) in maker.steps.enumerated() {
        let event = step.event
        let before = frozen.buffer

        // Phase 2, the one listed difference: another FixDock tool's marked
        // event (the fast switch's pulse, quit protection's copy) used to
        // enter the buffers as typing. Now it passes and changes nothing.
        // The old side is not shown it, or every later comparison would
        // carry that one event.
        if event.type == .keyDown, let (raw, secureInput) = rawKey(event), raw.origin == .otherOwn {
            let before = (gate.state.chunk.keyedText, gate.state.chunk.typedText)
            let response = gate.receive(raw, secureInput: secureInput, now: 0)
            // The snippet buffers stay; the layout fix's view of the word is dropped, as the
            // pulse may have switched the source. An empty word has nothing to drop (phase 6).
            if response != GateResponse() || (gate.state.chunk.keyedText, gate.state.chunk.typedText) != before
                || (gate.state.chunk.anchored && !gate.state.chunk.keys.isEmpty) || gate.isHolding {
                return "seed \(seed) step \(index): another tool's event was not passed untouched: \(describe(event))"
            }
            coverage.otherOwnPassed += 1
            continue
        }

        frozen.expandAnswer = step.expandAnswer
        let frozenPasses = frozen.handle(event)
        let old = Outcome(passes: frozenPasses, expand: frozen.lastExpand, buffer: frozen.buffer, screen: frozen.screen)

        // The gate with an executor that answers at once: begin, one last
        // submit, the kick. Refused (the paste path was busy): abandoned,
        // and the gate sends the swallowed key on, which is "the key passes".
        var plan: ReplacementPlan?
        var passes = true
        if let (raw, secureInput) = rawKey(event) {
            let response = gate.receive(raw, secureInput: secureInput, now: 0)
            passes = response.pass
            if let start = response.start {
                plan = start.plan
                guard !response.pass, let ticket = response.keep, gate.begin(start.id),
                      gate.submit(start.id, step.expandAnswer ? [.text("x")] : [], last: true, abandoned: !step.expandAnswer)
                else { return "seed \(seed) step \(index): the gate did not take the plan through" }
                let end = gate.kick(secureInput: false, now: 0)
                let want: [GateCommand] = step.expandAnswer ? [.output(.text("x")), .discard(ticket)] : [.sendOn(ticket)]
                if end.commands != want || end.start != nil || gate.isHolding {
                    return "seed \(seed) step \(index): the plan ended with \(end.commands), want \(want)"
                }
                passes = !step.expandAnswer
            } else if !response.pass || response.keep != nil || !response.commands.isEmpty {
                return "seed \(seed) step \(index): a key was held with no plan running"
            }
        }
        let new = Outcome(passes: passes, expand: expandArguments(plan),
                          buffer: gate.state.chunk.keyedText, screen: gate.state.chunk.typedText)

        if old != new {
            return "seed \(seed) step \(index): \(describe(event))\n  old \(old)\n  new \(new)\n  snippets \(snippets.map { "\($0.trigger)|\($0.expansion.rawValue)|\($0.enabled)|\($0.ignoresCase)" })"
        }

        let isKey = event.type == .keyDown
        let own = isKey && event.userData == FrozenSnippetHandler.syntheticMarker
        let commanded = !event.flags.intersection([.maskCommand, .maskControl]).isEmpty
        let typed = String(utf16CodeUnits: event.characters, count: event.characters.count)
        if !isKey {
            if event.type == .leftMouseDown || event.type == .rightMouseDown { coverage.mouseResets += 1 } else { coverage.otherTypes += 1 }
        } else if own {
            coverage.ownOutput += 1
        } else if event.secureInput {
            coverage.secureResets += 1
        } else if commanded {
            coverage.chordResets += 1
        } else if event.keyCode == kVK_Delete {
            if before.isEmpty { coverage.backspaceOnEmpty += 1 } else { coverage.backspaceOnText += 1 }
        } else if specialKeyCodes.contains(event.keyCode) {
            coverage.caretResets += 1
        } else if event.characters.isEmpty {
            coverage.noCharacters += 1
        } else if let expand = old.expand {
            if expand.trailingKeyCode != nil { coverage.delimiterClaims += 1 } else { coverage.immediateClaims += 1 }
            if expand.typedTrigger.isEmpty { coverage.composedErase += 1 } else { coverage.completionSafeErase += 1 }
            if old.passes { coverage.executorRefused += 1 }
            if !expand.typedTrigger.isEmpty, !expand.replacement.contains("<\(expand.typedTrigger)") { coverage.ignoredCaseClaims += 1 }
        } else if let first = typed.first, !TextSnippetSupport.delimiters.contains(first) {
            if old.buffer.isEmpty { coverage.unsafeCompletions += 1 }
            if old.buffer.count == TextSnippetSupport.bufferLimit { coverage.atLimit += 1 }
            if event.characters.count > 1 { coverage.multiUnit += 1 }
            if !old.buffer.isEmpty, old.buffer.count <= before.count, before.count < TextSnippetSupport.bufferLimit { coverage.joinedPrevious += 1 }
        }
    }
    return nil
}

// MARK: - Hangul snippet cases, through both sides

private func snippet(_ trigger: String, _ out: String, _ mode: TextSnippet.Expansion) -> TextSnippet {
    var s = TextSnippet(); s.trigger = trigger; s.replacement = out; s.expansion = mode; return s
}
private let hangulSnippets = [
    snippet("ㅋ1", "K1OK", .immediate), snippet("ㅋ2", "K2OK", .immediate),
    snippet("ㅋ3", "K3OK", .immediate), snippet("ㅋ4", "K4OK", .immediate),
    snippet(":+email", "EMAILOK", .immediate), snippet(":+mail", "MAILOK", .afterDelimiter),
    snippet(";zq", "SNIPOK", .immediate), snippet(";dhk", "WAOK", .immediate),
    snippet(";gksrmf", "HANGULOK", .immediate), snippet("zz", "ZZOK", .afterDelimiter),
    snippet("한글", "SYLOK", .immediate), snippet("ㅃ1", "SSANGOK", .immediate),
    snippet("값;", "GAPSOK", .immediate),
]

private func events(_ keys: String, korean: Bool) -> [FrozenEvent] {
    keys.map { key in
        let typed = String(korean ? (jamoFor[key] ?? key) : key)
        return FrozenEvent(type: .keyDown, userData: 0, secureInput: false,
                           flags: key.isUppercase ? .maskShift : [], keyCode: 0, characters: Array(typed.utf16))
    }
}

/// Expansion text and backspaces, or "-" when the keys go through.
private func typeOld(_ keys: String, korean: Bool) -> String {
    let frozen = FrozenSnippetHandler()
    frozen.reloadSnippets(hangulSnippets)
    var results: [String] = []
    for event in events(keys, korean: korean) {
        _ = frozen.handle(event)
        if let m = frozen.lastExpand { results.append("\(m.replacement)/\(m.deleteCount)") }
    }
    return results.isEmpty ? "-" : results.joined(separator: ",")
}

private func typeNew(_ keys: String, korean: Bool) -> String {
    var gate = TypingGate()
    gate.snippets = SnippetConsumer(config: SnippetConsumer.Config(hangulSnippets))
    var results: [String] = []
    for event in events(keys, korean: korean) {
        guard let (raw, secureInput) = rawKey(event) else { continue }
        guard let start = gate.receive(raw, secureInput: secureInput, now: 0).start else { continue }
        if let m = expandArguments(start.plan) { results.append("\(m.replacement)/\(m.deleteCount)") }
        _ = gate.begin(start.id)
        _ = gate.submit(start.id, [.text("x")], last: true)
        _ = gate.kick(secureInput: false, now: 0)
    }
    return results.isEmpty ? "-" : results.joined(separator: ",")
}

final class SnippetHandlingTests: XCTestCase {
    func testHangulSnippetCases() {
        func check(_ keys: String, korean: Bool, _ want: String, _ why: String, line: UInt = #line) {
            XCTAssertEqual(typeOld(keys, korean: korean), want, "old: \(why)", line: line)
            XCTAssertEqual(typeNew(keys, korean: korean), want, "new: \(why)", line: line)
        }
        // Hangul jamo + digit, and a Latin trigger, typed in Korean.
        check("z1", korean: true, "K1OK/1", "ㅋ1: one backspace clears the composing ㅋ")
        check("z2", korean: true, "K2OK/1", "ㅋ2")
        check("z3", korean: true, "K3OK/1", "ㅋ3")
        check("z4", korean: true, "K4OK/1", "ㅋ4")
        check("zz1", korean: true, "K1OK/1", "ㅋㅋ1: ㅋ after ㅋ starts a new letter")
        check("dkssudz1", korean: true, "K1OK/1", "안녕ㅋ1: ㅋ cannot join 녕")
        check("gkz1", korean: true, "-", "하+ㅋ composes 핰: count unknowable, keys go through")
        check("z1", korean: false, "-", "ABC z1 is not ㅋ1")
        check(":+email", korean: true, "EMAILOK/5", "Latin trigger in Korean: :+드먀 = 1+1+1+2")
        check(":+email", korean: false, "EMAILOK/6", "Latin trigger in ABC")
        check(":+mail ", korean: true, "MAILOK/5", "afterDelimiter Latin in Korean: field :+ㅡ먀ㅣ (ㅣ composing) = 5")
        // #73 cases stay as they were.
        check(";zq", korean: true, "SNIPOK/2", "#73 ;zq")
        check(";dhk", korean: true, "WAOK/3", "#73 ;dhk compound vowel")
        check(";gksrmf", korean: true, "HANGULOK/4", "#73 ;gksrmf committed + composing")
        check(";zq", korean: false, "SNIPOK/2", "#73 ;zq in ABC")
        check("zz ", korean: true, "ZZOK/2", "#73 zz+space")
        check("gkzz ", korean: true, "-", "하+zz: first ㅋ joins 하, keys go through")
        check("gzz ", korean: true, "ZZOK/2", "ㅎ then zz: ㅋ cannot join a lone ㅎ, so it expands")
        // Syllable and compound triggers are spelled as their keys.
        check("gksrmf", korean: true, "SYLOK/3", "한글 trigger: 한 + 그(2)")
        check("Q1", korean: true, "SSANGOK/2", "ㅃ1 with Shift: a composing ㅃ takes two backspaces, ㅂ first")
        check("rkqt;", korean: true, "GAPSOK/4", "값; : 값 still composing, one backspace per key")
    }

    func testRandomScriptsMatchTheFrozenHandler() {
        var coverage = Coverage()
        for seed in 1...scripts {
            if let mismatch = runScript(seed: seed, &coverage) { return XCTFail(mismatch) }
        }
        XCTAssertEqual(coverage.unreached, [], "every kind of event the comparison is about was replayed")
    }
}
