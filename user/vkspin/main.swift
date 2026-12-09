// /bin/vkspin: a lit, spinning torus drawn with Vulkan through Venus
// (VENUS_ROADMAP.md VK10): vertex and index buffers, a depth buffer,
// lib/spirv's mesh shaders (MVP and model matrices as push constants,
// per-vertex colors, one directional light), rendered into a device-local
// image and shown in a window by VKWindowPresenter (readback, double
// buffered: VK9).
//
//   vkspin [--device N] [--fps N] [--frames N] [--size WxH] [--launched]
//
//   --frames N   quit after N frames have been shown
//   --launched   started from the launcher (no terminal): errors in a window
//
// Space pauses, Escape quits. Status goes to the serial port
// ("vkspin: ..."): the device at start, then frames and fps every 2 s.
// Exit status: 0, 1 on a Vulkan error, 2 without Venus or a window.

typealias Dev = VKDevice<VKWiffer>

var deviceIndex = 0
var maxFPS = 60
var frameLimit = 0
var width = 480, height = 360
var launched = false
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
    default:
        print("usage: vkspin [--device N] [--fps N] [--frames N] [--size WxH] [--launched]")
        Process.exit(2)
    }
    argi += 1
}

/// Report a fatal problem: on the terminal, and in a window when started
/// from the launcher.
func fatal(_ message: String, _ code: Int32) -> Never {
    print(message)
    debugPrint(message + "\n")
    if launched { _ = vkTextWindow(title: "vkspin", lines: [message], width: 520, height: 80) }
    Process.exit(code)
}

// MARK: - Matrices (column-major, as the shader reads them)

struct Mat4 {
    var m: [Float]   // m[col * 4 + row]

    static var identity: Mat4 {
        Mat4(m: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])
    }

    static func * (a: Mat4, b: Mat4) -> Mat4 {
        var r = [Float](repeating: 0, count: 16)
        for c in 0..<4 {
            for row in 0..<4 {
                var s: Float = 0
                for k in 0..<4 { s += a.m[k * 4 + row] * b.m[c * 4 + k] }
                r[c * 4 + row] = s
            }
        }
        return Mat4(m: r)
    }

    static func rotationX(_ a: Float) -> Mat4 {
        let c = rasterCosF(a), s = rasterSinF(a)
        return Mat4(m: [1, 0, 0, 0, 0, c, s, 0, 0, -s, c, 0, 0, 0, 0, 1])
    }

    static func rotationY(_ a: Float) -> Mat4 {
        let c = rasterCosF(a), s = rasterSinF(a)
        return Mat4(m: [c, 0, -s, 0, 0, 1, 0, 0, s, 0, c, 0, 0, 0, 0, 1])
    }

    static func rotationZ(_ a: Float) -> Mat4 {
        let c = rasterCosF(a), s = rasterSinF(a)
        return Mat4(m: [c, s, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])
    }

    static func translation(_ x: Float, _ y: Float, _ z: Float) -> Mat4 {
        Mat4(m: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, y, z, 1])
    }

    /// Right-handed view space (looking down -z) to Vulkan clip space: y
    /// down, depth 0 (near) ... 1 (far).
    static func perspective(fovY: Float, aspect: Float, near: Float, far: Float) -> Mat4 {
        let f = 1 / (rasterSinF(fovY / 2) / rasterCosF(fovY / 2))
        return Mat4(m: [f / aspect, 0, 0, 0,
                        0, -f, 0, 0,
                        0, 0, far / (near - far), -1,
                        0, 0, near * far / (near - far), 0])
    }
}

// MARK: - The mesh

/// A torus: position, normal, color per vertex (9 floats), and triangle
/// indices. `rings` around the hole, `sides` around the tube.
func torus(major: Float, minor: Float, rings: Int, sides: Int) -> (vertices: [Float], indices: [UInt32]) {
    var v: [Float] = []
    v.reserveCapacity((rings + 1) * (sides + 1) * 9)
    let tau = Float(2 * rasterPi)
    for i in 0...rings {
        let u = tau * Float(i) / Float(rings)
        let cu = rasterCosF(u), su = rasterSinF(u)
        // Hue around the ring.
        let r = 0.55 + 0.45 * rasterCosF(u), g = 0.55 + 0.45 * rasterCosF(u + 2.094), b = 0.55 + 0.45 * rasterCosF(u + 4.189)
        for j in 0...sides {
            let w = tau * Float(j) / Float(sides)
            let cw = rasterCosF(w), sw = rasterSinF(w)
            v += [(major + minor * cw) * cu, minor * sw, (major + minor * cw) * su,
                  cw * cu, sw, cw * su,
                  r, g, b]
        }
    }
    var idx: [UInt32] = []
    idx.reserveCapacity(rings * sides * 6)
    let stride = UInt32(sides + 1)
    for i in 0..<UInt32(rings) {
        for j in 0..<UInt32(sides) {
            let a = i * stride + j, b = (i + 1) * stride + j
            // Counter-clockwise seen from outside (cross product along the
            // outward normal).
            idx += [a, a + 1, b, b, a + 1, b + 1]
        }
    }
    return (v, idx)
}

// MARK: - Main

let inst: VKInstance<VKWiffer>
do throws(VKError) {
    inst = try vkOpen(applicationName: "vkspin")
} catch {
    switch error {
    case .transport(let e) where e == vkErrnoNoDevice:
        fatal("vkspin: no 3D virtio-gpu (run with ./run.sh --venus on a Venus host)", 2)
    case .unsupportedHost(.noCapset): fatal("vkspin: the GPU has no Venus capset (the host has no Venus)", 2)
    default: fatal("vkspin: \(error)", 2)
    }
}
inst.log = { debugPrint($0 + "\n") }

var exitCode: Int32 = 0
do throws(VKError) {
    let pds = try inst.physicalDevices()
    guard deviceIndex >= 0, deviceIndex < pds.count else {
        inst.destroy()
        fatal("vkspin: no physical device \(deviceIndex) (\(pds.count) present)", 2)
    }
    let pd = pds[deviceIndex]
    guard let app = App(title: "vkspin", width: width, height: height, hiDPI: true) else {
        inst.destroy()
        fatal("vkspin: can't open a window (start the desktop first)", 2)
    }
    let dev = try pd.createDevice()
    // D32 is the usual depth format; D16 is the one every device has.
    let d32 = try pd.formatProperties(.d32Sfloat)
    let depthFormat: VkFormat = d32.optimalTilingFeatures.contains(.depthStencilAttachment) ? .d32Sfloat : .d16Unorm
    let presenter = try VKWindowPresenter(device: dev, width: app.window.pixelWidth, height: app.window.pixelHeight,
                                          config: VKPresenterConfig(depthFormat: depthFormat))
    debugPrint("vkspin: \(pd.name), \(app.window.pixelWidth)x\(app.window.pixelHeight), color format \(presenter.format.rawValue), depth \(depthFormat.rawValue)\n")

    // Vertices and indices in one upload buffer (one blob).
    let mesh = torus(major: 0.72, minor: 0.30, rings: 64, sides: 32)
    let vertexBytes = vkBytes(mesh.vertices)
    let indexOffset = (vertexBytes.count + 255) & ~255
    let meshBuffer = try dev.createBuffer(size: UInt64(indexOffset + mesh.indices.count * 4),
                                          usage: [.vertexBuffer, .indexBuffer], memory: .upload)
    try meshBuffer.write(vertexBytes, at: 0)
    try meshBuffer.write(vkBytes(mesh.indices), at: indexOffset)

    let layout = try dev.createPipelineLayout(pushConstants: [VkPushConstantRange(stageFlags: .vertex, offset: 0, size: 128)])
    let vs = try dev.createShaderModule(code: spvMeshVertexShader())
    let fs = try dev.createShaderModule(code: spvMeshFragmentShader())
    var desc = VKGraphicsPipelineDesc(layout: layout, vertexShader: vs, fragmentShader: fs, colorFormats: [presenter.format])
    desc.vertexBindings = [VkVertexInputBindingDescription(binding: 0, stride: 36, inputRate: .vertex)]
    desc.vertexAttributes = [
        VkVertexInputAttributeDescription(location: 0, binding: 0, format: .r32g32b32Sfloat, offset: 0),
        VkVertexInputAttributeDescription(location: 1, binding: 0, format: .r32g32b32Sfloat, offset: 12),
        VkVertexInputAttributeDescription(location: 2, binding: 0, format: .r32g32b32Sfloat, offset: 24)]
    desc.depthFormat = depthFormat
    desc.depthTest = true
    desc.depthWrite = true
    // The projection's y flip undoes Vulkan's y-down framebuffer, so faces
    // wound counter-clockwise (seen from outside) are counter-clockwise on
    // screen too.
    desc.cullMode = .back
    desc.frontFace = .counterClockwise
    let pipeline = try dev.createGraphicsPipeline(desc)
    vs.destroy()
    fs.destroy()

    let start = Time.nanoseconds
    var pausedAt: UInt64 = 0
    var pausedTotal: UInt64 = 0
    let renderer = VKAppRenderer(app: app, presenter: presenter, maxFPS: maxFPS)
    renderer.render = { (f: VKPresentFrame<VKWiffer>) throws(VKError) in
        let t = Float(Time.nanoseconds - start - pausedTotal) / 1e9
        let w = Float(f.width), h = Float(f.height)
        // Spin about the torus's own axis, tilted toward the camera (the
        // hole stays in view) with a slow wobble.
        let model = Mat4.rotationZ(0.35 * rasterSinF(t * 0.7)) * Mat4.rotationX(0.85 + 0.3 * rasterSinF(t * 0.5))
            * Mat4.rotationY(t * 1.1)
        let view = Mat4.translation(0, 0, -2.6)
        let proj = Mat4.perspective(fovY: 1.0, aspect: w / max(h, 1), near: 0.1, far: 10)
        let mvp = proj * view * model
        let c = f.cmd
        c.beginRendering(color: [VKColorAttachment(f.view!, clear: .float32(0.07, 0.08, 0.12, 1))],
                         depth: VKDepthAttachment(f.depthView!))
        c.setViewportAndScissor(width: f.width, height: f.height)
        c.bindPipeline(pipeline)
        c.bindVertexBuffers([meshBuffer])
        c.bindIndexBuffer(meshBuffer, offset: UInt64(indexOffset), type: .uint32)
        c.pushConstants(layout, stages: .vertex, bytes: vkBytes(mvp.m + model.m))
        c.drawIndexed(indexCount: UInt32(mesh.indices.count))
        c.endRendering()
    }
    var lastReport: UInt64 = 0
    renderer.onSecond = { fps in
        let now = Time.nanoseconds
        if now - lastReport >= 2_000_000_000 {
            lastReport = now
            debugPrint("vkspin: \(renderer.framesShown) frames, \(fps) fps, \(presenter.width)x\(presenter.height)\n")
        }
    }
    renderer.onResize = { w, h in debugPrint("vkspin: resized to \(w)x\(h)\n") }
    renderer.onError = { e in
        print("vkspin: \(e)")
        debugPrint("vkspin: \(e)\n")
        exitCode = 1
        app.quit(1)
    }
    let idle = app.onIdle
    app.onIdle = {
        idle?()
        if frameLimit > 0 && renderer.framesShown >= frameLimit { app.quit() }
    }
    app.onEvent = { e in
        guard case .key(let k) = e else { return false }
        if k.code == GUIKeyEvent.escape { app.quit(); return true }
        if k.character == 32 {
            renderer.paused.toggle()
            if renderer.paused { pausedAt = Time.nanoseconds } else { pausedTotal += Time.nanoseconds - pausedAt }
            return true
        }
        return false
    }
    let code = app.run()
    if exitCode == 0 { exitCode = code }
    debugPrint("vkspin: done, \(renderer.framesShown) frames shown, \(presenter.dropped) dropped by resizes\n")
    presenter.destroy()
    pipeline.destroy()
    layout.destroy()
    meshBuffer.destroy()
    if !dev.destroy().isEmpty { exitCode = 1 }
} catch {
    print("vkspin: \(error)")
    debugPrint("vkspin: \(error)\n")
    exitCode = 1
}
inst.destroy()
Process.exit(exitCode)
