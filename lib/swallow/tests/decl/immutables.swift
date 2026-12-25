struct S { var a = 1; let b = 2; subscript(i: Int) -> Int { get { i } set {} }; subscript(ro i: Int) -> Int { i }; mutating func m() {}; func n() {}; static var s = 1; static let t = 2 }
class C { var a = 1; let b = 2; var st = S(); let ls = S(); init() {}; func f() {} }
enum E { case a, b(Int), c(x: Int, y: String) }
func io(_ x: inout Int) {}; func io2(_ x: inout Int, _ y: inout Int) {}
func a1(_ s: S) { io(&s.a) }  // ! cannot pass immutable value as inout argument: 's' is a 'let' constant
func a2() { var s = S(); io(&s.b); s.n() }  // ! cannot pass immutable value as inout argument: 'b' is a 'let' constant
func a3() { let c = C(); io(&c.b) }  // ! cannot pass immutable value as inout argument: 'b' is a 'let' constant
func a4() { let c = C(); io(&c.st.a); io(&c.ls.a) }  // ! cannot pass immutable value as inout argument: 'ls' is a 'let' constant
func a5() { var s = S(); io(&s[ro: 1]); s.m() }  // ! cannot pass immutable value as inout argument
func a6() { io(&S.t) }  // ! cannot pass immutable value as inout argument: 't' is a 'let' constant
func a7() { S().m() }  // ! cannot use mutating member on immutable value
func a8() { S().a = 1 }  // ! cannot assign value of type 'Swift.Int' to type 'Swift.Int'
func a9() { C().a = 1; C().st.a = 2; C().ls.a = 1 }  // ! cannot assign to property: 'ls' is a 'let' constant
func b1(_ e: E) { if case .b = e {}; if case .b(let x, let y) = e { _ = (x, y) } }  // ! tuple pattern has the wrong length for enum element 'b'
func b2(_ e: E) { if case .c(let x) = e { let _: Int = x } }  // ! cannot convert value of type '(x: Swift.Int, y: Swift.String)' to specified type 'Swift.Int'
func b3(_ e: E) { if case .c(y: let x, x: let y) = e { _ = (x, y) } }  // ! tuple pattern element label 'y' must be 'x'
func b4(_ e: E) { if case .a(let x) = e { _ = x } }  // ! enum element 'a' has no associated values
func b5(_ e: E) { if case .b(1, 2) = e {} }  // ! tuple pattern has the wrong length for enum element 'b'
func b6(_ e: E) { switch e { case .a: break; case .b(let n) where n > "a": break; default: break } }  // ! operator '>' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func b7(_ e: E) { switch e { case .a, .b(let n): print(n); default: break } }  // ! 'n' must be bound in every pattern | cannot find 'n' in scope
func b8(_ e: E) { switch e { case .b(let n), .c(let n, _): print(n); case .a: break } }
func b9(_ e: E) { switch e { case .b(let n), .c(_, let n): print(n); case .a: break } }  // ! pattern variable bound to type 'Swift.String', expected type 'Swift.Int'
func c1(_ x: Int?) { switch x { case 1: break; case nil: break; case .some(let y): print(y + "") } }  // ! operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func c2(_ x: Int??) { switch x { case .none: break; case .some(.none): break; case .some(.some(let y)): let _: String = y } }  // ! cannot convert value of type 'Swift.Int' to specified type 'Swift.String'
func c3(_ x: Any) { switch x { case let i as Int: let _: String = i; case is String: break; default: break } }  // ! cannot convert value of type 'Swift.Int' to specified type 'Swift.String'
func c4(_ x: (Int, String)) { switch x { case (1, 1): break; default: break } }  // ! expression pattern of type 'Swift.Int' cannot match values of type 'Swift.String'
func c5(_ x: (Int, String)) { let (a, b, c) = x; _ = (a, b, c) }  // ! tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.String)'
func c6(_ x: (a: Int, b: String)) { let (b: q, a: w) = x; let _: Int = q; _ = w }  // ! pattern cannot match values of type '(a: Swift.Int, b: Swift.String)'
func c7() { let x: Int; let y = { x }; _ = y }
func c8() { for i in 1...3 { i = 2 } }  // ! cannot assign to value: 'i' is a 'let' constant
func c9() { for var i in 1...3 { i = 2; _ = i }; for i in [1, 2] where i { _ = i } }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
func d1() { let a = [1, 2]; a[0] = 1 }  // ! cannot assign to property: 'a' is a 'let' constant
func d2() { let a = [1, 2]; a.append(1) }  // ! cannot use mutating member on immutable value: 'a' is a 'let' constant
func d3() { var a = [1, 2]; a.append("x"); a += 1 }  // ! no way to call this with arguments of type (Swift.String) | operator '+=' cannot be applied to operands of type '[Swift.Int]' and 'Swift.Int'
func d4() { let d = [1: 2]; d[1] = nil }  // ! cannot assign to property: 'd' is a 'let' constant
func d5() { var d = [1: 2]; d["a"] = 1; d[1] = "x" }  // ! cannot assign value of type 'Swift.String' to type 'Swift.Int?' | no subscript of '[Swift.Int : Swift.Int]' takes arguments of type (Swift.String)
func d6() { var t = (1, 2); t.2 = 1; t.0 = "a" }  // ! cannot assign value of type 'Swift.String' to type 'Swift.Int' | value of type '(Swift.Int, Swift.Int)' has no member '2'
func d7() { let t = (1, 2); t.0 = 1 }  // ! cannot assign to property: 't' is a 'let' constant
func d8(_ f: () -> Void) { let g = f; _ = g; let h: [() -> Void] = [f]; _ = h }  // ! this expression has no valid type
func d9(_ f: () -> Void) -> () -> Void { return f }  // ! using non-escaping function in a context expecting an '@escaping' closure
func e1(_ f: () -> Void) { let c: () -> Void = { f() }; c() }
func e2(_ x: inout Int) -> () -> Int { return { x } }
func e3(_ x: inout Int) { let f = { x += 1 }; f() }
func e4() { var x = 1; io2(&x, &x) }
func e5() { let k = \S.b; var s = S(); s[keyPath: k] = 1 }  // ! cannot assign to property: the key path is read-only
func e6() { let k: WritableKeyPath<S, Int> = \.b; _ = k }  // ! cannot convert key path type 'Swift.KeyPath<immutables.S, Swift.Int>' to contextual type 'Swift.WritableKeyPath<immutables.S, Swift.Int>'
func e7() { let k = \C.a; let c = C(); c[keyPath: k] = 1; c[keyPath: \C.b] = 1 }  // ! cannot assign to property: the key path is read-only
func e8() { S.s = 1; S.t = 1 }  // ! cannot assign to property: 't' is a 'let' constant
func e9() { let s = S(); s.a += 1 }  // ! left side of mutating operator isn't mutable: 's' is a 'let' constant
