// Classes, closures and accessors without strings: small enough for lib/sillower's host test.

@inline(never) func say(_ label: StaticString, _ v: Int) { puts(label); puts(" "); printHex(UInt64(bitPattern: Int64(v))); newline() }

var log = 0, made = 0, gone = 0
/// In any order: when something is destroyed is up to the optimizer (classes.swift
/// compares that too, between compilers and not between levels).
@inline(never) func note(_ n: Int) { log += n * n + 1 }

class Shape {
    var id: Int
    init(_ id: Int) { self.id = id; made += 1 }
    func area() -> Int { 0 }
    func twice() -> Int { area() * 2 }
    class func kind() -> Int { 1 }
    deinit { gone += 1; note(id) }
}
class Square: Shape {
    var side: Int8
    init(_ s: Int8, _ id: Int) { side = s; super.init(id) }
    override func area() -> Int { Int(side) * Int(side) }
    override class func kind() -> Int { 2 }
    deinit { note(id + 1000) }
}
final class Chain: Square {
    let next: Shape?
    var extra: [Int]
    init(_ s: Int8, _ id: Int, _ next: Shape?) { self.next = next; extra = [id, id + 1]; super.init(s, id) }
    override func twice() -> Int { (next?.area() ?? -1) + extra[1] }
    override class func kind() -> Int { 3 }
}
/// Its deinit is called where it is destroyed, also when it is on the stack.
final class Stack<T> { var items: [T] = []; let make: () -> T
    init(_ m: @escaping () -> T) { make = m }
    func take() -> T { items.popLast() ?? make() }
}
@inline(never) func shape(_ k: Int, _ id: Int) -> Shape { k == 0 ? Shape(id) : k == 1 ? Square(5, id) : Chain(7, id, Square(2, id + 50)) }
@inline(never) func kind(_ s: Shape) -> Int { type(of: s).kind() }
@inline(never) func asSquare(_ s: Shape) -> Square? { s as? Square }
@inline(never) func asChain(_ s: Shape) -> Chain? { s as? Chain }

enum Thing { case none, shape(Shape), list([Int]), number(Int), run(() -> Int) }
@inline(never) func thing(_ k: Int) -> Thing {
    switch k % 5 {
    case 0: return .none
    case 1: return .shape(shape(k % 3, k))
    case 2: return .list([k, k + 1])
    case 3: return .number(k)
    default: let s = shape(1, k); return .run { s.id += 1; return s.id }
    }
}
@inline(never) func weigh(_ t: Thing) -> Int {
    switch t {
    case .none: return 1
    case .shape(let s): return s.twice()
    case .list(let l): return l.count + l[0]
    case .number(let n): return n
    case .run(let f): return f() + f()
    }
}

// Functions that don't throw, called as if they could: carry says whether they did.
enum Oops: Error { case bad(Shape), worse(Int) }
@inline(never) func apply(_ f: (Int) throws(Oops) -> UInt64, _ x: Int) -> UInt64 {
    do throws(Oops) { return try f(x) } catch { switch error { case .bad(let s): return UInt64(s.id); case .worse(let n): return UInt64(n) } }
}
@inline(never) func applyVoid(_ f: () throws(Oops) -> Void) -> Int { do throws(Oops) { try f(); return 1 } catch { return 2 } }
@inline(never) func wrapping(_ a: UInt64) -> (Int) -> UInt64 { { a &+ UInt64(bitPattern: Int64($0)) } }
var sink: UInt64 = 1
@inline(never) func quiet(_ a: UInt64) -> () -> Void { { sink = sink &- a } }
@inline(never) func plain(_ x: Int) -> UInt64 { UInt64(bitPattern: Int64(x)) &- 100 }
@inline(never) func mayFail(_ k: Int) throws(Oops) -> Shape { if k % 3 == 0 { throw .bad(shape(1, k + 7)) }; if k % 3 == 1 { throw .worse(k) }; return shape(1, k) }
var stored: ((Int) throws(Oops) -> UInt64)? = nil
@inline(never) func keep(_ f: ((Int) throws(Oops) -> UInt64)?) { stored = f }
class Source { func next(_ x: Int) throws(Oops) -> UInt64 { throw .worse(x) } }
class Steady: Source { override func next(_ x: Int) -> UInt64 { UInt64(bitPattern: Int64(x)) &- 9 } }
@inline(never) func source(_ k: Int) -> Source { k == 0 ? Source() : Steady() }

struct Grid { var cells: [Int]
    subscript(_ i: Int) -> Int { get { cells[i] } _modify { yield &cells[i]; note(i) } }
}
@inline(never) func bump(_ x: inout Int) { x += 5 }
class Holder { var grid = Grid(cells: [1, 2, 3]); var value: Int { get { grid[0] } set { grid[0] = newValue } } }

@inline(never) func all() {
    var shapes: [Shape] = [], total = 0
    for k in 0 ..< 9 { shapes.append(shape(k % 3, k)) }
    for s in shapes {
        total += s.area() + s.twice() + kind(s) * 100
        if let q = asSquare(s) { total += Int(q.side) }
        if let n = asChain(s) { total += n.extra.count }
    }
    let copy = shapes
    shapes.remove(at: 4); shapes.swapAt(0, 3); shapes.removeAll()
    say("shapes", total + copy.count)

    var things: [Thing] = []
    for k in 0 ..< 20 { let t = thing(k); total += weigh(t); things.append(t); if k % 4 == 0 { things[k / 2] = .number(k) } }
    for t in things { total += weigh(t) }
    say("things", total)

    say("wrapping", Int(truncatingIfNeeded: apply(wrapping(~0), 5) &+ apply(plain, 3) &+ apply(wrapping(3), -2)))
    say("quiet", applyVoid(quiet(9)) + applyVoid(quiet(1)))
    keep(wrapping(~2)); keep(stored)
    if let f = stored { say("stored", Int(truncatingIfNeeded: apply(f, 77))) }
    keep(plain); if let f = stored { say("stored", Int(truncatingIfNeeded: apply(f, 7))) }; keep(nil)
    for k in 0 ..< 2 { let s = source(k); say("source", Int(truncatingIfNeeded: apply({ (x) throws(Oops) in try s.next(x) }, 4))) }
    total = 0
    for k in 0 ..< 9 { do throws(Oops) { total += try mayFail(k).area() } catch { total += Int(apply({ (_) throws(Oops) in throw error }, 0)) } }
    say("errors", total)

    let stack = Stack { Shape(3) }
    let a = stack.take(); stack.items.append(a); stack.items.append(stack.make())
    say("stack", stack.take().id + stack.items.count)

    var g = Grid(cells: [10, 20, 30])
    let before = g
    bump(&g[1]); g[2] *= 3
    say("grid", g[0] + g[1] + g[2] + before.cells[1])
    let h = Holder()
    h.value += 9; bump(&h.grid[2]); bump(&h.value)
    say("holder", h.grid[0] * 100 + h.grid[2])
}

all(); say("left", made - gone); say("log", log)
// Everything once more: whatever is allocated once is there by now.
let before = heap.liveCount
all(); say("left", made - gone); say("blocks", heap.liveCount - before)
