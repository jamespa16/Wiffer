# Local changes to vendor/swift-syntax

All are applied by `tools/swallow/patch_swift_syntax.py` (idempotent; run it
after `tools/swallow/vendor.sh`). Needed to compile SwiftSyntax + SwiftParser
as ONE Embedded Swift module with the snapshot swiftc (`stage0.sh`).

1. **Key paths** (`allCases.map(\.spec)`, `allSatisfy(\.spec.…)`) in
   SwiftParser/TokenConsumer.swift and Recovery.swift became closures.
   Embedded forbids key paths.
2. **`Mirror` / `CustomReflectable`** extensions (TokenSyntax, TokenSequence,
   RawSyntax) and the `SyntaxProtocol` conformance and `customMirror`:
   `#if !hasFeature(Embedded)`. Unavailable in Embedded.
3. **`Codable`** dropped from `SourceLocation` and `SourceRange`.
4. **`asProtocol(_:)` / `isProtocol(_:)`** for the ~40 syntax-trait and base
   node protocols (generated/SyntaxTraits.swift, SyntaxBaseNodes.swift): under
   `#if !hasFeature(Embedded)`. They use `as?` to protocol existentials, which
   Embedded rejects. Nothing in the parser calls them.
5. **`Syntax.asProtocol(SyntaxProtocol.self)`** and
   `SourceLocationConverter.init(file:tree:)` (deprecated): same guard; they
   build `SyntaxProtocol` existentials, whose generic `init` requirement
   Embedded rejects.
6. `debugWrite`: `mark.id` became `mark._syntaxNode.id` (a default protocol
   method on an existential is rejected).
7. SwiftParser/Specifiers.swift: `SwiftSyntax.RawSyntaxArena` became
   `RawSyntaxArena` (module qualifier breaks in a merged module).
8. SwiftSyntax/Assert.swift: `@_disfavoredOverload` on `assert`,
   `assertionFailure`, `precondition`. In one module their signatures (String
   message) are ambiguous with the stdlib's (StaticString).

Build-time (not source) changes, in `tools/swallow/stage0.sh`:
- `import SwiftSyntax` / `import SwiftParser` lines are stripped (one module).
- `-package-name swallow`.
- `-Xfrontend -sil-verify-none` and `-Xllvm -sil-disable-pass=copy-propagation`
  are the roadmap's workarounds for snapshot compiler bugs; this run did NOT
  test whether they are still needed.
- The C shims (`_SwiftSyntaxCShims`: atomics, mutex) are compiled as host C.
  They become Swift in Swallow.

Not vendored: SwiftSyntaxBuilder (SwiftIfConfig imports it; cut that
dependency in SH4). Only SwiftSyntax + SwiftParser are compiled so far;
SwiftOperators, SwiftDiagnostics, SwiftBasicFormat, SwiftParserDiagnostics,
SwiftIfConfig and SwiftLexicalLookup are vendored unpatched and unbuilt.
