// Typed errors through closures, defer and nested functions.
enum E1: Error { case a(Int), b }
struct E2: Error { var why: String, code = 0 }
func p(_ n: Int) throws(E1) -> Int { if n < 0 { throw .a(n) }; if n == 0 { throw .b }; return n * 2 }
func q(_ n: Int) throws(E2) -> Int { do { return try p(n) } catch .a(let k) { throw E2(why: "neg", code: k) } catch { throw E2(why: "zero") } }
func r<T, X: Error>(_ n: T, _ f: (T) throws(X) -> T) throws(X) -> T { defer { log += 1 }; return try f(f(n)) }
nonisolated(unsafe) var log = 0
func s(_ n: Int) -> Int { do { return try r(n, p) } catch { switch error { case .a(let k): return k; case .b: return 0 } } }
func t(_ n: Int) -> Int { let x = r(n) { $0 + 1 }; return x + ((try? r(n) { v throws(E1) in try p(v) }) ?? -1) }
func u(_ ns: [Int]) throws(E1) -> [Int] { var o: [Int] = []; for n in ns { func step() throws(E1) { defer { o.append(0) }; o.append(try p(n)) }; try step() }; return o }
func v(_ ns: [Int]) -> Result<Int, E1> { Result { () throws(E1) in var t = 0; for x in try u(ns) { t += x }; return t } }
func w(_ ns: [Int]) -> String { switch v(ns).mapError({ e in E2(why: "\(e)" == "" ? "" : "x") }) { case .success(let n): "\(n)"; case .failure(let e): e.why } }
struct L<X: Error> { var f: (Int) throws(X) -> Int; func call(_ n: Int) throws(X) -> Int { try f(n) }; func map(_ g: @escaping (Int) -> Int) -> L<X> { L { (n) throws(X) in g(try f(n)) } } }
func x(_ n: Int) -> Int { let l = L(f: p).map { $0 + 1 }; do { return try l.call(n) } catch .b { return -1 } catch { return -2 } }
