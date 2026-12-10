// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings page for the barcode scanner receiver: its switch and pause with
/// what it is doing, the connected devices and Connect a device, the keys
/// typed after values, and the apps it types into.
struct ScannerReceiverSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var service = ScannerReceiverService.shared
    @AppStorage(DefaultsKey.scannerReceiverEnabled) private var enabled = false
    @AppStorage(DefaultsKey.scannerReceiverPaused) private var paused = false
    @AppStorage(DefaultsKey.scannerReceiverFieldKey) private var fieldKey = ScannerLinkOutputKey.tab.rawValue
    @AppStorage(DefaultsKey.scannerReceiverEndKey) private var endKey = ScannerLinkOutputKey.enter.rawValue
    @AppStorage(DefaultsKey.scannerReceiverAllowAllApps) private var allowAllApps = false
    @State private var allowedApps: [String] = []
    @State private var removing: ScannerPairedDevice?
    private var s: Strings { l10n.s }

    var body: some View {
        Form {
            Section {
                Toggle(s.scannerReceiverEnable, isOn: $enabled)
                    .onChange(of: enabled) { _, _ in service.syncWithPreferences() }
                Text(s.scannerReceiverEnableCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScannerReceiverStatusLabel(status: service.status)
                if service.status == .needsPermission {
                    Button(s.permissionRequest) { permissions.request(.accessibility) }
                }
                Toggle(s.scannerReceiverPause, isOn: $paused)
                    .disabled(!enabled)
                    .onChange(of: paused) { _, _ in service.syncWithPreferences() }
                Text(s.scannerReceiverPauseCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(s.scannerReceiverDevicesTitle) {
                if service.devices.isEmpty {
                    Text(s.scannerReceiverDevicesNone)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(service.devices, id: \.id) { device in
                    HStack(spacing: 8) {
                        Image(systemName: "iphone")
                        Text(device.listName)
                        Spacer()
                        Button {
                            removing = device
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(s.scannerReceiverRemove)
                    }
                }
                Button {
                    service.connectDevice()
                } label: {
                    Label(s.scannerReceiverConnectButton, systemImage: "qrcode")
                }
                .disabled(!service.isRunning)
                Text(s.scannerReceiverConnectCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .confirmationDialog(removing.map { String(format: s.scannerReceiverRemoveDeviceFormat, $0.listName) } ?? "",
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
                Button(s.scannerReceiverRemove, role: .destructive) {
                    if let removing { service.remove(removing) }
                    removing = nil
                }
            }

            Section(s.scannerReceiverOutputTitle) {
                Picker(s.scannerReceiverFieldKeyLabel, selection: $fieldKey) { keyOptions }
                Picker(s.scannerReceiverEndKeyLabel, selection: $endKey) { keyOptions }
                Text(s.scannerReceiverOutputCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(s.scannerReceiverAppsTitle) {
                Picker(s.scannerReceiverAppsTitle, selection: $allowAllApps) {
                    Text(s.scannerReceiverAppsChosen).tag(false)
                    Text(s.scannerReceiverAppsAll).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: allowAllApps) { _, _ in service.syncWithPreferences() }
                if allowAllApps {
                    Label(s.scannerReceiverAppsAllWarning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    if allowedApps.isEmpty {
                        Text(s.scannerReceiverAppsNone)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(allowedApps, id: \.self) { bundleID in
                        HStack(spacing: 8) {
                            let app = ClipboardHistorySourceApp.info(for: bundleID)
                            Image(nsImage: app.icon)
                                .resizable()
                                .frame(width: 20, height: 20)
                            Text(app.name)
                            Spacer()
                            Button {
                                setAllowedApps(allowedApps.filter { $0 != bundleID })
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(s.scannerReceiverRemove)
                        }
                    }
                    Button {
                        pickApplication()
                    } label: {
                        Label(s.scannerReceiverAppsAdd, systemImage: "plus")
                    }
                }
                Text(s.scannerReceiverAppsCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            permissions.refresh()
            allowedApps = UserDefaults.standard.stringArray(forKey: DefaultsKey.scannerReceiverAllowedApps) ?? []
            service.syncWithPreferences()
        }
    }

    @ViewBuilder
    private var keyOptions: some View {
        Text(s.scannerReceiverKeyTab).tag(ScannerLinkOutputKey.tab.rawValue)
        Text(s.scannerReceiverKeyReturn).tag(ScannerLinkOutputKey.enter.rawValue)
        Text(s.scannerReceiverKeyNone).tag(ScannerLinkOutputKey.none.rawValue)
    }

    private func setAllowedApps(_ apps: [String]) {
        allowedApps = apps
        UserDefaults.standard.set(apps, forKey: DefaultsKey.scannerReceiverAllowedApps)
        service.syncWithPreferences()
    }

    private func pickApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = s.scannerReceiverAppsAdd
        guard panel.runModal() == .OK,
              let url = panel.url,
              let bundleID = Bundle(url: url)?.bundleIdentifier,
              !allowedApps.contains(bundleID)
        else { return }
        setAllowedApps(allowedApps + [bundleID])
    }
}

/// The receiver's status in words, for the page and the panel row.
extension ScannerReceiverStatus {
    func text(_ s: Strings) -> String {
        switch self {
        case .off: return s.scannerReceiverStatusOff
        case .needsPermission: return s.scannerReceiverStatusNeedsPermission
        case .paused: return s.scannerReceiverStatusPaused
        case .connected(let name): return String(format: s.scannerReceiverStatusConnectedFormat, name)
        case .noDevice: return s.scannerReceiverStatusNoDevice
        }
    }
}

private struct ScannerReceiverStatusLabel: View {
    let status: ScannerReceiverStatus
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        Label(status.text(l10n.s), systemImage: symbol)
            .font(.caption)
            .foregroundStyle(color)
    }

    private var symbol: String {
        switch status {
        case .connected: return "checkmark.circle.fill"
        case .needsPermission: return "exclamationmark.triangle.fill"
        case .paused: return "pause.circle"
        case .off, .noDevice: return "circle"
        }
    }

    private var color: Color {
        switch status {
        case .connected: return .green
        case .needsPermission, .paused: return .orange
        case .off, .noDevice: return .secondary
        }
    }
}

/// The panel row: its status, and a switch that receives (turning the
/// receiver on, or ending a pause) or pauses. Off from the row is a pause,
/// so devices stay connected.
struct ScannerReceiverPanelRow: View {
    let isEditing: Bool
    let visibility: Binding<Bool>
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ScannerReceiverService.shared
    @AppStorage(DefaultsKey.scannerReceiverEnabled) private var enabled = false
    @AppStorage(DefaultsKey.scannerReceiverPaused) private var paused = false

    var body: some View {
        let s = l10n.s
        let status = service.status
        let connected: String? = if case .connected = status { status.text(s) } else { nil }
        PanelToggleRow(title: AppFeature.scannerReceiver.title(s),
                       caption: status == .needsPermission ? status.text(s)
                           : "\(status.text(s)) · \(AppFeature.scannerReceiver.summary(s))",
                       systemImage: AppFeature.scannerReceiver.symbolName,
                       isOn: Binding(get: { enabled && !paused }, set: { receive in
                           if receive {
                               enabled = true
                               paused = false
                           } else {
                               paused = true
                           }
                           service.syncWithPreferences()
                       }),
                       isEditing: isEditing,
                       showsDragHandle: true,
                       visibility: visibility,
                       isActive: connected != nil,
                       activeText: connected,
                       needsAttention: status == .needsPermission,
                       permissionButtonTitle: s.permissionRequest,
                       permissionAction: status == .needsPermission ? { Permissions.shared.request(.accessibility) } : nil)
    }
}
