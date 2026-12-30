// Ordinary code of many kinds: what programs do that ours happen not to.

// MARK: ti
protocol PaTI { var n: Int { get } }
struct XaTI: PaTI { var n = 1 }
struct XbTI: PaTI { var n = 2 }
func i1TI(_ a: [XaTI], _ b: [XbTI], _ c: Bool) -> [any PaTI] { c ? a : b }
func i2TI(_ a: [XaTI], _ b: [XbTI]) -> [any PaTI] { a + b }
func i3TI(_ a: [XaTI]) -> [any PaTI] { a.filter { $0.n > 1 } + a.reversed() }
func i4TI(_ a: [XaTI]) -> [any PaTI] { var r: [any PaTI] = []; r += a; r.append(contentsOf: a); r = a; r = a + r; return r + a + a }
func i5TI(_ a: [String: XaTI]) -> [String: any PaTI] { let b: [String: any PaTI] = a.filter { $0.value.n > 1 }; return b.merging(a) { x, _ in x } }
func i6TI(_ a: XaTI?, _ b: XbTI?) -> any PaTI { a ?? XbTI() }
func i7TI(_ a: XaTI?, _ b: any PaTI) -> any PaTI { a ?? b }
func i8TI(_ a: [XaTI]?, _ b: [any PaTI]) -> [any PaTI] { a ?? b }
func i9TI(_ a: [XaTI]) -> [any PaTI] { [a[0], XbTI()] + a }
func j1TI(_ a: [XaTI]) -> [[any PaTI]] { [a, a + a] }
func j2TI(_ a: [XaTI]) -> [any PaTI]? { a.isEmpty ? nil : a + [XbTI()] }
func j3TI(_ a: [XaTI]) -> Int { func f(_ x: [any PaTI]) -> Int { x.count }; func g<T>(_ x: [T], _ y: [T]) -> [T] { x + y }; return f(g(a, a)) + f(a + a) + f(a.map { $0 }) + f(a.map { $0 } + a) }
func j4TI(_ a: Set<Int>, _ b: [Int]) -> [Int?] { a.map { $0 } + b }
func j5TI(_ b: [Int]) -> [Int?] { let c: [Int?] = b + b; return b + c + [nil] }
func j6TI(_ b: [Int]) -> [Any] { b + ["a", 1.5] }
func j7TI(_ b: Bool, _ x: XaTI, _ y: XbTI) -> any PaTI { let v: any PaTI = b ? x : y; return b ? v : x }
func j8TI(_ b: Int, _ x: XaTI, _ y: XbTI) -> [any PaTI] { [b > 1 ? x : y, x, y, b == 0 ? x : XbTI(n: 3)] }

// MARK: tj
enum ErTJ: Error { case a, b(Int), c(code: Int, why: String) }
struct BxTJ<T> { var v: T; func map<U>(_ f: (T) throws -> U) rethrows -> BxTJ<U> { BxTJ<U>(v: try f(v)) }; static func of(_ v: T) -> BxTJ { .init(v: v) } }
extension BxTJ: Equatable where T: Equatable {}
extension BxTJ where T == Int { static var zero: BxTJ { .init(v: 0) }; func plus(_ o: BxTJ) -> BxTJ { .init(v: v + o.v) } }
func k1TJ(_ x: Int) throws(ErTJ) -> Int { if x < 0 { throw .b(x) }; return x }
func k2TJ(_ x: [Int]) -> [Int] { x.compactMap { try? k1TJ($0) }.sorted(by: >).map { -$0 } }
func k3TJ(_ x: Int) -> String { do { return "\(try k1TJ(x))" } catch .a { return "a" } catch .b(let n) where n < -5 { return "b\(n)" } catch let e { return "\(k4TJ(e))" } }
func k4TJ(_ e: ErTJ) -> Int { switch e { case .a: 0; case .b(let n), .c(code: let n, why: _): n } }
func k5TJ(_ x: Int?) throws -> Int { guard let x, x > 0, case 1...9 = x else { throw ErTJ.a }; return x }
func k6TJ(_ b: BxTJ<Int>) -> Bool { b.map { $0 * 2 } == .init(v: 4) || b == .zero || b.plus(.of(1)) != .zero }
func k7TJ(_ a: [(String, Int)]) -> [String: Int] { Dictionary(uniqueKeysWithValues: a.lazy.filter { $0.1 > 0 }.map { ($0.0, $0.1) }) }
func k8TJ(_ a: [Int]) -> (min: Int, max: Int)? { guard var lo = a.first else { return nil }; var hi = lo; for x in a.dropFirst() where x != 0 { lo = min(lo, x); hi = max(hi, x) }; return (lo, hi) }
func k9TJ(_ a: [Int]) -> Int { a.reduce(into: (0, 1)) { r, x in r.0 += x; r.1 &*= x }.0 + a.reduce(0, +) + (a.max() ?? 0) + (a.firstIndex(of: 3).map { $0 + 1 } ?? -1) }
func l1TJ(_ s: String) -> [Substring] { s.split(separator: ",").filter { !$0.isEmpty }.map { $0.dropFirst(1) } }
func l2TJ(_ s: [UInt8]) -> UInt32 { s.withUnsafeBytes { p in p.baseAddress.map { $0.loadUnaligned(as: UInt32.self).bigEndian } ?? 0 } }
func l3TJ(_ s: inout [Int], _ i: Int) { (s[i], s[0]) = (s[0], s[i]); s[i] += 1; s[0..<2].sort(); (s[0], _) = (1, 2); s.withUnsafeMutableBufferPointer { $0[0] = 5 }; swap(&s[0], &s[1]) }
func l4TJ<S: Sequence>(_ s: S) -> S.Element? where S.Element: Comparable { var it = s.makeIterator(); guard var m = it.next() else { return nil }; while let x = it.next() { if x > m { m = x } }; return m }
func l5TJ(_ f: @autoclosure () throws -> Int) rethrows -> Int { try f() }
func l6TJ(_ x: Int) throws -> Int { try l5TJ(k1TJ(x)) + (try l5TJ(2)) + l5TJ(3) }
final class NdTJ<T> { var v: T; var next: NdTJ?; init(_ v: T, _ n: NdTJ? = nil) { self.v = v; next = n }; deinit { next = nil } }
struct LsTJ<T>: Sequence { var h: NdTJ<T>?; struct It: IteratorProtocol { var n: NdTJ<T>?; mutating func next() -> T? { defer { n = n?.next }; return n?.v } }; func makeIterator() -> It { It(n: h) } }
extension LsTJ: ExpressibleByArrayLiteral { init(arrayLiteral e: T...) { for x in e.reversed() { h = NdTJ(x, h) } } }
func l7TJ() -> Int { let l: LsTJ = [1, 2, 3]; var t = 0; for (i, x) in l.enumerated() where i > 0 { t += x }; return l.map { $0 }.count + t + l.reduce(0) { $0 + $1 } }
func l8TJ(_ x: Int) -> Int { lab: for i in 0..<x { var j = i; repeat { j -= 1; if j == 3 { continue lab }; if j == 9 { break lab } } while j > 0 }; return switch x { case ..<0: -1; case 0: 0; default: x > 5 ? { $0 * 2 }(x) : x } }
struct MtTJ { subscript(_ r: Int, _ c: Int = 0) -> Int { get { r + c } set { _ = newValue } }; subscript<T>(t t: T.Type) -> Int { MemoryLayout<T>.size }; static func * (a: MtTJ, b: Int) -> MtTJ { a }; static prefix func - (a: MtTJ) -> MtTJ { a } }
func l9TJ(_ m: inout MtTJ) -> Int { m[1] += 2; m[1, 2] = m[t: UInt8.self] + m[3]; return (-m * 2)[0] }

// MARK: tk
protocol ShTK { associatedtype Id: Hashable = Int; var id: Id { get }; func area() -> Double; static var nm: String { get } }
extension ShTK { static var nm: String { "sh" }; var big: Bool { area() > 10 }; func same<O: ShTK>(_ o: O) -> Bool where O.Id == Id { id == o.id } }
struct CiTK: ShTK { var id: Int { 1 }; var r = 1.0; func area() -> Double { 3.14 * r * r } }
struct SqTK: ShTK { typealias Id = String; var id = "q"; var s: Double; func area() -> Double { s * s }; static let nm = "sq" }
func m1TK<A: ShTK, B: ShTK>(_ a: A, _ b: B) -> Bool where A.Id == B.Id { a.same(b) && a.id == b.id && A.nm == B.nm && a.big }
func m2TK(_ x: [any ShTK]) -> Double { x.map { $0.area() }.reduce(0, +) + (x.first?.area() ?? 0) + x[0].area() }
func m3TK(_ x: any ShTK) -> String { type(of: x).nm + (x.big ? "a" : "b") + "\(x.area())" }
func m4TK() -> Bool { m1TK(CiTK(), CiTK(r: 2)) && CiTK().same(CiTK()) && m2TK([CiTK(), SqTK(s: 2)]) > 1 }
func m5TK(_ x: any ShTK) -> Int { if let c = x as? CiTK { return Int(c.r) }; if x is SqTK { return 2 }; switch x { case let q as SqTK where q.s > 1: return 3; case is CiTK: return 4; default: return 5 } }
class AnTK { var nm: String { "an" }; func sp() -> String { nm }; required init() {}; class func mk() -> Self { Self() }; static func == (a: AnTK, b: AnTK) -> Bool { a === b } }
class DoTK: AnTK { var tr = [String](); override var nm: String { get { "do" + super.nm } }; override func sp() -> String { super.sp() + tr.joined(separator: " ") }; convenience init(_ t: String...) { self.init(); tr = t } }
func m6TK() -> [String] { let a: [AnTK] = [DoTK("x", "y"), AnTK(), DoTK.mk()]; return a.map { ($0 as? DoTK)?.tr.first ?? $0.sp() } + [a[0] == a[1] ? "s" : "d"] }
func m7TK(_ a: AnTK?) -> Int { guard let d = a as? DoTK, !d.tr.isEmpty else { return 0 }; d.tr[0] += "z"; d.tr.append(contentsOf: ["a", "b"]); d.tr[0].append("c"); return d.tr.count }
struct MaTK { private(set) var c = 0 { willSet { l = newValue } didSet { if oldValue != c { l += 1 } } }; var l = 0; lazy var z: [Int] = (0..<3).map { $0 * c }; mutating func up() { c += 1; z[0] = c }; subscript(_ k: String) -> Int? { get { k == "c" ? c : nil } set { if let newValue { c = newValue } } } }
func m8TK() -> Int { var m = MaTK(); m.up(); m["c"] = 4; m["c"]? += 1; m["d", default: 3]; return m.z.count + (m["c"] ?? 0) + m.l }
extension MaTK { subscript(_ k: String, default d: Int) -> Int { @discardableResult get { self[k] ?? d } } }
struct OpTK: OptionSet { let rawValue: UInt8; static let a = OpTK(rawValue: 1), b = OpTK(rawValue: 2); static let all: OpTK = [.a, .b] }
func m9TK(_ o: OpTK) -> Bool { var o = o; o.insert(.a); o.formUnion([.b]); o.remove(.b); return o.contains(.a) && !o.isDisjoint(with: .all) && o == [.a] && o.union(.b).rawValue | 4 != 0 }
indirect enum TrTK<T> { case leaf, node(TrTK, T, TrTK); var n: Int { switch self { case .leaf: return 0; case let .node(l, _, r): return l.n + 1 + r.n } }; func ins(_ x: T, _ lt: (T, T) -> Bool) -> TrTK { guard case .node(let l, let v, let r) = self else { return .node(.leaf, x, .leaf) }; return lt(x, v) ? .node(l.ins(x, lt), v, r) : .node(l, v, r.ins(x, lt)) } }
func n1TK(_ x: [Int]) -> Int { x.reduce(TrTK.leaf) { $0.ins($1, <) }.n + x.reduce(.leaf) { (t: TrTK<Int>, v) in t.ins(v) { $0 > $1 } }.n }
func n2TK(_ p: UnsafeMutablePointer<Int>, _ n: Int) -> Int { p[0] = 1; p.advanced(by: 1).pointee = 2; (p + 2).initialize(repeating: 0, count: n - 2); defer { p.deinitialize(count: n).deallocate() }; return UnsafeBufferPointer(start: p, count: n).reduce(0, +) + withUnsafePointer(to: p.pointee) { $0.pointee } }
func n3TK(_ s: StaticString) -> Int { s.withUTF8Buffer { $0.count } }
func n4TK(_ x: UInt32) -> [UInt8] { withUnsafeBytes(of: x.bigEndian) { Array($0) } + [UInt8(truncatingIfNeeded: x >> 8), UInt8(x & 0xff), .max, UInt8(ascii: "a")] }
func n5TK(_ a: Int, _ b: Int) -> Int { let (q, r) = a.quotientAndRemainder(dividingBy: b); let (s, o) = a.addingReportingOverflow(b); return o ? q : r + s &+ ~a ^ b << 2 }
func n6TK<K, V>(_ d: [K: V], _ f: (V) -> Bool) -> [K] { var o = [K](); for (k, v) in d where f(v) { o.append(k) }; return o }
func n7TK(_ d: inout [String: [Int]], _ k: String) { d[k, default: []].append(1); d[k]?[0] = 2; d[k]!.removeLast(); d.removeValue(forKey: k); if var l = d[k] { l.append(2); d[k] = l }; d["a"] = nil }

// MARK: tl
enum TkTL: Equatable { case num(Int), op(Character), id(String), eof, pair(Int, String?), rng(ClosedRange<Int>), box([Int]) }
func a1TL(_ t: TkTL, _ u: TkTL?) -> Int { switch (t, u) { case (.num(let a), .num(let b)?): return a + b; case (.op("+"), nil), (.op("-"), nil): return 1; case (.id(let s), .some(.id(let r))) where s == r: return 2; case let (.pair(n, s?), _): return n + s.count; case (.pair(let n, .none), .eof): return n; case (.box(let b), _) where b.isEmpty: return 3; case (_, .eof): return 4; default: return t == .eof ? 5 : 6 } }
func a2TL(_ t: [TkTL]) -> Int { var n = 0; for case .num(let x) in t where x > 1 { n += x }; for case let .pair(x, y?) in t { n += x + y.count }; while case .num(let k)? = t.first, k < n { n -= k; if case .eof = t[0] { break } }; if case .num(3...5) = t[0], case let .id(s)? = t.last, let c = s.first, c.isLetter { return 1 }; guard case .rng(let r) = t[0], r ~= n else { return n }; return r.lowerBound }
func a3TL(_ c: Character) -> Int { switch c { case "a"..."z", "A"..."Z", "_": 1; case "0"..."9": 2; case let x where x.isWhitespace: 3; case "\n", "\r\n": 4; default: c.wholeNumberValue ?? 0 } }
func a4TL(_ x: Int?, _ y: Bool?) -> Int { switch x { case 0?, 1?: return 0; case let n? where n > 9: return n; case nil: return -1; case .some: break }; switch y { case true?: return 1; case false?: return 2; case nil: return 3 } }
func a5TL(_ x: (Int, (String, Bool))) -> String { let (n, (s, b)) = x; if case (1, (let q, true)) = x { return q }; switch x { case (0, _): return s; case (let m, (_, false)) where m == n: return b ? s : ""; case (_, (let z, _)): return z } }
func a6TL(_ s: String, _ v: Any) -> Int { switch s { case "a", "b": 1; case _ where s.hasPrefix("x"): 2; case "\(s)c": 3; default: switch v { case let i as Int: i; case let (a, b) as (Int, Int): a + b; case is String: 4; case let f as () -> Int: f(); default: 0 } } }
func a7TL(_ x: UInt8) -> UInt8 { switch x { case 0x30...0x39: x - 0x30; case UInt8(ascii: "a")...UInt8(ascii: "f"): x - 87; case ..<8: 1; case 200...: 2; default: { var y = x; y >>= 1; return y }() } }
struct PtTL: Hashable { var x = 0, y = 0; static func ~= (a: PtTL, b: Int) -> Bool { a.x == b }; static let o = PtTL() }
func a8TL(_ n: Int) -> Int { switch n { case PtTL.o: 0; case PtTL(x: 3, y: 1): 1; case -1, +2: 5; default: n.signum() } }
func a9TL(_ k: KeyPath<PtTL, Int>, _ p: PtTL) -> Int { p[keyPath: k] + [p].map(\.y)[0] + (Set([p, .o]).contains { $0.x == 1 } ? 1 : 0) }
func b1TL(_ x: Int) -> Int { let y = if x > 1 { x } else if x == 0 { 5 } else { fatalError() }; let z: Double = switch y { case 1: 1; case 2: 2.5; default: Double(y) }; let w = if x > 2 { Optional(x) } else { nil as Int? }; return Int(z) + (w ?? 0) }
func b2TL() -> [Int] { (1...10).filter { $0 & 1 == 0 }.flatMap { [$0, $0 * 10] } + stride(from: 0, to: 10, by: 3).map { Int($0) } + zip([1, 2], "ab").map { $0 + $1.unicodeScalars.count } + [[1], [2]].joined() }
func b3TL(_ s: String) -> (Int, String) { var i = s.startIndex; var n = 0; while i < s.endIndex, let d = s[i].hexDigitValue { n = n * 16 + d; i = s.index(after: i) }; return (n, String(s[i...]) + s.uppercased() + String(repeating: "=", count: 3) + String(n, radix: 16) + "\(n, default: "x")") }
func b4TL(_ s: String.UTF8View) -> Int { var h: UInt64 = 0xcbf29ce484222325; for b in s { h = (h ^ UInt64(b)) &* 0x100000001b3 }; return Int(truncatingIfNeeded: h) }
let gl: [(name: String, f: (Int) -> Int)] = [("neg", { -$0 }), ("sq", { $0 * $0 }), ("id", { $0 }), ("abs", abs)]
var gw = 0
var gv = gl.count { didSet { gw = oldValue } }
let gt = { (x: Int) -> Int in let y = x; return y + 1 }(3), gu = [1: "a", 2: "b"].mapValues { $0.count }.values.max()!
func b5TL() -> Int { gv += 1; defer { gv -= 1 }; func rec(_ n: Int) -> Int { n < 2 ? 1 : n * rec(n - 1) }; return gl.first { $0.name == "sq" }!.f(rec(3)) + gt + gu + gw }
func b6TL(_ a: Int...) -> Int { a.isEmpty ? 0 : a[0] + b6TL() + b6TL(1, 2) }
func b7TL<T: FixedWidthInteger & UnsignedInteger>(_ x: T, _ n: T = 1) -> T { (x << n) | (x >> (T(T.bitWidth) - n)) &+ T.max / 2 }
func b8TL<T: BinaryFloatingPoint>(_ x: T, _ y: T) -> T { (x * x + y * y).squareRoot() / 2 + T(1) - .pi }
func b9TL() -> Double { Double(b7TL(UInt8(3))) + Double(b7TL(1 as UInt32, 3)) + b8TL(1.0, 2) + Double(b8TL(Float(1), 2)) + 1e3 * -0.5 + .infinity }

// MARK: tm
infix operator <> : AdditionPrecedence
infix operator |> : Pipe
precedencegroup Pipe { associativity: left higherThan: AssignmentPrecedence }
postfix operator %%
protocol MoTM { static var z: Self { get }; static func <> (a: Self, b: Self) -> Self }
extension Int: MoTM { static var z: Int { 0 }; static func <> (a: Int, b: Int) -> Int { a + b }; static postfix func %% (a: Int) -> Double { Double(a) / 100 } }
extension String: MoTM { static var z: String { "" }; static func <> (a: String, b: String) -> String { a + b } }
extension Array: MoTM { static var z: [Element] { [] }; static func <> (a: [Element], b: [Element]) -> [Element] { a + b } }
extension Optional: MoTM where Wrapped: MoTM { static var z: Wrapped? { nil }; static func <> (a: Wrapped?, b: Wrapped?) -> Wrapped? { switch (a, b) { case let (x?, y?): x <> y; case (let x, nil): x; case (nil, let y): y } } }
extension Sequence where Element: MoTM { func fold() -> Element { reduce(.z, <>) } }
func |> <A, B>(_ a: A, _ f: (A) throws -> B) rethrows -> B { try f(a) }
func a1TM() -> Int { ["a", "b"].fold().count + [1, 2, 3].fold() + ([[1], [2]].fold() <> [3]).count + ([1, nil, 2] as [Int?]).fold()! + ([3, 1] |> { $0.sorted() } |> \.count) + Int(5%%) }
func a2TM<T: MoTM, U>(_ x: [U], _ f: (U) -> T) -> T { x.map(f).fold() }
func a3TM() -> String { a2TM([1, 2]) { "\($0)" } <> a2TM(["a"], { s in s + "b" }) <> a2TM([1], String.init) <> a2TM([true], String.init(describing:)) }
struct PrTM<A, B> { var a: A, b: B; func sw() -> PrTM<B, A> { .init(a: b, b: a) }; typealias Me = PrTM; static func mk(_ a: A, _ b: B) -> Me { Me(a: a, b: b) }; func bi<C, D>(_ f: (A) -> C, _ g: (B) -> D) -> PrTM<C, D> { PrTM<C, D>(a: f(a), b: g(b)) } }
extension PrTM where A == B { var l: [A] { [a, b] }; init(_ x: A) { self.init(a: x, b: x) } }
extension PrTM: Equatable where A: Equatable, B: Equatable {}
extension PrTM: Hashable where A: Hashable, B: Hashable {}
extension PrTM: Comparable where A: Comparable, B: Comparable { static func < (x: PrTM, y: PrTM) -> Bool { x.a == y.a ? x.b < y.b : x.a < y.a } }
func a4TM() -> Bool { let p = PrTM(a: 1, b: "x"); return p.sw().sw() == p && PrTM(2).l.count == 2 && [p, .mk(0, "y")].sorted()[0] < p && Set([p]).contains(.init(a: 1, b: "x")) && max(p, p) >= p && p.bi({ $0 + 1 }, \.count).l == [2, 1] }
class ObTM<T> { typealias Cb = (T) -> Void; var cbs: [Cb] = []; var v: T { didSet { cbs.forEach { $0(v) } } }; init(_ v: T) { self.v = v }; func on(_ c: @escaping Cb) -> Self { cbs.append(c); return self }; func map<U>(_ f: @escaping (T) -> U) -> ObTM<U> { let o = ObTM<U>(f(v)); _ = on { [weak o] in o?.v = f($0) }; return o } }
func a5TM() -> Int { var n = 0; let o = ObTM(1).on { n += $0 }.on { x in n -= x; n += 1 }; let m = o.map { "\($0)" }; o.v = 5; o.v += m.v.count; return n }
func a6TM(_ f: ((Int) -> Int)?, _ g: @escaping () -> Int = { 3 }) -> () -> Int { var k = f?(1) ?? g(); let h = { [k, g] in k + g() }; k = 4; return { k += 1; return h() + k } }
func a7TM<C: RandomAccessCollection>(_ c: C, _ x: C.Element) -> C.Index where C.Element: Comparable { var lo = c.startIndex, n = c.count; while n > 0 { let h = n / 2, m = c.index(lo, offsetBy: h); if c[m] < x { lo = c.index(after: m); n -= h + 1 } else { n = h } }; return lo }
func a8TM(_ a: ArraySlice<Int>, _ s: Substring) -> Int { a7TM(a, 3) + a7TM([1, 2], 1) + a7TM(1..<5, 2) + s.utf8.count + a.suffix(2).first! + (a.last ?? a[a.startIndex]) }
protocol DeTM: AnyObject { func did(_ s: SrTM, _ x: Int) -> Bool; var opt: Int? { get set } }
final class SrTM { weak var d: (any DeTM)?; unowned let o: SrTM?; init(_ d: (any DeTM)?) { self.d = d; o = nil }; func go() -> Int { if d?.did(self, 1) == true { d?.opt? += 1; d!.opt = nil }; return d?.opt ?? (d === nil ? 1 : 2) } }
struct BiTM { var x: UInt16; var hi: UInt8 { get { UInt8(x >> 8) } set { x = x & 0xff | UInt16(newValue) << 8 } }; var bits: some Collection<Bool> { (0..<16).lazy.map { [x] in x & 1 << $0 != 0 } }; init?(_ s: String) { guard let v = UInt16(s, radix: 2) else { return nil }; x = v }; init(x: UInt16) { self.x = x } }
func a9TM() -> Int { var b = BiTM("101") ?? BiTM(x: 1); b.hi |= 3; b.hi ^= ~b.hi; return b.bits.filter { $0 }.count + ((BiTM("z")?.bits.count).map { $0 } .flatMap { Int(exactly: $0) } !! 3) }
infix operator !!: NilCoalescingPrecedence
func !! <T>(_ a: T?, _ b: @autoclosure () -> T) -> T { a ?? b() }
func b1TM<each T>(_ x: repeat each T) {}
func b2TM(_ m: [any MoTM.Type]) -> Int { m.count + [Int.self, String.self].count }
func b3TM(_ x: Int) -> some Equatable & Comparable { x > 1 ? x : -x }
func b4TM() -> Bool { let a = b3TM(1), b = b3TM(2); return a < b || a == b }

// MARK: tn
struct ErTN: Error { var c = 0 }
protocol LxTN { associatedtype T; mutating func nx() throws(ErTN) -> T?; func lk<R>(_ f: (T?) throws(ErTN) -> R) throws(ErTN) -> R }
struct AxTN: LxTN { var s: [UInt8]; var i = 0; mutating func nx() throws(ErTN) -> UInt8? { guard i < s.count else { return nil }; defer { i += 1 }; if s[i] == 0 { throw ErTN(c: i) }; return s[i] }; func lk<R>(_ f: (UInt8?) throws(ErTN) -> R) throws(ErTN) -> R { try f(i < s.count ? s[i] : nil) } }
func a1TN<L: LxTN>(_ l: inout L, _ p: (L.T) -> Bool) throws(ErTN) -> [L.T] { var o: [L.T] = []; while let x = try l.nx(), p(x) { o.append(x) }; return o }
func a2TN(_ b: [UInt8]) -> Int { var a = AxTN(s: b); do { let x = try a1TN(&a) { $0 != 32 }; return x.count } catch { return -error.c } }
func a3TN(_ b: [UInt8]) -> Result<Int, ErTN> { var a = AxTN(s: b); return Result { () throws(ErTN) -> Int in Int(try a.nx() ?? 0) }.map { $0 + 1 }.flatMap { $0 > 3 ? .success($0) : .failure(ErTN()) } }
func a4TN(_ r: Result<Int, ErTN>) throws(ErTN) -> Int { switch r { case .success(let x): return x; case .failure(let e): throw e } }
func a5TN(_ r: Result<Int, ErTN>) -> Int { (try? r.get()) ?? (try? a4TN(r)) ?? 0 }
func a6TN(_ x: [Int]) throws -> Int { let y = try x.map { (v: Int) throws -> Int in if v < 0 { throw ErTN(c: v) }; return v * 2 }; return try y.reduce(0) { a, b in guard b != 9 else { throw ErTN() }; return a + b } }
struct UnTN: ~Copyable { let p: UnsafeMutablePointer<Int>; init(_ x: Int) { p = .allocate(capacity: 1); p.initialize(to: x) }; deinit { p.deallocate() }; borrowing func g() -> Int { p.pointee }; consuming func tk() -> Int { let v = p.pointee; return v }; mutating func st(_ x: Int) { p.pointee = x } }
func a7TN() -> Int { var u = UnTN(1); u.st(4); let n = u.g(); let k = a8TN(u); return n + k + u.tk() }
func a8TN(_ u: borrowing UnTN) -> Int { u.g() }
func a9TN(_ u: consuming UnTN?) -> Int { if let v = consume u { return v.tk() }; return 0 }
enum MbTN<W: ~Copyable>: ~Copyable { case none, some(W); consuming func un() -> W { switch consume self { case .none: fatalError(); case .some(let w): return w } } }
extension MbTN: Copyable where W: Copyable {}
func b1TN() -> Int { let m = MbTN.some(UnTN(3)); let k = MbTN<Int>.some(2); return m.un().g() + k.un() }
struct WrTN { @inline(__always) var a: Int { _read { yield s } _modify { yield &s } }; var s = 0; subscript(i: Int) -> Int { unsafeAddress { fatalError() } }; static var q = [1, 2, 3]; var me: Self { get throws { if s > 1 { throw ErTN() }; return self } } }
func b2TN(_ w: inout WrTN) throws -> Int { w.a += 1; w.a.negate(); WrTN.q[1] += w.a; WrTN.q.append(try w.me.a); return try w.me.me.a + WrTN.q.count }
func b3TN(_ a: inout [[Int]], _ i: Int) -> Int { a[i][0] += 1; a[i].append(a[i].count); b4TN(&a[i][1], by: 2); a[i].withUnsafeBufferPointer { $0.count }; let c = a[i]; return c.indices.contains(3) ? c[3] : a[i, 0] }
func b4TN(_ x: inout Int, by n: Int = 1) { x += n }
extension Array { subscript<T>(_ i: Int, _ j: Int) -> T where Element == [T] { self[i][j] } }
func b5TN(_ s: some StringProtocol, _ c: Character = ",") -> [String] { var out = [""]; for ch in s { if ch == c { out.append("") } else { out[out.count - 1].append(ch) } }; return out }
func b6TN(_ x: Int) -> String { let h = String(x, radix: 16, uppercase: true); return (0..<max(0, 8 - h.count)).map { _ in "0" }.joined() + h + """
  a \(x > 1 ? "b\(x)" : "c") \(h.count,
  ).
  """ }
func b7TN(_ v: [(k: String, v: Int)]) -> Int { let d = Dictionary(grouping: v, by: \.k).mapValues { $0.map(\.v).reduce(0, +) }; let s = d.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(2); return s.first?.value ?? d.keys.count + d.values.reduce(0, max) }
@discardableResult func b8TN(_ f: (inout Int) -> Void) -> Int { var x = 1; f(&x); return x }
func b9TN() { b8TN { $0 += 1 }; b8TN { x in x = x * 2; x -= 1 }; let f: (inout Int) -> Void = { b4TN(&$0) }; b8TN(f); _ = b8TN({ b4TN(&$0, by: $0) }) }
func c1TN(_ x: UInt8, _ y: Int8, _ z: UInt64) -> UInt32 { UInt32(x) << 24 | UInt32(UInt8(bitPattern: y)) &<< 16 | UInt32(truncatingIfNeeded: z >> 40 & 0xffff) ^ ~0 & (z == 1 ? 0xff00 : .max) }
func c2TN(_ p: UnsafeRawPointer, _ n: Int) -> Int { let q = p.assumingMemoryBound(to: UInt16.self); let r = UnsafeRawBufferPointer(start: p, count: n); return Int(q[1]) + Int(r[0]) + r.load(fromByteOffset: 2, as: Int.self) + Int(bitPattern: p + 4) + (p + 8 - p) }

// MARK: tq
struct MtTQ { subscript<T>(t t: T.Type) -> Int { MemoryLayout<T>.size }; subscript<T>(u t: T.Type) -> Int { get { MemoryLayout<T>.size } }; func f<T>(_ t: T.Type) -> Int { MemoryLayout<T>.size }; subscript<T: Hashable>(v t: T) -> [T] { let a: [T] = [t]; return a } }
struct MaTQ { var c = 1; lazy var z: [Int] = (0..<3).map { $0 * c }; lazy var y: Int = c; lazy var x: () -> Int = { 1 }; lazy var w: Int = { c + 1 }() }
final class McTQ { var c = 1; lazy var z: [Int] = (0..<3).map { $0 * c }; lazy var w: Int = { self.c + 1 }() }
struct ErTQ: Error {}
struct WrTQ { var s = 1; var me: Self { get throws { self } }; var m2: Int { get throws(ErTQ) { throw ErTQ() } }; subscript(i: Int) -> Int { get throws { i } }; static var st: Int { get throws { 1 } } }
func a1TQ(_ w: WrTQ) throws -> Int { try w.me.s + w[2] + WrTQ.st + w.me.me.me[3] }
func a2TQ(_ w: WrTQ?) throws(ErTQ) -> Int { do { _ = try w?.me.s } catch {}; return try w!.m2 + (w?.m2 ?? 1) }
func a3TQ(_ x: Int) -> Int { let y = if x > 1 { x } else if x == 0 { 5 } else { fatalError() }; let z = switch x { case 1: "a"; case 2: preconditionFailure(); default: "b" }; let w = if x > 1 { fatalError() } else { x }; return y + z.count + w }
func a4TQ(_ x: Int) -> Int { if x > 1 { 2 } else { fatalError() } }
func a5TQ(_ x: Int?) -> Int { [1].map { v in if v > 1 { v } else { fatalError() } }.count }
func a6TQ() -> Int { [Int.self, String.self].count + [McTQ.self, MdTQ.self].count }
class MdTQ {}
final class MeTQ: MdTQ {}; final class Mf: MdTQ {}
func a7TQ(_ b: Bool) -> Int { let a = [MeTQ.self, Mf.self]; let c = [MeTQ(), Mf()]; let d = b ? MeTQ.self : Mf.self; _ = d; return a.count + c.count }

// MARK: tr
class BsTR { let k: Int; init(k: Int) { self.k = k }; convenience init?(_ s: String) { guard let n = Int(s) else { return nil }; self.init(k: n) }; func cp() -> BsTR { BsTR(k: k) }; var d: String { "b" }; subscript(i: Int) -> Int { k + i }; class var nm: String { "bs" }; static func mk(_ k: Int) -> BsTR { DvTR(k: k) } }
class DvTR: BsTR { var e: [Int] = []; override init(k: Int) { e = [k]; super.init(k: k + 1); e.append(self.k) }; init(e: Int...) { self.e = e; super.init(k: e.count) }; override func cp() -> DvTR { let c = super.cp(); return c as? DvTR ?? DvTR(e: c.k, k) }; override var d: String { let s = super.d; return s + "d\(e.count)" }; override subscript(i: Int) -> Int { super[i] * 2 }; override class var nm: String { super.nm + "d" } }
final class EvTR<T: BsTR>: DvTR { var t: T?; var f: ((T) -> Void)?; init(_ t: T) { self.t = t; super.init(e: t.k); f = { [unowned self] x in self.t = x; e.append(x.k) } }; required convenience init(z: Int) where T == BsTR { self.init(BsTR(k: z)) }; func go() { if let t { f?(t) }; f = nil; e = e.map { [weak self] in $0 + (self?.k ?? 0) } } }
func a1TR() -> Int { let b: BsTR = .mk(2); let e = EvTR(b); e.go(); let l: [BsTR] = [b, DvTR(e: 1, 2), e]; return l.reduce(0) { $0 + $1[1] + $1.cp().k } + (l.first as! DvTR).e.count + l.filter { $0 is DvTR }.count + (BsTR("3")?.k ?? 0) + type(of: b).nm.count + (l as? [DvTR] ?? []).count }
func a2TR(_ b: BsTR) -> Int { switch b { case let d as EvTR<BsTR>: d.t?.k ?? 0; case let d as DvTR where d.e.isEmpty: 1; case is DvTR: 2; default: ObjectIdentifier(b) == ObjectIdentifier(b.cp()) ? 3 : 4 } }
struct PtTR { var x: Int; var y: Int = 0; static var all: [PtTR] = [PtTR(x: 1), .init(x: 2, y: 3)]; mutating func mv(by d: (dx: Int, dy: Int)) { (x, y) = (x + d.dx, y + d.dy) }; func with(_ f: (inout PtTR) throws -> Void) rethrows -> PtTR { var c = self; try f(&c); return c }; subscript(k: WritableKeyPath<PtTR, Int>) -> Int { get { self[keyPath: k] } set { self[keyPath: k] = newValue } } }
func a3TR() -> Int { var p = PtTR(x: 1); p.mv(by: (1, 2)); p.mv(by: (dx: 1, dy: 2)); let t = (dx: 3, dy: 4); p.mv(by: t); p = p.with { $0.x = 5; $0[\.y] += 1 }; PtTR.all[0].x += 1; PtTR.all.append(p); p[\.x] = 9; return PtTR.all.map(\.x).max()! + p[\.y] + PtTR.all.indices.filter { PtTR.all[$0].y > 0 }.count }
enum ExTR: String, CaseIterable { case a, b = "bb", c; var nx: ExTR { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }; static let df = ExTR.a; init(_ n: Int) { self = n > 1 ? .b : .a } }
enum EcTR: Int { case p = 1, q, r = 10; static func < (a: EcTR, b: EcTR) -> Bool { a.rawValue < b.rawValue } }
func a4TR(_ s: String) -> Int { (ExTR(rawValue: s) ?? .df).nx.rawValue.count + (EcTR(rawValue: 2).map { $0.rawValue } ?? 0) + (EcTR.p < .q ? 1 : 0) + ExTR(2).hashValue + ExTR.allCases.count + (ExTR.a == .b ? 1 : 0) + [ExTR.a: 1, .b: 2][.b]! }
func a5TR(_ a: [[Int]]) -> [Int] { var o = a.flatMap { $0 }; o.sort { $1 < $0 }; o.removeAll { $0 == 0 }; o.insert(contentsOf: [1, 2], at: 0); o.replaceSubrange(0..<1, with: [7]); o += (0..<3).reversed(); o.swapAt(0, 1); let (l, r) = (o[..<2], o[2...]); return l + r + o.dropLast(2) + Array(repeating: 1, count: 2) + o[0...1].map { $0 } }
func a6TR(_ d: [String: Int]) -> String { var s = ""; for (i, (k, v)) in d.sorted(by: { $0.key < $1.key }).enumerated() { s += "\(i):\(k)=\(v)"; s.append(","); s += i == 0 ? "a" : "b" }; if s.isEmpty || s.last == "," && !s.contains("x") { _ = s.popLast() }; return s.replacing("a", with: "b") }
extension String { func replacing(_ a: Character, with b: Character) -> String { String(map { $0 == a ? b : $0 }) }; var w: [Substring] { split(whereSeparator: \.isWhitespace) }; mutating func pad(_ n: Int) { while count < n { self = " " + self } }; static func + (a: String, b: Int) -> String { a + "\(b)" } }
func a7TR(_ s: String) -> String { var s = s; s.pad(8); return s.w.joined(separator: "-") + 3 + String(s.unicodeScalars.map { Character($0) }) + String(s.utf8.map { UInt8($0 ^ 1) }.count) + String(decoding: [65, 66], as: UTF8.self) }
func a8TR<T>(_ x: T, _ f: (T) -> T? = { $0 }) -> T { f(x).flatMap { f($0) } ?? x }
func a9TR() -> Double { let a = a8TR(1), b = a8TR(2.5) { $0 > 1 ? $0 / 2 : nil }, c: Double = 3; return Double(a) + b * c + (c - 1) * 2 + .pi / 2 + Double(1 << 3) + max(1, c) + abs(-2) + (b as Double).rounded(.down) }
var g1: Int { get { g2 } set { g2 = newValue } }
var g2 = 1, g3: (Int, String) = (1, "a"), g4: [() -> Int] = [{ g2 }, { 2 }, { b1TR() }]
func b1TR() -> Int { g1 += 1; g3.0 -= 1; g3.1.append("b"); g3 = (g3.0, g3.1); return g4.count }

// MARK: tw
protocol PaTW { var n: Int { get } }
struct XaTW: PaTW { var n = 1 }
func fTW(_ x: [any PaTW]) -> Int { x.count }
func gTW<T>(_ x: [T], _ y: [T]) -> [T] { x + y }
func j1TW(_ a: [XaTW]) -> Int { return fTW(gTW(a, a)) }
func j2TW(_ a: [XaTW]) -> [any PaTW] { return gTW(a, a) }
func j3TW(_ a: [XaTW]) -> Int { return fTW(gTW(gTW(a, a), a)) }
struct XcTW: PaTW { var n = 3 }
func k1TW(_ a: [XaTW], _ b: [XcTW]) -> [any PaTW] { a + b }
func k2TW(_ a: [XaTW], _ b: [XcTW]) -> [any PaTW] { var o: [any PaTW] = a; o += b; o.append(contentsOf: a); o = o + a; return o }
func k3TW(_ a: [Int: XaTW]) -> [Int: any PaTW] { a }
func k4TW(_ a: Set<Int>) -> Set<Int?> { a }
func k5TW(_ a: [XaTW], _ i: Int) -> [any PaTW] { i > 0 ? a : gTW(a, a) }
func k6TW(_ a: [[XaTW]], _ i: Int) -> [any PaTW] { a[i] }
func k7TW(_ a: [XaTW]?) -> [any PaTW]? { a }
func k8TW(_ a: [XaTW]?) -> [any PaTW] { a! }
func k9TW(_ a: [XaTW]?) -> [any PaTW] { (a ?? []) }
func l1TW(_ a: [XaTW]) -> [Int?] { a.map { $0.n } + [nil] }
func l2TW(_ a: [Int]) -> [Int?] { gTW(a.map { $0 }, a.filter { $0 > 1 }) }
func l3TW(_ a: [Int]) -> Int { let b: [Int?] = gTW(a, gTW(a, a)); let c: [Int?] = Array(a); return b.count + c.count }

// MARK: ua
enum ErUA: Error { case a(Int), b; var c: Int { if case .a(let n) = self { n } else { 0 } } }
func t1UA(_ n: Int) throws(ErUA) -> Int { guard n > 0 else { throw .b }; if n > 5 { throw ErUA.a(n) }; return n }
func t2UA(_ n: Int) -> Int { do { return try t1UA(n) } catch .a(let k) where k > 6 { return k } catch .b { return -1 } catch { return error.c } }
func t3UA(_ l: [Int]) throws(ErUA) -> [Int] { try l.map { (x) throws(ErUA) in try t1UA(x) } }
func t4UA(_ l: [Int]) -> [Int] { (try? t3UA(l)) ?? l.compactMap { try? t1UA($0) } }
func t5UA(_ n: Int) -> Result<Int, ErUA> { do { return .success(try t1UA(n)) } catch { return .failure(error) } }
func t6UA(_ r: Result<Int, ErUA>) -> Int { switch r { case .success(let v) where v > 1: v; case .success: 1; case .failure(.a(let n)): n; case .failure(let e): e.c } }
func t7UA(_ r: Result<Int, ErUA>) throws(ErUA) -> String { let q = r.map { "\($0)" }.mapError { $0 }; return try q.get() + String((try? r.get()) ?? 0) }
func t8UA<E: Error>(_ f: () throws(E) -> Int) throws(E) -> Int { defer { cnt += 1 }; return try f() + 1 }
var cnt = 0
func t9UA() -> Int { let a = t8UA { 1 }; let b = (try? t8UA { () throws(ErUA) in try t1UA(9) }) ?? 0; let c = try! t8UA { try t1UA(1) } as Int; return a + b + c }
func u1UA(_ n: Int) -> String { var out = ""; outer: for i in 0..<n { for j in stride(from: 0, to: i, by: 2) { if j == 3 { continue outer }; if i * j > 40 { break outer }; out += "\(i)\(j)" } }; repeat { out.removeLast() } while out.count > 3; while let l = out.last, l != "0" { out.removeLast() }; return out }
func u2UA(_ x: Any.Type, _ y: UInt8, _ c: Character) -> Int { switch (y, c) { case (0, _): 1; case (1...9, "a"..."z"): 2; case (let k, "A") where k & 1 == 0: Int(k); case (UInt8(ascii: "z"), _): 4; default: 0 } }
func u3UA(_ a: Int?, _ b: Int??) -> Int { switch (a, b) { case (nil, nil): 0; case (let x?, .some(.some(let y))): x + y; case (.some, _), (_, .some): 1 } }
func u4UA(_ a: Int?) -> Int { guard let a, case let b = a * 2, b > 1 else { return 0 }; if let a = Optional(a + b), a < 4 { return a } else if a == 5 { return 5 }; return b }
struct SqUA: Sequence, IteratorProtocol { var n = 3; mutating func next() -> Int? { if n == 0 { return nil }; defer { n -= 1 }; return n } }
func u5UA() -> Int { var s = 0; for x in SqUA() where x > 1 { s += x }; for case let x? in [1, nil, 3] { s += x }; for (i, x) in zip(1..., SqUA()) { s += i * x }; let z = SqUA().reduce(into: 0) { $0 += $1 }; return s + z + Array(SqUA()).sorted(by: >)[0] + SqUA().map { $0 * 2 }.max()! + (SqUA().contains(2) ? 1 : 0) + SqUA().lazy.map { $0 + 1 }.filter { $0 > 1 }.first! }
struct StUA<T: Equatable>: Equatable { private(set) var i: [T] = []; var top: T? { i.last }; mutating func push(_ x: T...) { i += x }; @discardableResult mutating func pop() -> T? { i.isEmpty ? nil : i.removeLast() }; static func == (a: Self, b: Self) -> Bool { a.i == b.i }; init() {}; init(_ l: some Sequence<T>) { i = Array(l) } }
extension StUA: ExpressibleByArrayLiteral { init(arrayLiteral e: T...) { i = e } }
extension StUA where T == Int { var sum: Int { i.reduce(0, +) } }
func u6UA() -> Int { var s = StUA<Int>(); s.push(1, 2, 3); s.pop(); let q: StUA = [1, 2]; let r = StUA("abc"); return s.sum + (s == q ? 1 : 0) + (r.top == "c" ? 1 : 0) + (StUA([1.5]) == [1.5] ? 1 : 0) }
protocol ShUA { associatedtype U: Numeric; var area: U { get }; static var nm: String { get }; func sc(_ k: U) -> Self }
extension ShUA { func dbl() -> Self { sc(2) }; var twice: U { area * 2 }; static var nm: String { "sh" }; func cmp<O: ShUA>(_ o: O) -> Bool where O.U == U { area == o.area } }
struct CiUA: ShUA { var r: Double; var area: Double { .pi * r * r }; func sc(_ k: Double) -> CiUA { CiUA(r: r * k) } }
struct ReUA: ShUA { var w = 1, h = 2; var area: Int { w * h }; func sc(_ k: Int) -> ReUA { .init(w: w * k, h: h * k) }; static let nm = "re" }
func u7UA<S: ShUA>(_ s: S, _ n: S.U) -> S.U where S.U: Comparable { let d = s.dbl().dbl(); return max(d.area, n) + d.twice + S.U(exactly: 1)! }
func u8UA() -> Double { u7UA(CiUA(r: 1), 2) + Double(u7UA(ReUA(), 3)) + (ReUA().cmp(ReUA(w: 2, h: 1)) ? 1 : 0) + Double((CiUA.nm + ReUA.nm).utf8.count) }

// MARK: ub
import Swift
precedencegroup Pw { higherThan: MultiplicationPrecedence associativity: right }
infix operator **: Pw
prefix operator √
postfix operator ¡
func ** (a: Int, b: Int) -> Int { b == 0 ? 1 : a * a ** (b - 1) }
prefix func √ (a: Double) -> Double { a.squareRoot() }
postfix func ¡ (a: Int) -> Int { (1...max(1, a)).reduce(1, *) }
struct VcUB { var x = 0.0, y = 0.0; static func + (a: VcUB, b: VcUB) -> VcUB { VcUB(x: a.x + b.x, y: a.y + b.y) }; static prefix func - (a: VcUB) -> VcUB { VcUB(x: -a.x, y: -a.y) }; static func * (a: Double, b: VcUB) -> VcUB { VcUB(x: a * b.x, y: a * b.y) }; static func * (a: VcUB, b: Double) -> VcUB { b * a }; static func += (a: inout VcUB, b: VcUB) { a = a + b }; var len: Double { √(x * x + y * y) }; static func * (a: VcUB, b: VcUB) -> Double { a.x * b.x + a.y * b.y } }
func v1UB(_ a: VcUB, _ t: Double) -> Double { var p = a; p += 2 * a + -a * t + a * 0.5; p = -(p + a) * (1 - t); return p.len + p * a + 2 ** 3 ** 1 + Double(4¡) }
func + (a: Double, b: Int) -> Double { a + Double(b) }
final class NdUB { var v: Int; var nx: NdUB?; weak var pv: NdUB?; unowned let me: TrUB; init(_ v: Int, _ t: TrUB) { self.v = v; me = t } }
final class TrUB { var hd: NdUB?; var ct = 0; var cb: ((NdUB) -> Void)?; lazy var fst: Int? = self.hd?.v; subscript(i: Int) -> NdUB? { get { var n = hd; for _ in 0..<i { n = n?.nx }; return n } set { self[i - 1]?.nx = newValue } } }
extension TrUB { func ad(_ v: Int) { let n = NdUB(v, self); n.nx = hd; hd?.pv = n; hd = n; ct += 1; cb?(n) }; func su() -> Int { var s = 0, n = hd; while let c = n { s += c.v; n = c.nx }; return s } }
func v2UB() -> Int { let t = TrUB(); var l: [Int] = []; t.cb = { l.append($0.v) }; for i in 0..<4 { t.ad(i) }; t.hd?.nx?.v = 9; t.hd?.nx?.nx = nil; t[1]?.v += 3; t[0]?.nx?.v -= 1; t.hd!.nx!.v *= 2; let q = t.hd?.nx?.pv === t.hd; if t.hd?.nx?.nx == nil, q { t.cb = nil }; return t.su() + (t.fst ?? 0) + l.count + (t.hd?.nx.map { $0.v } ?? 0) + (t[7]?.me.ct ?? -1) }
func v3UB(_ n: Int) -> UInt8 { withUnsafeTemporaryAllocation(byteCount: n, alignment: 8) { b in b.initializeMemory(as: UInt8.self, repeating: 1); return b.reduce(0, &+) } }
func v4UB() -> Int { let p = UnsafeMutablePointer<Int>.allocate(capacity: 3); defer { p.deallocate() }; p.initialize(repeating: 2, count: 3); p[1] = 5; (p + 2).pointee += 1; let r = UnsafeRawPointer(p); let q = r.load(fromByteOffset: 8, as: Int.self); let b = UnsafeBufferPointer(start: p, count: 3); return q + b.reduce(0) { $0 + $1 } + b[1] + p.advanced(by: 1).pointee + r.assumingMemoryBound(to: Int.self)[0] + MemoryLayout<Int>.stride }
func v5UB(_ a: [UInt8]) -> UInt32 { a.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 1, as: UInt32.self) }.bigEndian | UInt32(a[0]) << 24 ^ ~0 & 0xff }
func v6UB(_ x: UInt64) -> (hi: UInt32, lo: UInt32) { (hi: UInt32(truncatingIfNeeded: x >> 32), lo: .init(truncatingIfNeeded: x)) }
func v7UB(_ x: Int32) -> Int { let (q, r) = Int(x).quotientAndRemainder(dividingBy: 7); let m = x.multipliedReportingOverflow(by: 3); let (v, o) = x.addingReportingOverflow(1); let w = v6UB(UInt64(bitPattern: Int64(x))); return q + r + (m.overflow || o ? 0 : Int(m.partialValue &+ v)) + Int(w.hi ^ w.lo) + x.leadingZeroBitCount + Int(x.magnitude) + Int(clamping: x) }
func v8UB(_ s: Substring) -> [String: [Int]] { var d: [String: [Int]] = [:]; for (i, w) in s.split(separator: ",").enumerated() { d[String(w), default: []].append(i); d["n"]?.append(1); d[String(w)]![0] += 1 }; let k = d.keys.filter { $0.hasPrefix("a") }.sorted(); d = d.filter { !$0.value.isEmpty }; d.merge([("z", [1])]) { $0 + $1 }; for j in k { d.removeValue(forKey: j) }; return d.mapValues { $0.map { -$0 } } }
func v9UB<K: Hashable, V>(_ l: [V], by f: (V) -> K) -> [K: [V]] { var o = [K: [V]](); for x in l { o[f(x), default: []].append(x) }; return o }
func w1UB() -> Int { let g = v9UB([1, 2, 3], by: { $0 % 2 == 0 }); let h = v9UB(["a", "bb"]) { $0.count }; return g[true]!.count + h[1]!.count + (g[false]?.first ?? 0) + g.values.map(\.count).reduce(0, +) }
struct WrUB<Z> { var z: Z; func mp<Y>(_ f: (Z) -> Y) -> WrUB<Y> { .init(z: f(z)) }; static func pu(_ z: Z) -> Self { .init(z: z) } }
extension WrUB: Equatable where Z: Equatable {}
extension WrUB: Comparable where Z: Comparable { static func < (l: WrUB, r: WrUB) -> Bool { l.z < r.z } }
func w2UB() -> Bool { let a = WrUB.pu(3), b = a.mp { Double($0) + 1 }.mp { [$0] }; return a == .pu(3) && b != WrUB(z: [1.0]) && [a, .pu(1)].min()! < a && max(a, .pu(9)) >= a && b.z[0] > 1 }

// MARK: ud
protocol AnUD: AnyObject { var nm: String { get set }; func sp() -> String; init(nm: String) }
extension AnUD { func hi(_ o: (any AnUD)?) -> String { (o?.nm ?? "x") + sp() }; static func mk() -> Self { Self(nm: "k") }; var up: Self { self } }
class DoUD: AnUD { var nm: String; required init(nm: String) { self.nm = nm }; func sp() -> String { "w" }; deinit { nm = "" } }
final class PuUD: DoUD { override func sp() -> String { super.sp() + nm }; override var nm: String { didSet { if nm != oldValue { ch += 1 } } willSet { ch += newValue.count } }; var ch = 0; convenience init() { self.init(nm: "p"); ch = 2 } }
func x1UD(_ l: [any AnUD]) -> String { var r = ""; for a in l { a.nm += "!"; r += a.hi(l.first); if let p = a as? PuUD { r += "\(p.ch)" } else if a is DoUD { r += "d" } }; l[0].nm = "z"; l.forEach { $0.nm = r }; return r + l.map { $0.sp() }.joined() + (l.last?.up.nm ?? "") }
func x2UD() -> String { x1UD([DoUD(nm: "a"), PuUD(), DoUD.mk(), PuUD.mk()]) + type(of: PuUD.mk()).mk().nm }
func x3UD<A: AnUD>(_ a: A, _ t: A.Type) -> (A, any AnUD) { a.nm = t.mk().nm; a.up.nm.append("c"); return (t.init(nm: a.nm), a) }
func x4UD(_ o: inout [Int]?) -> Int? { o?.append(1); o?[0] = 3; o![0] += 1; let n = o?.count; o? += [2]; let k = o?.first.map { $0 + 1 }; if o?.isEmpty == false, let l = o?.last, l != n ?? 0 { return l }; return k.flatMap { $0 > 0 ? $0 : nil } }
struct PrUD { var a: (x: Int, y: [Int]) = (1, [2]); var b: [String: PrUD?] = [:]; subscript(dynamicMember s: String) -> Int { a.x }; func callAsFunction(_ n: Int...) -> Int { n.count + a.y.count } }
func x5UD() -> Int { var p = PrUD(); p.a.y[0] += 1; p.a.x = p(1, 2); p.b["a"] = PrUD(); p.b["a"]??.a.x = 4; p.b["c"] = .some(nil); p.b["d"] = nil; let q = p; let (x, y) = q.a; return x + y.count + p.b.count + p() + (p.b["a"]??.a.x ?? 0) + (p.b["c"] == nil ? 1 : 0) }
extension PrUD? { static func == (l: Self, r: Int) -> Bool { false } }
@inline(never) func x6UD(_ f: @escaping (Int) -> Int, _ n: Int) -> (Int) -> Int { n == 0 ? f : { x in x6UD({ f(f($0)) }, n - 1)(x) } }
func x7UD() -> Int { let c: (Int) -> (Int) -> Int = { a in { b in a - b } }; let ad = { (a: Int, b: Int) in a + b }; func ap<T>(_ x: T, _ f: (T) -> T) -> T { f(x) }; var s = 0; let i = { s += 1 }; i(); i(); return c(1)(2) + ad(1, 2) + ap(3) { $0 * 2 } + ap(s, { -$0 }) + x6UD({ $0 + 1 }, 2)(1) + [ad, (+), (-), max].map { $0(4, 2) }.reduce(0, ad) }
func x8UD(_ s: String) -> [Character: Int] { s.lowercased().filter { $0.isLetter }.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
func x9UD(_ s: String) -> Int? { guard let i = s.firstIndex(of: ":") else { return nil }; let a = s[..<i], b = s[s.index(after: i)...]; let t = b.drop { $0 == " " }.prefix { $0 != ";" }; return Int(a) ?? Int(t, radix: 16) ?? (s.hasSuffix(";") ? s.utf8.count : nil) }
func y1UD(_ b: some BinaryInteger, _ f: some BinaryFloatingPoint) -> Double { Double(b) * Double(f) + Double(Int(b) << 1) }
func y2UD<T: FixedWidthInteger & UnsignedInteger>(_ v: T) -> [UInt8] { (0..<T.bitWidth / 8).map { UInt8(truncatingIfNeeded: v >> ($0 * 8)) } }
func y3UD() -> Int { let a: [UInt8] = y2UD(UInt16(513)), b = y2UD(1 as UInt32); let c = a.elementsEqual([1, 2]) && !b.starts(with: a); let z = zip(a, b).map { Int($0) * Int($1) }; return z[0] + (c ? 1 : 0) + Int(y1UD(2, 1.5 as Float)) + a.enumerated().map { $0.offset * Int($0.element) }.reduce(0, +) }

// MARK: xe
struct MxXE<let N: Int> { var a: InlineArray<N, Int>; subscript(i: Int) -> Int { get { a[i] } set { a[i] = newValue } }; init(_ v: Int) { a = .init(repeating: v) }; var n: Int { N } }
func a1XE() -> Int { var m = MxXE<4>(1); m[2] += 3; for i in m.a.indices { m[i] *= 2 }; let k: InlineArray<3, UInt8> = [1, 2, 3]; return m[2] + m.n + Int(k[1]) + k.count }
struct FdXE: ~Copyable { var n: Int; init(_ n: Int) { self.n = n }; deinit { clo += n }; consuming func rel() -> Int { let k = n; discard self; return k }; borrowing func peek() -> Int { n }; mutating func bump() { n += 1 } }
var clo = 0
func a2XE() -> Int { var f = FdXE(1); f.bump(); let g = f; let p = g.peek(); func tk(_ f: consuming FdXE) -> Int { f.n }; func br(_ f: borrowing FdXE) -> Int { f.n }; let h = FdXE(3); return p + g.rel() + br(h) + tk(h) }
enum LiXE<T: ~Copyable>: ~Copyable { case nn; case mo(T) }
struct BxXE<T: ~Copyable>: ~Copyable { let p: UnsafeMutablePointer<T>; init(_ v: consuming T) { p = .allocate(capacity: 1); p.initialize(to: v) }; deinit { p.deinitialize(count: 1); p.deallocate() }; var v: T { _read { yield p.pointee } _modify { yield &p.pointee } } }
func a3XE() -> Int { var b = BxXE(FdXE(2)); b.v.bump(); b.v.n += 1; let c = BxXE(5); return b.v.n + c.v + b.v.peek() }
func a4XE(_ s: borrowing Span<Int>) -> Int { var t = 0; for i in 0..<s.count { t += s[i] }; return t }
func a5XE() -> Int { let a = [1, 2, 3]; return a4XE(a.span) }
func a6XE<each T>(_ t: repeat each T) {}
struct OpXE: OptionSet { let rawValue: UInt8; static let a = OpXE(rawValue: 1 << 0), b = OpXE(rawValue: 1 << 1); static let ab: OpXE = [.a, .b] }
func a7XE(_ o: OpXE) -> Bool { var o = o; o.insert(.a); o.formUnion([.b]); o.remove(.b); let q: OpXE = o.union(.b).subtracting(.a); return q.contains(.b) && !o.isEmpty && o != [] && o.isSubset(of: .ab) && [OpXE.a, .b].allSatisfy(OpXE.ab.contains) }
struct TkXE: Hashable, Comparable { enum Kd: UInt8, Hashable { case id, nu }; var k: Kd = .id, t: String; static func < (l: TkXE, r: TkXE) -> Bool { (l.k.rawValue, l.t) < (r.k.rawValue, r.t) } }
func a8XE(_ l: Set<TkXE>) -> [TkXE] { var s = l; s.insert(.init(t: "a")); s.insert(TkXE(k: .nu, t: "b")); let (i, m) = s.insert(.init(t: "c")); if i { s.remove(m) }; let d = Dictionary(uniqueKeysWithValues: s.map { ($0, $0.t.count) }); let e = Dictionary(grouping: s, by: \.k); return s.sorted() + s.sorted { ($0.t, $1.k.rawValue) < ($1.t, $0.k.rawValue) } + s.filter { d[$0]! > 0 && e[$0.k]?.count ?? 0 > 0 } }
#if hasFeature(Embedded)
let pl = 1
#else
let pl = "no"
#endif
@available(*, deprecated) func a9() -> Int { pl }
func b1XE() -> Int { if #available(macOS 10, *) { return 1 } else { return pl } }
func b2XE(_ x: Int) -> Int { let y: Int; if x > 1 { y = 1 } else { y = 2 }; let z: Int, w: Int; (z, w) = (y, y + 1); let (_, u) = (1, z), _ = w; let v = switch u { case 1: "a"; case 2: "b"; default: "c" }; return v.count + { $0 + 1 }(u) + (x as Int?)! + (((x))) }
func b3XE(_ a: inout [Int], _ b: inout Int) { swap(&a[0], &b); a.withUnsafeMutableBufferPointer { p in p[1] = b; p.swapAt(0, 1) }; let k = a.partition { $0 > 1 }; a[k...].sort(by: >); a[..<k].reverse(); a.removeSubrange(k..<a.endIndex); a.append(contentsOf: (0..<3).lazy.map { -$0 }) }
func b4XE(_ s: StaticString, _ f: String = #function, _ l: UInt = #line) -> String { "\(f):\(l) \(s.utf8CodeUnitCount)" + b4bXE() }
func b4bXE(_ x: Int? = nil, y: [Int] = [], z: (Int) -> Int = { $0 }, _ w: @autoclosure () -> Int = 1) -> String { "\(x ?? y.count + z(1) + w()) \(x as Any?  == nil)" }

// MARK: xf
protocol StXF { associatedtype El; associatedtype It: IteratorProtocol where It.Element == El; func mk() -> It; var ct: Int { get } }
struct AnSXF<E>: StXF { let f: () -> AnyIterator<E>; let ct: Int; func mk() -> AnyIterator<E> { f() }; init<S: StXF>(_ s: S) where S.El == E { ct = s.ct; f = { AnyIterator(s.mk()) } } }
struct RgXF: StXF { var n: Int; func mk() -> Range<Int>.Iterator { (0..<n).makeIterator() }; var ct: Int { n } }
struct MpXF<B: StXF, R>: StXF { let b: B; let t: (B.El) -> R; struct It: IteratorProtocol { var i: B.It; let t: (B.El) -> R; mutating func next() -> R? { i.next().map(t) } }; func mk() -> It { It(i: b.mk(), t: t) }; var ct: Int { b.ct } }
extension StXF { func mp<R>(_ t: @escaping (El) -> R) -> MpXF<Self, R> { MpXF(b: self, t: t) }; func rd<R>(_ i: R, _ f: (R, El) throws -> R) rethrows -> R { var r = i, it = mk(); while let x = it.next() { r = try f(r, x) }; return r }; var er: AnSXF<El> { AnSXF(self) } }
extension StXF where El: AdditiveArithmetic { var sum: El { rd(.zero) { $0 + $1 } }; static func + <O: StXF>(a: Self, b: O) -> El where O.El == El { a.sum + b.sum } }
extension StXF where El == String { func jn(_ s: some StringProtocol = ", ") -> String { rd("") { $0.isEmpty ? $1 : $0 + s + $1 } } }
func a1XF() -> String { let r = RgXF(n: 4); let m = r.mp { $0 * 2 }.mp(Double.init), s = m.sum + r.mp { Double($0) }.sum; let j = r.mp { "\($0)" }.jn(",") + r.mp { "n\($0)" }.jn("-"[...]); let e: [AnSXF<Int>] = [r.er, r.mp { -$0 }.er]; return j + "\(s) \(e.map(\.sum).reduce(0, +)) \(r + r.mp { $0 + 1 })" }
indirect enum ExXF { case ad(ExXF, ExXF), mu(ExXF, ExXF); case nu(Double), va(String), nt(ExXF, by: (Double) -> Double = { -$0 }) 
  func ev(_ e: [String: Double] = [:]) throws(Mi) -> Double { switch self { case let .ad(a, b): return try a.ev(e) + b.ev(e); case .mu(let a, let b): return try a.ev(e) * b.ev(e); case .nu(let n): return n; case .va(let s): guard let v = e[s] else { throw Mi(n: s) }; return v; case .nt(let x, by: let f): return f(try x.ev(e)) } }
  struct Mi: Error { let n: String } 
  static func + (a: ExXF, b: ExXF) -> ExXF { .ad(a, b) }
  static func * (a: ExXF, b: ExXF) -> ExXF { .mu(a, b) } 
  var smp: ExXF { switch self { case .ad(.nu(0), let x), .ad(let x, .nu(0)), .mu(.nu(1), let x), .mu(let x, .nu(1)): return x.smp; case .mu(.nu(0), _), .mu(_, .nu(0)): return .nu(0); case let .ad(.nu(a), .nu(b)): return .nu(a + b); case .ad(let a, let b): return a.smp + b.smp; default: return self } } }
extension ExXF: ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral, ExpressibleByStringLiteral { init(floatLiteral v: Double) { self = .nu(v) }; init(integerLiteral v: Int) { self = .nu(Double(v)) }; init(stringLiteral s: String) { self = .va(s) } }
func a2XF() -> Double { let e: ExXF = 2 * "x" + 1.5 * 1 + "y" * 0; let n = ExXF.nt("x"); do { let v = try e.smp.ev(["x": 3, "y": 1]); return v + (try n.ev(["x": 1])) } catch { return error.n == "x" ? -1 : -2 } }
struct PaXF<O> { let run: (inout Substring) -> O?; func map<P>(_ f: @escaping (O) -> P) -> PaXF<P> { .init { i in self.run(&i).map(f) } }; func fm<P>(_ f: @escaping (O) -> PaXF<P>) -> PaXF<P> { PaXF<P> { i in let o = i; guard let x = run(&i), let y = f(x).run(&i) else { i = o; return nil }; return y } }; func many() -> PaXF<[O]> { PaXF<[O]> { i in var r: [O] = []; while let x = run(&i) { r.append(x) }; return r } }
  static func | (a: PaXF, b: @autoclosure @escaping () -> PaXF) -> PaXF { PaXF { a.run(&$0) ?? b().run(&$0) } } }
func chXF(_ p: @escaping (Character) -> Bool) -> PaXF<Character> { PaXF { i in guard let c = i.first, p(c) else { return nil }; i.removeFirst(); return c } }
let dg = chXF { $0.isNumber }.many().map { Int(String($0)) ?? 0 }, op = chXF { $0 == "+" }
func a3XF(_ s: String) -> Int? { var r = s[...]; let p = dg.fm { a in op.fm { _ in dg.map { a + $0 } } } | dg; defer { _ = r }; return p.run(&r) }
class ObXF { typealias H = (_ o: Int, _ n: Int) -> Void; private var hs: [(id: Int, h: H)] = []; private(set) var v = 0 { didSet { guard oldValue != v else { return }; hs.forEach { $0.h(oldValue, v) } } }; func on(_ h: @escaping H) -> () -> Void { let id = (hs.last?.id ?? 0) + 1; hs.append((id, h)); return { [weak self] in self?.hs.removeAll { $0.id == id } } }; func st(_ f: (inout Int) -> ()) { f(&v) } }
func a4XF() -> [Int] { let o = ObXF(); var l = [Int](); let c = o.on { l += [$0, $1] }; o.st { $0 += 2 }; c(); o.st { $0 = 9 }; let u = o.on { _, n in l.append(n) }; o.st { v in v = v > 1 ? 1 : 0 }; _ = u; return l }

// MARK: xh
func h1XH(_ p: UnsafePointer<UInt8>, _ n: Int) -> Int { UnsafeBufferPointer(start: p, count: n).reduce(n) { $0 + ($1 == 10 ? 1 : 0) } }
func h2XH(_ p: UnsafeMutablePointer<UInt8>, _ n: Int) -> Int { UnsafeBufferPointer(start: p, count: n).reduce(n) { $0 + ($1 == 10 ? 1 : 0) } }
func h3XH(_ p: UnsafeMutablePointer<UInt8>, _ n: Int) -> Int { let a = UnsafeBufferPointer(start: p, count: n).filter { $0 == 10 }; return a.count }
func h4XH(_ p: UnsafeMutablePointer<UInt8>, _ n: Int) -> Bool { UnsafeBufferPointer(start: p, count: n).contains { $0 == 10 } }
func h5XH(_ p: UnsafePointer<UInt8>, _ n: Int) -> Int { n == 0 ? 0 : UnsafeBufferPointer(start: p, count: n).reduce(n) { $0 + ($1 == 10 ? 1 : 0) } }

// MARK: xk
func sayXK(_ n: Int) {}
func aXK(_ n: Int) -> Int { var x = n { didSet { sayXK(oldValue) } }; x = 5; return x }
func cXK(_ n: Int) -> Int { lazy var y = n + 1; return y + y }
func shXK(_ n: Int) -> Int { let f = { (n: String) -> Int in lazy var y = n.utf8.count; let k = 2; var z = n.isEmpty ? k : y { willSet { sayXK(newValue) } }; z += y; return z }; return f("a") + n }
struct QXK { var v = 3
  func m(_ n: Int) -> Int { lazy var y = v + n; var z = v { didSet { sayXK(v + n) } }; z = y; return z }
  mutating func w() -> Int { var z = v { didSet { v = oldValue } }; z = 1; return z } }
final class RXK { var v = 3
  func m(_ n: Int) -> Int { lazy var y = v + n + self.v; lazy var g: () -> Int = { [self] in v + n }; return y + g() } }
struct AXK { var g: () -> Int = {
    let fd = 1
    func create(_ r: Int) -> Int { r + fd }
    let r = create(2)
    return create(r)
} }
func dXK(_ f: () -> Int = { let fd = 1; func create(_ r: Int) -> Int { r + fd }; let r = create(2); return create(r) }) -> Int { f() }
struct TXK { subscript(_ i: Int, _ f: (Int) -> Int = { let k = 1; func up(_ r: Int) -> Int { r + k }; let r = up($0); return up(r) }) -> Int { f(i) } }
func oXK() -> Int {
  lazy var y: Int = { let k = 1; func up(_ r: Int) -> Int { r + k }; let r = up(1); return up(r) }()
  func e(_ g: () -> Int = { let k = 1; func up(_ r: Int) -> Int { r + k }; let r = up(1); return up(r) }) -> Int { g() + dXK() + TXK()[1] }
  return e() + y
}

// MARK: xn
let k = "global", kk = 1
func sayXN(_ n: Int) {}
func gXN(_ n: Int) -> Int { let k = n; var sum = 0; var x = k { didSet { sum += x + n } }; x = 5; return x + sum }
func hXN(_ n: Int) -> Int { let k = n; lazy var y = k + 1; func twice() -> Int { y * 2 }; return twice() + y }
func iXN(_ n: Int) -> Int { let kk = "a"; lazy var y = kk; var z = kk { didSet { sayXN(late) } }; let late = 3; z = "b"; return y.utf8.count + z.utf8.count + late }
func jXN(_ n: Int) -> Int { let f = { (m: Int) -> Int in let k = m + n; lazy var y = k; var z = [k] { didSet { sayXN(k) } }; z.append(y); return z.count + y }; return f(1) }
func lXN(_ n: Int) -> [Int] { [1, 2].map { e in let k = e + n; lazy var y = k * 2; let r = y + 1; return r } }
func mXN(_ a: [UInt8]) -> [UInt8] { a.map { let k = $0; lazy var y = k; return y } }
struct QXN { var v = 3; func m(_ n: Int) -> Int { let w = v; lazy var y = w + v; lazy var c = { y + n }; return c() } }
func oXN() { struct L { var a = 1 }; let l = L(); lazy var b = l.a; var c = L() { willSet { sayXN(newValue.a) } }; c.a = b; lazy var d: Array = [b]; _ = d }

// MARK: xo
struct QXO { var v = 3
  mutating func w() -> Int { var z = 2 { didSet { v = oldValue } }; z = 1; return z }
  mutating func w2() -> Int { var z = v { didSet { self.v = oldValue } }; z = 1; return z } }

// MARK: xp
func s1XP(_ n: Int) -> Int { let f = { (n: String) -> Int in lazy var y = n.utf8.count; return y }; return f("a") + n }

// MARK: xq
func sayXQ(_ n: Int) {}
func outerXQ(_ n: Int) -> Int {
  let step = n
  func help(_ a: Int) -> Int { a + step }
  func pure(_ a: Int) -> Int { a * 2 }
  struct L { var a = pure(3); let b = pure(1); lazy var d = a + b; var e = pure(4) { didSet { sayXQ(oldValue + pure(e)) } }
    subscript(_ i: Int, _ j: Int = pure(5)) -> Int { i + j }; func f(_ k: Int = pure(6)) -> Int { k + e } }
  var x = help(1) { didSet { let was = help(oldValue); sayXQ(was + step) } }
  var y = L() { willSet { sayXQ(newValue.b) } didSet { sayXQ(oldValue.f() + step + x) } }
  y.e = 4; x = y[1] + y.d
  let g = { (m: Int) -> Int in var z = help(m) { didSet { sayXQ(oldValue + m + step) } }; z += 1; struct K { var q = pure(1) }; return z + K().q }
  return g(x)
}

// MARK: xu
func runXU(_ f: () -> Void) { f() }
func giveXU<R>(_ f: () -> R) -> R { f() }
func sayXU(_ s: String) {}
enum EXU { case a, b(Int) }
func aXU(_ b: Bool, _ x: Int, _ e: EXU) {
  runXU { let f = giveXU { switch x { case 1: "a"; default: "c" } }; sayXU(f) }
  runXU { let f: Double = giveXU { if b { 1 } else { 2.5 } }; _ = f * 2 }
  runXU { let f: Int? = giveXU { if b { x } else { nil } }; _ = f }
  runXU { runXU { let f = giveXU { giveXU { if b { "p" } else { "q" } } }; sayXU(f) } }
  _ = [1, 2].map { n in [n].map { m in switch e { case .a: m; case .b(let k): k + n } } }
  runXU { let s = "x\(giveXU { if b { "p" } else { "q" } })"; sayXU(s) }
  runXU { let v = if b { giveXU { switch x { case 0: UInt8(1); default: 2 as UInt8 } } } else { 3 as UInt8 }; _ = v }
  runXU { runXU { if b { sayXU("a") } else { sayXU("b") } } }
  runXU { let f = { () -> Int in if b { 1 } else { fatalError() } }; let g = giveXU { if b { f } else { { 2 } } }; _ = g() }
  let c = { let d = { if b { [x] } else { [] } }; return d() }
  _ = c().count
  lazy var z = giveXU { giveXU { if b { x } else { 0 } } }
  runXU { _ = giveXU { let i = giveXU { if b { 1 } else { 2 } }; return i + 1 } }
}

// MARK: xw
func giveXW<T>(_ m: () -> T) -> T { m() }
func f1XW(_ x: Int) -> Int { let g = { giveXW { if x > 1 { 1 } else { x } } }; return g() }
func f2XW(_ x: Int) -> Int { giveXW { let y = giveXW { switch x { case 0: 1; default: x } }; return y } }
func f3XW(_ x: Int) -> Int { giveXW { switch x { case 0: 1; default: x } } }
func f4XW(_ x: Int) -> Int { giveXW { giveXW { switch x { case 0: 1; default: x } } } }
func f5XW(_ x: Int?) -> Int { giveXW { giveXW { if let x { x } else { 2 } } } }
protocol PAXW<A> { associatedtype A; var a: A { get }; func m() -> A }
func f6XW(_ p: any PAXW<Int>, _ b: Bool) { let v = giveXW { let w = giveXW { if b { p.a } else { p.m() } }; return w + 1 }; _ = v; let c = { giveXW { [p].map { q in q.m() } } }; _ = c() }

// MARK: xy
func giveXY<R>(_ f: () -> R) -> R { f() }
func runXY(_ f: () -> Void) { f() }
func v1XY(_ b: Bool, _ x: Int) { let f: Void = giveXY { if b { _ = "a" } else { _ = x } }; _ = f }
func v2XY(_ b: Bool, _ x: Int) { let f = giveXY { if b { "a" } else { x } }; _ = f }
func v3XY(_ b: Bool, _ x: Int) { runXY { let f = giveXY { if b { "a" } else { x } }; _ = f } }
func v4XY(_ b: Bool, _ x: Int) { runXY { runXY { let f = giveXY { switch x { case 1: "a"; default: x } }; _ = f } } }
func v5XY(_ b: Bool, _ x: Int) { let c = { giveXY { if b { [x] } else { x } } }; _ = c() }

// MARK: xlit
func anyXLIT(_ a: Any) {}
func runXLIT(_ f: () -> Void) { f() }
func giveXLIT<R>(_ f: () -> R) -> R { f() }
func c4XLIT() { let x: Any = []; _ = x; _ = [] }
func c5XLIT() { anyXLIT([]); anyXLIT([1, "a"]); anyXLIT([1: 2, 3: "a"]) }
func c8XLIT() { for _ in [] {}; for _ in [1, "a"] {} }
func d1XLIT() { let (x, y) = ([], 1); _ = (x, y) }
func d5XLIT() { let d = { let y = []; _ = y; let z = [1, "a"]; _ = z; let u = [1: 2, 3: "a"]; _ = u }; d() }
func d6XLIT(_ b: Bool) { let x = b ? [] : []; _ = x }
func d7XLIT(_ b: Bool) { let x = if b { [] } else { [] }; _ = x }
func d8XLIT() { let x = [[]]; _ = x }
func d9XLIT() -> Any { [] }
func e2XLIT(_ b: Bool) -> Any { if b { [] } else { [1, "a"] } }
func e5XLIT() { let x = try! []; _ = x }
let e7 = { [] }
func f1XLIT() { var x: Any; x = []; _ = x; x = [1, "a"] }
func f3XLIT() { let x = [].count; _ = x; let y: Any? = []; _ = y }
func a1XLIT(_ b: Bool, _ x: Int) { let d = { if b { [x] } else { [] } }; _ = d() }
func a2XLIT(_ b: Bool, _ x: Int) { let d = giveXLIT { if b { [] } else { [x] } }; _ = d }
func b2XLIT(_ b: Bool, _ x: Int) { runXLIT { _ = x; [] } }
func c3XLIT(_ b: Bool, _ x: Int) { let d = { switch x { case 0: [1: x]; default: [2: x] } }; _ = d() }

// MARK: inf
func bINF(_ f: inout (Int) -> Int) { let old = f; f = { old($0) + 1 }; _ = f(1) }
func b1INF(_ f: inout @Sendable (Int) -> Int, _ g: inout (() -> Void)) { g = {}; g(); _ = f(2) }
func b2INF(_ f: borrowing (Int) -> Int, _ k: __owned (Int) -> Int) -> Int { k(1) }
func useINF() { var f = { (x: Int) in x }; bINF(&f); var h: (Int) -> Int = f; bINF(&h); let t: (inout (Int) -> Int) -> Void = bINF; t(&h); let c = { (g: inout (Int) -> Int) in g = { $0 } }; c(&h) }
struct SINF { var f: (Int) -> Int; subscript(_ i: Int) -> (Int) -> Int { get { f } set { f = newValue } }; mutating func m() { bINF(&f); bINF(&self[1]) } }
/// @Twice in a comment
let s = "@Twice x"
func swINF(_ o: Optional<Int>) { switch o { case .none: break; @unknown default: break } }
@inline(never) @discardableResult func atINF(@_nonEphemeral _ p: UnsafeRawPointer, _ f: @escaping @convention(thin) () -> Void) -> Int { 1 }

// MARK: cw
enum E1CW: Error { case a, b(Int) }
func thCW(_ n: Int) throws(E1CW) -> Int { if n > 0 { throw .b(n) }; return n }
func c1CW(_ n: Int) -> Int { do { return try thCW(n) } catch where n > 3 { return 1 } catch { return 2 } }
func c2CW(_ n: Int) throws -> Int { do { return try thCW(n) } catch where n > 3 { return 1 } }
func c3CW(_ n: Int) -> Int { do { return try thCW(n) } catch .b(let k) where k > 3 { return k } catch where n == 1 { switch error { case .a: return 5; case .b: return 6 } } catch { return 2 } }
func c4CW(_ n: Int) -> Int { try! thCW(n) }
func c5CW(_ n: Int) throws(E1CW) -> Int { do { return try thCW(n) } catch where n > 3 { return 1 } }
func c6CW(_ n: Int) -> Int { let c = { () -> Int in do { return try thCW(n) } catch where n > 3 { return 1 } catch { return 2 } }; return c() }
func vbCW(_ f: (Void) -> Int) -> Int { f(()) }
func vcCW() -> Int { vbCW { 1 } + vbCW { _ in 2 } }
func vgCW<T>(_ x: T, _ f: (T) -> Int) -> Int { f(x) }
func vdCW() -> Int { vgCW(()) { 3 } }
final class EvCW<T> { var l: [(T) -> Void] = []; func on(_ f: @escaping (T) -> Void) { l.append(f) }; func go(_ t: T) { for f in l { f(t) } } }
func veCW(_ n: Int) { let e = EvCW<Void>(); e.on { _ = n }; e.on { x in _ = x }; e.go(()) }
func vhCW(_ f: ((Int, Int)) -> Int) -> Int { f((1, 2)) }
func viCW(_ p: (Int, Int) -> Int) -> Int { vhCW { a, b in a + b } + vhCW { $0 + $1 } + vhCW { $0.0 } + vhCW(p) + vhCW { (a, b) in a * b } + vhCW { (a: Int, b: Int) -> Int in a } }
func vjCW(_ f: ((Void) -> Int)?) {}
func vkCW(_ q: () -> Int) { vjCW { 4 }; _ = vbCW(q); _ = [(1, "a")].map { n, s in n }; _ = [1: "a"].map { k, v in k }; _ = [(1, 2)].filter { $0 < $1 } }
func vlCW<T>(_ f: (T) -> Int, _ x: T) -> Int { f(x) }
func vmCW() -> Int { vlCW({ 3 }, ()) }

// MARK: eqd
struct SEQD: Equatable, ExpressibleByArrayLiteral { init(arrayLiteral e: Int...) {}; static func == (x: SEQD, y: SEQD) -> Bool { true } }
struct DEQD: Equatable, ExpressibleByDictionaryLiteral { init(dictionaryLiteral e: (Int, Int)...) {}; static func == (x: DEQD, y: DEQD) -> Bool { true } }
struct NEQD: Equatable { static func == (x: NEQD, y: NEQD) -> Bool { true } }
func aEQD(_ s: SEQD) -> Bool { s == [1] }
func a1EQD(_ s: SEQD) -> Bool { [1] == s }
func a2EQD(_ s: SEQD) -> Bool { s != [1] }
func a3EQD(_ s: SEQD?) -> Bool { s == [1] }
func a4EQD(_ s: SEQD) -> Bool { s == [] }
func bEQD(_ s: DEQD) -> Bool { s == [1: 2] }
func b1EQD(_ s: DEQD) -> Bool { s == [:] }
func b2EQD(_ s: DEQD?) -> Bool { [1: 2] == s }
func takeEQD(_ s: SEQD, _ n: Int) {}
func takeEQD(_ s: Set<Int>, _ n: Int) {}
func takeEQD(_ s: [Int], _ n: Int) {}
func cEQD() { takeEQD([1], 2) }
infix operator +++
func +++ (_ a: SEQD, _ b: SEQD) -> Int { 1 }
func +++ <T: Equatable>(_ a: T, _ b: T) -> Bool { true }
func eEQD(_ s: SEQD) { _ = s +++ [1]; _ = [2] +++ s }

// MARK: ul
struct IUL: Equatable, Comparable, ExpressibleByIntegerLiteral { var v = 0; init(integerLiteral e: Int) { v = e }
  static func == (x: IUL, y: IUL) -> Bool { x.v == y.v }; static func < (x: IUL, y: IUL) -> Bool { x.v < y.v }
  static func + (x: IUL, y: IUL) -> IUL { x }; static func + (x: IUL, y: Int) -> IUL { x }; static prefix func - (x: IUL) -> IUL { x }
  static func += (x: inout IUL, y: IUL) {} ; static func | (x: IUL, y: IUL) -> IUL { x } }
struct FUL: Equatable, ExpressibleByFloatLiteral { init(floatLiteral e: Double) {}; static func == (x: FUL, y: FUL) -> Bool { true }; static func * (x: FUL, y: FUL) -> FUL { x }; static func * (x: FUL, y: Double) -> FUL { x } }
struct TUL: Equatable, ExpressibleByStringLiteral { init(stringLiteral e: StaticString) {}; static func == (x: TUL, y: TUL) -> Bool { true }; static func + (x: TUL, y: TUL) -> TUL { x } }
struct BUL: Equatable, ExpressibleByBooleanLiteral { init(booleanLiteral e: Bool) {}; static func == (x: BUL, y: BUL) -> Bool { true } }
struct LUL: Equatable, ExpressibleByNilLiteral { init(nilLiteral: ()) {}; static func == (x: LUL, y: LUL) -> Bool { true } }
struct AUL: Equatable, ExpressibleByArrayLiteral { init(arrayLiteral e: IUL...) {}; static func == (x: AUL, y: AUL) -> Bool { true }; static func + (x: AUL, y: AUL) -> AUL { x }; static func + (x: AUL, y: [Int]) -> AUL { x } }
struct OUL: OptionSet { var rawValue: UInt8; static let a = OUL(rawValue: 1), b = OUL(rawValue: 2) }
class KUL: Equatable { static func == (x: KUL, y: KUL) -> Bool { x === y } }
class K2UL: KUL {}
enum EUL: Equatable { case a, b(Int); static func == (x: EUL, y: EUL) -> Bool { true } }
enum QUL: Int, Equatable { case a, b }
struct GUL<X: Equatable>: Equatable { var x: X; static func == (a: GUL, b: GUL) -> Bool { a.x == b.x }; static func != (a: GUL, b: GUL) -> Bool { false } }
func uliUL(_ a: IUL, _ b: IUL?, _ n: Int) { _ = a == 1; _ = 1 == a; _ = a < 2; _ = 2 > a; _ = a + 1; _ = 1 + a; _ = a + n; _ = b == 1; _ = -a + 3; _ = a + 1 + 2; _ = a != 3; _ = a <= 4; var c = a; c += 1; _ = a | 1 | 2; _ = a + 1 == 2; _ = (a, 1) == (1, 1) }
func ulfUL(_ a: FUL) { _ = a == 1.5; _ = a * 2.0; _ = 2.0 * a; _ = a * 1.0 * 2.0 }
func ultUL(_ a: TUL) { _ = a == "x"; _ = "x" + a; _ = a + "y" + "z"; _ = "a" == a }
func ulbUL(_ a: BUL, _ l: LUL) { _ = a == true; _ = l == nil; _ = nil == l; _ = a != false }
func ulaUL(_ a: AUL) { _ = a == []; _ = a + [1]; _ = [1, 2] + a; _ = a + [1] + [2]; _ = a != [1] }
func uloUL(_ a: OUL) { _ = a == []; _ = a == [.a]; _ = a == [.a, .b]; _ = a == .a; _ = a != []; _ = [.a] == a; _ = a.isEmpty || a == .b }
func ulkUL(_ a: KUL, _ b: K2UL, _ c: KUL?) { _ = a == b; _ = b == b; _ = c == a; _ = b != a; _ = c == nil }
func uleUL(_ a: EUL, _ b: EUL?, _ q: QUL) { _ = a == .a; _ = a == .b(1); _ = b == .a; _ = .a == a; _ = q == .a; _ = q != .b; _ = q.rawValue == 1 }
func ulgUL(_ a: GUL<Int>, _ b: GUL<IUL>, _ c: GUL<AUL>) { _ = a == GUL(x: 1); _ = b == GUL(x: 1); _ = a != GUL(x: 2); _ = c == GUL(x: [1]); _ = c.x == [1] }
func ulhUL<X: Equatable & ExpressibleByArrayLiteral, Y: Comparable & ExpressibleByIntegerLiteral>(_ x: X, _ y: Y) { _ = x == []; _ = y == 1; _ = y < 2; _ = y != 3; _ = [] == x }
func ulsUL(_ a: Set<Int>, _ b: [Int], _ c: [String: Int]) { _ = a == [1]; _ = b == [1]; _ = c == ["a": 1]; _ = b + [1] == [2]; _ = [1] == b; _ = [1: 2] == [1: 2] }

// MARK: iu
func iuf1IU(_ a: Int) -> Int! { a }
func iuf1IU(_ a: String) -> Int { 1 }
func iuf2IU(_ a: Int) -> String! { "" }
func iuf2IU(_ a: Int) -> Int! { a }
struct SIU { func m(_ a: Int) -> Int! { a }; func m(_ a: Int) -> String { "" }; subscript(_ i: Int) -> Int! { i }; subscript(_ i: Int) -> String { "" }
  init(_ a: Int) {}; init?(_ a: String) {}; init!(_ a: Bool) {}; init?(_ a: Int8) {}; init<B: BinaryInteger>(_ a: B) {} }
class CIU { init(_ a: Int) {}; init?(_ a: String) {}; init() {}; convenience init(_ a: Int8) { self.init() }
  func me(_ a: Int) -> Self { self }; func me(_ a: String) -> CIU { self }; func me(_ a: Int) -> Int { 1 } ; class func make(_ a: Int) -> Self { fatalError() }; class func make(_ a: Int) -> Int { 1 } }
class DIU: CIU {}
protocol PIU { init(_ a: Int); init?(_ a: String); static func up(_ a: Int) -> Self; func up(_ a: Int) -> Self }
extension PIU { init(_ a: Bool) { self.init(1) }; static func up(_ a: Int) -> Int { 1 }; func up(_ a: Int) -> Int { 1 } }
struct QIU: PIU { init(_ a: Int) {}; init?(_ a: String) {}; static func up(_ a: Int) -> QIU { QIU(1) }; func up(_ a: Int) -> QIU { self } }
struct AIU { static func + (x: AIU, y: [Int]) -> AIU { x } }
func iuwantIU<T>(_ a: T, _ b: T) -> T { a }
func iuuIU<T: PIU>(_ s: SIU, _ d: DIU, _ t: T, _ a: Set<Int>, _ b: [Int], _ i8: Int8) {
  let _: Int = iuf1IU(1); let _: Int? = iuf1IU(1); let _: Int = iuf2IU(1); let _: String = iuf2IU(1); let _: Int = s.m(1); let _: String = s.m(1); let _: Int = s[1]; let _: String = s[1]
  let _: SIU = SIU(1); let _: SIU? = SIU("a"); let _: SIU = SIU(true); let _: SIU = SIU(i8); let _: SIU? = SIU(i8); let _: DIU = DIU(1); let _: DIU = DIU(i8); let _: CIU = DIU(1); let _: DIU? = DIU("a"); let _: DIU = DIU()
  let _: DIU = d.me(1); let _: CIU = d.me("a"); let _: Int = d.me(1); let _: DIU = DIU.make(1); let _: Int = DIU.make(1); let _: CIU = d.me(1)
  let _: T = T(1); let _: T? = T("a"); let _: T = T(true); let _: T = t.up(1); let _: Int = t.up(1); let _: T = T.up(1); let _: Int = T.up(1); let _: QIU = QIU(1).up(1); let _: Int = QIU(1).up(1)
  let _: [Int?] = a.map { $0 } + b; _ = iuwantIU(iuf1IU(1), 2); let _: Double? = Double("1"); let _: Int = Int("1") ?? 0; let _: [SIU?] = [SIU(1), SIU("a")]; let _: Any = SIU(1); let _: AnyObject? = nil as DIU?
  _ = (iuf1IU(1) as Int) + 1; _ = iuf1IU(1) + 1; let _: Int8 = Int8(1) + Int8(i8); let _: UInt8? = UInt8(exactly: 3)
}

// MARK: oex
protocol POEX { var n: Int { get } }; struct X: POEX { var n = 1 }
protocol QOEX { associatedtype A; func a() -> A; func t(_ x: A) }
struct YOEX: QOEX { func a() -> Int { 1 }; func t(_ x: Int) {} }
func oexf1OEX<T>(_ a: T, _ b: T) -> Int { 1 }
func oexf1OEX(_ a: Any, _ b: Any) -> Bool { true }
func oexf2OEX<T>(_ a: T) -> [T] { [a] }
func oexf2OEX(_ a: any POEX) -> Bool { true }
func oexf3OEX<T: POEX>(_ a: T, _ b: Int) -> Int { 1 }
func oexf3OEX(_ a: any POEX, _ b: Int?) -> Bool { true }
func oexf4OEX<T: POEX>(_ a: T, _ b: T) -> Int { 1 }
func oexf4OEX(_ a: any POEX, _ b: any POEX) -> Bool { true }
func oexf5OEX<T: POEX>(_ a: T) -> (T) -> Void { { _ in } }
func oexf5OEX(_ a: any POEX) -> Bool { true }
func oexf6OEX<T: POEX>(_ a: T?) -> Int { 1 }
func oexf6OEX(_ a: any POEX) -> Bool { true }
func oexf7OEX<T: POEX>(_ a: [T]) -> Int { 1 }
func oexf7OEX(_ a: [any POEX]) -> Bool { true }
func oexf8OEX<T>(_ a: T.Type) -> Int { 1 }
func oexf8OEX(_ a: any POEX.Type) -> Bool { true }
func oexf9OEX<T: QOEX>(_ a: T) -> T.A { a.a() }
func oexf9OEX(_ a: any QOEX) -> Bool { true }
func oexg1OEX<T: QOEX>(_ a: T, _ b: (T.A) -> Void) -> Int { 1 }
func oexg1OEX(_ a: any QOEX, _ b: (Any) -> Void) -> Bool { true }
func oexg2OEX<T: POEX>(_ a: T, _ b: (T) -> Void) -> Int { 1 }
func oexg2OEX(_ a: any POEX, _ b: (any POEX) -> Void) -> Bool { true }
func oexg3OEX<T>(_ a: T, _ b: Int) -> Int { 1 }
func oexg3OEX<T: POEX>(_ a: T, _ b: Int) -> Bool { true }
func oexg4OEX<T>(_ a: inout T) -> Int { 1 }
func oexg4OEX(_ a: inout any POEX) -> Bool { true }
func oexuOEX(_ p: any POEX, _ q: any QOEX, _ o: (any POEX)?, _ l: [any POEX], _ t: any POEX.Type) {
  _ = oexf1OEX(p, p); _ = oexf1OEX(p, 1); _ = oexf2OEX(p); _ = oexf3OEX(p, 1); _ = oexf4OEX(p, p); _ = oexf5OEX(p); _ = oexf6OEX(p); _ = oexf7OEX(l); _ = oexf8OEX(t); _ = oexf9OEX(q); _ = oexg1OEX(q) { _ in }; _ = oexg2OEX(p) { _ in }; _ = oexg3OEX(p, 1); var r = p; _ = oexg4OEX(&r); _ = oexf2OEX(o); _ = oexf1OEX(o, p); _ = oexf7OEX([p]); _ = oexf1OEX(1, 2); _ = oexf4OEX(X(), X()); _ = oexf2OEX(X()); _ = oexf3OEX(X(), 1)
}
infix operator +-+
func +-+ <T: POEX>(_ a: T, _ b: T) -> Int { 1 }
func +-+ (_ a: any POEX, _ b: any POEX) -> Bool { true }
infix operator +-*
func +-* <T: POEX>(_ a: T, _ b: Int) -> Int { 1 }
func +-* (_ a: any POEX, _ b: Int) -> Bool { true }
func oexu2OEX(_ p: any POEX) { _ = p +-+ p; _ = p +-* 1; _ = X() +-+ X(); _ = X() +-* 2 }

// MARK: ov
struct AOV: ExpressibleByArrayLiteral { init(arrayLiteral e: Int...) {} }
struct DOV: ExpressibleByDictionaryLiteral { init(dictionaryLiteral e: (String, Int)...) {} }
struct IOV: ExpressibleByIntegerLiteral { init(integerLiteral e: Int) {} }
struct TOV: ExpressibleByStringInterpolation { init(stringLiteral e: String) {} }
protocol POV {}; protocol PQ: POV {}
struct XOV: PQ {}; class C: POV {}; final class CC: C {}
func ovp1OV(_ a: AOV) -> Int { 1 }
func ovp1OV(_ a: [Int]) -> Bool { true }
func ovp2OV(_ a: AOV) -> Int { 1 }
func ovp2OV<SOV: Sequence>(_ a: SOV) -> Bool { true }
func ovp3OV(_ a: IOV) -> Int { 1 }
func ovp3OV(_ a: Double) -> Bool { true }
func ovp4OV(_ a: IOV) -> Int { 1 }
func ovp4OV(_ a: Int?) -> Bool { true }
func ovp5OV(_ a: TOV) -> Int { 1 }
func ovp5OV(_ a: String) -> Bool { true }
func ovp6OV(_ a: any POV) -> Int { 1 }
func ovp6OV<Z: POV>(_ a: Z) -> Bool { true }
func ovp7OV(_ a: some POV) -> Int { 1 }
func ovp7OV(_ a: some PQ) -> Bool { true }
func ovp8OV(_ a: C) -> Int { 1 }
func ovp8OV(_ a: any POV) -> Bool { true }
func ovp9OV(_ a: () -> Int) -> Int { 1 }
func ovp9OV(_ a: () -> Void) -> Bool { true }
func ovq1OV(_ a: (Int) -> Int) -> Int { 1 }
func ovq1OV(_ a: (Int, Int) -> Int) -> Bool { true }
func ovq2OV(_ a: Int, _ b: Int = 1) -> Int { 1 }
func ovq2OV(_ a: Int) -> Bool { true }
func ovq3OV(_ a: Int...) -> Int { 1 }
func ovq3OV(_ a: Int, _ b: Int) -> Bool { true }
func ovq4OV(_ a: Any) -> Int { 1 }
func ovq4OV<Z>(_ a: Z) -> Bool { true }
func ovq5OV(_ a: AnyObject) -> Int { 1 }
func ovq5OV(_ a: Any) -> Bool { true }
func ovq6OV(_ a: UnsafePointer<Int>) -> Int { 1 }
func ovq6OV(_ a: [Int]) -> Bool { true }
func ovq7OV(_ a: UnsafeRawPointer) -> Int { 1 }
func ovq7OV(_ a: UnsafePointer<UInt8>) -> Bool { true }
func ovq8OV(_ a: DOV) -> Int { 1 }
func ovq8OV(_ a: [String: Int]) -> Bool { true }
func ovq9OV<Z>(_ a: [Z]) -> Int { 1 }
func ovq9OV<Z: Collection>(_ a: Z) -> Bool { true }
struct SOV { subscript(_ i: Int) -> Int { 1 }; subscript(_ i: Range<Int>) -> Bool { true }; subscript<R: RangeExpression>(_ r: R) -> UInt8 where R.Bound == Int { 1 }; subscript(_ i: IOV) -> Double { 1 }
  init(_ a: Int) {}; init(_ a: Int?) {}; init?(_ a: String) {}; init(_ a: Substring) {}; init<B: BinaryInteger>(_ a: B) {}
  func m(_ a: Int) -> Int { 1 }; func m(_ a: Int) -> Bool { true }; static func m(_ a: Int) -> UInt8 { 1 } }
extension POV { func e() -> Int { 1 } }; extension PQ { func e() -> Bool { true } }; extension XOV { func g() -> Int { 1 } }; extension PQ { func g() -> Bool { true } }
extension Array { func z() -> Int { 1 } }; extension Collection { func z() -> Bool { true } }; extension Array where Element == Int { func z() -> UInt8 { 1 } }
func ovuOV(_ x: XOV, _ c: CC, _ n: Int, _ o: Int?, _ s: SOV, _ a: [Int], _ b: [UInt8], _ pp: any POV, _ g: () -> Int, _ i8: Int8) {
  _ = ovp1OV([1]); _ = ovp1OV([]); _ = ovp2OV([1]); _ = ovp4OV(1); _ = ovp4OV(nil); _ = ovp5OV("a"); _ = ovp5OV("a\(n)"); _ = ovp6OV(x); _ = ovp6OV(pp); _ = ovp7OV(x); _ = ovp8OV(c); _ = ovp8OV(x)
  _ = ovp9OV { 1 }; _ = ovp9OV { }; _ = ovp9OV(g); _ = ovp9OV { _ = 1 }; _ = ovq1OV { $0 }; _ = ovq1OV { $0 + $1 }; _ = ovq1OV { a, b in a }; _ = ovq2OV(1); _ = ovq3OV(1, 2); _ = ovq3OV(1); _ = ovq3OV()
  _ = ovq4OV(1); _ = ovq4OV(pp); _ = ovq5OV(c); _ = ovq5OV(1); _ = ovq6OV([1]); _ = ovq6OV(a); _ = ovq8OV(["a": 1]); _ = ovq8OV([:]); _ = ovq9OV([1]); _ = ovq9OV(a); _ = ovq9OV(a[...]); _ = ovq9OV("a")
  _ = s[1]; _ = s[n]; _ = s[1..<2]; _ = s[1...]; _ = s[...2]; _ = SOV(1); _ = SOV(n); _ = SOV(o); _ = SOV(nil); _ = SOV("a"); _ = SOV(i8); _ = SOV("a".dropFirst())
  let _: Bool = s.m(1); let _: Int = s.m(1); _ = SOV.m(1) as UInt8; _ = x.e(); _ = x.g(); _ = a.z(); _ = b.z(); _ = a[...].z(); _ = (o ?? 1) + 2; _ = o.map { $0 + 1 } ?? n
}

// MARK: jsm
struct AJSM { static func + (x: AJSM, y: [Int]) -> AJSM { x } }
func jsmj4JSM(_ a: Set<Int>, _ b: [Int]) -> [Int?] { a.map { $0 } + b }

// MARK: ovr
class A1OVR { var a: Int?; var b: Int? = 1; var c = 1; weak var w: A1OVR?; unowned(unsafe) var u: A1OVR?; var t: (Int?, String?) }
class B1OVR: A1OVR {
  override var a: Int? { didSet { if a == nil { b = 2 } } }
  override var b: Int? { willSet { _ = newValue } }
  override var c: Int { didSet { _ = oldValue } }
  override var t: (Int?, String?) { didSet { } }
  var d: Int? { didSet { } }
  var e: Int!
  lazy var f: Int? = nil
  static var g: Int?; class var h: Int? { nil }
}
struct S1OVR { var a: Int? { didSet { } }; var b: Int?; let c: Int?; init() { c = nil } }

// MARK: gc
class BoxGC<T> { var v: T; init(_ v: T) { self.v = v }; func get() -> T { v }; func map<U>(_ f: (T) -> U) -> BoxGC<U> { BoxGC<U>(f(v)) }; class func of(_ v: T) -> BoxGC<T> { BoxGC(v) }; subscript(_ i: Int) -> T { get { v } set { v = newValue } } }
class IntBoxGC: BoxGC<Int> { override func get() -> Int { super.get() + 1 }; override var v: Int { didSet { n += 1 } }; var n = 0; convenience init() { self.init(0) }; override subscript(_ i: Int) -> Int { get { super[i] } set { super[i] = newValue } } }
class OptBoxGC<W>: BoxGC<W?> { lazy var c: Int = { self.v == nil ? 0 : 1 }(); override init(_ v: W?) { super.init(v) }; override func get() -> W? { v ?? super.get() } }
final class NodeGC<K: Comparable, V> { var k: K, v: V, l: NodeGC?, r: NodeGC?; weak var up: NodeGC<K, V>?
  init(k: K, v: V) { self.k = k; self.v = v }
  func find(_ x: K) -> NodeGC? { var n: NodeGC? = self; while let m = n { if x == m.k { return m }; n = x < m.k ? m.l : m.r }; return nil }
  func insert(_ x: K, _ y: V) { if x < k { if let l { l.insert(x, y) } else { l = NodeGC(k: x, v: y); l!.up = self } } else if r == nil { r = NodeGC(k: x, v: y); r?.up = self } else { r?.insert(x, y) } }
  var depth: Int { 1 + max(l?.depth ?? 0, r?.depth ?? 0) } }
protocol ShapeGC: AnyObject { associatedtype U: Numeric; var side: U { get set }; func area() -> U }
extension ShapeGC { func area() -> U { side * side }; func scale(by u: U) { side *= u }; static func == (a: Self, b: Self) -> Bool { a === b } }
final class SqGC: ShapeGC { var side = 2.0 }
class BaseGC { required init() {}; class var name: String { "base" }; func copy() -> Self { Self() }; static func make() -> Self { Self.init() }; func who() -> String { Self.name + type(of: self).name } }
class DerGC: BaseGC { override class var name: String { super.name + "!" }; override func copy() -> Self { let c = super.copy(); return c } }
struct PairGC<A, B> { var a: A, b: B; func swapped() -> PairGC<B, A> { .init(a: b, b: a) }; init(a: A, b: B) { self.a = a; self.b = b }; init(both a: A) where A == B { self.init(a: a, b: a) } }
extension PairGC where A: Equatable, B == Int { var same: Bool { a == a && b == 0 }; mutating func inc() { b += 1 } }
extension BoxGC where T == Int { func plus(_ n: Int) -> Int { v + n } }
extension BoxGC: Equatable where T: Equatable { static func == (a: BoxGC, b: BoxGC) -> Bool { a.v == b.v } }
enum TreeGC<T> { case leaf; indirect case node(TreeGC, T, TreeGC)
  func fold<R>(_ z: R, _ f: (R, T, R) -> R) -> R { switch self { case .leaf: z; case let .node(l, x, r): f(l.fold(z, f), x, r.fold(z, f)) } }
  var count: Int { fold(0) { $0 + 1 + $2 } } }
func gcuGC() {
  let b = BoxGC(1), i = IntBoxGC(), o = OptBoxGC<String>(nil); i.v += b.v; i[0] = b[1] + i.plus(2); _ = b == i; _ = b.map { "\($0)" }.map { $0.count }.get(); o.v = "x"; _ = o.c + (o.get()?.count ?? 0)
  let n = NodeGC(k: "a", v: 1); n.insert("b", 2); _ = n.find("b")?.v; _ = n.r?.up === n; _ = n.l?.r?.v ?? n.depth
  let s = SqGC(); s.scale(by: 2); _ = s.area() + 1; _ = s == s; let d = DerGC(); _ = d.copy().who(); _ = DerGC.make().copy(); let x: BaseGC = Bool.random() ? d : BaseGC(); _ = x.who()
  var p = PairGC(both: 3); p.inc(); _ = p.same; _ = p.swapped().a; _ = PairGC(a: "a", b: p).swapped().a.b; _ = PairGC(a: 1, b: 2).a
  let t = TreeGC.node(.leaf, 1, .node(.leaf, 2, .leaf)); _ = t.count; _ = t.fold("") { $0 + "\($1)" + $2 }; _ = [t, .leaf].map(\.count).reduce(0, +); if case .node(_, let v, .node) = t { _ = v }
  let f = b.get, g = BoxGC<Int>.of, h = IntBoxGC.init(_:); _ = f() + g(1).v + h(2).v; _ = [b, i].map { $0.get() }; _ = [d, x]; _ = (d as BaseGC) === x; if let y = x as? DerGC { _ = y.who() }
}

// MARK: ge
struct MaGE<T: Numeric> { var a: T
  static func + (x: MaGE, y: MaGE) -> MaGE { x }; static func + (x: MaGE, y: T) -> MaGE { x }; static func * <U: BinaryInteger>(x: MaGE, y: U) -> MaGE { x }; static prefix func - (x: MaGE) -> MaGE { x }
  func f(_ o: MaGE, _ t: T) -> MaGE { let r: MaGE = self + o + t; let s: MaGE<T> = -r + (o * 2); return s + a + t * t }
  func g(_ n: Int) -> T { let x: T = a * a + a; return x + 1 }
}
extension MaGE where T: BinaryFloatingPoint { func h(_ t: T) -> T { let y: T = t / 2 + a * 0.5; return -y + t.squareRoot() } }
func geAGE<T: BinaryInteger, U: BinaryInteger>(_ t: T, _ u: U) -> T { let r: T = t + 1 << 2; let s: U = u & 3 | 1; return r * T(s) + T(u) - t % 2 }
func geBGE<T: Comparable>(_ a: [T], _ o: T?) -> T? { let m: T? = a.first ?? o; return a.max() ?? m }
func geCGE<T>(_ a: [T], _ b: [T]) -> [T] { let r: [T] = a + b; return r + a.map { $0 } + (a + b).reversed() }
func geDGE<C: RangeReplaceableCollection>(_ a: C, _ b: C) -> C where C.Element == Int { let r: C = a + b; return r + [1] + b }
func geEGE<T: AnyObject & Equatable>(_ a: T, _ b: T?) -> Bool { a == b || a === b || b != nil && a != b! }
class BxGE<T> {}; class Ix: BxGE<Int> {}; class Gx<T>: BxGE<[T]> {}
extension BxGE: Equatable where T: Equatable { static func == (a: BxGE, b: BxGE) -> Bool { true } }
func geFGE<T: Equatable>(_ b: BxGE<Int>, _ i: Ix, _ g: Gx<T>, _ x: BxGE<[T]>, _ o: Ix?) -> Bool { b == i || i == i || i == b || g == x || x == x || o == b || o == i || i != b }
class VnGE { var a: Int?, b: VnGE?; var c, d: Int?; var e: Int? = 1, f: Int?, g = 2; var h: (Int?, Int?), i: Int? }

// MARK: gb
class BoxGB<T> {}
class IntBoxGB: BoxGB<Int> {}
extension BoxGB: Equatable where T: Equatable { static func == (a: BoxGB, b: BoxGB) -> Bool { true } }
func gbfGB(_ b: BoxGB<Int>, _ i: IntBoxGB) -> Bool { b == i }

// MARK: iu5
func ivf1IU5(_ a: Int) -> Int! { a }
struct SIU5 { func m(_ a: Int) -> Int! { a }; static func s() -> SIU5! { SIU5() }; var v: Int! = 1; subscript(_ i: Int) -> Int! { i }; init!(_ a: Bool) {}; init() {} }
class CIU5 { func m() -> CIU5! { self }; var c: CIU5!; init!(_ a: Int) {} }
func ivu1IU5(_ s: SIU5, _ c: CIU5, _ g: ((Int) -> Int)!) { let a = ivf1IU5; let _: (Int) -> Int? = ivf1IU5; _ = [1].map(ivf1IU5 ); let _: Int = s.m(1); let _: SIU5 = .s(); let _: Int = SIU5.s().v; let _: Int = s.v + s[1]; let _: CIU5 = c.m().c.m(); let _: CIU5 = CIU5(1); let _: SIU5 = SIU5(true); let _: SIU5 = .init(true); _ = a(1); let _: Int = g(1); _ = c.c.c?.m()?.c }
func ivu2IU5() -> Int { ivf1IU5(1) + ivf1IU5(2) * 2 }
func ivu3IU5(_ s: SIU5, _ b: Bool) -> Int { let x: Int = b ? ivf1IU5(1) : s.m(2); if let y = ivf1IU5(3) { return x + y }; return ivf1IU5(4) ?? s.m(1) }
extension SIU5 { static func t(_ a: Int) -> Int! { a }; func n() -> Int { m(1) + SIU5.t(2) } }
func ivu4IU5(_ s: SIU5?) { let _: Int? = s?.m(1); let _: Int = s!.m(1); let h = s!.m; _ = h(2); let _: Int = (ivf1IU5 )(3) }

// MARK: pr
protocol ContPR { associatedtype E; associatedtype It: IteratorProtocol where It.Element == E; func it() -> It; var n: Int { get }; subscript(_ i: Int) -> E { get } }
extension ContPR { var isE: Bool { n == 0 }; func all(_ p: (E) throws -> Bool) rethrows -> Bool { var i = it(); while let e = i.next() { if try !p(e) { return false } }; return true }
  func zip<O: ContPR>(_ o: O) -> [(E, O.E)] { var r: [(E, O.E)] = []; for i in 0..<Swift.min(n, o.n) { r.append((self[i], o[i])) }; return r } }
extension ContPR where E: Comparable { func top() -> E? { var m: E? = nil; _ = all { x in if m == nil || x > m! { m = x }; return true }; return m } }
struct ArPR<T>: ContPR { var a: [T]; func it() -> IndexingIterator<[T]> { a.makeIterator() }; var n: Int { a.count }; subscript(_ i: Int) -> T { a[i] }; mutating func add(_ xs: T...) { a += xs } }
extension ArPR: ExpressibleByArrayLiteral { init(arrayLiteral e: T...) { a = e } }
extension ArPR: Sequence { func makeIterator() -> IndexingIterator<[T]> { it() } }
enum ErPR: Error, Equatable { case a(Int), b(why: String), c }
func thrPR(_ n: Int) throws(ErPR) -> Int { switch n { case ..<0: throw .a(n); case 0: throw .b(why: "z"); case 1...9 where n % 2 == 0: return n; default: throw .c } }
func prAPR() -> Int { do { return try thrPR(1) + (try! thrPR(2)) } catch .a(let n) where n < -3 { return n } catch .b { return 1 } catch { return error == .c ? 2 : 3 } }
func prBPR() throws -> [Int] { try [1, 2].map { try thrPR($0) }.filter { $0 > 1 } + (try? thrPR(3)).map { [$0] }! }
func prCPR(_ s: String, _ d: [String: [Int]]) -> String { var r = ""; for (i, c) in s.enumerated() where c != " " { r.append(i % 2 == 0 ? c : "-") }; for (k, v) in d.sorted(by: { $0.key < $1.key }) { r += "\(k)=\(v.reduce(0) { $0 + $1 });" }; return r.isEmpty ? "none" : String(r.reversed()) }
func prDPR(_ p: UnsafeMutableRawPointer, _ n: Int) -> UInt32 { let b = p.assumingMemoryBound(to: UInt8.self); var h: UInt32 = 0x811C9DC5; for i in 0..<n { h = (h ^ UInt32(b[i])) &* 0x01000193 }; return h << 3 | h >> 29 }
func prEPR<T>(_ x: T, _ f: (inout T) -> Void) -> T { var y = x; f(&y); return y }
func prFPR() { let q = prEPR([3, 1]) { $0.sort(); $0.append(4) }; let s = prEPR((1, "a")) { $0.0 += 1; $0.1 += "b" }; _ = (q, s.0, s.1); var a: ArPR = [1, 2]; a.add(3, 4); _ = a.top()! + a.reduce(0, +); _ = a.zip(ArPR(a: ["x"])).first?.1; _ = a.isE ? nil : a.first { $0 > 1 }; let l: ArPR<Double> = [1, 2.5]; _ = l.top().map { $0 * 2 } }
func prGPR(_ a: [Int?], _ o: Int??) -> [Int] { var r = a.compactMap { $0 }; if case .some(.some(let x)) = o { r.append(x) }; if let y = o, let z = y { r.append(z) }; for case let x? in a where x > 1 { r.append(x) }; guard let l = a.last ?? nil else { return r }; return r + [l] }
func prHPR(_ x: UInt8, _ y: Int) -> Int { let a = Int(x) << 2 + y & 0xFF, b = -y.magnitude.distance(to: 3), c = ~x & 1 == 0 ? y : -y; return a + b + c + Int(truncatingIfNeeded: x &+ 200) + (y > 0 && x != 0 || y < -5 ? 1 : 0) }
struct OptPR: OptionSet { let rawValue: Int; static let x = OptPR(rawValue: 1 << 0), y = OptPR(rawValue: 1 << 1); static let all: OptPR = [.x, .y] }
func prIPR(_ o: OptPR) -> Bool { var p = o; p.insert(.x); p.formUnion([.y]); return p.contains([.x, .y]) && !p.isDisjoint(with: .all) && p.subtracting(.x) == .y && o != [] }
func prJPR(_ n: Int) -> Int { func fact(_ k: Int) -> Int { k < 2 ? 1 : k * fact(k - 1) }; var memo: [Int: Int] = [:]; func fib(_ k: Int) -> Int { if let m = memo[k] { return m }; let r = k < 2 ? k : fib(k - 1) + fib(k - 2); memo[k] = r; return r }; defer { memo.removeAll() }; return fact(n) + fib(n) }

// MARK: rv
struct V2RV: Equatable, AdditiveArithmetic { var x = 0.0, y = 0.0; static let zero = V2RV(); static func + (a: V2RV, b: V2RV) -> V2RV { V2RV(x: a.x + b.x, y: a.y + b.y) }; static func - (a: V2RV, b: V2RV) -> V2RV { a }
  static func * (a: V2RV, k: Double) -> V2RV { V2RV(x: a.x * k, y: a.y * k) }; static func * (k: Double, a: V2RV) -> V2RV { a * k }; static func * (a: V2RV, b: V2RV) -> Double { a.x * b.x + a.y * b.y }; static func / (a: V2RV, k: Double) -> V2RV { a * (1 / k) }; static prefix func - (a: V2RV) -> V2RV { zero - a } ; static func += (a: inout V2RV, k: Double) { a.x += k } }
struct FxRV: Comparable, Hashable, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral { var r: Int32; init(integerLiteral v: Int32) { r = v << 16 }; init(floatLiteral v: Double) { r = Int32(v * 65536) }; init(_ v: Int) { r = Int32(v) << 16 }
  static func < (a: FxRV, b: FxRV) -> Bool { a.r < b.r }; static func + (a: FxRV, b: FxRV) -> FxRV { a }; static func - (a: FxRV, b: FxRV) -> FxRV { a }; static func * (a: FxRV, b: FxRV) -> FxRV { a }; static func * (a: FxRV, b: Int) -> FxRV { a }; static func / (a: FxRV, b: Int32) -> FxRV { a }; static func == (a: FxRV, b: FxRV) -> Bool { a.r == b.r } }
func rvARV(_ a: V2RV, _ b: V2RV, _ t: Double) -> V2RV { let u = a + (b - a) * t; let v = 2 * u - b / 2 + -a * 0.5; var w = v; w += a; w += 1.5; w -= b; return w == .zero ? u : [a, b, v].reduce(.zero, +) * (a * b) }
func rvBRV(_ f: FxRV, _ g: FxRV?, _ n: Int) -> FxRV { let a = f * 2 + 1; let b = f * n - 0.5; let c = max(a, b, 3), d = min(f, 1.5); let e = f > 0 && f < 10 || g == 1; let h = g.map { $0 * 2 } ?? 0; return e ? c / 2 + d : h * (f + 1) - FxRV(n) * 3 }
func rvPickRV(_ a: Int) -> Int { a }
func rvPickRV(_ a: Int) -> String { "" }
func rvPickRV(_ a: Double) -> Double { a }
func rvPickRV(_ a: [Int]) -> [Int] { a }
func rvPickRV<T: Hashable>(_ a: Set<T>) -> T? { a.first }
func rvCRV(_ n: Int) { let a: Int = rvPickRV(n); let b: String = rvPickRV(n); let c = rvPickRV(1.5), d: Double = rvPickRV(2); let e = rvPickRV([1, 2]) as [Int]; let f: Int? = rvPickRV([1, 2] as Set); _ = (a, b, c, d, e, f); let i: Int = rvPickRV(n) + 1; let j: String = rvPickRV(n) + "x"; _ = (i, j); let g: [String] = [1, 2].map(rvPickRV ); let h = [1, 2].map { rvPickRV($0) + 0 as Int }; _ = (g, h) }
struct MxRV { var c: [Double]; subscript(_ r: Int, _ k: Int) -> Double { get { c[r * 4 + k] } set { c[r * 4 + k] = newValue } }; subscript(row r: Int) -> ArraySlice<Double> { c[r * 4 ..< r * 4 + 4] }; subscript(_ f: (Double) -> Bool) -> [Double] { c.filter(f) }; subscript<T>(_ k: KeyPath<MxRV, T>) -> T { self[keyPath: k] }; subscript(_ s: String) -> Double? { nil } }
func rvDRV(_ m: inout MxRV) -> Double { m[0, 1] = 2; m[1, 1] += m[0, 0] * 2; let s = m[row: 1].reduce(0, +) + m[{ $0 > 1 }].reduce(0) { $0 + $1 }; let k = m[\.c].count + m[\.c.count]; return s + Double(k) + (m["a"] ?? m[2, 3]) + m[{ x in x < 0 }][0] }
struct TxRV: ExpressibleByStringInterpolation, Equatable { var s: [String] = []; struct StringInterpolation: StringInterpolationProtocol { var s: [String] = []; init(literalCapacity: Int, interpolationCount: Int) {}; mutating func appendLiteral(_ l: String) { s.append(l) }; mutating func appendInterpolation(_ n: Int, hex: Bool = false) { s.append("n") }; mutating func appendInterpolation<T: CustomStringConvertible>(_ t: T) { s.append(t.description) }; mutating func appendInterpolation(raw t: String) { s.append(t) } }
  init(stringLiteral v: String) { s = [v] }; init(stringInterpolation i: StringInterpolation) { s = i.s } }
func rvERV(_ n: Int, _ d: Bool) -> Bool { let a: TxRV = "a\(n)b\(n, hex: true)c\(d)\(raw: "z")", b: TxRV = "q"; return a == "x\(n)" || b == "q" || a != b }
infix operator |>>: AdditionPrecedence
func |>> <A, B>(_ a: A, _ f: (A) -> B) -> B { f(a) }
func |>> <A, B>(_ a: A?, _ f: (A) -> B) -> B? { a.map(f) }
func rvFRV(_ n: Int, _ o: Int?) { let a = n |>> { $0 + 1 } |>> { "\($0)" }; let b = o |>> { $0 * 2 }; let c = n |>> String.init(_:); let d = [1, 2] |>> { $0.count }; _ = (a, b, c, d); _ = o |>> { $0 == nil } }
func rvGRV(_ a: [UInt8], _ i: Int, _ w: UInt32) -> UInt32 { let x = UInt32(a[i]) | UInt32(a[i + 1]) << 8 | UInt32(a[i + 2]) << 16 | UInt32(a[i + 3]) << 24; let y = (x >> 7 | x << 25) ^ (x >> 18 | x << 14) ^ (x >> 3); return y &+ w &* 0x9E3779B1 ^ ~x & 0xFFFF_0000 }

// MARK: pn
func pfPN(_ a: Int) -> Int! { a }
func pgPN(_ a: Int, k: Int) -> Int { a }
func pgPN(_ a: Int) -> Int { a }
struct PSPN { func m(_ a: Int) -> Int! { a }; func z(_ a: Int) -> Int { a }; func z(_ a: Int, k: Int) -> Int { a }; init!(_ a: Int) {}; var v: Int! = 1; mutating func mu() {} }
final class PCPN { func m() -> Self { self }; func n(_ x: Int = 3) -> Int! { x } }
func paPN(_ s: PSPN, _ c: PCPN) { let _: Int = (pfPN )(3); let _: Int = ((pfPN ))(3) + (pfPN )(4); let _: Int = (s.m)(3); let _: Int = (s.v); _ = (pgPN )(1); _ = (s.z)(2); _ = (c.m)(); let _: PSPN = (PSPN)(1); let _: Int = (pfPN(3)); let _: Int = (c.n)(4); _ = (pgPN(_:k:) )(1, 2); _ = (s.z(_:))(1) }
infix operator +++-: AdditionPrecedence
prefix operator -+-
extension PSPN { static func +++- (a: PSPN, b: Int) -> Int! { b }; static prefix func -+- (a: PSPN) -> Int! { 1 } }
func pbPN(_ s: PSPN) { let _: Int = s +++- 1; let _: Int = -+-s; let _: Int = (s +++- 2) + 1; let _: Int? = -+-s }

// MARK: fa
enum FaNFA { case a(Int), b(Int), c(String), d }
func fa1FA(_ x: Int) { switch x { case 1: for _ in 0..<2 { fallthrough }; default: break } }
func fa2FA(_ x: Int) { switch x { case 1: do { fallthrough }; default: break } }
func fa3FA(_ x: FaNFA) { switch x { case .a(let i): fallthrough; case .b(let i): _ = i; default: break } }
func fa4FA(_ x: FaNFA) { switch x { case .a(let i), .b(let i): _ = i; if i > 1 { fallthrough }; case .c(_), .d: break } }
func fa5FA(_ x: Int) { let f = { switch x { case 1: fallthrough; default: print("") } }; f() }
func fa6FA() { l: for _ in 0..<3 { let f = { l: for _ in 0..<2 { break l } }; f(); func g() { l: while true { break l } }; g(); break l } }
func fa7FA(_ x: inout Int, _ y: Int) { x += y; faw(&x); swap(&x, &x) }; func faw(_ x: inout Int) {}
func fa8FA(_ x: Int) -> Int { switch x { case 1: fallthrough; case 2: switch x { case 3: fallthrough; default: return 1 }; default: return 2 } }

// MARK: dr
@discardableResult func drFDR() -> () -> Int { { 1 } }
struct DrSDR { @discardableResult func m() -> (Int) -> Int { { $0 } }; @discardableResult static func s() -> () -> Void { {} }; var c: () -> Int = { 2 } }
final class DrCDR { @discardableResult func m() -> () -> Int { { 1 } }; @discardableResult init() {}; func me() -> Self { self } }
func drADR(_ s: DrSDR, _ c: DrCDR, _ o: DrSDR?) { drFDR(); s.m(); DrSDR.s(); c.m(); o?.m(); (drFDR()); _ = s.c; _ = Int.self; _ = [Int](); _ = (Int, String).self; _ = [Int: Int].self; _ = Array<Int>.init(); _ = (DrSDR).init(); _ = [Int].Element.self }
func drBDR() -> () -> Int { drFDR() }
func drCDR() -> (Int) -> Int { { $0 } }
func drDDR(_ b: Bool) -> () -> Int { if b { { 1 } } else { drFDR() } }
let drE: () -> () -> Int = { drFDR() }, drG: () -> () -> Int = { { 3 } }
func drHDR<T>(_ t: T.Type) -> Int { MemoryLayout<T>.size + MemoryLayout<Int>.size }; func drI() { _ = drHDR(Int.self); _ = type(of: 1); DrCDR() ; _ = Self1.x }; enum Self1 { static let x = 1; static func y() -> Int { Self.x } }

// MARK: wu
final class WsDWU { var on: ((Int) -> Void)?; var k = 3; func m(_ n: Int) {}; var o: WsDWU?; init() {}
 func a() { on = { [weak self] n in guard let self else { return }; k += n; m(k) } }
 func b() { on = { [weak self] n in guard let self else { return }; self.k += n } }
 func c() { on = { [weak self] n in guard let self else { return }; m(n) } }
 func d() { on = { [weak self] n in if let self { m(k) } } }
 func e() { on = { [weak self] n in guard let self = self else { return }; k = 2 } }
 func f() { on = { [self] n in k += n } }
 func g() { }
 func h() { on = { [unowned self] n in k += n; m(k) } }
 func i() { on = { [weak self] n in self?.k += n; self?.m(n); while let self { m(k) } } }
 func j() { [1].forEach { [weak self] n in guard let self else { return }; m(n) } }
 func l(_ x: WsDWU?) { if let self = x { m(self.k) }; [1].forEach { m($0) } }
 func n() { on = { [weak self] n in if n > 1, let self, k > 1 { k = n } else { _ = n } } }
 func p() { on = { [weak self] _ in guard let self else { return }; func z() { m(k) }; z(); if let o { o.m(1) } } }
}

// MARK: wv
final class WvDWV { var on: ((Int) -> Void)?; var k = 3; func m(_ n: Int) {}; var o: WvDWV?; init() {}
 func j() { [1].forEach { [weak self] n in m(n); _ = self } }
 func p() { on = { [weak self] _ in guard let self else { return }; func z() { m(k) }; z() } }
 func q() { on = { [weak self] _ in guard let self else { return }; [1].forEach { self.m($0) } } }
 func r(_ x: WvDWV?) { [1].forEach { n in guard let self = x else { return }; m(n); self.m(n) } }
 func s() { [1].forEach { [weak self] n in guard let self else { return }; m(n); [2].forEach { m($0) } } }
}

// MARK: wx
final class WxDWX { var on: ((Int) -> Void)?; var k = 3; func m(_ n: Int) {}; var o: WxDWX?; init() {}
 func p() { on = { [self] _ in func z() { m(k) }; z(); let q = { m(1) }; q() } }
 func q() { on = { [unowned self] _ in func z() { m(k) }; z(); [1].forEach { m($0) } } }
 func r() { on = { [weak self] _ in guard let self else { return }; func z() { func y() { m(1) }; y() }; z() } }
 func s() { on = { [weak self] _ in guard let self else { return }; let f: () -> Int = { [weak self] in guard let self else { return 1 }; return k }; _ = f() } }
 func t() { on = { [weak self] _ in guard let self else { return }; wxAWX(k); lazy var z = k; _ = z; var w: Int { k }; _ = w } }
}
func wxAWX(_ x: @autoclosure @escaping () -> Int) {}

// MARK: ap
protocol ApDelegateAP: AnyObject { func did(_ s: ApViewAP, _ v: Int); var name: String { get set } }
extension ApDelegateAP { func did(_ s: ApViewAP, _ v: Int) {}; func twice() { name += name } }
class ApViewAP { weak var delegate: ApDelegateAP?; private(set) var subs: [ApViewAP] = []; unowned let root: ApViewAP?; lazy var title: String = { "t" + String(self.subs.count) }(); lazy var big = subs.map { $0.subs.count }; var onTap: (() -> Void)?; var size = (w: 0, h: 0) { didSet { if oldValue.w != size.w { layout() } } }
  static let shared = ApViewAP(); class var kind: String { "view" }; var isHidden = false { willSet { print(newValue) } }
  required init(root: ApViewAP? = nil) { self.root = root }; convenience init(_ s: ApViewAP...) { self.init(); subs = s; s.forEach { add($0) } }
  @discardableResult func add(_ v: ApViewAP) -> Self { subs.append(v); v.onTap = { [weak v, unowned self] in guard let v else { return }; self.delegate?.did(v, self.subs.count) }; return self }
  func layout() { for (i, s) in subs.enumerated() where !s.isHidden { s.size = (w: size.w / max(1, subs.count), h: i) }; delegate?.name.append("x"); delegate?.twice() }
  func find(_ p: (ApViewAP) -> Bool) -> ApViewAP? { if p(self) { return self }; for s in subs { if let f = s.find(p) { return f } }; return nil }
  deinit { onTap = nil } }
final class ApButtonAP: ApViewAP { var label = ""; override class var kind: String { super.kind + ".button" }; override func layout() { super.layout(); size.h += 1 }; required init(root: ApViewAP? = nil) { label = "b"; super.init(root: root) }; override var isHidden: Bool { didSet { label = isHidden ? "" : label } }; static func == (a: ApButtonAP, b: ApButtonAP) -> Bool { a === b } }
final class ApModelAP: ApDelegateAP { var name = "m"; var handlers: [String: [(ApModelAP) -> Void]] = [:]; static var all: [ObjectIdentifier: ApModelAP] = [:]; var state: State = .idle { didSet { handlers["state", default: []].forEach { $0(self) } } }
  enum State: Equatable { case idle, loading(progress: Double), failed(Failure), done([Int]); var isBusy: Bool { if case .loading(let p) = self, p < 1 { return true }; return false }; indirect enum Failure: Equatable { case net(code: Int), nested(Failure) } }
  func on(_ e: String, _ f: @escaping (ApModelAP) -> Void) -> () -> Void { handlers[e, default: []].append(f); let i = handlers[e]!.count - 1; return { [weak self] in self?.handlers[e]?.remove(at: i) } }
  func step() { switch state { case .idle: state = .loading(progress: 0); case .loading(var p) where p < 0.5: p += 0.5; state = .loading(progress: p); case .loading: state = .done([1, 2]); case .failed(.nested(.net(let c))), .failed(.net(code: let c)): state = c > 3 ? .idle : .failed(.net(code: c + 1)); case .failed, .done: break } } }
struct ApQueueAP<T>: Sequence, IteratorProtocol, CustomStringConvertible where T: Comparable { private var h: [T] = []; var count: Int { h.count }; mutating func push(_ x: T) { h.append(x); var i = h.count - 1; while i > 0, h[i] < h[(i - 1) / 2] { h.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 } }
  mutating func next() -> T? { guard let f = h.first else { return nil }; h[0] = h[h.count - 1]; h.removeLast(); return f }; var description: String { "[\(h.map { _ in "x" }.joined(separator: ", "))]" }; subscript(safe i: Int) -> T? { h.indices.contains(i) ? h[i] : nil }; init<S: Sequence>(_ s: S) where S.Element == T { for x in s { push(x) } }; init() {} }
func apRunAP() -> Int { let v = ApViewAP(ApViewAP(), ApButtonAP()), m = ApModelAP(); v.delegate = m; let off = m.on("state") { m in if m.state.isBusy { m.name = "busy" } }; m.step(); off(); v.size = (10, 20); v.subs.first?.onTap?(); let b = v.find { $0 is ApButtonAP } as? ApButtonAP; b?.label += "!"; ApModelAP.all[ObjectIdentifier(m)] = m
  var q = ApQueueAP([3, 1, 2]); q.push(0); var t = 0; while let x = q.next() { t = t * 10 + x }; let s = q[safe: 3] ?? t; let z = zip([1, 2], ["a", "b"]).reduce(into: [:]) { $0[$1.1] = $1.0 }; let g = Dictionary(grouping: [1, 2, 3]) { $0 % 2 == 0 }; return s + (z["a"] ?? 0) + (g[true]?.count ?? 0) + (type(of: v).kind.count) + (b.map { $0.size.h } ?? 0) + v.big.count }
func apTreeAP() { indirect enum E { case n(Int), add(E, E), neg(E) }; func ev(_ e: E) -> Int { switch e { case let .n(x): x; case let .add(a, b): ev(a) + ev(b); case .neg(let e): -ev(e) } }; _ = ev(.add(.n(1), .neg(.n(2)))); let ops: [(String, (Int, Int) -> Int)] = [("+", +), ("-", -), ("max", max), ("&", { $0 & $1 })]; for (n, o) in ops { _ = (n, o(3, 4)) }; let k = ops.first { $0.0 == "max" }?.1(1, 2); _ = k.flatMap { $0 > 1 ? $0 : nil } }
// Which operator, which variable first, and what throws in a capture list.
class DrK { subscript(i: Int) -> Int { get { 1 } set { } }; subscript<T>(t: T) -> T { get { t } set { } } }
func drAppend(_ k: DrK) { k["s"] += "t" }
func drHold(_ h: ((Int) -> Int)?, _ o: Int?, _ i: Int) -> (Int) -> Int { h ?? { [n = (o ?? i)] y in n + y } }
func drR(_ f: () throws -> Int) rethrows -> Int { try f() }
func drA(_ f: @autoclosure () -> (Int) -> Int) -> Int { f()(1) }
func drB(_ f: @autoclosure () throws -> (Int) -> Int) rethrows -> Int { try f()(1) }
func drC(_ o: Int?, _ i: Int) -> Int { drA({ [n = (o ?? i)] y in n + y }) + drB({ [n = (o ?? i)] y in n + y }) + drB({ [n = drR { i }] y in n + y }) }
func drD(_ o: Int?, _ i: Int) -> Int { let g = { [n = (o ?? i)] (y: Int) in n + y }; return g(1) + drB({ y in (o ?? i) + y }) + drB({ [n = i] y in n + y }) }
// An element of a tuple made in place is a value, and `((), ())` is a tuple.
struct DrS { var s = ""; var n = 1 }
func drE(_ s: DrS, _ q: Bool) { var s = s; let t = (s, q).0.s; _ = t; s = DrS(); _ = (s, 1).0; let u = (a: s.s, b: s).b.n; _ = u; s.n = 2; var p = (s, 1); p.0.n = 3; _ = p.0.n; let q = p.0; _ = q }
func drF() { var y = ((), ()); y = ((), ()); _ = y; var z: () = (); z = (); _ = z; var w: ((), Int) = ((), 1); w = ((), 2); _ = w }
// `Self` as an argument of a generic type.
class DrSelf { func a() -> Self { [self][0] }; func b(_ i: Int) -> Self { let q: [Self] = [self]; return q[i] }; func c() -> Self? { let q: [Self] = [self]; return q.first }
  func d() -> Self { func l(_ z: Self) -> [Self] { [z] }; let u = l(self); return u[0] }; func e() -> Self { let q: [Int: Self] = [1: self]; return q[1]! }; func f() -> Self { let q: (Self, Int) = (self, 1); return q.0 } }
// A closure that is directly the value of a `throws(E)` function type has that in its own type.
enum DsF: Error { case x }
func dsA<T>(_ t: T) -> (T) throws(DsF) -> T { return { p in p } }
func dsB() { let z: (DrS) throws(DsF) -> DrS = { p in p }; _ = z; let y: (DrS) throws(DsF) -> DrS = { (p: DrS) -> DrS in p }; _ = y; var w: (DrS) throws(DsF) -> DrS = { $0 }; w = { p in p }; w = { p in DrS() }; _ = w }
func dsC(_ x: (DrS) throws(DsF) -> DrS) { dsC { p in p }; dsC { (p) -> DrS in p }; dsC({ $0 }) }
func dsD() -> (DrS) throws(DsF) -> DrS { { p in p } }
func dsE(_ x: (DrS) throws -> DrS) { dsE { p in p }; let z: (DrS) throws -> DrS = { p in p }; _ = z }
func dsG() -> ((DrS) throws(DsF) -> DrS)? { let k: ((DrS) throws(DsF) -> DrS, Int) = ({ p in p }, 1); _ = k; let a: [(DrS) throws(DsF) -> DrS] = [{ p in p }]; _ = a; return { p in p } }
// Variables whose getter throws, a protocol in a function, and members that share a name.
var dsV: Int { get throws { 1 } }
func dsH() throws -> Int { var l: Int { get throws(DsF) { throw .x } }; return try dsV + l }
func dsI() -> Int { protocol DsS { var a: Int { get } }; struct Q: DsS { var a: Int }; func f<T: DsS>(_ t: T) -> Int { _ = t; return 1 }; return f(Q(a: 1)) }
struct DsCyc { static func pick(_ p: Bool) -> Int { 1 }; static let pick = DsCyc.pick(true); var size: Int { 1 }; func size(of x: Int) -> Int { x + size } }
// A closure with a capture list that is one expression is solved with what is around it.
class DsK<T> { var v: T; var o: T?; init(_ v: T) { self.v = v; o = v } }
func dsM(_ i: Int, _ st: DrS, _ c: DrK?, _ o: Int?) -> Int? { let a: Int? = DsK({ [n = st.n] y in n + y }).o?(1); let b: Int? = DsK({ [i] y in 1 + y }).o?(1); let d: Int? = DsK({ [i] y in y }).o?(1)
  let e: Int? = DsK({ [n = (o ?? i), weak c] y in n + y + (c?[1] ?? 0) }).o?(1); let f = [1, 2].map { [o] x in [3].map { [x, k = x + 1] z in (o ?? x) + z + k } }; return a! + b! + d! + e! + f[0][0] }
func dsN<U>(_ t: U, _ a: (U) -> Int) {}
func dsO(_ s: DrS) { dsN({ p1 in s }, { (p2: @escaping (Int) throws(DsF) -> DrS) -> Int in 1 }) }
// The types of protocols: of `any P` itself, and of the types that conform.
protocol DtQ {}
protocol DtP { associatedtype A where A == any DtP; func m(_: A.Type); func n(_: A) -> A; var p: A.Type { get } }
typealias DtX = DtQ
typealias DtY = any DtQ
struct DtG<T> { typealias A = T; var t: T; func m() -> T.Type { T.self }; func n() -> A.Type { A.self } }
struct DtS: DtQ {}
func dtA(_ e: any DtP, _ g: DtG<any DtQ>) { let a = e.m, b = e.n, c = e.p, d = g.m(), f = g.n(); _ = (a, b, c, d, f); e.m(e.p); e.m((any DtP).self) }
func dtB(_ a: DtX.Type, _ b: DtY.Type, _ c: DtG<any DtQ>.A.Type, _ d: Any.Type, _ e: AnyObject.Type, _ f: (DtQ & AnyObject).Type) { var a = a; a = DtS.self; var b = b; b = (any DtQ).self; b = DtY.self; b = c; var d = d; d = a; d = b; d = e; _ = f; a = f; _ = (a, b, d) }
func dtC() { let a = DtX.Type.self, b = DtY.Type.self, c = (DtQ & AnyObject).self, d = Any.Type.self, e = (any DtQ).Type.self; _ = (a, b, c, d, e) }
func dtD<T: DtP>(_ t: T.A.Type, _ e: T) { var t = t; t = e.p; t = (any DtP).self; e.m(t) }
// A type parameter that is known to be a type, as written in a body.
struct DuG<K: Hashable> { var k: K; var s: Set<K>; init(k: K) { self.k = k; s = [k] } }
extension DuG where K == Int {
  func a() -> Set<Int> { let x: Set<K> = [1]; return x }
  func b() -> Int { let y: K = 1; return y }
  func c() -> [K] { let y: [K] = [1, k]; return y }
  func d() -> K? { let y: K? = 1; return y }
  func e() -> (K, K) { return (1, k + 1) }
  func f(_ x: K) -> Int { x + k }
  func g() -> Set<K> { s.union([1, 2]) }
  func h() -> [K: K] { [1: 2] }
  func i() -> Int { let f = { (x: K) -> K in x + 1 }; return f(k) + f(3) }
  func j() -> K { K(5) + K.max }
  func l() -> [K] { [K](repeating: 0, count: 2) + Array<K>() + (1...3).map { $0 } }
  init() { self.init(k: 1); s = [2]; k = 7 }
  func m() -> Bool { (k as Any) is K }
}
func duN<T: Collection>(_ t: T) -> Int where T.Element == Int { let y: T.Element = 1; let z: [T.Element] = [1, y]; var s: Set<T.Element> = [2]; s.insert(y); return z[0] + (t.first ?? 0) + s.count }
extension Dictionary where Key == String, Value == Int { func duO() -> [Key: Value] { var d: [Key: Value] = ["a": 1]; d["b"] = 2; let e: Set<Key> = ["x"]; let f: [(Key, Value)] = [("a", 1)]; _ = (e, f); return d } }
extension Set where Element == Int { func duP() -> Set<Element> { let x: Set<Element> = [1]; let y: Set = [2]; return x.union(y).union(self) } }
protocol DvP { associatedtype A; associatedtype B: DvP; func a() -> A; func b() -> B }
struct DvI: DvP { func a() -> Int { 1 }; func b() -> DvI { self } }
func dvF1<T: DvP, U>(_ t: T, _ u: U) where T.A == U { let x: T.A = u; let y: U = t.a(); let z: [T.A] = [x, y]; _ = z; let w: (T.A, U) = (y, x); _ = w }
func dvF2<T: DvP>(_ t: T) where T.B == DvI { let x: T.B = t.b(); _ = x.a() + 1; let y: T.B.A = 3; let z: T.B.B.A = y; _ = z; _ = T.B(); _ = T.B.self; let g = { (q: T.B.A) -> T.B in DvI() }; _ = g(2) }
func dvF3<T: DvP, U: DvP>(_ t: T, _ u: U) where T.A == U.B, U.B: DvP { let x: T.A = u.b(); let y: U.B = t.a(); let z: T.A.A = x.a(); let w: U.B.A = z; _ = (y, w) }
func dvF4<T, U>(_ t: T, _ u: U) where T == U { let x: T = u; let y: U = t; let z: [T] = [x, y]; let w: [U] = z; _ = w }
extension DvP where A == Int, B == Self { func g() -> A { let x: A = 1; let y: B = self; let z: Self = b(); let w: B.A = y.a() + z.a(); return x + w }; typealias Al = [A]; func h() -> Al { let x: Al = [1]; let y: Self.Al = x; let z: B.Al = y; return z } }
struct DvW<T> { typealias L = [T]; typealias M<X> = (T, X); struct N { var t: T }; enum E { case a(T) }; static func s(_ t: T) -> T { t } }
extension DvW where T == String { func g() -> L { let x: L = ["a"]; let y: M<Int> = ("b", 1); let z: N = N(t: "c"); let e: E = .a("d"); let e2 = E.a("x"); let v: DvW = DvW(); let w: Self = v; _ = (e, e2, w); return x + [y.0, z.t, Self.s("e"), DvW.s("f"), DvW<T>.s("g")] } }
class DvQ<T> { var t: T; required init(_ t: T) { self.t = t } }
extension DvQ where T == Int { func g() -> Self { let x: Self = self; let y: DvQ = x; let z: DvQ<T> = y; _ = z; return x }; func h() -> Int { let x: DvQ<T> = Self(3); let y: T = x.t; let c: (T) -> T = { $0 + 1 }; return c(y) } }
class DvR: DvQ<Int> { func k() -> Int { let x: DvQ<Int> = self; return x.h() + g().t } }
func dvF5<T>(_ x: T, _ y: Any) where T == Int { let a = y as? T; let b = y is [T]; switch y { case let z as T: _ = z + 1; case is T.Type: break; default: break }; for i: T in [1, 2] { _ = i + 1 }; _ = (a ?? 1, b); let (p, q): (T, T?) = (1, nil); _ = (p, q); lazy var l: T = 3; _ = l; var c: T { 4 }; _ = c; func lf(_ t: T) -> T { let u: T = t + 1; return u }; _ = lf(2) }
func dvF6<S: Sequence>(_ s: S) -> [S.Element] where S.Element == (Int, String) { var out: [S.Element] = []; for x: S.Element in s { out.append((x.0 + 1, x.1)) }; let c: S.Element = (1, "a"); out.append(c); return out }
func dvF7<E: Error, T>(_ f: () throws(E) -> T) -> T? where E == Never { let r: Result<T, E> = .success(f()); switch r { case .success(let t): return t } }
// `weak` makes an optional of what it is given.
class DwB { init() {} }
func dwK() -> DwB { DwB() }
func dwO() -> DwB? { DwB() }
struct DwT { weak var a = dwK(); weak var b = dwO(); weak var c: DwB? = dwK() }
class DwU { weak var a = dwK(); static weak var s = dwK() }
func dwL() { weak var a = dwK(); weak var b = dwO(); let k = DwB(); weak var c = k; _ = (a, b, c); a = nil; unowned let u = k; _ = u; weak var z = k as DwB?; _ = z; if let c { _ = c } }
