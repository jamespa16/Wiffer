// main
// functions that throw one type where any may be
struct Tf: Error { var c: Int }
struct Tg: Error { var s: String }
func gen<T, R, E: Error>(_ t: T, _ f: (T) throws(E) -> R) throws(E) -> R { try f(t) }
func ga<T, R, E: Error>(_ t: T, _ f: @escaping (T) throws(E) -> R) throws(E) -> R { try f(t) }
func u1(_ f: (Int) throws(Tf) -> UInt64, _ n: Int) -> UInt64 { do { return try gen(n, f) } catch { return UInt64(error.c) } }
func u2(_ f: (Int) throws(Tg) -> String, _ n: Int) -> String { do { return try gen(n, f) } catch { return error.s } }
func u3(_ f: @escaping (String) throws(Tg) -> String, _ n: String) -> String { do { return try ga(n, f) } catch { return error.s } }
func u4(_ f: @escaping (String) throws -> [Int], _ n: String) throws -> [Int] { try ga(n, f) }
func u5(_ a: [Int]) throws(Tf) -> [String] { try a.map { (i: Int) throws(Tf) -> String in if i > 1 { throw Tf(c: i) }; return "x" } }
