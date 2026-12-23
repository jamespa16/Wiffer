// Raw memory, bit fields, page tables.
struct Ptr<T> { let p: UnsafeMutablePointer<T>; let n: Int; init(_ n: Int, _ v: T) { p = .allocate(capacity: n); self.n = n; p.initialize(repeating: v, count: n) }
 subscript(i: Int) -> T { unsafeAddress { precondition(i < n); return UnsafePointer(p + i) } nonmutating unsafeMutableAddress { p + i } }
 func each(_ f: (inout T) -> Void) { for i in 0..<n { f(&p[i]) } }; func free() { p.deinitialize(count: n); p.deallocate() } }
func a() -> Int { let q = Ptr(3, [1]); defer { q.free() }; q[0].append(2); q.each { $0[0] += 1 }; q[1] = q[0]; return q[1].count + q[2][0] }
struct Bits { var w: UInt64 = 0; subscript(r: Range<Int>) -> UInt64 { get { w >> UInt64(r.lowerBound) & (1 << UInt64(r.count) - 1) } set { let m: UInt64 = (1 << UInt64(r.count) - 1) << UInt64(r.lowerBound); w = w & ~m | newValue << UInt64(r.lowerBound) & m } }; subscript(b: Int) -> Bool { get { w & 1 << UInt64(b) != 0 } set { self[b..<b + 1] = newValue ? 1 : 0 } } }
func b(_ x: inout Bits) -> UInt64 { x[0..<4] = 9; x[4..<8] += 2; x[9].toggle(); x[1] = x[9] || x[2]; return x[0..<16] }
struct Pte { var raw: UInt64; private func f(_ b: Int) -> Bool { raw >> b & 1 == 1 }; var present: Bool { get { f(0) } set { raw = newValue ? raw | 1 : raw & ~1 } }; var addr: UInt64 { get { raw & 0x000f_ffff_ffff_f000 } set { raw = raw & ~0x000f_ffff_ffff_f000 | newValue } } }
func c(_ t: UnsafeMutablePointer<Pte>, _ va: UInt64, _ alloc: () -> UInt64?) -> UnsafeMutablePointer<Pte>? { var t = t; for l in stride(from: 3, to: 0, by: -1) { let i = Int(va >> UInt64(12 + 9 * l) & 511); if !t[i].present { guard let p = alloc() else { return nil }; t[i] = Pte(raw: p); t[i].present = true }; guard let n = UnsafeMutablePointer<Pte>(bitPattern: UInt(t[i].addr)) else { return nil }; t = n }; return t + Int(va >> 12 & 511) }
func d(_ b: UnsafeRawPointer) -> (UInt16, UInt32) { (b.load(fromByteOffset: 2, as: UInt16.self).bigEndian, b.loadUnaligned(fromByteOffset: 5, as: UInt32.self).byteSwapped) }
@inline(never) func e(_ x: UInt8) -> UInt8 { x.reversedBits() }
extension FixedWidthInteger { func reversedBits() -> Self { var r: Self = 0, x = self; for _ in 0..<Self.bitWidth { r = r << 1 | x & 1; x >>= 1 }; return r } }
