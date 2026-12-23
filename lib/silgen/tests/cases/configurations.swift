// Closures that change a value, key paths with writes, optional tuples.
struct Conf { var name = "a", n = 1, tags: Set<String> = [], sub: Sub? = nil; struct Sub { var on = false; var list: [Int] = [1] }; init() {}; init(_ b: (inout Conf) -> Void) { b(&self) }; func with<V>(_ k: WritableKeyPath<Conf, V>, _ v: V) -> Conf { var c = self; c[keyPath: k] = v; return c } }
func a() -> Conf { Conf { $0.name = "b"; $0.n += 2; $0.tags.insert("x"); $0.sub = .init(on: true) }.with(\.n, 3).with(\.sub!.on, false) }
func b(_ c: Conf) -> [String] { [c].map(\.name) + c.tags.map { $0 }.filter(\.isEmpty) + [c.sub?.on == true ? "on" : "off"] }
func c(_ xs: [Conf]) -> [String: Int] { xs.reduce(into: [:]) { $0[$1.name, default: 0] += $1.n } }
func d(_ x: Int?, _ y: String) -> String { let s = x.map(String.init) ?? "none"; let (p, q) = (y.isEmpty, x == nil); if p, !q { return s } else if q { return y }; return "\(s)-\(y)\(p ? "" : "!")" }
func e(_ v: [Int]) -> (min: Int, max: Int)? { guard var lo = v.first else { return nil }; var hi = lo; for x in v.dropFirst() { lo = min(lo, x); hi = max(hi, x) }; return (lo, hi) }
func f() -> Int { if let (a, b) = e([1, 2]) { return a + b }; let r = e([3]); return r?.max ?? r!.min }
