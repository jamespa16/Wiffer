// The wbuild command, for both drivers.

let buildUsage = """
    usage: wbuild [options] [target...]     build (all, or: kernel, rootfs, a program's name)
           wbuild keys                      print every job's cache key
           wbuild manifest [file]           write the products' SHA-256 (build/manifest.sha256)
           wbuild verify [file [target...]] compare the products, or these ones, with a manifest
           wbuild install                   put the kernel and rootfs into /boot, keep the running ones
           wbuild install --previous        go back to the ones kept
           wbuild tar <out> <name>=<path>...   a rootfs archive on its own
           wbuild jobs <file>               run a job list: `name [after a,b] : command args`
    options: -n, --dry-run     print the commands, in order, and run nothing
             -j <n>            jobs at once
             -m <MiB>          memory for the jobs at once
             -B, --force       ignore the cache
             --times           report each job as it ends, and the compiler's times and memory
             --stage1          the compiler itself, too
             --toolchain upstream|swallow   (the build host's tools, or Wiffer's own)
           with upstream:
             --asm clang|swallow   --linker lld|wld   --nolto
             --compiler swallow|swallow-programs|upstream|sil-route|sil-route-verified   --silopt 0|1|all
             --swift-resources <dir>  --host-embedded <dir>  --limine-share <dir>
    """

struct BuildOptions {
    var toolset: BuildToolset
    var modes = BuildModes()
    var run = BuildRunOptions()
    var dryRun = false
    /// install --previous.
    var previous = false
    /// Overrides for what the host finds itself.
    var resources: String? = nil
    var hostEmbedded: String? = nil
    var limineShare: String? = nil
    var words: [String] = []

    init(toolset: BuildToolset) { self.toolset = toolset }

    /// `args` without the program's name.
    mutating func parse(_ args: [String]) throws(BuildError) {
        var i = 0
        func value(_ option: String) throws(BuildError) -> String {
            i += 1
            guard i < args.count else { throw BuildError(message: "\(option) needs a value") }
            return args[i]
        }
        func number(_ option: String, _ text: String, max: Int) throws(BuildError) -> Int {
            guard let n = buildNumber(text, max: max), n > 0 else { throw BuildError(message: "bad \(option): \(text)") }
            return n
        }
        while i < args.count {
            let a = args[i]
            switch a {
            case "-n", "--dry-run": dryRun = true
            case "-B", "--force": run.force = true
            case "--previous": previous = true
            case "--times": run.times = true
            case "-j": run.jobs = try number(a, try value(a), max: BuildLimit.jobs)
            case "-m": run.memoryMB = try number(a, try value(a), max: 1 << 30)
            case "--nolto": modes.noLTO = true
            case "--toolchain": toolset = try choose(a, try value(a), "upstream", "swallow") ? .swallow : .upstream
            case "--asm": modes.swallowAsm = try choose(a, try value(a), "clang", "swallow")
            case "--linker": modes.wld = try choose(a, try value(a), "lld", "wld")
            case "--compiler":
                let v = try value(a)
                modes.silVerify = v == "sil-route-verified"
                modes.ownPrograms = v == "swallow-programs"
                modes.ownKernel = v == "swallow"
                modes.silRoute = modes.ownPrograms ? false : modes.silVerify ? true : try choose(a, v, "upstream", "sil-route")
            case "--stage1": modes.stage1 = true
            case "--silopt":
                switch try value(a) {
                case "0": modes.silOpt = .none
                case "1": modes.silOpt = .programs
                case "all": modes.silOpt = .all
                default: throw BuildError(message: "bad --silopt: \(args[i]) (0, 1 or all)")
                }
            case "--swift-resources": resources = try value(a)
            case "--host-embedded": hostEmbedded = try value(a)
            case "--limine-share": limineShare = try value(a)
            default:
                if a.hasPrefix("-j"), a.utf8.count > 2 {
                    run.jobs = try number("-j", String(a.dropFirst(2)), max: BuildLimit.jobs)
                } else if a.hasPrefix("-") {
                    throw BuildError(message: "unknown option: \(a)")
                } else {
                    words.append(a)
                }
            }
            i += 1
        }
        if modes.stage1 { modes.stage1 = true } // Whatever --asm and --linker said.
        if modes.stage1 && !modes.ownKernel { throw BuildError(message: "--stage1 goes with --compiler swallow (the default)") }
        if previous && words.first != "install" { throw BuildError(message: "--previous goes with install") }
    }

    /// True for the second choice.
    private func choose(_ option: String, _ value: String, _ first: String, _ second: String) throws(BuildError) -> Bool {
        if value == second { return true }
        if value == first { return false }
        throw BuildError(message: "bad \(option): \(value) (\(first) or \(second))")
    }
}

/// The plan the options ask for, over the whole tree.
func buildPlan<H: BuildHost>(_ host: H, _ o: BuildOptions, versions: Bool) throws(BuildError) -> BuildPlan {
    var up = BuildUpstream()
    if o.toolset == .upstream {
        let enough = !versions && o.resources != nil && o.limineShare != nil && (o.hostEmbedded != nil || !o.modes.swallowAsm)
        if !enough {
            guard let found = host.upstream(versions: versions) else {
                throw BuildError(message: "the upstream toolchain isn't available here (a dry run needs --swift-resources, "
                                 + "--limine-share and, with --asm swallow, --host-embedded)")
            }
            up = found
        }
        up.resources = o.resources ?? up.resources
        up.hostEmbedded = o.hostEmbedded ?? up.hostEmbedded
        up.limineShare = o.limineShare ?? up.limineShare
    }
    return try buildPlan(BuildTree(host), o.toolset, o.modes, up)
}

/// `wbuild jobs`: one job per line, `name [after a,b] : command args...`,
/// split at spaces like the shell's. `after` names earlier lines only.
func buildParseJobs(_ bytes: [UInt8]) throws(BuildError) -> [BuildJob] {
    guard bytes.count <= 1 << 20 else { throw BuildError(message: "the job list is too long") }
    var jobs: [BuildJob] = []
    var place: [String: Int] = [:]
    var number = 0
    for line in bytes.split(separator: 0x0A, omittingEmptySubsequences: false) {
        number += 1
        let w = String(decoding: line, as: UTF8.self).split(whereSeparator: { $0 == " " || $0 == "\t" }).map { String($0) }
        if w.isEmpty { continue }
        guard let colon = w.firstIndex(of: ":"), colon == 1 || (colon == 3 && w[1] == "after"), colon + 1 < w.count else {
            throw BuildError(message: "line \(number): not `name [after a,b] : command args`")
        }
        guard place[w[0]] == nil else { throw BuildError(message: "line \(number): \(w[0]) is defined twice") }
        var needs: [Int] = []
        if colon == 3 {
            for n in w[2].split(separator: ",") {
                guard let at = place[String(n)] else { throw BuildError(message: "line \(number): no earlier job \(n)") }
                needs.append(at)
            }
        }
        place[w[0]] = jobs.count
        jobs.append(BuildJob(label: w[0], target: w[0], steps: [.run(Array(w[(colon + 1)...]))], needs: needs))
    }
    return jobs
}

/// The exit status.
func buildMain<H: BuildHost>(_ host: H, _ options: BuildOptions) -> Int {
    do throws(BuildError) {
        return try buildCommand(host, options) ? 0 : 1
    } catch {
        host.complain("wbuild: " + error.message)
        return 1
    }
}

private func buildCommand<H: BuildHost>(_ host: H, _ o: BuildOptions) throws(BuildError) -> Bool {
    let rest = Array(o.words.dropFirst())
    func only(_ most: Int) throws(BuildError) {
        guard rest.count <= most else { throw BuildError(message: "too many arguments\n" + buildUsage) }
    }
    func execute(_ plan: BuildPlan) -> Bool {
        let start = host.milliseconds()
        let runner = BuildRunner(host, plan, o.run)
        let ok = runner.run()
        let s = runner.scheduler
        var failed = ""
        for f in s.failed { failed += " " + plan.jobs[f].label }
        let end = ok ? "ok: \(plan.jobs.count) jobs, \(runner.cached) cached" : "failed:" + failed
        host.say("wbuild: \(end), at most \(s.peak) at once, \(host.milliseconds() - start) ms")
        return ok
    }
    let manifest = rest.first ?? "build/manifest.sha256"
    switch o.words.first ?? "" {
    case "help":
        host.say(buildUsage)
        return true
    case "install":
        try only(0)
        return try buildInstall(host, previous: o.previous)
    case "keys":
        try only(0)
        let plan = try buildPlan(host, o, versions: true)
        let keys = BuildKeys(host, plan)
        for j in plan.jobs { if let s = j.stamp { host.say("\(keys.key(j))  \(s)") } }
        return true
    case "manifest":
        try only(1)
        let text = try buildManifestText(host, try buildPlan(host, planOnly(o), versions: false).products)
        if let d = buildParent(manifest) { try host.makeDirectories(d) }
        guard host.write(manifest, Array(text.utf8)) else { throw BuildError(message: "can't write \(manifest)") }
        return true
    case "verify":
        guard host.isFile(manifest), let bytes = host.read(manifest) else { throw BuildError(message: "no manifest: \(manifest)") }
        let lines = try buildParseManifest(bytes, manifest)
        let plan = try buildPlan(host, planOnly(o), versions: false)
        let targets = Array(rest.dropFirst())
        return buildVerify(host, lines, products: try plan.products(of: targets), only: !targets.isEmpty)
    case "tar":
        guard rest.count >= 2 else { throw BuildError(message: "tar needs an output and at least one <name>=<path>") }
        var parts: [BuildTarPart] = []
        for r in rest.dropFirst() {
            guard let eq = r.firstIndex(of: "=") else { throw BuildError(message: "\(r): not <name>=<path>") }
            parts.append(BuildTarPart(name: String(r[r.startIndex..<eq]), path: String(r[r.index(after: eq)...])))
        }
        guard host.write(rest[0], try buildTar(host, parts)) else { throw BuildError(message: "can't write \(rest[0])") }
        return true
    case "jobs":
        guard rest.count == 1, let bytes = host.read(rest[0]) else { throw BuildError(message: "jobs needs a readable file") }
        return execute(BuildPlan(toolset: o.toolset, jobs: try buildParseJobs(bytes)))
    default:
        let plan = try buildPlan(host, o, versions: !o.dryRun).selecting(o.words)
        if o.dryRun {
            var text = ""
            for c in plan.commands { text += c + "\n" }
            host.output(Array(text.utf8))
            return true
        }
        return execute(plan)
    }
}

/// The products don't depend on the toolset, so ask for the one that needs
/// nothing from the machine.
private func planOnly(_ o: BuildOptions) -> BuildOptions {
    var p = o
    p.toolset = .swallow
    return p
}
