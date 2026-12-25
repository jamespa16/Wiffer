// silroute: SIL text to objects through lib/siltext, lib/silload, lib/sillower and
// lib/codegen (SELF_HOST_ROADMAP.md SH6). A host tool.

private func usage() -> Int32 {
    print("usage: silroute layouts <stdlib.decls> <file.sil> <out>    writes out.query.sil and out.expect (layout_oracle.py)")
    print("       silroute object <stdlib.decls> <file.sil> <out.o> [kernel] [--verify] [--optimize | --silgen <Swift.sil>] [--outline <out>] [--separate] [--no-inline] [--decls <module.sil>]...")
    print("           kernel: SlwOptions.kernel; --verify: every body goes through sldVerify first;")
    print("           --separate: other objects of the program have Swift code too (SlwOptions.separate);")
    print("           --optimize: lib/silopt first, for what swiftc prints with -disable-sil-perf-optzns;")
    print("           --silgen: lib/silopt's -Onone passes first, for what swiftc prints with -emit-silgen; Swift.sil: the library's functions;")
    print("           --outline: writes what is left after either, for `check`;")
    print("           --decls: a module that this one imports; --no-inline: CgOptions.inline off, for a program that isn't optimized;")
    print("           out.o.inlined: the functions that aren't there because all their calls were inlined")
    print("       silroute missing <stdlib.decls> <file.sil>         what can't be lowered yet, over all functions")
    print("       silroute ops <stdlib.decls> <file.sil>             how often each instruction and builtin occurs")
    print("       silroute check <file.sil> <program> [entry]        whether all that the program uses is in it (entry: main);")
    print("           an optimized program: the file of --outline;")
    print("           what program.o.inlined names is looked for in its callers' code; program.o.unreached has a line")
    print("           caller<tab>callee for each function whose uses in a caller were all proven unreachable")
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
        var options = SlwOptions(), verify = false, optimize = false, silgen: String? = nil, outline: String? = nil, separate = false, inlines = true
        var modules: [String] = [], k = 5
        while k < args.count {
            if args[k] == "kernel" { options = .kernel } else if args[k] == "--verify" { verify = true } else if args[k] == "--separate" { separate = true }
            else if args[k] == "--optimize" { optimize = true } else if args[k] == "--no-inline" { inlines = false }
            else if args[k] == "--silgen", k + 1 < args.count { k += 1; silgen = args[k] }
            else if args[k] == "--outline", k + 1 < args.count { k += 1; outline = args[k] }
            else if args[k] == "--decls", k + 1 < args.count { k += 1; modules.append(args[k]) } else { return usage() }
            k += 1
        }
        if optimize && silgen != nil { return usage() }
        options.separate = separate; options.codegen.inline = inlines
        return slrObject(library: args[2], sil: args[3], out: args[4], options, modules: modules, verify: verify, optimize: optimize, outline: outline, silgen: silgen) ? 0 : 1
    case "missing" where args.count == 4: return slrObject(library: args[2], sil: args[3], out: nil) ? 0 : 1
    case "ops" where args.count == 4: return slrOps(library: args[2], sil: args[3]) ? 0 : 1
    case "check" where args.count == 4 || args.count == 5: return slrCheck(sil: args[2], elf: args[3], entry: args.count == 5 ? args[4] : "main") ? 0 : 1
    default: return usage()
    }
}
