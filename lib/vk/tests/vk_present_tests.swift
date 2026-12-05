// Host tests for VKWindowPresenter (VK9) against the scripted fake host:
// what it creates per frame, the command streams of acquire/present, fence
// order, delivery, resize and teardown; and vkCopyPixels.

func vkPresentTests(_ t: Tests) {
    vkCopyPixelsTests(t)
    vkPresenterScriptTests(t)
}

func vkCopyPixelsTests(_ t: Tests) {
    t.section("present: pixel copy")
    // 3x2 source with a padded row (16 bytes), BGRA words with alpha set.
    var src: [UInt32] = [0xFF11_2233, 0xFF44_5566, 0xFF77_8899, 0xDEAD,
                         0x80AA_BBCC, 0x00DD_EEFF, 0xFF00_0001, 0xBEEF]
    var dst = [UInt32](repeating: 0xFFFF_FFFF, count: 4 * 3)
    src.withUnsafeMutableBytes { s in
        dst.withUnsafeMutableBufferPointer { d in
            vkCopyPixels(s.baseAddress!, srcRowBytes: 16, rgba: false, width: 3, height: 2, to: d.baseAddress!, dstStride: 4)
        }
    }
    t.equal(Array(dst[0..<4]), [0x11_2233, 0x44_5566, 0x77_8899, 0xFFFF_FFFF], "BGRA row 0: alpha cleared, stride kept")
    t.equal(Array(dst[4..<8]), [0xAA_BBCC, 0xDD_EEFF, 0x00_0001, 0xFFFF_FFFF], "BGRA row 1")
    t.equal(Array(dst[8..<12]), [0xFFFF_FFFF, 0xFFFF_FFFF, 0xFFFF_FFFF, 0xFFFF_FFFF], "nothing past the height")
    // RGBA bytes 11 22 33 FF are the word 0xFF332211: R=0x11 G=0x22 B=0x33.
    var rgba: [UInt32] = [0xFF33_2211, 0x0066_5544]
    var out = [UInt32](repeating: 0, count: 2)
    rgba.withUnsafeMutableBytes { s in
        out.withUnsafeMutableBufferPointer { d in
            vkCopyPixels(s.baseAddress!, srcRowBytes: 8, rgba: true, width: 2, height: 1, to: d.baseAddress!, dstStride: 2)
        }
    }
    t.equal(out, [0x11_2233, 0x44_5566], "RGBA: R and B swapped, alpha dropped")
    // Bad geometry copies nothing.
    out = [7, 7]
    rgba.withUnsafeMutableBytes { s in
        out.withUnsafeMutableBufferPointer { d in
            vkCopyPixels(s.baseAddress!, srcRowBytes: 4, rgba: true, width: 2, height: 1, to: d.baseAddress!, dstStride: 2)
            vkCopyPixels(s.baseAddress!, srcRowBytes: 8, rgba: true, width: 2, height: 1, to: d.baseAddress!, dstStride: 1)
            vkCopyPixels(s.baseAddress!, srcRowBytes: 8, rgba: true, width: 0, height: 1, to: d.baseAddress!, dstStride: 2)
        }
    }
    t.equal(out, [7, 7], "short rows, narrow destination, empty: no copy")
}

/// Script the per-frame resources of a 4x2 presenter with a D32 depth
/// image, ids from `base`: image, memory, view, depth image, memory, view,
/// readback buffer, memory.
func vkTestScriptPresentFrame(_ host: VenusFakeHost, base: UInt64, width: UInt32, height: UInt32) {
    let reqs = VkMemoryRequirements(size: UInt64(width * height * 4), alignment: 16, memoryTypeBits: 1)
    func image(_ id: UInt64, _ format: VkFormat, _ usage: VkImageUsageFlags, _ aspect: VkImageAspectFlags) {
        let ci = VkImageCreateInfo(imageType: .e2D, format: format, extent: VkExtent3D(width: width, height: height, depth: 1),
                                   mipLevels: 1, arrayLayers: 1, samples: .e1, tiling: .optimal, usage: usage,
                                   sharingMode: .exclusive, initialLayout: .undefined)
        host.expect({
            $0.vkCreateImage(commandFlags: .generateReply, device: VkDevice(4), pCreateInfo: ci, pImage: VkImage(id))
            $0.vkGetImageMemoryRequirements(commandFlags: .generateReply, device: VkDevice(4), image: VkImage(id))
        }, reply: {
            $0.vkCreateImageReply(VkCreateImageReply(result: .success, pImage: VkImage(id)))
            $0.vkGetImageMemoryRequirementsReply(VkGetImageMemoryRequirementsReply(pMemoryRequirements: reqs))
        })
        host.expect({ $0.vkAllocateMemory(commandFlags: .generateReply, device: VkDevice(4),
                                          pAllocateInfo: VkMemoryAllocateInfo(allocationSize: 4096, memoryTypeIndex: 0),
                                          pMemory: VkDeviceMemory(id + 1)) },
                    reply: { $0.vkAllocateMemoryReply(VkAllocateMemoryReply(result: .success, pMemory: VkDeviceMemory(id + 1))) })
        host.expect({ $0.vkBindImageMemory(device: VkDevice(4), image: VkImage(id), memory: VkDeviceMemory(id + 1), memoryOffset: 0) })
        let range = VkImageSubresourceRange(aspectMask: aspect, baseMipLevel: 0, levelCount: 1, baseArrayLayer: 0, layerCount: 1)
        host.expect({ $0.vkCreateImageView(commandFlags: .generateReply, device: VkDevice(4), pCreateInfo: VkImageViewCreateInfo(
            image: VkImage(id), viewType: .e2D, format: format, components: VkComponentMapping(), subresourceRange: range),
            pView: VkImageView(id + 2)) },
                    reply: { $0.vkCreateImageViewReply(VkCreateImageViewReply(result: .success, pView: VkImageView(id + 2))) })
    }
    image(base, .b8g8r8a8Unorm, [.colorAttachment, .transferSrc], .color)
    image(base + 3, .d32Sfloat, .depthStencilAttachment, .depth)
    vkTestScriptBuffer(host, id: base + 6, size: UInt64(width * height * 4), usage: .transferDst, reqs: reqs, type: 0,
                       allocSize: 4096)
}

/// Script the teardown of one frame's sized resources (ids as above).
func vkTestScriptPresentFrameDestroy(_ host: VenusFakeHost, base: UInt64) {
    host.expect({ $0.vkDestroyImageView(device: VkDevice(4), imageView: VkImageView(base + 2)) })
    host.expect({ $0.vkDestroyImage(device: VkDevice(4), image: VkImage(base)) })
    host.expect({ $0.vkFreeMemory(device: VkDevice(4), memory: VkDeviceMemory(base + 1)) })
    host.expect({ $0.vkDestroyImageView(device: VkDevice(4), imageView: VkImageView(base + 5)) })
    host.expect({ $0.vkDestroyImage(device: VkDevice(4), image: VkImage(base + 3)) })
    host.expect({ $0.vkFreeMemory(device: VkDevice(4), memory: VkDeviceMemory(base + 4)) })
    vkTestScriptBufferDestroy(host, id: base + 6)
}

/// The stream of one presented frame: acquire's barriers, then the copy.
func vkTestPresentStream(cb: VkCommandBuffer, image: UInt64, depth: UInt64, buffer: UInt64,
                         width: UInt32, height: UInt32) -> [UInt8] {
    func range(_ a: VkImageAspectFlags) -> VkImageSubresourceRange {
        VkImageSubresourceRange(aspectMask: a, baseMipLevel: 0, levelCount: 1, baseArrayLayer: 0, layerCount: 1)
    }
    let ign = vkQueueFamilyIgnored
    return venusTestBytes {
        $0.vkBeginCommandBuffer(commandBuffer: cb, pBeginInfo: VkCommandBufferBeginInfo(flags: .oneTimeSubmit))
        let acquire = [
            VkImageMemoryBarrier2(srcStageMask: .topOfPipe, srcAccessMask: [], dstStageMask: .colorAttachmentOutput,
                                  dstAccessMask: .colorAttachmentWrite, oldLayout: .undefined, newLayout: .colorAttachmentOptimal,
                                  srcQueueFamilyIndex: ign, dstQueueFamilyIndex: ign, image: VkImage(image),
                                  subresourceRange: range(.color)),
            VkImageMemoryBarrier2(srcStageMask: .topOfPipe, srcAccessMask: [], dstStageMask: [.earlyFragmentTests, .lateFragmentTests],
                                  dstAccessMask: [.depthStencilAttachmentRead, .depthStencilAttachmentWrite],
                                  oldLayout: .undefined, newLayout: .depthAttachmentOptimal,
                                  srcQueueFamilyIndex: ign, dstQueueFamilyIndex: ign, image: VkImage(depth),
                                  subresourceRange: range(.depth))]
        $0.vkCmdPipelineBarrier2(commandBuffer: cb, pDependencyInfo: VkDependencyInfo(imageMemoryBarrierCount: 2,
                                                                                       pImageMemoryBarriers: acquire))
        let toSrc = VkImageMemoryBarrier2(srcStageMask: .colorAttachmentOutput, srcAccessMask: .colorAttachmentWrite,
                                          dstStageMask: .copy, dstAccessMask: .transferRead,
                                          oldLayout: .colorAttachmentOptimal, newLayout: .transferSrcOptimal,
                                          srcQueueFamilyIndex: ign, dstQueueFamilyIndex: ign, image: VkImage(image),
                                          subresourceRange: range(.color))
        $0.vkCmdPipelineBarrier2(commandBuffer: cb, pDependencyInfo: VkDependencyInfo(imageMemoryBarrierCount: 1,
                                                                                       pImageMemoryBarriers: [toSrc]))
        let region = VkBufferImageCopy(bufferOffset: 0,
                                       imageSubresource: VkImageSubresourceLayers(aspectMask: .color, mipLevel: 0,
                                                                                  baseArrayLayer: 0, layerCount: 1),
                                       imageExtent: VkExtent3D(width: width, height: height, depth: 1))
        $0.vkCmdCopyImageToBuffer(commandBuffer: cb, srcImage: VkImage(image), srcImageLayout: .transferSrcOptimal,
                                  dstBuffer: VkBuffer(buffer), regionCount: 1, pRegions: [region])
        $0.vkCmdPipelineBarrier2(commandBuffer: cb, pDependencyInfo: VkDependencyInfo(
            memoryBarrierCount: 1, pMemoryBarriers: [VkMemoryBarrier2(srcStageMask: .copy, srcAccessMask: .transferWrite,
                                                                      dstStageMask: .host, dstAccessMask: .hostRead)]))
        $0.vkEndCommandBuffer(commandBuffer: cb)
    }
}

func vkPresenterScriptTests(_ t: Tests) {
    t.section("present: window presenter")
    let host = VenusFakeHost()
    guard let inst = vkTestInstance(t, host), let dev = vkTestDevice(t, host, inst) else { return }
    // Pool 6; frame 0: command buffer 7, fence 8; frame 1: 9, 10; then the
    // sized resources of frame 0 from 11, frame 1 from 19.
    host.expect({ $0.vkCreateCommandPool(commandFlags: .generateReply, device: VkDevice(4), pCreateInfo: VkCommandPoolCreateInfo(
        flags: .resetCommandBuffer, queueFamilyIndex: 0), pCommandPool: VkCommandPool(6)) },
                reply: { $0.vkCreateCommandPoolReply(VkCreateCommandPoolReply(result: .success, pCommandPool: VkCommandPool(6))) })
    for (cb, fence) in [(UInt64(7), UInt64(8)), (9, 10)] {
        host.expect({ $0.vkAllocateCommandBuffers(device: VkDevice(4), pAllocateInfo: VkCommandBufferAllocateInfo(
            commandPool: VkCommandPool(6), level: .primary, commandBufferCount: 1), pCommandBuffers: [VkCommandBuffer(cb)]) })
        host.expect({ $0.vkCreateFence(device: VkDevice(4), pCreateInfo: VkFenceCreateInfo(), pFence: VkFence(fence)) })
    }
    vkTestScriptPresentFrame(host, base: 11, width: 4, height: 2)
    vkTestScriptPresentFrame(host, base: 19, width: 4, height: 2)
    func submit(_ cb: UInt64, _ fence: UInt64) {
        let s = VkSubmitInfo2(commandBufferInfoCount: 1, pCommandBufferInfos: [VkCommandBufferSubmitInfo(commandBuffer: VkCommandBuffer(cb))])
        host.expect({ $0.vkQueueSubmit2(queue: VkQueue(5), submitCount: 1, pSubmits: [s], fence: VkFence(fence)) })
    }
    // Frame 0, frame 1, then frame 0 again (its fence reset first).
    host.expectRaw(vkTestPresentStream(cb: VkCommandBuffer(7), image: 11, depth: 14, buffer: 17, width: 4, height: 2), reply: nil)
    submit(7, 8)
    host.expectRaw(vkTestPresentStream(cb: VkCommandBuffer(9), image: 19, depth: 22, buffer: 25, width: 4, height: 2), reply: nil)
    submit(9, 10)
    host.expectRaw(vkTestPresentStream(cb: VkCommandBuffer(7), image: 11, depth: 14, buffer: 17, width: 4, height: 2), reply: nil)
    host.expect({ $0.vkResetFences(device: VkDevice(4), fenceCount: 1, pFences: [VkFence(8)]) })
    submit(7, 8)
    // Resize to 3x1: frame 0 is in flight (waited, dropped); everything
    // sized goes and comes back with new ids (27, 35).
    vkTestScriptPresentFrameDestroy(host, base: 11)
    vkTestScriptPresentFrameDestroy(host, base: 19)
    vkTestScriptPresentFrame(host, base: 27, width: 3, height: 1)
    vkTestScriptPresentFrame(host, base: 35, width: 3, height: 1)
    host.expectRaw(vkTestPresentStream(cb: VkCommandBuffer(7), image: 27, depth: 30, buffer: 33, width: 3, height: 1), reply: nil)
    host.expect({ $0.vkResetFences(device: VkDevice(4), fenceCount: 1, pFences: [VkFence(8)]) })
    submit(7, 8)
    // Destroy: sized resources, then command buffers and fences, the pool.
    vkTestScriptPresentFrameDestroy(host, base: 27)
    vkTestScriptPresentFrameDestroy(host, base: 35)
    for (cb, fence) in [(UInt64(7), UInt64(8)), (9, 10)] {
        host.expect({ $0.vkFreeCommandBuffers(device: VkDevice(4), commandPool: VkCommandPool(6), commandBufferCount: 1,
                                              pCommandBuffers: [VkCommandBuffer(cb)]) })
        host.expect({ $0.vkDestroyFence(device: VkDevice(4), fence: VkFence(fence)) })
    }
    host.expect({ $0.vkDestroyCommandPool(device: VkDevice(4), commandPool: VkCommandPool(6)) })

    let baseBlobs = host.openBlobs
    do throws(VKError) {
        t.equal(vkErr { () throws(VKError) in try VKWindowPresenter(device: dev, width: 0, height: 2) },
                .invalidUsage("presenter size 0x2"), "size 0 refused")
        var bad = VKPresenterConfig()
        bad.frameCount = 5
        t.equal(vkErr { () throws(VKError) in try VKWindowPresenter(device: dev, width: 4, height: 2, config: bad) },
                .invalidUsage("frameCount 1...4"), "too many frames refused")
        let p = try VKWindowPresenter(device: dev, width: 4, height: 2,
                                      config: VKPresenterConfig(format: .b8g8r8a8Unorm, depthFormat: .d32Sfloat))
        t.equal(p.frames.count, 2, "two frames")
        t.check(!p.rgba && p.format == .b8g8r8a8Unorm, "B8G8R8A8: the window's byte order, no swizzle")
        t.equal(host.openBlobs, baseBlobs + 2, "one mapped blob per readback buffer")
        t.check(p.frames[0].view != nil && p.frames[0].depthView != nil && p.frames[0].storage == nil,
                "frame: color view, depth view, no storage buffer")

        guard let f0 = try p.acquire() else { t.check(false, "acquire frame 0"); return }
        t.equal(f0.index, 0, "frame 0 first")
        t.equal(f0.state, .recording, "acquired: recording")
        t.equal(vkErr { () throws(VKError) in try p.acquire() }, .invalidUsage("a frame is already acquired"), "one at a time")
        t.equal(vkErr { () throws(VKError) in try p.resize(width: 8, height: 8) }, .invalidUsage("resize with a frame acquired"),
                "no resize while acquired")
        p.abandon(f0)
        t.equal(f0.state, .free, "abandon frees it without host traffic")
        guard let a = try p.acquire() else { t.check(false, "acquire again"); return }
        t.check(a === f0, "the same frame again")
        try p.present(f0)
        t.equal(vkErr { () throws(VKError) in try p.present(f0) }, .invalidUsage("present of a frame that isn't acquired"),
                "present twice")
        guard let f1 = try p.acquire() else { t.check(false, "acquire frame 1"); return }
        t.equal(f1.index, 1, "then frame 1")
        try p.present(f1)
        t.equal(p.inFlight, 2, "both in flight")
        t.check(try p.acquire() == nil, "acquire: nil while every frame is on the GPU")
        t.check(!p.canAcquire, "canAcquire false")
        // The host wrote both readback buffers.
        let px0 = try f0.readback!.map(), px1 = try f1.readback!.map()
        for i in 0..<8 {
            px0.storeBytes(of: 0xFF00_0000 | UInt32(i), toByteOffset: i * 4, as: UInt32.self)
            px1.storeBytes(of: 0xFF10_0000 | UInt32(i), toByteOffset: i * 4, as: UInt32.self)
        }
        var got: [(UInt64, [UInt32])] = []
        let n = try p.collect { img in
            var dst = [UInt32](repeating: 0, count: img.width * img.height)
            dst.withUnsafeMutableBufferPointer { d in
                vkCopyPixels(img.pixels, srcRowBytes: img.rowBytes, rgba: img.rgba, width: img.width, height: img.height,
                             to: d.baseAddress!, dstStride: img.width)
            }
            t.check(img.width == 4 && img.height == 2 && img.rowBytes == 16, "delivered 4x2, 16-byte rows")
            got.append((img.serial, dst))
        }
        t.equal(n, 2, "collect delivers both")
        t.equal(got.map { $0.0 }, [1, 2], "oldest first")
        t.equal(got.first?.1 ?? [], (0..<8).map { UInt32($0) }, "frame 0's pixels, alpha cleared")
        t.equal(got.last?.1 ?? [], (0..<8).map { 0x10_0000 | UInt32($0) }, "frame 1's pixels")
        t.equal(p.inFlight, 0, "none in flight")
        t.equal(try p.collect { _ in }, 0, "nothing more")
        t.check(host.deadFences.isEmpty && dev.queue.fencedSubmits == 2, "each frame got a kernel fence on the queue's ring")

        // Frame 0 again (round robin), then a resize while it is in flight.
        guard let f2 = try p.acquire() else { t.check(false, "acquire frame 0 again"); return }
        t.check(f2 === f0, "round robin back to frame 0")
        try p.present(f2)
        try p.resize(width: 3, height: 1)
        t.check(p.width == 3 && p.height == 1 && p.generation == 1, "new size, generation 1")
        t.equal(p.dropped, 1, "the frame in flight was dropped")
        t.equal(try p.collect { _ in t.check(false, "nothing delivered after a resize") }, 0, "no stale frame")
        t.equal(host.openBlobs, baseBlobs + 2, "still one blob per readback buffer")
        try p.resize(width: 3, height: 1)   // same size: nothing happens
        guard let f3 = try p.acquire() else { t.check(false, "acquire after resize"); return }
        t.check(f3.index == 0 && f3.width == 3, "frame 0 at the new size")
        try p.present(f3)
        t.equal(p.submitted, 4, "4 submitted")
        p.destroy()
        t.equal(host.openBlobs, baseBlobs, "destroy closed the readback blobs")
        t.equal(vkErr { () throws(VKError) in try p.acquire() }, .invalidUsage("presenter destroyed"), "acquire after destroy")
        p.destroy()
    } catch {
        t.check(false, "presenter", "\(error) host: \(host.fatalWhy)")
    }
    vkTestTeardown(t, host, inst, dev, "presenter")
}
