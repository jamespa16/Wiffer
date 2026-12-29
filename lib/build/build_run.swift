// Runs a plan's jobs, several at a time. Each job's steps run in turn, one
// child process at once; its output is collected and printed as one piece,
// in the jobs' order, whatever order they finish in.

struct BuildRunOptions {
    var jobs = 4
    var memoryMB = 4096
    /// Ignore the cache.
    var force = false
    /// Say at once when a job ends and how long it took, and have our compiler print its times and
    /// memory. (Its output isn't changed by that, so it isn't part of the keys.)
    var times = false
}

/// How a child ended, in words. (Wiffer's WaitStatus: exit codes below 0x100;
/// the host driver turns a signal n into 128 + n, as shells do.)
func buildStatusText(_ status: Int) -> String {
    if status & ~0xFF == 0 { return "exit status \(status)" }
    if status & 0x100 != 0 { return "crashed (exception \(status >> 16))" }
    return "killed"
}

/// kernel_main, ap_entry and their Swift continuations: build.sh's awk over
/// llvm-nm's "address type name" lines.
func buildEntrySymbolList(_ nm: [UInt8]) -> String {
    var out = "kernel_main,ap_entry"
    for line in nm.split(separator: 0x0A) {
        let f = line.split(whereSeparator: { $0 == 0x20 || $0 == 0x09 })
        guard f.count >= 3 else { continue }
        if buildFind("kernelEntry", in: f[2]) != nil || buildFind("apEnterStack", in: f[2]) != nil {
            out += "," + String(decoding: f[2], as: UTF8.self)
        }
    }
    return out
}

/// %xmm or %ymm anywhere in a disassembly.
func buildMentionsSIMD(_ text: [UInt8]) -> Bool {
    guard text.count >= 4 else { return false }
    for i in 0...(text.count - 4)
    where text[i] == 0x25 && (text[i + 1] == 0x78 || text[i + 1] == 0x79) && text[i + 2] == 0x6D && text[i + 3] == 0x6D {
        return true
    }
    return false
}

/// `.listSources`: what `find <directory> -name '*.swift' | LC_ALL=C sort` prints.
func buildSourceList<H: BuildHost>(_ host: H, _ directory: String) throws(BuildError) -> [UInt8] {
    var paths: [String] = []
    buildWalk(host, directory) { if $0.hasSuffix(".swift") { paths.append($0) } }
    guard !paths.isEmpty else { throw BuildError(message: "no .swift files in \(directory)") }
    var out: [UInt8] = []
    for p in paths.sorted(by: buildPrecedes) { out += Array(p.utf8) + [0x0A] }
    return out
}

final class BuildRunner<H: BuildHost> {
    private struct Job {
        var step = 0
        var key = ""
        var token = -1
        var output: [UInt8] = []
        var symbols = ""
        var logs = false
        var started = 0
    }

    /// Most of a step's output that is kept.
    static var logLimit: Int { 1 << 20 }

    private let host: H
    private let plan: BuildPlan
    private let options: BuildRunOptions
    private let keys: BuildKeys<H>?
    private var state: [Job]
    private var shown = 0
    private var startedAt = 0
    private(set) var scheduler: BuildScheduler
    private(set) var cached = 0

    init(_ host: H, _ plan: BuildPlan, _ options: BuildRunOptions) {
        self.host = host
        self.plan = plan
        self.options = options
        var stamped = false
        for j in plan.jobs where j.stamp != nil { stamped = true }
        keys = stamped ? BuildKeys(host, plan) : nil
        state = [Job](repeating: Job(), count: plan.jobs.count)
        scheduler = BuildScheduler(needs: plan.jobs.map { $0.needs }, memory: plan.jobs.map { $0.memoryMB },
                                   maxJobs: options.jobs, memoryLimit: options.memoryMB)
    }

    /// True if every job succeeded.
    func run() -> Bool {
        startedAt = host.milliseconds()
        while true {
            while let i = scheduler.next() { begin(i) }
            show(all: false)
            if scheduler.running == 0 { break }
            guard let exit = host.waitAny() else {
                // Our children are gone without a trace: give up on them.
                for i in state.indices where state[i].token >= 0 { end(i, "lost its process") }
                continue
            }
            guard let i = state.firstIndex(where: { $0.token == exit.token }) else { continue }
            state[i].token = -1
            stepEnded(i, exit.status)
        }
        show(all: true)
        return scheduler.failed.isEmpty && scheduler.finished
    }

    /// Print finished jobs' output, as far as it's in order; `all`: every one's.
    private func show(all: Bool) {
        while shown < state.count && (all || scheduler.isDone(shown)) {
            if !state[shown].output.isEmpty { host.output(state[shown].output) }
            state[shown].output = []
            shown += 1
        }
    }

    private func log(_ i: Int, _ line: String) { state[i].output += Array((line + "\n").utf8) }

    private func stampPath(_ stamp: String) -> String { "build/cache/" + stamp }
    private func logPath(_ i: Int, _ kind: String) -> String { "build/cache/log-\(i).\(kind)" }

    private func begin(_ i: Int) {
        let job = plan.jobs[i]
        state[i].started = host.milliseconds()
        do throws(BuildError) {
            if let stamp = job.stamp, let keys {
                state[i].key = keys.key(job)
                if !options.force, host.read(stampPath(stamp)) ?? [] == Array((state[i].key + "\n").utf8),
                   job.outputs.allSatisfy({ host.isFile($0) }) {
                    log(i, "CACHED: " + job.label)
                    cached += 1
                    scheduler.finish(i, ok: true)
                    return
                }
                if !host.removeFile(stampPath(stamp)) { throw BuildError(message: "can't remove \(stampPath(stamp))") }
            }
            try host.makeDirectories("build/cache")
            for o in job.outputs { if let d = buildParent(o) { try host.makeDirectories(d) } }
        } catch {
            end(i, error.message)
            return
        }
        advance(i)
    }

    /// Run steps until one has to be waited for, or all are done.
    private func advance(_ i: Int) {
        let job = plan.jobs[i]
        while state[i].step < job.steps.count {
            do throws(BuildError) {
                switch job.steps[state[i].step] {
                case .run(let argv, let stdout):
                    try start(i, argv, stdout: stdout)
                    return
                case .runQuiet(let argv), .refuseOutput(let argv, _), .refuseMatch(let argv, _), .listSymbols(let argv):
                    try start(i, argv, stdout: nil)
                    return
                case .refuseSIMD(let argv):
                    let symbols = state[i].symbols
                    try start(i, argv.map { a in
                        a.hasSuffix(buildEntrySymbols) ? String(a.dropLast(buildEntrySymbols.count)) + symbols : a
                    }, stdout: nil)
                    return
                case .prepend(let line, let input, let output):
                    guard let bytes = host.read(input) else { throw BuildError(message: "can't read \(input)") }
                    guard host.write(output, Array((line + "\n").utf8) + bytes) else {
                        throw BuildError(message: "can't write \(output)")
                    }
                case .listSources(let directory, let output):
                    guard host.write(output, try buildSourceList(host, directory)) else {
                        throw BuildError(message: "can't write \(output)")
                    }
                case .tar(let output, let parts):
                    guard host.write(output, try buildTar(host, parts)) else {
                        throw BuildError(message: "can't write \(output)")
                    }
                }
            } catch {
                end(i, error.message)
                return
            }
            state[i].step += 1
        }
        for o in job.outputs where !host.isFile(o) {
            end(i, "the commands succeeded, but there is no \(o)")
            return
        }
        if let stamp = job.stamp, !host.write(stampPath(stamp), Array((state[i].key + "\n").utf8)) {
            end(i, "can't write \(stampPath(stamp))")
            return
        }
        end(i, nil)
    }

    private func start(_ i: Int, _ argv: [String], stdout: String?) throws(BuildError) {
        // Errors and ordinary output share a file, so they stay in sequence;
        // a step whose output is wanted for itself has its own.
        let errors = logPath(i, "err")
        var out = errors
        if let stdout { out = stdout } else if separate(plan.jobs[i].steps[state[i].step]) { out = logPath(i, "out") }
        state[i].logs = true
        var argv = argv
        if options.times, argv[0] == plan.compiler, argv.count > 1, argv[1] != "check" { argv.insert("SWALLOW_TIMES=1", at: 1) }
        guard let token = host.spawn(argv, stdout: out, stderr: errors) else {
            throw BuildError(message: "can't run \(argv.first ?? "")")
        }
        state[i].token = token
    }

    private func separate(_ step: BuildStep) -> Bool {
        switch step {
        case .run: return false
        default: return true
        }
    }

    private func stepEnded(_ i: Int, _ status: Int) {
        let step = plan.jobs[i].steps[state[i].step]
        var errors = host.read(logPath(i, "err")) ?? []
        if errors.count > Self.logLimit { errors = Array(errors.prefix(Self.logLimit)) + Array("\n[output cut]\n".utf8) }
        let out = separate(step) ? host.read(logPath(i, "out")) ?? [] : []
        var failure: String? = status == 0 ? nil : buildStatusText(status)
        switch step {
        case .runQuiet:
            errors = []
            state[i].output += out
        case .refuseOutput(_, let message):
            if failure == nil && !out.isEmpty {
                failure = message
                state[i].output += out
            }
        case .refuseMatch(_, let message):
            failure = status == 1 ? nil : status == 0 ? message : failure
        case .listSymbols:
            state[i].symbols = buildEntrySymbolList(out)
        case .refuseSIMD:
            if failure == nil && buildMentionsSIMD(out) {
                failure = "SSE instructions in \(state[i].symbols) (runs before SSE is enabled)"
            }
        case .run, .prepend, .listSources, .tar: break
        }
        state[i].output += errors
        if let failure {
            var line = step.text
            if line.utf8.count > 300 { line = String(line.prefix(300)) + " ..." }
            log(i, "in: " + line)
            end(i, failure)
            return
        }
        state[i].step += 1
        advance(i)
    }

    /// `failure` nil: the job succeeded.
    private func end(_ i: Int, _ failure: String?) {
        state[i].token = -1
        if state[i].logs {
            _ = host.removeFile(logPath(i, "err"))
            _ = host.removeFile(logPath(i, "out"))
        }
        if options.times {
            let now = host.milliseconds()
            host.say("wbuild: \(now - startedAt) ms: \(plan.jobs[i].label) \(failure == nil ? "took" : "failed after") \(now - state[i].started) ms")
        }
        log(i, failure.map { "FAILED: \(plan.jobs[i].label): \($0)" } ?? "OK: " + plan.jobs[i].label)
        scheduler.finish(i, ok: failure == nil)
    }
}
