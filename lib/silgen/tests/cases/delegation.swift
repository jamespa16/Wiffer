// main
enum E1 { case a, b; init?(x: Int) { if x == 1 { self = .a } else { return nil } }
  init(y: Int) { self = y == 0 ? .a : .b }
  init(z: Int) { self.init(y: z) } }
struct S1 { var a: Int; var b: Int; init(x: Int) { a = x; b = 2 }; init(y: Int) { self = S1(x: y) }
  init?(z: Int) { guard z > 0 else { return nil }; self.init(x: z) }
  mutating func inc() { a += 1; self = S1(x: a) } }
class K1 { var n: Int; init(_ x: Int) { n = x }
  convenience init() { self.init(4) }
  convenience init?(s: String) { if s.isEmpty { return nil }; self.init(s.utf8.count) } }
class K2: K1 { var m = 5; override init(_ x: Int) { m = x; super.init(x + 1); n = m } }
struct Get { var k: K1; var c: [Int] { [k.n] } }
func fs(_ g: Get, _ k: K1) -> [Int] { [g.c.count, g.k.n, k.n] }
func gs(_ g: [Get]) -> Int { g[0].c[1] + g[1].k.n }
func sum(_ a: Int...) -> Int { var t = 0; for x in a { t += x }; return t }
func ss(_ g: Get) -> Int { sum(g.c.count, 1, g.c[0]) }
func tup() -> (Int, String) { (1, "a") }
func ut() -> String { let (a, b) = tup(); let t = tup(); return a > t.0 ? b : t.1 }
func dict() -> [String: Int] { ["a": 1, "b": 2] }
func throwing(_ x: Int) throws -> Int { if x > 0 { throw E2.bad(x) }; return x }
enum E2: Error { case bad(Int), worse }
func catching() -> Int { do { return try throwing(1) + throwing(2) } catch E2.bad(let n) { return n } catch { return 0 } }
func opt(_ s: String?) -> Int { if let s, s.utf8.count > 2 { return 1 }; return s?.utf8.count ?? 7 }
func lab() -> Int { var i = 0; outer: while true { for j in 0..<4 { if j == 2 { continue outer }; i += j; if i > 9 { break outer } } }; return i }
func rep() -> Int { var i = 0; repeat { i += 1 } while i < 5; return i }
let gg = tup().0
print(fs(Get(k: K1()), K1(2)).count)
