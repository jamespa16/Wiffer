// lib/usb: xHCI Transfer Request Blocks (xHCI 1.2 §6.4; USB_ROADMAP.md,
// USB1/USB3).
//
// A TRB is 16 bytes: four little-endian dwords. Dword 3 holds the cycle
// bit (bit 0) and the TRB type (bits 15:10). The builders here leave the
// cycle bit clear: the producer ring (`XHCIProducerRing`) sets it when it
// writes the TRB.

struct XHCITRB: Equatable {
    var d0: UInt32 = 0
    var d1: UInt32 = 0
    var d2: UInt32 = 0
    var d3: UInt32 = 0

    init(_ d0: UInt32 = 0, _ d1: UInt32 = 0, _ d2: UInt32 = 0, _ d3: UInt32 = 0) {
        self.d0 = d0; self.d1 = d1; self.d2 = d2; self.d3 = d3
    }

    var type: UInt8 { UInt8((d3 >> 10) & 0x3F) }
    var cycle: Bool { d3 & 1 != 0 }
    /// Dwords 0-1 as one 64-bit value (a pointer or immediate data).
    var parameter: UInt64 { UInt64(d0) | UInt64(d1) << 32 }
    var chain: Bool { d3 & XHCITRBFlag.chain != 0 }
    var ioc: Bool { d3 & XHCITRBFlag.ioc != 0 }
    var slotID: UInt8 { UInt8(d3 >> 24) }
    var endpointID: UInt8 { UInt8((d3 >> 16) & 0x1F) }

    /// Little-endian bytes (tests, logs).
    var bytes: [UInt8] {
        var b: [UInt8] = []
        for d in [d0, d1, d2, d3] { for k in 0..<4 { b.append(UInt8(truncatingIfNeeded: d >> UInt32(8 * k))) } }
        return b
    }
}

/// TRB type codes.
enum XHCITRBType {
    static let normal: UInt8 = 1
    static let setupStage: UInt8 = 2
    static let dataStage: UInt8 = 3
    static let statusStage: UInt8 = 4
    static let isoch: UInt8 = 5
    static let link: UInt8 = 6
    static let eventData: UInt8 = 7
    static let noOp: UInt8 = 8
    static let enableSlot: UInt8 = 9
    static let disableSlot: UInt8 = 10
    static let addressDevice: UInt8 = 11
    static let configureEndpoint: UInt8 = 12
    static let evaluateContext: UInt8 = 13
    static let resetEndpoint: UInt8 = 14
    static let stopEndpoint: UInt8 = 15
    static let setTRDequeuePointer: UInt8 = 16
    static let resetDevice: UInt8 = 17
    static let forceEvent: UInt8 = 18
    static let negotiateBandwidth: UInt8 = 19
    static let setLatencyTolerance: UInt8 = 20
    static let getPortBandwidth: UInt8 = 21
    static let forceHeader: UInt8 = 22
    static let noOpCommand: UInt8 = 23
    static let transferEvent: UInt8 = 32
    static let commandCompletionEvent: UInt8 = 33
    static let portStatusChangeEvent: UInt8 = 34
    static let bandwidthRequestEvent: UInt8 = 35
    static let doorbellEvent: UInt8 = 36
    static let hostControllerEvent: UInt8 = 37
    static let deviceNotificationEvent: UInt8 = 38
    static let mfindexWrapEvent: UInt8 = 39
}

/// Dword 3 flag bits.
enum XHCITRBFlag {
    static let cycle: UInt32 = 1 << 0
    /// Link TRB: Toggle Cycle. Transfer TRBs: Evaluate Next TRB.
    static let toggleCycle: UInt32 = 1 << 1
    static let ent: UInt32 = 1 << 1
    /// Interrupt on Short Packet.
    static let isp: UInt32 = 1 << 2
    static let noSnoop: UInt32 = 1 << 3
    static let chain: UInt32 = 1 << 4
    /// Interrupt On Completion.
    static let ioc: UInt32 = 1 << 5
    /// Immediate Data.
    static let idt: UInt32 = 1 << 6
    /// Block Event Interrupt.
    static let bei: UInt32 = 1 << 9
    /// Address Device: Block Set Address Request.
    static let bsr: UInt32 = 1 << 9
    /// Configure Endpoint: Deconfigure.
    static let deconfigure: UInt32 = 1 << 9
    /// Reset Endpoint: Transfer State Preserve.
    static let tsp: UInt32 = 1 << 9
    /// Data / Status Stage: direction IN.
    static let dirIn: UInt32 = 1 << 16
    /// Stop Endpoint: Suspend.
    static let suspend: UInt32 = 1 << 23
}

/// Setup Stage Transfer Type (TRT).
enum XHCITransferType: UInt32 {
    case noData = 0, outData = 2, inData = 3
}

@inline(__always) private func xhciType(_ t: UInt8) -> UInt32 { UInt32(t) << 10 }
@inline(__always) private func xhciSlot(_ s: UInt8) -> UInt32 { UInt32(s) << 24 }
@inline(__always) private func xhciEP(_ e: UInt8) -> UInt32 { UInt32(e & 0x1F) << 16 }
@inline(__always) private func xhciLo(_ v: UInt64) -> UInt32 { UInt32(truncatingIfNeeded: v) }
@inline(__always) private func xhciHi(_ v: UInt64) -> UInt32 { UInt32(truncatingIfNeeded: v >> 32) }

extension XHCITRB {
    // MARK: Transfer TRBs

    /// Normal TRB: `length` bytes (up to 64 KiB) at physical `buffer`.
    /// `tdSize` is the packets remaining in the TD after this TRB (0..31).
    static func normal(buffer: UInt64, length: Int, tdSize: Int = 0, interrupter: UInt32 = 0,
                       ioc: Bool = true, isp: Bool = false, chain: Bool = false) -> XHCITRB {
        let len = UInt32(max(0, min(length, 0x1_FFFF)))
        var f = xhciType(XHCITRBType.normal)
        if ioc { f |= XHCITRBFlag.ioc }
        if isp { f |= XHCITRBFlag.isp }
        if chain { f |= XHCITRBFlag.chain }
        return XHCITRB(xhciLo(buffer), xhciHi(buffer),
                       len | UInt32(max(0, min(tdSize, 31))) << 17 | (interrupter & 0x3FF) << 22, f)
    }

    /// Setup Stage TRB with the SETUP packet as immediate data.
    static func setupStage(_ setup: USBSetupPacket, transfer: XHCITransferType) -> XHCITRB {
        let v = setup.immediate
        return XHCITRB(xhciLo(v), xhciHi(v), 8,
                       xhciType(XHCITRBType.setupStage) | XHCITRBFlag.idt | transfer.rawValue << 16)
    }

    /// The transfer type for a setup packet: no data, IN or OUT.
    static func transferType(for setup: USBSetupPacket) -> XHCITransferType {
        setup.length == 0 ? .noData : (setup.isIn ? .inData : .outData)
    }

    /// Data Stage TRB.
    static func dataStage(buffer: UInt64, length: Int, directionIn: Bool, tdSize: Int = 0,
                          ioc: Bool = false, isp: Bool = false, chain: Bool = false) -> XHCITRB {
        let len = UInt32(max(0, min(length, 0x1_FFFF)))
        var f = xhciType(XHCITRBType.dataStage)
        if directionIn { f |= XHCITRBFlag.dirIn }
        if ioc { f |= XHCITRBFlag.ioc }
        if isp { f |= XHCITRBFlag.isp }
        if chain { f |= XHCITRBFlag.chain }
        return XHCITRB(xhciLo(buffer), xhciHi(buffer), len | UInt32(max(0, min(tdSize, 31))) << 17, f)
    }

    /// Status Stage TRB. Its direction is opposite the data stage (IN
    /// when there is no data stage or the data went OUT).
    static func statusStage(directionIn: Bool, ioc: Bool = true) -> XHCITRB {
        var f = xhciType(XHCITRBType.statusStage)
        if directionIn { f |= XHCITRBFlag.dirIn }
        if ioc { f |= XHCITRBFlag.ioc }
        return XHCITRB(0, 0, 0, f)
    }

    /// The TRBs of a whole control transfer: Setup, optional Data (at
    /// physical `buffer`, `setup.length` bytes), Status with IOC.
    static func controlTransfer(_ setup: USBSetupPacket, buffer: UInt64) -> [XHCITRB] {
        let tt = transferType(for: setup)
        var trbs = [setupStage(setup, transfer: tt)]
        if setup.length > 0 {
            trbs.append(dataStage(buffer: buffer, length: Int(setup.length), directionIn: setup.isIn))
        }
        trbs.append(statusStage(directionIn: !(setup.length > 0 && setup.isIn)))
        return trbs
    }

    /// Link TRB to the ring segment at `target`.
    static func link(target: UInt64, toggleCycle: Bool, chain: Bool = false) -> XHCITRB {
        var f = xhciType(XHCITRBType.link)
        if toggleCycle { f |= XHCITRBFlag.toggleCycle }
        if chain { f |= XHCITRBFlag.chain }
        return XHCITRB(xhciLo(target & ~0xF), xhciHi(target), 0, f)
    }

    /// No-Op transfer TRB.
    static func noOp(ioc: Bool = true) -> XHCITRB {
        XHCITRB(0, 0, 0, xhciType(XHCITRBType.noOp) | (ioc ? XHCITRBFlag.ioc : 0))
    }

    // MARK: Command TRBs

    static func noOpCommand() -> XHCITRB { XHCITRB(0, 0, 0, xhciType(XHCITRBType.noOpCommand)) }

    /// Enable Slot (slot type 0 for USB).
    static func enableSlot(slotType: UInt8 = 0) -> XHCITRB {
        XHCITRB(0, 0, 0, xhciType(XHCITRBType.enableSlot) | UInt32(slotType & 0x1F) << 16)
    }

    static func disableSlot(slot: UInt8) -> XHCITRB {
        XHCITRB(0, 0, 0, xhciType(XHCITRBType.disableSlot) | xhciSlot(slot))
    }

    /// Address Device with the input context at `inputContext`. With
    /// `blockSetAddress` the device is not sent SET_ADDRESS (slot goes to
    /// Default state).
    static func addressDevice(slot: UInt8, inputContext: UInt64, blockSetAddress: Bool = false) -> XHCITRB {
        XHCITRB(xhciLo(inputContext & ~0xF), xhciHi(inputContext), 0,
                xhciType(XHCITRBType.addressDevice) | xhciSlot(slot) | (blockSetAddress ? XHCITRBFlag.bsr : 0))
    }

    static func configureEndpoint(slot: UInt8, inputContext: UInt64, deconfigure: Bool = false) -> XHCITRB {
        XHCITRB(xhciLo(inputContext & ~0xF), xhciHi(inputContext), 0,
                xhciType(XHCITRBType.configureEndpoint) | xhciSlot(slot)
                    | (deconfigure ? XHCITRBFlag.deconfigure : 0))
    }

    static func evaluateContext(slot: UInt8, inputContext: UInt64) -> XHCITRB {
        XHCITRB(xhciLo(inputContext & ~0xF), xhciHi(inputContext), 0,
                xhciType(XHCITRBType.evaluateContext) | xhciSlot(slot))
    }

    /// Reset Endpoint (after a stall or error halts it); `endpoint` is the DCI.
    static func resetEndpoint(slot: UInt8, endpoint: UInt8, preserveTransferState: Bool = false) -> XHCITRB {
        XHCITRB(0, 0, 0, xhciType(XHCITRBType.resetEndpoint) | xhciSlot(slot) | xhciEP(endpoint)
                    | (preserveTransferState ? XHCITRBFlag.tsp : 0))
    }

    static func stopEndpoint(slot: UInt8, endpoint: UInt8, suspend: Bool = false) -> XHCITRB {
        XHCITRB(0, 0, 0, xhciType(XHCITRBType.stopEndpoint) | xhciSlot(slot) | xhciEP(endpoint)
                    | (suspend ? XHCITRBFlag.suspend : 0))
    }

    /// Set TR Dequeue Pointer: the endpoint's ring restarts at `pointer`
    /// with dequeue cycle state `cycle` (see XHCIProducerRing.abandon).
    static func setTRDequeuePointer(slot: UInt8, endpoint: UInt8, pointer: UInt64, cycle: Bool,
                                    streamID: UInt16 = 0) -> XHCITRB {
        let p = (pointer & ~0xF) | (cycle ? 1 : 0)
        return XHCITRB(xhciLo(p), xhciHi(p), UInt32(streamID) << 16,
                       xhciType(XHCITRBType.setTRDequeuePointer) | xhciSlot(slot) | xhciEP(endpoint))
    }

    static func resetDevice(slot: UInt8) -> XHCITRB {
        XHCITRB(0, 0, 0, xhciType(XHCITRBType.resetDevice) | xhciSlot(slot))
    }
}

// MARK: - Completion codes

/// Why a transfer or command did not simply succeed (xHCI table 6-90).
enum USBError: Error, Equatable {
    case invalid
    case dataBuffer
    case babble
    case transaction
    case trb
    case stall
    case resource
    case bandwidth
    case noSlotsAvailable
    case invalidStreamType
    case slotNotEnabled
    case endpointNotEnabled
    case shortPacket
    case ringUnderrun
    case ringOverrun
    case vfEventRingFull
    case parameter
    case bandwidthOverrun
    case contextState
    case noPingResponse
    case eventRingFull
    case incompatibleDevice
    case missedService
    case commandRingStopped
    case commandAborted
    case stopped
    case stoppedLengthInvalid
    case stoppedShortPacket
    case maxExitLatencyTooLarge
    case isochBufferOverrun
    case eventLost
    case undefined
    case invalidStreamID
    case secondaryBandwidth
    case splitTransaction
    /// A vendor or reserved code.
    case other(UInt8)
    /// Not a controller code: the driver gave up waiting.
    case timeout
    /// Not a controller code: the device or request was rejected by the driver.
    case badDevice
}

enum XHCICompletion {
    static let success: UInt8 = 1
    static let shortPacket: UInt8 = 13
}

/// The completion code as a result: nil for Success, otherwise the error
/// (`.shortPacket` included: for most IN transfers that is a normal end,
/// and the event's residual length says how much arrived).
func xhciCompletionError(_ code: UInt8) -> USBError? {
    switch code {
    case 1: return nil
    case 0: return .invalid
    case 2: return .dataBuffer
    case 3: return .babble
    case 4: return .transaction
    case 5: return .trb
    case 6: return .stall
    case 7: return .resource
    case 8: return .bandwidth
    case 9: return .noSlotsAvailable
    case 10: return .invalidStreamType
    case 11: return .slotNotEnabled
    case 12: return .endpointNotEnabled
    case 13: return .shortPacket
    case 14: return .ringUnderrun
    case 15: return .ringOverrun
    case 16: return .vfEventRingFull
    case 17: return .parameter
    case 18: return .bandwidthOverrun
    case 19: return .contextState
    case 20: return .noPingResponse
    case 21: return .eventRingFull
    case 22: return .incompatibleDevice
    case 23: return .missedService
    case 24: return .commandRingStopped
    case 25: return .commandAborted
    case 26: return .stopped
    case 27: return .stoppedLengthInvalid
    case 28: return .stoppedShortPacket
    case 29: return .maxExitLatencyTooLarge
    case 31: return .isochBufferOverrun
    case 32: return .eventLost
    case 33: return .undefined
    case 34: return .invalidStreamID
    case 35: return .secondaryBandwidth
    case 36: return .splitTransaction
    default: return .other(code)
    }
}

/// True when the endpoint is halted after this error and needs Reset
/// Endpoint (+ Set TR Dequeue Pointer) before it runs again.
func usbErrorHaltsEndpoint(_ e: USBError) -> Bool {
    switch e {
    case .stall, .babble, .transaction, .splitTransaction: return true
    default: return false
    }
}

/// A short name for logs (`usb` shell command).
func usbErrorName(_ e: USBError) -> String {
    switch e {
    case .invalid: return "invalid"
    case .dataBuffer: return "data buffer"
    case .babble: return "babble"
    case .transaction: return "transaction"
    case .trb: return "TRB"
    case .stall: return "stall"
    case .resource: return "resource"
    case .bandwidth: return "bandwidth"
    case .noSlotsAvailable: return "no slots"
    case .invalidStreamType: return "stream type"
    case .slotNotEnabled: return "slot not enabled"
    case .endpointNotEnabled: return "endpoint not enabled"
    case .shortPacket: return "short packet"
    case .ringUnderrun: return "ring underrun"
    case .ringOverrun: return "ring overrun"
    case .vfEventRingFull: return "VF event ring full"
    case .parameter: return "parameter"
    case .bandwidthOverrun: return "bandwidth overrun"
    case .contextState: return "context state"
    case .noPingResponse: return "no ping response"
    case .eventRingFull: return "event ring full"
    case .incompatibleDevice: return "incompatible device"
    case .missedService: return "missed service"
    case .commandRingStopped: return "command ring stopped"
    case .commandAborted: return "command aborted"
    case .stopped: return "stopped"
    case .stoppedLengthInvalid: return "stopped (length invalid)"
    case .stoppedShortPacket: return "stopped (short packet)"
    case .maxExitLatencyTooLarge: return "exit latency"
    case .isochBufferOverrun: return "isoch overrun"
    case .eventLost: return "event lost"
    case .undefined: return "undefined"
    case .invalidStreamID: return "stream id"
    case .secondaryBandwidth: return "secondary bandwidth"
    case .splitTransaction: return "split transaction"
    case .other: return "other"
    case .timeout: return "timeout"
    case .badDevice: return "bad device"
    }
}

// MARK: - Events

struct XHCITransferEvent: Equatable {
    /// Physical address of the TRB that completed (or Event Data value when `eventData`).
    var trbPointer: UInt64
    /// Bytes NOT transferred (residual) of that TRB.
    var residual: UInt32
    var code: UInt8
    var slot: UInt8
    /// Device context index (DCI) of the endpoint.
    var endpoint: UInt8
    var eventData: Bool
    var error: USBError? { xhciCompletionError(code) }
}

struct XHCICommandCompletionEvent: Equatable {
    /// Physical address of the command TRB.
    var commandPointer: UInt64
    var parameter: UInt32
    var code: UInt8
    /// The slot an Enable Slot command allocated (and the command's slot otherwise).
    var slot: UInt8
    var error: USBError? { xhciCompletionError(code) }
}

enum XHCIEvent: Equatable {
    case transfer(XHCITransferEvent)
    case commandCompletion(XHCICommandCompletionEvent)
    /// Root hub port (from 1) whose PORTSC has change bits; read and clear them.
    case portStatusChange(port: UInt8, code: UInt8)
    /// Controller-wide: code 21 Event Ring Full, 32 Event Lost, ...
    case hostController(code: UInt8)
    case other(type: UInt8)
}

/// Decodes an event TRB (cycle bit ignored).
func xhciDecodeEvent(_ t: XHCITRB) -> XHCIEvent {
    let code = UInt8(t.d2 >> 24)
    switch t.type {
    case XHCITRBType.transferEvent:
        return .transfer(XHCITransferEvent(trbPointer: t.parameter, residual: t.d2 & 0xFF_FFFF, code: code,
                                           slot: t.slotID, endpoint: t.endpointID, eventData: t.d3 & 4 != 0))
    case XHCITRBType.commandCompletionEvent:
        return .commandCompletion(XHCICommandCompletionEvent(commandPointer: t.parameter & ~0xF,
                                                             parameter: t.d2 & 0xFF_FFFF, code: code,
                                                             slot: t.slotID))
    case XHCITRBType.portStatusChangeEvent:
        return .portStatusChange(port: UInt8(t.d0 >> 24), code: code)
    case XHCITRBType.hostControllerEvent:
        return .hostController(code: code)
    default:
        return .other(type: t.type)
    }
}

/// Encoders for the events (the fake controller in tests; also lets a
/// driver synthesize one).
extension XHCITRB {
    static func transferEvent(trb: UInt64, residual: UInt32, code: UInt8, slot: UInt8, endpoint: UInt8,
                              eventData: Bool = false) -> XHCITRB {
        XHCITRB(xhciLo(trb), xhciHi(trb), (residual & 0xFF_FFFF) | UInt32(code) << 24,
                xhciType(XHCITRBType.transferEvent) | xhciSlot(slot) | xhciEP(endpoint) | (eventData ? 4 : 0))
    }

    static func commandCompletionEvent(command: UInt64, code: UInt8, slot: UInt8, parameter: UInt32 = 0) -> XHCITRB {
        XHCITRB(xhciLo(command), xhciHi(command), (parameter & 0xFF_FFFF) | UInt32(code) << 24,
                xhciType(XHCITRBType.commandCompletionEvent) | xhciSlot(slot))
    }

    static func portStatusChangeEvent(port: UInt8, code: UInt8 = 1) -> XHCITRB {
        XHCITRB(UInt32(port) << 24, 0, UInt32(code) << 24, xhciType(XHCITRBType.portStatusChangeEvent))
    }

    static func hostControllerEvent(code: UInt8) -> XHCITRB {
        XHCITRB(0, 0, UInt32(code) << 24, xhciType(XHCITRBType.hostControllerEvent))
    }
}
