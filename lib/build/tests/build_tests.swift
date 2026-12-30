// lib/build's host tests: the parts on their own against a tree in memory,
// then real files and processes in a fixture tree (fixture.sh), then the whole
// repository's commands against build.sh's.

/// A tree in memory, and commands that take as long as their "-t" says.
final class BuildMemoryHost: BuildHost {
    var files: [String: [UInt8]] = [:]
    var now = 0
    var children: [(token: Int, end: Int, status: Int)] = []
    var started: [String] = []
    var commands: [String] = []
    var text = ""
    var errors = ""
    var reads = 0
    /// Commands containing this word fail with status 7.
    var failing = ""
    /// Commands containing this word don't start.
    var missing = ""

    init(_ files: [(String, String)] = []) { for (p, c) in files { self.files[p] = Array(c.utf8) } }

    private func below(_ path: String) -> String { path == "." || path.isEmpty ? "" : path + "/" }

    func stat(_ path: String) -> BuildStat? {
        if let f = files[path] { return BuildStat(kind: .file, size: f.count) }
        let p = below(path)
        if p.isEmpty { return BuildStat(kind: .directory, size: 0) }
        for f in files.keys where f.hasPrefix(p) { return BuildStat(kind: .directory, size: 0) }
        return nil
    }
    func linkStat(_ path: String) -> BuildLinkStat? { nil }
    func list(_ path: String) -> [String]? {
        let p = below(path)
        var out = Set<String>()
        for f in files.keys where f.hasPrefix(p) {
            if let n = f.dropFirst(p.count).split(separator: "/").first { out.insert(String(n)) }
        }
        return Array(out)
    }
    func read(_ path: String) -> [UInt8]? { reads += 1; return files[path] }
    func write(_ path: String, _ bytes: [UInt8]) -> Bool { files[path] = bytes; return true }
    func makeDirectory(_ path: String) -> Bool { true }
    func removeFile(_ path: String) -> Bool { files[path] = nil; return true }
    func spawn(_ argv: [String], stdout: String, stderr: String) -> Int? {
        if !missing.isEmpty && argv.contains(missing) { return nil }
        started.append(argv.last ?? "")
        commands.append(buildJoin(argv))
        var time = 1
        for (i, a) in argv.enumerated() where i > 0 {
            if argv[i - 1] == "-t" { time = Int(a) ?? 1 }
            if argv[i - 1] == "-o" { files[a] = Array(argv[0].utf8) }
        }
        files[stderr] = Array("said \(argv.last ?? "")\n".utf8)
        children.append((started.count, now + time, !failing.isEmpty && argv.contains(failing) ? 7 : 0))
        return started.count
    }
    func waitAny() -> BuildExit? {
        guard let i = children.indices.min(by: { children[$0].end < children[$1].end }) else { return nil }
        let c = children.remove(at: i)
        now = max(now, c.end)
        return BuildExit(token: c.token, status: c.status)
    }
    func milliseconds() -> Int { now }
    func output(_ bytes: [UInt8]) { text += String(decoding: bytes, as: UTF8.self) }
    func errorOutput(_ bytes: [UInt8]) { errors += String(decoding: bytes, as: UTF8.self) }
    func upstream(versions: Bool) -> BuildUpstream? { nil }
}

/// The real host, keeping what is printed.
final class BuildFixtureHost: WBuildHost {
    var text = ""
    override func output(_ bytes: [UInt8]) { text += String(decoding: bytes, as: UTF8.self) }
    override func errorOutput(_ bytes: [UInt8]) { text += String(decoding: bytes, as: UTF8.self) }
    func command(_ args: [String]) -> Int {
        text = ""
        var o = BuildOptions(toolset: .upstream)
        do throws(BuildError) { try o.parse(args) } catch { text = error.message; return 2 }
        return buildMain(self, o)
    }
}

func buildJoin(_ words: [String]) -> String {
    var out = ""
    for w in words { out += (out.isEmpty ? "" : " ") + w }
    return out
}

/// `body`'s error message, or "" if it didn't throw.
func buildMessage(_ body: () throws(BuildError) -> Void) -> String {
    do throws(BuildError) { try body(); return "" } catch { return error.message }
}

func buildLines(_ s: String) -> [String] {
    s.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
}

/// Report the first line that differs, not two whole texts.
func buildSameLines(_ t: Tests, _ got: String, _ want: String, _ label: String) {
    let g = buildLines(got), w = buildLines(want)
    var detail = ""
    if g != w {
        let n = min(g.count, w.count)
        let i = (0..<n).first { g[$0] != w[$0] } ?? n
        var a = i < g.count ? g[i] : "(end)", b = i < w.count ? w[i] : "(end)"
        let common = zip(a, b).prefix { $0 == $1 }.count
        a = String(a.dropFirst(max(0, common - 60)).prefix(200))
        b = String(b.dropFirst(max(0, common - 60)).prefix(200))
        detail = "line \(i + 1): got ...\(a), want ...\(b)"
    }
    t.check(g == w, label, detail)
}

func libTests(_ t: Tests) {
    buildNameTests(t)
    buildManifestTests(t)
    buildScheduleTests(t)
    buildRunTests(t)
    buildKeyTests(t)
    buildTarTests(t)
    buildVerifyTests(t)
    buildCommandTests(t)
    buildInstallTests(t)
    buildFuzzTests(t)
    buildFixtureTests(t)
    buildTreeTests(t)
}

func buildNameTests(_ t: Tests) {
    t.section("names")
    t.equal(buildQuote("a-b_c.d/e=f:g,h@i%j+k"), "a-b_c.d/e=f:g,h@i%j+k", "plain")
    t.equal(buildQuote(""), "''", "empty")
    t.equal(buildQuote("a b"), "'a b'", "space")
    t.equal(buildQuote("it's"), "'it'\\''s'", "quote")
    t.equal(buildQuote("$X"), "'$X'", "dollar")
    t.equal(buildNormalPath("user/js//LIBS"), "user/js/LIBS", "double slash")
    t.equal(buildNormalPath("./a/./b/"), "a/b", "dots")
    t.equal(buildNormalPath("/a//b"), "/a/b", "absolute")
    t.equal(buildNormalPath("."), ".", "here")
    t.check(buildMatches("a.swift", "*.swift") && buildMatches("ab", "?b") && buildMatches("aXbXc", "a*b*c"), "globs match")
    t.check(!buildMatches("a.swiftx", "*.swift") && !buildMatches("b", "?b") && !buildMatches("", "?"), "globs don't match")
    t.check(buildMatches("", "*") && buildMatches("aaab", "*ab"), "star backs up")
    t.check(buildMatches("Q.swift", "[A-Q]*.swift") && !buildMatches("R.swift", "[A-Q]*.swift") && !buildMatches("q.swift", "[A-Q]*.swift"), "a range")
    t.check(buildMatches("Alias.swift", "A[!u]*.swift") && !buildMatches("Autodiff.swift", "A[!u]*.swift") && !buildMatches("A", "A[!u]"), "a set of others")
    t.check(buildMatches("a-", "a[x-]") && buildMatches("xxab", "*[ab]b") && !buildMatches("xxcb", "*[ab]b") && buildMatches("bab", "*[ab]"), "sets with a dash, and after a star")
    t.check(buildNumber("64", max: 64) == 64 && buildNumber("65", max: 64) == nil && buildNumber("-1", max: 64) == nil
            && buildNumber("", max: 64) == nil && buildNumber("99999999999999999999999", max: Int.max) == nil, "numbers")
}

func buildSmallTree() -> BuildMemoryHost {
    BuildMemoryHost([("heap.swift", ""), ("kernel.swift", ""), ("abi/s.swift", ""), ("lib/usb/u.swift", ""), ("user/libwiffer/r.swift", ""),
                     ("user/hi/main.swift", ""), ("user/hi/LIBS", "b"), ("lib/a/a.swift", ""), ("lib/b/b.swift", ""),
                     ("lib/b/DEPS", "a"), ("rootfs/motd", "hi\n"), ("lib/js/fixtures/bench/x.js", "x"), (buildOwnPrograms, "hi\n"),
                     ("vendor/swift-stdlib/core/A.swift", ""), ("lib/swallow/shims/Bridge.swift", "")])
}

func buildManifestTests(_ t: Tests) {
    t.section("manifests")
    func words(_ s: String) -> [String] { (try? buildWords(Array(s.utf8), "m")) ?? ["(error)"] }
    t.check(words(" a\tb\n\n  c") == ["a", "b", "c"], "split at blanks")
    t.check(words("") == [] && words("\n \n") == [], "empty")
    for bad in ["a\0b", "a\rb", "a\\b", "\"a\"", "'a'", "a\u{7F}"] { t.check(words(bad) == ["(error)"], "refuses a control character or quote") }
    t.check(buildMessage { () throws(BuildError) in _ = try buildWords([0x61, 0xFF], "m") } == "m: not UTF-8", "refuses bad UTF-8")
    t.check(buildMessage { () throws(BuildError) in
        _ = try buildWords([UInt8](repeating: 0x20, count: BuildLimit.manifestBytes + 1), "m")
    } == "m: too long", "refuses a huge file")
    var many = ""
    for _ in 0...BuildLimit.words { many += "a " }
    t.check(words(many) == ["(error)"], "refuses too many words")

    /// hi's sources or the error, with some files changed.
    func sources(_ change: [(String, String)]) -> String {
        let h = buildSmallTree()
        for (p, c) in change { h.files[p] = Array(c.utf8) }
        do throws(BuildError) { return buildJoin(try BuildTree(h).program("hi").sources) } catch { return error.message }
    }
    let usual = "user/hi/main.swift user/libwiffer/r.swift abi/s.swift heap.swift lib/a/a.swift lib/b/b.swift"
    t.equal(sources([]), usual, "order")
    t.equal(sources([("user/hi/LIBS", "b a b")]), usual, "each lib once")
    t.equal(sources([("user/hi/LIBS", "nope")]), "user/hi/LIBS: no such lib: nope", "unknown lib")
    t.equal(sources([("lib/a/DEPS", "zip")]), "lib/a/DEPS: no such lib: zip", "unknown dependency")
    t.equal(sources([("user/hi/LIBS", "../user")]), "user/hi/LIBS: no such lib: ../user", "a lib isn't a path")
    t.equal(sources([("lib/a/DEPS", "b")]), "lib/a/DEPS: b depends on itself", "a cycle")
    t.equal(sources([("lib/a/DEPS", "a")]), "lib/a/DEPS: a depends on itself", "a lib in its own DEPS")
    t.equal(sources([("lib/a/SRCS", "heap.swift lib/b/b.swift")]), usual, "nothing twice")
    t.equal(sources([("lib/a/SRCS", "x/*.swift"), ("x/2.swift", ""), ("x/1.swift", ""), ("x/.3.swift", "")]),
            usual + " x/1.swift x/2.swift", "a glob in SRCS")
    t.equal(sources([("lib/a/SRCS", "no.swift")]), "lib/a/SRCS: no such file: no.swift", "missing file")
    t.equal(sources([("lib/a/SRCS", "x/*")]), "lib/a/SRCS: no such file: x/*", "a glob without files")
    t.equal(sources([("lib/a/SRCS", "../x")]), "lib/a/SRCS: ../x is outside the tree", "above the tree")
    t.equal(sources([("lib/a/USERSRCS", "/etc/passwd")]), "lib/a/USERSRCS: /etc/passwd is outside the tree", "absolute")
    t.equal(sources([("lib/a/SRCS", "x[ab].swift")]), "lib/a/SRCS: no such file: x[ab].swift", "a set without files")
    for bad in ["x[ab.swift", "x[].swift", "x[!].swift", "x[^a].swift", "x[[:alpha:]].swift", "x[a/b].swift"] {
        t.equal(sources([("lib/a/SRCS", bad)]), "lib/a/SRCS: \(bad): a [...] that isn't a plain set", "a glob we don't do")
    }

    // A long chain needs no recursion.
    let h = buildSmallTree()
    for i in 0..<900 { h.files["lib/c\(i)/DEPS"] = Array(i == 899 ? "a".utf8 : "c\(i + 1)".utf8) }
    h.files["user/hi/LIBS"] = Array("c0".utf8)
    let p = try? BuildTree(h).program("hi")
    t.check(p?.libs.count == 901 && p?.libs.first == "a" && p?.libs.last == "c0", "a chain of 900 libs")
}

func buildScheduleTests(_ t: Tests) {
    t.section("scheduler")
    func drain(_ s: inout BuildScheduler) -> [Int] {
        var out: [Int] = []
        while let i = s.next() { out.append(i) }
        return out
    }
    var s = BuildScheduler(needs: [[], [0], [], [0, 2], []], memory: [1, 1, 1, 1, 1], maxJobs: 2, memoryLimit: 100)
    t.check(drain(&s) == [0, 2], "in order, up to the limit")
    s.finish(2, ok: true)
    t.check(drain(&s) == [4], "passes over what isn't ready")
    s.finish(0, ok: true)
    t.check(drain(&s) == [1], "a finished need frees its users")
    s.finish(1, ok: true); s.finish(4, ok: true)
    t.check(drain(&s) == [3] && !s.finished, "the last one")
    s.finish(3, ok: true)
    t.check(s.finished && s.failed.isEmpty && s.peak == 2, "all done")

    s = BuildScheduler(needs: [[], [], [], []], memory: [60, 60, 40, 500], maxJobs: 8, memoryLimit: 100)
    t.check(drain(&s) == [0, 2], "memory: the next that fits")
    s.finish(0, ok: true)
    t.check(drain(&s) == [1], "memory: freed")
    s.finish(1, ok: true)
    t.check(drain(&s) == [], "memory: too big to share")
    s.finish(2, ok: true)
    t.check(drain(&s) == [3], "memory: bigger than the limit runs alone")
    s.finish(3, ok: true)
    t.check(s.finished && s.memoryInUse == 0, "memory: all returned")

    s = BuildScheduler(needs: [[], [], [0], []], memory: [1, 1, 1, 1], maxJobs: 2, memoryLimit: 9)
    t.check(drain(&s) == [0, 1], "failure: two running")
    s.finish(0, ok: false)
    t.check(drain(&s) == [] && s.running == 1, "failure: nothing new starts")
    s.finish(1, ok: true)
    t.check(drain(&s) == [] && s.running == 0 && s.failed == [0] && !s.finished, "failure: the rest never runs")

    s = BuildScheduler(needs: [[1], [5], [-1]], memory: [1, 1, 1], maxJobs: 0, memoryLimit: 0)
    t.check(drain(&s) == [], "bad needs never run")
    s.finish(0, ok: true); s.finish(9, ok: true)
    t.check(s.running == 0, "finishing what isn't running does nothing")

    // Random graphs: every job runs once, after its needs, within the limits.
    var rng = TestRandom(seed: 12)
    var good = true
    for _ in 0..<200 {
        let n = 1 + rng.below(30)
        var needs: [[Int]] = [], memory: [Int] = []
        for i in 0..<n {
            var w: [Int] = []
            for _ in 0..<rng.below(3) where i > 0 { w.append(rng.below(i)) }
            needs.append(w)
            memory.append(1 + rng.below(12))
        }
        var s = BuildScheduler(needs: needs, memory: memory, maxJobs: 1 + rng.below(5), memoryLimit: 10)
        var running: [Int] = [], done = Set<Int>()
        while !s.finished {
            while let i = s.next() {
                if !needs[i].allSatisfy({ done.contains($0) }) { good = false }
                running.append(i)
            }
            var used = 0
            for r in running { used += memory[r] }
            if running.isEmpty || running.count > s.maxJobs || (used > 10 && running.count > 1) { good = false; break }
            let r = running.remove(at: rng.below(running.count))
            if !done.insert(r).inserted { good = false }
            s.finish(r, ok: true)
        }
        if done.count != n { good = false }
    }
    t.check(good, "200 random graphs")
}

func buildRunTests(_ t: Tests) {
    t.section("runner")
    func run(_ list: String, _ jobs: Int, _ change: (BuildMemoryHost) -> Void = { _ in }) -> BuildMemoryHost {
        let h = BuildMemoryHost()
        h.files["list"] = Array(list.utf8)
        change(h)
        var o = BuildOptions(toolset: .swallow)
        o.run.jobs = jobs
        o.words = ["jobs", "list"]
        h.now = 0
        let status = buildMain(h, o)
        h.text += "status \(status)\n"
        return h
    }
    let list = "a : x -t 30 A\nb : x -t 10 B\n\nc after b : x -t 5 C\nd after a,c : x -t 1 D\n"
    var h = run(list, 4)
    t.check(h.started == ["A", "B", "C", "D"], "starts")
    t.equal(h.text, "said A\nOK: a\nsaid B\nOK: b\nsaid C\nOK: c\nsaid D\nOK: d\n"
            + "wbuild: ok: 4 jobs, 0 cached, at most 2 at once, 31 ms\nstatus 0\n", "output in order, whoever finishes first")
    h = run(list, 1)
    t.check(h.text.hasSuffix("at most 1 at once, 46 ms\nstatus 0\n"), "one at a time")
    h = run(list, 4) { $0.failing = "B" }
    t.equal(h.text, "said A\nOK: a\nsaid B\nin: x -t 10 B\nFAILED: b: exit status 7\n"
            + "wbuild: failed: b, at most 2 at once, 30 ms\nstatus 1\n", "a failure: running jobs finish, no others start")
    t.check(h.started == ["A", "B"], "a failure: what started")
    h = run(list, 4) { $0.missing = "A" }
    t.check(h.text.hasPrefix("FAILED: a: can't run x\n") && h.text.hasSuffix("status 1\n"), "a command that isn't there")
    t.check(!h.files.keys.contains { $0.hasPrefix("build/cache/log") }, "logs are removed")

    for (bad, why) in [("a x", "line 1: not `name [after a,b] : command args`"), ("a :", "line 1: not `name [after a,b] : command args`"),
                       ("a : x\na : y", "line 2: a is defined twice"), ("a after b : x\nb : y", "line 1: no earlier job b"),
                       ("a after a : x", "line 1: no earlier job a")] {
        let h = run(bad, 1)
        t.equal(h.errors, "wbuild: " + why + "\n", "a bad job list")
    }

    t.section("runner: steps")
    func one(_ steps: [BuildStep], outputs: [String] = [], _ given: BuildMemoryHost? = nil) -> String {
        let h = given ?? BuildMemoryHost()
        let plan = BuildPlan(toolset: .swallow, jobs: [BuildJob(label: "j", target: "j", stamp: "j", outputs: outputs, steps: steps)])
        _ = BuildRunner(h, plan, BuildRunOptions()).run()
        return h.text
    }
    t.equal(one([.run(["x", "A"])], outputs: ["out"]), "said A\nFAILED: j: the commands succeeded, but there is no out\n", "missing output")
    var m = BuildMemoryHost([("conf", "rest\n")])
    t.equal(one([.prepend(line: "first", input: "conf", output: "new")], outputs: ["new"], m), "OK: j\n", "prepend")
    t.equal(m.files["new"] ?? [], Array("first\nrest\n".utf8), "prepend's text")
    t.equal(one([.prepend(line: "first", input: "none", output: "new")]), "FAILED: j: can't read none\n", "prepend without input")
    t.equal(one([.refuseMatch(["grep", "z"], "found")]), "said z\nin: ! grep z\nFAILED: j: found\n", "refuseMatch: a match")
    m = BuildMemoryHost()
    m.failing = "z" // status 7: neither a match nor none
    t.equal(one([.refuseMatch(["grep", "z"], "found")], m), "said z\nin: ! grep z\nFAILED: j: exit status 7\n", "refuseMatch: an error")
    t.check(buildMentionsSIMD(Array(" movaps %xmm0, x".utf8)) && buildMentionsSIMD(Array("%ymm".utf8))
            && !buildMentionsSIMD(Array("%xm m %zmm xmm".utf8)) && !buildMentionsSIMD([]), "SIMD registers")
    t.equal(buildEntrySymbolList(Array("00 T kernel_main\n01 t a_kernelEntry\n\n  U x\n02 t b_apEnterStack_c\n03 t z\n".utf8)),
            "kernel_main,ap_entry,a_kernelEntry,b_apEnterStack_c", "entry symbols")
    t.equal(buildStatusText(3), "exit status 3", "status: exit")
    t.equal(buildStatusText(0x100 | 14 << 16), "crashed (exception 14)", "status: fault")
    t.equal(buildStatusText(0x200), "killed", "status: killed")

    t.section("runner: cache")
    let host = buildSmallTree()
    var o = BuildOptions(toolset: .swallow)
    func build() -> String { host.text = ""; host.started = []; _ = buildMain(host, o); return host.text }
    func said(_ s: String) -> Bool { buildFind(s, in: host.text.utf8) != nil }
    // The kernel: compile, assemble twice, link, check; libwiffer: assemble twice; hi: compile, link, check.
    t.check(build().hasSuffix("wbuild: ok: 5 jobs, 0 cached, at most 2 at once, 8 ms\n") && host.started.count == 10, "a first build runs everything",
            host.text)
    t.equal(host.files["build/stdlib.list"] ?? [], Array("vendor/swift-stdlib/core/A.swift\n".utf8), "the standard library's files")
    let first = host.files["build/rootfs.tar"]
    t.check(first != nil, "and packs rootfs.tar")
    _ = build()
    t.equal(host.text, "CACHED: build/stdlib.list\nCACHED: build/kernel.elf\nCACHED: user/libwiffer\n"
            + "CACHED: user/hi\nCACHED: build/rootfs.tar\nwbuild: ok: 5 jobs, 5 cached, at most 1 at once, 0 ms\n", "a second one nothing")
    host.files["lib/b/b.swift"] = [0x20]
    _ = build()
    t.check(said("CACHED: build/kernel.elf") && said("\nOK: user/hi"),
            "an edit rebuilds its users")
    host.files["build/user/hi"] = nil
    _ = build()
    t.check(said("\nOK: user/hi"), "a missing output is rebuilt")
    host.files["user/hi/main.swift"] = [0x21]
    host.failing = "hi"
    _ = build()
    t.check(said("FAILED: user/hi: exit status 7\n") && said("wbuild: failed: user/hi, "), "a failure", host.text)
    t.check(host.files["build/cache/user-hi"] == nil, "a failed job leaves no stamp")
    host.failing = ""
    _ = build()
    t.check(said("\nOK: user/hi"), "so it runs again")
    o.run.force = true
    _ = build()
    t.check(!said("CACHED"), "--force")
    o.run.force = false
    o.words = ["hi"]
    t.check(buildFind("kernel", in: build().utf8) == nil && said("CACHED: user/hi"), "one target")
    o.run.times = true
    host.files["user/hi/main.swift"] = [0x22]
    _ = build()
    t.check(said("CACHED: user/libwiffer") && said(" ms: user/hi took 3 ms\n") && host.commands.contains { $0.hasPrefix("swallow SWALLOW_TIMES=1 -o ") }
            && host.commands.contains { $0.hasPrefix("swallow check ") }, "--times: each job's, and the compiler's", host.text)
    o.run.times = false
    _ = build()
    t.check(said("CACHED: user/hi"), "which isn't in the keys", host.text)
    o.words = ["nope"]
    host.errors = ""
    _ = build()
    t.equal(host.errors, "wbuild: no such target: nope\n", "an unknown target")
}

func buildKeyTests(_ t: Tests) {
    t.section("keys")
    /// Every job's key, for the small tree with some files changed or removed.
    func keys(_ toolset: BuildToolset, _ modes: BuildModes? = nil, versions: String = "v1",
              changing change: [(String, String?)] = []) -> [String: String] {
        let h = buildSmallTree()
        for f in ["cpu.S", "font.S", "linker.ld", "user/user.ld", "fonts/f", "lib/wld/w.swift", "lib/asm/a.swift", "tools/asm/m.swift", "tools/wld/m.swift", "lib/sillower/s.swift",
                  "lib/codegen/s.swift", "lib/nativesil/s.swift", "lib/siltext/s.swift", "lib/silload/s.swift", "lib/silopt/s.swift", "tools/swallow/silroute/m.swift", "tools/swallow/silroute/silopt/o.swift",
                  "lib/silgen/s.swift", "lib/swallow/s.swift", "tools/swallow/compile/m.swift",
                  "build.sh", "user/libwiffer/start.S"] { h.files[f] = [] }
        for (p, c) in change { h.files[p] = c.map { Array($0.utf8) } }
        var up = BuildUpstream()
        up.versions = versions
        up.limineShare = "/share"
        var out: [String: String] = [:]
        guard let plan = try? buildPlan(BuildTree(h), toolset, modes ?? .upstream, up) else { return out }
        let k = BuildKeys(h, plan)
        for j in plan.jobs { out[j.target] = k.key(j) }
        return out
    }
    for toolset in [BuildToolset.upstream, .swallow] {
        let name = toolset == .upstream ? "upstream" : "swallow"
        let base = keys(toolset)
        t.check(base["hi"]?.utf8.count == 64 && keys(toolset) == base, "\(name): repeatable")
        /// Which keys a change moves.
        func moved(_ change: [(String, String?)]) -> String {
            let k = keys(toolset, changing: change)
            var out: [String] = []
            for (n, v) in base where k[n] != v && n != "libwiffer" { out.append(n) }
            return buildJoin(out.sorted(by: buildPrecedes))
        }
        t.equal(moved([("lib/a/a.swift", "x")]), "hi", "\(name): a lib's source")
        t.equal(moved([("lib/a/new.swift", "")]), "hi", "\(name): a new, empty source")
        t.equal(moved([("lib/a/SRCS", "heap.swift")]), "hi", "\(name): a manifest that changes no list")
        t.equal(moved([("user/hi/main.swift", "x")]), "hi", "\(name): the program")
        t.equal(moved([("heap.swift", "x")]), "hi kernel", "\(name): a shared source")
        t.equal(moved([("kernel.swift", "x")]), "kernel", "\(name): the kernel's source")
        t.equal(moved([("linker.ld", nil)]), "kernel", "\(name): a missing input")
        t.equal(moved([("fonts/g", "")]), "hi kernel", "\(name): a file in a directory")
        t.equal(moved([("rootfs/motd", "x")]), "rootfs", "\(name): rootfs")
        t.equal(moved([("README", "x")]), "", "\(name): anything else")
        t.equal(moved([("user/new/main.swift", ""), (buildOwnPrograms, "hi new")]), "rootfs", "\(name): a new program")
    }
    let base = keys(.upstream)
    t.check(keys(.upstream, versions: "v2")["hi"] != base["hi"], "upstream: the compiler's version")
    t.check(keys(.upstream, changing: [("build.sh", "x")])["kernel"] != base["kernel"], "upstream: build.sh itself")
    t.check(keys(.swallow, changing: [("/bin/swallow", "new")])["hi"] != keys(.swallow)["hi"], "swallow: the compiler's contents")
    for f in ["/bin/wld", "/" + buildUnicodeName, "vendor/swift-stdlib/core/A.swift", "vendor/swift-stdlib/new.swift", "lib/swallow/shims/SwiftShims.swift"] {
        let k = keys(.swallow, changing: [(f, "new")]), old = keys(.swallow)
        t.check(k["hi"] != old["hi"] && k["kernel"] != old["kernel"], "swallow: what everything is made with", f)
    }
    t.check(keys(.swallow, changing: [("/bin/wiffer-as", "new")])["libwiffer"] != keys(.swallow)["libwiffer"], "swallow: the assembler")
    t.check(keys(.swallow, changing: [(buildOwnPrograms, "")]).isEmpty, "swallow: a program that isn't listed is an error")
    var wld = BuildModes.upstream; wld.wld = true
    var plain = BuildModes.upstream; plain.noLTO = true
    var asm = BuildModes.upstream; asm.swallowAsm = true
    var route = BuildModes.upstream; route.silRoute = true
    var ours = route; ours.silOpt = .programs
    var all = route; all.silOpt = .all
    let modes = [base, keys(.upstream, wld), keys(.upstream, plain), keys(.upstream, asm), keys(.upstream, route), keys(.upstream, ours), keys(.upstream, all)].map { $0["kernel"] ?? "" }
    t.check(Set(modes).count == 7, "every mode has its own keys")
    t.check(keys(.upstream, wld, changing: [("lib/wld/w.swift", "x")])["hi"] != keys(.upstream, wld)["hi"], "the linker's sources")
    t.check(keys(.upstream, asm, changing: [("lib/asm/a.swift", "x")])["hi"] != keys(.upstream, asm)["hi"], "the assembler's sources")
    t.check(keys(.upstream, route, changing: [("lib/sillower/s.swift", "x")])["hi"] != keys(.upstream, route)["hi"], "the SIL route's sources")
    t.check(keys(.upstream, all, changing: [("lib/silopt/s.swift", "x")])["hi"] != keys(.upstream, all)["hi"], "the passes' sources")
    t.check(keys(.upstream, all, changing: [("lib/silopt/tests/silopt_library.swift", "x")])["hi"] != keys(.upstream, all)["hi"], "what of the passes' tests is in silroute")
    t.check(keys(.upstream, all, changing: [("lib/silopt/tests/other.swift", "x")])["hi"] == keys(.upstream, all)["hi"], "but not the rest")
    t.check(keys(.upstream, route, changing: [("lib/silopt/s.swift", "x")])["hi"] == keys(.upstream, route)["hi"], "which the route alone doesn't need")
    t.check(keys(.upstream, all)["hi"] == keys(.upstream, ours)["hi"], "the programs are the same with 1 and all")

    // Our compiler's programs: its sources are in their keys only, and the rest is as with swiftc.
    var own = BuildModes.upstream; own.ownPrograms = true
    let ownKeys = keys(.upstream, own)
    t.check(ownKeys["hi"] != nil && ownKeys["hi"] != base["hi"], "a program of our compiler has another key")
    t.check(ownKeys["kernel"] != nil && ownKeys["kernel"] == base["kernel"], "the kernel has the same")
    t.check(keys(.upstream, own, changing: [(buildOwnPrograms, "")]).isEmpty, "a program that isn't listed is an error")
    t.check(keys(.upstream, changing: [(buildOwnPrograms, "")]) == base, "but not with swiftc")
    let standard = keys(.upstream, BuildModes())
    t.check(standard["hi"] == ownKeys["hi"] && standard["kernel"] != nil && standard["kernel"] != base["kernel"], "the default: the kernel by our compiler, too")
    for f in ["lib/silgen/s.swift", "lib/swallow/s.swift", "lib/silopt/s.swift", "tools/swallow/compile/m.swift", "vendor/swift-stdlib/core/A.swift"] {
        let k = keys(.upstream, own, changing: [(f, "x")])
        t.check(k["hi"] != ownKeys["hi"] && k["kernel"] == ownKeys["kernel"], "our compiler's sources", f)
    }
    t.check(keys(.upstream, own, changing: [(buildOwnPrograms, "hi nope")]).isEmpty, "a listed program that isn't there is an error")
    t.check(buildOwnMemoryMB("cat") < buildOwnMemoryMB("fetch") && buildOwnMemoryMB("new") >= buildOwnMemoryMB("js"), "a program without a figure counts like the largest")
    var both = own; both.wld = true
    t.check(keys(.upstream, both)["hi"] != ownKeys["hi"] && keys(.upstream, both)["kernel"] == keys(.upstream, wld)["kernel"], "with either linker")

    // Against tools/build-key.py itself: links, modes, order, missing files.
    let host = BuildFixtureHost()
    let paths = ["build.sh", "lib/crypto", "user/", "user/js//LIBS", "no/such", "rootfs", "tools", "/usr/bin/python3", "./fonts"]
    var argv = ""
    for p in paths { argv += " " + buildQuote(p) }
    t.equal(buildInputHash(host, paths), WBuildHost.shell("python3 tools/build-key.py" + argv), "the same as tools/build-key.py")
}

func buildTarTests(_ t: Tests) {
    t.section("ustar")
    let long = "deep/" + String(repeating: "d", count: 90) + "/" + String(repeating: "f", count: 80)
    var big = [UInt8](repeating: 0, count: 1025)
    for i in big.indices { big[i] = UInt8(truncatingIfNeeded: i &* 7) }
    let h = BuildMemoryHost([("r/motd", "hello\n"), ("r/a-b", ""), ("r/a/z", "z"), ("r/a/.DS_Store", "x"), ("r/._motd", "x"), ("r/" + long, "long"),
                             ("prog", "ELF"), ("bench/x.js", "x")])
    h.files["r/big"] = big
    let parts = [BuildTarPart(name: ".", path: "r"), BuildTarPart(name: "bin/prog", path: "prog"), BuildTarPart(name: "js/bench", path: "bench")]
    guard let tar = try? buildTar(h, parts), let entries = try? buildTarEntries(h, parts) else { t.check(false, "writes an archive"); return }
    t.equal(buildJoin(entries.map { $0.name }), "a-b a/ a/z big bin/ bin/prog deep/ deep/\(String(repeating: "d", count: 90))/ \(long) "
            + "js/ js/bench/ js/bench/x.js motd", "entries in byte order, directories first")
    t.check(tar.count % 512 == 0 && tar.suffix(1024).allSatisfy { $0 == 0 }, "whole blocks, two zero ones last")
    let same = try? buildTar(h, [parts[2], parts[1], parts[0]])
    t.check(same == tar, "the parts' order doesn't matter")

    // The kernel's reader.
    let fs = FileSystem()
    let stats = tar.withUnsafeBytes { try? unpackUstar($0, into: fs) }
    t.check(stats?.files == 7 && stats?.directories == 6 && stats?.skipped == 0, "kernel: counts")
    t.check(fs.files["motd"] == Array("hello\n".utf8) && fs.files["big"] == big && fs.files["a-b"] == []
            && fs.files[long] == Array("long".utf8) && fs.files["bin/prog"] == Array("ELF".utf8), "kernel: contents")

    // tar(1): names, sizes, owners, times and modes, and the files back out.
    let dir = "build/hosttest/build-tar"
    let host = BuildFixtureHost()
    _ = host_system("rm -rf \(dir) && mkdir -p \(dir)/out")
    _ = host.write(dir + "/x.tar", tar)
    t.equal(WBuildHost.shell("tar -tf \(dir)/x.tar | tr '\\n' ' '"), buildJoin(entries.map { $0.name }) + " ", "tar: names")
    t.check(host_system("tar -xf \(dir)/x.tar -C \(dir)/out") == 0, "tar: unpacks")
    t.check(host.read(dir + "/out/big") == big && host.read(dir + "/out/" + long) == Array("long".utf8), "tar: contents")
    let check = WBuildHost.shell("""
        python3 -c 'import tarfile
        for m in tarfile.open("\(dir)/x.tar", format=tarfile.USTAR_FORMAT, errorlevel=2):
            print(oct(m.mode), m.uid, m.gid, m.uname, m.gname, m.mtime, m.type.decode())' | sort -u | tr '\\n' ';'
        """)
    t.equal(check, "0o644 0 0 root root 0 0;0o755 0 0 root root 0 0;0o755 0 0 root root 0 5;", "tar: nothing from this machine")
    // The same tree on disk, whatever its times and modes.
    let copy = try? buildTar(host, [BuildTarPart(name: ".", path: dir + "/out")])
    t.check(copy == tar, "unpacked and packed again: the same bytes")
    _ = host_system("rm -rf \(dir)")

    func refused(_ files: [(String, String)], _ parts: [BuildTarPart]) -> String {
        buildMessage { () throws(BuildError) in _ = try buildTar(BuildMemoryHost(files), parts) }
    }
    let n101 = String(repeating: "n", count: 101)
    t.equal(refused([("r/" + n101, "")], [BuildTarPart(name: ".", path: "r")]), n101 + ": too long for a ustar archive", "a name over 100 bytes")
    t.equal(refused([], [BuildTarPart(name: ".", path: "r")]), "no such file: r", "nothing there")
    t.check(refused([("f", "")], [BuildTarPart(name: "../f", path: "f")]).hasSuffix("outside the archive"), "above the archive")
    t.check(refused([("f", "")], [BuildTarPart(name: "/f", path: "f")]).hasSuffix("outside the archive"), "absolute")
    t.check(refused([("f", "")], [BuildTarPart(name: ".", path: "f")]).hasSuffix("can't be archived"), "a file as the root")
    t.check(buildMessage { () throws(BuildError) in _ = try buildTarHeader("f", size: 1 << 33, mode: 0) }.hasSuffix("too big for a ustar archive"),
            "8 GiB")
    let edge = String(repeating: "p", count: 155) + "/" + String(repeating: "n", count: 100)
    t.check((try? buildTarHeader(edge, size: (1 << 33) - 1, mode: 0o644))?.count == 512, "the longest name and size")
    t.check((try? buildTarHeader("p" + edge, size: 0, mode: 0o644)) == nil, "one byte longer")
}

func buildVerifyTests(_ t: Tests) {
    t.section("verify")
    let h = buildSmallTree()
    for f in ["build/kernel.elf", "build/user/start.o", "build/user/font.o", "build/user/hi", "build/rootfs.tar"] { h.files[f] = Array(f.utf8) }
    func command(_ words: [String]) -> Int {
        h.text = ""; h.errors = ""
        var o = BuildOptions(toolset: .swallow)
        o.words = words
        return buildMain(h, o)
    }
    t.equal(command(["verify"]), 1, "no manifest")
    t.equal(h.errors, "wbuild: no manifest: build/manifest.sha256\n", "no manifest: message")
    t.equal(command(["manifest"]), 0, "manifest")
    let text = String(decoding: h.files["build/manifest.sha256"] ?? [], as: UTF8.self)
    t.check(buildLines(text).count == 6 && text.hasPrefix(buildHex(SHA256.hash(Array("build/kernel.elf".utf8))) + "  build/kernel.elf\n"),
            "sha256sum's format")
    t.equal(command(["verify"]), 0, "identical")
    t.equal(h.text, "verify: 5 files are identical\n", "identical: message")
    // The reference of a build with the compiler, where there is none.
    h.files["ref"] = (h.files["build/manifest.sha256"] ?? []) + Array((String(repeating: "0", count: 64) + "  build/user/swallow\n").utf8)
    t.equal(command(["verify", "ref"]), 0, "without the compiler")
    t.equal(h.text, "not compared: build/user/swallow (it takes --stage1)\nverify: 5 files are identical\n", "without the compiler: message")
    t.equal(command(["verify", "ref", "hi", "libwiffer"]), 0, "some targets")
    t.equal(h.text, "verify: 3 files are identical\n", "some targets: message")
    t.equal(command(["verify", "ref", "stdlib"]), 1, "a target without a product")
    t.equal(command(["verify", "ref", "nope"]), 1, "an unknown target")
    h.files["build/user/hi"]?.append(0)
    h.files["build/rootfs.tar"] = nil
    h.files["user/more/main.swift"] = []
    h.files[buildOwnPrograms] = Array("hi more".utf8)
    t.equal(command(["verify"]), 1, "differences")
    t.equal(h.text, "DIFFERS: build/user/hi\nMISSING: build/rootfs.tar\nNOT IN THE MANIFEST: build/user/more\n"
            + "verify: 3 of 6 files are not the same\n", "differences: message")
    t.equal(command(["verify", "build/manifest.sha256", "kernel"]), 0, "a target that is the same")
    t.equal(command(["verify", "build/manifest.sha256", "hi", "more"]), 1, "targets that aren't")
    t.equal(h.text, "DIFFERS: build/user/hi\nNOT IN THE MANIFEST: build/user/more\nverify: 2 of 2 files are not the same\n", "targets that aren't: message")
    t.equal(command(["manifest", "m2"]), 1, "no manifest of half a build")
    let hash = String(repeating: "0", count: 64)
    for bad in ["x", hash, hash + " x", hash + "  ", hash + "  /etc/x", hash + "  a/../../b", String(repeating: "G", count: 64) + "  a",
                hash + "  a\n" + hash + "  a"] {
        t.check((try? buildParseManifest(Array(bad.utf8), "m")) == nil, "a bad manifest", bad)
    }
    t.check((try? buildParseManifest(Array((hash + " *a\n\n").utf8), "m")) == [BuildHashLine(hash: hash, path: "a")], "binary mode, blank lines")
}

func buildCommandTests(_ t: Tests) {
    t.section("command line")
    func parse(_ args: [String]) -> (BuildOptions, String) {
        var o = BuildOptions(toolset: .upstream)
        let e = buildMessage { () throws(BuildError) in try o.parse(args) }
        return (o, e)
    }
    let (o, e) = parse(["-n", "-j", "3", "-m", "700", "--toolchain", "swallow", "--linker", "wld", "--asm", "swallow", "js", "kernel"])
    t.check(e.isEmpty && o.dryRun && o.run.jobs == 3 && o.run.memoryMB == 700 && o.toolset == .swallow && o.modes.wld && o.modes.swallowAsm
            && o.modes.plainObjects && !o.modes.noLTO && o.words == ["js", "kernel"], "options")
    t.check(parse(["-j12"]).0.run.jobs == 12, "-j12")
    func compiler(_ args: [String]) -> [Bool] {
        let m = parse(args).0.modes
        return [m.ownKernel, m.ownPrograms, m.silRoute]
    }
    t.check(compiler([]) == [true, true, false] && compiler(["--compiler", "swallow"]) == compiler([]), "our compiler is the default")
    t.check(compiler(["--compiler", "upstream"]) == [false, false, false] && compiler(["--compiler", "swallow-programs"]) == [false, true, false]
            && compiler(["--compiler", "sil-route"]) == [false, false, true], "the other compilers")
    t.check(parse(["--stage1"]).1.isEmpty && !parse(["--stage1", "--compiler", "upstream"]).1.isEmpty, "--stage1 needs ours")
    for bad in [["-j"], ["-j", "0"], ["-j", "x"], ["-j", "65"], ["-jx"], ["-m", "-4"], ["--what"], ["--asm", "nasm"], ["--toolchain"]] {
        t.check(!parse(bad).1.isEmpty, "a bad option", buildJoin(bad))
    }
    let h = buildSmallTree()
    var s = BuildOptions(toolset: .swallow)
    s.words = ["install"]
    t.equal(buildMain(h, s), 1, "install: not without a boot partition")
    var u = BuildOptions(toolset: .upstream)
    u.dryRun = true
    h.errors = ""
    t.equal(buildMain(h, u), 1, "no upstream toolchain here")
    u.resources = "/res"
    u.limineShare = "/share"
    u.modes = .upstream // This tree has no compiler of ours.
    t.equal(buildMain(h, u), 0, "but a dry run can be told where it would be")
    let empty = BuildMemoryHost()
    t.equal(buildMain(empty, s), 1, "an empty tree: install")
    s.words = []
    empty.errors = ""
    t.equal(buildMain(empty, s), 1, "an empty tree")
    t.equal(empty.errors, "wbuild: no such file: *.swift\n", "an empty tree: message")
}

func buildFuzzTests(_ t: Tests) {
    t.section("fuzz")
    let hash = String(repeating: "a", count: 64)
    t.fuzz("manifests", seeds: [Array("a b vendor/x/*.swift\n../q ?/*/x\nlib/[!a-c]*/[xX-]\n".utf8), Array("b a".utf8), []], iterations: 3000) { bytes in
        let h = buildSmallTree()
        for f in ["lib/a/DEPS", "lib/a/SRCS", "lib/b/USERSRCS", "user/hi/LIBS", "lib/b/FLAGS"] { h.files[f] = bytes }
        _ = try? BuildTree(h).program("hi")
    }
    t.fuzz("job lists", seeds: [Array("a : x\nb after a : y z\n".utf8)], iterations: 3000) { _ = try? buildParseJobs($0) }
    t.fuzz("hash manifests", seeds: [Array("\(hash)  a/b\n\(hash)  c\n".utf8)], iterations: 3000) { _ = try? buildParseManifest($0, "m") }
    t.fuzz("nm lists", seeds: [Array("00 T kernelEntry\n01 t x\n".utf8)], iterations: 1000) {
        _ = buildEntrySymbolList($0)
        _ = buildMentionsSIMD($0)
    }
}

/// build.sh and wbuild in the fixture tree, with stand-in tools.
func buildFixtureTests(_ t: Tests) {
    t.section("fixture")
    let host = BuildFixtureHost()
    let dir = "build/hosttest/build-fixture"
    guard host_system("bash lib/build/tests/fixture.sh \(dir)") == 0, let cwd = getcwd(nil, 0) else {
        t.check(false, "makes the fixture tree"); return
    }
    let home = String(cString: cwd)
    let root = home + "/" + dir
    let path = WBuildHost.environment("PATH") ?? ""
    let share = WBuildHost.environment("LIMINE_SHARE")
    guard chdir(dir) == 0 else { t.check(false, "enters it"); return }
    setenv("FIXTURE", root, 1)
    setenv("PATH", root + "/bin:" + path, 1)
    setenv("LIMINE_SHARE", root + "/share dir", 1)
    defer {
        _ = chdir(home)
        setenv("PATH", path, 1)
        if let share { setenv("LIMINE_SHARE", share, 1) } else { unsetenv("LIMINE_SHARE") }
        _ = host_system("rm -rf " + dir)
    }
    for (variables, options) in buildModeList {
        let want = WBuildHost.shell("\(variables) WIFFER_PRINT_COMMANDS=1 bash build.sh")
        t.equal(host.command(["--dry-run"] + options), 0, "dry run \(variables)")
        t.check(buildLines(want).count > 50, "build.sh prints its commands \(variables)")
        buildSameLines(t, host.text, want + "\n", "the same commands as build.sh \(variables)")
        t.check(host.stat("build") == nil, "and nothing was written \(variables)")
    }

    /// A real run; `script` is build.sh in byte order, which must agree on every key.
    func script(_ variables: String = "") -> String { WBuildHost.shell("LC_ALL=C \(variables) bash build.sh 2>&1; echo status $?") }
    func has(_ s: String) -> Bool { buildFind(s, in: host.text.utf8) != nil }
    t.equal(host.command(["-j", "4"]), 0, "wbuild builds")
    t.check(has("OK: build/kernel.elf (swallow)\n") && has("OK: user/uses-all (swallow)\n") && has("OK: bootable ISOs\n") && !has("CACHED"), "everything", host.text)
    t.equal(String(decoding: host.read("objdump.txt") ?? [], as: UTF8.self),
            "-d --disassemble-symbols=kernel_main,ap_entry,$s6kernel11kernelEntryyyF,x_apEnterStack_y build/kernel.elf\n", "the entry points' names")
    let cachedAll = "CACHED: build/kernel.elf (swallow)\nCACHED: user/p-x (swallow)\nCACHED: user/p (swallow)\nCACHED: user/p_y (swallow)\n"
        + "CACHED: user/plain (swallow)\nCACHED: user/uses-all (swallow)\n"
        + "OK: user programs: p-x p p_y plain uses-all\nCACHED: bootable ISOs\nstatus 0"
    t.equal(script(), cachedAll, "build.sh finds wbuild's build cached: the same keys")
    let built = WBuildHost.shell("cat build/kernel.elf build/user/p build/user/uses-all build/rootfs/motd build/rootfs/bin/p")
    _ = script("WIFFER_REBUILD=1")
    t.equal(WBuildHost.shell("cat build/kernel.elf build/user/p build/user/uses-all build/rootfs/motd build/rootfs/bin/p"), built,
            "and builds the same itself")
    t.equal(host.command([]), 0, "wbuild after build.sh")
    t.check(has("wbuild: ok: 9 jobs, 8 cached"), "wbuild finds build.sh's build cached", host.text)
    for (variables, options) in buildModeList.dropFirst() {
        _ = script(variables)
        t.equal(host.command(options), 0, "wbuild after build.sh \(variables)")
        t.check(has("CACHED: bootable ISOs") && !has("OK: build") && has("CACHED: user/p"), "the same keys \(variables)", host.text)
    }
    _ = host.command([])
    _ = host.write("lib/a_c/a_c.swift", [0x20])
    t.equal(host.command([]), 0, "after an edit")
    t.check(has("CACHED: user/plain (swallow)") && has("CACHED: build/kernel.elf (swallow)") && has("OK: user/p_y (swallow)") && has("OK: user/uses-all"),
            "only its users are rebuilt", host.text)
    setenv("FAIL_ON", "p_y", 1)
    _ = host.write("lib/a_c/a_c.swift", [0x21])
    t.equal(host.command(["--compiler", "upstream", "-j", "1"]), 1, "a failing swiftc")
    t.check(has("swiftc: stand-in failure\nin: swiftc ") && has("FAILED: user/p_y: exit status 3\n") && !has("user/uses-all")
            && has("wbuild: failed: user/p_y"), "is reported, and stops the build", host.text)
    // An error of our compiler: no program, and nobody else makes one.
    setenv("FAIL_ON", "build/user/plain.o", 1)
    _ = host.write("user/plain/main.swift", [0x20])
    let failed = script()
    t.check(buildFind("swallow: stand-in failure", in: failed.utf8) != nil && failed.hasSuffix("status 3")
            && buildFind("OK: user/plain", in: failed.utf8) == nil && buildFind("OK: user programs", in: failed.utf8) == nil, "build.sh stops when our compiler fails", failed)
    t.check(buildFind("OK: build/kernel.elf (swallow)\n", in: failed.utf8) != nil, "after our compiler made the kernel", failed)
    t.equal(host.command(["-j", "1"]), 1, "and so does wbuild")
    t.check(has("in: build/tools/swallowc/swallow ") && has("FAILED: user/plain (swallow): exit status 3\n") && !has("in: swiftc"), "with our compiler's error", host.text)
    unsetenv("FAIL_ON")
    let made = script()
    t.check(buildFind("OK: user/plain (swallow)", in: made.utf8) != nil && made.hasSuffix("status 0"), "build.sh says what our compiler made", made)
    t.check(buildFind("CACHED: build/kernel.elf (swallow)\n", in: made.utf8) != nil, "with the kernel from before", made)
    // `swallow-programs` leaves the kernel to swiftc.
    let programs = script("WIFFER_COMPILER=swallow-programs")
    t.check(buildFind("OK: build/kernel.elf\n", in: programs.utf8) != nil && buildFind("CACHED: user/plain (swallow)\n", in: programs.utf8) != nil
            && programs.hasSuffix("status 0"), "or swiftc's, with the same programs", programs)
    setenv("FAIL_ON", "build/kernel.o", 1)
    _ = host.write("kernel.swift", [0x20])
    let stopped = script()
    t.check(buildFind("swallow: stand-in failure", in: stopped.utf8) != nil && stopped.hasSuffix("status 3")
            && buildFind("OK: build/kernel.elf", in: stopped.utf8) == nil, "build.sh stops when our compiler fails at the kernel", stopped)
    t.equal(host.command(["-j", "1"]), 1, "and so does wbuild")
    t.check(has("FAILED: build/kernel.elf (swallow): exit status 3\n") && !has("in: swiftc"), "with our compiler's error for the kernel", host.text)
    unsetenv("FAIL_ON")
    _ = WBuildHost.shell("mkdir user/new && echo > user/new/main.swift")
    let unlisted = script()
    t.check(buildFind("error: tools/swallow/compile/PROGRAMS doesn't list new\n", in: unlisted.utf8) != nil && unlisted.hasSuffix("status 1"),
            "build.sh stops at a program that isn't listed", unlisted)
    t.check(host.command([]) == 1 && has("PROGRAMS doesn't list new"), "and so does wbuild", host.text)
    _ = WBuildHost.shell("rm -r user/new")
    t.check(host.command([]) == 0 && has("OK: build/kernel.elf (swallow)"), "and run again", host.text)
    t.equal(host.command(["manifest"]), 0, "manifest")
    t.equal(host.command(["verify"]), 0, "verify")
    t.equal(WBuildHost.shell("(sha256sum -c build/manifest.sha256 2>/dev/null || shasum -a 256 -c build/manifest.sha256) | grep -c OK"), "9",
            "sha256sum -c reads the manifest")
}

let buildModeList: [(String, [String])] = [
    ("", []), ("WIFFER_ASM=swallow", ["--asm", "swallow"]), ("WIFFER_NOLTO=1", ["--nolto"]), ("WIFFER_LINKER=wld", ["--linker", "wld"]),
    ("WIFFER_COMPILER=upstream", ["--compiler", "upstream"]),
    ("WIFFER_COMPILER=upstream WIFFER_NOLTO=1", ["--compiler", "upstream", "--nolto"]),
    ("WIFFER_COMPILER=upstream WIFFER_LINKER=wld", ["--compiler", "upstream", "--linker", "wld"]),
    ("WIFFER_ASM=swallow WIFFER_LINKER=wld", ["--asm", "swallow", "--linker", "wld"]),
    ("WIFFER_COMPILER=sil-route", ["--compiler", "sil-route"]),
    ("WIFFER_COMPILER=sil-route-verified", ["--compiler", "sil-route-verified"]),
    ("WIFFER_COMPILER=sil-route WIFFER_SILOPT=1", ["--compiler", "sil-route", "--silopt", "1"]),
    ("WIFFER_COMPILER=sil-route-verified WIFFER_SILOPT=all", ["--compiler", "sil-route-verified", "--silopt", "all"]),
    ("WIFFER_COMPILER=swallow", ["--compiler", "swallow"]),
    ("WIFFER_STAGE1=1", ["--stage1"]),
    ("WIFFER_COMPILER=swallow-programs", ["--compiler", "swallow-programs"]),
    ("WIFFER_SILOPT=all", ["--silopt", "all"]), // Without the SIL route it says nothing.
]

/// This repository: build.sh's commands are wbuild's, in every mode.
func buildTreeTests(_ t: Tests) {
    t.section("this tree")
    let host = BuildFixtureHost()
    // Limine's files needn't be installed for a dry run.
    let share = WBuildHost.environment("LIMINE_SHARE")
    if share == nil && WBuildHost.shell("command -v limine").isEmpty { setenv("LIMINE_SHARE", "/no/limine", 1) }
    defer { if share == nil { unsetenv("LIMINE_SHARE") } }
    for (variables, options) in buildModeList {
        let want = WBuildHost.shell("\(variables) WIFFER_PRINT_COMMANDS=1 ./build.sh")
        t.equal(host.command(["--dry-run"] + options), 0, "dry run \(variables)")
        t.check(buildLines(want).count > 100, "build.sh prints its commands \(variables)")
        buildSameLines(t, host.text, want + "\n", "the same commands as build.sh \(variables)")
    }
    // Wiffer's commands are those of its reference, but for where the tools are: that is why both
    // make the same bytes.
    let here = BuildToolPaths.host(host.upstream(versions: false)?.unicodeTables ?? "?"), there = BuildToolPaths.wiffer
    let names = [("build/tools/wiffer-as", there.assembler), (here.linker, there.linker), (here.compiler, there.compiler),
                 ("@" + here.stdlib, "@" + there.stdlib), (here.unicodeTables, there.unicodeTables)]
    t.equal(host.command(["--dry-run", "--stage1"]), 0, "dry run of the reference")
    var reference: [String] = []
    for line in buildLines(host.text) {
        // The name of a command's program, and of the files it is given; llvm-nm and llvm-objdump only look.
        guard line.hasPrefix("build/tools/"), !line.hasPrefix("build/tools/wbuild ") else { continue }
        reference.append(buildJoin(line.split(separator: " ").map { w in names.first { $0.0 == w }?.1 ?? String(w) }))
    }
    t.equal(host.command(["--dry-run", "--stage1", "--toolchain", "swallow"]), 0, "dry run in Wiffer")
    var own = buildLines(host.text)
    t.check(own.count > 100 && own[0] == "find vendor/swift-stdlib -name '*.swift' | LC_ALL=C sort > build/stdlib.list" && own[own.count - 2].hasPrefix("wbuild tar build/rootfs.tar "),
            "the list first, the archive last")
    own = own.filter { !$0.hasPrefix("find ") && !$0.hasPrefix("wbuild ") && !$0.isEmpty }
    buildSameLines(t, buildJoin(own.map { $0 + "\n" }), buildJoin(reference.map { $0 + "\n" }), "the reference's commands, with Wiffer's tools")
    // The list that build.sh's compiler gets (tools/swallow/compile/build.sh).
    t.equal((try? buildSourceList(host, buildStdlibSources)) ?? [], Array((WBuildHost.shell("find vendor/swift-stdlib -name '*.swift' | LC_ALL=C sort") + "\n").utf8),
            "the same list as find and sort")
}
