// Values that are made through a metatype in an existential: whoever opens it copies and destroys
// them by the type's own metadata.
protocol Kind { static var code: Int { get }; init(_ x: Int); var value: Int { get } }
protocol Named { static var name: String { get } }
struct Small: Kind, Named { static var code: Int { 1 }; static var name: String { "small" }; var value: Int; init(_ x: Int) { value = x } }
struct Large: Kind, Named, Sendable {
  static var code: Int { 2 }; static var name: String { "large" }
  var a: Int, b: Int, c: Int, d: Int; init(_ x: Int) { a = x; b = x * 2; c = x * 3; d = x * 4 }; var value: Int { a + b + c + d }
}
class Base: Kind { class var code: Int { 3 }; let value: Int; required init(_ x: Int) { value = x + 100 } }
final class Derived: Base, Named { override class var code: Int { 4 }; static var name: String { "derived" }; required init(_ x: Int) { super.init(x + 1000) } }
enum Tag: Int { case small, large, base, derived
  var type: any Kind.Type { switch self { case .small: Small.self; case .large: Large.self; case .base: Base.self; case .derived: Derived.self } }
  var both: (any (Kind & Named).Type)? { switch self { case .small: Small.self; case .large: Large.self; case .base: nil; case .derived: Derived.self } }
}
@inline(never) func erase<T: Kind>(_ t: T.Type) -> any Kind.Type { t }
@inline(never) func ask(_ t: any Kind.Type) -> String { "\(t.code) \(t.init(5).value)" }
@inline(never) func names(_ t: any (Kind & Named).Type) -> String { "\(t.name) \(t.code) \(t.init(7).value)" }
for i in 0..<4 {
  let t = Tag(rawValue: i)!
  print("\(ask(t.type)) | \(t.both.map(names) ?? "none")")
}
print("\(ask(erase(Small.self))) | \(ask(erase(Large.self))) | \(ask(erase(Derived.self)))")
let all: [any Kind.Type] = [Small.self, Large.self, Base.self, Derived.self], other: any Any.Type = Small.self
print("\(all.reduce(0) { $0 * 10 + $1.code }) \(other == Small.self) \(all[1] == Large.self) \(all[1] == Small.self)")

// Of classes only, whose metatype is Self in functions that stay generic.
protocol Maker: AnyObject { init(made: Int); var n: Int { get }; static func some(_ k: Int) -> [any Maker] }
extension Maker {
  @inline(never) static func some(_ k: Int) -> [any Maker] { (0 ..< k).map { Self(made: $0) } }
  @inline(never) func like() -> any Maker.Type { type(of: self) }
  @inline(never) func twice() -> any Maker { Self(made: n * 2) }
}
class Open: Maker { let n: Int; required init(made: Int) { n = made + 1 } }
final class Below: Open { required init(made: Int) { super.init(made: made * 10) } }
final class Alone: Maker { let n: Int; init(made: Int) { n = -made } }
@inline(never) func maker(_ k: Int) -> any Maker { switch k { case 0: Open(made: 1); case 1: Below(made: 1); default: Alone(made: 1) } }
for k in 0 ..< 3 {
  let m = maker(k), t = m.like(), some = t.some(3) + t.init(made: 4).like().some(2)
  print("\(some.reduce("") { "\($0) \($1.n)" }) \(m.twice().n) \(t == Below.self)")
}
