// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import Carbon.HIToolbox
import Combine
import CoreGraphics
import os

/// The one key tap the typing tools share. It turns each event into a
/// `RawKey` and hands it to `TypingGate` (`Core/TypingSupport.swift`), which
/// says what to do with it; the tools themselves hold no tap and post
/// nothing. A plan that comes back runs on the main thread while the gate
/// holds what is typed meanwhile, and its output and the held keys are
/// posted here, from the tap's own callback, so nothing overtakes anything.
/// The tap, the observers and the typed text only exist while a tool wants
/// them. Requires Accessibility.
///
/// Its tools are text snippets and the Korean/English layout fix; the tap
/// reports its health under the name of each one that is on.
final class TypingTap {
    static let shared = TypingTap()

    /// Marks our own synthetic events so the tap never re-processes them.
    private static let outputMarker = OwnKeyEvent.textSnippetMarker
    /// Marks a key given back after a hold that had to be given up, and the
    /// kick. Never put on the fast switch's key.
    private static let relayMarker = OwnKeyEvent.typingRelayMarker

    // The tap callback and its mutable text state live off the main thread so
    // demanding foreground apps cannot turn a main-thread stall into queued
    // keyboard input for the whole session.
    private let tapLifecycleLock = NSLock()
    private var tap: CFMachPort?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var shouldStopTapThread = false
    private var pendingTapRestart = false
    /// Under `tapLifecycleLock`: timeouts arrive on the tap's thread.
    private var tapGuard = KeyTapGuard()
    private var activationObserver: NSObjectProtocol?
    private var sourceObserver: NSObjectProtocol?
    /// Guards `gate`, `kept` and `kickWaiters`, and every key event this
    /// file posts is posted while it is held, so the order of posts is the
    /// order of lock acquisitions. Nothing slow happens under it.
    private let stateLock = NSLock()
    private var gate = TypingGate()
    /// Copies of the events the gate said to keep, by ticket.
    private var kept: [Int: CGEvent] = [:]
    /// What the executor wants to hear once its output has been posted
    /// (true) or its hold is gone (false). Called on the main thread.
    private var kickWaiters: [(plan: PlanID, done: (Bool) -> Void)] = []
    private let watchdogQueue = DispatchQueue(label: "FixDock Typing Watchdog", qos: .userInteractive)
    private var permissionWatch: AnyCancellable?
    private var permissionPoll: Timer?
    private var tapRetry: Timer?
    private var healthCheck: Timer?
    /// The periodic check's watch on the keyboard layout. Main thread.
    private var layoutWatch = LayoutApartWatch()
    private static let healthCheckInterval: TimeInterval = 5

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.evaluate() }
        permissionWatch = Permissions.shared.$accessibility
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.evaluate() }
    }

    private var isRunning: Bool { tapLifecycleLock.withLock { tap != nil } }

    private var isWanted: Bool { !wantedClients.isEmpty }

    private var wantedClients: [KeyTapHealth.Client] {
        stateLock.withLock {
            (gate.snippets == nil ? [] : [.textSnippets]) + (gate.layoutFix == nil ? [] : [.layoutFix])
        }
    }

    /// The tap's state, told to the health log for each tool that is on;
    /// a tool that is off reads as off.
    private var tapState = KeyTapHealth.TapState.off
    private func report(_ state: KeyTapHealth.TapState? = nil) {
        if let state { tapState = state }
        let wanted = wantedClients
        for client in [KeyTapHealth.Client.textSnippets, .layoutFix] {
            KeyTapHealth.shared.report(client, wanted.contains(client) ? tapState : .off)
        }
    }

    /// nil when text snippets are off or have nothing to expand. What was
    /// half-typed stays.
    func setSnippets(_ config: SnippetConsumer.Config?) {
        stateLock.withLock { gate.snippets = config.map { SnippetConsumer(config: $0) } }
        evaluate()
        report()
    }

    /// Main thread: what the layout fix's plans tell its service.
    var layoutFixNotices: (([LayoutFixNotice]) -> Void)?

    /// nil when the layout fix is off or resting.
    func setLayoutFix(_ config: LayoutFixConsumer.Config?) {
        stateLock.withLock { gate.layoutFix = config.map { LayoutFixConsumer(config: $0) } }
        evaluate()
        report()
    }

    private func evaluate() {
        let wanted = isWanted
        let trusted = AXIsProcessTrusted()
        let active = SessionActivity.shared.isActive
        updatePermissionPoll(waiting: wanted && !trusted)
        if SessionActivitySupport.tapShouldRun(featureWanted: wanted,
                                               accessibilityGranted: trusted,
                                               sessionIsActive: active) {
            start()
        } else {
            if isRunning {
                KeyTapHealth.note("typing tap: stopping; wanted \(wanted), accessibility \(trusted), session active \(active)")
            }
            stop()
            tapLifecycleLock.withLock { tapGuard = KeyTapGuard() }
        }
    }

    /// A grant made in System Settings sends no notification. While the tap
    /// is wanted and cannot run, re-read the grant every few seconds.
    private func updatePermissionPoll(waiting: Bool) {
        guard waiting else {
            permissionPoll?.invalidate()
            permissionPoll = nil
            return
        }
        guard permissionPoll == nil else { return }
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            guard AXIsProcessTrusted() else { return }
            Permissions.shared.refresh()
            self?.evaluate()
        }
        permissionPoll = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func start() {
        let (attempt, idle) = tapLifecycleLock.withLock {
            (tapGuard.attempt(at: ProcessInfo.processInfo.systemUptime), tapGuard.idleState)
        }
        guard attempt == .now else {
            report(idle)
            if case .wait(let delay) = attempt { scheduleTapRetry(after: delay) }
            return
        }
        let thread = tapLifecycleLock.withLock { () -> Thread? in
            if tapThread != nil {
                if shouldStopTapThread { pendingTapRestart = true }
                return nil
            }
            shouldStopTapThread = false
            pendingTapRestart = false
            let thread = Thread { [weak self] in self?.runEventTap() }
            thread.name = "FixDock Text Expansion"
            thread.qualityOfService = .userInteractive
            tapThread = thread
            return thread
        }
        thread?.start()
    }

    private func stop(reporting state: KeyTapHealth.TapState = .off) {
        cancelTapRetry()
        healthCheck?.invalidate()
        healthCheck = nil
        report(state)
        let snapshot = tapLifecycleLock.withLock {
            () -> (runLoop: CFRunLoop?, tap: CFMachPort?, threadExists: Bool) in
            shouldStopTapThread = true
            pendingTapRestart = false
            return (tapRunLoop, tap, tapThread != nil)
        }
        if let tap = snapshot.tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoop = snapshot.runLoop {
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(runLoop)
            }
            CFRunLoopWakeUp(runLoop)
        } else if !snapshot.threadExists {
            tapLifecycleLock.withLock {
                shouldStopTapThread = false
                tapThread = nil
            }
        }
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
        if let sourceObserver {
            DistributedNotificationCenter.default().removeObserver(sourceObserver)
            self.sourceObserver = nil
        }
        releaseHold()
    }

    private func runEventTap() {
        autoreleasepool {
            let runLoop = CFRunLoopGetCurrent()
            tapLifecycleLock.withLock { tapRunLoop = runLoop }
            guard !tapLifecycleLock.withLock({ shouldStopTapThread }) else {
                if clearEventTapThread() { startOnMain() }
                return
            }

            // flagsChanged is here for the kick alone; every other one passes.
            let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
                | (1 << CGEventType.flagsChanged.rawValue)
                | (1 << CGEventType.leftMouseDown.rawValue)
                | (1 << CGEventType.rightMouseDown.rawValue)
                | (1 << CGEventType.otherMouseDown.rawValue)
            guard let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { proxy, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let typingTap = Unmanaged<TypingTap>.fromOpaque(userInfo)
                        .takeUnretainedValue()
                    return typingTap.handle(proxy: proxy, type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                // Accessibility reads as granted, yet the window server
                // refused the tap. Say so and try again rather than staying
                // off silently.
                _ = clearEventTapThread()
                DispatchQueue.main.async { [weak self] in self?.tapDidFail() }
                return
            }

            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            tapLifecycleLock.withLock { self.tap = tap }
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            DispatchQueue.main.async { [weak self] in self?.tapDidStart(tap) }

            if tapLifecycleLock.withLock({ shouldStopTapThread }) {
                CGEvent.tapEnable(tap: tap, enable: false)
            } else {
                CFRunLoopRun()
            }

            CGEvent.tapEnable(tap: tap, enable: false)
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            CFMachPortInvalidate(tap)
            // A run loop that ends on its own leaves the health reading
            // running; the periodic check starts the tap again.
            if !tapLifecycleLock.withLock({ shouldStopTapThread }) {
                KeyTapHealth.note("typing tap: run loop ended without a stop", error: true)
            }
            if clearEventTapThread() { startOnMain() }
        }
    }

    private func clearEventTapThread() -> Bool {
        tapLifecycleLock.withLock {
            let shouldRestart = pendingTapRestart
            tap = nil
            tapRunLoop = nil
            tapThread = nil
            shouldStopTapThread = false
            pendingTapRestart = false
            return shouldRestart
        }
    }

    private func startOnMain() {
        DispatchQueue.main.async { [weak self] in self?.start() }
    }

    private func tapDidFail() {
        // A stop or a new start since then owns the state.
        guard !isRunning, tapLifecycleLock.withLock({ tapThread == nil }) else { return }
        guard isWanted, AXIsProcessTrusted() else { return }
        let (delay, idle) = tapLifecycleLock.withLock { () -> (TimeInterval?, KeyTapHealth.TapState) in
            let delay = KeyTapHealth.tapRefused(.textSnippets, guard: &tapGuard)
            return (delay, tapGuard.idleState)
        }
        report(idle)
        if let delay { scheduleTapRetry(after: delay) }
    }

    /// Main thread: the guard left the tap off after its timeouts. `start()`
    /// reports that and schedules the next try, if any.
    private func park() {
        stop(reporting: tapLifecycleLock.withLock { tapGuard.idleState })
        start()
    }

    private func scheduleTapRetry(after delay: TimeInterval) {
        guard tapRetry == nil else { return }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            self?.tapRetry = nil
            self?.evaluate()
        }
        tapRetry = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Every few seconds while the tap is meant to run: a tap whose thread
    /// ended or that is left switched off comes back, and the cached source
    /// is read again. Before, only a switch of source brought them back.
    private func startHealthCheck() {
        guard healthCheck == nil else { return }
        let timer = Timer(timeInterval: Self.healthCheckInterval, repeats: true) { [weak self] _ in
            self?.checkHealth()
        }
        healthCheck = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func checkHealth() {
        // A tap the guard just left off is not put back before park() runs.
        let (threadAlive, current, stopping, held) = tapLifecycleLock.withLock {
            (tapThread != nil, tap, shouldStopTapThread, tapGuard.hold != nil)
        }
        switch TapRepair.judge(believedRunning: tapState == .running && !held, threadAlive: threadAlive,
                               tapEnabled: current.map { CGEvent.tapIsEnabled(tap: $0) }, stopping: stopping) {
        case .restart:
            KeyTapHealth.note("typing tap: the periodic check found it gone; starting it again", error: true)
            start()
        case .reenable:
            KeyTapHealth.note("typing tap: the periodic check found it switched off; switching it on", error: true)
            if let current { CGEvent.tapEnable(tap: current, enable: true) }
        case .none:
            break
        }
        let live = LayoutFixPolicy.source(ofID: InputSwitchCapsLock.currentSourceID())
        let now = ProcessInfo.processInfo.systemUptime
        var diagnostics = stateLock.withLock { () -> [TypingDiagnostic] in
            gate.recheckSource(live, now: now)
            return gate.takeDiagnostics()
        }
        let layoutID = InputSwitchCapsLock.currentLayoutID()
        if let apart = layoutWatch.check(live, layout: Self.layoutName(layoutID),
                                         latinLayout: LayoutFixPolicy.source(ofID: layoutID) == .latin, now: now) {
            diagnostics.append(apart)
        }
        Self.diagnose(diagnostics)
    }

    /// A layout's name for the diagnostics log: the last part of its identifier.
    private static func layoutName(_ id: String?) -> String? {
        id?.split(separator: ".").last.map(String.init)
    }

    private func cancelTapRetry() {
        tapRetry?.invalidate()
        tapRetry = nil
    }

    private func tapDidStart(_ startedTap: CFMachPort) {
        let active = tapLifecycleLock.withLock {
            tap === startedTap && !shouldStopTapThread
        }
        guard active else { return }
        tapLifecycleLock.withLock { tapGuard.created(at: ProcessInfo.processInfo.systemUptime) }
        cancelTapRetry()
        report(.running)
        startHealthCheck()
        guard activationObserver == nil else { return }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        stateLock.withLock { gate.frontApp = front }
        // Switching apps invalidates whatever was half-typed there.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.appChanged(to: app?.bundleIdentifier)
        }
        sourceObserver = DistributedNotificationCenter.default().addObserver(
            forName: InputSwitchCapsLock.sourceChangedNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.inputSourceChanged() }
        inputSourceChanged()
    }

    /// Main thread: macOS says the input source changed, or the tap just
    /// started. The keys that usually do it are caught as they arrive; this
    /// covers every other way (the menu, a shortcut the tap passes, another
    /// tool) and tells the gate which source letter keys type in.
    private func inputSourceChanged() {
        let live = LayoutFixPolicy.source(ofID: InputSwitchCapsLock.currentSourceID())
        stateLock.withLock { gate.sourceDidChange(to: live) }
    }

    private func appChanged(to bundleID: String?) {
        let drops = stateLock.withLock { () -> Bool in
            gate.frontApp = bundleID
            gate.launcher = nil
            return gate.reset()
        }
        // A mid-word plan posts nothing more (D16); the kick lets its held keys go.
        if drops { postKick() }
    }

    // MARK: - Tap

    private func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // stop() switches the tap off itself, and that is reported here
            // like a disable by the system. A stop under way has nothing to
            // recover.
            let currentTap = tapLifecycleLock.withLock { shouldStopTapThread ? nil : tap }
            let wanted = currentTap != nil && SessionActivity.shared.isActive && AXIsProcessTrusted()
            let rearm = currentTap != nil && tapLifecycleLock.withLock {
                KeyTapHealth.tapDisabled(.textSnippets, type: type, wanted: wanted, guard: &tapGuard)
            }
            // Keys went by unseen: a hold cannot be kept in order any more.
            releaseHold()
            if rearm, let currentTap {
                CGEvent.tapEnable(tap: currentTap, enable: true)
            } else if wanted {
                DispatchQueue.main.async { [weak self] in self?.park() }
            } else if currentTap != nil {
                DispatchQueue.main.async { [weak self] in self?.evaluate() }
            }
            return Unmanaged.passUnretained(event)
        }
        let userData = event.getIntegerValueField(.eventSourceUserData)
        let now = ProcessInfo.processInfo.systemUptime
        if type == .flagsChanged {
            // The executor's kick: its output is ready. Swallowed; a real
            // modifier change passes.
            guard userData == Self.relayMarker else {
                // Caps Lock and the Globe key can switch the input source.
                let modifier = event.getIntegerValueField(.keyboardEventKeycode)
                if modifier == Int64(kVK_CapsLock) || modifier == Int64(kVK_Function) {
                    let failed = stateLock.withLock { () -> [(Bool) -> Void] in
                        perform(gate.sourceMayChange(now: now), proxy: proxy)
                        return waitersOfLostPlans()
                    }
                    if !failed.isEmpty { DispatchQueue.main.async { failed.forEach { $0(false) } } }
                }
                return Unmanaged.passUnretained(event)
            }
            let secureInput = IsSecureEventInputEnabled()
            var skips: [LayoutFixSkip] = []
            var diagnostics: [TypingDiagnostic] = []
            let (start, failed, posted, notices) = stateLock.withLock {
                () -> (ClaimedPlan?, [(Bool) -> Void], [(Bool) -> Void], [LayoutFixNotice]) in
                // A kick that outlived its hold posts nothing.
                let failed = waitersOfLostPlans()
                let response = gate.kick(secureInput: secureInput, now: now)
                perform(response.commands, proxy: proxy)
                let posted = kickWaiters.map(\.done)
                kickWaiters = []
                skips = gate.takeSkips()
                diagnostics = gate.takeDiagnostics()
                let changes = [LayoutFixNotice](repeating: .changed, count: gate.takeChanges())
                return (response.start, failed, posted, response.notices + changes)
            }
            Self.logSkips(skips)
            Self.diagnose(diagnostics)
            if !failed.isEmpty || !posted.isEmpty || !notices.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    failed.forEach { $0(false) }
                    posted.forEach { $0(true) }
                    if !notices.isEmpty { self?.layoutFixNotices?(notices) }
                }
            }
            if let start { self.start(start) }
            return nil
        }
        let raw: RawKey
        var secureInput = false
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            raw = RawKey(kind: .mouseDown, origin: .physical,
                         stroke: KeyStroke(keyCode: 0, rawFlags: 0), isRepeat: false, characters: "")
        case .keyDown:
            let origin = OwnKeyEvent.origin(ofUserData: userData)
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            if origin == .physical {
                secureInput = IsSecureEventInputEnabled()
                event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &characters)
            }
            raw = RawKey(kind: .keyDown,
                         origin: origin,
                         stroke: KeyStroke(keyCode: UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)),
                                           rawFlags: event.flags.rawValue),
                         isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                         characters: String(utf16CodeUnits: characters, count: length))
        default:
            return Unmanaged.passUnretained(event)
        }
        // The per-app switch is judged where the keys go (P01): Spotlight's
        // panel over the app in front. Looked up outside the lock, at a click
        // or a word's end, and only while some app is excluded.
        var launcher: String??
        switch TypingEvent(raw, secureInput: secureInput) {
        case .pointer?, .boundary?:
            if stateLock.withLock({ gate.layoutFix?.config.ignoredApps.isEmpty == false }) {
                launcher = .some(Self.spotlightPanel?.bundleID)
            }
        default:
            break
        }
        var skips: [LayoutFixSkip] = []
        var diagnostics: [TypingDiagnostic] = []
        let (response, failed) = stateLock.withLock { () -> (GateResponse, [(Bool) -> Void]) in
            if let launcher { gate.launcher = launcher }
            let response = gate.receive(raw, secureInput: secureInput, now: now)
            if let ticket = response.keep, kept[ticket] == nil { kept[ticket] = event.copy() }
            perform(response.commands, proxy: proxy)
            skips = gate.takeSkips()
            diagnostics = gate.takeDiagnostics()
            return (response, waitersOfLostPlans())
        }
        Self.logSkips(skips)
        Self.diagnose(diagnostics)
        if !failed.isEmpty { DispatchQueue.main.async { failed.forEach { $0(false) } } }
        if let start = response.start { self.start(start) }
        return response.pass ? Unmanaged.passUnretained(event) : nil
    }

    /// Hands a claimed plan to the executor and sets the watchdog on it.
    private func start(_ claimed: ClaimedPlan) {
        DispatchQueue.main.async { [weak self] in self?.run(claimed) }
        for limit in [TypingGate.pickUpLimit, TypingGate.finishLimit] {
            watchdogQueue.asyncAfter(deadline: .now() + limit + 0.05) { [weak self] in
                self?.releaseHold(onlyIfExpired: true)
            }
        }
    }

    /// Ends a hold without the executor. There is no tap callback to post
    /// from here, so the keys go back at the HID tap, marked, and may land
    /// behind keys typed after them: order is given up, no key is.
    private func releaseHold(onlyIfExpired: Bool = false) {
        let failed = stateLock.withLock { () -> [(Bool) -> Void] in
            if onlyIfExpired, !gate.expired(now: ProcessInfo.processInfo.systemUptime) { return [] }
            perform(gate.release(), proxy: nil)
            return waitersOfLostPlans()
        }
        if !failed.isEmpty { DispatchQueue.main.async { failed.forEach { $0(false) } } }
    }

    /// Under the state lock: the waiters whose hold no longer exists.
    private func waitersOfLostPlans() -> [(Bool) -> Void] {
        guard !kickWaiters.isEmpty else { return [] }
        let lost = kickWaiters.filter { !gate.isHolding($0.plan) }.map(\.done)
        kickWaiters.removeAll { !gate.isHolding($0.plan) }
        return lost
    }

    /// Under the state lock. With a proxy the events enter right behind the
    /// one being handled, ahead of everything the tap has not seen, and do
    /// not come back to it. Without one they go to the HID tap.
    private func perform(_ commands: [GateCommand], proxy: CGEventTapProxy?) {
        func post(_ event: CGEvent?) {
            guard let event else { return }
            if let proxy { event.tapPostEvent(proxy) } else { event.post(tap: .cghidEventTap) }
        }
        for command in commands {
            switch command {
            case .output(let output):
                let source = CGEventSource(stateID: .hidSystemState)
                source?.userData = Self.outputMarker
                for key in output.posted {
                    guard let event = CGEvent(keyboardEventSource: source, virtualKey: key.keyCode, keyDown: key.down)
                    else { continue }
                    if let flags = key.flags { event.flags = CGEventFlags(rawValue: flags) }
                    if let text = key.text {
                        let units = Array(text.utf16)
                        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    }
                    post(event)
                }
            case .sendOn(let ticket):
                // The person's own key, as it was, and a key up made from
                // it: the physical key up went by on its own.
                guard let down = kept.removeValue(forKey: ticket), let up = down.copy() else { continue }
                up.type = .keyUp
                if proxy == nil {
                    down.setIntegerValueField(.eventSourceUserData, value: Self.relayMarker)
                    up.setIntegerValueField(.eventSourceUserData, value: Self.relayMarker)
                }
                post(down)
                post(up)
            case .discard(let ticket):
                kept[ticket] = nil
            }
        }
    }

    /// Debug level only, so not kept on disk: why the layout fix left a
    /// word as typed. Never the word.
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "io.github.qaws81877.fixdock",
                                    category: "layoutFix")

    /// Kept on disk, in the diagnostics log: reasons and counts, never a key
    /// or a word. Any thread.
    private static func diagnose(_ diagnostics: [TypingDiagnostic]) {
        for diagnostic in diagnostics {
            guard case .firstAfterChange(var read) = diagnostic else {
                KeyTapHealth.note(diagnostic.line)
                continue
            }
            // With the source macOS names, which is read on the main thread only.
            DispatchQueue.main.async {
                let id = InputSwitchCapsLock.currentSourceID()
                read.macOS = LayoutFixPolicy.source(ofID: id).map { "\($0)" } ?? "another source"
                read.layout = layoutName(InputSwitchCapsLock.currentLayoutID())
                KeyTapHealth.note(TypingDiagnostic.firstAfterChange(read).line)
            }
        }
    }

    /// Main thread. Gives a plain plan up before it posts anything.
    private func giveUp(_ id: PlanID, _ why: TypingDiagnostic.GiveUpReason, whileTyping: Bool) {
        Self.diagnose([.gaveUp(why, whileTyping: whileTyping)])
        submit(id, [], last: true, abandoned: true)
    }

    /// A hand-off that did not move the source to its target.
    private static func noteHandOff(_ outcome: InputSwitchHandOff.Outcome, whileTyping: Bool) {
        guard outcome != .arrived, outcome != .alreadyThere else { return }
        diagnose([.handOff(outcome, whileTyping: whileTyping)])
    }

    private static func logSkips(_ skips: [LayoutFixSkip]) {
        for skip in skips {
            switch skip {
            case .ignoredApp: log.debug("layout fix: kept, ignored app")
            case .rule(let reason): log.debug("layout fix: kept, rule \(String(describing: reason), privacy: .public)")
            case .stopped(let reason):
                log.debug("layout fix: stopped, \(String(describing: reason), privacy: .public)")
            }
        }
    }

    // MARK: - Executor

    /// Main thread. Turns the plan into output and hands it to the gate;
    /// the tap posts it. Whatever happens, the plan ends with a last
    /// `submit` or finds its hold gone.
    private func run(_ claimed: ClaimedPlan) {
        let id = claimed.id
        guard stateLock.withLock({ gate.begin(id) }) else { return }
        guard case .snippet(let insert)? = claimed.plan.steps.first else {
            guard claimed.plan.steps.first == .waitForCommandUp else {
                runPlain(id, claimed.plan.steps, midWord: claimed.plan.midWord)
                return
            }
            afterCommandUp { [weak self] up in
                // ⌘ held past the wait: the undo is dropped, its ⌘Z too.
                guard up else {
                    self?.submit(id, [], last: true)
                    return
                }
                self?.runPlain(id, Array(claimed.plan.steps.dropFirst()), midWord: claimed.plan.midWord)
            }
            return
        }
        // Only an explicit clipboard variable pays for a synchronous read;
        // the multiline write itself runs on the shared pasteboard lane.
        let clipboard = TextSnippetSupport.needsClipboard(insert.template)
            ? NSPasteboard.general.string(forType: .string)
            : nil
        // `caretSteps` is 0 without a {{cursor}} marker: no arrows, the
        // output stays as it was.
        let expanded = TextSnippetSupport.expansion(
            insert.template,
            date: Date(),
            clipboard: clipboard
        )
        let text = expanded.text

        if TextSnippetSupport.requiresPaste(text) {
            let payload = TextSnippetSupport.pastePayload(text: text, trailingText: insert.trailingText)
            let shortcut = KeyStroke(keyCode: UInt16(kVK_ANSI_V), rawFlags: CGEventFlags.maskCommand.rawValue)
            let accepted = TransientPaste.shared.paste(
                payload,
                didFail: { [weak self] in
                    // The paste gave up after it was accepted: the swallowed
                    // key is typed again, as it always was on this path.
                    self?.submit(id, insert.failure.map { [.key($0)] } ?? [], last: true)
                },
                postShortcut: { [weak self] done in
                    guard let self else { return done(false) }
                    // Backspaces and Command-V down in one batch, the key up
                    // 40 ms later, as the paste has always been spaced.
                    self.submit(id, Self.deletes(insert.deleteCount, typed: insert.typedTrigger) + [.keyDown(shortcut)],
                                last: false) { posted in
                        guard posted else { return done(false) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                            // The caret goes back to the marker behind the
                            // key up, as the executor's own marked keys.
                            self.submit(id, [.keyUp(shortcut)] + TextSnippetSupport.caretReturn(expanded.caretSteps),
                                        last: true) { postedUp in
                                // The hold went away between the two: the
                                // key up still has to follow its key down.
                                if !postedUp { self.stateLock.withLock { self.perform([.output(.keyUp(shortcut))], proxy: nil) } }
                                done(true)
                            }
                        }
                    }
                }
            )
            // A busy transient paste fails open to normal typing.
            if !accepted { submit(id, [], last: true, abandoned: true) }
            return
        }

        // Typed injection instead of pasting: the clipboard stays untouched.
        let erase: [OutputEvent]
        if insert.typedTrigger.isEmpty, Self.spotlightPanel != nil {
            // A trigger typed in Korean, in Spotlight's panel: a backspace
            // there only ends a composing jamo once it has shown, so "ㅋ1"
            // kept its ㅋ at a person's pace (owner, 2026-11-24). Selecting
            // back over what the trigger shows and typing over it takes the
            // whole trigger at any pace (2026-11-25).
            let selectBack = KeyStroke(keyCode: UInt16(kVK_LeftArrow), rawFlags: CGEventFlags.maskShift.rawValue)
            erase = Array(repeating: .key(selectBack), count: insert.shownLength)
        } else {
            erase = Self.deletes(insert.deleteCount, typed: insert.typedTrigger)
        }
        let events = TextSnippetSupport.typedOutput(text, trailing: insert.trailing, caretSteps: expanded.caretSteps)
        guard !erase.isEmpty else {
            submit(id, events, last: true)
            return
        }
        // The text follows 40 ms later, or Safari's and Spotlight's fields
        // lose or keep part of it (list A; owner, 2026-11-24); keys typed
        // meanwhile stay held.
        submit(id, erase, last: false) { [weak self] posted in
            guard posted else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                self?.submit(id, events, last: true)
            }
        }
    }

    /// Spotlight's search panel while it is on screen: it takes the keys and
    /// leaves the app in front as it was (macOS 27: the Siri AI app).
    private static let launcherBundleIDs: Set<String> = ["com.apple.campo", "com.apple.Spotlight"]

    /// The process of Spotlight's panel, while it is on screen.
    private static var spotlightPanel: (pid: pid_t, bundleID: String)? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        for window in windows where (window[kCGWindowLayer as String] as? Int ?? 0) > 0 {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
                  launcherBundleIDs.contains(bundleID) else { continue }
            return (pid, bundleID)
        }
        return nil
    }

    /// The process whose field the keys go to: Spotlight's panel while it is
    /// up, else the app in front. Its field is the one the plans read and
    /// erase in (owner, 2026-11-25: the layout fix read the app behind
    /// Spotlight and left every word there as typed).
    private static var keyTaker: pid_t? {
        spotlightPanel?.pid ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    /// The characters a plain plan's backspaces erase, from the text its
    /// first step had the field show, counted back from the end: one per
    /// key where the step checks the keys as typed, else as many as the
    /// composed count takes. Nil when no count fits: the backspaces go out
    /// then.
    private static func selectBackLength(_ steps: [PlanStep]) -> Int? {
        var shown: String
        switch steps.first {
        case .expect(let text)?, .expectWordStart(let text)?: shown = text
        default: return nil
        }
        var total = 0
        for case .backspaces(let count, let completionCheck) in steps {
            let erased = completionCheck == nil
                ? HangulTwoSet.charactersErased(by: count, from: shown)
                : (count <= shown.count ? count : nil)
            guard let erased else { return nil }
            total += erased
            shown = String(shown.dropLast(erased))
        }
        return total > 0 ? total : nil
    }

    /// Main thread. A plan of plain steps (the layout fix). It needs the
    /// field in front to be another app's: with a FixDock window key, the
    /// backspaces would not land where the word is.
    private func runPlain(_ id: PlanID, _ steps: [PlanStep], midWord: MidWordStep? = nil) {
        var steps = steps
        var handOff: TypedSource?
        if case .handOff(let target)? = steps.last {
            handOff = target
            steps.removeLast()
        }
        let whileTyping = midWord != nil
        guard !Self.ownWindowIsKey else {
            giveUp(id, .ownWindowKey, whileTyping: whileTyping)
            return
        }
        // M5: a change while typing erases nothing unless the source can be
        // handed over now; the word is then judged at its end (D3).
        if let midWord, midWord.needsHandOff,
           !(AppFeature.inputSwitch.isAvailable
             && InputSwitchService.shared.canHandOff(to: midWord.target == .latin ? .english : .korean)) {
            giveUp(id, .noHandOff, whileTyping: whileTyping)
            return
        }
        // Secure input is never read and never corrected.
        if IsSecureEventInputEnabled() {
            giveUp(id, .secureInput, whileTyping: whileTyping)
            return
        }
        // Fail closed: a field that does not say, or says something else,
        // keeps its text (owner's Discord, 2026-11-13: correct Korean was
        // erased because the keys had been read as Latin letters).
        let front = Self.keyTaker
        var markedLength = 0
        var caretBefore: Int?
        var shownBefore: String?
        var expectText: String?
        var compareText = false
        if case .expect(let shown)? = steps.first {
            let read = front.flatMap {
                SelectedTextReader.expectProbe(processID: $0, length: shown.utf16.count, timeout: 0.15, withUnitInFront: false)
            }
            guard let probed = read, probed.text == shown else {
                if let read {
                    // This probe reads no unit in front: the caret says whether the word starts the field.
                    Self.diagnose([.fieldRead(LayoutFixPlanner.fieldShape(read: read.text, expected: shown, caret: read.caret,
                                                                          marked: read.markedLength,
                                                                          atFieldStart: read.caret == shown.utf16.count))])
                }
                giveUp(id, read == nil ? .fieldUnreadable : .fieldMismatch, whileTyping: whileTyping)
                return
            }
            markedLength = probed.markedLength
            caretBefore = probed.caret
            shownBefore = probed.textBeforeCaret
            expectText = shown
            compareText = probed.textBeforeCaret != nil
        }
        // A word typed since an edit: the field also says where it starts
        // (7.10). Anything else in front of it keeps the text as it is.
        if case .expectWordStart(let word)? = steps.first {
            let read = front.flatMap {
                SelectedTextReader.expectProbe(processID: $0, length: word.utf16.count, timeout: 0.15, withUnitInFront: true)
            }
            guard let probed = read, LayoutFixPlanner.showsWordStart(word, read: probed.text, atFieldStart: probed.atFieldStart) else {
                var why = TypingDiagnostic.GiveUpReason.fieldUnreadable
                if let read {
                    let shown = read.atFieldStart ? read.text : String(read.text.dropFirst())
                    why = shown == word ? .notWordStart : .fieldMismatch
                    Self.diagnose([.fieldRead(LayoutFixPlanner.fieldShape(read: shown, expected: word, caret: read.caret,
                                                                          marked: read.markedLength,
                                                                          atFieldStart: read.atFieldStart))])
                }
                giveUp(id, why, whileTyping: whileTyping)
                return
            }
            markedLength = probed.markedLength
            caretBefore = probed.caret
            shownBefore = probed.textBeforeCaret
            expectText = word
            compareText = probed.textBeforeCaret != nil
        }
        // A marked range is still composing: a backspace takes one jamo.
        // Select back over the word, as Spotlight already does, or abandon
        // when the length to select is not known. Spotlight keeps select-back
        // even with no marked range ("ㅗhello", owner 2026-11-25; a Latin word
        // lost a letter at a person's pace).
        let selectLen = Self.selectBackLength(steps)
        let shape = LayoutFixPlanner.eraseShape(markedLength: markedLength, selectBackLength: selectLen)
        if shape == .abandon {
            stopAndKick(id, .landing)
            return
        }
        let spotlightSelect = Self.spotlightPanel == nil ? nil : selectLen
        let useSelectBack = shape == .selectBack || spotlightSelect != nil
        let selectCount = shape == .selectBack ? selectLen : spotlightSelect
        var events: [OutputEvent] = []
        if useSelectBack, let selectCount {
            events = Array(repeating: .key(KeyStroke(keyCode: UInt16(kVK_LeftArrow), rawFlags: CGEventFlags.maskShift.rawValue)), count: selectCount)
        }
        for step in steps {
            switch step {
            case .backspaces(let count, let completionCheck):
                if !useSelectBack { events += Self.deletes(count, typed: completionCheck ?? "") }
            case .text(let text):
                events += OutputEvent.typing(text)
            case .key(let stroke):
                events.append(.key(stroke))
            case .snippet, .waitForCommandUp, .expect, .expectWordStart, .handOff:
                break
            }
        }
        let removed: String
        if useSelectBack, let selectCount, let expectText {
            removed = String(expectText.suffix(selectCount))
        } else {
            removed = expectText ?? ""
        }
        let expecting = LayoutFixPlanner.EraseExpect(shownBefore: shownBefore ?? removed, removed: removed,
                                                    caretBefore: caretBefore, selectBack: useSelectBack)
        if let midWord {
            runMidWord(id, events, midWord, expecting: expecting, compareText: compareText)
            return
        }
        // Safari's fields with the Korean input method drop text that
        // comes right behind the backspaces taking down an open
        // syllable (owner list A, 2026-11-13: the word went, the
        // English never came). The text follows 40 ms later, as the
        // paste's key up does; keys typed meanwhile stay held. One re-read
        // in that gap: if the erase did not land, the replacement does not go.
        guard expectText != nil,
              let split = events.firstIndex(where: { if case .text = $0 { return true } else { return false } }),
              split > 0 else {
            finish(id, events, handOff: handOff)
            return
        }
        let rest = Array(events[split...])
        let origin = front
        submit(id, Array(events[..<split]), last: false) { [weak self] posted in
            guard let self, posted else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                self.finishIfLanded(id, rest, handOff: handOff, origin: origin, expecting: expecting, compareText: compareText)
            }
        }
    }

    /// Main thread. A plain plan's last output; with a hand-off, the source
    /// is asked for once that output is posted (D14), and the keys typed
    /// meanwhile stay held until it lands or the fast switch gives up.
    private func finish(_ id: PlanID, _ events: [OutputEvent], handOff target: TypedSource?) {
        // Never creates the fast switch's service when it is not installed.
        guard let target, AppFeature.inputSwitch.isAvailable else {
            submit(id, events, last: true)
            return
        }
        submit(id, events, last: false) { [weak self] posted in
            guard let self, posted, self.stateLock.withLock({ self.gate.handingOff(id) }) else { return }
            InputSwitchService.shared.handOff(to: target == .latin ? .english : .korean,
                                              timeout: LayoutFixThresholds().handOffTimeout) { outcome in
                Self.noteHandOff(outcome, whileTyping: false)
                self.submit(id, [], last: true, unjudged: outcome.pulseSent)
            }
        }
    }

    /// Main thread. The rest of a mid-word plan (3.4, 5.5): the erase goes
    /// out, the source is asked for, and the word's keys go out again where
    /// it landed (`LayoutFixPlanner.afterHandOff`), with the keys typed
    /// meanwhile held behind them. If another app is in front by then,
    /// nothing more goes out (D16).
    private func runMidWord(_ id: PlanID, _ erase: [OutputEvent], _ step: MidWordStep,
                            expecting: LayoutFixPlanner.EraseExpect, compareText: Bool) {
        let front = Self.keyTaker
        submit(id, erase, last: false) { [weak self] posted in
            guard let self, posted, self.stateLock.withLock({ self.gate.handingOff(id) }) else { return }
            let landed = { [weak self] (outcome: InputSwitchHandOff.Outcome) in
                guard let self else { return }
                Self.noteHandOff(outcome, whileTyping: true)
                // Text right behind the backspaces of an open syllable is lost
                // in Safari's fields (list A), and keys sent right after the
                // source changed lose one (owner, 2026-11-23: pushㅏ and
                // 싸ㅣ버거 in 19 of 66 real tries, 2 of 31 after 20 ms, none
                // of 33 after 40 ms). Both wait 40 ms, as at a word end.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                    self.endMidWord(id, step, outcome: outcome, front: front, expecting: expecting, compareText: compareText)
                }
            }
            guard AppFeature.inputSwitch.isAvailable else { return landed(.unavailable) }
            InputSwitchService.shared.handOff(to: step.target == .latin ? .english : .korean,
                                              timeout: LayoutFixThresholds().handOffTimeout, completion: landed)
        }
    }

    /// Main thread. The last batch of a mid-word plan, by where the source
    /// landed; nothing if another app is in front now (D16). The same landing
    /// check as a word end, before the replacement keys are built.
    private func endMidWord(_ id: PlanID, _ step: MidWordStep, outcome: InputSwitchHandOff.Outcome, front: pid_t?,
                            expecting: LayoutFixPlanner.EraseExpect, compareText: Bool,
                            check: LayoutFixPlanner.LandingCheck = .init()) {
        guard Self.keyTaker == front else {
            submit(id, [], last: true, unjudged: true, midWord: .dropped)
            return
        }
        if IsSecureEventInputEnabled() {
            stopAndKick(id, .secure)
            return
        }
        if let front {
            var check = check
            switch checkLanding(origin: front, expecting: expecting, compareText: compareText, &check) {
            case .proceed:
                break
            case .readAgain(let delay):
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.endMidWord(id, step, outcome: outcome, front: front, expecting: expecting,
                                     compareText: compareText, check: check)
                }
                return
            case .stop:
                stopAndKick(id, .landing)
                return
            }
        }
        // A third source is never read as one of the two.
        let live = outcome == .otherSource ? nil : LayoutFixPolicy.source(ofID: InputSwitchCapsLock.currentSourceID())
        let after = LayoutFixPlanner.afterHandOff(step, live: live)
        var events: [OutputEvent] = []
        for planStep in after.steps {
            switch planStep {
            case .key(let stroke): events.append(.key(stroke))
            case .text(let text): events += OutputEvent.typing(text)
            default: break
            }
        }
        // As text, nothing tells the source the held keys land in.
        submit(id, events, last: true, unjudged: after.result == .text, midWord: after.result)
    }

    /// Main thread. The replacement follows only when the erase landed, or
    /// when the field cannot be read. A switch after the erase does not type
    /// into the app now in front: the tap cannot address a pid. Secure input
    /// is not read.
    private func finishIfLanded(_ id: PlanID, _ events: [OutputEvent], handOff: TypedSource?,
                                origin: pid_t?, expecting: LayoutFixPlanner.EraseExpect, compareText: Bool,
                                check: LayoutFixPlanner.LandingCheck = .init()) {
        if IsSecureEventInputEnabled() {
            stopAndKick(id, .secure)
            return
        }
        guard let origin, Self.keyTaker == origin else {
            stopAndKick(id, .landing)
            return
        }
        var check = check
        switch checkLanding(origin: origin, expecting: expecting, compareText: compareText, &check) {
        case .proceed:
            finish(id, events, handOff: handOff)
        case .readAgain(let delay):
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.finishIfLanded(id, events, handOff: handOff, origin: origin, expecting: expecting,
                                     compareText: compareText, check: check)
            }
        case .stop:
            stopAndKick(id, .landing)
        }
    }

    /// One read of the field for `check`. When the text before the erase was
    /// not read, only an unmoved caret says the erase did not land; anything
    /// else is unreadable. The read that stops the plan is logged in counts.
    private func checkLanding(origin: pid_t, expecting: LayoutFixPlanner.EraseExpect, compareText: Bool,
                              _ check: inout LayoutFixPlanner.LandingCheck) -> LayoutFixPlanner.LandingCheck.Next {
        let read = SelectedTextReader.reread(processID: origin, timeout: 0.15)
        let landing: LayoutFixPlanner.EraseLanding
        if !compareText, !expecting.selectBack {
            let unmoved = read.map { $0.caret == expecting.caretBefore && $0.selectionLength == 0 } ?? false
            landing = unmoved ? .stopped : .unreadable
        } else {
            landing = LayoutFixPlanner.afterErase(read, expecting: expecting)
        }
        let next = check.next(landing)
        if next == .stop { Self.diagnose([.landingRead(LayoutFixPlanner.landingRead(read, expecting: expecting))]) }
        return next
    }

    /// The replacement must not follow. Logs the stop on this thread, the
    /// same line the tap logs, and kicks so the swallowed key is discarded
    /// rather than sent on.
    private func stopAndKick(_ id: PlanID, _ reason: StopReason) {
        var diagnostics: [TypingDiagnostic] = []
        let accepted = stateLock.withLock { () -> Bool in
            guard gate.stopRemainder(id, reason) else { return false }
            Self.logSkips(gate.takeSkips())
            diagnostics = gate.takeDiagnostics()
            return true
        }
        Self.diagnose(diagnostics)
        if accepted { postKick() }
    }

    /// Main thread. `then(true)` once ⌘ is up, checked every 15 ms as the
    /// paste waits for modifiers; `then(false)` if it is still down after
    /// 1.5 s, well inside the hold's limit.
    private func afterCommandUp(tries: Int = 100, _ then: @escaping (Bool) -> Void) {
        guard CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand) else { return then(true) }
        guard tries > 0 else { return then(false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) { [weak self] in
            self?.afterCommandUp(tries: tries - 1, then)
        }
    }

    /// Main thread. Gives output to the gate and kicks the tap to post it.
    /// `then` hears true once it is posted, false if the hold is gone.
    private func submit(_ id: PlanID, _ events: [OutputEvent], last: Bool, abandoned: Bool = false,
                        unjudged: Bool = false, midWord: MidWordResult? = nil, then: ((Bool) -> Void)? = nil) {
        let accepted = stateLock.withLock { () -> Bool in
            guard gate.submit(id, events, last: last, abandoned: abandoned, unjudged: unjudged, midWord: midWord)
            else { return false }
            if let then { kickWaiters.append((id, then)) }
            return true
        }
        guard accepted else {
            then?(false)
            return
        }
        postKick()
    }

    /// Wakes the tap to post what the gate has pending.
    private func postKick() {
        // A modifier event that changes nothing: no app acts on it, and the
        // tap swallows it. Never a key, so never the fast switch's.
        guard let kick = CGEvent(source: CGEventSource(stateID: .hidSystemState)) else { return }
        kick.type = .flagsChanged
        kick.flags = CGEventSource.flagsState(.combinedSessionState)
        kick.setIntegerValueField(.eventSourceUserData, value: Self.relayMarker)
        kick.post(tap: .cghidEventTap)
    }

    /// Whether one of this app's windows takes the keys. A panel that never
    /// activates the app, like the island's scratchpad, is key while the app
    /// behind it stays frontmost, and that app's field is not where the
    /// backspaces land. AppKit is read on the main thread, where the
    /// backspaces are counted; anywhere else counts as ours, so no other app
    /// is asked.
    private static var ownWindowIsKey: Bool {
        guard Thread.isMainThread else { return true }
        return MainActor.assumeIsolated { NSApp.keyWindow != nil }
    }

    /// The backspaces that clear `deleteCount` characters, `typed` being the
    /// text they clear when it is known as typed. Asked right before they go
    /// out, so the count covers a completion the field shows by then. Typing
    /// waits while the field answers, so every question, up to five for a
    /// selection that looks like a completion, shares one short time limit.
    private static func deletes(_ deleteCount: Int, typed: String) -> [OutputEvent] {
        guard deleteCount > 0 else { return [] }
        // Without the text as typed there is nothing to check a selection
        // against, so the field is not asked.
        let app = ownWindowIsKey || typed.isEmpty ? nil : keyTaker
        let selection = app.flatMap {
            SelectedTextReader.focusedTextSelection(processID: $0, timeout: 0.15)
        }
        let count = TextSnippetSupport.triggerDeleteCount(
            deleteCount, typed: typed,
            focusedSelection: selection.map { (range: $0.range, textLength: $0.textLength) }
        ) { selection?.text(in: $0) }
        return Array(repeating: .key(KeyStroke(keyCode: UInt16(kVK_Delete), rawFlags: 0)), count: count)
    }
}
