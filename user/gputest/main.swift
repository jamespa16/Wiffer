// /bin/gputest <mode>: the GPU fd from ring 3, for the kernel selftests
// (VENUS_ROADMAP.md VK4). Exit status = failures; each failure is printed.
//
//   nodev   no 3D GPU: gpu_open is -ENODEV, other GPU calls -EBADF, and
//           clock_ns runs forward
//   bad     bad arguments: fds, handles, sizes, pointers, flags, rings
//   basic   capset, context, unfenced and fenced submits, fence waits
//           (blocking, polling + `wait` readiness), a mapped blob written
//           and read, unmap, remap, close, context destroy
//   caps    each limit: contexts, blobs, mapped bytes, submit size, a
//           second GPU fd
//   kill    a context, two mapped blobs and a fenced submit in flight,
//           then "gputest: ready" on the serial port and sleep until killed

var failures = 0
func check(_ ok: Bool, _ what: String) {
    if !ok { print("gputest: FAIL \(what)"); failures += 1 }
}
func expect(_ r: Int, _ errno: Int, _ what: String) {
    check(r == -errno, "\(what): got \(r), want -\(errno)")
}
func sys(_ n: UInt64, _ a: UInt64 = 0, _ b: UInt64 = 0, _ c: UInt64 = 0, _ d: UInt64 = 0, _ e: UInt64 = 0) -> Int {
    syscall(n, a, b, c, d, e)
}

let mode = Process.args.count > 1 ? Process.args[1] : "basic"
let venus: UInt32 = 4

func openGPU() -> GPU {
    do throws(SysError) { return try GPU.open() } catch {
        print("gputest: gpu_open: \(error.message)")
        Process.exit(100)
    }
}

/// Run `body`, counting a thrown SysError as a failure.
func must<T>(_ what: String, _ body: () throws(SysError) -> T) -> T? {
    do throws(SysError) { return try body() } catch {
        check(false, "\(what): \(error.message) (\(error.errno))")
        return nil
    }
}

let clock0 = Time.nanoseconds

switch mode {
case "nodev":
    expect(sys(SyscallNumber.gpuOpen), Errno.ENODEV, "gpu_open without a 3D GPU")
    expect(sys(SyscallNumber.gpuInfo, 1, 0), Errno.EBADF, "gpu_info on stdout")
    expect(sys(SyscallNumber.gpuSubmit, 99, 1, 0, 0, GPUFenceRing.none), Errno.EBADF, "gpu_submit on a bad fd")
    var last = Time.nanoseconds
    var monotonic = last >= clock0
    for _ in 0..<1000 { let n = Time.nanoseconds; if n < last { monotonic = false }; last = n }
    Time.sleep(30)
    check(monotonic && Time.nanoseconds >= clock0 + 20_000_000, "clock_ns runs forward (\(clock0) -> \(Time.nanoseconds))")

case "bad":
    let gpu = openGPU()
    let fd = UInt64(gpu.fd)
    expect(sys(SyscallNumber.gpuOpen), Errno.EBUSY, "a second gpu_open")
    expect(sys(SyscallNumber.gpuInfo, 1, 0), Errno.EBADF, "gpu_info on stdout")
    expect(sys(SyscallNumber.gpuInfo, fd, 0), Errno.EFAULT, "gpu_info null out")
    expect(sys(SyscallNumber.gpuInfo, fd, 0xFFFF_8000_0000_0000), Errno.EFAULT, "gpu_info kernel out")
    expect(sys(SyscallNumber.gpuCapset, fd, 99, 0, 0, 0), Errno.ENOENT, "unknown capset")
    expect(sys(SyscallNumber.gpuCapset, fd, 4, 9, 0, 0), Errno.ENOENT, "capset version past max")
    expect(sys(SyscallNumber.gpuCapset, fd, 4, 0, 8, 160), Errno.EFAULT, "capset into a bad pointer")
    expect(sys(SyscallNumber.gpuCapset, fd, 4, 0, 0, 1 << 40), Errno.EINVAL, "capset huge length")
    check(sys(SyscallNumber.gpuCapset, fd, 4, 0, 0, 0) == 0, "capset length 0 copies nothing")
    expect(sys(SyscallNumber.gpuContextCreate, fd, 99, 1), Errno.ENOENT, "context of an unknown capset")
    expect(sys(SyscallNumber.gpuContextCreate, fd, 4, 0), Errno.EINVAL, "context with 0 rings")
    expect(sys(SyscallNumber.gpuContextCreate, fd, 4, 65), Errno.EINVAL, "context with 65 rings")
    expect(sys(SyscallNumber.gpuContextCreate, fd, 1 << 40, 1), Errno.EINVAL, "context capset id huge")
    expect(sys(SyscallNumber.gpuContextDestroy, fd, 7), Errno.ENOENT, "destroy an unknown context")
    expect(sys(SyscallNumber.gpuSubmit, fd, 7, 0, 0, GPUFenceRing.none), Errno.ENOENT, "submit to an unknown context")
    if let ctx = must("context", { () throws(SysError) in try gpu.createContext(capsetID: venus, ringCount: 4) }) {
        let c = UInt64(ctx)
        var word: UInt32 = 0
        let p = withUnsafeMutablePointer(to: &word) { UInt64(UInt(bitPattern: $0)) }
        expect(sys(SyscallNumber.gpuSubmit, fd, c, p, 3, GPUFenceRing.none), Errno.EINVAL, "submit 3 bytes")
        expect(sys(SyscallNumber.gpuSubmit, fd, c, p, 1 << 20, GPUFenceRing.none), Errno.E2BIG, "submit 1 MiB")
        expect(sys(SyscallNumber.gpuSubmit, fd, c, 8, 4, GPUFenceRing.none), Errno.EFAULT, "submit from a bad pointer")
        expect(sys(SyscallNumber.gpuSubmit, fd, c, 0xFFFF_8000_0000_0000, 4, GPUFenceRing.none), Errno.EFAULT,
               "submit from kernel memory")
        expect(sys(SyscallNumber.gpuSubmit, fd, c, p, 0, 4), Errno.EINVAL, "fence on ring 4 of 4")
        expect(sys(SyscallNumber.gpuFenceWait, fd, c, 0, 1, 0), Errno.EINVAL, "wait on a fence never handed out")
        expect(sys(SyscallNumber.gpuFenceWait, fd, c, 9, 0, 0), Errno.EINVAL, "wait on ring 9 of 4")
        expect(sys(SyscallNumber.gpuFenceWait, fd, 77, 0, 0, 0), Errno.ENOENT, "wait on an unknown context")
        var req = GPUBlobRequest()
        func create(_ r: GPUBlobRequest) -> Int {
            var copy = r
            return withUnsafeMutablePointer(to: &copy) { sys(SyscallNumber.gpuBlobCreate, fd, UInt64(UInt(bitPattern: $0))) }
        }
        req.context = ctx; req.memory = GPUBlobMemory.host3D; req.flags = GPUBlobFlags.mappable; req.size = 4096
        expect(sys(SyscallNumber.gpuBlobCreate, fd, 0), Errno.EFAULT, "blob request null")
        expect(sys(SyscallNumber.gpuBlobCreate, fd, 0xFFFF_8000_0000_0000), Errno.EFAULT, "blob request in kernel memory")
        var r = req; r.context = 99
        expect(create(r), Errno.ENOENT, "blob on an unknown context")
        r = req; r.memory = GPUBlobMemory.guest
        expect(create(r), Errno.EINVAL, "guest blob")
        r = req; r.memory = 7
        expect(create(r), Errno.EINVAL, "blob_mem 7")
        r = req; r.flags = 8
        expect(create(r), Errno.EINVAL, "blob flag 8")
        r = req; r.size = 0
        expect(create(r), Errno.EINVAL, "blob size 0")
        r = req; r.size = 1 << 50
        expect(create(r), Errno.EINVAL, "blob size 2^50")
        expect(sys(SyscallNumber.gpuBlobMap, fd, 99), Errno.ENOENT, "map an unknown blob")
        expect(sys(SyscallNumber.gpuBlobUnmap, fd, 99), Errno.ENOENT, "unmap an unknown blob")
        expect(sys(SyscallNumber.gpuBlobClose, fd, 99), Errno.ENOENT, "close an unknown blob")
        // A non-mappable HOST3D blob names a VkDeviceMemory by blob id: with
        // none behind id 0 the host refuses it, and that comes back as EIO.
        r = req; r.flags = 0
        expect(create(r), Errno.EIO, "blob id 0 without MAPPABLE (no such VkDeviceMemory)")
        if let b = must("blob", { () throws(SysError) in
            try gpu.createBlob(context: ctx, memory: GPUBlobMemory.host3D, flags: GPUBlobFlags.mappable, size: 4096) }) {
            check(gpu.closeBlob(b.handle) == 0 && gpu.closeBlob(b.handle) == -Errno.ENOENT, "close twice")
            expect(sys(SyscallNumber.gpuBlobMap, fd, UInt64(b.handle)), Errno.ENOENT, "map a closed blob")
        }
        check(gpu.destroyContext(ctx) == 0 && gpu.destroyContext(ctx) == -Errno.ENOENT, "destroy twice")
    }
    expect(sys(SyscallNumber.gpuFenceWait, 1, 1, 0, 0, 0), Errno.EBADF, "fence wait on stdout")
    expect(sys(SyscallNumber.gpuBlobMap, 1, 1), Errno.EBADF, "blob map on stdout")
    gpu.close()
    expect(sys(SyscallNumber.gpuInfo, fd, 0), Errno.EBADF, "gpu_info after close")

case "basic":
    let gpu = openGPU()
    if let info = must("info", { () throws(SysError) in try gpu.info() }) {
        check(info.capsetMask & (1 << 4) != 0 && info.hostVisibleSize >= 64 << 20 && info.hostVisibleFree > 0
              && info.maxSubmit == UInt64(GPULimit.maxSubmit) && info.features & 0x19 == 0x19, "gpu_info")
    }
    let caps = must("capset", { () throws(SysError) in try gpu.capset(id: venus, version: 0) }) ?? []
    let wire = caps.count >= 4 ? UInt32(caps[0]) | UInt32(caps[1]) << 8 : 0
    check(caps.count == 160 && wire == 1, "Venus capset: \(caps.count) bytes, wire format \(wire)")
    let short = must("capset", { () throws(SysError) in try gpu.capset(id: venus, version: 0, maxBytes: 8) }) ?? []
    check(short == Array(caps.prefix(8)), "capset cut to the buffer")
    guard let ctx = must("context", { () throws(SysError) in try gpu.createContext(capsetID: venus, ringCount: 64) }) else {
        Process.exit(Int32(failures))
    }
    let none = must("submit", { () throws(SysError) in try gpu.submit(context: ctx, []) })
    check(none == 0, "an empty unfenced submit")
    let s1 = must("fenced submit", { () throws(SysError) in try gpu.submit(context: ctx, [], fenceRing: 0) })
    let s2 = must("fenced submit", { () throws(SysError) in try gpu.submit(context: ctx, [], fenceRing: 0) })
    check(s1 == 1 && s2 == 2, "fence seqs 1, 2 (got \(s1 ?? 0), \(s2 ?? 0))")
    let done = must("wait", { () throws(SysError) in
        try gpu.waitFence(context: ctx, ring: 0, seq: 2, timeoutNanoseconds: 2_000_000_000) })
    check(done == true, "fence 2 signals")
    // Polling arms a fence; `wait` then sees the fd readable.
    if let s3 = must("fenced submit", { () throws(SysError) in try gpu.submit(context: ctx, [], fenceRing: 0) }) {
        var now = must("poll", { () throws(SysError) in try gpu.waitFence(context: ctx, ring: 0, seq: s3, timeoutNanoseconds: 0) })
        if now == false {
            var fds = [WaitFD(file: gpu.file, events: WaitEvent.readable)]
            let n = wait(&fds, timeoutMs: 2000)
            check(n == 1 && fds[0].revents & WaitEvent.readable != 0, "wait: readable once the armed fence signals (\(n))")
            now = must("poll", { () throws(SysError) in try gpu.waitFence(context: ctx, ring: 0, seq: s3, timeoutNanoseconds: 0) })
        }
        check(now == true, "fence 3 signals")
        var fds = [WaitFD(file: gpu.file, events: WaitEvent.readable)]
        check(wait(&fds, timeoutMs: 0) == 0, "no armed fence left: not readable")
    }
    // A 4 KiB + 64 B submit through the kernel's extra buffer (ring 0 fence) on a second context.
    if let junk = must("context 2", { () throws(SysError) in try gpu.createContext(capsetID: venus, ringCount: 1) }) {
        let big = [UInt8](repeating: 0, count: 4160)
        let s = must("big submit", { () throws(SysError) in try gpu.submit(context: junk, big, fenceRing: 0) })
        let ok = must("wait", { () throws(SysError) in
            try gpu.waitFence(context: junk, ring: 0, seq: s ?? 1, timeoutNanoseconds: 2_000_000_000) })
        check(s == 1 && ok == true, "a 4 KiB fenced submit completes")
        check(gpu.destroyContext(junk) == 0, "destroy context 2")
    }
    // A shared-memory blob: mapped, written, read back, unmapped, remapped.
    if let b = must("blob", { () throws(SysError) in
        try gpu.createBlob(context: ctx, memory: GPUBlobMemory.host3D, flags: GPUBlobFlags.mappable, size: 3 * 4096 + 1) }) {
        check(b.size == 4 * 4096 && b.resourceID != 0 && b.handle != 0 && b.mapInfo == GPUMapInfo.cached,
              "blob: \(b.size) bytes, resource \(b.resourceID), map_info \(b.mapInfo)")
        if let p = must("map", { () throws(SysError) in try gpu.mapBlob(b.handle) }) {
            check(UInt(bitPattern: p) % 4096 == 0, "mapped page aligned")
            let w = p.assumingMemoryBound(to: UInt64.self)
            for i in 0..<(b.size / 8) { w[i] = UInt64(i) &* 0x0123_4567_89AB_CDEF }
            var ok = true
            for i in 0..<(b.size / 8) where w[i] != UInt64(i) &* 0x0123_4567_89AB_CDEF { ok = false }
            check(ok, "blob memory reads back")
            let again = must("map again", { () throws(SysError) in try gpu.mapBlob(b.handle) })
            check(again == p, "mapping a mapped blob gives the same address")
            // The kernel copies from it like any user memory (a submit from blob memory).
            check((try? gpu.submit(context: ctx, [])) == 0, "submit after map")
            check(gpu.unmapBlob(b.handle) == 0, "unmap")
            if let q = must("remap", { () throws(SysError) in try gpu.mapBlob(b.handle) }) {
                let r = q.assumingMemoryBound(to: UInt64.self)
                check(r[1] == 0x0123_4567_89AB_CDEF && r[b.size / 8 - 1] == UInt64(b.size / 8 - 1) &* 0x0123_4567_89AB_CDEF,
                      "the data is still there after unmap + map")
            }
        }
        check(gpu.closeBlob(b.handle) == 0, "close blob")
    }
    // A blob left mapped: closed by destroyContext.
    if let b = must("blob 2", { () throws(SysError) in
        try gpu.createBlob(context: ctx, memory: GPUBlobMemory.host3D, flags: GPUBlobFlags.mappable, size: 8192) }),
       let p = must("map 2", { () throws(SysError) in try gpu.mapBlob(b.handle) }) {
        p.storeBytes(of: 0xABCD, as: UInt32.self)
        check(gpu.destroyContext(ctx) == 0, "destroy the context with a mapped blob")
        check(gpu.closeBlob(b.handle) == -Errno.ENOENT, "its blob went with it")
    }
    check(gpu.close() == 0, "close")

case "caps":
    let gpu = openGPU()
    var ctxs: [UInt32] = []
    for _ in 0..<GPULimit.maxContexts {
        if let c = must("context", { () throws(SysError) in try gpu.createContext(capsetID: venus, ringCount: 1) }) { ctxs.append(c) }
    }
    expect(sys(SyscallNumber.gpuContextCreate, UInt64(gpu.fd), 4, 1), Errno.EMFILE, "context \(GPULimit.maxContexts + 1)")
    guard let ctx = ctxs.first else { Process.exit(Int32(failures + 1)) }
    let big = [UInt8](repeating: 0, count: GPULimit.maxSubmit + 4)
    do throws(SysError) { _ = try gpu.submit(context: ctx, big); check(false, "submit over the cap") } catch {
        check(error.errno == Errno.E2BIG, "submit over the cap: E2BIG (\(error.errno))")
    }
    let maxOK = [UInt8](repeating: 0, count: GPULimit.maxSubmit)
    check((try? gpu.submit(context: ctxs[1], maxOK)) == 0, "a submit of exactly the cap")
    // Mapped bytes: 8 MiB mappable blobs up to 256 MiB.
    var blobs: [UInt32] = []
    let chunk = 8 << 20
    for _ in 0..<(Int(GPULimit.maxMappedBytes) / chunk) {
        if let b = must("8 MiB blob", { () throws(SysError) in
            try gpu.createBlob(context: ctx, memory: GPUBlobMemory.host3D, flags: GPUBlobFlags.mappable, size: chunk) }) {
            blobs.append(b.handle)
        }
    }
    do throws(SysError) {
        _ = try gpu.createBlob(context: ctx, memory: GPUBlobMemory.host3D, flags: GPUBlobFlags.mappable, size: 4096)
        check(false, "a mappable blob past 256 MiB")
    } catch {
        check(error.errno == Errno.ENOMEM, "mappable bytes past the cap: ENOMEM (\(error.errno))")
    }
    // Map them all (256 MiB of the process's address space).
    var mappedAll = true
    for h in blobs { if (try? gpu.mapBlob(h)) == nil { mappedAll = false } }
    check(mappedAll, "all \(blobs.count) blobs mapped")
    for h in blobs { gpu.closeBlob(h) }
    blobs = []
    // Blob count: 256 small ones (1 MiB of the region).
    for _ in 0..<GPULimit.maxBlobs {
        if let b = try? gpu.createBlob(context: ctx, memory: GPUBlobMemory.host3D, flags: GPUBlobFlags.mappable,
                                       size: 4096) { blobs.append(b.handle) }
    }
    check(blobs.count == GPULimit.maxBlobs, "\(GPULimit.maxBlobs) blobs (\(blobs.count))")
    do throws(SysError) {
        _ = try gpu.createBlob(context: ctx, memory: GPUBlobMemory.host3D, flags: GPUBlobFlags.mappable, size: 4096)
        check(false, "blob \(GPULimit.maxBlobs + 1)")
    } catch {
        check(error.errno == Errno.EMFILE, "blob \(GPULimit.maxBlobs + 1): EMFILE (\(error.errno))")
    }
    // Left for close() to clean up: 4 contexts, 256 blobs.
    check(gpu.close() == 0, "close with everything open")

case "kill":
    let gpu = openGPU()
    guard let ctx = must("context", { () throws(SysError) in try gpu.createContext(capsetID: venus, ringCount: 64) }) else {
        Process.exit(Int32(failures + 1))
    }
    for size in [65536, 1 << 20] {
        if let b = must("blob", { () throws(SysError) in
            try gpu.createBlob(context: ctx, memory: GPUBlobMemory.host3D, flags: GPUBlobFlags.mappable, size: size) }),
           let p = must("map", { () throws(SysError) in try gpu.mapBlob(b.handle) }) {
            p.storeBytes(of: 0x1234_5678, as: UInt32.self)
        }
    }
    // Only valid (empty) streams: junk would make the host's context fatal, and a
    // fence on a fatal context never retires, so its control slot would be lost
    // (VENUS_ROADMAP "After VK10": abandoned fences). Under TCG the kill can land
    // before these retire, which is the case this exercises.
    for _ in 0..<2 {
        _ = must("fenced submit", { () throws(SysError) in try gpu.submit(context: ctx, [], fenceRing: 0) })
    }
    debugPrint("gputest: ready\n")
    while true { Time.sleep(1000) }

default:
    print("usage: gputest nodev|bad|basic|caps|kill")
    Process.exit(2)
}
if failures == 0 { print("gputest \(mode): ok") }
Process.exit(Int32(failures))
