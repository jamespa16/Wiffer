// Events read from bytes, metatypes of protocols.
protocol Ev { static var tag: Int { get }; init(_ b: inout Rd) throws(RErr) }
enum RErr: Error { case eof, tag(Int) }
struct Rd { let d: ArraySlice<UInt8>; var p: Int; init(_ d: [UInt8]) { self.d = d[...]; p = 0 }; mutating func u8() throws(RErr) -> UInt8 { guard p < d.endIndex else { throw .eof }; defer { p += 1 }; return d[p] }; mutating func int<T: FixedWidthInteger>(_: T.Type = T.self) throws(RErr) -> T { var v: T = 0; for _ in 0..<(T.bitWidth / 8) { v = v << 8 | T(truncatingIfNeeded: try u8()) }; return v } }
struct KeyEv: Ev { static let tag = 1; var c: UInt16; init(_ b: inout Rd) throws(RErr) { c = try b.int() } }
struct MouseEv: Ev { static var tag: Int { 2 }; var x, y: Int32; init(_ b: inout Rd) throws(RErr) { (x, y) = (try b.int(), try b.int(Int32.self)) } }
let kinds: [any Ev.Type] = [KeyEv.self, MouseEv.self]
func rd<E: Ev>(_ b: inout Rd, _: E.Type) throws(RErr) -> E { let t = Int(try b.u8()); guard t == E.tag else { throw .tag(t) }; return try E(&b) }
func a() -> Int { var r = Rd([1, 0, 65, 2, 0, 0, 0, 1, 0, 0, 0, 2]); do { let k = try rd(&r, KeyEv.self), m = try rd(&r, MouseEv.self); return Int(k.c) + Int(m.x + m.y) } catch { switch error { case .eof: return -1; case .tag(let t): return t } } }
func b() -> Int { kinds.count }
func c(_ t: any Ev.Type) -> Int { t.tag }
