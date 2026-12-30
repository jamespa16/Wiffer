// Classes, closures, strings, arrays and dictionaries: who is destroyed when, and that
// nothing is left at the end.

/// All of it with print: puts takes another way through the kernel, and may overtake it.
@inline(never) func say(_ label: StaticString, _ v: Int) {
    print(label.withUTF8Buffer { String(decoding: $0, as: UTF8.self) } + " " + String(v))
}
@inline(never) func text(_ s: String) { print(s) }

/// `log` depends on the order. `destroyed` does not: at a scope's end the order in which its
/// variables are destroyed is up to the optimizer.
var log = 0, destroyed = 0, made = 0, gone = 0
@inline(never) func note(_ n: Int) { log = (log &* 31 &+ n) % 1_000_003; destroyed &+= n &* n }

class Shape {
    var name: String, id: Int
    init(_ name: String, _ id: Int) { self.name = name; self.id = id; made += 1 }
    func area() -> Int { 0 }
    func twice() -> Int { area() * 2 }
    var label: String { name + "#" + String(id) }
    class func kind() -> Int { 1 }
    deinit { gone += 1; note(id) }
}
class Square: Shape {
    var side: Int8
    init(_ s: Int8, _ id: Int) { side = s; super.init("square", id) }
    override func area() -> Int { Int(side) * Int(side) }
    override class func kind() -> Int { 2 }
    deinit { note(id + 1000) }
}
final class Named: Square {
    var extra: [Int]
    let next: Shape?
    init(_ s: Int8, _ id: Int, _ next: Shape?) { extra = [id, id + 1]; self.next = next; super.init(s, id) }
    override func twice() -> Int { extra.reduce(0, +) + (next?.area() ?? -1) }
    override var label: String { "<" + super.label + ">" }
    override class func kind() -> Int { 3 }
}
final class Node { var value: Int, left: Node?, right: Node?
    init(_ v: Int) { value = v; made += 1 }
    deinit { gone += 1; note(value) }
    func insert(_ v: Int) { if v < value { if let left { left.insert(v) } else { left = Node(v) } } else { if let right { right.insert(v) } else { right = Node(v) } } }
    func sum() -> Int { value + (left?.sum() ?? 0) * 3 + (right?.sum() ?? 0) * 5 }
}
final class Pool<T> { var items: [T] = []; let make: () -> T
    init(_ m: @escaping () -> T) { make = m }
    func take() -> T { items.popLast() ?? make() }
}

@inline(never) func shape(_ k: Int, _ id: Int) -> Shape { k == 0 ? Shape("shape", id) : k == 1 ? Square(5, id) : Named(7, id, Square(2, id + 50)) }
@inline(never) func kind(_ s: Shape) -> Int { type(of: s).kind() }
@inline(never) func asSquare(_ s: Shape) -> Square? { s as? Square }
@inline(never) func asNamed(_ s: Shape) -> Named? { s as? Named }
@inline(never) func same(_ a: AnyObject?, _ b: AnyObject?) -> Bool { a === b }

/// Payloads that need counting, in every way an enum can be stored.
enum Thing { case none, shape(Shape), text(String), list([Int]), number(Int), both(Shape, String), run(() -> Int) }
enum Pair { case left(Shape), right(Node) }
struct Record { var thing: Thing, other: Shape?, name: String?, deep: Shape??, f: (() -> Int)? }
struct Wide { var a: Record, b: Record, c = 1, d = 2, e = 3, tail: [Record] }

@inline(never) func thing(_ k: Int) -> Thing {
    switch k % 7 {
    case 0: return .none
    case 1: return .shape(shape(k % 3, k))
    case 2: return .text("text number \(k) that is long")
    case 3: return .list([k, k + 1, k + 2])
    case 4: return .number(k)
    case 5: return .both(shape(1, k), "s\(k)")
    default: let n = Node(k); return .run { n.value += 1; return n.value }
    }
}
@inline(never) func weigh(_ t: Thing) -> Int {
    switch t {
    case .none: return 1
    case .shape(let s): return s.area() + s.twice()
    case .text(let s): return s.utf8.count
    case .list(let l): return l.count + l[0]
    case .number(let n): return n
    case .both(let s, let t): return s.id + t.utf8.count
    case .run(let f): return f() + f()
    }
}
@inline(never) func record(_ k: Int) -> Record {
    Record(thing: thing(k), other: k % 2 == 0 ? shape(k % 3, k) : nil, name: k % 3 == 0 ? nil : "name \(k) of a record", deep: k % 4 == 0 ? .some(nil) : k % 4 == 1 ? nil : shape(1, k),
           f: k % 5 == 0 ? nil : { k * 2 })
}
@inline(never) func weigh(_ r: Record) -> Int {
    weigh(r.thing) + (r.other?.id ?? 3) + (r.name?.utf8.count ?? 4) + (r.deep.map { $0?.id ?? 5 } ?? 6) + (r.f?() ?? 7)
}
@inline(never) func pair(_ k: Int) -> Pair { k % 2 == 0 ? .left(shape(k % 3, k)) : .right(Node(k)) }
@inline(never) func weigh(_ p: Pair) -> Int { switch p { case .left(let s): return s.area(); case .right(let n): return n.value } }
@inline(never) func change(_ w: inout Wide, _ k: Int) {
    w.a = record(k); swap(&w.a, &w.b); w.tail.append(w.a)
    if w.tail.count > 5 { w.tail.removeFirst(2) }
}

// Closures.
enum Oops: Error { case bad(String), worse(Int) }
@inline(never) func adder(_ n: Int, _ s: Shape) -> (Int) -> Int { { $0 + n + s.id } }
@inline(never) func counter() -> (() -> Int, () -> Int) { var n = 10; let log = Node(99); return ({ n += 1; return n }, { n * 2 + log.value }) }
@inline(never) func apply(_ f: (Int) throws(Oops) -> UInt64, _ x: Int) -> UInt64 {
    do throws(Oops) { return try f(x) } catch { switch error { case .bad(let s): return UInt64(s.utf8.count); case .worse(let n): return UInt64(n) } }
}
@inline(never) func applyVoid(_ f: () throws(Oops) -> Void) -> Int { do throws(Oops) { try f(); return 1 } catch { return 2 } }
/// What it returns is the result of an operation that sets carry.
@inline(never) func wrapping(_ a: UInt64) -> (Int) -> UInt64 { { a &+ UInt64(bitPattern: Int64($0)) } }
var sink: UInt64 = 1
@inline(never) func quiet(_ a: UInt64) -> () -> Void { { sink = sink &- a } }
@inline(never) func plain(_ x: Int) -> UInt64 { UInt64(bitPattern: Int64(x)) &- 100 }
@inline(never) func mayFail(_ k: Int) throws(Oops) -> Shape { if k % 3 == 0 { throw .bad("failure \(k) of a kind") }; if k % 3 == 1 { throw .worse(k) }; return shape(1, k) }
var stored: ((Int) throws(Oops) -> UInt64)? = nil
@inline(never) func keep(_ f: ((Int) throws(Oops) -> UInt64)?) { stored = f }

// Accessors that yield.
struct Grid { var cells: [Int], names: [String]
    subscript(_ i: Int) -> Int { get { cells[i] } _modify { yield &cells[i] } }
    var first: String { _read { yield names[0] } _modify { yield &names[0]; note(names.count) } }
}
@inline(never) func bump(_ x: inout Int) { x += 5 }
@inline(never) func exclaim(_ s: inout String) { s += "!" }
class Holder { var grid = Grid(cells: [1, 2, 3], names: ["one", "two"]); var value: Int { get { grid[0] } set { grid[0] = newValue } } }

struct Command { var name: String, help: String, code: Int, alias: String? }
let commands = [Command(name: "list", help: "shows the files of a directory", code: 1, alias: "ls"), Command(name: "x", help: "", code: 2, alias: nil),
                Command(name: "remove", help: "removes the file at a path", code: 3, alias: nil)]
let primes = [2, 3, 5, 7, 11, 13, 17]
@inline(never) func find(_ n: String) -> Int { for c in commands where c.name == n || c.alias == n { return c.code + c.help.utf8.count }; return -1 }

@inline(never) func shapes() {
    var all: [Shape] = [], total = 0
    for k in 0 ..< 9 { all.append(shape(k % 3, k)) }
    for s in all {
        total += s.area() + s.twice() + kind(s) * 10
        if let q = asSquare(s) { total += Int(q.side) }
        if let n = asNamed(s) { total += n.extra.count; if same(n.next, s) { total += 1 } }
        text(s.label)
    }
    all.remove(at: 4); all.swapAt(0, 3)
    all.sort { $0.id > $1.id }
    say("shapes", total); say("first", all[0].id)
    let copy = all
    all.removeAll()
    say("copy", copy.count); say("log", log)
}
@inline(never) func trees() {
    let root = Node(50)
    var x = 7
    for _ in 0 ..< 60 { x = (x * 37 + 11) % 101; root.insert(x) }
    say("tree", root.sum() % 1_000_003)
    root.left = nil
    say("half", root.sum() % 1_000_003); say("log", log)
}
@inline(never) func things() {
    var total = 0, all: [Thing] = [], pairs: [Pair] = []
    for k in 0 ..< 30 { let t = thing(k); total += weigh(t); all.append(t); if k % 4 == 0 { all[k / 2] = .number(k) }; pairs.append(pair(k)) }
    for t in all { total += weigh(t) }
    for p in pairs.reversed() { total += weigh(p) }
    say("things", total)
    var w = Wide(a: record(1), b: record(2), tail: [])
    for k in 0 ..< 25 { change(&w, k); total += weigh(w.b) }
    let v = w
    w.tail = []
    for r in v.tail { total += weigh(r) }
    say("records", total); say("log", log)
}
@inline(never) func closures() {
    let s = shape(1, 7), add = adder(4, s), (up, read) = counter()
    _ = up(); _ = up()
    say("closures", add(1) + up() * 100 + read())
    say("wrapping", Int(truncatingIfNeeded: apply(wrapping(~0), 5) &+ apply(plain, 3) &+ apply(wrapping(3), -2)))
    say("quiet", applyVoid(quiet(9)) + applyVoid(quiet(1)))
    keep(wrapping(~2)); keep(stored)
    if let f = stored { say("stored", Int(truncatingIfNeeded: apply(f, 77))) }
    keep(plain); if let f = stored { say("stored", Int(truncatingIfNeeded: apply(f, 7))) }; keep(nil)
    var total = 0
    for k in 0 ..< 9 { do throws(Oops) { total += try mayFail(k).area() } catch { total += Int(apply({ (_) throws(Oops) in throw error }, 0)) } }
    say("errors", total)
    let pool = Pool { Node(3) }
    let a = pool.take(); pool.items.append(a); pool.items.append(pool.make())
    say("pool", pool.take().value + pool.items.count)
}
@inline(never) func strings() {
    // A dictionary's order depends on a random number.
    let known = log
    defer { log = known }
    var words: [String: Int] = [:], line = ""
    for w in "the cat and the dog and the bird that sang to the cat".split(separator: " ") { words[String(w), default: 0] += 1 }
    for k in words.keys.sorted() { line += k + "=" + String(words[k]!) + " " }
    text(line)
    text("h\u{e9}llo " + String(repeating: "ab", count: 9) + " \(line.count) \(line.uppercased().prefix(7))")
    var byID: [Int: Shape] = [:]
    for k in 0 ..< 20 { byID[k * 7 % 13] = shape(k % 3, k) }
    byID[3] = nil
    say("dictionary", byID.values.reduce(0) { $0 + $1.area() } + byID.count)
    var seen: Set<String> = []
    for k in 0 ..< 40 { seen.insert("key \(k % 17) of a set") }
    say("set", seen.count)
    say("commands", find("ls") + find("remove") * 100 + find("nothing")); say("primes", primes.reduce(0, +) + primes[3])
}
@inline(never) func accessors() {
    var g = Grid(cells: [10, 20, 30], names: ["alpha", "beta"])
    let before = g
    bump(&g[1]); exclaim(&g.first); g[2] *= 3
    text(g.first + before.first)
    say("grid", g[0] + g[1] + g[2] + before.cells[1])
    let h = Holder()
    h.value += 9; bump(&h.grid[2]); bump(&h.value)
    say("holder", h.grid.cells.reduce(0, +))
}

shapes(); trees(); things(); closures(); strings(); accessors()
say("left", made - gone); say("destroyed", destroyed)
log = 0; destroyed = 0; made = 0; gone = 0
// Everything once more: whatever is allocated once is there by now.
let before = heap.liveCount
shapes(); trees(); things(); closures(); strings(); accessors()
say("left", made - gone); say("blocks", heap.liveCount - before)
