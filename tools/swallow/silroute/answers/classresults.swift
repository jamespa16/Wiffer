// Closures and functions that return an object where a class above it, `AnyObject` or a protocol
// for classes is wanted, as a result, an argument and in a function's own type.
protocol Marked: AnyObject { var mark: Int { get } }
class Up { var name: String; init(_ n: String) { name = n }; deinit { print("gone \(name)") } }
final class Sig: Up, Marked { var mark: Int { name.utf8.count } }
final class Node { var parent: Node?; var sig: Sig?; init(_ p: Node?, _ s: Sig?) { parent = p; sig = s } }
@inline(never) func signature(of n: Node) -> Sig? { n.sig }
@inline(never) func sure(_ n: Node) -> Sig { n.sig! }
@inline(never) func same(_ a: Node, _ b: Node) -> Bool { a.parent.flatMap { signature(of: $0) } === b.parent.flatMap { signature(of: $0) } }
@inline(never) func up(_ a: Node) -> Up? { a.parent.flatMap { signature(of: $0) } }
@inline(never) func marked(_ a: Node) -> (any Marked)? { a.parent.flatMap { signature(of: $0) } }
@inline(never) func both(_ a: Node) -> (any Marked & Up)? { a.parent.flatMap { signature(of: $0) } }
@inline(never) func compact(_ a: [Node]) -> [any Marked] { a.compactMap { signature(of: $0) } }
@inline(never) func hold(_ f: @escaping (Node) -> Sig?) -> (Node) -> AnyObject? { f }
@inline(never) func holdMarked(_ f: @escaping (Node) -> Sig) -> (Node) -> any Marked { f }
@inline(never) func given(_ f: @escaping (AnyObject?) -> Int) -> (Sig?) -> Int { f }
@inline(never) func givenMarked(_ f: @escaping (any Marked) -> Int) -> (Sig) -> Int { f }
func run() {
  let s = Sig("one"), p = Node(nil, s), q = Node(nil, Sig("three")), r = Node(nil, nil)
  let a = Node(p, nil), b = Node(p, nil), c = Node(q, nil), d = Node(r, nil), e = Node(nil, nil)
  print("\(same(a, b)) \(same(a, c)) \(same(d, e)) \(same(a, d))")
  print("\(up(a)?.name ?? "-") \(up(d)?.name ?? "-") \(marked(c)?.mark ?? 0) \(marked(d)?.mark ?? 0) \(both(c)?.name ?? "-") \(both(c)?.mark ?? 0) \(both(e)?.mark ?? 0)")
  print("\(compact([p, q, r, p]).reduce(0) { $0 * 10 + $1.mark })")
  print("\(hold(signature(of:))(p) === s) \(hold(signature(of:))(r) == nil) \(holdMarked(sure)(q).mark)")
  print("\(given { $0 == nil ? 0 : 1 }(s)) \(given { $0 == nil ? 0 : 1 }(nil)) \(givenMarked { $0.mark + 1 }(s))")
}
run()
print("end")
