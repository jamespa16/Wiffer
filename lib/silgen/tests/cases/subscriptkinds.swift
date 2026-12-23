// Subscripts: generic, of dictionaries with defaults, swapped.
struct Matrix { var s: [Double]; let w: Int; subscript(r: Int, c: Int) -> Double { get { s[r * w + c] } set { s[r * w + c] = newValue } }; subscript<T: BinaryInteger>(_ r: T) -> Double { s[Int(r)] } }
func a(_ m: inout Matrix) { m[1, 2] += 3; m[0, 0] = m[UInt8(2)]; (m[0, 1], m[1, 0]) = (m[1, 0], m[0, 1]) }
func b(_ d: inout [String: [Int]]) { d["a", default: []].append(1); d["b"]?.removeLast(); d["c"] = nil; d["e"]?[0] += 1 }
func c(_ x: inout [Int]) { x[0...2] = [1, 2]; x.withUnsafeMutableBufferPointer { $0[0] = 1 }; x.swapAt(0, 1); x += [3] }
