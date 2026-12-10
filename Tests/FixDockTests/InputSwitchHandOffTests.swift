// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// handoff-route: phase 6 of docs/typo-switch.md (5.5, D14).
// A. InputSwitchHandOff on random request sequences against a reference
//    model: every request's completion runs exactly once, with the outcome
//    the table of 5.5 gives, over every way a request ends (no pulse, already
//    there, refused, arrived, timed out, another source, cancelled, a stale
//    time limit).
// B. The hold around a hand-off (TypingGate) on random interleavings, with
//    the route deciding when the plan ends: no key lost, doubled or
//    reordered; the fast switch's pulse passes at once and never lets the
//    held keys go, its key (pressed by the person) lets them go first; after a
//    pulse the held keys go on unjudged; a hold the watchdog takes leaves
//    nothing for the late completion.
// C. Fixed cases. D. wouldPulse against begin.

import Foundation
import XCTest
@testable import FixDock

private typealias Outcome = InputSwitchHandOff.Outcome
private typealias Target = InputSwitchHandOff.Target

/// Seeds of each random part.
private let seeds: UInt64 = 20_000

/// The failures of one test: all are counted, the first few are reported.
private final class Failures {
    private(set) var count = 0
    private var first: [String] = []

    func fail(_ what: String) {
        count += 1
        if first.count < 12 { first.append(what) }
    }

    func expect(_ ok: Bool, _ what: @autoclosure () -> String) {
        if !ok { fail(what()) }
    }

    func report(file: StaticString = #filePath, line: UInt = #line) {
        if count > 0 { XCTFail("\(count) failures, first:\n" + first.joined(separator: "\n"), file: file, line: line) }
    }
}

private struct RNG {
    var state: UInt64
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

private func languageMatches(_ target: Target, _ language: String) -> Bool {
    target == .english ? language.hasPrefix("en") : language.hasPrefix("ko")
}

// MARK: - Keys and the stream model

private let jamoFor = LayoutFixFixture.jamoFor
private enum Source { case en, ko }
private let commandFlag: UInt64 = 1 << 20
private let functionKey: UInt16 = 80 // F19, one of the fast switch's keys

private func rawKey(_ character: Character, _ source: Source, flags: UInt64 = 0) -> RawKey {
    var typed = String(character)
    if source == .ko, let jamo = jamoFor[character] { typed = String(jamo) }
    return RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: character == " " ? 49 : 0, rawFlags: flags),
                  isRepeat: false, characters: typed)
}
private let pulse = RawKey(kind: .keyDown, origin: .otherOwn, stroke: KeyStroke(keyCode: functionKey, rawFlags: 0x800000),
                           isRepeat: false, characters: "")
private let functionPress = RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: functionKey, rawFlags: 0x800000),
                                   isRepeat: false, characters: "")
private let click = RawKey(kind: .mouseDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false, characters: "")

private let layoutFix = LayoutFixConsumer(config: LayoutFixConsumer.Config(
    rules: LayoutFixRules(latin: LayoutFixFixture.latin, hangul: LayoutFixFixture.hangul), ignoredApps: []))

/// The tap and its executor around one gate. Physical events get serial
/// numbers; what reaches the app is recorded in order. A response's commands
/// enter ahead of the event it answers, as the proxy posts do.
private struct Stream {
    let failures: Failures
    var gate = TypingGate()
    var now: TimeInterval = 0
    var serial = 0
    var kept: [Int: Int] = [:]      // ticket -> serial
    var delivered: [Int] = []       // serials, in the order the app got them
    var swallowedBy: [Int] = []     // serials replaced by a plan's output
    var outputs = 0
    var physical: [Int] = []

    init(_ failures: Failures) {
        self.failures = failures
        gate.layoutFix = layoutFix
        gate.reset()
    }

    mutating func apply(_ commands: [GateCommand]) {
        for command in commands {
            switch command {
            case .output: outputs += 1
            case .sendOn(let ticket):
                guard let serial = kept.removeValue(forKey: ticket) else { failures.fail("sendOn of an unknown ticket \(ticket)"); continue }
                delivered.append(serial)
            case .discard(let ticket):
                guard let serial = kept.removeValue(forKey: ticket) else { failures.fail("discard of an unknown ticket \(ticket)"); continue }
                swallowedBy.append(serial)
            }
        }
    }

    @discardableResult
    mutating func type(_ raw: RawKey) -> GateResponse {
        now += 0.01
        let response = gate.receive(raw, secureInput: false, now: now)
        apply(response.commands)
        // Our own pulse is no key of the person's: it only has to pass.
        guard raw.origin == .physical else { return response }
        serial += 1
        physical.append(serial)
        if let ticket = response.keep, kept[ticket] == nil { kept[ticket] = serial }
        if response.pass { delivered.append(serial) }
        return response
    }

    @discardableResult
    mutating func kick() -> GateResponse {
        now += 0.001
        let response = gate.kick(secureInput: false, now: now)
        apply(response.commands)
        return response
    }

    mutating func release() { apply(gate.release()) }

    func check(_ what: String) {
        failures.expect(delivered == delivered.sorted(), "\(what): reordered \(delivered)")
        failures.expect(Set(delivered).count == delivered.count, "\(what): a key arrived twice \(delivered)")
        let lost = Set(physical).subtracting(delivered).subtracting(swallowedBy)
        failures.expect(lost.isEmpty && kept.isEmpty, "\(what): lost \(lost.sorted()), still kept \(kept)")
    }
}

/// Types `word` and a Space; the claim the Space made.
private func claimWord(_ stream: inout Stream, _ word: String, _ source: Source) -> ClaimedPlan? {
    for character in word { stream.type(rawKey(character, source)) }
    return stream.type(rawKey(" ", source)).start
}

/// A claim, its output posted, the hand-off begun: the stream and the plan.
private func handingOff(_ failures: Failures, _ word: String = "dkssud", _ source: Source = .en) -> (Stream, PlanID) {
    var stream = Stream(failures)
    let claim = claimWord(&stream, word, source)!
    _ = stream.gate.begin(claim.id)
    _ = stream.gate.submit(claim.id, [.text("안녕"), .key(KeyStroke(keyCode: 49, rawFlags: 0))], last: false)
    stream.kick()
    _ = stream.gate.handingOff(claim.id)
    return (stream, claim.id)
}

final class InputSwitchHandOffTests: XCTestCase {
    // MARK: A. The route against a reference model

    func testEveryRequestEndsOnceWithItsOutcome() {
        let failures = Failures()
        var outcomes: [Outcome: Int] = [:]
        var staleTimeouts = 0
        for seed in 1...seeds {
            var rng = RNG(state: seed)
            var route = InputSwitchHandOff()
            // The reference: what is waiting, whether a third source was met, the last id.
            var refWaiting: (id: Int, request: Int, target: Target, from: String)?
            var refDisabled = false
            var refLastID = 0
            var calls: [Int: [Outcome]] = [:]
            var want: [Int: Outcome] = [:]
            var issued: [Int] = []
            var request = 0

            func ended(_ ending: InputSwitchHandOff.Ending?, expected: (request: Int, outcome: Outcome)?, _ what: String) {
                switch (ending, expected) {
                case (nil, nil): return
                case (nil, let expected?): failures.fail("seed \(seed): \(what): nothing ended, want request \(expected.request) \(expected.outcome)")
                case (let ending?, nil): failures.fail("seed \(seed): \(what): \(ending.outcome) ended a request, want nothing"); ending.run()
                case (let ending?, let expected?):
                    failures.expect(ending.outcome == expected.outcome, "seed \(seed): \(what): \(ending.outcome), want \(expected.outcome)")
                    want[expected.request] = expected.outcome
                    ending.run()
                }
            }

            for _ in 0..<40 {
                switch rng.below(10) {
                case 0, 1, 2:
                    request += 1
                    let current = request
                    let target: Target = rng.chance(50) ? .english : .korean
                    let facts = InputSwitchHandOff.Facts(live: rng.chance(85), cleaningMode: rng.chance(5),
                                                         transitionPending: rng.chance(5), pulseInFlight: rng.chance(5),
                                                         language: rng.pick(["en", "ko", "en-US", "ko-KR", nil]))
                    let blocked = refWaiting != nil || refDisabled || !facts.live || facts.cleaningMode
                        || facts.transitionPending || facts.pulseInFlight || facts.language == nil
                    let begin = route.begin(target, facts: facts) { calls[current, default: []].append($0) }
                    switch begin {
                    case .end(let ending):
                        let expected: Outcome = blocked ? .unavailable : .alreadyThere
                        failures.expect(blocked || languageMatches(target, facts.language!), "seed \(seed): ended at once though a pulse was due")
                        ended(ending, expected: (current, expected), "begin")
                    case .sendPulse(let id):
                        failures.expect(!blocked && !languageMatches(target, facts.language!),
                                        "seed \(seed): pulse though \(blocked ? "blocked" : "already there")")
                        refLastID += 1
                        failures.expect(id == refLastID, "seed \(seed): id \(id), want \(refLastID)")
                        refWaiting = (id, current, target, facts.language!)
                        issued.append(id)
                        if rng.chance(10) {
                            refWaiting = nil
                            ended(route.pulseRefused(), expected: (current, .refused), "refused")
                        }
                    }
                case 3, 4:
                    let language = rng.pick(["en", "ko", "en-US", "ko-KR", "ja", "zh-Hans", nil])
                    var expected: (Int, Outcome)?
                    if let waiting = refWaiting {
                        if let language, languageMatches(waiting.target, language) {
                            expected = (waiting.request, .arrived)
                            refWaiting = nil
                        } else if language == nil || language == waiting.from {
                            expected = nil
                        } else {
                            expected = (waiting.request, .otherSource)
                            refDisabled = true
                            refWaiting = nil
                        }
                    }
                    ended(route.sourceChanged(language: language), expected: expected, "source changed to \(language ?? "nil")")
                case 5, 6:
                    // A time limit firing, often one of a request that already ended.
                    let id = refLastID == 0 ? 1 : 1 + rng.below(refLastID + 1)
                    var expected: (Int, Outcome)?
                    if let waiting = refWaiting, waiting.id == id {
                        expected = (waiting.request, .timedOut)
                        refWaiting = nil
                    } else {
                        staleTimeouts += 1
                    }
                    ended(route.timeout(id: id), expected: expected, "time limit of \(id)")
                case 7:
                    var expected: (Int, Outcome)?
                    if let waiting = refWaiting { expected = (waiting.request, .cancelled); refWaiting = nil }
                    ended(route.cancel(), expected: expected, "cancel")
                case 8:
                    refDisabled = false
                    route.enable()
                default:
                    ended(route.pulseRefused(), expected: refWaiting.map { ($0.request, .refused) }, "refused late")
                    refWaiting = nil
                }
                failures.expect(route.isWaiting == (refWaiting != nil), "seed \(seed): waiting \(route.isWaiting), want \(refWaiting != nil)")
                failures.expect(route.disabled == refDisabled, "seed \(seed): disabled \(route.disabled), want \(refDisabled)")
            }
            // Every time limit fires in the end (the service's asyncAfter).
            for id in issued {
                var expected: (Int, Outcome)?
                if let waiting = refWaiting, waiting.id == id { expected = (waiting.request, .timedOut); refWaiting = nil }
                ended(route.timeout(id: id), expected: expected, "final time limit of \(id)")
            }
            for current in 1...max(request, 1) where request > 0 {
                let got = calls[current] ?? []
                failures.expect(got.count == 1, "seed \(seed): request \(current) completed \(got.count) times \(got)")
                if let first = got.first {
                    failures.expect(first == want[current], "seed \(seed): request \(current) got \(first), want \(String(describing: want[current]))")
                    outcomes[first, default: 0] += 1
                }
            }
        }
        failures.report()
        let all: [Outcome] = [.unavailable, .alreadyThere, .refused, .arrived, .timedOut, .otherSource, .cancelled]
        XCTAssertEqual(all.filter { outcomes[$0] == nil }, [], "every way a request ends was reached: \(outcomes)")
        XCTAssertGreaterThan(staleTimeouts, 0, "a time limit of a request that already ended was tried")
    }

    // MARK: B. The hold around a hand-off, random

    func testHoldAroundHandOff() {
        let failures = Failures()
        let words: [(String, Source, TypedSource)] = [("dkssud", .en, .hangul2), ("gksrmf", .en, .hangul2),
                                                       ("hello", .ko, .latin), ("the", .ko, .latin)]
        var pulsesDuringWait = 0, lateCompletions = 0
        for seed in 1...seeds {
            var rng = RNG(state: seed &* 7919)
            var stream = Stream(failures)
            var route = InputSwitchHandOff()
            let (word, source, target) = rng.pick(words)
            guard let claim = claimWord(&stream, word, source) else { failures.fail("seed \(seed): \(word) made no claim"); continue }
            failures.expect(claim.plan.steps.last == .handOff(target), "seed \(seed): plan ends \(String(describing: claim.plan.steps.last))")
            failures.expect(stream.gate.begin(claim.id), "seed \(seed): begin")
            failures.expect(stream.gate.submit(claim.id, [.text("x"), .key(KeyStroke(keyCode: 49, rawFlags: 0))], last: false), "seed \(seed): output")
            stream.kick()
            failures.expect(stream.gate.handingOff(claim.id), "seed \(seed): handingOff")

            var completions = 0
            var finished = false
            var heldNow = 0
            func complete(_ outcome: Outcome) {
                completions += 1
                let unjudged = outcome.pulseSent
                let accepted = stream.gate.submit(claim.id, [], last: true, unjudged: unjudged)
                if !accepted { lateCompletions += 1; return }
                let response = stream.kick()
                finished = true
                if unjudged {
                    failures.expect(response.start == nil, "seed \(seed): a held key was judged after a pulse")
                    if heldNow > 0 {
                        failures.expect(!stream.gate.state.chunk.anchored, "seed \(seed): the word typed during the wait is still judged")
                    }
                } else if let next = response.start {
                    // A held key completed another claim: the executor gives it up.
                    _ = stream.gate.begin(next.id)
                    _ = stream.gate.submit(next.id, [], last: true, abandoned: true)
                    stream.kick()
                }
            }
            let target2: Target = target == .latin ? .english : .korean
            let fromLanguage = target2 == .english ? "ko" : "en"
            let facts = InputSwitchHandOff.Facts(live: rng.chance(85), cleaningMode: rng.chance(5), transitionPending: rng.chance(5),
                                                 pulseInFlight: rng.chance(5), language: rng.chance(5) ? nil : fromLanguage)
            var pulseID: Int?
            switch route.begin(target2, facts: facts, completion: complete) {
            case .end(let ending): ending.run()
            case .sendPulse(let id):
                if rng.chance(5) { route.pulseRefused()?.run() } else { pulseID = id }
            }

            for _ in 0..<rng.below(14) {
                let held = stream.gate.isHolding(claim.id)
                switch rng.below(20) {
                case 0...7:
                    let response = stream.type(rawKey(rng.pick(Array("dkssudgkhello")), source))
                    if held && !response.pass { heldNow += 1 }
                case 8:
                    let response = stream.type(rawKey(" ", source))
                    if held && !response.pass { heldNow += 1 }
                case 9, 10:
                    let wasHolding = stream.gate.isHolding(claim.id)
                    let own = rng.chance(70)
                    let response = stream.type(own ? pulse : functionPress)
                    failures.expect(response.pass && response.keep == nil, "seed \(seed): the fast switch's key was held")
                    if wasHolding && own {
                        pulsesDuringWait += 1
                        failures.expect(response.commands.isEmpty, "seed \(seed): the pulse let the held keys go during a hand-off")
                    }
                    if wasHolding && !own { heldNow = 0 }
                case 11:
                    stream.type(click); if held { heldNow = 0 }
                case 12:
                    stream.type(rawKey("c", source, flags: commandFlag)); if held { heldNow = 0 }
                case 13:
                    stream.gate.reset() // an app change: the hold stays
                case 14:
                    stream.kick() // a kick that outlived its batch
                case 15:
                    if rng.chance(30) { stream.release(); heldNow = 0 }
                default:
                    if let id = pulseID, !finished, completions == 0 {
                        let ending: InputSwitchHandOff.Ending?
                        switch rng.below(4) {
                        case 0: ending = route.sourceChanged(language: target2 == .english ? "en" : "ko")
                        case 1: ending = route.sourceChanged(language: rng.pick(["ja", nil, fromLanguage]))
                        case 2: ending = route.timeout(id: id)
                        default: ending = route.cancel()
                        }
                        ending?.run()
                    }
                }
            }
            if let id = pulseID { route.timeout(id: id)?.run() }
            failures.expect(completions == 1, "seed \(seed): \(completions) completions")
            if stream.gate.isHolding { stream.release() }
            stream.check("seed \(seed)")
        }
        failures.report()
        XCTAssertGreaterThan(pulsesDuringWait, 0, "the own pulse arrived during a wait")
        XCTAssertGreaterThan(lateCompletions, 0, "a completion came after the watchdog took the hold")
    }

    // MARK: C. Fixed cases

    func testPlansEndWithTheHandOff() {
        let failures = Failures()
        var a = Stream(failures), b = Stream(failures)
        XCTAssertEqual(claimWord(&a, "dkssud", .en)?.plan.steps.last, .handOff(.hangul2), "a word end hands off to the other source")
        XCTAssertEqual(claimWord(&b, "hello", .ko)?.plan.steps.last, .handOff(.latin))
        let latin = LayoutFixUndo(app: nil, shown: "안녕 ", original: "dkssud", delimiter: KeyStroke(keyCode: 49, rawFlags: 0),
                                  learned: LearnedKey(keys: "dkssud", source: .latin))
        let hangul = LayoutFixUndo(app: nil, shown: "hello ", original: "ㅗ디ㅣㅐ", delimiter: KeyStroke(keyCode: 49, rawFlags: 0),
                                   learned: LearnedKey(keys: "hello", source: .hangul2))
        XCTAssertEqual(LayoutFixPlanner.undo(latin).steps.last, .handOff(.latin), "an undo asks for the source the word was typed in")
        XCTAssertEqual(LayoutFixPlanner.undo(hangul).steps.last, .handOff(.hangul2))
        failures.report()
    }

    func testKeysDuringTheWait() {
        let failures = Failures()
        do {
            var (stream, _) = handingOff(failures)
            let first = stream.type(rawKey("g", .en)), second = stream.type(rawKey("k", .en))
            let response = stream.type(pulse)
            XCTAssertTrue(!first.pass && !second.pass && response.pass && response.commands.isEmpty && stream.delivered.count == 6,
                          "keys typed during the wait are held; the pulse passes and lets none go")
        }
        do {
            var (stream, id) = handingOff(failures)
            for character in "gk" { stream.type(rawKey(character, .en)) }
            let copy = RawKey(kind: .keyDown, origin: .otherOwn, stroke: KeyStroke(keyCode: 12, rawFlags: 1 << 20),
                              isRepeat: false, characters: "q")
            let response = stream.type(copy)
            _ = stream.gate.submit(id, [], last: true, unjudged: true)
            stream.kick()
            stream.check("quit copy")
            XCTAssertTrue(response.pass && response.commands.count == 2,
                          "quit protection's copy of a command during the wait lets the held keys go ahead of it")
        }
        do {
            var (stream, id) = handingOff(failures)
            for character in "gk" { stream.type(rawKey(character, .en)) }
            let response = stream.type(functionPress)
            let inOrder = stream.delivered.suffix(3) == [8, 9, 10]
            _ = stream.gate.submit(id, [], last: true, unjudged: true)
            stream.kick()
            stream.check("F-key")
            XCTAssertTrue(response.pass && response.commands.count == 2 && inOrder,
                          "the person's own F-key during the wait lets the held keys go ahead of it")
        }
        do {
            var (stream, id) = handingOff(failures)
            for character in "gksrmf" { stream.type(rawKey(character, .en)) }
            let before = stream.delivered.count
            _ = stream.gate.submit(id, [], last: true, unjudged: true)
            let response = stream.kick()
            stream.check("arrived")
            XCTAssertTrue(stream.delivered.count == before + 6 && response.start == nil && !stream.gate.state.chunk.anchored
                              && !stream.gate.isHolding,
                          "the source arrived: held keys go on after the output, in order, and are not judged")
        }
        failures.report()
    }

    func testJudgingAfterTheHandOff() {
        let failures = Failures()
        do {
            var (stream, id) = handingOff(failures)
            for character in "gksrmf " { stream.type(rawKey(character, .en)) }
            _ = stream.gate.submit(id, [], last: true, unjudged: false)
            XCTAssertNotNil(stream.kick().start, "no pulse (the fast switch off): held keys are judged as before")
        }
        do {
            var (stream, id) = handingOff(failures)
            _ = stream.gate.submit(id, [], last: true, unjudged: true)
            stream.kick()
            stream.gate.sourceDidChange()
            XCTAssertNotNil(claimWord(&stream, "gksrmf", .en), "the word after a hand-off is judged once macOS reports the change")
        }
        do {
            var stream = Stream(failures)
            for character in "the" { stream.type(rawKey(character, .ko)) }
            stream.gate.sourceDidChange()
            XCTAssertNil(stream.type(rawKey(" ", .ko)).start, "a change of source inside a word still stops it from being judged")
        }
        failures.report()
    }

    func testWatchdogClickAndPulseOutsideAHandOff() {
        let failures = Failures()
        do {
            var (stream, id) = handingOff(failures)
            for character in "gk" { stream.type(rawKey(character, .en)) }
            stream.release()
            let late = stream.gate.submit(id, [], last: true, unjudged: true)
            stream.check("watchdog")
            XCTAssertTrue(!late && stream.delivered == [1, 2, 3, 4, 5, 6, 8, 9],
                          "the watchdog takes the hold during the wait: keys go on once, the late completion finds nothing")
        }
        do {
            var (stream, id) = handingOff(failures)
            stream.type(rawKey("g", .en))
            stream.type(click)
            let accepted = stream.gate.submit(id, [], last: true, unjudged: true)
            stream.kick()
            stream.check("click")
            XCTAssertTrue(accepted && !stream.gate.isHolding, "a click during the wait lets the held keys go ahead of it; the plan still ends once")
        }
        do {
            var stream = Stream(failures)
            let claim = claimWord(&stream, "dkssud", .en)!
            _ = stream.gate.begin(claim.id)
            _ = stream.gate.submit(claim.id, [.text("x")], last: false)
            stream.kick()
            stream.type(rawKey("g", .en))
            XCTAssertFalse(stream.type(pulse).commands.isEmpty, "a pulse outside a hand-off still lets held keys go first (phase 2 behaviour)")
        }
        failures.report()
    }

    // MARK: D. wouldPulse (phase 7, M5): the answer begin gives, for every combination of facts

    func testWouldPulseMatchesBegin() {
        var mismatches: [String] = [], pulses = 0, cases = 0
        let base = InputSwitchHandOff.Facts(live: true, cleaningMode: false, transitionPending: false, pulseInFlight: false, language: "en")
        for bits in 0..<16 {
            for language in [nil, "en", "ko", "de"] as [String?] {
                for target in [Target.english, .korean] {
                    for state in 0..<3 {
                        // 0 fresh, 1 another request waiting, 2 off after a third source
                        var route = InputSwitchHandOff()
                        if state > 0 { _ = route.begin(.korean, facts: base) { _ in } }
                        if state == 2 { route.sourceChanged(language: "de")?.run() }
                        let facts = InputSwitchHandOff.Facts(live: bits & 1 == 0, cleaningMode: bits & 2 != 0, transitionPending: bits & 4 != 0,
                                                             pulseInFlight: bits & 8 != 0, language: language)
                        let would = route.wouldPulse(target, facts: facts)
                        var copy = route
                        var sends = false
                        if case .sendPulse = copy.begin(target, facts: facts, completion: { _ in }) { sends = true }
                        cases += 1
                        if would != sends { mismatches.append("\(facts) \(target) state \(state): would \(would), begin \(sends)") }
                        if sends { pulses += 1 }
                    }
                }
            }
        }
        XCTAssertEqual(cases, 384)
        XCTAssertEqual(mismatches, [], "wouldPulse equals begin")
        XCTAssertGreaterThan(pulses, 0, "some combinations send the pulse")
    }
}
