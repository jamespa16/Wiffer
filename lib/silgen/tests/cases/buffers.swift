// A ring in raw memory, hashes over pointers, SIMD, numbers from bytes.
@frozen public struct Vec { @usableFromInline var x: SIMD4<Float>; @inlinable public init(_ a: Float) { x = SIMD4(repeating: a) }; @inlinable public static func + (a: Vec, b: Vec) -> Vec { var r = a; r.x += b.x; return r } }
struct Ring: ~Copyable { private let b: UnsafeMutableBufferPointer<UInt8>; private var r = 0, w = 0; init(_ n: Int) { b = .allocate(capacity: n); b.initialize(repeating: 0) }; deinit { b.deallocate() }
 mutating func put(_ x: UInt8) -> Bool { let n = (w + 1) % b.count; if n == r { return false }; b[w] = x; w = n; return true }
 mutating func get() -> UInt8? { guard r != w else { return nil }; defer { r = (r + 1) % b.count }; return b[r] } }
func a() -> Int { var r = Ring(4); var n = 0; while r.put(UInt8(n)) { n += 1 }; while let x = r.get() { n += Int(x) }; return n }
func b(_ p: UnsafePointer<UInt8>, _ n: Int) -> UInt32 { var h: UInt32 = 2166136261; for i in 0..<n { h = (h ^ UInt32(p[i])) &* 16777619 }; return h }
func c(_ s: String) -> UInt32 { var s = s; return s.withUTF8 { b($0.baseAddress!, $0.count) } }
func d(_ x: UInt32) -> (UInt8, UInt8) { let b = withUnsafeBytes(of: x.littleEndian) { ($0[0], $0.load(fromByteOffset: 1, as: UInt8.self)) }; return b }
func e(_ a: [UInt8]) -> UInt64 { a.withUnsafeBytes { r in var v: UInt64 = 0; for i in stride(from: 0, to: min(8, r.count), by: 1) { v |= UInt64(r[i]) << (8 * UInt64(i)) }; return v } }
func f(_ x: Int) -> String { String(x, radix: 16, uppercase: true) + String(UnicodeScalar(UInt8(ascii: "a"))) }
