// Host tests for lib/vk (VK7) against lib/venus's scripted fake host
// (lib/venus/tests/venus_fake_host.swift, through lib/vk/TESTSRCS).
//
// The fake host matches every Vulkan command byte for byte against a
// script built with the generated encoders, so these tests pin down what
// lib/vk puts on the wire: object ids, create infos, the recorded command
// streams, the Venus-specific memory and fence paths. Pure helpers (memory
// type selection, error mapping) are tested directly.

func libTests(_ t: Tests) {
    vkUnitTests(t)
    vkBringUpTests(t)
    vkMemoryTests(t)
    vkCommandTests(t)
    vkSubmitTests(t)
    vkPipelineTests(t)
    vkSemaphoreTests(t)
    vkErrorTests(t)
    vkLeakTests(t)
    vkPresentTests(t)
}

// MARK: - Script helpers

/// Memory properties with these types (heap 0 each), padded like the wire.
func vkTestMemory(_ types: [VkMemoryPropertyFlags]) -> VkPhysicalDeviceMemoryProperties {
    var m = VkPhysicalDeviceMemoryProperties()
    m.memoryTypeCount = UInt32(types.count)
    m.memoryTypes = types.map { VkMemoryType(propertyFlags: $0, heapIndex: 0) }
    while m.memoryTypes.count < 32 { m.memoryTypes.append(VkMemoryType()) }
    m.memoryHeapCount = 1
    m.memoryHeaps = [VkMemoryHeap(size: 1 << 30, flags: [.deviceLocal])]
    while m.memoryHeaps.count < 16 { m.memoryHeaps.append(VkMemoryHeap()) }
    return m
}

/// The RTX 5090's types as Venus showed them (VK6 as built).
let vkTestNvidiaTypes: [VkMemoryPropertyFlags] = [
    [], [.deviceLocal], [.hostVisible, .hostCoherent], [.hostVisible, .hostCoherent, .hostCached],
    [.deviceLocal, .hostVisible, .hostCoherent]]
/// lavapipe's one type.
let vkTestLavapipeTypes: [VkMemoryPropertyFlags] = [[.deviceLocal, .hostVisible, .hostCoherent, .hostCached]]

struct VKTestSpec {
    var apiVersion = vkMakeVersion(1, 3, 250)
    var types = vkTestLavapipeTypes
    var families = [VkQueueFamilyProperties(queueFlags: [.graphics, .compute, .transfer], queueCount: 1,
                                            timestampValidBits: 64,
                                            minImageTransferGranularity: VkExtent3D(width: 1, height: 1, depth: 1))]
    var timeline = true
    var sync2 = true
    var dynamicRendering = true
}

/// Script and run VKInstance.create + physicalDevices() (ids: ring 1,
/// instance 2, physical device 3).
func vkTestInstance(_ t: Tests, _ host: VenusFakeHost, _ spec: VKTestSpec = VKTestSpec())
    -> VKInstance<VenusFakeHost>? {
    let info = VkInstanceCreateInfo(pApplicationInfo: VkApplicationInfo(pApplicationName: "vktest", pEngineName: "wiffer",
                                                                        apiVersion: vkMakeVersion(1, 3)))
    host.expect({ $0.vkCreateInstance(commandFlags: .generateReply, pCreateInfo: info, pInstance: VkInstance(2)) },
                reply: { $0.vkCreateInstanceReply(VkCreateInstanceReply(result: .success, pInstance: VkInstance(2))) })
    host.expect({ $0.vkEnumeratePhysicalDevices(commandFlags: .generateReply, instance: VkInstance(2), pPhysicalDeviceCount: 0) },
                reply: { $0.vkEnumeratePhysicalDevicesReply(VkEnumeratePhysicalDevicesReply(result: .success, pPhysicalDeviceCount: 1)) })
    let pd = VkPhysicalDevice(3)
    host.expect({ $0.vkEnumeratePhysicalDevices(commandFlags: .generateReply, instance: VkInstance(2),
                                                pPhysicalDeviceCount: 1, pPhysicalDevices: [pd]) },
                reply: { $0.vkEnumeratePhysicalDevicesReply(VkEnumeratePhysicalDevicesReply(
                    result: .success, pPhysicalDeviceCount: 1, pPhysicalDevices: [pd])) })
    var props = VkPhysicalDeviceProperties()
    props.apiVersion = spec.apiVersion
    props.deviceName = "Virtio-GPU Venus (fake)"
    props.deviceType = .cpu
    host.expect({ $0.vkGetPhysicalDeviceProperties(commandFlags: .generateReply, physicalDevice: pd) },
                reply: { $0.vkGetPhysicalDevicePropertiesReply(VkGetPhysicalDevicePropertiesReply(pProperties: props)) })
    let mem = vkTestMemory(spec.types)
    host.expect({ $0.vkGetPhysicalDeviceMemoryProperties(commandFlags: .generateReply, physicalDevice: pd) },
                reply: { $0.vkGetPhysicalDeviceMemoryPropertiesReply(VkGetPhysicalDeviceMemoryPropertiesReply(pMemoryProperties: mem)) })
    let n = UInt32(spec.families.count)
    host.expect({ $0.vkGetPhysicalDeviceQueueFamilyProperties(commandFlags: .generateReply, physicalDevice: pd,
                                                              pQueueFamilyPropertyCount: 0) },
                reply: { $0.vkGetPhysicalDeviceQueueFamilyPropertiesReply(
                    VkGetPhysicalDeviceQueueFamilyPropertiesReply(pQueueFamilyPropertyCount: n)) })
    let fams = spec.families
    host.expect({ $0.vkGetPhysicalDeviceQueueFamilyProperties(commandFlags: .generateReply, physicalDevice: pd,
                                                              pQueueFamilyPropertyCount: n,
                                                              pQueueFamilyProperties: [VkQueueFamilyProperties](
                                                                repeating: VkQueueFamilyProperties(), count: fams.count)) },
                reply: { $0.vkGetPhysicalDeviceQueueFamilyPropertiesReply(
                    VkGetPhysicalDeviceQueueFamilyPropertiesReply(pQueueFamilyPropertyCount: n, pQueueFamilyProperties: fams)) })
    if spec.apiVersion >= vkMakeVersion(1, 3) {
        let template = VkPhysicalDeviceFeatures2(pNext: [
            .physicalDeviceVulkan12Features(VkPhysicalDeviceVulkan12Features()),
            .physicalDeviceVulkan13Features(VkPhysicalDeviceVulkan13Features())])
        var v12 = VkPhysicalDeviceVulkan12Features()
        v12.timelineSemaphore = spec.timeline
        var v13 = VkPhysicalDeviceVulkan13Features()
        v13.synchronization2 = spec.sync2
        v13.dynamicRendering = spec.dynamicRendering
        var core = VkPhysicalDeviceFeatures()
        core.shaderInt16 = true
        let filled = VkPhysicalDeviceFeatures2(pNext: [.physicalDeviceVulkan12Features(v12),
                                                       .physicalDeviceVulkan13Features(v13)], features: core)
        host.expect({ $0.vkGetPhysicalDeviceFeatures2(commandFlags: .generateReply, physicalDevice: pd, pFeatures: template) },
                    reply: { $0.vkGetPhysicalDeviceFeatures2Reply(VkGetPhysicalDeviceFeatures2Reply(pFeatures: filled)) })
    } else {
        host.expect({ $0.vkGetPhysicalDeviceFeatures(commandFlags: .generateReply, physicalDevice: pd) },
                    reply: { $0.vkGetPhysicalDeviceFeaturesReply(VkGetPhysicalDeviceFeaturesReply(pFeatures: VkPhysicalDeviceFeatures())) })
    }
    do throws(VKError) {
        let inst = try VKInstance.create(transport: host, applicationName: "vktest", config: venusTestConfig(ring: 16384))
        _ = try inst.physicalDevices()
        return inst
    } catch {
        t.check(false, "instance bring-up", "\(error) host: \(host.fatalWhy)")
        return nil
    }
}

/// Script and run createDevice (ids: device 4, queue 5; fence ring 1).
func vkTestDevice(_ t: Tests, _ host: VenusFakeHost, _ inst: VKInstance<VenusFakeHost>,
                  timeline: Bool = true) -> VKDevice<VenusFakeHost>? {
    var v12 = VkPhysicalDeviceVulkan12Features()
    v12.timelineSemaphore = timeline
    var v13 = VkPhysicalDeviceVulkan13Features()
    v13.synchronization2 = true
    v13.dynamicRendering = true
    let info = VkDeviceCreateInfo(
        pNext: [.physicalDeviceVulkan12Features(v12), .physicalDeviceVulkan13Features(v13)],
        queueCreateInfoCount: 1,
        pQueueCreateInfos: [VkDeviceQueueCreateInfo(queueFamilyIndex: 0, queueCount: 1, pQueuePriorities: [1.0])])
    host.expect({ $0.vkCreateDevice(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(3), pCreateInfo: info,
                                    pDevice: VkDevice(4)) },
                reply: { $0.vkCreateDeviceReply(VkCreateDeviceReply(result: .success, pDevice: VkDevice(4))) })
    host.expect({ $0.vkGetDeviceQueue2(device: VkDevice(4), pQueueInfo: VkDeviceQueueInfo2(
        pNext: [.deviceQueueTimelineInfoMESA(VkDeviceQueueTimelineInfoMESA(ringIdx: 1))], queueFamilyIndex: 0, queueIndex: 0),
        pQueue: VkQueue(5)) })
    host.boundFenceRings = [1]
    do throws(VKError) {
        guard let pd = try inst.physicalDevices().first else { t.check(false, "a physical device"); return nil }
        return try pd.createDevice()
    } catch {
        t.check(false, "device bring-up", "\(error) host: \(host.fatalWhy)")
        return nil
    }
}

/// Script device destroy (queue idle by kernel fence, vkDestroyDevice) and
/// instance destroy (vkDestroyInstance), then run both.
func vkTestTeardown(_ t: Tests, _ host: VenusFakeHost, _ inst: VKInstance<VenusFakeHost>,
                    _ dev: VKDevice<VenusFakeHost>?, _ label: String) {
    if dev != nil { host.expect({ $0.vkDestroyDevice(device: VkDevice(4)) }) }
    host.expect({ $0.vkDestroyInstance(instance: VkInstance(2)) })
    if let d = dev { t.equal(d.destroy().count, 0, "\(label): no leaks") }
    inst.destroy()
    t.check(host.allExpectsConsumed, "\(label): every scripted command ran", "\(host.expectIndex)/\(host.expects.count)")
    t.check(!host.fatal, "\(label): host happy", host.fatalWhy)
    t.equal(host.openBlobs, 0, "\(label): every blob closed")
    t.equal(host.contextsDestroyed, 1, "\(label): context destroyed")
}

/// Script createBuffer with its own memory: [create + requirements],
/// vkAllocateMemory, vkBindBufferMemory. Ids: buffer `id`, memory `id + 1`.
func vkTestScriptBuffer(_ host: VenusFakeHost, id: UInt64, size: UInt64, usage: VkBufferUsageFlags,
                        reqs: VkMemoryRequirements, type: UInt32, allocSize: UInt64) {
    let ci = VkBufferCreateInfo(size: size, usage: usage, sharingMode: .exclusive)
    host.expect({
        $0.vkCreateBuffer(commandFlags: .generateReply, device: VkDevice(4), pCreateInfo: ci, pBuffer: VkBuffer(id))
        $0.vkGetBufferMemoryRequirements(commandFlags: .generateReply, device: VkDevice(4), buffer: VkBuffer(id))
    }, reply: {
        $0.vkCreateBufferReply(VkCreateBufferReply(result: .success, pBuffer: VkBuffer(id)))
        $0.vkGetBufferMemoryRequirementsReply(VkGetBufferMemoryRequirementsReply(pMemoryRequirements: reqs))
    })
    host.expect({ $0.vkAllocateMemory(commandFlags: .generateReply, device: VkDevice(4),
                                      pAllocateInfo: VkMemoryAllocateInfo(allocationSize: allocSize, memoryTypeIndex: type),
                                      pMemory: VkDeviceMemory(id + 1)) },
                reply: { $0.vkAllocateMemoryReply(VkAllocateMemoryReply(result: .success, pMemory: VkDeviceMemory(id + 1))) })
    host.expect({ $0.vkBindBufferMemory(device: VkDevice(4), buffer: VkBuffer(id), memory: VkDeviceMemory(id + 1),
                                        memoryOffset: 0) })
}

func vkTestScriptBufferDestroy(_ host: VenusFakeHost, id: UInt64) {
    host.expect({ $0.vkDestroyBuffer(device: VkDevice(4), buffer: VkBuffer(id)) })
    host.expect({ $0.vkFreeMemory(device: VkDevice(4), memory: VkDeviceMemory(id + 1)) })
}

/// Wait until the fake host has run everything sent.
func vkTestSync(_ inst: VKInstance<VenusFakeHost>) throws(VKError) {
    try vkTry { () throws(VenusError) in try inst.context.waitIdle() }
}

/// The error a throwing body produced, or nil.
func vkErr<R>(_ body: () throws(VKError) -> R) -> VKError? {
    do throws(VKError) { _ = try body(); return nil } catch { return error }
}

// MARK: - Pure helpers

func vkUnitTests(_ t: Tests) {
    t.section("memory types")
    let nv = vkGuestMemoryProperties(vkTestMemory(vkTestNvidiaTypes))
    t.equal(Int(nv.memoryTypeCount), 5, "count kept")
    t.equal(nv.memoryTypes.count, 5, "arrays cut to count")
    t.equal(vkSelectMemoryType(nv, typeBits: ~0, required: .deviceLocal), 1, "device-local: type 1")
    t.equal(vkSelectMemoryType(nv, typeBits: ~0, required: [.hostVisible, .hostCoherent], preferred: .hostCached), 3,
            "readback: cached type 3")
    t.equal(vkSelectMemoryType(nv, typeBits: 0b10100, required: [.hostVisible, .hostCoherent], preferred: .hostCached), 2,
            "readback limited by typeBits: uncached type 2 as fallback")
    t.equal(vkSelectMemoryType(nv, typeBits: ~0, required: [.hostVisible, .hostCoherent], preferred: .deviceLocal), 4,
            "upload: ReBAR type 4")
    t.equal(vkSelectMemoryType(nv, typeBits: 0b11, required: .hostVisible), nil, "nothing host-visible in typeBits")
    // A cached, non-coherent type loses HOST_VISIBLE (Mesa venus); with no
    // coherent+cached type the first coherent one becomes cached.
    let odd = vkGuestMemoryProperties(vkTestMemory([[.deviceLocal], [.hostVisible, .hostCached], [.hostVisible, .hostCoherent]]))
    t.equal(odd.memoryTypes[1].propertyFlags, [], "non-coherent cached type hidden from the host")
    t.equal(odd.memoryTypes[2].propertyFlags, [.hostVisible, .hostCoherent, .hostCached], "first coherent type marked cached")
    let lvp = vkGuestMemoryProperties(vkTestMemory(vkTestLavapipeTypes))
    t.equal(lvp.memoryTypes[0].propertyFlags, vkTestLavapipeTypes[0], "lavapipe's type unchanged")
    for u in [VKMemoryUsage.deviceLocal, .upload, .readback] {
        t.equal(vkSelectMemoryType(lvp, typeBits: 1, required: u.required, preferred: u.preferred), 0, "lavapipe: one type for all")
    }
    var bad = vkTestMemory(vkTestLavapipeTypes)
    bad.memoryTypeCount = 99
    bad.memoryHeapCount = 77
    let clamped = vkGuestMemoryProperties(bad)
    t.check(clamped.memoryTypes.count == 32 && clamped.memoryHeaps.count == 16, "hostile counts clamped to the arrays")
    t.equal(vkSelectMemoryType(clamped, typeBits: ~0, required: []), 0, "selection stays in bounds")

    t.section("formats, versions, bytes")
    t.equal(vkFormatAspect(.d32Sfloat), .depth, "D32 is depth")
    t.equal(vkFormatAspect(VkFormat(rawValue: 129)), [.depth, .stencil], "D24S8 is depth+stencil")
    t.equal(vkFormatAspect(.r8g8b8a8Unorm), .color, "RGBA8 is color")
    t.equal(vkFormatSize(.r8g8b8a8Unorm), 4, "RGBA8 4 bytes")
    t.equal(vkFormatSize(.b8g8r8a8Unorm), 4, "BGRA8 4 bytes")
    t.equal(vkFormatSize(.r32g32b32Sfloat), 12, "RGB32F 12 bytes")
    t.equal(vkFormatSize(VkFormat(rawValue: 109)), 16, "RGBA32F 16 bytes")
    t.equal(vkFormatSize(VkFormat(rawValue: 1000)), 0, "unknown 0")
    t.equal(vkVersionString(vkMakeVersion(1, 3, 250)), "1.3.250", "version string")
    t.equal(vkBytes([UInt32(0x0403_0201), 5]), [1, 2, 3, 4, 5, 0, 0, 0], "words little endian")
    t.equal(vkBytes([Float(1)]), [0, 0, 0x80, 0x3f], "float bits")

    t.section("error mapping")
    t.equal(VKError(.deviceLost(.ringFatal)), .deviceLost(.ringFatal), "lost stays lost")
    t.equal(VKError(.vkResult(-2)), .result(.errorOutOfDeviceMemory), "VkResult")
    t.equal(VKError(.transport(11)), .transport(11), "transport")
    t.equal(VKError(.unsupportedHost(.noCapset)), .unsupportedHost(.noCapset), "host")
    t.equal(VKError(.truncated), .deviceLost(.malformedReply), "decode errors are a lost context")
    t.check(VKError.result(.errorDeviceLost).isDeviceLost && VKError.deviceLost(.timeout).isDeviceLost
            && !VKError.noMemoryType.isDeviceLost, "isDeviceLost")
    t.equal(VKError.result(.errorOutOfPoolMemory).description, "VkResult VK_ERROR_OUT_OF_POOL_MEMORY", "description")
}

// MARK: - Steps 1 and 2: instance, physical device, device, queue

func vkBringUpTests(_ t: Tests) {
    t.section("instance and device")
    let host = VenusFakeHost()
    guard let inst = vkTestInstance(t, host) else { return }
    do throws(VKError) {
        let pds = try inst.physicalDevices()
        t.equal(pds.count, 1, "one physical device")
        t.equal(pds[0].handle, VkPhysicalDevice(3), "its id")
        t.equal(pds[0].name, "Virtio-GPU Venus (fake)", "name")
        t.check(pds[0].features.timelineSemaphore && pds[0].features.synchronization2 && pds[0].features.dynamicRendering,
                "1.2/1.3 features read from the chain")
        t.check(pds[0].features.core.shaderInt16, "core features too")
        t.equal(pds[0].queueFamily(with: [.graphics, .compute]), 0, "graphics+compute family")
        t.equal(pds[0].queueFamily(with: .sparseBinding), nil, "no sparse family")
        t.equal(pds[0].memoryType(for: .readback), 0, "readback type")
        t.check(try inst.physicalDevices()[0] === pds[0], "physical devices cached")
    } catch {
        t.check(false, "physical device", "\(error)")
    }
    guard let dev = vkTestDevice(t, host, inst) else { return }
    t.equal(dev.handle, VkDevice(4), "device id")
    t.equal(dev.queue.handle, VkQueue(5), "queue id")
    t.equal(dev.queue.fenceRing, 1, "queue bound to fence ring 1")
    t.check(dev.enabled.timelineSemaphore && dev.enabled.synchronization2 && dev.enabled.dynamicRendering, "features enabled")
    // waitIdle: a kernel fence on ring 1 after vkWaitRingSeqnoMESA.
    let before = host.fencedSubmits
    t.check(vkErr { () throws(VKError) in try dev.waitIdle() } == nil, "waitIdle")
    t.equal(host.fencedSubmits, before + 1, "waitIdle fences one submit")
    t.equal(host.ringWaits, 1, "after the host reached the ring position")
    vkTestTeardown(t, host, inst, dev, "bring-up")
    t.equal(venusErr { () throws(VenusError) in try inst.context.checkAlive() }, .deviceLost(.closed), "context closed")

    // Vulkan 1.2 devices are refused (lib/vk needs 1.3), nothing created.
    let h2 = VenusFakeHost()
    var old = VKTestSpec()
    old.apiVersion = vkMakeVersion(1, 2)
    guard let i2 = vkTestInstance(t, h2, old) else { return }
    if let pd = try? i2.physicalDevices().first {
        t.equal(vkErr { () throws(VKError) in try pd.createDevice() }, .unsupported("Vulkan 1.3 (device has 1.2.0)"),
                "1.2 device refused")
    }
    vkTestTeardown(t, h2, i2, nil, "1.2 device")

    // A compute-only family is picked when there is no graphics one; a bad
    // family index is refused.
    let h3 = VenusFakeHost()
    var spec = VKTestSpec()
    spec.families = [VkQueueFamilyProperties(queueFlags: .transfer, queueCount: 1),
                     VkQueueFamilyProperties(queueFlags: [.compute, .transfer], queueCount: 2)]
    guard let i3 = vkTestInstance(t, h3, spec), let pd3 = try? i3.physicalDevices().first else { return }
    t.equal(vkErr { () throws(VKError) in try pd3.createDevice(VKDeviceCreateInfo(queueFamily: 7)) },
            .invalidUsage("queue family 7"), "bad family refused")
    t.equal(pd3.queueFamily(with: [.graphics, .compute]), nil, "no graphics family")
    t.equal(pd3.queueFamily(with: .compute), 1, "compute family 1")
    vkTestTeardown(t, h3, i3, nil, "compute-only")
}

// MARK: - Steps 3 and 4: memory, buffers, images

func vkMemoryTests(_ t: Tests) {
    t.section("memory and buffers")
    let host = VenusFakeHost()
    guard let inst = vkTestInstance(t, host), let dev = vkTestDevice(t, host, inst) else { return }
    let baseBlobs = host.openBlobs
    // A host-visible allocation is rounded to a page; mapping it makes a
    // HOST3D + MAPPABLE blob whose blob id is the memory's object id.
    host.expect({ $0.vkAllocateMemory(commandFlags: .generateReply, device: VkDevice(4),
                                      pAllocateInfo: VkMemoryAllocateInfo(allocationSize: 8192, memoryTypeIndex: 0),
                                      pMemory: VkDeviceMemory(6)) },
                reply: { $0.vkAllocateMemoryReply(VkAllocateMemoryReply(result: .success, pMemory: VkDeviceMemory(6))) })
    host.expect({ $0.vkFreeMemory(device: VkDevice(4), memory: VkDeviceMemory(6)) })
    do throws(VKError) {
        let m = try dev.allocateMemory(size: 5000, typeIndex: 0)
        t.equal(m.size, 8192, "host-visible size rounded to a page")
        t.equal(m.handle, VkDeviceMemory(6), "memory id")
        t.equal(host.openBlobs, baseBlobs, "no blob before map")
        let p = try m.map()
        t.equal(host.openBlobs, baseBlobs + 1, "map made a blob")
        if let b = host.blobs.last {
            t.check(b.memory == .host3D && b.flags == .mappable && b.blobID == 6 && b.blob.size == 8192,
                    "blob: HOST3D, MAPPABLE, blob id = memory id, page-sized")
            p.storeBytes(of: 0xfeed_beef, toByteOffset: 4096, as: UInt32.self)
            t.equal(b.base.load(fromByteOffset: 4096, as: UInt32.self), 0xfeed_beef, "the mapping is the blob")
        }
        t.check(try m.map() == p, "map again: same address, no new blob")
        t.equal(host.openBlobs, baseBlobs + 1, "still one blob")
        m.flush()
        m.invalidate()
        t.equal(dev.liveCount(.memory), 1, "one live memory")
        m.free()
        t.equal(host.openBlobs, baseBlobs, "free closed the blob")
        t.equal(dev.liveCount(.memory), 0, "accounting")
        m.free()
        t.equal(vkErr { () throws(VKError) in try m.map() }, .invalidUsage("memory freed"), "map after free")
    } catch {
        t.check(false, "memory", "\(error) host: \(host.fatalWhy)")
    }

    // A buffer with its own readback memory: create + requirements in one
    // round trip, allocate (size from the requirements), bind.
    let reqs = VkMemoryRequirements(size: 4096, alignment: 256, memoryTypeBits: 1)
    vkTestScriptBuffer(host, id: 7, size: 4000, usage: [.storageBuffer, .transferDst], reqs: reqs, type: 0, allocSize: 4096)
    vkTestScriptBufferDestroy(host, id: 7)
    do throws(VKError) {
        let b = try dev.createBuffer(size: 4000, usage: [.storageBuffer, .transferDst], memory: .readback)
        t.equal(b.handle, VkBuffer(7), "buffer id")
        t.equal(b.requirements, reqs, "requirements kept")
        t.check(b.memory === b.ownedMemory && b.memory?.handle == VkDeviceMemory(8), "bound to its own memory")
        try b.write([1, 2, 3, 4], at: 8)
        t.equal(try b.read(at: 6, count: 6), [0xa5, 0xa5, 1, 2, 3, 4], "write/read through the mapping")
        t.equal(vkErr { () throws(VKError) in try b.write([1], at: 4000) }, .invalidUsage("write past the buffer"), "bounds")
        t.equal(vkErr { () throws(VKError) in try b.read(at: -1, count: 1) }, .invalidUsage("read past the buffer"), "bounds")
        t.equal(dev.liveCount(.buffer), 1, "one live buffer")
        b.destroy()
        t.equal(dev.liveCount(.buffer) + dev.liveCount(.memory), 0, "buffer and its memory gone")
        b.destroy()
    } catch {
        t.check(false, "buffer", "\(error) host: \(host.fatalWhy)")
    }

    // Refusals without host traffic.
    t.equal(vkErr { () throws(VKError) in try dev.allocateMemory(size: 0, typeIndex: 0) },
            .invalidUsage("allocation size 0"), "size 0")
    t.equal(vkErr { () throws(VKError) in try dev.allocateMemory(size: 16, typeIndex: 9) },
            .invalidUsage("memory type 9"), "bad type")
    t.equal(vkErr { () throws(VKError) in try dev.allocateMemory(for: VkMemoryRequirements(size: 16, alignment: 4, memoryTypeBits: 0b10),
                                                                 usage: .upload) },
            .noMemoryType, "no type in typeBits")
    t.equal(vkErr { () throws(VKError) in try dev.createBuffer(VKBufferCreateInfo(size: 0, usage: .storageBuffer)) },
            .invalidUsage("buffer size 0"), "buffer size 0")

    // An image with device-local memory, a view and a sampler.
    let ici = VkImageCreateInfo(imageType: .e2D, format: .r8g8b8a8Unorm, extent: VkExtent3D(width: 16, height: 8, depth: 1),
                                mipLevels: 1, arrayLayers: 1, samples: .e1, tiling: .optimal,
                                usage: [.colorAttachment, .transferSrc], sharingMode: .exclusive, initialLayout: .undefined)
    let ireqs = VkMemoryRequirements(size: 512, alignment: 4096, memoryTypeBits: 1)
    host.expect({
        $0.vkCreateImage(commandFlags: .generateReply, device: VkDevice(4), pCreateInfo: ici, pImage: VkImage(9))
        $0.vkGetImageMemoryRequirements(commandFlags: .generateReply, device: VkDevice(4), image: VkImage(9))
    }, reply: {
        $0.vkCreateImageReply(VkCreateImageReply(result: .success, pImage: VkImage(9)))
        $0.vkGetImageMemoryRequirementsReply(VkGetImageMemoryRequirementsReply(pMemoryRequirements: ireqs))
    })
    // lavapipe's only type is host-visible, so the size is page-rounded.
    host.expect({ $0.vkAllocateMemory(commandFlags: .generateReply, device: VkDevice(4),
                                      pAllocateInfo: VkMemoryAllocateInfo(allocationSize: 4096, memoryTypeIndex: 0),
                                      pMemory: VkDeviceMemory(10)) },
                reply: { $0.vkAllocateMemoryReply(VkAllocateMemoryReply(result: .success, pMemory: VkDeviceMemory(10))) })
    host.expect({ $0.vkBindImageMemory(device: VkDevice(4), image: VkImage(9), memory: VkDeviceMemory(10), memoryOffset: 0) })
    let range = VkImageSubresourceRange(aspectMask: .color, baseMipLevel: 0, levelCount: 1, baseArrayLayer: 0, layerCount: 1)
    host.expect({ $0.vkCreateImageView(commandFlags: .generateReply, device: VkDevice(4), pCreateInfo: VkImageViewCreateInfo(
        image: VkImage(9), viewType: .e2D, format: .r8g8b8a8Unorm, components: VkComponentMapping(), subresourceRange: range),
        pView: VkImageView(11)) },
                reply: { $0.vkCreateImageViewReply(VkCreateImageViewReply(result: .success, pView: VkImageView(11))) })
    let sci = VkSamplerCreateInfo(magFilter: .linear, minFilter: .linear, mipmapMode: .nearest, addressModeU: .clampToEdge,
                                  addressModeV: .clampToEdge, addressModeW: .clampToEdge, maxAnisotropy: 1, compareOp: .never,
                                  maxLod: 0.25, borderColor: .floatTransparentBlack)
    host.expect({ $0.vkCreateSampler(commandFlags: .generateReply, device: VkDevice(4), pCreateInfo: sci, pSampler: VkSampler(12)) },
                reply: { $0.vkCreateSamplerReply(VkCreateSamplerReply(result: .success, pSampler: VkSampler(12))) })
    host.expect({ $0.vkDestroySampler(device: VkDevice(4), sampler: VkSampler(12)) })
    host.expect({ $0.vkDestroyImageView(device: VkDevice(4), imageView: VkImageView(11)) })
    host.expect({ $0.vkDestroyImage(device: VkDevice(4), image: VkImage(9)) })
    host.expect({ $0.vkFreeMemory(device: VkDevice(4), memory: VkDeviceMemory(10)) })
    do throws(VKError) {
        let img = try dev.createImage(VKImageCreateInfo(format: .r8g8b8a8Unorm, width: 16, height: 8,
                                                        usage: [.colorAttachment, .transferSrc]))
        t.equal(img.handle, VkImage(9), "image id")
        t.equal(img.fullRange, range, "full range")
        let view = try img.createView()
        let sampler = try dev.createSampler()
        t.check(view.image === img && view.handle == VkImageView(11), "view of the image")
        sampler.destroy()
        view.destroy()
        img.destroy()
    } catch {
        t.check(false, "image", "\(error) host: \(host.fatalWhy)")
    }
    vkTestTeardown(t, host, inst, dev, "memory")
}

// MARK: - Step 5: command buffers

func vkCommandTests(_ t: Tests) {
    t.section("command buffers")
    let host = VenusFakeHost()
    guard let inst = vkTestInstance(t, host), let dev = vkTestDevice(t, host, inst) else { return }
    // Pool 6, buffers 7 (+mem 8) and 9 (+mem 10), command buffer 11.
    host.expect({ $0.vkCreateCommandPool(commandFlags: .generateReply, device: VkDevice(4), pCreateInfo: VkCommandPoolCreateInfo(
        flags: .resetCommandBuffer, queueFamilyIndex: 0), pCommandPool: VkCommandPool(6)) },
                reply: { $0.vkCreateCommandPoolReply(VkCreateCommandPoolReply(result: .success, pCommandPool: VkCommandPool(6))) })
    let reqs = VkMemoryRequirements(size: 1024, alignment: 16, memoryTypeBits: 1)
    vkTestScriptBuffer(host, id: 7, size: 1024, usage: [.transferSrc, .transferDst], reqs: reqs, type: 0, allocSize: 4096)
    vkTestScriptBuffer(host, id: 9, size: 1024, usage: .transferDst, reqs: reqs, type: 0, allocSize: 4096)
    let cb = VkCommandBuffer(11)
    host.expect({ $0.vkAllocateCommandBuffers(device: VkDevice(4), pAllocateInfo: VkCommandBufferAllocateInfo(
        commandPool: VkCommandPool(6), level: .primary, commandBufferCount: 1), pCommandBuffers: [cb]) })
    // The whole recording arrives as one stream at end().
    let stream = venusTestBytes {
        $0.vkBeginCommandBuffer(commandBuffer: cb, pBeginInfo: VkCommandBufferBeginInfo(flags: .oneTimeSubmit))
        $0.vkCmdFillBuffer(commandBuffer: cb, dstBuffer: VkBuffer(7), dstOffset: 0, size: vkWholeSize, data: 0x1234_5678)
        $0.vkCmdUpdateBuffer(commandBuffer: cb, dstBuffer: VkBuffer(7), dstOffset: 16, dataSize: 8, pData: [1, 2, 3, 4, 5, 6, 7, 8])
        $0.vkCmdPipelineBarrier2(commandBuffer: cb, pDependencyInfo: VkDependencyInfo(
            bufferMemoryBarrierCount: 1, pBufferMemoryBarriers: [VkBufferMemoryBarrier2(
                srcStageMask: .copy, srcAccessMask: .transferWrite, dstStageMask: .copy, dstAccessMask: .transferRead,
                srcQueueFamilyIndex: vkQueueFamilyIgnored, dstQueueFamilyIndex: vkQueueFamilyIgnored,
                buffer: VkBuffer(7), offset: 0, size: vkWholeSize)]))
        $0.vkCmdCopyBuffer(commandBuffer: cb, srcBuffer: VkBuffer(7), dstBuffer: VkBuffer(9), regionCount: 1,
                           pRegions: [VkBufferCopy(srcOffset: 0, dstOffset: 0, size: 1024)])
        $0.vkCmdPipelineBarrier2(commandBuffer: cb, pDependencyInfo: VkDependencyInfo(
            memoryBarrierCount: 1, pMemoryBarriers: [VkMemoryBarrier2(srcStageMask: .copy, srcAccessMask: .transferWrite,
                                                                       dstStageMask: .host, dstAccessMask: .hostRead)]))
        $0.vkEndCommandBuffer(commandBuffer: cb)
    }
    host.expectRaw(stream, reply: nil)
    do throws(VKError) {
        let pool = try dev.createCommandPool()
        let src = try dev.createBuffer(size: 1024, usage: [.transferSrc, .transferDst], memory: .readback)
        let dst = try dev.createBuffer(size: 1024, usage: .transferDst, memory: .readback)
        let cmd = try pool.allocate()
        t.equal(cmd.state, .initial, "initial")
        try cmd.begin()
        cmd.fillBuffer(src, data: 0x1234_5678)
        cmd.updateBuffer(src, offset: 16, bytes: [1, 2, 3, 4, 5, 6, 7, 8])
        cmd.barrier(buffers: [VKBufferBarrier(src, srcStages: .copy, srcAccess: .transferWrite,
                                              dstStages: .copy, dstAccess: .transferRead)])
        cmd.copyBuffer(src, to: dst)
        cmd.memoryBarrier(srcStages: .copy, srcAccess: .transferWrite, dstStages: .host, dstAccess: .hostRead)
        t.equal(cmd.commandCount, 5, "five commands recorded")
        try vkTestSync(inst)
        let batches = host.expectIndex
        try cmd.end()
        t.equal(cmd.state, .executable, "executable after end")
        t.equal(cmd.lastStreamBytes, stream.count, "one stream of the expected size")
        try vkTestSync(inst)
        t.equal(host.expectIndex, batches + 1, "the stream matched the script byte for byte")

        // Invalid recordings: nothing is sent, end() throws, begin() recovers.
        try cmd.begin()
        cmd.draw(vertexCount: 3)
        t.equal(cmd.state, .invalid, "draw outside rendering invalidates")
        t.equal(vkErr { () throws(VKError) in try cmd.end() }, .invalidUsage("draw outside beginRendering"), "end throws why")
        try cmd.begin()
        cmd.updateBuffer(src, bytes: [1, 2, 3])
        t.equal(vkErr { () throws(VKError) in try cmd.end() },
                .invalidUsage("updateBuffer: 4..65536 bytes, multiple of 4"), "odd update size")
        try cmd.begin()
        cmd.endRendering()
        t.equal(vkErr { () throws(VKError) in try cmd.end() },
                .invalidUsage("endRendering without beginRendering"), "unbalanced endRendering")
        cmd.dispatch(1)
        t.equal(cmd.state, .invalid, "recording outside begin/end")
        t.equal(vkErr { () throws(VKError) in try dev.queue.submit(cmd) },
                .invalidUsage("command buffer 11 is not executable"), "an invalid buffer can't be submitted")
        try vkTestSync(inst)
        t.equal(host.expectIndex, batches + 1, "invalid recordings sent nothing")

        host.expect({ $0.vkFreeCommandBuffers(device: VkDevice(4), commandPool: VkCommandPool(6), commandBufferCount: 1,
                                              pCommandBuffers: [cb]) })
        host.expect({ $0.vkDestroyCommandPool(device: VkDevice(4), commandPool: VkCommandPool(6)) })
        vkTestScriptBufferDestroy(host, id: 9)
        vkTestScriptBufferDestroy(host, id: 7)
        cmd.free()
        t.equal(cmd.state, .freed, "freed")
        t.equal(vkErr { () throws(VKError) in try cmd.begin() }, .invalidUsage("command buffer freed"), "begin after free")
        pool.destroy()
        dst.destroy()
        src.destroy()
    } catch {
        t.check(false, "command buffers", "\(error) host: \(host.fatalWhy)")
    }
    vkTestTeardown(t, host, inst, dev, "commands")
}

// MARK: - Steps 2 and 9: submission and fences

func vkSubmitTests(_ t: Tests) {
    t.section("submit and fences")
    let host = VenusFakeHost()
    guard let inst = vkTestInstance(t, host), let dev = vkTestDevice(t, host, inst) else { return }
    // Pool 6, command buffer 7, fence 8.
    host.expect({ $0.vkCreateCommandPool(commandFlags: .generateReply, device: VkDevice(4), pCreateInfo: VkCommandPoolCreateInfo(
        flags: .resetCommandBuffer, queueFamilyIndex: 0), pCommandPool: VkCommandPool(6)) },
                reply: { $0.vkCreateCommandPoolReply(VkCreateCommandPoolReply(result: .success, pCommandPool: VkCommandPool(6))) })
    let cb = VkCommandBuffer(7)
    host.expect({ $0.vkAllocateCommandBuffers(device: VkDevice(4), pAllocateInfo: VkCommandBufferAllocateInfo(
        commandPool: VkCommandPool(6), level: .primary, commandBufferCount: 1), pCommandBuffers: [cb]) })
    host.expectRaw(venusTestBytes {
        $0.vkBeginCommandBuffer(commandBuffer: cb, pBeginInfo: VkCommandBufferBeginInfo(flags: .oneTimeSubmit))
        $0.vkEndCommandBuffer(commandBuffer: cb)
    }, reply: nil)
    host.expect({ $0.vkCreateFence(device: VkDevice(4), pCreateInfo: VkFenceCreateInfo(), pFence: VkFence(8)) })
    let submit = VkSubmitInfo2(commandBufferInfoCount: 1, pCommandBufferInfos: [VkCommandBufferSubmitInfo(commandBuffer: cb)])
    host.expect({ $0.vkQueueSubmit2(queue: VkQueue(5), submitCount: 1, pSubmits: [submit], fence: VkFence(8)) })
    do throws(VKError) {
        let pool = try dev.createCommandPool()
        let cmd = try pool.allocate()
        try cmd.begin()
        try cmd.end()
        let fence = try dev.createFence()
        t.equal(vkErr { () throws(VKError) in try fence.wait() },
                .invalidUsage("waiting on fence 8 that was never submitted"), "unsubmitted fence: error, not a hang")
        let fenced = host.fencedSubmits
        try dev.queue.submit(cmd, fence: fence)
        t.equal(host.fencedSubmits, fenced + 1, "the submit got a kernel fence")
        t.equal(dev.queue.fencedSubmits, 1, "counted")
        if let last = host.submits.last {
            t.equal(last, venusTestBytes { $0.vkWaitRingSeqnoMESA(ring: 1, seqno: UInt64(inst.context.ringSeqno)) },
                    "SUBMIT_3D: vkWaitRingSeqnoMESA at the ring position after vkQueueSubmit2")
        }
        t.check(fence.kernelSeq != nil, "fence carries the kernel fence")
        t.check(try fence.wait(), "wait: signalled through the kernel fence")
        t.check(try fence.status(), "status after wait")
        t.equal(vkErr { () throws(VKError) in try dev.queue.submit(cmd, fence: fence) },
                .invalidUsage("fence 8 submitted again without a reset"), "resubmit needs a reset")

        // Reset, and the kernel's fence cap (EAGAIN): the submit still goes,
        // and wait polls vkGetFenceStatus.
        host.expect({ $0.vkResetFences(device: VkDevice(4), fenceCount: 1, pFences: [VkFence(8)]) })
        host.expect({ $0.vkQueueSubmit2(queue: VkQueue(5), submitCount: 1, pSubmits: [submit], fence: VkFence(8)) })
        host.expect({ $0.vkGetFenceStatus(commandFlags: .generateReply, device: VkDevice(4), fence: VkFence(8)) },
                    reply: { $0.vkGetFenceStatusReply(VkGetFenceStatusReply(result: .notReady)) })
        host.expect({ $0.vkGetFenceStatus(commandFlags: .generateReply, device: VkDevice(4), fence: VkFence(8)) },
                    reply: { $0.vkGetFenceStatusReply(VkGetFenceStatusReply(result: .success)) })
        try fence.reset()
        host.failFencedSubmit = vkErrnoAgain
        try dev.queue.submit(cmd, fence: fence)
        t.equal(dev.queue.unfencedFallbacks, 1, "EAGAIN: no kernel fence")
        t.check(fence.kernelSeq == nil, "fence without a kernel fence")
        t.check(try fence.wait(), "wait polls the host until VK_SUCCESS")
        host.failFencedSubmit = nil

        // Any other kernel error is thrown.
        host.expect({ $0.vkResetFences(device: VkDevice(4), fenceCount: 1, pFences: [VkFence(8)]) })
        host.expect({ $0.vkQueueSubmit2(queue: VkQueue(5), submitCount: 1, pSubmits: [submit], fence: VkFence(8)) })
        try fence.reset()
        host.failFencedSubmit = 5
        t.equal(vkErr { () throws(VKError) in try dev.queue.submit(cmd, fence: fence) }, .transport(5), "EIO thrown")
        host.failFencedSubmit = nil

        // Only ring 1 (bound) is ever fenced: the fake host would never
        // signal another one.
        t.check(host.deadFences.isEmpty, "no fence on an unbound ring")

        host.expect({ $0.vkDestroyFence(device: VkDevice(4), fence: VkFence(8)) })
        host.expect({ $0.vkDestroyCommandPool(device: VkDevice(4), commandPool: VkCommandPool(6)) })
        fence.destroy()
        t.equal(vkErr { () throws(VKError) in try fence.wait() }, .invalidUsage("fence destroyed"), "wait after destroy")
        pool.destroy()
        t.equal(cmd.state, .freed, "pool destroy frees its buffers")
    } catch {
        t.check(false, "submit", "\(error) host: \(host.fatalWhy)")
    }
    vkTestTeardown(t, host, inst, dev, "submit")
}

// MARK: - Steps 6 and 7: descriptors, pipelines, dispatch

func vkPipelineTests(_ t: Tests) {
    t.section("descriptors and pipelines")
    let host = VenusFakeHost()
    guard let inst = vkTestInstance(t, host), let dev = vkTestDevice(t, host, inst) else { return }
    // Ids: set layout 6, pool 7, set 8, pipeline layout 9, shader 10,
    // pipeline 11, buffer 12 (+ memory 13), command pool 14, cmd 15.
    let lb = [VkDescriptorSetLayoutBinding(binding: 0, descriptorType: .storageBuffer, descriptorCount: 1, stageFlags: .compute)]
    host.expect({ $0.vkCreateDescriptorSetLayout(commandFlags: .generateReply, device: VkDevice(4),
        pCreateInfo: VkDescriptorSetLayoutCreateInfo(bindingCount: 1, pBindings: lb), pSetLayout: VkDescriptorSetLayout(6)) },
                reply: { $0.vkCreateDescriptorSetLayoutReply(VkCreateDescriptorSetLayoutReply(result: .success,
                                                                                             pSetLayout: VkDescriptorSetLayout(6))) })
    let sizes = [VkDescriptorPoolSize(type: .storageBuffer, descriptorCount: 2)]
    host.expect({ $0.vkCreateDescriptorPool(commandFlags: .generateReply, device: VkDevice(4),
        pCreateInfo: VkDescriptorPoolCreateInfo(flags: .freeDescriptorSet, maxSets: 1, poolSizeCount: 1, pPoolSizes: sizes),
        pDescriptorPool: VkDescriptorPool(7)) },
                reply: { $0.vkCreateDescriptorPoolReply(VkCreateDescriptorPoolReply(result: .success,
                                                                                   pDescriptorPool: VkDescriptorPool(7))) })
    let alloc = VkDescriptorSetAllocateInfo(descriptorPool: VkDescriptorPool(7), descriptorSetCount: 1,
                                            pSetLayouts: [VkDescriptorSetLayout(6)])
    host.expect({ $0.vkAllocateDescriptorSets(commandFlags: .generateReply, device: VkDevice(4), pAllocateInfo: alloc,
                                              pDescriptorSets: [VkDescriptorSet(8)]) },
                reply: { $0.vkAllocateDescriptorSetsReply(VkAllocateDescriptorSetsReply(result: .success,
                                                                                       pDescriptorSets: [VkDescriptorSet(8)])) })
    let push = [VkPushConstantRange(stageFlags: .compute, offset: 0, size: 8)]
    host.expect({ $0.vkCreatePipelineLayout(commandFlags: .generateReply, device: VkDevice(4),
        pCreateInfo: VkPipelineLayoutCreateInfo(setLayoutCount: 1, pSetLayouts: [VkDescriptorSetLayout(6)],
                                                pushConstantRangeCount: 1, pPushConstantRanges: push),
        pPipelineLayout: VkPipelineLayout(9)) },
                reply: { $0.vkCreatePipelineLayoutReply(VkCreatePipelineLayoutReply(result: .success,
                                                                                   pPipelineLayout: VkPipelineLayout(9))) })
    let spirv: [UInt32] = [0x0723_0203, 0x0001_0300, 0, 8, 0, 0x0002_0011, 1]
    host.expect({ $0.vkCreateShaderModule(commandFlags: .generateReply, device: VkDevice(4),
        pCreateInfo: VkShaderModuleCreateInfo(codeSize: 28, pCode: spirv), pShaderModule: VkShaderModule(10)) },
                reply: { $0.vkCreateShaderModuleReply(VkCreateShaderModuleReply(result: .success,
                                                                               pShaderModule: VkShaderModule(10))) })
    let cpci = VkComputePipelineCreateInfo(stage: VkPipelineShaderStageCreateInfo(stage: .compute, module: VkShaderModule(10),
                                                                                  pName: "main"),
                                           layout: VkPipelineLayout(9), basePipelineIndex: -1)
    host.expect({ $0.vkCreateComputePipelines(commandFlags: .generateReply, device: VkDevice(4), pipelineCache: .null,
                                              createInfoCount: 1, pCreateInfos: [cpci], pPipelines: [VkPipeline(11)]) },
                reply: { $0.vkCreateComputePipelinesReply(VkCreateComputePipelinesReply(result: .success,
                                                                                       pPipelines: [VkPipeline(11)])) })
    let reqs = VkMemoryRequirements(size: 256, alignment: 64, memoryTypeBits: 1)
    vkTestScriptBuffer(host, id: 12, size: 256, usage: .storageBuffer, reqs: reqs, type: 0, allocSize: 4096)
    host.expect({ $0.vkUpdateDescriptorSets(device: VkDevice(4), descriptorWriteCount: 1, pDescriptorWrites: [
        VkWriteDescriptorSet(dstSet: VkDescriptorSet(8), dstBinding: 0, dstArrayElement: 0, descriptorCount: 1,
                             descriptorType: .storageBuffer,
                             pBufferInfo: [VkDescriptorBufferInfo(buffer: VkBuffer(12), offset: 0, range: vkWholeSize)])],
        descriptorCopyCount: 0) })
    host.expect({ $0.vkCreateCommandPool(commandFlags: .generateReply, device: VkDevice(4), pCreateInfo: VkCommandPoolCreateInfo(
        flags: .resetCommandBuffer, queueFamilyIndex: 0), pCommandPool: VkCommandPool(14)) },
                reply: { $0.vkCreateCommandPoolReply(VkCreateCommandPoolReply(result: .success, pCommandPool: VkCommandPool(14))) })
    let cb = VkCommandBuffer(15)
    host.expect({ $0.vkAllocateCommandBuffers(device: VkDevice(4), pAllocateInfo: VkCommandBufferAllocateInfo(
        commandPool: VkCommandPool(14), level: .primary, commandBufferCount: 1), pCommandBuffers: [cb]) })
    host.expectRaw(venusTestBytes {
        $0.vkBeginCommandBuffer(commandBuffer: cb, pBeginInfo: VkCommandBufferBeginInfo(flags: .oneTimeSubmit))
        $0.vkCmdBindPipeline(commandBuffer: cb, pipelineBindPoint: .compute, pipeline: VkPipeline(11))
        $0.vkCmdBindDescriptorSets(commandBuffer: cb, pipelineBindPoint: .compute, layout: VkPipelineLayout(9), firstSet: 0,
                                   descriptorSetCount: 1, pDescriptorSets: [VkDescriptorSet(8)], dynamicOffsetCount: 0)
        $0.vkCmdPushConstants(commandBuffer: cb, layout: VkPipelineLayout(9), stageFlags: .compute, offset: 0, size: 8,
                              pValues: [64, 0, 0, 0, 7, 0, 0, 0])
        $0.vkCmdDispatch(commandBuffer: cb, groupCountX: 1, groupCountY: 1, groupCountZ: 1)
        $0.vkEndCommandBuffer(commandBuffer: cb)
    }, reply: nil)
    do throws(VKError) {
        let layout = try dev.createDescriptorSetLayout([VKDescriptorBinding(0, .storageBuffer, stages: .compute)])
        let pool = try dev.createDescriptorPool(maxSets: 1, sizes: sizes)
        let set = try pool.allocate(layout)
        let pl = try dev.createPipelineLayout(setLayouts: [layout], pushConstants: push)
        t.equal(vkErr { () throws(VKError) in try dev.createShaderModule(code: [1, 2, 3, 4, 5]) },
                .invalidUsage("not SPIR-V"), "not SPIR-V refused")
        let shader = try dev.createShaderModule(code: spirv)
        let pipe = try dev.createComputePipeline(layout: pl, shader: shader)
        t.equal(pipe.bindPoint, .compute, "compute bind point")
        let buf = try dev.createBuffer(size: 256, usage: .storageBuffer, memory: .readback)
        try set.write(binding: 0, buffer: buf)
        let cpool = try dev.createCommandPool()
        let cmd = try cpool.allocate()
        try cmd.begin()
        cmd.bindPipeline(pipe)
        cmd.bindDescriptorSets([set], for: pipe)
        cmd.pushConstants(pl, stages: .compute, words: [64, 7])
        cmd.dispatch(1)
        try cmd.end()
        try vkTestSync(inst)
        t.check(host.allExpectsConsumed, "the dispatch stream matched", "\(host.expectIndex)/\(host.expects.count)")

        // A failing pipeline compile is a VkResult, the context lives on.
        host.expect({ $0.vkCreateComputePipelines(commandFlags: .generateReply, device: VkDevice(4), pipelineCache: .null,
                                                  createInfoCount: 1, pCreateInfos: [cpci], pPipelines: [VkPipeline(16)]) },
                    reply: { $0.vkCreateComputePipelinesReply(VkCreateComputePipelinesReply(result: .errorUnknown,
                                                                                           pPipelines: [VkPipeline.null])) })
        t.equal(vkErr { () throws(VKError) in try dev.createComputePipeline(layout: pl, shader: shader) },
                .result(.errorUnknown), "pipeline error")
        t.equal(dev.liveCount(.pipeline), 1, "the failed pipeline isn't counted")

        host.expect({ $0.vkDestroyCommandPool(device: VkDevice(4), commandPool: VkCommandPool(14)) })
        host.expect({ $0.vkDestroyPipeline(device: VkDevice(4), pipeline: VkPipeline(11)) })
        host.expect({ $0.vkDestroyShaderModule(device: VkDevice(4), shaderModule: VkShaderModule(10)) })
        host.expect({ $0.vkFreeDescriptorSets(device: VkDevice(4), descriptorPool: VkDescriptorPool(7), descriptorSetCount: 1,
                                              pDescriptorSets: [VkDescriptorSet(8)]) })
        host.expect({ $0.vkDestroyDescriptorPool(device: VkDevice(4), descriptorPool: VkDescriptorPool(7)) })
        host.expect({ $0.vkDestroyPipelineLayout(device: VkDevice(4), pipelineLayout: VkPipelineLayout(9)) })
        host.expect({ $0.vkDestroyDescriptorSetLayout(device: VkDevice(4), descriptorSetLayout: VkDescriptorSetLayout(6)) })
        vkTestScriptBufferDestroy(host, id: 12)
        cpool.destroy()
        pipe.destroy()
        shader.destroy()
        set.free()
        pool.destroy()
        pl.destroy()
        layout.destroy()
        buf.destroy()
        t.equal(vkErr { () throws(VKError) in try set.write(binding: 0, buffer: buf) },
                .invalidUsage("descriptor set freed"), "write to a freed set")
    } catch {
        t.check(false, "pipelines", "\(error) host: \(host.fatalWhy)")
    }
    vkTestTeardown(t, host, inst, dev, "pipelines")

    // The graphics pipeline's create info (step 8): dynamic rendering,
    // dynamic viewport/scissor, one color attachment.
    let h2 = VenusFakeHost()
    guard let i2 = vkTestInstance(t, h2), let d2 = vkTestDevice(t, h2, i2) else { return }
    h2.expect({ $0.vkCreatePipelineLayout(commandFlags: .generateReply, device: VkDevice(4),
        pCreateInfo: VkPipelineLayoutCreateInfo(), pPipelineLayout: VkPipelineLayout(6)) },
              reply: { $0.vkCreatePipelineLayoutReply(VkCreatePipelineLayoutReply(result: .success, pPipelineLayout: VkPipelineLayout(6))) })
    for id in [UInt64(7), 8] {
        h2.expect({ $0.vkCreateShaderModule(commandFlags: .generateReply, device: VkDevice(4),
            pCreateInfo: VkShaderModuleCreateInfo(codeSize: 28, pCode: spirv), pShaderModule: VkShaderModule(id)) },
                  reply: { $0.vkCreateShaderModuleReply(VkCreateShaderModuleReply(result: .success, pShaderModule: VkShaderModule(id))) })
    }
    do throws(VKError) {
        let pl = try d2.createPipelineLayout()
        let vs = try d2.createShaderModule(code: spirv)
        let fs = try d2.createShaderModule(code: spirv)
        var desc = VKGraphicsPipelineDesc(layout: pl, vertexShader: vs, fragmentShader: fs, colorFormats: [.r8g8b8a8Unorm])
        let ci = desc.venus()
        t.equal(ci.stageCount, 2, "two stages")
        t.equal(ci.pStages.map { $0.stage }, [.vertex, .fragment], "vertex, fragment")
        t.equal(ci.pDynamicState?.pDynamicStates ?? [], [.viewport, .scissor], "dynamic viewport and scissor")
        t.check(ci.pViewportState?.viewportCount == 1 && ci.pViewportState?.pViewports.isEmpty == true, "viewport count only")
        t.check(ci.pDepthStencilState == nil, "no depth state without a depth format")
        t.equal(ci.renderPass, VkRenderPass.null, "no render pass")
        var rendering: VkPipelineRenderingCreateInfo? = nil
        for n in ci.pNext { if case .pipelineRenderingCreateInfo(let r) = n { rendering = r } }
        t.equal(rendering?.pColorAttachmentFormats ?? [], [.r8g8b8a8Unorm], "attachment formats in the chain")
        desc.depthFormat = .d32Sfloat
        desc.depthTest = true
        desc.depthWrite = true
        let ci2 = desc.venus()
        t.check(ci2.pDepthStencilState?.depthTestEnable == true && ci2.pDepthStencilState?.depthCompareOp == .less,
                "depth state")
        var r2: VkPipelineRenderingCreateInfo? = nil
        for n in ci2.pNext { if case .pipelineRenderingCreateInfo(let r) = n { r2 = r } }
        t.check(r2?.depthAttachmentFormat == .d32Sfloat && r2?.stencilAttachmentFormat == .undefined, "depth format, no stencil")
        // The encoder accepts it (counts consistent).
        var e = VenusEncoder()
        e.vkCreateGraphicsPipelines(device: VkDevice(4), pipelineCache: .null, createInfoCount: 1, pCreateInfos: [ci2],
                                    pPipelines: [VkPipeline(99)])
        t.check(e.error == nil, "graphics create info encodes")
        h2.expect({ $0.vkDestroyShaderModule(device: VkDevice(4), shaderModule: VkShaderModule(8)) })
        h2.expect({ $0.vkDestroyShaderModule(device: VkDevice(4), shaderModule: VkShaderModule(7)) })
        h2.expect({ $0.vkDestroyPipelineLayout(device: VkDevice(4), pipelineLayout: VkPipelineLayout(6)) })
        fs.destroy()
        vs.destroy()
        pl.destroy()
    } catch {
        t.check(false, "graphics desc", "\(error)")
    }
    vkTestTeardown(t, h2, i2, d2, "graphics desc")
}

// MARK: - Step 9: timeline semaphores

func vkSemaphoreTests(_ t: Tests) {
    t.section("semaphores")
    let host = VenusFakeHost()
    guard let inst = vkTestInstance(t, host), let dev = vkTestDevice(t, host, inst) else { return }
    host.expect({ $0.vkCreateSemaphore(device: VkDevice(4), pCreateInfo: VkSemaphoreCreateInfo(pNext: [
        .semaphoreTypeCreateInfo(VkSemaphoreTypeCreateInfo(semaphoreType: .timeline, initialValue: 3))]),
        pSemaphore: VkSemaphore(6)) })
    host.expect({ $0.vkSignalSemaphore(commandFlags: .generateReply, device: VkDevice(4),
                                       pSignalInfo: VkSemaphoreSignalInfo(semaphore: VkSemaphore(6), value: 5)) },
                reply: { $0.vkSignalSemaphoreReply(VkSignalSemaphoreReply(result: .success)) })
    for v in [UInt64(5), 5, 6] {
        host.expect({ $0.vkGetSemaphoreCounterValue(commandFlags: .generateReply, device: VkDevice(4), semaphore: VkSemaphore(6)) },
                    reply: { $0.vkGetSemaphoreCounterValueReply(VkGetSemaphoreCounterValueReply(result: .success, pValue: v)) })
    }
    host.expect({ $0.vkCreateSemaphore(device: VkDevice(4), pCreateInfo: VkSemaphoreCreateInfo(), pSemaphore: VkSemaphore(7)) })
    host.expect({ $0.vkDestroySemaphore(device: VkDevice(4), semaphore: VkSemaphore(7)) })
    host.expect({ $0.vkDestroySemaphore(device: VkDevice(4), semaphore: VkSemaphore(6)) })
    do throws(VKError) {
        let s = try dev.createSemaphore(timeline: true, initialValue: 3)
        try s.signal(5)
        t.equal(try s.value(), 5, "value after signal")
        t.check(try s.wait(6), "wait polls until the value is reached")
        let b = try dev.createSemaphore()
        t.equal(vkErr { () throws(VKError) in try b.value() }, .invalidUsage("not a timeline semaphore"), "binary has no value")
        b.destroy()
        s.destroy()
    } catch {
        t.check(false, "semaphores", "\(error) host: \(host.fatalWhy)")
    }
    vkTestTeardown(t, host, inst, dev, "semaphores")

    // Without timeline semaphores on the device, creating one is refused.
    let h2 = VenusFakeHost()
    var spec = VKTestSpec()
    spec.timeline = false
    guard let i2 = vkTestInstance(t, h2, spec), let d2 = vkTestDevice(t, h2, i2, timeline: false) else { return }
    t.equal(vkErr { () throws(VKError) in try d2.createSemaphore(timeline: true) }, .unsupported("timeline semaphores"),
            "no timeline semaphores")
    vkTestTeardown(t, h2, i2, d2, "no timeline")
}

// MARK: - Errors

func vkErrorTests(_ t: Tests) {
    t.section("errors")
    // A VkResult error keeps the context; the object isn't counted.
    let host = VenusFakeHost()
    guard let inst = vkTestInstance(t, host), let dev = vkTestDevice(t, host, inst) else { return }
    let ci = VkBufferCreateInfo(size: 1 << 30, usage: .storageBuffer, sharingMode: .exclusive)
    host.expect({
        $0.vkCreateBuffer(commandFlags: .generateReply, device: VkDevice(4), pCreateInfo: ci, pBuffer: VkBuffer(6))
        $0.vkGetBufferMemoryRequirements(commandFlags: .generateReply, device: VkDevice(4), buffer: VkBuffer(6))
    }, reply: {
        $0.vkCreateBufferReply(VkCreateBufferReply(result: .errorOutOfDeviceMemory))
        $0.vkGetBufferMemoryRequirementsReply(VkGetBufferMemoryRequirementsReply(pMemoryRequirements: VkMemoryRequirements()))
    })
    t.equal(vkErr { () throws(VKError) in try dev.createBuffer(VKBufferCreateInfo(size: 1 << 30, usage: .storageBuffer)) },
            .result(.errorOutOfDeviceMemory), "out of device memory")
    t.equal(dev.liveCount(.buffer), 0, "not counted")
    t.check(inst.context.lostReason == nil, "context alive")

    // The host rejecting the stream (FATAL) loses the context for good;
    // everything after throws deviceLost, and teardown sends nothing.
    t.equal(vkErr { () throws(VKError) in try dev.createSampler() }, .deviceLost(.ringFatal), "unexpected command: ring fatal")
    t.equal(vkErr { () throws(VKError) in try dev.createFence() }, .deviceLost(.ringFatal), "sticky")
    t.equal(vkErr { () throws(VKError) in try dev.waitIdle() }, .deviceLost(.ringFatal), "waitIdle too")
    let leaks = dev.destroy()
    t.equal(leaks.count, 0, "no leaks")
    inst.destroy()
    t.equal(host.openBlobs, 0, "blobs closed after a loss")
    t.equal(host.contextsDestroyed, 1, "context destroyed after a loss")
    t.equal(vkErr { () throws(VKError) in try inst.physicalDevices()[0].createDevice() },
            .invalidUsage("instance destroyed"), "instance destroyed")

    // No Venus capset → unsupportedHost at create.
    let h2 = VenusFakeHost(capset: [1, 2, 3])
    t.equal(vkErr { () throws(VKError) in try VKInstance.create(transport: h2) },
            .unsupportedHost(.capsetTruncated(3)), "bad capset")
    t.equal(h2.contextsCreated, 0, "nothing created")
}

// MARK: - Leak report

func vkLeakTests(_ t: Tests) {
    t.section("leak report")
    let host = VenusFakeHost()
    guard let inst = vkTestInstance(t, host), let dev = vkTestDevice(t, host, inst) else { return }
    var logged: [String] = []
    inst.log = { logged.append($0) }
    let base = host.openBlobs
    let reqs = VkMemoryRequirements(size: 4096, alignment: 64, memoryTypeBits: 1)
    vkTestScriptBuffer(host, id: 6, size: 4096, usage: .storageBuffer, reqs: reqs, type: 0, allocSize: 4096)
    host.expect({ $0.vkCreateFence(device: VkDevice(4), pCreateInfo: VkFenceCreateInfo(flags: .signaled), pFence: VkFence(8)) })
    host.expect({ $0.vkDestroyDevice(device: VkDevice(4)) })
    host.expect({ $0.vkDestroyInstance(instance: VkInstance(2)) })
    do throws(VKError) {
        let b = try dev.createBuffer(size: 4096, usage: .storageBuffer, memory: .readback)
        _ = try b.map()
        let f = try dev.createFence(signaled: true)
        t.check(try f.wait(timeoutNanoseconds: 0), "a fence created signaled is signaled")
        t.equal(host.openBlobs, base + 1, "a mapped buffer")
    } catch {
        t.check(false, "leaky objects", "\(error) host: \(host.fatalWhy)")
    }
    // Leaked on purpose: the instance destroys the device, which reports.
    inst.destroy()
    t.check(logged.count == 2, "two log lines", "\(logged)")
    t.check(logged.last == "vk: device 4 destroyed with live objects: 1 VkDeviceMemory 1 VkBuffer 1 VkFence",
            "the report names what leaked", "\(logged)")
    t.equal(host.openBlobs, 0, "the leaked mapping's blob was closed")
    t.check(host.allExpectsConsumed && !host.fatal, "teardown as scripted", host.fatalWhy)
    t.equal(inst.devices.count, 0, "no devices left")
}
