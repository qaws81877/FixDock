// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ClipboardHistorySettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ClipboardHistoryService.shared
    @ObservedObject private var ignored = ClipboardIgnoredApps.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var recentFolders = ClipboardHistoryRecentFolders.shared
    @AppStorage(DefaultsKey.clipboardHistoryEnabled) private var enabled = false
    @AppStorage(DefaultsKey.clipboardHistoryRetentionDays) private var retentionDays =
        ClipboardHistoryRetention.default.rawValue
    @AppStorage(DefaultsKey.clipboardHistoryRecordsMedia) private var recordsMedia = true
    @AppStorage(DefaultsKey.clipboardHistoryImageBudgetMB) private var imageBudgetMB =
        ClipboardHistoryImageBudget.default.rawValue
    @AppStorage(DefaultsKey.clipboardHistoryJoinSeparator) private var joinSeparator =
        ClipboardHistorySeparator.default.rawValue
    @AppStorage(DefaultsKey.clipboardHistoryJoinCustom) private var joinCustom = ""
    @AppStorage(DefaultsKey.clipboardHistoryJoinCustomOwnLine) private var joinCustomOwnLine = false
    @AppStorage(DefaultsKey.clipboardHistoryJoinTrimsLines) private var joinTrimsLines = false
    @State private var confirmation: [UUID: Date]?
    /// Bumped after each pick of a period or image space, so a refused or
    /// cancelled pick shows the value in force again.
    @State private var retentionRevision = 0
    @State private var quickCycleOn = ClipboardHistoryQuickCycle.isOn
    private var s: Strings { l10n.s }

    var body: some View {
        Form {
            Section {
                Toggle(s.clipboardHistoryEnable, isOn: $enabled)
                    .onChange(of: enabled) { _, _ in service.syncWithPreferences() }
                Text(s.clipboardHistoryEnableCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let problem = service.storeProblem {
                    ClipboardHistoryProblemView(problem: problem, fileURL: service.storeProblemItemURL)
                }
            }

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.clipboardHistoryTemporaryTitle)
                        if service.isTemporary {
                            Label(s.clipboardHistoryTemporaryOn, systemImage: "clock.badge.exclamationmark")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        } else {
                            Text(s.clipboardHistoryTemporaryOff)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(service.isTemporary ? s.clipboardHistoryTemporaryEnd : s.clipboardHistoryTemporaryStart) {
                        ClipboardHistoryTemporaryFlow.toggle()
                    }
                    .disabled(!service.isTemporary && !enabled)
                }
                Text(s.clipboardHistoryTemporaryCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ShortcutRecorderRow(role: .clipboardHistory, title: s.clipboardHistoryShortcut,
                                    enabledKey: DefaultsKey.clipboardHistoryShortcutEnabled)
                    .disabled(!enabled)
                Text(s.clipboardHistoryShortcutCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if quickCycleOn {
                    Text(s.clipboardHistoryQuickCycleShortcutNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ConsentToggle(title: s.clipboardHistoryQuickCycleToggle,
                              key: DefaultsKey.clipboardHistoryQuickCycle,
                              consentKey: DefaultsKey.clipboardHistoryQuickCycleConsentAt,
                              text: ConsentSheetText(title: s.clipboardHistoryQuickCycleConsentTitle,
                                                     reads: s.clipboardHistoryQuickCycleConsentReads,
                                                     stores: s.clipboardHistoryQuickCycleConsentStores,
                                                     sends: s.clipboardHistoryQuickCycleConsentSends,
                                                     confirm: s.clipboardHistoryQuickCycleConsentConfirm)) {
                    quickCycleOn = $0
                }
                .disabled(!enabled)
                Text(s.clipboardHistoryQuickCycleCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if permissions.accessibility {
                    Label(s.clipboardHistoryAccessibilityGranted, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                } else {
                    Label(s.clipboardHistoryAccessibilityMissing, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button(s.permissionRequest) { permissions.request(.accessibility) }
                }
            }

            Section {
                ConsentToggle(title: s.selectedTextEditToggle,
                              key: DefaultsKey.selectedTextEdit,
                              consentKey: DefaultsKey.selectedTextEditConsentAt,
                              text: ConsentSheetText(title: s.selectedTextEditConsentTitle,
                                                     reads: s.selectedTextEditConsentReads,
                                                     stores: s.selectedTextEditConsentStores,
                                                     sends: s.selectedTextEditConsentSends,
                                                     confirm: s.selectedTextEditConsentConfirm)) { _ in
                    HotkeyManager.shared.sync()
                }
                SelectedTextEditShortcutRow()
                Text(s.selectedTextEditCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !permissions.accessibility {
                    Label(s.selectedTextEditAccessibilityMissing, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button(s.permissionRequest) { permissions.request(.accessibility) }
                }
            }

            Section {
                Picker(s.clipboardHistoryRetentionTitle, selection: Binding(get: { retentionDays }, set: { days in
                    changeRetention { $0.period = ClipboardHistoryRetention(storedDays: days) }
                })) {
                    ForEach(ClipboardHistoryRetention.allCases) { Text($0.label(s)).tag($0.rawValue) }
                }
                .id(retentionRevision)
                .onChange(of: retentionDays) { _, _ in service.applyRetention() }
                .disabled(service.isTemporary)
                Text(s.clipboardHistoryRetentionCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                temporaryLockedLine(s.clipboardHistoryTemporaryLocked)
            }

            Section {
                Toggle(s.clipboardHistoryRecordsMedia, isOn: $recordsMedia)
                Text(s.clipboardHistoryRecordsMediaCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker(s.clipboardHistoryImageBudgetTitle, selection: Binding(get: { imageBudgetMB }, set: { megabytes in
                    changeRetention { $0.imageBudget = ClipboardHistoryImageBudget(storedMegabytes: megabytes) }
                })) {
                    ForEach(ClipboardHistoryImageBudget.allCases) { Text($0.label(s)).tag($0.rawValue) }
                }
                .id(retentionRevision)
                .onChange(of: imageBudgetMB) { _, _ in service.applyRetention() }
                .disabled(service.isTemporary)
                Text(String(format: s.clipboardHistoryImageBudgetCaptionFormat, unpinnedImageTotal))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                temporaryLockedLine(s.clipboardHistoryTemporaryLocked)
            }

            Section {
                ConsentToggle(title: s.clipboardHistoryImageTextToggle,
                              key: DefaultsKey.clipboardHistoryImageText,
                              consentKey: DefaultsKey.clipboardHistoryImageTextConsentAt,
                              text: ConsentSheetText(title: s.clipboardHistoryImageTextConsentTitle,
                                                     reads: s.clipboardHistoryImageTextConsentReads,
                                                     stores: s.clipboardHistoryImageTextConsentStores,
                                                     sends: s.clipboardHistoryImageTextConsentSends,
                                                     confirm: s.clipboardHistoryImageTextConsentConfirm)) { _ in
                    service.syncImageText()
                }
                Text(s.clipboardHistoryImageTextCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ConsentToggle(title: s.clipboardHistoryFormattingToggle,
                              key: DefaultsKey.clipboardHistoryFormatting,
                              consentKey: DefaultsKey.clipboardHistoryFormattingConsentAt,
                              text: ConsentSheetText(title: s.clipboardHistoryFormattingConsentTitle,
                                                     reads: s.clipboardHistoryFormattingConsentReads,
                                                     stores: s.clipboardHistoryFormattingConsentStores,
                                                     sends: s.clipboardHistoryFormattingConsentSends,
                                                     confirm: s.clipboardHistoryFormattingConsentConfirm)) { _ in
                    service.syncFormatting()
                }
                Text(s.clipboardHistoryFormattingCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ConsentToggle(title: s.clipboardHistoryScreenshotFolderToggle,
                              key: DefaultsKey.clipboardHistoryScreenshotFolder,
                              consentKey: DefaultsKey.clipboardHistoryScreenshotFolderConsentAt,
                              text: ConsentSheetText(title: s.clipboardHistoryScreenshotFolderConsentTitle,
                                                     reads: s.clipboardHistoryScreenshotFolderConsentReads,
                                                     stores: s.clipboardHistoryScreenshotFolderConsentStores,
                                                     sends: s.clipboardHistoryScreenshotFolderConsentSends,
                                                     confirm: s.clipboardHistoryScreenshotFolderConsentConfirm)) { _ in
                    service.syncScreenshotFolder()
                }
                screenshotFolderStatus
                Text(s.clipboardHistoryScreenshotFolderCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // Access granted in System Settings meanwhile, or a new folder
            // chosen in the Screenshot app, is picked up on return.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                service.syncScreenshotFolder()
            }

            Section {
                ConsentToggle(title: s.clipboardHistoryRecentFoldersToggle,
                              key: DefaultsKey.clipboardHistoryRecentFolders,
                              consentKey: DefaultsKey.clipboardHistoryRecentFoldersConsentAt,
                              text: ConsentSheetText(title: s.clipboardHistoryRecentFoldersConsentTitle,
                                                     reads: s.clipboardHistoryRecentFoldersConsentReads,
                                                     stores: s.clipboardHistoryRecentFoldersConsentStores,
                                                     sends: s.clipboardHistoryRecentFoldersConsentSends,
                                                     confirm: s.clipboardHistoryRecentFoldersConsentConfirm)) { _ in
                    recentFolders.sync()
                }
                if recentFolders.isOn {
                    ForEach(recentFolders.folders) { folder in
                        HStack(spacing: 8) {
                            Image(systemName: "folder")
                                .foregroundStyle(.secondary)
                            Text(folder.name)
                            Text(shownPath(URL(fileURLWithPath: folder.path)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button {
                                recentFolders.remove(folder.id)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(s.clipboardHistoryRecentFoldersRemove)
                        }
                    }
                    Button {
                        pickRecentFolder()
                    } label: {
                        Label(s.clipboardHistoryRecentFoldersAdd, systemImage: "plus")
                    }
                    if let refusal = recentFolders.refusal {
                        Label(refusalText(refusal), systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                Text(s.clipboardHistoryRecentFoldersCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ConsentToggle(title: s.clipboardHistoryLinkPreviewToggle,
                              key: DefaultsKey.clipboardHistoryLinkPreview,
                              consentKey: DefaultsKey.clipboardHistoryLinkPreviewConsentAt,
                              text: ConsentSheetText(title: s.clipboardHistoryLinkPreviewConsentTitle,
                                                     reads: s.clipboardHistoryLinkPreviewConsentReads,
                                                     stores: s.clipboardHistoryLinkPreviewConsentStores,
                                                     sends: s.clipboardHistoryLinkPreviewConsentSends,
                                                     confirm: s.clipboardHistoryLinkPreviewConsentConfirm)) { _ in
                    service.syncLinkPreview()
                }
                Text(s.clipboardHistoryLinkPreviewCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(s.clipboardHistoryJoinTitle) {
                Picker(s.clipboardHistoryJoinSeparator, selection: $joinSeparator) {
                    ForEach(ClipboardHistorySeparator.allCases, id: \.self) { Text($0.label(s)).tag($0.rawValue) }
                }
                if joinSeparator == ClipboardHistorySeparator.custom.rawValue {
                    TextField(s.clipboardHistoryJoinCustomField, text: $joinCustom)
                    Toggle(s.clipboardHistoryJoinCustomOwnLine, isOn: $joinCustomOwnLine)
                }
                Toggle(s.clipboardHistoryJoinTrimLines, isOn: $joinTrimsLines)
                Text(s.clipboardHistoryJoinCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(s.clipboardHistoryExcludedTitle) {
                if ignored.apps.isEmpty {
                    Text(s.clipboardHistoryExcludedNone)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(ignored.apps, id: \.self) { bundleID in
                    HStack(spacing: 8) {
                        let app = ClipboardHistorySourceApp.info(for: bundleID)
                        Image(nsImage: app.icon)
                            .resizable()
                            .frame(width: 20, height: 20)
                        Text(app.name)
                        Spacer()
                        Button {
                            ignored.remove(bundleID)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(s.clipboardHistoryExcludedRemove)
                    }
                }
                Button {
                    pickApplication()
                } label: {
                    Label(s.clipboardHistoryExcludedAdd, systemImage: "plus")
                }
                Text(s.clipboardHistoryExcludedCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button(s.clipboardHistoryClearUnpinned, role: .destructive) {
                    confirmation = service.unpinnedSnapshot
                }
                .disabled(service.isTemporary || service.storeProblem != nil || service.unpinnedSnapshot.isEmpty)
                .confirmationDialog(String(format: s.clipboardHistoryClearConfirmFormat, confirmation?.count ?? 0),
                                    isPresented: Binding(get: { confirmation != nil },
                                                         set: { if !$0 { confirmation = nil } }),
                                    titleVisibility: .visible) {
                    Button(s.clipboardHistoryClearConfirm, role: .destructive) {
                        if let confirmation { service.clearUnpinned(confirmed: confirmation) }
                        confirmation = nil
                    }
                }
                temporaryLockedLine(s.clipboardHistoryTemporaryClearLocked)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            permissions.refresh()
            service.syncScreenshotFolder()
        }
    }

    @ViewBuilder
    private var screenshotFolderStatus: some View {
        switch service.screenshotFolderState {
        case .off:
            Text(s.clipboardHistoryScreenshotFolderOff)
                .font(.caption)
                .foregroundStyle(.secondary)
        case .on(let folder):
            Label(String(format: s.clipboardHistoryScreenshotFolderOnFormat, shownPath(folder)),
                  systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .noAccess(let folder):
            Label(String(format: s.clipboardHistoryScreenshotFolderNoAccessFormat, shownPath(folder)),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
            Button(s.clipboardHistoryScreenshotFolderOpenSettings) { permissions.openFilesAndFoldersSettings() }
        case .outsideHome(let folder):
            Label(String(format: s.clipboardHistoryScreenshotFolderOutsideHomeFormat, shownPath(folder)),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    private func shownPath(_ folder: URL) -> String {
        folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    /// Starts in Downloads, the folder most worth adding.
    private func pickRecentFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.prompt = s.clipboardHistoryRecentFoldersAdd
        guard panel.runModal() == .OK, let url = panel.url else { return }
        recentFolders.add(url)
    }

    private func refusalText(_ refusal: ClipboardHistoryRecentFolderRefusal) -> String {
        switch refusal {
        case .notFolder: return s.clipboardHistoryRecentFoldersRefusedNotFolder
        case .removable: return s.clipboardHistoryRecentFoldersRefusedRemovable
        case .network: return s.clipboardHistoryRecentFoldersRefusedNetwork
        case .duplicate: return s.clipboardHistoryRecentFoldersRefusedDuplicate
        case .unreadable: return s.clipboardHistoryRecentFoldersRefusedUnreadable
        }
    }

    /// Why a control is off while temporary history is on.
    @ViewBuilder
    private func temporaryLockedLine(_ text: String) -> some View {
        if service.isTemporary {
            Label(text, systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    /// After the pick lands, so its question does not run inside the control's action.
    private func changeRetention(_ change: @escaping (inout ClipboardHistoryRetentionPolicy) -> Void) {
        DispatchQueue.main.async {
            var next = service.retentionPolicy
            change(&next)
            ClipboardHistoryRetentionChange.apply(next)
            retentionRevision &+= 1
        }
    }

    private func pickApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = s.clipboardHistoryExcludedAdd
        guard panel.runModal() == .OK,
              let url = panel.url,
              let bundleID = Bundle(url: url)?.bundleIdentifier
        else { return }
        ignored.add(bundleID)
    }

    private var unpinnedImageTotal: String {
        let bytes = service.entries.reduce(0) { total, entry in
            guard !entry.isPinned, case .image(let ref) = entry.content else { return total }
            return total + ref.byteCount
        }
        return Int64(bytes).formatted(.byteCount(style: .file).locale(Locale(identifier: l10n.language.rawValue)))
    }
}

/// Starting and ending temporary history, the same from the menu bar menu,
/// the history window's actions and Settings. Ending always asks first, with
/// what it deletes; an open editor is offered "Close and Switch".
enum ClipboardHistoryTemporaryFlow {
    /// `reopenWindow`: started from the history window, which closes for the
    /// questions and opens again on the other history.
    static func toggle(reopenWindow: Bool = false) {
        let service = ClipboardHistoryService.shared
        let s = L10n.shared.s
        service.hideWindow()
        NSApp.activate()
        if service.isSwitchBlocked {
            guard ask(s.clipboardHistoryTemporaryEditorsTitle, s.clipboardHistoryTemporaryEditorsMessage,
                      confirm: s.clipboardHistoryTemporaryCloseAndSwitch, style: .informational) else { return }
            service.closeEditors()
            // An editor with unsaved changes asks its owner; the switch waits.
            guard !service.isSwitchBlocked else { return }
        }
        let outcome: ClipboardHistoryService.TemporarySwitch
        if let counts = service.temporaryCounts {
            guard ask(s.clipboardHistoryTemporaryEndTitle,
                      String(format: s.clipboardHistoryTemporaryEndMessageFormat, counts.entries, counts.pins),
                      confirm: s.clipboardHistoryTemporaryEndConfirm, style: .warning) else { return }
            outcome = service.endTemporary()
            if outcome == .failed { inform(s.clipboardHistoryTemporaryEndFailed) }
        } else {
            outcome = service.beginTemporary()
            if outcome == .failed { inform(s.clipboardHistoryTemporaryStartFailed) }
        }
        if outcome == .switched, reopenWindow { service.toggleWindow() }
    }

    /// Each question and notice `toggle` and `ClipboardHistoryRetentionChange`
    /// show; with `confirm`, also Cancel.
    static func alert(_ title: String, _ message: String, confirm: String?, style: NSAlert.Style) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = message
        if let confirm {
            alert.addButton(withTitle: confirm)
            alert.addButton(withTitle: L10n.shared.s.clipboardHistoryTemporaryCancel)
        }
        return alert
    }

    private static func ask(_ title: String, _ message: String, confirm: String, style: NSAlert.Style) -> Bool {
        alert(title, message, confirm: confirm, style: style).runModal() == .alertFirstButtonReturn
    }

    private static func inform(_ message: String) {
        _ = alert(L10n.shared.s.clipboardHistoryTemporaryTitle, message, confirm: nil, style: .warning).runModal()
    }
}

/// A new retention period or image space from Settings. One that keeps less
/// and deletes anything now asks first, with the count from the cleanup's
/// own pass; if nothing can be counted the setting stays and nothing goes.
enum ClipboardHistoryRetentionChange {
    static func apply(_ next: ClipboardHistoryRetentionPolicy) {
        let service = ClipboardHistoryService.shared
        let current = service.retentionPolicy
        guard next != current else { return }
        let s = L10n.shared.s
        guard let loss = service.retentionLoss(under: next) else {
            _ = ClipboardHistoryTemporaryFlow.alert(s.clipboardHistoryRetentionUnchangedTitle,
                                                    s.clipboardHistoryRetentionUncountable,
                                                    confirm: nil, style: .warning).runModal()
            return
        }
        let asks = next.lowers(from: current) && loss.entries > 0
        if asks {
            let alert = ClipboardHistoryTemporaryFlow.alert(
                s.clipboardHistoryRetentionConfirmTitle,
                String(format: s.clipboardHistoryRetentionConfirmMessageFormat, loss.entries, loss.images),
                confirm: s.clipboardHistoryRetentionConfirm, style: .warning)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let defaults = UserDefaults.standard
        if next.period != current.period {
            defaults.set(next.period.rawValue, forKey: DefaultsKey.clipboardHistoryRetentionDays)
        }
        if next.imageBudget != current.imageBudget {
            defaults.set(next.imageBudget.rawValue, forKey: DefaultsKey.clipboardHistoryImageBudgetMB)
        }
        let removed = service.applyRetention()
        if asks, removed != loss.entries {
            DiagnosticsJournal.shared.record("clipboard history retention: confirmed \(loss.entries) to delete, deleted \(removed)")
        }
    }
}

/// Edit selected text's shortcut: none until one is recorded, and Delete
/// while recording takes it away again. Its switch is the consent toggle
/// above it, so the row has none of its own.
private struct SelectedTextEditShortcutRow: View {
    @StateObject private var model = ShortcutRecorderModel(role: .selectedTextEdit)
    @ObservedObject private var hotkeys = HotkeyManager.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let s = l10n.s
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text(s.selectedTextEditShortcut)
                Spacer(minLength: 0)
                if model.shortcut.isValid {
                    ShortcutCaps(keys: model.shortcut.keyCaps)
                } else {
                    Text(s.selectedTextEditShortcutNone)
                        .foregroundStyle(.secondary)
                }
                Button(model.recording ? s.shortcutRecording : s.shortcutRecord) { model.toggle() }
            }
            if model.recording {
                Text("\(s.shortcutRecording) \(s.shortcutEscapeHint) \(s.shortcutDeleteHint)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if model.conflict {
                Text(s.shortcutConflict)
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if hotkeys.failedRoles.contains(.selectedTextEdit) {
                Text(s.shortcutFailed)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .onDisappear { model.cancel() }
    }
}

extension ClipboardHistorySeparator {
    func label(_ s: Strings) -> String {
        switch self {
        case .blankLine: return s.clipboardHistoryJoinBlankLine
        case .newline: return s.clipboardHistoryJoinNewline
        case .custom: return s.clipboardHistoryJoinCustom
        }
    }
}

extension ClipboardHistoryImageBudget {
    func label(_ s: Strings) -> String {
        guard let bytes else { return s.clipboardHistoryImageBudgetUnlimited }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }
}
