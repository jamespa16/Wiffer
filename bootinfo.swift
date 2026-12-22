// SH12: what `wbuild install` needs from the kernel: sync, the free space of a
// volume, and which kernel and rootfs the running system was booted from
// (Limine keeps both files in memory, which is never handed out: pmm.swift
// takes only usable regions). The kernel's own `reboot` is in reboot.swift.

extension FileSystem {
    /// Sync every mounted volume. A line for each that fails.
    func syncDisks() -> [String] {
        diskOperationLock.acquire()
        defer { diskOperationLock.release() }
        var problems: [String] = []
        for m in mounts {
            guard let v = m.volume else { continue }
            do throws(FATError) { try v.sync() } catch { problems.append("\(path(of: m)): \(error.message)") }
        }
        return problems
    }
}

func sysSync() -> Int { onCPU0 { vfs.syncDisks().isEmpty ? 0 : fail(Errno.EIO) } }

func sysFSSpace(_ p: Process, _ pathPtr: UInt64, _ pathLen: UInt64, _ out: UInt64) -> Int {
    let (maybe, err) = userString(pathPtr, pathLen)
    guard let raw = maybe else { return fail(err) }
    let path = absolutePath(p, raw)
    let space = onCPU0 { () -> FSSpace? in
        guard let n = try? vfs.lookup(path) else { return nil }
        guard let v = vfs.mountPoint(of: n)?.volume else {
            return FSSpace(total: UInt64(pmm.totalFrames * frameSize), free: UInt64(max(0, pmm.freeFrames) * frameSize),
                           clusterSize: 1, onDisk: 0)
        }
        return FSSpace(total: UInt64(v.totalClusters * v.clusterSize), free: UInt64(v.freeClusters * v.clusterSize),
                       clusterSize: UInt64(v.clusterSize), onDisk: 1)
    }
    guard let space else { return fail(Errno.ENOENT) }
    return copyOutValue(out, space) ? 0 : fail(Errno.EFAULT)
}

// MARK: The booted files

func bootFileBytes(_ f: UnsafeMutablePointer<limine_file>?) -> UnsafeRawBufferPointer? {
    guard let f, let base = f.pointee.address, f.pointee.size > 0, f.pointee.size < 1 << 40 else { return nil }
    return UnsafeRawBufferPointer(start: base, count: Int(f.pointee.size))
}

func kernelFile() -> UnsafeRawBufferPointer? { bootFileBytes(kernel_file_request.response?.pointee.executable_file) }

/// The boot log's "boot: /kernel.elf (N bytes), /rootfs.tar (N bytes)": which
/// of Limine's entries this is.
func bootFilesLine() -> String {
    func name(_ f: UnsafeMutablePointer<limine_file>?) -> String {
        guard let f, let path = f.pointee.path else { return "?" }
        var bytes: [UInt8] = []
        while bytes.count < 256, path[bytes.count] != 0 {
            let b = UInt8(bitPattern: path[bytes.count])
            bytes.append(b >= 0x20 && b < 0x7F ? b : 0x3F)
        }
        return String(decoding: bytes, as: UTF8.self) + " (\(f.pointee.size) bytes)"
    }
    return "boot: " + name(kernel_file_request.response?.pointee.executable_file) + ", " + name(rootfsModuleFile())
}

/// Computed by the first sysBootInfo. CPU 0.
private var bootInfoKnown: BootInfo? = nil

func sysBootInfo(_ p: Process, _ out: UInt64) -> Int {
    guard userRangeReady(p, UInt(out), MemoryLayout<BootInfo>.size, write: true) else { return fail(Errno.EFAULT) }
    if let known = onCPU0({ bootInfoKnown }) { return copyOutValue(out, known) ? 0 : fail(Errno.EFAULT) }
    guard let kernel = kernelFile(), let rootfs = rootfsModule() else { return fail(Errno.ENODEV) }
    /// In pieces: a kernel task isn't preempted.
    func hash(_ bytes: UnsafeRawBufferPointer) -> (UInt64, UInt64, UInt64, UInt64)? {
        var h = SHA256()
        var at = 0
        while at < bytes.count {
            let n = min(bytes.count - at, 64 * 1024)
            h.update(UnsafeRawBufferPointer(rebasing: bytes[at..<(at + n)]))
            at += n
            yield()
            if p.killRequested { return nil }
        }
        return h.finalize().withUnsafeBytes { $0.loadUnaligned(as: (UInt64, UInt64, UInt64, UInt64).self) }
    }
    guard let k = hash(kernel), let r = hash(rootfs) else { return fail(Errno.EINTR) }
    let info = BootInfo(kernelSize: UInt64(kernel.count), rootfsSize: UInt64(rootfs.count), kernelHash: k, rootfsHash: r)
    onCPU0 { bootInfoKnown = info }
    return copyOutValue(out, info) ? 0 : fail(Errno.EFAULT)
}
