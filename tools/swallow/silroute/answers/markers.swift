// Existentials with a marker protocol, which has no witness table, whether the type conforms or not.
struct S { var x: Int; var y: Int8 }
enum Structure: Sendable { case layout([AnyKeyPath & Sendable]); case none }
struct T { static let structure: Structure = .layout([\S.x, \S.y]) }
protocol Named { var name: Int { get } }
struct One: Named, Sendable { var name: Int { 1 } }
final class Two: Named { let name = 2 }
final class Three: Named, @unchecked Sendable { var name = 3 }
@inline(never) func both(_ k: Int) -> any Named & Sendable { k == 1 ? One() : Three() }
@inline(never) func object(_ x: Three) -> any AnyObject & Sendable & Named { x }
@inline(never) func sum(_ all: [any Named]) -> Int { all.reduce(0) { $0 * 10 + $1.name } }
if case .layout(let a) = T.structure { print("\(a.count) \(a[0] == \S.x) \(a[1] == \S.x)") }
print("\(sum([both(1), Two(), both(3)])) \(object(Three()).name)")
