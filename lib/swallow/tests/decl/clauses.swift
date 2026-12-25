protocol A { associatedtype T; func f(_ t: T); var v: T { get }; static func s(); init() }
protocol B { associatedtype T: A; func g() -> T.T }
struct X1: A { func f(_ t: Int) {}; var v: String { "" }; static func s() {} }  // ! type 'clauses.X1' does not conform to protocol 'A': can't infer 'T' | type 'clauses.X1' does not conform to protocol 'A': nothing witnesses 'f(_:)' | type 'clauses.X1' does not conform to protocol 'A': nothing witnesses 'v'
struct X2: A { func f(_ t: Int) {}; var v: Int; func s() {} ; init() { v = 1 } }  // ! type 'clauses.X2' does not conform to protocol 'A': nothing witnesses 's()'
struct X3: A { func f(_ t: Int) {}; var v: Int { 1 }; static func s() {} }
struct X4: B { func g() -> Int { 1 } }  // ! type 'clauses.X4' does not conform to protocol 'B': can't infer 'T' | type 'clauses.X4' does not conform to protocol 'B': nothing witnesses 'g()'
struct X5: B { typealias T = X3; func g() -> String { "" } }  // ! type 'clauses.X5' does not conform to protocol 'B': nothing witnesses 'g()'
func u1(_ a: any A) { a.f(1); _ = a.v; a.s() }  // ! static member 's' cannot be used on instance of type 'clauses.A' | value of type 'clauses.A' has no member 'f'
func u2(_ a: some A) { a.f(a.v); a.f(1) }  // ! no way to call this with arguments of type (Swift.Int)
func u3<Q: A>(_ q: Q) -> Q.T { return 1 }  // ! cannot convert value of type 'Swift.Int' to return type 'A.T'
func u4<Q: A>(_ q: Q) where Q.T == Int { let s: String = q.v }  // ! cannot convert value of type 'Swift.Int' to specified type 'Swift.String'
func u5(_ a: any A, _ b: any A) { a.f(b.v) }  // ! value of type 'clauses.A' has no member 'f'
func u6() { u3(X3()) + "a"; u4(X1()) }  // ! no way to call this with arguments of type (clauses.X1) | operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func u7<Q: A>(_ q: Q.Type) { q.init(1); Q.f(1); Q.v }  // ! instance member 'v' cannot be used on type 'A' | no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.Int)
func u8(_ x: any A.Type) { x.init(); x.s(); x.f }  // ! value of type 'clauses.A.Type' has no member 'f'
extension A { func ext() { zz(); self.v.foo }; static func st() { v } }  // ! cannot find 'zz' in scope | instance member 'v' cannot be used on type 'A' | value of type 'A.T' has no member 'foo'
extension A where T == Int { func h() { v.foo } }  // ! value of type 'Swift.Int' has no member 'foo'
extension A where T: Foo { }  // ! cannot find type 'Foo' in scope
func u9() { X3().ext(1); X1.st(1) }  // ! no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.Int)
struct G<Z: A> { var z: Z; func f() { z.f(1) }; init(_ z: Z) { self.z = z } }  // ! no way to call this with arguments of type (Swift.Int)
func v1() { G(1); G<Int>(1); let g: G<X3> = G(X1()) }  // ! cannot call value of non-function type '_' | cannot convert value of type 'clauses.G<clauses.X1>' to specified type 'clauses.G<clauses.X3>' | type 'Swift.Int' does not conform to protocol 'A'
func v2(_ g: G<X3>) { g.z.f("a"); g.z = X3() }  // ! cannot assign to property: 'g' is a 'let' constant | no way to call this with arguments of type (Swift.String)
class C<T> { var t: T; init(t: T) { self.t = t }; func m() -> T { t } }
class D: C<Int> { override func m() -> String { "" }; func n() { t = "a" } }  // ! 'm()' does not override any member of its superclass | cannot assign value of type 'Swift.String' to type 'Swift.Int'
func v3(_ d: D) { let c: C<String> = d; d as! String; d as? C<String>; d is Int }  // ! cannot convert value of type 'clauses.D' to specified type 'clauses.C<Swift.String>'
func v4() { let d = D(t: "a"); d.m() + "a" }  // ! no way to call this with arguments of type (Swift.String)
enum E<T> { case a(T), b; var x: T { switch self { case .a(let t, let u): return t } } }  // ! tuple pattern has the wrong length for enum element 'a'
func v5() { E.b; E.a; E<Int>.a("x"); let e: E = .b }  // ! cannot convert value of type '<<error type>>' to specified type 'clauses.E<$0>' | failed to produce a type for this expression | failed to produce a type for this expression | no way to call this with arguments of type (Swift.String)
func v6(_ e: E<Int>) { switch e { case .a("x"): break; case .c: break; case .b(1): break; default: break }; if case .a = e, case .b(let q) = e {} }  // ! enum element 'b' has no associated values | enum element 'b' has no associated values | expression pattern of type 'Swift.String' cannot match values of type 'Swift.Int' | type 'clauses.E<Swift.Int>' has no member 'c'
func v7(_ e: E<Int>) { if e == .b {} }  // ! operator '==' cannot be applied to operands of type 'clauses.E<Swift.Int>' and '_'
func v8() throws(X3) {}  // ! thrown type 'clauses.X3' does not conform to the 'Error' protocol
enum Er: Error { case a, b }
func v9() throws(Er) { throw X3() }  // ! cannot convert value of type 'clauses.X3' to thrown error type 'clauses.Er'
func w1() throws(Er) { throw Er.c }  // ! type 'clauses.Er' has no member 'c'
func w2() { try v9(); do { try v9() } catch .c {} catch {} }  // ! type 'clauses.Er' has no member 'c'
func w3() { v9() }  // ! call can throw but is not marked with 'try'
func w4() -> Int { do { try v9() } catch let e as Int { } ; return try 1 }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func w5(_ f: () throws -> Void) rethrows { throw Er.a }  // ! a function declared 'rethrows' may only throw if its parameter does
func w6() { let f: () -> Void = v9; let g: () -> Void = { try v9() } }  // ! cannot convert value of type '() throws -> ()' to specified type '() -> ()' | cannot convert value of type '() throws(clauses.Er) -> ()' to specified type '() -> ()'
func w7() { let f: () throws(Er) -> Void = { throw X3() } }  // ! this expression has no valid type
func w8() { defer { return }; defer { break } }  // ! 'return' cannot transfer control out of a defer statement | unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func w9() { while true { func q() { break }; let c = { continue }; c() } }  // ! 'continue' is only allowed inside a loop | unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func x1(_ x: Int) { guard x > 0 else { print(1) } }
func x2(_ x: Int?) { guard let y = x else { }; y }
func x3(_ s: inout [Int]) { let c = { s.append(1) }; h(c) }
func h(_ f: @escaping () -> Void) {}
func x4() { let c = { [zz] in 1 }; let d = { [weak x = 1] in x }; _ = (c, d) }  // ! cannot find 'zz' in scope
struct Sf { var a = 1; func f() { let c = { a = 2 }; c() }; init() { let c = { self.a = 1 }; c() } }  // ! this expression has no valid type
class Cf { var a = 1; func f() { h { a = 2 }; h { self.a = 1 }; h { [weak self] in a = 1 } } }  // ! reference to property 'a' in closure requires explicit use of 'self' to make capture semantics explicit | reference to property 'a' in closure requires explicit use of 'self' to make capture semantics explicit
func x5(_ a: Int..., b: Int) { x5(1, 2); x5(b: 1, 2); x5([1], b: 1) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type ([Swift.Int], Swift.Int)
func x6(a: Int, b: Int = 1) { x6(b: 1, a: 1); x6(a: 1, c: 2); x6(a: 1, b: 1, c: 1) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int)
func x7(_ f: (Int) -> Void) { x7 { a, b in }; x7 { }; x7 { _ in 1 }; x7 { $0 + "a" } }  // ! no way to call this with arguments of type (() -> ()) | no way to call this with arguments of type ((Swift.String) -> Swift.String) | no way to call this with arguments of type ((_, _) -> ())
func x8() -> some A { if true { return X3() } else { return X1() } }  // ! 'x8()' declares an opaque return type, but the return statements in its body do not have matching underlying types
func x9() -> some A { 1 }  // ! return type of 'x9()' requires that 'Swift.Int' conform to 'clauses.A'
var y1: Int { get { "a" } set { newValue.foo; y1 = "b" } }  // ! cannot assign value of type 'Swift.String' to type 'Swift.Int' | cannot convert value of type 'Swift.String' to return type 'Swift.Int' | value of type 'Swift.Int' has no member 'foo'
struct Y2 { lazy var a = b; var b = 1; var c = b; static var d = e; var e = Self.f }  // ! instance member 'b' cannot be used on type 'clauses.Y2' | instance member 'e' cannot be used on type 'clauses.Y2' | type 'clauses.Y2' has no member 'f'
func y3(_ p: UnsafePointer<Int>, _ q: UnsafeMutablePointer<Int>) { p.pointee = 1; y3(q, p); p[0] = 1; q[0] = "a" }  // ! cannot assign to property: 'p' is a 'let' constant | cannot assign to property: 'pointee' is a get-only property | cannot assign to property: 'q' is a 'let' constant | no way to call this with arguments of type (Swift.UnsafeMutablePointer<Swift.Int>, Swift.UnsafePointer<Swift.Int>)
func y4() { var a: [Int] = []; y3(&a, &a); y3("a", &a); y3([1], [1]) }  // ! no way to call this with arguments of type (Swift.String, [Swift.Int]) | no way to call this with arguments of type ([Swift.Int], [Swift.Int])
let y5: Int = y6, y6: String = "a"  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Int'
func y7() { let t: (a: Int, b: Int) = (b: 1, c: 2); let u: (Int, Int) = (1, 2, 3); t.c }  // ! cannot convert value of type '(Swift.Int, Swift.Int, Swift.Int)' to specified type '(Swift.Int, Swift.Int)' | cannot convert value of type '(b: Swift.Int, c: Swift.Int)' to specified type '(a: Swift.Int, b: Swift.Int)'
func y8(_ x: Int8, _ y: Int16) { x + y; x << y; x == y; x += y }  // ! left side of mutating operator isn't mutable: 'x' is a 'let' constant | operator '+' cannot be applied to operands of type 'Swift.Int8' and 'Swift.Int16'
func y9(_ a: [Int], _ b: ArraySlice<Int>) { a + b; let c: [Int] = b; a == b; a[1...] = [1] }  // ! cannot assign to property: 'a' is a 'let' constant | cannot convert value of type 'Swift.ArraySlice<Swift.Int>' to specified type '[Swift.Int]' | operator '==' cannot be applied to operands of type '[Swift.Int]' and 'Swift.ArraySlice<Swift.Int>'
