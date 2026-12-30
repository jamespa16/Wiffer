// Registers, buffers, bytes and checksums.
struct Regs { var ax: UInt64 = 0, bx: UInt64 = 0; subscript(_ n: Int) -> UInt64 { get { n == 0 ? ax : bx } set { if n == 0 { ax = newValue } else { bx = newValue } } } }
struct Flags: OptionSet { let rawValue: UInt32; static let p = Flags(rawValue: 1 << 0), w = Flags(rawValue: 1 << 1); static let all: Flags = [.p, .w]; init(rawValue: UInt32) { self.rawValue = rawValue } }
@inline(__always) func rd<T: FixedWidthInteger>(_ p: UnsafeRawPointer, _ at: Int, as: T.Type = T.self) -> T { T(littleEndian: p.loadUnaligned(fromByteOffset: at, as: T.self)) }
func be<T: FixedWidthInteger & UnsignedInteger>(_ b: UnsafeRawBufferPointer) -> T { var v: T = 0; for x in b.prefix(MemoryLayout<T>.size) { v = v << 8 | T(truncatingIfNeeded: x) }; return v }
func t1(_ p: UnsafeMutableRawPointer, _ n: Int) -> UInt32 { let q = p.bindMemory(to: UInt32.self, capacity: n / 4); var s: UInt32 = 0; for i in 0..<n >> 2 { s = s &+ q[i]; s ^= s << 13 | s >> 19 }; q.advanced(by: 1).pointee = s; q[2] |= 0x80; return ~s & 0xffff_ffff }
func t2(_ b: [UInt8]) -> (UInt16, Int32) { b.withUnsafeBytes { r in (be(r), Int32(bitPattern: rd(r.baseAddress!, 4))) } }
func t3(_ f: Flags) -> Bool { var g = f; g.insert(.w); g.remove(.p); g.formUnion([.p]); if g.isDisjoint(with: .all) || !f.contains([.p, .w]) { return false }; return g.union(f) == .all && f.rawValue & Flags.w.rawValue != 0 }
func t4(_ r: inout Regs) { r[0] &+= 1; r[1] <<= 4; r.ax = r[1] & ~0xfff | UInt64(Flags.w.rawValue); swap(&r.ax, &r.bx); withUnsafeMutablePointer(to: &r) { $0.pointee.ax = 3; $0.pointee[1] ^= 1 }; withUnsafeMutableBytes(of: &r.bx) { $0[0] = 1; $0.storeBytes(of: 7, as: UInt16.self) } }
func t5(_ x: UInt64) -> [UInt8] { (0..<8).reversed().map { UInt8(truncatingIfNeeded: x >> (UInt64($0) * 8)) } }
func t6(_ a: [UInt8], _ b: ArraySlice<UInt8>) -> Bool { a.count == b.count && zip(a, b).reduce(0 as UInt8) { $0 | ($1.0 ^ $1.1) } == 0 }
func t7(_ a: Int, _ b: Int) -> Int? { let (s, o) = a.addingReportingOverflow(b); if o { return nil }; let (h, l) = a.multipliedFullWidth(by: b); return h == 0 ? s : Int(bitPattern: l) }
func t8(_ s: StaticString, _ out: UnsafeMutableBufferPointer<UInt8>) -> Int { var n = 0; s.withUTF8Buffer { for c in $0 where n < out.count { out[n] = c; n += 1 } }; return n }
func t9(_ v: UInt32) -> String { let h = Array("0123456789abcdef".utf8); var o: [UInt8] = []; for i in stride(from: 28, through: 0, by: -4) { o.append(h[Int(v >> UInt32(i) & 15)]) }; return String(decoding: o, as: UTF8.self) }
func t10(_ c: UInt8) -> Int? { switch c { case UInt8(ascii: "0")...UInt8(ascii: "9"): Int(c - 48); case 0x41...0x46: Int(c) - 0x41 + 10; case let x where x | 0x20 >= 97 && x | 0x20 <= 102: Int(x | 0x20) - 87; default: nil } }
final class Lock<T> { private var v: T; private var held = false; init(_ v: T) { self.v = v }; func with<R, E: Error>(_ f: (inout T) throws(E) -> R) throws(E) -> R { held = true; defer { held = false }; return try f(&v) } }
enum Err: Error { case io(code: Int), eof; var isEnd: Bool { if case .eof = self { true } else { false } } }
func t11(_ l: Lock<[Int: String]>) throws(Err) -> Int { l.with { $0[1] = "a"; $0[2, default: ""] += "b" }; let n = try l.with { (d: inout [Int: String]) throws(Err) -> Int in guard let s = d.removeValue(forKey: 1) else { throw .eof }; return s.count }; return n + l.with { $0.count } }
func t12() -> Int { do { return try t11(Lock([:])) } catch .io(let c) where c > 3 { return c } catch .io { return 1 } catch { return error.isEnd ? 0 : 2 } }
struct Ring<T> { private var s: [T?]; private(set) var head = 0, n = 0; init(_ c: Int) { s = .init(repeating: nil, count: c) }; mutating func push(_ x: T) -> Bool { guard n < s.count else { return false }; s[(head + n) % s.count] = x; n += 1; return true }; mutating func pop() -> T? { guard n > 0 else { return nil }; defer { head = (head + 1) % s.count; n -= 1 }; let x = s[head]; s[head] = nil; return x } }
func t13() -> Int { var r = Ring<(Int, String)>(4); _ = r.push((1, "a")); if let (a, b) = r.pop() { return a + b.count }; while let x = r.pop(), x.0 > 1 { _ = x.1 }; return r.n }
func t14(_ p: UnsafePointer<UInt8>?, _ n: Int) -> String { guard let p, n > 0 else { return "" }; let b = UnsafeBufferPointer(start: p, count: n); return b.firstIndex(of: 0).map { String(decoding: b[..<$0], as: UTF8.self) } ?? String(decoding: b, as: UTF8.self) }
func t15(_ a: UInt, _ n: UInt = 4096) -> (UInt, UInt) { let m = n - 1; return ((a + m) & ~m, a & ~(n &- 1)) }
let table: [UInt32] = (0..<256).map { i in var c = UInt32(i); for _ in 0..<8 { c = c & 1 == 1 ? 0xedb8_8320 ^ (c >> 1) : c >> 1 }; return c }
func t16(_ d: some Sequence<UInt8>) -> UInt32 { ~d.reduce(~0) { table[Int(($0 ^ UInt32($1)) & 0xff)] ^ $0 >> 8 } }
func t17(_ m: [[Double]], _ v: [Double]) -> [Double] { m.map { r in zip(r, v).map(*).reduce(0, +) } + [v.max() ?? 0, -v[0], Double(v.count) / 2, v.map { $0 * $0 }.reduce(0, +).squareRoot()] }
func t18(_ x: Int64, _ s: Int) -> Int32 { Int32(clamping: x >> s) &+ Int32(truncatingIfNeeded: x.nonzeroBitCount + x.leadingZeroBitCount) - (x < 0 ? 1 : -1) }
func t19(_ d: [String: [Int]]) -> [(String, Int)] { d.mapValues { $0.reduce(0, +) }.filter { $0.value > 0 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { ($0.key, $0.value) } }
func t20(_ x: some BinaryInteger, _ y: any BinaryInteger) -> Bool { Int(x) == Int(y) && x == 3 && Int(truncatingIfNeeded: y) > 2 && x.isMultiple(of: 2) }
