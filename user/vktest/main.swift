// /bin/vktest: lib/vk on the Venus host, one check per VK7 step
// (VENUS_ROADMAP.md). Prints "vktest: <step>: ok (...)" or
// "vktest: <step>: FAIL ...", then a summary; exit status 1 on any failure,
// 2 without a Venus GPU.
//
//   vktest [--device N] [--trace] [step ...]      default: all
//
//   instance     physical device: API 1.3, features, memory types, queues
//   device       device + queue: empty submits with fences (kernel-fence
//                waits), reset and resubmit, waitIdle
//   memory       host-visible memory: map (blob = VkDeviceMemory id), write,
//                read; device-local memory
//   resources    buffers bound at an offset, images, views, samplers
//   commands     copies, fills, updates, barriers, a cleared image read back
//   descriptors  set layouts, pools, sets, updates, frees, pipeline layouts
//   compute      spvComputeFillShader: data[i] == i*3 + seed, read back
//   mandelbrot   spvMandelbrotShader 256x256, checksum
//   triangle     spvTriangle* with dynamic rendering: clear + draw, read back
//                and compared with the interpolated vertex colors
//   sync         timeline semaphores (CPU and queue signal/wait), binary
//                semaphores between submits, fences
//
// Each step frees what it made; the device's leak report must stay empty.

typealias Dev = VKDevice<VKWiffer>

var passed = 0
var failed = 0
var problems: [String] = []

func check(_ ok: Bool, _ what: String) {
    if !ok { problems.append(what) }
}

func step(_ name: String, _ dev: Dev, _ body: () throws(VKError) -> String) {
    problems = []
    let before = dev.leaks
    let t0 = Time.nanoseconds
    var detail = ""
    do throws(VKError) {
        detail = try body()
    } catch {
        problems.append("\(error)")
    }
    let after = dev.leaks
    if after != before {
        var s = "leaked:"
        for l in after { s += " \(l.count) \(l.kind.name)" }
        problems.append(s)
    }
    let ms = (Time.nanoseconds - t0) / 1_000_000
    if problems.isEmpty {
        passed += 1
        print("vktest: \(name): ok (\(detail)\(detail.isEmpty ? "" : ", ")\(ms) ms)")
    } else {
        failed += 1
        print("vktest: \(name): FAIL " + problems.joined(separator: "; "))
    }
}

func hex(_ v: UInt32) -> String { "0x" + String(v, radix: 16) }
func rgba(_ p: (Int, Int, Int, Int)) -> String { "(\(p.0),\(p.1),\(p.2),\(p.3))" }
func rgb(_ p: (Int, Int, Int)) -> String { "(\(p.0),\(p.1),\(p.2))" }

/// Record, submit with a fence, wait (kernel fence), free.
func runOnce(_ dev: Dev, _ pool: VKCommandPool<VKWiffer>, _ record: (VKCommandBuffer<VKWiffer>) -> Void) throws(VKError) {
    let cmd = try pool.allocate()
    defer { cmd.free() }
    try cmd.begin()
    record(cmd)
    try cmd.end()
    let fence = try dev.createFence()
    defer { fence.destroy() }
    try dev.queue.submit(cmd, fence: fence)
    check(try fence.wait(timeoutNanoseconds: 10_000_000_000), "fence wait timed out")
}

func flagNames(_ f: VkMemoryPropertyFlags) -> String {
    var s: [String] = []
    if f.contains(.deviceLocal) { s.append("DL") }
    if f.contains(.hostVisible) { s.append("HV") }
    if f.contains(.hostCoherent) { s.append("HC") }
    if f.contains(.hostCached) { s.append("CA") }
    return s.isEmpty ? "-" : s.joined(separator: "|")
}

// MARK: - Steps

func stepInstance(_ inst: VKInstance<VKWiffer>, _ pd: VKPhysicalDevice<VKWiffer>) throws(VKError) -> String {
    let v = try inst.version()
    check(v >= vkMakeVersion(1, 3), "instance version \(vkVersionString(v)) below 1.3")
    check(pd.apiVersion >= vkMakeVersion(1, 3), "device API \(vkVersionString(pd.apiVersion)) below 1.3")
    check(pd.features.synchronization2 && pd.features.dynamicRendering, "no synchronization2/dynamicRendering")
    check(!pd.memoryProperties.memoryTypes.isEmpty, "no memory types")
    check(pd.queueFamily(with: [.graphics, .compute]) != nil, "no graphics+compute queue family")
    var types: [String] = []
    for u in [VKMemoryUsage.deviceLocal, .upload, .readback] {
        guard let t = pd.memoryType(for: u) else { check(false, "no memory type for \(u)"); continue }
        types.append("\(t):\(flagNames(pd.memoryProperties.memoryTypes[Int(t)].propertyFlags))")
    }
    let fp = try pd.formatProperties(.r8g8b8a8Unorm)
    check(fp.optimalTilingFeatures.rawValue & 0x80 != 0, "RGBA8 not a color attachment") // COLOR_ATTACHMENT_BIT
    return "API \(vkVersionString(pd.apiVersion)), timeline \(pd.features.timelineSemaphore), types dl/up/rb \(types.joined(separator: " "))"
}

func stepDevice(_ dev: Dev, _ pool: VKCommandPool<VKWiffer>) throws(VKError) -> String {
    let fencedBefore = dev.queue.fencedSubmits
    let cmd = try pool.allocate()
    defer { cmd.free() }
    try cmd.begin(oneTimeSubmit: false)
    try cmd.end()
    let fence = try dev.createFence()
    defer { fence.destroy() }
    for round in 0..<3 {
        try dev.queue.submit(cmd, fence: fence)
        let t0 = Time.nanoseconds
        check(try fence.wait(timeoutNanoseconds: 5_000_000_000), "round \(round): fence wait timed out")
        check(Time.nanoseconds - t0 < 5_000_000_000, "round \(round): slow fence")
        check(try fence.status(), "round \(round): status after wait")
        try fence.reset()
    }
    let signaled = try dev.createFence(signaled: true)
    check(try signaled.wait(timeoutNanoseconds: 0), "a fence created signaled")
    signaled.destroy()
    try dev.queue.waitIdle()
    try dev.waitIdle()
    let fenced = dev.queue.fencedSubmits - fencedBefore
    check(fenced == 5, "kernel fences: \(fenced) of 5 (fallbacks \(dev.queue.unfencedFallbacks))")
    return "queue family \(dev.queueFamily), fence ring \(dev.queue.fenceRing), \(fenced) kernel-fenced waits"
}

func stepMemory(_ dev: Dev) throws(VKError) -> String {
    let pd = dev.physicalDevice
    var out: [String] = []
    for u in [VKMemoryUsage.upload, .readback] {
        guard let t = pd.memoryType(for: u) else { check(false, "no type for \(u)"); continue }
        let m = try dev.allocateMemory(size: 1 << 20, typeIndex: t)
        defer { m.free() }
        let p = try m.map()
        let words = Int(m.size / 4)
        for i in 0..<words { p.storeBytes(of: UInt32(truncatingIfNeeded: i &* 2654435761), toByteOffset: i * 4, as: UInt32.self) }
        m.flush()
        m.invalidate()
        var bad = 0
        for i in 0..<words where p.load(fromByteOffset: i * 4, as: UInt32.self) != UInt32(truncatingIfNeeded: i &* 2654435761) { bad += 1 }
        check(bad == 0, "\(u): \(bad) words differ")
        check(try m.map() == p, "\(u): stable mapping")
        out.append("type \(t) 1 MiB mapped")
    }
    if let t = pd.memoryType(for: .deviceLocal) {
        let m = try dev.allocateMemory(size: 1 << 20, typeIndex: t)
        if !m.isHostVisible {
            check((try? m.map()) == nil, "device-local memory mapped")
        }
        m.free()
        out.append("device-local type \(t)")
    }
    return out.joined(separator: ", ")
}

func stepResources(_ dev: Dev) throws(VKError) -> String {
    // Two buffers in one allocation, the second at an aligned offset.
    let a = try dev.createBuffer(VKBufferCreateInfo(size: 1000, usage: [.storageBuffer, .transferDst]))
    let b = try dev.createBuffer(VKBufferCreateInfo(size: 3000, usage: [.uniformBuffer, .transferSrc]))
    defer { a.destroy(); b.destroy() }
    let align = max(a.requirements.alignment, b.requirements.alignment, 1)
    let offset = (a.requirements.size + align - 1) / align * align
    guard let t = dev.physicalDevice.memoryType(for: .upload, typeBits: a.requirements.memoryTypeBits & b.requirements.memoryTypeBits)
    else { check(false, "no shared memory type"); return "" }
    let mem = try dev.allocateMemory(size: offset + b.requirements.size, typeIndex: t)
    defer { mem.free() }
    try a.bind(mem, offset: 0)
    try b.bind(mem, offset: offset)
    try b.write([9, 8, 7, 6], at: 0)
    check(try mem.map().load(fromByteOffset: Int(offset), as: UInt32.self) == 0x0607_0809, "buffer b at its offset")
    check((try? a.bind(mem, offset: 0)) == nil, "second bind refused")

    let img = try dev.createImage(VKImageCreateInfo(format: .r8g8b8a8Unorm, width: 128, height: 64,
                                                    usage: [.sampled, .transferDst]))
    defer { img.destroy() }
    let view = try img.createView()
    let sampler = try dev.createSampler(filter: .nearest, addressMode: .repeat)
    view.destroy()
    sampler.destroy()
    var depthInfo = VKImageCreateInfo(format: .d32Sfloat, width: 64, height: 64, usage: .depthStencilAttachment)
    depthInfo.memory = .deviceLocal
    let depth = try dev.createImage(depthInfo)
    let dview = try depth.createView()
    dview.destroy()
    depth.destroy()
    return "buffers \(a.requirements.size)+\(b.requirements.size) B at offset \(offset), image \(img.requirements.size) B, depth image"
}

func stepCommands(_ dev: Dev, _ pool: VKCommandPool<VKWiffer>) throws(VKError) -> String {
    let n = 16384
    let upload = try dev.createBuffer(size: UInt64(n * 4), usage: .transferSrc, memory: .upload)
    let gpu = try dev.createBuffer(size: UInt64(n * 4), usage: [.transferSrc, .transferDst], memory: .deviceLocal)
    let readback = try dev.createBuffer(size: UInt64(n * 4), usage: .transferDst, memory: .readback)
    defer { upload.destroy(); gpu.destroy(); readback.destroy() }
    var words: [UInt32] = []
    for i in 0..<n { words.append(UInt32(i) ^ 0xA5A5_0000) }
    try upload.write(vkBytes(words))
    // Clear target: 8x8 RGBA8 image.
    let img = try dev.createImage(VKImageCreateInfo(format: .r8g8b8a8Unorm, width: 8, height: 8,
                                                    usage: [.transferSrc, .transferDst]))
    let imgOut = try dev.createBuffer(size: 8 * 8 * 4, usage: .transferDst, memory: .readback)
    defer { img.destroy(); imgOut.destroy() }
    try runOnce(dev, pool) { c in
        c.copyBuffer(upload, to: gpu)
        c.barrier(buffers: [VKBufferBarrier(gpu, srcStages: .copy, srcAccess: .transferWrite,
                                            dstStages: [.copy, .clear], dstAccess: [.transferRead, .transferWrite])])
        c.fillBuffer(gpu, offset: 1024, size: 64, data: 0x1111_2222)
        c.updateBuffer(gpu, offset: 4096, bytes: vkBytes([UInt32(0xCAFE_F00D), 0xDEAD_BEEF]))
        c.barrier(buffers: [VKBufferBarrier(gpu, srcStages: [.copy, .clear], srcAccess: .transferWrite,
                                            dstStages: .copy, dstAccess: .transferRead)])
        c.copyBuffer(gpu, to: readback)
        c.imageBarrier(img, from: .undefined, to: .transferDstOptimal, srcStages: .topOfPipe, srcAccess: [],
                       dstStages: .clear, dstAccess: .transferWrite)
        c.clearColorImage(img, color: .float32(1, 0.2, 0, 1))
        c.imageBarrier(img, from: .transferDstOptimal, to: .transferSrcOptimal, srcStages: .clear,
                       srcAccess: .transferWrite, dstStages: .copy, dstAccess: .transferRead)
        c.copyImageToBuffer(img, to: imgOut)
        c.memoryBarrier(srcStages: .copy, srcAccess: .transferWrite, dstStages: .host, dstAccess: .hostRead)
    }
    let p = try readback.map()
    var bad = 0
    for i in 0..<n {
        var want = words[i]
        if i >= 256 && i < 272 { want = 0x1111_2222 }
        if i == 1024 { want = 0xCAFE_F00D }
        if i == 1025 { want = 0xDEAD_BEEF }
        if p.load(fromByteOffset: i * 4, as: UInt32.self) != want {
            if bad < 3 { check(false, "word \(i): \(hex(p.load(fromByteOffset: i * 4, as: UInt32.self))) want \(hex(want))") }
            bad += 1
        }
    }
    check(bad == 0, "\(bad) words wrong after copy/fill/update")
    let q = try imgOut.read(count: 256)
    var badPix = 0
    for i in 0..<64 where !(q[i * 4] == 255 && q[i * 4 + 1] == 51 && q[i * 4 + 2] == 0 && q[i * 4 + 3] == 255) { badPix += 1 }
    check(badPix == 0, "\(badPix) cleared pixels wrong (first \(q[0]),\(q[1]),\(q[2]),\(q[3]))")
    return "\(n * 4) B copied/filled/updated, 8x8 clear read back"
}

func stepDescriptors(_ dev: Dev) throws(VKError) -> String {
    let layout = try dev.createDescriptorSetLayout([
        VKDescriptorBinding(0, .storageBuffer, stages: .compute),
        VKDescriptorBinding(1, .uniformBuffer, stages: [.vertex, .fragment]),
        VKDescriptorBinding(2, .combinedImageSampler, stages: .fragment)])
    let pool = try dev.createDescriptorPool(maxSets: 2, sizes: [
        VkDescriptorPoolSize(type: .storageBuffer, descriptorCount: 2),
        VkDescriptorPoolSize(type: .uniformBuffer, descriptorCount: 2),
        VkDescriptorPoolSize(type: .combinedImageSampler, descriptorCount: 2)])
    let buf = try dev.createBuffer(size: 256, usage: [.storageBuffer, .uniformBuffer], memory: .upload)
    let img = try dev.createImage(VKImageCreateInfo(format: .r8g8b8a8Unorm, width: 4, height: 4, usage: .sampled))
    let view = try img.createView()
    let sampler = try dev.createSampler()
    let s1 = try pool.allocate(layout)
    let s2 = try pool.allocate(layout)
    // A third set doesn't fit the pool.
    let third = (try? pool.allocate(layout)) == nil
    try dev.updateDescriptorSets([
        VKDescriptorWrite(set: s1, binding: 0, type: .storageBuffer, .buffer(buf, offset: 0, range: 128)),
        VKDescriptorWrite(set: s1, binding: 1, type: .uniformBuffer, .buffer(buf, offset: 0, range: vkWholeSize)),
        VKDescriptorWrite(set: s1, binding: 2, type: .combinedImageSampler,
                          .image(view, layout: .shaderReadOnlyOptimal, sampler: sampler))])
    try s2.write(binding: 0, buffer: buf)
    s2.free()
    try pool.reset()
    check(s1.destroyed, "reset frees sets")
    let s3 = try pool.allocate(layout)
    let pl = try dev.createPipelineLayout(setLayouts: [layout, layout],
                                          pushConstants: [VkPushConstantRange(stageFlags: .compute, offset: 0, size: 16)])
    try dev.waitIdle()   // the host took all of it (a bad stream would be fatal)
    s3.free()
    pl.destroy()
    pool.destroy()
    layout.destroy()
    sampler.destroy()
    view.destroy()
    img.destroy()
    buf.destroy()
    return "3 bindings, 2 sets + pool exhaustion \(third ? "refused" : "NOT refused"), reset, 2-set pipeline layout"
}

func stepCompute(_ dev: Dev, _ pool: VKCommandPool<VKWiffer>) throws(VKError) -> String {
    let count = 100_003
    let seed: UInt32 = 0x5EED
    let slack = 64
    let size = UInt64((count + slack) * 4)
    let code = spvComputeFillShader()
    check(!code.isEmpty, "spvComputeFillShader built")
    let shader = try dev.createShaderModule(code: code)
    let layout = try dev.createDescriptorSetLayout([VKDescriptorBinding(0, .storageBuffer, stages: .compute)])
    let pl = try dev.createPipelineLayout(setLayouts: [layout],
                                          pushConstants: [VkPushConstantRange(stageFlags: .compute, offset: 0, size: 8)])
    let pipe = try dev.createComputePipeline(layout: pl, shader: shader)
    shader.destroy()   // fine once the pipeline exists
    let dpool = try dev.createDescriptorPool(maxSets: 1, sizes: [VkDescriptorPoolSize(type: .storageBuffer, descriptorCount: 1)])
    let set = try dpool.allocate(layout)
    let data = try dev.createBuffer(size: size, usage: [.storageBuffer, .transferSrc, .transferDst], memory: .deviceLocal)
    let readback = try dev.createBuffer(size: size, usage: .transferDst, memory: .readback)
    defer {
        readback.destroy(); data.destroy(); dpool.destroy(); pipe.destroy(); pl.destroy(); layout.destroy()
    }
    try set.write(binding: 0, buffer: data)
    let groups = UInt32((count + 63) / 64)
    let t0 = Time.nanoseconds
    try runOnce(dev, pool) { c in
        c.fillBuffer(data, data: 0xDEAD_BEEF)
        c.barrier(buffers: [VKBufferBarrier(data, srcStages: .clear, srcAccess: .transferWrite,
                                            dstStages: .computeShader, dstAccess: [.shaderStorageRead, .shaderStorageWrite])])
        c.bindPipeline(pipe)
        c.bindDescriptorSets([set], for: pipe)
        c.pushConstants(pl, stages: .compute, words: [UInt32(count), seed])
        c.dispatch(groups)
        c.barrier(buffers: [VKBufferBarrier(data, srcStages: .computeShader, srcAccess: .shaderStorageWrite,
                                            dstStages: .copy, dstAccess: .transferRead)])
        c.copyBuffer(data, to: readback)
        c.memoryBarrier(srcStages: .copy, srcAccess: .transferWrite, dstStages: .host, dstAccess: .hostRead)
    }
    let gpuMs = (Time.nanoseconds - t0) / 1_000_000
    let p = try readback.map()
    var bad = 0
    for i in 0..<(count + slack) {
        let got = p.load(fromByteOffset: i * 4, as: UInt32.self)
        let want = i < count ? UInt32(truncatingIfNeeded: i &* 3) &+ seed : 0xDEAD_BEEF
        if got != want {
            if bad < 3 { check(false, "data[\(i)] = \(hex(got)), want \(hex(want))") }
            bad += 1
        }
    }
    check(bad == 0, "\(bad) of \(count + slack) words wrong")
    return "\(count) words = i*3+\(hex(seed)) in \(groups) groups (\(gpuMs) ms), \(slack) sentinels intact"
}

/// FNV-1a over 32-bit words.
func fnv(_ p: UnsafeMutableRawPointer, words: Int) -> UInt32 {
    var h: UInt32 = 0x811C_9DC5
    for i in 0..<words {
        let w = p.load(fromByteOffset: i * 4, as: UInt32.self)
        for k in 0..<4 { h = (h ^ ((w >> UInt32(8 * k)) & 0xFF)) &* 0x0100_0193 }
    }
    return h
}

func stepMandelbrot(_ dev: Dev, _ pool: VKCommandPool<VKWiffer>) throws(VKError) -> String {
    let w = 256, h = 256
    let shader = try dev.createShaderModule(code: spvMandelbrotShader())
    let layout = try dev.createDescriptorSetLayout([VKDescriptorBinding(0, .storageBuffer, stages: .compute)])
    let pl = try dev.createPipelineLayout(setLayouts: [layout],
                                          pushConstants: [VkPushConstantRange(stageFlags: .compute, offset: 0, size: 24)])
    let pipe = try dev.createComputePipeline(layout: pl, shader: shader)
    let dpool = try dev.createDescriptorPool(maxSets: 1, sizes: [VkDescriptorPoolSize(type: .storageBuffer, descriptorCount: 1)])
    let set = try dpool.allocate(layout)
    let pixels = try dev.createBuffer(size: UInt64(w * h * 4), usage: .storageBuffer, memory: .readback)
    defer { pixels.destroy(); dpool.destroy(); pipe.destroy(); pl.destroy(); layout.destroy(); shader.destroy() }
    try set.write(binding: 0, buffer: pixels)
    let scale = Float(3) / Float(w)
    let push: [UInt32] = [UInt32(w), UInt32(h), Float(-0.5).bitPattern, Float(0).bitPattern, scale.bitPattern, 256]
    try runOnce(dev, pool) { c in
        c.bindPipeline(pipe)
        c.bindDescriptorSets([set], for: pipe)
        c.pushConstants(pl, stages: .compute, words: push)
        c.dispatch(UInt32(w / 8), UInt32(h / 8))
        c.memoryBarrier(srcStages: .computeShader, srcAccess: .shaderStorageWrite, dstStages: .host, dstAccess: .hostRead)
    }
    let p = try pixels.map()
    var inside = 0
    for i in 0..<(w * h) where p.load(fromByteOffset: i * 4, as: UInt32.self) == 0 { inside += 1 }
    let center = p.load(fromByteOffset: ((h / 2) * w + w / 2) * 4, as: UInt32.self)
    let corner = p.load(fromByteOffset: 0, as: UInt32.self)
    check(center == 0, "center (-0.5, 0) is in the set: got \(hex(center))")
    check(corner != 0 && corner & 0xFF00_0000 == 0, "corner (-2, -1.5) escapes: got \(hex(corner))")
    let pct = inside * 1000 / (w * h)
    check(pct >= 100 && pct <= 250, "inside fraction \(pct)/1000 (the set covers ~17% of the view)")
    return "\(w)x\(h), \(pct)/1000 inside, checksum \(hex(fnv(p, words: w * h)))"
}

func stepTriangle(_ dev: Dev, _ pool: VKCommandPool<VKWiffer>) throws(VKError) -> String {
    let w = 64, h = 64
    let format = VkFormat.r8g8b8a8Unorm
    let image = try dev.createImage(VKImageCreateInfo(format: format, width: UInt32(w), height: UInt32(h),
                                                      usage: [.colorAttachment, .transferSrc]))
    let view = try image.createView()
    let out = try dev.createBuffer(size: UInt64(w * h * 4), usage: .transferDst, memory: .readback)
    let vs = try dev.createShaderModule(code: spvTriangleVertexShader())
    let fs = try dev.createShaderModule(code: spvTriangleFragmentShader())
    let pl = try dev.createPipelineLayout()
    let pipe = try dev.createGraphicsPipeline(VKGraphicsPipelineDesc(layout: pl, vertexShader: vs, fragmentShader: fs,
                                                                    colorFormats: [format]))
    defer { pipe.destroy(); pl.destroy(); fs.destroy(); vs.destroy(); out.destroy(); view.destroy(); image.destroy() }
    try runOnce(dev, pool) { c in
        c.imageBarrier(image, from: .undefined, to: .colorAttachmentOptimal, srcStages: .topOfPipe, srcAccess: [],
                       dstStages: .colorAttachmentOutput, dstAccess: .colorAttachmentWrite)
        c.beginRendering(color: [VKColorAttachment(view, clear: .float32(0, 0.2, 0.4, 1))])
        c.setViewportAndScissor(width: UInt32(w), height: UInt32(h))
        c.bindPipeline(pipe)
        c.draw(vertexCount: 3)
        c.endRendering()
        c.imageBarrier(image, from: .colorAttachmentOptimal, to: .transferSrcOptimal,
                       srcStages: .colorAttachmentOutput, srcAccess: .colorAttachmentWrite,
                       dstStages: .copy, dstAccess: .transferRead)
        c.copyImageToBuffer(image, to: out)
        c.memoryBarrier(srcStages: .copy, srcAccess: .transferWrite, dstStages: .host, dstAccess: .hostRead)
    }
    let px = try out.read(count: w * h * 4)
    func pixel(_ x: Int, _ y: Int) -> (Int, Int, Int, Int) {
        let o = (y * w + x) * 4
        return (Int(px[o]), Int(px[o + 1]), Int(px[o + 2]), Int(px[o + 3]))
    }
    let clear = (0, 51, 102, 255)
    for (x, y) in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)] {
        let p = pixel(x, y)
        check(p == clear, "corner \(x),\(y) is \(rgba(p)), want the clear color \(rgba(clear))")
    }
    // Vertices in pixels (NDC (0,-0.5) red, (0.5,0.5) green, (-0.5,0.5) blue;
    // Vulkan's y points down).
    let vx: [Float] = [Float(w) * 0.5, Float(w) * 0.75, Float(w) * 0.25]
    let vy: [Float] = [Float(h) * 0.25, Float(h) * 0.75, Float(h) * 0.75]
    func edge(_ ax: Float, _ ay: Float, _ bx: Float, _ by: Float, _ px: Float, _ py: Float) -> Float {
        (bx - ax) * (py - ay) - (by - ay) * (px - ax)
    }
    let area = edge(vx[0], vy[0], vx[1], vy[1], vx[2], vy[2])
    var inside = 0, outside = 0, wrongIn = 0, wrongOut = 0, maxErr = 0
    for y in 0..<h {
        for x in 0..<w {
            let cx = Float(x) + 0.5, cy = Float(y) + 0.5
            let b0 = edge(vx[1], vy[1], vx[2], vy[2], cx, cy) / area
            let b1 = edge(vx[2], vy[2], vx[0], vy[0], cx, cy) / area
            let b2 = edge(vx[0], vy[0], vx[1], vy[1], cx, cy) / area
            let p = pixel(x, y)
            if b0 > 0.03 && b1 > 0.03 && b2 > 0.03 {
                inside += 1
                let want = (Int((b0 * 255).rounded()), Int((b1 * 255).rounded()), Int((b2 * 255).rounded()))
                let err = max(abs(p.0 - want.0), abs(p.1 - want.1), abs(p.2 - want.2))
                maxErr = max(maxErr, err)
                if err > 6 || p.3 != 255 {
                    if wrongIn < 3 { check(false, "pixel \(x),\(y) is \(rgba(p)), want about \(rgb(want))") }
                    wrongIn += 1
                }
            } else if b0 < -0.03 || b1 < -0.03 || b2 < -0.03 {
                outside += 1
                if p != clear {
                    if wrongOut < 3 { check(false, "pixel \(x),\(y) outside is \(rgba(p))") }
                    wrongOut += 1
                }
            }
        }
    }
    check(wrongIn == 0 && wrongOut == 0, "\(wrongIn) inside and \(wrongOut) outside pixels wrong")
    check(inside > 400 && outside > 2000, "pixel counts \(inside) inside, \(outside) outside")
    // Near each vertex its own color dominates; the centroid is gray.
    let top = pixel(32, 18), right = pixel(45, 46), left = pixel(18, 46), mid = pixel(32, 37)
    check(top.0 > 200 && top.1 < 40 && top.2 < 40, "near the top vertex: red, got \(rgba(top))")
    check(right.1 > 150 && right.0 < 60, "near the right vertex: green, got \(rgba(right))")
    check(left.2 > 150 && left.0 < 60, "near the left vertex: blue, got \(rgba(left))")
    check(abs(mid.0 - 85) < 20 && abs(mid.1 - 85) < 20 && abs(mid.2 - 85) < 20, "centroid gray, got \(rgba(mid))")
    return "\(w)x\(h) RGBA8: corners clear, \(inside) inside pixels within \(maxErr) of the interpolated colors, \(outside) outside clear"
}

func stepSync(_ dev: Dev, _ pool: VKCommandPool<VKWiffer>) throws(VKError) -> String {
    var notes: [String] = []
    let cmd = try pool.allocate()
    defer { cmd.free() }
    try cmd.begin(oneTimeSubmit: false)
    try cmd.end()
    let fence = try dev.createFence()
    defer { fence.destroy() }
    if dev.enabled.timelineSemaphore {
        let tl = try dev.createSemaphore(timeline: true, initialValue: 0)
        defer { tl.destroy() }
        check(try tl.value() == 0, "timeline starts at 0")
        try tl.signal(1)
        check(try tl.value() == 1, "CPU signal to 1")
        // The queue waits for 1 and signals 2.
        try dev.queue.submit(cmd, waits: [VKSemaphoreSubmit(tl, value: 1)], signals: [VKSemaphoreSubmit(tl, value: 2)],
                             fence: fence)
        check(try fence.wait(timeoutNanoseconds: 5_000_000_000), "fence after a timeline wait/signal")
        check(try tl.wait(2, timeoutNanoseconds: 5_000_000_000), "timeline reached 2")
        try fence.reset()
        // A submit that waits for a value the CPU signals later.
        try dev.queue.submit(cmd, waits: [VKSemaphoreSubmit(tl, value: 3)], signals: [VKSemaphoreSubmit(tl, value: 4)])
        check(!(try tl.wait(4, timeoutNanoseconds: 20_000_000)), "the queue waits for the CPU's signal")
        try tl.signal(3)
        check(try tl.wait(4, timeoutNanoseconds: 5_000_000_000), "then reaches 4")
        notes.append("timeline 0→4 (CPU and queue)")
    } else {
        notes.append("no timeline semaphores on this device")
    }
    let bin = try dev.createSemaphore()
    defer { bin.destroy() }
    try dev.queue.submit(cmd, signals: [VKSemaphoreSubmit(bin)])
    try dev.queue.submit(cmd, waits: [VKSemaphoreSubmit(bin)], fence: fence)
    check(try fence.wait(timeoutNanoseconds: 5_000_000_000), "fence after a binary semaphore chain")
    try fence.reset()
    notes.append("binary chain")
    // Several fences in flight at once, waited in reverse.
    var fences: [VKFence<VKWiffer>] = []
    for _ in 0..<4 {
        let f = try dev.createFence()
        try dev.queue.submit(cmd, fence: f)
        fences.append(f)
    }
    for f in fences.reversed() { check(try f.wait(timeoutNanoseconds: 5_000_000_000), "one of 4 fences"); f.destroy() }
    notes.append("4 fences in flight, \(dev.queue.unfencedFallbacks) polled")
    try dev.queue.waitIdle()
    return notes.joined(separator: ", ")
}

// MARK: - Main

var deviceIndex = 0
var trace = false
var steps: [String] = []
var argi = 1
let args = Process.args
while argi < args.count {
    let a = args[argi]
    if a == "--device", argi + 1 < args.count { deviceIndex = Int(args[argi + 1]) ?? 0; argi += 2; continue }
    if a == "--trace" { trace = true } else { steps.append(a) }
    argi += 1
}
let all = ["instance", "device", "memory", "resources", "commands", "descriptors", "compute", "mandelbrot", "triangle", "sync"]
if steps.isEmpty || steps == ["all"] { steps = all }
for s in steps where !all.contains(s) {
    print("vktest: unknown step \(s) (steps: \(all.joined(separator: " ")))")
    Process.exit(2)
}

let inst: VKInstance<VKWiffer>
do throws(VKError) {
    inst = try vkOpen(applicationName: "vktest")
} catch {
    switch error {
    case .transport(let e) where e == vkErrnoNoDevice:
        print("vktest: no 3D virtio-gpu (run with ./run.sh --venus on a Venus host)")
    case .unsupportedHost(.noCapset): print("vktest: the GPU has no Venus capset (the host has no Venus)")
    default: print("vktest: \(error)")
    }
    Process.exit(2)
}
inst.log = { print($0) }
if trace { inst.context.trace = { debugPrint("\($0)\n") } }

var exitCode: Int32 = 0
do throws(VKError) {
    let pds = try inst.physicalDevices()
    guard deviceIndex >= 0, deviceIndex < pds.count else {
        print("vktest: no physical device \(deviceIndex) (\(pds.count) present)")
        inst.destroy()
        Process.exit(2)
    }
    let pd = pds[deviceIndex]
    print("vktest: device \(deviceIndex) of \(pds.count): \(pd.name)")
    let dev = try pd.createDevice()
    let pool = try dev.createCommandPool()
    for s in steps {
        switch s {
        case "instance": step(s, dev) { () throws(VKError) in try stepInstance(inst, pd) }
        case "device": step(s, dev) { () throws(VKError) in try stepDevice(dev, pool) }
        case "memory": step(s, dev) { () throws(VKError) in try stepMemory(dev) }
        case "resources": step(s, dev) { () throws(VKError) in try stepResources(dev) }
        case "commands": step(s, dev) { () throws(VKError) in try stepCommands(dev, pool) }
        case "descriptors": step(s, dev) { () throws(VKError) in try stepDescriptors(dev) }
        case "compute": step(s, dev) { () throws(VKError) in try stepCompute(dev, pool) }
        case "mandelbrot": step(s, dev) { () throws(VKError) in try stepMandelbrot(dev, pool) }
        case "triangle": step(s, dev) { () throws(VKError) in try stepTriangle(dev, pool) }
        default: step(s, dev) { () throws(VKError) in try stepSync(dev, pool) }
        }
        if inst.context.lostReason != nil { break }
    }
    pool.destroy()
    let leaks = dev.destroy()
    if !leaks.isEmpty { print("vktest: FAIL device leak report not empty"); failed += 1 }
} catch {
    print("vktest: FAIL \(error)")
    failed += 1
}
inst.destroy()
print("vktest: \(passed) passed, \(failed) failed")
Process.exit(failed == 0 ? 0 : 1)
