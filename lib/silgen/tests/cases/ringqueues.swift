// Containers behind a protocol of noncopyable types, a lock around a value.
protocol Storage: ~Copyable { associatedtype K; mutating func put(_ k: K); mutating func take() -> K?; var n: Int { get } }
struct Stack<K>: Storage { private var a: [K] = []; init() {}; mutating func put(_ k: K) { a.append(k) }; mutating func take() -> K? { a.popLast() }; var n: Int { a.count } }
struct Ring<K>: Storage, ~Copyable { private let p: UnsafeMutablePointer<K?>; private let cap: Int; private var h = 0; private(set) var n = 0; init(_ c: Int) { cap = c; p = .allocate(capacity: c); p.initialize(repeating: nil, count: c) }; deinit { p.deinitialize(count: cap); p.deallocate() }
 mutating func put(_ k: K) { precondition(n < cap); p[(h + n) % cap] = k; n += 1 }; mutating func take() -> K? { guard n > 0 else { return nil }; defer { h = (h + 1) % cap; n -= 1 }; return p[h].take() } }
func drain<S: Storage & ~Copyable>(_ s: inout S, _ f: (S.K) -> Void) { while let k = s.take() { f(k) } }
func bfs(_ g: [[Int]], _ s: Int) -> [Int?] { var d = [Int?](repeating: nil, count: g.count), q = Ring<Int>(g.count); d[s] = 0; q.put(s); while let u = q.take() { for v in g[u] where d[v] == nil { d[v] = d[u]! + 1; q.put(v) } }; return d }
func a() -> Int { var r = Ring<String>(4), s = Stack<String>(), t = 0; for x in ["a", "bb", "ccc"] { r.put(x); s.put(x) }; drain(&r) { t = t * 10 + $0.utf8.count }; drain(&s) { t = t * 10 + $0.utf8.count }; return t + s.n }
struct Lock<V: ~Copyable>: ~Copyable { private let p: UnsafeMutablePointer<V>; init(_ v: consuming V) { p = .allocate(capacity: 1); p.initialize(to: v) }; borrowing func with<R, E: Error>(_ f: (inout V) throws(E) -> R) throws(E) -> R { try f(&p.pointee) }; deinit { p.deinitialize(count: 1); p.deallocate() } }
func c() -> Int { let l = Lock(Ring<Int>(3)); l.with { $0.put(4); $0.put(5) }; return l.with { ($0.take() ?? 0) * $0.n } }
