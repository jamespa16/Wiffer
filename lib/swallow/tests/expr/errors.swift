// What is wrong with each line, as in sema/errors.swift: `// ! message | message`.
// swiftc -typecheck finds an error in the same lines, and in no other: `// SIL` marks
// what it only finds later, in SILGen's diagnostics (SH9).

struct V { let c = 1; var x = 0; mutating func up() { x += 1 }; func same() { x = 1 } }  // ! cannot assign to property: 'self' is immutable
class K { var n = 0; let m: Int; init(m: Int) { self.m = m }; func set() { m = 2 } }  // ! cannot assign to property: 'm' is a 'let' constant
class L: K { var extra = 0 }
enum E { case a, b(Int), c(name: String) }
enum F: Error { case bad, worse }
protocol Q { associatedtype A; func q(_: A) -> A }
struct NC: ~Copyable { var x = 0 }
func two(_ a: Int, b: String) {}
func change(_ a: inout Int) {}
func throwing() throws -> Int { 1 }
func typed() throws(F) -> Int { 1 }
func same<T>(_ a: T, _ b: T) -> T { a }
func hashed<T: Hashable>(_ a: T) {}

func e01() { let a: Int = "x"; _ = a }  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Int'
func e02() { let a: String = 1; _ = a }  // ! cannot convert value of type 'Swift.Int' to specified type 'Swift.String'
func e03() { _ = nope }  // ! cannot find 'nope' in scope
func e04(_ v: V) { _ = v.nope }  // ! value of type 'main.V' has no member 'nope'
func e05() { two(1, "b") }  // ! no way to call this with arguments of type (Swift.Int, Swift.String)
func e06() { two(1) }  // ! no way to call this with arguments of type (Swift.Int)
func e07() { two(1, b: "b", 3) }  // ! no way to call this with arguments of type (Swift.Int, Swift.String, Swift.Int)
func e08() { two("a", b: "b") }  // ! no way to call this with arguments of type (Swift.String, Swift.String)
func e09() { let a = 1; a = 2 }  // ! cannot assign to value: 'a' is a 'let' constant
func e10() { let v = V(); v.x = 1 }  // ! cannot assign to property: 'v' is a 'let' constant
func e11() { let v = V(); v.up() }  // ! cannot use mutating member on immutable value: 'v' is a 'let' constant
func e12(_ a: Int) { change(&a) }  // ! cannot pass immutable value as inout argument: 'a' is a 'let' constant
func e13() { var a = 1; change(a); a = 2 }  // ! no way to call this with arguments of type (Swift.Int)
func e14() { throwing() }  // ! call can throw but is not marked with 'try'
func e15() { _ = try throwing() }  // ! errors thrown from here are not handled
func e16() { do { _ = try throwing() } catch F.bad {} }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func e17(_ e: E) { switch e { case .a: break; case .b: break } }  // ! switch must be exhaustive: add missing case '.c(name: _)'
func e18(_ e: E) -> Int { switch e { case .a: 1; case .b(let n): n } }  // ! switch must be exhaustive: add missing case '.c(name: _)'
func e19(_ n: Int) { switch n { case 0: break } }  // ! switch must be exhaustive: add missing case '_'
func e20(_ b: Bool, _ c: Bool) { switch (b, c) { case (true, _): break; case (false, true): break } }  // ! switch must be exhaustive: add missing case '(false, false)'
func e21(_ e: E) { if case .nope = e {} }  // ! type 'main.E' has no member 'nope'
func e22(_ e: E) { if case .b(let a, let b) = e { _ = (a, b) } }  // ! tuple pattern has the wrong length for enum element 'b'
func e23() -> Int { return "x" }  // ! cannot convert value of type 'Swift.String' to return type 'Swift.Int'
func e24() -> Int { return }  // ! non-void function should return a value
func e25() { return 1 }  // ! cannot convert value of type 'Swift.Int' to return type '()'
func e26() -> Int { let a = 1; _ = a }  // SIL
func e27(_ a: Int?) -> Int { a }  // ! cannot convert value of type 'Swift.Int?' to return type 'Swift.Int'
func e28(_ a: Int?) -> Int { a + 1 }  // ! operator '+' cannot be applied to operands of type 'Swift.Int?' and 'Swift.Int'
func e29(_ a: Int?) { if a {} }  // ! cannot convert value of type 'Swift.Int?' to condition type 'Swift.Bool'
func e30(_ a: Int) { if a {} }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
func e31(_ a: Int) { if let b = a { _ = b } }  // a warning
func e32() { _ = 1 + "a" }  // ! operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func e33() { _ = same(1, "a") }  // ! no way to call this with arguments of type (Swift.Int, Swift.String)
func e34(_ k: K) { hashed(k) }  // ! no way to call this with arguments of type (main.K)
func e35() { let a = []; _ = a }  // ! empty collection literal requires an explicit type
func e36() { let a = nil; _ = a }  // ! 'nil' requires a contextual type
func e37() { let a = { $0 }; _ = a }  // ! failed to produce a type for this expression
func e38(_ k: K) { let l: L = k; _ = l }  // ! cannot convert value of type 'main.K' to specified type 'main.L'
func e39(_ a: UInt8, _ b: Int) -> Int { a + b }  // ! operator '+' cannot be applied to operands of type 'Swift.UInt8' and 'Swift.Int'
func e40() { let a: UInt8 = 256; _ = a }  // SIL
func e41() { for x in 5 { _ = x } }  // ! for-in loop requires 'Swift.Int' to conform to 'Sequence'
func e42() { break }  // ! unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func e43() { while true { continue nope } }  // ! cannot find label 'nope' in scope
func e44() { throw 1 }  // ! cannot convert value of type 'Swift.Int' to thrown error type 'Swift.Error'
func e45() throws(F) { _ = try throwing() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'main.F'
func e46() throws(F) { throw .nope }  // ! type 'main.F' has no member 'nope'
func e47() { _ = [1, 2].map { $0.nope } }  // ! no way to call this with arguments of type ((_) -> _)
func e48(_ q: some Q) { _ = q.q(1) }  // ! no way to call this with arguments of type (Swift.Int)
func e49() { _ = K() }  // ! no way to call this with arguments of type ()
func e50() { _ = E.b("x") }  // ! no way to call this with arguments of type (Swift.String)
func e51() { _ = V.x }  // ! instance member 'x' cannot be used on type 'main.V'
func e52() { _ = V(y: 1) }  // ! no way to call this with arguments of type (Swift.Int)
func e53() { var a = 1; a += "b" }  // ! operator '+=' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func e54() { _ = 1 as String }  // ! cannot convert value of type 'Swift.Int' to type 'Swift.String' in coercion
func e55() { let (a, b) = (1, 2, 3); _ = (a, b) }  // ! tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.Int, Swift.Int)'
func e56() { _ = ["a": 1, 2: 3] as [String: Int] }  // ! cannot convert value of type '[Swift.AnyHashable : Swift.Int]' to type '[Swift.String : Swift.Int]' in coercion
func e57() { _ = "\(nope)" }  // ! cannot find 'nope' in scope
func e58() { guard true else { } }  // SIL
func e59(_ a: Int) { let a = 1; let a = 2; _ = a }  // ! invalid redeclaration of 'a'
func e60() { _ = a; let a = 1; _ = a }  // ! cannot find 'a' in scope
func e61() -> some Sequence { 5 }  // ! return type of 'e61()' requires that 'Swift.Int' conform to 'Swift.Sequence'
func e62(_ a: [Int]) { a.append(1) }  // ! cannot use mutating member on immutable value: 'a' is a 'let' constant
func e63(_ a: [Int]) { a[0] = 1 }  // ! cannot assign to property: 'a' is a 'let' constant
func e64(_ s: String) { _ = s[0] }  // ! no subscript of 'Swift.String' takes arguments of type (Swift.Int)
func e65() { let f: (Int) -> Int = { a, b in a }; _ = f }  // ! contextual closure type '(Swift.Int) -> Swift.Int' expects 1 argument, but 2 were used in closure body
func e66() { let f: (Int, Int) -> Int = { a in 1 }; _ = f }  // ! contextual closure type '(Swift.Int, Swift.Int) -> Swift.Int' expects 2 arguments, but 1 was used in closure body
func e67() { _ = { () -> Int in "x" } }  // ! this expression has no valid type
func e68(_ f: () -> Void) -> () -> Void { f }  // ! using non-escaping function in a context expecting an '@escaping' closure
func e69(_ f: () -> Void) -> () -> Void { { f() } }  // SIL
func e70(_ a: Int) { a() }  // ! cannot call value of non-function type 'Swift.Int'
func e71() { _ = self }  // ! cannot find 'self' in scope
func e72() { super.nope() }  // ! 'super' cannot be used outside of class members
struct T73 { var x: Int { get { 1 } }; func f() { var me = self; me.x = 2 } }  // ! cannot assign to property: 'x' is a get-only property
struct T74 { init() { self.init(a: 1) }; init(a: Int) { nope = a } }  // ! cannot find 'nope' in scope
class T75: K { init() { super.init(n: 1) } }  // ! no way to call this with arguments of type (Swift.Int)
struct T76 { static func s() { i() }; func i() {} }  // ! no way to call this with arguments of type ()
struct T77 { func i() { s() }; static func s() {} }  // ! static member 's' cannot be used on instance of type 'T77'
var g78: Int = "x"  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Int'
let g79 = nope  // ! cannot find 'nope' in scope
func e80(a: Int = "x") {}  // ! cannot convert value of type 'Swift.String' to default argument type 'Swift.Int'
func e81(_ a: Int) { switch a { case "x": break; default: break } }  // ! expression pattern of type 'Swift.String' cannot match values of type 'Swift.Int'
func e82(_ a: Any) { switch a { case let s as String: _ = s } }  // ! switch must be exhaustive: add missing case '_'
func e83() { let x = 1; x.nope() }  // ! value of type 'Swift.Int' has no member 'nope'
func e84() { _ = Array<Int>(1, 2, 3) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int)
func e85() { let a: [Int] = [1, "b"]; _ = a }  // ! cannot convert value of type '[Any]' to specified type '[Swift.Int]'
func e86() { _ = true ? 1 : "a" }  // ! result values in '? :' expression have mismatching types 'Swift.Int' and 'Swift.String'
func e87() { let x = if true { 1 } else { "a" }; _ = x }  // ! branches have mismatching types
func e88() { let x = if true { 1 }; _ = x }  // ! 'if' must have an unconditional 'else' to be used as expression
func e89() { _ = &g78 }  // ! '&' may only be used to pass an argument to an inout parameter
func e90() { defer { return } }  // ! 'return' cannot transfer control out of a defer statement
protocol P91 { var n: Int { get } }
protocol O91: AnyObject {}
func object91<T: AnyObject>(_ t: T) -> Int { 1 }
func e91(_ x: Any) -> Bool { x is P91 }  // ! cannot perform a dynamic cast to a type involving protocol 'P91' in Embedded Swift
func e92(_ x: Any) -> P91.Type? { x as? P91.Type }  // ! cannot perform a dynamic cast to a type involving protocol 'P91' in Embedded Swift
func e93(_ x: Any) -> Bool { x is Sendable }  // ! marker protocol 'Sendable' cannot be used in a conditional cast
func e94(_ x: Any) -> Bool { x is [P91] }
func e95(_ o: O91) -> Int { object91(o) }  // ! no way to call this with arguments of type (main.O91)
func t96() throws -> Int { 1 }
func e96() throws -> Int { 1 + try t96() }  // ! 'try' cannot appear to the right of a non-assignment operator
func e97() throws -> Int { var x = 0; x += try t96(); return x }
func e98() -> Int { 1 + unsafe 2 }  // ! 'unsafe' cannot appear to the right of a non-assignment operator
func e99(_ b: Bool) throws -> Int { b ? 1 : try t96() }
infix operator +-+-+: Lowest125
precedencegroup Lowest125 { lowerThan: TernaryPrecedence }
func +-+-+ (_ a: Int, _ b: Int) -> Int { a }
func e100(_ b: Bool) throws -> Int { return b ? 1 : try t96() +-+-+ 1 }  // ! 'try' following conditional operator does not cover everything to its right
@available(*, unavailable) func u101() -> Int { 1 }
@_unavailableInEmbedded struct U101 { func f() {}; init() {} }
func e101() -> Int { u101() }  // ! 'u101' is unavailable
func e102() { U101().f() }  // ! 'U101' is unavailable
@available(*, unavailable) func e103() -> Int { u101() }  // ! 'u101' is unavailable
@available(*, unavailable) struct U104 { func a() -> Int { 1 }; func b() -> Int { a() } }
@_unavailableInEmbedded func e105() { U101().f() }
func esc106(_ f: @escaping () -> Void) { f() }
func non106(_ f: () -> Void) { f() }
func auto106(_ f: @autoclosure @escaping () -> Int) { _ = f() }
struct S106 { var n = 1; func ok() {}; func t() { esc106 { ok(); _ = n } } }
final class C106 {
    var n = 1
    func ok() {}
    func a() { esc106 { ok() } }  // ! call to method 'ok' in closure requires explicit use of 'self' to make capture semantics explicit
    func b() { esc106 { _ = n } }  // ! reference to property 'n' in closure requires explicit use of 'self' to make capture semantics explicit
    func c() { esc106 { self.ok(); _ = self.n } }
    func d() { esc106 { [self] in ok(); _ = n } }
    func e() { esc106 { [unowned(unsafe) self] in ok(); _ = n } }
    func f() { non106 { ok(); _ = n } }
    func g() { esc106 { non106 { ok() } } }  // ! call to method 'ok' in closure requires explicit use of 'self' to make capture semantics explicit
    func h() { non106 { esc106 { ok() } } }  // ! call to method 'ok' in closure requires explicit use of 'self' to make capture semantics explicit
    func i() { let f = { ok() }; f() }  // ! call to method 'ok' in closure requires explicit use of 'self' to make capture semantics explicit
    func j() { { ok() }() }
    func k() { auto106(n) }  // ! reference to property 'n' in closure requires explicit use of 'self' to make capture semantics explicit
    func l() { esc106 { func z() { ok() }; z() } }  // ! call to method 'ok' in closure requires explicit use of 'self' to make capture semantics explicit
    func m() { esc106 { _ = ok } }  // ! implicit use of 'self' in closure; use 'self.' to make capture semantics explicit
    lazy var q: Int = { n }()
    func o() { esc106 { n = 2 } }  // ! reference to property 'n' in closure requires explicit use of 'self' to make capture semantics explicit
    func u() { func w() { ok() }; esc106(w); esc106 { w() } }
    func v() { let f: () -> Void = n > 0 ? { ok() } : { }; f() }  // ! call to method 'ok' in closure requires explicit use of 'self' to make capture semantics explicit
}
struct R107 { var r: R107?; var n = 1 }  // ! value type 'R107' cannot have a stored property that recursively contains it
struct R108 { var r: R109 }  // ! value type 'R108' cannot have a stored property that recursively contains it
struct R109 { var r: R108 }  // ! value type 'R109' cannot have a stored property that recursively contains it
enum R110 { case a(R110), b }  // ! recursive enum 'R110' is not marked 'indirect'
enum R111 { indirect case a(R111), b }  // ! enum case 'b' without associated value cannot be 'indirect'
struct R112 { var x: [R112] }
func g113<T>(_ t: T) { struct L { var a = 1 } }  // ! type 'L' cannot be nested in generic function 'g113'
struct G114<T> { func f() { enum N { case a } } }  // ! type 'N' cannot be nested in generic function 'f()'
struct P115 { var a: Int; mutating func n(_ x: Int) { a = x }; mutating func z() {}; func m() {} }
func f115(_ p: inout P115) { P115.n(&p)(1) }  // ! cannot reference 'mutating' method as function value
func f116(_ p: inout P115) { let f = P115.n; f(&p)(1) }  // ! cannot reference 'mutating' method as function value
func f117(_ p: inout P115) { let f = p.n; f(1); p.n(1); let g = p.m; g(); P115.m(p)() }  // ! cannot reference 'mutating' method as function value
enum E118: Error { case q, z }
func t118() throws(E118) {}
func f118() { do throws(E118) { try t118() } catch E118.q { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func f119() { do throws(E118) { try t118() } catch .q { } catch .z { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
struct S122: Error {}
func t122() throws(S122) {}
func f122() { do { try t122() } catch let e as S122 { _ = e }; do throws(S122) { try t122() } catch is S122 { } }
typealias B120 = Array
let b120: B120 = [1]
func f120(_ x: B120<Int>) -> [B120<UInt8>] { [B120(repeating: 1, count: x.count)] }
struct B121 { var b: [B120] }  // ! reference to generic type 'B120' requires arguments in <...>
struct KA { var n: Int = 1; func m() -> Int { 1 }; static var s = 2; var mg: Int { mutating get { 1 } }; let c = 1 }
func k1() -> KeyPath<KA, () -> Int> { \.m }  // ! key path cannot refer to instance method 'm()'
func k2() -> KeyPath<KA, Int> { \.s }  // ! static member 's' cannot be used on instance of type 'main.KA'
func k3() -> KeyPath<KA, Int> { \.mg }  // ! key path cannot refer to 'mg', which has a mutating getter
func k4() -> WritableKeyPath<KA, Int> { \.c }  // ! cannot convert key path type 'Swift.KeyPath<main.KA, Swift.Int>' to contextual type 'Swift.WritableKeyPath<main.KA, Swift.Int>'
func k5() { let k = \.n; _ = k }  // ! cannot infer key path type from context; consider explicitly specifying a root type
func k6() -> KeyPath<KA, String> { \.n }  // ! cannot convert value of type 'Swift.WritableKeyPath<main.KA, Swift.Int>' to expected type 'Swift.KeyPath<main.KA, Swift.String>'
func k7() -> KeyPath<KA, Int> { \.zz }  // ! value of type 'main.KA' has no member 'zz'
func k8(_ x: [KA]) -> [String] { x.map(\.n) }  // ! cannot convert value of type '[Swift.Int]' to return type '[Swift.String]'
func k9() -> (KA, KA) -> Int { \.n }  // ! cannot convert key path literal to '(main.KA, main.KA) -> Swift.Int', expected single-parameter function type '(_) -> _'
func k10(_ x: inout KA) { let k: KeyPath<KA, Int> = \.n; x[keyPath: k] = 1 }  // ! cannot assign to property: the key path is read-only
func k11() { _ = \KA.zz }  // ! value of type 'main.KA' has no member 'zz'
func k12(_ x: KA) { x[keyPath: \.n] = 1 }  // ! cannot assign to property: 'x' is a 'let' constant
func k13() -> Int { \KA.n }  // ! cannot convert key path type 'Swift.WritableKeyPath<main.KA, Swift.Int>' to contextual type 'Swift.Int'
func k14() { _ = \KA.n?.q }  // ! cannot use optional chaining on non-optional value of type 'Swift.Int'
func k15(_ x: KA, _ k: KeyPath<Int, Int>) { _ = x[keyPath: k] }  // ! key path of type 'Swift.KeyPath<Swift.Int, Swift.Int>' cannot be applied to a base of type 'main.KA'
func shown<T: CustomStringConvertible>(_ x: T) -> String { x.description }
func e130(_ x: [Int]) -> String { shown(x) }  // ! conformance of '[Swift.Int]' to 'CustomStringConvertible' is unavailable
struct E131<T: CustomStringConvertible> { var v: T; func m() {} }
func e131(_ x: Range<Int>) { E131(v: x).m() }  // ! conformance of 'Swift.Range<Swift.Int>' to 'CustomStringConvertible' is unavailable
class E132 { init(_ s: String) {} }
class E133: E132 { init(_ s: Int) { super.init("") } }
func e132() { _ = E133("a") }  // ! no way to call this with arguments of type (Swift.String)
struct E140<T> { var v: T; init(_ v: T = 5) { self.v = v } }
func e140() -> E140<Double> { E140() }  // ! cannot convert value of type 'main.E140<Swift.Int>' to return type 'main.E140<Swift.Double>'
func e141<T>(_ a: T = 1, _ b: T) {}  // ! cannot convert value of type 'Swift.Int' to default argument type 'A'
func e142<T: Collection>(_ a: T = 1) {}  // ! cannot convert value of type 'Swift.Int' to default argument type 'A'
func e143<T, U>(_ a: T = 1, _ b: U) where T == U {}  // ! cannot convert value of type 'Swift.Int' to default argument type 'A'
struct E144 { let a: Int; init(a: Int) { self.a = a }; init() { self.init(a: 1); a = 2 } }  // ! cannot assign to property: 'a' is a 'let' constant
class E145 {}; class E146: E145 {}; final class E147: E145 {}
func e145(_ b: Bool) -> some E145 { if b { return E146() }; return E147() }  // ! 'e145(_:)' declares an opaque return type, but the return statements in its body do not have matching underlying types
func e146() -> some Collection<Int> { ["a"] }  // ! return type of 'e146()' requires that '[Swift.String]' conform to 'any Swift.Collection<Self.Element == Swift.Int>'
func e147(_ a: some E145) -> some Equatable { a }  // ! return type of 'e147(_:)' requires that 'A' conform to 'Swift.Equatable'
protocol P148 { associatedtype A; var a: A { get } }
func e148(_ p: some P148) -> Int { p.a }  // ! cannot convert value of type 'A.A' to return type 'Swift.Int'
struct S149: P148 { var a = 1 }
func e149() -> some P148 { S149() }
func e150() -> S149 { e149() }  // ! cannot convert value of type '<<opaque return type of main.e149>>.0' to return type 'main.S149'
func e151(_ b: Bool) -> some P148 { b ? S149() : 3 }  // ! result values in '? :' expression have mismatching types 'main.S149' and 'Swift.Int'
let e152: some Equatable = E146()  // ! return type of 'e152' requires that 'main.E146' conform to 'Swift.Equatable'
func e153(_ r: [Int], _ b: Bool) -> Bool { r.contains(where: b ? { $0 > 1 } : 3) }  // ! result values in '? :' expression have mismatching types '(Swift.Int) -> Swift.Bool' and 'Swift.Int'
func e154(_ e: [(Int, String)]) { func f(_ a: Int, _ b: Int) -> Bool { true }; _ = e.filter(f) }  // ! no way to call this with arguments of type ((Swift.Int, Swift.Int) -> Swift.Bool)
func e155(_ d: inout [Int: Int], _ i: Int?) -> String { d[i!]! }  // ! cannot convert value of type 'Swift.Int' to return type 'Swift.String'
func e156() -> Int { func f() -> Int { late }; let q = { later1 }; var late = 1; let later1 = 2; late += q(); return f() }  // ! cannot find 'later1' in scope
func e157() -> Int { let q = later2 + 1; let later2 = 2; return q + later2 }  // ! cannot find 'later2' in scope
struct I158<T> { }
protocol P158 { associatedtype A; var a: A { get }; var l: I158<A> { get }; func t(_ a: A) }
func e158(_ p: any P158) { _ = p.a; _ = p.l }  // ! value of type 'main.P158' has no member 'l'
func e159(_ p: any P158) { p.t(p.a) }  // ! value of type 'main.P158' has no member 't'
func e161() { func f(_ a: Int) {}; func f(_ a: String) {}; f(1.5) }  // ! no way to call this with arguments of type (Swift.Double)
struct E162 { var n: Int; func m() { struct In { func g() -> Int { n } } } }  // ! instance member 'n' cannot be used on type 'main.E162'
enum E163 { case `self`, b }
func e163(_ e: E163) -> Int { switch e { case .self: return 1 } }  // ! switch must be exhaustive: add missing case '.b'
struct A130 { var g: () -> Int = { let fd = 1
    func create(_ r: Int) -> Int { r + fd + wrong1 }  // ! cannot find 'wrong1' in scope
    let r = create(2); return create(r) } }
func d130(_ f: () -> Int = { let fd = 1
    func create(_ r: Int) -> Int { r + fd + wrong2 }  // ! cannot find 'wrong2' in scope
    let r = create(2); return create(r) }) -> Int { f() }
struct T130 { subscript(_ i: Int, _ f: () -> Int = { let k = 1
    func up(_ r: Int) -> Int { r + k + wrong3 }  // ! cannot find 'wrong3' in scope
    let r = up(1); return r }) -> Int { f() }
  subscript(_ i: String, _ n: Int = wrong4) -> Int { n } }  // ! cannot find 'wrong4' in scope
func l130() -> Int { lazy var y: Int = { let k = 1
    func up(_ r: Int) -> Int { r + k + wrong5 }  // ! cannot find 'wrong5' in scope
    let r = up(1); return r }()
  return y }

// Closures in closures whose values are `if` and `switch`: branches that don't fit.
func give170<R>(_ f: () -> R) -> R { f() }
func run170(_ f: () -> Void) { f() }
func any170(_ a: Any) {}
func e170(_ b: Bool) { run170 { let f = give170 { if b { 1 } else { 2.5 } }; _ = f * 2 } }  // ! this expression has no valid type
func e171(_ b: Bool, _ x: Int) { run170 { let v = if b { give170 { switch x { case 0: UInt8(1); default: 2 } } } else { 3 as UInt8 }; _ = v } }  // ! this expression has no valid type
func e172(_ b: Bool, _ x: Int) { let c = { let f: String = give170 { switch x { case 1: "a"; default: 2 } }; _ = f }; c() }  // ! this expression has no valid type
func e173(_ b: Bool, _ x: Int) { run170 { run170 { let f: Int = give170 { if b { 1 } else { "a" } }; _ = f } } }  // ! this expression has no valid type
func e174(_ b: Bool, _ x: Int) { let c = { let f = give170 { if b { "a" } else { wrong6 } }; _ = f }; c() }  // ! cannot find 'wrong6' in scope
func e175(_ b: Bool) { run170 { let f = give170 { () -> Int in if b { 1 } else { 2.5 } }; _ = f } }  // ! this expression has no valid type

// Literals that need a type: the outermost ones. Keys that can only be `AnyHashable`: all.
func e180(_ b: Bool, _ x: Int) { if b { [] } else { [x] } }  // ! empty collection literal requires an explicit type
func e181() throws { let x = try []; let y = ([]); _ = (x, y) }  // ! empty collection literal requires an explicit type | empty collection literal requires an explicit type
func e182() { let x = [1, "a"]; _ = x }  // ! heterogeneous collection literal could only be inferred to '[Any]'; add explicit type annotation if this is intentional
func e183() { let c = { func g() { let y = []; _ = y }; g() }; c() }  // ! empty collection literal requires an explicit type
func e184() { switch [] { case _: break } }  // ! empty collection literal requires an explicit type
func e185() { let x = [1: 2, 3: "a"]; _ = x }  // ! heterogeneous collection literal could only be inferred to '[Swift.Int : Any]'; add explicit type annotation if this is intentional
func e186(_ b: Bool) { run170 { if b { [:] } else { _ = 1 } } }  // ! conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable
func e187() { let d = { [:] }; _ = d }  // ! conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable
func e188() { _ = [:] }  // ! conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable
func e189() { any170([:]) }  // ! conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable
func e190(_ b: Bool, _ x: Int) { let d = { switch x { case 0: [1: x]; default: [:] } }; _ = d() }  // ! conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable
let e191 = []  // ! empty collection literal requires an explicit type
struct E192 { var a = []; lazy var b = [] }  // ! empty collection literal requires an explicit type | empty collection literal requires an explicit type
// Attributes that aren't the language's own. swiftc has the first two kinds; ignoring them
// would give another program.
@propertyWrapper struct Twice200 { var wrappedValue: Int { get { 1 } set { } }; init(wrappedValue: Int) { } }
@resultBuilder struct Build200 { static func buildBlock(_ a: Int...) -> Int { 1 } }
struct Plain200 { }
struct E200 { @Twice200 var x = 5 }  // ! property wrappers are not supported
func e201() { @Twice200 var q = 3; q += 1 }  // ! property wrappers are not supported
func e202(@Twice200 _ x: Int) { }  // ! property wrappers are not supported
@Build200 func e203() -> Int { 1 }  // ! result builders are not supported
func e204(@Build200 _ x: () -> Int) { }  // ! result builders are not supported
struct E205 { @Plain200 var z = 1; @Unknown200 var w = 2 }  // ! 'Plain200' cannot be used as an attribute | unknown attribute 'Unknown200'
@Unknown201 func e206() { }  // ! unknown attribute 'Unknown201'
func e207() { let f: (Int) -> Int = { @Unknown202 x in x }; _ = f(1) }  // ! unknown attribute 'Unknown202'
func e208(_ f: @Unknown203 () -> Void) { }  // ! unknown attribute 'Unknown203'
@Swift.Unknown204 func e209() { }  // ! unknown attribute 'Swift.Unknown204'

// `catch where` catches only some; what it says is checked.
enum E210: Error { case a, b(Int) }
func t210(_ n: Int) throws(E210) -> Int { if n > 0 { throw .b(n) }; return n }
func e211(_ n: Int) { do { _ = try t210(n) } catch where n > 3 { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func e212(_ n: Int) { let c: () -> Void = { do { _ = try t210(n) } catch where n > 3 { } }; c() }  // ! cannot convert value of type '() throws -> ()' to specified type '() -> ()'
func e213(_ n: Int) { do { _ = try t210(n) } catch where wrong8 { } catch { } }  // ! cannot find 'wrong8' in scope
func e214(_ n: Int) { do { _ = try t210(n) } catch where n { } catch { } }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'

// A closure with several parameters for a function of one tuple, or with none for one of a
// Void: only as an argument.
func e220() { let f: ((Int, Int)) -> Int = { a, b in a }; _ = f }  // ! contextual closure type '((Swift.Int, Swift.Int)) -> Swift.Int' expects 1 argument, but 2 were used in closure body
func e221() -> ((Int, Int)) -> Int { { a, b in a } }  // ! contextual closure type '((Swift.Int, Swift.Int)) -> Swift.Int' expects 1 argument, but 2 were used in closure body
func e222() -> ((Int, Int)) -> Int { return { $0 + $1 } }  // ! contextual closure type '((Swift.Int, Swift.Int)) -> Swift.Int' expects 1 argument, but 2 were used in closure body
struct E223 { var f: ((Int, Int)) -> Int }
func e224() { var g = E223 { a, b in a }; g.f = { a, b in b } }  // ! cannot assign value of type '(_, _) -> _' to type '((Swift.Int, Swift.Int)) -> Swift.Int'
func e225(_ b: Bool, _ x: @escaping (Int, Int) -> Int) { let f = b ? x : { (p: (Int, Int)) in 1 }; _ = f }  // ! result values in '? :' expression have mismatching types '(Swift.Int, Swift.Int) -> Swift.Int' and '((Swift.Int, Swift.Int)) -> Swift.Int'
func e226(_ x: @escaping (Int, Int) -> Int) { let f = x as ((Int, Int)) -> Int; _ = f }  // ! failed to produce a type for this expression
func e227(_ x: @escaping (Int, Int) -> Int) { let f: [((Int, Int)) -> Int] = [x]; _ = f }  // ! cannot convert value of type '[(Swift.Int, Swift.Int) -> Swift.Int]' to specified type '[((Swift.Int, Swift.Int)) -> Swift.Int]'
func e228(_ f: [((Int, Int)) -> Int]) { e228([{ a, b in a }]) }  // ! no way to call this with arguments of type ([(_, _) -> _])
func e229(_ f: (((Int, Int)) -> Int, Int)) { e229(({ a, b in a }, 1)) }  // ! no way to call this with arguments of type (((_, _) -> _, Swift.Int))
func e230(_ f: () -> ((Int, Int)) -> Int) { e230 { { a, b in a } } }  // ! no way to call this with arguments of type (() -> (_, _) -> _)
func e231() { let f: (Void) -> Int = { 1 }; _ = f(()) }  // ! contextual closure type '(()) -> Swift.Int' expects 1 argument, but 0 were used in closure body
func e232(_ f: (Int) -> Int) { e232 { 1 } }  // ! no way to call this with arguments of type (() -> Swift.Int)
func e233(_ f: ((), ()) -> Int) { e233 { 1 } }  // ! no way to call this with arguments of type (() -> Swift.Int)

// Legal in Swift and not done here: an error, never something else.
@dynamicMemberLookup struct E240 { subscript(dynamicMember s: String) -> Int { 1 } }
func e241(_ x: E240) -> Int { x.anything }  // ! value of type 'main.E240' has no member 'anything'
@dynamicCallable struct E242 { func dynamicallyCall(withArguments a: [Int]) -> Int { 1 } }
func e243(_ x: E242) -> Int { x(1, 2) }  // ! cannot call value of non-function type 'main.E242'

// What takes an array takes a raw pointer to its elements as well as a typed one.
func t250(_ a: UnsafeRawPointer) -> Int { 1 }
func t250(_ a: UnsafePointer<UInt8>) -> Bool { true }
func e250(_ b: [UInt8]) { _ = t250(b) }  // ! ambiguous use of 't250(_:)'
func t251(_ a: UnsafeMutableRawPointer) -> Int { 1 }
func t251(_ a: UnsafeMutablePointer<Int>) -> Bool { true }
func e251(_ b: inout [Int], _ n: inout Int) { _ = t251(&b); _ = t251(&n) }  // ! ambiguous use of 't251(_:)' | ambiguous use of 't251(_:)'
struct E252: ExpressibleByIntegerLiteral { init(integerLiteral e: Int) {} }
func t252(_ a: E252) -> Int { 1 }
func t252(_ a: Double) -> Bool { true }
func e252() { _ = t252(1) }  // ! ambiguous use of 't252(_:)'
func t253(_ a: Int) -> Int! { a }
func t253(_ a: String) -> Int { 1 }
func e253() { let _: String = t253(1) }  // ! cannot convert value of type 'Swift.Int?' to specified type 'Swift.String'

struct E260 { var a: Int, b: Int { 1 } }  // ! 'var' declarations with multiple variables cannot have explicit getters/setters
struct E261 { var a: Int { 1 }, b: Int }  // ! 'var' declarations with multiple variables cannot have explicit getters/setters
class E262 { var a = 1, b = 2 { didSet { } } }  // ! 'var' declarations with multiple variables cannot have explicit getters/setters
var e263 = 1, e264: Int { 1 }  // ! 'var' declarations with multiple variables cannot have explicit getters/setters
func e265() { var a: Int { 1 }, b = 2; b = a }  // ! 'var' declarations with multiple variables cannot have explicit getters/setters
protocol E266 { var a: Int { get }, b: Int { get } }  // ! 'var' declarations with multiple variables cannot have explicit getters/setters
struct E267 { var (a, b): (Int, Int) { didSet { } } }  // ! getter/setter can only be defined for a single variable

// What a function that gives `T!` gives is only a `T` where it is called.
func t270(_ a: Int) -> Int! { a }
struct T270 { func m(_ a: Int) -> Int! { a } }
func e270() { let _: (Int) -> Int = t270 }  // ! cannot convert value of type '(Swift.Int) -> Swift.Int?' to specified type '(Swift.Int) -> Swift.Int'
func e271(_ s: T270) { let _: (Int) -> Int = s.m }  // ! cannot convert value of type '(Swift.Int) -> Swift.Int?' to specified type '(Swift.Int) -> Swift.Int'
func e272() { let _: [Int] = [1].map(t270) }  // ! cannot convert value of type '[Swift.Int?]' to specified type '[Swift.Int]'
// `&` that isn't an argument.
struct T280 { subscript(_ i: Int) -> Int { i }; init(_ a: Int) {} }
func t281(_ x: inout Int, _ p: UnsafePointer<Int>) {}
func e280() { var x = 1; let y = &x; _ = y }  // ! '&' may only be used to pass an argument to an inout parameter
func e281() { var x = 1; t281(&x, &x); t281((&x), &x) }  // ! '&' may only be used to pass an argument to an inout parameter
func e282() { var x = 1; let y = [&x]; let z = (&x, 1); _ = (y, z) }  // ! '&' may only be used to pass an argument to an inout parameter | '&' may only be used to pass an argument to an inout parameter
func e283() -> Int { var x = 1; x = &x; x += &x; return &x }  // ! '&' may only be used to pass an argument to an inout parameter | '&' may only be used to pass an argument to an inout parameter | operator '+=' cannot be applied to operands of type 'Swift.Int' and 'Swift.Int'
func e284() { var x = 1; _ = { &x }; _ = T280(1)[&x]; _ = (&x).description; _ = &x as Int }  // ! '&' may only be used to pass an argument to an inout parameter | '&' may only be used to pass an argument to an inout parameter | '&' may only be used to pass an argument to an inout parameter | an inout argument cannot be passed to a subscript

// `fallthrough` into nothing, out of what it can't leave, and into other variables.
enum E290 { case a(Int), b(Int), c(String), d }
func e290(_ x: Int) { switch x { case 1: defer { fallthrough }; default: break } }  // ! 'fallthrough' is only allowed inside a switch
func e291(_ x: Int) { switch x { case 1: let f = { fallthrough }; f(); default: break } }  // ! 'fallthrough' is only allowed inside a switch
func e292(_ x: Int) { switch x { case 1: func g() { fallthrough }; g(); default: break } }  // ! 'fallthrough' is only allowed inside a switch
func e293(_ x: E290) { switch x { case .a(let i): fallthrough; case .c(let i): _ = i; default: break } }  // ! pattern variable bound to type 'Swift.Int', fallthrough case bound to type 'Swift.String'
func e294(_ x: E290) { switch x { case .a(let i): _ = i; fallthrough; case .b(let j): _ = j; default: break } }  // ! 'fallthrough' from a case which doesn't bind variable 'j'
func e295(_ x: Int, _ y: Int) { switch x { case 1: switch y { case 1: fallthrough; default: break }; case 2: switch y { default: fallthrough }; default: break } }  // ! 'fallthrough' without a following 'case' or 'default' block
func e296(_ x: E290) { let f = { switch x { case .a(let i): _ = i; fallthrough; case .c(let i): _ = i; default: break } }; f() }  // ! pattern variable bound to type 'Swift.Int', fallthrough case bound to type 'Swift.String'
func e297(_ x: Int) { fallthrough }  // ! 'fallthrough' is only allowed inside a switch
func e298() { for i in 0..<3 { let f = { if i > 1 { break } }; f() }; while true { let f = { continue }; f() } }  // ! 'continue' is only allowed inside a loop | unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func e299() { l: while true { [1].forEach { _ in break l } } }  // ! cannot find label 'l' in scope

// What is left over: functions that aren't called, closures, names of types.
final class E300 { init() {}; required init(_ a: Int) {}; func h() {} }
struct T300 { func h() -> Int { 1 }; var v: () -> Void = {} }
func t300() -> Int { 1 }
func e300() { t300 }  // ! function is unused
func e301() { { 1 } }  // ! closure expression is unused
func e302(_ s: T300, _ f: (Int) -> Int) { s.h; s.v; f; f(1); T300.h; E300.h }  // ! function is unused | function is unused | function is unused | function is unused | function is unused
func e303(_ b: Bool) { if b { t300 } else { { t300() } }; for _ in 0..<1 { (t300) }; _ = { t300; t300() } as () -> Void }  // ! closure expression is unused | function is unused | function is unused | function is unused
func e304() { _ = E300; E300; Int; print(Int) }  // ! expected member name or initializer call after type name | expected member name or initializer call after type name | expected member name or initializer call after type name | expected member name or initializer call after type name | no way to call this with arguments of type (Swift.Int.Type)
func e305() -> Any.Type { [Int] }  // ! expected member name or initializer call after type name
// Cases after `default`; a name that isn't there.
func e306(_ x: Int) { switch x { case 1: break; default: break; case 2: break; case 3: break } }  // ! additional 'case' blocks cannot appear after the 'default' block of a 'switch'
func e307(_ x: Int) { switch x { default: break; default: break } }  // ! additional 'case' blocks cannot appear after the 'default' block of a 'switch'
func e308() { if let nothing308 { } }  // ! cannot find 'nothing308' in scope

// `self` left out in closures that can outlive the call, with `[weak self]` and without.
final class E310 { var on: ((Int) -> Void)?; var k = 3; func m(_ n: Int) {}; var o: E310?; init() {}
 func a() { on = { [weak self] n in k += n } }  // ! reference to property 'k' in closure requires explicit use of 'self' to make capture semantics explicit
 func b() { on = { [weak self] n in m(n) } }  // ! call to method 'm' in closure requires explicit use of 'self' to make capture semantics explicit
 func c() { on = { n in m(n) } }  // ! call to method 'm' in closure requires explicit use of 'self' to make capture semantics explicit
 func d() { on = { [weak self] n in guard let self else { return }; self.on = { n in m(n) } } }  // ! call to method 'm' in closure requires explicit use of 'self' to make capture semantics explicit
 func e() { on = { [weak self] n in if let self { }; m(n) } }  // ! call to method 'm' in closure requires explicit use of 'self' to make capture semantics explicit
 func f() { on = { [weak self] n in guard let s = self else { return }; m(n); _ = s } }  // ! call to method 'm' in closure requires explicit use of 'self' to make capture semantics explicit
 func g(_ x: E310?) { on = { n in guard let self = x else { return }; m(n) } }  // ! call to method 'm' in closure requires explicit use of 'self' to make capture semantics explicit
 func h() { on = { [weak self] n in guard let self = self?.o else { return }; m(n) } }  // ! call to method 'm' in closure requires explicit use of 'self' to make capture semantics explicit
 func i() { on = { [weak self] n in guard let self else { m(n); return } } }  // ! call to method 'm' in closure requires explicit use of 'self' to make capture semantics explicit
 func j() { [1].forEach { [weak self] n in m(n) } }
 func l() { on = { [self = o] n in m(n) } }  // ! call to method 'm' in closure requires explicit use of 'self' to make capture semantics explicit
 func q() { on = { [self = o!] n in m(n) } }  // ! call to method 'm' in closure requires explicit use of 'self' to make capture semantics explicit
 func r() { on = { [weak o] n in m(n) } }  // ! call to method 'm' in closure requires explicit use of 'self' to make capture semantics explicit
}
// What becomes a C function, chains that end in `?`, and what has nothing in common.
protocol CfP { }
class CfC { var up: CfC? }
struct CfS { func m(_ i: Int) -> Int { i }; static func s(_ i: Int) -> Int { i } }
func cfG<T>(_ t: T) -> T { t }
func cfQ<T>(_ x: T?, _ y: T) { }
func cf1(_ f: @escaping (Int) -> Int) { let g: @convention(c) (Int) -> Int = f; _ = g }  // ! a C function pointer can only be formed from a reference to a 'func' or a literal closure
func cf2(_ f: @escaping (Int) -> Int, _ c: @escaping @convention(c) (Int) -> Int) { _ = [c, f] }  // ! a C function pointer can only be formed from a reference to a 'func' or a literal closure
func cf3() { func l(_ i: Int) -> Int { i }; let g: @convention(c) (Int) -> Int = l; let h: @convention(c) (Int) -> Int = (l); let k: @convention(c) (Int) -> Int = { $0 }; _ = g; _ = h; _ = k }
func cf4(_ b: Bool) { let g: @convention(c) (Int) -> Int = b ? { $0 } : { $0 + 1 }; _ = g }
func cf5(_ s: CfS) { let g: @convention(c) (Int) -> Int = s.m; _ = g }  // ! a C function pointer can only be formed from a reference to a 'func' or a literal closure
func cf6() { let g: @convention(c) (Int) -> Int = CfS.s; _ = g }  // ! a C function pointer can only be formed from a reference to a 'func' or a literal closure
func cf7() { let g: @convention(c) (Int) -> Int = cfG; _ = g }  // ! a C function pointer cannot be formed from a reference to a generic function
func cf8(_ b: Bool, _ c: @escaping @convention(c) (Int) -> Int, _ f: (Int) -> Int) { _ = b ? c : f }  // ! a C function pointer can only be formed from a reference to a 'func' or a literal closure
func cf9() { let r: () -> (() -> Void) = { CfS.init }; _ = r }  // ! cannot convert value of type '() -> () -> main.CfS' to specified type '() -> () -> ()'
func cf10(_ c: CfC?) { let r: Any? = c?.self; _ = r }  // ! '?' must be followed by a call, member lookup, or subscript
func cf11(_ c: CfC?) { let r = c?.self; _ = r }  // ! optional chain has no effect, expression already produces 'main.CfC?'
func cf12(_ c: inout CfC?) { _ = c?; c? = CfC() }  // ! optional chain has no effect, expression already produces 'main.CfC?'
func cf13(_ c: CfC?) { _ = c?.self.up; _ = c?.up.self }
func cf14(_ a: [Int], _ c: CfC) { cfQ(a, [c]) }  // ! no way to call this with arguments of type ([Swift.Int], [main.CfC])
func cf15(_ b: any CfP) { _ = [b, .init()] }  // ! this expression has no valid type
// `.self` of a place, thrown types of closures in closures, local functions that hide others.
struct OwnP { var a = 1; let c = 1; mutating func t() { } }
func ownc1(_ p: OwnP) { p.a.self = 1 }  // ! cannot assign to property: 'p' is a 'let' constant
func ownc2(_ p: OwnP) { p.self.a = 1 }  // ! cannot assign to property: 'p' is a 'let' constant
func ownc3(_ p: OwnP) { var q = p; q.c.self = 1; q.self.c = 1; q.self.t(); p.self.t() }  // ! cannot assign to property: 'c' is a 'let' constant | cannot assign to property: 'c' is a 'let' constant | cannot use mutating member on immutable value: 'p' is a 'let' constant
func ownc4(_ i: Int) { i.self = 2; i.self += 1; Int.self = Int.self }  // ! cannot assign to property: 'i' is a 'let' constant | cannot assign value of type 'Swift.Int.Type' to type 'Swift.Int.Type' | left side of mutating operator isn't mutable: 'i' is a 'let' constant
enum ThrF: Error { case a }
func thrth(_ i: Int) throws(ThrF) -> Int { i }
func thra1(_ u: Int) { let g = { (p1: Int) -> (Int) throws(ThrF) -> Int in { p2 in try thrth(u) } }; _ = g }  // ! this expression has no valid type
func thra2(_ u: Int) { let g = { (p1: Int) -> (Int) throws(ThrF) -> Int in { p2 throws(ThrF) in try thrth(u) } }; _ = g }
func thra3(_ u: Int) { let g = { (p1: Int) -> (Int) throws(ThrF) -> Int in return { p2 in try thrth(u) } }; _ = g }  // ! this expression has no valid type
func thra4(_ u: Int) -> (Int) throws(ThrF) -> (Int) throws(ThrF) -> Int { return { p1 in { p2 in try thrth(u) } } }  // ! cannot convert value of type '(<<error type>>) -> (<<error type>>) throws -> Swift.Int' to return type '(Swift.Int) throws(main.ThrF) -> (Swift.Int) throws(main.ThrF) -> Swift.Int'
func hidc1(_ u: Int) { func h() -> Int { 1 }; func h(_ i: Int) -> Int { i }; _ = h(); _ = h(1); do { _ = h(1); func h(_ s: String) -> Int { 2 }; _ = h("a") } }  // ! no way to call this with arguments of type (Swift.Int)
func hidc3(_ u: Int) { func h(_ i: Int) -> Int { 1 }; if u == 1 { func h() -> Int { 2 }; _ = h(1) } }  // ! no way to call this with arguments of type (Swift.Int)
func hidc4(_ u: Int) { func h(_ i: Int) -> Int { 1 }; func g() { func h() -> Int { 2 }; _ = h(1) } }  // ! no way to call this with arguments of type (Swift.Int)
struct OwnV { let b: Int; init() { self.self.b = 1 } }  // ! cannot assign to property: 'b' is a 'let' constant
class OwnK { let l: Int; init() { self.self.l = 1 } }  // ! cannot assign to property: 'l' is a 'let' constant
// Existentials with arguments: what the source doesn't say, or says otherwise.
protocol Conv<From, To> { associatedtype From; associatedtype To; func go(_ f: From) -> To }
protocol ConvMore<From>: Conv { }
class ConvK<T> { }
func convs1(_ x: any Conv<String, Int>) { let c: any Conv<Int, Int> = x; _ = c }  // ! cannot convert value of type 'any main.Conv<Self.From == Swift.String, Self.To == Swift.Int>' to specified type 'any main.Conv<Self.From == Swift.Int, Self.To == Swift.Int>'
func convs2(_ x: any Conv) { let c: any Conv<Int, Int> = x; _ = c }  // ! cannot convert value of type 'main.Conv' to specified type 'any main.Conv<Self.From == Swift.Int, Self.To == Swift.Int>'
func convs3(_ x: any Collection<Int>) { let c: any Sequence<String> = x; _ = c }  // ! cannot convert value of type 'any Swift.Collection<Self.Element == Swift.Int>' to specified type 'any Swift.Sequence<Self.Element == Swift.String>'
func convs4(_ x: any ConvMore<Int>) { let c: any Conv<Int, Int> = x; _ = c }  // ! cannot convert value of type 'any main.ConvMore<Self.From == Swift.Int>' to specified type 'any main.Conv<Self.From == Swift.Int, Self.To == Swift.Int>'
func convs5(_ x: [any Conv<Int, Int>]) { let d: [any Conv<Int, String>] = x; _ = d }  // ! cannot convert value of type '[any main.Conv<Self.From == Swift.Int, Self.To == Swift.Int>]' to specified type '[any main.Conv<Self.From == Swift.Int, Self.To == Swift.String>]'
func convs6(_ x: any Conv<Int, Int>.Type) { let d: any Conv<Int, String>.Type = x; _ = d }  // ! cannot convert value of type 'any main.Conv<Self.From == Swift.Int, Self.To == Swift.Int>.Type' to specified type 'any main.Conv<Self.From == Swift.Int, Self.To == Swift.String>.Type'
func convs7(_ x: any ConvK<Int> & Conv<Int, Int>) { let d: any ConvK<Int> & Conv<Int, String> = x; _ = d }  // ! cannot convert value of type 'any main.ConvK<Swift.Int> & main.Conv<Self.From == Swift.Int, Self.To == Swift.Int>' to specified type 'any main.ConvK<Swift.Int> & main.Conv<Self.From == Swift.Int, Self.To == Swift.String>'
func convs8(_ x: any Conv<Int, Int>) -> any Conv<String, Int> { x }  // ! cannot convert value of type 'any main.Conv<Self.From == Swift.Int, Self.To == Swift.Int>' to return type 'any main.Conv<Self.From == Swift.String, Self.To == Swift.Int>'
func convs9(_ g: @escaping (any Conv<Int, Int>) -> Void) { let d: (any Conv) -> Void = g; _ = d }  // ! cannot convert value of type '(any main.Conv<Self.From == Swift.Int, Self.To == Swift.Int>) -> ()' to specified type '(main.Conv) -> ()'
func convt1(_ x: any Conv<Int, Int>, _ y: any Conv<Int, String>) { _ = [x, y] }
func convt2(_ x: (any Conv).Type) { let d: any Conv.Type = x; _ = d }  // ! cannot convert value of type 'main.Conv.Protocol' to specified type 'main.Conv.Type'
func convt3(_ x: (any Conv<Int, Int>)?) { let d: (any Conv<Int, String>)? = x; _ = d }  // ! cannot convert value of type 'any main.Conv<Self.From == Swift.Int, Self.To == Swift.Int>?' to specified type 'any main.Conv<Self.From == Swift.Int, Self.To == Swift.String>?'
func convt4(_ b: Bool, _ f: @escaping (any Conv<Int, Int>) -> Void, _ g: @escaping (any Conv) -> Void) { _ = b ? f : g }  // ! result values in '? :' expression have mismatching types '(any main.Conv<Self.From == Swift.Int, Self.To == Swift.Int>) -> ()' and '(main.Conv) -> ()'
enum CtcE2: Error { case a }
func ctch5() throws(CtcE2) { do { throw CtcE2.a } catch { throw error } }  // ! cannot convert value of type 'Swift.Error' to thrown error type 'main.CtcE2'
func ctcg2(_ f: () throws(CtcE2) -> Void) throws(CtcE2) { do { try f(); throw CtcE2.a } catch { throw error } }  // ! cannot convert value of type 'Swift.Error' to thrown error type 'main.CtcE2'
func lbw1(_ xs: [(a: Int, b: Int)]) { for case let (x: p, y: q) in xs { _ = (p, q) } }  // ! pattern cannot match values of type '(a: Swift.Int, b: Swift.Int)'
func lbw2(_ xs: [(a: Int, b: Int)]) { for case (x: _, y: let q) in xs { _ = q } }  // ! pattern cannot match values of type '(a: Swift.Int, b: Swift.Int)'
func lbw3(_ xs: [(a: Int, b: Int)]) { for (x: p, y: q) in xs { _ = (p, q) } }  // ! pattern cannot match values of type '(a: Swift.Int, b: Swift.Int)'
func lbw4(_ xs: [(a: Int, b: Int)?]) { for case let (x: p, y: q)? in xs { _ = (p, q) } }  // ! pattern cannot match values of type '(a: Swift.Int, b: Swift.Int)'
func lbw5(_ x: (a: Int, b: Int)?) { if case let (x: p, y: q)? = x { _ = (p, q) } }  // ! pattern cannot match values of type '(a: Swift.Int, b: Swift.Int)?'
func lbw6(_ x: [(a: Int, (c: Int, d: Int))]) { for (a: p, (y: q, z: r)) in x { _ = (p, q, r) } }  // ! pattern cannot match values of type '(c: Swift.Int, d: Swift.Int)'
func nilw1() { let a: Int? = .some(nil!); _ = a }  // ! 'nil' literal cannot be force unwrapped
func nilw2(_ o: Int?) { let e: Int = o ?? nil!; _ = e }  // ! 'nil' literal cannot be force unwrapped
func nilw3() { let g: Int = [(nil)!][0]; _ = g }  // ! 'nil' literal cannot be force unwrapped

// The first of the two that say the element type of the outer array decides, and the arrays have only `Any` in common.
class EqA: Equatable { static func == (a: EqA, b: EqA) -> Bool { a === b } }
class EqB: EqA {}
final class EqC: EqB {}
func order1(_ a: [EqC], _ b: EqB, _ c: EqC) -> Int? { [a, [c, b]].firstIndex(of: a) }  // ! no way to call this with arguments of type ([main.EqC])
func order2(_ a: [EqC], _ b: EqB, _ c: EqC) -> Int? { [[c, b], a].firstIndex(of: a) }  // ! no way to call this with arguments of type ([main.EqC])
func order3(_ a: [EqC], _ b: EqB, _ c: EqC) -> Bool { [a, [b]].contains(a) }  // ! no way to call this with arguments of type ([main.EqC])
func order4(_ a: [EqC], _ b: EqB, _ c: EqC) -> Bool { [a, [b]].contains([b]) }  // ! no way to call this with arguments of type ([main.EqB])
// What the statements of a closure convert doesn't say which function is meant.
func inner1(_ f: (Int) -> Int?) -> Int { 1 }
func inner1(_ f: (Int) -> Int) -> String { "" }
func inner1u(_ b: Bool) { let r = inner1 { x in if b { return x }; return 1 }; _ = r }  // ! ambiguous use of 'inner1(_:)'
func inner2(_ f: (Int8) -> Int8?) -> Int { 1 }
func inner2(_ f: (Int) -> Any) -> String { "" }
func inner2u(_ b: Bool) { let r = inner2 { x in if b { return x }; return x }; _ = r }  // ! ambiguous use of 'inner2(_:)'
func inner3(_ f: (Int) -> Double) -> Int { 1 }
func inner3(_ f: (Int) -> Int?) -> String { "" }
func inner3u(_ b: Bool) { let r = inner3 { x in if b { return 1 }; return 2 }; _ = r }  // ! ambiguous use of 'inner3(_:)'
func inner4u(_ b: Bool) { let r = inner3 { x in let y: Any = 1; _ = y; return 2 }; _ = r }  // ! ambiguous use of 'inner3(_:)'
func inner5<T>(_ f: ([Int]?) throws -> T) rethrows -> Bool { true }
func inner5<T>(_ f: ([Double]) -> [T]) -> Int { 1 }
func inner5u(_ b: Bool, _ l: [Int?]) { let r: Any = inner5 { x in switch b { case true: l; default: [] } }; _ = r }  // ! ambiguous use of 'inner5(_:)'
func inner6(_ f: (Any) throws -> Any) rethrows -> Bool { true }
func inner6(_ f: (()?) throws -> ()) rethrows -> Int { 1 }
func inner6u(_ b: Bool) { let r = inner6 { x in if b { return }; _ = 1 }; _ = r }  // ! ambiguous use of 'inner6(_:)'
func literals<T>(_ a: T, _ b: T, _ g: () -> T) {}
func literals2<T>(_ a: T, _ b: (T, Int)) {}
func literals1u(_ l: [Int]) { literals([1, 2], ["a"]) { l } }  // ! no way to call this with arguments of type ([Swift.Int], [Swift.String], () -> [Swift.Int])
func literals2u(_ l: [Int]) { literals2(["a"], (l, 1)) }  // ! no way to call this with arguments of type ([Swift.String], ([Swift.Int], Swift.Int))
func literals3<T>(_ a: T, _ g: () -> T) {}
func literals3u(_ l: [String]) { literals3([1, 2]) { l } }  // ! no way to call this with arguments of type ([Swift.Int], () -> [Swift.String])
protocol OpenP { func over(_ x: Int) -> Self; func over(_ x: String) -> Self; func one() -> Self }
protocol OpenO {}
struct OpenK { init<T: OpenP>(_ x: T) {}; init<T: OpenO>(_ x: T) {} }
struct OpenI { init<T: OpenP>(_ x: T) {}; init(_ x: Int) {} }
func openH<T: OpenP>(_ x: T, _ f: (Int) -> Int = { $0 }, g: (Int) -> Int = { $0 }) {}
func openH<T: OpenO>(_ x: T, _ f: (Int) -> Int = { $0 }, g: (Int) -> Int = { $0 }) {}
func open1u(_ s: any OpenP) { _ = OpenK(s); _ = OpenK(s.one()); _ = OpenI(s.one()); openH(s.one()) { $0 } }
func open2u(_ s: any OpenP) { _ = OpenK(s.over(1)) }  // ! no way to call this with arguments of type (main.OpenP)
func open3u(_ s: any OpenP) { _ = OpenI(s.over(1)) }  // ! no way to call this with arguments of type (main.OpenP)
func open4u(_ s: any OpenP) { openH(s.over(1)) { $0 } }  // ! no way to call this with arguments of type (main.OpenP, (_) -> _)
func open5u(_ s: any BinaryFloatingPoint) { _ = Int(s); _ = Int(s.rounded(.up)) }  // ! no way to call this with arguments of type (Swift.BinaryFloatingPoint)
func inner1u(_ n: [String]) -> [String] { return n + ["\(n.count)", n.nope(1)] }  // ! value of type '[Swift.String]' has no member 'nope'
func inner2u(_ n: Int) -> [String] { ["\("\(n.nope)") \(n)"] }  // ! value of type 'Swift.Int' has no member 'nope'
func inner3u(_ n: Int) -> String { return "\(n) \(n + "a")" }  // ! operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func inner4u(_ n: Int) -> [String] { ["\(n, nope: 1)"] }  // ! this expression has no valid type
// What an expression pattern throws has to fit what is around the pattern, also in a `try!`.
struct CaughtE: Error {}
func caughtOwn() throws(CaughtE) -> Int { 1 }
func caughtAuto(_ x: @autoclosure () throws -> Int) -> Int { 1 }
func caught1u(_ x: Int) { if case try! throwing() = x { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func caught2u(_ x: Int?) { if case (try? caughtOwn()) = x { } }  // ! thrown expression type 'main.CaughtE' cannot be converted to error type 'Swift.Never'
func caught3u(_ x: Int) throws(CaughtE) { switch x { case try! throwing(): break; default: break } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'main.CaughtE'
func caught4u(_ x: Int) { for case { try! throwing() }() in [x] { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func caught5u(_ x: Int) { if case { do { throw CaughtE() } catch { return 1 } }() = x { } }  // ! thrown expression type 'main.CaughtE' cannot be converted to error type 'Swift.Never'
func caught6u(_ x: Int) { if case caughtAuto(try! throwing()) = x { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func caught7u(_ x: Int) throws { defer { if case try! throwing() = x { } } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func caught8u(_ x: Int) { do { if case try! throwing() = x { } } catch { } }
func caught9u(_ x: Int) throws { if case (try? caughtOwn()) = x { }; if case { try! throwing() }() = x { } }
func caught11u(_ x: Int) { if case { func f() throws { _ = try throwing() }; return 1 }() = x { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func caught12u(_ x: Int) { if case { struct L { var a: Int { get throws { try throwing() } } }; return 1 }() = x { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func caught13u(_ x: Int) { if case { func f() throws { func g() throws(CaughtE) { _ = try caughtOwn() } }; return 1 }() = x { } }  // ! thrown expression type 'main.CaughtE' cannot be converted to error type 'Swift.Never'
func caught14u(_ x: Int) throws { if case { func f() throws { _ = try throwing() }; return 1 }() = x { } }
func unseen1(_ x: Int, _ v: Int) { if case { (v: Int) -> Int in v }(1) = x { } }  // ! cannot find 'v' in scope: names that are declared inside a pattern aren't found there
func unseen2(_ x: Int) { if case { struct L { var a = 1; func f() -> Self { self } }; return L().a }() = x { } }  // ! cannot find 'L' in scope: names that are declared inside a pattern aren't found there
func unseen3(_ x: Int) { if case { func f(_ a: Int) -> Int { a }; return 1 }() = x { } }  // ! cannot find 'a' in scope: names that are declared inside a pattern aren't found there
func unseen4(_ x: Int, _ v: Int) { if case { $0 + v }(1) = x { let y = v; _ = { y }() } }
func caught10u(_ x: Int) { if case caughtAuto(try throwing()) = x { }; if (try! throwing()) == x { } }

// What the chain gives is an `Int`, however many `?` are wanted.
class Up1 { func maybe<U>(_ f: () -> U) -> U? { f() } }
func upw1(_ c: Up1?, _ oi: Int?) { let r: Int?? = c?.maybe { oi }; _ = r }  // ! 'Swift.Int' is not what this optional chain gives, without '?'
func upw2(_ c: Up1?) { let r: Int?? = c?.maybe { nil }; _ = r }  // ! 'Swift.Int' is not what this optional chain gives, without '?'
func upw3(_ c: Up1?, _ oi: Int?) -> Int?? { c?.maybe { oi } }  // ! 'Swift.Int' is not what this optional chain gives, without '?'

// A default argument inside a pattern: what it throws has to fit what is around the pattern, `try!` or not.
func dflt1u(_ x: Int) { if case { struct L { func f(a: Int = try! throwing()) -> Int { 1 } }; return 1 }() = x { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func dflt2u(_ x: Int) { if case { struct L { init(a: Int = (try? throwing()) ?? 1) { } }; return 1 }() = x { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func dflt3u(_ x: Int) { if case { struct L { subscript(a: Int = try! throwing()) -> Int { 1 } }; return 1 }() = x { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func dflt4u(_ x: Int) { if case { enum L { case a(b: Int = try! throwing()) }; return 1 }() = x { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func dflt5u(_ x: Int) { if case { struct L { func f(a: Int = { do { return try throwing() } catch { return 1 } }()) { } }; return 1 }() = x { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func dflt6u(_ x: Int) throws { if case { struct L { func f(a: Int = try! throwing()) -> Int { 1 } }; return 1 }() = x { } }
func dflt7u(_ x: Int) { do { if case { struct L { func f(a: Int = try! throwing()) -> Int { 1 } }; return 1 }() = x { } } catch { } }
func dflt8u(_ x: Int) { if case { struct L { func f(a: Int = { let v = 1; return v }()) { } }; return 1 }() = x { } }  // ! cannot find 'v' in scope: names that are declared inside a pattern aren't found there
// `self.init` is a statement, with `.self` too, and nothing else.
struct Dlg { init(_ a: [Int]) { }; init(b: Int) { self.init([1]).self }; init(c: Int) { (self.init([1])).self.self } }
struct Dlg2 { init(_ a: [Int]) { }; init(b: Int) { _ = self.init([1]).self } }  // ! initializer delegation ('self.init') cannot be nested in another expression
struct Dlg3 { init(_ a: [Int]) { }; init(b: Int) { self.init([1]).self as Void } }  // ! initializer delegation ('self.init') cannot be nested in another expression

// swiftc takes these: we have no parameter packs in expressions, in a call or by name.
func pack1<each T>(_ x: repeat each T) { }
func pack2() { pack1(1, "a") }  // ! parameter packs in expressions are not supported yet
func pack3() { let f: (Int, Int) -> Void = pack1; f(1, 2) }  // ! parameter packs in expressions are not supported yet
func pack4<each T>(_ x: repeat each T) -> (repeat each T) { (repeat each x) }  // ! parameter packs in expressions are not supported yet
struct Pack5<each T> { init(_ x: repeat each T) { }; func m<each U>(_ x: repeat each U) { }; subscript<each U>(_ x: repeat each U) -> Int { 1 } }
func pack6() { _ = Pack5(1, "a") }  // ! parameter packs in expressions are not supported yet
func pack7(_ p: Pack5<Int>) { p.m(1, 2) }  // ! parameter packs in expressions are not supported yet
func pack8(_ p: Pack5<Int>) -> Int { p[1, 2] }  // ! parameter packs in expressions are not supported yet
func pack9() { { (x: Int) in pack1(x) }(1) }  // ! parameter packs in expressions are not supported yet
