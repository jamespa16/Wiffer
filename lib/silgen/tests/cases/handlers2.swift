// A table of handlers, observers, autoclosures, variadics.
typealias H = (Int, inout [Int]) -> Void
final class Bus { var hs: [String: [H]] = [:]; static let one = Bus(); private(set) var n = 0 { willSet { print("a") } didSet { if n != oldValue { fire("n") } } }
 func on(_ s: String, _ h: @escaping H) { hs[s, default: []].append(h) }
 func fire(_ s: String) { var o = [Int](); hs[s]?.forEach { $0(n, &o) }; for (i, h) in (hs[s] ?? []).enumerated() where i > 0 { h(i, &o) }; n = o.count }
 func bump() { n += 1; defer { n -= 1 }; guard n < 10 else { return }; n *= 2 } }
func a() { let b = Bus.one; var c = 0; b.on("n") { x, o in c += x; o.append(c) }; b.on("n") { [weak b] in $1.append($0 + (b?.n ?? 0)) }; b.bump(); print(c) }
func b(_ f: @escaping @autoclosure () -> Int, _ g: ((Int) -> Int)? = nil, h: Int..., i: some Collection<Int>) -> () -> Int { { f() + (g?(1) ?? 0) + h.count + i.count } }
func c() -> Int { b(3, { $0 + 1 }, h: 1, 2, i: [1])() + b(4, i: 1..<3)() }
func d(_ n: Int) -> Int { func fib(_ k: Int) -> Int { k < 2 ? k : fib(k - 1) + fib(k - 2) }; let m = { (k: Int) -> Int in fib(k) * n }; return m(3) }
