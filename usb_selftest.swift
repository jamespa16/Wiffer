// USB1-USB8 selftests (USB_ROADMAP.md): on the live xHCI under
// ./run.sh (USB is on by default); nothing to check (and nothing run) without a controller.

func usbTests(_ t: inout SelfTest) {
    guard let c = xhciController else { return }
    t.check("USB1: the xHCI controller is running (rings set up)", c.ok && c.running)
    let before = c.commandsCompleted
    var code: UInt8 = 0
    do throws(USBError) { code = try c.runCommand(XHCITRB.noOpCommand(), "No-Op (selftest)").code } catch {
        print("  note usb: No-Op: \(usbErrorName(error))")
    }
    t.check("USB1: a No-Op command completes with Success", code == 1 && c.commandsCompleted == before + 1)
    t.check("USB1: no host system or controller error",
            c.status & (XHCISts.hostSystemError | XHCISts.hostControllerError | XHCISts.halted) == 0)
    usbDeviceTests(&t, c)
    usbTransferTests(&t, c)
    usbPointerTests(&t, c)
    usbKeyboardTests(&t, c)
    usbStorageTests(&t, c)
    usbHubAttachTests(&t)
    usbResetTests(&t, c)
}

/// USB6: a forced controller reset frees every device frame (contexts,
/// rings, buffers) and brings the same devices back configured, with
/// their class drivers, and the controller running without error.
func usbResetTests(_ t: inout SelfTest, _ c: XHCIController) {
    var before: [String] = [], deviceFrames = 0
    for case let d? in c.devices where !d.released {
        before.append("\(d.product) \(d.configured)")
        deviceFrames += d.frameCount
    }
    let disksBefore = blockDevices.filter { $0 is USBDisk }.count
    let freed = c.framesFreed, used = pmm.usedFrames
    let ok = c.resetController("selftest")
    var after: [String] = []
    for case let d? in c.devices where !d.released { after.append("\(d.product) \(d.configured)") }
    let pointers = c.devices.contains { d in d?.interruptEndpoints.contains { if case .pointer = $0.sink { return true } else { return false } } ?? false }
    print("  note usb: reset: frames used \(used) -> \(pmm.usedFrames), \(c.framesFreed - freed) freed of \(deviceFrames)")
    t.check("USB6: a controller reset frees every device frame and re-enumerates the same devices",
            ok && c.framesFreed - freed == deviceFrames && before.sorted() == after.sorted() && !after.isEmpty)
    t.check("USB6: after the reset: running, no error, the class drivers attached again",
            c.running && c.status & (XHCISts.hostSystemError | XHCISts.hostControllerError | XHCISts.halted) == 0
                && pointers && !usbKeyboards.isEmpty && blockDevices.filter { $0 is USBDisk }.count == disksBefore)
}

/// USB2: the devices at boot are enumerated and configured, and a control
/// transfer on EP0 still works afterwards.
func usbDeviceTests(_ t: inout SelfTest, _ c: XHCIController) {
    let devs = c.devices.compactMap { $0 }
    let connected = (1...max(c.maxPorts, 1)).filter { c.maxPorts > 0 && c.portSC($0) & XHCIPort.connected != 0 }
    t.check("USB2: one configured device per connected port",
            devs.filter { $0.parentSlot == 0 }.count == connected.count && devs.allSatisfy { $0.configured && $0.problem.isEmpty })
    t.check("USB2: descriptors read: vendor, configuration, product string",
            devs.allSatisfy { $0.descriptor.vendorID != 0 && $0.configuration != nil && !$0.product.isEmpty })
    var statusOK = !devs.isEmpty
    for d in devs {
        do throws(USBError) {
            let s = try c.controlTransfer(d, usbReqGetStatus(recipient: 0))
            if s.count != 2 { statusOK = false }
        } catch {
            print("  note usb: GET_STATUS slot \(d.slot): \(usbErrorName(error))")
            statusOK = false
        }
    }
    t.check("USB2: GET_STATUS(device) on each device's EP0", statusOK || devs.isEmpty)
}

/// USB3: a stalled control request recovers EP0; every interrupt IN
/// endpoint has its reports queued, and a stop / Set TR Dequeue Pointer /
/// re-arm cycle leaves it the same.
func usbTransferTests(_ t: inout SelfTest, _ c: XHCIController) {
    // The HID devices (QEMU's tablet and keyboard); a USB disk has no interrupt endpoint.
    let devs = c.devices.compactMap { $0 }.filter { d in
        d.configuration?.defaultInterfaces.contains { $0.descriptor.interfaceClass == USBClass.hid } == true
    }
    guard let d = devs.first else { return }
    // SYNCH_FRAME (isochronous only): QEMU's HID devices stall it.
    var stalled = false
    do throws(USBError) {
        let b = try c.controlTransfer(d, USBSetupPacket(requestType: 0x82, request: 12, value: 0, index: 0x81, length: 2))
        print("  note usb: SYNCH_FRAME answered \(b.count) bytes")
    } catch {
        stalled = error == .stall
        if !stalled { print("  note usb: SYNCH_FRAME: \(usbErrorName(error))") }
    }
    var after = false
    do throws(USBError) { after = try c.controlTransfer(d, usbReqGetStatus(recipient: 0)).count == 2 } catch {
        print("  note usb: GET_STATUS after the stall: \(usbErrorName(error))")
    }
    t.check("USB3: a stalled control request throws .stall, and EP0 works after recovery", stalled && after)

    // 120 IN transfers of 3 TRBs: EP0's 255-TRB ring wraps (a TD across
    // the Link TRB included) and every one reads the same descriptor.
    var same = 0
    for _ in 0..<120 {
        if let b = try? c.controlTransfer(d, usbReqGetDescriptor(type: USBDescType.device, length: 18)), b == d.deviceBytes {
            same += 1
        }
    }
    t.check("USB3: 120 control transfers across EP0's ring wrap all succeed", same == 120 && d.ep0.inFlight == 0)

    var outBytes = 0
    do throws(USBError) {
        // SET_IDLE(0) to the HID interface: a no-data OUT request (USB4 uses it).
        _ = try c.controlTransfer(d, usbReqHIDSetIdle(interface: 0))
        outBytes = 1
    } catch {
        print("  note usb: SET_IDLE: \(usbErrorName(error))")
    }
    t.check("USB3: a no-data class request (SET_IDLE) completes", outBytes == 1)

    let eps = devs.flatMap { $0.interruptEndpoints }
    t.check("USB3: every HID device has an interrupt IN endpoint with its reports queued",
            !eps.isEmpty && devs.allSatisfy { !$0.interruptEndpoints.isEmpty }
                && eps.allSatisfy { $0.ring.inFlight == $0.depth && $0.errors == 0 })
    guard let ep = d.interruptEndpoints.first else { return }
    let ctx = XHCIEndpointContext(dwords: xhciReadContext(from: pmm.identity(d.outputPhys),
        offset: XHCIContextLayout(hccparams1: c.hccParams1).deviceEndpointOffset(dci: ep.dci)))
    t.check("USB3: the endpoint context is running, interrupt IN, with the converted interval",
            ctx.state == XHCIEndpointState.running && ctx.type == XHCIEndpointType.interruptIn
                && ctx.interval == ep.interval && Int(ctx.maxPacketSize) == ep.maxPacket)
    let strays = c.strayEvents
    c.recoverEndpoint(d, dci: ep.dci, halted: false)
    let idle = ep.ring.inFlight == 0
    c.armEndpoint(d, ep)
    c.drainEvents()
    t.check("USB3: Stop Endpoint + Set TR Dequeue Pointer + re-arm: reports queued again, no stray events",
            idle && ep.ring.inFlight == ep.depth && c.strayEvents == strays && !d.disabled)
}

/// QEMU's usb-mouse report descriptor (lib/usb/fixtures/mouse_report.bin):
/// 5 buttons, relative 8-bit X, Y, wheel.
let usbTestMouseReportDescriptor: [UInt8] = [
    0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x09, 0x01, 0xA1, 0x00, 0x05, 0x09, 0x19, 0x01, 0x29, 0x05,
    0x15, 0x00, 0x25, 0x01, 0x95, 0x05, 0x75, 0x01, 0x81, 0x02, 0x95, 0x01, 0x75, 0x03, 0x81, 0x01,
    0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x09, 0x38, 0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x03,
    0x81, 0x06, 0xC0, 0xC0,
]

/// USB4: the tablet is claimed as an absolute pointer and MSI-X is on;
/// reports through the pointer path (the tablet's own summary, and a
/// relative mouse in report and boot protocol on the same device) move
/// the pointer exactly. The pointer is put back afterwards.
func usbPointerTests(_ t: inout SelfTest, _ c: XHCIController) {
    let devs = c.devices.compactMap { $0 }
    var tablet: (USBDevice, USBPointer)? = nil
    for d in devs {
        for ep in d.interruptEndpoints {
            if case .pointer(let p) = ep.sink, p.absolute { tablet = (d, p) }
        }
    }
    guard let (dev, tp) = tablet else {
        t.check("USB4: the tablet is claimed as an absolute pointer", false)
        return
    }
    t.check("USB4: the tablet is claimed as an absolute pointer (report protocol, X/Y 0..32767)",
            !tp.boot && tp.summary.primary?.x?.logicalMax == 0x7FFF && tp.summary.primary?.y?.logicalMax == 0x7FFF)
    t.check("USB4: the xHCI raises MSI-X on vector 0x52", c.msix == x2apicEnabled)
    guard mouse.width > 1 && mouse.height > 1 else { return }
    let saved = (mouse.x, mouse.y, mouse.buttons, pointerLastMoved)
    let savedLast = (tp.lastX, tp.lastY, tp.haveLast)
    let w = mouse.width, h = mouse.height

    // Absolute: the tablet's report layout (buttons, X, Y, wheel).
    var r: [UInt8] = [0, 0xFF, 0x7F, 0x00, 0x40, 0, 0, 0]
    usbPointerReport(dev, tp, r)
    let corner = mouse.x == w - 1 && mouse.y == hidScaleAbsolute(0x4000, min: 0, max: 0x7FFF, extent: h)
    r = [0, 0, 0, 0, 0, 0, 0, 0]
    usbPointerReport(dev, tp, r)
    let origin = mouse.x == 0 && mouse.y == 0 && pointerLastMoved == .usb(dev.slot)
    t.check("USB4: tablet reports set the pointer absolutely, scaled to the screen", corner && origin)

    // Relative, report protocol (QEMU's usb-mouse descriptor).
    var relOK = false
    if let d = try? hidReportParse(usbTestMouseReportDescriptor), let s = hidPointerSummary(d) {
        let m = USBPointer(summary: s, boot: false)
        mouse.x = 100; mouse.y = 100
        r = [0, 5, 0xFD, 0, 0, 0, 0, 0] // +5, -3
        usbPointerReport(dev, m, r)
        relOK = !m.absolute && mouse.x == 105 && mouse.y == 97
        r = [0, 0x80, 0x80, 0, 0, 0, 0, 0] // -128 each: clamped at 0
        usbPointerReport(dev, m, r)
        usbPointerReport(dev, m, r)
        relOK = relOK && mouse.x == 0 && mouse.y == 0
    }
    t.check("USB4: a relative mouse (QEMU's usb-mouse descriptor) moves by deltas, clamped", relOK)

    // Relative, boot protocol.
    let b = USBPointer(summary: hidBootMouseSummary(), boot: true)
    mouse.x = 50; mouse.y = 60
    r = [0, 0xFE, 0x03, 0, 0, 0, 0, 0] // -2, +3
    usbPointerReport(dev, b, r)
    t.check("USB4: a boot-protocol mouse report moves by its deltas", mouse.x == 48 && mouse.y == 63 && b.moves == 1)

    (mouse.x, mouse.y, mouse.buttons, pointerLastMoved) = saved
    (tp.lastX, tp.lastY, tp.haveLast) = savedLast
    cursorMove(x: mouse.x, y: mouse.y)
}

/// USB5: the keyboard is claimed in boot protocol; boot reports through a
/// scratch keyboard give the Keys the PS/2 decoder gives for the same
/// keys (modifiers, Ctrl, arrows, function keys, keypad), in order; the
/// typematic repeat starts on a key down, moves to the next key, ignores
/// modifiers and stops on release and on detach.
func usbKeyboardTests(_ t: inout SelfTest, _ c: XHCIController) {
    var claimed = false
    for case let d? in c.devices {
        for ep in d.interruptEndpoints { if case .keyboard = ep.sink { claimed = true } }
    }
    t.check("USB5: the keyboard is claimed (boot protocol, SET_IDLE)", claimed && !usbKeyboards.isEmpty)

    let k = USBKeyboard(slot: 0, interface: 0)
    var keys: [Key] = []
    func report(_ mods: UInt8, _ a: UInt8 = 0, _ b: UInt8 = 0) {
        if let d = k.state.apply([mods, 0, a, b, 0, 0, 0, 0]) { usbKeyboardApply(k, d) { keys.append($0) } }
    }
    report(HIDModifier.leftShift)         // Shift
    report(HIDModifier.leftShift, 0x04)   // Shift+A
    report(0, 0x04)                       // Shift up: nothing new
    report(0)                             // A up
    report(HIDModifier.rightCtrl, 0x06)   // Ctrl+C at once
    report(0)
    report(0, 0x52)                       // Up
    report(0, 0x52, 0x3E)                 // + F5
    report(0)
    report(0, 0x55); report(0, 0x58); report(0, 0x4C); report(0, 0x1F); report(0) // keypad *, keypad Enter, Delete, 2
    report(HIDModifier.leftShift, 0x1F); report(0)                                  // @
    let want: [Key] = [
        Key(.char(0x41), shift: true), Key(.char(0x03), ctrl: true), Key(.up), Key(.function(5)),
        Key(.char(0x2A)), Key(.char(0x0D)), Key(.delete), Key(.char(0x32)), Key(.char(0x40), shift: true),
    ]
    // The same keys through the PS/2 decoder (scancode set 1).
    var ps2 = ScancodeDecoder()
    var ps2Keys: [Key] = []
    for b: UInt8 in [0x2A, 0x1E, 0xAA, 0x9E, 0xE0, 0x1D, 0x2E, 0xE0, 0x9D, 0xAE, 0xE0, 0x48, 0x3F, 0xE0, 0xC8, 0xBF,
                     0x37, 0xB7, 0xE0, 0x1C, 0xE0, 0x9C, 0xE0, 0x53, 0xE0, 0xD3, 0x03, 0x83, 0x2A, 0x03, 0xAA, 0x83] {
        if let key = ps2.feedKey(b) { ps2Keys.append(key) }
    }
    t.check("USB5: boot reports give the Keys PS/2 scancodes give (Shift, Ctrl, arrows, F5, keypad, Delete)",
            keys == want && ps2Keys == want)

    // Typematic repeat bookkeeping.
    report(0, 0x0B) // h down
    let started = k.repeatUsage == 0x0B && k.repeatAt &+ 2 > ticks &+ usbRepeatDelayTicks
    report(0, 0x0B, 0x0C) // + i: i repeats now
    let moved = k.repeatUsage == 0x0C
    report(0, 0x0B) // i up: stops (h doesn't resume, as on PS/2)
    let stopped = k.repeatUsage == 0
    report(HIDModifier.leftShift, 0x0B) // a modifier alone doesn't start one
    let modifierIgnored = k.repeatUsage == 0
    report(HIDModifier.leftShift, 0x0B, 0x39) // Caps Lock doesn't repeat (and stops h's)
    let lockIgnored = k.repeatUsage == 0
    report(HIDModifier.leftShift, 0x0B, 0x39)
    report(0, 0x0D) // j
    keys = []
    usbKeyboardApply(k, k.state.reset()) { keys.append($0) }
    t.check("USB5: typematic repeat: starts on a key down, moves to the next key, stops on release and on detach, not for modifiers or Caps Lock",
            started && moved && stopped && modifierIgnored && lockIgnored && k.repeatUsage == 0 && keys.isEmpty
                && !k.decoder.shift && k.decoder.capsLock)
}

/// USB8: a USB disk (the harness gives the main machine a blank usb-storage
/// image): configured with bulk endpoints and a disk; a write/read/flush
/// round trip on the last sector and across the 64 KiB data buffer (both
/// restored); a SCSI command the device rejects gives ILLEGAL REQUEST sense
/// and the next works; a data stage longer than the command moves (the
/// device stalls or short-packets it) and a forced reset recovery leave the
/// device working; no stray events. Nothing to do without one.
func usbStorageTests(_ t: inout SelfTest, _ c: XHCIController) {
    guard let disk = blockDevices.compactMap({ $0 as? USBDisk }).first(where: { !$0.gone }),
          let r = try? disk.resolve() else {
        puts("  note no USB disk: mass storage checks skipped\n")
        return
    }
    let dev = r.1, st = r.2
    t.check("USB8: the USB disk's device is configured: 08/06/50 with bulk IN and OUT, INQUIRY and capacity read",
            dev.configured && dev.bulkEndpoints.count == 2 && st.inquiry?.deviceType == 0
                && st.capacity.map { $0.blockCount >= disk.sectorCount && $0.blockSize == 512 } == true)
    let strays = c.strayEvents
    let last = disk.sectorCount - 1
    guard let saved = try? disk.read(last, count: 1) else {
        t.check("USB8: read the USB disk's last sector", false)
        return
    }
    var pattern = [UInt8](repeating: 0, count: sectorSize)
    for i in 0..<sectorSize { pattern[i] = UInt8(truncatingIfNeeded: i &* 29 &+ 3) }
    let wrote = (try? disk.write(last, pattern)) != nil
    let back = try? disk.read(last, count: 1)
    let flushed = (try? disk.flush()) != nil
    let restored = (try? disk.write(last, saved)) != nil && (try? disk.read(last, count: 1)) == saved
    t.check("USB8: write/read/flush round trip on the USB disk's last sector (restored)",
            wrote && back == pattern && flushed && restored)
    // More than the data buffer: split into READ(10)/WRITE(10) commands.
    let span = st.dataSectors + 3
    let start = disk.sectorCount - UInt64(span)
    if let savedSpan = try? disk.read(start, count: span) {
        var big = [UInt8](repeating: 0, count: span * sectorSize)
        for i in 0..<big.count { big[i] = UInt8(truncatingIfNeeded: (i / sectorSize) &* 11 &+ i) }
        let w = (try? disk.write(start, big)) != nil
        let rb = try? disk.read(start, count: span)
        let undo = (try? disk.write(start, savedSpan)) != nil && (try? disk.read(start, count: span)) == savedSpan
        t.check("USB8: multi-command write/read (128 + 3 sectors) on the USB disk, restored", w && rb == big && undo)
    } else {
        t.check("USB8: multi-command read on the USB disk", false)
    }
    // A command the device rejects: CSW status 1, REQUEST SENSE says why.
    var rejected = false
    do throws(USBStorageError) {
        try c.scsiCommand(dev, st, [0xFF, 0, 0, 0, 0, 0], dataIn: false, length: 0)
    } catch {
        if case .failed(let s) = error, s?.key == SCSISenseKey.illegalRequest { rejected = true }
        else { print("  note usb: opcode 0xFF: \(usbStorageErrorName(error))") }
    }
    let ready = (try? c.scsiCommand(dev, st, scsiTestUnitReady(), dataIn: false, length: 0)) != nil
    t.check("USB8: a SCSI command the device rejects fails with ILLEGAL REQUEST sense; the next command works",
            rejected && ready)
    // The host expects more data than READ(10) of one block moves (BOT
    // case Hi > Di): the device ends the data stage early (short packet
    // or stall, then clear halt) and reports the residue, or the CSW is
    // bad and reset recovery runs. Either way the disk works afterwards.
    let resetsBefore = st.resets
    var outcome = ""
    do throws(USBStorageError) {
        let s = try c.botCommand(dev, st, scsiRead10(lba: UInt32(last), blocks: 1), dataIn: true, length: 2 * sectorSize)
        outcome = "status \(s.status), residue \(s.residue)"
    } catch {
        outcome = usbStorageErrorName(error)
    }
    print("  note usb: READ(10) of 1 block with a 1024-byte data stage: \(outcome), stalls \(st.bulkIn.stalls), "
        + "resets \(st.resets - resetsBefore)")
    let afterMismatch = (try? disk.read(last, count: 1)) == saved
    t.check("USB8: a data stage longer than the command (Hi > Di) is recovered and the disk reads again", afterMismatch)
    c.storageResetRecovery(dev, st, "selftest")
    let afterReset = (try? disk.read(0, count: 2)) != nil && (try? disk.read(last, count: 1)) == saved
    t.check("USB8: a forced Bulk-Only reset recovery (reset, clear both halts) leaves the disk working",
            afterReset && st.resets > resetsBefore && dev.connected && !dev.disabled)
    t.check("USB8: no stray events from the bulk transfers", c.strayEvents == strays)
}

/// USB8: where a device behind a hub hangs (route string, parent, TT):
/// a full-speed device on a high-speed hub uses that hub's TT; behind a
/// full-speed hub that is itself behind the high-speed hub it inherits the
/// same TT; a high-speed device needs none; past 5 tiers or port 15 there
/// is no route string. (QEMU's usb-hub is full speed, so the TT cases are
/// checked here rather than on a device.)
func usbHubAttachTests(_ t: inout SelfTest) {
    let hsHub = USBAttachPoint(rootPort: 5, speed: XHCISpeed.high)
    let fsOnHS = usbHubChildAttach(hub: hsHub, hubSlot: 3, hubID: 30, hubDepth: 0, port: 2, speed: XHCISpeed.full)
    let hsOnHS = usbHubChildAttach(hub: hsHub, hubSlot: 3, hubID: 30, hubDepth: 0, port: 7, speed: XHCISpeed.high)
    var inherited: USBAttachPoint? = nil
    if let fsHub = fsOnHS {
        inherited = usbHubChildAttach(hub: fsHub, hubSlot: 9, hubID: 90, hubDepth: 1, port: 4, speed: XHCISpeed.low)
    }
    var deep = USBAttachPoint(rootPort: 1, speed: XHCISpeed.high)
    deep.route = 0x1_1111 // a hub five tiers down
    t.check("USB8: hub children: route strings, parent, TT from the nearest high-speed hub; no route past 5 tiers or port 15",
            fsOnHS.map { $0.route == 2 && $0.parentSlot == 3 && $0.parentID == 30 && $0.hubPort == 2
                && $0.ttHubSlot == 3 && $0.ttPort == 2 && $0.rootPort == 5 && $0.location == "5.2" } == true
            && hsOnHS.map { $0.route == 7 && $0.ttHubSlot == 0 && $0.ttPort == 0 } == true
            && inherited.map { $0.route == 0x42 && $0.ttHubSlot == 3 && $0.ttPort == 2 && $0.parentSlot == 9
                && $0.location == "5.2.4" } == true
            && usbHubChildAttach(hub: deep, hubSlot: 1, hubID: 1, hubDepth: 5, port: 1, speed: XHCISpeed.full) == nil
            && usbHubChildAttach(hub: hsHub, hubSlot: 1, hubID: 1, hubDepth: 0, port: 16, speed: XHCISpeed.full) == nil)
}
