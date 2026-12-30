// Phase 6C2: processes.
//
// A Process is a Task (its thread, `.any` affinity) plus an AddressSpace,
// its memory regions, an output and an exit status. Single-threaded.
//
// - The process table (`processTable`, `nextPID`) is CPU 0 data: it is
//   touched only on CPU 0, through onCPU0 from anywhere else.
// - Life cycle: spawnProcess loads the ELF and builds the stack (on the
//   caller's CPU, into an address space nobody runs yet), registers the
//   process and spawns its thread, whose body (processMain) runs user_run.
//   user_run returns when the process leaves (exit, fault, kill), and
//   processLeave frees the address space, delivers any report, and makes
//   the process a zombie on CPU 0.
// - Parents. `parent` is a pid (0: the kernel). Kernel code that spawns a
//   process and will wait for it (the shell, selftests) names itself the
//   `waiter` task: it is unparked when the process exits, and it reaps the
//   zombie (waitProcess). A zombie with parent 0 and no waiter is reaped at
//   once; a process's children are reparented to 0 when it exits (and
//   reaped if already zombies). 6E adds waitpid for processes.
// - Console and fds (6E): fds 0-2 are a ConsoleFile over the ConsoleChannel
//   the waiting shell pumps (see fileobject.swift and waitProcesses); a
//   process with no channel (a background job) logs to the kernel log.
//   processLeave closes every fd. A process spawned by another (the spawn
//   syscall) has its parent's thread as waiter and is reaped by waitpid.
// - kill sets killRequested and kicks the thread: unparks it if it's
//   blocked, or IPIs the CPU it runs on, so the next return to ring 3
//   leaves instead (userLeavePoint). One spinning in ring 3 on CPU 0 is
//   preempted (6D), so the killer gets to run there too.
// - No reference cycles: the thread and the process point at each other
//   until processLeave breaks both links; parents and children are pids.

enum ExitStatus: Equatable {
    case exited(Int)
    /// Killed by an exception from ring 3 (the vector).
    case faulted(UInt64)
    case killed
}

enum ProcessState: Equatable { case running, zombie }

/// All ConsoleChannel buffers (a short critical section: append or take).
var outputLock = SpinLock()

final class Process {
    let pid: Int
    /// Parent pid; 0 = the kernel. CPU 0.
    var parent: Int
    let name: String
    /// Child pids. CPU 0.
    var children: [Int] = []
    var state = ProcessState.running
    /// Set once, when it starts to leave.
    var status: ExitStatus?
    var space: AddressSpace?
    /// In address order, none overlapping. Neighbours with the same rights are one region (a program
    /// that maps its heap piece by piece has a few, not thousands), so whoever takes a range out
    /// goes through `dropRegions`.
    var regions: [MemoryRegion] = []
    /// Lowest address of the stack's region; stackGuard below it stays free.
    var stackBase = UInt(UserLayout.stackTop - UserLayout.stackSize)
    /// Its thread, until it leaves.
    var thread: Task?
    /// The console of the command line it belongs to (6E): its fds 0-2 by
    /// default, and where a fault report goes. Nil: the kernel log.
    var output: ConsoleChannel?
    /// 6E1: open files, and the working directory (absolute).
    var fds = FdTable()
    var cwd = "/"
    /// Kernel task to unpark at exit (it will reap).
    var waiter: Task?
    var killRequested = false
    /// A fault's one-line report.
    var report: String?
    /// The last demand fault failed for want of memory (the fault report).
    var outOfMemory = false
    /// The last bytes passed to debug_write (selftests).
    var debugBytes: [UInt8] = []
    var entry: UInt64 = 0
    var initialStack: UInt64 = 0
    /// Frames it had mapped, and the CPU it was on, when it left (tests).
    var exitFrames = 0
    var exitCPU = -1

    init(pid: Int, parent: Int, name: String) {
        self.pid = pid
        self.parent = parent
        self.name = name
    }

    /// Record how it ends (the first reason wins) and leave at the next
    /// return to the stub.
    func exit(_ s: ExitStatus) {
        if status == nil { status = s }
    }

    func noteDebug(_ bytes: [UInt8]) {
        debugBytes.append(contentsOf: bytes)
        if debugBytes.count > 256 { debugBytes.removeFirst(debugBytes.count - 256) }
    }

    // MARK: Regions (6C3)

    /// The first region that ends behind `addr`, or how many there are. By halves: every page
    /// fault asks.
    private func firstRegion(endingAfter addr: UInt) -> Int {
        var low = 0, high = regions.count
        while low < high {
            let mid = (low + high) / 2
            if regions[mid].end > addr { high = mid } else { low = mid + 1 }
        }
        return low
    }

    func region(containing addr: UInt) -> Int? {
        let i = firstRegion(endingAfter: addr)
        return i < regions.count && regions[i].start <= addr ? i : nil
    }

    func rangeIsFree(_ start: UInt, _ end: UInt) -> Bool {
        let i = firstRegion(endingAfter: start)
        return end <= stackBase - UInt(UserLayout.stackGuard) && (i == regions.count || regions[i].start >= end)
    }

    /// Add a region in a free range, as part of its neighbours where they have the same rights.
    private func addRegion(_ r: MemoryRegion) {
        let i = firstRegion(endingAfter: r.start)
        let before = i > 0 && regions[i - 1].end == r.start && regions[i - 1].prot == r.prot
        let after = i < regions.count && regions[i].start == r.end && regions[i].prot == r.prot
        if before {
            regions[i - 1].end = after ? regions[i].end : r.end
            if after { regions.remove(at: i) }
        } else if after {
            regions[i].start = r.start
        } else {
            regions.insert(r, at: i)
        }
    }

    /// Take [start, end) out of the regions; its pages are the caller's business.
    func dropRegions(_ start: UInt, _ end: UInt) {
        splitRegions(at: start)
        splitRegions(at: end)
        let first = firstRegion(endingAfter: start)
        var last = first
        while last < regions.count && regions[last].end <= end { last += 1 }
        regions.removeSubrange(first..<last)
    }

    /// A page fault on an absent page: allocate it if a region covers it
    /// and allows the access (bit 1 of the error code: write, bit 4: fetch).
    /// Sets `outOfMemory` if that was refused for want of memory.
    func demandFault(_ addr: UInt, errorCode: UInt64) -> Bool {
        outOfMemory = false
        guard let space, let i = region(containing: addr) else { return false }
        let prot = regions[i].prot
        if errorCode & 2 != 0 && prot & MapProt.write == 0 { return false }
        if errorCode & 16 != 0 && prot & MapProt.exec == 0 { return false }
        let page = addr & ~(pageSize - 1)
        if space.translate(page) != nil { return false } // present: a protection fault
        guard mapZeroed(space, page, pages: 1, flags: regions[i].flags) else {
            outOfMemory = true
            return false
        }
        return true
    }

    /// map(hint, len, prot): a new anonymous region, lazily allocated.
    func mapAnonymous(hint: UInt, length: UInt64, prot: UInt64) -> Int {
        guard length > 0, length <= 1 << 40, prot & ~(MapProt.read | MapProt.write | MapProt.exec) == 0,
              prot & (MapProt.write | MapProt.exec) != MapProt.write | MapProt.exec else { return fail(Errno.EINVAL) }
        guard regions.count < 65536 else { return fail(Errno.ENOMEM) }
        let len = (UInt(length) + pageSize - 1) & ~(pageSize - 1)
        var start: UInt = 0
        if hint != 0 && hint % pageSize == 0 && isUserRange(hint, len) && rangeIsFree(hint, hint + len) {
            start = hint
        } else {
            // First fit from mapBase, over the regions in address order.
            var at = UInt(UserLayout.mapBase)
            var i = firstRegion(endingAfter: at)
            while i < regions.count && regions[i].start < at + len {
                at = max(at, regions[i].end)
                i += 1
            }
            guard isUserRange(at, len), at + len <= stackBase - UInt(UserLayout.stackGuard) else {
                return fail(Errno.ENOMEM)
            }
            start = at
        }
        addRegion(MemoryRegion(start: start, end: start + len, prot: prot | MapProt.read))
        return Int(start)
    }

    /// Split regions so that `addr` is a boundary.
    func splitRegions(at addr: UInt) {
        guard let i = region(containing: addr), regions[i].start != addr else { return }
        var tail = regions[i]
        tail.start = addr
        regions[i].end = addr
        regions.insert(tail, at: i + 1)
    }

    /// unmap(addr, len): drop the regions (and pages) in the range.
    func unmapRange(_ addr: UInt, _ length: UInt64) -> Int {
        guard addr % pageSize == 0, length > 0, length <= 1 << 46 else { return fail(Errno.EINVAL) }
        let end = addr + ((UInt(length) + pageSize - 1) & ~(pageSize - 1))
        guard isUserRange(addr, end - addr), let space else { return fail(Errno.EINVAL) }
        dropRegions(addr, end)
        space.unmap(addr, count: Int((end - addr) / pageSize))
        return 0
    }

    /// protect(addr, len, prot): every page in the range must be in a region.
    func protectRange(_ addr: UInt, _ length: UInt64, prot: UInt64) -> Int {
        guard addr % pageSize == 0, length > 0, length <= 1 << 46,
              prot & ~(MapProt.read | MapProt.write | MapProt.exec) == 0,
              prot & (MapProt.write | MapProt.exec) != MapProt.write | MapProt.exec else { return fail(Errno.EINVAL) }
        let end = addr + ((UInt(length) + pageSize - 1) & ~(pageSize - 1))
        guard isUserRange(addr, end - addr), let space else { return fail(Errno.EINVAL) }
        var at = addr
        for r in regions where r.end > at && r.start <= at { at = r.end; if at >= end { break } }
        guard at >= end else { return fail(Errno.ENOMEM) }
        splitRegions(at: addr)
        splitRegions(at: end)
        for i in regions.indices where regions[i].start >= addr && regions[i].end <= end {
            regions[i].prot = prot | MapProt.read
            space.protect(regions[i].start, count: Int((regions[i].end - regions[i].start) / pageSize),
                          flags: regions[i].flags)
        }
        return 0
    }
}

// MARK: The process table (CPU 0)

var processTable: [Process] = []
var nextPID = 1
/// Processes created and reaped so far.
var processesSpawned = 0
var processesReaped = 0

func findProcess(_ pid: Int) -> Process? { processTable.first { $0.pid == pid } }

/// Remove a zombie from the table. CPU 0.
func reap(_ p: Process) {
    if let i = processTable.firstIndex(where: { $0 === p }) {
        processTable.remove(at: i)
        processesReaped += 1
    }
    if let parent = findProcess(p.parent), let i = parent.children.firstIndex(of: p.pid) {
        parent.children.remove(at: i)
    }
}

/// Print a whole string (no newline added) to the kernel log. CPU 0.
func printRaw(_ text: String) {
    stdoutLock.acquire()
    for b in text.utf8 {
        if b == 0x0A { putc(0x0D) }
        putc(b)
    }
    stdoutLock.release()
}

// MARK: Spawning

/// Start `path` (resolved against `cwd`, from the VFS: rootfs or /disk)
/// with `argv` (argv[0] included). The process is running when this
/// returns. `waiter` (usually the caller) will reap it.
func spawnProcess(path: String, cwd: String = "/", argv: [String], output: ConsoleChannel?, waiter: Task?,
                  affinity: Affinity = .any, stdio: [FileObject?]? = nil) throws(ExecError) -> Process {
    guard let file = onCPU0({ ExecFile.open(path, cwd: cwd) }) else { throw .notFound }
    defer { file.close() }
    guard let space = AddressSpace() else { throw .noMemory }
    let image = try loadELF(file, into: space)
    let sp = try buildInitialStack(space, argv: argv, image: image)
    let name = String(FileSystem.components(path, cwd: cwd).last ?? path)
    return try startProcess(name: name, space: space, image: image, stack: sp,
                            output: output, waiter: waiter, affinity: affinity, cwd: FileSystem.normalize(cwd),
                            stdio: stdio)
}

/// Selftests (6B): run `code` (a few hand-assembled bytes) at
/// UserLayout.imageBase (read + exec), with `data` at imageBase + 4 KiB
/// (read + write) and a normal stack.
func spawnBlob(_ name: String, code: [UInt8], data: [UInt8] = [], output: ConsoleChannel?, waiter: Task?,
               affinity: Affinity = .any) throws(ExecError) -> Process {
    guard let space = AddressSpace() else { throw .noMemory }
    let base = UInt(UserLayout.imageBase)
    let rx = MapProt.read | MapProt.exec, rw = MapProt.read | MapProt.write
    guard code.count <= frameSize, data.count <= frameSize,
          mapZeroed(space, base, pages: 1, flags: regionFlags(rx)),
          mapZeroed(space, base + pageSize, pages: 1, flags: regionFlags(rw)),
          code.withUnsafeBytes({ space.write(base, $0) }), data.withUnsafeBytes({ space.write(base + pageSize, $0) })
    else { throw .noMemory }
    var image = LoadedImage()
    image.entry = UInt64(base)
    image.regions = [MemoryRegion(start: base, end: base + pageSize, prot: rx),
                     MemoryRegion(start: base + pageSize, end: base + 2 * pageSize, prot: rw)]
    let sp = try buildInitialStack(space, argv: [name], image: image)
    return try startProcess(name: name, space: space, image: image, stack: sp,
                            output: output, waiter: waiter, affinity: affinity)
}

func startProcess(name: String, space: AddressSpace, image: LoadedImage, stack: UInt64,
                  output: ConsoleChannel?, waiter: Task?, affinity: Affinity, cwd: String = "/",
                  stdio: [FileObject?]? = nil) throws(ExecError) -> Process {
    let stackRegion = stackRegionFor(image, sp: stack)
    let parentPID = currentProcess()?.pid ?? 0
    let p = onCPU0 { () -> Process in
        let p = Process(pid: nextPID, parent: parentPID, name: name)
        nextPID += 1
        processTable.append(p)
        processesSpawned += 1
        findProcess(parentPID)?.children.append(p.pid)
        return p
    }
    p.space = space
    p.regions = (image.regions + [stackRegion]).sorted { $0.start < $1.start }
    p.stackBase = stackRegion.start
    p.entry = image.entry
    p.initialStack = stack
    p.output = output
    p.waiter = waiter
    p.cwd = cwd
    // fds 0-2: the given objects, else the console (EOF in, log out if it
    // has no pump), else the kernel-log console.
    if let stdio {
        for (i, o) in stdio.enumerated() { if let o { _ = p.fds.set(i, o) } }
    } else {
        let console = ConsoleFile(output ?? ConsoleChannel(reader: nil))
        for i in 0..<3 { _ = p.fds.set(i, console) }
    }
    let thread = spawn(name, affinity: affinity, setup: { t in
        t.process = p
        p.thread = t
    }, { processMain() })
    guard thread != nil else {
        p.fds.closeAll()
        p.space = nil
        onCPU0 { p.state = .zombie; reap(p) }
        throw .noMemory
    }
    return p
}

/// The thread's body. Non-capturing, and no references live across
/// user_run (processEnter and processLeave hold them).
@inline(never)
func processMain() {
    let (rip, rsp, slot) = processEnter()
    // A process killed before its thread first ran never enters ring 3, but
    // it must still leave: become a zombie and wake its waiter (waitpid),
    // or the waiter sleeps forever. Under KVM a parent's kill often wins
    // the race with the child's first run.
    if let slot { user_run(rip, rsp, slot) }
    processLeave()
}

@inline(never)
func processEnter() -> (UInt64, UInt64, UnsafeMutablePointer<UInt64>?) {
    guard let me = scheduler.current, let p = me.process, let space = p.space, p.status == nil,
          !p.killRequested else {
        return (0, 0, nil)
    }
    me.cr3 = space.root
    space.activate()
    return (p.entry, p.initialStack, me.userEntry)
}

/// After user_run returned (or the process never started): tear down,
/// report, become a zombie (CPU 0) and wake the waiter.
@inline(never)
func processLeave() {
    guard let me = scheduler.current, let p = me.process else { return }
    me.userEntry.pointee = 0
    me.cr3 = 0
    enterKernelAddressSpace()
    if p.status == nil { p.status = .killed }
    if p.status == .killed && p.report == nil { p.report = "pid \(p.pid) (\(p.name)): killed" }
    p.exitFrames = p.space?.ownedFrames ?? 0
    p.exitCPU = currentCPU()
    p.regions = []
    p.space = nil // frees its page tables and frames
    p.fds.closeAll() // pipes see their end go; written files reach the disk
    if let r = p.report {
        if let out = p.output {
            out.write(Array((r + "\n").utf8)) { false }
        } else {
            onCPU0 { print(r) }
        }
    }
    onCPU0 {
        p.state = .zombie
        for c in p.children {
            guard let child = findProcess(c) else { continue }
            child.parent = 0
            if child.waiter === me { child.waiter = nil } // this process was its waiter (waitpid)
            if child.state == .zombie && child.waiter == nil { reap(child) }
        }
        p.children = []
        if let w = p.waiter {
            unpark(w)
        } else if findProcess(p.parent) == nil {
            reap(p)
        }
    }
    p.thread = nil
    me.process = nil
}

// MARK: Waiting and killing

/// Block until every process of a command line has exited, then reap them
/// (the caller must be their waiter, on CPU 0). This is the console's pump:
/// on every wakeup it copies the console's output to `sink`, feeds the keys
/// `keys()` returns (and whether the window closed) to the console's line
/// discipline, echoing through `sink`, and kills the processes on Ctrl-C
/// or a close. The console is detached at the end.
///
/// `sink` gets the output in pieces of at most consolePieceBytes that end
/// between characters, with a yield after each: park() returns at once while
/// a program goes on printing, and CPU 0's other tasks need their turn.
func waitProcesses(_ procs: [Process], console: ConsoleChannel?, sink: ([UInt8]) -> Void = { _ in },
                   keys: () -> (keys: [KeyEvent], closed: Bool) = { ([], false) }) -> [ExitStatus] {
    var held: [UInt8] = [] // the start of a character whose end hasn't been written yet
    while true {
        var done = true
        for p in procs where p.state != .zombie { done = false } // before the last take: nothing comes after
        if let console {
            held += console.take()
            var at = 0
            while at < held.count {
                var end = min(at + consolePieceBytes, held.count)
                if end < held.count || !done { end -= unfinishedUTF8(held[at..<end]) }
                if end == at { break }
                sink(Array(held[at..<end]))
                at = end
                yield()
            }
            held.removeFirst(at)
        }
        if done { break }
        let (typed, closed) = keys()
        var interrupt = closed
        for k in typed {
            guard let console else { break }
            let r = console.feed(k)
            if !r.echo.isEmpty { sink(r.echo) }
            if r.interrupt { interrupt = true }
        }
        if interrupt { for p in procs { killProcess(p.pid) } }
        park()
    }
    var out: [ExitStatus] = []
    for p in procs {
        reap(p)
        p.waiter = nil
        p.output = nil
        out.append(p.status ?? .killed)
    }
    console?.detach()
    return out
}

/// Console output between two yields: some 50 lines to draw.
let consolePieceBytes = 4096

/// How many bytes at the end are a character's beginning without its end:
/// 0 to 3. Bytes that can't become a character count as complete.
func unfinishedUTF8(_ bytes: ArraySlice<UInt8>) -> Int {
    for (n, b) in bytes.suffix(3).reversed().enumerated() {
        if b < 0x80 { return 0 }
        if b >= 0xC0 { return n + 1 < (b >= 0xF0 ? 4 : b >= 0xE0 ? 3 : 2) ? n + 1 : 0 }
    }
    return 0
}

/// One process, with `interrupt` polled on every wakeup (true kills it).
func waitProcess(_ p: Process, sink: ([UInt8]) -> Void = { _ in }, interrupt: () -> Bool = { false }) -> ExitStatus {
    let statuses = waitProcesses([p], console: p.output, sink: sink, keys: { ([], interrupt()) })
    return statuses[0]
}

/// Ask a process to exit. False if there's no such running process. CPU 0.
@discardableResult
func killProcess(_ pid: Int) -> Bool {
    guard let p = findProcess(pid), p.state == .running else { return false }
    p.killRequested = true
    if let t = p.thread { kick(t) }
    return true
}

/// Make `task` notice a kill soon: unpark it if blocked, IPI its CPU if
/// it's running elsewhere (the interrupt's return to ring 3 checks).
func kick(_ task: Task) {
    let flags = schedLock.acquireIRQ()
    let running = task.state == .running
    let cpu = task.lastCPU
    // Always leave a wakeup pending, even for a running task: it may be
    // past its killRequested check and about to park (blockingIO, waitpid),
    // and that park must return at once. Without this the kill is lost
    // whenever it lands in that window, which real parallel CPUs (KVM) hit.
    unparkLocked(task)
    schedLock.releaseIRQ(flags)
    if running && cpu >= 0 && cpu != currentCPU() && x2apicEnabled {
        sendIPI(apicID: UInt32(perCPUEntry(cpu).pointee.apicID), vector: Vector.reschedule)
    }
}

// MARK: ps

func psLines() -> [String] {
    var lines = ["  pid  ppid  state    cpu  name"]
    let rows = schedLock.withIRQsOff { () -> [(Process, Int)] in
        processTable.map { ($0, $0.thread?.lastCPU ?? -1) }
    }
    for (p, cpu) in rows {
        let state = p.state == .zombie ? "zombie" : (p.killRequested ? "killing" : "running")
        lines.append(pad("\(p.pid)", 5, left: true) + pad("\(p.parent)", 6, left: true) + "  " + pad(state, 7)
                     + pad(cpu >= 0 ? "\(cpu)" : "-", 5, left: true) + "  " + p.name)
    }
    return lines
}

/// One line for a finished process, or nil when there's nothing to say.
func exitSummary(_ name: String, _ status: ExitStatus) -> String? {
    switch status {
    case .exited(0): return nil
    case .exited(let code): return "\(name): exit status \(code)"
    case .faulted, .killed: return nil // the report already said
    }
}
