// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

/// When a key tap stops being put back. macOS switches off a tap that
/// answers too slowly and holds the keys it was waiting on, so switching
/// such a tap straight back on every time can keep the whole session's
/// input stalled; and a tap macOS keeps refusing is not worth asking for
/// every few seconds. Each tap service keeps one guard and asks it before
/// re-arming after a timeout and before calling `tapCreate`.
///
/// Pure: the caller passes the time (`ProcessInfo.systemUptime`).
struct KeyTapGuard: Equatable {
    /// This many timeouts within `timeoutWindow` park the tap. A stalled
    /// session showed three within 25 s; ordinary use shows none.
    static let timeoutLimit = 3
    static let timeoutWindow: TimeInterval = 60
    /// A parked tap is tried once more after this. A timeout within
    /// `timeoutWindow` of that try parks it again at once.
    static let parkPause: TimeInterval = 300
    /// The park that leaves the tap off for good: until the tool is turned
    /// off or FixDock restarts, either of which starts a new guard.
    static let parkLimit = 3
    /// The waits after each refused `tapCreate`. One more refusal after the
    /// last stops the tries.
    static let createDelays: [TimeInterval] = [3, 6, 12, 24, 48, 96, 192]

    enum Hold: Equatable {
        /// Timed out too often: no tap before `until`.
        case parked(until: TimeInterval)
        /// `tapCreate` refused: no new try before `until`.
        case waiting(until: TimeInterval)
        /// No tap until a new guard.
        case stopped
    }

    enum TimeoutVerdict: Equatable {
        case rearm
        /// Left off until `parkPause` has passed.
        case park
        /// Left off for good.
        case stop
    }

    enum Attempt: Equatable {
        case now
        case wait(TimeInterval)
        case never
    }

    private(set) var hold: Hold?
    private var timeouts: [TimeInterval] = []
    private var parks = 0
    private var refusals = 0
    /// After a parked tap is back: a timeout before this parks it again.
    private var probationEnd: TimeInterval?

    /// macOS switched the tap off for answering too slowly.
    mutating func timedOut(at now: TimeInterval) -> TimeoutVerdict {
        if let end = probationEnd {
            probationEnd = nil
            if now < end { return park(at: now) }
            parks = 0
        }
        timeouts = timeouts.filter { now - $0 < Self.timeoutWindow } + [now]
        return timeouts.count >= Self.timeoutLimit ? park(at: now) : .rearm
    }

    private mutating func park(at now: TimeInterval) -> TimeoutVerdict {
        timeouts = []
        parks += 1
        guard parks < Self.parkLimit else {
            hold = .stopped
            return .stop
        }
        hold = .parked(until: now + Self.parkPause)
        return .park
    }

    func attempt(at now: TimeInterval) -> Attempt {
        switch hold {
        case nil:
            return .now
        case .parked(let until), .waiting(let until):
            return now < until ? .wait(until - now) : .now
        case .stopped:
            return .never
        }
    }

    mutating func created(at now: TimeInterval) {
        refusals = 0
        if case .parked = hold { probationEnd = now + Self.timeoutWindow }
        hold = nil
    }

    /// `tapCreate` returned nil. The wait before the next try; nil once the
    /// tries stop.
    mutating func refused(at now: TimeInterval) -> TimeInterval? {
        guard refusals < Self.createDelays.count else {
            hold = .stopped
            return nil
        }
        let delay = Self.createDelays[refusals]
        refusals += 1
        hold = .waiting(until: now + delay)
        return delay
    }

    /// What a wanted tap that does not exist reads as.
    var idleState: KeyTapHealth.TapState {
        switch hold {
        case .parked: return .parked
        case .stopped: return .stopped
        case .waiting, nil: return .failed
        }
    }
}
