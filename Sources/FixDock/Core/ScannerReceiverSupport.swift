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
    /// one on the list or allowed once since receiving was turned on, so an
    /// empty list types nowhere. FixDock's own windows never get a record.
    static func allows(app bundleID: String?, allowAll: Bool, allowed: [String], allowedOnce: Set<String> = [],
                       own: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty, bundleID != own else { return false }
        return allowAll || allowed.contains(bundleID) || allowedOnce.contains(bundleID)
    }

    /// Whether to ask about the app in front: only with "chosen apps only",
    /// for an app it may not type into that the person has not denied since
    /// receiving was turned on.
    static func asks(about bundleID: String?, allowAll: Bool, allowed: Bool, denied: Set<String>, own: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty, bundleID != own else { return false }
        return !allowAll && !allowed && !denied.contains(bundleID)
    }

    /// The fields to type: all of them, or only the chosen kind. Nil when the
    /// record holds none of that kind; it is then refused as invalid.
    static func fields(_ fields: [ScannerLinkField], sending: ScannerReceiverFieldChoice) -> [ScannerLinkField]? {
        guard let kind = sending.kind else { return fields }
        let chosen = fields.filter { $0.kind == kind }
        return chosen.isEmpty ? nil : chosen
    }

    /// The feedback report's line: state and counts only, never a value, a
    /// device id or a device name.
    static func diagnosticsLine(receiving: Bool, paused: Bool, paired: Int, connected: Int,
                                listening: Bool, state: ScannerLinkState) -> String {
        "Scanner receiver: \(receiving ? "on" : "off"), paused \(paused ? "yes" : "no"), \(paired) paired, "
            + "\(connected) connected, listener \(listening ? "up" : "down"), state \(state.rawValue)"
    }
}

/// Which fields of a record are typed.
enum ScannerReceiverFieldChoice: String, CaseIterable {
    case both, serial, part

    var kind: String? {
        switch self {
        case .both: return nil
        case .serial: return "serial"
        case .part: return "part"
        }
    }
}

/// The person's answer about an app the receiver may not type into yet.
enum ScannerReceiverAppAnswer: Equatable {
    /// The app joins the list.
    case always
    /// Allowed until receiving is turned off or FixDock quits.
    case once
    /// Not asked about again until receiving is turned on again.
    case deny
}

/// The received log: what came in, from which device, how it went and where
/// it was typed, the newest 500. Values are kept only here, in an owner-only
/// file of this tool's own, never in a log line, the report, a backup or a
/// preset.
struct ScannerReceiverLog: Codable, Equatable {
    static let limit = 500

    enum Result: String, Codable {
        case typed, duplicate, deferred, refused, uncertain

        /// How a reply went: refused only when the device will not send it
        /// again (`invalid`, `version`); any other `nack` defers it.
        init?(reply: ScannerLinkMessage) {
            switch reply {
            case .ack(_, _, .typed, _): self = .typed
            case .ack(_, _, .duplicate, _): self = .duplicate
            case .ack(_, _, .uncertain, _): self = .uncertain
            case .nack(_, _, let reason, _, _): self = reason.retry ? .deferred : .refused
            default: return nil
            }
        }
    }

    struct Entry: Codable, Equatable {
        let at: Date
        /// The device's list name.
        let device: String
        let values: [String]
        let result: Result
        /// The app it was typed into, for a typed record.
        let app: String?
    }

    /// Oldest first.
    private(set) var entries: [Entry] = []

    mutating func append(_ entry: Entry) {
        entries.append(entry)
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
    }

    /// An empty or unreadable file is an empty log.
    static func decode(_ data: Data?) -> ScannerReceiverLog {
        data.flatMap { try? JSONDecoder().decode(ScannerReceiverLog.self, from: $0) } ?? ScannerReceiverLog()
    }

    func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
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
