// Closures on the stack that capture closures (an initializer that is generic), with every
// call made direct at -Onone; and a key path through a class.
protocol P { var raw: Int { get } }
final class Box { var n = 1 }
struct T: P { var b = Box(); var raw: Int { b.n } }
struct Node {
    var v: Int
    init(first: Box? = nil, e: some P, last: Box? = nil) {
        self = withExtendedLifetime((Box(), (first, e, last))) { (arena, _) in
            let l: [Int?] = [first?.n, e.raw, last?.n]
            var s = arena.n
            for x in l { s += x ?? 0 }
            return Node(raw: s)
        }
    }
    init(raw: Int) { v = raw }
}
struct Pair { var a: T; var n: Int }
func read<R, V>(_ r: R, _ k: KeyPath<R, V>) -> V { r[keyPath: k] }
print(Node(first: Box(), e: T()).v)
print(read(Pair(a: T(), n: 41), \Pair.a.b.n))
