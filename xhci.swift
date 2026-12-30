// USB1 (USB_ROADMAP.md): the xHCI host controller.
//
// Find the controller (PCI class 0C/03/30), map BAR0, read the capability
// registers, walk the extended capabilities (USB Legacy Support: BIOS
// handoff; Supported Protocol: which ports are USB 2 and which USB 3),
// halt and reset it, program CONFIG.MaxSlotsEn and the DCBAA (with the
// scratchpad buffer array in entry 0), then the command ring (CRCR) and
// interrupter 0's event ring (a one-segment ERST, ERDP) on lib/usb's ring
// layer, and Run. Commands are synchronous (`runCommand`: submit, ring
// doorbell 0, drain the event ring until its completion, bounded); the
// main loop drains the event ring too (`xhciPoll`, from pollEvents), with
// no allocation on the normal path. Polling only: no MSI-X until USB4.
//
// Single-threaded: everything here runs on CPU 0 (the main loop and the
// shell tasks are cooperative `.cpu(0)` tasks, task.swift), so a
// synchronous command, which never yields, can't interleave with the
// main loop's drain.
//
// No controller: xhciInit does nothing, and `usb` says so.
//
// Every wait is bounded by timer ticks (timerHz) and by a spin count, and
// logs instead of hanging. Driver events go to a small ring buffer
// (`usb log`), as the roadmap's Risks section suggests.
//
// Physical memory is identity-mapped, so a frame's pointer is its DMA
// address; every structure here fits in a 4 KiB frame (64-byte aligned,
// no 64 KiB crossing).

// MARK: Registers

/// Capability registers (offsets from BAR0).
enum XHCICap {
    static let capLength = 0x00 // 8 bits; HCIVERSION is the dword's top 16
    static let hcsParams1 = 0x04
    static let hcsParams2 = 0x08
    static let hcsParams3 = 0x0C
    static let hccParams1 = 0x10
    static let dbOff = 0x14
    static let rtsOff = 0x18
    static let hccParams2 = 0x1C
}

/// Operational registers (offsets from BAR0 + CAPLENGTH).
enum XHCIOp {
    static let usbCmd = 0x00
    static let usbSts = 0x04
    static let pageSize = 0x08
    static let dnCtrl = 0x14
    static let crcr = 0x18 // 64 bits
    static let dcbaap = 0x30 // 64 bits
    static let config = 0x38
    /// CRCR bits: Command Stop, Command Abort, Command Ring Running.
    static let crcrCommandAbort: UInt64 = 1 << 2
    static let crcrRunning: UInt64 = 1 << 3
    /// Port register set n (1-based) at portBase + 0x10 * (n - 1): PORTSC first.
    static let portBase = 0x400
}

enum XHCICmd {
    static let run: UInt32 = 1 << 0
    static let reset: UInt32 = 1 << 1
    static let interrupterEnable: UInt32 = 1 << 2
    static let hostSystemErrorEnable: UInt32 = 1 << 3
}

enum XHCISts {
    static let halted: UInt32 = 1 << 0
    static let hostSystemError: UInt32 = 1 << 2
    static let eventInterrupt: UInt32 = 1 << 3
    static let portChange: UInt32 = 1 << 4
    static let notReady: UInt32 = 1 << 11
    static let hostControllerError: UInt32 = 1 << 12
}

/// Interrupter register set n at runtime + 0x20 + 0x20 * n.
enum XHCIIntr {
    static let base = 0x20
    static let iman = 0x00 // IP (bit 0, write 1 to clear), IE (bit 1)
    static let imod = 0x04
    static let erstsz = 0x08
    static let erstba = 0x10 // 64 bits
    static let erdp = 0x18 // 64 bits; EHB is bit 3 (write 1 to clear)
}

/// PORTSC bits.
enum XHCIPort {
    static let connected: UInt32 = 1 << 0 // CCS
    static let enabled: UInt32 = 1 << 1 // PED (RW1C-like: writing 1 disables)
    static let overCurrent: UInt32 = 1 << 3 // OCA
    static let reset: UInt32 = 1 << 4 // PR
    static let linkStateShift: UInt32 = 5 // PLS, 4 bits
    static let power: UInt32 = 1 << 9 // PP
    static let speedShift: UInt32 = 10 // Port Speed, 4 bits
    static let indicatorMask: UInt32 = 3 << 14 // PIC
    /// CSC, PEC, WRC, OCC, PRC, PLC, CEC: write 1 to clear.
    static let changeBits: UInt32 = 0x7F << 17
    static let wakeBits: UInt32 = 7 << 25 // WCE, WDE, WOE
    static let deviceRemovable: UInt32 = 1 << 30

    /// The value to write back to change only what the caller ORs in:
    /// read-only and read/write bits kept, the write-1-to-clear ones (PED,
    /// the change bits) and PR/LWS zero.
    static func neutral(_ v: UInt32) -> UInt32 {
        v & (connected | overCurrent | 0xF << speedShift | 0xF << linkStateShift | power | indicatorMask | wakeBits)
    }
}

/// Extended capability IDs.
enum XHCIExtCap {
    static let legacySupport: UInt8 = 1
    static let supportedProtocol: UInt8 = 2
}

// MARK: Decoding (pure)

/// One Protocol Speed ID from a Supported Protocol capability.
struct XHCISpeedID {
    var value: UInt8 // PSIV, what PORTSC's speed field holds
    var exponent: UInt8 // PSIE: 0 b/s, 1 Kb/s, 2 Mb/s, 3 Gb/s
    var mantissa: UInt16 // PSIM

    var name: String {
        let unit = ["b/s", "Kb/s", "Mb/s", "Gb/s"][Int(exponent & 3)]
        return "\(mantissa) \(unit)"
    }
}

/// A Supported Protocol capability: a range of root ports speaking one USB
/// major version.
struct XHCIProtocol {
    var major: UInt8
    var minor: UInt8
    var firstPort: Int // 1-based
    var portCount: Int
    var slotType: UInt8
    var speeds: [XHCISpeedID]

    func contains(_ port: Int) -> Bool { port >= firstPort && port < firstPort + portCount }

    /// "2.0", "3.1" (minor is BCD: 0x10 = .1).
    var version: String { "\(major).\(minor >> 4)\(minor & 0xF == 0 ? "" : String(minor & 0xF))" }
}

/// PORTSC's speed field, by the protocol's own speed IDs when it lists
/// them, else the default IDs (xHCI 1.2 table 7-13).
func xhciSpeedName(_ id: UInt8, _ proto: XHCIProtocol?) -> String {
    if let p = proto, let s = p.speeds.first(where: { $0.value == id }) { return s.name }
    switch id {
    case 0: return "-"
    case 1: return "full-speed"
    case 2: return "low-speed"
    case 3: return "high-speed"
    case 4: return "super-speed"
    case 5: return "super-speed+"
    default: return "speed \(id)"
    }
}

/// PORTSC's link state (PLS).
func xhciLinkStateName(_ pls: UInt32) -> String {
    switch pls {
    case 0: return "U0"
    case 1: return "U1"
    case 2: return "U2"
    case 3: return "U3"
    case 4: return "Disabled"
    case 5: return "RxDetect"
    case 6: return "Inactive"
    case 7: return "Polling"
    case 8: return "Recovery"
    case 9: return "HotReset"
    case 10: return "Compliance"
    case 11: return "TestMode"
    case 15: return "Resume"
    default: return "PLS\(pls)"
    }
}

/// One port's PORTSC, decoded: "connected enabled power high-speed U0 (portsc 0x...)".
func xhciPortStatus(_ v: UInt32, _ proto: XHCIProtocol?) -> String {
    var parts: [String] = []
    parts.append(v & XHCIPort.connected != 0 ? "connected" : "empty")
    if v & XHCIPort.enabled != 0 { parts.append("enabled") }
    parts.append(v & XHCIPort.power != 0 ? "power" : "no-power")
    if v & XHCIPort.reset != 0 { parts.append("resetting") }
    if v & XHCIPort.overCurrent != 0 { parts.append("over-current") }
    if v & XHCIPort.connected != 0 { parts.append(xhciSpeedName(UInt8((v >> XHCIPort.speedShift) & 0xF), proto)) }
    parts.append("link " + xhciLinkStateName((v >> XHCIPort.linkStateShift) & 0xF))
    var changes: [String] = []
    let names = ["CSC", "PEC", "WRC", "OCC", "PRC", "PLC", "CEC"]
    for (i, n) in names.enumerated() where v & (1 << UInt32(17 + i)) != 0 { changes.append(n) }
    if !changes.isEmpty { parts.append("changed " + changes.joined(separator: ",")) }
    return parts.joined(separator: " ") + " (portsc 0x\(hexDigits(UInt64(v), 8)))"
}

/// Walk the extended capability list starting at `first` (bytes from BAR0;
/// HCCPARAMS1.xECP * 4), reading dwords through `read32`. Device data: the
/// walk stops at a pointer past `limit` (the BAR size) and after 64
/// entries. Returns (id, offset) pairs.
func xhciWalkExtCaps(first: Int, limit: Int, _ read32: (Int) -> UInt32) -> [(id: UInt8, offset: Int)] {
    var caps: [(id: UInt8, offset: Int)] = []
    var offset = first
    while offset != 0 && offset + 4 <= limit && caps.count < 64 {
        let header = read32(offset)
        caps.append((id: UInt8(truncatingIfNeeded: header), offset: offset))
        let next = Int((header >> 8) & 0xFF) * 4
        if next == 0 { break }
        offset += next
    }
    return caps
}

/// A Supported Protocol capability at `offset`: nil if its fields are
/// impossible (no ports, a range outside 1...maxPorts, more speed IDs than
/// fit before `limit`).
func xhciParseProtocol(at offset: Int, limit: Int, maxPorts: Int, _ read32: (Int) -> UInt32) -> XHCIProtocol? {
    guard offset + 16 <= limit else { return nil }
    let d0 = read32(offset), d2 = read32(offset + 8), d3 = read32(offset + 12)
    let first = Int(d2 & 0xFF), count = Int((d2 >> 8) & 0xFF), psic = Int(d2 >> 28)
    guard first >= 1, count >= 1, first + count - 1 <= maxPorts, offset + 16 + 4 * psic <= limit else { return nil }
    var speeds: [XHCISpeedID] = []
    for i in 0..<psic {
        let p = read32(offset + 16 + 4 * i)
        speeds.append(XHCISpeedID(value: UInt8(p & 0xF), exponent: UInt8((p >> 4) & 3), mantissa: UInt16(p >> 16)))
    }
    return XHCIProtocol(major: UInt8(d0 >> 24), minor: UInt8((d0 >> 16) & 0xFF), firstPort: first, portCount: count,
                        slotType: UInt8(d3 & 0x1F), speeds: speeds)
}

// MARK: Event log

/// The driver's event log: the last `capacity` lines, oldest first, each
/// stamped with the tick count. Shared by CPUs (the shell may read it on
/// any), so behind a spinlock; lines are built before it is taken.
struct XHCILog {
    static let capacity = 128
    var lines: [String] = []
    var next = 0 // where the next line goes once full
    var total = 0 // lines ever logged
    var lock = SpinLock()
}

var xhciLog = XHCILog()

func xhciLogEvent(_ text: String) {
    let line = "[\(ticks)] " + text
    let flags = xhciLog.lock.acquireIRQ()
    if xhciLog.lines.count < XHCILog.capacity {
        xhciLog.lines.append(line)
    } else {
        xhciLog.lines[xhciLog.next] = line
        xhciLog.next = (xhciLog.next + 1) % XHCILog.capacity
    }
    xhciLog.total += 1
    xhciLog.lock.releaseIRQ(flags)
}

/// `usb log`: the ring's lines, oldest first.
func xhciLogLines() -> [String] {
    let flags = xhciLog.lock.acquireIRQ()
    var out: [String] = []
    let n = xhciLog.lines.count
    for i in 0..<n { out.append(xhciLog.lines[(xhciLog.next + i) % n]) }
    let dropped = xhciLog.total - n
    xhciLog.lock.releaseIRQ(flags)
    if dropped > 0 { out.insert("(\(dropped) older lines dropped)", at: 0) }
    return out.isEmpty ? ["usb log: empty"] : out
}

// MARK: The controller

final class XHCIController {
    let pci: PCIDevice
    let barPhys: UInt64
    let barSize: Int
    /// BAR0 mapped (capability registers).
    let base: UnsafeMutableRawPointer
    let op: UnsafeMutableRawPointer
    let runtime: UnsafeMutableRawPointer
    let doorbells: UnsafeMutableRawPointer

    // Capability registers.
    let capLength: Int
    let version: UInt16
    let hcsParams1: UInt32, hcsParams2: UInt32, hcsParams3: UInt32
    let hccParams1: UInt32, hccParams2: UInt32
    var maxSlots: Int { Int(hcsParams1 & 0xFF) }
    var maxInterrupters: Int { Int((hcsParams1 >> 8) & 0x7FF) }
    var maxPorts: Int { Int(hcsParams1 >> 24) }
    /// Max Scratchpad Buffers (Hi << 5 | Lo).
    var scratchpadCount: Int { Int((hcsParams2 >> 21) & 0x1F) << 5 | Int(hcsParams2 >> 27) }
    /// Event Ring Segment Table Max: the ERST may have 2^this entries.
    var erstMax: Int { Int((hcsParams2 >> 4) & 0xF) }
    var ac64: Bool { hccParams1 & 1 != 0 }
    /// Port power control: ports have power switches (PP is writable).
    var portPowerControl: Bool { hccParams1 & (1 << 3) != 0 }
    /// Device and input context entries: 64 bytes with CSZ, else 32.
    var contextSize: Int { hccParams1 & (1 << 2) != 0 ? 64 : 32 }
    var extCapOffset: Int { Int(hccParams1 >> 16) * 4 }

    // Extended capabilities.
    var protocols: [XHCIProtocol] = []
    var legacy = "none"

    // Bring-up state.
    /// The page size the controller uses (PAGESIZE: bit n = 2^(n+12)).
    var pageSize = 0
    var slotsEnabled = 0
    var dcbaaPhys: UInt = 0
    var scratchArrayPhys: UInt = 0
    var scratchArrayFrames = 0
    var scratchBuffers: [UInt] = []
    var state = "probed"
    var ok = false

    // Rings (USB1): the command ring and interrupter 0's event ring, each
    // one 4 KiB frame of 256 TRBs; the one-entry ERST sits in the DCBAA's
    // frame past its entries.
    var commandRing: XHCIProducerRing? = nil
    var eventRing: XHCIEventRing? = nil
    var erstPhys: UInt = 0
    /// R/S set and HCH clear: rings live, commands and the drain allowed.
    var running = false
    /// The command `runCommand` waits for, and its completion once drained.
    var pendingCommand: UInt64 = 0
    var pendingCompletion: XHCICommandCompletionEvent? = nil
    /// Re-entrancy guard for drainEvents.
    var draining = false
    /// USB4: interrupter 0 raises MSI-X (Vector.usb); else polled.
    var msix = false

    // Counters (`usb`).
    var commandsSubmitted = 0
    var commandsCompleted = 0
    var commandTimeouts = 0
    var eventsHandled = 0
    var transferEvents = 0
    var portEvents = 0
    var controllerEvents = 0
    /// Command completions and transfer events that match nothing in flight.
    var strayEvents = 0
    /// Event TRB types the driver doesn't handle.
    var unknownEvents = 0
    /// Root ports (bit n = port n) with a Port Status Change event not yet serviced.
    var portChangesPending: UInt64 = 0

    // Devices (USB2), indexed by slot id (0 unused); sized once at bring-up.
    var devices: [USBDevice?] = []
    /// The synchronous control transfer in progress, if any.
    var control = USBControlWait()
    /// The synchronous bulk transfer in progress, if any (USB8).
    var bulk = USBBulkWait()
    /// USB8: a hub's status change endpoint reported; serviceHubChanges acts.
    var hubChangesPending = false
    /// An interrupt endpoint needs recovery (USB3; serviceRecovery).
    var recoveryPending = false

    // Hotplug and controller recovery (USB6, xhci_hotplug.swift).
    /// Per root port (index = port): the tick at which a new connection is
    /// enumerated (debounce), 0 when none is waiting.
    var connectDue: [UInt64] = []
    /// Slots disabled by a teardown: their late Transfer Events are
    /// swallowed, not counted stray, until Enable Slot hands them out again.
    var retiredSlots: [Bool] = []
    /// A controller reset the main loop must do (why), from an error seen
    /// in the event path or a failed command.
    var resetPending: String? = nil
    /// USBSTS checked for HSE/HCE once per tick (poll).
    var lastStatusCheck: UInt64 = 0
    /// Automatic resets in the current window (repeated errors give up).
    var recentResets = 0
    var recentResetsSince: UInt64 = 0
    // Counters (`usb`).
    var connects = 0
    var disconnects = 0
    var devicesFreed = 0
    var framesFreed = 0
    var controllerResets = 0

    init?(_ dev: PCIDevice) {
        pci = dev
        guard let bar = dev.bars.first, !bar.isIO, bar.address != 0, bar.size >= 0x1000, bar.size <= 1 << 24 else {
            xhciLogEvent("\(dev.location): BAR0 unusable")
            return nil
        }
        guard let b = mapMMIO(UInt(bar.address), Int(bar.size)) else {
            xhciLogEvent("\(dev.location): can't map BAR0")
            return nil
        }
        barPhys = bar.address
        barSize = Int(bar.size)
        dev.enable(memory: true, busMaster: true)
        let size = Int(bar.size)
        // CAPLENGTH and HCIVERSION as one dword: some controllers (QEMU's
        // among them) answer only 32-bit reads there (a 16-bit read of
        // HCIVERSION gives 0).
        let capDword = Machine.mmioRead32(b + XHCICap.capLength)
        let capLen = Int(capDword & 0xFF)
        let params1 = Machine.mmioRead32(b + XHCICap.hcsParams1)
        let dbOff = Int(Machine.mmioRead32(b + XHCICap.dbOff) & ~3)
        let rtsOff = Int(Machine.mmioRead32(b + XHCICap.rtsOff) & ~0x1F)
        // Device data: every register block must lie inside the BAR.
        guard capLen >= 0x20, capLen + XHCIOp.portBase + 0x10 * Int(params1 >> 24) <= size,
              dbOff >= 0x20, dbOff + 4 * 256 <= size, rtsOff >= 0x20, rtsOff + 0x20 + 0x20 <= size else {
            xhciLogEvent("\(dev.location): register layout outside BAR0 (caplength \(capLen))")
            return nil
        }
        base = b
        capLength = capLen
        version = UInt16(capDword >> 16)
        hcsParams1 = params1
        hcsParams2 = Machine.mmioRead32(b + XHCICap.hcsParams2)
        hcsParams3 = Machine.mmioRead32(b + XHCICap.hcsParams3)
        hccParams1 = Machine.mmioRead32(b + XHCICap.hccParams1)
        hccParams2 = Machine.mmioRead32(b + XHCICap.hccParams2)
        op = b + capLen
        runtime = b + rtsOff
        doorbells = b + dbOff
    }

    // MARK: Register access

    func opRead(_ offset: Int) -> UInt32 { Machine.mmioRead32(op + offset) }
    func opWrite(_ offset: Int, _ value: UInt32) { Machine.mmioWrite32(op + offset, value) }
    /// 64-bit registers as two dword writes, low then high.
    func opWrite64(_ offset: Int, _ value: UInt64) {
        Machine.mmioWrite32(op + offset, UInt32(truncatingIfNeeded: value))
        Machine.mmioWrite32(op + offset + 4, UInt32(truncatingIfNeeded: value >> 32))
    }
    func opRead64(_ offset: Int) -> UInt64 {
        UInt64(Machine.mmioRead32(op + offset)) | UInt64(Machine.mmioRead32(op + offset + 4)) << 32
    }
    var status: UInt32 { opRead(XHCIOp.usbSts) }
    /// Interrupter 0's registers.
    func intrRead(_ offset: Int) -> UInt32 { Machine.mmioRead32(runtime + XHCIIntr.base + offset) }
    func intrWrite(_ offset: Int, _ value: UInt32) { Machine.mmioWrite32(runtime + XHCIIntr.base + offset, value) }
    func intrWrite64(_ offset: Int, _ value: UInt64) {
        Machine.mmioWrite32(runtime + XHCIIntr.base + offset, UInt32(truncatingIfNeeded: value))
        Machine.mmioWrite32(runtime + XHCIIntr.base + offset + 4, UInt32(truncatingIfNeeded: value >> 32))
    }
    /// Doorbell `slot` (0 = the command ring) with `target` (a DCI for a device).
    func ringDoorbell(_ slot: Int, _ target: UInt32) {
        Machine.compilerBarrier() // the TRBs before the doorbell
        Machine.mmioWrite32(doorbells + 4 * slot, target)
    }
    func portSC(_ port: Int) -> UInt32 { opRead(XHCIOp.portBase + 0x10 * (port - 1)) }
    func setPortSC(_ port: Int, _ value: UInt32) { opWrite(XHCIOp.portBase + 0x10 * (port - 1), value) }
    func protocolOf(_ port: Int) -> XHCIProtocol? { protocols.first { $0.contains(port) } }

    /// Spin until `done` or `ticksAllowed` timer ticks pass (and at most
    /// 2^26 spins, should the timer stall). Logs a timeout and returns false.
    func wait(_ what: String, ticksAllowed: UInt64, _ done: () -> Bool) -> Bool {
        let start = ticks
        var spins = 0
        while !done() {
            spins += 1
            if ticks &- start > ticksAllowed || spins > 1 << 26 {
                xhciLogEvent("timeout: \(what) (after \(ticks &- start) ticks, usbsts 0x\(hexDigits(UInt64(status), 8)))")
                return false
            }
            Machine.pause()
        }
        return true
    }

    // MARK: Bring-up

    func bringUp() {
        xhciLogEvent("\(pci.location) \(hexDigits(UInt64(pci.vendorID), 4)):\(hexDigits(UInt64(pci.deviceID), 4)) xHCI "
            + "\(versionString), \(maxSlots) slots, \(maxPorts) ports, \(maxInterrupters) interrupters, "
            + "context \(contextSize), scratchpads \(scratchpadCount), ac64 \(ac64 ? 1 : 0)")
        readExtendedCapabilities()
        guard haltAndReset() else { state = "reset failed"; return }
        guard setupDeviceContexts() else { state = "out of memory"; return }
        powerPorts()
        guard setupRings() else { state = "rings failed"; return }
        ok = true
        state = "running"
        noOpCheck()
        devices = [USBDevice?](repeating: nil, count: slotsEnabled + 1)
        retiredSlots = [Bool](repeating: false, count: slotsEnabled + 1)
        connectDue = [UInt64](repeating: 0, count: maxPorts + 1)
        enumeratePorts()
        enableInterrupts()
        let connected = (1...max(maxPorts, 1)).filter { maxPorts > 0 && portSC($0) & XHCIPort.connected != 0 }
        xhciLogEvent("ready: \(state); connected ports \(connected.map { String($0) }.joined(separator: ","))")
    }

    var versionString: String { "\(version >> 8).\(hexDigits(UInt64(version & 0xFF), 2))" }

    /// USB Legacy Support (BIOS handoff) and Supported Protocol.
    func readExtendedCapabilities() {
        let caps = xhciWalkExtCaps(first: extCapOffset, limit: barSize) { Machine.mmioRead32(base + $0) }
        for cap in caps {
            switch cap.id {
            case XHCIExtCap.legacySupport: biosHandoff(at: cap.offset)
            case XHCIExtCap.supportedProtocol:
                if let p = xhciParseProtocol(at: cap.offset, limit: barSize, maxPorts: maxPorts, { Machine.mmioRead32(base + $0) }) {
                    protocols.append(p)
                    xhciLogEvent("protocol USB \(p.version): ports \(p.firstPort)-\(p.firstPort + p.portCount - 1), "
                        + "slot type \(p.slotType), \(p.speeds.count) speed IDs"
                        + (p.speeds.isEmpty ? "" : " (" + p.speeds.map { "\($0.value)=\($0.name)" }.joined(separator: ", ") + ")"))
                } else {
                    xhciLogEvent("malformed Supported Protocol capability at 0x\(hexDigits(UInt64(cap.offset), 4))")
                }
            default:
                xhciLogEvent("extended capability \(cap.id) at 0x\(hexDigits(UInt64(cap.offset), 4))")
            }
        }
    }

    /// Take the controller from the firmware: set the OS-owned semaphore,
    /// wait (up to a second) for the BIOS-owned one to clear, then turn the
    /// SMIs off. A firmware that never lets go is overridden, and logged.
    func biosHandoff(at offset: Int) {
        let sem = base + offset
        let biosOwned: UInt32 = 1 << 16, osOwned: UInt32 = 1 << 24
        let v = Machine.mmioRead32(sem)
        if v & biosOwned != 0 {
            Machine.mmioWrite32(sem, v | osOwned)
            if wait("BIOS handoff", ticksAllowed: timerHz, { Machine.mmioRead32(sem) & biosOwned == 0 }) {
                legacy = "handed off by the BIOS"
            } else {
                Machine.mmioWrite32(sem, (Machine.mmioRead32(sem) & ~biosOwned) | osOwned)
                legacy = "BIOS did not release it (taken)"
            }
        } else {
            Machine.mmioWrite32(sem, v | osOwned)
            legacy = "OS-owned (no BIOS)"
        }
        // USBLEGCTLSTS: SMI enables off (keeping reserved bits), the
        // write-1-to-clear SMI events acknowledged.
        let ctl = sem + 4
        let disableMask: UInt32 = (0x7 << 1) | (0xFF << 5) | (0x7 << 17)
        Machine.mmioWrite32(ctl, (Machine.mmioRead32(ctl) & disableMask) | (0x7 << 29))
        xhciLogEvent("legacy support at 0x\(hexDigits(UInt64(offset), 4)): \(legacy)")
    }

    /// Stop (R/S clear, wait for HCH), reset (HCRST, wait for it and CNR
    /// to clear). False, logged, if the controller doesn't comply.
    func haltAndReset() -> Bool {
        guard wait("controller ready (CNR) before reset", ticksAllowed: timerHz, { status & XHCISts.notReady == 0 }) else { return false }
        if status & XHCISts.halted == 0 {
            opWrite(XHCIOp.usbCmd, opRead(XHCIOp.usbCmd) & ~(XHCICmd.run | XHCICmd.interrupterEnable))
            guard wait("halt (HCH)", ticksAllowed: timerHz / 10 + 2, { status & XHCISts.halted != 0 }) else { return false }
        }
        opWrite(XHCIOp.usbCmd, XHCICmd.reset)
        guard wait("reset (HCRST)", ticksAllowed: timerHz, { opRead(XHCIOp.usbCmd) & XHCICmd.reset == 0 }),
              wait("ready after reset (CNR)", ticksAllowed: timerHz, { status & XHCISts.notReady == 0 }) else { return false }
        xhciLogEvent("reset: usbcmd 0x\(hexDigits(UInt64(opRead(XHCIOp.usbCmd)), 8)) usbsts 0x\(hexDigits(UInt64(status), 8))")
        return true
    }

    /// A zeroed frame, or nil (logged). Without AC64 it must be below 4 GiB.
    func dmaFrames(_ count: Int, _ what: String) -> UInt? {
        guard let phys = pmm.allocate(count: count) else {
            xhciLogEvent("out of memory for \(what)")
            return nil
        }
        if !ac64 && UInt64(phys) + UInt64(count * frameSize) > 1 << 32 {
            xhciLogEvent("\(what) above 4 GiB and the controller has no 64-bit addressing")
            pmm.free(phys, count: count)
            return nil
        }
        pmm.identity(phys).initializeMemory(as: UInt8.self, repeating: 0, count: count * frameSize)
        return phys
    }

    /// CONFIG.MaxSlotsEn, the DCBAA, and the scratchpad buffers in its
    /// entry 0 (the array and each buffer page-aligned; only the 4 KiB page
    /// size is supported, which every controller offers).
    func setupDeviceContexts() -> Bool {
        let pages = opRead(XHCIOp.pageSize) & 0xFFFF
        pageSize = pages & 1 != 0 ? 4096 : 0
        slotsEnabled = maxSlots
        opWrite(XHCIOp.config, (opRead(XHCIOp.config) & ~0xFF) | UInt32(slotsEnabled))
        // (MaxSlotsEn + 1) 64-bit entries: at most 2 KiB, one frame.
        guard let dcbaa = dmaFrames(1, "DCBAA") else { return false }
        dcbaaPhys = dcbaa
        let count = scratchpadCount
        if count > 0 {
            guard pageSize == 4096 else {
                xhciLogEvent("scratchpads need page size 4 KiB; PAGESIZE 0x\(hexDigits(UInt64(pages), 4))")
                return false
            }
            scratchArrayFrames = (count * 8 + frameSize - 1) / frameSize
            guard let array = dmaFrames(scratchArrayFrames, "scratchpad array") else { return false }
            scratchArrayPhys = array
            let entries = pmm.identity(array).assumingMemoryBound(to: UInt64.self)
            for i in 0..<count {
                guard let buf = dmaFrames(1, "scratchpad buffer") else { return false }
                scratchBuffers.append(buf)
                entries[i] = UInt64(buf)
            }
            pmm.identity(dcbaa).assumingMemoryBound(to: UInt64.self)[0] = UInt64(array)
        }
        Machine.dmaFence()
        opWrite64(XHCIOp.dcbaap, UInt64(dcbaa))
        let back = opRead64(XHCIOp.dcbaap)
        xhciLogEvent("MaxSlotsEn \(slotsEnabled), DCBAA at 0x\(hexDigits(UInt64(dcbaa), 8))"
            + (back == UInt64(dcbaa) ? "" : " (reads back 0x\(hexDigits(back, 8))!)")
            + ", \(count) scratchpad buffers" + (count > 0 ? " (array at 0x\(hexDigits(UInt64(scratchArrayPhys), 8)))" : ""))
        return back == UInt64(dcbaa)
    }

    /// With port power control, the ports start unpowered after a reset:
    /// power them (PP), leaving every write-1-to-clear bit alone.
    func powerPorts() {
        guard portPowerControl, maxPorts > 0 else { return }
        var powered = 0
        for p in 1...maxPorts {
            let v = portSC(p)
            if v & XHCIPort.power == 0 {
                setPortSC(p, XHCIPort.neutral(v) | XHCIPort.power)
                powered += 1
            }
        }
        if powered > 0 { xhciLogEvent("powered \(powered) ports (PPC)") }
    }

    /// The command ring (CRCR), interrupter 0's event ring (a one-entry
    /// ERST, ERSTSZ, ERDP, then ERSTBA, which the controller acts on), and
    /// Run. Polling: IMAN.IE stays clear and USBCMD.INTE off (MSI-X on
    /// vector 0x52 is USB4). False, logged, and the controller left halted
    /// if memory or the controller fails.
    func setupRings() -> Bool {
        guard let cmdPhys = dmaFrames(1, "command ring") else { return false }
        guard let evPhys = dmaFrames(1, "event ring") else { pmm.free(cmdPhys, count: 1); return false }
        guard let cm = XHCIRingMemory(base: pmm.identity(cmdPhys), physical: UInt64(cmdPhys)),
              let em = XHCIRingMemory(base: pmm.identity(evPhys), physical: UInt64(evPhys)),
              let ev = XHCIEventRing(memory: em) else {
            xhciLogEvent("ring memory rejected (alignment)")
            return false
        }
        commandRing = XHCIProducerRing(memory: cm)
        eventRing = ev
        // The DCBAA has at most 256 8-byte entries: its frame's upper half is free.
        erstPhys = dcbaaPhys + 0x800
        guard startRings() else { return false }
        xhciLogEvent("rings: command 0x\(hexDigits(UInt64(cmdPhys), 8)), event 0x\(hexDigits(UInt64(evPhys), 8)) "
            + "(\(em.trbCount) TRBs, ERST 0x\(hexDigits(UInt64(erstPhys), 8))); running, usbsts 0x\(hexDigits(UInt64(status), 8))")
        return true
    }

    /// Program the rings (as they are now: fresh, or reset after a
    /// controller reset) into the controller and Run: the ERST entry, CRCR,
    /// ERSTSZ, ERDP, then ERSTBA (which arms the event ring), IMAN with IE
    /// off, R/S. False, logged, if HCH doesn't clear.
    func startRings() -> Bool {
        guard let cmd = commandRing, let ev = eventRing else { return false }
        ev.writeERSTEntry(at: pmm.identity(erstPhys))
        Machine.dmaFence()
        opWrite64(XHCIOp.crcr, cmd.dequeuePointerForHardware)
        intrWrite(XHCIIntr.erstsz, (intrRead(XHCIIntr.erstsz) & ~0xFFFF) | 1)
        intrWrite64(XHCIIntr.erdp, ev.erdpValue(clearBusy: false))
        intrWrite64(XHCIIntr.erstba, UInt64(erstPhys))
        intrWrite(XHCIIntr.iman, 1) // IP acknowledged, IE off
        opWrite(XHCIOp.usbCmd, (opRead(XHCIOp.usbCmd) & ~XHCICmd.interrupterEnable) | XHCICmd.run)
        guard wait("run (HCH clear)", ticksAllowed: timerHz / 10 + 2, { status & XHCISts.halted == 0 }) else { return false }
        running = true
        return true
    }

    /// USB4: MSI-X on Vector.usb (0x52), aimed at this CPU (CPU 0: xhciInit
    /// runs there, as does everything USB). The handler (`xhciInterrupt`)
    /// only acknowledges and sets a flag; the hlt in the main loop's idle
    /// step wakes on it and pollEvents drains the ring, so a report no
    /// longer waits for the next timer tick. Interrupter 0: IMOD 250 us,
    /// IMAN.IE, then USBCMD.INTE. Without MSI-X (or x2APIC, which the EOI
    /// needs, like virtio's) the ring stays polled from the main loop.
    func enableInterrupts() {
        guard running else { return }
        if msix { // after a controller reset: the PCI MSI-X setup survives HCRST
            intrWrite(XHCIIntr.imod, xhciIMODInterval)
            intrWrite(XHCIIntr.iman, 3)
            opWrite(XHCIOp.usbCmd, opRead(XHCIOp.usbCmd) | XHCICmd.interrupterEnable)
            drainEvents()
            return
        }
        guard x2apicEnabled, pciEnableMSIX(pci, vector: Vector.usb, apicID: apicID()) else {
            xhciLogEvent("interrupts: no MSI-X\(x2apicEnabled ? "" : " (no x2APIC)"); event ring polled")
            return
        }
        xhciIRQIman = runtime + XHCIIntr.base + XHCIIntr.iman
        xhciIRQStatus = op + XHCIOp.usbSts
        intrWrite(XHCIIntr.imod, xhciIMODInterval) // IMODI in 250 ns units; IMODC 0
        msix = true
        intrWrite(XHCIIntr.iman, 3) // IP acknowledged, IE on
        opWrite(XHCIOp.usbCmd, opRead(XHCIOp.usbCmd) | XHCICmd.interrupterEnable)
        drainEvents() // anything that arrived before IE: the next event interrupts
        xhciLogEvent("interrupts: MSI-X vector 0x\(hexDigits(UInt64(Vector.usb), 2)) to APIC \(apicID()), "
            + "IMOD \(Int(xhciIMODInterval) / 4) us")
    }

    /// The first command: a No-Op, run to completion (USB1's test).
    func noOpCheck() {
        do throws(USBError) {
            _ = try runCommand(XHCITRB.noOpCommand(), "No-Op")
            xhciLogEvent("No-Op command: completed (Success)")
        } catch {
            xhciLogEvent("No-Op command failed: \(usbErrorName(error))")
        }
    }

    // MARK: Commands and events

    /// Submits one command TRB, rings doorbell 0 and drains the event ring
    /// until its Command Completion Event (at most a second). Returns the
    /// completion on Success; otherwise throws its code as a USBError
    /// (`.timeout` if none came: the command ring is then aborted).
    func runCommand(_ trb: XHCITRB, _ what: String) throws(USBError) -> XHCICommandCompletionEvent {
        guard running, commandRing != nil else { throw .badDevice }
        guard let at = commandRing!.enqueue(trb) else {
            xhciLogEvent("command ring full: \(what)")
            throw .resource
        }
        commandsSubmitted += 1
        pendingCommand = at
        pendingCompletion = nil
        ringDoorbell(0, 0)
        let done = wait("command \(what)", ticksAllowed: timerHz) {
            drainEvents()
            return pendingCompletion != nil
        }
        pendingCommand = 0
        guard done, let c = pendingCompletion else {
            commandTimeouts += 1
            abortCommandRing()
            checkControllerStatus("command \(what) timed out")
            throw .timeout
        }
        pendingCompletion = nil
        if let e = c.error {
            xhciLogEvent("command \(what): \(usbErrorName(e)) (code \(c.code), slot \(c.slot))")
            throw e
        }
        return c
    }

    /// After a command timed out: Command Abort (CRCR.CA), wait for the
    /// ring to stop, and take the completions it produces.
    func abortCommandRing() {
        opWrite64(XHCIOp.crcr, XHCIOp.crcrCommandAbort)
        _ = wait("command ring abort", ticksAllowed: timerHz) {
            drainEvents()
            return opRead64(XHCIOp.crcr) & XHCIOp.crcrRunning == 0
        }
        drainEvents()
    }

    /// Pops every event the controller has written and dispatches it, then
    /// moves ERDP (clearing EHB). No allocation on the normal path (logging
    /// is for errors and port changes). Not re-entrant: a nested call (a
    /// handler that waits) returns at once.
    func drainEvents() {
        guard running, !draining, eventRing != nil else { return }
        draining = true
        // An interrupt set EHB: ERDP must be written (EHB cleared) even if
        // a synchronous drain already took its events.
        let interrupted = xhciIRQPending
        xhciIRQPending = false
        var n = 0
        while let t = eventRing!.pop() {
            n += 1
            handleEvent(xhciDecodeEvent(t))
            if n & 63 == 0 { // keep ERDP moving during a long burst
                Machine.compilerBarrier()
                intrWrite64(XHCIIntr.erdp, eventRing!.erdpValue(clearBusy: false))
            }
        }
        if n > 0 || interrupted {
            eventsHandled += n
            Machine.compilerBarrier() // the event reads before ERDP
            intrWrite64(XHCIIntr.erdp, eventRing!.erdpValue())
            // Acknowledge the interrupt state the events raised (IMAN.IP,
            // USBSTS.EINT; both write-1-to-clear). IE stays as it is: on
            // with MSI-X, off while polled.
            intrWrite(XHCIIntr.iman, msix ? 3 : 1)
            opWrite(XHCIOp.usbSts, XHCISts.eventInterrupt)
        }
        draining = false
    }

    func handleEvent(_ e: XHCIEvent) {
        switch e {
        case .commandCompletion(let c):
            // Command Ring Stopped (after an abort) points at the next,
            // unexecuted TRB: nothing completed there.
            if c.code == 24 { return }
            if commandRing!.complete(trbPhysical: c.commandPointer) {
                commandsCompleted += 1
                if c.commandPointer == pendingCommand { pendingCompletion = c }
            } else {
                strayEvents += 1
                xhciLogEvent("stray command completion 0x\(hexDigits(c.commandPointer, 8)) code \(c.code)")
            }
        case .transfer(let x):
            transferEvents += 1
            handleTransfer(x)
        case .portStatusChange(let port, _):
            portEvents += 1
            if port >= 1 && Int(port) <= maxPorts && port < 64 { portChangesPending |= 1 << UInt64(port) }
        case .hostController(let code):
            controllerEvents += 1
            let name = xhciCompletionError(code).map { usbErrorName($0) } ?? "Success"
            xhciLogEvent("host controller event: code \(code) (\(name))")
            // Any error (Event Ring Full, Event Lost, ...): events may have
            // been dropped and the rings can't be trusted. Reset (USB6).
            if code != 1 { requestReset("host controller event code \(code) (\(name))") }
        case .other(let type):
            unknownEvents += 1
            xhciLogEvent("unhandled event TRB type \(type)")
        }
    }

    /// A Transfer Event: EP0's synchronous control transfer, an interrupt
    /// endpoint's report (USB3), else stray.
    func handleTransfer(_ x: XHCITransferEvent) {
        if handleControlEvent(x) || handleReport(x) || handleBulkEvent(x) { return }
        // Stop Endpoint ends the TRB in progress with Stopped: expected.
        if x.code == 26 || x.code == 27 { return }
        // A device torn down (USB6): its last events, not strays.
        if Int(x.slot) < retiredSlots.count && retiredSlots[Int(x.slot)] { return }
        if let d = device(x.slot), d.released || !d.connected { return }
        strayEvents += 1
        xhciLogEvent("stray transfer event: slot \(x.slot) ep \(x.endpoint) code \(x.code)")
    }

    /// The main loop's share (pollEvents): drain, then the work the event
    /// handlers deferred.
    func poll() {
        guard running else { return }
        drainEvents()
        usbPointerFlush()
        if !usbKeyboards.isEmpty { keyboardPoll() } // USB5: typematic repeat, LEDs
        if portChangesPending != 0 { servicePortChanges() } // USB6: hotplug
        if hubChangesPending { serviceHubChanges() } // USB8: hub port changes
        if recoveryPending { serviceRecovery() }
        let t = ticks
        if t != lastStatusCheck { // USB6: HSE/HCE, once per tick
            lastStatusCheck = t
            checkControllerStatus(nil)
            serviceConnects()
        }
        if let why = resetPending {
            resetPending = nil
            automaticReset(why)
        }
    }

    // MARK: `usb`

    func lines() -> [String] {
        var out: [String] = []
        out.append("usb: xHCI \(versionString) at \(pci.location) (\(hexDigits(UInt64(pci.vendorID), 4)):\(hexDigits(UInt64(pci.deviceID), 4))), "
            + "mmio 0x\(hexDigits(barPhys, 8))+\(barSize >> 10)K")
        out.append("  slots \(maxSlots) (enabled \(slotsEnabled)), ports \(maxPorts), interrupters \(maxInterrupters), "
            + "context \(contextSize) bytes, scratchpads \(scratchpadCount), ac64 \(ac64 ? "yes" : "no"), erst max \(1 << erstMax)")
        let s = status
        var flags: [String] = []
        if s & XHCISts.halted != 0 { flags.append("halted") }
        if s & XHCISts.hostSystemError != 0 { flags.append("HSE") }
        if s & XHCISts.hostControllerError != 0 { flags.append("HCE") }
        if s & XHCISts.notReady != 0 { flags.append("not-ready") }
        if s & XHCISts.portChange != 0 { flags.append("port-change") }
        out.append("  state: \(state); usbsts 0x\(hexDigits(UInt64(s), 8)) \(flags.joined(separator: " "))")
        out.append("  dcbaa 0x\(hexDigits(UInt64(dcbaaPhys), 8)), page \(pageSize >> 10)K, legacy: \(legacy)")
        if let cr = commandRing, let er = eventRing {
            out.append("  rings: command 0x\(hexDigits(cr.memory.physical, 8)) (\(cr.inFlight) in flight), "
                + "event 0x\(hexDigits(er.memory.physical, 8)) (\(er.memory.trbCount) TRBs), ERST 0x\(hexDigits(UInt64(erstPhys), 8))")
        } else {
            out.append("  rings: none")
        }
        out.append(msix ? "  interrupts: MSI-X vector 0x\(hexDigits(UInt64(Vector.usb), 2)), \(xhciInterrupts) taken"
            : "  interrupts: none (event ring polled)")
        out.append("  commands \(commandsSubmitted) (completed \(commandsCompleted), timeouts \(commandTimeouts)); "
            + "events \(eventsHandled) (transfer \(transferEvents), port \(portEvents), controller \(controllerEvents), "
            + "stray \(strayEvents), unknown \(unknownEvents))")
        var configured = 0, reports: UInt64 = 0, errors: UInt64 = 0, recoveries = 0
        for case let d? in devices {
            if d.configured { configured += 1 }
            for ep in d.interruptEndpoints { reports &+= ep.reports; errors &+= ep.errors; recoveries += ep.recoveries }
        }
        out.append("  devices \(devices.reduce(0) { $0 + ($1 == nil ? 0 : 1) }) (configured \(configured)); "
            + "interrupt reports \(reports), errors \(errors), recoveries \(recoveries)")
        out.append("  hotplug: connects \(connects), disconnects \(disconnects), devices freed \(devicesFreed) "
            + "(\(framesFreed) frames); controller resets \(controllerResets)")
        out += usbKeyboardLines()
        if protocols.isEmpty { out.append("  protocols: none listed") }
        for p in protocols {
            out.append("  protocol USB \(p.version): ports \(p.firstPort)-\(p.firstPort + p.portCount - 1)")
        }
        if maxPorts > 0 {
            for port in 1...maxPorts {
                let proto = protocolOf(port)
                let name = proto.map { "USB\($0.major)" } ?? "USB?"
                out.append("  port \(port) \(name): " + xhciPortStatus(portSC(port), proto))
            }
        }
        return out
    }
}

/// The controller, once found (the first one; more are logged and ignored).
var xhciController: XHCIController?

/// USB4: interrupter 0's IMAN and USBSTS, for the interrupt handler (raw
/// MMIO pointers: no class reference in the handler). Set when MSI-X is on.
var xhciIRQIman: UnsafeMutableRawPointer? = nil
var xhciIRQStatus: UnsafeMutableRawPointer? = nil
/// Set by the handler; the next drain clears it (and EHB).
var xhciIRQPending = false
var xhciInterrupts: UInt64 = 0
/// Interrupter moderation: 1000 x 250 ns = 250 us between interrupts.
let xhciIMODInterval: UInt32 = 1000

/// Vector.usb (MSI-X), from interrupt_dispatch, on CPU 0. No allocation:
/// acknowledge (USBSTS.EINT, then IMAN.IP with IE kept on), set the flag
/// and EOI. EHB stays set until the main loop's drain writes ERDP, which
/// holds off further interrupts until then (xHCI 4.17.5). The interrupt
/// itself wakes the main loop's hlt (idleStep), whose pollEvents drains.
func xhciInterrupt() {
    xhciInterrupts &+= 1
    if let s = xhciIRQStatus { Machine.mmioWrite32(s, XHCISts.eventInterrupt) }
    if let i = xhciIRQIman { Machine.mmioWrite32(i, 3) }
    xhciIRQPending = true
    entropyAddInterrupt(0x52)
    if x2apicEnabled { apicEOI() }
}

/// USB1: find an xHCI controller (class 0C/03/30), bring it up and run
/// it. Nothing at all happens without one.
func xhciInit() {
    let found = pciDevices.filter { $0.classCode == 0x0C && $0.subclass == 0x03 && $0.progIF == 0x30 }
    guard let dev = found.first else { return }
    if found.count > 1 { xhciLogEvent("\(found.count) xHCI controllers; using \(dev.location) only") }
    guard let c = XHCIController(dev) else {
        print("usb: xHCI at \(dev.location) unusable (see `usb log`)")
        return
    }
    xhciController = c
    c.bringUp()
    print("usb: xHCI \(c.versionString) at \(dev.location): \(c.maxPorts) ports, \(c.maxSlots) slots, \(c.state)")
}

/// The main loop (pollEvents): drain the event ring. Cheap without a
/// controller or with nothing new (one TRB's cycle bit read).
func xhciPoll() {
    xhciController?.poll()
}

/// `usb`: the controller and its ports.
func usbLines() -> [String] {
    guard let c = xhciController else {
        return xhciLog.total > 0 ? ["no usable xHCI controller (see `usb log`)"] : ["no xHCI controller"]
    }
    return c.lines()
}

extension Shell {
    static func usbCommands() -> [Command<T>] {
        [
            Command(name: "lsusb", args: "[-x]", help: "USB devices, interfaces and endpoints; -x: raw descriptors") { sh, args in
                for l in lsusbLines(args) { sh.say(l) }
            },
            Command(name: "usb", args: "[log|reset]",
                    help: "xHCI controller and root ports; usb log: driver events; usb reset: reset and re-enumerate") { sh, args in
                if args.count == 1 && args[0] == "log" {
                    for l in xhciLogLines() { sh.say(l) }
                    return
                }
                if args.count == 1 && args[0] == "reset" {
                    for l in usbResetCommand() { sh.say(l) }
                    return
                }
                if !args.isEmpty { sh.say("usage: usb [log|reset]"); return }
                for l in usbLines() { sh.say(l) }
            },
        ]
    }
}
