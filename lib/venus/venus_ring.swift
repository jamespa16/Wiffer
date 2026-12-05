// lib/venus: the Venus command ring in shared memory (VENUS_ROADMAP.md, VK6a/b).
//
// One single-producer (guest) single-consumer (host ring thread) byte ring
// in a HOST3D blob (blob id 0, MAPPABLE), described to the host by
// vkCreateRingMESA. The layout is Mesa's (vn_ring_get_layout):
//
//   offset 0      head    uint32  written by the host: bytes consumed
//   offset 64     tail    uint32  written by the guest: bytes published
//   offset 128    status  uint32  host bits: IDLE 1, FATAL 2, ALIVE 4
//   offset 192    buffer  bufferSize bytes (a power of two, <= 16 MiB)
//   192 + size    extra   4 bytes (vkWriteRingExtraMESA; unused here)
//
// head and tail are free-running 32-bit byte counts: a position p is at
// buffer[p & (size - 1)], and the bytes in flight are tail - head (mod
// 2^32), never more than the buffer. A command's sequence number is the
// tail right after it; it is done once the head has reached it. The host
// reads tail - head bytes as one stream, so a command may wrap around the
// end of the buffer. The host updates head after each command it runs,
// and when it has had no work for idleTimeout ns it sets IDLE and sleeps
// until vkNotifyRingMESA (sent by SUBMIT_3D, not through the ring).
//
// Memory ordering: head/status/tail are accessed with sequentially
// consistent atomics (the stdlib's pointer-sized compare-exchange,
// `lock cmpxchg` on x86-64, available freestanding), on the 8-byte word
// that holds each 32-bit field; the other 4 bytes of each word are ours
// (padding the host never touches). The tail store is a full barrier, so
// the buffer bytes are visible before the tail, and the status load after
// it can't be reordered before it (the guest half of the IDLE handshake:
// the host sets IDLE, then re-reads the tail).

/// VkRingStatusFlagBitsMESA.
struct VenusRingStatus: OptionSet, Equatable {
    var rawValue: UInt32
    init(rawValue: UInt32) { self.rawValue = rawValue }
    /// The ring thread is asleep: send vkNotifyRingMESA.
    static let idle = VenusRingStatus(rawValue: 1)
    /// The host gave up on the ring (bad command, bad layout).
    static let fatal = VenusRingStatus(rawValue: 2)
    /// Watchdog bit (only with VkRingMonitorInfoMESA, which we don't send).
    static let alive = VenusRingStatus(rawValue: 4)
}

/// Where the ring's parts are inside its blob.
struct VenusRingLayout: Equatable {
    static let headOffset = 0
    static let tailOffset = 64
    static let statusOffset = 128
    static let bufferOffset = 192
    /// virglrenderer's VKR_RING_BUFFER_MAX_SIZE.
    static let maxBufferSize = 16 << 20
    static let minBufferSize = 4096

    let bufferSize: Int
    let extraOffset: Int
    let extraSize: Int
    /// Bytes the host is told the ring covers (VkRingCreateInfoMESA.size).
    let size: Int
    /// The blob to allocate (size rounded up to 4 KiB).
    let blobSize: Int

    /// nil unless bufferSize is a power of two in 4 KiB ... 16 MiB.
    init?(bufferSize: Int, extraSize: Int = 4) {
        guard bufferSize >= VenusRingLayout.minBufferSize, bufferSize <= VenusRingLayout.maxBufferSize,
              bufferSize & (bufferSize - 1) == 0, extraSize >= 0, extraSize <= 4096 else { return nil }
        self.bufferSize = bufferSize
        extraOffset = VenusRingLayout.bufferOffset + bufferSize
        self.extraSize = extraSize
        size = extraOffset + extraSize
        blobSize = (size + 4095) & ~4095
    }

    /// The create info for vkCreateRingMESA (no monitor, no priority).
    func createInfo(resourceID: UInt32, idleTimeoutNanoseconds: UInt64) -> VkRingCreateInfoMESA {
        VkRingCreateInfoMESA(resourceId: resourceID, offset: 0, size: UInt64(size),
                             idleTimeout: idleTimeoutNanoseconds,
                             headOffset: UInt64(VenusRingLayout.headOffset),
                             tailOffset: UInt64(VenusRingLayout.tailOffset),
                             statusOffset: UInt64(VenusRingLayout.statusOffset),
                             bufferOffset: UInt64(VenusRingLayout.bufferOffset),
                             bufferSize: UInt64(bufferSize),
                             extraOffset: UInt64(extraOffset), extraSize: UInt64(extraSize))
    }
}

// MARK: - Atomics on shared memory

/// Seq-cst compare-exchange of the 8-aligned word at p; the old value.
@inline(__always) func venusCAS64(_ p: UnsafeMutableRawPointer, _ expected: UInt64, _ desired: UInt64) -> UInt64 {
    var e = UnsafeRawPointer(bitPattern: UInt(truncatingIfNeeded: expected))
    _ = _stdlib_atomicCompareExchangeStrongPtr(object: p.assumingMemoryBound(to: Optional<UnsafeRawPointer>.self),
                                               expected: &e,
                                               desired: UnsafeRawPointer(bitPattern: UInt(truncatingIfNeeded: desired)))
    return UInt64(UInt(bitPattern: e))
}

/// Seq-cst load of the uint32 in the low half of the 8-aligned word at p.
@inline(__always) func venusAtomicLoad32(_ p: UnsafeMutableRawPointer) -> UInt32 {
    UInt32(truncatingIfNeeded: venusCAS64(p, 0, 0))
}

/// Seq-cst store of the uint32 in the low half of the 8-aligned word at p
/// (the high half is kept).
@inline(__always) func venusAtomicStore32(_ p: UnsafeMutableRawPointer, _ v: UInt32) {
    var cur = venusCAS64(p, 0, 0)
    while true {
        let want = (cur & 0xffff_ffff_0000_0000) | UInt64(v)
        let seen = venusCAS64(p, cur, want)
        if seen == cur { return }
        cur = seen
    }
}

// MARK: - Ring

/// Bytes between a host head and the guest's position `cur` (mod 2^32), or
/// nil if the head can't be right (more than a buffer behind, or ahead).
func venusRingInFlight(cur: UInt32, head: UInt32, bufferSize: Int) -> Int? {
    let n = Int(cur &- head)
    return n <= bufferSize ? n : nil
}

/// Whether the head has passed position `seqno`; both are at most `cur`
/// and within a buffer of it, so distances back from `cur` order them.
func venusRingReached(_ seqno: UInt32, head: UInt32, cur: UInt32) -> Bool {
    (cur &- head) <= (cur &- seqno)
}

/// The guest side of a ring over mapped shared memory.
final class VenusRing {
    let layout: VenusRingLayout
    let base: UnsafeMutableRawPointer
    /// The free-running tail: bytes written so far (mod 2^32).
    private(set) var cur: UInt32 = 0
    private let mask: UInt32

    /// `base` must be 8-aligned and cover `layout.size` bytes. Zeroes the
    /// whole ring (the host requires head and status to start at 0).
    init(layout: VenusRingLayout, base: UnsafeMutableRawPointer) {
        self.layout = layout
        self.base = base
        mask = UInt32(truncatingIfNeeded: layout.bufferSize - 1)
        base.initializeMemory(as: UInt8.self, repeating: 0, count: layout.size)
    }

    var head: UInt32 { venusAtomicLoad32(base + VenusRingLayout.headOffset) }
    var status: VenusRingStatus { VenusRingStatus(rawValue: venusAtomicLoad32(base + VenusRingLayout.statusOffset)) }

    /// Bytes in flight given a head the host wrote, or nil if that head is
    /// impossible (ahead of the tail or more than a buffer behind it).
    func inFlight(head: UInt32) -> Int? { venusRingInFlight(cur: cur, head: head, bufferSize: layout.bufferSize) }

    /// Whether position `seqno` (<= cur) has been consumed, given a valid head.
    func reached(_ seqno: UInt32, head: UInt32) -> Bool { venusRingReached(seqno, head: head, cur: cur) }

    /// Copy bytes in at the tail (the caller made sure they fit) and advance
    /// `cur`. Not visible to the host until `publish()`.
    func write(_ bytes: [UInt8]) {
        let n = bytes.count
        guard n > 0, n <= layout.bufferSize else { return }
        let off = Int(cur & mask)
        let buf = base + VenusRingLayout.bufferOffset
        bytes.withUnsafeBytes { src in
            guard let s = src.baseAddress else { return }
            let first = min(n, layout.bufferSize - off)
            (buf + off).copyMemory(from: s, byteCount: first)
            if first < n { buf.copyMemory(from: s + first, byteCount: n - first) }
        }
        cur &+= UInt32(truncatingIfNeeded: n)
    }

    /// Publish the tail (a full barrier: earlier buffer writes come first).
    func publish() {
        venusAtomicStore32(base + VenusRingLayout.tailOffset, cur)
    }
}
