// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import ApplicationServices

/// A focused field's selection, read through Accessibility. Adapted from
/// upstream, keeping only what text snippets ask before their backspaces.
enum SelectedTextReader {
    /// Where a focused text is selected, with that text's length, both in the
    /// UTF-16 units Accessibility counts in.
    struct FocusedTextSelection {
        let range: NSRange
        let textLength: Int
        fileprivate let element: AXUIElement
        /// The uptime the questions that found the selection had to end by.
        fileprivate let deadline: TimeInterval

        /// The same element's text within `range`, asked as that range's
        /// string, else cut from the whole value for a field that only gives
        /// that when it is short. Nil when it answers neither, when it is too
        /// long to copy whole, or when the time the selection was asked with is
        /// spent. Asked the same way, never a role.
        func text(in range: NSRange) -> String? {
            var cfRange = CFRange(location: range.location, length: range.length)
            if let parameter = AXValueCreate(.cfRange, &cfRange),
               limit(element, to: deadline),
               let text = copyString(element, kAXStringForRangeParameterizedAttribute, parameter) {
                return text
            }
            // The whole value is copied only for a short field, such as an
            // address bar, never for a long document or a scrollback. NSString
            // counts in UTF-16 units, like the range.
            guard textLength <= wholeValueLimit,
                  limit(element, to: deadline),
                  let value = copyString(element, kAXValueAttribute).map({ $0 as NSString }),
                  range.location >= 0, NSMaxRange(range) <= value.length else { return nil }
            return value.substring(with: range)
        }
    }

    /// The longest text, in UTF-16 units, whose whole value is read when its
    /// range cannot be asked for directly.
    static let wholeValueLimit = 4096

    /// Not in the public SDK headers. The attribute Accessibility answers for
    /// the range still being composed.
    private static let kAXMarkedTextRangeAttribute = "AXMarkedTextRange"

    /// The selection of the focused text in the app `processID`. Nil when
    /// nothing is selected or the app does not say, and for this process: it
    /// answers from its main thread, so asking it from there would only wait
    /// out the timeout. Blocking, for at most `timeout` in all: each question,
    /// the selection's `text(in:)` included, gets what the ones before it
    /// left, so a slow app that answers each one just in time cannot stack
    /// them up.
    ///
    /// Only the selection, its length and its text are asked, never a role: a
    /// role query switches a Chromium app's renderers into full accessibility
    /// mode for the rest of its life (issue #953), and this is asked of
    /// whatever app is in front.
    static func focusedTextSelection(processID: pid_t, timeout: TimeInterval) -> FocusedTextSelection? {
        guard AXIsProcessTrusted(), processID != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        let app = AXUIElementCreateApplication(processID)
        var range = CFRange()
        guard limit(app, to: deadline),
              let focused = copyElement(app, kAXFocusedUIElementAttribute),
              !CFEqual(focused, app),
              limit(focused, to: deadline),
              let rawRange = copyValue(focused, kAXSelectedTextRangeAttribute),
              CFGetTypeID(rawRange) == AXValueGetTypeID(),
              AXValueGetValue(rawRange as! AXValue, .cfRange, &range),
              range.length > 0,
              limit(focused, to: deadline),
              let length = copyValue(focused, kAXNumberOfCharactersAttribute) as? Int
        else { return nil }
        return FocusedTextSelection(range: NSRange(location: range.location, length: range.length),
                                    textLength: length,
                                    element: focused,
                                    deadline: deadline)
    }

    /// The text selected in the focused element of the app `processID`, for
    /// editing it (#184): the element's selected text, else the selected
    /// range's text as `focusedTextSelection` reads it. Nil when nothing is
    /// selected, the app does not say within `timeout`, or for this process.
    /// Never a role, for the reason `focusedTextSelection` gives.
    static func selectedText(processID: pid_t, timeout: TimeInterval) -> String? {
        guard AXIsProcessTrusted(), processID != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        let app = AXUIElementCreateApplication(processID)
        guard limit(app, to: deadline),
              let focused = copyElement(app, kAXFocusedUIElementAttribute),
              !CFEqual(focused, app) else { return nil }
        if limit(focused, to: deadline),
           let text = copyString(focused, kAXSelectedTextAttribute), !text.isEmpty {
            return text
        }
        let left = deadline - ProcessInfo.processInfo.systemUptime
        guard left > 0, let selection = focusedTextSelection(processID: processID, timeout: left)
        else { return nil }
        return selection.text(in: selection.range)
    }

    /// The `length` UTF-16 units right before the caret (the start of the
    /// selection) of the focused text in the app `processID`. Nil when the
    /// app does not say within `timeout`, or the caret is nearer the start.
    /// Asks what `focusedTextSelection` asks, never a role.
    static func textBeforeCaret(processID: pid_t, length: Int, timeout: TimeInterval) -> String? {
        textBeforeCaret(processID: processID, length: length, timeout: timeout, withUnitInFront: false)?.text
    }

    /// As `textBeforeCaret`, with the one UTF-16 unit in front of those
    /// `length` where the field has one; `atFieldStart` where it has none, the
    /// caret being exactly `length` units from the start (7.10).
    static func wordBeforeCaret(processID: pid_t, length: Int,
                                timeout: TimeInterval) -> (text: String, atFieldStart: Bool)? {
        textBeforeCaret(processID: processID, length: length, timeout: timeout, withUnitInFront: true)
    }

    /// The expect read and the caret probe from one walk of the focused
    /// element. `text` is what `textBeforeCaret` or `wordBeforeCaret` would
    /// return. A missing marked range, or one of length 0, is not composing.
    struct ExpectProbe {
        let text: String
        let atFieldStart: Bool
        let caret: Int
        let markedLength: Int
        /// The whole text before the caret when the field answered and was
        /// short enough to read. Nil when it was not: the landing check then
        /// cannot compare text.
        let textBeforeCaret: String?
    }

    static func expectProbe(processID: pid_t, length: Int, timeout: TimeInterval,
                            withUnitInFront: Bool) -> ExpectProbe? {
        guard length > 0, let opened = openFocused(processID: processID, timeout: timeout),
              opened.range.location >= length else { return nil }
        let front = withUnitInFront && opened.range.location > length ? 1 : 0
        let holder = FocusedTextSelection(range: NSRange(location: opened.range.location, length: opened.range.length),
                                         textLength: opened.textLength, element: opened.element, deadline: opened.deadline)
        guard let text = holder.text(in: NSRange(location: opened.range.location - length - front, length: length + front))
        else { return nil }
        let probed = probe(opened.element, caret: opened.range.location, deadline: opened.deadline)
        let whole: String?
        if opened.range.location == 0 {
            whole = ""
        } else if front == 0, opened.range.location == length {
            whole = text
        } else if opened.textLength <= wholeValueLimit {
            whole = holder.text(in: NSRange(location: 0, length: opened.range.location))
        } else {
            whole = nil
        }
        return ExpectProbe(text: text, atFieldStart: front == 0, caret: probed.caret,
                           markedLength: probed.markedLength, textBeforeCaret: whole)
    }

    /// The focused field after an erase, for the landing check. Nil when the
    /// walk fails. No role: a role query switches a Chromium renderer into
    /// full accessibility mode. The caller has already seen that secure input
    /// is off.
    static func reread(processID: pid_t, timeout: TimeInterval) -> LayoutFixPlanner.FieldReread? {
        guard let opened = openFocused(processID: processID, timeout: timeout) else { return nil }
        let selection = NSRange(location: opened.range.location, length: max(opened.range.length, 0))
        let holder = FocusedTextSelection(range: selection, textLength: opened.textLength,
                                         element: opened.element, deadline: opened.deadline)
        let selected: String? = opened.range.length > 0 ? holder.text(in: selection) : nil
        let before: String?
        if opened.range.location <= 0 {
            before = ""
        } else if opened.textLength <= wholeValueLimit {
            before = holder.text(in: NSRange(location: 0, length: opened.range.location))
        } else {
            before = nil
        }
        return LayoutFixPlanner.FieldReread(caret: opened.range.location, textBeforeCaret: before,
                                            selectionLength: opened.range.length, selectedText: selected)
    }

    private static func textBeforeCaret(processID: pid_t, length: Int, timeout: TimeInterval,
                                        withUnitInFront: Bool) -> (text: String, atFieldStart: Bool)? {
        guard AXIsProcessTrusted(), processID != ProcessInfo.processInfo.processIdentifier, length > 0
        else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        let app = AXUIElementCreateApplication(processID)
        var range = CFRange()
        guard limit(app, to: deadline),
              let focused = copyElement(app, kAXFocusedUIElementAttribute),
              !CFEqual(focused, app),
              limit(focused, to: deadline),
              let rawRange = copyValue(focused, kAXSelectedTextRangeAttribute),
              CFGetTypeID(rawRange) == AXValueGetTypeID(),
              AXValueGetValue(rawRange as! AXValue, .cfRange, &range),
              range.location >= length,
              limit(focused, to: deadline),
              let textLength = copyValue(focused, kAXNumberOfCharactersAttribute) as? Int
        else { return nil }
        let caret = FocusedTextSelection(range: NSRange(location: range.location, length: range.length),
                                         textLength: textLength, element: focused, deadline: deadline)
        let front = withUnitInFront && range.location > length ? 1 : 0
        guard let text = caret.text(in: NSRange(location: range.location - length - front, length: length + front))
        else { return nil }
        return (text, front == 0)
    }

    private struct OpenedField {
        let element: AXUIElement
        let range: CFRange
        let textLength: Int
        let deadline: TimeInterval
    }

    /// The focused element's selected range. Does not ask a role.
    private static func openFocused(processID: pid_t, timeout: TimeInterval) -> OpenedField? {
        guard AXIsProcessTrusted(), processID != ProcessInfo.processInfo.processIdentifier else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        let app = AXUIElementCreateApplication(processID)
        var range = CFRange()
        guard limit(app, to: deadline),
              let focused = copyElement(app, kAXFocusedUIElementAttribute),
              !CFEqual(focused, app),
              limit(focused, to: deadline),
              let rawRange = copyValue(focused, kAXSelectedTextRangeAttribute),
              CFGetTypeID(rawRange) == AXValueGetTypeID(),
              AXValueGetValue(rawRange as! AXValue, .cfRange, &range),
              limit(focused, to: deadline),
              let textLength = copyValue(focused, kAXNumberOfCharactersAttribute) as? Int
        else { return nil }
        return OpenedField(element: focused, range: range, textLength: textLength, deadline: deadline)
    }

    /// Caret and marked length on an element the walk already holds. One
    /// attribute. Missing, or length 0, is not composing.
    private static func probe(_ element: AXUIElement, caret: Int, deadline: TimeInterval) -> (caret: Int, markedLength: Int) {
        (caret, markedLength(element, deadline: deadline))
    }

    private static func markedLength(_ element: AXUIElement, deadline: TimeInterval) -> Int {
        guard limit(element, to: deadline),
              let raw = copyValue(element, kAXMarkedTextRangeAttribute),
              CFGetTypeID(raw) == AXValueGetTypeID() else { return 0 }
        var range = CFRange()
        guard AXValueGetValue(raw as! AXValue, .cfRange, &range), range.length > 0 else { return 0 }
        return range.length
    }

    /// Gives `element` what is left until `deadline` to answer, set on each
    /// element asked since a timeout bounds only the element it is set on.
    /// False once nothing is left: a zero timeout means the system default,
    /// which is seconds.
    private static func limit(_ element: AXUIElement, to deadline: TimeInterval) -> Bool {
        let left = deadline - ProcessInfo.processInfo.systemUptime
        guard left > 0 else { return false }
        AXUIElementSetMessagingTimeout(element, Float(left))
        return true
    }

    // MARK: - Accessibility reading

    private static func copyElement(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let raw = copyValue(element, attribute),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    private static func copyString(_ element: AXUIElement, _ attribute: String,
                                   _ parameter: CFTypeRef? = nil) -> String? {
        guard let raw = copyValue(element, attribute, parameter),
              CFGetTypeID(raw) == CFStringGetTypeID() else { return nil }
        return raw as? String
    }

    /// With a parameter, asks the parameterized attribute of that name.
    private static func copyValue(_ element: AXUIElement, _ attribute: String,
                                  _ parameter: CFTypeRef? = nil) -> CFTypeRef? {
        var value: CFTypeRef?
        let result = parameter.map {
            AXUIElementCopyParameterizedAttributeValue(element, attribute as CFString, $0, &value)
        } ?? AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else { return nil }
        return value
    }
}