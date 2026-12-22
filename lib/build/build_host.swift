// lib/build: build.sh's logic in Swift (SELF_HOST_ROADMAP.md SH12). It has no
// I/O of its own: the caller supplies files, child processes and output
// through BuildHost. user/wbuild (Wiffer) and tools/wbuild (the build host)
// are thin drivers around buildMain (build_command.swift).
//
//   build_manifest.swift   LIBS, DEPS, SRCS, USERSRCS, FLAGS: a program's sources
//   build_toolset.swift    the command lines: upstream (what build.sh runs) and Swallow
//   build_graph.swift      the jobs of a build and what each depends on
//   build_key.swift        cache keys (SHA-256)
//   build_schedule.swift   which job may start next
//   build_run.swift        runs the jobs
//   build_ustar.swift      rootfs.tar
//   build_verify.swift     manifests of output hashes
//   build_install.swift    `wbuild install`: the boot partition
//   build_command.swift    the command line

struct BuildError: Error {
    let message: String
}

enum BuildFileKind { case file, directory, other }

struct BuildStat {
    var kind: BuildFileKind
    var size: Int
}

/// lstat: the permission bits, and a symbolic link's target.
struct BuildLinkStat {
    var mode: Int
    var target: String?
}

/// A finished child process. `status` 0 is success; `buildStatusText` words the rest.
struct BuildExit {
    var token: Int
    var status: Int
}

/// What a build asks of the system. Paths are relative to the repository root
/// (the current directory) or absolute.
protocol BuildHost: AnyObject {
    /// Follows symbolic links. nil: nothing there.
    func stat(_ path: String) -> BuildStat?
    /// The entry itself. nil: nothing there, or no such information here.
    func linkStat(_ path: String) -> BuildLinkStat?
    /// The names in a directory (without . and ..), in any order.
    func list(_ path: String) -> [String]?
    func read(_ path: String) -> [UInt8]?
    /// Create or replace a file.
    func write(_ path: String, _ bytes: [UInt8]) -> Bool
    /// One directory; its parent exists. True if it's there afterwards.
    func makeDirectory(_ path: String) -> Bool
    /// Remove a file. True if it's gone afterwards.
    func removeFile(_ path: String) -> Bool
    /// Start a command (argv[0] is looked up where the system keeps its
    /// programs), its output and errors going to files (the same path: one
    /// file). A token for waitAny, or nil if it can't start.
    func spawn(_ argv: [String], stdout: String, stderr: String) -> Int?
    /// Block until any spawned child ends. nil: there are none.
    func waitAny() -> BuildExit?
    /// Monotonic milliseconds.
    func milliseconds() -> Int
    func output(_ bytes: [UInt8])
    func errorOutput(_ bytes: [UInt8])
    /// Where the upstream toolchain is, or nil where it can't run (Wiffer).
    func upstream(versions: Bool) -> BuildUpstream?

    // `wbuild install` only (none of it on the build host).
    /// Where the boot partition is mounted; nil: this system doesn't install.
    var bootDirectory: String? { get }
    /// Rename a file within a directory; false if `to` exists.
    func rename(_ from: String, _ to: String) -> Bool
    /// Everything written so far is on the disk afterwards.
    func sync() -> Bool
    /// Bytes free on the volume of a directory.
    func freeSpace(_ path: String) -> Int?
    /// What the running system was booted from; nil: unknown.
    func running() -> BuildBootPair?
}

extension BuildHost {
    var bootDirectory: String? { nil }
    func rename(_ from: String, _ to: String) -> Bool { false }
    func sync() -> Bool { false }
    func freeSpace(_ path: String) -> Int? { nil }
    func running() -> BuildBootPair? { nil }

    func say(_ line: String) { output(Array((line + "\n").utf8)) }
    func complain(_ line: String) { errorOutput(Array((line + "\n").utf8)) }

    func isFile(_ path: String) -> Bool { stat(path)?.kind == .file }
    func isDirectory(_ path: String) -> Bool { stat(path)?.kind == .directory }

    /// mkdir -p.
    func makeDirectories(_ path: String) throws(BuildError) {
        var at = path.utf8.first == 0x2F ? "/" : ""
        for part in path.split(separator: "/") {
            at += at.isEmpty || at == "/" ? String(part) : "/" + String(part)
            if !isDirectory(at) && !makeDirectory(at) { throw BuildError(message: "can't make the directory \(at)") }
        }
    }
}

// MARK: Names

/// Byte order: the C locale's, and the same on every machine.
func buildPrecedes(_ a: String, _ b: String) -> Bool { a.utf8.lexicographicallyPrecedes(b.utf8) }

/// a/b//c/./d -> a/b/c/d (as Python's pathlib writes it); `..` stays.
func buildNormalPath(_ path: String) -> String {
    var out = path.utf8.first == 0x2F ? "/" : ""
    var first = true
    for part in path.split(separator: "/") where part != "." {
        if !first { out += "/" }
        out += String(part)
        first = false
    }
    return out.isEmpty ? "." : out
}

func buildParent(_ path: String) -> String? {
    guard let slash = path.utf8.lastIndex(of: 0x2F), slash != path.startIndex else { return nil }
    return String(path[path.startIndex..<slash])
}

/// One argument in build.sh's `quoted` form: as it is if it's plain, else in
/// single quotes.
func buildQuote(_ arg: String) -> String {
    var plain = !arg.isEmpty
    for b in arg.utf8 {
        switch b {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A: break
        case 0x5F, 0x40, 0x25, 0x2B, 0x3D, 0x3A, 0x2C, 0x2E, 0x2F, 0x2D: break // _@%+=:,./-
        default: plain = false
        }
    }
    if plain { return arg }
    var out: [UInt8] = [0x27]
    for b in arg.utf8 {
        if b == 0x27 { out.append(contentsOf: [0x27, 0x5C, 0x27, 0x27]) } else { out.append(b) } // ' -> '\''
    }
    out.append(0x27)
    return String(decoding: out, as: UTF8.self)
}

func buildQuote(_ argv: [String]) -> String {
    var out = ""
    for a in argv { out += (out.isEmpty ? "" : " ") + buildQuote(a) }
    return out
}

/// Where `needle` starts in `text`, as a byte offset.
func buildFind(_ needle: String, in text: some Collection<UInt8>) -> Int? {
    let n = Array(needle.utf8), t = Array(text)
    guard n.count <= t.count else { return nil }
    for i in 0...(t.count - n.count) where t[i..<(i + n.count)].elementsEqual(n) { return i }
    return nil
}

func buildHex(_ bytes: [UInt8]) -> String {
    var out: [UInt8] = []
    out.reserveCapacity(bytes.count * 2)
    for b in bytes {
        for n in [b >> 4, b & 15] { out.append(n < 10 ? 0x30 + n : 0x57 + n) }
    }
    return String(decoding: out, as: UTF8.self)
}

/// A decimal number without a sign, at most `max`.
func buildNumber(_ text: String, max: Int) -> Int? {
    var v = 0
    guard !text.isEmpty else { return nil }
    for b in text.utf8 {
        guard b >= 0x30, b <= 0x39, v <= max / 10 else { return nil }
        v = v * 10 + Int(b - 0x30)
    }
    return v <= max ? v : nil
}
