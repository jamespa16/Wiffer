// The declaration checker (swl_sema*.swift). What it should find comes from swiftc:
// tests/sema/*.facts and stdlib.digest are written by tools/swallow/oracle/oracle.py
// `fixture`, which refuses while there is a difference from the pinned toolchain.

let swlSemaCases = "lib/swallow/tests/sema/"

func swlSemaTests(_ t: Tests) {
    t.section("checker: the stdlib")
    let stdlib = swlTreeFiles().filter { $0.hasPrefix("vendor/swift-stdlib/") }.compactMap { path in t.readFile(path).map { SwlSource(path: path, bytes: $0) } }
    swlTestStdlibFacts(t, stdlib)
    t.section("checker: facts")
    for name in ["signatures", "conformances", "members", "lookup", "inference", "classes"] { swlTestFacts(t, stdlib, name) }
    t.section("checker: errors")
    swlTestErrors(t, stdlib)
    t.section("checker: rules for declarations")
    swlTestRules(t, stdlib)
    t.section("checker: hostile code")
    swlTestHostile(t)
    t.section("checker: fuzz")
    swlTestSemaFuzz(t)
}

/// A program with the real standard library, as it is compiled for Wiffer.
func swlSema(_ stdlib: [SwlSource], _ main: SwlSource?) -> SwlSema { swlSema(stdlib, main.map { [$0] } ?? []) }
/// The first is module `main`; others are named after their files.
func swlSema(_ stdlib: [SwlSource], _ programs: [SwlSource], together: [SwlSource] = []) -> SwlSema {
    var configuration = SwlBuildConfiguration()
    configuration.conditions.formUnion(["SWIFT_USE_EMBEDDED_SWIFT_PLATFORM", "SWIFT_STDLIB_HAS_STDIN"])
    let front = SwlFrontEnd(configuration: configuration)
    let shims = "lib/swallow/shims/SwiftShims.swift"
    _ = front.addModule("SwiftShims", [SwlSource(path: shims, bytes: hostReadFile(shims) ?? [])])
    _ = front.addModule("Swift", stdlib)
    for (i, p) in programs.enumerated() { _ = front.addModule(i == 0 ? "main" : String(p.path.prefix { $0 != "." }), [p]) }
    if !together.isEmpty { _ = front.addModule("together", together) }
    return SwlSema(front)
}

func swlErrors(_ sema: SwlSema) -> String {
    (sema.front.diagnostics + sema.diagnostics).prefix(20).map { sema.front.format($0) }.joined(separator: "\n")
}

/// Every declaration of the vendored stdlib: a count and a hash of its facts, by file.
private func swlTestStdlibFacts(_ t: Tests, _ stdlib: [SwlSource]) {
    let start = hostMillis()
    let sema = swlSema(stdlib, nil)
    let parsed = hostMillis()
    sema.checkAll(sema.modules[1])
    let checked = hostMillis()
    t.equal(swlErrors(sema), "", "no errors")
    t.equal(sema.needsExpressionChecker.count, 0, "variables whose type could not be found")
    var files: [String: (count: Int, sum: UInt64)] = [:]
    var facts = 0
    sema.facts(of: sema.modules[1]) { line in
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in line.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        let path = String(line.prefix { $0 != ":" })
        let old = files[path] ?? (0, 0)
        files[path] = (old.count + 1, old.sum &+ hash)
        facts += 1
    }
    var expected = 0
    for line in String(decoding: t.readFile(swlSemaCases + "stdlib.digest") ?? [], as: UTF8.self).split(separator: "\n") {
        let parts = line.split(separator: " ")
        guard parts.count == 3 else { continue }
        expected += 1
        let path = String(parts[0]), found = files[path] ?? (0, 0)
        let digits = String(found.sum, radix: 16)
        t.equal("\(found.count) " + String(repeating: "0", count: 16 - digits.count) + digits, "\(parts[1]) \(parts[2])", path)
    }
    t.equal(files.count, expected, "files with facts")
    print("checker: stdlib, \(facts) facts, \(sema.decls.count) declarations, \(sema.types.count) types; parse \(parsed - start) ms, check \(checked - parsed) ms, requests \(sema.deepestRequest) deep")
}

/// A file of small cases, fact by fact.
private func swlTestFacts(_ t: Tests, _ stdlib: [SwlSource], _ name: String) {
    let path = swlSemaCases + name + ".swift"
    let sema = swlSema(stdlib, SwlSource(path: path, bytes: t.readFile(path) ?? []))
    sema.checkAll(sema.modules[2])
    t.equal(swlErrors(sema), "", name + ": no errors")
    var got: [String] = []
    sema.facts(of: sema.modules[2]) { got.append(String($0.dropFirst(path.count + 1))) }
    let want = String(decoding: t.readFile(swlSemaCases + name + ".facts") ?? [], as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: true).map { String($0) }
    t.check(want.count > 200, name + ": fixture read")
    t.equal(got.count, want.count, name + ": facts")
    for (a, b) in zip(got, want) where a != b { t.equal(a, b, name); break }
}

/// decl/ has declarations that swiftc refuses, each on a line of its own, and valid ones close to
/// the same rules. `// ? message` is swiftc's where we have none yet: those lines are only counted.
private func swlTestRules(_ t: Tests, _ stdlib: [SwlSource]) {
    let wrong = ["access", "unavailabletypes", "composed", "conversions", "rethrows", "classes", "mutability", "existentials", "conforming", "types", "captures", "attributes", "values", "selfs", "functions", "immutable", "redeclarations", "witnesses", "mixed", "names", "copies", "uses", "suppressed", "statements", "calls", "generics", "foreign", "declarations", "initialisers", "storage", "expressions", "clauses", "places", "thrown", "modifiers", "accessors", "overrides", "parameters", "operators", "subclasses", "requirements", "catches", "misuses", "selfassign", "inference", "endless", "slips", "mistakes", "confusions", "scopes", "imports",
                 "bindings", "callables", "cases", "chores", "compounds", "concrete", "concrete2", "consumes", "contextuals", "defaulting", "deinits", "delegations",
                 "discards", "erasures", "escapes", "expressionjumps", "foreignopaques", "generics2", "hidden", "hiding", "holders", "ignored", "immutables",
                 "impliedjumps", "inheriting", "inheriting2", "inheriting3", "initowners", "inlined", "instances", "jumps", "labels", "leftovers", "leftovers2",
                 "localattributes", "minimals", "misplaced", "mixtures", "moveonly2", "moves", "nested", "noncopyable", "noncopyables", "oddities", "opaqueclasses",
                 "opaques", "overlays", "ownership", "placeholderneeds", "placeholders", "recursive", "reoverride", "repeats", "rethrowing", "selves", "slots",
                 "somewhere", "throwers", "throwing2", "trailing", "unavailables", "unbounds", "underscores", "upstream", "valuejumps", "voids", "usable", "usable2", "usable3", "everydaymistakes3",
                 "sections", "weaklocals", "everydaymistakes", "everydaymistakes2"]
    let valid = ["valid_rules", "valid_access", "valid_overrides", "valid_types", "valid_rethrows", "valid_names", "valid_metatypes", "valid_existentials", "valid_copies", "valid_params", "valid_members", "valid_initialisers", "valid_weak", "valid_oddities"]
    let sources = (wrong + valid).map { SwlSource(path: $0 + ".swift", bytes: t.readFile("lib/swallow/tests/decl/" + $0 + ".swift") ?? []) }
    // Only `main.swift` has statements, where there are more files than one.
    let together = [SwlSource(path: "main.swift", bytes: Array("let a = f(1)\n_ = a\n".utf8)),
                    SwlSource(path: "other.swift", bytes: Array("func f(_ x: Int) -> Int { x }\n_ = f(1)\nif f(2) == 2 {}\n".utf8))]
    let sema = swlSema(stdlib, sources, together: together)
    for module in sema.modules[2...] {
        sema.checkAll(module)
        sema.expressionFacts(of: module, { _ in })
    }
    let files = sema.front.modules.last!.files.map(\.index)
    t.equal((sema.front.diagnostics + sema.diagnostics).filter { files.contains($0.file) }.map { String(sema.front.format($0).prefix { $0 != "\n" }) }.sorted().joined(separator: "\n"),
            "other.swift:2:1: error: expressions are not allowed at the top level\nother.swift:3:1: error: statements are not allowed at the top level", "statements in another file")
    var marked = 0, open = 0
    for (n, source) in sources.enumerated() {
        let file = sema.front.modules[n + 2].files[0]
        var got: [Int: [String]] = [:]
        for d in sema.front.diagnostics + sema.diagnostics where d.file == file.index { got[file.location(d.range.start).line, default: []].append(d.message) }
        t.check(source.bytes.count > 100, source.path)
        for (i, line) in source.bytes.split(separator: 10, omittingEmptySubsequences: false).enumerated() {
            let text = String(decoding: line, as: UTF8.self)
            let want = swlMark(text, "// ! ") ?? ""
            if !want.isEmpty { marked += 1 }
            if swlMark(text, "// ? ") != nil { open += 1 }
            t.equal((got[i + 1] ?? []).sorted().joined(separator: " | "), want, "\(source.path) line \(i + 1)")
        }
    }
    t.check(marked > 350, "declarations with messages")
    print("checker: \(marked) wrong declarations have messages, \(open) that swiftc refuses have none")
}
/// Whether a line's `// ! message | message` names this one.
func swlIsMarked(_ line: String, _ message: String) -> Bool {
    let all = Array((" | " + (swlMark(line, "// ! ") ?? "") + " | ").utf8), one = Array((" | " + message + " | ").utf8)
    return all.indices.contains { all[$0...].starts(with: one) }
}
private func swlMark(_ line: String, _ mark: String) -> String? {
    let line = Array(line.utf8), mark = Array(mark.utf8)
    return line.indices.first { line[$0...].starts(with: mark) }.map { String(decoding: line[($0 + mark.count)...], as: UTF8.self) }
}

/// errors.swift has the messages for each line in a comment at its end.
func swlTestErrors(_ t: Tests, _ stdlib: [SwlSource], _ path: String = swlSemaCases + "errors.swift", check: (SwlSema) -> Void = { _ in }) {
    let bytes = t.readFile(path) ?? []
    let sema = swlSema(stdlib, SwlSource(path: path, bytes: bytes))
    sema.checkAll(sema.modules[2])
    check(sema)
    let file = sema.front.modules[2].files[0]
    var got: [Int: [String]] = [:]
    for d in sema.front.diagnostics + sema.diagnostics { got[file.location(d.range.start).line, default: []].append(d.message) }
    for (i, line) in bytes.split(separator: 10, omittingEmptySubsequences: false).enumerated() where i > 2 {
        let mark = Array("// ! ".utf8)
        var want = ""
        if let at = line.indices.first(where: { line[$0...].starts(with: mark) }) { want = String(decoding: line[(at + mark.count)...], as: UTF8.self) }
        t.equal((got[i + 1] ?? []).sorted().joined(separator: " | "), want, "line \(i + 1)")
    }
    t.check(sema.diagnostics.count > 50, "messages")
}

private func swlMini() -> SwlSource { SwlSource(path: "mini.swift", bytes: hostReadFile(swlSemaCases + "mini.swift.txt") ?? []) }

private func swlMiniSema(_ source: [UInt8], stdlib: SwlSource) -> SwlSema {
    let front = SwlFrontEnd()
    _ = front.addModule("Swift", [stdlib])
    _ = front.addModule("main", [SwlSource(path: "t.swift", bytes: source)])
    let sema = SwlSema(front)
    for module in sema.modules { sema.checkAll(module) }
    return sema
}

/// Programs that ask for a lot: each ends, soon, on a stack as Wiffer has it.
private func swlTestHostile(_ t: Tests) {
    let mini = swlMini()
    func lines(_ n: Int, _ line: (Int) -> String) -> String { (0..<n).map(line).joined(separator: "\n") }
    let programs: [(name: String, source: String, isWrong: Bool)] = [
        ("nothing", "", false),
        ("a long chain of aliases", lines(3000) { "typealias A\($0) = A\($0 + 1)" } + "\ntypealias A3000 = Int", true),
        ("a long ring of aliases", lines(3000) { "typealias A\($0) = A\(($0 + 1) % 3000)" }, true),
        // With the last one first each class is asked for before those above it are known.
        ("a long chain of classes", "class C0 {}\n" + lines(899) { "class C\($0 + 1): C\($0) {}" }, false),
        ("a long chain of classes, the last one first", lines(899) { "class C\(899 - $0): C\(898 - $0) {}" } + "\nclass C0: P { init(_: Int) {} }\nprotocol P {}\nextension C0 { typealias A = Int }\nfunc f(_ a: C899.A) -> Int { a }", false),
        ("the same, too long", lines(20_000) { "class C\(20_000 - $0): C\(19_999 - $0) {}" } + "\nclass C0 {}", true),
        ("generic classes, too many", lines(3000) { "class C\(3000 - $0)<T>: C\(2999 - $0)<T> { override init(_: T) {} }" } + "\nclass C0<T> { init(_: T) {} }", true),
        ("a long ring of classes", lines(20_000) { "class C\($0): C\(($0 + 1) % 20_000) {}" }, true),
        ("a long chain of protocols", "protocol P0 {}\n" + lines(200) { "protocol P\($0 + 1): P\($0) {}" }, true),
        ("a long chain of protocols, the last one first", lines(3000) { "protocol P\(3000 - $0): P\(2999 - $0) {}" } + "\nprotocol P0 {}\nstruct S: P3000 {}", true),
        ("the same by where clauses", lines(1000) { "protocol P\(1000 - $0) where Self: P\(999 - $0) {}" } + "\nprotocol P0 {}", true),
        ("protocols of each other's associated types", lines(2000) { "protocol P\(2000 - $0) { associatedtype A: P\(1999 - $0) }" } + "\nprotocol P0 {}\nfunc f<T: P2000>(_ t: T) {}", false),
        ("a type with many protocols", lines(2000) { "protocol P\($0) {}" } + "\nstruct S: " + (0..<2000).map { "P\($0)" }.joined(separator: ", ") + " {}", false),
        ("300 protocols", "protocol P0 { func f() }\n" + lines(300) { "protocol P\($0 + 1): P\($0) {}" } + "\nstruct S: P300 { func f() {} }\nfunc g<T: P300>(_ t: T) {}", true),
        ("300 protocols, the last one first", "func g<T: P300>(_ t: T) {}\n" + lines(300) { "protocol P\(300 - $0): P\(299 - $0) {}" } + "\nprotocol P0 { func f() }", true),
        ("protocols with associated types of each other", "protocol P0 { associatedtype A }\n" + lines(12) { "protocol P\($0 + 1): P\($0) { associatedtype B\($0): P\($0); associatedtype C\($0): P\($0) }" } + "\nfunc f<T: P12>(_ x: T, _ y: T.B11) {}", false),
        ("the same, too many", "protocol P0 { associatedtype A }\n" + lines(60) { "protocol P\($0 + 1): P\($0) { associatedtype B\($0): P\($0); associatedtype C\($0): P\($0) }" } + "\nfunc f<T: P60>(_ x: T, _ y: T.B59) {}", true),
        ("a chain of nested values", "struct S0 {}\n" + lines(2000) { "struct S\($0 + 1) { var a: S\($0) }" }, false),
        ("variables from each other", lines(2000) { "let v\($0) = v\($0 + 1)" } + "\nlet v2000 = 1", false),
        ("static variables from each other", "struct S {\n" + lines(1000) { "static let v\($0) = S.v\($0 + 1) + 1; static let w\($0) = w\($0 + 1)" } + "\nstatic let v1000 = 1, w1000 = v0 }", false),
        ("variables in many circles", lines(3000) { "let v\($0) = (v\(($0 + 1) % 3000), v\(($0 * 7 + 3) % 3000))" }, true),
        ("variables in a circle", lines(500) { "let v\($0) = v\(($0 + 1) % 500)" }, true),
        ("deep generic arguments", "func f(_ a: " + String(repeating: "Array<", count: 100) + "Int" + String(repeating: ">", count: 100) + ") {}", false),
        // Over `SwlTypes.maxSize` an error, although swiftc's own types have no such limit.
        ("a type that doubles", lines(40) { "typealias D\($0 + 1) = (D\($0), D\($0))" } + "\ntypealias D0 = Int", true),
        ("a type that doubles 14 times", lines(14) { "typealias D\($0 + 1) = (D\($0), D\($0))" } + "\ntypealias D0 = Int", false),
        ("a generic type that grows", "struct G<T> { var next: [G<G<T>>] }\nprotocol P { associatedtype A: P }\nstruct H<T>: P { typealias A = H<H<T>> }", false),
        ("a conformance that needs itself", "protocol P {}\nstruct B<T> {}\nextension B: P where T: P, B<B<T>>: P {}\nstruct U<T: P> {}\nvar a: U<B<Int>>", true),
        ("protocols that need each other", lines(60) { "protocol Q\($0) { associatedtype A: Q\(($0 + 1) % 60); associatedtype B: Q\(($0 + 7) % 60) where B.A == A }" }, true),
        ("rules without an end", "protocol W { associatedtype A: W; associatedtype B: W where A.B.A == B.A.B, B.B.A == A.A.B.B }\nfunc f<T: W>(_: T) where T.A.A.A == T.B.B {}", true),
        ("many parameters", "func f<" + (0..<100).map { "T\($0): Sequence" }.joined(separator: ", ") + ">(" + (0..<100).map { "_: T\($0)" }.joined(separator: ", ") + ") {}", false),
        ("many overloads", "protocol O { associatedtype A; associatedtype B; func f(_: A) -> B; func g(_: B) -> A }\nstruct S: O {\n" + lines(60) { "struct T\($0) {}; func f(_: T\($0)) -> T\($0) { }; func g(_: T\($0)) -> T\(($0 + 1) % 60) { }" } + "\n}", true),
    ]
    var slowest = (0, "")
    for program in programs {
        var errors = "", took = 0
        let used = swlOnStack(1 << 20) {
            let start = hostMillis()
            let sema = swlMiniSema(Array(program.source.utf8), stdlib: mini)
            errors = swlErrors(sema)
            took = hostMillis() - start
        }
        t.check(used > 0, program.name + ": ran")
        t.check(errors.isEmpty != program.isWrong, program.name, program.isWrong ? "no error" : errors)
        t.check(took < 5000, program.name + ": time", "\(took) ms")
        if took > slowest.0 { slowest = (took, program.name) }
        print("checker: \(program.name): \(took) ms, \(used >> 10) KB of stack")
    }
}

/// Mutants of the cases and of the small stdlib: never a trap, nor a long wait.
///
///   WIFFER_SWALLOW_SEMA_FUZZ=20000 WIFFER_HOSTTEST_MAX_SECS=7200 ./run.sh --hosttest swallow
///
/// runs that many, and keeps the one it is at in build/hosttest/swallow-sema.swift.
private func swlTestSemaFuzz(_ t: Tests) {
    func number(_ name: String) -> Int? { getenv(name).flatMap { Int(String(cString: $0)) } }
    let long = number("WIFFER_SWALLOW_SEMA_FUZZ")
    let count = long ?? 400
    let mini = swlMini()
    let seeds = ["signatures", "conformances", "members", "lookup", "errors"].compactMap { hostReadFile(swlSemaCases + $0 + ".swift") }
    t.equal(seeds.count, 5, "seeds")
    var random = TestRandom(seed: UInt64(truncatingIfNeeded: number("WIFFER_SWALLOW_SEED") ?? 0x5e3a))
    var slowest = 0, withErrors = 0, errors = 0, deepest = 0
    swlOnStack(1 << 20) {
        for i in 0..<count {
            let inStdlib = i % 5 == 4
            var m = inStdlib ? mini.bytes : seeds[random.below(seeds.count)]
            for _ in 0..<(1 + random.below(4)) { swlMutate(&m, seeds, &random) }
            if long != nil { _ = hostWriteFile("build/hosttest/swallow-sema.swift", m) }
            let start = hostMillis()
            let sema = inStdlib ? swlMiniSema(seeds[i / 5 % seeds.count], stdlib: SwlSource(path: "mini.swift", bytes: m)) : swlMiniSema(m, stdlib: mini)
            for module in sema.modules { sema.facts(of: module) { _ in } }
            for d in sema.diagnostics {
                _ = sema.front.format(d)
                if d.range.start < 0 || d.range.end < d.range.start || d.range.end > sema.front.files[d.file].source.count { t.check(false, "mutant \(i)", "range of \(d.message)") }
            }
            let time = hostMillis() - start
            if time > 5000 { t.check(false, "mutant \(i)", "took \(time) ms") }
            slowest = max(slowest, time)
            deepest = max(deepest, sema.deepestRequest)
            errors += sema.diagnostics.count
            if !sema.diagnostics.isEmpty { withErrors += 1 }
        }
    }
    t.check(withErrors > count / 4, "mutants with errors")
    print("checker: \(count) mutants, \(withErrors) with \(errors) errors, slowest \(slowest) ms, requests \(deepest) deep")
}
