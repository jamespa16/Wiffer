// main
class K { var n = 1; init(_ x: Int) { n = x }
  convenience init() { self.init(4) } }
class L: K { let q: [Int]; override init(_ x: Int) { q = [x]; super.init(x); n = 3 }
  init?(maybe: Int) { if maybe == 0 { return nil }; q = []; super.init(maybe) } }
struct S { var a: Int; var b: [Int]
  init(_ x: Int) { a = x; b = [] }
  init(two: Int) { self.init(two); a = 2 }
  init?(f: Int) { if f == 0 { return nil }; self.init(f) } }
func d1() { var x = 1; defer { x += 1 }; x = 3; use(x) }
func use(_ x: Int) {}
func lf(_ a: [Int]) -> Int { var t = 0; func add(_ x: Int) { t += x + a.count }; add(1); add(2); return t }
func lf2() -> () -> Int { let z = 5; func g() -> Int { z }; return g }
func wk(_ k: K) -> () -> Int { return { [weak k] in k?.n ?? 0 } }
func uo(_ k: K) -> () -> Int { return { [unowned k] in k.n } }
func gen<T>(_ t: T, _ f: (T) -> T) -> T { let u = t; return f(u) }
func gc<T>(_ t: T) -> () -> T { { t } }
func loop(_ a: [String]) -> Int { var n = 0; for s in a where !s.isEmpty { n += s.utf8.count }; for i in 0..<3 { if i == 1 { continue }; n += i }; while n < 9 { n += 1; if n == 5 { break } }; repeat { n -= 1 } while n > 4; return n }
enum T1 { case x(Int, String), y(z: Int), w }
func sw(_ t: T1) -> Int { switch t { case .x(let a, _) where a > 1: return a; case .x(_, let s): return s.utf8.count; case .y(z: 3): return 1; case .y(let q): return q; case .w: break }; return 0 }
func si(_ n: Int) -> String { switch n { case 0: return "a"; case 1, 2: return "b"; case 3...5: return "c"; default: return "d" } }
func opt(_ a: Int?, _ b: Int?) -> Int { switch (a, b) { case (let x?, let y?): return x + y; case (nil, _): return 0; default: return 1 } }
struct V { subscript(i: Int) -> Int { get { i } set { use(newValue) } }; static var s = 4; static let k = [1]; lazy var z = 3 }
func vs(_ v: inout V) { v[1] = 2; v[2] += 1; V.s += V.k.count; use(v.z) }
func tt() { let (a, b) = (1, "s"); var (c, d) = (a, b); c = 2; d = "t"; (c, d) = (3, d); use(c); _ = d }
func vr(_ x: Int...) -> Int { x.count }
func cv() -> Int { vr(1, 2) + vr() }
func fe(_ s: String) -> Never { fatalError(s) }
func pc(_ x: Int, y: Int = 3) { precondition(x > y, "no") }
func dcall() { pc(1) }
func ptrs(_ p: UnsafeMutablePointer<UInt8>) { p[0] = 1; p.pointee += 2; let q = UnsafeRawPointer(p); use(Int(bitPattern: q)) }
func ap(_ a: [UInt8]) { rp(a); var b = a; rm(&b); var i: UInt8 = 0; rm(&i) }
func rp(_ p: UnsafePointer<UInt8>) {}
func rm(_ p: UnsafeMutablePointer<UInt8>) {}
func od(_ d: [Int: String]) -> String { if let x = d[1] { return x }; guard let y = d[2], y.utf8.count > 1 else { return "n" }; return y }
do { var top = 1; let f = { top += 1 }; f(); use(top) }
