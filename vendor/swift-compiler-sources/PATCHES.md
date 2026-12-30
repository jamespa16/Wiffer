# Local changes to vendor/swift-compiler-sources

All of them are made by `tools/swallow/patch_compiler_sources.py`, which
`vendor.sh` runs after a fetch. It is idempotent, and fails if an edit no longer
matches. `--check` says whether the tree is patched. The exact texts are in
`tools/swallow/compiler_sources_edits.py` and, for `Sources/Optimizer`,
`compiler_sources_optimizer_edits.py`, by file and tag.

Unpatched and not compiled: the two `Registration.swift` and
`Optimizer/PassManager/PassRegistration.swift`, which register things with C++
(`lib/silopt/sopt_registry.swift` has the lists), and
`Optimizer/FunctionPasses/AutoDiffBranchTracingEnumUtilities.swift`, which makes
parsed declarations for AutoDiff.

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
`ASTType.swift`, `ASTDeclarations.swift` and `BasicUtils.swift`, and
`Optimizer/Utilities/Test.swift` is `OptimizerTest.swift`: file names must differ
within a module.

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
- **short-description** (SequenceUtilities): no `String(describing:)` and no casts of generic
  values. How an element looks is a requirement, which lib/nativesil fills in for the types of
  elements that can say it; the others are "_".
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
- **unreachable-cycle** (SSAUpdater): a use in blocks that only reach each other
  gets `Undef`, as one in a block without predecessors does. Upstream traps.

## Edits in Sources/Optimizer, by tag

- **generic-on-existential** (Devirtualization, OptUtils, EscapeUtils,
  ContextCommon, ComputeSideEffects): a method of an extension of `Context` or
  `MutatingContext`, called on an `any`. The call goes to the bridging struct
  behind it instead. The methods can't be requirements (context-requirements),
  because lib/nativesil's context would have to have them, too.
- **array-conversion** (Devirtualization, OptUtils, FunctionSignatureTransforms,
  ClosureSpecialization): an array converted to one with another element type (a
  class to `any Value`, tuples with other labels) is a dynamic cast per element
  in the standard library, which Embedded Swift does not have.
- **private-casts** (DeadObjectElimination, RedundantLoadElimination,
  SimplifyDestructure), **protocol-cast** (DestroyHoisting): casts to protocols
  that the generated accessors don't cover, as casts to the classes.
- **typed-throws** (EmbeddedSwiftDiagnostics): `throws(Violation)`, so that the
  error is not a box that has to be cast.
- **hidden-function** (GenericSpecialization, MandatoryPerformanceOptimizations):
  two modules' functions `specializeVTable` are now in one.
- **self-alias** (OptUtils, ClosureSpecialization): `typealias Type = Type`.
- **autodiff** (ClosureSpecialization): the end of the file, for AutoDiff's branch
  tracing enums.
- **diagnostic-arguments** (EmbeddedSwiftDiagnostics): a diagnostic's arguments as
  text, without a cast to `CustomStringConvertible`.
- **direct-overrides** (GenericSpecialization): a method of `class D: C<Int>` that
  overrides one of `C<T>` is a thunk with `C<T>`'s conventions, `T` in memory. The
  calls through `C<Int>`'s table pass it directly, so `D`'s table gets a copy of the
  thunk that takes it so. Upstream leaves the thunk, and the call passes a value for an address.
- **inherited-type** (GenericSpecialization): the associated types of an inherited
  conformance's witness table take the substitutions of the superclass's
  conformance, as its methods do. An inherited conformance has none itself.
- **user-twice** (SimplifyGlobalValue): a debug_value of an object and of its
  upcast is one user found twice. Upstream erases it twice.
- **fast** (AliasAnalysis, RedundantLoadElimination, OptUtils,
  CommonSubexpressionElimination): questions that most
  instructions answer in the same way go to `lib/silopt/sopt_fast.swift` first,
  before a chain of casts or a lazy sequence. The results are the same.
- **debug-share** (RedundantLoadElimination): the limit counts debug_values, about every other
  instruction. Without them (NsilModule.eraseDebugInfo) it is lower, so that the same loads go:
  every load that goes in a block with many predecessors is an argument from each of them.
- **call-log** (OptUtils): erasing the instructions of a block that nothing reaches is no loss of
  calls (lib/nativesil/nsil_calls.swift).
- **on-demand** (MandatoryPerformanceOptimizations, DeadObjectElimination, SimplifyBuiltin,
  ContextCommon, ModulePassContext): functions of the library that are set aside until something
  needs them (lib/silopt/sopt_ondemand.swift). They are definitions, so `loadFunction` has to ask
  for them, too; who reads another function's body says so, and may be refused; and when its worklist is empty, the
  pass asks what the module needs besides. Without such functions nothing changes.
- **library-stage** (MandatoryPerformanceOptimizations): a function of the library gets the
  library's own passes before the pass looks at it or may inline it
  (`finishLibraryFunction`), and `optMandatoryOptimize` is the pass on one function of the library
  (lib/silopt/sopt_library.swift). Without `SoptOptions.isLibrary` nothing changes.
- **reflection**, **short-description**, **print**, **test-registry**: as above.
