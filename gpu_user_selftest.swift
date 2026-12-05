// VK4 selftests: the GPU fd from ring 3 (/bin/gputest). Under run.sh
// --venus: bad arguments, the basic flow, every limit, and a kill with
// blobs mapped and a submit in flight, with the device's contexts, blobs,
// the host-visible region, frames and heap back at their baseline after
// each. Without a 3D virtio-gpu: gpu_open is -ENODEV and the clock runs.

func gpuUserTests(_ t: inout SelfTest) {
    guard (try? vfs.lookup("/bin/gputest")) != nil else {
        t.check("VK4: /bin/gputest is there", false)
        return
    }
    guard let g3 = gpu3D else {
        let r = runProgramForTest(["gputest", "nodev"])
        if r.status != .exited(0) { print(r.output) }
        t.check("VK4: without a 3D GPU gpu_open is ENODEV; clock_ns runs forward", r.status == .exited(0))
        return
    }
    func run(_ mode: String) -> Bool {
        let r = runProgramForTest(["gputest", mode])
        if r.status != .exited(0) { print("  gputest \(mode): \(r.status)\n\(r.output)") }
        return r.status == .exited(0) && has(r.output, "gputest \(mode): ok")
    }
    // Everything back where it was (gpud or the reaper may still be
    // finishing: settle for up to 2 s).
    struct Baseline { var frames: Int; var heap: Int; var region: UInt64; var contexts: Int; var blobs: Int }
    func now() -> Baseline {
        // Frames the heap keeps for its size classes are not a leak (it
        // never gives chunks back): count the rest.
        Baseline(frames: pmm.usedFrames - heap.chunkFrames, heap: heap.bytesInUse, region: g3.regionFreeBytes,
                 contexts: g3.liveContexts, blobs: g3.liveBlobs)
    }
    func back(_ b: Baseline, _ what: String) -> Bool {
        let until = ticks &+ 2 * timerHz
        var n = now()
        while ticks < until {
            g3.collect()
            n = now()
            if n.frames == b.frames && n.heap <= b.heap + 4096 && n.region == b.region && n.contexts == b.contexts
                && n.blobs == b.blobs && gpuFilesOpen == 0 && g3.outstandingFences == 0 { return true }
            _ = sleepMilliseconds(10)
        }
        print("  \(what): frames \(b.frames) -> \(n.frames), heap \(b.heap) -> \(n.heap), region free \(b.region) -> \(n.region), contexts \(b.contexts) -> \(n.contexts), blobs \(b.blobs) -> \(n.blobs), gpu fds \(gpuFilesOpen), fences \(g3.outstandingFences)")
        return false
    }

    // A warm-up run, so one-time growth (process table, caches) is behind us.
    let warm = run("basic")
    let base = now()
    t.check("VK4: bad GPU syscall arguments fail cleanly", run("bad"))
    t.check("VK4: after the bad-argument run everything is freed", back(base, "bad"))
    t.check("VK4: capset, context, submits, fences (blocking, polled, wait), mapped blob from ring 3",
            warm && run("basic"))
    t.check("VK4: after the basic run everything is freed", back(base, "basic"))
    t.check("VK4: each limit: contexts, mapped bytes, submit size, blob count", run("caps"))
    t.check("VK4: closing with 4 contexts and 256 blobs open frees them all", back(base, "caps"))

    // Killed with blobs mapped and a submit in flight.
    guard let me = scheduler.current,
          let p = try? spawnProcess(path: "/bin/gputest", argv: ["gputest", "kill"], output: ConsoleChannel(reader: me),
                                    waiter: me) else {
        t.check("VK4: spawn gputest kill", false)
        return
    }
    let ready = waitFor(10_000, { debugHas(p, "gputest: ready") })
    let during = (g3.liveContexts, g3.liveBlobs, g3.regionFreeBytes)
    killProcess(p.pid)
    let status = waitProcess(p)
    t.check("VK4: a process with a context, mapped blobs and a fenced submit is killed",
            ready && status == .killed && during.0 == base.contexts + 1 && during.1 == base.blobs + 2
                && during.2 < base.region)
    t.check("VK4: after the kill: contexts, blobs, host-visible ranges, frames and heap at baseline",
            back(base, "kill"))
    let c = g3.gpu.control
    t.check("VK4: control queue clean after the ring-3 tests", c.timeouts == 0 && c.strays == 0)
}
