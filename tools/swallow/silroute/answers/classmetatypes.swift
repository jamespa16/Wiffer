// Self known only by a class's metatype, and then put into an existential for all types, which
// copies it by its metadata. Nothing else here needs a class's metadata to say how:
// a final class would, in its witnesses.
@inline(never) func say(_ s: StaticString, _ n: Int) { puts(s); puts(" "); printHex(UInt64(bitPattern: Int64(n))); newline() }
protocol Sized { var n: Int { get } }
protocol Maker: AnyObject, Sized { init(made: Int); static func boxed(_ k: Int) -> any Sized }
extension Maker { @inline(never) static func boxed(_ k: Int) -> any Sized { Self(made: k) } }
class Open: Maker { let n: Int; required init(made: Int) { n = made + 1 } }
final class Below: Open { required init(made: Int) { super.init(made: made * 10) } }
@inline(never) func maker(_ k: Int) -> any Maker { k == 0 ? Open(made: 1) : Below(made: 1) }
@inline(never) func twice(_ x: any Sized) -> Int { let y = x, z = y; return y.n + z.n }
for k in 0 ..< 2 { say("boxed", twice(type(of: maker(k)).boxed(k + 3))) }
