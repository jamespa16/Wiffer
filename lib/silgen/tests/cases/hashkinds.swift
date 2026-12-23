// Hashable and Comparable types in sets, dictionaries and groups.
struct V: Hashable, Comparable { var x: Int, y: String; static func < (a: V, b: V) -> Bool { (a.x, a.y) < (b.x, b.y) } }
enum W: Hashable { case a(Int), b(V, V?), c }
func a(_ v: V, _ w: W) -> Int { var s: Set<V> = [v]; s.insert(V(x: 1, y: "q")); var d: [W: [V]] = [:]; d[w, default: []].append(v); d[.c] = s.sorted(); for (k, u) in d where k != .c { return u.count }; return s.contains(v) ? d.count : 0 }
func b(_ x: V, _ y: V) -> V { min(x, y) > max(x, y) ? x : y }
struct H: Hashable { let id: Int; var skip: () -> Void; static func == (a: H, b: H) -> Bool { a.id == b.id }; func hash(into h: inout Hasher) { h.combine(id) } }
func c(_ a: [H]) -> [Int: [H]] { Dictionary(grouping: a, by: \.id).filter { $0.value.count > 1 }.mapValues { $0.reversed() } }
struct X: CustomStringConvertible { var description: String { "X" } }
func d(_ x: X) -> String { "\(x) \(x.description) \([1, 2].count)" }
