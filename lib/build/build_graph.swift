// The dependency graph: one job per thing build.sh caches (a host tool, the
// kernel, each program, the package), in build.sh's order.

struct BuildJob {
    /// What messages call it: "build/kernel.elf", "user/js".
    var label: String
    /// What the command line calls it: "kernel", "js", "rootfs".
    var target: String
    /// build/cache/<stamp> holds the key of the last good run. nil: always run.
    var stamp: String? = nil
    /// Files and directories the key covers, in build.sh's order.
    var inputs: [String] = []
    /// Must exist for a cached result to count, and after a run.
    var outputs: [String] = []
    var steps: [BuildStep] = []
    /// Indices of earlier jobs that must have succeeded.
    var needs: [Int] = []
    /// How many of BuildPlan.keyTools' keys are part of this job's key.
    var keyTools = 0
    /// The key ends with this: a mode that is this job's alone.
    var keyMode = ""
    /// A guess at its peak memory (build_schedule.swift).
    var memoryMB = 1
}

struct BuildPlan {
    var toolset: BuildToolset
    var jobs: [BuildJob] = []
    /// Tool jobs whose own keys go into the keys of what they build, with
    /// the text build.sh puts in front.
    var keyTools: [(job: Int, prefix: String)] = []
    /// The first part of every key: compiler versions and modes.
    var salt = ""
    /// kernel.elf, the programs and rootfs.tar: what `verify` compares.
    var products: [String] = []

    /// --dry-run: every command, in order.
    var commands: [String] {
        var out: [String] = []
        for j in jobs { for s in j.steps { out.append(s.text) } }
        return out
    }

    /// Only the named targets and what they need, in the same order.
    func selecting(_ targets: [String]) throws(BuildError) -> BuildPlan {
        if targets.isEmpty { return self }
        var wanted = [Bool](repeating: false, count: jobs.count)
        for t in targets {
            guard let i = jobs.firstIndex(where: { $0.target == t }) else { throw BuildError(message: "no such target: \(t)") }
            wanted[i] = true
        }
        // Tool jobs' keys are part of every later key.
        for (i, _) in keyTools { wanted[i] = true }
        for i in jobs.indices.reversed() where wanted[i] { for n in jobs[i].needs { wanted[n] = true } }
        var place = [Int](repeating: -1, count: jobs.count)
        var out = BuildPlan(toolset: toolset, salt: salt, products: products)
        for i in jobs.indices where wanted[i] {
            place[i] = out.jobs.count
            var j = jobs[i]
            j.needs = j.needs.map { place[$0] }
            out.jobs.append(j)
        }
        out.keyTools = keyTools.map { (place[$0.job], $0.prefix) }
        return out
    }
}

/// Peak memory of a whole-module compile, from measurements with upstream:
/// /bin/js 1.9 GB and the vendored parser 4.3 GB (SELF_HOST_ROADMAP.md), about
/// 700 bytes per source byte. Swallow's own figures replace this in SH10.
func buildCompileMemoryMB<H: BuildHost>(_ sources: [String], _ host: H) -> Int {
    var bytes = 0
    for s in sources { bytes += min(host.stat(s)?.size ?? 0, 1 << 30) }
    return 150 + bytes / 1500
}

/// The whole build. `upstream` is needed for that toolset only.
func buildPlan<H: BuildHost>(_ tree: BuildTree<H>, _ toolset: BuildToolset, _ modes: BuildModes,
                             _ upstream: BuildUpstream) throws(BuildError) -> BuildPlan {
    var plan = BuildPlan(toolset: toolset)
    let host = tree.host
    let up = BuildUpstreamTools(modes: modes, paths: upstream)
    let swallow = BuildSwallowTools()
    let old = toolset == .upstream
    // In build.sh every key starts with build.sh itself.
    let scripts = old ? ["build.sh", "tools/build-key.py"] : []
    let libraries = old ? [upstream.unicodeTables] : []

    var toolJobs: [Int] = []
    /// Our compiler: only what it makes waits for it and has its key in its own.
    var ownTool: Int? = nil
    let own = old && modes.ownPrograms ? try tree.words(buildOwnPrograms) ?? [] : []
    if old {
        plan.salt = upstream.versions + "\nnolto=\(modes.plainObjects ? 1 : 0) linker=\(modes.wld ? "wld" : "lld")"
        if modes.wld {
            toolJobs.append(plan.jobs.count)
            plan.keyTools.append((plan.jobs.count, ""))
            plan.jobs.append(BuildJob(
                label: "build/tools/wld", target: "wld", stamp: "wld",
                inputs: scripts + (try tree.files("lib/wld/*.swift"))
                    + ["tools/wld/main.swift", "tools/wld/wld_host.h", "tools/wld/build-wld.sh", "hosttest/runtime.swift"],
                outputs: ["build/tools/wld"], steps: up.wldTool(), memoryMB: 600))
        }
        if modes.swallowAsm {
            let sources = try tree.files("lib/asm/*.swift") + tree.files("tools/asm/*.swift")
            toolJobs.append(plan.jobs.count)
            plan.keyTools.append((plan.jobs.count, "asm=swallow "))
            plan.jobs.append(BuildJob(
                label: "build/tools/wiffer-as", target: "wiffer-as", stamp: "wiffer-as",
                inputs: scripts + sources + ["hosttest/host.h", "hosttest/runtime.swift"],
                outputs: ["build/tools/wiffer-as"], steps: up.asmTool(sources: sources),
                keyTools: plan.keyTools.count - 1, memoryMB: 600))
        }
        if modes.silRoute {
            var inputs = scripts
            for l in buildSilRouteLibraries { inputs += try tree.files("lib/" + l + "/*.swift") }
            inputs += ["lib/nativesil/SRCS"] + (try tree.files("tools/swallow/silroute/*.swift")) + buildSilRouteInputs
            if modes.optimizesPrograms {
                inputs += try tree.files("lib/silopt/*.swift") + buildSilOptInputs
            }
            toolJobs.append(plan.jobs.count)
            plan.keyTools.append((plan.jobs.count, "compiler=sil-route " + (modes.silVerify ? "--verify " : "")))
            plan.jobs.append(BuildJob(
                label: "build/tools/silroute", target: "silroute", stamp: "silroute", inputs: inputs,
                outputs: ["build/tools/silroute", buildStdlibDecls], steps: up.silRouteTool(),
                keyTools: plan.keyTools.count - 1, memoryMB: 3000))
        }
        if modes.ownPrograms {
            var inputs = scripts
            for l in buildOwnLibraries { inputs += try tree.files("lib/" + l + "/*.swift") }
            inputs += ["lib/nativesil/SRCS", "lib/silopt/SRCS", "lib/swallow/SRCS", "lib/swallow/shims"]
                + (try tree.files("tools/swallow/compile/*.swift")) + buildOwnInputs
            ownTool = plan.jobs.count
            plan.keyTools.append((plan.jobs.count, "compiler=swallow "))
            plan.jobs.append(BuildJob(
                label: "build/tools/swallowc", target: "swallowc", stamp: "swallowc", inputs: inputs,
                outputs: [buildOwnTool, buildOwnStdlib], steps: up.ownTool(),
                keyTools: plan.keyTools.count - 1, memoryMB: 6500))
        }
    } else {
        // The tools are ordinary files here, so their contents stand for their versions.
        plan.salt = "swallow 1"
    }
    let tools = plan.keyTools.count - (ownTool == nil ? 0 : 1)

    let kernelSources = try tree.files("*.swift") + tree.files("abi/*.swift") + buildKernelLibSources
    let kernel = plan.jobs.count, ownKernel = old && modes.ownKernel
    plan.jobs.append(BuildJob(
        label: "build/kernel.elf" + (ownKernel ? " (swallow)" : ""), target: "kernel", stamp: "kernel",
        inputs: scripts + kernelSources + (old ? ["bridge.h"] : []) + ["cpu.S", "font.S", "fonts", "linker.ld"] + libraries,
        outputs: ["build/kernel.elf"],
        steps: old ? up.kernel(sources: kernelSources) : swallow.kernel(sources: kernelSources),
        needs: toolJobs + (ownKernel ? [ownTool ?? 0] : []), keyTools: ownKernel ? plan.keyTools.count : tools,
        keyMode: old && modes.optimizesKernel ? " silopt" : "",
        memoryMB: ownKernel ? buildOwnKernelMemoryMB : buildCompileMemoryMB(kernelSources, host)))

    let start = plan.jobs.count
    plan.jobs.append(BuildJob(
        label: "user/libwiffer", target: "libwiffer", stamp: old ? nil : "user-libwiffer", // build.sh always runs it
        inputs: ["user/libwiffer/start.S", "user/libwiffer/font.S", "fonts"], outputs: ["build/user/start.o", "build/user/font.o"],
        steps: old ? up.userStart() : swallow.userStart(), needs: toolJobs, keyTools: tools, memoryMB: 50))

    let manifests = try manifestPaths(tree, "DEPS") + manifestPaths(tree, "SRCS") + manifestPaths(tree, "USERSRCS")
    var names: [String] = [], programs: [Int] = []
    let inUser = try tree.programNames()
    for name in inUser + (old && modes.stage1 ? [buildStage1.name] : []) {
        let isStage1 = names.count == inUser.count
        let p = try tree.program(name, in: isStage1 ? buildStage1.directory : nil), isOwn = isStage1 || own.contains(name)
        if !isStage1 { programs.append(plan.jobs.count) }
        names.append(name)
        plan.jobs.append(BuildJob(
            label: "user/" + name + (isOwn ? " (swallow)" : ""), target: name, stamp: "user-" + name,
            inputs: scripts + p.sources + manifests + [p.directory + "/LIBS", p.directory + "/SRCS",
                "user/libwiffer/start.S", "user/libwiffer/font.S", "fonts", "user/user.ld"] + libraries + p.flagFiles,
            outputs: ["build/user/" + name],
            steps: old ? up.program(p, own: isOwn) : swallow.program(p),
            needs: toolJobs + (isOwn ? [ownTool ?? start] : []) + [start], keyTools: isOwn ? plan.keyTools.count : tools,
            memoryMB: isStage1 ? buildStage1MemoryMB : isOwn ? buildOwnMemoryMB(name) : buildCompileMemoryMB(p.sources, host)))
    }
    let packagedNames = Array(names.prefix(inUser.count))
    for n in own where !packagedNames.contains(n) { throw BuildError(message: "\(buildOwnPrograms): no such program: \(n)") }
    if old && modes.ownPrograms {
        for n in packagedNames where !own.contains(n) { throw BuildError(message: "\(buildOwnPrograms) doesn't list \(n)") }
    }

    var packaged = scripts + ["rootfs", "lib/js/fixtures/bench"]
    if old { packaged.append("build/kernel.elf") }
    packaged += packagedNames.map { "build/user/" + $0 }
    if old {
        packaged += ["tests/fixtures/fat32-lfn.sparse", "limine.conf", upstream.limineShare,
                     upstream.bsdtar, upstream.xorriso, upstream.limine]
    }
    plan.jobs.append(BuildJob(
        label: old ? "bootable ISOs" : "build/rootfs.tar", target: "rootfs", stamp: "package", inputs: packaged,
        outputs: ["build/rootfs.tar"] + (old ? ["build/wiffer.iso", "build/wiffer-nodesktop.iso"] : []),
        steps: old ? up.package(programs: packagedNames) : swallow.package(programs: packagedNames),
        needs: (old ? [kernel] : []) + programs, keyTools: tools, memoryMB: 100))
    plan.products = ["build/kernel.elf"] + names.map { "build/user/" + $0 } + ["build/rootfs.tar"]
    return plan
}

/// lib/*/<name>, or the pattern itself if there are none, as in build.sh.
private func manifestPaths<H: BuildHost>(_ tree: BuildTree<H>, _ name: String) throws(BuildError) -> [String] {
    let found = try tree.glob("lib/*/" + name)
    return found.isEmpty ? ["lib/*/" + name] : found
}
