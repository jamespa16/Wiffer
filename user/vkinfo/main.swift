// /bin/vkinfo: the host's Vulkan through Venus (VENUS_ROADMAP.md VK6): the
// instance version, then per physical device its name, type, driver, API
// version, memory heaps and types, and queue families. Exits 1 with a
// clear message when there is no 3D virtio-gpu or no Venus on the host.
//
//   vkinfo            the summary
//   vkinfo --trace    also every Venus batch/reply on the serial port

func version(_ v: UInt32) -> String { "\(v >> 22).\((v >> 12) & 0x3FF).\(v & 0xFFF)" }

func deviceType(_ t: VkPhysicalDeviceType) -> String {
    switch t {
    case .integratedGpu: return "integrated GPU"
    case .discreteGpu: return "discrete GPU"
    case .virtualGpu: return "virtual GPU"
    case .cpu: return "CPU"
    default: return "other"
    }
}

func flagList(_ names: [(UInt32, String)], _ raw: UInt32) -> String {
    var out: [String] = []
    for (bit, name) in names where raw & bit != 0 { out.append(name) }
    return out.isEmpty ? "-" : out.joined(separator: " ")
}

func mib(_ bytes: UInt64) -> String { "\(bytes >> 20) MiB" }

let trace = Process.args.contains("--trace")

let gpu: GPU
do throws(SysError) {
    gpu = try GPU.open()
} catch {
    print(error.errno == Errno.ENODEV ? "vkinfo: no 3D virtio-gpu (run with ./run.sh --venus on a Venus host)"
          : "vkinfo: gpu_open: \(error.message)")
    Process.exit(1)
}

let transport = VenusWifferTransport(gpu)
let ctx: VenusContext<VenusWifferTransport>
do throws(VenusError) {
    ctx = try VenusContext.open(transport: transport, trace: trace ? { debugPrint("\($0)\n") } : nil)
} catch {
    switch error {
    case .unsupportedHost(.noCapset): print("vkinfo: the GPU has no Venus capset (the host has no Venus)")
    case .unsupportedHost(let i): print("vkinfo: unsupported Venus host: \(i)")
    default: print("vkinfo: Venus context: \(error)")
    }
    gpu.close()
    Process.exit(1)
}

var failed = false
do throws(VenusError) {
    let c = ctx.capset
    print("Venus: wire format \(c.wireFormatVersion), vk.xml \(version(c.vkXmlVersion)), protocol spec \(c.protocolSpecVersion)")
    print("Instance version: \(version(try ctx.enumerateInstanceVersion()))")
    _ = try ctx.createInstance(applicationName: "vkinfo")
    let devices = try ctx.enumeratePhysicalDevices()
    print("Physical devices: \(devices.count)")
    for (i, pd) in devices.enumerated() {
        let p = try ctx.physicalDeviceProperties(pd)
        print("GPU \(i): \(p.deviceName)")
        print("  type: \(deviceType(p.deviceType)), vendor 0x\(String(p.vendorID, radix: 16)), device 0x\(String(p.deviceID, radix: 16))")
        print("  apiVersion: \(version(p.apiVersion)), driverVersion: 0x\(String(p.driverVersion, radix: 16))")
        if p.apiVersion >= venusVulkan1_1 + (1 << 12) { // 1.2: VkPhysicalDeviceDriverProperties is core
            let p2 = try ctx.physicalDeviceProperties2(pd, chain: [
                .physicalDeviceDriverProperties(VkPhysicalDeviceDriverProperties())])
            for n in p2.pNext {
                if case .physicalDeviceDriverProperties(let d) = n {
                    print("  driver: \(d.driverName) (\(d.driverInfo)), id \(d.driverID.rawValue)")
                }
            }
        }
        let mem = try ctx.physicalDeviceMemoryProperties(pd)
        print("  memory heaps: \(mem.memoryHeaps.count)")
        for (h, heap) in mem.memoryHeaps.enumerated() {
            print("    heap \(h): \(mib(heap.size)) \(flagList([(1, "DEVICE_LOCAL"), (2, "MULTI_INSTANCE")], heap.flags.rawValue))")
        }
        print("  memory types: \(mem.memoryTypes.count)")
        for (m, type) in mem.memoryTypes.enumerated() {
            print("    type \(m): heap \(type.heapIndex) " + flagList([(1, "DEVICE_LOCAL"), (2, "HOST_VISIBLE"),
                (4, "HOST_COHERENT"), (8, "HOST_CACHED"), (0x10, "LAZILY_ALLOCATED"), (0x20, "PROTECTED")],
                type.propertyFlags.rawValue))
        }
        let queues = try ctx.physicalDeviceQueueFamilyProperties(pd)
        print("  queue families: \(queues.count)")
        for (q, f) in queues.enumerated() {
            print("    family \(q): \(f.queueCount) queue(s) " + flagList([(1, "GRAPHICS"), (2, "COMPUTE"),
                (4, "TRANSFER"), (8, "SPARSE_BINDING"), (0x10, "PROTECTED")], f.queueFlags.rawValue))
        }
    }
    try ctx.destroyInstance()
    try ctx.waitIdle()
} catch {
    print("vkinfo: \(error)")
    failed = true
}
ctx.destroy()
gpu.close()
Process.exit(failed ? 1 : 0)
