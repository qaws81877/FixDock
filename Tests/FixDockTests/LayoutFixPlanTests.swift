// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// layoutfix-plans: phase 3 of docs/typo-switch.md (5.4, 5.5). What a word-end
// change does to the screen: how many backspaces, what text, which delimiter.
// The field is simulated: Latin keys are one character each, Korean keys are
// composed, and a backspace takes one key of the open syllable or one whole
// committed character.

import Foundation
import XCTest
@testable import FixDock

private let jamoFor = LayoutFixFixture.jamoFor
private let shiftFlag = LayoutFixFixture.shiftFlag
private enum Source { case en, ko }
private func keys(_ text: String, _ source: Source) -> [TypedKey] {
    text.map { character in
        var typed = character
        if source == .ko, let jamo = jamoFor[character] ?? jamoFor[Character(character.lowercased())] { typed = jamo }
        return TypedKey(stroke: KeyStroke(keyCode: 0, rawFlags: character.isUppercase ? shiftFlag : 0), isRepeat: false, typed: String(typed))
    }
}

/// A text field under the Korean input method, enough for this: the text
/// committed so far and the keys of the syllable still open.
private struct Field {
    var committed: [Character] = []
    var open: [Character] = []      // jamo keys of the open syllable
    /// Command-A selected everything: the next key replaces it.
    var selectedAll = false

    /// What the executor's `expectWordStart` asks (7.10), through the
    /// product's own check: the field's text read as `wordBeforeCaret` reads
    /// it, the word's UTF-16 units and the one in front, or the word alone at
    /// the field's start.
    func showsWordStart(_ word: String) -> Bool {
        let units = Array(shown.utf16), length = word.utf16.count
        guard units.count >= length else { return false }
        let atStart = units.count == length
        let read = String(utf16CodeUnits: Array(units.suffix(length + (atStart ? 0 : 1))), count: length + (atStart ? 0 : 1))
        return LayoutFixPlanner.showsWordStart(word, read: read, atFieldStart: atStart)
    }

    /// Option-Backspace: the spaces before the caret, then the word before them.
    mutating func deleteWord() {
        commit()
        while committed.last?.isWhitespace == true { committed.removeLast() }
        while let last = committed.last, !last.isWhitespace { committed.removeLast() }
    }

    var shown: String { String(committed) + HangulTwoSet.hangul(fromKeySpace: String(open.compactMap(HangulTwoSet.key(typing:)))) }

    mutating func type(_ key: TypedKey) {
        if selectedAll { self = Field() }
        guard let jamo = key.typed.first, HangulTwoSet.isJamo(jamo) else {
            commit()
            committed += Array(key.typed)
            return
        }
        // The key joins the open syllable when composing it with the rest still gives one character
        // (or the last consonant moves on to start the next one).
        let before = HangulTwoSet.hangul(fromKeySpace: String(open.compactMap(HangulTwoSet.key(typing:))))
        let after = HangulTwoSet.hangul(fromKeySpace: String((open + [jamo]).compactMap(HangulTwoSet.key(typing:))))
        if after.count == 1 || open.isEmpty {
            open.append(jamo)
        } else if after.count == 2, before.count == 1, after.first != before.first {
            // A vowel took the last consonant: the first character is settled without it.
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

    /// The macOS 2-Set input method takes a double consonant that starts the
    /// open syllable in two backspaces: the first leaves its single consonant
    /// (measured 2026-11-15: T then Backspace shows ㅅ, 가써 then two show 가ㅅ).
    static let singleOf: [Character: Character] = ["ㄲ": "ㄱ", "ㄸ": "ㄷ", "ㅃ": "ㅂ", "ㅆ": "ㅅ", "ㅉ": "ㅈ"]

    mutating func backspace() {
        if selectedAll { self = Field(); return }
        if open.count == 1, let single = Self.singleOf[open[0]] {
            open[0] = single
        } else if !open.isEmpty { open.removeLast() } else if !committed.isEmpty { committed.removeLast() }
    }

    /// Text injected as Unicode-string events is committed text.
    mutating func inject(_ text: String) {
        if selectedAll { self = Field() }
        commit()
        committed += Array(text)
    }
}

private let space = TypedKey(stroke: KeyStroke(keyCode: 49, rawFlags: 0), isRepeat: false, typed: " ")

/// Types `before` and the chunk, runs the plan on the field, and compares.
private func check(_ name: String, before: String = "", chunk: String, _ source: Source, to target: TypedSource, text: String,
           wantBackspaces: Int, wantField: String) {
    var field = Field()
    for key in keys(before, source) { field.type(key) }
    let chunkKeys = keys(chunk, source)
    for key in chunkKeys { field.type(key) }
    let token = LayoutToken(chunkKeys)
    let plan = LayoutFixPlanner.wordEnd(token, to: target, text: text, delimiter: space)
    var backspaces = -1
    var check: String?? = nil
    for step in plan.steps {
        switch step {
        case .backspaces(let count, let completionCheck):
            backspaces = count
            check = .some(completionCheck)
            for _ in 0..<count { field.backspace() }
        case .text(let text): field.inject(text)
        case .key(let stroke): if stroke == space.stroke { field.inject(" ") }
        case .expect(let shown): expect(field.shown.hasSuffix(shown), "\(name): the field shows \"\(shown)\" before the erase")
        case .expectWordStart(let word): expect(field.showsWordStart(word), "\(name): the field shows \"\(word)\" at a word start")
        case .snippet, .waitForCommandUp, .handOff: break
        }
    }
    let checkOK = target == .hangul2 ? check == .some(.some((token.keys + token.trailing).map(\.typed).joined())) : check == .some(.none)
    expect(backspaces == wantBackspaces && field.shown == wantField && checkOK && plan.steps.count == 5
               && plan.steps.last == .handOff(target),
           "\(name): \(backspaces) backspaces, field \"\(field.shown)\"" + (backspaces == wantBackspaces && field.shown == wantField ? "" : "  WANT \(wantBackspaces), \"\(wantField)\""))
}

private let undoRules = LayoutFixRules(latin: LayoutFixFixture.latin, hangul: LayoutFixFixture.hangul)
private let commandFlag: UInt64 = 1 << 20
private let deleteStroke = KeyStroke(keyCode: 0x33, rawFlags: 0)

/// One app's field, the gate in front of it, and the system's key-down count.
private struct Session {
    var gate = TypingGate()
    var field = Field()
    var keyDowns: UInt64 = 0
    var now: TimeInterval = 100
    var notices: [LayoutFixNotice] = []
    var plans = 0

    init() {
        gate.layoutFix = LayoutFixConsumer(config: .init(rules: undoRules, ignoredApps: []))
        gate.frontApp = "com.example.editor"
        gate.reset()
    }

    /// A physical key. A claimed plan is run as the executor would, its
    /// output posted at the kick and put on the field.
    mutating func press(_ raw: RawKey) {
        let response = gate.receive(raw, secureInput: false, now: now)
        if response.pass {
            keyDowns += 1
            if raw.stroke.commandOrControl { return }
            if raw.stroke == deleteStroke { field.backspace() } else if let first = jamoOrText(raw) { field.type(first) }
        }
        guard let start = response.start else { return }
        plans += 1
        _ = gate.begin(start.id)
        var events: [OutputEvent] = []
        let expected = start.plan.steps.lazy.compactMap { step -> String? in if case .expect(let shown) = step { return shown } else { return nil } }.first
        let wordStart = start.plan.steps.lazy.compactMap { step -> String? in if case .expectWordStart(let word) = step { return word } else { return nil } }.first
        if let shown = expected, !field.shown.hasSuffix(shown) {
            refuse(start, raw)
            return
        }
        if let word = wordStart, !field.showsWordStart(word) {
            refuse(start, raw)
            return
        }
        for step in start.plan.steps {
            switch step {
            case .backspaces(let count, _): events += Array(repeating: .key(deleteStroke), count: count)
            case .text(let text): events.append(.text(text))
            case .key(let stroke): events.append(.key(stroke))
            // The fast switch is off here: no hand-off.
            case .snippet, .waitForCommandUp, .expect, .expectWordStart, .handOff: break
            }
        }
        _ = gate.submit(start.id, events, last: true)
        let kick = gate.kick(secureInput: false, now: now)
        for command in kick.commands {
            guard case .output(let event) = command else { continue }
            switch event {
            case .key(let stroke) where stroke == deleteStroke: field.backspace()
            case .key(let stroke): field.inject(stroke.keyCode == 48 ? "\t" : stroke.keyCode == 36 ? "\r" : " ")
            case .text(let text): field.inject(text)
            case .keyDown, .keyUp: break
            }
            if case .keyUp = event {} else { keyDowns += 1 }
        }
        notices += kick.notices
    }

    /// The field does not show the word: nothing is erased, the key goes on.
    private mutating func refuse(_ start: ClaimedPlan, _ raw: RawKey) {
        _ = gate.submit(start.id, [], last: true, abandoned: true)
        let kick = gate.kick(secureInput: false, now: now)
        for command in kick.commands where !raw.stroke.commandOrControl {
            if case .sendOn = command { field.type(TypedKey(stroke: raw.stroke, isRepeat: false, typed: raw.characters)) }
        }
    }

    mutating func backspace() { press(RawKey(kind: .keyDown, origin: .physical, stroke: deleteStroke, isRepeat: false, characters: "\u{7F}")) }
    mutating func commandA() {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: commandFlag), isRepeat: false, characters: "a"))
        field.selectedAll = true
    }
    mutating func optionBackspace() {
        let response = gate.receive(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0x33, rawFlags: 1 << 19),
                                           isRepeat: false, characters: "\u{7F}"), secureInput: false, now: now)
        if response.pass { keyDowns += 1; field.deleteWord() }
    }
    mutating func arrowLeft() {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0x7B, rawFlags: 0), isRepeat: false, characters: ""))
    }

    private func jamoOrText(_ raw: RawKey) -> TypedKey? {
        raw.characters.isEmpty ? nil : TypedKey(stroke: raw.stroke, isRepeat: false, typed: raw.characters)
    }

    mutating func type(_ text: String, _ source: Source) {
        for key in keys(text, source) {
            press(RawKey(kind: .keyDown, origin: .physical, stroke: key.stroke, isRepeat: false, characters: key.typed))
        }
    }
    /// What a reported case showed (2026-11-13): the tap read the keys as
    /// Latin letters while the field's input method composed them as Hangul.
    mutating func typeDiverged(_ text: String) {
        for (latin, jamo) in zip(keys(text, .en), keys(text, .ko)) {
            let response = gate.receive(RawKey(kind: .keyDown, origin: .physical, stroke: latin.stroke, isRepeat: false,
                                               characters: latin.typed), secureInput: false, now: now)
            if response.pass { keyDowns += 1; field.type(jamo) }
        }
    }
    mutating func space() { press(RawKey(kind: .keyDown, origin: .physical, stroke: space_.stroke, isRepeat: false, characters: " ")) }
    mutating func commandZ(flags: UInt64 = commandFlag) {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 6, rawFlags: flags), isRepeat: false, characters: "z"))
    }
}

private let space_ = space

private func undoCase(_ name: String, want: String, wantPlans: Int, wantNotices: [LayoutFixNotice] = [], _ steps: (inout Session) -> Void) {
    var session = Session()
    steps(&session)
    let ok = session.field.shown == want && session.plans == wantPlans && session.notices == wantNotices
    expect(ok, "\(name): field \"\(session.field.shown)\", \(session.plans) plans, notices \(session.notices)"
               + (ok ? "" : "  WANT \"\(want)\", \(wantPlans) plans, \(wantNotices)"))
}


private let dkssudKey = LearnedKey(keys: "dkssud", source: .latin)

private let keyCodes: [Character: UInt16] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
                                             "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32,
                                             "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46]
private let letterFor = Dictionary(uniqueKeysWithValues: keyCodes.map { ($1, $0) })

/// How the hand-off ends, as the executor sees it.
private enum Landing { case arrives, staysPut, thirdSource, appChanges, appChangesBeforeErase }

/// One app's field behind the gate, the input source that is live, and an
/// executor that runs plans as `TypingTap` does, the hand-off included.
private struct Live {
    var gate = TypingGate()
    var field = Field()
    /// The app that comes to the front (D16).
    var other = Field()
    var otherInFront = false
    /// nil: a source the rules do not read (typed as Latin letters here).
    var source: TypedSource?
    /// The field composes in this source whatever the tap reads (a reported case).
    var fieldSource: TypedSource?
    var handOffAvailable = true
    var landing = Landing.arrives
    /// The hand-off answers only when `land()` is called.
    var waits = false
    /// macOS's notice of the source change arrives after the word's keys
    /// went out again, as it does in the app (2026-11-20).
    var lateNotice = false
    /// The late notices are held back until `deliverNotices()` (review F2):
    /// macOS's notices are handled on the main thread, after the next plan
    /// may have ended, and each reads the source live when it is handled.
    var deferNotices = false
    var owedNotices = 0
    /// P5: until the deferred notices are delivered, keys come stamped with the
    /// characters of the source before the last hand-off (macOS, 2026-11-22).
    var staleStamps = false
    var stamp: TypedSource?
    /// From this plan on (1 is the first), a hand-off while typing is not
    /// possible (review F6: the first lands, the second is refused).
    var handOffRefusedFromPlan: Int?
    /// macOS secure input is on (a password field).
    var secureInput = false
    var kept: [Int: RawKey] = [:]
    var waiting: (id: PlanID, step: MidWordStep)?
    var plans = 0
    var notices: [LayoutFixNotice] = []
    /// A late completion the gate refused.
    var refused = 0
    let now: TimeInterval = 100

    init(_ source: TypedSource = .latin) {
        gate.layoutFix = LayoutFixConsumer(config: .init(rules: undoRules, ignoredApps: [], whileTyping: true))
        gate.frontApp = "com.example.editor"
        gate.reset()
        self.source = source
    }

    /// What a key types with `typing` live (the field's own reading when nil).
    func characters(_ stroke: KeyStroke, as typing: TypedSource?? = nil) -> String {
        guard let letter = letterFor[stroke.keyCode] else { return "" }
        let capital = Character(letter.uppercased())
        if (typing ?? (fieldSource ?? source)) == .hangul2 {
            return String(jamoFor[stroke.shift && "QWERTOP".contains(capital) ? capital : letter]!)
        }
        return stroke.shift ? String(capital) : String(letter)
    }

    /// A key event reaching the app in front.
    mutating func deliver(_ stroke: KeyStroke, _ characters: String) {
        if stroke.commandOrControl { return }
        let typed = letterFor[stroke.keyCode] != nil ? self.characters(stroke) : characters
        if otherInFront {
            if stroke == deleteStroke { other.backspace() } else if !typed.isEmpty { other.type(TypedKey(stroke: stroke, isRepeat: false, typed: typed)) }
        } else {
            if stroke == deleteStroke { field.backspace() } else if !typed.isEmpty { field.type(TypedKey(stroke: stroke, isRepeat: false, typed: typed)) }
        }
    }

    mutating func apply(_ commands: [GateCommand]) {
        for command in commands {
            switch command {
            case .output(.key(let stroke)): deliver(stroke, stroke.keyCode == 49 ? " " : "")
            case .output(.text(let text)): if otherInFront { other.inject(text) } else { field.inject(text) }
            case .output: break
            case .sendOn(let ticket): if let raw = kept.removeValue(forKey: ticket) { deliver(raw.stroke, raw.characters) }
            case .discard(let ticket): kept[ticket] = nil
            }
        }
    }

    mutating func press(_ raw: RawKey) {
        let response = gate.receive(raw, secureInput: secureInput, now: now)
        if let ticket = response.keep, kept[ticket] == nil { kept[ticket] = raw }
        apply(response.commands)
        if response.pass, raw.kind == .keyDown { deliver(raw.stroke, raw.characters) }
        if let start = response.start { execute(start) }
    }

    mutating func kick() {
        let response = gate.kick(secureInput: false, now: now)
        apply(response.commands)
        notices += response.notices
        if let start = response.start { execute(start) }
    }

    /// The executor, as `TypingTap.run` and `runPlain` do it.
    mutating func execute(_ start: ClaimedPlan) {
        plans += 1
        _ = gate.begin(start.id)
        var steps = start.plan.steps
        if steps.first == .waitForCommandUp { steps.removeFirst() }
        var handOff: TypedSource?
        if case .handOff(let target)? = steps.last { handOff = target; steps.removeLast() }
        let midWord = start.plan.midWord
        let available = handOffAvailable && handOffRefusedFromPlan.map { plans < $0 } ?? true
        var ok = !(midWord?.needsHandOff == true && !available)
        var events: [OutputEvent] = []
        for step in steps {
            switch step {
            case .expect(let shown): ok = ok && field.shown.hasSuffix(shown)
            case .expectWordStart(let word): ok = ok && field.showsWordStart(word)
            case .backspaces(let count, _): events += Array(repeating: .key(deleteStroke), count: count)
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
        guard let midWord else {
            _ = gate.submit(start.id, events, last: true)
            kick()
            if let handOff, handOffAvailable, landing == .arrives { source = handOff }
            return
        }
        _ = gate.submit(start.id, events, last: false)
        if landing == .appChangesBeforeErase {
            // The front app changed before the erase went out.
            otherInFront = true
            if gate.reset() { kick() }
            refused += gate.handingOff(start.id) ? 0 : 1
            return
        }
        kick()
        guard gate.handingOff(start.id) else { refused += 1; return }
        waiting = (start.id, midWord)
        if !waits { land() }
    }

    /// The hand-off answers.
    mutating func land() {
        guard let (id, step) = waiting else { return }
        waiting = nil
        let before = source
        switch landing {
        case .arrives: if handOffAvailable { source = step.target }
        case .staysPut, .appChangesBeforeErase: break
        case .thirdSource: source = nil
        case .appChanges:
            otherInFront = true
            if gate.reset() { kick() }
            // The executor's own check finds another app in front too.
            refused += gate.submit(id, [], last: true, unjudged: true, midWord: .dropped) ? 0 : 1
            return
        }
        let after = LayoutFixPlanner.afterHandOff(step, live: source)
        let events: [OutputEvent] = after.steps.compactMap { step in
            switch step {
            case .key(let stroke): return .key(stroke)
            case .text(let text): return .text(text)
            default: return nil
            }
        }
        if gate.submit(id, events, last: true, unjudged: after.result == .text, midWord: after.result) { kick() } else { refused += 1 }
        if lateNotice {
            if staleStamps, stamp == nil { stamp = before }
            if deferNotices { owedNotices += 1 } else { gate.sourceDidChange(to: source) }
        }
    }

    /// The held-back notices, each reading the source live now, as
    /// `TypingTap.inputSourceChanged` does.
    mutating func deliverNotices() {
        while owedNotices > 0 {
            owedNotices -= 1
            gate.sourceDidChange(to: source)
        }
        stamp = nil
    }

    /// Keys pressed by the person, read in the live source.
    mutating func type(_ text: String) {
        for character in text {
            if let code = keyCodes[Character(character.lowercased())] {
                let stroke = KeyStroke(keyCode: code, rawFlags: character.isUppercase ? shiftFlag : 0)
                // The tap reads the key in the live source.
                press(RawKey(kind: .keyDown, origin: .physical, stroke: stroke, isRepeat: false, characters: characters(stroke, as: .some(stamp ?? source))))
            } else {
                press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: character == " " ? 49 : 50, rawFlags: 0),
                             isRepeat: false, characters: String(character)))
            }
        }
    }
    mutating func click() {
        press(RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false, characters: ""))
    }
    mutating func commandZ() {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 6, rawFlags: commandFlag), isRepeat: false, characters: "z"))
    }
    mutating func commandA() {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: commandFlag), isRepeat: false, characters: "a"))
        field.selectedAll = true
    }
    mutating func functionKey() {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 80, rawFlags: 0x800000), isRepeat: false, characters: ""))
    }
    mutating func watchdog() { apply(gate.release()) }
    mutating func arrow() {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 123, rawFlags: 0x800000), isRepeat: false, characters: ""))
    }
    mutating func backspace() {
        press(RawKey(kind: .keyDown, origin: .physical, stroke: deleteStroke, isRepeat: false, characters: "\u{7F}"))
    }
    /// The fast switch's own pulse key (an F-key it posts) while a hand-off waits for it.
    mutating func pulse() {
        press(RawKey(kind: .keyDown, origin: .otherOwn, stroke: KeyStroke(keyCode: 80, rawFlags: 0x800000), isRepeat: false, characters: ""))
    }
}


private func liveCase(_ name: String, want: String, wantOther: String = "", wantPlans: Int, wantSource: TypedSource?? = nil,
              wantNotices: [LayoutFixNotice] = [], wantRefused: Int = 0, start: TypedSource = .latin, _ steps: (inout Live) -> Void) {
    var live = Live(start)
    steps(&live)
    let sourceOK = wantSource.map { $0 == live.source } ?? true
    let ok = live.field.shown == want && live.other.shown == wantOther && live.plans == wantPlans && sourceOK
        && live.notices == wantNotices && live.refused == wantRefused && !live.gate.isHolding && live.kept.isEmpty
    expect(ok, "\(name): field \"\(live.field.shown)\", other \"\(live.other.shown)\", \(live.plans) plans, source \(live.source.map(\.rawValue) ?? "other"), notices \(live.notices.count), refused \(live.refused)"
               + (ok ? "" : "  WANT \"\(want)\", \"\(wantOther)\", \(wantPlans) plans, \(wantSource.map { $0?.rawValue ?? "other" } ?? "any"), \(wantNotices), refused \(wantRefused); holding \(live.gate.isHolding), kept \(live.kept.count)"))
}

final class LayoutFixPlanTests: XCTestCase {
    func testLatinSourceChangedToKorean() {
    check("안녕", chunk: "dkssud", .en, to: .hangul2, text: "안녕", wantBackspaces: 6, wantField: "안녕 ")
    check("after other text", before: "hello ", chunk: "dkssud", .en, to: .hangul2, text: "안녕", wantBackspaces: 6, wantField: "hello 안녕 ")
    check("punctuation behind is typed again", chunk: "dkssud!", .en, to: .hangul2, text: "안녕", wantBackspaces: 7, wantField: "안녕! ")
    check("punctuation in front stays", chunk: "\"dkssud\"", .en, to: .hangul2, text: "안녕", wantBackspaces: 7, wantField: "\"안녕\" ")
    check("double consonant with Shift", chunk: "Qkffl", .en, to: .hangul2, text: "빨리", wantBackspaces: 5, wantField: "빨리 ")
    }

    func testKoreanSourceChangedToEnglish() {
    check("the (솓, one open syllable)", chunk: "the", .ko, to: .latin, text: "the", wantBackspaces: 3, wantField: "the ")
    check("hello (ㅗ디ㅣㅐ)", chunk: "hello", .ko, to: .latin, text: "hello", wantBackspaces: 4, wantField: "hello ")
    check("please (ㅔㅣㄷㅁㄴㄷ)", chunk: "please", .ko, to: .latin, text: "please", wantBackspaces: 6, wantField: "please ")
    check("work (재가: a vowel takes the consonant)", chunk: "work", .ko, to: .latin, text: "work", wantBackspaces: 3, wantField: "work ")
    check("after a Korean word and a space", before: "dkssud ", chunk: "hello", .ko, to: .latin, text: "hello", wantBackspaces: 4, wantField: "안녕 hello ")
    check("punctuation behind", chunk: "hello,", .ko, to: .latin, text: "hello", wantBackspaces: 5, wantField: "hello, ")
    check("punctuation in front and behind", chunk: "(hello)", .ko, to: .latin, text: "hello", wantBackspaces: 5, wantField: "(hello) ")
    check("capital kept", chunk: "Hello", .ko, to: .latin, text: "Hello", wantBackspaces: 4, wantField: "Hello ")
    check("The (쏟: the Shift ㅆ starting the open syllable takes two)", chunk: "The", .ko, to: .latin, text: "The", wantBackspaces: 4, wantField: "The ")
    check("Wow (죎: the same with ㅉ)", chunk: "Wow", .ko, to: .latin, text: "Wow", wantBackspaces: 4, wantField: "Wow ")
    check("Tom (쌔ㅡ: the ㅆ is committed, one)", chunk: "Tom", .ko, to: .latin, text: "Tom", wantBackspaces: 2, wantField: "Tom ")
    check("compound vowel and final (ghkrdls 확인 keys as English 'ghkrdls')", chunk: "ghkrdls", .ko, to: .latin, text: "ghkrdls", wantBackspaces: 4, wantField: "ghkrdls ")
    }

    func testEnglishWordsClearExactly() {
        var checked = 0, wrong = 0
        var misses: [String] = []
        for word in ["the", "and", "you", "that", "have", "with", "this", "from", "they", "would", "there", "their", "what", "about",
                     "which", "when", "make", "like", "time", "just", "know", "take", "people", "into", "year", "your", "good", "some",
                     "could", "them", "see", "other", "than", "then", "now", "look", "only", "come", "its", "over", "think", "also",
                     "back", "after", "use", "two", "how", "our", "work", "first", "well", "way", "even", "new", "want", "because",
                     "any", "these", "give", "day", "most", "us", "github", "keyboard", "password", "restart", "update", "screen"] {
            var field = Field()
            field.inject("x ")
            let chunk = keys(word, .ko)
            for key in chunk { field.type(key) }
            guard case .backspaces(let count, _) = LayoutFixPlanner.wordEnd(LayoutToken(chunk), to: .latin, text: word, delimiter: space).steps[1] else { continue }
            for _ in 0..<count { field.backspace() }
            checked += 1
            if field.shown != "x " {
                wrong += 1
                misses.append("\(word): \(count) backspaces leave \"\(field.shown)\"")
            }
        }
        expect(wrong == 0, "\(checked) English words typed in the Korean source: the count clears exactly the word")
        if !misses.isEmpty { XCTFail(misses.joined(separator: "; ")) }
        XCTAssertEqual(checked, 68, "English words checked (update this pin only with a measured reason)")
        XCTAssertEqual(wrong, 0, "wrong changes (update this pin only with a measured reason)")
    }

    func testTallyCountsChangesNotUndos() {
        var session = Session()
        session.type("dkssud", .en); session.space()
        expect(session.gate.takeChanges() == 1 && session.gate.takeChanges() == 0, "D5: a word-end change whose output went out counts once")
        session.commandZ()
        expect(session.gate.takeChanges() == 0 && session.notices == [.reverted(dkssudKey)], "D5: Command-Z is a revert, not a change")
        session.type("keyboard", .en); session.space()
        expect(session.gate.takeChanges() == 0, "D5: a word left as typed is not counted")
    }

    func testUndoWithCommandZ() {
    undoCase("Command-Z right after: the word as typed", want: "dkssud ", wantPlans: 2, wantNotices: [.reverted(dkssudKey)]) {
        $0.type("dkssud", .en); $0.space(); $0.commandZ()
    }
    undoCase("Korean source: the composed word comes back", want: "솓 ", wantPlans: 2,
             wantNotices: [.reverted(LearnedKey(keys: "the", source: .hangul2))]) {
        $0.type("the", .ko); $0.space(); $0.commandZ()
    }
    undoCase("punctuation behind comes back too", want: "dkssud! ", wantPlans: 2, wantNotices: [.reverted(dkssudKey)]) {
        $0.type("dkssud!", .en); $0.space(); $0.commandZ()
    }
    undoCase("after other text, only the word", want: "x dkssud ", wantPlans: 2, wantNotices: [.reverted(dkssudKey)]) {
        $0.type("x", .en); $0.space(); $0.type("dkssud", .en); $0.space(); $0.commandZ()
    }
    undoCase("Command-Z after another key is the app's own", want: "\u{c548}\u{b155} a", wantPlans: 1) {
        $0.type("dkssud", .en); $0.space(); $0.type("a", .en); $0.commandZ()
    }
    undoCase("a second Command-Z is the app's own", want: "dkssud ", wantPlans: 2, wantNotices: [.reverted(dkssudKey)]) {
        $0.type("dkssud", .en); $0.space(); $0.commandZ(); $0.commandZ()
    }
    undoCase("keys the tap did not see changed the field: nothing erased, Command-Z goes on", want: "\u{c548}\u{b155} pw", wantPlans: 2) {
        $0.type("dkssud", .en); $0.space(); $0.field.inject("pw"); $0.commandZ()
    }
    undoCase("after the time limit: no undo", want: "\u{c548}\u{b155} ", wantPlans: 1) {
        $0.type("dkssud", .en); $0.space(); $0.now += LayoutFixThresholds().undoWindowSeconds + 0.1; $0.commandZ()
    }
    undoCase("a click in between: no undo", want: "\u{c548}\u{b155} ", wantPlans: 1) {
        $0.type("dkssud", .en); $0.space()
        $0.press(RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false, characters: ""))
        $0.commandZ()
    }
    undoCase("another app in front: no undo", want: "\u{c548}\u{b155} ", wantPlans: 1) {
        $0.type("dkssud", .en); $0.space(); $0.gate.frontApp = "com.example.other"; $0.commandZ()
    }
    undoCase("in Spotlight's panel over the app in front: Command-Z takes it back (P01)", want: "dkssud ", wantPlans: 2,
             wantNotices: [.reverted(dkssudKey)]) {
        $0.gate.launcher = "com.apple.Spotlight"; $0.type("dkssud", .en); $0.space(); $0.commandZ()
    }
    undoCase("Shift-Command-Z is not taken", want: "\u{c548}\u{b155} ", wantPlans: 1) {
        $0.type("dkssud", .en); $0.space(); $0.commandZ(flags: commandFlag | shiftFlag)
    }
    undoCase("the tool turned off in between: no undo", want: "\u{c548}\u{b155} ", wantPlans: 1) {
        $0.type("dkssud", .en); $0.space(); $0.gate.layoutFix = nil; $0.commandZ()
    }
    undoCase("the next word after an undo is judged again", want: "dkssud \u{d55c}\u{ae00} ", wantPlans: 3, wantNotices: [.reverted(dkssudKey)]) {
        $0.type("dkssud", .en); $0.space(); $0.commandZ(); $0.type("gksrmf", .en); $0.space()
    }
    }

    func testShiftedOwnWordOn2Set() {
    var rules = undoRules
    rules.use([LayoutFixWord(text: "wur", kind: .alwaysFix)])
    let listed = LayoutFixConsumer(config: .init(rules: rules, ignoredApps: []))
    undoCase("2-Set, Shift held on every key, always fix wur: 쪆 becomes WUR", want: "WUR ", wantPlans: 1) {
        $0.gate.layoutFix = listed; $0.type("WUR", .ko); $0.space()
    }
    undoCase("2-Set, Shift on the first key: Wur", want: "Wur ", wantPlans: 1) {
        $0.gate.layoutFix = listed; $0.type("Wur", .ko); $0.space()
    }
    undoCase("Command-Z brings 쪆 back", want: "쪆 ", wantPlans: 2,
             wantNotices: [.reverted(LearnedKey(keys: "WuR", source: .hangul2))]) {
        $0.gate.layoutFix = listed; $0.type("WUR", .ko); $0.space(); $0.commandZ()
    }
    undoCase("no list: 쪆 stays", want: "쪆 ", wantPlans: 0) { $0.type("WUR", .ko); $0.space() }
    }

    func testFieldShowsWordBeforeErase() {
    undoCase("keys read as Latin, field composed Hangul: nothing erased", want: "\u{b3c4}\u{b9ac} \u{b108}\u{b3c4} \u{c791}\u{c5c5}\u{d560}\u{b54c} ", wantPlans: 1) {
        $0.type("ehfl sjeh ", .ko)
        $0.typeDiverged("wkrdjqgkfEo")
        $0.space()
    }
    undoCase("the same in the middle of a sentence: nothing erased", want: "\u{ce74}\u{d14c}\u{ace0}\u{b9ac}\u{b9c8}\u{b2e4} \u{b2e4}\u{b978} \u{c5d0}\u{c774}\u{c804}\u{d2b8}\u{ac00} \u{c791}\u{c5c5}\u{d558}\u{b294}\u{ac70} ", wantPlans: 2) {
        $0.type("zkxprhflakek ekfms ", .ko)
        $0.typeDiverged("dpdlwjsxmrk"); $0.space()
        $0.typeDiverged("wkrdjqgksmsrj"); $0.space()
    }
    }

    func testWordStartAfterAnEdit() {
    undoCase("Command-A, then the word", want: "\u{c548}\u{b155} ", wantPlans: 1) {
        $0.type("x", .en); $0.space(); $0.commandA(); $0.type("dkssud", .en); $0.space()
    }
    undoCase("a reported retry: backspace through the space, the word again", want: "\u{c548}\u{b155} ", wantPlans: 2) {
        $0.type("dkssud", .en); $0.space(); for _ in 0..<3 { $0.backspace() }; $0.type("dkssud", .en); $0.space()
    }
    undoCase("backspace across the start into the word before: nothing erased", want: "abdkssud ", wantPlans: 1) {
        $0.type("ab", .en); $0.space(); $0.type("dkss", .en); for _ in 0..<5 { $0.backspace() }; $0.type("dkssud", .en); $0.space()
    }
    undoCase("Option-Backspace, then the word", want: "hello \u{c548}\u{b155} ", wantPlans: 1) {
        $0.type("hello", .en); $0.space(); $0.type("dkss", .en); $0.optionBackspace(); $0.type("dkssud", .en); $0.space()
    }
    undoCase("Latin source: a backspace inside the word keeps its start (D17)", want: "\u{c548}\u{b155} ", wantPlans: 1) {
        $0.type("dkssx", .en); $0.backspace(); $0.type("ud", .en); $0.space()
    }
    undoCase("Korean source: a backspace that empties the syllable, then the word", want: "hello ", wantPlans: 1) {
        $0.type("x", .ko); $0.backspace(); $0.type("hello", .ko); $0.space()
    }
    undoCase("Korean source: the next keys join the syllable left open: nothing erased", want: "\u{d1a0}\u{b514}\u{3163}\u{3150} ", wantPlans: 1) {
        $0.type("xk", .ko); $0.backspace(); $0.type("hello", .ko); $0.space()
    }
    undoCase("Command-A, keys read as Latin, field composed Hangul: nothing erased", want: "\u{c548}\u{b155} ", wantPlans: 1) {
        $0.commandA(); $0.typeDiverged("dkssud"); $0.space()
    }
    undoCase("an arrow key moves away: the word after it is not judged", want: "abdkssud ", wantPlans: 0) {
        $0.type("ab", .en); $0.arrowLeft(); $0.type("dkssud", .en); $0.space()
    }
    undoCase("Command-Z after a fix of an edited word", want: "dkssud ", wantPlans: 2, wantNotices: [.reverted(dkssudKey)]) {
        $0.commandA(); $0.type("dkssud", .en); $0.space(); $0.commandZ()
    }
    undoCase("Command-A, punctuation in front: checked with it", want: "\"\u{c548}\u{b155}\" ", wantPlans: 1) {
        $0.commandA(); $0.type("\"dkssud\"", .en); $0.space()
    }
    undoCase("Command-A, a digit after the word: nothing changed (N2)", want: "dkssud1 ", wantPlans: 0) {
        $0.commandA(); $0.type("dkssud1", .en); $0.space()
    }
    for (name, code, typed) in [("Tab", UInt16(48), "\t"), ("Return", UInt16(36), "\r")] {
        undoCase("no undo after a fix ended by \(name) (it may have moved on or sent)", want: "\u{c548}\u{b155}\(typed)", wantPlans: 1) {
            $0.type("dkssud", .en)
            $0.press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: code, rawFlags: 0), isRepeat: false, characters: typed))
            $0.commandZ()
        }
    }
    do {
        // The fix in two batches, as the executor sends it, with a click between them.
        var session = Session()
        for key in keys("dkssud", .en) {
            _ = session.gate.receive(RawKey(kind: .keyDown, origin: .physical, stroke: key.stroke, isRepeat: false, characters: key.typed),
                                     secureInput: false, now: 100)
        }
        let claim = session.gate.receive(RawKey(kind: .keyDown, origin: .physical, stroke: space.stroke, isRepeat: false, characters: " "),
                                         secureInput: false, now: 100).start!
        _ = session.gate.begin(claim.id)
        _ = session.gate.submit(claim.id, Array(repeating: .key(deleteStroke), count: 6), last: false)
        _ = session.gate.kick(secureInput: false, now: 100)
        _ = session.gate.receive(RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false, characters: ""),
                                 secureInput: false, now: 100)
        _ = session.gate.submit(claim.id, [.text("\u{c548}\u{b155}"), .key(space.stroke)], last: true)
        _ = session.gate.kick(secureInput: false, now: 100)
        let z = session.gate.receive(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 6, rawFlags: commandFlag), isRepeat: false, characters: "z"),
                                     secureInput: false, now: 100)
        expect(z.start == nil && z.pass, "a click between the fix's two batches: Command-Z is the app's own")
    }
    do {
        // Turning an off tool off again (the service does it on every sync) keeps what snippets are reading.
        var state = TypingState()
        state.reset()
        for key in keys(";ad", .en) { _ = state.receive(RawKey(kind: .keyDown, origin: .physical, stroke: key.stroke, isRepeat: false, characters: key.typed), secureInput: false) }
        state.layoutFix = nil
        expect(state.chunk.keyedText == ";ad", "setting the layout fix to nil again leaves the snippet buffer alone")
    }
    expect(LayoutFixPlanner.undo(LayoutFixUndo(app: nil, shown: "\u{c548}\u{b155} ", original: "dkssud", delimiter: space.stroke,
                                               learned: dkssudKey)).steps.first == .waitForCommandUp,
           "an undo plan waits for Command to come up before anything")
    var learnedRules = undoRules
    learnedRules.learned = [dkssudKey]
    expect(learnedRules.decideAtWordEnd(LayoutToken(keys("dkssud", .en)), anchored: true, earlier: .none) == .keep(.n9),
           "a learned word is left as typed (N9)")
    }

    func testChangedWhileTyped() {
    liveCase("ABC dkssud: changed at dkss, the rest typed in 2-Set", want: "\u{c548}\u{b155} ", wantPlans: 1, wantSource: .hangul2) {
        $0.type("dkssud ")
    }
    liveCase("2-Set hello: changed at hell, the rest typed in ABC", want: "hello ", wantPlans: 1, wantSource: .latin, start: .hangul2) {
        $0.type("hello ")
    }
    liveCase("O1 rkatkgkqslek (ABC)", want: "\u{ac10}\u{c0ac}\u{d569}\u{b2c8}\u{b2e4} ", wantPlans: 1, wantSource: .hangul2) { $0.type("rkatkgkqslek ") }
    liveCase("O1 dkssudgktpdy (ABC)", want: "\u{c548}\u{b155}\u{d558}\u{c138}\u{c694} ", wantPlans: 1, wantSource: .hangul2) { $0.type("dkssudgktpdy ") }
    liveCase("O1 ghldml (ABC): the open syllable takes the next vowel's consonant", want: "\u{d68c}\u{c758} ", wantPlans: 1, wantSource: .hangul2) {
        $0.type("ghldml ")
    }
    liveCase("O2 please (2-Set)", want: "please ", wantPlans: 1, wantSource: .latin, start: .hangul2) { $0.type("please ") }
    liveCase("O2 the (2-Set): three keys, fixed at its end", want: "the ", wantPlans: 1, start: .hangul2) { $0.type("the ") }
    liveCase("2-Set Thanks: the Shift ㅆ of the open syllable is erased whole", want: "Thanks ", wantPlans: 1, wantSource: .latin, start: .hangul2) {
        $0.type("Thanks ")
    }
    liveCase("a capital stays a capital (Hello, 2-Set)", want: "Hello ", wantPlans: 1, wantSource: .latin, start: .hangul2) { $0.type("Hello ") }
    liveCase("punctuation in front: checked with it, left in place", want: "\"\u{c548}\u{b155}\" ", wantPlans: 1) { $0.type("\"dkssud\" ") }
    liveCase("Command-A, then the word: changed while typed", want: "\u{c548}\u{b155} ", wantPlans: 1) {
        $0.type("x "); $0.commandA(); $0.type("dkssud ")
    }
    }

    func testFastTypingDuringHandOff() {
    liveCase("the rest of the word typed during the wait lands in the new source", want: "\u{c548}\u{b155} ", wantPlans: 1, wantSource: .hangul2) {
        $0.waits = true; $0.type("dkss"); $0.type("ud "); $0.land()
    }
    liveCase("a whole next word typed during the wait is read in the new source, not fixed again", want: "\u{c548}\u{b155} \u{d55c}\u{ae00} ", wantPlans: 1, wantSource: .hangul2) {
        $0.waits = true; $0.type("dkss"); $0.type("ud gksrmf "); $0.land()
    }
    liveCase("after the change, the next word is judged in the new source", want: "\u{c548}\u{b155} hello ", wantPlans: 2, wantSource: .latin) {
        $0.type("dkssud "); $0.type("hello ")
    }
    }

    func testHandOffFailures() {
    liveCase("the time limit: the keys go out again in the old source, the word as typed", want: "dkssud ", wantPlans: 1, wantSource: .latin) {
        $0.landing = .staysPut; $0.type("dkssud ")
    }
    liveCase("the time limit in 2-Set: the open syllable is open again", want: "소둉 ", wantPlans: 1, wantSource: .hangul2, start: .hangul2) {
        // they: 소됴 with 됴 open; d (ㅇ) joins it, as if nothing had happened.
        $0.landing = .staysPut; $0.type("theyd ")
    }
    liveCase("a third source: the word as typed goes back as text", want: "dkssud ", wantPlans: 1, wantSource: .some(nil)) {
        $0.landing = .thirdSource; $0.type("dkssud ")
    }
    liveCase("no hand-off at the moment of the change: nothing erased, the word end fixes it", want: "\u{c548}\u{b155} ", wantPlans: 2, wantSource: .latin) {
        $0.handOffAvailable = false; $0.type("dkssud ")
    }
    liveCase("keys read as Latin, field composed Hangul (a reported case): nothing erased", want: "\u{c548}\u{b155} ", wantPlans: 2) {
        $0.fieldSource = .hangul2; $0.type("dkssud ")
    }
    liveCase("the same after Command-A: nothing erased", want: "\u{c548}\u{b155} ", wantPlans: 2) {
        $0.commandA(); $0.fieldSource = .hangul2; $0.type("dkssud ")
    }
    liveCase("a click inside other text: the word so far is no word start, nothing erased", want: "abdkss", wantPlans: 1) {
        $0.type("ab"); $0.click(); $0.type("dkss")
    }
    }

    func testCommandZMidWord() {
    let dkssKey = LearnedKey(keys: "dkss", source: .latin)
    liveCase("Command-Z right after the change: the keys as typed, in ABC, and typing goes on", want: "dkssud ", wantPlans: 2,
             wantSource: .latin, wantNotices: [.reverted(dkssKey)]) {
        $0.type("dkss"); $0.commandZ(); $0.type("ud ")
    }
    liveCase("Command-Z in 2-Set: the open syllable is open again (they, then d joins it)", want: "소둉 ", wantPlans: 2,
             wantSource: .hangul2, wantNotices: [.reverted(LearnedKey(keys: "they", source: .hangul2))], start: .hangul2) {
        $0.type("they"); $0.commandZ(); $0.type("d ")
    }
    liveCase("Command-Z after typing on: every key of the word comes back", want: "dkssud ", wantPlans: 2, wantSource: .latin,
             wantNotices: [.reverted(LearnedKey(keys: "dkssu", source: .latin))]) {
        $0.type("dkssu"); $0.commandZ(); $0.type("d ")
    }
    liveCase("Command-Z after the Space", want: "dkssud ", wantPlans: 2, wantSource: .latin, wantNotices: [.reverted(dkssudKey)]) {
        $0.type("dkssud "); $0.commandZ()
    }
    liveCase("Command-Z after another key is the app's own", want: "\u{c548}\u{b155} \u{314c}", wantPlans: 1) {
        $0.type("dkssud x"); $0.commandZ()
    }
    liveCase("Command-Z after a backspace in the word is the app's own", want: "\u{c548}\u{b140}", wantPlans: 1) {
        $0.type("dkssud"); $0.press(RawKey(kind: .keyDown, origin: .physical, stroke: deleteStroke, isRepeat: false, characters: "\u{7F}")); $0.commandZ()
    }
    liveCase("F13 (it carries U+0010) after the change ends the undo: Command-Z is the app's own, no F-key sent again",
             want: "\u{c548}\u{3134}\u{10}", wantPlans: 1) {
        $0.type("dkss")
        $0.press(RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 105, rawFlags: 0x800000), isRepeat: false, characters: "\u{10}"))
        $0.commandZ()
    }
    liveCase("keys typed where the tap could not see them: the undo erases nothing", want: "\u{c548}\u{3134}pw", wantPlans: 2) {
        $0.type("dkss"); $0.field.inject("pw"); $0.commandZ()
    }
    }

    func testAppChangeOrClickDuringHandOff() {
    // dks is changed at its 3rd key (7.13, M8) to 안.
    liveCase("the app changes after the erase: nothing more is posted, held keys go on in order", want: "", wantOther: "sud",
             wantPlans: 1, wantRefused: 1) {
        $0.waits = true; $0.landing = .appChanges; $0.type("dks"); $0.type("sud"); $0.land()
    }
    liveCase("the app changes before the erase: nothing erased, the key goes on", want: "dk", wantOther: "s", wantPlans: 1,
             wantRefused: 1) {
        $0.landing = .appChangesBeforeErase; $0.type("dks")
    }
    liveCase("a click after the erase: the word goes in as meant, in place, then the held keys", want: "\u{c548}su ", wantPlans: 1,
             wantRefused: 1) {
        $0.waits = true; $0.type("dks"); $0.type("su"); $0.click(); $0.land(); $0.type(" ")
    }
    liveCase("the person's own source key after the erase: the same", want: "\u{c548}", wantPlans: 1, wantRefused: 1) {
        $0.waits = true; $0.type("dks"); $0.functionKey(); $0.land()
    }
    liveCase("the watchdog after the erase: the same", want: "\u{c548}", wantPlans: 1, wantRefused: 1) {
        $0.waits = true; $0.type("dks"); $0.watchdog(); $0.land()
    }
    }

    func testThreeKeyChanges() {
    liveCase("ABC qkqdmf: changed at qkq, 밥을", want: "\u{bc25}\u{c744} ", wantPlans: 1, wantSource: .hangul2) { $0.type("qkqdmf ") }
    liveCase("ABC rbfdl: changed at rbf (귤, 7.14), 귤이", want: "\u{ade4}\u{c774} ", wantPlans: 1, wantSource: .hangul2) { $0.type("rbfdl ") }
    liveCase("ABC rbf then a space: 귤", want: "\u{ade4} ", wantPlans: 1, wantSource: .hangul2) { $0.type("rbf ") }
    liveCase("2-Set you: three keys, fixed at its end (M8 is off on 2-Set)", want: "you ", wantPlans: 1, wantSource: .latin, start: .hangul2) { $0.type("you ") }
    liveCase("2-Set ㅎㄷㄷ is left as typed while typed", want: "ㅎㄷㄷ", wantPlans: 0, start: .hangul2) { $0.type("gee") }
    }

    func testKoreanTailBehindEnglish() {
    liveCase("ABC deploygkfrpdy: the tail goes to Korean at gk and composes on, deploy할게요", want: "deploy할게요",
             wantPlans: 1, wantSource: .hangul2) { $0.type("deploygkfrpdy") }
    liveCase("2-Set stagingdp: English at key 4, then 에 at dp", want: "staging에 ", wantPlans: 2, wantSource: .hangul2,
             start: .hangul2) { $0.type("stagingdp ") }
    liveCase("Command-Z after the tail started: deploygk back as typed", want: "deploygk", wantPlans: 2, wantSource: .latin,
             wantNotices: [.reverted(LearnedKey(keys: "deploygk", source: .latin))]) {
        $0.type("deploygk"); $0.commandZ()
    }
    liveCase("ABC stagingd: one tail key waits", want: "stagingd", wantPlans: 0) { $0.type("stagingd") }
    liveCase("2-Set stagingdp with macOS's late notice of the change: 에 still at dp", want: "staging에 ", wantPlans: 2,
             wantSource: .hangul2, start: .hangul2) { $0.lateNotice = true; $0.type("stagingdp ") }
    liveCase("2-Set deploygkfrpdy with the late notice: deploy할게요", want: "deploy할게요", wantPlans: 2,
             wantSource: .hangul2, start: .hangul2) { $0.lateNotice = true; $0.type("deploygkfrpdy") }
    }

    func testLateNoticesAndRefusedTail() {
    do {
        // Both notices handled after M9 ended: both read 2-Set. The word is the plans' own: still anchored.
        var live = Live(.hangul2)
        live.lateNotice = true; live.deferNotices = true
        live.type("stagingdp"); live.deliverNotices()
        expect(live.field.shown == "staging에" && live.plans == 2 && live.gate.state.chunk.anchored && !live.gate.state.chunk.keys.isEmpty,
               "F2a 2-Set stagingdp, both late notices after M9: field \"\(live.field.shown)\", \(live.plans) plans, anchored \(live.gate.state.chunk.anchored), keys \(live.gate.state.chunk.keys.count)")
    }
    do {
        // M9, then Command-Z hands back to ABC; both notices handled after it: both read ABC.
        var live = Live(.latin)
        live.lateNotice = true; live.deferNotices = true
        live.type("deploygk"); live.commandZ(); live.deliverNotices()
        let anchored = live.gate.state.chunk.anchored && !live.gate.state.chunk.keys.isEmpty
        live.type(" dkssud ")
        expect(anchored && live.field.shown == "deploygk 안녕 ",
               "F2b ABC deploygk, Command-Z, both late notices: anchored \(anchored), field \"\(live.field.shown)\"")
    }
    do {
        // The fast switch's pulse for M9 passes during its hand-off, then both notices.
        var live = Live(.hangul2)
        live.waits = true; live.lateNotice = true; live.deferNotices = true
        live.type("stagingdp"); live.land(); live.pulse(); live.land(); live.deliverNotices()
        expect(live.field.shown == "staging에" && live.plans == 2 && live.gate.state.chunk.anchored && !live.gate.state.chunk.keys.isEmpty,
               "F2c 2-Set stagingdp, M9's pulse during its hand-off, then both late notices: field \"\(live.field.shown)\", \(live.plans) plans, anchored \(live.gate.state.chunk.anchored)")
    }
    liveCase("F6 M9 refused after the change at key 4: Command-Z still takes the change back", want: "ㄴㅅㅁ햐ㅜㅎ에", wantPlans: 3,
             wantSource: .hangul2, wantNotices: [.reverted(LearnedKey(keys: "stagingdp", source: .hangul2))], start: .hangul2) {
        $0.handOffRefusedFromPlan = 2; $0.type("stagingdp"); $0.commandZ()
    }
    liveCase("F6 a refused M9 is asked once a word: no new hold at every key after it", want: "stagingdptj", wantPlans: 2,
             wantSource: .latin, start: .hangul2) {
        $0.handOffRefusedFromPlan = 2; $0.type("stagingdptj")
    }
    }

    func testWordBeforeForC9() {
    liveCase("C9 control: 안녕 on 2-Set, then dl on ABC: 이", want: "안녕 이 ", wantPlans: 1, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("dl ")
    }
    liveCase("C9: a word the tap lost track of comes between: dl stays", want: "안녕 abc dl ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("ab"); $0.gate.sourceDidChange(to: .latin); $0.type("c dl ")
    }
    liveCase("C9 pin (3.3): single Backspaces keep the word before, dl after 안녕 erased is 이", want: "이 ", wantPlans: 1, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin
        for _ in 0..<3 { $0.press(RawKey(kind: .keyDown, origin: .physical, stroke: deleteStroke, isRepeat: false, characters: "\u{7F}")) }
        $0.type("dl ")
    }
    }

    func testShortStemInsideKoreanSentence() {
    liveCase("2-Set 안녕 then pushrk: English at key 4, push가 at k", want: "안녕 push가", wantPlans: 2, wantSource: .hangul2,
             start: .hangul2) { $0.type("dkssud pushrk") }
    liveCase("안녕, then ABC testsk: test나 at k", want: "안녕 test나", wantPlans: 1, wantSource: .hangul2, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("testsk")
    }
    liveCase("안녕, then ABC codedy: code요 at y", want: "안녕 code요", wantPlans: 1, wantSource: .hangul2, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("codedy")
    }
    liveCase("안녕, then ABC bugdi: 야 waits for the word end", want: "안녕 bugdi", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("bugdi")
    }
    liveCase("안녕, then ABC bugdi and Space: bug야", want: "안녕 bug야 ", wantPlans: 1, wantSource: .hangul2, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("bugdi ")
    }
    liveCase("C8a keep: 안녕, then work typed right on ABC", want: "안녕 work ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("work ")
    }
    liveCase("C8a keep: 안녕, then dark typed right on ABC", want: "안녕 dark ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("dark ")
    }
    liveCase("C8a keep: 안녕, then push typed right on ABC", want: "안녕 push ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("push ")
    }
    liveCase("C8a keep: 안녕, then test typed right on ABC", want: "안녕 test ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("test ")
    }
    liveCase("C8a keep: 안녕, then task typed right on ABC", want: "안녕 task ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("task ")
    }
    liveCase("C8a keep: 안녕, then desk typed right on ABC", want: "안녕 desk ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("desk ")
    }
    liveCase("C8a keep: 안녕, then ready typed right on ABC", want: "안녕 ready ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("ready ")
    }
    liveCase("C8a keep: 안녕, then study typed right on ABC", want: "안녕 study ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("study ")
    }
    liveCase("2-Set 안녕 then codedy: code at key 4, code요 at y", want: "안녕 code요 ", wantPlans: 2, wantSource: .hangul2,
             start: .hangul2) { $0.type("dkssud codedy ") }
    liveCase("2-Set 안녕 then codedi and Space: code at key 4, 야 at i (M6 would keep it at the Space)", want: "안녕 code야 ", wantPlans: 2, wantSource: .hangul2,
             start: .hangul2) { $0.type("dkssud codedi ") }
    liveCase("live 2026-11-21: deploygk, Command-Z, Space, dkssud, then hello on 2-Set keeps its Space", want: "hello deploygk 안녕 hello ",
             wantPlans: 4, wantSource: .latin, wantNotices: [.reverted(LearnedKey(keys: "deploygk", source: .latin))]) {
        $0.type("hello deploygk"); $0.commandZ(); $0.type(" dkssud hello ")
    }
    liveCase("안녕, then ABC apprk: app가 at k (technicalWords, 2026-11-21)", want: "안녕 app가", wantPlans: 1, wantSource: .hangul2,
             start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("apprk")
    }
    liveCase("C8a keep: 안녕, then app typed right on ABC", want: "안녕 app ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("app ")
    }
    liveCase("안녕, then ABC userrk: user가 at k (technicalWords, 2026-11-21)", want: "안녕 user가", wantPlans: 1, wantSource: .hangul2,
             start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("userrk")
    }
    liveCase("C8a keep: 안녕, then user typed right on ABC", want: "안녕 user ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("user ")
    }
    liveCase("안녕, then ABC noderk: node가 at k (technicalWords, 2026-11-21)", want: "안녕 node가", wantPlans: 1, wantSource: .hangul2,
             start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("noderk")
    }
    liveCase("C8a keep: 안녕, then node typed right on ABC", want: "안녕 node ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("node ")
    }
    liveCase("안녕, then ABC diffrk: diff가 at k (technicalWords, 2026-11-21)", want: "안녕 diff가", wantPlans: 1, wantSource: .hangul2,
             start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("diffrk")
    }
    liveCase("C8a keep: 안녕, then diff typed right on ABC", want: "안녕 diff ", wantPlans: 0, start: .hangul2) {
        $0.type("dkssud "); $0.source = .latin; $0.type("diff ")
    }
    }

    func testShortStemsWhileTyping() {
    for (keys, want) in [("pushdp", "push에"), ("testdp", "test에"), ("codedp", "code에"), ("npmdp", "npm에"), ("pngdp", "png에")] {
        liveCase("P2 2-Set \(keys) while typing: \(want) before the Space", want: want, wantPlans: 2, wantSource: .hangul2,
                 start: .hangul2) { $0.type(keys) }
    }
    liveCase("P2 2-Set appdp: 메ㅔ is one slip from 메..., kept while typing, app에 at the Space", want: "app에 ", wantPlans: 1,
             wantSource: .hangul2, start: .hangul2) { $0.type("appdp ") }
    liveCase("P2 2-Set appdp before the Space: still as typed", want: "메ㅔ에", wantPlans: 0, start: .hangul2) { $0.type("appdp") }
    liveCase("P2 2-Set bugdp: bug waits for its fourth key (a reported case, 2026-11-15), bug에 at the Space", want: "bug에 ", wantPlans: 1,
             wantSource: .hangul2, start: .hangul2) { $0.type("bugdp ") }
    liveCase("P2 2-Set gitdp stays 햣에 (whole syllables)", want: "햣에 ", wantPlans: 0, start: .hangul2) { $0.type("gitdp ") }
    liveCase("P2 2-Set 힘을 with ㅇ twice stays", want: "힘ㅇ을 ", wantPlans: 0, start: .hangul2) { $0.type("gladdmf ") }
    liveCase("P2 2-Set 새애 (생애 with ㅇ dropped, todo on ABC keys) stays while typing", want: "새애", wantPlans: 0, start: .hangul2) {
        $0.type("todo")
    }
    liveCase("P2 2-Set 안녕 then noderk while typing: node가", want: "안녕 node가", wantPlans: 2, wantSource: .hangul2, start: .hangul2) {
        $0.type("dkssud noderk")
    }
    }

    func testWordBeforeJudgedAgain() {
    liveCase("C10 ABC dl Space dkssud Space, no word before: 이 안녕", want: "이 안녕 ", wantPlans: 2, wantSource: .hangul2) {
        $0.type("dl dkssud ")
    }
    liveCase("C10 lowercase dl is the only case: rj Space rmrj Space, 거 그거", want: "거 그거 ", wantPlans: 2, wantSource: .hangul2) {
        $0.type("rj rmrj ")
    }
    liveCase("C10 the next word typed on 2-Set: 이 안녕", want: "이 안녕 ", wantPlans: 1, wantSource: .hangul2) {
        $0.type("dl "); $0.source = .hangul2; $0.type("dkssud ")
    }
    liveCase("C10 the next word changed at its Space (3.4 off): 이 안녕", want: "이 안녕 ", wantPlans: 1, wantSource: .hangul2) {
        $0.gate.layoutFix = LayoutFixConsumer(config: .init(rules: undoRules, ignoredApps: [], whileTyping: false))
        $0.type("dl dkssud ")
    }
    liveCase("C10 punctuation behind the next word stays behind it: 이 안녕.", want: "이 안녕. ", wantPlans: 2, wantSource: .hangul2) {
        $0.type("dl dkssud. ")
    }
    liveCase("C10 with macOS's late source notice: 이 안녕", want: "이 안녕 ", wantPlans: 2, wantSource: .hangul2) {
        $0.lateNotice = true; $0.type("dl dkssud ")
    }
    liveCase("C10 Command-Z takes both words back as typed", want: "dl dkssud ", wantPlans: 3, wantSource: .latin,
             wantNotices: [.reverted(LearnedKey(keys: "dl", source: .latin))]) {
        $0.type("dl dkssud "); $0.commandZ()
    }
    liveCase("C10 only the word right before: dl dl dkssud is dl 이 안녕", want: "dl 이 안녕 ", wantPlans: 2, wantSource: .hangul2) {
        $0.type("dl dl dkssud ")
    }
    liveCase("C10 after an English word too: hello dl dkssud is hello 이 안녕", want: "hello 이 안녕 ", wantPlans: 2, wantSource: .hangul2) {
        $0.type("hello dl dkssud ")
    }
    for command in ["rm", "ls", "cd", "db", "go", "ok"] {
        liveCase("C10 keep: \(command) before a Korean word stays", want: "\(command) 안녕 ", wantPlans: 1, wantSource: .hangul2) {
            $0.type("\(command) dkssud ")
        }
    }
    liveCase("C10 keep: git, an English word, before a Korean word", want: "git 안녕 ", wantPlans: 1, wantSource: .hangul2) {
        $0.type("git dkssud ")
    }
    liveCase("C10 keep: the next word English", want: "dl hello ", wantPlans: 0) { $0.type("dl hello ") }
    liveCase("C10 keep: a click between", want: "dl 안녕 ", wantPlans: 1, wantSource: .hangul2) {
        $0.type("dl "); $0.click(); $0.type("dkssud ")
    }
    liveCase("C10 keep: an arrow key between (the next word's start is unknown too)", want: "dl dkssud ", wantPlans: 0) {
        $0.type("dl "); $0.arrow(); $0.type("dkssud ")
    }
    liveCase("C10 keep: a Backspace between", want: "dl 안녕 ", wantPlans: 1, wantSource: .hangul2) {
        $0.type("dl  "); $0.backspace(); $0.type("dkssud ")
    }
    liveCase("C10 keep: a Backspace inside the next word", want: "dl 안녕 ", wantPlans: 1, wantSource: .hangul2) {
        $0.type("dl dkssudd"); $0.backspace(); $0.type(" ")
    }
    liveCase("C10 keep: a Backspace in the next word, typed in ABC and changed at its Space (3.4 off)", want: "dl 안녕 ", wantPlans: 1,
             wantSource: .hangul2) {
        $0.gate.layoutFix = LayoutFixConsumer(config: .init(rules: undoRules, ignoredApps: [], whileTyping: false))
        $0.type("dl dkssudd"); $0.backspace(); $0.type(" ")
    }
    liveCase("C10 keep: the word before typed after an edit, its start unknown (ㅁ in front)", want: "ㅁdl 안녕 ", wantPlans: 1,
             wantSource: .hangul2, start: .hangul2) {
        $0.type("ab"); $0.backspace(); $0.source = .latin; $0.type("dl dkssud ")
    }
    liveCase("C10 keep: two Spaces between", want: "dl  안녕 ", wantPlans: 1, wantSource: .hangul2) { $0.type("dl  dkssud ") }
    liveCase("C10 keep: a Tab between (maybe another field)", want: "dl\t안녕 ", wantPlans: 1, wantSource: .hangul2) {
        $0.type("dl\tdkssud ")
    }
    liveCase("C10 keep: punctuation behind the word before", want: "dl, 안녕 ", wantPlans: 1, wantSource: .hangul2) {
        $0.type("dl, dkssud ")
    }
    liveCase("C10 keep: another app in front for the next word", want: "dl 안녕 ", wantPlans: 1, wantSource: .hangul2) {
        $0.type("dl "); $0.gate.frontApp = "com.example.other"; $0.type("dkssud ")
    }
    liveCase("C10 keep: the next word ended by a Tab", want: "dl 안녕\t", wantPlans: 1, wantSource: .hangul2) {
        $0.type("dl dkssud\t")
    }
    liveCase("C10 keep: a quote in front of the word before", want: "\"dl 안녕 ", wantPlans: 1, wantSource: .hangul2) {
        $0.type("\"dl dkssud ")
    }
    liveCase("C10 keep: a word C8a would split from the other side (pushrk) is no N10 word", want: "pushrk 안녕 ", wantPlans: 1,
             wantSource: .hangul2) { $0.type("pushrk dkssud ") }
    liveCase("C10 keep: the next word in secure input", want: "dl dkssud ", wantPlans: 0) {
        $0.type("dl "); $0.secureInput = true; $0.type("dkssud ")
    }
    liveCase("C10 keep: the word before in secure input (nothing of it is kept)", want: "dl dkssud ", wantPlans: 0) {
        $0.secureInput = true; $0.type("dl "); $0.secureInput = false; $0.type("dkssud ")
    }
    liveCase("C8a keep: English before, pushrk stays", want: "hello pushrk ", wantPlans: 0) { $0.type("hello pushrk ") }
    liveCase("a notice of another source mid-word still stops the word: no M9", want: "stagingdp", wantPlans: 1,
             wantSource: .latin, start: .hangul2) { $0.type("stag"); $0.gate.sourceDidChange(to: .hangul2); $0.type("ingdp") }

    }

    func testStaleStampsWhileNoticeOwed() {
    liveCase("P5 2-Set stagingdp, the keys after the change stamped in 2-Set until the notice: staging에", want: "staging에 ", wantPlans: 2,
             wantSource: .hangul2, start: .hangul2) {
        $0.lateNotice = true; $0.deferNotices = true; $0.staleStamps = true; $0.type("stagingdp "); $0.deliverNotices()
    }
    liveCase("P5 the notice comes first and the keys are still stamped in 2-Set (live 2026-11-22): staging에", want: "staging에 ",
             wantPlans: 2, wantSource: .hangul2, start: .hangul2) {
        $0.lateNotice = true; $0.staleStamps = true; $0.type("stagingdp"); $0.stamp = nil; $0.type(" ")
    }
    liveCase("P5 the same, then Command-Z: stagingdp in English letters (a reported case)", want: "stagingdp", wantPlans: 3, wantSource: .latin,
             wantNotices: [.reverted(LearnedKey(keys: "stagingdp", source: .latin))], start: .hangul2) {
        $0.lateNotice = true; $0.deferNotices = true; $0.staleStamps = true; $0.type("stagingdp"); $0.commandZ(); $0.deliverNotices()
    }
    liveCase("P5 the person's own switch key while the notice is owed: keys are read as stamped again", want: "stag가나 안녕 ",
             wantPlans: 1, wantSource: .hangul2, start: .hangul2) {
        $0.lateNotice = true; $0.deferNotices = true; $0.staleStamps = true; $0.type("stag")
        $0.functionKey(); $0.source = .hangul2; $0.stamp = nil; $0.type("rksk dkssud ")
    }
    liveCase("P5 the fast switch's pulse (the person's switch) while the notice is owed: the same", want: "stag가나 안녕 ",
             wantPlans: 1, wantSource: .hangul2, start: .hangul2) {
        $0.lateNotice = true; $0.deferNotices = true; $0.staleStamps = true; $0.type("stag")
        $0.pulse(); $0.source = .hangul2; $0.stamp = nil; $0.type("rksk dkssud ")
    }
    liveCase("P5 after the notice arrived, keys are read as stamped", want: "staging에 hello ", wantPlans: 3, start: .hangul2) {
        $0.lateNotice = true; $0.deferNotices = true; $0.staleStamps = true; $0.type("stagingdp "); $0.deliverNotices()
        $0.type("hello ")
    }
    }

    func testEraseLandingWhenSuffixGone() {
        let expecting = LayoutFixPlanner.EraseExpect(shownBefore: "hi hello", removed: "hello", caretBefore: 8, selectBack: false)
        let read = LayoutFixPlanner.FieldReread(caret: 3, textBeforeCaret: "hi ", selectionLength: 0, selectedText: nil)
        expect(LayoutFixPlanner.afterErase(read, expecting: expecting) == .landed,
               "caret moved and the removed suffix is gone: landed")
    }

    /// P01-30: ⌘Z after "안녕 " was typed behind the same word.
    func testEraseLandingWhenTheTextBeforeRepeatsTheRemovedPart() {
        let expecting = LayoutFixPlanner.EraseExpect(shownBefore: "안녕 안녕 ", removed: "안녕 ", caretBefore: 6, selectBack: false)
        let read = LayoutFixPlanner.FieldReread(caret: 3, textBeforeCaret: "안녕 ", selectionLength: 0, selectedText: nil)
        expect(LayoutFixPlanner.afterErase(read, expecting: expecting) == .landed,
               "what is left matches, even though it ends like the removed part: landed")
        let partial = LayoutFixPlanner.FieldReread(caret: 4, textBeforeCaret: "안녕 안", selectionLength: 0, selectedText: nil)
        expect(LayoutFixPlanner.afterErase(partial, expecting: expecting) == .stopped,
               "an erase that took only part of it: stopped")
    }

    func testEraseLandingStopsWhenCaretUnmoved() {
        let expecting = LayoutFixPlanner.EraseExpect(shownBefore: "hello", removed: "hello", caretBefore: 5, selectBack: false)
        let read = LayoutFixPlanner.FieldReread(caret: 5, textBeforeCaret: "", selectionLength: 0, selectedText: nil)
        expect(LayoutFixPlanner.afterErase(read, expecting: expecting) == .stopped,
               "same caret and an empty selection: stopped")
    }

    func testEraseLandingStopsWhenSuffixRemains() {
        let expecting = LayoutFixPlanner.EraseExpect(shownBefore: "hello", removed: "hello", caretBefore: 5, selectBack: false)
        let read = LayoutFixPlanner.FieldReread(caret: 4, textBeforeCaret: "hello", selectionLength: 0, selectedText: nil)
        expect(LayoutFixPlanner.afterErase(read, expecting: expecting) == .stopped,
               "the removed suffix is still there: stopped")
    }

    func testEraseLandingUnreadable() {
        let expecting = LayoutFixPlanner.EraseExpect(shownBefore: "hello", removed: "hello", caretBefore: 5, selectBack: false)
        expect(LayoutFixPlanner.afterErase(nil, expecting: expecting) == .unreadable, "a nil read is unreadable")
        let moved = LayoutFixPlanner.FieldReread(caret: 2, textBeforeCaret: nil, selectionLength: 0, selectedText: nil)
        expect(LayoutFixPlanner.afterErase(moved, expecting: expecting) == .unreadable,
               "text missing after the caret moved is unreadable, not a refusal to insert")
    }

    func testSelectBackLanding() {
        let expecting = LayoutFixPlanner.EraseExpect(shownBefore: "안녕", removed: "안녕", caretBefore: 2, selectBack: true)
        let selected = LayoutFixPlanner.FieldReread(caret: 0, textBeforeCaret: nil, selectionLength: 2, selectedText: "안녕")
        expect(LayoutFixPlanner.afterErase(selected, expecting: expecting) == .landed,
               "the selection is the removed text: landed")
        let empty = LayoutFixPlanner.FieldReread(caret: 2, textBeforeCaret: "안녕", selectionLength: 0, selectedText: "")
        expect(LayoutFixPlanner.afterErase(empty, expecting: expecting) == .stopped,
               "a selection of length 0: stopped")
    }

    /// A Slate field read 40 ms after the erase still showed the word, and
    /// showed it gone later (2026-12-16): the check reads again before it stops.
    func testLandingCheckReadsALateFieldAgain() {
        let expecting = LayoutFixPlanner.EraseExpect(shownBefore: "ㅔ개", removed: "ㅔ개", caretBefore: 2, selectBack: false)
        let late = LayoutFixPlanner.FieldReread(caret: 2, textBeforeCaret: "ㅔ개", selectionLength: 0, selectedText: nil)
        let gone = LayoutFixPlanner.FieldReread(caret: 1, textBeforeCaret: "\u{FEFF}", selectionLength: 0, selectedText: nil)
        var check = LayoutFixPlanner.LandingCheck()
        expect(check.next(LayoutFixPlanner.afterErase(late, expecting: expecting))
               == .readAgain(after: LayoutFixPlanner.LandingCheck.rereadDelay), "a late field is read again")
        expect(check.next(LayoutFixPlanner.afterErase(gone, expecting: expecting)) == .proceed,
               "then the replacement follows")

        var never = LayoutFixPlanner.LandingCheck()
        for _ in 0..<LayoutFixPlanner.LandingCheck.rereads { _ = never.next(.stopped) }
        expect(never.next(.stopped) == .stop, "a field that never shows the erase stops the plan")
        var unreadable = LayoutFixPlanner.LandingCheck()
        expect(unreadable.next(.unreadable) == .proceed, "an unreadable field does not withhold the replacement")
    }

    func testEraseShape() {
        expect(LayoutFixPlanner.eraseShape(markedLength: 0, selectBackLength: 3) == .backspaces, "marked 0: backspaces")
        expect(LayoutFixPlanner.eraseShape(markedLength: 0, selectBackLength: nil) == .backspaces, "marked 0 and no length: backspaces")
        expect(LayoutFixPlanner.eraseShape(markedLength: 1, selectBackLength: 2) == .selectBack, "marked and a length: select back")
        expect(LayoutFixPlanner.eraseShape(markedLength: 1, selectBackLength: nil) == .abandon, "marked and no length: abandon")
    }

    func testWordEndDroppedBeforePost() {
        var started = unpostedWordEnd()
        expect(started.gate.reset(), "an unposted word end is dropped")
        let kick = started.gate.kick(secureInput: false, now: 101)
        expect(!postsOutput(kick), "the kick posts no output")
        expect(kick.commands.contains(.sendOn(started.swallowed)), "the swallowed key goes on")
        expect(started.gate.submit(started.id, [.text("안녕")], last: true) == false, "submit is refused after the drop")
        expect(started.gate.takeSkips() == [.stopped(.`switch`)], "one switch stop, and it names no word")
    }

    func testPostedWordEndSurvivesReset() {
        var started = unpostedWordEnd()
        expect(started.gate.submit(started.id, [.key(deleteStroke)], last: false), "the erase is pending")
        let kick = started.gate.kick(secureInput: false, now: 101)
        expect(kick.commands.contains(.output(.key(deleteStroke))), "the erase went out")
        expect(started.gate.reset() == false, "a posted word end is not dropped")
        expect(started.gate.isHolding(started.id), "the hold remains for the landing check")
    }

    func testKickDropsPendingWhenSecure() {
        var started = unpostedWordEnd()
        expect(started.gate.submit(started.id, [.text("안녕")], last: false), "output is pending")
        let kick = started.gate.kick(secureInput: true, now: 101)
        expect(!postsOutput(kick), "a secure kick posts no output")
        expect(!started.gate.isHolding, "the hold ends")
        let next = started.gate.kick(secureInput: true, now: 102)
        expect(next.commands.isEmpty && next.start == nil, "the next kick is empty")
        expect(started.gate.takeSkips() == [.stopped(.secure)], "the skip is secure, and it names no word")
    }

    func testKickStillPostsWhenNotSecure() {
        var started = unpostedWordEnd()
        expect(started.gate.submit(started.id, [.text("안녕")], last: false), "output is pending")
        let kick = started.gate.kick(secureInput: false, now: 101)
        expect(kick.commands.contains(.output(.text("안녕"))), "the same pending is posted when input is not secure")
    }

    func testSecureKickDoesNotStartPlan() {
        var started = unpostedWordEnd()
        let held = started.gate.receive(latinDown("x"), secureInput: false, now: 100)
        expect(held.pass == false && held.start == nil, "a key during the hold is swallowed")
        expect(started.gate.submit(started.id, [.text("x")], last: true), "output is pending")
        let kick = started.gate.kick(secureInput: true, now: 101)
        expect(kick.start == nil, "a secure kick does not start a plan")
    }

}

/// A word-end hold that has not posted: "dkssud " claimed and begun.
private func unpostedWordEnd() -> (gate: TypingGate, id: PlanID, swallowed: Int) {
    var gate = TypingGate()
    gate.layoutFix = LayoutFixConsumer(config: .init(rules: undoRules, ignoredApps: []))
    gate.frontApp = "com.example.editor"
    // An app change or a fresh field anchors the chunk. Unanchored, N1 keeps the word.
    gate.reset()
    for character in "dkssud" {
        let response = gate.receive(latinDown(character), secureInput: false, now: 100)
        expect(response.start == nil && response.pass, "\(character) is typed, not claimed")
    }
    let claim = gate.receive(spaceDown(), secureInput: false, now: 100)
    expect(claim.start != nil && claim.keep != nil, "the space claims a word-end plan")
    guard let start = claim.start, let swallowed = claim.keep else { return (gate, PlanID(raw: 0), 0) }
    expect(start.plan.midWord == nil, "word end is not a mid-word plan")
    expect(gate.begin(start.id), "the executor picks the plan up")
    return (gate, start.id, swallowed)
}

private func latinDown(_ character: Character) -> RawKey {
    let code = keyCodes[Character(character.lowercased())]!
    return RawKey(kind: .keyDown, origin: .physical,
                  stroke: KeyStroke(keyCode: code, rawFlags: character.isUppercase ? shiftFlag : 0),
                  isRepeat: false, characters: String(character))
}

private func spaceDown() -> RawKey {
    RawKey(kind: .keyDown, origin: .physical, stroke: space.stroke, isRepeat: false, characters: " ")
}

private func postsOutput(_ response: GateResponse) -> Bool {
    response.commands.contains { if case .output = $0 { return true } else { return false } }
}
