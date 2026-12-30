// USB8 (USB_ROADMAP.md): hubs. A hub (class 09) is enumerated like any
// device; at attach (after SET_CONFIGURATION, before its status change
// endpoint is armed):
//   - SET_HUB_DEPTH for a SuperSpeed hub, GET_HUB_DESCRIPTOR (lib/usb
//     parses: ports, power switching, power-on-to-good time, TT think time);
//   - a Configure Endpoint with only the slot context added: Hub = 1,
//     Number of Ports, TT Think Time (xHCI 4.6.6, as Linux does after
//     reading the descriptor);
//   - every port powered (SET_PORT_FEATURE(PORT_POWER), then
//     bPwrOn2PwrGood), each port's status read and its change bits cleared,
//     and a connected port given the same 100 ms debounce as a root port.
// The status change endpoint (interrupt IN, a bitmap: bit 0 the hub, bit
// n port n) is a `.hub` sink: the event path only ORs the bitmap into the
// hub and flags the controller (no allocation). The main loop
// (`serviceHubChanges`, after the drain) reads GET_PORT_STATUS for each
// flagged port, clears its C_PORT_* changes, removes what left and
// schedules what arrived; `serviceHubConnects` (once per tick, from
// serviceConnects) enumerates a port whose debounce is over: PORT_RESET,
// wait for C_PORT_RESET (GET_PORT_STATUS each tick, 500 ms at most), clear
// it, 10 ms recovery, the speed from the port status, then the boot path
// (`enumerateDevice`) with the attach point: the route string
// (usbHubRouteString: the hub's route plus this port at the hub's tier),
// the root port of the path, the parent hub, and for a low- or full-speed
// device behind a high-speed hub the TT hub slot and port (inherited from
// the parent when the parent is itself LS/FS behind a HS hub).
//
// Limits: 5 hub tiers (a route string's 20 bits) and ports 1-15 (4 bits);
// a deeper hub works but its ports aren't enumerated (logged). Removing a
// hub removes its devices first, deepest first, from a list built by
// parent slot and id (removeDevice; no recursion). Multi-TT hubs are run
// single-TT (alternate setting 0).

/// One hub's state (owned by the device; `dev.hub`).
final class USBHub {
    var descriptor: USBHubDescriptor
    /// Hub tiers between the root and this hub (0 for a hub on a root port).
    let depth: Int
    /// Ports enumerated: the descriptor's, at most 15 (route string nibbles).
    let portCount: Int
    /// Per port (index = port; 0 unused): the tick a new connection is
    /// enumerated at, 0 when none is waiting.
    var connectDue: [UInt64]
    /// wPortStatus as last read, per port.
    var portStatus: [UInt16]
    /// Changes the status change endpoint reported, not yet serviced
    /// (bit 0 the hub, bit n port n). Written in the event path.
    var pending: UInt32 = 0
    // Counters (`lsusb`, `usb`).
    var reports: UInt64 = 0
    var changes = 0
    var connects = 0
    var disconnects = 0

    init(descriptor: USBHubDescriptor, depth: Int) {
        self.descriptor = descriptor
        self.depth = depth
        portCount = min(Int(descriptor.numberOfPorts), 15)
        connectDue = [UInt64](repeating: 0, count: portCount + 1)
        portStatus = [UInt16](repeating: 0, count: portCount + 1)
    }
}

/// The status change endpoint's report (event path: no allocation, no
/// waiting): the bitmap is ORed into the hub; the main loop acts.
func usbHubReport(_ h: USBHub, _ report: [UInt8], length: Int) {
    h.reports &+= 1
    var bits: UInt32 = 0
    var i = 0
    while i < length && i < 4 && i < report.count {
        bits |= UInt32(report[i]) << UInt32(8 * i)
        i += 1
    }
    if bits != 0 {
        h.pending |= bits
        xhciController?.hubChangesPending = true
    }
}

/// The hub is going away: nothing of its own to let go of (its devices
/// are removed before it, by removeDevice).
func usbHubDetach(_ dev: USBDevice) {
    dev.hub?.pending = 0
}

/// The attach point of a device on `port` of the hub `hub` (at `hubDepth`
/// tiers, with the hub's own attach point and slot), running at
/// `speed`: route string, parent, and TT (a LS/FS device behind a HS hub
/// uses that hub's TT; behind a LS/FS hub it inherits the hub's TT).
/// nil if the route string can't describe it (past 5 tiers, port > 15).
func usbHubChildAttach(hub: USBAttachPoint, hubSlot: UInt8, hubID: Int, hubDepth: Int, port: Int,
                       speed: UInt8) -> USBAttachPoint? {
    guard let route = usbHubRouteString(hubRoute: hub.route, hubDepth: hubDepth, port: port) else { return nil }
    var a = USBAttachPoint(rootPort: hub.rootPort, speed: speed)
    a.route = route
    a.parentSlot = hubSlot
    a.parentID = hubID
    a.hubPort = port
    if speed == XHCISpeed.low || speed == XHCISpeed.full {
        if hub.speed == XHCISpeed.high {
            a.ttHubSlot = hubSlot
            a.ttPort = UInt8(port)
        } else {
            a.ttHubSlot = hub.ttHubSlot
            a.ttPort = hub.ttPort
            a.multiTT = hub.multiTT
        }
    }
    return a
}

func usbHubPortStatusText(_ s: USBHubPortStatus) -> String {
    var p: [String] = [s.connected ? "connected" : "empty"]
    if s.enabled { p.append("enabled") }
    p.append(s.powered ? "power" : "no-power")
    if s.resetting { p.append("resetting") }
    if s.overCurrent { p.append("over-current") }
    if s.suspended { p.append("suspended") }
    if s.connected { p.append(usbSpeedName(s.speed)) }
    if s.change != 0 { p.append("changes 0x\(hexDigits(UInt64(s.change), 4))") }
    return p.joined(separator: " ")
}

extension XHCIController {
    /// GET_PORT_STATUS on a hub port; nil (logged) if the request fails.
    func hubPortStatus(_ dev: USBDevice, _ h: USBHub, _ port: Int) -> USBHubPortStatus? {
        let b: [UInt8]
        do throws(USBError) {
            b = try controlTransfer(dev, usbReqHubGetPortStatus(port: UInt8(port)))
        } catch {
            xhciLogEvent("hub slot \(dev.slot) port \(port): GET_PORT_STATUS: \(usbErrorName(error))")
            return nil
        }
        guard let s = USBHubPortStatus(b, superSpeed: h.descriptor.superSpeed) else {
            xhciLogEvent("hub slot \(dev.slot) port \(port): GET_PORT_STATUS returned \(b.count) bytes")
            return nil
        }
        if port < h.portStatus.count { h.portStatus[port] = s.status }
        return s
    }

    /// CLEAR_FEATURE(C_PORT_*) for each change bit set in `s` (but
    /// C_PORT_CONNECTION when `keepConnection`: a connection change seen
    /// during a reset is left for the status change endpoint to report).
    func hubClearChanges(_ dev: USBDevice, _ port: Int, _ s: USBHubPortStatus, keepConnection: Bool = false) {
        for f in s.changeFeaturesToClear where !(keepConnection && f == USBHubFeature.cPortConnection) {
            _ = try? controlTransfer(dev, usbReqHubClearPortFeature(port: UInt8(port), feature: f))
        }
    }

    /// USB8: a hub (device class 09, or a hub interface) gets its
    /// descriptor, the slot context's hub fields, its ports powered and
    /// scanned, and a `.hub` sink on its status change endpoint. A failure
    /// is logged and the hub's ports stay unused.
    func attachHub(_ dev: USBDevice) {
        guard let cfg = dev.configuration,
              let iface = cfg.defaultInterfaces.first(where: { $0.descriptor.interfaceClass == USBClass.hub }),
              let ep = dev.interruptEndpoints.first(where: { $0.interfaceNumber == iface.descriptor.interfaceNumber }) else {
            if dev.descriptor.deviceClass == USBClass.hub {
                xhciLogEvent("slot \(dev.slot): hub without a status change endpoint; ports not used")
            }
            return
        }
        let superSpeed = dev.speed >= XHCISpeed.superSpeed
        let depth = usbHubRouteDepth(dev.attach.route)
        if superSpeed { _ = try? controlTransfer(dev, usbReqHubSetDepth(UInt8(depth))) }
        let d: USBHubDescriptor
        do throws(USBError) {
            let b = try controlTransfer(dev, usbReqHubGetDescriptor(superSpeed: superSpeed, length: superSpeed ? 12 : 71))
            do throws(USBHubError) { d = try usbHubParseDescriptor(b) } catch {
                xhciLogEvent("slot \(dev.slot): hub descriptor rejected (\(error)); ports not used")
                return
            }
        } catch {
            xhciLogEvent("slot \(dev.slot): GET_HUB_DESCRIPTOR: \(usbErrorName(error)); ports not used")
            return
        }
        let h = USBHub(descriptor: d, depth: depth)
        // The slot context's hub fields: Configure Endpoint, slot only.
        let layout = XHCIContextLayout(hccparams1: hccParams1)
        let input = pmm.identity(dev.inputPhys)
        var icc = XHCIInputControlContext()
        icc.addSlot()
        icc.configurationValue = cfg.descriptor.configurationValue
        xhciWriteContext(icc.dwords, to: input, offset: layout.inputControlOffset, contextSize: layout.contextSize)
        var slot = XHCISlotContext(dwords: xhciReadContext(from: pmm.identity(dev.outputPhys), offset: layout.deviceSlotOffset))
        slot.hub = true
        slot.numberOfPorts = d.numberOfPorts
        slot.ttThinkTime = dev.speed == XHCISpeed.high ? d.ttThinkTime : 0
        slot.multiTT = false // run single-TT (alternate setting 0)
        slot.slotState = 0
        slot.deviceAddress = 0
        xhciWriteContext(slot.dwords, to: input, offset: layout.inputSlotOffset, contextSize: layout.contextSize)
        Machine.dmaFence()
        do throws(USBError) {
            _ = try runCommand(XHCITRB.configureEndpoint(slot: dev.slot, inputContext: UInt64(dev.inputPhys)), "Configure Endpoint (hub)")
        } catch {
            xhciLogEvent("slot \(dev.slot): hub slot context: \(usbErrorName(error)); ports not used")
            return
        }
        dev.hub = h
        ep.sink = .hub(h)
        xhciLogEvent("slot \(dev.slot): hub at port \(dev.location), \(d.numberOfPorts) ports"
            + (d.superSpeed ? " (SuperSpeed)" : "") + ", "
            + (d.noPowerSwitching ? "no power switching" : d.perPortPower ? "per-port power" : "ganged power")
            + ", power-on to good \(d.powerOnToGoodMs) ms, tier \(depth + 1)"
            + (dev.speed == XHCISpeed.high ? ", TT think time \(d.ttThinkTimeBits) FS bit times" : ""))
        if h.portCount < Int(d.numberOfPorts) {
            xhciLogEvent("slot \(dev.slot): hub ports \(h.portCount + 1)-\(d.numberOfPorts) not used (route strings address 15)")
        }
        if depth + 1 >= usbHubMaxDepth {
            xhciLogEvent("slot \(dev.slot): hub at tier \(depth + 1): its devices would be past \(usbHubMaxDepth) tiers; ports not used")
            return
        }
        guard h.portCount >= 1 else { return }
        for p in 1...h.portCount {
            _ = try? controlTransfer(dev, usbReqHubSetPortFeature(port: UInt8(p), feature: USBHubFeature.portPower))
        }
        let start = ticks
        let settle = UInt64(max(d.powerOnToGoodMs, 20)) * timerHz / 1000 + 1
        _ = wait("hub power on", ticksAllowed: settle + timerHz) { ticks &- start >= settle }
        for p in 1...h.portCount {
            guard let s = hubPortStatus(dev, h, p) else { continue }
            hubClearChanges(dev, p, s)
            if s.connected { h.connectDue[p] = max(1, ticks &+ usbConnectDebounceTicks) }
        }
    }

    /// After a drain (main loop): the ports the hubs' status change
    /// endpoints flagged. Connection gone: its devices are removed;
    /// new connection: debounce, then serviceHubConnects.
    func serviceHubChanges() {
        hubChangesPending = false
        var hubs: [USBDevice] = []
        for case let d? in devices where d.hub != nil && !d.released && d.connected { hubs.append(d) }
        for dev in hubs {
            guard let h = dev.hub, !dev.released, dev.connected else { continue }
            let bits = h.pending
            h.pending = 0
            if bits & 1 != 0 { // the hub itself: local power, over-current
                if let b = try? controlTransfer(dev, usbReqHubGetStatus()), b.count >= 4 {
                    let change = UInt16(b[2]) | UInt16(b[3]) << 8
                    xhciLogEvent("hub slot \(dev.slot): hub status 0x\(hexDigits(UInt64(b[0]) | UInt64(b[1]) << 8, 4)) change 0x\(hexDigits(UInt64(change), 4))")
                    if change & 1 != 0 { _ = try? controlTransfer(dev, usbReqHubClearHubFeature(feature: USBHubFeature.cHubLocalPower)) }
                    if change & 2 != 0 { _ = try? controlTransfer(dev, usbReqHubClearHubFeature(feature: USBHubFeature.cHubOverCurrent)) }
                }
            }
            guard h.portCount >= 1 else { continue }
            for port in 1...h.portCount where bits & (1 << UInt32(port)) != 0 {
                guard dev.connected, !dev.released, let s = hubPortStatus(dev, h, port) else { break }
                h.changes += 1
                hubClearChanges(dev, port, s)
                xhciLogEvent("hub slot \(dev.slot) port \(port): status change, " + usbHubPortStatusText(s))
                var here: [USBDevice] = []
                for case let d? in devices where d.parentSlot == dev.slot && d.attach.parentID == dev.id && d.attach.hubPort == port {
                    here.append(d)
                }
                if !s.connected {
                    if h.connectDue[port] != 0 {
                        h.connectDue[port] = 0
                        xhciLogEvent("hub slot \(dev.slot) port \(port): gone before enumeration")
                    }
                    for d in here { h.disconnects += 1; removeDevice(d, "disconnected") }
                } else if s.connectionChanged {
                    for d in here { h.disconnects += 1; removeDevice(d, "replaced by a new connection") }
                    let first = h.connectDue[port] == 0
                    h.connectDue[port] = max(1, ticks &+ usbConnectDebounceTicks)
                    if first {
                        xhciLogEvent("hub slot \(dev.slot) port \(port): connected, enumerating in \(usbConnectDebounceTicks * 1000 / timerHz) ms")
                    }
                }
            }
        }
    }

    /// Once per tick (serviceConnects): hub ports whose new connection has
    /// been stable for the debounce time are reset and enumerated.
    func serviceHubConnects() {
        var hubs: [USBDevice] = []
        for case let d? in devices where d.hub != nil && !d.released && d.connected {
            if let h = d.hub, h.connectDue.contains(where: { $0 != 0 && ticks >= $0 }) { hubs.append(d) }
        }
        for dev in hubs {
            guard let h = dev.hub, h.portCount >= 1 else { continue }
            for port in 1...h.portCount where h.connectDue[port] != 0 && ticks >= h.connectDue[port] {
                h.connectDue[port] = 0
                guard running, dev.connected, !dev.released else { break }
                var taken = false
                for case let d? in devices where d.parentSlot == dev.slot && d.attach.parentID == dev.id
                    && d.attach.hubPort == port && !d.released { taken = true }
                if taken { continue }
                enumerateHubPort(dev, h, port)
            }
        }
    }

    /// Reset a hub port (PORT_RESET, wait for C_PORT_RESET, clear it, 10 ms
    /// recovery) and enumerate the device on it.
    func enumerateHubPort(_ dev: USBDevice, _ h: USBHub, _ port: Int) {
        guard usbHubRouteString(hubRoute: dev.attach.route, hubDepth: h.depth, port: port) != nil else {
            xhciLogEvent("hub slot \(dev.slot) port \(port): beyond \(usbHubMaxDepth) tiers; not enumerated")
            return
        }
        do throws(USBError) {
            _ = try controlTransfer(dev, usbReqHubSetPortFeature(port: UInt8(port), feature: USBHubFeature.portReset))
        } catch {
            xhciLogEvent("hub slot \(dev.slot) port \(port): PORT_RESET: \(usbErrorName(error))")
            return
        }
        var status: USBHubPortStatus? = nil
        var lastPoll: UInt64 = 0
        let done = wait("hub slot \(dev.slot) port \(port) reset", ticksAllowed: timerHz / 2 + 2) {
            if ticks == lastPoll { return false }
            lastPoll = ticks
            status = hubPortStatus(dev, h, port)
            guard let s = status else { return true }
            return (s.resetChanged && !s.resetting) || !s.connected
        }
        guard done, let s = status else { return }
        hubClearChanges(dev, port, s, keepConnection: true)
        guard s.connected, s.enabled else {
            xhciLogEvent("hub slot \(dev.slot) port \(port): not enabled after reset (" + usbHubPortStatusText(s) + ")")
            return
        }
        let start = ticks
        _ = wait("hub port reset recovery", ticksAllowed: timerHz) { ticks &- start >= timerHz / 50 + 1 }
        guard let at = usbHubChildAttach(hub: dev.attach, hubSlot: dev.slot, hubID: dev.id, hubDepth: h.depth,
                                         port: port, speed: s.speed) else { return }
        h.connects += 1
        connects += 1
        enumerateDevice(at)
    }

    /// `lsusb`: a hub's line and its ports.
    func hubLines(_ dev: USBDevice) -> [String] {
        guard let h = dev.hub else { return [] }
        let d = h.descriptor
        var out = ["  hub: \(d.numberOfPorts) ports, tier \(h.depth + 1), "
            + (d.noPowerSwitching ? "no power switching" : d.perPortPower ? "per-port power" : "ganged power")
            + ", power-on to good \(d.powerOnToGoodMs) ms; status reports \(h.reports), port changes \(h.changes), "
            + "connects \(h.connects), disconnects \(h.disconnects)"]
        if h.portCount >= 1 {
            var ports = "  hub ports:"
            for p in 1...h.portCount {
                let s = USBHubPortStatus(status: h.portStatus[p], change: 0, superSpeed: d.superSpeed)
                ports += " \(p) \(s.connected ? (s.enabled ? usbSpeedName(s.speed) : "connected") : "-");"
            }
            out.append(String(ports.dropLast()))
        }
        return out
    }
}
