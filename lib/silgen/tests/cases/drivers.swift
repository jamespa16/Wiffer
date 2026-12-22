// kernel-like things: pointers, statics, tuples, globals, operators
@_extern(c, "outb") func outb(_ p: UInt16, _ v: UInt8)
@_cdecl("isr") func isr(_ g: UnsafeMutableRawPointer?) { guard let f = g?.assumingMemoryBound(to: Fr.self) else { return }; f.pointee.a &+= 1; tab[Int(f.pointee.b & 3)]?(f) }
struct Fr { var a: UInt64 = 0, b: UInt64 = 0; var t: (UInt8, UInt8, UInt16) = (0, 0, 0) }
nonisolated(unsafe) var tab: [((UnsafeMutablePointer<Fr>) -> Void)?] = Array(repeating: nil, count: 4)
nonisolated(unsafe) var glob = Fr()
nonisolated(unsafe) var ptr: UnsafeMutablePointer<Fr>? = nil
let consts: (a: Int, b: String) = (1, "x")
enum Reg { static let base: UInt = 0x1000; static var cur: Int = 0; static func at(_ i: Int) -> UnsafeMutablePointer<UInt32> { UnsafeMutablePointer(bitPattern: base + UInt(i) * 4)! } }
struct Flags: OptionSet { let rawValue: UInt32; static let a = Flags(rawValue: 1); static let b = Flags(rawValue: 1 << 1); static let all: Flags = [.a, .b] }
func f1(_ x: inout Fr) { x.t.0 = 1; x.t.2 |= 4; (x.a, x.b) = (x.b, x.a); swap(&x.a, &x.b); glob.t.1 += 1; Reg.cur += 1; Reg.at(3).pointee = 7; Reg.at(1)[2] &= ~1 }
func f2() -> UInt64 { withUnsafeMutablePointer(to: &glob) { ptr = $0; return $0.pointee.a } }
func f3(_ p: UnsafeRawPointer, _ n: Int) -> UInt32 { var s: UInt32 = 0; for i in stride(from: 0, to: n, by: 4) { s ^= p.loadUnaligned(fromByteOffset: i, as: UInt32.self) }; return s }
func f4(_ f: Flags) -> Int { switch f { case .a: 1; case [.a, .b]: 2; case _ where f.contains(.b): 3; default: 0 } }
func f5(_ a: UInt8, _ b: Int) -> (Int, UInt8)? { let (r, o) = a.multipliedReportingOverflow(by: 3); if o { return nil }; return b > 0 ? (b, r) : (Int(truncatingIfNeeded: r), a) }
func f6(_ s: StaticString) { s.withUTF8Buffer { for b in $0 { outb(0x3f8, b) } } }
func f7<T: FixedWidthInteger & UnsignedInteger>(_ v: T, _ out: (UInt8) -> Void) { var v = v; repeat { out(UInt8(truncatingIfNeeded: v % 10) + 48); v /= 10 } while v != 0 }
final class Dev { unowned(unsafe) let up: Dev?; var kids: [Dev] = []; let name: StaticString; var irq: UInt8? { didSet { if let i = irq { outb(1, i) } } }
  init(_ u: Dev?, _ n: StaticString) { up = u; name = n; u?.kids.append(self) }
  func walk(_ f: (Dev, Int) -> Bool, _ d: Int = 0) -> Bool { if f(self, d) { return true }; for k in kids where k.walk(f, d + 1) { return true }; return false }
  subscript(_ i: Int) -> Dev? { get { kids.indices.contains(i) ? kids[i] : nil } set { if let n = newValue { kids[i] = n } else { kids.remove(at: i) } } }
  static let root = Dev(nil, "root"); lazy var buf = [UInt8](repeating: 0, count: 8); deinit { kids.removeAll() } }
func f8() { let d = Dev(Dev.root, "x"); d.irq = 3; d[0] = nil; d[0]?.irq = 4; d.buf[2] = 1; _ = d.walk({ (x, _) in x === d }); d.kids[0].kids[0].irq? += 1; Dev.root.kids.last?.buf.append(1); f7(UInt32(3)) { outb(1, $0) } }
typealias Handler = @convention(c) (Int32) -> Int32
let hs: [Handler] = [{ $0 + 1 }, { -$0 }]
func f9(_ i: Int) -> Int32 { let h: Handler? = i < 2 ? hs[i] : nil; return h?(3) ?? hs[0](1) }
struct Ring<T> { private var s: UnsafeMutablePointer<T>; let cap: Int; var h = 0, n = 0; init(_ c: Int) { s = .allocate(capacity: c); cap = c }; mutating func push(_ x: T) -> Bool { guard n < cap else { return false }; (s + (h + n) % cap).initialize(to: x); n += 1; return true }
  mutating func pop() -> T? { if n == 0 { return nil }; defer { h = (h + 1) % cap; n -= 1 }; return (s + h).move() }; var isEmpty: Bool { n == 0 }; func each(_ f: (T) throws -> Void) rethrows { for i in 0..<n { try f(s[(h + i) % cap]) } } }
func fa() { var r = Ring<Dev>(4); _ = r.push(Dev.root); while let x = r.pop() { x.irq = nil }; r.each { $0.irq = 1 }; var q = Ring<(Int, String)>(2); _ = q.push((1, "a")); if let (a, b) = q.pop() { _ = b; Reg.cur = a } }
