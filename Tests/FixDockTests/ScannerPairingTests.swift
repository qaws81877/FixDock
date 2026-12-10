// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// pairing/*: the pure half of pairing (QR, window, keys, the receiver's
// messages) against the protocol's vectors, and the Keychain store.

import CryptoKit
import Foundation
import XCTest
@testable import FixDock

final class ScannerPairingTests: XCTestCase {
    private typealias V = ScannerLinkVectors
    private let opened = Date(timeIntervalSince1970: 1_000_000)

    private var derive: [String: Any] { V.item("pairing", "pair-derive") }
    private var deriveInput: [String: String] { derive["input"] as! [String: String] }

    private func privateKey(_ hex: String) -> Curve25519.KeyAgreement.PrivateKey {
        try! Curve25519.KeyAgreement.PrivateKey(rawRepresentation: V.bytes(hex))
    }

    private func longTermKey(_ mine: Curve25519.KeyAgreement.PrivateKey, theirs: Data, devicePub: Data,
                             receiverPub: Data, secret: Data) -> Data {
        let shared = try! mine.sharedSecretFromKeyAgreement(with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: theirs))
        return ScannerPairing.longTermKey(shared: shared, secret: secret, deviceId: deriveInput["deviceId"]!,
                                          receiverId: deriveInput["receiverId"]!, devicePub: devicePub, receiverPub: receiverPub)
    }

    func testQRValueIsTheVectorsQR() {
        let vector = V.item("pairing", "pair-qr")
        let parsed = vector["parsed"] as! [String: Any]
        XCTAssertEqual(ScannerPairing.qrValue(receiverId: parsed["receiverId"] as! String, secret: V.bytes(parsed["secret"] as! String),
                                              name: parsed["name"] as! String), vector["qr"] as? String)
        let colon = V.item("pairing", "pair-qr-name-with-colon")["input"] as! String
        XCTAssertEqual(ScannerPairing.qrValue(receiverId: parsed["receiverId"] as! String, secret: V.bytes(parsed["secret"] as! String),
                                              name: "Mac:Lab 2"), colon)
        XCTAssertEqual(ScannerPairing.newSecret().count, ScannerPairing.secretBytes)
        XCTAssertNotEqual(ScannerPairing.newSecret(), ScannerPairing.newSecret())
    }

    func testBase64URLIsReadOnlyInItsCanonicalForm() {
        let fields = { (id: String) in (V.item("pairing", id)["input"] as! String).split(separator: ":", omittingEmptySubsequences: false).map(String.init) }
        XCTAssertEqual(ScannerPairing.data(base64url: fields("pair-qr-ok")[2])?.count, 32)
        XCTAssertNil(ScannerPairing.data(base64url: fields("pair-qr-padded-secret")[2]))
        XCTAssertNotEqual(ScannerPairing.data(base64url: fields("pair-qr-short-secret")[2])?.count, 32)
        XCTAssertNil(ScannerPairing.data(base64url: fields("pair-qr-raw-name")[3]))
        XCTAssertFalse(ScannerPairing.isUpperCaseUUID(fields("pair-qr-lowercase-id")[1]))
        XCTAssertTrue(ScannerPairing.isUpperCaseUUID(fields("pair-qr-ok")[1]))
    }

    func testWindowVectors() {
        for id in ["pair-window-open", "pair-window-last-ms", "pair-window-expired", "pair-secret-reused"] {
            let input = V.item("pairing", id)["input"] as! [String: Any]
            var window = ScannerPairingWindow(openedAt: opened)
            if input["secretUsed"] as! Bool { window.use() }
            let at = opened.addingTimeInterval(Double(input["atMs"] as! Int) / 1000)
            XCTAssertEqual(window.isOpen(at: at), V.item("pairing", id)["expect"] as? String == "handshakeOk", id)
        }
        let normal = V.item("pairing", "pair-normal-identity")["input"] as! [String: Any]
        XCTAssertEqual(ScannerLink.Identity(normal["identity"] as! String), .device(normal["identity"] as! String))
        let pairing = V.item("pairing", "pair-window-open")["input"] as! [String: Any]
        XCTAssertEqual(ScannerLink.Identity(pairing["identity"] as! String), .pairing(deviceId: deriveInput["deviceId"]!))
    }

    func testDeriveVector() {
        let device = privateKey(deriveInput["devicePrivateHex"]!)
        let receiver = privateKey(deriveInput["receiverPrivateHex"]!)
        let devicePub = device.publicKey.rawRepresentation, receiverPub = receiver.publicKey.rawRepresentation
        XCTAssertEqual(devicePub, V.bytes(derive["devicePubHex"] as! String))
        XCTAssertEqual(receiverPub, V.bytes(derive["receiverPubHex"] as! String))
        let secret = V.bytes(deriveInput["secretHex"]!)
        let receiverSide = longTermKey(receiver, theirs: devicePub, devicePub: devicePub, receiverPub: receiverPub, secret: secret)
        let deviceSide = longTermKey(device, theirs: receiverPub, devicePub: devicePub, receiverPub: receiverPub, secret: secret)
        XCTAssertEqual(receiverSide, V.bytes(derive["longTermKeyHex"] as! String))
        XCTAssertEqual(deviceSide, receiverSide)
        XCTAssertEqual(ScannerPairing.checkCode(receiverSide), derive["checkCode"] as? String)
        XCTAssertEqual(ScannerPairing.fingerprint(receiverSide), derive["fingerprint"] as? String)
        XCTAssertEqual(ScannerPairedDevice(id: deriveInput["deviceId"]!, name: "iPhone", key: receiverSide, pairedAt: opened).listName,
                       derive["listName"] as? String)
    }

    func testManInTheMiddleShowsDifferentCodes() {
        let vector = V.item("pairing", "pair-mitm-codes-differ")
        let input = vector["input"] as! [String: String]
        let attacker = privateKey(input["attackerPrivateHex"]!)
        XCTAssertEqual(attacker.publicKey.rawRepresentation, V.bytes(vector["attackerPubHex"] as! String))
        let secret = V.bytes(input["secretHex"]!)
        let device = privateKey(deriveInput["devicePrivateHex"]!), receiver = privateKey(deriveInput["receiverPrivateHex"]!)
        let attackerPub = attacker.publicKey.rawRepresentation
        let phoneSide = longTermKey(device, theirs: attackerPub, devicePub: device.publicKey.rawRepresentation,
                                    receiverPub: attackerPub, secret: secret)
        let receiverSide = longTermKey(receiver, theirs: attackerPub, devicePub: attackerPub,
                                       receiverPub: receiver.publicKey.rawRepresentation, secret: secret)
        XCTAssertEqual(phoneSide, V.bytes(vector["phoneSideKeyHex"] as! String))
        XCTAssertEqual(receiverSide, V.bytes(vector["receiverSideKeyHex"] as! String))
        XCTAssertEqual(ScannerPairing.checkCode(phoneSide), vector["phoneSideCheckCode"] as? String)
        XCTAssertEqual(ScannerPairing.checkCode(receiverSide), vector["receiverSideCheckCode"] as? String)
    }

    /// PAIR-7 on the receiver: each `pair-flow-*` vector's events in, its sends and close out.
    func testReceiverFlowVectors() {
        let flows = V.items("pairing", prefix: "pair-flow-")
        XCTAssertEqual(flows.count, 8)
        for vector in flows {
            let id = vector["id"] as! String
            let input = vector["input"] as! [String: Any]
            guard case .pairing(let deviceId) = ScannerLink.Identity(input["identity"] as! String) else { return XCTFail(id) }
            var flow = ScannerPairingFlow(receiverId: deriveInput["receiverId"]!, identityDeviceId: deviceId,
                                          window: ScannerPairingWindow(secret: V.bytes(deriveInput["secretHex"]!), openedAt: opened),
                                          privateKey: privateKey(deriveInput["receiverPrivateHex"]!))
            var outputs: [String] = []
            for event in input["events"] as! [[String: Any]] {
                let at = opened.addingTimeInterval(Double(event["atMs"] as! Int) / 1000)
                let produced: [ScannerPairingFlow.Output]
                if let phone = event["phone"] {
                    produced = flow.receive(try! JSONSerialization.data(withJSONObject: phone), at: at)
                } else {
                    produced = flow.answer(allow: event["user"] as? String == "allow", at: at)
                }
                outputs += produced.map {
                    switch $0 {
                    case .send(let message): return V.canonical(["send": try! JSONSerialization.jsonObject(with: message.encoded())])
                    case .close: return V.canonical(["close": true])
                    }
                }
            }
            XCTAssertEqual(outputs, (vector["expect"] as! [Any]).map { V.canonical($0) }, id)
        }
    }

    func testPairingFrameVectors() {
        for id in ["frame-pair-hello", "frame-pair-offer", "frame-pair-result"] {
            let vector = V.item("frames", id)
            let body = V.bytes(vector["frameHex"] as! String).dropFirst(4)
            guard case .message(let message) = ScannerPairingMessage.decode(Data(body)) else { return XCTFail(id) }
            XCTAssertEqual(V.canonical(json: message.encoded()), V.canonical(vector["message"]!), id)
        }
        XCTAssertEqual(ScannerPairingMessage.decode(Data("{}".utf8)), .malformed)
        XCTAssertEqual(ScannerPairingMessage.decode(Data(#"{"v":1,"type":"record"}"#.utf8)), .other(type: "record"))
    }

    /// PAIR-6, PAIR-8: a device is kept under its id, replaced on pairing
    /// again, and removing it touches no other item.
    func testKeychainKeepsAndRemovesOnlyItsOwnItems() {
        let store = ScannerPairingKeychain(service: "io.github.qaws81877.fixdock.tests.\(UUID().uuidString)")
        let other = ScannerPairingKeychain(service: store.service + ".other")
        defer {
            for device in store.devices() { store.remove(deviceId: device.id) }
            for device in other.devices() { other.remove(deviceId: device.id) }
        }
        let first = ScannerPairedDevice(id: deriveInput["deviceId"]!, name: "iPhone", key: Data(repeating: 1, count: 32), pairedAt: opened)
        let second = ScannerPairedDevice(id: "B2C3D4E5-0005-4000-8000-000000000005", name: "iPhone", key: Data(repeating: 2, count: 32),
                                         pairedAt: opened.addingTimeInterval(1))
        XCTAssertTrue(store.save(first))
        XCTAssertTrue(store.save(second))
        XCTAssertTrue(other.save(first))
        XCTAssertEqual(store.devices(), [first, second])
        let again = ScannerPairedDevice(id: first.id, name: "iPhone", key: Data(repeating: 3, count: 32), pairedAt: opened)
        XCTAssertTrue(store.save(again))
        XCTAssertEqual(store.devices(), [again, second])
        XCTAssertTrue(store.remove(deviceId: first.id))
        XCTAssertEqual(store.devices(), [second])
        XCTAssertEqual(other.devices(), [first])
    }
}
