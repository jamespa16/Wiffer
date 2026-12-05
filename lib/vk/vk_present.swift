// lib/vk: presenting to a window by readback (VENUS_ROADMAP.md VK9).
//
// There is no swapchain: Wiffer's windows are 0x00RRGGBB buffers in the
// process, composited by the kernel. `VKWindowPresenter` is shaped like one
// so programs are written as if there were (and zero-copy scanout can
// replace the inside later):
//
//   let p = try VKWindowPresenter(device: dev, width: 640, height: 480,
//                                 config: VKPresenterConfig(depthFormat: .d32Sfloat))
//   if let f = try p.acquire() {          // nil: every frame is still on the GPU
//       // f.cmd is recording; f.image is in COLOR_ATTACHMENT_OPTIMAL
//       f.cmd.beginRendering(color: [VKColorAttachment(f.view!)], depth: VKDepthAttachment(f.depthView!))
//       ...
//       f.cmd.endRendering()
//       try p.present(f)                  // copy to the readback buffer, end, submit with the frame's fence
//   }
//   _ = try p.collect { img in ... }      // finished frames, oldest first: copy img into the window
//   try p.resize(width: w, height: h)     // after the window's resize event
//   p.destroy()
//
// Each frame owns a device-local color image (or, with `source: .buffer`, a
// storage buffer a compute shader fills with 0x00RRGGBB words), an optional
// depth image, a host-visible `.readback` buffer, a command buffer and a
// fence. `present` records the copy into the readback buffer and submits;
// `collect` checks the frames in flight in submission order (VKFence.status:
// non-blocking, and it arms the kernel fence so `wait` on the GPU fd wakes
// when the frame is done) and hands each finished one to the caller, who
// copies it into the window (`vkCopyPixels`). With two frames (the default)
// the GPU renders one while the CPU copies the other.
//
// Resize follows the window rules (6F): the program adopts the window's new
// buffer, then calls `resize`, which waits for the frames in flight (they
// are dropped: they have the old size) and recreates the size-dependent
// resources. Everything else (command buffers, fences) is kept.
//
// Costs: one blob per readback buffer (each a VkDeviceMemory mapped through
// the GPU fd; GPULimit: 256 blobs, 256 MiB mappable), so `frameCount` stays
// small. The window side (AppWindow, the App loop) is in
// lib/vk/user/vk_window.swift.

/// Where a presenter's frame pixels come from.
enum VKPresentSource: Equatable {
    /// A color image the program renders into (graphics).
    case image
    /// A storage buffer of `width * height` 32-bit words, 0x00RRGGBB, that
    /// the program fills (compute: lib/spirv's Mandelbrot shader).
    case buffer
}

struct VKPresenterConfig {
    var source: VKPresentSource = .image
    /// nil: B8G8R8A8_UNORM when the device can render to and copy from it
    /// (the window's byte order: no swizzle), else R8G8B8A8_UNORM (swizzled
    /// in `vkCopyPixels`).
    var format: VkFormat? = nil
    /// `.undefined`: no depth image; e.g. `.d32Sfloat`.
    var depthFormat: VkFormat = .undefined
    /// Frames in flight (2 = double buffering), 1...4.
    var frameCount = 2
    /// Extra usage for the color image (e.g. `.storage`).
    var extraImageUsage: VkImageUsageFlags = []

    init(source: VKPresentSource = .image, format: VkFormat? = nil, depthFormat: VkFormat = .undefined,
         frameCount: Int = 2) {
        self.source = source
        self.format = format
        self.depthFormat = depthFormat
        self.frameCount = frameCount
    }
}

/// One frame of a presenter (an "image index" of the swapchain shape).
final class VKPresentFrame<T: VenusTransport> {
    enum State: Equatable { case free, recording, inFlight }

    let index: Int
    let cmd: VKCommandBuffer<T>
    let fence: VKFence<T>
    fileprivate(set) var state: State = .free
    /// Submission order (1, 2, ...) of the last present.
    fileprivate(set) var serial: UInt64 = 0
    fileprivate(set) var width: UInt32 = 0
    fileprivate(set) var height: UInt32 = 0
    /// `.image`: the color target and its view (COLOR_ATTACHMENT_OPTIMAL
    /// while recording).
    fileprivate(set) var image: VKImage<T>? = nil
    fileprivate(set) var view: VKImageView<T>? = nil
    /// With a depth format: the depth target (DEPTH_ATTACHMENT_OPTIMAL
    /// while recording) and its view.
    fileprivate(set) var depthImage: VKImage<T>? = nil
    fileprivate(set) var depthView: VKImageView<T>? = nil
    /// `.buffer`: the storage buffer the program writes (0x00RRGGBB).
    fileprivate(set) var storage: VKBuffer<T>? = nil
    /// Host-visible copy of the frame, mapped.
    fileprivate(set) var readback: VKBuffer<T>? = nil
    fileprivate var pixels: UnsafeMutableRawPointer? = nil

    init(index: Int, cmd: VKCommandBuffer<T>, fence: VKFence<T>) {
        self.index = index
        self.cmd = cmd
        self.fence = fence
    }
}

/// A finished frame, as `collect` hands it over: valid only inside the
/// callback (the buffer is reused).
struct VKPresentedImage {
    var pixels: UnsafeRawPointer
    var width: Int
    var height: Int
    var rowBytes: Int
    /// The bytes are R, G, B, A (swap R and B for the window); else B, G,
    /// R, A / 0x00RRGGBB words.
    var rgba: Bool
    var serial: UInt64
}

final class VKWindowPresenter<T: VenusTransport> {
    unowned(unsafe) let device: VKDevice<T>
    let config: VKPresenterConfig
    /// The color format frames are rendered in (`.image`).
    private(set) var format: VkFormat
    private(set) var width: UInt32
    private(set) var height: UInt32
    private(set) var frames: [VKPresentFrame<T>] = []
    private let pool: VKCommandPool<T>
    private var next = 0
    private var serial: UInt64 = 0
    private(set) var destroyed = false
    /// Frames submitted / handed to `collect`'s callback / dropped by a
    /// resize (rendered at the old size).
    private(set) var submitted = 0
    private(set) var delivered = 0
    private(set) var dropped = 0
    /// Size changes so far (descriptor sets naming `storage` buffers must be
    /// rewritten when it moves).
    private(set) var generation = 0

    init(device: VKDevice<T>, width: Int, height: Int, config: VKPresenterConfig = VKPresenterConfig()) throws(VKError) {
        guard config.frameCount >= 1, config.frameCount <= 4 else { throw .invalidUsage("frameCount 1...4") }
        guard width > 0, height > 0, width <= 8192, height <= 8192 else {
            throw .invalidUsage("presenter size \(width)x\(height)")
        }
        try device.checkAlive()
        self.device = device
        self.config = config
        self.width = UInt32(width)
        self.height = UInt32(height)
        if let f = config.format {
            format = f
        } else if config.source == .image {
            let need = VkFormatFeatureFlags(rawValue: VkFormatFeatureFlags.colorAttachment.rawValue | 0x4000) // + TRANSFER_SRC
            let bgra = try device.physicalDevice.formatProperties(.b8g8r8a8Unorm)
            format = bgra.optimalTilingFeatures.isSuperset(of: need) ? .b8g8r8a8Unorm : .r8g8b8a8Unorm
        } else {
            format = .b8g8r8a8Unorm
        }
        pool = try device.createCommandPool()
        do throws(VKError) {
            for i in 0..<config.frameCount {
                let cmd = try pool.allocate()
                let fence = try device.createFence()
                frames.append(VKPresentFrame(index: i, cmd: cmd, fence: fence))
            }
            try createSized()
        } catch {
            destroy()
            throw error
        }
    }

    /// Whether frame pixels need R and B swapped for the window.
    var rgba: Bool { config.source == .image && format != .b8g8r8a8Unorm }

    /// Frames on the GPU (presented, not yet collected).
    var inFlight: Int { frames.reduce(0) { $0 + ($1.state == .inFlight ? 1 : 0) } }

    /// The frame `acquire` would return is free.
    var canAcquire: Bool { !destroyed && frames[next].state == .free && !frames.contains { $0.state == .recording } }

    /// Some frame in flight has no kernel fence (the process's 8 were all
    /// taken): `wait` on the GPU fd won't wake for it, so poll `collect`.
    var needsPolling: Bool { frames.contains { $0.state == .inFlight && $0.fence.kernelSeq == nil && !$0.fence.signaledKnown } }

    // MARK: Frames

    /// The next frame, recording (its command buffer begun; for `.image`
    /// its color and depth images already moved to attachment layouts), or
    /// nil if it is still in flight (collect first, or wait). One frame at a
    /// time may be acquired.
    func acquire() throws(VKError) -> VKPresentFrame<T>? {
        if destroyed { throw .invalidUsage("presenter destroyed") }
        if frames.contains(where: { $0.state == .recording }) { throw .invalidUsage("a frame is already acquired") }
        let f = frames[next]
        guard f.state == .free else { return nil }
        try f.cmd.begin()
        if config.source == .image, let img = f.image {
            var barriers = [VKImageBarrier(img, from: .undefined, to: .colorAttachmentOptimal,
                                           srcStages: .topOfPipe, srcAccess: [],
                                           dstStages: .colorAttachmentOutput, dstAccess: .colorAttachmentWrite)]
            if let d = f.depthImage {
                barriers.append(VKImageBarrier(d, from: .undefined, to: .depthAttachmentOptimal,
                                               srcStages: .topOfPipe, srcAccess: [],
                                               dstStages: [.earlyFragmentTests, .lateFragmentTests],
                                               dstAccess: [.depthStencilAttachmentRead, .depthStencilAttachmentWrite]))
            }
            f.cmd.barrier(images: barriers)
        }
        f.state = .recording
        next = (next + 1) % frames.count
        return f
    }

    /// Give up an acquired frame (its recording is dropped, nothing is sent).
    func abandon(_ f: VKPresentFrame<T>) {
        guard f.state == .recording else { return }
        f.cmd.resetLocal()   // the recording never left the guest: nothing to undo on the host
        f.state = .free
        // `next` already moved past it: step back so frames stay in order.
        next = f.index
    }

    /// Finish the frame: copy it to its readback buffer, end the command
    /// buffer and submit it with the frame's fence.
    func present(_ f: VKPresentFrame<T>) throws(VKError) {
        if destroyed { throw .invalidUsage("presenter destroyed") }
        guard f.index < frames.count, frames[f.index] === f, f.state == .recording else {
            throw .invalidUsage("present of a frame that isn't acquired")
        }
        guard let rb = f.readback else { throw .invalidUsage("frame without a readback buffer") }
        let c = f.cmd
        if config.source == .image, let img = f.image {
            c.imageBarrier(img, from: .colorAttachmentOptimal, to: .transferSrcOptimal,
                           srcStages: .colorAttachmentOutput, srcAccess: .colorAttachmentWrite,
                           dstStages: .copy, dstAccess: .transferRead)
            c.copyImageToBuffer(img, to: rb)
        } else if let s = f.storage {
            c.barrier(buffers: [VKBufferBarrier(s, srcStages: .computeShader, srcAccess: .shaderStorageWrite,
                                                dstStages: .copy, dstAccess: .transferRead)])
            c.copyBuffer(s, to: rb)
        }
        c.memoryBarrier(srcStages: .copy, srcAccess: .transferWrite, dstStages: .host, dstAccess: .hostRead)
        do throws(VKError) {
            try c.end()
            if f.fence.inUse { try f.fence.reset() }
            try device.queue.submit(c, fence: f.fence)
        } catch {
            f.state = .free
            next = f.index
            throw error
        }
        serial += 1
        f.serial = serial
        f.state = .inFlight
        submitted += 1
    }

    /// The oldest frame in flight.
    private func oldest() -> VKPresentFrame<T>? {
        var best: VKPresentFrame<T>? = nil
        for f in frames where f.state == .inFlight {
            if let b = best, b.serial < f.serial { continue }
            best = f
        }
        return best
    }

    /// Hand every finished frame to `deliver`, oldest first, without
    /// blocking; returns how many. Stops at the first frame still on the
    /// GPU (whose kernel fence is then armed: `wait` on the GPU fd turns
    /// readable when it is done).
    @discardableResult
    func collect(_ deliver: (VKPresentedImage) -> Void) throws(VKError) -> Int {
        if destroyed { return 0 }
        var n = 0
        while let f = oldest() {
            guard try f.fence.status() else { break }
            f.state = .free
            delivered += 1
            n += 1
            if let p = f.pixels {
                deliver(VKPresentedImage(pixels: UnsafeRawPointer(p), width: Int(f.width), height: Int(f.height),
                                         rowBytes: Int(f.width) * 4, rgba: rgba, serial: f.serial))
            }
        }
        return n
    }

    /// Block until the oldest frame in flight is done (false on timeout or
    /// when none is in flight); `collect` then delivers it.
    func waitOldest(timeoutNanoseconds: UInt64 = ~0) throws(VKError) -> Bool {
        guard let f = oldest() else { return false }
        return try f.fence.wait(timeoutNanoseconds: timeoutNanoseconds)
    }

    // MARK: Size

    /// New size (the window's, after adopting its new buffer): waits for
    /// the frames in flight (dropped), recreates the images and buffers.
    func resize(width w: Int, height h: Int) throws(VKError) {
        if destroyed { throw .invalidUsage("presenter destroyed") }
        guard w > 0, h > 0, w <= 8192, h <= 8192 else { throw .invalidUsage("presenter size \(w)x\(h)") }
        if frames.contains(where: { $0.state == .recording }) { throw .invalidUsage("resize with a frame acquired") }
        if UInt32(w) == width && UInt32(h) == height { return }
        try drain()
        destroySized()
        width = UInt32(w)
        height = UInt32(h)
        generation += 1
        try createSized()
    }

    /// Wait for every frame in flight and drop it.
    private func drain() throws(VKError) {
        for f in frames where f.state == .inFlight {
            if !(try f.fence.wait(timeoutNanoseconds: device.context.config.timeoutNanoseconds)) {
                throw .deviceLost(.timeout)
            }
            f.state = .free
            dropped += 1
        }
        next = 0   // every frame is free: restart the round robin
    }

    private func createSized() throws(VKError) {
        let bytes = UInt64(width) * UInt64(height) * 4
        for f in frames {
            f.width = width
            f.height = height
            if config.source == .image {
                let img = try device.createImage(VKImageCreateInfo(
                    format: format, width: width, height: height,
                    usage: VkImageUsageFlags(rawValue: VkImageUsageFlags.colorAttachment.rawValue
                                                | VkImageUsageFlags.transferSrc.rawValue
                                                | config.extraImageUsage.rawValue)))
                f.image = img
                f.view = try img.createView()
                if config.depthFormat != .undefined {
                    let d = try device.createImage(VKImageCreateInfo(format: config.depthFormat, width: width, height: height,
                                                                     usage: .depthStencilAttachment))
                    f.depthImage = d
                    f.depthView = try d.createView()
                }
            } else {
                f.storage = try device.createBuffer(size: bytes, usage: [.storageBuffer, .transferSrc, .transferDst],
                                                    memory: .deviceLocal)
            }
            let rb = try device.createBuffer(size: bytes, usage: .transferDst, memory: .readback)
            f.readback = rb
            f.pixels = try rb.map()
        }
    }

    private func destroySized() {
        for f in frames {
            f.view?.destroy(); f.view = nil
            f.image?.destroy(); f.image = nil
            f.depthView?.destroy(); f.depthView = nil
            f.depthImage?.destroy(); f.depthImage = nil
            f.storage?.destroy(); f.storage = nil
            f.readback?.destroy(); f.readback = nil
            f.pixels = nil
        }
    }

    /// Wait (briefly) for frames in flight, then free everything.
    func destroy() {
        if destroyed { return }
        destroyed = true
        if device.context.lostReason == nil {
            for f in frames where f.state == .inFlight { _ = try? f.fence.wait(timeoutNanoseconds: 2_000_000_000) }
        }
        destroySized()
        for f in frames {
            f.state = .free
            f.cmd.free()
            f.fence.destroy()
        }
        frames = []
        pool.destroy()
    }
}

/// Copy a frame into a 0x00RRGGBB buffer (`dstStride` pixels per row),
/// clipped to `width` x `height`: B, G, R, A bytes keep their word (alpha
/// cleared); R, G, B, A bytes (`rgba`) get R and B swapped.
func vkCopyPixels(_ src: UnsafeRawPointer, srcRowBytes: Int, rgba: Bool, width: Int, height: Int,
                  to dst: UnsafeMutablePointer<UInt32>, dstStride: Int) {
    guard width > 0, height > 0, srcRowBytes >= width * 4, dstStride >= width else { return }
    for y in 0..<height {
        let s = (src + y * srcRowBytes).assumingMemoryBound(to: UInt32.self)
        let d = dst + y * dstStride
        if rgba {
            for x in 0..<width {
                let v = s[x]
                d[x] = ((v & 0xFF) << 16) | (v & 0xFF00) | ((v >> 16) & 0xFF)
            }
        } else {
            for x in 0..<width { d[x] = s[x] & 0x00FF_FFFF }
        }
    }
}
