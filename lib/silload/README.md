# silload: SIL text into NativeSIL, and back

DEPS: `siltext` (the text), `nativesil` (the module). Host and Wiffer. Names `Sld`/`sld`.
`sld_context.swift` lists the files.

    let r = StxReader(ctx, bytes, mode: .printed)         // or .source: hand-written
    let l = SldLoader(table)                              // StxTypeTable of the headers
    for e in l.load(items) { ... }                        // [SldError]; the rest is loaded
    SldPrinter(l).text()                                  // the module
    SldPrinter(l).text(function)                          // one function, as upstream prints it
    for e in sldVerify(function, context) { e.text }      // whoever made it; [] if it is valid

- **Order.** `load(items)` goes by `SldLoader.phase`: stage and imports, functions without
  bodies, globals and scopes and properties, tables, then bodies. So the module's functions
  are in the order of the text. For one body at a time: `declare`, `loadBody`, and
  `module.eraseBody` when done with it.
- **Errors** name the item and the number of the instruction. A body that fails is taken out
  again; its function stays a declaration. Nothing is dropped silently: what NativeSIL has no
  place for is an error ("NativeSIL has no ...") or an attribute kept as text.
- **Lifetime.** The loader owns module and contexts and must outlive every reference into them
  (nativesil's README.md). That includes `Function`s: a dictionary of them that is destroyed
  after the loader writes to freed memory.
- **Checks while loading:** types of operands against what the text says, arguments against the
  callee, block arguments, definitions before uses, numbers of results.
- **Labels.** Upstream prints `BinaryInteger.init(_:)`, `init(clamping:)` and
  `init(truncatingIfNeeded:)` alike. A requirement may have its labels after its kind, which only we
  read: `#BinaryInteger.init!allocator!labels.truncatingIfNeeded`, or `!labels._` for none. They
  are in the declaration's `nsilFullName`; the printer doesn't write them.
- `l.declaresVariables = true` while a program's own bodies are loaded gives `debug_value`,
  `alloc_stack` and `alloc_box` a declaration with the variable's name. Off for the library's.
- `module.hasLoweredAddresses = false` before loading a file for `-enable-sil-opaque-values`.
  Printed files don't say so.

## Printing

`SldPrinter` walks NativeSIL and makes siltext's model, which siltext prints. Nothing of the
original is kept to help it, except names that only the text has: `SldNames` (the numbers of
opened types, names of pack parameters) and what upstream prints in comments (`nsilIsolation`,
`nsilClangName`, `nsilParameterNames`). A module that no text made prints without them.
`printsTypes` and `printsOwnership` are upstream's `-sil-print-types` and `-sil-print-ownership`.

### What printing loses

- Sugar in the interface types of members (`class_method`, vtables, witness tables): `T?`, `[T]`,
  typealiases, labels, `@autoclosure`, `T...`. The tests take it out of the original too.
- The Swift declarations at the top, imports, the list of visible declarations, the map of file
  names. `text(declarations:)` takes them from the caller.
- Whether the only, unnamed parameter of a function was written `some P`: upstream then has
  `$(τ_0_0).Iterator` and else `$τ_0_0.Iterator`, which is what we print. Next to a parameter with
  a name it is known. Once in the standard library.
- The type of an `alloc_stack`'s variable where it is the memory's own, which swiftc prints for an
  `InlineArray`. Upstream's reader drops it too.
- `any AnyObject` prints as `AnyObject` (once in upstream's tests).
- In the witnesses of Error's conformance to itself (`...TS`) upstream's own output has `$*Error`,
  a protocol as a type. We print `any Error`, which is also what sil-opt makes of it.

## The verifier

`sldVerify(f, context, lifetimes:, limit:)` tells whether a function is valid SIL, for SILGen and
the passes as well as for what was loaded. It never traps, as long as every pointer in the
function points to a live node of the module and every instruction has the payload class of its
kind. The steps are in `sld_verify.swift`; the first one that finds errors is the last to run:

1. **structure**: lists, use lists, edges, numbers of operands and targets, no critical edges, one
   return, throw and unwind at most; 2. **dominance**; 3. **types** of operands, results, arguments,
   fields, payloads, calls and casts, that a conversion between function types changes nothing for a
   caller (`incompatible`, upstream's `isABICompatibleWith`), and what is allowed only in raw SIL or only (or never) with
   ownership; 4. **flow**: stack discipline, accesses, coroutines, continuations; 5. **ownership**:
   what each operand accepts, and every value consumed once on every way; 6. **memory**: what is in an
   `alloc_stack`, an indirect argument or a yielded address is initialised before it is read,
   destroyed or returned, and gone at the end, on every way (upstream's MemoryLifetimeVerifier); 7.
   the **vendored** verifier: borrowed-from, writes while a `load_borrow` lasts, infinite loops. It
   traps on functions that the others reject, so it isn't for direct use.

`lifetimes: .incomplete` is for what SILGen makes: a value may be forgotten on the way to an
`unreachable`. Passes complete the lifetimes later. An error has the place (`bb2 #3 load`: the
fourth instruction of the third block) and the step.

Not checked, though upstream does: the type of `class_method` against the method's, which classes
`unchecked_ref_cast` can cast between, the class that `alloc_existential_box` puts its value in, that
formal accesses are to known kinds of storage, whether a function may be called more than once
after a conversion, types behind an opaque type in one, debug variables, and the initial values of globals.
Upstream doesn't check the value of a `return_borrow`; we do.

## What doesn't load

None of it is in Wiffer's programs.

- ObjC blocks (`init_block_storage_header`), `@_opaqueReturnTypeOf`, differentiability witnesses
  and functions, coverage maps, default override tables, specialized witness tables, builtin
  conformances.
- `_ArrayBuffer._storage` and `_HeapBuffer`: upstream's tests are for the macOS standard library;
  ours has `_ContiguousArrayBuffer`.
- Fields of C and C++ types.
- Fields of types that are declared in a function, unless somebody declares them: upstream prints
  `#<abstract function>Frame.kind`, but not the declaration. `StxTypeTable.add` takes one like any
  other. Ours are in `tools/swallow/silcorpus/local/<binary>.decls`: a new one in a program needs an
  entry there, or its functions fail with "the layout of the local type in ... is not known" where
  they use a field, and with "3 values for the 0 fields of $Frame: ..." where they make one.

## Tests

`./run.sh --hosttest silload`: fixtures, hand-written modules, one error case per message, all of
`vendor/swift-tests/SILOptimizer` through the verifier, mutants, and round trips.
`fixtures/module.sil` is a whole program (`module.swift`), `fixtures/printing.sil` what sil-opt
makes of hand-written functions, `fixtures/lowering.sil` how upstream lowers functions that are
stored (`lowering.swift`), `fixtures/throwing.sil` the same for typed errors (`throwing.swift`),
`fixtures/shapes.sil` small cases that the corpus had,
`fixtures/typed.sil` and `fixtures/owned.sil` what sil-opt prints with `-sil-print-types` and
`-sil-print-ownership` of functions about `@moveOnly` types and kinds of ownership,
`fixtures/Swift.decls` the standard library's header, trimmed.

`fixtures/rules.txt` has upstream's answers about each instruction of upstream's test files, `module.sil`
and `lowering.sil`: memory behaviour, whether the kind may release, the ownership that each operand
accepts and whether it ends a lifetime, and the ownership of each result. The test asks NativeSIL
(`nsil_rules.swift`) the same: 87,594 instructions in 8,899 functions, with two named exceptions.
`tools/swallow/gen_silrules.py` makes the file with the pinned compiler, whose two dump passes also run
on what SILGen makes from Swift source; `SILLOAD_RULES=<file>` compares other files with one made that
way. Not in the dump, so compared by reading only: which of the uses that accept every ownership an
operand is, and `mayRelease`'s and `maySuspend`'s exceptions for single instructions. Files that
sil-opt rejects are missing, and so are upstream's rules for NSError and COM in casts.

`SILLOAD_CORPUS=build/silcorpus` runs every binary that `tools/swallow/silcorpus/corpus.sh` wrote
instead: each body loaded, verified, printed, compared and erased. `SILLOAD_FORMS=Osize,Raw`
picks forms (or a directory). It needs `WIFFER_HOSTTEST_MAX_SECS=7200`. `fixtures/corpus-known.txt`
names the exceptions: 66 bodies of the standard library's SILGen output with unreachable blocks, and
one that prints differently.

`fixtures/not-loaded.txt` names every item of the test files that doesn't load, with the error, under
the reason. The test compares it exactly, both ways.

The verifier rejects 141 of upstream's 10,416 functions. sil-opt rejects 128 of these as well
(`upstreamRejects`); `onlyOursRejects` has the others with their reasons. The other way round there
is one, `devirtualize_coroutine_accessors.sil @utilize_begin_apply`, for its `class_method`.

`vendor/swift-tests/SIL/memory_lifetime.sil` and `memory_lifetime_failures.sil` are upstream's tests of its
MemoryLifetimeVerifier: ours (`sld_verify_memory.swift`) rejects the same 62 functions with the same
kinds of errors, and each kind as often in each function.
One rule is stricter: memory that was destroyed or taken on some way must not be destroyed again.
Upstream says nothing about that if it holds an enum with a trivial case.

`fixtures/invalid.sil` has a function per kind of error, with the first error that we find in the line
before it. sil-opt accepts none of them but the three under "destroyed twice". `brokenGraphs` does the same with changes to the graph that
no text can say. `graphMutants` changes loaded functions at random, 40 times each, and expects no trap
and the function to be valid when it's changed back; `SILLOAD_MUTANTS=1000` for more, `SILLOAD_TRACE=1`
prints what was changed.

`SILLOAD_FILES=<files or directories>` with `SILLOAD_LIB=build/silcorpus/Stdlib/Swift.decls` loads
other files; `SILLOAD_PRINTED=1` for what a compiler printed, `SILLOAD_PRINT=1` to print it back and
compare, `SILLOAD_WITH=types` or `=ownership` if it was printed with these, `SILLOAD_NOVERIFY=1` to leave out the verifier,
`SILLOAD_REJECTS=1` for a line per body and per error, to compare with another verifier.
