// VK2b/VK2c: the desktop on virtio-gpu scanout, and the hardware cursor.
//
// gpuDisplayInit (from gpuInit) asks the device for its display info (and
// EDID), then moves the compositor from the Limine framebuffer to a 2D
// resource of the same size and format: VirtioGPUScanout allocates the
// back buffer as contiguous frames, makes it the resource's backing, and
// becomes the compositor's DisplayBackend. Presenting a frame is then one
// TRANSFER_TO_HOST_2D per damaged rect (straight from the back buffer) and
// one RESOURCE_FLUSH of their bounding box; the commands go out together
// and are completed at the end of the frame. SET_SCANOUT happens only once
// the new resource holds a full frame, so the switch shows no black frame.
// Without a virtio-gpu (or if any step fails) the Limine path stays.
//
// Display changes: the device sets VIRTIO_GPU_EVENT_DISPLAY in the config's
// events_read (e.g. a VNC client or GTK window asked for a new size).
// gpuPollEvents (main loop, 10 Hz; config interrupts aren't wired up)
// clears it, re-reads the display info, and if the scanout's size changed,
// switches to a new resource of that size: the compositor gets the new back
// buffer, the desktop layer, the WM (taskbar, window clamping) and the
// pointer's limits follow. The full-screen console (nodesktop) keeps its
// grid; the desktop pattern fills the rest.
//
// The hardware cursor is a 64x64 B8G8R8A8 resource made from the cursor
// sprite, shown with UPDATE_CURSOR and moved with MOVE_CURSOR on the cursor
// queue. Boot makes it but keeps the composited sprite: QEMU's gtk and sdl
// windows show the device cursor as the host pointer, which they hide while
// they hold the (relative, PS/2) mouse grab, so the pointer would vanish
// as soon as the window is clicked. `gpu cursor hardware` switches to it
// (VNC and SPICE clients draw it); then mouse.swift's cursorDraw/cursorErase
// don't composite a sprite at all.
//
// Display scaling: `width` and `height` here are device pixels; the back
// buffer Surface wraps them at the compositor's scale, present() turns the
// compositor's logical rects into device rects, and the hardware cursor
// draws its sprite at the scale and takes logical positions.
//
// The present path never allocates (the compositor is used on the
// exception path), and skips presenting if this CPU already holds the
// control-queue lock (a fault inside the GPU code).

/// The compositor's pixel format as a virtio-gpu format, if there is one:
/// 32-bit pixels with 8-bit channels, red at 16 (B8G8R8X8 in memory) or at
/// 0 (R8G8B8X8). `channels` is Display's (size, shift) for red, green, blue.
func gpuFormat(channels ch: InlineArray<6, UInt8>) -> UInt32? {
    guard ch[0] == 8, ch[2] == 8, ch[4] == 8, ch[3] == 8 else { return nil }
    if ch[1] == 16 && ch[5] == 0 { return GPUFormat.b8g8r8x8 }
    if ch[1] == 0 && ch[5] == 16 { return GPUFormat.r8g8b8x8 }
    return nil
}

func gpuFormatName(_ f: UInt32) -> String {
    switch f {
    case GPUFormat.b8g8r8x8: return "B8G8R8X8"
    case GPUFormat.r8g8b8x8: return "R8G8B8X8"
    case GPUFormat.b8g8r8a8: return "B8G8R8A8"
    default: return "format \(f)"
    }
}

/// The compositor's backend on a virtio-gpu scanout: a 2D resource whose
/// backing is the back buffer.
final class VirtioGPUScanout: DisplayBackend {
    unowned(unsafe) let gpu: VirtioGPU
    let scanout: Int
    let resource: UInt32
    let format: UInt32
    let width: Int
    let height: Int
    /// The backing: contiguous frames, identity-mapped (pointer = DMA address).
    let phys: UInt
    let frameCount: Int
    /// The back buffer (wraps the backing).
    let surface: Surface
    /// Commands submitted this frame, completed in endFrame.
    private var pending = InlineArray<18, Int>(repeating: -1)
    private var pendingCount = 0
    private var frameBox = Rect.empty
    private(set) var presents = 0
    private(set) var transfers = 0
    private(set) var flushes = 0
    private(set) var errors = 0
    private(set) var lastError: GPUError? = nil

    static let maxBytes = 64 << 20

    private init(gpu: VirtioGPU, scanout: Int, resource: UInt32, format: UInt32, width: Int, height: Int,
                 phys: UInt, frameCount: Int, scale: Int) {
        self.gpu = gpu
        self.scanout = scanout
        self.resource = resource
        self.format = format
        self.width = width
        self.height = height
        self.phys = phys
        self.frameCount = frameCount
        surface = Surface(wrapping: pmm.identity(phys).assumingMemoryBound(to: UInt32.self),
                          pixelWidth: width, pixelHeight: height, stride: width, scale: scale)
    }

    override var name: String {
        "virtio-gpu scanout \(scanout) resource \(resource) \(width)x\(height) \(gpuFormatName(format))"
    }

    /// A resource of `width` x `height` device pixels with fresh zeroed
    /// backing attached, its surface at `scale`. Not shown yet (show()).
    static func create(gpu: VirtioGPU, scanout: Int, width: Int, height: Int, format: UInt32, scale: Int = 1)
        throws(GPUError) -> VirtioGPUScanout {
        guard width > 0, height > 0, width <= 16384, height <= 16384, width * height * 4 <= maxBytes else {
            throw .badRequest
        }
        let bytes = width * height * 4
        let frames = (bytes + frameSize - 1) / frameSize
        guard let phys = pmm.allocate(count: frames) else { throw .outOfMemory }
        pmm.identity(phys).initializeMemory(as: UInt8.self, repeating: 0, count: frames * frameSize)
        let id = gpu.newResourceID()
        do throws(GPUError) {
            try gpu.createResource2D(id, format: format, width: width, height: height)
        } catch {
            pmm.free(phys, count: frames)
            throw error
        }
        do throws(GPUError) {
            try gpu.attachBacking(id, [(phys, bytes)])
        } catch {
            try? gpu.unref(id)
            if error != .timeout { pmm.free(phys, count: frames) }
            throw error
        }
        return VirtioGPUScanout(gpu: gpu, scanout: scanout, resource: id, format: format, width: width,
                                height: height, phys: phys, frameCount: frames, scale: scale)
    }

    /// Point the scanout at this resource and flush all of it.
    func show() throws(GPUError) {
        try gpu.setScanout(scanout, resource: resource, rect: Rect(0, 0, width, height))
        try gpu.flush(resource, rect: Rect(0, 0, width, height))
    }

    /// Detach and unref the resource, then free the backing (kept if the
    /// device didn't answer the detach: it may still read it). Not while
    /// it's the compositor's backend.
    func destroy() {
        var detached = true
        do throws(GPUError) { try gpu.detachBacking(resource) } catch { detached = error != .timeout }
        try? gpu.unref(resource)
        if detached { pmm.free(phys, count: frameCount) }
    }

    private func note(_ e: GPUError) {
        errors += 1
        lastError = e
    }

    /// Submit one 2D command (transfer or flush) without waiting.
    private func send(_ type: UInt32, _ r: Rect) {
        if pendingCount == pending.count || pendingCount >= gpu.control.slotCount { drain() }
        guard let rect = GPURect(r), let s = gpu.control.reserve() else { note(.timeout); return }
        let c = gpu.control
        c.header(s, type: type)
        let q = c.request(s)
        rect.put(q, 24)
        let length: Int
        if type == GPUCmd.transferToHost2D {
            q.gpuPut64(40, UInt64((r.y * width + r.x) * 4))
            q.gpuPut32(48, resource)
            length = 56
            transfers += 1
        } else {
            q.gpuPut32(40, resource)
            length = 48
            flushes += 1
        }
        c.submit(s, length: length)
        pending[pendingCount] = s
        pendingCount += 1
    }

    /// Complete everything submitted, noting errors.
    private func drain() {
        for i in 0..<pendingCount {
            do throws(GPUError) {
                try gpu.control.complete(pending[i], expect: GPUResp.okNoData) { _, _ in () }
            } catch {
                note(error)
            }
        }
        pendingCount = 0
    }

    override func present(_ back: Surface, _ r: Rect) {
        guard back === surface else { return }
        // A fault inside the GPU code, reported through the console: the
        // queue isn't ours to use.
        if gpuControlLock.isHeldByThisCPU() { return }
        let c = surface.deviceRect(r.intersection(surface.bounds)).intersection(Rect(0, 0, width, height))
        guard !c.isEmpty else { return }
        send(GPUCmd.transferToHost2D, c)
        frameBox = frameBox.union(c)
    }

    override func endFrame() {
        if gpuControlLock.isHeldByThisCPU() { return }
        if !frameBox.isEmpty {
            send(GPUCmd.resourceFlush, frameBox)
            frameBox = .empty
            presents += 1
        }
        drain()
    }
}

/// The scanout in use (nil: the Limine framebuffer).
var gpuScanout: VirtioGPUScanout? = nil

// MARK: VK2c: hardware cursor

final class HardwareCursor {
    unowned(unsafe) let gpu: VirtioGPU
    let scanout: Int
    let resource: UInt32
    let phys: UInt
    let hotX: Int
    let hotY: Int
    private(set) var x = 0
    private(set) var y = 0
    private(set) var visible = false
    private(set) var updates = 0
    private(set) var moves = 0
    /// The sprite is drawn at this scale; positions are logical.
    private(set) var scale = 1

    static let size = 64

    private init(gpu: VirtioGPU, scanout: Int, resource: UInt32, phys: UInt, hotX: Int, hotY: Int) {
        self.gpu = gpu
        self.scanout = scanout
        self.resource = resource
        self.phys = phys
        self.hotX = hotX
        self.hotY = hotY
    }

    /// Draw `sprite` at `scale` (each sprite pixel k x k, clipped to 64x64)
    /// into the backing at `phys`.
    private static func paint(_ phys: UInt, sprite: Sprite, ink: UInt32, paper: UInt32, scale k: Int) {
        let n = HardwareCursor.size
        let px = pmm.identity(phys).assumingMemoryBound(to: UInt32.self)
        for y in 0..<n {
            for x in 0..<n {
                let v = sprite.at(x / k, y / k)
                px[y * n + x] = v == 1 ? 0xFF00_0000 | ink : v == 2 ? 0xFF00_0000 | paper : 0
            }
        }
    }

    /// A 64x64 ARGB cursor resource holding `sprite` (ink and paper as
    /// 0xRRGGBB, opaque; the rest transparent) at `scale`, transferred to
    /// the host.
    static func create(gpu: VirtioGPU, scanout: Int, sprite: Sprite, ink: UInt32, paper: UInt32, scale: Int = 1)
        throws(GPUError) -> HardwareCursor {
        let n = HardwareCursor.size
        let bytes = n * n * 4
        guard let phys = pmm.allocate(count: bytes / frameSize) else { throw .outOfMemory }
        let k = max(1, scale)
        paint(phys, sprite: sprite, ink: ink, paper: paper, scale: k)
        let id = gpu.newResourceID()
        do throws(GPUError) {
            try gpu.createResource2D(id, format: GPUFormat.b8g8r8a8, width: n, height: n)
            try gpu.attachBacking(id, [(phys, bytes)])
            try gpu.transferToHost2D(id, rect: Rect(0, 0, n, n), offset: 0)
        } catch {
            try? gpu.unref(id)
            if error != .timeout { pmm.free(phys, count: bytes / frameSize) }
            throw error
        }
        let c = HardwareCursor(gpu: gpu, scanout: scanout, resource: id, phys: phys, hotX: 0, hotY: 0)
        c.scale = k
        return c
    }

    /// Redraw the sprite at a new scale (same resource): transfer it, then
    /// UPDATE_CURSOR if it is showing so the host picks it up.
    func setScale(_ s: Int, sprite: Sprite, ink: UInt32, paper: UInt32) {
        let k = max(1, s)
        guard k != scale else { return }
        scale = k
        HardwareCursor.paint(phys, sprite: sprite, ink: ink, paper: paper, scale: k)
        try? gpu.transferToHost2D(resource, rect: Rect(0, 0, HardwareCursor.size, HardwareCursor.size), offset: 0)
        if visible {
            updates += 1
            gpu.cursor.send(type: GPUCmd.updateCursor, scanout: scanout, x: x * scale, y: y * scale,
                            resource: resource, hotX: hotX, hotY: hotY)
        }
    }

    /// Show the cursor with its hot spot at logical (x, y) (UPDATE_CURSOR
    /// the first time, MOVE_CURSOR after). No allocation.
    func move(x: Int, y: Int) {
        self.x = x
        self.y = y
        if visible {
            moves += 1
            gpu.cursor.send(type: GPUCmd.moveCursor, scanout: scanout, x: x * scale, y: y * scale,
                            resource: resource, hotX: hotX, hotY: hotY)
        } else {
            visible = true
            updates += 1
            gpu.cursor.send(type: GPUCmd.updateCursor, scanout: scanout, x: x * scale, y: y * scale,
                            resource: resource, hotX: hotX, hotY: hotY)
        }
    }

    /// Hide it (UPDATE_CURSOR with no resource).
    func hide() {
        guard visible else { return }
        visible = false
        updates += 1
        gpu.cursor.send(type: GPUCmd.updateCursor, scanout: scanout, x: x * scale, y: y * scale, resource: 0,
                        hotX: 0, hotY: 0)
    }
}

/// The hardware cursor in use (nil: the compositor draws the sprite).
var hardwareCursor: HardwareCursor? = nil

/// The hardware cursor's resource, made once the desktop is on a scanout;
/// in use only after `gpu cursor hardware` (see the top of this file).
var gpuCursor: HardwareCursor? = nil

/// Switch the pointer between the composited sprite and the device's
/// cursor plane, keeping it where it is (and hidden if it was). A line for
/// the shell.
func gpuSetCursor(hardware: Bool) -> String {
    if hardware {
        guard let hc = gpuCursor, let comp = compositor else { return "gpu: no hardware cursor" }
        if hardwareCursor != nil { return "gpu: cursor already hardware" }
        let shown = cursorLayer?.visible ?? false
        if let layer = cursorLayer {
            comp.remove(layer)
            cursorLayer = nil
        }
        hardwareCursor = hc
        if shown { cursorDraw(x: mouse.x, y: mouse.y) }
        return "gpu: cursor hardware (resource \(hc.resource))"
    }
    guard let hc = hardwareCursor else { return "gpu: cursor already software" }
    let shown = hc.visible
    hc.hide()
    hardwareCursor = nil
    if shown { cursorDraw(x: mouse.x, y: mouse.y) }
    return "gpu: cursor software (composited)"
}

// MARK: Switching and resizing

/// Make `next` the compositor's backend: relayout for its size, paint a
/// full frame into it, SET_SCANOUT, then free the previous resource. On
/// failure the previous backend comes back.
func gpuSwitch(to next: VirtioGPUScanout) throws(GPUError) {
    guard let comp = compositor else { throw .noDevice }
    let prevBackend = comp.backend, prevBack = comp.back
    comp.setBackend(next, back: next.surface)
    screenResized()
    comp.composite()
    do throws(GPUError) {
        try next.show()
    } catch {
        comp.setBackend(prevBackend, back: prevBack)
        screenResized()
        comp.composite()
        next.destroy()
        throw error
    }
    let prev = gpuScanout
    gpuScanout = next
    prev?.destroy()
}

/// The screen size (and scale) is the compositor's: fit the desktop layer,
/// the WM, the pointer and the cursor to it. Also after a display scale
/// change (display_scale.swift): the pointer keeps its place on the glass.
func screenResized() {
    guard let comp = compositor else { return }
    let b = comp.bounds
    if let d = display, d.compositor === comp { comp.setFrame(d.desktop, b) }
    if let wm = windowManager, wm.compositor === comp {
        wm.setScale(comp.scale)
        wm.setScreen(b)
    }
    var moved = false
    if mouse.scale != comp.scale {
        mouse.x = mouse.x * mouse.scale / comp.scale
        mouse.y = mouse.y * mouse.scale / comp.scale
        mouse.scale = comp.scale
        gpuCursor?.setScale(comp.scale, sprite: Sprite(art: cursorArt), ink: 0x00_0000, paper: 0xFF_FFFF)
        moved = true
    }
    if mouse.width != b.w || mouse.height != b.h {
        mouse.width = b.w
        mouse.height = b.h
        mouse.x = max(0, min(b.w - 1, mouse.x))
        mouse.y = max(0, min(b.h - 1, mouse.y))
        moved = true
    }
    if moved {
        if let hc = hardwareCursor, hc.visible { hc.move(x: mouse.x, y: mouse.y) }
        if let l = cursorLayer, l.visible { comp.move(l, to: Point(mouse.x, mouse.y)) }
    }
}

/// The smallest and largest screens a resize accepts.
let gpuMinWidth = 320, gpuMinHeight = 200

/// Move the desktop to a new resource of `width` x `height` on the same
/// scanout. Returns a line for the log or shell.
func gpuResize(width: Int, height: Int) -> String {
    guard let g = virtioGPU, let cur = gpuScanout else { return "gpu: no scanout in use" }
    guard width >= gpuMinWidth, height >= gpuMinHeight, width <= 16384, height <= 16384,
          width * height * 4 <= VirtioGPUScanout.maxBytes else {
        return "gpu: display \(width)x\(height) out of range, staying at \(cur.width)x\(cur.height)"
    }
    if width == cur.width && height == cur.height { return "gpu: display already \(width)x\(height)" }
    do throws(GPUError) {
        let next = try VirtioGPUScanout.create(gpu: g, scanout: cur.scanout, width: width, height: height,
                                               format: cur.format, scale: displayScaleFor(width: width, height: height))
        try gpuSwitch(to: next)
    } catch {
        return "gpu: resize to \(width)x\(height) failed: \(error.name)"
    }
    return "gpu: display resized to \(width)x\(height) (resource \(gpuScanout?.resource ?? 0))"
}

var gpuNextPoll: UInt64 = 0

/// Main loop (refreshStep), at most 10 times a second: a display-change
/// event re-reads the display info and resizes to the scanout's new size.
func gpuPollEvents() {
    guard let g = virtioGPU, ticks >= gpuNextPoll else { return }
    gpuNextPoll = ticks + timerHz / 10
    guard let events = g.transport.config32(VirtioGPUConfig.eventsRead), events & VirtioGPUConfig.eventDisplay != 0
    else { return }
    g.transport.setConfig32(VirtioGPUConfig.eventsClear, VirtioGPUConfig.eventDisplay)
    g.displayEvents += 1
    let modes: [GPUDisplayMode]
    do throws(GPUError) { modes = try g.displayInfo() } catch {
        print("gpu0: display event, GET_DISPLAY_INFO failed: \(error.name)")
        return
    }
    guard let cur = gpuScanout, cur.scanout < modes.count else { return }
    let m = modes[cur.scanout]
    print("gpu0: display event: scanout \(cur.scanout) \(m.rect.w)x\(m.rect.h)\(m.enabled ? "" : " (disabled)")")
    guard m.enabled, m.rect.w > 0, m.rect.h > 0, m.rect.w != cur.width || m.rect.h != cur.height else { return }
    print(gpuResize(width: m.rect.w, height: m.rect.h))
}

/// VK2: after probe: display info and EDID, then the desktop onto a
/// scanout, and a hardware cursor ready (when there is a console to move).
func gpuDisplayInit(_ g: VirtioGPU) {
    let modes: [GPUDisplayMode]
    do throws(GPUError) { modes = try g.displayInfo() } catch {
        print("gpu0: GET_DISPLAY_INFO failed: \(error.name); staying on the boot framebuffer")
        return
    }
    let scanout = modes.firstIndex(where: { $0.enabled }) ?? 0
    for (i, m) in modes.enumerated() where m.enabled {
        print("gpu0: scanout \(i): \(m.rect.w)x\(m.rect.h) at \(m.rect.x),\(m.rect.y)")
    }
    if g.transport.has(VirtioGPUFeature.edid) {
        do throws(GPUError) { g.edid = try g.getEDID(scanout: scanout) } catch {
            print("gpu0: GET_EDID failed: \(error.name)")
        }
        if !g.edid.isEmpty { print("gpu0: EDID \(edidSummary(g.edid))") }
    }
    guard let d = display, let comp = compositor, d.compositor === comp else {
        print("gpu0: no framebuffer console: scanout not used")
        return
    }
    guard let format = gpuFormat(channels: d.channels) else {
        print("gpu0: framebuffer pixel format has no virtio-gpu match: staying on it")
        return
    }
    do throws(GPUError) {
        let s = try VirtioGPUScanout.create(gpu: g, scanout: scanout, width: d.pixelWidth, height: d.pixelHeight,
                                            format: format, scale: comp.scale)
        try gpuSwitch(to: s)
    } catch {
        print("gpu0: scanout setup failed (\(error.name)): staying on the boot framebuffer")
        return
    }
    print("gpu0: desktop on \(comp.backend.name)")
    do throws(GPUError) {
        gpuCursor = try HardwareCursor.create(gpu: g, scanout: scanout, sprite: Sprite(art: cursorArt),
                                              ink: 0x00_0000, paper: 0xFF_FFFF, scale: comp.scale)
    } catch {
        print("gpu0: hardware cursor failed (\(error.name)): the compositor draws it")
        return
    }
    print("gpu0: hardware cursor ready on resource \(gpuCursor!.resource); the compositor draws the pointer (`gpu cursor hardware` to switch)")
}

/// "256 bytes, ok, preferred 1280x800" (header and checksum checked; the
/// first detailed timing is the preferred mode).
func edidSummary(_ e: [UInt8]) -> String {
    var s = "\(e.count) bytes"
    guard e.count >= 128 else { return s + ", too short" }
    s += edidValid(e) ? ", ok" : ", bad header/checksum"
    let dtd = 54
    if e[dtd] != 0 || e[dtd + 1] != 0 {
        let w = Int(e[dtd + 2]) | Int(e[dtd + 4] >> 4) << 8
        let h = Int(e[dtd + 5]) | Int(e[dtd + 7] >> 4) << 8
        s += ", preferred \(w)x\(h)"
    }
    return s
}

/// The base block's header (00 FF FF FF FF FF FF 00) and checksum.
func edidValid(_ e: [UInt8]) -> Bool {
    guard e.count >= 128, e[0] == 0, e[7] == 0 else { return false }
    for i in 1...6 where e[i] != 0xFF { return false }
    var sum: UInt8 = 0
    for i in 0..<128 { sum &+= e[i] }
    return sum == 0
}
