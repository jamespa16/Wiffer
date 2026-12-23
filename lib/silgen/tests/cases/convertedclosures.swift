// main
// closures handed on as functions of a generic type
final class Node { var n = 1 }
struct Acc<T> { var g: (T) -> Int; init(_ g: @escaping (T) -> Int) { self.g = g }; init(_ s: String, get: @escaping (Node, T) -> Int) { g = { _ in 1 } } }
struct Acd<T: AnyObject> { var g: (T) -> Int; init(_ g: @escaping (T) -> Int, _ s: String) { self.g = g } }
func a1(_ x: Node) -> Acd<Node> { let g = { (a: Node) -> Int in a.n + x.n }; return Acd<Node>(g, "a") }
func a2(_ x: Node) -> Acc<Node> { let g = { (a: Node) -> Int in a.n + x.n }; return Acc<Node>(g) }
func a3(_ g: @escaping (Node) -> Int) -> Acd<Node> { return Acd<Node>(g, "a") }
func pl(_ g: @escaping (Node) -> Int, _ s: String) -> Int { return pm(g, "a") }
func pm(_ g: __owned @escaping (Node) -> Int, _ s: String) -> Int { return 1 }
func p2(_ x: Node) -> Int { let g = { (a: Node) -> Int in a.n + x.n }; return pm(g, "a") }
struct PM { var g: (Node) -> Int; var s: String }
func p3(_ x: Node) -> PM { let g = { (a: Node) -> Int in a.n + x.n }; return PM(g: g, s: "a") }
