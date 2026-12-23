struct Sy { var name: String; var used = false; var n = 0 }
struct Tr { var used = false; var n: Int32 = 0 }
final class Vec<T> { var a: [T] = []; subscript(i: Int) -> T { get { a[i] } set { a[i] = newValue } }; subscript(i: Int32) -> T { get { a[Int(i)] } set { a[Int(i)] = newValue } } }
final class As { var symbols: [Sy] = []; var trs: [Tr] = []; var v = Vec<Tr>(); var vs = Vec<Sy>(); private var nn: [[Bool]] = []
  func f1(_ i: Int) -> String { symbols[i].name }
  func f2(_ i: Int) -> String { "a\(symbols[i].name)b" }
  func f3(_ i: Int) -> Int32 { trs[i].n }
  func f4(_ i: Int) -> Int32 { v[i].n }
  func f5(_ i: Int) -> String { vs[i].name }
  func f6(_ i: Int) { v[i].n = 3 }
  func f7(_ i: Int) { v[i].n += 3; vs[i].name += "x"; vs[i].used = true }
  func f8(_ i: Int) -> Bool { i == 3 && !nn[i][i] }
  func f9(_ i: Int) -> Bool { if !v[i].used { return true }; return nn[i][i + 1] }
  func f10(_ i: Int) { precondition(i == 3); precondition(i > 3, "x"); assert(i > 1); fatalError("a\(i)") }
}
func g1(_ s: [Sy], _ i: Int) -> String { "a\(s[i].name)b" }
func g2(_ s: [[Bool]], _ i: Int) -> Bool { i == 2 && s[i][i] }
func g3(_ s: [[Bool]], _ i: Int) -> Bool { s[i][i] }
func g4(_ s: Vec<Tr>, _ i: Int) -> Bool { s[i].used }
func g5(_ s: Vec<[Int]>, _ i: Int) -> Int { s[i][i] + s[i].count }
enum K { static let none: UInt32 = 1; static let some: UInt32 = 2; static func name(_ t: UInt32) -> Int { switch t { case none: return 1; case some: return 2; default: return 3 } } ; static func isN(_ t: UInt32) -> Bool { t == none } }
private final class Pv { var x = 0; init() {} }
func pv() -> Int { Pv().x }
func l1(_ s: [Int]) -> Int { let a = s, b = "x"; var c = 0; func w() -> String { b + "\(a.count)" }; func u(_ i: Int) -> Int { c += i; return a[i] + w().utf8.count }; let u0 = u(1); let s = "\(w()) \(w())"; return u0 + c + s.utf8.count }
func l2(_ r: Int, _ out: inout [UInt8]) throws(E2) { let sym = "s", k = 3; func w() -> String { sym }; func s32(_ v: Int) throws(E2) { if v > k { throw E2(m: w()) }; out[k] = UInt8(v) }; func s8(_ v: Int) throws(E2) { out[k] = 1; if v > 3 { throw E2(m: sym) } }; switch r { case 1: try s32(r); case 2: try s8(r); default: break } }
struct E2: Error { var m: String }
struct It { var a: Int; enum Q { case sym(Int), num, add, sub }; var items: [Q] = []; var isS: Int { for i in items { if case .sym = i { return 1 } }; return 0 }; var isN: Int { for i in items { if case .num = i { return 1 } }; return 0 } }
struct Gv<T> { var a: [T]; @inline(__always) func at(_ i: Int) -> T { precondition(i >= 0 && i < a.count); return a[i] } }
func gv() -> Int { Gv(a: [1]).at(0) }
