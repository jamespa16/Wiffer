#!/usr/bin/env python3
"""Applies the Embedded-Swift patches to vendor/swift-syntax. Each one is listed,
with its reason, in vendor/swift-syntax/PATCHES.md (same numbers). Run after
tools/swallow/vendor.sh re-vendors the sources.

Idempotent: a second run changes nothing. Exits with an error, naming the file,
when upstream's text no longer matches a patch."""
import re, sys, pathlib

root = pathlib.Path(__file__).resolve().parents[2] / "vendor/swift-syntax/Sources"
GUARD, END = "#if !hasFeature(Embedded)\n", "#endif\n"

def fail(rel, what):
    sys.exit(f"patch_swift_syntax.py: {rel}: no longer matches: {what.strip()[:120]!r}")

def edit(rel, fn):
    p = root / rel
    if not p.exists():
        fail(rel, "(file is missing)")
    s = p.read_text()
    t = fn(s)
    if t != s:
        p.write_text(t); print("patched", rel)

def replaced(rel, s, old, new):
    """s with every `old` replaced by `new`; already-patched places are left alone."""
    if new in old:
        if old not in s and new not in s:
            fail(rel, old)
        return s.replace(old, new)
    parts = s.split(new)
    if not any(old in part for part in parts):
        if len(parts) == 1:
            fail(rel, old)
        return s
    return new.join(part.replace(old, new) for part in parts)

def sub(rel, *pairs):
    def f(s):
        for old, new in pairs:
            s = replaced(rel, s, old, new)
        return s
    edit(rel, f)

def guard(rel, *blocks):
    """Put each block of whole lines under #if !hasFeature(Embedded)."""
    sub(rel, *((b, GUARD + b + END) for b in blocks))

def wrap_blocks(rel, start_re, last):
    """Guard each block from a line matching start_re (and the @available lines
    above it) through the first following line equal to `last`."""
    start_re = re.compile(start_re)
    def f(s):
        lines, out, i, seen = s.splitlines(True), [], 0, 0
        while i < len(lines):
            if not start_re.match(lines[i]):
                out.append(lines[i]); i += 1
                continue
            seen += 1
            k = len(out)
            while k and out[k - 1].lstrip().startswith("@available"):
                k -= 1
            j = lines.index(last, i)
            if k and out[k - 1] == GUARD:
                out += lines[i:j + 1]
            else:
                out[k:] = [GUARD] + out[k:] + lines[i:j + 1] + [END]
            i = j + 1
        if not seen:
            fail(rel, start_re.pattern)
        return "".join(out)
    edit(rel, f)

# 1. One module, no C: drop every import of a vendored module and of the C shims
# (lib/swallow/swl_cshims.swift replaces those), and rename the files whose base
# name another module also uses (swiftc wants unique names within a module).
MODULES = ("SwiftSyntax|SwiftSyntaxBuilder|SwiftParser|SwiftOperators|SwiftDiagnostics|SwiftBasicFormat|"
           "SwiftParserDiagnostics|SwiftIfConfig|SwiftLexicalLookup|_SwiftSyntaxCShims")
IMPORT = re.compile(r"^[ \t]*(?:@\w+(?:\([\w, ]*\))?[ \t]+)*(?:(?:private|fileprivate|internal|package|public)[ \t]+)?"
                    r"import (?:" + MODULES + r")[ \t]*\n", re.M)
SHIM_IF = re.compile(r"^#if RESILIENT_LIBRARIES\n@_implementationOnly private import _SwiftSyntaxCShims\n"
                     r"#else\nprivate import _SwiftSyntaxCShims\n#endif\n", re.M)
for p in sorted(root.rglob("*.swift")):
    edit(p.relative_to(root), lambda s: IMPORT.sub("", SHIM_IF.sub("", s)))
    left = re.search(r"^[^/\n]*\bimport (" + MODULES + r")\b.*", p.read_text(), re.M)
    if left:
        fail(p.relative_to(root), left.group(0))
for old, new in [("SwiftParser/MemoryLayout.swift", "SwiftParser/ParserMemoryLayout.swift"),
                 ("SwiftDiagnostics/Convenience.swift", "SwiftDiagnostics/DiagnosticConvenience.swift"),
                 ("SwiftParserDiagnostics/Utils.swift", "SwiftParserDiagnostics/ParserDiagnosticsUtils.swift")]:
    if (root / old).exists():
        (root / old).replace(root / new); print("renamed", old)
    elif not (root / new).exists():
        fail(old, "(file is missing)")

# 2. Names that clash or go ambiguous once everything is one module.
sub("SwiftParser/Specifiers.swift", ("SwiftSyntax.RawSyntaxArena", "RawSyntaxArena"))
sub("SwiftParserDiagnostics/LexerDiagnosticMessages.swift",
    ("extension SwiftSyntax.TokenDiagnostic {", "extension TokenDiagnostic {"))
sub("SwiftParserDiagnostics/ParseDiagnosticsGenerator.swift",
    ("SwiftSyntax.TokenDiagnostic.Severity", "TokenDiagnostic.Severity"))
sub("SwiftIfConfig/IfConfigDiagnostic.swift",
    ("SwiftDiagnostics.DiagnosticSeverity", "DiagnosticSeverity"))
# SwiftSyntax's own precondition/assert differ in signature from the stdlib's, so
# in one module the calls are ambiguous: prefer the stdlib's when both fit.
def assert_swift(s):
    if "@_transparent\npublic func " not in s and "@_transparent @_disfavoredOverload\n" not in s:
        fail("SwiftSyntax/Assert.swift", "@_transparent")
    return re.sub(r"^@_transparent\n", "@_transparent @_disfavoredOverload\n", s, flags=re.M)
edit("SwiftSyntax/Assert.swift", assert_swift)
# SwiftParser's internal token set `Operator` vs SwiftOperators' public struct.
sub("SwiftParser/TokenSpecSet.swift", ("enum Operator: TokenSpecSet {", "enum OperatorTokenSpecSet: TokenSpecSet {"))
sub("SwiftParser/Names.swift", ("anyIn: Operator.self", "anyIn: OperatorTokenSpecSet.self"),
    ("return Operator(lexeme:", "return OperatorTokenSpecSet(lexeme:"))
sub("SwiftParser/Declarations.swift", ("anyIn: Operator.self", "anyIn: OperatorTokenSpecSet.self"))
# Declared, with the same meaning, in SwiftSyntax/Trivia.swift too.
guard("SwiftBasicFormat/Trivia+FormatExtensions.swift", """  var startsWithNewline: Bool {
    guard let first = self.first else {
      return false
    }
    return first.isNewline
  }
""")

# 3. Mirror / CustomReflectable do not exist in Embedded Swift.
for rel in ["SwiftSyntax/TokenSyntax.swift", "SwiftSyntax/TokenSequence.swift", "SwiftSyntax/Raw/RawSyntax.swift"]:
    wrap_blocks(rel, r"^extension \w+: CustomReflectable \{", "}\n")
sub("SwiftSyntax/SyntaxProtocol.swift",
    ("TextOutputStreamable, CustomReflectable, Sendable", "TextOutputStreamable, Sendable"))
guard("SwiftSyntax/SyntaxProtocol.swift", """  public var customMirror: Mirror {
    // Suppress printing of children when doing `po node` in the debugger.
    // `debugDescription` already prints them in a nicer way.
    return Mirror(self, children: [:])
  }
""")

# 4. Codable does not exist in Embedded Swift.
sub("SwiftSyntax/SourceLocation.swift", ("Hashable, Codable, Sendable", "Hashable, Sendable"))
sub("SwiftIfConfig/VersionTuple.swift", ("VersionTuple: Sendable, Codable {", "VersionTuple: Sendable {"))
sub("SwiftIfConfig/BuildConfiguration.swift", ("enum Endianness: String, Codable {", "enum Endianness: String {"))
sub("SwiftIfConfig/StaticBuildConfiguration.swift",
    ("struct StaticBuildConfiguration: Codable {", "struct StaticBuildConfiguration {"))

# 5. Key paths where a closure does. (Embedded has key paths at this snapshot, but
# these are on the parser's hot paths and predate that.)
sub("SwiftParser/TokenConsumer.swift", ("allCases.map(\\.spec)", "allCases.map { $0.spec }"))
sub("SwiftParser/Recovery.swift", ("allCases.map(\\.spec)", "allCases.map { $0.spec }"),
    ("allCases.allSatisfy(\\.spec.allowAtStartOfLine)", "allCases.allSatisfy { $0.spec.allowAtStartOfLine }"))

# 6. Casts to a protocol existential (`as? SomeSyntaxProtocol`) and `SyntaxProtocol`
# existentials passed to generic code are rejected in Embedded.
for rel in ["SwiftSyntax/generated/SyntaxTraits.swift", "SwiftSyntax/generated/SyntaxBaseNodes.swift"]:
    wrap_blocks(rel, r"^  public func (asProtocol|isProtocol)\(_: (?!SyntaxProtocol\b)\w+\.Protocol\)", "  }\n")
guard("SwiftSyntax/Syntax.swift", """  public func asProtocol(_: SyntaxProtocol.Protocol) -> SyntaxProtocol {
    return self.raw.kind.syntaxNodeType.init(self)!
  }
""")
sub("SwiftSyntax/SyntaxProtocol.swift",
    ("if let mark, self.id == mark.id {", "if let mark, self.id == mark._syntaxNode.id {"))
guard("SwiftSyntax/SourceLocation.swift",
      """  @available(*, deprecated, message: "Use init(fileName:tree:) instead")
  public convenience init(file: String, tree: SyntaxProtocol) {
    self.init(fileName: file, tree: tree)
  }
""")
def from_protocol(s):
    rel = "SwiftSyntax/generated/SyntaxBaseNodes.swift"
    s, n = re.subn(r"(  public init\(fromProtocol syntax: __shared \w+\) \{\n(?:    //.*\n)*    self = )"
                   r"(?:Syntax\(syntax\)|syntax\._syntaxNode)\.cast", r"\1syntax._syntaxNode.cast", s)
    if n != 5:
        fail(rel, f"5 init(fromProtocol:) (found {n})")
    return s
edit("SwiftSyntax/generated/SyntaxBaseNodes.swift", from_protocol)
# The two casts the diagnostics rely on, by node kind instead.
sub("SwiftParserDiagnostics/ParseDiagnosticsGenerator.swift",
    ("return $0.isProtocol(TypeSyntaxProtocol.self)", "return $0.is(TypeSyntax.self)"),
    ("MissingConditionInStatement(node: node)", "MissingConditionInStatement(node: Syntax(node))"),
    ("MissingExpressionInStatement(node: node)", "MissingExpressionInStatement(node: Syntax(node))"))
sub("SwiftParserDiagnostics/ParserDiagnosticMessages.swift", ("  let node: SyntaxProtocol\n", "  let node: Syntax\n"))
traits = (root / "SwiftSyntax/generated/SyntaxTraits.swift").read_text()
missing = re.findall(r"^extension (\w+): (?:\w+, )*MissingNodeSyntax\b", traits, re.M)
if len(missing) != 6:
    fail("SwiftSyntax/generated/SyntaxTraits.swift", f"6 MissingNodeSyntax nodes (found {missing})")
sub("SwiftParserDiagnostics/MissingNodesError.swift",
    ("if let missing = node.asProtocol(MissingNodeSyntax.self) {", "if let placeholder = node.missingNodePlaceholder {"),
    ("return FixIt.MultiNodeChange.makePresent(missing.placeholder)", "return FixIt.MultiNodeChange.makePresent(placeholder)"),
    ("// MARK: - Generate Error\n", """// MARK: - Generate Error

extension Syntax {
  /// `asProtocol(MissingNodeSyntax.self)?.placeholder`, by node type: Embedded
  /// Swift can't cast to a protocol.
  fileprivate var missingNodePlaceholder: TokenSyntax? {
""" + "".join(f"    if let node = self.as({n}.self) {{ return node.placeholder }}\n" for n in missing) + """    return nil
  }
}
"""))

# 7. Type and case names. `"\\(self)"` of a metatype or a plain enum, and
# `type(of:)`, print "(cannot print value in embedded Swift)": MessageIDs spell the
# names out instead.
def message_ids(rel, count):
    PROTOS = "ParserError|ParserNote|ParserFixIt|TokenError|TokenWarning"
    DECL = re.compile(r"^public struct (\w+)(<Node: SyntaxProtocol>)?: (?:" + PROTOS + r") \{\n(  public static var messageTypeName)?", re.M)
    def name(m):
        if m.group(3):
            return m.group(0)
        if m.group(2):
            return m.group(0) + f"""  public static var messageTypeName: String {{
    if Node.self == TokenSyntax.self {{ return "{m.group(1)}<TokenSyntax>" }}
    if Node.self == UnexpectedNodesSyntax.self {{ return "{m.group(1)}<UnexpectedNodesSyntax>" }}
    return "{m.group(1)}"
  }}

"""
        return m.group(0) + f'  public static var messageTypeName: String {{ "{m.group(1)}" }}\n\n'
    def f(s):
        if len(DECL.findall(s)) != count:
            fail(rel, f"{count} message types (found {len(DECL.findall(s))})")
        s = DECL.sub(name, s)
        def proto(m):
            return m.group(1) + "  /// The type's name, for the message ID.\n  static var messageTypeName: String { get }\n}\n"
        s = re.sub(r"(^public protocol (?:" + PROTOS + r"): \w+ \{\n)\}\n", proto, s, flags=re.M)
        return s.replace('domain: diagnosticDomain, id: "\\(self)")', "domain: diagnosticDomain, id: messageTypeName)")
    edit(rel, f)
message_ids("SwiftParserDiagnostics/ParserDiagnosticMessages.swift", 36)
message_ids("SwiftParserDiagnostics/MissingNodesError.swift", 3)
message_ids("SwiftParserDiagnostics/LexerDiagnosticMessages.swift", 5)
def static_messages(s):
    for t in ["StaticParserError", "StaticParserNote", "StaticParserFixIt"]:
        old = 'id: "\\(type(of: self)).\\(messageID)"'
        new = f'id: "{t}.\\(messageID)"'
        head, sep, tail = s.partition(f"public struct {t}: ")
        if not sep or not (old in tail or new in tail):
            fail("SwiftParserDiagnostics/ParserDiagnosticMessages.swift", old)
        if new not in tail:
            tail = tail.replace(old, new, 1)
        s = head + sep + tail
    return s
edit("SwiftParserDiagnostics/ParserDiagnosticMessages.swift", static_messages)
def lexer_enums(s):
    rel = "SwiftParserDiagnostics/LexerDiagnosticMessages.swift"
    for t in ["StaticTokenError", "StaticTokenWarning"]:
        m = re.search(r"^public enum " + t + r": String, DiagnosticMessage \{\n.*?^\}\n", s, re.M | re.S)
        if not m:
            fail(rel, t)
        body = m.group(0)
        old = 'id: "\\(type(of: self)).\\(self)")'
        if old not in body:
            if "caseName" not in body:
                fail(rel, old)
            continue
        cases = re.findall(r"^  case (\w+) =", body, re.M)
        names = "".join(f'    case .{c}: return "{c}"\n' for c in cases)
        body = body.replace(old, f'id: "{t}.\\(caseName)")')
        body = body[:-2] + f"\n  private var caseName: String {{\n    switch self {{\n{names}    }}\n  }}\n}}\n"
        s = s[:m.start()] + body + s[m.end():]
    return s
edit("SwiftParserDiagnostics/LexerDiagnosticMessages.swift", lexer_enums)
sub("SwiftOperators/OperatorError+Diagnostics.swift",
    ('    MessageID(domain: "SwiftOperators", id: "\\(self)")\n', """    let caseName: String
    switch self {
    case .groupAlreadyExists: caseName = "groupAlreadyExists"
    case .missingGroup: caseName = "missingGroup"
    case .operatorAlreadyExists: caseName = "operatorAlreadyExists"
    case .missingOperator: caseName = "missingOperator"
    case .incomparableOperators: caseName = "incomparableOperators"
    }
    return MessageID(domain: "SwiftOperators", id: caseName)
"""),
    ("\\(existing.kind) operator", "\\(existing.kind.rawValue) operator"))
sub("SwiftOperators/OperatorTable+Folding.swift",
    ("throw again after \\(origFatalError)", "throw again after \\(origFatalError.message)"))
sub("SwiftIfConfig/ConfiguredRegions.swift", (" = \\(state)\"", " = \\(state.caseName)\""))
sub("SwiftIfConfig/IfConfigRegionState.swift", ("  case active\n\n  /// Evaluate", """  case active

  /// The case's name (`"\\(self)"` can't print it).
  var caseName: String {
    switch self {
    case .unparsed: return "unparsed"
    case .inactive: return "inactive"
    case .active: return "active"
    }
  }

  /// Evaluate"""))
sub("SwiftDiagnostics/Note.swift",
    ('return "\\(location): \\(message)"', 'return "\\(location.line):\\(location.column): \\(message)"'))

# 8. Errors as diagnostics: casts `any Error` to `any DiagnosticMessage` and prints
# by reflection. lib/swallow/swl_vendor_support.swift has the Embedded version.
rel = "SwiftDiagnostics/Diagnostic.swift"
wrap_blocks(rel, r"^private struct DiagnosticFromError: DiagnosticMessage \{", "}\n")
wrap_blocks(rel, r"^extension Error \{", "}\n")
sub("SwiftIfConfig/VersionTuple+Parsing.swift",
    ("error.asDiagnostics(at: versionSyntax)", "swlDiagnostics(for: error, at: versionSyntax)"))
sub("SwiftIfConfig/IfConfigEvaluation.swift",
    ("error.asDiagnostics(at: node)", "swlDiagnostics(for: error, at: node)"),
    ("error.asDiagnostics(at: condition)", "swlDiagnostics(for: error, at: condition)"))

# 9. An open method can't be generic in Embedded: take the type-erased node.
sub("SwiftBasicFormat/BasicFormat.swift",
    ("open func requiresIndent(_ node: some SyntaxProtocol) -> Bool {", "open func requiresIndent(_ node: Syntax) -> Bool {"))

# 10. Every `some BuildConfiguration` (or generic over one) is `any
# BuildConfiguration`. The evaluator wraps its configuration in a generic adaptor
# and recurses, so specializing it never ends; and an existential can't be passed
# to a generic parameter.
for p in sorted((root / "SwiftIfConfig").glob("*.swift")):
    edit(p.relative_to(root), lambda s: s.replace("configuration: some BuildConfiguration", "configuration: any BuildConfiguration"))
sub("SwiftIfConfig/IfConfigEvaluation.swift",
    ("struct CanImportSuppressingBuildConfiguration<Other: BuildConfiguration>: BuildConfiguration {\n  var other: Other\n",
     "struct CanImportSuppressingBuildConfiguration: BuildConfiguration {\n  var other: any BuildConfiguration\n"))
sub("SwiftIfConfig/ConfiguredRegions.swift",
    ("class ConfiguredRegionVisitor<Configuration: BuildConfiguration>: SyntaxVisitor {\n  let configuration: Configuration\n",
     "class ConfiguredRegionVisitor: SyntaxVisitor {\n  let configuration: any BuildConfiguration\n"),
    ("  init(configuration: Configuration) {\n", "  init(configuration: any BuildConfiguration) {\n"))

# 11. In one module both SyntaxRewriter initializers are visible, so the implicit
# `super.init()` is ambiguous.
sub("SwiftBasicFormat/Indenter.swift",
    ("    self.shouldIndent = indentFirstLine\n  }\n",
     "    self.shouldIndent = indentFirstLine\n    super.init(viewMode: .sourceAccurate)\n  }\n"))
sub("SwiftIfConfig/ActiveSyntaxRewriter.swift",
    ("    self.retainFeatureCheckIfConfigs = retainFeatureCheckIfConfigs\n  }\n",
     "    self.retainFeatureCheckIfConfigs = retainFeatureCheckIfConfigs\n    super.init(viewMode: .sourceAccurate)\n  }\n"))

# 12. An extension method can't be called on an existential: a protocol requirement
# (still with that default implementation) can.
sub("SwiftDiagnostics/DiagnosticDecorators/DiagnosticDecorator.swift",
    ("""  func decorateHighlight(_ highlight: String) -> (highlightedSourceCode: String, additionalHighlightedLine: String?)
}
""", """  func decorateHighlight(_ highlight: String) -> (highlightedSourceCode: String, additionalHighlightedLine: String?)

  func decorateDiagnosticMessage(_ diagnosticMessage: DiagnosticMessage) -> String
}
"""))

# 13. Implicit array conversions ([T] to [T?], unlabelled to labelled tuples) are
# dynamic casts.
sub("SwiftIfConfig/ConfiguredRegions.swift",
    ("  var regions: [(IfConfigClauseSyntax, IfConfigRegionState)] = []\n",
     "  var regions: [(ifClause: IfConfigClauseSyntax, state: IfConfigRegionState)] = []\n"))
sub("SwiftParserDiagnostics/ParseDiagnosticsGenerator.swift",
    ("      correctNodes: missingTries,\n", "      correctNodes: missingTries.map { Optional($0) },\n"),
    (".specifiers.simpleSpecifiers ?? [],", ".specifiers.simpleSpecifiers.map { Optional($0) } ?? [],"))

# 14. SwiftLexicalLookup, without TypeLookup/ (not built: upstream's symbol table is
# still `fatalError("TODO")` at this snapshot). Its casts to a protocol become asProtocol(P.self), written
# out by node kind in lib/swallow/swl_syntax_casts.swift (generated here).
L = "SwiftLexicalLookup/"
CAST = re.compile(r"(\w+(?:\([\w.]+\))?)\.asProtocol\((?:\(any )?SyntaxProtocol\)?\.self\)\s*as([?!]) (?:any )?(\w+)")
def cast(m):
    node = m[1]
    if node.startswith("Syntax("):  # may wrap an existential, which can't be passed to init
        node = "_syntaxNode" if node == "Syntax(self)" else node[7:-1] + "._syntaxNode"
    return f"{node}.asProtocol({m[3]}.self)" + ("!" if m[2] == "!" else "")
for name, count in [("LookupName", 6), ("LookupResult", 1), ("QualifiedLookup/DeclGroupLookup", 1),
                    ("Scopes/GenericParameterScopeSyntax", 1), ("Scopes/ScopeImplementations", 3),
                    ("Scopes/SequentialScopeSyntax", 1)]:
    def casts(s):
        t, n = CAST.subn(cast, s)
        if n not in (0, count) or t.count(".asProtocol(") < count:
            fail(L + name, f"{count} casts to a protocol (found {n})")
        return t
    edit(L + name + ".swift", casts)
# Existentials passed to generic code, as in 6.
sub(L + "LookupName.swift", ("switch Syntax(syntax).as(", "switch syntax._syntaxNode.as("),
    ("Syntax(identifiable)", "identifiable._syntaxNode"), ("Syntax(namedDecl)", "namedDecl._syntaxNode"),
    ("tree: syntax.root", "tree: syntax._syntaxNode.root"))
sub(L + "LookupResult.swift", ("Syntax(scope)", "scope._syntaxNode"))
sub(L + "Scopes/ScopeImplementations.swift", ("lookedUpScope.as(IfExpr", "lookedUpScope._syntaxNode.as(IfExpr"),
    ("lookedUpScope.id", "lookedUpScope._syntaxNode.id"))
sub(L + "Scopes/SequentialScopeSyntax.swift", ("namedDecl.endPosition", "namedDecl._syntaxNode.endPosition"))
sub(L + "Scopes/ScopeSyntax.swift", ("parentScope?.is(", "parentScope?._syntaxNode.is("),
    ("parentScope?.as(", "parentScope?._syntaxNode.as("),
    ("  var scopeDebugName: String { get }\n",
     "  var scopeDebugName: String { get }\n  var scopeDebugDescription: String { get }\n"))
sub(L + "SimpleLookupQueries.swift", ("currentSyntax.is($0)", "currentSyntax.kind.syntaxNodeType == $0"))
# Key paths rooted in an existential or a protocol: closures.
for name, proto in [("DeclGroupLookup", "any DeclGroupSyntax"), ("NominalTypeDeclSyntax", "any NominalTypeDeclSyntaxProtocol")]:
    rel = L + "QualifiedLookup/" + name + ".swift"
    def props(s):
        s = re.sub(r"_getGroupProp\(\\\.(\w+)\)", r"_getGroupProp { $0.\1 }", s)
        s = re.sub(r"_setGroupProp\(\\\.(\w+), newValue: newValue\)", r"_setGroupProp { $0.\1 = newValue }", s)
        return s
    edit(rel, props)
    root_type = f"({proto})" if name == "DeclGroupLookup" else proto
    sub(rel, (f"(_ prop: KeyPath<{root_type}, T>)", f"(_ prop: ({proto}) -> T)"),
        (f"_setGroupProp<T>(\n    _ keyPath: WritableKeyPath<{root_type}, T>,\n    newValue: T\n  )",
         f"_setGroupProp(_ update: (inout {proto}) -> Void)"),
        ("declGroup[keyPath: prop]", "prop(declGroup)"), ("box[keyPath: keyPath] = newValue", "update(&box)"))
sub(L + "QualifiedLookup/DeclGroupLookup.swift", ("SwiftSyntax.SyntaxNodeStructure", "SyntaxNodeStructure"),
    ("    self.with(\\.memberBlock, MemberBlockSyntax(members: [])).trimmedDescription\n",
     "    var copy = self\n    copy.memberBlock = MemberBlockSyntax(members: [])\n    return copy.trimmedDescription\n"))

# Placeholders, as in 7: a syntax kind in trap messages, a token kind.
for name in ["DeclGroupLookup", "TypeDeclSyntax", "NominalTypeDeclSyntax", "ValueDeclSyntax"]:
    sub(L + "QualifiedLookup/" + name + ".swift", ("\\(_syntaxNode.kind)", "\\(_syntaxNode.kind.syntaxNodeTypeName)"))
sub(L + "QualifiedLookup/NominalTypeDeclSyntax.swift", ("kind '\\(kind)'", "kind '\\(kind.syntaxNodeTypeName)'"))
sub(L + "QualifiedLookup/DeclName.swift", ("<?\\(nonIdentifier)?>", "<?\\(nonIdentifier.debugDescription)?>"))

# asProtocol(P.self) for the protocols SwiftLexicalLookup casts to: which nodes
# conform is read from the sources.
def syntax_casts():
    wanted = ["NamedDeclSyntax", "IdentifiableSyntax", "ScopeSyntax", "LookInMembersScopeSyntax",
              "WithGenericParametersScopeSyntax", "CanInterleaveResultsLaterScopeSyntax", "IntroducingToSequentialParentScopeSyntax"]
    text = "\n".join(p.read_text() for p in [root / "SwiftSyntax/generated/SyntaxTraits.swift",
                                             *sorted((root / "SwiftLexicalLookup").rglob("*.swift"))])
    case_of = {t: c for c, t in re.findall(r"^  case (\w+)\((\w+)\)$",
                                           (root / "SwiftSyntax/generated/SyntaxEnum.swift").read_text(), re.M)}
    inherits = {}
    for m in re.finditer(r"^(?:@_spi\(\w+\) )?(?:public )?(?:protocol|extension) (\w+)\s*: ([\w, ]+?)\s*\{", text, re.M):
        inherits.setdefault(m[1], set()).update(x.strip() for x in m[2].split(","))
    def conforms(t, proto):
        return t == proto or any(conforms(u, proto) for u in inherits.get(t, ()))
    out = ["// Generated by tools/swallow/patch_swift_syntax.py: do not edit.",
           "// swift-syntax's asProtocol(_:), which casts to a protocol (Embedded Swift can't),",
           "// by node kind instead, for the protocols the vendored sources cast to.", "",
           "extension SyntaxProtocol {"]
    for w in wanted:
        nodes = sorted(c for t, c in case_of.items() if conforms(t, w))
        if not nodes:
            fail("SwiftLexicalLookup", f"no node conforms to {w}")
        out += [f"    func asProtocol(_: (any {w}).Type) -> (any {w})? {{",
                "        switch _syntaxNode.as(SyntaxEnum.self) {",
                *(f"        case .{c}(let node): return node" for c in nodes),
                "        default: return nil", "        }", "    }", ""]
    out[-1] = "}"
    return "\n".join(out) + "\n"
casts_file = root.parents[2] / "lib/swallow/swl_syntax_casts.swift"
if not casts_file.exists() or casts_file.read_text() != syntax_casts():
    casts_file.write_text(syntax_casts()); print("generated", casts_file.name)

# 15. Limits on the parser's recursion and work. lib/swallow/swl_parser_limits.swift
# has the counting, and says why; these are the fields and the calls to it. Every
# cycle in the parser's call graph has to pass one of these functions.
sub("SwiftParser/Parser.swift",
    ("  var nestingLevel: Int = 0\n",
     "  var nestingLevel: Int = 0\n\n"
     "  /// What was left of the file when a limit was passed.\n"
     "  var skippedTokens: [RawSyntax] = []\n"),
    ("    self.lexemes = Lexer.tokenize(\n",
     "    self.lookaheadTrackerOwner.lookaheadTracker.pointee.maximumSteps = Self.maximumSteps(forSourceOf: input.count)\n"
     "    self.lookaheadTrackerOwner.lookaheadTracker.pointee.maximumRecursionLevel = self.maximumNestingLevel &* Self.recursionPerNestingLevel\n"
     "    self.lexemes = Lexer.tokenize(\n"),
    ("  private(set) var furthestOffset: Int = 0\n",
     "  private(set) var furthestOffset: Int = 0\n"
     "  private(set) var steps = 0\n"
     "  var maximumSteps = Int.max\n"
     "  /// Depth of the calls that count themselves (swl_parser_limits.swift), the\n"
     "  /// parser's and its lookahead's. Here because every lookahead copies the rest.\n"
     "  var recursionLevel = 0\n"
     "  var maximumRecursionLevel = Int.max\n"),
    ("    self.furthestOffset = max(furthestOffset, self.furthestOffset)\n",
     "    self.furthestOffset = max(furthestOffset, self.furthestOffset)\n"
     "    self.steps &+= 1\n"))
sub("SwiftParser/Lookahead.swift",
    ("  mutating func consumeIfConfigOfAttributes() -> Bool {\n",
     "  mutating func consumeIfConfigOfAttributes() -> Bool {\n    defer { leaveRecursion() }\n"
     "    guard enterRecursion() else { return false }\n"))
sub("SwiftParser/TopLevel.swift",
    ("    var extraneousTokens = [RawSyntax]()\n",
     "    var extraneousTokens = self.skippedTokens\n    self.skippedTokens = []\n"),
    ("    if nestingLevel > self.maximumNestingLevel && !self.at(.endOfFile) {\n",
     "    if (nestingLevel > self.maximumNestingLevel || self.isOverLimit) && !self.at(.endOfFile) {\n"),
    ("    return (\n      unexpected: RawUnexpectedNodesSyntax(self.consumeRemainingTokens(), arena: self.arena),\n",
     "    if !self.skippedTokens.isEmpty {\n"
     "      return (\n"
     "        unexpected: RawUnexpectedNodesSyntax(\n"
     "          elements: self.consumeRemainingTokens(),\n"
     "          isMaximumNestingLevelOverflow: true,\n"
     "          arena: self.arena\n"
     "        ),\n"
     "        endOfFileToken: self.consume(if: .endOfFile)!\n"
     "      )\n"
     "    }\n"
     "    return (\n      unexpected: RawUnexpectedNodesSyntax(self.consumeRemainingTokens(), arena: self.arena),\n"),
    ("  ) -> RawCodeBlockItemSyntax? {\n    let startToken = self.currentToken\n",
     "  ) -> RawCodeBlockItemSyntax? {\n    self.countRecursion()\n    defer { self.leaveRecursion() }\n"
     "    let startToken = self.currentToken\n"))
ENTER = "    self.enterRecursion()\n    defer { self.leaveRecursion() }\n"
sub("SwiftParser/Declarations.swift",
    ("RawMemberBlockItemSyntax? {\n    let startToken = self.currentToken\n",
     "RawMemberBlockItemSyntax? {\n    self.countRecursion()\n    defer { self.leaveRecursion() }\n"
     "    let startToken = self.currentToken\n"),
    ("    var subparser = self.lookahead()\n\n    let (hasAttribute, hasModifier) = subparser.skipAttributesAndModifiers()\n",
     "    var subparser = self.lookahead()\n    defer { subparser.leaveRecursion() }\n    guard subparser.enterRecursion() else { return false }\n\n"
     "    let (hasAttribute, hasModifier) = subparser.skipAttributesAndModifiers()\n"))
sub("SwiftParser/Attributes.swift",
    ("    var (unexpectedBeforeAtSign, atSign) = self.expect(.atSign)\n",
     "    var (unexpectedBeforeAtSign, atSign) = self.expect(.atSign)\n" + ENTER))
def enter_after(rel, *heads):
    sub(rel, *((h, h + ENTER) for h in heads))
enter_after("SwiftParser/Expressions.swift",
    "  mutating func parseSequenceExpressionOperator(\n    flavor: ExprFlavor,\n    pattern: PatternContext\n"
    "  ) -> (operator: RawExprSyntax, rhs: RawExprSyntax?)? {\n",
    "  mutating func parseSequenceExpressionElement(\n    flavor: ExprFlavor,\n    pattern: PatternContext = .none\n"
    "  ) -> RawExprSyntax {\n",
    "  mutating func parseUnaryExpression(\n    flavor: ExprFlavor,\n    pattern: PatternContext = .none\n"
    "  ) -> RawExprSyntax {\n",
    "    let (unexpectedBeforeIfKeyword, ifKeyword) = self.eat(ifHandle)\n")
enter_after("SwiftParser/Patterns.swift",
    "  mutating func parsePattern() -> RawPatternSyntax {\n",
    "  mutating func parseMatchingPattern(context: PatternContext) -> RawPatternSyntax {\n")
enter_after("SwiftParser/Types.swift",
    "  mutating func parseTypeScalar(misplacedSpecifiers: [RawTokenSyntax] = []) -> RawTypeSyntax {\n")
LOOK = "    defer { leaveRecursion() }\n    guard enterRecursion() else { return false }\n"
sub("SwiftParser/Patterns.swift", ("  mutating func canParsePattern() -> Bool {\n", "  mutating func canParsePattern() -> Bool {\n" + LOOK))
sub("SwiftParser/Types.swift", ("  mutating func canParseTypeScalar() -> Bool {\n", "  mutating func canParseTypeScalar() -> Bool {\n" + LOOK))
# One pass over the element type instead of two at each level: `[[[[` took time
# exponential in its depth, for array literals too (is `[[[[1]]]]` a type?).
sub("SwiftParser/Types.swift",
    ("""    // Check to see if we have an InlineArray sugar type.
    do {
      var lookahead = self.lookahead()
      if lookahead.canParseInlineArrayTypeBody() {
        self = lookahead
        return true
      }
    }
    guard self.canParseType() else {
      return false
    }
    if self.consume(if: .colon) != nil {
""", """    // Check to see if we have an InlineArray sugar type.
    if self.at(.keyword(.repeat)) || withLookahead({ $0.canParseValueGenericArgument() }) {
      var lookahead = self.lookahead()
      if lookahead.canParseInlineArrayTypeBody() {
        self = lookahead
        return true
      }
      guard self.canParseType() else {
        return false
      }
    } else {
      // Both kinds start with a type: parse it once (PATCHES.md patch 15).
      guard self.canParseTypeScalar() else {
        return false
      }
      if self.consume(if: TokenSpec(.of, allowAtStartOfLine: false)) != nil {
        return self.canParseGenericArgument() && self.consume(if: .rightSquare) != nil
      }
      if self.atContextualPunctuator("...") {
        self.consumeAnyToken()
      }
    }
    if self.consume(if: .colon) != nil {
"""))
# 16. A file full of errors. Describing or fixing a missing token copies every node
# above it, and in a list of thousands of statements that is 100 KB a time: 260 KB
# of `func f(a: Int = ` took over 6 GB.
sub("SwiftParserDiagnostics/ParseDiagnosticsGenerator.swift",
    ("  private var suppressRemainingDiagnostics: Bool = false\n",
     "  private var suppressRemainingDiagnostics: Bool = false\n\n"
     "  /// Stop after this many.\n  private var maximumCount: Int = .max\n\n"
     "  /// These nodes are not looked at.\n  private var isIgnored: ((Syntax) -> Bool)? = nil\n"),
    ("    for tree: some SyntaxProtocol\n  ) -> [Diagnostic] {\n    let diagProducer = ParseDiagnosticsGenerator()\n",
     "    for tree: some SyntaxProtocol,\n    maximumCount: Int = .max,\n    ignoring isIgnored: ((Syntax) -> Bool)? = nil\n  ) -> [Diagnostic] {\n"
     "    let diagProducer = ParseDiagnosticsGenerator()\n    diagProducer.maximumCount = maximumCount\n    diagProducer.isIgnored = isIgnored\n"),
    ("    diagnostics.append(diagnostic)\n    self.handledNodes.append(contentsOf: handledNodes)\n",
     "    self.handledNodes.append(contentsOf: handledNodes)\n    if let isIgnored, isIgnored(diagnostic.node) { return }\n"
     "    diagnostics.append(diagnostic)\n"
     "    if diagnostics.count >= maximumCount { suppressRemainingDiagnostics = true }\n"),
    ("    if !node.hasError && !node.hasWarning {\n      return true\n    }\n    return handledNodes",
     "    if suppressRemainingDiagnostics || (!node.hasError && !node.hasWarning) {\n      return true\n    }\n"
     "    if let isIgnored, isIgnored(Syntax(node)) { return true }\n    return handledNodes"))
# 17. A Fix-It without changes traps. `a \x1d= b` got one: the character before `=`
# is no space, but the trivia before it has one.
sub("SwiftParserDiagnostics/LexerDiagnosticMessages.swift",
    ("      return [\n        FixIt(message: .insertWhitespace, changes: changes)\n      ]\n",
     "      if changes.isEmpty { return [] }\n      return [\n        FixIt(message: .insertWhitespace, changes: changes)\n      ]\n"))
# 18. Quadratic lexing, times what lookahead lexes again: every `“` without a `”`
# scanned the rest of its line, and every `<<<<<<< ` without an end the rest of the
# file. Both now stop at the next one like them, as editor placeholders do.
sub("SwiftParser/Lexer/Cursor.swift",
    ("        // If the character was incorrectly encoded, give up.\n        return nil\n",
     "        // If the character was incorrectly encoded, give up.\n        return nil\n"
     "      case .success(\"\\u{201C}\"):\n        return nil\n"),
    ("    while !restOfBuffer.isAtEndOfFile {\n      restOfBuffer.advance(while: { $0.value != terminatorStart })\n\n",
     "    let introducerStart = markerKind.introducer.first!\n"
     "    while !restOfBuffer.isAtEndOfFile {\n"
     "      restOfBuffer.advance(while: { $0.value != terminatorStart && $0.value != introducerStart })\n\n"
     "      if restOfBuffer.previous == \"\\n\" || restOfBuffer.previous == \"\\r\", restOfBuffer.starts(with: markerKind.introducer),\n"
     "        !restOfBuffer.starts(with: terminator)\n      {\n        return nil\n      }\n"))
# 19. Trees exponential in the source: recovery for `var @a(...) x` keeps the
# attributes and adds a copy with missing tokens, and `@abi(var @abi(var` nests that.
sub("SwiftParser/Parser.swift",
    ("  /// Creates a replicate of `syntax` with all tokens marked as missing.\n"
     "  func withAllTokensMarkedMissing<T: RawSyntaxNodeProtocol>(syntax: T) -> T {\n",
     "  /// Creates a replicate of `syntax` with all tokens marked as missing.\n"
     "  /// Nil if `syntax` is large: replicas in replicas double the tree at each level.\n"
     "  func withAllTokensMarkedMissing<T: RawSyntaxNodeProtocol>(syntax: T) -> T? {\n"
     "    if RawSyntax(syntax).totalNodes > 500 { return nil }\n"))
sub("SwiftParser/Declarations.swift",
    ("          attrs.attributes = withAllTokensMarkedMissing(syntax: recoveredAttributes)\n",
     "          attrs.attributes = withAllTokensMarkedMissing(syntax: recoveredAttributes) ?? attrs.attributes\n"))
sub("SwiftParser/Specifiers.swift",
    ("            type: self.withAllTokensMarkedMissing(syntax: type),\n",
     "            type: self.withAllTokensMarkedMissing(syntax: type) ?? RawTypeSyntax(RawMissingTypeSyntax(arena: self.arena)),\n"))
# 15, also: recovery looks along the whole line, in a loop that calls nothing with
# a limit.
sub("SwiftParser/Recovery.swift",
    ("    while !self.at(.endOfFile) {\n      if !shouldSkipOverNewlines, self.atStartOfLine {\n",
     "    while !self.at(.endOfFile), !self.lexemes.lookaheadTracker.pointee.isOverLimit {\n"
     "      if !shouldSkipOverNewlines, self.atStartOfLine {\n"),
    ("          while !lookahead.at(.endOfFile), !lookahead.currentToken.isAtStartOfLine {\n",
     "          while !lookahead.at(.endOfFile), !lookahead.currentToken.isAtStartOfLine,\n"
     "            !lookahead.lexemes.lookaheadTracker.pointee.isOverLimit\n          {\n"))
# 20. `lowerThan` of an operator's group was taken for `higherThan`, and relations of
# both kinds were never put together. swiftc has its own implementation.
sub("SwiftOperators/PrecedenceGraph.swift",
    (
     "    if startGroupName == endGroupName {\n"
     "      return .unrelated\n"
     "    }\n"
     "\n"
     "    // Walk all of the relationships from the end down, then from the beginning\n"
     "    // up, to determine whether there is a relation between the two groups.\n"
     "    return try searchRelationships(\n"
     "      initialGroupName: endGroupName,\n"
     "      initialSyntax: endSyntax,\n"
     "      targetGroupName: startGroupName,\n"
     "      direction: .lowerThan,\n"
     "      errorHandler: errorHandler\n"
     "    ) ?? searchRelationships(\n"
     "      initialGroupName: startGroupName,\n"
     "      initialSyntax: startSyntax,\n"
     "      targetGroupName: endGroupName,\n"
     "      direction: .higherThan,\n"
     "      errorHandler: errorHandler\n"
     "    ) ?? searchRelationships(\n"
     "      initialGroupName: startGroupName,\n"
     "      initialSyntax: startSyntax,\n"
     "      targetGroupName: endGroupName,\n"
     "      direction: .lowerThan,\n"
     "      errorHandler: errorHandler\n"
     "    ).map {\n"
     "      $0.flipped\n"
     "    } ?? searchRelationships(\n"
     "      initialGroupName: endGroupName,\n"
     "      initialSyntax: endSyntax,\n"
     "      targetGroupName: startGroupName,\n"
     "      direction: .higherThan,\n"
     "      errorHandler: errorHandler\n"
     "    ).map {\n"
     "      $0.flipped\n"
     "    } ?? .unrelated\n"
    ,
     "    if startGroupName == endGroupName {\n"
     "      return .unrelated\n"
     "    }\n"
     "    if try isAbove(startGroupName, endGroupName, syntax: startSyntax, errorHandler: errorHandler) {\n"
     "      return .higherThan\n"
     "    }\n"
     "    return try isAbove(endGroupName, startGroupName, syntax: endSyntax, errorHandler: errorHandler) ? .lowerThan : .unrelated\n"
     "  }\n"
     "\n"
     "  /// Whether one group is higher than another, by any mix of `higherThan` in the\n"
     "  /// upper group and `lowerThan` in the lower one.\n"
     "  private func isAbove(\n"
     "    _ upper: PrecedenceGroupName,\n"
     "    _ lower: PrecedenceGroupName,\n"
     "    syntax: Syntax,\n"
     "    errorHandler: OperatorErrorHandler\n"
     "  ) rethrows -> Bool {\n"
     "    var seen: Set<PrecedenceGroupName> = [upper]\n"
     "    var stack: [(PrecedenceGroupName, Syntax)] = [(upper, syntax)]\n"
     "    while let (name, syntax) = stack.popLast() {\n"
     "      guard let group = precedenceGroups[name] else {\n"
     "        try errorHandler(.missingGroup(name, referencedFrom: syntax))\n"
     "        continue\n"
     "      }\n"
     "      for relation in group.relations {\n"
     "        let relationSyntax: Syntax\n"
     "        if let known = relation.syntax {\n"
     "          relationSyntax = Syntax(known)\n"
     "        } else {\n"
     "          relationSyntax = Syntax(relation.synthesizedSyntax().precedenceGroups.first!.name)\n"
     "        }\n"
     "        if relation.kind == .lowerThan {\n"
     "          if precedenceGroups[relation.groupName] == nil {\n"
     "            try errorHandler(.missingGroup(relation.groupName, referencedFrom: relationSyntax))\n"
     "          }\n"
     "          continue\n"
     "        }\n"
     "        if relation.groupName == lower { return true }\n"
     "        if seen.insert(relation.groupName).inserted { stack.append((relation.groupName, relationSyntax)) }\n"
     "      }\n"
     "      for below in lowerGroups[name] ?? [] {\n"
     "        if below == lower { return true }\n"
     "        if seen.insert(below).inserted { stack.append((below, syntax)) }\n"
     "      }\n"
     "    }\n"
     "    return false\n"
    ),
    (
     "      precedenceGroups[group.name] = group\n"
    ,
     "      precedenceGroups[group.name] = group\n"
     "      for relation in group.relations where relation.kind == .lowerThan {\n"
     "        lowerGroups[relation.groupName, default: []].append(group.name)\n"
     "      }\n"
    ),
    (
     "  var precedenceGroups: [PrecedenceGroupName: PrecedenceGroup] = [:]\n"
    ,
     "  var precedenceGroups: [PrecedenceGroupName: PrecedenceGroup] = [:]\n"
     "  /// For each group, those that say `lowerThan` of it.\n"
     "  private var lowerGroups: [PrecedenceGroupName: [PrecedenceGroupName]] = [:]\n"
    ),
    (
     "  /// Search the precedence-group relationships, starting at the given\n"
     "  /// (fromGroup, fromSyntax) and following precedence groups in the\n"
     "  /// specified direction.\n"
     "  private func searchRelationships(\n"
     "    initialGroupName: PrecedenceGroupName,\n"
     "    initialSyntax: Syntax,\n"
     "    targetGroupName: PrecedenceGroupName,\n"
     "    direction: PrecedenceRelation.Kind,\n"
     "    errorHandler: OperatorErrorHandler\n"
     "  ) rethrows -> Precedence? {\n"
     "    // Keep track of all of the groups we have seen during our exploration of\n"
     "    // the graph. This detects cycles and prevents extraneous work.\n"
     "    var groupsSeen: Set<PrecedenceGroupName> = []\n"
     "\n"
     "    var stack: [(PrecedenceGroupName, Syntax)] =\n"
     "      [(initialGroupName, initialSyntax)]\n"
     "    while let (currentGroupName, currentOperatorSyntax) = stack.popLast() {\n"
     "      guard let currentGroup = lookupGroup(currentGroupName) else {\n"
     "        try errorHandler(\n"
     "          .missingGroup(currentGroupName, referencedFrom: currentOperatorSyntax)\n"
     "        )\n"
     "        continue\n"
     "      }\n"
     "\n"
     "      for relation in currentGroup.relations {\n"
     "        if relation.kind == direction {\n"
     "          // If we hit our initial group, we're done.\n"
     "          let otherGroupName = relation.groupName\n"
     "          if otherGroupName == targetGroupName {\n"
     "            switch direction {\n"
     "            case .lowerThan:\n"
     "              return .lowerThan\n"
     "\n"
     "            case .higherThan:\n"
     "              return .higherThan\n"
     "            }\n"
     "          }\n"
     "\n"
     "          if groupsSeen.insert(otherGroupName).inserted {\n"
     "            let relationSyntax: Syntax\n"
     "            if let knownSyntax = relation.syntax {\n"
     "              relationSyntax = Syntax(knownSyntax)\n"
     "            } else {\n"
     "              relationSyntax =\n"
     "                Syntax(relation.synthesizedSyntax().precedenceGroups.first!.name)\n"
     "            }\n"
     "            stack.append((otherGroupName, relationSyntax))\n"
     "          }\n"
     "        }\n"
     "      }\n"
     "    }\n"
     "\n"
     "    return nil\n"
     "  }\n"
     "\n"
    ,
     ""
    ))
# 21. A slab leaves 16 bytes of its power of two for the allocator: with its header, one of
# 4 KiB took two pages in Wiffer.
sub("SwiftSyntax/BumpPtrAllocator.swift",
    ("    return self.initialSlabSize * (1 << min(30, index / Self.GROWTH_DELAY))\n",
     "    let size = self.initialSlabSize * (1 << min(30, index / Self.GROWTH_DELAY))\n"
     "    return size >= 4096 ? size - 16 : size\n"),
    ("    if byteCount >= self.initialSlabSize {\n", "    if byteCount >= self.slabSize(at: 0) {\n"))
