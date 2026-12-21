// Fuzzing the whole front end with mutations of real files: it never traps, stays
// within Wiffer's stack, ends, and every tree prints back byte for byte.
//
//   WIFFER_SWALLOW_FUZZ=100000 WIFFER_HOSTTEST_MAX_SECS=7200 ./run.sh --hosttest swallow
//
// runs that many mutants (default 1500), from WIFFER_SWALLOW_SEED if set, and keeps
// the one it is working on in build/hosttest/swallow-fuzz.swift.

private let swlFragments: [String] = [
    "(", ")", "[", "]", "{", "}", "<", ">", "\"", "\"\"\"", "\\(", "#\"", "\"#", "/*", "*/", "//", "`", "'", "“", "”", "@", "#",
    "#if ", "#elseif ", "#else\n", "#endif\n", "#if os(", "#if compiler(>=", "#if canImport(A, _version: ", "&&", "||", "!",
    "?", ":", "->", "...", "..<", "=", "==", "&", "+", "-", ".", ",", ";", "\\", "\\.", "~", "$0", "_", "0x", "0b2", "1e", "1.",
    " let ", " var ", " func ", " struct ", " class ", " enum ", " case ", " extension ", " protocol ", " actor ", " init", " subscript",
    " if ", " else ", " guard ", " switch ", " while ", " for ", " in ", " do ", " catch ", " repeat ", " return ", " throw ", " try ",
    " await ", " async ", " throws ", " rethrows ", " is ", " as ", " as! ", " some ", " any ", " each ", " inout ", " where ",
    " operator ", " infix operator ", " precedencegroup ", " higherThan: ", " associativity: right ", " import ", " macro ", " #m(",
    "@available(", "@abi(", "@_specialize(", "@differentiable(", "@inline(", "@objc(", "#available(", "#sourceLocation(file: ",
    " get ", " set ", " willSet ", " yield ", " unsafe ", " consume ", " copy ", " borrowing ", " consuming ", " isolated ",
    "/a", "#/", "/#", "\r\n", "\r", "\n", "\t", "\u{b}", "\u{0}", "\u{feff}", "\u{200b}", "é", "<#x#>", "<<<<<<< a\n", ">>>>>>> b\n", "=======\n",
]

/// `#if` conditions, right and wrong: every message SwiftIfConfig has, among them
/// those whose fix-its build expressions.
private let swlConditions: [String] = [
    "0", "1", "a && 1", "!0", "defined(A)", "defined(a.b)", "defined()", "TARGET_OS_LINUX", "TARGET_OS_SIMULATOR", "TARGET_OS_MAC",
    "TARGET_OS_", "!TARGET_OS_VISION || b", "targetEnvironment(macabi)", "targetEnvironment(simulator)", "targetEnvironment(nope)",
    "targetEnvironment()", "os(iOS) && arch(x86_64)", "(os(tvOS) || os(watchOS)) && (arch(i386) || arch(x86_64))", "os(Nope)", "os(linux)",
    "arch(nope)", "arch(\"x\")", "os(a, b)", "os(a: b)", "a = b", "a == b", "a + b", "a & b", "a ? b : c", "-a", "!", "a &&", "&& a", "(a", "()",
    "a.b", "a as b", "try a", "{ a }", "\"a\"", "1.5", "nil", "#file", "_endian(middle)", "_endian(little)", "_runtime(_ObjC)", "_ptrauth(_none)",
    "_pointerBitWidth(_64)", "_pointerBitWidth(64)", "_hasAtomicBitWidth(_128)", "_hasAtomicBitWidth(_x)", "_objectFileFormat(ELF)",
    "swift(>=5.10)", "swift(<6)", "swift(>5)", "swift(>=)", "swift(>=5.x)", "swift(5)", "compiler(>=6.5.1.2.3.4.5)", "compiler(>=99999999999999999999)",
    "_compiler_version(\"6.*.1.2\")", "_compiler_version(\"999999.1.2.3.4.5.6\")", "_compiler_version(\"\")", "_compiler_version(6)",
    "canImport(Swift)", "canImport(a.b.c)", "canImport()", "canImport(1)", "canImport(A, _version: 1.2.3.4.5.6)", "canImport(A, _version: \"1.x\")",
    "canImport(A, _underlyingVersion: 5)", "canImport(A, b: 1)", "canImport(A, _version: 1, c)", "hasFeature(Embedded)", "hasFeature(1)",
    "hasAttribute(frozen)", "$Embedded", "$Nope", "nope(1)", "_multithreaded()", "_hasX(y)",
]

func swlTestFuzz(_ t: Tests) {
    t.section("front end: fuzz")
    func number(_ name: String) -> Int? { getenv(name).flatMap { Int(String(cString: $0)) } }
    let long = number("WIFFER_SWALLOW_FUZZ")
    let count = long ?? 1500
    var seeds: [[UInt8]] = []
    // A spread of the tree's files, in pieces small enough to do many.
    let paths = swlTreeFiles()
    let wanted = long == nil ? 60 : 400
    for (index, path) in paths.enumerated() where index % max(1, paths.count / wanted) == 0 {
        guard let bytes = hostReadFile(path), bytes.count > 200 else { continue }
        let size = 6000
        let from = bytes.count <= size ? 0 : (index &* 7919) % (bytes.count - size)
        seeds.append(Array(bytes[from..<min(bytes.count, from + size)]))
    }
    t.check(seeds.count > 30, "seeds")
    // A tenth of the seeds are conditions, in places where a `#if` can be.
    let places = [("", "a\n", "b\n"), ("struct A {\n", "var a = 1\n", "case b\n}\n"), ("x\n", ".a\n", ".b\n"),
                  ("switch a {\n", "case 1: b\n", "default: c\n"), ("", "@a\n", "func f() {}\n")]
    for i in 0..<max(6, seeds.count / 9) {
        var text = ""
        for (index, condition) in swlConditions.enumerated() where i == 0 || index % 6 == i % 6 {
            let place = places[(index + i) % places.count]
            let other = swlConditions[(index &* 7 + i) % swlConditions.count]
            text += place.0 + "#if " + condition + "\n" + place.1 + "#elseif " + other + "\n" + place.2 + "#endif\n"
        }
        seeds.append(Array(text.utf8))
    }
    guard !seeds.isEmpty else { return }

    var random = TestRandom(seed: UInt64(truncatingIfNeeded: number("WIFFER_SWALLOW_SEED") ?? 0x5e1f))
    var fixes: Set<String> = []
    var slowest = 0, overLimit = 0, withErrors = 0, deepest = 0, reported = 0
    func run(_ bytes: [UInt8], _ label: String) {
        if long != nil { _ = hostWriteFile("build/hosttest/swallow-fuzz.swift", bytes) }
        var problem = ""
        let start = hostMillis()
        let front = swlCompile(bytes)
        let file = front.files[0]
        if !file.roundTrips || file.tree.syntaxTextBytes != bytes { problem = "does not print back" }
        if !file.isOverLimit && !swlMapIsRight(file) { problem = "positions" }
        for diagnostic in file.diagnostics {
            if diagnostic.range.start < 0 || diagnostic.range.end < diagnostic.range.start || diagnostic.range.end > bytes.count {
                problem = "range of \(diagnostic.message)"
            }
            _ = front.format(diagnostic)
            if diagnostic.id.hasPrefix("SwiftIfConfig.") {
                for fixIt in diagnostic.fixIts { fixes.insert(fixIt.message) }
            }
        }
        if file.diagnostics.isEmpty && file.tree.hasError {
            // Only in code for a later compiler.
            let regions = file.tree.configuredRegions(in: front.configuration)
            let all = ParseDiagnosticsGenerator.diagnostics(for: file.tree)
            if all.isEmpty || all.contains(where: { regions.isActive($0.node) != .unparsed }) { problem = "an error without a diagnostic" }
        }
        if file.isOverLimit { overLimit += 1 }
        if front.hasErrors { withErrors += 1 }
        let time = hostMillis() - start
        slowest = max(slowest, time)
        deepest = max(deepest, file.treeHeight)
        if time > 5000 { problem = "took \(time) ms" }
        if problem.isEmpty { return }
        reported += 1
        let name = "build/hosttest/swallow-fuzz-\(reported).swift"
        if reported <= 20 { _ = hostWriteFile(name, bytes) }
        t.check(false, label, "\(problem), see \(name)")
    }

    swlOnStack(1 << 20) {
        for seed in seeds { run(seed, "seed") }
        for i in 0..<count {
            var m = seeds[random.below(seeds.count)]
            for _ in 0..<(1 + random.below(4)) { swlMutate(&m, seeds, &random) }
            if m.count > 40_000 { m = Array(m.prefix(40_000)) }
            run(m, "mutant \(i)")
        }
    }
    // 0, 1; defined; macabi; simulator; TARGET_OS_*.
    let reached = ["replace with Boolean literal 'false'", "replace with Boolean literal 'true'", "remove 'defined()'",
                   "replace with 'macCatalyst'", "replace with 'targetEnvironment(simulator)'", "replace with 'os(Linux)'"]
    for fix in reached { t.check(fixes.contains(fix), "reached: " + fix) }
    print("front end: \(count) mutants, \(withErrors) with errors, \(overLimit) over a limit, slowest \(slowest) ms, tallest tree \(deepest)")
}

/// One change to `m`: bytes, tokens, pieces of other files, or nesting.
private func swlMutate(_ m: inout [UInt8], _ seeds: [[UInt8]], _ random: inout TestRandom) {
    /// The word, number, run of spaces or punctuation mark at a random place.
    func token() -> Range<Int> {
        guard !m.isEmpty else { return 0..<0 }
        func kind(_ b: UInt8) -> Int {
            switch b {
            case 0x30...0x39, 0x41...0x5a, 0x61...0x7a, 0x5f, 0x80...0xff: return 1
            case 0x20, 0x09, 0x0a, 0x0d: return 2
            default: return 0
            }
        }
        let at = random.below(m.count)
        var low = at, high = at + 1
        let k = kind(m[at])
        if k != 0 {
            while low > 0, kind(m[low - 1]) == k { low -= 1 }
            while high < m.count, kind(m[high]) == k { high += 1 }
        }
        return low..<high
    }
    func fragment() -> [UInt8] {
        let n = random.below(swlFragments.count + swlConditions.count / 2)
        if n < swlFragments.count { return Array(swlFragments[n].utf8) }
        let condition = swlConditions[random.below(swlConditions.count)]
        return Array((random.below(2) == 0 ? condition : "\n#if " + condition + "\n").utf8)
    }
    switch random.below(13) {
    case 0 where !m.isEmpty:
        m[random.below(m.count)] ^= UInt8(1 << random.below(8))
    case 1 where !m.isEmpty:
        let values: [UInt8] = [0, 0x22, 0x23, 0x28, 0x29, 0x2f, 0x3c, 0x5b, 0x5c, 0x60, 0x7b, 0x7d, 0x7f, 0x80, 0xc0, 0xe2, 0xf0, 0xff]
        m[random.below(m.count)] = values[random.below(values.count)]
    case 2:
        m = Array(m.prefix(random.below(m.count + 1)))
    case 3:
        m = Array(m.suffix(random.below(m.count + 1)))
    case 4:
        let other = seeds[random.below(seeds.count)]
        m = Array(m.prefix(random.below(m.count + 1))) + Array(other[random.below(other.count + 1)...])
    case 5, 6:
        m.removeSubrange(token())
    case 7:
        let range = token()
        m.insert(contentsOf: Array(m[range]), at: range.lowerBound)
    case 8:
        // Move a token somewhere else.
        let range = token()
        let text = Array(m[range])
        m.removeSubrange(range)
        m.insert(contentsOf: text, at: random.below(m.count + 1))
    case 9, 10:
        let range = token()
        m.insert(contentsOf: fragment(), at: random.below(2) == 0 ? range.lowerBound : random.below(m.count + 1))
    case 11:
        // A run of invalid or odd bytes.
        let bytes: [[UInt8]] = [[0xc3], [0xe2, 0x80], [0xf4, 0x90, 0x80, 0x80], [0xed, 0xa0, 0x80], [0xff, 0xfe], [0xc2, 0xa0], [0xef, 0xbb, 0xbf], [0]]
        m.insert(contentsOf: bytes[random.below(bytes.count)], at: random.below(m.count + 1))
    default:
        // The same thing over and over: brackets, chains, unfinished code.
        var piece = fragment()
        if random.below(2) == 0 { piece += fragment() }
        let times = [5, 50, 300, 3000][random.below(4)]
        var run: [UInt8] = []
        for _ in 0..<times { run += piece }
        m.insert(contentsOf: run, at: token().lowerBound)
    }
}
