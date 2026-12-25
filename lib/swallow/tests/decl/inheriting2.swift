class A<T> { var t: T; init(_ t: T) { self.t = t }; init<U>(u: U, f: (U) -> T) { t = f(u) }; convenience init?(o: T?) { guard let o else { return nil }; self.init(o) }
    func m(_ v: Int) -> (T, Int) { (t, v) }; subscript(k: String) -> T { t }; class func make(_ t: T) -> Self { fatalError() }; var c: T { get { t } set { t = newValue } }
    func same(_ v: [T]) -> T? { v.first } }
class B<U>: A<[U]> { var u: U?; override func m(_ v: Int) -> ([U], Int) { let r = super.m(v); return (r.0 + r.0, v) }; override subscript(k: String) -> [U] { super[k] + (u.map { [$0] } ?? []) } }
class C: B<Int> { override var c: [Int] { get { super.c } set { super.c = newValue + [1] } }; override func same(_ v: [[Int]]) -> [Int]? { super.same(v) ?? [] } }
final class D: C { lazy var l = t.count; override var u: Int? { didSet { l += 1 } willSet { l = newValue ?? 0 } }; func esc() -> () -> [Int] { { super.c } }; func esc2() -> (Int) -> ([Int], Int) { super.m } }
func a1() { let c = C(u: "a") { [$0.count] }; let d = D([1]); _ = (c.t, d.m(2), d["k"], d.same([[1]])); let e = D(o: [1]); _ = e?.l }
func a2() { let b = B(u: 1, f: { [Double($0)] }); b.u = 1; _ = b.m(2).0.first; _ = B<String>(o: ["a"])?.u }
func a3(_ a: A<[Int]>) -> Int? { if let d = a as? D { return d.l }; switch a { case let c as C: return c.u; case is B<Int>: return 1; default: return nil } }
func a4() { let x: A = D([2]); let y = B<Int>.make([1]); let z: C = .make([1]); _ = (x, y, z, D.make); _ = [C([1]), D([2])].map(\.c) }
class E { required init<X: Equatable>(_ x: X) {}; func f(_ x: Int = 1, _ s: String = "a") {}; func g(_ f: @escaping (Int?) -> Void) {}; class var k: Int { 1 }; static let s = 2; var o: E? }
class F: E { override func f(_ x: Int = 2, _ s: String = "b") {}; override func g(_ h: @escaping (Int?) -> Void) {}; override class var k: Int { super.k + Self.s }; init() { super.init(1) }; required init<X: Equatable>(_ x: X) { super.init(x) }; func dyn() -> Self { type(of: self).init(3) } }
class G: F {}
func a5() { let f = F(); f.f(1); f.f(); f.f("a" == "b" ? 1 : 2, "c"); (f as E).f(); f.o?.o = G(); f.o?.o?.f(); _ = G().dyn().dyn(); _ = G("x"); _ = type(of: f).k; let t: E.Type = Bool.random() ? F.self : G.self; _ = t.init(1); _ = t.k }
protocol Named { var name: String { get }; init(name: String) }
extension Named { init() { self.init(name: "none") }; static func two() -> (Self, Self) { (Self(), .init(name: "b")) } }
class H: Named { let name: String; required init(name: String) { self.name = name }; init<S: Sequence>(_ s: S) where S.Element == Character { name = String(s) } }
class I: H { var extra = 1; override init<S: Sequence>(_ s: S) where S.Element == Character { super.init(s); extra = 2 }; required init(name: String) { super.init(name: name + "!") } }
class J: I { var more = [1: "a"] }
func a6() { let (a, b) = J.two(); _ = a.more; b.extra += 1; _ = J("abc"); _ = J(name: "x").name; _ = J(); let n: [any Named] = [H("a"), J()]; _ = n.map { type(of: $0).init(name: $0.name) } }
class K<T: Comparable>: H { var best: T?; func note(_ t: T...) { best = ([best].compactMap { $0 } + t).max() }; func or(_ other: T) -> T { best ?? other } }
class L: K<Double> { override func note(_ t: Double...) { super.note(t.reduce(0, +)); super.note() }; deinit { best = nil } }
func a7() { let l = L("ab"); l.note(1, 2); _ = l.or(3) + 1; let k: K<Double> = l; k.note(3); let g = K<Int>(name: "a"); g.note(1); _ = K<String>("abc").or("z"); _ = l === k || k !== l }
