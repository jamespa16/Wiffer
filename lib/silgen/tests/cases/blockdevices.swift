// A device protocol with typed errors, a cache over it.
public protocol Dev: AnyObject { var name: StaticString { get }; func read(_ s: Int, into b: UnsafeMutableRawBufferPointer) throws(IOErr); func write(_ s: Int, from b: UnsafeRawBufferPointer) throws(IOErr) }
public enum IOErr: UInt8, Error { case range = 1, ro }
public final class Ram: Dev { public let name: StaticString = "ram"; var m: [UInt8]; public init(_ n: Int) { m = .init(repeating: 0, count: n * 512) }
 public func read(_ s: Int, into b: UnsafeMutableRawBufferPointer) throws(IOErr) { guard s >= 0, (s + 1) * 512 <= m.count else { throw .range }; m.withUnsafeBytes { b.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0[s * 512..<(s + 1) * 512])) } }
 public func write(_ s: Int, from b: UnsafeRawBufferPointer) throws(IOErr) { guard s >= 0, (s + 1) * 512 <= m.count else { throw .range }; for i in 0..<512 { m[s * 512 + i] = b[i] } } }
struct Cache<D: Dev> { let d: D; var slots: [(s: Int, b: [UInt8], dirty: Bool)] = []; private(set) var hits = 0
 mutating func get(_ s: Int) throws(IOErr) -> UInt8 { if let i = slots.firstIndex(where: { $0.s == s }) { hits += 1; return slots[i].b[0] }; var b = [UInt8](repeating: 0, count: 512); var e: IOErr?; b.withUnsafeMutableBytes { p in do throws(IOErr) { try d.read(s, into: p) } catch { e = error } }; if let e { throw e }; if slots.count > 3 { try flush(0); slots.removeFirst() }; slots.append((s, b, false)); return b[0] }
 mutating func set(_ s: Int, _ v: UInt8) throws(IOErr) { _ = try get(s); let i = slots.lastIndex { $0.s == s }!; slots[i].b[0] = v; slots[i].dirty = true }
 mutating func flush(_ i: Int) throws(IOErr) { guard slots[i].dirty else { return }; let k = slots[i]; var e: IOErr?; k.b.withUnsafeBytes { p in do throws(IOErr) { try d.write(k.s, from: p) } catch { e = error } }; if let e { throw e }; slots[i].dirty = false } }
func a() -> Int { var c = Cache(d: Ram(8)); do { try c.set(1, 7); for i in 0..<6 { _ = try c.get(i) }; return Int(try c.get(1)) + c.hits } catch { return -Int(error.rawValue) } }
