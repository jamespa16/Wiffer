// What a closure gives, integers as generic arguments, defaults, and other things that
// no program in the tree had when they were wrong.
func upd(_ a: Int, b: Bool = true, _ f: (UInt64) -> UInt64?) -> UInt64 { f(1) ?? 0 }
func optionals(_ v: UInt64, _ b: Bool) {
    _ = upd(1) { _ in v }
    let x = upd(1) { x in x }
    _ = upd(1, { _ in v })
    _ = (upd(1, b: b) { _ in return v }, x)
}

func run(_ f: () -> Void) { f() }
func give<R>(_ f: () -> R) -> R { f() }
@discardableResult func dis(_ a: Int) -> String { "" }
func dis2(_ a: Int) -> Int { a }
func ifs(_ b: Bool, _ x: Int) {
    run { if b { dis(1) } else { dis(2) } }
    run { if b { print("a") } else { print("b") } }
    run { if b { dis(1) } else { print("b") } }
    run { switch x { case 1: dis(1); default: dis(3) } }
    let a = give { if b { dis2(1) } else { dis2(2) } }
    let c = give { if b { 1 } else { 2.5 } }
    let d: () -> Void = { if b { dis(1) } else { dis(2) } }
    let e: () -> Int? = { if b { 1 } else { nil } }
    let f = give { switch x { case 1: "a"; case 2: "b"; default: "c" } }
    _ = (a, c, d, e, f)
}

struct Observed {
    var a = 0 { didSet { if a != oldValue { print(a) } } }
    var b = 0 { didSet { print(b) } }
    var c = 0 { didSet(old) { print(c) } }
    var d = 0 { willSet { print(newValue) } }
    var e = 0 { didSet { let oldValue = 3; print(oldValue) } }
}
struct Nils { var a: (Int?, Int?); var b: Int?; var c: Int!; init() { a = (nil, 1) } }
func nils() { var a: Int?; var b: (Int?, String?); b = (nil, nil); a = 1; _ = (a, b) }
func later(_ b: Bool) -> Int { let t: (Int, Int); if b { t = (1, 2) } else { t = (3, 4) }; return t.0 + t.1 }
func localDefaults(_ n: Int) -> Int {
    func f(_ a: Int = n, _ g: () -> Int = { n + 1 }) -> Int { a + g() }
    return f() + f(1) + f(1) { 2 }
}
func lines(_ a: Int, _ b: String) -> String {
    """
    one \(a)
    two \(b) three
    four
    """
}

func log(_ m: @autoclosure () -> String = String()) -> String { m() }
func noValue<T>(_ m: Int) -> T { fatalError("x") }
func noType() -> Any.Type { fatalError("x") }
struct Counted<let count: Int, E> {
    var e: E
    static var n: Int { count }
    var isEmpty: Bool { count == 0 }
    var range: Range<Int> { 0..<count }
    func own() -> Int { let f = { () -> Int in if Self.count > 1 { return 1 }; return Self.count }; return f() + Counted<3, Int>.count }
}
func countOf<let n: Int, T>(_ x: Counted<n, T>) -> Int { type(of: x).count + Counted<n, T>.count }
let hex: InlineArray<4, UInt8> = [1, 2, 3, 4]
let counted: InlineArray<_, UInt8> = [1, 2, 3]
func inline() -> UInt8 { let a: InlineArray<_, UInt8> = [5, 6]; return a[0] + hex[1] }

struct Box<T> {
    struct Inner { var v: T; init(_ v: T) { self.v = v } }
    struct Other<U> { var t: T; var u: U; init(_ t: T, _ u: U) { self.t = t; self.u = u } }
}
enum Space { struct In<T> { var t: T; init(_ t: T) { self.t = t } } }
func inner(_ x: Int) -> Int { Box.Inner(x).v + Space.In(x).t + Box.Other(x, "a").t }
extension Slice where Base == UnsafeMutableRawBufferPointer { func whole() -> UnsafeMutableRawBufferPointer { Base(rebasing: self) } }
func tupleType(_ p: UnsafeMutableRawPointer) -> UnsafeMutablePointer<(Int, UInt8)> { p.assumingMemoryBound(to: (Int, UInt8).self) }
func ranges<R: RangeExpression>(_ r: R) -> Range<Int> where R.Bound == Int { r.relative(to: Range(uncheckedBounds: (0, 10))) }

class First<E> { init(a: E, b: E) {}; func name() -> Int { 1 } }
class Second<E>: First<E> { override func name() -> Int { 2 } }
class Third<E>: Second<E> { override func name() -> Int { super.name() + 1 } }
final class Fourth<S: Collection>: Third<S.Index> { init(_ s: S) { super.init(a: s.startIndex, b: s.endIndex) } }
func metatype<T>(_ x: T) -> ObjectIdentifier { ObjectIdentifier(Third<T>.Type.self) }

struct Pairs<K: Hashable, V> {
    init?<C: Collection>(mapping: C, dup: Bool, transform: (C.Element) -> (key: K, value: V)?) { return nil }
}
func pairs<A, B, X, Y>(_ s: Dictionary<A, B>) -> Pairs<X, Y> { Pairs(mapping: s, dup: (X.self == String.self)) { k, v in (k as! X, v as! Y) }! }
typealias Getter<A, B> = (A, Int) -> B
func load<T>(as t: T.Type) -> T { fatalError() }
func getter<A, B>() -> Getter<A, B> { return load(as: Getter.self) }

struct Named { func flush(_ a: Int) -> Int { a }; func all() -> Int { flush(1) } }
func flush(_ a: Int) -> Int { a + 1 }
protocol HasOne: Collection {}
extension HasOne where Self: BidirectionalCollection { func end() -> Element? { last } }

// Array literals of inline arrays, and strings made in closures whose parameters aren't known yet.
func inlineArrays(_ x: InlineArray<2, Double>) -> Int {
    func take(_ x: InlineArray<2, Double>) {}
    take([1, 2.5])
    let u: [2 of [2 of Int]] = [[1, 2], [3, 4]]
    var v: InlineArray = [1, 2, 3]
    v[0] = u[1][0]
    return v[0]
}
func bytes() -> InlineArray<3, UInt8> { [1, 2, 3] }
func applied<T, U>(_ x: T, _ f: (T) throws -> U) rethrows -> U { try f(x) }
func interpolated() -> [String] { [applied(3) { "\($0)" }, applied("a") { x in "a\(x)b" }, applied(2) { "\($0 + 1)\(applied($0) { "\($0)" })" }] }
func interpolatedAlone() { let s = applied(3) { "\($0)" }; _ = s; _ = applied(1.5) { "\($0)" } }
