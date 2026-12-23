// Pointers and raw memory.
struct Hdr { var kind: UInt16, len: UInt16, next: UInt32 }
func a(_ p: UnsafeRawPointer, _ n: Int) -> UInt32 { var s: UInt32 = 0; for i in stride(from: 0, to: n, by: 8) { let h = p.loadUnaligned(fromByteOffset: i, as: Hdr.self); s &+= UInt32(h.kind) &+ h.next.bigEndian }; return s }
func b(_ a: [UInt8]) -> Int { a.withUnsafeBytes { r in r.bindMemory(to: UInt16.self).reduce(0) { $0 + Int($1) } } }
func c(_ a: inout [Int]) { a.withUnsafeMutableBufferPointer { p in for i in p.indices where i > 0 { p[i] &+= p[i - 1] }; p.swapAt(0, p.count - 1) } }
func d() -> Int { let p = UnsafeMutablePointer<Hdr>.allocate(capacity: 4); defer { p.deallocate() }; p.initialize(repeating: Hdr(kind: 1, len: 2, next: 3), count: 4); p[2].len += 5; p.pointee.kind = 7; (p + 1).pointee = p[2]; let r = p.advanced(by: 1).withMemoryRebound(to: UInt64.self, capacity: 1) { $0.pointee }; return Int(truncatingIfNeeded: r) + Int(p[1].len) }
func e(_ x: inout Hdr) -> UInt8 { withUnsafeMutablePointer(to: &x) { UnsafeMutableRawPointer($0).assumingMemoryBound(to: UInt8.self)[3] } }
func f(_ x: UInt64) -> [UInt8] { withUnsafeBytes(of: x.littleEndian) { Array($0) } }
func g(_ s: StaticString) -> Int { s.withUTF8Buffer { $0.count } + Int(s.utf8Start[0]) }
func h(_ p: UnsafeMutablePointer<UInt32>?, _ v: UInt32) -> Bool { guard let p, UInt(bitPattern: p) & 3 == 0 else { return false }; p.pointee |= v << 3; return p.pointee & 1 != 0 }
func i(_ s: String) -> Int { var s = s; return s.withUTF8 { b in b.lastIndex(of: 47) ?? -1 } }
func j() -> UInt { var t = (1, 2.5, UInt8(3)); return withUnsafePointer(to: &t.2) { UInt($0.pointee) } + withUnsafeMutableBytes(of: &t) { UInt($0.count) } }
