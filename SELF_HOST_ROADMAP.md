# Self-Host Roadmap: Swallow, Wiffer's own Swift toolchain

Every byte of Wiffer is compiled on a Linux or macOS host by the upstream
toolchain: `swiftc` (Embedded Swift) to LLVM IR, `clang` to LTO bitcode,
`ld.lld` to ELF. This document plans a **bespoke toolchain written in
Swift**:
- **Swallow** (`lib/swallow`, `/bin/swallow`), a Swift compiler.
- `lib/asm`, an assembler.
- `lib/wld`, a linker.

They are good enough to build every line of Wiffer, and Wiffer runs them.
At the end Wiffer compiles itself, inside itself, with no C, no C++, no
libc and no LLVM anywhere in the system, and Swallow is the default
compiler on the host too. The upstream toolchain is left only as the
bootstrap seed.

Swallow is built from as much of the Swift project as can run without its
C++ core:
- the Embedded **standard library**
- **swift-syntax**'s parser and its companion modules
- the **SIL optimizer passes** that swiftc already writes in Swift
  (SwiftCompilerSources)
- the Swift **test suite**

What the Swift project writes in C++ (semantic analysis, SIL generation,
the C++ SIL passes, IRGen) and LLVM's work are ours.

It sits beside ROADMAP.md, JS_ROADMAP.md, VENUS_ROADMAP.md and
USB_ROADMAP.md and uses the same rules: phases land one at a time, each
has a "Done when" and an "As built" note, and SDK.md is updated in the same
change as any public surface.

Phases are named **SH0–SH14**.

**Status (2026-12-29): Wiffer builds itself, with the host's bytes (SH13). SH0 to SH4 done (see their "As built" notes); SH7, SH8, SH11 and SH12 are done too; SH6 is done but for size and speed; SH5 and SH9 in progress; SH10 is done: Swallow is the default compiler since 2026-12-28; SH13 and SH14 are done, on KVM too (2026-12-30), but for real hardware.** Decided so far: no libc
ever, so no ported toolchain; vendor the stdlib and as much of swiftc as
works; Swallow is the default compiler (see SH10 and Decisions).

---

# Goal

`./run.sh --selfhost` boots Wiffer with its source tree on disk. In a
terminal:

```
$ cd /disk/src/wiffer
$ wbuild                 # swallow builds swallow, the kernel, /bin/*, rootfs.tar
$ wbuild verify          # every output = the host's swallow build, byte for byte
$ wbuild install         # into /boot, the previous kernel kept as a fallback
$ reboot
```

The rebooted, self-built system passes `./run.sh --test`, and a second
round built by it gives the same bytes again (a fixed point).

Along the way:

- **No C in the tree.** `boot.c`, `bridge.h`, `limine.h` and
  `libwiffer.h` become Swift (SH1). The `.S` files are assembled by our
  own assembler (SH2).
- **Upstream as a seed only.** `build.sh` builds everything with Swallow
  by default (SH10). After that, upstream `swiftc` is needed only to
  compile the first Swallow (stage 0).

Not goals: all of Swift (only Embedded Swift, plus what the vendored code
uses); separate compilation, module files or ABI stability (every binary
is one whole program, as today); Objective-C or C++ interop; macros;
concurrency; matching LLVM's optimiser instruction for instruction; debug
info at first.

---

# Why not port the upstream toolchain

swift-frontend, clang and lld are C++ programs. They and libc++ call
`malloc`, `fopen`, `snprintf`, `strtod`, `mmap`, `posix_spawn`,
`pthread_mutex_lock` and a few hundred more, and whatever answers those
calls is a libc. Libc stays out of Wiffer permanently (decided
2026-12-05). For scale: upstream `swiftc` needed **79 s and 1.9 GB** to
compile `/bin/js`, and its binaries are 447 MB (swift-frontend), 345 MB
(clang) and 210 MB (lld).

---

# What we borrow from the Swift project

Apache 2.0 with the Runtime Library Exception. Everything here was looked
at on 2026-12-05: swiftlang/swift `f1c11f0` and swift-syntax `main`. Each
is compiled with the host snapshot (`main-snapshot-2026-11-01`) where noted.

## The standard library: vendor it

The `EMBEDDED` list in `stdlib/public/core` is 231 files, **129k lines** of
Swift. It covers `Array`, `String`, `Dictionary`, `Set`, integers,
`Float16`, `Int128`, `InlineArray`, `Span`, the unsafe pointers, and
`EmbeddedRuntime.swift` (retain/release in Swift). Vendoring it means
Wiffer's code behaves exactly as it does today: the same hashing, the same
`String` semantics, the same overflow traps.

It uses far more of the language than Wiffer's code does:
- associated types (71)
- `~Copyable`/`~Escapable` (401)
- `borrowing`/`consuming` (441)
- coroutine accessors (77)
- `@_lifetime` (379)
- `#if` (747)
- `rethrows` (279)
- about 68 parameter-pack uses
- **304 distinct `Builtin` operations**

Swallow checks declarations **on demand**, so stdlib corners Wiffer
never reaches need no support. SH0 measures what is reached.

The stdlib's Unicode algorithms are C++ (`stdlib/public/stubs/Unicode`)
over tables generated from the UCD. We vendor the UCD files (pinned data,
like `vk.xml`), generate Swift tables with our own generator, and write
the normalization and grapheme code in Swift. That retires the prebuilt
`libswiftUnicodeDataTables.a`.

## swift-syntax: vendor the parser and its companions

**Verified here: the parser works as Embedded Swift.** SwiftSyntax and
SwiftParser, compiled with Wiffer's own flags into **one module** with a
small test driver, parsed:
- every Swift file in Wiffer (452 files, 10.2 MB, 1.81M tokens) in
  **0.50 s and 51 MB**
- the vendored stdlib (231 files, 4.6 MB) in **0.13 s**

Both had zero syntax errors and printed back byte for byte. Getting
there took:

- **Two one-line patches:** key paths (`allSatisfy(\.spec.…)`), which
  Embedded forbids, became closures.
- **Four tiny C shims** (atomics, a mutex, errno, stdio) stubbed. In
  Swallow they become Swift (single-threaded: plain stores).
- **Upstream compiler bugs at our snapshot,** for stage 0 only:
  - the snapshot's SIL verifier (an assertions build) rejects
    SwiftSyntax's serialized key-path accessors: `-sil-verify-none`.
  - the `CopyPropagation` pass hits an ownership error in several parser
    functions: `-Xllvm -sil-disable-pass=copy-propagation`.

  Both go in `vendor/swift-syntax/PATCHES.md`, and in `build.sh` for
  Swallow's own build only, until the pin moves past them.
- **One module, not two.** Built as separate modules, the program trapped
  on `value as! ParsingRawSyntaxArena`. In Embedded Swift, class metadata
  isn't unique across module boundaries (the compiler warns about this),
  so a downcast can fail. Wiffer already builds each binary as one module.
  The cost was **248 s and 4.3 GB** with upstream (SwiftSyntax alone: 211 s,
  3.5 GB), so Swallow's own build is the heaviest compile in the tree.

The companion modules:

| Module | Lines | Embedded state | Use in Swallow |
|---|---|---|---|
| SwiftSyntax | 108,803 | works | syntax tree |
| SwiftParser | 53,820 | works (2 patches) | parser, with error recovery |
| SwiftOperators | 1,959 | nothing flagged | folds operator sequences by precedence |
| SwiftDiagnostics | 1,687 | 2 errors (a protocol cast, `String(describing:)`) | diagnostics model |
| SwiftBasicFormat | 1,093 | 1 error (`open` generic method) | printing syntax for diagnostics |
| SwiftParserDiagnostics | 6,741 | 1 `asProtocol` | syntax error messages |
| SwiftIfConfig | 3,419 | `Codable` (4); depends on SwiftSyntaxBuilder | `#if` evaluation (the stdlib has 747) |
| SwiftLexicalLookup | 8,188 | `asProtocol` (18), `Codable` (7) | unqualified lookup scopes: **vendor if SH4 finds the patches cheap** |
| SwiftSyntaxBuilder | 5,885 | 52 result builders | not needed; cut SwiftIfConfig's dependency on it |

swift-syntax's parser tests (57k lines) come too, as conformance data.

## SwiftCompilerSources: vendor the optimizer by making our IR SIL

swiftc's Swift-written optimizer is two layers:

- `Sources/SIL` (19k lines): the Swift API to SIL: `Function`,
  `BasicBlock`, `Instruction` and its subclasses, `Value`, `Operand`,
  `Builder`, `Context`. It is a thin skin over the C++ SIL (1,162
  references to the bridging layer; the C++ SIL objects pose as Swift
  objects through registered metatypes).
- `Sources/Optimizer` (55k lines): passes, analyses and simplifications.
  They are written against that Swift API, with only 347 bridging
  references. Among them: CSE, dead store and redundant load
  elimination, stack promotion, closure specialisation, object outlining,
  `EmbeddedWitnessCallSpecialization`, `RedundantOverflowCheckRemoval`,
  `ReleaseDevirtualizer`, the lifetime diagnostics, the instruction
  simplifications and a verifier.

So the plan: **Swallow's middle end is SIL.** `lib/swallow`'s **NativeSIL**
reimplements the `SIL` module's API in plain Swift, with real storage in
place of bridging. It covers the instruction set Embedded Swift needs
after SILGen (a subset of SIL), with ownership. The analyses the passes
ask C++ for (dominance, alias, callee, side effects; some already exist
in Swift) are written natively. The passes are then vendored with
patches. The SIL API uses class-bound protocols as types (`Value:
AnyObject`) and many class downcasts. Swallow supports what its vendored
code needs, even where Wiffer's own code rule ("no `any`") stays.

This has a second payoff. **SIL is also a text format** that upstream
emits (`swiftc -emit-sil`). With a SIL text reader, Swallow's back end
can compile *upstream's* SIL for every Wiffer program long before
Swallow's own type checker exists. The back end and the front end become
two tracks that meet at SH9.

What stays ours, because the Swift project writes it in C++:
- semantic analysis (name lookup beyond SwiftLexicalLookup, the type
  checker)
- SILGen
- the C++ mandatory passes (definite initialisation, mandatory inlining,
  closure lowering)
- generic specialisation and the performance inliner
- the C++ ARC and SILCombine passes
- IRGen, LLVM's job, and the assembler and linker

## The test suite: vendor it

`test/embedded` has 486 files, 219 of them executable tests
(`// RUN: … run`, expected output in `// CHECK:` lines). It becomes a
conformance suite with floors, like test262
(`tools/swallow/swift-tests-floor.txt`). Swift's SIL tests (`test/SILOptimizer`)
check the vendored passes on NativeSIL.

## Not borrowed

swift-driver (Foundation; `wbuild` is the driver), SourceKit,
SwiftSyntaxBuilder, the macro modules, `lib/ASTGen` (Swift, but it
builds the C++ AST).

**Layout:** borrowed sources live under `vendor/<name>/`: `swift-stdlib`,
`swift-syntax`, `swift-compiler-sources`, `swift-tests`, `ucd`. Each is at
a pinned commit, with `LICENSE.txt`, a `SOURCE` file (repo, commit, date)
and `PATCHES.md` listing every local change and why. They are built as
`lib/` libraries through `SRCS` lists, so the one-module-per-binary rule
holds.

---

# Where we are

- **Toolchain:** Swift `6.5-dev` (`main-snapshot-2026-11-01`, Swift
  `2b0c27d`), invoked by `build.sh` as `swiftc -emit-ir` → `clang -flto
  -c` → `ld.lld --lto-O2`, one whole module per binary.
- **Wiffer's own Swift:** 175k lines in 372 files (tests excluded). It
  uses:
  - typed throws (5,348)
  - closures, generics and protocols as constraints
  - `unowned(unsafe)` (269)
  - class `as?` downcasts
  - `Int128`, `Float16`, `InlineArray`

  It uses no `associatedtype`, property wrappers, result builders, macros
  or `#if`.
- **C and assembly in the tree:**
  - `boot.c` (77 lines: `memcpy`/`memset`/`memmove`/`memcmp`, the Limine
    base revision)
  - `bridge.h` (464 lines, mostly inline-asm wrappers: port I/O, control
    registers, `lidt`, `hlt`, `rdtsc`, `switch_stack`, …)
  - `limine.h` (693) and `libwiffer.h` (27)
  - `cpu.S` (416), `start.S` (172), `font.S` ×2 (`.incbin`)
  - `hosttest/guard.c` (host-only watchdog)
- **The kernel IR hack:** `build.sh` step 2 `sed`s the kernel's LLVM IR so
  `String` literals and static objects are reached through a lower-half
  alias. The stdlib's tag bits in those pointers collide with higher-half
  addresses. Swallow emits the alias directly (SH6).
- **Machine and storage:** `-m 1G`; `/disk` is a 64 MiB FAT32 volume
  loaded wholly into RAM; argv ≤ 256 entries / 64 KiB; a fixed 1 MiB user
  stack (SH11).
- **Precedent:** `lib/js` (57k lines: parser, compiler, VM, GC; every gated
  test262 test passes) was built phase by phase with host tests. Swallow
  follows the same pattern.

---

# Design decisions

- **Libraries first.** `lib/swallow`, `lib/asm` and `lib/wld` are
  host-tested with `./run.sh --hosttest`. `/bin/swallow` and the host
  `swallow` are thin drivers. Our own names are prefixed (`Swl…`, `asm…`,
  `wld…`). Vendored names keep upstream's spelling, and SH0 checks that
  they don't collide with Wiffer's.
- **Pipeline:**
  1. vendored SwiftParser (+ SwiftOperators, SwiftIfConfig) parses
  2. our semantic analysis over the syntax tree checks
  3. our SILGen emits ownership SIL into NativeSIL
  4. mandatory passes (ours plus vendored diagnostics) run
  5. optimisation (vendored Swift passes plus our specialiser, inliner
     and ARC passes) runs
  6. our back end emits x86-64 through `lib/asm`
  7. `lib/wld` links
- **Whole program, source only.** Every compile sees all of a binary's
  sources plus the vendored stdlib, as `-wmo` does today. No module files,
  no separate compilation. Swallow follows Swift's documented type layout
  (`docs/ABI/TypeLayout.rst`: struct fields in order, enum spare bits and
  extra inhabitants). Three reasons:
  - the stdlib's `Builtin` code and Wiffer's `abi/` structs assume it
  - it keeps upstream SIL (SH6) and Swallow's SIL interchangeable
  - it makes differences explainable

  Internal calling conventions are ours. The C convention applies only at
  `@_cdecl`/`@_extern(c)` boundaries (syscalls, assembly, Limine).
- **Demand-driven semantic analysis.** Parse everything (0.13 s for the
  stdlib, measured). Check a declaration's signature when first
  referenced and its body when first reached.
- **Upstream as the oracle until the end.** Its `-dump-ast` says which
  overload, conformance and conversion it chose at every call site, and
  Swallow must choose the same. Its `-emit-sil` is input for the back end
  (SH6) and a reference for our SILGen (SH9). Behaviour is checked by the
  existing suites on Swallow-built binaries.
- **Machine-level operations are compiler intrinsics,** not inline
  assembly: port I/O, control registers, `lidt`, `hlt`, `rdtsc`, `cpuid`,
  MSRs, `pause`, barriers, `switch_stack`. They form a fixed set in a
  `Machine` namespace. The same Swift builds with both
  compilers: one file implements `Machine` over a residual header for
  upstream, and Swallow lowers the calls directly.
- **Two targets, no libc on either:**
  - `x86_64-wiffer`: the kernel and `/bin`.
  - `x86_64-linux-raw`: static Linux executables over raw syscalls (a
    small Swift platform file). The host `swallow`, the host tests and the
    test262 runner then need no libc either. macOS hosts keep upstream for
    stage 0 and QEMU.
- **Hostile input applies:** source code is input. Our code uses explicit
  stacks and limits. Vendored SwiftParser recurses, but with a nesting
  limit (`maximumNestingLevel`). That is allowed as an exception, with
  the limit set so the worst case fits the stack (SH4 measures it).
- **A simple back end first:** tree-pattern instruction selection,
  linear-scan register allocation, RIP-relative addressing throughout.
  Optimisation effort goes where SH10's numbers point.

---

# Dependency graph

```
                     ┌─→ SH5 NativeSIL + SIL text ─→ SH6 back end (upstream SIL → Wiffer boots) ─┐
SH0 inventory,       │                                                                           ├─→ SH9 SILGen + passes ─→ SH10 Swallow builds Wiffer, default ─┐
    vendor/ ─────────┼─→ SH4 front end (vendored parser) ─→ SH7 declarations ─→ SH8 expressions ─┘                                                              │
                     │                                                                                                                                         ├─→ SH13 self-host ─→ SH14 docs
SH1 de-C ────────────┤                                                                                                                                         │
SH2 lib/asm ─→ SH3 lib/wld ──→ (SH6) ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────┤
SH11 kernel + storage at scale ────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────┤
SH12 wbuild + boot from disk ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

Two compiler tracks run in parallel after SH0:
- **Back:** SH5 → SH6, fed by upstream SIL.
- **Front:** SH4 → SH7 → SH8.

They meet in SH9. SH1–SH3, SH11 and SH12 are independent and pay off even
if the compiler stalls: a C-free tree, and our own assembler and linker.

---

## Phase SH0: inventory and vendoring

- **Pin and vendor** at the commit behind the host snapshot (Swift
  `2b0c27d`):
  - the embedded stdlib, its gyb files expanded on the host once and
    checked in as Swift
  - swift-syntax's modules from the table above, with the matching tag,
    and its parser tests
  - SwiftCompilerSources `Sources/Optimizer` and `Sources/SIL`. The SIL
    layer is the API NativeSIL reimplements; it isn't compiled as is.
  - `test/embedded` and the SIL optimizer tests
  - the UCD files, and `docs/SIL.rst` and `docs/ABI/TypeLayout.rst` as
    specs

  Everything gets `SOURCE`, `LICENSE.txt` and `PATCHES.md`.
- **The rule change** in CLAUDE.md, landing with the first vendored file:
  "no third-party code beyond the toolchain, Limine, fonts, and pinned
  Swift-project sources under `vendor/` (Apache 2.0 with the Runtime
  Library Exception)".
- **What Wiffer reaches:**
  - `swiftc -emit-sil` (current flags) for the kernel and every program
    gives the stdlib declarations, conformances and `Builtin`s that
    survive, in `tools/swallow/reached.txt`.
  - the SIL instruction kinds that appear after the mandatory pipeline
    and after `-Osize`, in `tools/swallow/sil-insts.txt`. That is
    NativeSIL's instruction set.
- **Language inventory** of the tree, stdlib reach and vendored code
  (`tools/swallow/features.txt`).
- **Stage-0 recipe:** the flags vendored code needs under upstream
  (above), checked in a host test that builds the parser and parses the
  tree. That is the experiment from this document, kept as a regression
  check.
- **Numbers to beat:** per-binary code size, build time and peak RSS
  with upstream; test262 run time; `js /js/bench/richards.js`; the
  browser harness timings.

**Done when:** `vendor/` and the rule change are checked in, the
inventories exist, the stage-0 parse test passes under `--hosttest`, and
the numbers are in this file.

### As built (2026-12-21)

Done: `vendor/` (about 49 MB, 2,800 files), the CLAUDE.md rule change, the
three inventories, the stage-0 test and the numbers below. Not done: anything
beyond SwiftSyntax + SwiftParser in stage 0, and a clean (unloaded) timing run.

- **Pin.** The host snapshot's commit, `2b0c27dbdd76ed8b7b5b82bc52980f13bcb8a85d`
  (2026-10-31), and swift-syntax tag `swift-DEVELOPMENT-SNAPSHOT-2026-11-01-a`
  (`248dea41`). That settles Open decision 3 for now: the snapshot, not a
  release. `tools/swallow/vendor.sh` reproduces `vendor/` from fresh checkouts
  (scratch dir, outside the repo), then `tools/swallow/patch_swift_syntax.py`.
- **Stdlib.** 240 files (not 231: the pinned commit's EMBEDDED list; five more
  that this missed were added in SH4), 193k
  lines after expanding the 9 `.gyb` files with `-DCMAKE_SIZEOF_VOID_P=8`.
  Unpatched.
- **swift-syntax.** SwiftSyntax, SwiftParser, SwiftOperators, SwiftDiagnostics,
  SwiftBasicFormat, SwiftParserDiagnostics, SwiftIfConfig, SwiftLexicalLookup,
  `_SwiftSyntaxCShims`, and `Tests/SwiftParserTest`. SwiftSyntaxBuilder is
  skipped. Only SwiftSyntax and SwiftParser are patched or compiled.
- **Compiler sources and tests.** `Sources/SIL`, `Sources/Optimizer`,
  `docs/SIL/` (the old `SIL.rst` is now a directory of markdown files),
  `docs/ABI/TypeLayout.rst`, `test/embedded`, `test/SILOptimizer` (17 MB, the
  bulk of `vendor/`). Nothing runs these yet.
- **UCD.** Unicode 17 data and upstream's `gen-unicode-data` generator (Swift),
  from `utils/gen-unicode-data`.
- **Stage 0 is harder than the plan said.** The "two one-line patches" above
  were not enough at this snapshot. Getting SwiftSyntax + SwiftParser to
  compile as one Embedded module took eight patches (`vendor/swift-syntax/PATCHES.md`):
  key paths (3 sites), `Mirror`/`CustomReflectable`, `Codable`, `as?` casts
  to protocol existentials (the `asProtocol`/`isProtocol` family), two uses of
  a `SyntaxProtocol` existential with a generic `init`, a module-qualified
  name, `precondition`/`assert` overload ambiguity in one module, plus
  `-package-name`. The two compiler-bug flags (`-sil-verify-none`,
  `-sil-disable-pass=copy-propagation`) are kept but this run did not check
  whether they are still needed. Result: `./run.sh --hosttest swallow-stage0`
  (opt-in, never in the default run) compiles in about 340 s and 3.3 GB
  (297 s and 5.1 GB the first time; a loaded machine), and parses all 706
  files (the tree plus vendored stdlib, 17.5 MB) with 0 syntax errors, each
  printing back byte for byte, in under 1 s. The C shims are host C for now.
- **Inventories** (`tools/swallow/inventory.sh` runs `build.sh` with a `swiftc`
  shim that also emits SIL; `analyze.py` writes the files):
  - `sil-insts.txt`: 96 instruction kinds after the mandatory pipeline
    (-Onone), 93 after -Osize (NativeSIL's target set). The kernel and 28
    programs total 6.9M (-Onone) and 10.5M (-Osize) instructions.
  - `reached.txt`: 280 distinct `Builtin` operations after -Osize (286 at
    -Onone; the roadmap's 304 is what the stdlib defines), 3,430 distinct
    stdlib functions emitted into binaries, witness tables.
  - `features.txt`: line counts per feature for Wiffer, the stdlib,
    SwiftSyntax+SwiftParser and the compiler sources. Rough regexes over
    source lines (comments skipped, strings not): the swift-syntax key-path
    count (3,575) is mostly false positives from `\.` in string literals.
  - Name collisions between vendored names and Wiffer's were not checked.
- **Numbers to beat** (upstream swiftc, `-Osize`, one whole module per binary).
  Sizes are the linked ELF files in `build/`. Times are the `-emit-ir` compile
  only, minimum of the samples (the machine ran other builds, and two copies
  of this build overlapped by accident, so treat times as noisy, within about
  2x). RSS is the highest sample. Whole `build.sh` (clean): 1,913 s with the
  extra SIL compiles and the overlap; not a clean number.

| binary | ELF bytes | compile s | peak RSS MB |
|---|---|---|---|
| browse | 7,453,648 | 314 | 3970 |
| js | 2,957,640 | 120 | 2165 |
| kernel | 2,007,456 | 102 | 1532 |
| fetch | 1,140,824 | 22 | 568 |
| vktest | 607,928 | 68 | 584 |
| vkcompute | 524,872 | 62 | 600 |
| vkspin | 513,768 | 60 | 595 |
| vkinfo | 305,032 | 40 | 512 |
| wintest | 164,240 | 14 | 266 |
| iotest | 152,864 | 7 | 243 |
| gputest | 139,472 | 6 | 259 |
| host | 129,728 | 5 | 209 |
| ls | 125,648 | 5 | 211 |
| nettest | 123,976 | 5 | 235 |
| crash | 120,128 | 4 | 216 |
| nc | 108,816 | 4 | 216 |
| ping | 108,592 | 12 | 205 |
| alloc | 104,920 | 5 | 205 |
| cat | 98,120 | 4 | 203 |
| sleep | 93,600 | 10 | 192 |
| echo | 93,400 | 3 | 204 |
| sysmon | 58,424 | 14 | 259 |
| clock | 57,368 | 5 | 255 |
| hexdump | 32,432 | 3 | 203 |
| wc | 31,848 | 7 | 202 |
| args | 26,968 | 3 | 194 |
| spin | 22,312 | 8 | 185 |
| hello | 14,056 | 3 | 188 |

  - `./run.sh --test262`: whole run 14 min (host, includes building); the
    full run itself 123.9 s for 48,914 tests (0 failed), parse 2.4 s, the
    `js` hosttest lib 5,042 passed in 34.8 s, GC stress 192.6 s.
  - `js --budget 120000 /js/bench/richards.js` under QEMU TCG on this Mac:
    4,520 and 5,010 ms (x20). (The default 5 s budget is too tight for TCG.)
    The host build's Richards numbers are in JS_ROADMAP.md (about 110 ms).
  - Browser harness timings: not measured.

---

## Phase SH1: de-C the tree (upstream toolchain still)

- `limine.h` → `limine.swift`: structs with explicit layout; requests
  placed with `@section`/`@used` (upstream's `SymbolLinkageMarkers`;
  Swallow supports the same).
- `boot.c` → Swift: `@_cdecl("memcpy")` etc., and the base revision as a
  `@used` global.
- `bridge.h` → `Machine`, over a residual inline-asm header for upstream
  only. That header stays as long as `swiftc` can make the kernel (SH10).
- `libwiffer.h` → `@_extern(c)` declarations of `start.S`'s functions.

**Done when:** the only C left is the residual `Machine` header and the
host-only `guard.c`, and `--hosttest`, `./run.sh --test` and `--test --uefi`
are green.

**As built.** `limine.h` and `boot.c` are gone, replaced by `limine.swift`
and `boot.swift`; `libwiffer.h` is `user/libwiffer/asm.swift`
(`@_extern(c, ...)` declarations, so `-enable-experimental-feature Extern`;
the new `wiffer_font_data`/`wiffer_font_size` functions in `font.S` replace
the header's inline accessors); `bridge.h` is now a 150-line header of
one-instruction `wm_*` inline functions (port I/O, control registers, MSRs,
`cpuid`, `rdrand`, atomics, volatile MMIO and DMA accesses, `lidt`/`sgdt`,
`switch_stack`), wrapped by `enum Machine` in `machine.swift`. What the
header lost to Swift or assembly: the `interrupt_frame`, `descriptor_ptr`
(five 16-bit words, since Swift has no packed structs) and `cpuid_result`
types, `hcf`, `irq_save`/`irq_restore`, the RDRAND/RDSEED retry loops, the
fault helpers and the two SSE selftest helpers (now routines in `cpu.S`),
and the address accessors for assembly data (`isr_stubs()`,
`task_trampoline_address()`, `syscall_entry_address()`, `font_data()`, also
`cpu.S`/`font.S`: Swift cannot name an assembly data symbol).
Things that differ from the plan or were learnt on the way:

- Requests are `@section`/`@used` globals (`-enable-experimental-feature
  SymbolLinkageMarkers`), but must be plain integer tuples: upstream
  rejects a struct initialiser in a `@section` global ("not supported in a
  literal expression"). Response structs stay Swift structs, read through a
  volatile load (`Machine.mmioRead64`) of word 5, because the bootloader's
  write is invisible to the compiler and a plain load of a never-stored
  global could be folded to nil. For the same reason the base-revision
  check is a volatile read.
- `build.sh` deletes `@llvm.used`, so `@used` alone does not keep the
  request objects and markers through LTO; `limineKeepRequests()` (called
  from `kernelMain`) references each once with a volatile load. The
  `.limine_requests*` sections are ordered by `linker.ld` as before; a
  built `kernel.elf` has the markers and revision words first.
- `memcpy`/`memset` as plain Swift loops were turned by LLVM's loop-idiom
  pass into calls to themselves (a `@_cdecl` thunk is a different function
  from the loop, so the "not inside memcpy" guard does not apply): an
  infinite loop that the undefined-symbol check does not see. The loops
  use volatile byte accesses (`Machine.mmio*`) so no idiom or vector code
  can appear (also keeping xmm out of pre-SSE code). Check the disassembly
  if these are touched.
- `@_cdecl` cannot take a pointer to a Swift struct, so `interrupt_dispatch`,
  `syscall_dispatch` and `ap_entry` take raw pointers and forward.
- The residual header is inline asm and builtins that upstream `swiftc`
  cannot express; Swallow has intrinsics for them (SH10 says why it stays). `build.sh`
  changes were small: the `boot.c` compile/link lines are gone, `limine.h`,
  `boot.c` and `libwiffer.h` left the cache keys, `-import-objc-header` is
  gone from user builds, and the experimental features `SymbolLinkageMarkers`
  (kernel) and `Extern` (kernel and user) were added.

---

## Phase SH2: the assembler (`lib/asm`)

- An x86-64 encoder: what the back end emits, plus everything in `cpu.S`,
  `start.S`, `font.S` (system instructions, `iretq`, `swapgs`, `fxsave`,
  directives, `.incbin`, relocations).
- An AT&T-syntax reader for that subset, and an ELF64 relocatable writer.
- Host tests: golden encodings per instruction form. The three `.S` files
  must give the same sections, symbols and relocations as clang's.

**Done when:** `--hosttest asm` passes, and `WIFFER_ASM=swallow
./build.sh` boots and passes `./run.sh --test`.

**As built (2026-12-21):**
- `lib/asm` (no deps), all names `asm`/`Asm`-prefixed:
  - `lex.swift`: comments, statements, tokens.
  - `expr.swift`: expressions; an explicit operator stack, LLVM's GNU
    precedence.
  - `encode.swift`: the encoder, table-driven by mnemonic.
  - `reader.swift`: the AT&T reader. Macros, `.altmacro`, `.rept`/`.irp`,
    `.if` and the directive set; expansion runs on an explicit frame stack.
  - `object.swift`: sections and fragments, LLVM-style branch relaxation
    (short first, grow until everything fits), LLVM's NOP padding, fixups
    and relocations.
  - `elf.swift`: the ELF64 relocatable writer, and a bounds-checked reader
    for the tests and SH3.

  Hostile input: limits in `AsmLimits`, no recursion on input, fuzzed.
  The public surface is in SDK.md (`asm`).
- **Against clang:** `--hosttest asm` assembles `cpu.S`, `font.S`,
  `user/libwiffer/start.S` and `user/libwiffer/font.S` with lib/asm and
  with clang (skipped if clang is missing). It then checks that the
  sections match (with their bytes), and so do the symbols and the
  relocations. All four match. `llvm-objdump -dr` output is identical too.
  The files are not byte-identical: string table order and file layout
  differ, and the symbol table order differs within the locals.
- **Golden encodings:** `lib/asm/fixtures/golden.txt` has 263 instruction
  forms with clang's bytes. There are also relocation cases, relaxation
  cases, directive and macro cases, error cases, and an assembler and ELF
  reader fuzzer.
- **`WIFFER_ASM=swallow ./build.sh`** builds the host driver
  `build/tools/wiffer-as` (`tools/asm/wiffer_as.swift`, Embedded Swift for
  the host) and uses it for all four `.S` files. The mode is in every cache
  key. Run on macOS (arm64 host):
  - The build succeeds.
  - The loaded images match clang's byte for byte (`llvm-objcopy -O
    binary` of `kernel.elf` and of `/bin/hello`, relinked with
    clang-assembled objects). Only the symbol tables differ.
  - `WIFFER_ASM=swallow ./run.sh --test` exits 0 with no FAIL lines. A
    first run under heavy machine load (load average 78) timed out in the
    selftest's exit wait; it passed when re-run at normal load.

  **SH2 is done** by its "Done when".
- **Not done / limits:**
  - "What the back end emits" can only be guessed until SH5/SH6 exist. The
    encoder covers the integer set, the system instructions, x87/SSE state
    and common SSE/SSE2. It has no AVX, no 32-bit addressing (`0x67`), no
    `@GOTPCREL` or other relocation modifiers (only `@PLT`), and no
    `.cfi_*` or other debug directives.
  - There is no C preprocessor. The `.S` files need none; `#include` and
    `#define` are errors.
  - In `.altmacro` mode, only `%expr` arguments and `\arg` are supported.
    Bare parameter names and `<...>` strings are not.
  - The ELF writer orders symbols as: section symbols, then locals, then
    globals. LLVM uses creation order.

---

## Phase SH3: the linker (`lib/wld`)

- Static ELF64 executables:
  - symbol resolution and `R_X86_64_*` relocations
  - `--gc-sections`
  - the linker-script subset that `linker.ld` and `user.ld` use
  - `PT_GNU_STACK` size
  - the undefined-symbol and entry-point-SSE checks
- `build.sh` gains a non-LTO mode (`WIFFER_NOLTO=1`) so `wld` can link
  clang's plain objects before Swallow exists.

**Done when:** `--hosttest wld` passes, and a non-LTO build linked by
`wld` passes `./run.sh --test`.

**As built (2026-12-21):**

- `lib/wld` (SDK.md "wld"): `wld_elf.swift` (ET_REL and `ar` readers,
  bounds-checked, explicit limits), `wld_script.swift` (the script subset;
  expressions kept in postfix form, so no recursion on nesting),
  `wld_link.swift` (resolution, archives, COMDAT, COMMON, `--gc-sections`
  with KEEP / SHF_GNU_RETAIN / `__start_`/`__stop_` / LINK_ORDER roots,
  layout and orphans, relocations, GOTPCRELX relaxation and a `.got` for
  the rest, PT_GNU_STACK, `.symtab`) and `wld_x86.swift` (an x86-64
  instruction-length decoder for the entry-point SIMD check, which
  replaces build.sh's objdump grep in wld builds).
- Host driver `tools/wld` (Embedded Swift on the host, built by
  `tools/wld/build-wld.sh` into `build/tools/wld`), ld.lld-compatible
  options plus `--no-simd=`.
- `build.sh`: `WIFFER_NOLTO=1` (plain `-O2 -ffunction-sections
  -fdata-sections` objects, linked by ld.lld) and `WIFFER_LINKER=wld`
  (implies NOLTO; the kernel and every program are linked by wld). LTO +
  ld.lld stays the default.
- `--hosttest wld`: hand-built objects for every relocation, resolution
  rule, gc root, layout rule and the SIMD check; clang objects (user PIC,
  kernel model, no function sections) linked by wld and ld.lld with entry,
  symbol addresses and `.text`/`.data` bytes compared equal; the decoder
  against known encodings; fuzzing of objects, archives and scripts.
- On the real kernel the decoder agrees with objdump: every function
  objdump shows an `%xmm`/`%ymm` in, wld flags, and every instruction
  decodes. The non-LTO kernel linked by wld matches ld.lld's segments
  except `.rodata` (+0.4%, below).
- `WIFFER_LINKER=wld ./run.sh --test` exits 0 with no FAIL lines (596
  PASS, selftest 943/0): the kernel and all 27 programs linked by wld.
  The first run found one bug, a `.bss`-only PT_LOAD whose p_offset was
  past the end of the file (elf.swift: "segment outside the file"); fixed
  and covered by a host test.

Missing (not needed by the tree today): SHF_MERGE deduplication (merge
sections are concatenated, so `.rodata` is a little larger than lld's),
ICF, `.debug_*` (non-alloc input sections are dropped), TLS, shared
objects and dynamic relocations, `SORT`/`AT`/`FILEHDR`/fill/memory
regions in scripts, `--orphan-handling`, a `/bin/wld` for Wiffer itself
(the library is I/O-free and builds freestanding, so it is a small step),
and SHT_REL inputs.

---

## Phase SH4: the front end (`lib/swallow`, vendored parser)

- Vendored SwiftSyntax, SwiftParser, SwiftOperators, SwiftDiagnostics,
  SwiftBasicFormat, SwiftParserDiagnostics and SwiftIfConfig built as
  libraries with their patches. SwiftIfConfig's SwiftSyntaxBuilder
  dependency is cut. SwiftLexicalLookup is vendored if its patches
  (`asProtocol` ×18, `Codable` ×7) prove cheap, and decided here.
- `swallow parse` and `swallow check-syntax`: operators folded, `#if`
  resolved against a fixed configuration (`$Embedded`, the features the
  stdlib tests, `compiler(>=6)`), syntax diagnostics with source ranges.
- The nesting limit set from a measured stack cost per level. The
  fuzzer (mutations of real files) never traps.
- swift-syntax's parser tests pass under `--hosttest swallow`.

**Done when:** the whole tree and the vendored stdlib parse with no
errors and round-trip byte for byte under `--hosttest swallow`, and the
vendored parser tests pass.

**As built (2026-12-21):**

- **`lib/swallow`** (SDK.md "swallow") is all of SwiftSyntax, SwiftParser,
  SwiftOperators, SwiftDiagnostics, SwiftBasicFormat, SwiftParserDiagnostics,
  SwiftIfConfig and SwiftLexicalLookup except `TypeLookup/`, in one Embedded
  module with no C, plus our own `swl_*.swift`. The vendored files reach it
  through `SRCS`; imports are patched out in place, so nothing is stripped at
  build time any more. The C shims are Swift (`swl_cshims.swift`).
- **SwiftLexicalLookup is vendored and built** (Open decision 2, settled): one
  patch section and a generated cast table (`swl_syntax_casts.swift`).
  `TypeLookup/` stays out: upstream's is unfinished (eight
  `fatalError("TODO")`s).
- **19 patches** in all (`vendor/swift-syntax/PATCHES.md`), applied by
  `patch_swift_syntax.py`. 15-19 are not about Embedded: they bound the parser
  on hostile input (unchecked recursion in `- - x`, `try try`, `else if`,
  `A<A<`; exponential lookahead; a trapping Fix-It; quadratic scans; a tree
  exponential in its source). The fuzzer found 17-19.
- **The two compiler workarounds are still needed** (`lib/swallow/FLAGS`):
  all four combinations were tried; the table is in PATCHES.md.
- **Front end** (`SwlFrontEnd`): modules of source files in, for each file the
  tree as written, the tree with `#if` resolved and operators folded, and
  diagnostics with byte ranges, notes and Fix-Its. Operators declared in
  earlier modules are visible in later ones.
- **`#if` configuration:** checked against 135 conditions recorded from
  `swiftc` with build.sh's flags (`lib/swallow/fixtures/conditions.txt`).
  Different on purpose: `os(Wiffer)` / `os(LinuxRaw)` are true, `canImport` is
  true only for `Swift`. The language version is 5.10, the compiler 6.5.
- **Limits**, for Wiffer's 1 MiB stack: nesting 96, 192 counted parser calls,
  tree height 768, 64 MiB and 200 diagnostics per file. Real files need 48 of
  the 96. The deepest stack measured is 552 KB on arm64; x86_64 is a static
  estimate of about 710 KB, not a measurement. `SwlLimits(stack:)` scales them
  for bigger stacks. The per-construct table is in `swl_frontend_limits.swift`.
- **Host driver:** `tools/swallow/driver/build-driver.sh` builds
  `build/tools/swallow` (`parse`, `check-syntax`). No `/bin/swallow` yet.
- **Parser tests:** `tools/swallow/parsertests/generate.py` turns upstream's
  test files into Embedded Swift at build time with a registry of every test.
  2,737 tests: 2,736 pass, 1 is skipped (`testSwiftValidationTestsuite`: its
  directory isn't vendored), with diagnostics, Fix-Its and formatting checked,
  plus 58,479 mutated inputs, in about 4 s.
  Twelve support files (FixItApplier, the syntax comparison, five
  SwiftSyntaxBuilder files) are vendored under `Tests/Support`, for tests only.
- **hosttest.sh** gained per-lib `FLAGS`, `SLOW` (runs only when named) and
  `tests/prepare.sh`.
- **SH0 gap found and fixed:** `vendor.sh` had missed five files upstream adds
  to the embedded stdlib with `list(APPEND ...)`: `EmbeddedRuntime.swift`,
  `EmbeddedCasting.swift`, `EmbeddedStubs.swift`, `EmbeddedPrint.swift` and
  `SIMDVector.swift`. The stdlib is now 245 files.
- **Verified on master:** `--hosttest swallow` 10,696 passed, 0 failed (965
  files, 24.7 MB, parsed, folded and round-tripped in 1.84 s; the stdlib in
  0.30 s); `--hosttest swallow-stage0` 745 files, 0 failures (203 s, 6.1 GB);
  the default `--hosttest` all green. A 300,000-mutant fuzz run on a 1 MiB
  stack found nothing after the fixes. `./run.sh --test` was not run: nothing
  in SH4 is built into the kernel or a program.

Learnt on the way: interpolating an enum or a type compiles in Embedded Swift
and prints "(cannot print value in embedded Swift)"; Embedded now has key
paths (not through existentials); generic code is only checked when used with
concrete types; an `Identifier` doesn't keep its token's arena alive. Trees
take about 26 times their source's memory, so SH7 has to plan for holding a
whole program plus the stdlib. The stdlib's own conditions
(`SWIFT_STDLIB_ENABLE_VECTOR_TYPES` and others) are false under build.sh's
flags: SH7 decides which to pass.

---

## Phase SH5: NativeSIL and SIL text

- `NativeSIL`: the vendored `SIL` module's public API implemented over
  Swift storage: functions, blocks, arguments, instructions (the
  `sil-insts.txt` set first), operands and use lists, types and the
  declarations SIL refers to, builders, contexts, ownership kinds, and
  vtables and witness tables as Embedded uses them.
- The analyses the vendored passes call through bridging, written
  natively: dominators, post-dominators, alias and side-effect queries,
  callee analysis, loop info.
- A **SIL text reader and printer** for the pinned version's syntax, so
  upstream's `-emit-sil` output loads into NativeSIL.
- Vendored passes running on it. Start with the instruction
  simplifications, CSE, dead store and redundant load elimination, and
  the verifier. Then the rest of `sil-insts.txt`'s pipeline.

**Done when:** upstream's mandatory-pipeline SIL for every Wiffer
binary loads, passes the vendored verifier, prints back equal, and the
vendored passes run on it without breaking verification. The applicable
`test/SILOptimizer` cases pass at a recorded floor.

**In progress (2026-12-21).** Split into `lib/siltext` (text), `lib/nativesil`
(storage and the SIL API), then a second wave: text into NativeSIL, the
analyses, the verifier and the passes. Neither lib is in `lib/swallow`, whose
tests take about ten minutes.

*SIL text, done* (SDK.md "siltext"):
- Reads and prints the pinned `swiftc`'s SIL one top-level item at a time. The
  kernel and all 27 programs round-trip byte for byte at -Onone (831 MB, 6.98M
  instructions) and -Osize (1,695 MB, 10.57M), as do nine of them and the
  stdlib in raw ownership form: `SILTEXT_CORPUS=build/silcorpus ./run.sh
  --hosttest siltext`, 2,127 passed, 35 s, 117 MiB. No instruction is kept as
  text. Users, predecessors, loop headers and comment columns are recomputed;
  where upstream's order of users or predecessors differs from ours, the set is
  checked and the order copied (486k use lists at -Osize). Demangled names in
  comments are copied, not checked.
- 712 of the 714 vendored `test/SILOptimizer` files parse and print stably. The
  other two are named in the test: one that `swiftc` rejects too, one that is a
  bundle containing C.
- **Declarations:** SIL text declares only the program's own types. The stdlib's
  come from compiling the vendored stdlib once as module `Swift`
  (`tools/swallow/silcorpus/stdlib.sh`, 9 s, 577 types) and reading its header.
  All types reached by the 28 binaries resolve except two local to functions
  (`Frame` in lib/css/syntax.swift, `Baseline` in gpu_user_selftest.swift),
  which text never declares.
- The corpus is made by `tools/swallow/silcorpus/corpus.sh` (206 MB compressed,
  in build/, not checked in). With a bridging header, `swiftc -emit-sil -o -`
  writes to stderr. `swiftc -frontend -parse-sil -emit-silgen x.sil` prints
  hand-written SIL in upstream's form, a useful oracle.

*NativeSIL core, done* (`lib/nativesil/README.md`):
- Upstream's `Sources/{Basic,AST,SIL}` compile as they are, with 64 small
  scripted edits, except the two `Registration.swift`. What we wrote is the
  C++ bridging layer under them, in Swift over our own storage, so the API is
  upstream's by construction. `Basic` and `AST` are now vendored too. Three
  `.def` and two `.cpp` files are vendored as input for our table generator
  and as the reference for ownership rules; they are never compiled.
- All 240 instruction kinds and 290 builtins, use lists, types, declarations,
  conformances, substitution, Builder, Cloner, SSAUpdater, walkers, access
  paths and upstream's Swift verifier work on hand-built functions:
  `--hosttest nativesil` 892 passed, about 1 minute and 1 GB.
- An instruction costs 128 bytes plus 32 per operand (174 in all in a
  100,000-instruction function). `browse` at -Osize would be about 0.9 GB held
  at once, so lowering works function by function.
- Only the Swift part of upstream's verifier exists here; the larger C++ one
  doesn't. The ownership and memory rules follow upstream's C++ but haven't been
  compared with `swiftc` yet.

*Loader and printer, working* (`lib/silload/README.md`); with rules checked against
upstream and our own verifier:
- `hello` in raw, -Onone and -Osize form: all 2,806 bodies load, pass upstream's
  Swift verifier and print back equal, 182,873 lines.
- **The corpus:** all 85,767 bodies of the kernel and 27 programs at -Osize load,
  verify and print back equal (198,055 items, 205 MiB at most), and so do nine
  programs in raw form (17,587) and all at -Onone. Of the stdlib's 19,532 raw bodies all load; 66
  with unreachable blocks fail the verifier and one prints differently, by name
  in `fixtures/corpus-known.txt`.
- **Printing back can't see wrong types,** because SIL text leaves most of them
  out: a case with one labelled value was an `Int` instead of `(offset: Int)`, and
  nothing noticed. Printing with `-sil-print-types` and `-sil-print-ownership` can,
  and matches `sil-opt` on 90 files.
- Types declared inside a function aren't in SIL text; ours are written down in
  `tools/swallow/silcorpus/local/`.
- `vendor/swift-tests/SILOptimizer`: 10,416 of 10,463 bodies load; the others are
  named with their errors in `fixtures/not-loaded.txt`. The verifier rejects 32, and `sil-opt` rejects the same 32. Of the
  printed forms, one line in 220,325 differs (`any AnyObject`).
- Printing back found loader bugs that the verifier had accepted, such as a
  dropped `transform` block.
- **Rules:** memory behaviour, releases and ownership equal upstream's for 87,594
  instructions, with two named exceptions (`tools/swallow/gen_silrules.py`).
- **Our verifier** (`sldVerify`): of 9,872 functions in upstream's tests it and `sil-opt`
  both reject 121; it alone rejects 5 and `sil-opt` alone 1, each explained. 67 wrong
  functions are rejected, and 574,500 random changes didn't trap it. Every body of the
  corpus passes but the 66 named stdlib ones. **Missing:** a check of memory lifetimes
  (upstream's `MemoryLifetimeVerifier`).

*Optimizer, working* (`lib/silopt/README.md`):
- Upstream's Swift passes, analyses and utilities compile with scripted edits (tagged in
  `PATCHES.md`), except two files that Wiffer has no use for. What is C++ below them is
  ours.
- **Upstream's own tests:** 173 of the 202 runs in `test/SILOptimizer` that need only
  passes we have give the expected output. The other 29 are in
  `tests/upstream-floor.txt` with a reason: 13 differ only in the symbol of a specialised
  function, 6 need type sizes, 3 differ only in print, 3 don't load.
- **Whole programs:** 66 passes and two pipelines over 23 of the 28 binaries at -Osize, 22 at
  -Onone and all 9 in raw form, the kernel in each, verified after every pass. js, browse and
  the larger vk programs (vktest, vkspin, vkcompute) haven't been run. The passes we have,
  as one pipeline, give `sil-opt`'s result for all but 3 to 8 functions of a program.
- **Cost:** the performance pipeline takes 21 to 31 s and 1.35 GB for the -Osize kernel
  (1.29M instructions) in an -Onone build.
- **What is C++ upstream:** 52 of the 92 passes in the performance pipeline. Measured by turning
  passes off in `swiftc`, dead function elimination, simplify-cfg, sil-combine, the inliner,
  SROA, DCE and ARC are enough: fetch and the kernel then have less SIL than with upstream's
  whole pipeline, cat 1% more. That is the order they are being written in; the table is
  in `lib/silopt/README.md`. Speed wasn't measured.
- **These passes, done (2026-12-22):** dead functions, the inliner, sil-combine,
  simplify-cfg with jump threading, SROA, DCE, copy propagation, the devirtualiser and the ARC
  passes. `WIFFER_COMPILER=sil-route WIFFER_SILOPT=all` stops `swiftc` before its performance
  passes and runs ours, and `./run.sh --test` passes: 624 checks, selftest 979.
  So does `--test262-qemu` (3,099 passed, 0 failed).
  - SIL instructions against `swiftc -Osize`: cat 40,263 to 44,195, fetch 180,496 to
    226,468, the kernel 764,882 to 973,395, with about as many calls.
  - **Size of the machine code** against `swiftc`'s passes with the same back end: all 30 files
    0.4% smaller with the back end of 2026-12-22. With its optimiser (SH6) `swiftc`'s passes
    are ahead again: ours make the kernel 0.1% bigger (2,478,368 bytes), js 1.3% (3,381,352),
    browse 1.3% (9,121,064) and /bin 1.2% (18,323,344).
  - Upstream's tests, passes in C++ included: 296 of the 354 runs compared match.
  - What only running programs showed: simplify-cfg took a class apart as if it were a struct
    (no verifier noticed; ours checks struct fields now), and two places in the vendored
    passes trap on SIL that ours produce (`PATCHES.md`).
  - **Cost** of the passes on the host, with silroute built with `-O` and without debug
    variables (`dropsDebugInfo`): the kernel 13 s and 0.6 GB, js 16 s and 0.9 GB, browse 36 s
    and 1.7 GB. Before that it was 30 s, 32 s and 76 s, and 4.2 GB for browse.
- **Also done:** semantic-arc-opts, cow-opts, loop-unroll, access-marker-elim. A call that a
  pass erases without a reason is an error now (`SoptPassManager.watchesCalls`).
- **As built:** the alias cache owns references to instructions, so it goes before their memory
  does. Nothing that is known about a function outlives what it is about: the pass manager
  drops it when something was erased, reported or not. Tests must not keep raw pointers to
  operands over `setOperands`. The same SIL comes out of separate runs (kernel, js).
- **Open:** that cost, and the smaller passes that `swiftc` has. By what `swiftc`'s own save in js
  and the kernel, bounds-check optimisation (bcopts) was the one array pass worth having.
- **Loops, done (2026-12-23):** loop-rotate, bcopts, redundant-phi-elimination and phi-expansion.
  bcopts is stricter than upstream's where its reasoning has gaps (`sopt_bounds.swift`);
  `traps.sh` compares 5,848 runs of 43 loop shapes with -Onone. `.text` and `.rodata`
  against `swiftc`'s passes, both with our back end: the kernel 1.5% smaller, js 0.65%,
  browse 0.36%, fetch 0.25% bigger. Files are bigger for longer symbol names.
  function-signature-opts isn't worth writing: upstream leaves it out at `-Osize`. The
  generic specialiser and the mandatory passes that are C++ are under SH9.
- **Speed of js with our passes (2026-12-24):** executed instructions in `slwrun` against
  `swiftc`'s passes, same back end: json +1.5 %, regex -1.6 %, richards -0.9 %, strings
  -0.5 %, 119 tests of test262 +1.8 %. loop-rotate and bcopts save up to 4.8 % and stay.
- **The library's own passes, done (2026-12-24):** upstream's library bodies have been through
  the library's -O pipeline before a program sees them; ours were raw. A generic library
  function now goes through it before its first specialised copy (`lib/silopt/sopt_library.swift`;
  `SWALLOW_LIBRARY=1` turns it off), and `array-count-propagation` is written. The kernel's
  `heap` and `pmm` are static data from source, too.
- **The same for library functions that aren't generic, done (2026-12-25):** each goes through
  the library's passes before the program copies or inlines it, whatever it calls first. Two long
  arrays of strings in js are static data now (`jsDTFBuiltinFormats`, `jsIntlNumberingSystems`);
  that needed `deadobject-elim` (`sopt_dead_object.swift`), which leaves objects with a
  reference count to the other passes. wc's code is 5 % smaller, js's and browse's 1.5 %, the
  kernel's 0.6 %. Compiling them takes about a third less time, and no more memory. At -Onone
  upstream's library bodies are optimised as well, ours aren't: nothing that we build uses it.
- **`SWALLOW_VERIFY=1`** verifies after each pass, and finds nothing in the 30 programs and the
  kernel: about 25 s for a small one, 4 minutes for js, 9 for browse.
- **`destroy-addr-hoisting`, done (2026-12-25):** memory is destroyed right after its last use, or
  the last `load [copy]` or `copy_addr` takes it. js's code is 0.9 % smaller, vktest's 3.5 %. Variables at the end of a scope are still destroyed in a
  slightly different order than `swiftc`'s, each once; Swift doesn't promise an order.
- **Memory from source, done (2026-12-24):** library functions go through the mandatory passes
  only when something needs them (`lib/silopt/sopt_ondemand.swift`; `SWALLOW_EAGER=1` turns it
  off). wc's peak went from 1,076 to 307 MB, fetch's from 2,383 to 541. js's was 2.1 GB
  and browse's 4.9, right after inlining, with 8.2 million instructions. Half of those were
  `debug_value`s: since they go after the mandatory passes (2026-12-25; `SWALLOW_DEBUGINFO=1`
  keeps them) it is 1.1 and 2.5 GB. Some of the inliner's decisions depend on them, so the code
  isn't quite the same; js runs as fast. Errors in library functions that nothing needs aren't
  reported.
- The pinned toolchain's `swift-frontend`, run under the name `sil-opt`, is
  upstream's `sil-opt`, with assertions: the oracle for single passes.

---

## Phase SH6: the back end (upstream SIL → Wiffer boots)

- Lowering from SIL to machine code:
  - type layout per `TypeLayout.rst`
  - classes with Embedded's metadata (vtables, the downcast tags)
  - retain/release calls into the vendored `EmbeddedRuntime.swift`
  - enums with spare bits, existentials only as Embedded allows them
  - coroutine accessors, typed-throw returns, overflow and bounds traps
  - the `Builtin` operations in `reached.txt`
  - `Machine` intrinsics
  - `@section`/`@used`/`@_cdecl`/`@_extern(c)`
- Instruction selection, linear-scan allocation, frames, SysV at C
  boundaries, no red zone in kernel code, SSE for floats, `Int128` in
  register pairs.
- **The kernel alias in the compiler:** `-kernel-alias` routes `String`
  literal and static-object references through the lower-half alias. It
  replaces `build.sh`'s `sed` step and its check.
- **No SSE in the entry points:** an attribute on `kernel_main`,
  `ap_entry` and what runs before SSE is on; `wld` still checks.
- Output through `lib/asm`, linked by `wld`.
- **The milestone:** `WIFFER_COMPILER=sil-route` builds every binary as
  upstream `swiftc -emit-sil -Osize`, then the vendored passes, then the
  Swallow back end and `wld`.

**Done when:** with `WIFFER_COMPILER=sil-route`, the kernel boots and
`./run.sh --test` and `--test262-qemu` (sampled) are green.
`test/embedded`'s executable tests, compiled this way to
`x86_64-linux-raw`, pass at a recorded floor. That proves the back end,
the layouts and the runtime before Swallow type-checks anything.

**As built, lower half: `lib/codegen` (2026-12-21).** The lowering from SIL
(`lib/sillower`), layouts and the SIL route are the upper half.

- Machine-level IR, selection, linear scan with splitting, frames, SysV and our own
  convention, coroutines, noSSE functions, static data, `Machine` operations and
  264 of the 286 `Builtin` operations in `reached.txt`; the other 22 need type
  layout. SDK.md "codegen" has the interface.
- **How it was checked:** random programs in an evaluator against an x86
  interpreter (400 by default; 45,000 once), the interpreter against clang's
  code, C calls both ways, and 150 programs plus the ring-0 operations under QEMU.
  An allocation checker that shares nothing with the allocator runs on every
  test function; damaging allocations on purpose found a hole in it (a dropped
  move on a loop's back edge), now closed.
- 100k IR instructions compile in 28 to 133 ms on the host and 15 to 39 MB.
  Sharing spill slots by live range cut one frame from 20,680 to 408 bytes.
- Typed throws cost a `jc` in the caller and a `clc` or `stc` in the callee.
- Jump tables sit after the code in `.text`. `wld`'s SSE check can't follow them,
  so noSSE functions use compare trees.
- `hlt`, `sti; hlt`, `ltr` and `syscall` are checked against clang's bytes only.
- `rint` and `fma` (`Builtin.int_rint`, `int_fma`) have no implementation in
  the repo yet.

**As built, upper half: `lib/sillower` (2026-12-22).** The size and speed here are from before
the optimiser; see "size and speed" below.

- **`WIFFER_COMPILER=sil-route ./build.sh`** (`wbuild --compiler sil-route`) builds the
  kernel and all 29 programs from `swiftc -emit-sil -Osize` through our back end and
  `wld`. **Wiffer boots on them, and `./run.sh --test` passes:** 622 checks, selftest 975.
  So do `--test --uefi` (622) and `--test262-qemu` (3,099 of 3,107; the other 8 are
  host-only, as with upstream's build).
- **Speed:** that test262 sample took 576 s against 239 s with upstream's build (QEMU
  TCG, one run each on a busy machine).
  A later pair, after the copies by words, took 930 s and 342 s: the same tests pass, and
  both builds were slower, probably from load; it was not run again on a quiet machine.
- **Type layout** equals upstream's for every type compared, by `layout_oracle.py`:
  kernel, js and browse (119,269 enum cases there), hello, fetch and sysmon. Not
  compared: types with type parameters, and at most 11 per program that SIL source can't
  name. Types that can't be type arguments have no check of their extra inhabitants.
- **Answers:** seven programs give `swiftc`'s output at -Onone and -Osize and end with
  no object left (`tools/swallow/silroute/answers.sh`).
- **Size,** without LTO or passes of our own: /bin 22.1 MB against 15.4, the kernel 3.0
  against 2.04. The largest frames: 45 KB in browse (36 upstream), 12 KB in js (1.7).
- **A slow kernel looked like a broken timer.** Three sleep selftests failed on every run:
  bridge.h's `static inline` functions were real calls, so `memmove` made two per byte
  and a console flush took 179M cycles. They are now instructions at the call site.
- **Decided:** a non-throwing function can be converted to a throwing type, and a throw
  is the carry flag. So every non-throwing function returns with carry clear (one byte, `clc`); no thunks.
- At -Onone upstream's code needs `__udivti3` and `__umodti3`, which libwiffer doesn't have.
  Ours needs neither. `_swift_reportErrorAt`, `_swift_typedAllocate` and
  `_swift_typedDeallocate` are there since SH9.
- **`test/embedded`: 145 of the 160 programs that can be compared pass** (210 tests; the
  other 50 have nothing to compare, half of them because they are about concurrency).
  `tools/swallow/embedded/floor.txt` has every test with its cause. The 15 that fail: key
  paths (2), opaque types (3), the order of two releases (2, where `swiftc` with our
  `-disable-swift-specific-llvm-optzns` does as we do), and eight more, among
  them `simd` and `CollectionDifference`.
- **Checks in the build:** every program is searched for functions that were left out;
  `WIFFER_COMPILER=sil-route-verified` verifies each of the 31,397 functions' SIL too.
- **Copies by words** in boot.swift and libwiffer's `start.S`, for both compilers: under
  TCG 4 KB takes about 0.8 ns a byte against 22 with a byte loop or `rep movsb`. Not
  measured on a real CPU.
- **Where the time goes in js:** `JSOp(rawValue:)` is a chain of compares, about 110
  instructions per opcode and 38 % of richards; then uniqueness checks, which upstream
  inlines, and `Heap.allocate`. **Where the size goes:** constants into registers, stack
  loads and register moves are half of the difference.

**As built, size and speed (2026-12-23):** an optimiser in `lib/codegen`, shared ends of blocks
and jump threading in `lib/asm`.

- **Size** with `swiftc`'s SIL passes, against upstream's build: the kernel 2.48 MB (1.20
  times as big; it was 1.46), browse 9.01 MB (1.21), js 3.34 MB (1.13), /bin 1.14 (it was 1.39).
- **Speed** (QEMU TCG, best of 3): richards 4.2 s (it was 5.6; upstream 2.8), json 2.5 (2.7;
  1.55), the test262 sample 374 s (930; 297). Upstream's times are from an earlier run.
- **The same bytes** come out of separate runs, for the kernel, js and browse.
- **Three wrong-code bugs that 400 random programs, the answers and the whole harness had
  passed** were found by reading, and confirmed by handwritten tests: two instructions that
  shared operands, a loop with two entries whose block became a trap, and a store moved past
  a load of a slot whose address had got away. None changed what the kernel, js or
  browse do. The random programs make those shapes now, and find each bug with its
  fix taken out; 60,000 pass.
- **A box or closure could get another one's destroyer:** tables were keyed by the address of
  layouts that had been freed. `boxes.py` compares every destroyer with what it has to
  release.
- **Key paths, done** (`slw_keypaths.swift`): static objects that equal `swiftc`'s word for word
  (`keypaths.py` compares them), and the value witnesses that KeyPath.swift asks for.
- **Large structs stay in memory** (`slw_fields.swift`): optimized SIL takes a struct apart to
  change one field, and passes the others along as block arguments. They are fields of the
  struct's slot now, and neighbours are copied together. From the same SIL browse's `.text`
  goes from 6,833,702 to 6,384,875 bytes. A page program with grid, custom properties and SVG
  prints what `swiftc`'s build prints, and its 38 million events, retains and releases
  among them, come in the same order as before.
- **One epilogue** for returns that differ in the carry flag only.

**As built, the back end's inliner (2026-12-24):** on for all optimized code of our back end
(`sil-route` with any `WIFFER_SILOPT`, and `swallow`), off at -Onone. Measured at fc945a3, with
the overflow checks that ranges prove needless gone (`ranges.swift`) in every build here.

- **Tests:** `--test` and the test262 sample (3,099) pass with either set of passes. `--test --uefi`
  was run with ours only: one timing check failed on the loaded host, the second run passed.

- **Size** in bytes, without → with it:

  | | `swiftc`'s SIL passes | ours (`WIFFER_SILOPT=all`) |
  |---|---|---|
  | kernel | 2,431,504 → 2,307,840 | 2,417,352 → 2,295,368 |
  | browse | 8,409,040 → 7,823,904 | 8,336,104 → 7,730,768 |
  | js | 3,252,928 → 3,121,784 | 3,217,352 → 3,082,120 |
  | /bin | 17,339,344 → 16,192,496 (-6.6%) | 17,289,368 → 16,106,776 (-6.8%) |

- **Speed** in seconds (QEMU TCG, the best of 12 runs), without → with it:

  | | json | regex | richards | strings |
  |---|---|---|---|---|
  | `swiftc`'s SIL passes | 2.19 → 1.88 | 2.90 → 2.28 | 4.04 → 3.18 | 2.50 → 2.16 |
  | ours | 2.32 → 2.01 | 2.71 → 2.26 | 3.82 → 3.11 | 2.48 → 2.19 |

  deltablue uses up its time budget of 5 s in every build, so it compares nothing.
- **The deepest kernel stack** goes from 11,792 to 9,744 bytes with `swiftc`'s passes and from
  9,896 to 9,264 with ours; a stack has 64 KB. That is counted in the program, not measured:
  calls through pointers aren't followed, and a cycle counts once. It compares builds and
  is no upper bound.
- **Page times of the change to large structs:** the page program from before and after it.
  QEMU's CPU time, 12 rounds in rotating order: the median of after / before in a round, and
  in how many rounds "after" was slower:

  | | grid | svg | hn |
  |---|---|---|---|
  | `swiftc`'s SIL passes | 0.962 (1) | 1.033 (7) | 0.991 (4) |
  | ours | 0.913 (0) | 0.913 (0) | 0.932 (0) |
  | control: one program twice | 1.019 (8) | 1.037 (9) | 1.013 (7) |

  So pages are 7 to 9% faster with our passes. With `swiftc`'s, svg and hn differ by no more
  than the control does.
- **A new task's stack is cleared** (`spawn`). It held what the frames' last user had left,
  and QEMU takes the slow path for every write to a page that it has translated code from:
  a small loop with a spilled variable on such a page made `iotest /disk` take 46 to 53 s
  instead of 1.4 to 1.9.

**As built, registers in loops (2026-12-25):** the blocks on the way out of a loop stand among
its own and cut live ranges in pieces, and a piece without a use always went to memory, so the
back edge stored and loaded. Now it keeps its register if one is free all along it.

- **js, before → after** (54a84ea against 9f9e303, `swiftc`'s SIL; ms under QEMU TCG, the
  median and the minimum of 24 runs in turns):

  | | json | regex | richards | strings |
  |---|---|---|---|---|
  | median | 1470 → 1500 (+2.0%) | 1660 → 1720 (+3.6%) | 2710 → 2560 (-5.5%) | 1610 → 1590 (-1.2%) |
  | minimum | 1400 → 1400 | 1600 → 1650 | 2570 → 2460 | 1520 → 1520 |
  | instructions | -1.4% | -0.6% | -4.9% | -5.2% |

  regex is slower although it runs fewer instructions. The cause isn't known.
- **The kernel** by our own compiler: the stretch of the selftest from `fatFormatGeometry` to
  `execFromMount` went from 3,397 to 2,999 million instructions (`swiftc`'s kernel: 1,331).
- **Still open:** the allocator knows nothing about loops. Choosing what to spill by how near the
  next round is gained nothing; what could still leave js's loops is at most 0.3 to 2.7% of its
  instructions (`regalloc.swift`).

**As built, fills (2026-12-25):** a loop that only stores the same thing to neighbouring elements
becomes `rep stosq` and a rest, or a few stores (`lib/codegen/fills.swift`, with the conditions
and the timings of the alternatives). Volatile stores (all of `Machine.mmio*`), atomics, loads,
calls, checks that trap in a round and second ways out keep the loop. Copies stay loops:
`rep movsb` is as slow as one under TCG, and wider ones would need to know that nothing overlaps.
The kernel's stretch above: 2,999 → 1,756 million instructions (a `rep stos` may count as one),
1.54 → 1.06 s at best (`swiftc`'s kernel: 0.97 s).

**As built, late frames (2026-12-25):** the pushes are made where something needs them, not at the
entry, if there is a way out that doesn't (`lib/codegen/frame.swift`): `swift_release`,
`Array.makeMutableAndUnique`, `reserveCapacity`. js executes 2.6% (json), 4.3% (regex), 1.1%
(richards) and 1.4% (strings) fewer instructions. Measured and left alone, as less than about 1%:

- **The carry flag**, cleared before `ret` by functions that can't throw, because their address may
  be used as that of one that can: 1.0 to 1.4% of js's instructions (a `testl` each) at most.
  Leaving it out needs to know which addresses are, through tail calls, too.

**As built, loops turned round (2026-12-26):** no round ends with a jump back
(`lib/codegen/turn.swift`, after allocation). The short test at a loop's top is written a second
time in front of it, for the ways in; jumping to the one at the bottom instead gained nothing, as
js's loops are short. Moves for the next round go in front of the condition if the way out doesn't
read what they write. js, over ten random layouts: -0.2% (json), -0.1% (regex), -0.7% (richards) and
-0.2% (strings) of the instructions, -1.3, -0.3, -3.1 and -0.7% of the blocks. The browser with three
pages: -0.15% and -0.4%. The programs are 0.3% bigger.

**As built, work repeated in loops (2026-12-26):** shifts by constants that undo each other, the masks
between them and the mask of a shift's count fold into one operation if no bit that counts is lost
(`lib/codegen/optimizer.swift`, `shifted`): stepping a `String.Index` was four of them. What is the same
in every round and takes three instructions or more is computed in front of the loop
(`lib/codegen/hoist.swift`), and a branch that goes the same way every time and only chooses between
such values becomes a select there: a small or a large string, in every loop over one. Loads, what can
trap and error paths stay. js, over ten random layouts: -1.1% (json), -0.5% (regex), 0.0% (richards) and
-0.1% (strings) of the instructions. The browser with three pages: -4.0% of the instructions, -3.3% of
the blocks. The programs are 0.1% smaller.

**As built, comparisons without a mask (2026-12-26):** comparing the low 8 or 32 bits of something with a
constant takes no mask, and an atomic load that is only for this is part of the comparison (`compareLow`
in `lib/codegen/select.swift`): that is how `swift_retain` and `swift_release` start. js: -1.4% (json),
-0.8% (regex), -0.3% (richards) and -0.2% (strings) of the instructions; the browser: -1.6%. Measured there
and left alone: copies of a register that is given up, 1.4%, nearly all of them arguments on their way
to a call; a comparison whose flags are still there from the block before, 0.25%, almost all of it in
`Heap.allocate`; the cleared carry flag, 1.1%.

**As built, functions that stay generic (2026-12-27):** a function that is generic over types which can only
be classes needn't be specialized. swiftc doesn't in Embedded Swift either (measured at -Onone and -Osize;
`canBeEmittedInEmbeddedSwift`), and such a function called with what is in an `any V` can't be: the type is
only known at run time. So this is the back end's work and no pass's. As with upstream's IRGen, the caller
passes one word for each type parameter, its metadata, and one for each conformance that the signature
requires, the witness table (`SlwHidden`, `hiddenArguments` in `lib/sillower/slw_signature.swift`), behind the
arguments SIL has. A closure keeps them in its context. Unlike upstream, a witness gets nothing for `Self`:
it takes the type from the object. What has no agreed convention is a message: a requirement that is
generic itself in a protocol not limited to classes (swiftc rejects the existential), and methods and
witnesses of a generic class that isn't specialized.
- `class_method` can name an override that the sil_vtable lists as the method it overrides. Among
  overloads the type of the implementation says which one it is. SIL text has no argument labels: overloads
  that differ only in these are a message in the sil-route, which took the first one before.
- A payload that is copied by code of its own type (an existential) and shares its bits with the enum's
  tag is copied from a temporary without the tag.
- A metatype in an existential has the type's full metadata, with value witnesses: whoever opens it can
  make values. Marker protocols (`Sendable`) of an existential have no witness table, and a type that
  doesn't conform to one is no error here.

With this our compiler compiles its own source (686 files, 361,000 lines) to an object: no function is
refused, 178 were at -Onone and 179 at -Osize. It takes 233 s and 5.6 GB at -Onone, 770 s and 5.9 GB
at -Osize (host, the tool built with -O), for 22.0 and 17.5 MB of code. The object hasn't been linked or run.

---

## Phase SH7: declarations, types, generics

- Name lookup (scopes, extensions, nested types, access levels), on
  SwiftLexicalLookup if vendored.
- Declarations:
  - structs, final and non-final classes, enums with payloads and
    `indirect`
  - protocols with associated types
  - typealiases and extensions with `where` clauses
  - operators and precedence groups
- Generic signatures and requirements, conformance checking with
  protocol-extension defaults, `~Copyable` generics as the stdlib needs
  them, and the Embedded restrictions.
- Demand-driven throughout.

**Done when:** every declaration reached from the kernel and every
program (and from Swallow itself) type-checks, and the conformances found
equal `reached.txt`.

**As built (2026-12-21):** `lib/swallow/swl_sema*.swift`, 7,100 lines.

- Every declaration of the stdlib, the 27 programs then in the corpus, the kernel
  and Swallow itself checks with no errors, and all 4,152 witness tables in
  `reached.txt` are found. 21 variables have an initial value that needs SH8.
- **Oracle:** `tools/swallow/oracle/compare.sh` compares types, signatures,
  conformances, witnesses, accessors and access with `swiftc`: 97,672 facts for the
  stdlib, about 155,800 for Swallow, 9,643 for 170 files of `test/embedded`. What
  still differs is in `allow.txt` with its reason: `Sendable` isn't derived, some
  typealiases print differently, and whether a `didSet` uses `oldValue` needs its body.
- The other 197 `test/embedded` files aren't compared: several files in one (73),
  errors in `swiftc` too (54), other modules (31), no stdlib (25), and smaller groups.
- **Cost:** the stdlib's declarations take about 0.5 s and 65 MB (its trees are 102 MB).
  Only `SwlFile.resolved` has to stay in memory.
- `lib/swallow/shims/SwiftShims.swift` replaces the stdlib's C headers. The kernel's
  `bridge.h` isn't read yet; only function bodies use it.
- Not reported in wrong programs: availability, concurrency, a type less accessible
  than its user, circular initial values, some ambiguous associated types.
- What cost time: a signature made while protocol rules are still being built must not
  be cached; the conformance table has to follow upstream's order of stages; a
  `Sequence` that is its own iterator needs its `IteratorProtocol` conformance first.

---

## Phase SH8: expressions and statements

The biggest phase, and the one most likely to slip.

- A constraint-based expression checker:
  - overload ranking as Swift does it
  - literal defaulting
  - implicit conversions (optional promotion, `inout`-to-pointer,
    function subtyping)
  - generic inference
  - closures (multi-statement, captures, `$0`)
  - typed throws inference and `rethrows`
  - key paths, only if SH0 finds them reached
- Statements and patterns: exhaustive `switch`, `if`/`guard` `let`/`case`,
  `for`-`in`, `defer`, typed `do`/`catch`, labels.
- Definite initialisation rules, `let`, `mutating`/`inout`,
  `borrowing`/`consuming`, exclusivity as Embedded enforces it.
- **The oracle diff:** for every call site, the declaration Swallow
  resolves equals upstream's `-dump-ast`. Milestones go library by
  library in dependency order (`bytes`, `text`, `crypto`, …, `js`,
  `browser`, then the kernel, then Swallow itself).
- Wrong programs (from `test/embedded`'s error tests and our own) get an
  error, never a trap or acceptance.

**Done when:** the whole tree, Swallow included, type-checks and the
oracle diff is empty.

**As built, part 1 (2026-12-22):** `lib/swallow/swl_expr*.swift` and `swl_stmt_*.swift`,
9,000 lines.

- **Equal to `swiftc -dump-ast`** at every node compared (declaration, generic arguments,
  type, implicit conversions, captures): 18 libraries with what they depend on (bytes to
  layout, crypto, tls, wld, siltext; 198,447 facts for layout) and hello, wc, ping, nettest,
  clock, wintest, fetch and vkcompute. js and browse check without errors (33 s and 75 s in
  an -Onone build, 333 and 555 MB) but haven't been compared.
- **Upstream's search order is part of the language.** Its solver stops at the first
  group of overloads that works, so its favouring (CSOptimizer) and the order in which it tries
  bindings decide what a program means; ranking alone isn't enough. The solver is
  therefore a port of lib/Sema's behaviour in Swift; the files name their sources.
- **Limits:** 1,000,000 steps per expression (the most in our tree: 84,844, in browse),
  65,536 parts per type, 4M nodes per body.
- **Wrong programs:** errors on the same 87 lines as `swiftc` in our test file; the wording is
  often more general.
- **The stdlib's conditions** are `SWIFT_USE_EMBEDDED_SWIFT_PLATFORM` and
  `SWIFT_STDLIB_HAS_STDIN`, by what the toolchain's own module contains.
- **Open after part 1:** the stdlib's bodies (opened existentials, `withoutActuallyEscaping`),
  the kernel (`bridge.h`), Swallow itself (key paths, parameter packs, `any`), upstream's
  error tests, optimised timings.

**As built, part 2 (2026-12-23):** 11,400 lines now.

- **Also there:** key paths and their use as functions, opened existentials,
  `withoutActuallyEscaping`, opaque types' members, value generics, local functions that use
  later variables, and local declarations in every kind of body.
- The fixtures, programs and the stdlib's bodies that were compared equal `swiftc -dump-ast`
  except for what `tools/swallow/oracle/allow-expressions.txt` lists. 1,000 mutants of right
  programs: no trap.
- **Unknown attributes, `&` and `fallthrough` in the wrong place are errors now** (2026-12-23),
  long chains of protocols are quick, and `lib/swallow/README.md` describes the typed tree.
- **Known gaps:** some valid code gets another tree than `swiftc`'s without an error, so a wrong
  program: the list is in `lib/swallow/README.md`. Our tree, js, browse and the stdlib don't
  contain these patterns. The README also lists what is accepted though wrong, and what is
  refused.

**As built, part 3 (2026-12-25):** declarations are checked, too.

- **Equal to `swiftc -dump-ast`:** js, browse, the kernel, fetch and the stdlib, about 1.5
  million facts, and 40 files of programs in other people's idioms.
- **Wrong declarations are errors** by upstream's rules: modifiers, attributes, accessors,
  parameters, overrides, witnesses, access, where `Self` may stand (`swl_sema_placement.swift`,
  `_attributes`, `_access`, `_self`). Of 3,749 wrong lines in `lib/swallow/tests/decl` 3,703
  get the expected error and 46 are still accepted; the README lists the kinds.
- **The known wrong trees of part 2 are gone.** Two are left, and both give the right
  result; a generic signature whose parameters equal their own associated types can say the
  same with other requirements than `swiftc`'s.
- **Tools that look for more:** `declare.py` and `pairs.py` (random declarations and
  expressions), `mutate.py` (slips in valid files), `growth.py` (work against `swiftc`'s),
  `libtests.sh` (the libraries' own tests).
- **Before a handover** `./run.sh --hosttest swallow silgen` has to pass: only that builds the
  checker for Embedded Swift and parses the whole tree.

**As built, part 4 (2026-12-27):** the "Done when" is met, so SH8 is done.

- **The whole tree is equal to `swiftc -dump-ast`, and checks without errors:** the kernel, all
  29 programs of /bin, our compiler itself (684 files with its libraries and the vendored
  parser and passes, as `WIFFER_STAGE1=1` makes it), the stdlib, and what no program has of
  `lib/` (`lib/dns`, `lib/wld`). 34 modules, 1,327 files: 748,222 facts about declarations and
  3,948,119 about expressions, patterns and loops, 0 different, none unreadable.
- **`tools/swallow/oracle/tree.py`** does that, with the files and options that build.sh prints:
  19 minutes, 1.4 GB, by hand after a change to the checker (not in `--hosttest`).
- **Different, but listed with a reason** (`allow.txt`, `allow-expressions.txt`; no rule is new):
  4,874 times `Sendable`, which we don't derive; 166 types that `swiftc` prints as a typealias
  (`X.Index`) and we as what it stands for; 9 expressions in default values of macro
  declarations; one `nil` whose implicit initializer `swiftc` names.
- **What our own source showed**, whose declarations had never been compared: the requirements of a
  `private` protocol were internal, and are fileprivate. The other differences were the oracle's
  reading of `swiftc` (`[T]...`, and `any P` for `P`).
- **Not compared:** what the dump lacks (whether an expression is an lvalue, which initial values
  a closure captures by reference), the access and flags of declarations inside functions
  (only their bodies, and locals by name and type), tests, and the host tools in `tools/`.
- **Known gaps**, none of them in our tree (examples in `lib/swallow/README.md`):
  - refused though right: what `swiftc` only takes in its second attempt; expressions that need
    more than `maxWork` steps; `@dynamicMemberLookup`; property wrappers and result builders;
    a typealias argument that doesn't fit, in a generic signature; an associated type
    with different defaults in two unrelated protocols; `{ [x] in x }` inside a pattern;
  - another tree with the same result: two expressions, and generic signatures with
    `T == T.E.E`;
  - accepted though wrong: 46 of the wrong lines in `tests/decl` (`// ?`), and a local function's
    default argument that uses something internal, which only Embedded Swift refuses.
- Definite initialisation, exclusivity and moves are SH9's.

---

## Phase SH9: SILGen and the pass pipeline

- SILGen from the checked tree into NativeSIL, in ownership form.
- Mandatory passes:
  - our own: definite initialisation, mandatory inlining of
    transparent functions, closure lowering, generic specialisation
    (Embedded needs every generic specialised), and dead-function
    elimination
  - vendored where they exist in Swift: lifetime diagnostics, the
    verifier, `EmbeddedWitnessCallSpecialization`, simplifications
- Optimisation: the vendored Swift passes plus our inliner and ARC
  passes, in a pipeline modelled on upstream's `-Osize`.
- **Checked twice:** our SIL for each function goes through the SH6 back
  end and must pass the suites; and our optimised SIL is compared with
  upstream's per function (size and shape, not exact text), so large
  differences get looked at.

**Done when:** `WIFFER_COMPILER=swallow` (Swallow end to end, upstream
only running Swallow itself) builds every binary, and `./run.sh --test`,
`--hosttest` (built for `x86_64-linux-raw`) and the test262 floors are
green.

**In progress (2026-12-23).** SILGen (`lib/silgen`) works on SH8's typed tree. The
mandatory passes are written against `swiftc`'s SIL meanwhile.

- **SILGen, first version:** 12,700 lines. Its raw SIL equals `swiftc -emit-silgen`'s for every
  function of the fixtures (4,630), and in an earlier build of the same day for 9,529 of the kernel's
  9,530 functions (the other has the same instructions), all of /bin, fetch, vkinfo and js,
  and all but two of browse's 27,635, which `swiftc` makes only for a property descriptor. Of
  the stdlib's 19,541 functions 19,393 are made, 17 are refused and 2 are invalid.
- **Our own tree is a narrow test.** Small programs in other people's idioms, and random
  accesses, expressions and patterns compared with `swiftc`, found dozens of
  differences after those numbers.
- **Those are fixed (2026-12-23).** 291 fixtures (14,095 functions) equal `swiftc`'s. So do all
  but 91 of 33,619 functions from generators of accesses, patterns, expressions, cleanups and
  generics, and all of the kernel's. Of the stdlib's 17,922 equal. What is left is in
  `lib/silgen/README.md`; none of it is known to be wrong code, apart from what the checker
  hands on.
- **First programs by our compiler alone:** 18 small programs, from source to a linked file
  without `swiftc`, print what `swiftc`'s builds print, in `slwrun` and without arguments.
- **All of `/bin` by our compiler alone (2026-12-25):** `WIFFER_COMPILER=swallow`
  builds the programs in `tools/swallow/compile/PROGRAMS`, now all 29 with browse, and
  `./run.sh --test` passes with them (628 PASS, 0 FAIL). With 27, before js and browse, the gpu, venus and
  selfhost sections did, too, and `wbuild --compiler swallow` made the same files byte for byte,
  and the same compiler tool. How fast browse is against `swiftc`'s hasn't been measured.
- **js by our compiler** gives the answers of `swiftc`'s, also in a sample of test262 (every
  64th test, inside Wiffer). Executed instructions against `swiftc`'s build through LLVM: json
  +20 %, regex +30 %, richards +13 %, strings +5 %.
- **The kernel by our compiler (2026-12-25)** boots, and with 27 programs of ours the whole
  harness passes, BIOS and UEFI. `WIFFER_COMPILER=swallow` makes it with the programs, in
  `build.sh` and `wbuild`; `swallow-programs` leaves it to `swiftc`. It is slower in places: from
  selftest's FAT32 checks to the 1 GiB mount it takes 1.54 s against 0.97 s. Most of that is in
  loops that only fill memory.
- **Errors of another type:** a `throws(SomeError)` function value used as plain `throws`, and
  an override that throws another type than its method, get thunks. Before, the caller would
  have misread the error, and the verifier in `lib/silload` accepted it.
- **Still open in the checker:** associated type inference can accept a type that doesn't
  conform, a parenthesised `if` expression is accepted, and `lib/swallow/README.md` lists the
  known wrong trees.
- **It recurses on input depth**, the one exception in `lib/`, with a limit in bytes of stack:
  about 70 nested levels for each MB.
- **`tools/swallow/compile`** is source to object without `swiftc`'s front end, for development.

- **Generic specialiser, done** (`lib/silopt/sopt_specialize*.swift`): functions, class
  methods with their vtables, witness methods with their tables, `partial_apply` with
  reabstraction thunks. Generics that grow for ever give upstream's two errors.
  `mandatory-performance-optimizations` on raw hello, cat, nc, wc and ping: the 1,958 to
  2,086 functions that pair up per program equal `sil-opt`'s, but for the name of one called
  function in ping. Another 144 to 171 per program don't pair up, nearly all library
  functions that only upstream loads. fetch, sysmon, vkinfo and the kernel have no
  comparison.
- **SIL text is ambiguous:** it prints requirements without argument labels, so
  `BinaryInteger.init(_:)` and `init(truncatingIfNeeded:)` look the same. `sil-opt` takes the
  first match, and a transparent function then inlines itself for ever (41 GB of memory in
  one run, so give it limits). We leave such calls alone. SIL straight from our SILGen won't
  have the problem.
- **Not reused:** the stdlib's ready-made specialisations, which are found by mangled name.
- **Memory-lifetime verifier, done** (`lib/silload/sld_verify_memory.swift`): on upstream's
  failure tests it rejects the 62 functions of 75 that `sil-opt` does. It is stricter in one
  thing: an enum with a trivial case that is destroyed or taken twice is an error. No
  function of `swiftc`'s SIL for our programs fails because of it.
- **Mandatory inlining, the mandatory linker and the passes right after SILGen, done**
  (`lib/silopt/sopt_mand_*.swift`): silgen-cleanup, raw-sil-inst-lowering, capture-promotion,
  closure-lifetime-fixup, noreturn-folding, lower-tuple-addr-constructor. On hello, fetch and
  the kernel, each pass alone on `swiftc`'s SIL gives `sil-opt`'s result for every function of
  the program itself (noreturn-folding and lower-tuple-addr-constructor: not run on fetch).
  For that the comparison takes `init(truncatingIfNeeded:)` where the text is ambiguous. Library
  functions differ: 526 in the kernel, 466 of them bodies that only `sil-opt` loads.
- **Definite initialisation, done** (`lib/silopt/sopt_mand_init*.swift`), with its diagnostics
  and `assign_or_init`. On hello, fetch and the kernel, `definite-init` and
  `raw-sil-inst-lowering` each give `swiftc`'s SIL for every function compared (8 items of the
  kernel don't load: a function-local type that text doesn't describe). From text, 199 of the
  230 messages of upstream's `definite_init_diagnostics.swift` are the same; the others need
  facts about declarations and locations that our own SILGen has to set. Actors' async,
  half-failed and distributed initialisers are errors.
- **The whole -Onone pipeline runs (2026-12-23):** constant propagation and unreachable code with
  their messages, access enforcement, the checker of noncopyable types, `mandatory-arc-opts` and
  the missing `return` are there, too. From `swiftc -emit-silgen` through our passes and our
  back end, eight programs give `swiftc`'s answers (`answers.sh`, `OPTS=Silgen`), and fetch
  passed its HTTP and HTTPS checks in QEMU. At -Onone, which
  isn't used by any build, `swallow` built 22 programs of `/bin` and 26 small ones; the small
  ones print what `swiftc -Onone`'s do (2026-12-24).
- **Key paths in the passes, done** (`sopt_specialize_keypaths.swift`): reads and writes through
  a key path written down in the same function become direct accesses. In 33 functions the
  instructions are `sil-opt`'s.
- **`swiftc`'s Embedded build loses `root[keyPath: k] += x`** if `root` is a struct, and so does
  ours, which has the same library. Plain assignment works. Our own sources don't use the
  compound form.
- **Same SIL as `swiftc`** after that pipeline: 843 of 850 functions of hello, 2,015 of 2,152 of
  fetch. What is still missing of the pipeline is in `lib/silopt/README.md`.
- **Errors that our passes report stop a build now.** Until then silroute dropped them.

---

## Phase SH10: Swallow builds Wiffer, and becomes the default

- **Bootstrap on the host:**
  1. upstream builds Swallow (stage 0, the SH0 flags)
  2. stage 0 builds stage 1
  3. stage 1 builds stage 2

  Stages 1 and 2 must be byte-identical.
- The residual `Machine` header is deleted; no C remains outside
  `hosttest/guard.c`, and the test runner built by Swallow doesn't need
  it.
- **Numbers** against SH0's: code size, build time and memory, test262
  run time, `richards.js`, browser harness timings.
- **The default switch** (decided 2026-12-05: switch unless it is too
  slow). Proposed thresholds, to confirm when the numbers exist:
  - generated code within **1.5×** of upstream on the test262 run,
    `richards.js` and the browser harness
  - code size within **1.5×**
  - a clean build within **2×** of the upstream build's wall time

  If they hold, `build.sh` defaults to `WIFFER_COMPILER=swallow` and
  upstream builds only stage 0. If not, the gap goes to optimisation work
  first (see After SH14), and this file records the numbers.

**Memory of the self-compile (2026-12-27).** Our own source (686 files,
362,000 lines) with the compiler that `swiftc` builds, on the host. "Guest"
is an estimate for what is alive: each block rounded as `heap.swift` rounds
it. It leaves out memory that a size class keeps after its blocks are freed.
Measured in the guest since, at -Osize: 5,808 MiB (below).

| alive, MiB: host / guest | -Onone | -Osize |
|---|---|---|
| syntax trees | 449 / 528 | 449 / 528 |
| checked | 637 / 756 | 637 / 756 |
| raw SIL, with the library | 2218 / 2636 | 2218 / 2636 |
| peak in the passes | 4693 / 5497 | 4391 / 5288 |
| passes done | 3552 / 4181 | 3830 / 4560 |
| object written | 2885 / 3373 | 3036 / 3568 |
| peak RSS, before → now | 5592 → 5433 | 6174 → 5573 |

- The guest's peak was 6009 and 6051 before. What went: debug scopes that no
  instruction refers to any more, a `Set` per function in the pass manager,
  chunks and slabs that were 16 bytes too big for whole pages, the SIL of
  functions whose code is written. Objects are byte-identical, and the time is
  the same (user time +0.4 % at -Osize).
- **`debug_step` is the largest item left at -Onone:** 7.2 million of 17.9
  million instructions at the peak, about 980 MiB in the guest. The code
  generator ignores them, but passes don't: `SimplifyBranch` counts
  instructions to choose which of two blocks to keep, and there is at least one
  more such place. Without them 7 of 120 files of our programs come out
  different at -Osize and 18 of 113 at -Onone; that code was never run.
- **Syntax trees and the checker's data can't simply go after SILGen:** passes
  ask for layouts, requirements and type witnesses on demand
  (`NsilASTContext.declProvider` and the others), and the checker reads syntax
  for some of the answers.

**Done when:** the stage 1 = stage 2 check passes, all suites are green
with Swallow, the numbers are recorded, and the default is decided by
them.


**As built (2026-12-28): done. Stage 1 = stage 2, the numbers are here, and Swallow is the default compiler.**

- **Where stage 1 runs: inside Wiffer,** as `/bin/swallow` on the `--selfhost` machine
  (8 GiB; for its own source 12), built with optimization. Our back end only makes x86-64 ELF programs for Wiffer, so stage 1
  can't run on the arm64 Mac itself: it would need another back end, or a second set of system
  calls and an x86-64 host. In Wiffer nothing has to be installed, and it is the path that SH13
  takes anyway. The price is speed on a host without KVM for x86-64, and it is high (below).
- **One source for both** (`tools/swallow/compile`): what the driver needs of the system is seven
  functions and a class. `../silroute/hostfiles` has them for the host, over its C library;
  `compile/swallow/platform.swift` for Wiffer, over libwiffer. A file that is missing or can't be
  read to its end is a message and exit status 1, never a shorter file.
  `compile/swallow/test/run.sh` and `run.py` run one program with both, on the host, in the
  interpreter and in QEMU, and compare what it says. Wiffer has no environment: the
  `SWALLOW_...=` settings are arguments, too.
- **The build:** `WIFFER_STAGE1=1 ./build.sh` (`wbuild --stage1`) also makes `build/user/swallow`: 684 files, by our compiler, linked with wld.
  Its rootfs.tar has it as `/bin/swallow` (since SH13; before, `mkimage.py` added it). No other build and
  no other image has it. The program has 21.9 MB, the object 43.1; the compile takes about 13
  minutes and 5.6 GiB. At `-Onone` it was made in a third of the time, with 39.4 MB, and ran 32
  times slower: about half of the samples were in the runtime's retain and release and the small
  functions they are made of, which nobody had inlined.
- **What stops stage 1 now: nothing in the compile.** Our own source has no message left at
  either level since 37e1a695. Linking showed two things, both fixed: the driver used the
  library's `String(cString:)`, which wants a `strlen`; and the object (at `-Onone`) has 234,668 sections, and
  `wld` took number 65,521 for `SHN_ABS`, so that function had the address 0.
- **Stage 1 = stage 2 (2026-12-28, db5594f7):** inside Wiffer, `/bin/swallow` compiled its own
  source to stage 0's object, byte for byte: 43,141,824 bytes, sha256
  `91d6e733ad42718b16bede41ca6d1c8213d1c22cb07a36f6f2c9c64c2dddcda9`. The same goes for `hello`
  there, and for `wc` and `js` at 6f0b05a4.
  `compile/swallow/test/stage1.py --mem 12G --timeout 28800 hello swallow`, QEMU without KVM.
- **Stack: 64 MB** (`cmpStackBytes`, and `-z stack-size` for the linker), a quarter of Wiffer's
  limit. It was 512. Measured on the host by looking for the lowest page written to: our own source
  uses 390 KB, at `-Onone` and at `-Osize`. The deepest inputs of the tests of `lib/silgen` and
  `lib/swallow`, and graphs made to be deep, use at most 3.3 MB: a sum of 400 terms (8 KB a term, in
  the checker), and a chain of 3,000 functions that call each other (1.1 KB each, in upstream's
  `FunctionChecker`, which recurses along calls: the one recursion here that no limit bounds).
  The code that our back end makes at `-Onone` has larger frames: the factor of 20 is for that.
- **What it costs** on an M3 with 24 GB, stage 0 (the host tool, made by `swiftc -O`) on its own
  681 files and 359,121 lines (2026-12-26), measured:

  | | time | peak memory |
  |---|---|---|
  | to raw SIL (670 files) | 72 s | 3.1 GB |
  | `-Onone`, up to the code generator | 226 to 264 s | 4.2 GB |
  | the same with every check on | | up to 5.4 GB |
  | `-Osize`, up to the code generator | 12.5 min, 10 of them in the optimizer | 5.6 GB |

  Measured in Wiffer, without KVM, against stage 0 (without the harness's own start); memory in MiB,
  when the object is made (`hello` at `-Onone`, `wc` and `js` on 2026-12-27/28 before db5594f7):

  | | stage 0 | in Wiffer | factor | memory, stage 0 | in Wiffer |
  |---|---|---|---|---|---|
  | `hello`, stage 1 at `-Onone` | 4.5 s | 2,173 s | 490 | | |
  | `hello` | 4.5 s | 65 s | 14 | | 302 |
  | `wc` | 4.7 s | 70 s | 15 | 280 | 301 |
  | `js` | 80 s | 1,042 s | 13 | 1,119 | 1,153 |
  | the compiler itself | | 10,329 s (2 h 52 min) | | | 5,808 |

  The compiler itself: parsing 20 s, checking 13, SILGen 947, canonical passes 1,187, the optimizer
  7,892, the code generator 251; 176 KB of stack. `stage1.py --sample` shows no hot spot in
  `hello`: the lexer, the allocator, casts and reference counts lead with a few percent each.
- **The 8 GiB machine is too small for that.** A process may own three quarters of what is left after
  the kernel's reserve (`processFrameLimit`): 5,760 MiB, with its page tables. The 5,808 MiB are
  what the whole machine used more than at the start, so some of them are the disk cache's; there is
  no room to spare in any case. It ran with 12 GiB, where the limit is 8,640; 10 GiB (7,200) should do.
  *Since then (SH13):* a process may own all but a quarter, at most 1 GiB, of what is left: 6,656 MiB
  of 8 GiB. The self-compile fits (SH13).

**The numbers (2026-12-28, db5594f7),** `swiftc`'s build → ours (`WIFFER_COMPILER=swallow`), on an M3
with 24 GB and nothing else of ours running, the two in turns. Times are medians with the smallest and
the largest. Those in Wiffer are its own clock's under QEMU's emulation (4 CPUs); no x86-64
hardware was there to measure on.

| | `swiftc` | ours | ratio | limit |
|---|---|---|---|---|
| kernel, `.text` | 1,552,175 | 1,809,758 | 1.17 | 1.5 |
| all 29 of /bin, `.text` | 10,130,968 | 11,367,963 | 1.12 | 1.5 |
| the worst program: gputest, `.text` | 56,051 | 75,820 | 1.35 | 1.5 |
| all files of /bin | 15,877,512 | 16,992,880 | 1.07 | |
| test262, 3,107 tests (3 runs) | 290 s (275..291) | 268 s (267..277) | 0.92 | 1.5 |
| richards (9 runs) | 2,450 ms (2,350..2,610) | 2,430 (2,390..2,440) | 0.99 | 1.5 |
| the worst benchmark: json (9) | 1,260 ms (1,180..1,380) | 1,540 (1,530..1,560) | 1.22 | 1.5 |
| regex (9) | 1,370 ms (1,320..1,430) | 1,590 (1,580..1,620) | 1.16 | 1.5 |
| strings (9) | 1,440 ms (1,370..1,480) | 1,500 (1,480..1,520) | 1.04 | 1.5 |
| deltablue (9) | 5,210 ms (4,990..5,510) | 5,460 (5,080..5,580) | 1.05 | 1.5 |
| 60 pages of the browser harness, together (3) | 13,970 ms (13,740..14,110) | 12,510 (12,490..12,800) | 0.90 | 1.5 |
| the worst of its loads: `h-string.html` (3) | 18.8 s (18.4..19.0) | 23.2 s (22.9..24.1) | 1.23 | 1.5 |
| clean build, our tools there already (3) | 391 s (390..393) | 403 s (403..405) | 1.03 | 2 |
| **clean build from an empty `build/` (3)** | 391 s (390..393) | **941 s** (941..941) | **2.41** | 2 |
| its memory, all processes | 5.3 GiB | 2.5 GiB; from empty 6.1 | | |

- **Over the limit: the first build of a checkout.** 538 of its 941 s make our compiler with
  `swiftc`. They come again when the compiler's sources, `build.sh` or the toolchain change, and with
  `WIFFER_REBUILD=1`; not when Wiffer's do.
- **Small programs take longer to build:** hello 4.3 s against 1.4 (3.2 times, the worst), spin 4.5
  against 1.5, nc 5.4 against 2.3, since our compiler reads the standard library's sources each time.
  js (78 s both), browse (186 against 189) and the kernel (67 both) are even. One after another all
  take 582 s against 489.
- **By executed instructions** (QEMU's `-icount`, one CPU, one run each), as emulation hides what
  instructions cost: richards 0.98, json 1.03, regex 1.20, strings 0.95, deltablue 0.98, the 60 pages
  0.79. That is no measure of hardware either.
- **The 60 pages** are 73 loads of `serial_session.py`'s web section without the 13 hostile or
  endless ones (1.01 together). Among the 60 the worst is one of the loads of
  `js/toggle.html`, 220 → 260 ms with a clock of 10 ms steps; no other is over 1.00. In the test262 sample
  some 180 of the seconds go to 250 of its tests.
- **Every build is reproducible:** the kernel and /bin had the same bytes in all three (ours: six) builds.
- **Suites with `WIFFER_COMPILER=swallow`,** all without a FAIL or a SKIP: `--test --uefi` (634 PASS),
  `--test --gpu --venus` (753), `--test --selfhost` (715, BIOS and UEFI installs), `--test262-qemu` (3,099
  passed, 0 failed, 8 for the host only; three times). The first three include all of `--test`.

**The default is Swallow since 2026-12-28.** The user decided it with these numbers, the slower
first build of a checkout included.

- **`./build.sh`** makes the kernel and all of `/bin` with our compiler, `wbuild` too.
  `WIFFER_COMPILER=upstream` is `swiftc`'s build, `swallow-programs` leaves the kernel to it. A program
  that `tools/swallow/compile/PROGRAMS` doesn't list is an error; before, `swiftc` made it without a word.
- **`bridge.h` stays** as long as `swiftc` can make the kernel: `upstream`, `sil-route` and
  `swallow-programs` import it, and so do the oracle's comparisons of the kernel (`tools/swallow/oracle`).
  A test of `lib/swallow` compares it with `shims/Bridge.swift`. Without it nobody can ask any more whether a
  failure is the kernel's or our compiler's.
- **`swiftc` stays needed** on the host for stage 0 (our back end makes no arm64 or macOS code), `wld`
  and `wbuild` as host tools, `--hosttest`, the `libswiftUnicodeDataTables.a` in every program and
  the comparisons. `clang` assembles the `.S` files and `ld.lld` links, unless `WIFFER_ASM=swallow` and
  `WIFFER_LINKER=wld` say otherwise.
- **The image** grew from 30.7 to 32.1 MB. `/bin/swallow` (21.9 MB) isn't in it, only in the
  `--selfhost` one of `WIFFER_STAGE1=1`.
- **Risks:** nothing here ran on real x86-64 hardware (on KVM since 2026-12-30: SH13); objects may be freed at other moments than with
  `swiftc` (the `unowned(unsafe)` references, see Risks); wrong-code bugs that all suites had passed were
  found by reading before; the checker's known wrong trees (`lib/swallow/README.md`); a mistake
  in our compiler now reaches everybody's build, and `WIFFER_COMPILER=upstream` has to be tested to stay
  a way back.

---

## Phase SH11: kernel and storage at scale

- **The `--selfhost` machine:** KVM, RAM sized from Swallow's peak RSS ×
  jobs (Swallow building itself is the high-water mark: upstream needed
  4.3 GB for the vendored parser alone), 4 CPUs, a GPT disk image.
  Memory above 4 GiB gets tested.
- **Bigger processes:** larger `maxArgs`/`maxArgBytes`, `@file` response
  files in Swallow, streamed ELF loading, and `PT_GNU_STACK`'s size
  honoured up to a limit, lazily mapped.
- **GPT** partitions as block devices; **on-demand FAT32** with a bounded
  block cache in place of "load the whole volume into RAM". The FAT32
  selftests and `tests/fat32.py` round trips stay green.
- `/boot` (ESP) and `/disk` (data), found by partition type.
  `tools/selfhost/mkimage.py` builds the image:
  - ESP: Limine, kernel, rootfs
  - data: `git ls-files` of the checkout under `src/`
  - one `limine bios-install`

  It re-syncs `src/` when the checkout changes, and `tests/fat32.py` reads
  results back out.

**Done when:** a test program with a large `.bss`, a 32 MiB stack
recursion and a 5,000-argument spawn runs under `--selfhost`. A 1 GiB
file on an 8 GiB volume reads without 8 GiB of RAM. The default
`./run.sh --test` stays green.

**As built (2026-12-21):**

- **Storage.** `gpt.swift`: partitions are block devices (`vda1`, `vda2`), with
  CRCs, the backup table, bounds and overlap checks. FAT32 reads data on demand
  through a write-through cache (`blockcache.swift`): 64 KiB lines, 1/16 of
  RAM, at most 256 MiB. Nothing in it is ever dirty, so the order of writes
  (which crash safety depends on) is the FAT code's, as before. The directory
  tree of a mounted volume is still held in RAM.
- **Open files** keep their clusters when removed or replaced (`FATVolume.pin`).
  A crash before the last close leaks them. Reads after an unmount give EIO.
  The first write to a file opened for writing that isn't an append still
  loads the whole file.
- **Mounts:** `/boot` and `/disk` by partition type; an unpartitioned `vda` is
  `/disk` as before.
- **Image:** `tools/selfhost/mkimage.py`, 8 GiB sparse (about 120 MB on the host). The
  first copy of the checkout takes 7 s, a re-sync 0.4 s; edits made in the
  guest survive unless the host's copy of that file changes. Limine's BIOS
  stage needs a third partition (BIOS boot, 1 MiB).
- **Processes:** 32,768 arguments in 2 MiB, ELF files loaded in pieces, .bss on
  demand, `PT_GNU_STACK` up to 256 MiB with a 64 KiB guard. `ld.lld` ignores
  `-z stack-size` when the script has PHDRS, so `user/user.ld` has the header
  with size 0 (the default 1 MiB); Swallow needs a per-program setting.
- **Above 4 GiB** nothing needed fixing. The `highmem` kernel option hands out
  that memory first, and the harness boots with it.
- `./run.sh --selfhost` (8G, 4 CPUs, KVM if usable; `--mem`), and a `selfhost`
  harness section (`--test --selfhost`, or `serial_session.py --selfhost-only`):
  a 128 MiB .bss, 32 MiB of recursion, 5,000 and 30,000 arguments, and a 1 GiB
  file on the 8 GiB volume read in about 32 s with 6 GiB and with 1 GiB of RAM
  (TCG).
- **Not tested:** speed against the old FAT32 code. (KVM: since 2026-12-30, see SH13; the 1 GiB file takes 12 s there.)
- An Embedded Swift class whose failable `init?` returns nil leaks the object at
  this snapshot; `ExecFile.open` is a static function for that reason.

---

## Phase SH12: `wbuild` and booting from disk

- **`wbuild`** (`lib/build`, `user/wbuild`): `build.sh`'s logic in Swift.
  - the manifests (`LIBS`, `DEPS`, `SRCS`, `USERSRCS`) in `build.sh`'s
    order
  - SHA-256 cache keys (`lib/crypto`) and parallel jobs
  - a ustar writer for `rootfs.tar`
  - `verify` and `install`

  `build.sh` gains `WIFFER_PRINT_COMMANDS=1`, and `--hosttest build`
  diffs it against `wbuild --dry-run`.
- **Boot from disk:**
  - `limine.conf` on the ESP with **wiffer** and **wiffer-previous**.
  - `wbuild install` keeps the old pair as `.prev`, writes the new one
    under temporary names, renames it into place, and `sync`s.
  - a `reboot` command.
  - `run.sh --selfhost` boots the disk (UEFI by default, BIOS too).

**Done when:** `--hosttest build` passes, and a kernel installed from
inside Wiffer boots after `reboot`, with `wiffer-previous` restoring the
old one.

**As built, part 1: `wbuild` (2026-12-21).**

- `lib/build` (SDK.md "build") is build.sh's logic without I/O: manifests, job
  graph, a scheduler bounded by jobs and memory, cache keys, hash manifests, a
  deterministic ustar writer. Drivers: `/bin/wbuild` and a host
  `build/tools/wbuild`.
- `WIFFER_PRINT_COMMANDS=1 ./build.sh` prints every command of a full build.
  `--hosttest build` requires `wbuild --dry-run` to print the same for the whole
  tree in every build mode. A command is therefore changed in two places,
  `build.sh` and `lib/build/build_toolset.swift`.
- `wbuild --force` on the host gives the same kernel and programs, by hash, as
  build.sh, and they share `build/cache`.
- In Wiffer, with stand-in tools: dry run and keys equal the host's, archives of
  real files are byte-identical, four parallel jobs work, failures stop the
  build (`wbuild` harness section, 24 checks).
- **build.sh now sets `LC_ALL=C`.** Its globs used to follow the user's locale,
  which decided the order of the sources, and so the keys and output.
- **Fixed on the way:** `WIFFER_LINKER=wld` failed from a clean tree (it still
  linked SH1's removed `boot.o`); build.sh ignored `lib/*/FLAGS`; the `build/`
  ignore pattern also hid `lib/build`.
- Swallow's command table was provisional until SH13. Killing `wbuild` leaves its running
  jobs behind (no process groups).

**As built, part 2: booting from disk (2026-12-22).**

- `mkimage.py` writes `wiffer` (default) and `wiffer-previous` into the disk's
  `limine.conf`, with a 3 s menu that is on COM1 too. It keeps a pair installed
  inside Wiffer until the host builds another.
- **`wbuild install`** checks the new kernel and rootfs, then changes one file at a
  time with a sync after each; the state after every step is a table at the top of
  `lib/build/build_install.swift`. The kernel is removed first and appears last, so no
  entry ever boots a kernel with another build's rootfs. `--previous` exchanges the pairs.
- **The last pair known to boot is kept:** the kernel hashes the files Limine loaded
  (`boot_info`), so a second install without a reboot leaves `wiffer-previous` alone.
- **Power cuts:** a host test cuts after every sector write (35 to 81 per scenario),
  also with writes reordered between flushes, and a known-good entry always boots.
  QEMU is killed for real at three points. Swapping the order of the renames makes
  the test fail. Only an install over a disk with no whole pair has nothing to fall
  back on, and says so.
- `reboot [acpi|kbd|fault]` syncs the disks, then tries the three resets in that order.
- `run.sh --selfhost` uses UEFI if OVMF is found; `--bios` is new.
- `.prev` files are written, never renamed: a rename to a long FAT name adds the new
  entry before it deletes the old one, and a cut between them leaves two names for
  one file.
- `--test --selfhost` has `selfhost-install` sections for BIOS and UEFI
  (`serial_session.py --install-only`).
- **Not tested:** real hardware. (KVM and a kernel that Wiffer built itself came with SH13.)
- Two selftest timing checks (`6D`: a sleeper per CPU, the APs' timer rate) failed
  now and then at a host load of 25 to 115 while this was tested. The sleeper check
  passed 8 of 8 on both kernels at a lower load; the timer check failed once in 8 on
  the new one. Load is the likely cause, not a proven one.

---

## Phase SH13: Wiffer builds Wiffer

1. The image carries `/bin/swallow` (stage 2 for `x86_64-wiffer`).
2. Inside Wiffer, `/bin/swallow` builds Swallow; the result equals the
   host's stage 2 byte for byte. A difference means a determinism bug
   (paths, hash order, uninitialised memory), a kernel bug or a
   filesystem bug.
3. `wbuild` builds the kernel, `/bin` and `rootfs.tar`; `wbuild verify`
   matches the host's Swallow build of the same commit.
4. `wbuild install`, `reboot`, and the self-built system passes
   `./run.sh --test --selfhost`, then rebuilds itself with the same
   result.
5. An edit in the Wiffer editor, an incremental `wbuild`, install,
   reboot: the change is there.
6. Timings: a clean build and a one-file rebuild, `-j1` and `-j4`.

**Done when:** steps 1–5 pass and the timings are recorded.

**As built, part 1: the toolchain inside Wiffer (2026-12-28).** Wiffer made its own kernel, four
programs, libwiffer's objects and `rootfs.tar`, with the host's bytes; it was installed, booted, and
made them again. Then all of the tree and the compiler itself: see "The whole tree" below.

- **`/bin/wld` and `/bin/wiffer-as`** are the host tools' own drivers (`tools/wld/wld_command.swift`,
  `tools/asm/asm_command.swift`) over libwiffer's files instead of the C library's. They are in every
  image: 349 and 395 KB, no special case in the build, and the default harness tests them.
- **One command table.** `BuildCommands` in `lib/build` makes both sides' commands; Wiffer's differ from
  those of the host's `--stage1` build only in the tools' paths, and `--hosttest build` checks that
  for the whole tree. `stdlib.list` is a job of `wbuild`'s own, because Wiffer has no `find`.
- **The reference is the host's `WIFFER_STAGE1=1 ./build.sh`.** It now implies our assembler and linker,
  and `wbuild` writes its `rootfs.tar`, since clang's, lld's and bsdtar's output has other bytes. It ends with
  `build/reference.sha256`; `mkimage.py` puts that at `/disk/src/wiffer.reference` if it is this
  build's, and `wbuild verify ../wiffer.reference [target...]` compares.
- **One binary comes from outside:** `libswiftUnicodeDataTables.a`, from the swift.org toolchain, linked
  into every program. The rootfs of the stage 1 build carries it at `/lib/`, next to `/bin/swallow`. To make it
  here would take upstream's table generator, which is C++ and Foundation.
- **Memory:** the table's figures are the host's measured peaks with some room. What the compiler reports in Wiffer at
  `-j1` is below them (kernel 918 MiB, estimate 2,500). The compiler's own compile is estimated at 6,500 and so runs alone.
- **`tools/selfhost/rebuild.py`** boots the image, builds the targets, compares them in Wiffer and byte for
  byte on the host, checks the disk, and with `--install` does the round trip.

Measured on an M3 under QEMU without KVM, 8 GiB, 4 CPUs, `-j1`; `rebuild.py --carry --install --jobs 1
hello wc wld wiffer-as kernel libwiffer rootfs`. "Second" is after the reboot into what the first one made.
Memory is what the compiler reports: what the whole machine uses more than at its start, so with
more than one job it counts the others' too.

| | bytes | first | second | memory |
|---|---|---|---|---|
| `hello` | 13,992 | 68 s | 69 s | 296 MiB |
| `wc` | 33,816 | 73 s | 73 s | 301 MiB |
| `wld` | 348,824 | 201 s | 201 s | 386 MiB |
| `wiffer-as` | 395,160 | 196 s | 198 s | 415 MiB |
| `kernel.elf` | 2,273,984 | 15.3 min | 15.5 min | 918 MiB |
| `start.o`, `font.o` | 1,984 and 11,512 | under 1 s | under 1 s | |
| `rootfs.tar` | 47,534,592 | 2 s | 5 s | |
| all | | 24.4 min | 24.6 min | |

`rootfs.tar` had 27 programs carried over from the host's build. No product ever differed. With the default
jobs, `hello`, `wc`, libwiffer and the rootfs took 106 s, three jobs at once; the same again, with the same
bytes, on the tree with the new memory limit.

Also run on that tree: `--hosttest build wld asm`, `./run.sh --test` with our compiler and with
`WIFFER_COMPILER=upstream`, and `./run.sh --test --selfhost`, all without a failure.

**The whole tree (2026-12-29, 81c34985): Wiffer builds all of Wiffer, its compiler too, with the host's bytes.**
`tools/selfhost/rebuild.py all swallow`, 8 GiB, 4 CPUs, the default jobs (4 at most), QEMU without KVM:
all 36 products are identical, in Wiffer (`wbuild verify`) and byte for byte on the host. No program was
carried over; `rootfs.tar` has the compiler that was just made.

| | when it ran | |
|---|---|---|
| everything but the compiler, up to 4 jobs at once | the first 1 h 29 min | |
| of it: `kernel.elf` | 33 min | 15.3 alone |
| of it: `js`, `browse` | 39 and 42 min | |
| the compiler, alone | 2 h 43 min | 5,796 MiB |
| all | 4 h 12 min | |

- **Steps 2 and 3 are done.** 8 GiB are enough with the new limit: the whole machine used 5,796 MiB more than when
  the compiler started, and a process may own 6,656. The compiler: SILGen 15 min, canonical passes 23, the
  optimizer 120, the code generator 4; 220 KB of stack.

**Step 5, an edit in Wiffer (2026-12-29).** `rebuild.py --edit hello` and `--edit kernel`: all but the rootfs is
the host's to begin with. The script types ` edited in wiffer` into a text of `user/hello/main.swift`, or of
`kernel.swift`, in **the editor on Wiffer's desktop**, with QEMU's keyboard, and saves with Ctrl-S; the
whole file is then compared. (That isn't brittle: 5 boots, two of them under a load of 8 busy processes,
with 8 edits each, all right.) Then `wbuild` for the whole tree, `wbuild install`, `reboot`; the
words are deleted in the editor, and `wbuild` runs again.

| | made again | cached | build | after the reboot |
|---|---|---|---|---|
| `hello` | `hello`, `rootfs.tar` | 33 jobs | 77 s | `Hello from ring 3! edited in wiffer` |
| `kernel` | `kernel.elf` | 34 jobs | 15.1 min | `Hello from Embedded Swift! edited in wiffer` |

After the undoing the same jobs ran (77 s, 14.9 min), and all 35 products were the reference's, on the disk, too.

**Step 4, the harness on a self-built system (2026-12-29): by the hashes.** It runs from the host's `build/`, not from the
disk that Wiffer wrote. `rebuild.py --harness` first requires that `kernel.elf` and `rootfs.tar`, in
`build/` and in both ISOs, have the SHA-256 of what a run of rebuild.py read from Wiffer's disk
(`build/rebuild.sha256`), and requires it again at the end. Then `./run.sh --test --selfhost` with
`WIFFER_STAGE1=1` had no failure. In that run Wiffer had made the kernel, `hello`, libwiffer's objects and the archive; the other 30 programs
in it were the host's. But the reference is, line for line, the one of the run of the whole tree above, whose
36 products were all Wiffer's, so every byte that the harness booted is one that Wiffer makes.

**The round trip of the whole tree, and step 6 (2026-12-29, 17e5ba8c): Wiffer rebuilds itself, and what it made does it again.**
`rebuild.py --install --jobs 1 all`, 8 GiB, 4 CPUs, QEMU without KVM: Wiffer built everything but the
compiler, installed it, rebooted into it, and that system built everything again. 79 checks, no failure; all
35 products were identical both times, in Wiffer (`wbuild verify`) and byte for byte on the host. The
compiler that ran was the host's stage 1.

| `-j1` | first | second | memory |
|---|---|---|---|
| `kernel.elf` | 16.2 min | 14.0 min | 920 MiB |
| `browse` | 41.9 min | 38.3 min | 2,349 MiB |
| `js` | 16.7 min | 16.4 min | 1,147 MiB |
| `hello` | 72 s | 64 s | 298 MiB |
| all 35 | 2 h 17 min | 2 h 12 min | |

With up to 4 jobs the same tree took 1 h 29 min (above). A rebuild after an edit of one file is step 5's: 77 s for
`hello`, 15.1 min for the kernel. There one compile and the rootfs follow each other, so that `-j` changes nothing, and it
wasn't measured by itself.

**On KVM (2026-12-30, 65ef6598 and two fixes to the tests): all of it passes.** Linux host, AMD Ryzen 9 9950X 16-Core Processor; 8 GiB,
4 CPUs, up to 4 jobs. No product ever differed.

| `rebuild.py` | | first | second |
|---|---|---|---|
| `--install all swallow` | 36 products, the compiler too | 15.2 min | 15.2 min |
| of it: `kernel.elf` | | 161 s | 161 s |
| of it: `js`, `browse` | | 154 and 151 s | 155 and 147 s |
| of it: the compiler, alone | 5,798 MiB | 550 s | 549 s |
| `--uefi --install all` | 35 products | 384 s | 390 s |
| `--edit hello` | the edit, then its undoing | 4 s | 4 s |
| `--edit kernel` | the edit, then its undoing | 63 s | 63 s |

Then `rebuild.py --harness`: `./run.sh --test --selfhost` without a failure, on the hashes of a system of which Wiffer had
made all 35 products. So the compiler's own compile has been run again since 81c34985, and `--uefi` for the first time.

- **Two bugs in the tests, none in Wiffer.** On KVM a whole `wbuild install` takes about a second, so the BIOS power cuts came after
  it was over; the disk is now held to 200 writes a second for them. And without `run.sh`, `serial_session.py` and
  `rebuild.py` didn't find Linux's OVMF: the UEFI install section was skipped, and `rebuild.py --uefi` didn't start.

**Not run:** real hardware; `-j1` on KVM.

---

## Phase SH14: harness and docs

- `tests/serial_session.py`: a `selfhost-build` section (`./run.sh --test
  --selfhost`) that has Wiffer build `user/hello`, and with KVM `user/fetch`, and
  compares them with the host's. The full SH13 round trip is
  `tools/selfhost/rebuild.py --install all` (long; not in `--test`).
- CLAUDE.md:
  - the commands
  - the verification rule: `--hosttest swallow asm wld build` and the
    `test/embedded` floors
  - the build flags note: the copy-on-write flag applies to upstream
    builds; Swallow's equivalent hazards are covered by its own tests.
- SDK.md:
  - section 3 becomes "the language Swallow accepts"
  - `Machine` and `/bin/swallow` usage
  - the catalogue gains `lib/swallow`, `lib/asm`, `lib/wld`, `lib/build`,
    and `vendor/`
- BUILDING.md: stages, bootstrap, `--selfhost`.
- ROADMAP.md: a pointer here.

**Done when:** the section is green on a KVM host and `SKIP`s cleanly
elsewhere, and the docs describe what was built.

**As built (2026-12-29).** All, CLAUDE.md too. The run on a KVM host came on 2026-12-30 and is green: `hello` in 5 s,
`fetch` in 15 s, the section 27 s.

- **`selfhost-build`** runs `tools/selfhost/rebuild.py --no-build hello`; there is no second implementation, and so
  no `--selfhost-full` either. The plan was KVM only. But `hello` takes 73 s without it, and the section 88 s,
  so it always runs with `--selfhost` after a `WIFFER_STAGE1=1` build; `fetch` waits for KVM. After any other build it says
  `SKIP`, since the image has no compiler. The default `--test` is as before.
- **SDK.md section 3** says what Swallow accepts and refuses. 96 small programs were compiled with
  it and with `swiftc`, and those that ours took were run in the x86-64 interpreter; the rest is a pointer to the two READMEs.
  Our own rules, which are stricter (no `any`, no `weak`), are apart from that.
- **Found on the way, fixed after it:** an `import` of a module that doesn't exist is ignored without a message; two of the things
  that aren't supported, parameter packs in a call and an `any Q<Int>` in a global, are refused as an
  "internal error", which should be a bug; `Double("2.5")` doesn't link, for want of an `fma` (`swiftc`'s code asks for one, too).
  Now they are "no such module 'X'", "not supported yet" at its place, and an `fma` in libwiffer.
- **Still open:** Swallow takes two files with the same name in one module; `swiftc` refuses them ("filename used twice").
- BUILDING.md has the stages and what a new checkout needs, ROADMAP.md the pointer.

---

# After SH14

- **Optimisation:** a better register allocator, more of upstream's
  pipeline (more vendored passes as NativeSIL covers more instructions),
  loop passes, driven by SH10's numbers, as `lib/js`'s inline caches were.
- **Drop the upstream seed:** bootstrap from a checked-in stage-0
  Swallow, or keep upstream as the trust anchor with a diverse
  double-compilation check.
- **Moving the pin:** a documented procedure for updating `vendor/` to a
  new Swift release: re-run SH0's inventories, re-apply `PATCHES.md`,
  re-run the suites.
- **Debugging:** symbols and line tables for `crash` reports, then a
  debugger.
- **A Swift REPL** or script runner in Wiffer (SIL interpreter on
  NativeSIL).
- **A git client** (zlib plus SHA-1 over `lib/http`/`lib/tls`), so source
  moves in and out without the host.
- **Incremental compiles** within a binary, threads in user space for
  parallel builds, and a page cache with shared mappings.

---

# Risks

- **The type checker.** Wiffer's code was written against `swiftc`'s
  exact overload choices. A different choice can compile and still mean
  something else. The oracle diff (SH8) must be empty, not "mostly".
- **NativeSIL fidelity.** The vendored passes assume the C++ SIL's
  invariants (ownership, use lists, verifier rules). The vendored verifier
  runs after every pass in debug builds, and the SIL tests run on
  NativeSIL.
- **The vendored code's language.** Swallow must compile swift-syntax's
  165k lines (1,011 `some`, 408 metatypes, generic methods on non-final
  classes), the SIL API's class-bound existentials and the stdlib's
  surface. Demand-driven checking limits it to what is reached. A
  feature not worth building is patched out and recorded. Each patch is a
  merge cost when the pin moves.
- **Lifetimes change.** A different ARC strategy frees objects at
  different moments. Any of the 269 `unowned(unsafe)` references that
  only works because upstream kept an object alive will crash under
  Swallow. Each is a real Wiffer bug, fixed in Wiffer.
- **Memory.** Swallow building itself is heavy: upstream needed 4.3 GB
  for the vendored parser in one module. SH11 sizes the machine from
  measurements; on a small host, `-j1`.
- **Upstream bugs at the pin.** Two compiler bugs already block the
  vendored parser at our snapshot without workarounds. Expect more in
  stage 0. Each workaround is recorded, and removed when the pin moves.
- **Performance.** Without LLVM the JS engine, TLS and the browser start
  slower. Under emulation they don't (SH10's numbers); on hardware nobody has measured.
- **Scale.** Swallow's own code (Sema, SILGen, NativeSIL, the back end,
  the C++-equivalent passes) will likely be bigger than `lib/js`. SH1–SH3
  pay off even if it stalls, and SH6 gives a working back end early.

---

# Decisions

Made 2026-12-05:

1. **No libc, ever,** so no ported toolchain. Wiffer gets its own
   compiler, assembler and linker, in Swift.
2. **Vendor the embedded stdlib.**
3. **Vendor as much of swiftc as works:** swift-syntax's parser and
   companions, SwiftCompilerSources' optimizer (on NativeSIL), the test
   suites. This makes Swallow's middle end SIL.
4. **Switch the default compiler to Swallow** unless it's too slow
   (thresholds proposed in SH10). Done 2026-12-28.
5. **The name:** Swallow.

Open:

1. ~~**The thresholds** for "too slow" (SH10)~~: settled with the switch. 1.5× runtime, 1.5× size and 2×
   build time were kept but for the first build of a checkout, 2.41×, which was accepted.
2. ~~**SwiftLexicalLookup** (SH4)~~: settled, vendored without `TypeLookup/`
   (SH4 "As built").
3. **The pin** (SH0): the snapshot's commit (`2b0c27d`) or a tagged Swift
   release. A release is easier to cite and to move from, but moving the
   host toolchain means re-checking the test262 floors and the harness.
4. **The seed** (After SH14): upstream forever, or a checked-in Swallow.
