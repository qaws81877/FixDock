// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Combine
import Foundation

extension Notification.Name {
    static let fixDockLanguageChanged = Notification.Name("fixDockLanguageChanged")
}

/// Languages the shell ships. English is the fallback. Korean follows the
/// system language on first launch.
enum AppLanguage: String, CaseIterable, Identifiable {
    case enUS = "en-US"
    case ko = "ko"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .enUS: return "English"
        case .ko: return "한국어"
        }
    }

    static var systemDefault: AppLanguage {
        let preferred = Locale.preferredLanguages.first ?? "en"
        if preferred.lowercased().hasPrefix("ko") { return .ko }
        return .enUS
    }
}

final class L10n: ObservableObject {
    static let shared = L10n()

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: DefaultsKey.language)
            NotificationCenter.default.post(name: .fixDockLanguageChanged, object: nil)
        }
    }

    var s: Strings { Strings.localized(language) }

    private init() {
        if let raw = UserDefaults.standard.string(forKey: DefaultsKey.language),
           let saved = AppLanguage(rawValue: raw) {
            language = saved
        } else {
            language = .systemDefault
        }
    }
}

/// The privacy list names as the running System Settings shows them. Each
/// rename has its own threshold; Screen Recording has none because its
/// current name covers every supported macOS. Decided once per process.
///
/// Every Korean name and grant form ends in a final consonant (사용, 접근,
/// 녹음, 권한), so the particles in the table (을/이/에서) fit both eras. A
/// rename to a vowel-final name must re-check every Korean entry.
struct PermissionListNames {
    let accessibility: String
    let screenRecording: String
    let fullDiskAccess: String
    /// Korean running text names a grant with 권한 exactly once.
    private let grantWord: String?

    var accessibilityGrant: String { grant(accessibility) }
    var screenRecordingGrant: String { grant(screenRecording) }
    var fullDiskAccessGrant: String { grant(fullDiskAccess) }

    private func grant(_ name: String) -> String {
        guard let word = grantWord, !name.hasSuffix(word) else { return name }
        return name + " " + word
    }

    static let en = PermissionListNames(
        accessibility: renamed(since: 27, from: "Accessibility", to: "Device Control and Data Access"),
        screenRecording: "Screen & System Audio Recording",
        fullDiskAccess: "Full Disk Access",
        grantWord: nil)

    static let ko = PermissionListNames(
        accessibility: renamed(since: 27, from: "손쉬운 사용", to: "기기 제어 및 데이터 접근"),
        screenRecording: "화면 및 시스템 오디오 녹음",
        fullDiskAccess: renamed(since: 27, from: "전체 디스크 접근", to: "전체 디스크 접근 권한"),
        grantWord: "권한")

    private static let forcesLegacy = AppInfo.isDeveloperBuild
        && UserDefaults.standard.bool(forKey: DefaultsKey.permissionListNamesLegacy)

    private static func renamed(since major: Int, from old: String, to new: String) -> String {
        let renamed = !forcesLegacy && ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: major, minorVersion: 0, patchVersion: 0))
        return renamed ? new : old
    }
}

private let enNames = PermissionListNames.en

struct Strings {
    let statusTooltip: String
    let menuSettings: String
    let menuQuit: String
    let menuEdit: String
    let menuUndo: String
    let menuRedo: String
    let menuCut: String
    let menuCopy: String
    let menuPaste: String
    let menuSelectAll: String
    let panelEmptyTitle: String
    let panelEmptyBody: String
    let tabGeneral: String
    let tabFeatures: String
    let tabShortcut: String
    let tabPermissions: String
    let tabAbout: String
    let languageTitle: String
    let languageCaption: String
    let launchAtLogin: String
    let launchAtLoginCaption: String
    let launchAtLoginNeedsApplications: String
    let launchAtLoginNeedsApproval: String
    let relaunch: String
    let featuresIntro: String
    let featuresInstall: String
    let featuresRemove: String
    let featuresInstallAll: String
    let featuresRemoveAll: String
    let featuresRestartTitle: String
    let featuresRestartButton: String
    let groupFiles: String
    let groupKeyboard: String
    let groupTools: String
    let featureURLCleanerName: String
    let featureURLCleanerSummary: String
    let featureQuitProtectionName: String
    let featureQuitProtectionSummary: String
    let featureCleaningModeName: String
    let featureCleaningModeSummary: String
    let featureSnippetsName: String
    let featureSnippetsSummary: String
    let featureAirDropName: String
    let featureAirDropSummary: String
    let featureCleanerName: String
    let featureCleanerSummary: String
    let featureScreenshotName: String
    let featureScreenshotSummary: String
    let featureRecorderName: String
    let featureRecorderSummary: String
    let urlCleanerEnable: String
    let urlCleanerEnableCaption: String
    let urlCleanerLocalNote: String
    let urlCleanerActiveNow: String
    let urlCleanerRulesTitle: String
    let urlCleanerRulesAddSite: String
    let urlCleanerRulesAddButton: String
    let urlCleanerRulesCaption: String
    let urlCleanerRulesCoverageCaption: String
    let urlCleanerRulesParameterPlaceholder: String
    let urlCleanerRulesMatchCaption: String
    let urlCleanerRulesRestoreSiteButton: String
    let urlCleanerRulesRemoveSiteButton: String
    let urlCleanerRulesRemoveButton: String
    let urlCleanerRulesCountSingular: String
    let urlCleanerRulesCountPluralFormat: String
    let urlCleanerRulesAllSites: String
    let urlCleanerManualTitle: String
    let urlCleanerInputPlaceholder: String
    let urlCleanerClearButton: String
    let urlCleanerPasteButton: String
    let urlCleanerCopyButton: String
    let urlCleanerOutputPlaceholder: String
    let urlCleanerCopied: String
    let urlCleanerNoURL: String
    let urlCleanerNoChange: String
    let urlCleanerCleaned: String
    let urlCleanerRemovedFormat: String
    let disclosureExpanded: String
    let disclosureCollapsed: String
    let quitProtectionIntro: String
    let quitProtectionAccessibilityCaption: String
    let quitProtectionNeedsAccessibility: String
    let quitProtectionActiveNow: String
    let quitProtectionEnabled: String
    let quitProtectionEnabledCaption: String
    let quitProtectionEscapeEnabled: String
    let quitProtectionEscapeCaption: String
    let quitProtectionEscapeLimits: String
    let quitProtectionMode: String
    let quitProtectionHold: String
    let quitProtectionDoublePress: String
    let quitProtectionExtraModifier: String
    let quitProtectionHoldDuration: String
    let quitProtectionDoublePressInterval: String
    let quitProtectionModifier: String
    let quitProtectionAppScope: String
    let quitProtectionAllApps: String
    let quitProtectionSelectedOnly: String
    let quitProtectionAllExceptSelected: String
    let quitProtectionExceptions: String
    let quitProtectionNoExceptions: String
    let quitProtectionAddApp: String
    let quitProtectionRemoveApp: String
    let quitProtectionFeedback: String
    let quitProtectionHoldQuitHUDFormat: String
    let quitProtectionHoldCloseHUDFormat: String
    let quitProtectionHoldEscapeHUDFormat: String
    let quitProtectionDoubleQuitHUDFormat: String
    let quitProtectionDoubleCloseHUDFormat: String
    let quitProtectionDoubleEscapeHUDFormat: String
    let quitProtectionExtraQuitHUDFormat: String
    let quitProtectionExtraCloseHUDFormat: String
    let quitProtectionExtraEscapeHUDFormat: String
    let quitProtectionCancelHint: String
    let quitProtectionEscapeHeldHint: String
    let quitProtectionShiftKey: String
    let quitProtectionOptionKey: String
    let quitProtectionControlKey: String
    let permissionNeededNow: String
    let cleaningModeStartNow: String
    let cleaningModePanelCaption: String
    let cleaningModeUnlockCaption: String
    let cleaningModeNeedsAccessibility: String
    let cleaningModeOverlayTitle: String
    let cleaningModeOverlaySubtitle: String
    let cleaningModeOverlayUnlock: String
    let cleaningModeOverlayMouseHint: String
    let cleaningModeKeepScreenVisibleToggle: String
    let cleaningModeKeepScreenVisibleCaption: String
    let cleaningModeClickPolicyTitle: String
    let cleaningModeClickPolicyAllow: String
    let cleaningModeClickPolicyHold: String
    let cleaningModeClickPolicyBlock: String
    let cleaningModeClickPolicyCaption: String
    let cleaningModeOverlayHoldUnlock: String
    let cleaningModeOverlayAutoUnlockHint: String
    let snippetsEnable: String
    let snippetsEnableCaption: String
    let snippetsSecureNote: String
    let snippetsNeedsAccessibility: String
    let snippetsActiveNow: String
    let keyTapSecureInputFormat: String
    let keyTapSecureInputExitedFormat: String
    let keyTapUnknownApp: String
    let keyTapStartFailed: String
    let keyTapCleaningStartFailed: String
    let keyTapParked: String
    let keyTapStopped: String
    let keyTapCleaningSecureInputFormat: String
    let feedbackButton: String
    let feedbackTitle: String
    let feedbackCaption: String
    let feedbackCommentPrompt: String
    let feedbackPreviewLabel: String
    let feedbackCopyButton: String
    let feedbackCopied: String
    let feedbackClose: String
    let feedbackSectionCaption: String
    let feedbackKindBug: String
    let feedbackKindIdea: String
    let feedbackIdeaPrompt: String
    let feedbackIncludeTechInfo: String
    let feedbackIdeaNotice: String
    let feedbackSendButton: String
    let feedbackSending: String
    let feedbackSent: String
    let feedbackSendFailed: String
    let snippetsUnreadable: String
    let snippetsAddButton: String
    let snippetsNewTitle: String
    let snippetsEditTitle: String
    let snippetsNameLabel: String
    let snippetsNamePlaceholder: String
    let snippetsTriggerLabel: String
    let snippetsTriggerPlaceholder: String
    let snippetsReplacementLabel: String
    let snippetsExpansionLabel: String
    let snippetsExpansionImmediate: String
    let snippetsExpansionDelimiter: String
    let snippetsIgnoreCaseLabel: String
    let snippetsVariablesHint: String
    let snippetsVariablesCaption: String
    let snippetsEmptyList: String
    let snippetsDuplicateTrigger: String
    let snippetsTriggerTooShort: String
    let snippetsDeleteButton: String
    let snippetsSaveButton: String
    let snippetsCancelButton: String
    let snippetsCountFormat: String
    let snippetsCountSingularFormat: String
    let snippetsKoreanVariablesHint: String
    let snippetsCursorHint: String
    let snippetsShareTitle: String
    let snippetsShareCaption: String
    let snippetsExportButton: String
    let snippetsImportButton: String
    let snippetsExportFailed: String
    let snippetsImportInvalid: String
    let snippetsImportNewer: String
    let snippetsImportConfirmTitleFormat: String
    let snippetsImportAddedFormat: String
    let snippetsImportOffFormat: String
    let snippetsImportSameFormat: String
    let snippetsImportSkippedFormat: String
    let snippetsImportKeepsFormat: String
    let snippetsImportConfirm: String
    let snippetsImportNothing: String
    let snippetsImportSafetyFailed: String
    let snippetLibraryTitle: String
    let snippetLibraryEnable: String
    let snippetLibraryEnableCaption: String
    let snippetLibraryOpenButton: String
    let snippetLibraryPanelCaption: String
    let snippetLibrarySearchPlaceholder: String
    let snippetLibraryFoldersHeader: String
    let snippetLibraryNewFolder: String
    let snippetLibraryRenameFolder: String
    let snippetLibraryDeleteFolder: String
    let snippetLibraryMoveUp: String
    let snippetLibraryMoveDown: String
    let snippetLibraryFolderNameLabel: String
    let snippetLibraryNewItem: String
    let snippetLibraryEditItem: String
    let snippetLibraryPaste: String
    let snippetLibraryItemTitleLabel: String
    let snippetLibraryItemTextLabel: String
    let snippetLibraryItemFolderLabel: String
    let snippetLibraryNameEmpty: String
    let snippetLibraryTooLongFormat: String
    let snippetLibraryNameDuplicate: String
    let snippetLibraryCharacterCountFormat: String
    let snippetLibraryEmptyNoFolders: String
    let snippetLibraryEmptyFolder: String
    let snippetLibraryNoMatchesFormat: String
    let snippetLibraryUnreadable: String
    let snippetLibrarySaveFailed: String
    let snippetLibraryDeleteFolderTitleFormat: String
    let snippetLibraryDeleteFolderMessageFormat: String
    let snippetLibraryDeleteItemTitleFormat: String
    let snippetLibraryDeleteItemMessage: String
    let snippetLibraryPasteHint: String
    let featureMediaName: String
    let featureMediaSummary: String
    let mediaIntro: String
    let mediaImageSection: String
    let mediaPresetLabel: String
    let mediaPresetLow: String
    let mediaPresetMedium: String
    let mediaPresetHigh: String
    let mediaPresetLowCaption: String
    let mediaPresetMediumCaption: String
    let mediaPresetHighCaption: String
    let mediaOutputLabel: String
    let mediaOutputZip: String
    let mediaOutputFiles: String
    let mediaOutputZipCaption: String
    let mediaZipResultFormat: String
    let mediaZipResultSingularFormat: String
    let mediaErrorZip: String
    let mediaLocalNote: String
    let mediaMoreOptions: String
    let mediaToolImage: String
    let mediaToolVideo: String
    let mediaVideoSection: String
    let mediaSizingLabel: String
    let mediaSizingResolution: String
    let mediaSizingFileSize: String
    let mediaVideoLowCaption: String
    let mediaVideoMediumCaption: String
    let mediaVideoHighCaption: String
    let mediaTargetSizeLabel: String
    let mediaMegabytesUnit: String
    let mediaTargetSizeCaption: String
    let mediaVideoDropHint: String
    let mediaVideoPrivacyNote: String
    let mediaFileProgressFormat: String
    let mediaErrorNoVideo: String
    let mediaErrorTargetTooSmall: String
    let mediaErrorVideoUnsupported: String
    let mediaErrorVideoFailed: String
    let airdropEnable: String
    let airdropWatching: String
    let airdropProcessing: String
    let airdropFolderUnavailable: String
    let airdropHowTitle: String
    let airdropHowCandidates: String
    let airdropHowBatch: String
    let airdropHowZip: String
    let airdropHowOriginals: String
    let airdropHowOthers: String
    let airdropHowLocation: String
    let airdropKeptFormat: String
    let airdropKeptSingularFormat: String
    let airdropOpenDownloads: String
    let airdropNotifyDoneFormat: String
    let airdropNotifyDoneSingularFormat: String
    let airdropNotifyFailed: String
    let permissionFullDiskAccess: String
    let permissionFullDiskAccessDetail: String
    let cleanerIntro: String
    let cleanerPermanentNote: String
    let cleanerNeedsFullDiskAccess: String
    let cleanerHomeUnusable: String
    let cleanerScan: String
    let cleanerScanning: String
    let cleanerCancel: String
    let cleanerScanAgain: String
    let cleanerSafeSection: String
    let cleanerReviewSection: String
    let cleanerCatCaches: String
    let cleanerCatLogs: String
    let cleanerCatDeveloper: String
    let cleanerCatBrowserCaches: String
    let cleanerCatDownloads: String
    let cleanerCatLeftovers: String
    let cleanerCatLoginItems: String
    let cleanerCatDeviceBackups: String
    let cleanerCatLargeDeveloper: String
    let cleanerCatTrash: String
    let cleanerNothingFound: String
    let cleanerSelectedFormat: String
    let cleanerRemoveButtonFormat: String
    let cleanerLockedHelp: String
    let cleanerExceptionHelp: String
    let cleanerExceptionRemoveHelp: String
    let cleanerRevealHelp: String
    let cleanerConfirmTitleFormat: String
    let cleanerConfirmTitleSingularFormat: String
    let cleanerConfirmMessageFormat: String
    let cleanerConfirmButton: String
    let cleanerBackupConfirmTitle: String
    let cleanerBackupConfirmMessageFormat: String
    let cleanerRemoving: String
    let cleanerDoneFormat: String
    let cleanerDoneSingularFormat: String
    let cleanerNotRemovedFormat: String
    let cleanerNotRemovedSingularFormat: String
    let cleanerSkippedLabel: String
    let cleanerFailedLabel: String
    let cleanerOpenButton: String
    let mediaPresetCaption: String
    let mediaFormatLabel: String
    let mediaFormatOriginal: String
    let mediaResizeToggle: String
    let mediaPixelsFormat: String
    let mediaMetadataLabel: String
    let mediaMetadataKeep: String
    let mediaMetadataRemoveLocation: String
    let mediaMetadataRemoveAll: String
    let mediaDropHint: String
    let mediaOutputCaption: String
    let mediaRunningFormat: String
    let mediaCancel: String
    let mediaCancelled: String
    let mediaClearResults: String
    let mediaShowInFinder: String
    let mediaResultSizeFormat: String
    let mediaResultGrewFormat: String
    let mediaResultKeptOriginal: String
    let mediaSkippedFormat: String
    let mediaSkippedSingularFormat: String
    let mediaErrorUnreadable: String
    let mediaErrorUnsupported: String
    let mediaErrorTooLarge: String
    let mediaErrorEncode: String
    let mediaErrorLocation: String
    let mediaErrorWrite: String
    let shortcutTitle: String
    let shortcutCaption: String
    let shortcutRecord: String
    let shortcutRecording: String
    let shortcutEscapeHint: String
    let shortcutDeleteHint: String
    let shortcutFailed: String
    let permissionsIntro: String
    let permissionAccessibility: String
    let permissionAccessibilityDetail: String
    let permissionScreenRecording: String
    let permissionScreenRecordingDetail: String
    let permissionNotNeededYet: String
    let permissionRequest: String
    let permissionGranted: String
    let guideTitle: String
    let guideStepOpen: String
    let guideStepToggle: String
    let guideStepReturn: String
    let guideWaiting: String
    let guideGranted: String
    let guideRelaunch: String
    let guideStaleHint: String
    let guideStartOver: String
    let guideClose: String
    let guideDragLead: String
    let guideCaseMissingTitle: String
    let guideCaseMissingAction: String
    let guideCaseOffTitle: String
    let guideCaseOffAction: String
    let guideCaseStuckTitle: String
    let guideCaseStuckAction: String
    let guideDragConfirm: String
    let onboardingWelcomeTitle: String
    let onboardingWelcomeBody: String
    let onboardingLanguageTitle: String
    let onboardingFeaturesTitle: String
    let onboardingFeaturesBody: String
    let onboardingPermissionsTitle: String
    let onboardingPermissionsBody: String
    let onboardingFinishTitle: String
    let onboardingFinishBody: String
    let onboardingContinue: String
    let onboardingBack: String
    let onboardingSkip: String
    let onboardingGetStarted: String
    let aboutFork: String
    let aboutLicense: String
    let aboutNoTelemetry: String
    let aboutUpstreamButton: String
    let aboutRepositoryButton: String
    let screenCapturePageTitle: String
    let screenshotToolScreenshot: String
    let screenshotToolRecording: String
    let screenshotRecordingLater: String
    let screenshotFilePrefix: String
    let screenshotCaptureFailed: String
    let screenshotFolderUnavailable: String
    let screenshotPanelFullScreen: String
    let screenshotHint: String
    let screenshotHintScrolling: String
    let screenshotHintText: String
    let screenshotKeyRepeat: String
    let screenshotKeyLoupe: String
    let screenshotKeyLoupeLarge: String
    let screenshotKeyColor: String
    let screenshotKeyScroll: String
    let screenshotKeyText: String
    let screenshotKeyCancel: String
    let screenshotNoLastRegion: String
    let screenshotColorNeedsLoupe: String
    let screenshotColorCopied: String
    let screenshotKeyEditColor: String
    let colorEditorTitle: String
    let colorEditorBefore: String
    let colorEditorAfter: String
    let colorEditorHue: String
    let colorEditorSaturation: String
    let colorEditorLightness: String
    let colorEditorCopy: String
    let colorEditorCopied: String
    let colorEditorInvalidHex: String
    let colorEditorInvalidRGB: String
    let colorEditorInvalidHSL: String
    let colorEditorReset: String
    let colorEditorEyedropper: String
    let colorEditorHistoryNote: String
    let colorEditorBeforeHistory: String
    let colorEditorResetHistory: String
    let colorEditorOpacityDroppedFormat: String
    let clipboardHistoryEditColor: String
    let screenshotKeyHelpEditColor: String
    let screenshotKeyHelpText: String
    let screenshotTextReading: String
    let screenshotTextCopied: String
    let screenshotScrollingPrompt: String
    let screenshotScrollingHeight: String
    let screenshotScrollingDone: String
    let screenshotScrollingSkipped: String
    let screenshotScrollingLimited: String
    let screenshotNeedsPermission: String
    let screenshotGrantPermission: String
    let screenshotShortcutsTitle: String
    let screenshotShortcutOverlay: String
    let screenshotShortcutFullScreen: String
    let screenshotAfterTitle: String
    let screenshotSaveToFile: String
    let screenshotFolder: String
    let screenshotChooseFolder: String
    let screenshotUseDesktop: String
    let screenshotCopyToClipboard: String
    let screenshotNothingHappens: String
    let screenshotKeysTitle: String
    let screenshotKeyHelpScreenshot: String
    let screenshotKeyHelpRecording: String
    let screenshotKeyHelpRepeat: String
    let screenshotKeyHelpLoupe: String
    let screenshotKeyHelpColor: String
    let screenshotKeyHelpScroll: String
    let screenshotKeyHelpFull: String
    let screenshotKeyHelpMove: String
    let screenshotWindowLimit: String
    let shortcutConflict: String
    let screenshotShowPreview: String
    let screenshotPreviewSavesOnly: String
    let screenshotPreviewShare: String
    let screenshotPreviewSave: String
    let screenshotPreviewCopy: String
    let screenshotPreviewEdit: String
    let screenshotPreviewQR: String
    let screenshotPreviewTextCopied: String
    let screenshotToastCopied: String
    let screenshotToastSaved: String
    let screenshotPreviewNoText: String
    let screenshotPreviewDragHint: String
    let screenshotPreviewPositionTitle: String
    let screenshotPreviewPositionAutomatic: String
    let screenshotPreviewPositionBottomRight: String
    let screenshotPreviewPositionBottomLeft: String
    let screenshotPreviewPositionTopRight: String
    let screenshotPreviewPositionTopLeft: String
    let screenshotLoupeTitle: String
    let screenshotLoupeAtStart: String
    let screenshotOverlayTitle: String
    let screenshotCaptureSounds: String
    let screenshotCaptureSoundsNote: String
    let screenshotSnapToLines: String
    let screenshotColorFormatTitle: String
    let screenshotColorFormatHex: String
    let screenshotColorFormatHexPlain: String
    let screenshotColorFormatRGB: String
    let screenshotColorFormatHSL: String
    let screenshotQRTitle: String
    let screenshotQRCopy: String
    let screenshotQROpen: String
    let screenshotPinSaveAs: String
    let screenshotPinOpacity: String
    let screenshotPinClose: String
    let screenshotPinCloseAll: String
    let screenshotPinExtractText: String
    let screenshotPinSettings: String
    let screenshotPinShortcuts: String
    let screenshotPinOpenSettings: String
    let screenshotPinHiddenFormat: String
    let screenshotPinTextTitle: String
    let screenshotPinTextCopyAll: String
    let screenshotEditorTitle: String
    let screenshotEditorToolSelect: String
    let screenshotEditorToolArrow: String
    let screenshotEditorToolText: String
    let screenshotEditorToolRect: String
    let screenshotEditorToolFreehand: String
    let screenshotEditorToolLine: String
    let screenshotEditorToolEllipse: String
    let screenshotEditorColor: String
    let screenshotEditorStroke: String
    let screenshotEditorTextSize: String
    let screenshotEditorBringForward: String
    let screenshotEditorSendBackward: String
    let screenshotEditorTextPlaceholder: String
    let screenshotEditorZoomFit: String
    let screenshotEditorZoomActual: String
    let screenshotEditorZoomHint: String
    let screenshotEditorSaveMenu: String
    let screenshotEditorDone: String
    let screenshotEditorDiscardTitle: String
    let screenshotEditorDiscardMessage: String
    let screenshotEditorDiscard: String
    let screenshotEditorCancel: String
    let screenshotEditorToolBlur: String
    let screenshotEditorToolCrop: String
    let screenshotEditorToolSticker: String
    let screenshotEditorToolHighlight: String
    let screenshotEditorToolCounter: String
    let screenshotEditorToolRedact: String
    let screenshotEditorToolSpotlight: String
    let screenshotEditorMoreTools: String
    let screenshotEditorArrowStyle: String
    let screenshotEditorArrowFilled: String
    let screenshotEditorArrowOutline: String
    let screenshotEditorArrowOpen: String
    let screenshotEditorArrowDoubleEnded: String
    let screenshotEditorArrowScribbly: String
    let screenshotEditorBlurStyle: String
    let screenshotEditorBlurPixelate: String
    let screenshotEditorBlurErase: String
    let screenshotEditorBlurTextOnly: String
    let screenshotEditorBlurStrength: String
    let screenshotEditorSpotlightDim: String
    let screenshotEditorShadows: String
    let screenshotEditorToolBalloon: String
    let screenshotEditorDashed: String
    let screenshotEditorTextOutline: String
    let screenshotEditorDuplicate: String
    let screenshotEditorCropRatio: String
    let screenshotEditorCropRatioFree: String
    let screenshotEditorCropRatioOriginal: String
    let screenshotEditorCropRatioCustom: String
    let screenshotEditorCropRatioWidth: String
    let screenshotEditorCropRatioHeight: String
    let screenshotEditorRotateLeft: String
    let screenshotEditorRotateRight: String
    let screenshotEditorFlipHorizontal: String
    let screenshotEditorFlipVertical: String
    let screenshotEditorExport: String
    let screenshotEditorExportFormat: String
    let screenshotEditorExportSize: String
    let screenshotEditorExportNoTransparency: String
    let screenshotEditorExportFailed: String
    let screenshotEditorCropApply: String
    let screenshotEditorToolExpandCanvas: String
    let screenshotEditorPastedImage: String
    let screenshotEditorCanvasFill: String
    let screenshotEditorCanvasFillWhite: String
    let screenshotEditorCanvasFillClear: String
    let screenshotEditorCanvasFillCustom: String
    let screenshotEditorCanvasHint: String
    let screenshotEditorBackdrop: String
    let screenshotEditorBackdropNone: String
    let screenshotEditorBackdropPreset: String
    let screenshotEditorBackdropSaved: String
    let screenshotEditorBackdropWallpaper: String
    let screenshotEditorBackdropChooseImage: String
    let screenshotEditorBackdropSolid: String
    let screenshotEditorBackdropGradient: String
    let screenshotEditorBackdropSave: String
    let screenshotEditorPresetRemove: String
    let screenshotEditorBackdropPadding: String
    let screenshotEditorBackdropCorners: String
    let screenshotEditorBackdropBlur: String
    let screenshotEditorWatermark: String
    let screenshotEditorWatermarkText: String
    let screenshotEditorWatermarkImage: String
    let screenshotEditorWatermarkPlaceholder: String
    let screenshotEditorWatermarkSave: String
    let screenshotEditorWatermarkPosition: String
    let screenshotEditorWatermarkSize: String
    let screenshotEditorWatermarkRotation: String
    let screenshotEditorAnchorTopLeading: String
    let screenshotEditorAnchorTop: String
    let screenshotEditorAnchorTopTrailing: String
    let screenshotEditorAnchorLeading: String
    let screenshotEditorAnchorCenter: String
    let screenshotEditorAnchorTrailing: String
    let screenshotEditorAnchorBottomLeading: String
    let screenshotEditorAnchorBottom: String
    let screenshotEditorAnchorBottomTrailing: String
    let screenshotEditorToolOrder: String
    let screenshotToolKeysTitle: String
    let screenshotToolKeysToggle: String
    let screenshotToolKeysCaption: String
    let screenshotToolKeyNone: String
    let screenshotToolMoveUp: String
    let screenshotToolMoveDown: String
    let screenshotToolOrderReset: String
    let screenshotToolKeyPress: String
    let screenshotToolKeyRecordingHint: String
    let screenshotToolKeyReserved: String
    let screenshotToolKeyTaken: String
    let screenshotToolKeyRemove: String
    // Screen recorder (7.7 A+B): add strings below this line.
    let recorderPermissionMicrophone: String
    let recorderPermissionMicrophoneDetail: String
    let recorderPermissionAudioCapture: String
    let recorderPermissionAudioCaptureDetail: String
    let recorderFilePrefix: String
    let recorderRecordFailed: String
    let recorderMicrophoneUnavailable: String
    let recorderWindowHearsWholeMac: String
    let recorderStoppedNoSpace: String
    let recorderNoSpaceTitle: String
    let recorderNoSpaceMessage: String
    let recorderIndicatorTooltip: String
    let recorderPause: String
    let recorderResume: String
    let recorderStop: String
    let recorderSavedFormat: String
    let recorderFolderUnavailable: String
    let recorderSaveElsewhereMessage: String
    let recorderCountdownLabel: String
    let recorderCountdownOff: String
    let recorderCountdownSecondsFormat: String
    let recorderQualityLabel: String
    let recorderQualitySmall: String
    let recorderQualityBalanced: String
    let recorderQualityHigh: String
    let recorderQualityCaption: String
    let recorderFrameRateLabel: String
    let recorderFrameRateFormat: String
    let recorderSystemAudioToggle: String
    let recorderSystemAudioCaption: String
    let recorderMicrophoneToggle: String
    let recorderMicrophoneCaption: String
    let recorderPointerToggle: String
    let recorderPointerCaption: String
    let recorderTypingToggle: String
    let recorderTypingCaption: String
    let recorderStartHint: String
    let recorderStopHint: String
    let recorderNeedsScreenshot: String
    let recorderFolderFormat: String
    let recorderRecordingFormat: String
    let recorderSectionStart: String
    let recorderSectionCapture: String
    let recorderPreviewShowInFinder: String
    let recorderPreviewShare: String
    let recorderPreviewEdit: String
    let recorderPreviewClose: String
    let recorderPreviewDragHint: String
    // These two lines keep the blocks apart so the A+B and C
    // branches merge without touching each other.
    // Screen recorder editor (7.7 C): add strings below this line.
    let recorderEditorAddBlurButton: String
    let recorderEditorAddImageButton: String
    let recorderEditorAddTextButton: String
    let recorderEditorAddZoomButton: String
    let recorderEditorAudioVolumeLabel: String
    let recorderEditorBackgroundSectionLabel: String
    let recorderEditorBackToOptions: String
    let recorderEditorBlurCaption: String
    let recorderEditorBlurLaneEmptyHint: String
    let recorderEditorBlurLaneLabel: String
    let recorderEditorBlurPickArea: String
    let recorderEditorBlurPickAreaHint: String
    let recorderEditorCancelButton: String
    let recorderEditorClickRingToggle: String
    let recorderEditorCopiedHUD: String
    let recorderEditorCopyAndDeleteButton: String
    let recorderEditorCopyButton: String
    let recorderEditorCopyGIFButton: String
    let recorderEditorCreateAutomaticZooms: String
    let recorderEditorCutOutButton: String
    let recorderEditorDiscardButton: String
    let recorderEditorDiscardMessage: String
    let recorderEditorDiscardSavedMessage: String
    let recorderEditorDiscardTitle: String
    let recorderEditorEditorTitle: String
    let recorderEditorExportCustom: String
    let recorderEditorExportDuration: String
    let recorderEditorExportFailed: String
    let recorderEditorExportingLabel: String
    let recorderEditorExportPreviewNote: String
    let recorderEditorExportSpeed: String
    let recorderEditorFolderLabel: String
    let recorderEditorImageImportFailed: String
    let recorderEditorImageLaneEmptyHint: String
    let recorderEditorImageLaneLabel: String
    let recorderEditorImageOpacityLabel: String
    let recorderEditorImagePositionLabel: String
    let recorderEditorImageSizeLabel: String
    let recorderEditorLookClean: String
    let recorderEditorLookLabel: String
    let recorderEditorLookRaw: String
    let recorderEditorLookStudio: String
    let recorderEditorMicrophoneTrackLabel: String
    let recorderEditorNoPointerNote: String
    let recorderEditorPointerSectionLabel: String
    let recorderEditorPointerShowToggle: String
    let recorderEditorPointerSizeLabel: String
    let recorderEditorPointerSmoothingCinematic: String
    let recorderEditorPointerSmoothingLabel: String
    let recorderEditorPointerSmoothingLight: String
    let recorderEditorPointerSmoothingOff: String
    let recorderEditorPointerSmoothingSmooth: String
    let recorderEditorPresetNamePlaceholder: String
    let recorderEditorPresetsButton: String
    let recorderEditorQualityBalanced: String
    let recorderEditorQualityHigh: String
    let recorderEditorQualityLabel: String
    let recorderEditorQualitySmall: String
    let recorderEditorRegenerateZooms: String
    let recorderEditorRemoveAudio: String
    let recorderEditorRemovePreset: String
    let recorderEditorRemoveText: String
    let recorderEditorRemoveZoom: String
    let recorderEditorRestoreAudio: String
    let recorderEditorSaveAsButton: String
    let recorderEditorSaveButton: String
    let recorderEditorSavedHUDFormat: String
    let recorderEditorSaveGIFButton: String
    let recorderEditorSavePreset: String
    let recorderEditorSaveVideoButton: String
    let recorderEditorShapeLabel: String
    let recorderEditorShapeOriginal: String
    let recorderEditorShapeSquare: String
    let recorderEditorShapeVertical: String
    let recorderEditorShapeWide: String
    let recorderEditorSystemAudioTrackLabel: String
    let recorderEditorTextColorLabel: String
    let recorderEditorTextContentLabel: String
    let recorderEditorTextLaneEmptyHint: String
    let recorderEditorTextPlaceholder: String
    let recorderEditorTextPositionLabel: String
    let recorderEditorTextSizeLabel: String
    let recorderEditorThisBlurLabel: String
    let recorderEditorThisImageLabel: String
    let recorderEditorThisTextLabel: String
    let recorderEditorThisZoomLabel: String
    let recorderEditorTypingZoomCaption: String
    let recorderEditorTypingZoomToggle: String
    let recorderEditorZoomAmountLabel: String
    let recorderEditorZoomEmptyCaption: String
    let recorderEditorZoomEmptyTitle: String
    let recorderEditorZoomFollowsPointer: String
    let recorderEditorZoomLaneEmptyHint: String
    let recorderEditorZoomPickSpot: String
    let recorderEditorZoomPickSpotHint: String
    let recorderEditorZoomSectionLabel: String
    let recorderEditorZoomToggle: String
    let recorderEditorZoomWhereLabel: String
    let recorderEditorSettingsSection: String
    let recorderEditorSettingsAutomaticZoomToggle: String
    let recorderEditorSettingsAutomaticZoomCaption: String
    let recorderEditorSettingsGIFSizeLabel: String
    let recorderEditorSettingsGIFSizeSmall: String
    let recorderEditorSettingsGIFSizeMedium: String
    let recorderEditorSettingsGIFSizeLarge: String
    let recorderEditorSettingsGIFFrameRateLabel: String
    // Menu bar panel redesign.
    let panelQuickActionsTitle: String
    let panelOnOffTitle: String
    let panelEditCard: String
    let panelEditDone: String
    let panelResetCard: String
    let panelHideItem: String
    let panelShowItem: String
    let panelHiddenItem: String
    let panelDragHint: String
    let panelBack: String
    let panelPermissionMissingFormat: String
    let updatesTitle: String
    let updateAutomaticToggle: String
    let updateShowNotesToggle: String
    let updateCheckNow: String
    let updateCheckingStatus: String
    let updateUpToDateStatus: String
    let updateAvailableFormat: String
    let updateInstallButton: String
    let updateOpenReleasePage: String
    let updateDownloadingFormat: String
    let updateDownloadingStatus: String
    let updateVerifyingStatus: String
    let updateRestartingStatus: String
    let updateCheckFailedFormat: String
    let updateInstallFailedFormat: String
    let updateLastCheckedFormat: String
    let updateInertCaption: String
    let updateManualTranslocated: String
    let updateManualOutsideApplications: String
    let updateManualNotWritable: String
    let updateManualOtherVolume: String
    let updateBannerTitle: String
    let updateBannerAction: String
    let updatePreviewTitleFormat: String
    let updatePreviewCurrentFormat: String
    let updatePreviewSkipNotes: String
    let updatePreviewCancel: String
    let menuCheckForUpdates: String
    let updateUpdatedNoticeFormat: String
    let updateRolledBackNoticeFormat: String
    let updateNotAppliedNoticeFormat: String
    let updateRestoreFailedNotice: String
    let whatsNewTitle: String
    let whatsNewCaption: String
    let whatsNewClose: String
    let updateFailureUnreachable: String
    let updateFailureRateLimited: String
    let updateFailureServer: String
    let updateFailureUnreadable: String
    let updateFailureReleaseIncomplete: String
    let updateFailureBusyRecording: String
    let updateFailureBusyMedia: String
    let updateFailureBusyCleaning: String
    let updateFailureDownload: String
    let updateFailureDigest: String
    let updateFailureArchive: String
    let updateFailureSignature: String
    let updateFailureDisk: String
    let updateFailureHandoff: String
    let featureInputSwitchName: String
    let featureInputSwitchSummary: String
    let inputSwitchIntro: String
    let inputSwitchEnabledLabel: String
    let inputSwitchKeyLabel: String
    let inputSwitchKeyCapsLock: String
    let inputSwitchKeyRightCommand: String
    let inputSwitchKeyRightOption: String
    let inputSwitchKeyRightControl: String
    let inputSwitchCapsLockWarning: String
    let inputSwitchShortcutCaption: String
    let inputSwitchNeedsAccessibility: String
    let inputSwitchActiveNow: String
    let inputSwitchStatusLiveFormat: String
    let inputSwitchStatusPreparing: String
    let inputSwitchStatusAway: String
    let inputSwitchStatusRestoring: String
    let inputSwitchStatusDeveloperInert: String
    let inputSwitchStatusOwnedByFormat: String
    let inputSwitchStatusJournalUnreadable: String
    let inputSwitchProblemNoFreeFunctionKey: String
    let inputSwitchProblemHotkeyFailed: String
    let inputSwitchProblemActivationFailed: String
    let inputSwitchProblemHotkeyChanged: String
    let inputSwitchProblemKeyboardsPendingFormat: String
    let inputSwitchProblemOtherSwitcherFormat: String
    let inputSwitchRestoredToDefault: String
    let inputSwitchLongPressLabel: String
    let inputSwitchLongPressCaption: String
    let featureClipboardHistoryName: String
    let featureClipboardHistorySummary: String
    let clipboardHistoryEnable: String
    let clipboardHistoryEnableCaption: String
    let clipboardHistoryShortcut: String
    let clipboardHistoryShortcutCaption: String
    let clipboardHistoryQuickCycleToggle: String
    let clipboardHistoryQuickCycleCaption: String
    let clipboardHistoryQuickCycleShortcutNote: String
    let clipboardHistoryQuickCycleConsentTitle: String
    let clipboardHistoryQuickCycleConsentReads: String
    let clipboardHistoryQuickCycleConsentStores: String
    let clipboardHistoryQuickCycleConsentSends: String
    let clipboardHistoryQuickCycleConsentConfirm: String
    let clipboardHistoryQuickCycleHoldHint: String
    let clipboardHistoryQuickCycleReleaseHint: String
    let clipboardHistoryAccessibilityGranted: String
    let clipboardHistoryAccessibilityMissing: String
    let clipboardHistoryRetentionTitle: String
    let clipboardHistoryRetentionOneDay: String
    let clipboardHistoryRetentionDaysFormat: String
    let clipboardHistoryRetentionForever: String
    let clipboardHistoryRetentionCaption: String
    let clipboardHistoryRetentionConfirmTitle: String
    let clipboardHistoryRetentionConfirmMessageFormat: String
    let clipboardHistoryRetentionConfirm: String
    let clipboardHistoryRetentionUnchangedTitle: String
    let clipboardHistoryRetentionUncountable: String
    let clipboardHistoryExcludedTitle: String
    let clipboardHistoryExcludedCaption: String
    let clipboardHistoryExcludedNone: String
    let clipboardHistoryExcludedAdd: String
    let clipboardHistoryExcludedRemove: String
    let clipboardHistoryClearUnpinned: String
    let clipboardHistoryClearConfirmFormat: String
    let clipboardHistoryClearConfirm: String
    let clipboardHistoryStoreProblemTitle: String
    let clipboardHistoryProblemNoContainer: String
    let clipboardHistoryProblemUnreadableFormat: String
    let clipboardHistoryProblemNotAFile: String
    let clipboardHistoryProblemTooLarge: String
    let clipboardHistoryProblemNewerFormat: String
    let clipboardHistoryProblemDamaged: String
    let clipboardHistoryProblemImagesWithoutHistory: String
    let clipboardHistoryProblemImageFolderNotAFolder: String
    let clipboardHistoryRevealFile: String
    let clipboardHistorySearchPlaceholder: String
    let clipboardHistoryEmpty: String
    let clipboardHistoryNoMatches: String
    let clipboardHistoryPinnedSection: String
    let clipboardHistoryPaste: String
    let clipboardHistoryCopy: String
    let clipboardHistorySwapLayout: String
    let clipboardHistoryPin: String
    let clipboardHistoryUnpin: String
    let clipboardHistoryDelete: String
    let clipboardHistoryToastCopied: String
    let clipboardHistoryToastNeedsAccessibility: String
    let clipboardHistoryToastUnavailable: String
    let clipboardHistoryAllTypes: String
    let clipboardHistoryKindImage: String
    let clipboardHistoryKindText: String
    let clipboardHistoryKindLink: String
    let clipboardHistoryKindColor: String
    let clipboardHistoryKindFile: String
    let clipboardHistoryKindEmail: String
    let clipboardHistoryEmptyImages: String
    let clipboardHistoryEmptyText: String
    let clipboardHistoryEmptyLinks: String
    let clipboardHistoryEmptyColors: String
    let clipboardHistoryEmptyFiles: String
    let clipboardHistoryEmptyEmails: String
    let clipboardHistoryTodaySection: String
    let clipboardHistoryYesterdaySection: String
    let clipboardHistoryThisWeekSection: String
    let clipboardHistoryEarlierSection: String
    let clipboardHistoryInfoTitle: String
    let clipboardHistoryInfoSource: String
    let clipboardHistoryInfoKind: String
    let clipboardHistoryInfoCharacters: String
    let clipboardHistoryInfoWords: String
    let clipboardHistoryInfoDimensions: String
    let clipboardHistoryInfoSize: String
    let clipboardHistoryInfoPath: String
    let clipboardHistoryInfoCopied: String
    let clipboardHistoryPasteToFormat: String
    let clipboardHistoryActions: String
    let clipboardHistoryActionsSearch: String
    let clipboardHistoryActionsNoMatches: String
    let clipboardHistoryRecordsMedia: String
    let clipboardHistoryRecordsMediaCaption: String
    let clipboardHistoryImageBudgetTitle: String
    let clipboardHistoryImageBudgetUnlimited: String
    let clipboardHistoryImageBudgetCaptionFormat: String
    let clipboardHistoryScopeHistory: String
    let clipboardHistoryScopePinned: String
    let clipboardHistoryEmptyPinned: String
    let clipboardHistoryAgeNow: String
    let clipboardHistoryAgeMinutesFormat: String
    let clipboardHistoryAgeHoursFormat: String
    let clipboardHistoryAgeDaysFormat: String
    let clipboardHistoryAgeWeeksFormat: String
    let clipboardHistoryAgeMonthsFormat: String
    let clipboardHistoryAgeYearsFormat: String
    let clipboardHistoryOneCharacter: String
    let clipboardHistoryCharactersFormat: String
    let clipboardHistoryExpand: String
    let clipboardHistoryShowList: String
    let clipboardHistoryRemovedOne: String
    let clipboardHistoryRemovedFormat: String
    let clipboardHistoryRestoredOne: String
    let clipboardHistoryRestoredFormat: String
    let clipboardHistoryUndo: String
    let clipboardHistoryUndoPinsFull: String
    let clipboardHistorySelectedFormat: String
    let clipboardHistorySelectedHiddenFormat: String
    let clipboardHistoryClearSelection: String
    let clipboardHistoryLengthFilter: String
    let clipboardHistoryLengthTitle: String
    let clipboardHistoryLengthMinimum: String
    let clipboardHistoryLengthMaximum: String
    let clipboardHistoryLengthNoLimit: String
    let clipboardHistoryLengthCaption: String
    let clipboardHistoryLengthBetweenFormat: String
    let clipboardHistoryLengthAtLeastFormat: String
    let clipboardHistoryLengthAtMostFormat: String
    let clipboardHistoryRemoveFilter: String
    let clipboardHistoryClearFilters: String
    let clipboardHistoryHiddenByFiltersFormat: String
    let clipboardHistoryPasteSeveralFormat: String
    let clipboardHistoryCopySeveralFormat: String
    let clipboardHistoryPinSeveralFormat: String
    let clipboardHistoryUnpinSeveralFormat: String
    let clipboardHistoryDeleteSeveralFormat: String
    let clipboardHistoryPasteSeveralToFormat: String
    let clipboardHistoryToastCopiedSeveralFormat: String
    let clipboardHistoryToastPasteStoppedFormat: String
    let clipboardHistoryMixedKinds: String
    let clipboardHistoryPinsLeftOutFormat: String
    let clipboardHistoryJoinTitle: String
    let clipboardHistoryJoinSeparator: String
    let clipboardHistoryJoinBlankLine: String
    let clipboardHistoryJoinNewline: String
    let clipboardHistoryJoinCustom: String
    let clipboardHistoryJoinCustomField: String
    let clipboardHistoryJoinCustomOwnLine: String
    let clipboardHistoryJoinTrimLines: String
    let clipboardHistoryJoinCaption: String
    let consentReadsTitle: String
    let consentStoresTitle: String
    let consentSendsTitle: String
    let consentCancel: String
    let clipboardHistoryImageTextToggle: String
    let clipboardHistoryImageTextCaption: String
    let clipboardHistoryImageTextConsentTitle: String
    let clipboardHistoryImageTextConsentReads: String
    let clipboardHistoryImageTextConsentStores: String
    let clipboardHistoryImageTextConsentSends: String
    let clipboardHistoryImageTextConsentConfirm: String
    let clipboardHistoryImageTextTitle: String
    let clipboardHistoryImageTextReading: String
    let clipboardHistoryImageTextNone: String
    let clipboardHistoryImageTextFailed: String
    let clipboardHistoryImageTextCopy: String
    let clipboardHistoryImageTextCopied: String
    let clipboardHistoryScreenshotFolderToggle: String
    let clipboardHistoryScreenshotFolderCaption: String
    let clipboardHistoryScreenshotFolderConsentTitle: String
    let clipboardHistoryScreenshotFolderConsentReads: String
    let clipboardHistoryScreenshotFolderConsentStores: String
    let clipboardHistoryScreenshotFolderConsentSends: String
    let clipboardHistoryScreenshotFolderConsentConfirm: String
    let clipboardHistoryScreenshotFolderOff: String
    let clipboardHistoryScreenshotFolderOnFormat: String
    let clipboardHistoryScreenshotFolderNoAccessFormat: String
    let clipboardHistoryScreenshotFolderOutsideHomeFormat: String
    let clipboardHistoryScreenshotFolderOpenSettings: String
    let clipboardHistoryPasteFormatted: String
    let clipboardHistoryFormattingKept: String
    let clipboardHistoryFormattingNone: String
    let clipboardHistoryFormattingToggle: String
    let clipboardHistoryFormattingCaption: String
    let clipboardHistoryFormattingConsentTitle: String
    let clipboardHistoryFormattingConsentReads: String
    let clipboardHistoryFormattingConsentStores: String
    let clipboardHistoryFormattingConsentSends: String
    let clipboardHistoryFormattingConsentConfirm: String
    let clipboardHistoryRecentFoldersToggle: String
    let clipboardHistoryRecentFoldersCaption: String
    let clipboardHistoryRecentFoldersConsentTitle: String
    let clipboardHistoryRecentFoldersConsentReads: String
    let clipboardHistoryRecentFoldersConsentStores: String
    let clipboardHistoryRecentFoldersConsentSends: String
    let clipboardHistoryRecentFoldersConsentConfirm: String
    let clipboardHistoryRecentFoldersAdd: String
    let clipboardHistoryRecentFoldersRemove: String
    let clipboardHistoryRecentFoldersRefusedNotFolder: String
    let clipboardHistoryRecentFoldersRefusedRemovable: String
    let clipboardHistoryRecentFoldersRefusedNetwork: String
    let clipboardHistoryRecentFoldersRefusedDuplicate: String
    let clipboardHistoryRecentFoldersRefusedUnreadable: String
    let clipboardHistoryRecentFoldersEmpty: String
    let clipboardHistoryRecentFoldersNoAccessFormat: String
    let clipboardHistoryRecentFoldersMissingFormat: String
    let clipboardHistoryRecentFoldersOff: String
    let clipboardHistoryRecentFoldersModified: String
    let clipboardHistoryLinkPreviewToggle: String
    let clipboardHistoryLinkPreviewCaption: String
    let clipboardHistoryLinkPreviewConsentTitle: String
    let clipboardHistoryLinkPreviewConsentReads: String
    let clipboardHistoryLinkPreviewConsentStores: String
    let clipboardHistoryLinkPreviewConsentSends: String
    let clipboardHistoryLinkPreviewConsentConfirm: String
    let clipboardHistoryEdit: String
    let clipboardHistoryBeingEdited: String
    let clipboardHistoryEditedMark: String
    let clipboardHistoryShowEdited: String
    let clipboardHistoryShowOriginal: String
    let clipboardHistoryInfoEdited: String
    let textEditorTitle: String
    let textEditorFind: String
    let textEditorTrim: String
    let textEditorTrimHelp: String
    let textEditorNothingToTrim: String
    let textEditorRevert: String
    let textEditorRevertHelp: String
    let textEditorSave: String
    let textEditorSaveHelp: String
    let textEditorSavePasteFormat: String
    let textEditorSaveCopy: String
    let textEditorCopy: String
    let textEditorCopyHelp: String
    let textEditorOpenLink: String
    let textEditorOpenLinkHelp: String
    let textEditorNotSaved: String
    let textEditorEmpty: String
    let textEditorTooLongFormat: String
    let textEditorPinsFull: String
    let textEditorItemGone: String
    let textEditorSaveFailed: String
    let textEditorDiscardTitle: String
    let textEditorDiscardMessage: String
    let textEditorDiscard: String
    let textEditorKeepEditing: String
    let selectedTextEditToggle: String
    let selectedTextEditCaption: String
    let selectedTextEditShortcut: String
    let selectedTextEditShortcutNone: String
    let selectedTextEditAccessibilityMissing: String
    let selectedTextEditConsentTitle: String
    let selectedTextEditConsentReads: String
    let selectedTextEditConsentStores: String
    let selectedTextEditConsentSends: String
    let selectedTextEditConsentConfirm: String
    let selectedTextEditTitle: String
    let selectedTextEditUnreadableTitle: String
    let selectedTextEditUnreadableFormat: String
    let selectedTextEditPermissionTitle: String
    let selectedTextEditPermissionMessage: String
    let selectedTextEditOpenSettings: String
    let selectedTextEditPasteFailedFormat: String
    let selectedTextEditPasteReopenedFormat: String
    let clipboardHistoryImageEditSaved: String
    let clipboardHistoryImageEditItemGone: String
    let clipboardHistoryImageEditPinsFull: String
    let clipboardHistoryImageEditFailed: String
    let clipboardHistoryNamePin: String
    let clipboardHistoryRenamePin: String
    let clipboardHistoryMovePinUp: String
    let clipboardHistoryMovePinDown: String
    let clipboardHistoryPinNamePlaceholder: String
    let clipboardHistoryPinNameHint: String
    let clipboardHistoryInfoPinName: String
    let clipboardHistoryTemporaryTitle: String
    let clipboardHistoryTemporaryOn: String
    let clipboardHistoryTemporaryOff: String
    let clipboardHistoryTemporaryStart: String
    let clipboardHistoryTemporaryEnd: String
    let clipboardHistoryTemporaryCaption: String
    let clipboardHistoryTemporaryBadgeHelp: String
    let clipboardHistoryTemporaryLocked: String
    let clipboardHistoryTemporaryClearLocked: String
    let clipboardHistoryTemporaryEndTitle: String
    let clipboardHistoryTemporaryEndMessageFormat: String
    let clipboardHistoryTemporaryEndConfirm: String
    let clipboardHistoryTemporaryCancel: String
    let clipboardHistoryTemporaryEditorsTitle: String
    let clipboardHistoryTemporaryEditorsMessage: String
    let clipboardHistoryTemporaryCloseAndSwitch: String
    let clipboardHistoryTemporaryStartFailed: String
    let clipboardHistoryTemporaryEndFailed: String
    let installMoveTitle: String
    let installMoveMessage: String
    let installMoveMessageReplacing: String
    let installMoveConfirm: String
    let installMoveLater: String
    let installMoveNewerTitle: String
    let installMoveNewerMessageFormat: String
    let installMoveOpenInstalled: String
    let installMoveNotWritableTitle: String
    let installMoveNotWritableMessage: String
    let installMoveFailedTitle: String
    let installMoveFailedMessageFormat: String
    let installMoveChangedMessageFormat: String
    let installMoveOpenFailedTitle: String
    let installMoveOpenFailedMessageFormat: String
    let installMoveStillRunning: String
    let installMoveOK: String
    let groupApp: String
    let featuresInstalledCountFormat: String
    let tabUpdateLog: String
    let tabAdvanced: String
    let advancedCancel: String
    let backupTitle: String
    let backupCaption: String
    let backupExport: String
    let backupExportPreset: String
    let backupImport: String
    let backupExportFailed: String
    let backupImportInvalid: String
    let backupImportConfirmTitle: String
    let backupImportConfirmMessageFormat: String
    let backupImportPresetConfirmTitle: String
    let backupImportPresetConfirmMessageFormat: String
    let backupImportConfirm: String
    let backupSafetyFailed: String
    let backupLayoutFixWordsSkipped: String
    let resetPermissionsCaption: String
    let resetPermissionsButton: String
    let resetPermissionsConfirmTitle: String
    let resetPermissionsConfirmMessage: String
    let resetPermissionsConfirm: String
    let resetPermissionsFailed: String
    let settingsSearchPrompt: String
    let settingsSearchNoResultsFormat: String
    let settingsBack: String
    let settingsForward: String
    let settingsShowSidebar: String
    let settingsHideSidebar: String
    let featureLayoutFixName: String
    let featureBetaBadge: String
    let featureBetaTitleFormat: String
    let layoutFixBetaCaption: String
    let featureLayoutFixSummary: String
    let layoutFixEnable: String
    let layoutFixEnableCaption: String
    let layoutFixLimitsCaption: String
    let layoutFixActiveNow: String
    let layoutFixNeedsAccessibility: String
    let layoutFixRestOtherFixerFormat: String
    let layoutFixRestDeveloperBuild: String
    let layoutFixRestUnknownLayout: String
    let layoutFixRestListsMissing: String
    let layoutFixRestListsLoading: String
    let layoutFixExcludedTitle: String
    let layoutFixExcludedNone: String
    let layoutFixExcludedAdd: String
    let layoutFixExcludedRemove: String
    let layoutFixExcludedCaption: String
    let layoutFixLearnedRemoveAll: String
    let layoutFixWhileTyping: String
    let layoutFixWhileTypingCaption: String
    let layoutFixWhileTypingNeedsSwitch: String
    let layoutFixToggleShortcut: String
    let layoutFixToggleShortcutCaption: String
    let layoutFixToggleOnHUD: String
    let layoutFixToggleOffHUD: String
    let layoutFixAlwaysTitle: String
    let layoutFixAlwaysCaption: String
    let layoutFixNeverTitle: String
    let layoutFixNeverCaption: String
    let layoutFixWordsNone: String
    let layoutFixWordPlaceholder: String
    let layoutFixWordAdd: String
    let layoutFixWordLearned: String
    let layoutFixWordsUnavailable: String
    let layoutFixWordTooShort: String
    let layoutFixWordTooLongFormat: String
    let layoutFixWordNotTypable: String
    let layoutFixWordAlreadyAlways: String
    let layoutFixWordAlreadyNever: String
    let layoutFixWordLearnedAlready: String
    let layoutFixWordConflict: String
    let layoutFixWordFullFormat: String
    let layoutFixTallyTitle: String
    let layoutFixTallyFormat: String
    let layoutFixTallyNoneFormat: String
    let layoutFixTallyCaption: String
    let layoutFixTallyReset: String
    let layoutFixTallyResetConfirm: String
    let featureScannerReceiverName: String
    let featureScannerReceiverSummary: String
    // Scanner receiver, typing and guards: add strings below this line.
    // These two lines keep the blocks apart so the scanner receiver
    // branches merge without touching each other.
    // Scanner receiver, network and pairing: add strings below this line.
    let scannerPairingTitle: String
    let scannerPairingScanTitle: String
    let scannerPairingScanCaption: String
    let scannerPairingSecondsLeftFormat: String
    let scannerPairingCompareTitle: String
    let scannerPairingCompareCaption: String
    let scannerPairingAllow: String
    let scannerPairingDeny: String
    let scannerPairingAllowed: String
    let scannerPairingDenied: String
    let scannerPairingExpired: String
    let scannerPairingClose: String
    // These two lines keep the blocks apart so the scanner receiver
    // branches merge without touching each other.
    // Scanner receiver, settings and panel: add strings below this line.
    let scannerReceiverEnable: String
    let scannerReceiverEnableCaption: String
    let scannerReceiverPause: String
    let scannerReceiverPauseCaption: String
    let scannerReceiverStatusOff: String
    let scannerReceiverStatusNeedsPermission: String
    let scannerReceiverStatusPaused: String
    let scannerReceiverStatusConnectedFormat: String
    let scannerReceiverStatusNoDevice: String
    let scannerReceiverDevicesTitle: String
    let scannerReceiverDevicesNone: String
    let scannerReceiverConnectButton: String
    let scannerReceiverConnectCaption: String
    let scannerReceiverRemove: String
    let scannerReceiverRemoveDeviceFormat: String
    let scannerReceiverOutputTitle: String
    let scannerReceiverFieldKeyLabel: String
    let scannerReceiverEndKeyLabel: String
    let scannerReceiverKeyTab: String
    let scannerReceiverKeyReturn: String
    let scannerReceiverKeyNone: String
    let scannerReceiverOutputCaption: String
    let scannerReceiverAppsTitle: String
    let scannerReceiverAppsChosen: String
    let scannerReceiverAppsAll: String
    let scannerReceiverAppsNone: String
    let scannerReceiverAppsAdd: String
    let scannerReceiverAppsCaption: String
    let scannerReceiverAppsAllWarning: String
    let scannerReceiverAskFormat: String
    let scannerReceiverAskCaption: String
    let scannerReceiverAskAlways: String
    let scannerReceiverAskOnce: String
    let scannerReceiverAskDeny: String
    let scannerReceiverFieldsLabel: String
    let scannerReceiverFieldsBoth: String
    let scannerReceiverFieldsSerial: String
    let scannerReceiverFieldsPart: String
    let scannerReceiverFieldsCaption: String
    let scannerReceiverQuoteDigits: String
    let scannerReceiverQuoteDigitsCaption: String
    let scannerReceiverLogTitle: String
    let scannerReceiverLogKeep: String
    let scannerReceiverLogCaption: String
    let scannerReceiverLogNone: String
    let scannerReceiverLogClear: String
    let scannerReceiverLogClearConfirm: String
    let scannerReceiverResultTyped: String
    let scannerReceiverResultDuplicate: String
    let scannerReceiverResultDeferred: String
    let scannerReceiverResultRefused: String
    let scannerReceiverResultUncertain: String
    let versionFormat: String

    static func localized(_ language: AppLanguage) -> Strings {
        switch language {
        case .enUS: return .enUS
        case .ko: return .ko
        }
    }

    static let enUS = Strings(
        statusTooltip: "FixDock",
        menuSettings: "Settings…",
        menuQuit: "Quit FixDock",
        menuEdit: "Edit",
        menuUndo: "Undo",
        menuRedo: "Redo",
        menuCut: "Cut",
        menuCopy: "Copy",
        menuPaste: "Paste",
        menuSelectAll: "Select All",
        panelEmptyTitle: "Nothing installed yet",
        panelEmptyBody: "Open Settings to choose tools. URL cleaner runs in this build. The others are saved for a later build.",
        tabGeneral: "General",
        tabFeatures: "Features",
        tabShortcut: "Shortcut",
        tabPermissions: "Permissions",
        tabAbout: "About",
        languageTitle: "Language",
        languageCaption: "English and Korean are the languages this fork ships.",
        launchAtLogin: "Open at login",
        launchAtLoginCaption: "Available after FixDock is installed in /Applications. A copy in the build folder cannot register a stable login item.",
        launchAtLoginNeedsApplications: "Move FixDock to /Applications, then turn this on again.",
        launchAtLoginNeedsApproval: "macOS is waiting for approval. Turn FixDock on in System Settings → General → Login Items.",
        relaunch: "Relaunch FixDock",
        featuresIntro: "Install only the tools you want. A tool asks for its permission when you install it: \(enNames.accessibility) for the keyboard tools, \(enNames.fullDiskAccess) for the cleaner, \(enNames.screenRecording) for screenshot and the recorder.",
        featuresInstall: "Install",
        featuresRemove: "Remove",
        featuresInstallAll: "Install all",
        featuresRemoveAll: "Remove all",
        featuresRestartTitle: "Relaunch to finish unloading a tool that was running.",
        featuresRestartButton: "Relaunch",
        groupFiles: "Links and files",
        groupKeyboard: "Keyboard",
        groupTools: "Tools",
        featureURLCleanerName: "URL cleaner",
        featureURLCleanerSummary: "Strip tracking parameters from links you copy.",
        featureQuitProtectionName: "Quit and close protection",
        featureQuitProtectionSummary: "Ask before a shortcut quits an app or closes a window, and before Esc in the apps you pick.",
        featureCleaningModeName: "Cleaning mode",
        featureCleaningModeSummary: "Locks the keyboard while you clean the screen or keyboard.",
        featureSnippetsName: "Text snippets",
        featureSnippetsSummary: "Expand a short abbreviation into text you type often.",
        featureAirDropName: "AirDrop auto-zip",
        featureAirDropSummary: "Zip and compress photos as soon as they arrive by AirDrop.",
        featureCleanerName: "Cleaner",
        featureCleanerSummary: "Find caches, logs, leftovers and backups, and remove what you check.",
        featureScreenshotName: "Screenshot",
        featureScreenshotSummary: "Capture the screen and mark it up.",
        featureRecorderName: "Screen recorder",
        featureRecorderSummary: "Record the screen.",
        urlCleanerEnable: "Clean links you copy",
        urlCleanerEnableCaption: "When a copied link has tracking parameters, FixDock rewrites the clipboard with the clean link.",
        urlCleanerLocalNote: "Cleaning happens on this Mac. The link is not sent anywhere.",
        urlCleanerActiveNow: "Watching the clipboard",
        urlCleanerRulesTitle: "Cleaning rules",
        urlCleanerRulesAddSite: "Add a site",
        urlCleanerRulesAddButton: "Add",
        urlCleanerRulesCaption: "A site attaches these parameters to its share links to track where the link came from. On, a name is removed. Off, it stays. Names you add can be deleted.",
        urlCleanerRulesCoverageCaption: "The list covers a site’s different share paths, which is why it is long. A real link usually carries only a few of them.",
        urlCleanerRulesParameterPlaceholder: "Parameter name",
        urlCleanerRulesMatchCaption: "Write the name to the left of the =, like utm_source.",
        urlCleanerRulesRestoreSiteButton: "Turn on every rule for this site",
        urlCleanerRulesRemoveSiteButton: "Turn off every rule for this site",
        urlCleanerRulesRemoveButton: "Delete name",
        urlCleanerRulesCountSingular: "1 parameter",
        urlCleanerRulesCountPluralFormat: "%d parameters",
        urlCleanerRulesAllSites: "All sites",
        urlCleanerManualTitle: "Clean a link",
        urlCleanerInputPlaceholder: "Paste a link",
        urlCleanerClearButton: "Clear",
        urlCleanerPasteButton: "Paste",
        urlCleanerCopyButton: "Copy",
        urlCleanerOutputPlaceholder: "The cleaned link appears here",
        urlCleanerCopied: "Copied",
        urlCleanerNoURL: "That is not a web link",
        urlCleanerNoChange: "Nothing to remove",
        urlCleanerCleaned: "Cleaned",
        urlCleanerRemovedFormat: "Removed %@",
        disclosureExpanded: "Expanded",
        disclosureCollapsed: "Collapsed",
        quitProtectionIntro: "Configure each shortcut independently. The original action passes only after the selected confirmation.",
        quitProtectionAccessibilityCaption: "Protection uses \(enNames.accessibility) to observe only ⌘Q, ⌘W and Esc globally.",
        quitProtectionNeedsAccessibility: "Protection is off until FixDock has \(enNames.accessibility).",
        quitProtectionActiveNow: "Protecting",
        quitProtectionEnabled: "Protect this shortcut",
        quitProtectionEnabledCaption: "Other Command shortcuts continue to work normally.",
        quitProtectionEscapeEnabled: "Protect Esc",
        quitProtectionEscapeCaption: "One press of Esc no longer reaches the apps this applies to, so a web pop-up you are writing in stays open. Leaving full screen or closing the find bar takes the confirmation too. Combinations such as ⌥⌘Esc work as usual.",
        quitProtectionEscapeLimits: "It cannot stop a window that closes on a click outside it, or Esc while macOS hides keys from other apps (secure input, such as a password field).",
        quitProtectionMode: "Confirmation mode",
        quitProtectionHold: "Hold to confirm",
        quitProtectionDoublePress: "Double press",
        quitProtectionExtraModifier: "Require extra modifier",
        quitProtectionHoldDuration: "Hold duration",
        quitProtectionDoublePressInterval: "Double press interval",
        quitProtectionModifier: "Extra modifier",
        quitProtectionAppScope: "Applications",
        quitProtectionAllApps: "All applications",
        quitProtectionSelectedOnly: "Selected applications only",
        quitProtectionAllExceptSelected: "All except selected applications",
        quitProtectionExceptions: "Selected applications",
        quitProtectionNoExceptions: "No applications selected",
        quitProtectionAddApp: "Add application…",
        quitProtectionRemoveApp: "Remove",
        quitProtectionFeedback: "Show visual feedback",
        quitProtectionHoldQuitHUDFormat: "Hold %@ to quit",
        quitProtectionHoldCloseHUDFormat: "Hold %@ to close",
        quitProtectionHoldEscapeHUDFormat: "Hold %@ to send it",
        quitProtectionDoubleQuitHUDFormat: "Press %@ again to quit",
        quitProtectionDoubleCloseHUDFormat: "Press %@ again to close",
        quitProtectionDoubleEscapeHUDFormat: "Press %@ again to send it",
        quitProtectionExtraQuitHUDFormat: "Use %@ to quit",
        quitProtectionExtraCloseHUDFormat: "Use %@ to close",
        quitProtectionExtraEscapeHUDFormat: "Use %@ to send Esc",
        quitProtectionCancelHint: "Esc cancels",
        quitProtectionEscapeHeldHint: "FixDock held Esc back",
        quitProtectionShiftKey: "Shift",
        quitProtectionOptionKey: "Option",
        quitProtectionControlKey: "Control",
        permissionNeededNow: "An installed tool uses this.",
        cleaningModeStartNow: "Lock keyboard now",
        cleaningModePanelCaption: "Locks the keyboard so you can clean safely.",
        cleaningModeUnlockCaption: "Press Escape 5 times to end it. The setting below decides what the mouse can do.",
        cleaningModeNeedsAccessibility: "Cleaning mode needs \(enNames.accessibility) to lock the keyboard.",
        cleaningModeOverlayTitle: "Keyboard locked for cleaning",
        cleaningModeOverlaySubtitle: "Press Escape 5 times to unlock",
        cleaningModeOverlayUnlock: "Unlock",
        cleaningModeOverlayMouseHint: "Your mouse and trackpad still work",
        cleaningModeKeepScreenVisibleToggle: "Keep screen visible",
        cleaningModeKeepScreenVisibleCaption: "Shows a discreet indicator in the corner of the screen instead of blacking out content.",
        cleaningModeClickPolicyTitle: "Clicks while locked",
        cleaningModeClickPolicyAllow: "Allow clicks; click Unlock to end",
        cleaningModeClickPolicyHold: "Allow clicks; hold Unlock for 2 seconds",
        cleaningModeClickPolicyBlock: "Block clicks; unlock by itself after 3 minutes",
        cleaningModeClickPolicyCaption: "Escape 5 times unlocks in every mode. With clicks blocked the pointer still moves, but nothing on screen can be clicked.",
        cleaningModeOverlayHoldUnlock: "Hold to unlock",
        cleaningModeOverlayAutoUnlockHint: "Clicks are blocked. The lock ends by itself after 3 minutes.",
        snippetsEnable: "Expand snippets while typing",
        snippetsEnableCaption: "Type a trigger anywhere and it becomes its text. Everything stays on this Mac.",
        snippetsSecureNote: "Password fields are left alone. Text with a line break is pasted, and the clipboard is put back right after.",
        snippetsNeedsAccessibility: "Snippets do not expand until FixDock has \(enNames.accessibility).",
        snippetsActiveNow: "Active",
        keyTapSecureInputFormat: "Secure input is on (macOS names %@). While it is on, macOS shows typing to no other app, so this feature does not see keys. It comes back when that app turns it off: close its password or sign-in field, or quit it.",
        keyTapSecureInputExitedFormat: "Secure input is still on, but %@, the app macOS names for it, has quit. If it does not clear, log out and back in.",
        keyTapUnknownApp: "an unknown app",
        keyTapStartFailed: "macOS refused FixDock's keyboard monitor although \(enNames.accessibility) is on. FixDock retries every few seconds. If this stays, remove FixDock in System Settings › Privacy & Security › \(enNames.accessibility) and add it again.",
        keyTapCleaningStartFailed: "macOS refused FixDock's keyboard monitor although \(enNames.accessibility) is on, so the keyboard was not locked. If this stays, remove FixDock in System Settings › Privacy & Security › \(enNames.accessibility) and add it again.",
        keyTapParked: "macOS kept switching FixDock's keyboard monitor off for answering too slowly, so FixDock left it off to keep the keyboard responsive. It tries again in a few minutes.",
        keyTapStopped: "FixDock stopped its keyboard monitor after macOS kept refusing it or switching it off. Quit and reopen FixDock to try again. If this stays, remove FixDock in System Settings › Privacy & Security › \(enNames.accessibility) and add it again.",
        keyTapCleaningSecureInputFormat: "Secure input is on (macOS names %@). Keys may get past the lock.",
        feedbackButton: "Send Feedback…",
        feedbackTitle: "Feedback",
        feedbackCaption: "The copy holds your note, app and macOS versions, Mac model, language, which tools are on, and recent keyboard monitor events (secure input, taps that stopped). It has no typed text and no snippet contents. Send delivers exactly this to the FixDock developer's Discord through FixDock's own relay; Copy keeps it on this Mac.",
        feedbackCommentPrompt: "What went wrong?",
        feedbackPreviewLabel: "What will be sent",
        feedbackCopyButton: "Copy",
        feedbackCopied: "Copied",
        feedbackClose: "Close",
        feedbackSectionCaption: "Report a bug or share an idea.",
        feedbackKindBug: "Bug",
        feedbackKindIdea: "Features & Ideas",
        feedbackIdeaPrompt: "What would you like to share?",
        feedbackIncludeTechInfo: "Include technical info (app and macOS versions, Mac model, language)",
        feedbackIdeaNotice: "Send delivers your text to the FixDock developer's Discord through FixDock's own relay. Technical info is added only when the box is checked. Nothing else is collected. Every idea is read, but not every one can be built.",
        feedbackSendButton: "Send",
        feedbackSending: "Sending…",
        feedbackSent: "Sent. Thank you!",
        feedbackSendFailed: "Could not send. Copy it and open an issue on GitHub.",
        snippetsUnreadable: "The saved snippets could not be read, so editing is off to keep them from being overwritten.",
        snippetsAddButton: "Add snippet",
        snippetsNewTitle: "New snippet",
        snippetsEditTitle: "Edit snippet",
        snippetsNameLabel: "Name",
        snippetsNamePlaceholder: "Personal email",
        snippetsTriggerLabel: "Trigger",
        snippetsTriggerPlaceholder: ";email",
        snippetsReplacementLabel: "Text",
        snippetsExpansionLabel: "Expand",
        snippetsExpansionImmediate: "Right away",
        snippetsExpansionDelimiter: "After space, Tab or Return",
        snippetsIgnoreCaseLabel: "Ignore capitalization",
        snippetsVariablesHint: "Variables: {{date}}, {{time}}, {{datetime}}, {{clipboard}}",
        snippetsVariablesCaption: "They become the date, the time and the copied text at the moment of expansion. A format after a colon picks how they look, like {{date:yyyy-MM-dd}}.",
        snippetsEmptyList: "No snippets yet. Add the first one.",
        snippetsDuplicateTrigger: "Another snippet already uses this trigger.",
        snippetsTriggerTooShort: "The trigger needs at least 2 characters.",
        snippetsDeleteButton: "Delete",
        snippetsSaveButton: "Save",
        snippetsCancelButton: "Cancel",
        snippetsCountFormat: "%d snippets",
        snippetsCountSingularFormat: "%d snippet",
        snippetsKoreanVariablesHint: "Korean dates, in Korean on any Mac: {{date-ko}}, {{weekday-ko}}, or a format after a colon, like {{date-ko:M월 d일 (E)}}.",
        snippetsCursorHint: "{{cursor}} puts the cursor there once the text is in. The space, Tab or Return typed after the trigger is then left out.",
        snippetsShareTitle: "Share snippets",
        snippetsShareCaption: "Export saves every snippet to one file. Import adds the snippets you don't have yet and changes none of yours; one whose trigger you already use comes in turned off.",
        snippetsExportButton: "Export Snippets…",
        snippetsImportButton: "Import Snippets…",
        snippetsExportFailed: "The snippets could not be exported.",
        snippetsImportInvalid: "This is not a FixDock snippets file.",
        snippetsImportNewer: "This file is from a newer FixDock. Update FixDock to import it.",
        snippetsImportConfirmTitleFormat: "Import snippets from “%@”?",
        snippetsImportAddedFormat: "New: %d",
        snippetsImportOffFormat: "New, turned off because the trigger is already used: %d",
        snippetsImportSameFormat: "Already here: %d",
        snippetsImportSkippedFormat: "Skipped, empty or unreadable: %d",
        snippetsImportKeepsFormat: "Your snippets stay as they are. A copy of them is saved first in %@.",
        snippetsImportConfirm: "Import",
        snippetsImportNothing: "Nothing new to import.",
        snippetsImportSafetyFailed: "Your snippets could not be copied first, so nothing was imported.",
        snippetLibraryTitle: "Snippet library",
        snippetLibraryEnable: "Use the snippet library",
        snippetLibraryEnableCaption: "Keep titled texts in folders and pick one to paste, from the menu bar panel or the library window. Separate from the snippets above: nothing in the library expands while you type. It stays on this Mac.",
        snippetLibraryOpenButton: "Open Snippet Library…",
        snippetLibraryPanelCaption: "Pick a saved text to paste",
        snippetLibrarySearchPlaceholder: "Search titles and text",
        snippetLibraryFoldersHeader: "Folders",
        snippetLibraryNewFolder: "New Folder",
        snippetLibraryRenameFolder: "Rename…",
        snippetLibraryDeleteFolder: "Delete Folder…",
        snippetLibraryMoveUp: "Move Up",
        snippetLibraryMoveDown: "Move Down",
        snippetLibraryFolderNameLabel: "Folder name",
        snippetLibraryNewItem: "New Snippet",
        snippetLibraryEditItem: "Edit…",
        snippetLibraryPaste: "Paste",
        snippetLibraryItemTitleLabel: "Title",
        snippetLibraryItemTextLabel: "Text",
        snippetLibraryItemFolderLabel: "Folder",
        snippetLibraryNameEmpty: "Enter a name.",
        snippetLibraryTooLongFormat: "Up to %d characters (now %d).",
        snippetLibraryNameDuplicate: "A folder with this name already exists.",
        snippetLibraryCharacterCountFormat: "%d characters",
        snippetLibraryEmptyNoFolders: "No folders yet. Make a folder with New Folder, then add snippets to it.",
        snippetLibraryEmptyFolder: "No snippets in this folder. Add one with New Snippet.",
        snippetLibraryNoMatchesFormat: "No snippets match “%@”.",
        snippetLibraryUnreadable: "The library file could not be read. It is left as it is, and editing is off so nothing overwrites it.",
        snippetLibrarySaveFailed: "The change could not be saved.",
        snippetLibraryDeleteFolderTitleFormat: "Delete the folder “%@”?",
        snippetLibraryDeleteFolderMessageFormat: "The %d snippets in it are deleted with it. This cannot be undone.",
        snippetLibraryDeleteItemTitleFormat: "Delete the snippet “%@”?",
        snippetLibraryDeleteItemMessage: "This cannot be undone.",
        snippetLibraryPasteHint: "Return or a double-click pastes into the app you were using.",
        featureMediaName: "Media",
        featureMediaSummary: "Compress images and videos by hand.",
        mediaIntro: "Compress images and videos when you choose to. Everything happens on this Mac, and the originals are never changed.",
        mediaImageSection: "Image",
        mediaPresetLabel: "Compression",
        mediaPresetLow: "Low",
        mediaPresetMedium: "Medium",
        mediaPresetHigh: "High",
        mediaPresetLowCaption: "High quality, larger file.",
        mediaPresetMediumCaption: "Balanced quality and file size.",
        mediaPresetHighCaption: "Smaller file, lower quality.",
        mediaOutputLabel: "Output",
        mediaOutputZip: "One zip",
        mediaOutputFiles: "Separate files",
        mediaOutputZipCaption: "A compressed_images_YYYY-MM-DD zip is saved in the first file's folder.",
        mediaZipResultFormat: "%d files in %@ (%@)",
        mediaZipResultSingularFormat: "%d file in %@ (%@)",
        mediaErrorZip: "The zip could not be made, so nothing was saved.",
        mediaLocalNote: "Local. No network.",
        mediaMoreOptions: "More options in Settings",
        mediaToolImage: "Image",
        mediaToolVideo: "Video",
        mediaVideoSection: "Video",
        mediaSizingLabel: "Shrink by",
        mediaSizingResolution: "Resolution",
        mediaSizingFileSize: "File size",
        mediaVideoLowCaption: "Up to 1080p. High quality, larger file.",
        mediaVideoMediumCaption: "Up to 720p. Balanced quality and file size.",
        mediaVideoHighCaption: "Up to 540p. Smaller file, lower quality.",
        mediaTargetSizeLabel: "Target size",
        mediaMegabytesUnit: "MB",
        mediaTargetSizeCaption: "The video is encoded to fit under this size, lowering the resolution if it has to. MP4, H.264.",
        mediaVideoDropHint: "Drop videos here, or click to choose.",
        mediaVideoPrivacyNote: "Location and other private metadata are left out of the result.",
        mediaFileProgressFormat: "%d%%",
        mediaErrorNoVideo: "This file has no video.",
        mediaErrorTargetTooSmall: "The target size is too small for this video's length.",
        mediaErrorVideoUnsupported: "macOS cannot convert this video.",
        mediaErrorVideoFailed: "The video could not be compressed.",
        airdropEnable: "Zip photos received by AirDrop",
        airdropWatching: "Watching the Downloads folder",
        airdropProcessing: "Compressing a batch…",
        airdropFolderUnavailable: "FixDock cannot read the Downloads folder. Allow it in System Settings › Privacy & Security › Files and Folders.",
        airdropHowTitle: "What happens",
        airdropHowCandidates: "Only photos received by AirDrop. Images saved from a browser or a messenger are never touched.",
        airdropHowBatch: "Photos that arrive together become one batch, 5 seconds after the last one.",
        airdropHowZip: "Each batch becomes compressed_images_YYYY-MM-DD.zip in Downloads, with the photos named 1, 2, 3… in the order they were taken. Format and resolution stay.",
        airdropHowOriginals: "The originals go to the Trash only after the zip is checked. If anything fails, every original stays.",
        airdropHowOthers: "Videos and other files from the same AirDrop stay where they are.",
        airdropHowLocation: "Location (GPS) is removed from the compressed photos. Nothing leaves this Mac.",
        airdropKeptFormat: "%d originals stayed because they changed or could not go to the Trash.",
        airdropKeptSingularFormat: "%d original stayed because it changed or could not go to the Trash.",
        airdropOpenDownloads: "Open Downloads",
        airdropNotifyDoneFormat: "%d photos zipped into %@.",
        airdropNotifyDoneSingularFormat: "%d photo zipped into %@.",
        airdropNotifyFailed: "The batch could not be zipped. The photos were left in Downloads.",
        permissionFullDiskAccess: enNames.fullDiskAccess,
        permissionFullDiskAccessDetail: "The cleaner uses this to read caches, device backups and the Trash. A grant applies after a relaunch.",
        cleanerIntro: "Find caches, logs and other data you can remove. Nothing is removed until you check it and confirm.",
        cleanerPermanentNote: "Removal is permanent and cannot be undone.",
        cleanerNeedsFullDiskAccess: "The cleaner needs \(enNames.fullDiskAccess) before it can scan.",
        cleanerHomeUnusable: "The home folder could not be read safely, so the scan did not start.",
        cleanerScan: "Scan",
        cleanerScanning: "Scanning…",
        cleanerCancel: "Cancel",
        cleanerScanAgain: "Scan again",
        cleanerSafeSection: "Safe cleanup",
        cleanerReviewSection: "Review first",
        cleanerCatCaches: "App caches",
        cleanerCatLogs: "Logs older than 7 days",
        cleanerCatDeveloper: "Xcode build data",
        cleanerCatBrowserCaches: "Browser caches",
        cleanerCatDownloads: "Unfinished downloads",
        cleanerCatLeftovers: "Leftovers of deleted apps",
        cleanerCatLoginItems: "Login items of deleted apps",
        cleanerCatDeviceBackups: "iPhone and iPad backups",
        cleanerCatLargeDeveloper: "Xcode archives and simulators",
        cleanerCatTrash: "Trash",
        cleanerNothingFound: "Nothing to clean.",
        cleanerSelectedFormat: "%d of %d selected · %@",
        cleanerRemoveButtonFormat: "Remove %@",
        cleanerLockedHelp: "In use by a running app. Quit it to clean this.",
        cleanerExceptionHelp: "Never clean this",
        cleanerExceptionRemoveHelp: "Allow cleaning this again",
        cleanerRevealHelp: "Show in Finder",
        cleanerConfirmTitleFormat: "Remove %d items permanently?",
        cleanerConfirmTitleSingularFormat: "Remove %d item permanently?",
        cleanerConfirmMessageFormat: "%@ will be removed from: %@. This cannot be undone.",
        cleanerConfirmButton: "Remove permanently",
        cleanerBackupConfirmTitle: "Remove these device backups too?",
        cleanerBackupConfirmMessageFormat: "%@\n\nA removed backup cannot be restored. Make sure the device is backed up elsewhere.",
        cleanerRemoving: "Removing…",
        cleanerDoneFormat: "Removed %d items. %@ freed.",
        cleanerDoneSingularFormat: "Removed %d item. %@ freed.",
        cleanerNotRemovedFormat: "%d items were not removed:",
        cleanerNotRemovedSingularFormat: "%d item was not removed:",
        cleanerSkippedLabel: "skipped: changed since the scan or now in use",
        cleanerFailedLabel: "could not be removed",
        cleanerOpenButton: "Open",
        mediaPresetCaption: "PNG is lossless and ignores the level.",
        mediaFormatLabel: "Format",
        mediaFormatOriginal: "Keep original",
        mediaResizeToggle: "Limit the longest edge",
        mediaPixelsFormat: "%d px",
        mediaMetadataLabel: "Metadata",
        mediaMetadataKeep: "Keep all",
        mediaMetadataRemoveLocation: "Remove location (GPS)",
        mediaMetadataRemoveAll: "Remove all",
        mediaDropHint: "Drop images here, or click to choose.",
        mediaOutputCaption: "Each result is saved next to its original as name-compressed.",
        mediaRunningFormat: "Compressing %d of %d",
        mediaCancel: "Cancel",
        mediaCancelled: "Cancelled. Files already saved stay.",
        mediaClearResults: "Clear",
        mediaShowInFinder: "Show",
        mediaResultSizeFormat: "%@ → %@ (%@ smaller)",
        mediaResultGrewFormat: "%@ → %@ (larger in the new format)",
        mediaResultKeptOriginal: "Could not get smaller, so the original image was saved as is.",
        mediaSkippedFormat: "%d files skipped because they are not the chosen kind.",
        mediaSkippedSingularFormat: "%d file skipped because it is not the chosen kind.",
        mediaErrorUnreadable: "Could not read this image.",
        mediaErrorUnsupported: "macOS cannot save this format.",
        mediaErrorTooLarge: "Too large to process.",
        mediaErrorEncode: "Could not encode the image.",
        mediaErrorLocation: "The location could not be removed, so nothing was saved.",
        mediaErrorWrite: "Could not save next to the original.",
        shortcutTitle: "Open the panel",
        shortcutCaption: "Works without \(enNames.accessibility). The default is Control-Option-Command-F.",
        shortcutRecord: "Record shortcut",
        shortcutRecording: "Press the new shortcut.",
        shortcutEscapeHint: "Escape cancels.",
        shortcutDeleteHint: "Delete restores the default.",
        shortcutFailed: "macOS did not accept this shortcut. Try another combination.",
        permissionsIntro: "The keyboard tools need \(enNames.accessibility): quit and close protection, cleaning mode, text snippets and the fast Korean/English switch. The cleaner needs \(enNames.fullDiskAccess). Screenshot and the screen recorder need \(enNames.screenRecording). Options that need more (the recorder's microphone and system audio) ask when you turn them on.",
        permissionAccessibility: enNames.accessibility,
        permissionAccessibilityDetail: "Quit and close protection uses this to see ⌘Q and ⌘W, cleaning mode to lock the keyboard, text snippets to see triggers and type their text, and the fast Korean/English switch to see its key.",
        permissionScreenRecording: enNames.screenRecording,
        permissionScreenRecordingDetail: "The screenshot tool and the screen recorder need this. A grant applies only after a relaunch.",
        permissionNotNeededYet: "Not needed in this build.",
        permissionRequest: "Request…",
        permissionGranted: "Granted",
        guideTitle: "Allow access",
        guideStepOpen: "System Settings opens the privacy list.",
        guideStepToggle: "Turn FixDock on. If the switch is already on and nothing happens, start over.",
        guideStepReturn: "Come back here. This card notices the grant.",
        guideWaiting: "Waiting for the grant…",
        guideGranted: "Granted",
        guideRelaunch: "Relaunch",
        guideStaleHint: "A switch left by an older copy stays on while this copy is still blocked.",
        guideStartOver: "Start over",
        guideClose: "Close",
        guideDragLead: "Check the list, then follow the line that matches.",
        guideCaseMissingTitle: "Not in the list",
        guideCaseMissingAction: "Drag the FixDock icon onto the list.",
        guideCaseOffTitle: "In the list, switched off",
        guideCaseOffAction: "Turn its switch on.",
        guideCaseStuckTitle: "On, but nothing changes",
        guideCaseStuckAction: "If more than one FixDock is listed, each row belongs to a different copy. Start over removes this copy's entry; then drag the icon in.",
        guideDragConfirm: "Confirm with Touch ID or your password in System Settings.",
        onboardingWelcomeTitle: "FixDock",
        onboardingWelcomeBody: "A small set of menu bar tools for people who use a Mac in Korean. Install only the tools you want from Settings › Features; each asks for a permission only when it needs one. Control-Option-Command-F opens the panel. FixDock is a modified unofficial fork of vorssaint-utils. It is not affiliated with the original authors. It is free under GPL-3.0 and sends no analytics. It uses the network only to check GitHub for FixDock updates, which you can turn off in Settings › About, and to send feedback when you press Send.",
        onboardingLanguageTitle: "Language",
        onboardingFeaturesTitle: "Tools",
        onboardingFeaturesBody: "Install the tools you want now, or later in Settings › Features. A tool does nothing until it is installed.",
        onboardingPermissionsTitle: "Permissions",
        onboardingPermissionsBody: "A tool asks for a permission only when you install it or turn on an option that needs one. The keyboard tools need \(enNames.accessibility): quit and close protection watches ⌘Q and ⌘W, cleaning mode blocks keys only while it is on, text snippets look for your triggers, and the fast Korean/English switch watches for its key. The cleaner needs \(enNames.fullDiskAccess) to list caches and logs and removes only what you check. Screenshot and the screen recorder need \(enNames.screenRecording) and read the screen only while you capture or record; the microphone and system audio are used only when you turn them on. Nothing leaves your Mac. For these three, FixDock opens the list in System Settings and shows a card with its icon: drag the icon into the list, or turn its switch on if it is already there.",
        onboardingFinishTitle: "The icon is in the menu bar",
        onboardingFinishBody: "Click it for the panel. Control-Option-Command-F opens it from anywhere. Right-click the icon for Settings and Quit.",
        onboardingContinue: "Continue",
        onboardingBack: "Back",
        onboardingSkip: "Skip",
        onboardingGetStarted: "Get started",
        aboutFork: "FixDock is a modified unofficial fork of vorssaint-utils. The original is GPL-3.0-or-later. Copyright (C) 2026 Vorssaint and the vorssaint-utils contributors. This build removes the original name, icon, signing identity, and update feed, and checks FixDock's own releases for updates. It is not an official release.",
        aboutLicense: "License: GNU General Public License v3.0 or later. See the LICENSE and NOTICE files.",
        aboutNoTelemetry: "No account and no analytics. FixDock uses the network only for the update check below and for feedback you choose to send.",
        aboutUpstreamButton: "Original project",
        aboutRepositoryButton: "FixDock source",
        screenCapturePageTitle: "Screen capture",
        screenshotToolScreenshot: "Screenshot",
        screenshotToolRecording: "Screen recording",
        screenshotRecordingLater: "Screen recording comes in a later update.",
        screenshotFilePrefix: "Screenshot",
        screenshotCaptureFailed: "The capture failed.",
        screenshotFolderUnavailable: "The save folder is missing or read-only, so the capture was not saved as a file.",
        screenshotPanelFullScreen: "Full screen",
        screenshotHint: "Drag for an area · click a window · Return for the whole screen",
        screenshotHintScrolling: "Scrolling capture: drag the area to scroll",
        screenshotHintText: "Text: drag over the text to copy it · click a window · Return for the whole screen",
        screenshotKeyRepeat: "Last area",
        screenshotKeyLoupe: "Loupe",
        screenshotKeyLoupeLarge: "Loupe (large)",
        screenshotKeyColor: "Copy colour",
        screenshotKeyScroll: "Scrolling",
        screenshotKeyText: "Copy text",
        screenshotKeyCancel: "Cancel",
        screenshotNoLastRegion: "No earlier area on this display.",
        screenshotColorNeedsLoupe: "Turn on the loupe (Z) to pick a colour.",
        screenshotColorCopied: "Copied %@",
        screenshotKeyEditColor: "Edit colour",
        colorEditorTitle: "Colour Editor",
        colorEditorBefore: "Picked",
        colorEditorAfter: "Edited",
        colorEditorHue: "Hue",
        colorEditorSaturation: "Saturation",
        colorEditorLightness: "Lightness",
        colorEditorCopy: "Copy",
        colorEditorCopied: "Copied",
        colorEditorInvalidHex: "Not a HEX colour. Type three or six hex digits, such as #FF8000.",
        colorEditorInvalidRGB: "Not an RGB colour. Type three whole numbers from 0 to 255, such as 255, 128, 0.",
        colorEditorInvalidHSL: "Not an HSL colour. Type a hue from 0 to 360 and two percents from 0 to 100, such as 30, 100%, 50%.",
        colorEditorReset: "Back to Picked",
        colorEditorEyedropper: "Eyedropper",
        colorEditorHistoryNote: "Return applies what you typed. Copy puts that row on the clipboard, and clipboard history keeps it while history is on.",
        colorEditorBeforeHistory: "Original",
        colorEditorResetHistory: "Back to Original",
        colorEditorOpacityDroppedFormat: "Opacity %d%% left out: the editor and its copies use solid colours.",
        clipboardHistoryEditColor: "Edit Colour…",
        screenshotKeyHelpEditColor: "Open the colour under the loupe in the colour editor",
        screenshotKeyHelpText: "Copy the text in the next area instead of a picture",
        screenshotTextReading: "Reading text…",
        screenshotTextCopied: "Text copied: %@",
        screenshotScrollingPrompt: "Scroll the area, then press Done. Esc cancels.",
        screenshotScrollingHeight: "%ld px so far",
        screenshotScrollingDone: "Done",
        screenshotScrollingSkipped: "%ld frames did not line up and were skipped. Scroll more slowly.",
        screenshotScrollingLimited: "Scrolling capture stopped at its limit (%@ px or %ld minutes). The rest is not in the capture.",
        screenshotNeedsPermission: "Screenshots need the \(enNames.screenRecording) permission.",
        screenshotGrantPermission: "Allow \(enNames.screenRecording)…",
        screenshotShortcutsTitle: "Shortcuts",
        screenshotShortcutOverlay: "Capture overlay",
        screenshotShortcutFullScreen: "Full screen at once",
        screenshotAfterTitle: "After a capture",
        screenshotSaveToFile: "Save as a PNG file",
        screenshotFolder: "Folder",
        screenshotChooseFolder: "Choose…",
        screenshotUseDesktop: "Use Desktop",
        screenshotCopyToClipboard: "Copy to the clipboard",
        screenshotNothingHappens: "With both off, a capture goes nowhere.",
        screenshotKeysTitle: "In the overlay",
        screenshotKeyHelpScreenshot: "Screenshot",
        screenshotKeyHelpRecording: "Screen recording",
        screenshotKeyHelpRepeat: "Capture the last area on this display again",
        screenshotKeyHelpLoupe: "Loupe: off, regular, large (Shift goes back); arrow keys move one pixel, Shift ten",
        screenshotKeyHelpColor: "Copy the colour under the loupe in the chosen format",
        screenshotKeyHelpScroll: "Scrolling capture of the next area",
        screenshotKeyHelpFull: "Whole display under the pointer",
        screenshotKeyHelpMove: "Hold while dragging to move the area",
        screenshotWindowLimit: "A window is captured on its own, without its shadow. Sheets and dialogs attached to it are not included.",
        shortcutConflict: "Another FixDock shortcut already uses that combination.",
        screenshotShowPreview: "Pin the capture on screen",
        screenshotPreviewSavesOnly: "Save on the pin writes a file to the folder. \"Save as a PNG file\" also saves every capture as it is taken.",
        screenshotPreviewShare: "Share",
        screenshotPreviewSave: "Save",
        screenshotPreviewCopy: "Copy",
        screenshotPreviewEdit: "Edit",
        screenshotPreviewQR: "Show the QR code's content",
        screenshotPreviewTextCopied: "Text copied",
        screenshotToastCopied: "Copied!",
        screenshotToastSaved: "Saved!",
        screenshotPreviewNoText: "No text found",
        screenshotPreviewDragHint: "Drag into Finder or another app",
        screenshotPreviewPositionTitle: "Preview position",
        screenshotPreviewPositionAutomatic: "Beside the capture",
        screenshotPreviewPositionBottomRight: "Bottom right",
        screenshotPreviewPositionBottomLeft: "Bottom left",
        screenshotPreviewPositionTopRight: "Top right",
        screenshotPreviewPositionTopLeft: "Top left",
        screenshotLoupeTitle: "Loupe",
        screenshotLoupeAtStart: "Turn on the loupe when the overlay opens",
        screenshotOverlayTitle: "Capture overlay",
        screenshotCaptureSounds: "Play sounds when capturing",
        screenshotCaptureSoundsNote: "A beep when a drag starts and a shutter when the capture is taken, at the alert volume and on the sound effects output chosen in Sound settings.",
        screenshotSnapToLines: "Snap the selection to horizontal and vertical lines",
        screenshotColorFormatTitle: "Colour format",
        screenshotColorFormatHex: "HEX",
        screenshotColorFormatHexPlain: "HEX without #",
        screenshotColorFormatRGB: "RGB",
        screenshotColorFormatHSL: "HSL",
        screenshotQRTitle: "QR code",
        screenshotQRCopy: "Copy",
        screenshotQROpen: "Open link",
        screenshotPinSaveAs: "Save As…",
        screenshotPinOpacity: "Opacity",
        screenshotPinClose: "Close",
        screenshotPinCloseAll: "Close all pins",
        screenshotPinExtractText: "Extract Text",
        screenshotPinSettings: "Settings",
        screenshotPinShortcuts: "Keyboard Shortcuts",
        screenshotPinOpenSettings: "Screenshot Settings…",
        screenshotPinHiddenFormat: "%d hidden pins",
        screenshotPinTextTitle: "Text in the capture",
        screenshotPinTextCopyAll: "Copy All",
        screenshotEditorTitle: "Edit capture",
        screenshotEditorToolSelect: "Select",
        screenshotEditorToolArrow: "Arrow",
        screenshotEditorToolText: "Text",
        screenshotEditorToolRect: "Rectangle",
        screenshotEditorToolFreehand: "Pen",
        screenshotEditorToolLine: "Line",
        screenshotEditorToolEllipse: "Ellipse",
        screenshotEditorColor: "Colour",
        screenshotEditorStroke: "Line width",
        screenshotEditorTextSize: "Text size",
        screenshotEditorBringForward: "Bring forward",
        screenshotEditorSendBackward: "Send backward",
        screenshotEditorTextPlaceholder: "Type text",
        screenshotEditorZoomFit: "Fit to window",
        screenshotEditorZoomActual: "Actual size",
        screenshotEditorZoomHint: "Pinch, or scroll with Control held, to zoom",
        screenshotEditorSaveMenu: "Save options",
        screenshotEditorDone: "Done",
        screenshotEditorDiscardTitle: "Discard your edits?",
        screenshotEditorDiscardMessage: "The edited capture has not been saved, copied or kept with Done.",
        screenshotEditorDiscard: "Discard",
        screenshotEditorCancel: "Cancel",
        screenshotEditorToolBlur: "Blur",
        screenshotEditorToolCrop: "Crop",
        screenshotEditorToolSticker: "Sticker",
        screenshotEditorToolHighlight: "Highlighter",
        screenshotEditorToolCounter: "Number",
        screenshotEditorToolRedact: "Solid block",
        screenshotEditorToolSpotlight: "Spotlight",
        screenshotEditorMoreTools: "More tools",
        screenshotEditorArrowStyle: "Arrow style",
        screenshotEditorArrowFilled: "Solid",
        screenshotEditorArrowOutline: "Outline",
        screenshotEditorArrowOpen: "Open",
        screenshotEditorArrowDoubleEnded: "Double-ended",
        screenshotEditorArrowScribbly: "Scribbly",
        screenshotEditorBlurStyle: "Blur style",
        screenshotEditorBlurPixelate: "Pixelate",
        screenshotEditorBlurErase: "Erase",
        screenshotEditorBlurTextOnly: "Text only",
        screenshotEditorBlurStrength: "Blur strength",
        screenshotEditorSpotlightDim: "Dim outside",
        screenshotEditorShadows: "Shadows",
        screenshotEditorToolBalloon: "Speech balloon",
        screenshotEditorDashed: "Dashed line",
        screenshotEditorTextOutline: "Outlined text",
        screenshotEditorDuplicate: "Duplicate",
        screenshotEditorCropRatio: "Crop ratio",
        screenshotEditorCropRatioFree: "Free",
        screenshotEditorCropRatioOriginal: "Original",
        screenshotEditorCropRatioCustom: "Custom…",
        screenshotEditorCropRatioWidth: "Width",
        screenshotEditorCropRatioHeight: "Height",
        screenshotEditorRotateLeft: "Rotate left",
        screenshotEditorRotateRight: "Rotate right",
        screenshotEditorFlipHorizontal: "Flip horizontally",
        screenshotEditorFlipVertical: "Flip vertically",
        screenshotEditorExport: "Export…",
        screenshotEditorExportFormat: "Format:",
        screenshotEditorExportSize: "Size:",
        screenshotEditorExportNoTransparency: "JPEG has no transparency, so clear areas turn white.",
        screenshotEditorExportFailed: "Could not write the file.",
        screenshotEditorCropApply: "Crop",
        screenshotEditorToolExpandCanvas: "Expand canvas",
        screenshotEditorPastedImage: "Pasted image",
        screenshotEditorCanvasFill: "Fill",
        screenshotEditorCanvasFillWhite: "White",
        screenshotEditorCanvasFillClear: "Transparent",
        screenshotEditorCanvasFillCustom: "Custom",
        screenshotEditorCanvasHint: "Drag a handle on the edge to add space",
        screenshotEditorBackdrop: "Backdrop",
        screenshotEditorBackdropNone: "None",
        screenshotEditorBackdropPreset: "Gradient preset",
        screenshotEditorBackdropSaved: "Saved backdrop",
        screenshotEditorBackdropWallpaper: "Current desktop picture",
        screenshotEditorBackdropChooseImage: "Choose an image…",
        screenshotEditorBackdropSolid: "Solid",
        screenshotEditorBackdropGradient: "Gradient",
        screenshotEditorBackdropSave: "Save this backdrop",
        screenshotEditorPresetRemove: "Remove",
        screenshotEditorBackdropPadding: "Margin",
        screenshotEditorBackdropCorners: "Corners",
        screenshotEditorBackdropBlur: "Blur",
        screenshotEditorWatermark: "Watermark",
        screenshotEditorWatermarkText: "Text",
        screenshotEditorWatermarkImage: "Image",
        screenshotEditorWatermarkPlaceholder: "Watermark text",
        screenshotEditorWatermarkSave: "Save this watermark",
        screenshotEditorWatermarkPosition: "Position",
        screenshotEditorWatermarkSize: "Size",
        screenshotEditorWatermarkRotation: "Rotation",
        screenshotEditorAnchorTopLeading: "Top left",
        screenshotEditorAnchorTop: "Top",
        screenshotEditorAnchorTopTrailing: "Top right",
        screenshotEditorAnchorLeading: "Left",
        screenshotEditorAnchorCenter: "Centre",
        screenshotEditorAnchorTrailing: "Right",
        screenshotEditorAnchorBottomLeading: "Bottom left",
        screenshotEditorAnchorBottom: "Bottom",
        screenshotEditorAnchorBottomTrailing: "Bottom right",
        screenshotEditorToolOrder: "Tool order and keys",
        screenshotToolKeysTitle: "Editor tools",
        screenshotToolKeysToggle: "Keys pick tools",
        screenshotToolKeysCaption: "The first nine tools in the editor's rail get keys 1 to 9. Click a tool's key to give it another number, which moves it into that place, or a single key of its own.",
        screenshotToolKeyNone: "No key",
        screenshotToolMoveUp: "Move up",
        screenshotToolMoveDown: "Move down",
        screenshotToolOrderReset: "Reset order",
        screenshotToolKeyPress: "Press a key",
        screenshotToolKeyRecordingHint: "A digit moves the tool into that place; any other key becomes its own. Delete clears, Escape cancels.",
        screenshotToolKeyReserved: "The editor uses this key itself.",
        screenshotToolKeyTaken: "%@ already uses this key.",
        screenshotToolKeyRemove: "Remove its own key",
        // Screen recorder (7.7 A+B): add strings below this line.
        recorderPermissionMicrophone: "Microphone",
        recorderPermissionMicrophoneDetail: "Lets a screen recording include your voice when you turn the microphone on for it.",
        recorderPermissionAudioCapture: "System audio recording",
        recorderPermissionAudioCaptureDetail: "Lets a screen recording include the Mac's sound on macOS 14.4 and later. macOS asks the first time a recording with sound starts; FixDock can only tell it was granted after a recording heard sound.",
        recorderFilePrefix: "Screen Recording",
        recorderRecordFailed: "The screen could not be recorded",
        recorderMicrophoneUnavailable: "Microphone unavailable, recording without it",
        recorderWindowHearsWholeMac: "Recording all Mac sound, not just this app",
        recorderStoppedNoSpace: "Recording stopped, the disk is almost full",
        recorderNoSpaceTitle: "Not enough space to record",
        recorderNoSpaceMessage: "Free up some space on the disk and try again.",
        recorderIndicatorTooltip: "Recording controls",
        recorderPause: "Pause recording",
        recorderResume: "Resume recording",
        recorderStop: "Stop recording",
        recorderSavedFormat: "Saved as %@",
        recorderFolderUnavailable: "The recording was not saved: the save folder is missing or not writable.",
        recorderSaveElsewhereMessage: "The save folder is missing or not writable. Choose where to save the recording.",
        recorderCountdownLabel: "Countdown",
        recorderCountdownOff: "Off",
        recorderCountdownSecondsFormat: "%d s",
        recorderQualityLabel: "Export quality",
        recorderQualitySmall: "Small file",
        recorderQualityBalanced: "Balanced",
        recorderQualityHigh: "High",
        recorderQualityCaption: "Used when the editor exports. The recording itself is always kept at high quality.",
        recorderFrameRateLabel: "Frames per second",
        recorderFrameRateFormat: "%d fps",
        recorderSystemAudioToggle: "Record the sound of the Mac",
        recorderSystemAudioCaption: "Goes into its own track. On macOS 14.4 and later macOS asks for system audio recording the first time.",
        recorderMicrophoneToggle: "Record the microphone",
        recorderMicrophoneCaption: "Your voice goes into its own track.",
        recorderPointerToggle: "Record the pointer and clicks",
        recorderPointerCaption: "Kept beside the recording for the editor to draw. Off: the system pointer is recorded into the movie instead.",
        recorderTypingToggle: "Record when you type",
        recorderTypingCaption: "Only the moments keys were pressed, never which keys. Needs \(enNames.accessibility).",
        recorderStartHint: "Press Control-Option-Command-4, then 2. Drag an area, click a window or press Return for the whole screen.",
        recorderStopHint: "Stop with the indicator at the top of the screen or Control-Option-Command-4.",
        recorderNeedsScreenshot: "Recording starts from the capture overlay, which comes with the Screenshot tool. Install Screenshot in Features to record.",
        recorderFolderFormat: "Saved in the screenshot folder: %@",
        recorderRecordingFormat: "Recording %@",
        recorderSectionStart: "Start",
        recorderSectionCapture: "What is recorded",
        recorderPreviewShowInFinder: "Show in Finder",
        recorderPreviewShare: "Share",
        recorderPreviewEdit: "Edit",
        recorderPreviewClose: "Close",
        recorderPreviewDragHint: "Drag the movie into Finder or another app",
        // These two lines keep the blocks apart so the A+B and C
        // branches merge without touching each other.
        // Screen recorder editor (7.7 C): add strings below this line.
        recorderEditorAddBlurButton: "Blur an area",
        recorderEditorAddImageButton: "Add image",
        recorderEditorAddTextButton: "Add text",
        recorderEditorAddZoomButton: "Add a zoom",
        recorderEditorAudioVolumeLabel: "Volume",
        recorderEditorBackgroundSectionLabel: "Background",
        recorderEditorBackToOptions: "All options",
        recorderEditorBlurCaption: "Hidden for as long as its block lasts on the timeline.",
        recorderEditorBlurLaneEmptyHint: "Click here to add a blur",
        recorderEditorBlurLaneLabel: "Blur",
        recorderEditorBlurPickArea: "Choose the area",
        recorderEditorBlurPickAreaHint: "Drag over what should stay hidden",
        recorderEditorCancelButton: "Cancel",
        recorderEditorClickRingToggle: "Mark where you click",
        recorderEditorCopiedHUD: "Recording copied",
        recorderEditorCopyAndDeleteButton: "Copy and delete",
        recorderEditorCopyButton: "Copy",
        recorderEditorCopyGIFButton: "Copy as GIF",
        recorderEditorCreateAutomaticZooms: "Create automatic zooms",
        recorderEditorCutOutButton: "Cut out",
        recorderEditorDiscardButton: "Delete",
        recorderEditorDiscardMessage: "It has not been saved anywhere yet.",
        recorderEditorDiscardSavedMessage: "Saved and copied files will stay where they are.",
        recorderEditorDiscardTitle: "Delete this recording?",
        recorderEditorEditorTitle: "Recording",
        recorderEditorExportCustom: "Custom speed",
        recorderEditorExportDuration: "Export duration",
        recorderEditorExportFailed: "The recording could not be saved",
        recorderEditorExportingLabel: "Saving…",
        recorderEditorExportPreviewNote: "Applies to video and GIF. The editing preview stays at 1×; the original recording is unchanged.",
        recorderEditorExportSpeed: "Export speed",
        recorderEditorFolderLabel: "Save to",
        recorderEditorImageImportFailed: "Couldn’t add this image.",
        recorderEditorImageLaneEmptyHint: "Click here to add an image",
        recorderEditorImageLaneLabel: "Image",
        recorderEditorImageOpacityLabel: "Opacity",
        recorderEditorImagePositionLabel: "Position",
        recorderEditorImageSizeLabel: "Size",
        recorderEditorLookClean: "Smooth",
        recorderEditorLookLabel: "Look",
        recorderEditorLookRaw: "Original",
        recorderEditorLookStudio: "Studio",
        recorderEditorMicrophoneTrackLabel: "Microphone",
        recorderEditorNoPointerNote: "This recording has no pointer track, so there is nothing to smooth. Zooms placed by hand still work.",
        recorderEditorPointerSectionLabel: "Pointer",
        recorderEditorPointerShowToggle: "Draw the pointer",
        recorderEditorPointerSizeLabel: "Size",
        recorderEditorPointerSmoothingCinematic: "Cinematic",
        recorderEditorPointerSmoothingLabel: "Smoothing",
        recorderEditorPointerSmoothingLight: "Light",
        recorderEditorPointerSmoothingOff: "None",
        recorderEditorPointerSmoothingSmooth: "Smooth",
        recorderEditorPresetNamePlaceholder: "Preset name",
        recorderEditorPresetsButton: "Presets",
        recorderEditorQualityBalanced: "Balanced",
        recorderEditorQualityHigh: "High",
        recorderEditorQualityLabel: "Quality",
        recorderEditorQualitySmall: "Small file",
        recorderEditorRegenerateZooms: "Back to one per click",
        recorderEditorRemoveAudio: "Remove",
        recorderEditorRemovePreset: "Remove preset",
        recorderEditorRemoveText: "Remove",
        recorderEditorRemoveZoom: "Remove",
        recorderEditorRestoreAudio: "Restore",
        recorderEditorSaveAsButton: "Save as…",
        recorderEditorSaveButton: "Save",
        recorderEditorSavedHUDFormat: "Saved to %@",
        recorderEditorSaveGIFButton: "Save as GIF",
        recorderEditorSavePreset: "Save current preset…",
        recorderEditorSaveVideoButton: "Save",
        recorderEditorShapeLabel: "Shape",
        recorderEditorShapeOriginal: "Original",
        recorderEditorShapeSquare: "Square",
        recorderEditorShapeVertical: "Tall",
        recorderEditorShapeWide: "Wide",
        recorderEditorSystemAudioTrackLabel: "Mac sound",
        recorderEditorTextColorLabel: "Colour",
        recorderEditorTextContentLabel: "Text",
        recorderEditorTextLaneEmptyHint: "Click here to add text",
        recorderEditorTextPlaceholder: "Your text here",
        recorderEditorTextPositionLabel: "Position",
        recorderEditorTextSizeLabel: "Size",
        recorderEditorThisBlurLabel: "This blur",
        recorderEditorThisImageLabel: "This image",
        recorderEditorThisTextLabel: "This text",
        recorderEditorThisZoomLabel: "This zoom",
        recorderEditorTypingZoomCaption: "After a click, typing keeps the automatic zoom on that spot.",
        recorderEditorTypingZoomToggle: "Keep zoomed in while typing",
        recorderEditorZoomAmountLabel: "How close",
        recorderEditorZoomEmptyCaption: "Create them from your clicks or add one on the timeline.",
        recorderEditorZoomEmptyTitle: "No zooms yet",
        recorderEditorZoomFollowsPointer: "Follows the pointer",
        recorderEditorZoomLaneEmptyHint: "Click here to add a zoom",
        recorderEditorZoomPickSpot: "Pick a spot",
        recorderEditorZoomPickSpotHint: "Click the picture to aim it",
        recorderEditorZoomSectionLabel: "Zoom",
        recorderEditorZoomToggle: "Zoom in on every click",
        recorderEditorZoomWhereLabel: "Where it looks",
        recorderEditorSettingsSection: "Editor",
        recorderEditorSettingsAutomaticZoomToggle: "Add zooms automatically",
        recorderEditorSettingsAutomaticZoomCaption: "Turn this off to start new recordings without zooms. You can still add them in the editor.",
        recorderEditorSettingsGIFSizeLabel: "GIF size",
        recorderEditorSettingsGIFSizeSmall: "Small",
        recorderEditorSettingsGIFSizeMedium: "Medium",
        recorderEditorSettingsGIFSizeLarge: "Large",
        recorderEditorSettingsGIFFrameRateLabel: "GIF smoothness",
        panelQuickActionsTitle: "Quick actions",
        panelOnOffTitle: "On and off",
        panelEditCard: "Edit this card",
        panelEditDone: "Done",
        panelResetCard: "Reset order and shown rows",
        panelHideItem: "Hide from the panel",
        panelShowItem: "Show in the panel",
        panelHiddenItem: "Hidden",
        panelDragHint: "Drag to reorder",
        panelBack: "Back",
        panelPermissionMissingFormat: "Needs %@",
        updatesTitle: "Updates",
        updateAutomaticToggle: "Check for updates automatically",
        updateShowNotesToggle: "Show release notes before updating",
        updateCheckNow: "Check now",
        updateCheckingStatus: "Checking…",
        updateUpToDateStatus: "You're on the latest version.",
        updateAvailableFormat: "Update available: v%@",
        updateInstallButton: "Download and install",
        updateOpenReleasePage: "Open release page",
        updateDownloadingFormat: "Downloading update… %d%%",
        updateDownloadingStatus: "Downloading update…",
        updateVerifyingStatus: "Checking the download…",
        updateRestartingStatus: "Installing and restarting…",
        updateCheckFailedFormat: "Couldn't check: %@",
        updateInstallFailedFormat: "Couldn't install: %@",
        updateLastCheckedFormat: "Last checked: %@",
        updateInertCaption: "This build doesn't update itself.",
        updateManualTranslocated: "Move FixDock to /Applications to update it here.",
        updateManualOutsideApplications: "FixDock updates itself only in /Applications.",
        updateManualNotWritable: "You can't change this copy. Download the update from the release page.",
        updateManualOtherVolume: "This copy is on another disk. Download the update from the release page.",
        updateBannerTitle: "Update available",
        updateBannerAction: "Update",
        updatePreviewTitleFormat: "FixDock v%@ is available",
        updatePreviewCurrentFormat: "You have v%@.",
        updatePreviewSkipNotes: "Don't show release notes before updating",
        updatePreviewCancel: "Cancel",
        menuCheckForUpdates: "Check for Updates…",
        updateUpdatedNoticeFormat: "Updated to v%@.",
        updateRolledBackNoticeFormat: "v%1$@ didn't start, so v%2$@ was kept.",
        updateNotAppliedNoticeFormat: "The update to v%@ wasn't applied.",
        updateRestoreFailedNotice: "The update failed and the previous copy couldn't be put back. Download FixDock from the release page.",
        whatsNewTitle: "What's new in FixDock",
        whatsNewCaption: "Every version's changes stay in Settings › Update log.",
        whatsNewClose: "Continue",
        updateFailureUnreachable: "GitHub can't be reached.",
        updateFailureRateLimited: "GitHub asked to wait. Try again later.",
        updateFailureServer: "GitHub answered with an error.",
        updateFailureUnreadable: "The release information couldn't be read.",
        updateFailureReleaseIncomplete: "The newest release isn't complete yet.",
        updateFailureBusyRecording: "Finish the recording first.",
        updateFailureBusyMedia: "Wait for the media job to finish.",
        updateFailureBusyCleaning: "Turn off cleaning mode first.",
        updateFailureDownload: "The download didn't finish.",
        updateFailureDigest: "The download doesn't match the release.",
        updateFailureArchive: "The download isn't the FixDock release that was offered.",
        updateFailureSignature: "The new version isn't signed by FixDock's developer and notarized by Apple.",
        updateFailureDisk: "The download couldn't be saved.",
        updateFailureHandoff: "The installer couldn't start.",
        featureInputSwitchName: "Fast Korean/English switch",
        featureInputSwitchSummary: "Switch input source the moment you press the key, without a wrong first letter.",
        inputSwitchIntro: "The chosen key switches to your previous input source as soon as you press it, not when you let go. Adapted from gksdud.",
        inputSwitchEnabledLabel: "Use fast switch",
        inputSwitchKeyLabel: "Switch key",
        inputSwitchKeyCapsLock: "Caps Lock ⇪",
        inputSwitchKeyRightCommand: "Right Command ⌘",
        inputSwitchKeyRightOption: "Right Option ⌥",
        inputSwitchKeyRightControl: "Right Control ⌃",
        inputSwitchCapsLockWarning: "While this is on, Caps Lock no longer locks capitals. Type capitals with Shift.",
        inputSwitchShortcutCaption: "While this is on, the key sends an F-key and macOS's \"Select the previous input source\" shortcut is set to that F-key. Turning it off, quitting or uninstalling FixDock puts both back.",
        inputSwitchNeedsAccessibility: "Allow \(enNames.accessibility) so FixDock can switch on press.",
        inputSwitchActiveNow: "Switching on press",
        inputSwitchStatusLiveFormat: "On: %@ switches through %@.",
        inputSwitchStatusPreparing: "Getting ready…",
        inputSwitchStatusAway: "Paused while the screen is locked or another user is active.",
        inputSwitchStatusRestoring: "Putting your keyboard settings back…",
        inputSwitchStatusDeveloperInert: "The Developer build leaves this to the installed FixDock.",
        inputSwitchStatusOwnedByFormat: "%@ is using the switch right now.",
        inputSwitchStatusJournalUnreadable: "FixDock can't read its record of what it changed, so it changes nothing.",
        inputSwitchProblemNoFreeFunctionKey: "No free key among F13–F19: other shortcuts use them all.",
        inputSwitchProblemHotkeyFailed: "Couldn't change the input source shortcut. FixDock will try again.",
        inputSwitchProblemActivationFailed: "macOS hasn't applied the shortcut change yet. FixDock will try again.",
        inputSwitchProblemHotkeyChanged: "\"Select the previous input source\" was changed in System Settings, so FixDock stopped. Turn the switch off and on to use it again.",
        inputSwitchProblemKeyboardsPendingFormat: "%d keyboard(s) not set yet. FixDock will try again.",
        inputSwitchProblemOtherSwitcherFormat: "%@ is running. Quit it to use FixDock's switch.",
        inputSwitchRestoredToDefault: "The original shortcut was unknown, so it was set back to macOS's default, Control-Space.",
        inputSwitchLongPressLabel: "Hold for Caps Lock",
        inputSwitchLongPressCaption: "Hold the switch key for half a second to switch to English and turn Caps Lock on or off. A short press still just switches.",
        featureClipboardHistoryName: "Clipboard history",
        featureClipboardHistorySummary: "Press ⇧⌘V to find something you copied earlier and paste it again.",
        clipboardHistoryEnable: "Record clipboard history",
        clipboardHistoryEnableCaption: "What you copy is kept on this Mac only. Copies an app marks as secret or temporary are never saved. While the URL cleaner is on, links are saved cleaned.",
        clipboardHistoryShortcut: "Open clipboard history",
        clipboardHistoryShortcutCaption: "While this is on, the shortcut opens the history in every app, so ⇧⌘V no longer pastes and matches style.",
        clipboardHistoryQuickCycleToggle: "Quick cycle paste",
        clipboardHistoryQuickCycleCaption: "Keep the shortcut's modifier keys down and press its key again: each press shows the next item, pinned items first, in the history's order. Let go of all its keys to paste the item shown into the app you are in. A single press still opens the history, once all its keys are up. It needs \(enNames.accessibility); without it, or in a password field, the shortcut only opens the history.",
        clipboardHistoryQuickCycleShortcutNote: "Quick cycle paste is on: with the modifier keys held, pressing the key again cycles through the history, and letting go pastes. The history opens once all keys are up.",
        clipboardHistoryQuickCycleConsentTitle: "Turn on quick cycle paste?",
        clipboardHistoryQuickCycleConsentReads: "Only while you hold the history shortcut: when its key goes down and comes up, and when its modifier keys come up, through \(enNames.accessibility). Other keys are not recorded, and nothing is watched once you let go.",
        clipboardHistoryQuickCycleConsentStores: "Nothing new. The pasted item moves to the top of the history and stays on the clipboard, as when you paste it from the history window.",
        clipboardHistoryQuickCycleConsentSends: "Nothing. Key presses never leave this Mac and never go into feedback, diagnostics or a settings backup.",
        clipboardHistoryQuickCycleConsentConfirm: "Turn On",
        clipboardHistoryQuickCycleHoldHint: "Press again: next item",
        clipboardHistoryQuickCycleReleaseHint: "Let go of all keys: paste",
        clipboardHistoryAccessibilityGranted: "Return pastes into the app you were using.",
        clipboardHistoryAccessibilityMissing: "Without \(enNames.accessibility), Return only copies. Allow it so FixDock can paste for you.",
        clipboardHistoryRetentionTitle: "Keep items for",
        clipboardHistoryRetentionOneDay: "1 day",
        clipboardHistoryRetentionDaysFormat: "%d days",
        clipboardHistoryRetentionForever: "Forever",
        clipboardHistoryRetentionCaption: "Pinned items are always kept. Up to 1,000 other items are kept, oldest removed first.",
        clipboardHistoryRetentionConfirmTitle: "Delete items now?",
        clipboardHistoryRetentionConfirmMessageFormat: "With this setting, %1$d items are deleted now (%2$d of them images). Pinned items stay.",
        clipboardHistoryRetentionConfirm: "Change and Delete",
        clipboardHistoryRetentionUnchangedTitle: "Setting not changed",
        clipboardHistoryRetentionUncountable: "The history can't be read, so what this would delete can't be counted.",
        clipboardHistoryExcludedTitle: "Apps to skip",
        clipboardHistoryExcludedCaption: "Nothing you copy while one of these apps is in front is saved to the history.",
        clipboardHistoryExcludedNone: "No apps yet.",
        clipboardHistoryExcludedAdd: "Add an app…",
        clipboardHistoryExcludedRemove: "Remove",
        clipboardHistoryClearUnpinned: "Clear Unpinned Items…",
        clipboardHistoryClearConfirmFormat: "Remove %d unpinned items? Pinned items stay.",
        clipboardHistoryClearConfirm: "Clear",
        clipboardHistoryStoreProblemTitle: "The saved history can't be used, so nothing is recorded. FixDock will not change the file.",
        clipboardHistoryProblemNoContainer: "FixDock has no Application Support folder to keep the history in.",
        clipboardHistoryProblemUnreadableFormat: "The history file can't be read: %@",
        clipboardHistoryProblemNotAFile: "Something other than a plain file is where the history file belongs.",
        clipboardHistoryProblemTooLarge: "The history file is larger than FixDock reads.",
        clipboardHistoryProblemNewerFormat: "A newer version of FixDock wrote the history file.",
        clipboardHistoryProblemDamaged: "The history file is damaged.",
        clipboardHistoryProblemImagesWithoutHistory: "Saved history images are there, but the history file is missing.",
        clipboardHistoryProblemImageFolderNotAFolder: "Something other than a plain folder is where the history's image folder belongs.",
        clipboardHistoryRevealFile: "Show in Finder",
        clipboardHistorySearchPlaceholder: "Search",
        clipboardHistoryEmpty: "Nothing copied yet",
        clipboardHistoryNoMatches: "No matches",
        clipboardHistoryPinnedSection: "Pinned",
        clipboardHistoryPaste: "Paste",
        clipboardHistoryCopy: "Copy",
        clipboardHistorySwapLayout: "Paste with Korean/English Keys Swapped",
        clipboardHistoryPin: "Pin",
        clipboardHistoryUnpin: "Unpin",
        clipboardHistoryDelete: "Delete",
        clipboardHistoryToastCopied: "Copied",
        clipboardHistoryToastNeedsAccessibility: "Copied. FixDock needs \(enNames.accessibility) to paste for you.",
        clipboardHistoryToastUnavailable: "No longer available",
        clipboardHistoryAllTypes: "All types",
        clipboardHistoryKindImage: "Image",
        clipboardHistoryKindText: "Text",
        clipboardHistoryKindLink: "Link",
        clipboardHistoryKindColor: "Color",
        clipboardHistoryKindFile: "File",
        clipboardHistoryKindEmail: "Email",
        clipboardHistoryEmptyImages: "No images in history",
        clipboardHistoryEmptyText: "No text in history",
        clipboardHistoryEmptyLinks: "No links in history",
        clipboardHistoryEmptyColors: "No colors in history",
        clipboardHistoryEmptyFiles: "No files in history",
        clipboardHistoryEmptyEmails: "No email addresses in history",
        clipboardHistoryTodaySection: "Today",
        clipboardHistoryYesterdaySection: "Yesterday",
        clipboardHistoryThisWeekSection: "This week",
        clipboardHistoryEarlierSection: "Earlier",
        clipboardHistoryInfoTitle: "Info",
        clipboardHistoryInfoSource: "Source",
        clipboardHistoryInfoKind: "Kind",
        clipboardHistoryInfoCharacters: "Characters",
        clipboardHistoryInfoWords: "Words",
        clipboardHistoryInfoDimensions: "Dimensions",
        clipboardHistoryInfoSize: "Size",
        clipboardHistoryInfoPath: "Path",
        clipboardHistoryInfoCopied: "Copied",
        clipboardHistoryPasteToFormat: "Paste to %@",
        clipboardHistoryActions: "Actions",
        clipboardHistoryActionsSearch: "Search actions",
        clipboardHistoryActionsNoMatches: "No matching actions",
        clipboardHistoryRecordsMedia: "Record images and files",
        clipboardHistoryRecordsMediaCaption: "Copied images are saved on this Mac beside the history. Copied files are saved by their location only.",
        clipboardHistoryImageBudgetTitle: "Space for images",
        clipboardHistoryImageBudgetUnlimited: "Unlimited",
        clipboardHistoryImageBudgetCaptionFormat: "Pinned images are always kept. Past this, the oldest unpinned images are removed first. Unpinned images now use %@.",
        clipboardHistoryScopeHistory: "History",
        clipboardHistoryScopePinned: "Pinned",
        clipboardHistoryEmptyPinned: "Nothing pinned yet",
        clipboardHistoryAgeNow: "now",
        clipboardHistoryAgeMinutesFormat: "%dm",
        clipboardHistoryAgeHoursFormat: "%dh",
        clipboardHistoryAgeDaysFormat: "%dd",
        clipboardHistoryAgeWeeksFormat: "%dw",
        clipboardHistoryAgeMonthsFormat: "%dmo",
        clipboardHistoryAgeYearsFormat: "%dy",
        clipboardHistoryOneCharacter: "1 character",
        clipboardHistoryCharactersFormat: "%@ characters",
        clipboardHistoryExpand: "Expand",
        clipboardHistoryShowList: "Show List",
        clipboardHistoryRemovedOne: "1 item deleted",
        clipboardHistoryRemovedFormat: "%@ items deleted",
        clipboardHistoryRestoredOne: "1 item restored",
        clipboardHistoryRestoredFormat: "%@ items restored",
        clipboardHistoryUndo: "Undo",
        clipboardHistoryUndoPinsFull: "Can't undo yet: the pinned items are full. Unpin some, then press ⌘Z again.",
        clipboardHistorySelectedFormat: "%@ selected",
        clipboardHistorySelectedHiddenFormat: "%@ not in this list",
        clipboardHistoryClearSelection: "Clear Selection",
        clipboardHistoryLengthFilter: "Characters",
        clipboardHistoryLengthTitle: "Character Count",
        clipboardHistoryLengthMinimum: "At least",
        clipboardHistoryLengthMaximum: "At most",
        clipboardHistoryLengthNoLimit: "No limit",
        clipboardHistoryLengthCaption: "Images and files are left out while a limit is set. Tab switches fields, Return closes.",
        clipboardHistoryLengthBetweenFormat: "%@–%@ characters",
        clipboardHistoryLengthAtLeastFormat: "%@+ characters",
        clipboardHistoryLengthAtMostFormat: "Up to %@ characters",
        clipboardHistoryRemoveFilter: "Remove Filter",
        clipboardHistoryClearFilters: "Clear Filters",
        clipboardHistoryHiddenByFiltersFormat: "%@ hidden by filters",
        clipboardHistoryPasteSeveralFormat: "Paste %@ Items",
        clipboardHistoryCopySeveralFormat: "Copy %@ Items",
        clipboardHistoryPinSeveralFormat: "Pin %@ Items",
        clipboardHistoryUnpinSeveralFormat: "Unpin %@ Items",
        clipboardHistoryDeleteSeveralFormat: "Delete %@ Items",
        clipboardHistoryPasteSeveralToFormat: "Paste %1$@ items to %2$@",
        clipboardHistoryToastCopiedSeveralFormat: "Copied %@ items",
        clipboardHistoryToastPasteStoppedFormat: "Pasted %1$@ of %2$@ items, then stopped. The next one is on the clipboard.",
        clipboardHistoryMixedKinds: "Text can't be pasted or copied together with images or files. Pick only text, or only images and files.",
        clipboardHistoryPinsLeftOutFormat: "The pinned items are full: %@ not pinned.",
        clipboardHistoryJoinTitle: "Pasting several items",
        clipboardHistoryJoinSeparator: "Between items",
        clipboardHistoryJoinBlankLine: "Blank line",
        clipboardHistoryJoinNewline: "New line",
        clipboardHistoryJoinCustom: "Custom",
        clipboardHistoryJoinCustomField: "Separator",
        clipboardHistoryJoinCustomOwnLine: "Put it on a line of its own",
        clipboardHistoryJoinTrimLines: "Trim spaces at the start and end of each line",
        clipboardHistoryJoinCaption: "In the history window, Shift-↑/↓ or ⌘-click picks several items. Return pastes their text in the order you picked them, with this between them, and ⌘Return copies it. Images and files are pasted one after another. Text can't go together with images or files.",
        consentReadsTitle: "What it reads",
        consentStoresTitle: "What it keeps",
        consentSendsTitle: "What it sends",
        consentCancel: "Cancel",
        clipboardHistoryImageTextToggle: "Read text in images",
        clipboardHistoryImageTextCaption: "Finds pictures in the history by the words in them, and the detail view can copy those words. Pictures are read on this Mac, one at a time in the background. Turning this off deletes all text read so far.",
        clipboardHistoryImageTextConsentTitle: "Read the text in clipboard history images?",
        clipboardHistoryImageTextConsentReads: "The contents of the pictures in your clipboard history, the ones already there and each new one. macOS text recognition reads them on this Mac.",
        clipboardHistoryImageTextConsentStores: "The text found in each picture, in the clipboard history file on this Mac, next to that picture. It goes when the picture goes, and all of it is deleted when you turn this off.",
        clipboardHistoryImageTextConsentSends: "Nothing. The text never leaves this Mac and never goes into feedback, diagnostics or a settings backup.",
        clipboardHistoryImageTextConsentConfirm: "Turn On",
        clipboardHistoryImageTextTitle: "Text in Image",
        clipboardHistoryImageTextReading: "Reading the text…",
        clipboardHistoryImageTextNone: "No text found in this image.",
        clipboardHistoryImageTextFailed: "This image could not be read.",
        clipboardHistoryImageTextCopy: "Copy Text",
        clipboardHistoryImageTextCopied: "Copied the text in the image",
        clipboardHistoryScreenshotFolderToggle: "Add new screenshots",
        clipboardHistoryScreenshotFolderCaption: "Screenshots you take with the macOS shortcuts (⇧⌘3, ⇧⌘4, ⇧⌘5) go into the history as pictures. Only files macOS marks as screenshots and saves in its screenshot folder after this is on are added, not what the folder held before. A picture already in the history, such as a FixDock capture, is not added again. The files are only read: FixDock never moves, renames, changes or deletes them.",
        clipboardHistoryScreenshotFolderConsentTitle: "Add new screenshots to the clipboard history?",
        clipboardHistoryScreenshotFolderConsentReads: "The folder macOS saves screenshots in (chosen in the Screenshot app's Options, the Desktop unless you changed it): its list of files, and each new file macOS marks as a screenshot. macOS may first ask whether FixDock can read that folder.",
        clipboardHistoryScreenshotFolderConsentStores: "A copy of each new screenshot, as a picture in the clipboard history on this Mac, kept and deleted like the pictures you copy. The screenshot files stay where they are, unchanged.",
        clipboardHistoryScreenshotFolderConsentSends: "Nothing. The pictures never leave this Mac and never go into feedback, diagnostics or a settings backup.",
        clipboardHistoryScreenshotFolderConsentConfirm: "Turn On",
        clipboardHistoryScreenshotFolderOff: "The screenshot folder is not watched.",
        clipboardHistoryScreenshotFolderOnFormat: "Adding new screenshots from %@.",
        clipboardHistoryScreenshotFolderNoAccessFormat: "FixDock cannot read %@, so no screenshots are added. Allow FixDock in System Settings › Privacy & Security › Files and Folders.",
        clipboardHistoryScreenshotFolderOutsideHomeFormat: "Screenshots are saved in %@, outside your home folder, which FixDock does not watch. Choose a folder in your home folder in the Screenshot app's Options (⇧⌘5).",
        clipboardHistoryScreenshotFolderOpenSettings: "Open System Settings",
        clipboardHistoryPasteFormatted: "Paste with Original Formatting",
        clipboardHistoryFormattingKept: "Copied with formatting",
        clipboardHistoryFormattingNone: "Copied without formatting",
        clipboardHistoryFormattingToggle: "Keep formatting of copied text",
        clipboardHistoryFormattingCaption: "Text copied with formatting (bold, links, fonts), from Safari, Pages or Mail for example, keeps that formatting beside the text, for Paste with Original Formatting in the actions (⌘K). Return still pastes plain text. The formatting is never searched, and formatting larger than 1 MB is not kept. Turning this off keeps none from new copies; formatting already kept goes when its item goes.",
        clipboardHistoryFormattingConsentTitle: "Keep the formatting of copied text?",
        clipboardHistoryFormattingConsentReads: "When you copy text, the formatting the app puts on the clipboard beside it (RTF and HTML), from the same copy clipboard history already reads.",
        clipboardHistoryFormattingConsentStores: "That formatting, up to 1 MB per item, in the clipboard history file on this Mac beside the text, kept and deleted with its item. It is never searched.",
        clipboardHistoryFormattingConsentSends: "Nothing. The formatting never leaves this Mac and never goes into feedback, diagnostics or a settings backup.",
        clipboardHistoryFormattingConsentConfirm: "Turn On",
        clipboardHistoryRecentFoldersToggle: "Show recent files from folders",
        clipboardHistoryRecentFoldersCaption: "Each folder you add here gets a chip in the clipboard history window that lists its newest files, so a file you just downloaded can be pasted without opening Finder. Only files directly in the folder are listed, newest first and at most 50: no hidden files and nothing from its subfolders. Only folders on this Mac's built-in disk can be added. FixDock only reads the list of files; it never opens, moves, renames, changes or deletes them. Pasting puts the file itself on the clipboard, as copying it in Finder does.",
        clipboardHistoryRecentFoldersConsentTitle: "Show the newest files of folders you add?",
        clipboardHistoryRecentFoldersConsentReads: "The list of files directly in each folder you add (names, sizes and dates), each time you choose its chip. What is in the files is never read. macOS may first ask whether FixDock can read the folder.",
        clipboardHistoryRecentFoldersConsentStores: "Which folders you added, as the bookmark macOS gives for each, in a file on this Mac, so they can still be read after FixDock restarts. A file you paste goes into the clipboard history the way a file you copy does.",
        clipboardHistoryRecentFoldersConsentSends: "Nothing. The folders and file names never leave this Mac and never go into feedback, diagnostics or a settings backup.",
        clipboardHistoryRecentFoldersConsentConfirm: "Turn On",
        clipboardHistoryRecentFoldersAdd: "Add Folder…",
        clipboardHistoryRecentFoldersRemove: "Remove Folder",
        clipboardHistoryRecentFoldersRefusedNotFolder: "Choose a folder, not a file or a package.",
        clipboardHistoryRecentFoldersRefusedRemovable: "Only folders on this Mac's built-in disk can be added. Folders on external disks, memory cards and disk images are not supported.",
        clipboardHistoryRecentFoldersRefusedNetwork: "Folders on a network volume cannot be added. Choose a folder on this Mac's built-in disk.",
        clipboardHistoryRecentFoldersRefusedDuplicate: "This folder is already added.",
        clipboardHistoryRecentFoldersRefusedUnreadable: "FixDock could not add this folder. Check that it still exists and that FixDock may read it.",
        clipboardHistoryRecentFoldersEmpty: "No files in this folder.",
        clipboardHistoryRecentFoldersNoAccessFormat: "FixDock cannot read %@. Allow FixDock in System Settings › Privacy & Security › Files and Folders, or remove the folder in Settings and add it again.",
        clipboardHistoryRecentFoldersMissingFormat: "%@ is no longer there. Remove it in the clipboard history settings and add the folder again.",
        clipboardHistoryRecentFoldersOff: "This folder is no longer added.",
        clipboardHistoryRecentFoldersModified: "Modified",
        clipboardHistoryLinkPreviewToggle: "Show link previews",
        clipboardHistoryLinkPreviewCaption: "When you copy a secure web link (https), FixDock fetches the title and icon of that page and shows them in the clipboard history list and detail. Each link is fetched once and only the start of the page is read. Links to this Mac or your local network, http links and copies from apps clipboard history does not record are never fetched. Turning it off stops fetching at once; titles and icons already shown stay with their items until those are deleted.",
        clipboardHistoryLinkPreviewConsentTitle: "Fetch the title and icon of links you copy?",
        clipboardHistoryLinkPreviewConsentReads: "Each https link you copy while clipboard history records. FixDock requests that page from its website once and reads only its title and its icon (from the same website). Links to this Mac or your local network, http links and copies from apps clipboard history does not record are skipped.",
        clipboardHistoryLinkPreviewConsentStores: "The title and a small icon, with the link's item in the clipboard history file on this Mac, deleted with the item. They are never searched, and the page itself is not kept.",
        clipboardHistoryLinkPreviewConsentSends: "A request for the page, and for its icon, to the website the link points to. As when you open the link in a browser, that website sees your IP address, the time and the address you copied, with the header User-Agent: FixDock; no cookies are sent or kept. Nothing goes to FixDock's developer, feedback, diagnostics or a settings backup.",
        clipboardHistoryLinkPreviewConsentConfirm: "Turn On",
        clipboardHistoryEdit: "Edit…",
        clipboardHistoryBeingEdited: "This item is open in the editor and can't be deleted. Close its editor first.",
        clipboardHistoryEditedMark: "Edited",
        clipboardHistoryShowEdited: "Edited",
        clipboardHistoryShowOriginal: "Original",
        clipboardHistoryInfoEdited: "Edited",
        textEditorTitle: "Edit Text",
        textEditorFind: "Find",
        textEditorTrim: "Trim Spaces",
        textEditorTrimHelp: "Removes spaces and blank lines at the start and end",
        textEditorNothingToTrim: "No spaces or blank lines at the start or end.",
        textEditorRevert: "Restore Original",
        textEditorRevertHelp: "Puts back the text as it was first copied. Undo takes it back.",
        textEditorSave: "Save",
        textEditorSaveHelp: "Saves the change to this history item and closes. The original stays in the detail.",
        textEditorSavePasteFormat: "Save, then Paste to %@",
        textEditorSaveCopy: "Save, then Copy",
        textEditorCopy: "Copy Without Saving",
        textEditorCopyHelp: "Copies the text as it is now and closes. The history item stays as it was.",
        textEditorOpenLink: "Open Link",
        textEditorOpenLinkHelp: "Saves, copies the link and opens it in your browser",
        textEditorNotSaved: "Not saved",
        textEditorEmpty: "There is no text to save.",
        textEditorTooLongFormat: "Too long to keep: the history keeps up to %@ characters.",
        textEditorPinsFull: "Can't save: the pinned items are full. Unpin some, or shorten the text.",
        textEditorItemGone: "This item is no longer in the history, so the change can't be saved there. You can still copy the text.",
        textEditorSaveFailed: "Couldn't save the change.",
        textEditorDiscardTitle: "Close without saving?",
        textEditorDiscardMessage: "Your changes to this text will be lost.",
        textEditorDiscard: "Close Without Saving",
        textEditorKeepEditing: "Keep Editing",
        selectedTextEditToggle: "Edit selected text with a shortcut",
        selectedTextEditCaption: "Select text in any app and press the shortcut: the text opens in the text editor. Paste puts your edit back in place of the selection, and Copy puts it on the clipboard. FixDock reads the selection through \(enNames.accessibility) only when you press the shortcut, and never copies it to read it. Some apps don't share their selection; FixDock then says so. There is no shortcut until you record one.",
        selectedTextEditShortcut: "Shortcut",
        selectedTextEditShortcutNone: "None",
        selectedTextEditAccessibilityMissing: "Without \(enNames.accessibility), the shortcut can't read the selection. Allow it so FixDock can.",
        selectedTextEditConsentTitle: "Edit selected text with a shortcut?",
        selectedTextEditConsentReads: "When you press the shortcut, the text selected in the app in front, through \(enNames.accessibility). Nothing is read at any other time.",
        selectedTextEditConsentStores: "Nothing. The text stays in the editor window until you close it. Copy puts your edit on the clipboard, where clipboard history keeps it like any copy; Paste puts the clipboard back as it was.",
        selectedTextEditConsentSends: "Nothing. The selected text never leaves this Mac and never goes into feedback, diagnostics or a settings backup.",
        selectedTextEditConsentConfirm: "Turn On",
        selectedTextEditTitle: "Edit Selected Text",
        selectedTextEditUnreadableTitle: "Couldn't read the selected text",
        selectedTextEditUnreadableFormat: "%@ doesn't share its selected text with FixDock, or no text is selected. Select text and press the shortcut again, or copy it and edit it in clipboard history (⌘E).",
        selectedTextEditPermissionTitle: "Editing selected text needs \(enNames.accessibility)",
        selectedTextEditPermissionMessage: "FixDock reads the text you selected through \(enNames.accessibility). Allow FixDock in System Settings › Privacy & Security › \(enNames.accessibility), then press the shortcut again.",
        selectedTextEditOpenSettings: "Open System Settings",
        selectedTextEditPasteFailedFormat: "Couldn't paste into %@. Your edit is on the clipboard.",
        selectedTextEditPasteReopenedFormat: "Couldn't paste into %@. Your edit is open again.",
        clipboardHistoryImageEditSaved: "Saved the edit to the history",
        clipboardHistoryImageEditItemGone: "This image is no longer in the history, so the edit wasn't saved there.",
        clipboardHistoryImageEditPinsFull: "Couldn't save the edit: the pinned items are full. Unpin some first.",
        clipboardHistoryImageEditFailed: "Couldn't save the edited image to the history.",
        clipboardHistoryNamePin: "Name Pin…",
        clipboardHistoryRenamePin: "Rename Pin…",
        clipboardHistoryMovePinUp: "Move Pin Up",
        clipboardHistoryMovePinDown: "Move Pin Down",
        clipboardHistoryPinNamePlaceholder: "Name shown for this pin",
        clipboardHistoryPinNameHint: "↵ save · esc cancel · leave empty to remove",
        clipboardHistoryInfoPinName: "Name",
        clipboardHistoryTemporaryTitle: "Temporary History",
        clipboardHistoryTemporaryOn: "Temporary history is on",
        clipboardHistoryTemporaryOff: "Off",
        clipboardHistoryTemporaryStart: "Start Temporary History",
        clipboardHistoryTemporaryEnd: "End Temporary History…",
        clipboardHistoryTemporaryCaption: "For screen sharing or a demo. While it is on, your history and pins stay as they are, out of sight, and what you copy goes only to a separate temporary history, where you can pin too. Ending it deletes every temporary item and pin with their pictures and brings your history back. It stays on through a restart until you end it.",
        clipboardHistoryTemporaryBadgeHelp: "What you copy now goes only to temporary history. Your history and pins come back when it ends.",
        clipboardHistoryTemporaryLocked: "Can't change while temporary history is on.",
        clipboardHistoryTemporaryClearLocked: "Not while temporary history is on: ending it deletes the temporary items.",
        clipboardHistoryTemporaryEndTitle: "End temporary history?",
        clipboardHistoryTemporaryEndMessageFormat: "%1$d temporary items, %2$d of them pinned, and their pictures will be deleted. Your history and pins come back as they were.\n\nUnlike Clear Unpinned Items, this also deletes the temporary pins.",
        clipboardHistoryTemporaryEndConfirm: "Delete and End",
        clipboardHistoryTemporaryCancel: "Cancel",
        clipboardHistoryTemporaryEditorsTitle: "Close the open editors?",
        clipboardHistoryTemporaryEditorsMessage: "Temporary history starts and ends only with no history item open in an editor and Text Snippets settings closed. An editor with unsaved changes asks first.",
        clipboardHistoryTemporaryCloseAndSwitch: "Close and Switch",
        clipboardHistoryTemporaryStartFailed: "Couldn't start temporary history: its file can't be read or written. Nothing was changed.",
        clipboardHistoryTemporaryEndFailed: "Temporary history couldn't be read back for sure, so nothing was deleted and it stays on.",
        installMoveTitle: "Move FixDock to Applications?",
        installMoveMessage: "FixDock is running from the disk image. In the Applications folder it updates itself and can open at login.",
        installMoveMessageReplacing: "FixDock is running from the disk image. The copy already in the Applications folder is moved to the Trash and replaced with this one, which then updates itself and can open at login.",
        installMoveConfirm: "Move to Applications",
        installMoveLater: "Not Now",
        installMoveNewerTitle: "A newer FixDock is installed",
        installMoveNewerMessageFormat: "The Applications folder already has FixDock %@. Open that copy instead?",
        installMoveOpenInstalled: "Open Installed Copy",
        installMoveNotWritableTitle: "FixDock can't write to Applications",
        installMoveNotWritableMessage: "This account can't add apps to the Applications folder. Drag FixDock onto the Applications folder in the disk image window and enter an administrator's name and password, or ask your administrator.",
        installMoveFailedTitle: "FixDock couldn't be moved",
        installMoveFailedMessageFormat: "Nothing in the Applications folder was lost. Drag FixDock onto the Applications folder in the disk image window instead. (%@)",
        installMoveChangedMessageFormat: "The Applications folder may have changed. If FixDock was there before, that copy is in the Trash. Put it back from there, or drag FixDock onto the Applications folder in the disk image window. (%@)",
        installMoveOpenFailedTitle: "FixDock couldn't be opened",
        installMoveOpenFailedMessageFormat: "FixDock is in the Applications folder but didn't open. Open it from there. (%@)",
        installMoveStillRunning: "the installed FixDock did not quit",
        installMoveOK: "OK",
        groupApp: "App",
        featuresInstalledCountFormat: "Installed tools %d / %d",
        tabUpdateLog: "Update log",
        tabAdvanced: "Advanced",
        advancedCancel: "Cancel",
        backupTitle: "Settings backup",
        backupCaption: "Save FixDock's settings to a file, or bring them back from one: installed tools, each tool's options, snippets and shortcuts. Window positions, update checks and this Mac's permissions stay out. A preset holds only the setup, to hand to a colleague: no snippets, word lists, picked apps, sites, folders or pictures.",
        backupExport: "Export…",
        backupExportPreset: "Export Preset…",
        backupImport: "Import…",
        backupExportFailed: "The settings file could not be saved.",
        backupImportInvalid: "This file is not a FixDock settings backup, or a newer FixDock made it. Nothing was changed.",
        backupImportConfirmTitle: "Import settings from this file?",
        backupImportConfirmMessageFormat: "The settings in the file overwrite the current ones, and FixDock relaunches. The current settings are saved first in %@.",
        backupImportPresetConfirmTitle: "Import the setup from this preset?",
        backupImportPresetConfirmMessageFormat: "Only the setup changes: installed tools, each tool's options, shortcuts and the panel layout. Your snippets, word lists, picked apps, sites, folders and pictures stay as they are, and permissions are still yours to grant. FixDock relaunches. The current settings are saved first in %@.",
        backupImportConfirm: "Import and Relaunch",
        backupSafetyFailed: "The current settings could not be saved first, so nothing was imported.",
        backupLayoutFixWordsSkipped: "The settings were imported, but the layout fix's word list file could not be read, so its words were left as they were.",
        resetPermissionsCaption: "Reset every permission macOS has given FixDock, for example after a grant stopped working. Each tool asks again when it needs one.",
        resetPermissionsButton: "Remove All Permissions…",
        resetPermissionsConfirmTitle: "Remove all of FixDock's permissions?",
        resetPermissionsConfirmMessage: "FixDock's \(enNames.accessibility), \(enNames.screenRecording), \(enNames.fullDiskAccess), Microphone and system audio recording grants are reset, and FixDock relaunches. Tools that need them stop working until you allow them again.",
        resetPermissionsConfirm: "Remove and Relaunch",
        resetPermissionsFailed: "FixDock's permissions could not be reset.",
        settingsSearchPrompt: "Search Settings",
        settingsSearchNoResultsFormat: "No Results for “%@”",
        settingsBack: "Back",
        settingsForward: "Forward",
        settingsShowSidebar: "Show Sidebar",
        settingsHideSidebar: "Hide Sidebar",
        featureLayoutFixName: "Korean/English auto-fix",
        featureBetaBadge: "Beta",
        featureBetaTitleFormat: "%@ (Beta)",
        layoutFixBetaCaption: "An experimental feature: it is still being tuned and can change a word it should leave alone. ⌘Z puts the word back.",
        featureLayoutFixSummary: "A word typed on the wrong layout is retyped in the right one when you finish it.",
        layoutFixEnable: "Fix words typed on the wrong layout",
        layoutFixEnableCaption: "When you press Space, Tab or Return after a word that only makes sense on the other layout, FixDock erases it and types it in that layout. Keys are judged in memory on this Mac. Nothing you type is stored or sent, except the words you add below and the words you undo three times, which stay in a file on this Mac only.",
        layoutFixLimitsCaption: "Left as typed: words with digits, addresses, all-capital words typed on the English layout, and a word you moved into with the arrow keys or edited after a shortcut. Capitals typed with Shift on the Korean layout (ㅖㄲ) become the abbreviation (PR). An English word (capitals and versions such as v2 too) with a Korean particle or ending typed onto it is split instead: staging에, API에서, v2에. With the fast Korean/English switch installed, the input source moves to the language of the fix.",
        layoutFixActiveNow: "Active",
        layoutFixNeedsAccessibility: "Accessibility permission is needed to see what you type.",
        layoutFixRestOtherFixerFormat: "Resting while %@ is running.",
        layoutFixRestDeveloperBuild: "Off in the developer build, so two FixDock copies never fix the same word.",
        layoutFixRestUnknownLayout: "Resting: the current input source is neither ABC nor Korean 2-Set.",
        layoutFixRestListsMissing: "Off: the word lists are missing from this copy of FixDock.",
        layoutFixRestListsLoading: "Loading the word lists…",
        layoutFixExcludedTitle: "Excluded apps",
        layoutFixExcludedNone: "No app is excluded.",
        layoutFixExcludedAdd: "Add app",
        layoutFixExcludedRemove: "Remove",
        layoutFixExcludedCaption: "Nothing is fixed while one of these apps is in front.",
        layoutFixLearnedRemoveAll: "Remove All Learned",
        layoutFixWhileTyping: "Fix while typing",
        layoutFixWhileTypingCaption: "Before you finish a word, as soon as no word on the current layout starts with what you typed and a common word on the other layout does, FixDock fixes it on the spot and switches the input source, so you type the rest on the right layout. Press ⌘Z right away to put back what you typed. Off by default.",
        layoutFixWhileTypingNeedsSwitch: "Needs the fast Korean/English switch installed. Until then words are fixed only when you finish them.",
        layoutFixToggleShortcut: "Turn on or off with a shortcut",
        layoutFixToggleShortcutCaption: "Works in every app, even while the fix is off. A moment at the bottom of the screen says which way it went, and the choice stays after a restart.",
        layoutFixToggleOnHUD: "Korean/English fix on",
        layoutFixToggleOffHUD: "Korean/English fix off",
        layoutFixAlwaysTitle: "Always fix to these words",
        layoutFixAlwaysCaption: "Write a word as it should read, in English or in Korean (fixdock, 주말). When its keys are typed on the other layout, it becomes this word when you finish it. With Fix while typing on, a word of four keys or more changes from its third key, unless those keys also start a word of the layout you are on.",
        layoutFixNeverTitle: "Never change these words",
        layoutFixNeverCaption: "Typed as written here, a word is left as you typed it, even when the list above has it. Press ⌘Z right after a change to put a word back; a word put back three times joins this list as Learned. Removing a word lets FixDock fix it again.",
        layoutFixWordsNone: "No word yet.",
        layoutFixWordPlaceholder: "Word",
        layoutFixWordAdd: "Add",
        layoutFixWordLearned: "Learned",
        layoutFixWordsUnavailable: "The word list file could not be read, so it is left as it is and nothing can be added or removed.",
        layoutFixWordTooShort: "A word needs two keys or more.",
        layoutFixWordTooLongFormat: "A word can have at most %d characters.",
        layoutFixWordNotTypable: "Use English letters only or Hangul only, with no space, digit or symbol.",
        layoutFixWordAlreadyAlways: "Already on the always-fix list.",
        layoutFixWordAlreadyNever: "Already on the never-change list.",
        layoutFixWordLearnedAlready: "FixDock already learned to leave this word as typed.",
        layoutFixWordConflict: "The other list has these keys, read on the other layout.",
        layoutFixWordFullFormat: "A list holds at most %d words.",
        layoutFixTallyTitle: "On This Mac",
        layoutFixTallyFormat: "Last %1$d days: %2$d changed, %3$d of them put back with ⌘Z (%4$@).",
        layoutFixTallyNoneFormat: "No word changed in the last %d days.",
        layoutFixTallyCaption: "Counted on this Mac only: how many words were changed, and how many of those changes ⌘Z put back right away. No word is kept, and nothing is sent.",
        layoutFixTallyReset: "Reset Counts",
        layoutFixTallyResetConfirm: "Start the counts again from zero?",
        featureScannerReceiverName: "Barcode scanner receiver",
        featureScannerReceiverSummary: "Types what a paired iPhone barcode scanner app sends into the field you are typing in.",
        // Scanner receiver, typing and guards: add strings below this line.
        // These two lines keep the blocks apart so the scanner receiver
        // branches merge without touching each other.
        // Scanner receiver, network and pairing: add strings below this line.
        scannerPairingTitle: "Connect a device",
        scannerPairingScanTitle: "Scan this code with your iPhone",
        scannerPairingScanCaption: "Open the compatible iPhone scanner app and scan this code. It works once, within the time below.",
        scannerPairingSecondsLeftFormat: "%d s left",
        scannerPairingCompareTitle: "Do the codes match?",
        scannerPairingCompareCaption: "Allow only if the iPhone shows the same four digits.",
        scannerPairingAllow: "Allow",
        scannerPairingDeny: "Deny",
        scannerPairingAllowed: "Connected. This device can now send to this Mac.",
        scannerPairingDenied: "Not connected.",
        scannerPairingExpired: "Time ran out. Open Connect a device again.",
        scannerPairingClose: "Close",
        // These two lines keep the blocks apart so the scanner receiver
        // branches merge without touching each other.
        // Scanner receiver, settings and panel: add strings below this line.
        scannerReceiverEnable: "Receive from connected devices",
        scannerReceiverEnableCaption: "While this is on, this Mac listens on the local network for the devices connected below and types what they scan into the field you are typing in. Only those devices get through.",
        scannerReceiverPause: "Pause",
        scannerReceiverPauseCaption: "While paused, devices stay connected and keep what they scan. Nothing is typed until you resume.",
        scannerReceiverStatusOff: "Off",
        scannerReceiverStatusNeedsPermission: "Needs Accessibility",
        scannerReceiverStatusPaused: "Paused",
        scannerReceiverStatusConnectedFormat: "Connected · %@",
        scannerReceiverStatusNoDevice: "No device connected",
        scannerReceiverDevicesTitle: "Devices",
        scannerReceiverDevicesNone: "No device connected yet.",
        scannerReceiverConnectButton: "Connect a Device…",
        scannerReceiverConnectCaption: "Shows a code to scan with the compatible iPhone scanner app. Turn on receiving first.",
        scannerReceiverRemove: "Remove",
        scannerReceiverRemoveDeviceFormat: "Remove %@? It can send to this Mac again only after you connect it again.",
        scannerReceiverOutputTitle: "Typing",
        scannerReceiverFieldKeyLabel: "Between values",
        scannerReceiverEndKeyLabel: "After the last value",
        scannerReceiverKeyTab: "Tab",
        scannerReceiverKeyReturn: "Return",
        scannerReceiverKeyNone: "Nothing",
        scannerReceiverOutputCaption: "Values are typed as text, whatever the input source. A device shows these keys when it connects.",
        scannerReceiverAppsTitle: "Apps it types into",
        scannerReceiverAppsChosen: "Chosen apps only",
        scannerReceiverAppsAll: "All apps",
        scannerReceiverAppsNone: "No app yet, so nothing is typed.",
        scannerReceiverAppsAdd: "Add App…",
        scannerReceiverAppsCaption: "A value is typed only while one of these apps is in front. Otherwise the device keeps it and sends it again later.",
        scannerReceiverAppsAllWarning: "Whatever app is in front gets the values and keys, a chat window included.",
        scannerReceiverAskFormat: "Type scanned values into %@?",
        scannerReceiverAskCaption: "Until you answer, the device keeps what it scanned. Just This Time lasts until receiving is turned off.",
        scannerReceiverAskAlways: "Always",
        scannerReceiverAskOnce: "Just This Time",
        scannerReceiverAskDeny: "Don't Allow",
        scannerReceiverFieldsLabel: "Values to type",
        scannerReceiverFieldsBoth: "Both",
        scannerReceiverFieldsSerial: "Serial number only",
        scannerReceiverFieldsPart: "Part number only",
        scannerReceiverFieldsCaption: "A record without the chosen kind is not typed, and the device shows it as refused.",
        scannerReceiverQuoteDigits: "Put ' before values made only of digits",
        scannerReceiverQuoteDigitsCaption: "A spreadsheet then keeps such a value as text, leading zeros included. Setting the column to Text does the same without changing the value.",
        scannerReceiverLogTitle: "Received",
        scannerReceiverLogKeep: "Keep a log of received values",
        scannerReceiverLogCaption: "The newest 500, on this Mac only and readable only by your account. Values never go into feedback or a settings backup.",
        scannerReceiverLogNone: "Nothing received yet.",
        scannerReceiverLogClear: "Clear Log…",
        scannerReceiverLogClearConfirm: "Clear the received log? This cannot be undone.",
        scannerReceiverResultTyped: "Typed",
        scannerReceiverResultDuplicate: "Duplicate",
        scannerReceiverResultDeferred: "Waiting",
        scannerReceiverResultRefused: "Refused",
        scannerReceiverResultUncertain: "Check",
        versionFormat: "Version %@"
    )
}
