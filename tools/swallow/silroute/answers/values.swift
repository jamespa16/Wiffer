// Structs, tuples, enums of every way to store them, optionals and fixed arrays, of
// trivial types.

@inline(never) func say(_ label: StaticString, _ v: UInt64) { puts(label); puts(" "); printHex(v); newline() }

struct Mix {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    mutating func add(_ v: UInt64) { h = (h ^ v) &* 0x100_0000_01b3; h ^= h >> 29 }
    mutating func add(_ v: Int) { add(UInt64(bitPattern: Int64(v))) }
}

struct Dice {
    var state: UInt64
    @inline(never) mutating func next(_ n: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(n))
    }
}

enum Plain { case a, b, c, d, e }
enum Only { case it(Int, UInt8) }
enum Bits { case flag(Bool), other(Bool), none, some, more }
enum One { case number(Int), none, bad, ugly }
enum Small { case byte(UInt8), x, y, z }
enum Many { case byte(UInt8), word(UInt16), pair(UInt8, Bool), e0, e1, e2 }
enum Floats { case single(Float), double(Double), both(Float, Float), nothing }
enum Nested { case plain(Plain), one(One), bits(Bits), empty, last }
enum Pointers { case p(UnsafeRawPointer), q(UnsafeRawPointer), none }
enum Large { case big(Big), pair(Int, Int), none, other }

/// More scalars than a value has registers for.
struct Big: Equatable {
    var a = 1, b = 2, c = 3, d = 4, e = 5, f = 6, g = 7, h = 8, i = 9
    var j: UInt8 = 10, k: UInt16 = 11, l: UInt32 = 12, m = 1.5, n: Float = 2.5
    var o = 15, p = 16, q = 17, r: Bool = true
}

@inline(never) func makeBig(_ d: inout Dice) -> Big {
    var b = Big()
    b.a = d.next(100); b.j = UInt8(d.next(256)); b.m = Double(d.next(1000)) / 8; b.q = d.next(1 << 30); b.r = d.next(2) == 0
    return b
}
@inline(never) func turn(_ b: Big, _ n: Int) -> Big {
    var x = b
    for i in 0 ..< n {
        let y = x
        x.a = y.b; x.b = y.c; x.c = y.a &+ i; x.k = UInt16(y.j); x.j = UInt8(truncatingIfNeeded: y.k &+ 3); x.r = !y.r
        if i == 5 { x = b }
    }
    return x
}
@inline(never) func sum(_ b: Big) -> UInt64 {
    var m = Mix()
    m.add(b.a); m.add(b.b); m.add(b.c); m.add(b.d); m.add(b.i); m.add(UInt64(b.j)); m.add(UInt64(b.k)); m.add(UInt64(b.l))
    m.add(b.m.bitPattern); m.add(UInt64(b.n.bitPattern)); m.add(b.o); m.add(b.q); m.add(b.r ? 1 : 0)
    return m.h
}

@inline(never) func number(_ p: Plain) -> Int {
    switch p { case .a: return 10; case .b: return 21; case .c: return 32; case .d: return 43; case .e: return 54 }
}
@inline(never) func plain(_ n: Int) -> Plain {
    switch n { case 0: return .a; case 1: return .b; case 2: return .c; case 3: return .d; default: return .e }
}
@inline(never) func one(_ n: Int, _ v: Int) -> One {
    switch n { case 0: return .number(v); case 1: return .none; case 2: return .bad; default: return .ugly }
}
@inline(never) func number(_ x: One) -> Int {
    switch x { case .number(let n): return n &* 3; case .none: return -1; case .bad: return -2; case .ugly: return -3 }
}
@inline(never) func bits(_ n: Int) -> Bits {
    switch n { case 0: return .flag(true); case 1: return .flag(false); case 2: return .other(true); case 3: return .other(false)
    case 4: return .none; case 5: return .some; default: return .more }
}
@inline(never) func number(_ b: Bits) -> Int {
    switch b { case .flag(let x): return x ? 1 : 2; case .other(let x): return x ? 3 : 4; case .none: return 5; case .some: return 6; case .more: return 7 }
}
@inline(never) func many(_ n: Int, _ v: Int) -> Many {
    switch n { case 0: return .byte(UInt8(v & 255)); case 1: return .word(UInt16(v & 65535)); case 2: return .pair(UInt8(v & 255), v & 256 != 0)
    case 3: return .e0; case 4: return .e1; default: return .e2 }
}
@inline(never) func number(_ m: Many) -> Int {
    switch m { case .byte(let b): return Int(b); case .word(let w): return Int(w) + 1000; case .pair(let a, let b): return Int(a) + (b ? 7000 : 9000)
    case .e0: return -1; case .e1: return -2; case .e2: return -3 }
}
@inline(never) func small(_ n: Int, _ v: Int) -> Small {
    switch n { case 0: return .byte(UInt8(v & 255)); case 1: return .x; case 2: return .y; default: return .z }
}
@inline(never) func number(_ s: Small) -> Int {
    switch s { case .byte(let b): return Int(b); case .x: return 300; case .y: return 301; case .z: return 302 }
}
@inline(never) func floats(_ n: Int, _ v: Int) -> Floats {
    switch n { case 0: return .single(Float(v)); case 1: return .double(Double(v) / 3); case 2: return .both(Float(v), 0.5); default: return .nothing }
}
@inline(never) func number(_ f: Floats) -> UInt64 {
    switch f { case .single(let x): return UInt64(x.bitPattern); case .double(let x): return x.bitPattern
    case .both(let a, let b): return UInt64(a.bitPattern) << 32 | UInt64(b.bitPattern); case .nothing: return 99 }
}
@inline(never) func nested(_ n: Int, _ v: Int) -> Nested {
    switch n { case 0: return .plain(plain(v % 5)); case 1: return .one(one(v % 4, v)); case 2: return .bits(bits(v % 7)); case 3: return .empty; default: return .last }
}
@inline(never) func number(_ n: Nested) -> Int {
    switch n { case .plain(let p): return number(p); case .one(let o): return 100 &+ number(o); case .bits(let b): return 200 + number(b)
    case .empty: return 300; case .last: return 301 }
}
@inline(never) func large(_ n: Int, _ d: inout Dice) -> Large {
    switch n { case 0: return .big(makeBig(&d)); case 1: return .pair(d.next(99), d.next(77)); case 2: return .none; default: return .other }
}
@inline(never) func number(_ l: Large) -> UInt64 {
    switch l { case .big(let b): return sum(b); case .pair(let a, let b): return UInt64(a * 1000 + b); case .none: return 5; case .other: return 6 }
}

/// Every level of optional has a pattern of its own.
@inline(never) func depth(_ n: Int, _ v: Bool) -> Bool??? {
    switch n { case 0: return .none; case 1: return .some(.none); case 2: return .some(.some(.none)); default: return v }
}
@inline(never) func number(_ x: Bool???) -> Int {
    guard let y = x else { return 1 }
    guard let z = y else { return 2 }
    guard let w = z else { return 3 }
    return w ? 4 : 5
}
@inline(never) func pointer(_ n: Int, _ p: UnsafeRawPointer) -> Pointers { n == 0 ? .p(p) : n == 1 ? .q(p) : .none }
@inline(never) func number(_ x: Pointers, _ from: UnsafeRawPointer) -> Int {
    switch x { case .p(let p): return p - from; case .q(let p): return 1000 + (p - from); case .none: return -1 }
}

struct Pair<A, B> { var a: A; var b: B }
@inline(never) func swapped<A, B>(_ p: Pair<A, B>) -> Pair<B, A> { Pair(a: p.b, b: p.a) }
@inline(never) func first<T>(_ a: T?, _ b: T) -> T { if let a { return a }; return b }
@inline(never) func seven(_ n: Int) -> (Int, Int, Int, Int, Int, Int, Int, Int, Double) { (n, n + 1, n + 2, n + 3, n + 4, n + 5, n + 6, n + 7, Double(n)) }
@inline(never) func update(_ x: inout One, _ y: inout Big, _ n: Int) {
    if case .number(let v) = x { x = v > 50 ? .bad : .number(v + n) } else { x = .number(n) }
    y.e &+= n
    swap(&y.a, &y.e)
}

var table: InlineArray<9, Int> = [9, 8, 7, 6, 5, 4, 3, 2, 1]
let constants: (UInt8, UInt32, Plain, Int?, Bool) = (7, 70000, .d, nil, true)
var counter = 0
let started: Int = { counter += 1; return counter + 40 }()

@inline(never) func arrays(_ d: inout Dice) -> UInt64 {
    var a = InlineArray<16, UInt32>(repeating: 7), m = Mix()
    for i in 0 ..< 16 { a[i] = UInt32(d.next(1000)) }
    for i in 1 ..< 16 { var j = i; while j > 0 && a[j - 1] > a[j] { a.swapAt(j - 1, j); j -= 1 } }
    for i in a.indices { m.add(UInt64(a[i])) }
    let b = a
    a[3] = 1
    m.add(UInt64(b[3])); m.add(UInt64(a[3]))
    for i in 0 ..< 9 { table[i] = table[i] &* table[(i + 1) % 9] }
    for i in 0 ..< 9 { m.add(table[i]) }
    return m.h
}

@inline(never) func run() {
    var d = Dice(state: UInt64(wifferArgc)), m = Mix()
    for i in 0 ..< 200 {
        let v = d.next(1 << 20)
        m.add(number(plain(i % 5))); m.add(number(one(i % 4, v))); m.add(number(bits(i % 7))); m.add(number(many(i % 6, v)))
        m.add(number(small(i % 4, v))); m.add(number(floats(i % 4, v))); m.add(number(nested(i % 5, v)))
        m.add(number(large(i % 4, &d))); m.add(number(depth(i % 4, i % 3 == 0)))
    }
    say("enums", m.h)
    m = Mix()
    for i in 0 ..< 20 { let b = makeBig(&d); m.add(sum(b)); m.add(sum(turn(b, i))); m.add(b == turn(b, 6) ? 1 : 0) }
    say("large", m.h)
    m = Mix()
    let p0 = UnsafeRawPointer(bitPattern: 0x10000)!
    for i in 0 ..< 3 { m.add(number(pointer(i, p0 + i), p0)) }
    say("pointers", m.h)
    m = Mix()
    let p = swapped(Pair(a: UInt8(d.next(200)), b: Double(d.next(9)))), q = swapped(Pair(a: makeBig(&d), b: plain(d.next(5))))
    m.add(p.a.bitPattern); m.add(UInt64(p.b)); m.add(sum(q.b)); m.add(number(q.a))
    m.add(first(d.next(2) == 0 ? nil : 5, 6)); m.add(number(first(plain(3), .a))); m.add(sum(first(nil, makeBig(&d))))
    let s = seven(d.next(50))
    m.add(s.0 + s.1 * s.2 + s.3 * s.4 + s.5 * s.6 + s.7); m.add(s.8.bitPattern)
    var x = One.none, y = makeBig(&d)
    for i in 0 ..< 12 { update(&x, &y, i * 9); m.add(number(x)); m.add(sum(y)) }
    say("generic", m.h)
    say("arrays", arrays(&d))
    say("globals", UInt64(started + counter) &+ UInt64(constants.0) &+ UInt64(constants.1) &+ UInt64(number(constants.2)) &+ (constants.3 == nil ? 1 : 0))
}
run()
