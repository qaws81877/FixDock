// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

/// Preference keys for the shell. Feature availability keeps the upstream
/// `featureAvailable.<id>` form so a later module can read the same choice.
enum DefaultsKey {
    static let language = "appLanguage"
    static let onboardingComplete = "onboardingComplete"
    static let launchAtLoginWanted = "launchAtLoginWanted"
    static let panelShortcut = "panelShortcut"
    /// Menu bar panel layout: each card's row order (comma-joined tool ids)
    /// and the rows hidden from the panel (one set for both cards).
    static let panelQuickActionsOrder = "panelQuickActionsOrder"
    static let panelOnOffOrder = "panelOnOffOrder"
    static let panelHiddenRows = "panelHiddenRows"
    /// The barcode scanner receiver's own id and Bonjour name, made once.
    static let scannerReceiverId = "scannerReceiverId"
    static let scannerReceiverName = "scannerReceiverName"
    /// Its switch (installing never turns it on), the pause, the keys after
    /// values (`ScannerLinkOutputKey` raw values) and the apps it types into.
    static let scannerReceiverEnabled = "scannerReceiverEnabled"
    static let scannerReceiverPaused = "scannerReceiverPaused"
    static let scannerReceiverFieldKey = "scannerReceiverFieldKey"
    static let scannerReceiverEndKey = "scannerReceiverEndKey"
    static let scannerReceiverAllowAllApps = "scannerReceiverAllowAllApps"
    static let scannerReceiverAllowedApps = "scannerReceiverAllowedApps"
    /// Which fields it types (`ScannerReceiverFieldChoice`), the `'` before a
    /// value of digits, and whether it keeps the received log.
    static let scannerReceiverFields = "scannerReceiverFields"
    static let scannerReceiverQuoteDigits = "scannerReceiverQuoteDigits"
    static let scannerReceiverKeepLog = "scannerReceiverKeepLog"
    static let urlCleanerEnabled = "urlCleanerEnabled"
    static let urlCleanerCustomParameters = "urlCleanerCustomParameters"
    static let urlCleanerSiteParameters = "urlCleanerSiteParameters"
    static let urlCleanerDisabledParameters = "urlCleanerDisabledParameters"
    static let quitProtectionQuitEnabled = "quitProtectionQuitEnabled"
    static let quitProtectionQuitMode = "quitProtectionQuitMode"
    static let quitProtectionQuitHoldDurationMs = "quitProtectionQuitHoldDurationMs"
    static let quitProtectionQuitDoubleIntervalMs = "quitProtectionQuitDoubleIntervalMs"
    static let quitProtectionQuitExtraModifier = "quitProtectionQuitExtraModifier"
    static let quitProtectionQuitScope = "quitProtectionQuitScope"
    static let quitProtectionQuitExceptions = "quitProtectionQuitExceptions"
    static let quitProtectionQuitShowFeedback = "quitProtectionQuitShowFeedback"
    static let quitProtectionCloseEnabled = "quitProtectionCloseEnabled"
    static let quitProtectionCloseMode = "quitProtectionCloseMode"
    static let quitProtectionCloseHoldDurationMs = "quitProtectionCloseHoldDurationMs"
    static let quitProtectionCloseDoubleIntervalMs = "quitProtectionCloseDoubleIntervalMs"
    static let quitProtectionCloseExtraModifier = "quitProtectionCloseExtraModifier"
    static let quitProtectionCloseScope = "quitProtectionCloseScope"
    static let quitProtectionCloseExceptions = "quitProtectionCloseExceptions"
    static let quitProtectionCloseShowFeedback = "quitProtectionCloseShowFeedback"
    static let quitProtectionEscapeEnabled = "quitProtectionEscapeEnabled"
    static let quitProtectionEscapeMode = "quitProtectionEscapeMode"
    static let quitProtectionEscapeHoldDurationMs = "quitProtectionEscapeHoldDurationMs"
    static let quitProtectionEscapeDoubleIntervalMs = "quitProtectionEscapeDoubleIntervalMs"
    static let quitProtectionEscapeExtraModifier = "quitProtectionEscapeExtraModifier"
    static let quitProtectionEscapeScope = "quitProtectionEscapeScope"
    static let quitProtectionEscapeExceptions = "quitProtectionEscapeExceptions"
    static let quitProtectionEscapeShowFeedback = "quitProtectionEscapeShowFeedback"
    static let cleaningModeKeepScreenVisible = "cleaningModeKeepScreenVisible"
    static let cleaningModeClickPolicy = "cleaningModeClickPolicy"
    static let textSnippetsEnabled = "textSnippetsEnabled"
    static let textSnippets = "textSnippets"
    /// The snippet library (`SnippetLibrary`), off unless turned on. Its
    /// folders and texts are in a file of their own, not in this domain.
    static let snippetLibraryEnabled = "snippetLibraryEnabled"
    static let mediaImagePreset = "mediaImagePreset"
    static let mediaOutputMode = "mediaOutputMode"
    static let mediaTool = "mediaTool"
    static let mediaVideoSizing = "mediaVideoSizing"
    static let mediaVideoPreset = "mediaVideoPreset"
    static let mediaVideoTargetMegabytes = "mediaVideoTargetMegabytes"
    static let airdropAutoZipEnabled = "airdropAutoZipEnabled"
    static let airdropAutoZipPreset = "airdropAutoZipPreset"
    /// Developer runs only: watch this folder instead of Downloads.
    static let airdropAutoZipFolderOverride = "airdropAutoZipFolderOverride"
    /// Fast Korean/English switch: the main switch and the key (`SwitchKey` raw value).
    static let inputSwitchEnabled = "inputSwitchEnabled"
    static let inputSwitchKey = "inputSwitchKey"
    /// Holding the key 0.5 s ends in English with Caps Lock flipped (on by default).
    static let inputSwitchLongPressCapsLock = "inputSwitchLongPressCapsLock"
    /// Developer runs only (argument domain): let the developer build own
    /// the HID mapping and id 60. Without it that build is inert for the tool.
    static let inputSwitchDeveloperClaim = "inputSwitchDeveloperClaim"
    /// Developer runs only (argument domain): name the permissions as macOS
    /// did before the System Settings rename, to read both eras on one Mac.
    static let permissionListNamesLegacy = "permissionListNamesLegacy"
    /// Clipboard history (upstream names). The main switch stays
    /// unregistered so enableOnFirstInstall can tell a first install from Off.
    static let layoutFixEnabled = "layoutFixEnabled"
    static let layoutFixIgnoredApps = "layoutFixIgnoredApps"
    /// Rule 3.4, the fix while a word is typed. Off unless turned on (D6).
    static let layoutFixWhileTyping = "layoutFixWhileTyping"
    /// The apps whose accessibility the layout fix switched on, by process
    /// and launch time, set back at the next start after a crash.
    static let layoutFixTextAccess = "layoutFixTextAccess"
    /// Argument domain only: lets a developer build run the layout fix
    /// beside the installed app, which would otherwise fix a word twice.
    static let layoutFixDeveloperClaim = "layoutFixDeveloperClaim"
    /// The shortcut that turns the layout fix on or off, and its switch.
    static let layoutFixToggleShortcut = "layoutFixToggleShortcut"
    static let layoutFixToggleShortcutEnabled = "layoutFixToggleShortcutEnabled"
    /// Changes and ⌘Z reverts per day (`LayoutFixTally`), on this Mac only.
    static let layoutFixTally = "layoutFixTally"
    static let clipboardHistoryEnabled = "clipboardHistoryEnabled"
    static let clipboardHistoryShortcut = "clipboardHistoryShortcut"
    static let clipboardHistoryShortcutEnabled = "clipboardHistoryShortcutEnabled"
    /// Days, 0 for forever (`ClipboardHistoryRetention`).
    static let clipboardHistoryRetentionDays = "clipboardHistoryRetentionDays"
    static let clipboardHistoryIgnoredApps = "clipboardHistoryIgnoredApps"
    static let clipboardHistoryImageBudgetMB = "clipboardHistoryImageBudgetMB"
    static let clipboardHistoryRecordsMedia = "clipboardHistoryRecordsMedia"
    /// Several texts pasted together (`ClipboardHistoryJoin`): the separator
    /// (`ClipboardHistorySeparator` raw value), the custom one, whether it
    /// gets its own line, and whether lines are trimmed.
    static let clipboardHistoryJoinSeparator = "clipboardHistoryJoinSeparator"
    static let clipboardHistoryJoinCustom = "clipboardHistoryJoinCustom"
    static let clipboardHistoryJoinCustomOwnLine = "clipboardHistoryJoinCustomOwnLine"
    static let clipboardHistoryJoinTrimsLines = "clipboardHistoryJoinTrimsLines"
    /// Text in images (off by default): read pictures' text for search. It
    /// counts as on only beside the date its consent sheet was confirmed.
    static let clipboardHistoryImageText = "clipboardHistoryImageText"
    static let clipboardHistoryImageTextConsentAt = "clipboardHistoryImageTextConsentAt"
    /// Add new screenshots (off by default): screenshots macOS saves from
    /// now on go into the history. It counts as on only beside the date its
    /// consent sheet was confirmed.
    static let clipboardHistoryScreenshotFolder = "clipboardHistoryScreenshotFolder"
    static let clipboardHistoryScreenshotFolderConsentAt = "clipboardHistoryScreenshotFolderConsentAt"
    /// Developer runs only, read from the launch arguments: watch this
    /// folder instead of the screenshot folder.
    static let clipboardHistoryScreenshotFolderOverride = "clipboardHistoryScreenshotFolderOverride"
    /// Keep formatting (off by default): a copied text keeps the RTF and HTML
    /// it came with, for Paste with Original Formatting. It counts as on only
    /// beside the date its consent sheet was confirmed.
    static let clipboardHistoryFormatting = "clipboardHistoryFormatting"
    static let clipboardHistoryFormattingConsentAt = "clipboardHistoryFormattingConsentAt"
    /// Edit selected text (off by default): its shortcut opens the text
    /// selected in the app in front in the text editor. It counts as on only
    /// beside the date its consent sheet was confirmed. The shortcut has no
    /// default key.
    static let selectedTextEdit = "selectedTextEdit"
    static let selectedTextEditConsentAt = "selectedTextEditConsentAt"
    static let selectedTextEditShortcut = "selectedTextEditShortcut"
    /// Finder folders (off by default): registered folders list their newest
    /// files in the history window. It counts as on only beside the date its
    /// consent sheet was confirmed.
    static let clipboardHistoryRecentFolders = "clipboardHistoryRecentFolders"
    static let clipboardHistoryRecentFoldersConsentAt = "clipboardHistoryRecentFoldersConsentAt"
    /// Link previews (off by default): a copied https link gets its page's
    /// title and icon from the network. It counts as on only beside the date
    /// its consent sheet was confirmed.
    static let clipboardHistoryLinkPreview = "clipboardHistoryLinkPreview"
    static let clipboardHistoryLinkPreviewConsentAt = "clipboardHistoryLinkPreviewConsentAt"
    /// Quick cycle paste (off by default): pressing the history shortcut's key
    /// again while its modifiers are held cycles through the history, and
    /// letting go pastes. It counts as on only beside the date its consent
    /// sheet was confirmed.
    static let clipboardHistoryQuickCycle = "clipboardHistoryQuickCycle"
    static let clipboardHistoryQuickCycleConsentAt = "clipboardHistoryQuickCycleConsentAt"
    /// Standardized paths the cleaner never removes.
    static let cleanerExceptions = "cleanerExceptions"
    static let mediaImageFormat = "mediaImageFormat"
    static let mediaImageMaxDimension = "mediaImageMaxDimension"
    static let mediaImageMetadata = "mediaImageMetadata"
    static let screenshotOverlayShortcut = "screenshotOverlayShortcut"
    static let screenshotOverlayShortcutEnabled = "screenshotOverlayShortcutEnabled"
    static let screenshotFullScreenShortcut = "screenshotFullScreenShortcut"
    static let screenshotFullScreenShortcutEnabled = "screenshotFullScreenShortcutEnabled"
    /// Folder path for saved captures; empty means the Desktop.
    static let screenshotSaveFolder = "screenshotSaveFolder"
    /// Auto-save: every capture written to the folder as it is taken. Off,
    /// a file is written only from the pin's Save.
    static let screenshotSaveToFile = "screenshotSaveToFile"
    static let screenshotCopyToClipboard = "screenshotCopyToClipboard"
    /// "Pin the capture on screen". The legacy key name is kept so no
    /// defaults migration is needed.
    static let screenshotShowPreview = "screenshotShowPreview"
    /// The recorder preview's corner.
    static let screenshotPreviewPosition = "screenshotPreviewPosition"
    /// `ScreenshotSupport.ColorFormat` raw value for the overlay loupe and C.
    static let screenshotColorFormat = "screenshotColorFormat"
    /// Whether each overlay session starts with the regular loupe on.
    static let screenshotLoupeAtStart = "screenshotLoupeAtStart"
    /// Focus beep when a drag starts and shutter when a capture is taken.
    static let screenshotCaptureSounds = "screenshotCaptureSounds"
    /// Selection corners snap to nearby horizontal and vertical lines.
    static let screenshotSnapToLines = "screenshotSnapToLines"
    /// Last region per display, `[displayID: "x,y,w,h"]` in display points.
    static let screenshotLastRegions = "screenshotLastRegions"
    /// The editor's rail order (comma-separated tool ids), each tool's own
    /// key (`tool=<shortcut>` pairs) and whether keys pick tools at all.
    static let screenshotToolOrder = "screenshotToolOrder"
    static let screenshotToolShortcuts = "screenshotToolShortcuts"
    static let screenshotToolShortcutsEnabled = "screenshotToolShortcutsEnabled"
    /// The editor's backdrop and watermark in use, and the saved presets of
    /// each, as JSON. Picked pictures are stored as paths only.
    static let screenshotBackdropStyle = "screenshotBackdropStyle"
    static let screenshotBackdropPresets = "screenshotBackdropPresets"
    static let screenshotWatermarkStyle = "screenshotWatermarkStyle"
    static let screenshotWatermarkPresets = "screenshotWatermarkPresets"
    /// The editor's last tool, colour, line width and text size, so the next
    /// capture opens with them. Read through the sanitizers.
    static let screenshotEditorTool = "screenshotEditorTool"
    static let screenshotEditorColor = "screenshotEditorColor"
    static let screenshotEditorStroke = "screenshotEditorStroke"
    static let screenshotEditorTextSize = "screenshotEditorTextSize"
    /// The blur area's last level, style and text only choice, the
    /// spotlight dim, arrow style, sticker and annotation shadows. Level and
    /// dim are registered below, because 0 from double(forKey:) is a valid
    /// dim and would hide the 0.5 default.
    static let screenshotEditorBlurLevel = "screenshotEditorBlurLevel"
    static let screenshotEditorBlurStyle = "screenshotEditorBlurStyle"
    static let screenshotEditorBlurTextOnly = "screenshotEditorBlurTextOnly"
    static let screenshotEditorSpotlightDim = "screenshotEditorSpotlightDim"
    static let screenshotEditorArrowStyle = "screenshotEditorArrowStyle"
    static let screenshotEditorSticker = "screenshotEditorSticker"
    static let screenshotEditorAnnotationShadows = "screenshotEditorAnnotationShadows"

    // Screen recorder (7.7 A+B). Names as upstream where upstream had them.
    static let recorderCountdown = "recorderCountdown"
    /// The editor's export quality; the take master is always `.high`.
    static let recorderQuality = "recorderQuality"
    static let recorderFrameRate = "recorderFrameRate"
    static let recorderSystemAudio = "recorderSystemAudio"
    static let recorderMicrophone = "recorderMicrophone"
    /// Set once the process tap has heard sound through a whole recording,
    /// so the tap's sound is written instead of the stream's.
    static let recorderSystemAudioTapVerified = "recorderSystemAudioTapVerified"
    static let recorderPointerTrack = "recorderPointerTrack"
    static let recorderTypingTrack = "recorderTypingTrack"

    // Screen recorder editor (7.7 C). Names as upstream.
    static let recorderAutomaticZoom = "recorderAutomaticZoom"
    static let recorderGIFSize = "recorderGIFSize"
    static let recorderGIFFrameRate = "recorderGIFFrameRate"
    static let recorderEditorPresets = "recorderEditorPresets"

    // Self-update. The last three stay unregistered: absent means never.
    static let updateAutomaticChecks = "updateAutomaticChecks"
    static let updateShowNotesBeforeInstall = "updateShowNotesBeforeInstall"
    static let updateLastCheckedAt = "updateLastCheckedAt"
    /// "X.Y.Z" that failed to start here; banner and dot stay off for it.
    static let updateQuietVersion = "updateQuietVersion"
    /// "X.Y.Z", the newest version whose what's new was shown here, or passed
    /// over on a first install (`Changelog.whatsNew`).
    static let whatsNewShownVersion = "whatsNewShownVersion"

    static func featureAvailable(_ id: String) -> String { "featureAvailable.\(id)" }
}

enum Defaults {
    static func register() {
        UserDefaults.standard.register(defaults: [
            DefaultsKey.onboardingComplete: false,
            DefaultsKey.launchAtLoginWanted: false,
            // Empty: the default order, nothing hidden. Read through
            // PanelLayout, which sanitizes whatever is stored.
            DefaultsKey.panelQuickActionsOrder: "",
            DefaultsKey.panelOnOffOrder: "",
            DefaultsKey.panelHiddenRows: "",
            // The service reads these with bool(forKey:) and double(forKey:),
            // which see registered values but not @AppStorage defaults. The
            // Enabled keys stay unregistered so enableOnFirstInstall can
            // tell a first install from a saved Off.
            DefaultsKey.quitProtectionQuitShowFeedback: true,
            DefaultsKey.quitProtectionCloseShowFeedback: true,
            DefaultsKey.quitProtectionEscapeShowFeedback: true,
            DefaultsKey.quitProtectionQuitHoldDurationMs: QuitProtectionSupport.defaultHoldDurationMilliseconds,
            DefaultsKey.quitProtectionCloseHoldDurationMs: QuitProtectionSupport.defaultHoldDurationMilliseconds,
            DefaultsKey.quitProtectionEscapeHoldDurationMs: QuitProtectionSupport.defaultHoldDurationMilliseconds,
            DefaultsKey.quitProtectionQuitDoubleIntervalMs: QuitProtectionSupport.defaultDoublePressIntervalMilliseconds,
            DefaultsKey.quitProtectionCloseDoubleIntervalMs: QuitProtectionSupport.defaultDoublePressIntervalMilliseconds,
            DefaultsKey.quitProtectionEscapeDoubleIntervalMs: QuitProtectionSupport.defaultDoublePressIntervalMilliseconds,
            // A list someone emptied is saved as an empty one, so the browsers
            // do not come back.
            DefaultsKey.quitProtectionEscapeExceptions: QuitProtectionSupport.browserNames.keys.sorted(),
            DefaultsKey.inputSwitchLongPressCapsLock: true,
            DefaultsKey.clipboardHistoryShortcutEnabled: true,
            DefaultsKey.clipboardHistoryRetentionDays: ClipboardHistoryRetention.default.rawValue,
            DefaultsKey.clipboardHistoryIgnoredApps: [String](),
            DefaultsKey.layoutFixIgnoredApps: [String](),
            DefaultsKey.scannerReceiverFieldKey: ScannerLinkOutputKey.tab.rawValue,
            DefaultsKey.scannerReceiverEndKey: ScannerLinkOutputKey.enter.rawValue,
            DefaultsKey.scannerReceiverAllowedApps: [String](),
            DefaultsKey.scannerReceiverFields: ScannerReceiverFieldChoice.both.rawValue,
            DefaultsKey.scannerReceiverKeepLog: true,
            DefaultsKey.layoutFixToggleShortcutEnabled: true,
            DefaultsKey.clipboardHistoryImageBudgetMB: ClipboardHistoryImageBudget.default.rawValue,
            DefaultsKey.clipboardHistoryRecordsMedia: true,
            DefaultsKey.screenshotOverlayShortcutEnabled: true,
            DefaultsKey.screenshotFullScreenShortcutEnabled: true,
            DefaultsKey.screenshotSaveToFile: false,
            DefaultsKey.screenshotCopyToClipboard: true,
            DefaultsKey.screenshotShowPreview: true,
            DefaultsKey.screenshotPreviewPosition: ScreenshotSupport.PreviewPosition.bottomRight.rawValue,
            DefaultsKey.screenshotColorFormat: ScreenshotSupport.ColorFormat.default.rawValue,
            DefaultsKey.screenshotLoupeAtStart: true,
            DefaultsKey.screenshotCaptureSounds: true,
            DefaultsKey.screenshotSnapToLines: true,
            DefaultsKey.screenshotEditorBlurLevel: ScreenshotSupport.BlurStrength.defaultLevel,
            DefaultsKey.screenshotEditorSpotlightDim: Double(ScreenshotSupport.defaultSpotlightDim),
            // The editor reads these through UserDefaults as well as @AppStorage.
            DefaultsKey.screenshotToolOrder: ScreenshotSupport.Tool.defaultOrderStorage,
            DefaultsKey.screenshotToolShortcutsEnabled: true,
            DefaultsKey.screenshotToolShortcuts: "",
            DefaultsKey.screenshotBackdropStyle: "",
            DefaultsKey.screenshotBackdropPresets: "[]",
            DefaultsKey.screenshotWatermarkStyle: "",
            DefaultsKey.screenshotWatermarkPresets: "[]",
            // Screen recorder (7.7 A+B).
            DefaultsKey.recorderCountdown: ScreenRecorderSupport.defaultCountdown,
            DefaultsKey.recorderQuality: RecorderSupport.Quality.balanced.rawValue,
            DefaultsKey.recorderFrameRate: 60,
            DefaultsKey.recorderSystemAudio: true,
            DefaultsKey.recorderMicrophone: false,
            DefaultsKey.recorderPointerTrack: true,
            DefaultsKey.recorderTypingTrack: false,
            // Screen recorder editor (7.7 C).
            DefaultsKey.recorderAutomaticZoom: true,
            DefaultsKey.recorderGIFSize: RecorderSupport.GIFSize.medium.rawValue,
            DefaultsKey.recorderGIFFrameRate: 12,
            DefaultsKey.recorderEditorPresets: Data(),
            DefaultsKey.updateAutomaticChecks: true,
            DefaultsKey.updateShowNotesBeforeInstall: true,
        ])
    }
}
