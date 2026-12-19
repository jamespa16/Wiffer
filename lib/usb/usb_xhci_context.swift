// lib/usb: xHCI device and input contexts (xHCI 1.2 §6.2), port register
// decoding, endpoint numbering, intervals and packet sizes per speed.
//
// Contexts are 32 or 64 bytes each (HCCPARAMS1.CSZ). Only the first 32
// bytes of each carry fields; with 64-byte contexts the rest is reserved
// and written as zero. Input context: Input Control Context, Slot
// Context, then endpoint contexts DCI 1...31. Device (output) context:
// Slot Context, then DCI 1...31.

/// PORTSC Port Speed values (the default Protocol Speed IDs).
enum XHCISpeed {
    static let full: UInt8 = 1
    static let low: UInt8 = 2
    static let high: UInt8 = 3
    static let superSpeed: UInt8 = 4
    static let superSpeedPlus: UInt8 = 5

    static func name(_ s: UInt8) -> String {
        switch s {
        case full: return "full"
        case low: return "low"
        case high: return "high"
        case superSpeed: return "super"
        case superSpeedPlus: return "super+"
        default: return "?"
        }
    }
}

/// Endpoint context EP Type values.
enum XHCIEndpointType {
    static let isochOut: UInt8 = 1
    static let bulkOut: UInt8 = 2
    static let interruptOut: UInt8 = 3
    static let control: UInt8 = 4
    static let isochIn: UInt8 = 5
    static let bulkIn: UInt8 = 6
    static let interruptIn: UInt8 = 7
}

/// Endpoint and slot context states (output context, read back).
enum XHCIEndpointState {
    static let disabled: UInt8 = 0
    static let running: UInt8 = 1
    static let halted: UInt8 = 2
    static let stopped: UInt8 = 3
    static let error: UInt8 = 4
}

enum XHCISlotState {
    static let disabledEnabled: UInt8 = 0
    static let defaultState: UInt8 = 1
    static let addressed: UInt8 = 2
    static let configured: UInt8 = 3
}

/// Device Context Index of an endpoint: 1 for EP0, else number * 2 + IN.
func xhciEndpointDCI(address: UInt8) -> UInt8 {
    let n = address & 0x0F
    if n == 0 { return 1 }
    return n * 2 + (address & 0x80 != 0 ? 1 : 0)
}

/// The EP Type code for a transfer type and direction.
func xhciEndpointType(_ type: USBTransferType, directionIn: Bool) -> UInt8 {
    switch type {
    case .control: return XHCIEndpointType.control
    case .isochronous: return directionIn ? XHCIEndpointType.isochIn : XHCIEndpointType.isochOut
    case .bulk: return directionIn ? XHCIEndpointType.bulkIn : XHCIEndpointType.bulkOut
    case .interrupt: return directionIn ? XHCIEndpointType.interruptIn : XHCIEndpointType.interruptOut
    }
}

/// The endpoint context Interval (period = 2^Interval x 125 us) for an
/// endpoint descriptor's bInterval at a port speed (xHCI §6.2.3.6):
/// full/low-speed interrupt bInterval is in 1 ms frames (rounded down to a
/// power of two, 3...10); full-speed isochronous and every high/super-
/// speed periodic endpoint use the exponent form 2^(bInterval-1) (frames
/// at full speed, so +3). Bulk and control: 0.
func xhciInterval(speed: UInt8, type: USBTransferType, bInterval: UInt8) -> UInt8 {
    switch type {
    case .control, .bulk:
        return 0
    case .interrupt where speed == XHCISpeed.full || speed == XHCISpeed.low:
        let frames = max(Int(bInterval), 1) * 8
        var e = 0
        while (1 << (e + 1)) <= frames { e += 1 }
        return UInt8(max(3, min(e, 10)))
    case .isochronous where speed == XHCISpeed.full:
        let b = max(1, min(Int(bInterval), 16))
        return UInt8(min(b - 1 + 3, 15))
    default:
        let b = max(1, min(Int(bInterval), 16))
        return UInt8(b - 1)
    }
}

/// EP0's max packet size to start with, before the device descriptor is
/// read: LS 8, FS 64 (read 8 bytes, then Evaluate Context with the real
/// bMaxPacketSize0), HS 64, SS 512.
func xhciDefaultMaxPacket0(speed: UInt8) -> Int {
    switch speed {
    case XHCISpeed.low: return 8
    case XHCISpeed.full, XHCISpeed.high: return 64
    default: return 512
    }
}

/// EP0's max packet size from bMaxPacketSize0: bytes below SuperSpeed
/// (8, 16, 32, 64; anything else falls back to the speed default), an
/// exponent at SuperSpeed (9 = 512).
func usbEP0MaxPacket(descriptorValue v: UInt8, speed: UInt8) -> Int {
    if speed == XHCISpeed.superSpeed || speed == XHCISpeed.superSpeedPlus {
        return 512 // bMaxPacketSize0 must be 9 (2^9) at SuperSpeed
    }
    switch v {
    case 8, 16, 32, 64: return speed == XHCISpeed.low ? 8 : Int(v)
    default: return xhciDefaultMaxPacket0(speed: speed)
    }
}

// MARK: - Context layout

struct XHCIContextLayout: Equatable {
    /// 32 or 64.
    let contextSize: Int

    /// From HCCPARAMS1 bit 2 (CSZ).
    init(csz: Bool) { contextSize = csz ? 64 : 32 }
    init(hccparams1: UInt32) { self.init(csz: hccparams1 & 4 != 0) }

    var inputControlOffset: Int { 0 }
    var inputSlotOffset: Int { contextSize }
    /// Offset of endpoint DCI (1...31) in the input context.
    func inputEndpointOffset(dci: UInt8) -> Int { (1 + Int(max(1, min(dci, 31)))) * contextSize }
    var deviceSlotOffset: Int { 0 }
    func deviceEndpointOffset(dci: UInt8) -> Int { Int(max(1, min(dci, 31))) * contextSize }
    /// 33 contexts: fits a 4 KiB frame at either size.
    var inputContextBytes: Int { 33 * contextSize }
    var deviceContextBytes: Int { 32 * contextSize }
}

/// Writes 8 dwords at `offset` and zeroes the rest of a `contextSize`
/// context (`contextSize` 32 or 64).
func xhciWriteContext(_ d: [UInt32], to base: UnsafeMutableRawPointer, offset: Int, contextSize: Int) {
    var i = 0
    while i < contextSize / 4 {
        let v: UInt32 = i < d.count && i < 8 ? d[i] : 0
        base.storeBytes(of: v.littleEndian, toByteOffset: offset + i * 4, as: UInt32.self)
        i += 1
    }
}

/// Reads the 8 meaningful dwords of a context at `offset`.
func xhciReadContext(from base: UnsafeRawPointer, offset: Int) -> [UInt32] {
    var out: [UInt32] = []
    for i in 0..<8 { out.append(UInt32(littleEndian: base.load(fromByteOffset: offset + i * 4, as: UInt32.self))) }
    return out
}

@inline(__always) private func xhciDword(_ d: [UInt32], _ i: Int) -> UInt32 { i < d.count ? d[i] : 0 }

/// Input Control Context: which contexts the command drops and adds
/// (bit n = DCI n; bit 0 of add = the slot context).
struct XHCIInputControlContext: Equatable {
    var drop: UInt32 = 0
    var add: UInt32 = 0
    var configurationValue: UInt8 = 0
    var interfaceNumber: UInt8 = 0
    var alternateSetting: UInt8 = 0

    mutating func addSlot() { add |= 1 }
    mutating func addEndpoint(dci: UInt8) { if dci >= 1 && dci <= 31 { add |= 1 << UInt32(dci) } }
    mutating func dropEndpoint(dci: UInt8) { if dci >= 2 && dci <= 31 { drop |= 1 << UInt32(dci) } }

    var dwords: [UInt32] {
        [drop & ~3, add, 0, 0, 0, 0, 0,
         UInt32(configurationValue) | UInt32(interfaceNumber) << 8 | UInt32(alternateSetting) << 16]
    }
}

struct XHCISlotContext: Equatable {
    /// 20-bit route string (4 bits per hub tier; see usbHubRouteString).
    var routeString: UInt32 = 0
    var speed: UInt8 = 0
    /// Multi-TT (hub context, or a LS/FS device behind an MTT hub).
    var multiTT = false
    /// The device is a hub.
    var hub = false
    /// Index of the last valid endpoint context (1 = EP0 only).
    var contextEntries: UInt8 = 1
    var maxExitLatency: UInt16 = 0
    /// Root hub port number (from 1).
    var rootHubPort: UInt8 = 0
    /// Hubs: number of downstream ports.
    var numberOfPorts: UInt8 = 0
    /// LS/FS device behind a HS hub: the hub's slot and port (its TT).
    var ttHubSlot: UInt8 = 0
    var ttPort: UInt8 = 0
    /// Hubs: TT think time (0...3).
    var ttThinkTime: UInt8 = 0
    var interrupterTarget: UInt16 = 0
    // Output only:
    var deviceAddress: UInt8 = 0
    var slotState: UInt8 = 0

    var dwords: [UInt32] {
        [ (routeString & 0xF_FFFF) | UInt32(speed & 0xF) << 20 | (multiTT ? 1 << 25 : 0) | (hub ? 1 << 26 : 0)
            | UInt32(min(contextEntries, 31)) << 27,
          UInt32(maxExitLatency) | UInt32(rootHubPort) << 16 | UInt32(numberOfPorts) << 24,
          UInt32(ttHubSlot) | UInt32(ttPort) << 8 | UInt32(ttThinkTime & 3) << 16 | UInt32(interrupterTarget & 0x3FF) << 22,
          UInt32(deviceAddress) | UInt32(slotState & 0x1F) << 27,
          0, 0, 0, 0 ]
    }

    init() {}

    init(dwords d: [UInt32]) {
        let a = xhciDword(d, 0), b = xhciDword(d, 1), c = xhciDword(d, 2), e = xhciDword(d, 3)
        routeString = a & 0xF_FFFF; speed = UInt8((a >> 20) & 0xF)
        multiTT = a & (1 << 25) != 0; hub = a & (1 << 26) != 0; contextEntries = UInt8(a >> 27)
        maxExitLatency = UInt16(b & 0xFFFF); rootHubPort = UInt8((b >> 16) & 0xFF); numberOfPorts = UInt8(b >> 24)
        ttHubSlot = UInt8(c & 0xFF); ttPort = UInt8((c >> 8) & 0xFF); ttThinkTime = UInt8((c >> 16) & 3)
        interrupterTarget = UInt16(c >> 22)
        deviceAddress = UInt8(e & 0xFF); slotState = UInt8(e >> 27)
    }
}

struct XHCIEndpointContext: Equatable {
    // Output only:
    var state: UInt8 = 0
    /// SS isochronous Mult (0...2).
    var mult: UInt8 = 0
    var maxPrimaryStreams: UInt8 = 0
    var linearStreamArray = false
    /// 2^interval x 125 us (see xhciInterval).
    var interval: UInt8 = 0
    /// Max Endpoint Service Time Interval Payload (bytes per interval).
    var maxESITPayload: UInt32 = 0
    /// Error Count (CErr): 3 for everything but isochronous (0).
    var errorCount: UInt8 = 3
    var type: UInt8 = 0
    var hostInitiateDisable = false
    var maxBurst: UInt8 = 0
    var maxPacketSize: UInt16 = 0
    /// Transfer ring physical address (16-byte aligned) and its cycle state.
    var dequeuePointer: UInt64 = 0
    var dequeueCycle = true
    var averageTRBLength: UInt16 = 0

    var dwords: [UInt32] {
        let p = (dequeuePointer & ~0xF) | (dequeueCycle ? 1 : 0)
        return [
            UInt32(state & 7) | UInt32(mult & 3) << 8 | UInt32(maxPrimaryStreams & 0x1F) << 10
                | (linearStreamArray ? 1 << 15 : 0) | UInt32(interval) << 16 | ((maxESITPayload >> 16) & 0xFF) << 24,
            UInt32(errorCount & 3) << 1 | UInt32(type & 7) << 3 | (hostInitiateDisable ? 1 << 7 : 0)
                | UInt32(maxBurst) << 8 | UInt32(maxPacketSize) << 16,
            UInt32(truncatingIfNeeded: p), UInt32(truncatingIfNeeded: p >> 32),
            UInt32(averageTRBLength) | (maxESITPayload & 0xFFFF) << 16,
            0, 0, 0 ]
    }

    init() {}

    init(dwords d: [UInt32]) {
        let a = xhciDword(d, 0), b = xhciDword(d, 1), e = xhciDword(d, 4)
        state = UInt8(a & 7); mult = UInt8((a >> 8) & 3); maxPrimaryStreams = UInt8((a >> 10) & 0x1F)
        linearStreamArray = a & (1 << 15) != 0; interval = UInt8((a >> 16) & 0xFF)
        maxESITPayload = (a >> 24) << 16 | e >> 16
        errorCount = UInt8((b >> 1) & 3); type = UInt8((b >> 3) & 7); hostInitiateDisable = b & (1 << 7) != 0
        maxBurst = UInt8((b >> 8) & 0xFF); maxPacketSize = UInt16(b >> 16)
        let p = UInt64(xhciDword(d, 2)) | UInt64(xhciDword(d, 3)) << 32
        dequeuePointer = p & ~0xF; dequeueCycle = p & 1 != 0
        averageTRBLength = UInt16(e & 0xFFFF)
    }

    /// EP0 (control) for Address Device: max packet from the speed (or
    /// the device descriptor), ring at `ring` with cycle `cycle`.
    static func control(maxPacketSize: Int, ring: UInt64, cycle: Bool = true) -> XHCIEndpointContext {
        var c = XHCIEndpointContext()
        c.type = XHCIEndpointType.control
        c.maxPacketSize = UInt16(max(8, min(maxPacketSize, 1024)))
        c.dequeuePointer = ring; c.dequeueCycle = cycle
        c.averageTRBLength = 8
        return c
    }

    /// An endpoint from its descriptors (Configure Endpoint): type,
    /// interval for the port speed, max packet, burst, ESIT payload, the
    /// ring. nil for a control endpoint (EP0 only) or max packet 0.
    static func forEndpoint(_ ep: USBEndpointDescriptor, companion: USBSSCompanionDescriptor? = nil,
                            speed: UInt8, ring: UInt64, cycle: Bool = true) -> XHCIEndpointContext? {
        let tt = ep.transferType
        guard tt != .control, ep.maxPacketSize > 0 else { return nil }
        var c = XHCIEndpointContext()
        c.type = xhciEndpointType(tt, directionIn: ep.isIn)
        c.interval = xhciInterval(speed: speed, type: tt, bInterval: ep.interval)
        c.maxPacketSize = UInt16(ep.maxPacketSize)
        let superSpeed = speed == XHCISpeed.superSpeed || speed == XHCISpeed.superSpeedPlus
        if superSpeed {
            c.maxBurst = companion?.maxBurst ?? 0
            if tt == .isochronous { c.mult = min(companion?.isochMult ?? 0, 2) }
        } else if speed == XHCISpeed.high && (tt == .interrupt || tt == .isochronous) {
            c.maxBurst = UInt8(ep.highBandwidthMult)
        }
        c.errorCount = tt == .isochronous ? 0 : 3
        if tt == .interrupt || tt == .isochronous {
            if superSpeed, let comp = companion {
                c.maxESITPayload = UInt32(comp.bytesPerInterval)
            } else {
                c.maxESITPayload = UInt32(ep.maxPacketSize) * UInt32(Int(c.maxBurst) + 1) * UInt32(Int(c.mult) + 1)
            }
            c.averageTRBLength = UInt16(min(c.maxESITPayload, 0xFFFF))
        } else {
            c.averageTRBLength = 3072
        }
        c.dequeuePointer = ring; c.dequeueCycle = cycle
        return c
    }
}

// MARK: - PORTSC

/// A root hub port's PORTSC register.
struct XHCIPortStatus: Equatable {
    var raw: UInt32

    init(_ raw: UInt32) { self.raw = raw }

    var connected: Bool { raw & (1 << 0) != 0 }
    var enabled: Bool { raw & (1 << 1) != 0 }
    var overCurrent: Bool { raw & (1 << 3) != 0 }
    var reset: Bool { raw & (1 << 4) != 0 }
    /// Port Link State (0 = U0).
    var linkState: UInt8 { UInt8((raw >> 5) & 0xF) }
    var powered: Bool { raw & (1 << 9) != 0 }
    /// XHCISpeed value.
    var speed: UInt8 { UInt8((raw >> 10) & 0xF) }
    var connectChange: Bool { raw & (1 << 17) != 0 }
    var enableChange: Bool { raw & (1 << 18) != 0 }
    var warmResetChange: Bool { raw & (1 << 19) != 0 }
    var overCurrentChange: Bool { raw & (1 << 20) != 0 }
    var resetChange: Bool { raw & (1 << 21) != 0 }
    var linkStateChange: Bool { raw & (1 << 22) != 0 }
    var configErrorChange: Bool { raw & (1 << 23) != 0 }

    /// The write-1-to-clear change bits (CSC PEC WRC OCC PRC PLC CEC).
    static let changeBits: UInt32 = 0x00FE_0000
    /// The bits a read-modify-write may copy back: everything except PED
    /// (write 1 disables), PR, PLS, LWS, WPR, and the change bits.
    static let preserveMask: UInt32 = ~(changeBits | (1 << 1) | (1 << 4) | (0xF << 5) | (1 << 16) | (1 << 31))

    /// The value to write to set Port Reset (PR) without disturbing anything.
    var writeReset: UInt32 { (raw & XHCIPortStatus.preserveMask) | (1 << 4) }
    /// The value that clears every pending change bit.
    var writeClearChanges: UInt32 { (raw & XHCIPortStatus.preserveMask) | (raw & XHCIPortStatus.changeBits) }
    /// The value that sets Port Power (PP).
    var writePower: UInt32 { (raw & XHCIPortStatus.preserveMask) | (1 << 9) }
}
