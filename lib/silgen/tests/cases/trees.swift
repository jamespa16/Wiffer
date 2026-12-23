// Enums that contain themselves more than once, with and without parameters.
enum Tree<T> {
    indirect case node(Tree, T, Tree)
    case leaf
    func sum(_ f: (T) -> Int) -> Int {
        switch self {
        case .leaf: 0
        case let .node(l, v, r): l.sum(f) + f(v) + r.sum(f)
        }
    }
}
indirect enum Number { case one, add(Number, Number), pair((Number, Number)) }
func count(_ t: Tree<Int>) -> Int { t.sum { $0 } }
func value(_ n: Number) -> Int {
    switch n {
    case .one: return 1
    case .add(let a, let b): return value(a) + value(b)
    case .pair(let p): return value(p.0) + value(p.1)
    }
}
func grow(_ t: Tree<[Tree<Int>]>, _ x: Tree<Int>) -> Tree<[Tree<Int>]> { .node(t, [x, .node(x, 1, .leaf)], .leaf) }
