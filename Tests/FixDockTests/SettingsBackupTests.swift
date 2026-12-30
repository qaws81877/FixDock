// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation
import XCTest
@testable import FixDock

final class SettingsBackupTests: XCTestCase {
    /// Written out here, not read from `SettingsBackup.personalKeys`, so a key
    /// dropped from that set fails these tests.
    private let personal = [
        DefaultsKey.textSnippets, DefaultsKey.layoutFixIgnoredApps, DefaultsKey.clipboardHistoryIgnoredApps,
        DefaultsKey.quitProtectionQuitExceptions, DefaultsKey.quitProtectionCloseExceptions,
        DefaultsKey.quitProtectionEscapeExceptions,
        DefaultsKey.urlCleanerSiteParameters, DefaultsKey.cleanerExceptions, DefaultsKey.screenshotSaveFolder,
        DefaultsKey.screenshotBackdropStyle, DefaultsKey.screenshotBackdropPresets,
        DefaultsKey.screenshotWatermarkStyle, DefaultsKey.screenshotWatermarkPresets,
        DefaultsKey.recorderEditorPresets, DefaultsKey.scannerReceiverAllowedApps,
    ]
    private let setup: [String: Any] = [
        DefaultsKey.language: "ko",
        DefaultsKey.layoutFixEnabled: true,
        DefaultsKey.panelHiddenRows: "cleaner",
        DefaultsKey.urlCleanerCustomParameters: "fbclid",
        DefaultsKey.quitProtectionQuitScope: "selectedOnly",
        DefaultsKey.featureAvailable("layoutFix"): true,
    ]
    private let words = [LayoutFixWord(text: "qwer", kind: .alwaysFix), LayoutFixWord(text: "dkdk", kind: .neverChange)]

    private var domain: [String: Any] {
        var domain = setup
        domain[DefaultsKey.onboardingComplete] = true
        for key in personal { domain[key] = "private-\(key)" }
        return domain
    }

    private func export(_ scope: SettingsBackup.Scope) throws -> Data {
        try SettingsBackup.exportData(scope, domain: domain, layoutFixWords: words, appVersion: "0.0.0",
                                      exportedAt: Date(timeIntervalSince1970: 0))
    }

    private func document(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    private func contents(_ data: Data) throws -> SettingsBackup.Contents {
        try SettingsBackup.parse(data).get()
    }

    func testPresetLeavesOutPersonalContent() throws {
        let data = try export(.preset)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("private-"), "no personal value in the file: \(text)")
        XCTAssertFalse(text.contains("qwer") || text.contains("dkdk") || text.contains("layoutFixWords"), "no words")
        let settings = try XCTUnwrap(try document(data)["settings"] as? [String: Any])
        XCTAssertEqual(Set(settings.keys), Set(setup.keys), "the setup and nothing else, this install's state included")

        let parsed = try contents(data)
        XCTAssertEqual(parsed.scope, .preset)
        XCTAssertEqual(Set(parsed.plain.keys), Set(setup.keys).subtracting([DefaultsKey.featureAvailable("layoutFix")]))
        XCTAssertEqual(parsed.availability, ["layoutFix": true])
        XCTAssertNil(parsed.layoutFixWords, "a preset leaves the words as they are")
    }

    func testFullBackupIsUnchanged() throws {
        let data = try export(.full)
        XCTAssertNil(try document(data)["scope"], "a full backup is written as before, with no scope")
        let parsed = try contents(data)
        XCTAssertEqual(parsed.scope, .full)
        for key in personal {
            XCTAssertEqual(parsed.plain[key] as? String, "private-\(key)", "\(key) still in a full backup")
        }
        XCTAssertNil(parsed.plain[DefaultsKey.onboardingComplete])
        XCTAssertEqual(parsed.layoutFixWords, words)
    }

    func testPresetEditedToCarryPersonalContentImportsSetupOnly() throws {
        var edited = try document(try export(.preset))
        var settings = try XCTUnwrap(edited["settings"] as? [String: Any])
        for key in personal { settings[key] = "private-\(key)" }
        edited["settings"] = settings
        edited["layoutFixWords"] = [["text": "qwer", "kind": "alwaysFix"]]
        let parsed = try contents(try PropertyListSerialization.data(fromPropertyList: edited, format: .xml, options: 0))
        XCTAssertEqual(parsed.scope, .preset)
        for key in personal { XCTAssertNil(parsed.plain[key], "\(key) is not imported from a preset") }
        XCTAssertNil(parsed.layoutFixWords)
    }

    /// A full backup from before this version carried the scanner receiver's
    /// id and network name; imported on another Mac, they gave two Macs one
    /// receiver. Neither is read from such a file, nor written to a new one.
    func testScannerReceiverIdentityNeverTravels() throws {
        let identity: [String: Any] = [DefaultsKey.scannerReceiverId: "F00DCAFE-0002-4000-8000-000000000002",
                                       DefaultsKey.scannerReceiverName: ScannerLink.instanceName(digits: 427)]
        let old: [String: Any] = ["format": SettingsBackup.format, "formatVersion": SettingsBackup.formatVersion,
                                  "appVersion": "1.2.0", "exportedAt": Date(timeIntervalSince1970: 0),
                                  "settings": setup.merging(identity) { $1 }]
        let parsed = try contents(try PropertyListSerialization.data(fromPropertyList: old, format: .xml, options: 0))
        XCTAssertEqual(parsed.scope, .full)
        for key in identity.keys { XCTAssertNil(parsed.plain[key], "\(key) is not imported") }
        XCTAssertEqual(parsed.plain[DefaultsKey.language] as? String, "ko", "the rest of the file still imports")

        let exported = try SettingsBackup.exportData(.full, domain: domain.merging(identity) { $1 }, layoutFixWords: words,
                                                     appVersion: "0.0.0", exportedAt: Date(timeIntervalSince1970: 0))
        let settings = try XCTUnwrap(try document(exported)["settings"] as? [String: Any])
        for key in identity.keys { XCTAssertNil(settings[key], "\(key) is not exported") }
    }

    func testUnknownScopeIsRefused() throws {
        var future = try document(try export(.preset))
        future["scope"] = "team"
        let data = try PropertyListSerialization.data(fromPropertyList: future, format: .xml, options: 0)
        guard case .failure(let error) = SettingsBackup.parse(data) else { return XCTFail("a scope from a newer FixDock was read") }
        XCTAssertEqual(error, .unsupportedVersion)
    }
}
