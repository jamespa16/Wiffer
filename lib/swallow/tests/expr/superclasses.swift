// Superclasses that say `Self`, `T.self` of a class, closures for functions of `Self`, delegation through protocols.
func foo_a(_ f: (() -> Void) -> Void, _ b: () -> Void) { return withoutActuallyEscaping(b, do: f) }
func f2_a(_ f: ((() -> Void) -> Void)?) { g2_a(f) }
func g2_a(_ f: (((@escaping () -> Void) -> Void))?) { }
func f3_a(_ f: (() -> Void) -> Void) { g3_a(f) }
func g3_a(_ f: (@escaping () -> Void) -> Void) { }
func g4_a<T>(_ f: (@escaping () -> T) -> Void) { }
func f4_a(_ f: (() -> Int) -> Void) { g4_a(f) }
func g5_a<T, U>(_ f: (@escaping () -> T) -> U) -> U { fatalError() }
func f5_a(_ f: (() -> Int) -> Int) -> Int { g5_a(f) }
class ClassBase_b {}
class CD_b<T>: ClassBase_b {}
class CE_b<T>: CD_b<Int> {}
protocol CA_b { associatedtype A5: CD_b<Self>; associatedtype A7: CD_b<Self> & CA_b; associatedtype A8: CE_b<Self>; associatedtype B5 where B5 == Dictionary<String, A5>
 func method5() -> A5; func method7() -> A7; func method8() -> A8; func method12() -> B5; associatedtype B4 where B4 == [A7]; func method13() -> B4; var v: A5 { get }; subscript(_ i: Int) -> A8 { get } }
protocol CP_b<T> { associatedtype T; associatedtype U: CP_b<T>; func u() -> U; func t() -> T }
func a1_b(_ e: any CA_b) { let x = e.method5(); _ = x }
func a2_b(_ e: any CA_b) { let x = e.method7(); _ = x }
func a3_b(_ e: any CA_b) { let x = e.method8(); _ = x }
func a4_b(_ e: any CA_b) { let x = e.method12(); _ = x }
func a5_b(_ e: any CA_b) { let x = e.method13(); _ = x }
func a6_b(_ e: any CA_b) { let x = e.v; _ = x; let y = e[1]; _ = y }
func a7_b(_ e: any CP_b) { let x = e.u(); _ = x; _ = x.t() }
func a8_b(_ e: any CP_b<Int>) { let x = e.u(); _ = x; _ = x.t() }
class ClassBase_c { func cb() {} }
class CD_c<T>: ClassBase_c { var t: T { fatalError() }; func me() -> Self { self } }
protocol PS_c: CD_c<Self.A> { associatedtype A; func s() -> A }
protocol PT_c: CD_c<Int> { associatedtype A }
protocol CB_c { associatedtype A5: CD_c<Self>; func m5() -> A5 }
func a1_c<T: CB_c>(_ x: T) { let y = x.m5(); let t = y.t; _ = t; y.cb(); let z: ClassBase_c = y; _ = z; let w: CD_c<T> = y; _ = w }
func a2_c(_ x: some CB_c) { let y = x.m5(); let t = y.t; _ = t; y.cb(); let z: ClassBase_c = y; _ = z }
func mk_c() -> some CB_c { MK_c() }
class MA_c: CD_c<MK_c> {}
struct MK_c: CB_c { func m5() -> MA_c { MA_c() } }
func a3_c() { let y = mk_c().m5(); let t = y.t; _ = t; y.cb(); let z: ClassBase_c = y; _ = z; _ = y.me() }
func a4_c(_ x: any PT_c) { _ = x.t; x.cb(); let z: ClassBase_c = x; _ = z; let w: CD_c<Int> = x; _ = w; _ = x.me() }
func a6_c<V: CB_c>(_ u: V) { func f<T: CB_c>(_ t: T) { _ = t.m5().t }; f(u) }
func a7_c(_ e: any CB_c) { f7_c(e) }
func f7_c<T: CB_c>(_ t: T) { _ = t.m5().t }
class Generic_d<T, U, V> { func t() -> T { fatalError() }; func u() -> U { fatalError() } }
protocol P1_d { associatedtype X: Generic_d<Int, A1, B1>; associatedtype A1; associatedtype B1; func x() -> X }
protocol P2_d { associatedtype X: Generic_d<A2, String, B2>; associatedtype A2; associatedtype B2 }
func sameType_d<T>(_: T.Type, _: T.Type) {}
func tk_d<U>(_: Generic_d<Int, String, U>.Type) {}
func uni_d<T: P1_d & P2_d>(_ t: T) { sameType_d(T.A1.self, String.self); sameType_d(T.B1.self, T.B2.self); tk_d(T.X.self); let s: String = t.x().u(); _ = s; let g: Generic_d<Int, String, T.B1> = t.x(); _ = g }
func u2_d<T: P1_d>(_ t: T) where T.A1 == String { tk_d(T.X.self); _ = t.x().u() }
class G_e<T> {}
class H_e: G_e<Int> {}
func f1_e(_: G_e<Int>.Type) {}
func f2_e<U>(_: G_e<U>.Type) {}
func a1_e<T: G_e<Int>>(_ t: T) { f1_e(T.self); f2_e(T.self); f1_e(type(of: t)); f2_e(type(of: t)); f1_e(H_e.self); f2_e(H_e.self) }
func a2_e(_ t: some G_e<Int>) { f1_e(type(of: t)); f2_e(type(of: t)) }
public class C_f { init() {}; required init(r: ()) {}
  public func f() -> Self { return self }
  public func fo() -> Self? { return self }
  public var v: Self { return self }
  public subscript() -> Self { return self }
  public func g1() {}
  __consuming func cs() {}
  static func mk() -> Self { fatalError() } }
public protocol P_f { func g2() }
func a1_f(_ p: any P_f & C_f) { p.f().g1(); p.f().g2(); p.v.g1(); p.v.g2(); p[].g1(); p[].g2(); p.fo()?.g2() }
protocol PC_f: C_f {}
protocol PD_f: C_f { init(q: Int) }
func a2_f(_ p: any PC_f, _ t: any PC_f.Type, _ u: any (P_f & C_f).Type) { _ = p.f(); _ = t.init(r: ()); _ = t.mk(); _ = u.init(r: ()); _ = u.mk() }
func a3_f(_ t: any PD_f.Type) { _ = t.init(q: 1) }
class B1_f { func m1() -> Self { self }; func m2() -> Self { self }; var v: Self { self } }
class D1_f: B1_f { override func m2() -> Self { self }; func t() -> Self { _ = super.m2(); _ = super.m1(); return super.m2() } }
func gn_f<T>(arg: T) {}
func a4_f() { gn_f(arg: D1_f.m1); gn_f(arg: D1_f.m2); _ = type(of: D1_f.m1); _ = D1_f.m1(D1_f())(); let f = D1_f().m1; _ = f() }
func a5_f<T: D1_f>(_ t: T) { _ = t.m1(); _ = t.v; let f = t.m1; _ = f; _ = T.m1 }
func a6_f<T: C_f & P_f>(_ t: T, _ m: T.Type) { _ = t.f(); _ = m.mk(); _ = m.init(r: ()); _ = T(r: ()) }
protocol P_g {}
class Klass_g: P_g {}
extension P_g { static func crash(setup: ((Self) -> ())?) {}; func cr2(_ f: (Self) -> Void) {}; func cr3(_ f: @escaping (Self?) -> Void) {}; func cr4(_ g: ([Self]) -> Int) {}; func cr5(_ f: () -> Self) {} }
func a1_g(_ cls: P_g.Type) { cls.crash(setup: { (arg:  P_g) -> () in  }) }
func a2_g(_ cls: P_g.Type) { cls.crash(setup: { _ in }) }
func a3_g(_ p: any P_g) { p.cr2 { y in return } }
func a4_g(_ p: any P_g) { p.cr2 { (y: P_g) in } }
func a5_g(_ p: any P_g) { p.cr3({ _ in }) }
func a6_g(_ p: any P_g) { p.cr4({ $0.count }) }
func a7_g(_ p: any P_g, _ f: (P_g) -> Void) { p.cr2(f) }
func a8_g(_ p: any P_g, _ f: @escaping (P_g?) -> Void) { p.cr3(f) }
protocol Q_g { associatedtype A; func foo(_: (Self) -> Void); func ba(_ f: (A) -> Int, _ g: (A?) -> Void) }
func b1_g(_ q: any Q_g) { q.foo { y in return } }
func b2_g(_ q: any Q_g) { q.ba({ _ in 1 }, { x in }) }
func b3_g(_ q: any Q_g) { q.ba({ a in let b = a; _ = b; return 1 }, { x in }) }
protocol Group_h { static func +(_: Self, _: Self) -> Self; static prefix func -(_: Self) -> Self; static func -(_: Self, _: Self) -> Self }
extension Int: Group_h {}
func tb_h(_: (Int, Int) -> Int) {}
func tu_h(_: (Int) -> Int) {}
func a1_h() { tb_h(+) }
func a2_h() { tu_h(-) }
func a3_h() { tb_h(-) }
func a4_h(_ a: Int, _ b: Int) { _ = a + b; _ = -a; _ = a - b }
func gb_h<T: Group_h>(_: (T, T) -> T, _ t: T) {}
func a5_h() { gb_h(+, 1); gb_h(-, 2) }
func a6_h(_ a: Int) { let f: (Int) -> Int = (-); _ = f; let g: (Int, Int) -> Int = (-); _ = g }
class IC_i: ExpressibleByIntegerLiteral, ExpressibleByStringLiteral {
  required init(integerLiteral value: Int) { }
  required init(stringLiteral value: String) { } }
class ID_i: IC_i {}
protocol Q_i {}
extension ID_i: Q_i {}
struct W_i<U: ID_i> { var u: U = 5; static func m() -> U { "a" } }
func f1_i<T: IC_i>(_ n: T) { let k: T = 3; _ = k; let s: T = "x"; _ = s; let g: ID_i = 4; _ = g }
func f2_i<T: ID_i & Q_i>(_ n: T) { let k: T = 3; _ = k; _ = [1, 2] as [T] }
func f3_i() -> some IC_i { let a: ID_i = 4; return a }
class J_i<V>: ExpressibleByIntegerLiteral { required init(integerLiteral value: Int64) {} }
func f4_i<T: J_i<String>>(_ n: T) { let k: T = 3; _ = k }
struct S_j { var i: Int? = 1; func f() -> S_j { self }; func g() -> S_j? { self } }
postfix operator ++
extension Optional { @discardableResult static postfix func ++(_ x: inout Self) -> Self { x } }
postfix func ++(_ x: inout S_j) -> S_j { x }
extension Int { func g() -> Int? { self } }
postfix func ++(_ x: inout Int) -> Int { x }
var s_j: S_j? = S_j()
func a1_j() { _ = s_j?++.f() }
func a2_j(_ t: inout S_j) { _ = t.i!++.g() }
func a3_j(_ t: inout S_j?) { _ = t?.i?++ }
func a4_j(_ t: inout S_j?) { _ = t?++.g()?.f() }
struct S2_k { func f() {}; var i: S2_k? { nil }; func g() -> S2_k? { nil }; postfix static func +++(_ s: S2_k) -> S2_k { s }; prefix static func ---(_ s: S2_k) -> S2_k { s } }
postfix operator +++
prefix operator ---
func a1_k(_ s: S2_k?) { _ = s?+++.f() }
func a2_k(_ s: S2_k?) { _ = s?.i?+++ }
func a3_k(_ s: S2_k?) { _ = (s?.i?+++)?.g() }
func a4_k(_ s: S2_k?) { let x = s?+++; _ = x }
func a5_k(_ s: S2_k) { _ = s.i!+++.g()?.f() }
var g_l = 1
func a1_l(_ p: UnsafePointer<Int>, _ q: UnsafeMutablePointer<Int>) {
  _ = &g_l == p
}
func a2_l(_ p: UnsafePointer<Int>, _ q: UnsafeMutablePointer<Int>) {
  _ = p == &g_l
}
func a3_l(_ p: UnsafePointer<Int>, _ q: UnsafeMutablePointer<Int>) {
  _ = &g_l == q
}
func a4_l(_ p: UnsafePointer<Int>, _ q: UnsafeMutablePointer<Int>) {
  _ = q != &g_l
}
protocol R_m { associatedtype D }
struct R1_m: R_m { typealias D = Int }
protocol Q_m { typealias B = Self.C.D; associatedtype C: R_m }
struct Q1_m: Q_m { typealias C = R1_m }
func c4_m() -> Q1_m.B { 1 }
protocol Q2_m { associatedtype C: R_m; typealias B = Self.C.D }
struct Q3_m: Q2_m { typealias C = R1_m }
func c5_m() -> Q3_m.B { 1 }
func c6_m<T: Q_m>(_ t: T, _ b: T.B) -> T.C.D { b }
struct Q4_m: Q_m { typealias C = R1_m; func f() -> B { 1 } }
protocol R_n { associatedtype D }
struct R1_n: R_n { typealias D = Int }
protocol Q_n { typealias B = C.D; associatedtype C: R_n }
struct Q1_n: Q_n { typealias C = R1_n }
func c4_n() -> Q1_n.B { 1 }
func d1_o(_ b: Bool) { let f: (inout Int) -> Void = b ? { $0 += 1 } : { $0 -= 1 }; _ = f }
func d2_o(_ b: Bool) { let f: (inout Int) -> Void = b ? { $0 = 1 } : { $0 = 2 }; _ = f }
func d3_o(_ b: Bool) { let f: (inout Int) -> Void = b ? { (x: inout Int) in x += 1 } : { (x: inout Int) in x -= 1 }; _ = f }
func d4_o(_ b: Bool) { let f: ((inout Int) -> Void)? = b ? { $0 = 1 } : nil; _ = f }
func d4_p(_ b: Bool) { let f: ((inout Int) -> Void)?; f = b ? { $0 += 1 } : nil; _ = f; var g: ((inout Int) -> Void)?; g = b ? nil : { $0 = 2 }; _ = g }
func d5_o(_ b: Bool) { let f: ((Int) -> Int)? = b ? { $0 + 1 } : nil; _ = f }
func d6_o(_ b: Bool, _ g: (inout Int) -> Void) { }
func d7_o(_ b: Bool) { d6_o(b, b ? { $0 += 1 } : { _ in }) }
