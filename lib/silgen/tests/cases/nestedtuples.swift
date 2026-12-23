// Tuples in tuples in memory.
func a<T>(_ x: ((Int, String), T, (T, (Int, Int)))) -> T { let y = x; let ((n, s), t, (u, (p, q))) = y; _ = (n, s, u, p, q); return t }
func b<T>(_ f: () -> ((Int, String), T, (T, (Int, Int)))) -> Int { let ((n, s), t, (u, (p, q))) = f(); _ = (t, u); return n + s.count + p + q }
func c<T>(_ a: [((Int, String), T)]) -> Int { var n = 0; for ((i, s), t) in a { n += i + s.count; _ = t }; for x in a { n += x.0.0 }; return n }
func d<T>(_ a: ((Int, String), T), _ f: (((Int, String), T)) -> Int) -> Int { f(a) }
func e<T>(_ t: T) -> Int { d(((1, "a"), t)) { $0.0.0 + $0.0.1.count } }
func f<T>(_ a: ((Int, String), T)) -> ((Int, String), T) { a }
