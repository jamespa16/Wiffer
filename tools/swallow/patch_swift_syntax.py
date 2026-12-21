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
