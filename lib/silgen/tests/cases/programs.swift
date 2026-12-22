// what programs do: files, strings, closures over state, generics with constraints
struct Slot { var name = ""; var size = 0; var data: [UInt8]? }
enum Cmd { case open(path: String, mode: Int), close, read(UnsafeMutableRawBufferPointer), list([String]) }
func run(_ c: Cmd) -> Int {
  switch c {
  case .open(let p, 1): return p.utf8.count
  case .open(path: let p, mode: let m) where m > 2: return p.count + m
  case .open: return 0
  case .close: return -1
  case .read(let b): b[0] = 1; return b.count
  case .list(let l): return l.reduce(0) { $0 + $1.utf8.count }
  }
}
func split(_ s: String) -> [Substring] { s.split(separator: " ") }
func bytes(_ s: String) -> [UInt8] { Array(s.utf8) + [0] }
func with(_ s: String) -> Int { var t = s; return t.withUTF8 { $0.count } }
func ptr(_ a: [UInt8]) -> UInt8 { a.withUnsafeBufferPointer { $0.isEmpty ? 0 : $0[0] } }
func mutp(_ a: inout [UInt8]) { a.withUnsafeMutableBytes { $0.storeBytes(of: 7, as: UInt32.self) } }
func hex(_ v: UInt64) -> String { var out = ""; for i in stride(from: 60, through: 0, by: -4) { let d = Int((v >> UInt64(i)) & 15); out.append(d < 10 ? Character(UnicodeScalar(UInt8(48 + d))) : "x") }; return out }
func dict() -> Int { var d: [String: Slot] = [:]; d["a"] = Slot(name: "a"); d["a"]?.size = 3; d["b", default: Slot()].size += 2; if let i = d.index(forKey: "a") { d.remove(at: i) }; for (k, v) in d { use(k); use2(v) }; return d.count }
func use(_ s: String) {}; func use2(_ s: Slot) {}
func opt(_ s: Slot?) -> Int { s?.data?.count ?? s?.name.utf8.count ?? -1 }
func swapp(_ a: inout [Int]) { a.swapAt(0, 1); swap(&a[0], &a[1]); a[2...].sort(); a.sort { $0 > $1 }; a = a.map { $0 * 2 }.filter { $0 > 3 } }
extension Array where Element == UInt8 { mutating func put(_ v: UInt16) { append(UInt8(truncatingIfNeeded: v)); append(UInt8(v >> 8)) }; var sum: Int { var t = 0; for x in self { t += Int(x) }; return t } }
func interp(_ n: Int, _ s: String) -> String { "n=\(n) s=\(s)\n" }
func gd(_ x: Int?) -> Int { guard let x, x != 0 else { return 0 }; guard case 1...9 = x else { return 1 }; return x }
typealias Handler = (Int, String) -> Bool
final class Loop { var handlers: [Handler] = []; var last: Handler?; weak var up: Loop?; unowned(unsafe) var me: Loop; init(_ l: Loop) { me = l }
  func on(_ h: @escaping Handler) { handlers.append(h); last = h }
  func fire(_ n: Int) -> Bool { for h in handlers where h(n, "x") { return true }; if let last { return last(n, "") }; return last?(1, "y") ?? false } }
func lp(_ l: Loop) { var n = 0; l.on { [weak l] i, s in n += i; return l != nil && !s.isEmpty }; l.on { [unowned l] _, _ in l.handlers.isEmpty } }
func tern(_ a: Bool, _ s: [String]) -> String { let r = a ? s[0] : (s.last ?? "none"); return r + (a ? "1" : "2") }
func tup(_ a: [(Int, String)]) -> String { for (i, (n, s)) in a.enumerated() where i == n { return s }; let (q, r) = 7.quotientAndRemainder(dividingBy: 2); return String(q) + "\(r)" }
func asm() -> UInt32 { let p = UnsafeMutablePointer<UInt32>.allocate(capacity: 2); defer { p.deallocate() }; p.initialize(repeating: 1, count: 2); p[1] = p.pointee &+ 1; return p[1].byteSwapped }
struct Bits: OptionSet { let rawValue: UInt8; static let a = Bits(rawValue: 1); static let b: Bits = [.a, Bits(rawValue: 2)] }
func bits(_ b: Bits) -> Bool { b.contains(.a) || b == .b || b.union([.a]).isEmpty }
enum Err: Error { case bad(String), eof }
func th(_ n: Int) throws(Err) -> Int { if n == 0 { throw .eof }; return n }
func ca(_ n: Int) -> String { do { return "\(try th(n))" } catch .bad(let s) { return s } catch { return "eof" } }
enum Color: UInt8, CaseIterable { case red = 1, green, blue = 9 }
func col(_ x: UInt8) -> Int { guard let c = Color(rawValue: x) else { return -1 }; return Int(c.rawValue) + Color.allCases.count }
