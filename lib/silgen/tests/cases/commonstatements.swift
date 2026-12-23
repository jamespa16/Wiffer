enum F: Error { case x, y(Int) }
struct S { var s = ""; var n = 0; var c: C? = nil }
final class C { var s = S(); var kids: [C] = []; var f: ((Int) throws(F) -> S)? = nil; subscript(i: Int) -> S { get { s } set { s = newValue } } }
struct Seq: Sequence, IteratorProtocol { var n = 3; mutating func next() -> S? { n -= 1; return n > 0 ? S(n: n) : nil } }
func t(_ i: Int) throws(F) -> S { if i > 2 { throw .y(i) }; return S() }
func a(_ c: C) -> Int { do throws(F) { let x = try t(1); c.s = try t(2); return x.n } catch .x { return 1 } catch let e { switch e { case .y(let n) where n > 2: return n; default: return 0 } } }
func b(_ c: C, _ i: Int) throws(F) -> S { defer { c.s.n += 1 }; for (k, s) in Seq().enumerated() where k != i { if s.n == 2 { continue }; c[k] = try t(k); if k > 5 { break } }; if let f = c.f { return try f(i) }; return try t(i) }
func d(_ c: C) -> [String] { var out: [String] = []; outer: for k in c.kids { for j in k.kids { guard let s = j.s.c?.s.s, !s.isEmpty else { continue outer }; out.append(s) } }; return out }
func e<T>(_ x: T, _ f: (T) throws -> S) rethrows -> S { var s = try f(x); s.c?[0].n += 1; s.c?.kids[0].s = try f(x); return s }
func f(_ s: inout S, _ i: Int) -> String { let old = s; repeat { s.n += 1; if s.n == i { s = old } } while s.n < i; return s.n > 1 ? s.s : "\(s.n)-\(old.s)" }
func g(_ c: C?) -> S? { while let k = c, k.s.n < 4 { k.s.n += 1; if let l = k.kids.first?.s { return l } }; return c.map(\.s) }
func h(_ i: Int) -> S { let s = switch i { case 0: S(); case 1...3: if i > 2 { S(n: 2) } else { S(n: 1) }; default: try! t(i) }; return s }
func j(_ c: C) -> (S, C?) { let (a, b) = (c.s, c.kids.last); var r = (a, b); r.0.s += "x"; swap(&r.0, &c.s); return r }
func k(_ c: C) -> () -> Int { weak var w = c; unowned let u = c; var n = 0; func inc() -> Int { n += u.s.n; return n }; return { [w] in inc() + (w?.s.n ?? 0) } }
func l<X, Y>(_ x: X?, _ y: Y, _ f: (X, Y) -> Y) -> (Y, Bool) { guard let x else { return (y, false) }; let z = f(x, y); return (f(x, z), true) }
func m(_ a: [S]) -> [String: [Int]] { var d: [String: [Int]] = [:]; for s in a { d[s.s, default: []].append(s.n) }; return d }
func n(_ a: [S]) -> Int { a.lazy.filter { $0.n > 1 }.map { $0.c?.kids.count ?? 0 }.reduce(into: 0) { $0 += $1 } }
