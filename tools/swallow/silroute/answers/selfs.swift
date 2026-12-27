// `Self` in a class that has subclasses: another type than the one in the source, also where only
// a local function or variable that is used there needs it.
@inline(never) func say(_ s: StaticString, _ n: Int) { puts(s); puts(" "); printHex(UInt64(bitPattern: Int64(n))); newline() }
class Printer {
  class var order: Int { 10 }
  class func twice() -> Int { order * 2 }
  init() {}
  func plain() -> Int { Self.order }
  func typeOf() -> Int { type(of: self).order }
  func local() -> Int { func add(_ s: Int) -> Int { s + Self.order + plain() }; return add(1) }
  func closure() -> Int { let c = { (s: Int) in s + Self.order }; return c(1) }
  func escaping() -> () -> Int { { Self.order } }
  func call() -> Int { Self.twice() }
  func same() -> Int { Self.self == Printer.self ? 1 : 0 }
  func through(_ n: Int) -> Int {
    var all: [Int] = []
    func add(_ s: Int) { all.append(s + Self.order) }
    func flag(_ x: Bool, _ s: Int) { if x { add(s) } }
    func even(_ k: Int) { if k > 0 { odd(k - 1) } else { flag(true, k) } }
    func odd(_ k: Int) { if k > 0 { even(k - 1) } else { flag(true, k + 1) } }
    let each = { (k: Int) in even(k) }
    each(n); each(n + 1); flag(n > 1, 1)
    return all.reduce(0) { $0 * 1000 + $1 }
  }
  func variable(_ n: Int) -> Int {
    var ordered: Int { n + Self.order }
    func twice() -> Int { ordered * 2 }
    return twice()
  }
  class func onType(_ n: Int) -> Int {
    func add(_ s: Int) -> Int { s + Self.order }
    func call(_ s: Int) -> Int { add(s) }
    return call(n)
  }
}
final class Loud: Printer { override class var order: Int { 100 } }
@inline(never) func all(_ p: Printer) {
  say("plain", p.plain()); say("type(of:)", p.typeOf()); say("local", p.local()); say("closure", p.closure())
  say("escaping", p.escaping()()); say("call", p.call()); say("same", p.same()); say("through", p.through(3)); say("variable", p.variable(5))
}
all(Printer()); all(Loud())
say("on the type", Printer.onType(1)); say("on the other", Loud.onType(1))
// Where the class is known, too.
say("known", Loud().plain() + Loud().local()); say("known through", Loud().through(4))
