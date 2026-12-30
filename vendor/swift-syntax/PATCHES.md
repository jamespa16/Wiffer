# Local changes to vendor/swift-syntax

All are applied by `tools/swallow/patch_swift_syntax.py` (the numbers match its
comments; idempotent; it stops with an error if upstream's text no longer
matches). Run it after `tools/swallow/vendor.sh`. They make the vendored modules
compile as ONE Embedded Swift module with the snapshot swiftc: `lib/swallow`
(`./run.sh --hosttest swallow`), and SwiftSyntax + SwiftParser alone in stage 0
(`tools/swallow/stage0.sh`).

1. **One module, no C.** Every `import` of a vendored module, of
   SwiftSyntaxBuilder and of `_SwiftSyntaxCShims` is removed. The C shims
   (atomics, mutex) are Swift in `lib/swallow/swl_cshims.swift`, single-threaded.
   Three files whose base name another module also uses are renamed, because
   swiftc wants unique file names in a module: `SwiftParser/MemoryLayout` to
   `ParserMemoryLayout`, `SwiftDiagnostics/Convenience` to
   `DiagnosticConvenience`, `SwiftParserDiagnostics/Utils` to
   `ParserDiagnosticsUtils`. (`SyntaxText.swift` still imports Darwin/Glibc
   under `canImport`, for `memcmp` on a host.)
2. **Name clashes** in one module:
   - Module qualifiers (`SwiftSyntax.X`, `SwiftDiagnostics.X`) are dropped.
   - `@_disfavoredOverload` on SwiftSyntax's `assert`, `assertionFailure` and
     `precondition`: ambiguous with the stdlib's.
   - SwiftParser's internal token set `Operator` is now `OperatorTokenSpecSet`;
     SwiftOperators' public `Operator` keeps the name.
   - SwiftBasicFormat's copy of `Trivia.startsWithNewline` is guarded out;
     SwiftSyntax has the same one.
3. **`Mirror` / `CustomReflectable`** (TokenSyntax, TokenSequence, RawSyntax,
   SyntaxProtocol): `#if !hasFeature(Embedded)`.
4. **`Codable`** dropped from SourceLocation, SourceRange, VersionTuple,
   Endianness and StaticBuildConfiguration.
5. **Key paths to closures** at three `allCases.map(\.spec)`-like sites in
   SwiftParser. Embedded Swift has key paths at this snapshot (`with(\.x, y)`,
   `keyPathInParent` and comparing them all work), so no others are changed.
6. **Protocol existentials.** Embedded rejects `as? SomeProtocol`, and generic
   calls on an existential.
   - `asProtocol(_:)` / `isProtocol(_:)` for the syntax-trait and base-node
     protocols, `Syntax.asProtocol(SyntaxProtocol.self)`, and the deprecated
     `SourceLocationConverter.init(file:tree:)`: guarded out.
   - `debugWrite` compares `mark._syntaxNode.id`; the base nodes'
     `init(fromProtocol:)` start from `syntax._syntaxNode`. Same result.
   - In the diagnostics: `isProtocol(TypeSyntaxProtocol.self)` is
     `is(TypeSyntax.self)` (the same node kinds);
     `asProtocol(MissingNodeSyntax.self)?.placeholder` is a cast to each of the
     six missing-node types; MissingConditionInStatement and
     MissingExpressionInStatement hold a `Syntax`, not a `SyntaxProtocol`.
7. **Names for message IDs.** `"\(self)"` and `type(of:)` print "(cannot print
   value in embedded Swift)" instead of a type or case name. Message types have
   a `messageTypeName`, enums a `caseName`, so `MessageID`s are upstream's, with
   one difference: an OperatorError's ID is the case name alone
   ("missingOperator"), where upstream prints the payload too. Also
   `ConfiguredRegions.debugDescription` (same text), and
   `Note.debugDescription`, which prints "line:column: message" where upstream
   dumps the SourceLocation struct. Two kinds of trap message (a lexer state, type
   names in RawSyntax.allocate) still print the placeholder.
8. **`Error.asDiagnostics(at:)`** and DiagnosticFromError are guarded out: they
   cast to `any DiagnosticMessage` and print by reflection. SwiftIfConfig calls
   `swlDiagnostics(for:at:)` (`lib/swallow/swl_vendor_support.swift`), which
   knows the vendored error types by name. A build configuration that wants its
   own error text must throw a `DiagnosticsError`.
9. **`BasicFormat.requiresIndent`** takes a `Syntax`, not `some SyntaxProtocol`:
   an `open` method can't be generic in Embedded.
10. **`any BuildConfiguration`** replaces `some BuildConfiguration` throughout
    SwiftIfConfig, and the generic parameters of ConfiguredRegionVisitor and
    CanImportSuppressingBuildConfiguration. Upstream's evaluator recurses with
    its configuration wrapped in that generic adaptor, so specializing it (all
    Embedded can do) never ends.
11. **`super.init(viewMode: .sourceAccurate)`** spelled out in Indenter and
    ActiveSyntaxRewriter: with SwiftSyntax's `@_spi` initializer visible, the
    implicit call is ambiguous.
12. **`DiagnosticDecorator.decorateDiagnosticMessage`** is a protocol requirement
    (same default implementation): an extension method can't be called on an
    existential.
13. **Implicit array conversions** are dynamic casts: three `correctNodes:`
    arguments in ParseDiagnosticsGenerator (`[T]` to `[T?]`) map `Optional($0)`,
    and ConfiguredRegionVisitor's `regions` has the tuple labels its user wants.

14. **SwiftLexicalLookup** without `TypeLookup/`:
    - Its casts to seven protocols (`asProtocol(SyntaxProtocol.self) as? P`)
      are `asProtocol(P.self)`, a switch over the node kinds that conform to `P`.
      The script generates `lib/swallow/swl_syntax_casts.swift` from the
      conformances in the sources, so a new snapshot regenerates it.
    - Key paths rooted in an existential (DeclGroupSyntaxType,
      NominalTypeDeclSyntax) are closures.
    - `x._syntaxNode` where an existential was passed to generic code;
      `scopeDebugDescription` is a protocol requirement.
    - `DeclName.debugDescription` prints the token kind's `debugDescription`
      (same text); trap messages print a node type's name for its kind.

    `TypeLookup/` (3,200 lines) is vendored but not in `lib/swallow/SRCS`, and
    patched only by 1 and 10: at this snapshot eight of its functions, among them
    all the symbol table's extension, member-type and registration requests, are
    `fatalError("TODO")` upstream. Nothing else in the module needs it.

15. **Limits on the parser's recursion and work.** Upstream's
    `maximumNestingLevel` counts open brackets, and only in some constructs:
    `- - - x`, `try try x`, `else if` chains, `a -> b -> c`, `a ? b ? c` and
    `A<A<A<` recurse without it, and lookahead has no limit at all, so a short
    file could overflow the stack. Lookahead also takes time exponential in the
    length of `actor actor actor` or of `[[[[` in a type. This can't be prevented
    from outside the parser.
    - `LookaheadTracker`, which a parser shares with its lookaheads, has a
      `recursionLevel`, counted by at least one function in every cycle of calls,
      and counts `steps`. The limits are in `lib/swallow/swl_parser_limits.swift` (which stage
      0 compiles too), derived from `maximumNestingLevel` and the file's size.
    - Past one, `remainingTokensIfMaximumNestingLevelReached` answers as it does
      for brackets, or `skippedTokens` collects the rest of the file for
      `expectEndOfFile`, which marks it `isMaximumNestingLevelOverflow`.
    - `canRecoverTo` stops looking once past the limit on steps.
    - `canParseCollectionTypeBody` tried `[N of T]` and then `[T]`, parsing the
      first type twice at each level: `[[[[1]]]]` took 2^depth steps. It now parses
      it once and then looks for `of`.

    A file within the limits gets the tree it got before.

16. **Files full of errors.** Describing a missing token, or making a Fix-It that
    inserts one, copied every node above it, and in a long statement list that is
    100 KB or more each time: a 260 KB file of unfinished functions took over 6 GB.
    `ParseDiagnosticsGenerator.diagnostics(for:maximumCount:ignoring:)` can stop
    early.

17. **A trap in a Fix-It.** For a `=` after a control character after a space,
    `TokenDiagnostic.fixIts(in:)` made a Fix-It with no changes, which its
    initializer forbids. It makes none. Found by the front end's fuzzer.

18. **Quadratic lexing.** Every `“` without a `”` scanned the rest of its line, and
    every `<<<<<<< ` without an end the rest of the file, again at each lookahead:
    40 KB of `@objc(“` took minutes. Both scans stop at the next opening
    one, as the scan for the end of an editor placeholder does. Found by the fuzzer.

19. **Trees exponential in the source.** To recover from `var @a(...) x` and
    `() throws(T) -> U` with misplaced parts, the parser keeps the misplaced part and
    puts a copy with missing tokens where it belongs; `@abi(var @abi(var` nests
    that, doubling at each level. `withAllTokensMarkedMissing` makes no copy of more
    than 500 nodes, and the place stays empty. Found by the fuzzer.
20. **`lowerThan` in precedence groups.** It was taken for `higherThan` ("a lower
    than b" gave `a + b` the wrong tree), and chains of both kinds were "unordered".
    `PrecedenceGraph.precedence` now follows both, as swiftc does.
21. **Slabs of whole pages.** `BumpPtrAllocator`'s slabs of 4 KiB and more are 16 bytes
    smaller: Wiffer's heap puts a header in front of a block and gives it whole
    pages, so that each slab took one page too many.

SwiftIfConfig's use of SwiftSyntaxBuilder was only string literals as
`ExprSyntax`; `lib/swallow/swl_vendor_support.swift` provides that by parsing the
literal, as SwiftSyntaxBuilder does. SwiftSyntaxBuilder is not vendored, apart
from the five files in `Tests/Support` that swift-syntax's parser tests build
expected trees with. `Tests/` is never patched:
`tools/swallow/parsertests/generate.py` edits copies at build time.

## Compiler flags

`lib/swallow/FLAGS` (used by stage 0 too) works around a compiler bug that no
patch here avoids. With this snapshot (an assertions build) at `-Osize`, the SIL
for `Parser.parseSimpleString()` has two nested borrow scopes ended in the wrong
order ("Found outside of lifetime use?!"). It is the only function reported,
though the compiler stops there. All four combinations were tried:

| Flags | Result |
| --- | --- |
| neither | CopyPropagation, which verifies ownership itself, aborts |
| only `-Xfrontend -sil-verify-none` | the same |
| only `-Xllvm -sil-disable-pass=copy-propagation` | the SIL verifier aborts in a later pass, OwnershipModelEliminator |
| both | compiles |

Reading `self.arena` once at the top of that function does not help. At `-Onone`
the verifier accepts the whole module. Try dropping both at each new snapshot.
