// lib/vk: a Swift-native Vulkan subset over Venus (VENUS_ROADMAP.md, VK7).
//
// The layers, bottom up:
//   lib/venus   the wire format (generated encoders/decoders) and the
//               runtime (VenusContext: ring, replies, object ids) over a
//               VenusTransport (the kernel's GPU fd, or a fake in tests)
//   lib/vk      this: classes per Vulkan object, value-type create infos,
//               typed throws (VKError), the Venus-specific parts done the
//               way Mesa's venus driver does them (src/virtio/vulkan):
//                 - memory: vkAllocateMemory on the ring; host-visible
//                   memory is a HOST3D blob whose blob id is the
//                   VkDeviceMemory's object id, mapped through the GPU fd
//                 - queues: vkGetDeviceQueue2 with VkDeviceQueueTimelineInfoMESA
//                   binds the queue to a virtio-gpu fence ring (ring_idx)
//                 - fences: vkQueueSubmit2 on the ring, then a SUBMIT_3D of
//                   vkWaitRingSeqnoMESA fenced on the queue's ring_idx, so
//                   `VKFence.wait` blocks in the kernel (gpu_fence_wait)
//                 - command buffers: recorded guest-side into an encoder and
//                   sent as one batch (begin ... end) at `end()`
//
// Everything is generic over the transport (`T: VenusTransport`); user
// programs use `VenusWifferTransport` (lib/vk/user/vk_wiffer.swift has
// `vkOpen`), host tests the scripted `VenusFakeHost`.
//
// Rules (VK7): every handle is a class with an explicit `destroy()` (also
// idempotent); children keep their parent `unowned(unsafe)`; the device
// counts its live objects and reports leaks when it is destroyed. One
// thread per instance.

/// lib/vk's errors.
enum VKError: Error, Equatable {
    /// The Venus context is gone (ring fatal, timeout, malformed reply,
    /// transport failure while live, or destroyed): open a new instance.
    case deviceLost(VenusLostReason)
    /// The host returned this VkResult (an error code).
    case result(VkResult)
    /// The host's Venus is one we don't speak, or has no Venus capset.
    case unsupportedHost(VenusHostIssue)
    /// The kernel refused something (errno).
    case transport(Int32)
    /// The device lacks something lib/vk needs (named).
    case unsupported(String)
    /// The caller used the API wrongly (named): bad arguments, a destroyed
    /// object, a command buffer in the wrong state.
    case invalidUsage(String)
    /// No memory type satisfies the request.
    case noMemoryType
}

extension VKError {
    /// Maps a lib/venus error. Decode errors only reach here after the
    /// context has been marked lost, so they are `deviceLost`.
    init(_ e: VenusError) {
        switch e {
        case .deviceLost(let r): self = .deviceLost(r)
        case .vkResult(let r): self = .result(VkResult(rawValue: r))
        case .unsupportedHost(let i): self = .unsupportedHost(i)
        case .transport(let c): self = .transport(c)
        case .invalidArgument: self = .invalidUsage("invalid argument to the encoder")
        case .encoderFull: self = .invalidUsage("command too large")
        default: self = .deviceLost(.malformedReply)
        }
    }

    /// True for a lost context and for the host's VK_ERROR_DEVICE_LOST.
    var isDeviceLost: Bool {
        switch self {
        case .deviceLost: return true
        case .result(let r): return r == .errorDeviceLost
        default: return false
        }
    }
}

extension VKError: CustomStringConvertible {
    var description: String {
        switch self {
        case .deviceLost(let r): return "device lost (\(r))"
        case .result(let r): return "VkResult \(vkResultName(r))"
        case .unsupportedHost(let i): return "unsupported Venus host (\(i))"
        case .transport(let c): return "GPU error \(c)"
        case .unsupported(let s): return "unsupported: \(s)"
        case .invalidUsage(let s): return "invalid usage: \(s)"
        case .noMemoryType: return "no suitable memory type"
        }
    }
}

/// A VkResult's name (for messages).
func vkResultName(_ r: VkResult) -> String {
    switch r {
    case .success: return "VK_SUCCESS"
    case .notReady: return "VK_NOT_READY"
    case .timeout: return "VK_TIMEOUT"
    case .incomplete: return "VK_INCOMPLETE"
    case .errorOutOfHostMemory: return "VK_ERROR_OUT_OF_HOST_MEMORY"
    case .errorOutOfDeviceMemory: return "VK_ERROR_OUT_OF_DEVICE_MEMORY"
    case .errorInitializationFailed: return "VK_ERROR_INITIALIZATION_FAILED"
    case .errorDeviceLost: return "VK_ERROR_DEVICE_LOST"
    case .errorMemoryMapFailed: return "VK_ERROR_MEMORY_MAP_FAILED"
    case .errorExtensionNotPresent: return "VK_ERROR_EXTENSION_NOT_PRESENT"
    case .errorFeatureNotPresent: return "VK_ERROR_FEATURE_NOT_PRESENT"
    case .errorTooManyObjects: return "VK_ERROR_TOO_MANY_OBJECTS"
    case .errorFormatNotSupported: return "VK_ERROR_FORMAT_NOT_SUPPORTED"
    case .errorFragmentedPool: return "VK_ERROR_FRAGMENTED_POOL"
    case .errorOutOfPoolMemory: return "VK_ERROR_OUT_OF_POOL_MEMORY"
    case .errorUnknown: return "VK_ERROR_UNKNOWN"
    default: return "\(r.rawValue)"
    }
}

/// Run lib/venus code, mapping its errors.
@inline(__always)
func vkTry<R>(_ body: () throws(VenusError) -> R) throws(VKError) -> R {
    do throws(VenusError) { return try body() } catch { throw VKError(error) }
}

/// Throw for an error VkResult (negative); success codes pass.
@inline(__always)
func vkCheck(_ r: VkResult) throws(VKError) {
    if r.rawValue < 0 { throw .result(r) }
}

/// VK_MAKE_API_VERSION(0, major, minor, patch).
func vkMakeVersion(_ major: UInt32, _ minor: UInt32, _ patch: UInt32 = 0) -> UInt32 {
    (major << 22) | ((minor & 0x3FF) << 12) | (patch & 0xFFF)
}

/// "1.3.250".
func vkVersionString(_ v: UInt32) -> String { "\(v >> 22).\((v >> 12) & 0x3FF).\(v & 0xFFF)" }

/// VK_WHOLE_SIZE.
let vkWholeSize: UInt64 = ~0
/// VK_QUEUE_FAMILY_IGNORED.
let vkQueueFamilyIgnored: UInt32 = ~0
/// errno EAGAIN from the kernel (the per-process fence cap).
let vkErrnoAgain: Int32 = 11
/// errno ENODEV: no 3D virtio-gpu (vkOpen).
let vkErrnoNoDevice: Int32 = 19

/// The kinds of objects a device counts (for the leak report).
enum VKObjectKind: Int, CaseIterable {
    case memory, buffer, image, imageView, sampler, descriptorSetLayout, descriptorPool,
         pipelineLayout, shaderModule, pipeline, commandPool, fence, semaphore

    var name: String {
        switch self {
        case .memory: return "VkDeviceMemory"
        case .buffer: return "VkBuffer"
        case .image: return "VkImage"
        case .imageView: return "VkImageView"
        case .sampler: return "VkSampler"
        case .descriptorSetLayout: return "VkDescriptorSetLayout"
        case .descriptorPool: return "VkDescriptorPool"
        case .pipelineLayout: return "VkPipelineLayout"
        case .shaderModule: return "VkShaderModule"
        case .pipeline: return "VkPipeline"
        case .commandPool: return "VkCommandPool"
        case .fence: return "VkFence"
        case .semaphore: return "VkSemaphore"
        }
    }
}

/// One line of a leak report: `count` objects of `kind` still alive.
struct VKLeak: Equatable {
    var kind: VKObjectKind
    var count: Int
}

/// Little-endian bytes of 32-bit words (push constants, buffer data).
func vkBytes(_ words: [UInt32]) -> [UInt8] {
    var out: [UInt8] = []
    out.reserveCapacity(words.count * 4)
    for w in words {
        out.append(UInt8(truncatingIfNeeded: w)); out.append(UInt8(truncatingIfNeeded: w >> 8))
        out.append(UInt8(truncatingIfNeeded: w >> 16)); out.append(UInt8(truncatingIfNeeded: w >> 24))
    }
    return out
}

/// Little-endian bytes of floats.
func vkBytes(_ floats: [Float]) -> [UInt8] { vkBytes(floats.map { $0.bitPattern }) }
