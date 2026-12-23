// Errors that are kept, thrown on and turned into results; defer on each way out.
struct Err2: Error { let m: String; let at: Int }
func p1(_ s: String) throws -> Int { guard let n = Int(s) else { throw Err2(m: s, at: s.count) }; return n }
func a(_ l: [String]) -> (ok: [Int], bad: [Err2]) { var r: (ok: [Int], bad: [Err2]) = ([], []); for s in l { do { r.ok.append(try p1(s)) } catch let e as Err2 { r.bad.append(e) } catch { fatalError() } }; return r }
func b(_ l: [String]) throws -> Int { try l.map(p1).reduce(0, +) + (try l.first.map(p1) ?? 0) }
func c(_ f: () throws -> Int) -> Result<Int, any Error> { Result(catching: f).map { $0 + 1 } }
nonisolated(unsafe) var log = 0
func e() -> Int { (try? p1("2")) ?? (try? p1("4")).flatMap { $0 } ?? log }
class R { let n: Int; init(_ n: Int) throws { guard n > 0 else { throw Err2(m: "n", at: n) }; self.n = n }; func g() throws -> Self { if n > 5 { throw Err2(m: "g", at: 5) }; return self }; static func many(_ k: Int) throws -> [R] { try (0..<k).map { try R($0) } } }
func g() -> Int { (try? R(3).g().n) ?? (try? R.many(2).count) ?? -1 }
func h(_ x: inout [Int], _ i: Int) throws { x[i] = try p1("1"); x[try p1("0")] += try p1("1"); x.append(contentsOf: try c { 1 }.get()...3) }
