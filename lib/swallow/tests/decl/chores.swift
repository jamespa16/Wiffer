struct Th { var a: Int { get throws { 1 } }; subscript(i: Int) -> Int { get throws { i } }; var s = 1 }
let k1 = \Th.a  // ! cannot form key path to 'a', which can throw
let k2 = \Th.[1]  // ! cannot form key path to 'subscript', which can throw
func a1() { _ = (a: 1) }  // ! cannot create a single-element tuple with an element label
func a2() { _ = (a: 1, a: 2); let x: (a: Int, a: Int) = (1, 2); _ = x }  // ! cannot create a tuple with a duplicate element label | cannot create a tuple with a duplicate element label
func a3() { let a = []; _ = a; let b = [1, "a"]; _ = b; let c = [:]; _ = c }  // ! conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable | empty collection literal requires an explicit type | empty collection literal requires an explicit type | heterogeneous collection literal could only be inferred to '[Any]'; add explicit type annotation if this is intentional
func a4() { let a: [Any] = []; let b = [] as [Int]; let c = [1, "a"] as [Any]; _ = (a, b, c) }
func a5() { let t = Swift; let u = Int; _ = Int; _ = u; _ = t }  // ! cannot find 'Swift' in scope | expected member name or initializer call after type name | expected member name or initializer call after type name
func a6() -> some Equatable { fatalError() }
func a7(_ b: Bool) -> some Equatable { if b { return 1 }; return "" }  // ! 'a7(_:)' declares an opaque return type, but the return statements in its body do not have matching underlying types
func a8(_ b: Bool) -> some Equatable { if b { return 1 } else { return 2 } }
class C { var lz = 1; lazy var z = 1; func me() -> some Equatable { 1 }; func s() -> some AnyObject { self as Self }  // ! cannot convert value of type '<<error type>>' to return type '<<opaque return type of chores.C.s>>.0'
  func e(_ f: @escaping () -> Void) { }
  func u() { e { lz += 1 }; e { me2() }; e { [self] in lz += 1 }; e { [weak self] in lz = 2 }; e { [weak self] in guard let self else { return }; lz = 2; me2() }; e { [unowned self] in me2() } }  // ! call to method 'me2' in closure requires explicit use of 'self' to make capture semantics explicit | reference to property 'lz' in closure requires explicit use of 'self' to make capture semantics explicit | reference to property 'lz' in closure requires explicit use of 'self' to make capture semantics explicit
  func me2() { }
  func st() { _ = $__lazy_storage_$_z; _ = e(_:); _ = self.me2 } }  // ! cannot find '$__lazy_storage_$_z' in scope
extension C { func w() { e { [weak self] in self?.e { me2() } }; e { [weak self] in if let self = self { e { me2() } } }; e { [x = self] in me2(); x.me2() }; e { let c = { lz = 1 }; c() } } }  // ! call to method 'me2' in closure requires explicit use of 'self' to make capture semantics explicit | call to method 'me2' in closure requires explicit use of 'self' to make capture semantics explicit | call to method 'me2' in closure requires explicit use of 'self' to make capture semantics explicit | reference to property 'lz' in closure requires explicit use of 'self' to make capture semantics explicit
struct Sx { var v = 1; func e(_ f: @escaping () -> Void) { }; func u() { e { print(v) } } }
func a9() { if case let x? = 1 { _ = x } }  // ! optional pattern '?' cannot match value of non-optional type 'Swift.Int'
func b1() { let x = 5; switch x { case 1?: break; case nil: break; default: break } }  // ! '?' pattern cannot match values of type 'Swift.Int'
func b2() { let x: Int = 5; while case let y? = x { _ = y } }  // ! optional pattern '?' cannot match value of non-optional type 'Swift.Int'
func b3(_ o: AnyObject) { _ = o as? Sendable; _ = o is Sendable }  // ! marker protocol 'Sendable' cannot be used in a conditional cast | marker protocol 'Sendable' cannot be used in a conditional cast
func b4() { _ = type(of:); let f = type(of:); _ = f; let g = withoutActuallyEscaping; _ = g }  // ! failed to produce a type for this expression | pattern cannot match values of type '(<<error type>>) -> <<error type>>' | pattern cannot match values of type '(<<error type>>, do: (<<error type>>) throws(<<error type>>) -> <<error type>>) throws(<<error type>>) -> <<error type>>'
func b5() { if #available(macOS 10, *), true { }; if #available(foo 1, *) { }; if #unavailable(macOS 10) { }; let b = #available(macOS 10, *); _ = b }  // ! availability condition cannot be used in an expression, only as a condition of 'if' or 'guard' | expected an expression
func b6() { guard #available(macOS 13) else { return } }  // ! must handle potential future platforms with '*'
func b7(_ a: Int, b: Int, c: Int = 0) { }
func b8() { b7(1, 2); b7(1, b: 2, d: 3); b7(a: 1, b: 2); b7(1, c: 2, b: 1); b7(1, b: 2, 3); b7(); b7(1, b: 2, c: 3, 4) }  // ! no way to call this with arguments of type () | no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int, Swift.Int)
func b9() { let f = { (a: Int, b: Int) in a + b }; _ = f(a: 1, b: 2); let g: (Int) -> Void = { _ in }; g(x: 1) }  // ! no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int)
func c1() { let c = \C.lz; let d = C()[keyPath: c]; _ = d; C()[keyPath: \.lz] = 1; let e = C(); e[keyPath: \.z] = 2 }
func c2() { let x = 1; x = 2; let (a, b) = (1, 2); a = b; for i in 0..<1 { i = 2 } }  // ! cannot assign to value: 'a' is a 'let' constant | cannot assign to value: 'i' is a 'let' constant | cannot assign to value: 'x' is a 'let' constant
func c3() { let a = [1]; a.append(1); a[0] = 1; [1].append(2); (a).append(3) }  // ! cannot assign to property: 'a' is a 'let' constant | cannot use mutating member on immutable value | cannot use mutating member on immutable value: 'a' is a 'let' constant | cannot use mutating member on immutable value: 'a' is a 'let' constant
