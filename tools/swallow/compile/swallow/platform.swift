// What the driver (../main.swift) needs of the system, for Wiffer, over libwiffer: the functions of
// ../../silroute/hostfiles, with the same contracts. This folder is the program: like user/<name>/,
// with LIBS and SRCS, but not one of /bin's, so it isn't under user/ (SELF_HOST_ROADMAP.md SH10).

final class HostStream {
    private let file: File
    private var isGood = true

    init?(_ path: String) {
        // Nothing unpacks here.
        guard !path.hasSuffix(".zst"), let f = try? File.open(path) else { return nil }
        file = f
    }

    func read(into buffer: UnsafeMutableRawBufferPointer) -> Int {
        let n = file.read(into: buffer)
        if n < 0 { isGood = false }
        return max(0, n)
    }

    func close() -> Bool { file.close() >= 0 && isGood }
}

func hostReadFile(_ path: String) -> [UInt8]? {
    guard let f = try? File.open(path) else { return nil }
    defer { f.close() }
    guard let info = try? f.stat(), info.size < 4 << 30 else { return nil }
    // One more than its size: then the end shows without another buffer.
    var isGood = true, room = Int(info.size) + 1, out: [UInt8] = []
    while true {
        let part = [UInt8](unsafeUninitializedCapacity: room) { b, n in
            n = 0
            while n < b.count {
                let r = f.read(into: UnsafeMutableRawBufferPointer(rebasing: UnsafeMutableRawBufferPointer(b)[n...]))
                if r < 0 { isGood = false }
                if r <= 0 { break }
                n += r
            }
        }
        if !isGood { return nil }
        let isAll = part.count < room
        if out.isEmpty { out = part } else { out += part }
        if isAll { return out.count < Int(info.size) ? nil : out }
        // It grew in the meantime.
        room = 256 << 10
    }
}

func hostWriteFile(_ path: String, _ bytes: [UInt8]) -> Bool {
    guard let f = try? File.open(path, flags: OpenFlags.write | OpenFlags.create | OpenFlags.truncate) else { return false }
    let n = f.writeAll(bytes)
    return f.close() >= 0 && n == bytes.count
}

/// There is no environment: the driver takes settings as arguments, too.
func hostSetting(_ name: String) -> String? { nil }

/// In steps of 10 ms, and not only this process's time.
func hostMicros() -> Int { Time.now * 1000 }

private var hostFramesAtStart = -1, hostMostFrames = 0, hostAskedAt = -1

/// How much more memory the whole machine uses than at the first call, at most, of all the times it
/// was asked: the kernel doesn't count for a process. Once for each tick of the clock: the driver
/// asks after every pass on every function.
func hostPeakMemory() -> Int {
    let now = Time.now
    if now == hostAskedAt { return hostMostFrames * Memory.pageSize }
    hostAskedAt = now
    var info = SysInfo()
    guard withUnsafeMutablePointer(to: &info, { syscall(SyscallNumber.sysinfo, UInt64(UInt(bitPattern: $0))) }) >= 0 else { return 0 }
    let used = Int(clamping: info.usedFrames)
    if hostFramesAtStart < 0 { hostFramesAtStart = used }
    hostMostFrames = max(hostMostFrames, used - hostFramesAtStart)
    return hostMostFrames * Memory.pageSize
}

/// `print` goes straight to the system.
func hostFlush() {}

/// The program's own stack, which the linker is told the size of (`-z stack-size`, in build.sh and
/// lib/build). What was used of it: the lowest page that isn't zero.
func hostRunWithStack(_ bytes: Int, measured: Bool, _ body: @escaping () -> Void) -> Int? {
    // Linked with less, this ends in a page fault here and not somewhere inside.
    let top = UInt(UserLayout.stackTop), lowest = top - UInt(bytes)
    guard UInt64(bytes) <= UserLayout.maxStackSize, let end = UnsafePointer<UInt>(bitPattern: lowest) else { return nil }
    guard hostPeek(end) == 0 else { return nil }
    body()
    if !measured { return 0 }
    var at = lowest
    while at < top, let p = UnsafePointer<UInt>(bitPattern: at), hostPeek(p) == 0 { at += UInt(MemoryLayout<UInt>.stride) }
    return Int(top - at)
}

@inline(never)
private func hostPeek(_ p: UnsafePointer<UInt>) -> UInt { p.pointee }
