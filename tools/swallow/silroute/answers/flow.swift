// Calls of every kind that trivial types allow: typed throws, lazy globals, function
// values without a context, recursion, protocols on generic code, addresses.

@inline(never) func say(_ label: StaticString, _ v: Int) { puts(label); puts(" "); printHex(UInt64(bitPattern: Int64(v))); newline() }

enum Fault: Error { case empty, tooBig(Int), code(UInt8) }
struct Wide: Error { var a: Int, b: Int, c: Int }
struct Triple { var a: Int, b: UInt8, c: Double }

@inline(never) func check(_ n: Int) throws(Fault) -> Int {
    if n == 0 { throw .empty }
    if n > 100 { throw .tooBig(n - 100) }
    if n == 7 { throw .code(77) }
    return n * 2
}
@inline(never) func both(_ a: Int, _ b: Int) throws(Fault) -> (Int, UInt8) {
    let x = try check(a)
    let y = try check(b)
    return (x &+ y, UInt8(truncatingIfNeeded: y))
}
@inline(never) func nothing(_ n: Int) throws(Fault) { _ = try check(n) }
@inline(never) func triple(_ n: Int) throws(Fault) -> Triple { Triple(a: try check(n), b: 3, c: 1.5) }
@inline(never) func wide(_ n: Int) throws(Wide) -> Int {
    if n % 3 == 0 { throw Wide(a: n, b: n + 1, c: n + 2) }
    return n
}
@inline(never) func number(_ f: Fault) -> Int {
    switch f { case .empty: return -1; case .tooBig(let n): return 1000 + n; case .code(let c): return 2000 + Int(c) }
}
@inline(never) func caught(_ a: Int, _ b: Int) -> Int {
    do throws(Fault) {
        let r = try both(a, b)
        return r.0 + Int(r.1)
    } catch { return number(error) }
}

var order = 0
@inline(never) func tick(_ n: Int) -> Int { order = order * 10 + n; return n * 100 }
// Raw values: the case itself, moved along, all over the place, wide, and with a gap.
enum Same: UInt8 { case a, b, c, d, e, f, g, h, i, j }
enum Along: Int { case a = -3, b, c, d, e, f, g, h }
enum Mixed: UInt16 { case a = 900, b = 3, c = 65535, d = 77, e = 78, f = 0, g = 12 }
enum Far: UInt64 { case a = 0xffff_ffff_ffff_fff0, b = 1, c = 0x1_0000_0000, d = 5, e = 6, f = 7 }
enum Gap: UInt8 { case a, b, c, d, z = 200, y, x, w }
@inline(never) func raw(_ n: Int) -> Int {
    var sum = 0
    if let x = Same(rawValue: UInt8(truncatingIfNeeded: n)) { sum += Int(x.rawValue) * 2 + 1 }
    if let x = Along(rawValue: n - 5) { sum = sum * 31 + x.rawValue }
    if let x = Mixed(rawValue: UInt16(truncatingIfNeeded: n)) { sum = sum * 31 + Int(x.rawValue) }
    if let x = Far(rawValue: UInt64(bitPattern: Int64(n))) { sum = sum &* 31 &+ Int(truncatingIfNeeded: x.rawValue >> 1) }
    if let x = Gap(rawValue: UInt8(truncatingIfNeeded: n)) { sum = sum &* 31 &+ Int(x.rawValue) }
    return sum
}
@inline(never) func rawOf(_ a: Same, _ b: Along, _ c: Mixed, _ d: Far, _ e: Gap) -> Int {
    Int(a.rawValue) &+ b.rawValue &* 11 &+ Int(c.rawValue) &* 101 &+ Int(truncatingIfNeeded: d.rawValue) &* 1009 &+ Int(e.rawValue) &* 10007
}

enum Lazy {
    static let first = tick(1)
    static let second = tick(2) + first
    static var counter = tick(3)
}

@inline(never) func apply(_ f: (Int, Int) -> Int, _ a: Int, _ b: Int) -> Int { f(a, b) }
@inline(never) func pick(_ n: Int, _ a: Int, _ b: Int) -> Int {
    switch n { case 0: return apply({ $0 + $1 }, a, b); case 1: return apply({ $0 * $1 }, a, b); case 2: return apply({ $0 - $1 }, a, b); default: return apply({ $0 > $1 ? $0 : $1 }, a, b) }
}
let handlers: (@convention(c) (Int32) -> Int32, @convention(c) (Int32) -> Int32) = ({ $0 &+ 1 }, { $0 &* 3 })

@inline(never) func ackermann(_ m: Int, _ n: Int) -> Int { m == 0 ? n + 1 : n == 0 ? ackermann(m - 1, 1) : ackermann(m - 1, ackermann(m, n - 1)) }
@inline(never) func isEven(_ n: Int) -> Bool { n == 0 ? true : isOdd(n - 1) }
@inline(never) func isOdd(_ n: Int) -> Bool { n == 0 ? false : isEven(n - 1) }

protocol Shape { var area: Double { get }; mutating func grow(_ by: Int); static var name: Int { get } }
extension Shape { func twice() -> Double { area * 2 } }
struct Square: Shape { var side: Double; var area: Double { side * side }; mutating func grow(_ by: Int) { side += Double(by) }; static var name: Int { 4 } }
struct Circle: Shape { var r: Float, k: UInt8; var area: Double { Double(r * r) * 3.25 }; mutating func grow(_ by: Int) { r += Float(by); k &+= 1 }; static var name: Int { 0 } }
@inline(never) func total<S: Shape>(_ s: S, _ n: Int) -> Int {
    var x = s, t = 0.0
    for i in 0 ..< n { x.grow(i); t += x.twice() }
    return Int(t) * 10 + S.name
}

@inline(never) func addresses(_ n: Int) -> Int {
    var t = Triple(a: n, b: 9, c: 2.5), sum = 0
    withUnsafeMutablePointer(to: &t) { p in
        p.pointee.a += 5; p.pointee.b &+= 250
        p.pointee = Triple(a: p.pointee.a, b: p.pointee.b, c: p.pointee.c * 2)
    }
    var all = InlineArray<5, Triple>(repeating: t)
    for i in 0 ..< 5 { all[i].a = i * n; all[i].b = UInt8(i) }
    for i in stride(from: 4, through: 0, by: -2) { sum = sum * 7 + all[i].a + Int(all[i].b) }
    outer: for i in 0 ..< 10 {
        for j in i ..< 10 { if i * j == n { sum += i * 100 + j; break outer }; if j > 7 { continue outer } }
    }
    return sum + t.a + Int(t.b) + Int(t.c)
}

@inline(never) func run(_ one: Int) {
    let inputs: InlineArray<6, Int> = [0, 5 * one, 7, 300, 50, 1]
    for i in 0 ..< 6 { for j in 0 ..< 3 { say("caught", caught(inputs[i], inputs[j])) } }
    for i in 0 ..< 6 {
        do throws(Fault) { try nothing(inputs[i]); say("nothing", 1) } catch { say("nothing", number(error)) }
        do throws(Fault) { let t = try triple(inputs[i]); say("triple", t.a + Int(t.b) + Int(t.c * 2)) } catch { say("triple", number(error)) }
        do throws(Wide) { say("wide", try wide(inputs[i])) } catch { say("wide", error.a * 100 + error.b * 10 + error.c) }
        say("try?", (try? check(inputs[i])) ?? -5)
    }
    for n in [0, 1, 3, 5, 7, 9, 10, 12, 77, 78, 79, 200, 203, 204, 900, 65535, 1 << 32, -16, -1] { say("raw", raw(n &* one / 2)) }
    say("rawOf", rawOf(.c, .a, .c, .a, .z)); say("rawOf", rawOf(.j, .h, .f, .c, .d)); say("rawOf", rawOf(.a, .d, .a, .f, .w))
    say("order", order)
    say("second", Lazy.second); Lazy.counter += one; say("counter", Lazy.counter); say("order", order)
    for i in 0 ..< 4 { say("apply", pick(i, 20 + one, 3)) }
    say("C", Int(handlers.0(Int32(one)) + handlers.1(Int32(one))))
    say("ackermann", ackermann(2, 3 * one)); say("even", isEven(1001 * one) ? 1 : 0)
    say("square", total(Square(side: 1.5), 6 * one)); say("circle", total(Circle(r: 0.5, k: 0), 6 * one))
    say("addresses", addresses(12 * one))
    precondition(one == 2, "the end")
}
run(wifferArgc)
