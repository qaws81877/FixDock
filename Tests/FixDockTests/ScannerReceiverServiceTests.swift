// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// The scanner receiver tool: its listener follows the install and the switch
// (DIS-5), a pause keeps the listener and types nothing, records are judged
// in order with their progress kept across a restart, and what it logs and
// reports carries no value. The listener runs on this Mac without Bonjour,
// and this Mac's typing conditions are a fixture. Every wait is for an event,
// bounded by a timeout.

import Combine
import CoreGraphics
import Foundation
import Network
import XCTest
@testable import FixDock

private final class CountingSink: ScannerKeySink {
    private(set) var events: [CGEvent] = []
    func post(_ event: CGEvent) { events.append(event) }
}

/// The link logs from its own queue.
private final class LogLines {
    private let lock = NSLock()
    private var lines: [String] = []

    func add(_ line: String) { lock.withLock { lines.append(line) } }
    var all: [String] { lock.withLock { lines } }
}

private let session = "5E0C0000-0003-4000-8000-000000000003"
private let device = "A1B2C3D4-0001-4000-8000-000000000001"
private let scanned = [ScannerLinkField(kind: "part", value: "TEST-0001"),
                       ScannerLinkField(kind: "serial", value: "ABCD1234EF17")]

final class ScannerReceiverServiceTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite = ""
    private var directory: URL!
    private var sink: CountingSink!
    private var logs: LogLines!
    private var accessibility = true
    private var front: ScannerReceiverService.FrontApp?
    private var watching: [AnyCancellable] = []

    override func setUp() {
        suite = "io.github.qaws81877.fixdock.tests.receiver.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        sink = CountingSink()
        logs = LogLines()
        accessibility = true
        front = ScannerReceiverService.FrontApp(bundleID: "com.example.sheet", name: "Sheet", processID: 1)
        defaults.set(["com.example.sheet"], forKey: DefaultsKey.scannerReceiverAllowedApps)
    }

    override func tearDown() {
        watching.removeAll()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    private var sessionsURL: URL { directory.appendingPathComponent("sessions.json") }

    /// A service on this test's defaults, files and fixture, its listener
    /// stopped after the test. Its Keychain service is never written, so it
    /// has no paired device.
    private func makeService() -> ScannerReceiverService {
        let system = ScannerReceiverService.System(
            conditions: { [unowned self] receiving, paused, allowed, inPlace in
                ScannerTypingConditions(receiving: receiving, paused: paused, sessionOnScreen: true, screenLocked: false,
                                        secureInput: false, accessibility: accessibility, frontAppAllowed: allowed,
                                        focusInPlace: inPlace, modifiersHeld: false)
            },
            frontApp: { [unowned self] in front },
            focus: { { _, _, _ in true } },
            sink: sink,
            after: { _, work in work() })
        let service = ScannerReceiverService(defaults: defaults, keychain: ScannerPairingKeychain(service: suite),
                                             sessionsURL: sessionsURL, system: system, advertise: false,
                                             log: { [logs] line in logs!.add(line) })
        addTeardownBlock { [defaults] in
            defaults?.set(false, forKey: DefaultsKey.scannerReceiverEnabled)
            service.syncWithPreferences()
        }
        return service
    }

    private func set(installed: Bool? = nil, on: Bool? = nil, paused: Bool? = nil) {
        if let installed { defaults.set(installed, forKey: AppFeature.scannerReceiver.availabilityKey) }
        if let on { defaults.set(on, forKey: DefaultsKey.scannerReceiverEnabled) }
        if let paused { defaults.set(paused, forKey: DefaultsKey.scannerReceiverPaused) }
    }

    /// Syncs and waits for the listener's port.
    private func startListening(_ service: ScannerReceiverService) -> UInt16? {
        let up = expectation(description: "listening")
        service.$port.compactMap { $0 }.first().sink { _ in up.fulfill() }.store(in: &watching)
        service.syncWithPreferences()
        wait(for: [up], timeout: 5)
        return service.port
    }

    /// Whether a TCP connection to the port on this Mac is accepted.
    private func accepts(_ port: UInt16) -> Bool {
        let connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        let settled = expectation(description: "connection settled")
        var ready = false
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                ready = true
                settled.fulfill()
            case .waiting, .failed:
                settled.fulfill()
            default:
                break
            }
        }
        connection.start(queue: .main)
        wait(for: [settled], timeout: 5)
        connection.stateUpdateHandler = nil
        connection.cancel()
        return ready
    }

    private func record(_ service: ScannerReceiverService, seq: Int, fields: [ScannerLinkField] = scanned) -> ScannerLinkMessage? {
        let answered = expectation(description: "reply to \(seq)")
        var reply: ScannerLinkMessage?
        service.linkRecord(device: device, session: session, seq: seq, fields: fields) {
            reply = $0
            answered.fulfill()
        }
        wait(for: [answered], timeout: 5)
        return reply
    }

    private func nack(_ seq: Int, _ reason: ScannerLinkNackReason) -> ScannerLinkMessage {
        .nack(session: session, seq: seq, reason: reason, expectedSeq: nil, versions: nil)
    }

    // MARK: Install, switch, pause

    func testTheListenerFollowsTheInstallAndTheSwitch() throws {
        let service = makeService()
        set(installed: false, on: true)
        service.syncWithPreferences()
        XCTAssertFalse(service.isRunning, "not installed: no listener, whatever the switch")

        set(installed: true, on: false)
        service.syncWithPreferences()
        XCTAssertFalse(service.isRunning, "installed with the switch off: no listener")
        XCTAssertEqual(service.status, .off)

        for (name, turnOff) in [("uninstall", { self.set(installed: false) }), ("switch off", { self.set(on: false) })] {
            set(installed: true, on: true)
            let port = try XCTUnwrap(startListening(service), "installed and on: listening")
            XCTAssertTrue(accepts(port), "the listener takes connections before the \(name)")
            let closed = expectation(description: "closed after the \(name)")
            service.$port.dropFirst().first { $0 == nil }.sink { _ in closed.fulfill() }.store(in: &watching)
            turnOff()
            service.syncWithPreferences()
            XCTAssertFalse(service.isRunning)
            wait(for: [closed], timeout: 5)
            XCTAssertFalse(accepts(port), "after the \(name) the listener is closed")
            XCTAssertEqual(service.status, .off)
        }
    }

    func testAPauseKeepsTheListenerAndTypesNothing() throws {
        let service = makeService()
        set(installed: true, on: true, paused: true)
        let port = try XCTUnwrap(startListening(service))
        XCTAssertEqual(service.status, .paused)
        XCTAssertEqual(service.linkWelcome(device: device, session: session).state, .paused)

        XCTAssertEqual(record(service, seq: 1), nack(1, .paused))
        XCTAssertTrue(sink.events.isEmpty, "nothing typed while paused")
        XCTAssertTrue(accepts(port), "the listener stays up while paused")
        XCTAssertEqual(service.linkWelcome(device: device, session: session).lastSeq, 0, "a refused record uses no number")

        set(paused: false)
        service.syncWithPreferences()
        XCTAssertEqual(service.status, .noDevice)
        XCTAssertEqual(record(service, seq: 1), .ack(session: session, seq: 1, result: .typed, app: "Sheet"))
        XCTAssertEqual(sink.events.filter { $0.type == .keyDown }.count, 4, "value, Tab, value, Return")
        XCTAssertEqual(service.linkWelcome(device: device, session: session).lastSeq, 1)
    }

    func testRecordsGoOnlyToAnAllowedApp() {
        let service = makeService()
        set(installed: true, on: true)
        defaults.set([String](), forKey: DefaultsKey.scannerReceiverAllowedApps)
        service.syncWithPreferences()
        XCTAssertEqual(record(service, seq: 1), nack(1, .focusBlocked), "an empty list types nowhere")
        XCTAssertTrue(sink.events.isEmpty)

        defaults.set(true, forKey: DefaultsKey.scannerReceiverAllowAllApps)
        XCTAssertEqual(record(service, seq: 1), .ack(session: session, seq: 1, result: .typed, app: "Sheet"))
        XCTAssertFalse(sink.events.isEmpty)
    }

    func testProgressSurvivesARestart() {
        set(installed: true, on: true)
        let first = makeService()
        first.syncWithPreferences()
        XCTAssertEqual(record(first, seq: 1), .ack(session: session, seq: 1, result: .typed, app: "Sheet"))
        set(on: false)
        first.syncWithPreferences()
        let typed = sink.events.count

        set(on: true)
        let second = makeService()
        second.syncWithPreferences()
        XCTAssertEqual(second.linkWelcome(device: device, session: session).lastSeq, 1)
        XCTAssertEqual(record(second, seq: 1), .ack(session: session, seq: 1, result: .duplicate, app: nil))
        XCTAssertEqual(sink.events.count, typed, "a duplicate is never typed again")
    }

    func testStatusSaysWhatTheReceiverIsDoing() {
        XCTAssertEqual(ScannerReceiverStatus(receiving: false, accessibility: false, paused: true, connected: "iPhone 1A2B"), .off)
        XCTAssertEqual(ScannerReceiverStatus(receiving: true, accessibility: false, paused: true, connected: nil), .needsPermission)
        XCTAssertEqual(ScannerReceiverStatus(receiving: true, accessibility: true, paused: true, connected: "iPhone 1A2B"), .paused)
        XCTAssertEqual(ScannerReceiverStatus(receiving: true, accessibility: true, paused: false, connected: "iPhone 1A2B"),
                       .connected("iPhone 1A2B"))
        XCTAssertEqual(ScannerReceiverStatus(receiving: true, accessibility: true, paused: false, connected: nil), .noDevice)

        let service = makeService()
        set(installed: true, on: true)
        accessibility = false
        service.syncWithPreferences()
        XCTAssertEqual(service.status, .needsPermission)
        XCTAssertEqual(record(service, seq: 1), nack(1, .noPermission))
    }

    // MARK: No value anywhere but the field

    func testNoValueReachesTheLogTheReportOrTheSessionsFile() throws {
        let service = makeService()
        set(installed: true, on: true)
        service.syncWithPreferences()
        XCTAssertEqual(record(service, seq: 1), .ack(session: session, seq: 1, result: .typed, app: "Sheet"))
        XCTAssertEqual(record(service, seq: 2, fields: [ScannerLinkField(kind: "serial", value: "=SUM(A1)")]), nack(2, .invalid))

        let stored = String(decoding: try Data(contentsOf: sessionsURL), as: UTF8.self)
        for text in logs.all + [service.diagnosticsLine, stored] {
            for value in ["TEST-0001", "ABCD1234EF17", "SUM"] {
                XCTAssertFalse(text.contains(value), "\(value) in: \(text)")
            }
        }
        XCTAssertTrue(logs.all.contains("scanner receiver: record typed, 2 fields, 9+12 bytes"), "results and lengths are logged")
    }
}
