// `@c` functions, which Swift calls with C's convention, and `@_cdecl` functions, which it doesn't.
@inline(never) func say(_ s: StaticString, _ n: Int) { puts(s); puts(" "); printHex(UInt64(bitPattern: Int64(n))); newline() }
final class Count { var n = 0; deinit { say("gone", n) } }
struct Pair { var a: Int; var b: Int32 }
@c @inline(never) public func sum6(_ a: Int, _ b: Int8, _ c: UInt16, _ d: Int32, _ e: Bool, _ f: Double, _ g: Int, _ h: Int, last: Int) -> Int {
  a + Int(b) * 10 + Int(c) * 100 + Int(d) * 1000 + (e ? 10000 : 0) + Int(f * 100000) + g * 1000000 + h * 10000000 + last * 100000000
}
@c(half_of) @inline(never) func half(_ n: Int32) -> Int32 { if n < 0 { return -half(-n) }; return n / 2 }
@c @inline(never) func grow(_ a: UnsafeMutablePointer<Int>, _ b: UnsafeMutablePointer<Int32>?, _ by: Int) { a.pointee += by; b?.pointee -= Int32(by) }
@c @inline(never) func maybe(_ p: UnsafeRawPointer?) -> UnsafeRawPointer? { p.map { $0 + 8 } }
// It uses the registers that Swift passes self and errors in.
@c @inline(never) func work(_ n: Int) -> Int {
  let c = Count(); var all: [Int] = []
  for i in 0 ..< n { c.n += i; all.append(c.n) }
  return all.reduce(0, +) + ((try? check(n)) ?? 0)
}
struct Wrong: Error {}
@inline(never) func check(_ n: Int) throws(Wrong) -> Int { if n > 100 { throw Wrong() }; return n }
@_cdecl("old_twice") @inline(never) func twice(_ n: Int32) -> Int32 { n * 2 }
final class Holder {
  var base = 7
  @inline(never) func run(_ n: Int) -> Int { base += 1; let r = work(n); base += 1; return r * 100 + base }
  @inline(never) func fail(_ n: Int) throws(Wrong) -> Int { let r = try check(n); return r + work(3) + base }
}
@inline(never) func apply(_ f: (Int32) -> Int32, _ n: Int32) -> Int { Int(f(n)) }
@inline(never) func applyC(_ f: @convention(c) (Int32) -> Int32, _ n: Int32) -> Int { Int(f(n)) }
@inline(never) func choose(_ b: Bool) -> (Int32) -> Int32 { b ? half : twice }
@inline(never) func chooseC(_ b: Bool) -> @convention(c) (Int32) -> Int32 { b ? half : twice }
say("sum", sum6(1, 2, 3, 4, true, 6, 7, 8, last: 9)); say("negative", sum6(-1, -2, 3, -4, false, 0, 7, 8, last: 9))
say("half", Int(half(9))); say("half of less", Int(half(-9)))
var p = Pair(a: 10, b: 20); grow(&p.a, nil, 1); var a = p.a; grow(&a, &p.b, 2); p.a = a; say("grown", p.a * 100 + Int(p.b))
say("nil", maybe(nil) == nil ? 1 : 0); say("moved", withUnsafePointer(to: &p) { Int(bitPattern: maybe($0)) - Int(bitPattern: $0) })
let h = Holder(); say("work", h.run(5)); say("again", h.run(20))
say("no error", (try? h.fail(4)) ?? -1); say("error", (try? h.fail(400)) ?? -1)
say("value", apply(half, 50)); say("cdecl value", apply(twice, 50)); say("chosen", apply(choose(true), 60) * 1000 + apply(choose(false), 60))
say("pointer", applyC(half, 50)); say("chosen pointers", applyC(chooseC(true), 60) * 1000 + applyC(chooseC(false), 60))
