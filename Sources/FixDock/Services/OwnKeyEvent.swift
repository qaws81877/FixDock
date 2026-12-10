// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import CoreGraphics

/// Recognises keyboard events this app posts itself, so a filter meant for
/// physical typing can leave them alone.
///
/// Quit Protection confirms a press by posting a copy of the hardware key
/// down, which starts with the hardware source's process id of 0, so the
/// copy carries this marker in its user data instead. Text Snippets types
/// through a source carrying its own marker. The input switch marks the
/// F-key pulse it posts, so its own tap lets the pulse through to macOS.
/// The typing tap has two: one on the replacement text it types, which keeps
/// the value text snippets always used, and one on the keys it gives back
/// after a hold and on the kick that wakes it. The barcode scanner receiver
/// types through a source carrying its own marker, so the typing tools never
/// take a scanned value for something the person typed.
enum OwnKeyEvent {
    static let quitProtectionMarker: Int64 = 0x464958444F434B51 // "FIXDOCKQ"
    static let textSnippetMarker: Int64 = 0x464958444F434B53 // "FIXDOCKS"
    static let inputSwitchMarker: Int64 = 0x464958444F434B48 // "FIXDOCKH"
    static let typingRelayMarker: Int64 = 0x464958444F434B52 // "FIXDOCKR"
    static let scannerReceiverMarker: Int64 = 0x464958444F434B42 // "FIXDOCKB"

    /// Who posted the event whose `eventSourceUserData` this is, as the
    /// typing tap sorts it.
    static func origin(ofUserData userData: Int64) -> KeyOrigin {
        switch userData {
        case textSnippetMarker: return .output
        case typingRelayMarker: return .relay
        case quitProtectionMarker, inputSwitchMarker, scannerReceiverMarker: return .otherOwn
        default: return .physical
        }
    }
}
