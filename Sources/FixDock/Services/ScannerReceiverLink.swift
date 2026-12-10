// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation
import Network
import Security

/// What the link needs from the receiver above it. Called on the link's queue.
protocol ScannerReceiverLinkDelegate: AnyObject {
    /// SEQ-2: what `welcome` tells a device about one of its sessions.
    func linkWelcome(device: String, session: String) -> ScannerLinkWelcome
    /// A record from the device whose records are taken now (PAIR-9). Call
    /// `reply` once, from any thread, with the `ack` or `nack` for it.
    func linkRecord(device: String, session: String, seq: Int, fields: [ScannerLinkField],
                    reply: @escaping (ScannerLinkMessage) -> Void)
    /// PAIR-5: the codes to compare. Call `answer` once with the person's
    /// Allow (true) or Deny, from any thread.
    func linkPairingOffer(_ offer: ScannerPairingFlow.Offer, answer: @escaping (Bool) -> Void)
    /// PAIR-6, PAIR-7: how pairing ended, with the device to keep when allowed.
    func linkPairingFinished(_ result: ScannerPairingMessage.Result, device: ScannerPairedDevice?)
}

struct ScannerLinkWelcome: Equatable {
    let state: ScannerLinkState
    let lastSeq: Int
    let output: ScannerLinkOutput
}

/// The receiver's end of scanner link v1: a Bonjour-advertised TCP listener
/// that speaks only TLS 1.2 with a pre-shared key, one per paired device.
///
/// - The PSK selection block is the gate: it names the key for a paired
///   device's id and refuses every other identity, so an unknown or removed
///   device fails in the handshake.
/// - A connection is read only after `ready` shows the pinned suite on TLS
///   1.2 and an identity the selection block chose. Anything else (another
///   PSK suite the peer offered, a resumed session that skipped the
///   selection) is closed before a byte of it is read.
/// - One device's records are taken at a time; another device gets `nack busy`.
///
/// Everything mutable lives on `queue`. Logs carry message types and reasons,
/// never a value or a key.
final class ScannerReceiverLink {
    struct Timing {
        var pingAfterQuiet = ScannerLink.pingAfterQuiet
        var pongTimeout = ScannerLink.pongTimeout
        /// A connection that has not finished its handshake by then is closed.
        var handshake: TimeInterval = 10
    }

    /// More failed handshakes than this within `throttleWindow` and new
    /// connections are refused for `throttleWindow`.
    static let failedHandshakesAllowed = 10
    static let throttleWindow: TimeInterval = 60

    var onListening: ((UInt16?) -> Void)?
    /// The ids of the devices connected now, sorted, on every change. Called
    /// on the link's queue.
    var onConnectionsChange: (([String]) -> Void)?

    private let queue = DispatchQueue(label: "FixDock scanner link")
    private let receiver: ScannerLinkPeer
    private weak var delegate: ScannerReceiverLinkDelegate?
    private let advertise: Bool
    private let timing: Timing
    private let now: () -> Date
    private let log: (String) -> Void

    private var listener: NWListener?
    private var keys: [String: Data] = [:]
    /// PAIR-1: the open pairing window, until it is used up, closed or over.
    private var pairing: ScannerPairingWindow?
    /// The keys the running listener was opened with.
    private var listenerSecrets: [String: Data] = [:]
    /// Identities the selection block chose, by the handshake's metadata
    /// object. Held strongly so a finished handshake's address is never reused.
    private var chosen: [(metadata: sec_protocol_metadata_t, identity: String, at: Date)] = []
    private var peers: [ObjectIdentifier: Peer] = [:]
    private var activeDevice: String?
    private var failedHandshakes: [Date] = []
    private var refuseUntil = Date.distantPast

    /// `receiver.name` is also the Bonjour instance name (DIS-2).
    init(receiver: ScannerLinkPeer, delegate: ScannerReceiverLinkDelegate?, advertise: Bool = true,
         timing: Timing = Timing(), now: @escaping () -> Date = Date.init,
         log: @escaping (String) -> Void = { DiagnosticsJournal.shared.record($0) }) {
        self.receiver = receiver
        self.delegate = delegate
        self.advertise = advertise
        self.timing = timing
        self.now = now
        self.log = log
    }

    /// DIS-5: opens the listener with the paired devices' keys (device id → key).
    func start(keys: [String: Data]) {
        queue.async { [self] in
            self.keys = keys
            openListener()
        }
    }

    /// DIS-5: closes the listener, its advertisement and every connection.
    /// `closed` runs once the listener is cancelled (its port no longer takes
    /// connections), on the link's queue.
    func stop(closed: (() -> Void)? = nil) {
        queue.sync {
            if let listener {
                listener.stateUpdateHandler = { state in
                    if case .cancelled = state { closed?() }
                }
                listener.cancel()
            } else {
                closed?()
            }
            listener = nil
            for peer in Array(peers.values) { close(peer, "stopped") }
            chosen.removeAll()
        }
    }

    /// PAIR-8: a removed device's connections close now and its key is refused
    /// from the next handshake on. A new key needs a new listener, since the
    /// keys are fixed when it starts; open connections stay up across that.
    func setKeys(_ keys: [String: Data]) {
        queue.async { [self] in
            self.keys = keys
            for peer in Array(peers.values) where peer.device.map({ keys[$0] == nil }) ?? false {
                close(peer, "device removed")
            }
            refreshListener()
        }
    }

    /// PAIR-1: opens a 120-second window with a new one-time secret for the
    /// QR. It ends at its first successful handshake, at `closePairing`, or
    /// when the time is up (`linkPairingFinished(.expired)` if nobody came).
    func openPairing() -> ScannerPairingWindow {
        queue.sync {
            for peer in Array(peers.values) where peer.flow != nil { apply(peer.flow?.cancel() ?? [], to: peer) }
            let window = ScannerPairingWindow(openedAt: now())
            pairing = window
            refreshListener()
            queue.asyncAfter(deadline: .now() + ScannerPairing.window) { [weak self] in
                guard let self, let open = self.pairing, open.secret == window.secret, !open.used else { return }
                self.pairing = nil
                self.refreshListener()
                self.delegate?.linkPairingFinished(.expired, device: nil)
            }
            return window
        }
    }

    /// The person closed the QR: the secret is dropped and a pairing in
    /// progress is denied.
    func closePairing() {
        queue.async { [self] in
            pairing = nil
            for peer in Array(peers.values) where peer.flow != nil { apply(peer.flow?.cancel() ?? [], to: peer) }
            refreshListener()
        }
    }

    /// MSG-4: `status` to every connected device.
    func send(status state: ScannerLinkState) {
        queue.async { [self] in
            for peer in peers.values where peer.device != nil { send(.status(state), to: peer) }
        }
    }

    // MARK: Listener

    /// The paired devices' keys, and the pairing secret while its window is open.
    private func liveSecrets() -> [String: Data] {
        var secrets = keys
        if let pairing, pairing.isOpen(at: now()) { secrets[ScannerLink.pairingIdentityPrefix] = pairing.secret }
        return secrets
    }

    private func refreshListener() {
        if listener != nil, liveSecrets() != listenerSecrets { openListener() }
    }

    private func openListener() {
        listener?.cancel()
        listenerSecrets = liveSecrets()
        let parameters = Self.parameters(keys: listenerSecrets, queue: queue) { [weak self] identity, metadata in
            self?.choose(identity, metadata: metadata)
        }
        do {
            let listener = try NWListener(using: parameters, on: .any)
            if advertise {
                listener.service = NWListener.Service(name: receiver.name, type: ScannerLink.serviceType, domain: nil,
                                                      txtRecord: ScannerLink.txtRecord(receiverId: receiver.id))
            }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, listener === self.listener else { return }
                switch state {
                case .ready:
                    self.log("scanner link: listening")
                    self.onListening?(listener.port?.rawValue)
                case .failed(let error):
                    self.log("scanner link: listener failed \(error.debugDescription)")
                    listener.cancel()
                    self.listener = nil
                    self.onListening?(nil)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            log("scanner link: listener not created \(error)")
            listener = nil
            onListening?(nil)
        }
    }

    /// SEC-3, SEC-4: TLS 1.2 only, session resumption off (a resumed session
    /// skips the PSK check, so a wrong or removed key could connect), one
    /// suite, a key per paired device, and `choose` as the PSK selection:
    /// it names the configured identity whose key the handshake uses.
    static func parameters(keys: [String: Data], queue: DispatchQueue,
                           choose: @escaping (String, sec_protocol_metadata_t) -> String?) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_tls_resumption_enabled(options, false)
        if let suite = tls_ciphersuite_t(rawValue: ScannerLink.cipherSuite) {
            sec_protocol_options_append_tls_ciphersuite(options, suite)
        }
        for (identity, key) in keys.sorted(by: { $0.key < $1.key }) {
            sec_protocol_options_add_pre_shared_key(options, dispatchData(key), dispatchData(Data(identity.utf8)))
        }
        // On the server this block gets the client's PSK identity as the hint.
        sec_protocol_options_set_pre_shared_key_selection_block(options, { metadata, hint, complete in
            guard let hint, let identity = String(data: Data(hint as DispatchData), encoding: .utf8),
                  let chosen = choose(identity, metadata) else { return complete(nil) }
            complete(dispatchData(Data(chosen.utf8)))
        }, queue)
        let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        // Apple devices can reach each other without the Wi-Fi network between them.
        parameters.includePeerToPeer = true
        return parameters
    }

    private static func dispatchData(_ data: Data) -> __DispatchData {
        data.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData
    }

    /// The selection block's answer: a paired device's own key, or (PAIR-3)
    /// the open window's secret for `pair:` and an upper-case device id.
    private func choose(_ identity: String, metadata: sec_protocol_metadata_t) -> String? {
        let date = now()
        let key: String
        switch ScannerLink.Identity(identity) {
        case .device(let id):
            guard keys[id] != nil else { return nil }
            key = id
        case .pairing(let deviceId):
            guard ScannerPairing.isUpperCaseUUID(deviceId), pairing?.isOpen(at: date) == true else { return nil }
            key = ScannerLink.pairingIdentityPrefix
        }
        chosen.removeAll { date.timeIntervalSince($0.at) > timing.handshake }
        chosen.append((metadata, identity, date))
        return key
    }

    // MARK: Connections

    private final class Peer {
        let connection: NWConnection
        /// The device id the handshake proved, from `ready` on.
        var device: String?
        /// A pairing connection's progress (PAIR-7), from `ready` on.
        var flow: ScannerPairingFlow?
        var ready = false
        var reader = ScannerLinkFrameReader()
        var waitingForReply = false
        var unread: [Data] = []
        var quiet = 0

        init(_ connection: NWConnection) { self.connection = connection }
    }

    private func accept(_ connection: NWConnection) {
        guard now() >= refuseUntil else {
            connection.cancel()
            return
        }
        let peer = Peer(connection)
        peers[ObjectIdentifier(connection)] = peer
        connection.stateUpdateHandler = { [weak self, weak peer] state in
            guard let self, let peer else { return }
            switch state {
            case .ready:
                self.handshakeDone(peer)
            case .failed, .waiting:
                if !peer.ready { self.handshakeFailed(peer, "handshake failed") } else { self.close(peer, "failed") }
            case .cancelled:
                self.forget(peer)
            default:
                break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timing.handshake) { [weak self, weak peer] in
            guard let self, let peer, !peer.ready, self.peers[ObjectIdentifier(peer.connection)] != nil else { return }
            self.handshakeFailed(peer, "handshake timed out")
        }
    }

    private func handshakeDone(_ peer: Peer) {
        guard let metadata = (peer.connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata)?
            .securityProtocolMetadata else { return handshakeFailed(peer, "no TLS") }
        let suite = sec_protocol_metadata_get_negotiated_tls_ciphersuite(metadata).rawValue
        guard suite == ScannerLink.cipherSuite else {
            return handshakeFailed(peer, String(format: "suite 0x%04X", suite))
        }
        guard sec_protocol_metadata_get_negotiated_tls_protocol_version(metadata) == .TLSv12 else {
            return handshakeFailed(peer, "not TLS 1.2")
        }
        guard let index = chosen.firstIndex(where: { ($0.metadata as AnyObject) === (metadata as AnyObject) }) else {
            return handshakeFailed(peer, "no key chosen")
        }
        peer.ready = true
        switch ScannerLink.Identity(chosen.remove(at: index).identity) {
        case .device(let device):
            guard keys[device] != nil else { return close(peer, "device removed") }
            peer.device = device
            log("scanner link: connected")
            reportConnections()
            touch(peer)
        case .pairing(let deviceId):
            // G16: the secret is used up by this handshake, so the listener drops it.
            guard var window = pairing, window.isOpen(at: now()) else { return close(peer, "pairing window closed") }
            window.use()
            pairing = window
            peer.flow = ScannerPairingFlow(receiverId: receiver.id, identityDeviceId: deviceId, window: window)
            log("scanner link: pairing")
            refreshListener()
            let left = ScannerPairing.window - now().timeIntervalSince(window.openedAt)
            queue.asyncAfter(deadline: .now() + max(0, left)) { [weak self, weak peer] in
                guard let self, let peer, var flow = peer.flow else { return }
                let outputs = flow.expire(at: self.now())
                peer.flow = flow
                self.apply(outputs, to: peer)
            }
        }
        receive(peer)
    }

    private func handshakeFailed(_ peer: Peer, _ reason: String) {
        let date = now()
        failedHandshakes = failedHandshakes.filter { date.timeIntervalSince($0) < Self.throttleWindow } + [date]
        if failedHandshakes.count > Self.failedHandshakesAllowed {
            refuseUntil = date.addingTimeInterval(Self.throttleWindow)
            failedHandshakes.removeAll()
            log("scanner link: too many failed handshakes, refusing connections for a minute")
        }
        close(peer, reason)
    }

    private func close(_ peer: Peer, _ reason: String) {
        guard peers[ObjectIdentifier(peer.connection)] != nil else { return }
        log("scanner link: closed (\(reason))")
        peer.connection.cancel()
        forget(peer)
    }

    private func forget(_ peer: Peer) {
        peers[ObjectIdentifier(peer.connection)] = nil
        peer.quiet += 1
        // A phone that leaves before pairResult ends its pairing: the window
        // stops asking, and nothing is kept.
        if let flow = peer.flow, flow.result == nil {
            peer.flow = nil
            if pairing?.secret == flow.window.secret { pairing = nil }
            delegate?.linkPairingFinished(.denied, device: nil)
        }
        if let device = activeDevice, !peers.values.contains(where: { $0.device == device }) {
            activeDevice = nil
        }
        if peer.device != nil { reportConnections() }
    }

    private func reportConnections() {
        onConnectionsChange?(Set(peers.values.compactMap(\.device)).sorted())
    }

    private func receive(_ peer: Peer) {
        peer.connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self, weak peer] data, _, isComplete, error in
            guard let self, let peer, self.peers[ObjectIdentifier(peer.connection)] != nil else { return }
            if let data, !data.isEmpty {
                do {
                    peer.unread += try peer.reader.append(data)
                } catch {
                    return self.close(peer, "frame over the limit")
                }
                self.touch(peer)
            }
            if isComplete || error != nil { return self.close(peer, "ended") }
            self.handleUnread(peer)
        }
    }

    /// One message at a time: while a record waits for its reply, the rest
    /// waits too, and nothing more is read.
    private func handleUnread(_ peer: Peer) {
        while !peer.waitingForReply, !peer.unread.isEmpty, peers[ObjectIdentifier(peer.connection)] != nil {
            handle(peer.unread.removeFirst(), from: peer)
        }
        if !peer.waitingForReply, peers[ObjectIdentifier(peer.connection)] != nil { receive(peer) }
    }

    private func handle(_ body: Data, from peer: Peer) {
        if peer.flow != nil { return handlePairing(body, from: peer) }
        guard let device = peer.device else { return }
        switch ScannerLinkMessage.decode(body) {
        case .malformed(let type):
            // G19: no reply, nothing done, the type at most in the log.
            close(peer, "malformed \(type ?? "message")")
        case .ignored(let type):
            log("scanner link: ignored \(type)")
        case .message(let message):
            switch message {
            case .hello(let v, _, let hello, let session, _):
                guard ScannerLink.acceptsVersion(v) else {
                    return send(.versionNack(session: session), to: peer) { [weak self] in self?.close(peer, "version") }
                }
                guard hello.id == device else { return close(peer, "hello from another id") }
                let welcome = delegate?.linkWelcome(device: device, session: session)
                    ?? ScannerLinkWelcome(state: .paused, lastSeq: 0, output: ScannerLinkOutput(fieldKey: .tab, endKey: .enter))
                send(.welcome(receiver: receiver, state: welcome.state, lastSeq: welcome.lastSeq, output: welcome.output), to: peer)
            case .record(let session, let seq, _, let fields, _):
                if activeDevice == nil { activeDevice = device }
                guard activeDevice == device else {
                    return send(.nack(session: session, seq: seq, reason: .busy, expectedSeq: nil, versions: nil), to: peer)
                }
                guard let delegate else {
                    return send(.nack(session: session, seq: seq, reason: .paused, expectedSeq: nil, versions: nil), to: peer)
                }
                peer.waitingForReply = true
                delegate.linkRecord(device: device, session: session, seq: seq, fields: fields) { [weak self, weak peer] reply in
                    guard let self else { return }
                    self.queue.async {
                        guard let peer, self.peers[ObjectIdentifier(peer.connection)] != nil else { return }
                        peer.waitingForReply = false
                        self.send(reply, to: peer)
                        self.handleUnread(peer)
                    }
                }
            case .ping:
                send(.pong, to: peer)
            case .pong:
                break
            case .bye:
                close(peer, "bye")
            case .welcome, .ack, .nack, .status:
                log("scanner link: ignored a receiver's message")
            }
        }
    }

    // MARK: Pairing (PAIR-4 … PAIR-7)

    private func handlePairing(_ body: Data, from peer: Peer) {
        guard var flow = peer.flow else { return }
        let offered = flow.offer != nil
        let outputs = flow.receive(body, at: now())
        peer.flow = flow
        apply(outputs, to: peer)
        guard !offered, let offer = flow.offer, flow.result == nil else { return }
        delegate?.linkPairingOffer(offer) { [weak self, weak peer] allow in
            guard let self else { return }
            self.queue.async {
                guard let peer, var flow = peer.flow else { return }
                let outputs = flow.answer(allow: allow, at: self.now())
                peer.flow = flow
                self.apply(outputs, to: peer)
            }
        }
    }

    /// Sends the flow's messages, and closes after the last one has gone out.
    private func apply(_ outputs: [ScannerPairingFlow.Output], to peer: Peer) {
        let messages = outputs.compactMap { output -> ScannerPairingMessage? in
            if case .send(let message) = output { return message }
            return nil
        }
        let closes = outputs.contains(.close)
        for (index, message) in messages.enumerated() {
            let last = index == messages.count - 1
            peer.connection.send(content: ScannerLinkFrame.encode(message.encoded()), completion: .contentProcessed { [weak self, weak peer] _ in
                guard closes, last, let self, let peer else { return }
                self.endPairing(peer)
            })
        }
        if closes, messages.isEmpty { endPairing(peer) }
    }

    /// G18: the receiver closes after `pairResult`; an allowed device comes
    /// back with its long-term key.
    private func endPairing(_ peer: Peer) {
        guard let flow = peer.flow, let result = flow.result else { return }
        peer.flow = nil
        if pairing?.secret == flow.window.secret { pairing = nil }
        close(peer, "pairing \(result.rawValue)")
        let device = result == .allowed
            ? flow.offer.map { ScannerPairedDevice(id: $0.deviceId, name: $0.name, key: $0.key, pairedAt: now()) } : nil
        delegate?.linkPairingFinished(result, device: device)
    }

    private func send(_ message: ScannerLinkMessage, to peer: Peer, then: (() -> Void)? = nil) {
        peer.connection.send(content: ScannerLinkFrame.encode(message.encoded()), completion: .contentProcessed { _ in then?() })
        if message != .ping { touch(peer) }
    }

    /// MSG-9: after `pingAfterQuiet` with nothing either way, a `ping`; with
    /// nothing back within `pongTimeout`, the connection is gone.
    private func touch(_ peer: Peer) {
        // A pairing connection waits for the person, and a ping there would be
        // a second device message (PAIR-7); its window's end closes it instead.
        guard peer.device != nil else { return }
        peer.quiet += 1
        let mark = peer.quiet
        queue.asyncAfter(deadline: .now() + timing.pingAfterQuiet) { [weak self, weak peer] in
            guard let self, let peer, peer.quiet == mark else { return }
            self.send(.ping, to: peer)
            self.queue.asyncAfter(deadline: .now() + self.timing.pongTimeout) { [weak self, weak peer] in
                guard let self, let peer, peer.quiet == mark else { return }
                self.close(peer, "no pong")
            }
        }
    }

    /// The listening port, for a caller that connects to it directly.
    var port: UInt16? {
        queue.sync { listener?.port?.rawValue }
    }
}
