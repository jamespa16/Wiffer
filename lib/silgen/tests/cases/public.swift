public enum PE: UInt8 { case a, b, c; public var n: Int { 1 } }
public enum PF: Error { case x, y }
public struct PS: Equatable, Hashable { public var a = 1; public var o: Int?; var s: String?; public internal(set) var i: String = "a"; public init() {}; public init(a: Int) { self.a = a }; public func f(_ x: Int = 3) -> Int { x + a }; public static let k = 5; public static func == (x: PS, y: PS) -> Bool { x.a == y.a }; public func hash(into h: inout Hasher) { h.combine(a) } }
public final class PC { public var a = 1; public weak var w: PC2?; public unowned(unsafe) var u: PC?; var l: [PC] = []; public let c: Int; public var o: String?; public init() { c = 1 }; public func g() -> Int { a }; public subscript(i: Int) -> Int { a + i }; public var v: Int { get { a } set { a = newValue } }; deinit {} }
public class PC2 { public var a = 1; var b: String?; public init() {}; open func h() {}; public static var s = 3 }
public protocol PP { associatedtype A; var a: A { get }; func f() -> Int }
extension PP { public func g() -> Int { f() + 1 }; public func f() -> Int { 2 } }
extension PS: PP { public typealias A = Int }
public struct PO: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let x = PO(rawValue: 1) }
public func gf<T>(_ x: T) -> T { x }
struct Mu { var a = 1 }
final class Ob { var obs: [(id: Int, fn: (Mu) -> Void)] = []; var next = 0; func add(_ f: @escaping (Mu) -> Void) -> Int { next += 1; obs.append((id: next, fn: f)); return next }; func remove(_ i: Int) { obs.removeAll { $0.id == i } }; func send(_ m: Mu) { for o in obs { o.fn(m) }; for (_, f) in obs { f(m) } } }
protocol KE: RawRepresentable where RawValue == UInt8 { static var d: Self { get } }
extension KE { init(ix k: UInt8) { self = Self(rawValue: k) ?? Self.d }; init(two k: UInt8) { self.init(ix: k) } }
enum KA: UInt8, KE { case a, b; static var d: KA { .a } }
func ka() -> KA { KA(ix: 3) }
struct Cp { var a = 1; var s: [Int] = [] }
struct Pa { var ps: (Cp, UInt32)?; var list: [Cp] = []; mutating func go() -> UInt32 { if let sl = ps { ps = nil; list = [sl.0]; return sl.1 }; guard let (c, s) = co() else { return 0 }; list.append(c); return s }; func co() -> (Cp, UInt32)? { ps } }
func want(_ t: Int, _ st: [Int]) -> Int { let w: UInt8; switch t { case 1: w = 1; case 2: w = 2; default: w = 3 }; if st.count > 1 && w == 2 || st.count == 3 && w == 3 { return 1 }; let q: String; if t == 1 { q = "a" } else { q = "b" }; return q.isEmpty || q == "b" ? Int(w) : 0 }
func bg(_ v: [(Int, Cp)], _ i: Int) -> Int { let (a, c) = v[i]; let x = v[i]; let (z, _) = v[i]; var (e, f) = v[i]; e += 1; f.a = 2; return a + c.a + x.0 + x.1.a + z + e + f.a }
let table: [String: Int] = { var d: [String: Int] = [:]; var word: [UInt8] = []; func flush(_ w: [UInt8]) { d["a"] = w.count }; for b in "a b".utf8 { if b == 32 { flush(word); word = [] } else { word.append(b) } }; flush(word); return d }()
func so(_ a: [(UInt64, Int)]) -> [(UInt64, Int)] { var b = a; b.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }; b.sort { $0 < $1 }; return a.sorted(by: <) }
func so2(_ a: [(key: UInt64, o: Int)]) -> [Int] { a.sorted { $0.key < $1.key }.map { $0.o } }
func nest<T: Collection>(_ x: T, _ s: [Int]) -> Int where T.Element == Int { var n = 0; func a(_ i: Int) { n += i }; func b(_ i: Int) -> Int { x.count + i }; a(3); return n + b(2) + s.reduce(0) { $0 + $1 } }
enum Tk { case num(Double, Bool), id(String, Bool), none }
enum Cm { case tok(Tk), fun(String, [Int]) }
func gl(_ c: [Cm]) -> Double { for x in c { if case .tok(.num(let v, true)) = x { return v }; if case .tok(.id(let s, true)) = x { return s.isEmpty ? 1 : 2 } }; return 0 }
func bh(_ i: Int) -> Int { var v: [(Int, Cp)] = []; let u = [(1, Cp())]; v.append((1, Cp())); let (a, c) = v[i]; let (d, e) = u[i]; let g = v[i]; if let (x, y) = Pa().ps, let z = Pa().ps { return Int(y) + x.a + z.0.a }; return a + c.a + d + e.a + g.0 }
