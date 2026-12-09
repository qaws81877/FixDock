// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The Media tool's workspace: an Image | Video bar, the chosen tool's
/// options, a drop zone and the results. Adapted from upstream's
/// MediaWorkspaceView, image and video compression only.
struct MediaSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var media = MediaService.shared
    @AppStorage(DefaultsKey.mediaTool) private var tool = MediaTool.image.rawValue
    @AppStorage(DefaultsKey.mediaImageFormat) private var format = ImageOutputFormat.original.rawValue
    @AppStorage(DefaultsKey.mediaImageMaxDimension) private var maxDimension = 0
    @AppStorage(DefaultsKey.mediaImageMetadata) private var metadata = ImageMetadataPolicy.removeLocation.rawValue
    private var s: Strings { l10n.s }

    var body: some View {
        Form {
            Section {
                MediaToolBar()
                Text(s.mediaIntro)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if MediaTool.from(tool) == .image {
                Section(s.mediaImageSection) {
                    MediaPresetBar(key: DefaultsKey.mediaImagePreset, tool: .image)
                    Picker(s.mediaFormatLabel, selection: $format) {
                        Text(s.mediaFormatOriginal).tag(ImageOutputFormat.original.rawValue)
                        Text("JPEG").tag(ImageOutputFormat.jpeg.rawValue)
                        Text("PNG").tag(ImageOutputFormat.png.rawValue)
                        Text("HEIC").tag(ImageOutputFormat.heic.rawValue)
                    }
                    Toggle(s.mediaResizeToggle, isOn: Binding(
                        get: { maxDimension > 0 },
                        set: { maxDimension = $0 ? 2048 : 0 }
                    ))
                    if maxDimension > 0 {
                        Stepper(value: $maxDimension,
                                in: ImageCompressionOptions.maxDimensionRange,
                                step: 256) {
                            Text(String(format: s.mediaPixelsFormat, maxDimension))
                                .monospacedDigit()
                        }
                    }
                    Picker(s.mediaMetadataLabel, selection: $metadata) {
                        Text(s.mediaMetadataRemoveLocation).tag(ImageMetadataPolicy.removeLocation.rawValue)
                        Text(s.mediaMetadataKeep).tag(ImageMetadataPolicy.keep.rawValue)
                        Text(s.mediaMetadataRemoveAll).tag(ImageMetadataPolicy.removeAll.rawValue)
                    }
                    MediaOutputPicker()
                }
            } else {
                Section(s.mediaVideoSection) {
                    MediaVideoOptions()
                    MediaOutputPicker()
                }
            }

            Section {
                MediaDropZone(compact: false)
                MediaProgressRow()
            }

            if MediaResultsList.hasContent(media) {
                Section {
                    MediaResultsList(compact: false)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { media.setVisible(true, on: .settings) }
        .onDisappear { media.setVisible(false, on: .settings) }
    }
}

/// The menu panel's Media sub-view: the tool bar, the drop zone and the
/// options most often changed. Image format, size and metadata stay on the
/// Settings page; both read the same saved values. While it is up the panel
/// stays open through clicks in other apps, so a file can be dragged in.
struct PanelMediaView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var media = MediaService.shared
    @AppStorage(DefaultsKey.mediaTool) private var tool = MediaTool.image.rawValue
    var onBack: () -> Void

    var body: some View {
        let s = l10n.s
        VStack(alignment: .leading, spacing: 10) {
            PanelSubviewHeader(title: AppFeature.mediaTools.title(s),
                               systemImage: AppFeature.mediaTools.symbolName,
                               note: s.mediaLocalNote,
                               back: onBack)
            content(s)
        }
    }

    private func content(_ s: Strings) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            MediaToolBar()
            MediaDropZone(compact: true)
            if MediaTool.from(tool) == .image {
                MediaPresetBar(key: DefaultsKey.mediaImagePreset, tool: .image)
            } else {
                MediaVideoOptions()
            }
            MediaOutputPicker()
            MediaProgressRow()
            if MediaResultsList.hasContent(media) {
                MediaResultsList(compact: true)
            }
            Button(s.mediaMoreOptions) {
                if let page = AppFeature.mediaTools.settingsPage {
                    SettingsNavigator.shared.open(.feature(page))
                }
                appDelegate()?.openSettings()
            }
            .buttonStyle(.link)
            .font(.caption)
        }
        .panelCard()
    }
}

/// Image | Video, the sub-bar both screens share.
struct MediaToolBar: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var media = MediaService.shared
    @AppStorage(DefaultsKey.mediaTool) private var tool = MediaTool.image.rawValue

    var body: some View {
        Picker("", selection: $tool) {
            Text(l10n.s.mediaToolImage).tag(MediaTool.image.rawValue)
            Text(l10n.s.mediaToolVideo).tag(MediaTool.video.rawValue)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(media.isRunning)
    }
}

/// Low, Medium and High as a segmented bar, with what the level means under it.
struct MediaPresetBar: View {
    let tool: MediaTool
    @ObservedObject private var l10n = L10n.shared
    @AppStorage private var preset: String

    init(key: String, tool: MediaTool) {
        self.tool = tool
        _preset = AppStorage(wrappedValue: CompressionPreset.defaultPreset.rawValue, key)
    }

    var body: some View {
        let s = l10n.s
        VStack(alignment: .leading, spacing: 4) {
            Text(s.mediaPresetLabel)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Picker(s.mediaPresetLabel, selection: $preset) {
                Text(s.mediaPresetLow).tag(CompressionPreset.low.rawValue)
                Text(s.mediaPresetMedium).tag(CompressionPreset.medium.rawValue)
                Text(s.mediaPresetHigh).tag(CompressionPreset.high.rawValue)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(caption(s))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func caption(_ s: Strings) -> String {
        let level = CompressionPreset.from(preset)
        switch tool {
        case .image:
            let text: String
            switch level {
            case .low: text = s.mediaPresetLowCaption
            case .medium: text = s.mediaPresetMediumCaption
            case .high: text = s.mediaPresetHighCaption
            }
            return "\(text) \(s.mediaPresetCaption)"
        case .video:
            switch level {
            case .low: return s.mediaVideoLowCaption
            case .medium: return s.mediaVideoMediumCaption
            case .high: return s.mediaVideoHighCaption
            }
        }
    }
}

/// Resolution | File size, then the level bar or the target size.
struct MediaVideoOptions: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.mediaVideoSizing) private var sizing = VideoSizingMode.resolution.rawValue
    @AppStorage(DefaultsKey.mediaVideoTargetMegabytes) private var megabytes = VideoCompressionSupport.defaultTargetMegabytes

    private var targetMegabytes: Binding<Int> {
        Binding(get: { VideoCompressionSupport.sanitizedTargetMegabytes(megabytes) },
                set: { megabytes = VideoCompressionSupport.sanitizedTargetMegabytes($0) })
    }

    var body: some View {
        let s = l10n.s
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(s.mediaSizingLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker(s.mediaSizingLabel, selection: $sizing) {
                    Text(s.mediaSizingResolution).tag(VideoSizingMode.resolution.rawValue)
                    Text(s.mediaSizingFileSize).tag(VideoSizingMode.fileSize.rawValue)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if VideoSizingMode.from(sizing) == .resolution {
                MediaPresetBar(key: DefaultsKey.mediaVideoPreset, tool: .video)
            } else {
                Stepper(value: $megabytes, in: VideoCompressionSupport.targetMegabytesRange) {
                    HStack {
                        Text(s.mediaTargetSizeLabel)
                        Spacer()
                        // A number typed here is kept in range; anything else
                        // reverts to the saved size when the field commits.
                        TextField(s.mediaTargetSizeLabel, value: targetMegabytes,
                                  format: .number.grouping(.never))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 56)
                        Text(s.mediaMegabytesUnit)
                    }
                }
                Text(s.mediaTargetSizeCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(s.mediaVideoPrivacyNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MediaOutputPicker: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.mediaOutputMode) private var output = MediaOutputMode.zip.rawValue

    var body: some View {
        let s = l10n.s
        VStack(alignment: .leading, spacing: 4) {
            Text(s.mediaOutputLabel)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Picker(s.mediaOutputLabel, selection: $output) {
                Text(s.mediaOutputZip).tag(MediaOutputMode.zip.rawValue)
                Text(s.mediaOutputFiles).tag(MediaOutputMode.files.rawValue)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(MediaOutputMode.from(output) == .zip ? s.mediaOutputZipCaption : s.mediaOutputCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Click to choose or drop files of the current tool. Starts the job at once.
struct MediaDropZone: View {
    let compact: Bool
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var media = MediaService.shared
    @AppStorage(DefaultsKey.mediaTool) private var tool = MediaTool.image.rawValue
    @State private var dropTargeted = false

    private var currentTool: MediaTool { MediaTool.from(tool) }

    var body: some View {
        VStack(spacing: compact ? 3 : 6) {
            Image(systemName: currentTool == .image ? "photo.badge.plus" : "film.stack")
                .font(.system(size: compact ? 18 : 26))
                .foregroundStyle(.secondary)
            Text(currentTool == .image ? l10n.s.mediaDropHint : l10n.s.mediaVideoDropHint)
                .font(compact ? .caption : .callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: compact ? 64 : 110)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .foregroundStyle(dropTargeted ? Color.accentColor : Color.secondary.opacity(0.5))
        )
        .contentShape(Rectangle())
        .onTapGesture { choose() }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            loadDropped(providers)
            return true
        }
        .disabled(media.isRunning)
    }

    private func choose() {
        guard !media.isRunning else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = currentTool == .image ? [.image] : [.movie]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        let response = compact
            ? (appDelegate()?.hidingPopover { panel.runModal() } ?? panel.runModal())
            : panel.runModal()
        guard response == .OK else { return }
        start(panel.urls)
    }

    private func loadDropped(_ providers: [NSItemProvider]) {
        let group = DispatchGroup()
        let collected = DroppedURLs()
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            _ = provider.loadDataRepresentation(for: .fileURL) { data, _ in
                if let data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    collected.append(url)
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            start(collected.urls)
        }
    }

    private func start(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        switch currentTool {
        case .image:
            media.compressImages(urls, options: MediaImageSettings.options, output: MediaImageSettings.output)
        case .video:
            media.compressVideos(urls, sizing: MediaImageSettings.videoSizing, output: MediaImageSettings.output)
        }
    }
}

struct MediaProgressRow: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var media = MediaService.shared

    var body: some View {
        if media.isRunning {
            HStack {
                ProgressView(value: Double(media.completed) + media.fileProgress,
                             total: Double(max(media.total, 1)))
                Text(String(format: l10n.s.mediaRunningFormat, min(media.completed + 1, media.total), media.total))
                    .font(.caption)
                    .monospacedDigit()
                if media.fileProgress > 0 {
                    Text(String(format: l10n.s.mediaFileProgressFormat, Int(media.fileProgress * 100)))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Button(l10n.s.mediaCancel) { media.cancel() }
                    .controlSize(.small)
            }
        }
    }
}

struct MediaResultsList: View {
    let compact: Bool
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var media = MediaService.shared

    static func hasContent(_ media: MediaService) -> Bool {
        !media.results.isEmpty || media.skippedCount > 0 || media.wasCancelled || media.zip != nil || media.zipFailed
    }

    var body: some View {
        let s = l10n.s
        VStack(alignment: .leading, spacing: 6) {
            if let zip = media.zip {
                row(icon: "doc.zipper", tint: .accentColor, title: zip.url.lastPathComponent,
                    detail: String(format: zip.count == 1 ? s.mediaZipResultSingularFormat : s.mediaZipResultFormat,
                                   zip.count, zip.url.lastPathComponent,
                                   ByteCountFormatter().string(fromByteCount: zip.size)),
                    reveal: zip.url)
            }
            if media.zipFailed {
                Label(s.mediaErrorZip, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if media.skippedCount > 0 {
                Text(String(format: media.skippedCount == 1 ? s.mediaSkippedSingularFormat : s.mediaSkippedFormat,
                            media.skippedCount))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if media.wasCancelled {
                Text(s.mediaCancelled)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(compact ? Array(media.results.suffix(3)) : media.results) { result in
                row(icon: result.failure == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                    tint: result.failure == nil ? .green : .orange,
                    title: result.source.lastPathComponent,
                    detail: detail(result, s),
                    reveal: result.output)
            }
            if !media.isRunning {
                Button(s.mediaClearResults) { media.clearResults() }
                    .controlSize(.small)
            }
        }
    }

    private func row(icon: String, tint: Color, title: String, detail: String, reveal: URL?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(compact ? .caption : .body)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(compact ? 1 : 2)
            }
            Spacer(minLength: 8)
            if let reveal {
                Button(l10n.s.mediaShowInFinder) {
                    NSWorkspace.shared.activateFileViewerSelecting([reveal])
                }
                .controlSize(.small)
            }
        }
    }

    private func detail(_ result: MediaService.ItemResult, _ s: Strings) -> String {
        switch result.failure {
        case .image(.unreadable): return s.mediaErrorUnreadable
        case .image(.unsupported): return s.mediaErrorUnsupported
        case .image(.tooLarge): return s.mediaErrorTooLarge
        case .image(.encodeFailed): return s.mediaErrorEncode
        case .image(.locationRemained): return s.mediaErrorLocation
        case .video(.noVideoTrack): return s.mediaErrorNoVideo
        case .video(.unsupported): return s.mediaErrorVideoUnsupported
        case .video(.targetTooSmall): return s.mediaErrorTargetTooSmall
        case .video(.cancelled): return s.mediaCancelled
        case .video(.failed): return s.mediaErrorVideoFailed
        case .write: return s.mediaErrorWrite
        case nil: break
        }
        let formatter = ByteCountFormatter()
        let before = formatter.string(fromByteCount: result.originalSize)
        let after = formatter.string(fromByteCount: result.outputSize)
        if result.keptOriginal { return s.mediaResultKeptOriginal }
        if result.outputSize >= result.originalSize {
            return String(format: s.mediaResultGrewFormat, before, after)
        }
        let saved = ImageCompressionSupport.savedPercent(original: result.originalSize, output: result.outputSize)
        return String(format: s.mediaResultSizeFormat, before, after, "\(Int(saved.rounded()))%")
    }
}

/// Drop callbacks arrive on arbitrary queues.
private final class DroppedURLs: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [URL] = []

    var urls: [URL] { lock.withLock { values } }

    func append(_ url: URL) { lock.withLock { values.append(url) } }
}
