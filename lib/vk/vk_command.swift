// lib/vk: command pools and command buffers (VK7 step 5, plus the
// dispatch/draw commands of steps 7 and 8).
//
// As in Mesa's venus driver (vn_command_buffer.c), a command buffer is
// recorded guest-side: `begin` starts an encoder with
// vkBeginCommandBuffer, each command appends its encoding, and `end`
// appends vkEndCommandBuffer and sends the whole stream to the ring as one
// batch (through an upload blob if it is large). Recording calls don't
// throw (like Vulkan's vkCmd*): a bad argument or an oversized buffer
// makes the buffer invalid, and `end` throws.

extension VKDevice {
    /// A command pool on the device's queue family. Its buffers can be
    /// re-recorded (`begin` resets them).
    func createCommandPool(transient: Bool = false) throws(VKError) -> VKCommandPool<T> {
        try checkAlive()
        let ctx = context
        let id = VkCommandPool(ctx.allocateID())
        var flags: VkCommandPoolCreateFlags = .resetCommandBuffer
        if transient { flags.insert(.transient) }
        let ci = VkCommandPoolCreateInfo(flags: flags, queueFamilyIndex: queueFamily)
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkCreateCommandPool(commandFlags: .generateReply, device: handle, pCreateInfo: ci,
                                                  pCommandPool: id) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreateCommandPoolReply in
                             try d.vkCreateCommandPoolReply() })
        }
        try vkCheck(r.result)
        track(.commandPool)
        return VKCommandPool(device: self, handle: id)
    }
}

final class VKCommandPool<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkCommandPool
    private(set) var destroyed = false
    private var buffers: [VKCommandBuffer<T>] = []

    init(device: VKDevice<T>, handle: VkCommandPool) {
        self.device = device
        self.handle = handle
    }

    /// vkAllocateCommandBuffers for one primary buffer (asynchronous, as
    /// Mesa does: allocation can't fail in a way the guest must see first).
    func allocate() throws(VKError) -> VKCommandBuffer<T> {
        if destroyed { throw .invalidUsage("command pool destroyed") }
        try device.checkAlive()
        let ctx = device.context
        let dev = device.handle
        let id = VkCommandBuffer(ctx.allocateID())
        let info = VkCommandBufferAllocateInfo(commandPool: handle, level: .primary, commandBufferCount: 1)
        try vkTry { () throws(VenusError) in
            try ctx.send { $0.vkAllocateCommandBuffers(device: dev, pAllocateInfo: info, pCommandBuffers: [id]) }
        }
        let c = VKCommandBuffer(pool: self, handle: id)
        buffers.append(c)
        return c
    }

    func release(_ c: VKCommandBuffer<T>) {
        if let i = buffers.firstIndex(where: { $0 === c }) { buffers.remove(at: i) }
    }

    /// vkResetCommandPool: every buffer back to the initial state.
    func reset() throws(VKError) {
        if destroyed { throw .invalidUsage("command pool destroyed") }
        let ctx = device.context
        let dev = device.handle
        try vkTry { () throws(VenusError) in
            try ctx.send { $0.vkResetCommandPool(device: dev, commandPool: handle, flags: VkCommandPoolResetFlags()) }
        }
        for b in buffers { b.resetLocal() }
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        for b in buffers { b.markFreed() }
        buffers = []
        device.untrack(.commandPool)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkDestroyCommandPool(device: dev, commandPool: handle) } }
    }
}

/// A color attachment of `beginRendering`.
struct VKColorAttachment<T: VenusTransport> {
    var view: VKImageView<T>
    var layout: VkImageLayout = .colorAttachmentOptimal
    var loadOp: VkAttachmentLoadOp = .clear
    var storeOp: VkAttachmentStoreOp = .store
    var clear: VkClearColorValue = .float32(0, 0, 0, 1)

    init(_ view: VKImageView<T>, layout: VkImageLayout = .colorAttachmentOptimal, loadOp: VkAttachmentLoadOp = .clear,
         storeOp: VkAttachmentStoreOp = .store, clear: VkClearColorValue = .float32(0, 0, 0, 1)) {
        self.view = view
        self.layout = layout
        self.loadOp = loadOp
        self.storeOp = storeOp
        self.clear = clear
    }
}

/// The depth attachment of `beginRendering`.
struct VKDepthAttachment<T: VenusTransport> {
    var view: VKImageView<T>
    var layout: VkImageLayout = .depthAttachmentOptimal
    var loadOp: VkAttachmentLoadOp = .clear
    var storeOp: VkAttachmentStoreOp = .dontCare
    var clearDepth: Float = 1

    init(_ view: VKImageView<T>, layout: VkImageLayout = .depthAttachmentOptimal, loadOp: VkAttachmentLoadOp = .clear,
         storeOp: VkAttachmentStoreOp = .dontCare, clearDepth: Float = 1) {
        self.view = view
        self.layout = layout
        self.loadOp = loadOp
        self.storeOp = storeOp
        self.clearDepth = clearDepth
    }
}

/// A barrier on (part of) an image, with its layout transition.
struct VKImageBarrier<T: VenusTransport> {
    var image: VKImage<T>
    var oldLayout: VkImageLayout
    var newLayout: VkImageLayout
    var srcStages: VkPipelineStageFlags2
    var srcAccess: VkAccessFlags2
    var dstStages: VkPipelineStageFlags2
    var dstAccess: VkAccessFlags2
    /// nil: the whole image.
    var range: VkImageSubresourceRange? = nil

    init(_ image: VKImage<T>, from oldLayout: VkImageLayout, to newLayout: VkImageLayout,
         srcStages: VkPipelineStageFlags2, srcAccess: VkAccessFlags2,
         dstStages: VkPipelineStageFlags2, dstAccess: VkAccessFlags2, range: VkImageSubresourceRange? = nil) {
        self.image = image
        self.oldLayout = oldLayout
        self.newLayout = newLayout
        self.srcStages = srcStages
        self.srcAccess = srcAccess
        self.dstStages = dstStages
        self.dstAccess = dstAccess
        self.range = range
    }
}

/// A barrier on (part of) a buffer.
struct VKBufferBarrier<T: VenusTransport> {
    var buffer: VKBuffer<T>
    var srcStages: VkPipelineStageFlags2
    var srcAccess: VkAccessFlags2
    var dstStages: VkPipelineStageFlags2
    var dstAccess: VkAccessFlags2
    var offset: UInt64 = 0
    var size: UInt64 = vkWholeSize

    init(_ buffer: VKBuffer<T>, srcStages: VkPipelineStageFlags2, srcAccess: VkAccessFlags2,
         dstStages: VkPipelineStageFlags2, dstAccess: VkAccessFlags2, offset: UInt64 = 0, size: UInt64 = vkWholeSize) {
        self.buffer = buffer
        self.srcStages = srcStages
        self.srcAccess = srcAccess
        self.dstStages = dstStages
        self.dstAccess = dstAccess
        self.offset = offset
        self.size = size
    }
}

final class VKCommandBuffer<T: VenusTransport> {
    enum State: Equatable { case initial, recording, executable, invalid, freed }

    unowned(unsafe) let pool: VKCommandPool<T>
    let handle: VkCommandBuffer
    private(set) var state: State = .initial
    /// Why the last recording went invalid.
    private(set) var invalidReason: String? = nil
    private var enc = VenusEncoder(limit: 0)
    /// Commands recorded since `begin` (not counting begin/end).
    private(set) var commandCount = 0
    /// Bytes sent at the last `end` (for tests and tracing).
    private(set) var lastStreamBytes = 0
    private var inRendering = false

    init(pool: VKCommandPool<T>, handle: VkCommandBuffer) {
        self.pool = pool
        self.handle = handle
    }

    var device: VKDevice<T> { pool.device }

    func markFreed() { state = .freed }
    func resetLocal() { if state != .freed { state = .initial; enc = VenusEncoder(limit: 0); inRendering = false } }

    /// Start recording (resets what was recorded before).
    func begin(oneTimeSubmit: Bool = true) throws(VKError) {
        guard state != .freed, !pool.destroyed else { throw .invalidUsage("command buffer freed") }
        try device.checkAlive()
        guard state != .recording else { throw .invalidUsage("command buffer already recording") }
        enc = VenusEncoder(limit: device.context.config.maxCommandSize, reserve: 4096)
        let flags: VkCommandBufferUsageFlags = oneTimeSubmit ? .oneTimeSubmit : []
        enc.vkBeginCommandBuffer(commandBuffer: handle, pBeginInfo: VkCommandBufferBeginInfo(flags: flags))
        state = .recording
        invalidReason = nil
        commandCount = 0
        inRendering = false
    }

    /// Finish recording and send the stream to the host. Throws if a
    /// recording call was invalid (the buffer is then `invalid`).
    func end() throws(VKError) {
        guard state == .recording else {
            throw .invalidUsage(invalidReason ?? "command buffer is not recording")
        }
        if inRendering { invalidate("end() inside beginRendering") }
        enc.vkEndCommandBuffer(commandBuffer: handle)
        if let e = enc.error { invalidate(e == .encoderFull ? "command buffer too large" : "invalid command argument") }
        guard state == .recording else { throw .invalidUsage(invalidReason ?? "invalid command buffer") }
        let bytes = enc.bytes
        enc = VenusEncoder(limit: 0)
        let ctx = device.context
        do throws(VenusError) {
            try ctx.send { $0.padded(bytes) }
        } catch {
            state = .invalid
            throw VKError(error)
        }
        lastStreamBytes = bytes.count
        state = .executable
    }

    /// vkFreeCommandBuffers.
    func free() {
        if state == .freed { return }
        state = .freed
        pool.release(self)
        guard !pool.destroyed else { return }
        let ctx = device.context
        let dev = device.handle
        let p = pool.handle
        if ctx.lostReason == nil {
            _ = try? ctx.send { $0.vkFreeCommandBuffers(device: dev, commandPool: p, commandBufferCount: 1,
                                                        pCommandBuffers: [handle]) }
        }
    }

    func destroy() { free() }

    // MARK: Recording helpers

    private func invalidate(_ why: String) {
        if state == .recording { state = .invalid; invalidReason = why }
    }

    /// True if commands may be recorded now (else the buffer goes invalid).
    private func recording(_ what: String) -> Bool {
        guard state == .recording else {
            if state != .invalid { invalidReason = "\(what) outside begin/end" }
            if state == .executable || state == .initial { state = .invalid }
            return false
        }
        commandCount += 1
        return true
    }

    private func alive(_ destroyed: Bool, _ what: String) -> Bool {
        if destroyed { invalidate("\(what) destroyed"); return false }
        return true
    }

    // MARK: Transfers (step 5)

    func copyBuffer(_ src: VKBuffer<T>, to dst: VKBuffer<T>, regions: [VkBufferCopy]) {
        guard recording("copyBuffer"), alive(src.destroyed || dst.destroyed, "buffer") else { return }
        guard !regions.isEmpty else { invalidate("copyBuffer without regions"); return }
        enc.vkCmdCopyBuffer(commandBuffer: handle, srcBuffer: src.handle, dstBuffer: dst.handle,
                            regionCount: UInt32(regions.count), pRegions: regions)
    }

    /// Copy `size` bytes (default: the smaller buffer).
    func copyBuffer(_ src: VKBuffer<T>, to dst: VKBuffer<T>, size: UInt64? = nil,
                    srcOffset: UInt64 = 0, dstOffset: UInt64 = 0) {
        copyBuffer(src, to: dst, regions: [VkBufferCopy(srcOffset: srcOffset, dstOffset: dstOffset,
                                                        size: size ?? min(src.size, dst.size))])
    }

    /// vkCmdFillBuffer: `size` bytes (multiple of 4, or the rest) of `data`.
    func fillBuffer(_ buffer: VKBuffer<T>, offset: UInt64 = 0, size: UInt64 = vkWholeSize, data: UInt32) {
        guard recording("fillBuffer"), alive(buffer.destroyed, "buffer") else { return }
        enc.vkCmdFillBuffer(commandBuffer: handle, dstBuffer: buffer.handle, dstOffset: offset, size: size, data: data)
    }

    /// vkCmdUpdateBuffer: up to 65536 bytes, a multiple of 4.
    func updateBuffer(_ buffer: VKBuffer<T>, offset: UInt64 = 0, bytes: [UInt8]) {
        guard recording("updateBuffer"), alive(buffer.destroyed, "buffer") else { return }
        guard !bytes.isEmpty, bytes.count <= 65536, bytes.count & 3 == 0, offset & 3 == 0 else {
            invalidate("updateBuffer: 4..65536 bytes, multiple of 4"); return
        }
        enc.vkCmdUpdateBuffer(commandBuffer: handle, dstBuffer: buffer.handle, dstOffset: offset,
                              dataSize: UInt64(bytes.count), pData: bytes)
    }

    func clearColorImage(_ image: VKImage<T>, layout: VkImageLayout = .transferDstOptimal,
                         color: VkClearColorValue, ranges: [VkImageSubresourceRange]? = nil) {
        guard recording("clearColorImage"), alive(image.destroyed, "image") else { return }
        let r = ranges ?? [image.fullRange]
        enc.vkCmdClearColorImage(commandBuffer: handle, image: image.handle, imageLayout: layout, pColor: color,
                                 rangeCount: UInt32(r.count), pRanges: r)
    }

    func clearDepthStencilImage(_ image: VKImage<T>, layout: VkImageLayout = .transferDstOptimal,
                                depth: Float = 1, stencil: UInt32 = 0) {
        guard recording("clearDepthStencilImage"), alive(image.destroyed, "image") else { return }
        let r = [image.fullRange]
        enc.vkCmdClearDepthStencilImage(commandBuffer: handle, image: image.handle, imageLayout: layout,
                                        pDepthStencil: VkClearDepthStencilValue(depth: depth, stencil: stencil),
                                        rangeCount: 1, pRanges: r)
    }

    /// The whole of mip 0, layer 0 of an image, tightly packed in the buffer.
    func wholeImageCopy(_ image: VKImage<T>, bufferOffset: UInt64 = 0) -> VkBufferImageCopy {
        VkBufferImageCopy(bufferOffset: bufferOffset,
                          imageSubresource: VkImageSubresourceLayers(aspectMask: image.aspect, mipLevel: 0,
                                                                     baseArrayLayer: 0, layerCount: 1),
                          imageExtent: image.extent)
    }

    func copyImageToBuffer(_ image: VKImage<T>, layout: VkImageLayout = .transferSrcOptimal, to buffer: VKBuffer<T>,
                           regions: [VkBufferImageCopy]? = nil) {
        guard recording("copyImageToBuffer"), alive(image.destroyed || buffer.destroyed, "image or buffer") else { return }
        let r = regions ?? [wholeImageCopy(image)]
        enc.vkCmdCopyImageToBuffer(commandBuffer: handle, srcImage: image.handle, srcImageLayout: layout,
                                   dstBuffer: buffer.handle, regionCount: UInt32(r.count), pRegions: r)
    }

    func copyBufferToImage(_ buffer: VKBuffer<T>, to image: VKImage<T>, layout: VkImageLayout = .transferDstOptimal,
                           regions: [VkBufferImageCopy]? = nil) {
        guard recording("copyBufferToImage"), alive(image.destroyed || buffer.destroyed, "image or buffer") else { return }
        let r = regions ?? [wholeImageCopy(image)]
        enc.vkCmdCopyBufferToImage(commandBuffer: handle, srcBuffer: buffer.handle, dstImage: image.handle,
                                   dstImageLayout: layout, regionCount: UInt32(r.count), pRegions: r)
    }

    // MARK: Barriers (synchronization2)

    /// vkCmdPipelineBarrier2 with any mix of global, buffer and image barriers.
    func barrier(memory: [VkMemoryBarrier2] = [], buffers: [VKBufferBarrier<T>] = [], images: [VKImageBarrier<T>] = []) {
        guard recording("barrier") else { return }
        var b: [VkBufferMemoryBarrier2] = []
        for x in buffers {
            guard alive(x.buffer.destroyed, "buffer") else { return }
            b.append(VkBufferMemoryBarrier2(srcStageMask: x.srcStages, srcAccessMask: x.srcAccess,
                                            dstStageMask: x.dstStages, dstAccessMask: x.dstAccess,
                                            srcQueueFamilyIndex: vkQueueFamilyIgnored,
                                            dstQueueFamilyIndex: vkQueueFamilyIgnored,
                                            buffer: x.buffer.handle, offset: x.offset, size: x.size))
        }
        var im: [VkImageMemoryBarrier2] = []
        for x in images {
            guard alive(x.image.destroyed, "image") else { return }
            im.append(VkImageMemoryBarrier2(srcStageMask: x.srcStages, srcAccessMask: x.srcAccess,
                                            dstStageMask: x.dstStages, dstAccessMask: x.dstAccess,
                                            oldLayout: x.oldLayout, newLayout: x.newLayout,
                                            srcQueueFamilyIndex: vkQueueFamilyIgnored,
                                            dstQueueFamilyIndex: vkQueueFamilyIgnored,
                                            image: x.image.handle, subresourceRange: x.range ?? x.image.fullRange))
        }
        guard !memory.isEmpty || !b.isEmpty || !im.isEmpty else { invalidate("empty barrier"); return }
        enc.vkCmdPipelineBarrier2(commandBuffer: handle, pDependencyInfo: VkDependencyInfo(
            memoryBarrierCount: UInt32(memory.count), pMemoryBarriers: memory,
            bufferMemoryBarrierCount: UInt32(b.count), pBufferMemoryBarriers: b,
            imageMemoryBarrierCount: UInt32(im.count), pImageMemoryBarriers: im))
    }

    /// A global memory barrier.
    func memoryBarrier(srcStages: VkPipelineStageFlags2, srcAccess: VkAccessFlags2,
                       dstStages: VkPipelineStageFlags2, dstAccess: VkAccessFlags2) {
        barrier(memory: [VkMemoryBarrier2(srcStageMask: srcStages, srcAccessMask: srcAccess,
                                          dstStageMask: dstStages, dstAccessMask: dstAccess)])
    }

    /// One image layout transition.
    func imageBarrier(_ image: VKImage<T>, from oldLayout: VkImageLayout, to newLayout: VkImageLayout,
                      srcStages: VkPipelineStageFlags2, srcAccess: VkAccessFlags2,
                      dstStages: VkPipelineStageFlags2, dstAccess: VkAccessFlags2) {
        barrier(images: [VKImageBarrier(image, from: oldLayout, to: newLayout, srcStages: srcStages, srcAccess: srcAccess,
                                        dstStages: dstStages, dstAccess: dstAccess)])
    }

    // MARK: Pipelines, descriptors, push constants (steps 6, 7)

    func bindPipeline(_ p: VKPipeline<T>) {
        guard recording("bindPipeline"), alive(p.destroyed, "pipeline") else { return }
        enc.vkCmdBindPipeline(commandBuffer: handle, pipelineBindPoint: p.bindPoint, pipeline: p.handle)
    }

    /// Bind sets at `firstSet` for the pipeline's bind point and layout.
    func bindDescriptorSets(_ sets: [VKDescriptorSet<T>], for pipeline: VKPipeline<T>, firstSet: UInt32 = 0) {
        guard recording("bindDescriptorSets"), alive(pipeline.destroyed, "pipeline") else { return }
        var h: [VkDescriptorSet] = []
        for s in sets {
            guard alive(s.destroyed, "descriptor set") else { return }
            h.append(s.handle)
        }
        guard !h.isEmpty else { invalidate("no descriptor sets"); return }
        enc.vkCmdBindDescriptorSets(commandBuffer: handle, pipelineBindPoint: pipeline.bindPoint,
                                    layout: pipeline.layout.handle, firstSet: firstSet,
                                    descriptorSetCount: UInt32(h.count), pDescriptorSets: h, dynamicOffsetCount: 0)
    }

    /// vkCmdPushConstants (`bytes` a multiple of 4).
    func pushConstants(_ layout: VKPipelineLayout<T>, stages: VkShaderStageFlags, offset: UInt32 = 0, bytes: [UInt8]) {
        guard recording("pushConstants"), alive(layout.destroyed, "pipeline layout") else { return }
        guard !bytes.isEmpty, bytes.count & 3 == 0, offset & 3 == 0 else {
            invalidate("push constants must be 4-byte multiples"); return
        }
        enc.vkCmdPushConstants(commandBuffer: handle, layout: layout.handle, stageFlags: stages, offset: offset,
                               size: UInt32(bytes.count), pValues: bytes)
    }

    func pushConstants(_ layout: VKPipelineLayout<T>, stages: VkShaderStageFlags, offset: UInt32 = 0, words: [UInt32]) {
        pushConstants(layout, stages: stages, offset: offset, bytes: vkBytes(words))
    }

    func dispatch(_ x: UInt32, _ y: UInt32 = 1, _ z: UInt32 = 1) {
        guard recording("dispatch") else { return }
        if inRendering { invalidate("dispatch inside beginRendering"); return }
        enc.vkCmdDispatch(commandBuffer: handle, groupCountX: x, groupCountY: y, groupCountZ: z)
    }

    // MARK: Rendering (step 8)

    /// vkCmdBeginRendering over `area` (default: the first attachment's
    /// image size).
    func beginRendering(color: [VKColorAttachment<T>], depth: VKDepthAttachment<T>? = nil, area: VkRect2D? = nil) {
        guard recording("beginRendering") else { return }
        if inRendering { invalidate("nested beginRendering"); return }
        var atts: [VkRenderingAttachmentInfo] = []
        for a in color {
            guard alive(a.view.destroyed, "image view") else { return }
            atts.append(VkRenderingAttachmentInfo(imageView: a.view.handle, imageLayout: a.layout,
                                                  loadOp: a.loadOp, storeOp: a.storeOp, clearValue: .color(a.clear)))
        }
        var d: VkRenderingAttachmentInfo? = nil
        if let x = depth {
            guard alive(x.view.destroyed, "depth view") else { return }
            d = VkRenderingAttachmentInfo(imageView: x.view.handle, imageLayout: x.layout, loadOp: x.loadOp,
                                          storeOp: x.storeOp,
                                          clearValue: .depthStencil(VkClearDepthStencilValue(depth: x.clearDepth, stencil: 0)))
        }
        let first = color.first?.view.image ?? depth?.view.image
        let full = VkRect2D(offset: VkOffset2D(), extent: VkExtent2D(width: first?.width ?? 0, height: first?.height ?? 0))
        let info = VkRenderingInfo(renderArea: area ?? full, layerCount: 1, colorAttachmentCount: UInt32(atts.count),
                                   pColorAttachments: atts, pDepthAttachment: d)
        enc.vkCmdBeginRendering(commandBuffer: handle, pRenderingInfo: info)
        inRendering = true
    }

    func endRendering() {
        guard recording("endRendering") else { return }
        if !inRendering { invalidate("endRendering without beginRendering"); return }
        enc.vkCmdEndRendering(commandBuffer: handle)
        inRendering = false
    }

    func setViewport(_ v: VkViewport) {
        guard recording("setViewport") else { return }
        enc.vkCmdSetViewport(commandBuffer: handle, firstViewport: 0, viewportCount: 1, pViewports: [v])
    }

    /// Viewport (depth 0...1) and scissor covering `width` x `height`.
    func setViewportAndScissor(width: UInt32, height: UInt32) {
        setViewport(VkViewport(x: 0, y: 0, width: Float(width), height: Float(height), minDepth: 0, maxDepth: 1))
        setScissor(VkRect2D(offset: VkOffset2D(), extent: VkExtent2D(width: width, height: height)))
    }

    func setScissor(_ r: VkRect2D) {
        guard recording("setScissor") else { return }
        enc.vkCmdSetScissor(commandBuffer: handle, firstScissor: 0, scissorCount: 1, pScissors: [r])
    }

    func bindVertexBuffers(_ buffers: [VKBuffer<T>], offsets: [UInt64]? = nil, firstBinding: UInt32 = 0) {
        guard recording("bindVertexBuffers") else { return }
        var h: [VkBuffer] = []
        for b in buffers {
            guard alive(b.destroyed, "vertex buffer") else { return }
            h.append(b.handle)
        }
        let o = offsets ?? [UInt64](repeating: 0, count: h.count)
        guard !h.isEmpty, o.count == h.count else { invalidate("vertex buffers and offsets differ"); return }
        enc.vkCmdBindVertexBuffers(commandBuffer: handle, firstBinding: firstBinding, bindingCount: UInt32(h.count),
                                   pBuffers: h, pOffsets: o)
    }

    func bindIndexBuffer(_ buffer: VKBuffer<T>, offset: UInt64 = 0, type: VkIndexType = .uint32) {
        guard recording("bindIndexBuffer"), alive(buffer.destroyed, "index buffer") else { return }
        enc.vkCmdBindIndexBuffer(commandBuffer: handle, buffer: buffer.handle, offset: offset, indexType: type)
    }

    func draw(vertexCount: UInt32, instanceCount: UInt32 = 1, firstVertex: UInt32 = 0, firstInstance: UInt32 = 0) {
        guard recording("draw") else { return }
        if !inRendering { invalidate("draw outside beginRendering"); return }
        enc.vkCmdDraw(commandBuffer: handle, vertexCount: vertexCount, instanceCount: instanceCount,
                      firstVertex: firstVertex, firstInstance: firstInstance)
    }

    func drawIndexed(indexCount: UInt32, instanceCount: UInt32 = 1, firstIndex: UInt32 = 0,
                     vertexOffset: Int32 = 0, firstInstance: UInt32 = 0) {
        guard recording("drawIndexed") else { return }
        if !inRendering { invalidate("drawIndexed outside beginRendering"); return }
        enc.vkCmdDrawIndexed(commandBuffer: handle, indexCount: indexCount, instanceCount: instanceCount,
                             firstIndex: firstIndex, vertexOffset: vertexOffset, firstInstance: firstInstance)
    }
}
