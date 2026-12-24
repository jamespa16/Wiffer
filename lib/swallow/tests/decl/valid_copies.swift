struct NC: ~Copyable { var a = 1; deinit {} }
struct Box<T: ~Copyable>: ~Copyable { var t: T; init(_ t: consuming T) { self.t = t }; borrowing func get() -> Int { 1 }; consuming func take() -> T { t } }
extension Box: Copyable where T: Copyable {}
extension Box where T: ~Copyable { func n() -> Int { 2 } }
extension Box { func c() -> T { t } }
protocol Shape: ~Copyable { associatedtype Item: ~Copyable; borrowing func item() -> Item; mutating func set(_ i: consuming Item) }
extension Shape where Self: ~Copyable, Item: ~Copyable { func twice() -> (Int, Int) { (1, 2) } }
struct Sq: ~Copyable, Shape { var n: NC; func item() -> NC { NC() }; mutating func set(_ i: consuming NC) { n = i } }
enum Opt<T: ~Copyable>: ~Copyable { case none, some(T) }
extension Opt: Copyable where T: Copyable {}
enum Tree<T: ~Copyable>: ~Copyable { case node(T), leaf }
extension Tree: Copyable where T: Copyable {}
func use<T: ~Copyable, U>(_ t: borrowing T, _ u: U, _ f: (borrowing T, inout T, consuming T) -> U, _ g: ((U, Int)) -> Void) -> Opt<T> { .none }
func a(_ x: borrowing Sq, _ b: borrowing Box<NC>, _ c: Box<Int>) -> Int { let f = { (n: borrowing NC, m: consuming NC, i: Int) -> Int in n.a + i }; _ = f; let t = (b.n(), c.c()); let d: Set<Int>? = [1]; let e: [String: Set<Int>] = [:]; _ = (d, e); return t.0 + t.1 + x.twice().1 + b.get() }
func b<T: Hashable>(_ t: T) -> Set<T> { let s: Set<T> = [t]; let u = Set([t]); let v: Set = [t]; let w = Set<_>([t]); func l<U: Hashable>(_ u: U) -> Set<U> { let z: Set<U> = [u]; return z }; _ = l(1); _ = (u, v, w); return s }
struct G<K: Hashable> { typealias S = Set<K>; func f() -> S { let s: S = []; let t: Set<K> = s; return t.union(Set<K>()) }; struct In { var k: Set<K> } }
extension G where K == Int { func g() -> Set<Int> { let x: Set<K> = [1]; return x } }
func c<T>(_ t: T) where T: Collection, T.Element: Hashable { let s: Set<T.Element> = Set(t); _ = s; let a = { (e: T.Element) -> Set<T.Element> in [e] }; _ = a }
func d(_ p: borrowing any Shape & ~Copyable) {}
