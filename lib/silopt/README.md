# lib/silopt: swiftc's Swift optimizer on lib/nativesil

Upstream's `Sources/Optimizer` (46k lines of passes, analyses and utilities, from
`vendor/swift-compiler-sources`) compiled as Embedded Swift over `lib/nativesil`, and
what upstream has in C++ below it: dominators, loops, callees, the pass manager, the
inliner, the devirtualiser. SELF_HOST_ROADMAP.md SH5 is the plan it belongs to.

What is patched in upstream's sources and why is in
`vendor/swift-compiler-sources/PATCHES.md`. Two files are not compiled:
`PassRegistration.swift` registers passes with C++ (the lists are in
`sopt_registry.swift`), and `AutoDiffBranchTracingEnumUtilities.swift` makes parsed
declarations for AutoDiff, which Wiffer doesn't use.

## Files

| file | what |
|---|---|
| `sopt_graph.swift` | dominators (semi-NCA), natural loops, components, exits, on plain graphs |
| `sopt_domtree.swift` | dominator, post-dominator and loop trees and dead-end blocks of a function; splitting edges |
| `sopt_callees.swift` | which functions a call or a release can get to |
| `sopt_context.swift` | `SoptContext`: what a pass sees; `SoptOptions` |
| `sopt_pass_manager.swift`, `sopt_pipelines.swift`, `sopt_registry.swift` | running passes; swiftc's pipelines; the lists of passes |
| `sopt_verify.swift` | checks after a pass: blocks, dominance, stack nesting, lifetimes; `verify` also asks `sldVerify` (lib/silload) |
| `sopt_inline.swift`, `sopt_devirtualize.swift`, `sopt_closures.swift` | inlining, method calls to direct calls, folding and deleting closures |
| `sopt_constfold.swift`, `sopt_casts.swift`, `sopt_arrays.swift`, `sopt_stack_nesting.swift`, `sopt_values.swift` | builtins of literals, whether casts succeed, array semantics calls, stack order, lifetimes and names of values |
| `sopt_deadfunctions.swift` | `sil-deadfuncelim`, `sil-diagnostic-dead-function-elim`, `serialize-sil`: C++ passes, as all down to `sopt_arc_*` |
| `sopt_performance_inliner.swift`, `sopt_shortest_paths.swift` | the performance inliner with swiftc's cost model |
| `sopt_combine.swift`, `sopt_combine_visitors.swift` | `sil-combine`: worklist, canonical loads, stores and borrows; what is done per instruction |
| `sopt_copyprop.swift` | shortest lifetimes of owned values and of copies of arguments (OSSACanonicalizeOwned); `copy-propagation` |
| `sopt_semantic_arc.swift` | `semantic-arc-opts`: copies of a guaranteed argument that only meet in phis and aggregates |
| `sopt_cow.swift` | `cow-opts`: a buffer that nobody can have retained since its last mutation is unique without a check |
| `sopt_loop_rotate.swift`, `sopt_loop_unroll.swift` | `loop-rotate`: the test that ends a loop goes to its end, and each loop gets one way in and one way back; `loop-unroll`: short loops between two literals |
| `sopt_bounds.swift` | `bcopts`: checks of indices of arrays, spans and inline arrays that an earlier check covers, or that one check in front of the loop can stand for |
| `sopt_array_count.swift` | `array-count-propagation`: the count of an array that the function has just made |
| `sopt_dead_object.swift` | `deadobject-elim`: objects and stack memory that are only written to, on lowered SIL; not if a value with a destructor is stored in them |
| `sopt_phi_args.swift` | `redundant-phi-elimination`: two arguments of a block with the same value, also around a loop; `phi-expansion`: a struct of which only one field is read is passed on as that field |
| `sopt_access_markers.swift` | `access-marker-elim` |
| `sopt_fast.swift` | quick answers to what passes ask about most instructions |
| `sopt_simplify_cfg.swift`, `sopt_cfg_terminators.swift`, `sopt_block_cloning.swift` | `simplify-cfg`, `jumpthread-simplify-cfg`, `simplify-bb-args`, `sroa-bb-args`, `move-cond-fail-to-preds`: worklist, one terminator at a time, copying blocks and repairing SSA |
| `sopt_sroa.swift`, `sopt_dce.swift` | `sroa`, `early-sroa`, `lower-aggregate-instrs`; `dce` with control dependence |
| `sopt_arc_sequence.swift`, `sopt_arc_effects.swift`, `sopt_rc_identity.swift` | `arc-sequence-opts`: pairs of retains and releases; what may take a reference away or need one; which values count the same thing |
| `sopt_arc_motion.swift` | `retain-sinking`, `release-hoisting`, `late-release-hoisting` |
| `sopt_mangle.swift` | names and declarations of specialised functions |
| `sopt_specialize.swift` | the generic specialiser: a function for the types of a call, and the call to it; the pass `generic-specializer` |
| `sopt_specialize_info.swift` | what the specialised function's type is, and whether there may be one (upstream's `ReabstractionInfo`) |
| `sopt_specialize_clone.swift`, `sopt_specialize_casts.swift` | the body: arguments and results that become direct, casts of what is loadable now |
| `sopt_specialize_calls.swift` | applies, partial applies and reabstraction thunks of a specialised function |
| `sopt_specialize_keypaths.swift` | reads and writes through known key paths (upstream's `KeyPathProjector`), for the simplification of applies |
| `sopt_specialize_methods.swift` | class methods, witness methods and key paths with concrete types, for Embedded |
| `sopt_mand_inline.swift`, `sopt_mand_link.swift` | `mandatory-inlining`, `inline-always-inlining`; `mandatory-linker` |
| `sopt_destroy_addr_hoisting.swift` | `destroy-addr-hoisting`: memory is destroyed right after its last use, or `load [copy]` and `copy_addr` take it; never over a call or an access that could notice |
| `sopt_ondemand.swift` | the mandatory passes on functions of the library when something needs them |
| `sopt_mand_silgen.swift`, `sopt_mand_promote.swift`, `sopt_mand_closures.swift` | `silgen-cleanup`; `capture-promotion`; `closure-lifetime-fixup` |
| `sopt_mand_lower.swift`, `sopt_mand_noreturn.swift` | `raw-sil-inst-lowering`, `lower-tuple-addr-constructor`; `noreturn-folding` |
| `sopt_mand_init.swift`, `sopt_mand_init_memory.swift`, `sopt_mand_init_diagnose.swift` | `definite-init`: the pass; the elements of the memory and what uses them; the diagnostics |
| `sopt_mand_constprop.swift`, `sopt_mand_fold.swift`, `sopt_mand_numbers.swift` | `diagnostic-constant-propagation`, `performance-constant-propagation`; folding one builtin, with its messages; integers of up to 128 bits, literals of any size, floating point without the host's |
| `sopt_mand_unreachable.swift` | `diagnose-unreachable`; asking the client what a location stands for |
| `sopt_mand_access.swift`, `sopt_mand_arc.swift`, `sopt_mand_wrappers.swift` | `access-enforcement-selection`; `mandatory-arc-opts`; `sil-move-only-type-eliminator` |
| `sopt_mand_return.swift` | `dataflow-diagnostics`: a missing `return` |
| `sopt_mand_move.swift`, `sopt_mand_move_uses.swift`, `sopt_mand_move_values.swift`, `sopt_mand_move_liveness.swift` | `sil-move-only-checker`: the pass and its messages; what is done to a variable's parts; copies of one owned value; where each part of a type is alive |
| `sopt_mand_delete.swift`, `sopt_mand_simplify.swift` | what those passes need: deleting an instruction and what only it used, replacing one by a value that is there |
| `sopt_library.swift` | the standard library's own passes for its functions, before a program sees them |
| `sopt_casts_generated.swift`, `sopt_names.swift` | casts to the Optimizer's protocols (`tools/swallow/gen_nsil_casts.py --optimizer`), names of enum cases |

## Using it

```swift
let manager = SoptPassManager(module, options)      // SoptOptions
let unknown = manager.run(named: ["simplification", "common-subexpression-elimination"])
let missing = manager.run(pipelines: SoptPipelines.performance())
for e in manager.errors { ... }                     // with options.verifyEach
```

- Neighbouring function passes run function by function, callees first, as upstream. A function that a pass makes gets the whole pipeline before the current function
  goes on. A pass does not run again on a function that has not changed since it last did
  nothing there.
- Analyses are computed when asked for and kept until a pass says that it changed what
  they depend on. `staleAnalyses` compares the kept ones with new ones, and `verify`
  does that, too: it finds passes that change branches without saying so.
- `functionLoader` supplies bodies of functions that are only declared, and the module's
  `witnessTableLoader` and `vTableLoader` the tables (`tests/silopt_library.swift` is an example
  of all three, from the text of the whole standard library); `typeLayout` and
  the other closures in `SoptOptions` are questions for a code generator, with a safe
  answer if nobody sets them.
- `dropsDebugInfo` erases the `debug_value`s of a body as soon as it is loaded. Most passes look at
  every instruction, and debug variables are many: cat's SIL text is half as long without. The
  code changes a little: as upstream, the inliner's costs and some limits depend on whether a
  `debug_value` is there. `silroute` sets it unless `SILROUTE_DEBUGINFO=1`. `dropDebugInfo()` does it in the
  middle: `swallow` after the mandatory passes, unless `SWALLOW_DEBUGINFO=1`.
- With `watchesCalls = true` the manager keeps an eye on calls that a pass erases. `lostCalls` has
  those that may write memory or destroy something, and that were not inlined, in a block that
  went, or replaced by another call from the same place. `silroute object ... --outline`
  fails if there is one. A check of an index isn't in it: it only traps.
- What was erased is only freed in `flushDeleted()`, after the pass, and everything that is known
  about the function goes first. With `verifyEach`, a pass that erased something without
  saying that the function changed is an error.
- `maxPasses` and `maxSubpasses` stop early, to find the change that breaks something, and
  `disabledPasses` and `simplifyOnly` are upstream's `-sil-disable-pass` and
  `-simplify-instruction`.
- `willRun` and `didRun` are told about each run. A closure there that uses the manager needs
  `[unowned(unsafe) manager]`, or it keeps the whole module alive.
- No variable may hold an instruction while a pass can erase it (lib/nativesil/README.md).

## The library's functions

swiftc finds the standard library's functions in `Swift.swiftmodule` as SIL that has been
through the library's own build: -O with `-sil-inline-generics`, up to `serialize-sil`. Swallow
compiles the library's sources with the program. So with `SoptOptions.isLibrary` a function of
the library goes through the same passes (`SoptPipelines.library`) before
`mandatory-performance-optimizations` uses it, and what it calls goes first: a generic function
just before the first copy of it is made for a program's types, one that isn't generic when the
pass gets to it or may inline it. The second kind then goes
through the program's passes as well, as with swiftc. Without this, `InlineArray(repeating:)`
still calls a closure when `initialize-static-globals` runs, or an array of a hundred strings has
a hundred copies of `String`'s unoptimised initialiser, and the global gets an initialiser that
runs at start-up instead of static data.

A function that isn't generic goes through `mandatory-performance-optimizations` by itself first
(`optMandatoryOptimize`), which copies and inlines other functions of the library as they were
before their passes (`SoptLibrary.before`). These copies are named as those of `[serialized]` functions, so a
program never gets one instead of its own. Only calls of functions that are through are inlined,
so the result doesn't depend on which one is wanted first. `isLibrary` is asked long after functions have been added: answer from a set
made before the first pass.

**Not with -Onone.** swiftc's bodies come out of the module optimised there, too, so a program
that swiftc compiles with -Onone has faster library code than ours, and a debugger steps through
less of it. What the code does is the same. Nothing we build or run uses -Onone: the kernel and
all programs are -Osize, and only `programs.sh` with `LEVEL=-Onone` compares answers with it.

A transparent function of the library goes into others as the library's own mandatory passes
leave it (`finishTransparent`), as swiftc's serialised bodies do. That is also done with -Onone. These passes don't look into
other functions there (`readableBody` is nil): a deinit that calls the transparent function would
make the result depend on which of them is wanted first. `SoptOptions.optimizesLibrary = false`
(`SWALLOW_LIBRARY=1` in `tools/swallow/compile`) turns both stages off.

## Which passes need ownership SSA

swiftc lowers ownership at the end of the "ClosureSpecialize" pipeline. The passes in
`soptOwnershipPasses` do nothing after that; `release-devirtualizer` does nothing before it;
all the others work on both forms. The lowering itself, the module pass
`ownership-model-eliminator`, is C++ upstream and Swift here (`sopt_ownership.swift`). After
it the pass manager also lowers functions that are loaded later, and inlining a body with
ownership into a function without lowers the clone.

## From SILGen's output

`sopt_mand_*.swift` are passes of the diagnostic pipeline that upstream has in C++: they make
raw SIL into what everything else expects, and report errors through the module's
`diagnosticHandler`. `-emit-silgen` text gets through the whole -Onone pipeline
(`SoptPipelines.diagnostic(optimizing: false)`). `run(pipelines:)` returns the names of the passes
that aren't here. Those that only report errors: exclusivity (`diagnose-static-exclusivity`),
escaping captures, concurrency (`send-non-sendable`, `flow-isolation`), `yield-once-check`,
`performance-diagnostics`, the two checkers of the `consume` operator on copyable values.

`sil-move-only-checker` makes the last copy of a noncopyable value a move and the others borrows,
for each stored part by itself, and puts the destroys where the parts' lives end. Values with
marks inside of borrows that would have to be taken apart (BorrowToDestructure: consuming a field
of a borrowed `switch` payload) are reported as "usage of a non-'Copyable' type that compiler
can't verify".

`definite-init` finds each use of the memory under a `mark_uninitialized`, says whether every
element of it is initialised there, and turns `assign` into an initialisation or a
reassignment. Its messages are upstream's. Some need facts that SIL text doesn't have; without
them the general form of the message comes out:

| fact | where | what needs it |
|---|---|---|
| the declaration of a function | `nsilDeclRef` of the SIL function | "mutating method 'f'", "mutating operator", "cannot mutate property", "used in method call"; a failable initialiser that returns without `nil` |
| the declaration of a global variable, or of an `init` accessor's result | `nsilSetDecl` | its name, and whether it is a `let` |
| what a location stands for | `NsilLocation.node`: `.closure`, `.defer`, `.assignment`; `kind == .return` | "captured by a closure", "used in defer", "must not be assigned to"; an incomplete `self` reported at the `return` |
| the place of a declaration | `nsilLoc`, and `nsilLetLoc` for the word `let` | the notes, and the fix-it from `let` to `var` |
| the end of a function's body | `sourceNode` with `.functionEnd` | "missing return in global function expected to return 'Int'" |
| the declaration of a variable | `decl` of `debug_value`, `alloc_stack`, `alloc_box`; from text `SldLoader.declaresVariables` | `mandatory-destroy-hoisting` leaves the values of variables alone |
| the expression at a location | `NsilASTContext.sourceNode` | constant folding names the user's types and literals ("on type 'Int8'", "it becomes '16777216'") instead of builtin ones; no warning after `#available`, a cast or an implicit call |
| a location without a position | line 0 | the message for a `super.init` that nobody wrote |

`mandatory-linker` brings the bodies of `shared` functions of other modules. With
`SoptOptions.isEmbedded` it brings all that can be reached, and `linkedFunctions`: upstream
asks the compiler for the runtime's functions (`RuntimeFunctions.def`) and for those that are
`@used`, and here the client says which they are. `functionLoader` has to be set.

A module may also have raw SIL of everything that it could reach, as Swallow's has, which makes the
standard library from source. Then `SoptOptions.isLibrary` says which functions are another
module's (`sopt_ondemand.swift`), and the passes from `mandatory-inlining` up to
`mandatory-performance-optimizations` run

- on the program's own functions, always, also on those that nothing calls: each error in them is
  reported;
- on the library's only when something needs the body: a call from a function that is needed, a
  specialisation, the vtable or deinit of a class of which there is an object or that a key path,
  a cast or a metatype names, the witness table of a value in an existential (it becomes `shared`,
  or it would go as a dead external one), a key path, a global's initialiser, a name in
  `linkedFunctions`.
  **Errors in library functions that nothing needs are not reported.** They have no bodies after
  `sil-deadfuncelim`.

The result doesn't depend on who asks first. Mandatory inlining only takes bodies as they are after
their own mandatory inlining, and a function comes back into the module's list at its old place. To
see whether a difference comes from this, `SWALLOW_EAGER=1` turns it off in `tools/swallow/compile`.

A body from another module makes a function external (`BridgedLinkage.withExternal`), so that it
goes again when nobody uses it any more, and destroys in it stay where they are.

`preservesDebugInfo` is -Onone: a `debug_value` counts as a use, and no function's
`shouldOptimize` is true (`NsilModule.optimizes`), which `mandatory-destroy-hoisting` and
`mandatory-allocbox-to-stack` ask for. The module needs the feature `.Embedded`
(`ast.features`): without it classes and closures aren't specialised.

## Which C++ passes matter

199 of the 321 runs in swiftc's performance pipeline are passes in C++. `sil-deadfuncelim`,
`serialize-sil`, the inliner (`early-inline`, `inline`), `devirtualizer`, `sil-combine`, the
`simplify-cfg` family, SROA, `dce`, `copy-propagation`, `arc-sequence-opts`, the motion of retains
and releases, `loop-rotate`, `loop-unroll`, `array-count-propagation`, `bcopts`, `redundant-phi-elimination`
and `phi-expansion` are written (`soptPerformancePasses` in `sopt_registry.swift`); `manager.run` returns the others as
missing. What they are worth to Wiffer, measured with swiftc itself
(`-Osize -Xllvm -sil-disable-pass=...`; instructions without debug variables, and bytes of
machine code):

| passes in C++ | cat | fetch | kernel |
|---|---|---|---|
| all | 44,195; 35,996 B | 226,468; 329,422 B | 973,395 |
| none | 59,014; 37,726 B | 189,883; 298,822 B | doesn't compile |
| dead functions, simplify-cfg, sil-combine, the inliner, SROA, DCE | 44,656; 35,938 B | 213,181; 299,396 B | swiftc aborts |
| these and ARC (arc-sequence-opts, retain and release motion) | 44,620; 35,788 B | 209,744; 294,385 B | 881,067 |
| **lib/silopt in place of the whole pipeline** (`WIFFER_SILOPT=all`) | 38,799 | 173,024 | 727,468 |

That build, kernel and all of /bin, passes Wiffer's harness. swiftc stops at
`-Xfrontend -disable-sil-perf-optzns` for it: after the diagnostic pipeline with its
specialisation, before the first performance pass.

With lib/silopt, calls and reference counting come to 2761 and 629 in cat (swiftc: 2736 and
631), 7212 and 4905 in fetch (6990 and 4866), 34,022 and 23,410 in the kernel (33,094 and
22,953). The passes take 18 s and 0.5 GB for the kernel, 20 s and 0.7 GB for js, and 48 s and
1.6 GB for browse with its 2.1 million instructions, when silroute is built with `-O`.

Machine code of both, made by our back end (bytes of `.text` and `.rodata`):

| | swiftc's passes | lib/silopt |
|---|---|---|
| fetch | 368,555; 14,930 | 369,508; 14,922 |
| js | 2,466,260; 335,224 | 2,434,919; 348,409 |
| kernel | 1,897,477; 106,549 | 1,862,336; 110,955 |
| browse | 6,914,593; 484,302 | 6,865,836; 506,636 |

Compare these and not the files: those have a symbol table, and our names of specialised functions
are longer (72 KB in js, 213 KB in browse). `loop-rotate` alone makes the code bigger, with swiftc's passes as with
ours (8.2 and 12.8 KB in fetch); `bcopts` needs it.

For the kernel the row above it also has `devirtualizer` and `serialize-sil`; without the latter
swiftc's verifier stops. Without `sil-deadfuncelim` generic functions are left, which is an error
in Embedded Swift. Without any, `fetch` has 2.2 times the calls and 1.6 times the reference
counting. The other passes add nothing that shows in size. How fast the code is was not measured.
The option matches parts of names, so `devirtualizer` also turned off two passes that are here.

Missing, in the pipeline's order:

- **loops and arrays:** `for-each-loop-unroll`, `cowarray-opt`, `array-property-opt`
- **values and code:** `outliner`, `performance-constant-propagation`, `condition-forwarding`,
  `early-codemotion`, `late-codemotion`, `string-optimization`, `code-sinking`
- **memory and objects:** `access-enforcement-release`, `access-enforcement-opts`,
  `access-enforcement-dom`, `access-enforcement-wmo`,
  `global-property-opt`, `let-properties-opt`, `alloc-stack-hoisting`
- **functions and modules:** `differentiability-witness-devirtualizer`, `performance-linker`, `cmo`,
  `dead-arg-signature-opt`, `function-signature-opts`
- **for IRGen, which we don't use:** `optimize-hop-to-executor`, `lower-hop-to-actor`,
  `sil-debuginfo-gen`, `sil-thunk-lowering`, `preserve-always-emit-conformance-metadata`,
  `irgen-prepare`, `loadable-address`

## Differences from upstream

- The generic specialiser does whole specialisation only: no partial specialisation (off by
  default upstream), no prespecialised or exported specialisations of a library.
  It ends as upstream's does: a function's history says which calls it was made for, and a
  call whose types only grow in it, or are too deep or too many, stays generic. In Embedded,
  `embedded-swift-diagnostics` reports what is left (`embedded_call_generic_function`), and
  tables end with `embedded_infinite_class_specialization` and
  `embedded_infinite_conformance_specialization`.
- `@_semantics("optimize.sil.specialize.generic.size.never")` is not asked about, since the
  module doesn't say which functions are compiled for size. Embedded ignores it anyway.
- `closure-lifetime-fixup` reports an error for `copy_block_without_escaping` (Objective-C).
  With opaque values it keeps copies that upstream elides.
- `definite-init` reports an error for the async initialisers of an actor, where upstream adds
  `hop_to_executor`, for those that fail after some of `self` is there, and for a distributed
  actor's isolation. It doesn't diagnose stores to
  `@_compilerInitialized` properties. A superclass's property with an `init` accessor and no
  setter is an error wherever a subclass assigns to it; upstream stops at an assertion for some.
- Constant propagation doesn't touch checked casts (upstream's `CastOptimizer`), polymorphic builtins
  (`generic_add`), integers above 128 bits, arithmetic on 80-bit floats, or anything with 128-bit floats.
- `diagnose-unreachable` keeps the cases of unavailable enum elements.
- Checked truncations whose sign bit is known are not simplified in the mandatory passes.
- Calls that take a key path written down in the same function become direct accesses, and
  `_storedInlineOffset` a constant. As upstream, not for subscripts that capture values. Missing is
  `_kvcKeyPathString`, which only Objective-C has a use for.
- The devirtualiser gives up where upstream would convert arguments with more than a cast
  of references or addresses, and does no speculation on classes.
- `classifyDynamicCast` says "may succeed" for bridged, imported and generic class types.
- SIL text prints a requirement without its argument labels, so `init(_:)`,
  `init(clamping:)` and `init(truncatingIfNeeded:)` of `BinaryInteger` look the same. A call of a
  witness or class method that fits two different implementations stays as it is; picking
  one made inlining endless. If the call's declaration has its labels (`Decl.nsilFullName`, which a
  client that makes SIL in memory sets), a witness from text is chosen by the labels in its
  mangled name. For the library's text `tools/swallow/silcorpus/label_requirements.py` puts them
  back (`!labels.truncatingIfNeeded`, lib/silload); a program's own calls have none.
- Specialisations that the standard library already contains are not reused: they are found by
  their mangled names. Ours are made again from the generic body.
- Inlining after the diagnostics turns `copy_addr [take]` of a type that has become trivial
  into a copy. Upstream keeps the take, although the memory may be initialised only once in front
  of a loop with the call.
- Names of specialised functions spell identifiers out and use a type's printed form where
  upstream has a mangled type. They are unique and stable, but not upstream's.
- `sil-combine` leaves out existentials, key paths, Objective-C and casts of
  addresses, and doesn't bring back an owned value that something consumed. It splits a load
  that several borrows use, where upstream keeps it.
- `simplify-cfg` doesn't thread jumps through checked casts.
- `loop-rotate` has no options for loops of one block or without a limit on size.
- `phi-expansion` leaves a struct alone that goes through more than 128 phis.
- `destroy-addr-hoisting` leaves `x = x`, and a copy whose source only the old value keeps alive, in
  one piece; upstream splits every copy over an old value.
- `destroy-addr-hoisting` leaves memory alone that is read through `index_addr` or
  `tail_addr`, or that a box is loaded from, and doesn't make a load of a type with more than
  1000 stored fields a take. Neither does it move destroys over a critical edge.
- `bcopts` asks for more than upstream before a check goes or moves, and leaves out what only helps
  LLVM; the top of `sopt_bounds.swift` has the list. A check that moves in front of a loop
  can still trap before output that the loop would have made, as with swiftc.
- `lower-aggregate-instrs` splits only what upstream's size limit allows; a value type with a
  `deinit` stays whole there and in SROA.
- The `devirtualizer` pass looks at calls only, not at `partial_apply`, and doesn't use the exact
  type that a cast proves.
- `arc-sequence-opts` has no second round that freezes the releases at a function's end, has a
  limit on work instead of on the function's size (10,000 instructions), and skips functions
  with a cycle that is no loop.
- Retains and releases don't move in a function with critical edges.
- `copy-propagation` leaves borrow scopes as they are.
- `semantic-arc-opts` does only what `copy-propagation` and `copy-to-borrow-optimization` don't: it
  converts owned phis and aggregates to guaranteed ones, in whole webs, also around loops, where
  upstream needs a copy on every edge. In `fetch` that is 248 of 4734 instructions that count
  references; upstream's pass saves swiftc 84 of 4700 there.
- A class's destructors, as callees of a release, include those of its subclasses.
- Which node LLVM picks as the post-dominator tree's root in an endless loop can differ.
- With one file at a time, a witness of a private protocol is only known if the conforming type
  is private, too; upstream asks for the witness's own access level, which the module lacks.

## Testing

`./run.sh --hosttest silopt`: the analyses against naive algorithms on random graphs, passes
on functions made by hand and on small modules in SIL text (`tests/silopt_sil_tests.swift`),
the pass manager, the verifier, FileCheck (`tests/silopt_filecheck.swift`), and upstream's own
tests.

**Upstream's tests** (`tests/silopt_upstream.swift`): each RUN line of each `.sil` file in
`vendor/swift-tests/SILOptimizer` that is plain sil-opt with passes that are here. The passes
run on what `lib/silload` makes of the file, the verifiers look at the result, and FileCheck at
what silload prints. `tests/upstream-floor.txt` has the outcome of every applicable case, with a
reason for each that isn't `ok`; a case that gets worse fails, one that gets better asks for a
new line. `SILOPT_ONLY=name` runs matching files and says what happens to each run,
`SILOPT_PRINT=1` prints the module, too.

**Whole programs** (`tests/silopt_corpus.swift`), only if asked for: every pass alone on a
fresh copy, the verifiers after it, and how much it changed.
`remove-silgen-lifetimes` alone leaves a value consumed twice in some raw functions (243 of the
kernel's). That is upstream's behaviour: sil-opt makes the same SIL and its verifier stops
there. No pipeline has the pass. `let-property-lowering` traps on raw SIL, as in upstream.

    SILOPT_CORPUS=a.sil,b.sil     SIL that swiftc printed (build/silcorpus, uncompressed)
    SILOPT_DECLS=Swift.decls      build/silcorpus/Stdlib/Swift.decls
    SILOPT_PASSES=a,b+c           only these; b and c on the same copy; @diagnostic, @performance
                                  and @lowering are what is here of a pipeline
    SILOPT_STDLIB=Swift.sil       bodies and tables of the library, on demand (`sil-opt
                                  -module-name Swift Swift.swiftmodule/x86_64-….swiftmodule`)
    SILOPT_LINK=names             as the frontend links in Embedded Swift: with these functions,
                                  one a line; prints which functions there are at the end
    SILOPT_OVERLOAD=a,b           which requirement is meant where the text leaves it open: the
                                  one whose witness has `a` in its name, or else `b`
    SILOPT_ONONE=1                the passes with the options of -Onone. SILOPT_PASSES=@onone is the
                                  whole pipeline on raw SIL (-emit-silgen)
    SILOPT_OUT=out.sil            writes the module after the passes
    SILOPT_VERBOSE=1              each error and each function that differs; SILOPT_PRINT=1: its text

**In a program:** `silroute object ... --optimize` (`build-silroute.sh --silopt`) runs the
performance and lowering pipelines on what swiftc prints before its own (`-Osize -Xfrontend
-disable-sil-perf-optzns -emit-sil`: canonical SIL with ownership, after its specialiser). The
variables that help there are at the top of `tools/swallow/silroute/silopt/optimize.swift`.
`silroute object ... --silgen <Swift.sil>` starts from `-emit-silgen` text and runs the -Onone
pipeline; `<Swift.sil>` is the library as for SILOPT_STDLIB. `OPTS=Silgen STDLIB_SIL=<Swift.sil>
answers.sh` compares answers.
`OPTS=Ours tools/swallow/silroute/answers.sh` compares what programs answer, and
`WIFFER_COMPILER=sil-route WIFFER_SILOPT=1 ./build.sh` builds /bin like that,
`WIFFER_SILOPT=all` the kernel as well (`wbuild --compiler sil-route --silopt 1|all`). After
linking, `silroute check` looks whether all that the optimized functions use is in the program:
`--outline` writes what that is after the passes, before the lowering sees the module.

`tools/swallow/silroute/silopt/traps.sh` runs loops over arrays (`traps/bounds.swift`) with ranges
that trap at the first, a middle or the last index, are empty or overflow, as built by swiftc
with -Onone and -Osize and by us. Ours has to trap exactly if the first does, and may lose no more
output before the trap than the second.

**Against upstream:** `SILOPT_ORACLE=<path of sil-opt>` with either of them also runs the
toolchain's sil-opt with the same passes and compares function by function, with the types and
ownership of all values, new functions by their bodies, and tables. `SILOPT_RUN='-pass …'` runs that on every
file instead of the RUN lines, `SILOPT_NAMES=1` prints the pairs of names for
`tests/upstream-names.txt`, with which FileCheck lines can name specialised functions.
(`sil-opt` is `swift-frontend` under that name.) Sil-opt doesn't read all that swiftc prints for
a whole module: static stored properties, `@lifetime`, `[clang]`, globals named by `$e...vp`,
some internal classes, and `argno` in functions with inlined code have to be edited out first,
and a few bodies dropped. Text is no oracle where the program calls a requirement or method
that differs from another only in argument labels: SIL prints neither, and sil-opt takes the first.
