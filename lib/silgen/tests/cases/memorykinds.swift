// Spans, inline arrays and pointers.
struct Buf<let n: Int>: ~Copyable { var a: InlineArray<n, UInt8>; subscript(i: Int) -> UInt8 { get { a[i] } set { a[i] = newValue } } }
func a() -> Int { var b = Buf<4>(a: .init(repeating: 1)); b[2] = 7; return Int(b[2]) + 4 }
func b(_ s: Span<UInt8>) -> Int { var n = 0; for i in s.indices { n += Int(s[i]) }; return n }
func c(_ a: [UInt8]) -> Int { b(a.span) }
func d(_ p: UnsafeMutableRawPointer) -> UInt16 { p.storeBytes(of: 3, as: UInt32.self); return p.load(fromByteOffset: 2, as: UInt16.self) + p.assumingMemoryBound(to: UInt16.self)[1] }
func e() -> Int { let p = UnsafeMutablePointer<Int>.allocate(capacity: 2); defer { p.deallocate() }; p.initialize(repeating: 1, count: 2); p[1] += 2; let b = UnsafeBufferPointer(start: p, count: 2); return b.reduce(0, +) }
func f(_ x: inout [Int]) -> Int { withUnsafePointer(to: x[0]) { $0.pointee } + x.withUnsafeBufferPointer { $0.baseAddress![0] } }
func g(_ x: Int) -> Int { withUnsafeTemporaryAllocation(of: Int.self, capacity: 4) { $0[0] = x; return $0[0] } }
