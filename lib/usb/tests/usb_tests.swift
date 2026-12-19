func libTests(_ t: Tests) {
    usbTestDescriptors(t)
    usbTestRequests(t)
    usbTestHID(t)
    usbTestKeyboard(t)
    usbTestTRBs(t)
    usbTestRings(t)
    usbTestContexts(t)
    usbTestBOT(t)
    usbTestHub(t)
    usbTestFuzz(t)
}

func usbFixture(_ t: Tests, _ name: String) -> [UInt8] {
    t.readFile("lib/usb/fixtures/\(name)") ?? []
}

// MARK: - Descriptors

func usbTestDescriptors(_ t: Tests) {
    t.section("descriptors")
    for (name, pid) in [("tablet", 1), ("mouse", 1), ("kbd", 1)] {
        let dev = usbFixture(t, "\(name)_device.bin")
        do throws(USBDescError) {
            let d = try usbDescParseDevice(dev)
            t.equal(Int(d.vendorID), 0x0627, "\(name) vendor")
            t.equal(Int(d.productID), pid, "\(name) product")
            t.equal(Int(d.bcdUSB), 0x0200, "\(name) bcdUSB")
            t.equal(Int(d.maxPacketSize0), 64, "\(name) mps0") // high-speed on qemu-xhci
            t.equal(Int(d.numConfigurations), 1, "\(name) configs")
            t.equal(Int(try usbDescParseDevicePrefix(Array(dev.prefix(8)))), 64, "\(name) prefix mps0")
        } catch { t.check(false, "\(name) device parses") }
    }
    do throws(USBDescError) {
        let c = try usbDescParseConfiguration(usbFixture(t, "tablet_config.bin"))
        t.equal(Int(c.descriptor.totalLength), 34, "tablet total length")
        t.equal(Int(c.descriptor.configurationValue), 1, "config value")
        t.check(c.descriptor.remoteWakeup && !c.descriptor.selfPowered, "attributes")
        t.equal(c.interfaces.count, 1, "one interface")
        let i = c.interfaces[0]
        t.equal(Int(i.descriptor.interfaceClass), 3, "HID class")
        t.equal(Int(i.hid?.reportDescriptorLength ?? 0), 74, "report descriptor length")
        t.equal(i.endpoints.count, 1, "one endpoint")
        let e = i.endpoints[0].descriptor
        t.check(e.isIn && e.number == 1 && e.transferType == .interrupt, "interrupt IN 1")
        t.equal(e.maxPacketSize, 8, "endpoint mps")
        t.equal(Int(e.interval), 4, "endpoint interval") // high-speed: 2^(4-1) microframes = 1 ms
        t.equal(Int(xhciInterval(speed: XHCISpeed.high, type: .interrupt, bInterval: e.interval)), 3, "tablet context interval")
        let k = try usbDescParseConfiguration(usbFixture(t, "kbd_config.bin"))
        t.check(k.interfaces[0].descriptor.interfaceSubClass == 1 && k.interfaces[0].descriptor.interfaceProtocol == 1,
                "keyboard boot interface")
        t.equal(Int(k.interfaces.count), 1, "keyboard interfaces")
        t.equal(Int(k.interfaces[0].endpoints[0].descriptor.interval), 7, "keyboard interval (2^6 microframes: 8 ms)")
        t.equal(Int(k.interfaces[0].hid?.reportDescriptorLength ?? 0), 63, "keyboard report descriptor length")
        let m = try usbDescParseConfiguration(usbFixture(t, "mouse_config.bin"))
        t.equal(Int(m.interfaces[0].descriptor.interfaceProtocol), 2, "mouse boot protocol")
    } catch { t.check(false, "configurations parse") }

    // A composite configuration: IAD before the interface, two interfaces
    // (one with an alternate setting), SS companion, trailing junk past wTotalLength.
    var comp: [UInt8] = [9, 2, 0, 0, 2, 1, 0, 0x80, 50]
    comp += [8, 11, 0, 2, 8, 6, 80, 0]                   // IAD (skipped)
    comp += [9, 4, 0, 0, 2, 8, 6, 80, 0]                 // mass storage
    comp += [7, 5, 0x81, 2, 0x00, 0x04, 0]               // bulk IN 1024
    comp += [6, 0x30, 3, 0, 0, 0]                         // companion: burst 3
    comp += [7, 5, 0x02, 2, 0x00, 0x04, 0]               // bulk OUT
    comp += [9, 4, 1, 0, 0, 0xFF, 0, 0, 0]               // vendor, alt 0
    comp += [9, 4, 1, 1, 1, 0xFF, 0, 0, 0]               // alt 1
    comp += [7, 5, 0x83, 3, 0x40, 0x00, 4]
    comp[2] = UInt8(comp.count)
    comp += [0xDE, 0xAD]
    do throws(USBDescError) {
        let c = try usbDescParseConfiguration(comp)
        t.equal(c.interfaces.count, 3, "composite interfaces")
        t.equal(c.defaultInterfaces.count, 2, "default alt settings")
        t.equal(c.interfaces[0].endpoints.count, 2, "bulk endpoints")
        t.equal(Int(c.interfaces[0].endpoints[0].companion?.maxBurst ?? 0), 3, "companion attached")
        t.check(c.interfaces[0].endpoints[1].companion == nil, "companion only on its endpoint")
        t.equal(c.interfaces[0].endpoints[0].descriptor.maxPacketSize, 1024, "SS bulk mps")
        t.equal(Int(c.interfaces[2].descriptor.alternateSetting), 1, "alt 1 kept")
    } catch { t.check(false, "composite parses") }

    func expectError(_ b: [UInt8], _ e: USBDescError, _ label: String) {
        do throws(USBDescError) { _ = try usbDescParseConfiguration(b); t.check(false, label) }
        catch { t.check(error == e, label) }
    }
    expectError([9, 2, 34, 0, 1, 1, 0, 0, 0], .truncated, "short total")
    expectError([9, 2, 4, 0, 1, 1, 0, 0, 0], .badTotalLength, "total under header")
    expectError([9, 2, 11, 0, 1, 1, 0, 0, 0, 0, 4], .badLength, "zero bLength")
    expectError([9, 2, 12, 0, 1, 1, 0, 0, 0, 9, 4, 0], .truncated, "descriptor past total")
    expectError([9, 1, 9, 0, 1, 1, 0, 0, 0], .badType, "not a config")
    expectError([9, 2, 14, 0, 1, 1, 0, 0, 0, 5, 4, 0, 0, 0], .badLength, "short interface")
    var many: [UInt8] = [9, 2, 0, 0, 1, 1, 0, 0, 0]
    for k in 0..<40 { many += [9, 4, UInt8(k), 0, 0, 3, 0, 0, 0] }
    many[2] = UInt8(many.count & 0xFF); many[3] = UInt8(many.count >> 8)
    expectError(many, .tooMany, "too many interfaces")

    // Strings.
    do throws(USBDescError) {
        t.equal(try usbDescParseLanguages([4, 3, 0x09, 0x04]), [0x0409], "language ids")
        t.equal(try usbDescParseString(usbDescEncodeString("QEMU USB Tablet")), "QEMU USB Tablet", "ASCII string")
        t.equal(try usbDescParseString([8, 3, 0xE9, 0x00, 0x3D, 0xD8, 0x00, 0xDE]), "é😀", "surrogate pair")
        t.equal(try usbDescParseString([6, 3, 0x3D, 0xD8, 0x41, 0x00]), "\u{FFFD}A", "lone high surrogate")
        t.equal(try usbDescParseString([4, 3, 0x00, 0xDC]), "\u{FFFD}", "lone low surrogate")
        t.equal(try usbDescParseString([5, 3, 0x41, 0x00, 0x42]), "A", "odd length")
        t.equal(try usbDescParseString([8, 3, 0x41, 0, 0, 0, 0, 0]), "A", "trailing NULs")
        t.equal(try usbDescParseString([2, 3]), "", "empty string")
    } catch { t.check(false, "strings parse") }
    do throws(USBDescError) { _ = try usbDescParseString([10, 3, 0x41, 0]); t.check(false, "string past data") }
    catch { t.check(error == .truncated, "string past data") }

    // HID descriptor with the report entry second.
    do throws(USBDescError) {
        let h = try usbDescParseHID([12, 0x21, 0x11, 0x01, 0, 2, 0x23, 5, 0, 0x22, 0x40, 0x01])
        t.equal(Int(h.reportDescriptorLength), 0x140, "HID report length from second entry")
        t.equal(Int(h.bcdHID), 0x111, "bcdHID")
    } catch { t.check(false, "HID descriptor") }
}

// MARK: - Requests

func usbTestRequests(_ t: Tests) {
    t.section("requests")
    t.equal(usbReqGetDescriptor(type: USBDescType.device, length: 18).bytes,
            [0x80, 6, 0, 1, 0, 0, 18, 0], "GET_DESCRIPTOR device")
    t.equal(usbReqGetDescriptor(type: USBDescType.string, index: 2, language: 0x409, length: 255).bytes,
            [0x80, 6, 2, 3, 0x09, 0x04, 255, 0], "GET_DESCRIPTOR string")
    t.equal(usbReqGetHIDReportDescriptor(interface: 0, length: 74).bytes,
            [0x81, 6, 0, 0x22, 0, 0, 74, 0], "GET_DESCRIPTOR report")
    t.equal(usbReqSetAddress(5).bytes, [0, 5, 5, 0, 0, 0, 0, 0], "SET_ADDRESS")
    t.equal(usbReqSetConfiguration(1).bytes, [0, 9, 1, 0, 0, 0, 0, 0], "SET_CONFIGURATION")
    t.equal(usbReqHIDSetIdle(interface: 0).bytes, [0x21, 0x0A, 0, 0, 0, 0, 0, 0], "SET_IDLE")
    t.equal(usbReqHIDSetProtocol(interface: 1, boot: true).bytes, [0x21, 0x0B, 0, 0, 1, 0, 0, 0], "SET_PROTOCOL boot")
    t.equal(usbReqHIDSetProtocol(interface: 1, boot: false).bytes, [0x21, 0x0B, 1, 0, 1, 0, 0, 0], "SET_PROTOCOL report")
    t.equal(usbReqHIDSetReport(interface: 0, length: 1).bytes, [0x21, 9, 0, 2, 0, 0, 1, 0], "SET_REPORT LEDs")
    t.equal(usbReqGetStatus(recipient: USBRequestType.endpoint, index: 0x81).bytes,
            [0x82, 0, 0, 0, 0x81, 0, 2, 0], "GET_STATUS endpoint")
    t.equal(usbReqClearHalt(endpointAddress: 0x81).bytes, [2, 1, 0, 0, 0x81, 0, 0, 0], "CLEAR_FEATURE HALT")
    t.equal(usbReqHubGetDescriptor().bytes, [0xA0, 6, 0, 0x29, 0, 0, 71, 0], "GET_HUB_DESCRIPTOR")
    t.equal(usbReqHubGetDescriptor(superSpeed: true, length: 12).bytes, [0xA0, 6, 0, 0x2A, 0, 0, 12, 0], "GET_HUB_DESCRIPTOR SS")
    t.equal(usbReqHubGetPortStatus(port: 3).bytes, [0xA3, 0, 0, 0, 3, 0, 4, 0], "GET_PORT_STATUS")
    t.equal(usbReqHubSetPortFeature(port: 2, feature: USBHubFeature.portPower).bytes,
            [0x23, 3, 8, 0, 2, 0, 0, 0], "SET_PORT_FEATURE power")
    t.equal(usbReqHubSetPortFeature(port: 2, feature: USBHubFeature.portReset).bytes,
            [0x23, 3, 4, 0, 2, 0, 0, 0], "SET_PORT_FEATURE reset")
    t.equal(usbReqHubClearPortFeature(port: 4, feature: USBHubFeature.cPortConnection).bytes,
            [0x23, 1, 16, 0, 4, 0, 0, 0], "CLEAR C_PORT_CONNECTION")
    t.equal(usbReqHubSetDepth(1).bytes, [0x20, 12, 1, 0, 0, 0, 0, 0], "SET_HUB_DEPTH")
    t.equal(usbReqBOTReset(interface: 0).bytes, [0x21, 0xFF, 0, 0, 0, 0, 0, 0], "BOT reset")
    t.equal(usbReqBOTGetMaxLUN(interface: 0).bytes, [0xA1, 0xFE, 0, 0, 0, 0, 1, 0], "Get Max LUN")
    let s = usbReqGetDescriptor(type: 1, length: 18)
    t.check(s.immediate == 0x0012_0000_0100_0680, "immediate dwords")
    t.check(USBSetupPacket(s.bytes) == s && USBSetupPacket([1, 2]) == nil, "setup round trip")
}

// MARK: - HID

func usbTestHID(_ t: Tests) {
    t.section("HID tablet")
    do throws(HIDReportError) {
        let d = try hidReportParse(usbFixture(t, "tablet_report.bin"))
        t.check(!d.usesReportIDs, "no report ids")
        t.equal(d.fields.count, 4, "tablet fields")
        t.equal(d.reportLength(.input, id: 0), 6, "tablet report length")
        t.check(d.applications == [HIDUsage.mouse], "application Mouse")
        guard let s = hidPointerSummary(d), let r = s.primary else { t.check(false, "tablet summary"); return }
        t.check(r.absolute, "tablet absolute")
        t.equal(r.x?.bitOffset ?? -1, 8, "X offset")
        t.equal(r.y?.bitOffset ?? -1, 24, "Y offset")
        t.equal(r.x?.bitSize ?? -1, 16, "X size")
        t.equal(Int(r.x?.logicalMax ?? 0), 0x7FFF, "X max")
        t.check(r.wheel?.relative == true && r.wheel?.signed == true, "wheel relative signed")
        t.equal(r.buttonBits, [0, 1, 2, 3, 4], "buttons (QEMU's tablet has five)")
        let sample = hidPointerExtract(s, [0x05, 0xFF, 0x3F, 0x00, 0x40, 0xFE])
        t.check(sample?.x == 0x3FFF && sample?.y == 0x4000, "tablet X/Y")
        t.check(sample?.wheel == -2, "tablet wheel")
        t.check(sample?.buttons == 0b101, "tablet buttons")
        t.check(sample?.absolute == true, "sample absolute")
        t.check(hidPointerExtract(s, [0x01, 0xFF]) == nil, "short report")
        let noWheel = hidPointerExtract(s, [0x01, 0xFF, 0x7F, 0xFF, 0x7F])
        t.check(noWheel?.wheel == 0 && noWheel?.x == 0x7FFF, "missing wheel reads 0")
        t.equal(hidScaleAbsolute(0x7FFF, min: 0, max: 0x7FFF, extent: 1280), 1279, "scale max")
        t.equal(hidScaleAbsolute(0, min: 0, max: 0x7FFF, extent: 1280), 0, "scale min")
        t.equal(hidScaleAbsolute(0x4000, min: 0, max: 0x7FFF, extent: 801), 400, "scale mid")
        t.equal(hidScaleAbsolute(-5, min: 0, max: 0x7FFF, extent: 100), 0, "scale clamps")
        t.equal(hidScaleAbsolute(5, min: 3, max: 3, extent: 100), 0, "empty range")
    } catch { t.check(false, "tablet parses") }

    t.section("HID mouse")
    do throws(HIDReportError) {
        let d = try hidReportParse(usbFixture(t, "mouse_report.bin"))
        guard let s = hidPointerSummary(d), let r = s.primary else { t.check(false, "mouse summary"); return }
        t.check(!r.absolute, "mouse relative")
        t.equal(r.length, 4, "mouse report length")
        let m = hidPointerExtract(s, [0x02, 0xFB, 0x07, 0x01])
        t.check(m?.x == -5 && m?.y == 7 && m?.wheel == 1 && m?.buttons == 2, "mouse deltas")
        let boot = hidBootMouseExtract([0x01, 0x80, 0x7F])
        t.check(boot?.x == -128 && boot?.y == 127 && boot?.wheel == 0 && boot?.buttons == 1, "boot mouse")
        t.check(hidBootMouseExtract([1, 2]) == nil, "boot mouse short")
        let bs = hidBootMouseSummary()
        t.check(hidPointerExtract(bs, [0x04, 0xFF, 0x01, 0xFF]) == hidBootMouseExtract([0x04, 0xFF, 0x01, 0xFF]).map { v in
            var w = v; w.xMin = -127; return w }, "boot summary matches boot extractor")
    } catch { t.check(false, "mouse parses") }

    t.section("HID keyboard")
    do throws(HIDReportError) {
        let d = try hidReportParse(usbFixture(t, "kbd_report.bin"))
        t.check(hidLooksLikeBootKeyboard(d), "boot layout")
        t.check(hidPointerSummary(d) == nil, "keyboard is not a pointer")
        t.equal(d.reportLength(.input, id: 0), 8, "input length")
        t.equal(d.reportLength(.output, id: 0), 1, "LED output length")
        let keys = d.fields.first { $0.kind == .input && !$0.isVariable && !$0.isConstant }
        t.check(keys?.logicalMax == 255, "logical max 0xFF read unsigned")
        t.check(keys?.usage(at: 4) == 0x0007_0004, "usage range element")
    } catch { t.check(false, "keyboard parses") }

    t.section("HID report ids, push/pop, extended usages")
    // Report 1: consumer (16-bit); report 2: mouse with 5 buttons, 12-bit X/Y
    // (signed relative), wheel; globals pushed around report 1.
    let multi: [UInt8] = [
        0x05, 0x0C, 0x09, 0x01, 0xA1, 0x01, 0x85, 0x01, 0xA4,
        0x15, 0x00, 0x26, 0xFF, 0x03, 0x19, 0x00, 0x2A, 0xFF, 0x03, 0x75, 0x10, 0x95, 0x01, 0x81, 0x00,
        0xB4, 0xC0,
        0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x85, 0x02, 0x09, 0x01, 0xA1, 0x00,
        0x05, 0x09, 0x19, 0x01, 0x29, 0x05, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x05, 0x81, 0x02,
        0x75, 0x03, 0x95, 0x01, 0x81, 0x03,
        0x0B, 0x30, 0x00, 0x01, 0x00, 0x0B, 0x31, 0x00, 0x01, 0x00, // extended X, Y
        0x16, 0x01, 0xF8, 0x26, 0xFF, 0x07, 0x75, 0x0C, 0x95, 0x02, 0x81, 0x06,
        0x0B, 0x38, 0x00, 0x01, 0x00, 0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x01, 0x81, 0x06,
        0xFE, 0x02, 0x10, 0xAA, 0xBB, // long item, ignored
        0xC0, 0xC0]
    do throws(HIDReportError) {
        let d = try hidReportParse(multi)
        t.check(d.usesReportIDs, "report ids used")
        t.equal(d.reportLength(.input, id: 1), 3, "report 1 length")
        t.equal(d.reportLength(.input, id: 2), 6, "report 2 length")
        t.equal(d.applications.count, 2, "two applications")
        guard let s = hidPointerSummary(d), let r = s.primary else { t.check(false, "multi summary"); return }
        t.equal(Int(r.reportID), 2, "pointer report id")
        t.equal(r.buttonBits.count, 5, "five buttons")
        t.equal(r.x?.bitOffset ?? -1, 8, "X after buttons and padding")
        t.equal(r.y?.bitOffset ?? -1, 20, "Y packed after X")
        // buttons 0b10001, X = -3 (0xFFD), Y = 5 (0x005), wheel -1.
        let v = hidPointerExtract(s, [0x02, 0x11, 0xFD, 0x5F, 0x00, 0xFF])
        t.check(v?.buttons == 0b10001, "multi buttons")
        t.check(v?.x == -3 && v?.y == 5, "12-bit signed X/Y")
        t.check(v?.wheel == -1, "multi wheel")
        t.check(hidPointerExtract(s, [0x01, 0x00, 0x00]) == nil, "consumer report is not the pointer")
        t.check(hidPointerExtract(s, [0x07, 0, 0, 0, 0, 0]) == nil, "unknown report id")
        t.check(hidPointerExtract(s, []) == nil, "empty report")
        // Pop restored the empty globals, so report 2's mouse fields had their own.
        let consumer = d.fields.first { $0.reportID == 1 }
        t.check(consumer?.usage(at: 0) == 0x000C_0000 && consumer?.logicalMax == 0x3FF, "consumer field")
    } catch { t.check(false, "multi parses (\(error))") }

    func expectHID(_ b: [UInt8], _ e: HIDReportError, _ label: String) {
        do throws(HIDReportError) { _ = try hidReportParse(b); t.check(false, label) }
        catch { t.check(error == e, label) }
    }
    expectHID([0xC0], .collectionUnderflow, "end collection underflow")
    expectHID([UInt8](repeating: 0xA1, count: 17).flatMap { [$0, 0x00] }, .collectionTooDeep, "collection depth")
    expectHID([UInt8](repeating: 0xA4, count: 9), .pushTooDeep, "push depth")
    expectHID([0xB4], .popUnderflow, "pop underflow")
    expectHID([0x26, 0xFF], .truncatedItem, "truncated item")
    expectHID([0x85, 0x00], .badReportID, "report id 0")
    expectHID([0x75, 0x20, 0x96, 0x00, 0x10, 0x81, 0x02, 0x81, 0x02], .reportTooLarge, "report too large")
    expectHID([0xFE, 0x05, 0x00, 1, 2], .truncatedItem, "truncated long item")
    var lots: [UInt8] = [0x75, 0x01, 0x95, 0x01]
    for _ in 0..<300 { lots += [0x81, 0x02] }
    expectHID(lots, .tooManyFields, "too many fields")
    do throws(HIDReportError) {
        let d = try hidReportParse([0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x09, 0x30])
        t.check(d.fields.isEmpty, "unclosed collection tolerated")
    } catch { t.check(false, "unclosed collection tolerated") }

    t.section("HID bits")
    t.check(hidExtractBits([0xAB, 0xCD], bitOffset: 4, bitSize: 8) == 0xDA, "nibble-straddling bits")
    t.check(hidExtractBits([1, 2, 3, 4, 5], bitOffset: 8, bitSize: 32) == 0x0504_0302, "32-bit field")
    t.check(hidExtractBits([1], bitOffset: 1, bitSize: 8) == nil, "past end")
    t.check(hidExtractBits([1], bitOffset: 0, bitSize: 0) == nil, "zero width")
    t.check(hidSignExtend(0xFFD, bitSize: 12) == -3 && hidSignExtend(0x7FF, bitSize: 12) == 2047, "sign extend")
}

// MARK: - Keyboard

func usbTestKeyboard(_ t: Tests) {
    t.section("boot keyboard")
    var k = HIDBootKeyboard()
    let a: UInt8 = 0x04, b: UInt8 = 0x05, c: UInt8 = 0x06
    var d = k.apply([0, 0, a, 0, 0, 0, 0, 0])
    t.check(d?.down.array == [a] && d?.up.count == 0, "press a")
    d = k.apply([HIDModifier.leftShift, 0, a, b, 0, 0, 0, 0])
    t.check(d?.down.array == [b] && d?.modifiersDown == HIDModifier.leftShift, "press b with shift")
    d = k.apply([HIDModifier.leftShift, 0, b, 0, 0, 0, 0, 0])
    t.check(d?.up.array == [a] && d?.down.count == 0 && d?.modifiersDown == 0, "release a")
    d = k.apply([0, 0, 1, 1, 1, 1, 1, 1])
    t.check(d?.rollOver == true && d?.down.count == 0 && d?.up.count == 0, "rollover ignored")
    t.check(d?.modifiersUp == HIDModifier.leftShift, "rollover still applies modifiers")
    t.check(k.keys.array == [b], "keys held through rollover")
    d = k.apply([0, 0, c, c, b, 0xE1, 0, 0])
    t.check(d?.down.array == [c], "duplicates and modifier usages ignored")
    d = k.apply([0, 0, c])
    t.check(d?.up.array == [b] && d?.down.count == 0, "short report")
    t.check(k.apply([0, 0]) == nil, "too short")
    d = k.apply([0x81, 0, 4, 5, 6, 7, 8, 9])
    t.check(d?.down.array == [4, 5, 7, 8, 9] && d?.modifiers == 0x81, "six keys")
    t.check(d?.isEmpty == false, "not empty")
    d = k.apply([0x81, 0, 4, 5, 6, 7, 8, 9])
    t.check(d?.isEmpty == true, "repeat report is empty")
    let r = k.reset()
    t.equal(r.up.count, 6, "reset releases keys")
    t.check(r.modifiersUp == 0x81, "reset releases modifiers")
    var l = HIDKeyList()
    for u in [UInt8](1...10) { l.insert(u) }
    t.check(l.count == 6 && l[5] == 6 && l[6] == 0 && l[-1] == 0, "key list bounded")
}

// MARK: - TRBs

func usbTestTRBs(_ t: Tests) {
    t.section("TRBs")
    let setup = XHCITRB.setupStage(usbReqGetDescriptor(type: 1, length: 18), transfer: .inData)
    t.check(setup.d0 == 0x0100_0680 && setup.d1 == 0x0012_0000 && setup.d2 == 8, "setup immediate")
    t.check(setup.d3 == (2 << 10 | 1 << 6 | 3 << 16), "setup flags")
    let ct = XHCITRB.controlTransfer(usbReqGetDescriptor(type: 1, length: 18), buffer: 0x1234_5000)
    t.equal(ct.count, 3, "IN control: 3 TRBs")
    t.check(ct[1].type == XHCITRBType.dataStage && ct[1].d3 & XHCITRBFlag.dirIn != 0 && ct[1].d2 == 18, "data IN")
    t.check(ct[2].type == XHCITRBType.statusStage && ct[2].d3 & XHCITRBFlag.dirIn == 0 && ct[2].ioc, "status OUT")
    let nd = XHCITRB.controlTransfer(usbReqSetConfiguration(1), buffer: 0)
    t.check(nd.count == 2 && nd[0].d3 >> 16 & 3 == 0 && nd[1].d3 & XHCITRBFlag.dirIn != 0, "no-data control")
    let out = XHCITRB.controlTransfer(usbReqHIDSetReport(interface: 0, length: 1), buffer: 0x2000)
    t.check(out[0].d3 >> 16 & 3 == 2 && out[1].d3 & XHCITRBFlag.dirIn == 0 && out[2].d3 & XHCITRBFlag.dirIn != 0,
            "OUT control")
    let n = XHCITRB.normal(buffer: 0x1_2345_6780, length: 8, tdSize: 2, interrupter: 1, ioc: true, isp: true, chain: true)
    t.check(n.d0 == 0x2345_6780 && n.d1 == 1 && n.d2 == (8 | 2 << 17 | 1 << 22), "normal dwords")
    t.check(n.type == XHCITRBType.normal && n.ioc && n.chain && n.d3 & XHCITRBFlag.isp != 0, "normal flags")
    t.check(XHCITRB.normal(buffer: 0, length: 1 << 20).d2 & 0x1_FFFF == 0x1_FFFF, "normal length clamped")
    let link = XHCITRB.link(target: 0xABC0_0000, toggleCycle: true)
    t.check(link.type == XHCITRBType.link && link.d3 & XHCITRBFlag.toggleCycle != 0 && link.d0 == 0xABC0_0000, "link")
    let addr = XHCITRB.addressDevice(slot: 3, inputContext: 0x5000, blockSetAddress: true)
    t.check(addr.type == XHCITRBType.addressDevice && addr.slotID == 3 && addr.d3 & XHCITRBFlag.bsr != 0
            && addr.d0 == 0x5000, "address device")
    let re = XHCITRB.resetEndpoint(slot: 2, endpoint: 3)
    t.check(re.type == XHCITRBType.resetEndpoint && re.slotID == 2 && re.endpointID == 3, "reset endpoint")
    let st = XHCITRB.setTRDequeuePointer(slot: 2, endpoint: 3, pointer: 0x8040, cycle: true)
    t.check(st.d0 == 0x8041 && st.slotID == 2 && st.endpointID == 3, "set TR dequeue")
    t.check(XHCITRB.enableSlot().type == XHCITRBType.enableSlot && XHCITRB.noOpCommand().type == 23, "commands")
    t.check(XHCITRB.stopEndpoint(slot: 1, endpoint: 1, suspend: true).d3 & XHCITRBFlag.suspend != 0, "stop endpoint")
    t.check(XHCITRB.configureEndpoint(slot: 1, inputContext: 0x9000, deconfigure: false).type == 12, "configure")
    t.check(XHCITRB.evaluateContext(slot: 1, inputContext: 0x9000).type == 13, "evaluate")
    t.check(XHCITRB.disableSlot(slot: 4).slotID == 4 && XHCITRB.resetDevice(slot: 4).type == 17, "slot commands")
    t.equal(setup.bytes.count, 16, "TRB bytes")

    // Events round trip.
    let te = xhciDecodeEvent(XHCITRB.transferEvent(trb: 0x1_0000_0010, residual: 3, code: 13, slot: 2, endpoint: 3))
    if case .transfer(let e) = te {
        t.check(e.trbPointer == 0x1_0000_0010 && e.residual == 3 && e.slot == 2 && e.endpoint == 3, "transfer event")
        t.check(e.error == .shortPacket, "short packet")
    } else { t.check(false, "transfer event type") }
    if case .commandCompletion(let e) = xhciDecodeEvent(XHCITRB.commandCompletionEvent(command: 0x4000, code: 1, slot: 7)) {
        t.check(e.commandPointer == 0x4000 && e.slot == 7 && e.error == nil, "command completion")
    } else { t.check(false, "command completion type") }
    t.check(xhciDecodeEvent(XHCITRB.portStatusChangeEvent(port: 5)) == .portStatusChange(port: 5, code: 1), "port status")
    t.check(xhciDecodeEvent(XHCITRB.hostControllerEvent(code: 21)) == .hostController(code: 21), "host controller")
    t.check(xhciDecodeEvent(XHCITRB(0, 0, 0, 39 << 10)) == .other(type: 39), "other event")
    t.check(xhciCompletionError(1) == nil && xhciCompletionError(6) == .stall && xhciCompletionError(19) == .contextState
            && xhciCompletionError(4) == .transaction && xhciCompletionError(3) == .babble
            && xhciCompletionError(5) == .trb && xhciCompletionError(200) == .other(200), "completion codes")
    t.check(usbErrorHaltsEndpoint(.stall) && !usbErrorHaltsEndpoint(.shortPacket), "halting errors")
    for c in 0...40 { _ = usbErrorName(xhciCompletionError(UInt8(c)) ?? .timeout) }
}

// MARK: - Rings

func usbTestRings(_ t: Tests) {
    t.section("ring memory")
    let f = FakeFrame(physical: 0x10_0000)
    defer { f.free() }
    t.check(XHCIRingMemory(base: f.base, physical: 0x10_0008) == nil, "misaligned physical")
    t.check(XHCIRingMemory(base: f.base, physical: 0x10_0000, trbCount: 1) == nil, "one TRB")
    t.check(XHCIRingMemory(base: f.base, physical: 0x1_FFC0, trbCount: 256) == nil, "crosses 64 KiB")
    guard let m = XHCIRingMemory(base: f.base, physical: 0x10_0000) else { t.check(false, "ring memory"); return }
    m.store(3, XHCITRB(1, 2, 3, 4))
    t.check(m.load(3) == XHCITRB(1, 2, 3, 4), "store/load")
    t.check(m.index(ofPhysical: 0x10_0030) == 3 && m.index(ofPhysical: 0x10_1000) == nil
            && m.index(ofPhysical: 0x10_0031) == nil && m.index(ofPhysical: 0xF_FFF0) == nil, "index of physical")

    t.section("command ring")
    usbTestCommandRing(t)
    t.section("transfer ring")
    usbTestTransferRing(t)
    t.section("event ring")
    usbTestEventRing(t)
}

/// A controller with a command ring (frame 1), event ring (frame 2) and ERST (frame 3).
func usbMakeController(eventTRBs: Int = 256) -> (FakeXHCI, XHCIProducerRing, XHCIEventRing, [FakeFrame])? {
    let fc = FakeFrame(physical: 0x20_0000), fe = FakeFrame(physical: 0x20_1000), fr = FakeFrame(physical: 0x20_2000)
    guard let cm = XHCIRingMemory(base: fc.base, physical: fc.physical),
          let em = XHCIRingMemory(base: fe.base, physical: fe.physical, trbCount: eventTRBs),
          let ev = XHCIEventRing(memory: em) else { return nil }
    let cmd = XHCIProducerRing(memory: cm)
    let hc = FakeXHCI()
    hc.addFrame(fc); hc.addFrame(fe); hc.addFrame(fr)
    ev.writeERSTEntry(at: fr.base)
    let erst = XHCITRB(fr.base.load(fromByteOffset: 0, as: UInt32.self), fr.base.load(fromByteOffset: 4, as: UInt32.self),
                       fr.base.load(fromByteOffset: 8, as: UInt32.self), 0)
    hc.writeCRCR(cmd.dequeuePointerForHardware)
    hc.programEventRing(erstEntry: erst, erdp: ev.erdpValue(clearBusy: false))
    return (hc, cmd, ev, [fc, fe, fr])
}

func usbTestCommandRing(_ t: Tests) {
    guard let made = usbMakeController() else { t.check(false, "controller"); return }
    let (hc, _, _, frames) = made
    var cmd = made.1, ev = made.2
    defer { for f in frames { f.free() } }
    t.check(cmd.dequeuePointerForHardware == 0x20_0001, "CRCR value")
    t.equal(cmd.capacity, 255, "capacity")
    // No-Op, then Enable Slot.
    let p0 = cmd.enqueue(XHCITRB.noOpCommand())
    let p1 = cmd.enqueue(XHCITRB.enableSlot())
    t.check(p0 == 0x20_0000 && p1 == 0x20_0010, "enqueue addresses")
    t.check(ev.pop() == nil, "no events before the doorbell")
    t.equal(hc.runCommands(), 2, "two commands run")
    var got: [XHCICommandCompletionEvent] = []
    while let e = ev.popEvent() { if case .commandCompletion(let c) = e { got.append(c) } }
    t.equal(got.count, 2, "two completions")
    t.check(got.first?.commandPointer == p0 && got.first?.error == nil, "no-op completed")
    t.check(got.last?.commandPointer == p1 && got.last?.slot == 1, "slot 1 enabled")
    for c in got { t.check(cmd.complete(trbPhysical: c.commandPointer), "complete command") }
    t.check(!cmd.complete(trbPhysical: p1 ?? 0), "stale completion rejected")
    t.check(!cmd.complete(trbPhysical: 0x99_0000), "foreign completion rejected")
    hc.writeERDP(ev.erdpValue())
    t.check(!hc.ehb, "EHB cleared")
    t.equal(cmd.freeCount, 255, "all free again")

    // Many commands in uneven batches: thousands of wraps of the link TRB.
    var rng = TestRandom(seed: 42)
    var issued = 0, completed = 0
    var pending: [UInt64] = []
    var orderOK = true
    while completed < 20_000 {
        let batch = 1 + rng.below(min(cmd.freeCount, 300))
        for _ in 0..<batch {
            guard let p = cmd.enqueue(XHCITRB.noOpCommand()) else { break }
            pending.append(p); issued += 1
        }
        hc.runCommands(limit: 1 + rng.below(400))
        while let e = ev.popEvent() {
            if case .commandCompletion(let c) = e {
                if pending.first != c.commandPointer { orderOK = false }
                if !pending.isEmpty { pending.removeFirst() }
                if !cmd.complete(trbPhysical: c.commandPointer) { orderOK = false }
                completed += 1
            }
        }
        hc.writeERDP(ev.erdpValue())
    }
    t.check(orderOK, "completions in order, all accepted")
    t.check(hc.protocolErrors.isEmpty, "no protocol errors", hc.protocolErrors.first ?? "")
    t.check(hc.linksFollowed >= 20_000 / 255, "link TRB followed on every wrap", "\(hc.linksFollowed)")
    t.equal(cmd.inFlight, pending.count, "in-flight accounting")

    // Scripted failure code.
    hc.runCommands()
    while let e = ev.popEvent() { if case .commandCompletion(let c) = e { _ = cmd.complete(trbPhysical: c.commandPointer) } }
    hc.writeERDP(ev.erdpValue())
    hc.commandCodes = [9]
    _ = cmd.enqueue(XHCITRB.enableSlot())
    hc.runCommands()
    if case .commandCompletion(let c)? = ev.popEvent() {
        t.check(c.error == .noSlotsAvailable && c.slot == 0, "scripted no-slots")
    } else { t.check(false, "scripted completion") }
}

func usbTestTransferRing(_ t: Tests) {
    guard let made = usbMakeController(eventTRBs: 16) else { t.check(false, "controller"); return }
    let hc = made.0
    var ev = made.2, frames = made.3
    let ft = FakeFrame(physical: 0x30_0000)
    frames.append(ft); hc.addFrame(ft)
    defer { for f in frames { f.free() } }
    guard let tm = XHCIRingMemory(base: ft.base, physical: ft.physical, trbCount: 64) else { t.check(false, "ring"); return }
    var ring = XHCIProducerRing(memory: tm)
    let slot: UInt8 = 1, dci = xhciEndpointDCI(address: 0x81)
    hc.setDequeue(slot: slot, dci: dci, pointer: ring.dequeuePointerForHardware)

    // Full-ring backpressure.
    var n = 0
    while ring.enqueue(XHCITRB.normal(buffer: 0x40_0000, length: 8)) != nil { n += 1 }
    t.equal(n, 63, "fills to capacity")
    t.check(ring.freeCount == 0 && ring.enqueueTD([XHCITRB.noOp()]) == nil, "full ring refuses")
    hc.runEndpoint(slot: slot, dci: dci, limit: 10)
    t.check(ring.enqueue(XHCITRB.noOp()) == nil, "still full until completions are seen")
    var done = 0
    while let e = ev.popEvent() {
        if case .transfer(let x) = e, ring.complete(trbPhysical: x.trbPointer) { done += 1 }
    }
    hc.writeERDP(ev.erdpValue())
    t.equal(done, 10, "ten completions")
    t.equal(ring.freeCount, 10, "ten free")

    // Steady state: an interrupt endpoint keeps 24 reports queued, 30,000
    // completions with a 16-entry event ring (events back up behind ERDP).
    for _ in 0..<53 {
        hc.runEndpoint(slot: slot, dci: dci, limit: 5)
        while let e = ev.popEvent() { if case .transfer(let x) = e { _ = ring.complete(trbPhysical: x.trbPointer) } }
        hc.writeERDP(ev.erdpValue())
    }
    t.check(ring.inFlight == 0, "drained", "\(ring.inFlight)")
    var rng = TestRandom(seed: 7)
    var completions = 0, rejected = 0, maxBacklog = 0
    var residualOK = true
    hc.transferResult = { trb in (UInt8(13), UInt32(trb.d2 & 0xFF) / 2) }
    while completions < 30_000 {
        while ring.inFlight < 24, ring.enqueue(XHCITRB.normal(buffer: 0x40_0000, length: 6, isp: true)) != nil {}
        hc.runEndpoint(slot: slot, dci: dci, limit: rng.below(30))
        maxBacklog = max(maxBacklog, hc.backlog.count)
        // Sometimes drain only a few events before writing ERDP.
        var k = 0
        let take = rng.below(3) == 0 ? 2 : 100
        while k < take, let e = ev.popEvent() {
            if case .transfer(let x) = e {
                if x.residual != 3 || x.error != .shortPacket { residualOK = false }
                if ring.complete(trbPhysical: x.trbPointer) { completions += 1 } else { rejected += 1 }
            }
            k += 1
        }
        hc.writeERDP(ev.erdpValue())
    }
    t.check(residualOK, "residual and short packet code")
    t.equal(rejected, 0, "no rejected completions")
    t.check(maxBacklog > 0, "event ring filled and backed up")
    t.check(hc.protocolErrors.isEmpty, "no protocol errors", hc.protocolErrors.first ?? "")
    t.check(hc.linksFollowed > 30_000 / 63, "transfer ring wrapped", "\(hc.linksFollowed)")

    // A chained TD across the link TRB: the link carries the chain bit.
    hc.transferResult = { _ in (1, 0) }
    hc.runEndpoint(slot: slot, dci: dci)
    while let e = ev.popEvent() { if case .transfer(let x) = e { _ = ring.complete(trbPhysical: x.trbPointer) } }
    hc.writeERDP(ev.erdpValue())
    while ring.enqueueIndex != ring.capacity - 1 {
        _ = ring.enqueue(XHCITRB.noOp())
        hc.runEndpoint(slot: slot, dci: dci)
        while let e = ev.popEvent() { if case .transfer(let x) = e { _ = ring.complete(trbPhysical: x.trbPointer) } }
        hc.writeERDP(ev.erdpValue())
    }
    let cycleBefore = ring.cycle
    let td = ring.enqueueTD(XHCITRB.controlTransfer(usbReqGetDescriptor(type: 1, length: 18), buffer: 0x40_0000).enumerated().map {
        (i, trb) in var x = trb; if i < 2 { x.d3 |= XHCITRBFlag.chain }; return x })
    t.check(td != nil && td?.first == tm.physicalAddress(of: 62) && td?.last == tm.physicalAddress(of: 1), "TD wraps")
    let linkTRB = tm.load(63)
    t.check(linkTRB.type == XHCITRBType.link && linkTRB.chain && linkTRB.cycle == cycleBefore, "link chained, cycle")
    t.check(tm.load(62).cycle == cycleBefore && tm.load(0).cycle == !cycleBefore, "first TRB valid after the TD")
    hc.runEndpoint(slot: slot, dci: dci)
    var lastPtr: UInt64 = 0
    while let e = ev.popEvent() { if case .transfer(let x) = e { lastPtr = x.trbPointer } }
    hc.writeERDP(ev.erdpValue())
    t.check(lastPtr == td?.last, "event on the status stage")
    t.check(ring.complete(trbPhysical: lastPtr) && ring.inFlight == 0, "TD completed")

    // Stall recovery: abandon and point the controller at the new dequeue.
    _ = ring.enqueue(XHCITRB.normal(buffer: 0x40_0000, length: 8))
    _ = ring.enqueue(XHCITRB.normal(buffer: 0x40_0000, length: 8))
    let (ptr, cyc) = ring.abandon()
    t.check(ring.inFlight == 0 && ptr == tm.physicalAddress(of: ring.enqueueIndex) && cyc == ring.cycle, "abandon")
    hc.setDequeue(slot: slot, dci: dci, pointer: ptr | (cyc ? 1 : 0))
    t.equal(hc.runEndpoint(slot: slot, dci: dci), 0, "abandoned TRBs skipped")
    let s1 = ring.enqueue(XHCITRB.normal(buffer: 0x40_0000, length: 8))
    t.equal(hc.runEndpoint(slot: slot, dci: dci), 1, "runs after the new dequeue")
    if case .transfer(let x)? = ev.popEvent() { t.check(x.trbPointer == s1, "event for the new TRB") }
    else { t.check(false, "event after abandon") }
    hc.writeERDP(ev.erdpValue())
    t.check(ring.isInFlight(s1 ?? 0) && ring.complete(trbPhysical: s1 ?? 0), "in flight then complete")

    ring.reset()
    t.check(ring.enqueueIndex == 0 && ring.cycle && ring.inFlight == 0 && tm.load(0).d3 == 0, "reset")
}

func usbTestEventRing(_ t: Tests) {
    guard let made = usbMakeController(eventTRBs: 16) else { t.check(false, "controller"); return }
    let hc = made.0, frames = made.3
    var ev = made.2
    defer { for f in frames { f.free() } }
    t.check(ev.erstEntry == XHCITRB(0x20_1000, 0, 16, 0), "ERST entry")
    t.check(ev.erdpValue() == 0x20_1008 && ev.erdpValue(clearBusy: false) == 0x20_1000, "ERDP initial")
    // 15 fit (one slot stays empty), the rest wait.
    for p in 1...40 { hc.post(XHCITRB.portStatusChangeEvent(port: UInt8(p))) }
    t.equal(hc.eventsPosted, 15, "event ring full at 15")
    var seen: [UInt8] = []
    var rounds = 0
    while seen.count < 40 && rounds < 100 {
        while let e = ev.popEvent() { if case .portStatusChange(let p, _) = e { seen.append(p) } }
        hc.writeERDP(ev.erdpValue())
        rounds += 1
    }
    t.equal(seen, [UInt8](1...40), "every event once, in order, across wraps")
    t.check(ev.dequeuePointer == 0x20_1000 + UInt64((40 % 16) * 16), "dequeue position after wraps")
    t.check(ev.cycle == false || 40 / 16 % 2 == 0, "consumer cycle toggled per wrap")
    t.check(ev.popEvent() == nil, "drained")
    t.check(XHCIEventRing(memory: XHCIRingMemory(base: frames[1].base, physical: 0x20_1000, trbCount: 8)!) == nil,
            "event ring under 16 TRBs refused")
    ev.reset()
    t.check(ev.dequeueIndex == 0 && ev.cycle, "event ring reset")
}

// MARK: - Contexts

func usbTestContexts(_ t: Tests) {
    t.section("contexts")
    t.check(xhciEndpointDCI(address: 0x00) == 1 && xhciEndpointDCI(address: 0x81) == 3
            && xhciEndpointDCI(address: 0x02) == 4 && xhciEndpointDCI(address: 0x8F) == 31, "DCI")
    t.check(xhciEndpointType(.interrupt, directionIn: true) == 7 && xhciEndpointType(.bulk, directionIn: false) == 2
            && xhciEndpointType(.control, directionIn: true) == 4 && xhciEndpointType(.isochronous, directionIn: true) == 5,
            "EP types")
    t.equal(Int(xhciInterval(speed: XHCISpeed.full, type: .interrupt, bInterval: 10)), 6, "FS 10 ms → 2^6 x 125 us")
    t.equal(Int(xhciInterval(speed: XHCISpeed.low, type: .interrupt, bInterval: 1)), 3, "LS 1 ms")
    t.equal(Int(xhciInterval(speed: XHCISpeed.full, type: .interrupt, bInterval: 255)), 10, "FS 255 ms clamps")
    t.equal(Int(xhciInterval(speed: XHCISpeed.full, type: .interrupt, bInterval: 0)), 3, "FS 0 → 1 ms")
    t.equal(Int(xhciInterval(speed: XHCISpeed.high, type: .interrupt, bInterval: 4)), 3, "HS exponent")
    t.equal(Int(xhciInterval(speed: XHCISpeed.superSpeed, type: .interrupt, bInterval: 40)), 15, "SS clamps")
    t.equal(Int(xhciInterval(speed: XHCISpeed.full, type: .isochronous, bInterval: 1)), 3, "FS isoch")
    t.equal(Int(xhciInterval(speed: XHCISpeed.high, type: .bulk, bInterval: 9)), 0, "bulk 0")
    t.check(xhciDefaultMaxPacket0(speed: XHCISpeed.low) == 8 && xhciDefaultMaxPacket0(speed: XHCISpeed.high) == 64
            && xhciDefaultMaxPacket0(speed: XHCISpeed.superSpeed) == 512, "default mps0")
    t.check(usbEP0MaxPacket(descriptorValue: 8, speed: XHCISpeed.full) == 8
            && usbEP0MaxPacket(descriptorValue: 9, speed: XHCISpeed.superSpeed) == 512
            && usbEP0MaxPacket(descriptorValue: 7, speed: XHCISpeed.full) == 64, "mps0 from descriptor")

    var slot = XHCISlotContext()
    slot.routeString = 0x123; slot.speed = XHCISpeed.high; slot.contextEntries = 3; slot.rootHubPort = 2
    slot.hub = true; slot.numberOfPorts = 4; slot.ttThinkTime = 1; slot.multiTT = true
    let sd = slot.dwords
    t.check(sd[0] == (0x123 | 3 << 20 | 1 << 25 | 1 << 26 | 3 << 27) && sd[1] == (2 << 16 | 4 << 24) && sd[2] == 1 << 16,
            "slot dwords")
    t.check(XHCISlotContext(dwords: sd) == slot, "slot round trip")
    var out = sd; out[3] = 5 | UInt32(XHCISlotState.addressed) << 27
    let so = XHCISlotContext(dwords: out)
    t.check(so.deviceAddress == 5 && so.slotState == XHCISlotState.addressed, "slot output fields")

    let ep0 = XHCIEndpointContext.control(maxPacketSize: 64, ring: 0x5000)
    let e0 = ep0.dwords
    t.check(e0[1] == (3 << 1 | 4 << 3 | 64 << 16) && e0[2] == 0x5001 && e0[4] == 8, "EP0 dwords")
    t.check(XHCIEndpointContext(dwords: e0) == ep0, "EP0 round trip")
    let tabletEP = USBEndpointDescriptor(address: 0x81, attributes: 3, maxPacketSizeRaw: 8, interval: 10)
    if let c = XHCIEndpointContext.forEndpoint(tabletEP, speed: XHCISpeed.full, ring: 0x6000) {
        t.check(c.type == 7 && c.interval == 6 && c.maxPacketSize == 8 && c.maxESITPayload == 8
                && c.averageTRBLength == 8 && c.errorCount == 3, "interrupt IN context")
        t.check(XHCIEndpointContext(dwords: c.dwords) == c, "endpoint round trip")
    } else { t.check(false, "interrupt context") }
    let bulk = USBEndpointDescriptor(address: 0x02, attributes: 2, maxPacketSizeRaw: 1024, interval: 0)
    let comp = USBSSCompanionDescriptor(maxBurst: 15, attributes: 0, bytesPerInterval: 0)
    let bc = XHCIEndpointContext.forEndpoint(bulk, companion: comp, speed: XHCISpeed.superSpeed, ring: 0x7000)
    t.check(bc?.type == 2 && bc?.maxBurst == 15 && bc?.averageTRBLength == 3072 && bc?.interval == 0, "SS bulk OUT")
    let hb = USBEndpointDescriptor(address: 0x83, attributes: 3, maxPacketSizeRaw: 0x1400, interval: 1)
    let hc = XHCIEndpointContext.forEndpoint(hb, speed: XHCISpeed.high, ring: 0)
    t.check(hc?.maxBurst == 2 && hc?.maxESITPayload == 3 * 1024, "HS high-bandwidth interrupt")
    t.check(XHCIEndpointContext.forEndpoint(USBEndpointDescriptor(address: 0, attributes: 0, maxPacketSizeRaw: 64, interval: 0),
                                            speed: XHCISpeed.full, ring: 0) == nil, "control endpoint refused")

    var icc = XHCIInputControlContext()
    icc.addSlot(); icc.addEndpoint(dci: 1); icc.addEndpoint(dci: 3); icc.dropEndpoint(dci: 1); icc.dropEndpoint(dci: 4)
    icc.addEndpoint(dci: 40)
    t.check(icc.dwords[0] == 1 << 4 && icc.dwords[1] == 0b1011, "input control")
    for csz in [false, true] {
        let l = XHCIContextLayout(csz: csz)
        let s = csz ? 64 : 32
        t.check(l.inputSlotOffset == s && l.inputEndpointOffset(dci: 1) == 2 * s && l.deviceEndpointOffset(dci: 3) == 3 * s
                && l.inputContextBytes <= 4096, "layout \(s)")
    }
    t.check(XHCIContextLayout(hccparams1: 4).contextSize == 64, "CSZ bit")
    let f = FakeFrame(physical: 0x50_0000)
    defer { f.free() }
    for i in 0..<64 { f.base.storeBytes(of: 0xEE, toByteOffset: i, as: UInt8.self) }
    xhciWriteContext(slot.dwords, to: f.base, offset: 0, contextSize: 64)
    t.check(xhciReadContext(from: UnsafeRawPointer(f.base), offset: 0) == slot.dwords, "context write/read")
    t.check(f.base.load(fromByteOffset: 60, as: UInt32.self) == 0, "64-byte context tail zeroed")

    let ps = XHCIPortStatus(0x0002_0000 | 1 | 2 | (1 << 9) | (3 << 10) | (1 << 21))
    t.check(ps.connected && ps.enabled && ps.powered && ps.speed == XHCISpeed.high && ps.connectChange && ps.resetChange,
            "PORTSC decode")
    t.check(ps.writeClearChanges & 2 == 0 && ps.writeClearChanges & (1 << 17 | 1 << 21) == (1 << 17 | 1 << 21),
            "clear changes keeps PED clear")
    t.check(ps.writeReset & (1 << 4) != 0 && ps.writeReset & XHCIPortStatus.changeBits == 0 && ps.writeReset & (1 << 9) != 0,
            "reset write")
    t.check(XHCISpeed.name(XHCISpeed.superSpeed) == "super", "speed name")
}

// MARK: - BOT / SCSI

func usbTestBOT(_ t: Tests) {
    t.section("BOT")
    let cbw = USBBOTCommand(tag: 0x1234_5678, dataLength: 512, directionIn: true, lun: 0,
                            cdb: scsiRead10(lba: 0x0102_0304, blocks: 1))
    let b = cbw.encode() ?? []
    t.equal(b.count, 31, "CBW length")
    t.equal(Array(b.prefix(15)), [0x55, 0x53, 0x42, 0x43, 0x78, 0x56, 0x34, 0x12, 0, 2, 0, 0, 0x80, 0, 10], "CBW header")
    t.equal(Array(b[15..<25]), [0x28, 0, 1, 2, 3, 4, 0, 0, 1, 0], "READ(10) CDB")
    t.check(usbBOTDecodeCommand(b) == cbw, "CBW round trip")
    t.check(USBBOTCommand(tag: 1, dataLength: 0, directionIn: false, lun: 0, cdb: []).encode() == nil, "empty CDB")
    t.check(usbBOTDecodeCommand(Array(b.prefix(30))) == nil, "short CBW")
    t.equal(scsiWrite10(lba: 7, blocks: 0x0102), [0x2A, 0, 0, 0, 0, 7, 0, 1, 2, 0], "WRITE(10)")
    t.equal(scsiInquiry(), [0x12, 0, 0, 0, 36, 0], "INQUIRY")
    t.equal(scsiTestUnitReady(), [0, 0, 0, 0, 0, 0], "TEST UNIT READY")
    t.equal(scsiRequestSense(), [3, 0, 0, 0, 18, 0], "REQUEST SENSE")
    t.equal(scsiReadCapacity10().count, 10, "READ CAPACITY(10)")
    t.equal(scsiSynchronizeCache10(), [0x35, 0, 0, 0, 0, 0, 0, 0, 0, 0], "SYNCHRONIZE CACHE(10)")
    do throws(USBBOTError) {
        let s = try usbBOTDecodeStatus(usbBOTEncodeStatus(tag: 0x1234_5678, residue: 12, status: 0),
                                       expectedTag: 0x1234_5678, dataLength: 512)
        t.check(s.passed && s.residue == 12, "CSW passed")
        let f = try usbBOTDecodeStatus(usbBOTEncodeStatus(tag: 9, residue: 0, status: 1), expectedTag: 9, dataLength: 0)
        t.check(!f.passed, "CSW failed is returned")
    } catch { t.check(false, "CSW decodes") }
    func expectCSW(_ b: [UInt8], _ tag: UInt32, _ len: UInt32, _ e: USBBOTError, _ label: String) {
        do throws(USBBOTError) { _ = try usbBOTDecodeStatus(b, expectedTag: tag, dataLength: len); t.check(false, label) }
        catch { t.check(error == e, label) }
    }
    expectCSW(usbBOTEncodeStatus(tag: 1, residue: 0, status: 0), 2, 0, .tagMismatch, "tag mismatch")
    expectCSW(usbBOTEncodeStatus(tag: 1, residue: 0, status: 2), 1, 0, .phaseError, "phase error")
    expectCSW(usbBOTEncodeStatus(tag: 1, residue: 0, status: 3), 1, 0, .invalid, "bad status")
    expectCSW(usbBOTEncodeStatus(tag: 1, residue: 9, status: 0), 1, 8, .invalid, "residue too large")
    expectCSW(Array(usbBOTEncodeStatus(tag: 1, residue: 0, status: 0).prefix(12)), 1, 0, .badLength, "short CSW")
    var bad = usbBOTEncodeStatus(tag: 1, residue: 0, status: 0); bad[0] = 0
    expectCSW(bad, 1, 0, .badSignature, "bad signature")

    t.section("SCSI")
    var inq = [UInt8](repeating: 0, count: 36)
    inq[0] = 0; inq[1] = 0x80; inq[2] = 5
    for (i, c) in "QEMU    ".utf8.enumerated() { inq[8 + i] = c }
    for (i, c) in "QEMU HARDDISK   ".utf8.enumerated() { inq[16 + i] = c }
    for (i, c) in "2.5+".utf8.enumerated() { inq[32 + i] = c }
    inq[20] = 0x01
    do throws(SCSIError) {
        let i = try scsiParseInquiry(inq)
        t.check(i.deviceType == 0 && i.removable && i.version == 5, "inquiry header")
        t.equal(i.vendor, "QEMU", "vendor trimmed")
        t.equal(i.product, "QEMU?HARDDISK", "control byte replaced")
        t.equal(i.revision, "2.5+", "revision")
        let c = try scsiParseReadCapacity10([0, 0x01, 0xFF, 0xFF, 0, 0, 2, 0])
        t.check(c.blockCount == 0x2_0000 && c.blockSize == 512 && c.byteCount == 64 << 20, "capacity")
        var fixed = [UInt8](repeating: 0, count: 18)
        fixed[0] = 0x70; fixed[2] = 0x06; fixed[12] = 0x28
        t.check(try scsiParseSense(fixed) == SCSISense(key: SCSISenseKey.unitAttention, asc: 0x28, ascq: 0), "fixed sense")
        t.check(try scsiParseSense([0x72, 0x02, 0x3A, 0x00]) == SCSISense(key: 2, asc: 0x3A, ascq: 0), "descriptor sense")
        t.check(try scsiParseSense([0xF0, 0, 5]) == SCSISense(key: 5, asc: 0, ascq: 0), "short fixed sense")
    } catch { t.check(false, "SCSI parses") }
    do throws(SCSIError) { _ = try scsiParseReadCapacity10([0, 0, 0, 0, 0, 0, 0, 0]); t.check(false, "block size 0") }
    catch { t.check(error == .badFormat, "block size 0") }
    do throws(SCSIError) { _ = try scsiParseSense([0x10]); t.check(false, "bad sense format") }
    catch { t.check(error == .badFormat, "bad sense format") }
    do throws(SCSIError) { _ = try scsiParseInquiry([0, 0]); t.check(false, "short inquiry") }
    catch { t.check(error == .truncated, "short inquiry") }
}

// MARK: - Hubs

func usbTestHub(_ t: Tests) {
    t.section("hub")
    // QEMU-style USB 2 hub, 8 ports: per-port power, 2 removable-mask bytes + 2 power-mask bytes.
    let h2: [UInt8] = [11, 0x29, 8, 0x09, 0x00, 50, 0, 0x04, 0x00, 0xFF, 0xFF]
    do throws(USBHubError) {
        let d = try usbHubParseDescriptor(h2)
        t.check(!d.superSpeed && d.numberOfPorts == 8 && d.perPortPower && d.powerOnToGoodMs == 100, "USB2 hub")
        t.check(!d.isRemovable(port: 2) && d.isRemovable(port: 1) && d.ttThinkTime == 0 && d.ttThinkTimeBits == 8, "removable")
        let ss = try usbHubParseDescriptor([12, 0x2A, 4, 0x01, 0x00, 10, 0, 4, 0x20, 0x00, 0x02, 0x00])
        t.check(ss.superSpeed && ss.numberOfPorts == 4 && ss.hubDelay == 0x20 && ss.headerDecodeLatency == 4
                && !ss.isRemovable(port: 1), "SS hub")
    } catch { t.check(false, "hub descriptors parse") }
    func expectHub(_ b: [UInt8], _ e: USBHubError, _ label: String) {
        do throws(USBHubError) { _ = try usbHubParseDescriptor(b); t.check(false, label) }
        catch { t.check(error == e, label) }
    }
    expectHub([9, 0x29, 8, 0, 0], .truncated, "hub truncated")
    expectHub([7, 0x29, 8, 0, 0, 0, 0], .badLength, "hub missing removable bytes")
    expectHub([9, 0x29, 40, 0, 0, 0, 0, 0, 0], .tooManyPorts, "hub too many ports")
    expectHub([9, 0x22, 4, 0, 0, 0, 0, 0, 0], .badType, "hub bad type")
    expectHub([12, 0x2A, 16, 0, 0, 0, 0, 0, 0, 0, 0, 0], .tooManyPorts, "SS hub ports")

    let p2 = USBHubPortStatus([0x03, 0x05, 0x11, 0x00], superSpeed: false)
    t.check(p2?.connected == true && p2?.enabled == true && p2?.powered == true && p2?.speed == XHCISpeed.high, "USB2 port")
    t.check(p2?.changeFeaturesToClear == [USBHubFeature.cPortConnection, USBHubFeature.cPortReset], "USB2 changes")
    t.check(USBHubPortStatus(status: 0x0301, change: 0, superSpeed: false).speed == XHCISpeed.low, "low speed")
    t.check(USBHubPortStatus(status: 0x0101, change: 0, superSpeed: false).speed == XHCISpeed.full, "full speed")
    let p3 = USBHubPortStatus(status: 0x0203 | (5 << 5), change: 0x61, superSpeed: true)
    t.check(p3.powered && p3.linkState == 5 && p3.speed == XHCISpeed.superSpeed, "SS port")
    t.check(p3.changeFeaturesToClear == [USBHubFeature.cPortConnection, USBHubFeature.cBHPortReset,
                                         USBHubFeature.cPortLinkState], "SS changes")
    t.check(USBHubPortStatus([1, 2, 3], superSpeed: false) == nil, "short port status")

    var route: UInt32 = 0
    var ports: [UInt8] = []
    for depth in 0..<5 {
        guard let r = usbHubRouteString(hubRoute: route, hubDepth: depth, port: depth + 2) else {
            t.check(false, "route depth \(depth)"); break
        }
        route = r; ports.append(UInt8(depth + 2))
    }
    t.check(route == 0x65432, "route string nibbles")
    t.equal(usbHubRouteDepth(route), 5, "route depth")
    t.equal(usbHubRoutePorts(route), ports, "route ports")
    t.check(usbHubRouteString(hubRoute: route, hubDepth: 5, port: 1) == nil, "depth limit")
    t.check(usbHubRouteString(hubRoute: 0, hubDepth: 0, port: 16) == nil, "port too large")
    t.check(usbHubRouteString(hubRoute: 0, hubDepth: 0, port: 0) == nil, "port 0")
    t.check(usbHubRouteString(hubRoute: 0x3, hubDepth: 0, port: 1) == nil, "tier already used")
}

// MARK: - Fuzz

func usbTestFuzz(_ t: Tests) {
    t.section("fuzz")
    let configs = ["tablet_config.bin", "mouse_config.bin", "kbd_config.bin"].map { usbFixture(t, $0) }
    let devices = ["tablet_device.bin", "kbd_device.bin"].map { usbFixture(t, $0) }
    let reports = ["tablet_report.bin", "mouse_report.bin", "kbd_report.bin"].map { usbFixture(t, $0) }
    t.fuzz("configuration walker", seeds: configs, iterations: 20_000) { b in
        do throws(USBDescError) {
            let c = try usbDescParseConfiguration(b)
            for i in c.interfaces { for e in i.endpoints {
                _ = XHCIEndpointContext.forEndpoint(e.descriptor, companion: e.companion, speed: XHCISpeed.high, ring: 0)
            } }
        } catch { _ = error }
    }
    t.fuzz("device / string / hid descriptors", seeds: devices + [usbDescEncodeString("QEMU"), [4, 3, 9, 4],
                                                               [9, 0x21, 1, 0, 0, 1, 0x22, 74, 0]],
           iterations: 10_000) { b in
        _ = try? usbDescParseDevice(b)
        _ = try? usbDescParseDevicePrefix(b)
        _ = try? usbDescParseString(b)
        _ = try? usbDescParseLanguages(b)
        _ = try? usbDescParseHID(b)
        _ = try? usbDescParseEndpoint(b)
        _ = try? usbDescParseSSCompanion(b)
    }
    t.fuzz("HID report parser", seeds: reports, iterations: 30_000) { b in
        do throws(HIDReportError) {
            let d = try hidReportParse(b)
            _ = hidLooksLikeBootKeyboard(d)
            if let s = hidPointerSummary(d) {
                _ = hidPointerExtract(s, [1, 2, 3, 4, 5, 6, 7, 8])
                _ = hidPointerExtract(s, [])
            }
            for f in d.fields { _ = f.usage(at: f.count - 1) }
        } catch { _ = error }
    }
    // The extractor over random reports with each fixture's summary.
    var summaries: [HIDPointerSummary] = [hidBootMouseSummary()]
    for r in reports { if let d = try? hidReportParse(r), let s = hidPointerSummary(d) { summaries.append(s) } }
    t.fuzz("report extractor", seeds: [[0x05, 0xFF, 0x3F, 0x00, 0x40, 0xFE], [1, 2, 3], [2, 0x11, 0xFD]],
           iterations: 10_000) { b in
        for s in summaries { _ = hidPointerExtract(s, b) }
        _ = hidBootMouseExtract(b)
        var k = HIDBootKeyboard(); _ = k.apply(b); _ = k.apply(b.reversed())
    }
    t.fuzz("hub descriptor / port status", seeds: [[11, 0x29, 8, 0x09, 0, 50, 0, 4, 0, 0xFF, 0xFF],
                                                   [12, 0x2A, 4, 1, 0, 10, 0, 4, 0x20, 0, 2, 0]],
           iterations: 10_000) { b in
        _ = try? usbHubParseDescriptor(b)
        _ = USBHubPortStatus(b, superSpeed: true)?.changeFeaturesToClear
        _ = USBHubPortStatus(b, superSpeed: false)?.speed
    }
    var inq = [UInt8](repeating: 0x41, count: 36); inq[0] = 0
    t.fuzz("CSW / SCSI", seeds: [usbBOTEncodeStatus(tag: 1, residue: 0, status: 0), inq,
                                 [0, 1, 0xFF, 0xFF, 0, 0, 2, 0], [0x70, 0, 6, 0, 0, 0, 0, 10, 0, 0, 0, 0, 0x28, 0]],
           iterations: 10_000) { b in
        _ = try? usbBOTDecodeStatus(b, expectedTag: 1, dataLength: 512)
        _ = usbBOTDecodeCommand(b)
        _ = try? scsiParseInquiry(b)
        _ = try? scsiParseReadCapacity10(b)
        _ = try? scsiParseSense(b)
    }
    t.fuzz("event decoding", seeds: [XHCITRB.transferEvent(trb: 0x1000, residual: 3, code: 13, slot: 1, endpoint: 3).bytes,
                                     XHCITRB.commandCompletionEvent(command: 0x2000, code: 1, slot: 2).bytes,
                                     XHCITRB.portStatusChangeEvent(port: 3).bytes],
           iterations: 10_000) { b in
        guard b.count >= 16 else { return }
        let trb = XHCITRB(usbLE32(b, 0), usbLE32(b, 4), usbLE32(b, 8), usbLE32(b, 12))
        switch xhciDecodeEvent(trb) {
        case .transfer(let e): _ = e.error.map(usbErrorName)
        case .commandCompletion(let e): _ = e.error
        default: break
        }
    }
}
