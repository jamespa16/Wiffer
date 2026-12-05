// lib/vk: instance and physical devices (VK7 step 1).

/// The one VkInstance of a Venus context (the host allows one per context).
/// Owns the context: `destroy()` destroys any devices still alive, the
/// instance, then the context's ring and blobs.
final class VKInstance<T: VenusTransport> {
    let context: VenusContext<T>
    let handle: VkInstance
    /// Optional sink for diagnostics (leak reports). nil: silent.
    var log: ((String) -> Void)? = nil
    /// Run once after `destroy()` (vkOpen closes the GPU fd here).
    var onDestroy: (() -> Void)? = nil
    private(set) var destroyed = false
    private var physical: [VKPhysicalDevice<T>]? = nil
    /// Live devices (strong; removed by VKDevice.destroy).
    var devices: [VKDevice<T>] = []
    /// Fence rings handed to queues (1 ..< config.fenceRingCount; ring 0 is
    /// the host's CPU timeline and never bound to a queue).
    private var ringsInUse: [Bool]

    private init(context: VenusContext<T>, handle: VkInstance) {
        self.context = context
        self.handle = handle
        ringsInUse = [Bool](repeating: false, count: Int(max(1, min(context.config.fenceRingCount, 64))))
        ringsInUse[0] = true
    }

    /// Open a Venus context on `transport` and create the instance.
    /// `apiVersion` defaults to Vulkan 1.3 (what lib/vk's devices need).
    static func create(transport: T, applicationName: String = "wiffer",
                       apiVersion: UInt32 = vkMakeVersion(1, 3),
                       config: VenusConfig = VenusConfig()) throws(VKError) -> VKInstance<T> {
        let ctx = try vkTry { () throws(VenusError) in try VenusContext.open(transport: transport, config: config) }
        do throws(VenusError) {
            let h = try ctx.createInstance(applicationName: applicationName, apiVersion: apiVersion)
            return VKInstance(context: ctx, handle: h)
        } catch {
            ctx.destroy()
            throw VKError(error)
        }
    }

    /// The host's instance version (vkEnumerateInstanceVersion).
    func version() throws(VKError) -> UInt32 {
        try vkTry { () throws(VenusError) in try context.enumerateInstanceVersion() }
    }

    /// The host's physical devices (queried once; their ids stay fixed).
    func physicalDevices() throws(VKError) -> [VKPhysicalDevice<T>] {
        if let p = physical { return p }
        try checkAlive()
        let ids = try vkTry { () throws(VenusError) in try context.enumeratePhysicalDevices() }
        var out: [VKPhysicalDevice<T>] = []
        for id in ids { out.append(try VKPhysicalDevice(instance: self, handle: id)) }
        physical = out
        return out
    }

    func checkAlive() throws(VKError) {
        if destroyed { throw .invalidUsage("instance destroyed") }
        if let r = context.lostReason { throw .deviceLost(r) }
    }

    /// A free fence ring for a queue, or nil (all taken).
    func acquireFenceRing() -> UInt32? {
        for i in 1..<ringsInUse.count where !ringsInUse[i] {
            ringsInUse[i] = true
            return UInt32(i)
        }
        return nil
    }

    func releaseFenceRing(_ ring: UInt32) {
        if ring > 0, Int(ring) < ringsInUse.count { ringsInUse[Int(ring)] = false }
    }

    /// Destroy the devices still alive (with a leak report), the instance
    /// and the Venus context. Safe to call twice; also fine after a loss.
    func destroy() {
        if destroyed { return }
        for d in devices.reversed() {
            log?("vk: device \(d.handle.id) not destroyed before its instance")
            d.destroy()
        }
        devices = []
        if context.lostReason == nil {
            _ = try? context.destroyInstance()
            _ = try? context.waitIdle()
        }
        context.destroy()
        destroyed = true
        physical = nil
        onDestroy?()
        onDestroy = nil
    }
}

/// What lib/vk enables on a device when the physical device has it.
struct VKFeatures: Equatable {
    var timelineSemaphore = false
    var synchronization2 = false
    var dynamicRendering = false
    /// The Vulkan 1.0 features (as reported).
    var core = VkPhysicalDeviceFeatures()

    init() {}
}

/// Which memory a resource wants (VKDeviceMemory selection).
enum VKMemoryUsage: Equatable {
    /// Fastest for the GPU; not mappable (unless the only type also is).
    case deviceLocal
    /// Written by the CPU, read by the GPU: host-visible and coherent,
    /// preferring device-local (resizable BAR) memory.
    case upload
    /// Written by the GPU, read by the CPU: host-visible and coherent,
    /// preferring cached memory (write-back mapping: fast CPU reads).
    case readback

    var required: VkMemoryPropertyFlags {
        switch self {
        case .deviceLocal: return []
        case .upload, .readback: return [.hostVisible, .hostCoherent]
        }
    }

    var preferred: VkMemoryPropertyFlags {
        switch self {
        case .deviceLocal: return .deviceLocal
        case .upload: return .deviceLocal
        case .readback: return .hostCached
        }
    }
}

extension VKMemoryUsage: CustomStringConvertible {
    var description: String {
        switch self {
        case .deviceLocal: return "deviceLocal"
        case .upload: return "upload"
        case .readback: return "readback"
        }
    }
}

/// Pick a memory type: the first allowed by `typeBits` that has every
/// `required` flag and every `preferred` flag; else the first with just the
/// required ones. nil if none.
func vkSelectMemoryType(_ props: VkPhysicalDeviceMemoryProperties, typeBits: UInt32,
                        required: VkMemoryPropertyFlags, preferred: VkMemoryPropertyFlags = []) -> UInt32? {
    let n = min(Int(props.memoryTypeCount), props.memoryTypes.count, 32)
    var fallback: UInt32? = nil
    for i in 0..<n where typeBits & (1 << UInt32(i)) != 0 {
        let f = props.memoryTypes[i].propertyFlags
        guard f.isSuperset(of: required) else { continue }
        if f.isSuperset(of: preferred) { return UInt32(i) }
        if fallback == nil { fallback = UInt32(i) }
    }
    return fallback
}

/// Mesa venus's view of host memory (vn_physical_device_init_memory_properties):
/// the kernel maps every blob coherently, so a cached type that is not
/// coherent loses HOST_VISIBLE (and CACHED) rather than being silently
/// treated as coherent; if no type is coherent and cached, the first
/// coherent type gets CACHED. Counts are clamped to the arrays.
func vkGuestMemoryProperties(_ host: VkPhysicalDeviceMemoryProperties) -> VkPhysicalDeviceMemoryProperties {
    var p = host
    p.memoryTypeCount = UInt32(min(Int(p.memoryTypeCount), p.memoryTypes.count, 32))
    p.memoryHeapCount = UInt32(min(Int(p.memoryHeapCount), p.memoryHeaps.count, 16))
    p.memoryTypes = Array(p.memoryTypes.prefix(Int(p.memoryTypeCount)))
    p.memoryHeaps = Array(p.memoryHeaps.prefix(Int(p.memoryHeapCount)))
    var hasCoherentCached = false
    var firstCoherent: Int? = nil
    for i in 0..<p.memoryTypes.count {
        let f = p.memoryTypes[i].propertyFlags
        if f.contains(.hostCoherent) {
            if firstCoherent == nil { firstCoherent = i }
            if f.contains(.hostCached) { hasCoherentCached = true }
        } else if f.contains(.hostCached) {
            p.memoryTypes[i].propertyFlags.subtract([.hostVisible, .hostCached])
        }
    }
    if !hasCoherentCached, let i = firstCoherent { p.memoryTypes[i].propertyFlags.insert(.hostCached) }
    return p
}

/// A host GPU (VK7 step 1): properties, features, memory and queues, read
/// once when the instance enumerates it.
final class VKPhysicalDevice<T: VenusTransport> {
    unowned(unsafe) let instance: VKInstance<T>
    let handle: VkPhysicalDevice
    let properties: VkPhysicalDeviceProperties
    /// Memory types as lib/vk uses them (`vkGuestMemoryProperties`).
    let memoryProperties: VkPhysicalDeviceMemoryProperties
    /// Memory types exactly as the host reported them.
    let hostMemoryProperties: VkPhysicalDeviceMemoryProperties
    let queueFamilies: [VkQueueFamilyProperties]
    /// What the device supports of what lib/vk can enable.
    let features: VKFeatures

    init(instance: VKInstance<T>, handle: VkPhysicalDevice) throws(VKError) {
        self.instance = instance
        self.handle = handle
        let ctx = instance.context
        let props = try vkTry { () throws(VenusError) in try ctx.physicalDeviceProperties(handle) }
        properties = props
        let mem = try vkTry { () throws(VenusError) in try ctx.physicalDeviceMemoryProperties(handle) }
        hostMemoryProperties = mem
        memoryProperties = vkGuestMemoryProperties(mem)
        queueFamilies = try vkTry { () throws(VenusError) in try ctx.physicalDeviceQueueFamilyProperties(handle) }
        var f = VKFeatures()
        if props.apiVersion >= vkMakeVersion(1, 3) {
            // Only chain structs the device's API version has (the host
            // passes the chain to its driver as is).
            let template = VkPhysicalDeviceFeatures2(pNext: [
                .physicalDeviceVulkan12Features(VkPhysicalDeviceVulkan12Features()),
                .physicalDeviceVulkan13Features(VkPhysicalDeviceVulkan13Features())])
            let r = try vkTry { () throws(VenusError) in
                try ctx.call({ $0.vkGetPhysicalDeviceFeatures2(commandFlags: .generateReply, physicalDevice: handle,
                                                               pFeatures: template) },
                             decode: { (d: inout VenusDecoder) throws(VenusError) -> VkGetPhysicalDeviceFeatures2Reply in
                                 try d.vkGetPhysicalDeviceFeatures2Reply() })
            }
            if let got = r.pFeatures {
                f.core = got.features
                for n in got.pNext {
                    switch n {
                    case .physicalDeviceVulkan12Features(let v): f.timelineSemaphore = v.timelineSemaphore
                    case .physicalDeviceVulkan13Features(let v):
                        f.synchronization2 = v.synchronization2
                        f.dynamicRendering = v.dynamicRendering
                    default: break
                    }
                }
            }
        } else {
            let r = try vkTry { () throws(VenusError) in
                try ctx.call({ $0.vkGetPhysicalDeviceFeatures(commandFlags: .generateReply, physicalDevice: handle) },
                             decode: { (d: inout VenusDecoder) throws(VenusError) -> VkGetPhysicalDeviceFeaturesReply in
                                 try d.vkGetPhysicalDeviceFeaturesReply() })
            }
            f.core = r.pFeatures ?? VkPhysicalDeviceFeatures()
        }
        features = f
    }

    var name: String { properties.deviceName }
    var apiVersion: UInt32 { properties.apiVersion }

    /// The first queue family with all of `flags`, or nil.
    func queueFamily(with flags: VkQueueFlags) -> UInt32? {
        for (i, q) in queueFamilies.enumerated() where q.queueCount > 0 && q.queueFlags.isSuperset(of: flags) {
            return UInt32(i)
        }
        return nil
    }

    /// A memory type for `usage` among `typeBits` (from memory requirements).
    func memoryType(for usage: VKMemoryUsage, typeBits: UInt32 = ~0) -> UInt32? {
        if let t = vkSelectMemoryType(memoryProperties, typeBits: typeBits, required: usage.required,
                                      preferred: usage.preferred) { return t }
        // Device-local requests fall back to anything allowed.
        if usage == .deviceLocal { return vkSelectMemoryType(memoryProperties, typeBits: typeBits, required: []) }
        return nil
    }

    /// vkGetPhysicalDeviceFormatProperties.
    func formatProperties(_ format: VkFormat) throws(VKError) -> VkFormatProperties {
        let ctx = instance.context
        let r = try vkTry { () throws(VenusError) in
            try ctx.call({ $0.vkGetPhysicalDeviceFormatProperties(commandFlags: .generateReply, physicalDevice: handle,
                                                                  format: format) },
                         decode: { (d: inout VenusDecoder) throws(VenusError) -> VkGetPhysicalDeviceFormatPropertiesReply in
                             try d.vkGetPhysicalDeviceFormatPropertiesReply() })
        }
        return r.pFormatProperties ?? VkFormatProperties()
    }

    /// Create a logical device with one queue (VK7 step 2).
    func createDevice(_ info: VKDeviceCreateInfo = VKDeviceCreateInfo()) throws(VKError) -> VKDevice<T> {
        try VKDevice.create(physicalDevice: self, info: info)
    }
}
