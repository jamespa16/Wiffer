// Whole programs that swiftc printed: each pass alone on a fresh copy of
// the module, the verifiers after it, and what it changed.
//
//   SILOPT_CORPUS=a.sil,b.sil   the files, uncompressed
//   SILOPT_DECLS=Swift.decls    the standard library's declarations; the trimmed ones otherwise
//   SILOPT_STDLIB=Swift.sil    its functions, for passes that load what they need
//   SILOPT_PASSES=a,b+c         passes to run, `+` for several on the same copy; else all
//                               @diagnostic, @onone, @performance, @lowering: all of a pipeline that is here
//   SILOPT_LINK=names           as the frontend links Embedded Swift (sil-opt doesn't): with these functions of the
//                               runtime; prints the functions that there are at the end
//   SILOPT_OVERLOAD=a,b         where the text leaves open which requirement is meant: the one whose witness has
//                               `a` in its name, or else `b` (sil-opt reads the text, too, and has its own choice)
//   SILOPT_OUT=path             writes the module afterwards
//   SILOPT_ONONE=1              passes alone, but with the options of -Onone (@onone has them)
//   SILOPT_ORACLE=path          also runs upstream's sil-opt and compares the functions

private struct StCorpusSum {
    var name: String, files = 0, changed = 0, before = 0, after = 0, micros = 0, bad = 0, same = 0, different = 0
    var example = ""
}

private func stInstructions(_ m: NsilModule) -> Int {
    var n = 0
    for f in m.functions where f.isDefinition { for b in f.blocks { for _ in b.instructions { n += 1 } } }
    return n
}

/// `@performance` as the names of its passes, without those that are missing here.
private func stExpand(_ names: [String]) -> [String] {
    let here = Set(soptAllPasses().map { $0.name })
    return names.flatMap { n -> [String] in
        let all: [SoptPipeline]
        switch n {
        case "@diagnostic": all = SoptPipelines.diagnostic(optimizing: true)
        case "@onone": all = SoptPipelines.diagnostic(optimizing: false)
        case "@performance": all = SoptPipelines.performance()
        case "@lowering": all = SoptPipelines.lowering()
        default: return [n]
        }
        return all.flatMap { $0.passes }.filter { here.contains($0) }
    }
}

/// One pass (or several) on a fresh copy of the file's module.
@inline(never)
private func stCorpusPass(_ library: StxTypeTable, _ items: [StxItem], _ run: StUpstreamRun, _ path: String, _ bodies: StLibrary?, _ s: inout StCorpusSum) {
    var r = s
    stLoad(library, items, run) { l, _ in
        var input: Set<String> = []
        for f in l.module.functions { input.insert(f.name.string) }
        var options = run.options
        if let f = l.module.functions.first(where: { _ in true }) { options.typeLayout = { stLayout($0.type, f) } }
        let linked = getenv("SILOPT_LINK").flatMap { hostReadFile(String(cString: $0)) }
        if let linked {
            options.isEmbedded = true
            options.linkedFunctions = linked.split(separator: 10).map { String(decoding: $0, as: UTF8.self) }
        }
        if run.passes.contains("@onone") || getenv("SILOPT_ONONE") != nil { options.preservesDebugInfo = true; options.isEmbedded = true }
        if let o = getenv("SILOPT_OVERLOAD") {
            let words = String(cString: o).split(separator: ",").map { Array($0.utf8) }
            l.module.overloadChooser = { found in
                for w in words { if let f = found.first(where: { stFind(w, in: Array($0.function.name.string.utf8)) != nil }) { return f } }
                return nil
            }
        }
        options.enableStackProtection = false      // the driver asks for it on other systems only
        if getenv("SILOPT_VERBOSE") != nil { l.module.ast.diagnosticHandler = { print("    \($0.message)") } }
        let m = SoptPassManager(l.module, options)
        // Functions that are wrong before the pass say nothing about it.
        var wrong: Set<String> = []
        for f in l.module.functions where f.isDefinition { if !m.verify(f) { wrong.insert(f.name.string) } }
        m.clearErrors()
        bodies?.attach(m, l)
        defer { bodies?.detach() }
        m.watchesCalls = true
        var start = 0, changed: Set<String> = []
        r.before += stInstructions(l.module)
        m.willRun = { _, _ in start = Int(clock()) }
        m.didRun = { [unowned(unsafe) m] _, f, isChanged in
            r.micros += Int(clock()) - start
            if !isChanged { return }
            if let f { changed.insert(f.name.string); m.verify(f) } else { changed.insert("module"); m.verifyModule() }
        }
        if run.passes == ["@onone"] { print("    not here: " + m.run(pipelines: SoptPipelines.diagnostic(optimizing: false)).joined(separator: " ")) }
        else { for u in m.run(named: stExpand(run.passes)) { r.example = "no pass " + u; r.bad += 1 } }
        r.files += 1
        if let b = bodies, b.loaded + b.errors.count > 0 {
            print("    \(r.name): \(b.loaded) functions of the library loaded, \(b.errors.count) errors \(b.errors.first ?? "")")
        }
        r.changed += changed.count
        r.after += stInstructions(l.module)
        var bad: Set<String> = []
        for e in m.errors where !wrong.contains(e.function) && bad.insert(e.function).inserted {
            r.bad += 1
            if r.example.isEmpty { r.example = "\(path.split(separator: "/").last!) @\(e.function): \(e.message)" }
            if getenv("SILOPT_VERBOSE") != nil { print("    \(e.pass) @\(e.function): \(e.message)") }
        }
        for e in m.lostCalls {
            r.bad += 1
            if r.example.isEmpty { r.example = "\(path.split(separator: "/").last!) @\(e.caller): lost a call of @\(e.callee)" }
            if getenv("SILOPT_VERBOSE") != nil { print("    \(e.pass) @\(e.caller): lost a call of @\(e.callee)") }
        }
        if linked != nil { for f in l.module.functions { print("    \(f.isDefinition ? "has" : "declares") \(f.name.string)") } }
        if let out = getenv("SILOPT_OUT") {
            let printer = SldPrinter(l)
            printer.printsTypes = true
            _ = hostWriteFile(String(cString: out), printer.text(declarations: items.filter { i in
                switch i { case .declaration, .imports: return true; default: return false }
            }))
        }
        guard let tool = getenv("SILOPT_ORACLE") else { return }
        let theirs = stOracle(String(cString: tool), path, run, library, input), (ours, names) = stBodiesAndNames(l, input)
        if theirs.functions.isEmpty { print("    \(r.name): \(theirs.problem)"); return }
        for (name, text) in theirs.functions.sorted(by: { $0.key < $1.key }) {
            if ours[name] == text { r.same += 1; continue }
            r.different += 1
            if getenv("SILOPT_VERBOSE") != nil {
                print("    different: \(name.hasPrefix("new: ") ? "a new function \(theirs.names[text]?.joined(separator: " ") ?? "")" : name)")
                if getenv("SILOPT_PRINT") != nil { print("--- upstream\n\(text)\n--- ours\n\(ours[name] ?? "nothing")") }
            }
        }
        if getenv("SILOPT_PRINT") != nil {
            for (name, text) in ours.sorted(by: { $0.key < $1.key }) where theirs.functions[name] == nil && !input.contains(name) { print("    only here: a new function \(names[text]?.joined(separator: " ") ?? "")\n\(text)") }
        }
    }
    s = r
}

func stTestCorpus(_ t: Tests, _ files: String) {
    t.section("corpus")
    stLibraryMarks = true
    defer { stLibraryMarks = false }
    guard let header = t.readFile(getenv("SILOPT_DECLS").map { String(cString: $0) } ?? "lib/silload/fixtures/Swift.decls") else { return }
    var groups: [[String]] = []
    if let p = getenv("SILOPT_PASSES") {
        groups = String(cString: p).split(separator: ",").map { $0.split(separator: "+").map { String($0) } }
    } else {
        for p in soptAllPasses() { groups.append([p.name]) }
    }
    let bodies = getenv("SILOPT_STDLIB").flatMap { hostReadFile(String(cString: $0)) }.map { StLibrary($0) }
    var sums = groups.map { g in StCorpusSum(name: g.joined(separator: "+")) }
    for path in files.split(separator: ",").map({ String($0) }) {
        guard let text = hostReadFile(path) else { t.check(false, path); continue }
        let library = StxTypeTable(StxContext())
        library.add(header); library.addShims(); library.endLibrary()
        var items: [StxItem] = []
        let reader = StxReader(library.ctx, text, mode: .source)
        do { while let i = try reader.next() { items.append(i) } } catch { t.check(false, path, "\(error.message)"); continue }
        var run = StUpstreamRun("", line: 0, [], nil)
        run.reason = nil
        run.features = [BridgedFeature.Embedded]
        run.wholeModule = true
        // `form-program.sil`, or with something after another `-`.
        let words = path.split(separator: "/").last!.split(whereSeparator: { $0 == "-" || $0 == "." })
        run.moduleName = String(words[words.count > 2 ? 1 : 0])
        // The layouts of types that are declared in functions, which the text doesn't have.
        if let local = hostReadFile("tools/swallow/silcorpus/local/\(run.moduleName).decls") { library.add(local) }
        let start = clock()
        var problems = 0, loaded = 0, instructions = 0, wrong = 0, first = ""
        stLoadAll(library, items, run) { l, errors in
            problems = errors.count
            if let e = errors.first { first = "\(e.message) in \(l.ctx.string(e.item))" }
            instructions = stInstructions(l.module)
            let m = SoptPassManager(l.module, run.options)
            for f in l.module.functions where f.isDefinition {
                loaded += 1
                if !m.verify(f) { wrong += 1; if first.isEmpty { first = "\(m.errors.last!.message) in \(f.name.string)" } }
            }
        }
        print("  \(path): \(loaded) functions, \(instructions) instructions, loaded and verified in \((clock() - start) / 1000) ms; \(problems) load errors, \(wrong) not valid before a pass \(first)")
        for (i, g) in groups.enumerated() {
            host_guard_label("silopt: \(g[0]) on \(path)")
            run.passes = g
            run.declaresVariables = g == ["@onone"] || getenv("SILOPT_ONONE") != nil
            run.arguments = ["-target", "x86_64-unknown-none-elf", "-enable-experimental-feature", "Embedded", "-enable-experimental-feature", "Extern",
                             "-wmo", "-module-name", run.moduleName, "%s",
                             // Raw SIL leaks in blocks that end in unreachable; our verifiers know that.
                             "-sil-disable-input-verify", "-disable-sil-ownership-verifier", "-sil-verify-none"] + stExpand(g).map { "-" + $0 }
            stCorpusPass(library, items, run, path, bodies, &sums[i])
        }
    }
    print("  pass: changed functions, instructions before and after, ms\(getenv("SILOPT_ORACLE") == nil ? "" : ", functions as upstream's and not")")
    var clean = 0
    for s in sums {
        if s.bad == 0 { clean += 1 }
        let compared = getenv("SILOPT_ORACLE") == nil ? "" : ", \(s.same) same \(s.different) different"
        print("  \(s.name): \(s.changed), \(s.before) -> \(s.after), \(s.micros / 1000) ms\(compared)\(s.bad == 0 ? "" : "; \(s.bad) WRONG, \(s.example)")")
        t.check(s.bad == 0, s.name, s.example)
    }
    print("  \(clean) of \(sums.count) passes leave valid SIL")
}
