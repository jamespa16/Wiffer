// What is done with `consuming` and `borrowing` parameters: fields, calls, writes, `switch`, generics.
final class C { var n = 0; let k = 1; func m() -> Int { n } }
struct In { var c: C; var i: Int }
struct S { var c: C; var i: Int; var n: In; var t: (C, Int); var o: C?; func b() -> Int { i }; func e() -> C { c }; var g: Int { i }; subscript(_ x: Int) -> C { c }; mutating func m() { i += 1 }; static func == (a: borrowing S, b: borrowing S) -> Bool { a.i == b.i } }
enum E { case a(C), b, c(Int) }
struct G<T> { var t: T; var i: Int; consuming func out() -> T { t }; borrowing func num() -> Int { i } }
func s1(_ s: borrowing S) -> C { let t = copy s; return t.c }
func s2(_ s: borrowing S) -> Int { s.n.i + s.n.c.n + s.c.k + s.t.1 }
func s3(_ s: borrowing S) -> Int { s.b() + s.g }
func s4(_ s: borrowing S) -> C { s.e() }
func s5(_ s: borrowing S) -> C { s[1] }
func s6(_ s: borrowing S) -> Int { s1(s).n + s2(s) }
func c1(_ s: consuming S) -> Int { s.n.i + s.n.c.n + s.c.k + s.t.1 }
func c2(_ s: consuming S) -> Int { s.b() + s.g }
func c3(_ s: consuming S) -> C { s.n.c = s.c; s.n.i += 2; s.m(); return s[1] }
func c4(_ s: consuming S) -> S { c5(s) }
func c5(_ s: consuming S) -> S { consume s }
func c6(_ c: consuming C) -> Int { c.n = 2; c.n += 1; return c.m() }
func c7(_ c: borrowing C) -> Int { c.n = 2; return c.m() }
func e1(_ e: borrowing E) -> Int { switch e { case .a(let c): return c.n; case .b: return 0; case .c(let i): return i } }
func e2(_ e: consuming E) -> Int { switch e { case .a(let c): return c.n; case .b: return 0; case .c(let i): return i } }
func o1(_ o: borrowing C?) -> Int { o?.n ?? 0 }
func o2(_ o: consuming C?) -> Int { if let o { return o.n }; o = nil; return 1 }
func i1(_ i: borrowing Int, _ j: borrowing Int) -> Int { i + j }
func i2(_ i: consuming Int) -> Int { i += 1; i = i * 2; return i }
func st(_ s: consuming String) -> String { s += "a"; return s }
func st2(_ s: borrowing String) -> Int { s.utf8.count }
func g1<T>(_ g: borrowing G<T>) -> Int { g.i + g.num() }
func g2<T>(_ g: consuming G<T>) -> T { g.out() }
func g3<T>(_ t: borrowing T, _ f: (borrowing T) -> Int) -> Int { f(t) }
func a1(_ a: consuming [Int]) -> [Int] { a.append(1); a[0] = 2; return a }
func a2(_ a: borrowing [Int]) -> Int { a.count + a[0] }
func ty(_ s: consuming S) throws -> S { if s.i == 0 { return s }; return s }
func ca(_ s: borrowing S) -> Bool { s == s }
func ex(_ e: consuming any Error) -> any Error { e }
