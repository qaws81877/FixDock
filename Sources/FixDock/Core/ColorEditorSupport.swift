// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

/// Pure colour text for the colour editor: HEX, RGB and HSL read and written
/// for an opaque sRGB colour with 8-bit channels, the colour the capture
/// overlay picks. No AppKit, so a harness compiles it with ScreenshotSupport.
/// The written forms are the overlay's own (`ScreenshotSupport.ColorFormat`),
/// so a copy from the editor and C in the overlay give the same text.
enum ColorEditorSupport {
    typealias RGB = ScreenshotSupport.PixelColor

    /// Whole degrees and percents, as the HSL row shows them.
    struct HSL: Equatable {
        var hue: Int
        var saturation: Int
        var lightness: Int

        /// Hue wrapped into 0..<360, the percents kept inside 0...100.
        var normalized: HSL {
            HSL(hue: ((hue % 360) + 360) % 360,
                saturation: min(max(saturation, 0), 100),
                lightness: min(max(lightness, 0), 100))
        }
    }

    /// The editor's three rows, in the order they show.
    enum Field: String, CaseIterable, Identifiable {
        case hex, rgb, hsl
        var id: String { rawValue }
    }

    // MARK: Conversion

    static func hsl(_ color: RGB) -> HSL {
        let parts = ScreenshotSupport.hsl(color)
        return HSL(hue: parts.hue, saturation: parts.saturation, lightness: parts.lightness)
    }

    /// Each channel rounded to the nearest of 0...255.
    static func rgb(_ value: HSL) -> RGB {
        let hsl = value.normalized
        let saturation = Double(hsl.saturation) / 100
        let lightness = Double(hsl.lightness) / 100
        let chroma = (1 - abs(2 * lightness - 1)) * saturation
        let sector = Double(hsl.hue) / 60
        let second = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let (r, g, b): (Double, Double, Double)
        switch sector {
        case ..<1: (r, g, b) = (chroma, second, 0)
        case ..<2: (r, g, b) = (second, chroma, 0)
        case ..<3: (r, g, b) = (0, chroma, second)
        case ..<4: (r, g, b) = (0, second, chroma)
        case ..<5: (r, g, b) = (second, 0, chroma)
        default: (r, g, b) = (chroma, 0, second)
        }
        let match = lightness - chroma / 2
        return RGB(red: byte(r + match), green: byte(g + match), blue: byte(b + match))
    }

    private static func byte(_ unit: Double) -> UInt8 {
        UInt8(min(max((unit * 255).rounded(), 0), 255))
    }

    // MARK: Writing

    /// `#FF8000`, `rgb(255, 128, 0)`, `hsl(30, 100%, 50%)`.
    static func text(_ color: RGB, field: Field) -> String {
        switch field {
        case .hex: return ScreenshotSupport.ColorFormat.hex.text(color)
        case .rgb: return ScreenshotSupport.ColorFormat.rgb.text(color)
        case .hsl: return text(hsl(color))
        }
    }

    static func text(_ hsl: HSL) -> String {
        let value = hsl.normalized
        return "hsl(\(value.hue), \(value.saturation)%, \(value.lightness)%)"
    }

    // MARK: Reading

    /// What a row's text read as: the colour, and for HSL text the HSL as
    /// typed, so the row keeps it (a grey keeps its hue).
    struct Reading: Equatable {
        let color: RGB
        let hsl: HSL?
    }

    /// The row's own form first (`FF8000` in HEX, `255, 128, 0` in RGB,
    /// `30, 100%, 50%` in HSL), then any of the three written forms, so a
    /// pasted `rgb(…)` works in the HEX row too. Nil for anything else,
    /// including a channel out of range: nothing is clamped or guessed.
    static func read(_ text: String, in field: Field) -> Reading? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch field {
        case .hex: if let color = hex(value) { return Reading(color: color, hsl: nil) }
        case .rgb: if let color = rgbList(value) { return Reading(color: color, hsl: nil) }
        case .hsl: if let hsl = hslList(value) { return Reading(color: rgb(hsl), hsl: hsl) }
        }
        return read(any: value)
    }

    /// `#RGB`, `#RRGGBB`, `rgb(r, g, b)` or `hsl(h, s%, l%)`, for a colour
    /// that arrives as text (a history item, a paste).
    static func read(any text: String) -> Reading? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") {
            return hex(value).map { Reading(color: $0, hsl: nil) }
        }
        if let inner = functionArguments(value, name: "rgb") {
            return rgbList(inner).map { Reading(color: $0, hsl: nil) }
        }
        if let inner = functionArguments(value, name: "hsl") {
            return hslList(inner).map { Reading(color: rgb($0), hsl: $0) }
        }
        return nil
    }

    /// A clipboard history colour item, as the editor opens it.
    struct Opening: Equatable {
        let reading: Reading
        /// The item's opacity in whole percent (0...99) when it was not
        /// opaque. The editor works on solid colours, so it is left out.
        let droppedOpacity: Int?
    }

    /// Any text `ClipboardHistoryColor.parse` files as a colour: `#RGB`,
    /// `#RGBA`, `#RRGGBB`, `#RRGGBBAA`, `rgb()`, `rgba()`, `hsl()`, `hsla()`,
    /// with percent or fractional channels. Each channel is the parsed value
    /// rounded to 8 bits, so the editor shows the colour the history's swatch
    /// shows. An `hsl`/`hsla` of whole numbers keeps its HSL as written.
    static func open(historyText text: String) -> Opening? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = ClipboardHistoryColor.parse(value) else { return nil }
        let color = RGB(red: byte(parsed.red), green: byte(parsed.green), blue: byte(parsed.blue))
        let dropped = parsed.alpha < 1 ? min(Int((parsed.alpha * 100).rounded()), 99) : nil
        // The same colour read by the editor's own forms keeps a typed HSL;
        // used only when it agrees with the history's reading.
        if let own = read(any: opaque(value)), own.color == color {
            return Opening(reading: own, droppedOpacity: dropped)
        }
        return Opening(reading: Reading(color: color, hsl: nil), droppedOpacity: dropped)
    }

    /// `#RRGGBBAA` as `#RRGGBB`, `#RGBA` as `#RGB`, `rgba(r, g, b, a)` as
    /// `rgb(r, g, b)`, `hsla(…)` as `hsl(…)`; anything else as it is.
    private static func opaque(_ value: String) -> String {
        if value.hasPrefix("#") {
            let digits = value.dropFirst()
            if digits.count == 4 || digits.count == 8 { return "#" + digits.dropLast(digits.count / 4) }
            return value
        }
        for name in ["rgba", "hsla"] {
            guard let inner = functionArguments(value, name: name) else { continue }
            let parts = inner.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count == 4 else { return value }
            return "\(name.dropLast())(\(parts.dropLast().joined(separator: ",")))"
        }
        return value
    }

    /// Three or six hex digits, `#` optional.
    static func hex(_ text: String) -> RGB? {
        let digits = text.hasPrefix("#") ? text.dropFirst() : Substring(text)
        guard digits.count == 3 || digits.count == 6,
              digits.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              let packed = UInt32(digits, radix: 16) else { return nil }
        if digits.count == 3 {
            let r = UInt8((packed >> 8) & 0xF), g = UInt8((packed >> 4) & 0xF), b = UInt8(packed & 0xF)
            return RGB(red: r * 17, green: g * 17, blue: b * 17)
        }
        return RGB(red: UInt8((packed >> 16) & 0xFF), green: UInt8((packed >> 8) & 0xFF), blue: UInt8(packed & 0xFF))
    }

    /// `255, 128, 0`, `255 128 0` or `rgb(255, 128, 0)`: whole numbers 0...255.
    static func rgbList(_ text: String) -> RGB? {
        let inner = functionArguments(text, name: "rgb") ?? text
        let parts = components(inner)
        guard parts.count == 3 else { return nil }
        let channels = parts.compactMap { wholeNumber($0, upTo: 255) }
        guard channels.count == 3 else { return nil }
        return RGB(red: UInt8(channels[0]), green: UInt8(channels[1]), blue: UInt8(channels[2]))
    }

    /// `30, 100%, 50%`, `30 100 50`, `30deg, …` or `hsl(30, 100%, 50%)`:
    /// a whole hue 0...360 (360 is 0) and whole percents 0...100, `%` optional.
    static func hslList(_ text: String) -> HSL? {
        let inner = functionArguments(text, name: "hsl") ?? text
        let parts = components(inner)
        guard parts.count == 3 else { return nil }
        var hueText = parts[0].lowercased()
        for unit in ["deg", "°"] where hueText.hasSuffix(unit) {
            hueText = String(hueText.dropLast(unit.count))
        }
        guard let hue = wholeNumber(hueText, upTo: 360),
              let saturation = wholeNumber(percentDropped(parts[1]), upTo: 100),
              let lightness = wholeNumber(percentDropped(parts[2]), upTo: 100) else { return nil }
        return HSL(hue: hue % 360, saturation: saturation, lightness: lightness)
    }

    // MARK: Helpers

    /// What is inside `name(…)`, case ignored; nil when `text` is not that call.
    private static func functionArguments(_ text: String, name: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.lowercased().hasPrefix(name + "("), value.hasSuffix(")") else { return nil }
        return String(value.dropFirst(name.count + 1).dropLast())
    }

    /// Split on commas, or on spaces when there is no comma.
    private static func components(_ text: String) -> [String] {
        let value = text.trimmingCharacters(in: .whitespaces)
        let pieces = value.contains(",")
            ? value.split(separator: ",", omittingEmptySubsequences: false)
            : value.split(separator: " ", omittingEmptySubsequences: true)
        return pieces.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func percentDropped(_ text: String) -> String {
        text.hasSuffix("%") ? String(text.dropLast()) : text
    }

    /// ASCII digits only (no sign, no fraction), at most `upTo`.
    private static func wholeNumber(_ text: String, upTo limit: Int) -> Int? {
        guard !text.isEmpty, text.count <= 4, text.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(text), value <= limit else { return nil }
        return value
    }
}

/// What the colour editor holds: the colour it opened with, the colour now,
/// and the HSL the rows show. Each change goes through one of the setters,
/// so the three rows always describe the same colour.
struct ColorEditorState: Equatable {
    typealias Support = ColorEditorSupport

    let original: Support.RGB
    private(set) var color: Support.RGB
    /// Set from the colour, except when HSL was typed or slid: then it is
    /// kept as given, so a grey keeps its hue and a slider does not jump.
    private(set) var hsl: Support.HSL
    /// The HSL the editor opened with, for `reset()`.
    private let originalHSL: Support.HSL

    init(_ color: Support.RGB) {
        self.init(Support.Reading(color: color, hsl: nil))
    }

    /// An HSL in the reading (an `hsl(…)` history item) is kept as written.
    init(_ reading: Support.Reading) {
        original = reading.color
        color = reading.color
        hsl = reading.hsl?.normalized ?? Support.hsl(reading.color)
        originalHSL = hsl
    }

    var isChanged: Bool { color != original }

    mutating func set(_ color: Support.RGB) {
        self.color = color
        hsl = Support.hsl(color)
    }

    mutating func set(_ hsl: Support.HSL) {
        self.hsl = hsl.normalized
        color = Support.rgb(self.hsl)
    }

    /// False, with nothing changed, when `text` is not a colour.
    @discardableResult
    mutating func apply(_ text: String, in field: Support.Field) -> Bool {
        guard let reading = Support.read(text, in: field) else { return false }
        if let typed = reading.hsl { set(typed) } else { set(reading.color) }
        return true
    }

    mutating func reset() {
        color = original
        hsl = originalHSL
    }

    /// The row's text, which is also what its Copy puts on the clipboard.
    func text(_ field: Support.Field) -> String {
        field == .hsl ? Support.text(hsl) : Support.text(color, field: field)
    }
}
