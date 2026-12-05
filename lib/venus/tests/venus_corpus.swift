// One encoded call per allowlisted command, with non-trivial arguments.
//
// lib/venus/fixtures/commands.txt holds these bytes; they were checked by
// feeding them to virglrenderer 1.2.0's own decoder (vn_dispatch_command):
// every command decoded with no CS error and consumed exactly its bytes.
// The cases also listed in fixtures/mesa_goldens.txt use the same inputs
// as the Mesa 25.1 encoder program that produced those goldens, so they
// must match byte for byte. fixtures/renderer_replies.txt has the replies
// virglrenderer encoded for them (see venus_tests.swift).

struct VenusCase {
    let name: String
    let command: [UInt8]
    /// Decode the reply, check the decoder reached the end, re-encode it.
    let reply: ([UInt8]) -> (bytes: [UInt8]?, error: VenusError?)
}

final class VenusCorpus {
    var cases: [VenusCase] = []

    func add<R>(_ name: String, _ encode: (inout VenusEncoder) -> Void,
                _ decode: @escaping (inout VenusDecoder) throws(VenusError) -> R,
                _ reencode: @escaping (inout VenusEncoder, R) -> Void) {
        var e = VenusEncoder()
        encode(&e)
        let bytes: [UInt8]
        do throws(VenusError) { bytes = try e.finish() } catch { bytes = [] }
        cases.append(VenusCase(name: name, command: bytes, reply: { (input: [UInt8]) -> (bytes: [UInt8]?, error: VenusError?) in
            var d = VenusDecoder(input)
            do throws(VenusError) {
                let r = try decode(&d)
                if !d.atEnd { return (nil, .countMismatch) }
                var o = VenusEncoder()
                reencode(&o, r)
                return (o.bytes, nil)
            } catch {
                return (nil, error)
            }
        }))
    }

    func find(_ name: String) -> VenusCase? {
        for c in cases where c.name == name { return c }
        return nil
    }
}

let vtInstance = VkInstance(0x10)
let vtPhys = VkPhysicalDevice(0x11)
let vtDevice = VkDevice(0x13)
let vtMemory = VkDeviceMemory(0x14)
let vtCmd = VkCommandBuffer(0x15)
let vtCmd2 = VkCommandBuffer(0x16)
let vtModule = VkShaderModule(0x20)
let vtModule2 = VkShaderModule(0x21)
let vtLayout = VkPipelineLayout(0x22)
let vtPipeline = VkPipeline(0x23)
let vtBuffer = VkBuffer(0x30)
let vtBuffer2 = VkBuffer(0x35)
let vtSampler = VkSampler(0x31)
let vtView = VkImageView(0x32)
let vtSet = VkDescriptorSet(0x33)
let vtImage = VkImage(0x42)
let vtImage2 = VkImage(0x43)
let vtSemaphore = VkSemaphore(0x50)
let vtQueue = VkQueue(0x51)
let vtFence = VkFence(0x52)
let vtSetLayout = VkDescriptorSetLayout(0x60)
let vtPool = VkDescriptorPool(0x61)
let vtCmdPool = VkCommandPool(0x70)

let vtColorRange = VkImageSubresourceRange(aspectMask: .color, baseMipLevel: 0, levelCount: 1, baseArrayLayer: 0, layerCount: 1)
let vtColorLayers = VkImageSubresourceLayers(aspectMask: .color, mipLevel: 0, baseArrayLayer: 0, layerCount: 1)

func venusLE32(_ words: [UInt32]) -> [UInt8] {
    var b: [UInt8] = []
    for w in words { for i in 0..<4 { b.append(UInt8(truncatingIfNeeded: w >> (8 * UInt32(i)))) } }
    return b
}

func venusTestCorpus() -> VenusCorpus {
    let c = VenusCorpus()
    venusCorpusTransport(c)
    venusCorpusInstance(c)
    venusCorpusDevice(c)
    venusCorpusSync(c)
    venusCorpusMemory(c)
    venusCorpusPipelines(c)
    venusCorpusCommandBuffers(c)
    venusCorpusCommands(c)
    return c
}

func venusCorpusTransport(_ c: VenusCorpus) {
    let r: VkCommandFlagsEXT = .generateReply
    // --- transport ---------------------------------------------------------
    let ring = VkRingCreateInfoMESA(
        pNext: [.ringMonitorInfoMESA(VkRingMonitorInfoMESA(maxReportingPeriodMicroseconds: 3000))],
        resourceId: 7, offset: 0, size: 8192, idleTimeout: 5_000_000, headOffset: 0, tailOffset: 64,
        statusOffset: 128, bufferOffset: 192, bufferSize: 4096, extraOffset: 4288, extraSize: 64)
    c.add("vkCreateRingMESA", { $0.vkCreateRingMESA(ring: 1, pCreateInfo: ring) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateRingMESAReply() }, { e, _ in e.vkCreateRingMESAReply() })
    c.add("vkDestroyRingMESA", { $0.vkDestroyRingMESA(commandFlags: r, ring: 1) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyRingMESAReply() }, { e, _ in e.vkDestroyRingMESAReply() })
    let stream = VkCommandStreamDescriptionMESA(resourceId: 3, offset: 128, size: 4096)
    c.add("vkSetReplyCommandStreamMESA", { $0.vkSetReplyCommandStreamMESA(pStream: stream) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkSetReplyCommandStreamMESAReply() }, { e, _ in e.vkSetReplyCommandStreamMESAReply() })
    c.add("vkSeekReplyCommandStreamMESA", { $0.vkSeekReplyCommandStreamMESA(position: 256) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkSeekReplyCommandStreamMESAReply() }, { e, _ in e.vkSeekReplyCommandStreamMESAReply() })
    c.add("vkNotifyRingMESA", { $0.vkNotifyRingMESA(ring: 1, seqno: 42, flags: []) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkNotifyRingMESAReply() }, { e, _ in e.vkNotifyRingMESAReply() })
    c.add("vkWriteRingExtraMESA", { $0.vkWriteRingExtraMESA(ring: 1, offset: 8, value: 0xdead_beef) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkWriteRingExtraMESAReply() }, { e, _ in e.vkWriteRingExtraMESAReply() })
    c.add("vkExecuteCommandStreamsMESA", {
        $0.vkExecuteCommandStreamsMESA(streamCount: 1, pStreams: [stream], pReplyPositions: [64],
                                       dependencyCount: 0, flags: [])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkExecuteCommandStreamsMESAReply() }, { e, _ in e.vkExecuteCommandStreamsMESAReply() })
    c.add("vkSubmitVirtqueueSeqnoMESA", { $0.vkSubmitVirtqueueSeqnoMESA(commandFlags: r, ring: 1, seqno: 7) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkSubmitVirtqueueSeqnoMESAReply() }, { e, _ in e.vkSubmitVirtqueueSeqnoMESAReply() })
    c.add("vkWaitVirtqueueSeqnoMESA", { $0.vkWaitVirtqueueSeqnoMESA(commandFlags: r, seqno: 7) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkWaitVirtqueueSeqnoMESAReply() }, { e, _ in e.vkWaitVirtqueueSeqnoMESAReply() })
    c.add("vkWaitRingSeqnoMESA", { $0.vkWaitRingSeqnoMESA(commandFlags: r, ring: 1, seqno: 7) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkWaitRingSeqnoMESAReply() }, { e, _ in e.vkWaitRingSeqnoMESAReply() })
    c.add("vkGetMemoryResourcePropertiesMESA", {
        $0.vkGetMemoryResourcePropertiesMESA(commandFlags: r, device: vtDevice, resourceId: 9,
            pMemoryResourceProperties: VkMemoryResourcePropertiesMESA(
                pNext: [.memoryResourceAllocationSizePropertiesMESA(VkMemoryResourceAllocationSizePropertiesMESA())]))
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetMemoryResourcePropertiesMESAReply() }, { $0.vkGetMemoryResourcePropertiesMESAReply($1) })
    c.add("vkResetFenceResourceMESA", { $0.vkResetFenceResourceMESA(commandFlags: r, device: vtDevice, fence: vtFence) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkResetFenceResourceMESAReply() }, { e, _ in e.vkResetFenceResourceMESAReply() })
    c.add("vkWaitSemaphoreResourceMESA", {
        $0.vkWaitSemaphoreResourceMESA(commandFlags: r, device: vtDevice, semaphore: vtSemaphore)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkWaitSemaphoreResourceMESAReply() }, { e, _ in e.vkWaitSemaphoreResourceMESAReply() })
    c.add("vkImportSemaphoreResourceMESA", {
        $0.vkImportSemaphoreResourceMESA(commandFlags: r, device: vtDevice,
            pImportSemaphoreResourceInfo: VkImportSemaphoreResourceInfoMESA(semaphore: vtSemaphore, resourceId: 11))
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkImportSemaphoreResourceMESAReply() }, { e, _ in e.vkImportSemaphoreResourceMESAReply() })

}

func venusCorpusInstance(_ c: VenusCorpus) {
    let r: VkCommandFlagsEXT = .generateReply
    // --- instance ----------------------------------------------------------
    c.add("vkEnumerateInstanceVersion", { $0.vkEnumerateInstanceVersion(commandFlags: r) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkEnumerateInstanceVersionReply() }, { $0.vkEnumerateInstanceVersionReply($1) })
    c.add("vkEnumerateInstanceExtensionProperties", {
        $0.vkEnumerateInstanceExtensionProperties(commandFlags: r, pPropertyCount: 2,
            pProperties: [VkExtensionProperties(), VkExtensionProperties()])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkEnumerateInstanceExtensionPropertiesReply() }, { $0.vkEnumerateInstanceExtensionPropertiesReply($1) })
    let app = VkApplicationInfo(pApplicationName: "vkinfo", applicationVersion: 1, pEngineName: "Wiffer",
                                engineVersion: 2, apiVersion: 0x40_3000)
    let ici = VkInstanceCreateInfo(pApplicationInfo: app, enabledExtensionCount: 2,
                                   ppEnabledExtensionNames: ["VK_EXT_command_serialization", "VK_MESA_venus_protocol"])
    c.add("vkCreateInstance", { $0.vkCreateInstance(commandFlags: r, pCreateInfo: ici, pInstance: vtInstance) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateInstanceReply() }, { $0.vkCreateInstanceReply($1) })
    c.add("vkDestroyInstance", { $0.vkDestroyInstance(commandFlags: r, instance: vtInstance) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyInstanceReply() }, { e, _ in e.vkDestroyInstanceReply() })
    c.add("vkEnumeratePhysicalDevices", {
        $0.vkEnumeratePhysicalDevices(commandFlags: r, instance: vtInstance, pPhysicalDeviceCount: 2,
                                      pPhysicalDevices: [vtPhys, VkPhysicalDevice(0x12)])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkEnumeratePhysicalDevicesReply() }, { $0.vkEnumeratePhysicalDevicesReply($1) })
    c.add("vkEnumeratePhysicalDevices.query", {
        $0.vkEnumeratePhysicalDevices(commandFlags: r, instance: vtInstance, pPhysicalDeviceCount: 0)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkEnumeratePhysicalDevicesReply() }, { $0.vkEnumeratePhysicalDevicesReply($1) })
    c.add("vkEnumerateDeviceExtensionProperties", {
        $0.vkEnumerateDeviceExtensionProperties(commandFlags: r, physicalDevice: vtPhys, pPropertyCount: 1,
                                                pProperties: [VkExtensionProperties()])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkEnumerateDeviceExtensionPropertiesReply() }, { $0.vkEnumerateDeviceExtensionPropertiesReply($1) })
    c.add("vkGetPhysicalDeviceProperties", { $0.vkGetPhysicalDeviceProperties(commandFlags: r, physicalDevice: vtPhys) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDevicePropertiesReply() }, { $0.vkGetPhysicalDevicePropertiesReply($1) })
    let props2 = VkPhysicalDeviceProperties2(pNext: [
        .physicalDeviceVulkan11Properties(VkPhysicalDeviceVulkan11Properties()),
        .physicalDeviceVulkan12Properties(VkPhysicalDeviceVulkan12Properties()),
        .physicalDeviceDriverProperties(VkPhysicalDeviceDriverProperties()),
    ])
    c.add("vkGetPhysicalDeviceProperties2", {
        $0.vkGetPhysicalDeviceProperties2(commandFlags: r, physicalDevice: vtPhys, pProperties: props2)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceProperties2Reply() }, { $0.vkGetPhysicalDeviceProperties2Reply($1) })
    c.add("vkGetPhysicalDeviceFeatures", { $0.vkGetPhysicalDeviceFeatures(commandFlags: r, physicalDevice: vtPhys) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceFeaturesReply() }, { $0.vkGetPhysicalDeviceFeaturesReply($1) })
    let feats2 = VkPhysicalDeviceFeatures2(pNext: [
        .physicalDeviceVulkan11Features(VkPhysicalDeviceVulkan11Features()),
        .physicalDeviceVulkan12Features(VkPhysicalDeviceVulkan12Features()),
        .physicalDeviceVulkan13Features(VkPhysicalDeviceVulkan13Features()),
        .physicalDeviceTimelineSemaphoreFeatures(VkPhysicalDeviceTimelineSemaphoreFeatures()),
        .physicalDeviceSynchronization2Features(VkPhysicalDeviceSynchronization2Features()),
        .physicalDeviceDynamicRenderingFeatures(VkPhysicalDeviceDynamicRenderingFeatures()),
    ])
    c.add("vkGetPhysicalDeviceFeatures2", {
        $0.vkGetPhysicalDeviceFeatures2(commandFlags: r, physicalDevice: vtPhys, pFeatures: feats2)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceFeatures2Reply() }, { $0.vkGetPhysicalDeviceFeatures2Reply($1) })
    c.add("vkGetPhysicalDeviceMemoryProperties", {
        $0.vkGetPhysicalDeviceMemoryProperties(commandFlags: r, physicalDevice: vtPhys)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceMemoryPropertiesReply() }, { $0.vkGetPhysicalDeviceMemoryPropertiesReply($1) })
    c.add("vkGetPhysicalDeviceMemoryProperties2", {
        $0.vkGetPhysicalDeviceMemoryProperties2(commandFlags: r, physicalDevice: vtPhys)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceMemoryProperties2Reply() }, { $0.vkGetPhysicalDeviceMemoryProperties2Reply($1) })
    c.add("vkGetPhysicalDeviceQueueFamilyProperties", {
        $0.vkGetPhysicalDeviceQueueFamilyProperties(commandFlags: r, physicalDevice: vtPhys, pQueueFamilyPropertyCount: 1,
                                                    pQueueFamilyProperties: [VkQueueFamilyProperties()])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceQueueFamilyPropertiesReply() }, { $0.vkGetPhysicalDeviceQueueFamilyPropertiesReply($1) })
    c.add("vkGetPhysicalDeviceQueueFamilyProperties2", {
        $0.vkGetPhysicalDeviceQueueFamilyProperties2(commandFlags: r, physicalDevice: vtPhys, pQueueFamilyPropertyCount: 2,
            pQueueFamilyProperties: [VkQueueFamilyProperties2(), VkQueueFamilyProperties2()])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceQueueFamilyProperties2Reply() }, { $0.vkGetPhysicalDeviceQueueFamilyProperties2Reply($1) })
    c.add("vkGetPhysicalDeviceFormatProperties", {
        $0.vkGetPhysicalDeviceFormatProperties(commandFlags: r, physicalDevice: vtPhys, format: .r8g8b8a8Unorm)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceFormatPropertiesReply() }, { $0.vkGetPhysicalDeviceFormatPropertiesReply($1) })
    c.add("vkGetPhysicalDeviceFormatProperties2", {
        $0.vkGetPhysicalDeviceFormatProperties2(commandFlags: r, physicalDevice: vtPhys, format: .r8g8b8a8Unorm,
            pFormatProperties: VkFormatProperties2(pNext: [.formatProperties3(VkFormatProperties3())]))
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceFormatProperties2Reply() }, { $0.vkGetPhysicalDeviceFormatProperties2Reply($1) })
    c.add("vkGetPhysicalDeviceImageFormatProperties", {
        $0.vkGetPhysicalDeviceImageFormatProperties(commandFlags: r, physicalDevice: vtPhys, format: .r8g8b8a8Unorm,
            type: .e2D, tiling: .optimal, usage: [.transferSrc, .transferDst], flags: [])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetPhysicalDeviceImageFormatPropertiesReply() }, { $0.vkGetPhysicalDeviceImageFormatPropertiesReply($1) })

}

func venusCorpusDevice(_ c: VenusCorpus) {
    let r: VkCommandFlagsEXT = .generateReply
    // --- device and queues -------------------------------------------------
    let dci = VkDeviceCreateInfo(
        pNext: [
            .physicalDeviceFeatures2(VkPhysicalDeviceFeatures2(features: VkPhysicalDeviceFeatures(shaderInt64: true))),
            .physicalDeviceVulkan12Features(VkPhysicalDeviceVulkan12Features(timelineSemaphore: true)),
            .physicalDeviceVulkan13Features(VkPhysicalDeviceVulkan13Features(synchronization2: true, dynamicRendering: true)),
        ],
        queueCreateInfoCount: 1,
        pQueueCreateInfos: [VkDeviceQueueCreateInfo(queueFamilyIndex: 0, queueCount: 1, pQueuePriorities: [1.0])],
        enabledExtensionCount: 1, ppEnabledExtensionNames: ["VK_KHR_external_memory_fd"])
    c.add("vkCreateDevice", { $0.vkCreateDevice(commandFlags: r, physicalDevice: vtPhys, pCreateInfo: dci, pDevice: vtDevice) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateDeviceReply() }, { $0.vkCreateDeviceReply($1) })
    c.add("vkDestroyDevice", { $0.vkDestroyDevice(commandFlags: r, device: vtDevice) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyDeviceReply() }, { e, _ in e.vkDestroyDeviceReply() })
    c.add("vkGetDeviceQueue", {
        $0.vkGetDeviceQueue(commandFlags: r, device: vtDevice, queueFamilyIndex: 0, queueIndex: 0, pQueue: vtQueue)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetDeviceQueueReply() }, { $0.vkGetDeviceQueueReply($1) })
    c.add("vkGetDeviceQueue2", {
        $0.vkGetDeviceQueue2(commandFlags: r, device: vtDevice,
            pQueueInfo: VkDeviceQueueInfo2(pNext: [.deviceQueueTimelineInfoMESA(VkDeviceQueueTimelineInfoMESA(ringIdx: 1))],
                                           queueFamilyIndex: 0, queueIndex: 0),
            pQueue: vtQueue)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetDeviceQueue2Reply() }, { $0.vkGetDeviceQueue2Reply($1) })
    let submit = VkSubmitInfo(
        pNext: [.timelineSemaphoreSubmitInfo(VkTimelineSemaphoreSubmitInfo(
            waitSemaphoreValueCount: 1, pWaitSemaphoreValues: [5], signalSemaphoreValueCount: 1, pSignalSemaphoreValues: [6]))],
        waitSemaphoreCount: 1, pWaitSemaphores: [vtSemaphore], pWaitDstStageMask: [.allCommands],
        commandBufferCount: 1, pCommandBuffers: [vtCmd], signalSemaphoreCount: 1, pSignalSemaphores: [vtSemaphore])
    c.add("vkQueueSubmit", { $0.vkQueueSubmit(commandFlags: r, queue: vtQueue, submitCount: 1, pSubmits: [submit], fence: vtFence) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkQueueSubmitReply() }, { $0.vkQueueSubmitReply($1) })
    let submit2 = VkSubmitInfo2(
        waitSemaphoreInfoCount: 1,
        pWaitSemaphoreInfos: [VkSemaphoreSubmitInfo(semaphore: vtSemaphore, value: 5, stageMask: .allCommands)],
        commandBufferInfoCount: 1, pCommandBufferInfos: [VkCommandBufferSubmitInfo(commandBuffer: vtCmd)],
        signalSemaphoreInfoCount: 1,
        pSignalSemaphoreInfos: [VkSemaphoreSubmitInfo(semaphore: vtSemaphore, value: 6, stageMask: .allCommands)])
    c.add("vkQueueSubmit2", { $0.vkQueueSubmit2(queue: vtQueue, submitCount: 1, pSubmits: [submit2], fence: vtFence) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkQueueSubmit2Reply() }, { $0.vkQueueSubmit2Reply($1) })
    c.add("vkQueueWaitIdle", { $0.vkQueueWaitIdle(commandFlags: r, queue: vtQueue) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkQueueWaitIdleReply() }, { $0.vkQueueWaitIdleReply($1) })
    c.add("vkDeviceWaitIdle", { $0.vkDeviceWaitIdle(commandFlags: r, device: vtDevice) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDeviceWaitIdleReply() }, { $0.vkDeviceWaitIdleReply($1) })

}

func venusCorpusSync(_ c: VenusCorpus) {
    let r: VkCommandFlagsEXT = .generateReply
    // --- synchronization -----------------------------------------------------
    c.add("vkCreateFence", {
        $0.vkCreateFence(commandFlags: r, device: vtDevice,
            pCreateInfo: VkFenceCreateInfo(pNext: [.exportFenceCreateInfo(VkExportFenceCreateInfo(handleTypes: .syncFd))],
                                           flags: .signaled),
            pFence: vtFence)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateFenceReply() }, { $0.vkCreateFenceReply($1) })
    c.add("vkDestroyFence", { $0.vkDestroyFence(commandFlags: r, device: vtDevice, fence: vtFence) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyFenceReply() }, { e, _ in e.vkDestroyFenceReply() })
    c.add("vkResetFences", { $0.vkResetFences(commandFlags: r, device: vtDevice, fenceCount: 1, pFences: [vtFence]) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkResetFencesReply() }, { $0.vkResetFencesReply($1) })
    c.add("vkGetFenceStatus", { $0.vkGetFenceStatus(commandFlags: r, device: vtDevice, fence: vtFence) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetFenceStatusReply() }, { $0.vkGetFenceStatusReply($1) })
    c.add("vkWaitForFences", {
        $0.vkWaitForFences(commandFlags: r, device: vtDevice, fenceCount: 1, pFences: [vtFence], waitAll: true,
                           timeout: 1_000_000)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkWaitForFencesReply() }, { $0.vkWaitForFencesReply($1) })
    c.add("vkCreateSemaphore", {
        $0.vkCreateSemaphore(commandFlags: r, device: vtDevice,
            pCreateInfo: VkSemaphoreCreateInfo(pNext: [.semaphoreTypeCreateInfo(
                VkSemaphoreTypeCreateInfo(semaphoreType: .timeline, initialValue: 3))]),
            pSemaphore: vtSemaphore)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateSemaphoreReply() }, { $0.vkCreateSemaphoreReply($1) })
    c.add("vkDestroySemaphore", { $0.vkDestroySemaphore(commandFlags: r, device: vtDevice, semaphore: vtSemaphore) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroySemaphoreReply() }, { e, _ in e.vkDestroySemaphoreReply() })
    c.add("vkSignalSemaphore", {
        $0.vkSignalSemaphore(commandFlags: r, device: vtDevice, pSignalInfo: VkSemaphoreSignalInfo(semaphore: vtSemaphore, value: 7))
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkSignalSemaphoreReply() }, { $0.vkSignalSemaphoreReply($1) })
    c.add("vkWaitSemaphores", {
        $0.vkWaitSemaphores(commandFlags: r, device: vtDevice,
            pWaitInfo: VkSemaphoreWaitInfo(semaphoreCount: 1, pSemaphores: [vtSemaphore], pValues: [7]), timeout: 5000)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkWaitSemaphoresReply() }, { $0.vkWaitSemaphoresReply($1) })
    c.add("vkGetSemaphoreCounterValue", {
        $0.vkGetSemaphoreCounterValue(commandFlags: r, device: vtDevice, semaphore: vtSemaphore)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetSemaphoreCounterValueReply() }, { $0.vkGetSemaphoreCounterValueReply($1) })

}

func venusCorpusMemory(_ c: VenusCorpus) {
    let r: VkCommandFlagsEXT = .generateReply
    // --- memory, buffers, images ---------------------------------------------
    let mai = VkMemoryAllocateInfo(
        pNext: [.importMemoryResourceInfoMESA(VkImportMemoryResourceInfoMESA(resourceId: 9)),
                .memoryAllocateFlagsInfo(VkMemoryAllocateFlagsInfo(flags: .deviceAddress, deviceMask: 0))],
        allocationSize: 65536, memoryTypeIndex: 2)
    c.add("vkAllocateMemory", { $0.vkAllocateMemory(commandFlags: r, device: vtDevice, pAllocateInfo: mai, pMemory: vtMemory) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkAllocateMemoryReply() }, { $0.vkAllocateMemoryReply($1) })
    c.add("vkFreeMemory", { $0.vkFreeMemory(commandFlags: r, device: vtDevice, memory: vtMemory) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkFreeMemoryReply() }, { e, _ in e.vkFreeMemoryReply() })
    c.add("vkCreateBuffer", {
        $0.vkCreateBuffer(commandFlags: r, device: vtDevice,
            pCreateInfo: VkBufferCreateInfo(
                pNext: [.externalMemoryBufferCreateInfo(VkExternalMemoryBufferCreateInfo(handleTypes: .dmaBufEXT))],
                size: 4096, usage: [.storageBuffer, .transferSrc], sharingMode: .exclusive),
            pBuffer: vtBuffer)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateBufferReply() }, { $0.vkCreateBufferReply($1) })
    c.add("vkDestroyBuffer", { $0.vkDestroyBuffer(commandFlags: r, device: vtDevice, buffer: vtBuffer) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyBufferReply() }, { e, _ in e.vkDestroyBufferReply() })
    c.add("vkBindBufferMemory", {
        $0.vkBindBufferMemory(commandFlags: r, device: vtDevice, buffer: vtBuffer, memory: vtMemory, memoryOffset: 0)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkBindBufferMemoryReply() }, { $0.vkBindBufferMemoryReply($1) })
    c.add("vkBindBufferMemory2", {
        $0.vkBindBufferMemory2(commandFlags: r, device: vtDevice, bindInfoCount: 1,
            pBindInfos: [VkBindBufferMemoryInfo(buffer: vtBuffer, memory: vtMemory, memoryOffset: 256)])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkBindBufferMemory2Reply() }, { $0.vkBindBufferMemory2Reply($1) })
    c.add("vkGetBufferMemoryRequirements", {
        $0.vkGetBufferMemoryRequirements(commandFlags: r, device: vtDevice, buffer: vtBuffer)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetBufferMemoryRequirementsReply() }, { $0.vkGetBufferMemoryRequirementsReply($1) })
    c.add("vkGetBufferMemoryRequirements2", {
        $0.vkGetBufferMemoryRequirements2(commandFlags: r, device: vtDevice,
            pInfo: VkBufferMemoryRequirementsInfo2(buffer: vtBuffer),
            pMemoryRequirements: VkMemoryRequirements2(pNext: [.memoryDedicatedRequirements(VkMemoryDedicatedRequirements())]))
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetBufferMemoryRequirements2Reply() }, { $0.vkGetBufferMemoryRequirements2Reply($1) })
    c.add("vkCreateBufferView", {
        $0.vkCreateBufferView(commandFlags: r, device: vtDevice,
            pCreateInfo: VkBufferViewCreateInfo(buffer: vtBuffer, format: .r8g8b8a8Unorm, offset: 0, range: 256),
            pView: VkBufferView(0x34))
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateBufferViewReply() }, { $0.vkCreateBufferViewReply($1) })
    c.add("vkDestroyBufferView", { $0.vkDestroyBufferView(commandFlags: r, device: vtDevice, bufferView: VkBufferView(0x34)) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyBufferViewReply() }, { e, _ in e.vkDestroyBufferViewReply() })
    let imageInfo = VkImageCreateInfo(
        pNext: [.externalMemoryImageCreateInfo(VkExternalMemoryImageCreateInfo(handleTypes: .dmaBufEXT)),
                .imageFormatListCreateInfo(VkImageFormatListCreateInfo(viewFormatCount: 1, pViewFormats: [.r8g8b8a8Unorm]))],
        imageType: .e2D, format: .r8g8b8a8Unorm, extent: VkExtent3D(width: 64, height: 64, depth: 1),
        mipLevels: 1, arrayLayers: 1, samples: .e1, tiling: .optimal,
        usage: [.transferSrc, .transferDst, .colorAttachment], sharingMode: .exclusive, initialLayout: .undefined)
    c.add("vkCreateImage", { $0.vkCreateImage(commandFlags: r, device: vtDevice, pCreateInfo: imageInfo, pImage: vtImage) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateImageReply() }, { $0.vkCreateImageReply($1) })
    c.add("vkDestroyImage", { $0.vkDestroyImage(commandFlags: r, device: vtDevice, image: vtImage) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyImageReply() }, { e, _ in e.vkDestroyImageReply() })
    c.add("vkBindImageMemory", {
        $0.vkBindImageMemory(commandFlags: r, device: vtDevice, image: vtImage, memory: vtMemory, memoryOffset: 4096)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkBindImageMemoryReply() }, { $0.vkBindImageMemoryReply($1) })
    c.add("vkBindImageMemory2", {
        $0.vkBindImageMemory2(commandFlags: r, device: vtDevice, bindInfoCount: 1,
            pBindInfos: [VkBindImageMemoryInfo(image: vtImage, memory: vtMemory, memoryOffset: 0)])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkBindImageMemory2Reply() }, { $0.vkBindImageMemory2Reply($1) })
    c.add("vkGetImageMemoryRequirements", {
        $0.vkGetImageMemoryRequirements(commandFlags: r, device: vtDevice, image: vtImage)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetImageMemoryRequirementsReply() }, { $0.vkGetImageMemoryRequirementsReply($1) })
    c.add("vkGetImageMemoryRequirements2", {
        $0.vkGetImageMemoryRequirements2(commandFlags: r, device: vtDevice,
            pInfo: VkImageMemoryRequirementsInfo2(image: vtImage),
            pMemoryRequirements: VkMemoryRequirements2(pNext: [.memoryDedicatedRequirements(VkMemoryDedicatedRequirements())]))
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetImageMemoryRequirements2Reply() }, { $0.vkGetImageMemoryRequirements2Reply($1) })
    c.add("vkGetImageSubresourceLayout", {
        $0.vkGetImageSubresourceLayout(commandFlags: r, device: vtDevice, image: vtImage,
            pSubresource: VkImageSubresource(aspectMask: .color, mipLevel: 0, arrayLayer: 0))
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkGetImageSubresourceLayoutReply() }, { $0.vkGetImageSubresourceLayoutReply($1) })
    c.add("vkCreateImageView", {
        $0.vkCreateImageView(commandFlags: r, device: vtDevice,
            pCreateInfo: VkImageViewCreateInfo(image: vtImage, viewType: .e2D, format: .r8g8b8a8Unorm,
                components: VkComponentMapping(r: .r, g: .g, b: .b, a: .a), subresourceRange: vtColorRange),
            pView: vtView)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateImageViewReply() }, { $0.vkCreateImageViewReply($1) })
    c.add("vkDestroyImageView", { $0.vkDestroyImageView(commandFlags: r, device: vtDevice, imageView: vtView) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyImageViewReply() }, { e, _ in e.vkDestroyImageViewReply() })
    c.add("vkCreateSampler", {
        $0.vkCreateSampler(commandFlags: r, device: vtDevice,
            pCreateInfo: VkSamplerCreateInfo(magFilter: .linear, minFilter: .linear, mipmapMode: .nearest,
                addressModeU: .clampToEdge, addressModeV: .clampToEdge, addressModeW: .clampToEdge,
                maxAnisotropy: 1, maxLod: 1),
            pSampler: vtSampler)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateSamplerReply() }, { $0.vkCreateSamplerReply($1) })
    c.add("vkDestroySampler", { $0.vkDestroySampler(commandFlags: r, device: vtDevice, sampler: vtSampler) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroySamplerReply() }, { e, _ in e.vkDestroySamplerReply() })

}

func venusCorpusPipelines(_ c: VenusCorpus) {
    let r: VkCommandFlagsEXT = .generateReply
    // --- descriptors, layouts, shaders, pipelines -----------------------------
    let dsl = VkDescriptorSetLayoutCreateInfo(bindingCount: 2, pBindings: [
        VkDescriptorSetLayoutBinding(binding: 0, descriptorType: .storageBuffer, descriptorCount: 1, stageFlags: .compute),
        VkDescriptorSetLayoutBinding(binding: 1, descriptorType: .combinedImageSampler, descriptorCount: 2, stageFlags: .fragment),
    ])
    c.add("vkCreateDescriptorSetLayout", {
        $0.vkCreateDescriptorSetLayout(commandFlags: r, device: vtDevice, pCreateInfo: dsl, pSetLayout: vtSetLayout)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateDescriptorSetLayoutReply() }, { $0.vkCreateDescriptorSetLayoutReply($1) })
    c.add("vkDestroyDescriptorSetLayout", {
        $0.vkDestroyDescriptorSetLayout(commandFlags: r, device: vtDevice, descriptorSetLayout: vtSetLayout)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyDescriptorSetLayoutReply() }, { e, _ in e.vkDestroyDescriptorSetLayoutReply() })
    c.add("vkCreateDescriptorPool", {
        $0.vkCreateDescriptorPool(commandFlags: r, device: vtDevice,
            pCreateInfo: VkDescriptorPoolCreateInfo(flags: .freeDescriptorSet, maxSets: 4, poolSizeCount: 2, pPoolSizes: [
                VkDescriptorPoolSize(type: .storageBuffer, descriptorCount: 4),
                VkDescriptorPoolSize(type: .combinedImageSampler, descriptorCount: 4)]),
            pDescriptorPool: vtPool)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateDescriptorPoolReply() }, { $0.vkCreateDescriptorPoolReply($1) })
    c.add("vkDestroyDescriptorPool", { $0.vkDestroyDescriptorPool(commandFlags: r, device: vtDevice, descriptorPool: vtPool) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyDescriptorPoolReply() }, { e, _ in e.vkDestroyDescriptorPoolReply() })
    c.add("vkResetDescriptorPool", {
        $0.vkResetDescriptorPool(commandFlags: r, device: vtDevice, descriptorPool: vtPool, flags: [])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkResetDescriptorPoolReply() }, { $0.vkResetDescriptorPoolReply($1) })
    c.add("vkAllocateDescriptorSets", {
        $0.vkAllocateDescriptorSets(commandFlags: r, device: vtDevice,
            pAllocateInfo: VkDescriptorSetAllocateInfo(descriptorPool: vtPool, descriptorSetCount: 1, pSetLayouts: [vtSetLayout]),
            pDescriptorSets: [vtSet])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkAllocateDescriptorSetsReply() }, { $0.vkAllocateDescriptorSetsReply($1) })
    c.add("vkFreeDescriptorSets", {
        $0.vkFreeDescriptorSets(commandFlags: r, device: vtDevice, descriptorPool: vtPool, descriptorSetCount: 1,
                                pDescriptorSets: [vtSet])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkFreeDescriptorSetsReply() }, { $0.vkFreeDescriptorSetsReply($1) })
    let writes = [
        VkWriteDescriptorSet(dstSet: vtSet, dstBinding: 0, descriptorCount: 1, descriptorType: .storageBuffer,
            pBufferInfo: [VkDescriptorBufferInfo(buffer: vtBuffer, offset: 0, range: ~0)]),
        VkWriteDescriptorSet(dstSet: vtSet, dstBinding: 1, descriptorCount: 1, descriptorType: .combinedImageSampler,
            pImageInfo: [VkDescriptorImageInfo(sampler: vtSampler, imageView: vtView, imageLayout: .shaderReadOnlyOptimal)]),
    ]
    c.add("vkUpdateDescriptorSets", {
        $0.vkUpdateDescriptorSets(device: vtDevice, descriptorWriteCount: 2, pDescriptorWrites: writes, descriptorCopyCount: 0)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkUpdateDescriptorSetsReply() }, { e, _ in e.vkUpdateDescriptorSetsReply() })
    c.add("vkCreatePipelineLayout", {
        $0.vkCreatePipelineLayout(commandFlags: r, device: vtDevice,
            pCreateInfo: VkPipelineLayoutCreateInfo(setLayoutCount: 1, pSetLayouts: [vtSetLayout], pushConstantRangeCount: 1,
                pPushConstantRanges: [VkPushConstantRange(stageFlags: .compute, offset: 0, size: 16)]),
            pPipelineLayout: vtLayout)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreatePipelineLayoutReply() }, { $0.vkCreatePipelineLayoutReply($1) })
    c.add("vkDestroyPipelineLayout", { $0.vkDestroyPipelineLayout(commandFlags: r, device: vtDevice, pipelineLayout: vtLayout) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyPipelineLayoutReply() }, { e, _ in e.vkDestroyPipelineLayoutReply() })
    c.add("vkCreateShaderModule", {
        $0.vkCreateShaderModule(commandFlags: r, device: vtDevice,
            pCreateInfo: VkShaderModuleCreateInfo(codeSize: 20, pCode: [0x0723_0203, 0x0001_0000, 0, 1, 0]),
            pShaderModule: vtModule)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateShaderModuleReply() }, { $0.vkCreateShaderModuleReply($1) })
    c.add("vkDestroyShaderModule", { $0.vkDestroyShaderModule(commandFlags: r, device: vtDevice, shaderModule: vtModule) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyShaderModuleReply() }, { e, _ in e.vkDestroyShaderModuleReply() })
    let compute = VkComputePipelineCreateInfo(
        stage: VkPipelineShaderStageCreateInfo(stage: .compute, module: vtModule, pName: "main"),
        layout: vtLayout, basePipelineIndex: -1)
    c.add("vkCreateComputePipelines", {
        $0.vkCreateComputePipelines(commandFlags: r, device: vtDevice, pipelineCache: .null, createInfoCount: 1,
                                    pCreateInfos: [compute], pPipelines: [VkPipeline(0x24)])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateComputePipelinesReply() }, { $0.vkCreateComputePipelinesReply($1) })
    c.add("vkCreateGraphicsPipelines", {
        $0.vkCreateGraphicsPipelines(commandFlags: r, device: vtDevice, pipelineCache: .null, createInfoCount: 1,
                                     pCreateInfos: [venusTestGraphicsPipeline()], pPipelines: [vtPipeline])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateGraphicsPipelinesReply() }, { $0.vkCreateGraphicsPipelinesReply($1) })
    c.add("vkDestroyPipeline", { $0.vkDestroyPipeline(commandFlags: r, device: vtDevice, pipeline: vtPipeline) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyPipelineReply() }, { e, _ in e.vkDestroyPipelineReply() })

}

func venusCorpusCommandBuffers(_ c: VenusCorpus) {
    let r: VkCommandFlagsEXT = .generateReply
    // --- command pools and buffers -------------------------------------------
    c.add("vkCreateCommandPool", {
        $0.vkCreateCommandPool(commandFlags: r, device: vtDevice,
            pCreateInfo: VkCommandPoolCreateInfo(flags: .resetCommandBuffer, queueFamilyIndex: 0), pCommandPool: vtCmdPool)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateCommandPoolReply() }, { $0.vkCreateCommandPoolReply($1) })
    c.add("vkDestroyCommandPool", { $0.vkDestroyCommandPool(commandFlags: r, device: vtDevice, commandPool: vtCmdPool) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkDestroyCommandPoolReply() }, { e, _ in e.vkDestroyCommandPoolReply() })
    c.add("vkResetCommandPool", { $0.vkResetCommandPool(commandFlags: r, device: vtDevice, commandPool: vtCmdPool, flags: []) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkResetCommandPoolReply() }, { $0.vkResetCommandPoolReply($1) })
    c.add("vkAllocateCommandBuffers", {
        $0.vkAllocateCommandBuffers(commandFlags: r, device: vtDevice,
            pAllocateInfo: VkCommandBufferAllocateInfo(commandPool: vtCmdPool, level: .primary, commandBufferCount: 2),
            pCommandBuffers: [vtCmd, vtCmd2])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkAllocateCommandBuffersReply() }, { $0.vkAllocateCommandBuffersReply($1) })
    c.add("vkFreeCommandBuffers", {
        $0.vkFreeCommandBuffers(commandFlags: r, device: vtDevice, commandPool: vtCmdPool, commandBufferCount: 2,
                                pCommandBuffers: [vtCmd, vtCmd2])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkFreeCommandBuffersReply() }, { e, _ in e.vkFreeCommandBuffersReply() })
    c.add("vkResetCommandBuffer", { $0.vkResetCommandBuffer(commandFlags: r, commandBuffer: vtCmd, flags: []) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkResetCommandBufferReply() }, { $0.vkResetCommandBufferReply($1) })
    c.add("vkBeginCommandBuffer", {
        $0.vkBeginCommandBuffer(commandFlags: r, commandBuffer: vtCmd, pBeginInfo: VkCommandBufferBeginInfo(flags: .oneTimeSubmit))
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkBeginCommandBufferReply() }, { $0.vkBeginCommandBufferReply($1) })
    c.add("vkEndCommandBuffer", { $0.vkEndCommandBuffer(commandFlags: r, commandBuffer: vtCmd) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkEndCommandBufferReply() }, { $0.vkEndCommandBufferReply($1) })

}

func venusCorpusCommands(_ c: VenusCorpus) {
    let r: VkCommandFlagsEXT = .generateReply
    // --- recorded commands -----------------------------------------------------
    c.add("vkCmdCopyBuffer", {
        $0.vkCmdCopyBuffer(commandFlags: r, commandBuffer: vtCmd, srcBuffer: vtBuffer, dstBuffer: vtBuffer2, regionCount: 1,
                           pRegions: [VkBufferCopy(srcOffset: 0, dstOffset: 16, size: 64)])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdCopyBufferReply() }, { e, _ in e.vkCmdCopyBufferReply() })
    let extent = VkExtent3D(width: 64, height: 64, depth: 1)
    c.add("vkCmdCopyImage", {
        $0.vkCmdCopyImage(commandFlags: r, commandBuffer: vtCmd, srcImage: vtImage, srcImageLayout: .transferSrcOptimal,
            dstImage: vtImage2, dstImageLayout: .transferDstOptimal, regionCount: 1,
            pRegions: [VkImageCopy(srcSubresource: vtColorLayers, dstSubresource: vtColorLayers, extent: extent)])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdCopyImageReply() }, { e, _ in e.vkCmdCopyImageReply() })
    c.add("vkCmdBlitImage", {
        $0.vkCmdBlitImage(commandFlags: r, commandBuffer: vtCmd, srcImage: vtImage, srcImageLayout: .transferSrcOptimal,
            dstImage: vtImage2, dstImageLayout: .transferDstOptimal, regionCount: 1,
            pRegions: [VkImageBlit(srcSubresource: vtColorLayers, srcOffsets: [VkOffset3D(), VkOffset3D(x: 64, y: 64, z: 1)],
                                   dstSubresource: vtColorLayers, dstOffsets: [VkOffset3D(), VkOffset3D(x: 32, y: 32, z: 1)])],
            filter: .linear)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdBlitImageReply() }, { e, _ in e.vkCmdBlitImageReply() })
    let bic = VkBufferImageCopy(bufferOffset: 0, imageSubresource: vtColorLayers, imageExtent: extent)
    c.add("vkCmdCopyBufferToImage", {
        $0.vkCmdCopyBufferToImage(commandFlags: r, commandBuffer: vtCmd, srcBuffer: vtBuffer, dstImage: vtImage,
                                  dstImageLayout: .transferDstOptimal, regionCount: 1, pRegions: [bic])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdCopyBufferToImageReply() }, { e, _ in e.vkCmdCopyBufferToImageReply() })
    c.add("vkCmdCopyImageToBuffer", {
        $0.vkCmdCopyImageToBuffer(commandFlags: r, commandBuffer: vtCmd, srcImage: vtImage, srcImageLayout: .transferSrcOptimal,
                                  dstBuffer: vtBuffer, regionCount: 1, pRegions: [bic])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdCopyImageToBufferReply() }, { e, _ in e.vkCmdCopyImageToBufferReply() })
    c.add("vkCmdUpdateBuffer", {
        $0.vkCmdUpdateBuffer(commandFlags: r, commandBuffer: vtCmd, dstBuffer: vtBuffer, dstOffset: 0, dataSize: 8,
                             pData: [1, 2, 3, 4, 5, 6, 7, 8])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdUpdateBufferReply() }, { e, _ in e.vkCmdUpdateBufferReply() })
    c.add("vkCmdFillBuffer", {
        $0.vkCmdFillBuffer(commandFlags: r, commandBuffer: vtCmd, dstBuffer: vtBuffer, dstOffset: 0, size: 256, data: 0xabab_abab)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdFillBufferReply() }, { e, _ in e.vkCmdFillBufferReply() })
    c.add("vkCmdClearColorImage", {
        $0.vkCmdClearColorImage(commandBuffer: vtCmd, image: vtImage, imageLayout: .transferDstOptimal,
                                pColor: .float32(0, 0.5, 1, 1), rangeCount: 1, pRanges: [vtColorRange])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdClearColorImageReply() }, { e, _ in e.vkCmdClearColorImageReply() })
    c.add("vkCmdClearDepthStencilImage", {
        $0.vkCmdClearDepthStencilImage(commandFlags: r, commandBuffer: vtCmd, image: VkImage(0x44), imageLayout: .transferDstOptimal,
            pDepthStencil: VkClearDepthStencilValue(depth: 1, stencil: 0), rangeCount: 1,
            pRanges: [VkImageSubresourceRange(aspectMask: .depth, baseMipLevel: 0, levelCount: 1, baseArrayLayer: 0, layerCount: 1)])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdClearDepthStencilImageReply() }, { e, _ in e.vkCmdClearDepthStencilImageReply() })
    c.add("vkCmdPipelineBarrier", {
        $0.vkCmdPipelineBarrier(commandFlags: r, commandBuffer: vtCmd, srcStageMask: .transfer, dstStageMask: .computeShader,
            dependencyFlags: [], memoryBarrierCount: 1,
            pMemoryBarriers: [VkMemoryBarrier(srcAccessMask: .transferWrite, dstAccessMask: .shaderRead)],
            bufferMemoryBarrierCount: 1,
            pBufferMemoryBarriers: [VkBufferMemoryBarrier(srcAccessMask: .transferWrite, dstAccessMask: .shaderRead,
                srcQueueFamilyIndex: ~0, dstQueueFamilyIndex: ~0, buffer: vtBuffer, offset: 0, size: ~0)],
            imageMemoryBarrierCount: 1,
            pImageMemoryBarriers: [VkImageMemoryBarrier(srcAccessMask: .transferWrite, dstAccessMask: .shaderRead,
                oldLayout: .transferDstOptimal, newLayout: .shaderReadOnlyOptimal, srcQueueFamilyIndex: ~0,
                dstQueueFamilyIndex: ~0, image: vtImage, subresourceRange: vtColorRange)])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdPipelineBarrierReply() }, { e, _ in e.vkCmdPipelineBarrierReply() })
    let barrier = VkImageMemoryBarrier2(srcStageMask: .colorAttachmentOutput, srcAccessMask: .colorAttachmentWrite,
        dstStageMask: .copy, dstAccessMask: .transferRead, oldLayout: .colorAttachmentOptimal, newLayout: .transferSrcOptimal,
        srcQueueFamilyIndex: ~0, dstQueueFamilyIndex: ~0, image: vtImage, subresourceRange: vtColorRange)
    c.add("vkCmdPipelineBarrier2", {
        $0.vkCmdPipelineBarrier2(commandBuffer: vtCmd,
                                 pDependencyInfo: VkDependencyInfo(imageMemoryBarrierCount: 1, pImageMemoryBarriers: [barrier]))
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdPipelineBarrier2Reply() }, { e, _ in e.vkCmdPipelineBarrier2Reply() })
    let colorAtt = VkRenderingAttachmentInfo(imageView: VkImageView(0x40), imageLayout: .colorAttachmentOptimal,
        loadOp: .clear, storeOp: .store, clearValue: .color(.float32(0.1, 0.2, 0.3, 1.0)))
    let depthAtt = VkRenderingAttachmentInfo(imageView: VkImageView(0x41), imageLayout: .depthAttachmentOptimal,
        loadOp: .clear, storeOp: .dontCare, clearValue: .depthStencil(VkClearDepthStencilValue(depth: 1, stencil: 0)))
    let rendering = VkRenderingInfo(
        renderArea: VkRect2D(offset: VkOffset2D(x: 0, y: 0), extent: VkExtent2D(width: 640, height: 480)),
        layerCount: 1, colorAttachmentCount: 1, pColorAttachments: [colorAtt], pDepthAttachment: depthAtt)
    c.add("vkCmdBeginRendering", { $0.vkCmdBeginRendering(commandBuffer: vtCmd, pRenderingInfo: rendering) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdBeginRenderingReply() }, { e, _ in e.vkCmdBeginRenderingReply() })
    c.add("vkCmdEndRendering", { $0.vkCmdEndRendering(commandFlags: r, commandBuffer: vtCmd) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdEndRenderingReply() }, { e, _ in e.vkCmdEndRenderingReply() })
    c.add("vkCmdBindPipeline", {
        $0.vkCmdBindPipeline(commandFlags: r, commandBuffer: vtCmd, pipelineBindPoint: .graphics, pipeline: vtPipeline)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdBindPipelineReply() }, { e, _ in e.vkCmdBindPipelineReply() })
    c.add("vkCmdBindDescriptorSets", {
        $0.vkCmdBindDescriptorSets(commandFlags: r, commandBuffer: vtCmd, pipelineBindPoint: .compute, layout: vtLayout,
            firstSet: 0, descriptorSetCount: 1, pDescriptorSets: [vtSet], dynamicOffsetCount: 1, pDynamicOffsets: [16])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdBindDescriptorSetsReply() }, { e, _ in e.vkCmdBindDescriptorSetsReply() })
    c.add("vkCmdPushConstants", {
        $0.vkCmdPushConstants(commandBuffer: vtCmd, layout: vtLayout, stageFlags: .compute, offset: 0, size: 6,
                              pValues: [1, 2, 3, 4, 5, 6])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdPushConstantsReply() }, { e, _ in e.vkCmdPushConstantsReply() })
    c.add("vkCmdBindVertexBuffers", {
        $0.vkCmdBindVertexBuffers(commandFlags: r, commandBuffer: vtCmd, firstBinding: 0, bindingCount: 2,
                                  pBuffers: [vtBuffer, vtBuffer2], pOffsets: [0, 128])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdBindVertexBuffersReply() }, { e, _ in e.vkCmdBindVertexBuffersReply() })
    c.add("vkCmdBindIndexBuffer", {
        $0.vkCmdBindIndexBuffer(commandFlags: r, commandBuffer: vtCmd, buffer: VkBuffer(0x36), offset: 0, indexType: .uint32)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdBindIndexBufferReply() }, { e, _ in e.vkCmdBindIndexBufferReply() })
    c.add("vkCmdSetViewport", {
        $0.vkCmdSetViewport(commandFlags: r, commandBuffer: vtCmd, firstViewport: 0, viewportCount: 1,
            pViewports: [VkViewport(x: 0, y: 0, width: 640, height: 480, minDepth: 0, maxDepth: 1)])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdSetViewportReply() }, { e, _ in e.vkCmdSetViewportReply() })
    c.add("vkCmdSetScissor", {
        $0.vkCmdSetScissor(commandFlags: r, commandBuffer: vtCmd, firstScissor: 0, scissorCount: 1,
            pScissors: [VkRect2D(offset: VkOffset2D(x: 0, y: 0), extent: VkExtent2D(width: 640, height: 480))])
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdSetScissorReply() }, { e, _ in e.vkCmdSetScissorReply() })
    c.add("vkCmdDraw", {
        $0.vkCmdDraw(commandFlags: r, commandBuffer: vtCmd, vertexCount: 3, instanceCount: 1, firstVertex: 0, firstInstance: 0)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdDrawReply() }, { e, _ in e.vkCmdDrawReply() })
    c.add("vkCmdDrawIndexed", {
        $0.vkCmdDrawIndexed(commandFlags: r, commandBuffer: vtCmd, indexCount: 36, instanceCount: 1, firstIndex: 0,
                            vertexOffset: -2, firstInstance: 0)
    }, { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdDrawIndexedReply() }, { e, _ in e.vkCmdDrawIndexedReply() })
    c.add("vkCmdDispatch", { $0.vkCmdDispatch(commandBuffer: vtCmd, groupCountX: 8, groupCountY: 4, groupCountZ: 1) },
          { (d: inout VenusDecoder) throws(VenusError) in try d.vkCmdDispatchReply() }, { e, _ in e.vkCmdDispatchReply() })
}

/// The graphics pipeline of the Mesa golden (dynamic rendering, two
/// stages, specialization constants, a sample mask, dynamic viewport).
func venusTestGraphicsPipeline() -> VkGraphicsPipelineCreateInfo {
    let spec = VkSpecializationInfo(mapEntryCount: 2, pMapEntries: [
        VkSpecializationMapEntry(constantID: 0, offset: 0, size: 4),
        VkSpecializationMapEntry(constantID: 1, offset: 4, size: 4),
    ], dataSize: 8, pData: venusLE32([64, 1]))
    return VkGraphicsPipelineCreateInfo(
        pNext: [.pipelineRenderingCreateInfo(VkPipelineRenderingCreateInfo(
            colorAttachmentCount: 1, pColorAttachmentFormats: [.b8g8r8a8Unorm], depthAttachmentFormat: .d32Sfloat))],
        stageCount: 2,
        pStages: [
            VkPipelineShaderStageCreateInfo(stage: .vertex, module: vtModule, pName: "main"),
            VkPipelineShaderStageCreateInfo(stage: .fragment, module: vtModule2, pName: "main", pSpecializationInfo: spec),
        ],
        pVertexInputState: VkPipelineVertexInputStateCreateInfo(
            vertexBindingDescriptionCount: 1,
            pVertexBindingDescriptions: [VkVertexInputBindingDescription(binding: 0, stride: 24, inputRate: .vertex)],
            vertexAttributeDescriptionCount: 2,
            pVertexAttributeDescriptions: [
                VkVertexInputAttributeDescription(location: 0, binding: 0, format: .r32g32b32Sfloat, offset: 0),
                VkVertexInputAttributeDescription(location: 1, binding: 0, format: .r32g32b32Sfloat, offset: 12),
            ]),
        pInputAssemblyState: VkPipelineInputAssemblyStateCreateInfo(topology: .triangleList),
        pViewportState: VkPipelineViewportStateCreateInfo(viewportCount: 1, scissorCount: 1),
        pRasterizationState: VkPipelineRasterizationStateCreateInfo(polygonMode: .fill, cullMode: .back,
                                                                    frontFace: .counterClockwise, lineWidth: 1),
        pMultisampleState: VkPipelineMultisampleStateCreateInfo(rasterizationSamples: .e1, pSampleMask: [0xffff_ffff]),
        pDepthStencilState: VkPipelineDepthStencilStateCreateInfo(depthTestEnable: true, depthWriteEnable: true,
                                                                  depthCompareOp: .less, maxDepthBounds: 1),
        pColorBlendState: VkPipelineColorBlendStateCreateInfo(logicOp: .copy, attachmentCount: 1,
            pAttachments: [VkPipelineColorBlendAttachmentState(colorWriteMask: [.r, .g, .b, .a])],
            blendConstants: [0.25, 0.5, 0.75, 1.0]),
        pDynamicState: VkPipelineDynamicStateCreateInfo(dynamicStateCount: 2, pDynamicStates: [.viewport, .scissor]),
        layout: vtLayout, basePipelineIndex: -1)
}
