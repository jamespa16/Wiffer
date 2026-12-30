// wbuild on the build host (SELF_HOST_ROADMAP.md SH12): lib/build over libc.
// Built by tools/wbuild/build-wbuild.sh; run it from the repository root. The
// defaults are build.sh's: the host's tools with our compiler, and its environment
// variables (WIFFER_JOBS, WIFFER_REBUILD, WIFFER_ASM, WIFFER_NOLTO,
// WIFFER_LINKER, WIFFER_COMPILER, WIFFER_STAGE1, LIMINE_SHARE).

@_cdecl("main")
func wbuildMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
    let host = WBuildHost()
    var args: [String] = []
    func inherit(_ name: String, _ option: String) {
        if let v = WBuildHost.environment(name), !v.isEmpty { args += [option, v] }
    }
    inherit("WIFFER_JOBS", "-j")
    inherit("WIFFER_ASM", "--asm")
    inherit("WIFFER_LINKER", "--linker")
    inherit("WIFFER_COMPILER", "--compiler")
    if WBuildHost.environment("WIFFER_NOLTO") == "1" { args.append("--nolto") }
    if WBuildHost.environment("WIFFER_STAGE1") == "1" { args.append("--stage1") }
    if WBuildHost.environment("WIFFER_REBUILD") == "1" { args.append("--force") }
    for i in 1..<max(1, Int(argc)) {
        if let p = argv[i] { args.append(String(cString: p)) }
    }
    var options = BuildOptions(toolset: .upstream)
    options.run.memoryMB = max(1, wb_physical_mb() / 2)
    do throws(BuildError) {
        try options.parse(args)
    } catch {
        host.complain("wbuild: " + error.message + "\n" + buildUsage)
        return 2
    }
    return Int32(buildMain(host, options))
}
