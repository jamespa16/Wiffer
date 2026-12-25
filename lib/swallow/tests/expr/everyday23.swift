struct Bag<T: Hashable> { var d: [T: Int] = [:]; typealias Item = (T, Int); enum Side { case a(T), b } }
class Box<T> { var v: T; init(_ v: T) { self.v = v } }
func a1<T>(_ s: consuming Set<T>, _ d: borrowing [T: Int]) -> Int { s.count + d.count }
func a2<T>(_ f: (Set<T>) -> Void) { }
func a3<T>(_ x: Bag<T>.Item) { }
func a4<T>(_ x: Bag<T>.Side, _ y: T) -> Bool { if case .a(let t) = x { t == y } else { false } }
func a5<T>(_ x: Bag<T>?...) -> Set<T> { Set(x.compactMap { $0?.d.first?.key }) }
func a6<T>() -> (Bag<T>, T)? { nil }
func a7<T: Box<U>, U>(_ t: T) -> U { t.v }
func a8<C: Collection>(_ c: C) -> C.SubSequence where C.Element == C.SubSequence.Element, C.Index == Int { c.dropFirst(1) }
func a9<A, B>(_ a: A, _ b: B) -> Bool where A: Sequence<B>, B: Equatable { a.contains(b) }
extension Bag where T == String { var joined: String { d.keys.sorted().joined() }; init(words: String...) { for w in words { d[w, default: 0] += 1 } } }
extension Bag { func mapKeys<U>(_ f: (T) -> U) -> Bag<U> { var o = Bag<U>(); for (k, n) in d { o.d[f(k), default: 0] += n }; return o }; static func + (a: Self, b: Self) -> Self { Self(d: a.d.merging(b.d, uniquingKeysWith: +)) } }
extension Bag: Sequence { func makeIterator() -> Dictionary<T, Int>.Iterator { d.makeIterator() } }
extension Bag: ExpressibleByArrayLiteral { init(arrayLiteral e: T...) { self.init(); e.forEach { d[$0, default: 0] += 1 } } }
protocol Store<Key, Value> { associatedtype Key: Hashable; associatedtype Value = Int; associatedtype Keys: Sequence = [Key] where Keys.Element == Key; subscript(_ k: Key) -> Value? { get set }; var keys: Keys { get } }
extension Store { mutating func update(_ k: Key, _ f: (inout Value) -> Void) { if var v = self[k] { f(&v); self[k] = v } }; func all() -> [(Key, Value)] { keys.compactMap { k in self[k].map { (k, $0) } } } }
extension Store where Value: AdditiveArithmetic { func total() -> Value { all().reduce(.zero) { $0 + $1.1 } } }
struct Mem<K: Hashable>: Store { typealias Value = Double; var d: [K: Double] = [:]; subscript(_ k: K) -> Double? { get { d[k] } set { d[k] = newValue } }; var keys: [K] { Array(d.keys) } }
struct Log<Base: Store>: Store { var base: Base; var hits = 0; subscript(_ k: Base.Key) -> Base.Value? { get { base[k] } set { hits += 1; base[k] = newValue } }; var keys: Base.Keys { base.keys } }
func b1(_ s: some Store<String, Double>) -> Double { s.total() }
func b2(_ s: any Store<String, Double>) -> Int { s.all().count }
func b3<S: Store>(_ s: inout S, _ k: S.Key) where S.Value == Double { s.update(k) { $0 += 1 } }
func b4() -> Double { var l = Log(base: Mem<String>(d: ["a": 1])); b3(&l, "a"); l["b"] = 4; return b1(l) + Double(b2(l)) }
protocol Vis { associatedtype Out; mutating func leaf(_ n: Int) -> Out; mutating func node(_ a: Out, _ b: Out) -> Out }
indirect enum Tree { case leaf(Int), node(Tree, Tree); func accept<V: Vis>(_ v: inout V) -> V.Out { switch self { case .leaf(let n): return v.leaf(n); case .node(let l, let r): let a = l.accept(&v), b = r.accept(&v); return v.node(a, b) } } }
struct Sum: Vis { var visits = 0; mutating func leaf(_ n: Int) -> Int { visits += 1; return n }; mutating func node(_ a: Int, _ b: Int) -> Int { a + b } }
struct Show: Vis { func leaf(_ n: Int) -> String { "\(n)" }; func node(_ a: String, _ b: String) -> String { "(\(a) \(b))" } }
func b5(_ t: Tree) -> String { var s = Sum(), w = Show(); return "\(t.accept(&s)) \(t.accept(&w)) \(s.visits)" }
class Animal { class var kind: String { "animal" }; required init() { }; func clone() -> Self { type(of: self).init() }; static func make<A: Animal>(_: A.Type) -> [A] { [A(), A().clone()] } }
final class Dog: Animal { override class var kind: String { "dog" }; convenience init(name: String) { self.init(); self.name = name }; var name = "rex" }
func b6() -> [String] { let ds: [Dog] = Animal.make(Dog.self); return ds.map(\.name) + [Dog.kind, type(of: ds[0] as Animal).kind] }
func b7<each T>(_ x: repeat each T) { }
func b8(_ b: Bag<String>) -> [String] { let c: Bag = ["a", "b", "a"]; return (b + c).mapKeys(\.count).map { "\($0.key):\($0.value)" } + [Bag(words: "z").joined] }
func b9(_ x: Bag<Int>) -> Int { b4() > 1 ? x.reduce(0) { $0 + $1.value } : x.max { $0.value < $1.value }?.key ?? 0 }
