// Enums: indirect, raw values, all cases, tuples of patterns.
enum Tree<T> { indirect case node(Tree, T, Tree); case leaf; func sum(_ f: (T) -> Int) -> Int { switch self { case .leaf: 0; case let .node(l, v, r): l.sum(f) + f(v) + r.sum(f) } } }
enum K: Int, CaseIterable { case a = 1, b, c; var next: K { K(rawValue: rawValue + 1) ?? .a } }
enum N: String { case x, y = "why" }
func a(_ k: K) -> Int { K.allCases.count + k.next.rawValue + (N(rawValue: "why") == .y ? 1 : 0) }
func b(_ t: (Int, String?)) -> Int { switch t { case (0, _): 1; case (let n, "a"?) where n > 1: n; case (_, .none): 2; case (1...4, .some(let s)): s.count; default: 0 } }
func c(_ t: Tree<Int>) -> Int { t.sum { $0 } }
func d(_ x: K?) -> Bool { x == .a || x != nil }
