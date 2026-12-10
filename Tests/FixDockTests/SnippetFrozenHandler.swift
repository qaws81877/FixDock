// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

// A frozen copy of the text-snippet key handling as it was at
// e9a72d20 (Sources/FixDock/Services/TextSnippetService.swift, `handle` from the
// mouse-down branch to its end, and `reloadSnippets`). Phase 1 of
// docs/typo-switch.md moves that handling into TypingState.receive; this copy is
// what the move is compared against. Do not "fix" anything here.
//
// What was replaced, and nothing else: the CGEvent became FrozenEvent, the two
// locks are gone (one thread), `expand` became a function that records its
// arguments and answers what the script says, and the returned event became
// `true` (the key passes) or `false` (the key is swallowed).

import Carbon.HIToolbox
import CoreGraphics
import Foundation
@testable import FixDock

/// What `handle` read from the CGEvent.
struct FrozenEvent {
    var type: CGEventType
    /// `event.getIntegerValueField(.eventSourceUserData)`
    var userData: Int64
    /// `IsSecureEventInputEnabled()` at that moment.
    var secureInput: Bool
    var flags: CGEventFlags
    var keyCode: Int
    /// `keyboardGetUnicodeString(maxStringLength: 4, …)`.
    var characters: [UniChar]
}

/// The arguments one `expand` call got.
struct FrozenExpand: Equatable {
    var replacement: String
    var deleteCount: Int
    var typedTrigger: String
    var trailingKeyCode: CGKeyCode?
    var trailingFlags: UInt64
    var trailingText: String
    var failureKeyCode: CGKeyCode?
    var failureFlags: UInt64
}

final class FrozenSnippetHandler {
    static let syntheticMarker: Int64 = 0x464958444F434B53 // "FIXDOCKS"

    private(set) var buffer = ""
    private(set) var screen = ""
    private var immediateSnippets: [TextSnippet] = []
    private var delimiterSnippets: [TextSnippet] = []
    private var immediateTypedTriggers: [TextSnippet] = []
    private var delimiterTypedTriggers: [TextSnippet] = []

    /// Stands in for `expand`: records the call, answers whether the
    /// replacement path accepted it.
    var expandAnswer = true
    private(set) var lastExpand: FrozenExpand?

    func reloadSnippets(_ all: [TextSnippet]) {
        immediateSnippets = all.filter { $0.enabled && $0.expansion == .immediate }
        delimiterSnippets = all.filter { $0.enabled && $0.expansion == .afterDelimiter }
        immediateTypedTriggers = TextSnippetSupport.typedHangulTriggers(immediateSnippets)
        delimiterTypedTriggers = TextSnippetSupport.typedHangulTriggers(delimiterSnippets)
    }

    var hasWork: Bool { !(immediateSnippets.isEmpty && delimiterSnippets.isEmpty) }

    func resetBuffer() {
        buffer = ""
        screen = ""
    }

    private func expand(_ snippet: TextSnippet,
                        deleteCount: Int,
                        typedTrigger: String,
                        trailingKeyCode: CGKeyCode?,
                        trailingFlags: CGEventFlags,
                        trailingText: String,
                        failureKeyCode: CGKeyCode?,
                        failureFlags: CGEventFlags = []) -> Bool {
        lastExpand = FrozenExpand(replacement: snippet.replacement,
                                  deleteCount: deleteCount,
                                  typedTrigger: typedTrigger,
                                  trailingKeyCode: trailingKeyCode,
                                  trailingFlags: trailingFlags.rawValue,
                                  trailingText: trailingText,
                                  failureKeyCode: failureKeyCode,
                                  failureFlags: failureFlags.rawValue)
        return expandAnswer
    }

    /// true: the event passes. false: it is swallowed.
    func handle(_ event: FrozenEvent) -> Bool {
        lastExpand = nil
        let type = event.type
        // Clicks move the caret somewhere unknown; the half-typed trigger is
        // no longer where the deletes would land.
        if type == .leftMouseDown || type == .rightMouseDown {
            resetBuffer()
            return true
        }
        guard type == .keyDown else { return true }
        // Never react to our own synthetic typing.
        guard event.userData != Self.syntheticMarker else {
            return true
        }
        // Password fields: the system enables secure input; typing there must
        // stay exactly as typed, and the buffer must not remember any of it.
        guard !event.secureInput else {
            resetBuffer()
            return true
        }
        // Shortcuts are commands, not text.
        if !event.flags.intersection([.maskCommand, .maskControl]).isEmpty {
            resetBuffer()
            return true
        }

        let keyCode = event.keyCode
        switch keyCode {
        case kVK_Delete:
            if !buffer.isEmpty { buffer.removeLast() }
            if !screen.isEmpty { screen.removeLast() }
            return true
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Escape,
             kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete:
            resetBuffer()
            return true
        default:
            break
        }

        let length = event.characters.count
        let characters = event.characters
        guard length > 0 else { return true }
        let typed = String(utf16CodeUnits: characters, count: length)
        // In Korean the same keys arrive as jamo. Latin triggers match on the
        // keys, Hangul triggers on the jamo as typed.
        let keyed = HangulTwoSet.latinKeys(typed, shifted: event.flags.contains(.maskShift))

        if let first = typed.first, TextSnippetSupport.delimiters.contains(first) {
            // A delimiter can complete an afterDelimiter trigger. The typed
            // delimiter is swallowed and kept after the replacement, either
            // in the same paste or as the original key after typed injection.
            let matched = { () -> (snippet: TextSnippet, deleteCount: Int, typedTrigger: String)? in
                let result = TextSnippetSupport.keyedMatch(buffer: buffer,
                                                           screen: screen,
                                                           expansion: .afterDelimiter,
                                                           snippets: delimiterSnippets,
                                                           typedTriggers: delimiterTypedTriggers,
                                                           swallowed: "",
                                                           swallowedAsTyped: "")
                buffer = ""
                screen = ""
                return result.match
            }()
            if let matched {
                return expand(matched.snippet,
                              deleteCount: matched.deleteCount,
                              typedTrigger: matched.typedTrigger,
                              trailingKeyCode: CGKeyCode(keyCode),
                              trailingFlags: event.flags,
                              trailingText: typed,
                              failureKeyCode: CGKeyCode(keyCode))
                    ? false
                    : true
            }
            return true
        }

        let matched = { () -> (snippet: TextSnippet, deleteCount: Int, typedTrigger: String)? in
            buffer = TextSnippetSupport.bufferAppending(buffer, typed: keyed)
            screen = TextSnippetSupport.bufferAppending(screen, typed: typed)
            let result = TextSnippetSupport.keyedMatch(buffer: buffer,
                                                       screen: screen,
                                                       expansion: .immediate,
                                                       snippets: immediateSnippets,
                                                       typedTriggers: immediateTypedTriggers,
                                                       swallowed: keyed,
                                                       swallowedAsTyped: typed)
            if result.completed {
                buffer = ""
                screen = ""
            }
            return result.match
        }()
        if let matched {
            // Suppress the final trigger event once the replacement path has
            // accepted it. A busy transient paste fails open to normal typing.
            return expand(matched.snippet,
                          deleteCount: matched.deleteCount,
                          typedTrigger: matched.typedTrigger,
                          trailingKeyCode: nil,
                          trailingFlags: [],
                          trailingText: "",
                          failureKeyCode: CGKeyCode(keyCode),
                          failureFlags: event.flags)
                ? false
                : true
        }
        return true
    }
}
