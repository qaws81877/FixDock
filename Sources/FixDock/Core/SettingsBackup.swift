// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

/// Settings › Advanced › Settings backup: which keys travel, the file format,
/// and parsing a file someone picked. Pure; the panels, alerts and the writes
/// to UserDefaults live in `AdvancedSettings.swift`.
///
/// The file is an XML property list because the domain holds Data
/// (`textSnippets`), dates and reals, which JSON cannot carry as they are.
/// Beside the settings it carries the layout fix's added words, which live
/// in `LayoutFix.json`, not in the domain (owner, 2026-11-23: added words
/// only, not the undo counts).
///
/// A preset is the same file with the configuration only, for a colleague:
/// it says so in `scope`, which a full backup leaves out, so full backups
/// stay as they were and an older FixDock reads a preset as a backup with
/// no words, which leaves the words alone.
enum SettingsBackup {
    static let format = "fixdock-settings"
    static let formatVersion = 1

    enum Scope: String {
        /// Every portable key and the layout fix's words.
        case full
        /// Which tools are on, their options, shortcuts and the panel
        /// layout: none of `personalKeys`, no words.
        case preset
    }

    /// State of this install or this Mac, not a choice someone made.
    static let excludedKeys: Set<String> = [
        // First-run state of this install.
        DefaultsKey.onboardingComplete,
        // Mirrors the login item macOS registered on this Mac.
        DefaultsKey.launchAtLoginWanted,
        // Update bookkeeping.
        DefaultsKey.updateLastCheckedAt,
        DefaultsKey.updateQuietVersion,
        DefaultsKey.whatsNewShownVersion,
        // Stands in for a system audio grant that belongs to this Mac.
        DefaultsKey.recorderSystemAudioTapVerified,
        // Keyed by this Mac's display ids.
        DefaultsKey.screenshotLastRegions,
        // Processes running on this Mac.
        DefaultsKey.layoutFixTextAccess,
        // How the layout fix did on this Mac.
        DefaultsKey.layoutFixTally,
        // Developer-run arguments.
        DefaultsKey.airdropAutoZipFolderOverride,
        DefaultsKey.inputSwitchDeveloperClaim,
        DefaultsKey.layoutFixDeveloperClaim,
        DefaultsKey.permissionListNamesLegacy,
        // This Mac's scanner receiver: the id a paired phone knows it by and
        // the name it shows on the network. Another Mac makes its own.
        DefaultsKey.scannerReceiverId,
        DefaultsKey.scannerReceiverName,
        // Consent given on this Mac (D-003): a backup or preset never turns
        // reading text in images on without its consent sheet.
        DefaultsKey.clipboardHistoryImageText,
        DefaultsKey.clipboardHistoryImageTextConsentAt,
        DefaultsKey.clipboardHistoryScreenshotFolder,
        DefaultsKey.clipboardHistoryScreenshotFolderConsentAt,
        DefaultsKey.clipboardHistoryFormatting,
        DefaultsKey.clipboardHistoryFormattingConsentAt,
        DefaultsKey.selectedTextEdit,
        DefaultsKey.selectedTextEditConsentAt,
        DefaultsKey.clipboardHistoryRecentFolders,
        DefaultsKey.clipboardHistoryRecentFoldersConsentAt,
        DefaultsKey.clipboardHistoryLinkPreview,
        DefaultsKey.clipboardHistoryLinkPreviewConsentAt,
        DefaultsKey.clipboardHistoryQuickCycle,
        DefaultsKey.clipboardHistoryQuickCycleConsentAt,
    ]

    /// AppKit and other system frameworks write window frames, panel sizes
    /// and last folders into the app's own domain (`NSWindow Frame …`,
    /// `NSNavPanelExpandedSizeForOpenMode`, `NSOSPLastRootDirectory`).
    static let excludedPrefixes = ["NS", "Apple", "com.apple."]

    /// What a person wrote, picked or collected, and who this install is:
    /// a full backup carries them, a preset never does.
    static let personalKeys: Set<String> = [
        // Snippet bodies.
        DefaultsKey.textSnippets,
        // Apps the person left out or picked.
        DefaultsKey.layoutFixIgnoredApps,
        DefaultsKey.clipboardHistoryIgnoredApps,
        DefaultsKey.scannerReceiverAllowedApps,
        DefaultsKey.quitProtectionQuitExceptions,
        DefaultsKey.quitProtectionCloseExceptions,
        DefaultsKey.quitProtectionEscapeExceptions,
        // Sites by host name, which can be internal addresses.
        DefaultsKey.urlCleanerSiteParameters,
        // Paths on this Mac.
        DefaultsKey.cleanerExceptions,
        DefaultsKey.screenshotSaveFolder,
        // Picked pictures (by path), watermark text and named presets.
        DefaultsKey.screenshotBackdropStyle,
        DefaultsKey.screenshotBackdropPresets,
        DefaultsKey.screenshotWatermarkStyle,
        DefaultsKey.screenshotWatermarkPresets,
        DefaultsKey.recorderEditorPresets,
    ]

    private static let availabilityPrefix = DefaultsKey.featureAvailable("")

    static func isPortable(_ key: String, in scope: Scope = .full) -> Bool {
        guard !excludedKeys.contains(key), !excludedPrefixes.contains(where: { key.hasPrefix($0) }) else { return false }
        switch scope {
        case .full: return true
        case .preset: return !personalKeys.contains(key)
        }
    }

    /// `domain` is the app's whole persistent domain; only what `scope`
    /// carries goes into the file.
    static func exportData(_ scope: Scope, domain: [String: Any], layoutFixWords: [LayoutFixWord],
                           appVersion: String, exportedAt: Date) throws -> Data {
        var document: [String: Any] = [
            "format": format,
            "formatVersion": formatVersion,
            "appVersion": appVersion,
            "exportedAt": exportedAt,
            "settings": domain.filter { isPortable($0.key, in: scope) },
        ]
        switch scope {
        case .full:
            document[layoutFixWordsKey] = layoutFixWords.map { ["text": $0.text, "kind": $0.kind.rawValue] }
        case .preset:
            document[scopeKey] = scope.rawValue
        }
        return try PropertyListSerialization.data(fromPropertyList: document, format: .xml, options: 0)
    }

    /// "FixDock-Settings-2026-11-06.plist" or "FixDock-Preset-2026-11-06.plist",
    /// for the save panel.
    static func exportFileName(_ scope: Scope, on date: Date) -> String {
        let kind = switch scope {
        case .full: "Settings"
        case .preset: "Preset"
        }
        return "FixDock-\(kind)-\(stamp(date, "yyyy-MM-dd")).plist"
    }

    /// The automatic copy written before an import, one per second at most.
    static func safetyFileName(at date: Date) -> String {
        "FixDock-Settings-before-import-\(stamp(date, "yyyy-MM-dd-HHmmss")).plist"
    }

    private static func stamp(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    /// A parsed backup, already split so plain keys and tool availability
    /// cannot be written the same way: availability goes only through
    /// `FeatureRuntime.setAvailable`.
    struct Contents {
        let scope: Scope
        /// Portable keys other than availability, as they were in the file.
        /// For a preset, never one of `personalKeys`, whatever the file held.
        let plain: [String: Any]
        /// `AppFeature` raw value to installed.
        let availability: [String: Bool]
        /// nil for a preset or a file from before the word lists: the words
        /// stay as they are.
        let layoutFixWords: [LayoutFixWord]?
    }

    private static let layoutFixWordsKey = "layoutFixWords"
    private static let scopeKey = "scope"

    enum ParseError: Error, Equatable {
        case notPropertyList
        case notFixDockSettings
        case unsupportedVersion
    }

    static func parse(_ data: Data) -> Result<Contents, ParseError> {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let document = plist as? [String: Any]
        else { return .failure(.notPropertyList) }
        guard document["format"] as? String == format,
              let settings = document["settings"] as? [String: Any]
        else { return .failure(.notFixDockSettings) }
        // No scope is a full backup; one this FixDock does not know came
        // from a newer one.
        guard document["formatVersion"] as? Int == formatVersion,
              let scope = (document[scopeKey] as? String).map(Scope.init(rawValue:)) ?? .full
        else { return .failure(.unsupportedVersion) }
        var plain: [String: Any] = [:]
        var availability: [String: Bool] = [:]
        for (key, value) in settings where isPortable(key, in: scope) {
            if key.hasPrefix(availabilityPrefix) {
                if let installed = value as? Bool {
                    availability[String(key.dropFirst(availabilityPrefix.count))] = installed
                }
            } else {
                plain[key] = value
            }
        }
        let words = scope == .preset ? nil : (document[layoutFixWordsKey] as? [[String: Any]]).map { entries in
            entries.compactMap { entry -> LayoutFixWord? in
                guard let text = entry["text"] as? String,
                      let kind = (entry["kind"] as? String).flatMap(LayoutFixWord.Kind.init(rawValue:)) else { return nil }
                return LayoutFixWord(text: text, kind: kind)
            }
        }
        return .success(Contents(scope: scope, plain: plain, availability: availability, layoutFixWords: words))
    }
}
