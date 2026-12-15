// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The crop bar's shape and orientation controls: the ratio the crop keeps
/// (free, the capture's own, presets, or one typed in), then turning and
/// mirroring the capture. Turning sits with cropping, as in Photos.
struct ScreenshotEditorCropControls: View {
    @ObservedObject var model: ScreenshotEditorModel
    @ObservedObject private var l10n = L10n.shared
    @State private var widthText = ""
    @State private var heightText = ""
    @FocusState private var focusedField: Field?

    private enum Field { case width, height }

    private var s: Strings { l10n.s }

    private var isCustom: Bool {
        if case .fixed = model.cropRatio { return !ScreenshotSupport.CropRatio.presets.contains(model.cropRatio) }
        return false
    }

    var body: some View {
        HStack(spacing: 8) {
            ratioMenu
            if isCustom {
                customFields
            }
            Divider().frame(height: 16)
            transformButton(.rotateLeft, symbol: "rotate.left", label: s.screenshotEditorRotateLeft)
            transformButton(.rotateRight, symbol: "rotate.right", label: s.screenshotEditorRotateRight)
            transformButton(.flipHorizontal,
                            symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                            label: s.screenshotEditorFlipHorizontal)
            transformButton(.flipVertical,
                            symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down",
                            label: s.screenshotEditorFlipVertical)
        }
        .onAppear(perform: loadCustomText)
        .onChange(of: model.customCropRatio) { loadCustomText() }
    }

    private var ratioMenu: some View {
        Menu {
            Button { model.setCropRatio(.free) } label: { checked(s.screenshotEditorCropRatioFree, .free) }
            Button { model.setCropRatio(.original) } label: {
                checked(s.screenshotEditorCropRatioOriginal, .original)
            }
            Divider()
            ForEach(ScreenshotSupport.CropRatio.presets, id: \.self) { ratio in
                Button { model.setCropRatio(ratio) } label: { checked(ratio.storage, ratio) }
            }
            Divider()
            Button {
                model.setCropRatio(model.customCropRatio)
                DispatchQueue.main.async { focusedField = .width }
            } label: {
                if isCustom {
                    Label(s.screenshotEditorCropRatioCustom, systemImage: "checkmark")
                } else {
                    Text(s.screenshotEditorCropRatioCustom)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "aspectratio")
                    .font(.system(size: 12, weight: .medium))
                Text(ratioTitle)
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(s.screenshotEditorCropRatio)
        .accessibilityLabel(s.screenshotEditorCropRatio)
        .accessibilityValue(ratioTitle)
    }

    @ViewBuilder
    private func checked(_ title: String, _ ratio: ScreenshotSupport.CropRatio) -> some View {
        if model.cropRatio == ratio {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    private var ratioTitle: String {
        switch model.cropRatio {
        case .free: return s.screenshotEditorCropRatioFree
        case .original: return s.screenshotEditorCropRatioOriginal
        case .fixed: return model.cropRatio.storage
        }
    }

    /// Width and height of a typed ratio. Return or leaving a field
    /// applies it; anything but whole numbers from 1 to 1000 beeps and puts
    /// the last good ratio back.
    private var customFields: some View {
        HStack(spacing: 3) {
            ratioField($widthText, s.screenshotEditorCropRatioWidth, .width)
            Text(":").foregroundStyle(.secondary)
            ratioField($heightText, s.screenshotEditorCropRatioHeight, .height)
        }
    }

    private func ratioField(_ text: Binding<String>, _ label: String, _ field: Field) -> some View {
        TextField(label, text: text)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.center)
            .font(.system(size: 11.5).monospacedDigit())
            .frame(width: 44)
            .focused($focusedField, equals: field)
            // Return hands the keys back to the editor; leaving applies it.
            .onSubmit { focusedField = nil }
            .onChange(of: focusedField) { old, new in
                if old == field, new != field { applyCustom() }
            }
            .help(label)
            .accessibilityLabel(label)
    }

    private func applyCustom() {
        if !model.setCustomCropRatio(widthText: widthText, heightText: heightText) {
            NSSound.beep()
            loadCustomText()
        }
    }

    private func loadCustomText() {
        if case let .fixed(width, height) = model.customCropRatio {
            widthText = "\(width)"
            heightText = "\(height)"
        }
    }

    private func transformButton(_ transform: ScreenshotCanvasSupport.Transform, symbol: String,
                                 label: String) -> some View {
        Button {
            model.transform(transform)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// An on/off style choice with its name beside the icon, since tooltips may
/// not show: dashed lines and outlined text.
struct ScreenshotEditorStyleToggle: View {
    let symbol: String
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isOn ? Color.accentColor.opacity(0.20) : .clear))
            .foregroundStyle(isOn ? Color.accentColor : Color.primary.opacity(0.65))
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.borderless)
        .fixedSize()
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The file type and size under Export's save panel. Picking a type keeps
/// the name and changes its extension; each size shows the pixels it makes.
final class ScreenshotEditorExportOptions: NSView {
    private(set) var format: ScreenshotSupport.ExportFormat
    private(set) var percent: Int
    private weak var panel: NSSavePanel?
    private let formats: [ScreenshotSupport.ExportFormat]
    private let baseName: String
    let formatPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let sizePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let note = NSTextField(labelWithString: "")

    init(panel: NSSavePanel, formats: [ScreenshotSupport.ExportFormat],
         format: ScreenshotSupport.ExportFormat, percent: Int, pixelSize: CGSize, baseName: String) {
        self.panel = panel
        self.formats = formats
        self.format = format
        self.percent = percent
        self.baseName = baseName
        super.init(frame: .zero)
        let s = L10n.shared.s
        for item in formats { formatPopUp.addItem(withTitle: item.title) }
        formatPopUp.selectItem(at: formats.firstIndex(of: format) ?? 0)
        formatPopUp.target = self
        formatPopUp.action = #selector(formatChanged)
        formatPopUp.setAccessibilityLabel(s.screenshotEditorExportFormat)
        for value in ScreenshotSupport.exportScalePercents {
            let size = ScreenshotSupport.exportPixelSize(pixelSize, percent: value)
            sizePopUp.addItem(withTitle: "\(value)%  ·  \(Int(size.width)) × \(Int(size.height)) px")
            sizePopUp.lastItem?.tag = value
        }
        sizePopUp.selectItem(withTag: percent)
        sizePopUp.target = self
        sizePopUp.action = #selector(sizeChanged)
        sizePopUp.setAccessibilityLabel(s.screenshotEditorExportSize)
        note.stringValue = s.screenshotEditorExportNoTransparency
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: s.screenshotEditorExportFormat), formatPopUp],
            [NSTextField(labelWithString: s.screenshotEditorExportSize), sizePopUp],
            [NSGridCell.emptyContentView, note],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.translatesAutoresizingMaskIntoConstraints = false
        addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            grid.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            grid.centerXAnchor.constraint(equalTo: centerXAnchor),
            grid.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
        ])
        frame.size = fittingSize
        // A new panel's name is Untitled: start from the capture's name.
        panel.nameFieldStringValue = baseName
        apply()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Picks a type as a person would in the pop-up, for the harness and
    /// keyboard alike.
    func select(_ format: ScreenshotSupport.ExportFormat, percent: Int) {
        if let index = formats.firstIndex(of: format) { formatPopUp.selectItem(at: index) }
        sizePopUp.selectItem(withTag: percent)
        formatChanged()
        sizeChanged()
    }

    @objc private func formatChanged() {
        let index = formatPopUp.indexOfSelectedItem
        if formats.indices.contains(index) { format = formats[index] }
        apply()
    }

    @objc private func sizeChanged() {
        if let tag = sizePopUp.selectedItem?.tag { percent = tag }
    }

    private func apply() {
        note.isHidden = format.keepsTransparency
        guard let panel else { return }
        if let type = UTType(format.typeIdentifier) { panel.allowedContentTypes = [type] }
        let typed = (panel.nameFieldStringValue as NSString).deletingPathExtension
        panel.nameFieldStringValue = (typed.isEmpty ? baseName : typed) + "." + format.fileExtension
    }
}
