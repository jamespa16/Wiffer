// /bin/js test262 <tarball> [--budget MS] [--stride N] [--filter S] [--quiet]
// (JS_ROADMAP T13): run the test262 tests in a tarball inside the OS, so the
// Embedded Swift build the system really runs (-Osize, no `description`,
// the user stack, the kernel's clocks and allocator) passes them too, not
// only hosttest. tests/test262_tar.py writes the tarball (`harness/...` and
// a sample of `test/...` plus fixtures); `./run.sh --test262-qemu` puts it
// on /disk, boots QEMU and checks the result.
//
// The per-test runner is the host's (lib/js/tests/jstest262_core.swift,
// compiled in through user/js/SRCS). What differs is its host: files come
// from the tarball, the budget is wall time (there is no CPU clock), and
// `$262.agent` has only the single-agent parts (sleep, monotonicNow, and a
// getReport with no reports): agent threads are hosttest-only (T9 decision),
// so a test that starts an agent is reported as "host-only", not run.
//
// Output: a FAIL line per failing test, a line per directory, then
//   test262: <pass> passed, <fail> failed, <skip> skipped, <host-only> host-only, <ms> ms
// Exit status 0 when nothing failed or was skipped (host-only tests are
// neither), 1 otherwise, 64 for bad usage or an unreadable tarball.

/// The regular files of a ustar/pax archive: path -> byte range.
func jsTarIndex(_ b: [UInt8]) -> [String: Range<Int>]? {
    func field(_ at: Int, _ n: Int) -> String {
        var end = at
        while end < at + n && b[end] != 0 { end += 1 }
        return String(decoding: b[at..<end], as: UTF8.self)
    }
    func octal(_ at: Int, _ n: Int) -> Int? {
        var v = 0
        var any = false
        for i in at..<(at + n) {
            let c = b[i]
            if c == 0 || c == 0x20 { if any { break } else { continue } }
            guard c >= 0x30 && c <= 0x37, v < 1 << 40 else { return nil }
            v = v * 8 + Int(c - 0x30)
            any = true
        }
        return v
    }
    var files: [String: Range<Int>] = [:]
    var off = 0
    var paxPath: String? = nil
    while off + 512 <= b.count {
        var zero = true
        for i in off..<(off + 512) where b[i] != 0 { zero = false; break }
        if zero { break }
        guard let size = octal(off + 124, 12) else { return nil }
        let type = b[off + 156]
        let data = off + 512
        guard data + size <= b.count else { return nil }
        var name = field(off, 100)
        if field(off + 257, 5) == "ustar" {
            let prefix = field(off + 345, 155)
            if !prefix.isEmpty { name = prefix + "/" + name }
        }
        if type == 0x78 {   // 'x': pax extended header for the next entry
            // Records: "<len> <key>=<value>\n".
            var i = data
            while i < data + size {
                var len = 0
                var j = i
                while j < data + size && b[j] >= 0x30 && b[j] <= 0x39 { len = len * 10 + Int(b[j] - 0x30); j += 1 }
                guard len > 0, i + len <= data + size, j < i + len, b[j] == 0x20 else { return nil }
                let rec = String(decoding: b[(j + 1)..<(i + len - 1)], as: UTF8.self)
                if rec.hasPrefix("path=") { paxPath = String(rec.dropFirst(5)) }
                i += len
            }
        } else if type == 0x30 || type == 0 {
            if let p = paxPath { name = p }
            paxPath = nil
            while name.hasPrefix("./") { name = String(name.dropFirst(2)) }
            files[name] = data..<(data + size)
        } else if type != 0x67 {   // 'g' (global pax) is ignored
            paxPath = nil
        }
        off = data + (size + 511) / 512 * 512
    }
    return files
}

func jsTest262Usage() -> Never {
    File.stderr.write("usage: js test262 <tarball> [--budget ms] [--stride n] [--filter substr] [--quiet]\n")
    Process.exit(64)
}

func jsRunTest262(_ args: [String]) -> Never {
    var tarPath: String? = nil
    var budget = 60_000
    var stride = 1
    var filter: String? = nil
    var quiet = false
    var i = 0
    while i < args.count {
        let a = args[i]
        i += 1
        if a == "--budget" || a == "--stride" || a == "--filter" {
            if i >= args.count { jsTest262Usage() }
            let v = args[i]
            i += 1
            if a == "--filter" { filter = v; continue }
            let n = jsNumberArg(v)
            if a == "--budget" { budget = max(1, n) } else { stride = max(1, n) }
        } else if a == "--quiet" {
            quiet = true
        } else if a.hasPrefix("-") || tarPath != nil {
            jsTest262Usage()
        } else {
            tarPath = a
        }
    }
    guard let path = tarPath else { jsTest262Usage() }
    var bytes: [UInt8] = []
    do throws(SysError) {
        let f = try File.open(path)
        bytes = try f.readAll()
        f.close()
    } catch {
        File.stderr.write("js: \(path): \(error.message)\n")
        Process.exit(64)
    }
    let tar = bytes
    bytes = []
    guard let index = jsTarIndex(tar) else {
        File.stderr.write("js: \(path): not a tar archive\n")
        Process.exit(64)
    }
    let info = jsShellSysInfo()
    let days = jsShellDaysFromCivil(Int(info.year), Int(info.month), Int(info.day))
    let epochBase = Double(days) * 86_400_000 + Double(info.hour) * 3_600_000 + Double(info.minute) * 60_000
        + Double(info.second) * 1000
    let bootBase = Time.now
    let host = JSTest262Host(
        readFile: { (p: String) -> [UInt8]? in
            guard let r = index[p] else { return nil }
            return Array(tar[r])
        },
        cpuMillis: { Time.now },
        wallMillis: { Time.now },
        monotonicMs: { Double(Time.now) },
        sleepMs: { (ms: Double) in
            if ms >= 1 { _ = Time.sleep(Int(ms)) } else { Process.yield() }
        },
        epochMs: { epochBase + Double(Time.now - bootBase) },
        testRoot: "test/",
        harnessDir: "harness/",
        intlData: { jsShellIntlData() })
    let runner = JSTest262Runner(host: host)
    runner.timeoutMs = budget
    runner.hostOnly = [("$262.agent.start", "host-only: agent threads ($262.agent.start; T9 decision)")]
    runner.installAgent = { (_: JSTest262Runner, realm: JSRealm, agent: JSValue) in
        // atomicsHelper.js binds getReport; with no agents there are no reports.
        realm.defineMethod(agent, "getReport", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in .null }
    }

    var tests: [String] = []
    for (p, _) in index where p.hasPrefix("test/") && p.hasSuffix(".js") && !jsTestHas(p, "_FIXTURE") {
        if let f = filter, !jsTestHas(p, f) { continue }
        tests.append(p)
    }
    // Byte order, as the host's `LC_ALL=C sort`.
    tests.sort { $0.utf8.lexicographicallyPrecedes($1.utf8) }
    if stride > 1 {
        var seen: [String: Int] = [:]
        tests = tests.filter { p in
            let key = jsTest262DirKey(relative: String(p.dropFirst(5)))
            let n = seen[key] ?? 0
            seen[key] = n + 1
            return n % stride == 0
        }
    }
    print("test262: \(tests.count) tests from \(path) (\(index.count) files), budget \(budget) ms per variant")

    var dirs: [String: JSTest262Dir] = [:]
    var hostOnly = 0
    var pass = 0, fail = 0, skip = 0
    let start = Time.now
    for (n, p) in tests.enumerated() {
        guard let r = index[p] else { continue }
        let src = Array(tar[r])
        let meta = jsTest262Meta(src)
        let t0 = Time.now
        let result = runner.run(path: p, src: src, meta: meta)
        let key = jsTest262DirKey(relative: String(p.dropFirst(5)))
        var d = dirs[key] ?? JSTest262Dir()
        d.milliseconds += Time.now - t0
        switch result.status {
        case .pass:
            d.pass += 1; pass += 1
        case .skip where result.message.hasPrefix("host-only"):
            hostOnly += 1
        case .skip:
            d.skip += 1; skip += 1
            print("SKIP \(p): \(result.message)")
        case .fail:
            d.fail += 1; fail += 1
            print("FAIL \(p): \(result.message)")
        }
        dirs[key] = d
        if !quiet && (n + 1) % 250 == 0 {
            print("test262: \(n + 1)/\(tests.count), \(fail) failed, \((Time.now - start) / 1000) s")
        }
    }
    for (k, d) in dirs.sorted(by: { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }) {
        print("test262 \(k) \(d.pass) \(d.fail) \(d.skip) \(d.milliseconds)")
    }
    print("test262: \(pass) passed, \(fail) failed, \(skip) skipped, \(hostOnly) host-only, \(Time.now - start) ms")
    Process.exit(fail == 0 && skip == 0 ? 0 : 1)
}
