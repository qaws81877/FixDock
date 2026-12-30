// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import CoreGraphics
import Combine

/// Guards only Command-Q, Command-W and Esc. The tap deliberately passes every
/// unrelated event without consulting the main app or Accessibility APIs.
/// `QuitProtectionGate` decides; this reads the keys and carries it out.
///
/// Adapted from upstream without its own app switcher: macOS's ⌘Tab is the
/// only switcher this tap has to yield to.
final class QuitProtectionService: ObservableObject {
    static let shared = QuitProtectionService()

    @Published private(set) var isRunning = false
    @Published private(set) var revision = 0

    private static let syntheticMarker = OwnKeyEvent.quitProtectionMarker
    /// On the Esc a finished hold posts. Not one of `OwnKeyEvent`'s on
    /// purpose: the typing tap has to take it for the Esc the person pressed
    /// and forget the word before it.
    private static let escapeMarker: Int64 = 0x464958444F434B45 // "FIXDOCKE"
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var activationObserver: NSObjectProtocol?
    private var holdTimer: Timer?
    private var pendingExpiry: DispatchWorkItem?
    private var gate = QuitProtectionGate()
    /// The key down `gate.pending` waits on, for the copy a hold posts.
    private var pendingEvent: CGEvent?
    private var nativeSwitcherSessionActive = false
    private var frontmostBundleIdentifier: String?
    private var frontmostProcessIdentifier: pid_t?
    private var permissionWatch: AnyCancellable?
    private var permissionPoll: Timer?
    private var tapRetry: Timer?
    private var tapGuard = KeyTapGuard()
    private let hud = QuitProtectionHUD()

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in
            self?.syncWithPreferences()
        }
        permissionWatch = Permissions.shared.$accessibility
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncWithPreferences() }
    }

    /// True while protection is wanted but Accessibility is missing, so the
    /// tap cannot exist. Settings and the panel show the request then.
    @Published private(set) var isWaitingForAccessibility = false

    func syncWithPreferences() {
        let enabled = AppFeature.quitWindowProtection.isAvailable
            && isEnabledForAnyShortcut
        let trusted = AXIsProcessTrusted()
        updatePermissionPoll(waiting: enabled && !trusted)
        guard SessionActivitySupport.tapShouldRun(
            featureWanted: enabled,
            accessibilityGranted: trusted,
            sessionIsActive: SessionActivity.shared.isActive
        ) else {
            stop()
            tapGuard = KeyTapGuard()
            return
        }
        start()
    }

    /// A grant made in System Settings sends no notification. While the tap
    /// is wanted and cannot run, re-read the grant every few seconds; with
    /// the grant in place or the feature off, nothing polls.
    private func updatePermissionPoll(waiting: Bool) {
        isWaitingForAccessibility = waiting
        guard waiting else {
            permissionPoll?.invalidate()
            permissionPoll = nil
            return
        }
        guard permissionPoll == nil else { return }
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            guard AXIsProcessTrusted() else { return }
            Permissions.shared.refresh()
            self?.syncWithPreferences()
        }
        permissionPoll = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    var isEnabledForAnyShortcut: Bool {
        QuitProtectionShortcut.allCases.contains { UserDefaults.standard.bool(forKey: $0.keys.enabled) }
    }

    func exceptions(for shortcut: QuitProtectionShortcut) -> [String] {
        QuitProtectionSupport.exceptions(for: shortcut, defaults: .standard)
    }

    func addException(_ bundleIdentifier: String, for shortcut: QuitProtectionShortcut) {
        var values = exceptions(for: shortcut)
        guard !bundleIdentifier.isEmpty, !values.contains(bundleIdentifier) else { return }
        values.append(bundleIdentifier)
        UserDefaults.standard.set(values.sorted(), forKey: shortcut.keys.exceptions)
        revision += 1
        syncWithPreferences()
    }

    func removeException(_ bundleIdentifier: String, for shortcut: QuitProtectionShortcut) {
        let values = exceptions(for: shortcut).filter { $0 != bundleIdentifier }
        UserDefaults.standard.set(values, forKey: shortcut.keys.exceptions)
        revision += 1
        syncWithPreferences()
    }

    // MARK: Lifecycle

    private func start() {
        guard !isRunning else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let attempt = tapGuard.attempt(at: now)
        guard attempt == .now else {
            KeyTapHealth.shared.report(.quitProtection, tapGuard.idleState)
            if case .wait(let delay) = attempt { scheduleTapRetry(after: delay) }
            return
        }
        guard installTap() else {
            // Accessibility reads as granted, yet the window server refused
            // the tap. Say so and try again rather than staying off silently.
            let delay = KeyTapHealth.tapRefused(.quitProtection, guard: &tapGuard, now: now)
            KeyTapHealth.shared.report(.quitProtection, tapGuard.idleState)
            if let delay { scheduleTapRetry(after: delay) }
            return
        }
        tapGuard.created(at: now)
        cancelTapRetry()
        KeyTapHealth.shared.report(.quitProtection, .running)
        isRunning = true
        let frontmost = NSWorkspace.shared.frontmostApplication
        frontmostBundleIdentifier = frontmost?.bundleIdentifier
        frontmostProcessIdentifier = frontmost?.processIdentifier
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            self?.applicationDidActivate(app)
        }
    }

    private func applicationDidActivate(_ app: NSRunningApplication) {
        updateGate { $0.appActivated(app.processIdentifier) }
        // The native switcher activates an app only as its session ends, and
        // a click on one of its icons ends it with Command still held.
        nativeSwitcherSessionActive = false
        frontmostBundleIdentifier = app.bundleIdentifier
        frontmostProcessIdentifier = app.processIdentifier
    }

    private func scheduleTapRetry(after delay: TimeInterval) {
        guard tapRetry == nil else { return }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            self?.tapRetry = nil
            self?.syncWithPreferences()
        }
        tapRetry = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func cancelTapRetry() {
        tapRetry?.invalidate()
        tapRetry = nil
    }

    private func stop(reporting state: KeyTapHealth.TapState = .off) {
        cancelTapRetry()
        KeyTapHealth.shared.report(.quitProtection, state)
        updateGate { $0 = QuitProtectionGate() }
        nativeSwitcherSessionActive = false

        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
        activationObserver = nil

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        tap = nil
        runLoopSource = nil
        isRunning = false
    }

    private func installTap() -> Bool {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.keyUp.rawValue)
            | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let service = Unmanaged<QuitProtectionService>
                    .fromOpaque(userInfo).takeUnretainedValue()
                return service.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    // MARK: Event routing

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // The key up that ends the swallow, or the release of Command that
            // closes the native switcher, may be among the events missed.
            nativeSwitcherSessionActive = false
            updateGate { $0.yield() }
            let enabled = AppFeature.quitWindowProtection.isAvailable
                && isEnabledForAnyShortcut
            let shouldRearm = SessionActivitySupport.tapShouldRun(
                featureWanted: enabled,
                accessibilityGranted: AXIsProcessTrusted(),
                sessionIsActive: SessionActivity.shared.isActive
            )
            // stop() clears `tap` right after switching it off, so a disable
            // it caused itself is not logged as a failure.
            let rearm = tap != nil
                && KeyTapHealth.tapDisabled(.quitProtection, type: type, wanted: shouldRearm, guard: &tapGuard)
            if rearm, let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            } else if shouldRearm, tap != nil {
                // Left off by the guard; start() schedules the next try.
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.stop(reporting: self.tapGuard.idleState)
                    self.syncWithPreferences()
                }
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.stop()
                    self?.syncWithPreferences()
                }
            }
            return Unmanaged.passUnretained(event)
        }
        guard isRunning, !isSynthetic(event) else {
            return Unmanaged.passUnretained(event)
        }

        // The native switcher keeps the original app frontmost while another
        // app is selected. Its Q must reach the Dock, never a confirmation
        // targeting that original app. Track the Command chord without an AX
        // query on the tap, including reverse navigation and dismissal.
        if !event.flags.contains(.maskCommand) {
            nativeSwitcherSessionActive = false
        } else if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            if opensNativeSwitcher(keyCode: keyCode, flags: event.flags) {
                nativeSwitcherSessionActive = true
            } else if keyCode == QuitProtectionShortcut.escapeKeyCode || (nativeSwitcherSessionActive
                && GlobalShortcut.layoutKeyLabel(for: keyCode, usesCommand: true) == ".") {
                nativeSwitcherSessionActive = false
            }
        }

        if deferToSwitcherIfNeeded() {
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .keyDown: return handleKeyDown(event)
        case .keyUp: return handleKeyUp(event)
        case .flagsChanged:
            updateGate { $0.flagsChanged(event.flags) }
            return Unmanaged.passUnretained(event)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func opensNativeSwitcher(keyCode: Int64, flags: CGEventFlags) -> Bool {
        QuitProtectionSupport.opensNativeSwitcher(keyCode: keyCode, flags: flags)
    }

    private func handleKeyDown(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let verdict = updateGate {
            $0.keyDown(Self.key(event),
                       targetProcessIdentifier: frontmostProcessIdentifier,
                       commandShortcut: { self.commandShortcut(for: event) },
                       configuration: { self.activeConfiguration(for: $0) })
        }
        return carryOut(verdict, event)
    }

    private func handleKeyUp(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        carryOut(updateGate {
            $0.keyUp(Self.key(event), commandShortcut: { self.commandShortcut(for: event) })
        }, event)
    }

    private func carryOut(_ verdict: QuitProtectionGate.Verdict, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        switch verdict {
        case .pass:
            return Unmanaged.passUnretained(event)
        case .passRemoving(let modifier):
            event.flags.remove(modifier.flag)
            return Unmanaged.passUnretained(event)
        case .swallow:
            return nil
        case .ask:
            beginPending(event)
            return nil
        case .confirm(let shortcut, let target, let modifier):
            confirm(shortcut: shortcut, event: event, targetProcessIdentifier: target, removing: modifier)
            return nil
        }
    }

    /// The settings that hold a shortcut back right now, or nil where it is
    /// free to pass.
    private func activeConfiguration(for shortcut: QuitProtectionShortcut) -> QuitProtectionConfiguration? {
        let configuration = QuitProtectionConfiguration(for: shortcut, defaults: .standard)
        guard configuration.protects(bundleIdentifier: frontmostBundleIdentifier),
              shortcut != .escape || !escapeIsFixDocks
        else { return nil }
        return configuration
    }

    /// FixDock's own panels take Esc without becoming the app in front: a key
    /// panel, a menu it is tracking, and scrolling capture, whose bar is never
    /// key and hears Esc from the app behind it. Cleaning mode needs nothing
    /// here: its tap sits ahead of this one.
    private var escapeIsFixDocks: Bool {
        NSApp.keyWindow != nil
            || RunLoop.main.currentMode == .eventTracking
            || ScreenshotService.shared.isCapturing
    }

    // MARK: Confirmation state

    /// Every change of the gate goes through here, so the timers and the
    /// notice of a wait never outlive it.
    private func updateGate<Result>(_ change: (inout QuitProtectionGate) -> Result) -> Result {
        let wasPending = gate.pending != nil
        let result = change(&gate)
        if wasPending, gate.pending == nil {
            stopPendingTimers()
            pendingEvent = nil
            hud.hide()
        }
        return result
    }

    /// While macOS's switcher is open its Q quits the selected app, so the
    /// press is the switcher's, and any press held here is dropped.
    private func deferToSwitcherIfNeeded() -> Bool {
        guard nativeSwitcherSessionActive else { return false }
        updateGate { $0.yield() }
        return true
    }

    private func stopPendingTimers() {
        holdTimer?.invalidate()
        holdTimer = nil
        pendingExpiry?.cancel()
        pendingExpiry = nil
    }

    private func beginPending(_ event: CGEvent) {
        guard let pending = gate.pending else { return }
        stopPendingTimers()
        pendingEvent = event

        let configuration = QuitProtectionConfiguration(for: pending.shortcut, defaults: .standard)
        switch pending.mode {
        case .hold:
            holdTimer = Timer.scheduledTimer(withTimeInterval: configuration.holdDurationMilliseconds / 1_000,
                                             repeats: false) { [weak self] _ in self?.completeHold() }
        case .doublePress:
            expirePending(after: (configuration.doublePressIntervalMilliseconds + 100) / 1_000)
        case .extraModifier:
            expirePending(after: 1.5)
        }
        showHUD(for: pending.shortcut, configuration: configuration)
    }

    private func expirePending(after delay: TimeInterval) {
        let expiry = DispatchWorkItem { [weak self] in self?.updateGate { $0.cancelPending() } }
        pendingExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: expiry)
    }

    private func completeHold() {
        guard !deferToSwitcherIfNeeded(), let event = pendingEvent,
              let held = updateGate({ $0.holdCompleted() }) else { return }
        confirm(shortcut: held.shortcut, event: event, targetProcessIdentifier: held.targetProcessIdentifier)
    }

    // MARK: Preferences and presentation

    private func showHUD(for shortcut: QuitProtectionShortcut, configuration: QuitProtectionConfiguration) {
        guard configuration.showFeedback else { return }
        let strings = L10n.shared.s
        let title: String
        switch configuration.mode {
        case .extraModifier:
            title = String(format: strings.quitProtectionExtraHUDFormat(for: shortcut),
                           "\(configuration.extraModifier.symbol)\(shortcut.symbol)")
        case .hold:
            title = String(format: strings.quitProtectionHoldHUDFormat(for: shortcut), shortcut.symbol)
        case .doublePress:
            title = String(format: strings.quitProtectionDoubleHUDFormat(for: shortcut), shortcut.symbol)
        }
        hud.show(title: title,
                 detail: shortcut == .escape ? strings.quitProtectionEscapeHeldHint : strings.quitProtectionCancelHint,
                 holdDeadline: configuration.mode == .hold ? holdTimer?.fireDate : nil)
    }

    // MARK: Event helpers

    private static func key(_ event: CGEvent) -> QuitProtectionGate.Key {
        QuitProtectionGate.Key(keyCode: event.getIntegerValueField(.keyboardEventKeycode),
                               flags: event.flags,
                               isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                               timestamp: event.timestamp)
    }

    private func commandShortcut(for event: CGEvent) -> QuitProtectionShortcut? {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        // Read from the keycap cache; this tap runs on the main run loop, so a
        // miss derives from the layout and backfills rather than answering nil.
        return QuitProtectionSupport.commandShortcut(
            keyCharacter: NSEvent(cgEvent: event)?.charactersIgnoringModifiers,
            keyCode: keyCode,
            commandLabel: GlobalShortcut.layoutKeyLabel(for: keyCode, usesCommand: true)
        )
    }

    private func isSynthetic(_ event: CGEvent) -> Bool {
        let marker = event.getIntegerValueField(.eventSourceUserData)
        return marker == Self.syntheticMarker || marker == Self.escapeMarker
    }

    private func confirm(shortcut: QuitProtectionShortcut,
                         event: CGEvent,
                         targetProcessIdentifier: pid_t?,
                         removing modifier: QuitProtectionExtraModifier? = nil) {
        guard !deferToSwitcherIfNeeded() else { return }
        let targetApp = targetProcessIdentifier.flatMap(NSRunningApplication.init(processIdentifier:))
        let targetBundleIdentifier = targetApp?.bundleIdentifier ?? frontmostBundleIdentifier
        if QuitProtectionSupport.usesNativeQuitRequest(for: shortcut,
                                                      bundleIdentifier: targetBundleIdentifier,
                                                      confirmedWithExtraModifier: modifier != nil),
           requestQuit(targetProcessIdentifier: targetProcessIdentifier) {
            return
        }
        postSyntheticPress(from: event, marker: shortcut == .escape ? Self.escapeMarker : Self.syntheticMarker,
                           removing: modifier)
    }

    @discardableResult
    private func requestQuit(targetProcessIdentifier: pid_t?) -> Bool {
        guard let targetProcessIdentifier,
              let app = NSRunningApplication(processIdentifier: targetProcessIdentifier)
        else { return false }
        return app.terminate()
    }

    /// Answers whether the press was posted, so a failed copy never leaves the
    /// key up travelling alone.
    private func postSyntheticKeyDown(from event: CGEvent, marker: Int64,
                                      removing modifier: QuitProtectionExtraModifier?) -> Bool {
        guard let copy = event.copy() else { return false }
        if let modifier { copy.flags.remove(modifier.flag) }
        copy.setIntegerValueField(.eventSourceUserData, value: marker)
        copy.post(tap: .cghidEventTap)
        return true
    }

    private func postSyntheticKeyUp(from event: CGEvent, marker: Int64,
                                    removing modifier: QuitProtectionExtraModifier?) {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        guard let copy = CGEvent(keyboardEventSource: nil,
                                 virtualKey: CGKeyCode(keyCode),
                                 keyDown: false) else { return }
        copy.flags = event.flags
        if let modifier { copy.flags.remove(modifier.flag) }
        copy.setIntegerValueField(.eventSourceUserData, value: marker)
        copy.post(tap: .cghidEventTap)
    }

    private func postSyntheticPress(from event: CGEvent, marker: Int64,
                                    removing modifier: QuitProtectionExtraModifier?) {
        guard postSyntheticKeyDown(from: event, marker: marker, removing: modifier) else { return }
        postSyntheticKeyUp(from: event, marker: marker, removing: modifier)
    }
}
