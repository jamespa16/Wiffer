// /bin/vkcompute: the Mandelbrot set computed by a Vulkan compute shader
// through Venus (lib/spirv's spvMandelbrotShader; VENUS_ROADMAP.md VK10).
//
//   vkcompute [--device N] [--fps N] [--frames N] [--size WxH] [--launched]
//       A window with an animated zoom into the set: the shader writes
//       0x00RRGGBB words into a storage buffer per frame, shown through
//       VKWindowPresenter (source .buffer). Click recenters, the wheel
//       zooms, Space pauses the animation, R resets, Escape quits.
//   vkcompute --check [--device N]
//       No window: two views computed on the GPU (twice each: the results
//       must be identical) and compared with a CPU reference of the same
//       float arithmetic. Drivers round differently near the set's
//       boundary, so the check allows a few differing pixels: at most 0.5%
//       may disagree about being in the set, at most 2% may differ by more
//       than 6 in a color channel. Prints "vkcompute: check: ok ..." or
//       "vkcompute: check: FAIL ...".
//
// Exit status: 0, 1 on a failed check or a Vulkan error, 2 without Venus
// (or without a window).

typealias Dev = VKDevice<VKWiffer>

var deviceIndex = 0
var maxFPS = 60
var frameLimit = 0
var width = 512, height = 384
var launched = false
var checkMode = false
var argi = 1
let args = Process.args
while argi < args.count {
    let a = args[argi]
    let v = argi + 1 < args.count ? args[argi + 1] : ""
    switch a {
    case "--device": deviceIndex = Int(v) ?? 0; argi += 1
    case "--fps": maxFPS = Int(v) ?? 60; argi += 1
    case "--frames": frameLimit = Int(v) ?? 0; argi += 1
    case "--size":
        let parts = v.split(separator: "x")
        if parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]), w > 0, h > 0 { width = w; height = h }
        argi += 1
    case "--launched": launched = true
    case "--check": checkMode = true
    default:
        print("usage: vkcompute [--check] [--device N] [--fps N] [--frames N] [--size WxH] [--launched]")
        Process.exit(2)
    }
    argi += 1
}

func fatal(_ message: String, _ code: Int32) -> Never {
    print(message)
    debugPrint(message + "\n")
    if launched { _ = vkTextWindow(title: "vkcompute", lines: [message], width: 520, height: 80) }
    Process.exit(code)
}

func hex(_ v: UInt32) -> String { "0x" + String(v, radix: 16) }

// MARK: - The compute pipeline

/// spvMandelbrotShader's pipeline: set 0 binding 0 the pixel buffer, 24
/// bytes of push constants.
final class Mandelbrot {
    let dev: Dev
    let setLayout: VKDescriptorSetLayout<VKWiffer>
    let layout: VKPipelineLayout<VKWiffer>
    let pipeline: VKPipeline<VKWiffer>
    let pool: VKDescriptorPool<VKWiffer>

    init(_ dev: Dev, sets: UInt32) throws(VKError) {
        self.dev = dev
        let shader = try dev.createShaderModule(code: spvMandelbrotShader())
        setLayout = try dev.createDescriptorSetLayout([VKDescriptorBinding(0, .storageBuffer, stages: .compute)])
        layout = try dev.createPipelineLayout(setLayouts: [setLayout],
                                              pushConstants: [VkPushConstantRange(stageFlags: .compute, offset: 0, size: 24)])
        pipeline = try dev.createComputePipeline(layout: layout, shader: shader)
        shader.destroy()
        pool = try dev.createDescriptorPool(maxSets: sets, sizes: [VkDescriptorPoolSize(type: .storageBuffer, descriptorCount: sets)])
    }

    /// Record the dispatch for a width x height image into `set`'s buffer.
    func record(_ c: VKCommandBuffer<VKWiffer>, set: VKDescriptorSet<VKWiffer>, width: UInt32, height: UInt32,
                centerX: Float, centerY: Float, scale: Float, maxIter: UInt32) {
        c.bindPipeline(pipeline)
        c.bindDescriptorSets([set], for: pipeline)
        c.pushConstants(layout, stages: .compute, words: [width, height, centerX.bitPattern, centerY.bitPattern,
                                                           scale.bitPattern, maxIter])
        c.dispatch((width + 7) / 8, (height + 7) / 8)
    }

    func destroy() {
        pool.destroy()
        pipeline.destroy()
        layout.destroy()
        setLayout.destroy()
    }
}

// MARK: - CPU reference (--check)

/// log2 without libm: exponent plus a series for the significand.
func log2d(_ x: Double) -> Double {
    guard x > 0, x.isFinite else { return 0 }
    let s = x.significand          // [1, 2)
    let z = (s - 1) / (s + 1), z2 = z * z
    var term = z, sum = 0.0, k = 1.0
    for _ in 0..<14 { sum += term / k; term *= z2; k += 2 }
    return Double(x.exponent) + 2 * sum / 0.6931471805599453
}

/// One pixel as spvMandelbrotShader computes it (the same float32
/// arithmetic; log2 and cos in double).
func cpuPixel(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ v: View) -> UInt32 {
    let dx = Float(x) - Float(w) * 0.5, dy = Float(y) - Float(h) * 0.5
    let cx = v.centerX + dx * v.scale, cy = v.centerY + dy * v.scale
    var zx: Float = 0, zy: Float = 0, iter: UInt32 = 0
    var r2: Float = 0
    while true {
        let x2 = zx * zx, y2 = zy * zy
        r2 = x2 + y2
        if !(iter < v.maxIter && r2 <= 4) { break }
        let nx = (x2 - y2) + cx
        let ny = 2 * (zx * zy) + cy
        zx = nx; zy = ny
        iter += 1
    }
    if iter == v.maxIter { return 0 }
    let rr = Double(max(r2, 4))
    let mu = Double(Float(iter) + 1) - log2d(0.5 * log2d(rr))
    let t = mu * 0.04
    func channel(_ off: Double) -> UInt32 {
        let c = 0.5 + 0.5 * rasterCos(6.28318530718 * (t + off))
        return UInt32(min(max(c, 0), 1) * 255 + 0.5)
    }
    return (channel(0) << 16) | (channel(0.33) << 8) | channel(0.67)
}

struct View {
    var name: String
    var centerX: Float
    var centerY: Float
    var scale: Float
    var maxIter: UInt32
}

func runCheck(_ dev: Dev) throws(VKError) -> Bool {
    let w = 320, h = 200
    let views = [View(name: "whole set", centerX: -0.5, centerY: 0, scale: 3.0 / 320, maxIter: 256),
                 // 20x into elephant valley: detailed, yet not so deep that
                 // fused multiply-adds (which drivers use differently) change
                 // much: about 0.2% of pixels flip in or out of the set and
                 // 0.8% change iteration count (measured with numpy, float32
                 // with and without FMA). Seahorse valley at 2e-5 per pixel
                 // flips 1% and changes 7%: too chaotic for a reference.
                 View(name: "elephant valley", centerX: 0.3, centerY: 0.02, scale: 0.05 / 320, maxIter: 256)]
    let m = try Mandelbrot(dev, sets: 1)
    let cmdPool = try dev.createCommandPool()
    let buf = try dev.createBuffer(size: UInt64(w * h * 4), usage: [.storageBuffer, .transferDst], memory: .readback)
    let set = try m.pool.allocate(m.setLayout)
    try set.write(binding: 0, buffer: buf)
    let cmd = try cmdPool.allocate()
    let fence = try dev.createFence()
    defer { fence.destroy(); cmd.free(); set.free(); buf.destroy(); cmdPool.destroy(); m.destroy() }
    let p = try buf.map()
    var ok = true
    for v in views {
        var runs: [[UInt32]] = []
        var ms: UInt64 = 0
        for _ in 0..<2 {
            try cmd.begin()
            cmd.fillBuffer(buf, data: 0xDEAD_BEEF)
            cmd.barrier(buffers: [VKBufferBarrier(buf, srcStages: .clear, srcAccess: .transferWrite,
                                                  dstStages: .computeShader, dstAccess: .shaderStorageWrite)])
            m.record(cmd, set: set, width: UInt32(w), height: UInt32(h), centerX: v.centerX, centerY: v.centerY,
                     scale: v.scale, maxIter: v.maxIter)
            cmd.memoryBarrier(srcStages: .computeShader, srcAccess: .shaderStorageWrite, dstStages: .host, dstAccess: .hostRead)
            try cmd.end()
            if fence.inUse { try fence.reset() }
            let t0 = Time.nanoseconds
            try dev.queue.submit(cmd, fence: fence)
            guard try fence.wait(timeoutNanoseconds: 30_000_000_000) else { throw .deviceLost(.timeout) }
            ms = (Time.nanoseconds - t0) / 1_000_000
            var words = [UInt32](repeating: 0, count: w * h)
            for i in 0..<(w * h) { words[i] = p.load(fromByteOffset: i * 4, as: UInt32.self) }
            runs.append(words)
        }
        let gpu = runs[0]
        var inside = 0, insideDiff = 0, colorDiff = 0, worst = 0, untouched = 0
        var hsum: UInt32 = 0x811C_9DC5
        for y in 0..<h {
            for x in 0..<w {
                let g = gpu[y * w + x]
                for k in 0..<4 { hsum = (hsum ^ ((g >> UInt32(8 * k)) & 0xFF)) &* 0x0100_0193 }
                if g == 0xDEAD_BEEF || g & 0xFF00_0000 != 0 { untouched += 1; continue }
                let c = cpuPixel(x, y, w, h, v)
                if g == 0 { inside += 1 }
                if (g == 0) != (c == 0) { insideDiff += 1; continue }
                var d = 0
                for sh in [UInt32(16), 8, 0] {
                    d = max(d, abs(Int((g >> sh) & 0xFF) - Int((c >> sh) & 0xFF)))
                }
                worst = max(worst, d)
                if d > 6 { colorDiff += 1 }
            }
        }
        let n = w * h
        let same = runs[0] == runs[1]
        let pass = same && untouched == 0 && insideDiff * 200 <= n && colorDiff * 50 <= n && inside > 0 && inside < n
        ok = ok && pass
        print("vkcompute: check: \(v.name): \(pass ? "ok" : "FAIL") (\(w)x\(h), \(v.maxIter) iterations, \(ms) ms, "
              + "\(inside) inside, \(insideDiff) disagree on the set, \(colorDiff) colors off by > 6 (worst \(worst)), "
              + "\(untouched) unwritten, runs \(same ? "identical" : "DIFFER"), checksum \(hex(hsum)))")
    }
    return ok
}

// MARK: - Main

let inst: VKInstance<VKWiffer>
do throws(VKError) {
    inst = try vkOpen(applicationName: "vkcompute")
} catch {
    switch error {
    case .transport(let e) where e == vkErrnoNoDevice:
        fatal("vkcompute: no 3D virtio-gpu (run with ./run.sh --venus on a Venus host)", 2)
    case .unsupportedHost(.noCapset): fatal("vkcompute: the GPU has no Venus capset (the host has no Venus)", 2)
    default: fatal("vkcompute: \(error)", 2)
    }
}
inst.log = { debugPrint($0 + "\n") }

var exitCode: Int32 = 0
do throws(VKError) {
    let pds = try inst.physicalDevices()
    guard deviceIndex >= 0, deviceIndex < pds.count else {
        inst.destroy()
        fatal("vkcompute: no physical device \(deviceIndex) (\(pds.count) present)", 2)
    }
    let pd = pds[deviceIndex]
    if checkMode {
        print("vkcompute: check on \(pd.name)")
        let dev = try pd.createDevice()
        let ok = try runCheck(dev)
        let leaks = dev.destroy()
        print("vkcompute: check: \(ok && leaks.isEmpty ? "passed" : "FAILED")")
        exitCode = ok && leaks.isEmpty ? 0 : 1
    } else {
        guard let app = App(title: "vkcompute", width: width, height: height, hiDPI: true) else {
            inst.destroy()
            fatal("vkcompute: can't open a window (start the desktop first)", 2)
        }
        let dev = try pd.createDevice()
        let presenter = try VKWindowPresenter(device: dev, width: app.window.pixelWidth, height: app.window.pixelHeight,
                                              config: VKPresenterConfig(source: .buffer))
        let m = try Mandelbrot(dev, sets: UInt32(presenter.frames.count))
        var sets: [VKDescriptorSet<VKWiffer>] = []
        var setGeneration: [Int] = []
        for _ in presenter.frames {
            sets.append(try m.pool.allocate(m.setLayout))
            setGeneration.append(-1)
        }
        debugPrint("vkcompute: \(pd.name), \(app.window.pixelWidth)x\(app.window.pixelHeight)\n")

        let homeX = -0.743643887, homeY = 0.131825904
        let fullScale = 3.2 / Double(app.window.pixelWidth)
        var centerX = -0.5, centerY = 0.0, scale = fullScale
        var zoomIn = true
        var animate = true
        var last = Time.nanoseconds
        var buttons = 0

        func reset() {
            centerX = -0.5; centerY = 0; scale = 3.2 / Double(presenter.width); zoomIn = true; animate = true
        }

        let renderer = VKAppRenderer(app: app, presenter: presenter, maxFPS: maxFPS)
        renderer.render = { (f: VKPresentFrame<VKWiffer>) throws(VKError) in
            let now = Time.nanoseconds
            let dt = min(Double(now - last) / 1e9, 0.1)
            last = now
            if animate {
                // Glide from the whole set to seahorse valley, zoom in to
                // float32's limit, back out, and again.
                let k = 1 - 0.45 * dt
                scale = zoomIn ? scale * k : scale / k
                centerX += (homeX - centerX) * min(1, 2 * dt)
                centerY += (homeY - centerY) * min(1, 2 * dt)
                if scale < 3e-6 { zoomIn = false }
                if scale > 3.2 / Double(f.width) { zoomIn = true }
            }
            let depth = max(0, log2d(3.2 / Double(f.width) / scale))
            let iters = UInt32(min(1024, 96 + 40 * depth))
            if setGeneration[f.index] != presenter.generation, let s = f.storage {
                try sets[f.index].write(binding: 0, buffer: s)
                setGeneration[f.index] = presenter.generation
            }
            m.record(f.cmd, set: sets[f.index], width: f.width, height: f.height, centerX: Float(centerX),
                     centerY: Float(centerY), scale: Float(scale), maxIter: iters)
        }
        var lastReport: UInt64 = 0
        renderer.onSecond = { fps in
            let now = Time.nanoseconds
            if now - lastReport >= 2_000_000_000 {
                lastReport = now
                debugPrint("vkcompute: \(renderer.framesShown) frames, \(fps) fps, \(presenter.width)x\(presenter.height)\n")
            }
        }
        renderer.onError = { e in
            print("vkcompute: \(e)")
            debugPrint("vkcompute: \(e)\n")
            exitCode = 1
            app.quit(1)
        }
        let idle = app.onIdle
        app.onIdle = {
            idle?()
            if frameLimit > 0 && renderer.framesShown >= frameLimit { app.quit() }
        }
        app.onEvent = { e in
            switch e {
            case .key(let k):
                if k.code == GUIKeyEvent.escape { app.quit(); return true }
                if k.character == 32 { animate.toggle(); return true }
                if k.character == 114 || k.character == 82 { reset(); return true }   // r, R
                return false
            case .mouse(let x, let y, let b, let wheel):
                if b & 1 != 0 && buttons & 1 == 0 {
                    // Logical position -> presenter (device) pixels.
                    let k = app.window.scale
                    centerX += Double(x * k - Int(presenter.width) / 2) * scale
                    centerY += Double(y * k - Int(presenter.height) / 2) * scale
                    animate = false
                }
                buttons = b
                if wheel != 0 {
                    var s = scale
                    for _ in 0..<min(abs(wheel), 10) { s = wheel > 0 ? s * 0.8 : s / 0.8 }
                    scale = max(2e-6, min(s, 8.0 / Double(presenter.width)))
                    animate = false
                }
                return true
            default:
                return false
            }
        }
        let code = app.run()
        if exitCode == 0 { exitCode = code }
        debugPrint("vkcompute: done, \(renderer.framesShown) frames shown\n")
        presenter.destroy()
        for s in sets { s.free() }
        m.destroy()
        if !dev.destroy().isEmpty { exitCode = 1 }
    }
} catch {
    print("vkcompute: \(error)")
    debugPrint("vkcompute: \(error)\n")
    exitCode = 1
}
inst.destroy()
Process.exit(exitCode)
