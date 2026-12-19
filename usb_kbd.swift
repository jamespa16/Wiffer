// USB5 (USB_ROADMAP.md): the HID keyboard.
//
// At configuration (`usbAttachClassDrivers`) a boot keyboard interface
// (03/01/01, or report protocol laid out like the boot report) is put in
// boot protocol (SET_PROTOCOL 0) with SET_IDLE(0): 8-byte reports, sent
// only on a change. Its endpoint's sink is `.keyboard(USBKeyboard)`.
//
// Each report (`usbKeyboardReport`, event path: no allocation) is diffed
// by lib/usb's `HIDBootKeyboard` into modifiers and keys pressed and
// released. Every change is turned into the scancode set 1 bytes the PS/2
// keyboard would have sent for it (`usbUsageScancode`: a usage -> make
// code table beside the PS/2 decoder in keyboard.swift) and fed to the
// device's own `ScancodeDecoder`: the same decoder as PS/2, so a USB key
// yields exactly the `Key` the PS/2 key does, modifiers, Caps/Num Lock,
// keypad and AltGr included, with each keyboard keeping its own modifier
// and lock state. Order within one report: modifiers pressed, modifiers
// released, keys released, keys pressed (Shift released together with a
// new key gives the unshifted key).
//
// Typematic repeat is done here, in software (a PS/2 keyboard repeats by
// itself): the last key pressed repeats after `usbRepeatDelayTicks`
// (500 ms) every `usbRepeatIntervalTicks` (30 ms, about 33/s), from the
// main loop's poll (`usbKeyboardPoll`, which the 100 Hz timer wakes).
// It stops when that key is released, when another key is pressed (which
// then repeats instead), and when the device goes away. Modifiers and the
// lock keys don't repeat.
//
// Caps/Num/Scroll Lock LEDs: the decoder's lock state, sent with
// SET_REPORT(output) when it changes, from `usbKeyboardPoll` (a control
// transfer: never from the event path).
//
// Lifecycle: `usbKeyboardDetach(dev)` (a disconnect, a disabled device;
// USB6's hotplug through `usbDetachClassDrivers`) stops the repeat,
// releases the held keys in the decoder and drops the keyboard from
// `usbKeyboards`.

/// Typematic delay and interval in timer ticks (timerHz = 100).
let usbRepeatDelayTicks: UInt64 = 50
let usbRepeatIntervalTicks: UInt64 = 3

/// One boot keyboard interface (an interrupt endpoint's sink).
final class USBKeyboard {
    let slot: UInt8
    let interface: UInt8
    /// lib/usb's report differ.
    var state = HIDBootKeyboard()
    /// This keyboard's scancode decoder: modifier and lock state.
    var decoder = ScancodeDecoder()
    /// The repeating key's usage (0: none) and the tick of its next repeat.
    var repeatUsage: UInt8 = 0
    var repeatAt: UInt64 = 0
    /// LED byte last sent (0xFF: never), and SET_REPORT failures.
    var ledsSent: UInt8 = 0xFF
    var ledFailures = 0
    var reports: UInt64 = 0
    var keysDown: UInt64 = 0
    var repeats: UInt64 = 0
    var rollOvers: UInt64 = 0
    /// Reports under 3 bytes.
    var undecoded: UInt64 = 0

    init(slot: UInt8, interface: UInt8) {
        self.slot = slot
        self.interface = interface
    }

    /// The LED output report byte the lock state wants.
    var ledsWanted: UInt8 {
        (decoder.numLock ? HIDKeyboardLED.numLock : 0) | (decoder.capsLock ? HIDKeyboardLED.capsLock : 0)
    }
}

/// The boot keyboards in use (attach order), for the repeat timer and LEDs.
var usbKeyboards: [USBKeyboard] = []

/// A HID Keyboard-page usage -> its scancode set 1 make code, with 0x100
/// set for an E0-prefixed one; 0 for a key PS/2 decoding has no use for
/// (Pause's E1 sequence, the international keys). US layout, like
/// keyboard.swift's tables.
func usbUsageScancode(_ u: UInt8) -> UInt16 {
    let e0: UInt16 = 0x100
    switch u {
    case 0x04...0x1D: // a...z
        let letters: StaticString = "\u{1E}\u{30}\u{2E}\u{20}\u{12}\u{21}\u{22}\u{23}\u{17}\u{24}\u{25}\u{26}\u{32}\u{31}\u{18}\u{19}\u{10}\u{13}\u{1F}\u{14}\u{16}\u{2F}\u{11}\u{2D}\u{15}\u{2C}"
        return letters.withUTF8Buffer { UInt16($0[Int(u) - 0x04]) }
    case 0x1E...0x27: return UInt16(u) - 0x1E + 0x02 // 1...9, 0
    case 0x28: return 0x1C // Enter
    case 0x29: return 0x01 // Escape
    case 0x2A: return 0x0E // Backspace
    case 0x2B: return 0x0F // Tab
    case 0x2C: return 0x39 // Space
    case 0x2D: return 0x0C // - _
    case 0x2E: return 0x0D // = +
    case 0x2F: return 0x1A // [ {
    case 0x30: return 0x1B // ] }
    case 0x31, 0x32: return 0x2B // \ | (and non-US # ~, the same key position)
    case 0x33: return 0x27 // ; :
    case 0x34: return 0x28 // ' "
    case 0x35: return 0x29 // ` ~
    case 0x36: return 0x33 // , <
    case 0x37: return 0x34 // . >
    case 0x38: return 0x35 // / ?
    case 0x39: return 0x3A // Caps Lock
    case 0x3A...0x43: return UInt16(u) - 0x3A + 0x3B // F1...F10
    case 0x44: return 0x57 // F11
    case 0x45: return 0x58 // F12
    case 0x46: return e0 | 0x37 // Print Screen
    case 0x47: return 0x46 // Scroll Lock
    case 0x49: return e0 | 0x52 // Insert
    case 0x4A: return e0 | 0x47 // Home
    case 0x4B: return e0 | 0x49 // Page Up
    case 0x4C: return e0 | 0x53 // Delete
    case 0x4D: return e0 | 0x4F // End
    case 0x4E: return e0 | 0x51 // Page Down
    case 0x4F: return e0 | 0x4D // Right
    case 0x50: return e0 | 0x4B // Left
    case 0x51: return e0 | 0x50 // Down
    case 0x52: return e0 | 0x48 // Up
    case 0x53: return 0x45 // Num Lock
    case 0x54: return e0 | 0x35 // keypad /
    case 0x55: return 0x37 // keypad *
    case 0x56: return 0x4A // keypad -
    case 0x57: return 0x4E // keypad +
    case 0x58: return e0 | 0x1C // keypad Enter
    case 0x59: return 0x4F // keypad 1 / End
    case 0x5A: return 0x50 // keypad 2 / Down
    case 0x5B: return 0x51 // keypad 3 / Page Down
    case 0x5C: return 0x4B // keypad 4 / Left
    case 0x5D: return 0x4C // keypad 5
    case 0x5E: return 0x4D // keypad 6 / Right
    case 0x5F: return 0x47 // keypad 7 / Home
    case 0x60: return 0x48 // keypad 8 / Up
    case 0x61: return 0x49 // keypad 9 / Page Up
    case 0x62: return 0x52 // keypad 0 / Insert
    case 0x63: return 0x53 // keypad . / Delete
    case 0x64: return 0x56 // non-US \ |
    case 0x65: return e0 | 0x5D // Application (menu)
    case 0xE0: return 0x1D // left Ctrl
    case 0xE1: return 0x2A // left Shift
    case 0xE2: return 0x38 // left Alt
    case 0xE3: return e0 | 0x5B // left GUI (Super)
    case 0xE4: return e0 | 0x1D // right Ctrl
    case 0xE5: return 0x36 // right Shift
    case 0xE6: return e0 | 0x38 // right Alt (AltGr)
    case 0xE7: return e0 | 0x5C // right GUI
    default: return 0
    }
}

/// Feed one key change to the keyboard's decoder as the PS/2 bytes for
/// it: the Key it produces (a press, never a release), if any.
func usbKeyboardFeed(_ k: USBKeyboard, usage: UInt8, down: Bool) -> Key? {
    let sc = usbUsageScancode(usage)
    guard sc != 0 else { return nil }
    if sc & 0x100 != 0 { _ = k.decoder.feedKey(0xE0) }
    let make = UInt8(truncatingIfNeeded: sc)
    return k.decoder.feedKey(down ? make : make | 0x80)
}

/// Where the event path's keys go: the main loop's queue.
func usbPostKey(_ key: Key) { events.post(.key(key)) }

/// Modifiers and lock keys don't repeat (as on PS/2, where the decoder
/// ignores their repeats anyway).
func usbKeyRepeats(_ u: UInt8) -> Bool {
    !(u >= 0xE0 && u <= 0xE7) && u != 0x39 && u != 0x53 && u != 0x47 && usbUsageScancode(u) != 0
}

/// One keyboard report (event path: no allocation, no waiting).
func usbKeyboardReport(_ k: USBKeyboard, _ report: [UInt8]) {
    k.reports &+= 1
    guard let d = k.state.apply(report) else { k.undecoded &+= 1; return }
    if d.rollOver { k.rollOvers &+= 1 }
    usbKeyboardApply(k, d, usbPostKey)
}

/// One report's changes, in order, to `emit` (the event queue; the
/// selftest collects them). Starts and stops the typematic repeat.
func usbKeyboardApply(_ k: USBKeyboard, _ d: HIDKeyboardDiff, _ emit: (Key) -> Void) {
    var bit: UInt8 = 0
    while bit < 8 {
        if d.modifiersDown & (1 << bit) != 0, let key = usbKeyboardFeed(k, usage: 0xE0 + bit, down: true) { emit(key) }
        bit += 1
    }
    bit = 0
    while bit < 8 {
        if d.modifiersUp & (1 << bit) != 0 { _ = usbKeyboardFeed(k, usage: 0xE0 + bit, down: false) }
        bit += 1
    }
    var i = 0
    while i < d.up.count {
        let u = d.up[i]
        _ = usbKeyboardFeed(k, usage: u, down: false)
        if u == k.repeatUsage { k.repeatUsage = 0 }
        i += 1
    }
    i = 0
    while i < d.down.count {
        let u = d.down[i]
        k.keysDown &+= 1
        if let key = usbKeyboardFeed(k, usage: u, down: true) { emit(key) }
        if usbKeyRepeats(u) {
            k.repeatUsage = u
            k.repeatAt = ticks &+ usbRepeatDelayTicks
        } else {
            k.repeatUsage = 0 // another key stops the repeat, as on PS/2
        }
        i += 1
    }
}

extension XHCIController {
    /// USB5: claim a HID interface as a keyboard: a boot keyboard
    /// (03/01/01), or a report descriptor laid out like the boot report.
    /// SET_PROTOCOL(boot) (a keyboard laid out like it carries on in
    /// report protocol if that fails), SET_IDLE(0). False if it isn't one.
    func attachKeyboard(_ dev: USBDevice, _ ep: USBInterruptEndpoint, _ iface: USBInterfaceDescriptor,
                        _ parsed: HIDReportDescriptor?) -> Bool {
        let bootIface = iface.interfaceSubClass == 1 && iface.interfaceProtocol == 1
        let bootLayout = parsed.map { hidLooksLikeBootKeyboard($0) } ?? false
        guard bootIface || bootLayout else { return false }
        let n = iface.interfaceNumber
        var proto = "boot protocol"
        do throws(USBError) {
            _ = try controlTransfer(dev, usbReqHIDSetProtocol(interface: n, boot: true))
        } catch {
            guard bootLayout else {
                xhciLogEvent("slot \(dev.slot) interface \(n): SET_PROTOCOL(boot): \(usbErrorName(error)); keyboard not used")
                return true
            }
            proto = "report protocol (boot layout)"
        }
        do throws(USBError) {
            _ = try controlTransfer(dev, usbReqHIDSetIdle(interface: n))
        } catch {
            xhciLogEvent("slot \(dev.slot) interface \(n): SET_IDLE: \(usbErrorName(error)) (carrying on)")
        }
        let k = USBKeyboard(slot: dev.slot, interface: n)
        ep.sink = .keyboard(k)
        usbKeyboards.append(k)
        xhciLogEvent("slot \(dev.slot) interface \(n): HID keyboard, \(proto)")
        return true
    }

    /// The main loop's share for keyboards (after a drain): typematic
    /// repeats that are due (one per keyboard per poll: a late loop
    /// doesn't burst), and LED reports for a changed lock state.
    func keyboardPoll() {
        let now = ticks
        for k in usbKeyboards {
            if k.repeatUsage != 0 && now >= k.repeatAt {
                k.repeats &+= 1
                k.repeatAt = now &+ usbRepeatIntervalTicks
                if let key = usbKeyboardFeed(k, usage: k.repeatUsage, down: true) { usbPostKey(key) }
            }
            let want = k.ledsWanted
            if want != k.ledsSent && k.ledFailures < 3, let dev = device(k.slot), dev.connected, !dev.disabled {
                do throws(USBError) {
                    _ = try controlTransfer(dev, usbReqHIDSetReport(interface: k.interface, length: 1), data: [want])
                    k.ledsSent = want
                } catch {
                    k.ledFailures += 1
                    xhciLogEvent("slot \(k.slot) interface \(k.interface): LED report: \(usbErrorName(error))")
                }
            }
        }
    }
}

/// A keyboard is going away: stop its repeat, release what it held, and
/// forget it.
func usbKeyboardDetach(_ dev: USBDevice) {
    for ep in dev.interruptEndpoints {
        guard case .keyboard(let k) = ep.sink else { continue }
        k.repeatUsage = 0
        usbKeyboardApply(k, k.state.reset(), usbPostKey)
        k.repeatUsage = 0
        usbKeyboards.removeAll { $0 === k }
    }
}

/// `usb`: one line per keyboard.
func usbKeyboardLines() -> [String] {
    var out: [String] = []
    for k in usbKeyboards {
        var mods: [String] = []
        if k.decoder.shift { mods.append("shift") }
        if k.decoder.ctrl { mods.append("ctrl") }
        if k.decoder.alt { mods.append("alt") }
        if k.decoder.meta { mods.append("super") }
        if k.decoder.capsLock { mods.append("caps-lock") }
        if k.decoder.numLock { mods.append("num-lock") }
        out.append("  keyboard slot \(k.slot) interface \(k.interface): reports \(k.reports), keys \(k.keysDown), "
            + "repeats \(k.repeats)" + (k.rollOvers > 0 ? ", roll-overs \(k.rollOvers)" : "")
            + (k.undecoded > 0 ? ", undecoded \(k.undecoded)" : "")
            + "; held: \(mods.isEmpty ? "none" : mods.joined(separator: " "))"
            + (k.repeatUsage != 0 ? ", repeating usage 0x\(hexDigits(UInt64(k.repeatUsage), 2))" : "")
            + ", LEDs 0x\(hexDigits(UInt64(k.ledsSent == 0xFF ? 0 : k.ledsSent), 2))")
    }
    return out
}
