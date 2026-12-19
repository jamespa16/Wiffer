// USB1 (USB_ROADMAP.md): the xHCI host controller, register level.
//
// Find the controller (PCI class 0C/03/30), map BAR0, read the capability
// registers, walk the extended capabilities (USB Legacy Support: BIOS
// handoff; Supported Protocol: which ports are USB 2 and which USB 3),
// halt and reset it, program CONFIG.MaxSlotsEn and the DCBAA (with the
// scratchpad buffer array in entry 0). The command ring (CRCR), interrupter
// 0's event ring (ERST, ERDP) and Run come with lib/usb's ring layer: see
// `XHCIController.setupRings`. Until then the controller stays reset and
// halted (a clean state: HCH set, no error), and its ports are read-only
// status (PORTSC) for the `usb` command.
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
        let capDword = mmio_read32(b + XHCICap.capLength)
        let capLen = Int(capDword & 0xFF)
        let params1 = mmio_read32(b + XHCICap.hcsParams1)
        let dbOff = Int(mmio_read32(b + XHCICap.dbOff) & ~3)
        let rtsOff = Int(mmio_read32(b + XHCICap.rtsOff) & ~0x1F)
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
        hcsParams2 = mmio_read32(b + XHCICap.hcsParams2)
        hcsParams3 = mmio_read32(b + XHCICap.hcsParams3)
        hccParams1 = mmio_read32(b + XHCICap.hccParams1)
        hccParams2 = mmio_read32(b + XHCICap.hccParams2)
        op = b + capLen
        runtime = b + rtsOff
        doorbells = b + dbOff
    }

    // MARK: Register access

    func opRead(_ offset: Int) -> UInt32 { mmio_read32(op + offset) }
    func opWrite(_ offset: Int, _ value: UInt32) { mmio_write32(op + offset, value) }
    /// 64-bit registers as two dword writes, low then high.
    func opWrite64(_ offset: Int, _ value: UInt64) {
        mmio_write32(op + offset, UInt32(truncatingIfNeeded: value))
        mmio_write32(op + offset + 4, UInt32(truncatingIfNeeded: value >> 32))
    }
    func opRead64(_ offset: Int) -> UInt64 {
        UInt64(mmio_read32(op + offset)) | UInt64(mmio_read32(op + offset + 4)) << 32
    }
    var status: UInt32 { opRead(XHCIOp.usbSts) }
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
            cpu_pause()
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
        setupRings()
        ok = true
        state = "reset, halted (rings pending)"
        let connected = (1...max(maxPorts, 1)).filter { maxPorts > 0 && portSC($0) & XHCIPort.connected != 0 }
        xhciLogEvent("ready: \(state); connected ports \(connected.map { String($0) }.joined(separator: ","))")
    }

    var versionString: String { "\(version >> 8).\(hexDigits(UInt64(version & 0xFF), 2))" }

    /// USB Legacy Support (BIOS handoff) and Supported Protocol.
    func readExtendedCapabilities() {
        let caps = xhciWalkExtCaps(first: extCapOffset, limit: barSize) { mmio_read32(base + $0) }
        for cap in caps {
            switch cap.id {
            case XHCIExtCap.legacySupport: biosHandoff(at: cap.offset)
            case XHCIExtCap.supportedProtocol:
                if let p = xhciParseProtocol(at: cap.offset, limit: barSize, maxPorts: maxPorts, { mmio_read32(base + $0) }) {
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
        let v = mmio_read32(sem)
        if v & biosOwned != 0 {
            mmio_write32(sem, v | osOwned)
            if wait("BIOS handoff", ticksAllowed: timerHz, { mmio_read32(sem) & biosOwned == 0 }) {
                legacy = "handed off by the BIOS"
            } else {
                mmio_write32(sem, (mmio_read32(sem) & ~biosOwned) | osOwned)
                legacy = "BIOS did not release it (taken)"
            }
        } else {
            mmio_write32(sem, v | osOwned)
            legacy = "OS-owned (no BIOS)"
        }
        // USBLEGCTLSTS: SMI enables off (keeping reserved bits), the
        // write-1-to-clear SMI events acknowledged.
        let ctl = sem + 4
        let disableMask: UInt32 = (0x7 << 1) | (0xFF << 5) | (0x7 << 17)
        mmio_write32(ctl, (mmio_read32(ctl) & disableMask) | (0x7 << 29))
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
        dma_fence()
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

    /// The ring seam. TODO(USB1, lib/usb ring layer): once lib/usb's TRB /
    /// ring layer lands, allocate here
    ///  - the command ring (a frame of TRBs ending in a link TRB, cycle
    ///    state 1) and write its address | RCS to CRCR (XHCIOp.crcr);
    ///  - interrupter 0's event ring: one segment, a one-entry ERST
    ///    (segment address, size) at runtime + 0x20 + 0x10 (ERSTBA), ERSTSZ
    ///    at runtime + 0x28, ERDP at runtime + 0x38 (written before ERSTBA);
    ///  - then USBCMD.R/S (and INTE/HSEE once USB4 adds MSI-X on vector
    ///    0x52), wait for HCH to clear, and run a No-Op command (doorbell 0)
    ///    to completion as the first test.
    /// Until then the controller is left reset and halted: no rings, so it
    /// must not run.
    func setupRings() {
        xhciLogEvent("command and event rings: pending (lib/usb ring layer); controller left halted")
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
        out.append("  rings: pending (lib/usb); commands 0, events 0")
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

/// USB1: find an xHCI controller (class 0C/03/30) and bring it up to the
/// ring seam. Nothing at all happens without one.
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
            Command(name: "usb", args: "[log]", help: "xHCI controller and root ports; usb log: driver events") { sh, args in
                if args.count == 1 && args[0] == "log" {
                    for l in xhciLogLines() { sh.say(l) }
                    return
                }
                if !args.isEmpty { sh.say("usage: usb [log]"); return }
                for l in usbLines() { sh.say(l) }
            },
        ]
    }
}
