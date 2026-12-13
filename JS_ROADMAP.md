# JS Roadmap: test262 at 100%

Part 9 left lib/js as a working engine with a test262 floor. This document
plans the path from there to **every test262 test passing**, with nothing
skipped. It sits beside ROADMAP.md (Part 9 history, design decisions) and
uses the same rules: phases land one at a time, each phase raises floors,
and a floor is never lowered without a reason in the commit.

Numbers below are from `./run.sh --test262` on 2026-11-25: commit 0549197
plus the uncommitted Iterator work, test262 pinned at 2e58f87 (2026-11-11).

---

# What "100%" means

**Target (the gate):** every ECMA-262 test of the pinned test262 commit
passes in every mode its flags ask for (sloppy and strict, `module`, `raw`,
`async`): `test/built-ins`, `test/language`, `test/annexB` and
`test/harness`, **48 914 files**. A test counts once, as test262-harness
counts files. Nothing is in the skip list.

- **Proposals count.** test262 carries tests for proposals that aren't
  finished yet (Temporal, ShadowRealm, import-defer, decorators and others)
  behind `features:` tags. At a pinned commit their tests are fixed, so the
  cost is only implementing them, plus rework if a proposal changes before
  it's finished. They're in the gate, scheduled after the finished features.
  T13 sets the policy for new tags when the pin moves.
- **Hosts count.** Tests that need `$262.agent` (threads), `$262.createRealm`
  (more than one realm) or `$262.IsHTMLDDA` are in the target too. The runner
  has to provide those hooks.
- **Everything once "not planned" is now planned** (decided 2026-11-25):
  the "Not planned for Wiffer" block in `lib/js/tests/jstest262_skip.swift`
  goes. Tail calls, IsHTMLDDA, decorators, ShadowRealm, Atomics/SAB,
  Temporal and the rest each have a phase below.

**Tracked, not gated: `test/intl402`** (3 394 files). ECMA-402 is a
separate spec, and getting all of it to 100% is the most expensive part of
the suite: about 2 040 of the files are Temporal with non-ISO calendars
(Hebrew, Chinese, Islamic, ...) and named time zones, and the rest want a
large share of CLDR. Intl gets a web-shaped goal instead (T12): the
constructors sites use, with CLDR data for about 20 common locales. intl402
has its own floors that only rise, but it isn't part of "100%".

**Excluded: `test/staging`** (1 487 files, 1 409 of them SpiderMonkey
imports). test262 says those tests aren't reviewed yet, so no engine is
scored on them. T13 runs it for information only.

---

# Where we are

| Scope | Files | Pass | Fail | Skip |
|---|---:|---:|---:|---:|
| built-ins + language + annexB (run today) | 48 797 | 38 849 | 1 525 | 8 423 |
| harness (not run) | 117 | — | — | — |
| **Gate total** | **48 914** | **38 849 (79.4%)** | | |
| intl402 (not run; tracked, not gated) | 3 394 | — | — | — |

Against the files the runner already covers, that's 79.6% passing, 3.1%
failing and 17.3% skipped. Parse-only runs are clean: language parse is
23 785 pass, 0 fail. The RegExp parse run has 46 failures, all properties
of strings in `v`-mode (`\p{RGI_Emoji}` and similar).

**Where the 1 525 failures are:**

| Bucket | Failures | Phase |
|---|---:|---|
| Runner has no module loader for scripts (`import()` from a script test) | ~263 | T0 |
| Annex B function-in-block semantics (B.3.2) in eval, global and function code | ~485 | T1 |
| Scope and references: default-param scopes, `with`, compound assignment, completion values, global declaration errors | ~240 | T2 |
| Classes: fields, private names, `super` in initializers, subclassing | ~175 | T3 |
| `Function.prototype.toString` source text | 32 | T3 |
| `Error.prototype.stack` accessor (`error-stack-accessor`, not skipped) | 33 | T4 |
| Destructuring iterator protocol (`dstr`) | ~44 | T2 |
| Small built-in tail (bind, %ThrowTypeError%, JSON, Array, Math.f16round, AsyncFromSyncIterator, TypedArray `with`, ...) | ~60 | T4 |
| Other language odds and ends | ~190 | T2/T3 |

**Where the 8 423 skips are** (by the first matching reason):

| Skip reason | Tests | Phase |
|---|---:|---|
| Temporal | 4 624 | T11 |
| slow: code point sweep (`regExpUtils.js`) | 586 | T0 |
| explicit-resource-management | 426 | T6 |
| iterator-helpers (in progress, uncommitted) | 410 | T5 |
| Atomics, SharedArrayBuffer, Atomics.waitAsync, Atomics.pause | 607 | T9 |
| import-defer, source-phase-imports | 503 | T7 |
| regexp-modifiers, regexp-duplicate-named-groups, legacy-regexp, RegExp.escape | 292 | T5 |
| cross-realm, `$262.createRealm` | 177 | T8 |
| import-attributes | 100 | T7 |
| Array.fromAsync, await-dictionary | 184 | T6 |
| joint-iteration, iterator-sequencing, upsert | 194 | T5 |
| uint8array-base64, immutable-arraybuffer | 117 | T5 |
| ShadowRealm | 64 | T8 |
| tail-call-optimization | 35 | T10 |
| IsHTMLDDA | 35 | T12 |
| decorators | 24 | T12 |
| json-parse-with-source, Error.isError, Math.sumPrecise, nonextensible-applies-to-private | 45 | T5 |

---

# Ground rules

- **The skip list only shrinks.** Every phase ends by deleting its tags from
  `jstest262_skip.swift`. A skip is not a pass: the results report it as
  "not yet", and the phase isn't done while any of its tests are skipped.
- **Floors and ceilings.** `test262-floor.txt` keeps pass floors. T0 adds a
  skip *ceiling* per directory, so a test can't quietly move from fail to
  skip.
- **Fix the engine, not the test.** No per-test special cases. When a
  failure is really a runner bug, fix the runner and say so in the commit.
- **Hostile-input rules stay.** Nothing in this plan relaxes JSLimits, the
  "no Swift recursion per JS call" rule, the interrupt budget or the
  no-trap rule. New features get the same fuzz and gc-stress coverage as
  9J. Each phase adds its directories to the gc-stress sample.
- **Performance stays.** `jsbench_tests.swift` and the 9J perf numbers are
  checked at the end of every phase. A conformance fix that costs more than
  5% on the benchmarks needs a note in the commit.
- **Embedded Swift.** Everything has to build for the kernel/user target,
  not just hosttest. Large data (Unicode, CLDR, tzdata) is generated into
  tables by Python scripts in `lib/js/tools`, like the existing
  `js*tables.swift`.

---

# Phases

```
T0 runner: whole suite, honest counts
 ├─→ T1 Annex B functions in blocks ─┐
 ├─→ T2 scopes, references, completions ─→ T3 classes, toString
 ├─→ T4 built-in tail                │
 ├─→ T5 small finished features ─────┤
 │      └─→ T6 resource mgmt, async iteration
 ├─→ T7 module proposals             │
 ├─→ T8 realms (one heap, many realms) ─→ ShadowRealm
 ├─→ T9 agents and shared memory     │
 ├─→ T10 proper tail calls           │
 ├─→ T11 Temporal ───────────────────┼─→ T12 host hooks, decorators; Intl for the web
 └───────────────────────────────────┴─→ T13 100%, staying there
```

T1–T4 are mostly fixes inside the existing design. T8, T9 and T11–T12
are the big architectural or data-heavy pieces. Start them early in
parallel if more than one person is working on this.

## Phase T0: the runner covers everything

**Status: complete (2026-11-25).** The expanded pinned suite reports all
48,914 gated files: **39,757 pass / 1,318 fail / 7,839 skip**. Intl is tracked
separately: **691 pass / 2,703 fail / 0 skip**. Staging is opt-in and excluded
from both totals. Floors and full-run skip ceilings are recorded; no pass
floor was lowered.

Script imports now use a file-backed loader, including eval-relative imports;
real host time lets import evaluation timing tests finish. There are no
missing-loader errors or timeouts. Ten dynamic-import namespace failures
remain engine semantics scheduled for T7, rather than loader failures.
Negative tests check both phase and exact constructor name. Runner selftests
cover raw, async imports, resolution errors, negative-phase/type spoofing,
CanBlock capability selection and non-deterministic failures. CanBlock is
explicit host state ready for T9's Atomics implementation; T0 does not add
threads or shared memory. T8/T9 hooks throw explicit Test262Errors.

Results include directory timings, scoped feature counts, gated skips by
phase, and Intl failure reasons. Unicode sweeps run under the normal budget:
with the existing -Osize binary, full-range buildString took 85 ms;
construction plus ten property matches took 145–161 ms. All twelve
CharacterClassEscapes subgroup tests passed in 1,563 ms, so no blanket slow
override is justified by these measurements.

Validation: freestanding Embedded build; host sample **4,487 checks, zero
failures**; full run **4,493 checks, zero failures**; floors/ceilings;
GC stress (391 tests, zero differences); and full benchmarks
(Richards 113 ms, DeltaBlue 231 ms, JSON 58 ms, regex 91 ms, strings 33 ms).
These benchmark times are below the recorded 9J host timings, but the hardware
is different, so they are not a controlled performance comparison. T0 changes
only the host runner, reporting and fetch configuration. The existing engine
and Iterator work is preserved. Optional staging discovery was checked with a
filtered Temporal staging test and kept outside the gate.

**Goal:** one command reports pass/fail for all 48 914 gated files plus
intl402, and the counts are honest.

- **Fetch more.** `fetch_test262.sh` adds `/test/intl402/`, `/test/harness/`
  and `/test/staging/` to the sparse set (bump the `SET` suffix). The runner
  picks up `intl402` and `harness` (`staging` only with
  `WIFFER_TEST262_STAGING=1`).
- **A module loader for script tests.** Script tests that call `import()`
  fail with "no module loader": about 263 failures, most of
  `language/expressions/dynamic-import` and `language/module-code`. Give the
  runner a file-backed loader, resolving relative to the test's directory,
  for scripts as well as modules. Fixture files with syntax errors must
  reject with SyntaxError (32 of those failures are TypeError vs SyntaxError).
- **Slow tests run.** 586 tests skipped as "slow: code point sweep" (the
  `regExpUtils.js` include) must run. First profile `buildString` and the
  `\p` matching path under `-Osize`. If a test still takes over a second,
  give it a per-test budget override (a `slow` list with a bigger
  timeout), not a skip. Keep the per-directory timing in the results file.
- **Flags complete.** Check `raw`, `CanBlockIsFalse`/`CanBlockIsTrue`,
  `non-deterministic` and `negative.phase: resolution` handling against
  test262's INTERPRETING.md. Add a selftest per flag.
- **Reporting.** Results by feature tag as well as by directory
  (`test262-features.txt`), so each phase can see its own number. Add a
  skip ceiling column to `test262-floor.txt` (`<dir> <full> <sample>
  <skip-ceiling>`).
- **Stubs for later hooks.** `$262.agent` and `$262.createRealm` exist and
  throw a clear "not yet: T8/T9" Test262Error, so those tests fail visibly
  instead of being skipped. (Keep the skips in place until T8/T9, but count
  them by phase.)

**Done when:** `./run.sh --test262` runs built-ins, language, annexB,
intl402 and harness; slow tests are not skipped; the ~263 loader failures
pass; floors and skip ceilings are recorded. Expect about +700 passes.

## Phase T1: Annex B functions in blocks

**Status: complete (2026-11-26).** `annexB/language/*` has 0 failures (was
423) and `language/global-code` has 0. Full run: **40,259 pass / 816 fail /
7,839 skip** (+437 passes, no directory regressed). Floors raised.

- The parser wraps a clause function (`if (x) function f() {}`) in a
  synthetic block, so it gets its own scope like any block function.
- Switch cases instantiate their functions before any case selector runs.
  (They used to be emitted after the dispatch jump, so they never ran.)
- The var binding is skipped for `arguments` in function code. A simple catch
  parameter does not block it (B.3.5).
- Script and eval code run every declaration check before creating
  anything, via the `checkDeclare` op: lexical conflicts,
  CanDeclareGlobalFunction / CanDeclareGlobalVar, and eval's walk up to the
  variable environment, which skips catch parameters (B.3.4).
- In script and eval code, the Annex B var is created at run time
  (`declareAnnexB`) only if no enclosing environment or global lexical
  binding has the name and the global can take it. A flag guards the copy,
  and in eval the copy goes to the variable environment (`putVarName`).
- `f() = x`, `f() += x` and `for (f() in o)` call `f`, then throw a
  ReferenceError before the right side is evaluated.

The 10 `language/eval-code` failures left are not var hoisting. Eight are
eval inside arrow-function parameters declaring `arguments` (parameter
scopes, T2). The other two are `new.target` and `super` in direct eval.

**Goal:** B.3.2 (block-level function declarations web legacy semantics)
right in all three places: function code, global code and eval code
(direct and indirect).

- About 485 failures in `annexB/language/{eval-code,global-code,function-code}`,
  plus some of `language/eval-code`. The typical messages are "An initialized
  binding is not created prior to evaluation", `f is not defined`,
  "binding value is updated following evaluation" and
  `typeof f === "undefined"`.
- The spec work, in the compiler's scope analysis (`jsscope.swift`):
  - For each block-level function in sloppy code, decide whether replacing
    it with `var F` would cause an early error: a conflict with a lexical
    binding, a parameter name (functions), or `arguments`. The "skip-early-err"
    tests cover each kind (for, for-in, for-of, switch, try/catch).
  - If not, create the var binding (initialized to `undefined`) at function,
    global or eval entry, and copy the block's function value into it when
    the declaration is evaluated.
  - Global code: B.3.2.2 changes to GlobalDeclarationInstantiation
    (CanDeclareGlobalFunction / CanDeclareGlobalVar, configurable globals).
  - Eval code: B.3.2.3 changes to EvalDeclarationInstantiation, including the
    walk up the variable environments for lexical conflicts. Direct eval inside
    functions is the hard case: the var lands in the function's variable
    environment, which the compiler has to make dynamic when there's a
    direct eval.
- Also `if (x) function f() {}` (B.3.3, FunctionDeclarations in IfStatement
  clauses) and the `switch` case/default versions.

**Done when:** `annexB/language/*` has 0 failures, and `language/eval-code`
has none left that come from var hoisting.

## Phase T2: scopes, references and completion values

**Status: complete (2026-11-26).** Full gated run: **40,643 pass / 432 fail /
7,839 skip** (+384 passes, no directory regressed). All T2 parameter,
reference, completion, global declaration, destructuring and loop-head
failures pass. Remaining expression/statement failures belong to T3
(classes, names and direct-eval `new.target`/`super` context), T4 (restricted
function properties), and T7 (module namespaces); the broad done-when line
below includes these separately scheduled dependencies.

Functions now separate parameter, body-var and sloppy body-lexical
environments. Parameters initialize sequentially with TDZ checks; default
closures retain the parameter environment. Named function self bindings keep
immutable semantics even through dynamic lookup. Catch parameter defaults
also use a distinct environment from the catch body's lexical declarations.

Assignments preserve resolved bases across RHS evaluation, normalize compound
property keys once, and preserve the required nullish-base/key evaluation
order. Object environments recheck binding presence and resolve calls once.
Observable statement completions apply UpdateEmpty, and normally completing
finally blocks preserve the try/catch value. Loop heads use their TDZ scope
and per-iteration environments. Destructuring resolves targets before source
reads/steps, skips value getters for elisions, and closes iterators on abrupt
completion, early stop and generator return.

Validation: freestanding Embedded build; full host run **4,526 checks, zero
failures**; ordinary host sample **4,520 checks, zero failures**
(test262 **2,561 pass / 37 fail / 509 skip**); test262 GC stress **408
tests, zero differences**; regression
vectors also run with gcEveryAllocation. Floors raised without lowering any
floor or changing skips. Benchmarks: Richards 113 ms, DeltaBlue 232 ms,
JSON 56 ms, regex 92 ms, strings 57 ms. The strings result exceeds T0's
recorded 33 ms by more than 5%; its 300,000-iteration global loop now uses
saved references and generic property accesses to preserve assignment
semantics across RHS side effects. This is a recorded conformance cost;
reusing the validated global cache for saved references is future work.
These historical timings are not a controlled baseline build comparison.

**Goal:** the remaining runtime-semantics failures in `language/` that come
from environments and references.

- **Parameter scopes** (about 80: `dflt-params-ref`, `*-paramsbody-var`,
  `scope-head-lex`, `scope-body-lex`): a function with parameter
  expressions gets a separate var environment for its body (FunctionDeclarationInstantiation
  step 28). Parameters are in TDZ while their initializers run
  (`dflt-params-ref-later`, `-self`). A closure in a default value sees the
  parameter scope, not the body's `var`s. Same for methods, generators,
  async functions, arrows and class methods.
- **Named function expressions:** the name binding is immutable. Assigning
  to it in strict code throws TypeError and is ignored in sloppy code
  (`named-strict-error-reassign-fn-name-in-body*`).
- **References evaluated once and in order** (about 90, mostly
  `compound-assignment`, `logical-assignment` and `++`/`--`): `o[k] op= v`
  must call ToPropertyKey(k) once
  (`left-hand-side-property-reference-topropertykey-once`), and must resolve
  the binding before evaluating the right side, then use that same
  reference even if a `with` object or the global loses the binding
  (`S11.13.2_A5.*`, "Expected a TypeError but got a Test262Error"). That
  probably needs a "resolved reference" bytecode pair (resolve, then get/put
  through the saved base) used by every compound form.
- **`with` and object environments** (12): `Symbol.unscopables` read once per
  lookup in the right order, HasBinding re-checked at set time, the
  proxy-environment trap order tests.
- **Completion values** (about 54 `cptn-*`): `eval` of `while`, `do`,
  `for`, `switch`, `if`, `try`, `with` and blocks returns the spec's
  UpdateEmpty result. The compiler keeps a completion register only for
  code whose value is observable (eval and script top level).
- **Global declarations** (`script-decl-*`, `assign-to-global-undefined`):
  GlobalDeclarationInstantiation's TypeError/SyntaxError checks against
  non-configurable globals and existing lexical declarations across
  scripts (`$262.evalScript`).
- **Destructuring** (about 44 `dstr`): IteratorClose on abrupt completion
  and on early stop, `next` cached once (`iterator.next is not a
  function`), elision and rest stepping counts, and the
  `assignment/destructuring` order of evaluation.
- **`for-in`/`for-of` heads:** `head-let-bound-names-fordecl`,
  `head-const-bound-names-fordecl` early errors, and the TDZ scope for the
  head expression.
- **Annex B `f() = 1`** (`assignmenttargettype/callexpression*`): in sloppy
  code a call expression as an assignment target is a runtime
  ReferenceError, not an early error.

**Done when:** `language/expressions` and `language/statements` have no
failures outside class/function-toString tests (left to T3).

## Phase T3: classes, private names and `Function.prototype.toString`

**Status: complete (2026-11-26).** Class directories report **8,519 pass /
0 fail / 40 skip** (the skips belong to later phases), and
`built-ins/Function/prototype/toString` reports **80 pass / 0 fail / 0 skip**.
Full gated run: **40,917 pass / 158 fail / 7,839 skip** (+274 passes from T2).
No skip was added and no pass floor was lowered.

Uninitialized fields now evaluate and retain computed keys, and public field
creation invokes the receiver's [[DefineOwnProperty]], including Proxy traps.
Direct eval inherits private names and lexical class context, including the
home object, initializer restrictions and escaped arrows. Private bindings
remain hidden from JavaScript reflection. Existing private write checks and
class binding/heritage semantics pass the class tests.

Method source slices include modifiers, computed keys and comments while
excluding the static modifier; scripts already share retained source buffers.
Runtime function naming handles symbols, accessors and anonymous computed
initializers. Native source strings satisfy NativeFunction grammar. The runner
now reads CR-only test metadata as well as LF and CRLF; this fixed the last
source-text test and recovered additional previously misclassified tests.

Derived return validation occurs outside body exception handlers, and return
cleanup retains captured environments until the final `this` read. Dynamic
Function construction uses new.target's prototype, Symbol remains a valid
heritage constructor whose construction throws, and strict function poison
accessors preserve the existing unsupported sloppy caller value. A new eval
regression also exposed and fixed compiler recursion for `eval(...)()`.

Validation: freestanding Embedded build; full host run **4,568 checks, zero
failures**; ordinary sample **4,562 checks, zero failures** (test262
**2,581 pass / 17 fail / 509 skip**); test262 GC stress **428 tests, zero differences**; regression
vectors also run with gcEveryAllocation. Full benchmarks: Richards 117 ms,
DeltaBlue 241 ms, JSON 57 ms, regex 90 ms, strings 57 ms. These are within 5%
of T2's recorded timings; the existing strings conformance cost is documented
under T2. Historical timings are not a controlled baseline build comparison.

**Goal:** every class and function-source failure fixed.

- **Fields** (about 150 in `class/elements`): computed field keys evaluated
  once at class definition time and turned into own properties
  ("Symbol() should be an own property", "not initialized should be an own
  property"). `super` property access is allowed in field initializers and
  static blocks. `arguments` in an initializer is an early error. Field
  initializers run with the right `this` and home object.
- **Private names:** private names visible inside direct `eval` in a class
  body ("private name '#m' outside a class"), early errors for undeclared
  names that also cover nested classes and `eval`, `#x in obj`, private
  methods not writable, private accessors without a setter throw TypeError.
- **Class scoping:** the class binding is immutable inside the class
  ("inside" vs "outside" tests), in TDZ during `extends`, and the heritage
  expression is evaluated in the class scope.
- **Subclassing:** `super()` called twice throws ReferenceError after the
  second construction. `this` is in TDZ before `super()`. Derived
  constructors that return a non-object throw. `new.target` flows through.
- **Method `name` values:** names for symbol keys, getters and setters
  (`get foo`), and anonymous functions assigned to computed keys
  (`expressions/object/method-definition`).
- **`Function.prototype.toString`** (32): keep the exact source slice for
  every function form (methods, getters, setters, async, generators, class
  bodies, computed keys, comments between tokens). The parser already has
  source positions; the function object needs (start, end) into a kept copy
  of the source. Make that copy cheap (share the script's byte buffer, don't
  copy per function). Native functions must match the NativeFunction
  grammar.

**Done when:** `language/{statements,expressions}/class` and
`built-ins/Function/prototype/toString` have 0 failures.

## Phase T4: built-in tail

**Status: complete (2026-11-26).** Excluding the 46 RegExp
properties-of-strings tests that T5 owns, `built-ins/*` and
`annexB/built-ins/*` have 0 failures (from 83 at the start of T4, including
all 33 failing `error-stack-accessor` tests; the 2 cross-realm ones stay
skipped for T8). Full gated run: **41,008 pass / 67 fail / 7,839 skip**
(from 40,917 / 158 / 7,839: +91 passes, no directory regressed, no skip added
or removed). intl402 has not changed (691 / 2,703 / 0). All 67
failures left belong to other phases: 46 `v`-mode properties of strings
(`\p{RGI_Emoji}` and the rest, T5 item 2), and 21 module namespace and module
failures (T7): 10 `dynamic-import/namespace`, 8
`module-code/namespace/internals`, 2 `ambiguous-export-bindings` and
`top-level-await/rejection-order`. Floors raised.

- **Error.prototype.stack** is a `get stack`/`set stack` accessor pair. The
  stack string is kept in the error's [[ErrorData]] slot (slot 0 of a kind
  `.error` object), so errors no longer have an own `stack`. The setter follows
  SetterThatIgnoresPrototypeProperties: it throws TypeError for a non-string
  value or when the receiver is %Error.prototype%, and otherwise either creates
  the property or does Set through the receiver's traps. Uncaught-exception
  reporting, the console and the browser's module error path read the stack
  through `realm.reportedStack(v)`. That uses an own or inherited data string
  if there is one, otherwise the slot, and never runs JS.
- **Proxy-aware internals.** IsArray now throws for a revoked proxy everywhere
  it is used: concat, flat, ArraySpeciesCreate, JSON, and Object/Array
  `toString`, which now share one builtinTag path. A callable proxy is tagged
  "Function". CreateDataPropertyOrThrow in the Array methods goes through
  [[DefineOwnProperty]], so species proxies see their traps and splice's
  2^53 case ends instead of running until the budget runs out. JSON.parse's
  reviver and JSON.stringify use [[OwnPropertyKeys]]/[[GetOwnProperty]]/
  [[Delete]]/[[DefineOwnProperty]] through traps, and the reviver fixes its
  key list before calling back. Error `cause` uses HasProperty through traps.
  Constructing with a revoked proxy as new.target throws in GetFunctionRealm.
- **Array length**: ArraySetLength does ToNumber twice wherever it runs
  (`defineProperty`, `Reflect.defineProperty`, `Reflect.set` and assignment).
  The unshift and splice dense fast paths are skipped when growing could reach
  an indexed setter on the prototype chain.
- **Intrinsics**: %ThrowTypeError% is frozen (`length` and `name` are not
  configurable), and sloppy functions with non-simple parameter lists get
  unmapped arguments whose `callee` is %ThrowTypeError%.
  `Function.prototype[@@hasInstance]` is non-writable and non-configurable.
  %Object.prototype% is an immutable-prototype object. `Math.f16round` is added
  (it uses the existing round-half-even binary16 code). Typed arrays over
  resizable buffers cannot be made non-extensible. `Object.freeze`/`seal` throw
  when the integrity level can't be set.
- **Async-from-sync iterators** close the sync iterator when the value's
  promise can't be made, or when it rejects (`next`/`throw`, not done).
- **Promise.try** follows the 2026 spec text: it calls the callback first, and
  a normal result goes through PromiseResolve(C, v), so a promise of C comes
  back unwrapped.
- **Typed arrays**: `slice` with an overlapping species result copies from the
  front, one byte at a time, as the spec says. `with` converts elements lost
  to a shrink, so BigInt arrays throw. The fast paths that skip the iterator
  for an Array (typed array constructor, Array.from, GetIterator) now check
  that %ArrayIteratorPrototype%.next is still the original (new intrinsic
  `arrayIteratorNext`).
- **Lone surrogates in eval/Function source.** The source string is passed to
  the lexer as WTF-8 (`heap.wtf8Bytes`), not through a Swift String, so
  `\ud800` survives into regexp `source` and string literals. This also fixed
  4 `language/literals/regexp` tests.
- **Language, found along the way**: `super[key]` takes GetSuperBase when the
  reference is made: after the key expression, before ToPropertyKey, and once
  for compound assignment. The new `superBase` op turns the home object into
  its prototype, and the super get/put ops use that base. This fixed the 4
  `language/expressions/super/prop-expr-getsuperbase-*` tests, which were not
  scheduled in any phase.

Validation: the Embedded (freestanding) build passed. Full host run: **4,571
checks, zero failures**. Ordinary host sample: **4,565 checks, zero failures**
(test262 **2,590 pass / 8 fail / 509 skip**; all 8 are T5/T7). js-dom (100),
js-web (67) and browser (120) pass. The test262 GC stress run has **443 tests,
zero differences**, with T4 cases added to the stress list. New unit checks
cover the stack accessor, reporting an own stack, and lone surrogates through
eval. Full benchmarks: Richards 115 ms, DeltaBlue 235 ms, JSON 57 ms, regex
89 ms, strings 57 ms. These are within 5% of T3's recorded timings, but they
are not a controlled baseline comparison.

**Goal:** every failure under `built-ins/` and `annexB/built-ins/` that
isn't a missing feature.

- **`Error.prototype.stack`** (33, tag `error-stack-accessor`): a
  getter/setter pair on Error.prototype, with the stack string kept in an
  internal slot. The getter for non-Error receivers, the setter round trip,
  and own-property shadowing. Use the VM's existing frame information.
- **`Function.prototype.bind`** (7): TypeError for non-callable targets, and
  length/name read through getters in order.
- **%ThrowTypeError%** (5): one frozen intrinsic per realm, with non-configurable
  `length` and `name`, used for `arguments.callee` in strict functions and
  for `caller`/`arguments` on Function.prototype.
- **JSON** (9): `parse` reviver ordering with Proxy holders, errors thrown
  from `toJSON` or getters propagating, `stringify` with Proxy objects
  (`{"a":1,"b":1}`).
- **Array** (8): `length` define-own-property coercion order (ToNumber
  twice, per spec), `concat` with a revoked proxy, `splice` and `unshift`
  past 2^53-1 and their species trap order, `toString` when `join` isn't
  callable.
- **Math.f16round and Float16Array** (5): finish binary16 (round half to even
  through double, not float) and the `Math` property.
- **AsyncFromSyncIteratorPrototype** (8): close the sync iterator when
  `next`/`throw` produce a rejected promise.
- **Small items:** TypedArray `with` shrink coercion (2, noted as a 9E
  gap), `Object.freeze` on TypedArrays with elements, `Promise.try`,
  `Symbol` and `GeneratorFunction` misc, and annexB RegExp
  `source` escaping of lone surrogates (`\ud800`, not U+FFFD: a
  string-conversion bug at the edge).

**Done when:** `built-ins/*` and `annexB/built-ins/*` have 0 failures
(skips aside). With T1–T3 that makes the "fail" column 0 everywhere in the
current scope.

## Phase T5: small finished features

**Status: complete (2026-11-26).** None of the T5 tags is in the skip list,
and the RegExp parse run is **1,941 pass / 0 fail** (it was 46 fail; the
language parse run is 23,868 / 0). Full gated run: **42,102 pass / 21 fail /
6,791 skip** (from 41,008 / 67 / 7,839: +1,094 passes, 1,048 fewer skips, no
directory regressed). All 21 failures are T7 module/namespace tests, the same
21 as after T4. intl402 has not changed (691 / 2,703 / 0). Every test of a T5
tag passes except those that also carry a later phase's tag and stay skipped:
cross-realm (T8: 1 iterator-helpers, 2 Error.isError, 7 legacy-regexp,
1 RegExp.escape), Atomics/SharedArrayBuffer (T9) and import-bytes (T7) for 17
immutable-arraybuffer tests, and import-defer (T7) for 1
nonextensible-applies-to-private test. Floors raised, and the skip ceilings of
the directories that lost skips lowered to the new counts. The parse floors
(`jsTest262ParseFloor`, `jsReTest262ParseFloor`) were raised, and
regexp-modifiers and regexp-duplicate-named-groups left the parse runner's own
skip list. Each item was checked with test262 as it landed; the full runs were
41,683 after iterator-helpers and modifiers, 41,748 after the RegExp items,
41,929 after the first five small built-ins and 42,102 at the end.

- **Iterator helpers.** map / filter / take / drop / flatMap are Swift state
  machines on the existing kind `.iteratorHelper` object (flag user2, op code
  in internalInt), with the spec's generator states: reentrant next/return is a
  TypeError, return before the start closes the underlying iterator, and
  flatMap's return closes the inner iterator first. reduce / toArray / forEach /
  some / every / find, Iterator.from and %WrapForValidIteratorPrototype%
  (flag user3) are added. Argument validation failures close the receiver, and
  take/drop reject limits above 2^53 − 1, as the pinned tests expect.
  `Iterator.prototype[@@toStringTag]` and `.constructor` are the
  SetterThatIgnoresPrototypeProperties accessors.
- **Iterator.concat and Iterator.zip / zipKeyed** use the same helper object.
  zip keeps its (iterator, next) pairs in an internal holder and implements
  IteratorCloseAll (reverse order, first error wins) for shortest, longest
  (with padding) and strict modes.
- **RegExp modifiers.** `(?ims-ims:...)` is a new `.mod` AST node. The parser
  and the compiler track i/m/s per group, set compilation is cached per
  ignore-case state, and `\b`/`\B` under a local `i` in unicode mode get
  their own opcodes (wordBI/notWordBI).
- **Duplicate named groups.** A name may repeat when some disjunction holds
  the groups in different alternatives (each group's path of
  (group, alternative) pairs is compared). `\k<name>` becomes the
  backreferences to each group of that name in turn, and the `groups` and
  `indices.groups` objects take whichever group participated
  (`program.namedGroupIndex`).
- **RegExp.escape** follows EncodeForRegExpEscape.
- **Legacy RegExp statics** (`RegExp.$1`–`$9`, input/`$_`, lastMatch/`$&`,
  lastParen/`$+`, leftContext, rightContext). Regexps made by %RegExp% itself
  carry [[LegacyFeaturesEnabled]] (flag user0). A successful built-in exec
  records the subject and capture indices; a subclass instance's exec
  invalidates them, and the getters then throw. The getters throw for any
  receiver other than %RegExp%. compile() rejects subclass instances. The
  match/replace/split fast paths record their last match.
- **Properties of strings in `v` mode.** `tools/gen_js_emoji_tables.py`
  generates `jsregexpemoji.swift` (25 KB) from Unicode **17.0**
  `emoji-sequences.txt` and `emoji-zwj-sequences.txt`
  (https://www.unicode.org/Public/17.0.0/emoji/), the version of the existing
  UCD tables. It holds Basic_Emoji, Emoji_Keycap_Sequence, the RGI_Emoji_*
  sequences and RGI_Emoji (the union, built at run time). The script checks the
  files' version. A class with strings now compiles to a radix trie, so longer
  strings are still tried first, followed by the single characters and then "".
  It falls back to a flat alternation past 64 nested branch points. `\P{...}`
  and negated classes of these properties are SyntaxErrors.
- **Small built-ins.** `Error.isError`. `Math.sumPrecise` uses an exact
  2240-bit fixed-point accumulator (`JSExactSum`) with one round-half-even at
  the end. json-parse-with-source: the reviver gets `context.source` from parse
  records whose values are kept alive in an internal holder, so SameValue is
  safe whatever the reviver does; `JSON.rawJSON` (a frozen null-prototype
  object, flag user3) and `JSON.isRawJSON` are added, and stringify emits the
  raw text. `jsbuiltins_base64.swift` adds the Uint8Array base64/hex methods,
  following FromBase64/FromHex step for step. `getOrInsert` and
  `getOrInsertComputed` are added on Map and WeakMap. Immutable ArrayBuffers
  (flag user2) come with `transferToImmutable`, `sliceToImmutable` and
  `immutable`. They can't be detached, transferred or resized. TypedArray
  write-mode validation, species/from/of results, DataView setters and
  setFrom* throw before reading arguments, and element writes and defines are
  refused at the heap level. Private fields, methods and accessors can't be
  added to non-extensible objects (Proxies are not checked).

Validation: the freestanding Embedded build passed. Full host run: **4,612
checks, zero failures**. Ordinary host sample: **4,606 checks, zero failures**
(test262 **2,665 pass / 1 fail / 441 skip**; the failure is a T7 namespace
test). js-dom (100), js-web (67) and browser (120) pass. The test262 GC stress
run has **466 tests, zero differences**, with T5 cases added to the stress
list. New script cases (`jsT5Cases`) run plain and under gcEveryAllocation.
The unit vector that rejected `(?<a>.)|(?<a>.)` now accepts it and rejects
`(?<a>.)(?<a>.)`. Benchmarks: Richards 103–112 ms, DeltaBlue 189–231 ms,
JSON 55–56 ms, regex 88–91 ms, strings 59–61 ms. These are within 5% of T4's
timings (strings +3–5%), but they are not a controlled baseline comparison.
`WIFFER_TEST262_ONLY=1` (jstests.swift) runs only the test262 section, for
working on one directory with `WIFFER_TEST262_FILTER`.

**Goal:** delete the skip tags for library features that need no new
architecture. Work in this order, each its own commit with floors:

1. **iterator-helpers** (410 skipped, in progress in the working tree):
   finish `map`/`filter`/`take`/`drop`/`flatMap`/`reduce`/`toArray`/
   `forEach`/`some`/`every`/`find`, `Iterator.from`, the
   `%WrapForValidIteratorPrototype%`, and `return()` forwarding. Then
   delete the tag.
2. **RegExp:** `regexp-modifiers` (230: `(?i:...)`, `(?-m:...)`, scoped flags
   in the compiler), `regexp-duplicate-named-groups` (16: same name in
   different alternatives, `groups` picks the one that matched),
   `RegExp.escape` (20), `legacy-regexp` (26: `RegExp.$1`–`$9`, `lastMatch`
   and friends with the subclass/realm restrictions). Plus properties of
   strings in `v` mode (`\p{RGI_Emoji}`, `Basic_Emoji`, ...: the 46 RegExp
   parse failures). That needs emoji sequence tables generated from
   `emoji-sequences.txt` and `emoji-zwj-sequences.txt`, at the same Unicode
   version as the existing tables.
3. **Small built-ins:** `Error.isError` (12), `Math.sumPrecise` (10, exact
   summation, Shewchuk or a fixed-size bigint accumulator),
   `json-parse-with-source` (21, `context.source` in the reviver and
   `JSON.rawJSON`/`isRawJSON`), `uint8array-base64` (70, `toBase64`/
   `fromBase64`/`toHex`/`fromHex`/`setFrom*`; lib/crypto may already have
   codecs worth sharing), `upsert` (72, `getOrInsert`/`getOrInsertComputed`
   on Map/WeakMap), `immutable-arraybuffer` (47, `transferToImmutable` and
   checks in every TypedArray/DataView writer), `iterator-sequencing` (40,
   `Iterator.concat`), `joint-iteration` (82, `Iterator.zip`/`zipKeyed`),
   `nonextensible-applies-to-private` (2).

Before each item, check its tag's status in test262's `features.txt` and
the proposal's spec text at the pinned commit. Implement what the tests
test, not an older draft.

**Done when:** none of these tags is in the skip list, and the RegExp parse
run is 0 fail.

## Phase T6: resource management and async iteration

**Status: complete (2026-11-26).** None of the T6 tags (explicit-resource-management,
Array.fromAsync, await-dictionary, Symbol.dispose, Symbol.asyncDispose) is in
the skip list, and explicit-resource-management left the parse runner's skip
list too. Full gated run: **42,709 pass / 21 fail / 6,184 skip** (from
42,102 / 21 / 6,791: +607 passes, 607 fewer skips, no directory regressed).
The 21 failures are the same T7 module/namespace tests. By feature:
explicit-resource-management 423 / 0 / 7, Array.fromAsync 95 / 0 / 0,
await-dictionary 89 / 0 / 0. The 7 skipped ERM tests also carry cross-realm
(T8). Staging, for information: `staging/explicit-resource-management` is
52 / 0 / 1 (the skip is cross-realm). The language parse run is 24,058 / 0
(floor raised from 23,868). Floors raised and skip ceilings lowered for the
directories that lost skips.

What the pinned commit tests for **await-dictionary** is `Promise.allKeyed`
and `Promise.allSettledKeyed` (45 + 44 tests): the enumerable own keys of
an object (strings and symbols, in [[OwnPropertyKeys]] order, read with
[[GetOwnProperty]] then Get) are combined like Promise.all / allSettled, and
the result is a null-prototype object with the keys in input order. The
promise argument not being an object rejects; it doesn't throw.

- **`using` / `await using`.** `using` is a contextual word (JSWord.using).
  It starts a declaration when a binding identifier follows on the same line
  (`using [x]`, `using\nx` and `for (using of of ...)` stay expressions), and
  `await using` needs `await` to be the keyword there. Early errors: not at
  the top of a script or eval, not directly in a case clause, no binding
  patterns, an initializer except in a for-of head, no for-in head.
  The bindings are const (JSVarKind .using / .awaitUsing). The compiler
  lowers the rest of a statement list after its first `using` into a using
  region: a dispose capability in a local (disposeNew), then the statements
  under a finally (emitTry's finally half became emitWithFinally). Each
  declarator's value goes through disposeAdd (AddDisposableResource) before
  its binding is initialized. The finally runs DisposeResources in bytecode:
  disposeNext gives the next (method, value), the method is called with the
  ordinary call op, and in a region with `await using` disposeAwaitCheck
  says whether to await the result (with the ordinary await op, including
  the spec's Await(undefined) for `await using x = null`). A throwing
  disposer lands in a handler that calls disposeError, which builds the
  SuppressedError chain; disposeEnd throws the new completion. `for (using
  x = ...; ;)` disposes when the loop ends, and `for ([await] using x of
  ...)` gets a region per iteration inside the loop control, so break and
  continue dispose before the iterator closes. Function bodies, class static
  blocks and module bodies go through the same path. Termination skips the
  disposers, as it skips finally: the handlers are not run (checked in
  jsVMLimitTests).
- **Built-ins** (jsdispose.swift): Symbol.dispose / Symbol.asyncDispose as
  well-known symbols, SuppressedError (JSErrorKind .suppressedError),
  DisposableStack and AsyncDisposableStack (object kind .disposableStack;
  slot 0 the capability, user0 async, user1 disposed), with use / adopt /
  defer / move / dispose / disposeAsync / disposed. %IteratorPrototype%
  [@@dispose] and %AsyncIteratorPrototype%[@@asyncDispose]. The same
  capability code backs the syntax and the stacks: sync disposal runs as a
  Swift loop, disposeAsync as a state machine resumed by promise reactions.
  A sync @@dispose behind async-dispose is wrapped so its result is not
  awaited and its throw becomes a rejection.
- **Array.fromAsync** (jsbuiltins_fromasync.swift) is a state machine with
  one promise reaction per Await, so the tick counts match. Async iterables,
  sync iterables through CreateAsyncFromSyncIterator, and array-likes; a
  throwing or rejecting mapper, or a failed define, closes the iterator
  (awaiting return()) and rejects with the original error.
- **Promise.allKeyed / allSettledKeyed** reuse the Promise.all element
  functions; the keys ride in the capability record. allSettled and
  allSettledKeyed now link an element's fulfill and reject functions before
  then() runs, so a thenable that calls both at once only counts the first.

Validation: the freestanding Embedded build passed (`./build.sh`). Full host
run: **4,664 checks, zero failures**. Ordinary host sample: **4,659 checks,
zero failures** (test262 **2,706 pass / 1 fail / 400 skip**; the failure is
the T7 namespace test). js-dom (100), js-web (67) and browser (120) pass.
GC stress (full run): **485 tests, zero
differences**, with T6 cases added to the stress list. T6 script cases are in
jsVMCases and jsVM2Cases (so they run plain, under gcEveryAllocation and as
VM fuzz seeds), and `using` syntax is in the parser's valid and invalid
samples (parser fuzz seeds). Benchmarks: Richards 111 ms, DeltaBlue 232 ms,
JSON 57 ms, regex 86 ms, strings 58 ms, flat against T5.

**Goal:** `explicit-resource-management` (426 plus 53 in staging),
`Array.fromAsync` (95), `await-dictionary` (89).

- **`using` and `await using` declarations:** parser (`using` is
  contextual: `using [x]` is not a declaration; no `using` at the top of a
  script), early errors, and the compiler lowering each block with `using`
  into try/finally with a DisposeResources step that builds a
  `SuppressedError` chain. `for (using x of ...)` and `await using` in
  async functions and modules.
- **Built-ins:** `DisposableStack`, `AsyncDisposableStack`,
  `SuppressedError`, `Symbol.dispose`, `Symbol.asyncDispose`, `[Symbol.dispose]`
  on the iterator prototypes (`%IteratorPrototype%`,
  `%AsyncIteratorPrototype%`).
- **`Array.fromAsync`:** async iteration with the sync-iterable fallback,
  awaiting each value, and closing on error.
- **`await-dictionary`:** read the tests and the proposal at the pinned
  commit first (`Promise.allKeyed`-style combinators). Sized by the tests.
- The `finally`-path code must keep the interrupt rule: termination still
  skips disposers, as it skips `finally`.

## Phase T7: module proposals

**Status: complete (2026-11-26).** None of the T7 tags (import-attributes,
json-modules, import-text, import-bytes, import-defer, source-phase-imports,
source-phase-imports-module-source) is in either skip list, and
`$262.AbstractModuleSource` left the skip-source list. The pinned commit has no
import-assertions tests (the tag was removed from the skip list too; the
deprecated `assert {}` form is not parsed). Full gated run: **43,333 pass /
0 fail / 5,581 skip** (from 42,709 / 21 / 6,184: +624 passes, 603 fewer skips,
no directory regressed). The 21 module/namespace failures are fixed, and the
gated fail column is 0. By feature: import-attributes 101 / 0 / 0, json-modules
14, import-text 6, import-bytes 5, import-defer 252, source-phase-imports 251,
source-phase-imports-module-source 108, all with no failures or skips. The
language parse run is 24,653 / 0 (floor raised from 24,058). intl402 has not
changed (691 / 2,703 / 0). Staging, for information:
`staging/source-phase-imports` is 2 / 0 / 0. Floors raised, and the skip ceilings of
built-ins/AbstractModuleSource, language/expressions, language/import and
language/module-code lowered to the new counts.

- **Syntax.** `with { key: "value" }` after the specifier of import
  declarations, `export ... from` and `export * from` (keys are
  IdentifierNames or strings, values are strings, a duplicate key is an early
  SyntaxError, and a line break before `with` is allowed). The clause is a
  `.withClause` node in a side table (`JSAST.withClauses`). `import defer * as
  ns from` (namespace imports only) and `import source x from` set the
  importDecl's op to the phase. `defer` and `source` are contextual (`import
  source from "m"`, `import source from from "m"` and `import defer from "m"`
  all parse as the spec says). `import(x, options)`, `import.defer(...)` and
  `import.source(...)` take the same arguments (trailing commas, no spread).
  The `dynamicImport` op takes the phase as a u8 operand and the options from
  the stack.
- **Module requests.** A module's requests are ModuleRequest records
  (specifier, sorted attributes, phase); the module map key is the url for
  JavaScript and (url, type) otherwise. A key other than `type` is a
  SyntaxError at load for a static import and a TypeError for import();
  `import()` reads `options.with` synchronously (own enumerable string keys,
  string values) and rejects with a TypeError. Types `json`, `text` and
  `bytes` are synthetic modules with a default export: JSON.parse of the text
  (a SyntaxError at load), the text, or a Uint8Array over an immutable
  ArrayBuffer. Other types are a TypeError. Hosts get a new
  `moduleRequestLoader` hook with the request (the old `moduleLoader` still
  works), `moduleRequestList(source:)`, and a `.moduleSource(url:className:)`
  load result.
- **Namespace objects** are now module namespace exotic objects (object kind
  `.moduleNamespace`, a JSExoticHandler) with the spec's internal methods over
  a per-module export table (sorted names, pinned keys, resolutions).
  `[[GetOwnProperty]]`, `Object.keys` and friends read through the binding, so
  an uninitialized export is a ReferenceError (with `super` access too).
  `[[DefineOwnProperty]]` follows the spec, `[[Set]]` is false, and the
  prototype is immutable null. ParseModule's reclassification is implemented:
  `import * as ns; export { ns }` (and the same for a source import) is an
  indirect export, so two modules re-exporting it are not ambiguous.
- **import defer.** InnerModuleEvaluation evaluates only
  GatherAsynchronousTransitiveDependencies of a deferred request. The deferred
  namespace (`[[Deferred]]`, flag user0, @@toStringTag "Deferred Module",
  one per module) runs EvaluateModuleSync on the first access to a string key
  other than "then". That is a TypeError when ReadyForSyncExecution is false
  (the module or a dependency is evaluating, or needs top-level await), and it
  rethrows a module's evaluation error. `import.defer()` resolves once the
  async dependencies have been evaluated. That is an internal all, which does
  not call `Promise.prototype.then`. The gathering and readiness walks are
  iterative.
- **Source-phase imports.** `%AbstractModuleSource%` is an intrinsic (not a
  global): its constructor always throws a TypeError, and its prototype's
  @@toStringTag getter returns [[ModuleSourceClassName]] (object kind
  `.moduleSource`) or undefined. A host module source's [[Prototype]] is a
  prototype per class name, under %AbstractModuleSource%.prototype (as
  WebAssembly.Module's would be). GetModuleSource of a JavaScript, JSON, text
  or bytes module is a SyntaxError at link (or a rejection from
  `import.source()`). The test262 runner answers `'<module source>'` with a
  host module source, and `$262.AbstractModuleSource` is the intrinsic. A
  module reached only through a source-phase import is loaded, but its own
  imports are not loaded, linked or evaluated.
- **Leftovers.** AsyncModuleExecutionRejected rejects the module's own
  capability before its async parents' (`top-level-await/rejection-order`).
- **lib/browser:** the page's module loader uses `moduleRequestLoader`. It
  supports `type: "json"`, which needs a JSON MIME type (`*/json` or a
  `+json` subtype; a response with no Content-Type is accepted), and it
  rejects other types (text and bytes are not in HTML yet). It records each
  module's Content-Type when the module is fetched.
- **Async module loading (BROWSER_ISSUES #1).** A loader may answer
  `.pending`: the module is being fetched. `import()` then parks its job
  (promise pending) until the host calls `realm.resumePendingImports()`,
  which re-queues it to load its graph again from the start (modules already
  answered are in the module map, so a retry costs a walk). Outside
  `import()` `.pending` is a TypeError. lib/browser answers `.pending` for
  modules it has not fetched, fetches them and their static imports through
  the loader (one fetch per URL, `maxModules` and `maxModuleBytes` per
  page), and resumes once an arrival's known graph has settled; a failed
  fetch rejects with a TypeError. A `<script type=module>` that hits
  `.pending` (a module found late) reruns once the fetch settles.

Validation: the freestanding Embedded build passed (`./build.sh`). Full host
run: **4,714 checks, zero failures**. Ordinary host sample: **4,709 checks,
zero failures** (test262 **2,747 pass / 0 fail / 360 skip**). js-dom (100),
js-web (67) and browser (124, with JSON module, MIME and unsupported-type
cases) pass. GC stress (full run): **507 tests, zero differences**, with T7
cases added to the stress list. T7 module cases (JSON/text/bytes, attribute
errors, import() options, deferred evaluation, identity, async dependencies,
errors, namespace internals, source phase) are in jsVM2ModuleCases, so they
run plain, under gcEveryAllocation and as module fuzz seeds. The new syntax is
in the parser's valid samples (script and module, which are also parser fuzz
seeds) and invalid module samples. Benchmarks (four runs): Richards 114 ms,
DeltaBlue 232–236 ms, JSON 57–58 ms, regex 88–91 ms, strings 56–57 ms. All
are within 3% of T6 except regex, which is 2–6% above T6's 86 ms but within
T5's 88–91 ms. T7 changes
no RegExp or property fast-path code, so this looks like layout noise, not a
regression. A module namespace property read now goes through the exotic
handler (a dictionary lookup) instead of an accessor call.

**Goal:** `import-attributes` (100), `json-modules`, `import-defer` (252),
`source-phase-imports` (251) and `AbstractModuleSource` (8), plus the 12
`module-code` failures.

- **Import attributes:** `with { type: "json" }` in static and dynamic
  imports, attribute validation (unknown keys are a SyntaxError, which the
  host decides), the attributes passed to the host loader hook, and the
  module map keyed by (specifier, type). **JSON modules** on top.
  `import-text` and `import-bytes` if the pinned commit has tests for them.
- **`import defer * as ns`:** a deferred namespace object that evaluates the
  module (and its async dependencies, eagerly) on first property access. That
  touches the namespace exotic object and the module evaluation state machine
  in `jsmodule.swift`.
- **`import source x from`:** source-phase imports, `%AbstractModuleSource%`,
  and the host hook returning a source object. With no WebAssembly, test262
  only checks the syntax and the errors, so this is mostly the parser and
  error paths.
- **module-code failures:** star-export conflict resolution
  (`namespace-unambiguous-if-import-star-as-and-export`), namespace object
  internals (`[[DefineOwnProperty]]`, `[[Set]]`, `Symbol.toStringTag`), and
  TDZ ReferenceErrors through namespaces.
- **lib/browser:** `type: "json"` should also work in the browser's module
  loader (fetch with JSON MIME check). Small, and keeps the engine and the
  browser in step.

## Phase T8: realms

**Status: complete (2026-11-27).** `cross-realm`, `ShadowRealm` and
`FinalizationRegistry.prototype.cleanupSome` left the skip list, and
`$262.createRealm` left the skip-source list. Full gated run: **43,586 pass /
0 fail / 5,328 skip** (from 43,333 / 0 / 5,581: +253 passes, 253 fewer skips,
no directory regressed). By feature: ShadowRealm 64 / 0 / 0, cross-realm
188 / 0 / 4. The 4 cross-realm tests still skipped are the SharedArrayBuffer
`proto-from-ctor-realm` tests (T9). Harness went from 115 to 117. intl402 has not
changed (691 / 2,703 / 0). Its 10 cross-realm tests fail because the Intl
constructors fall back to their own `prototype`, not to newTarget's realm's
intrinsic. That belongs to Intl (T12). `cleanupSome` has no tests at the pinned commit.
`host-gc-required` stays skipped: only `test/staging` uses it (ungated), and
with the tag removed 14 of its 15 tests pass. The one that fails,
`sm/regress/regress-1507322-deep-weakmap`, times out on GC cost, not on
realms. Floors raised, and skip ceilings lowered for every directory that
lost skips.

- **One heap, many realms.** A JSRealm is now the agent: the heap, VM stack
  and frames, job queue, native table, code table and module records are
  shared. A realm is a `JSRealmRecord` (intrinsics, global object, global
  lexical scope, legacy RegExp captures, a host value) in
  `JSRealm.realmRecords`. Record 0 is the embedder's realm and is current
  whenever no code runs. The current record's state stays in the JSRealm's
  own fields (`intrinsics`, `global`, `globalLex`, ...), so all existing
  code (`realm.intrinsic(...)`, `realm.objectPrototype`, `makeError`,
  `heap.newObject`) means "the current realm" with no change, and
  `switchRealm` swaps the fields when a call crosses realms. The embedding
  API is unchanged: `runtime.makeRealm()` still gives a fresh heap, so the
  browser still has one realm per document, and lib/browser, js-dom and
  js-web needed no edits.
- **[[Realm]] without a lookup.** Every object cell has a `realm: UInt16`
  in padding it already had (no size change), stamped from
  `heap.realmStamp` by newObject/newArray/newStringObject. A function's
  [[Realm]] is its stamp. `enterFunction` and `restoreFrame` switch to the
  callee's realm when the stamp differs, and record the caller's realm in
  `JSFrame.callerRealm`. Every frame pop, including the unwinding path,
  switches back. `callNative` does the same around a built-in. Same-realm
  calls pay one byte compare. Jobs carry the realm they were queued in.
  `functionRealm()` is GetFunctionRealm: bound functions and proxies go to
  their target, and a revoked proxy is a TypeError.
- **Current-realm audit.** GetPrototypeFromConstructor falls back to
  newTarget's realm (`intrinsic(_:realm:)`). The CreateDynamicFunction
  generator, async and async-generator constructors now honour newTarget,
  which they did not before. ArraySpeciesCreate maps another realm's %Array% to
  this realm's. The class-constructor [[Call]] TypeError comes from the callee's
  realm, and a derived constructor's return-value TypeError or
  ReferenceError comes from the caller's. Function.prototype.call and apply
  throw their own errors in their own realm, and keep the no-recursion fast
  path. RegExp.prototype.compile rejects another realm's RegExp.
  `Symbol.for` uses one agent-wide registry. %ThrowTypeError% is per realm.
  The module map is per realm (`moduleMapKey`). Errors from built-ins come
  from the built-in's realm, because built-ins run in their own realm.
- **createRealm.** `JSRealm.createRealm()` makes a record and runs
  `installBuiltins` with it current. `registerNative` reuses the first
  realm's table entries by position (name and length must match), so native
  indices (`es.*Fn`, call/apply, generator resume) stay agent-wide and a
  realm adds no natives. A hosttest checks this. Garbage collection is
  deferred while the installers run (`heap.gcDeferred`): they were never
  root-safe, and the GC stress run caught this. The bytes still count, and the next
  safe point collects and enforces the cap. Realms are not collected
  before their agent is. `JSLimits.maxRealms` (default 64, 8 in `.small`)
  bounds them, and going past it is a RangeError. `$262.createRealm()` in
  the runner returns the new realm's own `$262`.
- **ShadowRealm** (`jsshadowrealm.swift`, object kind `.shadowRealm`):
  the constructor, `evaluate` (an indirect eval in the shadow realm, where a
  parse error is a SyntaxError of the caller's realm and an abrupt completion
  is a TypeError of the caller's realm), `importValue` (import() in the shadow
  realm, then the export, with rejections turned into TypeErrors through the
  caller's %ThrowTypeError%), and wrapped function exotic objects (a native
  of the realm they wrap into, with CopyNameAndLength; only primitives and
  callables cross, and a termination still propagates). ShadowRealm is a
  global in every realm, the browser's included. A shadow realm gets only the
  ECMAScript globals, not the DOM.

Validation: `./build.sh` (freestanding Embedded) passed. Full host run: js
**4,728 checks, zero failures**. Ordinary host sample: js 4,723 checks (test262
**2,766 pass / 0 fail / 341 skip**), js-dom 100, js-web 67 and browser 124, all
passing. GC stress: **521 tests, zero differences**, with T8 cases added to
the stress list. A `WIFFER_TEST262_GC=1` runner knob reruns a filtered set
under gcEveryAllocation. New jsVM2 script and module cases cover
ShadowRealm, the boundary, importValue and per-realm module maps. They run
plain, under gcEveryAllocation and as fuzz seeds. A new "vm2 realms" section
covers native reuse, cross-realm arrays and errors under gcEveryAllocation,
and maxRealms. Benchmarks, T7 binary and final T8 binary back to back, best of five,
two rounds each: Richards 109–110 vs 110–111 ms, DeltaBlue 230–234 vs 235–237 ms,
JSON 58 vs 56 ms, regex 88–91 vs 89–90 ms, strings 56 vs 55 ms. Every result
is within 3%, inside the run-to-run noise.

**Goal:** `$262.createRealm`, `cross-realm` (175 tests) and `ShadowRealm`
(64).

This is the first architectural change. **Today a realm owns its heap**
(`JSRealm.heap`), so two realms can't share values. The spec model is one
agent (one heap, one job queue) with many realms.

- **Split heap from realm.** `JSHeap` moves to the runtime/agent. A realm
  becomes intrinsics + global object + global environment + template map,
  all in that heap. Every function object gets a [[Realm]] slot, and every
  native function knows its realm (today it's implicit).
- **Audit every "current realm" use:** `GetFunctionRealm` for
  `GetPrototypeFromConstructor` (cross-realm `new`), `ArraySpeciesCreate`'s
  realm check, errors thrown in the callee's realm vs the caller's,
  `Function`/`eval` in another realm, `Symbol.for` (agent-wide registry),
  the `%ThrowTypeError%` per realm, `Array.isArray` on other realms'
  proxies, and `instanceof` across realms.
- **Limits and GC:** heap byte limits move per runtime. The GC roots all
  realms of the heap. Browser behavior stays the same, still one realm per
  document, so the browser isn't affected except through the API move.
- **`$262.createRealm()`** returns the new realm's `$262` (with
  `evalScript`, `global`).
- **ShadowRealm:** `new ShadowRealm()`, `evaluate`, `importValue`, and the
  callable boundary (wrapped functions, only primitives and callables cross,
  TypeError otherwise, errors re-thrown as fresh TypeErrors in the caller
  realm).

**Done when:** `cross-realm` and `ShadowRealm` are gone from the skip list;
the 9J perf numbers hold (the realm lookup must not cost a hash per call).

## Phase T9: agents and shared memory

**Status: complete (2026-11-27).** `Atomics`, `SharedArrayBuffer`,
`Atomics.waitAsync` and `Atomics.pause` left the skip-feature list and
`$262.agent` left the skip-source list. Full gated run: **48,820 pass / 0
fail / 94 skip** (from 48,210 / 0 / 704: +610 passes, 610 fewer skips, no
directory regressed). By feature: Atomics 384 / 0 / 0, SharedArrayBuffer
463 / 0 / 0, Atomics.waitAsync 101 / 0 / 0, Atomics.pause 5 / 0 / 0;
`built-ins/Atomics` 389 / 0 / 0 and `built-ins/SharedArrayBuffer`
104 / 0 / 0. The 4 SharedArrayBuffer `proto-from-ctor-realm` tests T8 left
pass. The remaining 94 skips are T10's and T12's. intl402 has not changed
(823 / 2,571 / 0). Three ungated staging tests (preventExtensions/seal of
views of growable SharedArrayBuffers) pass now too. Floors raised, and skip
ceilings lowered for every directory that lost skips.

- **Shared blocks** (`jsshared.swift`). A SharedArrayBuffer is an
  `.arrayBuffer` object whose internalInt is negative: an index into
  `JSHeap.sharedStores`, which holds a reference to a `JSSharedBlock` (a
  Swift class: Embedded reference counts are atomic). The block is raw
  memory outside every heap, allocated at maxByteLength up front and never
  moved, so `grow` only raises an atomic length and other agents' views
  stay valid. Sweeping the buffer drops this agent's reference; the last
  one frees the block. `realm.sharedArrayBufferBlock(_:)` and
  `realm.newSharedArrayBuffer(_:)` hand a block to another agent.
- **One store API.** Every byte access of a buffer now goes through the
  `JSHeap` store accessors (`storeCount`, `withStoreBytes`,
  `withMutableStoreBytes`, `storeBytes`, `writeStoreBytes`, `storeByte`),
  so typed arrays, DataView, base64/hex, TextEncoder/TextDecoder (js-web)
  and slice work unchanged over shared memory. ArrayBuffer.prototype
  rejects a SharedArrayBuffer (and slice's species result), detach refuses
  one, and a fixed-length view of a growable one can be made
  non-extensible.
- **Real atomics, without Synchronization.** Atomics are the stdlib's
  seq-cst pointer-sized compare-exchange (`lock cmpxchg`) on the aligned
  8-byte word holding the element. Every operation is a CAS loop on that
  word, so a neighbour's plain write is never lost. The first version used
  Swift Synchronization's `Atomic`, but importing it brings in a second
  copy of the Embedded runtime's `swift_retain` that LLVM won't inline.
  That turned every retain in the engine into a call (+17% DeltaBlue). On an
  ArrayBuffer, Atomics are plain reads and writes (one agent). The order of
  ValidateIntegerTypedArray, ValidateAtomicAccess and RevalidateAtomicAccess
  follows the spec, including immutable-buffer writes.
- **Waiting.** Each block has a FIFO waiter list behind a spin lock.
  `Atomics.wait` needs `realm.agent.canBlock` ([[CanBlock]], false by
  default), sleeps through the embedder's `agent.sleep` at most 1 ms at a
  time, and calls the runtime's interruptHandler between sleeps. So a wait
  stays interruptible and the budget bounds it. A termination removes the
  waiter. `waitAsync` keeps the promise in a persistent handle. A notify
  from the same agent queues the resolution job at once. One from another
  agent marks the waiter and bumps the waiting agent's signal word. The
  waiting agent picks that and timeouts up in runJobs (a one-line hook in
  jspromise.swift) and in `realm.pollAsyncWaits()`. JSEventLoop counts
  timed async waits as pending work and sleeps until the next deadline.
- **Agents in the runner** (`jstest262_agent.swift`, host.h). Each
  `$262.agent.start` is a pthread with its own JSRuntime and realm. Agents
  share only blocks and a spin-locked hub (reports, the broadcast mailbox).
  The main agent can block unless the test says `CanBlockIsFalse`, as in
  the shells test262 targets (atomicsHelper's safeBroadcast calls
  Atomics.wait). The budget has a wall-clock deadline too, and every runner
  wait (broadcast, sleep, getReport loops, the async drain) checks it. At
  the end of each variant the runner sets `shutdown`, which every worker's
  interrupt handler returns, and joins the threads, so no agent outlives its
  test. The Atomics directory passed six full runs in a row and three
  with 32 CPU-burning processes beside it, then (after the final atomics
  change) four more during a `./build.sh`, with no flakes.
- **No shared mutable globals.** Audit of `nonisolated(unsafe)` and global
  `var`s: Math's lazily filled `jsTwoOverPi` table became a lazy `let`
  (swift_once is thread-safe in Embedded), and the runner's
  `jsTest262DrainJobs` became a `let`. Everything else global in lib/js is
  an immutable value.
- **`JSHeap.slot`.** While chasing the Synchronization regression, -Osize
  turned out to copy the whole object cell (four retains and releases) in
  `slot`. It now borrows the cell through its address. That alone makes
  Richards about 8% and DeltaBlue about 6% faster.

Validation: `./build.sh` passed. Host run: js **4,810 checks, zero
failures**; js-dom, js-web and browser all pass. GC stress: **589 tests, 0
differ**, with T9 tests added to the stress list. Atomics, SharedArrayBuffer and
`sab` paths also pass a `WIFFER_TEST262_GC=1` run (one GC-rooting bug in
waitAsync's result object was found that way and fixed). New
`jsSharedMemoryTests` cover atomics, growth, errors, waitAsync ordering,
two agents in one thread (block hand-over, a cross-agent notify, a timeout
on a fake clock, block release on GC), JSEventLoop settling a timeout, and
a blocking wait that times out and one that is interrupted. They run plain
and under gcEveryAllocation, and are 9J fuzz seeds. Two runner selftests
start real agent threads. Benchmarks, T8+T11 binary and final T9 binary,
best of five, two rounds: Richards 106–110 vs 99–100 ms, DeltaBlue
198–199 vs 188–192 ms, JSON 55 vs 56 ms, regex 94–95 vs 85–87 ms, strings
64–65 vs 58 ms.

**Goal:** `SharedArrayBuffer`, `Atomics` (including `wait`, `notify`,
`waitAsync`, `pause`) and `$262.agent`: about 600 skipped tests plus the
`built-ins/{Atomics,SharedArrayBuffer}` directories (about 500).

- **SharedArrayBuffer:** a backing store outside any heap, reference-counted
  across agents, with growable SABs (`grow`, `maxByteLength`,
  `growable`). TypedArrays and DataView over SAB, and every TypedArray
  method's SAB paths (test262 runs much of `TypedArray` again over SAB).
- **Atomics:** `add`/`and`/`compareExchange`/`exchange`/`isLockFree`/
  `load`/`or`/`store`/`sub`/`xor` on all integer types and BigInt64, as
  real atomics (Swift Synchronization, or small asm helpers on x86-64, as the
  kernel already does). `wait`/`notify` with a per-address waiter list,
  `waitAsync` with promise resolution through the agent's job queue,
  `Atomics.pause`.
- **Agents:** `$262.agent.start/broadcast/receiveBroadcast/report/
  getReport/sleep/monotonicNow/leaving`. Each agent is its own JSRuntime on
  its own thread. In hosttest that's pthreads (host test-only C, allowed by
  Decision 5). `CanBlockIsFalse` for the main agent vs `CanBlockIsTrue` for
  workers.
- **The engine has to be thread-safe at the runtime boundary.** No globals
  shared between runtimes. Audit `nonisolated(unsafe)` statics in lib/js
  (atom tables, caches, `jsTest262DrainJobs`), and make them per-runtime or
  immutable.
- **On Wiffer itself:** there are no user-space threads yet ("After Part 9"
  in ROADMAP.md). The engine work doesn't depend on them, but running these
  tests on the OS, and `Worker` in the browser, do. Decide (below) whether
  "100%" means on hosttest or also in QEMU.

## Phase T10: proper tail calls

**Status: complete (2026-11-27).** `tail-call-optimization` left the skip
list: the feature is **35 / 0 / 0**. Full gated run: **48,245 pass / 0 fail / 669
skip** (from 48,210 / 0 / 704: +35 passes, 35 fewer skips, no directory
regressed). intl402 is unchanged (823 / 2,571 / 0). Floors raised and skip ceilings
lowered for TOTAL, language/expressions, language/statements and
built-ins/Proxy. Nothing in the phase is left: all 35 tests pass, including
the Proxy realm test and the three `eval`-named ordinary calls.

- **Bytecode.** Two new ops at the end of JSOp: `tailCall u16` and
  `tailCallArray` are `call` and `callArray` in tail position. A direct-eval
  form in tail position sets bit 14 of `directEval`'s count (bit 15 is
  still "in a parameter list"), so `return eval(x)` is a tail call when
  `eval` is not %eval% (the `tco-non-eval-*` tests); a real direct eval is
  not a tail call, as in the spec.
- **Compiler** (`markTailCalls`, `finishTailCalls` in jscompiler.swift).
  HasCallInTailPosition on the returned expression and on concise arrow
  bodies: the call itself, both arms of `?:`, the right of `&&` `||` `??`,
  the last of a comma list, an optional chain ending in a call, tagged
  templates. Only when the `return` leaves the frame directly: strict code,
  not a generator or async function, not a class constructor (its result is
  checked after the body), and no enclosing try/finally, `using` or for-of
  (they have cleanup to run, and the return is routed through it). Handler
  regions are only known when the function is finished, so a last pass
  demotes any tail op inside one (a `try` block, a catch with a finally) to
  the ordinary op. A `finally` body and a catch without a finally are tail
  positions, as in the spec, and those tests pass.
- **VM** (`dispatchTailCall`, `tailEnterFunction` in jsvm.swift). A tail op
  resolves bound functions and same-realm Function.prototype.call/apply
  (they PrepareForTailCall themselves) without recursion, as dispatchCall
  does. A compiled callee then replaces the running frame: every check that
  can throw (callee code, interrupt budget, stack room) runs while the frame
  is still there; then `[f this args...]` moves down over the frame's own
  callee slot, the frame pops (its caller's env and realm come back, exactly
  as on return), and the callee's frame is pushed at the same base with the
  same mode (normal, setter, getter-for-call) and entry flag, so its `ret`
  returns straight to the caller, including out of a nested execute().
  enterFunction's frame-building half is shared (`pushFunctionFrame`,
  always inlined). Any other callee (a built-in, a proxy, a class
  constructor, a non-callable, call/apply of another realm) is an ordinary
  call through dispatchCall, and the `ret` after the op returns its result;
  so is a tail op in a construct frame. Errors keep their realms: a
  non-callable TypeError is thrown before the frame goes, and a callee of
  another realm switches realm in its own frame (T8), switching back to the
  replaced frame's caller realm on return.
- **Limits.** The frame count does not grow on a tail call, so
  `maxCallDepth` applies only to non-tail calls (still a RangeError, tested
  for `1 + f()`, calls in `try`, for-of, sloppy code). Each tail call
  decrements the interrupt budget like any function entry, so an endless
  tail recursion is still interrupted (tested). No Swift recursion is added.
  Error stacks list the frames that remain (tested): a tail-recursive
  function shows once.
- **Where it stops short of the spec** (none is tested by test262, and none
  changes a result, only frame growth): a tail call from a plain function
  invoked with `new`, through a proxy's apply trap, or through another
  realm's Function.prototype.call/apply pushes a frame. A direct eval call
  now takes at most 16,383 arguments (was 32,767), since bit 14 of the
  count is the tail flag.

Validation: `./build.sh` (freestanding Embedded) passed. Full run: js
**4,868 checks, zero failures**; GC stress **578 tests, zero differences**
(seven T10 tests joined the stress list). Ordinary host sample: js 4,864
checks (test262 **3,058 pass / 0 fail / 49 skip**), js-dom 100, js-web 67 and
browser 124, all passing. New `jstailcall_tests.swift`: 47 strict scripts
(every tail position, the non-tail cases that must still overflow, `this`,
`arguments`, rest, `new.target`, getter/setter modes, class methods and
constructors, natives, proxies, bound/call/apply, error stacks) run under
JSLimits.small (500 frames, so each 100,000-deep recursion would overflow
without TCO) plain and under gcEveryAllocation, and are 9J gc-stress fuzz
seeds; plus disassembly checks of the marking and demotion, an interrupted
endless tail recursion, and cross-realm tail calls (callee in its realm,
caller's realm back after, mutual recursion across realms, a cross-realm
callee's error).

Benchmarks, e3e7c18 and the final T10 binary built at the same path, back
to back, best of five, two rounds each: Richards 116–117 vs 114–115 ms,
DeltaBlue 240 vs 245–247 ms, JSON 58 vs 59 ms, regex 88–94 vs 87–88 ms,
strings 61–63 vs 60–62 ms. Every result is within 3%. (The benchmarks are
sloppy code, so they run no tail ops; the cost is code layout. Building the
same e3e7c18 sources at a different directory moved DeltaBlue by 17% (200
vs 236 ms) and Richards by 5%, so binaries must be built at the same path to
compare.)

**Goal:** `tail-call-optimization` (35 tests).

- In strict code, a call in tail position (`return f(x)`, the last operand
  of `&&`/`||`/`??`/comma/conditional in a return, arrow concise bodies)
  replaces the current VM frame instead of pushing one. The tests make
  100 000 nested tail calls, far past the call depth cap.
- The VM doesn't recurse in Swift for JS calls, so this is a new `TAILCALL`
  opcode plus compiler tail-position marking. The work is in the details:
  `finally` blocks, `try`, generators and async functions (no TCO
  inside), native callees, construct vs call, and `arguments`/`caller`
  semantics.
- The JS call-depth limit still applies to non-tail calls. Error stacks
  (T4) show the frames that remain, as JSC does.
- Only JSC ships this. It's in the spec, so it's in the target.

## Phase T11: Temporal

**Status: complete (2026-11-27).** The Temporal tag left the skip list.
`built-ins/Temporal` is 4,616 / 0 / 0 and the 8
`Date/prototype/toTemporalInstant` tests pass: the Temporal feature is
4,624 / 0 / 0. Full gated run: **47,957 pass / 0 fail / 957 skip** (from
43,333 / 0 / 5,581: +4,624 passes, 4,624 fewer skips, no directory
regressed). intl402 (tracked): **823 / 2,571 / 0** (from 691 / 2,703);
`intl402/Temporal` is 125 / 1,915 (non-ISO calendars and IANA zones are
T12's), and 7 more `intl402/DateTimeFormat` tests pass. Floors raised, skip
ceilings of TOTAL, built-ins/Date and built-ins/Temporal lowered.

- **Files.** Everything is in new `lib/js/jstemporal_*.swift` files (about
  4,500 lines): `math` (a 128-bit integer with shift-subtract division, so
  no compiler-rt helpers; correctly rounded rational-to-double for totals;
  the ISO calendar; units, rounding modes, duration records), `parse` (the
  RFC 9557 / ISO 8601 grammar as one function per production, duration
  strings, offsets, time zone identifiers), `tz`, `core` (object layout,
  branding, option bags, property bags), `round` (differences, nudging,
  bubbling, totals), and one file per type group plus `install`. Shared
  edits: one JSObjectKind case (`.temporal`; internalInt is the type), eight
  JSIntrinsic prototype cases, one JSRealm stored property (pinned keys) and
  the installBuiltins line.
- **Exactness.** Epoch nanoseconds and time durations are exact 128-bit
  integers; objects store epoch ns as two exact Numbers (seconds and
  nanoseconds). Duration fields stay float64 as the spec says; conversions
  to and from them are exact or correctly rounded.
- **Spec text.** The algorithms follow the proposal text as of the pin.
  Two places in the draft cannot be followed literally and use the
  reference behaviour: ISODateSurpasses' "If months = 0, return false"
  (it would never end CalendarDateUntil's week and day loops), and
  ComputeNudgeWindow's "If r1 = 0" start shortcut (the start is the origin
  only when the whole start duration is zero; otherwise exact multiples of
  a larger unit round wrongly, which test262 checks).
- **Time zones** are one interface (JSTZone: offset for an instant,
  possible instants for a wall time, transitions). UTC and its links,
  Etc/GMT±N, offset zones, and the 9E common-zones table (modern DST rules
  for every year) are available. Full tzdata plugs in there in T12.
- **Calendars:** iso8601 only; any other calendar id is a RangeError.
  toLocaleString returns the ISO string (no DateTimeFormat for Temporal
  objects yet).
- **Tests.** `jsTemporalTests` checks a set of scripts plain and under
  gcEveryAllocation; they are also 9J gc-stress fuzz seeds. Ten Temporal
  tests joined the test262 GC stress sample (556 tests, 0 differ).
- **Engine size (Decision 3).** Temporal adds about 10% to lib/js. It
  depends only on the realm API, BigInt helpers and the jsintl_date zone
  table, so a `lib/js-intl` split is mechanical, but it was not done here;
  it is worth doing together with T12's CLDR/tzdata tables.

**Goal:** `test/built-ins/Temporal` (4 624 tests) and the `Temporal`
feature tag elsewhere (Date, `toTemporalInstant`). The largest single
phase.

- **Types:** `Instant`, `ZonedDateTime`, `PlainDateTime`, `PlainDate`,
  `PlainTime`, `PlainYearMonth`, `PlainMonthDay`, `Duration`, and
  `Temporal.Now`. Each has `from`, `compare`, `with`, `add`/`subtract`,
  `until`/`since`, `round`, `equals`, `toString` and `toJSON`, with the
  spec's option bags read in alphabetical order (test262 checks the
  observable order with Proxies).
- **Arithmetic:** epoch nanoseconds as exact integers (reuse lib/js BigInt
  internally, or a 128-bit fixed type), the duration normalization and
  rounding algorithms, and balancing exactly as in the spec. Write these
  straight from the spec text, step by step; test262 tests every branch.
- **Parsing:** the ISO 8601 / RFC 9557 grammar (annotations,
  `[u-ca=...]`, `[!...]` critical flags, offsets with sub-minute precision).
- **Time zones:** `UTC` and fixed offsets (`+05:30`) are all the gated tests
  need: at the pinned commit only 2 files in `built-ins/Temporal` name an
  IANA zone. Build the time zone layer behind one interface
  (offset-for-instant, possible-instants-for-local) with the 9E "common
  zones" table behind it for now. T12 plugs full tzdata in.
- **Calendars:** `iso8601` only. No gated test uses another calendar.

## Phase T12: host hooks, decorators, and Intl for the web

**Status: gated items complete (2026-11-27); Intl parts 1, 2a and 2b
complete (2026-11-27; intl402 1,850 / 3,394, the rest is non-ISO calendars
and locales outside the set; see "Intl part 2" below).** `IsHTMLDDA`,
`decorators` and the `$262.IsHTMLDDA` source skip left the skip list:
IsHTMLDDA is **35 / 0 / 0** and decorators **24 / 0 / 0**. Full gated run:
**48,304 pass / 0 fail / 610 skip** (from 48,245 / 0 / 669: +59 passes, 59
fewer skips, no directory regressed). Every remaining skip is T9's
(Atomics 283, SharedArrayBuffer 221, Atomics.waitAsync 101, Atomics.pause
5). intl402 is unchanged (823 / 2,571 / 0). The parse runner's last skip
tag (`decorators`) went too: language parse is **24,677 / 0 / 0** (floor
raised from 24,653). Floors raised and skip ceilings lowered for TOTAL,
language/expressions, language/statements, annexB/language/expressions,
annexB/language/statements and four annexB/built-ins directories. The
Intl part of this phase (CLDR locales, tzdata, the missing constructors)
has not been started.

**Intl part 1 (the foundation) complete (2026-11-27).** intl402: **1,089 pass
/ 2,305 fail / 0 skip** (from 823 / 2,571: +266, no test that passed before
fails). `intl402/Locale` 189 / 1 (was 58 / 132), `intl402/Intl` 62 / 4 (was
38 / 28), `intl402/Temporal` 207 (was 125; the rest is non-ISO calendars),
DateTimeFormat 156 (143), and every top-level language-tag file passes. The
gated run stays **48,914 / 0 / 0**. The Intl skip tags left
jstest262_skip.swift; no gated test carries them at the pin, so they only
un-skipped test/staging (ungated).

- **Pins:** CLDR **49.0.0** (cldr-json full release zip) and IANA tzdata
  **2026f**, beside the test262 pin (fetch_test262.sh points at them).
  `lib/js/tools/fetch_intl_data.sh` downloads both into
  `~/.cache/wiffer/intl` (outside the repo; `WIFFER_INTL_SRC` overrides),
  checks their SHA-256 and runs `gen_js_intl_data.py`, which reads the
  archives in place, checks both versions and writes
  **`rootfs/share/intl.dat`** (committed; regenerating it is
  byte-identical). tzdata is built the way ECMA-402 recommends
  (`PACKRATDATA=backzone PACKRATLIST=zone.tab`; the ziguard.awk step is
  redone in Python so no archive script runs) and compiled with the
  system `zic -b slim`; the file records the zic version.
- **Loading** (jsintl_data.swift). `JSRuntime.intlDataLoader` supplies the
  bytes, read once on first use and shared by the runtime's realms;
  the file is read in place with every read bounds-checked (a truncated or
  scrambled file is rejected or yields missing data, never a trap).
  /bin/js and the browser (JSDOMHost.intlData, set by user/browse) read
  `/share/intl.dat`; hosttest and the test262 runner read
  `rootfs/share/intl.dat` from the repo root (the same file). Without a
  loader the engine still works: structural canonicalization only, English
  only, and the only named zones are UTC (and its Etc links) and
  Etc/GMT±N. en-US formatting stays built in.
- **Time zones** (jstemporal_tz.swift, behind T11's JSTZone interface):
  all 597 Zone and Link names (438 primaries), ASCII-case-insensitive with
  the given identifier kept (`canonical-tz`), Links resolved for equality
  and `supportedValuesOf`, `Etc/UTC`/`Etc/GMT`/`GMT` → `UTC`. Rules are
  the TZif transitions plus the POSIX footer for later instants, so
  transitions, LMT offsets and far-future DST work. The 9E common-zones
  table is gone: Date (`JSRealm.setLocalTimeZone(_:)` makes an IANA zone
  the local zone of Date, DateTimeFormat's default and Temporal.Now),
  DateTimeFormat (zone names from CLDR metazones and en names, else
  GMT±h) and Temporal all use it. One reference-behaviour choice: for an
  IANA zone, GetPossibleEpochNanoseconds lets the wall-clock date be one
  day past CheckISODaysRange (LMT at the instant limits, test
  `ZonedDateTime/prototype/since/argument-at-limits`); the instant check
  still applies.
- **Locales** (jsintl_locale.swift): IsStructurallyValidLanguageTag (u, t,
  other and private-use extensions, duplicate variants/singletons),
  CanonicalizeUnicodeLocaleId with CLDR aliases (language rules with
  region/variants, complex region aliases via likely subtags, scripts,
  variants, -u-/-t- value aliases, subdivisions, `true` dropped),
  Add/Remove Likely Subtags, LookupMatcher/BestFit (= Lookup),
  LookupSupportedLocales and ResolveLocale with relevant extension keys:
  DateTimeFormat (ca, hc, nu), NumberFormat and RelativeTimeFormat (nu),
  Collator (co, kf, kn). **Intl.Locale** (jsintl_localeinfo.swift) is
  full: every option and getter, maximize/minimize, and the Locale Info
  methods (getCalendars, getCollations, getHourCycles,
  getNumberingSystems, getTextInfo, getTimeZones, getWeekInfo, with the rg
  > region > sd > likely > 001 region preference). `Intl.supportedValuesOf`
  lists what the services accept (each service's list is its hook).
- **Hooks for later parts.** `intlResolveLocale(_:_:available:)` takes the
  service's available-locale predicate (English-only now,
  `jsIntlEnglishAvailable`); each formatter moves to the data file's
  locales when its data lands, reading values with
  `JSIntlData.localeValue(locale, path)` (CLDR paths such as
  `numbers/symbols-numberSystem-latn/decimal`, inherited through parent
  locales). `jsIntlDateCalendars`, `jsIntlNumberingSystems` and
  `jsIntlCollatorCollations` are the supported-value lists. The data file
  already holds numbers, currencies, Gregorian calendar, date fields
  (relative time), list patterns, units, plurals, time zone names and
  display names for the locale set.
- **Shared edits** (for the T13 merge): one line in
  jstest262_run.swift's runner init (the loader) and eight intl402 entries
  appended to its t12Stress list; intl402 rows of test262-floor.txt only;
  the skip-tag line of jstest262_skip.swift; `JSRuntime.intlDataLoader`;
  `JSDateZone.named`; `intlDefineClass(supportedLocalesOf:)` (Intl.Locale
  has none).

Validation: `./build.sh` (freestanding Embedded) passed. `./run.sh
--test262`: gated 48,914 / 0 / 0, intl402 1,089 / 2,305 / 0, GC stress
**623 tests, 0 differ** (eight intl402 tests joined the sample). Ordinary
hosttest: js **5,035 checks** (sample 3,107 / 0 / 0, intl402 sample 99),
js-dom 100, js-web 67, browser 124, all passing. New
`jsintl_t12_tests.swift`: 20 scripts (canonicalization, invalid tags,
Intl.Locale and locale info, negotiation and -u- keys, zone names, links,
transitions and the POSIX footer, Temporal with IANA zones) plain and
under gcEveryAllocation, and 9J gc-stress fuzz seeds (the fuzz runtime
has the data file); a named Date local zone; corrupt/truncated data
files; and the no-data fallbacks. Floors raised for 14 intl402 rows, none
lowered. Binary size: /bin/js 2,481,736 → 2,572,216 bytes (+90 KB,
+3.6%), /bin/browse 6,668,224 → 6,755,272 (+87 KB, +1.3%); rootfs.tar
16.6 → 18.7 MB (the data file). Benchmarks, baseline (559c069) and this
binary back to back, best of five, two rounds: Richards 99–100 vs 99–100
ms, DeltaBlue 189–194 vs 190–192, JSON 58 vs 59, regex 88–92 vs 86–89,
strings 56 vs 58 (best of seven, three rounds; +3.5%, code layout: the
benchmarks use no Intl).

**Intl part 2 complete (2026-11-27): parts 2a (dates) and 2b (numbers,
text, collation), merged.** The two parts were developed in parallel from
488915d and merged; this is the account of Intl after parts 1, 2a and 2b.
intl402: **1,850 pass / 1,544 fail / 0 skip** (part 1 left 1,089 / 2,305;
2a alone reached 1,469, 2b alone 1,473; no test that passed before fails).
By directory, part 1 → now (of total): DateTimeFormat 156 → **231** (246),
Temporal 207 → **513** (2,040), NumberFormat 164 → **251** (251),
DurationFormat 0 → **109** (110), Segmenter 2 → **79** (79), DisplayNames
4 → **57** (57), PluralRules 41 → **53** (53), ListFormat 70 → **81**
(81), RelativeTimeFormat 71 → **80** (80), Collator 61 → **65** (65),
String 11 → **19** (19), Intl 62 → **65** (66), FallbackSymbol 0 → 2 (2),
Array 0 → 2 (2), TypedArray 0 → 1 (1), BigInt 10 → 11 (11), Locale 189 →
190 (190); Date 12 and Number 7 complete, as are the top-level files. The
gated run stays **48,914 / 0 / 0**.

- **Locales.** Every service resolves against the data file's locale set
  (`intlAvailable`, jsintl_support.swift: a tag is available when it maps
  to a CLDR locale of the set; zh-TW → zh-Hant through likely subtags), and
  every `supportedLocalesOf` uses it. **Decision: the set is 22 locales**,
  en, en-GB, **en-IN** (added by 2b for Indian grouping and dates), de, fr,
  es, it, pt, pt-PT, nl, sv, pl, ru, uk, tr, ar, he, hi, ja, ko, zh,
  zh-Hant. DateTimeFormat picks its data locale through subtags, likely
  subtags and the LPXT map of CLDR parent locales outside the set (en-AU →
  en-001, pt-AO → pt-PT; en-IN is now in the set, so it is its own).
  Without a data file only English is available and the built-in en-US
  formatting is used.
- **DateTimeFormat** (part 2a; `jsintl_dtf.swift`, the JS side, and
  `jsintl_dtf_data.swift`, patterns in plain Swift). Patterns are chosen as
  ICU's DateTimePatternGenerator does: the options become a skeleton, the
  closest `availableFormats` key wins (fewest extra, then missing fields,
  then kind and width), widths are adjusted to the request, date+time
  requests no key covers are split and glued with `dateTimeFormats-atTime`
  by month/weekday width, and missing fields are appended with
  `appendItems` (fractional seconds join the seconds with the decimal
  sign, as ICU does). dateStyle/timeStyle; era; flexible day periods (`B`,
  CLDR day period rules in DPRU; midnight never used, noon only at
  12:00:00); `fractionalSecondDigits`; hour cycles from CLDR timeData;
  localized zone names (zone, metazone, country for one-zone countries,
  localized GMT formats); numbering systems and the locale default (ar-EG
  → arab); `formatRange(ToParts)` from `intervalFormats` with
  startRange/endRange/shared sources; `resolvedOptions` from the chosen
  pattern. **Spaces** (decision): CLDR's U+202F before AM/PM is written as
  an ASCII space (as Safari does; pages split times on " "); U+2009 in
  range separators stays.
- **Temporal formatting** (2a, the proposal's ECMA-402 integration): the
  seven format records (GetDateTimeFormat, AdjustDateTimeStyleFormat per
  proposal-temporal#3062), HandleDateTimeValue without TimeClip, and
  `toLocaleString` of Instant, PlainDate/Time/DateTime/YearMonth/MonthDay
  and ZonedDateTime; Date's toLocale*String share the code.
  `Temporal.Duration.prototype.toLocaleString` constructs
  %Intl.DurationFormat% and formats with it (the ISO string without Intl).
  **The gregory calendar in Temporal** (decision: PlainYearMonth and
  PlainMonthDay format only in the DateTimeFormat's calendar, so gregory
  is needed): ISO arithmetic, eras ce/bce (ad/bc), `era`/`eraYear`, the
  TypeError-before-RangeError resolution order.
- **NumberFormat** (2b, jsintl_number.swift): exact decimal arithmetic on
  the shortest digits of a Number or the exact digits of a BigInt or
  numeric string; all rounding modes, roundingIncrement, roundingPriority,
  trailingZeroDisplay, minimumGroupingDigits and CLDR grouping (en-IN, hi);
  CLDR patterns, accounting, currency spacing and alphaNextToNumber;
  compact, scientific/engineering, unit style (sanctioned and compound
  units); formatRange(ToParts) with ICU's collapse rules and
  FormatApproximately. The decoded locale data is cached per data file
  (`JSIntlData.cache2b`, bounded): `format` is about 7 µs.
- **Numbering systems, shared.** One list, `jsIntlNumberingSystems` (the 78
  simple-digit systems of ECMA-402 Table 14), is what
  `supportedValuesOf('numberingSystem')` returns and what NumberFormat,
  DateTimeFormat, RelativeTimeFormat and DurationFormat accept; one digit
  table (`jsIntlDigits`, NUMS). Symbols come from the system, else latn's;
  root's own symbols for arab and arabext (from CLDR's
  common/main/root.xml, which cldr-json leaves out of `und`) are in the
  data file, so en-u-nu-arab writes ٫ as ICU does.
- **PluralRules** (jsintl_plural.swift): CLDR rules for every CLDR
  language, notation, selectRange with plural ranges. **ListFormat**
  (jsintl_list.swift) and **RelativeTimeFormat** (jsintl_reltime.swift)
  on CLDR data. **DisplayNames** (jsintl_displaynames.swift),
  **DurationFormat** (jsintl_duration.swift), String toLocale{Lower,
  Upper}Case with tr/az/lt casing (jsintl_case.swift), Array and
  TypedArray toLocaleString passing locales and options.
- **Segmenter** (jsintl_segmenter.swift): UAX #29 grapheme / word /
  sentence of Unicode 17.0, tables from `gen_js_segment_tables.py` in
  `jssegmenttables.swift` (65 classes, 4,881 runs, 24 KB); all 3,222 UCD
  break tests pass; linear, iteration polls the interrupt budget. No
  dictionary word breaking for CJK/Thai.
- **Collator** (jsintl_collator.swift): the UCA with the DUCET of Unicode
  17.0 as root and CLDR 49's tailorings compiled by the generator; the
  DUCET 17 CollationTest orderings hold. sensitivity, ignorePunctuation,
  numeric, caseFirst, usage "search", -u-co- (de phonebk/eor, es trad, sv
  trad, ...). Not compiled: zh pinyin/stroke, ja JIS kanji order, ko hanja
  order (about 580 KB; Han keeps root order), root's search rules, the
  quaternary level.
- **Shared machinery.** Every Intl constructor and prototype is an
  intrinsic (one set of cases in JSIntrinsic, jsIntlClassIntrinsics), so
  GetPrototypeFromConstructor takes the newTarget's realm. One
  %Intl%.[[FallbackSymbol]] per realm, made on first use
  (`intlFallbackSymbol()`), used by the legacy constructor protocol of
  NumberFormat and DateTimeFormat (ChainNumberFormat/ChainDateTimeFormat,
  Unwrap*). One `JSIntlPart.source` for range parts. `supportedValuesOf`
  agrees with the services: calendars gregory and iso8601 (what
  DateTimeFormat and Temporal accept), collations from the compiled
  tailorings (emoji, eor, phonebk, trad, ...), the shared numbering-system
  list.
- **Data file** (`rootfs/share/intl.dat`; format version unchanged, 1;
  readers find sections by tag): part 1 1,938,221 bytes → **2,323,085**
  (2a: DPRU day period rules 1.9 KB, LPXT 1.9 KB; 2b: CURD, PLRL,
  collation COL* 330 KB, plural ranges, compound units, en-IN; the merge:
  root's arab/arabext symbols, +0.8 KB). `lib/js/tools/fetch_intl_data.sh`
  pins CLDR 49.0.0 JSON, tzdata 2026f, the Unicode 17.0.0 UCD/UCA files and
  cldr-common-49.zip by SHA-256 and runs both generators
  (`gen_js_intl_data.py ... --uca --ucd --cldr-common`; without the three
  collation inputs there are no COL sections and no root numbering-system
  symbols). Regenerating is byte-identical. The generator keeps each part's
  functions separate: `build_date_extras` (2a), `part2b_locale_paths`,
  `part2b_sections`, `build_collation` and the UCA classes (2b).

**Left in intl402** (1,544): Temporal 1,527 (1,521 non-ISO calendars, 3
`calendar-mismatch` tests needing a third calendar, 1 hebrew PlainMonthDay
reference date, 2 time zone data cases from part 1: `links.js` CST6CDT
under the backzone build and `round/same-date-starts-twice.js`
Antarctica/Casey); DateTimeFormat 15 (non-Gregorian calendars: chinese/dangi
related years, buddhist/islamic resolution and eras); Intl 1
(`calendars-required-by-intl-era-monthcode`: the list of non-ISO
calendars); DurationFormat 1 (`sr`, not in the locale set). Out of scope
by decision: non-ISO calendars, locales beyond the set, zh/ja/ko Han
collation orders, dictionary word segmentation. `lib/js-intl` (Decision 3)
was not split out.

Validation of the merge: `./run.sh --test262`: gated 48,914 / 0 / 0,
intl402 1,850 / 1,544 / 0, GC stress 648 tests, 0 differ. `./run.sh
--hosttest js js-dom js-web browser`: js 5,018 checks (sample 3,107 / 0 /
0, intl402 sample 145), js-dom 100, js-web 67, browser 124, all passing.
Tests: `jsintl_dtf_tests.swift` (2a) and `jsintl_t12b_tests.swift` (2b),
plain, under gcEveryAllocation and as 9J fuzz seeds, plus two merge cases
(numbering-system digits and symbols through the shared list, en-IN,
supportedValuesOf against the services, Duration toLocaleString).
Floors: the higher of the two parts per row, then DateTimeFormat 231 and
Temporal 513. `./build.sh` (freestanding Embedded) passed. `./run.sh --test262-qemu`: 3,099 pass / 0 fail / 0 skip, 8
host-only, of the 3,107-test sample (234 s).
Binary size: /bin/js 2,636,232 (488915d) → 2,743,680 (2a) / 2,845,592 (2b)
→ **2,935,248** merged (+299 KB, +11.3%; 24 KB of it the segmentation
tables); /bin/browse 6,755,272 → 6,854,640 / 6,960,744 → **7,046,904**
(+292 KB, +4.3%); rootfs.tar 19.7 MB. Benchmarks (`WIFFER_JS_BENCH_REPEAT=5`, best of five):
Richards 99 ms, DeltaBlue 188, JSON 58, regex 88, strings 59, in line with
2a's (98 / 191 / 57 / 89 / 59) and 2b's (100 / 193 / 57 / 88 / 60); the
benchmarks use no Intl.

- **IsHTMLDDA** (jshtmldda.swift). The slot is one Bool in the object
  cell, in the padding after `kind`, so no cell grows. Three operations read
  it: typeof (in the object branch, beside the callable check), ToBoolean
  (only after every primitive test has failed, so primitives pay nothing)
  and loose equality (only when one side is null/undefined and the other
  is not). Everything else sees an ordinary object, as the spec says: `??`,
  `?.`, `??=`, default parameters and destructuring defaults compare with
  undefined exactly, GetMethod returns it (so @@match, @@iterator and
  iterator `return` call it), switch and SameValue see an object.
  `JSRealm.newHTMLDDA(proto:call:)` makes one (a callable object whose call
  returns null by default, prototype %Object.prototype% by default);
  `JSHeap.setHTMLDDA` gives the slot to any object. `$262.IsHTMLDDA` is one.
  lib/browser/js-dom has no `document.all` yet; when it is added, it is an
  HTMLAllCollection whose prototype is passed to newHTMLDDA with a `call`
  doing namedItem/item. Its indexed and named properties need the
  collection's exotic get, which is a separate change (setHTMLDDA works on
  a host exotic object too, but the object must be callable).
- **Decorators, parsing** (jsparser_decorators.swift). `@` is a token.
  The grammar is the proposal's: `@x.y.#z`, `@x.y(args)`, `@(expr)`.
  Class decorators may come before `class` in declarations and
  expressions, before or after `export` (not both), and after
  `export default`; they are stored as `.decorator` nodes at the front of
  the class's member list. A member's decorators are its property node's
  c/d list. Static blocks and constructors take none, and `@` cannot start
  an ExpressionStatement. `accessor` is contextual: `accessor x`,
  `static accessor #y = 1`, computed keys; `accessor\nx` is two fields and
  `accessor()` a method. A private auto-accessor's name clashes with any
  other use of it.
- **Decorators, semantics** (jscompiler_decorators.swift,
  jsdecorators.swift). A class with a decorator or an `accessor` member
  compiles through one new op, `decorate aux, sub`, with ten steps; other
  classes compile exactly as before. A per-evaluation decoration record
  lives in a hidden class-scope binding so the field initializers can
  reach it. The order follows the proposal and its reference
  implementations: class decorators are evaluated in the outer scope
  first, element decorators with their elements in document order (before
  the key); after all elements are defined the decorators are called,
  static methods/accessors first, then instance ones, then static and
  instance fields, each element's decorators last-first, with
  `{kind, name, access {get, set, has}, static, private, addInitializer,
  metadata}`. Methods, getters and setters (public and private) are
  replaced, field decorators return initializers, accessor decorators
  `{get, set, init}`. Class decorators come next; the inner class binding
  is the decorated class, static method initializers and static fields
  and blocks run with `this` = the undecorated class, then the class's
  addInitializer callbacks. Instance method initializers run when an
  instance is initialized, after private methods and before fields; a
  field's or accessor's own callbacks run right after it is defined.
  addInitializer after its decorator returned is a TypeError, as are
  wrong return types. Auto-accessors get a fresh private storage name and
  native getter/setter closures (named `get x`/`set x`, non-enumerable,
  configurable); private ones fill the private name's accessor record.
- **Symbol.metadata** is a well-known symbol. A class with at least one
  decorator gets `F[Symbol.metadata]` (non-writable, non-enumerable,
  configurable), an object inheriting from the superclass's metadata (or
  null), shared by all its decorators' `context.metadata`. **Decision:**
  classes with no decorator get no metadata property, so ordinary classes
  keep their own keys (test262 checks those); the proposal text defines it
  on every class, but no pinned test needs that and TypeScript and Babel
  also only add it to decorated classes.
- **Not tested by the pinned commit** (only syntax and auto-accessor
  basics are: 20 of the 24 files are `decorator/syntax/valid`): the
  call order, the context shape and the metadata. They are checked by the
  new jsT12Cases instead; any change when the proposal moves is local to
  jsdecorators.swift.
- **Shared edits** for the merge with T9: JSObjectCell.isHTMLDDA,
  JSOp.decorate (last case), JSNodeKind.decorator and
  JSPropertyKind.accessor (last cases), JSTok.at (last case), the JSWord
  `accessor` (id 63, last), JSPseudoName.decorations, JSWellKnownSymbols
  .metadata, JSESState.decoratorFnBase and the jsInstallDecorators line;
  the rest is in emitClass/compileFieldInit hooks (guarded by
  `decorated`), walkClass, parseClass/parseClassMember and the new files.

Validation: `./build.sh` (freestanding Embedded) passed. Full run: js
**4,931 checks, zero failures**; GC stress **591 tests, zero differences**
(eight T12 tests joined the stress list). Ordinary host sample: js 4,929
checks (test262 **3,067 pass / 0 fail / 40 skip**), js-dom 100, js-web 67 and
browser 124, all passing. New `jsdecorators_tests.swift`: 17 scripts
(IsHTMLDDA in every operation that special-cases it and the ones that must
not, decorators of every kind, order, initializers, metadata inheritance,
access objects, error cases, plain auto-accessors) run plain and under
gcEveryAllocation and are 9J gc-stress fuzz seeds (the fuzz realm has a
`dda` global), plus a host-call IsHTMLDDA. Parser samples: 4 valid, 14
invalid, 2 valid and 4 invalid module samples (parser fuzz seeds). GC
stress found one missing root (closures in the context object), fixed
before the runs above. Eight `cpn-class-*-computed-property-name-from-*`
tests differ under WIFFER_TEST262_GC=1 on a9ce47c as well (computed
numeric method keys); they are not in the stress sample and are not a
T12 regression.

Benchmarks, a9ce47c and the final T12 binary built at the same path, back
to back, best of five, two rounds each: Richards 111–112 vs 113–114 ms,
DeltaBlue 234–239 vs 241–242 ms, JSON 57 vs 57 ms, regex 89–90 vs 89–91 ms,
strings 59 vs 60 ms. Every result is within 3%. (The benchmarks use no
decorators; the hot-path cost is the IsHTMLDDA byte in ToBoolean/typeof for
objects, and code layout.)

**Gated goal:** `IsHTMLDDA` (35) and `decorators` (24), the last gated
skips. **Tracked goal:** Intl good enough for real sites, measured by
intl402 floors (3 394 files: about 2 040 Temporal, about 1 350 other). The
target is that intl402 outside non-ISO calendars and locales beyond the
chosen set passes. All of intl402 at 100% is not a goal of this plan.

Do the two gated items first, then Intl:

- **`IsHTMLDDA`:** an object kind with the [[IsHTMLDDA]] slot (`typeof` is
  `"undefined"`, ToBoolean false, `== null` true, callable, returns null).
  `$262.IsHTMLDDA` makes one. The browser's `document.all` can use the
  same kind.
- **decorators:** class and member decorators, `accessor` fields,
  `addInitializer` and metadata (`Symbol.metadata`). Check what the pinned
  commit tests (24 files in `test/`, more in staging) before sizing.

Intl, in order of how much the web uses it:

- **CLDR data for about 20 locales.** Replace the en-US-only data with
  data generated from CLDR (pin a version) for a fixed set: en, en-GB, de,
  fr, es, it, pt, pt-BR, nl, sv, pl, ru, uk, tr, ar, he, hi, ja, ko, zh-Hans,
  zh-Hant (adjust to the target sites). en-US stays built in; the rest is
  one generated file on the rootfs, loaded on demand, so the binary
  doesn't grow per locale. Unsupported locales fall back through
  negotiation, as the spec allows. Locale
  negotiation (`BestFit` can equal `Lookup`), Unicode extension keys
  (`-u-nu-`, `-u-ca-`, `-u-co-`, `-u-hc-`, `-u-kn-`...), and canonicalization
  (`Intl.getCanonicalLocales`, aliases from CLDR's supplemental data).
- **Constructors sites use, to full spec, first:** NumberFormat,
  DateTimeFormat, PluralRules, RelativeTimeFormat, ListFormat, Collator,
  `Intl.Locale` (full, not the 9E stub) and `Intl.Segmenter`. The rest
  after.
- **Missing constructors:** `Intl.Locale`,
  `Intl.Segmenter` (UAX #29 grapheme/word/sentence, with tables generated
  from the Unicode data already used for RegExp), `Intl.DisplayNames`,
  `Intl.DurationFormat`, `Intl.supportedValuesOf` (`Intl-enumeration`).
- **Existing constructors to full spec:** NumberFormat (every numbering
  system, `roundingIncrement`/`roundingPriority`/`trailingZeroDisplay`,
  formatRange approximately), DateTimeFormat (era, dayPeriod,
  `fractionalSecondDigits`, non-Gregorian calendars, Temporal objects),
  Collator (CLDR root collation via the DUCET plus tailorings for the
  chosen locales, `-u-co-`), PluralRules (`selectRange`, ordinals for
  the chosen locales), RelativeTimeFormat, ListFormat.
- **Time zones:** full IANA tzdata, compiled by a script in `lib/js/tools`
  into compact transition tables (in the same rootfs data file), with
  `canonical-tz` (link resolution, case-insensitive IDs). It goes behind
  T11's time zone interface and replaces the 9E "common zones" table for
  Date, Intl.DateTimeFormat and Temporal alike. Pin the tzdata version next
  to the test262 commit. This one is worth it beyond the tests: real sites
  show dates in the user's zone.
- **`intl-normative-optional`:** implement the optional behaviors where
  they're cheap.
- **Out of scope for now:** non-ISO calendars (`chinese`, `hebrew`,
  `islamic-*`, `japanese` and the rest, most of intl402/Temporal) and
  locales outside the set. Their intl402 tests stay failing and are
  listed by reason in the results, not skipped.

**Done when:** the gated skip list is empty except `regExpUtils.js`-style
speed overrides, which are timeouts, not skips. intl402 reaches its target
above and its floors are recorded.

## Phase T13: 100%, and staying there

**Status: complete (2026-11-27).** The gate is strict now. Full run:
**48,914 pass / 0 fail / 0 skip**, and every gated row of
`test262-floor.txt` is that directory's total. Any gated failure or skip, or
a gated pass count that differs from its row, fails the run. intl402 keeps
ordinary floors: **823 / 2,571 / 0**, unchanged. The hosttest 1/16 sample
is **3,107 / 0 / 0** and checked the same way. In QEMU, `/bin/js test262`
runs that sample (3,107 tests) from a tarball on /disk: **3,099 pass / 0
fail / 0 skip, 8 host-only**, in 231 s under TCG. A whole-suite QEMU run
(`--stride 1`, a 108 MiB tarball) gave **48,805 / 0 / 0, 109 host-only**, in
72 minutes, 35 of them the RegExp property-escape sweeps. Staging, reported only:
**1,410 pass / 62 fail / 15 skip** of 1,487 files. No engine code changed
in this phase.

- **Strict floors** (jstest262_run.swift, the block marked "T13 strict
  floors"). Gated rows keep the four-column format. `<full>` and `<sample>`
  are now totals, and the ceiling column is unused. The run checks 0 failed
  and 0 skipped for the gate as a whole and for every gated directory, in
  any run without a FILTER. In the full run and the default stride-16
  sample, it also checks pass == total for each row and that every gated
  directory has a row. So a pin bump that adds, removes or moves tests
  fails until the floor file is updated. The first strict run found two
  rows one below their totals (`language/expressions` 11,155 and
  `language/statements` 9,398, left a little low when T12 still had a
  skip). They are 11,156 and 9,399 now. intl402 rows work as before: pass
  >= floor, skips <= ceiling. The header of the floor file says which rule
  applies to which rows.
- **One runner core.** The per-test runner moved out of jstest262_run.swift
  into `lib/js/tests/jstest262_core.swift`: JSTest262Runner (variants,
  harness concatenation, negative tests, module loading, async draining,
  the `$262` object), the frontmatter parser and module resolution. It
  uses no host.h and no libc. Files, the two budget clocks, sleep and the
  Date clock come from a `JSTest262Host` of closures. The host adds its own
  `$262.agent` parts through `installAgent` and `endVariant`. hosttest's
  host (`jsTest262HostRunner()`) adds the T9 agent threads as before.
  `/bin/js` compiles the same core, plus jstest262_skip.swift, through a
  new `user/<prog>/SRCS` list in build.sh. So the OS run tests exactly
  what the host run tests, not a copy.
- **`/bin/js test262 <tarball> [--budget ms] [--stride n] [--filter s]
  [--quiet]`** (user/js/test262.swift). It reads a ustar/pax archive
  (`harness/...` and `test/...`) into memory, runs every test in byte
  order, and prints a FAIL line per failure, a line per directory and
  `test262: P passed, F failed, S skipped, H host-only, T ms`. The exit
  status is 1 on any failure or skip. The budget is wall time (60 s per
  variant by default, since the OS has no CPU-time clock), and the heap
  cap is the host's 128 MiB. `$262.agent` has sleep, monotonicNow and a
  getReport that returns null (atomicsHelper.js binds it). Tests that call
  `$262.agent.start` are reported as **host-only**, not run and not
  failed: agent threads need user-space threads, which the T9 decision
  leaves to the host. In the sample that is 8 tests (109 in the whole
  suite). The other Atomics tests run in the OS, including `Atomics.wait`
  with [[CanBlock]] on the kernel's sleep and waitAsync timeouts.
- **The QEMU run.** `./run.sh --test262-qemu [--stride N]` builds, then
  `tests/serial_session.py --test262`. `tests/test262_tar.py` writes the
  tarball: all of harness/, every fixture and data file of the gated tree
  (module imports, JSON/text/bytes modules) and every Nth test of each
  results directory, picked exactly as the host picks its sample. The
  default N = 16 gives 3,107 tests, the same ones as `--hosttest js`, in
  7.8 MB. The harness writes the tarball to a fresh FAT32 image (64 MiB, or
  larger for a bigger tarball), boots the full-screen shell with it at
  /disk, and runs `js test262 /disk/t262.tar`. It passes when nothing
  failed or was skipped and passed + host-only equals the sample. The
  transcript goes to `build/test262-qemu.txt`. This covers what hosttest
  can't: the freestanding -Osize build linked as a user program, Embedded
  Swift without `description`, the real user stack (1 MiB region; the
  engine's limits assume 512 KiB), the kernel allocator behind map(), FAT32
  reads, and the kernel's clocks and sleep. The stride-16 run takes about
  5 minutes wall time (4 min of tests), so it is a separate mode and not
  part of `./run.sh --test`. Run it at the end of a phase and with each pin
  bump.
- **Staging** (`./run.sh --test262-staging`, `WIFFER_TEST262_STAGING=only`).
  It runs test/staging alone and writes
  `build/hosttest/test262-staging-{results,failures,features}.txt`. It has
  no floors and no GC stress, and never fails on results. staging/sm's
  results are broken down one level deeper (`staging/sm/Array`, ...). The
  first run (pin 2e58f87): **1,410 pass / 62 fail / 15 skip**. The 15 skips
  are `host-gc-required` (T8). All 62 failures are SpiderMonkey imports in
  staging/sm: 13 in `sm/strict` (strict-mode checks done through
  SpiderMonkey shell helpers), 8 in `sm/regress` and 5 in `sm/extensions`
  (mostly the non-standard `Function.prototype.caller` and `arguments`),
  5 in `sm/Function`, 5 in `sm/class`, 3 each in `sm/Array`, `sm/RegExp`,
  `sm/Set` and `sm/lexical-environment`, 2 each in `sm/Math` (the
  `cosh`/`log2` accuracy checks), `sm/Proxy`, `sm/expressions` and
  `sm/fields`, and 1 each in `sm/Date`, `sm/PrivateName`, `sm/String`,
  `sm/TypedArray`, `sm/object` and `sm/statements`. None was triaged into
  "cheap to fix" in this phase. The list is in the staging failures file.
  The two `Math` accuracy checks and the three `Set` method tests are where
  to start.
- **Bumping the pin** (monthly, one commit; not done in T13):
  1. Pick the new test262 commit (tc39/test262 `main`). Put it in
     `COMMIT` in `lib/js/tools/fetch_test262.sh`, and bump the `SET`
     suffix only if the sparse set changes. Run the script.
  2. `./run.sh --test262`. With strict floors, every gated directory whose
     tests changed fails its `pass == total` check. Every gated failure or
     skip fails too.
  3. For each new failure: fix the engine (or the runner, and say so in
     the commit). If a new `features:` tag is a proposal too big for the
     bump, give it a short phase entry in this document first. Then add
     the tag to `jsTest262RunSkipFeatures` with that phase number in a
     comment and in `jsTest262SkipPhase`. While such a skip exists, the
     gate is not at 100%, and the run says so. A skip is the only way a
     gated test may stay unfixed, and it needs a phase.
  4. Set the gated rows of `test262-floor.txt` to the new totals: full
     column from `build/hosttest/test262-results.txt`, sample column from
     `./run.sh --hosttest js`. Add rows for new directories and delete
     rows for directories that are gone. Raise intl402 floors that rose.
     Lower one only with a reason in the commit. Update
     `jsTest262ParseFloor` (jstest262_tests.swift) and
     `jsReTest262ParseFloor` (jsregexp_tests.swift) from the parse runs.
  5. `./run.sh --test262-qemu` (the sample in the OS) and
     `./run.sh --test262-staging`.
  6. Record the new totals (gated, intl402, staging, QEMU) under this
     phase, with the commit hash and date.
- **Not done here.** The pin was not bumped. The hosttest sample was not
  changed: it is still every 16th test, now checked strictly. Staging
  failures were recorded, not fixed.

Validation: `./run.sh --test262` (**48,914 / 0 / 0**, strict floors; intl402
823 / 2,571 / 0; GC stress 610 tests, 0 differ). `./run.sh --hosttest js
js-dom js-web browser`: js 4,875 checks (test262 sample 3,107 / 0 / 0, GC
stress 501 tests, 0 differ), js-dom 100, js-web 67, browser 124, all
passing. `./build.sh` (freestanding Embedded; every user program rebuilt
because build.sh changed). `./run.sh --test262-qemu`: 3,099 / 0 / 0, 8
host-only, then the shell still answers. Whole suite in QEMU (`--stride 1`):
48,805 / 0 / 0, 109 host-only. `./run.sh --test262-staging` as
above. Benchmarks (`WIFFER_JS_BENCH=1 ./run.sh --hosttest js`): Richards
99 ms, DeltaBlue 194 ms, JSON 59 ms, regex 93 ms, strings 57 ms. They are
in line with T9's and T12's numbers, which is expected since no engine file
changed. /bin/js grew from 2.48 MB to 2.55 MB with the runner core.

**Goal:**

- **The bar:** `./run.sh --test262` reports 48 914 passed, 0 failed, 0
  skipped across built-ins, language, annexB and harness (or whatever the
  pinned commit's file count is). The floor file becomes one line per gated
  directory equal to its total, and any failure there fails the run.
  intl402 keeps ordinary floors.
- **hosttest:** keep the 1/16 sample in `--hosttest js`, now at 100% too,
  so ordinary work can't regress it.
- **In QEMU:** run a sample in the OS too (a `/bin/js test262` mode reading
  a tarball of tests from /disk), so Embedded Swift differences
  (`-Osize`, no `description`, the 512 KB stack) are covered. T9's agent
  tests need user threads, or are marked hosttest-only by that decision.
- **Bumping the pin:** move the test262 commit once a month. Each bump is one
  commit: update `fetch_test262.sh`, run, fix anything new or add the new
  feature tag to the skip list *with a phase number*, and record the new
  totals here. New proposal tags get a short phase entry before they're
  skipped.
- **staging:** run `test/staging` monthly and report the results only; fix
  what's cheap.
- **Write it up** in ROADMAP.md's Part 9 summary, with the final numbers
  and lines of code per phase.

---

# Milestones

| After | Gated passing (of 48 914) | What it shows |
|---|---:|---|
| today | 38 849 (79%) | |
| T0 | ~39 600 | runner honest, slow tests and `import()` from scripts run |
| T1–T4 | ~41 000 | current-scope fail column at 0 |
| T5–T7 | ~43 300 | every finished ECMAScript feature in |
| T8–T10 | ~44 200 | realms, agents, tail calls |
| T11 | ~48 850 | Temporal |
| T12 | 48 914 | host hooks and decorators: **100%** |
| T13 | 48 914 | strict floors; the sample also passes in QEMU |

intl402 is reported beside this, starting at whatever T0 measures (the 9E
en-US Intl should pass a few hundred).

The counts are rough (tests carry several feature tags, so a skip moves only
when its last tag goes). T0's per-feature report makes them exact.

---

# Decisions

Decided on 2026-11-25:

- **Everything once "not planned" is now planned** (tail calls,
  `IsHTMLDDA`, decorators, ShadowRealm, Atomics/SAB, Temporal and the rest).
- **Proposals are in the gate**, scheduled after finished features.
- **"100%" is ECMA-262** (built-ins, language, annexB, harness). intl402 is
  tracked with floors; Intl aims at what the web uses (T12).

Decided on 2026-11-27 (T9; Claude's default, for the user to confirm):

- **Where agents run.** T9's `$262.agent` tests pass on hosttest, where
  each agent is a pthread with its own JSRuntime (host test-only C,
  Decision 5). In the Embedded/kernel build the engine compiles with all
  of SharedArrayBuffer and Atomics, and shared memory works for a single
  agent (or several agents driven from one thread): atomics, growable
  buffers, `waitAsync` with timeouts and same-agent `notify`, and
  `Atomics.wait` when the embedder sets `realm.agent.canBlock`. Agent
  threads, and so `Worker` in the browser and `$262.agent` in QEMU, are
  host-only until the OS has user-space threads (a separate Part, not
  part of this plan).

Still open:

1. **The locale set and data file** (T12): which ~20 locales, and the
   rootfs data file's size budget. Measured (T12 Intl part 1, CLDR 49.0.0
   + tzdata 2026f): **`rootfs/share/intl.dat` is 1,938,221 bytes**. Of
   that, 427 KB is locale-independent: time zones 224 KB (rules 184 KB),
   likely subtags 151 KB, metazones 18 KB, aliases, locale info and
   value lists 34 KB. The locale data for 21 locales (plus the parents
   en-001 and root) is 1.51 MB; each locale stores only what differs
   from its parent. Measured one category at a time: numbers 92 KB,
   currencies 252 KB, Gregorian calendar 118 KB, date fields 169 KB,
   time zone names 307 KB, units 244 KB, list patterns 5 KB, plurals 5 KB,
   language names 56 KB, region names 142 KB, script names 78 KB,
   locale display patterns/keys 50 KB. These are already trimmed: only
   ECMA-402's sanctioned units (the full set: +0.85 MB), currencies in
   use today (+0.18 MB), no exemplar cities (+0.13 MB), language names
   only for CLDR's modern-coverage languages (+0.21 MB), display-name
   types limited to calendars (+0.15 MB); untrimmed the file is 3.45 MB.
   **Claude's default, for the user to confirm:** the proposed set (en,
   en-GB, de, fr, es, it, pt, pt-PT, nl, sv, pl, ru, uk, tr, ar, he, hi,
   ja, ko, zh (zh-Hans), zh-Hant; CLDR's "pt" is Brazilian, so pt-BR is
   "pt" and pt-PT was added) with every category above, about 1.9 MB.
   Cheapest cuts if that is too much: time zone names (−0.31 MB, names
   fall back to GMT±h), currencies (−0.25 MB) or region names
   (−0.14 MB); each locale costs about 70 KB. Part 2b added en-IN (it
   stores only its differences from en-001: 2.4 KB) and the collation
   data (342 KB; dropping the tailorings' Han orders saved 580 KB); part
   2a the day period rules and external parents (3.8 KB); after the merge
   (22 locales) the file is 2,323,085 bytes (2.32 MB).
2. (Decided above: where agents run.)
3. **Engine size.** This plan adds a lot of lib/js (Temporal and Intl are
   each the size of a 9C). The 2026-11-19 decision was "split when it
   starts to hurt". T11 is the likely point: plan for `lib/js-intl` (Intl +
   Temporal + generated data) as its own module, depending on lib/js.
