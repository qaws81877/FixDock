// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// One hold of the history shortcut with quick cycle paste on (#185). The
/// shortcut's Carbon hot key fires once when it goes down and again for each
/// repeat while it is held. A hold whose key comes up before any repeat is a
/// short press and opens the window as before; the first repeat starts the
/// cycle on the first item, each further one moves to the next, round, and
/// letting go of every key of the shortcut pastes the item shown.
struct ClipboardHistoryQuickCycleHold: Equatable {
    enum Outcome: Equatable {
        case wait
        case openWindow
        /// Nil when the history had nothing to cycle through.
        case paste(UUID?)
    }

    private(set) var presses = 1
    /// The window's order when the cycle began; later copies do not move it.
    private(set) var order: [UUID] = []

    var isCycling: Bool { presses > 1 }

    var current: UUID? {
        guard isCycling, !order.isEmpty else { return nil }
        return order[(presses - 2) % order.count]
    }

    var position: Int? { current == nil ? nil : (presses - 2) % order.count + 1 }

    mutating func repeated(order fresh: () -> [UUID]) {
        if !isCycling { order = fresh() }
        presses += 1
    }

    /// `keyDown`: the shortcut's key is down. `held`: it or any of the
    /// shortcut's modifiers is.
    func outcome(keyDown: Bool, held: Bool) -> Outcome {
        guard isCycling else { return keyDown ? .wait : .openWindow }
        return held ? .wait : .paste(current)
    }

    /// The history window's list with no search: pinned items first, then by
    /// day, each as the history holds them.
    static func order(_ entries: [ClipboardHistoryEntry], now: Date, calendar: Calendar) -> [UUID] {
        ClipboardHistorySections.grouped(entries, now: now, calendar: calendar).flatMap { $0.entries.map(\.id) }
    }
}

/// Quick cycle paste. While it is off, or FixDock cannot watch keys
/// (no Accessibility, or secure input on), `pressed` declines and the
/// shortcut opens the window as always. While a hold lasts, and only then,
/// two monitors see key-up and modifier changes; they never hold an event
/// back and nothing they see is kept. They only ask whether the shortcut's
/// keys are still down.
final class ClipboardHistoryQuickCycle {
    static let shared = ClipboardHistoryQuickCycle()

    static var isOn: Bool {
        ConsentToggle.isGranted(key: DefaultsKey.clipboardHistoryQuickCycle,
                                consentKey: DefaultsKey.clipboardHistoryQuickCycleConsentAt)
    }

    /// The key state the hold is judged on. Replaceable so a harness can play
    /// the keys without pressing them.
    var keyIsDown: (CGKeyCode) -> Bool = { CGEventSource.keyState(.combinedSessionState, key: $0) }
    var heldFlags: () -> CGEventFlags = { CGEventSource.flagsState(.combinedSessionState) }
    /// Monitors see keys only with Accessibility, and none while secure input
    /// is on; a hold they cannot end would leave the shortcut stuck.
    var canWatch: () -> Bool = { AXIsProcessTrusted() && !IsSecureEventInputEnabled() }

    private(set) var hold: ClipboardHistoryQuickCycleHold?
    private var shortcut = GlobalShortcut.clipboardHistoryDefault
    private var entries: [UUID: ClipboardHistoryEntry] = [:]
    private var openWindow: (() -> Void)?
    private var paste: ((UUID?) -> Void)?
    private var monitors: [Any] = []
    private let overlay = ClipboardHistoryQuickCycleOverlay()

    var isWatching: Bool { !monitors.isEmpty }
    var isShowingOverlay: Bool { overlay.isVisible }

    private init() {}

    /// The history shortcut fired. False when quick cycle paste does not take
    /// it, so the caller opens or closes the window as before.
    func pressed(_ shortcut: GlobalShortcut, entries: () -> [ClipboardHistoryEntry],
                 openWindow: @escaping () -> Void, paste: @escaping (UUID?) -> Void) -> Bool {
        if var hold {
            hold.repeated {
                let list = entries()
                self.entries = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                return ClipboardHistoryQuickCycleHold.order(list, now: Date(), calendar: .current)
            }
            self.hold = hold
            overlay.show(hold.current.flatMap { self.entries[$0] }, position: hold.position,
                         count: hold.order.count, shortcut: self.shortcut)
            return true
        }
        guard Self.isOn, canWatch() else { return false }
        hold = ClipboardHistoryQuickCycleHold()
        self.shortcut = shortcut
        self.openWindow = openWindow
        self.paste = paste
        let changed: (NSEvent) -> Void = { [weak self] _ in
            DispatchQueue.main.async { self?.check() }
        }
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: [.keyUp, .flagsChanged], handler: changed),
            NSEvent.addLocalMonitorForEvents(matching: [.keyUp, .flagsChanged]) { event in
                changed(event)
                return event
            },
        ].compactMap { $0 }
        // The key may have come up before the monitors were there.
        check()
        return true
    }

    private func check() {
        guard let hold, let code = CGKeyCode(exactly: shortcut.keyCode) else { return }
        let keyDown = keyIsDown(code)
        let held = keyDown || !heldFlags().intersection(Self.flags(shortcut.modifiers)).isEmpty
        let outcome = hold.outcome(keyDown: keyDown, held: held)
        guard outcome != .wait else { return }
        let openWindow = openWindow
        let paste = paste
        end()
        switch outcome {
        case .wait: break
        case .openWindow: openWindow?()
        case .paste(let id): paste?(id)
        }
    }

    private func end() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        overlay.hide()
        hold = nil
        entries = [:]
        openWindow = nil
        paste = nil
    }

    private static func flags(_ modifiers: GlobalShortcutModifiers) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        return flags
    }
}

/// The item a hold is on, with the keys' two hints, over the app in front.
/// It never takes the keys or the mouse.
final class ClipboardHistoryQuickCycleOverlay {
    private var panel: NSPanel?
    private static let width: CGFloat = 380

    var isVisible: Bool { panel?.isVisible == true }

    func show(_ entry: ClipboardHistoryEntry?, position: Int?, count: Int, shortcut: GlobalShortcut) {
        let panel = panel ?? Self.makePanel()
        self.panel = panel
        let view = NSHostingView(rootView: ClipboardHistoryQuickCycleView(
            entry: entry, position: position, count: count, shortcut: shortcut.displayString,
            strings: L10n.shared.s))
        let size = NSSize(width: Self.width, height: view.fittingSize.height)
        view.frame = NSRect(origin: .zero, size: size)
        panel.contentView = view
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(origin: .zero, size: size)
        panel.setFrame(NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private static func makePanel() -> NSPanel {
        let panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}

private struct ClipboardHistoryQuickCycleView: View {
    let entry: ClipboardHistoryEntry?
    let position: Int?
    let count: Int
    let shortcut: String
    let strings: Strings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: kind?.symbol ?? "doc.on.clipboard")
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 13))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let position {
                    Text("\(position.formatted()) / \(count.formatted())")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack(spacing: 12) {
                hint(shortcut, strings.clipboardHistoryQuickCycleHoldHint)
                hint("", strings.clipboardHistoryQuickCycleReleaseHint)
            }
        }
        .padding(14)
        .frame(width: 380, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var kind: ClipboardHistoryKind? {
        entry.map { ClipboardHistoryClassifier.kind(of: $0.content) }
    }

    private var title: String {
        guard let entry else { return strings.clipboardHistoryEmpty }
        if let name = entry.pinName { return name }
        switch entry.content {
        case .text(let text):
            return String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        case .file(let file):
            return URL(fileURLWithPath: file.path).lastPathComponent
        case .image:
            return ClipboardHistoryKind.image.title(strings)
        }
    }

    private func hint(_ keys: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            if !keys.isEmpty {
                Text(keys)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
            }
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}
