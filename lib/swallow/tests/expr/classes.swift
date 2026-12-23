// `Self` in classes: what a member gives is of the class that declares it, until it is
// converted. And what else came up in the standard library's bodies.
class Base {
    var n = 0
    required init() {}
    init(_ x: Int) { n = x }
    convenience init(c: Int) { self.init(c) }
    convenience init(d: Int) throws { try self.init(c: d) }
    convenience init(e: Int) throws { unsafe try self.init(d: e) }
    func me() -> Self { self }
    func opt() -> Self? { nil }
    func two() -> Self { me().me() }
    func three() -> Self { let x = self; return x.me() }
    class func make() -> Self { .init() }
    class func make2() -> Self { self.init() }
    static func make3(_ n: Int) -> Self { Self() }
    func add(_ x: Int) -> Self { n += x; return self }
    subscript(_ x: Int) -> Self { self }
    var same: Self { self }
    func thrower() throws -> Self { self }
}
class Generic<T>: Base {
    func more() -> Self { me().add(1) }
    func less() -> Generic<T> { me() }
    func above() -> Self { super.me() }
    convenience init(z: Int) { self.init() }
    func maybe() -> Generic<T>? { opt() }
    override func add(_ x: Int) -> Self { super.add(x) }
}
final class Last { func me() -> Self { self }; convenience init(a: Int) { self.init() }; init() {}; class func make() -> Self { Self() } }

func selves<T>(_ t: Generic<T>.Type, _ x: Generic<T>, _ l: Last, _ b: Base) throws {
    _ = x[1]; _ = x.same; _ = x.opt(); _ = x.add(1).add(2); _ = x.opt()?.me(); _ = try x.thrower(); _ = try? x.thrower().me()
    x.same.n = 1; x[2].n = 3
    _ = l.me(); _ = Last.make(); _ = b.me().me()
    _ = t.make(); _ = Generic<T>.make3(1); _ = t.make3(2)
    let f = t.make3, g = x.me
    _ = f(1); _ = g()
}
func selfOptional(_ x: Generic<Int>?) { _ = x?.me(); _ = x!.me() }
func selfImplicit() -> Generic<Int> { .make() }

@unsafe var unsafeGlobal = 1
struct Unsafe { @unsafe var k: Bool = true; var p: Int = 0; init() {}; init(_ x: Int) { unsafe self.init(); p = x } }
func unsafes(_ w: Unsafe) -> Bool {
    var v = w
    v.p = 1
    switch unsafe v.k { case true: break; case false: break }
    let x = unsafe v.k, y: Bool = unsafe v.k, z: Bool? = unsafe v.k
    if unsafe v.k { print(unsafe v.k) }
    return unsafe v.k == true && x && y && z != nil
}

func smallest<T: Comparable>(_ a: [T]) -> T? { a.min(by: <) }
func smallest<T: Collection>(of a: T) -> T.Element? where T.Element: Comparable { a.min(by: <) }
func smallest(in a: [Int]) -> Int? { a.min(by: <) }
func place(_ f: StaticString = #file, _ l: UInt = #line) -> UInt { l }
func placed() -> UInt { place() + place(#file, #line) }
func noMetatype(_ t: Any.Type?) -> Bool { t == nil || t != nil }
func noValue<T: Equatable>(_ x: T?) -> Bool { x == nil || x != nil }

struct Labelled { func with<R>(_ f: (Int) -> R) -> R { f(1) }; func pair(_ x: Int) -> (lo: Int, hi: Int) { (x, x) } }
func unlabelled(_ m: Labelled) -> Int { let (a, b) = m.with { m.pair($0) }; return a + b }
func pointers<A>(_ p: UnsafeMutablePointer<A>, _ q: UnsafePointer<A>, _ i: Int) -> (Int, UnsafeRawPointer?) { _ = UnsafeRawPointer(q); _ = OpaquePointer(q); return (i, UnsafeRawPointer(p)) }
extension MutableCollection where Self: BidirectionalCollection { mutating func test(_ i: Index, _ f: (Element) -> Bool) -> Bool { if f(self[i]) { return true }; return false } }
extension RangeReplaceableCollection where Self: BidirectionalCollection, SubSequence == Self { mutating func shorten() { self = self[startIndex..<index(before: endIndex)] } }

func text(_ x: StaticString) -> Int { 2 }
@available(*, unavailable) func text(_ x: String) -> Int { 1 }
@_unavailableInEmbedded func number(_ x: Any) -> Bool { x is Error }
@_unavailableInEmbedded func number2(_ x: Any) -> Bool { number(x) }
func texts() -> Int { text("x") }
