// T9: SharedArrayBuffer and Atomics in one thread (the Embedded/kernel
// case: one agent, or several agents driven from one thread). Agents on
// threads are covered by the test262 run ($262.agent, jstest262_agent.swift)
// and its runner selftests.

/// Scripts checked plain and under gcEveryAllocation, and 9J fuzz seeds.
let jsSharedMemoryCases: [(String, String)] = [
    ("var a = new Int32Array(new SharedArrayBuffer(8)); Atomics.add(a, 0, 5); Atomics.sub(a, 0, 2); Atomics.or(a, 1, 6); Atomics.and(a, 1, 3); Atomics.xor(a, 1, 1); [Atomics.load(a, 0), a[1], Atomics.exchange(a, 0, 9), Atomics.compareExchange(a, 0, 9, 4), a[0]].join()",
     "3,3,3,9,4"),
    ("var b = new BigInt64Array(new SharedArrayBuffer(16)); Atomics.store(b, 1, -5n); [Atomics.add(b, 1, 2n), b[1], Atomics.compareExchange(b, 1, -3n, 7n), b[1], Atomics.sub(new BigUint64Array(b.buffer), 0, 1n)].join()",
     "-5,-3,-3,7,0"),
    ("var u = new Uint8Array(new SharedArrayBuffer(2)); [Atomics.add(u, 0, 300), u[0], Atomics.store(u, 1, -0), Object.is(Atomics.store(u, 1, -0), 0), Atomics.isLockFree(4), Atomics.isLockFree(3)].join()",
     "0,44,0,true,true,false"),
    ("var s = new SharedArrayBuffer(4, {maxByteLength: 16}); var t = new Uint8Array(s); var f = new Uint8Array(s, 0, 2); s.grow(12); t[11] = 7; [s.byteLength, s.maxByteLength, s.growable, t.length, f.length, t[11], (function () { try { s.grow(8) } catch (e) { return e.name } })(), new SharedArrayBuffer(1).growable].join()",
     "12,16,true,12,2,7,RangeError,false"),
    ("var s = new SharedArrayBuffer(4); new Uint8Array(s).set([1, 2, 3, 4]); var c = s.slice(1, 3); [c instanceof SharedArrayBuffer, Array.from(new Uint8Array(c)).join(' '), Object.prototype.toString.call(s), String(Atomics)].join()",
     "true,2 3,[object SharedArrayBuffer],[object Atomics]"),
    ("var d = new DataView(new SharedArrayBuffer(8)); d.setFloat64(0, 1.5); var a = new Float64Array(d.buffer); [d.getFloat64(0), new Float64Array(new SharedArrayBuffer(8)).length, new Uint8Array(new Int8Array(new SharedArrayBuffer(3))).buffer instanceof ArrayBuffer].join()",
     "1.5,1,true"),
    ("var r = []; function e(f) { try { f(); r.push('none') } catch (x) { r.push(x.name) } } var s = new SharedArrayBuffer(4); e(() => ArrayBuffer.prototype.slice.call(s)); e(() => SharedArrayBuffer.prototype.slice.call(new ArrayBuffer(4))); e(() => Atomics.wait(new Int32Array(s), 0, 0, 0)); e(() => Atomics.wait(new Int32Array(4), 0, 0, 0)); e(() => Atomics.add(new Float32Array(s), 0, 1)); e(() => Atomics.load(new Int32Array(s), 1)); e(() => Atomics.pause(1.5)); e(() => SharedArrayBuffer(1)); r.join()",
     "TypeError,TypeError,TypeError,TypeError,TypeError,RangeError,TypeError,TypeError"),
    ("var a = new Int32Array(new SharedArrayBuffer(8)); var w = Atomics.waitAsync(a, 0, 1); var z = Atomics.waitAsync(a, 0, 0, 0); [w.async, w.value, z.async, z.value, Atomics.waitAsync(a, 0, 0).async, Atomics.notify(a, 0), Atomics.notify(a, 0), Atomics.notify(new Int32Array(4), 0), Atomics.pause()].join()",
     "false,not-equal,false,timed-out,true,1,0,0,"),
    ("var a = new Int32Array(new SharedArrayBuffer(8)); var out = []; Atomics.waitAsync(a, 1, 0).value.then(v => out.push('b' + v)); Atomics.waitAsync(a, 0, 0).value.then(v => out.push('a' + v)); Atomics.notify(a, 0, 1); Atomics.notify(a, 1); Promise.resolve().then(() => out.push('p')); out.length",
     "0"),
]

func jsSharedMemoryTests(_ t: Tests) {
    t.section("T9 shared memory")
    let rt = JSRuntime()
    for stress in [false, true] {
        for (src, want) in jsSharedMemoryCases {
            let realm = rt.makeRealm()
            realm.heap.gcEveryAllocation = stress
            t.equal(realm.evaluateToString(src), want, (stress ? "[gc] " : "") + src)
        }
        // Same-agent notify queues the resolutions in notify order.
        let realm = rt.makeRealm()
        realm.heap.gcEveryAllocation = stress
        _ = realm.evaluateToString(jsSharedMemoryCases[jsSharedMemoryCases.count - 1].0)
        _ = realm.runJobs()
        t.equal(realm.evaluateToString("out.join()"), "p,aok,bok", (stress ? "[gc] " : "") + "waitAsync resolution order")
        t.check(!realm.hasPendingAsyncWaits, "no async waits left")

        // Two agents in one thread: a block handed over, a waitAsync in B
        // notified by A, and a timeout on B's clock.
        let a = rt.makeRealm(), b = rt.makeRealm()
        a.heap.gcEveryAllocation = stress
        b.heap.gcEveryAllocation = stress
        var now = 0.0
        b.agent.clock = { now }
        _ = a.evaluateToString("var sab = new SharedArrayBuffer(8, {maxByteLength: 64}); var ia = new Int32Array(sab)")
        guard case .normal(let sab) = a.evaluate(source: "sab"), let block = a.sharedArrayBufferBlock(sab) else {
            t.check(false, "shared block of a SharedArrayBuffer")
            continue
        }
        t.check(a.sharedArrayBufferBlock(a.global) == nil, "no block for an ordinary object")
        do throws(JSThrow) {
            let sab2 = try b.newSharedArrayBuffer(block)
            b.defineGlobal("sab", sab2)
        } catch {
            t.check(false, "newSharedArrayBuffer")
        }
        _ = b.evaluateToString("var ib = new Int32Array(sab); var got = []; Atomics.waitAsync(ib, 0, 0).value.then(v => got.push(v)); Atomics.waitAsync(ib, 1, 0, 10).value.then(v => got.push(v)); ib[1] = 42; sab.grow(16)")
        t.equal(a.evaluateToString("[ia[1], sab.byteLength, ia.length, Atomics.notify(ia, 0)].join()"), "42,16,4,1", "agent A sees B's write and growth")
        _ = b.runJobs()
        t.equal(b.evaluateToString("got.join()"), "ok", "B's waiter resolved after A's notify")
        t.check(b.nextAsyncWaitDeadline == 10, "B's timeout pending")
        now = 11
        t.check(b.pollAsyncWaits(), "B's timeout fires")
        _ = b.runJobs()
        t.equal(b.evaluateToString("got.join()"), "ok,timed-out", "B's waiter timed out")
        t.check(!b.hasPendingAsyncWaits && b.nextAsyncWaitDeadline == nil, "B has no waits left")
        // Each agent drops its reference when its buffer is collected.
        _ = a.evaluateToString("sab = ia = null")
        a.heap.collectGarbage()
        t.check(a.heap.sharedStores.allSatisfy { $0 == nil }, "A's shared store released")
        t.equal(b.evaluateToString("ib[1]"), "42", "B keeps the block")

        // JSEventLoop settles a waitAsync timeout (single agent).
        let c = rt.makeRealm()
        c.heap.gcEveryAllocation = stress
        var clock = 0.0
        c.agent.clock = { clock }
        let loop = JSEventLoop(realm: c, clock: { clock })
        _ = c.evaluateToString("var r = 'pending'; Atomics.waitAsync(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 50).value.then(v => r = v)")
        t.check(loop.hasPendingWork && loop.nextDeadline() == 50, "event loop waits for the timeout")
        var slept = 0
        loop.runUntilIdle(sleep: { (ms: Int) in slept += ms; clock += Double(ms) })
        t.equal(c.evaluateToString("r"), "timed-out", "event loop resolved the waitAsync")
        t.check(slept == 50, "slept until the timeout", "\(slept)")
    }

    // [[CanBlock]] true with no other agent: a timed wait times out on the
    // clock (spinning, no sleep hook), and the interrupt handler stops an
    // endless one.
    let brt = JSRuntime()
    var calls = 0
    brt.interruptHandler = { _ in calls += 1; return calls > 50 }
    let w = brt.makeRealm()
    w.agent.canBlock = true
    var clk = 0.0
    w.agent.clock = { clk += 1; return clk }
    t.equal(w.evaluateToString("Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 10)"), "timed-out", "blocking wait times out")
    t.equal(w.evaluateToString("var ia = new Int32Array(new SharedArrayBuffer(4)); [Atomics.wait(ia, 0, 1), Atomics.wait(ia, 0, 0, 0)].join()"), "not-equal,timed-out", "wait not-equal / zero timeout")
    w.agent.clock = { 0 }
    t.equal(w.evaluateToString("Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0)"), "terminated: interrupted", "endless wait is interruptible")
    t.check(calls > 50, "interrupt handler ran during the wait")
    calls = -1_000_000
    t.equal(w.evaluateToString("var q = new Int32Array(new SharedArrayBuffer(4)); Atomics.notify(q, 0)"), "0", "realm usable after the interrupted wait")
}
