// How deep the front end can go: what a level of nesting costs in stack, for the
// table in swl_frontend_limits.swift, and that no input gets past the limits.
//
//   WIFFER_SWALLOW_STACK=1 ./run.sh --hosttest swallow    # print the table

/// Ways to nest code, or to make a deep tree without nesting. `make(n)` is a file
/// with n levels.
private struct SwlNest {
    let name: String
    let open: String
    let middle: String
    let close: String
    var before = ""
    /// As many levels as must be within the limits.
    var fits = 10
    func make(_ n: Int) -> [UInt8] {
        var out = Array(before.utf8)
        for _ in 0..<n { out += open.utf8 }
        out += middle.utf8
        for _ in 0..<n { out += close.utf8 }
        out.append(10)
        return out
    }
}

private func swlNests() -> [SwlNest] {
    [
        SwlNest(name: "parentheses", open: "(", middle: "1", close: ")", before: "x = "),
        SwlNest(name: "parenthesised +", open: "(1 + ", middle: "1", close: ")", before: "x = "),
        SwlNest(name: "calls", open: "f(", middle: "1", close: ")"),
        SwlNest(name: "labelled calls", open: "f(a: 1, b: ", middle: "1", close: ")"),
        SwlNest(name: "subscripts", open: "a[", middle: "1", close: "]"),
        SwlNest(name: "array literals", open: "[", middle: "1", close: "]", before: "x = "),
        SwlNest(name: "dictionary literals", open: "[1: ", middle: "1", close: "]", before: "x = "),
        SwlNest(name: "closures", open: "{ ", middle: "1", close: " }", before: "x = "),
        SwlNest(name: "trailing closures", open: "f { ", middle: "1", close: " }"),
        SwlNest(name: "string interpolation", open: "\"\\(", middle: "1", close: ")\"", before: "x = "),
        SwlNest(name: "macros", open: "#m(", middle: "1", close: ")"),
        SwlNest(name: "structs", open: "struct A { ", middle: "", close: " }"),
        SwlNest(name: "extensions with functions", open: "extension A { func f() { struct B { ", middle: "", close: " } } }"),
        SwlNest(name: "functions", open: "func f() { ", middle: "", close: " }"),
        SwlNest(name: "accessors", open: "var a: Int { get { ", middle: "", close: " } }"),
        SwlNest(name: "if", open: "if a { ", middle: "", close: " }"),
        SwlNest(name: "if as a value", open: "if a { ", middle: "1", close: " } else { 2 }", before: "x = "),
        SwlNest(name: "else if", open: "if a { } else ", middle: "{ }", close: ""),
        SwlNest(name: "while", open: "while a { ", middle: "", close: " }"),
        SwlNest(name: "do", open: "do { ", middle: "", close: " } catch { }"),
        SwlNest(name: "switch", open: "switch a { case 1: ", middle: "b", close: " }"),
        SwlNest(name: "switch as a value", open: "switch a { case 1: ", middle: "b", close: " }", before: "x = "),
        SwlNest(name: "tuple types", open: "(", middle: "Int", close: ")", before: "var x: "),
        SwlNest(name: "array types", open: "[", middle: "Int", close: "]", before: "var x: "),
        SwlNest(name: "generic types", open: "A<", middle: "Int", close: ">", before: "var x: "),
        SwlNest(name: "function types", open: "(Int) -> ", middle: "Int", close: "", before: "var x: "),
        SwlNest(name: "function type parameters", open: "(", middle: "Int", close: ") -> Int", before: "var x: "),
        SwlNest(name: "optional types", open: "", middle: "Int", close: "?", before: "var x: "),
        SwlNest(name: "member types", open: "A.", middle: "A", close: "", before: "var x: "),
        SwlNest(name: "attributes", open: "@a(", middle: "1", close: ")"),
        SwlNest(name: "attributed types", open: "@a(b: ", middle: "1", close: ") Int", before: "var x: "),
        SwlNest(name: "tuple patterns", open: "(", middle: "a", close: ")", before: "let "),
        SwlNest(name: "case patterns", open: "(let a, ", middle: "b", close: ")", before: "if case "),
        SwlNest(name: "binding patterns", open: "let ", middle: "a", close: " = b { }", before: "if case "),
        SwlNest(name: "enum patterns", open: ".a(", middle: "b", close: ")", before: "if case "),
        SwlNest(name: "try", open: "try ", middle: "a", close: ""),
        SwlNest(name: "await", open: "await ", middle: "a", close: ""),
        SwlNest(name: "a.b.c", open: "a.", middle: "a", close: ""),
        SwlNest(name: "a().b().c()", open: "a", middle: "a", close: "().b"),
        SwlNest(name: "a{}{}{}", open: "", middle: "a", close: "{}()"),
        SwlNest(name: "a?!?!", open: "", middle: "a", close: "?!"),
        SwlNest(name: "a + b + c", open: "a + ", middle: "a", close: "", before: "x = "),
        SwlNest(name: "a ?? b ?? c", open: "a ?? ", middle: "a", close: "", before: "x = "),
        SwlNest(name: "a + b * c, alternating", open: "a + b * ", middle: "a", close: "", before: "x = "),
        SwlNest(name: "unknown operators", open: "a +-+ ", middle: "a", close: "", before: "x = "),
        SwlNest(name: "a = b = c", open: "a = ", middle: "a", close: ""),
        SwlNest(name: "a as B as C", open: "", middle: "a", close: " as B"),
        SwlNest(name: "a ? b : c ? d : e", open: "a ? b : ", middle: "a", close: ""),
        SwlNest(name: "a ? b ? c : d : e", open: "a ? ", middle: "a", close: " : b"),
        SwlNest(name: "#if", open: "#if true\n", middle: "a\n", close: "#endif\n"),
        SwlNest(name: "#if in structs", open: "struct A {\n#if true\n", middle: "", close: "#endif\n}\n"),
        SwlNest(name: "#if in postfix", open: "\n#if true\n.b", middle: "", close: "\n#endif", before: "a"),
        SwlNest(name: "#if after #if in postfix", open: "\n#if true\n.b.c\n#endif", middle: "", close: "", before: "a"),
        SwlNest(name: "#if conditions, !(", open: "!(", middle: "a", close: ")", before: "#if "),
        SwlNest(name: "#if conditions, &&", open: "a && ", middle: "a\n#endif", close: "", before: "#if "),
        SwlNest(name: "#if in #if conditions", open: "#if if ", middle: "a", close: "", fits: 3),
        SwlNest(name: "#if conditions, a.b.c", open: "canImport(a", middle: "", close: ".a", before: "#if "),
        // Lookahead that backtracks.
        SwlNest(name: "a < ((((", open: "(", middle: "", close: "", before: "a<"),
        SwlNest(name: "a<[[[[", open: "[", middle: "", close: "", before: "a<"),
        SwlNest(name: "actor actor actor", open: "actor ", middle: "", close: ""),
        SwlNest(name: "@a(@a(@a(", open: "@a(", middle: "", close: "", before: "x = "),
        SwlNest(name: "unclosed braces", open: "{\n", middle: "", close: ""),
        SwlNest(name: "unclosed calls", open: "f(a\n", middle: "", close: ""),
        SwlNest(name: "unclosed functions", open: "func f(a: Int = \n", middle: "", close: ""),
        SwlNest(name: "missing names", open: "class : ", middle: "", close: ""),
        SwlNest(name: "closing braces", open: "} ", middle: "", close: ""),
        SwlNest(name: "@abi(var @abi(var", open: "@abi( var ", middle: "a", close: ")", before: "var "),
        SwlNest(name: "throws(throws(", open: "() async throws(() -> ", middle: "a", close: ") async -> a", before: "var x: "),
        SwlNest(name: "curly quotes in attributes", open: "@objc(“", middle: "", close: ""),
        SwlNest(name: "conflict markers", open: "<<<<<<< a\n", middle: "", close: ""),
        SwlNest(name: "curly quotes", open: "precedencegroup “ ", middle: "", close: ""),
        SwlNest(name: "slashes", open: "a /(b ", middle: "", close: ""),
        SwlNest(name: "placeholders", open: "<# ", middle: "", close: ""),
        SwlNest(name: "comments", open: "/* ", middle: "", close: ""),
        SwlNest(name: "quotes", open: "\" ' “ ", middle: "", close: ""),
    ]
}

// MARK: Stack use

nonisolated(unsafe) private var swlOnStackBody: (() -> Void)? = nil
nonisolated(unsafe) private var swlOnStackBytes = 0
nonisolated(unsafe) private var swlOnStackUsed = 0

/// Runs `body` on a thread with a stack of `bytes`, and returns how much of it was
/// touched (0 if the thread didn't start). `body` mustn't touch anything the calling
/// thread uses meanwhile: that one only waits.
@discardableResult
func swlOnStack(_ bytes: Int, _ body: @escaping () -> Void) -> Int {
    swlOnStackBody = body
    swlOnStackBytes = bytes
    swlOnStackUsed = 0
    let status = host_run_with_stack(bytes, { _ in
        var here: UInt8 = 0
        withUnsafeMutablePointer(to: &here) { top in
            // Fill the unused stack with a pattern and see how far it survives, short
            // of the guard page and of this frame.
            let size = swlOnStackBytes - 48 << 10
            let low = UnsafeMutableRawPointer(top) - size
            let words = low.assumingMemoryBound(to: UInt64.self)
            let count = (size - 4096) / 8
            var i = 0
            while i < count { words[i] = 0xa5c3_96f0_1234_5678; i += 1 }
            swlOnStackBody?()
            i = 0
            while i < count, words[i] == 0xa5c3_96f0_1234_5678 { i += 1 }
            swlOnStackUsed = size - i * 8
        }
        return nil
    }, nil)
    swlOnStackBody = nil
    return status == 0 ? swlOnStackUsed : 0
}

/// Stack bytes per level of `nest`, for each step of the front end alone.
private func swlStackTable(_ t: Tests) {
    let steps = ["parse", "diagnose", "#if", "remove", "fold", "print", "format", "free"]
    print("stack bytes per level (host):")
    print("  " + steps.joined(separator: " ") + "  tree levels  construct")
    var limits = SwlLimits()
    limits.nesting = 1 << 20
    limits.treeHeight = 1 << 20
    let configuration = SwlBuildConfiguration()
    let table = OperatorTable.standardOperators
    for nest in swlNests() {
        func use(_ n: Int) -> ([Int], Int) {
            let bytes = nest.make(n)
            var out: [Int] = []
            var tree = Parser.parse(source: "")
            var height = 0
            let big = 64 << 20
            out.append(swlOnStack(big) {
                bytes.withUnsafeBufferPointer {
                    tree = Parser.parse(source: $0, maximumNestingLevel: 1 << 20)
                    height = swlMeasure(tree.raw, source: $0).height
                }
            })
            out.append(swlOnStack(big) { _ = ParseDiagnosticsGenerator.diagnostics(for: tree) })
            var regions = ConfiguredRegions.empty
            out.append(swlOnStack(big) { regions = tree.configuredRegions(in: configuration) })
            var next: Syntax? = nil
            out.append(swlOnStack(big) { next = SwlInactiveRemover(regions).rewrite(tree, detach: true) })
            var folded: Syntax? = nil
            out.append(swlOnStack(big) { folded = next.map { SwlFolder(table).rewrite($0, detach: true) } })
            next = nil
            out.append(swlOnStack(big) { _ = folded?.syntaxTextBytes; _ = folded?.description })
            out.append(swlOnStack(big) { _ = folded?.formatted() })
            out.append(swlOnStack(big) { folded = nil })
            return (out, height)
        }
        // Few enough levels for lookahead that doubles its work at each.
        let few = 8, many = 16
        let (a, low) = use(few), (b, high) = use(many)
        var row = "  "
        for i in steps.indices { row += "\((b[i] - a[i]) / (many - few)) " }
        print(row + " \((high - low) / (many - few))  " + nest.name)
    }
}

// MARK: Limits

func swlTestLimits(_ t: Tests) {
    t.section("front end: limits")
    if getenv("WIFFER_SWALLOW_STACK") != nil { swlStackTable(t) }
    // Wiffer's user stack, and a program that has used some of it already.
    let stack = 1 << 20, spare = 128 << 10
    var worst = (0, "")
    for nest in swlNests() {
        for n in [3, 10, 40, 60, 95, 120, 190, 300, 500, 760, 1000, 20_000] {
            let bytes = nest.make(n)
            var ok = false, over = false, message = ""
            let start = hostMillis()
            let used = swlOnStack(stack) {
                let front = swlCompile(bytes)
                let file = front.files[0]
                ok = file.roundTrips && file.tree.raw.byteLength == UInt32(bytes.count) && (file.isOverLimit || swlMapIsRight(file))
                over = file.isOverLimit
                message = file.diagnostics.first?.message ?? ""
            }
            t.check(ok, "\(nest.name) x \(n)")
            t.check(used < stack - spare, "stack: \(nest.name) x \(n)", "\(used) bytes")
            t.check(hostMillis() - start < 20_000, "time: \(nest.name) x \(n)", "\(hostMillis() - start) ms")
            t.check(n > nest.fits || !over, "\(nest.name) x \(n) is within the limits", message)
            if used > worst.0 { worst = (used, "\(nest.name) x \(n)") }
        }
    }
    print("front end: deepest stack use \(worst.0) bytes (\(worst.1))")
    var limits = SwlLimits()
    limits.fileSize = 10
    let front = SwlFrontEnd(limits: limits)
    front.addModule("main", [SwlSource(path: "big.swift", bytes: Array("let x = 1234".utf8))])
    t.equal(front.diagnostics.first.map { front.format($0) } ?? "", "big.swift:1:1: error: file is larger than 10 bytes\nlet x = 1234\n^", "file size")
    let many = swlCompile(String(repeating: "let = 1\n", count: 2000) + "infix operator +: Nope\n")
    t.equal(many.diagnostics.count, SwlLimits().diagnostics + 1, "a file full of errors")
    t.equal(many.diagnostics.last?.message ?? "", "too many errors or warnings; the rest are not shown", "and the last one")
    let hidden = swlCompile("#if compiler(>=9)\n" + String(repeating: "let = 1\n", count: 2000) + "#endif\nlet = 1\n")
    t.equal(hidden.diagnostics.count, 1, "an error after 2000 that don't count")
    let deep = swlCompile(Array("x = 1\ny = ".utf8) + [UInt8](repeating: UInt8(ascii: "("), count: 5000))
    t.equal(deep.diagnostics.map(\.id).joined(separator: " "), "Swallow.nesting", "one error for a file that is nested too deeply")
    t.equal(deep.files[0].location(deep.diagnostics[0].range.start).line, 2, "and where")
}
