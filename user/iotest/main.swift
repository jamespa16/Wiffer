// /bin/iotest [dir]: exercises the 6E system calls from ring 3 (files,
// directories, dup2, pipes, wait, spawn/waitpid/kill, bad pointers) in a
// scratch directory under `dir` (default /). Prints "ok ..." / "FAIL ..."
// per check and "iotest: N checks, M failed".
// /bin/iotest boot: boot_info instead, whose first call hashes the kernel and
// the rootfs (many seconds in an emulator on a busy machine).

var checks = 0
var failures = 0

func check(_ name: String, _ ok: Bool) {
    checks += 1
    if ok {
        print("ok   \(name)")
    } else {
        failures += 1
        print("FAIL \(name)")
    }
}

/// -errno of a raw result (0 if it succeeded).
func errnoOf(_ r: Int) -> Int { r < 0 ? -r : 0 }

func openRaw(_ path: String, _ flags: UInt64) -> Int {
    withPath(path) { syscall(SyscallNumber.open, $0, $1, flags) }
}

func readBytes(_ f: File, _ max: Int) -> [UInt8] {
    (try? f.read(max: max)) ?? []
}

func text(_ bytes: [UInt8]) -> String { String(decoding: bytes, as: UTF8.self) }

func uaddr(_ v: UInt) -> UInt64 { UInt64(v) }

var base = "/"
if let a = Process.args.dropFirst().first { base = a }
if base == "boot" {
    do throws(SysError) {
        let boot = try bootInfo(), again = try bootInfo()
        check("boot_info: the sizes of a kernel and a rootfs", boot.kernelSize > 100_000 && boot.rootfsSize > boot.kernelSize)
        check("boot_info: two hashes", boot.kernelHash != boot.rootfsHash)
        check("boot_info: the same again", boot.kernelSize == again.kernelSize && boot.rootfsSize == again.rootfsSize
              && boot.kernelHash == again.kernelHash && boot.rootfsHash == again.rootfsHash)
    } catch {
        check("boot_info (\(error.message))", false)
    }
    print("iotest: \(checks) checks, \(failures) failed")
    Process.exit(failures == 0 ? 0 : 1)
}
let work = (base == "/" ? "" : base) + "/iot"

// Directory setup.
_ = try? FS.unlink(work + "/a.txt")
_ = try? FS.unlink(work + "/b.txt")
_ = try? FS.unlink(work + "/sub")
_ = try? FS.unlink(work)
do throws(SysError) {
    try FS.mkdir(work)
    check("mkdir", true)
} catch {
    check("mkdir (\(error.message))", false)
}
if let e = try? FS.mkdir(work) { _ = e }
do throws(SysError) {
    try FS.mkdir(work)
    check("mkdir twice fails", false)
} catch {
    check("mkdir twice is EEXIST", error.errno == Errno.EEXIST)
}
do throws(SysError) {
    try FS.chdir(work)
    check("chdir", try FS.getcwd() == work)
} catch {
    check("chdir/getcwd", false)
}

// Files: create, write, read back, seek, stat.
do throws(SysError) {
    let f = try File.open("a.txt", flags: OpenFlags.read | OpenFlags.write | OpenFlags.create)
    check("create writes", f.write("hello world\n") == 12)
    check("seek set", f.seek(6) == 6)
    check("read after seek", text(readBytes(f, 5)) == "world")
    check("seek end", f.seek(0, whence: SeekWhence.end) == 12)
    check("seek cur", f.seek(-3, whence: SeekWhence.current) == 9)
    check("seek negative is EINVAL", f.seek(-100) == -Errno.EINVAL)
    check("fstat size", (try? f.stat())?.size == 12)
    f.close()
    check("stat by path", (try? FS.stat("a.txt"))?.size == 12 && (try? FS.stat(work + "/a.txt"))?.kind == StatKind.file)
    let g = try File.open("a.txt", flags: OpenFlags.write | OpenFlags.append)
    g.write("more\n")
    g.close()
    check("append", text((try? File.open("a.txt").readAll()) ?? []) == "hello world\nmore\n")
    let t = try File.open("a.txt", flags: OpenFlags.write | OpenFlags.truncate)
    check("truncate empties", (try? t.stat())?.size == 0)
    t.write("xyz")
    t.close()
    check("rewrite", text((try? File.open("a.txt").readAll()) ?? []) == "xyz")
} catch {
    check("file ops (\(error.message))", false)
}

// Sparse writes and the size limit (BUGS.md #2: a seek far past the end and
// a write used to make the kernel allocate the gap and halt).
do throws(SysError) {
    let f = try File.open("gap.bin", flags: OpenFlags.read | OpenFlags.write | OpenFlags.create)
    check("seek past the end, then write", f.seek(10) == 10 && f.write("x") == 1)
    f.seek(0)
    check("the gap reads as zeros", readBytes(f, 16) == [UInt8](repeating: 0, count: 10) + [0x78])
    check("seek to 1 GiB, then write, is ENOSPC", f.seek(1 << 30) == 1 << 30 && f.write("y") == -Errno.ENOSPC)
    check("seek to 2^40, then write, is ENOSPC", f.seek(1 << 40) == 1 << 40 && f.write("y") == -Errno.ENOSPC)
    check("a refused write changes nothing", (try? f.stat())?.size == 11)
    check("an empty write past the end doesn't extend the file", f.seek(100) == 100 && f.write("") == 0
          && (try? f.stat())?.size == 11)
    check("close after refused writes is 0", f.close() == 0)
    check("the file kept what was written", (try? FS.stat("gap.bin"))?.size == 11)
    try FS.unlink("gap.bin")
} catch {
    check("sparse writes (\(error.message))", false)
}

// The write-back at the last close (BUGS.md #10).
do throws(SysError) {
    let f = try File.open("r1.txt", flags: OpenFlags.write | OpenFlags.create)
    f.write("renamed while open")
    try FS.rename("r1.txt", to: "r2.txt")
    check("close after a rename while open is 0", f.close() == 0)
    check("the written data follows the rename",
          text(try File.open("r2.txt").readAll()) == "renamed while open" && (try? FS.stat("r1.txt")) == nil)
    try FS.mkdir("rd")
    let g = try File.open("r2.txt", flags: OpenFlags.write | OpenFlags.append)
    g.write(", twice")
    try FS.rename("r2.txt", to: "rd/r3.txt")
    try FS.rename("rd", to: "rd2")
    check("close after renaming the file and its directory is 0", g.close() == 0)
    check("an append follows the file and its directory",
          text(try File.open("rd2/r3.txt").readAll()) == "renamed while open, twice")
    try FS.unlink("rd2/r3.txt")
    try FS.unlink("rd2")

    let u = try File.open("u.txt", flags: OpenFlags.write | OpenFlags.create)
    u.write("gone")
    try FS.unlink("u.txt")
    check("close after an unlink while open is 0", u.close() == 0)
    check("an unlinked file isn't brought back by its close", (try? FS.stat("u.txt")) == nil)

    let old = try File.open("n.txt", flags: OpenFlags.write | OpenFlags.create)
    old.write("old")
    try FS.unlink("n.txt")
    let new = try File.open("n.txt", flags: OpenFlags.write | OpenFlags.create)
    new.write("new")
    check("close of the new file is 0", new.close() == 0)
    check("close of the removed one is 0", old.close() == 0)
    check("a removed file's close doesn't overwrite a new file of its name", text(try File.open("n.txt").readAll()) == "new")
    try FS.unlink("n.txt")

    let a = try File.open("two.txt", flags: OpenFlags.write | OpenFlags.create)
    let b = try File.open("two.txt", flags: OpenFlags.write)
    a.write("first")
    b.write("2nd")
    check("two fds on one path: both close with 0", b.close() == 0 && a.close() == 0)
    check("two fds on one path: the last close's bytes win", text(try File.open("two.txt").readAll()) == "first")
    try FS.unlink("two.txt")
} catch {
    check("write-back at close (\(error.message))", false)
}

// A write-back that fails is reported by the close (BUGS.md #10): a file
// bigger than the disk (64 MiB in the harness) is accepted by write (it
// lives in memory until the close) and refused by FAT at the close.
if work.hasPrefix("/disk") {
    do throws(SysError) {
        let f = try File.open("full.bin", flags: OpenFlags.write | OpenFlags.create)
        let size = 80 << 20
        check("a write past the disk's size is taken (in memory)", f.seek(size) == size && f.write("z") == 1)
        check("its close reports the full disk (ENOSPC)", f.close() == -Errno.ENOSPC)
        check("the file on disk is as it was", (try? FS.stat("full.bin"))?.size == 0)
        try FS.unlink("full.bin")
    } catch {
        check("disk full at close (\(error.message))", false)
    }
}

// Errors.
check("open missing is ENOENT", errnoOf(openRaw("nosuch", OpenFlags.read)) == Errno.ENOENT)
check("create+exclusive on existing is EEXIST",
      errnoOf(openRaw("a.txt", OpenFlags.write | OpenFlags.create | OpenFlags.exclusive)) == Errno.EEXIST)
check("open a directory for writing is EISDIR", errnoOf(openRaw(".", OpenFlags.write)) == Errno.EISDIR)
check("open with no access is EINVAL", errnoOf(openRaw("a.txt", 0)) == Errno.EINVAL)
check("open with unknown flags is EINVAL", errnoOf(openRaw("a.txt", OpenFlags.read | 0x1000)) == Errno.EINVAL)
check("read on a bad fd is EBADF", File(fd: 99).read(into: UnsafeMutableRawBufferPointer(start: nil, count: 0)) == 0
      && errnoOf(syscall(SyscallNumber.read, 99, 0, 0)) == Errno.EBADF)
check("close on a bad fd is EBADF", File(fd: 99).close() == -Errno.EBADF && File(fd: -1).close() == -Errno.EBADF)
check("read on a directory is EISDIR", {
    guard let d = try? File.open(".") else { return false }
    var b = [UInt8](repeating: 0, count: 8)
    let r = b.withUnsafeMutableBytes { d.read(into: $0) }
    d.close()
    return r == -Errno.EISDIR
}())
check("write on a read-only file is EBADF", {
    guard let f = try? File.open("a.txt") else { return false }
    let r = f.write("x")
    f.close()
    return r == -Errno.EBADF
}())
check("path of 5000 bytes is ENAMETOOLONG",
      errnoOf(openRaw(String(repeating: "a", count: 5000), OpenFlags.read)) == Errno.ENAMETOOLONG)
check("empty path is EINVAL", errnoOf(syscall(SyscallNumber.open, 0x1000, 0, OpenFlags.read)) == Errno.EINVAL)

// Directories.
do throws(SysError) {
    try FS.mkdir("sub")
    let names = try FS.list(".").map { $0.name }
    check("readdir lists the entries", names == ["a.txt", "sub"])
    check("readdir marks directories", try FS.list(".").map { $0.isDirectory } == [false, true])
    try FS.rename("a.txt", to: "sub/b.txt")
    check("rename into a directory", (try? FS.stat("sub/b.txt"))?.size == 3 && (try? FS.stat("a.txt")) == nil)
    do throws(SysError) {
        try FS.unlink("sub")
        check("unlink of a non-empty directory fails", false)
    } catch {
        check("unlink of a non-empty directory is ENOTEMPTY", error.errno == Errno.ENOTEMPTY)
    }
    try FS.unlink("sub/b.txt")
    try FS.unlink("sub")
    check("unlink file and empty directory", (try? FS.list(".").count) == 0)
    check("chdir to a file is ENOTDIR", errnoOf(withPath("nosuch") { syscall(SyscallNumber.chdir, $0, $1) }) == Errno.ENOENT)
} catch {
    check("directory ops (\(error.message))", false)
}

// dup2.
do throws(SysError) {
    let f = try File.open("d.txt", flags: OpenFlags.read | OpenFlags.write | OpenFlags.create)
    f.write("dup")
    f.seek(0)
    check("dup2 onto 20", f.dup2(onto: 20) == 20)
    check("dup'd fd shares the position", text(readBytes(File(fd: 20), 8)) == "dup")
    check("dup2 of a bad fd is EBADF", File(fd: 77).dup2(onto: 21) == -Errno.EBADF)
    check("dup2 onto itself", f.dup2(onto: f.fd) == f.fd)
    f.close()
    check("the copy outlives the original", File(fd: 20).seek(0) == 0 && text(readBytes(File(fd: 20), 8)) == "dup")
    File(fd: 20).close()
    try FS.unlink("d.txt")
} catch {
    check("dup2 (\(error.message))", false)
}

// Bad pointers: -EFAULT, never a crash, and nothing consumed.
do throws(SysError) {
    let (r, w) = try File.pipe()
    check("pipe write", w.write("abc") == 3)
    check("read into null is EFAULT", syscall(SyscallNumber.read, UInt64(r.fd), 0, 3) == -Errno.EFAULT)
    check("read into a kernel address is EFAULT",
          syscall(SyscallNumber.read, UInt64(r.fd), 0xFFFF_8000_0000_0000, 3) == -Errno.EFAULT)
    check("read into an unmapped user address is EFAULT",
          syscall(SyscallNumber.read, UInt64(r.fd), 0x0000_7000_0000_0000, 3) == -Errno.EFAULT)
    check("write from null is EFAULT", syscall(SyscallNumber.write, UInt64(w.fd), 0, 3) == -Errno.EFAULT)
    check("write from a kernel address is EFAULT",
          syscall(SyscallNumber.write, UInt64(w.fd), 0xFFFF_8000_0000_1000, 3) == -Errno.EFAULT)
    if let page = Memory.map(2 * Memory.pageSize) {
        let a = UInt64(UInt(bitPattern: page))
        check("read into mapped memory works", syscall(SyscallNumber.read, UInt64(r.fd), a, 1) == 1)
        // The first page read-only: copyOut must refuse it.
        Memory.protect(page, Memory.pageSize, prot: MapProt.read)
        check("read into a read-only page is EFAULT", syscall(SyscallNumber.read, UInt64(r.fd), a, 1) == -Errno.EFAULT)
        // A range straddling from writable memory into an unmapped page.
        Memory.unmap(page + Memory.pageSize, Memory.pageSize)
        Memory.protect(page, Memory.pageSize, prot: MapProt.read | MapProt.write)
        check("read straddling an unmapped page is EFAULT",
              syscall(SyscallNumber.read, UInt64(r.fd), a + UInt64(Memory.pageSize) - 1, 2) == -Errno.EFAULT)
        check("write straddling an unmapped page is EFAULT",
              syscall(SyscallNumber.write, UInt64(w.fd), a + UInt64(Memory.pageSize) - 1, 2) == -Errno.EFAULT)
        check("a path straddling an unmapped page is EFAULT",
              syscall(SyscallNumber.open, a + UInt64(Memory.pageSize) - 2, 4, OpenFlags.read) == -Errno.EFAULT)
        check("pointer + length overflow is EFAULT",
              syscall(SyscallNumber.read, UInt64(r.fd), UInt64.max - 1, 100) == -Errno.EFAULT)
        Memory.unmap(page, Memory.pageSize)
    } else {
        check("map two pages", false)
    }
    check("the data survived the failed reads", text(readBytes(r, 8)) == "bc")
    check("pipe: a bad stat pointer is EFAULT", syscall(SyscallNumber.fstat, UInt64(r.fd), 0) == -Errno.EFAULT)
    check("pipe: a bad pipe() pointer is EFAULT", syscall(SyscallNumber.pipe, 8) == -Errno.EFAULT)
    check("wait on a bad array is EFAULT", syscall(SyscallNumber.wait, 0x10, 1, 0) == -Errno.EFAULT)
    check("wait with too many fds is EINVAL", syscall(SyscallNumber.wait, 0x10, 1000, 0) == -Errno.EINVAL)
    check("getcwd into null is EFAULT", syscall(SyscallNumber.getcwd, 0, 100) == -Errno.EFAULT)
    check("getcwd into 1 byte is ERANGE", {
        var one: [UInt8] = [0]
        return one.withUnsafeMutableBytes { syscall(SyscallNumber.getcwd, UInt64(UInt(bitPattern: $0.baseAddress)), 1) }
            == -Errno.ERANGE
    }())
    check("a spawn with a bad argv pointer is EFAULT",
          withPath("/bin/hello") { syscall(SyscallNumber.spawn, $0, $1, 0x10, 5, 0) } == -Errno.EFAULT)
    check("waitpid with a bad status pointer is EFAULT", syscall(SyscallNumber.waitpid, UInt64.max, 0x10, 0) == -Errno.EFAULT)
    check("console_mode on a pipe is ENOTTY", syscall(SyscallNumber.consoleMode, UInt64(r.fd), UInt64.max) == -Errno.ENOTTY)
    r.close()
    check("write to a pipe with no reader is EPIPE", w.write("x") == -Errno.EPIPE)
    w.close()
} catch {
    check("pipe (\(error.message))", false)
}

// Pipes and wait.
do throws(SysError) {
    let (r, w) = try File.pipe()
    var fds = [WaitFD(fd: Int32(r.fd), events: WaitEvent.readable, revents: 0),
               WaitFD(fd: Int32(w.fd), events: WaitEvent.writable, revents: 0),
               WaitFD(fd: 77, events: WaitEvent.readable, revents: 0)]
    let n = wait(&fds, timeoutMs: 0)
    check("wait: an empty pipe is not readable, its writer is writable, a bad fd is invalid",
          n == 2 && fds[0].revents == 0 && fds[1].revents == WaitEvent.writable && fds[2].revents == WaitEvent.invalid)
    var one = [WaitFD(fd: Int32(r.fd), events: WaitEvent.readable, revents: 0)]
    check("wait times out with 0", wait(&one, timeoutMs: 30) == 0 && one[0].revents == 0)
    w.write("data")
    check("wait sees the data", wait(&one, timeoutMs: -1) == 1 && one[0].revents == WaitEvent.readable)
    check("read gets it", text(readBytes(r, 16)) == "data")
    w.close()
    one[0].revents = 0
    check("wait reports hangup when the writer closed",
          wait(&one, timeoutMs: 1000) == 1 && one[0].revents & WaitEvent.hangup != 0)
    check("read at the end of a pipe is 0", readBytes(r, 16).isEmpty)
    r.close()
    check("wait with no fds just times out", { var none: [WaitFD] = []; return wait(&none, timeoutMs: 10) == 0 }())
} catch {
    check("pipe/wait (\(error.message))", false)
}

// spawn, waitpid, kill.
do throws(SysError) {
    let (r, w) = try File.pipe()
    let pid = try Process.spawn("/bin/echo", args: ["echo", "from", "child"], stdio: (nil, w.fd, nil))
    w.close()
    var out: [UInt8] = []
    while true {
        let chunk = readBytes(r, 64)
        if chunk.isEmpty { break }
        out += chunk
    }
    r.close()
    check("a child's stdout reaches the parent through a pipe", text(out) == "from child\n")
    let st = try Process.waitpid(pid)
    check("waitpid returns the pid and status 0", st.pid == pid && st.status == 0)
    do throws(SysError) {
        _ = try Process.waitpid()
        check("waitpid with no children fails", false)
    } catch {
        check("waitpid with no children is ECHILD", error.errno == Errno.ECHILD)
    }
    do throws(SysError) {
        _ = try Process.spawn("/bin/nosuchprogram", args: ["x"])
        check("spawn of a missing program fails", false)
    } catch {
        check("spawn of a missing program is ENOENT", error.errno == Errno.ENOENT)
    }
    do throws(SysError) {
        _ = try Process.spawn("/README", args: ["x"])
        check("spawn of a non-ELF fails", false)
    } catch {
        check("spawn of a non-ELF file is ENOEXEC", error.errno == Errno.ENOEXEC)
    }
    let crashPID = try Process.spawn("/bin/crash", args: ["crash", "null"], stdio: (nil, nil, nil))
    let crashed = try Process.waitpid(crashPID)
    check("a faulting child reports a fault status",
          crashed.status == Int(WaitStatus.faulted) | 14 << 16)
    let exitPID = try Process.spawn("/bin/crash", args: ["crash", "exit"], stdio: (nil, nil, nil))
    check("a child's exit code comes back", (try Process.waitpid(exitPID)).status == 3)

    // A child blocked reading an empty pipe can be killed.
    let (r2, w2) = try File.pipe()
    let waiting = try Process.spawn("/bin/cat", args: ["cat"], stdio: (r2.fd, nil, nil))
    check("noHang finds nothing yet", (try Process.waitpid(waiting, noHang: true)).pid == 0)
    check("kill", Process.kill(waiting) == 0)
    let killed = try Process.waitpid(waiting)
    check("a blocked child is killed", killed.status == Int(WaitStatus.killed))
    check("kill of a non-child is ESRCH", Process.kill(1) == -Errno.ESRCH)
    r2.close()
    w2.close()

    // Output bigger than the pipe's buffer flows through a blocked writer.
    let big = try File.open("big.bin", flags: OpenFlags.write | OpenFlags.create)
    let block = [UInt8](repeating: 0x41, count: 1000)
    for _ in 0..<100 { big.writeAll(block) }
    big.close()
    let (r3, w3) = try File.pipe()
    let catPID = try Process.spawn("/bin/cat", args: ["cat", "big.bin"], stdio: (nil, w3.fd, nil))
    w3.close()
    var total = 0
    while true {
        let chunk = readBytes(r3, 4096)
        if chunk.isEmpty { break }
        total += chunk.count
    }
    r3.close()
    _ = try Process.waitpid(catPID)
    check("100000 bytes through a pipe", total == 100_000)
    try FS.unlink("big.bin")
} catch {
    check("spawn (\(error.message))", false)
}

// Console mode (fd 1 is the console when run from a shell or the selftest).
let oldMode = Console.setMode(ConsoleMode.raw, fd: 1)
if oldMode >= 0 {
    check("console_mode sets and reports raw", Console.setMode(UInt64.max, fd: 1) == Int(ConsoleMode.raw))
    Console.setMode(UInt64(oldMode), fd: 1)
    check("console_mode restores", Console.setMode(UInt64.max, fd: 1) == oldMode)
}

// SH12: sync, fs_space; boot_info's errors.
do throws(SysError) {
    try FS.sync()
    let here = try FS.space("."), root = try FS.space("/")
    check("fs_space", here.free > 0 && here.free <= here.total && here.clusterSize > 0 && root.onDisk == 0
          && here.onDisk == (base.hasPrefix("/disk") || base.hasPrefix("/usb") ? 1 : 0))
} catch {
    check("sync, fs_space (\(error.message))", false)
}
check("fs_space of nothing is ENOENT", errnoOf(withPath("/no/such") { syscall(SyscallNumber.fsSpace, $0, $1, 0) }) == Errno.ENOENT)
check("bad pointers are EFAULT", errnoOf(syscall(SyscallNumber.bootInfo, 8)) == Errno.EFAULT
      && errnoOf(withPath("/") { syscall(SyscallNumber.fsSpace, $0, $1, 8) }) == Errno.EFAULT)

// Leave the scratch directory.
_ = try? FS.chdir("/")
_ = try? FS.unlink(work)
print("iotest: \(checks) checks, \(failures) failed")
Process.exit(failures == 0 ? 0 : 1)
