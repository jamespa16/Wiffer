// lib/usb: boot-protocol keyboard reports (HID 1.11 appendix B.1;
// USB_ROADMAP.md, USB5).
//
// A boot report is 8 bytes: modifier bits (LCtrl LShift LAlt LGUI RCtrl
// RShift RAlt RGUI = usages 0xE0-0xE7), a reserved byte, and up to six
// pressed key usages (Keyboard page 0x07). `HIDBootKeyboard.apply` diffs
// a report against the previous one into key-down/key-up lists without
// allocating: `HIDKeyList` packs up to six usages into a UInt64.

/// Up to six key usages, packed (no allocation).
struct HIDKeyList: Equatable {
    private(set) var packed: UInt64 = 0
    private(set) var count = 0
    static let capacity = 6

    init() {}

    subscript(i: Int) -> UInt8 {
        guard i >= 0, i < count else { return 0 }
        return UInt8(truncatingIfNeeded: packed >> UInt64(8 * i))
    }

    func contains(_ u: UInt8) -> Bool {
        var i = 0
        while i < count { if self[i] == u { return true }; i += 1 }
        return false
    }

    /// Appends unless full or already present.
    mutating func insert(_ u: UInt8) {
        guard count < HIDKeyList.capacity, !contains(u) else { return }
        packed |= UInt64(u) << UInt64(8 * count)
        count += 1
    }

    /// The usages as an array (for tests and logs; allocates).
    var array: [UInt8] {
        var a: [UInt8] = []
        var i = 0
        while i < count { a.append(self[i]); i += 1 }
        return a
    }
}

/// What changed between two boot reports.
struct HIDKeyboardDiff: Equatable {
    /// Keys newly pressed, in report order.
    var down = HIDKeyList()
    /// Keys released, in the order they were in the previous report.
    var up = HIDKeyList()
    /// Modifier bits newly set / cleared (bit n = usage 0xE0 + n).
    var modifiersDown: UInt8 = 0
    var modifiersUp: UInt8 = 0
    /// The modifier byte after this report.
    var modifiers: UInt8 = 0
    /// The report was an ErrorRollOver (too many keys): its key array
    /// was ignored, and the previous keys are still held.
    var rollOver = false

    var isEmpty: Bool { down.count == 0 && up.count == 0 && modifiersDown == 0 && modifiersUp == 0 }
}

/// Modifier bits of the boot report's first byte.
enum HIDModifier {
    static let leftCtrl: UInt8 = 0x01
    static let leftShift: UInt8 = 0x02
    static let leftAlt: UInt8 = 0x04
    static let leftGUI: UInt8 = 0x08
    static let rightCtrl: UInt8 = 0x10
    static let rightShift: UInt8 = 0x20
    static let rightAlt: UInt8 = 0x40
    static let rightGUI: UInt8 = 0x80
}

/// The keyboard's state between reports.
struct HIDBootKeyboard: Equatable {
    private(set) var keys = HIDKeyList()
    private(set) var modifiers: UInt8 = 0

    init() {}

    /// Applies one report (at least 3 bytes; a short key array reads as
    /// released keys). Usages 0 (none) and 0xE0-0xE7 in the key array
    /// are ignored; a report whose array holds 0x01 ErrorRollOver (or
    /// 0x02 POSTFail, 0x03 ErrorUndefined) keeps the previous keys and
    /// only applies the modifier byte. nil for a report under 3 bytes.
    mutating func apply(_ r: [UInt8]) -> HIDKeyboardDiff? {
        guard r.count >= 3 else { return nil }
        var d = HIDKeyboardDiff()
        let mods = r[0]
        d.modifiersDown = mods & ~modifiers
        d.modifiersUp = modifiers & ~mods
        modifiers = mods
        d.modifiers = mods
        var now = HIDKeyList()
        var i = 2
        let end = min(r.count, 8)
        while i < end {
            let u = r[i]
            if u >= 1 && u <= 3 { d.rollOver = true; return d }
            if u != 0 && !(u >= 0xE0 && u <= 0xE7) { now.insert(u) }
            i += 1
        }
        var k = 0
        while k < keys.count { if !now.contains(keys[k]) { d.up.insert(keys[k]) }; k += 1 }
        k = 0
        while k < now.count { if !keys.contains(now[k]) { d.down.insert(now[k]) }; k += 1 }
        keys = now
        return d
    }

    /// Releases everything (device gone): the diff to deliver.
    mutating func reset() -> HIDKeyboardDiff {
        var d = HIDKeyboardDiff()
        d.up = keys
        d.modifiersUp = modifiers
        keys = HIDKeyList(); modifiers = 0
        return d
    }
}

/// The boot keyboard LED output report byte.
enum HIDKeyboardLED {
    static let numLock: UInt8 = 0x01
    static let capsLock: UInt8 = 0x02
    static let scrollLock: UInt8 = 0x04
}
