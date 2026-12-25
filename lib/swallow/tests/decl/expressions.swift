struct S { let a = 1; var b = 2; func f() { b = 1 }; mutating func m() {}; static let s = 1; subscript(i: Int) -> Int { i } }  // ! cannot assign to property: 'self' is immutable
func a1(_ x: Int) { x = 1 }  // ! cannot assign to value: 'x' is a 'let' constant
func a2(_ s: S) { s.m() }  // ! cannot use mutating member on immutable value: 's' is a 'let' constant
func a3() { let s = S(); s.b = 1 }  // ! cannot assign to property: 's' is a 'let' constant
func a4() { var s = S(); s.a = 2 }  // ! cannot assign to property: 'a' is a 'let' constant
func a5() { S.s = 2 }  // ! cannot assign to property: 's' is a 'let' constant
func a6() { var s = S(); s[1] = 2 }  // ! cannot assign value of type 'Swift.Int' to type 'Swift.Int'
func a7(_ x: inout Int) {}
func a8() { let k = 1; a7(&k) }  // ! cannot pass immutable value as inout argument: 'k' is a 'let' constant
func a9() { a7(&1) }  // ! cannot pass immutable value as inout argument
func b1() { var x = 1; a7(x) }  // ! no way to call this with arguments of type (Swift.Int)
func b2() { var x = 1; let y = &x }  // ! '&' may only be used to pass an argument to an inout parameter
func b3() { var x: Int? = 1; a7(&x) }  // ! no way to call this with arguments of type (Swift.Int?)
func b4() { S().m() }  // ! cannot use mutating member on immutable value
func b5() { S.m() }  // ! no way to call this with arguments of type ()
func b6() { S.b = 1 }  // ! instance member 'b' cannot be used on type 'expressions.S'
func b7() { let s = S(); s.s }  // ! static member 's' cannot be used on instance of type 'expressions.S'
func b8() { var a = [1]; a[0].foo = 1 }  // ! value of type 'Swift.Int' has no member 'foo'
func b9() -> Int { return "a" }  // ! cannot convert value of type 'Swift.String' to return type 'Swift.Int'
func c1() -> Int { }
func c2() { return 1 }  // ! cannot convert value of type 'Swift.Int' to return type '()'
func c3() -> (Int, String) { (1, 2) }  // ! cannot convert value of type '(Swift.Int, Swift.Int)' to return type '(Swift.Int, Swift.String)'
func c4(_ a: Any) { a.foo() }  // ! value of type 'Any' has no member 'foo'
func c5(_ a: Any) { let b: Int = a }  // ! cannot convert value of type 'Any' to specified type 'Swift.Int'
func c6(_ a: Any) { let b = a as Int }  // ! pattern cannot match values of type '<<error type>>'
func c7(_ a: Int) { let b = a as String }  // ! pattern cannot match values of type '<<error type>>'
func c8(_ a: Int?) { let b: Int = a }  // ! cannot convert value of type 'Swift.Int?' to specified type 'Swift.Int'
func c9(_ a: Int?) { a + 1 }  // ! operator '+' cannot be applied to operands of type 'Swift.Int?' and 'Swift.Int'
func d1(_ a: Int?) { if a { } }  // ! cannot convert value of type 'Swift.Int?' to condition type 'Swift.Bool'
func d2(_ a: Int) { if a { } }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
func d3(_ a: Int) { if let b = a {} }
func d4(_ a: Int) { a!; a? }  // ! cannot unwrap a value of non-optional type 'Swift.Int' | cannot unwrap a value of non-optional type 'Swift.Int'
func d5(_ a: Int) { a?.description }  // ! cannot unwrap a value of non-optional type 'Swift.Int'
func d6(_ a: [Int]) { for x in 5 {} ; for (a, b) in a {} }  // ! for-in loop requires 'Swift.Int' to conform to 'Sequence' | tuple pattern has the wrong length for tuple type 'Swift.Int'
func d7() { let x = nil }  // ! 'nil' requires a contextual type
func d8() { let x = [] }  // ! empty collection literal requires an explicit type
func d9() { let x = [1, "a"] }  // ! heterogeneous collection literal could only be inferred to '[Any]'; add explicit type annotation if this is intentional
func e1() { let x = [:] }  // ! conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable | empty collection literal requires an explicit type
func e2() { let f = { $0 } }  // ! pattern cannot match values of type '(<<error type>>) -> <<error type>>'
func e3() { let f = { (x) in x } }  // ! pattern cannot match values of type '(<<error type>>) -> <<error type>>'
func e4() { let f: (Int) -> Int = { 1 } }  // ! contextual closure type '(Swift.Int) -> Swift.Int' expects 1 argument, but 0 were used in closure body
func e5() { let f: () -> Int = { $0 } }  // ! contextual closure type '() -> Swift.Int' expects 0 arguments, but 1 was used in closure body
func e6() { let f: (Int, Int) -> Int = { $0 } }  // ! contextual closure type '(Swift.Int, Swift.Int) -> Swift.Int' expects 2 arguments, but 1 was used in closure body
func e7() { [1].map { $0.foo } }  // ! no way to call this with arguments of type ((_) -> _)
func e8() { [1].map { x, y in x } }  // ! no way to call this with arguments of type ((_, _) -> _)
func e9() { [1].foo }  // ! value of type '[Swift.Int]' has no member 'foo'
func f1() { 1 + "a" }  // ! operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func f2() { "a" * 2 }  // ! operator '*' cannot be applied to operands of type 'Swift.String' and 'Swift.Int'
func f3() { !1 }  // ! operator '!' cannot be applied to an operand of type 'Swift.Int'
func f4() { -"a" }  // ! operator '-' cannot be applied to an operand of type 'Swift.String'
func f5() { let x: UInt8 = 256 }
func f6() { let x: Int = 1.5 }  // ! cannot convert value of type 'Swift.Double' to specified type 'Swift.Int'
func f7() { let x: Character = "ab" }  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Character'
func f8() { a1(a: 1); a1(); a1(1, 2); a1("x") }  // ! no way to call this with arguments of type () | no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.String)
func f9() { undefined(1) }  // ! cannot find 'undefined' in scope
func g1() { print(x) ; let x = 1 }  // ! cannot find 'x' in scope
func g2() { Int.foo; Int.max() }  // ! cannot call value of non-function type 'Swift.Int' | type 'Swift.Int' has no member 'foo'
func g3() { let e: Never = 1 }  // ! cannot convert value of type 'Swift.Int' to specified type 'Swift.Never'
func g4() { S(b: "a"); S(c: 1) }  // ! no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.String)
func g5() { (1, 2).3; (a: 1).b }  // ! cannot create a single-element tuple with an element label | value of type '(Swift.Int, Swift.Int)' has no member '3'
func g6() { let (a, b) = 1; let (c, d) = (1, 2, 3) }  // ! tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.Int, Swift.Int)' | tuple pattern has the wrong length for tuple type 'Swift.Int'
func g7<T>(_ t: T) { t == t; t.foo() }  // ! operator '==' cannot be applied to operands of type 'A' and 'A' | value of type 'A' has no member 'foo'
func g8<T: Equatable>(_ t: T, _ u: T.Foo) {}  // ! 'Foo' is not a member type of type 'A'
func g9() { g7<Int>(1); let z = Array<Int, Int>() }  // ! generic type 'Array' specialized with too many type parameters (got 2, but expected 1)
func h1(_ x: Int, _ f: () -> Void) { h1(1) }  // ! no way to call this with arguments of type (Swift.Int)
func h2(_ f: () -> Void) { let g = f; h3(f) }  // ! no way to call this with arguments of type (() -> ())
func h3(_ f: @escaping () -> Void) {}
func h4(_ f: @autoclosure () -> Int) { h4(f); h4({ 1 }) }  // ! no way to call this with arguments of type (() -> Swift.Int) | no way to call this with arguments of type (() -> Swift.Int)
func h5() { self.foo; super.foo }  // ! 'super' cannot be used outside of class members | cannot find 'self' in scope
func h6() { \S.zz; \S.b.foo; \.b }  // ! cannot infer key path type from context; consider explicitly specifying a root type | result of key path is unused | result of key path is unused | result of key path is unused | value of type 'Swift.Int' has no member 'foo' | value of type 'expressions.S' has no member 'zz'
func h7() { let k: KeyPath<S, Int> = \.zz; S()[keyPath: 1] }  // ! no subscript of 'expressions.S' takes arguments of type (Swift.Int) | value of type 'expressions.S' has no member 'zz'
func h8() { _ = _; _ + 1 }  // ! '_' can only appear in a pattern or on the left side of an assignment | '_' can only appear in a pattern or on the left side of an assignment
func h9() { S.init; S.f(1); .foo }  // ! failed to produce a type for this expression | function is unused | no way to call this with arguments of type (Swift.Int)
func i1() { let a: S = .init(q: 1); let b: S = .zz }  // ! cannot convert value of type '<<error type>>' to specified type 'expressions.S' | type 'expressions.S' has no member 'zz'
func i2(_ s: String) { s[0]; s.count = 1 }  // ! cannot assign to property: 'count' is a get-only property | no subscript of 'Swift.String' takes arguments of type (Swift.Int)
func i3() { var a = 1; a += "b"; a = "c"; a() }  // ! cannot assign value of type 'Swift.String' to type 'Swift.Int' | cannot call value of non-function type 'Swift.Int' | operator '+=' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func i4() { do { try i1() } catch { error.foo } }  // ! value of type 'Swift.Error' has no member 'foo'
func i5() { switch 1 { case "a": break; default: break } }  // ! expression pattern of type 'Swift.String' cannot match values of type 'Swift.Int'
func i6(_ x: Int?) { switch x { case .some: break }; switch x { case .foo: break; default: break } }  // ! switch must be exhaustive: add missing case '.none' | type 'Swift.Int?' has no member 'foo'
func i7() { #selector(i6); #keyPath(S.b) }  // ! no macro named 'keyPath' | no macro named 'selector'
func i8() { type(of: 1, 2); type(of: 1).foo }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int) | type 'Swift.Int' has no member 'foo'
func i9() { if #available(iOS 10, *) {}; #if FOO; bar; #endif }  // ! expected '#endif' in conditional compilation block | expected '}' to end function | extra tokens following conditional compilation directive
