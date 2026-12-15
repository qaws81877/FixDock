// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

/// One text snippet: typing the trigger inserts the replacement. Stored as
/// JSON in defaults; ids and raw values are persisted, so keep them stable.
/// `folder` and `showsInLibrary` belong to upstream's snippet library, which
/// FixDock does not have yet; they are kept so stored snippets round-trip.
struct TextSnippet: Codable, Identifiable, Equatable {
    /// When the replacement fires relative to the trigger.
    enum Expansion: String, Codable, CaseIterable {
        /// The moment the last trigger character is typed.
        case immediate
        /// Only when space, Tab or Return follows the trigger (the delimiter
        /// itself is kept, typed after the replacement).
        case afterDelimiter
    }

    var id = UUID()
    var name = ""
    var trigger = ""
    var replacement = ""
    var expansion = Expansion.afterDelimiter
    var enabled = true
    var ignoresCase = false
    /// Plain folder name for the library; empty means no folder. Folders are
    /// derived from the snippets themselves, so there is no folder entity to
    /// migrate or orphan.
    var folder = ""
    var showsInLibrary = true

    enum CodingKeys: String, CodingKey {
        case id, name, trigger, replacement, expansion, enabled, ignoresCase, folder, showsInLibrary
    }
}

extension TextSnippet {
    /// Snippets stored before an option existed have no key for it; each one
    /// falls back to the behavior of its day (exact matching, no folder,
    /// visible in the library).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        trigger = try container.decode(String.self, forKey: .trigger)
        replacement = try container.decode(String.self, forKey: .replacement)
        expansion = try container.decode(Expansion.self, forKey: .expansion)
        enabled = try container.decode(Bool.self, forKey: .enabled)
        ignoresCase = try container.decodeIfPresent(Bool.self, forKey: .ignoresCase) ?? false
        folder = try container.decodeIfPresent(String.self, forKey: .folder) ?? ""
        showsInLibrary = try container.decodeIfPresent(Bool.self, forKey: .showsInLibrary) ?? true
    }
}

/// The Korean 2-Set input method, as far as text snippets need it. While it
/// is the input source a key event carries the jamo it types, not the Latin
/// letter of the key, so triggers are matched on `latinKey`. Its backspace
/// removes one key from the syllable still being composed (a double
/// consonant starting it in two steps) and a whole character before that,
/// which `backspaces(erasing:)` counts.
enum HangulTwoSet {
    private static let keys: [Character: Character] = [
        "ㅂ": "q", "ㅃ": "q", "ㅈ": "w", "ㅉ": "w", "ㄷ": "e", "ㄸ": "e", "ㄱ": "r", "ㄲ": "r",
        "ㅅ": "t", "ㅆ": "t", "ㅛ": "y", "ㅕ": "u", "ㅑ": "i", "ㅐ": "o", "ㅒ": "o",
        "ㅔ": "p", "ㅖ": "p", "ㅁ": "a", "ㄴ": "s", "ㅇ": "d", "ㄹ": "f", "ㅎ": "g",
        "ㅗ": "h", "ㅓ": "j", "ㅏ": "k", "ㅣ": "l", "ㅋ": "z", "ㅌ": "x", "ㅊ": "c",
        "ㅍ": "v", "ㅠ": "b", "ㅜ": "n", "ㅡ": "m",
    ]
    private static let vowels: Set<Character> = ["ㅏ", "ㅐ", "ㅑ", "ㅒ", "ㅓ", "ㅔ", "ㅕ", "ㅖ", "ㅗ", "ㅛ", "ㅜ", "ㅠ", "ㅡ", "ㅣ"]
    private static let neverFinal: Set<Character> = ["ㄸ", "ㅃ", "ㅉ"]
    private static let compoundVowels: Set<String> = ["ㅗㅏ", "ㅗㅐ", "ㅗㅣ", "ㅜㅓ", "ㅜㅔ", "ㅜㅣ", "ㅡㅣ"]
    private static let compoundFinals: Set<String> = ["ㄱㅅ", "ㄴㅈ", "ㄴㅎ", "ㄹㄱ", "ㄹㅁ", "ㄹㅂ", "ㄹㅅ", "ㄹㅌ", "ㄹㅍ", "ㄹㅎ", "ㅂㅅ"]

    static func isJamo(_ character: Character) -> Bool { keys[character] != nil }

    /// The text the trigger keys stand for: each jamo becomes its key's
    /// letter, capital when Shift was held; anything else stays as typed.
    static func latinKeys(_ typed: String, shifted: Bool) -> String {
        String(typed.map { character in
            guard let key = keys[character] else { return character }
            return shifted ? Character(key.uppercased()) : key
        })
    }

    /// Backspaces that erase `typed`, which the field shows as the input
    /// method composed it, starting from a committed boundary.
    static func backspaces<S: Sequence>(erasing typed: S) -> Int where S.Element == Character {
        var composer = Composer()
        for character in typed { composer.type(character) }
        return composer.committed + composer.composing
    }

    /// How many characters at the end of `shown` (text as the field shows
    /// it, composed) `count` backspaces erase, counted as `backspaces`
    /// counts from a committed boundary; nil when no end of it takes exactly
    /// that many. Where backspaces cannot be trusted (Spotlight's panel),
    /// those characters are selected instead.
    static func charactersErased(by count: Int, from shown: String) -> Int? {
        guard count > 0, !shown.isEmpty else { return nil }
        return (1...shown.count).first { backspaces(erasing: typedJamo(String(shown.suffix($0)))) == count }
    }

    /// Whether `next`, typed after `context`, joins the syllable the input
    /// method is still composing from `context` (or takes its last
    /// consonant), rather than starting a new character.
    static func joins<S: Sequence>(_ next: Character, after context: S) -> Bool where S.Element == Character {
        var composer = Composer()
        for character in context { composer.type(character) }
        return composer.type(next)
    }

    /// 2-Set composition, counting what a backspace takes: a whole committed
    /// character, or one key of the syllable still being composed. A double
    /// consonant that starts that syllable takes two: the input method leaves
    /// its single consonant first (measured 2026-11-15: Shift-T then Backspace
    /// shows ㅅ, so "The" typed in 2-Set became "ㅅThe").
    private struct Composer {
        private static let doubleInitials: Set<Character> = ["ㄲ", "ㄸ", "ㅃ", "ㅆ", "ㅉ"]
        private(set) var committed = 0
        private var initial: Character?
        private var vowel: [Character] = []
        private var final: [Character] = []

        var composing: Int {
            (initial.map { Self.doubleInitials.contains($0) ? 2 : 1 } ?? 0) + vowel.count + final.count
        }

        private mutating func commit() {
            if initial != nil || !vowel.isEmpty { committed += 1 }
            initial = nil
            vowel = []
            final = []
        }

        /// Answers whether the character joined the syllable being composed.
        @discardableResult
        mutating func type(_ character: Character) -> Bool {
            guard isJamo(character) else {
                commit()
                committed += 1
                return false
            }
            if vowels.contains(character) {
                if let moved = final.last {
                    // A vowel takes the last final consonant as its initial.
                    final.removeLast()
                    commit()
                    initial = moved
                    vowel = [character]
                    return true
                } else if vowel.count == 1, compoundVowels.contains(String(vowel + [character])) {
                    vowel.append(character)
                    return true
                } else if vowel.isEmpty, initial != nil {
                    vowel = [character]
                    return true
                }
                commit()
                vowel = [character]
                return false
            }
            if initial != nil, !vowel.isEmpty, final.isEmpty, !neverFinal.contains(character) {
                final = [character]
                return true
            } else if final.count == 1, compoundFinals.contains(String(final + [character])) {
                final.append(character)
                return true
            }
            commit()
            initial = character
            return false
        }
    }

    private static let initials = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    private static let medials = ["ㅏ", "ㅐ", "ㅑ", "ㅒ", "ㅓ", "ㅔ", "ㅕ", "ㅖ", "ㅗ", "ㅗㅏ", "ㅗㅐ", "ㅗㅣ", "ㅛ", "ㅜ",
                                  "ㅜㅓ", "ㅜㅔ", "ㅜㅣ", "ㅠ", "ㅡ", "ㅡㅣ", "ㅣ"]
    private static let finals = ["", "ㄱ", "ㄲ", "ㄱㅅ", "ㄴ", "ㄴㅈ", "ㄴㅎ", "ㄷ", "ㄹ", "ㄹㄱ", "ㄹㅁ", "ㄹㅂ", "ㄹㅅ",
                                 "ㄹㅌ", "ㄹㅍ", "ㄹㅎ", "ㅁ", "ㅂ", "ㅂㅅ", "ㅅ", "ㅆ", "ㅇ", "ㅈ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"]
    /// Compound jamo as their keys; the rest of the letters are keys already.
    private static let compoundJamo: [Character: String] = [
        "ㅘ": "ㅗㅏ", "ㅙ": "ㅗㅐ", "ㅚ": "ㅗㅣ", "ㅝ": "ㅜㅓ", "ㅞ": "ㅜㅔ", "ㅟ": "ㅜㅣ", "ㅢ": "ㅡㅣ",
        "ㄳ": "ㄱㅅ", "ㄵ": "ㄴㅈ", "ㄶ": "ㄴㅎ", "ㄺ": "ㄹㄱ", "ㄻ": "ㄹㅁ", "ㄼ": "ㄹㅂ", "ㄽ": "ㄹㅅ",
        "ㄾ": "ㄹㅌ", "ㄿ": "ㄹㅍ", "ㅀ": "ㄹㅎ", "ㅄ": "ㅂㅅ",
    ]

    /// `text` as the 2-Set keys type it, one jamo per key, the way key events
    /// carry it: "한" is "ㅎㅏㄴ", "ㅘ" is "ㅗㅏ". Anything else stays.
    static func typedJamo(_ text: String) -> String {
        var result = ""
        for character in text.precomposedStringWithCanonicalMapping {
            if let compound = compoundJamo[character] {
                result += compound
                continue
            }
            guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1,
                  (0xAC00...0xD7A3).contains(scalar.value) else {
                result.append(character)
                continue
            }
            let index = Int(scalar.value - 0xAC00)
            result.append(initials[index / 588])
            result += medials[(index % 588) / 28]
            result += finals[index % 28]
        }
        return result
    }

    // MARK: Text typed on the wrong layout

    /// Jamo that need Shift, as the capital they sit on.
    private static let shiftedKeys: [Character: Character] = [
        "ㅃ": "Q", "ㅉ": "W", "ㄸ": "E", "ㄲ": "R", "ㅆ": "T", "ㅒ": "O", "ㅖ": "P",
    ]
    /// The jamo each letter types. A capital with no jamo of its own types
    /// the plain one, as the input method does.
    private static let jamoForLetter: [Character: Character] = {
        var table: [Character: Character] = [:]
        for (jamo, key) in keys {
            table[shiftedKeys[jamo] ?? key] = jamo
        }
        for (key, jamo) in table where key.isLowercase {
            let capital = Character(key.uppercased())
            if table[capital] == nil { table[capital] = jamo }
        }
        return table
    }()
    private static let compoundForKeys: [String: Character] =
        Dictionary(uniqueKeysWithValues: compoundJamo.map { ($1, $0) })

    /// `text` as the same keys type it on the other layout. Text with Hangul
    /// in it becomes the letters under those keys ("ㅗ디ㅣㅐ" is "hello");
    /// anything else is composed as 2-Set types it ("dkssud" is "안녕").
    /// Characters with no key on the other layout stay.
    static func swappedLayout(_ text: String) -> String {
        let jamo = typedJamo(text)
        if jamo.contains(where: isJamo) {
            return String(jamo.map { shiftedKeys[$0] ?? keys[$0] ?? $0 })
        }
        return composed(text.map { jamoForLetter[$0] ?? $0 })
    }

    /// How many characters `typed` (one key's character each) shows once
    /// 2-Set has joined its jamo.
    static func composedLength(_ typed: Substring) -> Int {
        composed(Array(typed)).count
    }

    /// Jamo joined into syllables by the 2-Set rules `Composer` counts with.
    private static func composed(_ characters: [Character]) -> String {
        var result = ""
        var initial: Character?
        var vowel = ""
        var final = ""

        func commit() {
            defer {
                initial = nil
                vowel = ""
                final = ""
            }
            let loneVowel = compoundForKeys[vowel].map(String.init) ?? vowel
            guard let lead = initial else {
                result += loneVowel
                return
            }
            guard let leadIndex = initials.firstIndex(of: lead),
                  let vowelIndex = medials.firstIndex(of: vowel),
                  let finalIndex = finals.firstIndex(of: final),
                  let scalar = Unicode.Scalar(UInt32(0xAC00 + leadIndex * 588 + vowelIndex * 28 + finalIndex)) else {
                result.append(lead)
                result += loneVowel
                return
            }
            result.append(Character(scalar))
        }

        for character in characters {
            guard isJamo(character) else {
                commit()
                result.append(character)
                continue
            }
            if vowels.contains(character) {
                if let moved = final.last {
                    // A vowel takes the last final consonant as its initial.
                    final.removeLast()
                    commit()
                    initial = moved
                    vowel = String(character)
                } else if vowel.count == 1, compoundVowels.contains(vowel + String(character)) {
                    vowel.append(character)
                } else if vowel.isEmpty {
                    vowel = String(character)
                } else {
                    commit()
                    vowel = String(character)
                }
            } else if initial != nil, !vowel.isEmpty, final.isEmpty, !neverFinal.contains(character) {
                final = String(character)
            } else if final.count == 1, compoundFinals.contains(final + String(character)) {
                final.append(character)
            } else {
                commit()
                initial = character
            }
        }
        commit()
        return result
    }
}

/// The pure half of the snippets engine: buffer bookkeeping, trigger
/// matching and variable expansion, all deterministic and injectable so the
/// harness can pin the behavior down.
enum TextSnippetSupport {
    /// Keystrokes the buffer remembers; longer triggers cannot match.
    static let bufferLimit = 64
    static let maxTriggerLength = 40

    /// Characters that fire an afterDelimiter snippet.
    static let delimiters: Set<Character> = [" ", "\t", "\r", "\n"]

    /// Triggers cannot contain whitespace (the buffer resets on it) and stay
    /// within a sane length.
    static func sanitizedTrigger(_ raw: String) -> String {
        String(raw.filter { !$0.isWhitespace }.prefix(maxTriggerLength))
    }

    /// The shortest trigger the editor saves.
    static let minTriggerLength = 2

    /// Whether two snippets answer to the same typing: the same trigger, or
    /// the same apart from capitals when either ignores them. The editor
    /// refuses such a trigger, and an import brings such a snippet in off.
    static func triggersConflict(_ lhs: TextSnippet, _ rhs: TextSnippet) -> Bool {
        if lhs.ignoresCase || rhs.ignoresCase {
            return lhs.trigger.compare(rhs.trigger, options: .caseInsensitive) == .orderedSame
        }
        return lhs.trigger == rhs.trigger
    }

    /// The typing buffer after one insertion. Anything beyond the limit
    /// slides off the front; the buffer only ever needs to hold the longest
    /// possible trigger.
    static func bufferAppending(_ buffer: String, typed: String) -> String {
        let next = buffer + typed
        return String(next.suffix(bufferLimit))
    }

    /// The snippet whose trigger the buffer just completed for the given
    /// expansion mode. The longest trigger wins, so ";email2" beats ";email"
    /// the way the user expects.
    static func match(buffer: String,
                      expansion: TextSnippet.Expansion,
                      snippets: [TextSnippet]) -> TextSnippet? {
        var best: TextSnippet?
        for snippet in snippets where snippet.enabled
            && snippet.expansion == expansion
            && !snippet.trigger.isEmpty
            && completes(buffer, trigger: snippet.trigger, ignoresCase: snippet.ignoresCase) {
            if let current = best, current.trigger.count >= snippet.trigger.count { continue }
            best = snippet
        }
        return best
    }

    /// Whether the buffer just finished typing the trigger. The insensitive
    /// path compares exactly `trigger.count` characters, so the deletes the
    /// expansion posts always erase precisely what the user typed.
    static func completes(_ buffer: String, trigger: String, ignoresCase: Bool) -> Bool {
        guard ignoresCase else { return buffer.hasSuffix(trigger) }
        guard buffer.count >= trigger.count else { return false }
        return String(buffer.suffix(trigger.count))
            .compare(trigger, options: .caseInsensitive) == .orderedSame
    }

    /// The part of `trigger` the expansion's backspaces clear, as it was
    /// typed: the end of `buffer` that completed it, less `swallowed`, the key
    /// that completed an immediate trigger and never reached the field. The
    /// stored trigger can differ in case, or in Unicode normalization when it
    /// was pasted in, and so in UTF-16 length.
    static func typedTrigger(_ trigger: String, buffer: String, swallowed: String = "") -> String {
        String(buffer.suffix(trigger.count).dropLast(swallowed.count))
    }

    /// How the expansion clears a trigger from the field.
    enum TriggerErase: Equatable {
        /// One backspace per character, as typed.
        case asTyped
        /// Typed in Korean: the input method composed the keys into syllables.
        case backspaces(Int)
        /// Typed in Korean right after other jamo, which the input method may
        /// have joined with the trigger's first key: the count is unknowable.
        case unsafe
    }

    /// `screen` is the typing buffer as the field received it, character for
    /// character with the Latin buffer the triggers are matched against.
    /// `swallowedCount` keys at its end never reached the field.
    static func triggerErase(screen: String, triggerCount: Int, swallowedCount: Int) -> TriggerErase {
        let shown = Array(screen.suffix(triggerCount))
        guard shown.contains(where: HangulTwoSet.isJamo) else { return .asTyped }
        if let first = shown.first, HangulTwoSet.joins(first, after: screen.dropLast(triggerCount)) {
            return .unsafe
        }
        return .backspaces(HangulTwoSet.backspaces(erasing: shown.dropLast(swallowedCount)))
    }

    /// The snippet `buffer` just completed, with the backspaces that clear
    /// its trigger and the text they clear, both decided by `swallowed` in
    /// one place: the key that completed an immediate trigger, or "" after a
    /// delimiter, which never enters the buffer.
    static func expansionMatch(buffer: String,
                               expansion: TextSnippet.Expansion,
                               snippets: [TextSnippet],
                               swallowed: String)
        -> (snippet: TextSnippet, deleteCount: Int, typedTrigger: String)? {
        guard let snippet = match(buffer: buffer, expansion: expansion, snippets: snippets) else { return nil }
        return (snippet,
                max(0, snippet.trigger.count - swallowed.count),
                typedTrigger(snippet.trigger, buffer: buffer, swallowed: swallowed))
    }

    /// The snippets whose trigger holds Hangul, each trigger spelled the way
    /// key events carry it (`HangulTwoSet.typedJamo`), to be matched against
    /// what the field received rather than against the keys.
    static func typedHangulTriggers(_ snippets: [TextSnippet]) -> [TextSnippet] {
        snippets.compactMap { snippet in
            let typed = HangulTwoSet.typedJamo(snippet.trigger)
            guard typed.contains(where: HangulTwoSet.isJamo) else { return nil }
            var copy = snippet
            copy.trigger = typed
            return copy
        }
    }

    /// The snippet the last key completed, with the backspaces that clear its
    /// trigger and the text they clear; nil lets the keys through.
    /// `completed` says a trigger was typed at all, even one whose backspaces
    /// cannot be known, so the caller starts both buffers over.
    /// `buffer` holds the keys as Latin letters, which Latin triggers match
    /// in either input source. `screen` holds what the field received, jamo
    /// in Korean, which `typedTriggers` (from `typedHangulTriggers`) match.
    /// The two buffers run character for character. The longer trigger wins;
    /// a tie goes to the keys. `swallowed` is the completing key as each
    /// buffer holds it, empty after a delimiter.
    static func keyedMatch(buffer: String,
                           screen: String,
                           expansion: TextSnippet.Expansion,
                           snippets: [TextSnippet],
                           typedTriggers: [TextSnippet],
                           swallowed: String,
                           swallowedAsTyped: String)
        -> (match: (snippet: TextSnippet, deleteCount: Int, typedTrigger: String)?, completed: Bool) {
        let keyed = expansionMatch(buffer: buffer, expansion: expansion,
                                   snippets: snippets, swallowed: swallowed)
        let typed = expansionMatch(buffer: screen, expansion: expansion,
                                   snippets: typedTriggers, swallowed: swallowedAsTyped)
        let best: (snippet: TextSnippet, deleteCount: Int, typedTrigger: String)?
        if let keyed, let typed {
            best = typed.snippet.trigger.count > keyed.snippet.trigger.count ? typed : keyed
        } else {
            best = keyed ?? typed
        }
        guard let best else { return (nil, false) }
        // A trigger typed in Korean is cleared by the composed count and never
        // checked against a completion selection: its text is not what the
        // field shows.
        switch triggerErase(screen: screen,
                            triggerCount: best.snippet.trigger.count,
                            swallowedCount: swallowedAsTyped.count) {
        case .asTyped: return (best, true)
        case .backspaces(let count): return ((best.snippet, count, ""), true)
        case .unsafe: return (nil, true)
        }
    }

    /// The one variable whose value comes from somewhere that can hang: the
    /// general pasteboard may hold content an app renders only on demand, and
    /// an app that stops answering never answers. Both expansion paths ask
    /// this first, so a replacement without the variable pays nothing.
    static func needsClipboard(_ replacement: String) -> Bool {
        replacement.contains("{{clipboard}}")
    }

    static func requiresPaste(_ text: String) -> Bool {
        text.contains(where: \.isNewline)
    }

    static func pastePayload(text: String, trailingText: String) -> String {
        text + trailingText.replacingOccurrences(of: "\r", with: "\n")
    }

    /// The backspaces that clear the `deleteCount` characters of a trigger,
    /// `typed`, from the focused text. A field that completes as you type
    /// shows the rest selected after the caret: a browser's address bar turns
    /// "gitgra" into "gitgra[ph]". The first backspace then removes only that
    /// selection, so it takes one more, or the trigger keeps its first
    /// character (issue #1377). Only a selection that starts after the
    /// trigger and runs to the end of the text counts, measured in the UTF-16
    /// units Accessibility counts in. A selection elsewhere is not where the
    /// backspaces land: a terminal can keep one in its scrollback while you
    /// type at the prompt.
    ///
    /// Such a selection is then checked against `textBefore`, the field's
    /// text in the range right before it, which has to be the typed trigger:
    /// keys can go to a launcher's panel that never activates its app, while
    /// the field asked belongs to the app behind it. Compared without case,
    /// since a field can capitalize what was typed. A field that does not say,
    /// or does not answer in time, keeps the plain count: the extra backspace
    /// would otherwise go out unchecked exactly when an app is slow. Without
    /// `typed` there is nothing to check, so no selection counts.
    static func triggerDeleteCount(_ deleteCount: Int,
                                   typed: String,
                                   focusedSelection: (range: NSRange, textLength: Int)?,
                                   textBefore: (NSRange) -> String?) -> Int {
        guard deleteCount > 0, !typed.isEmpty, let focusedSelection else { return deleteCount }
        let range = focusedSelection.range
        let typedLength = typed.utf16.count
        guard range.length > 0,
              range.location >= typedLength,
              NSMaxRange(range) == focusedSelection.textLength
        else { return deleteCount }
        guard let before = textBefore(NSRange(location: range.location - typedLength, length: typedLength))
        else { return deleteCount }
        return before.compare(typed, options: .caseInsensitive) == .orderedSame ? deleteCount + 1 : deleteCount
    }

    /// Where the caret goes once the text is in. Only the first one counts;
    /// any later ones are dropped.
    static let cursorMarker = "{{cursor}}"

    /// The replacement as it goes in: its variables filled in and the cursor
    /// marker taken out.
    static func expand(_ replacement: String,
                       date: Date,
                       clipboard: String?,
                       locale: Locale = .current) -> String {
        expansion(replacement, date: date, clipboard: clipboard, locale: locale).text
    }

    /// The replacement as it goes in, and `caretSteps`: how many characters
    /// of it follow the cursor marker, the left-arrow presses that put the
    /// caret there afterwards (0 without a marker). The text on each side of
    /// the marker is filled in on its own, so a value that holds the marker's
    /// spelling (copied text) never moves the caret.
    static func expansion(_ replacement: String,
                          date: Date,
                          clipboard: String?,
                          locale: Locale = .current) -> (text: String, caretSteps: Int) {
        guard let marker = replacement.range(of: cursorMarker) else {
            return (filled(replacement, date: date, clipboard: clipboard, locale: locale), 0)
        }
        let head = filled(String(replacement[..<marker.lowerBound]), date: date, clipboard: clipboard, locale: locale)
        let tail = filled(replacement[marker.upperBound...].replacingOccurrences(of: cursorMarker, with: ""),
                          date: date, clipboard: clipboard, locale: locale)
        return (head + tail, tail.count)
    }

    /// Left arrow, `kVK_LeftArrow`.
    private static let leftArrowKeyCode: UInt16 = 0x7B

    /// The left-arrow presses that take the caret back over `caretSteps`
    /// characters, as the executor's own output after the text. Plain
    /// arrows: a Shift still held would select instead. Empty for a snippet
    /// without the marker, so its output is what it always was.
    static func caretReturn(_ caretSteps: Int) -> [OutputEvent] {
        Array(repeating: .key(KeyStroke(keyCode: leftArrowKeyCode, rawFlags: 0)), count: max(0, caretSteps))
    }

    /// What the typed path posts after its erase: the text, the delimiter
    /// that completed the trigger, then the caret's way back.
    static func typedOutput(_ text: String, trailing: KeyStroke?, caretSteps: Int) -> [OutputEvent] {
        var events = OutputEvent.typing(text)
        if let trailing { events.append(.key(trailing)) }
        return events + caretReturn(caretSteps)
    }

    /// Whether the snippet puts the caret somewhere in its text. The
    /// delimiter that completed it is then not typed after the text: the
    /// person goes on typing at the marker.
    static func placesCursor(_ replacement: String) -> Bool {
        replacement.contains(cursorMarker)
    }

    /// Replaces the dynamic variables. Unknown {{tags}} pass through
    /// untouched, so a typo stays visible instead of vanishing silently.
    private static func filled(_ replacement: String,
                               date: Date,
                               clipboard: String?,
                               locale: Locale) -> String {
        guard replacement.contains("{{") else { return replacement }
        let dateFormatter = DateFormatter()
        dateFormatter.locale = locale
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .none
        let timeFormatter = DateFormatter()
        timeFormatter.locale = locale
        timeFormatter.dateStyle = .none
        timeFormatter.timeStyle = .short
        let dateText = dateFormatter.string(from: date)
        let timeText = timeFormatter.string(from: date)
        var expanded = replacement
            .replacingOccurrences(of: "{{date}}", with: dateText)
            .replacingOccurrences(of: "{{time}}", with: timeText)
            .replacingOccurrences(of: "{{datetime}}", with: "\(dateText) \(timeText)")
        for (token, pattern) in koreanTokens where expanded.contains(token) {
            expanded = expanded.replacingOccurrences(of: token,
                                                     with: koreanFormatter(pattern).string(from: date))
        }
        // The clipboard goes in last so pasted text is never re-expanded.
        return expandingFormattedDates(expanded, date: date, locale: locale)
            .replacingOccurrences(of: "{{clipboard}}", with: clipboard ?? "")
    }

    /// The Korean date variables, spelled in Korean whatever the Mac's
    /// language: {{date-ko}} is "2026년 12월 15일", {{weekday-ko}} is "화요일".
    /// {{date-ko:pattern}} takes a pattern like {{date:pattern}}, so
    /// {{date-ko:M월 d일 (E)}} is "12월 15일 (화)".
    private static let koreanTokens = [("{{date-ko}}", "y년 M월 d일"), ("{{weekday-ko}}", "EEEE")]
    private static let koreanPatternPrefix = "{{date-ko:"

    private static func koreanFormatter(_ pattern: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = pattern
        return formatter
    }

    /// The date variables also take an explicit pattern after a colon, in the
    /// system's own date-format language: {{date:yyyy-MM-dd}}, and the same
    /// for time and datetime so every spelling works. The pattern keeps the
    /// user's locale, so month and weekday names come out in their language.
    /// A variant with an explicit IANA identifier after the kind,
    /// {{date-tz(America/New_York):yyyy-MM-dd}}, overrides the device's
    /// current time zone for that one token.
    private static let formattedDateKinds = ["date", "time", "datetime"]

    /// Configures a DateFormatter's pattern and timezone override, so a single
    /// place decides how these two properties map from pattern and identifier.
    private static func configure(_ formatter: DateFormatter,
                                  pattern: String,
                                  timeZoneIdentifier: String?) {
        formatter.dateFormat = pattern
        formatter.timeZone = timeZoneIdentifier.flatMap { TimeZone(identifier: $0) }
    }

    private static func expandingFormattedDates(_ text: String,
                                                date: Date,
                                                locale: Locale) -> String {
        guard formattedDateKinds.contains(where: { text.contains("{{\($0)") }) else { return text }
        let formatter = DateFormatter()
        formatter.locale = locale
        var result = ""
        var rest = Substring(text)
        while let start = rest.range(of: "{{") {
            result += rest[..<start.lowerBound]
            let tail = rest[start.lowerBound...]
            guard let close = tail.range(of: "}}") else {
                result += "{{"
                rest = rest[start.upperBound...]
                continue
            }
            let tag = tail[..<close.lowerBound]
            if tag.hasPrefix(koreanPatternPrefix), tag.count > koreanPatternPrefix.count {
                result += koreanFormatter(String(tag.dropFirst(koreanPatternPrefix.count))).string(from: date)
                rest = rest[close.upperBound...]
                continue
            }
            guard let match = formattedPattern(in: tag) else {
                result += "{{"
                rest = rest[start.upperBound...]
                continue
            }
            configure(formatter, pattern: match.pattern, timeZoneIdentifier: match.timeZoneIdentifier)
            result += formatter.string(from: date)
            rest = rest[close.upperBound...]
        }
        return result + rest
    }

    /// The kind, pattern and optional time zone inside one "{{name:pattern"
    /// or "{{name-tz(identifier):pattern" chunk, nil when the tag is not a
    /// date variable, malformed, or the pattern is empty (all stay visible,
    /// like any unknown tag).
    private static func formattedPattern(in tag: Substring) -> (kind: String, pattern: String, timeZoneIdentifier: String?)? {
        for kind in formattedDateKinds {
            let tzPrefix = "{{\(kind)-tz("
            if tag.hasPrefix(tzPrefix) {
                let afterPrefix = tag.dropFirst(tzPrefix.count)
                guard let closeParen = afterPrefix.firstIndex(of: ")") else { return nil }
                let identifier = String(afterPrefix[..<closeParen])
                let afterIdentifier = afterPrefix[afterPrefix.index(after: closeParen)...]
                guard afterIdentifier.hasPrefix(":") else { return nil }
                let pattern = String(afterIdentifier.dropFirst())
                // An identifier this Mac cannot resolve leaves the tag
                // literal rather than quietly formatting in the device's
                // own zone: a plausible-looking wrong time is worse than a
                // tag the user can see is wrong, and the captions now
                // invite typing these by hand.
                guard !pattern.isEmpty, TimeZone(identifier: identifier) != nil else { return nil }
                return (kind, pattern, identifier)
            }
            let plainPrefix = "{{\(kind):"
            if tag.hasPrefix(plainPrefix) {
                let pattern = String(tag.dropFirst(plainPrefix.count))
                return pattern.isEmpty ? nil : (kind, pattern, nil)
            }
        }
        return nil
    }

    /// Snippets in the order lists show them: alphabetical by the title rows
    /// display, the trigger standing in for an unnamed snippet, with the stored
    /// order breaking ties. Storage keeps creation order.
    static func sortedForDisplay(_ snippets: [TextSnippet]) -> [TextSnippet] {
        snippets.enumerated().sorted { lhs, rhs in
            let left = lhs.element.name.isEmpty ? lhs.element.trigger : lhs.element.name
            let right = rhs.element.name.isEmpty ? rhs.element.trigger : rhs.element.name
            switch left.localizedStandardCompare(right) {
            case .orderedAscending: return true
            case .orderedDescending: return false
            case .orderedSame: return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    // MARK: - Persistence

    static func decode(_ data: Data?) -> [TextSnippet] {
        decodeStored(data) ?? []
    }

    /// Nil when snippets are stored but cannot be read, such as a format
    /// from a newer build. Settings then refuses to write, because saving
    /// over that data would delete every snippet in it. No data at all is
    /// an empty library, not an unreadable one.
    static func decodeStored(_ data: Data?) -> [TextSnippet]? {
        guard let data else { return [] }
        return try? JSONDecoder().decode([TextSnippet].self, from: data)
    }

    static func encode(_ snippets: [TextSnippet]) -> Data? {
        try? JSONEncoder().encode(snippets)
    }
}

/// Snippets on their own in a file, to carry to another Mac or hand to a
/// colleague without the rest of the settings: the file format, parsing a
/// file someone picked and the rule for adding it to the snippets already
/// here. Pure; the panels, alerts and the write live in
/// `TextSnippetsBundleFlow`. Shaped like `SettingsBackup`, as JSON because a
/// snippet already is.
enum TextSnippetBundle {
    static let format = "fixdock-snippets"
    static let formatVersion = 1

    private struct Document: Encodable {
        let format: String
        let formatVersion: Int
        let appVersion: String
        let exportedAt: Date
        let snippets: [TextSnippet]
    }

    /// Every snippet, on or off, as stored.
    static func exportData(_ snippets: [TextSnippet], appVersion: String, exportedAt: Date) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(Document(format: format, formatVersion: formatVersion, appVersion: appVersion,
                                           exportedAt: exportedAt, snippets: snippets))
    }

    /// "FixDock-Snippets-2026-12-15.json", for the save panel.
    static func exportFileName(on date: Date) -> String {
        "FixDock-Snippets-\(stamp(date, "yyyy-MM-dd")).json"
    }

    /// The copy of the snippets written before an import.
    static func safetyFileName(at date: Date) -> String {
        "FixDock-Snippets-before-import-\(stamp(date, "yyyy-MM-dd-HHmmss")).json"
    }

    private static func stamp(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    struct Contents: Equatable {
        let snippets: [TextSnippet]
        /// Entries this FixDock cannot read, such as an option from a newer
        /// one. They are counted, never dropped without a word.
        let unreadable: Int
    }

    enum ParseError: Error, Equatable {
        case notJSON
        case notFixDockSnippets
        case unsupportedVersion
    }

    static func parse(_ data: Data) -> Result<Contents, ParseError> {
        guard let document = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return .failure(.notJSON) }
        guard document["format"] as? String == format else { return .failure(.notFixDockSnippets) }
        // A version this FixDock does not know came from a newer one.
        guard document["formatVersion"] as? Int == formatVersion else { return .failure(.unsupportedVersion) }
        guard let entries = document["snippets"] as? [Any] else { return .failure(.notFixDockSnippets) }
        var snippets: [TextSnippet] = []
        for entry in entries {
            guard JSONSerialization.isValidJSONObject(entry),
                  let data = try? JSONSerialization.data(withJSONObject: entry),
                  let snippet = try? JSONDecoder().decode(TextSnippet.self, from: data)
            else { continue }
            snippets.append(snippet)
        }
        return .success(Contents(snippets: snippets, unreadable: entries.count - snippets.count))
    }

    /// What an import does to the snippets here.
    struct Merge: Equatable {
        /// The snippets here, unchanged and in their order, then the ones
        /// the file adds.
        let snippets: [TextSnippet]
        /// Added as they were in the file.
        let added: Int
        /// Added switched off: their trigger answers to the same typing as a
        /// snippet here or one added before them.
        let addedOff: Int
        /// Left out: a snippet with the same trigger, text and options is
        /// already here, so importing a file twice adds nothing.
        let alreadyHere: Int
        /// Left out: no trigger of at least `minTriggerLength` characters, or
        /// no text. The editor would not save them either.
        let invalid: Int

        var adds: Bool { added + addedOff > 0 }
    }

    /// The import rule. A snippet here is never changed or removed; a
    /// snippet from the file is added unless the same one is already here,
    /// switched off when its trigger conflicts, so typing keeps doing what it
    /// did and nothing from the file is lost. It takes a new id when its id
    /// is already used.
    static func merge(_ imported: [TextSnippet], into existing: [TextSnippet],
                      newID: () -> UUID = UUID.init) -> Merge {
        var result = existing
        var added = 0, addedOff = 0, alreadyHere = 0, invalid = 0
        for original in imported {
            var snippet = original
            snippet.trigger = TextSnippetSupport.sanitizedTrigger(snippet.trigger)
            guard snippet.trigger.count >= TextSnippetSupport.minTriggerLength, !snippet.replacement.isEmpty else {
                invalid += 1
                continue
            }
            if result.contains(where: { $0.trigger == snippet.trigger && $0.replacement == snippet.replacement
                                        && $0.expansion == snippet.expansion && $0.ignoresCase == snippet.ignoresCase }) {
                alreadyHere += 1
                continue
            }
            if result.contains(where: { $0.id == snippet.id }) { snippet.id = newID() }
            if snippet.enabled, result.contains(where: { TextSnippetSupport.triggersConflict($0, snippet) }) {
                snippet.enabled = false
                addedOff += 1
            } else {
                added += 1
            }
            result.append(snippet)
        }
        return Merge(snippets: result, added: added, addedOff: addedOff, alreadyHere: alreadyHere, invalid: invalid)
    }
}

/// Text snippets as a tool of the shared typing tap: the matching above,
/// answered as a plan the tap's executor runs.
struct SnippetConsumer {
    /// The enabled snippets, split by expansion mode when they load; a key
    /// only scans.
    struct Config {
        let immediate: [TextSnippet]
        let delimiter: [TextSnippet]
        /// The Hangul triggers among them, spelled as key events carry them
        /// and matched against what the field received.
        let immediateTyped: [TextSnippet]
        let delimiterTyped: [TextSnippet]

        init(_ all: [TextSnippet]) {
            immediate = all.filter { $0.enabled && $0.expansion == .immediate }
            delimiter = all.filter { $0.enabled && $0.expansion == .afterDelimiter }
            immediateTyped = TextSnippetSupport.typedHangulTriggers(immediate)
            delimiterTyped = TextSnippetSupport.typedHangulTriggers(delimiter)
        }

        var isEmpty: Bool { immediate.isEmpty && delimiter.isEmpty }
    }

    var config: Config

    /// Rule N11 while a word is typed (3.4): the word so far, as Latin keys
    /// (`keyed`) or as the field received it (`typed`), starts an enabled
    /// trigger or is one.
    func mayStillClaim(keyed: String, typed: String) -> Bool {
        (config.immediate + config.delimiter).contains { $0.trigger.hasPrefix(keyed) }
            || (config.immediateTyped + config.delimiterTyped).contains { $0.trigger.hasPrefix(typed) }
    }

    /// `chunk` includes the current key for `.text`; for `.boundary` it is
    /// the finished word.
    func consider(_ event: TypingEvent, chunk: TypingChunk) -> Verdict {
        switch event {
        case .boundary(let key):
            // A delimiter can complete an afterDelimiter trigger. The typed
            // delimiter is swallowed and kept after the replacement, either
            // in the same paste or as the original key after typed injection.
            let result = TextSnippetSupport.keyedMatch(buffer: chunk.keyedText,
                                                       screen: chunk.typedText,
                                                       expansion: .afterDelimiter,
                                                       snippets: config.delimiter,
                                                       typedTriggers: config.delimiterTyped,
                                                       swallowed: "",
                                                       swallowedAsTyped: "")
            guard let match = result.match else { return result.completed ? .passAndForget : .pass }
            // A snippet that places the caret keeps its delimiter out, so
            // the caret lands on its marker, not one character past it.
            let keepsDelimiter = !TextSnippetSupport.placesCursor(match.snippet.replacement)
            return .claim(ReplacementPlan(steps: [.snippet(SnippetInsert(
                deleteCount: match.deleteCount,
                typedTrigger: match.typedTrigger,
                template: match.snippet.replacement,
                trailing: keepsDelimiter ? key.stroke : nil,
                trailingText: keepsDelimiter ? key.typed : "",
                failure: KeyStroke(keyCode: key.stroke.keyCode, rawFlags: 0),
                shownLength: HangulTwoSet.composedLength(chunk.typedText.suffix(match.snippet.trigger.count))))]))
        case .text(let key):
            let result = TextSnippetSupport.keyedMatch(buffer: chunk.keyedText,
                                                       screen: chunk.typedText,
                                                       expansion: .immediate,
                                                       snippets: config.immediate,
                                                       typedTriggers: config.immediateTyped,
                                                       swallowed: key.keyed,
                                                       swallowedAsTyped: key.typed)
            guard let match = result.match else { return result.completed ? .passAndForget : .pass }
            return .claim(ReplacementPlan(steps: [.snippet(SnippetInsert(
                deleteCount: match.deleteCount,
                typedTrigger: match.typedTrigger,
                template: match.snippet.replacement,
                trailing: nil,
                trailingText: "",
                failure: key.stroke,
                shownLength: HangulTwoSet.composedLength(
                    chunk.typedText.suffix(match.snippet.trigger.count).dropLast(key.typed.count))))]))
        case .delete, .deleteMore, .caretMove, .chord, .nonText, .pointer, .reset:
            return .pass
        }
    }
}

// MARK: - Key-space notation

/// A word written as the keys that type it on a QWERTY board, keeping Shift
/// where Shift changes the jamo: a–z plus the seven capitals Q W E R T O P.
/// "안녕" is "dkssud" and "빠" is "Qk". `latinKeys` and `swappedLayout` cannot
/// serve here: the first maps ㅂ and ㅃ to one key, the second reads a capital
/// with no jamo of its own as the plain jamo.
extension HangulTwoSet {
    /// The keys whose shifted jamo is a different letter.
    static let shiftedKeyLetters: Set<Character> = Set(shiftedKeys.values)

    /// The key that types `jamo`, capital for a jamo that needs Shift.
    static func key(typing jamo: Character) -> Character? {
        shiftedKeys[jamo] ?? keys[jamo]
    }

    /// nil when a character of `text` has no key.
    static func keySpace(ofHangul text: String) -> String? {
        var result = ""
        for jamo in typedJamo(text) {
            guard let key = key(typing: jamo) else { return nil }
            result.append(key)
        }
        return result
    }

    /// Key-space notation composed as 2-Set types it. Anything that is not
    /// one of its letters stays, a capital outside the seven included.
    static func hangul(fromKeySpace keySpace: String) -> String {
        composed(keySpace.map { key in
            key.isLowercase || shiftedKeyLetters.contains(key) ? jamoForLetter[key] ?? key : key
        })
    }
}
