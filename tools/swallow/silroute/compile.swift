// silroute object: a SIL file to an ELF object. silroute missing: every function with a
// body lowered, not only what is linked, to count what can't be yet.

func slrObject(library: String, sil: String, out: String?) -> Bool {
    guard let p = SlrProgram(library: library, sil: sil) else { return false }
    // The loader must outlive every reference into its module: to the end of the process.
    _ = Unmanaged.passRetained(p)
    p.loadBodies()
    let m = SlwModule(p.loader.module, p.layouts)
    m.lower(roots: p.loader.module.functions.filter { out == nil ? slwHasBody($0) : SlwModule.isRoot($0) })
    p.problems.report("loader")
    var tally = SlrTally()
    for x in m.problems { tally.add(x.message, "@" + x.item) }
    tally.report("not lowered")
    print("\(m.functionCount) functions, \(m.globalCount) globals, \(m.module.stats.codeBytes) bytes of code")
    guard let out else { return true }
    do throws(SlwError) {
        let bytes = try m.finish()
        guard hostWriteFile(out, bytes) else { print("can't write \(out)"); return false }
        return true
    } catch { print("no object: \(error.message)"); return false }
}
