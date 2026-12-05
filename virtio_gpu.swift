// VK1: virtio-gpu (1af4:1050) brought up on the virtio 1.x transport, as far
// as DRIVER_OK: features negotiated, the control and cursor queues set up,
// the device config read. Nothing is submitted yet (VK2 adds the control
// queue commands and scanout; VK3 the 3D features), so QEMU keeps showing
// the VGA side of virtio-vga and the Limine framebuffer is untouched.
//
// Features accepted when offered: EDID, and the ones VK3 needs (VIRGL,
// RESOURCE_BLOB, CONTEXT_INIT). Stock virtio-vga offers only EDID;
// virtio-vga-gl with venus=true offers all four. Polled: the queues are set
// up with interrupts suppressed and the function's INTx is disabled (no
// handler yet, and its line may be shared with the disk's).
//
// The device config is device data: num_scanouts and num_capsets are read
// once and bounds-checked (the spec allows at most 16 scanouts).
//
// CPU 0 only (probe from kernelMain; the shell command only reads).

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
}

final class VirtioGPU {
    static let wantedFeatures = VirtioGPUFeature.edid | VirtioGPUFeature.virgl
        | VirtioGPUFeature.resourceBlob | VirtioGPUFeature.contextInit
    let transport: VirtioModern
    var control: VirtQueue
    var cursor: VirtQueue
    let numScanouts: Int
    let numCapsets: Int

    private init(transport: VirtioModern, control: VirtQueue, cursor: VirtQueue, numScanouts: Int, numCapsets: Int) {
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
        guard let scanouts = v.config32(VirtioGPUConfig.numScanouts),
              let capsets = v.config32(VirtioGPUConfig.numCapsets) else {
            return v.fail("device config too short")
        }
        guard scanouts >= 1, scanouts <= UInt32(VirtioGPUConfig.maxScanouts) else {
            return v.fail("bad num_scanouts \(scanouts)")
        }
        guard capsets <= 64 else { return v.fail("bad num_capsets \(capsets)") }
        guard let control = v.setupQueue(0, maxSize: 64) else { return v.fail("control queue unusable") }
        guard let cursor = v.setupQueue(1, maxSize: 16) else { return v.fail("cursor queue unusable") }
        v.driverOK()
        return VirtioGPU(transport: v, control: control, cursor: cursor,
                         numScanouts: Int(scanouts), numCapsets: Int(capsets))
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
    lines.append("  scanouts \(g.numScanouts), capsets \(g.numCapsets), queues control \(g.control.size) cursor \(g.cursor.size)")
    for m in v.sharedMemory {
        lines.append("  shared memory \(m.id): \(m.length >> 20) MiB at 0x\(hexDigits(m.phys, 8)) (bar \(m.bar))")
    }
    lines.append("  irq: none (polled)")
    return lines
}

func gpuTests(_ t: inout SelfTest) {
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
    t.check("VK1: control and cursor queues set up", g.control.size >= 1 && g.cursor.size >= 1
        && g.control.notifyAddress != nil && g.cursor.notifyAddress != nil)
    t.check("VK1: device config reads past the block are refused",
            v.config32(v.deviceLength) == nil && v.config8(-1) == nil && v.config16(1) == nil)
    if v.has(VirtioGPUFeature.virgl) {
        // virtio-vga-gl (--venus): the 3D features and the host-visible region.
        t.check("VK1: 3D virtio-gpu offers capsets and a host-visible region",
                g.numCapsets >= 1 && v.sharedMemory.contains(where: { $0.id == 1 && $0.length > 0 }))
    }
}
