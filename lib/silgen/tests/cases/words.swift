// Integers: wrapping, shifts, conversions, words of other widths, and constants.
let table: [UInt32] = (0..<256).map { i in var c = UInt32(i); for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }; return c }
enum K { static let mask: UInt64 = (1 << 52) - 1; static let big = Int.max / 2; static var on = false }
func crc(_ b: some Sequence<UInt8>) -> UInt32 { ~b.reduce(~0) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) } }
func a(_ x: UInt64, _ y: UInt64) -> (UInt64, UInt64) { let (h, l) = x.multipliedFullWidth(by: y); let (s, o) = l.addingReportingOverflow(1); return (h &+ (o ? 1 : 0), s) }
func b(_ x: Int32) -> UInt8 { UInt8(truncatingIfNeeded: x) &+ UInt8(clamping: x) | (UInt8(exactly: x).map { $0 << 1 } ?? 0) }
func c(_ x: Double) -> Int { let b = x.bitPattern, e = Int(b >> 52 & 0x7FF) - 1023, m = b & K.mask; return x.isNaN ? 0 : x < 0 ? -Int(-x) : e + Int(m >> 40) + Int(x.rounded(.up)) }
func d(_ a: inout UInt32, _ r: Int) { a = a &<< UInt32(r) | a &>> (32 &- UInt32(r)); a &*= 5; a ^= .max; a %= 1000; a >>= 2 }
func e(_ x: Int, _ y: Int) -> Int { x / (y == 0 ? 1 : y) + x % 7 - -y + abs(x) + max(x, y, 3) + min(x, y) + x.signum() + y.leadingZeroBitCount + x.nonzeroBitCount + (x & ~y) }
func f(_ s: String) -> UInt16? { var v: UInt16 = 0; for c in s.utf8 { let d: UInt8 = switch c { case 48...57: c - 48; case 97...102: c - 87; default: 255 }; guard d != 255, !v.multipliedReportingOverflow(by: 16).overflow else { return nil }; v = v << 4 + UInt16(d) }; return v }
func g(_ x: UInt16) -> [UInt8] { [UInt8(x >> 8), UInt8(x & 0xFF)] + [x.byteSwapped].flatMap { [UInt8($0 & 255)] } }
func h(_ x: Float, _ y: Double) -> Double { Double(x) * .pi + y.squareRoot() - Double(Int8(3)) + (y > 0 ? y : -y).truncatingRemainder(dividingBy: 2) + 1e-3 }
struct F16: ExpressibleByIntegerLiteral, AdditiveArithmetic { var r: Int32; init(integerLiteral v: Int32) { r = v << 16 }; init(r: Int32) { self.r = r }; static var zero: F16 { 0 }; static func + (a: F16, b: F16) -> F16 { F16(r: a.r &+ b.r) }; static func - (a: F16, b: F16) -> F16 { F16(r: a.r &- b.r) }; static func * (a: F16, b: F16) -> F16 { F16(r: Int32(truncatingIfNeeded: Int64(a.r) * Int64(b.r) >> 16)) } }
func i(_ a: [F16]) -> F16 { a.reduce(.zero, +) * 2 - 1 }
