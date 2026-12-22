struct P { var a: Int; var s = ""; init(_ a: Int) { self.a = a }; func m(_ x: Int) -> Int { a + x }; static func s(_ x: Int) -> P { P(x) }; mutating func bump(_ n: inout Int, by k: Int...) throws -> String { a += n; return s } }
class K { var t = [1]; func go(_ s: String) -> K { t.append(s.utf8.count); return self }; init() {}; class func make(_ n: Int) -> K { K() }; required init(n: Int) { t = [n] } }
final class L: K { override func go(_ s: String) -> K { let f = super.go; return f(s) } }
protocol Q { func q(_ a: Int) -> Self; static var z: Self { get } }
func f(_ l: [Int], _ k: K) -> Int { let p = P(3); let g = P.m; let h = p.m; let mk = K.make; let ini = K.init(n:); let go = k.go; _ = go("a"); _ = k.go("x").go; _ = ini(3); _ = mk(1); return l.map(p.m).count + l.map(P.init).count + l.map(P.s).count + g(p)(3) + h(1) + ["a"].map(k.go).count }
func gen<T: Q>(_ t: T, _ l: [Int]) -> [T] { let one = t.q; let all = T.q; return l.map(t.q) + [one(1), all(t)(2)] }
func add(_ l: [Int], _ d: [String]) -> Int { l.reduce(0, +) + l.reduce(0) { $0 + $1 } + d.sorted(by: <).count + d.map(K0.init).count }
struct V { var run: (Int) -> Int; var opt: ((Int) -> Int)?; func call() -> Int { run(1) + (opt?(2) ?? 0) } }
func vs(_ p: P) -> V { var v = V(run: p.m, opt: p.m); v.opt = P(1).m; v.opt = nil; v.opt = { $0 + 1 }; return v }
struct K0 { var s: String; init(_ s: String) { self.s = s } }
