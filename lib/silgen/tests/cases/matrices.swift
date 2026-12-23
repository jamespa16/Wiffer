// A matrix with _read and _modify, exchanges, inout.
struct M { var r = 0, c = 0; var d: [Double]; init(_ r: Int, _ c: Int) { self.r = r; self.c = c; d = Array(repeating: 0, count: r * c) }
 subscript(i: Int, j: Int) -> Double { _read { yield d[i * c + j] } _modify { yield &d[i * c + j] } }
 static func * (a: M, b: M) -> M { var o = M(a.r, b.c); for i in 0..<a.r { for j in 0..<b.c { for k in 0..<a.c { o[i, j] += a[i, k] * b[k, j] } } }; return o }
 mutating func swap(_ i: Int, _ j: Int) { d.swapAt(i, j); (d[i], d[j]) = (d[j], d[i]); Swift.swap(&r, &c) } }
func a(_ m: inout M) { m[0, 1] *= 2; m.d[3] -= 1; withUnsafeMutablePointer(to: &m.r) { $0.pointee += 1 }; m.swap(m.r, m.c) }
var g = M(2, 2)
func b() { g[1, 1] += g[0, 0]; g.d.append(contentsOf: [1, 2]); g.d.removeAll { $0 > 1 }; g = g * g }
