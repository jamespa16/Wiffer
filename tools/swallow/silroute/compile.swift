// silroute object: a SIL file to an ELF object. silroute missing: every function with a
// body lowered, not only what is linked, to count what can't be yet.

func slrObject(library: String, sil: String, out: String?, _ options: SlwOptions = SlwOptions()) -> Bool {
    guard let p = SlrProgram(library: library, sil: sil) else { return false }
    // The loader must outlive every reference into its module: to the end of the process.
    _ = Unmanaged.passRetained(p)
    let m = SlwModule(p.loader.module, p.layouts, options, defined: p.defined)
    m.loadBody = { p.load($0) }
    m.dropBody = { p.drop($0) }
    // Generic functions are never called: everything has been specialized.
    m.lower(roots: p.defined.filter { out == nil ? !$0.isGeneric : m.isRoot($0) })
    p.problems.report("loader")
    var tally = SlrTally()
    for x in m.problems { tally.add(x.message, "@" + x.item) }
    tally.report("not lowered")
    print("\(m.functionCount) functions, \(m.globalCount) globals, \(m.module.stats.codeBytes) bytes of code")
    print("largest frames: " + m.largestFrames.map { "\($0.bytes) \($0.item)" }.joined(separator: ", "))
    guard let out else { return true }
    do throws(SlwError) {
        let bytes = try m.finish()
        guard hostWriteFile(out, bytes) else { print("can't write \(out)"); return false }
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
