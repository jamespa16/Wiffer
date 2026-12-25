struct W<T: Hashable> { var t: T; struct In<U: Comparable> { var u: U, t: T }; enum K { case k(T) } }
func a1<T, U>(_ x: inout W<T>.In<U>) -> Bool { x.u < x.u && x.t == x.t }
func a2<T>(_ x: inout [W<T>]) -> Int { x.map(\.t.hashValue).count }
func a3<T>(_ x: inout W<T>?) { x?.t = x!.t }
func a4<T>(_ x: (inout W<T>, T) -> Void, _ y: W<T>) { var y = y; let t = y.t; x(&y, t) }
func a5<T>(_ x: (W<T>, Int)...) -> [T: Int] { x.reduce(into: [:]) { $0[$1.0.t] = $1.1 } }
func a6<T>(_ x: W<T>.Type) -> Int { T.self == Int.self ? 1 : 0 }
func a7<T>(_ x: inout Dictionary<T, Int>.Index) { }
func a8<T>(_ x: @escaping (W<T>) -> T) -> (W<T>) -> Int { { x($0).hashValue } }
func a9<T>(_ x: @autoclosure () -> W<T>) -> T { x().t }
struct Q<T> { init<U>(_ x: inout W<U>, _ f: (U) -> T) where T == [U] { t = f(x.t) }; var t: T; subscript<U>(_ w: W<U>) -> U { w.t }; mutating func g<U>(_ x: borrowing W<U>) -> Int where T == U { x.t.hashValue } }
class B1<T> { required init(_ t: T) { self.t = t }; var t: T; func f<U>(_ x: inout W<U>) -> U { x.t }; class func g() -> Self? { nil } }
class B2<U: Hashable>: B1<[U]> { required init(_ t: [U]) { u = Set(t); super.init(t) }; var u: Set<U>; override var t: [U] { didSet { u = Set(t) } } }
final class B3: B2<Int> { convenience init() { self.init([1]) }; override class func g() -> Self? { nil } }
func b1() -> Int { let b: B1<[Int]> = B3(); b.t = [1, 1, 2]; var w = W(t: "x"); return (b as! B2<Int>).u.count + b.f(&w).count }
protocol P1<A> { associatedtype A: P2 where A.B == Self; var a: A { get } }; protocol P2 { associatedtype B; func b() -> [B] }
struct X1: P1 { var a: X2 { X2() } }; struct X2: P2 { func b() -> [X1] { [X1()] } }
func b2<T: P1>(_ t: T) -> T.A.B { t.a.b()[0].a.b()[0] }
protocol P3: AnyObject, CustomStringConvertible { static func == (a: Self, b: Self) -> Bool; init?(_ s: String); var opt: Int? { get }; func same() -> Self; subscript(k: String) -> Int { get } }
extension P3 { var opt: Int? { nil }; func same() -> Self { self }; subscript(k: String) -> Int { opt ?? k.count } }
final class X3: P3 { init?(_ s: String) { if s.isEmpty { return nil } }; var description: String { "X3" }; static func == (a: X3, b: X3) -> Bool { a === b } }
func b3() -> String { guard let x = X3("a") else { return "" }; return "\(x)\(x.same() == x)\(x["ab"])" }
struct N1: ~Copyable { let fd: Int32; init(_ f: Int32) { fd = f }; deinit { _ = fd }; consuming func close() -> Int32 { fd }; borrowing func peek() -> Int32 { fd } }
enum N2: ~Copyable { case none, some(N1); mutating func take() -> N1? { let me = consume self; self = .none; switch consume me { case .none: return nil; case .some(let n): return n } } }
struct N3<T: ~Copyable>: ~Copyable { var t: T; consuming func out() -> T { t } }; extension N3: Copyable where T: Copyable { }
func b4() -> Int32 { var n = N2.some(N1(3)); let a = n.take()?.close() ?? 0; let b = N3(t: N1(4)).out(); return a + b.peek() }
func b5(_ x: consuming N1) -> N1 { x }; func b6(_ x: borrowing N1, _ y: inout N1) { y = N1(x.fd) }
func b7<T: ~Copyable>(_ x: borrowing T, _ f: (borrowing T) -> Int32) -> Int32 { f(x) }; func b8() -> Int32 { let n = b5(N1(2)); return b7(n) { $0.peek() } }
struct Z<let N: Int> { var a = InlineArray<N, Int>(repeating: 0); static var n: Int { N }; subscript(i: Int) -> Int { get { a[i] } set { a[i] = newValue } }; func plus<let M: Int>(_ o: Z<M>) -> Int { N + M } }
func c1<let N: Int>(_ z: inout Z<N>) -> Int { for i in 0..<N { z[i] += i }; return z.plus(Z<2>()) + Z<4>.n }
struct Acc { private var s = [1, 2]; var first: Int { _read { yield s[0] } _modify { yield &s[0] } }; var last: Int { get { s.last! } nonmutating set { _ = newValue } }; static var shared: Acc { get { Acc() } set { } }; var ro: Int { get throws { if s.isEmpty { throw Bad.no }; return 1 } } }
enum Bad: String, Error, CaseIterable { case no = "n", yes; init?(code: Int) { self.init(rawValue: code == 0 ? "n" : "yes") }; static subscript(_ i: Int) -> Bad { allCases[i] } }
func c2() -> Int { var a = Acc(); a.first += 2; a.last = 4; Acc.shared.first = 1; return a.first + ((try? a.ro) ?? 0) + Bad[1].rawValue.count + (Bad(code: 0) == .no ? 1 : 0) }
@inlinable @inline(__always) public func c3<T>(_ x: T, _ y: @autoclosure () -> T) -> T { _fastPath(true) ? x : y() }
@discardableResult func c4(_ x: Int = 1, y: Int = c5(), _ z: Int? = nil, by f: (Int) -> Int = { $0 }) -> Int { f(x + y + (z ?? 0)) }; func c5() -> Int { 2 }
func c6() -> Int { c4(); c4(2); c4(y: 1, 2); return c4(1, y: 2, 3) { $0 * 2 } }
@available(*, deprecated, message: "x") func c7() { }; @_silgen_name("c8x") func c8(_ x: Int32) -> Int32; @_cdecl("c9x") public func c9(_ p: UnsafeMutableRawPointer?) -> Int32 { p == nil ? 0 : 1 }
typealias F1<T> = (T) -> T; typealias D1<V> = [String: V]; func d1(_ f: F1<Int>, _ d: D1<F1<Int>>) -> Int { (d["x"] ?? { $0 + 1 })(f(1)) }
extension Dictionary where Key == String, Value == Int { var total: Int { values.reduce(0, +) } }; func d2() -> Int { (["a": 1, "b": 2] as D1<Int>).total }
func d3(_ x: some Equatable & Sendable, _ y: (some Sequence<some Numeric>)?) -> Bool { x == x && y != nil }; func d4() -> Bool { d3(1, [2.0]) }
let g1 = 5, (g2, g3) = (g1 + 1, "s"), g4: [Int] = { var a: [Int] = []; for i in 0..<g1 { a.append(i) }; return a }(); var g6 = 0; var g5 = g4.count { didSet { g6 += 1 } }
func d5() -> Int { g5 = 2; return g2 + g3.count + g5 + g6 }
