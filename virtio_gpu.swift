// VK1: virtio-gpu (1af4:1050) brought up on the virtio 1.x transport, as far
// as DRIVER_OK: features negotiated, the control and cursor queues set up,
// the device config read.
//
// VK2: the 2D commands (GET_DISPLAY_INFO, GET_EDID, RESOURCE_CREATE_2D,
// ATTACH/DETACH_BACKING, SET_SCANOUT, TRANSFER_TO_HOST_2D, RESOURCE_FLUSH,
// RESOURCE_UNREF) over the control queue (virtio_gpu_ctrl.swift), and the
// cursor queue. virtio_gpu_display.swift puts the desktop on a scanout and
// the pointer on the hardware cursor; once the guest sets a scanout, QEMU
// shows it instead of virtio-vga's VGA side.
//
// Features accepted when offered: EDID, and the ones VK3 needs (VIRGL,
// RESOURCE_BLOB, CONTEXT_INIT). Stock virtio-vga offers only EDID;
// virtio-vga-gl with venus=true offers all four. 2D works the same with
// VIRGL negotiated (QEMU then runs the 2D commands through virglrenderer),
// so nothing is narrowed. Polled: the queues are set up with interrupts
// suppressed and the function's INTx is disabled (no handler yet, and its
// line may be shared with the disk's).
//
// The device config is device data: num_scanouts and num_capsets are read
// once and bounds-checked (the spec allows at most 16 scanouts).
//
// Probe on CPU 0 from kernelMain; commands are serialized by the queues'
// locks.

enum VirtioGPUFeature {
    static let virgl: UInt64 = 1 << 0
    static let edid: UInt64 = 1 << 1
    static let resourceUUID: UInt64 = 1 << 2
    static let resourceBlob: UInt64 = 1 << 3
    static let contextInit: UInt64 = 1 << 4

    static func name(_ bit: Int) -> String? {
        switch bit {
        case 0: return "VIRGL"
        case 1: return "EDID"
        case 2: return "RESOURCE_UUID"
        case 3: return "RESOURCE_BLOB"
        case 4: return "CONTEXT_INIT"
        default: return nil
        }
    }
}

/// struct virtio_gpu_config.
enum VirtioGPUConfig {
    static let eventsRead = 0
    static let eventsClear = 4
    static let numScanouts = 8
    static let numCapsets = 12
    static let maxScanouts = 16
    /// events_read / events_clear bit: the display configuration changed.
    static let eventDisplay: UInt32 = 1
}

final class VirtioGPU {
    static let wantedFeatures = VirtioGPUFeature.edid | VirtioGPUFeature.virgl
        | VirtioGPUFeature.resourceBlob | VirtioGPUFeature.contextInit
    let transport: VirtioModern
    /// VK2a: queue 0, request/response (virtio_gpu_ctrl.swift).
    let control: GPUControlQueue
    /// VK2c: queue 1, fire-and-forget cursor commands.
    let cursor: GPUCursorQueue
    let numScanouts: Int
    let numCapsets: Int
    /// VK3c: the control queue completes through MSI-X (Vector.gpu).
    var controlInterrupts = false
    /// The last GET_DISPLAY_INFO (one per scanout).
    var modes: [GPUDisplayMode] = []
    /// GET_EDID of the scanout in use (empty without the EDID feature).
    var edid: [UInt8] = []
    /// Display-change events seen (config events_read, VIRTIO_GPU_EVENT_DISPLAY).
    var displayEvents = 0
    /// Resource ids handed out (never 0; under gpuControlLock).
    private var lastResourceID: UInt32 = 0

    private init(transport: VirtioModern, control: GPUControlQueue, cursor: GPUCursorQueue, numScanouts: Int,
                 numCapsets: Int) {
        self.transport = transport
        self.control = control
        self.cursor = cursor
        self.numScanouts = numScanouts
        self.numCapsets = numCapsets
    }

    /// The 1.x init sequence up to DRIVER_OK. nil (with a message) if the
    /// device isn't usable.
    static func probe(_ dev: PCIDevice) -> VirtioGPU? {
        guard let v = VirtioModern.open(dev, name: "gpu0") else { return nil }
        v.disableINTx()
        guard v.negotiate(wantedFeatures) else { return nil }
        // VK3c: with the 3D features, MSI-X for fence completions (before
        // the queues: they bind to its vector). Without, stay polled.
        let threeD = v.has(VirtioGPUFeature.virgl) && v.has(VirtioGPUFeature.resourceBlob)
            && v.has(VirtioGPUFeature.contextInit)
        let msix = threeD && v.enableMSIX(vector: Vector.gpu) // (probe: CPU 0)
        guard let scanouts = v.config32(VirtioGPUConfig.numScanouts),
              let capsets = v.config32(VirtioGPUConfig.numCapsets) else {
            return v.fail("device config too short")
        }
        guard scanouts >= 1, scanouts <= UInt32(VirtioGPUConfig.maxScanouts) else {
            return v.fail("bad num_scanouts \(scanouts)")
        }
        guard capsets <= 64 else { return v.fail("bad num_capsets \(capsets)") }
        guard let controlQ = v.setupQueue(0, maxSize: 64) else { return v.fail("control queue unusable") }
        guard let cursorQ = v.setupQueue(1, maxSize: 16) else { return v.fail("cursor queue unusable") }
        guard let control = GPUControlQueue(queue: controlQ), let cursor = GPUCursorQueue(queue: cursorQ) else {
            return v.fail("no memory for command buffers")
        }
        let g = VirtioGPU(transport: v, control: control, cursor: cursor,
                          numScanouts: Int(scanouts), numCapsets: Int(capsets))
        if msix && controlQ.vectorBound {
            control.queue.suppressInterrupts(false) // control completions interrupt; cursor stays quiet
            g.controlInterrupts = true
        } else if msix {
            print("gpu0: the device refused the MSI-X queue vector; polling")
        }
        v.driverOK()
        return g
    }

    /// A fresh resource id (1, 2, ...; never reused, never 0).
    func newResourceID() -> UInt32 {
        let f = gpuControlLock.acquireIRQ()
        lastResourceID &+= 1
        if lastResourceID == 0 { lastResourceID = 1 }
        let id = lastResourceID
        gpuControlLock.releaseIRQ(f)
        return id
    }

    // MARK: VK2a: 2D commands (each waits for its response)

    /// GET_DISPLAY_INFO: one mode per scanout (also kept in `modes`).
    @discardableResult
    func displayInfo() throws(GPUError) -> [GPUDisplayMode] {
        let n = numScanouts
        let m = try control.call(GPUCmd.getDisplayInfo, expect: GPUResp.okDisplayInfo,
                                 minLength: GPUControlQueue.headerSize + VirtioGPUConfig.maxScanouts * 24,
                                 build: { _ in GPUControlQueue.headerSize }) { r, _ in
            var out: [GPUDisplayMode] = []
            for i in 0..<n {
                let at = GPUControlQueue.headerSize + 24 * i
                out.append(GPUDisplayMode(
                    rect: Rect(Int(r.gpu32(at)), Int(r.gpu32(at + 4)), Int(r.gpu32(at + 8)), Int(r.gpu32(at + 12))),
                    enabled: r.gpu32(at + 16) != 0, flags: r.gpu32(at + 20)))
            }
            return out
        }
        modes = m
        return m
    }

    /// GET_EDID for `scanout` (needs the EDID feature): the blob, at most
    /// 1024 bytes and never past what the device wrote.
    func getEDID(scanout: Int) throws(GPUError) -> [UInt8] {
        guard transport.has(VirtioGPUFeature.edid) else { throw .badRequest }
        guard scanout >= 0, scanout < 16 else { throw .badRequest }
        return try control.call(GPUCmd.getEDID, expect: GPUResp.okEDID, minLength: 32,
                                build: { q in q.gpuPut32(24, UInt32(scanout)); return 32 }) { r, length in
            let size = min(Int(r.gpu32(24)), 1024, length - 32)
            var out: [UInt8] = []
            out.reserveCapacity(max(size, 0))
            for i in 0..<max(size, 0) { out.append(r.load(fromByteOffset: 32 + i, as: UInt8.self)) }
            return out
        }
    }

    func createResource2D(_ id: UInt32, format: UInt32, width: Int, height: Int) throws(GPUError) {
        guard width >= 0, height >= 0, width <= 0xFFFF_FFFF, height <= 0xFFFF_FFFF else { throw .badRequest }
        try control.call(GPUCmd.resourceCreate2D) { q in
            q.gpuPut32(24, id)
            q.gpuPut32(28, format)
            q.gpuPut32(32, UInt32(width))
            q.gpuPut32(36, UInt32(height))
            return 40
        }
    }

    func unref(_ id: UInt32) throws(GPUError) {
        try control.call(GPUCmd.resourceUnref) { q in q.gpuPut32(24, id); return 32 }
    }

    /// Entries that fit in the request area after the 32-byte header.
    static let inlineBackingEntries = (GPUControlQueue.requestBytes - 32) / 16
    /// QEMU's limit, and ours.
    static let maxBackingEntries = 16384

    /// RESOURCE_ATTACH_BACKING: guest memory as a scatter list of runs
    /// (physical address, bytes). Up to 62 entries go in the request; more
    /// in an extra buffer of frames (freed afterwards, or kept if the
    /// device never answered and may still read it).
    func attachBacking(_ id: UInt32, _ runs: [(phys: UInt, length: Int)]) throws(GPUError) {
        guard !runs.isEmpty, runs.count <= VirtioGPU.maxBackingEntries else { throw .badRequest }
        for r in runs where r.length <= 0 || r.length > 0xFFFF_FFFF { throw .badRequest }
        func put(_ p: UnsafeMutableRawPointer, _ i: Int) {
            p.gpuPut64(16 * i, UInt64(runs[i].phys))
            p.gpuPut32(16 * i + 8, UInt32(runs[i].length))
            p.gpuPut32(16 * i + 12, 0)
        }
        if runs.count <= VirtioGPU.inlineBackingEntries {
            try control.call(GPUCmd.resourceAttachBacking) { q in
                q.gpuPut32(24, id)
                q.gpuPut32(28, UInt32(runs.count))
                for i in 0..<runs.count { put(q + 32, i) }
                return 32 + 16 * runs.count
            }
            return
        }
        let bytes = 16 * runs.count
        let frames = (bytes + frameSize - 1) / frameSize
        guard let phys = pmm.allocate(count: frames) else { throw .outOfMemory }
        let list = pmm.identity(phys)
        for i in 0..<runs.count { put(list, i) }
        do throws(GPUError) {
            try control.call(GPUCmd.resourceAttachBacking, extra: (phys, bytes)) { q in
                q.gpuPut32(24, id)
                q.gpuPut32(28, UInt32(runs.count))
                return 32
            }
        } catch {
            if error != .timeout { pmm.free(phys, count: frames) }
            throw error
        }
        pmm.free(phys, count: frames)
    }

    func detachBacking(_ id: UInt32) throws(GPUError) {
        try control.call(GPUCmd.resourceDetachBacking) { q in q.gpuPut32(24, id); return 32 }
    }

    /// SET_SCANOUT: show `rect` of resource `id` on `scanout` (id 0: off).
    func setScanout(_ scanout: Int, resource id: UInt32, rect: Rect) throws(GPUError) {
        guard scanout >= 0, scanout <= 0xFFFF_FFFF, let r = GPURect(rect) else { throw .badRequest }
        try control.call(GPUCmd.setScanout) { q in
            r.put(q, 24)
            q.gpuPut32(40, UInt32(scanout))
            q.gpuPut32(44, id)
            return 48
        }
    }

    /// TRANSFER_TO_HOST_2D: copy `rect` from the backing (starting at byte
    /// `offset`, rows of the resource's width) into the host resource.
    func transferToHost2D(_ id: UInt32, rect: Rect, offset: UInt64, fence: GPUFence = .none) throws(GPUError) {
        guard let r = GPURect(rect) else { throw .badRequest }
        try control.call(GPUCmd.transferToHost2D, fence: fence) { q in
            r.put(q, 24)
            q.gpuPut64(40, offset)
            q.gpuPut32(48, id)
            return 56
        }
    }

    /// RESOURCE_FLUSH: `rect` of resource `id` changed; update the scanouts
    /// showing it.
    func flush(_ id: UInt32, rect: Rect, fence: GPUFence = .none) throws(GPUError) {
        guard let r = GPURect(rect) else { throw .badRequest }
        try control.call(GPUCmd.resourceFlush, fence: fence) { q in
            r.put(q, 24)
            q.gpuPut32(40, id)
            return 48
        }
    }
}

/// One scanout of GET_DISPLAY_INFO (device data, as reported).
struct GPUDisplayMode {
    var rect: Rect
    var enabled: Bool
    var flags: UInt32
}

/// virtio_gpu_rect: x, y, width, height as u32 (all non-negative).
struct GPURect {
    var x: UInt32, y: UInt32, w: UInt32, h: UInt32

    init?(_ r: Rect) {
        guard r.x >= 0, r.y >= 0, r.w >= 0, r.h >= 0, r.x <= 0xFFFF_FFFF, r.y <= 0xFFFF_FFFF,
              r.w <= 0xFFFF_FFFF, r.h <= 0xFFFF_FFFF else { return nil }
        x = UInt32(r.x); y = UInt32(r.y); w = UInt32(r.w); h = UInt32(r.h)
    }

    func put(_ p: UnsafeMutableRawPointer, _ off: Int) {
        p.gpuPut32(off, x)
        p.gpuPut32(off + 4, y)
        p.gpuPut32(off + 8, w)
        p.gpuPut32(off + 12, h)
    }
}

// MARK: VK2c: the cursor queue

/// Guards the cursor queue (a global, like gpuControlLock).
var gpuCursorLock = SpinLock()

/// Queue 1: UPDATE_CURSOR / MOVE_CURSOR, 56 bytes each, one descriptor, no
/// response (the device returns the buffer with length 0). Each descriptor
/// has its own 64-byte buffer in one frame; used ones are reaped before
/// each send. A full queue (a stuck device) drops the command.
final class GPUCursorQueue {
    static let commandBytes = 56
    private(set) var queue: VirtQueue
    let memPhys: UInt
    let mem: UnsafeMutableRawPointer
    /// Per descriptor, under gpuCursorLock (fixed storage: no copies).
    private let busy: UnsafeMutablePointer<Bool>
    private let count: Int
    private(set) var sent = 0
    private(set) var dropped = 0
    private(set) var strays = 0

    init?(queue: VirtQueue) {
        guard queue.size * 64 <= frameSize, let phys = pmm.allocate(count: 1) else { return nil }
        self.queue = queue
        memPhys = phys
        mem = pmm.identity(phys)
        mem.initializeMemory(as: UInt8.self, repeating: 0, count: frameSize)
        count = queue.size
        busy = .allocate(capacity: queue.size)
        busy.initialize(repeating: false, count: queue.size)
    }

    private func reapLocked() {
        while let u = queue.popUsed() {
            if u.id >= 0 && u.id < count && busy[u.id] { busy[u.id] = false } else { strays += 1 }
        }
    }

    /// Send one cursor command. False if it was dropped (queue full for the
    /// whole wait). No allocation.
    @discardableResult
    func send(type: UInt32, scanout: Int, x: Int, y: Int, resource: UInt32, hotX: Int, hotY: Int) -> Bool {
        var w = GPUWait()
        while true {
            let f = gpuCursorLock.acquireIRQ()
            reapLocked()
            var slot = -1
            for i in 0..<count where !busy[i] { slot = i; break }
            if slot >= 0 {
                let p = mem + 64 * slot
                p.initializeMemory(as: UInt8.self, repeating: 0, count: 64)
                p.gpuPut32(0, type)
                p.gpuPut32(24, UInt32(truncatingIfNeeded: max(scanout, 0)))
                p.gpuPut32(28, UInt32(truncatingIfNeeded: max(x, 0)))
                p.gpuPut32(32, UInt32(truncatingIfNeeded: max(y, 0)))
                p.gpuPut32(40, resource)
                p.gpuPut32(44, UInt32(truncatingIfNeeded: max(hotX, 0)))
                p.gpuPut32(48, UInt32(truncatingIfNeeded: max(hotY, 0)))
                busy[slot] = true
                queue.setDescriptor(slot, memPhys + UInt(64 * slot), GPUCursorQueue.commandBytes, 0)
                queue.publish(slot)
                queue.commit()
                queue.notify()
                sent += 1
                gpuCursorLock.releaseIRQ(f)
                return true
            }
            gpuCursorLock.releaseIRQ(f)
            if w.expired() {
                dropped += 1
                return false
            }
        }
    }
}

/// The machine's virtio-gpu (one supported), once gpuInit found it.
var virtioGPU: VirtioGPU? = nil

/// VK1: bring up the first virtio-gpu function, if any. After pciInit.
func gpuInit() {
    guard let dev = virtioFind([VirtioPCIID.gpu]).first else { return }
    guard let gpu = VirtioGPU.probe(dev) else { return }
    virtioGPU = gpu
    let shm = gpu.transport.sharedMemory.isEmpty ? "" : ", host-visible \(gpu.transport.sharedMemory[0].length >> 20) MiB"
    print("gpu0: virtio-gpu at \(dev.location), \(gpu.numScanouts) scanout(s), \(gpu.numCapsets) capset(s)\(shm)")
    gpuDisplayInit(gpu) // VK2: the desktop onto a scanout, hardware cursor resource
    gpu3DInit(gpu, interrupts: gpu.controlInterrupts) // VK3: capsets, contexts, blobs, fences
}

/// `gpu`: the device, its status and negotiated features.
func gpuLines() -> [String] {
    guard let g = virtioGPU else { return ["no virtio-gpu"] }
    let v = g.transport
    let s = v.status
    var lines = ["gpu0: virtio-gpu at \(v.pci.location), status 0x\(hexDigits(UInt64(s), 2))"
        + (s & VirtioStatus.driverOK != 0 ? " DRIVER_OK" : "") + (s & VirtioStatus.needsReset != 0 ? " NEEDS_RESET" : "")
        + (s & VirtioStatus.failed != 0 ? " FAILED" : "")]
    lines.append("  offered:    " + virtioFeatureNames(v.deviceFeatures, deviceName: VirtioGPUFeature.name))
    lines.append("  negotiated: " + virtioFeatureNames(v.features, deviceName: VirtioGPUFeature.name))
    lines.append("  scanouts \(g.numScanouts), capsets \(g.numCapsets), queues control \(g.control.queue.size) cursor \(g.cursor.queue.size)")
    for m in v.sharedMemory {
        lines.append("  shared memory \(m.id): \(m.length >> 20) MiB at 0x\(hexDigits(m.phys, 8)) (bar \(m.bar))")
    }
    lines.append(g.controlInterrupts ? "  irq: msi-x vector 0x\(hexDigits(UInt64(Vector.gpu), 2)) (control queue), \(gpuInterrupts) interrupts" : "  irq: none (polled)")
    let c = g.control
    lines.append("  control: \(c.slotCount) slots, \(c.submitted) submitted, \(c.completed) completed, \(c.failures) errors, \(c.timeouts) timeouts, \(c.strays) strays")
    for (i, m) in g.modes.enumerated() where m.enabled || i == 0 {
        lines.append("  display \(i): \(m.rect.w)x\(m.rect.h)\(m.enabled ? "" : " disabled")")
    }
    if !g.edid.isEmpty { lines.append("  edid: \(edidSummary(g.edid))") }
    if let g3 = gpu3D { lines += g3.lines() }
    lines.append("  events: \(g.displayEvents) display change(s)")
    if let s = gpuScanout {
        lines.append("  scanout: \(s.name), \(s.presents) frames, \(s.transfers) transfers, \(s.flushes) flushes, \(s.errors) errors"
            + (s.lastError.map { " (last \($0.name))" } ?? ""))
    } else {
        lines.append("  scanout: not used (boot framebuffer)")
    }
    if let hc = hardwareCursor {
        lines.append("  cursor: hardware, resource \(hc.resource), at \(hc.x),\(hc.y)\(hc.visible ? "" : " hidden"), \(hc.updates) updates, \(hc.moves) moves, \(g.cursor.sent) sent, \(g.cursor.dropped) dropped")
    } else if let hc = gpuCursor {
        lines.append("  cursor: software (composited); hardware cursor ready on resource \(hc.resource)")
    } else {
        lines.append("  cursor: software (composited)")
    }
    return lines
}

func gpuTests(_ t: inout SelfTest) {
    gpuErrorTests(&t) // VK2: pure checks, any machine
    guard let g = virtioGPU else {
        if virtioFind([VirtioPCIID.gpu]).isEmpty {
            puts("  note no virtio-gpu: gpu tests skipped\n")
        } else {
            t.check("VK1: the virtio-gpu came up", false)
        }
        return
    }
    let v = g.transport
    t.check("VK1: virtio-gpu reached DRIVER_OK (VERSION_1, no NEEDS_RESET/FAILED)",
            v.status & VirtioStatus.driverOK != 0 && v.status & (VirtioStatus.needsReset | VirtioStatus.failed) == 0
                && v.has(VirtioFeature.version1))
    t.check("VK1: virtio-gpu config: num_scanouts 1...16, num_capsets read",
            g.numScanouts >= 1 && g.numScanouts <= 16 && v.config32(VirtioGPUConfig.numScanouts) == UInt32(g.numScanouts)
                && v.config32(VirtioGPUConfig.numCapsets) == UInt32(g.numCapsets))
    t.check("VK1: only offered features negotiated", v.features & ~v.deviceFeatures == 0)
    t.check("VK1: control and cursor queues set up", g.control.queue.size >= 1 && g.cursor.queue.size >= 1
        && g.control.queue.notifyAddress != nil && g.cursor.queue.notifyAddress != nil)
    t.check("VK1: device config reads past the block are refused",
            v.config32(v.deviceLength) == nil && v.config8(-1) == nil && v.config16(1) == nil)
    if v.has(VirtioGPUFeature.virgl) {
        // virtio-vga-gl (--venus): the 3D features and the host-visible region.
        t.check("VK1: 3D virtio-gpu offers capsets and a host-visible region",
                g.numCapsets >= 1 && v.sharedMemory.contains(where: { $0.id == 1 && $0.length > 0 }))
    }
    gpu2DTests(&t, g) // VK2
}
