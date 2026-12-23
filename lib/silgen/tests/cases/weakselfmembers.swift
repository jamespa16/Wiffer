enum E: Error { case one, two(String) }
func t(_ x: Int) throws(E) -> Int { if x == 1 { throw .one }; guard x < 5 else { throw .two("big") }; return x }
func a(_ x: Int) -> Int { do throws(E) { return try t(x) + t(x + 1) } catch { switch error { case .one: return 1; case .two(let s): return s.count } } }
func b(_ x: Int) throws(E) -> [Int] { var o: [Int] = []; for i in [x, 2] { o.append(try t(i)) }; return o }
func c(_ x: Int) -> Int? { try? t(x) }
func d(_ x: Int) -> Int { try! t(x) }
func e(_ f: () throws(E) -> Int) throws(E) -> Int { try f() }
func e2<F: Error>(_ f: () throws(F) -> Int) throws(F) -> Int { try f() }
func g(_ x: Int) throws(E) -> Int { defer { print("x") }; let v = try e { () throws(E) in try t(x) }; return v + (try e2 { () throws(E) in try t(x) }) + e2 { 3 } }
struct R { var v: Int { get throws(E) { try t(1) } }; init(_ x: Int) throws(E) { _ = try t(x) }; init?(q: Int) { if q == 0 { return nil }; try? self.init(q) } }
func h() -> Int { do throws(E) { let r = try R(2); return try r.v } catch .two(let s) where s.isEmpty { return 1 } catch .one { return 2 } catch { return 3 } }
func i(_ x: Result<Int, E>) throws(E) -> Int { try x.get() + (try x.map { $0 + 1 }.get()) }
