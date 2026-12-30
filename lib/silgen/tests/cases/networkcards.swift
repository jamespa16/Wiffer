// A driver behind a protocol with registers as an enum.
protocol Dev: AnyObject { associatedtype Reg: RawRepresentable where Reg.RawValue == UInt16; var base: UInt { get }; func rd(_ r: Reg) -> UInt32; func wr(_ r: Reg, _ v: UInt32) }
extension Dev { func rd(_ r: Reg) -> UInt32 { UnsafePointer<UInt32>(bitPattern: base + UInt(r.rawValue))!.pointee }; func wr(_ r: Reg, _ v: UInt32) { UnsafeMutablePointer<UInt32>(bitPattern: base + UInt(r.rawValue))!.pointee = v }
 func modify(_ r: Reg, _ f: (inout UInt32) -> Void) { var v = rd(r); f(&v); wr(r, v) }; func wait(_ r: Reg, _ m: UInt32, tries: Int = 1000) throws(DevErr) { for _ in 0..<tries where rd(r) & m != 0 { return }; throw .timeout(UInt32(r.rawValue)) } }
enum DevErr: Error { case timeout(UInt32), noLink }
struct Desc { var addr: UInt64 = 0, len: UInt16 = 0, flags: Flags = []; struct Flags: OptionSet { let rawValue: UInt8; static let eop = Flags(rawValue: 1), rs = Flags(rawValue: 1 << 3), all: Flags = [.eop, .rs] } }
final class Nic: Dev { enum Reg: UInt16 { case ctrl = 0, status = 8, tdh = 0x3810, tdt = 0x3818 }; let base: UInt; private let ring: UnsafeMutableBufferPointer<Desc>; private var tail = 0; var onLink: ((Bool) -> Void)?; private(set) var stats: (tx: Int, err: Int) = (0, 0)
 init?(base: UInt, n: Int) { guard base != 0, n.nonzeroBitCount == 1 else { return nil }; self.base = base; ring = .allocate(capacity: n); ring.initialize(repeating: Desc()); modify(.ctrl) { $0 |= 1 << 26 } }
 deinit { ring.deallocate() }
 func send(_ p: UnsafeRawBufferPointer) throws(DevErr) { guard rd(.status) & 2 != 0 else { stats.err += 1; onLink?(false); throw .noLink }; ring[tail].addr = UInt64(UInt(bitPattern: p.baseAddress)); ring[tail].len = UInt16(truncatingIfNeeded: p.count); ring[tail].flags = .all; ring[tail].flags.insert(.rs); tail = (tail + 1) & (ring.count - 1); wr(.tdt, UInt32(tail)); stats.tx += 1; try wait(.tdh, ~0) }
 func trySend(_ b: [UInt8]) -> DevErr? { do throws(DevErr) { try b.withUnsafeBufferPointer { (p) throws(DevErr) in try send(UnsafeRawBufferPointer(p)) }; return nil } catch { return error } } }
func probe(_ l: [UInt]) -> Nic? { lazy(l).compactMap { Nic(base: $0, n: 8) }.first { $0.rd(.status) != ~0 } }
func lazy(_ l: [UInt]) -> LazySequence<[UInt]> { l.lazy }
