// Closures: captured variables, inout, generic contexts, results of closures.
struct St<T> { var items: [T] = []; mutating func each(_ f: (inout T) -> Void) { for i in items.indices { f(&items[i]) } }; func folded<R>(_ r: R, _ f: (R, T) throws -> R) rethrows -> R { var r = r; for x in items { r = try f(r, x) }; return r }; func by<K: Hashable>(_ k: (T) -> K) -> [K: [T]] { var o: [K: [T]] = [:]; for x in items { o[k(x), default: []].append(x) }; return o } }
func counter(_ n: Int) -> (up: () -> Int, down: (Int) -> Void) { var c = n; func up() -> Int { c += 1; return c }; return (up, { c -= $0 }) }
func a() -> Int { let (u, d) = counter(3); d(2); let x = u(); let c = counter(x); c.down(1); return c.up() + u() }
func b() -> Int { var s = St(items: [1, 2, 3]); var t = 0; s.each { t += $0; $0 *= t }; let k = s.folded("") { $0 + String($1) }; return k.count + (s.by { $0 & 1 }[1]?.count ?? 0) + t }
func compose<A, B, C>(_ f: @escaping (A) -> B, _ g: @escaping (B) -> C) -> (A) -> C { { g(f($0)) } }
func c() -> String { let f = compose({ (x: Int) in x + 1 }, { "\($0)" }); let g = compose(f, \.count); return f(1) + String(g(99)) }
func d(_ xs: [Int]) -> [Int] { let k = xs.count; var seen: Set<Int> = []; return xs.filter { seen.insert($0 % k).inserted }.map { [k] in $0 * k }.sorted { a, b in a > b } }
final class Q { var hs: [String: (Int) -> Int] = [:]; var last: Int?; func on(_ n: String, _ f: @escaping (Int) -> Int) -> Self { hs[n] = f; return self }; func fire(_ n: String, _ x: Int) -> Int { last = hs[n]?(x); return last ?? hs["*"]?(x) ?? 0 } }
func e() -> Int { var log: [Int] = []; let q = Q().on("a") { log.append($0); return $0 + 1 }.on("*") { [n = log.count] _ in n }; return q.fire("a", 5) + q.fire("b", 1) + log.count }
func f(_ g: ((Int) -> Int)?, _ h: @autoclosure () -> Int = 3) -> Int { g?(h()) ?? g.map { $0(1) } ?? h() }
func g() -> Int { f(nil) + f({ $0 }) + f({ x in let y = x; return y * 2 }, 4) + { (a: Int, b: Int) -> Int in a - b }(5, 6) + ({ 1 }() as Int) }
func h(_ n: Int) -> Int { func fib(_ k: Int) -> Int { k < 2 ? k : fib(k - 1) + go(k - 2) }; func go(_ k: Int) -> Int { k > n ? 0 : fib(k) }; return go(n) }
