// USB6 (USB_ROADMAP.md): hotplug, device teardown, controller reset.
//
// Port Status Change events only set a bit in the event path
// (handleEvent); the main loop's poll does the rest, never the event path:
//   - servicePortChanges: read and clear the port's change bits. Not
//     connected: every device on the port is torn down. Connected with CSC
//     (a new connection, or an unplug and replug faster than the poll): any
//     old device there is torn down, and the port is enumerated once the
//     connection has been stable for `usbConnectDebounceTicks` (a change in
//     between restarts the wait; a disconnect cancels it).
//   - serviceConnects (once per tick): enumerate the ports whose debounce is
//     over (`enumerate(port:)`, the boot path: reset, Enable Slot, Address
//     Device, descriptors, configuration, class drivers). Enumeration is
//     synchronous; a disconnect during it is seen by the waits
//     (`rootPortConnected`: the port reset and control transfers give up at
//     once instead of timing out), the half-made device is kept, and the
//     next servicePortChanges tears it down. resetPort clears the reset's
//     change bits but not CSC, so an unplug or replug during the
//     enumeration is still seen afterwards.
//
// Teardown (`releaseDevice`): the class drivers first
// (`usbDetachClassDrivers`: buttons and keys released, key repeat stopped),
// then Disable Slot (which stops every endpoint: no transfer of the slot
// runs after it completes), the DCBAA entry cleared, and every frame of the
// device freed (output and input contexts, EP0 ring, control buffer, each
// interrupt endpoint's ring and report buffers); its endpoints and sinks are
// dropped. The slot is marked retired so a late Transfer Event for it is
// swallowed, not counted stray. If Disable Slot fails the memory is not
// freed (the controller may still use it): a controller reset frees it.
// A device disabled after repeated errors (disableDevice) goes through the
// same release but keeps its record for `lsusb` until its port disconnects
// or the slot is handed out again.
//
// USB8: a hub's devices are torn down before the hub, deepest first
// (removeDescendants: a list built by parent slot and id, no recursion);
// bulk rings and the class drivers' frames (`dev.classFrames`) are freed in
// freeDeviceMemory, and the storage and hub detaches are in
// usbDetachClassDrivers. A hub port's connect goes through the same
// debounce-then-enumerate path (usb_hub_driver.swift) with the route
// string and parent hub in the attach point.
//
// Controller errors: USBSTS.HSE or HCE (checked once per tick, and when a
// command times out), the controller halting on its own, or a Host
// Controller Event with an error code set `resetPending`; the main loop
// then resets the controller (resetController: every device detached,
// HCRST, all device memory freed, the DCBAA cleared, the rings reset
// through lib/usb's reset(), Run, No-Op, the ports enumerated again, the
// interrupter re-armed). More than three automatic resets in ten seconds
// and the controller is halted and left alone. `usb reset` forces the path.

/// A new connection must be stable this long before it is enumerated
/// (USB 2.0 7.1.7.3: 100 ms).
let usbConnectDebounceTicks: UInt64 = 10

extension XHCIController {
    // MARK: Hotplug

    /// True while root port `port` reports a connection. Cheap on the
    /// normal path: PORTSC is read only after a Port Status Change event
    /// for that port.
    func rootPortConnected(_ port: Int) -> Bool {
        guard port >= 1 && port < 64 else { return true }
        if portChangesPending & (1 << UInt64(port)) == 0 { return true }
        return portSC(port) & XHCIPort.connected != 0
    }

    /// Port Status Change events, after a drain (main loop): clear the
    /// port's change bits, tear down what left, and schedule what arrived.
    func servicePortChanges() {
        while portChangesPending != 0 {
            let port = portChangesPending.trailingZeroBitCount
            portChangesPending &= portChangesPending - 1
            guard port >= 1 && port <= maxPorts && port < connectDue.count else { continue }
            let ps = XHCIPortStatus(portSC(port))
            setPortSC(port, ps.writeClearChanges)
            xhciLogEvent("port \(port): status change, " + xhciPortStatus(ps.raw, protocolOf(port)))
            var here: [USBDevice] = [] // on the root port itself (a hub's devices go with the hub)
            for case let d? in devices where d.port == port && d.parentSlot == 0 { here.append(d) }
            if !ps.connected {
                if connectDue[port] != 0 {
                    connectDue[port] = 0
                    xhciLogEvent("port \(port): gone before enumeration")
                }
                for d in here { removeDevice(d, "disconnected") }
            } else if ps.connectChange {
                for d in here { removeDevice(d, "replaced by a new connection") }
                let first = connectDue[port] == 0
                connectDue[port] = max(1, ticks &+ usbConnectDebounceTicks)
                if first { xhciLogEvent("port \(port): connected, enumerating in \(usbConnectDebounceTicks * 1000 / timerHz) ms") }
            }
        }
    }

    /// Once per tick: enumerate the ports whose new connection has been
    /// stable for the debounce time.
    func serviceConnects() {
        serviceHubConnects() // USB8: hub ports, the same debounce
        guard connectDue.count > 1 else { return }
        for port in 1..<connectDue.count where connectDue[port] != 0 && ticks >= connectDue[port] {
            connectDue[port] = 0
            guard running, portSC(port) & XHCIPort.connected != 0 else { continue }
            var taken = false
            for case let d? in devices where d.port == port && d.parentSlot == 0 && !d.released { taken = true }
            if taken { continue }
            connects += 1
            enumerate(port: port)
        }
    }

    /// A device's port lost it (or got a new one): tear it down and forget
    /// it. A hub's devices go first (removeDescendants).
    func removeDevice(_ dev: USBDevice, _ why: String) {
        removeDescendants(of: dev)
        removeOne(dev, why)
    }

    /// USB8: every device behind `dev` (a hub), deepest first. The tree is
    /// a list built breadth-first by parent slot and id (no recursion),
    /// removed from its end.
    func removeDescendants(of dev: USBDevice) {
        guard dev.hub != nil || devices.contains(where: { $0?.parentSlot == dev.slot }) else { return }
        var tree: [USBDevice] = [dev]
        var i = 0
        while i < tree.count {
            let p = tree[i]
            for case let d? in devices where d.parentSlot == p.slot && d.attach.parentID == p.id && d !== p {
                if !tree.contains(where: { $0 === d }) { tree.append(d) }
            }
            i += 1
        }
        for d in tree.dropFirst().reversed() { removeOne(d, "behind a removed hub") }
    }

    func removeOne(_ dev: USBDevice, _ why: String) {
        if !dev.released || dev.connected { disconnects += 1 }
        dev.connected = false
        xhciLogEvent("slot \(dev.slot) '\(dev.name)' \(why): freed")
        releaseDevice(dev, keepRecord: false)
    }

    /// Detach the class drivers, Disable Slot, clear the DCBAA entry and
    /// free every frame of the device; drop its record unless `keepRecord`
    /// (a disabled device shown by `lsusb`). A failed Disable Slot leaves
    /// the memory to a controller reset (requested here).
    func releaseDevice(_ dev: USBDevice, keepRecord: Bool) {
        let slot = Int(dev.slot)
        if !dev.released {
            usbDetachClassDrivers(dev)
            if !dev.slotDisabled {
                do throws(USBError) {
                    _ = try runCommand(XHCITRB.disableSlot(slot: dev.slot), "Disable Slot")
                } catch {
                    if error != .slotNotEnabled {
                        xhciLogEvent("slot \(slot): Disable Slot failed (\(usbErrorName(error))); memory kept for a controller reset")
                        dev.connected = false
                        requestReset("Disable Slot failed for slot \(slot)")
                        return
                    }
                }
                dev.slotDisabled = true
            }
            if slot < retiredSlots.count { retiredSlots[slot] = true }
            freeDeviceMemory(dev)
        }
        if !keepRecord && slot < devices.count && devices[slot] === dev { devices[slot] = nil }
    }

    /// The device's frames, with no command: after Disable Slot, or with
    /// the controller halted. Its endpoints and their sinks are dropped.
    func freeDeviceMemory(_ dev: USBDevice) {
        guard !dev.released else { return }
        let slot = Int(dev.slot)
        let dcbaa = pmm.identity(dcbaaPhys).assumingMemoryBound(to: UInt64.self)
        if slot >= 1 && slot <= slotsEnabled && dcbaa[slot] == UInt64(dev.outputPhys) {
            dcbaa[slot] = 0
            Machine.dmaFence()
        }
        var n = 0
        for f in [dev.outputPhys, dev.inputPhys, dev.ep0Phys, dev.bufferPhys] { pmm.free(f, count: 1); n += 1 }
        for ep in dev.interruptEndpoints {
            pmm.free(ep.ringPhys, count: 1)
            pmm.free(ep.bufferPhys, count: 1)
            ep.sink = .count
            n += 2
        }
        for b in dev.bulkEndpoints { pmm.free(b.ringPhys, count: 1); n += 1 }
        for f in dev.classFrames { pmm.free(f.phys, count: f.count); n += f.count }
        dev.interruptEndpoints = []
        dev.endpointByDCI = []
        dev.bulkEndpoints = []
        dev.classFrames = []
        dev.storage = nil
        dev.hub = nil
        dev.configured = false
        dev.released = true
        devicesFreed += 1
        framesFreed += n
    }

    // MARK: Controller errors and reset

    func requestReset(_ why: String) {
        if resetPending == nil { resetPending = why }
    }

    /// USBSTS: Host System Error, Host Controller Error, or halted while
    /// it should run, request a reset (logged).
    func checkControllerStatus(_ context: String?) {
        guard running else { return }
        let s = status
        var what: [String] = []
        if s & XHCISts.hostSystemError != 0 { what.append("HSE") }
        if s & XHCISts.hostControllerError != 0 { what.append("HCE") }
        if s & XHCISts.halted != 0 { what.append("halted") }
        guard !what.isEmpty else { return }
        let why = what.joined(separator: " ") + " (usbsts 0x\(hexDigits(UInt64(s), 8)))" + (context.map { " after " + $0 } ?? "")
        if resetPending == nil { xhciLogEvent("controller error: \(why)") }
        requestReset(why)
    }

    /// A reset the driver decided on: at most three in ten seconds, then
    /// the controller is halted and left alone.
    func automaticReset(_ why: String) {
        let now = ticks
        if now &- recentResetsSince > 10 * timerHz {
            recentResetsSince = now
            recentResets = 0
        }
        recentResets += 1
        if recentResets > 3 {
            xhciLogEvent("controller error again (\(why)): \(recentResets - 1) resets in 10 s; giving up")
            shutDown("failed: repeated controller errors")
            return
        }
        _ = resetController(why)
    }

    /// Every device let go of (class drivers), nothing in flight, the
    /// bookkeeping cleared. The device memory is freed only once halted.
    func forgetAllDevices() {
        for case let d? in devices {
            if d.connected { disconnects += 1 }
            d.connected = false
            if !d.released { usbDetachClassDrivers(d) }
        }
        control = USBControlWait()
        bulk = USBBulkWait()
        hubChangesPending = false
        pendingCommand = 0
        pendingCompletion = nil
        portChangesPending = 0
        recoveryPending = false
        resetPending = nil
        for i in connectDue.indices { connectDue[i] = 0 }
    }

    func freeAllDevices() {
        for case let d? in devices { freeDeviceMemory(d) }
        devices = [USBDevice?](repeating: nil, count: slotsEnabled + 1)
        retiredSlots = [Bool](repeating: false, count: slotsEnabled + 1)
    }

    /// Reset the controller and start over: devices detached, HCRST, their
    /// memory freed, the DCBAA cleared, the rings reset and restarted, the
    /// ports enumerated again, interrupts back on. False (logged, state
    /// set) if the controller doesn't come back.
    func resetController(_ why: String) -> Bool {
        guard commandRing != nil, eventRing != nil, dcbaaPhys != 0 else { return false }
        controllerResets += 1
        xhciLogEvent("controller reset: \(why); usbsts 0x\(hexDigits(UInt64(status), 8))")
        forgetAllDevices()
        running = false
        ok = false
        guard haltAndReset() else {
            state = "reset failed"
            return false
        }
        freeAllDevices() // halted and reset: nothing reads device memory now
        let dcbaa = pmm.identity(dcbaaPhys).assumingMemoryBound(to: UInt64.self)
        for i in 1...max(slotsEnabled, 1) { dcbaa[i] = 0 } // entry 0: the scratchpad array, kept
        opWrite(XHCIOp.config, (opRead(XHCIOp.config) & ~0xFF) | UInt32(slotsEnabled))
        Machine.dmaFence()
        opWrite64(XHCIOp.dcbaap, UInt64(dcbaaPhys))
        powerPorts()
        commandRing!.reset()
        eventRing!.reset()
        guard startRings() else {
            state = "rings failed"
            return false
        }
        ok = true
        state = "running"
        noOpCheck()
        enumeratePorts()
        enableInterrupts()
        var configured = 0
        for case let d? in devices where d.configured { configured += 1 }
        xhciLogEvent("controller reset done: running, \(configured) device(s) configured")
        return true
    }

    /// Give up on the controller: devices detached, halted, memory freed.
    func shutDown(_ why: String) {
        forgetAllDevices()
        running = false
        ok = false
        opWrite(XHCIOp.usbCmd, opRead(XHCIOp.usbCmd) & ~(XHCICmd.run | XHCICmd.interrupterEnable))
        if wait("halt (HCH)", ticksAllowed: timerHz / 10 + 2, { status & XHCISts.halted != 0 }) {
            freeAllDevices()
        }
        state = why
    }
}

/// `usb reset`: force the controller reset path (USB6's harness test).
func usbResetCommand() -> [String] {
    guard let c = xhciController else { return ["usb reset: no xHCI controller"] }
    guard c.commandRing != nil else { return ["usb reset: the controller never came up (see `usb log`)"] }
    let ok = c.resetController("requested (usb reset)")
    c.recentResets = 0
    var configured = 0
    for case let d? in c.devices where d.configured { configured += 1 }
    return ["usb reset: \(ok ? "done" : "failed"); \(configured) device(s) configured; state: \(c.state)"]
}
