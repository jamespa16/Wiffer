// lib/venus: the Venus runtime (VENUS_ROADMAP.md, VK6).
//
// VenusContext<T: VenusTransport> owns one Venus context on the host:
//
//   open      capset (refuse what we don't speak), context, ring blob,
//             vkCreateRingMESA by SUBMIT_3D, reply blob, and
//             vkSetReplyCommandStreamMESA as the ring's first command.
//   send      encode commands and write them to the ring (no reply). A
//             batch larger than `directLimit` goes into an upload blob and
//             the ring carries vkExecuteCommandStreamsMESA for it.
//   call      the same with a reply: vkSeekReplyCommandStreamMESA(0) and the
//             command(s) in one batch, wait for the ring head to pass them,
//             then decode the reply stream from offset 0.
//   IDs       `allocateID()`: 64-bit object ids, 1, 2, 3, ... per context,
//             never reused (the ring's own id comes from the same counter).
//   errors    a timeout, FATAL ring status, an impossible head, a reply that
//             doesn't decode or a transport failure while the ring is live
//             make the context lost: that call and every later one throw
//             `deviceLost(reason)`. Encoder errors (bad arguments, size
//             limit) are thrown as they are and leave the context usable.
//   trace     `trace`: a sink that gets one VenusTraceEvent per batch,
//             reply, notify and loss (the guest-side VENUS_TRACE).
//
// Single-threaded: one context is used by one thread.

/// Sizes, limits and timeouts of a context.
struct VenusConfig {
    /// Ring buffer bytes (a power of two, 4 KiB ... 16 MiB). Mesa: 128 KiB.
    var ringBufferSize = 128 << 10
    /// Batches up to this size go straight into the ring; larger ones
    /// through an upload blob. Default: a quarter of the ring.
    var directLimit: Int? = nil
    /// Initial reply buffer bytes; it grows (to a power of two) for calls
    /// that ask for more, up to `maxReplySize`.
    var replyBufferSize = 64 << 10
    var maxReplySize = 16 << 20
    /// The largest batch `send`/`call` accept.
    var maxCommandSize = 64 << 20
    /// How long to wait for ring space or for the host to reach a command.
    var timeoutNanoseconds: UInt64 = 10_000_000_000
    /// The host ring thread sleeps (status IDLE) after this long without
    /// work (VkRingCreateInfoMESA.idleTimeout). Mesa: 1 ms.
    var ringIdleTimeoutNanoseconds: UInt64 = 1_000_000
    /// Fence timelines asked for at context creation (ring_idx 0 ..< n).
    var fenceRingCount: UInt32 = 64

    init() {}
}

/// One trace record (VenusContext.trace).
struct VenusTraceEvent: Equatable {
    enum Kind: Equatable {
        /// A batch written to the ring.
        case ring
        /// A batch sent through an upload blob (vkExecuteCommandStreamsMESA).
        case indirect
        /// A SUBMIT_3D (vkCreateRingMESA, vkNotifyRingMESA, vkDestroyRingMESA).
        case submit
        /// A reply decoded (bytes = bytes the decoder read).
        case reply
        /// The context was lost (commandType = -1).
        case lost
    }
    var kind: Kind
    /// VkCommandTypeEXT of the batch's first command (or the reply's).
    var commandType: Int32
    /// Bytes in the batch.
    var bytes: Int
    /// The ring position after the batch (0 for submits).
    var seqno: UInt32

    init(kind: Kind, commandType: Int32, bytes: Int, seqno: UInt32) {
        self.kind = kind
        self.commandType = commandType
        self.bytes = bytes
        self.seqno = seqno
    }
}

extension VenusTraceEvent: CustomStringConvertible {
    var description: String {
        let k: String
        switch kind {
        case .ring: k = "ring"
        case .indirect: k = "indirect"
        case .submit: k = "submit"
        case .reply: k = "reply"
        case .lost: k = "lost"
        }
        return "venus \(k) type=\(commandType) bytes=\(bytes) seqno=\(seqno)"
    }
}

/// The VkCommandTypeEXT at the start of a batch, or -1.
func venusFirstCommandType(_ b: [UInt8]) -> Int32 {
    guard b.count >= 4 else { return -1 }
    return Int32(bitPattern: UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24)
}

final class VenusContext<T: VenusTransport> {
    let transport: T
    let capset: VenusCapset
    let config: VenusConfig
    /// The transport's context handle.
    let contextHandle: UInt32
    /// The ring's object id (vkCreateRingMESA's `ring`).
    let ringID: UInt64
    /// Trace sink; nil (the default) is off.
    var trace: ((VenusTraceEvent) -> Void)? = nil
    /// Why the context is unusable, once it is.
    private(set) var lostReason: VenusLostReason? = nil

    private let ring: VenusRing
    private let ringBlob: VenusBlob
    private var replyBlob: VenusBlob
    private var replyBase: UnsafeMutableRawPointer
    private var uploadBlob: VenusBlob? = nil
    private var uploadBase: UnsafeMutableRawPointer? = nil
    /// Ring position after the last batch that reads the upload blob.
    private var uploadSeqno: UInt32? = nil
    private var nextID: UInt64
    private let directLimit: Int

    // Objects the host requires to stay the same for the context.
    private(set) var instance: VkInstance? = nil
    private var physicalDeviceIDs: [VkPhysicalDevice]? = nil

    private init(transport: T, capset: VenusCapset, config: VenusConfig, contextHandle: UInt32,
                 ring: VenusRing, ringBlob: VenusBlob, ringID: UInt64,
                 replyBlob: VenusBlob, replyBase: UnsafeMutableRawPointer, nextID: UInt64) {
        self.transport = transport
        self.capset = capset
        self.config = config
        self.contextHandle = contextHandle
        self.ring = ring
        self.ringBlob = ringBlob
        self.ringID = ringID
        self.replyBlob = replyBlob
        self.replyBase = replyBase
        self.nextID = nextID
        let limit = config.directLimit ?? (ring.layout.bufferSize / 4)
        directLimit = max(64, min(limit, ring.layout.bufferSize - 64))
    }

    // MARK: Bootstrap (VK6a)

    /// Connect: check the capset, create the context, the ring and the
    /// reply stream. Throws `unsupportedHost` for a host we don't speak,
    /// `transport` if the kernel refuses something, `invalidArgument` for a
    /// bad config. Nothing is left behind on failure.
    static func open(transport: T, config: VenusConfig = VenusConfig(),
                     trace: ((VenusTraceEvent) -> Void)? = nil) throws(VenusError) -> VenusContext<T> {
        let bytes = try transport.capset(id: venusCapsetID, version: venusCapsetVersion, maxBytes: 4096)
        let capset = try VenusCapset.parse(bytes)
        try capset.check()
        guard let layout = VenusRingLayout(bufferSize: config.ringBufferSize),
              config.replyBufferSize >= 4096, config.replyBufferSize <= config.maxReplySize,
              config.maxReplySize <= 1 << 30, config.maxCommandSize >= 4096,
              config.maxCommandSize <= 1 << 30 else { throw .invalidArgument }

        let ctx = try transport.createContext(capsetID: venusCapsetID, ringCount: config.fenceRingCount)
        var blobs: [VenusBlob] = []
        func cleanup() {
            for b in blobs.reversed() { transport.closeBlob(b) }
            transport.destroyContext(ctx)
        }
        do throws(VenusError) {
            let ringBlob = try transport.createBlob(context: ctx, memory: .host3D, flags: .mappable,
                                                    size: layout.blobSize, blobID: 0)
            blobs.append(ringBlob)
            guard ringBlob.size >= layout.size else { throw .invalidArgument }
            let ringBase = try transport.mapBlob(ringBlob)
            guard UInt(bitPattern: ringBase) & 63 == 0 else { throw .invalidArgument }
            let ring = VenusRing(layout: layout, base: ringBase)
            let ringID: UInt64 = 1

            var e = VenusEncoder(limit: 4096)
            e.vkCreateRingMESA(ring: ringID, pCreateInfo: layout.createInfo(
                resourceID: ringBlob.resourceID, idleTimeoutNanoseconds: config.ringIdleTimeoutNanoseconds))
            let create = try e.finish()
            _ = try transport.submit(context: ctx, create, fenceRing: nil)
            trace?(VenusTraceEvent(kind: .submit, commandType: venusFirstCommandType(create),
                                   bytes: create.count, seqno: 0))

            let replyBlob = try transport.createBlob(context: ctx, memory: .host3D, flags: .mappable,
                                                     size: config.replyBufferSize, blobID: 0)
            blobs.append(replyBlob)
            guard replyBlob.size >= config.replyBufferSize else { throw .invalidArgument }
            let replyBase = try transport.mapBlob(replyBlob)

            let c = VenusContext(transport: transport, capset: capset, config: config, contextHandle: ctx,
                                 ring: ring, ringBlob: ringBlob, ringID: ringID,
                                 replyBlob: replyBlob, replyBase: replyBase, nextID: ringID + 1)
            c.trace = trace
            try c.setReplyStream(replyBlob)
            return c
        } catch {
            cleanup()
            throw error
        }
    }

    /// Destroy the ring (if the context is alive), close the blobs and the
    /// context. Every later use throws `deviceLost(.closed)` (or the
    /// earlier loss reason).
    func destroy() {
        if lostReason == .closed { return }
        if lostReason == nil {
            var e = VenusEncoder(limit: 64)
            e.vkDestroyRingMESA(ring: ringID)
            if let b = try? e.finish() {
                _ = try? transport.submit(context: contextHandle, b, fenceRing: nil)
                trace?(VenusTraceEvent(kind: .submit, commandType: venusFirstCommandType(b), bytes: b.count, seqno: 0))
            }
        }
        if let u = uploadBlob { transport.closeBlob(u) }
        uploadBlob = nil
        uploadBase = nil
        transport.closeBlob(replyBlob)
        transport.closeBlob(ringBlob)
        transport.destroyContext(contextHandle)
        lostReason = .closed
    }

    // MARK: Object IDs (VK6d)

    /// A new object id: increasing from 1 within the context, never reused.
    func allocateID() -> UInt64 {
        let id = nextID
        nextID &+= 1
        return id
    }

    /// The next id `allocateID()` will return.
    var peekNextID: UInt64 { nextID }

    // MARK: Errors (VK6e)

    /// Throw if the context is lost or closed.
    func checkAlive() throws(VenusError) {
        if let r = lostReason { throw .deviceLost(r) }
    }

    /// Mark the context lost (the first reason sticks) and return the error.
    private func lose(_ r: VenusLostReason) -> VenusError {
        if lostReason == nil {
            lostReason = r
            trace?(VenusTraceEvent(kind: .lost, commandType: -1, bytes: 0, seqno: ring.cur))
        }
        return .deviceLost(lostReason ?? r)
    }

    // MARK: Ring submission (VK6b)

    /// Encode commands (no reply) and write them to the ring.
    func send(_ encode: (inout VenusEncoder) -> Void) throws(VenusError) {
        try checkAlive()
        let bytes = try encodeBatch(encode)
        _ = try submitBatch(bytes, prefix: [])
    }

    /// Encode one or more commands whose first has `.generateReply`, run
    /// them, wait, and decode their replies in order. `replySize` is the
    /// most reply bytes (VenusEncoder.measure of a template reply); nil uses
    /// the whole reply buffer.
    func call<R>(replySize: Int? = nil, _ encode: (inout VenusEncoder) -> Void,
                 decode: (inout VenusDecoder) throws(VenusError) -> R) throws(VenusError) -> R {
        try checkAlive()
        let bytes = try encodeBatch(encode)
        guard bytes.count >= 8, bytes[4] & 1 != 0 else { throw .invalidArgument }
        var n = replySize ?? replyBlob.size
        guard n >= 0, n <= config.maxReplySize else { throw .invalidArgument }
        if n > replyBlob.size { try growReply(n) }
        n = min(n, replyBlob.size)

        var seek = VenusEncoder(limit: 64)
        seek.vkSeekReplyCommandStreamMESA(position: 0)
        let seqno = try submitBatch(bytes, prefix: seek.bytes)
        try waitFor(seqno)

        let reply = Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(replyBase), count: n))
        var d = VenusDecoder(reply)
        do throws(VenusError) {
            let r = try decode(&d)
            trace?(VenusTraceEvent(kind: .reply, commandType: venusFirstCommandType(reply),
                                   bytes: d.offset, seqno: seqno))
            return r
        } catch {
            throw lose(.malformedReply)
        }
    }

    /// Wait until the host has consumed everything written so far.
    func waitIdle() throws(VenusError) {
        try checkAlive()
        try waitFor(ring.cur)
    }

    /// The ring position after everything written so far.
    var ringSeqno: UInt32 { ring.cur }

    private func encodeBatch(_ encode: (inout VenusEncoder) -> Void) throws(VenusError) -> [UInt8] {
        var e = VenusEncoder(limit: config.maxCommandSize)
        encode(&e)
        let bytes = try e.finish()
        guard !bytes.isEmpty, bytes.count & 3 == 0 else { throw .invalidArgument }
        return bytes
    }

    /// Write `prefix` + `bytes` (or `prefix` + an indirect execute of
    /// `bytes`) to the ring; the batch's sequence number.
    private func submitBatch(_ bytes: [UInt8], prefix: [UInt8]) throws(VenusError) -> UInt32 {
        if prefix.count + bytes.count <= directLimit {
            let seqno = try writeRing(prefix + bytes)
            trace?(VenusTraceEvent(kind: .ring, commandType: venusFirstCommandType(bytes),
                                   bytes: bytes.count, seqno: seqno))
            return seqno
        }
        let upload = try stageUpload(bytes)
        var e = VenusEncoder(limit: 256)
        e.vkExecuteCommandStreamsMESA(streamCount: 1, pStreams: [VkCommandStreamDescriptionMESA(
            resourceId: upload.resourceID, offset: 0, size: UInt64(bytes.count))],
            dependencyCount: 0, flags: VkCommandStreamExecutionFlagsMESA())
        let seqno = try writeRing(prefix + e.bytes)
        uploadSeqno = seqno
        trace?(VenusTraceEvent(kind: .indirect, commandType: venusFirstCommandType(bytes),
                               bytes: bytes.count, seqno: seqno))
        return seqno
    }

    /// Copy a large batch into the upload blob (growing it, and waiting for
    /// the host to finish with what was there).
    private func stageUpload(_ bytes: [UInt8]) throws(VenusError) -> VenusBlob {
        if let s = uploadSeqno { try waitFor(s); uploadSeqno = nil }
        if uploadBlob == nil || uploadBlob!.size < bytes.count {
            if let old = uploadBlob { transport.closeBlob(old) }
            uploadBlob = nil
            uploadBase = nil
            var size = 1 << 16
            while size < bytes.count { size <<= 1 }
            do throws(VenusError) {
                let b = try transport.createBlob(context: contextHandle, memory: .host3D, flags: .mappable,
                                                 size: size, blobID: 0)
                uploadBlob = b
                guard b.size >= bytes.count else { throw .invalidArgument }
                uploadBase = try transport.mapBlob(b)
            } catch {
                throw lose(venusLostTransport(error))
            }
        }
        guard let b = uploadBlob, let base = uploadBase else { throw lose(.transport(0)) }
        bytes.withUnsafeBytes { src in
            if let s = src.baseAddress { base.copyMemory(from: s, byteCount: bytes.count) }
        }
        return b
    }

    /// A larger reply buffer: create and map it, point the ring's reply
    /// stream at it, wait until the host has switched, close the old one.
    private func growReply(_ n: Int) throws(VenusError) {
        var size = replyBlob.size
        while size < n { size <<= 1 }
        let new: VenusBlob
        let base: UnsafeMutableRawPointer
        do throws(VenusError) {
            new = try transport.createBlob(context: contextHandle, memory: .host3D, flags: .mappable,
                                           size: size, blobID: 0)
            guard new.size >= n else { transport.closeBlob(new); throw .invalidArgument }
            do throws(VenusError) { base = try transport.mapBlob(new) } catch {
                transport.closeBlob(new)
                throw error
            }
        } catch {
            throw lose(venusLostTransport(error))
        }
        let old = replyBlob
        replyBlob = new
        replyBase = base
        do throws(VenusError) {
            try setReplyStream(new)
            try waitFor(ring.cur)
        } catch {
            // The context is lost already; the old blob goes either way.
            transport.closeBlob(old)
            throw error
        }
        transport.closeBlob(old)
    }

    /// vkSetReplyCommandStreamMESA through the ring.
    private func setReplyStream(_ b: VenusBlob) throws(VenusError) {
        var e = VenusEncoder(limit: 128)
        e.vkSetReplyCommandStreamMESA(pStream: VkCommandStreamDescriptionMESA(
            resourceId: b.resourceID, offset: 0, size: UInt64(b.size)))
        let bytes = e.bytes
        let seqno = try writeRing(bytes)
        trace?(VenusTraceEvent(kind: .ring, commandType: venusFirstCommandType(bytes), bytes: bytes.count, seqno: seqno))
    }

    /// Wait for room, write, publish, check the status, notify if idle.
    private func writeRing(_ bytes: [UInt8]) throws(VenusError) -> UInt32 {
        let n = bytes.count
        guard n > 0, n <= ring.layout.bufferSize else { throw .invalidArgument }
        let start = transport.nowNanoseconds()
        var iteration = 0
        while true {
            let head = ring.head
            guard let used = ring.inFlight(head: head) else { throw lose(.badRingHead) }
            if ring.layout.bufferSize - used >= n { break }
            if ring.status.contains(.fatal) { throw lose(.ringFatal) }
            if transport.nowNanoseconds() &- start >= config.timeoutNanoseconds { throw lose(.timeout) }
            transport.relax(iteration)
            iteration += 1
        }
        ring.write(bytes)
        ring.publish()
        let seqno = ring.cur
        let status = ring.status
        if status.contains(.fatal) { throw lose(.ringFatal) }
        if status.contains(.idle) { try notify(seqno) }
        return seqno
    }

    /// vkNotifyRingMESA by SUBMIT_3D: wake the host's ring thread.
    private func notify(_ seqno: UInt32) throws(VenusError) {
        var e = VenusEncoder(limit: 64)
        e.vkNotifyRingMESA(ring: ringID, seqno: seqno, flags: VkRingNotifyFlagsMESA())
        let b = e.bytes
        do throws(VenusError) {
            _ = try transport.submit(context: contextHandle, b, fenceRing: nil)
        } catch {
            throw lose(venusLostTransport(error))
        }
        trace?(VenusTraceEvent(kind: .submit, commandType: venusFirstCommandType(b), bytes: b.count, seqno: seqno))
    }

    /// Poll the head until it reaches `seqno` (VK6c).
    private func waitFor(_ seqno: UInt32) throws(VenusError) {
        let start = transport.nowNanoseconds()
        var iteration = 0
        while true {
            let head = ring.head
            guard ring.inFlight(head: head) != nil else { throw lose(.badRingHead) }
            if ring.reached(seqno, head: head) { return }
            if ring.status.contains(.fatal) { throw lose(.ringFatal) }
            if transport.nowNanoseconds() &- start >= config.timeoutNanoseconds { throw lose(.timeout) }
            transport.relax(iteration)
            iteration += 1
        }
    }
}

/// The loss reason for a transport failure.
func venusLostTransport(_ e: VenusError) -> VenusLostReason {
    if case .transport(let c) = e { return .transport(c) }
    if case .deviceLost(let r) = e { return r }
    return .transport(0)
}

// MARK: - Instance and physical devices (for /bin/vkinfo)

extension VenusContext {
    /// The host's Vulkan instance version (vkEnumerateInstanceVersion).
    func enumerateInstanceVersion() throws(VenusError) -> UInt32 {
        let r = try call({ $0.vkEnumerateInstanceVersion(commandFlags: .generateReply) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkEnumerateInstanceVersionReply in
                             try d.vkEnumerateInstanceVersionReply() })
        guard r.result == .success else { throw .vkResult(r.result.rawValue) }
        guard let v = r.pApiVersion else { throw lose(.malformedReply) }
        return v
    }

    /// Create the context's one VkInstance (Venus allows one per context).
    /// No layers or extensions (the host refuses any). `apiVersion` is
    /// raised to 1.1, the least Venus accepts.
    func createInstance(applicationName: String = "wiffer",
                        apiVersion: UInt32 = venusVulkan1_3) throws(VenusError) -> VkInstance {
        try checkAlive()
        guard instance == nil else { throw .invalidArgument }
        let id = VkInstance(allocateID())
        let info = VkInstanceCreateInfo(pApplicationInfo: VkApplicationInfo(
            pApplicationName: applicationName, pEngineName: "wiffer",
            apiVersion: max(apiVersion, venusVulkan1_1)))
        let r = try call({ $0.vkCreateInstance(commandFlags: .generateReply, pCreateInfo: info, pInstance: id) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreateInstanceReply in
                             try d.vkCreateInstanceReply() })
        guard r.result == .success else { throw .vkResult(r.result.rawValue) }
        instance = id
        return id
    }

    /// Destroy the instance (asynchronous).
    func destroyInstance() throws(VenusError) {
        guard let i = instance else { return }
        try send { $0.vkDestroyInstance(instance: i) }
        instance = nil
        physicalDeviceIDs = nil
    }

    /// The host's physical devices. Their ids are chosen on the first call
    /// and reused after (the host requires the same ids every time).
    func enumeratePhysicalDevices(limit: Int = 32) throws(VenusError) -> [VkPhysicalDevice] {
        try checkAlive()
        guard let inst = instance else { throw .invalidArgument }
        if let ids = physicalDeviceIDs { return ids }
        let first = try call({ $0.vkEnumeratePhysicalDevices(commandFlags: .generateReply, instance: inst,
                                                             pPhysicalDeviceCount: 0) },
                             decode: { (d: inout VenusDecoder) throws(VenusError) -> VkEnumeratePhysicalDevicesReply in
                                 try d.vkEnumeratePhysicalDevicesReply() })
        guard first.result == .success else { throw .vkResult(first.result.rawValue) }
        guard let total = first.pPhysicalDeviceCount else { throw lose(.malformedReply) }
        let count = min(Int(total), max(0, limit))
        if count == 0 { physicalDeviceIDs = []; return [] }
        var ids: [VkPhysicalDevice] = []
        for _ in 0..<count { ids.append(VkPhysicalDevice(allocateID())) }
        let r = try call({ $0.vkEnumeratePhysicalDevices(commandFlags: .generateReply, instance: inst,
                                                         pPhysicalDeviceCount: UInt32(count), pPhysicalDevices: ids) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkEnumeratePhysicalDevicesReply in
                             try d.vkEnumeratePhysicalDevicesReply() })
        guard r.result == .success || r.result == .incomplete else { throw .vkResult(r.result.rawValue) }
        let n = Int(r.pPhysicalDeviceCount ?? 0)
        guard n <= count else { throw lose(.malformedReply) }
        let got = Array(ids.prefix(n))
        physicalDeviceIDs = got
        return got
    }

    /// VkPhysicalDeviceProperties of a physical device.
    func physicalDeviceProperties(_ pd: VkPhysicalDevice) throws(VenusError) -> VkPhysicalDeviceProperties {
        let r = try call({ $0.vkGetPhysicalDeviceProperties(commandFlags: .generateReply, physicalDevice: pd) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkGetPhysicalDevicePropertiesReply in
                             try d.vkGetPhysicalDevicePropertiesReply() })
        guard let p = r.pProperties else { throw lose(.malformedReply) }
        return p
    }

    /// VkPhysicalDeviceProperties2 with the extension structs named by the
    /// template chain filled in (only structs the host supports).
    func physicalDeviceProperties2(_ pd: VkPhysicalDevice,
                                   chain: [VkPhysicalDeviceProperties2Next]) throws(VenusError) -> VkPhysicalDeviceProperties2 {
        let template = VkPhysicalDeviceProperties2(pNext: chain)
        let r = try call({ $0.vkGetPhysicalDeviceProperties2(commandFlags: .generateReply, physicalDevice: pd,
                                                             pProperties: template) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkGetPhysicalDeviceProperties2Reply in
                             try d.vkGetPhysicalDeviceProperties2Reply() })
        guard let p = r.pProperties else { throw lose(.malformedReply) }
        return p
    }

    /// Memory types and heaps (arrays cut to their counts).
    func physicalDeviceMemoryProperties(_ pd: VkPhysicalDevice) throws(VenusError) -> VkPhysicalDeviceMemoryProperties {
        let r = try call({ $0.vkGetPhysicalDeviceMemoryProperties(commandFlags: .generateReply, physicalDevice: pd) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkGetPhysicalDeviceMemoryPropertiesReply in
                             try d.vkGetPhysicalDeviceMemoryPropertiesReply() })
        guard var p = r.pMemoryProperties,
              Int(p.memoryTypeCount) <= p.memoryTypes.count,
              Int(p.memoryHeapCount) <= p.memoryHeaps.count else { throw lose(.malformedReply) }
        p.memoryTypes = Array(p.memoryTypes.prefix(Int(p.memoryTypeCount)))
        p.memoryHeaps = Array(p.memoryHeaps.prefix(Int(p.memoryHeapCount)))
        return p
    }

    /// Queue families (count, then the array).
    func physicalDeviceQueueFamilyProperties(_ pd: VkPhysicalDevice, limit: Int = 64) throws(VenusError) -> [VkQueueFamilyProperties] {
        let first = try call({ $0.vkGetPhysicalDeviceQueueFamilyProperties(commandFlags: .generateReply, physicalDevice: pd,
                                                                           pQueueFamilyPropertyCount: 0) },
                             decode: { (d: inout VenusDecoder) throws(VenusError) -> VkGetPhysicalDeviceQueueFamilyPropertiesReply in
                                 try d.vkGetPhysicalDeviceQueueFamilyPropertiesReply() })
        guard let total = first.pQueueFamilyPropertyCount else { throw lose(.malformedReply) }
        let count = min(Int(total), max(0, limit))
        if count == 0 { return [] }
        let template = [VkQueueFamilyProperties](repeating: VkQueueFamilyProperties(), count: count)
        let r = try call({ $0.vkGetPhysicalDeviceQueueFamilyProperties(commandFlags: .generateReply, physicalDevice: pd,
                                                                       pQueueFamilyPropertyCount: UInt32(count),
                                                                       pQueueFamilyProperties: template) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkGetPhysicalDeviceQueueFamilyPropertiesReply in
                             try d.vkGetPhysicalDeviceQueueFamilyPropertiesReply() })
        let n = Int(r.pQueueFamilyPropertyCount ?? 0)
        guard n <= count, r.pQueueFamilyProperties.count >= n else { throw lose(.malformedReply) }
        return Array(r.pQueueFamilyProperties.prefix(n))
    }
}
