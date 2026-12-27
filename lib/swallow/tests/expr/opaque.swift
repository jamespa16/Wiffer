// `some P`, what is behind it and what it has; default values that say a type; protocols with a superclass; places.

// MARK: sa
struct BriSA { var n = 0; func ga<T>(_ t: T.Type) -> VaSA { VaSA() } }
typealias SoSA = UnsafeMutablePointer<BriSA>
struct VaSA { var owner: SoSA?; var isA = true; func isAddress() -> Bool { isA } }
enum KdSA { case a, b }
extension UnsafeMutablePointer where Pointee == BriSA { func getAs<T>(_ t: T.Type) -> VaSA { VaSA() } }
struct DsSA { var parent: SoSA?; var order: Int32 = 0 }
func instSA(_ s: SoSA) -> DsSA { DsSA() }
final class VfSA {
  var number: [SoSA: Int] = [:]; var dead: [Bool] = []
  func dominates(_ a: Int, _ b: Int) -> Bool { a < b }
  func av(_ v: SoSA, _ k: Int) -> Bool { dominates(number[v.getAs(VaSA.self).owner!]!, k) }
  func st(_ v: SoSA) -> Int { return number[v.getAs(VaSA.self).owner!]! }
  func po(_ p: SoSA) -> (block: Int, order: Int32) { (number[instSA(p).parent!]!, instSA(p).order) }
  func un(_ r: SoSA) -> Bool { false }
  func co(_ r: [SoSA], _ b: Bool) -> Bool { r.contains(where: b ? { !$0.getAs(VaSA.self).isAddress() } : un) }
}

// MARK: sb
protocol InsSB: AnyObject { var nn: Int { get } }
protocol VleSB: AnyObject {}
class ViSB: InsSB, VleSB { var nn = 0 }
final class BbSB: VleSB {}
final class StSB: ViSB {}
final class LdSB: ViSB {}
private protocol SlkSB: InsSB { var vt: Int { get }; func ma() -> VleSB }
extension StSB: SlkSB { var vt: Int { nn }; func ma() -> VleSB { self } }
extension LdSB: SlkSB { var vt: Int { nn }; func ma() -> VleSB { self } }
private func dvSB(_ x: some SlkSB) -> Int { x.vt }
private func dwSB<T: SlkSB>(_ x: T) -> Int { x.vt }
func dxSB(_ s: StSB) -> Int { dvSB(s) + dwSB(s) }
private func csSB(_ v: VleSB) -> SlkSB? { if let t = v as? StSB { return t }; return v as? LdSB }
func ==(a: VleSB, b: VleSB) -> Bool { a === b }
func e1SB(_ v: VleSB, _ b: BbSB) -> Bool { if v == b { return true }; return false }
struct PaSB { }
enum AcSB { case load(ViSB), store(SlxSB) }
protocol SlxSB: InsSB {}
struct TrSB { var t = [(path: PaSB, access: AcSB)](); mutating func f(_ v: ViSB, _ p: PaSB) { t.append((PaSB(), .load(v))); t.append((p, .load(v))) } }
struct BlSB { var su: [Int] = []; var pr: [Int] = [] }
struct LpSB {
  var lb: [BlSB] = []; var hd = BlSB()
  func ct(_ i: Int) -> Bool { i > 0 }
  func ex(_ i: BlSB) -> Bool { i.su.contains { !ct($0) } }
  var a: some Sequence<Int> { return hd.pr.lazy.filter { p in ct(p) && !ct(p) } + c }
  var b: some Sequence<Int> { return lb.lazy.flatMap(\.su).filter { !ct($0) } }
  var c: some Sequence<Int> { return hd.pr.lazy.filter { ct($0) } }
  var d: Bool { b.first { $0 > 1 } != nil }
  func g(_ x: inout [Int]) { x.append(contentsOf: a); x.append(contentsOf: b.lazy.map { $0 + 1 }); for q in b { _ = q.nonzeroBitCount } }
}
protocol VzSB { mutating func go() }
struct DvzSB: VzSB { func go() {} }
extension VleSB { func es(using v: some VzSB = DvzSB(), _ n: Int = 3) -> Bool { true }; func eu() -> Bool { es() && es(using: DvzSB()) } }

// MARK: sc
protocol InsSC: AnyObject { var nn: Int { get } }
class ViSC: InsSC { var nn = 0 }
private protocol SlkSC: InsSC { var vt: Int { get } }
extension ViSC: SlkSC { var vt: Int { nn } }

// MARK: sd
private protocol SlkSD { var vt: Int { get } }
struct ViSD: SlkSD { var vt: Int { 1 } }
private protocol SllSD { var vt: Int { get } }
extension ViSD: SllSD { }

// MARK: se
struct GtSE<T> { var v: T; init(_ v: T = 5) { self.v = v }; static func mk(_ a: Int, x: T = "s") -> GtSE { GtSE(x) } }
func g1SE() -> Int { let a = GtSE(); return a.v }
func g2SE() -> GtSE<Double> { GtSE(2) }
func h1SE<T: FixedWidthInteger>(_ a: T = 3) -> T { a }
func h2SE<T>(_ a: T? = nil, _ b: Int = 2) -> Int { b }
func h3SE<T: Collection>(_ a: T = [1, 2], n: Int) -> Int where T.Element == Int { a.count }
func h4SE<T>(_ a: @autoclosure () -> T = 7) -> T { a() }
func h5SE<T>(_ a: T, _ b: [T] = []) -> [T] { b }
func h6SE<T>(_ f: (Int) -> T = { "\($0)" }) -> T { f(1) }
func i1SE() -> Int { h1SE() + h1SE(2) }
func i2SE() -> Int { h2SE(1) + h3SE(n: 1) + h3SE([3], n: 2) + h4SE() + h5SE(1).count }
func i3SE() -> String { h6SE() + h6SE { "\($0 + 1)" } }
func i4SE() -> UInt8 { h1SE(9) }
struct BxSE<E> {
  var l: [E]
  var s: some Sequence<E> { l.lazy.filter { _ in true } }
  var r: some Collection<E> { l.reversed() }
  func m<U>(_ f: @escaping (E) -> U) -> some Sequence<U> { l.lazy.map(f) }
}
func j1SE(_ b: BxSE<Int>) -> Int { var n = 0; for x in b.s { n += x }; for y in b.m({ $0 + 1 }) { n -= y }; return n + b.r.count + (b.r.first ?? 0) + b.s.reduce(0, +) }
func j2SE<Z: Equatable>(_ b: BxSE<Z>, _ z: Z) -> Bool { b.s.contains(z) || b.r.contains(z) || b.r[b.r.startIndex] == z }
func j3SE(_ b: BxSE<Int>) -> [Int] { var i = b.s.makeIterator(); var o = [Int](); while let x = i.next() { o.append(x) }; o.append(contentsOf: b.r.dropFirst().map { $0 * 2 }); return o + b.s }
class KbSE { var q = 1; func u() -> Int { q } }
final class KcSE: KbSE {}
protocol PqSE: KbSE { var w: Int { get } }
extension KcSE: PqSE { var w: Int { q } }
func k1SE() -> some KbSE { KcSE() }
func k2SE() -> some PqSE { KcSE() }
func k3SE() -> Int { let a = k1SE(); a.q = 3; let b: KbSE = k2SE(); return a.u() + k2SE().w + k2SE().q + b.q }
private protocol PvSE { associatedtype A; var a: A { get } }
private protocol PwSE: PvSE where A == Int { }
private struct SvSE: PwSE { var a: Int { 1 } }
private struct SwSE<T: PwSE> { var t: T }
extension SwSE where T: PvSE { var z: Int { t.a } }
extension SwSE: PvSE { var a: T { t } }
private func l1SE() -> Int { SwSE(t: SvSE()).z + SwSE(t: SvSE()).a.a }

// MARK: sg
struct VaSG { var ow: Int?; func g() -> Int? { ow } }
final class VfSG {
  var n: [Int: Int] = [:]
  func a1(_ v: Int) -> Int { return n[v]! }
  func a2(_ v: Int?) -> Int { return n[v!]! }
  func a3(_ v: VaSG) -> Int { return n[v.ow!]! }
  func a4(_ v: VaSG) -> Int { return n[v.g()!]! }
  func a5(_ v: inout VaSG) -> Int { return n[v.ow!]! }
  func a6(_ v: VaSG) -> Int { return n[v.ow!, default: 1] }
}
var gn: [Int: Int] = [:]
func b1SG(_ v: Int?) -> Int { gn[v!]! }
func b2SG(_ v: Int?) -> Int { var x = [1]; x[v!] = 2; return x[v!] }
func b3SG(_ v: Int?) -> Int { var x = [1: 2]; x[v!]! += 2; x[v!] = 2; return x[1]! }
struct KvSG { var d: [String: [Int: Int]] = [:]; var o: [Int]? }
func c1SG(_ k: inout KvSG, _ s: String?, _ i: Int?) -> Int { k.d[s!]![i!]! += 1; k.d[s!]?[i!] = 3; return k.d[s!]![i!]! + k.o![i!] + (k.o?[i!] ?? 0) }
func c2SG(_ k: inout [[Int]?], _ i: Int?) -> Int { k[i!]![i!] = 1; return k[i!]![i!] + (k[i!]?[i!] ?? 2) }
func c3SG(_ k: inout [Int: Int], _ i: Int?) -> Int? { guard let a = k[i!] else { return k[i! + 1] }; return k[a] }
func c4SG(_ k: inout [Int?: Int], _ i: Int?) -> Int { k[i]! + k[i!]! }
func c5SG(_ k: inout [Int8: Int8], _ i: Int8?) -> Int8 { -k[i!]! + (k[-i!] ?? 1) }
struct QqSG { var a = [1]; subscript(i: Int) -> Int? { get { a[i] } set { } }; var p: Int? { get { 1 } set { } } }
func d1SG(_ q: inout QqSG) -> Int { return q[1]! }
func d2SG(_ q: inout QqSG, _ i: Int?) -> Int { q[i!]! + q.p! + (q[i!] ?? q.p!) }
func d3SG(_ q: inout [QqSG], _ i: Int?) -> Int { q[i!][i!]! += 1; q[0].p! += 1; return q[i!].p! }
func d4SG<K: Hashable, V>(_ q: inout [K: V], _ k: K?) -> V { q[k!]! }
struct EvSG { var list: [Int] = []; var pairs: [(kind: Int, range: Range<Int>)] = [] }
func t1SG(_ e: inout EvSG, _ n: Int) {
  func legalize(kind: Int, range: Range<Int>) -> Bool { kind == n && range.isEmpty }
  func one(_ p: (kind: Int, range: Range<Int>)) -> Bool { p.kind == n }
  e.pairs.removeAll(where: legalize)
  e.pairs.removeAll(where: one)
  _ = e.pairs.map(legalize); _ = e.pairs.contains(where: legalize)
}

// MARK: sh
class CpSH { final func m() {} }
class InSH: CpSH, Hashable {
  public static func ==(l: InSH, r: InSH) -> Bool { l === r }
  func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }
}
protocol VlSH: AnyObject { var n: Int { get } }
extension VlSH { public static func ==(l: Self, r: Self) -> Bool { l === r } }
func ==(l: VlSH, r: VlSH) -> Bool { l === r }
func !=(l: VlSH, r: VlSH) -> Bool { !(l === r) }
class SvSH: InSH, VlSH { var n = 1; public static func ==(l: SvSH, r: SvSH) -> Bool { l === r } }
protocol BiSH: VlSH { var b: Int { get } }
final class BbSH: SvSH, BiSH { var b = 2 }
func f1SH(_ v: VlSH, _ b: BbSH) -> Bool { v == b || b == v || v != b }
func f2SH(_ v: VlSH, _ b: BiSH) -> Bool { v == b && b != v }
func f3SH(_ v: SvSH, _ b: BbSH) -> Bool { v == b && b != v }
func f4SH(_ v: VlSH?, _ b: BbSH) -> Bool { if let v, v == b { return true }; return v == nil }
func f5SH(_ v: [VlSH], _ b: BbSH) -> Bool { v.contains { $0 == b } }
protocol LiSH: SvSH { var li: Int { get } }
protocol LjSH: LiSH { }
final class LcSH: SvSH, LjSH { var li = 1 }
func takeSH(_ v: VlSH) -> Int { v.n }
func takeAllSH(_ v: [VlSH]) -> Int { v.count }
func g1SH(_ l: LiSH, _ m: LjSH, _ v: VlSH) -> Int { takeSH(l) + takeSH(m) + takeAllSH([l, m]) + (v == l ? 1 : 0) + (m == l ? 1 : 0) + l.n + m.li }
func g2SH(_ l: LiSH?, _ m: LjSH) -> VlSH? { if let l { return l }; let a: VlSH = m; let b: SvSH = m; let c: InSH = m; c.m(); _ = b; return a }
func g3SH(_ v: VlSH) -> Int { switch v { case let l as LjSH: return l.li; case let l as LiSH: return l.n; default: return 0 } }
func g4SH(_ x: Int64, _ y: Int) -> Int { switch (y, x) { case (1, 64...): return 1; case (_, ..<3): return 2; case (2, 5): return 3; default: return 0 } }
func g5SH(_ x: Int64) -> Int { switch x { case 64...: return 1; case ..<3: return 2; case -(5): return 4; default: return 0 } }

// MARK: si
struct A1SI { let a: Int; var b = 2; let c: [Int]
  init(_ a: Int) { self.a = a; c = [a]; b = self.a + self.c[0] }
  init?(x: Int) { if x == 0 { return nil }; self.init(x); if a == 1 { return nil }; b = a + self.c[0] }
  init(y: Int) { self = A1SI(y); b = a }
  init(z: Bool) { if z { self.init(1) } else { self.init(2) }; b += a + c.count } }
class B1SI { let a: Int; var b = 2; init(_ a: Int) { self.a = a; b = self.a }; convenience init(q: Int) { self.init(q); b = a + self.a } }
class B2SI: B1SI { let d: Int; init(r: Int) { d = r; super.init(r); b = a + d + self.a + self.d }; convenience init(s: Int) { self.init(r: s); b = d + a } }

// MARK: so
class KbSO { var q = 1 }
class KcSO: KbSO {}
final class KdSO: KcSO {}
protocol PqSO<A> { associatedtype A; var w: A { get } }
struct SaSO: PqSO { var w: Int }
struct SbSO<T>: PqSO { var w: T }
func a1SO() -> some KbSO { KcSO() }
func a2SO(_ b: Bool) -> some KbSO { if b { return KdSO() }; return KdSO() }
func a3SO() -> some PqSO { SaSO(w: 1) }
func a4SO() -> some PqSO<Int> { SbSO(w: 1) }
func a5SO<T>(_ t: T) -> some PqSO<T> { SbSO(w: t) }
func a6SO() -> (some PqSO)? { Optional(SaSO(w: 1)) }
func a7SO() -> (some PqSO, Int) { (SaSO(w: 2), 1) }
func a8SO() -> [some PqSO<Int>] { [SaSO(w: 3), SaSO(w: 4)] }
func a9SO() -> some PqSO { a3SO() }
func b1SO() -> some Sequence<Int> { [1, 2, 3].lazy.map { $0 + 1 } }
func b2SO(_ a: [Int]) -> some Collection<Int> & BidirectionalCollection { a.reversed() }
var c1: some PqSO { SaSO(w: 1) }
let c2: some PqSO<Int> = SbSO(w: 2)
struct BoSO { var x: some PqSO<Int> { get { SaSO(w: 1) } }; subscript(i: Int) -> some PqSO<Int> { SbSO(w: i) }; var y: some Equatable = 4 }
func b3SO() -> some Equatable { 5 }
func b4SO() -> some BinaryInteger { let x: UInt8 = 3; return x }
func b5SO(_ b: Bool) -> some PqSO<Int> { b ? SaSO(w: 1) : SaSO(w: 2) }
func b6SO(_ b: Bool) -> some PqSO<Int> { if b { SaSO(w: 1) } else { SaSO(w: 2) } }
func b7SO() -> some Equatable { "a" + "b" }
func b8SO(_ x: some PqSO<Int>) -> some PqSO<Int> { x }
func uSO() -> Int { a5SO(3).w + a4SO().w + c2.w + BoSO()[2].w + BoSO().x.w + a7SO().1 + a8SO()[0].w + a1SO().q + b8SO(a4SO()).w + b5SO(true).w + b6SO(false).w }
func vSO() -> Bool { var n = 0; for x in b1SO() { n += x }; for y in b2SO([1]) { n -= y }; let z = b3SO(); return n == 0 && z == b3SO() && b4SO() == b4SO() && b7SO() == b7SO() && BoSO().y == BoSO().y }

// MARK: su
protocol VlSU: AnyObject { var n: Int { get } }
class ArSU: VlSU { var n = 1 }
final class FaSU: ArSU {}
struct OpSU { var v: VlSU; var va: VlSU { v } }
func w1SU(_ a: [ArSU], _ o: [OpSU]) -> [VlSU] { a.map { $0 } + o.map { $0.va } }
func w2SU(_ a: [ArSU], _ o: [OpSU], _ b: Bool) -> Int { var l = [VlSU](); l.append(contentsOf: b ? a.map { $0 } : o.map { $0.va }); return l.count }
func w3SU(_ a: [ArSU], _ b: Bool) -> [VlSU] { b ? a.map { $0 } : [] }
func w4SU(_ a: LazySequence<[ArSU]>) -> [VlSU] { let x: [VlSU] = Array(a.map { $0 }); return x }
func w5SU(_ a: [ArSU]) -> VlSU? { a.first.map { $0 } }
func w6SU(_ a: [FaSU]) -> [ArSU] { a.map { $0 } }
func w7SU(_ a: [Int]) -> [Int?] { a.map { $0 } }
func ckSU(_ s: some Sequence<VlSU>) -> Int { var c = 0; for x in s { c += x.n }; return c }
func w8SU(_ a: [ArSU]) -> Int { ckSU(a.map { $0 }) + ckSU(a.lazy.map { $0 }) }

// MARK: sv
// `AnyObject` beside a protocol: what is behind `some` and in an opened `any` is an object.
protocol NmSV { var name: String { get } }
final class KtSV: NmSV { var name = "" }
func oneSV<T: AnyObject>(_ t: T) {}
func twoSV<T: AnyObject & NmSV>(_ t: T) {}
func someSV() -> some AnyObject & NmSV { KtSV() }
func f1SV() { oneSV(someSV()); twoSV(someSV()); _ = someSV() === someSV() }
func f2SV() -> String? { weak var w = someSV(); let a: any AnyObject & NmSV = KtSV(); weak var v = a; return w?.name ?? v?.name }
func f3SV(_ a: any AnyObject & NmSV) -> Bool { twoSV(a); return a === a }
func f4SV(_ a: some AnyObject & NmSV) -> ObjectIdentifier { oneSV(a); return ObjectIdentifier(a) }
