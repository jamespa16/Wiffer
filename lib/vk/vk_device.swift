// lib/vk: the device, its queue, submission, fences and semaphores
// (VK7 steps 2 and 9).

/// What `VKPhysicalDevice.createDevice` asks for.
struct VKDeviceCreateInfo {
    /// The queue family; nil picks the first with graphics and compute,
    /// else the first with compute.
    var queueFamily: UInt32? = nil
    /// Enable timeline semaphores if the device has them.
    var timelineSemaphores = true

    init(queueFamily: UInt32? = nil, timelineSemaphores: Bool = true) {
        self.queueFamily = queueFamily
        self.timelineSemaphores = timelineSemaphores
    }
}

/// A VkDevice with one queue. Requires Vulkan 1.3 (synchronization2 and
/// dynamic rendering are core there, and lib/vk uses both).
final class VKDevice<T: VenusTransport> {
    unowned(unsafe) let physicalDevice: VKPhysicalDevice<T>
    let handle: VkDevice
    /// What is enabled.
    let enabled: VKFeatures
    let queueFamily: UInt32
    private(set) var queues: [VKQueue<T>] = []
    private(set) var destroyed = false
    /// Live objects per kind (VKObjectKind.rawValue).
    private var live = [Int](repeating: 0, count: VKObjectKind.allCases.count)
    /// Memory objects still alive (closed at destroy if leaked).
    var memories: [VKDeviceMemory<T>] = []

    var instance: VKInstance<T> { physicalDevice.instance }
    var context: VenusContext<T> { physicalDevice.instance.context }
    /// The device's queue.
    var queue: VKQueue<T> { queues[0] }

    private init(physicalDevice: VKPhysicalDevice<T>, handle: VkDevice, enabled: VKFeatures, queueFamily: UInt32) {
        self.physicalDevice = physicalDevice
        self.handle = handle
        self.enabled = enabled
        self.queueFamily = queueFamily
    }

    static func create(physicalDevice pd: VKPhysicalDevice<T>, info: VKDeviceCreateInfo) throws(VKError) -> VKDevice<T> {
        let inst = pd.instance
        try inst.checkAlive()
        guard pd.apiVersion >= vkMakeVersion(1, 3) else {
            throw .unsupported("Vulkan 1.3 (device has \(vkVersionString(pd.apiVersion)))")
        }
        guard pd.features.synchronization2, pd.features.dynamicRendering else {
            throw .unsupported("synchronization2 and dynamicRendering")
        }
        let family: UInt32
        if let f = info.queueFamily {
            guard Int(f) < pd.queueFamilies.count, pd.queueFamilies[Int(f)].queueCount > 0 else {
                throw .invalidUsage("queue family \(f)")
            }
            family = f
        } else if let f = pd.queueFamily(with: [.graphics, .compute]) ?? pd.queueFamily(with: .compute) {
            family = f
        } else {
            throw .unsupported("a compute queue")
        }
        var enabled = VKFeatures()
        enabled.synchronization2 = true
        enabled.dynamicRendering = true
        enabled.timelineSemaphore = info.timelineSemaphores && pd.features.timelineSemaphore
        var v12 = VkPhysicalDeviceVulkan12Features()
        v12.timelineSemaphore = enabled.timelineSemaphore
        var v13 = VkPhysicalDeviceVulkan13Features()
        v13.synchronization2 = true
        v13.dynamicRendering = true
        let createInfo = VkDeviceCreateInfo(
            pNext: [.physicalDeviceVulkan12Features(v12), .physicalDeviceVulkan13Features(v13)],
            queueCreateInfoCount: 1,
            pQueueCreateInfos: [VkDeviceQueueCreateInfo(queueFamilyIndex: family, queueCount: 1, pQueuePriorities: [1.0])])

        guard let ring = inst.acquireFenceRing() else { throw .unsupported("a free fence ring for the queue") }
        let ctx = inst.context
        let id = VkDevice(ctx.allocateID())
        let r: VkCreateDeviceReply
        do throws(VKError) {
            r = try vkTry { () throws(VenusError) in
                try ctx.call({ $0.vkCreateDevice(commandFlags: .generateReply, physicalDevice: pd.handle,
                                                 pCreateInfo: createInfo, pDevice: id) },
                             decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreateDeviceReply in
                                 try d.vkCreateDeviceReply() })
            }
            try vkCheck(r.result)
        } catch {
            inst.releaseFenceRing(ring)
            throw error
        }
        let dev = VKDevice(physicalDevice: pd, handle: id, enabled: enabled, queueFamily: family)
        // Mesa vn_queue_init: the queue is fetched once, with the fence
        // ring (ring_idx) its virtio-gpu fences signal on.
        let q = VkQueue(ctx.allocateID())
        do throws(VKError) {
            try vkTry { () throws(VenusError) in
                try ctx.send { $0.vkGetDeviceQueue2(device: id, pQueueInfo: VkDeviceQueueInfo2(
                    pNext: [.deviceQueueTimelineInfoMESA(VkDeviceQueueTimelineInfoMESA(ringIdx: ring))],
                    queueFamilyIndex: family, queueIndex: 0), pQueue: q) }
            }
        } catch {
            _ = try? ctx.send { $0.vkDestroyDevice(device: id) }
            inst.releaseFenceRing(ring)
            throw error
        }
        dev.queues = [VKQueue(device: dev, handle: q, family: family, fenceRing: ring)]
        inst.devices.append(dev)
        return dev
    }

    func checkAlive() throws(VKError) {
        if destroyed { throw .invalidUsage("device destroyed") }
        if let r = context.lostReason { throw .deviceLost(r) }
    }

    // MARK: Object accounting

    func track(_ kind: VKObjectKind) { live[kind.rawValue] += 1 }
    func untrack(_ kind: VKObjectKind) { live[kind.rawValue] -= 1 }
    func liveCount(_ kind: VKObjectKind) -> Int { live[kind.rawValue] }

    /// Objects created on this device and not destroyed yet.
    var leaks: [VKLeak] {
        var out: [VKLeak] = []
        for k in VKObjectKind.allCases where live[k.rawValue] != 0 { out.append(VKLeak(kind: k, count: live[k.rawValue])) }
        return out
    }

    /// Wait until the queue is idle (blocks on a fence where possible).
    func waitIdle() throws(VKError) {
        try checkAlive()
        try queue.waitIdle()
    }

    /// Wait for the queue, report leaks (through `instance.log`), close the
    /// blobs of memory still alive, destroy the device and give its fence
    /// ring back. Returns the leak report (empty when clean).
    @discardableResult
    func destroy() -> [VKLeak] {
        if destroyed { return [] }
        let report = leaks
        if !report.isEmpty, let log = instance.log {
            var s = "vk: device \(handle.id) destroyed with live objects:"
            for l in report { s += " \(l.count) \(l.kind.name)" }
            log(s)
        }
        let ctx = context
        if ctx.lostReason == nil { _ = try? queue.waitIdle() }
        for m in memories { m.releaseBlob() }
        memories = []
        if ctx.lostReason == nil {
            _ = try? ctx.send { $0.vkDestroyDevice(device: handle) }
            _ = try? ctx.waitIdle()
        }
        for q in queues { instance.releaseFenceRing(q.fenceRing) }
        destroyed = true
        if let i = instance.devices.firstIndex(where: { $0 === self }) { instance.devices.remove(at: i) }
        return report
    }

    // MARK: Synchronization objects (VK7 step 9)

    /// A fence (optionally created signaled).
    func createFence(signaled: Bool = false) throws(VKError) -> VKFence<T> {
        try checkAlive()
        let ctx = context
        let id = VkFence(ctx.allocateID())
        let flags: VkFenceCreateFlags = signaled ? .signaled : []
        try vkTry { () throws(VenusError) in
            try ctx.send { $0.vkCreateFence(device: handle, pCreateInfo: VkFenceCreateInfo(flags: flags), pFence: id) }
        }
        track(.fence)
        return VKFence(device: self, handle: id, signaled: signaled)
    }

    /// A binary semaphore, or a timeline semaphore starting at `initialValue`.
    func createSemaphore(timeline: Bool = false, initialValue: UInt64 = 0) throws(VKError) -> VKSemaphore<T> {
        try checkAlive()
        if timeline && !enabled.timelineSemaphore { throw .unsupported("timeline semaphores") }
        let ctx = context
        let id = VkSemaphore(ctx.allocateID())
        let info = VkSemaphoreCreateInfo(pNext: timeline
            ? [.semaphoreTypeCreateInfo(VkSemaphoreTypeCreateInfo(semaphoreType: .timeline, initialValue: initialValue))] : [])
        try vkTry { () throws(VenusError) in
            try ctx.send { $0.vkCreateSemaphore(device: handle, pCreateInfo: info, pSemaphore: id) }
        }
        track(.semaphore)
        return VKSemaphore(device: self, handle: id, timeline: timeline)
    }
}

/// A semaphore wait or signal in a submission.
struct VKSemaphoreSubmit<T: VenusTransport> {
    var semaphore: VKSemaphore<T>
    /// The timeline value (ignored for binary semaphores).
    var value: UInt64
    var stages: VkPipelineStageFlags2

    init(_ semaphore: VKSemaphore<T>, value: UInt64 = 0, stages: VkPipelineStageFlags2 = .allCommands) {
        self.semaphore = semaphore
        self.value = value
        self.stages = stages
    }
}

/// One batch of vkQueueSubmit2.
struct VKSubmitInfo<T: VenusTransport> {
    var commandBuffers: [VKCommandBuffer<T>]
    var waits: [VKSemaphoreSubmit<T>]
    var signals: [VKSemaphoreSubmit<T>]

    init(_ commandBuffers: [VKCommandBuffer<T>], waits: [VKSemaphoreSubmit<T>] = [],
         signals: [VKSemaphoreSubmit<T>] = []) {
        self.commandBuffers = commandBuffers
        self.waits = waits
        self.signals = signals
    }
}

/// The device's queue, bound to fence ring `fenceRing`.
final class VKQueue<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkQueue
    let family: UInt32
    /// The virtio-gpu fence ring (ring_idx) bound to this queue.
    let fenceRing: UInt32
    /// Submits that got a kernel fence / fell back to polling (EAGAIN).
    private(set) var fencedSubmits = 0
    private(set) var unfencedFallbacks = 0

    init(device: VKDevice<T>, handle: VkQueue, family: UInt32, fenceRing: UInt32) {
        self.device = device
        self.handle = handle
        self.family = family
        self.fenceRing = fenceRing
    }

    /// vkQueueSubmit2 (asynchronous, through the ring). With a fence, also a
    /// kernel fence on this queue's ring (see VKFence.wait).
    func submit(_ batches: [VKSubmitInfo<T>], fence: VKFence<T>? = nil) throws(VKError) {
        try device.checkAlive()
        var infos: [VkSubmitInfo2] = []
        for b in batches {
            var cmds: [VkCommandBufferSubmitInfo] = []
            for c in b.commandBuffers {
                guard c.state == .executable, !c.pool.destroyed else {
                    throw .invalidUsage("command buffer \(c.handle.id) is not executable")
                }
                cmds.append(VkCommandBufferSubmitInfo(commandBuffer: c.handle))
            }
            func sems(_ list: [VKSemaphoreSubmit<T>]) throws(VKError) -> [VkSemaphoreSubmitInfo] {
                var out: [VkSemaphoreSubmitInfo] = []
                for s in list {
                    guard !s.semaphore.destroyed else { throw .invalidUsage("semaphore destroyed") }
                    out.append(VkSemaphoreSubmitInfo(semaphore: s.semaphore.handle,
                                                     value: s.semaphore.timeline ? s.value : 0, stageMask: s.stages))
                }
                return out
            }
            let w = try sems(b.waits), s = try sems(b.signals)
            infos.append(VkSubmitInfo2(waitSemaphoreInfoCount: UInt32(w.count), pWaitSemaphoreInfos: w,
                                       commandBufferInfoCount: UInt32(cmds.count), pCommandBufferInfos: cmds,
                                       signalSemaphoreInfoCount: UInt32(s.count), pSignalSemaphoreInfos: s))
        }
        if let f = fence {
            guard !f.destroyed else { throw .invalidUsage("fence destroyed") }
            guard !f.inUse else { throw .invalidUsage("fence \(f.handle.id) submitted again without a reset") }
        }
        let ctx = device.context
        let fh = fence?.handle ?? .null
        try vkTry { () throws(VenusError) in
            try ctx.send { $0.vkQueueSubmit2(queue: handle, submitCount: UInt32(infos.count), pSubmits: infos, fence: fh) }
        }
        if let f = fence {
            f.inUse = true
            f.signaledKnown = false
            f.kernelSeq = try kernelFence()
        }
    }

    /// Submit one command buffer.
    func submit(_ cmd: VKCommandBuffer<T>, waits: [VKSemaphoreSubmit<T>] = [],
                signals: [VKSemaphoreSubmit<T>] = [], fence: VKFence<T>? = nil) throws(VKError) {
        try submit([VKSubmitInfo([cmd], waits: waits, signals: signals)], fence: fence)
    }

    /// A kernel fence that signals once the host queue has finished
    /// everything submitted so far: SUBMIT_3D of vkWaitRingSeqnoMESA (the
    /// host's decoder waits until its ring thread has run our submit) with
    /// a fence on this queue's ring_idx (virglrenderer submits an empty
    /// VkFence-signalling batch on the bound queue and retires the virtio
    /// fence when it signals), as Mesa does for WSI. nil when the kernel's
    /// fence cap is reached (EAGAIN): callers then poll the host.
    func kernelFence() throws(VKError) -> UInt64? {
        let ctx = device.context
        var e = VenusEncoder(limit: 64)
        e.vkWaitRingSeqnoMESA(ring: ctx.ringID, seqno: UInt64(ctx.ringSeqno))
        let bytes = try vkTry { () throws(VenusError) in try e.finish() }
        do throws(VenusError) {
            let seq = try ctx.transport.submit(context: ctx.contextHandle, bytes, fenceRing: fenceRing)
            fencedSubmits += 1
            return seq
        } catch {
            if case .transport(let c) = error, c == vkErrnoAgain {
                unfencedFallbacks += 1
                return nil
            }
            throw VKError(error)
        }
    }

    /// Block until the queue has finished everything submitted so far: on a
    /// kernel fence (gpu_fence_wait), or vkQueueWaitIdle when none is left.
    func waitIdle() throws(VKError) {
        try device.checkAlive()
        let ctx = device.context
        if let seq = try kernelFence() {
            let ok = try vkTry { () throws(VenusError) in
                try ctx.transport.waitFence(context: ctx.contextHandle, ring: fenceRing, seq: seq,
                                            timeoutNanoseconds: ctx.config.timeoutNanoseconds)
            }
            if !ok { throw .deviceLost(.timeout) }
            return
        }
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkQueueWaitIdle(commandFlags: .generateReply, queue: handle) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkQueueWaitIdleReply in
                             try d.vkQueueWaitIdleReply() })
        }
        try vkCheck(r.result)
    }
}

/// A VkFence. `wait` blocks in the kernel when its submit got a kernel
/// fence (the usual case); otherwise it polls vkGetFenceStatus.
final class VKFence<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkFence
    private(set) var destroyed = false
    /// Submitted and not reset since.
    var inUse = false
    /// Known signaled (created so, or a wait/status saw it).
    var signaledKnown: Bool
    /// The kernel fence (on the queue's ring) of the submit, if any.
    var kernelSeq: UInt64? = nil

    init(device: VKDevice<T>, handle: VkFence, signaled: Bool) {
        self.device = device
        self.handle = handle
        signaledKnown = signaled
        inUse = signaled
    }

    /// Wait until signaled; false on timeout. A fence that was never
    /// submitted (and not created signaled) is an error, not a hang.
    func wait(timeoutNanoseconds: UInt64 = ~0) throws(VKError) -> Bool {
        if destroyed { throw .invalidUsage("fence destroyed") }
        try device.checkAlive()
        if signaledKnown { return true }
        guard inUse else { throw .invalidUsage("waiting on fence \(handle.id) that was never submitted") }
        let ctx = device.context
        if let seq = kernelSeq {
            let ok = try vkTry { () throws(VenusError) in
                try ctx.transport.waitFence(context: ctx.contextHandle, ring: device.queue.fenceRing, seq: seq,
                                            timeoutNanoseconds: timeoutNanoseconds)
            }
            if ok { signaledKnown = true; kernelSeq = nil }
            return ok
        }
        let start = ctx.transport.nowNanoseconds()
        var i = 0
        while true {
            if try status() { return true }
            if ctx.transport.nowNanoseconds() &- start >= timeoutNanoseconds { return false }
            ctx.transport.relax(i)
            i += 1
        }
    }

    /// Whether it has signaled (does not block).
    func status() throws(VKError) -> Bool {
        if destroyed { throw .invalidUsage("fence destroyed") }
        if signaledKnown { return true }
        let ctx = device.context
        if let seq = kernelSeq {
            let ok = try vkTry { () throws(VenusError) in
                try ctx.transport.waitFence(context: ctx.contextHandle, ring: device.queue.fenceRing, seq: seq,
                                            timeoutNanoseconds: 0)
            }
            if ok { signaledKnown = true; kernelSeq = nil }
            return ok
        }
        let dev = device.handle
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkGetFenceStatus(commandFlags: .generateReply, device: dev, fence: handle) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkGetFenceStatusReply in
                             try d.vkGetFenceStatusReply() })
        }
        try vkCheck(r.result)
        if r.result == .success { signaledKnown = true }
        return signaledKnown
    }

    /// vkResetFences (back to unsignaled, ready for another submit).
    func reset() throws(VKError) {
        if destroyed { throw .invalidUsage("fence destroyed") }
        let ctx = device.context
        let dev = device.handle
        try vkTry { () throws(VenusError) in
            try ctx.send { $0.vkResetFences(device: dev, fenceCount: 1, pFences: [handle]) }
        }
        inUse = false
        signaledKnown = false
        kernelSeq = nil
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        device.untrack(.fence)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkDestroyFence(device: dev, fence: handle) } }
    }
}

/// A VkSemaphore: binary (GPU-GPU ordering between submits) or timeline
/// (a 64-bit counter the host and the CPU can signal and wait for).
final class VKSemaphore<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkSemaphore
    let timeline: Bool
    private(set) var destroyed = false

    init(device: VKDevice<T>, handle: VkSemaphore, timeline: Bool) {
        self.device = device
        self.handle = handle
        self.timeline = timeline
    }

    private func checkTimeline() throws(VKError) {
        if destroyed { throw .invalidUsage("semaphore destroyed") }
        if !timeline { throw .invalidUsage("not a timeline semaphore") }
        try device.checkAlive()
    }

    /// vkGetSemaphoreCounterValue.
    func value() throws(VKError) -> UInt64 {
        try checkTimeline()
        let ctx = device.context
        let dev = device.handle
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkGetSemaphoreCounterValue(commandFlags: .generateReply, device: dev, semaphore: handle) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkGetSemaphoreCounterValueReply in
                             try d.vkGetSemaphoreCounterValueReply() })
        }
        try vkCheck(r.result)
        guard let v = r.pValue else { throw .deviceLost(.malformedReply) }
        return v
    }

    /// vkSignalSemaphore from the CPU (the value must increase).
    func signal(_ value: UInt64) throws(VKError) {
        try checkTimeline()
        let ctx = device.context
        let dev = device.handle
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkSignalSemaphore(commandFlags: .generateReply, device: dev,
                                                pSignalInfo: VkSemaphoreSignalInfo(semaphore: handle, value: value)) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkSignalSemaphoreReply in
                             try d.vkSignalSemaphoreReply() })
        }
        try vkCheck(r.result)
    }

    /// Wait until the counter reaches `value`; false on timeout. Polls the
    /// counter (relaxing between polls, like the ring), as Mesa does
    /// without feedback; a VKFence on the signalling submit blocks instead.
    func wait(_ value: UInt64, timeoutNanoseconds: UInt64 = ~0) throws(VKError) -> Bool {
        try checkTimeline()
        let ctx = device.context
        let start = ctx.transport.nowNanoseconds()
        var i = 0
        while true {
            if try self.value() >= value { return true }
            if ctx.transport.nowNanoseconds() &- start >= timeoutNanoseconds { return false }
            ctx.transport.relax(i)
            i += 1
        }
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        device.untrack(.semaphore)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkDestroySemaphore(device: dev, semaphore: handle) } }
    }
}
