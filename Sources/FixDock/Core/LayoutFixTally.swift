// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

/// How many words the layout fix changed, and how many of those changes ⌘Z
/// took back, per day on this Mac (D5). Counts only: no word, key or app is
/// kept, and nothing reads it but the settings page.
struct LayoutFixTally: Codable, Equatable {
    struct Counts: Codable, Equatable {
        var changes = 0
        var reverts = 0

        /// Reverts per change, nil before the first change.
        var revertRate: Double? { changes > 0 ? Double(reverts) / Double(changes) : nil }
    }

    /// The days counted and shown, today included.
    static let window = 14

    /// By day number (`day(of:in:)`); only the last `window` days are kept.
    private(set) var days: [Int: Counts] = [:]

    mutating func countChange(on day: Int) {
        record(on: day) { $0.changes += 1 }
    }

    mutating func countRevert(on day: Int) {
        record(on: day) { $0.reverts += 1 }
    }

    func total(upTo today: Int) -> Counts {
        days.filter { (today - Self.window + 1...today).contains($0.key) }.values
            .reduce(into: Counts()) { total, day in
                total.changes += day.changes
                total.reverts += day.reverts
            }
    }

    /// A day number: days since 2001-01-01 counted in `calendar`, so a day
    /// starts at local midnight.
    static func day(of date: Date, in calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0)),
                                to: calendar.startOfDay(for: date)).day ?? 0
    }

    private mutating func record(on day: Int, _ change: (inout Counts) -> Void) {
        change(&days[day, default: Counts()])
        days = days.filter { $0.key > day - Self.window }
    }
}

/// The tally in this Mac's defaults. `SettingsBackup` leaves it out, and
/// nothing else reads the key.
struct LayoutFixTallyStore {
    let defaults: UserDefaults

    /// A value that does not decode, from a later format, starts over.
    func load() -> LayoutFixTally {
        defaults.data(forKey: DefaultsKey.layoutFixTally)
            .flatMap { try? JSONDecoder().decode(LayoutFixTally.self, from: $0) } ?? LayoutFixTally()
    }

    func save(_ tally: LayoutFixTally) throws {
        defaults.set(try JSONEncoder().encode(tally), forKey: DefaultsKey.layoutFixTally)
    }

    func reset() {
        defaults.removeObject(forKey: DefaultsKey.layoutFixTally)
    }
}
