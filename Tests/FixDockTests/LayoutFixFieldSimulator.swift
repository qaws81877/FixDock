// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
@testable import FixDock

// The field and live gate the broad and gap layout-fix tests share. Internal,
// not private: both test files use these types. Names are prefixed so they do
// not clash with helpers in other test files.

internal enum LayoutFixSimMode: String {
    case off = "tool off"
    case wordEnd = "word end"
    case whileTyping = "3.4 on"
}

private let layoutFixCommandFlag: UInt64 = 1 << 20
private let layoutFixDeleteStroke = KeyStroke(keyCode: 0x33, rawFlags: 0)
private let layoutFixKeyCodes: [Character: UInt16] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
    "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32,
    "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
]
private let layoutFixLetterFor = Dictionary(uniqueKeysWithValues: layoutFixKeyCodes.map { ($1, $0) })

internal struct LayoutFixField {
    var committed: [Character] = []
    var open: [Character] = []
    var selectedAll = false

    func showsWordStart(_ word: String) -> Bool {
        let units = Array(shown.utf16), length = word.utf16.count
        guard units.count >= length else { return false }
        let atStart = units.count == length
        let read = String(utf16CodeUnits: Array(units.suffix(length + (atStart ? 0 : 1))), count: length + (atStart ? 0 : 1))
        return LayoutFixPlanner.showsWordStart(word, read: read, atFieldStart: atStart)
    }

    mutating func deleteWord() {
        commit()
        while committed.last?.isWhitespace == true { committed.removeLast() }
        while let last = committed.last, !last.isWhitespace { committed.removeLast() }
    }

    var shown: String {
        String(committed) + HangulTwoSet.hangul(fromKeySpace: String(open.compactMap(HangulTwoSet.key(typing:))))
    }

    mutating func type(_ key: TypedKey) {
        if selectedAll { self = LayoutFixField() }
        guard let jamo = key.typed.first, HangulTwoSet.isJamo(jamo) else {
            commit()
            committed += Array(key.typed)
            return
        }
        let before = HangulTwoSet.hangul(fromKeySpace: String(open.compactMap(HangulTwoSet.key(typing:))))
        let after = HangulTwoSet.hangul(fromKeySpace: String((open + [jamo]).compactMap(HangulTwoSet.key(typing:))))
        if after.count == 1 || open.isEmpty {
            open.append(jamo)
        } else if after.count == 2, before.count == 1, after.first != before.first {
            let moved = open.removeLast()
            commit()
            open = [moved, jamo]
        } else {
            commit()
            open = [jamo]
        }
    }

    mutating func commit() {
        committed += Array(HangulTwoSet.hangul(fromKeySpace: String(open.compactMap(HangulTwoSet.key(typing:)))))
        open = []
    }

    /// As the macOS 2-Set input method does (measured 2026-11-15): a double
    /// consonant starting the open syllable leaves its single one first.
    static let singleOf: [Character: Character] = ["ㄲ": "ㄱ", "ㄸ": "ㄷ", "ㅃ": "ㅂ", "ㅆ": "ㅅ", "ㅉ": "ㅈ"]

    mutating func backspace() {
        if selectedAll { self = LayoutFixField(); return }
        if open.count == 1, let single = Self.singleOf[open[0]] {
            open[0] = single
        } else if !open.isEmpty { open.removeLast() } else if !committed.isEmpty { committed.removeLast() }
    }

    mutating func inject(_ text: String) {
        if selectedAll { self = LayoutFixField() }
        commit()
        committed += Array(text)
    }
}

/// One field behind the gate with the live source and an executor that runs
/// plans as TypingTap does, the hand-off to the target always arriving (the
/// fast switch installed).
internal struct LayoutFixLive {
    var gate = TypingGate()
    var field = LayoutFixField()
    var source: TypedSource = .latin
    var kept: [Int: RawKey] = [:]
    var plans = 0
    var skips: [LayoutFixSkip] = []
    /// A Return the gate kept and sends on lands as a newline. The broad
    /// corpus never types Return; the gap cases do.
    var replaysReturn: Bool
    let now: TimeInterval = 100

    static let rules = LayoutFixRules(latin: LayoutFixFixture.latin, hangul: LayoutFixFixture.hangul)

    /// The person switches the source (their key, the menu): macOS tells of
    /// it, and that notice drops what a hand-off still owed (P5). Between
    /// words only; a switch inside a corpus word stays a plain source change.
    mutating func personSwitches(to new: TypedSource) {
        guard new != source else { return }
        source = new
        if gate.state.chunk.keys.isEmpty { gate.sourceDidChange(to: new) }
    }

    init(_ mode: LayoutFixSimMode, replaysReturn: Bool = false) {
        self.replaysReturn = replaysReturn
        if mode != .off {
            gate.layoutFix = LayoutFixConsumer(config: .init(rules: Self.rules, ignoredApps: [], whileTyping: mode == .whileTyping))
        }
        gate.frontApp = "com.example.editor"
        gate.reset()
    }

    func characters(_ stroke: KeyStroke, as typing: TypedSource) -> String {
        guard let letter = layoutFixLetterFor[stroke.keyCode] else { return "" }
        let capital = Character(letter.uppercased())
        if typing == .hangul2 {
            return String(LayoutFixFixture.jamoFor[stroke.shift && "QWERTOP".contains(capital) ? capital : letter]!)
        }
        return stroke.shift ? String(capital) : String(letter)
    }

    mutating func deliver(_ stroke: KeyStroke, _ characters: String) {
        if stroke.commandOrControl { return }
        if stroke.keyCode == 0x33 {
            if stroke.option { field.deleteWord() } else { field.backspace() }
            return
        }
        if stroke.keyCode == 0x7B || stroke.keyCode == 0x7C { field.commit(); return }
        let typed = layoutFixLetterFor[stroke.keyCode] != nil ? self.characters(stroke, as: source) : characters
        if !typed.isEmpty { field.type(TypedKey(stroke: stroke, isRepeat: false, typed: typed)) }
    }

    mutating func apply(_ commands: [GateCommand]) {
        for command in commands {
            switch command {
            case .output(.key(let stroke)):
                let replayed: String
                if stroke.keyCode == 49 {
                    replayed = " "
                } else if replaysReturn && stroke.keyCode == 36 {
                    replayed = "\n"
                } else {
                    replayed = ""
                }
                deliver(stroke, replayed)
            case .output(.text(let text)): field.inject(text)
            case .output: break
            case .sendOn(let ticket): if let raw = kept.removeValue(forKey: ticket) { deliver(raw.stroke, raw.characters) }
            case .discard(let ticket): kept[ticket] = nil
            }
        }
    }

    mutating func press(_ raw: RawKey) {
        let response = gate.receive(raw, secureInput: false, now: now)
        if let ticket = response.keep, kept[ticket] == nil { kept[ticket] = raw }
        apply(response.commands)
        if response.pass, raw.kind == .keyDown { deliver(raw.stroke, raw.characters) }
        if let start = response.start { execute(start) }
        skips += gate.takeSkips()
    }

    mutating func kick() {
        let response = gate.kick(secureInput: false, now: now)
        apply(response.commands)
        if let start = response.start { execute(start) }
    }

    mutating func execute(_ start: ClaimedPlan) {
        plans += 1
        _ = gate.begin(start.id)
        var steps = start.plan.steps
        if steps.first == .waitForCommandUp { steps.removeFirst() }
        var handOff: TypedSource?
        if case .handOff(let target)? = steps.last { handOff = target; steps.removeLast() }
        var ok = true
        var events: [OutputEvent] = []
        for step in steps {
            switch step {
            case .expect(let shown): ok = ok && field.shown.hasSuffix(shown)
            case .expectWordStart(let word): ok = ok && field.showsWordStart(word)
            case .backspaces(let count, _): events += Array(repeating: .key(layoutFixDeleteStroke), count: count)
            case .text(let text): events.append(.text(text))
            case .key(let stroke): events.append(.key(stroke))
            case .snippet, .waitForCommandUp, .handOff: break
            }
        }
        guard ok else {
            _ = gate.submit(start.id, [], last: true, abandoned: true)
            kick()
            return
        }
        guard let midWord = start.plan.midWord else {
            _ = gate.submit(start.id, events, last: true)
            kick()
            if let handOff { source = handOff }
            return
        }
        _ = gate.submit(start.id, events, last: false)
        kick()
        guard gate.handingOff(start.id) else { return }
        source = midWord.target
        let after = LayoutFixPlanner.afterHandOff(midWord, live: source)
        let out: [OutputEvent] = after.steps.compactMap { step in
            switch step {
            case .key(let stroke): return .key(stroke)
            case .text(let text): return .text(text)
            default: return nil
            }
        }
        if gate.submit(start.id, out, last: true, unjudged: after.result == .text, midWord: after.result) { kick() }
    }

    mutating func type(_ text: String) {
        for character in text {
            if let code = layoutFixKeyCodes[Character(character.lowercased())] {
                let stroke = KeyStroke(keyCode: code, rawFlags: character.isUppercase ? LayoutFixFixture.shiftFlag : 0)
                press(RawKey(kind: .keyDown, origin: .physical, stroke: stroke, isRepeat: false, characters: characters(stroke, as: source)))
            } else {
                press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: character == " " ? 49 : 50, rawFlags: 0),
                             isRepeat: false, characters: String(character)))
            }
        }
    }

    mutating func backspace() {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: layoutFixDeleteStroke, isRepeat: false, characters: "\u{7F}"))
    }

    mutating func optionBackspace() {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0x33, rawFlags: LayoutFixFixture.optionFlag),
                     isRepeat: false, characters: "\u{7F}"))
    }

    mutating func commandA() {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: layoutFixCommandFlag),
                     isRepeat: false, characters: "a"))
        field.selectedAll = true
    }

    mutating func arrow(_ code: UInt16) {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: code, rawFlags: 0), isRepeat: false, characters: ""))
    }

    mutating func click() {
        press(RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false, characters: ""))
    }
}
