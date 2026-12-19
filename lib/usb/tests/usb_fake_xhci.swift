// A scripted fake xHCI controller for the ring tests: it consumes the
// command ring and transfer rings the way a controller does (cycle bits,
// Link TRBs with Toggle Cycle), and produces events on an event ring with
// its own producer cycle state, honouring ERDP (it never overwrites
// events software has not released; extra events wait in a backlog).

/// Test memory with a made-up physical base, freed by `free()`.
struct FakeFrame {
    let base: UnsafeMutableRawPointer
    let physical: UInt64
    let size: Int

    init(physical: UInt64, size: Int = 4096) {
        base = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 4096)
        self.physical = physical; self.size = size
        var i = 0
        while i < size { base.storeBytes(of: 0, toByteOffset: i, as: UInt8.self); i += 1 }
    }

    func free() { base.deallocate() }
}

final class FakeXHCI {
    var frames: [FakeFrame] = []

    // Command ring consumer.
    var commandDequeue: UInt64 = 0
    var commandCycle = true

    // Transfer ring consumers, by (slot, dci).
    struct Endpoint {
        var slot: UInt8
        var dci: UInt8
        var dequeue: UInt64
        var cycle: Bool
    }
    var endpoints: [Endpoint] = []

    // Event ring producer.
    var eventBase: UInt64 = 0
    var eventCount = 0
    var eventEnqueue = 0
    var eventCycle = true
    /// Software's dequeue index (from ERDP).
    var eventSoftwareDequeue = 0
    var backlog: [XHCITRB] = []
    var ehb = false

    // Scripting.
    var nextSlot: UInt8 = 1
    /// Completion codes for the next commands (default Success).
    var commandCodes: [UInt8] = []
    /// Per-transfer-TRB result: (completion code, residual) for TRBs with IOC.
    var transferResult: (XHCITRB) -> (UInt8, UInt32) = { _ in (1, 0) }

    // Counters.
    var commandsRun = 0
    var transfersRun = 0
    var linksFollowed = 0
    var eventsPosted = 0
    var protocolErrors: [String] = []

    func addFrame(_ f: FakeFrame) { frames.append(f) }

    func pointer(_ phys: UInt64) -> UnsafeMutableRawPointer? {
        for f in frames where phys >= f.physical && phys + 16 <= f.physical + UInt64(f.size) {
            return f.base + Int(phys - f.physical)
        }
        return nil
    }

    func read(_ phys: UInt64) -> XHCITRB? {
        guard let p = pointer(phys) else { return nil }
        return XHCITRB(p.load(fromByteOffset: 0, as: UInt32.self), p.load(fromByteOffset: 4, as: UInt32.self),
                       p.load(fromByteOffset: 8, as: UInt32.self), p.load(fromByteOffset: 12, as: UInt32.self))
    }

    func write(_ phys: UInt64, _ t: XHCITRB) {
        guard let p = pointer(phys) else { protocolErrors.append("event write outside memory"); return }
        p.storeBytes(of: t.d0, toByteOffset: 0, as: UInt32.self)
        p.storeBytes(of: t.d1, toByteOffset: 4, as: UInt32.self)
        p.storeBytes(of: t.d2, toByteOffset: 8, as: UInt32.self)
        p.storeBytes(of: t.d3, toByteOffset: 12, as: UInt32.self)
    }

    // MARK: Registers

    /// CRCR write: ring pointer with RCS in bit 0.
    func writeCRCR(_ v: UInt64) { commandDequeue = v & ~0x3F; commandCycle = v & 1 != 0 }

    /// ERSTBA/ERSTSZ from the one ERST entry, then ERDP.
    func programEventRing(erstEntry e: XHCITRB, erdp: UInt64) {
        eventBase = UInt64(e.d0) | UInt64(e.d1) << 32
        eventCount = Int(e.d2 & 0xFFFF)
        eventEnqueue = 0; eventCycle = true
        writeERDP(erdp)
    }

    /// ERDP write: releases events up to the pointer, clears EHB if bit 3.
    func writeERDP(_ v: UInt64) {
        let p = v & ~0xF
        if p >= eventBase, p < eventBase + UInt64(eventCount * 16) {
            eventSoftwareDequeue = Int((p - eventBase) / 16)
        } else {
            protocolErrors.append("ERDP outside the event ring")
        }
        if v & 8 != 0 { ehb = false }
        flushBacklog()
    }

    /// An endpoint context's TR Dequeue Pointer (Configure Endpoint, Set TR Dequeue Pointer).
    func setDequeue(slot: UInt8, dci: UInt8, pointer v: UInt64) {
        for i in 0..<endpoints.count where endpoints[i].slot == slot && endpoints[i].dci == dci {
            endpoints[i].dequeue = v & ~0xF; endpoints[i].cycle = v & 1 != 0
            return
        }
        endpoints.append(Endpoint(slot: slot, dci: dci, dequeue: v & ~0xF, cycle: v & 1 != 0))
    }

    // MARK: Events

    var eventRingFull: Bool { (eventEnqueue + 1) % eventCount == eventSoftwareDequeue }

    func post(_ t: XHCITRB) {
        if !backlog.isEmpty || eventRingFull { backlog.append(t); return }
        emit(t)
    }

    private func emit(_ t: XHCITRB) {
        var e = t
        e.d3 = (e.d3 & ~1) | (eventCycle ? 1 : 0)
        write(eventBase + UInt64(eventEnqueue * 16), e)
        eventEnqueue += 1
        if eventEnqueue == eventCount { eventEnqueue = 0; eventCycle.toggle() }
        eventsPosted += 1
        ehb = true
    }

    func flushBacklog() {
        while !backlog.isEmpty && !eventRingFull { emit(backlog.removeFirst()) }
    }

    // MARK: Consumers

    /// Doorbell 0: runs up to `limit` commands.
    @discardableResult
    func runCommands(limit: Int = Int.max) -> Int {
        var n = 0
        var guardSteps = 0
        while n < limit {
            guardSteps += 1
            if guardSteps > 100_000 { protocolErrors.append("command ring loops"); break }
            guard let t = read(commandDequeue) else { protocolErrors.append("command ring outside memory"); break }
            if t.cycle != commandCycle { break }
            if t.type == XHCITRBType.link {
                if t.d3 & XHCITRBFlag.toggleCycle != 0 { commandCycle.toggle() }
                commandDequeue = t.parameter & ~0xF
                linksFollowed += 1
                continue
            }
            var slot = t.slotID
            var code: UInt8 = commandCodes.isEmpty ? 1 : commandCodes.removeFirst()
            switch t.type {
            case XHCITRBType.enableSlot:
                if code == 1 { slot = nextSlot; nextSlot &+= 1 }
            case XHCITRBType.noOpCommand, XHCITRBType.disableSlot, XHCITRBType.addressDevice,
                 XHCITRBType.configureEndpoint, XHCITRBType.evaluateContext, XHCITRBType.resetEndpoint,
                 XHCITRBType.stopEndpoint, XHCITRBType.resetDevice:
                break
            case XHCITRBType.setTRDequeuePointer:
                setDequeue(slot: t.slotID, dci: t.endpointID, pointer: t.parameter)
            default:
                code = 5 // TRB Error
            }
            post(XHCITRB.commandCompletionEvent(command: commandDequeue, code: code, slot: slot))
            commandDequeue += 16
            commandsRun += 1
            n += 1
        }
        return n
    }

    /// Doorbell for (slot, dci): runs up to `limit` transfer TRBs.
    @discardableResult
    func runEndpoint(slot: UInt8, dci: UInt8, limit: Int = Int.max) -> Int {
        guard let ei = endpoints.firstIndex(where: { $0.slot == slot && $0.dci == dci }) else {
            protocolErrors.append("doorbell for an unconfigured endpoint"); return 0
        }
        var n = 0
        var guardSteps = 0
        while n < limit {
            guardSteps += 1
            if guardSteps > 100_000 { protocolErrors.append("transfer ring loops"); break }
            let at = endpoints[ei].dequeue
            guard let t = read(at) else { protocolErrors.append("transfer ring outside memory"); break }
            if t.cycle != endpoints[ei].cycle { break }
            if t.type == XHCITRBType.link {
                if t.d3 & XHCITRBFlag.toggleCycle != 0 { endpoints[ei].cycle.toggle() }
                endpoints[ei].dequeue = t.parameter & ~0xF
                linksFollowed += 1
                continue
            }
            if t.ioc {
                let (code, residual) = transferResult(t)
                post(XHCITRB.transferEvent(trb: at, residual: residual, code: code, slot: slot, endpoint: dci))
            }
            endpoints[ei].dequeue = at + 16
            transfersRun += 1
            n += 1
        }
        return n
    }
}
