// VK2 selftests: the control queue, 2D resources, the scanout backend and
// the hardware cursor, on the live device (run.sh --gpu / --venus).

/// Typed errors for every response type (no device needed).
func gpuErrorTests(_ t: inout SelfTest) {
    t.check("VK2: every ERR_* response is its own typed error",
            GPUError.from(type: GPUResp.errUnspec) == .unspecified
                && GPUError.from(type: GPUResp.errOutOfMemory) == .outOfMemory
                && GPUError.from(type: GPUResp.errInvalidScanoutID) == .invalidScanoutID
                && GPUError.from(type: GPUResp.errInvalidResourceID) == .invalidResourceID
                && GPUError.from(type: GPUResp.errInvalidContextID) == .invalidContextID
                && GPUError.from(type: GPUResp.errInvalidParameter) == .invalidParameter
                && GPUError.from(type: 0x12FF) == .deviceError(0x12FF))
    t.check("VK2: an unexpected response type is an error too",
            GPUError.from(type: GPUResp.okEDID) == .unexpectedResponse(GPUResp.okEDID)
                && GPUError.from(type: 0) == .unexpectedResponse(0)
                && GPUError.from(type: 0xFFFF_FFFF) == .unexpectedResponse(0xFFFF_FFFF))
    t.check("VK2: virtio_gpu_rect refuses negative values",
            GPURect(Rect(-1, 0, 4, 4)) == nil && GPURect(Rect(0, 0, 4, -4)) == nil && GPURect(Rect(1, 2, 3, 4)) != nil)
    var ch = InlineArray<6, UInt8>(repeating: 8)
    ch[1] = 16; ch[3] = 8; ch[5] = 0
    let bgrx = gpuFormat(channels: ch)
    ch[1] = 0; ch[5] = 16
    let rgbx = gpuFormat(channels: ch)
    ch[0] = 5
    t.check("VK2: pixel formats: B8G8R8X8, R8G8B8X8, none for 5-bit red",
            bgrx == GPUFormat.b8g8r8x8 && rgbx == GPUFormat.r8g8b8x8 && gpuFormat(channels: ch) == nil)
    var edid = [UInt8](repeating: 0, count: 128)
    for i in 1...6 { edid[i] = 0xFF }
    edid[54] = 1; edid[56] = 0x00; edid[58] = 0x50; edid[59] = 0x20; edid[61] = 0x30
    var sum: UInt8 = 0
    for i in 0..<127 { sum &+= edid[i] }
    edid[127] = 0 &- sum
    t.check("VK2: EDID summary: header, checksum, preferred mode",
            edidSummary(edid) == "128 bytes, ok, preferred 1280x800" && edidSummary([1, 2]) == "2 bytes, too short")
}

/// Did `body` throw exactly `want`?
func gpuThrows(_ want: GPUError, _ body: () throws(GPUError) -> Void) -> Bool {
    do throws(GPUError) { try body() } catch { return error == want }
    return false
}

func gpuSucceeds(_ body: () throws(GPUError) -> Void) -> Bool {
    do throws(GPUError) { try body() } catch {
        print("  note gpu error: \(error.name)")
        return false
    }
    return true
}

func gpu2DTests(_ t: inout SelfTest, _ g: VirtioGPU) {
    let c = g.control
    let before = (c.timeouts, c.strays)

    // VK2a: display info and EDID.
    var modes: [GPUDisplayMode] = []
    t.check("VK2: GET_DISPLAY_INFO: one mode per scanout, scanout 0 enabled with a size",
            gpuSucceeds { () throws(GPUError) in modes = try g.displayInfo() } && modes.count == g.numScanouts
                && modes[0].enabled && modes[0].rect.w > 0 && modes[0].rect.h > 0)
    if g.transport.has(VirtioGPUFeature.edid) {
        var e: [UInt8] = []
        t.check("VK2: GET_EDID: a well-formed EDID block",
                gpuSucceeds { () throws(GPUError) in e = try g.getEDID(scanout: 0) } && e.count >= 128 && edidValid(e))
    }

    // VK2b: the desktop is on the scanout.
    guard let s = gpuScanout, let comp = compositor else {
        t.check("VK2: the desktop runs on a virtio-gpu scanout", false)
        return
    }
    t.check("VK2: the desktop runs on a virtio-gpu scanout (the back buffer is the resource's backing)",
            comp.backend === s && comp.back === s.surface && comp.width == s.width && comp.height == s.height)
    let t0 = s.transfers, f0 = s.flushes, e0 = s.errors
    comp.damage(Rect(3, 5, 40, 20))
    comp.damage(Rect(200, 100, 16, 16))
    comp.composite()
    t.check("VK2: present = a transfer per damaged rect and one flush, no errors",
            s.transfers == t0 + 2 && s.flushes == f0 + 1 && s.errors == e0)
    let heapBefore = HeapUsage()
    for i in 0..<10 {
        comp.damage(Rect(i * 7, i * 5, 30, 10))
        comp.composite()
    }
    t.check("VK2: compositing to the scanout doesn't allocate", HeapUsage() == heapBefore && s.errors == e0)

    // A test resource: 64x48, backing in two separate runs.
    let w = 64, h = 48
    let id = g.newResourceID()
    let a = pmm.allocate(count: 1), b = pmm.allocate(count: 2)
    t.check("VK2: RESOURCE_CREATE_2D",
            gpuSucceeds { () throws(GPUError) in try g.createResource2D(id, format: GPUFormat.b8g8r8x8, width: w, height: h) })
    if let a, let b {
        let pa = pmm.identity(a).assumingMemoryBound(to: UInt32.self)
        let pb = pmm.identity(b).assumingMemoryBound(to: UInt32.self)
        for i in 0..<1024 { pa[i] = 0x00FF_0000 }
        for i in 0..<2048 { pb[i] = 0x0000_FF00 }
        t.check("VK2: RESOURCE_ATTACH_BACKING with a two-run scatter list",
                gpuSucceeds { () throws(GPUError) in try g.attachBacking(id, [(a, 4096), (b, 8192)]) })
    }
    t.check("VK2: TRANSFER_TO_HOST_2D (all, and a rect at an offset)",
            gpuSucceeds { () throws(GPUError) in try g.transferToHost2D(id, rect: Rect(0, 0, w, h), offset: 0) }
                && gpuSucceeds { () throws(GPUError) in try g.transferToHost2D(id, rect: Rect(8, 20, 16, 8), offset: UInt64((20 * w + 8) * 4)) })
    let fenceBefore = c.nextFence
    t.check("VK2: a fenced RESOURCE_FLUSH comes back with its fence",
            gpuSucceeds { () throws(GPUError) in try g.flush(id, rect: Rect(0, 0, w, h), fence: .fence) } && c.nextFence == fenceBefore + 1)
    t.check("VK2: SET_SCANOUT to the test resource and back to the desktop",
            gpuSucceeds { () throws(GPUError) in try g.setScanout(s.scanout, resource: id, rect: Rect(0, 0, w, h)) }
                && gpuSucceeds { () throws(GPUError) in try g.flush(id, rect: Rect(0, 0, w, h)) }
                && gpuSucceeds { () throws(GPUError) in try s.show() })
    comp.damage(comp.bounds)
    comp.composite()

    // Error paths: each ERR_* the device sends comes back typed.
    t.check("VK2: unknown resource id -> ERR_INVALID_RESOURCE_ID (unref)",
            gpuThrows(.invalidResourceID) { () throws(GPUError) in try g.unref(0x7FFF_FFF0) })
    t.check("VK2: resource id 0 or one in use -> ERR_INVALID_RESOURCE_ID",
            gpuThrows(.invalidResourceID) { () throws(GPUError) in try g.createResource2D(0, format: GPUFormat.b8g8r8x8, width: 4, height: 4) }
                && gpuThrows(.invalidResourceID) { () throws(GPUError) in try g.createResource2D(id, format: GPUFormat.b8g8r8x8, width: 4, height: 4) })
    t.check("VK2: scanout 16 -> ERR_INVALID_SCANOUT_ID",
            gpuThrows(.invalidScanoutID) { () throws(GPUError) in try g.setScanout(16, resource: id, rect: Rect(0, 0, w, h)) })
    if !g.transport.has(VirtioGPUFeature.virgl) {
        // QEMU's virgl path doesn't check these: a flush or transfer of an
        // unknown resource, a transfer past the edge, an unknown format.
        t.check("VK2: unknown resource id -> ERR_INVALID_RESOURCE_ID (flush, transfer)",
                gpuThrows(.invalidResourceID) { () throws(GPUError) in try g.flush(0x7FFF_FFF0, rect: Rect(0, 0, 1, 1)) }
                    && gpuThrows(.invalidResourceID) { () throws(GPUError) in
                        try g.transferToHost2D(0x7FFF_FFF0, rect: Rect(0, 0, 1, 1), offset: 0) })
        t.check("VK2: a transfer past the resource -> ERR_INVALID_PARAMETER",
                gpuThrows(.invalidParameter) { () throws(GPUError) in try g.transferToHost2D(id, rect: Rect(60, 0, 8, 8), offset: 240) })
        t.check("VK2: an unknown format -> ERR_INVALID_PARAMETER",
                gpuThrows(.invalidParameter) { () throws(GPUError) in try g.createResource2D(g.newResourceID(), format: 9999, width: 4, height: 4) })
    }
    t.check("VK2: an unknown command -> ERR_UNSPEC",
            gpuThrows(.unspecified) { () throws(GPUError) in try c.call(0x01FF) { _ in GPUControlQueue.headerSize } })
    t.check("VK2: bad requests are refused before they reach the device",
            gpuThrows(.badRequest) { () throws(GPUError) in try g.attachBacking(id, []) }
                && gpuThrows(.badRequest) { () throws(GPUError) in try g.setScanout(0, resource: id, rect: Rect(-1, 0, 4, 4)) }
                && gpuThrows(.badRequest) { () throws(GPUError) in try c.call(GPUCmd.resourceFlush) { _ in 2000 } })

    t.check("VK2: DETACH_BACKING and UNREF; a second UNREF -> ERR_INVALID_RESOURCE_ID",
            gpuSucceeds { () throws(GPUError) in try g.detachBacking(id) } && gpuSucceeds { () throws(GPUError) in try g.unref(id) }
                && gpuThrows(.invalidResourceID) { () throws(GPUError) in try g.unref(id) })
    if let a { pmm.free(a, count: 1) }
    if let b { pmm.free(b, count: 2) }

    // More than 62 entries: the scatter list goes in an extra buffer.
    let big = g.newResourceID()
    if let p = pmm.allocate(count: 16) {
        var runs: [(phys: UInt, length: Int)] = []
        for i in 0..<64 { runs.append((p + UInt(i * 1024), 1024)) }
        t.check("VK2: a 64-entry scatter list (extra descriptor) attaches and transfers",
                gpuSucceeds { () throws(GPUError) in try g.createResource2D(big, format: GPUFormat.b8g8r8x8, width: 128, height: 128) }
                    && gpuSucceeds { () throws(GPUError) in try g.attachBacking(big, runs) }
                    && gpuSucceeds { () throws(GPUError) in try g.transferToHost2D(big, rect: Rect(0, 0, 128, 128), offset: 0) }
                    && gpuSucceeds { () throws(GPUError) in try g.unref(big) })
        pmm.free(p, count: 16)
    }

    // VK2c: the hardware cursor: made at boot, the sprite in use until
    // `gpu cursor hardware` (QEMU's gtk/sdl windows hide the device cursor
    // under a mouse grab).
    if let hc = gpuCursor {
        let wasHardware = hardwareCursor != nil
        if !wasHardware {
            t.check("VK2: the composited sprite is the default pointer", cursorLayer != nil)
        }
        _ = gpuSetCursor(hardware: true)
        let sent = g.cursor.sent
        let x = mouse.x, y = mouse.y
        cursorMove(x: 10, y: 12)
        cursorMove(x: x, y: y)
        t.check("VK2: hardware cursor: moves go to the cursor queue, no sprite layer",
                hardwareCursor === hc && g.cursor.sent == sent + 2 && g.cursor.dropped == 0 && hc.x == x
                    && cursorLayer == nil)
        _ = gpuSetCursor(hardware: false)
        t.check("VK2: back to the composited sprite, hardware cursor hidden",
                hardwareCursor == nil && !hc.visible && cursorLayer?.visible == true
                    && cursorLayer?.frame.origin == Point(x, y))
        if wasHardware { _ = gpuSetCursor(hardware: true) }
    } else {
        t.check("VK2: hardware cursor resource made", false)
    }

    t.check("VK2: every control slot is free again, no timeouts or stray completions",
            c.busySlots == 0 && c.timeouts == before.0 && c.strays == before.1)
}
