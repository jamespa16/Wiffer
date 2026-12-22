// The expression and statement checker (swl_expr*.swift, swl_stmt*.swift). What the
// bodies in tests/expr should be comes from swiftc: `compare.sh fixtures` writes the
// *.facts, and refuses while there is a difference from the pinned toolchain.

private let swlExprCases = "lib/swallow/tests/expr/"

func swlExprTests(_ t: Tests) {
    let stdlib = swlTreeFiles().filter { $0.hasPrefix("vendor/swift-stdlib/") }.compactMap { path in t.readFile(path).map { SwlSource(path: path, bytes: $0) } }
    t.section("checker: bodies")
    for name in ["calls", "statements"] { swlTestBodies(t, stdlib, name) }
    t.section("checker: errors in bodies")
    swlTestErrors(t, stdlib, swlExprCases + "errors.swift") { $0.expressionFacts(of: $0.modules[2], { _ in }) }
    t.section("checker: hostile bodies")
    swlTestHostileBodies(t, stdlib)
    t.section("checker: fuzz of bodies")
    swlTestExprFuzz(t, stdlib)
}

/// A file of small functions, node by node.
private func swlTestBodies(_ t: Tests, _ stdlib: [SwlSource], _ name: String) {
    let path = swlExprCases + name + ".swift"
    let sema = swlSema(stdlib, SwlSource(path: path, bytes: t.readFile(path) ?? []))
    sema.checkAll(sema.modules[2])
    let start = hostMillis()
    var got: [String] = []
    sema.expressionFacts(of: sema.modules[2], { got.append(String($0.dropFirst(path.count + 1))) })
    let took = hostMillis() - start
    t.equal(swlErrors(sema), "", name + ": no errors")
    got.sort(by: swlLess)
    let want = String(decoding: t.readFile(swlExprCases + name + ".facts") ?? [], as: UTF8.self).split(separator: "\n").map { String($0) }
    t.check(want.count > 500, name + ": fixture read")
    t.equal(got.count, want.count, name + ": facts")
    for (a, b) in zip(got, want) where a != b { t.equal(a, b, name); break }
    print("checker: \(name): \(got.count) facts, \(took) ms, solver work \(sema.exprWork), at most \(sema.mostExprWork)")
}

/// Bodies that ask for a lot: each ends, soon, on a stack as Wiffer has it.
private func swlTestHostileBodies(_ t: Tests, _ stdlib: [SwlSource]) {
    func times(_ n: Int, _ separator: String, _ item: (Int) -> String) -> String { (0..<n).map(item).joined(separator: separator) }
    let nested = 60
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
        ("parentheses", "let a = " + String(repeating: "(", count: 200) + "1" + String(repeating: ")", count: 200), false),
        ("calls in calls", "func g<T>(_ a: T) -> T { a }\nlet a = " + String(repeating: "g(", count: nested) + "1" + String(repeating: ")", count: nested), false),
        ("a long chain of calls", "struct S { func s() -> S { self } }\nlet a = S()" + String(repeating: ".s()", count: 200), false),
        ("many conditional values", "func f(_ b: Bool) -> Int { " + String(repeating: "b ? 1 : ", count: 100) + "2 }", false),
        ("a type that doubles", "func f() { let a0 = (1, 2); " + times(40, "; ") { "let a\($0 + 1) = (a\($0), a\($0))" } + "; _ = a40 }", true),
        ("a switch of tuples", "enum E { case a, b, c, d }\nfunc f(_ e: (E, E, E, E, E, E)) -> Int { switch e {\n" + times(64, "\n") { n in "case (" + times(6, ", ") { ["_", ".a", ".b", ".c"][n >> ($0 % 6) & 3] } + "): \(n)" } + "\ndefault: 0 } }", false),
        ("a switch of a thousand cases", "enum E { case " + times(1000, ", ") { "c\($0)" } + " }\nfunc f(_ e: E) -> Int { switch e {\n" + times(1000, "\n") { "case .c\($0): \($0)" } + "\n} }", false),
        ("overloads that all fit", times(40, "\n") { "struct T\($0) {}; func g(_: Int) -> T\($0) { T\($0)() }; func h(_: T\($0)) -> Int { 1 }" } + "\nlet a = h(g(h(g(h(g(1))))))", true),
        ("literals that could be anything", times(12, "\n") { "struct T\($0): ExpressibleByIntegerLiteral { init(integerLiteral: Int) {}; static func + (a: T\($0), b: T\(($0 + 1) % 12)) -> T\(($0 + 5) % 12) { T0() } }" } + "\nlet a: T3 = " + times(14, " + ") { "\($0)" }, true),
        ("unknown names", "func f() { " + times(2000, "; ") { "x\($0)()" } + " }", true),
        ("variables that need each other", times(200, "\n") { "let v\($0) = { v\(($0 + 1) % 200) }" }, true),
        ("operators of an unknown type", "extension Nope { static func + (a: Int, b: Int) -> Int { 1 } }\nlet a = 1 + 2", true),
        ("closures that need each other", "func f() { let a = { b() }; let b = { a() }; _ = (a, b) }", true),
    ]
    var slowest = (0, "")
    for program in programs {
        var errors = "", took = 0, most = 0
        let used = swlOnStack(1 << 20) {
            let sema = swlSema(stdlib, SwlSource(path: "t.swift", bytes: Array(program.source.utf8)))
            sema.checkAll(sema.modules[2])
            let start = hostMillis()
            sema.expressionFacts(of: sema.modules[2], { _ in })
            errors = swlErrors(sema)
            took = hostMillis() - start
            most = sema.mostExprWork
        }
        t.check(used > 0, program.name + ": ran")
        t.check(errors.isEmpty != program.isWrong, program.name, program.isWrong ? "no error" : errors)
        t.check(took < 5000, program.name + ": time", "\(took) ms")
        if took > slowest.0 { slowest = (took, program.name) }
        print("checker: \(program.name): \(took) ms, solver work \(most), \(used >> 10) KB of stack")
    }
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
    let seeds = ["calls", "statements", "errors"].compactMap { hostReadFile(swlExprCases + $0 + ".swift") }
    t.equal(seeds.count, 3, "seeds")
    var random = TestRandom(seed: UInt64(truncatingIfNeeded: number("WIFFER_SWALLOW_SEED") ?? 0x5e8))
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
                _ = sema.front.format(d)
                if d.range.start < 0 || d.range.end < d.range.start || d.range.end > sema.front.files[d.file].source.count { t.check(false, "mutant", "range of \(sema.front.format(d))") }
            }
            errors += sema.diagnostics.count
        }
    }
    t.check(errors > count, "mutants with errors")
    print("checker: \(count) mutants of bodies, \(facts) facts, \(errors) errors, slowest \(slowest) ms")
}
