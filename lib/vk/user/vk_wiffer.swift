// lib/vk on Wiffer (user programs only, through lib/vk/USERSRCS): open the
// GPU fd and a Vulkan instance over Venus in one call.
//
//   let inst = try vkOpen(applicationName: "vktest")   // VKInstance<VenusWifferTransport>
//   ...
//   inst.destroy()                                      // also closes the GPU fd
//
// Errors: no 3D virtio-gpu is `.transport(vkErrnoNoDevice)`; a GPU without
// Venus is `.unsupportedHost(.noCapset)`.

/// The transport user programs use (VKDevice<VKWiffer>, ...).
typealias VKWiffer = VenusWifferTransport

func vkOpen(applicationName: String = "wiffer", config: VenusConfig = VenusConfig()) throws(VKError) -> VKInstance<VKWiffer> {
    let gpu: GPU
    do throws(SysError) { gpu = try GPU.open() } catch { throw .transport(Int32(truncatingIfNeeded: error.errno)) }
    do throws(VKError) {
        let inst = try VKInstance.create(transport: VenusWifferTransport(gpu), applicationName: applicationName,
                                         config: config)
        inst.onDestroy = { _ = gpu.close() }
        return inst
    } catch {
        _ = gpu.close()
        throw error
    }
}
