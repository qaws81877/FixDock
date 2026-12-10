// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// link/*: the scanner receiver's listener on this Mac's loopback, with a
// test client in the phone's place. The paired key is the protocol vectors'
// `sec-linked-psk`, read from Tools/scanner-link at run time. Every wait is
// for an event, bounded by a timeout.

import CryptoKit
import Foundation
import Network
import Security
import XCTest
@testable import FixDock

private enum Vectors {
    static var root: [String: Any] { ScannerLinkVectors.root }

    static func item(_ array: String, _ id: String) -> [String: Any] {
        ScannerLinkVectors.item(array, id)
    }

    static func bytes(_ hex: String) -> Data {
        ScannerLinkVectors.bytes(hex)
    }

    static let device = item("channel", "sec-linked-psk")["pskIdentity"] as! String
    static let key = bytes(item("channel", "sec-linked-psk")["pskHex"] as! String)
    static var wrongKey: Data {
        var flipped = key
        flipped[flipped.count - 1] ^= 0x01
        return flipped
    }
    static let otherDevice = "B2C3D4E5-0005-4000-8000-000000000005"
    static let otherKey = Data(repeating: 0x5A, count: 32)
    static let session = "5E0C0000-0003-4000-8000-000000000003"
    static let receiver = ScannerLinkPeer(id: "F00DCAFE-0002-4000-8000-000000000002", name: "FixDock-0427", app: "FixDock 1.0.0")
}

/// Waits for a value that arrives on another queue.
private final class Inbox<Value> {
    private let lock = NSCondition()
    private var values: [Value] = []

    func put(_ value: Value) {
        lock.lock()
        values.append(value)
        lock.signal()
        lock.unlock()
    }

    /// The first value matching `match`, removed, or nil after `timeout`.
    func take(timeout: TimeInterval = 5, where match: (Value) -> Bool = { _ in true }) -> Value? {
        let deadline = Date().addingTimeInterval(timeout)
        lock.lock()
        defer { lock.unlock() }
        while true {
            if let index = values.firstIndex(where: match) { return values.remove(at: index) }
            if !lock.wait(until: deadline) { return nil }
        }
    }

    var all: [Value] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

private final class FakeReceiver: ScannerReceiverLinkDelegate {
    let welcomes = Inbox<String>()
    let records = Inbox<(device: String, seq: Int, fields: [ScannerLinkField])>()

    func linkWelcome(device: String, session: String) -> ScannerLinkWelcome {
        welcomes.put(device)
        return ScannerLinkWelcome(state: .ready, lastSeq: 11, output: ScannerLinkOutput(fieldKey: .tab, endKey: .enter))
    }

    func linkRecord(device: String, session: String, seq: Int, fields: [ScannerLinkField],
                    reply: @escaping (ScannerLinkMessage) -> Void) {
        records.put((device, seq, fields))
        reply(.ack(session: session, seq: seq, result: .typed, app: "TextEdit"))
    }

    let offers = Inbox<(offer: ScannerPairingFlow.Offer, answer: (Bool) -> Void)>()
    let finished = Inbox<(result: ScannerPairingMessage.Result, device: ScannerPairedDevice?)>()

    func linkPairingOffer(_ offer: ScannerPairingFlow.Offer, answer: @escaping (Bool) -> Void) {
        offers.put((offer, answer))
    }

    func linkPairingFinished(_ result: ScannerPairingMessage.Result, device: ScannerPairedDevice?) {
        finished.put((result, device))
    }
}

/// The phone's side: a connection and the frames it reads.
private final class TestClient {
    enum Event: Equatable {
        case message(ScannerLinkMessage)
        case pairing(ScannerPairingMessage)
        case closed
    }

    let connection: NWConnection
    let events = Inbox<Event>()
    private let queue = DispatchQueue(label: "scanner link test client")
    private var reader = ScannerLinkFrameReader()

    init(port: UInt16, parameters: NWParameters) {
        connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: parameters)
    }

    static func psk(identity: String = Vectors.device, key: Data = Vectors.key,
                    suite: UInt16 = ScannerLink.cipherSuite, resumption: Bool = false) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_tls_resumption_enabled(options, resumption)
        sec_protocol_options_set_tls_tickets_enabled(options, resumption)
        sec_protocol_options_add_pre_shared_key(options, dispatchData(key), dispatchData(Data(identity.utf8)))
        sec_protocol_options_append_tls_ciphersuite(options, tls_ciphersuite_t(rawValue: suite)!)
        return NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
    }

    private static func dispatchData(_ data: Data) -> __DispatchData {
        data.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData
    }

    /// True once the connection is ready (TCP, or TLS when it has TLS).
    func connect() -> Bool {
        let state = Inbox<Bool>()
        connection.stateUpdateHandler = { [weak self] update in
            switch update {
            case .ready: state.put(true)
            case .failed, .waiting: state.put(false)
            case .cancelled: self?.events.put(.closed)
            default: break
            }
        }
        connection.start(queue: queue)
        guard state.take() == true else {
            connection.cancel()
            return false
        }
        read()
        return true
    }

    private func read() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, let bodies = try? self.reader.append(data) {
                for body in bodies {
                    if case .message(let message) = ScannerLinkMessage.decode(body) { self.events.put(.message(message)) }
                    if case .message(let message) = ScannerPairingMessage.decode(body) { self.events.put(.pairing(message)) }
                }
            }
            if isComplete || error != nil { return self.events.put(.closed) }
            self.read()
        }
    }

    func send(_ message: ScannerLinkMessage) {
        sendRaw(ScannerLinkFrame.encode(message.encoded()))
    }

    func sendRaw(_ bytes: Data) {
        connection.send(content: bytes, completion: .contentProcessed { _ in })
    }

    /// The next message or close, skipping `ping` unless asked for.
    func next(timeout: TimeInterval = 5, keepPings: Bool = false) -> Event? {
        events.take(timeout: timeout) { keepPings || $0 != .message(.ping) }
    }

    func hello(device: String = Vectors.device, v: Int = 1) {
        send(.hello(v: v, minV: 1, device: ScannerLinkPeer(id: device, name: "iPhone", app: "ScannerApp 1.0"),
                    session: Vectors.session, nextSeq: 12))
    }

    func record(_ seq: Int) {
        send(.record(session: Vectors.session, seq: seq, id: "9B1D0000-0004-4000-8000-000000000004",
                     fields: [ScannerLinkField(kind: "part", value: "TEST-0001"), ScannerLinkField(kind: "serial", value: "ABCD1234EFGH")],
                     capturedAt: "2026-12-10T05:12:44Z"))
    }

    deinit { connection.cancel() }
}

final class ScannerLinkNetworkTests: XCTestCase {
    private var receiver: FakeReceiver!
    private var link: ScannerReceiverLink!
    private var ports: Inbox<UInt16?>!
    private var logs: Inbox<String>!
    private var clock = Date(timeIntervalSince1970: 1_000_000)
    private let clockLock = NSLock()

    override func tearDown() {
        link?.stop()
        link = nil
        super.tearDown()
    }

    private func now() -> Date {
        clockLock.lock()
        defer { clockLock.unlock() }
        return clock
    }

    private func advance(_ seconds: TimeInterval) {
        clockLock.lock()
        clock += seconds
        clockLock.unlock()
    }

    /// Starts a listener on loopback with `keys` and returns its port.
    private func listen(keys: [String: Data] = [Vectors.device: Vectors.key],
                        timing: ScannerReceiverLink.Timing = ScannerReceiverLink.Timing()) -> UInt16 {
        receiver = FakeReceiver()
        ports = Inbox()
        logs = Inbox()
        link = ScannerReceiverLink(receiver: Vectors.receiver, delegate: receiver, advertise: false, timing: timing,
                                   now: { [unowned self] in self.now() }, log: { [logs] in logs?.put($0) })
        link.onListening = { [ports] in ports?.put($0) }
        link.start(keys: keys)
        guard let port = nextPort() else {
            XCTFail("the listener did not start")
            return 0
        }
        return port
    }

    /// The port the listener reports next, when it starts or reopens.
    private func nextPort() -> UInt16? {
        let reported: UInt16?? = ports.take()
        return reported.flatMap { $0 }
    }

    private func client(_ port: UInt16, _ parameters: NWParameters = TestClient.psk()) -> TestClient {
        TestClient(port: port, parameters: parameters)
    }

    /// A paired client after `hello` and its `welcome`.
    private func linked(_ port: UInt16, device: String = Vectors.device, key: Data = Vectors.key) -> TestClient {
        let phone = client(port, TestClient.psk(identity: device, key: key))
        XCTAssertTrue(phone.connect())
        phone.hello(device: device)
        guard case .message(.welcome) = phone.next() else {
            XCTFail("no welcome")
            return phone
        }
        return phone
    }

    private func assertNothingReachedTheReceiver(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(receiver.welcomes.all.isEmpty && receiver.records.all.isEmpty, file: file, line: line)
    }

    // MARK: link/*

    func testPairedKeyConnectsAndRecordsReachTheReceiver() {
        let port = listen()
        let phone = client(port)
        XCTAssertTrue(phone.connect())
        phone.hello()
        XCTAssertEqual(phone.next(), .message(.welcome(receiver: Vectors.receiver, state: .ready, lastSeq: 11,
                                                         output: ScannerLinkOutput(fieldKey: .tab, endKey: .enter))))
        XCTAssertEqual(receiver.welcomes.take(), Vectors.device)
        phone.record(12)
        XCTAssertEqual(phone.next(), .message(.ack(session: Vectors.session, seq: 12, result: .typed, app: "TextEdit")))
        let record = receiver.records.take()
        XCTAssertEqual(record?.device, Vectors.device)
        XCTAssertEqual(record?.fields.map(\.value), ["TEST-0001", "ABCD1234EFGH"])
        XCTAssertFalse(logs.all.contains { $0.contains("TEST-0001") || $0.contains("ABCD1234EFGH") }, "\(logs.all)")
    }

    func testWrongKeyFailsTheHandshake() {
        let port = listen()
        XCTAssertFalse(client(port, TestClient.psk(key: Vectors.wrongKey)).connect())
        assertNothingReachedTheReceiver()
    }

    func testUnknownDeviceFailsTheHandshake() {
        let port = listen()
        XCTAssertFalse(client(port, TestClient.psk(identity: Vectors.otherDevice, key: Vectors.otherKey)).connect())
        assertNothingReachedTheReceiver()
    }

    func testClientWithoutAKeyFailsTheHandshake() {
        let port = listen()
        XCTAssertFalse(client(port, NWParameters(tls: NWProtocolTLS.Options(), tcp: NWProtocolTCP.Options())).connect())
        assertNothingReachedTheReceiver()
    }

    func testPlainTCPIsClosedWithoutAReply() {
        let port = listen()
        let phone = client(port, .tcp)
        XCTAssertTrue(phone.connect(), "TCP itself connects")
        phone.hello()
        XCTAssertEqual(phone.next(), .closed)
        assertNothingReachedTheReceiver()
    }

    func testAnotherSuiteIsClosedBeforeAnythingIsRead() {
        let port = listen()
        let phone = client(port, TestClient.psk(suite: 0x00A8))
        if phone.connect() {
            phone.hello()
            XCTAssertEqual(phone.next(), .closed)
        }
        assertNothingReachedTheReceiver()
        XCTAssertNotNil(logs.take { $0.contains("suite 0x00A8") }, "\(logs.all)")
    }

    func testPairingIdentityIsRefusedWithoutAPairingWindow() {
        let port = listen()
        XCTAssertFalse(client(port, TestClient.psk(identity: "pair:" + Vectors.device)).connect())
        assertNothingReachedTheReceiver()
    }

    /// A client that offers to resume its last session still needs the key.
    func testResumingASessionDoesNotSkipTheKey() {
        let port = listen()
        let first = client(port, TestClient.psk(resumption: true))
        XCTAssertTrue(first.connect())
        first.connection.cancel()
        XCTAssertFalse(client(port, TestClient.psk(key: Vectors.wrongKey, resumption: true)).connect())
        XCTAssertTrue(client(port, TestClient.psk(resumption: true)).connect())
    }

    func testRemovedDeviceIsDroppedAndThenRefused() {
        let port = listen()
        let phone = linked(port)
        link.setKeys([:])
        XCTAssertEqual(phone.next(), .closed)
        guard let reopened = nextPort() else { return XCTFail("the listener did not reopen") }
        XCTAssertFalse(client(reopened).connect())
        XCTAssertTrue(receiver.records.all.isEmpty)
    }

    func testAddedDeviceConnectsAndOpenConnectionsStay() {
        let port = listen()
        let phone = linked(port)
        link.setKeys([Vectors.device: Vectors.key, Vectors.otherDevice: Vectors.otherKey])
        guard let reopened = nextPort() else { return XCTFail("the listener did not reopen") }
        XCTAssertNotNil(linked(reopened, device: Vectors.otherDevice, key: Vectors.otherKey))
        phone.send(.ping)
        XCTAssertEqual(phone.next(keepPings: true), .message(.pong))
    }

    func testSecondDeviceGetsBusyUntilTheFirstLeaves() {
        let port = listen(keys: [Vectors.device: Vectors.key, Vectors.otherDevice: Vectors.otherKey])
        let first = linked(port)
        let second = linked(port, device: Vectors.otherDevice, key: Vectors.otherKey)
        first.record(12)
        XCTAssertEqual(first.next(), .message(.ack(session: Vectors.session, seq: 12, result: .typed, app: "TextEdit")))
        second.record(1)
        XCTAssertEqual(second.next(), .message(.nack(session: Vectors.session, seq: 1, reason: .busy, expectedSeq: nil, versions: nil)))
        first.send(.bye(reason: nil))
        XCTAssertEqual(first.next(), .closed)
        second.record(1)
        XCTAssertEqual(second.next(), .message(.ack(session: Vectors.session, seq: 1, result: .typed, app: "TextEdit")))
        XCTAssertEqual(receiver.records.all.map(\.device), [Vectors.device, Vectors.otherDevice])
    }

    func testStopClosesTheListenerAndEveryConnection() {
        let port = listen()
        let phone = linked(port)
        link.stop()
        XCTAssertEqual(phone.next(), .closed)
        XCTAssertFalse(client(port).connect())
    }

    func testMalformedMessageClosesWithoutAReply() {
        let port = listen()
        let phone = linked(port)
        phone.sendRaw(ScannerLinkFrame.encode(Data("{}".utf8)))
        XCTAssertEqual(phone.next(), .closed)
        XCTAssertTrue(receiver.records.all.isEmpty)
    }

    func testHeaderOverTheLimitCloses() {
        let port = listen()
        let phone = linked(port)
        phone.sendRaw(Data([0x00, 0x00, 0x20, 0x01]))
        XCTAssertEqual(phone.next(), .closed)
    }

    func testUnsupportedVersionGetsNackVersionThenCloses() {
        let port = listen()
        let phone = client(port)
        XCTAssertTrue(phone.connect())
        phone.hello(v: 2)
        XCTAssertEqual(phone.next(), .message(.versionNack(session: Vectors.session)))
        XCTAssertEqual(phone.next(), .closed)
        assertNothingReachedTheReceiver()
    }

    func testHelloWithAnotherIdCloses() {
        let port = listen()
        let phone = client(port)
        XCTAssertTrue(phone.connect())
        phone.hello(device: Vectors.otherDevice)
        XCTAssertEqual(phone.next(), .closed)
        assertNothingReachedTheReceiver()
    }

    func testPairingMessageOnALinkedConnectionIsIgnored() {
        let port = listen()
        let phone = linked(port)
        let frame = Vectors.item("frames", "frame-pair-message-on-linked-connection-ignored")
        phone.sendRaw(Vectors.bytes(frame["frameHex"] as! String))
        phone.send(.ping)
        XCTAssertEqual(phone.next(keepPings: true), .message(.pong))
    }

    func testQuietConnectionIsPingedAndClosedWithoutPong() {
        let port = listen(timing: ScannerReceiverLink.Timing(pingAfterQuiet: 0.2, pongTimeout: 0.2, handshake: 10))
        let answering = linked(port)
        XCTAssertEqual(answering.next(keepPings: true), .message(.ping))
        answering.send(.pong)
        XCTAssertEqual(answering.next(keepPings: true), .message(.ping), "still up after a pong")
        XCTAssertEqual(answering.next(keepPings: true), .closed, "no pong to the second ping")
    }

    func testRepeatedFailedHandshakesRefuseNewConnectionsForAMinute() {
        let port = listen()
        for attempt in 1...(ScannerReceiverLink.failedHandshakesAllowed + 1) {
            XCTAssertFalse(client(port, TestClient.psk(key: Vectors.wrongKey)).connect())
            XCTAssertNotNil(logs.take { $0 == "scanner link: closed (handshake failed)" }, "attempt \(attempt)")
        }
        XCTAssertFalse(client(port).connect(), "refused while throttled, even with the key")
        advance(ScannerReceiverLink.throttleWindow)
        XCTAssertTrue(client(port).connect())
    }

    // MARK: pairing/*

    /// A phone that read the QR: its `pair:` connection with the one-time secret.
    private func pairingClient(_ port: UInt16, _ window: ScannerPairingWindow) -> TestClient {
        client(port, TestClient.psk(identity: "pair:" + Vectors.device, key: window.secret))
    }

    /// A pairing window and the reopened listener's port.
    private func openPairing() -> (window: ScannerPairingWindow, port: UInt16)? {
        let window = link.openPairing()
        guard let port = nextPort() else { return nil }
        return (window, port)
    }

    /// `pairHello` up to the receiver's `pairOffer`: the phone's side of the
    /// key, the offer the person sees and the answer to give it.
    private func offered(_ phone: TestClient, _ window: ScannerPairingWindow)
        -> (key: Data, offer: ScannerPairingFlow.Offer, answer: (Bool) -> Void)? {
        let phoneKey = Curve25519.KeyAgreement.PrivateKey()
        let devicePub = phoneKey.publicKey.rawRepresentation
        phone.sendRaw(ScannerLinkFrame.encode(ScannerPairingMessage.hello(
            deviceId: Vectors.device, name: "iPhone", devicePub: ScannerPairing.base64url(devicePub)).encoded()))
        guard case .pairing(.offer(let receiverId, let receiverPub)) = phone.next(),
              let receiverPubData = ScannerPairing.data(base64url: receiverPub),
              let theirs = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: receiverPubData),
              let shared = try? phoneKey.sharedSecretFromKeyAgreement(with: theirs),
              let (offer, answer) = receiver.offers.take() else { return nil }
        XCTAssertEqual(receiverId, Vectors.receiver.id)
        let key = ScannerPairing.longTermKey(shared: shared, secret: window.secret, deviceId: Vectors.device,
                                             receiverId: Vectors.receiver.id, devicePub: devicePub, receiverPub: receiverPubData)
        return (key, offer, answer)
    }

    func testAllowedPairingGivesALongTermKeyThatConnects() {
        _ = listen(keys: [:])
        guard let (window, port) = openPairing() else { return XCTFail("the listener did not reopen with the secret") }
        let phone = pairingClient(port, window)
        XCTAssertTrue(phone.connect())
        XCTAssertNotNil(nextPort(), "the listener reopens without the used secret")
        guard let (key, offer, answer) = offered(phone, window) else { return XCTFail("no offer") }
        XCTAssertEqual(offer.key, key, "both ends derive the same key")
        XCTAssertEqual(offer.checkCode, ScannerPairing.checkCode(key), "both screens show the same code")
        XCTAssertEqual(offer.fingerprint, ScannerPairing.fingerprint(key))
        answer(true)
        XCTAssertEqual(phone.next(), .pairing(.result(.allowed)))
        XCTAssertEqual(phone.next(), .closed)
        guard let finished = receiver.finished.take(), let device = finished.device else { return XCTFail("nothing to keep") }
        XCTAssertEqual(finished.result, .allowed)
        XCTAssertEqual(device.id, Vectors.device)
        XCTAssertEqual(device.key, key)
        XCTAssertFalse(logs.all.contains { $0.contains(offer.checkCode) }, "\(logs.all)")
        link.setKeys([device.id: device.key])
        guard let reopened = nextPort() else { return XCTFail("the listener did not reopen with the new key") }
        _ = linked(reopened, key: key)
        XCTAssertEqual(receiver.welcomes.take(), Vectors.device)
    }

    func testDeniedPairingKeepsNothing() {
        _ = listen(keys: [:])
        guard let (window, port) = openPairing() else { return XCTFail("the listener did not reopen") }
        let phone = pairingClient(port, window)
        XCTAssertTrue(phone.connect())
        guard let (_, _, answer) = offered(phone, window) else { return XCTFail("no offer") }
        answer(false)
        XCTAssertEqual(phone.next(), .pairing(.result(.denied)))
        XCTAssertEqual(phone.next(), .closed)
        XCTAssertEqual(receiver.finished.take()?.device, .some(nil))
    }

    func testClosingTheQRDeniesAPairingInProgress() {
        _ = listen(keys: [:])
        guard let (window, port) = openPairing() else { return XCTFail("the listener did not reopen") }
        let phone = pairingClient(port, window)
        XCTAssertTrue(phone.connect())
        XCTAssertNotNil(offered(phone, window))
        link.closePairing()
        XCTAssertEqual(phone.next(), .pairing(.result(.denied)))
        XCTAssertEqual(phone.next(), .closed)
        XCTAssertEqual(receiver.finished.take()?.result, .denied)
    }

    func testPhoneLeavingBeforeTheResultEndsThePairing() {
        _ = listen(keys: [:])
        guard let (window, port) = openPairing() else { return XCTFail("the listener did not reopen") }
        let phone = pairingClient(port, window)
        XCTAssertTrue(phone.connect())
        XCTAssertNotNil(offered(phone, window))
        phone.connection.cancel()
        let finished = receiver.finished.take()
        XCTAssertEqual(finished?.result, .denied)
        XCTAssertNil(finished?.device ?? nil)
    }

    /// G16: the secret opens one handshake; the listener drops it after that.
    func testSecretIsUsedUpByItsFirstHandshake() {
        _ = listen(keys: [:])
        guard let (window, port) = openPairing() else { return XCTFail("the listener did not reopen") }
        XCTAssertTrue(pairingClient(port, window).connect())
        guard let reopened = nextPort() else { return XCTFail("the listener kept the used secret") }
        XCTAssertFalse(pairingClient(reopened, window).connect())
    }

    func testSecretIsRefusedOnceTheWindowIsOver() {
        _ = listen(keys: [:])
        guard let (window, port) = openPairing() else { return XCTFail("the listener did not reopen") }
        advance(ScannerPairing.window)
        XCTAssertFalse(pairingClient(port, window).connect())
        XCTAssertTrue(receiver.offers.all.isEmpty)
    }

    func testAllowingAfterTheWindowIsOverIsExpired() {
        _ = listen(keys: [:])
        guard let (window, port) = openPairing() else { return XCTFail("the listener did not reopen") }
        let phone = pairingClient(port, window)
        XCTAssertTrue(phone.connect())
        guard let (_, _, answer) = offered(phone, window) else { return XCTFail("no offer") }
        advance(ScannerPairing.window)
        answer(true)
        XCTAssertEqual(phone.next(), .pairing(.result(.expired)))
        XCTAssertEqual(phone.next(), .closed)
        let finished = receiver.finished.take()
        XCTAssertEqual(finished?.result, .expired)
        XCTAssertNil(finished?.device ?? nil)
    }

    // MARK: Discovery (DIS-1 … DIS-3) and timers (MSG-9)

    func testDiscoveryAndTimerVectors() {
        XCTAssertEqual(ScannerLink.serviceType, Vectors.item("discovery", "dis-service-type")["serviceType"] as? String)
        for id in ["dis-name-ok", "dis-name-three-digits", "dis-name-hex", "dis-name-computer-name"] {
            let vector = Vectors.item("discovery", id)
            XCTAssertEqual(ScannerLink.isValidInstanceName(vector["input"] as! String), vector["expect"] as? Bool, id)
        }
        XCTAssertTrue((0..<200).allSatisfy { _ in ScannerLink.isValidInstanceName(ScannerLink.instanceName()) })
        XCTAssertEqual(ScannerLink.instanceName(digits: 7), "FixDock-0007")
        let txt = Vectors.item("discovery", "dis-txt")
        XCTAssertEqual(ScannerLink.txtRecord(receiverId: txt["receiverId"] as! String), Vectors.bytes(txt["txtHex"] as! String))
        let limits = Vectors.root["limits"] as! [String: Int]
        XCTAssertEqual(Int(ScannerLink.pingAfterQuiet * 1000), limits["pingAfterQuietMs"])
        XCTAssertEqual(Int(ScannerLink.pongTimeout * 1000), limits["pongTimeoutMs"])
    }
}
