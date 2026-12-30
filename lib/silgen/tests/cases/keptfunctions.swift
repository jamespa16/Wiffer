// Functions given where they are kept, in another abstraction.
class C { var n = 0 }
func es<A, B>(_ f: @escaping (A) -> B) {}
func ne<A, B>(_ f: (A) -> B) {}
func ei(_ f: @escaping (Int) -> Int) {}
func ni(_ f: (Int) -> Int) {}
struct S<T> { var f: (T) -> T }
func a() { let h: (Int) -> Int = { $0 }; es(h) }
func b() { let h: (Int) -> Int = { $0 }; ne(h) }
func c() { let h: (Int) -> Int = { $0 }; ei(h) }
func d() { let h: (Int) -> Int = { $0 }; ni(h) }
func e(_ h: @escaping (Int) -> Int) { es(h) }
func f(_ c: C) { es { [c] (x: Int) in x + c.n } }
func g(_ c: C) { ne { [c] (x: Int) in x + c.n } }
func i(_ c: C) { ei { [c] (x: Int) in x + c.n } }
func j(_ c: C) { ni { [c] (x: Int) in x + c.n } }
func k() -> [Int] { ["a"].map(\.count) }
func l() { es(\String.count) }
func m() { ne(\String.count) }
func n() { let h: (Int) -> Int = { $0 }; _ = S(f: h) }
func o() { let h: (Int) -> Int = { $0 }; let x: ((Int) -> Int)? = h; _ = x; let y: [(Int) -> Int] = [h]; _ = y }
func q(_ c: C) { es { [weak c] (x: Int) in x + (c?.n ?? 0) } }
