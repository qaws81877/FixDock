// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import CryptoKit
import Foundation

// The pure half of pairing a scanner with this Mac (scanner link v1, PAIR-1 …
// PAIR-7): the QR value, the one-time secret's window, the long-term key and
// its check code, and the receiver's side of the pairing messages. No
// network, UI or Keychain, so the protocol's test vectors run through it.

enum ScannerPairing {
    static let qrPrefix = "FDSCAN1"
    /// PAIR-1: the window the person opens with Connect a device.
    static let window: TimeInterval = 120
    static let secretBytes = 32
    static let maxNameBytes = 64

    /// PAIR-1: a new 256-bit one-time secret.
    static func newSecret() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    /// PAIR-2: `FDSCAN1:` receiver id `:` secret `:` display name, the last
    /// two as unpadded base64url.
    static func qrValue(receiverId: String, secret: Data, name: String) -> String {
        [qrPrefix, receiverId, base64url(secret), base64url(Data(name.utf8))].joined(separator: ":")
    }

    /// PAIR-4: the long-term key from the X25519 exchange, salted with the
    /// one-time secret and bound to both ids and both public keys.
    static func longTermKey(shared: SharedSecret, secret: Data, deviceId: String, receiverId: String,
                            devicePub: Data, receiverPub: Data) -> Data {
        let info = Data("fdscan v1".utf8) + Data(deviceId.utf8) + Data(receiverId.utf8) + devicePub + receiverPub
        return shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: secret, sharedInfo: info, outputByteCount: 32)
            .withUnsafeBytes { Data($0) }
    }

    /// PAIR-5: four digits both screens show; they differ under a man in the middle.
    static func checkCode(_ key: Data) -> String {
        let bytes = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: key), salt: Data(),
                                           info: Data("fdscan v1 check".utf8), outputByteCount: 4)
            .withUnsafeBytes { Array($0) }
        let number = bytes.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return String(format: "%04u", number % 10000)
    }

    /// PAIR-6: four hex digits that tell same-named devices apart in the list.
    static func fingerprint(_ key: Data) -> String {
        SHA256.hash(data: key).prefix(2).map { String(format: "%02X", $0) }.joined()
    }

    static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Only the canonical unpadded form: anything that does not encode back to
    /// itself is refused.
    static func data(base64url text: String) -> Data? {
        guard text.utf8.allSatisfy({ isBase64URL($0) }) else { return nil }
        var standard = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        standard += String(repeating: "=", count: (4 - standard.count % 4) % 4)
        guard let data = Data(base64Encoded: standard), base64url(data) == text else { return nil }
        return data
    }

    /// G1: identifiers are upper-case UUID strings.
    static func isUpperCaseUUID(_ text: String) -> Bool {
        UUID(uuidString: text)?.uuidString == text
    }

    private static func isBase64URL(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) || byte == 0x2D || byte == 0x5F
    }
}

/// PAIR-1: the one-time secret behind the QR. It opens one handshake and
/// is gone after that, or once the window has run out.
struct ScannerPairingWindow {
    let secret: Data
    let openedAt: Date
    private(set) var used = false

    init(secret: Data = ScannerPairing.newSecret(), openedAt: Date) {
        self.secret = secret
        self.openedAt = openedAt
    }

    func isOpen(at date: Date) -> Bool {
        !used && date.timeIntervalSince(openedAt) < ScannerPairing.window
    }

    /// G16: called when a handshake with the secret succeeds.
    mutating func use() {
        used = true
    }
}

/// PAIR-7: the messages of a pairing connection.
enum ScannerPairingMessage: Equatable {
    case hello(deviceId: String, name: String, devicePub: String)
    case offer(receiverId: String, receiverPub: String)
    case result(Result)

    enum Result: String, Codable {
        case allowed, denied, expired
    }

    enum Decoded: Equatable {
        case message(ScannerPairingMessage)
        /// A readable message of another type: PAIR-7 answers it `denied`.
        case other(type: String)
        /// MSG-3, G19: closed without a reply.
        case malformed
    }

    static func decode(_ body: Data) -> Decoded {
        let decoder = JSONDecoder()
        guard let envelope = try? decoder.decode(Envelope.self, from: body) else { return .malformed }
        switch envelope.type {
        case "pairHello":
            guard let hello = try? decoder.decode(Hello.self, from: body) else { return .malformed }
            return .message(.hello(deviceId: hello.deviceId, name: hello.name, devicePub: hello.devicePub))
        case "pairOffer":
            guard let offer = try? decoder.decode(Offer.self, from: body) else { return .malformed }
            return .message(.offer(receiverId: offer.receiverId, receiverPub: offer.receiverPub))
        case "pairResult":
            guard let result = try? decoder.decode(ResultBody.self, from: body) else { return .malformed }
            return .message(.result(result.result))
        default:
            return .other(type: envelope.type)
        }
    }

    func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let v = ScannerLink.version
        let body: Encodable
        switch self {
        case .hello(let deviceId, let name, let devicePub):
            body = Hello(v: v, type: "pairHello", deviceId: deviceId, name: name, devicePub: devicePub)
        case .offer(let receiverId, let receiverPub):
            body = Offer(v: v, type: "pairOffer", receiverId: receiverId, receiverPub: receiverPub)
        case .result(let result):
            body = ResultBody(v: v, type: "pairResult", result: result)
        }
        // Plain strings and an enum: encoding cannot fail.
        return (try? encoder.encode(body)) ?? Data()
    }

    private struct Envelope: Codable { let v: Int; let type: String }
    private struct Hello: Codable { let v: Int, type: String, deviceId: String, name: String, devicePub: String }
    private struct Offer: Codable { let v: Int, type: String, receiverId: String, receiverPub: String }
    private struct ResultBody: Codable { let v: Int; let type: String; let result: Result }
}

/// The receiver's side of one pairing connection (PAIR-4, PAIR-5, PAIR-7):
/// `pairHello` in, `pairOffer` out, the check code shown, then the person's
/// answer or the window's end decides `pairResult`, and the connection closes.
struct ScannerPairingFlow {
    enum Output: Equatable {
        case send(ScannerPairingMessage)
        case close
    }

    /// What the person compares before allowing, and what is kept when they do.
    struct Offer: Equatable {
        let deviceId: String
        let name: String
        let key: Data
        let checkCode: String
        let fingerprint: String
    }

    let receiverId: String
    /// The device id the handshake's `pair:` identity named.
    let identityDeviceId: String
    let window: ScannerPairingWindow
    private let privateKey: Curve25519.KeyAgreement.PrivateKey // secret-scan:allow
    private(set) var offer: Offer?
    private(set) var result: ScannerPairingMessage.Result?

    init(receiverId: String, identityDeviceId: String, window: ScannerPairingWindow,
         privateKey: Curve25519.KeyAgreement.PrivateKey = Curve25519.KeyAgreement.PrivateKey()) { // secret-scan:allow
        self.receiverId = receiverId
        self.identityDeviceId = identityDeviceId
        self.window = window
        self.privateKey = privateKey
    }

    /// A frame body from the device.
    mutating func receive(_ body: Data, at date: Date) -> [Output] {
        guard result == nil else { return [] }
        if !inWindow(date) { return finish(.expired) }
        let decoded = ScannerPairingMessage.decode(body)
        guard offer == nil, case .message(.hello(let deviceId, let name, let devicePub)) = decoded else {
            if decoded == .malformed { return close() }
            return finish(.denied)
        }
        let nameBytes = name.utf8.count
        guard deviceId == identityDeviceId, (1...ScannerPairing.maxNameBytes).contains(nameBytes),
              let devicePubData = ScannerPairing.data(base64url: devicePub), devicePubData.count == 32,
              let devicePublic = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: devicePubData),
              let shared = try? privateKey.sharedSecretFromKeyAgreement(with: devicePublic) else {
            return finish(.denied)
        }
        let receiverPub = privateKey.publicKey.rawRepresentation
        let key = ScannerPairing.longTermKey(shared: shared, secret: window.secret, deviceId: deviceId,
                                             receiverId: receiverId, devicePub: devicePubData, receiverPub: receiverPub)
        offer = Offer(deviceId: deviceId, name: name, key: key, checkCode: ScannerPairing.checkCode(key),
                      fingerprint: ScannerPairing.fingerprint(key))
        return [.send(.offer(receiverId: receiverId, receiverPub: ScannerPairing.base64url(receiverPub)))]
    }

    /// The person's `Allow` or `Deny` after comparing the codes.
    mutating func answer(allow: Bool, at date: Date) -> [Output] {
        guard result == nil, offer != nil else { return [] }
        if !inWindow(date) { return finish(.expired) }
        return finish(allow ? .allowed : .denied)
    }

    /// The person closed the QR before answering.
    mutating func cancel() -> [Output] {
        guard result == nil else { return [] }
        return finish(.denied)
    }

    /// The window's end with no answer yet.
    mutating func expire(at date: Date) -> [Output] {
        guard result == nil, !inWindow(date) else { return [] }
        return finish(.expired)
    }

    private func inWindow(_ date: Date) -> Bool {
        date.timeIntervalSince(window.openedAt) < ScannerPairing.window
    }

    private mutating func finish(_ result: ScannerPairingMessage.Result) -> [Output] {
        self.result = result
        return [.send(.result(result)), .close]
    }

    private mutating func close() -> [Output] {
        result = .denied
        return [.close]
    }
}
