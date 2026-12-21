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

/// `node.with(\.property, value)` as a closure: Embedded has no key paths.
func swlPTWith<T>(_ node: T, _ change: (inout T) -> Void) -> T {
    var node = node
    change(&node)
    return node
}

extension WithTrailingCommaSyntax {
    func swlPTEnsuringTrailingComma() -> Self {
        trailingComma != nil ? self : swlPTWith(self) { $0.trailingComma = .commaToken() }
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
extension ExprSyntax: SwlPTStringLiteralNode {}
extension TypeSyntax: SwlPTStringLiteralNode {}
extension TokenSyntax: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = .identifier(value) }
}
