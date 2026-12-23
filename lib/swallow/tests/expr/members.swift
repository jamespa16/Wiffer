// Members of classes, protocols with a class bound and existentials.

// MARK: h
struct PtH: Hashable { var x = 1 }
enum EnH { case a, b }
func aH(_ b: Bool) -> Int { b.hashValue }
func bH(_ b: Int) -> Int { b.hashValue }
func cH(_ b: PtH) -> Int { b.hashValue }
func dH(_ b: EnH) -> Int { b.hashValue }
func eH(_ b: String) -> Int { b.hashValue }
func fH<T: Hashable>(_ b: T) -> Int { b.hashValue }

// MARK: k1
protocol ValK1: AnyObject, CustomStringConvertible { var ty: Int { get }; func same(_ o: any ValK1) -> Bool }
extension ValK1 { var isBig: Bool { ty > 3 }; func twice() -> Int { ty * 2 }; var description: String { "v" }; func me() -> any ValK1 { self }; func with(_ c: some CtxK1) -> Int { c.n + ty }; var count: Int { get { ty } set { } } }
protocol CtxK1 { var n: Int { get }; func log(_ s: String) }
protocol MutCtxK1: CtxK1 { mutating func bump() }
extension MutCtxK1 { func rem(_ v: any ValK1) -> Int { v.ty + n }; func gen<T>(_ t: T) -> T { t } }
class BaseK1: ValK1 { var ty = 1; func same(_ o: any ValK1) -> Bool { o === self } }
final class OneK1: BaseK1 { func one() -> Int { 1 } }
struct MK1: MutCtxK1 { var n = 0; func log(_ s: String) {}; mutating func bump() { n += 1 } }
func aK1(_ v: any ValK1) -> Int { v.ty + (v.isBig ? 1 : 0) + v.twice() + v.description.utf8.count + v.me().ty }
func bK1(_ v: any ValK1, _ c: any MutCtxK1) -> Int { c.rem(v) + c.n + v.with(MK1()) + c.gen(3) }
func cK1(_ v: any ValK1) -> Bool { v.same(v) && v is OneK1 }
func dK1(_ c: inout any MutCtxK1) { c.bump(); c.log("x") }
func eK1(_ c: any MutCtxK1) -> Int { upK1(c) + some1K1(c) + some2K1(c, OneK1()) }
func upK1(_ c: any CtxK1) -> Int { c.n }
func some1K1(_ c: some CtxK1) -> Int { c.n }
func some2K1<C: MutCtxK1, V: ValK1>(_ c: C, _ v: V) -> Int { c.n + v.ty }
func fK1(_ v: any ValK1) -> Int { switch v { case let o as OneK1: return o.one(); case is BaseK1: return 2; default: return 3 } }
func gK1(_ v: any ValK1) -> [any ValK1] { [v, OneK1(), v.me()] }
func hK1(_ l: [any ValK1]) -> Int { l.reduce(0) { $0 + $1.ty } + l.filter { $0.isBig }.count + (l.first?.twice() ?? 0) }
func iK1(_ v: any ValK1) -> Int { if let o = v as? OneK1 { return o.one() + o.isBig.hashValue }; return (v as! BaseK1).ty }
func jK1(_ v: any ValK1 & BaseK1) -> Int { v.ty + v.twice() }
struct HolderK1 { let v: any ValK1; var c: any MutCtxK1; var both: Int { v.ty }; mutating func go() { c.bump(); c = MK1(); c.n.log() } }
extension Int { func log() {} }

// MARK: k9
class InsK9 { func a() -> Int { 1 } }
class SuK9: InsK9 {}
struct OpK9 { var i: InsK9; func `as`<T: InsK9>(_ t: T.Type) -> T? { i as? T } }
extension Sequence where Element == OpK9 {
  func only<I: InsK9>(ofType: I.Type) -> Bool { allSatisfy { $0.i is I } }
  func single<I: InsK9>(ofType: I.Type) -> I? { var r: I? = nil; for o in self { if let i = o.i as? I { if r != nil { return nil }; r = i } }; return r }
  func filt<I: InsK9>(_ t: I.Type) -> [OpK9] { self.filter { $0.i is I } }
}
func optK9(_ x: InsK9?) -> SuK9? { x as? SuK9 }
func opt2K9(_ x: InsK9?) -> Bool { x is SuK9 }
func opt3K9(_ x: InsK9?) -> Int { switch x { case let s as SuK9: return s.a(); case nil: return 0; default: return 1 } }
protocol PrK9 where Self: InsK9 { }
extension PrK9 { func g() -> Int { a() } ; var up: InsK9 { self } }

// MARK: o
protocol VO: AnyObject { var isLexical: Bool { get } }
protocol DVO: AnyObject { }
class NodeO {}
class ArgO: NodeO, VO, Hashable { public var isLexical: Bool { false }
  static func == (a: ArgO, b: ArgO) -> Bool { a === b }
  func hash(into h: inout Hasher) {} }
final class FArgO: ArgO { public override var isLexical: Bool { true } }
class SVIO: NodeO, VO { public var isLexical: Bool { false } }
final class ASO: SVIO, DVO { public override var isLexical: Bool { true } }
enum EO { case a(FArgO), s(ASO)
  var x: Bool { switch self { case .a(let arg): return arg.isLexical; case .s(let s): return s.isLexical } }
}
func qO(_ a: FArgO, _ b: ASO) -> Bool { a.isLexical || b.isLexical }

// MARK: a
struct NA { var n = 0
  private static func length(_ t: NA) -> Int { t.n }
  private static func precedes(_ a: NA, _ b: NA) -> Bool {
    func rank(_ t: NA) -> Int { return t.n == 1 ? length(t) : -1 }
    return rank(a) < rank(b)
  }
}
class ObjA {}
class InstA: ObjA { required override init() {}; }
class AllocA: InstA { }
class Alloc2A: AllocA {}
final class Alloc3A: Alloc2A { var x = 0 }
protocol NoReflA {}
class S2A: NoReflA { init() {} }
final class S3A: S2A {}
func fA() { _ = AllocA(); _ = Alloc2A(); let c: InstA = Alloc3A(); let d: S2A = S3A(); _ = (c, d) }
protocol VA: AnyObject, CustomStringConvertible {}
extension VA { var description: String { "a" } }
protocol ASA: VA {}
protocol ISA: AnyObject, CustomStringConvertible {}
protocol FAA: ASA, ISA {}
extension ISA { var description: String { "b" } }
extension FAA { var description: String { "c" } }
extension DefaultStringInterpolation {
  mutating func appendInterpolation(_ v: any VA) { appendLiteral(v.description) }
  mutating func appendInterpolation(_ v: any ASA) { appendLiteral(v.description) }
  mutating func appendInterpolation(_ v: any FAA) { appendLiteral(v.description) }
}

// MARK: b4
class InstB4: CustomStringConvertible { init() {}; final var description: String { "i" } }
protocol ASB4: InstB4 {}
protocol FAB4: ASB4 {}
final class A1B4: InstB4, FAB4 { }
class SVB4: InstB4 { }
final class A2B4: SVB4, FAB4 {}
class NodeB4 { required init() {} }
class In2B4: NodeB4 { }
class In3B4: In2B4 { }
final class In4B4: In3B4 { var x = 1 }
class Q0B4 { init() {} }
class Q1B4: Q0B4 { }
class Q2B4: Q1B4 { final var k = 1 }
extension DefaultStringInterpolation { mutating func appendInterpolation(_ a: any ASB4) { appendLiteral(a.description) }; mutating func appendInterpolation(_ a: any FAB4) { appendLiteral(a.description) } }
func fB4(_ a: any FAB4) { _ = A1B4(); _ = A2B4(); _ = In4B4(); _ = In3B4(); _ = Q2B4(); _ = a.description }

// MARK: b5
protocol VB5: AnyObject, CustomStringConvertible {}
extension VB5 { var description: String { "a" } }
func fB5(_ v: any VB5) -> String { v.description }

// MARK: b8
protocol VB8: AnyObject, CustomStringConvertible {}
extension VB8 { var description: String { "a" } }
protocol ISB8: AnyObject, CustomStringConvertible {}
extension ISB8 { var description: String { "b" } }
protocol FAB8: VB8, ISB8 {}
extension FAB8 { var description: String { "c" } }
func fB8(_ v: any FAB8) -> String { v.description }

// MARK: nv
class S0NV { func n(_ x: Int) throws -> Int { x } }
class S1NV: S0NV { override func n(_ x: Int) -> Int { 1 } }
func uNV(_ b: S1NV) -> Int { b.n(2) }

// MARK: ck7
class ACK7 { init(_ s: String, _ k: Int) {} }
class BCK7: ACK7 { init(_ s: Int8, _ k: Int) { super.init("a", k) } }

// MARK: ck8
final class KCK8 { var n = 0; var f: () -> Void = {}
  func a() { f = { [unowned(unsafe) self] in n = 1 }; f = { [self] in n = 2 }; f = { [unowned self] in n += g() }; f = { [weak self] in self?.n = 1 } }
  func g() -> Int { n } }

// MARK: ck9
class ACK9 { init(_ s: String, _ k: Int) {}; init(_ s: Int) {}; init?(q: Int) {} ; init(e: Int) throws {} }
class BCK9: ACK9 { init(_ s: Int8, _ k: Int) { super.init("a", k) }; override init(_ s: Int) { super.init(s) } }
class CCK9: ACK9 { override init(q: Int) { super.init(1) }; override init(e: Int) { super.init(2) } }
class GCK9<T> { init(_ t: T) {} }
class HCK9: GCK9<Int> { override init(_ t: Int) { super.init(t) } }
class ICK9: GCK9<Int> { init(_ t: String) { super.init(1) } }
func fCK9() { _ = (BCK9(1), HCK9(2), ICK9("a"), CCK9(e: 1), CCK9(q: 1)) }

// MARK: q
struct ULQ: Sequence { struct It: IteratorProtocol { mutating func next() -> Int? { nil } }; func makeIterator() -> It { It() } }
extension Sequence { public var first: Element? { first(where: { _ in true }) } }
func aQ(_ x: [[Int]]) -> [Int] { [Int](x.reversed().joined()) }
func bQ(_ u: ULQ) -> Int? { u.lazy.filter { $0 > 1 }.first }
func cQ(_ u: ULQ) -> String { u.lazy.map { _ in "a" }.joined(separator: ", ") }
func dQ(_ x: [[Int]]) -> [Int] { let y = x.reversed(); return [Int](y.joined()) }
func eQ(_ p: UnsafeMutablePointer<Int>?, _ q: UnsafeMutablePointer<Int>, _ m: [Int?]) -> Bool { p == q && m.map { $0 } == [1] }
struct BSQ { var data: UnsafePointer<UInt8>?; var count: Int }
func fQ(_ p: UnsafeMutableRawPointer) -> BSQ { BSQ(data: UnsafePointer((p + 8).assumingMemoryBound(to: UInt8.self)), count: p.load(as: Int.self)) }
extension Sequence where Element == Int { func g() -> Int? { self.lazy.filter { $0 > 1 }.first }; func h<T>(_ f: (Int) -> T) -> [T] { self.lazy.filter { $0 > 1 }.lazy.map(f) } }

// MARK: y
struct HY { var x = 0 }
typealias SOY = UnsafeMutablePointer<HY>
final class FY { }
extension UnsafeMutablePointer where Pointee == HY { init<T: AnyObject>(_ object: T) { fatalError() } }
func aY(_ p: SOY?, _ r: FY) -> Bool { p == SOY(r) }

// MARK: l
enum XL { case two(a: Int, String); static func mk(a: Int, _ b: String) -> XL { .two(a: a, b) } }
struct SL { var a: Int; func m(a: Int, b: Int) -> Int { a }; init(q: Int) { a = q } }
func frL(a: Int, b: Int) -> Int { a }
func fL(_ s: SL) { let g = XL.two; let h = XL.mk; let i = s.m; let j = frL; let k = SL.init; let l = SL.m; _ = (g, h, i, j, k, l)
  let n = XL.two(a:_:); _ = n; let o = (XL.two); _ = o; let p = [XL.two]; _ = p; _ = #function; let q = #line; _ = q }

// MARK: ef
struct KAEF { var a: Int }
func pEF(_ x: KAEF, _ k: AnyKeyPath, _ q: PartialKeyPath<KAEF>) { _ = x[keyPath: k]; _ = x[keyPath: q] }
class AEF { init(_ s: String) {}; convenience init(n: Int) { self.init("") }; required init(r: Int) {} }
class BEF: AEF { override init(_ s: String) { super.init(s) }; required init(r: Int) { super.init(r: r) } }
class CEF: BEF { var z = 1 }
class DEF: BEF { init(q: Int) { super.init("") }; required init(r: Int) { super.init(r: r) } }
func uEF() { _ = AEF(n: 1); _ = BEF(n: 1); _ = BEF("a"); _ = CEF(n: 1); _ = CEF("a"); _ = CEF(r: 1); _ = DEF(q: 1); _ = DEF(r: 1) }
struct SEF { var a: Array = [1]; var b: [Array] = [[1]]; var c: Dictionary = [1: "a"] }
func vEF(_ s: SEF) -> Int { s.a[0] + s.b[0][0] + s.c.count }

// MARK: u
struct UU: ~Copyable { var n: Int }
func fU(_ u: consuming UU) -> Int { u.n = 4; return u.n }
func gU(_ b: Bool?) -> Bool { b == true }

// MARK: 2
struct A2 { fileprivate let block: Int; var y: Int { block } }
func a2() -> A2 { A2(block: 1) }

// MARK: eg
infix operator +++++: Lowest
precedencegroup Lowest { lowerThan: TernaryPrecedence }
func +++++ (_ a: Int, _ b: Int) -> Int { a }
func e100EG(_ b: Bool) -> Int { return b ? 1 : 2 +++++ 1 }
func e101EG(_ b: Bool) -> Int { return 1 +++++ 2 + 3 }

// MARK: vg
enum F7VG: Error { case a, b(Int) }
func t7VG(_ i: Int) throws(F7VG) -> Int { if i == 0 { throw .a }; return i }
func v7VG(_ f: () -> Void) { f() }
func r7VG<T>(_ f: () -> T) -> T { f() }
func w7VG<T, E: Error>(_ f: () throws(E) -> T) throws(E) -> T { try f() }
func g7VG(_ s: inout Set<Int>, _ b: Bool, _ n: Int?) {
    var c = 0
    v7VG { if b { c += 1 } }
    v7VG { if b { s.insert(1) } else { s.remove(2) } }
    v7VG { if b { _ = s.insert(1) } }
    r7VG { if b { c = 2 } }
    r7VG { if let n { c = n } else { c = 0 } }
    r7VG { switch n { case 1: c = 1; default: break } }
    let x = r7VG { if b { 1 } else { 2 } }
    let y: Int? = r7VG { if b { 1 } else { nil } }
    let z = r7VG { switch n { case let k?: k; case nil: 0 } }
    v7VG { switch b { case true: s.insert(3); case false: c = 1 } }
    _ = (x, y, z, c)
}
func h7VG(_ b: Bool) {
    v7VG { do { _ = try t7VG(0) } catch { _ = error } }
    r7VG { do { _ = try t7VG(0) } catch { _ = error } }
    let d = { (i: Int) throws(F7VG) in _ = try t7VG(i) }
    do { _ = try w7VG { () throws(F7VG) -> Int in try t7VG(2) } } catch { switch error { case .a: break; case .b: break } }
    _ = d
}

// MARK: oe
protocol CtxOE { var n: Int { get }; var m: Int { get set }; var k: Int { get nonmutating set }; static var z: Int { get }; func f() -> Int; subscript(i: Int) -> Int { get } }
protocol ObjOE: AnyObject { var n: Int { get }; var m: Int { get set } }
extension CtxOE { var e: Int { n + 1 } }
struct HOE { var c: any CtxOE; var o: any ObjOE; let l: any CtxOE
  mutating func a() -> Int { c.n }
  mutating func b() -> Int { c.m }
  mutating func d() -> Int { c.k }
  mutating func e() -> Int { c.f() }
  mutating func g() -> Int { c[1] }
  mutating func h() -> Int { o.n + o.m }
  mutating func i() -> Int { l.n }
  mutating func j() -> Int { c.e }
  func p() -> Int { c.n }
}
func qOE(_ x: inout any CtxOE) -> Int { var y = x; y.m = 2; return x.n + y.n + y.e }
class BasOE { var w = 1; func u() -> Int { w } }
protocol DerOE: BasOE { var v: Int { get } }
extension ObjOE { var x: Int { get { m } set { } } }
func rOE(_ a: inout any DerOE, _ b: inout any CtxOE.Type, _ c: inout any ObjOE & CtxOE) -> Int { a.w = 2; c.k = 3; return a.w + a.u() + a.v + b.z + c.m + c.k + c.x }
func sOE(_ x: inout (any CtxOE)?, _ y: inout [any CtxOE]) -> Int { y[0].m += 1; return x!.n + (x?.m ?? 0) + y[0].n + y[0].f() }

// MARK: oc
protocol A1OC { var m: Int { get }; func g() -> Int }
protocol B1OC { var m: Int { get }; func g() -> Int }
protocol C1OC { var m: Int { get }; func g() -> Int }
func f1OC(_ x: any A1OC & B1OC) -> Int { x.m + x.g() }
func f2OC(_ x: any B1OC & A1OC) -> Int { x.m + x.g() }
func f3OC(_ x: any B1OC & A1OC & C1OC) -> Int { x.m + x.g() }
func f4OC<T: A1OC & B1OC>(_ x: T) -> Int { x.m + x.g() }
func f5OC<T: B1OC & A1OC>(_ x: T) -> Int { x.m + x.g() }
func f6OC<T>(_ x: T) -> Int where T: C1OC, T: A1OC, T: B1OC { x.m + x.g() }
func f7OC(_ x: some B1OC & A1OC) -> Int { x.m + x.g() }
protocol D1OC: B1OC, A1OC {}
func f8OC<T: D1OC>(_ x: T) -> Int { x.m + x.g() }
func f9OC(_ x: any D1OC & C1OC) -> Int { x.m + x.g() }
extension A1OC where Self: B1OC { func h1() -> Int { m + g() } }
extension D1OC { func h2() -> Int { m + g() } }

// MARK: ue
protocol ShapeUE { func scaled(_ n: Int) -> Int; mutating func grow(_ n: Int); func me() -> Self; init(_ n: Int); static func st(_ n: Int) -> Int }
struct SqUE: ShapeUE { func scaled(_ n: Int) -> Int { n }; mutating func grow(_ n: Int) {}; func me() -> SqUE { self }; init(_ n: Int) {}; static func st(_ n: Int) -> Int { n } }
func unboundUE(_ s: any ShapeUE) -> (Int) -> Int { s.scaled }
func unbound2UE(_ s: any ShapeUE) -> Int { let f = s.scaled; let g = s.scaled(_:); return f(1) + g(2) + (s.scaled)(3) }
func unbound3UE(_ s: any ShapeUE.Type) -> (Int) -> Int { s.st }
func unbound4UE(_ s: any ShapeUE) -> () -> any ShapeUE { s.me }
func unbound5UE(_ s: inout any ShapeUE) -> (Int) -> Int { s.scaled }
enum EinUE: Int { case `init` = 0; case read = 1
  init?(raw: Int) { switch raw { case 0: self = .`init`; case 1: self = .read; default: return nil } }
  var isInit: Bool { self == .`init` }
  func s() -> Int { switch self { case .`init`: return 1; case .read: return 2 } }
}
func ue1UE() -> EinUE { .`init` }
func ue2UE() -> EinUE? { EinUE.`init` }
func ue3UE() -> [EinUE] { [.`init`, EinUE.`init`, .read] }
enum PayUE { case `init`(Int), b }
func ue4UE() -> PayUE { .`init`(3) }
func ue5UE(_ p: PayUE) -> Int { if case .`init`(let n) = p { return n }; return 0 }
struct FuUE { func `init`(_ a: Int) -> Int { a }; init(_ b: Int) {}; init() {} }
func ue6UE() -> Int { let f = FuUE(1); return f.`init`(2) + FuUE.init(3).`init`(1) }
func ue7UE() -> FuUE { .init(4) }
struct LaUE { var a: Int; init(init i: Int) { a = i }; func f(init: Int) -> Int { `init` } }
func ue8UE() -> Int { LaUE(init: 3).f(init: 4) }
func ue9UE() -> [(Int) -> FuUE] { [FuUE.init, FuUE.init(_:)] }
class KlUE { var x: Int; init(x: Int) { self.x = x }; convenience init() { self.init(x: 1) } }
final class KnUE: KlUE { override init(x: Int) { super.init(x: x + 1) } }
func ue10UE(_ k: KlUE.Type) -> KlUE { type(of: KnUE(x: 2)).init(x: 4) }
func ue11UE<T: ShapeUE>(_ t: T) -> T { type(of: t).init(3) }
enum RsUE: String { case `init`, other }
func ue12UE() -> String { RsUE.`init`.rawValue + (RsUE(rawValue: "init") == .`init` ? "a" : "b") }
