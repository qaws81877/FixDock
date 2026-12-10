// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import Foundation

/// The scanner link v1 test vectors, read from Tools/scanner-link in this
/// checkout, for the link and pairing tests.
enum ScannerLinkVectors {
    static let root: [String: Any] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Tools/scanner-link/vectors-v1.json")
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            preconditionFailure("cannot read the scanner link vectors")
        }
        return root
    }()

    static func item(_ array: String, _ id: String) -> [String: Any] {
        guard let item = (root[array] as? [[String: Any]])?.first(where: { $0["id"] as? String == id }) else {
            preconditionFailure("no vector \(id)")
        }
        return item
    }

    static func items(_ array: String, prefix: String) -> [[String: Any]] {
        (root[array] as? [[String: Any]] ?? []).filter { ($0["id"] as? String)?.hasPrefix(prefix) == true }
    }

    static func bytes(_ hex: String) -> Data {
        var data = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            data.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
        return data
    }

    /// A JSON value in one spelling, whatever its key order.
    static func canonical(_ object: Any) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .fragmentsAllowed]),
               encoding: .utf8)!
    }

    static func canonical(json data: Data) -> String {
        canonical(try! JSONSerialization.jsonObject(with: data))
    }
}
