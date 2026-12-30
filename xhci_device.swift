// USB2 (USB_ROADMAP.md): root-port reset and device enumeration, control
// transfers on EP0, and `lsusb`.
//
// Each connected root port at boot: reset it (a USB 2 port needs Port
// Reset; a USB 3 port trains to Enabled by itself), read the speed, Enable
// Slot, Address Device with an input context (slot context: route string
// 0, the root port, the speed; EP0: control, max packet for the speed),
// the output device context in the DCBAA. Then, on EP0: the device
// descriptor's first 8 bytes (the real bMaxPacketSize0, Evaluate Context
// if it differs), the whole device descriptor, the configuration (header,
// then wTotalLength), string descriptors (languages, manufacturer, product,
// serial), each HID interface's report descriptor, and SET_CONFIGURATION.
// Everything the device sends is parsed by lib/usb as hostile input: a
// malformed descriptor or a failed request leaves the device unconfigured
// and logged (`lsusb` says why), never trapped.
//
// Control transfers are synchronous (`XHCIController.controlTransfer`):
// the TD goes on the device's EP0 ring, and the caller drains the event
// ring until its last TRB completes (bounded). A stall halts EP0: Reset
// Endpoint, then Set TR Dequeue Pointer past the abandoned TD; a timeout
// stops the endpoint first. Like commands they run on CPU 0 only.
//
// Memory per device: four 4 KiB frames (output context, input context,
// EP0 ring, a buffer for control data), allocated at enumeration.

/// Every enumeration gets a new id: slots are reused, so what outlives a
/// device (a USB disk, a hub's child) names it by slot *and* id, never by
/// reference.
var usbNextDeviceID = 0

/// Where a device hangs (USB8): a root port, or a port of a hub.
struct USBAttachPoint {
    /// The root port the path starts at.
    var rootPort: Int
    var speed: UInt8
    /// Hub tiers below the root (route string, 4 bits per tier); 0 on a root port.
    var route: UInt32 = 0
    /// The hub it hangs from (0 = a root port), that hub's id and port.
    var parentSlot: UInt8 = 0
    var parentID = 0
    var hubPort = 0
    /// A low- or full-speed device behind a high-speed hub: that hub's
    /// slot and port (its transaction translator) and whether it is multi-TT.
    var ttHubSlot: UInt8 = 0
    var ttPort: UInt8 = 0
    var multiTT = false

    /// "5" for root port 5, "5.1.3" for port 3 of a hub on port 1 of a hub on root port 5.
    var location: String {
        var s = "\(rootPort)"
        for p in usbHubRoutePorts(route) { s += ".\(p)" }
        return s
    }
}

/// One enumerated device: on a root port, or behind a hub (USB8).
final class USBDevice {
    let slot: UInt8
    /// The root port (for a device behind hubs: the root port of the path).
    let port: Int
    /// Unique per enumeration (usbNextDeviceID).
    let id: Int
    /// Where it hangs: route, parent hub, TT (USB8).
    let attach: USBAttachPoint
    /// XHCISpeed (PORTSC speed ID).
    let speed: UInt8
    let outputPhys: UInt
    let inputPhys: UInt
    let ep0Phys: UInt
    /// Control transfer data (up to one frame).
    let bufferPhys: UInt
    var ep0: XHCIProducerRing
    var maxPacket0: Int

    /// The raw descriptors as read (`lsusb -x`; lib/usb fixtures).
    var deviceBytes: [UInt8] = []
    var configBytes: [UInt8] = []
    var descriptor = USBDeviceDescriptor()
    var configuration: USBConfiguration? = nil
    var manufacturer = ""
    var product = ""
    var serial = ""
    /// HID report descriptors by interface number.
    var reportDescriptors: [(interface: UInt8, bytes: [UInt8])] = []
    /// SET_CONFIGURATION done.
    var configured = false
    /// Why the device is not configured (empty when it is).
    var problem = ""
    /// False once its port reports a disconnect (USB6 frees it).
    var connected = true
    /// Disabled after repeated errors (USB3): Disable Slot done, events ignored.
    var disabled = false
    /// Disable Slot has completed for it (USB6).
    var slotDisabled = false
    /// USB6: its frames are freed and its endpoints dropped (a disabled
    /// device kept for `lsusb`, or one being removed). Nothing may touch
    /// its rings, contexts or buffers.
    var released = false
    /// Interrupt IN endpoints (USB3), and the same by DCI (32 entries once
    /// configured) for the event path.
    var interruptEndpoints: [USBInterruptEndpoint] = []
    var endpointByDCI: [USBInterruptEndpoint?] = []
    /// USB8: bulk endpoints (mass storage), configured with the interrupt ones.
    var bulkEndpoints: [USBBulkEndpoint] = []
    /// USB8 class drivers holding state beyond the endpoints.
    var storage: USBStorage? = nil
    var hub: USBHub? = nil
    /// DMA frames a class driver allocated (freed with the device).
    var classFrames: [(phys: UInt, count: Int)] = []

    init(slot: UInt8, attach: USBAttachPoint, output: UInt, input: UInt, ep0Phys: UInt, buffer: UInt,
         ep0: XHCIProducerRing, maxPacket0: Int) {
        usbNextDeviceID += 1
        id = usbNextDeviceID
        self.slot = slot; self.attach = attach; port = attach.rootPort; speed = attach.speed
        outputPhys = output; inputPhys = input; self.ep0Phys = ep0Phys; bufferPhys = buffer
        self.ep0 = ep0; self.maxPacket0 = maxPacket0
    }

    /// Root port and hub ports: "5", "5.2".
    var location: String { attach.location }
    var parentSlot: UInt8 { attach.parentSlot }
    /// Its frames: the four of every device, each endpoint's, the class drivers'.
    var frameCount: Int {
        released ? 0 : 4 + 2 * interruptEndpoints.count + bulkEndpoints.count + classFrames.reduce(0) { $0 + $1.count }
    }

    var name: String { product.isEmpty ? "device \(hexDigits(UInt64(descriptor.vendorID), 4)):\(hexDigits(UInt64(descriptor.productID), 4))" : product }
}

/// The largest control transfer data stage: one frame.
let usbControlBufferBytes = 4096

func usbDescErrorName(_ e: USBDescError) -> String {
    switch e {
    case .truncated: return "truncated"
    case .badLength: return "bad bLength"
    case .badType: return "wrong descriptor type"
    case .badTotalLength: return "bad wTotalLength"
    case .tooMany: return "too many interfaces or endpoints"
    }
}

func usbSpeedName(_ s: UInt8) -> String {
    switch s {
    case XHCISpeed.low: return "low-speed"
    case XHCISpeed.full: return "full-speed"
    case XHCISpeed.high: return "high-speed"
    case XHCISpeed.superSpeed: return "super-speed"
    case XHCISpeed.superSpeedPlus: return "super-speed+"
    default: return "speed \(s)"
    }
}

func usbClassName(_ c: UInt8) -> String {
    switch c {
    case 0: return "per-interface"
    case 1: return "audio"
    case 2: return "communications"
    case USBClass.hid: return "HID"
    case 6: return "image"
    case 7: return "printer"
    case USBClass.massStorage: return "mass storage"
    case USBClass.hub: return "hub"
    case 0x0A: return "CDC data"
    case 0x0E: return "video"
    case 0xE0: return "wireless"
    case 0xEF: return "miscellaneous"
    case USBClass.vendor: return "vendor"
    default: return "class \(hexDigits(UInt64(c), 2))"
    }
}

/// Where a synchronous control transfer stands (one at a time, CPU 0).
struct USBControlWait {
    var slot: UInt8 = 0
    var dataTRB: UInt64 = 0
    var lastTRB: UInt64 = 0
    var done = false
    var code: UInt8 = 0
    /// Bytes the Data Stage did not transfer (short IN).
    var residual: UInt32 = 0
}

extension XHCIController {
    // MARK: Control transfers

    /// One control transfer on `dev`'s EP0, synchronously: Setup, Data (IN
    /// into the device's buffer, or OUT from `data`: as immediate data when
    /// it is 8 bytes or less), Status. Returns the bytes an IN data stage
    /// delivered (possibly fewer than asked: a short packet is not an
    /// error), empty otherwise. Throws the completion code as a USBError,
    /// `.timeout` after `ticksAllowed`, `.badDevice` for a request the
    /// buffer can't hold or a disconnected device. EP0 is recovered (Reset
    /// Endpoint / Stop Endpoint, Set TR Dequeue Pointer) before throwing.
    func controlTransfer(_ dev: USBDevice, _ setup: USBSetupPacket, data: [UInt8] = [],
                         ticksAllowed: UInt64 = timerHz) throws(USBError) -> [UInt8] {
        let length = Int(setup.length)
        guard running, dev.connected, !dev.released, length <= usbControlBufferBytes,
              setup.isIn || data.count == length else { throw .badDevice }
        let tt = XHCITRB.transferType(for: setup)
        var trbs = [XHCITRB.setupStage(setup, transfer: tt)]
        if length > 0 {
            if setup.isIn {
                trbs.append(XHCITRB.dataStage(buffer: UInt64(dev.bufferPhys), length: length, directionIn: true, isp: true))
            } else if length <= 8 {
                var imm: UInt64 = 0
                for (i, b) in data.enumerated() { imm |= UInt64(b) << UInt64(8 * i) }
                var t = XHCITRB.dataStage(buffer: imm, length: length, directionIn: false)
                t.d3 |= XHCITRBFlag.idt
                trbs.append(t)
            } else {
                let buf = pmm.identity(dev.bufferPhys)
                for (i, b) in data.enumerated() { buf.storeBytes(of: b, toByteOffset: i, as: UInt8.self) }
                trbs.append(XHCITRB.dataStage(buffer: UInt64(dev.bufferPhys), length: length, directionIn: false))
            }
        }
        trbs.append(XHCITRB.statusStage(directionIn: !(length > 0 && setup.isIn)))
        guard let td = dev.ep0.enqueueTD(trbs) else { throw .resource }
        control = USBControlWait()
        control.slot = dev.slot
        // The Data Stage follows the Setup Stage, past the Link TRB if the
        // Setup Stage took the ring's last usable slot.
        if length > 0, let first = dev.ep0.memory.index(ofPhysical: td.first) {
            control.dataTRB = dev.ep0.memory.physicalAddress(of: (first + 1) % dev.ep0.capacity)
        }
        control.lastTRB = td.last
        ringDoorbell(Int(dev.slot), 1)
        var gone = false
        let finished = wait("control transfer slot \(dev.slot) request \(hexDigits(UInt64(setup.request), 2))",
                            ticksAllowed: ticksAllowed) {
            drainEvents()
            if control.done { return true }
            // USB6: unplugged while waiting (QEMU then completes nothing):
            // give up now rather than at the timeout. The slot is disabled
            // by the teardown that follows.
            if !rootPortConnected(dev.port) { gone = true; return true }
            return false
        }
        let result = control
        control = USBControlWait()
        if gone && !result.done {
            dev.connected = false
            throw .badDevice
        }
        guard finished else {
            recoverEndpoint(dev, dci: 1, halted: false)
            throw .timeout
        }
        if let e = xhciCompletionError(result.code), e != .shortPacket {
            recoverEndpoint(dev, dci: 1, halted: usbErrorHaltsEndpoint(e))
            throw e
        }
        guard length > 0 && setup.isIn else { return [] }
        let got = max(0, length - Int(min(result.residual, UInt32(length))))
        let buf = UnsafeRawPointer(pmm.identity(dev.bufferPhys))
        var out = [UInt8](repeating: 0, count: got)
        for i in 0..<got { out[i] = buf.load(fromByteOffset: i, as: UInt8.self) }
        return out
    }

    /// A Transfer Event for EP0's synchronous transfer: free the ring up
    /// to it; the Data Stage's (short packet) records the residual, the
    /// last TRB's or any error ends the wait. False if it isn't for it.
    func handleControlEvent(_ x: XHCITransferEvent) -> Bool {
        guard x.endpoint == 1, x.slot != 0, x.slot == control.slot, let dev = device(x.slot), !dev.released else { return false }
        guard dev.ep0.complete(trbPhysical: x.trbPointer) else { return false }
        if x.trbPointer == control.dataTRB { control.residual = x.residual }
        let err = xhciCompletionError(x.code)
        if x.trbPointer == control.lastTRB || (err != nil && err != .shortPacket) {
            control.done = true
            control.code = x.code
        }
        return true
    }

    /// After an error or timeout: Reset Endpoint (when halted) or Stop
    /// Endpoint (when running), then Set TR Dequeue Pointer past every
    /// TRB the endpoint had queued, so it restarts clean.
    func recoverEndpoint(_ dev: USBDevice, dci: UInt8, halted: Bool) {
        do throws(USBError) {
            if halted {
                _ = try runCommand(XHCITRB.resetEndpoint(slot: dev.slot, endpoint: dci), "Reset Endpoint")
            } else {
                _ = try runCommand(XHCITRB.stopEndpoint(slot: dev.slot, endpoint: dci), "Stop Endpoint")
            }
        } catch {
            // Context State Error: already stopped or halted; the dequeue
            // pointer can still be moved.
            if error != .contextState { xhciLogEvent("slot \(dev.slot) ep \(dci): recovery failed (\(usbErrorName(error)))"); return }
        }
        let (ptr, cyc) = abandonRing(dev, dci: dci)
        do throws(USBError) {
            _ = try runCommand(XHCITRB.setTRDequeuePointer(slot: dev.slot, endpoint: dci, pointer: ptr, cycle: cyc),
                               "Set TR Dequeue Pointer")
            xhciLogEvent("slot \(dev.slot) ep \(dci): \(halted ? "reset" : "stopped"), ring restarted")
        } catch {
            xhciLogEvent("slot \(dev.slot) ep \(dci): Set TR Dequeue Pointer failed (\(usbErrorName(error)))")
        }
    }

    /// Drops an endpoint's queued TRBs: EP0's ring, an interrupt or a bulk endpoint's.
    func abandonRing(_ dev: USBDevice, dci: UInt8) -> (pointer: UInt64, cycle: Bool) {
        if dci != 1, Int(dci) < dev.endpointByDCI.count, let ep = dev.endpointByDCI[Int(dci)] { return ep.ring.abandon() }
        if dci != 1, let b = dev.bulkEndpoints.first(where: { $0.dci == dci }) { return b.ring.abandon() }
        return dev.ep0.abandon()
    }

    // MARK: Enumeration

    func device(_ slot: UInt8) -> USBDevice? {
        Int(slot) < devices.count ? devices[Int(slot)] : nil
    }

    /// Every root port with a device at boot (and after a controller
    /// reset). Every port's change bits are cleared first: QEMU leaves CSC
    /// set after a reset, and a change bit already set raises no Port
    /// Status Change event, so a later unplug or plug would go unseen.
    func enumeratePorts() {
        guard running, maxPorts > 0 else { return }
        for port in 1...maxPorts {
            let ps = XHCIPortStatus(portSC(port))
            if ps.raw & XHCIPortStatus.changeBits != 0 { setPortSC(port, ps.writeClearChanges) }
        }
        for port in 1...maxPorts where portSC(port) & XHCIPort.connected != 0 {
            enumerate(port: port)
        }
        // The port changes these resets raised are handled; a port whose
        // connection changed meanwhile (CSC set again) stays pending.
        var keep: UInt64 = 0
        for port in 1...min(maxPorts, 63) where portChangesPending & (1 << UInt64(port)) != 0 {
            if XHCIPortStatus(portSC(port)).connectChange { keep |= 1 << UInt64(port) }
        }
        portChangesPending = keep
    }

    /// Reset a root port and wait for it to be enabled. USB 2: Port Reset,
    /// then Port Reset Change (the Port Status Change event; PORTSC is
    /// polled while draining). USB 3: the link trains by itself, so an
    /// enabled port is used as is (a warm reset is USB6 work).
    func resetPort(_ port: Int) -> Bool {
        let usb3 = (protocolOf(port)?.major ?? 2) >= 3
        var ps = XHCIPortStatus(portSC(port))
        if !(usb3 && ps.enabled) {
            setPortSC(port, ps.writeReset)
            let done = wait("port \(port) reset", ticksAllowed: timerHz / 2 + 2) {
                drainEvents()
                let v = XHCIPortStatus(portSC(port))
                return (v.resetChange && !v.reset) || !v.connected // USB6: unplugged meanwhile
            }
            if !done { return false }
        }
        ps = XHCIPortStatus(portSC(port))
        // The reset's change bits, but not CSC: one set now is a new
        // unplug or plug during the reset, for servicePortChanges (USB6).
        setPortSC(port, ps.writeClearChanges & ~(1 << 17))
        // Reset recovery (USB 2.0 7.1.7.3: 10 ms) before the first request.
        let start = ticks
        _ = wait("port \(port) reset recovery", ticksAllowed: timerHz) { ticks &- start >= timerHz / 50 + 1 }
        guard ps.connected, ps.enabled else {
            xhciLogEvent("port \(port): not enabled after reset (portsc 0x\(hexDigits(UInt64(ps.raw), 8)))")
            return false
        }
        return true
    }

    /// Reset, address and configure the device on root port `port`.
    func enumerate(port: Int) {
        guard resetPort(port) else { return }
        enumerateDevice(USBAttachPoint(rootPort: port, speed: XHCIPortStatus(portSC(port)).speed))
    }

    /// Address and configure the device at `at`, whose port (root or hub)
    /// has just been reset and enabled: Enable Slot, Address Device,
    /// descriptors, configuration, class drivers. Returns the device (also
    /// in `devices`), or nil if it never got a slot.
    @discardableResult
    func enumerateDevice(_ at: USBAttachPoint) -> USBDevice? {
        let port = at.rootPort
        let slot: UInt8
        do throws(USBError) {
            slot = try runCommand(XHCITRB.enableSlot(slotType: protocolOf(port)?.slotType ?? 0), "Enable Slot").slot
        } catch {
            xhciLogEvent("port \(at.location): Enable Slot failed (\(usbErrorName(error)))")
            return nil
        }
        // A disabled device's record (frames already freed) gives way.
        guard slot >= 1, Int(slot) <= slotsEnabled, Int(slot) < devices.count,
              devices[Int(slot)] == nil || devices[Int(slot)]!.released else {
            xhciLogEvent("port \(at.location): Enable Slot gave unusable slot \(slot)")
            return nil
        }
        retiredSlots[Int(slot)] = false
        devices[Int(slot)] = nil
        guard let dev = addressDevice(at, slot: slot) else {
            _ = try? runCommand(XHCITRB.disableSlot(slot: slot), "Disable Slot")
            retiredSlots[Int(slot)] = true
            return nil
        }
        devices[Int(slot)] = dev
        xhciLogEvent("port \(at.location): slot \(slot) addressed, \(usbSpeedName(at.speed)), "
            + "address \(XHCISlotContext(dwords: xhciReadContext(from: pmm.identity(dev.outputPhys), offset: 0)).deviceAddress)"
            + (at.ttHubSlot != 0 ? ", TT hub slot \(at.ttHubSlot) port \(at.ttPort)" : ""))
        do throws(USBError) {
            try readDescriptors(dev)
            try configure(dev)
        } catch {
            if dev.problem.isEmpty { dev.problem = usbErrorName(error) }
        }
        if dev.problem.isEmpty {
            xhciLogEvent("slot \(slot): \(hexDigits(UInt64(dev.descriptor.vendorID), 4)):\(hexDigits(UInt64(dev.descriptor.productID), 4)) "
                + "'\(dev.product)' configured")
        } else {
            xhciLogEvent("slot \(slot): left unconfigured: \(dev.problem)")
        }
        return dev
    }

    /// Frames, the input context (slot context: route string, root port,
    /// speed, TT; EP0), DCBAA entry, Address Device. nil (logged, frames
    /// freed) on failure.
    func addressDevice(_ at: USBAttachPoint, slot: UInt8) -> USBDevice? {
        let port = at.rootPort, speed = at.speed
        var frames: [UInt] = []
        for what in ["device context", "input context", "EP0 ring", "control buffer"] {
            guard let f = dmaFrames(1, what) else {
                for g in frames { pmm.free(g, count: 1) }
                return nil
            }
            frames.append(f)
        }
        guard let mem = XHCIRingMemory(base: pmm.identity(frames[2]), physical: UInt64(frames[2])) else {
            for g in frames { pmm.free(g, count: 1) }
            return nil
        }
        let mps = xhciDefaultMaxPacket0(speed: speed)
        let dev = USBDevice(slot: slot, attach: at, output: frames[0], input: frames[1], ep0Phys: frames[2],
                            buffer: frames[3], ep0: XHCIProducerRing(memory: mem), maxPacket0: mps)
        let layout = XHCIContextLayout(hccparams1: hccParams1)
        let input = pmm.identity(dev.inputPhys)
        var icc = XHCIInputControlContext()
        icc.addSlot()
        icc.addEndpoint(dci: 1)
        xhciWriteContext(icc.dwords, to: input, offset: layout.inputControlOffset, contextSize: layout.contextSize)
        var sc = XHCISlotContext()
        sc.speed = speed
        sc.routeString = at.route
        sc.rootHubPort = UInt8(port)
        sc.contextEntries = 1
        sc.ttHubSlot = at.ttHubSlot
        sc.ttPort = at.ttPort
        sc.multiTT = at.multiTT
        xhciWriteContext(sc.dwords, to: input, offset: layout.inputSlotOffset, contextSize: layout.contextSize)
        let ep0 = XHCIEndpointContext.control(maxPacketSize: mps, ring: dev.ep0.dequeuePointerForHardware & ~1,
                                              cycle: dev.ep0.dequeuePointerForHardware & 1 != 0)
        xhciWriteContext(ep0.dwords, to: input, offset: layout.inputEndpointOffset(dci: 1), contextSize: layout.contextSize)
        pmm.identity(dcbaaPhys).assumingMemoryBound(to: UInt64.self)[Int(slot)] = UInt64(dev.outputPhys)
        Machine.dmaFence()
        do throws(USBError) {
            _ = try runCommand(XHCITRB.addressDevice(slot: slot, inputContext: UInt64(dev.inputPhys)), "Address Device")
        } catch {
            xhciLogEvent("port \(at.location): Address Device failed (\(usbErrorName(error)))")
            pmm.identity(dcbaaPhys).assumingMemoryBound(to: UInt64.self)[Int(slot)] = 0
            for g in frames { pmm.free(g, count: 1) }
            return nil
        }
        return dev
    }

    /// GET_DESCRIPTOR: device (8 bytes, then 18), configuration (9, then
    /// wTotalLength), strings, HID report descriptors. A parse error sets
    /// `problem` and throws `.badDevice`.
    func readDescriptors(_ dev: USBDevice) throws(USBError) {
        let first8 = try controlTransfer(dev, usbReqGetDescriptor(type: USBDescType.device, length: 8))
        let raw0: UInt8
        do throws(USBDescError) { raw0 = try usbDescParseDevicePrefix(first8) } catch {
            dev.problem = "device descriptor prefix: \(usbDescErrorName(error))"
            throw .badDevice
        }
        let mps = usbEP0MaxPacket(descriptorValue: raw0, speed: dev.speed)
        if mps != dev.maxPacket0 { try evaluateMaxPacket0(dev, mps) }

        dev.deviceBytes = try controlTransfer(dev, usbReqGetDescriptor(type: USBDescType.device, length: 18))
        do throws(USBDescError) { dev.descriptor = try usbDescParseDevice(dev.deviceBytes) } catch {
            dev.problem = "device descriptor: \(usbDescErrorName(error))"
            throw .badDevice
        }
        guard dev.descriptor.numConfigurations >= 1 else { dev.problem = "no configurations"; throw .badDevice }

        let header = try controlTransfer(dev, usbReqGetDescriptor(type: USBDescType.configuration, length: 9))
        let total: Int
        do throws(USBDescError) { total = Int(try usbDescParseConfigHeader(header).totalLength) } catch {
            dev.problem = "configuration header: \(usbDescErrorName(error))"
            throw .badDevice
        }
        guard total <= usbControlBufferBytes else { dev.problem = "configuration of \(total) bytes"; throw .badDevice }
        dev.configBytes = try controlTransfer(dev, usbReqGetDescriptor(type: USBDescType.configuration, length: UInt16(total)))
        do throws(USBDescError) { dev.configuration = try usbDescParseConfiguration(dev.configBytes) } catch {
            dev.problem = "configuration: \(usbDescErrorName(error))"
            throw .badDevice
        }

        // Strings are optional: a device that stalls them still works.
        if dev.descriptor.manufacturerIndex != 0 || dev.descriptor.productIndex != 0 || dev.descriptor.serialIndex != 0,
           let langs = try? controlTransfer(dev, usbReqGetDescriptor(type: USBDescType.string, length: 255)),
           let ids = try? usbDescParseLanguages(langs), let lang = ids.first {
            dev.manufacturer = readString(dev, dev.descriptor.manufacturerIndex, lang)
            dev.product = readString(dev, dev.descriptor.productIndex, lang)
            dev.serial = readString(dev, dev.descriptor.serialIndex, lang)
        }

        for i in dev.configuration?.defaultInterfaces ?? [] {
            guard let hid = i.hid, hid.reportDescriptorLength > 0 else { continue }
            guard Int(hid.reportDescriptorLength) <= usbControlBufferBytes else {
                xhciLogEvent("slot \(dev.slot) interface \(i.descriptor.interfaceNumber): report descriptor of \(hid.reportDescriptorLength) bytes skipped")
                continue
            }
            do throws(USBError) {
                let r = try controlTransfer(dev, usbReqGetHIDReportDescriptor(interface: i.descriptor.interfaceNumber,
                                                                              length: hid.reportDescriptorLength))
                dev.reportDescriptors.append((interface: i.descriptor.interfaceNumber, bytes: r))
            } catch {
                xhciLogEvent("slot \(dev.slot) interface \(i.descriptor.interfaceNumber): report descriptor: \(usbErrorName(error))")
            }
        }
    }

    func readString(_ dev: USBDevice, _ index: UInt8, _ lang: UInt16) -> String {
        guard index != 0,
              let b = try? controlTransfer(dev, usbReqGetDescriptor(type: USBDescType.string, index: index, language: lang, length: 255)),
              let s = try? usbDescParseString(b) else { return "" }
        return s
    }

    /// Evaluate Context with EP0's real max packet size.
    func evaluateMaxPacket0(_ dev: USBDevice, _ mps: Int) throws(USBError) {
        let layout = XHCIContextLayout(hccparams1: hccParams1)
        let input = pmm.identity(dev.inputPhys)
        var icc = XHCIInputControlContext()
        icc.addEndpoint(dci: 1)
        xhciWriteContext(icc.dwords, to: input, offset: layout.inputControlOffset, contextSize: layout.contextSize)
        var ep0 = XHCIEndpointContext(dwords: xhciReadContext(from: input, offset: layout.inputEndpointOffset(dci: 1)))
        ep0.maxPacketSize = UInt16(mps)
        xhciWriteContext(ep0.dwords, to: input, offset: layout.inputEndpointOffset(dci: 1), contextSize: layout.contextSize)
        Machine.dmaFence()
        _ = try runCommand(XHCITRB.evaluateContext(slot: dev.slot, inputContext: UInt64(dev.inputPhys)), "Evaluate Context")
        xhciLogEvent("slot \(dev.slot): EP0 max packet \(dev.maxPacket0) -> \(mps)")
        dev.maxPacket0 = mps
    }

    /// The first configuration: Configure Endpoint for its interrupt IN
    /// endpoints (USB3) and mass storage bulk endpoints (USB8), SET_CONFIGURATION, the class drivers, then the
    /// endpoints armed.
    func configure(_ dev: USBDevice) throws(USBError) {
        guard let cfg = dev.configuration else { throw .badDevice }
        try configureEndpoints(dev)
        _ = try controlTransfer(dev, usbReqSetConfiguration(cfg.descriptor.configurationValue))
        dev.configured = true
        usbAttachClassDrivers(self, dev)
        armInterruptEndpoints(dev)
    }
}

// MARK: lsusb

func usbHex(_ b: [UInt8]) -> [String] {
    var out: [String] = []
    var i = 0
    while i < b.count {
        var line = "      "
        for k in i..<min(i + 16, b.count) { line += hexDigits(UInt64(b[k]), 2) + (k + 1 < min(i + 16, b.count) ? " " : "") }
        out.append(line)
        i += 16
    }
    return out
}

func usbTransferTypeName(_ t: USBTransferType) -> String {
    switch t {
    case .control: return "control"
    case .isochronous: return "isochronous"
    case .bulk: return "bulk"
    case .interrupt: return "interrupt"
    }
}

extension XHCIController {
    /// `lsusb`: one line per device, its interfaces and endpoints; `hex`
    /// adds the raw descriptors.
    func lsusbLines(hex: Bool) -> [String] {
        var out: [String] = []
        for case let dev? in devices {
            let d = dev.descriptor
            let ids = "\(hexDigits(UInt64(d.vendorID), 4)):\(hexDigits(UInt64(d.productID), 4))"
            var line = "Bus 001 Port \(dev.location): slot \(dev.slot), \(usbSpeedName(dev.speed)), ID \(ids), "
                + "class \(hexDigits(UInt64(d.deviceClass), 2))/\(hexDigits(UInt64(d.deviceSubClass), 2))/\(hexDigits(UInt64(d.deviceProtocol), 2))"
            line += ", '\(dev.product)'"
            if !dev.manufacturer.isEmpty { line += " by '\(dev.manufacturer)'" }
            if !dev.serial.isEmpty { line += ", serial '\(dev.serial)'" }
            line += dev.configured ? ", configured" : ", unconfigured (\(dev.problem))"
            if !dev.connected { line += ", disconnected" }
            out.append(line)
            out.append("  USB \(hexDigits(UInt64(d.bcdUSB >> 8), 1)).\(hexDigits(UInt64(d.bcdUSB & 0xFF), 2)), "
                + "device \(hexDigits(UInt64(d.bcdDevice), 4)), EP0 max packet \(dev.maxPacket0), \(d.numConfigurations) configuration(s)")
            if let cfg = dev.configuration {
                let c = cfg.descriptor
                out.append("  configuration \(c.configurationValue): \(cfg.interfaces.count) interface(s), "
                    + "\(Int(c.maxPower) * (dev.speed >= XHCISpeed.superSpeed ? 8 : 2)) mA"
                    + (c.selfPowered ? ", self-powered" : "") + (c.remoteWakeup ? ", remote wakeup" : ""))
                for i in cfg.interfaces {
                    let id = i.descriptor
                    var l = "    interface \(id.interfaceNumber)"
                    if id.alternateSetting != 0 { l += " alt \(id.alternateSetting)" }
                    l += ": class \(hexDigits(UInt64(id.interfaceClass), 2))/\(hexDigits(UInt64(id.interfaceSubClass), 2))/"
                        + "\(hexDigits(UInt64(id.interfaceProtocol), 2)) (\(usbClassName(id.interfaceClass))), \(i.endpoints.count) endpoint(s)"
                    if let h = i.hid {
                        l += ", HID \(hexDigits(UInt64(h.bcdHID >> 8), 1)).\(hexDigits(UInt64(h.bcdHID & 0xFF), 2)) report descriptor \(h.reportDescriptorLength) bytes"
                    }
                    out.append(l)
                    for e in i.endpoints {
                        let ed = e.descriptor
                        out.append("      endpoint 0x\(hexDigits(UInt64(ed.address), 2)) \(ed.isIn ? "IN" : "OUT") "
                            + "\(usbTransferTypeName(ed.transferType)), max packet \(ed.maxPacketSize), interval \(ed.interval)"
                            + endpointStatus(dev, ed))
                    }
                }
            }
            out += hubLines(dev)
            out += storageLines(dev)
            if hex {
                out.append("    device descriptor (\(dev.deviceBytes.count) bytes):")
                out += usbHex(dev.deviceBytes)
                out.append("    configuration descriptor (\(dev.configBytes.count) bytes):")
                out += usbHex(dev.configBytes)
                for r in dev.reportDescriptors {
                    out.append("    interface \(r.interface) HID report descriptor (\(r.bytes.count) bytes):")
                    out += usbHex(r.bytes)
                }
            }
        }
        return out.isEmpty ? ["lsusb: no devices"] : out
    }
}

func lsusbLines(_ args: [Substring]) -> [String] {
    guard let c = xhciController else { return ["lsusb: no xHCI controller"] }
    if args.count == 1 && args[0] == "-x" { return c.lsusbLines(hex: true) }
    guard args.isEmpty else { return ["usage: lsusb [-x]"] }
    return c.lsusbLines(hex: false)
}
