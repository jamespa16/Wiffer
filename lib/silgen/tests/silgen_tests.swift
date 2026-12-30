// SILGen (lib/silgen). What the functions of tests/cases should be comes from swiftc:
// tools/swallow/silgen/fixtures.sh writes the *.facts, and refuses while a function's raw SIL
// differs from the pinned toolchain's.

func libTests(_ t: Tests) {
    let list = hostLines("git ls-files 'vendor/swift-stdlib/*.swift'")
    let stdlib = list.compactMap { path in t.readFile(path).map { SwlSource(path: path, bytes: $0) } }
    t.section("cases")
    let cases = ["structs", "calls", "initializers", "classes", "observers", "witnesses", "toplevel", "delegation", "convenience", "inlinearrays", "programs",
                 "noreturn", "loops", "places", "literals", "public", "statics", "errors", "closures", "patterns", "optionals", "rethrowing", "names",
                 "thunks", "weakself", "walks", "devices", "chains", "conformances", "collections", "hashing", "functionnames", "cases", "captures", "numbering",
                 "drivers", "documents", "engine", "tasks", "mainlocals", "scripts", "columns", "methodvalues", "classwitnesses",
                 "localproperties", "classcasts", "sequences", "latelets", "handlers", "payloads", "observedfields", "convertedclosures", "typederrors", "elements",
                 "hooks", "conversions", "inherited", "tuples", "parts", "cfunctions", "centries", "selfcaptures", "metatypethunks", "anyobjects", "typesabove", "overrides", "stubs", "listself", "nameless", "givenup", "sharedpatterns", "observedglobals", "superarguments", "nonmutating",
                 "existentials", "openplaces", "keypaths", "borrowaccessors", "discarding", "localdefaults",
                 "inlineliterals", "openeddelegation", "latelocals", "latevalues", "latecaptures", "closureswitch", "locallazy", "genericdefaults", "lazyinclosures", "references", "noncopyableswitch", "trees",
                 "boundmethods", "weakvalues", "collectioncasts", "sorting", "lazyandmodify", "errorkinds", "ownsequences",
                 "noncopyables", "classkinds", "subscriptkinds", "enumkinds", "stringkinds", "globalkinds",
                 "genericnoncopyable", "capturelists", "genericcollection", "optionalkinds", "arithmetic", "memorykinds", "hashkinds",
                 "attributekinds", "matrices", "genericclasses", "assignments", "pools", "handlers2", "lexers",
                 "readaccessors", "functionreferences", "classinits", "dynamicself", "ownliterals",
                 "linkedlists", "optionsets", "codecs", "geometry", "drawings", "buffers", "algorithms", "statemachines", "configurations",
                 "parsers", "handles", "abstractstores", "windows", "failableinits", "jumpkinds", "blockdevices", "balancedtrees",
                 "eventreaders", "extensionkinds", "chainedwrites", "indexedwrites", "foreigninits", "tupleparams", "nestedtuples", "loopelements",
                 "generictuples", "genericenums", "payloadless", "yieldedplaces", "yieldedvalues", "hardware", "queues", "views",
                 "shapes", "textkinds", "numerics", "interpreters", "valuegenerics", "slottables", "parameterkinds", "keptfunctions",
                 "visitors", "packets", "nodelists", "genericinits", "genericinits2", "inheritedinits", "classresults", "registries", "calendars", "typedthunks", "thrownkinds",
                 "autoclosures", "results", "components", "pictures", "inflaters", "documenttrees", "valuetuples", "pathreads", "jsontrees", "ringqueues",
                 "matrices2", "calculators", "networkcards", "filesystems", "graphs", "textcodecs",
                 "arenas", "classbound", "classbound2", "combinators", "observables", "commandtables", "codecpairs", "leases", "halfwaythrows", "classtables", "leasefields",
                 "leaseuses", "lentvalues", "noncopyableclasses", "classtables2", "leasefields2", "accesses", "readoverrides",
                 "conditionalshapes", "rawpointers", "wordsandlevels", "errorflows", "dynamictypes", "nodetrees", "noncopyablerequirements", "noncopyableaccessors", "noncopyableassociated",
                 "noncopyablechains", "labelledloops", "closurekinds", "noncopyableowners", "words", "rings", "associatedthunks", "randompatterns", "tuplesinmemory",
                 "randomexpressions", "owncasts", "castpatterns", "openedvalues", "openedsetters", "functionfields", "captureorder", "throwingelements", "unownedcaptures",
                 "matrixcaches", "shapesandnodes", "filestacks", "ownaccessors", "genericlinks", "subscriptdefaults", "parsersandstates", "devices",
                 "castfunctions", "worldsandviews", "animals",
                 "sortedvalues", "weakselfmembers", "publicinlines", "conditionclosures", "thrownerrors", "voidclosures", "treeequality", "arrayliterals", "optionalhooks", "classfeatures", "editors", "commonstatements",
                 "storedfunctions", "functionresults", "nonmutatingsetters", "randomfunctions", "returnedhooks", "throwingpairs", "keptinlists", "nonmutatingmodify", "genericoverrides", "observeroverrides", "emptyvalues", "optionalassociated", "tupleoverrides", "functionwitnesses", "throwingtuples", "randomcleanups",
                 "memberbases", "closureerrors", "genericmetatypes", "abstractinout", "returnedtuples", "keptresults", "tuplepayloads", "methodresults", "tupleparameters", "ignoredmembers",
                 "storedtuples", "ignoredforces", "optionalclosures", "voidparameters", "calledmembers", "calledelements", "ignoredelements", "chainedcalls", "randomgenerics",
                 "abstractfields", "genericerrors", "keypathuses", "spans", "superclasses", "splittuples", "plaincatches", "selfplaces", "tupleparts", "thrownboxes", "errorthunks", "errorfunctions", "erroroverrides", "wrappedparams", "wrappeduses", "wrappedcaptures", "externglobals", "externmain", "switchcasts", "switchsubjects", "metatypecasts", "inheritedtables"]
    // Each case that is there is in the list.
    let files = hostLines("git ls-files -co --exclude-standard 'lib/silgen/tests/cases/*.swift'")
    t.equal(files.count, Set(cases).count, "cases in the list")
    var total = 0
    for name in cases { total += silgenCase(t, stdlib, name) }
    print("silgen: \(total) functions as swiftc's")
    t.section("errors")
    silgenErrors(t, stdlib)
    t.section("library")
    silgenLibrary(t, stdlib)
    t.section("hostile")
    silgenHostile(t, stdlib)
    t.section("doubling")
    silgenDoubling(t, stdlib)
    t.section("deep")
    silgenDeep(t, stdlib)
    t.section("fuzz")
    silgenFuzz(t, stdlib, cases)
}

private func hostLines(_ command: String) -> [String] {
    guard let f = host_popen(command) else { return [] }
    defer { _ = host_pclose(f) }
    var out: [UInt8] = [], buf = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = buf.withUnsafeMutableBytes { fread($0.baseAddress, 1, 65536, f) }
        if n <= 0 { break }
        out.append(contentsOf: buf[0..<n])
    }
    return out.split(separator: 10).map { String(decoding: $0, as: UTF8.self) }
}

/// A checker of the standard library and `programs`, each a module.
private func silgenSema(_ stdlib: [SwlSource], _ programs: [(name: String, source: SwlSource)]) -> SwlSema {
    var configuration = SwlBuildConfiguration()
    configuration.conditions.formUnion(["SWIFT_USE_EMBEDDED_SWIFT_PLATFORM", "SWIFT_STDLIB_HAS_STDIN"])
    let front = SwlFrontEnd(configuration: configuration), shims = "lib/swallow/shims/SwiftShims.swift"
    _ = front.addModule("SwiftShims", [SwlSource(path: shims, bytes: hostReadFile(shims) ?? [])])
    _ = front.addModule("Swift", stdlib)
    for p in programs { _ = front.addModule(p.name, [p.source]) }
    return SwlSema(front)
}

private func silgenEmit(_ sema: SwlSema, _ name: String, isMain: Bool = false, stack: Int? = nil) -> SgnEmitter {
    for m in sema.modules where sema.types.text(m.name) == name { sema.checkAll(m) }
    let e = SgnEmitter(sema, moduleName: name)
    e.stack = stack ?? silgenStack
    e.emitModule(main: isMain ? sema.front.modules.first { $0.name == name }?.files.first.map { Int32($0.index) } ?? -1 : -1)
    return e
}

/// What is wrong with the functions that were made.
private func silgenVerify(_ e: SgnEmitter) -> [String] {
    let context = NsilContext(e.module)
    var out: [String] = []
    for f in e.module.functions where f.blocks.first != nil {
        // swiftc's raw SIL has these as well; its first passes take them away.
        for v in sldVerify(f, context, lifetimes: .incomplete, limit: 4) where !v.text.hasSuffix("block is unreachable") && !v.text.hasSuffix("function has infinite loop") {
            out.append("\(f.name): \(v.text)")
        }
        for i in f.instructions where !silgenConforms(i) { out.append("\(f.name): an existential without its conformances") }
    }
    // What a pass finds in the conformance is what the table says.
    for t in e.module.witnessTables where t.conformance.isValid() {
        for x in t.entries {
            guard case .associatedConformance(let type, let c) = x.storage, c.isValid() else { continue }
            if !t.conformance.getAssociatedConformance(type.getRawType(), c.node.proto.bridged).isValid() { out.append("\(nsilDescribe(t.conformance)): no \(nsilDescribe(type.getRawType()))") }
        }
    }
    return out
}

/// An existential is made with a conformance to each of its protocols. The text doesn't have them.
private func silgenConforms(_ i: Instruction) -> Bool {
    var t: BridgedASTType
    switch i {
    case let i as InitExistentialAddrInst: t = i.operands[0].value.type.bridged.ast
    case let i as InitExistentialRefInst: t = i.type.bridged.ast
    case let i as InitExistentialMetatypeInst: t = i.type.bridged.ast
    case let i as AllocExistentialBoxInst: t = i.type.bridged.ast
    default: return true
    }
    while t.isExistentialMetatypeType() { t = t.getInstanceTypeOfMetatype() }
    let c = i.bridged.InitExistentialAddrInst_getConformances()
    return c.getCount() == t.node.protocols.count && (0..<c.getCount()).allSatisfy { c.getAt($0).isValid() }
}

/// Lines and FNV-1a of each function and table, as compare.py's facts() has them.
private func silgenFacts(_ text: [UInt8]) -> [String] {
    var out: [String] = [], name = "", lines = 0, hash: UInt64 = 0
    func finish() {
        if lines == 0 { return }
        let digits = String(hash, radix: 16)
        out.append(String(repeating: "0", count: 16 - digits.utf8.count) + digits + " \(lines) " + name)
    }
    for line in text.split(separator: 10) where !line.starts(with: [47, 47]) {
        if line.starts(with: Array("sil".utf8)) {
            finish()
            let words = line.split(separator: 32, omittingEmptySubsequences: false)
            name = String(decoding: words.first { $0.first == 64 } ?? words[1], as: UTF8.self)
            (lines, hash) = (0, 0xcbf2_9ce4_8422_2325)
        } else if name.isEmpty { continue }
        lines += 1
        for c in line { hash = (hash ^ UInt64(c)) &* 0x100_0000_01b3 }
        hash = (hash ^ 10) &* 0x100_0000_01b3
    }
    finish()
    return out
}

private func silgenCase(_ t: Tests, _ stdlib: [SwlSource], _ name: String) -> Int {
    let path = "lib/silgen/tests/cases/" + name
    let source = t.readFile(path + ".swift") ?? [], sema = silgenSema(stdlib, [("main", SwlSource(path: path + ".swift", bytes: source))])
    let e = silgenEmit(sema, "main", isMain: source.starts(with: Array("// main\n".utf8)))
    t.equal(sema.diagnostics.count, 0, name + ": diagnostics")
    t.equal(e.errors.first?.message ?? "", "", name + ": errors")
    t.equal(silgenVerify(e).first ?? "", "", name + ": valid")
    let got = silgenFacts(SldPrinter(e.module, StxContext(), SldNames()).text())
    let want = String(decoding: t.readFile(path + ".facts") ?? [], as: UTF8.self).split(separator: "\n").map { String($0) }
    t.check(!want.isEmpty, name + ": fixture read")
    t.equal(got.count, want.count, name + ": items")
    for (a, b) in zip(got, want) where a != b { t.equal(a, b, name); break }
    return e.module.functions.reduce(0) { $0 + ($1.blocks.first == nil ? 0 : 1) }
}

/// What can't be made says so, with its place; the rest of the module is made.
private func silgenErrors(_ t: Tests, _ stdlib: [SwlSource]) {
    // Tuples deeper than SILGen takes apart: thunks that fail half-way, when their function
    // already has blocks and values.
    let deep = String(repeating: "(", count: 55) + "Int" + String(repeating: ", Int)", count: 55)
    let value = String(repeating: "(", count: 55) + "1" + String(repeating: ", 1)", count: 55)
    let programs: [(name: String, source: String, line: Int, made: Int)] = [
        ("a body with an error", "func f() -> Int { 1 }\nfunc g() -> Int { nope }\nfunc h() -> Int { f() }", 2, 2),
        ("a subscript in a key path", "func f() -> Int { 2 }\nfunc h() {}\nfunc g(_ s: [Int]) -> Int { let k = \\[Int].[1]; return s[keyPath: k] }", 3, 2),
        ("a witness thunk", "protocol P { associatedtype A; func f() -> A }\nstruct S: P { func f() -> \(deep) { \(value) } }\nfunc g() -> Int { 1 }", 2, 2),
        ("a witness thunk with arguments", "protocol P { associatedtype A; func f(_ x: A); subscript(_ i: Int) -> A { get } }\nstruct S: P { func f(_ x: \(deep)) {}; subscript(_ i: Int) -> \(deep) { \(value) } }\nfunc g() -> Int { 1 }", 2, 3),
        ("an override's thunk", "class A<T> { func f(_ x: T) {} }\nclass B: A<\(deep)> { override func f(_ x: \(deep)) {} }\nfunc g() -> Int { 1 }", 2, 9),
        ("a parameter pack", "func p<each T>(_ x: repeat each T) {}\nfunc g() -> Int { 1 }", 1, 1),
        ("a type with a parameter pack", "struct P<each T> {}\nfunc p(_ x: P<Int, Bool>) {}\nfunc g() -> Int { 1 }", 2, 1),
        ("a value of a type with a parameter pack", "struct P<each T> {}\nfunc g() { let x = P<Int, Bool>.self; _ = x }\nfunc h() -> Int { 1 }", 2, 1),
        ("any Q<Int> in a global", "protocol Q<E> { associatedtype E; func e() -> E }\nstruct S: Q { func e() -> Int { 5 } }\nlet g: any Q<Int> = S()\nfunc h() -> Int { 1 }", 3, 3),
        ("any Q<Int> in a property", "protocol Q<E> { associatedtype E; func e() -> E }\nstruct S: Q { func e() -> Int { 5 } }\nstruct B { var q: any Q<Int> }\nfunc h() -> Int { 1 }", 3, 3),
        ("any Q<Int> in a static property", "protocol Q<E> { associatedtype E; func e() -> E }\nstruct S: Q { func e() -> Int { 5 } }\nstruct B {\n static let q: any Q<Int> = S() }\nfunc h() -> Int { 1 }", 4, 3),
        ("any Q<Int> in a parameter", "protocol Q<E> { associatedtype E; func e() -> E }\nstruct S: Q { func e() -> Int { 5 } }\nfunc f(_ q: any Q<Int>) -> Int { q.e() }\nfunc h() -> Int { 1 }", 3, 3),
        ("any Q<Int> in a result", "protocol Q<E> { associatedtype E; func e() -> E }\nstruct S: Q { func e() -> Int { 5 } }\nfunc h() -> Int { 1 }\nfunc f() -> any Q<Int> { S() }", 4, 3),
        ("any Q<Int> in a variable", "protocol Q<E> { associatedtype E; func e() -> E }\nstruct S: Q { func e() -> Int { 5 } }\nfunc f() -> Int {\n let q: any Q<Int> = S(); return q.e() }\nfunc h() -> Int { 1 }", 4, 3),
        ("any Q<Int> in an array", "protocol Q<E> { associatedtype E; func e() -> E }\nstruct S: Q { func e() -> Int { 5 } }\nfunc f() -> Int {\n let a: [any Q<Int>] = [S()]; return a[0].e() }\nfunc h() -> Int { 1 }", 4, 3),
        ("any Q<Int> in a closure", "protocol Q<E> { associatedtype E; func e() -> E }\nstruct S: Q { func e() -> Int { 5 } }\nfunc f() -> Int {\n let c: (any Q<Int>) -> Int = { $0.e() }; return c(S()) }\nfunc h() -> Int { 1 }", 4, 3),
        ("a reabstraction thunk", "func call<T>(_ f: () -> T) -> T { f() }\nfunc h(_ f: () -> \(deep)) { _ = call(f) }\nfunc g() -> Int { 1 }", 2, 2),
    ]
    // Once, although the function is checked before its closure is.
    let late = "struct A { var g: () -> Int = {\n    let fd = 1\n    func create(_ r: Int) -> Int { r + fd + wrong }\n    let r = create(2)\n    return create(r)\n} }"
    let checked = silgenSema(stdlib, [("main", SwlSource(path: "t.swift", bytes: Array(late.utf8)))])
    _ = silgenEmit(checked, "main")
    t.equal(checked.diagnostics.count, 1, "a local function that is checked late: messages")
    for p in programs {
        let sema = silgenSema(stdlib, [("main", SwlSource(path: "t.swift", bytes: Array(p.source.utf8)))])
        let e = silgenEmit(sema, "main")
        t.equal(e.errors.count, 1, p.name + ": errors")
        if let x = e.errors.first {
            t.equal(x.file < 0 ? -1 : sema.front.files[Int(x.file)].location(Int(x.offset)).line, p.line, p.name + ": line")
            t.check(!x.message.hasPrefix("internal error"), p.name + ": message", x.message)
        }
        t.equal(silgenVerify(e).first ?? "", "", p.name + ": valid")
        t.equal(e.module.functions.reduce(0) { $0 + ($1.blocks.first == nil ? 0 : 1) }, p.made, p.name + ": functions")
    }
}

/// A library's variable that is used without asking for its value: nothing refers to the function
/// that sets it, so whoever loads the library asks for that by the variable.
private func silgenLibrary(_ t: Tests, _ stdlib: [SwlSource]) {
    let library = "@_silgen_name(\"seven\") var a: Int = 7\nvar b = 8\npublic func seven() -> Int { a }\npublic func eight() -> Int { b }"
    let program = "import Library\nfunc f() -> Int { seven() + eight() }"
    let sema = silgenSema(stdlib, [("Library", SwlSource(path: "l.swift", bytes: Array(library.utf8))), ("main", SwlSource(path: "t.swift", bytes: Array(program.utf8)))])
    let e = silgenEmit(sema, "main")
    t.equal(sema.diagnostics.count + e.errors.count, 0, "messages")
    e.beginLibrary()
    var asked: [String] = []
    for name in e.module.functions.filter({ !$0.isDefinition }).map({ $0.name.string }) where name.hasPrefix("$e7Library") {
        guard let f = e.load(name) else { t.check(false, name + ": loaded"); continue }
        for i in f.instructions {
            guard let g = i as? GlobalAccessInstruction, let n = e.initializer(of: g.global) else { continue }
            asked.append(g.global.name.string)
            t.check(e.load(n)?.isDefinition == true, "the function that sets it")
            t.equal(e.initializer(of: g.global) ?? "", "", "once")
        }
    }
    t.equal(asked.joined(separator: " "), "seven", "variables with a function of their own")

    // The deinits of its types are declared as they are written, not in the order of a table of addresses.
    let names = ["Delta", "Alpha", "Golf", "Bravo", "Echo", "Charlie", "Foxtrot"]
    let types = names.map { "public struct \($0): ~Copyable { var x: Int; public init(_ x: Int) { self.x = x }; deinit { print(x) } }" }
    let user = "import Library\n" + names.reversed().map { "func use\($0)(_ x: borrowing \($0)) {}" }.joined(separator: "\n")
    let d = silgenEmit(silgenSema(stdlib, [("Library", SwlSource(path: "l.swift", bytes: Array(types.joined(separator: "\n").utf8))), ("main", SwlSource(path: "t.swift", bytes: Array(user.utf8)))]), "main")
    d.beginLibrary()
    let deinits = d.module.functions.map { $0.name.string }.filter { $0.hasPrefix("$e7Library") && $0.hasSuffix("fD") }
    t.equal(deinits.compactMap { f in names.first { f.hasPrefix("$e7Library\($0.utf8.count)\($0)") } }.joined(separator: " "), names.joined(separator: " "), "deinits in their order")

    // bridge.h: lib/sillower makes the functions that say which one of a C header they are.
    let bridge = "@_extern(c) public func wm_hlt()\n@_extern(c) public func other()", kernel = "import Bridge\nfunc f() { wm_hlt(); other() }"
    let k = silgenEmit(silgenSema(stdlib, [("Bridge", SwlSource(path: "b.swift", bytes: Array(bridge.utf8))), ("main", SwlSource(path: "t.swift", bytes: Array(kernel.utf8)))]), "main")
    let text = withExtendedLifetime(k) { SldPrinter(k.module, StxContext(), SldNames()).text() }.split(separator: 10).filter { $0.starts(with: Array("sil [serialized] [asmname".utf8)) }
    t.equal(text.count, 2, "functions of the bridge")
    t.equal(text.map { String(decoding: $0.prefix { $0 != 64 }, as: UTF8.self) }.sorted().joined(separator: "/"),
            "sil [serialized] [asmname \"other\"] /sil [serialized] [asmname \"wm_hlt\"] [clang wm_hlt] ", "their attributes")
}

/// Programs that ask for a lot: each ends, soon, on a stack of 1 MB.
private func silgenHostile(_ t: Tests, _ stdlib: [SwlSource]) {
    func times(_ n: Int, _ separator: String, _ item: (Int) -> String) -> String { (0..<n).map(item).joined(separator: separator) }
    let programs: [(name: String, source: String)] = [
        ("a long sum", "func f(_ x: Int) -> Int { " + times(300, " + ") { _ in "x" } + " }"),
        ("a large array", "let a: [UInt8] = [" + times(5000, ", ") { "\($0 % 256)" } + "]"),
        ("arrays in arrays", "let a = " + String(repeating: "[", count: 60) + "1" + String(repeating: "]", count: 60)),
        ("closures in closures", "let a = " + String(repeating: "{ ", count: 60) + "1" + String(repeating: " }", count: 60)),
        ("a long chain of calls", "struct S { var a: [Int] = []; func s() -> S { self } }\nlet a = S()" + String(repeating: ".s()", count: 200)),
        ("many conditional values", "func f(_ b: Bool) -> Int { " + String(repeating: "b ? 1 : ", count: 100) + "2 }"),
        ("a type that doubles", "func f() { let a0 = (1, 2); " + times(20, "; ") { "let a\($0 + 1) = (a\($0), a\($0))" } + "; _ = a20 }"),
        ("structs that double", "struct S0 { var a = 1 }\n" + times(30, "\n") { "struct S\($0 + 1) { var a = S\($0)(), b = S\($0)() }" } + "\nfunc f() -> S30 { S30() }"),
        ("a value in itself", "struct A { var b: B? }\nstruct B { var a: A? }\nfunc f(_ x: A) -> A { x }"),
        ("a case in itself", "enum E { case a(E), b }\nfunc f(_ x: E) -> E { x }"),
        ("properties without a type", "class A { lazy var a: [] = [1]; var b: [] { didSet {} } }\nclass B: A { override var a: [] { didSet {} } }\nstruct C { lazy var a: Nothing = 1; lazy var b: Int? = nil }\nfunc f(_ x: A, _ y: inout C) -> Any { x.a = []; return (x.a, x.b, y.a, y.b) }"),
        ("a class above itself", "class A: B { var a = 1 }\nclass B: A { var b = 1 }\nfunc f() -> A { A() }"),
        ("a switch of tuples", "enum E { case a, b, c, d }\nfunc f(_ e: (E, E, E, E, E, E)) -> Int { switch e {\n" + times(64, "\n") { n in "case (" + times(6, ", ") { ["_", ".a", ".b", ".c"][n >> ($0 % 6) & 3] } + "): \(n)" } + "\ndefault: 0 } }"),
        ("a switch of a thousand cases", "enum E { case " + times(1000, ", ") { "c\($0)" } + " }\nfunc f(_ e: E) -> Int { switch e {\n" + times(1000, "\n") { "case .c\($0): \($0)" } + "\n} }"),
        ("ifs in ifs", "func f(_ x: Int) -> Int { " + times(100, " ") { "if x > \($0) {" } + " return 1 " + String(repeating: "}", count: 100) + "; return 2 }"),
        ("loops in loops", "func f(_ x: Int) { " + times(60, " ") { "for a\($0) in 0..<x {" } + String(repeating: "}", count: 60) + " }"),
        ("many defers", "func g() {}\nfunc f(_ x: [Int]) { " + times(200, "; ") { "defer { g() }; if x.count == \($0) { return }" } + " }"),
    ]
    var slowest = (0, "")
    for p in programs {
        var took = 0, invalid = ""
        silgenOnStack {
            let sema = silgenSema(stdlib, [("main", SwlSource(path: "t.swift", bytes: Array(p.source.utf8)))])
            let start = hostMillis()
            let e = silgenEmit(sema, "main")
            took = hostMillis() - start
            if sema.diagnostics.isEmpty { invalid = silgenVerify(e).first ?? "" }
        }
        t.equal(invalid, "", p.name + ": valid")
        t.check(took < 10000, p.name, "took \(took) ms")
        if took > slowest.0 { slowest = (took, p.name) }
    }
    print("silgen: hostile programs, slowest \(slowest.0) ms (\(slowest.1))")
}
/// Types that hold two of the one before, or themselves twice: whatever walks over fields or
/// payloads (trivial or not, in memory or not, noncopyable, empty, conformances, switches, the
/// verifier) must not walk over each path to a type. 40 levels have 2^40 of them.
private func silgenDoubling(_ t: Tests, _ stdlib: [SwlSource]) {
    let n = 40
    func chain(_ first: String, _ n: Int = 40, _ step: (Int) -> String) -> String { first + "\n" + (0..<n).map(step).joined(separator: "\n") + "\n" }
    func uses(_ t: String) -> String {
        "func f(_ x: \(t)) -> \(t) { let y = x; var z = y; z = x; return z }\nfunc g(_ x: consuming \(t), _ o: \(t)?) { x = o ?? x }\nfinal class H { var v: \(t); init(_ v: \(t)) { self.v = v } }\n"
    }
    var programs: [(name: String, source: String)] = [
        ("structs", chain("struct S0 { var a = 1 }") { "struct S\($0 + 1) { var a: S\($0), b: S\($0) }" } + uses("S\(n)")),
        ("structs with arrays", chain("struct S0 { var a: [Int] }") { "struct S\($0 + 1) { var a: S\($0), b: S\($0) }" } + uses("S\(n)")),
        ("structs with existentials", chain("protocol Q { func m() }\nstruct S0 { var a: any Q }") { "struct S\($0 + 1) { var a: S\($0), b: S\($0) }" } + uses("S\(n)")),
        ("structs with optionals", chain("struct S0 { var a: [Int]? }") { "struct S\($0 + 1) { var a: S\($0)??, b: (S\($0), S\($0))? }" } + uses("S\(n)")),
        ("enums", chain("enum E0 { case a([Int]), b }") { "enum E\($0 + 1) { case a(E\($0), E\($0)), b((E\($0), E\($0))) }" } + uses("E\(n)")),
        ("generic structs", chain("struct S0<T, U> { var a: T; var b: U }") { "struct S\($0 + 1)<T, U> { var a: S\($0)<T, U>, b: S\($0)<U, T> }" } + uses("S\(n)<Int, [Int]>") + "func k<T, U>(_ x: S\(n)<T, U>) -> S\(n)<T, U> { let y = x; return y }"),
        ("an enum in itself", "indirect enum T { case a(T, T), b((T, T)), c([T], T), d }\n" + uses("T")),
        ("a generic enum in itself", "indirect enum T<A> { case a(T, T), b((T, T)), c([T], T), d(A), e(T<A>?) }\n" + uses("T<Int>") + "func k<A>(_ x: T<A>) -> T<A> { let y = x; return y }"),
        ("an enum that grows", "struct P<A> { var a: A }\nindirect enum T<A> { case a(T<P<A>>, T<P<A>>), d(A) }\n" + uses("T<Int>")),
        ("enums in each other", "indirect enum A { case a(B, B), x }\nindirect enum B { case b(A, C, A), y }\nstruct C { var a: A, b: B, c: A }\n" + uses("C")),
        ("a class in itself", "final class K<T> { var a: K<T>?, b: K<T>?; var t: T; init(_ t: T) { self.t = t } }\nstruct S<T> { var a: K<T>, b: K<S<T>>, c: K<S<T>> }\n" + uses("S<Int>")),
        ("noncopyable structs", chain("struct S0: ~Copyable { var a = 1; deinit {} }") { "struct S\($0 + 1): ~Copyable { var a: S\($0), b: S\($0) }" } + "func f(_ x: consuming S\(n)) -> S\(n) { let y = x; return y }\nfunc g(_ x: consuming S\(n)) {}"),
        ("noncopyable enums", chain("enum E0: ~Copyable { case a(Int), b }") { "enum E\($0 + 1): ~Copyable { case a(E\($0)), b(E\($0)) }" } + "func f(_ x: consuming E\(n)) -> E\(n) { switch consume x { case .a(let y): return .b(y); case .b(let y): return .a(y) } }"),
        ("equal structs", chain("struct S0: Hashable { var a = 1 }") { "struct S\($0 + 1): Hashable { var a: S\($0), b: S\($0) }" } + "func f(_ x: S\(n), _ y: S\(n)) -> Bool { x == y && x.hashValue == 1 }"),
        ("equal generic structs", chain("struct S0<T> { var a: T }\nextension S0: Equatable where T: Equatable {}") { "struct S\($0 + 1)<T> { var a: S\($0)<T>, b: S\($0)<T> }\nextension S\($0 + 1): Equatable where T: Equatable {}" } + "func f(_ x: S\(n)<Int>, _ y: S\(n)<Int>) -> Bool { x == y }"),
        ("implied conformances", chain("struct S0 { var a = 1 }") { "struct S\($0 + 1) { var a: S\($0), b: S\($0) }" } + "func g<T: Sendable>(_ x: T) {}\nfunc h<T: BitwiseCopyable>(_ x: T) {}\nfunc f(_ x: S\(n)) { g(x); h(x) }"),
        ("a switch of enums in themselves", "indirect enum T { case a(T, T), d, e(T) }\nfunc f(_ x: T, _ y: T) -> Int { switch (x, y) { case (.a(.a, .d), .d): 1; case (.a(.d, .a(.a, _)), .e): 2; case (_, .a(.e(.e), .e(.d))): 3; case (.a, .a), (.d, .d): 4; case (.e(let p), .e(.a(let q, _))): f(p, q); default: 0 } }"),
        ("a switch of enums that double", chain("enum E0 { case a(Int), b }") { "enum E\($0 + 1) { case a(E\($0)), b(E\($0)) }" } + "func f(_ x: E\(n)) -> Int { switch x { case .a(.a): 1; case .a(.b(.a)): 2; case .a(.b(.b)): 3; case .b(_): 4 } }"),
        ("protocols", chain("protocol P0 { associatedtype A }", 6) { "protocol P\($0 + 1): P\($0) { associatedtype B\($0): P\($0); associatedtype C\($0): P\($0) }" } + "func f<T: P6>(_ x: T, _ y: T.B5) {}"),
    ]
    let classes = 300
    programs.append(("a long chain of classes", chain("class A<T> { func f(_ x: T) -> Int { 0 }; var v = 1 }\nclass C0: A<Int> { override func f(_ x: Int) -> Int { 1 } }", classes) { "class C\($0 + 1): C\($0) { override func f(_ x: Int) -> Int { \($0) }; var v\($0) = 1 }" }
        + "func g(_ c: A<Int>) -> Int { c.f(1) }\nfunc h() -> Int { let c = C\(classes)(); return g(c) + c.v\(classes - 1) + c.f(2) }"))
    var slowest = (0, "")
    silgenOnStack {
        let sema = silgenSema(stdlib, programs.enumerated().map { ("w\($0.offset)", SwlSource(path: "w\($0.offset).swift", bytes: Array($0.element.source.utf8))) })
        for (i, p) in programs.enumerated() {
            let start = hostMillis(), before = sema.diagnostics.count
            let e = silgenEmit(sema, "w\(i)")
            t.equal(sema.diagnostics.dropFirst(before).first?.message ?? e.errors.first?.message ?? "", "", p.name + ": no messages")
            t.equal(silgenVerify(e).first ?? "", "", p.name + ": valid")
            let took = hostMillis() - start
            t.check(took < 10000, p.name, "took \(took) ms")
            if took > slowest.0 { slowest = (took, p.name) }
        }
    }
    // Every class's table has the entries of all above it, up to the limit; beyond it there is an error.
    for count in [300, SgnEmitter.maxSuperclasses + 5] {
        let text = chain("class C0 { func f() -> Int { 0 }; func g() {} }", count) { "class C\($0 + 1): C\($0) { override func f() -> Int { \($0) }; func f\($0)() {} }" }
        silgenOnStack {
            let sema = silgenSema(stdlib, [("main", SwlSource(path: "c.swift", bytes: Array(text.utf8)))])
            let e = silgenEmit(sema, "main")
            if count > SgnEmitter.maxSuperclasses {
                // The checker's limit (SwlSema.maxClasses) comes first, and there is no object after its error.
                t.check(sema.diagnostics.contains { $0.severity == .error && $0.message.hasSuffix("inherits from too many others") }, "too many superclasses")
                return
            }
            t.equal(e.errors.first?.message ?? "", "", "\(count) superclasses")
            // f, g, init, deinit and each class's own.
            t.equal(e.module.vTables.map { $0.entries.count }.max() ?? 0, count + 4, "entries of the last one's table")
            t.equal(e.module.vTables.reduce(0) { $0 + $1.entries.count }, (0...count).reduce(0) { $0 + $1 + 4 }, "entries of all tables")
        }
    }
    print("silgen: \(programs.count) programs with types that double, slowest \(slowest.0) ms (\(slowest.1))")
}
/// Deep trees by every path that calls itself: too deep is an error with a place, on 1 MB.
private func silgenDeep(_ t: Tests, _ stdlib: [SwlSource]) {
    func times(_ n: Int, _ s: String) -> String { String(repeating: s, count: n) }
    func each(_ n: Int, _ separator: String, _ item: (Int) -> String) -> String { (0..<n).map(item).joined(separator: separator) }
    let node = "final class N { var n: N; var o: N?; var i = 1; init(_ x: N) { n = x }; func s() -> N { self }; subscript(_ i: Int) -> N { get { n } set { n = newValue } } }\n"
    let tree = "indirect enum T { case a(T), b(T, T), c }\n"
    let programs: [(name: String, source: String)] = [
        ("sum", "func f(_ x: Int) -> Int { x" + times(300, " + x") + " }"),
        ("calls", node + "func f(_ x: N) -> N { x" + times(300, ".s()") + " }"),
        ("calls in arguments", "func g(_ x: Int) -> Int { x }\nfunc f(_ x: Int) -> Int { " + times(90, "g(") + "x" + times(90, ")") + " }"),
        ("members", node + "func f(_ x: N) -> Int { x" + times(700, ".n") + ".i }"),
        ("places", node + "func f(_ x: N) { x" + times(700, ".n") + ".i += 1 }"),
        ("subscripts as places", node + "func f(_ x: N) { x" + times(700, "[0]") + ".i += 1 }"),
        ("optional chains", node + "func f(_ x: N) -> N? { x" + times(300, ".o?") + ".n }"),
        ("forced values", node + "func f(_ x: N) { x" + times(300, ".o!") + ".i = 1 }"),
        ("conditional values", "func f(_ b: Bool) -> Int { " + times(250, "b ? 1 : ") + "2 }"),
        ("defaults", "func f(_ x: Int?) -> Int { " + times(100, "x ?? ") + "2 }"),
        ("tuples", "func f(_ x: Int) { let a = " + times(60, "(") + "x" + times(60, ", 1)") + "; _ = a }"),
        ("ignored tuples", "func f(_ x: Int) { _ = " + times(60, "(") + "x" + times(60, ", 1)") + " }"),
        ("assigned tuples", "func f(_ x: inout Int) { " + times(40, "(") + "x" + times(40, ", _)") + " = " + times(40, "(") + "1" + times(40, ", 1)") + " }"),
        ("tuple patterns", "func f() { let " + times(40, "(") + "x" + times(40, ", _)") + " = " + times(40, "(") + "1" + times(40, ", 1)") + "; _ = x }"),
        ("cases in cases", tree + "func f(_ x: T) -> Int { switch x { case " + times(80, ".a(") + ".c" + times(80, ")") + ": 1\ndefault: 0 } }"),
        ("`if case` in cases", tree + "func f(_ x: T) -> Int { if case " + times(80, ".b(.c, ") + "let y" + times(80, ")") + " = x { _ = y; return 1 }; return 0 }"),
        ("else ifs", "func f(_ x: Int) -> Int { " + each(90, " else ") { "if x == \($0) { return \($0) }" } + "; return 0 }"),
        ("ifs", "func f(_ x: Int) -> Int { " + times(90, "if x > 0 { ") + "return 1 " + times(90, "}") + "; return 2 }"),
        ("switches", "func f(_ x: Int) -> Int { " + times(40, "switch x { case 0: ") + "return 1 " + times(40, "\ndefault: break }") + "; return 2 }"),
        ("do in do", "func f(_ x: Int) { " + times(80, "do { ") + "_ = x " + times(80, "}") + " }"),
        ("while and repeat", "func f(_ x: Int) { " + times(45, "while x > 0 { repeat { ") + times(45, "} while x > 1 }") + " }"),
        ("defers in defers", "func g() {}\nfunc f() { " + times(60, "defer { ") + "g() " + times(60, "}") + " }"),
        ("closures", "func f(_ x: Int) { let a = " + times(60, "{ ") + "x" + times(60, " }") + "; _ = a }"),
        ("functions in functions", "func f(_ x: Int) { " + each(60, " ") { "func a\($0)() {" } + " _ = x " + times(60, "}") + " }"),
        ("functions in a row", "func f(_ x: Int) -> Int { " + each(700, "; ") { "func a\($0)() -> Int { a\($0 + 1)() }" } + "; func a700() -> Int { x }; return a0() }"),
        ("many cleanups", node + "func f(_ x: N) { " + each(2000, "; ") { "let a\($0) = x.s()" } + " }"),
        ("cleanups on many ways out", node + "func f(_ x: N) { " + each(300, "; ") { "let a\($0) = x.s(); if a\($0).i == \($0) { return }" } + " }"),
        ("optional types", "func f(_ x: Int" + times(60, "?") + ") -> Int" + times(60, "?") + " { x }"),
        ("function types", "func f(_ x: @escaping " + times(80, "(Int) -> ") + "Int) -> " + times(80, "(Int) -> ") + "Int { x }"),
        ("generic types", "struct G<T> { var a: T }\nfunc f(_ x: " + times(60, "G<") + "Int" + times(60, ">") + ") -> " + times(60, "G<") + "Int" + times(60, ">") + " { x }"),
        ("a row of structs", "struct S0 { var a: [Int] = [] }\n" + each(1500, "\n") { "struct S\($0 + 1) { var a = S\($0)() }" } + "\nfunc f(_ x: S1500) -> S1500 { x }"),
        ("a row of structs, last first", each(1500, "\n") { "struct S\($0) { var a: S\($0 + 1) }" } + "\nstruct S1500 { var a: [Int] }\nfunc f(_ x: S0) -> S0 { x }"),
        ("a row of enums", "enum E0 { case a([Int]) }\n" + each(1500, "\n") { "enum E\($0 + 1) { case a(E\($0)), b }" } + "\nfunc f(_ x: E1500) -> E1500 { x }"),
        ("a row of classes", "class A0 { func f() {} }\n" + each(700, "\n") { "class A\($0 + 1): A\($0) { override func f() {} }" } + "\nfunc f(_ x: A700) { x.f() }"),
        ("a row of protocols", "protocol P0 { func f() }\n" + each(60, "\n") { "protocol P\($0 + 1): P\($0) {}" } + "\nstruct S: P60 { func f() {} }\nfunc f<T: P60>(_ x: T) { x.f() }"),
        ("types in types", each(80, " ") { "struct S\($0) {" } + " var a = 1 " + times(80, "}")),
    ]
    let isLoud = getenv("WIFFER_SILGEN_DEEP") != nil
    var tooDeep = 0, slowest = (0, "")
    silgenOnStack {
        let sema = silgenSema(stdlib, programs.enumerated().map { ("d\($0.offset)", SwlSource(path: "d\($0.offset).swift", bytes: Array($0.element.source.utf8))) })
        for (i, p) in programs.enumerated() {
            if isLoud { print("  \(p.name)") }
            let start = hostMillis(), before = sema.diagnostics.count
            let e = silgenEmit(sema, "d\(i)")
            let took = hostMillis() - start, messages = sema.diagnostics.count - before
            let made = e.module.functions.reduce(0) { $0 + ($1.blocks.first == nil ? 0 : 1) }
            // A program that the front end or the checker refuses says nothing about SILGen.
            t.equal(messages + (sema.front.modules.first { $0.name == "d\(i)" }?.files.reduce(0) { $0 + $1.diagnostics.count } ?? 1), 0, p.name + ": messages")
            t.check(made + e.errors.count > 0, p.name, "nothing was made")
            if messages == 0 { t.equal(silgenVerify(e).first ?? "", "", p.name + ": valid") }
            for x in e.errors where x.file < 0 { t.check(false, p.name, "an error without a place: \(x.message)") }
            if e.errors.contains(where: silgenIsTooDeep) { tooDeep += 1 }
            if isLoud { print("    \(messages) messages, \(made) functions, \(e.errors.count) errors, \(took) ms: \(e.errors.first?.message ?? "")") }
            if took > slowest.0 { slowest = (took, p.name) }
        }
    }
    // With room there is none.
    silgenOnStack(16 << 20) {
        let sema = silgenSema(stdlib, [("main", SwlSource(path: "t.swift", bytes: Array(programs[0].source.utf8)))]), e = silgenEmit(sema, "main")
        t.equal(sema.diagnostics.count, 0, "sum on 16 MB: diagnostics")
        t.equal(e.errors.first?.message ?? "", "", "sum on 16 MB")
    }
    // With little of it there is a message with a place.
    silgenOnStack {
        let sema = silgenSema(stdlib, [("main", SwlSource(path: "t.swift", bytes: Array(programs[0].source.utf8)))]), e = silgenEmit(sema, "main", stack: 64_000)
        t.check(e.errors.contains { silgenIsTooDeep($0) && $0.file >= 0 }, "sum on 64 KB: nested too deeply")
    }
    print("silgen: \(programs.count) deep programs, \(tooDeep) of them too deep, slowest \(slowest.0) ms (\(slowest.1))")
}
/// The function's name comes after the message.
private func silgenIsTooDeep(_ e: SgnError) -> Bool {
    let all = Array(e.message.utf8), words = Array("nested too deeply".utf8)
    return all.indices.contains { all[$0...].starts(with: words) }
}
private var silgenJob: () -> Void = {}
/// With 1 MB of stack, or WIFFER_SILGEN_STACK.
private var silgenStack = 1 << 20
private func silgenOnStack(_ size: Int? = nil, _ body: @escaping () -> Void) {
    silgenJob = body
    silgenStack = size ?? (getenv("WIFFER_SILGEN_STACK").flatMap { Int(String(cString: $0)) } ?? 1) << 20
    _ = host_run_with_stack(silgenStack, { _ in silgenJob(); return nil }, nil)
    silgenJob = {}
}

/// Mutants of the cases: never a trap, and never wrong SIL for what the checker takes.
///
///   WIFFER_SILGEN_FUZZ=20000 WIFFER_HOSTTEST_MAX_SECS=7200 ./run.sh --hosttest silgen
///
/// runs that many, and keeps those it is at in build/hosttest/silgen-<n>.swift.
private func silgenFuzz(_ t: Tests, _ stdlib: [SwlSource], _ cases: [String]) {
    func number(_ name: String) -> Int? { getenv(name).flatMap { Int(String(cString: $0)) } }
    let long = number("WIFFER_SILGEN_FUZZ"), count = long ?? 300, batch = 25
    let seeds = cases.compactMap { hostReadFile("lib/silgen/tests/cases/" + $0 + ".swift") }
    var random = TestRandom(seed: UInt64(truncatingIfNeeded: number("WIFFER_SILGEN_SEED") ?? 0x519))
    var made = 0, errors = 0, whole = 0
    silgenOnStack {
        for first in stride(from: 0, to: count, by: batch) {
            let mutants = (0..<batch).map { i -> (name: String, source: SwlSource) in
                var m = seeds[random.below(seeds.count)]
                for _ in 0..<(1 + random.below(3)) { silgenMutate(&m, seeds, &random) }
                if long != nil { _ = hostWriteFile("build/hosttest/silgen-\(i).swift", m) }
                return ("m\(first + i)", SwlSource(path: "m\(first + i).swift", bytes: m))
            }
            let sema = silgenSema(stdlib, mutants)
            for (name, _) in mutants {
                let before = sema.diagnostics.count
                let e = silgenEmit(sema, name)
                errors += e.errors.count
                for x in e.errors where x.file < 0 { t.check(false, name, "an error without a place: \(x.message)") }
                made += e.module.functions.reduce(0) { $0 + ($1.blocks.first == nil ? 0 : 1) }
                if sema.diagnostics.count == before {
                    whole += 1
                    t.equal(silgenVerify(e).first ?? "", "", "\(name): valid")
                }
            }
        }
    }
    t.check(whole > 0, "mutants without errors")
    print("silgen: \(count) mutants, \(whole) of them right, \(made) functions, \(errors) not made")
}
/// By lines, words and `;`, so that much of it is still Swift.
private func silgenMutate(_ m: inout [UInt8], _ seeds: [[UInt8]], _ random: inout TestRandom) {
    func words(_ s: [UInt8]) -> [Range<Int>] {
        var out: [Range<Int>] = [], at = 0
        while at < s.count {
            func isWord(_ c: UInt8) -> Bool { c >= 48 && c <= 57 || c >= 65 && c <= 90 || c >= 97 && c <= 122 || c == 95 }
            var end = at + 1
            if isWord(s[at]) { while end < s.count, isWord(s[end]) { end += 1 } }
            if s[at] > 32 { out.append(at..<end) }
            at = end
        }
        return out
    }
    let mine = words(m)
    if mine.isEmpty { return }
    let a = mine[random.below(mine.count)], b = mine[random.below(mine.count)]
    switch random.below(5) {
    case 0: m.replaceSubrange(a, with: Array(m[b]))
    case 1: m.removeSubrange(a)
    case 2:
        let other = seeds[random.below(seeds.count)], theirs = words(other)
        m.replaceSubrange(a, with: Array(other[theirs[random.below(theirs.count)]]))
    case 3:
        let tokens: [StaticString] = ["?", "!", "inout ", "&", "try ", "Int", "String", "[Int]", "nil", "self", "()", "0", "{ }", "throws ", "static ", "let ", "var ", "return ", "any ", ".", "-", "\"\\(1)\"", "Any", "_"]
        let x = tokens[random.below(tokens.count)]
        m.replaceSubrange(a, with: Array(UnsafeBufferPointer(start: x.utf8Start, count: x.utf8CodeUnitCount)))
    default:
        // A line of another case.
        let lines = seeds[random.below(seeds.count)].split(separator: 10)
        m += [10] + Array(lines[random.below(lines.count)])
    }
}
