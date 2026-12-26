// Noncopyable types, spans, values of generic parameters.
struct Matrix<let r: Int, let c: Int, T: Numeric> { var d: InlineArray<r, InlineArray<c, T>>; init(_ x: T) { d = .init(repeating: .init(repeating: x)) }; subscript(_ i: Int, _ j: Int) -> T { get { d[i][j] } set { d[i][j] = newValue } }; static var size: Int { r * c }
 func mul<let k: Int>(_ o: Matrix<c, k, T>) -> Matrix<r, k, T> { var m = Matrix<r, k, T>(.zero); for i in 0..<r { for j in 0..<k { var s = T.zero; for q in 0..<c { s += self[i, q] * o[q, j] }; m[i, j] = s } }; return m } }
extension Matrix where r == c { static var one: Self { var m = Self(0); for i in 0..<r { m[i, i] = 1 }; return m } }
func t1() -> Int { let a = Matrix<2, 3, Int>(1), b = Matrix<3, 2, Int>(2); let c = a.mul(b); return c[0, 0] + Matrix<4, 4, Int>.one[1, 1] + Matrix<2, 5, Int8>.size + type(of: c).size }
struct Fixed<let n: Int>: ~Copyable { var a: InlineArray<n, UInt8> = .init(repeating: 0); var i = 0; mutating func put(_ x: UInt8) -> Bool { guard i < n else { return false }; a[i] = x; i += 1; return true }; consuming func done() -> Int { i }; borrowing func sum() -> Int { var s = 0; for k in a.indices { s += Int(a[k]) }; return s } }
func t2() -> Int { var f = Fixed<8>(); for i in 0..<9 where !f.put(UInt8(i)) { return f.sum() }; let g: [3 of Int] = [1, 2, 3]; return f.done() + g[1] + g.count }
struct Handle: ~Copyable { let fd: Int; init?(_ n: Int) { if n < 0 { return nil }; fd = n }; deinit { _ = fd }; consuming func into() -> Int { let x = fd; discard self; return x }; static func open(_ n: Int) throws(Bad) -> Handle { guard let h = Handle(n) else { throw .neg(n) }; return h } }
enum Bad: Error, Equatable { case neg(Int), none }
struct Pool: ~Copyable { var h: Handle?; mutating func take() -> Handle? { let x = h.take(); return x }; mutating func swap(_ o: consuming Handle) { h = consume o }; var has: Bool { h != nil } }
func t3() -> Int { do { var p = Pool(h: try .open(3)); if let x = p.take() { return x.into() }; p.swap(try Handle.open(4)); switch consume p.h { case .some(let y): return y.fd; case nil: return 0 } } catch .neg(let n) { return n } catch { return error == .none ? 1 : 2 } }
func with<T: ~Copyable, R: ~Copyable, E: Error>(_ x: borrowing T, _ f: (borrowing T) throws(E) -> R) throws(E) -> R { try f(x) }
func t4(_ h: borrowing Handle) -> Int { with(h) { $0.fd } + with(h) { (x: borrowing Handle) in x.fd * 2 } }
enum List<T: ~Copyable>: ~Copyable { case end; case more(T, UnsafeMutablePointer<List<T>>) ; var isEnd: Bool { switch self { case .end: true; case .more: false } }; borrowing func len() -> Int { switch self { case .end: 0; case .more(_, let p): 1 + p.pointee.len() } } }
extension List: Copyable where T: Copyable { func first() -> T? { if case .more(let x, _) = self { x } else { nil } } }
func t5(_ l: List<Int>) -> Int { (l.first() ?? 0) + l.len() + (l.isEnd ? 1 : 0) }
func t6(_ s: Span<UInt8>, _ m: inout MutableSpan<UInt8>) -> Int { var n = 0; for i in s.indices { n += Int(s[i]); m[i] = s[i] &+ 1 }; return n + s.extracting(1..<2).count + m.count }
func t7(_ a: [UInt8]) -> Int { let s = a.span; return s.isEmpty ? 0 : Int(s[0]) + a.withUnsafeBufferPointer { $0.count } + a.span.bytes.byteCount }
