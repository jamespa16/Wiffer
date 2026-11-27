// test262 runner core (JS_ROADMAP T13): what one test needs, shared by the
// host run (jstest262_run.swift, `./run.sh --test262` and `--hosttest js`)
// and the in-OS run (`/bin/js test262`, user/js/test262.swift, which
// compiles this file, jstest262_skip.swift and the metadata parser through
// user/js/SRCS). Nothing here uses host.h or libc: files, clocks and sleep
// come from a JSTest262Host, and the host adds its own `$262.agent` parts
// (hosttest: agent threads, jstest262_agent.swift).
//
// Each variant runs in a fresh realm: harness assert.js and sta.js, the
// test's `includes`, then the test itself, once sloppy and once strict unless
// a flag says otherwise (strict = the whole concatenation behind a "use
// strict" directive, as the official runner does). A per-variant budget
// (interruptHandler: CPU time and wall time) makes a hang a failure.

/// What the runner needs from the machine it runs on.
struct JSTest262Host {
    /// A file by its runner path (`testRoot`/... or `harnessDir`/...).
    var readFile: (String) -> [UInt8]?
    /// The budget's clocks, in ms: CPU time (wall time where there is none)
    /// and wall time.
    var cpuMillis: () -> Int
    var wallMillis: () -> Int
    /// Agent hooks: a monotonic clock, sleep, and the Date clock.
    var monotonicMs: () -> Double
    var sleepMs: (Double) -> Void
    var epochMs: () -> Double
    /// Where tests and harness files are: "build/test262/test/" and
    /// "build/test262/harness/" on the host, "test/" and "harness/" in a
    /// tarball.
    var testRoot: String
    var harnessDir: String
    /// T12: the CLDR + tzdata file (rootfs/share/intl.dat), if the machine has it.
    var intlData: (() -> [UInt8]?)? = nil
}

/// HOOK (Phase 9E, Promise and microtasks): run the realm's job queue to
/// completion. nil = async tests are skipped. T9: a `let` (agent threads
/// share no mutable globals); pending Atomics.waitAsync waits are settled
/// too, until `done` says the test finished or the budget runs out.
let jsTest262DrainJobs: ((JSRealm, () -> Bool) -> Void)? = { (realm: JSRealm, done: () -> Bool) in
    _ = realm.runJobs()
    while realm.hasPendingAsyncWaits && !done() {
        if let h = realm.runtime.interruptHandler, h(realm) { break }
        if !realm.pollAsyncWaits() { realm.agent.sleep?(0.5) }
        _ = realm.runJobs()
    }
}

final class JSTest262Budget {
    var deadline = 0
    /// T9: wall-clock deadline too: agents sleep and wait, which the
    /// CPU-time deadline does not see.
    var wallDeadline = 0
    var calls = 0
    var hit = false
}

enum JSTest262Status { case pass, fail, skip }

/// print() lines of one variant (a class: the print handler appends).
final class JSTest262Printed {
    var lines: [String] = []
    var done = false
}

struct JSTest262Result {
    var status: JSTest262Status
    var message: String
}

struct JSTest262Dir {
    var pass = 0
    var fail = 0
    var skip = 0
    var milliseconds = 0
}

final class JSTest262Runner {
    let budget = JSTest262Budget()
    let runtime: JSRuntime
    let host: JSTest262Host
    var harness: [String: [UInt8]] = [:]
    var gcStress = false
    // [[CanBlock]] of the main agent, selected per variant from the
    // CanBlockIsTrue / CanBlockIsFalse flags (T9: Atomics.wait).
    var canBlock = false
    var timeoutMs = 4000
    /// Host additions to each variant's `$262.agent` (after sleep and
    /// monotonicNow), and cleanup after the variant (hosttest: agent threads).
    var installAgent: ((JSTest262Runner, JSRealm, JSValue) -> Void)? = nil
    var endVariant: (() -> Void)? = nil
    /// Source substrings of tests this host cannot run, with the reason
    /// ("host-only: ..."; the QEMU run's agent threads). Reported as skips
    /// with that reason; empty on the host, where every test runs.
    var hostOnly: [(needle: String, reason: String)] = []

    init(host: JSTest262Host, heapBytes: Int = 128 << 20) {
        self.host = host
        var lim = JSLimits()
        lim.heapBytes = heapBytes
        runtime = JSRuntime(limits: lim)
        runtime.intlDataLoader = host.intlData   // T12: CLDR + tzdata
        let b = budget
        runtime.interruptHandler = { (realm: JSRealm) -> Bool in
            b.calls += 1
            if host.cpuMillis() > b.deadline || host.wallMillis() > b.wallDeadline { b.hit = true; return true }
            return false
        }
    }

    /// True (and the budget marked hit) once the variant is out of time.
    func overBudget() -> Bool {
        if host.cpuMillis() > budget.deadline || host.wallMillis() > budget.wallDeadline { budget.hit = true; return true }
        return false
    }

    func harnessFile(_ name: String) -> [UInt8]? {
        if let h = harness[name] { return h }
        guard let src = host.readFile(host.harnessDir + name) else { return nil }
        harness[name] = src
        return src
    }

    func skipReason(_ meta: JSTest262Meta, _ src: [UInt8]) -> String? {
        for f in meta.features where jsTest262RunSkipFeatures.contains(f) { return "feature " + f }
        if meta.async && jsTest262DrainJobs == nil { return "async" }
        let text = String(decoding: src, as: UTF8.self)
        for entry in jsTest262RunSkipSource where jsTestHas(text, entry.needle) { return entry.reason }
        for entry in hostOnly where jsTestHas(text, entry.needle) { return entry.reason }
        return nil
    }

    /// One variant (sloppy or strict) in a fresh realm.
    func runVariant(_ meta: JSTest262Meta, _ src: [UInt8], strict: Bool, path: String) -> JSTest262Result {
        if meta.flags.contains("CanBlockIsFalse") && meta.flags.contains("CanBlockIsTrue") {
            return JSTest262Result(status: .fail, message: "conflicting CanBlock flags")
        }
        // No flag: the main agent can block, as in the shells test262 is
        // written against (atomicsHelper's safeBroadcast calls Atomics.wait).
        canBlock = !meta.flags.contains("CanBlockIsFalse")
        // non-deterministic is informational: it never suppresses failures.
        var text: [UInt8] = []
        if strict && !meta.module { text += Array("\"use strict\";\n".utf8) }
        if !meta.raw {
            var files = ["assert.js", "sta.js"]
            if meta.async { files.append("doneprintHandle.js") }
            for inc in meta.includes where !files.contains(inc) { files.append(inc) }
            for f in files {
                guard let h = harnessFile(f) else { return JSTest262Result(status: .fail, message: "missing harness file " + f) }
                text += h
                text.append(0x0A)
            }
        }
        if !meta.module { text += src }
        budget.calls = 0
        budget.hit = false
        budget.deadline = host.cpuMillis() + (gcStress ? timeoutMs * 20 : timeoutMs)
        budget.wallDeadline = host.wallMillis() + (gcStress ? timeoutMs * 40 : timeoutMs * 6)
        defer { endVariant?() }   // T9: no agent outlives its test
        let realm = runtime.makeRealm()
        realm.heap.gcEveryAllocation = gcStress
        realm.agent.canBlock = canBlock
        realm.agent.clock = host.monotonicMs
        realm.agent.sleep = host.sleepMs
        realm.nowMs = host.epochMs
        let printedBox = JSTest262Printed()
        realm.printHandler = { (s: String) in
            printedBox.lines.append(s)
            if jsTestHas(s, "Test262:AsyncTest") { printedBox.done = true }
        }
        let asyncDone = { () -> Bool in printedBox.done }
        installHost(realm)
        // Dynamic import is also available to script tests and their harness.
        // T7: '<module source>' is the host's module with a source-phase
        // object (source-phase-imports-module-source).
        let readFile = host.readFile
        realm.moduleRequestLoader = { (_: JSRealm, req: JSModuleRequest, ref: String) -> JSModuleLoadResult in
            let spec = req.specifier
            if spec == "<module source>" { return .moduleSource(url: spec, className: "Test262ModuleSource") }
            let url = jsTest262ResolveModule(spec, (ref.isEmpty || ref == "eval" || ref.hasPrefix("<")) ? path : ref)
            guard let bytes = readFile(url) else { return .error("Cannot find module '" + spec + "'") }
            return .source(url: url, bytes: bytes)
        }
        // Separate compilation and linking from evaluation for negative tests.
        // Otherwise a runtime SyntaxError could falsely satisfy a parse test.
        if !meta.negativePhase.isEmpty {
            let depth = realm.heap.rootDepth
            var phase = "parse"
            do throws(JSThrow) {
                if meta.module {
                    let root = try realm.registerModule(url: path, bytes: src)
                    phase = "resolution"
                    if !meta.negativeParse {
                        try realm.loadModuleGraph(root)
                        try realm.linkModule(root)
                    }
                } else {
                    var source = strict && !meta.raw ? Array("\"use strict\";\n".utf8) : []
                    source += src
                    _ = try realm.compileScriptClosure(source, name: path, eval: false, strict: false)
                }
                realm.heap.popRoots(to: depth)
            } catch {
                realm.heap.popRoots(to: depth)
                let e = realm.uncaught()
                let expectedPhase = meta.negativeParse ? "parse" : meta.negativePhase
                if phase != expectedPhase {
                    return JSTest262Result(status: .fail, message: "expected error during " + expectedPhase + ", got " + phase + ": " + e.message)
                }
                return negativeResult(meta, e, realm)
            }
            if meta.negativeParse || meta.negativePhase == "resolution" {
                return JSTest262Result(status: .fail, message: "expected " + meta.negativeType + " during " + meta.negativePhase + ", phase completed")
            }
        }
        var completion = realm.evaluate(source: text, name: path)
        if meta.module, case .normal = completion {
            completion = realm.evaluateModule(source: src, name: path)
            if case .normal(let p) = completion {
                let keep = realm.heap.retain(p)
                if let drain = jsTest262DrainJobs { drain(realm, asyncDone) }
                let pv = realm.heap.persistent[keep.slot]
                if realm.promiseState(pv) == .rejected {
                    realm.heap.release(keep)
                    _ = realm.throwValue(realm.promiseResult(pv))
                    let u = realm.uncaught()
                    completion = .exception(u)
                } else {
                    realm.heap.release(keep)
                }
            }
        } else if meta.async, let drain = jsTest262DrainJobs {
            drain(realm, asyncDone)
        }
        switch completion {
        case .terminated(let why):
            return JSTest262Result(status: .fail, message: budget.hit ? "timeout" : "terminated: \(why)")
        case .exception(let e):
            if meta.negativePhase.isEmpty {
                return JSTest262Result(status: .fail, message: e.message)
            }
            return negativeResult(meta, e, realm)
        case .normal:
            if !meta.negativePhase.isEmpty {
                return JSTest262Result(status: .fail, message: "expected \(meta.negativeType) (\(meta.negativePhase)), ran to completion")
            }
            if meta.async {
                var done = false
                for line in printedBox.lines {
                    if jsTestHas(line, "Test262:AsyncTestFailure") { return JSTest262Result(status: .fail, message: line) }
                    if jsTestHas(line, "Test262:AsyncTestComplete") { done = true }
                }
                if !done { return JSTest262Result(status: .fail, message: "async test never completed") }
            }
            return JSTest262Result(status: .pass, message: "")
        }
    }

    /// INTERPRETING.md compares the thrown value's constructor name, not
    /// its display string (which can contain misleading error names).
    func negativeResult(_ meta: JSTest262Meta, _ e: JSUncaughtException, _ realm: JSRealm) -> JSTest262Result {
        let depth = realm.heap.rootDepth
        _ = realm.heap.root(e.value)
        defer { realm.heap.popRoots(to: depth) }
        do throws(JSThrow) {
            let constructor = try realm.getV(e.value, realm.heap.key("constructor"))
            _ = realm.heap.root(constructor)
            let name = try realm.getV(constructor, realm.heap.names.name)
            if name.isString && realm.heap.swiftString(name) == meta.negativeType {
                return JSTest262Result(status: .pass, message: "")
            }
        } catch {}
        return JSTest262Result(status: .fail, message: "expected " + meta.negativeType + " (" + meta.negativePhase + "), got " + e.message)
    }

    /// `$262`: evalScript, gc, global, detachArrayBuffer (9E),
    /// clearKeptObjects, createRealm (T8: a new realm in the same agent,
    /// with its own `$262`), IsHTMLDDA (T12), and `agent` with sleep and
    /// monotonicNow; the host adds the rest of `agent` (installAgent).
    @discardableResult
    func installHost(_ realm: JSRealm) -> JSValue {
        let o = realm.heap.newObject(proto: realm.objectPrototype)
        let r = realm.heap.root(o)
        realm.defineGlobal("$262", o)
        realm.defineValue(o, "global", realm.global, [.writable, .configurable])
        realm.defineValue(o, "AbstractModuleSource", realm.abstractModuleSource, [.writable, .configurable])
        realm.defineMethod(o, "gc", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            realm.heap.collectGarbage()
            return .undefined
        }
        realm.defineMethod(o, "detachArrayBuffer", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            if !realm.detachArrayBuffer(args[0]) { throw realm.throwTypeError("not an ArrayBuffer") }
            return .null
        }
        realm.defineMethod(o, "clearKeptObjects", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            realm.clearKeptObjects()
            return .undefined
        }
        // evalScript runs in the realm of this `$262` (natives run in their
        // own realm, so that is the current one).
        realm.defineMethod(o, "evalScript", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let s = try realm.toStringValue(args[0])
            let bytes = Array(realm.heap.swiftString(s).utf8)
            switch realm.evaluate(source: bytes, name: "<evalScript>") {
            case .normal(let v): return v
            case .exception(let e): throw realm.throwValue(e.value)
            case .terminated: throw JSThrow()
            }
        }
        realm.defineMethod(o, "createRealm", length: 0) { [unowned(unsafe) self] (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let id = try realm.createRealm()
            return try realm.inRealm(id) { () throws(JSThrow) -> JSValue in self.installHost(realm) }
        }
        // T12: an object with [[IsHTMLDDA]] (jshtmldda.swift).
        let dda = realm.newHTMLDDA()
        _ = realm.heap.root(dda)
        realm.defineValue(o, "IsHTMLDDA", dda, [.writable, .configurable])
        let agent = realm.heap.newObject(proto: realm.objectPrototype)
        _ = realm.heap.root(agent)
        realm.defineValue(o, "agent", agent, [.writable, .configurable])
        jsTest262DefineSleepAndClock(realm, agent, clock: host.monotonicMs, sleep: host.sleepMs) { [unowned(unsafe) self] in self.overBudget() }
        installAgent?(self, realm, agent)
        realm.heap.popRoots(to: r.slot)
        return o
    }

    func run(path: String, src: [UInt8], meta: JSTest262Meta) -> JSTest262Result {
        if !path.hasPrefix(host.testRoot + "intl402/"), let why = skipReason(meta, src) { return JSTest262Result(status: .skip, message: why) }
        var variants: [Bool] = []
        if meta.raw { variants = [false] } else if meta.onlyStrict || meta.module { variants = [true] } else if meta.noStrict { variants = [false] } else { variants = [false, true] }
        for strict in variants {
            let r = runVariant(meta, src, strict: strict, path: path)
            if r.status != .pass {
                return JSTest262Result(status: r.status, message: (strict ? "[strict] " : "[sloppy] ") + r.message)
            }
        }
        return JSTest262Result(status: .pass, message: "")
    }
}

/// `sleep(ms)` and `monotonicNow()` on an agent object; sleep wakes every
/// millisecond to ask `stop` (true: terminate the script).
func jsTest262DefineSleepAndClock(_ realm: JSRealm, _ agent: JSValue, clock: @escaping () -> Double,
                                  sleep: @escaping (Double) -> Void, stop: @escaping () -> Bool) {
    realm.defineMethod(agent, "sleep", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let ms = try realm.toNumber(args[0])
        let end = clock() + (ms.isNaN ? 0 : ms)
        while true {
            let now = clock()
            if now >= end { break }
            if stop() {
                realm.heap.requestTermination(.interrupted)
                throw JSThrow()
            }
            sleep(min(1, end - now))
        }
        return .undefined
    }
    realm.defineMethod(agent, "monotonicNow", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        .number(clock())
    }
}

/// A module specifier relative to the importing file (./x.js, ../x.js).
func jsTest262ResolveModule(_ spec: String, _ referrer: String) -> String {
    var parts = referrer.split(separator: "/", omittingEmptySubsequences: false).map { String($0) }
    if !parts.isEmpty { parts.removeLast() }
    for c in spec.split(separator: "/", omittingEmptySubsequences: false) {
        if c == "." { continue }
        if c == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
        parts.append(String(c))
    }
    return parts.joined(separator: "/")
}

/// The results directory of a test: test/<a>/<b> (annexB one level
/// deeper, harness as a whole), from its path below the test root.
func jsTest262DirKey(relative path: String) -> String {
    let c = path.split(separator: "/")
    if c.count < 2 { return "?" }
    if c[0] == "harness" { return "harness" }
    var key = String(c[0]) + "/" + String(c[1])
    if c[0] == "annexB" && c.count > 3 { key += "/" + String(c[2]) }
    return key
}

func jsTestHas<S: StringProtocol>(_ s: S, _ p: String) -> Bool {
    let a = Array(s.utf8), b = Array(p.utf8)
    if b.isEmpty { return true }
    if a.count < b.count { return false }
    for i in 0...(a.count - b.count) where a[i] == b[0] {
        var ok = true
        for j in 1..<b.count where a[i + j] != b[j] { ok = false; break }
        if ok { return true }
    }
    return false
}

struct JSTest262Meta {
    /// negative: phase parse or early (parse-only run).
    var negativeParse = false
    var negativePhase = ""
    var negativeType = ""
    var onlyStrict = false
    var noStrict = false
    var module = false
    var raw = false
    var async = false
    var features: [String] = []
    var includes: [String] = []
    var flags: [String] = []
}

/// The frontmatter (/*--- ... ---*/) of a test262 file: flags, includes,
/// features and negative phase/type. (Shared by the parse-only run, the
/// execution runner and the in-OS run.)
func jsTest262Meta(_ src: [UInt8]) -> JSTest262Meta {
    var m = JSTest262Meta()
    func find(_ pat: String, from: Int) -> Int {
        let p = Array(pat.utf8)
        var i = from
        while i + p.count <= src.count {
            if src[i] == p[0] {
                var ok = true
                for j in 1..<p.count where src[i + j] != p[j] { ok = false; break }
                if ok { return i }
            }
            i += 1
        }
        return -1
    }
    let a = find("/*---", from: 0)
    if a < 0 { return m }
    let b = find("---*/", from: a)
    if b < 0 { return m }
    var lines: [String] = []
    var ls = a
    var i = a
    while i <= b {
        if i == b || src[i] == 0x0A || src[i] == 0x0D {
            lines.append(String(decoding: src[ls..<i], as: UTF8.self))
            if i < b && src[i] == 0x0D && src[i + 1] == 0x0A { i += 1 }
            ls = i + 1
        }
        i += 1
    }
    func items(_ s: Substring) -> [String] {
        var out: [String] = []
        for f in s.split(separator: ",") {
            let t = String(f.filter { $0 != " " && $0 != "[" && $0 != "]" && $0 != "\t" })
            if !t.isEmpty { out.append(t) }
        }
        return out
    }
    var cur = ""
    for line in lines {
        let trimmed = line.drop(while: { $0 == " " })
        let indented = line.first == " "
        if !indented {
            cur = ""
            for key in ["negative", "features", "includes", "flags"] where trimmed.hasPrefix(key + ":") {
                cur = key
                let rest = trimmed.dropFirst(key.count + 1)
                let list = items(rest)
                switch key {
                case "features": m.features += list
                case "includes": m.includes += list
                case "flags": m.flags += list
                default: break
                }
            }
            continue
        }
        if cur == "negative" {
            if trimmed.hasPrefix("phase:") {
                m.negativePhase = String(trimmed.dropFirst(6).filter { $0 != " " })
                if m.negativePhase == "parse" || m.negativePhase == "early" { m.negativeParse = true }
            } else if trimmed.hasPrefix("type:") {
                m.negativeType = String(trimmed.dropFirst(5).filter { $0 != " " })
            }
        } else if trimmed.hasPrefix("- ") {
            let item = String(trimmed.dropFirst(2).filter { $0 != " " })
            switch cur {
            case "features": m.features.append(item)
            case "includes": m.includes.append(item)
            case "flags": m.flags.append(item)
            default: break
            }
        }
    }
    m.onlyStrict = m.flags.contains("onlyStrict")
    m.noStrict = m.flags.contains("noStrict") || m.flags.contains("raw")
    m.module = m.flags.contains("module")
    m.raw = m.flags.contains("raw")
    m.async = m.flags.contains("async")
    return m
}
