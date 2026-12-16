// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

// The pure half of the shared typing tap (`Services/TypingTap.swift`): what
// a key event is, the text typed since the last break, and the reducer that
// asks the typing tools what to do with a key. No CGEvent here, so a harness
// can replay keys through it.

/// Key code plus the raw event flag bits, so a key sent again keeps what the
/// physical key had.
struct KeyStroke: Hashable {
    let keyCode: UInt16
    let rawFlags: UInt64

    // CGEventFlags bits and virtual key codes, spelled out because this file
    // imports Foundation only.
    private static let shiftFlag: UInt64 = 1 << 17
    private static let controlFlag: UInt64 = 1 << 18
    private static let optionFlag: UInt64 = 1 << 19
    private static let commandFlag: UInt64 = 1 << 20
    private static let capsLockFlag: UInt64 = 1 << 16
    private static let deleteKey: UInt16 = 0x33
    private static let zKey: UInt16 = 0x06
    private static let aKey: UInt16 = 0x00
    private static let spaceKey: UInt16 = 0x31
    /// Left, Right, Down, Up, Escape, Home, End, Page Up, Page Down, forward delete.
    private static let caretKeys: Set<UInt16> = [0x7B, 0x7C, 0x7D, 0x7E, 0x35, 0x73, 0x77, 0x74, 0x79, 0x75]

    var shift: Bool { rawFlags & Self.shiftFlag != 0 }
    var option: Bool { rawFlags & Self.optionFlag != 0 }
    var commandOrControl: Bool { rawFlags & (Self.commandFlag | Self.controlFlag) != 0 }
    var capsLock: Bool { rawFlags & Self.capsLockFlag != 0 }
    var isDelete: Bool { keyCode == Self.deleteKey }
    var movesCaret: Bool { Self.caretKeys.contains(keyCode) }
    /// ⌘Z with no other modifier.
    var isCommandZ: Bool {
        keyCode == Self.zKey
            && rawFlags & (Self.commandFlag | Self.controlFlag | Self.optionFlag | Self.shiftFlag) == Self.commandFlag
    }
    /// ⌘A with no other modifier.
    var isSelectAll: Bool {
        keyCode == Self.aKey
            && rawFlags & (Self.commandFlag | Self.controlFlag | Self.optionFlag | Self.shiftFlag) == Self.commandFlag
    }
    /// ⌘Space with no other modifier: Spotlight's shortcut.
    var isCommandSpace: Bool {
        keyCode == Self.spaceKey
            && rawFlags & (Self.commandFlag | Self.controlFlag | Self.optionFlag | Self.shiftFlag) == Self.commandFlag
    }
}

/// Who posted a key. `.output` is the typing tap's own replacement text and
/// is never judged. `.relay` is a key the person typed that the tap gave
/// back after a hold it had to give up; it passes unjudged, or a trigger in
/// it would be claimed again and again. `.otherOwn` is another FixDock tool's
/// event (the fast switch's pulse, quit protection's copy) and passes
/// untouched.
enum KeyOrigin: Equatable { case physical, relay, output, otherOwn }

/// One event as the tap saw it, already free of CGEvent.
struct RawKey: Equatable {
    enum Kind: Equatable { case keyDown, mouseDown }
    let kind: Kind
    let origin: KeyOrigin
    let stroke: KeyStroke
    let isRepeat: Bool
    /// The characters the key event carries, at most four UTF-16 units.
    let characters: String
}

/// The input source a key was typed in, as the key event itself shows it.
enum TypedSource: String, Codable, Hashable { case latin, hangul2 }

struct TypedKey: Equatable {
    let stroke: KeyStroke
    let isRepeat: Bool
    /// What the field received: jamo under 2-Set, the letter under Latin.
    let typed: String
    /// The same key as its Latin letter, which Latin triggers match in
    /// either input source.
    var keyed: String { HangulTwoSet.latinKeys(typed, shifted: stroke.shift) }
}

enum TypingEvent: Equatable {
    case text(TypedKey)        // a key that puts a character in the field
    case boundary(TypedKey)    // space, Tab, Return
    case delete                // backspace
    case deleteMore            // backspace with Option: it takes a whole word
    case caretMove             // arrows, Home, End, Page keys, Escape, forward delete
    case chord                 // ⌘ or ⌃ held: a command, not text
    case nonText               // a key that carries no character
    case pointer               // mouse down
    case reset                 // secure input

    /// nil for an event that is not typing. The order of the checks is the order
    /// the snippet tap has always made them in.
    init?(_ raw: RawKey, secureInput: Bool) {
        // Clicks move the caret somewhere unknown.
        if raw.kind == .mouseDown {
            self = .pointer
            return
        }
        guard raw.origin == .physical else { return nil }
        // Password fields: typing there must stay exactly as typed, and
        // nothing may remember any of it.
        if secureInput {
            self = .reset
        } else if raw.stroke.commandOrControl {
            self = .chord
        } else if raw.stroke.isDelete {
            self = raw.stroke.option ? .deleteMore : .delete
        } else if raw.stroke.movesCaret {
            self = .caretMove
        } else if let first = raw.characters.first {
            let key = TypedKey(stroke: raw.stroke, isRepeat: raw.isRepeat, typed: raw.characters)
            self = TextSnippetSupport.delimiters.contains(first) ? .boundary(key) : .text(key)
        } else {
            self = .nonText
        }
    }
}

/// The one buffer: what was typed since the last break. Text snippets read
/// the two strings, which run character for character and forget everything
/// past `TextSnippetSupport.bufferLimit`. The layout fix reads `keys`, the
/// whole word key by key, while its start on screen is known, or, after an
/// edit took the start away, the keys since that edit (7.10).
struct TypingChunk: Equatable {
    /// The keys as Latin letters.
    private(set) var keyedText = ""
    /// The keys as the field received them, jamo where the Korean input
    /// method typed them, so the backspaces can be counted.
    private(set) var typedText = ""
    /// The keys since the last whitespace key, click or app change.
    private(set) var keys: [TypedKey] = []
    /// Whether `keys` begins where the word begins on screen. Nothing that
    /// was typed before the tap looked counts as known.
    private(set) var anchored = false
    /// Anchored by a click or an app change: the word's start is assumed,
    /// not seen (D12). The field says whether it is one, at the word's end
    /// (D2), as it does for `sinceEdit`.
    private(set) var startAssumed = false
    /// Not anchored, but `keys` holds every key since an edit took the
    /// word's start away (a backspace past it, Option-Backspace, Command-A).
    /// What is in front of them is the field's to say, at the word's end
    /// (7.10).
    private(set) var sinceEdit = false
    /// Whether the word was already tried while it was typed (3.4): tried
    /// and left as typed, or changed (or that change taken back), which
    /// rule M6 judges no more, at its end either.
    private(set) var midWord = MidWordMark.none

    enum MidWordMark: Equatable { case none, tried, changed }

    /// Rule M9 was asked for the word M6 changed: it is asked once, taken
    /// or refused.
    private(set) var tailAsked = false

    /// A word longer than this is no word; its keys are not kept.
    private static let keyLimit = 64

    init(anchored: Bool = false, startAssumed: Bool = false) {
        self.anchored = anchored
        self.startAssumed = anchored && startAssumed
    }

    mutating func append(_ key: TypedKey) {
        keyedText = TextSnippetSupport.bufferAppending(keyedText, typed: key.keyed)
        typedText = TextSnippetSupport.bufferAppending(typedText, typed: key.typed)
        guard anchored || sinceEdit else { return }
        if keys.count < Self.keyLimit {
            keys.append(key)
        } else {
            unanchor()
        }
    }

    mutating func removeLast() {
        if !keyedText.isEmpty { keyedText.removeLast() }
        if !typedText.isEmpty { typedText.removeLast() }
        // One backspace is one key only where nothing was composed. On an
        // empty word it removed something from before the word's start, and
        // in the Korean source it can remove a whole syllable. Either way the
        // keys typed next are still known, unless nothing was known before:
        // after a context change a backspace does not start judging again.
        if keys.isEmpty || keys.contains(where: { $0.typed.contains(where: HangulTwoSet.isJamo) }) {
            if anchored || sinceEdit { loseStart() } else { unanchor() }
        } else {
            keys.removeLast()
        }
    }

    /// The snippet strings start over; the word's start is lost until the
    /// next whitespace key, click or app change.
    mutating func forget() {
        self = TypingChunk()
    }

    /// The field no longer shows what `keys` says: the word is not judged.
    /// The snippet strings stay as they are.
    mutating func unanchor() {
        keys = []
        anchored = false
        startAssumed = false
        sinceEdit = false
    }

    /// An edit took the word's start away: the keys from here on are kept,
    /// what is in front of them is unknown. The snippet strings stay.
    mutating func loseStart() {
        keys = []
        anchored = false
        startAssumed = false
        sinceEdit = true
    }

    /// A while-typing change was asked for: the word is not tried again.
    mutating func markTried() {
        if midWord == .none { midWord = .tried }
    }

    mutating func markTailAsked() {
        tailAsked = true
    }

    /// A mid-word plan sent the word's keys again: the field shows `keys`
    /// from where the word starts, and `old` (as the keys were read before)
    /// no longer. Rule M6: the word is not judged again.
    mutating func becomeChanged(_ keys: [TypedKey], replacing old: String) {
        let new = keys.map(\.typed).joined()
        if typedText.hasSuffix(old) { typedText = String(typedText.dropLast(old.count)) + new }
        self.keys = keys
        anchored = true
        startAssumed = false
        sinceEdit = false
        midWord = .changed
    }
}

/// A snippet expansion as plain data: the backspaces, the text they clear,
/// and what is typed afterwards.
struct SnippetInsert: Equatable {
    let deleteCount: Int
    /// The text the `deleteCount` backspaces clear.
    let typedTrigger: String
    /// The replacement with its variables still unfilled.
    let template: String
    /// The delimiter that completed the trigger, typed again after the text.
    let trailing: KeyStroke?
    let trailingText: String
    /// The swallowed key, sent on if the paste path fails.
    let failure: KeyStroke?
    /// The characters the trigger shows in the field, the swallowed key left
    /// out: what a selection back over it covers.
    let shownLength: Int
}

enum PlanStep: Equatable {
    case snippet(SnippetInsert)
    /// Backspaces. `completionCheck` is the text they clear, as typed, when
    /// a completion the field shows after it would eat the first one.
    case backspaces(Int, completionCheck: String?)
    /// Finished text, typed as Unicode-string events.
    case text(String)
    /// A key down and up.
    case key(KeyStroke)
    /// Nothing until ⌘ is up: ⌘Z starts an undo with ⌘ still down. Only as
    /// a plan's first step.
    case waitForCommandUp
    /// The field shows exactly this right before the caret, or the plan
    /// erases nothing and its key goes on: the keys the tap read can differ
    /// from what the field's input method made of them.
    case expect(String)
    /// As `expect`, for a word whose start the keys do not know (7.10): the
    /// field shows exactly this right before the caret, and in front of it
    /// a space or line break, a zero-width mark, or the field's start.
    case expectWordStart(String)
    /// After the plan's output, the input source is handed to this one
    /// through the fast switch (D14). Only as a plan's last step.
    case handOff(TypedSource)
}

/// The rest of a plan that changes a word while it is typed (3.4, R2 of
/// 5.5), or puts such a word back in its middle (5.7). Once the plan's
/// steps have erased the word, the input source is asked for `target`, and
/// the word's keys are sent again for the input method to compose, in
/// whichever of the word's two sources is live then. In any other source
/// the word goes back as text.
struct MidWordStep: Equatable {
    let target: TypedSource
    /// The source the keys were typed in.
    let typedIn: TypedSource
    let keys: [KeyStroke]
    /// The word as it was typed, as text.
    let original: String
    /// What takes the rest's place when the hold is let go after the erase
    /// (a click, a command, a source key, the watchdog): the word as the
    /// plan meant it, as text, before whatever let the hold go.
    let interrupted: String
    /// A change erases nothing unless the hand-off can be asked for (M5);
    /// an undo puts the word back without it.
    let needsHandOff: Bool
}

/// How a mid-word plan ended.
enum MidWordResult: Equatable {
    /// The word's keys went out again with this source live.
    case keys(TypedSource)
    /// The word went back as text: the source is not one of the two.
    case text
    /// Another app came to the front after the erase: nothing more went out
    /// (D16).
    case dropped
}

/// What a typing tool wants done to the text on screen. The tap's executor
/// runs it; the tools themselves post nothing.
struct ReplacementPlan: Equatable {
    let steps: [PlanStep]
    var midWord: MidWordStep?

    init(steps: [PlanStep], midWord: MidWordStep? = nil) {
        self.steps = steps
        self.midWord = midWord
    }
}

enum Verdict: Equatable {
    case pass
    /// A trigger completed but cannot be expanded safely.
    case passAndForget
    case claim(ReplacementPlan)
}

struct TapResponse: Equatable {
    /// The key is swallowed if the executor accepts this plan.
    var plan: ReplacementPlan?
}

/// A line for the diagnostics log, so a "works sometimes" report can be read
/// afterwards: why a layout-fix plan gave up or stopped, and whether the
/// source keys are read in still agrees with macOS. Reasons and counts only,
/// never a key or a word.
enum TypingDiagnostic: Equatable {
    /// The executor gave a plan up before it posted anything.
    case gaveUp(GiveUpReason, whileTyping: Bool)
    /// A plan stopped: its erase did not land, or the rest must not follow.
    case stopped(StopReason, whileTyping: Bool)
    /// The source was asked for and did not arrive.
    case handOff(InputSwitchHandOff.Outcome, whileTyping: Bool)
    /// This many letter keys in a row were read in the cached source, not
    /// as macOS stamped them.
    case readAgainstStamp(TypedSource, keys: Int)
    /// A change of source ended such a run, after this many keys.
    case resynced(afterKeys: Int)
    /// The periodic check found the cached source out of line with macOS,
    /// or a hand-off's notice overdue, and read the source again.
    case sourceRechecked
    /// What the landing check read when it stopped a plan.
    case landingRead(LayoutFixPlanner.LandingRead)
    /// What the field showed when a plan gave up on it, in counts.
    case fieldRead(LayoutFixPlanner.FieldShape)
    /// The first letter key after a change of source, and how it was read.
    case firstAfterChange(FirstRead)
    /// The periodic check found the cached source in line with macOS during
    /// a run of keys read against their stamp.
    case checkedInLine(TypedSource, keys: Int)
    /// macOS has named this source for this many seconds while keys stayed
    /// laid out in a layout of another script.
    case layoutApart(TypedSource, layout: String, seconds: Int)

    struct FirstRead: Equatable {
        enum Change: Equatable { case person, notice }
        enum Basis: Equatable { case handOff(TypedSource), cached(TypedSource), stamp }
        var change: Change
        var basis: Basis
        var againstStamp: Bool
        /// The source macOS names, read on the main thread when logged.
        var macOS: String?
        /// The keyboard layout keys are laid out in then, by name.
        var layout: String?
    }

    enum GiveUpReason: String {
        case ownWindowKey = "a FixDock window is key"
        case noHandOff = "no hand-off"
        case secureInput = "secure input"
        case fieldUnreadable = "field unreadable"
        case fieldMismatch = "field mismatch"
        case notWordStart = "not a word start"
    }

    var line: String {
        let path = { (whileTyping: Bool) in whileTyping ? "while typing" : "at a word end" }
        switch self {
        case .gaveUp(let why, let whileTyping):
            return "layout fix: gave up \(path(whileTyping)), \(why.rawValue)"
        case .stopped(let why, let whileTyping):
            return "layout fix: stopped \(path(whileTyping)), \(why)"
        case .handOff(let outcome, let whileTyping):
            return "layout fix: hand-off \(outcome) \(path(whileTyping))"
        case .readAgainstStamp(let source, let keys):
            return "typing tap: \(keys) letter keys in a row read in the cached source (\(source)), not as stamped"
        case .resynced(let keys):
            return "typing tap: a change of source ended \(keys) keys read against their stamp"
        case .sourceRechecked:
            return "typing tap: the periodic check read the source again"
        case .landingRead(let read):
            let n = { (value: Int?) in value.map(String.init) ?? "?" }
            return "layout fix: landing read: caret \(n(read.caretBefore)) -> \(n(read.caret)), "
                + "selected \(n(read.selected)), "
                + "text before caret \(read.lengthBefore) -> \(n(read.length)) units (expected \(read.lengthExpected))"
                + (read.unchanged ? ", unchanged" : "")
        case .fieldRead(let shape):
            return "layout fix: field read: caret \(shape.caret.map(String.init) ?? "?"), \(shape.length) units read, "
                + "\(shape.expected) expected, first \(shape.sameFirst) the same, marked \(shape.marked)"
                + (shape.atFieldStart ? ", at the field's start" : "")
        case .firstAfterChange(let read):
            let after = read.change == .person ? "the person's switch" : "a notice of a change"
            let basis: String
            switch read.basis {
            case .handOff(let source): basis = "in the hand-off's source (\(source))"
            case .cached(let source): basis = "in the cached source (\(source))"
            case .stamp: basis = "as stamped"
            }
            return "typing tap: first letter after \(after) read \(basis), "
                + (read.againstStamp ? "against its stamp" : "as its stamp says")
                + (read.macOS.map { ", macOS says \($0)" } ?? "")
                + (read.layout.map { ", keys laid out in \($0)" } ?? "")
        case .checkedInLine(let source, let keys):
            return "typing tap: the periodic check found the cached source (\(source)) in line with macOS "
                + "during a run of \(keys) keys read against their stamp"
        case .layoutApart(let source, let layout, let seconds):
            return "typing tap: macOS has named \(source) for \(seconds) s while keys are laid out in \(layout)"
        }
    }
}

/// The periodic check's watch on the keyboard layout. An input method types
/// through a layout of its own (2-Set through 2SetHangul); a 2-Set source
/// whose keys stay laid out in a Latin layout is told once, with how long,
/// and again only after the layout has come back.
struct LayoutApartWatch {
    /// Told once it has lasted this long.
    static let toTell: TimeInterval = 10
    private var since: TimeInterval?
    private var told = false

    /// `layout`: the layout's name, nil when there is none to read;
    /// `latinLayout`: it lays keys out as Latin letters.
    mutating func check(_ live: TypedSource?, layout: String?, latinLayout: Bool,
                        now: TimeInterval) -> TypingDiagnostic? {
        guard live == .hangul2, latinLayout, let layout else {
            since = nil
            told = false
            return nil
        }
        let start = since ?? now
        since = start
        guard !told, now - start >= Self.toTell else { return nil }
        told = true
        return .layoutApart(.hangul2, layout: layout, seconds: Int(now - start))
    }
}

/// What the typing tap's periodic check does about the tap itself.
enum TapRepair: Equatable {
    case none
    /// Its thread ended with no stop asked: start it again.
    case restart
    /// The tap is there and switched off: switch it on.
    case reenable

    /// `believedRunning`: the tap last reported running. `tapEnabled`: nil
    /// while there is no tap.
    static func judge(believedRunning: Bool, threadAlive: Bool, tapEnabled: Bool?, stopping: Bool) -> TapRepair {
        guard believedRunning, !stopping else { return .none }
        guard threadAlive else { return .restart }
        return tapEnabled == false ? .reenable : .none
    }
}

/// The reducer: one key in, the chunk updated, at most one plan out.
struct TypingState {
    /// The typing tools, in the order they are asked: snippets first.
    var snippets: SnippetConsumer?
    var layoutFix: LayoutFixConsumer? {
        didSet {
            // Off now: no undo of what it did. Snippets keep their typing.
            if oldValue != nil, layoutFix == nil {
                undo = nil
                dropClaim()
            }
        }
    }
    /// Bundle identifier of the app in front, for a tool's per-app switch.
    var frontApp: String?
    /// A launcher whose panel takes the keys over the app in front
    /// (Spotlight), while the tap last saw it up.
    var launcher: String?
    /// Where the keys go, and so where the plans read and erase: the per-app
    /// switch and ⌘Z's "same app" are judged by it.
    private var keyTaker: String? { launcher ?? frontApp }
    private(set) var chunk = TypingChunk()
    /// The layout fix's last change while ⌘Z can take it back (5.7). Any
    /// key or click ends it.
    private(set) var undo: LayoutFixUndo?
    /// Set with a layout-fix claim and taken up when its plan ends: the
    /// change's record, or the word an undo puts back.
    private var claimedChange: LayoutFixUndo?
    private var claimedRevert: LearnedKey?
    /// Set with a claim made while a word is typed (3.4), or with ⌘Z in the
    /// middle of such a word, and taken up when its plan ends.
    private var midWordClaim: MidWordClaim?
    /// Words the layout fix left as typed, with why, until the tap logs
    /// them. A few at most: nothing else ever reads them.
    private var skips: [LayoutFixSkip] = []
    /// The last claim is the layout fix's own change, not an undo or a snippet.
    private var claimedFix = false
    /// Changes whose output went out since the last call, for the service's
    /// tally (D5). A count only.
    private var changesLanded = 0

    mutating func takeChanges() -> Int {
        defer { changesLanded = 0 }
        return changesLanded
    }

    /// For the diagnostics log, since the last call.
    private var diagnostics: [TypingDiagnostic] = []
    /// Letter keys in a row read in the cached source against their stamp.
    private var againstStamp = 0
    /// A run this long is told to the diagnostics log, once.
    static let againstStampToTell = 8
    /// The periodic check's finding during the current run is told once.
    private var toldInLine = false
    /// A change of source whose first letter key is still to be told.
    private var firstAfterChange: TypingDiagnostic.FirstRead.Change?

    mutating func takeDiagnostics() -> [TypingDiagnostic] {
        defer { diagnostics = [] }
        return diagnostics
    }

    /// The skips since the last call, for the debug log.
    mutating func takeSkips() -> [LayoutFixSkip] {
        defer { skips = [] }
        return skips
    }

    /// A plan stopped. Apart from the rule-skip cap of 8: the gate calls this
    /// at most once per plan, and the reason names no word.
    mutating func noteStop(_ reason: StopReason, whileTyping: Bool) {
        skips.append(.stopped(reason))
        diagnostics.append(.stopped(reason, whileTyping: whileTyping))
    }

    /// The source the last mid-word plan handed the word over to, and how
    /// many hand-offs still owe their notice. macOS tells of a change late,
    /// after the word's keys went out again, and each notice reads the
    /// source as it is when it is handled: after two plans (M, then M9) both
    /// read the last one. Those notices are the plans' own, not a switch in
    /// the middle of the word (M9 judges the word on).
    private var handedOff: (source: TypedSource, owed: Int)?
    /// When the last notice became owed.
    private var handedOffSince: TimeInterval = 0
    /// A notice owed this long is taken as lost: the periodic check reads the
    /// source in its place.
    static let noticeOverdue: TimeInterval = 2
    /// When the person's switch, or a key that may be one, left the source
    /// unknown; nil once a notice names it. A key that switches nothing (Fn,
    /// Caps Lock held for its lock, an F-key no shortcut uses) sends none.
    private var unknownSince: TimeInterval?

    /// Rule C9: the language the last finished word in this field ended in,
    /// until a click, an app change, a caret move or an edit of more than a
    /// character.
    private var previousWord: TypedSource?

    /// Rule C10: the word right before, which N10 kept, and the Space that
    /// ended it, until anything but the next word's keys comes between.
    private var keptBefore: KeptWord?

    struct KeptWord {
        let token: LayoutToken
        let space: TypedKey
        let app: String?
        /// Its start was assumed after a click or an app change (D2).
        let startAssumed: Bool
    }

    /// An app change or a click: whatever was half-typed is no longer where
    /// the backspaces would land, and the next word starts fresh, its start
    /// assumed (D12). `startSeen`: a whitespace key or an undo put the caret
    /// right behind a delimiter the tap saw.
    mutating func reset(startSeen: Bool = false) {
        chunk = TypingChunk(anchored: true, startAssumed: !startSeen)
        undo = nil
        previousWord = nil
        keptBefore = nil
        if !startSeen { endStampedLate() }
    }

    /// The tap stopped looking: nothing typed from here on is known.
    mutating func interrupt() {
        previousWord = nil
        keptBefore = nil
        chunk.forget()
        undo = nil
        dropClaim()
        endStampedLate()
    }

    /// Keys stop being read in the source a hand-off landed in once its
    /// notice has come: the live source reads them the same then, and keeps
    /// Caps Lock's capitals. Not between words, where the stamps can still lag
    /// (P5), and not while the notice is owed.
    private mutating func endStampedLate() {
        if handedOff == nil { stampedLate = nil }
    }

    /// The plan of the last claim will not end.
    mutating func dropClaim() {
        claimedChange = nil
        claimedRevert = nil
        midWordClaim = nil
        claimedFix = false
    }

    /// The last claim's plan ended. With output on screen a change becomes
    /// undoable and an undo is told to the layout fix's service. A mid-word
    /// plan says how it ended (`midWord`): the word's keys went out again in
    /// a source, and the chunk now reads them in it, or the word went back
    /// as text, or nothing more went out.
    mutating func planEnded(posted: Bool, now: TimeInterval, midWord result: MidWordResult? = nil) -> [LayoutFixNotice] {
        defer { dropClaim() }
        guard posted, let layoutFix else { return [] }
        if let claim = midWordClaim {
            guard let result, result != .dropped else { return [] }
            if case .keys(let source) = result {
                if source != claim.before {
                    // Owed only while macOS has not named the source yet: its
                    // notice can come before the plan ends, and a source
                    // already there sends none (B1).
                    if liveSource != source {
                        handedOff = (source, (handedOff?.owed ?? 0) + 1)
                        handedOffSince = now
                    }
                    stampedLate = source
                }
                let before = (claim.leading + claim.keys(readIn: claim.before)).map(\.typed).joined()
                chunk.becomeChanged(claim.leading + claim.keys(readIn: source), replacing: before)
                // Changed, not put back as typed: ⌘Z can take it back.
                if claim.reverts == nil, source == claim.target, var change = claimedChange {
                    change.expires = now + layoutFix.config.rules.thresholds.undoWindowSeconds
                    undo = change
                }
            } else {
                // Back as text: its last syllable is closed, the keys no longer say what is there.
                chunk.unanchor()
            }
            if claimedFix, result == .text || result == .keys(claim.target) { changesLanded += 1 }
            return claim.reverts.map { [.reverted($0)] } ?? []
        }
        if claimedFix { changesLanded += 1 }
        if var change = claimedChange {
            change.expires = now + layoutFix.config.rules.thresholds.undoWindowSeconds
            undo = change
        }
        return claimedRevert.map { [.reverted($0)] } ?? []
    }

    /// ⌘Z takes the last change back only while nothing happened since it
    /// (any key or click ends the record), in the same app and in time. Keys
    /// that went where the tap could not see them are the undo plan's
    /// `expect` step's to catch: the field must still show the change.
    private func takesBack(_ raw: RawKey, now: TimeInterval) -> LayoutFixUndo? {
        guard raw.kind == .keyDown, raw.origin == .physical, raw.stroke.isCommandZ, !raw.isRepeat,
              layoutFix != nil, let undo, undo.app == keyTaker, now < undo.expires
        else { return nil }
        return undo
    }

    /// P5 (2026-11-22): the source the last mid-word hand-off landed in, while
    /// macOS may still stamp keys with the old layout's characters.
    private var stampedLate: TypedSource?

    /// The source macOS's last notice named; nil while it is neither of the
    /// two, or from the person's own switch until its notice. After a Command
    /// chord some fields (Spotlight, owner 2026-11-24) get letter keys stamped
    /// with Latin characters while 2-Set types jamo from the same key.
    private var liveSource: TypedSource?

    /// A physical key as the input method types it: in `stampedLate`, else in
    /// `liveSource` (a key macOS already stamps in that source reads the
    /// same). With Caps Lock on, 2-Set types Latin capitals: the stamp stays.
    func readingStamped(_ raw: RawKey) -> RawKey {
        if let landed = stampedLate { return raw.reading(in: landed) }
        guard let live = liveSource, !raw.stroke.capsLock else { return raw }
        return raw.reading(in: live)
    }

    /// `readingStamped`, counting the letter keys it reads against their
    /// stamp: a long run says the cached source and the one typing disagree.
    mutating func readStamped(_ raw: RawKey) -> RawKey {
        let read = readingStamped(raw)
        guard TypedKey(stroke: raw.stroke, isRepeat: raw.isRepeat, typed: raw.characters).keySpaceLetter != nil else {
            return read
        }
        if let change = firstAfterChange {
            firstAfterChange = nil
            let against = read.characters != raw.characters
            // FixDock's own hand-offs come with every change it makes: only
            // the ones whose first letter disagrees with its stamp are told.
            if change == .person || against {
                let basis: TypingDiagnostic.FirstRead.Basis
                if let landed = stampedLate {
                    basis = .handOff(landed)
                } else if let live = liveSource, !raw.stroke.capsLock {
                    basis = .cached(live)
                } else {
                    basis = .stamp
                }
                diagnostics.append(.firstAfterChange(.init(change: change, basis: basis, againstStamp: against)))
            }
        }
        guard read.characters != raw.characters else {
            againstStamp = 0
            return read
        }
        againstStamp += 1
        if againstStamp == Self.againstStampToTell, let cached = stampedLate ?? liveSource {
            diagnostics.append(.readAgainstStamp(cached, keys: againstStamp))
        }
        return read
    }

    /// The periodic check, with the source macOS has now: a cached source
    /// that names another one, or a notice overdue (a hand-off's or the
    /// person's switch's), is read again as a notice would read it. A cache
    /// still waiting for its notice (nil) reads keys as stamped and is left
    /// alone until then: macOS 27 can stamp 2-Set's keys Latin, and they were
    /// read so until the next switch. true: it was read again.
    mutating func recheckSource(_ live: TypedSource?, now: TimeInterval) -> Bool {
        if handedOff != nil {
            guard now - handedOffSince > Self.noticeOverdue else { return false }
        } else if liveSource == nil {
            guard let since = unknownSince, now - since > Self.noticeOverdue else { return false }
        } else {
            guard let cached = liveSource, cached != live else {
                if let cached = liveSource, againstStamp >= Self.againstStampToTell, !toldInLine {
                    toldInLine = true
                    diagnostics.append(.checkedInLine(cached, keys: againstStamp))
                }
                return false
            }
        }
        sourceChanged(noticed: live)
        diagnostics.append(.sourceRechecked)
        return true
    }

    /// A change of source ends a run of keys read against their stamp.
    private mutating func endAgainstStamp() {
        if againstStamp >= Self.againstStampToTell { diagnostics.append(.resynced(afterKeys: againstStamp)) }
        againstStamp = 0
        toldInLine = false
    }

    /// The person switched the source: nothing a plan handed off is owed or
    /// stamped late, and the source is not known until its notice.
    mutating func sourceSwitchedByPerson(now: TimeInterval) {
        endAgainstStamp()
        firstAfterChange = .person
        handedOff = nil
        stampedLate = nil
        liveSource = nil
        unknownSince = now
    }

    /// macOS's notice that the input source changed; `source` is the one it
    /// has now (nil: neither of the two). A notice a mid-word plan's hand-off
    /// still owes is that plan's own; any other is a change.
    mutating func sourceChanged(noticed source: TypedSource?) {
        endAgainstStamp()
        if firstAfterChange == nil { firstAfterChange = .notice }
        liveSource = source
        unknownSince = nil
        if source != stampedLate { stampedLate = nil }
        if let owed = handedOff {
            handedOff = nil
            if source == owed.source {
                if owed.owed > 1 { handedOff = (owed.source, owed.owed - 1) }
                return
            }
        }
        sourceChanged()
    }

    /// The input source changed or may have: the input method settles its
    /// open syllable, so a count of keys no longer says what a backspace
    /// takes, and the rest of the word arrives in another layout.
    mutating func sourceChanged() {
        // Nothing typed since a whitespace key, a click or an app change:
        // nothing is open to settle, and the next key shows its own source.
        // So the word after a hand-off is judged.
        if chunk.anchored || chunk.sinceEdit, chunk.keys.isEmpty { return }
        chunk.unanchor()
    }

    /// `now` matters only to ⌘Z after a change.
    mutating func receive(_ raw: RawKey, secureInput: Bool, now: TimeInterval = 0) -> TapResponse {
        guard let event = TypingEvent(raw, secureInput: secureInput) else { return TapResponse() }
        if let record = secureInput ? nil : takesBack(raw, now: now) {
            if let word = record.word, record.delimiter == nil {
                // In the middle of a word changed while it was typed: it goes
                // back key by key in the source it was typed in, and can be
                // typed on (5.7).
                let undone = LayoutFixPlanner.undoInWord(record, word)
                undo = nil
                midWordClaim = undone.claim
                return TapResponse(plan: undone.plan)
            }
            // The screen ends with the delimiter again: the next word starts there.
            reset(startSeen: true)
            claimedRevert = record.learned
            return TapResponse(plan: LayoutFixPlanner.undo(record))
        }
        let live = undo
        undo = nil
        switch event {
        case .pointer:
            reset()
        case .chord where raw.stroke.isSelectAll:
            // Command-A is an edit within the field, not a move away from
            // it: what is typed next replaces the selection (7.10).
            previousWord = nil
            keptBefore = nil
            chunk.forget()
            chunk.loseStart()
        case .chord where raw.stroke.isCommandSpace:
            // Command-Space edits no field: it opens Spotlight's panel (or
            // switches the source), and what is typed next is judged once
            // that field shows where the word starts, as after Command-A
            // (P01-4). The word before was in another field.
            previousWord = nil
            keptBefore = nil
            chunk.forget()
            chunk.loseStart()
        case .reset, .chord, .caretMove:
            previousWord = nil
            chunk.forget()
        case .delete:
            // C9 keeps the word before past one Backspace (3.3); C10 does not.
            keptBefore = nil
            chunk.removeLast()
        case .deleteMore:
            // More than one character went; how many is not known. The keys
            // typed next are.
            previousWord = nil
            keptBefore = nil
            chunk.removeLast()
            chunk.loseStart()
        case .nonText:
            // A dead key shows a mark and types nothing yet.
            if raw.stroke.option { chunk.unanchor() }
        case .boundary(let key):
            let changedWhileTyping = chunk.midWord == .changed
            // The chunk a tool sees at a boundary is the finished word. One
            // tool acts on it: a snippet trigger that completed here, expanded
            // or not, keeps the layout fix away from the word (rule N11).
            var verdict = snippets?.consider(event, chunk: chunk) ?? .pass
            var skip: LayoutFixSkip?
            let judged = verdict == .pass && layoutFix != nil
            if verdict == .pass, let layoutFix {
                (verdict, claimedChange, skip) = layoutFix.consider(event, chunk: chunk, earlier: .none, frontApp: keyTaker,
                                                                    previous: previousWord)
                // A space after a space, a click or an edit ends no word:
                // nothing to log.
                let noWord = (chunk.anchored || chunk.sinceEdit) && chunk.keys.isEmpty
                if let skip, !noWord, skips.count < 8 { skips.append(skip) }
            }
            // The word ends in the language a change hands off to, or in the
            // source of its last letter; a space after a space keeps the last.
            var finished = previousWord
            if case .claim(let plan) = verdict, case .handOff(let target)? = plan.steps.last {
                finished = target
            } else if let last = chunk.keys.last(where: { $0.keySpaceLetter != nil })?.typed.first {
                finished = HangulTwoSet.isJamo(last) ? .hangul2 : .latin
            } else if !chunk.keys.isEmpty || !(chunk.anchored || chunk.sinceEdit) {
                // A word with no letter, or one the tap lost track of: the
                // language it ended in is not known.
                finished = nil
            }
            // C10: a word that ends in Korean right after a Space-ended word N10 kept.
            if judged, key.typed == " ", finished == .hangul2, let kept = keptBefore, kept.app == keyTaker,
               let layoutFix,
               let found = layoutFix.considerBefore(kept.token, space: kept.space, chunk: chunk, undo: claimedChange,
                                                    delimiter: key, frontApp: keyTaker,
                                                    beforeStartAssumed: kept.startAssumed) {
                verdict = .claim(found.plan)
                claimedChange = found.undo
            }
            let kept: KeptWord?
            if judged, verdict == .pass, skip == .rule(.n10), key.typed == " ", chunk.anchored {
                let token = LayoutToken(chunk.keys)
                kept = token.leading.isEmpty && token.trailing.isEmpty
                    ? KeptWord(token: token, space: key, app: keyTaker, startAssumed: chunk.startAssumed) : nil
            } else {
                kept = nil
            }
            reset(startSeen: true)
            previousWord = finished
            keptBefore = kept
            if case .claim(let plan) = verdict {
                claimedFix = judged
                return TapResponse(plan: plan)
            }
            // A word changed while it was typed stays undoable past its Space
            // (5.7), as a word-end change does.
            if changedWhileTyping, key.typed == " ", var record = live, record.word != nil, record.delimiter == nil,
               let layoutFix {
                record.seal(by: key.stroke, until: now + layoutFix.config.rules.thresholds.undoWindowSeconds)
                undo = record
            }
        case .text(let key):
            // For a text key it includes the key itself.
            chunk.append(key)
            switch snippets?.consider(event, chunk: chunk) ?? .pass {
            case .pass:
                break
            case .passAndForget:
                chunk.forget()
                return TapResponse()
            case .claim(let plan):
                chunk.forget()
                return TapResponse(plan: plan)
            }
            guard let layoutFix else { break }
            // A control character is no key of the word: F13-F16 carry U+0010,
            // and the fast switch's key must never be sent again by an undo.
            let typesText = key.typed.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F }
            // Rule N11 while typing: a trigger may still complete.
            let earlier = { [snippets, chunk] () -> EarlierClaim in
                let token = LayoutToken(chunk.keys).keys
                let mayClaim = snippets?.mayStillClaim(keyed: token.map(\.keyed).joined(),
                                                       typed: token.map(\.typed).joined()) ?? false
                return mayClaim ? .mayStillClaim : .none
            }
            if var record = live, record.word != nil, record.delimiter == nil, chunk.midWord == .changed, typesText {
                // The rest of a word changed while it was typed: ⌘Z takes it
                // back too (5.7).
                record.extend(with: key, until: now + layoutFix.config.rules.thresholds.undoWindowSeconds)
                undo = record
                // M9: the word just made English gets a Korean tail, once.
                // The record stays until the plan ends: a refused hand-off
                // leaves the word as it is, and ⌘Z still takes it back.
                guard layoutFix.config.whileTyping, record.word?.lead == 0, !chunk.tailAsked,
                      let found = layoutFix.considerBoundary(chunk: chunk, earlier: earlier(), frontApp: keyTaker,
                                                             previous: previousWord)
                else { break }
                chunk.markTailAsked()
                midWordClaim = found.claim
                claimedChange = found.undo
                claimedFix = true
                return TapResponse(plan: found.plan)
            } else if layoutFix.config.whileTyping {
                let earlier = earlier()
                if let found = layoutFix.considerWhileTyping(chunk: chunk, earlier: earlier, frontApp: keyTaker)
                    ?? (chunk.midWord == .none
                        ? layoutFix.considerBoundary(chunk: chunk, earlier: earlier, frontApp: keyTaker,
                                                     previous: previousWord) : nil) {
                    chunk.markTried()
                    midWordClaim = found.claim
                    claimedChange = found.undo
                    claimedFix = true
                    return TapResponse(plan: found.plan)
                }
            }
        }
        return TapResponse()
    }
}

// MARK: - The hold

struct PlanID: Hashable { let raw: UInt64 }

struct ClaimedPlan: Equatable {
    let id: PlanID
    let plan: ReplacementPlan
}

/// One thing the executor asks the tap to post as its own output.
enum OutputEvent: Equatable {
    /// A key down and its key up.
    case key(KeyStroke)
    case keyDown(KeyStroke)
    case keyUp(KeyStroke)
    /// Text as one Unicode-string key down and up.
    case text(String)

    /// `text` as Unicode-string events. Keystroke events carry at most ~20
    /// UTF-16 units reliably.
    static func typing(_ text: String) -> [OutputEvent] {
        var events: [OutputEvent] = []
        let units = Array(text.utf16)
        var index = 0
        while index < units.count {
            var end = min(index + 20, units.count)
            // Never split a surrogate pair across chunks: two lone halves in
            // separate events render as replacement characters in some apps.
            if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) {
                end -= 1
            }
            events.append(.text(String(utf16CodeUnits: Array(units[index..<end]), count: end - index)))
            index = end
        }
        return events
    }
}

/// One keyboard event as the tap builds it for an `OutputEvent`: a key code
/// with its flags, or a Unicode string on key code 0 with the flags the
/// event source gives it (nil).
struct PostedKey: Equatable {
    let keyCode: UInt16
    let down: Bool
    let flags: UInt64?
    let text: String?
}

extension OutputEvent {
    /// The events the tap posts for this, in order.
    var posted: [PostedKey] {
        switch self {
        case .key(let stroke):
            return [true, false].map { PostedKey(keyCode: stroke.keyCode, down: $0, flags: stroke.rawFlags, text: nil) }
        case .keyDown(let stroke):
            return [PostedKey(keyCode: stroke.keyCode, down: true, flags: stroke.rawFlags, text: nil)]
        case .keyUp(let stroke):
            return [PostedKey(keyCode: stroke.keyCode, down: false, flags: stroke.rawFlags, text: nil)]
        case .text(let text):
            return [true, false].map { PostedKey(keyCode: 0, down: $0, flags: nil, text: text) }
        }
    }
}

/// What the tap does with events, in order. A ticket names an event the tap
/// kept a copy of when `GateResponse.keep` said so.
enum GateCommand: Equatable {
    case output(OutputEvent)
    /// Send the kept event on as it was.
    case sendOn(Int)
    /// The kept event was replaced by output; forget it.
    case discard(Int)
}

struct GateResponse: Equatable {
    /// false: the current event is swallowed.
    var pass = true
    /// Keep a copy of the current event under this ticket. With `start` it
    /// names the plan's key, which the tap may be keeping already.
    var keep: Int?
    var commands: [GateCommand] = []
    /// A plan for the executor; the current or a kept event is its key.
    var start: ClaimedPlan?
    /// For the layout fix's service, on the main thread.
    var notices: [LayoutFixNotice] = []
}

/// Keeps what the person types in order around a replacement.
///
/// From the key that claims a plan until the plan's last output, every key
/// that arrives is held: swallowed, kept by the tap, and neither judged nor
/// shown to the field. The plan's output and the held keys then leave
/// together, output first, and each held key is judged as it leaves, as if
/// it had been typed then. So nothing typed during a replacement can land
/// before it, and no typing tool sees a key between a claim and its outcome.
///
/// The executor works on the main thread and never posts: it hands its
/// output to `submit` and wakes the tap with a kick, and the tap posts from
/// inside that callback, ahead of everything it has not seen yet.
struct TypingGate {
    private struct Hold {
        let plan: PlanID
        /// Ticket of the key that claimed the plan.
        let swallowed: Int
        let since: TimeInterval
        /// The plan changes a word while it is typed, or puts one back.
        let midWord: MidWordStep?
        /// A word-end change, or its undo. An app switch before it posts
        /// drops it, so the correction does not land in the new app.
        let wordEnd: Bool
        /// One stop per plan, apart from the rule-skip cap.
        var notedStop = false
        var begun = false
        /// Some output has left; the plan can no longer be taken back.
        var posted = false
        var held: [(ticket: Int, raw: RawKey)] = []
        var pending: (events: [OutputEvent], last: Bool, abandoned: Bool, unjudged: Bool, midWord: MidWordResult?)?
        /// The output is out and the input source is being handed over.
        var handingOff = false
        /// Another app came to the front: the mid-word plan posts nothing more.
        var dropped = false
    }

    private(set) var state = TypingState()
    private var hold: Hold?
    private var nextTicket = 0
    private var nextPlan: UInt64 = 0

    /// A stalled main thread must not hold typing: this long to pick a plan
    /// up, this long to finish it.
    static let pickUpLimit: TimeInterval = 1
    static let finishLimit: TimeInterval = 3
    /// More keys than this in one hold means something is wrong.
    static let heldLimit = 64
    /// F13–F20. The fast switch owns one of these keys and must never get
    /// it back from here, late or changed.
    private static let functionKeys: Set<UInt16> = [105, 107, 113, 106, 64, 79, 80, 90]

    var snippets: SnippetConsumer? {
        get { state.snippets }
        set { state.snippets = newValue }
    }

    var layoutFix: LayoutFixConsumer? {
        get { state.layoutFix }
        set { state.layoutFix = newValue }
    }

    var frontApp: String? {
        get { state.frontApp }
        set { state.frontApp = newValue }
    }

    var launcher: String? {
        get { state.launcher }
        set { state.launcher = newValue }
    }

    var isHolding: Bool { hold != nil }

    func isHolding(_ id: PlanID) -> Bool { hold?.plan == id }

    /// An app change. A mid-word plan posts nothing more there (D16): one
    /// that has erased its word leaves it so, one that has not sends its
    /// key on, and the held keys follow in order at the next kick. A
    /// word-end plan that has posted nothing is dropped the same way, so
    /// the correction is not typed into the new app; one that has posted
    /// stays, and the re-read decides. true: the tap must kick.
    @discardableResult
    mutating func reset() -> Bool {
        state.reset()
        guard var current = hold, !current.dropped else { return false }
        if current.midWord != nil {
            current.dropped = true
            current.pending = ([], true, !current.posted, true, .dropped)
            hold = current
            return true
        }
        guard current.wordEnd, !current.posted else { return false }
        current.dropped = true
        current.pending = ([], true, true, true, nil)
        hold = current
        noteStop(.`switch`)
        return true
    }

    /// The layout fix's skips since the last call, for the debug log.
    mutating func takeSkips() -> [LayoutFixSkip] { state.takeSkips() }

    mutating func takeChanges() -> Int { state.takeChanges() }

    mutating func takeDiagnostics() -> [TypingDiagnostic] { state.takeDiagnostics() }

    /// The periodic check of the cached source. Not while a plan holds keys:
    /// its hand-off decides the source they land in.
    @discardableResult
    mutating func recheckSource(_ live: TypedSource?, now: TimeInterval) -> Bool {
        guard hold == nil else { return false }
        return state.recheckSource(live, now: now)
    }

    // MARK: Tap thread

    mutating func receive(_ raw: RawKey, secureInput: Bool, now: TimeInterval) -> GateResponse {
        if raw.kind == .mouseDown {
            // A click moves the caret: the held keys were typed before it.
            let response = GateResponse(commands: letGo())
            // A plan that goes on after the click is not undone: the caret moved.
            state.dropClaim()
            _ = state.receive(raw, secureInput: secureInput)
            return response
        }
        switch raw.origin {
        case .output:
            return GateResponse()
        case .relay:
            // Typing the tools did not get to judge: what they had is stale.
            state.interrupt()
            return GateResponse()
        case .otherOwn:
            // The fast switch's pulse changes the layout the held keys
            // would be read in, so they go first. During a hand-off it is
            // the change they wait for. Quit protection's copy of a
            // command is not: what was typed before it still goes first.
            if hold?.handingOff == true, Self.functionKeys.contains(raw.stroke.keyCode) {
                state.sourceChanged()
                return GateResponse()
            }
            return GateResponse(commands: sourceMayChange(now: now))
        case .physical:
            break
        }
        let raw = state.readStamped(raw)
        if Self.functionKeys.contains(raw.stroke.keyCode), hold == nil {
            // It may be the key that switches the source. Judged as before
            // for snippets; the layout fix lets go of the word.
            let response = judge(raw, ticket: nil, secureInput: secureInput, now: now)
            state.sourceSwitchedByPerson(now: now)
            state.sourceChanged()
            return response
        }
        guard let current = hold else { return judge(raw, ticket: nil, secureInput: secureInput, now: now) }
        if Self.functionKeys.contains(raw.stroke.keyCode) {
            // Never held, and it may be the key that switches the source.
            return GateResponse(commands: sourceMayChange(now: now))
        }
        if raw.stroke.commandOrControl {
            // A command is not typing and must not arrive late, with its
            // modifier long released. What was typed before it goes first.
            return judge(raw, ticket: nil, secureInput: secureInput, now: now, after: sourceMayChange(now: now))
        }
        guard current.held.count < Self.heldLimit else {
            var response = GateResponse(commands: release())
            let judged = judge(raw, ticket: nil, secureInput: secureInput, now: now)
            response.pass = judged.pass
            response.keep = judged.keep
            response.start = judged.start
            return response
        }
        let ticket = takeTicket()
        hold?.held.append((ticket, raw))
        return GateResponse(pass: false, keep: ticket)
    }

    /// Something is about to pass that changes how or where keys land (a
    /// click, a command, a switch of input source): the held keys were
    /// typed before it, so they are sent on ahead of it, unjudged, and a
    /// plan that has posted nothing is given up with its key sent on too.
    private mutating func letGo() -> [GateCommand] {
        guard let current = hold else { return [] }
        if current.posted, !current.dropped, let midWord = current.midWord {
            // The word is erased and its keys have not gone out again: it
            // goes in as the plan meant it, as text, ahead of what let the
            // hold go, and nothing more of the plan follows (D19: the word
            // is still in front of the person). Not once another app is in
            // front (D16).
            hold = nil
            state.dropClaim()
            return [.output(.text(midWord.interrupted)), .discard(current.swallowed)] + current.held.map { .sendOn($0.ticket) }
        }
        var commands: [GateCommand] = []
        if current.posted {
            hold?.held = []
        } else {
            commands.append(.sendOn(current.swallowed))
            hold = nil
            state.dropClaim()
        }
        return commands + current.held.map { .sendOn($0.ticket) }
    }

    /// The input source may be about to change (the fast switch's key or
    /// pulse, Caps Lock, the Globe key) or has changed (the system's
    /// notice). The word being typed is no longer judged; held keys go
    /// ahead of the change.
    mutating func sourceMayChange(now: TimeInterval) -> [GateCommand] {
        state.sourceSwitchedByPerson(now: now)
        state.sourceChanged()
        guard hold != nil else { return [] }
        state.interrupt()
        return letGo()
    }

    /// macOS says the input source has changed: the word being typed is no
    /// longer judged. A hold is left alone; its keys were typed before.
    mutating func sourceDidChange(to source: TypedSource? = nil) {
        state.sourceChanged(noticed: source)
    }

    /// The executor's kick arrived: post what it submitted and, after the
    /// last output, let the held keys go.
    mutating func kick(secureInput: Bool, now: TimeInterval) -> GateResponse {
        var response = GateResponse(pass: false)
        guard var current = hold, let batch = current.pending else { return response }
        if secureInput {
            // Secure input is never read and never corrected. The pending
            // output, a snippet's remainder included, must not land there,
            // and the held keys are not judged into a new plan.
            current.pending = nil
            hold = current
            noteStop(.secure)
            let posted = current.posted
            let swallowed = current.swallowed
            let held = current.held
            hold = nil
            _ = state.planEnded(posted: false, now: now)
            response.commands = [posted ? .discard(swallowed) : .sendOn(swallowed)] + held.map { .sendOn($0.ticket) }
            return response
        }
        current.pending = nil
        response.commands = batch.events.map { .output($0) }
        if !batch.events.isEmpty { current.posted = true }
        guard batch.last else {
            hold = current
            return response
        }
        hold = nil
        response.notices = state.planEnded(posted: current.posted && !batch.abandoned, now: now, midWord: batch.midWord)
        response.commands.append(batch.abandoned ? .sendOn(current.swallowed) : .discard(current.swallowed))
        if case .keys(let source)? = batch.midWord {
            // Keys typed while the source was handed over land in the source
            // the word's keys went out in, and are read as that source types them.
            current.held = current.held.map { ($0.ticket, $0.raw.reading(in: source)) }
        }
        if batch.unjudged {
            // A hand-off's pulse went out: their characters were read in the
            // source before it. They go on as typed and the word they start
            // is not judged.
            if !current.held.isEmpty { state.interrupt() }
            response.commands += current.held.map { .sendOn($0.ticket) }
            return response
        }
        var rest = current.held[...]
        while let next = rest.popFirst() {
            let judged = judge(next.raw, ticket: next.ticket, secureInput: secureInput, now: now)
            if let start = judged.start {
                // A held key completed another trigger: the keys behind it wait for that plan.
                hold?.held = Array(rest)
                response.keep = judged.keep
                response.start = start
                break
            }
            response.commands.append(.sendOn(next.ticket))
        }
        return response
    }

    /// Whether the main thread has let a plan sit too long.
    func expired(now: TimeInterval) -> Bool {
        guard let hold else { return false }
        return now - hold.since > (hold.begun ? Self.finishLimit : Self.pickUpLimit)
    }

    /// Ends a hold without the executor: the watchdog, a disabled tap, a
    /// stop. The keys are sent on unjudged, the plan's own key too unless
    /// its output is already out. What was half-typed is forgotten.
    mutating func release() -> [GateCommand] {
        state.interrupt()
        guard let current = hold else { return [] }
        hold = nil
        if current.posted, !current.dropped, let midWord = current.midWord {
            // An erased word goes in as text, as when a click lets go.
            return [.output(.text(midWord.interrupted)), .discard(current.swallowed)] + current.held.map { .sendOn($0.ticket) }
        }
        return [current.posted ? .discard(current.swallowed) : .sendOn(current.swallowed)]
            + current.held.map { .sendOn($0.ticket) }
    }

    // MARK: Main thread

    /// The executor picked the plan up. false: the hold is gone, do nothing.
    mutating func begin(_ id: PlanID) -> Bool {
        guard hold?.plan == id else { return false }
        hold?.begun = true
        return true
    }

    /// The plan's output is out and the input source is being handed over
    /// (D14): until the plan ends, the fast switch's pulse and key pass
    /// without letting the held keys go, so they land in the new source.
    /// false: the hold is gone.
    mutating func handingOff(_ id: PlanID) -> Bool {
        guard hold?.plan == id, hold?.dropped == false else { return false }
        hold?.handingOff = true
        return true
    }

    /// Output for the tap to post at the next kick. `last` ends the plan;
    /// `abandoned` (with no output) sends its key on instead; `unjudged`
    /// sends the held keys on without asking the tools; `midWord` says how a
    /// mid-word plan ended. false: the hold is gone or dropped, post no kick.
    mutating func submit(_ id: PlanID, _ events: [OutputEvent], last: Bool, abandoned: Bool = false,
                         unjudged: Bool = false, midWord: MidWordResult? = nil) -> Bool {
        guard hold?.plan == id, hold?.dropped == false else { return false }
        let earlier = hold?.pending?.events ?? []
        hold?.pending = (earlier + events, last, abandoned, unjudged, midWord)
        return true
    }

    /// The erase went out, or must not, and the replacement must not follow.
    /// The last batch discards the swallowed key: sending it on would put the
    /// delimiter in whichever app is in front. Held keys go on unjudged.
    /// Ending with nothing posted keeps ⌘Z from taking back a change that
    /// did not land. false: no hold, or it was already dropped.
    mutating func stopRemainder(_ id: PlanID, _ reason: StopReason) -> Bool {
        guard var current = hold, current.plan == id, !current.dropped else { return false }
        current.pending = ([], true, false, true, nil)
        current.posted = false
        current.dropped = true
        hold = current
        noteStop(reason)
        return true
    }

    // MARK: Private

    private mutating func takeTicket() -> Int {
        nextTicket += 1
        return nextTicket
    }

    /// One key through the typing tools. A claim starts a hold; `ticket` is
    /// the key's own when the tap already keeps it.
    private mutating func judge(_ raw: RawKey, ticket: Int?, secureInput: Bool, now: TimeInterval,
                                after commands: [GateCommand] = []) -> GateResponse {
        guard let plan = state.receive(raw, secureInput: secureInput, now: now).plan else {
            return GateResponse(commands: commands)
        }
        let swallowed = ticket ?? takeTicket()
        nextPlan += 1
        let id = PlanID(raw: nextPlan)
        hold = Hold(plan: id, swallowed: swallowed, since: now, midWord: plan.midWord, wordEnd: Self.isWordEnd(plan))
        return GateResponse(pass: false, keep: swallowed, commands: commands, start: ClaimedPlan(id: id, plan: plan))
    }

    /// A word-end change, including its undo, so an app switch does not send
    /// ⌘Z to the new app. A snippet is not one. A mid-word plan uses the
    /// existing drop, not this.
    private static func isWordEnd(_ plan: ReplacementPlan) -> Bool {
        if plan.midWord != nil { return false }
        if case .snippet? = plan.steps.first { return false }
        return plan.steps.contains { step in
            if case .expect = step { return true }
            if case .expectWordStart = step { return true }
            return false
        }
    }

    /// At most one stop per plan. The rule-skip cap does not apply.
    private mutating func noteStop(_ reason: StopReason) {
        guard var current = hold, !current.notedStop else { return }
        current.notedStop = true
        hold = current
        state.noteStop(reason, whileTyping: current.midWord != nil)
    }
}
