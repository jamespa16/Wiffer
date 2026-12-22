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
| `sopt_verify.swift` | checks after a pass: blocks, dominance, stack nesting, lifetimes |
| `sopt_inline.swift`, `sopt_devirtualize.swift`, `sopt_closures.swift` | inlining, method calls to direct calls, folding and deleting closures |
| `sopt_constfold.swift`, `sopt_casts.swift`, `sopt_arrays.swift`, `sopt_stack_nesting.swift`, `sopt_values.swift` | builtins of literals, whether casts succeed, array semantics calls, stack order, lifetimes and names of values |
| `sopt_mangle.swift` | names and declarations of specialised functions |
| `sopt_specialize.swift` | what is **missing**: the generic specialiser and key path projection |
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
- `functionLoader` supplies bodies of functions that are only declared; `typeLayout` and
  the other closures in `SoptOptions` are questions for a code generator, with a safe
  answer if nobody sets them.
- `maxPasses` and `maxSubpasses` stop early, to find the change that breaks something, and
  `disabledPasses` and `simplifyOnly` are upstream's `-sil-disable-pass` and
  `-simplify-instruction`.
- No variable may hold an instruction while a pass can erase it (lib/nativesil/README.md).

## Which passes need ownership SSA

swiftc lowers ownership at the end of the "ClosureSpecialize" pipeline. The passes in
`soptOwnershipPasses` do nothing after that; `release-devirtualizer` does nothing before it;
all the others work on both forms. The lowering itself, the module pass
`ownership-model-eliminator`, is C++ upstream and Swift here (`sopt_ownership.swift`). After
it the pass manager also lowers functions that are loaded later, and inlining a body with
ownership into a function without lowers the clone.

## Differences from upstream

- The generic specialiser, `specializeClassMethodInst` and its relatives, and key path
  projection answer "can't". So `mandatory-performance-optimizations` leaves generic code.
- The devirtualiser gives up where upstream would convert arguments with more than a cast
  of references or addresses, and does no speculation on classes.
- `classifyDynamicCast` says "may succeed" for bridged, imported and generic class types.
- Names of specialised functions spell identifiers out and use a type's printed form where
  upstream has a mangled type. They are unique and stable, but not upstream's.
- A class's destructors, as callees of a release, include those of its subclasses.
- Which node LLVM picks as the post-dominator tree's root in an endless loop can differ.

## Testing

`./run.sh --hosttest silopt`: the analyses against naive algorithms on random graphs,
passes on functions made by hand, the pass manager, the verifier, and the FileCheck that
the tests use (`tests/silopt_filecheck.swift`).
