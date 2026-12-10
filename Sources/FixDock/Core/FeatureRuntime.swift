// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import Combine

/// Bridges the feature catalog to live services.
///
/// A service is created only when its binding runs, and `syncAtLaunch` skips
/// anything that is not installed. URL cleaner, quit protection, cleaning
/// mode, text snippets, media, AirDrop auto-zip, the cleaner, screenshot,
/// the screen recorder, the fast switch, clipboard history, the layout fix and
/// the barcode scanner receiver are wired.
final class FeatureRuntime: ObservableObject {
    static let shared = FeatureRuntime()

    /// Bumped on every availability change so observing views re-read the catalog.
    @Published private(set) var revision = 0

    /// Services that came to life in this process. Placeholders have no
    /// service, so they never enter the set and never ask for a restart.
    private var loadedThisSession = Set(AppFeature.allCases.filter { $0.isAvailable && $0.hasService })

    private init() {}

    /// True when a service that loaded this session is now uninstalled.
    var needsRestartToUnload: Bool {
        loadedThisSession.contains { !$0.isAvailable }
    }

    var installedFeatures: [AppFeature] {
        AppFeature.allCases.filter(\.isAvailable)
    }

    /// An uninstalled tool's binding never runs here; a tool that changes
    /// macOS outside FixDock gets a `launchCleanups` entry instead, which puts
    /// back what a crash left behind without creating its service.
    func syncAtLaunch() {
        for feature in AppFeature.allCases where feature.hasService {
            if feature.isAvailable {
                loadedThisSession.insert(feature)
                Self.bindings[feature]?()
            } else {
                Self.launchCleanups[feature]?()
            }
        }
    }

    /// Installs or uninstalls. Off tears a loaded service down immediately.
    /// On remembers the choice and, once a binding exists, starts the service.
    /// Saved choices are the availability keys themselves; there is no second copy.
    /// `requestingPermissions` is false when the app is about to relaunch
    /// (a settings import): a prompt opened then would be left behind.
    func setAvailable(_ features: [AppFeature], _ available: Bool, requestingPermissions: Bool = true) {
        var installed: [AppFeature] = []
        var changed = false
        for feature in features where feature.isAvailable != available {
            UserDefaults.standard.set(available, forKey: feature.availabilityKey)
            if available {
                feature.enableOnFirstInstall()
                if feature.hasService { loadedThisSession.insert(feature) }
                installed.append(feature)
            }
            Self.bindings[feature]?()
            changed = true
        }
        if requestingPermissions { requestMissingPermission(for: installed) }
        if changed { revision += 1 }
    }

    /// Only on install, never at launch: a tool someone chose not to grant
    /// yet should not prompt on every start. Settings keeps the request.
    /// One request for the whole call, the first grant missing in catalog
    /// order: each request opens System Settings and the guide, and only one
    /// pane can be on screen. Features › Permissions lists the rest.
    private func requestMissingPermission(for features: [AppFeature]) {
        guard !features.isEmpty else { return }
        Permissions.shared.refresh()
        if let kind = features.flatMap(\.requiredPermissions).first(where: { !Permissions.shared.isGranted($0) }) {
            Permissions.shared.request(kind)
        }
    }

    /// Later steps add a closure per module, in catalog order.
    private static let bindings: [AppFeature: () -> Void] = [
        .urlCleaner: { URLCleanerService.shared.syncWithPreferences() },
        .quitWindowProtection: { QuitProtectionService.shared.syncWithPreferences() },
        .cleaningMode: { CleaningModeManager.shared.syncWithPreferences() },
        .textSnippets: { TextSnippetService.shared.syncWithPreferences() },
        .mediaTools: { MediaService.shared.syncWithPreferences() },
        .airdropAutoZip: { AirDropAutoZipService.shared.syncWithPreferences() },
        .cleaner: { CleanerService.shared.syncWithPreferences() },
        .screenshot: { ScreenshotService.shared.syncWithPreferences() },
        .screenRecorder: { ScreenRecorderService.shared.syncWithPreferences() },
        .inputSwitch: { InputSwitchService.shared.syncWithPreferences() },
        .clipboardHistory: { ClipboardHistoryService.shared.syncWithPreferences() },
        .layoutFix: { LayoutFixService.shared.syncWithPreferences() },
        .scannerReceiver: { ScannerReceiverService.shared.syncWithPreferences() },
    ]

    /// Launch-time restore for uninstalled tools that leave system state.
    private static let launchCleanups: [AppFeature: () -> Void] = [
        .inputSwitch: { InputSwitchSystem.restoreLeftovers() },
    ]
}
