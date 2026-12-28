# lib/silgen: SILGen

From lib/swallow's checked tree to raw SIL in lib/nativesil, as `swiftc -emit-silgen` makes
it for Embedded Swift (SELF_HOST_ROADMAP.md SH9). Prefix `Sgn`/`sgn`.

```
let e = SgnEmitter(sema, moduleName: "main")
e.stack = 8 << 20            // of the thread it runs on; 1 MiB if not set
e.emitModule(main: file)     // e.module; e.errors has what couldn't be made, and where
```

`beginLibrary()` and `load(_:)` make a library's functions one by one, when something asks
for them. Nothing may use the module after its `SgnEmitter` is gone.

## Recursion on the input's depth

The rule for `lib/` is no recursion on input depth. SILGen is an exception: it follows the
tree by calling itself, as upstream does, for expressions, places, statements and patterns.
What makes that safe:

- `SgnFunction.isTooDeep`, asked at each level of these, is true once half of `stack` is
  used. The program is then an error with a place ("nested too deeply"), and the rest of the
  module is made. There is a limit of 1,000 levels besides.
- The other half is for what isn't asked: functions that go through written tuples and
  patterns, types and names. The front end limits how deep those are (96 brackets and a
  tree of 768 levels for 1 MiB: `SwlLimits`; types: `SwlTypes.maxDepth`).
- What local functions capture of each other, and cleanups, are lists, without recursion.

A level is expensive: about 7.4 KB for an operator or call in an argument (arm64 host,
`-Osize`). A program with 1 MiB of stack so gets about 70 of them inside each other: `x + x + x`
with 100 terms is an error there, and needs a larger stack.

`tests/silgen_tests.swift` has a deep program for each path (`silgenDeep`;
WIFFER_SILGEN_DEEP=1 lists what became of each). It runs them on 1 MiB.

## The same output every time

Stage 2 has to equal stage 1 byte for byte (SH10), and a hash table's order is another one in
every run on the host and yet another in Wiffer. So in every library of the compiler nothing goes
in the order of a Set, a Dictionary or addresses that can reach the output. Making a type counts,
too: it gets a number, and `compareTypes` orders some types by theirs. `SWALLOW_ORDER=1`
with the compiler's own sources lists every place that asks for such an order.

## Comparing with swiftc

In `tools/swallow/silgen`; `SILGEN=` names the binary, `fixtures.sh` and `generated.sh` need swiftc.

- `fixtures.sh [name...]`: the programs in `tests/cases`, each function against
  `swiftc -emit-silgen`; every difference is counted by cause and named.
- Whole programs (the kernel, 19 /bin programs, the browser, the standard library) were last
  compared at the merge of SH8's ca6fb45, with the fixtures and all generated programs named below.
- `WIFFER_COMPILER=swallow ./build.sh` puts a kernel and programs on the ISO that came from
  source to object without swiftc: those in `tools/swallow/compile/PROGRAMS`. The rest and the
  linker are the default build's. `swallow-programs`: without the kernel.
- `stdlib.sh`: the standard library against swiftc's SIL of it (`tools/swallow/silcorpus/stdlib.sh`
  writes that). It fails on a global or table that differs and isn't in `stdlib.explained` with
  exactly that difference and a reason, and on other numbers of functions than that file has.
  Run it after every change here: a wrong global of the library is in every program.
- `casts.sh`: casts of arrays (`[(A, B)]` given as `[(x: A, y: B)]` is one), which Embedded Swift
  refuses at the end of a build of several minutes and without a place. Seconds.
- `generated.sh accesses [part...]`: reads, writes, calls and `inout` arguments through every
  combination of properties and subscripts that `accesses.py` makes (7 parts, a fixed seed).
  `tests/cases/accesses.swift` is a small sample of them.
- `generated.sh patterns [seed...]`: random patterns in `switch`, `if`, `guard` and `for`, over
  values of every kind (`patterns.py`).
- `generated.sh cleanups [seed...]`: random functions and initialisers that leave with values
  alive: calls that throw in arguments, literals, tuples and half-done initialisers, `defer`,
  loops, `do`, over copyable, noncopyable and generic types (`cleanups.py`, 150 functions and 50
  types a seed). What swiftc refuses or crashes on is taken out and counted.
- `generated.sh generics [seed...]`: random generic functions, each used with two sets of types
  put in: functions in functions, tuples and metatypes in other abstractions, typed `throws`,
  noncopyable types (`generics.py`, 100 functions a seed, each used twice).
- `generated.sh expressions [seed...]`: random typed expressions and statements
  (`expressions.py`). `tests/cases` has a small sample of each.
- `compare.py OURS THEIRS`: the same for two files of SIL. It compares functions, vtables,
  witness tables, globals and initial values. Property descriptors aren't made; they are
  counted.

## Known gaps

Of this commit, found by running it on programs that the tests don't contain. An entry goes
when its fix comes in.

### Crashes or doesn't end

- None known. An expression or access that needs itself is an error with a location.

### Wrong without a message

- None known from SILGen. A tree that the checker gets wrong gives SIL that is as wrong; the
  known ones are in `lib/swallow/README.md`.

### Invalid SIL that the verifier reports

- stdlib: Cell and ConstCell (`@_rawLayout`).

### Refused with an error and a location

- Collection casts with `as?`; parameterised existentials (`any Q<Int>`); key paths with
  subscripts, AnyKeyPath, PartialKeyPath; tuples nested deeper than 50; weak in a value without
  an address; some conversions of function types, such as a closure's object as a protocol that isn't
  only for classes, or one protocol as another; C parameter forms; tuples yielded; derived
  CodingKey; parameter packs.
- From the checker: property wrappers, dynamicMemberLookup, dynamicCallable, `any P.Type.Type`.
- stdlib: 10 functions (casts of an existential to a native object, makeBorrow,
  addressOfBorrow, `@_rawLayout`).

### Another text than swiftc's, the same meaning

- No swift_willThrowTyped for generic errors (a debugger hook) and no temporary for them; no
  destroy_addr of an enum in memory in the branch where it has no payload (nothing is alive
  there); order in thunks; the name of an inherited initialiser's tuple parameter in
  memory.
- A `borrowing` copyable parameter that is consumed as a whole (an error in Swift) is taken out of
  its wrapper earlier; a `consuming` tuple before its element's address is taken (the passes
  trap on `tuple_element_addr` of a wrapped tuple); a closure that returns a captured one (an error in Swift) loads it first.
- Opaque results printed
  as the underlying type; [weak_imported], [_specialize], [export_implementation] of
  declarations.
- `some P` that is only for classes is returned in memory, not as an object; a `Self` that a
  method of an opened object returns goes through alloc_stack, not alloc_box.
- Where a borrow ends in the getter of a key path to a stored function; `ignored_use` of a
  tuple's elements in some autoclosures.
- The type printed after `class_method`'s constant (`Optional<C>` for `C?`; `Int...`,
  `@autoclosure`, `consuming` in functions' types).
- Another type inferred by the checker, so other SIL: `f({ p in s }, { (g: @escaping (Int)
  throws(F) -> S) in 1 })` with `f<U>(_: U, _: (U) -> Int)`; swiftc takes the throwing type for U.
- The substitution in the type of an override's thunk
  (`Optional<A> for B` as `A for Optional<B>`).
- The standard library's globals and tables: `tools/swallow/silgen/stdlib.explained`.
- The conformance of a generic superclass names its parameters `τ_0_0`, not `T`, in a subclass's
  table; `super.init` that an initialiser nobody wrote calls with a tuple for a generic parameter
  has one temporary less.
- Notes of messages aren't compared.

### On purpose

- `q ? (try a(), try b()).0 : c` into memory, for a generic type: if `b` throws, what `a` gave is
  destroyed. swiftc leaks it; its own memory verifier stops on a function that returns it.
- swiftc gives several closures as initial values in one declaration (`var a = 1, f: (Int) ->
  Int = { $0 }, g: (Int) -> Int = { $0 + 100 }`) the same name, so g runs f: the program prints
  1 1, right is 1 101 (snapshot 2026-11-01). Swallow names each after its own variable.
- In `q ? (x, try f()).0 : x`, the same with `if`, and `.some((x, try f()).0)` as a case of
  one's own, swiftc doesn't destroy the generic `x` when f throws; its verifier stops at some of
  these. Ours destroys it.
- Property descriptors aren't made: only other modules' key paths ask for them, and Embedded
  Swift has none of these. swiftc makes the accessors that only a descriptor names, too (two
  functions in browse).
