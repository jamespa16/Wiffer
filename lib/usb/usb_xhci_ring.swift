// lib/usb: xHCI rings over raw memory (xHCI 1.2 §4.9; USB_ROADMAP.md,
// "The ring layer is pure too").
//
// One ring is one segment of `trbCount` 16-byte TRBs in physically
// contiguous memory: in the kernel a 4 KiB frame from the PMM (256 TRBs,
// identity-mapped, so the pointer is the DMA address); in host tests any
// 64-byte-aligned buffer with a made-up physical base. `XHCIRingMemory`
// is the only thing that touches the memory; the ring structs are value
// types holding indices and cycle state, with no allocation after init.
//
// Ordering: a TRB is published by writing dwords 0-1, then dwords 2-3 as
// one seq-cst 8-byte atomic (dword 3 holds the cycle bit), so the
// controller can never see a valid cycle bit with stale contents. Event
// TRBs are read the other way round: dwords 2-3 with a seq-cst atomic
// load first, the rest after. The doorbell and ERDP writes are the
// kernel's (volatile MMIO); it must put a compiler barrier (bridge.h
// `compiler_barrier()` or `dma_fence()`) between the ring writes and the
// doorbell write, and between reading events and writing ERDP. x86 keeps
// stores in order, so no fence instruction is needed for WB memory.

/// Seq-cst compare-exchange of the 8-aligned word at p; returns the old value.
@inline(__always) func xhciCAS64(_ p: UnsafeMutableRawPointer, _ expected: UInt64, _ desired: UInt64) -> UInt64 {
    var e = UnsafeRawPointer(bitPattern: UInt(truncatingIfNeeded: expected))
    _ = _stdlib_atomicCompareExchangeStrongPtr(object: p.assumingMemoryBound(to: Optional<UnsafeRawPointer>.self),
                                               expected: &e,
                                               desired: UnsafeRawPointer(bitPattern: UInt(truncatingIfNeeded: desired)))
    return UInt64(UInt(bitPattern: e))
}

/// Seq-cst load of the 8-aligned word at p.
@inline(__always) func xhciAtomicLoad64(_ p: UnsafeMutableRawPointer) -> UInt64 { xhciCAS64(p, 0, 0) }

/// Seq-cst store of the 8-aligned word at p.
@inline(__always) func xhciAtomicStore64(_ p: UnsafeMutableRawPointer, _ v: UInt64) {
    var cur = xhciCAS64(p, 0, 0)
    while true {
        let seen = xhciCAS64(p, cur, v)
        if seen == cur { return }
        cur = seen
    }
}

/// One ring segment: `trbCount` TRBs at `base` (virtual) / `physical`.
struct XHCIRingMemory {
    let base: UnsafeMutableRawPointer
    let physical: UInt64
    let trbCount: Int

    /// TRBs in one 4 KiB frame: the expected ring size.
    static let trbsPerFrame = 256
    /// The event ring segment limits (ERST entry Ring Segment Size).
    static let minEventRingTRBs = 16
    static let maxEventRingTRBs = 4096

    /// nil if `physical` is not 64-byte aligned, `trbCount` is outside
    /// 2...4096, or the segment would cross a 64 KiB boundary.
    init?(base: UnsafeMutableRawPointer, physical: UInt64, trbCount: Int = XHCIRingMemory.trbsPerFrame) {
        guard physical & 63 == 0, UInt(bitPattern: base) & 63 == 0,
              trbCount >= 2, trbCount <= 4096 else { return nil }
        let last = physical &+ UInt64(trbCount * 16 - 1)
        guard last > physical, physical >> 16 == last >> 16 else { return nil }
        self.base = base; self.physical = physical; self.trbCount = trbCount
    }

    var byteCount: Int { trbCount * 16 }

    func physicalAddress(of index: Int) -> UInt64 {
        physical &+ UInt64(max(0, min(index, trbCount - 1)) * 16)
    }

    /// The TRB index of a physical address inside this segment, or nil.
    func index(ofPhysical p: UInt64) -> Int? {
        guard p >= physical, p & 15 == 0 else { return nil }
        let off = p - physical
        guard off < UInt64(trbCount * 16) else { return nil }
        return Int(off / 16)
    }

    func zero() {
        var i = 0
        while i < trbCount * 4 { base.storeBytes(of: 0, toByteOffset: i * 4, as: UInt32.self); i += 1 }
    }

    /// Dwords 2-3 of TRB `i` (one atomic load): (d2, d3).
    func loadControl(_ i: Int) -> (UInt32, UInt32) {
        let k = max(0, min(i, trbCount - 1))
        let v = UInt64(littleEndian: xhciAtomicLoad64(base + (k * 16 + 8)))
        return (UInt32(truncatingIfNeeded: v), UInt32(truncatingIfNeeded: v >> 32))
    }

    /// TRB `i`, control half first (atomic), then dwords 0-1.
    func load(_ i: Int) -> XHCITRB {
        let k = max(0, min(i, trbCount - 1))
        let (d2, d3) = loadControl(k)
        let d0 = UInt32(littleEndian: base.load(fromByteOffset: k * 16, as: UInt32.self))
        let d1 = UInt32(littleEndian: base.load(fromByteOffset: k * 16 + 4, as: UInt32.self))
        return XHCITRB(d0, d1, d2, d3)
    }

    /// Writes TRB `i`: dwords 0-1, then dwords 2-3 as one atomic store.
    func store(_ i: Int, _ t: XHCITRB) {
        let k = max(0, min(i, trbCount - 1))
        base.storeBytes(of: t.d0.littleEndian, toByteOffset: k * 16, as: UInt32.self)
        base.storeBytes(of: t.d1.littleEndian, toByteOffset: k * 16 + 4, as: UInt32.self)
        xhciAtomicStore64(base + (k * 16 + 8), (UInt64(t.d2) | UInt64(t.d3) << 32).littleEndian)
    }

    /// Rewrites only dword 3 of TRB `i` (atomically, with dword 2 kept).
    func storeControl3(_ i: Int, _ d3: UInt32) {
        let k = max(0, min(i, trbCount - 1))
        let (d2, _) = loadControl(k)
        xhciAtomicStore64(base + (k * 16 + 8), (UInt64(d2) | UInt64(d3) << 32).littleEndian)
    }
}

/// Where a TD went: physical addresses of its first and last TRB (match
/// the last against Transfer Event pointers).
struct XHCIEnqueued: Equatable {
    var first: UInt64
    var last: UInt64
}

/// A producer ring: the command ring or one endpoint's transfer ring.
///
/// TRB `trbCount - 1` is a Link TRB back to the start with Toggle Cycle,
/// rewritten on every wrap with the current cycle; the other
/// `trbCount - 1` TRBs are usable. Free space is accounted by
/// completions: `complete(trbPhysical:)` frees everything up to and
/// including the completed TRB, so a TD must end in a TRB that produces
/// an event (IOC), and the ring never overwrites a TRB the controller has
/// not finished.
struct XHCIProducerRing {
    let memory: XHCIRingMemory
    /// Next TRB to write (0 ..< trbCount - 1).
    private(set) var enqueueIndex = 0
    /// The producer cycle state (PCS).
    private(set) var cycle = true
    /// Oldest TRB not yet completed.
    private(set) var dequeueIndex = 0
    /// TRBs written and not yet completed.
    private(set) var inFlight = 0

    /// Zeroes the memory and writes the Link TRB (with a cycle bit the
    /// controller won't follow until the first wrap rewrites it).
    init(memory: XHCIRingMemory) {
        self.memory = memory
        memory.zero()
        memory.store(memory.trbCount - 1, XHCITRB.link(target: memory.physical, toggleCycle: true))
    }

    /// Usable TRBs (the Link TRB excluded).
    var capacity: Int { memory.trbCount - 1 }
    var freeCount: Int { capacity - inFlight }

    /// The value for CRCR (command ring) or an endpoint context's TR
    /// Dequeue Pointer: where the controller should start, with the
    /// cycle state in bit 0. Valid at init and after `abandon()`.
    var dequeuePointerForHardware: UInt64 {
        memory.physicalAddress(of: enqueueIndex) | (cycle ? 1 : 0)
    }

    /// Back to the freshly-initialized state (after a controller reset).
    mutating func reset() {
        self = XHCIProducerRing(memory: memory)
    }

    private mutating func advance(chain: Bool) {
        enqueueIndex += 1
        if enqueueIndex == capacity {
            var link = XHCITRB.link(target: memory.physical, toggleCycle: true, chain: chain)
            if cycle { link.d3 |= XHCITRBFlag.cycle }
            memory.store(capacity, link)
            enqueueIndex = 0
            cycle.toggle()
        }
    }

    /// Writes one TRB (cycle bit set here) and returns its physical
    /// address, or nil if the ring is full.
    mutating func enqueue(_ trb: XHCITRB) -> UInt64? {
        guard inFlight < capacity else { return nil }
        var t = trb
        t.d3 = (t.d3 & ~XHCITRBFlag.cycle) | (cycle ? XHCITRBFlag.cycle : 0)
        let at = enqueueIndex
        memory.store(at, t)
        inFlight += 1
        advance(chain: trb.chain)
        return memory.physicalAddress(of: at)
    }

    /// Writes a whole TD (`trbs`, chain bits as the caller set them) or
    /// nothing if it doesn't fit. The first TRB's cycle bit is flipped to
    /// valid last, so the controller never starts a half-written TD.
    mutating func enqueueTD(_ trbs: [XHCITRB]) -> XHCIEnqueued? {
        guard !trbs.isEmpty, trbs.count <= freeCount else { return nil }
        let firstIndex = enqueueIndex
        let firstCycle = cycle
        var last: UInt64 = 0
        for (k, trb) in trbs.enumerated() {
            var t = trb
            let valid = cycle
            // The first TRB goes in with the wrong cycle bit for now.
            let bit = k == 0 ? !valid : valid
            t.d3 = (t.d3 & ~XHCITRBFlag.cycle) | (bit ? XHCITRBFlag.cycle : 0)
            last = memory.physicalAddress(of: enqueueIndex)
            memory.store(enqueueIndex, t)
            inFlight += 1
            advance(chain: trb.chain)
        }
        var d3 = trbs[0].d3 & ~XHCITRBFlag.cycle
        if firstCycle { d3 |= XHCITRBFlag.cycle }
        memory.storeControl3(firstIndex, d3)
        return XHCIEnqueued(first: memory.physicalAddress(of: firstIndex), last: last)
    }

    /// The controller finished the TRB at `trbPhysical` (a Transfer Event
    /// or Command Completion pointer): frees it and everything before it.
    /// false (and nothing changes) if the pointer is not an in-flight TRB
    /// of this ring.
    mutating func complete(trbPhysical: UInt64) -> Bool {
        guard let idx = memory.index(ofPhysical: trbPhysical), idx < capacity, inFlight > 0 else { return false }
        let d = (idx - dequeueIndex + capacity) % capacity
        guard d < inFlight else { return false }
        inFlight -= d + 1
        dequeueIndex = (idx + 1) % capacity
        return true
    }

    /// True when `trbPhysical` is a TRB of this ring still in flight.
    func isInFlight(_ trbPhysical: UInt64) -> Bool {
        guard let idx = memory.index(ofPhysical: trbPhysical), idx < capacity, inFlight > 0 else { return false }
        return (idx - dequeueIndex + capacity) % capacity < inFlight
    }

    /// Drops every in-flight TRB (after Stop Endpoint or Reset Endpoint)
    /// and returns the pointer and cycle for Set TR Dequeue Pointer
    /// (`XHCITRB.setTRDequeuePointer(..., pointer:, cycle:)`).
    mutating func abandon() -> (pointer: UInt64, cycle: Bool) {
        inFlight = 0
        dequeueIndex = enqueueIndex
        return (memory.physicalAddress(of: enqueueIndex), cycle)
    }
}

/// The consumer side of interrupter 0's event ring (one segment).
struct XHCIEventRing {
    let memory: XHCIRingMemory
    private(set) var dequeueIndex = 0
    /// The consumer cycle state (CCS).
    private(set) var cycle = true

    /// Zeroes the memory (every TRB then has cycle 0: nothing to read).
    /// nil if the segment size is outside 16...4096 TRBs.
    init?(memory: XHCIRingMemory) {
        guard memory.trbCount >= XHCIRingMemory.minEventRingTRBs,
              memory.trbCount <= XHCIRingMemory.maxEventRingTRBs else { return nil }
        self.memory = memory
        memory.zero()
    }

    mutating func reset() {
        memory.zero(); dequeueIndex = 0; cycle = true
    }

    /// The next event TRB, or nil when the controller has written none.
    mutating func pop() -> XHCITRB? {
        let (_, d3) = memory.loadControl(dequeueIndex)
        guard (d3 & 1 != 0) == cycle else { return nil }
        let t = memory.load(dequeueIndex)
        dequeueIndex += 1
        if dequeueIndex == memory.trbCount { dequeueIndex = 0; cycle.toggle() }
        return t
    }

    /// The next event, decoded.
    mutating func popEvent() -> XHCIEvent? {
        guard let t = pop() else { return nil }
        return xhciDecodeEvent(t)
    }

    /// The software dequeue pointer (next TRB to read).
    var dequeuePointer: UInt64 { memory.physicalAddress(of: dequeueIndex) }

    /// The 64-bit value to write to ERDP after draining: the dequeue
    /// pointer, segment index 0 (DESI), and EHB (bit 3, write-1-to-clear)
    /// when `clearBusy`.
    func erdpValue(clearBusy: Bool = true) -> UInt64 {
        dequeuePointer | (clearBusy ? 8 : 0)
    }

    /// The one Event Ring Segment Table entry (16 bytes: base, size).
    var erstEntry: XHCITRB {
        XHCITRB(UInt32(truncatingIfNeeded: memory.physical), UInt32(truncatingIfNeeded: memory.physical >> 32),
                UInt32(memory.trbCount), 0)
    }

    /// Writes the ERST entry at `at` (64-byte aligned; its own memory,
    /// not inside the ring). Program ERSTSZ = 1, ERSTBA = its physical
    /// address, ERDP = `erdpValue(clearBusy: false)`.
    func writeERSTEntry(at p: UnsafeMutableRawPointer) {
        let e = erstEntry
        p.storeBytes(of: e.d0.littleEndian, toByteOffset: 0, as: UInt32.self)
        p.storeBytes(of: e.d1.littleEndian, toByteOffset: 4, as: UInt32.self)
        p.storeBytes(of: e.d2.littleEndian, toByteOffset: 8, as: UInt32.self)
        p.storeBytes(of: e.d3.littleEndian, toByteOffset: 12, as: UInt32.self)
    }
}
