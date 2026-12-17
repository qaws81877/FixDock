// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// input-switch-plan: HotkeyPlan.restore for a record whose write may not have landed. A restore
// that put id 60 back can still owe its activateSettings run when the switch is turned on again
// and FixDock dies before its own write: the next restore must run activation, or macOS keeps
// applying the bare F-key while FixDock reports off (verify-input-switch-state, finding F2).

import Foundation
import XCTest
@testable import FixDock

private let controlSpace = HotkeyEntry(dictionary: HotkeyEntry.macDefaultDictionary)!
private let personsOther = HotkeyEntry(dictionary: ["enabled": true,
    "value": ["type": "standard", "parameters": [32, 49, 1_048_576]] as [String: Any]])!
private let f19 = HotkeyEntry(dictionary: HotkeyEntry.bareFunctionKeyDictionary(.f19))!

private func undo(_ phase: HotkeyPhase) -> HotkeyUndo {
    HotkeyUndo(original: .entry(controlSpace.raw), ownedKeyCodes: [FunctionKey.f19.virtualKeyCode], phase: phase)
}

final class InputSwitchPlanTests: XCTestCase {
    func testAWriteThatDidNotLandStillActivatesTheOriginal() {
        XCTAssertEqual(HotkeyPlan.restore(current: controlSpace, undo: undo(.writing)), .activateThenDrop)
        XCTAssertEqual(HotkeyPlan.restore(current: controlSpace, undo: undo(.restoring)), .activateThenDrop)
    }

    func testOursIsWrittenBackAndAnotherValueIsLeftAlone() {
        XCTAssertEqual(HotkeyPlan.restore(current: f19, undo: undo(.writing)), .write(.entry(controlSpace.raw)))
        XCTAssertEqual(HotkeyPlan.restore(current: personsOther, undo: undo(.writing)), .dropRecord)
        XCTAssertEqual(HotkeyPlan.restore(current: personsOther, undo: undo(.restoring)), .dropRecord)
        XCTAssertEqual(HotkeyPlan.restore(current: controlSpace, undo: undo(.active)), .dropRecord)
    }
}
