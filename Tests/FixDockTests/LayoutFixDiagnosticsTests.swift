// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// What the layout fix sends and where a word goes when a plan gives up, and
// the diagnostics the gate hands the tap for its log. The receiving app's
// side (how a field takes a string event) is the local harness's, not this.

import XCTest
@testable import FixDock

final class LayoutFixDiagnosticsTests: XCTestCase {
    private func gate(whileTyping: Bool = true) -> TypingGate {
        var gate = TypingGate()
        let rules = LayoutFixRules(latin: LayoutFixFixture.latin, hangul: LayoutFixFixture.hangul)
        gate.layoutFix = LayoutFixConsumer(config: .init(rules: rules, ignoredApps: [], whileTyping: whileTyping))
        gate.frontApp = "com.example.editor"
        gate.reset()
        return gate
    }

    /// A physical key as macOS stamps it: the Latin letter, or the jamo 2-Set
    /// types on that key.
    private func key(_ character: Character, korean: Bool, flags: UInt64 = 0) -> RawKey {
        let typed = character == " " || !korean ? String(character) : String(LayoutFixFixture.jamoFor[character]!)
        return RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: character == " " ? 49 : 0, rawFlags: flags),
                      isRepeat: false, characters: typed)
    }

    // MARK: What goes out

    func testTextGoesOutAsOneStringEventOnKeyDownAndKeyUp() {
        XCTAssertEqual(OutputEvent.typing("한글입니다"), [.text("한글입니다")], "a word-end change is one string event")
        XCTAssertEqual(OutputEvent.text("안녕").posted, [PostedKey(keyCode: 0, down: true, flags: nil, text: "안녕"),
                                                       PostedKey(keyCode: 0, down: false, flags: nil, text: "안녕")])
        let shiftSpace = KeyStroke(keyCode: 49, rawFlags: 1 << 17)
        XCTAssertEqual(OutputEvent.key(shiftSpace).posted, [PostedKey(keyCode: 49, down: true, flags: 1 << 17, text: nil),
                                                           PostedKey(keyCode: 49, down: false, flags: 1 << 17, text: nil)])
        XCTAssertEqual(OutputEvent.keyDown(shiftSpace).posted.map(\.down), [true])
        XCTAssertEqual(OutputEvent.keyUp(shiftSpace).posted.map(\.down), [false])
    }

    // MARK: Where a word goes

    /// A plan made while typing that is given up (the field did not answer)
    /// sends its key on; the same word is judged again at its Space and goes
    /// in as a string, not as keys.
    func testAWordWhosePlanWhileTypingIsGivenUpGoesInAsTextAtItsEnd() throws {
        for (word, korean, text) in [("dkssud", false, "안녕"), ("cary", true, "cary")] {
            var gate = gate()
            var gaveUp = false
            var wordEnd: ReplacementPlan?
            for character in word + " " {
                guard let start = gate.receive(key(character, korean: korean), secureInput: false, now: 0).start else { continue }
                guard gaveUp else {
                    XCTAssertNotNil(start.plan.midWord, "\(word): the first plan is made while typing")
                    XCTAssertTrue(gate.begin(start.id))
                    XCTAssertTrue(gate.submit(start.id, [], last: true, abandoned: true))
                    let kick = gate.kick(secureInput: false, now: 0)
                    XCTAssertTrue(kick.commands.contains { if case .sendOn = $0 { return true } else { return false } },
                                  "\(word): the key goes on")
                    gaveUp = true
                    continue
                }
                wordEnd = start.plan
            }
            XCTAssertTrue(gaveUp, "\(word): a plan was made while typing")
            let plan = try XCTUnwrap(wordEnd, "\(word): the word is judged again at its Space")
            XCTAssertNil(plan.midWord)
            XCTAssertTrue(plan.steps.contains(.text(text)), "\(word): \(plan.steps)")
        }
    }

    // MARK: The re-read after the erase

    /// A contenteditable field keeps a zero-width mark where a line starts;
    /// one in front of the erased word stays there.
    func testEraseLandsWhenAZeroWidthMarkInFrontOfTheWordStays() {
        let expecting = LayoutFixPlanner.EraseExpect(shownBefore: "\u{FEFF}dk", removed: "dk", caretBefore: 3, selectBack: false)
        let read = LayoutFixPlanner.FieldReread(caret: 1, textBeforeCaret: "\u{FEFF}", selectionLength: 0, selectedText: nil)
        XCTAssertEqual(LayoutFixPlanner.afterErase(read, expecting: expecting), .landed)
    }

    /// A Slate field (a chat app's message box) shows a zero-width mark once
    /// the erase empties it. The erase landed; the replacement must follow.
    func testEraseLandsWhenTheEmptiedFieldShowsAZeroWidthMark() {
        let expecting = LayoutFixPlanner.EraseExpect(shownBefore: "dk", removed: "dk", caretBefore: 2, selectBack: false)
        for mark in ["\u{FEFF}", "\u{200B}"] {
            let read = LayoutFixPlanner.FieldReread(caret: 1, textBeforeCaret: mark, selectionLength: 0, selectedText: nil)
            XCTAssertEqual(LayoutFixPlanner.afterErase(read, expecting: expecting), .landed)
        }
        let caretUnknown = LayoutFixPlanner.EraseExpect(shownBefore: "dk", removed: "dk", caretBefore: nil, selectBack: false)
        let left = LayoutFixPlanner.FieldReread(caret: 2, textBeforeCaret: "\u{FEFF}d", selectionLength: 0, selectedText: nil)
        XCTAssertEqual(LayoutFixPlanner.afterErase(left, expecting: caretUnknown), .stopped)
    }

    // MARK: The source keys are read in

    /// B1: macOS's notice of a hand-off can come before the plan that asked
    /// for it ends. It was not counted as the plan's, so the landed source
    /// kept reading keys past an app change until the next switch of source:
    /// Caps Lock's capital A read as ㅁ.
    func testANoticeBeforeTheMidWordPlanEndsStillEndsTheLandedReadingAtAnAppChange() throws {
        var gate = gate()
        var claimed: PlanID?
        for character in "dks" {
            if let start = gate.receive(key(character, korean: false), secureInput: false, now: 0).start { claimed = start.id }
        }
        let id = try XCTUnwrap(claimed, "dks is changed while typing")
        XCTAssertTrue(gate.begin(id))
        XCTAssertTrue(gate.submit(id, [.key(KeyStroke(keyCode: 0x33, rawFlags: 0))], last: false))
        _ = gate.kick(secureInput: false, now: 0)
        XCTAssertTrue(gate.handingOff(id))
        gate.sourceDidChange(to: .hangul2)
        XCTAssertTrue(gate.submit(id, [.key(KeyStroke(keyCode: 0, rawFlags: 0))], last: true, midWord: .keys(.hangul2)))
        _ = gate.kick(secureInput: false, now: 0)
        gate.frontApp = "com.example.other"
        gate.reset()
        let capital = RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 1 << 16),
                             isRepeat: false, characters: "A")
        XCTAssertEqual(gate.state.readingStamped(capital), capital, "after an app change Caps Lock's capital is read as typed")
    }

    /// A gate whose mid-word plan landed dks in 2-Set and whose notice has not come.
    private func landedWithNoticeOwed() throws -> TypingGate {
        var gate = gate()
        var claimed: PlanID?
        for character in "dks" {
            if let start = gate.receive(key(character, korean: false), secureInput: false, now: 0).start { claimed = start.id }
        }
        let id = try XCTUnwrap(claimed)
        XCTAssertTrue(gate.begin(id))
        XCTAssertTrue(gate.submit(id, [.key(KeyStroke(keyCode: 0x33, rawFlags: 0))], last: false))
        _ = gate.kick(secureInput: false, now: 0)
        XCTAssertTrue(gate.submit(id, [], last: true, midWord: .keys(.hangul2)))
        _ = gate.kick(secureInput: false, now: 0)
        return gate
    }

    /// A notice that never comes held the landed source until the next switch.
    func testTheCheckTakesAnOverdueNoticeAsLost() throws {
        let capital = RawKey(kind: .keyDown, origin: .physical, stroke: KeyStroke(keyCode: 0, rawFlags: 1 << 16),
                             isRepeat: false, characters: "A")
        var gate = try landedWithNoticeOwed()
        _ = gate.takeDiagnostics()
        XCTAssertFalse(gate.recheckSource(.hangul2, now: TypingState.noticeOverdue), "not overdue yet")
        XCTAssertTrue(gate.recheckSource(.hangul2, now: TypingState.noticeOverdue + 0.1))
        XCTAssertEqual(gate.takeDiagnostics(), [.sourceRechecked])
        gate.frontApp = "com.example.other"
        gate.reset()
        XCTAssertEqual(gate.state.readingStamped(capital), capital, "after an app change Caps Lock's capital is read as typed")
    }

    func testTheCheckReadsACachedSourceThatNamesAnotherOneAgain() {
        var gate = TypingGate()
        gate.reset()
        XCTAssertFalse(gate.recheckSource(.latin, now: 0), "a cache waiting for its notice is left alone")
        gate.sourceDidChange(to: .hangul2)
        XCTAssertFalse(gate.recheckSource(.hangul2, now: 0), "in line")
        XCTAssertTrue(gate.recheckSource(.latin, now: 0))
        XCTAssertEqual(gate.takeDiagnostics(), [.sourceRechecked])
        let a = key("a", korean: false)
        XCTAssertEqual(gate.state.readingStamped(a), a, "keys stamped Latin read as Latin again")
    }

    /// A key that may switch the source and switches nothing (Fn, Caps Lock
    /// held for its lock, an F-key no shortcut uses) sends no notice. On 2-Set
    /// keys macOS stamps Latin were read so until the next switch, and a word
    /// typed in the wrong layout was left alone.
    func testTheCheckReadsTheSourceAgainWhenASwitchSentNoNotice() {
        var gate = gate()
        gate.sourceDidChange(to: .hangul2)
        _ = gate.sourceMayChange(now: 10)
        XCTAssertFalse(gate.recheckSource(.hangul2, now: 10 + TypingState.noticeOverdue), "its notice may still come")
        XCTAssertTrue(gate.recheckSource(.hangul2, now: 10.1 + TypingState.noticeOverdue))
        XCTAssertEqual(gate.takeDiagnostics(), [.sourceRechecked])
        var plan: ReplacementPlan?
        for character in "cary" {
            plan = plan ?? gate.receive(key(character, korean: false), secureInput: false, now: 20).start?.plan
        }
        XCTAssertNotNil(plan?.midWord, "cary stamped Latin on 2-Set is read as jamo and changed while typed")
    }

    func testTheCheckLeavesASourceAPlanIsHandingOver() throws {
        var gate = gate()
        gate.sourceDidChange(to: .latin)
        var claimed: PlanID?
        for character in "dks" {
            if let start = gate.receive(key(character, korean: false), secureInput: false, now: 0).start { claimed = start.id }
        }
        XCTAssertTrue(gate.begin(try XCTUnwrap(claimed)))
        XCTAssertFalse(gate.recheckSource(.hangul2, now: 10), "the hold's hand-off decides")
    }

    func testTapRepair() {
        XCTAssertEqual(TapRepair.judge(believedRunning: true, threadAlive: false, tapEnabled: nil, stopping: false), .restart)
        XCTAssertEqual(TapRepair.judge(believedRunning: true, threadAlive: true, tapEnabled: false, stopping: false), .reenable)
        XCTAssertEqual(TapRepair.judge(believedRunning: true, threadAlive: true, tapEnabled: true, stopping: false), .none)
        XCTAssertEqual(TapRepair.judge(believedRunning: true, threadAlive: true, tapEnabled: nil, stopping: false), .none,
                       "starting")
        XCTAssertEqual(TapRepair.judge(believedRunning: true, threadAlive: false, tapEnabled: nil, stopping: true), .none,
                       "a stop under way")
        XCTAssertEqual(TapRepair.judge(believedRunning: false, threadAlive: false, tapEnabled: nil, stopping: false), .none,
                       "off or failed: the retry owns it")
    }

    // MARK: Diagnostics

    func testLetterKeysReadAgainstTheirStampAreToldOnceAndEndedByAChangeOfSource() {
        var gate = TypingGate()
        gate.reset()
        // The cache says 2-Set; the keys come stamped Latin, and are read as jamo.
        gate.sourceDidChange(to: .hangul2)
        _ = gate.takeDiagnostics()
        let run = TypingState.againstStampToTell
        for character in "asdfghjkl".prefix(run - 1) { _ = gate.receive(key(character, korean: false), secureInput: false, now: 0) }
        XCTAssertEqual(gate.takeDiagnostics(), [.firstAfterChange(.init(change: .notice, basis: .cached(.hangul2), againstStamp: true))],
                       "a short run is not told; its first letter after the notice is")
        _ = gate.receive(key("z", korean: false), secureInput: false, now: 0)
        XCTAssertEqual(gate.takeDiagnostics(), [.readAgainstStamp(.hangul2, keys: run)])
        _ = gate.receive(key("x", korean: false), secureInput: false, now: 0)
        XCTAssertEqual(gate.takeDiagnostics(), [], "told once a run")
        _ = gate.sourceMayChange(now: 0)
        XCTAssertEqual(gate.takeDiagnostics(), [.resynced(afterKeys: run + 1)], "the person's switch ends the run")
    }

    func testAKeyReadAsStampedEndsTheRun() {
        var gate = TypingGate()
        gate.reset()
        gate.sourceDidChange(to: .hangul2)
        let run = TypingState.againstStampToTell
        for character in "asdfghjkl".prefix(run - 1) { _ = gate.receive(key(character, korean: false), secureInput: false, now: 0) }
        _ = gate.receive(key("a", korean: true), secureInput: false, now: 0)
        for character in "asdfghjkl".prefix(run - 1) { _ = gate.receive(key(character, korean: false), secureInput: false, now: 0) }
        gate.sourceDidChange(to: .latin)
        XCTAssertEqual(gate.takeDiagnostics(), [.firstAfterChange(.init(change: .notice, basis: .cached(.hangul2), againstStamp: true))],
                       "two short runs are not told, and their end neither")
    }

    func testAStopIsToldWithWhereThePlanWas() throws {
        var typing = gate()
        var claimed: PlanID?
        for character in "dks" {
            if let start = typing.receive(key(character, korean: false), secureInput: false, now: 0).start { claimed = start.id }
        }
        let id = try XCTUnwrap(claimed)
        XCTAssertTrue(typing.begin(id))
        XCTAssertTrue(typing.submit(id, [.key(KeyStroke(keyCode: 0x33, rawFlags: 0))], last: false))
        _ = typing.kick(secureInput: false, now: 0)
        XCTAssertTrue(typing.stopRemainder(id, .landing))
        XCTAssertEqual(typing.takeDiagnostics(), [.stopped(.landing, whileTyping: true)])

        var wordEnd = gate(whileTyping: false)
        var ended: PlanID?
        for character in "dkssud " {
            if let start = wordEnd.receive(key(character, korean: false), secureInput: false, now: 0).start { ended = start.id }
        }
        XCTAssertTrue(wordEnd.begin(try XCTUnwrap(ended, "dkssud is changed at its Space")))
        XCTAssertTrue(wordEnd.reset(), "an app change drops the unposted word end")
        XCTAssertEqual(wordEnd.takeDiagnostics(), [.stopped(.switch, whileTyping: false)])
    }

    func testALandingStopIsToldInCountsOnly() {
        let expecting = LayoutFixPlanner.EraseExpect(shownBefore: "hi qld", removed: "qld", caretBefore: 6, selectBack: false)
        let unmoved = LayoutFixPlanner.FieldReread(caret: 6, textBeforeCaret: "hi qld", selectionLength: 0, selectedText: nil)
        let read = LayoutFixPlanner.landingRead(unmoved, expecting: expecting)
        XCTAssertEqual(read, .init(caretBefore: 6, caret: 6, selected: 0, lengthBefore: 6, length: 6, lengthExpected: 3,
                                   unchanged: true))
        let moved = LayoutFixPlanner.FieldReread(caret: 3, textBeforeCaret: "hi\u{FEFF}", selectionLength: 0, selectedText: nil)
        XCTAssertFalse(LayoutFixPlanner.landingRead(moved, expecting: expecting).unchanged)
        XCTAssertNil(LayoutFixPlanner.landingRead(nil, expecting: expecting).length, "a failed read has no length")
        XCTAssertFalse(TypingDiagnostic.landingRead(read).line.contains("qld"), "never the text")
    }

    func testAFieldAPlanGaveUpOnIsToldInCounts() {
        let shape = LayoutFixPlanner.fieldShape(read: "dk", expected: "dks", caret: 2, marked: 0, atFieldStart: true)
        XCTAssertEqual(shape, .init(caret: 2, length: 2, expected: 3, sameFirst: 2, marked: 0, atFieldStart: true),
                       "a field one key behind")
        XCTAssertEqual(LayoutFixPlanner.fieldShape(read: "x", expected: "dks", caret: 9, marked: 1, atFieldStart: false).sameFirst, 0)
        XCTAssertFalse(TypingDiagnostic.fieldRead(shape).line.contains("dk"), "never the text")
    }

    func testTheFirstLetterAfterAChangeOfSourceIsToldWithHowItWasRead() {
        var gate = TypingGate()
        gate.reset()
        gate.sourceDidChange(to: .latin)
        _ = gate.receive(key("a", korean: false), secureInput: false, now: 0)
        XCTAssertEqual(gate.takeDiagnostics(), [], "after a notice, a letter read as its stamp says is not told")

        _ = gate.sourceMayChange(now: 0)
        _ = gate.receive(key("a", korean: true), secureInput: false, now: 0)
        XCTAssertEqual(gate.takeDiagnostics(), [.firstAfterChange(.init(change: .person, basis: .stamp, againstStamp: false))],
                       "after the person's switch, before its notice, the stamp decides")
        _ = gate.receive(key("s", korean: true), secureInput: false, now: 0)
        XCTAssertEqual(gate.takeDiagnostics(), [], "the first letter only")

        _ = gate.sourceMayChange(now: 0)
        gate.sourceDidChange(to: .hangul2)
        _ = gate.receive(key("a", korean: false), secureInput: false, now: 0)
        XCTAssertEqual(gate.takeDiagnostics(), [.firstAfterChange(.init(change: .person, basis: .cached(.hangul2), againstStamp: true))],
                       "after the notice, the cached source decides, here against a Latin stamp")
        XCTAssertTrue(TypingDiagnostic.firstAfterChange(.init(change: .person, basis: .stamp, againstStamp: false, macOS: "latin"))
            .line.hasSuffix("macOS says latin"))
    }

    func testTheCheckTellsOnceThatACacheReadAgainstStampsIsInLine() {
        var gate = TypingGate()
        gate.reset()
        gate.sourceDidChange(to: .hangul2)
        for character in "asdfghjkl".prefix(TypingState.againstStampToTell) {
            _ = gate.receive(key(character, korean: false), secureInput: false, now: 0)
        }
        _ = gate.takeDiagnostics()
        XCTAssertFalse(gate.recheckSource(.hangul2, now: 0))
        XCTAssertEqual(gate.takeDiagnostics(), [.checkedInLine(.hangul2, keys: TypingState.againstStampToTell)])
        XCTAssertFalse(gate.recheckSource(.hangul2, now: 5))
        XCTAssertEqual(gate.takeDiagnostics(), [], "once a run")
    }

    /// 2-Set named while keys stay laid out in ABC is told once it has
    /// lasted, once an episode, with source names and seconds only.
    func testA2SetSourceWithKeysLaidOutInALatinLayoutIsToldOnceItLasts() {
        var watch = LayoutApartWatch()
        let late = LayoutApartWatch.toTell
        XCTAssertNil(watch.check(.hangul2, layout: "ABC", latinLayout: true, now: 100))
        XCTAssertNil(watch.check(.hangul2, layout: "ABC", latinLayout: true, now: 100 + late - 1), "not yet")
        XCTAssertEqual(watch.check(.hangul2, layout: "ABC", latinLayout: true, now: 100 + late),
                       .layoutApart(.hangul2, layout: "ABC", seconds: Int(late)))
        XCTAssertNil(watch.check(.hangul2, layout: "ABC", latinLayout: true, now: 100 + 3 * late), "once an episode")
        XCTAssertNil(watch.check(.hangul2, layout: "2SetHangul", latinLayout: false, now: 200), "the layout came back")
        XCTAssertNil(watch.check(.hangul2, layout: "ABC", latinLayout: true, now: 300))
        XCTAssertNotNil(watch.check(.hangul2, layout: "ABC", latinLayout: true, now: 300 + late), "a new episode is told")

        var latin = LayoutApartWatch()
        XCTAssertNil(latin.check(.latin, layout: "ABC", latinLayout: true, now: 0))
        XCTAssertNil(latin.check(.latin, layout: "ABC", latinLayout: true, now: 2 * late), "ABC typing through ABC")
        let apart = TypingDiagnostic.layoutApart(.hangul2, layout: "ABC", seconds: 12).line
        XCTAssertTrue(apart.contains("hangul2") && apart.contains("12 s") && apart.hasSuffix("ABC"),
                      "the source, how long and the layout")
        XCTAssertTrue(TypingDiagnostic.firstAfterChange(.init(change: .notice, basis: .cached(.hangul2), againstStamp: true,
                                                              macOS: "hangul2", layout: "ABC"))
            .line.hasSuffix("macOS says hangul2, keys laid out in ABC"))
    }
}
