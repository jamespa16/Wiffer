// Classes that override methods of a generic superclass whose arguments they fix: calls through
// the superclass pass T directly, whatever the override's entry in the table was made from.
// swiftc's own program stops at a bad address here, so genericoverrides.expected has the answers
// (those of swiftc for macOS, which isn't Embedded Swift).
struct Bad: Error { var n: Int }
struct Worse: Error { var text: String }
class Base<T, E: Error> {
  var last: T
  init(_ x: T) { last = x }
  func take(_ x: T) -> Int { last = x; return 1 }
  func give() -> T { last }
  func swap(_ x: T, _ n: Int) -> (T, Int) { (last, n) }
  func maybe(_ x: T?) -> T? { x }
  func change(_ x: inout T) { x = last }
  func plain(_ n: Int) -> Int { n }
  func check(_ x: T, _ e: E?) throws(E) -> T { if let e { throw e }; return x }
  func any(_ x: T, _ fails: Bool) throws -> T { if fails { throw Bad(n: 5) }; return x }
  var value: T { get { last } set { last = newValue } }
  subscript(n: Int) -> T { last }
}
class Bytes: Base<UInt8, Bad> {
  override func take(_ x: UInt8) -> Int { Int(x) * 3 }
  override func give() -> UInt8 { last &+ 1 }
  override func swap(_ x: UInt8, _ n: Int) -> (UInt8, Int) { (x, n + Int(last)) }
  override func maybe(_ x: UInt8?) -> UInt8? { x.map { $0 &* 2 } }
  override func change(_ x: inout UInt8) { x &+= 100 }
  override func plain(_ n: Int) -> Int { n * 2 }
  override func check(_ x: UInt8, _ e: Bad?) throws(Bad) -> UInt8 { if x > 9 { throw Bad(n: Int(x)) }; return x &+ 1 }
  override func any(_ x: UInt8, _ fails: Bool) throws -> UInt8 { if !fails { throw Worse(text: "bytes") }; return x &+ 2 }
  override var value: UInt8 { get { last &+ 50 } set { last = newValue &+ 1 } }
  override subscript(n: Int) -> UInt8 { UInt8(n) }
}
class MoreBytes: Bytes { override func give() -> UInt8 { super.give() &+ 10 } }       // overrides one, inherits the rest
class Names: Base<String, Worse> {
  override func take(_ x: String) -> Int { x.utf8.count }
  override func give() -> String { last + "!" }
  override func swap(_ x: String, _ n: Int) -> (String, Int) { (x + last, n) }
  override func maybe(_ x: String?) -> String? { x == nil ? "none" : nil }
  override func change(_ x: inout String) { x += last }
  override func check(_ x: String, _ e: Worse?) throws(Worse) -> String { if x.isEmpty { throw Worse(text: "empty") }; return x + "?" }
  override func any(_ x: String, _ fails: Bool) throws -> String { if fails { throw Worse(text: x) }; return x }
  override var value: String { get { "<" + last + ">" } set { last = newValue + "." } }
  override subscript(n: Int) -> String { String(n) + last }
}
class Pairs: Base<(Int, String), Bad> {
  override func take(_ x: (Int, String)) -> Int { x.0 + x.1.utf8.count }
  override func give() -> (Int, String) { (last.0 + 1, last.1 + "+") }
  override func maybe(_ x: (Int, String)?) -> (Int, String)? { x == nil ? (0, "zero") : nil }
  override func change(_ x: inout (Int, String)) { x.0 += last.0 }
  override func check(_ x: (Int, String), _ e: Bad?) throws(Bad) -> (Int, String) { if x.0 == 0 { throw Bad(n: 77) }; return (x.0, x.1 + "ok") }
}
class Half<E: Error>: Base<UInt16, E> { override func take(_ x: UInt16) -> Int { Int(x) + 5 } }  // is still generic
class Last: Half<Bad> { override func give() -> UInt16 { 999 } }

@inline(never) func ask<T, E>(_ b: Base<T, E>, _ x: T, _ e: E, _ show: (T) -> String) -> String {
  var y = x
  b.change(&y)
  let s = b.swap(x, 40), m = b.maybe(x), n = b.maybe(nil)
  var out = "\(b.take(x)) \(show(b.give())) \(show(s.0)) \(s.1) \(m.map(show) ?? "nil") \(n.map(show) ?? "nil") \(show(y)) \(b.plain(3))"
  b.value = x
  out += " \(show(b.value)) \(show(b.last)) \(show(b[6]))"
  do throws(E) { out += " " + show(try b.check(x, nil)) } catch { out += " thrown" }
  do throws(E) { out += " " + show(try b.check(x, e)) } catch { out += " thrown" }
  for fails in [false, true] {
    do { out += " " + show(try b.any(x, fails)) } catch let w as Worse { out += " worse " + w.text } catch let w as Bad { out += " bad \(w.n)" } catch { out += " ?" }
  }
  return out
}
// The same through types that are known, and errors that are read.
@inline(never) func bytes(_ b: Base<UInt8, Bad>, _ x: UInt8) -> Int { do throws(Bad) { return Int(try b.check(x, nil)) } catch { return -error.n } }
@inline(never) func names(_ b: Base<String, Worse>, _ x: String) -> String { do throws(Worse) { return try b.check(x, nil) } catch { return error.text } }
@inline(never) func pairs(_ b: Base<(Int, String), Bad>, _ x: (Int, String)) -> String { do throws(Bad) { return try b.check(x, nil).1 } catch { return "\(error.n)" } }
@inline(never) func call(_ b: Base<UInt8, Bad>) -> Int { b.take(7) * 1000 + Int(b.give()) }

print("\(call(Base(1))) \(call(Bytes(1))) \(call(MoreBytes(1)))")
for b in [Base(1), Bytes(1), MoreBytes(1)] { print("bytes: " + ask(b, 7, Bad(n: 1)) { String($0) }) }
for b in [Base("a"), Names("a")] { print("names: " + ask(b, "four", Worse(text: "w")) { $0 }) }
for b in [Base((1, "a")), Pairs((1, "a"))] { print("pairs: " + ask(b, (20, "xyz"), Bad(n: 2)) { "\($0.0)/\($0.1)" }) }
for b in [Base(1), Half(1), Last(1)] { print("words: " + ask(b, 300, Bad(n: 3)) { String($0) }) }
print("\(bytes(Base(1), 12)) \(bytes(Bytes(1), 12)) \(bytes(MoreBytes(1), 3))")
print("\(names(Base("a"), "")) \(names(Names("a"), "")) \(names(Names("a"), "b"))")
print("\(pairs(Base((1, "a")), (0, "c"))) \(pairs(Pairs((1, "a")), (0, "c"))) \(pairs(Pairs((1, "a")), (3, "c")))")
