struct N: ~Copyable { var x = 1; deinit { }; consuming func a() { discard self }; func b() { discard self }; mutating func c() { discard self }; consuming func d(_ n: consuming N) { discard n }; consuming func e() { let c = { discard self }; c() } }  // ! 'discard' statement can only appear in consuming instance method | 'discard' statement can only appear in consuming instance method | 'discard' statement cannot appear in closure | you can only discard 'self'
struct C { consuming func a() { discard self } }  // ! 'discard' statement can only appear in noncopyable type's member
struct T: ~Copyable { consuming func a() { discard self } }  // ! 'discard' has no effect for type 'T' unless it has a deinitializer
struct U: ~Copyable { deinit { }; consuming func a() -> Int { defer { discard self }; return 1 }; static func s() { discard self }; init() { discard self } }  // ! 'discard' statement cannot appear in static method, initializer or deinitializer | 'discard' statement cannot appear in static method, initializer or deinitializer
func a1(_ n: consuming N) { discard n }  // ! 'discard' statement cannot appear in a function outside a type
extension N { consuming func f() { discard self } }
class K { deinit { }; func f() { discard self } }  // ! 'discard' statement can only appear in noncopyable type's member
struct D { deinit { } }  // ! deinitializer cannot be declared in struct 'D' that conforms to 'Copyable'
struct D2<T: ~Copyable>: ~Copyable { deinit { }; let t: T }  // ! deinitializer cannot be declared in struct 'D2' that conforms to 'Copyable'
extension D2: Copyable where T: Copyable { }
enum E1: ~Copyable { case a; deinit { } }  // ! deinitializers are not supported on noncopyable enums
struct V: ~Copyable { var n = N(); var o: N? = nil; subscript(i: Int) -> N { N() }; var g: N { N() }; var r: N { _read { yield n } } ; lazy var z = N() }
let k1 = \V.n  // ! key path cannot refer to noncopyable type 'noncopyables.N' | key path cannot refer to noncopyable type 'noncopyables.V'
let k2 = \V.o?.x  // ! key path cannot refer to noncopyable type 'noncopyables.N' | key path cannot refer to noncopyable type 'noncopyables.N?' | key path cannot refer to noncopyable type 'noncopyables.V'
let k3 = \N.x  // ! key path cannot refer to noncopyable type 'noncopyables.N'
let k4: KeyPath<C, N>? = nil  // ! type 'noncopyables.N' does not conform to protocol 'Copyable'
struct S { var n: [Int]; func m() -> N { N() }; var c: N { N() } }
let k5 = \S.c  // ! key path cannot refer to noncopyable type 'noncopyables.N'
let k6 = \S.c.x  // ! key path cannot refer to noncopyable type 'noncopyables.N'
func b1(_ s: S) { let f = s.m; _ = f }
func b2(_ n: borrowing N) { let f = n.b; f() }
func b3(_ n: consuming N) { let f = n.a; f() }
func b4(_ n: consuming N) { let t = type(of: n); _ = t }
func b5(_ n: consuming N) { print("\(n)") }  // ! this expression is not supported here
func b6(_ n: consuming N) { let a: AnyObject = K(); _ = a as! N }  // ! noncopyable types cannot be conditionally cast
func b7(_ n: consuming N) { if n is N { }; _ = n as? N; _ = n as! N; _ = n as N }  // ! noncopyable types cannot be conditionally cast | noncopyable types cannot be conditionally cast | noncopyable types cannot be conditionally cast
func b8(_ n: consuming N...) { }  // ! 'consuming' must not be used on variadic parameters
func b9(_ n: @autoclosure () -> N) { }
func c1() { b9(N()) }
func c2(_ n: borrowing Int) -> Int { n }
func c3(_ n: borrowing [Int]) -> [Int] { let c = { n }; return c() }
func c4(_ n: consuming [Int]) -> [Int] { let c = { n.append(1) }; c(); return n }
func c5() { var a: [N] = []; a.append(N()); let d: Dictionary<Int, N>.Value? = nil; _ = d }  // ! type 'noncopyables.N' does not conform to protocol 'Copyable' | type 'noncopyables.N' does not conform to protocol 'Copyable'
func c6(_ f: (N) -> Void) { }  // ! parameter of noncopyable type 'noncopyables.N' must specify ownership
func c7() { c6 { (n: consuming N) in _ = n }; c6 { n in _ = n } }
func c8() -> (consuming N) -> Void { { _ in } }
func c9() -> (borrowing N) -> Void { c8() }
func d1() -> (consuming N) -> Void { c9() }
func d2(_ x: consuming N?) { x?.a(); x!.c(); if var y = x { y.c() }; guard let z = x else { return }; _ = z }
func d3<T>(_ x: T) where T: ~Copyable { }  // ! parameter of noncopyable type 'A' must specify ownership
func d4<T: ~Copyable>(_ x: borrowing T) -> T? { nil }
func d5() -> Bool { d4(N()) == nil }
protocol Q { associatedtype A; func q() -> A }
struct R: Q { func q() -> N { N() } }  // ! type 'noncopyables.R' does not conform to protocol 'Q': can't infer 'A' | type 'noncopyables.R' does not conform to protocol 'Q': nothing witnesses 'q()'
protocol Q2: ~Copyable { associatedtype A: ~Copyable; func q() -> A }
struct R2: Q2 { func q() -> N { N() } }
func d6<T: Q2 & ~Copyable>(_ t: borrowing T) -> T.A { t.q() }
func d7() { let a = d6(R2()); _ = a; let b = [d6(R2())]; _ = b }  // ! this expression has no valid type
