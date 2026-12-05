// Host tests for the Venus runtime (VK6). The fake host (VenusFakeHost) and
// the shared helpers are in venus_fake_host.swift (lib/vk's tests use them too).

func venusRuntimeTests(_ t: Tests) {
    venusCapsetTests(t)
    venusRingLayoutTests(t)
    venusBootstrapTests(t)
    venusVkinfoFlowTests(t)
    venusRingFlowTests(t)
    venusLostTests(t)
    venusIndirectAndReplyGrowthTests(t)
    venusRuntimeFuzz(t)
    venusSDKRuntimeExample(t)
}

func venusCapsetTests(_ t: Tests) {
    t.section("runtime: capset")
    let good = venusTestCapset()
    let bytes = good.encoded()
    t.equal(bytes.count, VenusCapset.size, "capset is 160 bytes")
    do throws(VenusError) {
        let c = try VenusCapset.parse(bytes)
        t.equal(c, good, "capset round trip")
        try c.check()
        t.check(c.extensionMaskValid, "mask valid bit")
        t.check(c.hostSupportsExtension(number: 5), "extension 5 supported")
        t.check(c.hostSupportsExtension(number: 385), "extension 385 supported")
        t.check(!c.hostSupportsExtension(number: 6), "extension 6 not supported")
        t.check(!c.hostSupportsExtension(number: 0) && !c.hostSupportsExtension(number: 1024), "out-of-range numbers")
        t.equal(Int(c.effectiveProtocolSpecVersion), 3, "effective protocol spec")
        // Longer capsets (a future host) parse; trailing bytes are ignored.
        let longer = try VenusCapset.parse(bytes + [1, 2, 3, 4, 5])
        t.equal(longer, good, "trailing bytes ignored")
        // A short capset (an older host) gets zeros for what's missing.
        let short = try VenusCapset.parse(Array(bytes.prefix(20)))
        t.equal(Int(short.wireFormatVersion), 1, "short capset fields")
        t.check(!short.allowVkWaitSyncs && !short.extensionMaskValid, "short capset defaults")
        try short.check()
        t.check(short.hostSupportsExtension(number: 77), "no mask: every extension assumed")
        // A newer host clamps to what we speak.
        var newer = good
        newer.vkXmlVersion = venusVkXmlVersion + 10
        newer.protocolSpecVersion = 9
        t.equal(Int(newer.effectiveVkXmlVersion), Int(venusVkXmlVersion), "vk.xml clamps")
        t.equal(Int(newer.effectiveProtocolSpecVersion), Int(venusProtocolSpecVersion), "protocol spec clamps")
    } catch {
        t.check(false, "good capset", error.description)
    }
    t.equal(venusErr { () throws(VenusError) in try VenusCapset.parse(Array(bytes.prefix(19))) },
            .unsupportedHost(.capsetTruncated(19)), "truncated capset refused")
    t.equal(venusErr { () throws(VenusError) in try VenusCapset.parse([]) },
            .unsupportedHost(.capsetTruncated(0)), "empty capset refused")
    var c = good
    c.wireFormatVersion = 2
    t.equal(venusErr { () throws(VenusError) in try c.check() }, .unsupportedHost(.wireFormat(2)), "wire format 2 refused")
    c.wireFormatVersion = 0
    t.equal(venusErr { () throws(VenusError) in try c.check() }, .unsupportedHost(.wireFormat(0)), "wire format 0 refused")
    c = good
    c.vkXmlVersion = 1 << 22
    t.equal(venusErr { () throws(VenusError) in try c.check() }, .unsupportedHost(.vkXmlVersion(1 << 22)), "Vulkan 1.0 refused")
    c = good
    c.protocolSpecVersion = 0
    t.equal(venusErr { () throws(VenusError) in try c.check() }, .unsupportedHost(.protocolVersion), "protocol spec 0 refused")
    c = good
    c.supportsBlobID0 = false
    t.equal(venusErr { () throws(VenusError) in try c.check() }, .unsupportedHost(.noBlobID0), "no blob id 0 refused")

    // Opening refuses the same, and creates nothing on the host.
    var bad = good
    bad.wireFormatVersion = 2
    let h = VenusFakeHost(capset: bad.encoded())
    t.equal(venusErr { () throws(VenusError) in try VenusContext.open(transport: h) }, .unsupportedHost(.wireFormat(2)),
            "open refuses wire format 2")
    t.equal(h.contextsCreated, 0, "no context for a refused host")
    let h2 = VenusFakeHost(capset: Array(good.encoded().prefix(12)))
    t.equal(venusErr { () throws(VenusError) in try VenusContext.open(transport: h2) },
            .unsupportedHost(.capsetTruncated(12)), "open refuses a truncated capset")

    t.fuzz("capset parse", seeds: [bytes, Array(bytes.prefix(20))], iterations: 3000) { b in
        if let c = try? VenusCapset.parse(b) {
            _ = try? c.check()
            for n in [0, 1, 31, 32, 385, 1023, 1024, -5] { _ = c.hostSupportsExtension(number: n) }
        }
    }
}

func venusRingLayoutTests(_ t: Tests) {
    t.section("runtime: ring layout")
    guard let l = VenusRingLayout(bufferSize: 128 << 10) else { t.check(false, "Mesa's ring size"); return }
    t.equal(l.extraOffset, 192 + (128 << 10), "extra after the buffer")
    t.equal(l.size, 192 + (128 << 10) + 4, "ring size as Mesa's")
    t.equal(l.blobSize, 135168, "blob rounded to 4 KiB")
    t.check(VenusRingLayout(bufferSize: 3000) == nil, "not a power of two")
    t.check(VenusRingLayout(bufferSize: 2048) == nil, "too small")
    t.check(VenusRingLayout(bufferSize: 32 << 20) == nil, "over virglrenderer's 16 MiB")
    t.check(VenusRingLayout(bufferSize: 16 << 20) != nil, "16 MiB is allowed")
    let info = l.createInfo(resourceID: 42, idleTimeoutNanoseconds: 1_000_000)
    t.equal(info, VkRingCreateInfoMESA(resourceId: 42, offset: 0, size: UInt64(l.size), idleTimeout: 1_000_000,
                                       headOffset: 0, tailOffset: 64, statusOffset: 128, bufferOffset: 192,
                                       bufferSize: 128 << 10, extraOffset: UInt64(l.extraOffset), extraSize: 4),
            "create info")

    // Atomic helpers keep the other half of the word.
    let p = UnsafeMutableRawPointer.allocate(byteCount: 16, alignment: 8)
    p.storeBytes(of: 0x1122_3344_5566_7788 as UInt64, as: UInt64.self)
    t.equal(Int(venusAtomicLoad32(p)), 0x5566_7788, "atomic load low half")
    venusAtomicStore32(p, 0xdead_beef)
    t.equal(Int(p.load(as: UInt64.self) >> 32), 0x1122_3344, "atomic store keeps high half")
    t.equal(Int(venusAtomicLoad32(p)), 0xdead_beef, "atomic store")
    p.deallocate()
}

func venusBootstrapTests(_ t: Tests) {
    t.section("runtime: bootstrap")
    let host = VenusFakeHost()
    var events: [VenusTraceEvent] = []
    let ctx: VenusContext<VenusFakeHost>
    do throws(VenusError) {
        ctx = try VenusContext.open(transport: host, config: venusTestConfig(), trace: { events.append($0) })
    } catch {
        t.check(false, "open", error.description)
        return
    }
    t.equal(host.contextsCreated, 1, "one context")
    t.equal(Int(host.contextCapsetID), 4, "context init with the Venus capset id")
    t.equal(host.ringsCreated, 1, "vkCreateRingMESA submitted")
    t.equal(host.ringID ?? 0, ctx.ringID, "ring id")
    t.check(!host.fatal, "host accepted the ring", host.fatalWhy)
    t.equal(host.submits.count, 1, "only vkCreateRingMESA went by SUBMIT_3D")
    t.equal(host.blobs.count, 2, "ring and reply blobs")
    t.check(host.blobs.allSatisfy { $0.isShmem && $0.mapped }, "blobs are HOST3D, MAPPABLE, blob id 0, mapped")
    t.equal(Int(host.ringIdleTimeout), 1_000_000, "idle timeout 1 ms")
    t.equal(host.ringBufferSize, 4096, "ring buffer size")
    // The reply stream is the ring's first command.
    host.step()
    t.equal(host.replyStreamsSet, 1, "vkSetReplyCommandStreamMESA ran")
    t.equal(host.replyBlob?.blob.handle ?? 0, host.blobs[1].blob.handle, "reply stream is the reply blob")
    t.equal(host.replySize, 4096, "reply stream size")
    t.equal(events.count, 2, "trace: create ring, set reply stream")
    if events.count == 2 {
        t.equal(events[0], VenusTraceEvent(kind: .submit, commandType: VkCommandTypeEXT.vkCreateRingMESA.rawValue,
                                           bytes: host.submits[0].count, seqno: 0), "trace create ring")
        t.equal(events[1].kind, .ring, "trace set reply kind")
        t.equal(Int(events[1].commandType), 178, "trace set reply type")
        t.equal(events[1].bytes, 36, "trace set reply size")
        t.equal(Int(events[1].seqno), 36, "trace set reply seqno")
    }
    t.check(events.allSatisfy { !$0.description.isEmpty }, "trace descriptions")

    // IDs: increasing, never 0 or reused (the ring took 1).
    t.equal(Int(ctx.ringID), 1, "ring id is the first id")
    var last: UInt64 = ctx.ringID
    var ok = true
    for _ in 0..<1000 {
        let id = ctx.allocateID()
        if id <= last || id == 0 { ok = false }
        last = id
    }
    t.check(ok, "allocateID strictly increasing")
    t.equal(Int(ctx.peekNextID), Int(last) + 1, "peekNextID")

    ctx.destroy()
    t.equal(host.ringsDestroyed, 1, "destroy sends vkDestroyRingMESA")
    t.equal(host.openBlobs, 0, "destroy closes every blob")
    t.equal(host.contextsDestroyed, 1, "destroy destroys the context")
    t.check(!host.fatal, "destroy order is safe for the host", host.fatalWhy)
    t.equal(venusErr { () throws(VenusError) in try ctx.waitIdle() }, .deviceLost(.closed), "closed context throws")
    ctx.destroy()
    t.equal(host.contextsDestroyed, 1, "destroy twice is harmless")

    // Failures part-way leave nothing behind.
    for at in 0..<2 {
        let h = VenusFakeHost()
        h.failCreateBlobAt = at
        t.equal(venusErr { () throws(VenusError) in try VenusContext.open(transport: h, config: venusTestConfig()) },
                .transport(-28), "blob \(at) failure is reported")
        t.equal(h.openBlobs, 0, "blob \(at) failure: no blobs left")
        t.equal(h.contextsDestroyed, 1, "blob \(at) failure: context destroyed")
    }
    let hs = VenusFakeHost()
    hs.failSubmit = true
    t.equal(venusErr { () throws(VenusError) in try VenusContext.open(transport: hs, config: venusTestConfig()) },
            .transport(-5), "ring create submit failure")
    t.equal(hs.openBlobs, 0, "submit failure: no blobs left")
    let hc = VenusFakeHost()
    hc.failContext = true
    t.equal(venusErr { () throws(VenusError) in try VenusContext.open(transport: hc, config: venusTestConfig()) },
            .transport(-12), "context failure")
    var badConfig = venusTestConfig()
    badConfig.ringBufferSize = 5000
    t.equal(venusErr { () throws(VenusError) in try VenusContext.open(transport: VenusFakeHost(), config: badConfig) },
            .invalidArgument, "bad ring size refused")
}

func venusVkinfoFlowTests(_ t: Tests) {
    t.section("runtime: vkinfo flow")
    let host = VenusFakeHost()
    guard let ctx = venusTestOpen(t, host, venusTestConfig(ring: 8192), "open") else { return }
    // Ids: ring 1, instance 2, physical devices 3 and 4.
    host.expect({ $0.vkEnumerateInstanceVersion(commandFlags: .generateReply) },
                reply: { $0.vkEnumerateInstanceVersionReply(VkEnumerateInstanceVersionReply(result: .success, pApiVersion: 0x40_3000 | 307)) })
    let info = VkInstanceCreateInfo(pApplicationInfo: VkApplicationInfo(pApplicationName: "vkinfo", pEngineName: "wiffer",
                                                                        apiVersion: venusVulkan1_3))
    host.expect({ $0.vkCreateInstance(commandFlags: .generateReply, pCreateInfo: info, pInstance: VkInstance(2)) },
                reply: { $0.vkCreateInstanceReply(VkCreateInstanceReply(result: .success, pInstance: VkInstance(2))) })
    host.expect({ $0.vkEnumeratePhysicalDevices(commandFlags: .generateReply, instance: VkInstance(2), pPhysicalDeviceCount: 0) },
                reply: { $0.vkEnumeratePhysicalDevicesReply(VkEnumeratePhysicalDevicesReply(result: .success, pPhysicalDeviceCount: 2)) })
    let pds = [VkPhysicalDevice(3), VkPhysicalDevice(4)]
    host.expect({ $0.vkEnumeratePhysicalDevices(commandFlags: .generateReply, instance: VkInstance(2),
                                                pPhysicalDeviceCount: 2, pPhysicalDevices: pds) },
                reply: { $0.vkEnumeratePhysicalDevicesReply(VkEnumeratePhysicalDevicesReply(
                    result: .success, pPhysicalDeviceCount: 2, pPhysicalDevices: pds)) })
    var props = VkPhysicalDeviceProperties()
    props.apiVersion = 0x40_3000
    props.deviceName = "Virtio-GPU Venus (llvmpipe)"
    props.deviceType = .cpu
    props.vendorID = 0x10005
    host.expect({ $0.vkGetPhysicalDeviceProperties(commandFlags: .generateReply, physicalDevice: pds[0]) },
                reply: { $0.vkGetPhysicalDevicePropertiesReply(VkGetPhysicalDevicePropertiesReply(pProperties: props)) })
    var mem = VkPhysicalDeviceMemoryProperties()
    mem.memoryTypeCount = 2
    mem.memoryTypes = [VkMemoryType(propertyFlags: [.deviceLocal], heapIndex: 0),
                       VkMemoryType(propertyFlags: [.hostVisible, .hostCoherent], heapIndex: 0)]
    while mem.memoryTypes.count < 32 { mem.memoryTypes.append(VkMemoryType()) }
    mem.memoryHeapCount = 1
    mem.memoryHeaps = [VkMemoryHeap(size: 1 << 30, flags: [.deviceLocal])]
    while mem.memoryHeaps.count < 16 { mem.memoryHeaps.append(VkMemoryHeap()) }
    host.expect({ $0.vkGetPhysicalDeviceMemoryProperties(commandFlags: .generateReply, physicalDevice: pds[0]) },
                reply: { $0.vkGetPhysicalDeviceMemoryPropertiesReply(VkGetPhysicalDeviceMemoryPropertiesReply(pMemoryProperties: mem)) })
    host.expect({ $0.vkGetPhysicalDeviceQueueFamilyProperties(commandFlags: .generateReply, physicalDevice: pds[0],
                                                              pQueueFamilyPropertyCount: 0) },
                reply: { $0.vkGetPhysicalDeviceQueueFamilyPropertiesReply(
                    VkGetPhysicalDeviceQueueFamilyPropertiesReply(pQueueFamilyPropertyCount: 1)) })
    let qf = VkQueueFamilyProperties(queueFlags: [.graphics, .compute, .transfer], queueCount: 1, timestampValidBits: 64,
                                     minImageTransferGranularity: VkExtent3D(width: 1, height: 1, depth: 1))
    host.expect({ $0.vkGetPhysicalDeviceQueueFamilyProperties(commandFlags: .generateReply, physicalDevice: pds[0],
                                                              pQueueFamilyPropertyCount: 1,
                                                              pQueueFamilyProperties: [VkQueueFamilyProperties()]) },
                reply: { $0.vkGetPhysicalDeviceQueueFamilyPropertiesReply(
                    VkGetPhysicalDeviceQueueFamilyPropertiesReply(pQueueFamilyPropertyCount: 1, pQueueFamilyProperties: [qf])) })
    let chain: [VkPhysicalDeviceProperties2Next] = [.physicalDeviceDriverProperties(VkPhysicalDeviceDriverProperties())]
    let filled = VkPhysicalDeviceProperties2(pNext: [
        .physicalDeviceDriverProperties(VkPhysicalDeviceDriverProperties(driverName: "venus"))], properties: props)
    host.expect({ $0.vkGetPhysicalDeviceProperties2(commandFlags: .generateReply, physicalDevice: pds[1],
                                                    pProperties: VkPhysicalDeviceProperties2(pNext: chain)) },
                reply: { $0.vkGetPhysicalDeviceProperties2Reply(VkGetPhysicalDeviceProperties2Reply(pProperties: filled)) })
    host.expect({ $0.vkDestroyInstance(instance: VkInstance(2)) })

    do throws(VenusError) {
        let v = try ctx.enumerateInstanceVersion()
        t.equal(Int(v), 0x40_3000 | 307, "instance version")
        let inst = try ctx.createInstance(applicationName: "vkinfo")
        t.equal(inst, VkInstance(2), "instance id")
        t.equal(venusErr { () throws(VenusError) in try ctx.createInstance() }, .invalidArgument, "one instance per context")
        let got = try ctx.enumeratePhysicalDevices()
        t.equal(got, pds, "physical device ids")
        let again = try ctx.enumeratePhysicalDevices()
        t.equal(again, pds, "physical device ids are stable (no second host call)")
        let p = try ctx.physicalDeviceProperties(got[0])
        t.equal(p.deviceName, "Virtio-GPU Venus (llvmpipe)", "device name")
        t.equal(p.deviceType, .cpu, "device type")
        let m = try ctx.physicalDeviceMemoryProperties(got[0])
        t.equal(m.memoryTypes.count, 2, "memory types cut to count")
        t.equal(m.memoryHeaps.count, 1, "memory heaps cut to count")
        t.check(m.memoryTypes[1].propertyFlags.contains(.hostVisible), "host-visible type")
        let q = try ctx.physicalDeviceQueueFamilyProperties(got[0])
        t.equal(q, [qf], "queue families")
        let p2 = try ctx.physicalDeviceProperties2(got[1], chain: chain)
        var driver = ""
        for n in p2.pNext { if case .physicalDeviceDriverProperties(let d) = n { driver = d.driverName } }
        t.equal(driver, "venus", "properties2 chain")
        try ctx.destroyInstance()
        try ctx.waitIdle()
    } catch {
        t.check(false, "vkinfo flow", "\(error) host: \(host.fatalWhy)")
    }
    t.check(host.allExpectsConsumed, "every scripted command ran", "\(host.expectIndex)/\(host.expects.count)")
    t.check(!host.fatal, "host happy", host.fatalWhy)
    t.equal(host.submits.count, 1, "nothing but vkCreateRingMESA by SUBMIT_3D (host never idle)")
    ctx.destroy()
    t.equal(host.openBlobs, 0, "blobs closed")

    // A Vulkan error is a VkResult, not a lost device.
    let h2 = VenusFakeHost()
    guard let c2 = venusTestOpen(t, h2, venusTestConfig(), "open 2") else { return }
    h2.expect({ $0.vkEnumerateInstanceVersion(commandFlags: .generateReply) },
              reply: { $0.vkEnumerateInstanceVersionReply(VkEnumerateInstanceVersionReply(result: .errorOutOfHostMemory)) })
    t.equal(venusErr { () throws(VenusError) in try c2.enumerateInstanceVersion() }, .vkResult(-1), "VkResult error")
    t.check(c2.lostReason == nil, "VkResult error keeps the context")
    t.equal(venusErr { () throws(VenusError) in try c2.enumeratePhysicalDevices() }, .invalidArgument,
            "physical devices need an instance")
    // A call without generateReply is refused before anything is written.
    let before = c2.ringSeqno
    t.equal(venusErr { () throws(VenusError) in
        try c2.call({ $0.vkEnumerateInstanceVersion() }, decode: { (d: inout VenusDecoder) throws(VenusError) in
            _ = try d.vkEnumerateInstanceVersionReply() })
    }, .invalidArgument, "call needs generateReply")
    // An encoder error is thrown as it is.
    t.equal(venusErr { () throws(VenusError) in
        try c2.send { $0.vkEnumeratePhysicalDevices(instance: VkInstance(2), pPhysicalDeviceCount: 3,
                                                    pPhysicalDevices: [VkPhysicalDevice(1)]) }
    }, .invalidArgument, "encoder error")
    t.equal(Int(c2.ringSeqno), Int(before), "refused batches write nothing")
    t.check(c2.lostReason == nil, "bad arguments keep the context")
    t.equal(venusErr { () throws(VenusError) in
        try c2.call(replySize: 1 << 30, { $0.vkEnumerateInstanceVersion(commandFlags: .generateReply) },
                    decode: { (d: inout VenusDecoder) throws(VenusError) in _ = try d.vkEnumerateInstanceVersionReply() })
    }, .invalidArgument, "reply size over the limit")
    c2.destroy()
}

/// A vkCmdPushConstants of n bytes (an async command of chosen size).
func venusTestPush(_ e: inout VenusEncoder, _ i: Int, _ n: Int) {
    var v: [UInt8] = []
    for k in 0..<n { v.append(UInt8(truncatingIfNeeded: i &* 31 &+ k)) }
    e.vkCmdPushConstants(commandBuffer: VkCommandBuffer(UInt64(1000 + i)), layout: VkPipelineLayout(5),
                         stageFlags: [.compute], offset: 0, size: UInt32(n), pValues: v)
}

func venusRingFlowTests(_ t: Tests) {
    t.section("runtime: wrap-around")
    let host = VenusFakeHost()
    guard let ctx = venusTestOpen(t, host, venusTestConfig(ring: 4096), "open") else { return }
    var total = 0
    for i in 0..<400 {
        let n = 4 + (i * 37) % 180
        host.expect({ venusTestPush(&$0, i, n) })
        total += 48 + ((n + 3) & ~3)
    }
    do throws(VenusError) {
        for i in 0..<400 {
            let n = 4 + (i * 37) % 180
            try ctx.send { venusTestPush(&$0, i, n) }
        }
        try ctx.waitIdle()
    } catch {
        t.check(false, "wrap-around sends", "\(error) host: \(host.fatalWhy)")
    }
    t.check(total > 10 * 4096, "sent many ring sizes", "\(total)")
    t.check(host.allExpectsConsumed, "every command arrived intact and in order", "\(host.expectIndex) \(host.fatalWhy)")
    t.check(host.wrappedCommands > 0, "some commands straddled the wrap", "\(host.wrappedCommands)")
    t.check(host.maxPending <= 4096, "never more than a ring in flight")
    t.check(Int(ctx.ringSeqno) > 4096 * 10, "seqno ran past many wraps")
    // A call after wrapping still gets its reply.
    host.expect({ $0.vkEnumerateInstanceVersion(commandFlags: .generateReply) },
                reply: { $0.vkEnumerateInstanceVersionReply(VkEnumerateInstanceVersionReply(result: .success, pApiVersion: 77)) })
    t.equal((try? ctx.enumerateInstanceVersion()) ?? 0, 77, "call after wrap")
    ctx.destroy()

    t.section("runtime: 32-bit seqno wrap")
    // Positions are free-running uint32s; check the window math across 2^32.
    let top: UInt32 = 0xffff_ff00
    var ok = true
    for cur in [top, top &+ 0x80, top &+ 0x100, top &+ 0x1000, 0, 4096] as [UInt32] {
        ok = ok && venusRingInFlight(cur: cur, head: cur, bufferSize: 4096) == 0
        ok = ok && venusRingInFlight(cur: cur, head: cur &- 4096, bufferSize: 4096) == 4096
        ok = ok && venusRingInFlight(cur: cur, head: cur &- 4097, bufferSize: 4096) == nil
        ok = ok && venusRingInFlight(cur: cur, head: cur &+ 4, bufferSize: 4096) == nil
        ok = ok && venusRingReached(cur &- 100, head: cur &- 50, cur: cur)
        ok = ok && venusRingReached(cur &- 50, head: cur &- 50, cur: cur)
        ok = ok && !venusRingReached(cur &- 10, head: cur &- 50, cur: cur)
        ok = ok && venusRingReached(cur, head: cur, cur: cur)
        ok = ok && !venusRingReached(cur, head: cur &- 1, cur: cur)
    }
    t.check(ok, "seqno comparisons across 2^32")

    t.section("runtime: backpressure")
    let bp = VenusFakeHost()
    guard let c3 = venusTestOpen(t, bp, venusTestConfig(ring: 4096), "open bp") else { return }
    bp.step()
    bp.pauseRelaxes = 20
    bp.bytesPerStep = 600
    for i in 0..<60 { bp.expect({ venusTestPush(&$0, i, 128) }) }
    do throws(VenusError) {
        for i in 0..<60 { try c3.send { venusTestPush(&$0, i, 128) } }
        try c3.waitIdle()
    } catch {
        t.check(false, "backpressure", "\(error) host: \(bp.fatalWhy)")
    }
    t.check(bp.relaxCount >= 20, "the runtime waited for ring space", "\(bp.relaxCount)")
    t.check(bp.allExpectsConsumed, "backpressure: every command ran")
    t.check(c3.lostReason == nil, "backpressure is not a loss")
    c3.destroy()

    t.section("runtime: idle notify")
    let ih = VenusFakeHost()
    var events: [VenusTraceEvent] = []
    guard let c4 = venusTestOpen(t, ih, venusTestConfig(), "open idle") else { return }
    c4.trace = { events.append($0) }
    ih.goIdle = true
    ih.step()                      // runs the set-reply command
    ih.step()                      // nothing left: IDLE, asleep
    t.check(ih.asleep, "host ring thread asleep")
    ih.expect({ venusTestPush(&$0, 1, 8) })
    ih.expect({ venusTestPush(&$0, 2, 8) })
    do throws(VenusError) {
        try c4.send { venusTestPush(&$0, 1, 8) }
        t.equal(ih.notifies, 1, "idle ring: one vkNotifyRingMESA")
        try c4.send { venusTestPush(&$0, 2, 8) }
        t.equal(ih.notifies, 1, "awake ring: no notify")
        try c4.waitIdle()
    } catch {
        t.check(false, "idle notify", "\(error)")
    }
    t.check(ih.allExpectsConsumed, "commands after the notify ran")
    t.check(events.contains { $0.kind == .submit && $0.commandType == VkCommandTypeEXT.vkNotifyRingMESA.rawValue },
            "trace shows the notify")
    // Asleep again, and notify submits fail: the context is lost.
    ih.step()
    t.check(ih.asleep, "asleep again")
    ih.failSubmit = true
    ih.expect({ venusTestPush(&$0, 3, 8) })
    t.equal(venusErr { () throws(VenusError) in try c4.send { venusTestPush(&$0, 3, 8) } },
            .deviceLost(.transport(-5)), "failed notify loses the context")
    t.check(events.last?.kind == .lost, "trace shows the loss")
    c4.destroy()
    t.equal(ih.ringsDestroyed, 0, "a lost context doesn't touch the ring again")
    t.equal(ih.openBlobs, 0, "lost context still closes its blobs")
}

func venusLostTests(_ t: Tests) {
    t.section("runtime: timeouts")
    let host = VenusFakeHost()
    guard let ctx = venusTestOpen(t, host, venusTestConfig(), "open") else { return }
    host.stalled = true
    host.expect({ $0.vkEnumerateInstanceVersion(commandFlags: .generateReply) },
                reply: { $0.vkEnumerateInstanceVersionReply(VkEnumerateInstanceVersionReply(result: .success, pApiVersion: 1)) })
    t.equal(venusErr { () throws(VenusError) in try ctx.enumerateInstanceVersion() }, .deviceLost(.timeout), "stalled host times out")
    t.check(host.relaxCount >= 50 && host.relaxCount <= 60, "timeout after ~50 ms of the fake clock", "\(host.relaxCount)")
    let relaxes = host.relaxCount
    host.stalled = false
    t.equal(venusErr { () throws(VenusError) in try ctx.enumerateInstanceVersion() }, .deviceLost(.timeout), "lost is sticky")
    t.equal(venusErr { () throws(VenusError) in try ctx.send { venusTestPush(&$0, 0, 4) } }, .deviceLost(.timeout), "send after loss")
    t.equal(host.relaxCount, relaxes, "a lost context doesn't poll")
    t.equal(ctx.lostReason, .timeout, "lostReason")
    ctx.destroy()
    t.equal(host.openBlobs, 0, "lost context closes")

    // Ring space never frees up: backpressure times out.
    let full = VenusFakeHost()
    guard let c1 = venusTestOpen(t, full, venusTestConfig(ring: 4096), "open full") else { return }
    full.stalled = true
    var err: VenusError? = nil
    for i in 0..<100 {
        if let e = venusErr({ () throws(VenusError) in try c1.send { venusTestPush(&$0, i, 128) } }) { err = e; break }
    }
    t.equal(err, .deviceLost(.timeout), "full ring times out")
    c1.destroy()

    t.section("runtime: fatal status")
    let fh = VenusFakeHost()
    guard let c2 = venusTestOpen(t, fh, venusTestConfig(), "open fatal") else { return }
    // The host doesn't expect this command: a CS error, FATAL.
    t.equal(venusErr { () throws(VenusError) in try c2.enumerateInstanceVersion() }, .deviceLost(.ringFatal),
            "unexpected command: ring fatal")
    t.check(fh.fatal, "host set FATAL", fh.fatalWhy)
    c2.destroy()
    // FATAL already set when publishing.
    let fh2 = VenusFakeHost()
    guard let c3 = venusTestOpen(t, fh2, venusTestConfig(), "open fatal 2") else { return }
    fh2.setFatal("test")
    t.equal(venusErr { () throws(VenusError) in try c3.send { venusTestPush(&$0, 0, 4) } }, .deviceLost(.ringFatal),
            "fatal seen right after publishing")
    c3.destroy()

    t.section("runtime: bad head")
    let bh = VenusFakeHost()
    guard let c4 = venusTestOpen(t, bh, venusTestConfig(), "open bad head") else { return }
    bh.badHead = 0x8000_0000
    bh.expect({ venusTestPush(&$0, 0, 4) })
    t.equal(venusErr { () throws(VenusError) in
        try c4.send { venusTestPush(&$0, 0, 4) }
        try c4.waitIdle()
    }, .deviceLost(.badRingHead), "head beyond the tail")
    c4.destroy()

    t.section("runtime: malformed replies")
    let versionCmd = venusTestBytes { $0.vkEnumerateInstanceVersion(commandFlags: .generateReply) }
    let cases: [(String, [UInt8])] = [
        ("stale bytes", []),
        ("wrong command", venusTestBytes { $0.vkCreateInstanceReply(VkCreateInstanceReply(result: .success)) }),
    ]
    for (name, reply) in cases {
        let h = VenusFakeHost()
        guard let c = venusTestOpen(t, h, venusTestConfig(), "open \(name)") else { continue }
        h.expectRaw(versionCmd, reply: reply)
        let e = venusErr { () throws(VenusError) in try c.enumerateInstanceVersion() }
        t.equal(e, .deviceLost(.malformedReply), "malformed reply: \(name)")
        t.equal(venusErr { () throws(VenusError) in try c.waitIdle() }, .deviceLost(.malformedReply), "dead after \(name)")
        c.destroy()
        t.equal(h.openBlobs, 0, "closed after \(name)")
    }
    // A reply longer than the caller's replySize is truncated.
    let ht = VenusFakeHost()
    if let c = venusTestOpen(t, ht, venusTestConfig(), "open truncated") {
        ht.expectRaw(versionCmd, reply: venusTestBytes {
            $0.vkEnumerateInstanceVersionReply(VkEnumerateInstanceVersionReply(result: .success, pApiVersion: 5)) })
        t.equal(venusErr { () throws(VenusError) in
            try c.call(replySize: 12, { $0.vkEnumerateInstanceVersion(commandFlags: .generateReply) },
                       decode: { (d: inout VenusDecoder) throws(VenusError) in _ = try d.vkEnumerateInstanceVersionReply() })
        }, .deviceLost(.malformedReply), "truncated reply")
        c.destroy()
    }
    // An array count over the decoder's limits.
    let ha = VenusFakeHost()
    if let c = venusTestOpen(t, ha, venusTestConfig(), "open huge array") {
        ha.expect({ $0.vkGetPhysicalDeviceQueueFamilyProperties(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3),
                                                                pQueueFamilyPropertyCount: 0) },
                  reply: { $0.i32(7); $0.u64(1); $0.u32(5); $0.u64(1 << 40) })
        t.equal(venusErr { () throws(VenusError) in try c.physicalDeviceQueueFamilyProperties(VkPhysicalDevice(3)) },
                .deviceLost(.malformedReply), "huge array count")
        c.destroy()
    }
    // A reply that decodes but lacks the out value is malformed too.
    let h5 = VenusFakeHost()
    if let c = venusTestOpen(t, h5, venusTestConfig(), "open no value") {
        h5.expect({ $0.vkEnumerateInstanceVersion(commandFlags: .generateReply) },
                  reply: { $0.vkEnumerateInstanceVersionReply(VkEnumerateInstanceVersionReply(result: .success)) })
        t.equal(venusErr { () throws(VenusError) in try c.enumerateInstanceVersion() }, .deviceLost(.malformedReply),
                "missing out value")
        c.destroy()
    }
    // More physical devices than asked for.
    let h6 = VenusFakeHost()
    if let c = venusTestOpen(t, h6, venusTestConfig(), "open pd") {
        let info = VkInstanceCreateInfo(pApplicationInfo: VkApplicationInfo(pApplicationName: "wiffer", pEngineName: "wiffer",
                                                                            apiVersion: venusVulkan1_3))
        h6.expect({ $0.vkCreateInstance(commandFlags: .generateReply, pCreateInfo: info, pInstance: VkInstance(2)) },
                  reply: { $0.vkCreateInstanceReply(VkCreateInstanceReply(result: .success, pInstance: VkInstance(2))) })
        h6.expect({ $0.vkEnumeratePhysicalDevices(commandFlags: .generateReply, instance: VkInstance(2), pPhysicalDeviceCount: 0) },
                  reply: { $0.vkEnumeratePhysicalDevicesReply(VkEnumeratePhysicalDevicesReply(result: .success, pPhysicalDeviceCount: 1)) })
        h6.expect({ $0.vkEnumeratePhysicalDevices(commandFlags: .generateReply, instance: VkInstance(2),
                                                  pPhysicalDeviceCount: 1, pPhysicalDevices: [VkPhysicalDevice(3)]) },
                  reply: { $0.vkEnumeratePhysicalDevicesReply(VkEnumeratePhysicalDevicesReply(
                      result: .success, pPhysicalDeviceCount: 5, pPhysicalDevices: [VkPhysicalDevice(3)])) })
        _ = try? c.createInstance()
        t.equal(venusErr { () throws(VenusError) in try c.enumeratePhysicalDevices() }, .deviceLost(.malformedReply),
                "count larger than asked")
        c.destroy()
    }
}

func venusIndirectAndReplyGrowthTests(_ t: Tests) {
    t.section("runtime: large commands")
    let host = VenusFakeHost()
    var events: [VenusTraceEvent] = []
    guard let ctx = venusTestOpen(t, host, venusTestConfig(ring: 4096), "open") else { return }
    ctx.trace = { events.append($0) }
    func shader(_ words: Int, _ seed: UInt32) -> VkShaderModuleCreateInfo {
        var code: [UInt32] = []
        for i in 0..<words { code.append(UInt32(truncatingIfNeeded: i) &* 2654435761 &+ seed) }
        return VkShaderModuleCreateInfo(codeSize: UInt64(words * 4), pCode: code)
    }
    let small = shader(3000, 1)          // 12 KB: past the 1 KiB direct limit and the 4 KiB ring
    let big = shader(40_000, 2)          // 160 KB: grows the 64 KiB upload blob
    host.expect({ $0.vkCreateShaderModule(commandFlags: .generateReply, device: VkDevice(9), pCreateInfo: small,
                                          pShaderModule: VkShaderModule(50)) },
                reply: { $0.vkCreateShaderModuleReply(VkCreateShaderModuleReply(result: .success, pShaderModule: VkShaderModule(50))) })
    host.expect({ $0.vkCreateShaderModule(device: VkDevice(9), pCreateInfo: small, pShaderModule: VkShaderModule(51)) })
    host.expect({ $0.vkCreateShaderModule(device: VkDevice(9), pCreateInfo: big, pShaderModule: VkShaderModule(52)) })
    host.expect({ venusTestPush(&$0, 0, 16) })
    do throws(VenusError) {
        let r = try ctx.call({ $0.vkCreateShaderModule(commandFlags: .generateReply, device: VkDevice(9), pCreateInfo: small,
                                                       pShaderModule: VkShaderModule(50)) },
                             decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreateShaderModuleReply in
                                 try d.vkCreateShaderModuleReply() })
        t.equal(r.pShaderModule, VkShaderModule(50), "indirect call reply")
        try ctx.send { $0.vkCreateShaderModule(device: VkDevice(9), pCreateInfo: small, pShaderModule: VkShaderModule(51)) }
        let blobsBefore = host.blobsCreated
        try ctx.send { $0.vkCreateShaderModule(device: VkDevice(9), pCreateInfo: big, pShaderModule: VkShaderModule(52)) }
        t.equal(host.blobsCreated, blobsBefore + 1, "upload blob grew")
        try ctx.send { venusTestPush(&$0, 0, 16) }
        try ctx.waitIdle()
    } catch {
        t.check(false, "large commands", "\(error) host: \(host.fatalWhy)")
    }
    t.check(host.allExpectsConsumed, "large commands arrived intact", host.fatalWhy)
    t.equal(host.indirectStreams, 3, "three vkExecuteCommandStreamsMESA")
    t.check(!host.fatal, "old upload blob closed only after the host was done", host.fatalWhy)
    t.equal(events.filter { $0.kind == .indirect }.count, 3, "trace: indirect batches")
    t.equal(host.openBlobs, 3, "ring, reply and one upload blob")
    ctx.destroy()
    t.equal(host.openBlobs, 0, "upload blob closed")

    t.section("runtime: reply growth")
    let rh = VenusFakeHost()
    guard let c2 = venusTestOpen(t, rh, venusTestConfig(), "open reply") else { return }
    var props = VkPhysicalDeviceProperties()
    props.deviceName = "big reply"
    let qfs = [VkQueueFamilyProperties](repeating: VkQueueFamilyProperties(queueFlags: [.compute], queueCount: 2), count: 300)
    let template = [VkQueueFamilyProperties](repeating: VkQueueFamilyProperties(), count: 300)
    let need = VenusEncoder.measure { $0.vkGetPhysicalDeviceQueueFamilyPropertiesReply(
        VkGetPhysicalDeviceQueueFamilyPropertiesReply(pQueueFamilyPropertyCount: 300, pQueueFamilyProperties: qfs)) }
    t.check(need > 4096, "reply larger than the reply buffer", "\(need)")
    rh.expect({ $0.vkGetPhysicalDeviceQueueFamilyProperties(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3),
                                                            pQueueFamilyPropertyCount: 300, pQueueFamilyProperties: template) },
              reply: { $0.vkGetPhysicalDeviceQueueFamilyPropertiesReply(
                  VkGetPhysicalDeviceQueueFamilyPropertiesReply(pQueueFamilyPropertyCount: 300, pQueueFamilyProperties: qfs)) })
    rh.expect({ $0.vkGetPhysicalDeviceProperties(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3)) },
              reply: { $0.vkGetPhysicalDevicePropertiesReply(VkGetPhysicalDevicePropertiesReply(pProperties: props)) })
    do throws(VenusError) {
        let r = try c2.call(replySize: need, { $0.vkGetPhysicalDeviceQueueFamilyProperties(
            commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3),
            pQueueFamilyPropertyCount: 300, pQueueFamilyProperties: template) },
                            decode: { (d: inout VenusDecoder) throws(VenusError) -> VkGetPhysicalDeviceQueueFamilyPropertiesReply in
                                try d.vkGetPhysicalDeviceQueueFamilyPropertiesReply() })
        t.equal(r.pQueueFamilyProperties.count, 300, "big reply decoded")
        t.equal(rh.replyStreamsSet, 2, "reply stream moved to a bigger blob")
        t.equal(rh.openBlobs, 2, "old reply blob closed")
        t.check(rh.replySize >= need, "new reply stream size")
        let p = try c2.physicalDeviceProperties(VkPhysicalDevice(3))
        t.equal(p.deviceName, "big reply", "later calls use the new stream")
    } catch {
        t.check(false, "reply growth", "\(error) host: \(rh.fatalWhy)")
    }
    t.check(!rh.fatal, "no fatal from the switch", rh.fatalWhy)
    c2.destroy()
}

func venusRuntimeFuzz(_ t: Tests) {
    t.section("runtime: fuzz")
    // Random reply bytes for each helper never trap: each either decodes
    // or loses the context.
    var rng = TestRandom(seed: 0x76_6b36)
    var lost = 0
    for i in 0..<300 {
        let h = VenusFakeHost()
        guard let c = venusTestOpen(t, h, venusTestConfig(), "fuzz open") else { return }
        var reply: [UInt8] = []
        for _ in 0..<rng.below(300) { reply.append(UInt8(truncatingIfNeeded: rng.next())) }
        let types: [Int32] = [137, 8, 6, 7]
        let ty = types[i % 4]
        if reply.count >= 4 && rng.below(2) == 0 {
            reply[0] = UInt8(truncatingIfNeeded: ty); reply[1] = 0; reply[2] = 0; reply[3] = 0
        }
        switch i % 4 {
        case 0:
            h.expect({ $0.vkEnumerateInstanceVersion(commandFlags: .generateReply) }, reply: { $0.padded(reply) })
            if venusErr({ () throws(VenusError) in try c.enumerateInstanceVersion() }) != nil { lost += 1 }
        case 1:
            h.expect({ $0.vkGetPhysicalDeviceMemoryProperties(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3)) },
                     reply: { $0.padded(reply) })
            if venusErr({ () throws(VenusError) in try c.physicalDeviceMemoryProperties(VkPhysicalDevice(3)) }) != nil { lost += 1 }
        case 2:
            h.expect({ $0.vkGetPhysicalDeviceProperties(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3)) },
                     reply: { $0.padded(reply) })
            if venusErr({ () throws(VenusError) in try c.physicalDeviceProperties(VkPhysicalDevice(3)) }) != nil { lost += 1 }
        default:
            h.expect({ $0.vkGetPhysicalDeviceQueueFamilyProperties(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3),
                                                                   pQueueFamilyPropertyCount: 0) },
                     reply: { $0.padded(reply) })
            if venusErr({ () throws(VenusError) in try c.physicalDeviceQueueFamilyProperties(VkPhysicalDevice(3)) }) != nil { lost += 1 }
        }
        c.destroy()
        if h.openBlobs != 0 { t.check(false, "fuzz leaked blobs"); break }
    }
    t.check(lost > 250, "random replies are rejected, never trap", "\(lost)")

    // A hostile host scribbling on head/status/tail never traps the runtime.
    for i in 0..<200 {
        let h = VenusFakeHost()
        guard let c = venusTestOpen(t, h, venusTestConfig(), "scribble open"), let rb = h.ringBlob else { return }
        venusAtomicStore32(rb.base, UInt32(truncatingIfNeeded: rng.next()))
        if i % 2 == 0 { venusAtomicStore32(rb.base + 128, UInt32(truncatingIfNeeded: rng.next())) }
        h.stalled = true
        _ = venusErr { () throws(VenusError) in try c.send { venusTestPush(&$0, i, 4) } }
        _ = venusErr { () throws(VenusError) in try c.waitIdle() }
        t.check(c.lostReason != nil, "scribbled ring is lost")
        c.destroy()
    }
}

/// The runtime example in SDK.md section 7 (kept compiling and running here).
func venusSDKRuntimeExample(_ t: Tests) {
    t.section("runtime: sdk example")
    let gpu = VenusFakeHost()
    let dev = VkDevice(90), old = VkFence(91)
    var mem = VkPhysicalDeviceMemoryProperties()
    mem.memoryTypes = [VkMemoryType](repeating: VkMemoryType(), count: 32)
    mem.memoryHeaps = [VkMemoryHeap](repeating: VkMemoryHeap(), count: 16)
    gpu.expect({ $0.vkEnumerateInstanceVersion(commandFlags: .generateReply) },
               reply: { $0.vkEnumerateInstanceVersionReply(VkEnumerateInstanceVersionReply(result: .success, pApiVersion: venusVulkan1_3)) })
    gpu.expect({ $0.vkCreateInstance(commandFlags: .generateReply, pCreateInfo: VkInstanceCreateInfo(
        pApplicationInfo: VkApplicationInfo(pApplicationName: "vkinfo", pEngineName: "wiffer", apiVersion: venusVulkan1_3)),
        pInstance: VkInstance(2)) }, reply: { $0.vkCreateInstanceReply(VkCreateInstanceReply(result: .success)) })
    gpu.expect({ $0.vkEnumeratePhysicalDevices(commandFlags: .generateReply, instance: VkInstance(2), pPhysicalDeviceCount: 0) },
               reply: { $0.vkEnumeratePhysicalDevicesReply(VkEnumeratePhysicalDevicesReply(result: .success, pPhysicalDeviceCount: 1)) })
    gpu.expect({ $0.vkEnumeratePhysicalDevices(commandFlags: .generateReply, instance: VkInstance(2), pPhysicalDeviceCount: 1,
                                               pPhysicalDevices: [VkPhysicalDevice(3)]) },
               reply: { $0.vkEnumeratePhysicalDevicesReply(VkEnumeratePhysicalDevicesReply(
                   result: .success, pPhysicalDeviceCount: 1, pPhysicalDevices: [VkPhysicalDevice(3)])) })
    gpu.expect({ $0.vkGetPhysicalDeviceProperties(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3)) },
               reply: { $0.vkGetPhysicalDevicePropertiesReply(VkGetPhysicalDevicePropertiesReply(pProperties: VkPhysicalDeviceProperties())) })
    gpu.expect({ $0.vkGetPhysicalDeviceMemoryProperties(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3)) },
               reply: { $0.vkGetPhysicalDeviceMemoryPropertiesReply(VkGetPhysicalDeviceMemoryPropertiesReply(pMemoryProperties: mem)) })
    gpu.expect({ $0.vkGetPhysicalDeviceQueueFamilyProperties(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3),
                                                             pQueueFamilyPropertyCount: 0) },
               reply: { $0.vkGetPhysicalDeviceQueueFamilyPropertiesReply(VkGetPhysicalDeviceQueueFamilyPropertiesReply(pQueueFamilyPropertyCount: 0)) })
    let chain: [VkPhysicalDeviceProperties2Next] = [.physicalDeviceDriverProperties(VkPhysicalDeviceDriverProperties())]
    gpu.expect({ $0.vkGetPhysicalDeviceProperties2(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3),
                                                   pProperties: VkPhysicalDeviceProperties2(pNext: chain)) },
               reply: { $0.vkGetPhysicalDeviceProperties2Reply(VkGetPhysicalDeviceProperties2Reply(pProperties: VkPhysicalDeviceProperties2(pNext: chain))) })
    gpu.expect({ $0.vkDestroyFence(device: dev, fence: old) })
    gpu.expect({ $0.vkCreateFence(commandFlags: .generateReply, device: dev, pCreateInfo: VkFenceCreateInfo(), pFence: VkFence(4)) },
               reply: { $0.vkCreateFenceReply(VkCreateFenceReply(result: .success, pFence: VkFence(4))) })
    var lines = 0
    do throws(VenusError) {
        let ctx = try VenusContext.open(transport: gpu)     // throws VenusError
        ctx.trace = { _ in lines += 1 }
        let version = try ctx.enumerateInstanceVersion()
        let instance = try ctx.createInstance(applicationName: "vkinfo")
        for pd in try ctx.enumeratePhysicalDevices() {
            let p = try ctx.physicalDeviceProperties(pd)
            let mem = try ctx.physicalDeviceMemoryProperties(pd)
            let queues = try ctx.physicalDeviceQueueFamilyProperties(pd)
            let p2 = try ctx.physicalDeviceProperties2(pd, chain: [
                .physicalDeviceDriverProperties(VkPhysicalDeviceDriverProperties())])
            _ = (p, mem, queues, p2)
        }
        let fence = VkFence(ctx.allocateID())
        try ctx.send { $0.vkDestroyFence(device: dev, fence: old) }
        let r = try ctx.call({ $0.vkCreateFence(commandFlags: .generateReply, device: dev,
                                                pCreateInfo: VkFenceCreateInfo(), pFence: fence) },
                             decode: { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateFenceReply() })
        try ctx.waitIdle()
        ctx.destroy()
        t.equal(Int(version), Int(venusVulkan1_3), "example version")
        t.equal(instance, VkInstance(2), "example instance")
        t.equal(r.pFence, VkFence(4), "example fence")
    } catch {
        t.check(false, "sdk runtime example", "\(error) \(gpu.fatalWhy)")
    }
    t.check(gpu.allExpectsConsumed, "example ran every command")
    t.check(lines > 10, "example traced")
    t.equal(gpu.openBlobs, 0, "example cleaned up")
}
