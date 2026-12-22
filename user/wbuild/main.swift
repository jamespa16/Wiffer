// /bin/wbuild: build Wiffer's source tree (the current directory) inside
// Wiffer (SELF_HOST_ROADMAP.md SH12). All of the logic is lib/build; this
// is its BuildHost over libwiffer. The default toolchain is Swallow, which
// isn't in /bin yet (SH10), so for now --dry-run, keys, tar, manifest,
// verify, jobs and install are what works.

final class WifferBuildHost: BuildHost {
    func stat(_ path: String) -> BuildStat? {
        guard let info = try? FS.stat(path) else { return nil }
        switch info.kind {
        case StatKind.file: return BuildStat(kind: .file, size: Int(clamping: info.size))
        case StatKind.directory: return BuildStat(kind: .directory, size: 0)
        default: return BuildStat(kind: .other, size: 0)
        }
    }

    /// No links and no permission bits here.
    func linkStat(_ path: String) -> BuildLinkStat? { nil }

    func list(_ path: String) -> [String]? { (try? FS.list(path))?.map { $0.name } }

    func read(_ path: String) -> [UInt8]? {
        guard let s = stat(path), s.kind == .file, let f = try? File.open(path) else { return nil }
        defer { f.close() }
        var out: [UInt8] = []
        out.reserveCapacity(s.size)
        while true {
            guard let chunk = try? f.read(max: 256 << 10) else { return nil }
            if chunk.isEmpty { return out }
            out += chunk
        }
    }

    func write(_ path: String, _ bytes: [UInt8]) -> Bool {
        guard let f = try? File.open(path, flags: OpenFlags.write | OpenFlags.create | OpenFlags.truncate) else { return false }
        let n = f.writeAll(bytes)
        return f.close() >= 0 && n == bytes.count
    }

    func makeDirectory(_ path: String) -> Bool { (try? FS.mkdir(path)) != nil || isDirectory(path) }

    func removeFile(_ path: String) -> Bool { (try? FS.unlink(path)) != nil || stat(path) == nil }

    func spawn(_ argv: [String], stdout: String, stderr: String) -> Int? {
        guard let name = argv.first else { return nil }
        let flags = OpenFlags.write | OpenFlags.create | OpenFlags.truncate
        guard let out = try? File.open(stdout, flags: flags) else { return nil }
        defer { out.close() }
        var err = out
        if stderr != stdout {
            guard let e = try? File.open(stderr, flags: flags) else { return nil }
            err = e
        }
        defer { if err.fd != out.fd { err.close() } }
        return try? Process.spawn(name.utf8.contains(0x2F) ? name : "/bin/" + name, args: argv, stdio: (nil, out.fd, err.fd))
    }

    func waitAny() -> BuildExit? {
        guard let r = try? Process.waitpid() else { return nil }
        return BuildExit(token: r.pid, status: r.status)
    }

    func milliseconds() -> Int { Time.now }
    func output(_ bytes: [UInt8]) { File.stdout.writeAll(bytes) }
    func errorOutput(_ bytes: [UInt8]) { File.stderr.writeAll(bytes) }

    // Installing.

    var bootDirectory: String? { buildBootDirectory }
    func rename(_ from: String, _ to: String) -> Bool { (try? FS.rename(from, to: to)) != nil }
    func sync() -> Bool { (try? FS.sync()) != nil }
    func freeSpace(_ path: String) -> Int? {
        // RAM (nothing mounted there) isn't a place to install to.
        guard let s = try? FS.space(path), s.onDisk != 0 else { return nil }
        return Int(clamping: s.free)
    }

    func running() -> BuildBootPair? {
        guard let info = try? bootInfo() else { return nil }
        func file(_ size: UInt64, _ hash: (UInt64, UInt64, UInt64, UInt64)) -> BuildBootFile {
            BuildBootFile(size: Int(clamping: size), hash: buildHex(withUnsafeBytes(of: hash) { Array($0) }))
        }
        return BuildBootPair(kernel: file(info.kernelSize, info.kernelHash), rootfs: file(info.rootfsSize, info.rootfsHash))
    }

    /// swiftc, clang and ld.lld never run here.
    func upstream(versions: Bool) -> BuildUpstream? { nil }
}

let host = WifferBuildHost()
var options = BuildOptions(toolset: .swallow)
var info = SysInfo()
if withUnsafeMutablePointer(to: &info, { syscall(SyscallNumber.sysinfo, UInt64(UInt(bitPattern: $0))) }) >= 0,
   info.totalFrames > info.usedFrames {
    // Three quarters of what is free now, for the compilers.
    options.run.memoryMB = max(1, Int(clamping: (info.totalFrames - info.usedFrames) / 256 / 4 * 3))
    options.run.jobs = max(1, min(4, Int(clamping: info.cpuCount)))
}
do throws(BuildError) {
    try options.parse(Array(Process.args.dropFirst()))
} catch {
    host.complain("wbuild: " + error.message + "\n" + buildUsage)
    Process.exit(2)
}
Process.exit(Int32(buildMain(host, options)))
