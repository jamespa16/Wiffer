// USB3 (USB_ROADMAP.md): interrupt IN endpoints and the report path.
//
// At configuration (before SET_CONFIGURATION, xHCI 4.3.5): every
// interrupt IN endpoint of the default interfaces gets a transfer ring
// (one frame) and a report buffer frame (`depth` buffers), and one
// Configure Endpoint command adds them all (type, max packet, interval
// converted for the port speed, ESIT payload). After SET_CONFIGURATION the
// class drivers attach (`usbAttachClassDrivers`, the place for SET_IDLE /
// SET_PROTOCOL), then each ring is armed: `depth` Normal TRBs, so a
// report is always in flight.
//
// The event path (`handleReport`, from drainEvents) does no allocation:
// the Transfer Event's slot and DCI find the endpoint (fixed tables), its
// TRB pointer frees the ring up to it and names the buffer (the TRB's own
// parameter), the report goes to the endpoint's sink, and the same buffer
// is queued again with a doorbell. Errors: a halting one (stall, babble,
// transaction) marks the endpoint for recovery, done after the drain
// (`serviceRecovery`: Reset Endpoint, Set TR Dequeue Pointer past the
// abandoned TRBs, CLEAR_FEATURE(ENDPOINT_HALT) after a stall, re-arm);
// `usbMaxConsecutiveErrors` in a row disable the device (Disable Slot),
// never the controller.

/// The HID seam: where an interrupt IN endpoint's reports go. `.count`
/// only counts them (the endpoint keeps the last one): an interface no
/// class driver claimed. USB4: `.pointer` (tablet, mouse; usb_pointer.swift);
/// USB5: `.keyboard` (boot keyboard; usb_kbd.swift). Set in
/// `usbAttachClassDrivers`, handled in `usbDispatchReport`.
enum USBReportSink {
    case count
    case pointer(USBPointer)
    case keyboard(USBKeyboard)
    /// USB8: a hub's status change endpoint (usb_hub_driver.swift).
    case hub(USBHub)
}

/// Repeated errors on one endpoint (no good report between) before the
/// device is disabled.
let usbMaxConsecutiveErrors = 8

/// One interrupt IN endpoint: its ring, buffers, sink and counters.
final class USBInterruptEndpoint {
    let descriptor: USBEndpointDescriptor
    let interfaceNumber: UInt8
    /// Device Context Index.
    let dci: UInt8
    /// The endpoint context's Interval (period 2^interval x 125 us).
    let interval: UInt8
    var ring: XHCIProducerRing
    let ringPhys: UInt
    /// `depth` buffers of `stride` bytes.
    let bufferPhys: UInt
    let stride: Int
    let depth: Int
    var sink = USBReportSink.count

    var reports: UInt64 = 0
    var shortReports: UInt64 = 0
    var errors: UInt64 = 0
    var consecutiveErrors = 0
    var recoveries = 0
    var lastError: USBError? = nil
    /// Set by the event path after a halting error; `serviceRecovery` acts.
    var needsRecovery = false
    var stalled = false
    /// The last report (allocated once at max packet size, rewritten in place).
    var lastReport: [UInt8]
    var lastLength = 0

    init(descriptor: USBEndpointDescriptor, interfaceNumber: UInt8, interval: UInt8, ring: XHCIProducerRing,
         ringPhys: UInt, bufferPhys: UInt, stride: Int, depth: Int) {
        self.descriptor = descriptor; self.interfaceNumber = interfaceNumber
        dci = xhciEndpointDCI(address: descriptor.address); self.interval = interval
        self.ring = ring; self.ringPhys = ringPhys; self.bufferPhys = bufferPhys
        self.stride = stride; self.depth = depth
        lastReport = [UInt8](repeating: 0, count: max(1, descriptor.maxPacketSize))
    }

    var maxPacket: Int { descriptor.maxPacketSize }
}

/// One report, in the event path: no allocation, no waiting. `report`
/// is the bytes received; the sinks read `ep.lastReport` (the same bytes,
/// zero to max packet size), which lib/usb's decoders take as an array.
func usbDispatchReport(_ dev: USBDevice, _ ep: USBInterruptEndpoint, _ report: UnsafeRawBufferPointer) {
    switch ep.sink {
    case .count:
        break // counted (and kept) by the caller
    case .pointer(let p):
        usbPointerReport(dev, p, ep.lastReport)
    case .keyboard(let k):
        usbKeyboardReport(k, ep.lastReport)
    case .hub(let h):
        usbHubReport(h, ep.lastReport, length: ep.lastLength)
    }
}

/// After SET_CONFIGURATION, before the interrupt endpoints are armed: the
/// class drivers claim their interfaces here. Synchronous control
/// transfers are fine (`c.controlTransfer(dev, usbReqHIDSetIdle(...))`).
/// Each HID interface's report descriptor is parsed (hostile input: a
/// bad one is logged, and a boot device falls back to boot protocol);
/// USB5 claims keyboards, then USB4 pointers. Anything unclaimed keeps
/// counting.
func usbAttachClassDrivers(_ c: XHCIController, _ dev: USBDevice) {
    guard let cfg = dev.configuration else { return }
    c.attachStorage(dev) // USB8: a Bulk-Only mass storage interface
    c.attachHub(dev) // USB8: a hub (its status change endpoint becomes a .hub sink)
    for ep in dev.interruptEndpoints {
        guard let iface = cfg.defaultInterfaces.first(where: { $0.descriptor.interfaceNumber == ep.interfaceNumber }),
              iface.descriptor.interfaceClass == USBClass.hid, case .count = ep.sink else { continue }
        let n = ep.interfaceNumber
        var parsed: HIDReportDescriptor? = nil
        if let bytes = dev.reportDescriptors.first(where: { $0.interface == n })?.bytes {
            do throws(HIDReportError) { parsed = try hidReportParse(bytes) } catch {
                xhciLogEvent("slot \(dev.slot) interface \(n): report descriptor rejected (\(hidReportErrorName(error)))")
            }
        }
        if c.attachKeyboard(dev, ep, iface.descriptor, parsed) { continue }
        if c.attachPointer(dev, ep, iface.descriptor, parsed) { continue }
        xhciLogEvent("slot \(dev.slot) interface \(n): HID \(hexDigits(UInt64(iface.descriptor.interfaceSubClass), 2))/"
            + "\(hexDigits(UInt64(iface.descriptor.interfaceProtocol), 2)): no driver, reports counted")
    }
}

/// The device is going away (a disconnect, disabled after errors; USB6's
/// hotplug): the class drivers let go of what they hold (buttons and
/// keys pressed, the last-mover record, the key repeat).
func usbDetachClassDrivers(_ dev: USBDevice) {
    usbPointerDetach(dev)
    usbKeyboardDetach(dev)
    usbStorageDetach(dev) // USB8: the disk's I/O fails from now on, and it leaves `disks`
    usbHubDetach(dev) // USB8 (its devices are removed before it: removeDevice)
}

extension XHCIController {
    /// Rings, buffers and the Configure Endpoint command for every
    /// interrupt IN endpoint of the default interfaces, and (USB8) the bulk
    /// endpoints of a mass storage (Bulk-Only) interface. Other endpoints
    /// are logged and left alone. Throws on a failed command or memory
    /// (frames freed).
    func configureEndpoints(_ dev: USBDevice) throws(USBError) {
        guard let cfg = dev.configuration else { throw .badDevice }
        var eps: [USBInterruptEndpoint] = []
        var bulks: [USBBulkEndpoint] = []
        func release() {
            for e in eps { pmm.free(e.ringPhys, count: 1); pmm.free(e.bufferPhys, count: 1) }
            for b in bulks { pmm.free(b.ringPhys, count: 1) }
        }
        func taken(_ dci: UInt8) -> Bool { eps.contains { $0.dci == dci } || bulks.contains { $0.dci == dci } }
        var companions: [(dci: UInt8, companion: USBSSCompanionDescriptor?)] = []
        for i in cfg.defaultInterfaces {
            let storage = usbStorageInterface(i.descriptor)
            for e in i.endpoints {
                let d = e.descriptor
                let dci = xhciEndpointDCI(address: d.address)
                let interrupt = d.transferType == .interrupt && d.isIn
                let bulk = d.transferType == .bulk && storage
                guard interrupt || bulk else {
                    xhciLogEvent("slot \(dev.slot) endpoint 0x\(hexDigits(UInt64(d.address), 2)) "
                        + "\(usbTransferTypeName(d.transferType)) \(d.isIn ? "IN" : "OUT"): not used")
                    continue
                }
                guard d.maxPacketSize > 0, d.maxPacketSize <= 1024, eps.count + bulks.count < 30, !taken(dci) else {
                    xhciLogEvent("slot \(dev.slot) endpoint 0x\(hexDigits(UInt64(d.address), 2)) skipped (max packet \(d.maxPacketSize))")
                    continue
                }
                guard let ringPhys = dmaFrames(1, bulk ? "bulk ring" : "interrupt ring") else { release(); throw .resource }
                guard let mem = XHCIRingMemory(base: pmm.identity(ringPhys), physical: UInt64(ringPhys)) else {
                    pmm.free(ringPhys, count: 1); release(); throw .resource
                }
                companions.append((dci: dci, companion: e.companion))
                if bulk {
                    bulks.append(USBBulkEndpoint(descriptor: d, interfaceNumber: i.descriptor.interfaceNumber,
                                                 ring: XHCIProducerRing(memory: mem), ringPhys: ringPhys))
                    continue
                }
                guard let bufPhys = dmaFrames(1, "report buffers") else { pmm.free(ringPhys, count: 1); release(); throw .resource }
                let stride = (d.maxPacketSize + 63) & ~63
                let ep = USBInterruptEndpoint(descriptor: d, interfaceNumber: i.descriptor.interfaceNumber,
                                              interval: xhciInterval(speed: dev.speed, type: .interrupt, bInterval: d.interval),
                                              ring: XHCIProducerRing(memory: mem), ringPhys: ringPhys, bufferPhys: bufPhys,
                                              stride: stride, depth: min(8, frameSize / stride))
                eps.append(ep)
            }
        }
        guard !eps.isEmpty || !bulks.isEmpty else { return }
        let layout = XHCIContextLayout(hccparams1: hccParams1)
        let input = pmm.identity(dev.inputPhys)
        var icc = XHCIInputControlContext()
        icc.addSlot()
        icc.configurationValue = cfg.descriptor.configurationValue
        var maxDCI: UInt8 = 1
        var contexts: [(dci: UInt8, descriptor: USBEndpointDescriptor, ring: UInt64)] = []
        for ep in eps { contexts.append((dci: ep.dci, descriptor: ep.descriptor, ring: ep.ring.dequeuePointerForHardware)) }
        for b in bulks { contexts.append((dci: b.dci, descriptor: b.descriptor, ring: b.ring.dequeuePointerForHardware)) }
        for c in contexts {
            let companion = companions.first(where: { $0.dci == c.dci })?.companion
            guard let ctx = XHCIEndpointContext.forEndpoint(c.descriptor, companion: companion, speed: dev.speed,
                                                            ring: c.ring & ~1, cycle: c.ring & 1 != 0) else { continue }
            icc.addEndpoint(dci: c.dci)
            maxDCI = max(maxDCI, c.dci)
            xhciWriteContext(ctx.dwords, to: input, offset: layout.inputEndpointOffset(dci: c.dci), contextSize: layout.contextSize)
        }
        xhciWriteContext(icc.dwords, to: input, offset: layout.inputControlOffset, contextSize: layout.contextSize)
        var slot = XHCISlotContext(dwords: xhciReadContext(from: pmm.identity(dev.outputPhys), offset: layout.deviceSlotOffset))
        slot.contextEntries = maxDCI
        slot.slotState = 0
        slot.deviceAddress = 0
        xhciWriteContext(slot.dwords, to: input, offset: layout.inputSlotOffset, contextSize: layout.contextSize)
        Machine.dmaFence()
        do throws(USBError) {
            _ = try runCommand(XHCITRB.configureEndpoint(slot: dev.slot, inputContext: UInt64(dev.inputPhys)), "Configure Endpoint")
        } catch {
            release()
            throw error
        }
        dev.interruptEndpoints = eps
        dev.bulkEndpoints = bulks
        dev.endpointByDCI = [USBInterruptEndpoint?](repeating: nil, count: 32)
        for ep in eps { dev.endpointByDCI[Int(ep.dci)] = ep }
        for ep in eps {
            xhciLogEvent("slot \(dev.slot) endpoint 0x\(hexDigits(UInt64(ep.descriptor.address), 2)) (DCI \(ep.dci)): "
                + "interrupt IN, max packet \(ep.maxPacket), bInterval \(ep.descriptor.interval) -> interval \(ep.interval) "
                + "(\((1 << Int(ep.interval)) * 125) us), \(ep.depth) reports queued")
        }
        for b in bulks {
            xhciLogEvent("slot \(dev.slot) endpoint 0x\(hexDigits(UInt64(b.descriptor.address), 2)) (DCI \(b.dci)): "
                + "bulk \(b.isIn ? "IN" : "OUT"), max packet \(b.descriptor.maxPacketSize)"
                + (b.descriptor.maxPacketSize > 0 && dev.speed >= XHCISpeed.superSpeed
                   ? ", burst \(companions.first(where: { $0.dci == b.dci })?.companion?.maxBurst ?? 0)" : ""))
        }
    }

    /// Fill an endpoint's ring with one Normal TRB per buffer and ring its
    /// doorbell: a report is then always in flight.
    func armEndpoint(_ dev: USBDevice, _ ep: USBInterruptEndpoint) {
        var queued = 0
        for i in 0..<ep.depth {
            let buf = UInt64(ep.bufferPhys) + UInt64(i * ep.stride)
            if ep.ring.enqueue(XHCITRB.normal(buffer: buf, length: ep.maxPacket, isp: true)) != nil { queued += 1 }
        }
        if queued > 0 { ringDoorbell(Int(dev.slot), UInt32(ep.dci)) }
    }

    func armInterruptEndpoints(_ dev: USBDevice) {
        for ep in dev.interruptEndpoints { armEndpoint(dev, ep) }
    }

    /// A Transfer Event on an interrupt endpoint (event path: no
    /// allocation). False if no endpoint matches (a stray).
    func handleReport(_ x: XHCITransferEvent) -> Bool {
        guard let dev = device(x.slot), !dev.released, Int(x.endpoint) < dev.endpointByDCI.count,
              let ep = dev.endpointByDCI[Int(x.endpoint)] else { return false }
        guard let idx = ep.ring.memory.index(ofPhysical: x.trbPointer), ep.ring.complete(trbPhysical: x.trbPointer) else {
            return false
        }
        if !dev.connected || dev.disabled { return true } // its last events; nothing re-queued
        let trb = ep.ring.memory.load(idx)
        let requested = Int(trb.d2 & 0x1_FFFF)
        let err = x.error
        // Stop Endpoint (recovery, a timeout) ends the TRB in flight:
        // not an error, and nothing is re-queued (the ring is abandoned).
        if err == .stopped || err == .stoppedLengthInvalid || err == .stoppedShortPacket { return true }
        if let e = err, e != .shortPacket {
            ep.errors &+= 1
            ep.consecutiveErrors += 1
            ep.lastError = e
            if usbErrorHaltsEndpoint(e) {
                ep.needsRecovery = true
                ep.stalled = e == .stall
                recoveryPending = true
                return true
            }
            if ep.consecutiveErrors >= usbMaxConsecutiveErrors {
                ep.needsRecovery = true
                recoveryPending = true
                return true
            }
        } else {
            let got = max(0, requested - Int(min(x.residual, UInt32(requested))))
            ep.reports &+= 1
            if err == .shortPacket { ep.shortReports &+= 1 }
            ep.consecutiveErrors = 0
            let src = UnsafeRawPointer(bitPattern: UInt(trb.parameter))!
            let n = min(got, ep.lastReport.count)
            for i in 0..<n { ep.lastReport[i] = src.load(fromByteOffset: i, as: UInt8.self) }
            var z = n
            while z < ep.lastReport.count { ep.lastReport[z] = 0; z += 1 }
            ep.lastLength = n
            usbDispatchReport(dev, ep, UnsafeRawBufferPointer(start: src, count: n))
        }
        if ep.ring.enqueue(XHCITRB.normal(buffer: trb.parameter, length: requested, isp: true)) != nil {
            ringDoorbell(Int(x.slot), UInt32(x.endpoint))
        }
        return true
    }

    /// After a drain: endpoints a halting error stopped. Reset Endpoint
    /// and Set TR Dequeue Pointer (recoverEndpoint), CLEAR_FEATURE(HALT)
    /// on the device after a stall, re-arm; too many errors in a row
    /// disable the device instead.
    func serviceRecovery() {
        recoveryPending = false
        for case let dev? in devices where dev.connected && !dev.disabled {
            for ep in dev.interruptEndpoints where ep.needsRecovery {
                ep.needsRecovery = false
                if ep.consecutiveErrors >= usbMaxConsecutiveErrors {
                    disableDevice(dev, "\(ep.consecutiveErrors) errors in a row on endpoint "
                        + "0x\(hexDigits(UInt64(ep.descriptor.address), 2)) (last: \(ep.lastError.map { usbErrorName($0) } ?? "?"))")
                    break
                }
                ep.recoveries += 1
                xhciLogEvent("slot \(dev.slot) endpoint 0x\(hexDigits(UInt64(ep.descriptor.address), 2)): "
                    + "\(ep.lastError.map { usbErrorName($0) } ?? "error"), recovering")
                recoverEndpoint(dev, dci: ep.dci, halted: true)
                if ep.stalled {
                    ep.stalled = false
                    _ = try? controlTransfer(dev, usbReqClearHalt(endpointAddress: ep.descriptor.address))
                }
                armEndpoint(dev, ep)
            }
        }
    }

    /// Stop using a misbehaving device: the class drivers let go, Disable
    /// Slot (its endpoints stop), its frames are freed (USB6), and its
    /// record stays for `lsusb` until the port disconnects or Enable Slot
    /// reuses the slot. The controller and the other devices carry on.
    func disableDevice(_ dev: USBDevice, _ why: String) {
        removeDescendants(of: dev) // USB8: a hub's devices go first
        dev.disabled = true
        dev.configured = false
        dev.problem = "disabled: " + why
        xhciLogEvent("slot \(dev.slot) '\(dev.product)' disabled: \(why)")
        releaseDevice(dev, keepRecord: true)
    }

    /// `lsusb`: an endpoint's report counters.
    func endpointStatus(_ dev: USBDevice, _ e: USBEndpointDescriptor) -> String {
        let dci = Int(xhciEndpointDCI(address: e.address))
        guard dci < dev.endpointByDCI.count, let ep = dev.endpointByDCI[dci] else { return "" }
        var s = " (ctx interval \(ep.interval)): reports \(ep.reports)"
        if ep.shortReports > 0 { s += " (short \(ep.shortReports))" }
        s += ", errors \(ep.errors), in flight \(ep.ring.inFlight)"
        if ep.recoveries > 0 { s += ", recoveries \(ep.recoveries)" }
        if ep.lastLength > 0 {
            s += ", last"
            for i in 0..<ep.lastLength { s += " " + hexDigits(UInt64(ep.lastReport[i]), 2) }
        }
        return s
    }
}
