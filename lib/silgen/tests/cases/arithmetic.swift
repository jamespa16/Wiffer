// Operators of numbers, ranges and floating point.
func a(_ x: UInt8, _ y: Int32) -> UInt32 { UInt32(x) << 3 | UInt32(bitPattern: y) >> 2 & ~0xf0 ^ UInt32(truncatingIfNeeded: -1) }
func b(_ x: Int) -> (Int, Bool) { let (r, o) = x.multipliedReportingOverflow(by: 3); return (r &- 1, o) }
func c(_ x: Double, _ y: Float) -> Double { (x * 2.5 - Double(y)).squareRoot() / .pi + -x.rounded(.down) }
func d(_ x: Int, _ r: Range<Int>, _ c: ClosedRange<Int>) -> Bool { r.contains(x) || c ~= x || (x...).contains(3) || stride(from: 0, to: x, by: 2).contains(4) }
func e(_ x: UInt64) -> [UInt8] { withUnsafeBytes(of: x.bigEndian) { Array($0) } }
func f(_ x: Int8) -> Int { x < 0 ? Int(x.magnitude) : Int(x) % 7 }
let g: UInt = 0xffff_ffff, h = 1e3, i: Float = 0.1, j = -5, k: Int64 = .max
func l() -> Bool { !(g > 3) && h != 2 || j <= 0 && k == Int64.max }
