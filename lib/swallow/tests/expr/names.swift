// What a name means: local functions and types, variables after them, cases in backquotes; members of existentials; closures whose type comes from around them.

// MARK: ta
func g1TA(_ s: Int) -> Int {
    func one(_ a: Int) -> Int { two(a) }
    func two(_ a: Int) -> Int { a + s }
    func two(_ a: String) -> Int { s }
    return one(1) + two("")
}
func g2TA(_ n: Int) -> Int { func a(_ x: Int) { if x > 0 { late = x; b(x - 1) } }
  var late = 0
  func b(_ x: Int) { a(x) }
  b(n); return late }
final class RTA { }
struct NTA { var raw: RTA }
func takeTA(_ k: Int, from: [RTA?]) -> Int { from.count }
func h1TA<C: Sequence>(_ c: C) -> Int where C.Element == NTA {
    withExtendedLifetime(c) { takeTA(1, from: c.map { $0.raw }) }
}
func h2TA<C: Collection>(_ c: C) -> [RTA?] where C.Element == NTA {
    var out: [RTA?] = []
    withExtendedLifetime(c) { let a = 1; out.replaceSubrange(0..<a - 1, with: c.map { $0.raw }) }
    return out
}
func h3TA<C: Collection>(_ c: C) -> Int where C.Element == NTA { takeTA(1, from: c.map { $0.raw }) }
func l1TA(_ x: Int) -> Int {
    let y = x * 2
    lazy var z: Int = { y > 3 ? 1 : 2 }()
    if x > 5 { return z + z }
    return x
}
func l2TA(_ x: [Int]) -> Int { lazy var n = x.count; func f() -> Int { n + 1 }; return f() + n }
enum SfTA { case `self`(Int), `Self`(Int), other; var n: Int { switch self { case .self(let a): return a; case .Self(let b): return b; case .other: return 0 } } }
enum SgTA { case `self`, `Self`, `init`, a; var n: Int { switch self { case .self: return 1; case .Self: return 2; case .`init`: return 4; case .a: return 3 } }
  init(_ n: Int) { switch n { case 1: self = .`self`; case 2: self = .Self; default: self = .a } } }
enum ShTA { case `self`, b; init?(_ n: Int) { switch n { case 1: self = .self; default: return nil } } }
protocol SyTA { associatedtype C: Sy2TA; var c: C { get }; var d: Int { get } }
protocol Sy2TA { var e: Int { get } }
struct TyTA: Sy2TA { var e = 1 }
struct TzTA: Sy2TA { var e: Int; init(_ s: some Sy2TA) { e = s.e }; init?(_ s: (some Sy2TA)?) { guard let s else { return nil }; e = s.e } }
struct NoTA { init(a: Int, _ u: Int? = nil, type: (some Sy2TA)? = TyTA?.none, b: Int? = nil) {} }
func n1TA() { _ = NoTA(a: 1); _ = NoTA(a: 1, type: TyTA()); _ = NoTA(a: 1, 2, b: 3) }
func atTA<T>(m: Int, p: (inout Int) -> T) -> Int { m }
func n2TA() -> Int { atTA(m: 1) { p in preconditionFailure("x") } }
struct OpTA { mutating func record(_ a: Int, h: (Int) throws -> Void = { _ in }) rethrows { try h(a) }; mutating func record(_ a: String, h: (Int) throws -> Void = { _ in }) rethrows { try h(1) } }
final class OvTA { var o = OpTA(); var e: [Int] = []; private func h(a: Int) { e.append(a) }; func v() { o.record(1, h: h); o.record("a", h: h) } }
struct MkTA { var k: Int }
enum MsTA { case one, two; static func three(_ a: Int) -> MsTA { .one } }
protocol DmTA { var t: Int { get } }
enum DqTA: DmTA { case one, two; var t: Int { 1 } }
extension DmTA where Self == DqTA { static var assoc: DqTA { .one }; static func say(_ a: Int) -> DqTA { .two } }
extension DqTA { static var mine: DqTA { .one } }
struct RfTA: DmTA { var k: [Int]; var t: Int { 2 } }
func rtTA(_ n: [Int]?, where w: (Int) -> Bool, message: (Int) -> some DmTA) {}
func rmTA(_ n: [Int]?, where w: (Int) -> Bool, repl: [Int?] = [], message: (Int) -> some DmTA, moveFixIt: ([Int]) -> RfTA = { RfTA(k: $0) }, removeFixIt: ([Int]) -> RfTA = { RfTA(k: $0) }) {}
func n3TA(_ n: [Int]?) { rtTA(n, where: { $0 == 1 }, message: { _ in .assoc }); rmTA(n, where: { $0 == 1 }, repl: [1, nil], message: { _ in .say(1) }, moveFixIt: { RfTA(k: $0) }) }
struct PsTA { var n = 0; mutating func atp(m: Int, p: (inout PsTA) -> (a: Int?, b: Int), q: ((inout PsTA) -> (a: Int?, b: Int))? = nil) -> Int { p(&self).b }
  mutating func u() -> Int { atp(m: 1) { p in fatalError("x") } }
  mutating func w() -> Int { atp(m: 1) { p in return (nil, p.n) } } }
extension Unicode.Scalar { var isASCII: Bool { value < 128 }; var up: Bool { isASCII } }
extension UnsafeRawPointer { func alignedUp(toMultipleOf alignment: Int) -> Self { self } }
func n7TA(_ s: Unicode.Scalar, _ p: UnsafeRawPointer) -> UnsafeRawPointer? { s.isASCII ? p.alignedUp(toMultipleOf: 4) : nil }
func n8TA(_ s: any SyTA) -> Int { s.c.e + s.d }
func n4TA(_ a: [Int]) -> Int { func c(_ f: (Int) -> (Int, String)?) -> Int { f(1)?.0 ?? 0 }; return c { x -> (Int, _)? in (x, "a") } }
func n5TA(_ a: [Int], _ b: [String]) -> [String] { _ = a.sorted(by: >); return b.sorted(by: <) }
func n6TA<S: Sequence>(_ s: S) -> [S.Element] where S.Element: Comparable { s.sorted(by: <) }

// MARK: tb
struct TlTB { var n = 1; var items = [1, 2] }
func a1TB(_ n: Int, dom: [Int]) -> Int {
  struct In { let dom: Int; var k = 2; func f(_ x: Int) -> Int { dom + k + x }; mutating func g() { k = dom }; static func s(_ k: Int) -> Int { k } }
  var i = In(dom: n); i.g(); return i.f(1) + dom.count + In.s(2)
}
class OcTB { var name = 1; func m(_ name: Int) -> Int { func q() -> Int { name + self.name }
struct NnTB { var name: String; func r() -> String { func t() -> String { name }; return t() } }; return q() + NnTB(name: "a").r().count } }
func a2TB(_ s: Int) -> Int { func one(_ a: Int) -> Int { two(a) }; func two(_ a: Int) -> Int { a + s }; func two(_ a: String) -> Int { s }; return one(1) + two("") + [1].map { two($0) }[0] + [2].map(two).count }
func a3TB(_ n: Int) -> Int { func a(_ x: Int) { if x > 0 { late = x; b(x - 1) } }; var late = 0; func b(_ x: Int) { a(x); func c() { late += 1 }; c() }; b(n); return late }
func a4TB(_ x: Int) -> Int { let y = x * 2; lazy var z: Int = { y > 3 ? 1 : 2 }(); if x > 5 { return z + z }; return x }
func a5TB(_ x: [Int]) -> Int { lazy var n = x.count; func f() -> Int { n + 1 }; return f() + n }
func a6TB() -> Int { do { func p() -> Int { q + 1 }; let q = 3; return p() + q } }
class LzTB { var k = 3; func h(_ a: Int) -> Int { lazy var w: Int = self.k + a; w += 1; return w + k } }
func a7TB(_ x: Int) -> Int { var w: Int { x + 1 }; var ob = 1 { didSet { last = ob } }; var last = 0; ob = w; return last }
func a8TB() -> [Int?] { let a: [_] = [1, 2]; let d: [String: _] = ["a": 1]; let s = Set<_>(a); _ = [1] as [_]; return [a.count, d["a"], s.count] }

// MARK: tc
protocol DaTC { }
extension Int: DaTC {}
extension String: DaTC {}
protocol VlTC { var k: Int { get } }
struct VaTC: VlTC { var k = 1 }
struct VbTC: VlTC { var k = 2; func mk(_ v: VlTC) -> VbTC { self } }
func dgTC(_ a: DaTC...) -> Int { a.count }
func dhTC(_ a: Int, _ d: DaTC) -> Int { a }
func b1TC(_ n: String, _ c: Bool) -> Int { dgTC(n, c ? 1 : 0) + dhTC(1, c ? 1 : 0) + dhTC(2, c ? n : "") }
func mgTC(_ a: [(argumentIndex: Int, argument: VlTC)]) -> Int { a.count }
func b2TC(_ a: [Int], _ v: [VaTC]) -> Int { mgTC(a.map { ($0 + 1, VaTC(k: $0)) }) + mgTC(v.map { ($0.k, $0) }) }
func b3TC(_ a: [VlTC], _ b: VbTC) -> [VlTC] { a.map { f in if f.k == 1 { f } else { b.mk(f) } } }
func b4TC(_ a: [VlTC], _ b: VbTC) -> [VlTC] { a.map { f -> VlTC in if f.k == 1 { f } else { b.mk(f) } } }
func b5TC(_ a: [VlTC], _ b: VbTC) -> [VlTC] { let l: [VlTC] = a.map { f in return if f.k == 1 { f } else { b.mk(f) } }; return l }
func b6TC<S: Collection>(_ a: S, _ b: VbTC) -> [VlTC] where S.Element == VlTC { let l = Array(a.enumerated().map { (i, f) in if i == 1 { f } else { b.mk(f) } }); return l }

// MARK: td
protocol DmTD { var t: Int { get } }
enum DqTD: DmTD { case one, two; var t: Int { 1 } }
extension DmTD where Self == DqTD { static var assoc: DqTD { .one }; static func say(_ a: Int) -> DqTD { .two } }
func rsTD(_ m: some DmTD) {}
func rtTD(_ m: (Int) -> some DmTD) {}
func n1TD() { rsTD(.assoc) }
func n2TD() { rtTD({ _ in .assoc }) }
func n3TD() -> [any DmTD] { [DqTD.assoc, .assoc] }

// MARK: te
func a1TE(_ p: (Int) -> (a: Int?, b: Int)) -> Int { p(1).b }
func a2TE(_ p: (Int) -> Int) -> Int { p(1) }
func a3TE(_ p: (Int) -> [Int]) -> Int { p(1).count }
func b1TE() -> Int { a1TE { p in fatalError("x") } }
func b2TE() -> Int { a2TE { p in fatalError("x") } }
func b3TE() -> Int { a3TE { p in fatalError("x") } }
func b4TE() -> Int { a1TE { p in return fatalError("x") } }
func b5TE() -> Int { a2TE { _ in fatalError("x") } }
func b6TE() -> Int { a2TE { _ in fatalError() } }
func b7TE() -> Int { a2TE { p in fatalError() } }

// MARK: tf
struct LoTF { var v = 0 }
struct FxTF { var start: LoTF; var length: Int32; var text: String }
struct ArTF { func wi<T, R>(_ t: T.Type, _ c: ([T]) -> R) -> R { fatalError() } }
func diaTF(_ s: String, fixIts: [(start: LoTF, length: Int, text: String)]) {}
func c1TF(_ a: ArTF) { diaTF("x", fixIts: a.wi(FxTF.self) { $0.map { ($0.start, Int($0.length), $0.text) } }) }
func c2TF(_ a: [FxTF]) { diaTF("x", fixIts: a.map { ($0.start, Int($0.length), $0.text) }) }
func c3TF(_ a: ArTF) -> [(start: LoTF, length: Int)] { a.wi(FxTF.self) { $0.map { ($0.start, 1) } } }
struct OpTF { mutating func ra(_ a: Int, h: (Int) throws -> Void = { _ in }) rethrows { try h(a) }
  func rb(_ a: Int, h: (Int) throws -> Void = { _ in }) {}
  func rc(_ a: Int, h: (Int) throws -> Void = { throw $0 == 1 ? ErTF() : ErTF() }) {}
  func rd(_ a: Int, h: (Int) throws -> Int = { $0 }) {}
  func re(_ a: Int, h: @escaping (Int) throws -> Int = { x in let y = x; return y }) {} }
struct ErTF: Error { static func c7() {} }
func c4TF() { let o = OpTF(); o.rb(1) { _ in }; o.rd(1) { $0 }; o.rb(1, h: { _ in }) }
func c5TF() -> (Int) throws -> Int { let f1: (Int) throws -> Int = { $0 }; _ = f1; return { $0 } }
struct OqTF { var f: (Int) throws -> Int = { $0 } }
let g1: (Int) throws -> Int = { $0 }
func c6TF(_ f: (Int) throws -> Int = { $0 }, _ g: (() throws -> Void)? = { }, _ h: () throws -> Void = ErTF.c7) {}

func c8TF<T>(_ f: (T) throws -> Int = { _ in 1 }, _ t: T) {}

// MARK: tg
protocol SzTG { var e: Int { get } }
class SkTG { var z = 1 }
protocol SyTG { associatedtype C: SzTG; associatedtype D: SkTG; associatedtype E; var c: C { get }; var d: D { get }; var l: [C] { get }; var o: C? { get }; func f(_ a: Int) -> C; func g() -> (C, Int); func h() -> E; var me: Self { get }; subscript(i: Int) -> C { get }; var k: () -> C { get }; var t: C.Type { get }; var dd: [String: C] { get }; static func st() -> C }
func h1TG(_ s: any SyTG) -> Int { s.c.e + s.d.z + s.f(1).e + s[2].e + s.me.c.e }
func h2TG(_ s: any SyTG) -> Int { s.l.count + (s.o?.e ?? 1) + s.g().1 }
func h3TG(_ s: any SyTG) { let a = s.c; let b = s.l; let c = s.f; let d = s.k; let e = s.t; let f = s.h(); let g = s.g(); let h = s.dd; _ = (a, b, c, d, e, f, g, h) }
func h4TG(_ s: any SyTG.Type) -> any SzTG { s.st() }
func h5TG(_ s: some SyTG) -> Int { s.c.e + s.l.count + s.me.f(1).e }
protocol PpTG<A>: AnyObject { associatedtype A: SyTG; associatedtype B: AnyObject & SzTG; var a: A { get }; var b: B { get set }; func q() -> A.C }
func h6TG(_ s: any PpTG) { let a = s.a; let b = s.b; let c = s.q(); _ = (a, b, c); let d = s.a.c; _ = d }

// MARK: th
protocol SzTH { var e: Int { get } }
struct SuTH: SzTH { var e = 1; var l: [SuTH] = []; func m() -> [SuTH] { l }; var d: [String: SuTH] = [:] }
func h1TH(_ s: SuTH) -> [any SzTH] { s.l }
func h2TH(_ s: SuTH) -> [any SzTH] { s.m() }
func h3TH(_ s: SuTH) -> [any SzTH] { (s.l) }
func h4TH(_ s: SuTH) -> [String: any SzTH] { s.d }
func h5TH(_ s: [SuTH]) -> [any SzTH] { let a = s + [s[0]]; return s + a }
