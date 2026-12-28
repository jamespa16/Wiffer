// The expression and statement checker (swl_expr*.swift, swl_stmt*.swift). What the
// bodies in tests/expr should be comes from swiftc: `compare.sh fixtures` writes the
// *.facts, and refuses while there is a difference from the pinned toolchain.

private let swlExprCases = "lib/swallow/tests/expr/"

func swlExprTests(_ t: Tests) {
    let stdlib = swlTreeFiles().filter { $0.hasPrefix("vendor/swift-stdlib/") }.compactMap { path in t.readFile(path).map { SwlSource(path: path, bytes: $0) } }
    t.section("checker: bodies")
    for name in ["calls", "statements", "existentials", "values", "classes", "keypaths", "members", "casts", "opaque", "names", "programs", "gaps", "everyday", "everyday2", "everyday3", "everyday4", "everyday5", "everyday6", "everyday7", "everyday8", "everyday9", "everyday10", "everyday11", "everyday12", "everyday13", "everyday14", "everyday15", "everyday16", "dependent", "contexts", "imported", "superclasses", "opened", "lowlevel", "generics", "moveonly", "borrowing", "ranking", "everyday17", "everyday18", "everyday19", "everyday20", "everyday21", "everyday22", "everyday23", "everyday24", "everyday25", "everyday26"] { swlTestBodies(t, stdlib, name) }
    t.section("checker: errors in bodies")
    swlTestErrors(t, stdlib, swlExprCases + "errors.swift") { $0.expressionFacts(of: $0.modules[2], { _ in }) }
    // The statements of a main file see what is private to it.
    let main = """
        private let secret = 3; fileprivate struct P { fileprivate var a = 1; private(set) var c = 3 }; private func p() -> P { P() }
        fileprivate var pp = p(); pp.a = secret; let s = pp.a + pp.c
        """
    let program = swlSema(stdlib, [SwlSource(path: "main.swift", bytes: Array(main.utf8))])
    program.checkAll(program.modules[2])
    program.expressionFacts(of: program.modules[2], { _ in })
    t.equal(swlErrors(program), "", "private declarations in a main file")
    t.section("checker: bodies in every place")
    swlTestPlaces(t, stdlib)
    t.section("checker: the kernel's header")
    swlTestBridge(t)
    t.section("checker: which self")
    swlTestSelves(t, stdlib)
    t.section("checker: closures in closures")
    swlTestNestedClosures(t, stdlib)
    t.section("checker: hostile bodies")
    swlTestHostileBodies(t, stdlib)
    t.section("checker: types that are too large")
    swlTestSmallTypes(t, stdlib)
    swlTestShownTypes(t, stdlib)
    t.section("checker: stack of bodies")
    swlTestBodyStack(t, stdlib)
    t.section("checker: fuzz of bodies")
    swlTestExprFuzz(t, stdlib)
}

/// Every type with more than a few parts is an error here: wherever one is made and then
/// taken apart, as a tuple or a function, there may be none. Errors, never a trap.
private func swlTestSmallTypes(_ t: Tests, _ stdlib: [SwlSource]) {
    var errors = 0
    for name in ["calls", "existentials", "values", "classes", "keypaths", "members", "casts", "opaque", "gaps"] {
        let path = swlExprCases + name + ".swift", bytes = t.readFile(path) ?? []
        for size in [3, 5, 8, 12, 18, 30, 60] {
            let sema = swlSema(stdlib, SwlSource(path: path, bytes: bytes))
            sema.checkAll(sema.modules[2])
            sema.types.sizeLimit = size
            sema.expressionFacts(of: sema.modules[2], { _ in })
            errors += sema.diagnostics.count
            t.check(size > 5 || !sema.diagnostics.isEmpty, "\(name), types of \(size) parts", "no error")
            t.check(!sema.diagnostics.contains { $0.message.hasPrefix("internal error") }, "\(name), types of \(size) parts: no internal error", swlErrors(sema))
        }
    }
    print("checker: types that are too large: \(errors) errors")
}

/// A type in a message ends with `...` after a fixed number of parts, however large it is;
/// facts and keys have all of it.
private func swlTestShownTypes(_ t: Tests, _ stdlib: [SwlSource]) {
    func doubled(_ start: String, _ count: Int, _ next: (String) -> String) -> String {
        var out = "let a0 = \(start)"
        for i in 1...count { out += "; let a\(i) = " + next("a\(i - 1)") }
        return out
    }
    func message(_ body: String) -> String {
        let sema = swlSema(stdlib, SwlSource(path: "/shown.swift", bytes: Array("func f(_ i: Int) { \(body) }".utf8)))
        sema.checkAll(sema.modules[2])
        sema.expressionFacts(of: sema.modules[2], { _ in })
        t.check(sema.partsLeft == nil, "nothing is left out after a message")
        return sema.diagnostics.first?.message ?? "no error"
    }
    func list(_ count: Int) -> String { swlJoined(Array(repeating: "Swift.Int", count: count), ", ") }
    let start = "cannot convert value of type '", end = "' to specified type 'Swift.Bool'"
    // The tuple is a part, too.
    func tuple(_ count: Int) -> String { "let a = (" + swlJoined(Array(repeating: "i", count: count), ", ") + "); let b: Bool = a" }
    t.equal(message(tuple(3)), start + "(" + list(3) + ")" + end, "a small type in a message")
    t.equal(message(tuple(99)), start + "(" + list(99) + ")" + end, "a type of 100 parts in a message")
    t.equal(message(tuple(100)), start + "(" + list(99) + ", ...)" + end, "a type of 101 parts in a message")
    // 32,767 parts, and arrays 110 deep.
    let large = message(doubled("i", 14) { "(\($0), \($0))" } + "; let b: Bool = a14")
    t.check(large.hasPrefix(start) && large.hasSuffix("...)" + end) && large.utf8.count < 2_000, "a type of 32,767 parts in a message", large)
    let deep = message(doubled("i", 110) { "[\($0)]" } + "; let b: Bool = a110")
    t.equal(deep, start + String(repeating: "[", count: 100) + "..." + String(repeating: "]", count: 100) + end, "a deep type in a message")
}

/// A file of small functions, node by node.
private func swlTestBodies(_ t: Tests, _ stdlib: [SwlSource], _ name: String) {
    let path = swlExprCases + name + ".swift"
    let sema = swlSema(stdlib, SwlSource(path: path, bytes: t.readFile(path) ?? []))
    sema.checkAll(sema.modules[2])
    let start = hostMillis()
    var got: [String] = []
    var stray: [String] = []
    sema.expressionFacts(of: sema.modules[2], { got.append(String($0.dropFirst(path.count + 1))) }) { d, body in
        if let at = sema.strayOpened(in: body) { stray.append("\(sema.types.text(d.name)) at \(at)") }
    }
    let took = hostMillis() - start
    t.equal(swlErrors(sema), "", name + ": no errors")
    t.check(stray.isEmpty, name + ": what is opened", stray.first ?? "")
    got.sort(by: swlLess)
    let want = String(decoding: t.readFile(swlExprCases + name + ".facts") ?? [], as: UTF8.self).split(separator: "\n").map { String($0) }
    t.check(want.count > 100, name + ": fixture read")
    t.equal(got.count, want.count, name + ": facts")
    for (a, b) in zip(got, want) where a != b { t.equal(a, b, name); break }
    print("checker: \(name): \(got.count) facts, \(took) ms, solver work \(sema.exprWork), at most \(sema.mostExprWork)")
}

/// Code in every place that can have some: when it is right there is no error, and when a
/// name in it is unknown there is exactly that one. Most have a local function that needs a
/// variable after it, which is looked at last. `@` is where the name goes.
private func swlTestPlaces(_ t: Tests, _ stdlib: [SwlSource]) {
    let late = "let k = 1; func up(_ r: Int) -> Int { r + k + @ }; let r = up(1); "
    let places: [(name: String, source: String)] = [
        ("a function", "func f() -> Int { \(late)return up(r) }"),
        ("a method", "struct S { func f() -> Int { \(late)return up(r) } }"),
        ("an initialiser", "struct S { var a: Int; init() { \(late)a = up(r) } }"),
        ("a deinitialiser", "final class C { deinit { \(late)_ = up(r) } }"),
        ("a getter", "var a: Int { \(late)return up(r) }"),
        ("a setter", "var a: Int { get { 1 } set { \(late)_ = up(newValue + r) } }"),
        ("an observer", "var a = 1 { didSet { \(late)_ = up(oldValue + r) } }"),
        ("a subscript", "struct S { subscript(i: Int) -> Int { \(late)return up(r) } }"),
        ("an extension", "extension Int { func f() -> Int { \(late)return up(r) } }"),
        ("a main file", "\(late)_ = up(r)"),
        ("a block of a main file", "if true { \(late)_ = up(r) }"),
        ("a global's value", "let a: Int = { \(late)return up(r) }()"),
        ("a property's value", "struct S { var a: () -> Int = { \(late)return up(r) } }"),
        ("a static property's value", "struct S { static let a: Int = { \(late)return up(r) }() }"),
        ("a lazy property's value", "final class C { lazy var a: Int = { \(late)return up(r) }() }"),
        ("a default argument", "func f(_ g: () -> Int = { \(late)return up(r) }) -> Int { g() }"),
        ("an initialiser's default argument", "struct S { init(_ g: () -> Int = { \(late)return up(r) }) { _ = g() } }"),
        ("a case's default argument", "enum E { case a(_ g: () -> Int = { \(late)return up(r) }) }"),
        ("a subscript's default argument", "struct S { subscript(i: Int, g: () -> Int = { \(late)return up(r) }) -> Int { g() } }"),
        ("a closure", "func f() { let c = { () -> Int in \(late)return up(r) }; _ = c() }"),
        ("a closure that is an argument", "func f() -> [Int] { [1].map { n in \(late)return up(r) + n } }"),
        ("a local variable's getter", "func f(_ n: Int) -> Int { var a: Int { \(late)return up(r) + n }; return a }"),
        ("a local variable's observer", "func f(_ n: Int) { var a = n { didSet { \(late)_ = up(r) + oldValue + n } }; a = 1 }"),
        ("a local variable's value", "func f(_ n: Int) -> Int { let m = n; lazy var a = m + @; return a }"),
        ("the same in a closure", "func f(_ n: Int) -> [Int] { [n].map { e in let m = e + n; lazy var a = m + @; return a } }"),
        ("a local function's default argument", "func f() -> Int { func h(_ g: () -> Int = { \(late)return up(r) }) -> Int { g() }; return h() }"),
        ("a local type's method", "func f() -> Int { struct L { func m() -> Int { \(late)return up(r) } }; return L().m() }"),
        ("a local type's property", "func f() -> Int { struct L { var a: () -> Int = { \(late)return up(r) } }; return L().a() }"),
        ("a local type's subscript", "func f() -> Int { struct L { subscript(i: Int, j: Int = @) -> Int { i + j } }; return L()[1] }"),
        ("a defer", "func f() { defer { \(late)_ = up(r) } }"),
        ("a branch that is a value", "func f(_ b: Bool) -> Int { let a = if b { @ } else { 2 }; return a }"),
        ("a string", "func f() -> String { \"a \\([1].map { $0 + @ }.count)\" }"),
    ]
    func check(_ source: String) -> (sema: SwlSema, errors: [String]) {
        let sema = swlSema(stdlib, SwlSource(path: "main.swift", bytes: Array(source.utf8)))
        sema.checkAll(sema.modules[2])
        sema.expressionFacts(of: sema.modules[2], { _ in })
        return (sema, sema.diagnostics.map(\.message))
    }
    func with(_ value: String, _ source: String) -> String {
        source.split(separator: "@", omittingEmptySubsequences: false).joined(separator: value)
    }
    for place in places {
        t.equal(check(with("2", place.source)).errors.joined(separator: " | "), "", place.name)
        t.equal(check(with("nowhere", place.source)).errors.joined(separator: " | "), "cannot find 'nowhere' in scope", place.name + ", wrong")
    }
    // What a function needs only for another one that it calls; that comes after both.
    let calls = check("func f(_ n: Int) -> Int { func a() -> Int { b() }; func b() -> Int { v + n }; let v = 3; let c = { a() }; return c() }")
    t.equal(calls.errors.joined(separator: " | "), "", "captures")
    let types = calls.sema.types
    func names(_ list: [SwlDecl]) -> String { list.map { types.text($0.name) }.sorted(by: swlLess).joined(separator: " ") }
    if let f = calls.sema.modules[2].members.first(where: { types.text($0.name) == "f" }), let body = calls.sema.checkBody(of: f) {
        for inner in body.nested { t.equal(names(inner.captures), "n v", "captures of " + types.text(inner.owner.name)) }
        t.equal(body.nested.count, 2, "local functions")
        t.equal(body.closures.map { names($0.captures) }.joined(separator: " | "), "n v", "captures of a closure")
    } else { t.check(false, "captures: body") }
    // And whatever `expressionFacts` would leave out is an error: a function, its local one
    // and a closure.
    let sema = check("func f() -> Int { \(with("2", late))return [r].map { up($0) }.count }").sema
    t.equal(sema.diagnostics.count, 0, "all are checked")
    sema.reportUnchecked(in: sema.modules[2], SwlBodyCount())
    t.equal(sema.diagnostics.map(\.message).joined(separator: " | "), Array(repeating: "internal error: the body of this was not checked", count: 3).joined(separator: " | "), "none are checked")
}

/// Functions made of closures in closures whose values are `if` and `switch`, as arguments
/// of generic functions, in variables with and without a type, and as statements. They are
/// right by construction: swiftc takes 450 of the same shapes without an error.
private struct SwlNestedClosures {
    var random: TestRandom
    static let types = ["Int", "String", "Double", "UInt8", "Int?", "[Int]"]
    static let literals = [["1", "x", "n", "2"], ["\"a\"", "s", "\"b\\(x)\""], ["1", "2.5", "d"], ["1", "200", "u"], ["nil", "x", "3", "o"], ["[]", "[1, x]", "a"]]

    mutating func literal(_ t: Int) -> String { SwlNestedClosures.literals[t][random.below(SwlNestedClosures.literals[t].count)] }
    /// Something that is a `t` where one is expected.
    mutating func value(_ t: Int, _ k: Int) -> String {
        if k <= 0 { return literal(t) }
        switch random.below(9) {
        case 0: return literal(t)
        case 1: return "give { \(value(t, k - 1)) }"
        case 2, 3: return "give { if b { \(value(t, k - 1)) } else { \(value(t, k - 1)) } }"
        case 4: return "give { switch x { case 0: \(value(t, k - 1)); case 1: \(literal(t)); default: \(value(t, k - 1)) } }"
        case 5: return "give { let q\(k): \(SwlNestedClosures.types[t]) = \(value(t, k - 1)); return q\(k) }"
        case 6: return "give { let q\(k) = \(typed(t, k - 1)); let r\(k): \(SwlNestedClosures.types[t]) = b ? q\(k) : q\(k); return r\(k) }"
        case 7: return "pick(\(typed(t, k - 1))) { if b { $0 } else { \(value(t, k - 1)) } }"
        default: return t == 0 ? "give { if let y = o { y } else { \(value(t, k - 1)) } }" : "give { give { if let y = o { \(value(t, k - 1)) } else { \(value(t, k - 1)) } } }"
        }
    }
    /// The same where nothing says the type.
    mutating func typed(_ t: Int, _ k: Int) -> String {
        if t < 2, random.below(10) < 7 { return value(t, k) }
        return k > 0 ? "give { () -> \(SwlNestedClosures.types[t]) in \(value(t, k)) }" : "(\(literal(t)) as \(SwlNestedClosures.types[t]))"
    }
    mutating func statement(_ k: Int) -> String {
        let t = random.below(SwlNestedClosures.types.count), kind = random.below(6)
        if k <= 0 || kind < 2 {
            if t < 2, random.below(10) < 6 { return "let v = \(typed(t, 3)); _ = v" }
            return "let v: \(SwlNestedClosures.types[t]) = \(value(t, 3)); _ = v"
        }
        switch kind {
        case 2: return "run { \(statement(k - 1)) }"
        case 3: return "run { if b { \(statement(k - 1)) } else { \(statement(k - 1)) } }"
        case 4: return random.below(2) == 0 ? "let f = { \(value(0, 3)) }; _ = f()" : "let f = { () -> \(SwlNestedClosures.types[t]) in \(value(t, 3)) }; _ = f()"
        default: return "run { switch x { case 0: \(statement(k - 1)); default: \(statement(k - 1)) } }"
        }
    }
    mutating func program(_ count: Int) -> [UInt8] {
        var out = "func run(_ f: () -> Void) { f() }\nfunc give<R>(_ f: () -> R) -> R { f() }\nfunc pick<R>(_ r: R, _ f: (R) -> R) -> R { f(r) }\n"
        for i in 0..<count { out += "func f\(i)(_ b: Bool, _ x: Int, _ n: Int, _ s: String, _ d: Double, _ u: UInt8, _ o: Int?, _ a: [Int]) { \(statement(2)) }\n" }
        return Array(out.utf8)
    }
}

/// shims/Bridge.swift has the functions of bridge.h, all and no others.
private func swlTestBridge(_ t: Tests) {
    /// The names after which there is a `(`, of the lines that `start` begins.
    func names(_ path: String, _ start: String) -> [String] {
        guard let text = t.readFile(path) else { return [] }
        let mark = Array(start.utf8)
        return text.split(separator: 10).filter { $0.starts(with: mark) }.compactMap { line -> String? in
            guard let end = line.dropFirst(mark.count).indices.first(where: { line[$0] == 0x28 && line[$0 - 1] != 0x5f && line[$0 - 1] != 0x28 }) else { return nil }
            return String(decoding: line[..<end].split(separator: 0x20).last ?? [], as: UTF8.self)
        }.sorted()
    }
    let c = names("bridge.h", "static inline "), ours = names("lib/swallow/shims/Bridge.swift", "@_extern(c) public ")
    t.check(c.count > 50, "bridge.h", "\(c.count) functions")
    t.equal(ours.joined(separator: " "), c.joined(separator: " "), "shims/Bridge.swift and bridge.h")
}

/// Which variable a `self` that isn't written is: the facts only have its name and type.
/// What is expected is from swiftc's `-dump-ast`; `m` is the method's own.
private func swlTestSelves(_ t: Tests, _ stdlib: [SwlSource]) {
    let source = """
        final class D { var on: ((Int) -> Void)?; var k = 3; func m(_ n: Int) {}; init() {}
         func p() { on = { [self] _ in func z() { m(k) }; z(); let q = { m(1) }; q() } }
         func q() { on = { [unowned self] _ in func z() { m(k) }; z(); [1].forEach { m($0) } } }
         func r() { on = { [weak self] _ in guard let self else { return }; func z() { func y() { m(1) }; y() }; z() } }
         func s() { on = { [weak self] _ in guard let self else { return }; let f: () -> Int = { [weak self] in guard let self else { return 1 }; return k }; _ = f() } }
         func t() { on = { [weak self] _ in guard let self else { return }; u(k); lazy var z = k; _ = z; var w: Int { k }; _ = w } }
         func v() { [1].forEach { [weak self] n in m(n); _ = self } }
        }
        func u(_ x: @autoclosure @escaping () -> Int) {}
        """
    let expected = "2:13 m, 2:43 21, 2:45 21, 2:66 21, 3:13 m, 3:51 29, 3:53 29, 3:78 29, 4:13 m, 4:91 47, 5:13 m, 5:146 115, 6:13 m, 6:71 47, 6:88 47, 6:111 47, 7:44 m"
    let bytes = Array(source.utf8), sema = swlSema(stdlib, SwlSource(path: "t.swift", bytes: bytes)), module = sema.modules[2]
    func place(_ offset: Int) -> (line: Int, column: Int) {
        let before = bytes[..<offset]
        return (before.filter { $0 == 10 }.count + 1, offset - (before.lastIndex(of: 10) ?? -1))
    }
    sema.checkAll(module)
    var found: [(at: Int, text: String)] = []
    for d in sema.decls where d.kind == .function && d.module === module && !d.isLocal {
        guard let body = sema.checkBody(of: d), let me = body.selfDecl else { continue }
        var bodies = [body]
        while let b = bodies.popLast() {
            bodies += b.nested
            var stack = b.root < 0 ? [] : [b.root]
            while let id = stack.popLast() {
                let n = b[id]
                stack += b.children(id)
                guard n.kind == .declRef, n.flags.contains(.implicit), n.decl >= 0, sema.decls[Int(n.decl)].name == me.name else { continue }
                let at = place(Int(n.start)), to = place(Int(sema.decls[Int(n.decl)].offset))
                found.append((Int(n.start), "\(at.line):\(at.column) " + (n.decl == me.id ? "m" : "\(to.column)")))
            }
        }
    }
    t.equal(swlErrors(sema), "", "which self: errors")
    t.equal(found.sorted { $0.at < $1.at }.map(\.text).joined(separator: ", "), expected, "which self")
}

/// A goal inside a closure is solved long before what is around it, and what is kept of it
/// must not name type variables of its own.
private func swlTestNestedClosures(_ t: Tests, _ stdlib: [SwlSource]) {
    var facts = 0
    func errors(_ source: [UInt8]) -> [String] {
        let sema = swlSema(stdlib, SwlSource(path: "t.swift", bytes: source))
        sema.checkAll(sema.modules[2])
        sema.expressionFacts(of: sema.modules[2], { _ in facts += 1 })
        return sema.diagnostics.map { sema.front.format($0) }
    }
    for seed in 1...8 {
        var made = SwlNestedClosures(random: TestRandom(seed: UInt64(seed)))
        let source = made.program(60)
        let found = errors(source)
        t.equal(found.count, 0, "closures in closures, seed \(seed)")
        if let first = found.first { print(first) }
    }
    t.check(facts > 10_000, "closures in closures: facts", "\(facts)")
    // The same with a branch that isn't what is wanted, one to three closures deep. If nothing
    // is, such a closure returns nothing and the `if` is a statement (tests/expr/programs.swift).
    let head = "func give<R>(_ f: () -> R) -> R { f() }; func run(_ f: () -> Void) { f() }\n"
    for body in [
        "let f: String = give { if b { \"a\" } else { x } }; _ = f", "run { let f: String = give { switch x { case 1: \"a\"; default: 2 } }; _ = f }",
        "run { run { let f: Int = give { if b { 1 } else { \"a\" } }; _ = f } }", "let c = { () -> [Int] in give { if b { [x] } else { x } } }; _ = c()",
        "run { let f = give { () -> Int in if b { 1 } else { 2.5 } }; _ = f }",
    ] {
        let found = errors(Array((head + "func f(_ b: Bool, _ x: Int) { \(body) }").utf8))
        t.check(!found.isEmpty, "a wrong branch", body)
        t.check(!found.contains { swlHas($0, "internal error") }, "a wrong branch: message", found.first ?? "")
    }
    print("checker: closures in closures: \(facts) facts")
}
private func swlHas(_ text: String, _ part: String) -> Bool {
    let a = Array(text.utf8), b = Array(part.utf8)
    return a.count >= b.count && (0...(a.count - b.count)).contains { a[$0..<($0 + b.count)].elementsEqual(b) }
}

/// Bodies that ask for a lot: each ends, soon, on a stack as Wiffer has it.
private func swlTestHostileBodies(_ t: Tests, _ stdlib: [SwlSource]) {
    func times(_ n: Int, _ separator: String, _ item: (Int) -> String) -> String { (0..<n).map(item).joined(separator: separator) }
    let nested = 60
    let join = "func same<T>(_ a: T, _ b: T) -> T { a }\nfunc put<T>(_ a: T) -> [T] { [a] }\n"
    /// `let a0 = Int(1); let a1 = [a0]; let a2 = [a1]`...
    func deep(_ name: String, _ type: String, _ n: Int, _ next: (String) -> String) -> String {
        "let \(name)0 = \(type)(1); " + times(n, "; ") { "let \(name)\($0 + 1) = " + next("\(name)\($0)") }
    }
    let programs: [(name: String, source: String, isWrong: Bool)] = [
        ("a long sum of literals", "let a = " + times(300, " + ") { "\($0 % 10)" }, false),
        ("a long sum of variables", "func f(_ x: Int) -> Int { " + times(300, " + ") { _ in "x" } + " }", false),
        ("a sum of all kinds of number", "let a: Double = " + times(60, " * ") { $0 % 2 == 0 ? "1.5" : "2" }, false),
        ("shifts and masks", "func f(_ x: [UInt8]) -> UInt64 { " + times(8, " | ") { "UInt64(x[\($0)]) << \(8 * $0)" } + " }", false),
        ("a sum that has no type", "let a: Int = " + times(20, " + ") { $0 == 19 ? "\"a\"" : "1" }, true),
        ("a long chain of strings", "func f(_ s: String) -> String { " + times(100, " + ") { _ in "s + \"a\"" } + " }", false),
        ("many comparisons", "func f(_ x: UInt8) -> Bool { " + times(100, " || ") { "x == \($0) || x >= 0x\($0 % 10) && x <= 0x7F" } + " }", false),
        ("a large array", "let a: [UInt8] = [" + times(5000, ", ") { "\($0 % 256)" } + "]", false),
        ("a large array without a type", "let a = [" + times(2000, ", ") { "\($0)" } + "]", false),
        ("arrays in arrays", "let a = " + String(repeating: "[", count: nested) + "1" + String(repeating: "]", count: nested), false),
        ("a large dictionary", "let a = [" + times(500, ", ") { "\"k\($0)\": \($0)" } + "]", false),
        ("closures in closures", "let a = " + String(repeating: "{ ", count: nested) + "1" + String(repeating: " }", count: nested), false),
        ("parentheses", "let a = " + String(repeating: "(", count: nested) + "1" + String(repeating: ")", count: nested), false),
        ("too many parentheses", "let a = " + String(repeating: "(", count: 200) + "1" + String(repeating: ")", count: 200), true),
        ("calls in calls", "func g<T>(_ a: T) -> T { a }\nlet a = " + String(repeating: "g(", count: nested) + "1" + String(repeating: ")", count: nested), false),
        ("a long chain of calls", "struct S { func s() -> S { self } }\nlet a = S()" + String(repeating: ".s()", count: 200), false),
        ("many conditional values", "func f(_ b: Bool) -> Int { " + String(repeating: "b ? 1 : ", count: 100) + "2 }", false),
        ("a type that doubles", "func f() { let a0 = (1, 2); " + times(40, "; ") { "let a\($0 + 1) = (a\($0), a\($0))" } + "; _ = a40 }", true),
        ("a switch of tuples", "enum E { case a, b, c, d }\nfunc f(_ e: (E, E, E, E, E, E)) -> Int { switch e {\n" + times(64, "\n") { n in "case (" + times(6, ", ") { ["_", ".a", ".b", ".c"][n >> ($0 % 6) & 3] } + "): \(n)" } + "\ndefault: 0 } }", false),
        ("a switch of a thousand cases", "enum E { case " + times(1000, ", ") { "c\($0)" } + " }\nfunc f(_ e: E) -> Int { switch e {\n" + times(1000, "\n") { "case .c\($0): \($0)" } + "\n} }", false),
        ("overloads that all fit", times(40, "\n") { "struct T\($0) {}; func g(_: Int) -> T\($0) { T\($0)() }; func h(_: T\($0)) -> Int { 1 }" } + "\nlet a = h(g(h(g(h(g(1))))))", true),
        ("literals that could be anything", times(12, "\n") { "struct T\($0): ExpressibleByIntegerLiteral { init(integerLiteral: Int) {}; static func + (a: T\($0), b: T\(($0 + 1) % 12)) -> T\(($0 + 5) % 12) { T0() } }" } + "\nlet a: T3 = " + times(14, " + ") { "\($0)" }, true),
        ("a search that swiftc does too", """
            enum K: UInt8 { case x, y; case none }; struct M: OptionSet { let rawValue: Int; static let l = M(rawValue: 1), s = M(rawValue: 2) }
            struct N { var kind: K, decl: Int32, first: Int32 }; struct D { var modifiers: M }
            func f(_ b: N, _ n: [N], _ d: [D]) -> Bool { [b, b.first >= 0 ? n[Int(b.first)] : b].contains { $0.kind == .x && $0.decl >= 0 && !d[Int($0.decl)].modifiers.contains(.l) } }
            """, false),
        ("a mean in a sum", "func f(_ a: Double, _ b: Int, _ v: [Double]) -> Double { v.max()! * 2 + Double(b) / a - v.reduce(0, +) / Double(v.count) + 1 }", false),
        ("a message about two lists", """
            struct Src { var text = "" }; struct Env { var list: [Src] = [] }
            func f(_ a: Env, _ b: Env) -> String {
                "SRC inc \\(a.list.count) fresh \\(b.list.count) " + a.list.map { String($0.text.prefix(20)) }.joined(separator: "|") + " // " + b.list.map { String($0.text.prefix(20)) }.joined(separator: "|")
            }
            """, false),
        ("closures through an own operator", """
            infix operator |>: AdditionPrecedence
            func |> <A, B>(_ x: A, _ f: (A) -> B) -> B { f(x) }
            func f() -> String { "\\([1, 2, 3] |> { $0.map { $0 * 2 } } |> { $0.reduce(0, +) })" }
            """, false),
        ("unknown names", "func f() { " + times(2000, "; ") { "x\($0)()" } + " }", true),
        ("variables that need each other", times(200, "\n") { "let v\($0) = { v\(($0 + 1) % 200) }" }, true),
        ("variables from each other", "func g<T>(_ a: T) -> T { a }\n" + times(1000, "\n") { "let v\($0) = g({ g(v\($0 + 1)) }())" } + "\nlet v1000 = 1\nfunc f() -> Int { v0 }", false),
        ("operators of an unknown type", "extension Nope { static func + (a: Int, b: Int) -> Int { 1 } }\nlet a = 1 + 2", true),
        ("a long key path", "final class K { var n: K { self } }\nlet a = \\K" + String(repeating: ".n", count: 300) + "\nfunc f(_ k: [K]) -> [K] { k.map(\\" + String(repeating: ".n", count: 300) + ") }", false),
        ("a wrong escape between interpolations", "let a = 1\nlet b = \"\\(a) \\q \\(a)\"", true),
        ("bytes put together", "func f(_ t: [UInt8]) -> UInt64 { return " + times(24, " | ") { "UInt64(t[\($0)]) << \($0)" } + " }", false),
        ("many local functions and variables", "func f() -> Int { " + times(3000, "; ") { "func g\($0)() -> Int { v\($0) + v\(($0 * 7) % 3000) }; let v\($0) = \($0)" } + "; return g0() }", false),
        ("closures that need each other", "func f() { let a = { b() }; let b = { a() }; _ = (a, b) }", true),
        // What two types have in common, for types that the solver put together: up to the
        // deepest there are (120), then too deep, and with many parts.
        ("deep types in two bindings", join + "func f() { \(deep("a", "Int", 110) { "[\($0)]" }); \(deep("b", "Int?", 110) { "[\($0)]" }); _ = same(a110, b110) }", false),
        ("deep types of calls in two bindings", join + "func f() { \(deep("a", "Int", 110) { "put(\($0))" }); \(deep("b", "Int?", 110) { "put(\($0))" }); _ = same(a110, b110) }", false),
        ("deep literals in two bindings", join + "func f(_ i: Int, _ o: Int?) { _ = same(" + String(repeating: "[", count: nested) + "i" + String(repeating: "]", count: nested) + ", " + String(repeating: "[", count: nested) + "o" + String(repeating: "]", count: nested) + ") }", false),
        ("deep functions in two bindings", join + "func f() { \(deep("a", "Int", 50) { "{ [\($0)] in \($0) }" }); \(deep("b", "Int?", 50) { "{ [\($0)] in \($0) }" }); _ = same(a50, b50) }", false),
        ("types too deep in two bindings", join + "func f() { \(deep("a", "Int", 125) { "[\($0)]" }); \(deep("b", "Int?", 125) { "[\($0)]" }); _ = same(a125, b125) }", true),
        ("large types in two bindings", join + "func f() { \(deep("a", "Int", 14) { "(\($0), \($0))" }); \(deep("b", "Int?", 14) { "(\($0), \($0))" }); _ = same(a14, b14) }", true),
        ("large types in many bindings", times(60, "\n") { "struct S\($0) { init(_: Int) { } }" } + "\nfunc f() { " + times(60, "; ") { n in deep("a\(n)_", "S\(n)", 14) { "(\($0), \($0))" } } + "; _ = [" + times(60, ", ") { "a\($0)_14" } + "] }", true),
    ]
    var slowest = (0, "")
    for program in programs {
        var errors = "", took = 0, most = 0, work = 0
        let used = swlOnStack(1 << 20) {
            let sema = swlSema(stdlib, SwlSource(path: "t.swift", bytes: Array(program.source.utf8)))
            sema.checkAll(sema.modules[2])
            let start = hostMillis()
            var bodies: [SwlBody] = []
            sema.checkBodies(of: sema.modules[2]) { bodies.append($1) }
            took = hostMillis() - start
            errors = swlErrors(sema)
            most = sema.mostExprWork
            work = sema.exprWork
            for body in bodies { sema.facts(of: body, { _ in }) }
        }
        t.check(used > 0, program.name + ": ran")
        t.check(errors.isEmpty != program.isWrong, program.name, program.isWrong ? "no error" : errors)
        // Those that run into the solver's limit: the work is the same on every machine, how
        // long it takes isn't. The time is only there for what the work doesn't count.
        let isLimited = ["a sum that has no type", "large types in many bindings"].contains { $0 == program.name }
        if isLimited { t.check(work < SwlExprChecker.maxWork + 10_000, program.name + ": work", "\(work)") }
        t.check(took < (isLimited ? 30_000 : 5000), program.name + ": time", "\(took) ms")
        if took > slowest.0 { slowest = (took, program.name) }
        print("checker: \(program.name): \(took) ms, solver work \(most), \(used >> 10) KB of stack")
    }
}

/// What the checker needs of a stack of 1 MB: at most 384 KB (the parser: 544), whatever the front end lets
/// through. Brackets nest up to 96 deep; chains without them are up to 768 long.
private func swlTestBodyStack(_ t: Tests, _ stdlib: [SwlSource]) {
    let before = """
        func g<T>(_ a: T) -> T { a }; func h(_ f: () -> Int) -> Int { f() }; func v(_ f: () -> Void) {}; func th() throws -> Int { 1 }
        final class C { var c: C; var o: C?; var n = 0; init(_ c: C) { self.c = c }; func m() -> C { self }; subscript(i: Int) -> C { self }; func w(_ f: (C) -> C) -> C { self } }
        func body(_ c: C, _ b: Bool, _ x: Int, _ s: String, _ y: Int?, _ z: inout Int) throws { 
        """
    // In brackets, then chains.
    let nests: [(name: String, open: String, middle: String, close: String)] = [
        ("parentheses", "(", "1", ")"), ("parenthesised +", "(x + ", "1", ")"), ("calls", "g(", "1", ")"), ("tuples", "(1, ", "2", ")"), ("subscripts", "c[(", "1", ", 0).1]"),
        ("array literals", "[", "1", "]"), ("dictionary literals", "[1: ", "2", "]"), ("closures", "{ ", "1", " }"), ("closures of two", "{ _ = 1; return ", "1", " }"), ("trailing closures", "h { ", "1", " }"),
        ("closures with a statement", "v { v { }; ", "", " }"), ("methods' closures", "c.w { $0.w { $0 }.w { _ in ", "c", " } }"), ("string interpolation", "\"\\(", "1", ")\""),
        ("if", "if b { ", "", " }"), ("if as a value", "if b { ", "1", " } else { 2 }"), ("while", "while b { ", "", " }"), ("do", "do { ", "", " } catch { }"), ("do that throws", "do { _ = try th(); ", "", " } catch { }"),
        ("switch", "switch x { case 1: ", "break", "; default: break }"), ("switch as a value", "switch x { case 1: ", "1", "; default: 2 }"), ("for", "for _ in 0..<x { ", "", " }"),
        ("functions", "func f() { ", "", " }"), ("structs with functions", "struct A { func f() { ", "", " } }"),
    ]
    let chains: [(name: String, open: String, middle: String, close: String)] = [
        ("x + x", "", "x", " + x"), ("1 + 1", "", "1", " + 1"), ("strings", "", "s", " + \"a\""), ("b && b", "", "b", " && b"), ("y ?? y", "y ?? ", "1", ""), ("? :", "b ? 1 : ", "2", ""),
        ("members", "", "c", ".c"), ("calls of members", "", "c", ".m()"), ("closures of members", "", "c", ".w { $0 }"), ("subscripts of members", "", "c", "[1]"), ("optional members", "", "c", ".o!"), ("optional chains", "", "c.o", "?.o"),
        ("key paths", "", "\\C.c", ".c"), ("try", "try ", "th()", ""), ("as", "", "1", " as Int"), ("else if", "if b { } else ", "{ }", ""), ("comparisons", "", "x == 1", " || x == 1"), ("unary", "-(x) + ", "1", ""), ("assignments", "z = ", "1", ""),
    ]
    var worst = (0, "")
    // As many classes as there can be, the last one first, and what goes up through them.
    let classes = "protocol P { associatedtype A; func a() -> A }\nfinal class Last: C898 { }\n" + (1..<899).reversed().map { "class C\($0): C\($0 - 1) { }" }.joined(separator: "\n") + """

        class C0: P, Equatable { init(_ x: Int) { }; func a() -> Int { 1 }; func m() { }; static func == (a: C0, b: C0) -> Bool { true } }
        func want<T: P>(_ x: T) -> T.A { x.a() }
        func f(_ y: C0, _ z: Any) -> Bool { let x = Last(1); x.m(); let a: C0 = x; let n: Last.A = want(x); return x == x && [x, y].count == n && a == y && z is Last }
        """
    do {
        let sema = swlSema(stdlib, [SwlSource(path: "t.swift", bytes: Array(classes.utf8))]), start = hostMillis()
        let used = swlOnStack(1 << 20) { sema.checkAll(sema.modules[2]); sema.expressionFacts(of: sema.modules[2], { _ in }) }
        t.check(used > 0 && used < 384 << 10, "stack: 900 classes", "\(used >> 10) KB")
        t.check(sema.diagnostics.isEmpty, "stack: 900 classes: no error", swlErrors(sema))
        print("checker: 900 classes: \(used >> 10) KB of stack, \(hostMillis() - start) ms")
        worst = (used, "900 classes")
    }
    for (n, list) in [(12, nests), (30, nests), (45, nests), (94, nests), (20, chains), (250, chains), (700, chains)] {
        let sources = list.enumerated().map { i, nest in
            SwlSource(path: "n\(i).swift", bytes: Array((before + String(repeating: nest.open, count: n) + nest.middle + String(repeating: nest.close, count: n) + "\n}\n").utf8))
        }
        let sema = swlSema(stdlib, sources)
        for (i, nest) in list.enumerated() {
            let module = sema.modules[2 + i], start = hostMillis()
            let used = swlOnStack(1 << 20) { sema.expressionFacts(of: module, { _ in }) }
            let took = hostMillis() - start
            t.check(used > 0 && used < 384 << 10, "stack: \(nest.name) x \(n)", "\(used >> 10) KB")
            t.check(took < 10_000, "time: \(nest.name) x \(n)", "\(took) ms")
            if used > worst.0 { worst = (used, "\(nest.name) x \(n)") }
            if getenv("WIFFER_SWALLOW_STACK") != nil {
                let message = sema.diagnostics.first { sema.front.files[$0.file].path == "n\(i).swift" }?.message ?? ""
                print("checker: \(nest.name) x \(n): \(used >> 10) KB, \(took) ms \(message)")
            }
        }
    }
    // Initial values that need each other, each from as deep as it can be.
    for (name, open, close, n) in [("variables", "", "", 200), ("variables in closures", "{ ", " }()", 40), ("variables in calls", "g(", ")", 90), ("variables in trailing closures", "h { ", " }", 40)] {
        let lines = (0..<200).map { "let v\($0) = " + String(repeating: open, count: open.isEmpty ? 0 : n) + "v\($0 + 1)" + String(repeating: close, count: close.isEmpty ? 0 : n) }
        let source = before + "}\n" + lines.joined(separator: "\n") + "\nlet v200 = 1\n"
        let sema = swlSema(stdlib, [SwlSource(path: "t.swift", bytes: Array(source.utf8))])
        let start = hostMillis()
        let used = swlOnStack(1 << 20) { sema.checkAll(sema.modules[2]); sema.expressionFacts(of: sema.modules[2], { _ in }) }
        t.check(used > 0 && used < 384 << 10, "stack: " + name, "\(used >> 10) KB")
        t.check(sema.diagnostics.isEmpty, "stack: " + name + ": no error", swlErrors(sema))
        if used > worst.0 { worst = (used, name) }
        print("checker: \(name): \(used >> 10) KB of stack, \(hostMillis() - start) ms")
    }
    for (name, open, close) in [("variables in a circle", "", ""), ("variables in calls in a circle", String(repeating: "g(", count: 90), String(repeating: ")", count: 90)), ("variables in closures in a circle", String(repeating: "{ ", count: 40), String(repeating: " }()", count: 40))] {
        let sema = swlSema(stdlib, [SwlSource(path: "t.swift", bytes: Array((before + "}\n" + (0..<200).map { "let v\($0) = " + open + "v\(($0 + 1) % 200)" + close }.joined(separator: "\n")).utf8))])
        let start = hostMillis()
        let used = swlOnStack(1 << 20) { sema.checkAll(sema.modules[2]); sema.expressionFacts(of: sema.modules[2], { _ in }) }
        t.check(used > 0 && used < 384 << 10, "stack: " + name, "\(used >> 10) KB")
        t.check(!sema.diagnostics.isEmpty, "stack: " + name + ": an error", "none")
        if used > worst.0 { worst = (used, name) }
        print("checker: \(name): \(used >> 10) KB of stack, \(hostMillis() - start) ms")
    }
    print("checker: deepest stack use of a body \(worst.0 >> 10) KB (\(worst.1))")
}

/// Mutants of the cases, some modules at a time next to the real stdlib: never a trap,
/// nor a long wait.
///
///   WIFFER_SWALLOW_EXPR_FUZZ=20000 WIFFER_HOSTTEST_MAX_SECS=7200 ./run.sh --hosttest swallow
///
/// runs that many, and keeps those it is at in build/hosttest/swallow-expr-<n>.swift.
private func swlTestExprFuzz(_ t: Tests, _ stdlib: [SwlSource]) {
    func number(_ name: String) -> Int? { getenv(name).flatMap { Int(String(cString: $0)) } }
    let long = number("WIFFER_SWALLOW_EXPR_FUZZ")
    let count = long ?? 300, batch = 25
    var seeds = ["calls", "statements", "existentials", "values", "classes", "keypaths", "members", "casts", "opaque", "names", "programs", "gaps", "everyday", "everyday2", "everyday3", "everyday4", "everyday5", "everyday6", "everyday7", "everyday8", "everyday9", "everyday10", "everyday11", "everyday12", "everyday13", "everyday14", "everyday15", "everyday16", "dependent", "contexts", "imported", "superclasses", "opened", "lowlevel", "generics", "moveonly", "borrowing", "ranking", "everyday17", "everyday18", "everyday19", "everyday20", "everyday21", "everyday22", "everyday23", "everyday24", "everyday25", "everyday26", "errors"].compactMap { hostReadFile(swlExprCases + $0 + ".swift") }
    t.equal(seeds.count, 49, "seeds")
    var random = TestRandom(seed: UInt64(truncatingIfNeeded: number("WIFFER_SWALLOW_SEED") ?? 0x5e8))
    // One in four starts from closures in closures.
    for i in 0..<4 {
        var made = SwlNestedClosures(random: TestRandom(seed: random.next() &+ UInt64(i)))
        seeds.append(made.program(12))
    }
    var slowest = 0, errors = 0, facts = 0
    swlOnStack(1 << 20) {
        for first in stride(from: 0, to: count, by: batch) {
            let mutants = (0..<batch).map { i -> SwlSource in
                var m = seeds[random.below(seeds.count)]
                for _ in 0..<(1 + random.below(4)) { swlMutate(&m, seeds, &random) }
                if long != nil { _ = hostWriteFile("build/hosttest/swallow-expr-\(i).swift", m) }
                return SwlSource(path: "m\(first + i).swift", bytes: m)
            }
            let sema = swlSema(stdlib, mutants)
            for module in sema.modules.dropFirst(2) {
                let start = hostMillis()
                sema.checkAll(module)
                sema.expressionFacts(of: module, { _ in facts += 1 })
                let time = hostMillis() - start
                if time > 10000 { t.check(false, sema.types.text(module.name), "took \(time) ms") }
                slowest = max(slowest, time)
            }
            for d in sema.diagnostics {
                let text = sema.front.format(d)
                if swlHas(d.message, "internal error") { t.check(false, "mutant", text) }
                if d.range.start < 0 || d.range.end < d.range.start || d.range.end > sema.front.files[d.file].source.count { t.check(false, "mutant", "range of \(sema.front.format(d))") }
            }
            errors += sema.diagnostics.count
        }
    }
    t.check(errors > count, "mutants with errors")
    print("checker: \(count) mutants of bodies, \(facts) facts, \(errors) errors, slowest \(slowest) ms")
}
