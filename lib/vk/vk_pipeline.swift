// lib/vk: descriptors, pipeline layouts, shader modules, compute and
// graphics pipelines (VK7 steps 6, 7 and 8).

/// One binding of a descriptor set layout.
struct VKDescriptorBinding {
    var binding: UInt32
    var type: VkDescriptorType
    var count: UInt32 = 1
    var stages: VkShaderStageFlags

    init(_ binding: UInt32, _ type: VkDescriptorType, count: UInt32 = 1, stages: VkShaderStageFlags) {
        self.binding = binding
        self.type = type
        self.count = count
        self.stages = stages
    }
}

/// A descriptor write: a buffer range or an image (with an optional
/// sampler) into one binding of a set.
struct VKDescriptorWrite<T: VenusTransport> {
    enum Resource {
        case buffer(VKBuffer<T>, offset: UInt64, range: UInt64)
        case image(VKImageView<T>, layout: VkImageLayout, sampler: VKSampler<T>?)
        case sampler(VKSampler<T>)
    }
    var set: VKDescriptorSet<T>
    var binding: UInt32
    var arrayElement: UInt32 = 0
    var type: VkDescriptorType
    var resource: Resource

    init(set: VKDescriptorSet<T>, binding: UInt32, arrayElement: UInt32 = 0, type: VkDescriptorType, _ resource: Resource) {
        self.set = set
        self.binding = binding
        self.arrayElement = arrayElement
        self.type = type
        self.resource = resource
    }

    func venus() -> VkWriteDescriptorSet {
        var w = VkWriteDescriptorSet(dstSet: set.handle, dstBinding: binding, dstArrayElement: arrayElement,
                                     descriptorCount: 1, descriptorType: type)
        switch resource {
        case let .buffer(b, offset, range):
            w.pBufferInfo = [VkDescriptorBufferInfo(buffer: b.handle, offset: offset, range: range)]
        case let .image(v, layout, sampler):
            w.pImageInfo = [VkDescriptorImageInfo(sampler: sampler?.handle ?? .null, imageView: v.handle, imageLayout: layout)]
        case .sampler(let s):
            w.pImageInfo = [VkDescriptorImageInfo(sampler: s.handle, imageView: .null, imageLayout: .undefined)]
        }
        return w
    }
}

extension VKDevice {
    func createDescriptorSetLayout(_ bindings: [VKDescriptorBinding]) throws(VKError) -> VKDescriptorSetLayout<T> {
        try checkAlive()
        let ctx = context
        let id = VkDescriptorSetLayout(ctx.allocateID())
        var b: [VkDescriptorSetLayoutBinding] = []
        for x in bindings {
            b.append(VkDescriptorSetLayoutBinding(binding: x.binding, descriptorType: x.type, descriptorCount: x.count,
                                                  stageFlags: x.stages))
        }
        let ci = VkDescriptorSetLayoutCreateInfo(bindingCount: UInt32(b.count), pBindings: b)
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkCreateDescriptorSetLayout(commandFlags: .generateReply, device: handle, pCreateInfo: ci,
                                                          pSetLayout: id) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreateDescriptorSetLayoutReply in
                             try d.vkCreateDescriptorSetLayoutReply() })
        }
        try vkCheck(r.result)
        track(.descriptorSetLayout)
        return VKDescriptorSetLayout(device: self, handle: id, bindings: bindings)
    }

    /// A pool for `maxSets` sets holding up to the given descriptor counts.
    /// `freeSets`: sets may be freed one by one (else only by `reset`).
    func createDescriptorPool(maxSets: UInt32, sizes: [VkDescriptorPoolSize],
                              freeSets: Bool = true) throws(VKError) -> VKDescriptorPool<T> {
        try checkAlive()
        guard maxSets > 0, !sizes.isEmpty else { throw .invalidUsage("empty descriptor pool") }
        let ctx = context
        let id = VkDescriptorPool(ctx.allocateID())
        let ci = VkDescriptorPoolCreateInfo(flags: freeSets ? .freeDescriptorSet : [], maxSets: maxSets,
                                            poolSizeCount: UInt32(sizes.count), pPoolSizes: sizes)
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkCreateDescriptorPool(commandFlags: .generateReply, device: handle, pCreateInfo: ci,
                                                     pDescriptorPool: id) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreateDescriptorPoolReply in
                             try d.vkCreateDescriptorPoolReply() })
        }
        try vkCheck(r.result)
        track(.descriptorPool)
        return VKDescriptorPool(device: self, handle: id, freeSets: freeSets)
    }

    /// vkUpdateDescriptorSets (asynchronous).
    func updateDescriptorSets(_ writes: [VKDescriptorWrite<T>]) throws(VKError) {
        try checkAlive()
        guard !writes.isEmpty else { return }
        var w: [VkWriteDescriptorSet] = []
        for x in writes {
            if x.set.destroyed { throw .invalidUsage("descriptor set freed") }
            w.append(x.venus())
        }
        let ctx = context
        try vkTry { () throws(VenusError) in
            try ctx.send { $0.vkUpdateDescriptorSets(device: handle, descriptorWriteCount: UInt32(w.count), pDescriptorWrites: w,
                                                     descriptorCopyCount: 0) }
        }
    }

    /// A pipeline layout: descriptor set layouts (set 0, 1, ...) and
    /// push-constant ranges.
    func createPipelineLayout(setLayouts: [VKDescriptorSetLayout<T>] = [],
                              pushConstants: [VkPushConstantRange] = []) throws(VKError) -> VKPipelineLayout<T> {
        try checkAlive()
        let ctx = context
        let id = VkPipelineLayout(ctx.allocateID())
        let sl = setLayouts.map { $0.handle }
        let ci = VkPipelineLayoutCreateInfo(setLayoutCount: UInt32(sl.count), pSetLayouts: sl,
                                            pushConstantRangeCount: UInt32(pushConstants.count),
                                            pPushConstantRanges: pushConstants)
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkCreatePipelineLayout(commandFlags: .generateReply, device: handle, pCreateInfo: ci,
                                                     pPipelineLayout: id) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreatePipelineLayoutReply in
                             try d.vkCreatePipelineLayoutReply() })
        }
        try vkCheck(r.result)
        track(.pipelineLayout)
        return VKPipelineLayout(device: self, handle: id, pushConstants: pushConstants)
    }

    /// A shader module from SPIR-V words (lib/spirv's `SPVModule.finish()`
    /// or the `spv*Shader()` demos). The words must start with the SPIR-V
    /// magic number.
    func createShaderModule(code: [UInt32]) throws(VKError) -> VKShaderModule<T> {
        try checkAlive()
        guard code.count >= 5, code[0] == 0x0723_0203 else { throw .invalidUsage("not SPIR-V") }
        let ctx = context
        let id = VkShaderModule(ctx.allocateID())
        let ci = VkShaderModuleCreateInfo(codeSize: UInt64(code.count * 4), pCode: code)
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkCreateShaderModule(commandFlags: .generateReply, device: handle, pCreateInfo: ci,
                                                   pShaderModule: id) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreateShaderModuleReply in
                             try d.vkCreateShaderModuleReply() })
        }
        try vkCheck(r.result)
        track(.shaderModule)
        return VKShaderModule(device: self, handle: id)
    }

    /// A compute pipeline (VK7 step 7).
    func createComputePipeline(layout: VKPipelineLayout<T>, shader: VKShaderModule<T>,
                               entryPoint: String = "main") throws(VKError) -> VKPipeline<T> {
        try checkAlive()
        if layout.destroyed || shader.destroyed { throw .invalidUsage("layout or shader destroyed") }
        let ctx = context
        let id = VkPipeline(ctx.allocateID())
        let ci = VkComputePipelineCreateInfo(
            stage: VkPipelineShaderStageCreateInfo(stage: .compute, module: shader.handle, pName: entryPoint),
            layout: layout.handle, basePipelineIndex: -1)
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkCreateComputePipelines(commandFlags: .generateReply, device: handle, pipelineCache: .null,
                                                       createInfoCount: 1, pCreateInfos: [ci], pPipelines: [id]) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreateComputePipelinesReply in
                             try d.vkCreateComputePipelinesReply() })
        }
        try vkCheck(r.result)
        guard r.result == .success else { throw .result(r.result) }
        track(.pipeline)
        return VKPipeline(device: self, handle: id, bindPoint: .compute, layout: layout)
    }

    /// A graphics pipeline for dynamic rendering (VK7 step 8): viewport and
    /// scissor are dynamic state (set them in the command buffer).
    func createGraphicsPipeline(_ desc: VKGraphicsPipelineDesc<T>) throws(VKError) -> VKPipeline<T> {
        try checkAlive()
        if desc.layout.destroyed || desc.vertexShader.destroyed || desc.fragmentShader.destroyed {
            throw .invalidUsage("layout or shader destroyed")
        }
        guard !desc.colorFormats.isEmpty || desc.depthFormat != .undefined else {
            throw .invalidUsage("a pipeline with no attachments")
        }
        let ctx = context
        let id = VkPipeline(ctx.allocateID())
        let ci = desc.venus()
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkCreateGraphicsPipelines(commandFlags: .generateReply, device: handle, pipelineCache: .null,
                                                        createInfoCount: 1, pCreateInfos: [ci], pPipelines: [id]) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkCreateGraphicsPipelinesReply in
                             try d.vkCreateGraphicsPipelinesReply() })
        }
        try vkCheck(r.result)
        guard r.result == .success else { throw .result(r.result) }
        track(.pipeline)
        return VKPipeline(device: self, handle: id, bindPoint: .graphics, layout: desc.layout)
    }
}

/// A graphics pipeline, Swift-shaped: two shader stages, vertex input,
/// fixed state, and the attachment formats (dynamic rendering, no render
/// pass). Viewport and scissor are always dynamic.
struct VKGraphicsPipelineDesc<T: VenusTransport> {
    var layout: VKPipelineLayout<T>
    var vertexShader: VKShaderModule<T>
    var fragmentShader: VKShaderModule<T>
    var vertexEntry = "main"
    var fragmentEntry = "main"
    var vertexBindings: [VkVertexInputBindingDescription] = []
    var vertexAttributes: [VkVertexInputAttributeDescription] = []
    var topology: VkPrimitiveTopology = .triangleList
    var polygonMode: VkPolygonMode = .fill
    var cullMode: VkCullModeFlags = []
    var frontFace: VkFrontFace = .counterClockwise
    var colorFormats: [VkFormat] = []
    var depthFormat: VkFormat = .undefined
    var depthTest = false
    var depthWrite = false
    var depthCompare: VkCompareOp = .less
    /// Standard alpha blending (src alpha, 1 - src alpha) on every color
    /// attachment; off: colors are written as they are.
    var blend = false

    init(layout: VKPipelineLayout<T>, vertexShader: VKShaderModule<T>, fragmentShader: VKShaderModule<T>,
         colorFormats: [VkFormat]) {
        self.layout = layout
        self.vertexShader = vertexShader
        self.fragmentShader = fragmentShader
        self.colorFormats = colorFormats
    }

    func venus() -> VkGraphicsPipelineCreateInfo {
        let stages = [
            VkPipelineShaderStageCreateInfo(stage: .vertex, module: vertexShader.handle, pName: vertexEntry),
            VkPipelineShaderStageCreateInfo(stage: .fragment, module: fragmentShader.handle, pName: fragmentEntry)]
        let attachment = VkPipelineColorBlendAttachmentState(
            blendEnable: blend, srcColorBlendFactor: blend ? .srcAlpha : .one,
            dstColorBlendFactor: blend ? .oneMinusSrcAlpha : .zero, colorBlendOp: .add,
            srcAlphaBlendFactor: .one, dstAlphaBlendFactor: blend ? .oneMinusSrcAlpha : .zero, alphaBlendOp: .add,
            colorWriteMask: [.r, .g, .b, .a])
        let attachments = [VkPipelineColorBlendAttachmentState](repeating: attachment, count: colorFormats.count)
        let hasDepth = depthFormat != .undefined
        let depthIsStencil = vkFormatAspect(depthFormat).contains(.stencil)
        return VkGraphicsPipelineCreateInfo(
            pNext: [.pipelineRenderingCreateInfo(VkPipelineRenderingCreateInfo(
                colorAttachmentCount: UInt32(colorFormats.count), pColorAttachmentFormats: colorFormats,
                depthAttachmentFormat: vkFormatAspect(depthFormat).contains(.depth) ? depthFormat : .undefined,
                stencilAttachmentFormat: depthIsStencil ? depthFormat : .undefined))],
            stageCount: 2, pStages: stages,
            pVertexInputState: VkPipelineVertexInputStateCreateInfo(
                vertexBindingDescriptionCount: UInt32(vertexBindings.count), pVertexBindingDescriptions: vertexBindings,
                vertexAttributeDescriptionCount: UInt32(vertexAttributes.count),
                pVertexAttributeDescriptions: vertexAttributes),
            pInputAssemblyState: VkPipelineInputAssemblyStateCreateInfo(topology: topology),
            pViewportState: VkPipelineViewportStateCreateInfo(viewportCount: 1, scissorCount: 1),
            pRasterizationState: VkPipelineRasterizationStateCreateInfo(
                polygonMode: polygonMode, cullMode: cullMode, frontFace: frontFace, lineWidth: 1),
            pMultisampleState: VkPipelineMultisampleStateCreateInfo(rasterizationSamples: .e1),
            pDepthStencilState: hasDepth ? VkPipelineDepthStencilStateCreateInfo(
                depthTestEnable: depthTest, depthWriteEnable: depthWrite, depthCompareOp: depthCompare,
                minDepthBounds: 0, maxDepthBounds: 1) : nil,
            pColorBlendState: VkPipelineColorBlendStateCreateInfo(
                logicOp: .copy, attachmentCount: UInt32(attachments.count), pAttachments: attachments,
                blendConstants: [0, 0, 0, 0]),
            pDynamicState: VkPipelineDynamicStateCreateInfo(dynamicStateCount: 2, pDynamicStates: [.viewport, .scissor]),
            layout: layout.handle, basePipelineIndex: -1)
    }
}

final class VKDescriptorSetLayout<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkDescriptorSetLayout
    let bindings: [VKDescriptorBinding]
    private(set) var destroyed = false

    init(device: VKDevice<T>, handle: VkDescriptorSetLayout, bindings: [VKDescriptorBinding]) {
        self.device = device
        self.handle = handle
        self.bindings = bindings
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        device.untrack(.descriptorSetLayout)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil {
            _ = try? ctx.send { $0.vkDestroyDescriptorSetLayout(device: dev, descriptorSetLayout: handle) }
        }
    }
}

final class VKDescriptorPool<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkDescriptorPool
    let freeSets: Bool
    private(set) var destroyed = false
    /// Sets allocated and not freed (they die with the pool or a reset).
    private var sets: [VKDescriptorSet<T>] = []

    init(device: VKDevice<T>, handle: VkDescriptorPool, freeSets: Bool) {
        self.device = device
        self.handle = handle
        self.freeSets = freeSets
    }

    /// vkAllocateDescriptorSets for one set (synchronous: a full pool is
    /// VK_ERROR_OUT_OF_POOL_MEMORY).
    func allocate(_ layout: VKDescriptorSetLayout<T>) throws(VKError) -> VKDescriptorSet<T> {
        if destroyed || layout.destroyed { throw .invalidUsage("pool or layout destroyed") }
        try device.checkAlive()
        let ctx = device.context
        let dev = device.handle
        let id = VkDescriptorSet(ctx.allocateID())
        let info = VkDescriptorSetAllocateInfo(descriptorPool: handle, descriptorSetCount: 1, pSetLayouts: [layout.handle])
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkAllocateDescriptorSets(commandFlags: .generateReply, device: dev, pAllocateInfo: info,
                                                       pDescriptorSets: [id]) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkAllocateDescriptorSetsReply in
                             try d.vkAllocateDescriptorSetsReply() })
        }
        try vkCheck(r.result)
        let s = VKDescriptorSet(pool: self, handle: id)
        sets.append(s)
        return s
    }

    func release(_ set: VKDescriptorSet<T>) {
        if let i = sets.firstIndex(where: { $0 === set }) { sets.remove(at: i) }
    }

    /// vkResetDescriptorPool: every set from it is freed.
    func reset() throws(VKError) {
        if destroyed { throw .invalidUsage("pool destroyed") }
        let ctx = device.context
        let dev = device.handle
        try vkTry { () throws(VenusError) in
            try ctx.send { $0.vkResetDescriptorPool(device: dev, descriptorPool: handle, flags: VkDescriptorPoolResetFlags()) }
        }
        for s in sets { s.markFreed() }
        sets = []
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        for s in sets { s.markFreed() }
        sets = []
        device.untrack(.descriptorPool)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkDestroyDescriptorPool(device: dev, descriptorPool: handle) } }
    }
}

final class VKDescriptorSet<T: VenusTransport> {
    unowned(unsafe) let pool: VKDescriptorPool<T>
    let handle: VkDescriptorSet
    private(set) var destroyed = false

    init(pool: VKDescriptorPool<T>, handle: VkDescriptorSet) {
        self.pool = pool
        self.handle = handle
    }

    func markFreed() { destroyed = true }

    /// Point `binding` at a buffer range (whole buffer by default).
    func write(binding: UInt32, buffer: VKBuffer<T>, type: VkDescriptorType = .storageBuffer,
               offset: UInt64 = 0, range: UInt64 = vkWholeSize) throws(VKError) {
        try pool.device.updateDescriptorSets([VKDescriptorWrite(set: self, binding: binding, type: type,
                                                                .buffer(buffer, offset: offset, range: range))])
    }

    /// Point `binding` at an image view (with a sampler for
    /// combinedImageSampler).
    func write(binding: UInt32, image: VKImageView<T>, layout: VkImageLayout,
               sampler: VKSampler<T>? = nil, type: VkDescriptorType) throws(VKError) {
        try pool.device.updateDescriptorSets([VKDescriptorWrite(set: self, binding: binding, type: type,
                                                                .image(image, layout: layout, sampler: sampler))])
    }

    /// vkFreeDescriptorSets (pools created with `freeSets`).
    func free() {
        if destroyed { return }
        destroyed = true
        pool.release(self)
        guard pool.freeSets, !pool.destroyed else { return }
        let ctx = pool.device.context
        let dev = pool.device.handle
        let p = pool.handle
        if ctx.lostReason == nil {
            _ = try? ctx.send { $0.vkFreeDescriptorSets(device: dev, descriptorPool: p, descriptorSetCount: 1,
                                                        pDescriptorSets: [handle]) }
        }
    }

    func destroy() { free() }
}

final class VKPipelineLayout<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkPipelineLayout
    let pushConstants: [VkPushConstantRange]
    private(set) var destroyed = false

    init(device: VKDevice<T>, handle: VkPipelineLayout, pushConstants: [VkPushConstantRange]) {
        self.device = device
        self.handle = handle
        self.pushConstants = pushConstants
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        device.untrack(.pipelineLayout)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkDestroyPipelineLayout(device: dev, pipelineLayout: handle) } }
    }
}

final class VKShaderModule<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkShaderModule
    private(set) var destroyed = false

    init(device: VKDevice<T>, handle: VkShaderModule) {
        self.device = device
        self.handle = handle
    }

    /// Fine once every pipeline using it is created.
    func destroy() {
        if destroyed { return }
        destroyed = true
        device.untrack(.shaderModule)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkDestroyShaderModule(device: dev, shaderModule: handle) } }
    }
}

final class VKPipeline<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let handle: VkPipeline
    let bindPoint: VkPipelineBindPoint
    unowned(unsafe) let layout: VKPipelineLayout<T>
    private(set) var destroyed = false

    init(device: VKDevice<T>, handle: VkPipeline, bindPoint: VkPipelineBindPoint, layout: VKPipelineLayout<T>) {
        self.device = device
        self.handle = handle
        self.bindPoint = bindPoint
        self.layout = layout
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        device.untrack(.pipeline)
        let ctx = device.context
        let dev = device.handle
        if ctx.lostReason == nil { _ = try? ctx.send { $0.vkDestroyPipeline(device: dev, pipeline: handle) } }
    }
}
