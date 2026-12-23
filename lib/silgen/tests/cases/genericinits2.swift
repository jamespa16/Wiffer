// Initialisers with parameters of their own, and conditions on the type's.
struct Bag<E: Hashable> { var c: [E: Int] = [:]
 init<S: Sequence>(a s: S) {}
 init(b s: E) where E == Int { }
 init<T>(d s: T) where T == E { }
 init<T>(e s: T) where T == [E] { }
 init<S: Sequence>(f s: S) where S.Element == [E] {}
 init<S: Sequence>(g s: S) where S.Element == E {} }
struct Box<E> { var c: [E] = []; init<S: Sequence>(g s: S) where S.Element == E {} }
class Cl<K: Hashable, V> { var d: [K: V] = [:]; var (n, m): ([K], Int) = ([], 1); weak var w: Cl?; lazy var l: [V] = Array(d.values); init<S: Sequence>(_ s: S) where S.Element == (K, V) { for (k, v) in s { d[k] = v } }; convenience init<T: AnyObject>(o: T, _ a: [(K, V)]) { self.init(a) } }
func u() -> Int { let c = Cl([(1, "a")]); return c.d.count + c.l.count + Cl(o: c, [(2, 3)]).n.count }
