// libwiffer: the GPU fd (VENUS_ROADMAP.md VK4; abi/gpucalls.swift), a thin
// wrapper: one method per call, errors as SysError. lib/venus's
// VenusTransport is implemented on top of it (lib/venus/user/).
//
//   let gpu = try GPU.open()                     // -ENODEV: no 3D virtio-gpu
//   let caps = try gpu.capset(id: 4, version: 0) // Venus
//   let ctx = try gpu.createContext(capsetID: 4, ringCount: 64)
//   let seq = try gpu.submit(context: ctx, bytes, fenceRing: 0)
//   _ = try gpu.waitFence(context: ctx, ring: 0, seq: seq, timeoutNanoseconds: 1_000_000_000)
//   let b = try gpu.createBlob(context: ctx, memory: GPUBlobMemory.host3D,
//                              flags: GPUBlobFlags.mappable, size: 65536)
//   let p = try gpu.mapBlob(b.handle)            // b.resourceID goes into Venus commands
//   gpu.closeBlob(b.handle); gpu.destroyContext(ctx); gpu.close()

/// A blob gpu_blob_create made.
struct GPUBlobInfo {
    var handle: UInt32
    /// The host's resource id.
    var resourceID: UInt32
    /// Bytes (rounded up to a page).
    var size: Int
    /// GPUMapInfo (cached: write-back).
    var mapInfo: UInt32
}

final class GPU {
    let fd: Int

    init(fd: Int) { self.fd = fd }

    private var fdArg: UInt64 { UInt64(bitPattern: Int64(fd)) }

    /// gpu_open. Throws ENODEV without a 3D virtio-gpu, EBUSY if this
    /// process has one open already.
    static func open() throws(SysError) -> GPU {
        GPU(fd: try checked(syscall(SyscallNumber.gpuOpen)))
    }

    func info() throws(SysError) -> GPUDeviceInfo {
        var info = GPUDeviceInfo()
        let r = withUnsafeMutablePointer(to: &info) {
            syscall(SyscallNumber.gpuInfo, fdArg, UInt64(UInt(bitPattern: $0)))
        }
        _ = try checked(r)
        return info
    }

    /// The capset's bytes (at most maxBytes). ENOENT: no such capset.
    func capset(id: UInt32, version: UInt32, maxBytes: Int = 4096) throws(SysError) -> [UInt8] {
        let n = max(0, min(maxBytes, GPULimit.maxCapset))
        var buf = [UInt8](repeating: 0, count: max(n, 1))
        let r = buf.withUnsafeMutableBytes {
            syscall(SyscallNumber.gpuCapset, fdArg, UInt64(id), UInt64(version),
                    UInt64(UInt(bitPattern: $0.baseAddress)), UInt64(n))
        }
        let got = try checked(r)
        return Array(buf.prefix(got))
    }

    /// A context (CTX_CREATE, context_init = capsetID) → its handle.
    func createContext(capsetID: UInt32, ringCount: UInt32) throws(SysError) -> UInt32 {
        UInt32(try checked(syscall(SyscallNumber.gpuContextCreate, fdArg, UInt64(capsetID), UInt64(ringCount))))
    }

    @discardableResult
    func destroyContext(_ ctx: UInt32) -> Int {
        syscall(SyscallNumber.gpuContextDestroy, fdArg, UInt64(ctx))
    }

    /// SUBMIT_3D. With fenceRing: the fence's sequence number; else 0.
    func submit(context: UInt32, _ bytes: [UInt8], fenceRing: UInt32? = nil) throws(SysError) -> UInt64 {
        let ring = fenceRing.map { UInt64($0) } ?? GPUFenceRing.none
        let r = bytes.withUnsafeBytes {
            syscall(SyscallNumber.gpuSubmit, fdArg, UInt64(context), UInt64(UInt(bitPattern: $0.baseAddress)),
                    UInt64(bytes.count), ring)
        }
        return UInt64(try checked(r))
    }

    func createBlob(context: UInt32, memory: UInt32, flags: UInt32, size: Int,
                    blobID: UInt64 = 0) throws(SysError) -> GPUBlobInfo {
        var req = GPUBlobRequest()
        req.context = context
        req.memory = memory
        req.flags = flags
        req.size = UInt64(max(size, 0))
        req.blobID = blobID
        let r = withUnsafeMutablePointer(to: &req) {
            syscall(SyscallNumber.gpuBlobCreate, fdArg, UInt64(UInt(bitPattern: $0)))
        }
        _ = try checked(r)
        return GPUBlobInfo(handle: req.handle, resourceID: req.resourceID, size: Int(req.blobSize), mapInfo: req.mapInfo)
    }

    /// Map a mappable blob (the same address if already mapped).
    func mapBlob(_ handle: UInt32) throws(SysError) -> UnsafeMutableRawPointer {
        let r = try checked(syscall(SyscallNumber.gpuBlobMap, fdArg, UInt64(handle)))
        guard let p = UnsafeMutableRawPointer(bitPattern: UInt(r)) else { throw SysError(errno: Errno.EFAULT) }
        return p
    }

    @discardableResult
    func unmapBlob(_ handle: UInt32) -> Int { syscall(SyscallNumber.gpuBlobUnmap, fdArg, UInt64(handle)) }

    @discardableResult
    func closeBlob(_ handle: UInt32) -> Int { syscall(SyscallNumber.gpuBlobClose, fdArg, UInt64(handle)) }

    /// True once fence `seq` on (context, ring) signalled; false after the
    /// timeout (UInt64.max: none; 0: just check, and arm it for `wait`).
    func waitFence(context: UInt32, ring: UInt32, seq: UInt64, timeoutNanoseconds: UInt64) throws(SysError) -> Bool {
        let r = syscall(SyscallNumber.gpuFenceWait, fdArg, UInt64(context), UInt64(ring), seq, timeoutNanoseconds)
        if r == -NetErrno.ETIMEDOUT { return false }
        _ = try checked(r)
        return true
    }

    /// The fd, for `wait` (readable when an armed fence signalled).
    var file: File { File(fd: fd) }

    @discardableResult
    func close() -> Int { syscall(SyscallNumber.close, fdArg) }
}

extension Time {
    /// clock_ns: monotonic nanoseconds since boot.
    static var nanoseconds: UInt64 { UInt64(max(0, syscall(SyscallNumber.clockNanoseconds))) }
}
