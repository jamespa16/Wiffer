class C { var n = 1; func m() -> Int { 1 }; static func s() {}; class var k: Int { 1 } }
class D: C { override func m() -> Int { super.n + super.x }; func z() { super.zz(); super = self; _ = super } }  // ! cannot assign value of type 'calls.D' to type '_' | value of type '_' has no member 'x' | value of type '_' has no member 'zz'
struct S { var a: Int { 1 }; let b = 2; private(set) var c = 3; static var d = 4; func f(_ x: Int, y: Int = 1) {}; func g<T>(_ t: T) -> T { t } }
protocol P { func p(); static func q(); init(); associatedtype A }
extension P { func e() {} }
struct G<T> { var t: T; func h<U: P>(_ u: U) {} }
func a1(_ s: S) { s.f() }  // ! no way to call this with arguments of type ()
func a2(_ s: S) { s.f(1, z: 2) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
func a3(_ s: S) { s.f(x: 1) }  // ! no way to call this with arguments of type (Swift.Int)
func a4(_ s: S) { s.f(1, 2) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
func a5(_ s: S) { s.f(1, y: "a") }  // ! no way to call this with arguments of type (Swift.Int, Swift.String)
func a6(_ s: S) { s.f(1, y: 1, 2) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int)
func a7(_ s: S) { s.f(1) { } }  // ! no way to call this with arguments of type (Swift.Int, () -> ())
func a8(_ s: S) { s.d = 1 }  // ! static member 'd' cannot be used on instance of type 'calls.S'
func a9(_ s: S) { S.a }  // ! instance member 'a' cannot be used on type 'calls.S'
func b1() { var s = S(); s.a = 1; s.b = 1; _ = s }  // ! cannot assign to property: 'a' is a get-only property | cannot assign to property: 'b' is a 'let' constant
func b2() { S.f(S()) }  // ! function is unused
func b3(_ g: G<Int>) { g.h(1) }  // ! no way to call this with arguments of type (Swift.Int)
func b4() { G(); G<Int>() }  // ! cannot call value of non-function type '_' | no way to call this with arguments of type ()
func b5() { let g: G = nil }  // ! cannot convert value of type '<<error type>>' to specified type 'calls.G<$0>'
func b6(_ x: any P) { x.p(); type(of: x).q(); P.q(); x.q() }  // ! static member 'q' cannot be used on instance of type 'calls.P' | type 'calls.P' has no member 'q'
func b7() { P.self.init(); let _ = P() }  // ! no way to call this with arguments of type () | type 'calls.P' has no member 'init'
func b8<T: P>(_ t: T) { t.init(); T(); T(1); T.p(t); t.A }  // ! function is unused | no way to call this with arguments of type (Swift.Int) | value of type 'A' has no member 'A' | value of type 'A' has no member 'init'
func b9(_ x: Int, _ y: String) { x + y; x == y; x < "a"; !x; -y; x && true }  // ! operator '!' cannot be applied to an operand of type 'Swift.Int' | operator '&&' cannot be applied to operands of type 'Swift.Int' and 'Swift.Bool' | operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.String' | operator '-' cannot be applied to an operand of type 'Swift.String' | operator '<' cannot be applied to operands of type 'Swift.Int' and 'Swift.String' | operator '==' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func c1(_ x: Int, _ y: UInt8) { let z: Int = y; let w: UInt8 = 256; let v: Int8 = -129; let u: UInt = -1 }  // ! cannot convert value of type 'Swift.UInt8' to specified type 'Swift.Int'
func c2() { let x: Int = "a"; let y: String = 1; let z: Bool = 0; let w: Character = "ab" }  // ! cannot convert value of type 'Swift.Int' to specified type 'Swift.Bool' | cannot convert value of type 'Swift.Int' to specified type 'Swift.String' | cannot convert value of type 'Swift.String' to specified type 'Swift.Character' | cannot convert value of type 'Swift.String' to specified type 'Swift.Int'
func c3() { let x: [Int] = [1, "a"]; let y: [String: Int] = ["a": "b"]; let z = [1, "a"] }  // ! cannot convert value of type '[Any]' to specified type '[Swift.Int]' | cannot convert value of type '[Swift.String : Swift.String]' to specified type '[Swift.String : Swift.Int]' | heterogeneous collection literal could only be inferred to '[Any]'; add explicit type annotation if this is intentional
func c4() { let x = true ? 1 : "a"; let y: Int = true ? 1 : "a" }  // ! result values in '? :' expression have mismatching types 'Swift.Int' and 'Swift.String' | result values in '? :' expression have mismatching types 'Swift.Int' and 'Swift.String'
func c5(_ x: Any) { x + 1; let y: Int = x; x as Int; x as! Int; 1 as String }  // ! cannot convert value of type 'Any' to specified type 'Swift.Int' | failed to produce a type for this expression | failed to produce a type for this expression | operator '+' cannot be applied to operands of type 'Any' and 'Swift.Int'
func c6() { let f: (Int) -> Int = { x, y in 1 }; let g: (Int, Int) -> Int = { $0 }; let h: () -> Int = { $0 } }  // ! contextual closure type '() -> Swift.Int' expects 0 arguments, but 1 was used in closure body | contextual closure type '(Swift.Int) -> Swift.Int' expects 1 argument, but 2 were used in closure body | contextual closure type '(Swift.Int, Swift.Int) -> Swift.Int' expects 2 arguments, but 1 was used in closure body
func c7() { let f = { x in x }; let g = { $0 + 1 }; let h = { (x) in 1 } }  // ! failed to produce a type for this expression | failed to produce a type for this expression
func c8() { [1, 2].map { $0.foo }; [1].map { x -> String in x }; [1].filter { $0 } }  // ! no way to call this with arguments of type ((Swift.String) -> Swift.String) | no way to call this with arguments of type ((_) -> _) | no way to call this with arguments of type ((_) -> _)
func c9() { foo(); Foo(); _ = foo.bar; Foo.bar }  // ! cannot find 'Foo' in scope | cannot find 'Foo' in scope | cannot find 'foo' in scope | cannot find 'foo' in scope
func d1() { let x = 1; x.0; (1, 2).2; (a: 1, b: 2).c }  // ! value of type '(Swift.Int, Swift.Int)' has no member '2' | value of type '(a: Swift.Int, b: Swift.Int)' has no member 'c' | value of type 'Swift.Int' has no member '0'
func d2() { \S.zz; \S.a as KeyPath<S, String>; S()[keyPath: \C.n] }  // ! failed to produce a type for this expression | no subscript of 'calls.S' takes arguments of type (Swift.ReferenceWritableKeyPath<calls.C, Swift.Int>) | value of type 'calls.S' has no member 'zz'
func d3() { "\(foo)"; "\(1, 2)"; "a" + 1 }  // ! cannot find 'foo' in scope | operator '+' cannot be applied to operands of type 'Swift.String' and 'Swift.Int' | this expression is not supported here
func d4() { var x = 1; x++; x =+ 1; x === x; x ?? 1 ; x...}  // ! '++' is not a postfix unary operator | '=+' is not a binary operator | operator '===' cannot be applied to operands of type 'Swift.Int' and 'Swift.Int' | unknown infix operator '=+'
func d5(_ x: inout Int, _ y: inout Int) { d5(&x, y); d5(x, &y); d5(&1, &2); &x }  // ! '&' may only be used to pass an argument to an inout parameter | cannot pass immutable value as inout argument | no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int)
func d6() { Int(x: 1); Int("a", "b"); Int.init(foo: 1); String(1, 2, 3) }  // ! no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.String, Swift.String)
func d7(_ a: C) { a as D; a as? S; a is S; a as! Int }  // ! failed to produce a type for this expression
func d8() { func f(_ x: Int) {}; func f(_ x: Int) {}; f(1) }  // ! ambiguous use of 'f(_:)' | invalid redeclaration of 'f(_:)'
func d9() { func f(_ x: Int) {}; func f(_ x: String) {}; f(1.5) }  // ! no way to call this with arguments of type (Swift.Double)
func e1() { C.m; C.m(1); C().s(); C().k }  // ! function is unused | no way to call this with arguments of type (Swift.Int) | static member 'k' cannot be used on instance of type 'calls.C' | static member 's' cannot be used on instance of type 'calls.C'
func e2() { self.x; Self.y; super.z }  // ! 'super' cannot be used outside of class members | cannot find 'Self' in scope | cannot find 'self' in scope
func e3() { let c = C; let d: C.Type = C; let e = C.self() }  // ! expected member name or initializer call after type name | expected member name or initializer call after type name
func e4(_ x: Int...) { e4([1]); e4(1, "a") }  // ! no way to call this with arguments of type (Swift.Int, Swift.String) | no way to call this with arguments of type ([Swift.Int])
func e5(_ x: (Int, Int)) { e5(1, 2); e5((1, 2, 3)); e5((1, b: 2)) }  // ! no way to call this with arguments of type ((Swift.Int, Swift.Int, Swift.Int)) | no way to call this with arguments of type (Swift.Int, Swift.Int)
func e6(_ f: () throws -> Int) rethrows { try f(); try e6 { 1 }; f() }  // ! call can throw but is not marked with 'try'
func e7() { if case 1 = "a" {}; if case .some(let x) = 1 { }; guard case let x? = 1 else { return } }  // ! expression pattern of type 'Swift.Int' cannot match values of type 'Swift.String' | optional pattern '?' cannot match value of non-optional type 'Swift.Int' | type 'Swift.Int' has no member 'some'
func e8() { for (a, b) in [1, 2] {}; for (a, b) in [(1, 2, 3)] {}; for case let x? in [1] {} }  // ! '?' pattern cannot match values of type 'Swift.Int' | tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.Int, Swift.Int)' | tuple pattern has the wrong length for tuple type 'Swift.Int'
func e9() { (1, 2) == (1, 2, 3); (1, 2) == ("a", 2); S() == S(); [S()] == [S()] }  // ! operator '==' cannot be applied to operands of type '(Swift.Int, Swift.Int)' and '(Swift.Int, Swift.Int, Swift.Int)' | operator '==' cannot be applied to operands of type '(Swift.Int, Swift.Int)' and '(Swift.String, Swift.Int)' | operator '==' cannot be applied to operands of type '[calls.S]' and '[calls.S]' | operator '==' cannot be applied to operands of type 'calls.S' and 'calls.S'
func f1() { #foo; #selector(a1); #available(macOS 10, *); if #available(macOS 10) {} }  // ! availability condition cannot be used in an expression, only as a condition of 'if' or 'guard' | expected an expression | no macro named 'foo' | no macro named 'selector'
func f2() { let a: Int = { return "a" }(); let b: Int = { }(); let c = { return }() + 1 }  // ! cannot convert value of type '()' to specified type 'Swift.Int' | cannot convert value of type 'Swift.String' to specified type 'Swift.Int' | operator '+' cannot be applied to operands of type '()' and 'Swift.Int'
func f3() { await f2(); async let x = 1; try! f2() ; try? f2() }  // ! 'async' cannot be used on a local variable | 'await' is not supported: Wiffer has no concurrency
func f4() { var a = [1, 2]; a["x"]; a[0] = "b"; a.append("c"); a.foo(); a[0, 1] }  // ! cannot assign value of type 'Swift.String' to type 'Swift.Int' | no subscript of '[Swift.Int]' takes arguments of type (Swift.Int, Swift.Int) | no subscript of '[Swift.Int]' takes arguments of type (Swift.String) | no way to call this with arguments of type (Swift.String) | value of type '[Swift.Int]' has no member 'foo'
func f5() { let a = [1, 2]; a.append(3); a[0] = 1; [1].append(2) }  // ! cannot assign to property: 'a' is a 'let' constant | cannot use mutating member on immutable value | cannot use mutating member on immutable value: 'a' is a 'let' constant
func f6() -> some P { 1 }  // ! return type of 'f6()' requires that 'Swift.Int' conform to 'calls.P'
func f7() -> some Equatable { if true { return 1 }; return "a" }  // ! 'f7()' declares an opaque return type, but the return statements in its body do not have matching underlying types
func f8() -> some Equatable { }  // ! 'f8()' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
func f9<T>() -> T { 1 }  // ! cannot convert value of type 'Swift.Int' to return type 'A'
func g1<T>(_ t: T) { t.foo; t + t; t == t; T.foo; g1<Int>(1); g1() }  // ! no way to call this with arguments of type () | operator '+' cannot be applied to operands of type 'A' and 'A' | operator '==' cannot be applied to operands of type 'A' and 'A' | type 'A' has no member 'foo' | value of type 'A' has no member 'foo'
