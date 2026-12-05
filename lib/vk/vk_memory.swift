// lib/vk: device memory, buffers, images, image views, samplers (VK7
// steps 3 and 4).

extension VKDevice {
    /// vkAllocateMemory of `size` bytes from memory type `typeIndex`
    /// (synchronous, so the host has the VkDeviceMemory before any blob is
    /// made from it). Host-visible sizes are rounded up to a page: the blob
    /// that maps it is page-sized and the host checks the export covers it.
    func allocateMemory(size: UInt64, typeIndex: UInt32) throws(VKError) -> VKDeviceMemory<T> {
        try checkAlive()
        let props = physicalDevice.memoryProperties
        guard Int(typeIndex) < props.memoryTypes.count else { throw .invalidUsage("memory type \(typeIndex)") }
        guard size > 0, size <= 1 << 40 else { throw .invalidUsage("allocation size \(size)") }
        let flags = props.memoryTypes[Int(typeIndex)].propertyFlags
        let hostVisible = flags.contains(.hostVisible)
        let allocSize = hostVisible ? (size + 4095) & ~4095 : size
        let ctx = context
        let id = VkDeviceMemory(ctx.allocateID())
        let info = VkMemoryAllocateInfo(allocationSize: allocSize, memoryTypeIndex: typeIndex)
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkAllocateMemory(commandFlags: .generateReply, device: handle, pAllocateInfo: info, pMemory: id) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkAllocateMemoryReply in
                             try d.vkAllocateMemoryReply() })
        }
        try vkCheck(r.result)
        track(.memory)
        let m = VKDeviceMemory(device: self, handle: id, size: allocSize, typeIndex: typeIndex, flags: flags)
        memories.append(m)
        return m
    }

    /// Allocate memory for `requirements` with a type chosen for `usage`.
    func allocateMemory(for requirements: VkMemoryRequirements, usage: VKMemoryUsage) throws(VKError) -> VKDeviceMemory<T> {
        guard let t = physicalDevice.memoryType(for: usage, typeBits: requirements.memoryTypeBits) else {
            throw .noMemoryType
        }
        return try allocateMemory(size: requirements.size, typeIndex: t)
    }
}

/// A VkDeviceMemory. Host-visible memory is mapped through a HOST3D blob
/// whose blob id is this memory's object id (Mesa's
/// vn_renderer_bo_create_from_device_memory), made on the first `map()`.
final class VKDeviceMemory<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkDeviceMemory
    let size: UInt64
    let typeIndex: UInt32
    let flags: VkMemoryPropertyFlags
    private(set) var destroyed = false
    private(set) var blob: VenusBlob? = nil
    private var mapping: UnsafeMutableRawPointer? = nil

    init(device: VKDevice<T>, handle: VkDeviceMemory, size: UInt64, typeIndex: UInt32, flags: VkMemoryPropertyFlags) {
        self.device = device
        self.handle = handle
        self.size = size
        self.typeIndex = typeIndex
        self.flags = flags
    }

    var isHostVisible: Bool { flags.contains(.hostVisible) }
    var isCoherent: Bool { flags.contains(.hostCoherent) }

    /// The whole memory mapped read/write (stable until `free`). Throws for
    /// memory that is not host-visible.
    func map() throws(VKError) -> UnsafeMutableRawPointer {
        if destroyed { throw .invalidUsage("memory freed") }
        if let p = mapping { return p }
        guard isHostVisible else { throw .invalidUsage("memory type \(typeIndex) is not host-visible") }
        try device.checkAlive()
        let ctx = device.context
        let b = try vkTry { () throws(VenusError) in
            try ctx.transport.createBlob(context: ctx.contextHandle, memory: .host3D, flags: .mappable,
                                         size: Int(size), blobID: handle.id)
        }
        blob = b
        let p: UnsafeMutableRawPointer
        do throws(VenusError) {
            p = try ctx.transport.mapBlob(b)
        } catch {
            ctx.transport.closeBlob(b)
            blob = nil
            throw VKError(error)
        }
        guard b.size >= Int(size) else { releaseBlob(); throw .invalidUsage("blob smaller than the memory") }
        mapping = p
        return p
    }

    /// Nothing to do on x86: the kernel maps every blob coherently (Mesa's
    /// virtgpu_bo_flush is a no-op for the same reason), and lib/vk hides
    /// host-visible types that are cached but not coherent. Kept so code
    /// written for non-coherent memory reads naturally; it orders the
    /// CPU's writes before what follows.
    func flush(offset: UInt64 = 0, size: UInt64 = vkWholeSize) {
        vkMemoryFence()
    }

    /// See `flush`: orders what follows after the CPU's reads.
    func invalidate(offset: UInt64 = 0, size: UInt64 = vkWholeSize) {
        vkMemoryFence()
    }

    /// Close the blob (unmap) without freeing the memory (device destroy).
    func releaseBlob() {
        if let b = blob { device.context.transport.closeBlob(b) }
        blob = nil
        mapping = nil
    }

    /// Close the blob, then vkFreeMemory (Mesa: bo unref before the free,
    /// so the host still sees the resource while it is imported).
    func free() {
        if destroyed { return }
        destroyed = true
        releaseBlob()
        device.untrack(.memory)
        if let i = device.memories.firstIndex(where: { $0 === self }) { device.memories.remove(at: i) }
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkFreeMemory(device: dev, memory: handle) } }
    }

    func destroy() { free() }
}

/// A full memory barrier (the compiler and the CPU).
@inline(never)
func vkMemoryFence() {
    var x: UInt = 0
    withUnsafeMutablePointer(to: &x) { p in
        _ = venusAtomicLoad32(UnsafeMutableRawPointer(p))
    }
}

// MARK: - Buffers

/// What `createBuffer` makes.
struct VKBufferCreateInfo {
    var size: UInt64
    var usage: VkBufferUsageFlags
    /// Allocate and bind dedicated memory of this kind (owned by the
    /// buffer, freed with it); nil: unbound, `bind` it yourself.
    var memory: VKMemoryUsage?

    init(size: UInt64, usage: VkBufferUsageFlags, memory: VKMemoryUsage? = nil) {
        self.size = size
        self.usage = usage
        self.memory = memory
    }
}

extension VKDevice {
    /// vkCreateBuffer + vkGetBufferMemoryRequirements in one round trip;
    /// with `info.memory`, also its own memory, bound at offset 0.
    func createBuffer(_ info: VKBufferCreateInfo) throws(VKError) -> VKBuffer<T> {
        try checkAlive()
        guard info.size > 0 else { throw .invalidUsage("buffer size 0") }
        let ctx = context
        let id = VkBuffer(ctx.allocateID())
        let ci = VkBufferCreateInfo(size: info.size, usage: info.usage, sharingMode: .exclusive)
        let (cr, rr) = try vkTry { () throws(VenusError) in
            try ctx.call({
                $0.vkCreateBuffer(commandFlags: .generateReply, device: handle, pCreateInfo: ci, pBuffer: id)
                $0.vkGetBufferMemoryRequirements(commandFlags: .generateReply, device: handle, buffer: id)
            }, decode: { (d: inout VenusDecoder) throws(VenusError) -> (VkCreateBufferReply, VkGetBufferMemoryRequirementsReply) in
                (try d.vkCreateBufferReply(), try d.vkGetBufferMemoryRequirementsReply())
            })
        }
        try vkCheck(cr.result)
        track(.buffer)
        let b = VKBuffer(device: self, handle: id, size: info.size, usage: info.usage,
                         requirements: rr.pMemoryRequirements ?? VkMemoryRequirements())
        if let usage = info.memory {
            do throws(VKError) {
                let m = try allocateMemory(for: b.requirements, usage: usage)
                b.ownedMemory = m
                try b.bind(m, offset: 0)
            } catch {
                b.destroy()
                throw error
            }
        }
        return b
    }

    /// A buffer with its own memory: `createBuffer(VKBufferCreateInfo(...))`.
    func createBuffer(size: UInt64, usage: VkBufferUsageFlags, memory: VKMemoryUsage) throws(VKError) -> VKBuffer<T> {
        try createBuffer(VKBufferCreateInfo(size: size, usage: usage, memory: memory))
    }
}

final class VKBuffer<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkBuffer
    let size: UInt64
    let usage: VkBufferUsageFlags
    let requirements: VkMemoryRequirements
    /// Memory allocated by createBuffer for this buffer (freed with it).
    var ownedMemory: VKDeviceMemory<T>? = nil
    private(set) var memory: VKDeviceMemory<T>? = nil
    private(set) var memoryOffset: UInt64 = 0
    private(set) var destroyed = false

    init(device: VKDevice<T>, handle: VkBuffer, size: UInt64, usage: VkBufferUsageFlags, requirements: VkMemoryRequirements) {
        self.device = device
        self.handle = handle
        self.size = size
        self.usage = usage
        self.requirements = requirements
    }

    /// vkBindBufferMemory (once; offset aligned to the requirements).
    func bind(_ memory: VKDeviceMemory<T>, offset: UInt64) throws(VKError) {
        if destroyed || memory.destroyed { throw .invalidUsage("bind of a destroyed object") }
        guard self.memory == nil else { throw .invalidUsage("buffer already bound") }
        let align = max(requirements.alignment, 1)
        guard offset % align == 0, offset <= memory.size, requirements.size <= memory.size - offset,
              requirements.memoryTypeBits & (1 << memory.typeIndex) != 0 else {
            throw .invalidUsage("memory doesn't fit the buffer's requirements")
        }
        let ctx = device.context
        let dev = device.handle
        try vkTry { () throws(VenusError) in
            try ctx.send { $0.vkBindBufferMemory(device: dev, buffer: handle, memory: memory.handle, memoryOffset: offset) }
        }
        self.memory = memory
        memoryOffset = offset
    }

    /// The buffer's bytes in its (host-visible) memory.
    func map() throws(VKError) -> UnsafeMutableRawPointer {
        guard let m = memory else { throw .invalidUsage("buffer not bound") }
        return try m.map() + Int(memoryOffset)
    }

    /// Copy `bytes` in at `offset` (host-visible memory).
    func write(_ bytes: [UInt8], at offset: Int = 0) throws(VKError) {
        guard offset >= 0, offset <= Int(size), bytes.count <= Int(size) - offset else {
            throw .invalidUsage("write past the buffer")
        }
        let p = try map()
        bytes.withUnsafeBytes { src in
            if let s = src.baseAddress { (p + offset).copyMemory(from: s, byteCount: bytes.count) }
        }
    }

    /// `count` bytes from `offset` (host-visible memory).
    func read(at offset: Int = 0, count: Int) throws(VKError) -> [UInt8] {
        guard offset >= 0, count >= 0, offset <= Int(size), count <= Int(size) - offset else {
            throw .invalidUsage("read past the buffer")
        }
        let p = try map()
        return Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(p + offset), count: count))
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        device.untrack(.buffer)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkDestroyBuffer(device: dev, buffer: handle) } }
        ownedMemory?.free()
        ownedMemory = nil
        memory = nil
    }
}

// MARK: - Images

/// What `createImage` makes (2D unless `depth` > 1; one mip, one layer by
/// default).
struct VKImageCreateInfo {
    var format: VkFormat
    var width: UInt32
    var height: UInt32
    var depth: UInt32 = 1
    var usage: VkImageUsageFlags
    var tiling: VkImageTiling = .optimal
    var mipLevels: UInt32 = 1
    var arrayLayers: UInt32 = 1
    var samples: VkSampleCountFlags = .e1
    /// Allocate and bind dedicated memory (owned by the image).
    var memory: VKMemoryUsage? = .deviceLocal

    init(format: VkFormat, width: UInt32, height: UInt32, usage: VkImageUsageFlags,
         memory: VKMemoryUsage? = .deviceLocal) {
        self.format = format
        self.width = width
        self.height = height
        self.usage = usage
        self.memory = memory
    }
}

extension VKDevice {
    /// vkCreateImage + vkGetImageMemoryRequirements in one round trip; with
    /// `info.memory`, also its own memory, bound.
    func createImage(_ info: VKImageCreateInfo) throws(VKError) -> VKImage<T> {
        try checkAlive()
        guard info.width > 0, info.height > 0, info.depth > 0, info.mipLevels > 0, info.arrayLayers > 0 else {
            throw .invalidUsage("image extent 0")
        }
        let ctx = context
        let id = VkImage(ctx.allocateID())
        let ci = VkImageCreateInfo(imageType: info.depth > 1 ? .e3D : .e2D, format: info.format,
                                   extent: VkExtent3D(width: info.width, height: info.height, depth: info.depth),
                                   mipLevels: info.mipLevels, arrayLayers: info.arrayLayers, samples: info.samples,
                                   tiling: info.tiling, usage: info.usage, sharingMode: .exclusive,
                                   initialLayout: .undefined)
        let (cr, rr) = try vkTry { () throws(VenusError) in
            try ctx.call({
                $0.vkCreateImage(commandFlags: .generateReply, device: handle, pCreateInfo: ci, pImage: id)
                $0.vkGetImageMemoryRequirements(commandFlags: .generateReply, device: handle, image: id)
            }, decode: { (d: inout VenusDecoder) throws(VenusError) -> (VkCreateImageReply, VkGetImageMemoryRequirementsReply) in
                (try d.vkCreateImageReply(), try d.vkGetImageMemoryRequirementsReply())
            })
        }
        try vkCheck(cr.result)
        track(.image)
        let img = VKImage(device: self, handle: id, info: info, requirements: rr.pMemoryRequirements ?? VkMemoryRequirements())
        if let usage = info.memory {
            do throws(VKError) {
                let m = try allocateMemory(for: img.requirements, usage: usage)
                img.ownedMemory = m
                try img.bind(m, offset: 0)
            } catch {
                img.destroy()
                throw error
            }
        }
        return img
    }
}

final class VKImage<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkImage
    let info: VKImageCreateInfo
    let requirements: VkMemoryRequirements
    var ownedMemory: VKDeviceMemory<T>? = nil
    private(set) var memory: VKDeviceMemory<T>? = nil
    private(set) var destroyed = false

    init(device: VKDevice<T>, handle: VkImage, info: VKImageCreateInfo, requirements: VkMemoryRequirements) {
        self.device = device
        self.handle = handle
        self.info = info
        self.requirements = requirements
    }

    var format: VkFormat { info.format }
    var width: UInt32 { info.width }
    var height: UInt32 { info.height }
    var extent: VkExtent3D { VkExtent3D(width: info.width, height: info.height, depth: info.depth) }

    /// The aspect of a format (depth/stencil formats, else color).
    var aspect: VkImageAspectFlags { vkFormatAspect(info.format) }

    /// Every mip and layer of `aspect`.
    var fullRange: VkImageSubresourceRange {
        VkImageSubresourceRange(aspectMask: aspect, baseMipLevel: 0, levelCount: info.mipLevels,
                                baseArrayLayer: 0, layerCount: info.arrayLayers)
    }

    func bind(_ memory: VKDeviceMemory<T>, offset: UInt64) throws(VKError) {
        if destroyed || memory.destroyed { throw .invalidUsage("bind of a destroyed object") }
        guard self.memory == nil else { throw .invalidUsage("image already bound") }
        let align = max(requirements.alignment, 1)
        guard offset % align == 0, offset <= memory.size, requirements.size <= memory.size - offset,
              requirements.memoryTypeBits & (1 << memory.typeIndex) != 0 else {
            throw .invalidUsage("memory doesn't fit the image's requirements")
        }
        let ctx = device.context
        let dev = device.handle
        try vkTry { () throws(VenusError) in
            try ctx.send { $0.vkBindImageMemory(device: dev, image: handle, memory: memory.handle, memoryOffset: offset) }
        }
        self.memory = memory
    }

    /// A view of the whole image (2D, or 3D for depth > 1).
    func createView(format: VkFormat? = nil) throws(VKError) -> VKImageView<T> {
        try device.createImageView(self, viewType: info.depth > 1 ? .e3D : .e2D, format: format ?? info.format,
                                   range: fullRange)
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        device.untrack(.image)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkDestroyImage(device: dev, image: handle) } }
        ownedMemory?.free()
        ownedMemory = nil
        memory = nil
    }
}

/// Depth/stencil aspects for depth formats, color for the rest.
func vkFormatAspect(_ f: VkFormat) -> VkImageAspectFlags {
    switch f.rawValue {
    case 124, 125, 126: return .depth                   // D16, X8_D24, D32
    case 127: return .stencil                           // S8
    case 128, 129, 130: return [.depth, .stencil]       // D16S8, D24S8, D32S8
    default: return .color
    }
}

/// Bytes per texel of the common uncompressed formats (0: unknown).
func vkFormatSize(_ f: VkFormat) -> Int {
    switch f.rawValue {
    case 9...15: return 1                              // R8
    case 16...22, 70...76, 124: return 2               // R8G8, R16, D16
    case 37...69, 77...83, 98...100, 125, 126: return 4  // RGBA8/BGRA8/ABGR8, A2R10G10B10, RG16, R32, D24, D32
    case 91...97, 101...103: return 8                  // RGBA16, RG32
    case 104...106: return 12                          // RGB32
    case 107...109: return 16                          // RGBA32
    default: return 0
    }
}

// MARK: - Image views and samplers

extension VKDevice {
    func createImageView(_ image: VKImage<T>, viewType: VkImageViewType = .e2D, format: VkFormat,
                         range: VkImageSubresourceRange) throws(VKError) -> VKImageView<T> {
        try checkAlive()
        if image.destroyed { throw .invalidUsage("image destroyed") }
        let ctx = context
        let id = VkImageView(ctx.allocateID())
        let ci = VkImageViewCreateInfo(image: image.handle, viewType: viewType, format: format,
                                       components: VkComponentMapping(), subresourceRange: range)
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkCreateImageView(commandFlags: .generateReply, device: handle, pCreateInfo: ci, pView: id) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreateImageViewReply in
                             try d.vkCreateImageViewReply() })
        }
        try vkCheck(r.result)
        track(.imageView)
        return VKImageView(device: self, handle: id, image: image, format: format)
    }

    /// A sampler: one filter and one address mode for all axes.
    func createSampler(filter: VkFilter = .linear, addressMode: VkSamplerAddressMode = .clampToEdge,
                       mipmapMode: VkSamplerMipmapMode = .nearest) throws(VKError) -> VKSampler<T> {
        try checkAlive()
        let ctx = context
        let id = VkSampler(ctx.allocateID())
        let ci = VkSamplerCreateInfo(magFilter: filter, minFilter: filter, mipmapMode: mipmapMode,
                                     addressModeU: addressMode, addressModeV: addressMode, addressModeW: addressMode,
                                     maxAnisotropy: 1, compareOp: .never, maxLod: 0.25,
                                     borderColor: .floatTransparentBlack)
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkCreateSampler(commandFlags: .generateReply, device: handle, pCreateInfo: ci, pSampler: id) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreateSamplerReply in
                             try d.vkCreateSamplerReply() })
        }
        try vkCheck(r.result)
        track(.sampler)
        return VKSampler(device: self, handle: id)
    }
}

final class VKImageView<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkImageView
    unowned(unsafe) let image: VKImage<T>
    let format: VkFormat
    private(set) var destroyed = false

    init(device: VKDevice<T>, handle: VkImageView, image: VKImage<T>, format: VkFormat) {
        self.device = device
        self.handle = handle
        self.image = image
        self.format = format
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        device.untrack(.imageView)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkDestroyImageView(device: dev, imageView: handle) } }
    }
}

final class VKSampler<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkSampler
    private(set) var destroyed = false

    init(device: VKDevice<T>, handle: VkSampler) {
        self.device = device
        self.handle = handle
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        device.untrack(.sampler)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkDestroySampler(device: dev, sampler: handle) } }
    }
}
