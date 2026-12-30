// Phase 6E selftests: fds, pipes, the console's line discipline, timed
// parks, and the programs (iotest from ring 3, a cat | wc pipeline).

/// "lines words bytes" of `bytes`, as /bin/wc prints them.
func wcLine(_ bytes: [UInt8]) -> String {
    var lines = 0, words = 0
    var inWord = false
    for b in bytes {
        if b == 0x0A { lines += 1 }
        let space = b == 0x20 || b == 0x0A || b == 0x09 || b == 0x0D
        if space { inWord = false } else if !inWord { inWord = true; words += 1 }
    }
    return "\(lines) \(words) \(bytes.count)"
}

func typed(_ text: String) -> [KeyEvent] { text.utf8.map { .char($0) } }

final class Probe: FileObject {
    var closed = 0
    override func lastClose() { closed += 1 }
}

func fileTests(_ t: inout SelfTest) {
    // FileObject references and the fd table.
    let probe = Probe()
    var table = FdTable()
    let fd0 = table.install(probe), fd1 = table.install(probe)
    t.check("6E1: install picks the lowest free fds", fd0 == 0 && fd1 == 1 && probe.fdRefs == 2)
    t.check("6E1: set (dup2) shares the object", table.set(5, probe) && probe.fdRefs == 3 && table.get(5) === probe)
    t.check("6E1: close drops one count each", table.close(0) && table.close(5) && probe.closed == 0 && probe.fdRefs == 1)
    t.check("6E1: the last close runs lastClose once", table.close(1) && probe.closed == 1 && probe.fdRefs == 0)
    t.check("6E1: closing a closed or absent fd fails", !table.close(1) && !table.close(-1) && !table.close(999))
    t.check("6E1: the table refuses fds past the limit",
            !table.set(FdTable.maxFDs, probe) && table.install(probe, from: FdTable.maxFDs) == nil)
    _ = table.set(3, probe)
    table.closeAll()
    t.check("6E1: closeAll closes everything", probe.closed == 2 && table.openCount == 0)

    // Pipes.
    let (r, w) = PipeEnd.make()
    r.addRef()
    w.addRef()
    if case .wouldBlock = r.tryRead(10) {} else { t.check("6E3: an empty pipe would block a reader", false) }
    t.check("6E3: pipe starts writable only", r.ready() == 0 && w.ready() == WaitEvent.writable)
    if case .count(3) = w.tryWrite([1, 2, 3]) {} else { t.check("6E3: pipe write", false) }
    t.check("6E3: pipe is readable after a write", r.ready() == WaitEvent.readable)
    if case .data(let d) = r.tryRead(2), d == [1, 2] {} else { t.check("6E3: pipe read takes what's asked", false) }
    if case .data(let d) = r.tryRead(9), d == [3] {} else { t.check("6E3: pipe read takes the rest", false) }
    var queued = 0
    while case .count(let n) = w.tryWrite([UInt8](repeating: 7, count: 5000)) { queued += n }
    t.check("6E3: a full pipe holds exactly its capacity then blocks", queued == Pipe.capacity && w.ready() == 0)
    if case .data(let d) = r.tryRead(100), d.count == 100 {} else { t.check("6E3: read from a full pipe", false) }
    t.check("6E3: reading makes room", w.ready() == WaitEvent.writable)
    w.dropRef()
    t.check("6E3: closing the writer is a hangup, data first", r.ready() == WaitEvent.readable | WaitEvent.hangup)
    var rest = 0
    while case .data(let d) = r.tryRead(4096), !d.isEmpty { rest += d.count }
    t.check("6E3: the rest is delivered, then end of file", rest == Pipe.capacity - 100)
    if case .data(let d) = r.tryRead(10), d.isEmpty {} else { t.check("6E3: end of file is empty data", false) }
    r.dropRef()
    if case .error(let e) = w.tryWrite([1]), e == Errno.EPIPE {} else { t.check("6E3: write with no reader is EPIPE", false) }
    t.check("6E3: pipe ends refuse the wrong direction", {
        let (a, b) = PipeEnd.make()
        if case .error = a.tryWrite([1]), case .error = b.tryRead(1) { return true }
        return false
    }())

    // The console's line discipline.
    let ch = ConsoleChannel(reader: scheduler.current)
    var echo: [UInt8] = []
    for k in typed("abc") + [.char(0x7F)] + typed("d\r") { echo += ch.feed(k).echo }
    t.check("6E2: cooked mode edits the line and echoes", echo == Array("abc".utf8) + [8, 32, 8] + Array("d".utf8) + [10])
    if case .data(let d) = ch.tryRead(100), d == Array("abd\n".utf8) {} else { t.check("6E2: a line is released on Enter", false) }
    if case .wouldBlock = ch.tryRead(100) {} else { t.check("6E2: no line, no data", false) }
    _ = ch.feed(.char(0x78))
    t.check("6E2: an unfinished line isn't readable", !ch.readReady())
    _ = ch.feed(.char(0x15))
    _ = ch.feed(.char(0x04))
    if case .data(let d) = ch.tryRead(100), d.isEmpty {} else { t.check("6E2: Ctrl-D on an empty line is end of file", false) }
    var typedAhead = ch.feed(.char(0x61)).echo
    typedAhead += ch.feed(.char(0x0D)).echo + ch.feed(.char(0x62)).echo + ch.feed(.char(0x0D)).echo
    if case .data(let d) = ch.tryRead(100), d == Array("a\n".utf8) {} else { t.check("6E2: one line per read", false) }
    let ctrlC = ch.feed(.char(0x03))
    t.check("6E2: Ctrl-C is an interrupt, echoed ^C", ctrlC.interrupt && ctrlC.echo == Array("^C\n".utf8))
    ch.mode = ConsoleMode.raw
    let rawEcho = ch.feed(.char(0x71)).echo + ch.feed(.left).echo
    if case .data(let d) = ch.tryRead(100), d == [0x62, 0x0A, 0x71, 0x1B, 0x5B, 0x44] {} else { t.check("6E2: raw mode passes keys", false) }
    t.check("6E2: raw mode doesn't echo", rawEcho.isEmpty)
    ch.mode = ConsoleMode.raw | ConsoleMode.passInterrupt
    let passed = ch.feed(.char(0x03))
    t.check("6E2: passInterrupt delivers Ctrl-C as a byte", !passed.interrupt && ch.input == [0x03])
    ch.detach()
    if case .data(let d) = ch.tryRead(1), d == [3] {} else { t.check("6E2: input survives detach", false) }
    if case .data(let d) = ch.tryRead(1), d.isEmpty {} else { t.check("6E2: a detached console reads end of file", false) }

    memoryBudgetTests(&t)
    programTests(&t)
}

/// BUGS.md #2: memory a program sizes stops at the reserve, with an error
/// for the program, instead of running the kernel out of memory.
func memoryBudgetTests(_ t: inout SelfTest) {
    let frames0 = pmm.freeFrames, chunks0 = heap.chunkFrames, splits0 = splitPages
    guard let node = try? vfs.create("/budget.bin") else {
        t.check("budget: a scratch file", false)
        return
    }
    let f = VFSFile(node: node, path: "/budget.bin", read: true, write: true, append: false, truncate: false)
    f.addRef()
    _ = f.seek(maxFileBytes, SeekWhence.set)
    var refused = false
    if case .error(let e) = f.tryWrite([1]), e == Errno.ENOSPC { refused = true }
    t.check("budget: a write ending past maxFileBytes is ENOSPC", refused)

    // Hold frames until only the reserve and 4 more are free.
    let leave = memoryReserveFrames + 4
    var held: [(phys: UInt, count: Int)] = []
    held.reserveCapacity(4096)
    var run = 4096
    while pmm.freeFrames > leave && run > 0 && held.count < 4096 {
        let n = min(run, pmm.freeFrames - leave)
        if let phys = pmm.allocate(count: n) { held.append((phys, n)) } else { run /= 2 }
    }
    t.check("budget: memory held down to the reserve", pmm.freeFrames == leave)
    let gib = (1 << 30) / frameSize
    t.check("budget: one process leaves a quarter to the others, at most 1 GiB",
            frameLimitPerProcess(total: gib, reserve: gib / 16) == gib / 16 * 15 / 4 * 3
                && frameLimitPerProcess(total: 8 * gib, reserve: gib / 2) == gib / 2 * 13
                && frameLimitPerProcess(total: 10, reserve: 2048) == 0 && processFrameLimit <= pmm.totalFrames - memoryReserveFrames)

    t.check("budget: heapCanTake refuses a program-sized request", !heapCanTake(64 * 1024) && heapCanTake(0))
    let small = [UInt8](repeating: 1, count: 8192) // the kernel's own allocations still work
    t.check("budget: kernel allocations still work in the reserve", small.count == 8192)
    _ = f.seek(16 << 20, SeekWhence.set)
    refused = false
    if case .error(let e) = f.tryWrite([1]), e == Errno.ENOMEM { refused = true }
    t.check("budget: a seek 16 MiB past the end and a write is ENOMEM", refused && f.size == 0)
    // (Other tasks may allocate or free a few frames meanwhile: the checks
    // allow for that.)
    if let space = AddressSpace() {
        let mapped = mapZeroed(space, userSpaceStart, pages: 4096, flags: [.user, .write, .noExec])
        t.check("budget: user pages stop at the reserve", !mapped && space.ownedFrames < 64)
    }
    t.check("budget: window buffers stop at the reserve", allocateBuffer(width: 128, height: 128) == nil)
    var entry: FSError? = nil
    do throws(FSError) { try vfs.create("/budget2.bin") } catch { entry = error }
    t.check("budget: a new file is refused (ENOMEM)", entry == .noMemory && !vfs.exists("/budget2.bin"))

    for h in held { pmm.free(h.phys, count: h.count) }
    held = []
    t.check("budget: the file's close has nothing to write back", f.dropRef() == 0 && node.size == 0)
    _ = try? vfs.remove("/budget.bin")
    let leaked = frames0 - pmm.freeFrames - (heap.chunkFrames - chunks0) - (splitPages - splits0)
    if leaked != 0 { print("  budget: \(leaked) frames not back") }
    t.check("budget: the held frames came back", leaked < 64)
}

var ctrlcHelperDone = false
var pumpPeerStop = false, pumpPeerTurns = 0
var ctrlcHelperExited = false

/// Its own function, so that the text is freed before programTests looks for leaks.
@inline(never)
func consolePumpTests(_ t: inout SelfTest, _ me: Task) {
    // A program that prints without a pause: the pump lets others on CPU 0
    // run, and cuts the output between characters.
    t.check("6E2: the unfinished end of UTF-8 text", unfinishedUTF8([0x61]) == 0 && unfinishedUTF8([]) == 0
            && unfinishedUTF8([0x61, 0xC3]) == 1 && unfinishedUTF8([0xC3, 0xA9]) == 0 && unfinishedUTF8([0xE2, 0x82]) == 2
            && unfinishedUTF8([0xF0, 0x9F, 0x98]) == 3 && unfinishedUTF8([0xF0, 0x9F, 0x98, 0x80]) == 0
            && unfinishedUTF8([0x80, 0x80, 0x80]) == 0)
    let unit = Array("\u{20AC}\u{E9}\n".utf8)
    var long: [UInt8] = []
    long.reserveCapacity(40_000 * unit.count)
    for _ in 0..<40_000 { long += unit }
    do throws(ExecError) {
        t.check("6E2: a file with 240 KB of text", (try? vfs.write("/pump.txt", long)) != nil)
        defer { _ = try? vfs.remove("/pump.txt") }
        pumpPeerStop = false
        pumpPeerTurns = 0
        let channel = ConsoleChannel(reader: me)
        let p = try spawnProcess(path: "/bin/cat", argv: ["cat", "/pump.txt"], output: channel, waiter: me)
        spawn("pump-peer", affinity: .cpu(0), { while !pumpPeerStop { pumpPeerTurns += 1; yield() }; pumpPeerStop = false })
        yield()
        var bytes: [UInt8] = [], largest = 0, whole = true, turns = 0, starved = 0
        let s = waitProcesses([p], console: channel, sink: {
            bytes += $0
            largest = max(largest, $0.count)
            if $0[0] & 0xC0 == 0x80 || unfinishedUTF8($0[...]) != 0 { whole = false }
            if pumpPeerTurns == turns { starved += 1 }
            turns = pumpPeerTurns
        })
        pumpPeerStop = true
        while pumpPeerStop { yield() }
        t.check("6E2: 240 KB of output arrive whole", s[0] == .exited(0) && bytes == long)
        t.check("6E2: in pieces that end between characters", largest <= consolePieceBytes && whole)
        t.check("6E2: other tasks run between the pieces", starved == 0)
    } catch {
        t.check("6E2: a program that prints a lot spawns", false)
    }
}

func programTests(_ t: inout SelfTest) {
    guard let me = scheduler.current, (try? vfs.lookup("/bin/iotest")) != nil else {
        t.check("6E: /bin/iotest in the rootfs", false)
        return
    }
    _ = runProgramForTest(["hello"])
    let frames = pmm.freeFrames, splits = splitPages, heap0 = HeapUsage()

    // The syscall surface from ring 3.
    let io = runProgramForTest(["iotest"])
    if io.status != .exited(0) || !has(io.output, " 0 failed") || has(io.output, "FAIL") { print(io.output) }
    t.check("6E1: iotest passes from ring 3 (files, pipes, wait, spawn, bad pointers)",
            io.status == .exited(0) && has(io.output, " 0 failed") && !has(io.output, "FAIL"))
    t.check("6E1: iotest left nothing in the filesystem", (try? vfs.lookup("/iot")) == nil)

    // cat /README | wc: a two-stage pipeline, as the shell builds it.
    let expected = wcLine((try? vfs.read("/README")) ?? [])
    do throws(ExecError) {
        let channel = ConsoleChannel(reader: me)
        let console = ConsoleFile(channel)
        let (pr, pw) = PipeEnd.make()
        pr.addRef()
        pw.addRef()
        let cat = try spawnProcess(path: "/bin/cat", argv: ["cat", "/README"], output: channel, waiter: me,
                                   stdio: [console, pw, console])
        let wc = try spawnProcess(path: "/bin/wc", argv: ["wc"], output: channel, waiter: me, stdio: [pr, console, console])
        pr.dropRef()
        pw.dropRef()
        var bytes: [UInt8] = []
        let statuses = waitProcesses([cat, wc], console: channel, sink: { bytes += $0 })
        t.check("6E3: cat /README | wc counts the file", statuses == [.exited(0), .exited(0)]
                && String(decoding: bytes, as: UTF8.self) == expected + "\n")
    } catch {
        t.check("6E3: cat | wc spawns", false)
    }

    consolePumpTests(&t, me)

    // A program reading the console gets cooked lines; Ctrl-D ends it.
    var echoTest: (String, ExitStatus) = ("", .killed)
    do throws(ExecError) {
        let channel = ConsoleChannel(reader: me)
        let p = try spawnProcess(path: "/bin/cat", argv: ["cat"], output: channel, waiter: me)
        var script: [KeyEvent]? = typed("hi\r") + [.char(0x04)]
        var bytes: [UInt8] = []
        let s = waitProcesses([p], console: channel, sink: { bytes += $0 }, keys: {
            defer { script = nil }
            return (script ?? [], false)
        })
        echoTest = (String(decoding: bytes, as: UTF8.self), s[0])
    } catch {}
    t.check("6E2: cat on the console echoes a typed line and returns it", echoTest.0 == "hi\nhi\n" && echoTest.1 == .exited(0))

    // Ctrl-C kills what's blocked reading the console.
    var interrupted: (String, ExitStatus) = ("", .exited(0))
    do throws(ExecError) {
        let channel = ConsoleChannel(reader: me)
        let p = try spawnProcess(path: "/bin/cat", argv: ["cat"], output: channel, waiter: me)
        var script: [KeyEvent]? = [.char(0x03)]
        var bytes: [UInt8] = []
        let s = waitProcesses([p], console: channel, sink: { bytes += $0 }, keys: {
            defer { script = nil }
            return (script ?? [], false)
        })
        interrupted = (String(decoding: bytes, as: UTF8.self), s[0])
    } catch {}
    t.check("6E2: Ctrl-C kills a program blocked on the console", interrupted.1 == .killed && has(interrupted.0, "^C"))

    // Ctrl-C kills a spinning program (on another CPU: until 6D, nothing
    // interrupts ring 3 on CPU 0).
    if onlineCPUCount() > 1 {
        do throws(ExecError) {
            let channel = ConsoleChannel(reader: me)
            let p = try spawnProcess(path: "/bin/spin", argv: ["spin"], output: channel, waiter: me, affinity: .cpu(1))
            let begin = ticks
            var sent = false
            // Nothing wakes the pump while the spin runs (a real shell is
            // woken by keys): a helper task does it after a while.
            spawn("ctrlc-wake", affinity: .cpu(0), { for _ in 0..<40 where !ctrlcHelperDone { sleepMilliseconds(50); unpark(me) }; ctrlcHelperExited = true })
            let s = waitProcesses([p], console: channel, keys: {
                if ticks - begin >= 10 && (!sent || ticks - begin >= 30) { sent = true; return ([.char(0x03)], false) } // (re-sent once)
                return ([], false)
            })
            ctrlcHelperDone = true
            while !ctrlcHelperExited { yield() }
            t.check("6E2: Ctrl-C kills a spin", s[0] == .killed)
        } catch {
            t.check("6E2: Ctrl-C kills a spin", false)
        }
    }

    t.check("6E: no processes left", processTable.isEmpty)
    let leaked = frames - pmm.freeFrames - (splitPages - splits)
    if leaked != 0 { print("  pmm: \(leaked) frames leaked by the 6E tests") }
    t.check("6E: no frames leaked by files, pipes and programs", leaked == 0)
    // (A scheduler or wait-list array may grow once, first time through: allow a
    // couple of blocks, not a block per run; frames are exact above.)
    let heapNow = HeapUsage()
    if heapNow.blocks > heap0.blocks + 2 { print("  heap: \(heap0.blocks) -> \(heapNow.blocks) blocks") }
    t.check("6E: no heap leaked by files, pipes and programs", heapNow.blocks <= heap0.blocks + 2
            && heapNow.largeFrames == heap0.largeFrames)
}
