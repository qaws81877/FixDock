// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// typing-gate: phase 2 of docs/typo-switch.md (5.11, 5.12). A model of the
// event stream around TypingGate: keys wait upstream of the tap, the executor
// and the watchdog run on their own steps, posts through the tap's proxy land
// on screen at once and never come back, posts at the HID tap go to the back
// of the stream and come back through the tap. Seeded interleavings.
//
// Checked: no key lost or doubled; with no fallback release, the screen is in
// typing order with each plan's output where its key was; with no click and
// no stall, the screen equals what the synchronous phase 1 reducer gives;
// the typing tools see no key while a hold lasts; the fast switch's key is
// never kept; nothing is left held at the end.
// Phase 7 (3.4, D16): words changed while typed, and app changes after the erase.

import Foundation
import XCTest
@testable import FixDock

/// Seeds of each random part.
private let seeds: UInt64 = 20_000

private struct RNG {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 &+ 0x51ED27 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func chance(_ percent: Int) -> Bool { below(100) < percent }
}

private func snippet(_ trigger: String, _ mode: TextSnippet.Expansion) -> TextSnippet {
    var s = TextSnippet(); s.trigger = trigger; s.replacement = "R"; s.expansion = mode; return s
}
private let consumer = SnippetConsumer(config: SnippetConsumer.Config([
    snippet("zz", .immediate), snippet("xz", .immediate), snippet("ab", .afterDelimiter),
]))
private let functionKeyCode: UInt16 = 80   // F19

private enum StreamEvent {
    case key(serial: Int, raw: RawKey)      // typed, or sent on at the HID tap (origin says which)
    case click(serial: Int)
    case kick
}

private enum Shown: Equatable {
    case key(Int)               // the key with this serial reached the field
    case output(UInt64, Int)    // plan id, batch
    case click(Int)
}

/// How the executor behaves for one plan, fixed by the seed.
private struct Script {
    var abandon: Bool
    var batches: Int
    var neverBegins: Bool
    var neverFinishes: Bool
}

private struct Execution {
    let plan: ClaimedPlan
    let script: Script
    var begun = false
    var submitted = 0
    var waitingForKick = false
    var over = false
}

private struct Coverage {
    var plans = 0, held = 0, chained = 0, abandoned = 0, twoBatch = 0
    var clicksInHold = 0, watchdog = 0, overflow = 0, functionKeysInHold = 0, exact = 0, lateExecutor = 0
}

/// One seeded run of snippet plans around the hold; nil when every check held.
private func holdRun(seed: UInt64, _ coverage: inout Coverage) -> String? {
    var rng = RNG(seed: seed)
    let quiet = rng.chance(60)                 // no click, no stall: must equal the synchronous reducer
    // A quiet script stays under the held-key limit, whose release the synchronous reducer has no word for.
    let length = quiet ? 20 + rng.below(40) : 20 + rng.below(160)
    var gate = TypingGate()
    gate.snippets = consumer

    var upstream: [StreamEvent] = []
    var screen: [Shown] = []
    var kept: [Int: (serial: Int, raw: RawKey)] = [:]
    var executions: [Execution] = []
    var claimKey: [UInt64: Int] = [:]          // plan id -> serial of the key that claimed it
    var typed: [(serial: Int, raw: RawKey?)] = []   // nil raw: a click
    var now: TimeInterval = 0
    var serial = 0
    var usedFallback = false
    var kicksInFlight = 0
    var problem: String?

    func script(for id: UInt64) -> Script {
        var r = RNG(seed: seed &* 31 &+ id)
        return Script(abandon: r.chance(12), batches: r.chance(30) ? 2 : 1,
                      neverBegins: !quiet && r.chance(4), neverFinishes: !quiet && r.chance(4))
    }

    func apply(_ commands: [GateCommand], proxy: Bool) {
        for command in commands {
            switch command {
            case .output(let event):
                guard case .text(let label) = event, let parts = Optional(label.split(separator: ".")), parts.count == 2,
                      let id = UInt64(parts[0]), let batch = Int(parts[1]) else { problem = "odd output \(event)"; return }
                screen.append(.output(id, batch))
            case .sendOn(let ticket):
                guard let event = kept.removeValue(forKey: ticket) else { problem = "sendOn of unknown ticket \(ticket)"; return }
                if proxy {
                    screen.append(.key(event.serial))
                } else {
                    // The fallback: at the HID tap, marked as a relay, so it comes back through the tap.
                    let raw = RawKey(kind: .keyDown, origin: .relay, stroke: event.raw.stroke, isRepeat: false, characters: event.raw.characters)
                    upstream.append(.key(serial: event.serial, raw: raw))
                }
            case .discard(let ticket):
                if kept.removeValue(forKey: ticket) == nil { problem = "discard of unknown ticket \(ticket)" }
            }
        }
    }

    func take(_ response: GateResponse, current: (serial: Int, raw: RawKey)?) {
        apply(response.commands, proxy: true)
        if let ticket = response.keep {
            if let current, kept[ticket] == nil { kept[ticket] = current }
            else if kept[ticket] == nil { problem = "keep \(ticket) with no event" }
        }
        if let start = response.start {
            coverage.plans += 1
            guard let ticket = response.keep, let key = kept[ticket] else { problem = "a plan without its key"; return }
            if current == nil || key.serial != current!.serial { coverage.chained += 1 }
            claimKey[start.id.raw] = key.serial
            executions.append(Execution(plan: start, script: script(for: start.id.raw)))
        }
    }

    func tapStep() {
        guard !upstream.isEmpty else { return }
        switch upstream.removeFirst() {
        case .kick:
            kicksInFlight -= 1
            take(gate.kick(secureInput: false, now: now), current: nil)
            for index in executions.indices where executions[index].waitingForKick { executions[index].waitingForKick = false }
        case .click(let serial):
            if gate.isHolding { coverage.clicksInHold += 1 }
            let raw = RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false, characters: "")
            take(gate.receive(raw, secureInput: false, now: now), current: nil)
            screen.append(.click(serial))
        case .key(let serial, let raw):
            let wasHolding = gate.isHolding
            let before = gate.state.chunk
            let response = gate.receive(raw, secureInput: false, now: now)
            let passesAHold = raw.stroke.keyCode == functionKeyCode || raw.stroke.commandOrControl
            if wasHolding, passesAHold {
                coverage.functionKeysInHold += 1
                if !response.pass || response.keep != nil { problem = "the fast switch's key or a command was kept during a hold" }
            }
            if wasHolding, response.keep != nil, response.start == nil {
                coverage.held += 1
                if gate.state.chunk != before { problem = "a typing tool saw a key during a hold" }
            }
            if wasHolding, response.commands.count > 1, response.start != nil || response.pass { coverage.overflow += 1 }
            take(response, current: (serial, raw))
            if response.pass { screen.append(.key(serial)) }
        }
    }

    func mainStep() {
        // A stalled plan (a completion that never comes) does not block the plans after it.
        guard let index = executions.firstIndex(where: { !$0.over && !$0.waitingForKick
            && !($0.script.neverBegins && !$0.begun) && !($0.script.neverFinishes && $0.begun && $0.submitted >= $0.script.batches - 1) })
        else { return }
        var execution = executions[index]
        defer { executions[index] = execution }
        let id = execution.plan.id
        if !execution.begun {
            if execution.script.neverBegins { return }
            execution.begun = true
            if !gate.begin(id) { execution.over = true; coverage.lateExecutor += 1 }
            return
        }
        if execution.script.neverFinishes, execution.submitted >= execution.script.batches - 1 { return }
        let abandon = execution.script.abandon && execution.submitted == 0
        let last = abandon || execution.submitted == execution.script.batches - 1
        let events: [OutputEvent] = abandon ? [] : [.text("\(id.raw).\(execution.submitted)")]
        if abandon { coverage.abandoned += 1 } else if execution.script.batches == 2, execution.submitted == 0 { coverage.twoBatch += 1 }
        if gate.submit(id, events, last: last, abandoned: abandon) {
            upstream.append(.kick)
            kicksInFlight += 1
            execution.waitingForKick = true
        } else {
            coverage.lateExecutor += 1
            execution.over = true
            return
        }
        execution.submitted += 1
        if last { execution.over = true }
    }

    func watchdogStep(advance: TimeInterval) {
        now += advance
        guard gate.expired(now: now) else { return }
        coverage.watchdog += 1
        usedFallback = true
        apply(gate.release(), proxy: false)
    }

    func typeOne() {
        serial += 1
        if !quiet, rng.chance(4) {
            typed.append((serial, nil))
            upstream.append(.click(serial: serial))
            return
        }
        let roll = rng.below(100)
        let character: Character = roll < 38 ? "z" : roll < 50 ? "x" : roll < 65 ? "a" : roll < 80 ? "b" : roll < 93 ? " " : "q"
        var raw = RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: character == " " ? 49 : 0, rawFlags: 0),
                         isRepeat: false, characters: String(character))
        // Keys that let a hold go: the fast switch's key, its marked pulse, a command.
        // The synchronous reducer has no word for that, so not in a quiet script.
        if !quiet, rng.chance(6) {
            switch rng.below(3) {
            case 0:
                raw = RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: functionKeyCode, rawFlags: 0x800000),
                             isRepeat: false, characters: "")
            case 1:
                raw = RawKey(kind: .keyDown, origin: .otherOwn, stroke: KeyStroke(keyCode: functionKeyCode, rawFlags: 0x800000),
                             isRepeat: false, characters: "")
            default:
                raw = RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 8, rawFlags: 1 << 20),
                             isRepeat: false, characters: "c")
            }
        }
        typed.append((serial, raw))
        upstream.append(.key(serial: serial, raw: raw))
    }

    var toType = length
    var guardSteps = 0
    while problem == nil {
        guardSteps += 1
        if guardSteps > 200_000 {
            problem = "did not settle: toType \(toType), upstream \(upstream.count), holding \(gate.isHolding), kicks in flight \(kicksInFlight)"
            break
        }
        let mainBusy = executions.contains { !$0.over && !$0.waitingForKick
            && !($0.script.neverBegins && !$0.begun) && !($0.script.neverFinishes && $0.begun && $0.submitted >= $0.script.batches - 1) }
        if toType == 0, upstream.isEmpty, !mainBusy {
            if !gate.isHolding { break }
            watchdogStep(advance: 0.5)          // only a stalled executor is left
            continue
        }
        switch rng.below(10) {
        case 0..<4 where toType > 0: toType -= 1; typeOne()
        case 4..<7: tapStep()
        case 7..<9: mainStep()
        default: watchdogStep(advance: quiet ? 0.0001 : 0.05)
        }
    }
    if let problem { return "seed \(seed): \(problem)" }

    // Nothing left behind.
    if gate.isHolding || !kept.isEmpty || !upstream.isEmpty { return "seed \(seed): left over (holding \(gate.isHolding), kept \(kept.count), upstream \(upstream.count))" }

    // No key lost or doubled: a key is on screen once, or it claimed a plan whose output is.
    var shownKeys: [Int: Int] = [:]
    var shownPlans = Set<UInt64>()
    for item in screen {
        if case .key(let serial) = item { shownKeys[serial, default: 0] += 1 }
        if case .output(let id, _) = item { shownPlans.insert(id) }
    }
    // A key sent on by the fallback comes back through the tap and may claim again.
    let claimedBy = Dictionary(grouping: claimKey.keys, by: { claimKey[$0]! })
    for entry in typed {
        guard entry.raw != nil else { continue }
        let count = shownKeys[entry.serial] ?? 0
        let replaced = (claimedBy[entry.serial] ?? []).contains(where: shownPlans.contains)
        if count > 1 { return "seed \(seed): key \(entry.serial) on screen \(count) times" }
        if count == 1 && replaced { return "seed \(seed): key \(entry.serial) on screen and replaced by its plan's output" }
        if count == 0 && !replaced { return "seed \(seed): key \(entry.serial) lost" }
    }

    // Order: without the fallback, everything is in typing order, a plan's output standing where its key was.
    if !usedFallback {
        var last = 0
        for item in screen {
            let position: Int
            switch item {
            case .key(let serial):
                position = serial
            case .click(let serial): position = serial
            case .output(let id, let batch):
                // A later batch (the paste shortcut's key up) may follow keys a click let go.
                if batch > 0 { continue }
                position = claimKey[id] ?? -1
            }
            if position < last { return "seed \(seed): out of order at \(item) (after position \(last)): \(screen)" }
            last = position
        }
    }

    // With no click and no stall: exactly what the synchronous reducer does with the same keys.
    if quiet {
        coverage.exact += 1
        var reference = TypingState()
        reference.snippets = consumer
        var expected: [Shown] = []
        var planCount: UInt64 = 0
        var functionKeys: [Shown] = []
        for entry in typed {
            guard let raw = entry.raw else { continue }
            if raw.stroke.keyCode == functionKeyCode { functionKeys.append(.key(entry.serial)) }
            if reference.receive(raw, secureInput: false).plan != nil {
                planCount += 1
                let s = script(for: planCount)
                if s.abandon { expected.append(.key(entry.serial)) }
                else { for batch in 0..<s.batches { expected.append(.output(planCount, batch)) } }
            } else {
                expected.append(.key(entry.serial))
            }
        }
        // The function key may pass a hold, so it is compared apart from the rest.
        let strip: ([Shown]) -> [Shown] = { $0.filter { !functionKeys.contains($0) } }
        if strip(screen) != strip(expected) { return "seed \(seed): screen differs from the synchronous reducer\n  got  \(strip(screen))\n  want \(strip(expected))" }
        if screen.filter(functionKeys.contains) != functionKeys { return "seed \(seed): a function key was lost or doubled" }
    }
    return nil
}

// MARK: - Phase 7: words changed while typed (3.4), app changes after the erase (D16)
//
// The layout fix on small lists, its rule 3.4 on: a word changes at its
// fourth key. The executor erases (batch 0), hands the source over, and
// sends the keys again (batch 1), gives up before the erase, or ends with
// the word as text. Apps change, clicks and source keys arrive at any point.
// Checked, besides no key lost or doubled and the typing order: once the
// app changed after a word was erased, nothing of that plan reaches the
// screen any more, and the keys held for it go on in order.

private let midRules = LayoutFixRules(
    latin: LayoutFixFixture.lexicon("hello\nhelp\nhouse", .latin, whileTypingMaxRank: 20_000),
    hangul: LayoutFixFixture.lexicon("\u{c548}\u{b155}\n\u{c548}\u{acbd}\n\u{d55c}\u{ae00}", .hangul2, whileTypingMaxRank: 20_000))

private struct MidCoverage {
    var midPlans = 0, wordEndPlans = 0, abandoned = 0, erased = 0, landed = 0, asText = 0
    var droppedAfterErase = 0, droppedBeforeErase = 0, heldAfterDrop = 0, interrupts = 0, refusedLate = 0
    var watchdog = 0, clicksInHold = 0
}

private func midWordRun(seed: UInt64, _ midCoverage: inout MidCoverage) -> String? {
    var rng = RNG(seed: seed &+ 0x5EED)
    var gate = TypingGate()
    gate.layoutFix = LayoutFixConsumer(config: .init(rules: midRules, ignoredApps: [], whileTyping: true))
    gate.frontApp = "app.0"
    gate.reset()

    struct MidExecution {
        let plan: ClaimedPlan
        let isMid: Bool
        let abandon: Bool
        let result: MidWordResult
        /// 0 not begun, 1 begun, 2 erase out, waiting for the hand-off, 3 over.
        var stage = 0
        var waitingForKick = false
    }
    var upstream: [StreamEvent] = []
    var screen: [Shown] = []
    var kept: [Int: (serial: Int, raw: RawKey)] = [:]
    var executions: [MidExecution] = []
    var claimKey: [UInt64: Int] = [:]
    var midPlans = Set<UInt64>()
    var typed: [(serial: Int, raw: RawKey?)] = []
    var now: TimeInterval = 0
    var serial = 0
    var usedFallback = false
    var problem: String?
    /// The mid-word plan whose erase is on screen and whose keys are not.
    var erasedPlan: UInt64?
    /// Plans the app changed under after their erase.
    var dropped = Set<UInt64>()

    func apply(_ commands: [GateCommand], proxy: Bool) {
        for command in commands {
            switch command {
            case .output(.text(let label)):
                let parts = label.split(separator: ".")
                if parts.count == 2, let id = UInt64(parts[0]), let batch = Int(parts[1]) {
                    if dropped.contains(id) { problem = "plan \(id) posted batch \(batch) after the app changed"; return }
                    screen.append(.output(id, batch))
                    if midPlans.contains(id) { erasedPlan = batch == 0 ? id : nil }
                    if midPlans.contains(id), batch == 0 { midCoverage.erased += 1 }
                } else {
                    // A hold let go after the erase: the word as text, in place of the keys.
                    guard let id = erasedPlan else { problem = "text \(label) with no erased word"; return }
                    if dropped.contains(id) { problem = "plan \(id) typed its word after the app changed"; return }
                    midCoverage.interrupts += 1
                    screen.append(.output(id, 1))
                    erasedPlan = nil
                }
            case .output(let event):
                problem = "odd output \(event)"; return
            case .sendOn(let ticket):
                guard let event = kept.removeValue(forKey: ticket) else { problem = "sendOn of unknown ticket \(ticket)"; return }
                if let id = erasedPlan, dropped.contains(id) { midCoverage.heldAfterDrop += 1 }
                if proxy {
                    screen.append(.key(event.serial))
                } else {
                    let raw = RawKey(kind: .keyDown, origin: .relay, stroke: event.raw.stroke, isRepeat: false, characters: event.raw.characters)
                    upstream.append(.key(serial: event.serial, raw: raw))
                }
            case .discard(let ticket):
                if kept.removeValue(forKey: ticket) == nil { problem = "discard of unknown ticket \(ticket)" }
            }
        }
    }

    func settle() {
        if let id = erasedPlan, !gate.isHolding(PlanID(raw: id)) { erasedPlan = nil }
    }

    func take(_ response: GateResponse, current: (serial: Int, raw: RawKey)?) {
        apply(response.commands, proxy: true)
        if let ticket = response.keep, kept[ticket] == nil {
            if let current { kept[ticket] = current } else { problem = "keep \(ticket) with no event" }
        }
        if let start = response.start {
            guard let ticket = response.keep, let key = kept[ticket] else { problem = "a plan without its key"; return }
            claimKey[start.id.raw] = key.serial
            var r = RNG(seed: seed &* 131 &+ start.id.raw)
            let isMid = start.plan.midWord != nil
            if isMid { midPlans.insert(start.id.raw); midCoverage.midPlans += 1 } else { midCoverage.wordEndPlans += 1 }
            let roll = r.below(100)
            let result: MidWordResult = roll < 60 ? .keys(.hangul2) : roll < 80 ? .keys(.latin) : .text
            executions.append(MidExecution(plan: start, isMid: isMid, abandon: isMid && r.chance(15), result: result))
        }
    }

    func tapStep() {
        guard !upstream.isEmpty else { return }
        switch upstream.removeFirst() {
        case .kick:
            take(gate.kick(secureInput: false, now: now), current: nil)
            for index in executions.indices { executions[index].waitingForKick = false }
        case .click(let serial):
            if gate.isHolding { midCoverage.clicksInHold += 1 }
            let raw = RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false, characters: "")
            take(gate.receive(raw, secureInput: false, now: now), current: nil)
            screen.append(.click(serial))
        case .key(let serial, let raw):
            let response = gate.receive(raw, secureInput: false, now: now)
            take(response, current: (serial, raw))
            if response.pass { screen.append(.key(serial)) }
        }
        settle()
    }

    func kick() { upstream.append(.kick) }

    func mainStep() {
        guard let index = executions.firstIndex(where: { $0.stage < 3 && !$0.waitingForKick }) else { return }
        var execution = executions[index]
        defer { executions[index] = execution }
        let id = execution.plan.id
        switch execution.stage {
        case 0:
            execution.stage = gate.begin(id) ? 1 : 3
        case 1:
            let events: [OutputEvent] = execution.abandon ? [] : [.text("\(id.raw).0")]
            let last = !execution.isMid || execution.abandon
            if execution.abandon { midCoverage.abandoned += 1 }
            if gate.submit(id, events, last: last, abandoned: execution.abandon) {
                kick()
                execution.waitingForKick = true
                execution.stage = last ? 3 : 2
            } else {
                execution.stage = 3
            }
        default:
            // The erase is out: the source is asked for; then the hand-off
            // ends with the keys again, or the word as text.
            if gate.handingOff(id), gate.submit(id, [.text("\(id.raw).1")], last: true, unjudged: execution.result == .text, midWord: execution.result) {
                kick()
                execution.waitingForKick = true
                if execution.result == .text { midCoverage.asText += 1 } else { midCoverage.landed += 1 }
            } else {
                midCoverage.refusedLate += 1
            }
            execution.stage = 3
        }
    }

    func appChange() {
        if let id = erasedPlan { dropped.insert(id); midCoverage.droppedAfterErase += 1 }
        else if gate.isHolding, executions.contains(where: { $0.isMid && $0.stage < 3 }) { midCoverage.droppedBeforeErase += 1 }
        gate.frontApp = "app.\(rng.below(3))"
        if gate.reset() { kick() }
    }

    func watchdogStep(advance: TimeInterval) {
        now += advance
        guard gate.expired(now: now) else { return }
        midCoverage.watchdog += 1
        usedFallback = true
        apply(gate.release(), proxy: false)
        settle()
    }

    // Words that change at their fourth key on these lists, and some that do not.
    let words = ["dkssud", "gksrmf", "dkss", "hello", "hxy", "dksrud"]
    var script: [Character] = []
    for _ in 0..<(4 + rng.below(10)) { script += Array(words[rng.below(words.count)]) + [" "] }
    var toType = script[...]
    func typeOne() {
        serial += 1
        if rng.chance(4) {
            typed.append((serial, nil))
            upstream.append(.click(serial: serial))
            return
        }
        var raw: RawKey
        if rng.chance(4) {
            raw = rng.chance(50)
                ? RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: functionKeyCode, rawFlags: 0x800000), isRepeat: false, characters: "")
                : RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 8, rawFlags: 1 << 20), isRepeat: false, characters: "c")
        } else {
            let character = toType.popFirst()!
            raw = RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: character == " " ? 49 : 0, rawFlags: 0),
                         isRepeat: false, characters: String(character))
        }
        typed.append((serial, raw))
        upstream.append(.key(serial: serial, raw: raw))
    }

    var guardSteps = 0
    while problem == nil {
        guardSteps += 1
        if guardSteps > 200_000 { problem = "did not settle"; break }
        let mainBusy = executions.contains { $0.stage < 3 && !$0.waitingForKick }
        if toType.isEmpty, upstream.isEmpty, !mainBusy {
            if !gate.isHolding { break }
            watchdogStep(advance: 0.5)
            continue
        }
        switch rng.below(20) {
        case 0..<8 where !toType.isEmpty: typeOne()
        case 8..<13: tapStep()
        case 13..<18: mainStep()
        case 18: appChange()
        default: watchdogStep(advance: 0.05)
        }
    }
    if let problem { return "seed \(seed): \(problem)" }
    if gate.isHolding || !kept.isEmpty || !upstream.isEmpty { return "seed \(seed): left over (holding \(gate.isHolding), kept \(kept.count), upstream \(upstream.count))" }

    // No key lost or doubled. A word's deciding key is replaced once its erase is out,
    // and stays lost when the app changed after it (D16).
    var shownKeys: [Int: Int] = [:]
    var shownPlans = Set<UInt64>()
    for item in screen {
        if case .key(let serial) = item { shownKeys[serial, default: 0] += 1 }
        if case .output(let id, _) = item { shownPlans.insert(id) }
    }
    let claimedBy = Dictionary(grouping: claimKey.keys, by: { claimKey[$0]! })
    for entry in typed where entry.raw != nil {
        let count = shownKeys[entry.serial] ?? 0
        let replaced = (claimedBy[entry.serial] ?? []).contains(where: shownPlans.contains)
        if count > 1 { return "seed \(seed): key \(entry.serial) on screen \(count) times" }
        if count == 1 && replaced { return "seed \(seed): key \(entry.serial) on screen and replaced by its plan's output" }
        if count == 0 && !replaced { return "seed \(seed): key \(entry.serial) lost" }
    }
    // Order: a word's keys again (or its text) stand where its deciding key was,
    // ahead of every key typed after it.
    if !usedFallback {
        var last = 0
        for item in screen {
            let position: Int
            switch item {
            case .key(let serial), .click(let serial): position = serial
            case .output(let id, let batch):
                if batch > 0, !midPlans.contains(id) { continue }
                position = claimKey[id] ?? -1
            }
            if position < last { return "seed \(seed): out of order at \(item) (after position \(last)): \(screen)" }
            last = position
        }
    }
    return nil
}

final class TypingGateStreamTests: XCTestCase {
    func testHoldAroundSnippetPlans() {
        var coverage = Coverage()
        for seed in 1...seeds {
            if let problem = holdRun(seed: seed, &coverage) { return XCTFail(problem) }
        }
        // Every situation the checks are about was reached.
        XCTAssertEqual([coverage.plans, coverage.held, coverage.chained, coverage.abandoned, coverage.twoBatch, coverage.clicksInHold,
                        coverage.watchdog, coverage.overflow, coverage.functionKeysInHold, coverage.exact, coverage.lateExecutor]
                           .filter { $0 == 0 }.count, 0, "\(coverage)")
    }

    func testHeldKeysGoOnAtTheLimit() {
        func press(_ character: Character) -> RawKey {
            RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false, characters: String(character))
        }
        var gate = TypingGate()
        gate.snippets = consumer
        _ = gate.receive(press("z"), secureInput: false, now: 0)
        let claim = gate.receive(press("z"), secureInput: false, now: 0)
        XCTAssertNotNil(claim.start, "zz claims its plan, which the executor never picks up")
        for index in 0..<TypingGate.heldLimit {
            let held = gate.receive(press("a"), secureInput: false, now: 0)
            XCTAssertTrue(!held.pass && held.keep != nil, "key \(index + 1) waits behind the plan")
        }
        let over = gate.receive(press("a"), secureInput: false, now: 0)
        XCTAssertTrue(over.pass, "the key past the limit passes")
        XCTAssertEqual(over.commands.count, TypingGate.heldLimit + 1, "the plan's own key and every held key go on ahead of it")
        XCTAssertFalse(gate.isHolding)
    }

    func testWordsChangedWhileTyped() {
        var coverage = MidCoverage()
        for seed in 1...seeds {
            if let problem = midWordRun(seed: seed, &coverage) { return XCTFail(problem) }
        }
        XCTAssertEqual([coverage.midPlans, coverage.wordEndPlans, coverage.abandoned, coverage.erased, coverage.landed, coverage.asText,
                        coverage.droppedAfterErase, coverage.droppedBeforeErase, coverage.heldAfterDrop, coverage.interrupts,
                        coverage.refusedLate, coverage.watchdog, coverage.clicksInHold].filter { $0 == 0 }.count, 0, "\(coverage)")
    }
}
