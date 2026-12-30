// A matrix over any number, powers of it, operators of its own precedence.
struct Mat<T: Numeric> { let r: Int, c: Int; var d: [T]; init(_ r: Int, _ c: Int, _ f: (Int, Int) -> T = { _, _ in 0 }) { self.r = r; self.c = c; d = (0..<r * c).map { f($0 / c, $0 % c) } }
 subscript(i: Int, j: Int) -> T { get { d[i * c + j] } set { d[i * c + j] = newValue } }; subscript(row i: Int) -> ArraySlice<T> { get { d[i * c..<(i + 1) * c] } set { d.replaceSubrange(i * c..<(i + 1) * c, with: newValue) } }
 static func * (a: Self, b: Self) -> Self { precondition(a.c == b.r); return Self(a.r, b.c) { i, j in (0..<a.c).reduce(into: 0) { $0 += a[i, $1] * b[$1, j] } } }; static func += (a: inout Self, b: Self) { for i in a.d.indices { a.d[i] += b.d[i] } }; static prefix func - (a: Self) -> Self { var o = a; for i in o.d.indices { o.d[i] *= T(exactly: -1)! }; return o }
 mutating func swap(_ i: Int, _ j: Int) { (self[row: i], self[row: j]) = (self[row: j], self[row: i]) }; var t: Self { Self(c, r) { self[$1, $0] } } }
extension Mat: Equatable where T: Equatable {}
extension Mat where T: FixedWidthInteger { func pow(_ n: Int) -> Self { var o = Self(r, r) { $0 == $1 ? 1 : 0 }, b = self, n = n; while n > 0 { if n & 1 == 1 { o = o * b }; b = b * b; n >>= 1 }; return o } }
func fib(_ n: Int) -> UInt64 { Mat<UInt64>(2, 2) { $0 + $1 == 2 ? 0 : 1 }.pow(n)[0, 1] }
precedencegroup Pipe { associativity: left higherThan: AssignmentPrecedence }
infix operator |>: Pipe
func |> <A, B>(_ a: A, _ f: (A) -> B) -> B { f(a) }
func pipe() -> Int { [3, 1, 2] |> { $0.sorted() } |> { $0.map { $0 * 2 } } |> { $0.reduce(0, +) } }
