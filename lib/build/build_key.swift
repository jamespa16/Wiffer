// Cache keys. A job's key covers everything that decides its output; the job
// is skipped when build/cache/<stamp> holds the same key and its outputs
// exist.
//
// With the upstream toolset the keys are build.sh's own, bit for bit
// (tools/build-key.py's stream, then the compiler versions), so on a build
// host the two share build/cache. (In byte order: run build.sh with LC_ALL=C.
// Its keys cover the sources in the order of its locale's globs.)
//
// With Swallow's a key covers the commands themselves, the tools' contents
// and the inputs' contents, but not permission bits, which Wiffer's
// filesystems don't have: the same tree has the same keys on both.

final class BuildKeys<H: BuildHost> {
    private let host: H
    private let toolset: BuildToolset
    /// salts[n]: the text in front of a key that covers n tool jobs' keys.
    private var salts: [String]
    private var digests: [String: [UInt8]] = [:]

    init(_ host: H, _ plan: BuildPlan) {
        self.host = host
        toolset = plan.toolset
        salts = [plan.salt]
        for (job, prefix) in plan.keyTools {
            let k = key(plan.jobs[job])
            salts.append(salts[salts.count - 1] + "\n" + prefix + k)
        }
    }

    func key(_ job: BuildJob) -> String {
        let salt = salts[min(job.keyTools, salts.count - 1)]
        if toolset == .upstream {
            return buildHex(SHA256.hash(Array((salt + "\n" + buildInputHash(host, job.inputs) + "\n").utf8)))
        }
        var h = SHA256()
        func text(_ s: String) { h.update(Array(s.utf8)); h.update([0]) }
        text(salt)
        var tools: [String] = []
        for s in job.steps {
            text(s.text)
            if case .run(let argv, _) = s, !tools.contains(argv[0]) { tools.append(argv[0]) }
        }
        for t in tools { text(t); h.update(digest("/bin/" + t)) }
        for path in job.inputs {
            buildWalk(host, buildNormalPath(path)) { p in
                text(p)
                h.update(digest(p))
            }
        }
        return buildHex(h.finalize())
    }

    /// The SHA-256 of a file's contents, or a marker for a directory or
    /// nothing. Remembered, except for what the build itself writes.
    private func digest(_ path: String) -> [UInt8] {
        if let d = digests[path] { return d }
        var d: [UInt8]
        switch host.stat(path)?.kind {
        case .file?: d = [1] + (host.read(path).map { SHA256.hash($0) } ?? [])
        case .directory?: d = [2]
        case .other?: d = [3]
        case nil: d = [0]
        }
        if !path.hasPrefix("build/") { digests[path] = d }
        return d
    }
}

/// `path`, then (for a directory) everything below it, in the order of
/// Python's sorted(rglob('*')): each directory before its contents, names in
/// byte order. Linked directories aren't entered, but for `path` itself.
func buildWalk<H: BuildHost>(_ host: H, _ path: String, _ visit: (String) -> Void) {
    var stack = [path]
    while let p = stack.popLast() {
        visit(p)
        guard host.isDirectory(p), p == path || host.linkStat(p)?.target == nil else { continue }
        let names = (host.list(p) ?? []).sorted { buildPrecedes($1, $0) } // reversed: a stack
        let prefix = p == "." ? "" : p.utf8.last == 0x2F ? p : p + "/"
        for n in names { stack.append(prefix + n) }
    }
}

/// What tools/build-key.py prints for these arguments.
func buildInputHash<H: BuildHost>(_ host: H, _ paths: [String]) -> String {
    var h = SHA256()
    for arg in paths {
        buildWalk(host, buildNormalPath(arg)) { path in
            h.update(Array(path.utf8)); h.update([0])
            let link = host.linkStat(path)
            if let l = link { h.update(Array("\(l.mode)".utf8)); h.update([0]) }
            if let t = link?.target { h.update(Array("link\0\(t)\0".utf8)) }
            switch host.stat(path)?.kind {
            case .file?:
                h.update(Array("file\0".utf8))
                h.update(host.read(path) ?? [])
            case .directory?: h.update(Array("dir\0".utf8))
            default: h.update(Array("missing\0".utf8))
            }
            h.update([0])
        }
    }
    return buildHex(h.finalize())
}
