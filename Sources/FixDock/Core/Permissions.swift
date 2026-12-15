// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import ApplicationServices
import AVFoundation
import Combine
import CoreGraphics

/// Permissions the shell can explain and request. The shell itself needs
/// neither. Later capture and shortcut features will.
enum PermissionKind: String, CaseIterable, Identifiable {
    case accessibility
    case screenRecording
    case fullDiskAccess
    /// Optional, for a screen recording with the microphone switched on.
    case microphone
    /// Optional, for the Mac's sound in a screen recording (the CoreAudio
    /// process tap, macOS 14.4 and later).
    case audioCapture

    var id: String { rawValue }

    func title(_ strings: Strings) -> String {
        switch self {
        case .accessibility: return strings.permissionAccessibility
        case .screenRecording: return strings.permissionScreenRecording
        case .fullDiskAccess: return strings.permissionFullDiskAccess
        case .microphone: return strings.recorderPermissionMicrophone
        case .audioCapture: return strings.recorderPermissionAudioCapture
        }
    }

    func detail(_ strings: Strings) -> String {
        switch self {
        case .accessibility: return strings.permissionAccessibilityDetail
        case .screenRecording: return strings.permissionScreenRecordingDetail
        case .fullDiskAccess: return strings.permissionFullDiskAccessDetail
        case .microphone: return strings.recorderPermissionMicrophoneDetail
        case .audioCapture: return strings.recorderPermissionAudioCaptureDetail
        }
    }
}

/// Reads Accessibility and Screen Recording, and opens the System Settings
/// pane that grants them. Adapted from the upstream permission portal, reduced
/// to the two grants the planned tools use.
final class Permissions: ObservableObject {
    static let shared = Permissions()

    @Published private(set) var accessibility = false
    @Published private(set) var screenRecording = false
    @Published private(set) var fullDiskAccess = false
    @Published private(set) var microphone = false
    /// There is no API to read this grant. A tap without it hears only
    /// silence, so it counts as granted once the recorder's tap has heard
    /// sound through a whole recording (`recorderSystemAudioTapVerified`).
    @Published private(set) var audioCapture = false

    private var pollTimer: Timer?
    private var pageVisible = false
    private var guideVisible = false

    private init() {}

    func isGranted(_ kind: PermissionKind) -> Bool {
        switch kind {
        case .accessibility: return accessibility
        case .screenRecording: return screenRecording
        case .fullDiskAccess: return fullDiskAccess
        case .microphone: return microphone
        case .audioCapture: return audioCapture
        }
    }

    /// The microphone has not been asked about yet, so asking shows the
    /// system prompt rather than sending the person to System Settings.
    var microphoneUndetermined: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined
    }

    /// The system prompt on the first ask; the answer comes back on the main
    /// thread. A denied microphone answers false at once.
    func requestMicrophone(completion: ((Bool) -> Void)? = nil) {
        guard microphoneUndetermined else {
            refresh()
            completion?(microphone)
            return
        }
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            DispatchQueue.main.async {
                self?.refresh()
                completion?(granted)
            }
        }
    }

    func refresh() {
        accessibility = AXIsProcessTrusted()
        screenRecording = CGPreflightScreenCaptureAccess()
        fullDiskAccess = Self.probeFullDiskAccess()
        microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        audioCapture = UserDefaults.standard.bool(forKey: DefaultsKey.recorderSystemAudioTapVerified)
    }

    /// There is no API to ask. A file only Full Disk Access can read
    /// answers it; failing that, folders TCC guards the same way. Adapted
    /// from upstream.
    static func probeFullDiskAccess() -> Bool {
        if let handle = FileHandle(forReadingAtPath: "/Library/Application Support/com.apple.TCC/TCC.db") {
            defer { try? handle.close() }
            if (try? handle.read(upToCount: 1))?.isEmpty == false { return true }
        }
        let home = NSHomeDirectory()
        return ["/Library/Safari", "/Library/Mail", "/Library/Messages"].contains {
            (try? FileManager.default.contentsOfDirectory(atPath: home + $0)) != nil
        }
    }

    /// Shows the system prompt when one exists, then floats the guide.
    func request(_ kind: PermissionKind) {
        switch kind {
        case .accessibility:
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            AXIsProcessTrustedWithOptions(options)
        case .screenRecording:
            CGRequestScreenCaptureAccess()
        case .fullDiskAccess:
            break
        case .microphone:
            // The prompt answers for itself; the guide is only for a
            // microphone that was already refused.
            if microphoneUndetermined {
                requestMicrophone()
                return
            }
        case .audioCapture:
            // No API asks for it: the system prompts when a recording first
            // reads the tap. Here the pane and the guide are all there is.
            break
        }
        refresh()
        if !isGranted(kind) {
            openSettings(for: kind)
            PermissionGuideOverlay.shared.show(for: kind)
        }
    }

    /// Drops this app's TCC entry and asks again. The entry is tied to the
    /// code signature, so a differently signed build can show a switch that
    /// does nothing until the entry is removed. `tccutil` does that for the
    /// current user's own entries.
    func startOver(_ kind: PermissionKind) {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let service: String
        switch kind {
        case .accessibility: service = "Accessibility"
        case .screenRecording: service = "ScreenCapture"
        case .fullDiskAccess: service = "SystemPolicyAllFiles"
        case .microphone: service = "Microphone"
        case .audioCapture: service = "AudioCapture"
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            task.arguments = ["reset", service, bundleID]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            try? task.run()
            task.waitUntilExit()
            DispatchQueue.main.async {
                self?.refresh()
                self?.request(kind)
            }
        }
    }

    /// Settings › Advanced: drops every TCC entry of this app, and only this
    /// app (`tccutil reset All <own bundle id>`). Answers on the main thread
    /// with nil on success, else what went wrong. Without a bundle id it
    /// does nothing and never answers.
    func resetAll(completion: @escaping (_ failure: String?) -> Void) {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            task.arguments = ["reset", "All", bundleID]
            let errors = Pipe()
            task.standardOutput = FileHandle.nullDevice
            task.standardError = errors
            var failure: String?
            do {
                try task.run()
                let message = errors.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                if task.terminationStatus != 0 {
                    let text = String(decoding: message, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    failure = text.isEmpty ? "tccutil exit status \(task.terminationStatus)" : text
                }
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async {
                if failure == nil {
                    UserDefaults.standard.removeObject(forKey: DefaultsKey.recorderSystemAudioTapVerified)
                }
                self?.refresh()
                completion(failure)
            }
        }
    }

    func openSettings(for kind: PermissionKind) {
        let pane: String
        switch kind {
        case .accessibility: pane = "Privacy_Accessibility"
        case .screenRecording: pane = "Privacy_ScreenCapture"
        case .fullDiskAccess: pane = "Privacy_AllFiles"
        case .microphone: pane = "Privacy_Microphone"
        case .audioCapture: pane = "Privacy_AudioCapture"
        }
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
        NSWorkspace.shared.open(url)
    }

    /// Privacy & Security › Files and Folders, where a folder FixDock reads
    /// (the screenshot folder) is allowed.
    func openFilesAndFoldersSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
    }

    /// The guide and the Features › Permissions tab ask for a short poll.
    /// With nothing on screen the app does not keep waking to re-read TCC.
    /// Each caller sets its own flag, so a repeated onAppear cannot leave the
    /// timer stuck.
    func setPageVisible(_ visible: Bool) {
        pageVisible = visible
        updatePoll()
    }

    func setGuideVisible(_ visible: Bool) {
        guideVisible = visible
        updatePoll()
    }

    private func updatePoll() {
        if pageVisible || guideVisible {
            guard pollTimer == nil else { return }
            let timer = Timer(timeInterval: 2.5, repeats: true) { _ in
                Permissions.shared.refresh()
            }
            pollTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        } else {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }
}
