// VK3: virtio-gpu 3D: capsets, contexts, SUBMIT_3D, fences, blobs and the
// host-visible region (VENUS_ROADMAP.md, as corrected by "Kernel
// requirements from VK6").
//
// Only with VIRGL, RESOURCE_BLOB and CONTEXT_INIT negotiated and a
// host-visible shared memory region (shmid 1): `gpu3D` is nil otherwise
// (stock virtio-vga, no virtio-gpu at all), and everything here reports
// "no device".
//
// - Capsets (VK3a): GET_CAPSET_INFO for every index at init; GET_CAPSET
//   on demand, cached per (id, version), at most 64 KiB (a response over
//   the slot's 3 KiB goes to its own buffer). Raw bytes: the kernel never
//   parses them.
// - Contexts (VK3b): CTX_CREATE with a kernel-chosen id (1, 2, ..., never
//   reused) and context_init = the capset id; CTX_DESTROY waits (at most
//   1 s) for the context's fences first. Fence timelines: ring_idx 0 ..<
//   ringCount (at most 64), each with its own sequence numbers 1, 2, ...
// - SUBMIT_3D: the caller's bytes (a multiple of 4, at most 64 KiB)
//   copied into the request (up to 992 bytes) or a frame buffer chained as
//   the extra out descriptor. Synchronous unless fenced, so a context's
//   commands reach the device in call order (QEMU runs the control queue
//   in order).
// - Fences (VK3c): a fenced SUBMIT_3D carries FLAG_FENCE | INFO_RING_IDX
//   and is *detached*: nobody waits on its slot. The host answers when the
//   fence retires (ring 0, the CPU timeline: when it has consumed the
//   submit). `collect()` (task context) finishes detached slots: the
//   (context, ring) timeline's signalled seq moves up, the extra buffer is
//   freed, waiters are woken. Completion comes from the used ring through
//   MSI-X (Vector.gpu: the handler reaps and unparks the `gpud` task,
//   which collects) when the device and the APIC allow it, otherwise
//   `gpud` and the waiters poll every tick while fences are out. Detached
//   slots are capped (`maxFencedInFlight`) so the 2D path and synchronous
//   commands always find a slot. A fence on a ring the host never set up
//   (Venus: a ring_idx no VkQueue is bound to) never retires: its slot
//   stays out for good. Callers must fence only rings they bound.
// - Blobs (VK3d): RESOURCE_CREATE_BLOB on a context (kernel resource id,
//   the caller's blob_mem / blob_flags / blob_id, size in pages, no
//   entries), then CTX_ATTACH_RESOURCE; a MAPPABLE blob is mapped at once
//   with RESOURCE_MAP_BLOB at an offset from the region allocator, and its
//   map_info (caching) kept. Closing: RESOURCE_UNMAP_BLOB, DETACH (if the
//   context lives), RESOURCE_UNREF; the region range is freed by the
//   caller once no process can still reach it (gpu_user.swift).
// - The region (VK3d/f): the whole host-visible BAR is mapped once,
//   write-back, with 2 MiB pages (`hostVisible`, so the kernel can read a
//   blob); `region` hands out page-aligned offsets (first fit, merged on
//   release). Processes map their blobs' ranges with 4 KiB pages and the
//   caching map_info asks for (VK4).

enum GPUCapsetID {
    static let virgl: UInt32 = 1
    static let virgl2: UInt32 = 2
    static let venus: UInt32 = 4
}

enum GPUBlobMem {
    static let guest: UInt32 = 1
    static let host3D: UInt32 = 2
    static let host3DGuest: UInt32 = 3
}

enum GPUBlobFlag {
    static let mappable: UInt32 = 1
    static let shareable: UInt32 = 2
    static let crossDevice: UInt32 = 4
    static let all: UInt32 = 7
}

/// RESOURCE_MAP_BLOB's map_info (VIRTIO_GPU_MAP_CACHE_*).
enum GPUMapCache {
    static let mask: UInt32 = 0x0F
    static let none: UInt32 = 0
    static let cached: UInt32 = 1
    static let uncached: UInt32 = 2
    static let writeCombined: UInt32 = 3

    /// The process mapping's caching for a map_info: CACHED → WB,
    /// UNCACHED → UC, WC → WC; anything else (NONE, unknown) UC.
    static func pageFlags(_ info: UInt32) -> PageFlags {
        switch info & mask {
        case cached: return .writeBack
        case writeCombined: return .writeCombining
        default: return .uncached
        }
    }

    static func name(_ info: UInt32) -> String {
        switch info & mask {
        case none: return "none"
        case cached: return "cached"
        case uncached: return "uncached"
        case writeCombined: return "wc"
        default: return "?"
        }
    }
}

struct GPUCapsetInfo {
    var id: UInt32
    var maxVersion: UInt32
    var maxSize: UInt32
}

/// First-fit allocator of page-aligned ranges in [0, size) (the
/// host-visible region). Free ranges are kept sorted and merged.
struct GPURangeAllocator {
    let size: UInt64
    private(set) var free: [(offset: UInt64, length: UInt64)]

    init(size: UInt64) {
        self.size = size & ~UInt64(4095)
        free = self.size > 0 ? [(0, self.size)] : []
    }

    var freeBytes: UInt64 {
        var n: UInt64 = 0
        for f in free { n += f.length }
        return n
    }

    /// `length` bytes (rounded up to pages), or nil if no run is long enough.
    mutating func allocate(_ length: UInt64) -> UInt64? {
        guard length > 0, length <= size else { return nil }
        let n = (length + 4095) & ~UInt64(4095)
        for i in 0..<free.count where free[i].length >= n {
            let at = free[i].offset
            if free[i].length == n { free.remove(at: i) } else { free[i] = (at + n, free[i].length - n) }
            return at
        }
        return nil
    }

    /// Give back a range `allocate` returned. A range that overlaps a free
    /// one or leaves the region is refused (false): a bug, not data.
    @discardableResult
    mutating func release(_ offset: UInt64, _ length: UInt64) -> Bool {
        let n = (length + 4095) & ~UInt64(4095)
        guard n > 0, offset % 4096 == 0, offset <= size, n <= size - offset else { return false }
        var i = 0
        while i < free.count && free[i].offset < offset { i += 1 }
        if i > 0 && free[i - 1].offset + free[i - 1].length > offset { return false }
        if i < free.count && offset + n > free[i].offset { return false }
        free.insert((offset, n), at: i)
        if i + 1 < free.count && free[i].offset + free[i].length == free[i + 1].offset {
            free[i].length += free[i + 1].length
            free.remove(at: i + 1)
        }
        if i > 0 && free[i - 1].offset + free[i - 1].length == free[i].offset {
            free[i - 1].length += free[i].length
            free.remove(at: i)
        }
        return true
    }
}

/// A context on the host (CTX_CREATE). Timelines under gpu3DLock.
final class GPUContext3D {
    let id: UInt32
    let capsetID: UInt32
    let ringCount: Int
    /// Per ring: the last fence seq handed out, and the last signalled.
    var submitted: [UInt64]
    var signaled: [UInt64]
    /// Fenced submits not yet collected.
    var outstanding = 0
    var alive = true
    /// Fenced submits the host answered with an error (they still count
    /// as signalled: the command is done).
    var fenceErrors = 0

    init(id: UInt32, capsetID: UInt32, ringCount: Int) {
        self.id = id
        self.capsetID = capsetID
        self.ringCount = ringCount
        submitted = [UInt64](repeating: 0, count: ringCount)
        signaled = [UInt64](repeating: 0, count: ringCount)
    }
}

/// A blob resource (RESOURCE_CREATE_BLOB).
final class GPUBlob3D {
    let resourceID: UInt32
    /// Bytes (page multiple).
    let size: UInt64
    let memory: UInt32
    let flags: UInt32
    let blobID: UInt64
    let context: GPUContext3D
    /// Where MAP_BLOB put it in the host-visible region (mappable blobs).
    var regionOffset: UInt64? = nil
    var mapInfo: UInt32 = 0
    var closed = false

    init(resourceID: UInt32, size: UInt64, memory: UInt32, flags: UInt32, blobID: UInt64, context: GPUContext3D) {
        self.resourceID = resourceID
        self.size = size
        self.memory = memory
        self.flags = flags
        self.blobID = blobID
        self.context = context
    }
}

/// Guards GPU3D's contexts, timelines, slot records, region and counters
/// (a global: a SpinLock needs a fixed address). Never from an interrupt.
var gpu3DLock = SpinLock()

/// How a fence wait ended.
enum GPUFenceWait { case signaled, timedOut, interrupted }

final class GPU3D {
    static let maxSubmit = 64 * 1024
    static let maxCapset = 64 * 1024
    static let maxRings = 64
    /// SUBMIT_3D bytes that fit in the request area after its 32-byte header.
    static let inlineSubmit = GPUControlQueue.requestBytes - 32

    let gpu: VirtioGPU
    let capsets: [GPUCapsetInfo]
    let hostVisiblePhys: UInt
    let hostVisibleSize: UInt64
    /// The whole region, mapped write-back in the kernel.
    let hostVisible: UnsafeMutableRawPointer
    private(set) var region: GPURangeAllocator
    /// Detached (fenced) slots may use at most this many of the control queue's.
    let maxFencedInFlight: Int
    private(set) var fencedInFlight = 0
    /// MSI-X completions (else polled).
    let interrupts: Bool
    /// Woken when fences signal (fence waits, and `wait` on GPU fds).
    let waits = WaitList()

    // Per control-queue slot: the fenced submit it carries.
    private var slotContext: [GPUContext3D?]
    private var slotRing: [Int]
    private var slotSeq: [UInt64]
    private var slotExtra: [(phys: UInt, frames: Int)]

    private var capsetCache: [(id: UInt32, version: UInt32, bytes: [UInt8])] = []
    private var nextContextID: UInt32 = 0
    private(set) var liveContexts = 0
    private(set) var liveBlobs = 0
    // Counters (`gpu` prints them).
    private(set) var contextsCreated = 0
    private(set) var blobsCreated = 0
    private(set) var submits = 0
    private(set) var fencedSubmits = 0
    private(set) var fencesSignaled = 0
    private(set) var fenceErrors = 0
    private(set) var abandonedFences = 0
    private(set) var submitFrames = 0

    private init(gpu: VirtioGPU, capsets: [GPUCapsetInfo], phys: UInt, size: UInt64, virt: UnsafeMutableRawPointer,
                 interrupts: Bool) {
        self.gpu = gpu
        self.capsets = capsets
        hostVisiblePhys = phys
        hostVisibleSize = size
        hostVisible = virt
        region = GPURangeAllocator(size: size)
        self.interrupts = interrupts
        let n = gpu.control.slotCount
        maxFencedInFlight = max(1, n - 6)
        slotContext = [GPUContext3D?](repeating: nil, count: n)
        slotRing = [Int](repeating: 0, count: n)
        slotSeq = [UInt64](repeating: 0, count: n)
        slotExtra = [(phys: UInt, frames: Int)](repeating: (0, 0), count: n)
    }

    /// Bring up the 3D side of `gpu` (after DRIVER_OK): the capset list and
    /// the host-visible region. Nil (with a message if something is wrong)
    /// without the 3D features.
    static func probe(_ gpu: VirtioGPU, interrupts: Bool) -> GPU3D? {
        let v = gpu.transport
        guard v.has(VirtioGPUFeature.virgl), v.has(VirtioGPUFeature.resourceBlob),
              v.has(VirtioGPUFeature.contextInit) else { return nil }
        guard let shm = v.sharedMemory.first(where: { $0.id == 1 }), shm.length > 0 else {
            print("gpu0: 3D features but no host-visible region: 3D off")
            return nil
        }
        // Map it all at once (1 GiB under run.sh --venus). 2 MiB pages need
        // 2 MiB alignment: a BAR is aligned to its size, so a region of at
        // least 2 MiB that fills its BAR is. Anything odd: use what fits.
        let huge: UInt64 = 1 << 21
        let start = (shm.phys + huge - 1) & ~(huge - 1)
        let end = (shm.phys + shm.length) & ~(huge - 1)
        guard start == shm.phys, end > start, end - start <= 1 << 36,
              let virt = mapMMIOLarge(UInt(start), Int(end - start), caching: .writeBack) else {
            print("gpu0: host-visible region at 0x\(hexDigits(shm.phys, 1)) (\(shm.length >> 20) MiB) can't be mapped: 3D off")
            return nil
        }
        var caps: [GPUCapsetInfo] = []
        for i in 0..<gpu.numCapsets {
            let info = try? gpu.control.call(GPUCmd.getCapsetInfo, expect: GPUResp.okCapsetInfo, minLength: 40,
                                             build: { q in q.gpuPut32(24, UInt32(i)); return 32 }) { r, _ in
                GPUCapsetInfo(id: r.gpu32(24), maxVersion: r.gpu32(28), maxSize: r.gpu32(32))
            }
            if let info, info.id != 0 { caps.append(info) }
        }
        return GPU3D(gpu: gpu, capsets: caps, phys: UInt(start), size: end - start, virt: virt,
                     interrupts: interrupts)
    }

    var regionFreeBytes: UInt64 {
        let f = gpu3DLock.acquireIRQ()
        defer { gpu3DLock.releaseIRQ(f) }
        return region.freeBytes
    }

    // MARK: Capsets (VK3a)

    func capsetInfo(_ id: UInt32) -> GPUCapsetInfo? { capsets.first { $0.id == id } }

    /// GET_CAPSET(id, version): the raw bytes (as many as the device wrote,
    /// at most the advertised size and 64 KiB). Nil: no such capset (or a
    /// version past its maximum).
    func capset(id: UInt32, version: UInt32) throws(GPUError) -> [UInt8]? {
        guard let info = capsetInfo(id), version <= info.maxVersion else { return nil }
        let f = gpu3DLock.acquireIRQ()
        let cached = gpuCapsetOwnBuffer ? nil : capsetCache.first { $0.id == id && $0.version == version }?.bytes
        gpu3DLock.releaseIRQ(f)
        if let cached { return cached }
        let size = Int(min(info.maxSize, UInt32(GPU3D.maxCapset)))
        guard size > 0 else { throw .badRequest }
        let total = GPUControlQueue.headerSize + size
        var response: (phys: UInt, length: Int)? = nil
        var frames = 0
        if total > GPUControlQueue.responseBytes || gpuCapsetOwnBuffer {
            frames = (total + frameSize - 1) / frameSize
            guard let phys = pmm.allocate(count: frames) else { throw .outOfMemory }
            pmm.identity(phys).initializeMemory(as: UInt8.self, repeating: 0, count: frames * frameSize)
            response = (phys, total)
        }
        var bytes: [UInt8] = []
        do throws(GPUError) {
            bytes = try gpu.control.call(GPUCmd.getCapset, response: response, expect: GPUResp.okCapset,
                                         build: { q in q.gpuPut32(24, id); q.gpuPut32(28, version); return 32 }) { r, length in
                let n = min(size, length - GPUControlQueue.headerSize)
                return Array(UnsafeRawBufferPointer(start: r + GPUControlQueue.headerSize, count: max(n, 0)))
            }
        } catch {
            // A timed-out command may still write the buffer: keep it.
            if let response, error != .timeout { pmm.free(response.phys, count: frames) }
            throw error
        }
        if let response { pmm.free(response.phys, count: frames) }
        let g = gpu3DLock.acquireIRQ()
        if capsetCache.count < 16 && !gpuCapsetOwnBuffer { capsetCache.append((id, version, bytes)) }
        gpu3DLock.releaseIRQ(g)
        return bytes
    }

    // MARK: Contexts (VK3b)

    /// CTX_CREATE with context_init = `capsetID` and `ringCount` fence
    /// timelines (1 ... 64). `name` is the host's debug name (≤ 63 bytes).
    func createContext(capsetID: UInt32, ringCount: Int, name: String) throws(GPUError) -> GPUContext3D {
        guard capsetID <= 0xFF, capsetInfo(capsetID) != nil, ringCount >= 1, ringCount <= GPU3D.maxRings else {
            throw .badRequest
        }
        let f = gpu3DLock.acquireIRQ()
        nextContextID &+= 1
        if nextContextID == 0 { nextContextID = 1 }
        let id = nextContextID
        gpu3DLock.releaseIRQ(f)
        let nameBytes = Array(name.utf8.prefix(63))
        try gpu.control.call(GPUCmd.ctxCreate) { q in
            q.gpuPut32(16, id)
            q.gpuPut32(24, UInt32(nameBytes.count))
            q.gpuPut32(28, capsetID)
            for (i, b) in nameBytes.enumerated() { q.storeBytes(of: b, toByteOffset: 32 + i, as: UInt8.self) }
            return 96
        }
        let ctx = GPUContext3D(id: id, capsetID: capsetID, ringCount: ringCount)
        let g = gpu3DLock.acquireIRQ()
        liveContexts += 1
        contextsCreated += 1
        gpu3DLock.releaseIRQ(g)
        return ctx
    }

    /// Wait (at most 1 s) for the context's fences, then CTX_DESTROY. A
    /// fence still out after that is abandoned (its slot comes back if the
    /// host ever answers). Idempotent.
    func destroyContext(_ ctx: GPUContext3D) {
        guard ctx.alive else { return }
        let deadline = ticks &+ timerHz
        while true {
            collect()
            let f = gpu3DLock.acquireIRQ()
            let out = ctx.outstanding
            gpu3DLock.releaseIRQ(f)
            if out == 0 { break }
            if ticks >= deadline {
                let g = gpu3DLock.acquireIRQ()
                abandonedFences += out
                gpu3DLock.releaseIRQ(g)
                break
            }
            _ = parkUntil(ticks &+ 1)
        }
        ctx.alive = false
        _ = try? gpu.control.call(GPUCmd.ctxDestroy) { q in q.gpuPut32(16, ctx.id); return 24 }
        let f = gpu3DLock.acquireIRQ()
        liveContexts -= 1
        gpu3DLock.releaseIRQ(f)
    }

    // MARK: SUBMIT_3D and fences (VK3b/c)

    /// SUBMIT_3D of `bytes` (a multiple of 4, at most 64 KiB) on `ctx`.
    /// Unfenced: waits for the device's answer, returns 0. With `fenceRing`:
    /// fenced on that ring_idx, returns at once with the fence's sequence
    /// number on that ring (1, 2, ...). `.outOfMemory` when the fenced
    /// slots (`maxFencedInFlight`) or memory for the copy run out.
    func submit(_ ctx: GPUContext3D, _ bytes: UnsafeRawBufferPointer, fenceRing: Int?) throws(GPUError) -> UInt64 {
        guard ctx.alive, bytes.count % 4 == 0, bytes.count <= GPU3D.maxSubmit else { throw .badRequest }
        if let r = fenceRing { guard r >= 0, r < ctx.ringCount else { throw .badRequest } }
        collect()
        // A fenced submit takes a slot until the fence retires: capped.
        if fenceRing != nil {
            let f = gpu3DLock.acquireIRQ()
            let full = fencedInFlight >= maxFencedInFlight
            if !full { fencedInFlight += 1 }
            gpu3DLock.releaseIRQ(f)
            if full { throw .outOfMemory }
        }
        func undoFenced() {
            guard fenceRing != nil else { return }
            let f = gpu3DLock.acquireIRQ()
            fencedInFlight -= 1
            gpu3DLock.releaseIRQ(f)
        }
        var extra: (phys: UInt, frames: Int) = (0, 0)
        if bytes.count > GPU3D.inlineSubmit {
            let frames = (bytes.count + frameSize - 1) / frameSize
            guard let phys = pmm.allocate(count: frames, keeping: memoryReserveFrames) else {
                undoFenced()
                throw .outOfMemory
            }
            if let b = bytes.baseAddress { pmm.identity(phys).copyMemory(from: b, byteCount: bytes.count) }
            extra = (phys, frames)
        }
        let c = gpu.control
        guard let s = c.reserve() else {
            if extra.frames > 0 { pmm.free(extra.phys, count: extra.frames) }
            undoFenced()
            throw .timeout
        }
        var seq: UInt64 = 0
        if let ring = fenceRing {
            c.header(s, type: GPUCmd.submit3D, fence: GPUFence(fenced: true, ctxID: ctx.id, ringIdx: UInt8(ring)))
            let f = gpu3DLock.acquireIRQ()
            ctx.submitted[ring] += 1
            seq = ctx.submitted[ring]
            ctx.outstanding += 1
            slotContext[s] = ctx
            slotRing[s] = ring
            slotSeq[s] = seq
            slotExtra[s] = extra
            submits += 1
            fencedSubmits += 1
            if extra.frames > 0 { submitFrames += extra.frames }
            gpu3DLock.releaseIRQ(f)
        } else {
            c.header(s, type: GPUCmd.submit3D, fence: GPUFence(fenced: false, ctxID: ctx.id, ringIdx: nil))
        }
        let q = c.request(s)
        q.gpuPut32(16, ctx.id)
        q.gpuPut32(24, UInt32(bytes.count))
        q.gpuPut32(28, 0) // num_in_fences
        var length = 32
        if extra.frames == 0, bytes.count > 0, let b = bytes.baseAddress {
            (q + 32).copyMemory(from: b, byteCount: bytes.count)
            length += bytes.count
        }
        c.submit(s, length: length, extra: extra.frames > 0 ? (extra.phys, bytes.count) : nil)
        if fenceRing != nil {
            c.detach(s)
            if !interrupts, let t = gpudTask { unpark(t) } // start polling
            return seq
        }
        do throws(GPUError) {
            try c.complete(s, expect: GPUResp.okNoData) { _, _ in () }
        } catch {
            if extra.frames > 0 && error != .timeout { pmm.free(extra.phys, count: extra.frames) }
            throw error
        }
        if extra.frames > 0 { pmm.free(extra.phys, count: extra.frames) }
        let f = gpu3DLock.acquireIRQ()
        submits += 1
        gpu3DLock.releaseIRQ(f)
        return 0
    }

    /// `submit` of an array.
    @discardableResult
    func submit(_ ctx: GPUContext3D, bytes: [UInt8], fenceRing: Int?) throws(GPUError) -> UInt64 {
        var result: Result<UInt64, GPUError> = .failure(.badRequest)
        bytes.withUnsafeBytes { b in
            do throws(GPUError) { result = .success(try submit(ctx, b, fenceRing: fenceRing)) } catch { result = .failure(error) }
        }
        return try result.get()
    }

    /// Finish detached submits whose answer is in; wake waiters if any
    /// fence moved. Task context. Returns how many finished.
    @discardableResult
    func collect() -> Int {
        let n = gpu.control.collectDetached { s, err in
            let f = gpu3DLock.acquireIRQ()
            let ctx = slotContext[s]
            let extra = slotExtra[s]
            slotContext[s] = nil
            slotExtra[s] = (0, 0)
            if let ctx {
                let r = slotRing[s]
                if r < ctx.signaled.count && slotSeq[s] > ctx.signaled[r] { ctx.signaled[r] = slotSeq[s] }
                ctx.outstanding -= 1
                if err != nil { ctx.fenceErrors += 1; fenceErrors += 1 }
                fencesSignaled += 1
                fencedInFlight -= 1
            }
            if extra.frames > 0 { submitFrames -= extra.frames }
            gpu3DLock.releaseIRQ(f)
            if extra.frames > 0 { pmm.free(extra.phys, count: extra.frames) }
        }
        if n > 0 { waits.wake() }
        return n
    }

    /// Has fence `seq` of `ring` on `ctx` signalled? (Seq 0: always.)
    func signaled(_ ctx: GPUContext3D, ring: Int, seq: UInt64) -> Bool {
        let f = gpu3DLock.acquireIRQ()
        defer { gpu3DLock.releaseIRQ(f) }
        guard ring >= 0, ring < ctx.signaled.count else { return false }
        return ctx.signaled[ring] >= seq
    }

    /// Fenced submits not yet collected (all contexts).
    var outstandingFences: Int {
        let f = gpu3DLock.acquireIRQ()
        defer { gpu3DLock.releaseIRQ(f) }
        return fencedInFlight
    }

    /// Block until fence `seq` on (`ctx`, `ring`) signals, `deadline`
    /// (ticks; .max: none) passes, or `process` is killed. Task context.
    func waitFence(_ ctx: GPUContext3D, ring: Int, seq: UInt64, deadline: UInt64,
                   process: Process?) -> GPUFenceWait {
        while true {
            collect()
            if signaled(ctx, ring: ring, seq: seq) { return .signaled }
            if process?.killRequested == true { return .interrupted }
            if ticks >= deadline { return .timedOut }
            guard let me = scheduler.current, !me.isMain else {
                Machine.pause() // task 0 can't park: poll
                continue
            }
            waits.add(me)
            if !signaled(ctx, ring: ring, seq: seq) {
                _ = parkUntil(interrupts ? deadline : min(deadline, ticks &+ 1))
            }
            waits.remove(me)
        }
    }

    // MARK: Blobs (VK3d)

    /// RESOURCE_CREATE_BLOB on `ctx`, CTX_ATTACH_RESOURCE, and for a
    /// MAPPABLE blob RESOURCE_MAP_BLOB at a fresh offset of the region.
    /// `size` is rounded up to a page. Undone on any failure.
    func createBlob(_ ctx: GPUContext3D, memory: UInt32, flags: UInt32, size: UInt64,
                    blobID: UInt64) throws(GPUError) -> GPUBlob3D {
        guard ctx.alive, memory >= GPUBlobMem.guest, memory <= GPUBlobMem.host3DGuest,
              flags & ~GPUBlobFlag.all == 0, size > 0, size <= hostVisibleSize else { throw .badRequest }
        // Guest-backed blobs would need a scatter list: Venus doesn't use them.
        guard memory == GPUBlobMem.host3D else { throw .badRequest }
        let bytes = (size + 4095) & ~UInt64(4095)
        let id = gpu.newResourceID()
        try gpu.control.call(GPUCmd.resourceCreateBlob) { q in
            q.gpuPut32(16, ctx.id)
            q.gpuPut32(24, id)
            q.gpuPut32(28, memory)
            q.gpuPut32(32, flags)
            q.gpuPut32(36, 0) // nr_entries
            q.gpuPut64(40, blobID)
            q.gpuPut64(48, bytes)
            return 56
        }
        let blob = GPUBlob3D(resourceID: id, size: bytes, memory: memory, flags: flags, blobID: blobID, context: ctx)
        do throws(GPUError) {
            try attach(ctx, id)
        } catch {
            _ = try? gpu.unref(id)
            throw error
        }
        if flags & GPUBlobFlag.mappable != 0 {
            let f = gpu3DLock.acquireIRQ()
            let offset = region.allocate(bytes)
            gpu3DLock.releaseIRQ(f)
            guard let offset else {
                _ = try? detach(ctx, id)
                _ = try? gpu.unref(id)
                throw .outOfMemory
            }
            do throws(GPUError) {
                blob.mapInfo = try gpu.control.call(GPUCmd.resourceMapBlob, expect: GPUResp.okMapInfo, minLength: 32,
                                                    build: { q in
                    q.gpuPut32(24, id)
                    q.gpuPut64(32, offset)
                    return 40
                }) { r, _ in r.gpu32(24) }
            } catch {
                _ = try? detach(ctx, id)
                _ = try? gpu.unref(id) // unmaps too, if the host did map it
                if error != .timeout { releaseRange(offset, bytes) }
                throw error
            }
            blob.regionOffset = offset
        }
        let f = gpu3DLock.acquireIRQ()
        liveBlobs += 1
        blobsCreated += 1
        gpu3DLock.releaseIRQ(f)
        return blob
    }

    func attach(_ ctx: GPUContext3D, _ resource: UInt32) throws(GPUError) {
        try gpu.control.call(GPUCmd.ctxAttachResource) { q in
            q.gpuPut32(16, ctx.id)
            q.gpuPut32(24, resource)
            return 32
        }
    }

    func detach(_ ctx: GPUContext3D, _ resource: UInt32) throws(GPUError) {
        try gpu.control.call(GPUCmd.ctxDetachResource) { q in
            q.gpuPut32(16, ctx.id)
            q.gpuPut32(24, resource)
            return 32
        }
    }

    /// The kernel's view of a mapped blob (write-back), or nil.
    func kernelAddress(_ b: GPUBlob3D) -> UnsafeMutableRawPointer? {
        guard let o = b.regionOffset, !b.closed else { return nil }
        return hostVisible + Int(o)
    }

    /// Close a blob: RESOURCE_UNMAP_BLOB (if mapped), DETACH (if its
    /// context lives), RESOURCE_UNREF. Returns its region range (offset,
    /// bytes), which the caller gives back with `releaseRange` once no
    /// process can reach it, or nil. Errors are counted, not thrown: the
    /// resource is gone from our side either way.
    @discardableResult
    func closeBlob(_ b: GPUBlob3D) -> (offset: UInt64, length: UInt64)? {
        guard !b.closed else { return nil }
        b.closed = true
        var range: (offset: UInt64, length: UInt64)? = nil
        var unmapped = true
        if let o = b.regionOffset {
            do throws(GPUError) {
                try gpu.control.call(GPUCmd.resourceUnmapBlob) { q in q.gpuPut32(24, b.resourceID); return 32 }
            } catch {
                unmapped = false // the host may still have it there: never reuse
                print("gpu0: UNMAP_BLOB of resource \(b.resourceID): \(error.name)")
            }
            if unmapped { range = (o, b.size) }
        }
        if b.context.alive { _ = try? detach(b.context, b.resourceID) }
        _ = try? gpu.unref(b.resourceID)
        let f = gpu3DLock.acquireIRQ()
        liveBlobs -= 1
        gpu3DLock.releaseIRQ(f)
        return range
    }

    func releaseRange(_ offset: UInt64, _ length: UInt64) {
        let f = gpu3DLock.acquireIRQ()
        region.release(offset, length)
        gpu3DLock.releaseIRQ(f)
    }

    /// `gpu` lines.
    func lines() -> [String] {
        let f = gpu3DLock.acquireIRQ()
        defer { gpu3DLock.releaseIRQ(f) }
        var caps = ""
        for c in capsets { caps += " \(c.id)/v\(c.maxVersion)/\(c.maxSize)B" }
        return [
            "  3d: capsets (id/version/size)\(caps)",
            "  3d: host-visible \(hostVisibleSize >> 20) MiB mapped WB, \(region.freeBytes >> 20) MiB free, completion \(interrupts ? "msi-x" : "polled")",
            "  3d: \(liveContexts) contexts (\(contextsCreated) made), \(liveBlobs) blobs (\(blobsCreated) made), \(submits) submits, \(fencedSubmits) fenced, \(fencesSignaled) signalled, \(fencedInFlight) out, \(fenceErrors) fence errors, \(abandonedFences) abandoned",
        ]
    }
}

/// Selftests: fetch capsets into their own response buffer even when small.
var gpuCapsetOwnBuffer = false

/// The 3D side of the machine's virtio-gpu, once gpu3DInit found it usable.
var gpu3D: GPU3D? = nil
/// MSI-X interrupts from the gpu (Vector.gpu).
var gpuInterrupts: UInt64 = 0
/// The task that collects fences (woken by the interrupt, or polling).
var gpudTask: Task? = nil

/// Vector.gpu (MSI-X), from interrupt_dispatch. No allocation: reap the
/// control queue's used ring, unpark gpud, EOI.
func gpuInterrupt() {
    gpuInterrupts &+= 1
    if let g = virtioGPU { g.control.reap() }
    if let t = gpudTask {
        schedLock.acquire()
        unparkLocked(t)
        schedLock.release()
    }
    if x2apicEnabled { apicEOI() }
}

/// VK3: after gpuInit's 2D bring-up. `interrupts`: the control queue
/// completes through MSI-X.
func gpu3DInit(_ g: VirtioGPU, interrupts: Bool) {
    guard let g3 = GPU3D.probe(g, interrupts: interrupts) else { return }
    gpu3D = g3
    var ids = ""
    for c in g3.capsets { ids += " \(c.id)" }
    print("gpu0: 3D: capsets\(ids), host-visible \(g3.hostVisibleSize >> 20) MiB at 0x\(hexDigits(UInt64(g3.hostVisiblePhys), 1)) mapped WB, fences \(interrupts ? "by MSI-X" : "polled")")
    gpudTask = spawn("gpud") {
        while true {
            guard let g3 = gpu3D else { park(); continue }
            g3.collect()
            if g3.outstandingFences > 0 && !g3.interrupts {
                _ = parkUntil(ticks &+ 1)
            } else {
                park()
            }
        }
    }
}
