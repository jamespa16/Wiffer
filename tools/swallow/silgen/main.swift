// silgen: runs lib/swallow's checker and lib/silgen over source files, for
// tools/swallow/silgen/compare.py to compare with swiftc.
//
//   silgen --symbols [-D name] --module Swift @list --module m <files>
//   silgen --sil out.sil [-D name] --module Swift @list --module m <files>
//
// --sil writes the raw SIL of the last module, verifies each function and prints what
// couldn't be made (`error`) or isn't valid (`invalid`). --library: no statements outside
// of declarations, whatever the files are called.
// --symbols prints the mangled name of everything a symbol can be made for, with what
// it is. A development tool for the host: it isn't Embedded, unlike what it calls.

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

@main struct Main {
    static func main() {
        // The checker's recursion is bounded by requests, not by the host's 8 MB.
        var attr = pthread_attr_t()
        pthread_attr_init(&attr)
        pthread_attr_setstacksize(&attr, 512 << 20)
        var thread: pthread_t?
        pthread_create(&thread, &attr, { _ in Main.run(); return nil }, nil)
        pthread_join(thread!, nil)
    }

    static func run() {
        var modules: [(name: String, paths: [String])] = []
        var conditions: Set<String> = [], wanted: Set<String> = []
        var mode = "", output = "", isLibrary = false
        var args = Array(CommandLine.arguments.dropFirst())
        while !args.isEmpty {
            let a = args.removeFirst()
            switch a {
            case "-D": conditions.insert(args.removeFirst())
            case "--only": wanted.insert(args.removeFirst())
            case "--symbols": mode = a
            case "--sil": mode = a; output = args.removeFirst()
            case "--library": isLibrary = true
            case "--reach": isReaching = true
            case "--reach-all": isReaching = true; isReachingAll = true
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
            fputs("\(what): \(Int((seconds() - start) * 1000)) ms, peak \(megabytes()) MB\n", stderr)
            start = seconds()
        }
        for module in modules { _ = front.addModule(module.name, module.paths.map { SwlSource(path: $0, bytes: readAll($0) ?? []) }) }
        lap("parse")
        let sema = SwlSema(front)
        let list = sema.modules.filter { wanted.isEmpty || wanted.contains(sema.types.text($0.name)) }
        if mode == "--symbols" { symbols(sema, list) }
        if mode == "--sil" {
            for m in sema.modules where sema.types.text(m.name) == modules.last!.name { sema.checkAll(m) }
            lap("declarations")
            sil(sema, modules.last!.name, output, isLibrary)
            lap("SIL")
        }
        for d in front.diagnostics + sema.diagnostics.prefix(200) { fputs(front.format(d) + "\n", stderr) }
        lap("done, \(front.diagnostics.count + sema.diagnostics.count) messages")
    }

    static func sil(_ sema: SwlSema, _ name: String, _ output: String, _ isLibrary: Bool) {
        let start = seconds(), e = SgnEmitter(sema, moduleName: name)
        e.stack = 512 << 20
        let files = sema.front.modules.first { $0.name == name }?.files ?? []
        let main = isLibrary ? nil : files.count == 1 ? files[0] : files.first { $0.path == "main.swift" || $0.path.hasSuffix("/main.swift") }
        e.emitModule(main: main.map { Int32($0.index) } ?? -1)
        if isReaching { reach(e, seconds() - start) }
        for x in e.errors {
            var place = "?"
            if x.file >= 0 {
                let f = sema.front.files[Int(x.file)], p = f.location(Int(x.offset))
                place = "\(f.path):\(p.line):\(p.column)"
            }
            print("error \(place): \(x.message)")
        }
        for t in e.unsupportedTypes.sorted() { print("unsupported type \(t)") }
        let context = NsilContext(e.module)
        // swiftc's raw SIL has blocks that nothing leads to and loops without a way out as
        // well; its first passes take them away. These are counted, not hidden.
        func isAllowedRaw(_ text: String) -> Bool { text.hasSuffix("block is unreachable") || text.hasSuffix("function has infinite loop") }
        var good = 0, bad = 0, declared = 0, raw = 0
        for f in e.module.functions {
            if f.blocks.first == nil { declared += 1; continue }
            let found = sldVerify(f, context, lifetimes: .incomplete, limit: 4)
            if found.isEmpty { good += 1 } else if found.allSatisfy({ isAllowedRaw($0.text) }) { raw += 1 } else { bad += 1 }
            for v in found where !isAllowedRaw(v.text) { print("invalid \(f.name): \(v.step.name): \(v.text)") }
        }
        print("functions: \(good) valid, \(raw) valid but for unreachable blocks or endless loops, \(bad) invalid, \(e.errors.count) errors, \(declared) declared; \(Int((seconds() - start) * 1000)) ms")
        let ctx = StxContext(), text = SldPrinter(e.module, ctx, SldNames()).text()
        guard let f = fopen(output, "wb") else { print("error: can't write \(output)"); return }
        text.withUnsafeBytes { _ = fwrite($0.baseAddress, 1, $0.count, f) }
        fclose(f)
    }

    /// All that the program's functions refer to, and so on; tables only for existentials.
    static func reach(_ e: SgnEmitter, _ time: Double) {
        let start = seconds()
        var work = e.module.functions.filter { $0.isDefinition }, tables: Set<UnsafeMutableRawPointer> = [], seen: Set<String> = [], missing: Set<String> = []
        var classes: Set<SwiftObject> = []
        let own = work.count
        e.beginLibrary()
        func add(_ f: Function) {
            if f.isDefinition { return }
            let name = f.name.string
            guard seen.insert(name).inserted else { return }
            if e.load(name) == nil { missing.insert(name) }
            work += e.fresh
            e.fresh = []
        }
        func add(_ c: BridgedConformance) {
            guard c.isConcrete(), let key = c.opaqueValue, tables.insert(key).inserted, let t = e.module.witnessTable(of: c.isSpecializedConformance() ? c.getGenericConformance() : c) else { return }
            for x in t.entries {
                switch x.getKind() {
                case .method: if let f = x.getMethodWitness().function { add(f) }
                case .baseProtocol: add(x.getBaseProtocolWitness())
                case .associatedConformance: add(x.getAssociatedConformanceWitness())
                default: break
                }
            }
        }
        while let f = work.popLast() {
            for i in f.instructions {
                if let r = i as? FunctionRefBaseInst { add(r.referencedFunction) }
                for c in i.bridged.node.detail?.conformances ?? [] { add(c) }
                if isReachingAll {
                    let map = (i as? ApplySite)?.substitutionMap.bridged ?? i.bridged.node.detail?.substitutions ?? BridgedSubstitutionMap()
                    for c in map.conformances { add(c) }
                    if let a = i as? AllocRefInstBase, let d = a.type.nominal as? ClassDecl, classes.insert(SwiftObject(d)).inserted, let t = e.module.vTable(of: SwiftObject(d)) {
                        for x in t.entries { add(x.getImplementation().function) }
                    }
                }
            }
        }
        for n in missing.sorted() { print("no source \(n)") }
        print("reached: \(e.module.functions.filter { $0.isDefinition }.count - own) more functions, \(tables.count) tables; \(missing.count) without a body; \(Int(time * 1000)) + \(Int((seconds() - start) * 1000)) ms, \(megabytes()) MB")
    }
    static var isReaching = false, isReachingAll = false

    static func symbols(_ sema: SwlSema, _ modules: [SwlDecl]) {
        let names = SgnNames(sema)
        func emit(_ kind: String, _ name: String) { print("\(name)\t\(kind)") }
        func bodies(_ body: SwlBody?, _ context: SgnContext) {
            guard let body else { return }
            let found = names.number(body, context)
            for (_, c) in found.closures { emit(c.isAuto ? "autoclosure" : "closure", names.mangle(nil) { $0.closure(c) }) }
            for (_, d) in found.defers { emit("defer", names.mangle(nil) { var base = SgnMangleBase(); $0.context(d, &base) }) }
            for inner in body.nested {
                if inner.owner.kind == .function, !inner.owner.isInTypeContext { emit("local function", names.mangle(inner.owner) { $0.entity(inner.owner) }) }
                bodies(inner, .decl(inner.owner))
            }
        }
        var stack = Array(modules.reversed().flatMap { $0.members.reversed() })
        var seen: Set<Int32> = []
        while let d = stack.popLast() {
            guard seen.insert(d.id).inserted else { continue }
            if d.kind.isNominal { sema.synthesizeInitializers(of: d); stack += d.synthesized.reversed() }
            stack += d.members.reversed()
            switch d.kind {
            case .function: emit("function", names.mangle(d) { $0.entity(d) })
            case .initializer:
                emit("allocating init", names.mangle(d) { $0.initializer(d, allocating: true) })
                emit("init", names.mangle(d) { $0.initializer(d, allocating: false) })
            case .variable, .subscript:
                let letters: [StaticString] = ["g", "s", "r", "M", "x", "y", "b", "z", "lu", "au", "w", "W", "i", "p"]
                for l in letters { emit("accessor", names.mangle(d) { $0.accessor(l, d, isStatic: d.isStatic) }) }
                if d.kind == .variable {
                    emit("global accessor", names.mangle(d) { $0.accessor("au", d, isStatic: false) })
                    emit("initial value", names.mangle(d) { $0.initialValue(d) })
                    if sema.siblings(of: d).first === d {
                        emit("once function", names.mangle(nil) { $0.globalInitializer(sema.siblings(of: d), isFunction: true) })
                        emit("once token", names.mangle(nil) { $0.globalInitializer(sema.siblings(of: d), isFunction: false) })
                        if sema.hasInitialValue(d) { bodies(sema.checkInitializer(of: d), .initialValue(d)) }
                    }
                }
            case .class:
                let deinit_ = d.members.first { $0.kind == .deinitializer }
                if deinit_ == nil {
                    for l in ["fd", "fD"] as [StaticString] { emit("deinit", names.mangle(nil) { $0.nominal(d); $0.op(l) }) }
                }
            case .deinitializer:
                emit("deinit", names.mangle(d) { $0.deinitializer(d, deallocating: true) })
                emit("deinit", names.mangle(d) { $0.deinitializer(d, deallocating: false) })
            default: break
            }
            if d.kind.isFunction { bodies(sema.checkBody(of: d), .decl(d)) }
            for a in d.accessors { bodies(sema.checkBody(of: a), .decl(a)) }
            if d.kind == .function || d.kind == .initializer || d.kind == .subscript {
                for i in sema.params(of: d).indices where sema.params(of: d)[i].hasDefault {
                    emit("default argument", names.mangle(d) { $0.defaultArgument(d, i) })
                    bodies(sema.checkDefaultArgument(of: d, i), .defaultArgument(d, i))
                }
            }
            if d.kind.isNominal, d.kind != .protocol {
                for c in sema.conformances(of: d).list where !sema.isInvertible(c.proto) {
                    emit("witness table", names.witnessTable(c))
                    for r in sema.requirements(of: c.proto) {
                        if r.kind.isStorage {
                            for l in [.get, .set, .read, .modify, .yieldingBorrow, .yieldingMutate] as [SwlAccessorKind] {
                                let a = sema.makeDecl(.accessor, r.name, in: r.parent)
                                a.accessorKind = l
                                a.storage = r
                                emit("witness", names.witness(a, c))
                            }
                        } else { emit("witness", names.witness(r, c)) }
                    }
                }
            }
        }
        for m in modules { for file in sema.front.modules.first(where: { $0.name == sema.types.text(m.name) })?.files ?? [] { bodies(sema.checkTopLevel(file, in: m), .decl(m)) } }
    }
}
