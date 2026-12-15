// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import SwiftUI

/// What an option that widens FixDock's reach reads, keeps and sends, in the
/// words its consent sheet shows (owner decision D-003).
struct ConsentSheetText {
    let title: String
    let reads: String
    let stores: String
    let sends: String
    let confirm: String
}

/// The sheet shown before such an option turns on. Confirm and Cancel are
/// the only ways out; Escape cancels.
struct ConsentSheet: View {
    let text: ConsentSheetText
    let confirm: () -> Void
    let cancel: () -> Void
    @ObservedObject private var l10n = L10n.shared

    private var s: Strings { l10n.s }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.accentColor)
                Text(text.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                row(symbol: "eye", title: s.consentReadsTitle, body: text.reads)
                row(symbol: "internaldrive", title: s.consentStoresTitle, body: text.stores)
                row(symbol: "paperplane", title: s.consentSendsTitle, body: text.sends)
            }
            HStack {
                Spacer()
                Button(s.consentCancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(text.confirm, action: confirm)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func row(symbol: String, title: String, body: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .frame(width: 18)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(body)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A Settings switch for an option behind a consent sheet. Turning it on
/// shows the sheet; only its confirm turns the option on and records when
/// (`consentKey`, a date). Cancel leaves it off. Turning it off is at once.
/// The option counts as on only while both keys say so (`isGranted`).
struct ConsentToggle: View {
    let title: String
    let key: String
    let consentKey: String
    let text: ConsentSheetText
    /// After every change that took effect, with the new state.
    var changed: (Bool) -> Void = { _ in }
    @State private var isOn = false
    @State private var asking = false

    static func isGranted(key: String, consentKey: String, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key) && defaults.object(forKey: consentKey) is Date
    }

    var body: some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: { wanted in
            if wanted {
                asking = true
            } else {
                set(false)
            }
        }))
        .onAppear { isOn = Self.isGranted(key: key, consentKey: consentKey) }
        .sheet(isPresented: $asking) {
            ConsentSheet(text: text, confirm: {
                UserDefaults.standard.set(Date(), forKey: consentKey)
                asking = false
                set(true)
            }, cancel: {
                asking = false
            })
        }
    }

    private func set(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: key)
        isOn = on
        changed(on)
    }
}
