# lib/nativesil: SIL as Swift objects

The public API of swiftc's Swift `SIL` module (`Function`, `BasicBlock`,
`Instruction`, `Builder`, `Type`, `Cloner`, ...) over storage of our own.
Upstream's module is a thin layer over C++ objects. Here its sources are compiled
from `vendor/swift-compiler-sources/Sources/{Basic,AST,SIL}`, almost unchanged, and
**the bridging layer below them is what this library implements**:
`BridgedInstruction`, `BridgedBasicBlock`, `BridgedType` and the others are Swift
structs with the members that the C++ headers declare. So the API is upstream's by
construction, and a new upstream version is a merge, not a rewrite.
SELF_HOST_ROADMAP.md SH5 is the plan it belongs to.

Not here: reading or printing SIL text (`lib/siltext`), and the pass manager, the passes
and the analyses that are C++ upstream (`lib/silopt`).

## Files

| file | what |
|---|---|
| `nsil_object.swift` | `NsilObject`, the base of all nodes; memory pools |
| `nsil_nodes.swift` | values, operands, instructions, blocks: links and lists |
| `nsil_module.swift` | `NsilModule`: functions, globals, tables, debug scopes |
| `nsil_types.swift`, `nsil_generics.swift` | `NsilASTContext`: interned types, signatures, substitution, conformances |
| `nsil_decls.swift` | declarations, and how a client registers them |
| `nsil_sil_types.swift` | what passes ask of a lowered type: trivial, loadable, fields, cases |
| `nsil_bridge.swift`, `nsil_inst_bridge.swift`, `nsil_basic_bridging.swift` | the `Bridged...` structs |
| `nsil_rules.swift` | memory effects, ownership of values and operands (upstream's C++ rules, cited) |
| `nsil_builder.swift` | `BridgedBuilder`; `NsilInstSpec`, any instruction from data |
| `nsil_context.swift` | `NsilContext`: change notification, erasing, lookup; `NsilPassContext` |
| `nsil_cloner.swift`, `nsil_debug.swift`, `nsil_sets.swift`, `nsil_print.swift` | cloner, debug info salvage, node sets, descriptions |
| `nsil_tables_generated.swift` | the 240 instruction kinds and 290 builtins with their properties (`tools/swallow/gen_nsil_tables.py`) |
| `nsil_casts_generated.swift` | casts to protocols (`gen_nsil_casts.py`) |
| `nsil_diags_generated.swift` | upstream's SIL diagnostics: ids, kinds and texts (`gen_nsil_diags.py`) |

Of upstream's files, `Basic/*`, `AST/*` and `SIL/**` are all compiled. Only the two
`Registration.swift` are not. No file had to be written anew; what is patched and why
is in `vendor/swift-compiler-sources/PATCHES.md`.

## Rules for a client

- **The module owns everything.** Nodes have an immortal reference count, so passing
  them around costs no ARC, there are no cycles, and nothing is freed by a release.
  `NsilModule` frees its nodes when it is released, without recursion. No reference to
  a node may be left then, not even one that is only waiting for its release: keep the
  module in a scope outside the code that uses it. The same holds for declarations and
  `NsilASTContext`: a class that stores both declares the module and the context last.
- An erased instruction stays readable (`isDeleted` is true) until the client
  calls `module.flushDeleted()`, which it should do between passes. After that not even
  a release may touch it: an unoptimised build releases a local variable at the end of its
  function, long after its last use. Flush where no variable holds an erased node, that
  is, outside the function that did the erasing. libgmalloc finds mistakes.
- One `NsilASTContext` per compilation: types are interned in it, and equal types are the
  same pointer.
- Nothing here checks SIL that comes from a file. `NsilModule.append` returns nil where an
  instruction can't be right; the caller has to have checked names, numbers and types.

## Declarations

SIL text names nominal types without always saying what is in them, so a client
registers them: `ast.makeStruct(name, in: module, signature)`, `makeEnum`, `makeClass`,
`makeProtocol`, then `nsilSetFields`, `nsilSetCases`, `nsilSetSuperclass`, `nsilSetTraits`,
and `declareConformance`. Declarations are objects, not names: a program's type and a
stdlib type of the same name are two declarations in two modules, and it is the client
that decides which one a name means.

`ast.declProvider` is asked once, the first time that somebody wants to know what is in
a declaration without a layout. If it adds nothing, the type is **unknown**: loadable, not
trivial, without a list of fields or cases (`getNominalFields` is nil, which upstream's
passes know from resilient types). `nsilSetTraits` can say that such a type is trivial,
address-only or move-only without giving fields. A later registration counts, too:
nothing about types is remembered across a change of a declaration.
`nsilSetAlignment` and `nsilSetRawLayout` keep what `@_alignment` and `@_rawLayout` say, for whoever
computes layouts in memory.
`ast.stdlibDeclProvider` is asked for a type of the standard library that nothing has named
so far, when a pass makes, say, an `Optional`.

## Making instructions

By hand: upstream's `Builder`, with an `NsilPassContext`. From data, such as SIL text:
fill an `NsilInstSpec` and call `module.append(spec, to: block)`. It takes every kind.
`flags` are the bits of `NsilBit`, `small` is a field's or case's index. Append blocks so
that a value comes before its uses (reverse post-order), since the ownership of
forwarding instructions follows from their operands. `setUseOrder` and
`setPredecessorOrder` restore the list orders of a file.

What an instruction keeps where: one word `nsilPayload` (the function, global or
declaration; an integer; text, with its length in `small`; an apply's substitutions),
`small`, `flags` (bit 0 deleted, 1 nonatomic, 2 references dropped, from 8 the kind's
own), and, for the kinds that need it, an `extra` object (`NsilApplyExtra`,
`NsilDebugExtra`, `NsilDetailExtra`).

## Memory

128 bytes per instruction, 32 per operand and 32 per successor. With blocks, a
function of 100000 small instructions takes 174 bytes per instruction. `browse`, our
largest program, has 5.7 million instructions at `-Osize`, which would be about
900 MB at once, so a compiler has to work function by function.

## Verifying and testing

- `nsilVerify(function, context)` runs upstream's Swift verifier. Errors go to
  `module.verifierErrors`. It checks forwarding, borrowed-from, phis and
  `begin_borrow`; the bigger part of upstream's verifier is C++ and not here. It can still trap
  where upstream calls `fatalError`.
- `nsilRunTest(name, ...)` runs upstream's in-IR tests (`specify_test`), which print.
- `./run.sh --hosttest nativesil`: 1 minute, 1 GB for the compiler.
- Upstream's passes run on this library in `lib/silopt`, which also has more checks
  of a function (`sopt_verify.swift`).

## Known differences

- `project_box` instructions are the same only if their field indices are.
- `BridgedConstExprFunctionState` knows literals, structs, tuples and simple builtins
  only, not all of C++'s ConstExpr.
- `findPointerEscape` follows addresses approximately.
- Salvaging debug info: `pack_element_set` and folding a checked truncation of a literal
  are missing; the operand becomes undef or the builtin is cloned.
- `ThunkInst` is no `SingleValueInstruction`, as in upstream's Swift.
- Functions that make parsed declarations are cut (PATCHES.md, parsed-decls).

## Lowering

SIL text has lowered types, but the types of fields, payloads and what replaces a type parameter
are formal ones, so `lower` (`nsil_sil_types.swift`) does what TypeLowering and SILFunctionType.cpp
do for them:

- `lower(type, pattern:, in:)`: the pattern is the type as it is declared, in terms of the
  parameters of the signature `in`. A function in a generic type, `let f: (T) -> [U]`, becomes
  `@substituted <A, B> (@in_guaranteed A) -> @owned Array<B> for <T, U>`: one parameter per mention,
  with `AnyObject` and what the generic types around it require (`Set<A>`: `A : Hashable`).
- A tuple is passed and returned element by element. Optional holds a lowered value; other generic
  arguments stay formal.
- `BridgedASTType.substLowered`: substitution in the type of a value. `T` replaced by a function is
  the function with every parameter and result abstract, unless it is thin; a metatype is thick.
  The cloner does this for `BridgedType`.
- The payload of `case early(offset: Int)` is a tuple of one element, `(offset: Int)`; that of
  `case late(Int)` is an Int.
- Packs in stored function types are not generalized.

Checked against upstream by `lib/silload/fixtures/lowering.sil` and the corpus.
