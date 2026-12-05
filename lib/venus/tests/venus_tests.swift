// Host tests for lib/venus (./run.sh --hosttest venus).
//
// Fixtures (lib/venus/fixtures/, all "<case name> <hex>" lines):
//   mesa_goldens.txt      command bytes from Mesa 25.1's venus encoder
//                         (vn_protocol_driver_*.h, venus-protocol 7157163d,
//                         the same protocol as virglrenderer 1.2.0) for the
//                         inputs in venus_corpus.swift. Byte-exact.
//   commands.txt          every corpus command as this encoder writes it;
//                         each was decoded by virglrenderer 1.2.0's
//                         vn_dispatch_command with no CS error and all bytes
//                         consumed. A regression guard for all commands.
//   renderer_replies.txt  the replies virglrenderer 1.2.0's encoder wrote for
//                         those commands (some with values filled in by the
//                         scratch harness, checked below). Our decoders must
//                         read each to the end, and our reply encoders must
//                         write the same bytes back.
//
// Set VENUS_DUMP=<file> to write the current corpus in commands.txt format
// (to re-run the host decoder check after a generator change).

func venusFixture(_ t: Tests, _ name: String) -> [(String, [UInt8])] {
    guard let data = t.readFile("lib/venus/fixtures/\(name)") else { return [] }
    var out: [(String, [UInt8])] = []
    var line: [UInt8] = []
    func flush() {
        if line.isEmpty { return }
        if let sp = line.firstIndex(of: 0x20) {
            let name = String(decoding: line[0..<sp], as: UTF8.self)
            out.append((name, unhex(String(decoding: line[(sp + 1)...], as: UTF8.self))))
        }
        line = []
    }
    for b in data {
        if b == 0x0a { flush() } else { line.append(b) }
    }
    flush()
    return out
}

func venusDecodeError<R>(_ bytes: [UInt8], _ body: (inout VenusDecoder) throws(VenusError) -> R) -> VenusError? {
    var d = VenusDecoder(bytes)
    do throws(VenusError) {
        _ = try body(&d)
        return nil
    } catch {
        return error
    }
}

func libTests(_ t: Tests) {
    t.section("generator")
    let rc = host_system("python3 tools/gen_venus.py --check")
    t.check(rc == 0, "venus_generated.swift is up to date (run python3 tools/gen_venus.py)")
    t.equal(Int(venusWireFormatVersion), 1, "wire format version")
    t.equal(Int(venusVkXmlVersion), (1 << 22) | (4 << 12) | 307, "vk.xml 1.4.307")
    t.equal(Int(venusProtocolSpecVersion), 3, "VK_MESA_venus_protocol spec 3")
    t.equal(Int(venusCommandSerializationSpecVersion), 1, "VK_EXT_command_serialization spec 1")
    t.equal(Int(VkCommandTypeEXT.vkCreateRingMESA.rawValue), 188, "vkCreateRingMESA type")
    t.equal(Int(VkCommandTypeEXT.vkCmdDispatch.rawValue), 110, "vkCmdDispatch type")
    t.equal(Int(VkStructureType.importMemoryResourceInfoMESA.rawValue), 1_000_384_002, "MESA sType")

    let corpus = venusTestCorpus()
    if let path = getenv("VENUS_DUMP") {
        var text: [UInt8] = []
        for c in corpus.cases { text += Array("\(c.name) \(hex(c.command))\n".utf8) }
        t.check(hostWriteFile(String(cString: path), text), "write VENUS_DUMP")
    }
    for c in corpus.cases {
        t.check(!c.command.isEmpty, "\(c.name) encodes")
    }

    t.section("mesa goldens")
    let goldens = venusFixture(t, "mesa_goldens.txt")
    t.check(goldens.count >= 20, "mesa goldens present")
    for (name, want) in goldens {
        guard let c = corpus.find(name) else { t.check(false, "corpus has \(name)"); continue }
        t.equal(c.command, want, name)
    }

    t.section("commands (checked by virglrenderer 1.2.0)")
    let fixed = venusFixture(t, "commands.txt")
    t.equal(fixed.count, corpus.cases.count, "one fixture line per corpus case")
    for (name, want) in fixed {
        guard let c = corpus.find(name) else { t.check(false, "corpus has \(name)"); continue }
        t.equal(c.command, want, name)
    }

    t.section("renderer replies")
    let replies = venusFixture(t, "renderer_replies.txt")
    t.check(replies.count >= 100, "renderer replies present", "\(replies.count)")
    for (name, bytes) in replies {
        guard let c = corpus.find(name) else { t.check(false, "corpus has \(name)"); continue }
        let (again, err) = c.reply(bytes)
        t.check(err == nil, "\(name) reply decodes", err.map { "\($0)" } ?? "")
        if let again = again { t.equal(again, bytes, "\(name) reply re-encodes identically") }
        // Every strict prefix is truncated.
        var prefixOK = true
        for n in 0..<bytes.count where n % 4 == 0 || n < 8 {
            if c.reply(Array(bytes.prefix(n))).error == nil { prefixOK = false }
        }
        t.check(prefixOK, "\(name) truncated replies throw")
    }
    venusRendererValueTests(t, replies)

    venusSDKExample(t)
    venusRoundTripTests(t)
    venusEncoderTests(t)
    venusHostileTests(t, replies)
}

/// Values the scratch harness put into virglrenderer's replies.
func venusRendererValueTests(_ t: Tests, _ replies: [(String, [UInt8])]) {
    t.section("renderer reply values")
    func reply(_ name: String) -> [UInt8] {
        for (n, b) in replies where n == name { return b }
        t.check(false, "reply \(name) present")
        return []
    }
    var d = VenusDecoder(reply("vkEnumerateInstanceVersion"))
    do throws(VenusError) {
        let v = try d.vkEnumerateInstanceVersionReply()
        t.equal(v.result, .success, "version result")
        t.equal(v.pApiVersion ?? 0, 0x40_3000 | 280, "api version 1.3.280")
    } catch { t.check(false, "version decode", error.description) }

    d = VenusDecoder(reply("vkGetPhysicalDeviceProperties2"))
    do throws(VenusError) {
        let p = try d.vkGetPhysicalDeviceProperties2Reply()
        guard let props = p.pProperties else { t.check(false, "properties present"); return }
        t.equal(props.properties.deviceName, "llvmpipe (LLVM 19.1.7, 256 bits)", "device name")
        t.equal(props.properties.apiVersion, 0x40_3000 | 280, "device api version")
        t.equal(props.properties.vendorID, 0x10005, "vendor id")
        t.equal(props.properties.deviceType, .cpu, "device type")
        t.equal(props.properties.limits.maxComputeWorkGroupCount, [65535, 65535, 65535], "limits array")
        t.equal(props.properties.limits.pointSizeRange, [1, 255], "float limits array")
        t.equal(props.properties.pipelineCacheUUID.count, 16, "uuid size")
        t.equal(props.pNext.count, 3, "chain length")
        var driverName = ""
        var conformance = VkConformanceVersion()
        var maxMemAlloc: UInt64 = 0
        for n in props.pNext {
            switch n {
            case .physicalDeviceDriverProperties(let dp):
                driverName = dp.driverName
                conformance = dp.conformanceVersion
            case .physicalDeviceVulkan11Properties(let p11): maxMemAlloc = p11.maxMemoryAllocationSize
            default: break
            }
        }
        t.equal(driverName, "llvmpipe", "driver name from chain")
        t.equal(conformance, VkConformanceVersion(major: 1, minor: 3, subminor: 1, patch: 1), "conformance (uint8 fields)")
        t.equal(maxMemAlloc, 1 << 31, "vulkan 1.1 property from chain")
    } catch { t.check(false, "properties2 decode", error.description) }

    d = VenusDecoder(reply("vkGetPhysicalDeviceMemoryProperties"))
    do throws(VenusError) {
        let m = try d.vkGetPhysicalDeviceMemoryPropertiesReply()
        guard let mp = m.pMemoryProperties else { t.check(false, "memory properties present"); return }
        t.equal(Int(mp.memoryTypeCount), 2, "memory type count")
        t.equal(mp.memoryTypes.count, 32, "fixed array of VK_MAX_MEMORY_TYPES")
        t.equal(mp.memoryTypes[1].propertyFlags, [.hostVisible, .hostCoherent], "memory type 1 flags")
        t.equal(mp.memoryHeaps[0].size, 1 << 30, "heap size")
    } catch { t.check(false, "memory properties decode", error.description) }

    d = VenusDecoder(reply("vkGetSemaphoreCounterValue"))
    do throws(VenusError) {
        let v = try d.vkGetSemaphoreCounterValueReply()
        t.equal(v.pValue ?? 0, 42, "semaphore counter")
    } catch { t.check(false, "counter decode", error.description) }

    d = VenusDecoder(reply("vkGetFenceStatus"))
    do throws(VenusError) {
        t.equal(try d.vkGetFenceStatusReply().result, .notReady, "fence status")
    } catch { t.check(false, "fence decode", error.description) }

    d = VenusDecoder(reply("vkEnumeratePhysicalDevices"))
    do throws(VenusError) {
        let r = try d.vkEnumeratePhysicalDevicesReply()
        t.equal(r.pPhysicalDeviceCount ?? 0, 2, "device count")
        t.equal(r.pPhysicalDevices, [vtPhys, VkPhysicalDevice(0x12)], "device ids echoed")
    } catch { t.check(false, "enumerate decode", error.description) }
}

func venusRoundTripTests(_ t: Tests) {
    t.section("round trip")
    var limits = VkPhysicalDeviceLimits()
    limits.maxImageDimension2D = 16384
    limits.maxComputeWorkGroupCount = [65535, 65535, 65535]
    limits.maxComputeWorkGroupSize = [1024, 1024, 64]
    limits.pointSizeRange = [1, 64]
    limits.lineWidthRange = [1, 8]
    limits.maxViewportDimensions = [16384, 16384]
    limits.viewportBoundsRange = [-32768, 32767]
    limits.minMemoryMapAlignment = 64
    limits.timestampPeriod = 1.5
    limits.framebufferColorSampleCounts = [.e1, .e4]
    limits.strictLines = true
    var props = VkPhysicalDeviceProperties(apiVersion: 0x40_3000, driverVersion: 7, vendorID: 0x1002, deviceID: 0x73bf,
        deviceType: .discreteGpu, deviceName: "Radeon \u{00e9}", pipelineCacheUUID: Array(0..<16), limits: limits)
    props.sparseProperties.residencyStandard2DBlockShape = true
    let reply = VkGetPhysicalDeviceProperties2Reply(pProperties: VkPhysicalDeviceProperties2(pNext: [
        .physicalDeviceDriverProperties(VkPhysicalDeviceDriverProperties(driverID: .mesaRadv, driverName: "radv",
            driverInfo: "Mesa 26.0.8", conformanceVersion: VkConformanceVersion(major: 1, minor: 4, subminor: 0, patch: 0))),
        .physicalDeviceVulkan12Properties(VkPhysicalDeviceVulkan12Properties(driverName: "radv",
            maxTimelineSemaphoreValueDifference: ~0, framebufferIntegerColorSampleCounts: [.e1])),
        .physicalDeviceIDProperties(VkPhysicalDeviceIDProperties(deviceUUID: Array(16..<32), driverUUID: Array(32..<48),
            deviceLUID: Array(0..<8), deviceNodeMask: 1, deviceLUIDValid: true)),
    ], properties: props))
    var e = VenusEncoder()
    e.vkGetPhysicalDeviceProperties2Reply(reply)
    var d = VenusDecoder(e.bytes)
    do throws(VenusError) {
        let back = try d.vkGetPhysicalDeviceProperties2Reply()
        t.check(back == reply, "properties2 reply round trip")
        t.check(d.atEnd, "properties2 reply fully read")
    } catch { t.check(false, "properties2 round trip", error.description) }

    // Reply sizes for the reply stream: measure == encoded size.
    let size = VenusEncoder.measure { $0.vkGetPhysicalDeviceProperties2Reply(reply) }
    t.equal(size, e.bytes.count, "measure matches encoded reply size")

    var mem = VkPhysicalDeviceMemoryProperties(memoryTypeCount: 2, memoryHeapCount: 1)
    mem.memoryTypes = [VkMemoryType](repeating: VkMemoryType(), count: 32)
    mem.memoryTypes[0] = VkMemoryType(propertyFlags: .deviceLocal, heapIndex: 0)
    mem.memoryTypes[1] = VkMemoryType(propertyFlags: [.hostVisible, .hostCoherent, .hostCached], heapIndex: 0)
    mem.memoryHeaps = [VkMemoryHeap](repeating: VkMemoryHeap(), count: 16)
    mem.memoryHeaps[0] = VkMemoryHeap(size: 8 << 30, flags: .deviceLocal)
    let memReply = VkGetPhysicalDeviceMemoryProperties2Reply(pMemoryProperties: VkPhysicalDeviceMemoryProperties2(memoryProperties: mem))
    e = VenusEncoder()
    e.vkGetPhysicalDeviceMemoryProperties2Reply(memReply)
    d = VenusDecoder(e.bytes)
    do throws(VenusError) {
        t.check(try d.vkGetPhysicalDeviceMemoryProperties2Reply() == memReply, "memory properties round trip")
    } catch { t.check(false, "memory round trip", error.description) }

    let qf = VkGetPhysicalDeviceQueueFamilyProperties2Reply(pQueueFamilyPropertyCount: 2, pQueueFamilyProperties: [
        VkQueueFamilyProperties2(queueFamilyProperties: VkQueueFamilyProperties(queueFlags: [.graphics, .compute, .transfer],
            queueCount: 1, timestampValidBits: 64, minImageTransferGranularity: VkExtent3D(width: 1, height: 1, depth: 1))),
        VkQueueFamilyProperties2(queueFamilyProperties: VkQueueFamilyProperties(queueFlags: .transfer, queueCount: 2)),
    ])
    e = VenusEncoder()
    e.vkGetPhysicalDeviceQueueFamilyProperties2Reply(qf)
    d = VenusDecoder(e.bytes)
    do throws(VenusError) {
        t.check(try d.vkGetPhysicalDeviceQueueFamilyProperties2Reply() == qf, "queue families round trip")
    } catch { t.check(false, "queue family round trip", error.description) }

    let feats = VkGetPhysicalDeviceFeatures2Reply(pFeatures: VkPhysicalDeviceFeatures2(pNext: [
        .physicalDeviceVulkan13Features(VkPhysicalDeviceVulkan13Features(synchronization2: true, dynamicRendering: true)),
        .physicalDeviceTimelineSemaphoreFeatures(VkPhysicalDeviceTimelineSemaphoreFeatures(timelineSemaphore: true)),
    ], features: VkPhysicalDeviceFeatures(robustBufferAccess: true, shaderInt64: true, inheritedQueries: true)))
    e = VenusEncoder()
    e.vkGetPhysicalDeviceFeatures2Reply(feats)
    d = VenusDecoder(e.bytes)
    do throws(VenusError) {
        t.check(try d.vkGetPhysicalDeviceFeatures2Reply() == feats, "features2 round trip")
    } catch { t.check(false, "features2 round trip", error.description) }

    let ext = VkEnumerateDeviceExtensionPropertiesReply(result: .incomplete, pPropertyCount: 2, pProperties: [
        VkExtensionProperties(extensionName: "VK_KHR_timeline_semaphore", specVersion: 2),
        VkExtensionProperties(extensionName: "VK_EXT_external_memory_dma_buf", specVersion: 1),
    ])
    e = VenusEncoder()
    e.vkEnumerateDeviceExtensionPropertiesReply(ext)
    d = VenusDecoder(e.bytes)
    do throws(VenusError) {
        t.check(try d.vkEnumerateDeviceExtensionPropertiesReply() == ext, "extension properties round trip")
    } catch { t.check(false, "extension round trip", error.description) }

    // Commands in a row decode independently from one reply stream.
    e = VenusEncoder()
    e.vkCreateInstanceReply(VkCreateInstanceReply(result: .success, pInstance: vtInstance))
    e.vkGetSemaphoreCounterValueReply(VkGetSemaphoreCounterValueReply(result: .success, pValue: 99))
    e.vkDestroyInstanceReply()
    d = VenusDecoder(e.bytes)
    do throws(VenusError) {
        t.equal(try d.vkCreateInstanceReply().pInstance, vtInstance, "stream reply 1")
        t.equal(try d.vkGetSemaphoreCounterValueReply().pValue, 99, "stream reply 2")
        try d.vkDestroyInstanceReply()
        t.check(d.atEnd, "stream fully read")
    } catch { t.check(false, "reply stream", error.description) }
}

func venusEncoderTests(_ t: Tests) {
    t.section("encoder")
    // Count fields must match the arrays.
    var e = VenusEncoder()
    e.vkResetFences(device: vtDevice, fenceCount: 2, pFences: [vtFence])
    do throws(VenusError) { _ = try e.finish(); t.check(false, "count mismatch rejected") } catch {
        t.equal(error, .invalidArgument, "count mismatch is invalidArgument")
    }
    // A required array may not be NULL when its count is not 0 (the host
    // would mark the stream fatal).
    e = VenusEncoder()
    e.vkCmdPushConstants(commandBuffer: vtCmd, layout: vtLayout, stageFlags: .compute, offset: 0, size: 4, pValues: [])
    t.equal(e.error, .invalidArgument, "required array missing")
    // ... but optional ones may (pImmutableSamplers, query-mode outputs).
    e = VenusEncoder()
    e.vkEnumeratePhysicalDevices(instance: vtInstance, pPhysicalDeviceCount: 4)
    t.check(e.ok, "optional out array may be NULL")
    // Nested structs are checked too.
    e = VenusEncoder()
    e.vkCreateDevice(physicalDevice: vtPhys, pCreateInfo: VkDeviceCreateInfo(queueCreateInfoCount: 1, pQueueCreateInfos: [
        VkDeviceQueueCreateInfo(queueFamilyIndex: 0, queueCount: 2, pQueuePriorities: [1])]), pDevice: vtDevice)
    t.equal(e.error, .invalidArgument, "nested count mismatch")
    // Fixed-size arrays: too many elements is an error, fewer are zero-filled.
    e = VenusEncoder()
    VkPipelineColorBlendStateCreateInfo(blendConstants: [1, 2, 3, 4, 5]).venusEncode(&e)
    t.equal(e.error, .invalidArgument, "fixed array too long")
    e = VenusEncoder()
    VkPipelineColorBlendStateCreateInfo(blendConstants: [1]).venusEncode(&e)
    var full = VenusEncoder()
    VkPipelineColorBlendStateCreateInfo(blendConstants: [1, 0, 0, 0]).venusEncode(&full)
    t.equal(e.bytes, full.bytes, "fixed array zero-filled")
    // Strings: NULL vs empty vs padding.
    e = VenusEncoder()
    e.string(nil); e.string(""); e.string("abc"); e.string("abcd")
    t.equal(hex(e.bytes), "0000000000000000" + "0100000000000000" + "00000000" + "0400000000000000" + "61626300"
            + "0500000000000000" + "6162636400000000", "string encoding")
    e = VenusEncoder()
    e.fixedString("hi", size: 6)
    t.equal(hex(e.bytes), "0600000000000000" + "686900000000" + "0000", "fixed string")
    // Size limit: no write past it, sticky error.
    e = VenusEncoder(limit: 32)
    e.vkCreateInstance(pCreateInfo: VkInstanceCreateInfo(), pInstance: vtInstance)
    t.equal(e.error, .encoderFull, "limit reached")
    t.check(e.bytes.count <= 32, "nothing written past the limit")
    e.reset()
    e.vkCmdDispatch(commandBuffer: vtCmd, groupCountX: 1, groupCountY: 1, groupCountZ: 1)
    t.check(e.ok && e.bytes.count == 28, "reset encoder reusable")
    // Ignorable member: queue family indices only for concurrent sharing.
    var a = VenusEncoder(), b = VenusEncoder()
    VkBufferCreateInfo(size: 16, sharingMode: .exclusive, queueFamilyIndexCount: 2, pQueueFamilyIndices: [0, 1]).venusEncode(&a)
    VkBufferCreateInfo(size: 16, sharingMode: .exclusive, queueFamilyIndexCount: 2).venusEncode(&b)
    t.equal(a.bytes, b.bytes, "exclusive sharing ignores queue family indices")
    a = VenusEncoder()
    VkBufferCreateInfo(size: 16, sharingMode: .concurrent, queueFamilyIndexCount: 2, pQueueFamilyIndices: [0, 1]).venusEncode(&a)
    t.equal(a.bytes.count, b.bytes.count + 8, "concurrent sharing sends them")
    // Clear values: depth/stencil travel as color bits (Mesa's default tag).
    a = VenusEncoder()
    VkClearValue.depthStencil(VkClearDepthStencilValue(depth: 1, stencil: 3)).venusEncode(&a)
    t.equal(hex(a.bytes), "00000000" + "02000000" + "0400000000000000" + "0000803f" + "03000000" + "00000000" + "00000000",
            "clear value encoding")
}

func venusHostileTests(_ t: Tests, _ replies: [(String, [UInt8])]) {
    t.section("hostile replies")
    // Wrong command type.
    var e = VenusEncoder()
    e.vkDestroyInstanceReply()
    t.equal(venusDecodeError(e.bytes) { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateInstanceReply() },
            .wrongCommand(expected: VkCommandTypeEXT.vkCreateInstance.rawValue,
                          got: VkCommandTypeEXT.vkDestroyInstance.rawValue), "wrong command")
    // Huge array count.
    e = VenusEncoder()
    e.i32(VkCommandTypeEXT.vkEnumeratePhysicalDevices.rawValue)
    e.i32(0); e.pointer(true); e.u32(UInt32.max); e.u64(UInt64.max)
    t.equal(venusDecodeError(e.bytes) { (d: inout VenusDecoder) throws(VenusError) in try d.vkEnumeratePhysicalDevicesReply() },
            .limitExceeded, "huge array count")
    // Count within the cap but past the data.
    e = VenusEncoder()
    e.i32(VkCommandTypeEXT.vkEnumeratePhysicalDevices.rawValue)
    e.i32(0); e.pointer(true); e.u32(1000); e.u64(1000)
    t.equal(venusDecodeError(e.bytes) { (d: inout VenusDecoder) throws(VenusError) in try d.vkEnumeratePhysicalDevicesReply() },
            .truncated, "count past the data")
    // Array count disagrees with the count the host sent.
    e = VenusEncoder()
    e.vkEnumeratePhysicalDevicesReply(VkEnumeratePhysicalDevicesReply(pPhysicalDeviceCount: 3, pPhysicalDevices: [vtPhys]))
    t.equal(venusDecodeError(e.bytes) { (d: inout VenusDecoder) throws(VenusError) in try d.vkEnumeratePhysicalDevicesReply() },
            .countMismatch, "count mismatch")
    // Fixed array longer than its declared size.
    e = VenusEncoder()
    e.i32(VkCommandTypeEXT.vkGetPhysicalDeviceMemoryProperties.rawValue)
    e.pointer(true); e.u32(1); e.arraySize(33)
    for _ in 0..<40 { e.u64(0) }
    t.equal(venusDecodeError(e.bytes) { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceMemoryPropertiesReply() },
            .limitExceeded, "fixed array too long")
    // Over-long fixed string.
    e = VenusEncoder()
    e.i32(VkCommandTypeEXT.vkEnumerateDeviceExtensionProperties.rawValue)
    e.i32(0); e.pointer(true); e.u32(1); e.arraySize(1); e.arraySize(300); e.padded([UInt8](repeating: 0x41, count: 300)); e.u32(1)
    t.equal(venusDecodeError(e.bytes) { (d: inout VenusDecoder) throws(VenusError) in try d.vkEnumerateDeviceExtensionPropertiesReply() },
            .limitExceeded, "fixed string too long")
    // pNext chain: unknown sType, and a chain longer than the cap.
    e = VenusEncoder()
    e.i32(VkCommandTypeEXT.vkGetBufferMemoryRequirements2.rawValue)
    e.pointer(true); e.i32(VkStructureType.memoryRequirements2.rawValue)
    e.pointer(true); e.i32(12345); e.pointer(false)
    for _ in 0..<8 { e.u64(0) }
    t.equal(venusDecodeError(e.bytes) { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetBufferMemoryRequirements2Reply() },
            .unknownStructType(12345), "unknown chain struct")
    e = VenusEncoder()
    e.i32(VkCommandTypeEXT.vkGetBufferMemoryRequirements2.rawValue)
    e.pointer(true); e.i32(VkStructureType.memoryRequirements2.rawValue)
    for _ in 0..<100 { e.pointer(true); e.i32(VkStructureType.memoryDedicatedRequirements.rawValue) }
    e.pointer(false)
    t.equal(venusDecodeError(e.bytes) { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetBufferMemoryRequirements2Reply() },
            .limitExceeded, "chain too long")
    // A struct with no known extensions must get an empty chain back.
    e = VenusEncoder()
    e.i32(VkCommandTypeEXT.vkGetPhysicalDeviceQueueFamilyProperties2.rawValue)
    e.pointer(true); e.u32(1); e.arraySize(1)
    e.i32(VkStructureType.queueFamilyProperties2.rawValue); e.pointer(true); e.i32(77); e.pointer(false)
    for _ in 0..<8 { e.u32(0) }
    t.equal(venusDecodeError(e.bytes) { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceQueueFamilyProperties2Reply() },
            .unknownStructType(77), "unexpected chain")
    // Wrong sType for an out struct.
    e = VenusEncoder()
    e.i32(VkCommandTypeEXT.vkGetPhysicalDeviceProperties2.rawValue)
    e.pointer(true); e.i32(5)
    t.equal(venusDecodeError(e.bytes) { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceProperties2Reply() },
            .wrongStructType(expected: VkStructureType.physicalDeviceProperties2.rawValue, got: 5), "wrong sType")
    // Limits are adjustable.
    e = VenusEncoder()
    e.vkEnumeratePhysicalDevicesReply(VkEnumeratePhysicalDevicesReply(pPhysicalDeviceCount: 3,
        pPhysicalDevices: [vtPhys, vtPhys, vtPhys]))
    var small = VenusLimits()
    small.maxArrayCount = 2
    var d = VenusDecoder(e.bytes, limits: small)
    do throws(VenusError) { _ = try d.vkEnumeratePhysicalDevicesReply(); t.check(false, "small limit") } catch {
        t.equal(error, .limitExceeded, "array cap applies")
    }

    t.section("fuzz")
    let corpus = venusTestCorpus()
    var seeds: [[UInt8]] = []
    for (_, b) in replies { seeds.append(b) }
    var decoded = 0
    t.fuzz("replies", seeds: seeds, iterations: 3000) { bytes in
        // Try the decoder of the command named by the first word and a few
        // others; none may trap, and the decoders bound their allocations.
        var d = VenusDecoder(bytes)
        let type = (try? d.i32()) ?? -1
        for c in corpus.cases where venusTypeOf(c.command) == type {
            if c.reply(bytes).error == nil { decoded += 1 }
        }
    }
    t.check(decoded > 0, "fuzzed replies sometimes still decode", "\(decoded)")
    // Random bytes into every decoder.
    var rng = TestRandom(seed: 0x76656e7573)
    for _ in 0..<300 {
        var b: [UInt8] = []
        for _ in 0..<rng.below(256) { b.append(UInt8(truncatingIfNeeded: rng.next())) }
        for c in corpus.cases {
            var x = b
            let ty = venusTypeOf(c.command)
            if x.count >= 4 {
                x[0] = UInt8(truncatingIfNeeded: ty); x[1] = UInt8(truncatingIfNeeded: ty >> 8); x[2] = 0; x[3] = 0
            }
            _ = c.reply(x)
        }
    }
    t.check(true, "random replies never trap")
}

/// The VkCommandTypeEXT at the start of an encoded command.
func venusTypeOf(_ command: [UInt8]) -> Int32 {
    var d = VenusDecoder(command)
    return (try? d.i32()) ?? -1
}

/// The usage example in SDK.md section 7 (kept compiling here).
func venusSDKExample(_ t: Tests) {
    t.section("sdk example")
    var enc = VenusEncoder(limit: 1 << 20)
    enc.vkCreateInstance(commandFlags: .generateReply,
        pCreateInfo: VkInstanceCreateInfo(
            pApplicationInfo: VkApplicationInfo(pApplicationName: "vkinfo", apiVersion: 0x40_3000),
            enabledExtensionCount: 1, ppEnabledExtensionNames: ["VK_EXT_command_serialization"]),
        pInstance: VkInstance(1))
    let template = VkPhysicalDeviceProperties2(pNext: [
        .physicalDeviceVulkan12Properties(VkPhysicalDeviceVulkan12Properties()),
        .physicalDeviceDriverProperties(VkPhysicalDeviceDriverProperties())])
    enc.vkGetPhysicalDeviceProperties2(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(2),
                                       pProperties: template)
    do throws(VenusError) { t.check(!(try enc.finish()).isEmpty, "example encodes") } catch {
        t.check(false, "example encodes", error.description)
    }
    let size = VenusEncoder.measure { $0.vkGetPhysicalDeviceProperties2Reply(
        VkGetPhysicalDeviceProperties2Reply(pProperties: template)) }
    // A host reply for that template, then the decode side of the example.
    var host = VenusEncoder()
    host.vkCreateInstanceReply(VkCreateInstanceReply(result: .success, pInstance: VkInstance(1)))
    let before = host.bytes.count
    var filled = template
    filled.pNext[1] = .physicalDeviceDriverProperties(VkPhysicalDeviceDriverProperties(driverName: "venus"))
    host.vkGetPhysicalDeviceProperties2Reply(VkGetPhysicalDeviceProperties2Reply(pProperties: filled))
    t.equal(host.bytes.count - before, size, "template reply size is the host reply size")
    var dec = VenusDecoder(host.bytes)
    do throws(VenusError) {
        let inst = try dec.vkCreateInstanceReply()
        t.equal(inst.pInstance, VkInstance(1), "example instance")
        let props = try dec.vkGetPhysicalDeviceProperties2Reply().pProperties
        var name = ""
        for n in props?.pNext ?? [] { if case .physicalDeviceDriverProperties(let d) = n { name = d.driverName } }
        t.equal(name, "venus", "example driver name")
    } catch { t.check(false, "example decodes", error.description) }
}
