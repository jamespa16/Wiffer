// Structs with too many fields for scalars (lib/sillower/slw_fields.swift): rebuilt and
// rotated on the edges of loops, where the fields of the next round are read from the slot
// that they are written to; fields that stay between two that are replaced; and the order in
// which their references are released.

struct Log { var h: UInt64 = 0xcbf2_9ce4_8422_2325; mutating func add(_ x: Int) { h = (h ^ UInt64(truncatingIfNeeded: x)) &* 0x100_0000_01b3; h ^= h >> 31 } }
nonisolated(unsafe) var log = Log()
@inline(never) func say(_ what: StaticString, _ x: UInt64) { puts(what); puts(" "); printHex(x); newline() }

struct Grid {
    var a: Int, b: Int, c: Int, d: UInt8, e: Int32, f: Int, g: Int, h: Bool, i: Int, j: Int
    var k: Int, l: UInt16, m: Int, n: Int, o: Int, p: Int, q: UInt8, r: Int, s: Int, t: Int
}
@inline(never) func grid(_ n: Int) -> Grid {
    Grid(a: n, b: n &* 3, c: n ^ 5, d: UInt8(truncatingIfNeeded: n), e: Int32(truncatingIfNeeded: n &* 7), f: n &+ 6, g: n &* 11, h: n & 1 == 0, i: n &+ 9, j: n &* 13,
         k: n &+ 11, l: UInt16(truncatingIfNeeded: n &* 17), m: n &+ 13, n: n &* 19, o: n &+ 15, p: n &* 23, q: UInt8(truncatingIfNeeded: n &* 5), r: n &+ 18, s: n &* 29, t: n &+ 20)
}
@inline(never) func add(_ x: Grid) {
    for v in [x.a, x.b, x.c, Int(x.d), Int(x.e), x.f, x.g, x.h ? 1 : 2, x.i, x.j, x.k, Int(x.l), x.m, x.n, x.o, x.p, Int(x.q), x.r, x.s, x.t] { log.add(v) }
}

/// Every field goes to its neighbour's place in the next round.
@inline(never) func rotated(_ x: Grid, _ n: Int) -> Grid {
    var x = x
    for i in 0 ..< n {
        x = Grid(a: x.b, b: x.c, c: x.a, d: x.q, e: x.e, f: x.g, g: x.i, h: !x.h, i: x.j, j: x.k,
                 k: x.m, l: x.l, m: x.n, n: x.o, o: x.p, p: x.r, q: x.d, r: x.s, s: x.t, t: x.f &+ i)
        if x.a & 3 == 1 { add(x) }
    }
    return x
}
/// The fields are variables, and at the top of the loop it is made of them: they are the
/// arguments of the block that has it.
@inline(never) func parts(_ x: Grid, _ n: Int) -> Grid {
    var a = x.a, b = x.b, c = x.c, d = x.d, e = x.e, f = x.f, g = x.g, h = x.h, j = x.j, k = x.k, m = x.m, o = x.o, p = x.p, q = x.q, r = x.r, s = x.s, t = x.t
    var last = x, i = 0
    repeat {
        last = Grid(a: a, b: b, c: c, d: d, e: e, f: f, g: g, h: h, i: i, j: j, k: k, l: x.l, m: m, n: a, o: o, p: p, q: q, r: r, s: s, t: t)
        add(last)
        i &+= 1
        (a, b, c, f, g, j, k, m, o, p, r, s, t) = (b, a, f, g, j, k, m, o, p, r, s, t, c)
        (d, q) = (q, d)
        h = !h; e &+= 1
    } while i < n
    return last
}
@inline(never) func take3(_ a: Int, _ b: Int, _ c: Int) { log.add(a); log.add(b &* 3); log.add(c) }
/// The arguments are in another order than the fields: b, h and l come first and from elsewhere,
/// and what is on both sides of each comes from one place.
@inline(never) func shuffled(_ x: Grid, _ n: Int) -> Int {
    var b = n, h = n & 2 == 0, l = UInt16(truncatingIfNeeded: n), f = x.f, a = x.a, c = x.c, g = x.g, i = x.i, k = x.k, m = x.m, r = x.r, p = x.p, z = 0
    repeat {
        // The block has them in the order of their uses, or the other way around.
        take3(c, a, b); take3(k, i, m); take3(Int(l), g, f)
        add(Grid(a: a, b: b, c: c, d: x.d, e: x.e, f: f, g: g, h: h, i: i, j: x.j, k: k, l: l, m: m, n: x.n, o: x.o, p: p, q: x.q, r: r, s: x.s, t: x.t))
        z &+= 1; b &+= a; h = !h; l = l &+ 3
        (a, c, f, g, i, k, m, p, r) = (c, a, g, f, k, i, r, m, p)
    } while z < n
    return b
}
/// The same with fields that are in memory themselves.
@inline(never) func blocks(_ x: Nest, _ n: Int) -> Int {
    var a = x.a, b = x.b, c = x.c, k = x.n, m = 0, i = 0
    repeat {
        take(Nest(a: a, n: k, b: b, c: c))
        add(a)
        i &+= 1; m &+= k; k = m
        (a, b, c) = (b, c, a)
    } while i < n
    return m
}
/// The whole of it goes around.
@inline(never) func turned(_ x: Grid, _ n: Int) -> Grid {
    var x = x, i = 0
    repeat {
        add(x)
        i &+= 1
        x = Grid(a: x.b, b: x.a, c: x.f, d: x.q, e: x.e, f: x.g, g: x.i, h: x.h, i: x.c, j: x.k,
                 k: x.j, l: x.l, m: x.n, n: x.o, o: x.p, p: x.r, q: x.d, r: x.s, s: x.t, t: x.m &+ i)
    } while i < n
    return x
}
struct Nest { var a: Grid, n: Int, b: Grid, c: Grid }
/// And with fields that are in memory themselves.
@inline(never) func nested(_ x: Nest, _ n: Int) -> Nest {
    var x = x, i = 0
    repeat {
        add(x.a); add(x.b); take(x)
        i &+= 1
        x = i & 3 == 2 ? Nest(a: x.c, n: x.n, b: x.b, c: x.a) : Nest(a: x.b, n: x.n &+ i, b: x.c, c: x.a)
    } while i < n
    return x
}
@inline(never) func take(_ x: Nest) { add(x.c); log.add(x.n) }
/// Two of them change places, and one is read after that.
@inline(never) func swapped(_ x: Grid, _ y: Grid, _ n: Int) -> Grid {
    var x = x, y = y
    for i in 0 ..< n {
        let old = x
        (x, y) = (y, x)
        x.f = old.g; y.m = old.n &+ i
        if i & 1 == 1 { x.i = old.j } else { y.k = old.t }
        add(old)
    }
    add(y)
    return x
}
/// b, f and j stay; what is around them comes from another one, from the same places there.
@inline(never) func around(_ x: Grid, _ y: Grid, _ n: Int) -> Grid {
    var x = x
    for i in 0 ..< n {
        let b = x.b, f = x.f &+ 0, j = x.j, m = x.m
        if i % 3 == 1 { x = y; x.b = b; x.f = f; x.j = j; x.m = m } else if i % 3 == 2 { x.c = i; x.r = x.a }
        add(x)
    }
    return x
}

final class Named {
    let n: Int
    init(_ n: Int) { self.n = n }
    deinit { log.add(n); order = order &* 16 &+ n }
}
nonisolated(unsafe) var order = 0
struct Two { var x: Named, y: Named? }
struct Many { var a: Named, n: Int, b: Named, c: Two, d: Named?, m: [Int], e: Named, o: Int, p: Int, q: Int, r: Int, s: Int, t: Int, u: Int, v: Int, w: Int, x: Int, f: Named }
enum Held { case none, many(Many), one(Named) }
final class Holder { var v: Many; init(_ v: Many) { self.v = v } }
@inline(never) func many(_ d: Bool) -> Many {
    Many(a: Named(1), n: 1, b: Named(2), c: Two(x: Named(3), y: Named(4)), d: d ? Named(5) : nil, m: [1, 2], e: Named(6), o: 1, p: 2, q: 3, r: 4, s: 5, t: 6, u: 7, v: 8, w: 9, x: 10, f: Named(7))
}
@inline(never) func keep(_ x: inout Many?, _ d: Bool) { x = many(d) }
@inline(never) func hold(_ x: inout Held, _ k: Int) { x = k == 0 ? .none : k == 1 ? .many(many(true)) : .one(Named(8)) }
@inline(never) func holder(_ x: inout Holder?, _ d: Bool) { x = d ? Holder(many(d)) : nil }
@inline(never) func digits(_ what: StaticString) { say(what, UInt64(order)); order = 0 }
@inline(never) func shared(_ x: Many) -> [Many] { [x, x] }

func run() {
    for n in 0 ..< 9 { let r = rotated(grid(n &* 77), n); add(r) }
    say("rotated", log.h)
    for n in 0 ..< 7 { let r = swapped(grid(n), grid(n &+ 100), n); add(r) }
    say("swapped", log.h)
    for n in 0 ..< 8 { let r = around(grid(n), grid(n &* 1000 &+ 1), n); add(r) }
    say("around", log.h)
    for n in 0 ..< 9 { let r = turned(grid(n &* 31), n); add(r) }
    say("turned", log.h)
    for n in 0 ..< 9 { let r = parts(grid(n &* 31), n); add(r) }
    say("parts", log.h)
    for n in 0 ..< 9 { log.add(shuffled(grid(n &* 41), n)) }
    say("shuffled", log.h)
    for n in 0 ..< 9 { log.add(blocks(Nest(a: grid(n), n: n, b: grid(n &+ 50), c: grid(n &* 9)), n)) }
    say("blocks", log.h)
    for n in 0 ..< 9 { let r = nested(Nest(a: grid(n), n: n, b: grid(n &+ 50), c: grid(n &* 9)), n); take(r); add(r.a); add(r.b) }
    say("nested", log.h)
    for d in [true, false] {
        var x: Many? = nil
        keep(&x, d); x = nil; digits("optional")
        keep(&x, d); keep(&x, !d); digits("assigned"); x = nil; digits("then")
        var h: Holder? = nil
        holder(&h, d); holder(&h, false); digits("in an object")
        var a = shared(many(d)); digits("two in an array"); a.removeAll(); digits("array")
    }
    var h = Held.none
    for k in [1, 0, 2, 1, 1, 2, 0] { hold(&h, k); digits("enum") }
    say("all", log.h)
}
run()
