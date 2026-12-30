// VK2a: the virtio-gpu control queue (queue 0): requests and responses.
//
// Every command is a request that starts with a virtio_gpu_ctrl_hdr (type,
// flags, fence_id, ctx_id, ring_idx) and gets a response that starts with
// one too. The response type is OK_* (the one the command expects) or
// ERR_*; anything else, a response too short for its type, or a fenced
// command whose response doesn't echo the fence, is a GPUError.
//
// Slots. The queue is split into fixed slots of three descriptors each
// (request, optional extra out buffer, response) and one 4 KiB frame each:
// request bytes in [0, 1024), the response in [1024, 4096). A command that
// needs more than 1 KiB of request (an attach-backing scatter list past 62
// entries; VK3's SUBMIT_3D stream) puts the rest in an extra out buffer the
// caller owns, chained between the two. A 64-entry queue gives 21 slots.
//
// Life of a command:
//   reserve()      a free slot (reaps finished commands first; spins,
//                  bounded, while all slots are in flight)
//   request(slot)  the zeroed request area; header(slot, type:, fence:)
//                  writes the ctrl_hdr (a fence gets the next fence_id)
//   submit(slot, length:, extra:)   chain, publish, commit, notify
//   complete(slot, expect:, minLength:) { response, length in ... }
//                  wait (polled, bounded), check the response, read it,
//                  free the slot
// call(...) does all of it for one command. submit never waits for the
// device, so a caller can have many commands in flight (the scanout's
// present path) and complete them later, in any order.
//
// Locking: gpuControlLock (IRQs off while held, so a future interrupt
// handler can reap) guards the ring and slot states. It's held only to
// reserve, submit, reap and free: never while waiting for the device.
// reap() is the completion path: today waiters call it while they poll;
// VK3 can call it from an MSI-X handler and wake waiters instead.
//
// Device data: used-ring ids must name a slot's head descriptor of a slot
// that's in flight (else counted as strays and ignored), and used lengths
// are capped at the response area. Responses are read only within the
// length the device reported.
//
// Nothing here allocates after init (slot state lives in fixed storage), so
// the compositor's present path can use it.

enum GPUCmd {
    // 2D
    static let getDisplayInfo: UInt32 = 0x0100
    static let resourceCreate2D: UInt32 = 0x0101
    static let resourceUnref: UInt32 = 0x0102
    static let setScanout: UInt32 = 0x0103
    static let resourceFlush: UInt32 = 0x0104
    static let transferToHost2D: UInt32 = 0x0105
    static let resourceAttachBacking: UInt32 = 0x0106
    static let resourceDetachBacking: UInt32 = 0x0107
    static let getCapsetInfo: UInt32 = 0x0108
    static let getCapset: UInt32 = 0x0109
    static let getEDID: UInt32 = 0x010A
    static let resourceAssignUUID: UInt32 = 0x010B
    static let resourceCreateBlob: UInt32 = 0x010C
    static let setScanoutBlob: UInt32 = 0x010D
    // 3D (VK3)
    static let ctxCreate: UInt32 = 0x0200
    static let ctxDestroy: UInt32 = 0x0201
    static let ctxAttachResource: UInt32 = 0x0202
    static let ctxDetachResource: UInt32 = 0x0203
    static let resourceCreate3D: UInt32 = 0x0204
    static let transferToHost3D: UInt32 = 0x0205
    static let transferFromHost3D: UInt32 = 0x0206
    static let submit3D: UInt32 = 0x0207
    static let resourceMapBlob: UInt32 = 0x0208
    static let resourceUnmapBlob: UInt32 = 0x0209
    // Cursor queue
    static let updateCursor: UInt32 = 0x0300
    static let moveCursor: UInt32 = 0x0301
}

enum GPUResp {
    static let okNoData: UInt32 = 0x1100
    static let okDisplayInfo: UInt32 = 0x1101
    static let okCapsetInfo: UInt32 = 0x1102
    static let okCapset: UInt32 = 0x1103
    static let okEDID: UInt32 = 0x1104
    static let okResourceUUID: UInt32 = 0x1105
    static let okMapInfo: UInt32 = 0x1106
    static let errUnspec: UInt32 = 0x1200
    static let errOutOfMemory: UInt32 = 0x1201
    static let errInvalidScanoutID: UInt32 = 0x1202
    static let errInvalidResourceID: UInt32 = 0x1203
    static let errInvalidContextID: UInt32 = 0x1204
    static let errInvalidParameter: UInt32 = 0x1205
}

/// ctrl_hdr flags.
enum GPUFlag {
    static let fence: UInt32 = 1
    /// ring_idx is valid (needs CONTEXT_INIT).
    static let infoRingIdx: UInt32 = 2
}

/// virtio_gpu_formats (the ones we use).
enum GPUFormat {
    static let b8g8r8a8: UInt32 = 1
    static let b8g8r8x8: UInt32 = 2
    static let a8r8g8b8: UInt32 = 3
    static let x8r8g8b8: UInt32 = 4
    static let r8g8b8a8: UInt32 = 67
    static let x8b8g8r8: UInt32 = 68
    static let a8b8g8r8: UInt32 = 121
    static let r8g8b8x8: UInt32 = 134
}

/// What a control command can fail with: the device's ERR_* responses
/// (one case each), a response we didn't expect, or a guest-side problem.
enum GPUError: Error, Equatable {
    case unspecified          // ERR_UNSPEC
    case outOfMemory          // ERR_OUT_OF_MEMORY
    case invalidScanoutID     // ERR_INVALID_SCANOUT_ID
    case invalidResourceID    // ERR_INVALID_RESOURCE_ID
    case invalidContextID     // ERR_INVALID_CONTEXT_ID
    case invalidParameter     // ERR_INVALID_PARAMETER
    case deviceError(UInt32)  // another 0x12xx
    case unexpectedResponse(UInt32)
    /// The device wrote fewer bytes than the response type needs.
    case shortResponse(Int)
    /// A fenced command's response doesn't carry its fence.
    case fenceMismatch
    /// No response in time (the slot stays reserved until one comes).
    case timeout
    /// The request doesn't fit, or an argument is out of range (guest side).
    case badRequest
    case noDevice

    /// The error an ERR_* (or unexpected) response type means.
    static func from(type: UInt32) -> GPUError {
        switch type {
        case GPUResp.errUnspec: return .unspecified
        case GPUResp.errOutOfMemory: return .outOfMemory
        case GPUResp.errInvalidScanoutID: return .invalidScanoutID
        case GPUResp.errInvalidResourceID: return .invalidResourceID
        case GPUResp.errInvalidContextID: return .invalidContextID
        case GPUResp.errInvalidParameter: return .invalidParameter
        default: return type & 0xFF00 == 0x1200 ? .deviceError(type) : .unexpectedResponse(type)
        }
    }

    var name: String {
        switch self {
        case .unspecified: return "ERR_UNSPEC"
        case .outOfMemory: return "ERR_OUT_OF_MEMORY"
        case .invalidScanoutID: return "ERR_INVALID_SCANOUT_ID"
        case .invalidResourceID: return "ERR_INVALID_RESOURCE_ID"
        case .invalidContextID: return "ERR_INVALID_CONTEXT_ID"
        case .invalidParameter: return "ERR_INVALID_PARAMETER"
        case .deviceError(let t): return "device error 0x\(hexDigits(UInt64(t), 4))"
        case .unexpectedResponse(let t): return "unexpected response 0x\(hexDigits(UInt64(t), 4))"
        case .shortResponse(let n): return "short response (\(n) bytes)"
        case .fenceMismatch: return "fence mismatch"
        case .timeout: return "timeout"
        case .badRequest: return "bad request"
        case .noDevice: return "no device"
        }
    }
}

/// How a command is fenced. VK3 adds ctx_id and ring_idx for its contexts.
struct GPUFence {
    var fenced = false
    var ctxID: UInt32 = 0
    /// With CONTEXT_INIT: the context's ring (sets FLAG_INFO_RING_IDX).
    var ringIdx: UInt8? = nil

    static let none = GPUFence()
    static let fence = GPUFence(fenced: true)
}

/// Guards every GPUControlQueue ring and slot-state access (a global: a
/// SpinLock needs a fixed address). Taken with IRQs off.
var gpuControlLock = SpinLock()

/// Byte access to a request or response (little-endian, unaligned is fine
/// on x86).
extension UnsafeMutableRawPointer {
    func gpuPut32(_ off: Int, _ v: UInt32) { storeBytes(of: v, toByteOffset: off, as: UInt32.self) }
    func gpuPut64(_ off: Int, _ v: UInt64) { storeBytes(of: v, toByteOffset: off, as: UInt64.self) }
}

extension UnsafeRawPointer {
    func gpu32(_ off: Int) -> UInt32 { loadUnaligned(fromByteOffset: off, as: UInt32.self) }
    func gpu64(_ off: Int) -> UInt64 { loadUnaligned(fromByteOffset: off, as: UInt64.self) }
}

final class GPUControlQueue {
    static let headerSize = 24
    static let slotBytes = 4096
    static let requestBytes = 1024
    static let responseBytes = slotBytes - requestBytes
    static let descriptorsPerSlot = 3

    enum SlotState: UInt8 {
        case free = 0
        case reserved   // being built
        case inFlight
        case done       // response in, not yet read
        case abandoned  // timed out: free it when the response comes
        case detached   // VK3c: in flight, nobody waits; collectDetached finishes it
        case detachedDone
        case collecting // collectDetached is running its callback
    }

    private(set) var queue: VirtQueue
    let slotCount: Int
    /// slotCount frames, one per slot (identity-mapped: pointer = DMA address).
    let memPhys: UInt
    let mem: UnsafeMutableRawPointer
    /// Per slot, under gpuControlLock. Fixed storage, not Arrays: several
    /// CPUs touch them, and nothing may copy (allocate) on the present path.
    private let state: UnsafeMutablePointer<SlotState>
    private let usedLength: UnsafeMutablePointer<Int>
    /// The fence_id a slot's command carries (0: not fenced).
    private let fenceID: UnsafeMutablePointer<UInt64>
    /// VK3a: a caller-owned response buffer (physical address, bytes) in
    /// place of the slot's 3 KiB area (0: the slot's own).
    private let respPhys: UnsafeMutablePointer<UInt>
    private let respCap: UnsafeMutablePointer<Int>
    private(set) var nextFence: UInt64 = 1
    /// Slots in `.detached` or `.detachedDone` (VK3c fenced submits).
    private(set) var detachedSlots = 0
    /// Counters (diagnostics; `gpu` prints them).
    private(set) var submitted = 0
    private(set) var completed = 0
    private(set) var failures = 0
    private(set) var timeouts = 0
    private(set) var strays = 0

    /// Slots over `queue` (which must not be in use yet). nil without memory.
    init?(queue: VirtQueue) {
        let n = queue.size / GPUControlQueue.descriptorsPerSlot
        guard n >= 1, let phys = pmm.allocate(count: n) else { return nil }
        self.queue = queue
        slotCount = n
        memPhys = phys
        mem = pmm.identity(phys)
        mem.initializeMemory(as: UInt8.self, repeating: 0, count: n * GPUControlQueue.slotBytes)
        state = .allocate(capacity: n)
        state.initialize(repeating: .free, count: n)
        usedLength = .allocate(capacity: n)
        usedLength.initialize(repeating: 0, count: n)
        fenceID = .allocate(capacity: n)
        fenceID.initialize(repeating: 0, count: n)
        respPhys = .allocate(capacity: n)
        respPhys.initialize(repeating: 0, count: n)
        respCap = .allocate(capacity: n)
        respCap.initialize(repeating: GPUControlQueue.responseBytes, count: n)
    }

    private func slotPhys(_ s: Int) -> UInt { memPhys + UInt(s * GPUControlQueue.slotBytes) }

    /// Slot `s`'s request area (1 KiB).
    func request(_ s: Int) -> UnsafeMutableRawPointer { mem + s * GPUControlQueue.slotBytes }

    /// Slot `s`'s response area (or the caller's response buffer).
    func response(_ s: Int) -> UnsafeRawPointer {
        if respPhys[s] != 0 { return UnsafeRawPointer(pmm.identity(respPhys[s])) }
        return UnsafeRawPointer(mem + s * GPUControlQueue.slotBytes + GPUControlQueue.requestBytes)
    }

    /// Commands in flight or finished but not yet read.
    var busySlots: Int {
        let f = gpuControlLock.acquireIRQ()
        defer { gpuControlLock.releaseIRQ(f) }
        var n = 0
        for i in 0..<slotCount where state[i] != .free { n += 1 }
        return n
    }

    // MARK: Reserving and submitting

    /// A free slot with a zeroed request area, or nil if every slot stayed
    /// busy for the whole wait (a stuck device).
    func reserve() -> Int? {
        var w = GPUWait()
        while true {
            let f = gpuControlLock.acquireIRQ()
            reapLocked()
            var found = -1
            for i in 0..<slotCount where state[i] == .free {
                state[i] = .reserved
                found = i
                break
            }
            gpuControlLock.releaseIRQ(f)
            if found >= 0 {
                request(found).initializeMemory(as: UInt8.self, repeating: 0, count: GPUControlQueue.requestBytes)
                return found
            }
            if w.expired() { return nil }
        }
    }

    /// Give back a reserved slot without submitting it.
    func cancel(_ s: Int) {
        let f = gpuControlLock.acquireIRQ()
        if s >= 0 && s < slotCount && state[s] == .reserved { state[s] = .free }
        gpuControlLock.releaseIRQ(f)
    }

    /// Write slot `s`'s ctrl_hdr. A fenced command gets the next fence_id
    /// (and its ctx_id, and ring_idx with FLAG_INFO_RING_IDX).
    func header(_ s: Int, type: UInt32, fence: GPUFence = .none) {
        let r = request(s)
        r.gpuPut32(0, type)
        var flags: UInt32 = 0
        var id: UInt64 = 0
        if fence.fenced {
            flags |= GPUFlag.fence
            let f = gpuControlLock.acquireIRQ()
            id = nextFence
            nextFence &+= 1
            gpuControlLock.releaseIRQ(f)
        }
        if let ring = fence.ringIdx {
            flags |= GPUFlag.infoRingIdx
            r.storeBytes(of: ring, toByteOffset: 20, as: UInt8.self)
        }
        r.gpuPut32(4, flags)
        r.gpuPut64(8, id)
        r.gpuPut32(16, fence.ctxID)
        fenceID[s] = fence.fenced ? id : 0
    }

    /// The fence_id slot `s`'s command carries (0 if not fenced).
    func fence(of s: Int) -> UInt64 { fenceID[s] }

    /// Hand slot `s`'s request (`length` bytes, header included) to the
    /// device, with `extra` (phys, length) chained after it if given.
    /// Doesn't wait.
    /// `response` (phys, bytes, at least a header) replaces the slot's
    /// response area: for responses over 3 KiB (big capsets). The caller
    /// keeps it until the command completes.
    func submit(_ s: Int, length: Int, extra: (phys: UInt, length: Int)? = nil,
                response r: (phys: UInt, length: Int)? = nil) {
        precondition(s >= 0 && s < slotCount && length >= GPUControlQueue.headerSize
                     && length <= GPUControlQueue.requestBytes)
        let base = s * GPUControlQueue.descriptorsPerSlot
        if let r, r.length >= GPUControlQueue.headerSize {
            respPhys[s] = r.phys
            respCap[s] = r.length
        } else {
            respPhys[s] = 0
            respCap[s] = GPUControlQueue.responseBytes
        }
        let resp = response(s)
        // Stale bytes must never pass for this command's response.
        UnsafeMutableRawPointer(mutating: resp).initializeMemory(as: UInt8.self, repeating: 0,
                                                                 count: GPUControlQueue.headerSize)
        let f = gpuControlLock.acquireIRQ()
        if let e = extra {
            queue.setDescriptor(base, slotPhys(s), length, VirtqDesc.next, next: base + 1)
            queue.setDescriptor(base + 1, e.phys, e.length, VirtqDesc.next, next: base + 2)
        } else {
            queue.setDescriptor(base, slotPhys(s), length, VirtqDesc.next, next: base + 2)
        }
        queue.setDescriptor(base + 2, respPhys[s] != 0 ? respPhys[s] : slotPhys(s) + UInt(GPUControlQueue.requestBytes),
                            respCap[s], VirtqDesc.write)
        state[s] = .inFlight
        usedLength[s] = 0
        queue.publish(base)
        queue.commit()
        queue.notify()
        submitted += 1
        gpuControlLock.releaseIRQ(f)
    }

    // MARK: Completion

    /// Take finished commands off the used ring (the completion path).
    func reap() {
        guard queue.hasUsed else { return }
        let f = gpuControlLock.acquireIRQ()
        reapLocked()
        gpuControlLock.releaseIRQ(f)
    }

    private func reapLocked() {
        while let u = queue.popUsed() {
            let s = u.id / GPUControlQueue.descriptorsPerSlot
            guard u.id % GPUControlQueue.descriptorsPerSlot == 0, s < slotCount,
                  state[s] == .inFlight || state[s] == .abandoned || state[s] == .detached else {
                strays += 1
                continue
            }
            if state[s] == .abandoned {
                state[s] = .free
                respPhys[s] = 0
            } else {
                usedLength[s] = min(u.length, respCap[s])
                state[s] = state[s] == .detached ? .detachedDone : .done
            }
            completed += 1
        }
    }

    private func isDone(_ s: Int) -> Bool {
        let f = gpuControlLock.acquireIRQ()
        defer { gpuControlLock.releaseIRQ(f) }
        return state[s] == .done
    }

    /// Wait (polled, bounded) for slot `s`'s response, check it, hand it to
    /// `read` (the response and the length the device wrote), and free the
    /// slot. The response must be `expect` and at least `minLength` bytes;
    /// a fenced command's response must carry FLAG_FENCE and its fence_id.
    /// On timeout the slot is abandoned (freed when the response arrives).
    func complete<R>(_ s: Int, expect: UInt32, minLength: Int = GPUControlQueue.headerSize,
                     read: (UnsafeRawPointer, Int) -> R) throws(GPUError) -> R {
        var w = GPUWait()
        while !isDone(s) {
            reap()
            if isDone(s) { break }
            if w.expired() {
                let f = gpuControlLock.acquireIRQ()
                let late = state[s] == .done
                if !late { state[s] = .abandoned; timeouts += 1 }
                gpuControlLock.releaseIRQ(f)
                if late { break }
                throw .timeout
            }
        }
        defer {
            let f = gpuControlLock.acquireIRQ()
            state[s] = .free
            respPhys[s] = 0
            gpuControlLock.releaseIRQ(f)
        }
        let r = response(s)
        let length = usedLength[s]
        guard length >= GPUControlQueue.headerSize else { failures += 1; throw .shortResponse(length) }
        let type = r.gpu32(0)
        guard type == expect else { failures += 1; throw GPUError.from(type: type) }
        guard length >= minLength else { failures += 1; throw .shortResponse(length) }
        if fenceID[s] != 0 && (r.gpu32(4) & GPUFlag.fence == 0 || r.gpu64(8) != fenceID[s]) {
            failures += 1
            throw .fenceMismatch
        }
        return read(r, length)
    }

    // MARK: Detached commands (VK3c)

    /// Nobody will `complete` slot `s` (submitted): its response is
    /// checked by `collectDetached` once it comes. For fenced commands that
    /// finish whenever the host retires the fence.
    func detach(_ s: Int) {
        let f = gpuControlLock.acquireIRQ()
        if state[s] == .inFlight { state[s] = .detached; detachedSlots += 1 }
        else if state[s] == .done { state[s] = .detachedDone; detachedSlots += 1 }
        gpuControlLock.releaseIRQ(f)
    }

    /// Finish every detached command whose response is in: `body` gets the
    /// slot, the checked result (nil = OK_NODATA with its fence echoed,
    /// else the error), then the slot is freed. Task context only (never
    /// an interrupt): `body` may allocate and take locks. Returns how many.
    @discardableResult
    func collectDetached(_ body: (Int, GPUError?) -> Void) -> Int {
        reap()
        var n = 0
        while true {
            var s = -1
            let f = gpuControlLock.acquireIRQ()
            for i in 0..<slotCount where state[i] == .detachedDone { state[i] = .collecting; s = i; break }
            gpuControlLock.releaseIRQ(f)
            guard s >= 0 else { return n }
            let r = response(s), length = usedLength[s]
            var err: GPUError? = nil
            if length < GPUControlQueue.headerSize {
                err = .shortResponse(length)
            } else if r.gpu32(0) != GPUResp.okNoData {
                err = GPUError.from(type: r.gpu32(0))
            } else if fenceID[s] != 0 && (r.gpu32(4) & GPUFlag.fence == 0 || r.gpu64(8) != fenceID[s]) {
                err = .fenceMismatch
            }
            if err != nil { failures += 1 }
            body(s, err)
            let g = gpuControlLock.acquireIRQ()
            state[s] = .free
            respPhys[s] = 0
            detachedSlots -= 1
            gpuControlLock.releaseIRQ(g)
            n += 1
        }
    }

    /// One command: reserve, `build` the body after the header (returns the
    /// request's total length), submit, complete. `read` gets the response.
    func call<R>(_ type: UInt32, fence: GPUFence = .none, extra: (phys: UInt, length: Int)? = nil,
                 response: (phys: UInt, length: Int)? = nil,
                 expect: UInt32 = GPUResp.okNoData, minLength: Int = GPUControlQueue.headerSize,
                 build: (UnsafeMutableRawPointer) -> Int,
                 read: (UnsafeRawPointer, Int) -> R) throws(GPUError) -> R {
        guard let s = reserve() else { throw .timeout }
        header(s, type: type, fence: fence)
        let length = build(request(s))
        guard length >= GPUControlQueue.headerSize, length <= GPUControlQueue.requestBytes else {
            cancel(s)
            throw .badRequest
        }
        submit(s, length: length, extra: extra, response: response)
        return try complete(s, expect: expect, minLength: minLength, read: read)
    }

    /// A command with an OK_NODATA response.
    func call(_ type: UInt32, fence: GPUFence = .none, extra: (phys: UInt, length: Int)? = nil,
              build: (UnsafeMutableRawPointer) -> Int) throws(GPUError) {
        try call(type, fence: fence, extra: extra, expect: GPUResp.okNoData, build: build) { _, _ in () }
    }
}

/// A bounded poll: ~2 s of timer ticks with interrupts on; with them off
/// (ticks frozen: the exception path) a spin count instead.
struct GPUWait {
    let deadline = ticks + 2 * timerHz
    var spins = 0

    mutating func expired() -> Bool {
        Machine.pause()
        spins += 1
        return interruptsEnabled ? ticks > deadline : spins > 1 << 26
    }
}
