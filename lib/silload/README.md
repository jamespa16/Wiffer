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
  typealiases, labels, `@escaping`, `T...`. The tests take it out of the original too.
- The Swift declarations at the top, imports, the list of visible declarations, the map of file
  names. `text(declarations:)` takes them from the caller.
- `any AnyObject` prints as `AnyObject` (once in upstream's tests).

## What doesn't load

None of it is in Wiffer's programs that were tried (hello at Onone, Osize and Raw).

- ObjC blocks (`init_block_storage_header`), `@_opaqueReturnTypeOf`, differentiability witnesses
  and functions, coverage maps, default override tables, specialized witness tables, builtin
  conformances.
- `_ArrayBuffer._storage` and `_HeapBuffer`: upstream's tests are for the macOS standard library;
  ours has `_ContiguousArrayBuffer`.
- Fields of C and C++ types.
- A stored function whose type mentions the type's parameters (`let next: (inout State) -> T?`):
  upstream lowers it as `@substituted <A, B> ...`, NativeSIL's `lower` doesn't.

## Tests

`./run.sh --hosttest silload`: fixtures, hand-written modules, one error case per message, all of
`vendor/swift-tests/SILOptimizer` through the vendored verifier, mutants, and round trips.
`fixtures/module.sil` is a whole program (`module.swift`), `fixtures/printing.sil` what sil-opt
makes of hand-written functions, `fixtures/Swift.decls` the standard library's header, trimmed.

The 32 functions that the vendored verifier rejects are in `upstreamRejects`; sil-opt rejects them
for the same reasons.

`SILLOAD_FILES=<files or directories>` with `SILLOAD_LIB=build/silcorpus/Stdlib/Swift.decls` loads
other files; `SILLOAD_PRINTED=1` for what a compiler printed, `SILLOAD_PRINT=1` to print it back and
compare, `SILLOAD_NOVERIFY=1` to leave out the verifier.
