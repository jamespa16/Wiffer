// Noncopyable handles, a lock over them, a pair that is copyable if its parts are.
struct Lock<T: ~Copyable>: ~Copyable { private let p: UnsafeMutablePointer<T>; init(_ v: consuming T) { p = .allocate(capacity: 1); p.initialize(to: v) }; deinit { p.deinitialize(count: 1); p.deallocate() }
 borrowing func with<R: ~Copyable, E: Error>(_ f: (inout T) throws(E) -> R) throws(E) -> R { try f(&p.pointee) } }
struct Fd: ~Copyable { var n: Int; consuming func close() { discard self }; deinit { print("close") } }
func a() -> Int { let l = Lock([1, 2]); l.with { $0.append(3) }; return l.with { $0.count } }
func b(_ x: Int) -> Fd? { x > 0 ? Fd(n: x) : nil }
func c() { if let f = b(1) { f.close() }; let g = b(2); switch consume g { case .some(let f): print(f.n); case .none: break } }
func d(_ f: inout Fd?) -> Int { let n = f.take(); f = Fd(n: 3); return n?.n ?? 0 }
func e() -> Int { let l = Lock(Fd(n: 4)); return l.with { let o = $0.n; $0 = Fd(n: o + 1); return $0.n } }
struct Pair<A: ~Copyable, B: ~Copyable>: ~Copyable { var a: A; var b: B; consuming func swap() -> Pair<B, A> { Pair<B, A>(a: b, b: a) } }
extension Pair: Copyable where A: Copyable, B: Copyable {}
func g() -> Int { let p = Pair(a: Fd(n: 1), b: 2).swap(); return p.a + p.b.n }
func h() -> Int { let p = Pair(a: 1, b: "x"); let q = p; return p.a + q.swap().b }
