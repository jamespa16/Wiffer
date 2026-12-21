// VK3 selftests: memory types (IA32_PAT) on every CPU, the region
// allocator, and on a Venus host (run.sh --venus) capsets, contexts,
// SUBMIT_3D, fences and blobs on the live device, with heap and frames
// back at their baseline afterwards. Without a 3D virtio-gpu the device
// part is skipped with a note.

/// IA32_PAT as CPU `cpu` sees it (a task pinned there reads it), or nil.
func patOn(cpu: Int) -> UInt64? {
    var result: UInt64 = 1
    let slot = withUnsafeMutablePointer(to: &result) { $0 }
    guard spawn("patcheck", affinity: .cpu(cpu), {
        Machine.atomicStore64(slot, Machine.rdmsr(msrPAT))
    }) != nil else { return nil }
    var spins = 0
    while Machine.atomicLoad64(slot) == 1 && spins < 200_000 { yield(); Machine.pause(); spins += 1 }
    let v = Machine.atomicLoad64(slot)
    return v == 1 ? nil : v
}

func gpu3DPureTests(_ t: inout SelfTest) {
    // VK3e: the same IA32_PAT everywhere.
    var allSame = Machine.rdmsr(msrPAT) == patValue
    for cpu in 0..<smpStarted where perCPUEntry(cpu).pointee.online {
        if patOn(cpu: cpu) != patValue { allSame = false; print("  cpu \(cpu): IA32_PAT differs") }
    }
    t.check("VK3e: IA32_PAT is WB WT UC- UC WP WC UC- UC on every CPU", allSame)
    t.check("VK3e: page flags select WB, UC and WC",
            patTypeName(PageFlags.writeBack.rawValue) == "WB" && patTypeName(PageFlags.uncached.rawValue) == "UC"
                && patTypeName(PageFlags.writeCombining.rawValue) == "WC")
    // Boot mappings keep their memory type: the framebuffer (as Limine
    // mapped it) means the same under the boot PAT and ours, and new MMIO
    // is UC.
    var fbSame = true
    var fbType = "?"
    if let resp = framebuffer_request.response, resp.pointee.framebuffer_count > 0,
       let fb = resp.pointee.framebuffers[0], let addr = fb.pointee.address,
       let tr = AddressSpace.kernel.translate(UInt(bitPattern: addr)) {
        let bits = tr.flags.rawValue & PageFlags.cacheBits
        let index = (bits & PTE.huge != 0 ? 4 : 0) | (bits & PTE.cacheDisable != 0 ? 2 : 0)
            | (bits & PTE.writeThrough != 0 ? 1 : 0)
        fbType = patTypeName(bits)
        fbSame = (bootPAT >> UInt64(8 * index)) & 7 == (patValue >> UInt64(8 * index)) & 7
    }
    print("  note framebuffer mapped \(fbType); IA32_PAT was 0x\(hexDigits(bootPAT, 16)) at boot")
    t.check("VK3e: the framebuffer's memory type is unchanged", fbSame)
    if let m = mapMMIO(UInt(perCPUAddress(0)) & ~UInt(4095), 4096),
       let tr = AddressSpace.kernel.translate(UInt(bitPattern: m)) {
        t.check("VK3e: mapMMIO is still UC", patTypeName(tr.flags.rawValue & PageFlags.cacheBits) == "UC")
    } else {
        t.check("VK3e: mapMMIO is still UC", false)
    }
    t.check("VK3d: map_info caching: CACHED WB, UNCACHED UC, WC WC, NONE/unknown UC",
            GPUMapCache.pageFlags(1) == .writeBack && GPUMapCache.pageFlags(2) == .uncached
                && GPUMapCache.pageFlags(3) == .writeCombining && GPUMapCache.pageFlags(0) == .uncached
                && GPUMapCache.pageFlags(0xF) == .uncached && GPUMapCache.pageFlags(0x11) == .writeBack)

    // VK3f: the region allocator.
    var r = GPURangeAllocator(size: 1 << 20)
    let a = r.allocate(4096), b = r.allocate(5000), c = r.allocate(4096)
    t.check("VK3f: region: page-rounded first-fit offsets", a == 0 && b == 4096 && c == 12288
            && r.freeBytes == (1 << 20) - 16384)
    t.check("VK3f: region: refuses 0, too big, double and stray releases",
            r.allocate(0) == nil && r.allocate(2 << 20) == nil && !r.release(0, 4096 * 300)
                && r.release(4096, 8192) && !r.release(4096, 4096) && !r.release(1 << 20, 4096) && !r.release(100, 4096))
    let d = r.allocate(8192)
    t.check("VK3f: region: a freed hole is reused", d == 4096)
    r.release(0, 4096); r.release(4096, 8192); r.release(12288, 4096)
    t.check("VK3f: region: releases merge back into one run", r.free.count == 1 && r.freeBytes == 1 << 20)
    var full = GPURangeAllocator(size: 3 * 4096)
    t.check("VK3f: region: exhaustion", full.allocate(8192) == 0 && full.allocate(8192) == nil && full.allocate(4096) == 8192
            && full.allocate(1) == nil)
}

func gpu3DTests(_ t: inout SelfTest) {
    gpu3DPureTests(&t)
    guard let g3 = gpu3D else {
        if let g = virtioGPU, g.transport.has(VirtioGPUFeature.virgl) {
            t.check("VK3: the 3D side came up", false)
        } else {
            puts("  note no 3D virtio-gpu (Venus): VK3 device tests skipped\n")
        }
        return
    }
    t.check("VK3d: the host-visible region is mapped write-back",
            AddressSpace.kernel.translate(UInt(bitPattern: g3.hostVisible)).map {
                patTypeName($0.flags.rawValue & PageFlags.cacheBits) == "WB" && $0.phys == g3.hostVisiblePhys
            } == true)

    // Capsets (VK3a).
    let venus = try? g3.capset(id: GPUCapsetID.venus, version: 0)
    func word(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[4 * i]) | UInt32(b[4 * i + 1]) << 8 | UInt32(b[4 * i + 2]) << 16 | UInt32(b[4 * i + 3]) << 24
    }
    guard let v = venus ?? nil, v.count >= 20 else {
        t.check("VK3a: the Venus capset (id 4) is there", false)
        return
    }
    print("  note Venus capset: \(v.count) bytes, wire format \(word(v, 0)), vk.xml 0x\(hexDigits(UInt64(word(v, 1)), 1))")
    t.check("VK3a: Venus capset well-formed (advertised size, wire format 1, blob id 0)",
            UInt32(v.count) == g3.capsetInfo(4)?.maxSize && word(v, 0) == 1 && word(v, 1) >= (1 << 22 | 1 << 12)
                && word(v, 4) != 0)
    gpuCapsetOwnBuffer = true
    let again = try? g3.capset(id: GPUCapsetID.venus, version: 0)
    let virgl2 = try? g3.capset(id: GPUCapsetID.virgl2, version: 2)
    gpuCapsetOwnBuffer = false
    t.check("VK3a: a capset through its own response buffer is the same bytes", (again ?? nil) == v
            && (virgl2 ?? nil)?.count == Int(g3.capsetInfo(2)?.maxSize ?? 0))
    t.check("VK3a: unknown capset id or version: none",
            (try? g3.capset(id: 99, version: 0)) == .some(nil) && (try? g3.capset(id: 4, version: 7)) == .some(nil))

    // An uncached view of the region's first 128 KiB (made before the
    // baseline: its page table is a frame).
    let ucView = mapMMIO(g3.hostVisiblePhys, 32 * 4096)
    // Baseline (capsets cached, collect done).
    g3.collect()
    let frames0 = pmm.usedFrames, heap0 = heap.bytesInUse, region0 = g3.regionFreeBytes
    let live0 = (g3.liveContexts, g3.liveBlobs)

    // Contexts (VK3b).
    t.check("VK3b: bad context arguments refused",
            gpuThrows(.badRequest) { () throws(GPUError) in _ = try g3.createContext(capsetID: 99, ringCount: 1, name: "x") }
                && gpuThrows(.badRequest) { () throws(GPUError) in _ = try g3.createContext(capsetID: 4, ringCount: 0, name: "x") }
                && gpuThrows(.badRequest) { () throws(GPUError) in _ = try g3.createContext(capsetID: 4, ringCount: 65, name: "x") })
    guard let ctx = try? g3.createContext(capsetID: GPUCapsetID.venus, ringCount: 64, name: "selftest") else {
        t.check("VK3b: CTX_CREATE (Venus)", false)
        return
    }
    t.check("VK3b: CTX_CREATE (Venus, 64 rings)", ctx.alive && ctx.id != 0 && g3.liveContexts == live0.0 + 1)

    // SUBMIT_3D and fences (VK3b/c).
    let empty: [UInt8] = []
    let plain = try? g3.submit(ctx, bytes: empty, fenceRing: nil)
    t.check("VK3b: an empty unfenced SUBMIT_3D is accepted", plain == 0)
    let seq1 = try? g3.submit(ctx, bytes: empty, fenceRing: 0)
    let seq2 = try? g3.submit(ctx, bytes: empty, fenceRing: 0)
    t.check("VK3c: fenced submits get sequence numbers 1, 2 on ring 0", seq1 == 1 && seq2 == 2)
    let start = ticks
    let w = g3.waitFence(ctx, ring: 0, seq: 2, deadline: ticks &+ 2 * timerHz, process: nil)
    print("  note fence 2 on ring 0 signalled after \(ticks &- start) tick(s), \(gpuInterrupts) gpu interrupts")
    t.check("VK3c: a fenced no-op submit completes (ring 0)", w == .signaled && g3.signaled(ctx, ring: 0, seq: 1))
    t.check("VK3c: fence 3 of ring 0 and fence 1 of ring 5 aren't signalled",
            !g3.signaled(ctx, ring: 0, seq: 3) && !g3.signaled(ctx, ring: 5, seq: 1)
                && g3.waitFence(ctx, ring: 5, seq: 1, deadline: ticks &+ 2, process: nil) == .timedOut)
    let odd: [UInt8] = [1, 2, 3]
    let huge = [UInt8](repeating: 0, count: GPU3D.maxSubmit + 4)
    t.check("VK3b: SUBMIT_3D refuses a size not a multiple of 4, over 64 KiB, or a ring past the count",
            gpuThrows(.badRequest) { () throws(GPUError) in try g3.submit(ctx, bytes: odd, fenceRing: nil) }
                && gpuThrows(.badRequest) { () throws(GPUError) in try g3.submit(ctx, bytes: huge, fenceRing: nil) }
                && gpuThrows(.badRequest) { () throws(GPUError) in try g3.submit(ctx, bytes: empty, fenceRing: 64) })

    // Blobs (VK3d).
    t.check("VK3d: bad blob arguments refused",
            gpuThrows(.badRequest) { () throws(GPUError) in _ = try g3.createBlob(ctx, memory: GPUBlobMem.guest, flags: 1, size: 4096, blobID: 0) }
                && gpuThrows(.badRequest) { () throws(GPUError) in _ = try g3.createBlob(ctx, memory: 2, flags: 8, size: 4096, blobID: 0) }
                && gpuThrows(.badRequest) { () throws(GPUError) in _ = try g3.createBlob(ctx, memory: 2, flags: 1, size: 0, blobID: 0) }
                && gpuThrows(.badRequest) { () throws(GPUError) in _ = try g3.createBlob(ctx, memory: 2, flags: 1, size: 1 << 40, blobID: 0) })
    if let b = try? g3.createBlob(ctx, memory: GPUBlobMem.host3D, flags: GPUBlobFlag.mappable, size: 65537, blobID: 0),
       let p = g3.kernelAddress(b) {
        print("  note shmem blob: resource \(b.resourceID), \(b.size) bytes at region offset 0x\(hexDigits(b.regionOffset ?? 0, 1)), map_info \(GPUMapCache.name(b.mapInfo))")
        t.check("VK3d: a HOST3D shmem blob (blob id 0, MAPPABLE) is created and mapped (CACHED)",
                b.size == 69632 && b.mapInfo & GPUMapCache.mask == GPUMapCache.cached
                    && g3.regionFreeBytes == region0 - 69632)
        let words = p.assumingMemoryBound(to: UInt64.self)
        let n = Int(b.size) / 8
        for i in 0..<n { words[i] = UInt64(i) &* 0x9E37_79B9_7F4A_7C15 ^ 0x5A5A }
        var ok = true
        for i in 0..<n where words[i] != UInt64(i) &* 0x9E37_79B9_7F4A_7C15 ^ 0x5A5A { ok = false; break }
        // Through a second, uncached view of the same pages: the data is in
        // the host's memory, not only in our cache.
        if let uc = ucView, let o = b.regionOffset, o + 4096 <= 32 * 4096 {
            let u = (uc + Int(o)).assumingMemoryBound(to: UInt64.self)
            if u[1] != words[1] || u[511] != words[511] { ok = false }
        } else {
            ok = false
        }
        t.check("VK3d: blob memory written and read back (WB and UC views agree)", ok)
        let range = g3.closeBlob(b)
        if let range { g3.releaseRange(range.offset, range.length) }
        t.check("VK3d: close: UNMAP_BLOB, DETACH, UNREF; the range comes back",
                range != nil && b.closed && g3.regionFreeBytes == region0 && g3.closeBlob(b) == nil)
    } else {
        t.check("VK3d: a HOST3D shmem blob (blob id 0, MAPPABLE) is created and mapped (CACHED)", false)
    }
    // A blob left open when its context goes (closed after, as on a kill).
    let late = try? g3.createBlob(ctx, memory: GPUBlobMem.host3D, flags: GPUBlobFlag.mappable, size: 4096, blobID: 0)
    // A large submit through the extra buffer, on a throwaway context (the
    // host's decoder makes it fatal: garbage, but valid SUBMIT_3D framing).
    var bigOK = false
    if let junk = try? g3.createContext(capsetID: GPUCapsetID.venus, ringCount: 1, name: "junk") {
        let big = [UInt8](repeating: 0, count: 4096 + 64)
        let s = try? g3.submit(junk, bytes: big, fenceRing: 0)
        bigOK = s == 1 && g3.waitFence(junk, ring: 0, seq: 1, deadline: ticks &+ 2 * timerHz, process: nil) == .signaled
        g3.destroyContext(junk)
    }
    t.check("VK3b: a 4 KiB SUBMIT_3D through the extra buffer, fenced, completes", bigOK)
    g3.destroyContext(ctx)
    if let late, let range = g3.closeBlob(late) { g3.releaseRange(range.offset, range.length) }
    t.check("VK3b: CTX_DESTROY; a blob closed after its context", !ctx.alive && late != nil)
    // gpud may be finishing a collect (and its wake's copy) right now: settle.
    func clean() -> Bool {
        g3.liveContexts == live0.0 && g3.liveBlobs == live0.1 && g3.regionFreeBytes == region0
            && g3.outstandingFences == 0 && pmm.usedFrames == frames0 && heap.bytesInUse <= heap0 + 4096
    }
    let until = ticks &+ timerHz
    while !clean() && ticks < until { g3.collect(); _ = parkUntil(ticks &+ 1) }
    let isClean = clean()
    t.check("VK3: everything freed: contexts, blobs, region, frames and heap at baseline", isClean)
    if !isClean {
        print("  contexts \(live0.0) -> \(g3.liveContexts), blobs \(live0.1) -> \(g3.liveBlobs), region \(region0) -> \(g3.regionFreeBytes), fences \(g3.outstandingFences), frames \(frames0) -> \(pmm.usedFrames), heap \(heap0) -> \(heap.bytesInUse)")
    }
    let c = g3.gpu.control
    t.check("VK3: control queue clean (no timeouts, strays or slots left)",
            c.timeouts == 0 && c.strays == 0 && c.busySlots == 0)
}
