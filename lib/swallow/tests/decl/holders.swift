struct N: ~Copyable { var x = 1 }
protocol P { associatedtype A; func f() -> A }
func a1() { var x = 1; let y = &x; _ = y }  // ! '&' may only be used to pass an argument to an inout parameter
func a2(_ a: [Int]) { for i in a where i { } }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
func a3(_ s: String) -> Int { s.count.foo }  // ! value of type 'Swift.Int' has no member 'foo'
func a4() -> Int { if true { return "a" } else { return 1 } }  // ! cannot convert value of type 'Swift.String' to return type 'Swift.Int'
func a5(_ x: Int?) -> Int { x + 1 }  // ! operator '+' cannot be applied to operands of type 'Swift.Int?' and 'Swift.Int'
func a6(_ x: Int?) { switch x { case .none: break; case .some("a"): break; default: break } }  // ! expression pattern of type 'Swift.String' cannot match values of type 'Swift.Int'
func a7<T: P>(_ t: T) -> Int { t.f() }  // ! cannot convert value of type 'A.A' to return type 'Swift.Int'
func a8(_ p: any P) { let x: Int = p.f() ; _ = x }  // ! cannot convert value of type 'Any' to specified type 'Swift.Int'
struct S { let a: Int; mutating func g() { a = 2 }; func h() { b = 1 }; var b = 0 }  // ! cannot assign to property: 'a' is a 'let' constant | cannot assign to property: 'self' is immutable
func a9() { let s = S(a: 1); s.b = 2; s.g(); S.g() }  // ! cannot assign to property: 's' is a 'let' constant | cannot use mutating member on immutable value: 's' is a 'let' constant | no way to call this with arguments of type ()
func b1() { [1, 2].map { $1 } }  // ! no way to call this with arguments of type ((_, _) -> _)
func b2() { let f = { x in x }; _ = f }  // ! pattern cannot match values of type '(<<error type>>) -> <<error type>>'
func b3(_ f: () -> Void) -> () -> Void { f }  // ! using non-escaping function in a context expecting an '@escaping' closure
func b4(_ x: inout Int) { let c = { x += 1 }; c(); let d: () -> Void = { x += 1 }; let e = d; _ = e }
func b5() { guard let x = Int("1") else { }; _ = x }
func b6() -> Int { while true { }; }
func b7() -> Int { for _ in 0..<3 { return 1 } }
func b8(_ x: Int) -> String { switch x { case 0: "a"; case 1: 2; default: "c" } }  // ! branches have mismatching types
func b9() { let (a, b, c) = (1, 2); _ = (a, b, c) }  // ! tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.Int)'
func c1() { var a = [1]; a.append("b"); a["0"] = 1 }  // ! no subscript of '[Swift.Int]' takes arguments of type (Swift.String) | no way to call this with arguments of type (Swift.String)
func c2() { let d = ["a": 1]; d["b"] = 2; let v: Int = d["a"]; _ = v }  // ! cannot assign to property: 'd' is a 'let' constant | cannot convert value of type 'Swift.Int?' to specified type 'Swift.Int'
func c3(_ x: Int) { x = 2; x += 1; let y = x; y -= 1 }  // ! cannot assign to value: 'x' is a 'let' constant | left side of mutating operator isn't mutable: 'x' is a 'let' constant | left side of mutating operator isn't mutable: 'y' is a 'let' constant
func c4() { print("a" "b") }  // ! unexpected code '"b"' in function call
func c5() { let x = Int.max.max; let y = Int.foo; _ = (x, y) }  // ! static member 'max' cannot be used on instance of type 'Swift.Int' | type 'Swift.Int' has no member 'foo'
func c6() throws { try! c7() }; func c7() { }
func c8<T>(_ t: T) -> T where T: Q { t }  // ! cannot find type 'Q' in scope
func c9(_ n: borrowing N) -> N { n }
class K { init(a: Int) { }; func m() { } }; class L: K { func m() { }; override func n() { } }  // ! 'n()' does not override any member of its superclass | overriding declaration requires an 'override' keyword
func d1() { K(); _ = K(b: 1); _ = K(1); K(a: 1).m(2); K.m() }  // ! no way to call this with arguments of type () | no way to call this with arguments of type () | no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.Int)
func d2(_ k: K?) { k.m(); k!.m!(); if k { } ; if let k { k = nil } }  // ! cannot assign to value: 'k' is a 'let' constant | cannot convert value of type 'holders.K?' to condition type 'Swift.Bool' | cannot unwrap a value of non-optional type '() -> ()' | value of type 'holders.K?' has no member 'm'
extension Int: P { func f() -> String { "" }; typealias A = Bool }  // ! type 'Swift.Int' does not conform to protocol 'P': nothing witnesses 'f()'
let g1: Int = "a", g2 = g3, g3 = g2  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Int' | circular reference: the type of 'g2' depends on itself | this expression has no valid type | this expression has no valid type
enum E { case a(Int), b; var i: Int { switch self { case .a: 1 } }; func q() { if self == .b { } } }  // ! operator '==' cannot be applied to operands of type 'holders.E' and '_' | switch must be exhaustive: add missing case '.b'
func d3(_ e: E) { switch e { case .a(let x), .b: _ = x } ; switch e { case .a(let x) where x: break; case .c: break; default: break } }  // ! 'x' must be bound in every pattern | cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool' | type 'holders.E' has no member 'c'
func d4(a: Int, b: Int = 1, _ c: Int...) { }; func d5() { d4(b: 1, a: 2); d4(a: 1, 2, b: 3); d4(1); d4(a: 1, c: 2); d4() }  // ! no way to call this with arguments of type () | no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int)
func d6(_ f: @escaping (Int) -> Int) { }; func d7(_ g: (Int) -> Int) { d6(g); d6 { }; d6 { 1 }; d6 { a, b in 1 }; d6 { _ in "a" } }  // ! no way to call this with arguments of type (() -> ()) | no way to call this with arguments of type (() -> Swift.Int) | no way to call this with arguments of type ((Swift.Int) -> Swift.Int) | no way to call this with arguments of type ((_) -> Swift.String) | no way to call this with arguments of type ((_, _) -> Swift.Int)
