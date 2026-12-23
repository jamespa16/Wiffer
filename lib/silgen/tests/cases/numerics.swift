// Matrices, SIMD, overflow, rounding.
struct Mat { let r: Int, c: Int; var g: [Double]; init(_ r: Int, _ c: Int, _ f: (Int, Int) -> Double = { _, _ in 0 }) { self.r = r; self.c = c; g = []; g.reserveCapacity(r * c); for i in 0..<r { for j in 0..<c { g.append(f(i, j)) } } }
 subscript(i: Int, j: Int) -> Double { get { g[i * c + j] } set { g[i * c + j] = newValue } }
 static func * (a: Mat, b: Mat) -> Mat { assert(a.c == b.r, "sizes"); return Mat(a.r, b.c) { i, j in (0..<a.c).reduce(0) { $0 + a[i, $1] * b[$1, j] } } }
 var t: Mat { Mat(c, r) { self[$1, $0] } }; mutating func swapRows(_ a: Int, _ b: Int) { for j in 0..<c { let x = self[a, j]; self[a, j] = self[b, j]; self[b, j] = x } } }
func a() -> Double { var m = Mat(2, 2) { Double($0 * 2 + $1) }; m.swapRows(0, 1); m[0, 0] += 1; m[1, 1] = -m[1, 1]; return (m * m.t)[0, 1] }
func b(_ v: SIMD4<Float>, _ w: SIMD4<Float>) -> Float { let x = v * w + .one; return x.sum() + x[0].squareRoot() + (x .> 0).hashValue2 }
extension SIMDMask { var hashValue2: Float { Float(scalarCount) } }
func c(_ x: Double) -> Double { var t = x, s = x, n = 1.0; while t.magnitude > 1e-9 { t *= -x * x / ((2 * n) * (2 * n + 1)); s += t; n += 1 }; return s.isNaN ? 0 : max(-1, min(1, s)) }
func d(_ a: Int, _ b: Int) -> (Int, Bool) { let (p, o) = a.multipliedReportingOverflow(by: b); let (q, r) = p.quotientAndRemainder(dividingBy: 7); return (q &+ r &<< 2 ^ ~a, o) }
func e(_ x: Float) -> Int { Int(x.rounded(.down)) + Int(bitPattern: UInt(x.bitPattern)) + (x == .infinity ? 1 : 0) + Int(exactly: x)!.leadingZeroBitCount }
