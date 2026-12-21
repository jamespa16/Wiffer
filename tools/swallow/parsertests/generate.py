#!/usr/bin/env python3
"""Turns swift-syntax's own parser tests (vendor/swift-syntax/Tests) into
Embedded Swift for `./run.sh --hosttest swallow`:

    generate.py <outdir>

lib/swallow/tests/prepare.sh runs it. It copies the vendored files with
mechanical edits (never touching the originals) and writes a registry that
calls every test method, since Embedded has no reflection to find them with.
lib/swallow/tests/parser_tests_{xctest,support}.swift hold the XCTest and
Foundation stand-ins.

Every edit says how many matches it expects and every test method is counted,
so an upstream change fails here instead of silently dropping a check.
#sourceLocation makes failures and #line name the vendored file.
"""
import os, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parents[3]
TESTS = ROOT / "vendor/swift-syntax/Tests"
SKIPS = pathlib.Path(__file__).resolve().parent / "skip.txt"

# Update these (and look at what changed) when re-vendoring.
EXPECTED_CLASSES, EXPECTED_TESTS = 130, 2737

HEADER_IMPORT = re.compile(r"^(@_spi\(\w+\) )*((public|private|internal) )?import \w+$")


def die(msg):
    sys.exit(f"generate.py: error: {msg}")


# Per file under Tests/: (old text, new text, expected number of matches), or
# (first text, last text, new text) to replace everything from one unique text
# to the next occurrence of another. Replacements are padded with blank lines,
# so that line numbers stay right.
EDITS = {
    "SwiftParserTest/Assertions.swift": [
        # Key paths (Embedded has none).
        ("diag.highlights.map(\\.description)", "diag.highlights.map { $0.description }", 1),
        ("diag.notes.map(\\.debugDescription)", "diag.notes.map { $0.debugDescription }", 1),
        ("diag.fixIts.map(\\.message.message)", "diag.fixIts.map { $0.message.message }", 2),
        ("diags.map(\\.debugDescription)", "diags.map { $0.debugDescription }", 1),
        ("token.with(\\.presence, .missing)", "swlPTWith(token) { $0.presence = .missing }", 1),
        ("token.with(\\.presence, .present)", "swlPTWith(token) { $0.presence = .present }", 1),
        ("token.with(\\.leadingTrivia, []).with(\\.trailingTrivia, [])",
         "swlPTWith(token) { $0.leadingTrivia = []; $0.trailingTrivia = [] }", 1),
        # No descriptions of enums, arrays or arbitrary errors.
        ("Expected token kind \\(expectedLexeme.rawTokenKind) but got \\(actualLexeme.rawTokenKind)",
         "Expected RawTokenKind #\\(expectedLexeme.rawTokenKind.rawValue) but got #\\(actualLexeme.rawTokenKind.rawValue)", 1),
        ("got \\(actualError.kind) at", "got \\(actualError.diagnosticMessage(in: TokenSyntax(\"\")).message) at", 1),
        ("applyFixIts?.description ?? ", "applyFixIts?.joined(separator: \", \") ?? ", 1),
        ("failed with error: \\(error)", "failed with error: \\(swlPTDescribe(error))", 2),
    ],
    "SwiftParserTest/Utils.swift": [
        # Dispatch: the runner has worker processes instead.
        ("  #if os(WASI)\n", "\n", 1),
        ("  #else\n  DispatchQueue.concurrentPerform(iterations: iterations, execute: work)\n  #endif\n", "", 1),
    ],
    "SwiftParserTest/LexerTests.swift": [
        ("SwiftSyntax.TokenDiagnostic", "TokenDiagnostic", 1),
    ],
    "SwiftParserTest/ParserTests.swift": [
        # FileManager, URL, Data and task groups. The self-parse test is quick
        # here, so it isn't a "long" one; of the compiler's test directory we
        # have what vendor/swift-tests holds.
        ("fileURL: URL, checkDiagnostics: Bool) throws", "fileURL: String, checkDiagnostics: Bool) throws", 1),
        ("try Data(contentsOf: fileURL)", "try XCTUnwrap(hostReadFile(fileURL))", 1),
        ("fileContents.withUnsafeBytes(", "fileContents.withUnsafeBufferPointer(", 1),
        ("buffer.bindMemory(to: UInt8.self)", "buffer", 1),
        ("      Data(parsed.syntaxTextBytes),", "      parsed.syntaxTextBytes,", 1),
        ("fileURL.lastPathComponent", "fileURL", 1),
        ("\\(location): \\(message)", "\\(location.line):\\(location.column): \\(message)", 1),
        ("path: URL,", "path: String,", 1),
        ("shouldExclude: @escaping @Sendable (URL) -> Bool", "shouldExclude: (String) -> Bool", 1),
        ("  ) async throws {", "  ) throws {", 1),
        ("    let fileURLs = FileManager.default\n", "          || $0.pathExtension == \"swiftinterface\"\n      }\n",
         "    let fileURLs = swlPTFiles(path, [\"swift\", \"sil\", \"swiftinterface\"])\n"
         "    XCTAssertFalse(fileURLs.isEmpty)\n"),
        ("    await withTaskGroup(", "      for fileURL in fileURLs", "\n      for fileURL in fileURLs"),
        ("        group.addTask {\n", "          }\n        }\n",
         "          try Self.runParseTest(fileURL: fileURL, checkDiagnostics: checkDiagnostics)\n"),
        ("      }\n    }\n  }\n\n  let packageDir", "      }\n  }\n\n  let packageDir", 1),
        ("URL(fileURLWithPath: #filePath)\n", "    .deletingLastPathComponent()\n\n", "\"vendor/swift-syntax\"\n"),
        ("async throws {", "throws {", 3),
        ("try await runParserTests", "try runParserTests", 3),
        ("(longTestsDisabled)\n    let currentDir =", "(false)\n    let currentDir =", 1),
        ("(longTestsDisabled)\n    let testDir =\n      packageDir\n      .deletingLastPathComponent()\n"
         "      .appendingPathComponent(\"swift\")\n      .appendingPathComponent(\"test\")\n",
         "(false)\n    let testDir = \"vendor/swift-tests\"\n", 1),
        ("      packageDir\n      .appendingPathComponent(\"Sources\")\n", "      packageDir + \"/Sources\"\n", 1),
        ("      packageDir\n      .deletingLastPathComponent()\n      .appendingPathComponent(\"swift\")\n"
         "      .appendingPathComponent(\"validation-test\")\n", "      \"\"\n", 1),
    ],
    "SwiftParserTest/Parser+EntryTests.swift": [
        # An array of mixed node types.
        ("""        TokenSyntax.leftBraceToken(),
        PrecedenceGroupAttributeListSyntax([]),
        TokenSyntax.rightBraceToken(),
        TokenSyntax.identifier("other"),
        TokenSyntax.identifier("tokens"),
""", """        Syntax(TokenSyntax.leftBraceToken()),
        Syntax(PrecedenceGroupAttributeListSyntax([])),
        Syntax(TokenSyntax.rightBraceToken()),
        Syntax(TokenSyntax.identifier("other")),
        Syntax(TokenSyntax.identifier("tokens")),
""", 1),
    ],
    "SwiftParserTest/SequentialToConcurrentEditTranslationTests.swift": [
        # A manual fuzzer that upstream doesn't run either.
        ("  func disabledTestFuzz() {\n", "        print(\"passed \\(i)\")\n      }\n    }\n  }\n", ""),
    ],
    "SwiftParserTest/StringLiteralRepresentedLiteralValueTests.swift": [
        ("      let url = URL(fileURLWithPath: file)\n", "\n", 1),
        ("try Data(contentsOf: url)", "try XCTUnwrap(hostReadFile(file))", 1),
        ("fileData.withUnsafeBytes {\n        String(decoding: $0.bindMemory(to: UInt8.self), as: UTF8.self)\n      }",
         "String(decoding: fileData, as: UTF8.self)", 1),
    ],
    # Embedded's string interpolation prints enums as a placeholder (which
    # assertParse rejects in a test's input).
    "SwiftParserTest/TypeMetatypeTests.swift": [
        ("\"\\(baseType).\\(metaKind)\"", "\"\\(baseType).\\(TokenSyntax.keyword(metaKind).text)\"", 1),
    ],
    "Support/LocationMarkers.swift": [
        ("  var text = \"\"\n", "  swlPTCheckInput(markedText); var text = \"\"\n", 1),
    ],
    "Support/SyntaxComparison.swift": [
        ("enum DifferenceReason {", "enum DifferenceReason: String {", 1),
        ("due to \\(reason) in", "due to \\(reason.rawValue) in", 1),
    ],
    "SwiftParserTest/TypeMemberTests.swift": [
        ("expectedSyntax.with(\n          \\.genericArgumentClause,\n          GenericArgumentClauseSyntax(",
         "swlPTWith(expectedSyntax) {\n          $0.genericArgumentClause =\n          GenericArgumentClauseSyntax(", 1),
        ("            ])\n          )\n        ),\n        line: line", "            ])\n          )\n        },\n        line: line", 1),
    ],
    "Support/FixItApplier.swift": [
        ("@_spi(FixItApplier)\n", "\n", 1),
        (".flatMap(\\.fixIts)", ".flatMap { $0.fixIts }", 1),
        (".flatMap(\\.edits)", ".flatMap { $0.edits }", 1),
    ],
    "Support/String+TrimmingTrailingWhitespace.swift": [
        ("while: \\.isWhitespace", "while: { $0.isWhitespace }", 1),
    ],
    "Support/IncrementalParseTestUtils.swift": [
        ("failed with error: \\(error)", "failed with error: \\(swlPTDescribe(error))", 1),
        ("String(bytes: bytes, encoding: .utf8)!", "String(validating: bytes, as: UTF8.self)!", 1),
    ],
    "Support/ListBuilder.swift": [
        (".ensuringTrailingComma()", ".swlPTEnsuringTrailingComma()", 1),
    ],
    "Support/ResultBuilderExtensions.swift": [
        # Generic parameters for existentials.
        ("some Sequence<ExprSyntaxProtocol>", "some Sequence<some ExprSyntaxProtocol>", 3),
        ("some Sequence<StmtSyntaxProtocol>", "some Sequence<some StmtSyntaxProtocol>", 1),
        ("some Sequence<DeclSyntaxProtocol>", "some Sequence<some DeclSyntaxProtocol>", 2),
        ("some Sequence<SyntaxProtocol>", "some Sequence<some SyntaxProtocol>", 1),
        ("where: \\.isNewline", "where: { $0.isNewline }", 1),
        ("expression.with(\\.leadingTrivia, .newline.merging(expression.leadingTrivia))",
         "swlPTWith(expression) { $0.leadingTrivia = .newline.merging(expression.leadingTrivia) }", 1),
    ],
    "Support/ConvenienceInitializers.swift": [
        # ExprSyntax(literal:) and float literals pull in the rest of
        # SwiftSyntaxBuilder; no test uses them.
        ("extension ExprSyntax {\n", "    self.init(literal.makeLiteralSyntax())\n  }\n}\n", ""),
        ("isPrintableASCII", "isPrintableASCIIInLiteral", 2),
        ("_ elements: [ExprSyntaxProtocol]", "_ elements: [some ExprSyntaxProtocol]", 1),
        ("_ elements: [SyntaxProtocol]", "_ elements: [some SyntaxProtocol]", 1),
        # (a slice, or these would call themselves)
        ("elements.map { ExprSyntax(fromProtocol: $0) } as [ExprSyntax]",
         "(elements.map { ExprSyntax(fromProtocol: $0) } as [ExprSyntax])[...]", 1),
        ("elements.map { Syntax(fromProtocol: $0) } as [Syntax]",
         "(elements.map { Syntax(fromProtocol: $0) } as [Syntax])[...]", 1),
        ("element.ensuringTrailingComma()", "element.swlPTEnsuringTrailingComma()", 1),
        ("attributes: attributes.with(\\.trailingTrivia, .space)",
         "attributes: swlPTWith(attributes) { $0.trailingTrivia = .space }", 1),
    ],
    "Support/Syntax+Assertions.swift": [
        ("String(describing: baseline.syntaxNodeType)", "baseline.debugDescription", 1),
    ],
}


def strip_header_imports(rel, text):
    """Blank the imports at the top of the file (one module, no Foundation).
    Test inputs further down also contain imports, so stop at the first
    declaration."""
    lines, n = text.split("\n"), 0
    for i, line in enumerate(lines):
        if HEADER_IMPORT.match(line):
            lines[i] = ""
            n += 1
        elif line and not line.startswith(("//", "#if", "#endif")):
            break
    return "\n".join(lines), n


def transform(rel):
    text = (TESTS / rel).read_text()
    count = text.count("\n")
    text, _ = strip_header_imports(rel, text)
    for old, new, expected in EDITS.get(rel, []):
        if isinstance(expected, str):  # from `old` through `new`
            start, last, new, expected = text.find(old), new, expected, 1
            end = text.find(last, start)
            if text.count(old) != 1 or end < 0:
                die(f"{rel}: can't find the text from {old!r} to {last!r}")
            old = text[start:end + len(last)]
        found = text.count(old)
        if found != expected:
            die(f"{rel}: expected {expected} of {old!r}, found {found}")
        pad = old.count("\n") - new.count("\n")
        if pad < 0:
            die(f"{rel}: the replacement of {old!r} has more lines")
        text = text.replace(old, new + "\n" * pad)
    if text.count("\n") != count:
        die(f"{rel}: the line count changed")
    return f'#sourceLocation(file: "vendor/swift-syntax/Tests/{rel}", line: 1)\n{text}'


CLASS = re.compile(r"^(?:(?:final|public) )*class (\w+)\s*:\s*(?:ParserTestCase|XCTestCase)\b")
METHOD = re.compile(r"^  (?:public )?func (test\w+)\(\)([^{]*)\{")


def unoptimized(text):
    """Test methods are straight-line code run once: optimising them only
    costs compile time."""
    return re.sub(r"^  ((?:public )?func test\w+\(\))", r"  @_optimize(none) \1", text, flags=re.M)


def find_tests(rel, text):
    """[(class, [(method, throws)])] in one test file. The vendored tests are
    swift-format formatted: classes at column 0, methods at column 2."""
    classes, current = [], None
    for line in text.split("\n"):
        if m := CLASS.match(line):
            current = (m[1], [])
            if m[1] != "ParserTestCase":
                classes.append(current)
        elif line == "}":
            current = None
        elif m := METHOD.match(line):
            if current is None:
                die(f"{rel}: {m[1]} is outside a test class")
            if "async" in m[2]:
                die(f"{rel}: {m[1]} is async")
            current[1].append((m[1], "throws" in m[2]))
    for name, methods in classes:
        if not methods:
            die(f"{rel}: no tests found in {name}")
    return classes


def read_skips():
    """skip.txt: `Class.method  reason`, `#` comments."""
    skips = {}
    for n, line in enumerate(SKIPS.read_text().splitlines(), 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        name, _, reason = line.partition(" ")
        if not reason.strip():
            die(f"{SKIPS.name}:{n}: {name} has no reason")
        skips[name] = reason.strip()
    return skips


def swift_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_if_changed(path, text):
    if not path.exists() or path.read_text() != text:
        path.write_text(text)


def main():
    if len(sys.argv) != 2:
        die("usage: generate.py <outdir>")
    out = pathlib.Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    rels = sorted(str(p.relative_to(TESTS)) for d in ("SwiftParserTest", "Support")
                  for p in (TESTS / d).rglob("*.swift"))
    for rel in EDITS:
        if rel not in rels:
            die(f"{rel} has edits but does not exist")

    skips, classes, written = read_skips(), [], set()
    for rel in rels:
        text = transform(rel)
        name = "pt_" + rel.split("/", 1)[1].replace("/", "_")
        if name in written:
            die(f"two files are called {name}")
        written.add(name)
        if rel.startswith("SwiftParserTest/"):
            classes += find_tests(rel, text)
            text = unoptimized(text)
        write_if_changed(out / name, text)

    total = sum(len(m) for _, m in classes)
    if len(set(c for c, _ in classes)) != len(classes):
        die("two test classes have the same name")
    # ParserTestCase itself is not a test class.
    if (len(classes), total) != (EXPECTED_CLASSES - 1, EXPECTED_TESTS):
        die(f"found {total} tests in {len(classes)} classes, expected "
            f"{EXPECTED_TESTS} in {EXPECTED_CLASSES - 1}: check find_tests, then update the counts")

    reg = ["// Generated by tools/swallow/parsertests/generate.py: every test method.",
           f"let swlPTTestCount = {total}", ""]
    for cls, methods in classes:
        reg.append(f"@_optimize(none) func swlPTRun_{cls}(_ r: SwlPT) {{")
        reg.append(f'    r.className = "{cls}"')
        for m, throws in methods:
            reason = skips.pop(f"{cls}.{m}", None)
            if reason is None:
                reg.append(f'    r.test("{m}") {{ {"try " if throws else ""}{cls}().{m}() }}')
            else:
                reg.append(f'    r.skip("{m}", {swift_string(reason)})')
        reg.append("}")
    reg.append("\n@_optimize(none) func swlPTRegistry(_ r: SwlPT) {")
    reg += [f"    swlPTRun_{cls}(r)" for cls, _ in classes]
    reg.append("}\n")
    if skips:
        die(f"skip.txt names tests that don't exist: {', '.join(skips)}")
    write_if_changed(out / "pt__registry.swift", "\n".join(reg))
    written.add("pt__registry.swift")
    for p in out.glob("pt_*.swift"):  # left over from an older version
        if p.name not in written:
            p.unlink()


main()
