// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

// The pure half of the barcode scanner receiver tool: when it listens, which
// app in front may get a record, what it says about itself, and the session
// progress it keeps on disk. `Services/ScannerReceiverService.swift` reads the
// live state, runs the link and types.

enum ScannerReceiverPolicy {
    /// DIS-5: the listener and its advertisement are up only while the tool is
    /// installed and its switch is on. A pause keeps them up.
    static func listens(installed: Bool, receiving: Bool) -> Bool {
        installed && receiving
    }

    /// Whether a record may go to the app in front: with "chosen apps only",
    /// one on the list, so an empty list types nowhere. FixDock's own windows
    /// never get a record.
    static func allows(app bundleID: String?, allowAll: Bool, allowed: [String], own: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty, bundleID != own else { return false }
        return allowAll || allowed.contains(bundleID)
    }

    /// The feedback report's line: state and counts only, never a value, a
    /// device id or a device name.
    static func diagnosticsLine(receiving: Bool, paused: Bool, paired: Int, connected: Int,
                                listening: Bool, state: ScannerLinkState) -> String {
        "Scanner receiver: \(receiving ? "on" : "off"), paused \(paused ? "yes" : "no"), \(paired) paired, "
            + "\(connected) connected, listener \(listening ? "up" : "down"), state \(state.rawValue)"
    }
}

/// What the panel row, the Settings page and the menu bar tooltip say.
enum ScannerReceiverStatus: Equatable {
    case off
    case needsPermission
    case paused
    /// The device's list name (`ScannerPairedDevice.listName`).
    case connected(String)
    case noDevice

    /// Off before anything else; a missing grant before a pause, since every
    /// record is refused without it either way.
    init(receiving: Bool, accessibility: Bool, paused: Bool, connected: String?) {
        if !receiving {
            self = .off
        } else if !accessibility {
            self = .needsPermission
        } else if paused {
            self = .paused
        } else if let connected {
            self = .connected(connected)
        } else {
            self = .noDevice
        }
    }
}

extension ScannerTypingConditions.Block {
    /// The `nack` for a record held back with nothing typed. A held modifier
    /// is `focusBlocked` (G21); `off` means the switch went off under it.
    var nackReason: ScannerLinkNackReason {
        switch self {
        case .off, .paused: return .paused
        case .locked: return .locked
        case .secureInput: return .secureInput
        case .noPermission: return .noPermission
        case .focusBlocked, .modifierHeld: return .focusBlocked
        case .invalid: return .invalid
        }
    }
}

/// SEQ-2: every device's sessions and their progress, kept in one file. No
/// value, key or name is in it: ids, numbers and times only.
struct ScannerReceiverSessions: Codable, Equatable {
    private(set) var devices: [String: [String: ScannerLinkSessionProgress]] = [:]

    func progress(device: String, session: String) -> ScannerLinkSessionProgress {
        devices[device]?[session] ?? ScannerLinkSessionProgress()
    }

    /// Stores it and keeps that device's newest eight sessions (SEQ-2, G14).
    mutating func set(_ progress: ScannerLinkSessionProgress, device: String, session: String) {
        var sessions = devices[device] ?? [:]
        sessions[session] = progress
        let keep = Set(ScannerLink.sessionsToKeep(sessions.mapValues(\.lastRecordAt)))
        devices[device] = sessions.filter { keep.contains($0.key) }
    }

    /// PAIR-8: a removed device's sessions go with it.
    mutating func remove(device: String) {
        devices[device] = nil
    }

    /// An empty or unreadable file is no sessions.
    static func decode(_ data: Data?) -> ScannerReceiverSessions {
        data.flatMap { try? JSONDecoder().decode(ScannerReceiverSessions.self, from: $0) } ?? ScannerReceiverSessions()
    }

    func encoded() -> Data {
        // Strings, integers and dates only, so encoding cannot fail.
        (try? JSONEncoder().encode(self)) ?? Data()
    }
}
