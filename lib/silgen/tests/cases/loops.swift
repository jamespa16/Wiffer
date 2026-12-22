func ff(_ f: (Int) -> Void) { f(1) }
func a1(_ d: [Int], _ n: Int) { ff { y in let row = y * n; for k in 0..<3 where d[k] > d[row + k] { print1(k) } } }
func a2(_ d: [Int], _ n: Int) { ff { y in let row = y * n; for k in 0..<3 { print1(k + row) } } }
func a3(_ d: [Int], _ n: Int) { ff { y in let row = y * n; while true { if row > 3 { continue }; let lo = row * 2; if lo == 3 { continue }; print1(lo) } } }
func a4(_ d: [Int], _ n: Int) { let row = n; for r in 0..<3 { let lo = r; if lo == 3 { continue }; print1(lo + row) } }
func print1(_ x: Int) {}
private struct P1: Equatable { var a = 0; enum Q { case x, y }; func f() -> Q { .x }; static func make() -> P1 { P1() } }
func p1() -> Bool { P1.make() == P1() && P1().f() == .y }
func sw(_ s: String) -> Int { let t = s + "a"; switch t { case "http", "ws": return 1; case "b": return 2; default: return 3 } }
func sw2(_ s: String) -> Int { var t = s + "a"; t += "b"; switch t { case "http", "ws": return 1; case "b": return 2; default: return 3 } }
enum F { case raw, zlib, gzip, auto }
func de(_ f: F) -> Int { switch f { case .zlib: return 1; case .gzip, .raw: return 2; default: return 3 } }
func de2(_ f: F) -> Int { switch f { case .zlib: return 1; default: return 3 } }
struct IG { var r = F.raw; var n = 0; mutating func p() throws(E1) -> Bool { q(); switch r { case .zlib: if n < 4 { return false }; if n == 7 { throw E1.a }; n = 1; case .gzip: n = 2; default: n = 3 }; return true }; mutating func q() {} }
enum E1: Error { case a }
func loc(_ input: [Int]) -> Bool { let n = input.count; func st(_ p: Int, _ c: Int) -> Bool { p + 1 < n && input[p + 1] == c }; func eq(_ w: Int) -> Bool { n == w && st(w, 1) }; return st(1, 2) || eq(3) }
func cap(_ s: [Int]) -> Bool { var buffer: [Int] = [], p = 0; let c = s.count; while p < c { if s[p] == 1 && buffer.count > 2 { buffer.append(p) }; func look(_ x: Int) -> Bool { x < buffer.count || x == 1 && buffer[x] == 2 }; p += look(p) ? 1 : 2; if p > 5 && !buffer.isEmpty { buffer = [] } }; return buffer.isEmpty }
