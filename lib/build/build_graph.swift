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
    /// kernel.elf, libwiffer's objects, the programs and rootfs.tar: what `verify` compares.
    var products: [String] = []
    /// Our compiler, as steps call it (BuildRunOptions.times).
    var compiler = ""

    /// --dry-run: every command, in order.
    var commands: [String] {
        var out: [String] = []
        for j in jobs { for s in j.steps { out.append(s.text) } }
        return out
    }

    /// The products of the named targets; without names, all.
    func products(of targets: [String]) throws(BuildError) -> [String] {
        if targets.isEmpty { return products }
        var out: [String] = []
        for t in targets {
            guard let job = jobs.first(where: { $0.target == t }) else { throw BuildError(message: "no such target: \(t)") }
            let made = job.outputs.filter { products.contains($0) }
            guard !made.isEmpty else { throw BuildError(message: "\(t) isn't a product") }
            for o in made where !out.contains(o) { out.append(o) }
        }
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
        var out = BuildPlan(toolset: toolset, salt: salt, products: products, compiler: compiler)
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

/// The whole build. `upstream` is needed for that toolset only; with `swallow` the modes are
/// Wiffer's, and only `stage1` counts.
func buildPlan<H: BuildHost>(_ tree: BuildTree<H>, _ toolset: BuildToolset, _ given: BuildModes,
                             _ upstream: BuildUpstream) throws(BuildError) -> BuildPlan {
    var plan = BuildPlan(toolset: toolset)
    let host = tree.host
    let old = toolset == .upstream
    let modes = old ? given : BuildModes.ownTools(stage1: given.stage1)
    let paths = old ? BuildToolPaths.host(upstream.unicodeTables) : BuildToolPaths.wiffer
    let up = BuildCommands(modes: modes, paths: upstream, tools: paths, hasLLVM: old)
    plan.compiler = paths.compiler
    // In build.sh every key starts with build.sh itself.
    let scripts = old ? ["build.sh", "tools/build-key.py"] : []
    let libraries = [paths.unicodeTables]
    /// What our compiler reads besides the sources it is given. (On the host its own key covers it.)
    let compilerReads = old ? [] : [buildStdlibSources, "lib/swallow/shims"]

    var toolJobs: [Int] = []
    /// Our compiler (in Wiffer, the list it reads): only what it makes waits for it and has its key
    /// in its own.
    var ownTool: Int? = nil
    let own = modes.ownPrograms ? try tree.words(buildOwnPrograms) ?? [] : []
    if old {
        plan.salt = upstream.versions + "\nnolto=\(modes.plainObjects ? 1 : 0) linker=\(modes.wld ? "wld" : "lld")"
        if modes.wld {
            toolJobs.append(plan.jobs.count)
            plan.keyTools.append((plan.jobs.count, ""))
            plan.jobs.append(BuildJob(
                label: "build/tools/wld", target: "host-wld", stamp: "wld",
                inputs: scripts + (try tree.files("lib/wld/*.swift") + tree.files("tools/wld/*.swift"))
                    + ["tools/wld/wld_host.h", "tools/wld/build-wld.sh", "hosttest/runtime.swift"],
                outputs: ["build/tools/wld"], steps: up.wldTool(), memoryMB: 600))
        }
        if modes.swallowAsm {
            let sources = try tree.files("lib/asm/*.swift") + tree.files("tools/asm/*.swift")
            toolJobs.append(plan.jobs.count)
            plan.keyTools.append((plan.jobs.count, "asm=swallow "))
            plan.jobs.append(BuildJob(
                label: "build/tools/wiffer-as", target: "host-wiffer-as", stamp: "wiffer-as",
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
                outputs: [paths.compiler, paths.stdlib], steps: up.ownTool(),
                keyTools: plan.keyTools.count - 1, memoryMB: 6500))
        }
    } else {
        // The tools are ordinary files here, so their contents stand for their versions.
        plan.salt = "swallow 2"
        ownTool = plan.jobs.count
        plan.jobs.append(BuildJob(
            label: paths.stdlib, target: "stdlib", stamp: "stdlib", inputs: [buildStdlibSources], outputs: [paths.stdlib],
            steps: [.listSources(directory: buildStdlibSources, output: paths.stdlib)]))
    }
    let tools = plan.keyTools.count - (old && ownTool != nil ? 1 : 0)

    let kernelSources = try tree.files("*.swift") + tree.files("abi/*.swift") + buildKernelLibSources
        + tree.files("lib/usb/*.swift")
    let kernel = plan.jobs.count, ownKernel = modes.ownKernel
    plan.jobs.append(BuildJob(
        label: "build/kernel.elf" + (old && ownKernel ? " (swallow)" : ""), target: "kernel", stamp: "kernel",
        inputs: scripts + kernelSources + (old ? ["bridge.h"] : []) + ["cpu.S", "font.S", "fonts", "linker.ld"] + libraries + compilerReads,
        outputs: ["build/kernel.elf"],
        steps: up.kernel(sources: kernelSources),
        needs: toolJobs + (ownKernel ? [ownTool ?? kernel] : []), keyTools: ownKernel ? plan.keyTools.count : tools,
        keyMode: old && modes.optimizesKernel ? " silopt" : "",
        memoryMB: ownKernel ? buildOwnKernelMemoryMB : buildCompileMemoryMB(kernelSources, host)))

    let start = plan.jobs.count
    plan.jobs.append(BuildJob(
        label: "user/libwiffer", target: "libwiffer", stamp: old ? nil : "user-libwiffer", // build.sh always runs it
        inputs: ["user/libwiffer/start.S", "user/libwiffer/font.S", "fonts"], outputs: ["build/user/start.o", "build/user/font.o"],
        steps: up.userStart(), needs: toolJobs, keyTools: tools, memoryMB: 50))

    let manifests = try manifestPaths(tree, "DEPS") + manifestPaths(tree, "SRCS") + manifestPaths(tree, "USERSRCS")
    var names: [String] = [], programs: [Int] = []
    let inUser = try tree.programNames()
    for name in inUser + (modes.stage1 ? [buildStage1.name] : []) {
        let isStage1 = names.count == inUser.count
        let p = try tree.program(name, in: isStage1 ? buildStage1.directory : nil), isOwn = isStage1 || own.contains(name)
        if !isStage1 { programs.append(plan.jobs.count) }
        names.append(name)
        plan.jobs.append(BuildJob(
            label: "user/" + name + (old && isOwn ? " (swallow)" : ""), target: name, stamp: "user-" + name,
            inputs: scripts + p.sources + manifests + [p.directory + "/LIBS", p.directory + "/SRCS",
                "user/libwiffer/start.S", "user/libwiffer/font.S", "fonts", "user/user.ld"] + libraries + p.flagFiles + compilerReads,
            outputs: ["build/user/" + name],
            steps: up.program(p, own: isOwn),
            needs: toolJobs + (isOwn ? [ownTool ?? start] : []) + [start], keyTools: isOwn ? plan.keyTools.count : tools,
            memoryMB: isStage1 ? buildStage1MemoryMB : isOwn ? buildOwnMemoryMB(name) : buildCompileMemoryMB(p.sources, host)))
    }
    let packagedNames = Array(names.prefix(inUser.count))
    for n in own where !packagedNames.contains(n) { throw BuildError(message: "\(buildOwnPrograms): no such program: \(n)") }
    if modes.ownPrograms {
        for n in packagedNames where !own.contains(n) { throw BuildError(message: "\(buildOwnPrograms) doesn't list \(n)") }
    }

    var packaged = scripts + ["rootfs", "lib/js/fixtures/bench"]
    if old { packaged.append("build/kernel.elf") }
    packaged += packagedNames.map { "build/user/" + $0 }
    // A system that builds itself has the compiler and the Unicode tables in its rootfs, and what it
    // builds must have them, too. The compiler is the new one, or the one that made the rest.
    var needs = (old ? [kernel] : []) + programs, carried: [BuildTarPart] = []
    let compiler = modes.stage1 ? "build/user/" + buildStage1.name : "/" + buildCompilerName
    if modes.stage1 { needs.append(plan.jobs.count - 1) }
    if old {
        if modes.stage1 {
            needs.append(plan.jobs.count)
            plan.jobs.append(BuildJob(
                label: "build/tools/wbuild", target: "host-wbuild", stamp: "wbuild",
                inputs: scripts + (try tree.files("lib/build/*.swift") + tree.files("lib/crypto/*.swift") + tree.files("lib/bytes/*.swift"))
                    + ["tools/wbuild", "hosttest/runtime.swift"],
                outputs: ["build/tools/wbuild"], steps: up.wbuildTool(), keyTools: tools, memoryMB: 800))
            packaged += [compiler, paths.unicodeTables, "build/tools/wbuild"]
        }
        packaged += ["tests/fixtures/fat32-lfn.sparse", "limine.conf", upstream.limineShare,
                     upstream.bsdtar, upstream.xorriso, upstream.limine]
    } else {
        for (name, path) in [(buildCompilerName, compiler), (buildUnicodeName, paths.unicodeTables)]
        where path.utf8.first != 0x2F || host.isFile(path) {
            carried.append(BuildTarPart(name: name, path: path))
            packaged.append(path)
        }
    }
    plan.jobs.append(BuildJob(
        label: old ? "bootable ISOs" : "build/rootfs.tar", target: "rootfs", stamp: "package", inputs: packaged,
        outputs: ["build/rootfs.tar"] + (old ? (modes.stage1 ? [buildReference] : []) + ["build/wiffer.iso", "build/wiffer-nodesktop.iso"] : []),
        steps: old ? up.package(programs: packagedNames) : up.rootfs(programs: packagedNames, carried: carried),
        needs: needs, keyTools: tools, memoryMB: 100))
    plan.products = ["build/kernel.elf"] + plan.jobs[start].outputs + names.map { "build/user/" + $0 } + ["build/rootfs.tar"]
    return plan
}

/// Vendored; `swallow --stdlib` reads every .swift file in it.
let buildStdlibSources = "vendor/swift-stdlib"

/// lib/*/<name>, or the pattern itself if there are none, as in build.sh.
private func manifestPaths<H: BuildHost>(_ tree: BuildTree<H>, _ name: String) throws(BuildError) -> [String] {
    let found = try tree.glob("lib/*/" + name)
    return found.isEmpty ? ["lib/*/" + name] : found
}
