// Part 5 (Phase V2): virtio-blk. VK1d: over the virtio 1.x PCI transport
// (VirtioModern, virtio_pci.swift); the legacy I/O-port path is gone.
//
// One virtqueue (VirtQueue, virtqueue.swift); each request is a descriptor
// chain (header, data, status byte), published in the avail ring and kicked
// through the queue's notify register; the driver parks the task until
// completion, with a timed fallback for lost IRQs. Interrupts are legacy
// INTx through the PIC (the ISR status register, now in a memory BAR, says
// whether it was ours and acknowledges it). VK1 decision: no MSI-X for the
// disk yet: the INTx path works and is tested, and MSI-X (which would lift
// "CPU 0 only") is a separate change. The ring, the request header/status
// and a bounce buffer are contiguous frame runs from pmm, allocated once at
// probe time. Physical memory is identity-mapped at PML4[0] (pmm.swift), so
// their pointers are also their device (DMA) addresses. Swift arrays are
// never handed to the device.
//
// CPU 0 only, one request in flight, behind diskOperationLock.

/// virtio-blk device config: capacity (u64, 512-byte sectors) first.
enum VirtioBlkConfig {
    static let capacity = 0
}

enum VirtioBlkFeature {
    static let readOnly: UInt64 = 1 << 5
    static let flush: UInt64 = 1 << 9
}

enum VirtioBlkRequest {
    static let read: UInt32 = 0  // VIRTIO_BLK_T_IN
    static let write: UInt32 = 1 // VIRTIO_BLK_T_OUT
    static let flush: UInt32 = 4 // VIRTIO_BLK_T_FLUSH
}

final class VirtioBlock: BlockDevice {
    let pci: PCIDevice
    let transport: VirtioModern
    var queue: VirtQueue
    /// The used ring (fixed), for the interrupt handler.
    let used: UnsafeMutableRawPointer
    /// One frame: the 16-byte request header at 0, the status byte at 16.
    let requestPhys: UInt
    /// Data bounce buffer: every transfer is split into chunks this size.
    let bouncePhys: UInt
    static let bounceFrames = 16 // 64 KiB = 128 sectors
    static var bounceSectors: Int { bounceFrames * frameSize / sectorSize }
    let canFlush: Bool
    /// Set when a request timed out: the device may still own the buffers,
    /// so every later request fails with .io.
    var broken = false
    var requests: UInt64 = 0
    /// Only CPU 0 and its IRQ handler touch this. Kept alive until submit
    /// returns; the interrupt handler never removes or allocates a waiter.
    var completionWaiter: Task? = nil
    var parkedRequests: UInt64 = 0
    /// Permanent IRQ registry; unlike blockDevices, tests never resize it.
    var nextInterruptDevice: VirtioBlock? = nil

    var queueSize: Int { queue.size }

    func interrupt() {
        guard transport.isrStatus() & 1 != 0 else { return }
        if Machine.dmaLoad16(used + 2) != queue.usedIdx, let waiter = completionWaiter { unpark(waiter) }
    }

    private init(name: String, transport: VirtioModern, queue: VirtQueue, sectors: UInt64, readOnly: Bool,
                 canFlush: Bool, requestPhys: UInt, bouncePhys: UInt) {
        self.pci = transport.pci
        self.transport = transport
        self.queue = queue
        self.used = queue.used
        self.canFlush = canFlush
        self.requestPhys = requestPhys
        self.bouncePhys = bouncePhys
        super.init(name: name, sectorCount: sectors, readOnly: readOnly)
    }

    /// Run the virtio 1.x init sequence on one PCI function. nil (with a
    /// message) if the device isn't usable; it is then left reset or FAILED.
    static func probe(_ dev: PCIDevice, name: String) -> VirtioBlock? {
        guard let v = VirtioModern.open(dev, name: name) else { return nil }
        guard v.negotiate(VirtioBlkFeature.flush | VirtioBlkFeature.readOnly) else { return nil }
        guard var q = v.setupQueue(0, maxSize: 256) else { return v.fail("queue 0 unusable") }
        guard let requestPhys = pmm.allocate(count: 1) else { return v.fail("no memory for requests") }
        guard let bouncePhys = pmm.allocate(count: bounceFrames) else {
            pmm.free(requestPhys, count: 1)
            return v.fail("no memory for the bounce buffer")
        }
        pmm.identity(requestPhys).initializeMemory(as: UInt8.self, repeating: 0, count: frameSize)
        guard let sectors = v.config64(VirtioBlkConfig.capacity) else {
            pmm.free(requestPhys, count: 1)
            pmm.free(bouncePhys, count: bounceFrames)
            return v.fail("no capacity in the device config")
        }
        let irq = dev.interruptLine
        let interruptible = dev.interruptPin != 0 && irq > 0 && irq < 16 && irq != 2
        q.suppressInterrupts(!interruptible)
        let blk = VirtioBlock(name: name, transport: v, queue: q, sectors: sectors,
                              readOnly: v.has(VirtioBlkFeature.readOnly), canFlush: v.has(VirtioBlkFeature.flush),
                              requestPhys: requestPhys, bouncePhys: bouncePhys)
        if interruptible {
            let flags = Machine.irqSave()
            blk.nextInterruptDevice = diskInterruptHead
            diskInterruptHead = blk
            Machine.irqRestore(flags)
            let command = pciRead32(dev.bus, dev.device, dev.function, 4)
            pciWrite32(dev.bus, dev.device, dev.function, 4, (command & 0xFFFF) & ~(1 << 10))
            picUnmask(irq)
            if irq >= 8 { picUnmask(2) }
        }
        v.driverOK()
        return blk
    }

    /// One request: header, optional data (`count` sectors of the bounce
    /// buffer), status. Returns once the device has completed it.
    private func submit(_ type: UInt32, _ lba: UInt64, count: Int) throws(BlockError) {
        guard !broken else { throw .io }
        let req = pmm.identity(requestPhys)
        req.storeBytes(of: type, toByteOffset: 0, as: UInt32.self)
        req.storeBytes(of: UInt32(0), toByteOffset: 4, as: UInt32.self)
        req.storeBytes(of: lba, toByteOffset: 8, as: UInt64.self)
        req.storeBytes(of: UInt8(0xFF), toByteOffset: 16, as: UInt8.self)
        if count > 0 {
            queue.setDescriptor(0, requestPhys, 16, VirtqDesc.next, next: 1)
            queue.setDescriptor(1, bouncePhys, count * sectorSize,
                                VirtqDesc.next | (type == VirtioBlkRequest.read ? VirtqDesc.write : 0), next: 2)
            queue.setDescriptor(2, requestPhys + 16, 1, VirtqDesc.write)
        } else {
            queue.setDescriptor(0, requestPhys, 16, VirtqDesc.next, next: 1)
            queue.setDescriptor(1, requestPhys + 16, 1, VirtqDesc.write)
        }
        queue.publish(0)
        queue.commit() // release: the chain is visible first
        queue.notify()

        let deadline = ticks + 2 * timerHz
        let canSleep = Machine.readRFLAGS() & (1 << 9) != 0
        if canSleep, let me = scheduler.current, !me.isMain {
            completionWaiter = me
            parkedRequests &+= 1
        }
        defer { completionWaiter = nil }
        var spins = 0
        while !queue.hasUsed {
            spins += 1
            // ticks only advance with interrupts on; the spin cap is a backstop.
            if ticks >= deadline || spins > 1 << 28 {
                broken = true
                print("\(name): request timed out (type \(type), sector \(lba))")
                throw .io
            }
            if completionWaiter != nil {
                // The IRQ may already have arrived before waiter publication;
                // recheck after publishing, and bound the wait even on lost IRQs.
                let flags = Machine.irqSave()
                let pending = !queue.hasUsed
                Machine.irqRestore(flags)
                if pending { parkUntil(min(deadline, ticks + 1)) }
            } else if canSleep {
                let flags = Machine.irqSave()
                if !queue.hasUsed { Machine.stiHlt() }
                Machine.irqRestore(flags)
            } else { Machine.pause() }
        }
        _ = queue.popUsed()
        _ = transport.isrStatus() // reading ISR status acknowledges any interrupt
        requests += 1
        guard Machine.dmaLoad8(req + 16) == 0 else { throw .io }
    }

    override func readSectors(_ lba: UInt64, count: Int, into buf: UnsafeMutableRawBufferPointer) throws(BlockError) {
        diskOperationLock.acquire()
        defer { diskOperationLock.release() }
        let bounce = pmm.identity(bouncePhys)
        var done = 0
        while done < count {
            let n = min(count - done, VirtioBlock.bounceSectors)
            try submit(VirtioBlkRequest.read, lba + UInt64(done), count: n)
            (buf.baseAddress! + done * sectorSize).copyMemory(from: bounce, byteCount: n * sectorSize)
            done += n
        }
    }

    override func writeSectors(_ lba: UInt64, count: Int, from buf: UnsafeRawBufferPointer) throws(BlockError) {
        diskOperationLock.acquire()
        defer { diskOperationLock.release() }
        let bounce = pmm.identity(bouncePhys)
        var done = 0
        while done < count {
            let n = min(count - done, VirtioBlock.bounceSectors)
            bounce.copyMemory(from: buf.baseAddress! + done * sectorSize, byteCount: n * sectorSize)
            try submit(VirtioBlkRequest.write, lba + UInt64(done), count: n)
            done += n
        }
    }

    override func flush() throws(BlockError) {
        diskOperationLock.acquire()
        defer { diskOperationLock.release() }
        guard canFlush else { return } // no FLUSH feature: the device has no write cache
        try submit(VirtioBlkRequest.flush, 0, count: 0)
    }
}

/// Phase V: find PCI devices, then every virtio-blk function becomes vda,
/// vdb, ... in blockDevices. Called from kernelMain after smpInit.
func diskInit() {
    pciInit()
    var letter: UInt8 = 0x61 // "a"
    for dev in virtioFind([VirtioPCIID.block, VirtioPCIID.blockTransitional]) {
        let name = "vd" + String(decoding: [letter], as: UTF8.self)
        guard let blk = VirtioBlock.probe(dev, name: name) else { continue }
        let flags = Machine.irqSave()
        blockDevices.append(blk)
        Machine.irqRestore(flags)
        print("\(name): virtio-blk at \(dev.location), \(blk.sectorCount) sectors (\(blk.byteCount >> 20) MiB)\(blk.readOnly ? ", read-only" : "")\(blk.canFlush ? "" : ", no flush")")
        letter += 1
    }
    gptScan() // SH11: partitions as vda1, vda2...
    // Phase Y: FAT timestamps from the CMOS clock, and vda at /disk (SH11: or
    // a GPT disk's partitions at /boot and /disk, by type).
    fatClock = {
        let t = rtcNow()
        return FATTimestamp(year: t.year, month: t.month, day: t.day, hour: t.hour, minute: t.minute, second: t.second)
    }
    for m in diskMounts(blockDevices) {
        _ = try? vfs.mkdir(m.dir)
        print(mountLine(m.dev, at: m.dir, in: vfs))
    }
}

/// Legacy PCI interrupt lines may be shared with other devices.
var diskInterruptHead: VirtioBlock? = nil

func diskIRQ(_ irq: UInt8) {
    var device = diskInterruptHead
    while let blk = device {
        if blk.pci.interruptLine == irq { blk.interrupt() }
        device = blk.nextInterruptDevice
    }
}

func blockDevice(named name: Substring) -> BlockDevice? {
    blockDevices.first(where: { $0.name == name })
}

/// Mount the FAT32 volume on `dev` at `dir` in `fs`, as a message: "vda:
/// FAT32 'WIFFER' mounted at /disk, ..." or why not.
func mountLine(_ dev: BlockDevice, at dir: String, in fs: FileSystem, cwd: String = "/") -> String {
    let v: FATVolume
    do throws(FATError) {
        v = try FATVolume.mount(dev)
    } catch {
        if error == .notFAT32 { return "\(dev.name): no FAT32 filesystem (mkfs \(dev.name))" }
        return "\(dev.name): \(error.message)"
    }
    do throws(FSError) {
        try fs.mount(v, at: dir, cwd: cwd)
    } catch {
        return "mount: \(dir): \(error.message)"
    }
    let at = fs.mountPoint(for: v).map { fs.path(of: $0) } ?? dir
    return "\(dev.name): FAT32 '\(v.label)' mounted at \(at), " + volumeUsage(v)
}

/// "0.1 of 63.0 MiB used, 129008 clusters of 512 bytes": the volume's space.
func volumeUsage(_ v: FATVolume) -> String {
    let total = v.totalClusters * v.clusterSize, used = (v.totalClusters - v.freeClusters) * v.clusterSize
    func mib(_ bytes: Int) -> String {
        let tenths = (bytes * 10 + (1 << 19)) >> 20
        return "\(tenths / 10).\(tenths % 10)"
    }
    return "\(mib(used)) of \(mib(total)) MiB used, \(v.totalClusters) clusters of \(v.clusterSize) bytes"
}

/// Where `dev` is mounted in `fs`, if it is.
func mountPath(of dev: BlockDevice, in fs: FileSystem) -> String? {
    for m in fs.mounts {
        if let v = m.volume, v.device === dev { return fs.path(of: m) }
    }
    // SH11: a disk is in use while a partition of it is.
    for d in blockDevices {
        guard let p = d as? PartitionDevice, p.disk === dev else { continue }
        if let at = mountPath(of: p, in: fs) { return at }
    }
    return nil
}

/// `disks`: one line per block device.
func disksLines(fs: FileSystem = vfs) -> [String] {
    if blockDevices.isEmpty { return ["no disks"] }
    var lines = ["name  size      sectors         read   written  mount"]
    for d in blockDevices {
        let mib = d.byteCount >> 20
        lines.append(pad(d.name, 6) + pad("\(mib) MiB", 10) + pad("\(d.sectorCount)", 10)
            + pad("\(d.sectorsRead)", 9, left: true) + pad("\(d.sectorsWritten)", 10, left: true)
            + (d.readOnly ? "  ro" : "") + (mountPath(of: d, in: fs).map { "  " + $0 } ?? ""))
    }
    return lines
}

func virtioTests(_ t: inout SelfTest) {
    virtioPCITests(&t)
    t.check("disks: 'no disks' when there are none", !blockDevices.isEmpty || disksLines() == ["no disks"])
    guard let vda = blockDevices.first(where: { $0.name == "vda" }) else {
        puts("  note no vda: virtio-blk round trip skipped\n")
        return
    }
    let blk = vda as? VirtioBlock
    t.check("virtio: vda is a VirtioBlock with a queue", blk.map { $0.queueSize > 0 && !$0.broken } == true)
    t.check("VK1d: vda runs on the virtio 1.x transport (VERSION_1, DRIVER_OK)",
            blk.map { $0.transport.has(VirtioFeature.version1)
                && $0.transport.status & VirtioStatus.driverOK != 0 && $0.transport.rejectedCaps == 0 } == true)
    // Save the last sector, write a pattern over it, read it back, flush,
    // restore it, and read the original back again. Then a transfer bigger
    // than the bounce buffer.
    let last = vda.sectorCount - 1
    guard let saved = try? vda.read(last, count: 1) else {
        t.check("virtio: read the last sector", false)
        return
    }
    var pattern = [UInt8](repeating: 0, count: sectorSize)
    for i in 0..<sectorSize { pattern[i] = UInt8(truncatingIfNeeded: i &* 31 &+ 7) }
    let before = vda.sectorsWritten
    let wrote = (try? vda.write(last, pattern)) != nil
    let back = try? vda.read(last, count: 1)
    let flushed = (try? vda.flush()) != nil
    let restored = (try? vda.write(last, saved)) != nil && (try? vda.flush()) != nil
    t.check("virtio: write/read/flush round trip on the last sector", wrote && back == pattern && flushed)
    t.check("virtio: last sector restored", restored && (try? vda.read(last, count: 1)) == saved
        && vda.sectorsWritten == before + 2)
    // Bigger than the bounce buffer, so split into chunks: the last `span`
    // sectors, saved and restored the same way.
    let span = VirtioBlock.bounceSectors + 3
    let start = vda.sectorCount - UInt64(span)
    if let savedSpan = try? vda.read(start, count: span) {
        var big = [UInt8](repeating: 0, count: span * sectorSize)
        for i in 0..<big.count { big[i] = UInt8(truncatingIfNeeded: (i / sectorSize) &* 13 &+ i) }
        let wroteBig = (try? vda.write(start, big)) != nil
        let readBig = try? vda.read(start, count: span)
        let oneByOne = try? vda.read(vda.sectorCount - 1, count: 1)
        let restoredBig = (try? vda.write(start, savedSpan)) != nil && (try? vda.flush()) != nil
        t.check("virtio: multi-chunk write/read (131 sectors)", wroteBig && readBig == big
            && oneByOne == Array(big[(span - 1) * sectorSize..<span * sectorSize]))
        t.check("virtio: multi-chunk span restored", restoredBig && (try? vda.read(start, count: span)) == savedSpan)
    } else {
        t.check("virtio: multi-chunk read", false)
    }
    t.check("virtio: out of range rejected", (try? vda.read(vda.sectorCount, count: 1)) == nil)
    if let blk { diskParkingTests(&t, blk) }
}

extension Shell {
    static func diskCommands() -> [Command<T>] {
        [
            Command(name: "lspci", args: "", help: "list PCI functions: location, vendor:device, class") { sh, _ in
                for l in lspciLines() { sh.say(l) }
            },
            // VK1: the virtio-gpu (virtio_gpu.swift).
            Command(name: "gpu", args: "[...]", help: "virtio-gpu status; gpu mode <w> <h>; gpu cursor hardware|software") { sh, args in
                if args.count == 3 && args[0] == "mode", let w = parseInt(args[1]), let h = parseInt(args[2]) {
                    sh.say(gpuResize(width: w, height: h))
                    return
                }
                if args.count == 2 && args[0] == "cursor" && (args[1] == "hardware" || args[1] == "software") {
                    sh.say(gpuSetCursor(hardware: args[1] == "hardware"))
                    return
                }
                if !args.isEmpty { sh.say("usage: gpu [mode <width> <height> | cursor hardware|software]"); return }
                for l in gpuLines() { sh.say(l) }
            },
            Command(name: "disks", args: "", help: "list block devices: size, sectors read/written") { sh, _ in
                for l in disksLines(fs: sh.fs) { sh.say(l) }
            },
            // Phase Y: FAT32 volumes in the VFS.
            Command(name: "mkfs", args: "<dev>", help: "format as FAT32 (erases it): mkfs <dev> [label]") { sh, args in
                guard args.count == 1 || args.count == 2 else { sh.say("usage: mkfs <dev> [label]"); return }
                guard let dev = blockDevice(named: args[0]) else { sh.say("mkfs: \(args[0]): no such disk"); return }
                if let at = mountPath(of: dev, in: sh.fs) { sh.say("mkfs: \(dev.name): mounted at \(at) (umount first)"); return }
                if isPartitioned(dev) { sh.say("mkfs: \(dev.name): has partitions (format one of those: see `disks`)"); return }
                do throws(FATError) {
                    try FATVolume.format(dev, label: args.count == 2 ? String(args[1]) : "WIFFER")
                    let v = try FATVolume.mount(dev)
                    sh.say("mkfs: \(dev.name): FAT32 '\(v.label)', " + volumeUsage(v))
                } catch {
                    sh.say("mkfs: \(dev.name): \(error == .invalidName ? "bad label (up to 11 letters, digits, spaces)" : error.message)")
                }
            },
            Command(name: "mount", args: "[dev dir]", help: "mount a FAT32 disk on an empty dir (alone: list)") { sh, args in
                if args.isEmpty {
                    for m in sh.fs.mounts {
                        guard let v = m.volume else { continue }
                        sh.say("\(v.device.name) on \(sh.fs.path(of: m)): FAT32 '\(v.label)'")
                    }
                    return
                }
                guard args.count == 2 else { sh.say("usage: mount <dev> <dir>"); return }
                guard let dev = blockDevice(named: args[0]) else { sh.say("mount: \(args[0]): no such disk"); return }
                if let at = mountPath(of: dev, in: sh.fs) { sh.say("mount: \(dev.name): already mounted at \(at)"); return }
                sh.say(mountLine(dev, at: String(args[1]), in: sh.fs, cwd: sh.cwd))
            },
            Command(name: "umount", args: "<dir>", help: "sync and unmount a disk") { sh, args in
                guard args.count == 1 else { sh.say("usage: umount <dir>"); return }
                do throws(FSError) { try sh.fs.unmount(at: String(args[0]), cwd: sh.cwd) } catch { sh.fsFail("umount", args[0], error) }
            },
            Command(name: "sync", args: "", help: "flush every mounted disk") { sh, _ in
                for m in sh.fs.mounts {
                    guard let v = m.volume else { continue }
                    do throws(FATError) { try v.sync() } catch { sh.say("sync: \(sh.fs.path(of: m)): \(error.message)") }
                }
            },
            Command(name: "fsck", args: "<dir>", help: "check a mounted FAT32 volume") { sh, args in
                guard args.count == 1 else { sh.say("usage: fsck <dir>"); return }
                do throws(FSError) {
                    let n = try sh.fs.lookup(String(args[0]), cwd: sh.cwd)
                    guard let v = n.volume else { throw FSError.notMounted }
                    let problems = v.check()
                    for p in problems { sh.say("fsck: " + p) }
                    sh.say("fsck: \(sh.fs.path(of: n)): " + (problems.isEmpty ? "clean" : "\(problems.count) problems"))
                } catch {
                    sh.fsFail("fsck", args[0], error)
                }
            },
        ]
    }
}
