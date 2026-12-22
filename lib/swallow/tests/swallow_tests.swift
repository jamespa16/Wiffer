// lib/swallow: one smoke test per vendored swift-syntax module, aimed at what
// the Embedded patches touched (vendor/swift-syntax/PATCHES.md). The expected
// strings are upstream's: this file was also run against the toolchain's own
// unpatched swift-syntax (usr/lib/swift/host, same snapshot). The two that differ
// are marked "not upstream's". swift-syntax's own parser tests run beside these.

func libTests(_ t: Tests) {
    swlTestParse(t)
    swlTestOperators(t)
    swlTestIfConfig(t)
    swlTestParserDiagnostics(t)
    swlTestBasicFormat(t)
    swlTestLookup(t)
    swlFrontEndTests(t)
    swlSemaTests(t)
    swlExprTests(t)
    SwlPT().run(t)
}

private func swlTestTree(_ source: String) -> SourceFileSyntax { Parser.parse(source: source) }

private func swlTestParse(_ t: Tests) {
    t.section("SwiftSyntax, SwiftParser")
    let source = "// c\nstruct S<T>: P {\n  let x = f(1, \"a\\(b)\") + 2 // d\n}\n"
    let tree = swlTestTree(source)
    t.equal(tree.description, source, "round trip")
    t.check(!tree.hasError, "no error")
    t.equal(swlTestTree("let = ").description, "let = ", "round trip of an error")
    let decl = tree.statements.first?.item.as(StructDeclSyntax.self)
    t.equal(decl?.name.text ?? "", "S", "cast by node type")
    t.equal(swlTestTree("a.b").debugDescription, """
        SourceFileSyntax
        ├─statements: CodeBlockItemListSyntax
        │ ╰─[0]: CodeBlockItemSyntax
        │   ╰─item: MemberAccessExprSyntax
        │     ├─base: DeclReferenceExprSyntax
        │     │ ╰─baseName: identifier("a")
        │     ├─period: period
        │     ╰─declName: DeclReferenceExprSyntax
        │       ╰─baseName: identifier("b")
        ╰─endOfFileToken: endOfFile
        """, "debugDescription (child names come from key paths)")
    let renamed = decl?.with(\.name, .identifier("R")).name.text ?? ""
    t.equal(renamed, "R", "with(keyPath)")
    var layouts = 0
    for (name, layout) in SyntaxMemoryLayout.values where layout.size > 0 && !name.isEmpty { layouts += 1 }
    t.check(layouts > 5, "layout tables")
}

private func swlTestFold(_ source: String) -> (String, [OperatorError]) {
    var errors: [OperatorError] = []
    let folded = OperatorTable.standardOperators.foldAll(swlTestTree(source)) { errors.append($0) }
    guard let expr = folded.as(SourceFileSyntax.self)?.statements.first?.item.as(ExprSyntax.self) else {
        return ("not an expression", errors)
    }
    return (swlTestParenthesize(expr), errors)
}

private func swlTestParenthesize(_ expr: ExprSyntax) -> String {
    if let infix = expr.as(InfixOperatorExprSyntax.self) {
        return "(\(swlTestParenthesize(infix.leftOperand)) \(infix.operator.trimmedDescription) "
            + "\(swlTestParenthesize(infix.rightOperand)))"
    }
    return expr.trimmedDescription
}

private func swlTestOperators(_ t: Tests) {
    t.section("SwiftOperators")
    t.equal(swlTestFold("a = b + c * d - e < f && !g").0, "(a = ((((b + (c * d)) - e) < f) && !g))", "precedence")
    let (_, comparison) = swlTestFold("a < b < c")
    t.equal(comparison.count, 1, "one error")
    if let error = comparison.first {
        t.equal(error.asDiagnostic.message,
                "adjacent operators are in non-associative precedence group 'ComparisonPrecedence'", "message")
        // Not upstream's, which is a dump of the case and its syntax nodes.
        t.check(error.asDiagnostic.diagnosticID == MessageID(domain: "SwiftOperators", id: "incomparableOperators"), "ID")
    }
    t.equal(swlTestFold("a +++ b").1.first?.message ?? "", "unknown infix operator '+++'", "unknown operator")
    var table = OperatorTable.standardOperators
    var errors: [OperatorError] = []
    table.addSourceFile(swlTestTree("""
        precedencegroup Pow { higherThan: MultiplicationPrecedence associativity: right }
        infix operator **: Pow
        infix operator +: AdditionPrecedence
        """)) { errors.append($0) }
    let folded = table.foldAll(swlTestTree("a * b ** c ** d")) { errors.append($0) }
    let expr = folded.as(SourceFileSyntax.self)?.statements.first?.item.as(ExprSyntax.self)
    t.equal(expr.map(swlTestParenthesize) ?? "", "(a * (b ** (c ** d)))", "declared operator")
    t.equal(errors.map(\.message).joined(separator: "; "), "redefinition of infix operator '+'", "redefinition")
}

private func swlTestIfConfig(_ t: Tests) {
    t.section("SwiftIfConfig")
    let configuration = StaticBuildConfiguration(
        customConditions: ["DEBUG"], features: ["Embedded"], targetOSs: ["Linux"],
        languageVersion: VersionTuple(6), compilerVersion: VersionTuple(6, 5))
    func evaluate(_ condition: String) -> (String, [Diagnostic]) {
        let tree = swlTestTree("#if \(condition)\nyes\n#else\nno\n#endif\n")
        let result = tree.removingInactive(in: configuration)
        let statements = result.result.as(SourceFileSyntax.self)?.statements
        return (statements?.trimmedDescription ?? "not a file", result.diagnostics)
    }
    for (condition, active) in [
        ("DEBUG", true), ("RELEASE", false), ("$Embedded && os(Linux)", true), ("hasFeature(Embedded)", true),
        ("!DEBUG || os(macOS)", false), ("compiler(>=6.0)", true), ("swift(<6)", false), ("_endian(little)", true),
    ] {
        let (kept, diagnostics) = evaluate(condition)
        t.equal(kept, active ? "yes" : "no", condition)
        t.equal(diagnostics.map(\.message).joined(separator: "; "), "", "\(condition): no diagnostic")
    }
    func one(_ condition: String, _ message: String, fixed: String?) {
        let diagnostics = evaluate(condition).1
        t.equal(diagnostics.map(\.message).joined(separator: "; "), message, condition)
        let edit = diagnostics.first?.fixIts.first?.edits.first
        t.equal(edit?.replacement ?? "none", fixed ?? "none", "\(condition): Fix-It")
    }
    one("1", "'1' is not a valid conditional compilation expression, use 'true'", fixed: "true")
    one("TARGET_OS_LINUX", "'TARGET_OS_*' preprocessor macros are not available in Swift; use 'os(Linux)' instead",
        fixed: "os(Linux)")
    one("DEBUG + DEBUG", "expected '&&' or '||' expression", fixed: nil)
    one("canImport(X)", "canImportUnavailable", fixed: nil)
    let regions = swlTestTree("#if DEBUG\na\n#else\nb\n#endif").configuredRegions(in: configuration)
    t.equal(regions.debugDescription, "[[1:1 - 2:2] = active, [2:2 - 4:2] = inactive)]", "regions")
}

private struct SwlTestDiagnostic {
    var message = "", id = "", notes = "", fixIts = "", fixed = ""
}

/// The diagnostics of `source`; `fixed` is the source with that one's Fix-Its applied.
private func swlTestDiagnose(_ source: String) -> [SwlTestDiagnostic] {
    let tree = swlTestTree(source)
    return ParseDiagnosticsGenerator.diagnostics(for: tree).map { d in
        let edits = d.fixIts.flatMap(\.edits).sorted { $0.range.lowerBound > $1.range.lowerBound }
        var bytes = Array(source.utf8)
        for e in edits {
            bytes.replaceSubrange(e.range.lowerBound.utf8Offset..<e.range.upperBound.utf8Offset, with: e.replacement.utf8)
        }
        return SwlTestDiagnostic(
            message: d.debugDescription, id: d.diagnosticID.id, notes: d.notes.map(\.debugDescription).joined(separator: "; "),
            fixIts: d.fixIts.map { $0.message.message }.joined(separator: "; "), fixed: String(decoding: bytes, as: UTF8.self))
    }
}

private func swlTestParserDiagnostics(_ t: Tests) {
    t.section("SwiftDiagnostics, SwiftParserDiagnostics")
    func one(_ source: String, _ message: String, id: String, notes: String = "", fixIts: String = "", fixed: String? = nil) {
        let all = swlTestDiagnose(source)
        t.equal(all.count, 1, "\(source): one diagnostic")
        guard let d = all.first else { return }
        t.equal(d.message, message, "\(source): message")
        t.equal(d.id, id, "\(source): ID")
        t.equal(d.notes, notes, "\(source): notes")
        t.equal(d.fixIts, fixIts, "\(source): Fix-It")
        t.equal(d.fixed, fixed ?? source, "\(source): fixed source")
    }
    // The note's location is not upstream's, which prints all of SourceLocation's fields.
    one("func f( {}", "1:8: expected ')' to end parameter clause", id: "MissingNodesError",
        notes: "1:7: to match this opening '('", fixIts: "insert ')'", fixed: "func f() {}")
    one("let x = ", "1:9: expected expression in variable", id: "MissingNodesError",
        fixIts: "insert expression", fixed: "let x = <#expression#>")
    one("if {}", "1:4: missing condition in 'if' statement", id: "MissingConditionInStatement")
    one("func f() -> throws Int {}", "1:13: 'throws' must precede '->'", id: "EffectsSpecifierAfterArrow",
        fixIts: "move 'throws' in front of '->'", fixed: "func f() throws -> Int {}")
    one("let x = 0b12", "1:12: '2' is not a valid binary digit (0 or 1) in integer literal", id: "InvalidDigitInIntegerLiteral")
    one("let x = “a”", "1:9: unicode curly quote found; use '\"' instead", id: "StaticTokenError.unicodeCurlyQuote",
        fixIts: "replace curly quotes with '\"'", fixed: "let x = \"a\"")
    one("a; ;", "1:4: unexpected ';' separator", id: "StaticParserError.unexpectedSemicolon",
        fixIts: "remove ';'", fixed: "a; ")

    let source = "func f( {}\n"
    let tree = swlTestTree(source)
    let shown = DiagnosticsFormatter.annotatedSource(tree: tree, diags: ParseDiagnosticsGenerator.diagnostics(for: tree))
    t.equal(shown, """
        1 | func f( {}
          |        `- error: expected ')' to end parameter clause
        2 |\u{20}

        """, "annotated source")
}

private func swlTestBasicFormat(_ t: Tests) {
    t.section("SwiftBasicFormat")
    t.equal(swlTestTree("struct S{let x:Int=1+2;func f()->Int{return x}}").formatted().description, """
        struct S {
            let x: Int = 1 + 2;
            func f() -> Int {
                return x
            }
        }
        """, "formatted")
    let decl = DeclSyntax(VariableDeclSyntax(
        bindingSpecifier: .keyword(.let),
        bindings: [PatternBindingSyntax(
            pattern: IdentifierPatternSyntax(identifier: .identifier("a")),
            initializer: InitializerClauseSyntax(value: IntegerLiteralExprSyntax(literal: .integerLiteral("1"))))]))
    t.equal(decl.formatted().description, "let a = 1", "synthesized node")
    t.equal(swlTestTree("a\nb").indented(by: .spaces(2), indentFirstLine: true).description, "  a\n  b", "indented")
    t.equal(BasicFormat.inferIndentation(of: swlTestTree("class A {\n  func f() {\n    g()\n  }\n}\n"))?.description ?? "",
            "  ", "inferred indentation")
}

private func swlTestFind(_ tree: some SyntaxProtocol, _ name: String) -> TokenSyntax? {
    tree.tokens(viewMode: .sourceAccurate).reversed().first { $0.text == name }
}

private func swlTestLookup(_ t: Tests) {
    t.section("SwiftLexicalLookup")
    let tree = swlTestTree("""
        struct Box<T> {
          var a = 0
          func f(a: T, b: Int) {
            let c = 1
            guard let d = g() else { return }
            for e in 0..<b { use(e) }
            struct Local {}
          }
        }
        """)
    guard let use = swlTestFind(tree, "use") else { return t.check(false, "find the lookup position") }
    func names(_ name: String?) -> String {
        let token = name.map { TokenSyntax.identifier($0) }
        return withExtendedLifetime(token) {  // an Identifier doesn't retain its token's arena
            use.lookup(token.flatMap { Identifier($0) }).flatMap(\.names).map(\.debugDescription).joined(separator: "; ")
        }
    }
    t.equal(names("e"), "identifier: e at: 6:9", "for pattern")
    t.equal(names("d"), "identifier: d at: 5:15 after: 5:23", "guard introduces into the parent scope")
    t.equal(names("a"), "identifier: a at: 3:10", "parameter")
    t.equal(names("T"), "identifier: T at: 1:12", "generic parameter")
    t.equal(names("Local"), "declaration: Local at: 7:12", "local type")
    t.equal(names("Box"), "", "top-level names are left to the caller")
    t.equal(names("missing"), "", "unknown name")

    // Stops at the function boundary: a list of node types compared by metatype.
    let loops = swlTestTree("""
        one: while x {
          func f() {
            two: while y { three: while z { inner } }
          }
          outer
        }
        """)
    func labels(_ name: String) -> String {
        swlTestFind(loops, name)?.lookupLabeledStmts().map(\.label.text).joined(separator: " ") ?? "not found"
    }
    t.equal(labels("inner"), "three two", "labels stop at the function")
    t.equal(labels("outer"), "one", "labels outside it")
    let group = tree.statements.first?.item.as(DeclGroupSyntaxType.self)
    t.equal(group?.memberBlock.members.count ?? 0, 2, "DeclGroupSyntaxType getter")
    var renamed = tree.statements.first?.item.as(NominalTypeDeclSyntax.self)
    renamed?.name = .identifier("Crate")
    t.equal(renamed?.name.text ?? "", "Crate", "NominalTypeDeclSyntax setter")
    let invalid = DeclName.invalid(nonIdentifier: .binaryOperator("+"), macro: nil, arguments: nil)
    t.equal(invalid.debugDescription, "''<?binaryOperator(\"+\")?>''", "DeclName prints a token kind")
}
