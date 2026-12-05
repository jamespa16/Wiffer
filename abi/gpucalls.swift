// The GPU part of the system call ABI (VENUS_ROADMAP.md VK4), compiled into
// the kernel and every program like abi/syscalls.swift.
//
// A GPU fd (gpu_open) is a process's handle on the machine's 3D virtio-gpu
// (VIRGL + RESOURCE_BLOB + CONTEXT_INIT and a host-visible region: run.sh
// --venus). Everything else names the fd plus a per-fd handle: contexts and
// blobs get small handles (1, 2, ... never reused on the fd), never host
// ids, except that a blob's host resource id is reported too (Venus
// commands carry it; the host resolves it only inside the context's own
// table). The kernel never parses what is submitted: SUBMIT_3D bytes go to
// the host's context as they are, sized and copied in.
//
// One GPU fd per process (-EBUSY for a second). It can be passed to a
// child, but only the process that opened it may use it (-EPERM); any
// holder may close it. Closing the last reference, exiting or being killed
// destroys its contexts (CTX_DESTROY first, waiting at most 1 s for fences
// in flight), then unmaps and frees every blob; mapped host-visible ranges
// are reused only once the process's address space is gone.
//
// Limits per fd (= per process): GPULimit. Exceeding a count is -EMFILE,
// host-visible bytes -ENOMEM, a submit -E2BIG, fences in flight -EAGAIN.
//
// `wait` (34) on a GPU fd: readable once a fence the process armed has
// signalled (gpu_fence_wait with timeout 0 arms it when it hasn't).

extension SyscallNumber {
    /// gpu_open() -> fd. -ENODEV without a 3D virtio-gpu.
    static let gpuOpen: UInt64 = 70
    /// gpu_info(fd, GPUDeviceInfo out).
    static let gpuInfo: UInt64 = 71
    /// gpu_capset(fd, id, version, buf, len) -> bytes stored: the capset's
    /// raw bytes (GET_CAPSET; at most len, at most GPULimit.maxCapset).
    /// -ENOENT: no such capset id, or a version past its maximum.
    static let gpuCapset: UInt64 = 72
    /// gpu_context_create(fd, capsetID, ringCount) -> context handle:
    /// CTX_CREATE with context_init = capsetID (≤ 255, a capset the
    /// device has) and ringCount fence timelines (ring 0 ..< ringCount,
    /// 1 ... 64).
    static let gpuContextCreate: UInt64 = 73
    /// gpu_context_destroy(fd, ctx): CTX_DESTROY (after its fences, at
    /// most 1 s), then every blob of the context is unmapped and freed.
    static let gpuContextDestroy: UInt64 = 74
    /// gpu_submit(fd, ctx, buf, len, fenceRing) -> fence seq: SUBMIT_3D of
    /// len bytes (a multiple of 4, ≤ GPULimit.maxSubmit). fenceRing
    /// GPUFenceRing.none (UInt64.max): unfenced, returns 0 once the device
    /// has taken it. Else fenced on that ring_idx: returns at once with the
    /// fence's sequence number on (ctx, ring), 1, 2, ... Submits and blob
    /// calls of one process reach the device in call order.
    static let gpuSubmit: UInt64 = 75
    /// gpu_blob_create(fd, GPUBlobRequest in/out) -> blob handle:
    /// RESOURCE_CREATE_BLOB on the request's context (memory: GPUBlobMemory,
    /// only host3D; flags: GPUBlobFlags), CTX_ATTACH_RESOURCE, and for a
    /// mappable blob RESOURCE_MAP_BLOB into the host-visible region. Fills
    /// in handle, resourceID (the host's), mapInfo (GPUMapInfo) and
    /// blobSize (size rounded up to a page).
    static let gpuBlobCreate: UInt64 = 76
    /// gpu_blob_map(fd, blob) -> address: the whole blob mapped read/write,
    /// no-exec, page aligned, with the caching mapInfo asks for (cached:
    /// write-back), at an address that stays until unmap or close. Mapping
    /// a mapped blob returns the same address. -EINVAL if not mappable.
    static let gpuBlobMap: UInt64 = 77
    /// gpu_blob_unmap(fd, blob): remove the process mapping (the blob stays).
    static let gpuBlobUnmap: UInt64 = 78
    /// gpu_blob_close(fd, blob): unmap, RESOURCE_UNMAP_BLOB, detach, unref.
    static let gpuBlobClose: UInt64 = 79
    /// gpu_fence_wait(fd, ctx, ring, seq, timeoutNs) -> 0 once fence seq of
    /// (ctx, ring) has signalled, -ETIMEDOUT (NetErrno, 110) after timeoutNs
    /// (UInt64.max: no limit; 0: just check, and arm the fence for `wait`),
    /// -EINTR if killed. -EINVAL for a seq not yet handed out.
    static let gpuFenceWait: UInt64 = 80
    /// clock_ns() -> nanoseconds since boot: monotonic (never goes back,
    /// across CPUs), the 100 Hz tick interpolated with the TSC.
    static let clockNanoseconds: UInt64 = 81
}

/// gpu_submit's fenceRing for "no fence".
enum GPUFenceRing {
    static let none: UInt64 = UInt64.max
}

/// RESOURCE_CREATE_BLOB blob_mem values (virtio spec).
enum GPUBlobMemory {
    static let guest: UInt32 = 1
    static let host3D: UInt32 = 2
    static let host3DGuest: UInt32 = 3
}

/// RESOURCE_CREATE_BLOB blob_flags (virtio spec).
enum GPUBlobFlags {
    static let mappable: UInt32 = 1
    static let shareable: UInt32 = 2
    static let crossDevice: UInt32 = 4
}

/// GPUBlobRequest.mapInfo: the caching the host asked for (VIRTIO_GPU_MAP_CACHE_*).
enum GPUMapInfo {
    static let none: UInt32 = 0
    static let cached: UInt32 = 1
    static let uncached: UInt32 = 2
    static let writeCombined: UInt32 = 3
}

/// Limits per GPU fd (one per process).
enum GPULimit {
    static let maxContexts = 4
    static let maxBlobs = 256
    /// Host-visible bytes held by mappable blobs.
    static let maxMappedBytes: UInt64 = 256 << 20
    /// Bytes of all blobs together (host memory).
    static let maxBlobBytes: UInt64 = 1 << 30
    static let maxSubmit = 64 * 1024
    /// Fenced submits not yet signalled.
    static let maxFences = 8
    /// Fences armed for `wait`.
    static let maxArmed = 16
    static let maxCapset = 64 * 1024
}

/// gpu_info's result (56 bytes, all UInt64).
struct GPUDeviceInfo {
    /// Negotiated virtio-gpu feature bits (VIRGL 1, EDID 2, RESOURCE_BLOB 8,
    /// CONTEXT_INIT 16, ...).
    var features: UInt64 = 0
    /// Bytes of the host-visible region, and how many are free now.
    var hostVisibleSize: UInt64 = 0
    var hostVisibleFree: UInt64 = 0
    /// Bit n: capset id n is there (ids < 64).
    var capsetMask: UInt64 = 0
    var maxSubmit: UInt64 = 0
    var maxMappedBytes: UInt64 = 0
    /// 1 when fences complete by interrupt, 0 when polled.
    var interrupts: UInt64 = 0
}

/// gpu_blob_create's request (in) and result (out), 48 bytes.
struct GPUBlobRequest {
    // In.
    var context: UInt32 = 0
    var memory: UInt32 = 0
    var flags: UInt32 = 0
    var reserved: UInt32 = 0
    var size: UInt64 = 0
    var blobID: UInt64 = 0
    // Out.
    var handle: UInt32 = 0
    var resourceID: UInt32 = 0
    var mapInfo: UInt32 = 0
    var reserved2: UInt32 = 0
    var blobSize: UInt64 = 0
}
