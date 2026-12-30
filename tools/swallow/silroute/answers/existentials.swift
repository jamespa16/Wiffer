// Existentials, witness tables, casts, errors in boxes, weak and unowned references, and
// noncopyable values with a deinit. Values have a class in them where that can go wrong:
// at the end every object must be gone.

@inline(never) func say(_ s: StaticString, _ v: Int) { puts(s); puts(" "); printHex(UInt64(bitPattern: Int64(v))); newline() }

final class Part { let n: Int; init(_ n: Int) { self.n = n; parts += 1 }; deinit { parts -= 1 } }
var parts = 0

protocol Named { var name: Int { get } }
protocol Shape: Named { func area() -> Int; mutating func grow(_ by: Int); func twice() -> Int }
extension Shape { func twice() -> Int { area() * 2 } }
struct Dot: Shape { var name: Int { 1 }; func area() -> Int { 0 }; mutating func grow(_ by: Int) {} }
struct Square: Shape { var side: Int32; var name: Int { 2 }; func area() -> Int { Int(side * side) }; mutating func grow(_ by: Int) { side += Int32(by) } }
struct Held: Shape { var a: Part; var b: Int; var name: Int { 3 }; func area() -> Int { a.n * b }; mutating func grow(_ by: Int) { b += by; a = Part(a.n + 1) } }
struct Large: Shape { var a: Part, b: (Int, Int, Int), c: Part; var name: Int { 4 }; func area() -> Int { a.n + b.0 + b.2 + c.n }; mutating func grow(_ by: Int) { b.2 += by } }
struct Mixed: Shape { var c: UInt8; var v: Int64; var w: UInt16; var name: Int { 5 }; func area() -> Int { Int(c) + Int(v) + Int(w) }; mutating func grow(_ by: Int) { w &+= UInt16(by) } }
enum Choice: Shape { case none, one(Part), two(Int, Int); var name: Int { 6 }
    func area() -> Int { switch self { case .none: return -1; case .one(let p): return p.n; case .two(let a, let b): return a * b } }
    mutating func grow(_ by: Int) { self = .two(area(), by) }
}
class Body: Shape { var p: Part; init(_ n: Int) { p = Part(n) }; var name: Int { 7 }; func twice() -> Int { area() * 3 }; func area() -> Int { p.n }; func grow(_ by: Int) { p = Part(p.n + by) } }
final class Skin: Body { override var name: Int { 8 }; override func area() -> Int { super.area() * 10 } }

@inline(never) func make(_ k: Int) -> any Shape {
    switch k {
    case 0: return Dot()
    case 1: return Square(side: 3)
    case 2: return Held(a: Part(4), b: 5)
    case 3: return Large(a: Part(6), b: (7, 8, 9), c: Part(10))
    case 4: return Mixed(c: 11, v: -12, w: 13)
    case 5: return Choice.one(Part(13))
    case 6: return Body(14)
    default: return Skin(15)
    }
}
@inline(never) func look(_ s: any Shape) { say("shape", s.name * 0x10000 + s.area()); say("twice", s.twice()) }
@inline(never) func change(_ s: inout any Shape, _ by: Int) { s.grow(by) }
@inline(never) func replace(_ s: inout any Shape, _ t: any Shape) { s = t }
@inline(never) func narrow(_ s: any Shape) -> any Named { s }
@inline(never) func erase(_ s: any Shape) -> Any { s }

func shapes() {
    for k in 0 ..< 8 {
        var s = make(k)
        let before = s
        change(&s, 2)
        look(before); look(s)
        say("named", narrow(s).name)
        replace(&s, s)
        replace(&s, before)
        look(s)
    }
    var all: [any Shape] = []
    for k in 0 ..< 8 { all.append(make(k)) }
    var others = all
    for i in others.indices { others[i].grow(1) }
    others.swapAt(1, 6)
    others.remove(at: 3)
    for i in 2 ..< 5 { others.append(all[i]) }
    var sum = 0
    for s in all + others { sum = sum &* 31 &+ s.area() }
    say("sum", sum)
    let some: [(any Shape)?] = [make(3), nil, make(2)]
    var copy = some
    copy[0] = nil; copy[1] = make(5)
    for s in some + copy { say("maybe", s?.area() ?? -7) }
}

// MARK: Associated types

protocol Store { associatedtype Item: Shape; associatedtype Inner: Store; func first() -> Item; func inner() -> Inner }
struct Small: Store { func first() -> Square { Square(side: 5) }; func inner() -> Small { self } }
struct Deep: Store { var p: Part; func first() -> Large { Large(a: p, b: (1, 2, 3), c: p) }; func inner() -> Small { Small() } }
@inline(never) func unpack(_ s: any Store) {
    let i = s.first()
    look(i)
    var j = i
    j.grow(4)
    look(j)
    look(s.inner().first())
}

// MARK: Classes behind protocols

protocol Watcher: AnyObject { func seen(_ n: Int) -> Int }
protocol Counter: AnyObject { var count: Int { get set } }
final class Both: Watcher, Counter { var count = 0; let p = Part(20); func seen(_ n: Int) -> Int { count += n; return count } }
@inline(never) func watch(_ w: any Watcher, _ n: Int) -> Int { w.seen(n) }
@inline(never) func both(_ w: any Watcher & Counter) -> Int { w.count += 100; return w.seen(1) }
func watchers() {
    let b = Both()
    say("watch", watch(b, 3)); say("both", both(b)); say("count", b.count)
    var list: [(any Watcher)?] = [b, nil, Both()]
    list.append(b)
    say("list", list.reduce(0) { $0 * 1000 + ($1?.seen(2) ?? 1) })
    let o: AnyObject = b
    say("same", o === list[0] ? 1 : 0)
    say("class", (o as? Both)?.count ?? -1); say("other", o is Body ? 1 : 0)
}

// MARK: Casts

@inline(never) func kind(_ x: Any) -> Int {
    if let n = x as? Int { return n }
    if let s = x as? Square { return 1000 + Int(s.side) }
    if let l = x as? Large { return 2000 + l.area() }
    if let k = x as? Skin { return 3000 + k.area() }
    if let b = x as? Body { return 4000 + b.area() }
    if x is Part { return 5000 }
    return -1
}
func casts() {
    say("kind", kind(77)); say("kind", kind(UInt8(7))); say("kind", kind(Part(1)))
    for k in 0 ..< 8 { say("kind", kind(erase(make(k)))) }
    say("force", (erase(make(3)) as! Large).area())
}

// MARK: Errors

enum Trouble: Error { case small, large(Int, Part) }
struct Other: Error { var p: Part }
@inline(never) func risky(_ n: Int) throws -> Int {
    if n == 1 { throw Trouble.small }
    if n == 2 { throw Trouble.large(n, Part(30)) }
    if n == 3 { throw Other(p: Part(31)) }
    return n
}
@inline(never) func pass(_ n: Int) throws -> Int { let p = Part(n); return try risky(n) + p.n }
func errors() {
    for n in 0 ..< 4 {
        do { say("fine", try pass(n)) } catch Trouble.small { say("small", n) } catch let e as Other { say("other", e.p.n) } catch {
            if case Trouble.large(let a, let p) = error { say("large", a + p.n) } else { say("what", n) }
        }
    }
    let kept: Result<Int, any Error> = Result { try risky(3) }
    if case .failure(let e) = kept { say("kept", (e as? Other)?.p.n ?? 0) }
}

// MARK: Weak and unowned

final class Node { weak var up: Node?; var down: [Node] = []; let n: Int; let p: Part; init(_ n: Int) { self.n = n; p = Part(n) } }
struct Link { var tag: Int; weak var to: Node?; var part: Part }
enum Slot { case empty, link(Link), number(Int) }
final class Holder { unowned let owner: Node; init(_ o: Node) { owner = o } }
@inline(never) func follow(_ l: Link) -> Int { l.tag * 100 + (l.to?.n ?? 99) + l.part.n }
@inline(never) func slot(_ s: Slot) -> Int { switch s { case .empty: return 0; case .link(let l): return follow(l); case .number(let n): return n } }
func references() {
    var a: Node? = Node(1)
    let b = Node(2)
    a!.down.append(b); b.up = a
    say("up", b.up?.n ?? 0)
    var l = Link(tag: 5, to: a, part: Part(40)), list = [l, Link(tag: 6, to: b, part: Part(41))]
    let m = l
    l.to = b
    var s = Slot.link(m)
    let t = s
    say("links", follow(l) + follow(m) * 1000); say("slot", slot(t))
    let h = Holder(b)
    say("owner", h.owner.n)
    a = nil
    say("gone", b.up == nil ? 1 : 0); say("slot", slot(t))
    s = .number(3)
    say("slot", slot(s))
    list.append(m); list[0] = list[1]
    for x in list { say("link", follow(x)) }
}

// MARK: Noncopyable values

struct Paper: ~Copyable { var n: Int; var p: Part; init(_ n: Int) { self.n = n; p = Part(n) }; deinit { say("close", n + p.n) } }
struct Pair<T>: ~Copyable { var a: Paper; var t: T; deinit { say("pair", a.n) } }
enum Way: ~Copyable { case none, file(Paper) }
@inline(never) func use(_ f: borrowing Paper) -> Int { f.n }
@inline(never) func finish(_ f: consuming Paper) { say("finish", f.n) }
func files() {
    let f = Paper(50)
    say("use", use(f))
    finish(f)
    do { let q = Pair(a: Paper(51), t: Part(52)); say("part", q.t.n) }
    var w = Way.file(Paper(53))
    w = .none
    if case .none = w { say("none", 0) }
    let o: Paper? = Paper(54)
    if let o { say("some", use(o)) }
}

shapes(); unpack(Small()); unpack(Deep(p: Part(60))); watchers(); casts(); errors(); references(); files()
say("parts", parts)
