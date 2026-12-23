// Casts and patterns that cast; conformances that Embedded Swift lacks; function types as expressions.

// MARK: f
struct FaultF: Error {}
func aF() { _ = (() -> Void).self; _ = ((Int, String) throws(FaultF) -> [Int]).self; _ = [(Int) -> Int](); _ = [String: (inout Int) -> Void]() }
func bF() { let f: [(Int) -> Int] = [{ $0 + 1 }]; _ = Array<(Int) -> Int>(f); _ = (@convention(c) (Int32) -> Int32).self; _ = Optional<() -> Void>.none; _ = (() -> () -> Int).self }
func cF(_ v: any CustomDebugStringConvertible, _ w: any CustomStringConvertible, _ h: any Error) -> String { "\(v.debugDescription)" + w.description }

// MARK: m
class BM {}
class DM: BM, CustomStringConvertible { var description: String { "DM" } }
protocol PM: AnyObject {}
enum KM { case b(BM?), n }
struct NCM: ~Copyable { var x = 1 }
func c1M(_ b: BM?) -> Bool { b is DM }
func c2M(_ b: BM??) -> Bool { b is DM }
func c3M(_ b: BM) -> Bool { b is DM? }
func c4M(_ b: [BM]) -> Bool { b is [DM] }
func c5M(_ b: [BM]?) -> Bool { b is [DM] }
func c6M(_ b: BM?) -> Bool { b is DM? }
func c7M(_ b: [Int: BM]) -> Bool { b is [Int: DM] }
func p1M(_ b: BM?) -> Int {
    switch b {
    case is DM: return 1
    case let d as BM: _ = d; return 2
    default: return 0
    }
}
func p2M(_ b: BM??) -> Int {
    switch b {
    case let d as DM: _ = d; return 1
    case let d as DM?: _ = d; return 2
    default: return 0
    }
}
func p3M(_ k: KM) -> Bool { if case .b(let d as DM) = k { _ = d; return true }; return false }
func p4M(_ k: (BM?, Int)) -> Bool { if case (is DM, 1) = k { return true }; return false }
func p5M(_ a: AnyObject?) -> Bool { if case let d as DM = a { _ = d; return true }; return false }
func p6M(_ a: (any PM & BM)?) -> (any PM & BM)? { a }
func i1M(_ a: [Int], _ r: Range<Int>, _ c: ContiguousArray<Int>) -> String { "\(a) \(r) \(c) \(a.count)" }
struct SM {
    var v: Int { struct W { var a = 1 }; let w = W(); return w.a }
    var o: Int { get { enum E { case a }; let e = E.a; _ = e; return 1 } set { struct V { var q = 1 }; let v = V(); _ = v.q } }
    var d: Int = 1 { didSet { struct V { var q = 1 }; let v = V(); _ = v.q } }
    subscript(i: Int) -> Int { struct W { var a = 1 }; let w = W(); return w.a }
}
func c8M(_ a: [BM?]) -> Bool { a[0] is DM }
func c9M(_ a: BM??) -> DM?? { a as? DM? }
func c10M(_ a: Any?, _ b: AnyObject?) -> Bool { a is Int || b is BM? }
func p7M(_ a: [BM??]) -> Int { var n = 0; for case let d as DM in a { _ = d; n += 1 }; return n }
func p8M(_ a: BM?) { guard case is DM = a else { return }; while case let d as DM = a { _ = d; break } }

// MARK: g
protocol CtxG {}
final class BBG { var index = 0 }
struct TCG: CtxG {}
final class FnG { }
struct TstG { init(_ name: String, _ run: @escaping (FnG, [Int], TCG) -> Void) {} }
protocol CLSG: Sequence, CustomStringConvertible {}
extension CLSG { public var description: String { "" } }
extension LazySequence: CLSG, CustomStringConvertible where Base: CLSG {}
extension LazyMapSequence: CLSG, CustomStringConvertible where Base: CLSG {}
struct POBG<C: CtxG>: CLSG { let f: FnG; let c: C; func makeIterator() -> PItG { PItG() } }
final class PItG: IteratorProtocol { func next() -> BBG? { nil } }
extension FnG { func pob<C: CtxG>(_ c: C) -> POBG<C> { POBG(f: self, c: c) } }
extension Sequence { public var first: Element? { first(where: { _ in true }) } }
let tG = TstG("a") {
  function, arguments, context in

  let po = function.pob(context)
  print("post-order: \(po.map { $0.index })")
  print("reverse post-order: \(po.reversed().map { $0.index })")
  for block in po {
    print("first: \(block.index)")
    break
  }
}

// MARK: ck1
struct RCK1 { var x = 1 }
func c1CK1(_ a: RCK1) -> Int { let f: InlineArray<2, RCK1> = [RCK1(x: 1), a]; return f[0].x }

// MARK: ck2
struct RCK2 { var x = 1 }
@discardableResult func opnCK2(_ i: Int, path: Int? = nil) -> (window: RCK2?, message: String) { (nil, "") }
final class WMCK2 { var open: (Int) -> Void = { w in
    opnCK2(w, path: nil) } }

// MARK: ck2c
@discardableResult func opnCK2C(_ i: Int) -> (a: Int, b: String) { (1, "") }
func hCK2C(_ f: (Int) -> Void) { f(1) }
func tCK2C() { hCK2C { w in opnCK2C(w) }; hCK2C { opnCK2C($0) }; let g: () -> Void = { opnCK2C(1) }; g() }
struct SCK2C { var f: () -> Void = { opnCK2C(1) } }

// MARK: ck3
struct ShCK3 { func readLine() -> String { "a" }; mutating func step() -> String { let t = readLine(); return t } }

// MARK: ck4
func c4CK4(_ i: UnsafeMutablePointer<UInt64>, _ e: @convention(c) (UnsafeMutableRawPointer?) -> Void) {
  withUnsafeMutablePointer(to: &i.pointee) { putCK4(UnsafeMutableRawPointer($0).assumingMemoryBound(to: UInt64.self), UInt64(UInt(bitPattern: unsafeBitCast(e, to: Int.self)))) } }
func putCK4(_ p: UnsafeMutablePointer<UInt64>, _ v: UInt64) {}

// MARK: ck5
struct DgCK5 { func withUnsafeBytes<T>(_ f: (UnsafeRawBufferPointer) throws -> T) rethrows -> T { fatalError() } }
func c5CK5(_ d: DgCK5) -> (UInt64, UInt64)? { func h(_ i: Int) -> (UInt64, UInt64)? { if i == 1 { return nil }; return d.withUnsafeBytes { $0.loadUnaligned(as: (UInt64, UInt64).self) } }; guard let k = h(1) else { return nil }; return k }

// MARK: ck6
func c6CK6(_ i: Int?) -> Bool { let a = i.map { if case 1 = $0 { return true }; return false } == true; return a }

// MARK: v
class IV {}
final class JV: IV {}
struct OV { var i: IV }
extension Sequence where Element == OV {
  func a<T: IV>(of: T.Type) -> T? { one?.i as? T }
  func b<T: IV>(of: T.Type) -> T? { let x = one?.i; return x as? T }
  var one: OV? { nil }
}
func cV<T: IV>(_ i: IV?, _ t: T.Type) -> T? { i as? T }
func dV(_ i: IV?) -> JV? { i as? JV }
func eV<T>(_ i: IV?, _ t: T.Type) -> T? { i as? T }
func fV<T>(_ i: Int?, _ t: T.Type) -> T? { i as? T }
func gV<T: IV>(_ i: IV?, _ t: T.Type) -> Bool { i is T }
func hV<T>(_ i: T?) -> Int? { i as? Int }

// MARK: cd
nonisolated(unsafe) var g: @convention(c) () -> Void = {}
func fCD(_ e: @convention(c) () -> Void) { let x = e; g = e; _ = x }
func idCD<T>(_ t: T) -> T { t }
func f2CD(_ e: @convention(c) () -> Void) { g = idCD(e); let h: () -> Void = { e() }; _ = h }
func f3CD(_ e: @convention(thin) () -> Void) { _ = idCD(e) }
func f4CD(_ e: (@convention(c) () -> Void)?) { _ = idCD(e) }
struct SCD { var a: @convention(c) () -> Void; init(_ a: @convention(c) () -> Void) { self.a = a } }
func tCD(_ a: @convention(c) (@convention(c) () -> Void) -> Void) { let b: (@convention(c) @escaping () -> Void) -> Void = a; _ = b; fCD(SCD({}).a) }
