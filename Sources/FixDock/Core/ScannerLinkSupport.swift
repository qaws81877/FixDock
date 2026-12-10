// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

// The pure half of the barcode scanner receiver: scanner link v1 frames and
// messages, the value and record rules, and the sequence decisions that type
// a record at most once. No network, events or files, so a harness runs the
// protocol's test vectors (`Tools/scanner-link/vectors-v1.json`) through it.
// Rule IDs (MSG-2, SEQ-3 …) are the protocol document's.

enum ScannerLink {
    static let version = 1
    static let supportedVersions = 1...1
    static let maxFrameBytes = 8192
    static let maxValueLength = 128
    static let maxFields = 2
    static let sessionsKeptPerDevice = 8

    /// MSG-7: a `hello` outside this range gets `nack version` and the connection closes.
    static func acceptsVersion(_ v: Int) -> Bool {
        supportedVersions.contains(v)
    }

    /// MSG-10: 1–128 ASCII characters, a letter or digit first, then letters,
    /// digits, space and `- _ . / # :` only. This also refuses a leading
    /// `= + - @` (formula injection) and every control character.
    static func isValidValue(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard let first = bytes.first, bytes.count <= maxValueLength, isLetterOrDigit(first) else { return false }
        return bytes.dropFirst().allSatisfy { isLetterOrDigit($0) || valueSymbols.contains($0) }
    }

    /// MSG-11: one or two fields, each a known kind with a valid value.
    static func isValidRecord(_ fields: [ScannerLinkField]) -> Bool {
        (1...maxFields).contains(fields.count)
            && fields.allSatisfy { fieldKinds.contains($0.kind) && isValidValue($0.value) }
    }

    /// SEQ-2: the sessions one device keeps, the most recently processed first.
    static func sessionsToKeep(_ lastRecordAt: [String: Date]) -> [String] {
        let newestFirst = lastRecordAt.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        return newestFirst.prefix(sessionsKeptPerDevice).map(\.key)
    }

    private static let fieldKinds: Set<String> = ["part", "serial", "other"]
    /// Space - _ . / # :
    private static let valueSymbols: Set<UInt8> = [0x20, 0x2D, 0x5F, 0x2E, 0x2F, 0x23, 0x3A]

    private static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
    }
}

// MARK: - Discovery and channel (DIS-1 … DIS-3, SEC-2, SEC-3, PAIR-3, MSG-9)

extension ScannerLink {
    /// DIS-1: the Bonjour service the receiver advertises over TCP.
    static let serviceType = "_fixdock-scan._tcp"
    /// SEC-3: the one TLS 1.2 suite, TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256.
    /// Pinning it in the options is not enough: the receiver also closes a
    /// connection negotiated on any other suite before reading a byte.
    static let cipherSuite: UInt16 = 0xCCAC
    /// MSG-9: a `ping` after this much quiet, and the link is gone when no
    /// `pong` comes back within `pongTimeout`.
    static let pingAfterQuiet: TimeInterval = 15
    static let pongTimeout: TimeInterval = 5
    /// PAIR-3: the PSK identity prefix of a pairing connection.
    static let pairingIdentityPrefix = "pair:"

    /// DIS-2: `FixDock-` and four random decimal digits, never the computer's name.
    static func instanceName(digits: Int = Int.random(in: 0...9999)) -> String {
        "FixDock-" + String(format: "%04d", digits)
    }

    static func isValidInstanceName(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        return bytes.count == 12 && name.hasPrefix("FixDock-") && bytes.suffix(4).allSatisfy { (0x30...0x39).contains($0) }
    }

    /// This Mac's receiver: an upper-case id and a `FixDock-` name, made the
    /// first time and kept, so a paired phone finds the same one (DIS-2, PAIR-2).
    static func receiver(app: String, defaults: UserDefaults = .standard) -> ScannerLinkPeer {
        var id = defaults.string(forKey: DefaultsKey.scannerReceiverId) ?? ""
        if UUID(uuidString: id)?.uuidString != id {
            id = UUID().uuidString
            defaults.set(id, forKey: DefaultsKey.scannerReceiverId)
        }
        var name = defaults.string(forKey: DefaultsKey.scannerReceiverName) ?? ""
        if !isValidInstanceName(name) {
            name = instanceName()
            defaults.set(name, forKey: DefaultsKey.scannerReceiverName)
        }
        return ScannerLinkPeer(id: id, name: name, app: app)
    }

    /// DIS-3: the TXT record bytes, `v=1` and `rid=` with the receiver id's
    /// first eight characters, each entry behind its length byte.
    static func txtRecord(receiverId: String) -> Data {
        ["v=\(version)", "rid=" + receiverId.prefix(8)].reduce(into: Data()) { data, entry in
            data.append(UInt8(entry.utf8.count))
            data.append(contentsOf: entry.utf8)
        }
    }

    /// What a connection's PSK identity names: a paired device (SEC-2, the
    /// identity is its id) or a device pairing now (PAIR-3, `pair:` and its id).
    enum Identity: Equatable {
        case device(String)
        case pairing(deviceId: String)

        init(_ identity: String) {
            if identity.hasPrefix(pairingIdentityPrefix) {
                self = .pairing(deviceId: String(identity.dropFirst(pairingIdentityPrefix.count)))
            } else {
                self = .device(identity)
            }
        }
    }
}

// MARK: - Frames (MSG-1, MSG-2)

enum ScannerLinkFrame {
    static let headerBytes = 4

    /// The body length a 4-byte big-endian header announces, or nil when it
    /// is over the limit: the connection then closes without reading the body.
    static func bodyLength(header: [UInt8]) -> Int? {
        guard header.count == headerBytes else { return nil }
        let length = header.reduce(0) { $0 << 8 | Int($1) }
        return length <= ScannerLink.maxFrameBytes ? length : nil
    }

    static func encode(_ body: Data) -> Data {
        let length = UInt32(body.count)
        return Data([UInt8(length >> 24), UInt8(length >> 16 & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF)]) + body
    }
}

/// Cuts a byte stream into frame bodies, whatever sizes the bytes arrive in.
struct ScannerLinkFrameReader {
    struct FrameTooLarge: Error {}

    private var buffer: [UInt8] = []

    /// Every complete body so far. Throws when a header is over the limit;
    /// the caller closes the connection and drops this reader.
    mutating func append(_ bytes: Data) throws -> [Data] {
        buffer.append(contentsOf: bytes)
        var bodies: [Data] = []
        while buffer.count >= ScannerLinkFrame.headerBytes {
            guard let length = ScannerLinkFrame.bodyLength(header: Array(buffer.prefix(ScannerLinkFrame.headerBytes))) else {
                throw FrameTooLarge()
            }
            let end = ScannerLinkFrame.headerBytes + length
            guard buffer.count >= end else { break }
            bodies.append(Data(buffer[ScannerLinkFrame.headerBytes..<end]))
            buffer.removeFirst(end)
        }
        return bodies
    }
}

// MARK: - Messages (MSG-3 … MSG-8)

enum ScannerLinkState: String, Codable, CaseIterable {
    case ready, paused, locked, secureInput, noPermission, focusBlocked
}

enum ScannerLinkNackReason: String, Codable, CaseIterable {
    case paused, locked, secureInput, noPermission, focusBlocked, outOfOrder, invalid, busy, version

    /// MSG-6: the phone sends the same record again later, except after `invalid` or `version`.
    var retry: Bool { self != .invalid && self != .version }

    /// The reason for a state that is not `ready`.
    init?(state: ScannerLinkState) {
        guard state != .ready else { return nil }
        self.init(rawValue: state.rawValue)
    }
}

enum ScannerLinkAckResult: String, Codable {
    case typed, duplicate, uncertain
}

enum ScannerLinkOutputKey: String, Codable {
    case tab, enter, none
}

struct ScannerLinkPeer: Codable, Equatable {
    let id: String
    let name: String
    let app: String
}

/// A field as received. Its kind and value are checked by `isValidRecord`, so
/// a bad one becomes `nack invalid` instead of a frame that cannot be read.
struct ScannerLinkField: Codable, Equatable {
    let kind: String
    let value: String
}

struct ScannerLinkOutput: Codable, Equatable {
    let fieldKey: ScannerLinkOutputKey
    let endKey: ScannerLinkOutputKey
}

enum ScannerLinkMessage: Equatable {
    case hello(v: Int, minV: Int, device: ScannerLinkPeer, session: String, nextSeq: Int)
    case welcome(receiver: ScannerLinkPeer, state: ScannerLinkState, lastSeq: Int, output: ScannerLinkOutput)
    case record(session: String, seq: Int, id: String, fields: [ScannerLinkField], capturedAt: String)
    case ack(session: String, seq: Int, result: ScannerLinkAckResult, app: String?)
    /// `expectedSeq` goes with `outOfOrder`; the version range with `version`.
    case nack(session: String, seq: Int, reason: ScannerLinkNackReason, expectedSeq: Int?, versions: ClosedRange<Int>?)
    case status(ScannerLinkState)
    case ping
    case pong
    case bye(reason: String?)

    /// MSG-7: the reply to a `hello` outside `supportedVersions`.
    static func versionNack(session: String) -> ScannerLinkMessage {
        .nack(session: session, seq: 0, reason: .version, expectedSeq: nil, versions: ScannerLink.supportedVersions)
    }
}

enum ScannerLinkDecoded: Equatable {
    case message(ScannerLinkMessage)
    /// MSG-8: a type this version does not know, or a pairing message on a
    /// connection made with a paired device's key. Logged by type only.
    case ignored(type: String)
    /// Not a JSON object with an integer `v` and a string `type`, or a known
    /// type (named here) without its fields. The receiver closes the
    /// connection without a reply, types nothing, and logs only the known
    /// type or "malformed" (G19).
    case malformed(type: String?)
}

extension ScannerLinkMessage {
    private static let pairingTypes: Set<String> = ["pairHello", "pairOffer", "pairResult"]

    static func decode(_ body: Data) -> ScannerLinkDecoded {
        let decoder = JSONDecoder()
        guard let envelope = try? decoder.decode(Envelope.self, from: body) else { return .malformed(type: nil) }
        func read<T: Decodable>(_ type: T.Type) -> T? { try? decoder.decode(type, from: body) }
        let message: ScannerLinkMessage?
        switch envelope.type {
        case "hello":
            message = read(Hello.self).map { .hello(v: envelope.v, minV: $0.minV, device: $0.device, session: $0.session, nextSeq: $0.nextSeq) }
        case "welcome":
            message = read(Welcome.self).map { .welcome(receiver: $0.receiver, state: $0.state, lastSeq: $0.lastSeq, output: $0.output) }
        case "record":
            message = read(Record.self).map { .record(session: $0.session, seq: $0.seq, id: $0.id, fields: $0.fields, capturedAt: $0.capturedAt) }
        case "ack":
            message = read(Ack.self).map { .ack(session: $0.session, seq: $0.seq, result: $0.result, app: $0.app) }
        case "nack":
            message = read(Nack.self).map { nack in
                let versions = nack.minV.flatMap { low in nack.maxV.flatMap { low <= $0 ? low...$0 : nil } }
                return .nack(session: nack.session, seq: nack.seq, reason: nack.reason, expectedSeq: nack.expectedSeq, versions: versions)
            }
        case "status":
            message = read(Status.self).map { .status($0.state) }
        case "ping":
            message = .ping
        case "pong":
            message = .pong
        case "bye":
            message = read(Bye.self).map { .bye(reason: $0.reason) }
        default:
            return .ignored(type: pairingTypes.contains(envelope.type) ? envelope.type : "unknown")
        }
        return message.map { .message($0) } ?? .malformed(type: envelope.type)
    }

    /// The JSON body; `ScannerLinkFrame.encode` adds the length header.
    func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let v = ScannerLink.version
        let body: Encodable
        switch self {
        case .hello(let version, let minV, let device, let session, let nextSeq):
            body = Hello(v: version, type: "hello", minV: minV, device: device, session: session, nextSeq: nextSeq)
        case .welcome(let receiver, let state, let lastSeq, let output):
            body = Welcome(v: v, type: "welcome", receiver: receiver, state: state, lastSeq: lastSeq, output: output)
        case .record(let session, let seq, let id, let fields, let capturedAt):
            body = Record(v: v, type: "record", session: session, seq: seq, id: id, fields: fields, capturedAt: capturedAt)
        case .ack(let session, let seq, let result, let app):
            body = Ack(v: v, type: "ack", session: session, seq: seq, result: result, app: app)
        case .nack(let session, let seq, let reason, let expectedSeq, let versions):
            body = Nack(v: v, type: "nack", session: session, seq: seq, reason: reason, retry: reason.retry,
                        expectedSeq: expectedSeq, minV: versions?.lowerBound, maxV: versions?.upperBound)
        case .status(let state):
            body = Status(v: v, type: "status", state: state)
        case .ping:
            body = Envelope(v: v, type: "ping")
        case .pong:
            body = Envelope(v: v, type: "pong")
        case .bye(let reason):
            body = Bye(v: v, type: "bye", reason: reason)
        }
        // Every member is a plain string, number or enum, so encoding cannot fail.
        return (try? encoder.encode(body)) ?? Data()
    }

    private struct Envelope: Codable { let v: Int; let type: String }
    private struct Hello: Codable {
        let v: Int, type: String, minV: Int, device: ScannerLinkPeer, session: String, nextSeq: Int
    }
    private struct Welcome: Codable {
        let v: Int, type: String, receiver: ScannerLinkPeer, state: ScannerLinkState, lastSeq: Int, output: ScannerLinkOutput
    }
    private struct Record: Codable {
        let v: Int, type: String, session: String, seq: Int, id: String, fields: [ScannerLinkField], capturedAt: String
    }
    private struct Ack: Codable {
        let v: Int, type: String, session: String, seq: Int, result: ScannerLinkAckResult, app: String?
    }
    private struct Nack: Codable {
        let v: Int, type: String, session: String, seq: Int, reason: ScannerLinkNackReason, retry: Bool
        let expectedSeq: Int?, minV: Int?, maxV: Int?
    }
    private struct Status: Codable { let v: Int; let type: String; let state: ScannerLinkState }
    private struct Bye: Codable { let v: Int; let type: String; let reason: String? }
}

// MARK: - Sequence (SEQ-2 … SEQ-5)

/// One session's progress on the receiver, kept on disk per device. A new
/// session starts at `lastSeq` 0 (SEQ-2), which `welcome.lastSeq` reports.
struct ScannerLinkSessionProgress: Codable, Equatable {
    var lastSeq = 0
    /// Written before typing and cleared after (SEQ-4). Still set after a
    /// restart, the number may or may not have been typed (SEQ-5).
    var inProgress: Int?
    /// When a record of this session last moved it (`beginTyping`, `finish`;
    /// never a duplicate, out-of-order or not-ready record, G20). SEQ-2 keeps
    /// the newest eight.
    var lastRecordAt = Date.distantPast

    enum Verdict: Equatable {
        case duplicate
        case outOfOrder(expected: Int)
        case uncertain
        case notReady(ScannerLinkNackReason)
        case invalid
        case type
    }

    /// SEQ-3, in its order. `.type` means: `beginTyping`, type, `finish`, `ack typed`.
    func judge(seq: Int, state: ScannerLinkState, isValid: Bool) -> Verdict {
        if seq <= lastSeq { return .duplicate }
        if seq > lastSeq + 1 { return .outOfOrder(expected: lastSeq + 1) }
        if inProgress == seq { return .uncertain }
        if let reason = ScannerLinkNackReason(state: state) { return .notReady(reason) }
        return isValid ? .type : .invalid
    }

    mutating func beginTyping(_ seq: Int, at date: Date) {
        inProgress = seq
        lastRecordAt = date
    }

    /// After typing, and after `uncertain` (G7) or `invalid` (G13): the number is used up.
    mutating func finish(_ seq: Int, at date: Date) {
        lastSeq = seq
        inProgress = nil
        lastRecordAt = date
    }
}

extension ScannerLinkSessionProgress.Verdict {
    /// The reply for this verdict; for `.type`, the one sent after typing into `app`.
    func reply(session: String, seq: Int, app: String? = nil) -> ScannerLinkMessage {
        switch self {
        case .duplicate:
            return .ack(session: session, seq: seq, result: .duplicate, app: nil)
        case .outOfOrder(let expected):
            return .nack(session: session, seq: seq, reason: .outOfOrder, expectedSeq: expected, versions: nil)
        case .uncertain:
            return .ack(session: session, seq: seq, result: .uncertain, app: nil)
        case .notReady(let reason):
            return .nack(session: session, seq: seq, reason: reason, expectedSeq: nil, versions: nil)
        case .invalid:
            return .nack(session: session, seq: seq, reason: .invalid, expectedSeq: nil, versions: nil)
        case .type:
            return .ack(session: session, seq: seq, result: .typed, app: app)
        }
    }
}
