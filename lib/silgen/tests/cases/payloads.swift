// main
// parts of tuples as payloads, defaults after every case, noncopyable structs
final class Node { var n = 1; var s = "" }
enum Term { case a, b, c }
func red(_ t: Term, _ s: String) -> Int { switch t { case .a: return 1; case .b: return s.utf8.count; case .c: return 3; default: return 4 + s.utf8.count } }
func red2(_ t: Term, _ s: String) { switch t { case .a: print("a"); case .b: print(s); case .c: print("c"); default: print(s.isEmpty ? "x" : s) } }
struct Acc<T: AnyObject> { var g: (Node, T) throws -> Int; var s: ((Node, T, Int) throws -> Void)?
  init(_ n: String, get: @escaping (Node, T) throws -> Int, set: ((Node, T, Int) throws -> Void)? = nil) { g = get; s = set } }
func mk(_ set: ((Node, Int) throws -> Void)?) -> Acc<Node> {
  let g = { (a: Node, b: Node) throws -> Int in a.n + b.n }
  guard let st = set else { return Acc<Node>("a", get: g) }
  return Acc<Node>("b", get: g, set: { (a: Node, b: Node, c: Int) throws -> Void in try st(b, c) })
}
struct Fr { unowned(unsafe) var code: Node; var pc: Int }
struct Fr2 { unowned var code: Node; var pc: Int }
final class Mach { var frames: [Fr] = []; var f2: [Fr2] = []; var cur: Node? = nil
  func go(_ i: Int) -> Int { var c = frames[i].code; c = frames[frames.count - 1].code; cur = f2[i].code; return c.n + frames[i].pc + f2[i].pc } }
enum Rs { case bind(Int, Int), dat(Int, [UInt8]), str(String), no }
struct Can { var body: [UInt8]; var polls: Int; var err: String? }
final class Tp { var pend: [(id: Int, polls: Int, can: Can, s: String)?] = []
  func on(_ i: Int, _ e: Rs) {}
  func gen<T>(_ t: T) -> Int { 1 }
  func opt(_ i: Int?) -> Int { 1 }
  func poll(_ r: [(name: String, slot: Int)], _ m: Int) -> Rs {
    for e in r where e.name == "a" { return .bind(m, e.slot) }
    guard let p = pend[0] else { return .no }
    on(p.id, .dat(p.id, p.can.body)); on(p.id, .str(p.s)); _ = gen(p.s); _ = opt(p.polls); _ = gen(p.id)
    let k = p.id, z: Int? = p.polls; on(k, .bind(p.id, z ?? 1))
    return .dat(p.id, p.can.body)
  } }
func one<T: FixedWidthInteger>(_ a: T, _ b: T) -> Bool { let s = a.addingReportingOverflow(b); return s.overflow }
func two(_ a: [Int]) -> Int { let s = a.first!, t = (a, 1), u = t; return s + u.1 + t.0.count }
public struct PS { public var k = 1 { didSet { n = 2 } }; var n = 0; public init() {}; public var q: Int { didSet {} } ; init(q: Int) { self.q = q } }
public class PC { public var k = 1 { didSet { n = 2 } }; var n = 0; public init() {} }
public final class PF { public var k = 1 { willSet { n = 2 } }; var n = 0; public init() {} }
func dflt(_ f: () -> Int = { 3 }, _ g: @escaping () -> Int = { 4 }, h: (() -> Int)? = { 5 }, i: [() -> Int] = [{ 6 }]) -> Int { f() + g() }
public func dflt2(_ f: () -> Int = { 3 }, _ g: @escaping () -> Int = { let x = { 1 }; return x() }, h: (() -> Int)? = { 5 }) -> Int { f() + g() }
func ud() -> Int { dflt() + dflt2() + dflt { 7 } }
struct Dn: ~Copyable { var fd: Int32; deinit { print(fd) } }
struct Dn2: ~Copyable { var fd: Int32; deinit { } }
struct Dn3: ~Copyable { var s: String; deinit { } }
