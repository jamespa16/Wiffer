// test262 `$262.agent` (JS_ROADMAP T9): agents for the Atomics tests.
//
// Each `$262.agent.start(source)` is a thread (hosttest/host.h, pthreads)
// with its own JSRuntime and realm: agents share nothing but the
// SharedArrayBuffer blocks the engine hands between them
// (realm.sharedArrayBufferBlock / realm.newSharedArrayBuffer) and this hub,
// whose fields are behind a spin lock (the engine's JSAtomicWord). The main agent's `$262.agent` has
// start, broadcast, getReport, sleep, monotonicNow; a worker's has
// receiveBroadcast, report, leaving, sleep, monotonicNow (INTERPRETING.md).
//
// Workers can block (Atomics.wait); the main agent can when the test has
// CanBlockIsTrue. A worker runs its script, then polls for broadcasts,
// runs its jobs and settles its Atomics.waitAsync waits until the test
// ends: the runner then sets `shutdown`, which every worker's interrupt
// handler returns (a blocked Atomics.wait checks it between 1 ms sleeps),
// and joins the threads, so no agent outlives its test. Broadcast blocks
// until every running worker has taken the message (a worker whose script
// ended without receiveBroadcast, or threw, does not count). Every wait
// here checks the test's budget.

final class JSTest262AgentHub {
    let lockWord = JSAtomicWord()
    let shutdown = JSAtomicWord()
    /// Guarded by lockWord.
    var reports: [String] = []
    var agents: [JSTest262Agent] = []
    var message: JSSharedBlock? = nil
    var messageNumber: Double? = nil
    var generation = 0
    /// Wall-clock deadline (host_wall_millis) for the workers.
    let wallDeadline: Int

    init(wallDeadline: Int) { self.wallDeadline = wallDeadline }

    func lock() { lockWord.lock() }
    func unlock() { lockWord.unlock() }

    var stopping: Bool { shutdown.value != 0 }

    func start(_ source: String) -> Bool {
        let a = JSTest262Agent(hub: self, source: source)
        lock()
        agents.append(a)
        unlock()
        let ctx = Unmanaged.passRetained(a).toOpaque()
        let h = host_thread_start({ (p: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? in
            guard let p = p else { return nil }
            let agent = Unmanaged<JSTest262Agent>.fromOpaque(p).takeRetainedValue()
            agent.run()
            return nil
        }, ctx)
        if h == nil {
            Unmanaged<JSTest262Agent>.fromOpaque(ctx).release()
            lock()
            a.finished = true
            unlock()
            return false
        }
        a.thread = h
        return true
    }

    /// Publish a message; true once every running worker has taken it,
    /// false if `giveUp` said to stop first.
    func broadcast(_ block: JSSharedBlock, _ number: Double?, giveUp: () -> Bool) -> Bool {
        lock()
        message = block
        messageNumber = number
        generation += 1
        let g = generation
        unlock()
        while true {
            lock()
            var waiting = false
            for a in agents where !a.finished && a.received < g { waiting = true }
            unlock()
            if !waiting { return true }
            if giveUp() { return false }
            host_sleep_ms(0.2)
        }
    }

    func takeReport() -> String? {
        lock()
        defer { unlock() }
        return reports.isEmpty ? nil : reports.removeFirst()
    }

    /// End of the test: stop every worker and wait for its thread.
    func stopAll() {
        shutdown.store(1)
        lock()
        let all = agents
        unlock()
        for a in all { host_thread_join(a.thread) }
        lock()
        agents = []
        message = nil
        unlock()
    }
}

final class JSTest262Agent {
    let hub: JSTest262AgentHub
    let source: String
    var thread: UnsafeMutableRawPointer? = nil
    /// Guarded by the hub's lock.
    var received = 0
    var finished = false
    /// Thread-local (only the agent's thread uses them).
    var callback: JSPersistent? = nil

    init(hub: JSTest262AgentHub, source: String) {
        self.hub = hub
        self.source = source
    }

    func markFinished() {
        hub.lock()
        finished = true
        hub.unlock()
    }

    /// The agent thread.
    func run() {
        var lim = JSLimits()
        lim.heapBytes = 64 << 20
        let rt = JSRuntime(limits: lim)
        let hub = self.hub
        rt.interruptHandler = { (realm: JSRealm) -> Bool in hub.stopping || host_wall_millis() > hub.wallDeadline }
        let realm = rt.makeRealm()
        jsTest262AgentHooks(realm, canBlock: true)
        realm.printHandler = { (s: String) in }
        install(realm)
        if case .normal = realm.evaluate(source: Array(source.utf8), name: "<agent>") {} else {
            markFinished()
            return
        }
        _ = realm.runJobs()
        while !hub.stopping {
            var worked = false
            if let cb = callback {
                hub.lock()
                var msg: JSSharedBlock? = nil
                var num: Double? = nil
                if hub.generation > received {
                    received = hub.generation
                    msg = hub.message
                    num = hub.messageNumber
                }
                hub.unlock()
                if let block = msg {
                    worked = true
                    let depth = realm.heap.rootDepth
                    do throws(JSThrow) {
                        let sab = try realm.newSharedArrayBuffer(block)
                        _ = realm.heap.root(sab)
                        _ = try realm.call(realm.heap[cb], this: .undefined, args: [sab, num.map { JSValue.number($0) } ?? .undefined])
                    } catch {
                        if realm.isTerminating { realm.heap.popRoots(to: depth); break }
                    }
                    realm.heap.popRoots(to: depth)
                }
            } else if !realm.hasPendingJobs && !realm.hasPendingAsyncWaits {
                break   // no callback: no message can arrive
            }
            if realm.hasPendingJobs || realm.hasPendingAsyncWaits {
                if realm.pollAsyncWaits() { worked = true }
                if realm.hasPendingJobs { worked = true }
                if case .terminated = realm.runJobs() { break }
            }
            if !worked { host_sleep_ms(0.5) }
        }
        markFinished()
    }

    /// The worker's `$262` (agent: receiveBroadcast, report, leaving,
    /// sleep, monotonicNow).
    func install(_ realm: JSRealm) {
        let heap = realm.heap
        let o = heap.newObject(proto: realm.objectPrototype)
        let r = heap.root(o)
        defer { heap.popRoots(to: r.slot) }
        realm.defineGlobal("$262", o)
        let agent = heap.newObject(proto: realm.objectPrototype)
        realm.defineValue(o, "agent", agent, [.writable, .configurable])
        realm.defineMethod(agent, "receiveBroadcast", length: 1) { [unowned(unsafe) self] (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            guard realm.heap.isCallable(args[0]) else { throw realm.throwTypeError("receiveBroadcast needs a function") }
            if let old = self.callback { realm.heap.release(old) }
            self.callback = realm.heap.retain(args[0])
            return .undefined
        }
        realm.defineMethod(agent, "report", length: 1) { [unowned(unsafe) self] (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let s = realm.heap.swiftString(try realm.toStringValue(args[0]))
            self.hub.lock()
            self.hub.reports.append(s)
            self.hub.unlock()
            return .undefined
        }
        realm.defineMethod(agent, "leaving", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in .undefined }
        jsTest262DefineSleepAndClock(realm, agent) { [unowned(unsafe) self] in self.hub.stopping || host_wall_millis() > self.hub.wallDeadline }
    }
}

/// The wait hooks of an agent: [[CanBlock]], a monotonic clock, sleep.
func jsTest262AgentHooks(_ realm: JSRealm, canBlock: Bool) {
    realm.agent.canBlock = canBlock
    realm.agent.clock = { host_monotonic_ms() }
    realm.agent.sleep = { (ms: Double) in host_sleep_ms(ms) }
    realm.nowMs = {
        var tv = timeval()
        _ = gettimeofday(&tv, nil)
        return Double(tv.tv_sec) * 1000 + Double(tv.tv_usec / 1000)
    }
}

/// `sleep(ms)` and `monotonicNow()` on an agent object; sleep wakes every
/// millisecond to ask `stop` (true: terminate the script).
func jsTest262DefineSleepAndClock(_ realm: JSRealm, _ agent: JSValue, stop: @escaping () -> Bool) {
    realm.defineMethod(agent, "sleep", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let ms = try realm.toNumber(args[0])
        let end = host_monotonic_ms() + (ms.isNaN ? 0 : ms)
        while true {
            let now = host_monotonic_ms()
            if now >= end { break }
            if stop() {
                realm.heap.requestTermination(.interrupted)
                throw JSThrow()
            }
            host_sleep_ms(min(1, end - now))
        }
        return .undefined
    }
    realm.defineMethod(agent, "monotonicNow", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        .number(host_monotonic_ms())
    }
}
