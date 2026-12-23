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

## Known gaps

Found by running it on programs that the tests don't contain (2026-12-23). *Fixed*: on the
development branch, and comes with the next merge.

### Crashes or doesn't end

- None known. But there is no guard against an expression or access that needs
  itself: an unknown case would overflow the stack. *Fixed:* an error with a location.

### Wrong without a message

- A part of a tuple is destroyed TWICE: `switch` over a tuple with one part that is only
  handled in memory (generic, `any P`) and another that is loadable and needs a destroy
  (String, class, array, enum with one), on the way out of a row that doesn't match: `switch
  (name, g) { case ("a", .zero): ...; default: ... }` with `g: G<X>`. Memory error at run time.
  The verifier reports it for some types (String) and misses it for others (some enums): of
  1,713 random pattern functions 283 have an extra destroy; it calls only 76 functions invalid,
  for any reason. Nothing in the kernel, /bin, browse or js has it. *Fixed.*
- A noncopyable value is copied where swiftc borrows or takes it: some generic or optional ones
  in `if case`/`switch`/closures/swap of tuple elements, `x?.f()` and `x!.f()`; associated
  types `~Copyable` count as copyable. *Fixed.*
- A `lazy var` of a class whose first value reads the same property of another object (`lazy
  var path = (parent?.path ?? "") + name`): the getter is called directly, so an override in a
  subclass is ignored. *Fixed.*
- A function that is cast out of an `Any` (`x as? (Int) -> Int`, also with `as!`, `is` and in
  patterns) is read as if it took its arguments directly, but `Any` holds it with arguments in
  memory: a wrong call at run time. The same for tuples with functions. None in the kernel,
  /bin, browse or js, whose functions are all equal to swiftc's. *Fixed.*
- Order: the default arguments of a subscript are evaluated after the value that is assigned
  instead of before it; visible only if both have side effects. *Fixed.*
- A leak: in a dictionary literal the key stays alive if making its value throws (`[s: try
  f()]` with a key that needs a destroy). *Fixed.*
- Noncopyable values lent by `_read`, in class fields, and inout closure parameters lack the
  move checker's marks: it accepts some invalid programs. *Fixed.*
- A protocol's property with `nonmutating set`: the `modify` accessor made for it (requirement,
  witness and implementation) takes `self` as inout instead of only reading it. All of them
  agree with each other and the callers' instructions are swiftc's, so no wrong behaviour is
  known; only the convention is another one. *Fixed.*
- `self = value` initialisers in extensions of another module's struct are marked [rootself],
  not [delegatingself]: definite initialisation can judge them differently. *Fixed.*

### Invalid SIL that the verifier reports

- Memberwise initialisers of structs with weak or unowned fields. *Fixed.*
- Consuming patterns of noncopyable enums (`if case`/`switch` that takes the payload or gives
  `nil` as an optional noncopyable value). *Fixed.*
- A stored property of a class with a noncopyable optional type and the initial value `nil`.
  *Fixed.*
- A `switch` over a tuple with a Bool literal in one row and an optional or other value that
  must be destroyed next to it (`switch (a, b) { case ((_, let s?), false): ...`): "end_borrow
  ... doesn't dominate the use". *Fixed.*
- `if let`, `switch` or `?` on a constant nil of a type that needs a destroy (`if let x = nil
  as String?`). *Fixed.*
- Assigning or branching with a function value that a generic call returns (`f = same(f)`, `q ?
  same(f) : f`): "the destination is (Int) -> Int, not (@in_guaranteed τ_0_0) -> @out τ_0_1".
  *Fixed.*
- Functions stored in a generic type's fields (`struct K<T> { var v: T; var t: (T, Int) }` as
  `K<(Int) -> Int>`): `var g: (Int) -> Int = k.v`, `g = k.v`, `k.t = (f, 2)`, `k.t.0 = f`: the
  destination has the other abstraction. *Fixed.*
- Witnesses of a protocol whose associated type is a function (`associatedtype T; var v: T {
  get set }; mutating func n(_ x: inout T)` with `T = (Int) -> Int`): the thunks of `modify`
  accessors and of `inout` parameters pass the function on in the other abstraction. Open.
- `weak var x = c` without a written type when `c` isn't optional. *Fixed.*
- unowned / unowned(unsafe) fields read below a borrowed noncopyable value. *Fixed.*
- stdlib: Cell and ConstCell (`@_rawLayout`). Open.

### Refused with an error and a location

- Generic initialisers with where clauses or parameters of their own in a type whose fields
  have initial values that use its parameters (`var d: [T: Int] = [:]`). *Fixed.*
- Default arguments of a generic parameter's type that aren't generic themselves (`x: T = S()`,
  `x: T? = Optional<S>.none`). *Fixed.*
- A closure or an autoclosure inside the value of a capture list (`{ [n = pick(i, j)] in ...
  }`): "a closure without a number". *Fixed.*
- Calling a function with a tuple as its result or parameter that is stored in a generic type's
  field (`K<() -> (Int, String)>`, `k.v()`): "a result too many". *Fixed.*
- `{ ... }` without parameters where a function with one `Void` parameter is wanted (`Ev<()>`).
  From the checker; SH8's ce1117b, *Fixed.*
- Class-bound generic parameters in closures' and function types (`<V: AnyObject>`). *Fixed.*
- `lazy var` in functions; dictionary literals of the program's own types
  (ExpressibleByDictionaryLiteral); arrays and dictionaries converted by element (`[Int]` as
  `[Any]`). *Fixed.*
- Collection casts with `as?`; parameterised existentials (`any Q<Int>`); key paths with
  subscripts, AnyKeyPath, PartialKeyPath; tuples nested deeper than 50; weak in a value without
  an address; some conversions of function types; C parameter forms; tuples yielded; derived
  CodingKey. Open.
- From the checker: members without `self.` after `[weak self]` and `guard let self` (SH8's
  ce1117b has it, not merged); property wrappers, parameter packs, dynamicMemberLookup,
  dynamicCallable. Open. `catch where`, typed `try!`: SH8 has them, not merged.
- stdlib: 17 functions (casts of an existential to a native object, makeBorrow,
  addressOfBorrow, `@_rawLayout`). Open.

Text only, same meaning: casts to the value's own or a superclass type are left out, a loaded
value is copied into an existential in one step, conversions of a field's function come after
the end of the access, numbers of the closures in `x.f` that isn't called, order of captures
when an autoclosure holds a closure with a capture list (all *fixed*); tuples of lent values in
a switch are not copied first, `is T` copies the value before the test, `for case let x` names
its iterator after x, an `else` that nothing leads to is left out, `type(of:)` copies what is
in a place (all *fixed*); no swift_willThrowTyped for generic errors (a debugger hook) and no
temporary for them; no destroy_addr of an enum in memory in the branch where it has no payload
(nothing is alive there); order in thunks; names of thunks lack the protocol of an associated
type (`7ElementQz` for `7ElementSTQz`; *fixed*); property descriptors aren't made;
`borrowing`/`consuming` copyable parameters without @moveOnly wrapping; opaque results printed
as the underlying type; [weak_imported], [_specialize], [export_implementation] of
declarations; notes of messages aren't compared.

swiftc's own mistakes (Swallow differs on purpose): several closures as initial values in one
declaration (`var a = 1, f: (Int) -> Int = { $0 }, g: (Int) -> Int = { $0 + 100 }`) get the
same name in swiftc, so g runs f: the program prints 1 1, right is 1 101 (snapshot 2026-11-01).
Swallow names each after its own variable.
