// silroute: SIL text to objects through lib/siltext, lib/silload, lib/sillower and
// lib/codegen (SELF_HOST_ROADMAP.md SH6). A host tool.

private func usage() -> Int32 {
    print("usage: silroute layouts <stdlib.decls> <file.sil> <out>    writes out.query.sil and out.expect (layout_oracle.py)")
    print("       silroute object <stdlib.decls> <file.sil> <out.o> [kernel] [--verify] [--optimize] [--decls <module.sil>]...")
    print("           kernel: SlwOptions.kernel; --verify: every body goes through sldVerify first;")
    print("           --optimize: lib/silopt first, for what swiftc prints with -disable-sil-perf-optzns;")
    print("           --decls: a module that this one imports")
    print("       silroute missing <stdlib.decls> <file.sil>         what can't be lowered yet, over all functions")
    print("       silroute ops <stdlib.decls> <file.sil>             how often each instruction and builtin occurs")
    return 2
}

@_cdecl("main")
func slrMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
    var args: [String] = []
    for k in 0 ..< Int(argc) { if let p = argv[k] { args.append(String(cString: p)) } }
    guard args.count > 1 else { return usage() }
    switch args[1] {
    case "layouts" where args.count == 5: return slrLayouts(library: args[2], sil: args[3], out: args[4]) ? 0 : 1
    case "object" where args.count >= 5:
        var options = SlwOptions(), verify = false, optimize = false, modules: [String] = [], k = 5
        while k < args.count {
            if args[k] == "kernel" { options = .kernel } else if args[k] == "--verify" { verify = true }
            else if args[k] == "--optimize" { optimize = true }
            else if args[k] == "--decls", k + 1 < args.count { k += 1; modules.append(args[k]) } else { return usage() }
            k += 1
        }
        return slrObject(library: args[2], sil: args[3], out: args[4], options, modules: modules, verify: verify, optimize: optimize) ? 0 : 1
    case "missing" where args.count == 4: return slrObject(library: args[2], sil: args[3], out: nil) ? 0 : 1
    case "ops" where args.count == 4: return slrOps(library: args[2], sil: args[3]) ? 0 : 1
    default: return usage()
    }
}
