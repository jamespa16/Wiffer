// swallow: Swift source to an ELF object without swiftc: lib/swallow's parser and checker,
// lib/silgen, lib/silopt, lib/sillower and lib/codegen, all in memory. A host tool, and a program
// of Wiffer (swallow/).
// SELF_HOST_ROADMAP.md SH9.
//   swallow [-Onone] [--kernel] [-D condition] [--sil file] [--verify] -o out.o
//       [--package-name name] [--outline file] --stdlib @list --module name file...
//   swallow check file.outline program [entry]
// The exit status is 0 only if nothing at all went wrong; without --sil the first stage with an
// error is the last. out.o.inlined and out.o.unreached are written too, for `check`, which is
// silroute's: is all that the program uses in it?
// The standard library's sources are given like every module's, or as @list, a file with a
// path in each line; --stdlib: as modules SwiftShims and Swift, with their conditions.
// --sil: the SIL after `--stop raw|canonical|optimized` (the last one). --outline: what the
// passes leave, for `silroute check`. SWALLOW_EAGER=1: the library's functions get the mandatory
// passes whether something needs them or not. SWALLOW_LIBRARY=1: programs get them as they are in
// their sources, without the library's own passes. SWALLOW_DEBUGINFO=1: debug_values stay
// until the end, for --sil. SWALLOW_MESSAGES=n: so many of the checker's messages, not 100.
// SWALLOW_ORDER=1 lists the program's calls that depend on the order of a Set, a Dictionary or of
// addresses, instead of compiling it: for the compiler's own source (lib/silgen/README.md).
// SWALLOW_TIMES=1 prints how long each part and pass takes, and how much stack was used.
// These settings are environment variables, or arguments in front of all others.

/// The system's part, hostReadFile and so on: ../silroute/hostfiles on the host, swallow/platform.swift
/// in Wiffer.
///
/// The compiler's stack: what was measured, with room (SELF_HOST_ROADMAP.md SH10). In Wiffer it is
/// the program's, so the linker gets the same number, in build.sh and lib/build.
let cmpStackBytes = 64 << 20

private var cmpSettings: [String: String] = [:]
/// SWALLOW_<name>, from an argument in front of the others or from the environment.
private func cmpSetting(_ name: String) -> String? { cmpSettings[name] ?? hostSetting("SWALLOW_" + name) }

private var cmpStart = 0
private func cmpLap(_ what: String) {
    if cmpSetting("TIMES") != nil { print("\(what): \((hostMicros() - cmpStart) / 1000) ms, \(hostPeakMemory() >> 20) MB") }
    hostFlush(); cmpStart = hostMicros()
}
private func cmpInstructions(_ m: NsilModule) -> Int {
    var n = 0
    for f in m.functions where f.isDefinition { for b in f.blocks { for _ in b.instructions { n += 1 } } }
    return n
}

/// A variable with `@_silgen_name` or `@section` is used without asking whether it has its value
/// yet, so the passes must have made that static. (Upstream checks it in performance-diagnostics,
/// which lib/silopt doesn't have.)
private func cmpCheckStaticGlobals(_ m: NsilModule) {
    for g in m.globals where g.bridged.mustBeInitializedStatically() && !g.isDefinedExternally && g.staticInitValue == nil {
        let isSection = g.nsilOtherAttributes.contains { String($0).hasPrefix("[section ") }
        let at = g.bridged.getDecl().obj.map { $0.getAs(Decl.self).nsilLoc } ?? swift.SourceLoc()
        m.ast.diagnose(NsilDiagnostic(id: .bad_attr_on_non_const_global, arguments: [isSection ? "@section" : "@_silgen_name"], location: at, fixIts: []))
    }
}

struct CmpArguments {
    var modules: [(name: String, paths: [String])] = []
    var conditions: Set<String> = []
    var out = "", sil = "", stop = "", outline = "", package: String? = nil, isKernel = false, isOptimized = true, isVerified = false, isLibrary = false, disabled: [String] = []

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
            case "--outline": outline = next()
            case "--stdlib":
                conditions.formUnion(["SWIFT_USE_EMBEDDED_SWIFT_PLATFORM", "SWIFT_STDLIB_HAS_STDIN"])
                modules += [("SwiftShims", ["lib/swallow/shims/SwiftShims.swift"]), ("Swift", [])]
                guard add(next()) else { return nil }
            case "--package-name": package = next()
            case "--without": disabled.append(next())
            case "--module": modules.append((next(), []))
            default:
                if modules.isEmpty { print("a file without a module: \(a)"); return nil }
                if !add(a) { return nil }
            }
            i += 1
        }
        if modules.isEmpty { return nil }
    }

    /// A file of the last module, or @ and a file with their names.
    private mutating func add(_ a: String) -> Bool {
        if a.utf8.first != UInt8(ascii: "@") { modules[modules.count - 1].paths.append(a); return true }
        guard let list = hostReadFile(String(a.dropFirst())) else { print("can't read \(a.dropFirst())"); return false }
        modules[modules.count - 1].paths += list.split(separator: 10).map { String(decoding: $0, as: UTF8.self) }
        return true
    }
}

func cmpRun(_ a: CmpArguments) -> Bool {
    _ = hostPeakMemory() // In Wiffer it counts from here.
    cmpStart = hostMicros()
    var configuration = SwlBuildConfiguration()
    configuration.conditions.formUnion(a.conditions)
    let front = SwlFrontEnd(configuration: configuration)
    var reading = 0, readFiles = 0, readBytes = 0
    for m in a.modules {
        var sources: [SwlSource] = []
        let start = hostMicros()
        for p in m.paths {
            guard let bytes = hostReadFile(p) else { print("can't read \(p)"); return false }
            sources.append(SwlSource(path: p, bytes: bytes))
            readFiles += 1; readBytes += bytes.count
        }
        reading += hostMicros() - start
        _ = front.addModule(m.name, sources)
    }
    if cmpSetting("TIMES") != nil { print("read: \(readFiles) files, \(readBytes) bytes: \(reading / 1000) ms of the next") }
    cmpLap("parsed")
    let name = a.modules[a.modules.count - 1].name, sema = SwlSema(front)
    sema.packageName = a.package
    for m in sema.modules where sema.types.text(m.name) == name { sema.checkAll(m) }
    cmpLap("checked")

    // Raw SIL of the program, then of what it reaches.
    let emitter = SgnEmitter(sema, moduleName: name)
    emitter.stack = cmpStackBytes
    // The module refers to the emitter, and types to its context: to the end of the process.
    _ = Unmanaged.passRetained(emitter)
    let module = emitter.module
    emitter.keepSources()
    let files = front.modules.first { $0.name == name }?.files ?? []
    let main = a.isLibrary ? nil : files.count == 1 ? files[0] : files.first { $0.path == "main.swift" || $0.path.hasSuffix("/main.swift") }
    emitter.emitModule(main: main.map { Int32($0.index) } ?? -1)
    cmpLap("SILGen, the program: \(module.functions.count) functions")
    let own = Set(module.functions.filter { $0.isDefinition }.map { SwiftObject($0) })
    /// The C names of functions that are only declared.
    func declared() -> Set<String> { Set(module.functions.filter { !$0.isDefinition }.compactMap { SlwModule.attribute("asmname", $0.nsilOtherAttributes) }) }
    let declaredByProgram = declared()
    var reach = CmpReach(emitter)
    let runtime = cmpRuntime.map { $0.withUTF8Buffer { String(decoding: $0, as: UTF8.self) } }
    for n in runtime { reach.add(n) }
    cmpLap("SILGen, the runtime: \(module.functions.count) functions")
    reach.follow(module.functions.filter { $0.isDefinition })
    cmpLap("SILGen, the library: \(module.functions.count) functions")
    if cmpSetting("TIMES") != nil { print("  \(cmpInstructions(module)) instructions") }
    let messages = front.diagnostics + sema.diagnostics
    for d in messages.prefix(cmpSetting("MESSAGES").flatMap { Int($0) } ?? 100) { print(front.format(d)) }
    if messages.count > 100 { print("\(messages.count) messages of the checker") }
    // One of these anywhere, and there is no object.
    var isBroken = !emitter.errors.isEmpty || messages.contains { $0.severity == .error }
    for x in emitter.errors {
        var place = "?"
        if x.file >= 0 {
            let f = front.files[Int(x.file)], p = f.location(Int(x.offset))
            place = "\(f.path):\(p.line):\(p.column)"
        }
        print("\(place): error: \(x.message)")
    }
    // What the library wants from a program, such as _swift_allocate.
    let hooks = declared().subtracting(declaredByProgram)
    // What isn't the program's own is another module's: it goes once nothing uses it.
    for f in module.functions where !own.contains(SwiftObject(f)) { f.bridged.node.nsilLinkage = f.bridged.node.nsilLinkage.withExternal }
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
    if !verify("raw") { isBroken = true }
    if cmpSetting("ORDER") != nil {
        // The tables' own members that give an order, what goes through one as a sequence, and what
        // compares or sorts addresses. Not all of these matter: some sort afterwards.
        let members = ["12makeIterator", "4keys", "6values", "6filter", "8popFirst", "11removeFirst", "10startIndex", "9mapValues", "5first", "13randomElement"]
        let less = ["1loiySb", "1goiySb", "2leoiySb", "2geoiySb", "4sort", "6sorted", "s3min", "s3max", "3min", "3max"]
        // Optionals and arrays of tables, and `??`.
        let others = ["$eSD", "$eSh", "$eSq", "$es2qq", "$es27_", "$eSa"]
        for f in module.functions where f.isDefinition && own.contains(SwiftObject(f)) {
            for i in f.instructions {
                guard let x = i.nsilAsApplySite else { continue }
                let types = x.substitutionMap.replacementTypes.map { $0.description }
                let name = x.callee is WitnessMethodInst || x.callee is ClassMethodInst ? x.callee.description : x.referencedFunction?.name.string ?? "?"
                func has(_ list: [String]) -> Bool { list.contains { sgnContains(name, $0) } }
                let isTable = types.contains { $0.hasPrefix("Set<") || $0.hasPrefix("Dictionary<") }
                let isAddress = name.hasPrefix("$eSO") || types.contains { sgnContains($0, "Pointer") || sgnContains($0, "ObjectIdentifier") }
                guard (name.hasPrefix("$eSD") || name.hasPrefix("$eSh")) && has(members) || isAddress && has(less)
                    || isTable && (!others.contains { name.hasPrefix($0) } || name.hasSuffix("lufC")) else { continue }
                let p = i.location.bridged.getSourceLocation().position, at = Int(p & 0xFFFF_FFFF) - 1, file = Int(p >> 32) - 1
                let l = p > 0 && file >= 0 && file < front.files.count ? "\(front.files[file].path):\(front.files[file].location(at).line)" : "?"
                print("order\t\(l)\t\(name)\t\(types.joined(separator: " | "))\t\(f.name.string)")
            }
        }
        return true
    }
    if cmpSetting("PLACES") != nil {
        // For a comparison with swiftc's `-emit-silgen -Xllvm -sil-print-debuginfo`.
        for f in module.functions where f.isDefinition && own.contains(SwiftObject(f)) {
            print("places of \(f.name.string)")
            for i in f.instructions {
                let p = i.location.bridged.getSourceLocation().position, at = Int(p & 0xFFFF_FFFF) - 1, file = Int(p >> 32) - 1
                let l = p > 0 && file >= 0 && file < front.files.count ? front.files[file].location(at) : (line: 0, column: 0)
                print("  \(l.line):\(l.column) \(i)")
            }
        }
        return true
    }
    if write("raw") || isBroken && a.sil.isEmpty { return !isBroken }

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
    o.enableStackProtection = false
    // Nobody asks for a function that sets a variable without being called.
    o.linkedFunctions = runtime.compactMap { emitter.load($0)?.name.string } + reach.initializers
    o.disabledPasses = a.disabled
    // What passes make of the program's functions isn't among these, and stays.
    let library = Set(module.functions.filter { !own.contains(SwiftObject($0)) }.map { SwiftObject($0) })
    o.isLibrary = { library.contains(SwiftObject($0)) }
    o.isOnDemand = cmpSetting("EAGER") == nil
    o.optimizesLibrary = cmpSetting("LIBRARY") == nil
    o.verifyEach = cmpSetting("VERIFY") != nil
    if let s = cmpSetting("PASSES") { o.maxPasses = Int(s) ?? Int.max }
    o.typeLayout = { t in
        guard let l = try? layouts.layout(t), !l.isDynamic else { return nil }
        return SoptOptions.Layout(size: l.size, alignment: l.align, stride: l.stride, isBitwiseTakable: true)
    }
    var failed = 0, isLeftOut = false
    module.ast.diagnosticHandler = { d in
        if d.id.severity == .note && isLeftOut { return }
        isLeftOut = false
        // Only `-no-allocations` asks for these.
        switch d.id {
        case .embedded_swift_allocating, .embedded_swift_allocating_async, .embedded_swift_allocating_closure, .embedded_swift_allocating_coroutine,
             .embedded_swift_allocating_existential_box, .embedded_swift_allocating_existential_metatype_box, .embedded_swift_allocating_type,
             .embedded_swift_allocation_raw: isLeftOut = true; return
        default: break
        }
        let isError = d.id.severity == .error
        if isError { failed += 1 }
        // SgnEmitter.sourceLoc
        var place = "?"
        let at = d.location.position, file = Int(at >> 32) - 1
        if front.files.indices.contains(file) {
            let p = front.files[file].location(Int(at & 0xFFFF_FFFF) - 1)
            place = "\(front.files[file].path):\(p.line):\(p.column)"
        } else if let p = d.filePosition { place = "\(String(p.path)):\(p.line):\(p.column)" }
        // Warnings about the library are upstream's.
        if isError || at != 0 { print("\(place): \(isError ? "error" : d.id.severity == .warning ? "warning" : "note"): \(d.message)") }
    }
    let manager = SoptPassManager(module, o)
    // A call that a pass erases without a reason is an error.
    manager.watchesCalls = !a.outline.isEmpty
    _ = Unmanaged.passRetained(manager)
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
        if cmpSetting("TIMES") == nil { return }
        for f in module.functions where f.isDefinition && !f.isGeneric {
            for i in f.instructions {
                guard let x = i.nsilAsApplySite, !x.callee.type.hasValidSignatureForEmbedded else { continue }
                print("\(stage): generic call in \(f.name.string): \(i)")
            }
        }
    }
    let isTraced = cmpSetting("TRACE") != nil
    let isTimed = cmpSetting("TIMES") != nil
    var times: [String: (micros: Int, runs: Int, grown: Int)] = [:], started: [Int] = [], peak = hostPeakMemory(), ranOnFunctions = false
    manager.willRun = { n, f in
        isLinked = n != "mandatory-linker"
        running = f.map { "\(n) of " + $0.name.string } ?? n
        if isTraced { print("run " + running); hostFlush() }
        // What the function passes have left, before the next module pass throws any of it away. Not
        // for those that run inside of another pass, on one function each: there are thousands.
        if isTimed && f == nil && ranOnFunctions && started.isEmpty && n != "mandatory-inlining" { print("  before \(n): \(cmpInstructions(module)) instructions, \(hostPeakMemory() >> 20) MB") }
        ranOnFunctions = f != nil
        started.append(hostMicros())
    }
    manager.didRun = { n, f, _ in
        // A pass that asks for a function of the library waits for the passes that it gets.
        let spent = hostMicros() - started.removeLast()
        for k in started.indices { started[k] += spent }
        times[n, default: (0, 0, 0)].micros += spent
        times[n]!.runs += 1
        if isTimed { let p = hostPeakMemory(); times[n]!.grown += p - peak; peak = p }
        if isTimed && f == nil && started.isEmpty && n != "mandatory-inlining" { print("  after \(n): \(cmpInstructions(module)) instructions, \(hostPeakMemory() >> 20) MB") }
    }
    var missing = manager.run(pipelines: SoptPipelines.diagnostic(optimizing: a.isOptimized))
    cmpCheckStaticGlobals(module)
    cmpLap("canonical: \(module.functions.count) functions")
    if isTimed { print("  \(cmpInstructions(module)) instructions") }
    explain("canonical")
    if !verify("canonical") || !manager.errors.isEmpty || !manager.lostCalls.isEmpty || failed > 0 { isBroken = true }
    if write("canonical") { return !isBroken }
    if a.isOptimized {
        // The code generator has no use for it, and it would be half of all instructions. Some of the
        // inliner's decisions depend on it, so the code isn't quite the same without.
        if cmpSetting("DEBUGINFO") == nil { manager.dropDebugInfo() }
        missing += manager.run(pipelines: SoptPipelines.performance())
    }
    // For -Onone, too, as swiftc does (-Xllvm -sil-print-pass-name).
    missing += manager.run(pipelines: SoptPipelines.lowering())
    cmpLap("optimized: \(module.functions.count) functions")
    explain("optimized")
    for l in manager.lostCalls.prefix(20) { print("\(l.pass) lost a call of @\(l.callee) in @\(l.caller)") }
    if cmpSetting("TIMES") != nil {
        for (n, t) in times.sorted(by: { $0.value.micros > $1.value.micros }).prefix(40) { print("  \(t.micros / 1000) ms in \(t.runs) runs of \(n)") }
        for (n, t) in times.sorted(by: { $0.value.grown > $1.value.grown }).prefix(15) where t.grown >> 20 > 0 { print("  the peak grew by \(t.grown >> 20) MB in \(n)") }
    }
    for e in manager.errors.prefix(20) { print("after \(e.pass): \(e.message) in @\(e.function)") }
    if cmpSetting("TIMES") != nil && !late.isEmpty { print("missed by CmpReach: " + late.sorted().joined(separator: "\n  ")) }
    if cmpSetting("TIMES") != nil { print("not here: " + missing.joined(separator: " ")) }
    if !verify("optimized") || !manager.errors.isEmpty || !manager.lostCalls.isEmpty || failed > 0 || isBroken { _ = write("optimized"); return false }
    if !a.outline.isEmpty, !slrWriteOutline(module, to: a.outline) { print("can't write \(a.outline)"); return false }
    if write("optimized") || a.out.isEmpty { return true }

    // The object.
    var options = a.isKernel ? SlwOptions.kernel : SlwOptions()
    options.codegen.inline = a.isOptimized
    let m = SlwModule(module, layouts, options)
    // Nothing reads the SIL of a function whose code is written.
    m.dropBody = { module.eraseBody($0) }
    // The lowering takes what it needs of the runtime, and that takes what it needs of the program.
    // As roots, those that nobody uses would count as callers of what they call, until the linker
    // drops them: too late for the inliner. (If another object did call one, the linker says so.)
    m.lower(roots: module.functions.filter { f in
        f.isDefinition && m.isRoot(f) && (f.nsilFlags.contains(.markedAsUsed) || !library.contains(SwiftObject(f)) && !hooks.contains(SlwModule.symbolName(f)))
    })
    for x in m.problems.prefix(400) { print("not lowered: \(x.message) [\(x.item)]") }
    do throws(SlwError) {
        let bytes = try m.finish()
        if !m.problems.isEmpty { return false }
        for (path, bytes) in [(a.out, bytes), (a.out + ".unreached", cmpLines(m.unreached)), (a.out + ".inlined", cmpLines(m.inlinedAway))] {
            guard hostWriteFile(path, bytes) else { print("can't write \(path)"); return false }
        }
    } catch { print("no object: \(error.message)"); return false }
    cmpLap("object: \(m.functionCount) functions, \(m.module.stats.codeBytes) bytes of code")
    return true
}

private func cmpLines(_ all: [String]) -> [UInt8] { Array(all.reduce(into: "") { $0 += $1 + "\n" }.utf8) }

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

/// String(cString:) without strlen, which Wiffer's programs don't have.
private func cmpText(_ p: UnsafePointer<CChar>) -> String {
    var n = 0
    while p[n] != 0 { n += 1 }
    return String(decoding: UnsafeRawBufferPointer(start: p, count: n), as: UTF8.self)
}

@_cdecl("main")
func cmpMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
    for k in 1 ..< max(1, Int(argc)) { if let p = argv[k] { cmpArguments.append(cmpText(p)) } }
    while let a = cmpArguments.first, a.hasPrefix("SWALLOW_"), let at = a.firstIndex(of: "=") {
        cmpSettings[String(a[..<at].dropFirst(8))] = String(a[a.index(after: at)...])
        cmpArguments.removeFirst()
    }
    if cmpArguments.count == 3 || cmpArguments.count == 4, cmpArguments[0] == "check" {
        return slrCheck(sil: cmpArguments[1], elf: cmpArguments[2], entry: cmpArguments.count == 4 ? cmpArguments[3] : "main") ? 0 : 1
    }
    cmpParsed = CmpArguments(cmpArguments)
    guard cmpParsed != nil else {
        print("usage: swallow [-Onone] [--kernel] [--parse-as-library] [--package-name name] [-D condition]... [--verify] [--sil file [--stop raw|canonical|optimized]] [--outline file] [-o out.o] [--stdlib @list] --module name file|@list...")
        return 2
    }
    // The checker's recursion is bounded by requests, not by the host's 8 MB.
    let isMeasured = cmpSetting("TIMES") != nil
    guard let used = hostRunWithStack(cmpStackBytes, measured: isMeasured, { if let a = cmpParsed { cmpStatus = cmpRun(a) ? 0 : 1 } }) else {
        print("can't have a stack of \(cmpStackBytes >> 20) MB")
        return 1
    }
    if isMeasured { print("stack: \(used >> 10) KB of \(cmpStackBytes >> 10)") }
    return cmpStatus
}
