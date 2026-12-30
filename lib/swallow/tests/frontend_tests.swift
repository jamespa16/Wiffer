// Tests of Swallow's front end (lib/swallow/swl_frontend*.swift). The rest are in
// frontend_tests_limits.swift (stack use, deep nesting) and frontend_tests_fuzz.swift.

func swlFrontEndTests(_ t: Tests) {
    swlTestDiagnostics(t)
    swlTestIfs(t)
    swlTestConditions(t)
    swlTestModules(t)
    swlTestLimits(t)
    swlTestTreeFiles(t)
    swlTestFuzz(t)
}

/// One file through the whole front end, with the stdlib's operators.
func swlCompile(_ source: String, configuration: SwlBuildConfiguration = SwlBuildConfiguration()) -> SwlFrontEnd {
    swlCompile(Array(source.utf8), configuration: configuration)
}
func swlCompile(_ source: [UInt8], configuration: SwlBuildConfiguration = SwlBuildConfiguration()) -> SwlFrontEnd {
    let front = SwlFrontEnd(configuration: configuration, standardOperators: true)
    front.addModule("main", [SwlSource(path: "t.swift", bytes: source)])
    return front
}

/// Every diagnostic as "line:column-line:column message", notes after a "/".
private func swlShort(_ front: SwlFrontEnd) -> String {
    front.diagnostics.map { d in
        let file = front.files[d.file]
        func place(_ file: SwlFile, _ range: SwlRange) -> String {
            let (a, b) = file.location(range.start), (c, d) = file.location(range.end)
            return "\(a):\(b)-\(c):\(d)"
        }
        return place(file, d.range) + " " + d.message
            + d.notes.map { " / " + place(front.files[$0.file], $0.range) + " " + $0.message }.joined(separator: "")
    }.joined(separator: "; ")
}

/// The file with its first fix-it applied.
private func swlApply(_ fixIts: [SwlFixIt], to file: SwlFile) -> String {
    var fixed = file.source
    for edit in (fixIts.first?.edits ?? []).sorted(by: { $0.range.start > $1.range.start }) {
        fixed.replaceSubrange(edit.range.start..<edit.range.end, with: edit.replacement)
    }
    return String(decoding: fixed, as: UTF8.self)
}

private func swlTestDiagnostics(_ t: Tests) {
    t.section("front end: diagnostics")
    var front = swlCompile("let x = 1 + 2\n")
    t.equal(swlShort(front), "", "good source")
    t.check(!front.hasErrors && front.files[0].roundTrips, "no errors, round trip")
    front = swlCompile("func f( {}\nlet y = ab cd\n")
    t.equal(swlShort(front), "1:8-1:8 expected ')' to end parameter clause / 1:7-1:8 to match this opening '('; "
        + "2:11-2:11 consecutive statements on a line must be separated by newline or ';'", "positions, note")
    t.equal(front.diagnostics.first?.fixIts.first?.message ?? "", "insert ')'", "fix-it")
    t.equal(swlApply(front.diagnostics.first?.fixIts ?? [], to: front.files[0]), "func f() {}\nlet y = ab cd\n", "fix-it applied")
    t.equal(front.diagnostics.first.map { front.format($0) } ?? "", """
        t.swift:1:8: error: expected ')' to end parameter clause
        func f( {}
               ^
          fix-it: insert ')'
        t.swift:1:7: note: to match this opening '('
        func f( {}
              ^
        """, "formatted")
    front = swlCompile("\tlet é = “aé”\n")
    t.equal(front.diagnostics.first.map { front.format($0) } ?? "", """
        t.swift:1:11: error: unicode curly quote found; use '"' instead
        \tlet é = “aé”
        \t        ^~~~
          fix-it: replace curly quotes with '"'
        """, "tabs, and columns in bytes")
    let file = swlCompile("a\r\nb\rc\nd").files[0]
    var places = ""
    for i in 0...8 { let (l, c) = file.location(i); places += "\(l):\(c) " }
    t.equal(places, "1:1 1:2 1:3 2:1 2:2 3:1 3:2 4:1 4:2 ", "line breaks")
    let bytes: [UInt8] = [0x61, 0xff, 0xfe, 0x20, 0x00, 0x0a, 0xc3]
    front = swlCompile(bytes)
    t.equal(front.files[0].tree.syntaxTextBytes, bytes, "invalid UTF-8 prints back")
    t.check(front.hasErrors, "invalid UTF-8 is an error")
    t.equal(swlShort(swlCompile("")), "", "empty file")
}

private func swlTestIfs(_ t: Tests) {
    t.section("front end: #if")
    func resolved(_ source: String, _ want: String, _ label: String, diagnostics: String = "") {
        let front = swlCompile(source)
        let file = front.files[0]
        t.equal(file.resolved.description, want, label)
        t.equal(swlShort(front), diagnostics, label + " (diagnostics)")
        t.check(swlMapIsRight(file), label + " (positions)")
        t.equal(file.tree.description, source, label + " (tree untouched)")
    }
    resolved("a\n#if os(Linux)\nb\n#elseif $Embedded\nc\n#else\nd\n#endif\ne", "a\nc\ne", "statements")
    resolved("#if false\nb\n#endif\ne", "\ne", "no active clause")
    resolved("struct S {\n#if arch(x86_64)\n#if false\nlet a = 1\n#else\nlet b = 1\n#endif\nlet c = 1\n#endif\n}",
             "struct S {\nlet b = 1\nlet c = 1\n}", "nested, members")
    resolved("switch a {\ncase 1: b\n#if false\ncase 2: c\n#endif\ndefault: d\n}", "switch a {\ncase 1: b\ndefault: d\n}", "cases")
    resolved("#if true\n@inline(__always)\n#endif\nfunc f() {}", "\n@inline(__always)\nfunc f() {}", "attributes")
    resolved("a\n#if true\n.b { \n#if false\nc\n#endif\nd }.e\n#endif\n.f(1)", "a\n.b { \nd }.e\n.f(1)", "postfix, #if in its closure")
    resolved("a\n#if true\n.b\n#if false\n.c\n#else\n.d?[1]!\n#endif\n#endif\n", "a\n.b\n.d?[1]!\n", "postfix, nested")
    resolved("a\n#if true\n#if false\n.c\n#endif\n#endif\n.d", "a\n.d", "postfix, nothing left")
    resolved("f(a\n#if true\n.b\n#endif\n, 1 + 2)", "f(a\n.b\n, 1 + 2)", "postfix, in an argument")
    resolved("#if compiler(>=9)\nlet let = = )\n#endif\n", "\n", "code for a later compiler needn't parse")
    resolved("#if os(Linux)\nlet = 1\n#endif\n", "\n", "other inactive code must",
             diagnostics: "2:5-2:5 expected pattern in variable")
    resolved("#if a + b\nx\n#endif\n", "\n", "bad condition",
             diagnostics: "1:7-1:8 expected '&&' or '||' expression")
    // Each message SwiftIfConfig has a fix for, and what the fix makes.
    let fixes: [(String, String, String)] = [
        ("0", "false", "'0' is not a valid conditional compilation expression, use 'false'"),
        ("a && 1", "a && true", "'1' is not a valid conditional compilation expression, use 'true'"),
        ("defined(A)", "A", "compilation conditions in Swift are always boolean and do not need to be checked for existence with 'defined()'"),
        ("targetEnvironment(macabi)", "targetEnvironment(macCatalyst)", "'macabi' has been renamed to 'macCatalyst'"),
        ("os(iOS) && arch(x86_64)", "targetEnvironment(simulator)",
         "platform condition appears to be testing for simulator environment; use 'targetEnvironment(simulator)' instead"),
        ("!TARGET_OS_LINUX", "!os(Linux)", "'TARGET_OS_*' preprocessor macros are not available in Swift; use 'os(Linux)' instead"),
        ("TARGET_OS_SIMULATOR", "targetEnvironment(simulator)",
         "'TARGET_OS_*' preprocessor macros are not available in Swift; use 'targetEnvironment(simulator)' instead"),
        ("TARGET_OS_MAC", "", "'TARGET_OS_*' preprocessor macros are not available in Swift; use 'os(...)' conditionals instead"),
        ("_endian(middle)", "", "unknown endianness for build configuration '_endian' (must be 'big' or 'little')"),
        ("a = b", "", "invalid conditional compilation expression"),
        ("-a", "", "expected unary '!' expression"),
        ("nope(1)", "", "invalid conditional compilation expression"),
        ("os(\"a\")", "", "'os' requires a single unlabeled argument for the operating system"),
        ("swift(>=x)", "", "'swift' version check has invalid version 'x'"),
        ("canImport()", "", "'canImport' requires a module name"),
    ]
    for (condition, want, message) in fixes {
        let front = swlCompile("#if \(condition)\n#endif\n")
        t.equal(front.diagnostics.map(\.message).joined(separator: "; "), message, "#if \(condition)")
        let fixed = front.diagnostics.first.map { swlApply($0.fixIts, to: front.files[0]) } ?? ""
        t.equal(fixed, "#if \(want.isEmpty ? condition : want)\n#endif\n", "#if \(condition), fixed")
    }
    let front = swlCompile("#if false\n#endif\nlet x = 1 +++ 2\nlet y = f(1 +++ 2) + 3 +++ 4")
    t.equal(swlShort(front), "3:11-3:14 unknown infix operator '+++'; 4:13-4:16 unknown infix operator '+++'; 4:24-4:27 unknown infix operator '+++'",
            "positions after an #if, and around a folded sequence")
    let item = front.files[0].resolved.statements.first
    t.equal(item.map { front.files[0].range(of: $0) } ?? SwlRange(0, 0), SwlRange(17, 32), "range of a node after an #if")
}

/// Every byte of the resolved tree's text is the one its position maps to.
func swlMapIsRight(_ file: SwlFile) -> Bool {
    let text = file.resolved.syntaxTextBytes
    var last = -1
    for i in text.indices {
        let from = file.map.original(i)
        guard from > last, from < file.source.count, file.source[from] == text[i] else { return false }
        last = from
    }
    return true
}

/// swiftc's answers (tools/swallow/conditions.py) against ours.
private func swlTestConditions(_ t: Tests) {
    t.section("front end: configuration")
    // Different on purpose. (None in the tree: see swl_frontend_config.swift.)
    let ours: [String: Bool] = [:]
    guard let fixture = t.readFile("lib/swallow/fixtures/conditions.txt") else { return }
    var count = 0
    for target in [SwlTarget.wiffer, .linuxRaw] {
        for line in fixture.split(separator: 10) {
            let condition = String(decoding: line.dropFirst(2), as: UTF8.self)
            let front = swlCompile("#if \(condition)\nyes\n#endif\n", configuration: SwlBuildConfiguration(target: target))
            let want = ours[condition] ?? (line.first == UInt8(ascii: "1"))
            t.check(front.files[0].resolved.statements.isEmpty != want && !front.hasErrors, condition, swlShort(front))
            count += 1
        }
    }
    t.check(count > 200, "conditions read")
    func active(_ condition: String, _ configuration: SwlBuildConfiguration) -> Bool {
        !swlCompile("#if \(condition)\nyes\n#endif\n", configuration: configuration).files[0].resolved.statements.isEmpty
    }
    t.check(active("os(Wiffer) && !os(LinuxRaw) && !os(Linux)", SwlBuildConfiguration()), "wiffer's own name")
    t.check(active("!os(Wiffer) && os(LinuxRaw) && !os(Linux)", SwlBuildConfiguration(target: .linuxRaw)), "linux-raw's own name")
    t.check(active("DEBUG && !RELEASE", SwlBuildConfiguration(conditions: ["DEBUG"])), "-D")
}

private func swlTestModules(_ t: Tests) {
    t.section("front end: modules")
    func shape(_ file: SwlFile, _ at: Int = 0) -> String {
        guard file.resolved.statements.count > at else { return "" }
        let statement = file.resolved.statements[file.resolved.statements.index(file.resolved.statements.startIndex, offsetBy: at)]
        func show(_ e: ExprSyntax) -> String {
            switch e.as(ExprSyntaxEnum.self) {
            case .infixOperatorExpr(let e): return "(" + show(e.leftOperand) + e.operator.trimmedDescription + show(e.rightOperand) + ")"
            case .ternaryExpr(let e): return "(" + show(e.condition) + "?" + show(e.thenExpression) + ":" + show(e.elseExpression) + ")"
            case .asExpr(let e): return "(" + show(e.expression) + " as " + e.type.trimmedDescription + ")"
            case .tryExpr(let e): return "try " + show(e.expression)
            default: return e.trimmedDescription
            }
        }
        if case .expr(let e) = statement.item { return show(e) }
        return statement.trimmedDescription
    }
    func source(_ path: String, _ text: String) -> SwlSource { SwlSource(path: path, bytes: Array(text.utf8)) }
    t.equal(shape(swlCompile("a = b ? c + d * e : try f && g as T == h").files[0]), "(a=(b?(c+(d*e)):try (f&&((g as T)==h))))", "standard operators")
    t.equal(shape(swlCompile("a + b + c ?? d ?? e").files[0]), "(((a+b)+c)??(d??e))", "associativity")

    let front = SwlFrontEnd()
    let swift = front.addModule("Swift", [
        source("ops.swift", "infix operator +: Add\ninfix operator *: Mul\n"),
        source("groups.swift", "precedencegroup Mul { higherThan: Add associativity: left }\nprecedencegroup Add { associativity: left }\n"
            + "precedencegroup DefaultPrecedence { higherThan: Add }\na + b * c + d"),
    ])
    t.equal(shape(swift.files[1], 3), "((a+(b*c))+d)", "operators from another file")
    let main = front.addModule("main", [
        source("1.swift", "a <> b <> c * d\na ** b + c"),
        source("2.swift", "precedencegroup R { associativity: right higherThan: Mul }\ninfix operator <>: R\n"
            + "infix operator **\ninfix operator *: Add\n"),
    ])
    t.equal(swlShort(front), "", "no diagnostics")
    t.equal(shape(main.files[0]), "((a<>(b<>c))*d)", "a module's own operators, over another module's")
    t.equal(shape(main.files[0], 1), "((a**b)+c)", "DefaultPrecedence")

    let bad = SwlFrontEnd(standardOperators: true)
    bad.addModule("main", [
        source("1.swift", "infix operator <>: Nope\nprecedencegroup P { higherThan: AdditionPrecedence, Q }\n"),
        source("2.swift", "infix operator <>\nprecedencegroup P {}\n#if false\ninfix operator +++\n#endif\na <> b +++ c\na == b == c\na <- b"),
    ])
    t.equal(swlShort(bad), "1:20-1:24 unknown precedence group 'Nope'; 2:53-2:54 unknown precedence group 'Q'; "
        + "1:1-1:18 redefinition of infix operator '<>' / 1:1-1:24 previous declaration is here; "
        + "2:1-2:21 redefinition of precedence group 'P' / 2:1-2:56 previous declaration is here; "
        + "6:8-6:11 unknown infix operator '+++'; 7:3-7:5 adjacent operators are in non-associative precedence group 'ComparisonPrecedence'; "
        + "8:3-8:5 unknown infix operator '<-'", "errors")

    // swift-syntax's built-in copy of the operators is the stdlib's.
    guard let policy = t.readFile("vendor/swift-stdlib/core/Policy.swift") else { return }
    let stdlib = SwlFrontEnd()
    stdlib.addModule("Swift", [SwlSource(path: "Policy.swift", bytes: policy)])
    let built = OperatorTable.standardOperators, read = stdlib.modules[0].operators
    var missing = ""
    // `~>` names no group in Policy.swift.
    func same(_ a: Operator?, _ b: Operator) -> Bool {
        a != nil && (a?.precedenceGroup ?? "DefaultPrecedence") == (b.precedenceGroup ?? "DefaultPrecedence")
    }
    for (name, op) in read.infixOperators where !same(built.infixOperators[name], op) { missing += " " + name }
    for (name, op) in built.infixOperators where !same(read.infixOperators[name], op) { missing += " (" + name + ")" }
    for (name, group) in read.precedenceGraph.precedenceGroups {
        let other = built.precedenceGraph.precedenceGroups[name]
        if other?.associativity != group.associativity || other?.relations.map(\.groupName) != group.relations.map(\.groupName) { missing += " " + name }
    }
    t.equal(missing, "", "standardOperators and Policy.swift")
    t.check(read.infixOperators.count > 40 && read.precedenceGraph.precedenceGroups.count > 10, "Policy.swift read")
}

/// The files the front end has to take: the repo's own, the vendored stdlib, and
/// swift-syntax.
func swlTreeFiles() -> [String] {
    guard let f = host_popen("git ls-files '*.swift'") else { return [] }
    defer { _ = host_pclose(f) }
    var out: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = buf.withUnsafeMutableBytes { fread($0.baseAddress, 1, 65536, f) }
        if n <= 0 { break }
        out.append(contentsOf: buf[0..<n])
    }
    return out.split(separator: 10).map { String(decoding: $0, as: UTF8.self) }.filter {
        !$0.hasPrefix("vendor/") || $0.hasPrefix("vendor/swift-stdlib/") || $0.hasPrefix("vendor/swift-syntax/Sources/")
    }
}

/// Every Swift file in the tree: no diagnostics, prints back exactly, folds. In the checker's
/// files of wrong declarations (tests/decl) only those that a line's `// ! ` names.
private func swlTestTreeFiles(_ t: Tests) {
    t.section("front end: the whole tree")
    let paths = swlTreeFiles()
    let stdlib = paths.filter { $0.hasPrefix("vendor/swift-stdlib/") }
    let others = paths.filter { !$0.hasPrefix("vendor/swift-stdlib/") }
    t.check(stdlib.count >= 240 && others.count >= 600, "file list", "\(stdlib.count) + \(others.count)")
    let front = SwlFrontEnd()
    var milliseconds = 0, bytes = 0
    var tallest = (0, ""), steps = 0
    func add(_ front: SwlFrontEnd, _ name: String, _ paths: [String]) {
        let sources = paths.compactMap { path in t.readFile(path).map { SwlSource(path: path, bytes: $0) } }
        bytes += sources.reduce(0) { $0 + $1.bytes.count }
        let start = hostMillis()
        let module = front.addModule(name, sources)
        milliseconds += hostMillis() - start
        for file in module.files {
            t.check(file.roundTrips && file.tree.syntaxTextBytes == file.source, "round trip: \(file.path)")
            let isWrong = file.path.hasPrefix("lib/swallow/tests/decl/")
            let unexpected = file.diagnostics.first { d in
                !isWrong || !swlIsMarked(String(decoding: file.line(file.location(d.range.start).line), as: UTF8.self), d.message)
            }
            t.check(unexpected == nil && !file.isOverLimit, "no diagnostics: \(file.path)", unexpected.map { front.format($0) } ?? "")
            // An operator that doesn't exist is one of the errors.
            t.check(!file.resolved.hasSequenceExpr || isWrong && !file.diagnostics.isEmpty, "folded: \(file.path)")
            t.check(swlMapIsRight(file), "positions: \(file.path)")
            if file.treeHeight > tallest.0 { tallest = (file.treeHeight, file.path) }
            steps += 1
        }
    }
    add(front, "Swift", stdlib)
    let stdlibTime = milliseconds
    // One module at a time of the others, as a program would be, but in small ones:
    // both trees of all of it at once would take over a gigabyte. The operators are the
    // stdlib's: swift-syntax's own copy (`standardOperators`) lacks SIMD's.
    let declaring = ["Policy", "SIMDVector"].compactMap { name -> SwlSource? in
        let path = "vendor/swift-stdlib/core/" + name + ".swift"
        return t.readFile(path).map { SwlSource(path: path, bytes: $0) }
    }
    t.check(declaring.count == 2, "the stdlib's operators")
    func addProgram(_ paths: [String]) {
        let program = SwlFrontEnd()
        program.addModule("Swift", declaring)
        add(program, "main", paths)
    }
    // The checker's test files are a program each: two may declare the same operator.
    let isOwn = { (path: String) in ["decl/", "expr/", "sema/"].contains { path.hasPrefix("lib/swallow/tests/" + $0) } }
    let own = others.filter(isOwn), rest = others.filter { !isOwn($0) }
    t.check(own.count > 150, "the checker's test files", "\(own.count)")
    for path in own { addProgram([path]) }
    var next = 0
    while next < rest.count {
        let end = min(next + 40, rest.count)
        addProgram(Array(rest[next..<end]))
        next = end
    }
    print("front end: \(steps) files, \(bytes) bytes in \(milliseconds) ms (stdlib \(stdlibTime) ms), tallest tree \(tallest.0) (\(tallest.1))")
}
