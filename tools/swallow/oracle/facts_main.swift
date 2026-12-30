// swallow-facts: runs lib/swallow's declaration checker over source files and
// prints what it found (swl_sema_facts.swift), for oracle.py to compare with swiftc.
//
//   swallow-facts [-D name] [--facts module] [--time] [--stack megabytes] [--conformances | --expressions [--trace offset]] --module Swift @list --module m <files>
//
// --conformances lists `Type: Protocol (module m)` instead, as tools/swallow/reached.txt
// has the witness tables. --expressions prints the typed tree of every body
// (swl_expr_facts.swift), for expressions.py; with --trace also how the solver
// went about the expression at that place.
//
// A development tool for the host: it isn't Embedded, unlike everything it calls.

import Darwin

func readAll(_ path: String) -> [UInt8]? {
    guard let f = fopen(path, "rb") else { return nil }
    defer { fclose(f) }
    var out: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = buf.withUnsafeMutableBytes { fread($0.baseAddress, 1, 65536, f) }
        if n <= 0 { return out }
        out.append(contentsOf: buf[0..<n])
    }
}

func seconds() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }
func megabytes() -> Int {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return usage.ru_maxrss >> 20
}

@main struct Facts {
    static func main() {
        // The checker's recursion is bounded by requests, not by the host's 8 MB.
        // --stack takes another size, or with 0 the main thread's own.
        let given = CommandLine.arguments.firstIndex(of: "--stack").flatMap { Int(CommandLine.arguments[$0 + 1]) }
        if given == 0 { return run() }
        var attr = pthread_attr_t()
        pthread_attr_init(&attr)
        pthread_attr_setstacksize(&attr, (given ?? 512) << 20)
        var thread: pthread_t?
        pthread_create(&thread, &attr, { _ in Facts.run(); return nil }, nil)
        pthread_join(thread!, nil)
    }

    static func run() {
        var modules: [(name: String, paths: [String])] = []
        var conditions: Set<String> = []
        var wanted: Set<String> = []
        var package: String?
        var sizeLimit = SwlTypes.maxSize, workLimit = SwlExprChecker.maxWork, time = false, quiet = false, tables = false, expressions = false
        var args = Array(CommandLine.arguments.dropFirst())
        while !args.isEmpty {
            let a = args.removeFirst()
            switch a {
            case "-D": conditions.insert(args.removeFirst())
            case "--facts": wanted.insert(args.removeFirst())
            case "--package-name": package = args.removeFirst()
            case "--max-type-size": sizeLimit = Int(args.removeFirst()) ?? sizeLimit
            case "--max-work": workLimit = Int(args.removeFirst()) ?? workLimit
            case "--stack": args.removeFirst()
            case "--time": time = true
            case "--conformances": tables = true
            case "--expressions": expressions = true
            #if SWL_TRACE
            case "--trace": swlTracedPlace = Int(args.removeFirst()) ?? -1
            #endif
            case "--quiet": quiet = true
            case "--module": modules.append((args.removeFirst(), []))
            default:
                if a.hasPrefix("@") {
                    modules[modules.count - 1].paths += readAll(String(a.dropFirst()))!.split(separator: 10).map { String(decoding: $0, as: UTF8.self) }
                } else { modules[modules.count - 1].paths.append(a) }
            }
        }
        var configuration = SwlBuildConfiguration()
        configuration.conditions.formUnion(conditions)
        let front = SwlFrontEnd(configuration: configuration)
        var start = seconds()
        func lap(_ what: String) {
            if time { fputs("\(what): \(Int((seconds() - start) * 1000)) ms, peak \(megabytes()) MB\n", stderr) }
            start = seconds()
        }
        for module in modules {
            _ = front.addModule(module.name, module.paths.map { SwlSource(path: $0, bytes: readAll($0) ?? []) })
        }
        lap("parse")
        let sema = SwlSema(front)
        sema.packageName = package
        lap("collect \(sema.decls.count) declarations")
        for module in sema.modules where wanted.isEmpty || wanted.contains(sema.types.text(module.name)) {
            sema.checkAll(module)
            lap("check \(sema.types.text(module.name))")
        }
        var isStray = false
        if expressions {
            var nodes = 0, bodies = 0, slowest = 0.0, worst = "", last = seconds(), most = 0, hardest = "", stray: [String] = []
            for module in sema.modules where wanted.isEmpty || wanted.contains(sema.types.text(module.name)) {
                sema.types.sizeLimit = sizeLimit
                sema.workLimit = workLimit
                let note = { (d: SwlDecl, body: SwlBody) in
                    nodes += body.nodes.count
                    bodies += 1
                    if let at = sema.strayOpened(in: body) { stray.append("\(sema.key(d)) \(sema.describe(d)) at \(at)") }
                    if sema.mostExprWork > most { most = sema.mostExprWork; hardest = sema.key(d) + " " + sema.describe(d) }
                    let now = seconds()
                    if now - last > slowest { slowest = now - last; worst = sema.key(d) + " " + sema.describe(d) }
                    last = now
                }
                if quiet { sema.checkBodies(of: module, body: note) } else { sema.expressionFacts(of: module, { print($0) }, body: note) }
            }
            lap("expressions: \(bodies) bodies, \(nodes) nodes, solver work \(sema.exprWork), at most \(most) for one expression in \(hardest); slowest \(Int(slowest * 1000)) ms \(worst)")
            // The facts can't show it, and SILGen has no value for such a type.
            for one in stray.prefix(20) { fputs("\(one): error: a type is opened here that nothing opens\n", stderr) }
            isStray = !stray.isEmpty
            if isStray { fputs("\(stray.count) errors, bodies with an opened type that nothing opens\n", stderr) }
        } else if !quiet {
            for module in sema.modules where wanted.isEmpty || wanted.contains(sema.types.text(module.name)) {
                if tables { sema.conformanceList(of: module) { print($0) } } else { sema.facts(of: module) { print($0) } }
            }
        }
        for d in front.diagnostics + sema.diagnostics { fputs(front.format(d) + "\n", stderr) }
        for d in sema.needsExpressionChecker { fputs("needs-SH8 \(sema.key(d)) \(sema.describe(d))\n", stderr) }
        fputs("\(front.diagnostics.count + sema.diagnostics.count) errors, \(sema.needsExpressionChecker.count) types need the expression checker, \(sema.types.count) types, \(sema.decls.count) declarations, \(sema.protocolRules.rules.count) protocol rules, request depth \(sema.deepestRequest), rule work \(sema.ruleWork) (at most \(sema.mostMinimizing))\n", stderr)
        lap("facts")
        if isStray { exit(1) }
    }
}
