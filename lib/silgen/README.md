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

## Comparing with swiftc

In `tools/swallow/silgen`; `SILGEN=` names the binary, `fixtures.sh` and `generated.sh` need swiftc.

- `fixtures.sh [name...]`: the programs in `tests/cases`, each function against
  `swiftc -emit-silgen`; every difference is counted by cause and named.
- `generated.sh accesses [part...]`: reads, writes, calls and `inout` arguments through every
  combination of properties and subscripts that `accesses.py` makes (7 parts, a fixed seed).
  `tests/cases/accesses.swift` is a small sample of them.
- `generated.sh patterns [seed...]`: random patterns in `switch`, `if`, `guard` and `for`, over
  values of every kind (`patterns.py`).
- `generated.sh expressions [seed...]`: random typed expressions and statements
  (`expressions.py`). `tests/cases` has a small sample of these two as well.
- `compare.py OURS THEIRS`: the same for two files of SIL. It compares functions, vtables,
  witness tables, globals and initial values. Property descriptors aren't made; they are
  counted.
