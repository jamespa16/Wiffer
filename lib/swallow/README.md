# swallow

Swallow's front half: Swift source to a typed tree (SELF_HOST_ROADMAP.md SH4,
SH7, SH8). No I/O. What comes after it is `lib/silgen`.

| Files | What |
|---|---|
| `swl_frontend*.swift` | Sources to syntax trees, `#if`, operators (`SwlFrontEnd`) |
| `swl_sema*.swift` | What every declaration means (`SwlSema`) |
| `swl_expr*.swift`, `swl_stmt*.swift` | Bodies: the solver and the typed tree (`SwlBody`) |
| `shims/`, `fixtures/`, `tests/` | The stdlib's C declarations in Swift; what the tests compare with |

`tools/swallow/oracle/compare.sh` compares all of it with the pinned `swiftc`, and `tree.py` there the whole tree.
The host tests run only as `./run.sh --hosttest swallow` (8 GB, about 15 minutes).

## Bodies

```swift
sema.checkAll(module)                       // declarations; call it before the bodies
sema.checkBody(of: function)                // function, initialiser, deinitialiser, accessor
sema.checkInitializer(of: variable)         // the first variable of a binding; the root is a bindingDecl
sema.checkDefaultArgument(of: function, i)  // parameter i
sema.checkRawValues(of: anEnum)             // literals, the children of a brace
sema.checkTopLevel(file, in: module)        // the statements of a main file
```

Each gives a `SwlBody?`: nil if there is nothing to check. It isn't kept, so ask
once. Errors are in `sema.diagnostics`, and `body.hasErrors` is set: such a tree
can have `error` nodes and is not for SILGen.

Whoever checks a whole module should count what was checked, since a body that
nobody asked for is accepted unseen:

```swift
var count = SwlBodyCount()
count.add(body, sema)                       // each body
sema.reportUnchecked(in: module, count)     // an error for each function and closure that is missing
```

`checkBodies(of:body:)` does all of this for a module; `expressionFacts(of:_:body:)` prints
the trees, too, which takes much longer for large types.

### SwlBody

- `nodes`, `root`, `children(id)`: one array; nodes refer to each other by index.
- `texts`: what `value` of a node with a text indexes. `closures`: for `closure`
  nodes. `loops`: for `forStmt` nodes, what they call.
- `selfDecl`, `params`: `self` and the named parameters, `newValue` included, as the
  declarations that the nodes refer to. `parameter`: for a default argument, which.
- `nested`: the bodies of local functions, of their default arguments, of the
  members of local types and of accessors and observers of local variables. In
  those of a local variable `selfDecl` is nil and `params` can be empty: they use
  the declarations of the function around them.
- `captures`: what a local function uses of the functions around it, also through
  other local functions. A closure's are in `SwlClosure.captures`.

### SwlNode

`kind`, `flags`, `type`, `start`/`end` (byte offsets of the first token and of the
start of the last), `decl` (index into `sema.decls`), `subs` (generic arguments as a
Pack type: the context's, then the declaration's own; for a protocol's member `Self`
first), `value` (depends on the kind), `thrown` (what a call, variable, member or subscript
throws; what a `do` or a `try!` catches). Conformances aren't stored: `sema.conformance(of:to:)`.

Every implicit conversion, load, default argument and optional injection is a node
of its own. The kinds are described one by one in `swl_expr_tree.swift`; these need
more than a line.

**Key paths.** `keyPath` has a child for each component, in order. A component's
type is what the path gives up to there.

| Kind | Component | |
|---|---|---|
| `keyPathMember` | `.b` | `decl`, `subs` |
| `keyPathSubscript` | `[i]` | `decl`, `subs`; the children are the arguments |
| `keyPathTuple` | `.0` | `value`: which element |
| `keyPathChain` | `?` | |
| `keyPathForce` | `!` | |
| `keyPathWrap` | none | the end of a path with `?` whose value isn't optional: into the optional |
| `keyPathSelf` | `.self` | |

A key path used as a function is an autoclosure `{ $0[keyPath: $kp$] }`, with the
`keyPath` as the value of `$kp$` in its capture list. `a[keyPath: k]` is a
`keyPathApplication`: `a`, `k`.

**Existentials.** `openExistential` is the existential, then the expression in
which it is open. In that, `openedValue` stands for the value inside; its type is an
`opened` type, another one for each place. `openedValue` also stands for

- the elements of the first child of `destructureTuple`;
- an element of the collection in `collectionUpcast` (the collection, then what an
  element converts to; for a dictionary a key and a value);
- the escaping function in `makeTemporarilyEscapable` (the function, then the call of
  the body of `withoutActuallyEscaping`).

What a member gives in terms of the opened type is erased around the call: `Self` to the
existential, an associated type to `any` of what the protocols say of it, and one whose
superclass names `Self` (`associatedtype E: C<Self>`) to the nearest superclass that
doesn't. A member's parameters keep the opened type, with a `functionConversion` around a
closure that is given for a function of `Self`.

**Opaque types.** `underlyingToOpaque` has one child, a value of the type behind a
`some P`, and the opaque type. It is only in the declaration that defines it, also for
a type made of it, `(some P)?`.

**Pointers.** `&a` passed as a pointer is an `inoutRef` below `inoutToPointer`, or below
`arrayToPointer` where `a` is an array and the pointer is one to its elements or a raw
one. An array or a string without `&` is below `arrayToPointer` or `stringToPointer`.

**Casts.** `isCast`, `forcedCast`, `conditionalCast`, and `isPattern` for patterns.
`value` is a `SwlCastKind`: how it can be done. `enumIsCase` asks whether its child, an
implicit `x as? T`, has a value: for `x is T` where the optionality differs or `x` is a
collection.

**Functions as values.** An enum case or `P.method` that isn't called is two
autoclosures. `covariantFunctionConversion` and `covariantReturnConversion` turn the
`Self` of a class's method into the type it was asked of. `D.method`, declared by D's
superclass C, takes a `D`, which `derivedToBase` (`archetypeToSuper` for a `T`) makes a C. `functionConversion` changes
a function's type, also only whether it escapes or that a parameter is `borrowing`
(`SwlParamFlags.noImplicitCopy` alone, in a type). As an argument, a closure can also have
several parameters where the function type has one tuple, or none where it has one `Void`:
the conversion is around it. Function types below `inout` escape. What a default
argument's function gives is made as an escaping one with a `functionConversion` around it,
and so is every `autoclosure` in a default argument, its closures included; only their names
in SIL depend on it.

**Places.** The type of an expression that names a place is an `lvalue` type; a `load`
around it reads it. `paren`, `forceValue`, `tupleElement` and `dotSelf` of a place are
places too: `x.self.a = 1`.

**Optional chains.** `optionalEvaluation` is around the whole chain, with the postfix
operators and calls after it: `s?.a++.f()` has one.

**Throwing closures.** A closure has the `throws(E)` of the type that is wanted, also if
nothing in it throws, only as the whole value of a variable, parameter's default value or
result outside of any closure. Everywhere else, also as a branch of an `if` or as the
result of another closure, it has what its own body throws, and a `functionConversion`.

**Initialisers.** `rebindSelf` assigns `self` from the `self.init` or `super.init`
that it contains; it can be around `try` and `unsafe`. An InlineArray literal is an
`array` without `decl`.

**Values of generic parameters.** `typeValue` is `n` of `let n: Int`; `subs` has the
parameter or the number.

**`if` and `switch` as values.** `ifExpr`, `switchExpr`; each branch ends in a
`thenStmt`, or in `unreachable` around an expression that gives `Never`. Branches are
converted one by one. If a closure's branches have no type in common and nothing says
which is wanted, the closure returns nothing: the node is still there, with the type `()`.

**`catch`.** Each has `caseItem` children: a pattern, or `none` for a `catch` without
one, and its `where` condition, or `none`. `error` is what the `do` throws: `any Error`
as soon as there is a `throw` in it, or nothing at all that throws; the type of
`throws(E)` if only calls throw, and all of them that; or what `do throws(E)` says.

**Literals.** `[]` that nothing gives a type is an array of `Any`. Only as the
outermost expression of a statement or an initial value is that an error, as in
`swiftc`. The first child of an interpolated string's `tap` makes the
`StringInterpolation` of the literal's own type; the others append to it.

**`T!`.** The type is `T?` everywhere. Where a value is wanted, `forceValue` is around
the variable, or around the call for what a function, a subscript or `init!` gives. A
function that isn't called gives a `T?`.

**Flags that change the meaning.** `direct`: a stored property used without its
accessors. `viaSuper`. `single`, `impliedResult`, `onlyResult`: a value without a
`return`. `static`: the value isn't used, and that's fine.

## Not supported

Each is an error with a place, never ignored:

- property wrappers, result builders, macros other than `#line` and the like, and any
  attribute that isn't the language's own;
- parameter packs in expressions, which a call of a function that takes one is, too; `await`; regular expression literals;
- methods and static members in key paths;
- members through `@dynamicMemberLookup` and calls through `@dynamicCallable`: the
  attributes are known, the member or call isn't found;
- a `some` type for a variable in a closure: `swiftc` sees through it there (`w.f()` is the `f` of `Int`);
- `x as AnyObject` for what isn't a class, since there is no Objective-C;
- a tuple converted to one with its labels in another order, also by a pattern
  (`for (b: x, a: y) in s` over `(a: Int, b: Int)`); `P.Type.Type`, and so `type(of:)`
  of an `any P.Type`;
- a thrown class instance that would have to become its superclass: `throws(D)` where
  `throws(C)` is wanted, also in `do throws(C)`: the tree has no node for it;
- `try? self.init(...)` in an extension of `Optional`;
- a member of a type in a function that calls a local function with captures (`swiftc`
  takes some of these and passes an undefined value).

## Known gaps: a wrong tree without an error

Valid code that the checker accepts, but not as `swiftc` does. The examples are compared
with `swiftc`'s typed tree. They don't occur in anything that build.sh
compiles, our compiler included, nor in the stdlib, whose trees are equal (`tools/swallow/oracle/tree.py`). What was in this list and works now is in `tests/expr/gaps.swift`.
`tools/swallow/oracle/pairs.py` finds more of them: every value where every type is
wanted, every pair of values, random expressions (`r1`, `r2`, ...) and random bodies
(`s1`, ...), values that decide a type together with a closure (`k1`, ...), overloaded functions with
a closure (`o1`, ...), calls of generic functions whose parameters depend on each other
(`a0` to `a35`), with `swiftc`'s answer for each. `declare.py` does the same for
declarations: random protocols and conforming types (`1`, `2`, ...), classes (`c1`) and
generic signatures (`g1`), also with the library's types and typealiases (`h1`), and
protocols that inherit the same associated type in several ways (`d1`).
`mutate.py` takes a valid file and changes a token in copies of its functions and types.
`growth.py` repeats a part of an expression three and six times and compares how the work
grows with how `swiftc`'s does.
`libtests.sh` compares the libraries' own host tests, with `host.swift` for the C headers.
`generated.sh SEED` runs one of each generator, `generated.sh` also `libtests.sh` and
`growth.py`: an hour or more, by hand, after a change to the solver. It isn't in `--hosttest`.

| Example | What goes wrong |
|---|---|
| `[] + ints + strings + ["x"].compactMap { Int($0) }` | A sum of arrays that have only `Any` in common. The closure gives `Any?`, and `swiftc`'s `Int?`, with the array converted. The result is the same. |
| `let (a, b): (Int, Base) = f { ([].min()!, sub) }` with `f<T>(_ g: () -> T) -> T` | `T` is `(Int, Sub)` and the call's result is converted; `swiftc` has `(Int, Base)` and converts in the closure. The values are the same. |

A generic signature whose parameters are equal to their own associated types
(`T == T.E.E`), or a protocol whose associated type is (`A == A.A.Indices`), can have other
requirements than `swiftc`'s that say the same.

## Accepted though wrong

Declarations are checked by upstream's own rules: modifiers, attributes and what they
are given, accessors, parameters, operators, overrides, witnesses, access, where `Self`
may stand. `tests/decl` has a line for each kind of mistake, with our message in a
comment (`// !`), or swiftc's where we have none yet (`// ?`). What is still accepted:

- What depends on a feature that Wiffer builds don't turn on: concurrency
  (`nonisolated`, global actors; `async` and `await` are errors), `@_extern`, `@_rawLayout`, `@_lifetime`, `@const`.
- What `@_specialize` and `@_typeEraser` are given.
- Definite initialisation, exclusivity and moves are SH9's.
- An internal typealias as a written type inside an `@inlinable` function.
- `swiftc`'s warnings.
- A default argument of a local function that uses something internal, `func f(a: Int = g())`:
  only in Embedded Swift does `swiftc` refuse that, as if others could inline it.

Refused though right: naming an associated type inside or before a type that conforms to two
unrelated protocols with different defaults for it, without a typealias (in `swiftc` the
answer depends on what is asked first); what `swiftc` finds no solution for either, but
then takes in its second attempt, which looks for what to report:
`Optional(p).map { b ? c : $0 }` with `p: any P` and a `c` of a class that conforms to it
(upstream says that it shouldn't: `salvage`); a nested type whose outer type's arguments
are left out where only the context gives them, a local generic typealias without
arguments, and members of `any P & C` that use an associated type which only `C`, or
another protocol, says. The parser refuses `infix operator +++; func f() { }` on one line.

Refused, though `swiftc` takes it: a typealias with an argument that isn't what it wants, in
the signature of something generic: `func f<T>(_: T, _: G.Q<Int>)` with
`typealias Q<U: Sequence> = U.Element` in `G`. Without the `T` it is an error there, too.

Statements are allowed in `main.swift`, and in a module's only file; anywhere else they
are errors. `package` needs `SwlSema.packageName`, as swiftc needs `-package-name`.

## Limits

Hostile source gives an error, never a trap or a long wait: nesting and size of files
(`SwlLimits`), steps of the solver (`maxWork`) and nodes of a body, depth and size of a
type, written or put together by the solver (`SwlTypes.maxDepth`, `maxSize`), elements of
tuples that a body converts (`maxTupleParts`), rules looked at for a generic signature
(`maxRuleWork`, `maxMinimizing`), protocols inherited (`maxInherited`, 64), classes above each
other (`maxClasses`, 900). What names a protocol whose requirements were given up isn't worked
out again. On arm64 at -O the checker needs at most 284 KB of
stack for nested and chained bodies, whatever the front end lets through (which itself needs up to 544), and 341 KB for 96 nested generic
arguments; the tests fail at 384. Variables without a type whose initial values name each other are
typed innermost first, from a list (`settleChain`), so a chain of them can be of any length. What a class
has from those above it is worked out from the uppermost down (`classes(above:until:)`). What still
recurses is counted: requests (`maxRequestDepth`, 64; the programs here need 9), closures and
initial values in each other (`maxOpenBodies`), also string interpolations in
interpolations (20; `swiftc` gives up at 12). An error that
starts with "internal error" is a bug here, whatever the source is.

These limits refuse some programs that `swiftc` takes. Integer and floating-point literals
mixed in an array that a closure goes over, `[2 * 1.5, 2 * 1.5].starts(with: [1 + 2]) { $1 == 2.5 }`,
can need more steps than `maxWork`, and so does a chain of closures on an empty literal that is
added to another literal
(`let r: Any = [].filter { $0.p > i }.sorted { $0.p < $1.p } + [try? f(c) ?? true as! C]`, with a
generic `f`; 2.7 seconds in `swiftc`). That is the size of the search, not another search:
`-Xfrontend -print-stats` counts 74,018 overloads tried for the first and 78,873 for the second, and
Swallow tries 74,018 and 78,846. `swiftc` gives up after 2^20 states, which is later, since one costs it
less. `let b = (a, a)`,
`let c = (b, b)` and so on, 14 times, where the tuple is converted or passed, is "this
expression's type is too large". A message writes the first 100 parts of a type and `...` for
the rest (`sema.shown`); facts and keys have all of it (`sema.text`).

The solver tries the same overloads as `swiftc`, so what takes long there does here:
`print("\(n)" + (b ? "\(n)" : "") + ...)` needs about ten times the work for each more
term in parentheses. `swiftc` gives up at five of them, Swallow at four.

An expression as a pattern is solved last, but in the value's own system (`.patternBody`), so
`if case 1 = .max` works as in upstream; `if case Optional.some(1) = .none` is still refused. So are `case let y??` for a value that
is less optional, which is only a warning in `swiftc`, and `.A.A()` for a nested type.

Also refused though right: `() throws(_) -> Void` as a type; a closure whose returns are `[i, 1]` for an
`Int?` and then an array of something else; `let r: Any = b ? c?.g(nil) : c?.g(nil)`; and
`Array([1])` in a module that has its own `func Array`; `f(a, b)` with one `T` for two functions of which only one's type says `borrowing`.

`swiftc` looks up names, and what catches an error, by their place in the source, and finds
nothing inside an expression pattern. So in `if case { let v = 1; return v }() = x` it can't find
`v`, or takes another `v` from further out. Here a name that is declared inside of a pattern is
always an error, also `{ [x] in x }`, for which `swiftc` finds the outer `x`. What is thrown there,
also in a function or type that a closure declares, and in their default arguments, has to fit
what is around the pattern.

`swiftc` tries a failed expression once more to find a good message, and takes what that
finds without an error. Swallow does this only for closures with an `inout` parameter
(`b ? { $0 += 1 } : nil`). `let r: Any = b ? s : (double ?? int)`, whose `??` becomes one of
`Any` that way, is refused.
