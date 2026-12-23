// A noncopyable type with deinit, borrowed, consumed, in optionals.
struct Pool: ~Copyable { private var p: UnsafeMutablePointer<Int>; let n: Int; init(_ n: Int) { p = .allocate(capacity: n); self.n = n; p.initialize(repeating: 0, count: n) }; deinit { p.deinitialize(count: n); p.deallocate() }
 borrowing func sum() -> Int { var s = 0; for i in 0..<n { s += p[i] }; return s }; mutating func set(_ i: Int, _ v: Int) { p[i] = v }; consuming func end() -> Int { let s = sum(); return s }; subscript(i: Int) -> Int { get { p[i] } nonmutating set { p[i] = newValue } } }
func a() -> Int { var q = Pool(3); q.set(1, 4); q[2] = 5; q[2] += 1; let r = q[1]; if r > 3 { return q.end() }; return r + q.sum() }
func b(_ p: consuming Pool) -> Pool { p.set(0, 1); return p }
func c(_ f: (borrowing Pool) -> Int) -> Int { let p = Pool(1); return f(p) + f(b(Pool(2))) }
struct Holder: ~Copyable { var a: Pool?; var b: Pool; mutating func take() -> Pool? { a.take() }; consuming func split() -> Pool { b } ; mutating func rep() { a = Pool(3); b = Pool(1) } }
func d() -> Int { var h = Holder(a: Pool(1), b: Pool(2)); let t = h.take(); h.rep(); if let t { return t.sum() }; return c { $0.sum() } + h.split().n }
enum Ex: Error { case x }
func e(_ x: Int) throws(Ex) -> Pool { let p = Pool(x); if x > 2 { throw .x }; return p }
func f() -> Int { do { let p = try e(1); return p.sum() } catch { return 0 } }
