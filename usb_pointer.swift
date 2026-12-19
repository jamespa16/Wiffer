// USB4 (USB_ROADMAP.md): HID pointers, the tablet and the mouse.
//
// At configuration (`usbAttachClassDrivers`, before the endpoints are
// armed) a HID interface whose report descriptor has X and Y in an input
// report becomes a pointer: SET_IDLE(0), and its endpoint's sink is
// `.pointer(USBPointer)` with lib/usb's field list (`hidPointerSummary`).
// A boot mouse whose descriptor is unusable is put in boot protocol
// (SET_PROTOCOL 0) and read with `hidBootMouseExtract`.
//
// Each report (`usbPointerReport`, the event path: no allocation, no
// waiting) is decoded and applied to the one pointer, `mouse`:
//   - absolute X/Y (the tablet) are scaled to the screen as it is *now*
//     (`mouse.width/height`, the logical screen: screenResized keeps them
//     current through `gpu mode` resizes and display scaling), and set
//     directly. A report whose X/Y didn't change since the device's last
//     one (a button or wheel only) leaves the pointer where it is, so a
//     tablet doesn't pull it back from another device that moved since.
//   - relative X/Y (a mouse) are deltas (HID: +Y is down).
//   - buttons 1-3 are left, right, middle (the same bits as PS/2's), the
//     wheel is notches with + away from the user (Event.wheel's sign).
// Events go through the same path as PS/2 packets (`events.postMouse`,
// `.wheel`), and the cursor sprite is moved once per drain
// (`usbPointerFlush`). PS/2 stays: whichever device moved last wins, and
// `mouse` says which one that was (`pointerLastMoved`).
//
// Lifecycle: `usbPointerDetach(dev)` (a disconnect, a disabled device)
// releases the device's buttons and forgets it as the last mover. USB6's
// hotplug calls the same through `usbDetachClassDrivers`.

/// The device that moved the pointer last.
enum PointerMover: Equatable {
    case none
    case ps2
    /// A USB pointer, by slot.
    case usb(UInt8)
}

var pointerLastMoved = PointerMover.none
/// A USB report moved the pointer since the cursor was last drawn.
var usbPointerMoved = false

/// One HID pointer interface's state (an interrupt endpoint's sink).
final class USBPointer {
    let summary: HIDPointerSummary
    /// Boot protocol (SET_PROTOCOL 0): reports read by hidBootMouseExtract.
    let boot: Bool
    let absolute: Bool
    /// The last absolute X/Y the device sent (raw), valid once `haveLast`.
    var lastX: Int32 = 0
    var lastY: Int32 = 0
    var haveLast = false
    /// This device's buttons as last reported (PS/2 bit order).
    var buttons: UInt8 = 0
    var reports: UInt64 = 0
    var moves: UInt64 = 0
    var wheelNotches: UInt64 = 0
    /// Reports that didn't decode (unknown report id, too short).
    var undecoded: UInt64 = 0

    init(summary: HIDPointerSummary, boot: Bool) {
        self.summary = summary
        self.boot = boot
        absolute = !boot && (summary.primary?.absolute ?? false)
    }

    /// For `lsusb` and the log: "absolute pointer (X 0..32767, Y 0..32767), 5 buttons, wheel, report protocol".
    var describe: String {
        var s = absolute ? "absolute pointer" : "relative pointer"
        if let p = summary.primary {
            if absolute, let x = p.x, let y = p.y {
                s += " (X \(x.logicalMin)..\(x.logicalMax), Y \(y.logicalMin)..\(y.logicalMax))"
            }
            s += ", \(p.buttonBits.filter { $0 >= 0 }.count) buttons"
            if p.wheel != nil { s += ", wheel" }
        }
        return s + (boot ? ", boot protocol" : ", report protocol")
    }
}

/// One pointer report (event path: no allocation, no waiting). `report`
/// is the endpoint's report array (zero past the bytes received).
func usbPointerReport(_ dev: USBDevice, _ p: USBPointer, _ report: [UInt8]) {
    p.reports &+= 1
    let decoded = p.boot ? hidBootMouseExtract(report) : hidPointerExtract(p.summary, report)
    guard let s = decoded else { p.undecoded &+= 1; return }
    let w = mouse.width, h = mouse.height
    guard w > 0 && h > 0 else { return } // no screen yet
    var moved = false
    if s.absolute {
        if s.hasX && s.hasY && (!p.haveLast || s.x != p.lastX || s.y != p.lastY) {
            p.lastX = s.x; p.lastY = s.y; p.haveLast = true
            mouse.x = hidScaleAbsolute(s.x, min: s.xMin, max: s.xMax, extent: w)
            mouse.y = hidScaleAbsolute(s.y, min: s.yMin, max: s.yMax, extent: h)
            moved = true
        }
    } else if s.x != 0 || s.y != 0 {
        mouse.x = max(0, min(w - 1, mouse.x + Int(s.x)))
        mouse.y = max(0, min(h - 1, mouse.y + Int(s.y))) // HID: +Y is down, as on screen
        moved = true
    }
    let b = UInt8(truncatingIfNeeded: s.buttons & 7)
    let buttonsChanged = b != p.buttons
    p.buttons = b
    if moved {
        p.moves &+= 1
        pointerLastMoved = .usb(dev.slot)
        usbPointerMoved = true
    }
    if moved || buttonsChanged {
        mouse.buttons = b
        events.postMouse(x: mouse.x, y: mouse.y, buttons: b)
    }
    if s.wheel != 0 {
        let notches = max(-8, min(8, Int(s.wheel)))
        p.wheelNotches &+= UInt64(notches < 0 ? -notches : notches)
        events.post(.wheel(x: mouse.x, y: mouse.y, delta: notches))
    }
}

/// After a drain: move the cursor once for every report that moved it.
func usbPointerFlush() {
    guard usbPointerMoved else { return }
    usbPointerMoved = false
    cursorMove(x: mouse.x, y: mouse.y)
}

/// A pointer device is going away (disconnect, disabled; USB6 hotplug):
/// release its buttons and forget it as the last mover.
func usbPointerDetach(_ dev: USBDevice) {
    for ep in dev.interruptEndpoints {
        guard case .pointer(let p) = ep.sink else { continue }
        if p.buttons != 0 {
            p.buttons = 0
            mouse.buttons = 0
            events.postMouse(x: mouse.x, y: mouse.y, buttons: 0)
        }
        p.haveLast = false
    }
    if pointerLastMoved == .usb(dev.slot) { pointerLastMoved = .none }
}

extension XHCIController {
    /// USB4: claim a HID interface as a pointer if its report descriptor
    /// has X and Y (report protocol), or it is a boot mouse (boot
    /// protocol). SET_IDLE(0) either way (a stall is fine: optional for
    /// mice). False if it isn't a pointer.
    func attachPointer(_ dev: USBDevice, _ ep: USBInterruptEndpoint, _ iface: USBInterfaceDescriptor,
                       _ parsed: HIDReportDescriptor?) -> Bool {
        let n = iface.interfaceNumber
        let p: USBPointer
        if let d = parsed, let s = hidPointerSummary(d) {
            p = USBPointer(summary: s, boot: false)
        } else if iface.interfaceSubClass == 1 && iface.interfaceProtocol == 2 {
            do throws(USBError) {
                _ = try controlTransfer(dev, usbReqHIDSetProtocol(interface: n, boot: true))
            } catch {
                xhciLogEvent("slot \(dev.slot) interface \(n): SET_PROTOCOL(boot): \(usbErrorName(error)); not used")
                return true
            }
            p = USBPointer(summary: hidBootMouseSummary(), boot: true)
        } else {
            return false
        }
        do throws(USBError) {
            _ = try controlTransfer(dev, usbReqHIDSetIdle(interface: n))
        } catch {
            xhciLogEvent("slot \(dev.slot) interface \(n): SET_IDLE: \(usbErrorName(error)) (carrying on)")
        }
        ep.sink = .pointer(p)
        xhciLogEvent("slot \(dev.slot) interface \(n): HID \(p.describe)")
        return true
    }
}

/// `mouse`: the device that moved the pointer last.
func pointerLastMovedName() -> String {
    switch pointerLastMoved {
    case .none: return "none"
    case .ps2: return "PS/2"
    case .usb(let slot):
        guard let c = xhciController, let d = c.device(slot) else { return "USB slot \(slot)" }
        return "USB slot \(slot) '\(d.product)'"
    }
}

/// `mouse`: the USB pointers and their counters.
func usbPointerLines() -> [String] {
    guard let c = xhciController else { return [] }
    var out: [String] = []
    for case let d? in c.devices {
        for ep in d.interruptEndpoints {
            guard case .pointer(let p) = ep.sink else { continue }
            out.append("  usb slot \(d.slot) '\(d.product)': \(p.describe); reports \(p.reports), moves \(p.moves), "
                + "wheel \(p.wheelNotches), buttons \(p.buttons)" + (p.undecoded > 0 ? ", undecoded \(p.undecoded)" : "")
                + (d.connected && !d.disabled ? "" : " (gone)"))
        }
    }
    return out
}

func hidReportErrorName(_ e: HIDReportError) -> String {
    switch e {
    case .tooLong: return "too long"
    case .truncatedItem: return "truncated item"
    case .tooManyFields: return "too many fields"
    case .collectionTooDeep: return "collections too deep"
    case .collectionUnderflow: return "End Collection without Collection"
    case .pushTooDeep: return "Push too deep"
    case .popUnderflow: return "Pop without Push"
    case .reportTooLarge: return "report too large"
    case .badReportID: return "bad report id"
    }
}
