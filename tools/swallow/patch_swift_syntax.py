#!/usr/bin/env python3
"""Re-applies the Embedded-Swift patches to vendor/swift-syntax (idempotent).
Each one is listed in vendor/swift-syntax/PATCHES.md. Run after
tools/swallow/vendor.sh re-vendors the sources."""
import re, sys, pathlib

root = pathlib.Path(__file__).resolve().parents[2] / "vendor/swift-syntax/Sources"
GUARD, END = "#if !hasFeature(Embedded)\n", "#endif\n"

def already(out):
    k = len(out)
    while k and out[k - 1].lstrip().startswith("@available"):
        k -= 1
    return k > 0 and out[k - 1] == GUARD

def wrap_blocks(lines, start_re, end_pred):
    """Wrap each block starting at a line matching start_re (through the first
    following line satisfying end_pred) in #if !hasFeature(Embedded)."""
    out, i, n = [], 0, 0
    while i < len(lines):
        if start_re.match(lines[i]) and not already(out):
            j = i
            while not end_pred(lines[j]):
                j += 1
            attrs = []
            while out and out[-1].lstrip().startswith("@available"):
                attrs.insert(0, out.pop())
            out.append(GUARD); out.extend(attrs); out.extend(lines[i:j + 1]); out.append(END)
            i = j + 1; n += 1
        else:
            out.append(lines[i]); i += 1
    return out, n

def edit(rel, fn):
    p = root / rel
    s = p.read_text()
    t = fn(s)
    if t != s:
        p.write_text(t); print("patched", rel)

# 1. Mirror / CustomReflectable / Codable do not exist in Embedded Swift.
for rel in ["SwiftSyntax/TokenSyntax.swift", "SwiftSyntax/TokenSequence.swift",
            "SwiftSyntax/SyntaxProtocol.swift", "SwiftSyntax/Raw/RawSyntax.swift"]:
    def f(s):
        lines = s.splitlines(True)
        lines, _ = wrap_blocks(lines, re.compile(r"^extension \w+: CustomReflectable \{"),
                               lambda l: l == "}\n")
        return "".join(lines)
    edit(rel, f)
def sp(s):
    s = s.replace("TextOutputStreamable, CustomReflectable, Sendable", "TextOutputStreamable, Sendable")
    old = """  public var customMirror: Mirror {
    // Suppress printing of children when doing `po node` in the debugger.
    // `debugDescription` already prints them in a nicer way.
    return Mirror(self, children: [:])
  }
"""
    return s.replace(old, GUARD + old + END) if GUARD + old not in s else s
edit("SwiftSyntax/SyntaxProtocol.swift", sp)

# 2. Codable on SourceLocation / SourceRange.
edit("SwiftSyntax/SourceLocation.swift", lambda s: s.replace(
    "Hashable, Codable, Sendable", "Hashable, Sendable"))

# 3. Existential downcasts (`as? SomeSyntaxProtocol`) are rejected in Embedded.
for rel in ["SwiftSyntax/generated/SyntaxTraits.swift", "SwiftSyntax/generated/SyntaxBaseNodes.swift"]:
    def g(s):
        lines = s.splitlines(True)
        lines, _ = wrap_blocks(
            lines, re.compile(r"^  public func (asProtocol|isProtocol)\(_: (?!SyntaxProtocol\b)\w+\.Protocol\)"),
            lambda l: l == "  }\n")
        return "".join(lines)
    edit(rel, g)

# 4. Module-qualified name that breaks when SwiftSyntax and SwiftParser are one module.
edit("SwiftParser/Specifiers.swift", lambda s: s.replace("SwiftSyntax.RawSyntaxArena", "RawSyntaxArena"))

# 5. Mechanical, non-Python patches (kept here so a re-vendor can re-apply them).
def sub(rel, old, new):
    def f(s): return s.replace(old, new)
    edit(rel, f)
sub("SwiftParser/TokenConsumer.swift", "allCases.map(\\.spec)", "allCases.map { $0.spec }")
sub("SwiftParser/Recovery.swift", "allCases.map(\\.spec)", "allCases.map { $0.spec }")
sub("SwiftParser/Recovery.swift", "allCases.allSatisfy(\\.spec.allowAtStartOfLine)",
    "allCases.allSatisfy { $0.spec.allowAtStartOfLine }")
# SwiftSyntax's own precondition/assert differ in signature from Swift's, so in one
# module the calls are ambiguous: prefer the stdlib's when both fit.
edit("SwiftSyntax/Assert.swift", lambda s: re.sub(r"^@_transparent\n", "@_transparent @_disfavoredOverload\n", s, flags=re.M))

# 6. Existential `SyntaxProtocol` values (generic init requirement) are rejected.
def syn(s):
    old = """  public func asProtocol(_: SyntaxProtocol.Protocol) -> SyntaxProtocol {
    return self.raw.kind.syntaxNodeType.init(self)!
  }
"""
    return s if GUARD + old in s else s.replace(old, GUARD + old + END)
edit("SwiftSyntax/Syntax.swift", syn)
sub("SwiftSyntax/SyntaxProtocol.swift", "if let mark, self.id == mark.id {", "if let mark, self.id == mark._syntaxNode.id {")
def sl(s):
    old = """  @available(*, deprecated, message: "Use init(fileName:tree:) instead")
  public convenience init(file: String, tree: SyntaxProtocol) {
    self.init(fileName: file, tree: tree)
  }
"""
    return s if GUARD + old in s else s.replace(old, GUARD + old + END)
edit("SwiftSyntax/SourceLocation.swift", sl)
