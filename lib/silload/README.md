# silload: SIL text into NativeSIL, and back

DEPS: `siltext` (the text), `nativesil` (the module). Host and Wiffer. Names `Sld`/`sld`.
`sld_context.swift` lists the files.

    let r = StxReader(ctx, bytes, mode: .printed)         // or .source: hand-written
    let l = SldLoader(table)                              // StxTypeTable of the headers
    for e in l.load(items) { ... }                        // [SldError]; the rest is loaded
    SldPrinter(l).text()                                  // the module
    SldPrinter(l).text(function)                          // one function, as upstream prints it

- **Order.** `load(items)` goes by `SldLoader.phase`: stage and imports, functions without
  bodies, globals and scopes and properties, tables, then bodies. So the module's functions
  are in the order of the text. For one body at a time: `declare`, `loadBody`, and
  `module.eraseBody` when done with it.
- **Errors** name the item and the number of the instruction. A body that fails is taken out
  again; its function stays a declaration. Nothing is dropped silently: what NativeSIL has no
  place for is an error ("NativeSIL has no ...") or an attribute kept as text.
- **Lifetime.** The loader owns module and contexts and must outlive every reference into them
  (nativesil's README.md).
- **Checks while loading:** types of operands against what the text says, arguments against the
  callee, block arguments, definitions before uses, numbers of results.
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
- `any AnyObject` prints as `AnyObject` (once in upstream's tests).
- In the witnesses of Error's conformance to itself (`...TS`) upstream's own output has `$*Error`,
  a protocol as a type. We print `any Error`, which is also what sil-opt makes of it.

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
  entry there, or its functions fail with "the layout of the local type in ... is not known".

## Tests

`./run.sh --hosttest silload`: fixtures, hand-written modules, one error case per message, all of
`vendor/swift-tests/SILOptimizer` through the vendored verifier, mutants, and round trips.
`fixtures/module.sil` is a whole program (`module.swift`), `fixtures/printing.sil` what sil-opt
makes of hand-written functions, `fixtures/lowering.sil` how upstream lowers functions that are
stored (`lowering.swift`), `fixtures/shapes.sil` small cases that the corpus had,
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

The 32 functions that the vendored verifier rejects are in `upstreamRejects`; sil-opt rejects them
for the same reasons.

`SILLOAD_FILES=<files or directories>` with `SILLOAD_LIB=build/silcorpus/Stdlib/Swift.decls` loads
other files; `SILLOAD_PRINTED=1` for what a compiler printed, `SILLOAD_PRINT=1` to print it back and
compare, `SILLOAD_WITH=types` or `=ownership` if it was printed with these, `SILLOAD_NOVERIFY=1` to leave out the verifier.
