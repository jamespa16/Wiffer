// VK1b: the virtio 1.x ("modern") PCI transport, for every virtio driver.
//
// A modern function describes its register blocks with vendor-specific PCI
// capabilities (cfg_type common / notify / ISR / device / PCI-cfg / shared
// memory), each naming a memory BAR, an offset and a length. VirtioModern
// parses them (device data: anything malformed or outside its BAR is
// dropped), maps the blocks it uses uncached with mapMMIO, and runs the 1.x
// init sequence:
//
//   open        reset (and wait for 0), ACKNOWLEDGE, DRIVER; read the 64-bit
//               device features
//   negotiate   accept wanted & offered, always VIRTIO_F_VERSION_1; set
//               FEATURES_OK and re-read it (the device may refuse)
//   enableMSIX  optional: pciEnableMSIX (one vector, table entry 0), config
//               changes on no vector
//   setupQueue  per queue: size (capped, a power of two), the three ring
//               addresses, the MSI-X vector (read back), queue_enable; the
//               queue's notify register is notify base + queue_notify_off *
//               notify_off_multiplier, checked against the notify block
//   driverOK    DRIVER_OK; the device runs
//
// Device-specific config reads are bounded by the device block's length and
// return nil past it; multi-word reads retry on config_generation. Shared
// memory regions (cfg_type 8, e.g. virtio-gpu's host-visible region) are
// recorded with their 64-bit offset and length, not mapped: their users map
// what they need.
//
// CPU 0 only (probe time), like the drivers on top. No legacy transport.

enum VirtioStatus {
    static let acknowledge: UInt8 = 1
    static let driver: UInt8 = 2
    static let driverOK: UInt8 = 4
    static let featuresOK: UInt8 = 8
    static let needsReset: UInt8 = 0x40
    static let failed: UInt8 = 0x80
}

/// Transport feature bits (virtio 1.x section 6).
enum VirtioFeature {
    static let indirectDesc: UInt64 = 1 << 28
    static let eventIdx: UInt64 = 1 << 29
    static let version1: UInt64 = 1 << 32
    static let accessPlatform: UInt64 = 1 << 33
    static let ringPacked: UInt64 = 1 << 34
    static let inOrder: UInt64 = 1 << 35
    static let orderPlatform: UInt64 = 1 << 36
    static let srIOV: UInt64 = 1 << 37
    static let notificationData: UInt64 = 1 << 38
    static let ringReset: UInt64 = 1 << 40
}

let virtioVendor: UInt16 = 0x1AF4
/// Modern PCI device IDs are 0x1040 + the virtio device ID.
enum VirtioPCIID {
    static let net: UInt16 = 0x1041
    static let block: UInt16 = 0x1042
    static let gpu: UInt16 = 0x1050
    /// Transitional (legacy + modern) IDs: the modern capabilities are
    /// there too, and the modern transport drives them.
    static let netTransitional: UInt16 = 0x1000
    static let blockTransitional: UInt16 = 0x1001
}

/// Every virtio function with one of these device IDs, in bus order.
func virtioFind(_ ids: [UInt16]) -> [PCIDevice] {
    pciDevices.filter { $0.vendorID == virtioVendor && ids.contains($0.deviceID) }
}

enum VirtioCfgType {
    static let common: UInt8 = 1
    static let notify: UInt8 = 2
    static let isr: UInt8 = 3
    static let device: UInt8 = 4
    static let pciCfg: UInt8 = 5
    static let sharedMemory: UInt8 = 8
}

/// One usable virtio capability: a block of `length` bytes at `offset` in
/// memory BAR `bar` (checked to lie inside it).
struct VirtioPCICap {
    var cfgType: UInt8
    var bar: Int
    /// Shared memory: the region's shmid. Otherwise unused.
    var id: UInt8
    var offset: UInt64
    var length: UInt64
    /// Notify only.
    var notifyMultiplier: UInt32 = 0
}

/// A shared memory region (cfg_type 8): physical address and length.
struct VirtioSharedMemory {
    var id: UInt8
    var bar: Int
    var phys: UInt64
    var length: UInt64
}

/// Common configuration (virtio_pci_common_cfg) offsets.
enum VirtioCommon {
    static let deviceFeatureSelect = 0x00
    static let deviceFeature = 0x04
    static let driverFeatureSelect = 0x08
    static let driverFeature = 0x0C
    static let configMSIXVector = 0x10
    static let numQueues = 0x12
    static let deviceStatus = 0x14
    static let configGeneration = 0x15
    static let queueSelect = 0x16
    static let queueSize = 0x18
    static let queueMSIXVector = 0x1A
    static let queueEnable = 0x1C
    static let queueNotifyOff = 0x1E
    static let queueDesc = 0x20
    static let queueDriver = 0x28
    static let queueDevice = 0x30
    /// Bytes through queue_device (the 1.0 layout).
    static let minLength: UInt64 = 0x38
    static let noVector: UInt16 = 0xFFFF
}

/// Parse the virtio vendor capabilities among `caps`, reading config space
/// through `read32`. Each must be well-formed (cap_len covers its fields and
/// stays inside config space), name a memory BAR that exists, and lie
/// inside it (offset + length <= BAR size, no overflow), with a nonzero
/// length at least what its type needs. Anything else is dropped and counted
/// in `rejected`. PCI-cfg, vendor-data and unknown cfg_types are ignored
/// (not counted), as the spec asks.
func virtioParseCaps(_ caps: [PCICapability], bars: [PCIBar], read32: (UInt8) -> UInt32)
    -> (caps: [VirtioPCICap], rejected: Int) {
    var out: [VirtioPCICap] = []
    var rejected = 0
    for c in caps where c.id == PCICapID.vendor {
        let at = Int(c.offset)
        guard at + 16 <= 256 else { rejected += 1; continue }
        let capLen = Int(pciConfigByte(read32, at + 2))
        let type = pciConfigByte(read32, at + 3)
        guard type == VirtioCfgType.common || type == VirtioCfgType.notify || type == VirtioCfgType.isr
                || type == VirtioCfgType.device || type == VirtioCfgType.sharedMemory else { continue }
        let need = type == VirtioCfgType.notify ? 20 : type == VirtioCfgType.sharedMemory ? 24 : 16
        guard capLen >= need, at + need <= 256 else { rejected += 1; continue }
        let bar = Int(pciConfigByte(read32, at + 4))
        var cap = VirtioPCICap(cfgType: type, bar: bar, id: pciConfigByte(read32, at + 5),
                               offset: UInt64(read32(UInt8(at + 8))), length: UInt64(read32(UInt8(at + 12))))
        if type == VirtioCfgType.notify { cap.notifyMultiplier = read32(UInt8(at + 16)) }
        if type == VirtioCfgType.sharedMemory {
            cap.offset |= UInt64(read32(UInt8(at + 16))) << 32
            cap.length |= UInt64(read32(UInt8(at + 20))) << 32
        }
        let minLength: UInt64 = type == VirtioCfgType.common ? VirtioCommon.minLength
            : type == VirtioCfgType.notify ? 2 : 1
        guard bar < bars.count, !bars[bar].isIO, bars[bar].address != 0, bars[bar].size > 0,
              cap.length >= minLength, cap.offset <= bars[bar].size,
              cap.length <= bars[bar].size - cap.offset else { rejected += 1; continue }
        out.append(cap)
    }
    return (out, rejected)
}

/// The blocks a driver needs: the first usable capability of each type
/// (as the spec says to prefer), plus every shared memory region. nil
/// without common, notify and ISR (`device` is optional: some devices have
/// no config).
struct VirtioLayout {
    var common: VirtioPCICap
    var notify: VirtioPCICap
    var isr: VirtioPCICap
    var device: VirtioPCICap?
    var shared: [VirtioPCICap]

    static func select(_ caps: [VirtioPCICap]) -> VirtioLayout? {
        func first(_ t: UInt8) -> VirtioPCICap? { caps.first(where: { $0.cfgType == t }) }
        guard let common = first(VirtioCfgType.common), let notify = first(VirtioCfgType.notify),
              let isr = first(VirtioCfgType.isr) else { return nil }
        return VirtioLayout(common: common, notify: notify, isr: isr, device: first(VirtioCfgType.device),
                            shared: caps.filter { $0.cfgType == VirtioCfgType.sharedMemory })
    }
}

final class VirtioModern {
    let pci: PCIDevice
    /// For messages ("eth0", "vda", "gpu0").
    let name: String
    let common: UnsafeMutableRawPointer
    let isr: UnsafeMutableRawPointer
    let device: UnsafeMutableRawPointer?
    /// Bytes of device config mapped (capped at one page).
    let deviceLength: Int
    let notifyPhys: UInt64
    let notifyLength: UInt64
    let notifyMultiplier: UInt32
    let sharedMemory: [VirtioSharedMemory]
    /// Capabilities dropped as malformed when this device was opened.
    let rejectedCaps: Int
    /// What the device offers, and what was negotiated (0 until then).
    private(set) var deviceFeatures: UInt64 = 0
    private(set) var features: UInt64 = 0
    /// MSI-X vector the function interrupts with (nil: none, polled/INTx).
    private(set) var msixVector: UInt8? = nil

    private init(pci: PCIDevice, name: String, common: UnsafeMutableRawPointer, isr: UnsafeMutableRawPointer,
                 device: UnsafeMutableRawPointer?, deviceLength: Int, notify: VirtioPCICap, notifyPhys: UInt64,
                 sharedMemory: [VirtioSharedMemory], rejectedCaps: Int) {
        self.pci = pci
        self.name = name
        self.common = common
        self.isr = isr
        self.device = device
        self.deviceLength = deviceLength
        self.notifyPhys = notifyPhys
        self.notifyLength = notify.length
        self.notifyMultiplier = notify.notifyMultiplier
        self.sharedMemory = sharedMemory
        self.rejectedCaps = rejectedCaps
    }

    // MARK: common_cfg access

    func read8(_ off: Int) -> UInt8 { Machine.mmioRead8(common + off) }
    func read16(_ off: Int) -> UInt16 { Machine.mmioRead16(common + off) }
    func read32(_ off: Int) -> UInt32 { Machine.mmioRead32(common + off) }
    func write8(_ off: Int, _ v: UInt8) { Machine.mmioWrite8(common + off, v) }
    func write16(_ off: Int, _ v: UInt16) { Machine.mmioWrite16(common + off, v) }
    func write32(_ off: Int, _ v: UInt32) { Machine.mmioWrite32(common + off, v) }
    /// 64-bit fields as two 32-bit halves, low first (allowed by the spec).
    func write64(_ off: Int, _ v: UInt64) {
        write32(off, UInt32(truncatingIfNeeded: v))
        write32(off + 4, UInt32(truncatingIfNeeded: v >> 32))
    }

    var status: UInt8 { read8(VirtioCommon.deviceStatus) }
    var numQueues: Int { Int(read16(VirtioCommon.numQueues)) }

    private func addStatus(_ bits: UInt8) { write8(VirtioCommon.deviceStatus, status | bits) }

    /// Mark the device FAILED and say why. Always nil (for `return fail(...)`).
    func fail<T>(_ why: String) -> T? {
        addStatus(VirtioStatus.failed)
        print("\(name): \(why)")
        return nil
    }

    /// Write 0 to device_status and wait (bounded) until it reads back 0.
    func reset() -> Bool {
        write8(VirtioCommon.deviceStatus, 0)
        var spins = 0
        while status != 0 {
            spins += 1
            if spins > 1 << 22 { return false }
            Machine.pause()
        }
        return true
    }

    // MARK: Init sequence

    /// Parse the capabilities, map common/ISR/device config, reset, and set
    /// ACKNOWLEDGE | DRIVER. nil (with a message) if the function isn't a
    /// usable modern virtio device.
    static func open(_ dev: PCIDevice, name: String) -> VirtioModern? {
        guard let caps = dev.capabilities else {
            print("\(name): \(dev.location): malformed PCI capability list")
            return nil
        }
        let parsed = virtioParseCaps(caps, bars: dev.bars) { dev.read32($0) }
        if parsed.rejected > 0 {
            print("\(name): \(dev.location): ignored \(parsed.rejected) malformed virtio capabilities")
        }
        guard let layout = VirtioLayout.select(parsed.caps) else {
            print("\(name): \(dev.location): no virtio 1.x common/notify/ISR capabilities")
            return nil
        }
        func phys(_ c: VirtioPCICap) -> UInt64 { dev.bars[c.bar].address + c.offset }
        guard let common = mapMMIO(UInt(phys(layout.common)), Int(VirtioCommon.minLength)),
              let isr = mapMMIO(UInt(phys(layout.isr)), 1) else {
            print("\(name): no MMIO window space")
            return nil
        }
        var device: UnsafeMutableRawPointer? = nil
        var deviceLength = 0
        if let d = layout.device {
            deviceLength = Int(min(d.length, UInt64(pageSize)))
            device = mapMMIO(UInt(phys(d)), deviceLength)
            if device == nil { deviceLength = 0 }
        }
        let shared = layout.shared.map {
            VirtioSharedMemory(id: $0.id, bar: $0.bar, phys: phys($0), length: $0.length)
        }
        dev.enable(memory: true, busMaster: true)
        let v = VirtioModern(pci: dev, name: name, common: common, isr: isr, device: device,
                             deviceLength: deviceLength, notify: layout.notify, notifyPhys: phys(layout.notify),
                             sharedMemory: shared, rejectedCaps: parsed.rejected)
        guard v.reset() else {
            print("\(name): \(dev.location): the device did not reset")
            return nil
        }
        v.addStatus(VirtioStatus.acknowledge)
        v.addStatus(VirtioStatus.driver)
        v.write32(VirtioCommon.deviceFeatureSelect, 0)
        let lo = UInt64(v.read32(VirtioCommon.deviceFeature))
        v.write32(VirtioCommon.deviceFeatureSelect, 1)
        let hi = UInt64(v.read32(VirtioCommon.deviceFeature))
        v.deviceFeatures = hi << 32 | lo
        return v
    }

    /// Accept `wanted & offered` plus VIRTIO_F_VERSION_1 (required), set
    /// FEATURES_OK and check the device kept it. False (device FAILED, with
    /// a message) otherwise.
    func negotiate(_ wanted: UInt64) -> Bool {
        guard deviceFeatures & VirtioFeature.version1 != 0 else {
            let _: Bool? = fail("no VIRTIO_F_VERSION_1 (not a virtio 1.x device)")
            return false
        }
        let accepted = deviceFeatures & (wanted | VirtioFeature.version1)
        write32(VirtioCommon.driverFeatureSelect, 0)
        write32(VirtioCommon.driverFeature, UInt32(truncatingIfNeeded: accepted))
        write32(VirtioCommon.driverFeatureSelect, 1)
        write32(VirtioCommon.driverFeature, UInt32(truncatingIfNeeded: accepted >> 32))
        addStatus(VirtioStatus.featuresOK)
        guard status & VirtioStatus.featuresOK != 0 else {
            let _: Bool? = fail("the device refused features 0x\(hexDigits(accepted, 1))")
            return false
        }
        features = accepted
        return true
    }

    func has(_ feature: UInt64) -> Bool { features & feature != 0 }

    /// MSI-X with one vector (table entry 0) aimed at this CPU, config-change
    /// interrupts off. Before setupQueue (the device only binds queue
    /// vectors while MSI-X is on). False: no MSI-X, stay polled/INTx.
    func enableMSIX(vector: UInt8) -> Bool {
        guard x2apicEnabled, pciEnableMSIX(pci, vector: vector, apicID: apicID()) else { return false }
        write16(VirtioCommon.configMSIXVector, VirtioCommon.noVector)
        msixVector = vector
        return true
    }

    /// Set up queue `index` with at most `maxSize` descriptors (rounded down
    /// to a power of two) and enable it. With MSI-X on, the queue is bound to
    /// table entry 0 (`vectorBound` says whether the device accepted). The
    /// ring starts with interrupts suppressed. nil (with a message, device
    /// not failed) if the queue doesn't exist, is in use, or there's no
    /// memory or MMIO space.
    func setupQueue(_ index: Int, maxSize: Int = 256) -> VirtQueue? {
        guard index >= 0, index < numQueues else {
            print("\(name): no queue \(index) (device has \(numQueues))")
            return nil
        }
        write16(VirtioCommon.queueSelect, UInt16(index))
        let deviceMax = Int(read16(VirtioCommon.queueSize))
        guard deviceMax > 0, read16(VirtioCommon.queueEnable) == 0 else {
            print("\(name): queue \(index) unavailable (size \(deviceMax))")
            return nil
        }
        var n = 1
        while n * 2 <= min(deviceMax, max(maxSize, 1)) { n *= 2 }
        let notifyOffset = UInt64(read16(VirtioCommon.queueNotifyOff)) * UInt64(notifyMultiplier)
        guard notifyOffset <= notifyLength, notifyLength - notifyOffset >= 2 else {
            print("\(name): queue \(index) notify offset 0x\(hexDigits(notifyOffset, 1)) is outside the notify block")
            return nil
        }
        guard var q = VirtQueue.allocate(index: UInt16(index), size: n) else {
            print("\(name): no memory for queue \(index)")
            return nil
        }
        guard let notify = mapMMIO(UInt(notifyPhys + notifyOffset), 2) else {
            q.free()
            print("\(name): no MMIO window space")
            return nil
        }
        q.notifyAddress = notify
        q.suppressInterrupts(true)
        write16(VirtioCommon.queueSize, UInt16(n))
        write64(VirtioCommon.queueDesc, UInt64(q.descPhys))
        write64(VirtioCommon.queueDriver, UInt64(q.availPhys))
        write64(VirtioCommon.queueDevice, UInt64(q.usedPhys))
        if msixVector != nil {
            write16(VirtioCommon.queueMSIXVector, 0)
            q.vectorBound = read16(VirtioCommon.queueMSIXVector) == 0
        } else {
            write16(VirtioCommon.queueMSIXVector, VirtioCommon.noVector)
        }
        write16(VirtioCommon.queueEnable, 1)
        return q
    }

    /// Turn off the function's legacy INTx (command bit 10), for a polled
    /// device whose line may be shared.
    func disableINTx() { pci.write32(0x04, (pci.read32(0x04) & 0xFFFF) | 0x400) }

    /// The last step: the device may now use the queues.
    func driverOK() { addStatus(VirtioStatus.driverOK) }

    /// Read (and so acknowledge) the ISR status: bit 0 queue, bit 1 config.
    func isrStatus() -> UInt8 { Machine.mmioRead8(isr) }

    // MARK: Device config (bounded by the device block)

    func config8(_ off: Int) -> UInt8? {
        guard let d = device, off >= 0, off + 1 <= deviceLength else { return nil }
        return Machine.mmioRead8(d + off)
    }

    func config16(_ off: Int) -> UInt16? {
        guard let d = device, off >= 0, off & 1 == 0, off + 2 <= deviceLength else { return nil }
        return Machine.mmioRead16(d + off)
    }

    func config32(_ off: Int) -> UInt32? {
        guard let d = device, off >= 0, off & 3 == 0, off + 4 <= deviceLength else { return nil }
        return Machine.mmioRead32(d + off)
    }

    /// Write a device config field (e.g. virtio-gpu's events_clear). False
    /// past the device block.
    @discardableResult
    func setConfig32(_ off: Int, _ v: UInt32) -> Bool {
        guard let d = device, off >= 0, off & 3 == 0, off + 4 <= deviceLength else { return false }
        Machine.mmioWrite32(d + off, v)
        return true
    }

    /// Two 32-bit reads, retried while config_generation changes underneath
    /// (bounded: a device that never settles gives nil).
    func config64(_ off: Int) -> UInt64? {
        for _ in 0..<8 {
            let gen = read8(VirtioCommon.configGeneration)
            guard let lo = config32(off), let hi = config32(off + 4) else { return nil }
            if read8(VirtioCommon.configGeneration) == gen { return UInt64(hi) << 32 | UInt64(lo) }
        }
        return nil
    }
}

/// "VERSION_1 EVENT_IDX ..." for the transport bits in `f`, then
/// `deviceName(bit)` (or "bit N") for the rest.
func virtioFeatureNames(_ f: UInt64, deviceName: (Int) -> String?) -> String {
    var names: [String] = []
    for bit in 0..<64 where f & (UInt64(1) << UInt64(bit)) != 0 {
        switch bit {
        case 24: names.append("NOTIFY_ON_EMPTY")
        case 27: names.append("ANY_LAYOUT")
        case 28: names.append("INDIRECT_DESC")
        case 29: names.append("EVENT_IDX")
        case 32: names.append("VERSION_1")
        case 33: names.append("ACCESS_PLATFORM")
        case 34: names.append("RING_PACKED")
        case 35: names.append("IN_ORDER")
        case 36: names.append("ORDER_PLATFORM")
        case 37: names.append("SR_IOV")
        case 38: names.append("NOTIFICATION_DATA")
        case 40: names.append("RING_RESET")
        default: names.append(deviceName(bit) ?? "bit\(bit)")
        }
    }
    return names.isEmpty ? "none" : names.joined(separator: " ")
}

// MARK: Selftests (VK1a: hostile capability lists)

/// A fake 256-byte config space for the capability walker.
struct FakePCIConfig {
    var bytes = [UInt8](repeating: 0, count: 256)

    init(capList first: UInt8) {
        bytes[0x06] = 0x10 // status: capability list
        bytes[0x34] = first
    }

    mutating func put32(_ off: Int, _ v: UInt32) {
        for i in 0..<4 where off + i < bytes.count { bytes[off + i] = UInt8(truncatingIfNeeded: v >> UInt32(8 * i)) }
    }

    /// A virtio vendor capability at `at` (16 bytes, or 20 for notify).
    mutating func virtioCap(at: Int, next: UInt8, type: UInt8, bar: UInt8, offset: UInt32, length: UInt32,
                            capLen: UInt8 = 16) {
        bytes[at] = PCICapID.vendor
        bytes[at + 1] = next
        bytes[at + 2] = capLen
        bytes[at + 3] = type
        bytes[at + 4] = bar
        put32(at + 8, offset)
        put32(at + 12, length)
    }

    func read32(_ off: UInt8) -> UInt32 {
        let o = Int(off & 0xFC)
        return UInt32(bytes[o]) | UInt32(bytes[o + 1]) << 8 | UInt32(bytes[o + 2]) << 16 | UInt32(bytes[o + 3]) << 24
    }
}

func virtioPCITests(_ t: inout SelfTest) {
    // The walker: good list, loops, bad pointers.
    var good = FakePCIConfig(capList: 0x40)
    good.bytes[0x40] = PCICapID.msix; good.bytes[0x41] = 0x50
    good.bytes[0x50] = PCICapID.vendor; good.bytes[0x51] = 0x00
    let walked = pciWalkCapabilities { good.read32($0) }
    t.check("VK1a: capability walker reads a two-entry list",
            walked.map { $0.count == 2 && $0[0].id == PCICapID.msix && $0[1].offset == 0x50 } == true)
    var loop = good
    loop.bytes[0x51] = 0x40 // 0x40 -> 0x50 -> 0x40
    t.check("VK1a: a looping capability list is rejected", pciWalkCapabilities { loop.read32($0) } == nil)
    var selfLoop = FakePCIConfig(capList: 0x40)
    selfLoop.bytes[0x41] = 0x40
    t.check("VK1a: a capability pointing at itself is rejected", pciWalkCapabilities { selfLoop.read32($0) } == nil)
    var low = good
    low.bytes[0x51] = 0x20 // into the standard header
    t.check("VK1a: a capability pointer below 0x40 is rejected", pciWalkCapabilities { low.read32($0) } == nil)
    var none = FakePCIConfig(capList: 0x40)
    none.bytes[0x06] = 0
    t.check("VK1a: no capability list bit, no capabilities", pciWalkCapabilities { none.read32($0) }?.isEmpty == true)
    // A full ring of 48 distinct entries, then back to the first: rejected, bounded.
    var full = FakePCIConfig(capList: 0x40)
    for i in 0..<48 { full.bytes[0x40 + 4 * i + 1] = UInt8(0x40 + 4 * ((i + 1) % 48)) }
    t.check("VK1a: a 48-entry loop is rejected", pciWalkCapabilities { full.read32($0) } == nil)

    // Virtio capabilities against a 16 KiB memory BAR 4.
    var bars = [PCIBar](repeating: PCIBar(), count: 6)
    bars[4] = PCIBar(isIO: false, is64: true, prefetchable: true, address: 0xFE00_0000, size: 0x4000)
    bars[0] = PCIBar(isIO: true, is64: false, prefetchable: false, address: 0xC000, size: 0x40)
    var cfg = FakePCIConfig(capList: 0x40)
    cfg.virtioCap(at: 0x40, next: 0x50, type: VirtioCfgType.common, bar: 4, offset: 0, length: 0x1000)
    cfg.virtioCap(at: 0x50, next: 0x64, type: VirtioCfgType.notify, bar: 4, offset: 0x3000, length: 0x1000, capLen: 20)
    cfg.put32(0x50 + 16, 4)
    cfg.virtioCap(at: 0x64, next: 0x74, type: VirtioCfgType.isr, bar: 4, offset: 0x1000, length: 0x1000)
    cfg.virtioCap(at: 0x74, next: 0x84, type: VirtioCfgType.device, bar: 4, offset: 0x2000, length: 0x1000)
    // The bad ones: offset past the BAR, offset + length overflowing, a
    // length running past the end, a BAR that doesn't exist, an I/O BAR, a
    // cap_len too short, and one hanging off the end of config space.
    cfg.virtioCap(at: 0x84, next: 0x94, type: VirtioCfgType.device, bar: 4, offset: 0x5000, length: 0x10)
    cfg.virtioCap(at: 0x94, next: 0xA4, type: VirtioCfgType.device, bar: 4, offset: 0xFFFF_FFF0, length: 0x20)
    cfg.virtioCap(at: 0xA4, next: 0xB4, type: VirtioCfgType.isr, bar: 4, offset: 0x3FF0, length: 0x20)
    cfg.virtioCap(at: 0xB4, next: 0xC4, type: VirtioCfgType.common, bar: 7, offset: 0, length: 0x1000)
    cfg.virtioCap(at: 0xC4, next: 0xD4, type: VirtioCfgType.common, bar: 0, offset: 0, length: 0x38)
    cfg.virtioCap(at: 0xD4, next: 0xF4, type: VirtioCfgType.notify, bar: 4, offset: 0, length: 0x10, capLen: 16)
    cfg.virtioCap(at: 0xF4, next: 0, type: VirtioCfgType.sharedMemory, bar: 4, offset: 0, length: 0x10, capLen: 24)
    let caps = pciWalkCapabilities { cfg.read32($0) } ?? []
    let parsed = virtioParseCaps(caps, bars: bars) { cfg.read32($0) }
    t.check("VK1a: virtio capabilities inside the BAR are kept (4 of 11)",
            caps.count == 11 && parsed.caps.count == 4 && parsed.caps[1].notifyMultiplier == 4)
    t.check("VK1a: capabilities past the BAR, overflowing, short or off config space are rejected (7)",
            parsed.rejected == 7 && !parsed.caps.contains(where: { $0.offset >= 0x3FF0 || $0.bar != 4 }))
    let layout = VirtioLayout.select(parsed.caps)
    t.check("VK1a: layout picks common/notify/ISR/device",
            layout.map { $0.common.offset == 0 && $0.notify.offset == 0x3000 && $0.isr.offset == 0x1000
                && $0.device?.offset == 0x2000 } == true)
    t.check("VK1a: no common capability, no layout",
            VirtioLayout.select(parsed.caps.filter { $0.cfgType != VirtioCfgType.common }) == nil)
    // A 64-bit shared memory region (cap64), inside a 4 GiB BAR 2.
    bars[2] = PCIBar(isIO: false, is64: true, prefetchable: true, address: 0x8_0000_0000, size: 1 << 32)
    var shm = FakePCIConfig(capList: 0x40)
    shm.virtioCap(at: 0x40, next: 0x58, type: VirtioCfgType.sharedMemory, bar: 2, offset: 0, length: 0, capLen: 24)
    shm.bytes[0x45] = 1 // shmid
    shm.put32(0x40 + 20, 1) // length_hi: 4 GiB
    shm.virtioCap(at: 0x58, next: 0, type: VirtioCfgType.sharedMemory, bar: 2, offset: 0, length: 0, capLen: 24)
    shm.put32(0x58 + 16, 1) // offset_hi: 4 GiB, past the BAR
    shm.put32(0x58 + 12, 0x1000)
    let shmParsed = virtioParseCaps(pciWalkCapabilities { shm.read32($0) } ?? [], bars: bars) { shm.read32($0) }
    t.check("VK1a: 64-bit shared memory capability (and one past its BAR rejected)",
            shmParsed.caps.count == 1 && shmParsed.caps[0].length == 1 << 32 && shmParsed.caps[0].id == 1
                && shmParsed.rejected == 1)
    let l = VirtQueue.layout(256)
    t.check("VK1c: queue layout (256: used ring at 8 KiB, 3 frames)",
            l.usedOffset == 8192 && l.frames == 3 && VirtQueue.layout(128).frames == 2)
    t.check("VK1c: queue sizes must be powers of two", VirtQueue.allocate(index: 0, size: 100) == nil)
}
