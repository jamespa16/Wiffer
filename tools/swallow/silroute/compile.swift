// silroute object: a SIL file to an ELF object. silroute missing: every function with a
// body lowered, not only what is linked, to count what can't be yet.

func slrObject(library: String, sil: String, out: String?, _ options: SlwOptions = SlwOptions(), modules: [String] = [], verify: Bool = false,
               optimize: Bool = false, outline: String? = nil, silgen: String? = nil) -> Bool {
    guard let p = SlrProgram(library: library, sil: sil, modules: modules) else { return false }
    // The loader must outlive every reference into its module: to the end of the process.
    _ = Unmanaged.passRetained(p)
    if optimize || silgen != nil {
        #if SILOPT
        if !slrOptimize(p, silgen: silgen, watchesCalls: outline != nil) { return false }
        if let outline, !slrWriteOutline(p.loader.module, to: outline) { print("can't write \(outline)"); return false }
        #else
        print("this silroute was built without --silopt")
        return false
        #endif
    }
    // SILROUTE_BOXES=<file>: what each box and closure has to release, for boxes.py.
    let boxes = getenv("SILROUTE_BOXES").map { String(cString: $0) }
    var options = options
    options.listsBoxes = boxes != nil
    let m = SlwModule(p.loader.module, p.layouts, options, defined: p.defined)
    var invalid = SlrTally(), verified = 0
    m.loadBody = { f in
        guard f.isDefinition || p.load(f) else { return false }
        if verify {
            verified += 1
            for e in sldVerify(f, p.context, limit: 3) { invalid.add(e.text, "@" + f.name.string) }
        }
        return true
    }
    m.dropBody = { p.drop($0) }
    // Generic functions are never called: everything has been specialized.
    m.lower(roots: p.defined.filter { out == nil ? !$0.isGeneric : m.isRoot($0) })
    p.problems.report("loader")
    invalid.report("invalid SIL")
    var tally = SlrTally()
    for x in m.problems { tally.add(x.message, "@" + x.item) }
    tally.report("not lowered")
    func report() {
        let away = m.inlinedAway.count
        print("\(m.functionCount) functions, \(m.globalCount) globals, \(m.module.stats.codeBytes) bytes of code" + (away == 0 ? "" : "; \(m.module.stats.inlinedCalls) calls and all of \(away) functions inlined"))
        print("largest frames: " + m.largestFrames.map { "\($0.bytes) \($0.item)" }.joined(separator: ", "))
    }
    if verify { print("\(verified) functions verified") }
    guard let out else { report(); return true }
    if invalid.total > 0 { print("no object: invalid SIL"); return false }
    do throws(SlwError) {
        let bytes = try m.finish()
        guard hostWriteFile(out, bytes) else { print("can't write \(out)"); return false }
        // For `silroute check`, which would miss them.
        let unreached = m.unreached.reduce(into: "") { $0 += $1 + "\n" }
        if !hostWriteFile(out + ".unreached", Array(unreached.utf8)) { print("can't write \(out).unreached"); return false }
        let away = m.inlinedAway.reduce(into: "") { $0 += $1 + "\n" }
        if options.codegen.inline, !hostWriteFile(out + ".inlined", Array(away.utf8)) { print("can't write \(out).inlined"); return false }
        if let boxes, !hostWriteFile(boxes, Array(m.boxes.reduce(into: "") { $0 += $1 + "\n" }.utf8)) { print("can't write \(boxes)"); return false }
        report()
        return true
    } catch { print("no object: \(error.message)"); return false }
}

/// silroute ops: how often each instruction and builtin occurs in functions that aren't generic.
func slrOps(library: String, sil: String) -> Bool {
    guard let p = SlrProgram(library: library, sil: sil) else { return false }
    _ = Unmanaged.passRetained(p)
    var ops = SlrTally(), builtins = SlrTally(), generic = 0
    p.eachBody { f in
        if f.isGeneric { generic += 1; return }
        for i in f.instructions {
            ops.add("\(i.nsilKind.name)", "@" + f.name.string)
            if let b = i as? BuiltinInst { builtins.add(b.name.string, "@" + f.name.string) }
        }
    }
    p.problems.report("loader")
    print("\(generic) generic functions left out")
    ops.report("instructions", limit: 400)
    builtins.report("builtins", limit: 400)
    return true
}
