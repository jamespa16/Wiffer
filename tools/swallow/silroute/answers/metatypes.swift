// Metatypes as existentials: the witness tables of `any P.Type`, from a type that is known, from a
// parameter's, and of a composition. Embedded Swift has no `type(of:)` of an `any P`.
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
@inline(never) func ask(_ t: any Kind.Type) -> String { "\(t.code)" }
@inline(never) func names(_ t: any (Kind & Named).Type) -> String { "\(t.name) \(t.code)" }
for i in 0..<4 {
  let t = Tag(rawValue: i)!
  print("\(ask(t.type)) | \(t.both.map(names) ?? "none")")
}
print("\(ask(erase(Small.self))) | \(ask(erase(Large.self))) | \(ask(erase(Derived.self)))")
let all: [any Kind.Type] = [Small.self, Large.self, Base.self, Derived.self], other: any Any.Type = Small.self
print("\(all.reduce(0) { $0 * 10 + $1.code }) \(other == Small.self) \(all[1] == Large.self) \(all[1] == Small.self)")
