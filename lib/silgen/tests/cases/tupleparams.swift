// Closures whose parameter is a tuple in pieces, some of them known.
struct D<K, V> { var a: [(k: K, v: V)] = []; func ea(_ f: (((k: K, v: V)) -> Void)) { f(a[0]) }; func eb(_ f: ((K, V)) -> Void) { f((a[0].k, a[0].v)) } }
extension D { func a1() { ea { _ = $0.k } }; func a2() where V: Hashable { ea { _ = $0.k } }; func a3() { eb { _ = $0.0 } }; func a4() { eb { x in _ = x } }; func a5() where K == Int { ea { _ = $0.k } } }
func r<T, S: Sequence>(_ s: S, _ i: T, _ f: (inout T, S.Element) -> Void) -> T { var i = i; for x in s { f(&i, x) }; return i }
extension Dictionary { func b1() -> Int { r(self, 0) { $0 += $1.key == $1.key ? 1 : 0 } }; func b2() -> Int where Value: Hashable { r(self, 0) { $0 += $1.value == $1.value ? 1 : 0 } }; func b3() -> Int { r(self, 0) { n, e in n += e.0 == e.key ? 1 : 0 } } }
extension Dictionary { func b4() -> Int { reduce(into: 0) { $0 += $1.key == $1.key ? 1 : 0 } }; func b5() -> [Key] { reduce(into: []) { $0.append($1.key) } } }
extension D where K == String { func a6() { ea { _ = $0.k } }; func a7(_ f: ((x: (K, V), y: (Int, V), z: V?)) -> Void) { f(((a[0].k, a[0].v), (1, a[0].v), nil)) }; func a8() -> Int { var n = 0; a7 { n += $0.y.0; let ((a, b), c, d) = $0; _ = (b, d); n += a.count + c.0 }; return n } }
extension D where K == () -> Int { func a9() { ea { _ = $0.k() } } }
