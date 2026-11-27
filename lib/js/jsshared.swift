// Shared memory (JS_ROADMAP T9): SharedArrayBuffer data blocks, real
// atomics on them, the waiter lists of Atomics.wait / waitAsync / notify,
// and the per-agent state that goes with them.
//
// Agents. A JSRealm is one agent (T8): one heap, one VM, one job queue. Two
// agents never share a heap, a Swift object of the engine or a mutable
// global; what they share is a JSSharedBlock, the data block of a
// SharedArrayBuffer. It lives outside every heap and is reference counted
// (a Swift class: Embedded Swift's reference counts are atomic), so each
// agent's SharedArrayBuffer object holds one reference (JSHeap.sharedStores)
// and the block is freed when the last agent's object is swept. An embedder
// moves a block between agents (postMessage, $262.agent.broadcast) with
//     let block = realmA.sharedArrayBufferBlock(sab)      // JSSharedBlock?
//     let sab2 = try realmB.newSharedArrayBuffer(block)    // in agent B
// Agent B runs on its own thread, with its own JSRuntime. The engine starts
// no threads; the host test runner does (pthreads, hosttest/host.h).
//
// The block is allocated at its maximum size up front (maxByteLength for a
// growable SharedArrayBuffer), zeroed, and never moves, so another agent's
// views stay valid while it grows: grow only raises the atomic length.
// Element reads and writes are plain loads and stores (the memory model's
// Unordered); Atomics.* are sequentially consistent compare-exchange
// loops (see below), lock-prefixed instructions on x86-64, also
// freestanding. On an ArrayBuffer (one agent) they are plain reads and
// writes.
//
// Waiting. Each block has a waiter list (FIFO, every byte index in one
// list) behind a spin lock; the lock is held only for list edits and the
// value check of Atomics.wait. A waiter is a JSWaiter whose state turns
// from 0 (waiting) to 1 (notified) under the lock.
//   - Atomics.wait suspends the agent: it polls its waiter, sleeping
//     through `agent.sleep` (the embedder's; without one it spins on the
//     clock), and calls the runtime's interruptHandler between sleeps, so
//     a wait is interruptible and the interrupt budget still bounds it. It
//     needs `agent.canBlock` ([[CanBlock]]; false by default, as on a
//     browser's main thread: Atomics.wait is then a TypeError).
//   - Atomics.waitAsync adds a waiter that resolves a promise. Notify from
//     the same agent queues the resolution at once; from another agent it
//     marks the waiter and bumps the waiting agent's JSAgentSignal. The
//     waiting agent picks both that and timeouts up in its job loop
//     (runJobs checks while async waits are pending) and in
//     `realm.pollAsyncWaits()`, which an embedder calls while
//     `realm.hasPendingAsyncWaits` (JSEventLoop does, using
//     `realm.nextAsyncWaitDeadline` for its sleep).
//
// Embedder hooks (realm.agent, a JSAgentState):
//   canBlock: Bool                    [[CanBlock]] (default false)
//   clock: (() -> Double)?            monotonic milliseconds for wait
//                                     timeouts (default: realm.nowMs)
//   sleep: ((Double) -> Void)?        sleep about that many milliseconds
//                                     (at most 1 ms is asked at a time)

// Atomics are the stdlib's sequentially consistent pointer-sized
// compare-exchange (`lock cmpxchg` on x86-64, also freestanding) on the
// aligned 8-byte word that holds the element; every other operation is a
// compare-exchange loop on that word, so neighbouring bytes written by
// other agents are never lost. (Not Swift Synchronization: importing it
// pulls in a second copy of the Embedded runtime's swift_retain that LLVM
// does not inline, which cost every retain in the engine a call.)

/// Seq-cst compare-exchange of the 8-aligned word at p: the old value
/// (the swap happened iff it equals `expected`).
@inline(__always) func jsCAS64(_ p: UnsafeMutableRawPointer, _ expected: UInt64, _ desired: UInt64) -> UInt64 {
    var e = UnsafeRawPointer(bitPattern: UInt(truncatingIfNeeded: expected))
    _ = _stdlib_atomicCompareExchangeStrongPtr(object: p.assumingMemoryBound(to: Optional<UnsafeRawPointer>.self),
                                               expected: &e, desired: UnsafeRawPointer(bitPattern: UInt(truncatingIfNeeded: desired)))
    return UInt64(UInt(bitPattern: e))
}

/// Seq-cst load of the 8-aligned word at p.
@inline(__always) func jsLoad64(_ p: UnsafeMutableRawPointer) -> UInt64 { jsCAS64(p, 0, 0) }

/// One atomic 64-bit word in its own memory (a lock, a flag, a counter).
final class JSAtomicWord {
    let p: UnsafeMutableRawPointer
    init(_ v: Int = 0) {
        p = UnsafeMutableRawPointer.allocate(byteCount: 8, alignment: 8)
        p.storeBytes(of: UInt64(bitPattern: Int64(v)), as: UInt64.self)
    }
    deinit { p.deallocate() }
    var value: Int { Int(Int64(bitPattern: jsLoad64(p))) }
    /// Compare-exchange: true if it was `expected` (and is now `desired`).
    @discardableResult
    func cas(_ expected: Int, _ desired: Int) -> Bool {
        jsCAS64(p, UInt64(bitPattern: Int64(expected)), UInt64(bitPattern: Int64(desired))) == UInt64(bitPattern: Int64(expected))
    }
    func store(_ v: Int) { _ = exchange(v) }
    /// Store v; the old value.
    @discardableResult
    func exchange(_ v: Int) -> Int {
        var cur = jsLoad64(p)
        while true {
            let seen = jsCAS64(p, cur, UInt64(bitPattern: Int64(v)))
            if seen == cur { return Int(Int64(bitPattern: cur)) }
            cur = seen
        }
    }
    func add(_ n: Int) {
        var cur = jsLoad64(p)
        while true {
            let seen = jsCAS64(p, cur, cur &+ UInt64(bitPattern: Int64(n)))
            if seen == cur { return }
            cur = seen
        }
    }
    /// A spin lock on the word (0 free, 1 held).
    func lock() {
        while !cas(0, 1) {}
    }
    func unlock() { store(0) }
}

/// A SharedArrayBuffer's data block, shared by every agent that holds it.
public final class JSSharedBlock {
    let data: UnsafeMutableRawPointer
    /// Bytes allocated: the maximum byte length (the byte length when not
    /// growable). The allocation is rounded up to 8 bytes, so an element's
    /// whole aligned word is always inside it.
    public let capacity: Int
    public let growable: Bool
    /// The byte length of a block that cannot grow.
    let fixedLength: Int
    let lengthWord: JSAtomicWord
    let lockWord = JSAtomicWord()
    /// Guarded by lockWord.
    var waiters: [JSWaiter] = []

    /// A zeroed block of `length` bytes that can grow to `capacity`.
    init(length: Int, capacity: Int, growable: Bool) {
        self.capacity = max(capacity, length)
        self.growable = growable
        fixedLength = length
        let bytes = (max(self.capacity, 8) + 7) & ~7
        data = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16)
        data.initializeMemory(as: UInt8.self, repeating: 0, count: bytes)
        lengthWord = JSAtomicWord(length)
    }

    deinit { data.deallocate() }

    /// The current byte length (ArrayBufferByteLength, seq-cst).
    public var byteLength: Int { growable ? lengthWord.value : fixedLength }

    /// Raise the byte length to n (SharedArrayBuffer.prototype.grow's
    /// loop): false if n is below the current length or past capacity.
    func grow(to n: Int) -> Bool {
        while true {
            let cur = lengthWord.value
            if n == cur { return true }
            if n < cur || n > capacity { return false }
            if lengthWord.cas(cur, n) { return true }
        }
    }

    func lock() { lockWord.lock() }
    func unlock() { lockWord.unlock() }

    /// Remove w if it is still listed (under the lock). True if it was.
    func removeWaiterLocked(_ w: JSWaiter) -> Bool {
        for i in 0..<waiters.count where waiters[i] === w {
            waiters.remove(at: i)
            return true
        }
        return false
    }

    /// RemoveWaiters + NotifyWaiter for up to `count` waiters on byteIndex,
    /// in FIFO order (under the lock). Returns them, already marked.
    func notifyLocked(_ byteIndex: Int, _ count: Double) -> [JSWaiter] {
        var out: [JSWaiter] = []
        var i = 0
        while i < waiters.count && Double(out.count) < count {
            let w = waiters[i]
            if w.byteIndex == byteIndex {
                waiters.remove(at: i)
                w.state.store(1)
                out.append(w)
            } else {
                i += 1
            }
        }
        return out
    }
}

/// Per-agent wake-up word: other agents bump it when they notify one of
/// this agent's async waiters.
final class JSAgentSignal {
    let pending = JSAtomicWord()
    func wake() { pending.add(1) }
}

/// A Waiter Record.
final class JSWaiter {
    let byteIndex: Int
    let signal: JSAgentSignal
    let isAsync: Bool
    /// 0 waiting, 1 notified (set under the block's lock).
    let state = JSAtomicWord()
    init(byteIndex: Int, signal: JSAgentSignal, isAsync: Bool) {
        self.byteIndex = byteIndex
        self.signal = signal
        self.isAsync = isAsync
    }
}

/// One pending Atomics.waitAsync of this agent.
struct JSAsyncWait {
    var waiter: JSWaiter
    var block: JSSharedBlock
    var promise: JSPersistent
    /// Clock milliseconds; .infinity for none.
    var deadline: Double
}

/// Agent-level state of shared memory (realm.agent).
public final class JSAgentState {
    /// [[CanBlock]]: whether Atomics.wait may suspend this agent.
    public var canBlock = false
    /// Monotonic milliseconds for wait timeouts (nil: realm.nowMs).
    public var clock: (() -> Double)? = nil
    /// Sleep about that many milliseconds (nil: a wait spins on the clock).
    public var sleep: ((Double) -> Void)? = nil
    let signal = JSAgentSignal()
    var asyncWaits: [JSAsyncWait] = []
    /// Job-loop iterations since the last timeout check.
    var pollTick = 0
}

// MARK: Atomic operations on element memory

enum JSAtomicOp { case add, sub, and, or, xor, exchange }

/// Atomically replace the element of `size` bytes at p (aligned to size,
/// inside an allocation that covers its aligned word: a JSSharedBlock) by
/// f(old), unless f returns nil. Returns the old element bits. With
/// atomic false (an ArrayBuffer's bytes: one agent only) it is a plain
/// read and write.
@inline(__always) func jsAtomicUpdate(_ p: UnsafeMutableRawPointer, _ size: Int, atomic: Bool, _ f: (UInt64) -> UInt64?) -> UInt64 {
    if !atomic {
        var old: UInt64 = 0
        var j = size - 1
        while j >= 0 { old = (old << 8) | UInt64(p.load(fromByteOffset: j, as: UInt8.self)); j -= 1 }
        if var nv = f(old) {
            for k in 0..<size { p.storeBytes(of: UInt8(truncatingIfNeeded: nv), toByteOffset: k, as: UInt8.self); nv >>= 8 }
        }
        return old
    }
    let addr = UInt(bitPattern: p)
    let word = UnsafeMutableRawPointer(bitPattern: addr & ~7).unsafelyUnwrapped
    let shift = UInt64((addr & 7) * 8)
    let mask: UInt64 = size >= 8 ? ~0 : (1 << UInt64(size * 8)) - 1
    var cur = jsLoad64(word)
    while true {
        let old = (cur >> shift) & mask
        guard let nv = f(old) else { return old }
        let next = (cur & ~(mask << shift)) | ((nv & mask) << shift)
        let seen = jsCAS64(word, cur, next)
        if seen == cur { return old }
        cur = seen
    }
}

func jsAtomicLoad(_ p: UnsafeMutableRawPointer, _ size: Int, atomic: Bool = true) -> UInt64 {
    jsAtomicUpdate(p, size, atomic: atomic) { _ in nil }
}

func jsAtomicStore(_ p: UnsafeMutableRawPointer, _ size: Int, _ v: UInt64, atomic: Bool = true) {
    _ = jsAtomicUpdate(p, size, atomic: atomic) { _ in v }
}

/// Compare-exchange of the raw element bits; returns the old bits.
func jsAtomicCAS(_ p: UnsafeMutableRawPointer, _ size: Int, _ expected: UInt64, _ desired: UInt64, atomic: Bool = true) -> UInt64 {
    let mask: UInt64 = size >= 8 ? ~0 : (1 << UInt64(size * 8)) - 1
    return jsAtomicUpdate(p, size, atomic: atomic) { old in old == expected & mask ? desired : nil }
}

/// Read-modify-write of the raw element bits; returns the old bits.
func jsAtomicRMW(_ p: UnsafeMutableRawPointer, _ size: Int, _ op: JSAtomicOp, _ v: UInt64, atomic: Bool = true) -> UInt64 {
    jsAtomicUpdate(p, size, atomic: atomic) { old in
        switch op {
        case .add: return old &+ v
        case .sub: return old &- v
        case .and: return old & v
        case .or: return old | v
        case .xor: return old ^ v
        case .exchange: return v
        }
    }
}

// MARK: Heap level: shared stores

extension JSHeap {
    /// Store ids at or past this are SharedArrayBuffer blocks
    /// (sharedStores[id - sharedStoreBase]); below it, byteStores.
    static let sharedStoreBase = 1 << 40

    /// Register a shared block as a store: the buffer's internalInt
    /// (-(index + 1)), or 0 if refused (heap cap: termination).
    func newSharedStore(_ block: JSSharedBlock) -> Int64 {
        guard beforeAllocation(block.capacity + 64, .undefined, .undefined) else { return 0 }
        if let f = sharedStoreFree.popLast() { sharedStores[f] = block; return -Int64(f + 1) }
        sharedStores.append(block)
        return -Int64(sharedStores.count)
    }

    /// The block of a store id, if it is shared.
    @inline(__always) func sharedBlock(store st: Int) -> JSSharedBlock? {
        let k = st - JSHeap.sharedStoreBase
        return k >= 0 && k < sharedStores.count ? sharedStores[k] : nil
    }

    /// IsSharedArrayBuffer.
    public func isSharedBuffer(_ buf: JSValue) -> Bool {
        guard let b = objectIndex(buf), objects[b].kind == .arrayBuffer else { return false }
        return objects[b].internalInt < 0
    }

    /// The data block of a SharedArrayBuffer.
    func sharedBlock(ofBuffer buf: JSValue) -> JSSharedBlock? {
        guard let b = objectIndex(buf), objects[b].kind == .arrayBuffer, objects[b].internalInt < 0 else { return nil }
        let k = Int(-objects[b].internalInt) - 1
        return k < sharedStores.count ? sharedStores[k] : nil
    }
}

// MARK: Realm level: embedding API and waiting

extension JSRealm {
    /// The data block of a SharedArrayBuffer (nil for anything else), to
    /// hand to another agent.
    public func sharedArrayBufferBlock(_ buf: JSValue) -> JSSharedBlock? { heap.sharedBlock(ofBuffer: buf) }

    /// A SharedArrayBuffer of this agent over an existing block.
    public func newSharedArrayBuffer(_ block: JSSharedBlock) throws(JSThrow) -> JSValue {
        try makeSharedArrayBuffer(proto: intrinsic(.sharedArrayBufferPrototype), block: block)
    }

    func makeSharedArrayBuffer(proto: JSValue, block: JSSharedBlock) throws(JSThrow) -> JSValue {
        let r = heap.root(proto)
        defer { heap.popRoots(to: r.slot) }
        let o = heap.newObject(proto: proto, kind: .arrayBuffer)
        guard heap.kind(o) == .arrayBuffer else { throw JSThrow() }
        _ = heap.root(o)
        let st = heap.newSharedStore(block)
        if st == 0 { throw JSThrow() }
        heap.setInternalInt(o, st)
        heap.setSlots(o, [block.growable ? JSValue.number(block.capacity) : .undefined])
        return o
    }

    /// The agent clock (monotonic milliseconds).
    func agentNow() -> Double {
        if let c = agent.clock { return c() }
        return nowMs?() ?? 0
    }

    /// SuspendThisAgent for a sync waiter already in block's list (the lock
    /// is not held). True if notified, false on timeout. Polls the waiter,
    /// sleeping at most 1 ms at a time, and runs the interrupt handler in
    /// between: a termination removes the waiter and throws.
    func atomicsSuspend(_ block: JSSharedBlock, _ w: JSWaiter, timeout t: Double) throws(JSThrow) -> Bool {
        let deadline = t.isInfinite ? Double.infinity : agentNow() + t
        while w.state.value == 0 {
            let now = agentNow()
            if now >= deadline {
                block.lock()
                let removed = block.removeWaiterLocked(w)
                block.unlock()
                return !removed
            }
            var stop = heap.termination != nil
            if !stop, let h = runtime.interruptHandler, h(self) {
                heap.requestTermination(.interrupted)
                stop = true
            }
            if stop {
                block.lock()
                _ = block.removeWaiterLocked(w)
                block.unlock()
                throw JSThrow()
            }
            if let s = agent.sleep { s(min(1.0, deadline - now)) }
        }
        return true
    }

    // MARK: Async waits (public API)

    /// Atomics.waitAsync promises of this agent that are still pending.
    public var hasPendingAsyncWaits: Bool { !agent.asyncWaits.isEmpty }

    /// The earliest timeout of a pending async wait (agent clock ms), or
    /// nil (none pending, or none with a timeout).
    public var nextAsyncWaitDeadline: Double? {
        var d: Double? = nil
        for w in agent.asyncWaits where w.deadline.isFinite { d = min(d ?? w.deadline, w.deadline) }
        return d
    }

    /// Queue the resolutions of async waits that were notified or timed
    /// out. True if any were. (The job loop calls this too.)
    @discardableResult
    public func pollAsyncWaits() -> Bool {
        if agent.asyncWaits.isEmpty { return false }
        agent.signal.pending.exchange(0)
        let now = agentNow()
        var any = false
        var i = 0
        while i < agent.asyncWaits.count {
            let aw = agent.asyncWaits[i]
            var result: String? = nil
            if aw.waiter.state.value != 0 {
                result = "ok"
            } else if now >= aw.deadline {
                aw.block.lock()
                let removed = aw.block.removeWaiterLocked(aw.waiter)
                aw.block.unlock()
                result = removed ? "timed-out" : "ok"
            }
            if let r = result {
                agent.asyncWaits.remove(at: i)
                queueAsyncWaitResolution(aw.promise, r)
                any = true
            } else {
                i += 1
            }
        }
        return any
    }

    /// The job loop's check (runJobs, while async waits are pending): a
    /// signal from another agent at once, timeouts every few jobs.
    func pollAsyncWaitsFromJobLoop() {
        agent.pollTick += 1
        if agent.signal.pending.value != 0 || agent.pollTick >= 16 {
            agent.pollTick = 0
            pollAsyncWaits()
        }
    }

    /// EnqueueResolveInAgentJob: a job that resolves the promise with the
    /// result string.
    func queueAsyncWaitResolution(_ p: JSPersistent, _ result: String) {
        enqueueHostJob { (realm: JSRealm) throws(JSThrow) -> Void in
            let promise = realm.heap[p]
            realm.heap.release(p)
            let r = realm.heap.root(promise)
            defer { realm.heap.popRoots(to: r.slot) }
            let v = realm.heap.atom(result)
            _ = realm.heap.root(v)
            try realm.resolvePromise(promise, v)
        }
    }

    /// A notified async waiter of this agent: queue its resolution now.
    func asyncWaiterNotifiedHere(_ w: JSWaiter) {
        for i in 0..<agent.asyncWaits.count where agent.asyncWaits[i].waiter === w {
            let p = agent.asyncWaits[i].promise
            agent.asyncWaits.remove(at: i)
            queueAsyncWaitResolution(p, "ok")
            return
        }
    }
}
