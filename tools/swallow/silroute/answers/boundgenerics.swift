// Functions that are generic over classes and stay so: called with what is in an existential,
// whose type nobody knows when they are compiled. They are told the type and how it conforms.
protocol Named: AnyObject { var name: Int { get } }
protocol Node: Named {
    var next: (any Node)? { get }
    func moved(_ by: Int) -> any Node
    static var kind: Int { get }
}
protocol Weighted: AnyObject { var weight: Int { get set } }
protocol Heavy: Node, Weighted { func lift(_ n: Int) throws(Slip) -> Int }
struct Slip: Error { var at: Int }

struct Pair<T: Node> { var a: T, b: T?, n: Int32 }

extension Named {
    @inline(never) func twice() -> Int { name * 2 }
    @inline(never) func isSame(_ o: any Named) -> Bool { self === o }
}
extension Node {
    @inline(never) var length: Int {
        var n = 1, at = next
        while let x = at { n += 1; at = x.next }
        return n
    }
    @inline(never) func sum() -> Int { twice() + (next?.sum() ?? 0) + Self.kind }
    @inline(never) func among(_ all: [any Node]) -> Int {
        // The closure gets `self` and is told what it is.
        for (k, x) in all.enumerated() where matches({ $0.isSame(self) && self.name == $0.name }, x) { return k }
        return -1
    }
    @inline(never) func matches(_ f: (any Node) -> Bool, _ x: any Node) -> Bool { f(x) }
    @inline(never) func later() -> () -> Int { { self.twice() + self.length } }
    @inline(never) func boxed() -> any Node { self }
    @inline(never) func pair() -> Int { count(Pair(a: self, b: name > 3 ? self : nil, n: 7)) }
    @inline(never) func isLeaf() -> Bool { self is Leaf }
    @inline(never) func asBranch() -> Branch? { self as? Branch }
}
extension Weighted {
    @inline(never) func grow(_ n: Int) { weight += n; add(&weight) }
}
extension Heavy {
    @inline(never) func work(_ n: Int) -> Int {
        do throws(Slip) { return try lift(n) + twice() } catch { return -error.at }
    }
    @inline(never) func workOrFail(_ n: Int) throws(Slip) -> Int { grow(1); return try lift(n) + sum() + weight }
}
@inline(never) func add(_ x: inout Int) { x += 100 }
@inline(never) func count<T: Node>(_ p: Pair<T>) -> Int { p.a.twice() + (p.b?.sum() ?? 1000) + Int(p.n) }
// More words than there are registers.
@inline(never) func many<A: Heavy, B: Node>(_ a: A, _ b: B, _ x: Int, _ y: Int, _ z: Int, _ w: Int) -> Int {
    (a.sum() * x + b.sum() * y + a.weight * z + b.twice() * w) * 10 + A.kind + B.kind
}
@inline(never) func both(_ a: any Heavy, _ b: any Node) -> Int { many(a, b, 1, 2, 3, 4) }

// Two tables for one type.
@inline(never) func two<T: Weighted & Node>(_ t: T, _ n: Int) -> Int { t.grow(n); return t.weight * 10 + t.sum() }
@inline(never) func pass(_ t: any Weighted & Node) -> Int { two(t, 1) + two(t, 2) }
// The table of a member's type.
protocol Holder: AnyObject { associatedtype Item; var item: Item { get } }
protocol NodeHolder: Holder where Item: Node { }
final class Held<T: Node>: NodeHolder { let item: T; init(_ t: T) { item = t } }
@inline(never) func inside<H: Holder>(_ h: H, _ n: Int) -> Int where H.Item: Node { h.item.sum() * n + h.item.length }
@inline(never) func holders(_ all: [any NodeHolder]) -> Int { all.reduce(0) { $0 * 100 + inside($1, 3) } }

class Leaf: Node {
    let name: Int
    init(_ n: Int) { name = n }
    var next: (any Node)? { nil }
    func moved(_ by: Int) -> any Node { Leaf(name + by) }
    class var kind: Int { 1 }
}
// Its witnesses are those of the class above.
final class Bud: Leaf {
    override func moved(_ by: Int) -> any Node { Bud(name - by) }
    override class var kind: Int { 5 }
}
final class Branch: Heavy {
    let name: Int, next: (any Node)?
    var weight = 10
    init(_ n: Int, _ next: (any Node)?) { name = n; self.next = next }
    func moved(_ by: Int) -> any Node { Branch(name + by, next?.moved(by)) }
    static var kind: Int { 20 }
    func lift(_ n: Int) throws(Slip) -> Int { if n > weight { throw Slip(at: n) }; return weight - n }
}

@inline(never) func make(_ n: Int) -> any Node {
    switch n { case 0: return Leaf(4); case 1: return Bud(9); case 2: return Branch(2, Leaf(3)); default: return Branch(n, make(n - 1)) }
}
@inline(never) func heavy(_ n: Int) -> any Heavy { Branch(n, make(n - 1)) }

for k in 0 ..< 5 {
    let x = make(k), all = [make(0), x, make(2)]
    print("\(k): \(x.twice()) \(x.length) \(x.sum()) \(x.among(all)) \(x.among([])) \(x.later()()) \(x.pair()) \(x.isLeaf()) \(x.asBranch()?.weight ?? -1)")
    print("   \(x.moved(2).sum()) \(x.boxed().isSame(x)) \(x.boxed().isSame(make(k))) \(type(of: x).kind)")
}
let h = heavy(3)
h.grow(5)
print("\(pass(Branch(6, make(1)))) \(holders([Held(Branch(1, nil)), Held(Branch(2, make(0))), Held(Leaf(5))]))")
print("\(h.weight) \(h.work(7)) \(h.work(1000)) \(both(h, make(1))) \(both(h, h))")
do { print("\(try h.workOrFail(3))"); print("\(try h.workOrFail(3000))") } catch { print("slipped at \(error.at)") }

// A requirement that is generic itself: its witness is told about T, but not about Self.
protocol Scale: AnyObject {
    func put<T: Node, U: Weighted>(_ t: T, _ n: Int, _ u: U) -> Int
    static func best<T: Heavy>(_ t: T) -> Int
    var scale: Int { get set }
}
extension Scale {
    @inline(never) func putAll(_ all: [any Node], _ w: any Weighted) -> Int { all.reduce(0) { $0 + put($1, scale, w) } + Self.best(heavy(4)) }
}
final class Plain: Scale {
    var scale = 2
    func put<T: Node, U: Weighted>(_ t: T, _ n: Int, _ u: U) -> Int { t.sum() * n + u.weight }
    static func best<T: Heavy>(_ t: T) -> Int { t.weight + T.kind }
}
// (A class with subclasses: ../../compile/cases/boundrequirements.swift.)
final class Loud: Scale {
    var scale = 3
    func put<T: Node, U: Weighted>(_ t: T, _ n: Int, _ u: U) -> Int { u.grow(1); return t.length * n + u.weight }
    static func best<T: Heavy>(_ t: T) -> Int { t.twice() }
}
@inline(never) func scale(_ n: Int) -> any Scale { n == 0 ? Plain() : Loud() }
for k in 0 ..< 2 {
    let s = scale(k), w = Branch(1, nil)
    s.scale += k
    print("\(s.putAll([make(0), make(1), make(3)], w)) \(s.put(make(2), 4, heavy(5))) \(w.weight) \(s.scale) \(type(of: s).best(heavy(2)))")
}
