// Classes: observers, required and convenience initialisers, subscripts, casts.
class Node { let id: Int; weak var up: Node?; unowned let top: Node?; private(set) var kids: [Node] = [] { didSet { count = kids.count } }; var count = 0 { willSet { if newValue > count { seen += 1 } } }; var seen = 0
 init(id: Int, top: Node?) { self.id = id; self.top = top }
 convenience init(_ s: Substring) { self.init(id: Int(s) ?? 0, top: nil) }
 func add(_ n: Node) { n.up = self; kids.append(n) }
 subscript(i: Int) -> Node? { get { kids.indices.contains(i) ? kids[i] : nil } set { if let n = newValue { kids[i] = n } else { kids.remove(at: i) } } }
 func walk(_ f: (Node, Int) -> Bool, depth: Int = 0) -> Int { guard f(self, depth) else { return 0 }; return kids.reduce(1) { $0 + $1.walk(f, depth: depth + 1) } }
 deinit { gone += 1 } }
nonisolated(unsafe) var gone = 0
final class Text: Node { var s: String; init(_ s: String, top: Node) { self.s = s; super.init(id: s.count, top: top) }; override var count: Int { get { super.count + s.count } set { super.count = newValue } }; override func add(_ n: Node) { if n !== self { super.add(n) } } }
func a() -> Int { let r = Node("12"); let t = Text("abc", top: r); r.add(t); t.add(Node(id: 1, top: r)); t.add(t); r[0]?.kids.first?.count += 2; r[0]?[0] = nil; r[0] = Node(id: 9, top: r); return r.walk { n, d in d < 3 && n.id != 1 } + r.count + t.count + (t.up?.id ?? 0) + gone }
func b(_ n: Node) -> String { if let t = n as? Text { t.s } else if n is Text { "?" } else { (n[0] as? Text)?.s ?? "\(n.id)" } }
func c(_ n: Node?) -> Int { var at = n, k = 0; while let x = at, k < 10 { k += 1; at = x.up ?? x.top }; return k }
class Dl { var on: ((Int) -> Void)?; lazy var h: (Int) -> Int = { [unowned self] in $0 + self.k }; var k = 3; func go() { on = { [weak self] n in guard let self else { return }; self.k += n }; on?(h(1)); on = nil } }
