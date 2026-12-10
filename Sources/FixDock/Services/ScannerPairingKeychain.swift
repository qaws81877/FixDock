// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation
import Security

/// A device paired with this Mac (PAIR-6). `key` is the long-term key `L`.
struct ScannerPairedDevice: Codable, Equatable {
    let id: String
    let name: String
    let key: Data
    let pairedAt: Date

    /// PAIR-6: the name with the key's fingerprint, since every iPhone reports `iPhone`.
    var listName: String { "\(name) \(ScannerPairing.fingerprint(key))" }
}

/// Paired devices live only in the login Keychain: one generic password per
/// device under `service`, its account the device id. The key never goes to
/// a file, a log or the settings. Removing touches only that one item.
struct ScannerPairingKeychain {
    let service: String

    /// The app's own service, apart for the developer build.
    static let app = ScannerPairingKeychain(service: (Bundle.main.bundleIdentifier ?? AppInfo.bundleID) + ".scanner-receiver")

    /// The login Keychain does not return data for a match-all query, so
    /// the accounts come first and each device's data after.
    func devices() -> [ScannerPairedDevice] {
        var query = base()
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]] else { return [] }
        return items.compactMap { ($0[kSecAttrAccount as String] as? String).flatMap(device) }
            .sorted { $0.pairedAt < $1.pairedAt }
    }

    private func device(id: String) -> ScannerPairedDevice? {
        var query = base()
        query[kSecAttrAccount as String] = id
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(ScannerPairedDevice.self, from: data)
    }

    /// Adds the device, or replaces the one with its id.
    @discardableResult
    func save(_ device: ScannerPairedDevice) -> Bool {
        guard let data = try? JSONEncoder().encode(device) else { return false }
        var query = base()
        query[kSecAttrAccount as String] = device.id
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            query[kSecValueData as String] = data
            query[kSecAttrLabel as String] = "FixDock barcode scanner receiver"
            return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    /// PAIR-8: deletes this device's item and nothing else.
    @discardableResult
    func remove(deviceId: String) -> Bool {
        var query = base()
        query[kSecAttrAccount as String] = deviceId
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    private func base() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
    }
}
