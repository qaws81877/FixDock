// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The colour editor's rows and what a Copy does. All changes go through
/// `ColorEditorState`, so the HEX, RGB and HSL rows describe one colour.
final class ColorEditorModel: ObservableObject {
    typealias Field = ColorEditorSupport.Field

    @Published private(set) var state: ColorEditorState
    /// What each row's field shows; Return (or its Copy) applies it.
    @Published var drafts: [Field: String] = [:]
    /// Rows whose last applied text was not a colour; they keep that text.
    @Published private(set) var invalid: Set<Field> = []
    /// The row whose Copy was just pressed, for a moment.
    @Published private(set) var copied: Field?
    /// Where the colour came from, for the first swatch's and the reset's names.
    @Published private(set) var source: ColorEditorSource = .picked
    /// The opacity (whole percent) a history colour had; the editor left it out.
    @Published private(set) var droppedOpacity: Int?

    /// Where a Copy goes: the clipboard, marked as FixDock's, and clipboard
    /// history through the same path as C in the capture overlay. A harness
    /// swaps it so a test run never touches the clipboard.
    var copyText: (String) -> Void = { ScreenshotService.copyText($0, recordInHistory: true) }

    private var copiedWork: DispatchWorkItem?

    init(_ color: ColorEditorSupport.RGB) {
        state = ColorEditorState(color)
        refreshDrafts()
    }

    /// A newly picked colour: it becomes the one to compare against.
    func load(_ color: ColorEditorSupport.RGB) {
        load(ColorEditorSupport.Opening(reading: .init(color: color, hsl: nil), droppedOpacity: nil), from: .picked)
    }

    /// A colour from clipboard history (or a pick): it becomes the one to compare against.
    func load(_ opening: ColorEditorSupport.Opening, from source: ColorEditorSource) {
        state = ColorEditorState(opening.reading)
        self.source = source
        droppedOpacity = opening.droppedOpacity
        refreshDrafts()
    }

    /// The eyedropper's colour; the picked one stays for comparison.
    func take(_ color: ColorEditorSupport.RGB) {
        state.set(color)
        refreshDrafts()
    }

    func setHue(_ value: Int) { setHSL { $0.hue = value } }
    func setSaturation(_ value: Int) { setHSL { $0.saturation = value } }
    func setLightness(_ value: Int) { setHSL { $0.lightness = value } }

    private func setHSL(_ change: (inout ColorEditorSupport.HSL) -> Void) {
        var hsl = state.hsl
        change(&hsl)
        guard hsl != state.hsl else { return }
        state.set(hsl)
        refreshDrafts()
    }

    /// Applies the row's text. False, with the row marked, when it is not a colour.
    @discardableResult
    func commit(_ field: Field) -> Bool {
        var next = state
        guard next.apply(drafts[field] ?? "", in: field) else {
            invalid.insert(field)
            return false
        }
        state = next
        refreshDrafts()
        return true
    }

    /// Applies a changed row first; a row that is not a colour copies nothing.
    func copy(_ field: Field) {
        if drafts[field] != state.text(field) {
            guard commit(field) else { return }
        }
        copyText(state.text(field))
        copied = field
        copiedWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.copied = nil }
        copiedWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func reset() {
        state.reset()
        refreshDrafts()
    }

    private func refreshDrafts() {
        for field in Field.allCases { drafts[field] = state.text(field) }
        invalid = []
    }
}

/// What the colour editor opened: a pick from the screen or a history item.
enum ColorEditorSource: Equatable {
    case picked, history
}

/// One colour editor window, opened by ⇧C in the capture overlay or by Edit
/// Colour on a colour in clipboard history. Opening it again with another
/// colour reuses the window. Esc or the close button closes it; nothing is
/// kept after that.
final class ColorEditorController: NSObject, NSWindowDelegate {
    static let shared = ColorEditorController()

    private(set) var model: ColorEditorModel?
    private(set) var window: NSWindow?
    private var keyMonitor: Any?
    private var sampler: NSColorSampler?

    private override init() {}

    /// Main thread.
    func show(_ color: ColorEditorSupport.RGB) {
        show(ColorEditorSupport.Opening(reading: .init(color: color, hsl: nil), droppedOpacity: nil), from: .picked)
    }

    /// Main thread.
    func show(_ opening: ColorEditorSupport.Opening, from source: ColorEditorSource) {
        if let model, let window {
            model.load(opening, from: source)
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let model = ColorEditorModel(opening.reading.color)
        model.load(opening, from: source)
        let view = ColorEditorView(model: model, eyedropper: { [weak self] in self?.pickFromScreen() })
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .closable]
        window.title = L10n.shared.s.colorEditorTitle
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let pointer = NSEvent.mouseLocation
        let visible = (NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main)?
            .visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        window.setFrameOrigin(CGPoint(x: visible.midX - window.frame.width / 2,
                                      y: visible.midY - window.frame.height / 2))
        self.model = model
        self.window = window
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak window] event in
            guard let window, event.window === window, Int(event.keyCode) == kVK_Escape else { return event }
            window.close()
            return nil
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// The system eyedropper; its colour replaces the edited one.
    private func pickFromScreen() {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] picked in
            DispatchQueue.main.async {
                guard let self else { return }
                self.sampler = nil
                guard let rgb = picked.flatMap(Self.rgb) else { return }
                self.model?.take(rgb)
                NSApp.activate()
                self.window?.makeKeyAndOrderFront(nil)
            }
        }
    }

    /// The colour in sRGB, each channel rounded to 8 bits.
    static func rgb(_ color: NSColor) -> ColorEditorSupport.RGB? {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        func byte(_ unit: CGFloat) -> UInt8 { UInt8(min(max((unit * 255).rounded(), 0), 255)) }
        return ColorEditorSupport.RGB(red: byte(srgb.redComponent), green: byte(srgb.greenComponent),
                                      blue: byte(srgb.blueComponent))
    }

    func windowWillClose(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        model = nil
        window = nil
    }
}

private struct ColorEditorView: View {
    typealias Field = ColorEditorSupport.Field

    @ObservedObject var model: ColorEditorModel
    let eyedropper: () -> Void
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let s = l10n.s
        VStack(alignment: .leading, spacing: 14) {
            swatches(s)
            if let opacity = model.droppedOpacity {
                Label(String(format: s.colorEditorOpacityDroppedFormat, opacity), systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            sliders(s)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Field.allCases) { field in
                    row(field, s)
                }
            }
            Text(s.colorEditorHistoryNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(action: eyedropper) {
                    Label(s.colorEditorEyedropper, systemImage: "eyedropper")
                }
                Spacer()
                Button(model.source == .history ? s.colorEditorResetHistory : s.colorEditorReset) { model.reset() }
                    .disabled(!model.state.isChanged)
            }
        }
        .padding(18)
        .frame(width: 400)
    }

    private func swatches(_ s: Strings) -> some View {
        HStack(spacing: 0) {
            swatch(model.state.original, title: model.source == .history ? s.colorEditorBeforeHistory : s.colorEditorBefore)
            swatch(model.state.color, title: s.colorEditorAfter)
        }
        .frame(height: 76)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
    }

    private func swatch(_ color: ColorEditorSupport.RGB, title: String) -> some View {
        let fill = Self.color(color)
        let light = ColorEditorSupport.hsl(color).lightness > 60
        return ZStack(alignment: .bottomLeading) {
            fill
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.weight(.semibold))
                Text(ColorEditorSupport.text(color, field: .hex)).font(.caption.monospaced())
            }
            .foregroundStyle(light ? Color.black.opacity(0.75) : Color.white.opacity(0.9))
            .padding(8)
        }
    }

    private func sliders(_ s: Strings) -> some View {
        let hsl = model.state.hsl
        return Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            sliderRow(s.colorEditorHue, value: hsl.hue, range: 0...359, unit: "°") { model.setHue($0) }
            sliderRow(s.colorEditorSaturation, value: hsl.saturation, range: 0...100, unit: "%") {
                model.setSaturation($0)
            }
            sliderRow(s.colorEditorLightness, value: hsl.lightness, range: 0...100, unit: "%") {
                model.setLightness($0)
            }
        }
    }

    private func sliderRow(_ title: String, value: Int, range: ClosedRange<Int>, unit: String,
                           set: @escaping (Int) -> Void) -> some View {
        GridRow {
            Text(title).font(.system(size: 12))
            Slider(value: Binding(get: { Double(value) }, set: { set(Int($0.rounded())) }),
                   in: Double(range.lowerBound)...Double(range.upperBound))
                .controlSize(.small)
            Text("\(value)\(unit)")
                .font(.system(size: 12).monospacedDigit())
                .frame(width: 40, alignment: .trailing)
        }
    }

    private func row(_ field: Field, _ s: Strings) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(Self.title(field, s))
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 36, alignment: .leading)
                TextField(Self.title(field, s), text: Binding(get: { model.drafts[field] ?? "" },
                                                              set: { model.drafts[field] = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5).monospaced())
                    .labelsHidden()
                    .onSubmit { model.commit(field) }
                Button(model.copied == field ? s.colorEditorCopied : s.colorEditorCopy) { model.copy(field) }
                    .frame(minWidth: 70)
            }
            if model.invalid.contains(field) {
                Text(Self.invalidMessage(field, s))
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 44)
            }
        }
    }

    private static func title(_ field: Field, _ s: Strings) -> String {
        switch field {
        case .hex: return s.screenshotColorFormatHex
        case .rgb: return s.screenshotColorFormatRGB
        case .hsl: return s.screenshotColorFormatHSL
        }
    }

    private static func invalidMessage(_ field: Field, _ s: Strings) -> String {
        switch field {
        case .hex: return s.colorEditorInvalidHex
        case .rgb: return s.colorEditorInvalidRGB
        case .hsl: return s.colorEditorInvalidHSL
        }
    }

    private static func color(_ rgb: ColorEditorSupport.RGB) -> Color {
        Color(.sRGB, red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255)
    }
}
