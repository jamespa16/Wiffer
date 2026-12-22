# Local changes to vendor/swift-compiler-sources

All of them are made by `tools/swallow/patch_compiler_sources.py`, which
`vendor.sh` runs after a fetch. It is idempotent, and fails if an edit no longer
matches. `--check` says whether the tree is patched. The exact texts are in
`tools/swallow/compiler_sources_edits.py`, by file and tag.

Patched: `Sources/Basic`, `Sources/AST` and `Sources/SIL`. `Sources/Optimizer` is
as upstream. The two `Registration.swift` are unpatched and not compiled.

## Rewrites in every file

- **imports**: `import AST`, `Basic`, `SIL`, `SILBridging` and so on are commented
  out: everything is one module.
- **type-names**: `AST.Type` is `ASTType` and its `TypeArray` is `ASTTypeArray`,
  because `SIL.Type` keeps the name `Type`.
- **qualifiers**: module names in front of a name (`AST.`, `SIL.`, `Optimizer.`)
  are gone with the modules.
- **swift-syntax-names**: `Identifier`, `SourceRange` and `Diagnostic` are
  `ASTIdentifier`, `ASTSourceRange` and `SILDiagnostic`. swift-syntax, which will
  share the module, owns the short names.
- **any-context**: parameters of type `some Context` and `some MutatingContext`
  are `any`. Embedded Swift can neither pass an existential to a generic function
  nor call a generic method on one, and the sources do both. The same tag has
  edits in `BorrowUtils.swift` for two generic structs.
- **protocol-casts**: Embedded Swift has no dynamic casts to protocols. For a
  protocol `P` of the list in the script, `x as? P` is `x.nsilAsP`, `x is P` is
  `x.nsilAsP != nil`, `case is P` is `case NsilProtocolPattern.P`, and
  `case let y as P` binds `y` in the body. The accessors are generated
  (`gen_nsil_casts.py`).

## Renamed files

`AST/Type.swift`, `AST/Declarations.swift` and `Basic/Utils.swift` are
`ASTType.swift`, `ASTDeclarations.swift` and `BasicUtils.swift`: file names must
differ within a module.

## Edits, by tag

- **storage** (ASTDeclarations, Argument, BasicBlock, Function, GlobalVariable,
  Instruction, Value): the classes inherit from lib/nativesil's node classes,
  which hold what the C++ objects hold upstream.
- **context-requirements** (Context): the methods of the extensions of `Context`
  and `MutatingContext` are also requirements of the protocols. Embedded Swift
  can't call an extension method on an `any` of a protocol that is not
  class-bound; a requirement it can.
- **reflection** (BasicUtils, ASTType, Conformance, Operand, Type,
  SequenceUtilities): no `Mirror` and `CustomReflectable`.
- **short-description** (SequenceUtilities): no `String(describing:)`.
- **print** (BorrowUtils): `print` of an existential goes through a string.
- **assert** (BasicUtils): upstream's own `assert` and `precondition` would
  replace Swift's in the whole module.
- **owned-string**, **empty-array** (BasicUtils): a string from the bridging layer
  is a Swift string here; an empty array has no base address.
- **decl-context** (ASTDeclarations): two casts to the protocol `DeclContext`.
- **parsed-decls** (ASTDeclarations): what creates declarations with source
  syntax (`create` functions, `ParameterList` and `GenericParameterList`
  construction, `Expr`, `FileUnit`, `TrailingWhereClause`) is cut. Only the
  AutoDiff enum utilities of the Optimizer use it.
- **key-paths** (Effects): writable key paths to closures; Embedded Swift has none.
- **qualifiers** (Instruction): `SIL.isFullApplySite` can't be qualified any more.
- **value-casts** (Value): `AnyObject as? Value` is not possible.
- **effect-callbacks** (Function): the functions that upstream registers with C++
  are returned as a struct (`NsilEffectFunctions`).
- **test-registry** (Test), **registration** (Verifier, PhiUpdater): the same for
  the in-IR tests, the verifier and the phi updater. The verifier's private
  protocol is internal, for the generated casts.
