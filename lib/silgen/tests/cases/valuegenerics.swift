// Values as generic parameters, inline arrays, spans.
struct Buf<let N: Int>: ~Copyable { var a: InlineArray<N, UInt8>; var n = 0; init() { a = InlineArray(repeating: 0) }; mutating func put(_ x: UInt8) -> Bool { guard n < N else { return false }; a[n] = x; n += 1; return true }; var cap: Int { N }; subscript(i: Int) -> UInt8 { a[i] } }
func a() -> Int { var b = Buf<4>(); while b.put(UInt8(b.n)) {}; var t = 0; for i in 0..<b.cap { t += Int(b[i]) }; return t }
func b(_ s: Span<Int>) -> Int { var t = 0; for i in s.indices { t += s[i] }; return t }
func c(_ a: [Int]) -> Int { b(a.span) }
func d(_ a: inout [UInt8]) { var m = a.mutableSpan; for i in m.indices { m[i] ^= 0xff } }
struct Grid<let W: Int, let H: Int> { var c: [Int] = Array(repeating: 0, count: W * H); static var size: Int { W * H }; subscript(x: Int, y: Int) -> Int { get { c[y * W + x] } set { c[y * W + x] = newValue } } }
func g() -> Int { var g = Grid<2, 3>(); g[1, 2] = 5; return g[1, 2] + Grid<2, 3>.size }
