// swallow: Swift source to an ELF object without swiftc: lib/swallow's parser and checker,
// lib/silgen, lib/silopt, lib/sillower and lib/codegen, all in memory. A host tool.
// SELF_HOST_ROADMAP.md SH9.
//   swallow [-Onone] [--kernel] [-D condition] [--sil file] [--verify] -o out.o
//       --library name file... --module name file...
// The standard library's sources are given like every module's, or as @list, a file with a
// path in each line. --sil: the SIL after `--stop raw|canonical|optimized` (the last one).

private var cmpStart: UInt = 0
private func cmpLap(_ what: String) {
    if getenv("SWALLOW_TIMES") != nil { var u = rusage(); getrusage(RUSAGE_SELF, &u); print("\(what): \((clock() - cmpStart) / 1000) ms, \(u.ru_maxrss >> 20) MB") }
    fflush(nil); cmpStart = clock()
}

struct CmpArguments {
    var modules: [(name: String, paths: [String])] = []
    var conditions: Set<String> = []
    var out = "", sil = "", stop = "", isKernel = false, isOptimized = true, isVerified = false, isLibrary = false, disabled: [String] = []

    init?(_ args: [String]) {
        var i = 0
        func next() -> String { i += 1; return i < args.count ? args[i] : "" }
        while i < args.count {
            let a = args[i]
            switch a {
            case "-Onone": isOptimized = false
            case "--kernel": isKernel = true
            case "--verify": isVerified = true
            case "--parse-as-library": isLibrary = true
            case "-D": conditions.insert(next())
            case "-o": out = next()
            case "--sil": sil = next()
            case "--stop": stop = next()
            case "--without": disabled.append(next())
            case "--module": modules.append((next(), []))
            default:
                if modules.isEmpty { print("a file without a module: \(a)"); return nil }
                if a.utf8.first == UInt8(ascii: "@") {
                    guard let list = hostReadFile(String(a.dropFirst())) else { print("can't read \(a.dropFirst())"); return nil }
                    modules[modules.count - 1].paths += list.split(separator: 10).map { String(decoding: $0, as: UTF8.self) }
                } else { modules[modules.count - 1].paths.append(a) }
            }
            i += 1
        }
        if modules.isEmpty { return nil }
    }
}

func cmpRun(_ a: CmpArguments) -> Bool {
    cmpStart = clock()
    var configuration = SwlBuildConfiguration()
    configuration.conditions.formUnion(a.conditions)
    let front = SwlFrontEnd(configuration: configuration)
    for m in a.modules {
        var sources: [SwlSource] = []
        for p in m.paths {
            guard let bytes = hostReadFile(p) else { print("can't read \(p)"); return false }
            sources.append(SwlSource(path: p, bytes: bytes))
        }
        _ = front.addModule(m.name, sources)
    }
    cmpLap("parsed")
    let name = a.modules[a.modules.count - 1].name, sema = SwlSema(front)
    for m in sema.modules where sema.types.text(m.name) == name { sema.checkAll(m) }
    cmpLap("checked")

    // Raw SIL of the program, then of what it reaches.
    let emitter = SgnEmitter(sema, moduleName: name)
    // The module refers to the emitter, and types to its context: to the end of the process.
    _ = Unmanaged.passRetained(emitter)
    let module = emitter.module
    let files = front.modules.first { $0.name == name }?.files ?? []
    let main = a.isLibrary ? nil : files.count == 1 ? files[0] : files.first { $0.path == "main.swift" || $0.path.hasSuffix("/main.swift") }
    emitter.emitModule(main: main.map { Int32($0.index) } ?? -1)
    cmpLap("SILGen, the program: \(module.functions.count) functions")
    let own = Set(module.functions.filter { $0.isDefinition }.map { SwiftObject($0) })
    var reach = CmpReach(emitter)
    // The runtime's functions that no SIL refers to: lib/sillower calls them.
    // Those that only SIL can refer to come when it does.
    let onlyFromSIL = ["eyPath", "AnyHashable", "_stdlib_", "DownCast", "Mangled", "Type", "Extents", "OpaqueSummary", "EnumCaseName"]
    let runtime = emitter.runtimeNames.keys.filter { n in
        (n.hasPrefix("swift_") || n.hasPrefix("_swift_")) && !onlyFromSIL.contains { n.contains($0) }
    }.sorted()
    for n in runtime { reach.add(n) }
    cmpLap("SILGen, the runtime: \(module.functions.count) functions")
    reach.follow(module.functions.filter { $0.isDefinition })
    cmpLap("SILGen, the library: \(module.functions.count) functions")
    for d in front.diagnostics + sema.diagnostics.prefix(100) { print(front.format(d)) }
    for x in emitter.errors {
        var place = "?"
        if x.file >= 0 {
            let f = front.files[Int(x.file)], p = f.location(Int(x.offset))
            place = "\(f.path):\(p.line):\(p.column)"
        }
        print("\(place): error: \(x.message)")
    }
    let context = NsilContext(module)
    func verify(_ after: String) -> Bool {
        if !a.isVerified { return true }
        var count = 0
        for f in module.functions where f.isDefinition {
            for v in sldVerify(f, context, lifetimes: .incomplete, limit: 2) where !(after == "raw" && (v.text.hasSuffix("block is unreachable") || v.text.hasSuffix("function has infinite loop"))) {
                count += 1
                if count <= 30 { print("\(after): \(f.name.string): \(v.text)") }
            }
        }
        return count == 0
    }
    func write(_ stage: String) -> Bool {
        if a.sil.isEmpty || a.stop != stage && !(a.stop.isEmpty && stage == "optimized") { return false }
        if !hostWriteFile(a.sil, SldPrinter(module, StxContext(), SldNames()).text()) { print("can't write \(a.sil)") }
        return a.stop == stage
    }
    _ = verify("raw")
    if write("raw") { return emitter.errors.isEmpty }

    // Swift's own passes.
    let layouts = SlwLayouts(module.ast)
    layouts.declInfo = { d in
        let path = cmpPath(d)
        return SlwDeclInfo(alignment: (d as? NominalTypeDecl)?.nsilAlignment ?? 0, isC: path == "_SwiftArrayBodyStorage" || path == "_SwiftHashingParameters")
    }
    var o = SoptOptions()
    o.isEmbedded = true
    o.assertConfiguration = a.isOptimized ? .Release : .Debug
    o.preservesDebugInfo = !a.isOptimized
    o.linkedFunctions = runtime.compactMap { emitter.load($0)?.name.string }
    o.disabledPasses = a.disabled
    o.verifyEach = getenv("SWALLOW_VERIFY") != nil
    if let s = getenv("SWALLOW_PASSES") { o.maxPasses = Int(String(cString: s)) ?? Int.max }
    o.typeLayout = { t in
        guard let l = try? layouts.layout(t), !l.isDynamic else { return nil }
        return SoptOptions.Layout(size: l.size, alignment: l.align, stride: l.stride, isBitwiseTakable: true)
    }
    var failed = 0
    module.ast.diagnosticHandler = { d in
        let isError = d.id.severity == .error
        if isError { failed += 1 }
        // SgnEmitter.sourceLoc
        var place = "?"
        let at = d.location.position, file = Int(at >> 32) - 1
        if front.files.indices.contains(file) {
            let p = front.files[file].location(Int(at & 0xFFFF_FFFF) - 1)
            place = "\(front.files[file].path):\(p.line):\(p.column)"
        }
        if isError || !a.isOptimized { print("\(place): \(isError ? "error" : "note"): \(d.message)") }
    }
    let manager = SoptPassManager(module, o)
    _ = Unmanaged.passRetained(manager)
    let copies = cmpForwardMarkers(module.functions.filter { !own.contains(SwiftObject($0)) }, manager)
    if getenv("SWALLOW_TIMES") != nil { for c in copies { print("copied in the library: \(c)") } }
    var running = ""
    // CmpReach has made all that is reached. The linker also asks for what is only in tables;
    // that stays a declaration.
    var isLinked = false, late: Set<String> = []
    manager.functionLoader = { n, _ in
        if let f = module.function(named: n), f.isDefinition { return f }
        if isLinked, emitter.waiting[n] != nil || emitter.later[n] != nil { late.insert(n + " by " + running) }
        return nil
    }
    func explain(_ stage: String) {
        if getenv("SWALLOW_TIMES") == nil { return }
        for f in module.functions where f.isDefinition && !f.isGeneric {
            for i in f.instructions {
                guard let x = i as? ApplySite, !x.callee.type.hasValidSignatureForEmbedded else { continue }
                print("\(stage): generic call in \(f.name.string): \(i)")
            }
        }
    }
    let isTraced = getenv("SWALLOW_TRACE") != nil
    manager.willRun = { n, f in
        isLinked = n != "mandatory-linker"
        running = f.map { "\(n) of " + $0.name.string } ?? n
        if isTraced { print("run " + running); fflush(nil) }
    }
    var missing = manager.run(pipelines: SoptPipelines.diagnostic(optimizing: a.isOptimized))
    cmpLap("canonical: \(module.functions.count) functions")
    explain("canonical")
    _ = verify("canonical")
    if write("canonical") { return true }
    if missing.contains("sil-move-only-checker"), !cmpAreChecked(module) { return false }
    if a.isOptimized { missing += manager.run(pipelines: SoptPipelines.performance()) + manager.run(pipelines: SoptPipelines.lowering()) }
    cmpLap("optimized: \(module.functions.count) functions")
    explain("optimized")
    for e in manager.errors.prefix(20) { print("after \(e.pass): \(e.message) in @\(e.function)") }
    if getenv("SWALLOW_TIMES") != nil && !late.isEmpty { print("missed by CmpReach: " + late.sorted().joined(separator: "\n  ")) }
    if getenv("SWALLOW_TIMES") != nil { print("not here: " + missing.joined(separator: " ")) }
    if !verify("optimized") || !manager.errors.isEmpty || failed > 0 { _ = write("optimized"); return false }
    if write("optimized") || a.out.isEmpty { return true }

    // The object.
    let m = SlwModule(module, layouts, a.isKernel ? .kernel : SlwOptions())
    m.lower(roots: module.functions.filter { $0.isDefinition && m.isRoot($0) })
    for x in m.problems.prefix(400) { print("not lowered: \(x.message) [\(x.item)]") }
    do throws(SlwError) {
        let bytes = try m.finish()
        guard hostWriteFile(a.out, bytes) else { print("can't write \(a.out)"); return false }
    } catch { print("no object: \(error.message)"); return false }
    cmpLap("object: \(m.functionCount) functions, \(m.module.stats.codeBytes) bytes of code")
    return m.problems.isEmpty
}

/// What marks noncopyable values for the move checker goes from the standard library's bodies:
/// upstream has checked their sources. Copies that it would have made moves are named.
func cmpForwardMarkers(_ list: [Function], _ manager: SoptPassManager) -> [String] {
    var copies: [String] = []
    for f in list where f.isDefinition {
        let own = SoptContext(manager, function: f), c = FunctionPassContext(_bridged: own.bridged)
        for i in f.instructions {
            if let m = i as? MarkUnresolvedNonCopyableValueInst {
                m.uses.replaceAll(with: m.operand.value, c)
                c.erase(instruction: m)
            } else if i is CopyValueInst || i is ExplicitCopyValueInst || (i as? CopyAddrInst)?.isTakeOfSource == false || (i as? LoadInst)?.loadOwnership == .copy,
                      let t = i.operands.first?.value.type.objectType, t.isMoveOnly, !t.isTrivial(in: f) { copies.append("\(f.name.string): \(i)") }
        }
        own.finish()
    }
    return copies
}
/// While there is no move checker, a program with values for it can't be compiled.
func cmpAreChecked(_ module: NsilModule) -> Bool {
    var isRight = true
    for f in module.functions where f.isDefinition && !f.isGeneric {
        for i in f.instructions where i is MarkUnresolvedNonCopyableValueInst {
            print("\(f.name.string): error: a noncopyable value, and there is no move checker: \(i)")
            isRight = false
        }
    }
    return isRight
}

/// The name with those of the types around it.
func cmpPath(_ d: Decl) -> String {
    var r = String(d.nsilName), p = d.nsilParent
    for _ in 0 ..< 100 {
        guard let q = p?.getAs(Decl.self), !(q is ModuleDecl) else { break }
        r = String(q.nsilName) + "." + r
        p = q.nsilParent
    }
    return r
}

private var cmpArguments: [String] = [], cmpParsed: CmpArguments? = nil, cmpStatus: Int32 = 1

@_cdecl("main")
func cmpMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
    for k in 1 ..< max(1, Int(argc)) { if let p = argv[k] { cmpArguments.append(String(cString: p)) } }
    cmpParsed = CmpArguments(cmpArguments)
    guard cmpParsed != nil else {
        print("usage: swallow [-Onone] [--kernel] [--parse-as-library] [-D condition]... [--verify] [--sil file [--stop raw|canonical|optimized]] [-o out.o] --module name file|@list...")
        return 2
    }
    // The checker's recursion is bounded by requests, not by the host's 8 MB.
    _ = host_run_with_stack(512 << 20, { _ in if let a = cmpParsed { cmpStatus = cmpRun(a) ? 0 : 1 }; return nil }, nil)
    return cmpStatus
}
