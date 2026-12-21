// VK4: the GPU fd (abi/gpucalls.swift): virtio-gpu 3D for ring 3.
//
// A GPUFile is one process's view of gpu3D (virtio_gpu_3d.swift): its
// contexts and blobs under per-fd handles, the blobs' mappings in the
// process, the fences it armed for `wait`, and its share of the limits
// (GPULimit). Arguments come in through registers and copyIn/copyOut only.
//
// Threads. Only the opening process uses the fd (EPERM otherwise), and a
// process is single-threaded, so handle tables need no lock; `armed` is
// read by `ready` (wait), so it has one. Device state is gpu3D's (its own
// locks); calls run on whatever CPU the process is on.
//
// Mappings. A mapped blob is a region of the process (so map() avoids it)
// whose pages are the host-visible BAR's, present, not owned, user, RW,
// NX, with map_info's caching. Unmapping removes only pages that still
// point at the blob (like window buffers). The host-visible range itself
// is reused only when no CPU can reach it: at once when the owner's own
// thread unmapped its pages; otherwise (the owner leaving, a child
// closing the last reference) when the owner's address space dies
// (AddressSpace.whenReleased).
//
// Teardown (last close, exit, kill): every context is destroyed first
// (CTX_DESTROY stops the host's ring threads; fences in flight get 1 s),
// then every blob is unmapped and closed (UNMAP_BLOB, UNREF).

/// GPU fds opened so far, and open now (tests).
var gpuFilesOpened = 0
var gpuFilesOpen = 0

final class GPUUserBlob {
    let handle: UInt32
    let blob: GPUBlob3D
    /// Where it is mapped in the process (0: not mapped).
    var address: UInt = 0

    init(handle: UInt32, blob: GPUBlob3D) {
        self.handle = handle
        self.blob = blob
    }

    var pages: Int { Int(blob.size / UInt64(pageSize)) }
}

final class GPUFile: FileObject {
    let g3: GPU3D
    let pid: Int
    private var space: AddressSpace?
    private var contexts: [(handle: UInt32, ctx: GPUContext3D)] = []
    private var blobs: [GPUUserBlob] = []
    private var nextHandle: UInt32 = 0
    private(set) var mappedBytes: UInt64 = 0
    private(set) var blobBytes: UInt64 = 0
    private var armedLock = SpinLock()
    private var armed: [(ctx: GPUContext3D, ring: Int, seq: UInt64)] = []
    private(set) var closed = false

    init(g3: GPU3D, pid: Int, space: AddressSpace) {
        self.g3 = g3
        self.pid = pid
        self.space = space
    }

    override var waits: WaitList { g3.waits }

    /// Readable once an armed fence has signalled.
    override func ready() -> Int16 {
        g3.collect()
        let f = armedLock.acquireIRQ()
        let list = armed
        armedLock.releaseIRQ(f)
        for a in list where g3.signaled(a.ctx, ring: a.ring, seq: a.seq) { return WaitEvent.readable }
        return 0
    }

    override func stat() -> StatInfo { StatInfo(size: 0, kind: StatKind.device, modified: 0) }

    func ownedBy(_ p: Process) -> Bool { !closed && p.pid == pid && space != nil && p.space === space }

    private func newHandle() -> UInt32 {
        nextHandle &+= 1
        return nextHandle
    }

    func context(_ h: UInt64) -> GPUContext3D? {
        contexts.first { UInt64($0.handle) == h }?.ctx
    }

    func blob(_ h: UInt64) -> GPUUserBlob? {
        blobs.first { UInt64($0.handle) == h }
    }

    var outstandingFences: Int {
        var n = 0
        for c in contexts { n += c.ctx.outstanding }
        return n
    }

    // MARK: Contexts

    func createContext(capsetID: UInt64, ringCount: UInt64) -> Int {
        guard capsetID <= 0xFF, ringCount >= 1, ringCount <= UInt64(GPU3D.maxRings) else { return fail(Errno.EINVAL) }
        guard g3.capsetInfo(UInt32(capsetID)) != nil else { return fail(Errno.ENOENT) }
        guard contexts.count < GPULimit.maxContexts else { return fail(Errno.EMFILE) }
        do throws(GPUError) {
            let ctx = try g3.createContext(capsetID: UInt32(capsetID), ringCount: Int(ringCount), name: "pid \(pid)")
            let h = newHandle()
            contexts.append((h, ctx))
            return Int(h)
        } catch {
            return gpuErrno(error)
        }
    }

    /// Destroy a context, then close its blobs. `p`: the caller (nil: teardown).
    func destroyContext(_ h: UInt64, _ p: Process?) -> Int {
        guard let i = contexts.firstIndex(where: { UInt64($0.handle) == h }) else { return fail(Errno.ENOENT) }
        let ctx = contexts[i].ctx
        contexts.remove(at: i)
        g3.destroyContext(ctx)
        disarm { $0.ctx === ctx }
        for b in blobs where b.blob.context === ctx { closeBlob(b, p) }
        blobs.removeAll { $0.blob.context === ctx }
        return 0
    }

    // MARK: Submit and fences

    func submit(_ h: UInt64, _ buf: UInt64, _ len: UInt64, _ ring: UInt64) -> Int {
        guard let ctx = context(h) else { return fail(Errno.ENOENT) }
        guard len <= UInt64(GPULimit.maxSubmit) else { return fail(Errno.E2BIG) }
        guard len % 4 == 0 else { return fail(Errno.EINVAL) }
        var fenceRing: Int? = nil
        if ring != GPUFenceRing.none {
            guard ring < UInt64(ctx.ringCount) else { return fail(Errno.EINVAL) }
            g3.collect()
            guard outstandingFences < GPULimit.maxFences else { return fail(Errno.EAGAIN) }
            fenceRing = Int(ring)
        }
        guard let bytes = copyIn(buf, Int(len)) else { return fail(Errno.EFAULT) }
        do throws(GPUError) {
            let seq = try g3.submit(ctx, bytes: bytes, fenceRing: fenceRing)
            return Int(seq)
        } catch {
            return error == .outOfMemory && fenceRing != nil ? fail(Errno.EAGAIN) : gpuErrno(error)
        }
    }

    func fenceWait(_ p: Process, _ h: UInt64, _ ring: UInt64, _ seq: UInt64, _ timeoutNs: UInt64) -> Int {
        guard let ctx = context(h) else { return fail(Errno.ENOENT) }
        guard ring < UInt64(ctx.ringCount) else { return fail(Errno.EINVAL) }
        let r = Int(ring)
        let f = gpu3DLock.acquireIRQ()
        let issued = ctx.submitted[r]
        gpu3DLock.releaseIRQ(f)
        guard seq <= issued else { return fail(Errno.EINVAL) }
        if timeoutNs == 0 {
            g3.collect()
            if g3.signaled(ctx, ring: r, seq: seq) {
                disarm { $0.ctx === ctx && $0.ring == r && $0.seq <= seq }
                return 0
            }
            let a = armedLock.acquireIRQ()
            if !armed.contains(where: { $0.ctx === ctx && $0.ring == r && $0.seq == seq }) {
                if armed.count >= GPULimit.maxArmed { armed.removeFirst() }
                armed.append((ctx, r, seq))
            }
            armedLock.releaseIRQ(a)
            return fail(NetErrno.ETIMEDOUT)
        }
        let tickNs = UInt64(1_000_000_000) / timerHz
        let deadline: UInt64 = timeoutNs == UInt64.max ? .max
            : ticks &+ min((timeoutNs + tickNs - 1) / tickNs, UInt64(1) << 40)
        switch g3.waitFence(ctx, ring: r, seq: seq, deadline: deadline, process: p) {
        case .signaled:
            disarm { $0.ctx === ctx && $0.ring == r && $0.seq <= seq }
            return 0
        case .timedOut: return fail(NetErrno.ETIMEDOUT)
        case .interrupted: return fail(Errno.EINTR)
        }
    }

    private func disarm(_ match: ((ctx: GPUContext3D, ring: Int, seq: UInt64)) -> Bool) {
        let f = armedLock.acquireIRQ()
        armed.removeAll(where: match)
        armedLock.releaseIRQ(f)
    }

    // MARK: Blobs

    func createBlob(_ p: Process, _ reqPtr: UInt64) -> Int {
        guard userRangeReady(p, UInt(reqPtr), MemoryLayout<GPUBlobRequest>.size, write: true),
              let raw = copyIn(reqPtr, MemoryLayout<GPUBlobRequest>.size) else { return fail(Errno.EFAULT) }
        var req = GPUBlobRequest()
        withUnsafeMutableBytes(of: &req) { dst in
            raw.withUnsafeBytes { dst.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0[0..<dst.count])) }
        }
        guard let ctx = context(UInt64(req.context)) else { return fail(Errno.ENOENT) }
        guard req.memory == GPUBlobMemory.host3D, req.flags & ~GPUBlobFlag.all == 0, req.size > 0,
              req.size <= GPULimit.maxBlobBytes else { return fail(Errno.EINVAL) }
        let size = (req.size + 4095) & ~UInt64(4095)
        let mappable = req.flags & GPUBlobFlags.mappable != 0
        guard blobs.count < GPULimit.maxBlobs else { return fail(Errno.EMFILE) }
        guard blobBytes + size <= GPULimit.maxBlobBytes,
              !mappable || mappedBytes + size <= GPULimit.maxMappedBytes else { return fail(Errno.ENOMEM) }
        let b: GPUBlob3D
        do throws(GPUError) {
            b = try g3.createBlob(ctx, memory: req.memory, flags: req.flags, size: size, blobID: req.blobID)
        } catch {
            return gpuErrno(error)
        }
        let ub = GPUUserBlob(handle: newHandle(), blob: b)
        blobs.append(ub)
        blobBytes += b.size
        if b.regionOffset != nil { mappedBytes += b.size }
        req.handle = ub.handle
        req.resourceID = b.resourceID
        req.mapInfo = b.mapInfo & GPUMapCache.mask
        req.blobSize = b.size
        guard copyOutValue(reqPtr, req) else {
            closeBlob(ub, p)
            blobs.removeAll { $0 === ub }
            return fail(Errno.EFAULT)
        }
        return Int(ub.handle)
    }

    func mapBlob(_ p: Process, _ h: UInt64) -> Int {
        guard let ub = blob(h) else { return fail(Errno.ENOENT) }
        guard let offset = ub.blob.regionOffset else { return fail(Errno.EINVAL) }
        if ub.address != 0 { return Int(ub.address) }
        guard let space, space.isActive else { return fail(Errno.EPERM) }
        let bytes = UInt64(ub.pages) * UInt64(pageSize)
        let r = p.mapAnonymous(hint: 0, length: bytes, prot: MapProt.read | MapProt.write)
        guard r > 0 else { return r < 0 ? r : fail(Errno.ENOMEM) }
        let addr = UInt(r)
        let flags: PageFlags = [.user, .write, .noExec, GPUMapCache.pageFlags(ub.blob.mapInfo)]
        guard space.map(addr, g3.hostVisiblePhys + UInt(offset), count: ub.pages, flags: flags) else {
            _ = p.unmapRange(addr, bytes)
            return fail(Errno.ENOMEM)
        }
        ub.address = addr
        return Int(addr)
    }

    /// Remove `ub`'s pages from the process (only while its tables are
    /// loaded here: the owner's own thread). False if that isn't possible
    /// now (the mapping stays until the space dies).
    @discardableResult
    func unmapFromProcess(_ ub: GPUUserBlob, _ p: Process?) -> Bool {
        guard ub.address != 0 else { return true }
        guard let p, let space, p.pid == pid, p.space === space, currentProcess() === p, space.isActive,
              let offset = ub.blob.regionOffset else { return false }
        unmapPages(space, phys: g3.hostVisiblePhys + UInt(offset), pages: ub.pages, address: ub.address)
        let end = ub.address + UInt(ub.pages) * pageSize
        if let i = p.regions.firstIndex(where: { $0.start == ub.address && $0.end == end }) { p.regions.remove(at: i) }
        ub.address = 0
        return true
    }

    func unmapBlob(_ p: Process, _ h: UInt64) -> Int {
        guard let ub = blob(h) else { return fail(Errno.ENOENT) }
        return unmapFromProcess(ub, p) ? 0 : fail(Errno.EPERM)
    }

    /// Unmap (or leave to the space), close on the device, give the range
    /// back now or when the owner's space dies. Doesn't remove it from `blobs`.
    private func closeBlob(_ ub: GPUUserBlob, _ p: Process?) {
        let stillMapped = !unmapFromProcess(ub, p)
        let range = g3.closeBlob(ub.blob)
        blobBytes -= ub.blob.size
        if ub.blob.regionOffset != nil { mappedBytes -= ub.blob.size }
        guard let range else { return }
        if stillMapped, let space {
            let g3 = g3
            space.whenReleased { g3.releaseRange(range.offset, range.length) }
        } else {
            g3.releaseRange(range.offset, range.length)
        }
    }

    func closeBlob(_ p: Process, _ h: UInt64) -> Int {
        guard let ub = blob(h) else { return fail(Errno.ENOENT) }
        closeBlob(ub, p)
        blobs.removeAll { $0 === ub }
        return 0
    }

    // MARK: Teardown

    override func lastClose() {
        guard !closed else { return }
        let p = currentProcess()
        for c in contexts { g3.destroyContext(c.ctx) } // first: stops the host's rings
        contexts = []
        for b in blobs { closeBlob(b, p) }
        blobs = []
        disarm { _ in true }
        closed = true
        space = nil // may be the last reference: its release hooks free ranges
        gpuFilesOpen -= 1
    }
}

/// -errno for a device error.
func gpuErrno(_ e: GPUError) -> Int {
    switch e {
    case .badRequest, .invalidParameter: return fail(Errno.EINVAL)
    case .outOfMemory: return fail(Errno.ENOMEM)
    case .invalidResourceID, .invalidContextID: return fail(Errno.ENOENT)
    case .noDevice: return fail(Errno.ENODEV)
    case .timeout: return fail(NetErrno.ETIMEDOUT)
    default: return fail(Errno.EIO)
    }
}

// MARK: System calls

/// The caller's GPU fd, or -errno (EBADF, EPERM).
func gpuFile(_ p: Process, _ fd: UInt64) -> (GPUFile?, Int) {
    guard fd < UInt64(FdTable.maxFDs), let f = p.fds.get(Int(fd)) as? GPUFile else { return (nil, fail(Errno.EBADF)) }
    guard f.ownedBy(p) else { return (nil, fail(Errno.EPERM)) }
    return (f, 0)
}

func gpuSyscall(_ p: Process, _ n: UInt64, _ a1: UInt64, _ a2: UInt64, _ a3: UInt64, _ a4: UInt64,
                _ a5: UInt64) -> Int {
    switch n {
    case SyscallNumber.gpuOpen: return sysGPUOpen(p)
    case SyscallNumber.clockNanoseconds: return Int(monotonicNanoseconds() & 0x7FFF_FFFF_FFFF_FFFF)
    default: break
    }
    let (file, err) = gpuFile(p, a1)
    guard let f = file else { return err }
    switch n {
    case SyscallNumber.gpuInfo: return sysGPUInfo(p, f, a2)
    case SyscallNumber.gpuCapset: return sysGPUCapset(f, a2, a3, a4, a5)
    case SyscallNumber.gpuContextCreate: return f.createContext(capsetID: a2, ringCount: a3)
    case SyscallNumber.gpuContextDestroy: return f.destroyContext(a2, p)
    case SyscallNumber.gpuSubmit: return f.submit(a2, a3, a4, a5)
    case SyscallNumber.gpuBlobCreate: return f.createBlob(p, a2)
    case SyscallNumber.gpuBlobMap: return f.mapBlob(p, a2)
    case SyscallNumber.gpuBlobUnmap: return f.unmapBlob(p, a2)
    case SyscallNumber.gpuBlobClose: return f.closeBlob(p, a2)
    case SyscallNumber.gpuFenceWait: return f.fenceWait(p, a2, a3, a4, a5)
    default: return fail(Errno.ENOSYS)
    }
}

func sysGPUOpen(_ p: Process) -> Int {
    guard let g3 = gpu3D else { return fail(Errno.ENODEV) }
    guard let space = p.space else { return fail(Errno.EINVAL) }
    for o in p.fds.slots { if let g = o as? GPUFile, g.ownedBy(p) { return fail(Errno.EBUSY) } }
    let file = GPUFile(g3: g3, pid: p.pid, space: space)
    guard let fd = p.fds.install(file) else { return fail(Errno.EMFILE) }
    gpuFilesOpened += 1
    gpuFilesOpen += 1
    return fd
}

func sysGPUInfo(_ p: Process, _ f: GPUFile, _ out: UInt64) -> Int {
    var info = GPUDeviceInfo()
    info.features = f.g3.gpu.transport.features
    info.hostVisibleSize = f.g3.hostVisibleSize
    info.hostVisibleFree = f.g3.regionFreeBytes
    for c in f.g3.capsets where c.id < 64 { info.capsetMask |= 1 << UInt64(c.id) }
    info.maxSubmit = UInt64(GPULimit.maxSubmit)
    info.maxMappedBytes = GPULimit.maxMappedBytes
    info.interrupts = f.g3.interrupts ? 1 : 0
    return copyOutValue(out, info) ? 0 : fail(Errno.EFAULT)
}

func sysGPUCapset(_ f: GPUFile, _ id: UInt64, _ version: UInt64, _ buf: UInt64, _ len: UInt64) -> Int {
    guard id <= 0xFFFF_FFFF, version <= 0xFFFF_FFFF else { return fail(Errno.ENOENT) }
    guard len <= UInt64(GPULimit.maxCapset) else { return fail(Errno.EINVAL) }
    let bytes: [UInt8]
    do throws(GPUError) {
        guard let b = try f.g3.capset(id: UInt32(id), version: UInt32(version)) else { return fail(Errno.ENOENT) }
        bytes = b
    } catch {
        return gpuErrno(error)
    }
    let n = min(bytes.count, Int(len))
    guard n == 0 || copyOut(buf, Array(bytes[0..<n])) else { return fail(Errno.EFAULT) }
    return n
}

// MARK: The monotonic clock

/// TSC at the last PIT tick (CPU 0), and TSC cycles per tick (measured
/// over 100 ticks; 0 until then).
var tickTSC: UInt64 = 0
var tscPerTick: UInt64 = 0
private var tscMarkTicks: UInt64 = 0
private var tscMarkTSC: UInt64 = 0
/// The last value monotonicNanoseconds returned (never goes back).
private var lastClockNs: UInt64 = 0

/// From the PIT interrupt (CPU 0), after `ticks` moved. No allocation.
func clockTick() {
    let t = Machine.rdtsc()
    withUnsafeMutablePointer(to: &tickTSC) { Machine.atomicStore64($0, t) }
    if ticks % 100 == 0 {
        if tscMarkTicks != 0 && t > tscMarkTSC && ticks > tscMarkTicks {
            let per = (t - tscMarkTSC) / (ticks - tscMarkTicks)
            withUnsafeMutablePointer(to: &tscPerTick) { Machine.atomicStore64($0, per) }
        }
        tscMarkTicks = ticks
        tscMarkTSC = t
    }
}

/// Nanoseconds since boot: the tick count plus the TSC's progress into
/// the current tick (clamped to the tick), never less than a value
/// returned before on any CPU.
func monotonicNanoseconds() -> UInt64 {
    let tickNs = UInt64(1_000_000_000) / timerHz
    var base: UInt64 = 0, at: UInt64 = 0
    for _ in 0..<8 {
        base = withUnsafeMutablePointer(to: &ticks) { Machine.atomicLoad64($0) }
        at = withUnsafeMutablePointer(to: &tickTSC) { Machine.atomicLoad64($0) }
        if withUnsafeMutablePointer(to: &ticks, { Machine.atomicLoad64($0) }) == base { break }
    }
    var ns = base &* tickNs
    let per = withUnsafeMutablePointer(to: &tscPerTick) { Machine.atomicLoad64($0) }
    let now = Machine.rdtsc()
    if per > 0 && now > at {
        let d = min(now - at, per - 1)
        ns &+= d &* tickNs / per
    }
    return withUnsafeMutablePointer(to: &lastClockNs) { last in
        while true {
            let old = Machine.atomicLoad64(last)
            if ns <= old { return old }
            if Machine.atomicCAS64(last, old, ns) { return ns }
        }
    }
}
