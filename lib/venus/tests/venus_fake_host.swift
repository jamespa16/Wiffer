// The fake Venus host for host tests (VK6, and lib/vk's tests through
// lib/vk/TESTSRCS): a fake transport with a scripted host that runs the
// ring like virglrenderer's vkr_ring does.
//
// The fake host keeps blobs in host memory, validates vkCreateRingMESA's
// layout as vkr_ring_layout_init does, and runs the ring whenever the
// runtime relaxes (polls without progress) or the test calls `step()`:
// it reads tail - head bytes (across the wrap), handles the transport
// commands itself (vkSetReplyCommandStreamMESA, vkSeekReplyCommandStreamMESA,
// vkExecuteCommandStreamsMESA, which reads an upload blob), and matches
// every other command byte for byte against a script of expected commands
// (encoded by the test with the same generated encoders), writing the
// scripted reply into the reply stream. Anything unexpected sets the ring's
// FATAL bit, like a CS error on the real host. The clock is fake: each
// relax advances it 1 ms. SUBMIT_3D also takes vkWaitRingSeqnoMESA (VK7's
// fence path): the host runs the ring up to the seqno first, as
// vkr_context_wait_ring_seqno does; a fenced submit on a ring other than 0
// needs that ring bound (`boundFenceRings`, like virglrenderer's
// sync_queues), otherwise the fence never signals.

final class VenusFakeBlob {
    let blob: VenusBlob
    let memory: VenusBlobMemory
    let flags: VenusBlobFlags
    let blobID: UInt64
    let base: UnsafeMutableRawPointer
    var mapped = false

    init(_ blob: VenusBlob, memory: VenusBlobMemory, flags: VenusBlobFlags, blobID: UInt64) {
        self.blob = blob
        self.memory = memory
        self.flags = flags
        self.blobID = blobID
        base = UnsafeMutableRawPointer.allocate(byteCount: blob.size, alignment: 4096)
        base.initializeMemory(as: UInt8.self, repeating: 0xa5, count: blob.size)
    }
    deinit { base.deallocate() }

    var isShmem: Bool { memory == .host3D && flags == .mappable && blobID == 0 }
}

struct VenusFakeExpect {
    var command: [UInt8]
    var reply: [UInt8]?
}

final class VenusFakeHost: VenusTransport {
    var capsetBytes: [UInt8]
    // Failure injection.
    var failCreateBlobAt: Int? = nil     // fail the n-th createBlob (0-based)
    var failSubmit = false
    var failFencedSubmit: Int32? = nil  // a fenced submit throws transport(code) (EAGAIN: 11)
    var failContext = false
    // Bookkeeping.
    var blobs: [VenusFakeBlob] = []
    var blobsCreated = 0
    var blobsClosed = 0
    var contextsCreated = 0
    var contextsDestroyed = 0
    var contextCapsetID: UInt32 = 0
    var submits: [[UInt8]] = []
    var clock: UInt64 = 0
    var relaxCount = 0
    private var nextHandle: UInt32 = 1
    private var nextResID: UInt32 = 100
    private var fenceSeq: UInt64 = 0
    /// Fence rings a VkQueue is bound to (ring 0 always works). nil: any.
    var boundFenceRings: Set<UInt32>? = nil
    /// Fences submitted on unbound rings (they never signal).
    var deadFences: Set<UInt64> = []
    var fencedSubmits = 0
    var ringWaits = 0
    // The ring as the host sees it.
    var ringID: UInt64? = nil
    var ringBlob: VenusFakeBlob? = nil
    var ringBufferSize = 0
    var ringIdleTimeout: UInt64 = 0
    var hostCur: UInt32 = 0
    var ringsCreated = 0
    var ringsDestroyed = 0
    var notifies = 0
    // The reply stream.
    var replyBlob: VenusFakeBlob? = nil
    var replyOffset = 0
    var replySize = 0
    var replyPos = 0
    var replyStreamsSet = 0
    // Behaviour.
    var expects: [VenusFakeExpect] = []
    var expectIndex = 0
    var pauseRelaxes = 0
    var stalled = false
    var bytesPerStep = Int.max
    var goIdle = false
    var asleep = false
    var badHead: UInt32? = nil
    // What happened.
    var fatal = false
    var fatalWhy = ""
    var seen: [Int32] = []
    var wrappedCommands = 0
    var indirectStreams = 0
    var maxPending = 0

    init(capset: [UInt8] = venusTestCapset().encoded()) {
        capsetBytes = capset
    }

    func expect(_ encode: (inout VenusEncoder) -> Void, reply: ((inout VenusEncoder) -> Void)? = nil) {
        var e = VenusEncoder()
        encode(&e)
        var r: [UInt8]? = nil
        if let reply = reply {
            var re = VenusEncoder()
            reply(&re)
            r = re.bytes
        }
        expects.append(VenusFakeExpect(command: e.bytes, reply: r))
    }

    func expectRaw(_ command: [UInt8], reply: [UInt8]?) {
        expects.append(VenusFakeExpect(command: command, reply: reply))
    }

    var allExpectsConsumed: Bool { expectIndex == expects.count }
    var openBlobs: Int { blobs.count }

    // MARK: VenusTransport

    func capset(id: UInt32, version: UInt32, maxBytes: Int) throws(VenusError) -> [UInt8] {
        guard id == venusCapsetID, version == 0 else { throw .transport(-22) }
        return Array(capsetBytes.prefix(maxBytes))
    }

    func createContext(capsetID: UInt32, ringCount: UInt32) throws(VenusError) -> UInt32 {
        if failContext { throw .transport(-12) }
        contextsCreated += 1
        contextCapsetID = capsetID
        return 7
    }

    func destroyContext(_ context: UInt32) {
        contextsDestroyed += 1
        ringBlob = nil
        replyBlob = nil
    }

    func submit(context: UInt32, _ bytes: [UInt8], fenceRing: UInt32?) throws(VenusError) -> UInt64 {
        if failSubmit { throw .transport(-5) }
        if fenceRing != nil, let c = failFencedSubmit { throw .transport(c) }
        submits.append(bytes)
        if bytes.count & 3 != 0 { setFatal("submit not a multiple of 4") }
        do throws(VenusError) {
            var d = VenusDecoder(bytes)
            let type = try d.i32()
            _ = try d.u32()
            seen.append(type)
            switch type {
            case VkCommandTypeEXT.vkCreateRingMESA.rawValue: try createRing(&d)
            case VkCommandTypeEXT.vkNotifyRingMESA.rawValue:
                let id = try d.u64()
                _ = try d.u32()
                _ = try d.u32()
                guard id == ringID else { setFatal("notify of unknown ring"); break }
                notifies += 1
                asleep = false
                clearStatus(VenusRingStatus.idle.rawValue)
            case VkCommandTypeEXT.vkWaitRingSeqnoMESA.rawValue:
                let id = try d.u64()
                let seqno = try d.u64()
                guard id == ringID, seqno <= UInt64(UInt32.max) else { setFatal("wait on unknown ring"); break }
                ringWaits += 1
                asleep = false
                var tries = 0
                while !fatal && (UInt32(truncatingIfNeeded: seqno) &- hostCur) & 0x8000_0000 == 0
                        && UInt32(truncatingIfNeeded: seqno) != hostCur && tries < 64 {
                    step()
                    tries += 1
                }
                if UInt32(truncatingIfNeeded: seqno) != hostCur
                    && (UInt32(truncatingIfNeeded: seqno) &- hostCur) & 0x8000_0000 == 0 {
                    setFatal("ring wait never reached \(seqno)")
                }
            case VkCommandTypeEXT.vkDestroyRingMESA.rawValue:
                guard try d.u64() == ringID else { setFatal("destroy of unknown ring"); break }
                ringsDestroyed += 1
                ringBlob = nil
                ringID = nil
                replyBlob = nil      // the reply stream was the ring's encoder
            default: setFatal("unexpected submit \(type)")
            }
            if !d.atEnd { setFatal("submit has trailing bytes") }
        } catch {
            setFatal("submit decode \(error)")
        }
        if let r = fenceRing {
            fenceSeq += 1
            fencedSubmits += 1
            if r != 0, let bound = boundFenceRings, !bound.contains(r) { deadFences.insert(fenceSeq) }
            return fenceSeq
        }
        return 0
    }

    func createBlob(context: UInt32, memory: VenusBlobMemory, flags: VenusBlobFlags,
                    size: Int, blobID: UInt64) throws(VenusError) -> VenusBlob {
        if let n = failCreateBlobAt, n == blobsCreated { blobsCreated += 1; throw .transport(-28) }
        blobsCreated += 1
        guard size > 0, size <= 1 << 28 else { throw .transport(-22) }
        let b = VenusBlob(handle: nextHandle, resourceID: nextResID, size: (size + 4095) & ~4095)
        nextHandle += 1
        nextResID += 1
        blobs.append(VenusFakeBlob(b, memory: memory, flags: flags, blobID: blobID))
        return b
    }

    func mapBlob(_ blob: VenusBlob) throws(VenusError) -> UnsafeMutableRawPointer {
        guard let f = find(handle: blob.handle), f.flags.contains(.mappable) else { throw .transport(-22) }
        f.mapped = true
        return f.base
    }

    func unmapBlob(_ blob: VenusBlob) { find(handle: blob.handle)?.mapped = false }

    func closeBlob(_ blob: VenusBlob) {
        guard let i = blobs.firstIndex(where: { $0.blob.handle == blob.handle }) else { return }
        // Like vkr_context_destroy_resource: closing a live ring's or the
        // reply stream's blob is fatal.
        if let r = ringBlob, r.blob.handle == blob.handle { setFatal("ring blob closed while live") }
        if let r = replyBlob, r.blob.handle == blob.handle { setFatal("reply blob closed while in use") }
        blobs.remove(at: i)
        blobsClosed += 1
    }

    func waitFence(context: UInt32, ring: UInt32, seq: UInt64, timeoutNanoseconds: UInt64) throws(VenusError) -> Bool {
        seq <= fenceSeq && !deadFences.contains(seq)
    }

    func nowNanoseconds() -> UInt64 { clock }

    func relax(_ iteration: Int) {
        relaxCount += 1
        clock += 1_000_000
        if pauseRelaxes > 0 { pauseRelaxes -= 1; return }
        step()
    }

    // MARK: Host side

    func find(handle: UInt32) -> VenusFakeBlob? { blobs.first { $0.blob.handle == handle } }
    func find(resourceID: UInt32) -> VenusFakeBlob? { blobs.first { $0.blob.resourceID == resourceID } }

    func setFatal(_ why: String) {
        if !fatal { fatalWhy = why }
        fatal = true
        if let r = ringBlob {
            let p = r.base + VenusRingLayout.statusOffset
            venusAtomicStore32(p, venusAtomicLoad32(p) | VenusRingStatus.fatal.rawValue)
        }
    }

    func setStatus(_ bits: UInt32) {
        guard let r = ringBlob else { return }
        let p = r.base + VenusRingLayout.statusOffset
        venusAtomicStore32(p, venusAtomicLoad32(p) | bits)
    }

    func clearStatus(_ bits: UInt32) {
        guard let r = ringBlob else { return }
        let p = r.base + VenusRingLayout.statusOffset
        venusAtomicStore32(p, venusAtomicLoad32(p) & ~bits)
    }

    /// vkr_dispatch_vkCreateRingMESA + vkr_ring_layout_init.
    private func createRing(_ d: inout VenusDecoder) throws(VenusError) {
        let id = try d.u64()
        guard try d.pointer() else { setFatal("ring create info NULL"); return }
        try d.sType(.ringCreateInfoMESA)
        guard try d.chainTypes().isEmpty else { setFatal("ring create chain"); return }
        _ = try d.u32()                       // flags
        let resID = try d.u32()
        let offset = try d.u64(), size = try d.u64(), idle = try d.u64()
        let head = try d.u64(), tail = try d.u64(), status = try d.u64()
        let bufOff = try d.u64(), bufSize = try d.u64(), extraOff = try d.u64(), extraSize = try d.u64()
        guard ringID == nil else { setFatal("second ring"); return }
        guard let blob = find(resourceID: resID), blob.isShmem else { setFatal("ring resource not shmem"); return }
        guard size <= UInt64(blob.blob.size), offset <= UInt64(blob.blob.size) - size else { setFatal("ring outside blob"); return }
        let regions: [(UInt64, UInt64)] = [(head, 4), (tail, 4), (status, 4), (bufOff, bufSize), (extraOff, extraSize)]
        for (i, r) in regions.enumerated() {
            guard r.0 <= size, r.1 <= size - r.0, r.0 & 3 == 0 else { setFatal("ring region \(i) bad"); return }
            for (j, o) in regions.enumerated() where j > i {
                if r.0 < o.0 + o.1 && o.0 < r.0 + r.1 { setFatal("ring regions \(i) \(j) overlap"); return }
            }
        }
        guard bufSize > 0, bufSize <= 16 << 20, bufSize & (bufSize - 1) == 0 else { setFatal("ring size"); return }
        guard head == UInt64(VenusRingLayout.headOffset), tail == UInt64(VenusRingLayout.tailOffset),
              status == UInt64(VenusRingLayout.statusOffset), bufOff == UInt64(VenusRingLayout.bufferOffset) else {
            setFatal("fake host only knows Mesa's layout"); return
        }
        // The host requires head and status to be 0.
        guard venusAtomicLoad32(blob.base) == 0, venusAtomicLoad32(blob.base + 128) == 0 else {
            setFatal("ring head/status not zero"); return
        }
        ringID = id
        ringBlob = blob
        ringBufferSize = Int(bufSize)
        ringIdleTimeout = idle
        hostCur = 0
        ringsCreated += 1
    }

    /// Run the ring: what vkr_ring_thread does in one wakeup.
    func step() {
        guard let rb = ringBlob, !fatal, !stalled, !asleep else { return }
        let tail = venusAtomicLoad32(rb.base + VenusRingLayout.tailOffset)
        let pending = Int(tail &- hostCur)
        if pending == 0 {
            if goIdle { setStatus(VenusRingStatus.idle.rawValue); asleep = true }
            return
        }
        guard pending <= ringBufferSize else { setFatal("tail beyond the buffer"); return }
        maxPending = max(maxPending, pending)
        let mask = UInt32(ringBufferSize - 1)
        let buf = rb.base + VenusRingLayout.bufferOffset
        var bytes = [UInt8](repeating: 0, count: pending)
        for i in 0..<pending {
            bytes[i] = buf.load(fromByteOffset: Int((hostCur &+ UInt32(i)) & mask), as: UInt8.self)
        }
        var off = 0
        var budget = bytesPerStep
        while off < pending && budget > 0 {
            guard let used = runCommand(bytes, at: off, nested: false), used > 0 else {
                if !fatal { setFatal("bad command at \(off)") }
                return
            }
            if Int(hostCur & mask) + used > ringBufferSize { wrappedCommands += 1 }
            off += used
            budget -= used
            hostCur &+= UInt32(used)
            venusAtomicStore32(rb.base + VenusRingLayout.headOffset, badHead ?? hostCur)
        }
    }

    /// One command at `at`; its size, or nil (fatal).
    private func runCommand(_ bytes: [UInt8], at: Int, nested: Bool) -> Int? {
        do throws(VenusError) {
            var d = VenusDecoder(bytes, from: at)
            let type = try d.i32()
            _ = try d.u32()
            switch type {
            case VkCommandTypeEXT.vkSetReplyCommandStreamMESA.rawValue:
                guard try d.pointer() else { return nil }
                let res = try d.u32(), off = try d.u64(), size = try d.u64()
                guard let b = find(resourceID: res), b.isShmem,
                      size <= UInt64(b.blob.size), off <= UInt64(b.blob.size) - size else { return nil }
                replyBlob = b
                replyOffset = Int(off)
                replySize = Int(size)
                replyPos = 0
                replyStreamsSet += 1
                seen.append(type)
                return d.offset - at
            case VkCommandTypeEXT.vkSeekReplyCommandStreamMESA.rawValue:
                let pos = try d.u64()
                guard replyBlob != nil, pos <= UInt64(replySize) else { return nil }
                replyPos = Int(pos)
                seen.append(type)
                return d.offset - at
            case VkCommandTypeEXT.vkExecuteCommandStreamsMESA.rawValue:
                guard !nested else { return nil }
                let count = try d.u32()
                guard count == 1, try d.arraySize() == 1 else { return nil }
                let res = try d.u32(), off = try d.u64(), size = try d.u64()
                guard try d.arraySize() == 0, try d.u32() == 0, try d.arraySize() == 0 else { return nil }
                _ = try d.u32()
                guard let b = find(resourceID: res), b.isShmem,
                      size <= UInt64(b.blob.size), off <= UInt64(b.blob.size) - size else { return nil }
                let stream = Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(b.base + Int(off)), count: Int(size)))
                indirectStreams += 1
                seen.append(type)
                var o = 0
                while o < stream.count {
                    guard let n = runCommand(stream, at: o, nested: true), n > 0 else { return nil }
                    o += n
                }
                return d.offset - at
            default:
                guard expectIndex < expects.count else { setFatal("no command expected, got \(type)"); return nil }
                let e = expects[expectIndex]
                guard at + e.command.count <= bytes.count,
                      Array(bytes[at..<(at + e.command.count)]) == e.command else {
                    setFatal("command \(expectIndex) (type \(type)) differs from the script")
                    return nil
                }
                expectIndex += 1
                seen.append(type)
                if let r = e.reply {
                    guard let rb = replyBlob, replyPos + r.count <= replySize else {
                        setFatal("reply stream overflow"); return nil
                    }
                    r.withUnsafeBytes { src in
                        if let s = src.baseAddress { (rb.base + replyOffset + replyPos).copyMemory(from: s, byteCount: r.count) }
                    }
                    replyPos += r.count
                }
                return e.command.count
            }
        } catch {
            return nil
        }
    }
}

/// The capset virglrenderer 1.2.0 sends (vkr_get_capset).
func venusTestCapset() -> VenusCapset {
    var c = VenusCapset()
    c.wireFormatVersion = 1
    c.vkXmlVersion = venusVkXmlVersion
    c.commandSerializationSpecVersion = 1
    c.protocolSpecVersion = 3
    c.supportsBlobID0 = true
    c.extensionMask = [UInt32](repeating: 0, count: 32)
    c.extensionMask[0] = 1 | (1 << 5)           // valid, extension 5
    c.extensionMask[12] = 1 << 1                // extension 385 (VK_MESA_venus_protocol is 385)
    c.allowVkWaitSyncs = true
    c.supportsMultipleTimelines = true
    return c
}

func venusTestConfig(ring: Int = 4096) -> VenusConfig {
    var c = VenusConfig()
    c.ringBufferSize = ring
    c.replyBufferSize = 4096
    c.timeoutNanoseconds = 50_000_000      // 50 relaxes of the fake clock
    return c
}

/// Open a context on a fresh fake host; nil (and a failure) if it throws.
func venusTestOpen(_ t: Tests, _ host: VenusFakeHost, _ config: VenusConfig = venusTestConfig(),
                   _ label: String) -> VenusContext<VenusFakeHost>? {
    do throws(VenusError) {
        return try VenusContext.open(transport: host, config: config)
    } catch {
        t.check(false, label, error.description)
        return nil
    }
}

/// The bytes an encoder body writes.
func venusTestBytes(_ body: (inout VenusEncoder) -> Void) -> [UInt8] {
    var e = VenusEncoder()
    body(&e)
    return e.bytes
}

/// The error a throwing body produced, or nil.
func venusErr<R>(_ body: () throws(VenusError) -> R) -> VenusError? {
    do throws(VenusError) { _ = try body(); return nil } catch { return error }
}

