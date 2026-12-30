// What swift-syntax's parser tests take from Foundation and from the test
// support modules that can't be used as they are (see
// tools/swallow/parsertests/generate.py for the rest).

/// The mutation tests; SKIP_LONG_TESTS upstream.
var longTestsDisabled: Bool { !SwlPT.mutate }

func assertStringsEqualWithDiff(
    _ actual: String, _ expected: String, _ message: String = "",
    additionalInfo: @autoclosure () -> String? = nil,
    file: StaticString = #filePath, line: UInt = #line
) {
    // Swift's String == is canonical equivalence; the parser must be exact.
    if actual.utf8.elementsEqual(expected.utf8) { return }
    failStringsEqualWithDiff(
        actual, expected, message, additionalInfo: additionalInfo(),
        location: TestFailureLocation(fileID: "", filePath: file, line: line, column: 0),
        failureHandler: { XCTFail($0.message, file: $0.location.filePath, line: $0.location.line) })
}

func assertDataEqualWithDiff(
    _ actual: [UInt8], _ expected: [UInt8], _ message: String = "",
    additionalInfo: @autoclosure () -> String? = nil,
    file: StaticString = #filePath, line: UInt = #line
) {
    if actual == expected { return }
    XCTFail("the bytes differ: \(additionalInfo() ?? "")", file: file, line: line)
}

/// Foundation's `String.range(of:)` and `replacingOccurrences(of:with:)`, by
/// bytes: the tests use them with ASCII needles only.
extension StringProtocol where Index == String.Index {
    func range(of needle: String) -> Range<String.Index>? {
        let n = Array(needle.utf8)
        guard !n.isEmpty, let at = swlPTFind(Array(utf8), n, 0) else { return nil }
        let lo = utf8.index(utf8.startIndex, offsetBy: at)
        return lo..<utf8.index(lo, offsetBy: n.count)
    }

    func replacingOccurrences(of needle: String, with replacement: String) -> String {
        let s = Array(utf8), n = Array(needle.utf8)
        var out: [UInt8] = [], from = 0
        while let at = swlPTFind(s, n, from) {
            out += s[from..<at]
            out += replacement.utf8
            from = at + n.count
        }
        out += s[from...]
        return String(decoding: out, as: UTF8.self)
    }
}

extension WithTrailingCommaSyntax {
    func swlPTEnsuringTrailingComma() -> Self {
        var node = self // (no key paths into a protocol's properties)
        node.trailingComma = trailingComma ?? .commaToken()
        return node
    }
}

/// Embedded interpolates a value it can't print as a placeholder. In a test's
/// input that would be a different test, so it must not go unnoticed.
func swlPTCheckInput(_ source: String) {
    if swlPTContains(source, "cannot print value in embedded") {
        XCTFail("the test's input has an interpolation that Embedded can't print")
    }
}

/// The text of an error thrown by the test support code.
func swlPTDescribe(_ error: Error) -> String {
    (error as? SubtreeError)?.description ?? "(another error)"
}

/// The files under `directory` with one of the given extensions, sorted.
func swlPTFiles(_ directory: String, _ extensions: [String]) -> [String] {
    var command = "find \(directory) -type f \\("
    for (i, e) in extensions.enumerated() { command += "\(i == 0 ? "" : " -o") -name '*.\(e)'" }
    guard let f = host_popen(command + " \\) | LC_ALL=C sort") else { return [] }
    defer { _ = host_pclose(f) }
    var out: [UInt8] = [], buf = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = buf.withUnsafeMutableBytes { fread($0.baseAddress, 1, 65536, f) }
        if n <= 0 { break }
        out += buf[0..<n]
    }
    return out.split(separator: 10).map { String(decoding: $0, as: UTF8.self) }
}

// SwiftSyntaxBuilder (only partly vendored) makes nodes expressible by string
// literals; the tests write a few expected subtrees that way. As there, syntax
// errors in the literal are not failures: some tests want them.
// (lib/swallow already has ExprSyntax, for SwiftIfConfig.)
func swlPTParse(_ text: String) -> ExprSyntax {
    var parser = Parser(text)
    return ExprSyntax.parse(from: &parser)
}
protocol SwlPTStringLiteralNode: ExpressibleByStringLiteral, SyntaxProtocol where StringLiteralType == String {
    static func parse(from parser: inout Parser) -> Self
}
extension SwlPTStringLiteralNode {
    public init(stringLiteral value: String) {
        var parser = Parser(value)
        self = Self.parse(from: &parser)
    }
}
extension AttributeSyntax: SwlPTStringLiteralNode {}
extension CodeBlockSyntax: SwlPTStringLiteralNode {}
extension CodeBlockItemSyntax: SwlPTStringLiteralNode {}
extension DeclSyntax: SwlPTStringLiteralNode {}
extension TypeSyntax: SwlPTStringLiteralNode {}
extension TokenSyntax: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = .identifier(value) }
}

/// The assertion layer must notice each kind of difference: these tests expect
/// something wrong, and must fail with the given text.
func swlPTTestAssertions(_ r: SwlPT, _ t: Tests) {
    t.section("parser test assertions")
    func fails(_ label: String, with text: String, _ body: (ParserTestCase) -> Void) {
        r.capturing = true
        r.captured = ""
        body(ParserTestCase())
        r.capturing = false
        t.check(swlPTContains(r.captured, text), label, "got \"\(r.captured)\"")
    }
    let input = "func f1️⃣(2️⃣ {}", fixed = "func f() {}", message = "expected ')' to end parameter clause"
    func spec(_ message: String, at marker: String = "2️⃣", highlight: String? = nil,
              note: String = "to match this opening '('", noteMarker: String = "1️⃣",
              fixIt: String = "insert ')'") -> DiagnosticSpec {
        DiagnosticSpec(locationMarker: marker, message: message, highlight: highlight,
                       notes: [NoteSpec(locationMarker: noteMarker, message: note)], fixIts: [fixIt])
    }
    r.capturing = true
    r.captured = ""
    ParserTestCase().assertParse(input, diagnostics: [spec(message)], fixedSource: fixed)
    r.capturing = false
    t.equal(r.captured, "", "the right spec passes")
    fails("location", with: "Expected location 1:7 but got 1:8") {
        $0.assertParse(input, diagnostics: [spec(message, at: "1️⃣")], fixedSource: fixed)
    }
    fails("message", with: "+\(message)") { $0.assertParse(input, diagnostics: [spec("nonsense")], fixedSource: fixed) }
    fails("highlight", with: "Highlighted source code") {
        $0.assertParse(input, diagnostics: [spec(message, highlight: "x")], fixedSource: fixed)
    }
    fails("note", with: "want \"nonsense\"") {
        $0.assertParse(input, diagnostics: [spec(message, note: "nonsense")], fixedSource: fixed)
    }
    fails("note location", with: "Expected location 1:8 but got 1:7") {
        $0.assertParse(input, diagnostics: [spec(message, noteMarker: "2️⃣")], fixedSource: fixed)
    }
    fails("Fix-It", with: "+insert ')'") {
        $0.assertParse(input, diagnostics: [spec(message, fixIt: "nonsense")], fixedSource: fixed)
    }
    fails("fixed source", with: "expected fixed source") {
        $0.assertParse(input, diagnostics: [spec(message)], fixedSource: "func f()  {}")
    }
    fails("unexpected diagnostic", with: "Expected 0 diagnostics but received 1") { $0.assertParse(input) }
    fails("substructure", with: "Trees do not match due to token") {
        $0.assertParse("a", substructure: DeclReferenceExprSyntax(baseName: .identifier("b")))
    }
    fails("input placeholder", with: "Embedded can't print") {
        $0.assertParse("\"(cannot print value in embedded Swift)\"")
    }
    fails("BasicFormat", with: "formatting using BasicFormat") { _ in
        var calls = 0
        assertBasicFormat(source: "a", parse: { parser in
            calls += 1
            if calls == 1 { return ExprSyntax.parse(from: &parser) }
            var other = Parser("b")
            return ExprSyntax.parse(from: &other)
        }, swiftVersion: nil, languageFeatures: [])
    }
    fails("lexeme diagnostic", with: "Expected an error but did not receive one") { _ in
        assertLexemes("1️⃣a", lexemes: [LexemeSpec(.identifier, text: "a", diagnostic: "x", flags: [.isAtStartOfLine])])
    }
}
