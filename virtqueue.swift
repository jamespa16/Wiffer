// VK1c: the split virtqueue, shared by every virtio driver (net, blk, gpu).
//
// One contiguous run of frames from pmm: the descriptor table (16 bytes
// each), the avail ring right after it, then the used ring at the next 4 KiB
// boundary. That is the legacy layout; the modern transport (virtio_pci.swift)
// takes the three addresses separately, so any layout would do, but this one
// keeps every ring frame-aligned. Physical memory is identity-mapped, so the
// pointers are also the DMA addresses.
//
// Device data: the used ring's ids and lengths are whatever the device wrote.
// popUsed returns them as they are; callers bounds-check ids against what
// they posted (and lengths against their buffers) before using them.
//
// A queue is a value owned by one driver (no locks): the driver serializes.

enum VirtqDesc {
    static let next: UInt16 = 1
    static let write: UInt16 = 2 // device writes this buffer
}

struct VirtQueue {
    /// Queue index on its device (what a notify write carries).
    let index: UInt16
    /// Descriptor count (a power of two).
    let size: Int
    let desc: UnsafeMutableRawPointer
    let avail: UnsafeMutableRawPointer
    let used: UnsafeMutableRawPointer
    let phys: UInt
    let frames: Int
    let usedOffset: Int
    /// The transport's notify register for this queue (mapped MMIO).
    var notifyAddress: UnsafeMutableRawPointer? = nil
    /// The device accepted the MSI-X vector this queue was bound to.
    var vectorBound = false
    var availIdx: UInt16 = 0
    var usedIdx: UInt16 = 0

    var descPhys: UInt { phys }
    var availPhys: UInt { phys + UInt(16 * size) }
    var usedPhys: UInt { phys + UInt(usedOffset) }

    /// Bytes for the descriptor table + avail ring, rounded up to a frame,
    /// then the used ring (virtio 2.6, with 4096 alignment).
    static func layout(_ n: Int) -> (usedOffset: Int, frames: Int) {
        func align(_ x: Int) -> Int { (x + frameSize - 1) & ~(frameSize - 1) }
        let usedOffset = align(16 * n + 6 + 2 * n)
        return (usedOffset, (usedOffset + align(6 + 8 * n)) / frameSize)
    }

    /// Zeroed ring memory for `size` descriptors (a power of two, at most
    /// 32768). nil without memory.
    static func allocate(index: UInt16, size: Int) -> VirtQueue? {
        guard size > 0, size <= 32768, size & (size - 1) == 0 else { return nil }
        let l = layout(size)
        guard let phys = pmm.allocate(count: l.frames) else { return nil }
        let base = pmm.identity(phys)
        base.initializeMemory(as: UInt8.self, repeating: 0, count: l.frames * frameSize)
        return VirtQueue(index: index, size: size, desc: base, avail: base + 16 * size, used: base + l.usedOffset,
                         phys: phys, frames: l.frames, usedOffset: l.usedOffset)
    }

    /// Give the ring memory back (only once the device no longer owns it:
    /// after a reset, or if it was never enabled).
    func free() { pmm.free(phys, count: frames) }

    var hasUsed: Bool { Machine.dmaLoad16(used + 2) != usedIdx }

    /// Ask the device not to interrupt for this queue (avail flags bit 0), or
    /// to interrupt again.
    func suppressInterrupts(_ suppress: Bool) { Machine.dmaStore16(avail, suppress ? 1 : 0) }

    func setDescriptor(_ i: Int, _ addr: UInt, _ length: Int, _ flags: UInt16, next: Int = 0) {
        let d = desc + 16 * (i & (size - 1))
        d.storeBytes(of: UInt64(addr), toByteOffset: 0, as: UInt64.self)
        d.storeBytes(of: UInt32(truncatingIfNeeded: length), toByteOffset: 8, as: UInt32.self)
        d.storeBytes(of: flags, toByteOffset: 12, as: UInt16.self)
        d.storeBytes(of: UInt16(truncatingIfNeeded: next), toByteOffset: 14, as: UInt16.self)
    }

    /// Publish descriptor `head` (the chain's first descriptor) in the avail ring.
    mutating func publish(_ head: Int) {
        avail.storeBytes(of: UInt16(truncatingIfNeeded: head), toByteOffset: 4 + 2 * (Int(availIdx) & (size - 1)),
                         as: UInt16.self)
        availIdx &+= 1
    }

    /// Make everything published so far visible to the device.
    func commit() {
        Machine.dmaStore16(avail + 2, availIdx)
        Machine.dmaFence()
    }

    /// Tell the device there is new work (after commit).
    func notify() {
        guard let a = notifyAddress else { return }
        Machine.mmioWrite16(a, index)
    }

    /// Next used element (id, length written by the device), if any. Both
    /// are device data: check them before use.
    mutating func popUsed() -> (id: Int, length: Int)? {
        guard hasUsed else { return nil }
        let slot = Int(usedIdx) & (size - 1)
        let id = Int(used.load(fromByteOffset: 4 + 8 * slot, as: UInt32.self))
        let len = Int(used.load(fromByteOffset: 8 + 8 * slot, as: UInt32.self))
        usedIdx &+= 1
        return (id, len)
    }
}
