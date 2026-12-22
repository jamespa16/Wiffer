// silroute object: a SIL file to an ELF object.

func slrObject(library: String, sil: String, out: String) -> Bool {
    guard let p = SlrProgram(library: library, sil: sil) else { return false }
    // The loader must outlive every reference into its module: to the end of the process.
    _ = Unmanaged.passRetained(p)
    var options = SlwOptions()
    // The IR's verifier finds SIL whose definitions don't dominate their uses.
    options.codegen.check = true
    p.loadBodies()
    let m = SlwModule(p.loader.module, p.layouts, options)
    m.lower(roots: p.loader.module.functions.filter { SlwModule.isRoot($0) })
    p.problems.report("loader")
    var tally = SlrTally()
    for x in m.problems { tally.add(x.message, "@" + x.item) }
    tally.report("not lowered")
    print("\(m.functionCount) functions, \(m.globalCount) globals, \(m.module.stats.codeBytes) bytes of code")
    do throws(SlwError) {
        let bytes = try m.finish()
        guard hostWriteFile(out, bytes) else { print("can't write \(out)"); return false }
        return true
    } catch { print("no object: \(error.message)"); return false }
}
