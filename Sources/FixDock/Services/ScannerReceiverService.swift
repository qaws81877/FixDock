// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import Combine

/// The barcode scanner receiver tool. While it is installed and switched on
/// (DIS-5) it runs the link for the paired devices, judges each record in the
/// sequence's order (SEQ-3), writes the session's progress to disk before
/// typing (SEQ-4), types through `ScannerReceiverTyping`, and tells the
/// devices when its state changes. A pause keeps the link up and answers
/// records `nack paused`.
///
/// Logs carry results, counts and lengths: never a value, a key or a name.
final class ScannerReceiverService: ObservableObject, ScannerReceiverLinkDelegate {
    static let shared: ScannerReceiverService = {
        let service = ScannerReceiverService()
        service.observeSystem()
        isLoaded = true
        return service
    }()

    /// Posted on the main thread when `status` changes and on every sync, for
    /// the menu bar tooltip.
    static let statusDidChange = Notification.Name("ScannerReceiverServiceStatusDidChange")
    /// Whether `shared` exists, so a reader never creates an uninstalled tool's service.
    private(set) static var isLoaded = false

    struct FrontApp {
        let bundleID: String
        let name: String
        let processID: pid_t
    }

    /// What the service reads from this Mac and posts to it; a harness replaces it.
    struct System {
        var conditions: (_ receiving: Bool, _ paused: Bool, _ frontAppAllowed: Bool,
                         _ focusInPlace: Bool) -> ScannerTypingConditions
        var frontApp: () -> FrontApp?
        /// A fresh focus check for one record (`ScannerFocusTracker.allows`).
        var focus: () -> (_ part: Int, _ afterValue: Bool, _ processID: pid_t) -> Bool
        var sink: ScannerKeySink
        var after: (TimeInterval, @escaping () -> Void) -> Void
        /// Asks whether to type into an app not chosen yet; the answer is
        /// nil when the person closes the question instead.
        var ask: (FrontApp, @escaping (ScannerReceiverAppAnswer?) -> Void) -> Void
        /// Closes an open question unanswered.
        var dismissAsk: () -> Void

        static let live = System(
            conditions: { receiving, paused, allowed, inPlace in
                ScannerReceiverTyping.conditions(receiving: receiving, paused: paused,
                                                 frontAppAllowed: allowed, focusInPlace: inPlace)
            },
            frontApp: {
                NSWorkspace.shared.frontmostApplication.map {
                    FrontApp(bundleID: $0.bundleIdentifier ?? "", name: $0.localizedName ?? "",
                             processID: $0.processIdentifier)
                }
            },
            focus: {
                let tracker = ScannerFocusTracker()
                return { tracker.allows(part: $0, afterValue: $1, processID: $2) }
            },
            sink: HIDEventSink(),
            after: { delay, work in DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) },
            ask: { app, answer in ScannerReceiverAskPanel.shared.ask(appName: app.name, answer: answer) },
            dismissAsk: { ScannerReceiverAskPanel.shared.dismiss() })
    }

    static var defaultSessionsURL: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent("ScannerReceiver/sessions.json")
    }

    /// The received log's own file, beside the sessions.
    static var defaultLogURL: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent("ScannerReceiver/received.json")
    }

    @Published private(set) var status = ScannerReceiverStatus.off
    @Published private(set) var devices: [ScannerPairedDevice] = []
    /// The port the listener reported, nil once it is closed.
    @Published private(set) var port: UInt16?
    /// The received log, oldest first.
    @Published private(set) var received = ScannerReceiverLog()

    private let defaults: UserDefaults
    private let keychain: ScannerPairingKeychain
    private let sessionsURL: URL?
    private let logURL: URL?
    private let system: System
    private let advertise: Bool
    private let log: (String) -> Void
    private let ownBundleID = Bundle.main.bundleIdentifier

    private var link: ScannerReceiverLink?
    private var connected: [String] = []
    /// A record was refused for something that passes on its own (a lock, a
    /// held key, the app in front): `status ready` is owed once it does.
    private var owesReady = false
    private var readyWatch: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var permissionWatch: AnyCancellable?
    /// Apps allowed or denied with "Just This Time" and "Don't Allow", until
    /// receiving is turned off; the app being asked about now.
    private var allowedOnce: Set<String> = []
    private var denied: Set<String> = []
    private var asking: String?

    /// The link's queue reads these for `welcome`; the main thread writes them.
    private let lock = NSLock()
    private var sessions: ScannerReceiverSessions
    private var told = ScannerLinkState.ready

    init(defaults: UserDefaults = .standard, keychain: ScannerPairingKeychain = .app,
         sessionsURL: URL? = ScannerReceiverService.defaultSessionsURL,
         logURL: URL? = ScannerReceiverService.defaultLogURL, system: System = .live,
         advertise: Bool = true, log: @escaping (String) -> Void = { DiagnosticsJournal.shared.record($0) }) {
        self.defaults = defaults
        self.keychain = keychain
        self.sessionsURL = sessionsURL
        self.logURL = logURL
        self.system = system
        self.advertise = advertise
        self.log = log
        sessions = ScannerReceiverSessions.decode(sessionsURL.flatMap { try? Data(contentsOf: $0) })
        received = ScannerReceiverLog.decode(logURL.flatMap { try? Data(contentsOf: $0) })
    }

    // MARK: Preferences

    /// Main thread. Starts the link when the tool is installed and on, and
    /// stops it, with its advertisement and connections, when either goes.
    func syncWithPreferences() {
        let installed = defaults.bool(forKey: AppFeature.scannerReceiver.availabilityKey)
        let receiving = defaults.bool(forKey: DefaultsKey.scannerReceiverEnabled)
        devices = installed ? keychain.devices() : []
        if ScannerReceiverPolicy.listens(installed: installed, receiving: receiving) {
            if link == nil { startLink() }
        } else if let link {
            self.link = nil
            connected = []
            owesReady = false
            allowedOnce = []
            denied = []
            if asking != nil {
                asking = nil
                system.dismissAsk()
            }
            link.stop { [weak self] in
                DispatchQueue.main.async {
                    guard let self, self.link == nil else { return }
                    self.port = nil
                }
            }
            log("scanner receiver: stopped")
        }
        refresh()
        // An install or uninstall changes the tooltip even when the status stays.
        NotificationCenter.default.post(name: Self.statusDidChange, object: self)
    }

    var isRunning: Bool { link != nil }

    /// The feedback report's line (`ScannerReceiverPolicy.diagnosticsLine`).
    var diagnosticsLine: String {
        ScannerReceiverPolicy.diagnosticsLine(receiving: link != nil, paused: paused, paired: devices.count,
                                              connected: connected.count, listening: port != nil,
                                              state: lock.withLock { told })
    }

    private var paused: Bool { defaults.bool(forKey: DefaultsKey.scannerReceiverPaused) }

    private var output: ScannerLinkOutput {
        func key(_ name: String, _ fallback: ScannerLinkOutputKey) -> ScannerLinkOutputKey {
            defaults.string(forKey: name).flatMap(ScannerLinkOutputKey.init(rawValue:)) ?? fallback
        }
        return ScannerLinkOutput(fieldKey: key(DefaultsKey.scannerReceiverFieldKey, .tab),
                                 endKey: key(DefaultsKey.scannerReceiverEndKey, .enter))
    }

    private func allows(_ front: FrontApp?) -> Bool {
        ScannerReceiverPolicy.allows(app: front?.bundleID,
                                     allowAll: defaults.bool(forKey: DefaultsKey.scannerReceiverAllowAllApps),
                                     allowed: defaults.stringArray(forKey: DefaultsKey.scannerReceiverAllowedApps) ?? [],
                                     allowedOnce: allowedOnce, own: ownBundleID)
    }

    private var fieldChoice: ScannerReceiverFieldChoice {
        defaults.string(forKey: DefaultsKey.scannerReceiverFields).flatMap(ScannerReceiverFieldChoice.init(rawValue:)) ?? .both
    }

    /// On unless the person turned it off.
    private var keepsLog: Bool {
        defaults.object(forKey: DefaultsKey.scannerReceiverKeepLog) as? Bool ?? true
    }

    private func currentConditions(focusInPlace: Bool) -> ScannerTypingConditions {
        system.conditions(link != nil, paused, allows(system.frontApp()), focusInPlace)
    }

    // MARK: Link

    private func startLink() {
        let receiver = ScannerLink.receiver(app: "\(AppInfo.name) \(AppInfo.version)", defaults: defaults)
        let link = ScannerReceiverLink(receiver: receiver, delegate: self, advertise: advertise, log: log)
        link.onListening = { [weak self, weak link] port in
            DispatchQueue.main.async {
                guard let self, let link, link === self.link else { return }
                self.port = port
            }
        }
        link.onConnectionsChange = { [weak self, weak link] ids in
            DispatchQueue.main.async {
                guard let self, let link, link === self.link else { return }
                self.connected = ids
                if ids.isEmpty { self.owesReady = false }
                self.refresh()
            }
        }
        self.link = link
        link.start(keys: pairedKeys())
        log("scanner receiver: started")
    }

    private func pairedKeys() -> [String: Data] {
        Dictionary(devices.map { ($0.id, $0.key) }, uniquingKeysWith: { _, newer in newer })
    }

    private func refresh() {
        refreshState()
        refreshStatus()
    }

    /// Tells the devices the state when it changed, and `ready` once more when
    /// a refused record is owed it. While one is owed, it checks every second:
    /// secure input, a held key and the focus send no notification.
    private func refreshState() {
        guard let link else {
            owesReady = false
            return stopReadyWatch()
        }
        let conditions = currentConditions(focusInPlace: true)
        let state = conditions.linkState ?? .paused
        let changed = lock.withLock { () -> Bool in
            defer { told = state }
            return told != state
        }
        if changed { link.send(status: state) }
        if owesReady, state == .ready, !conditions.modifiersHeld {
            owesReady = false
            if !changed { link.send(status: .ready) }
        }
        if owesReady { startReadyWatch() } else { stopReadyWatch() }
    }

    private func startReadyWatch() {
        guard readyWatch == nil else { return }
        readyWatch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refreshState() }
    }

    private func stopReadyWatch() {
        readyWatch?.invalidate()
        readyWatch = nil
    }

    private func refreshStatus() {
        let name = connected.first.flatMap { id in devices.first { $0.id == id }?.listName }
        let next = ScannerReceiverStatus(receiving: link != nil,
                                         accessibility: currentConditions(focusInPlace: true).accessibility,
                                         paused: paused, connected: name)
        guard next != status else { return }
        status = next
        NotificationCenter.default.post(name: Self.statusDidChange, object: self)
    }

    private func observeSystem() {
        SessionActivity.shared.onChange { [weak self] _ in self?.refresh() }
        permissionWatch = Permissions.shared.$accessibility
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
        let distributed = DistributedNotificationCenter.default()
        let workspace = NSWorkspace.shared.notificationCenter
        for (center, name) in [(distributed, Notification.Name("com.apple.screenIsLocked")),
                               (distributed, Notification.Name("com.apple.screenIsUnlocked")),
                               (workspace, NSWorkspace.didWakeNotification),
                               (workspace, NSWorkspace.didActivateApplicationNotification)] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
            observers.append((center, token))
        }
    }

    // MARK: Records (SEQ-3 … SEQ-5)

    func linkWelcome(device: String, session: String) -> ScannerLinkWelcome {
        let output = output
        return lock.withLock {
            ScannerLinkWelcome(state: told, lastSeq: sessions.progress(device: device, session: session).lastSeq,
                               output: output)
        }
    }

    func linkRecord(device: String, session: String, seq: Int, fields: [ScannerLinkField],
                    reply: @escaping (ScannerLinkMessage) -> Void) {
        DispatchQueue.main.async {
            self.handle(device: device, session: session, seq: seq, fields: fields, reply: reply)
        }
    }

    private func handle(device: String, session: String, seq: Int, fields: [ScannerLinkField],
                        reply: @escaping (ScannerLinkMessage) -> Void) {
        let before = lock.withLock { sessions.progress(device: device, session: session) }
        let state = currentConditions(focusInPlace: true).linkState ?? .paused
        let verdict = before.judge(seq: seq, state: state, isValid: ScannerLink.isValidRecord(fields))
        let lengths = fields.map { String($0.value.utf8.count) }.joined(separator: "+")
        func answer(_ message: ScannerLinkMessage, _ result: String) {
            log("scanner receiver: record \(result), \(fields.count) fields, \(lengths) bytes")
            note(message, device: device, fields: fields)
            reply(message)
        }
        switch verdict {
        case .duplicate:
            answer(verdict.reply(session: session, seq: seq), "duplicate")
        case .outOfOrder:
            answer(verdict.reply(session: session, seq: seq), "out of order")
        case .notReady(let reason):
            owesReady = true
            answer(verdict.reply(session: session, seq: seq), "refused (\(reason.rawValue))")
            if reason == .focusBlocked { ask(about: system.frontApp()) }
            refreshState()
        case .uncertain, .invalid:
            var progress = before
            progress.finish(seq, at: Date())
            save(progress, device: device, session: session)
            answer(verdict.reply(session: session, seq: seq), verdict == .uncertain ? "uncertain" : "invalid")
        case .type:
            var progress = before
            guard let chosen = ScannerReceiverPolicy.fields(fields, sending: fieldChoice) else {
                // Nothing of the kind to type: refused, and the number is used up (G13).
                progress.finish(seq, at: Date())
                save(progress, device: device, session: session)
                return answer(.nack(session: session, seq: seq, reason: .invalid, expectedSeq: nil, versions: nil),
                              "invalid (no \(fieldChoice.rawValue) field)")
            }
            progress.beginTyping(seq, at: Date())
            // SEQ-4: nothing is typed unless "in progress" is on disk first.
            guard save(progress, device: device, session: session) else {
                return answer(.nack(session: session, seq: seq, reason: .paused, expectedSeq: nil, versions: nil),
                              "refused (progress not saved)")
            }
            type(chosen) { [self] outcome, app in
                switch outcome {
                case .typed:
                    progress.finish(seq, at: Date())
                    save(progress, device: device, session: session)
                    answer(.ack(session: session, seq: seq, result: .typed, app: app), "typed")
                case .held(let block):
                    // Nothing typed: the number is not used up.
                    save(before, device: device, session: session)
                    owesReady = true
                    answer(.nack(session: session, seq: seq, reason: block.nackReason, expectedSeq: nil, versions: nil),
                           "held (\(block))")
                    refreshState()
                case .stopped(let block, let part):
                    // Part of it was typed, so it is never typed again (SEQ-5).
                    progress.finish(seq, at: Date())
                    save(progress, device: device, session: session)
                    answer(.ack(session: session, seq: seq, result: .uncertain, app: app),
                           "stopped before part \(part) (\(block))")
                }
            }
        }
    }

    /// Types with the checks read again before every part; `done` gets the
    /// outcome and the name of the app in front at the first part.
    private func type(_ fields: [ScannerLinkField], done: @escaping (ScannerTypingOutcome, String?) -> Void) {
        let output = output
        let focus = system.focus()
        var app: String?
        ScannerReceiverTyping.typeWhenReady(fields, between: output.fieldKey, end: output.endKey,
                                            quoteDigits: defaults.bool(forKey: DefaultsKey.scannerReceiverQuoteDigits),
                                            conditions: { [self] part, afterValue in
            let front = system.frontApp()
            if part == 0 { app = front?.name }
            let inPlace = front.map { focus(part, afterValue, $0.processID) } ?? false
            return system.conditions(link != nil, paused, allows(front), inPlace)
        }, sink: system.sink, after: system.after) { outcome in
            done(outcome, app)
        }
    }

    /// Adds the record to the received log while it is kept. The values go
    /// only to the log's own owner-only file.
    private func note(_ reply: ScannerLinkMessage, device: String, fields: [ScannerLinkField]) {
        guard keepsLog, let result = ScannerReceiverLog.Result(reply: reply) else { return }
        var app: String?
        if case .ack(_, _, _, let typedInto) = reply { app = typedInto }
        received.append(ScannerReceiverLog.Entry(at: Date(), device: devices.first { $0.id == device }?.listName ?? "",
                                                 values: fields.map(\.value), result: result, app: app))
        guard let logURL, PrivateFileStore.createDirectory(at: logURL.deletingLastPathComponent()),
              PrivateFileStore.write(received.encoded(), to: logURL) else {
            return log("scanner receiver: received log not saved")
        }
    }

    /// Main thread. Empties the received log by deleting its own file and
    /// nothing else.
    func clearLog() {
        received = ScannerReceiverLog()
        guard let logURL else { return }
        do {
            try FileManager.default.removeItem(at: logURL)
        } catch CocoaError.fileNoSuchFile {
            return
        } catch {
            log("scanner receiver: received log not cleared")
        }
    }

    /// With "chosen apps only", asks about an app in front it may not type
    /// into, one question at a time. Until the answer, its records are
    /// refused `focusBlocked` and stay on the device.
    private func ask(about front: FrontApp?) {
        guard asking == nil, let front,
              ScannerReceiverPolicy.asks(about: front.bundleID,
                                         allowAll: defaults.bool(forKey: DefaultsKey.scannerReceiverAllowAllApps),
                                         allowed: allows(front), denied: denied, own: ownBundleID) else { return }
        asking = front.bundleID
        system.ask(front) { [weak self] answer in
            DispatchQueue.main.async {
                guard let self, self.asking == front.bundleID else { return }
                self.asking = nil
                switch answer {
                case .always:
                    let list = self.defaults.stringArray(forKey: DefaultsKey.scannerReceiverAllowedApps) ?? []
                    if !list.contains(front.bundleID) {
                        self.defaults.set(list + [front.bundleID], forKey: DefaultsKey.scannerReceiverAllowedApps)
                    }
                case .once:
                    self.allowedOnce.insert(front.bundleID)
                case .deny:
                    self.denied.insert(front.bundleID)
                case nil:
                    break
                }
                self.refresh()
            }
        }
    }

    /// Writes the sessions with this one changed, durably; memory follows
    /// only a write that landed.
    @discardableResult
    private func save(_ progress: ScannerLinkSessionProgress, device: String, session: String) -> Bool {
        var next = lock.withLock { sessions }
        next.set(progress, device: device, session: session)
        guard write(next) else {
            log("scanner receiver: progress not saved")
            return false
        }
        lock.withLock { sessions = next }
        return true
    }

    private func write(_ sessions: ScannerReceiverSessions) -> Bool {
        guard let sessionsURL, PrivateFileStore.createDirectory(at: sessionsURL.deletingLastPathComponent()) else {
            return false
        }
        return PrivateFileStore.writeDurably(sessions.encoded(), to: sessionsURL)
    }

    // MARK: Devices (PAIR-1, PAIR-5 … PAIR-8)

    /// Main thread. Connect a device: the QR for 120 seconds, while receiving.
    func connectDevice() {
        guard let link else { return }
        let receiver = ScannerLink.receiver(app: "\(AppInfo.name) \(AppInfo.version)", defaults: defaults)
        let window = link.openPairing()
        let value = ScannerPairing.qrValue(receiverId: receiver.id, secret: window.secret, name: receiver.name)
        ScannerPairingPanel.shared.showQR(value, until: window.openedAt + ScannerPairing.window) { [weak link] in
            link?.closePairing()
        }
    }

    /// Main thread. Removes the device's key and its sessions; its
    /// connections close and its next handshake fails.
    func remove(_ device: ScannerPairedDevice) {
        guard keychain.remove(deviceId: device.id) else { return log("scanner receiver: device not removed") }
        var next = lock.withLock { sessions }
        next.remove(device: device.id)
        if write(next) { lock.withLock { sessions = next } }
        devices = keychain.devices()
        link?.setKeys(pairedKeys())
        refreshStatus()
    }

    func linkPairingOffer(_ offer: ScannerPairingFlow.Offer, answer: @escaping (Bool) -> Void) {
        DispatchQueue.main.async { ScannerPairingPanel.shared.showOffer(offer, answer: answer) }
    }

    func linkPairingFinished(_ result: ScannerPairingMessage.Result, device: ScannerPairedDevice?) {
        DispatchQueue.main.async { [self] in
            if let device, keychain.save(device) {
                devices = keychain.devices()
                link?.setKeys(pairedKeys())
            }
            log("scanner receiver: pairing \(result.rawValue)")
            ScannerPairingPanel.shared.showResult(result)
            refreshStatus()
        }
    }
}
