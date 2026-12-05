// lib/venus: the transport seam and the Venus capset (VENUS_ROADMAP.md, VK6).
//
// VenusTransport is everything the Venus runtime (venus_context.swift) needs
// from the kernel's GPU device. VK4's GPU fd implements it in user programs;
// the host tests implement it with a scripted fake host. The runtime only
// ever uses the transport for the few things a shared-memory ring can't do:
//
//   - the capset bytes (capset id 4, version 0),
//   - one Venus context (virtio-gpu CTX_CREATE with context_init = 4),
//   - SUBMIT_3D for the commands that must not go through the ring
//     (vkCreateRingMESA, vkNotifyRingMESA, vkDestroyRingMESA),
//   - blobs: HOST3D + MAPPABLE + blob_id 0 for shared memory (the ring, the
//     reply stream, uploads), mapped into the process,
//   - a monotonic clock and a "relax" hook for polling the ring head.
//
// Fences (`submit(fenceRing:)`, `waitFence`) are in the protocol for VK7
// (queue submissions); the VK6 runtime polls the ring head instead.

/// virtio-gpu capset id of Venus (VIRTIO_GPU_CAPSET_VENUS).
let venusCapsetID: UInt32 = 4
/// The only Venus capset version.
let venusCapsetVersion: UInt32 = 0

/// virtio-gpu `blob_mem` of RESOURCE_CREATE_BLOB (same values as the
/// virtio spec, Linux's VIRTGPU_BLOB_MEM_* and virglrenderer's).
struct VenusBlobMemory: Equatable {
    var rawValue: UInt32
    init(rawValue: UInt32) { self.rawValue = rawValue }
    /// Guest pages only (VIRTIO_GPU_BLOB_MEM_GUEST). Venus doesn't use it.
    static let guest = VenusBlobMemory(rawValue: 1)
    /// Host memory made by the context (VIRTIO_GPU_BLOB_MEM_HOST3D):
    /// blob id 0 + MAPPABLE is shared memory, otherwise the blob id names
    /// a VkDeviceMemory.
    static let host3D = VenusBlobMemory(rawValue: 2)
    /// VIRTIO_GPU_BLOB_MEM_HOST3D_GUEST. Venus doesn't use it.
    static let host3DGuest = VenusBlobMemory(rawValue: 3)
}

/// virtio-gpu `blob_flags` of RESOURCE_CREATE_BLOB.
struct VenusBlobFlags: OptionSet, Equatable {
    var rawValue: UInt32
    init(rawValue: UInt32) { self.rawValue = rawValue }
    /// VIRTIO_GPU_BLOB_FLAG_USE_MAPPABLE: the guest maps it (MAP_BLOB).
    static let mappable = VenusBlobFlags(rawValue: 1)
    /// VIRTIO_GPU_BLOB_FLAG_USE_SHAREABLE: exportable. Must not be set on
    /// shared memory (virglrenderer then looks for a VkDeviceMemory).
    static let shareable = VenusBlobFlags(rawValue: 2)
    /// VIRTIO_GPU_BLOB_FLAG_USE_CROSS_DEVICE.
    static let crossDevice = VenusBlobFlags(rawValue: 4)
}

/// A blob resource made by `VenusTransport.createBlob`.
struct VenusBlob: Equatable {
    /// The transport's handle (per GPU fd, never a host resource id).
    var handle: UInt32
    /// The host's resource id. Venus commands carry it
    /// (VkRingCreateInfoMESA.resourceId, VkCommandStreamDescriptionMESA,
    /// VkImportMemoryResourceInfoMESA), so the kernel must report it.
    var resourceID: UInt32
    /// Size in bytes (what was asked, rounded up to the transport's page).
    var size: Int

    init(handle: UInt32, resourceID: UInt32, size: Int) {
        self.handle = handle
        self.resourceID = resourceID
        self.size = size
    }
}

/// What the Venus runtime needs from the kernel (VK4). Generic use only:
/// `VenusContext<T: VenusTransport>`. A class, so the runtime can hold one.
///
/// Errors are `VenusError.transport(code)` with the kernel's error code
/// (or `unsupportedHost` / `invalidArgument` where that is what it means).
protocol VenusTransport: AnyObject {
    /// The capset's bytes (GET_CAPSET; at most `maxBytes`). Throws if the
    /// device has no such capset.
    func capset(id: UInt32, version: UInt32, maxBytes: Int) throws(VenusError) -> [UInt8]

    /// Create a context: CTX_CREATE with `context_init = capsetID` (low 8
    /// bits: VIRTIO_GPU_CONTEXT_INIT_CAPSET_ID_MASK) and `ringCount` fence
    /// timelines (ring_idx 0 ..< ringCount). Returns the transport's handle.
    func createContext(capsetID: UInt32, ringCount: UInt32) throws(VenusError) -> UInt32

    /// Destroy a context: unmap, detach and unref its blobs, CTX_DESTROY.
    func destroyContext(_ context: UInt32)

    /// SUBMIT_3D: `bytes` (a multiple of 4) go to the host's context
    /// decoder in order with everything else on the control queue. With
    /// `fenceRing`, the command carries a fence on that ring_idx
    /// (VIRTIO_GPU_FLAG_FENCE | VIRTIO_GPU_FLAG_INFO_RING_IDX) and the
    /// fence's sequence number is returned; without, 0.
    func submit(context: UInt32, _ bytes: [UInt8], fenceRing: UInt32?) throws(VenusError) -> UInt64

    /// RESOURCE_CREATE_BLOB on `context` (hdr.ctx_id), then RESOURCE_MAP_BLOB
    /// if `flags` has `.mappable`, then CTX_ATTACH_RESOURCE. `size` is
    /// rounded up to a page. `blobID` is 0 for shared memory or a
    /// VkDeviceMemory object id.
    func createBlob(context: UInt32, memory: VenusBlobMemory, flags: VenusBlobFlags,
                    size: Int, blobID: UInt64) throws(VenusError) -> VenusBlob

    /// Map a mappable blob into this process (read/write, not executable,
    /// page aligned, the whole `blob.size`), or return the existing mapping.
    func mapBlob(_ blob: VenusBlob) throws(VenusError) -> UnsafeMutableRawPointer

    /// Unmap it from this process (the blob stays).
    func unmapBlob(_ blob: VenusBlob)

    /// Unmap if mapped, detach, RESOURCE_UNMAP_BLOB and RESOURCE_UNREF.
    func closeBlob(_ blob: VenusBlob)

    /// Wait for fence `seq` on `ring` of `context`: true once signalled,
    /// false after `timeoutNanoseconds`.
    func waitFence(context: UInt32, ring: UInt32, seq: UInt64,
                   timeoutNanoseconds: UInt64) throws(VenusError) -> Bool

    /// A monotonic clock in nanoseconds (for ring timeouts).
    func nowNanoseconds() -> UInt64

    /// Called each time the runtime polls the ring head without progress
    /// (`iteration` counts from 0 per wait): spin, yield or sleep briefly.
    func relax(_ iteration: Int)
}

// MARK: - Capset

/// `struct virgl_renderer_capset_venus` (virglrenderer src/venus_hw.h): 160
/// little-endian bytes. Older hosts send fewer; missing fields read as 0.
struct VenusCapset: Equatable {
    /// Bytes in the full struct.
    static let size = 160
    /// Bytes up to and including supports_blob_id_0 (all VK6 requires).
    static let minimumSize = 20

    var wireFormatVersion: UInt32 = 0
    var vkXmlVersion: UInt32 = 0
    var commandSerializationSpecVersion: UInt32 = 0
    var protocolSpecVersion: UInt32 = 0
    var supportsBlobID0 = false
    /// vk_extension_mask1: 32 words; extension number N is bit N % 32 of
    /// word N / 32. Bit 0 of word 0 says the mask is valid.
    var extensionMask: [UInt32] = []
    var allowVkWaitSyncs = false
    var supportsMultipleTimelines = false
    var useGuestVram = false

    init() {}

    /// Parse capset bytes (never traps; extra trailing bytes are ignored).
    /// Throws `unsupportedHost(.capsetTruncated)` if the required fields
    /// are missing.
    static func parse(_ b: [UInt8]) throws(VenusError) -> VenusCapset {
        guard b.count >= minimumSize else { throw .unsupportedHost(.capsetTruncated(b.count)) }
        func word(_ i: Int) -> UInt32 {
            let o = i * 4
            guard o + 4 <= b.count else { return 0 }
            return UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24
        }
        var c = VenusCapset()
        c.wireFormatVersion = word(0)
        c.vkXmlVersion = word(1)
        c.commandSerializationSpecVersion = word(2)
        c.protocolSpecVersion = word(3)
        c.supportsBlobID0 = word(4) != 0
        c.extensionMask = []
        for i in 0..<32 { c.extensionMask.append(word(5 + i)) }
        c.allowVkWaitSyncs = word(37) != 0
        c.supportsMultipleTimelines = word(38) != 0
        c.useGuestVram = word(39) != 0
        return c
    }

    /// Refuse a host this runtime can't speak to (VK6a): a different wire
    /// format, Vulkan below 1.1, protocol spec 0, or no blob id 0.
    func check() throws(VenusError) {
        guard wireFormatVersion == venusWireFormatVersion else {
            throw .unsupportedHost(.wireFormat(wireFormatVersion))
        }
        guard vkXmlVersion >= venusVulkan1_1 else { throw .unsupportedHost(.vkXmlVersion(vkXmlVersion)) }
        guard commandSerializationSpecVersion != 0, protocolSpecVersion != 0 else {
            throw .unsupportedHost(.protocolVersion)
        }
        guard supportsBlobID0 else { throw .unsupportedHost(.noBlobID0) }
    }

    /// The vk.xml version both sides speak (the lower one), as Mesa does.
    var effectiveVkXmlVersion: UInt32 { min(vkXmlVersion, venusVkXmlVersion) }
    /// The VK_MESA_venus_protocol spec version both sides speak.
    var effectiveProtocolSpecVersion: UInt32 { min(protocolSpecVersion, venusProtocolSpecVersion) }
    /// The VK_EXT_command_serialization spec version both sides speak.
    var effectiveCommandSerializationSpecVersion: UInt32 {
        min(commandSerializationSpecVersion, venusCommandSerializationSpecVersion)
    }

    /// Whether the extension mask is meaningful (bit 0 of word 0). If not,
    /// the host's protocol is assumed to support every extension.
    var extensionMaskValid: Bool { (extensionMask.first ?? 0) & 1 != 0 }

    /// Whether the host's protocol knows extension number `number` (the
    /// registry's `number`, 1 ... 1023).
    func hostSupportsExtension(number: Int) -> Bool {
        guard number > 0, number < 1024 else { return false }
        guard extensionMaskValid else { return true }
        let w = number / 32
        guard w < extensionMask.count else { return false }
        return extensionMask[w] & (1 << UInt32(number % 32)) != 0
    }

    /// The 160 bytes of this capset (for tests and fake hosts).
    func encoded() -> [UInt8] {
        var out: [UInt8] = []
        func put(_ v: UInt32) {
            out.append(UInt8(truncatingIfNeeded: v)); out.append(UInt8(truncatingIfNeeded: v >> 8))
            out.append(UInt8(truncatingIfNeeded: v >> 16)); out.append(UInt8(truncatingIfNeeded: v >> 24))
        }
        put(wireFormatVersion); put(vkXmlVersion); put(commandSerializationSpecVersion)
        put(protocolSpecVersion); put(supportsBlobID0 ? 1 : 0)
        for i in 0..<32 { put(i < extensionMask.count ? extensionMask[i] : 0) }
        put(allowVkWaitSyncs ? 1 : 0); put(supportsMultipleTimelines ? 1 : 0); put(useGuestVram ? 1 : 0)
        return out
    }
}

/// VK_API_VERSION_1_1, the lowest Vulkan Venus accepts.
let venusVulkan1_1: UInt32 = (1 << 22) | (1 << 12)
/// VK_API_VERSION_1_3, what `VenusContext.createInstance` asks for by default.
let venusVulkan1_3: UInt32 = (1 << 22) | (3 << 12)
