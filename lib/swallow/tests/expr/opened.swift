// What is in an existential, opened for generic functions, and its associated types.
protocol Box<E> { associatedtype E; associatedtype I: Seq where I.E == E; var e: E { get }; var i: I { get }; func put(_ x: E) -> Bool; func map<U>(_ f: (E) -> U) -> U; static func make() -> Self; var opt: E? { get }; func pair() -> (E, Int) }
protocol Seq<E> { associatedtype E: Equatable; func first() -> E?; var all: [E] { get } }
struct A1: Seq { func first() -> Int? { 1 }; var all: [Int] { [] } }
struct B1: Box { var e: Int { 1 }; var i: A1 { A1() }; func put(_ x: Int) -> Bool { true }; func map<U>(_ f: (Int) -> U) -> U { f(1) }; static func make() -> B1 { B1() }; var opt: Int? { nil }; func pair() -> (Int, Int) { (1, 1) } }
func use<T: Box>(_ x: T) -> T.E { x.e }
func use2<T: Box>(_ x: T, _ y: T.E) -> T.I { x.i }
func use3<T: Box>(_ x: T, _ f: (T) -> T.E) -> [T.E] { [f(x)] }
func use4<T: Box>(_ x: T, with f: (T.I) -> Bool) -> (T.E, T.I)? { nil }
func use5<T: Box, U>(_ x: T, _ f: (T.E, T.I.E) -> U) -> U { f(x.e, x.e) }
func use6<T: Seq>(_ x: T) -> [T.E] { x.all }
func use7<T: Seq>(_ x: T?) -> T.E? { nil }
func use8<T: Box>(_ x: T.Type) -> T.E { x.make().e }
func use9<T: Box>(_ x: inout T, _ v: T.E) { }
func t1(_ b: any Box<Int>) { let x = use(b); let y: Int = use(b) + 1; let z = use2(b, 3); let w = use2(b, 3).all.count; _ = (x, y, z, w) }
func t2(_ b: any Box<Int>) { let x = use3(b) { $0.e }; let y = use3(b) { p in p.e + 1 }; let z = use4(b) { $0.first() == 3 }; _ = (x, y, z) }
func t3(_ b: any Box<Int>) -> String { use5(b) { "\($0 + $1)" } + use5(b) { x, y in String(x * y) } }
func t4(_ b: any Box<Int>) { let i = b.i; let f = b.i.first(); let g = b.i.all.map { $0 + 1 }; let h = use6(b.i).count; let j = use6(b.i); _ = (i, f, g, h, j) }
func t5(_ b: any Box<Int>) -> Int? { let k = b.put(4) ? b.opt : nil; let (p, q) = b.pair(); return k ?? (p + q) }
func t6(_ b: any Box<Int>) -> [Int] { b.map { [$0, $0 + 1] } + b.map { x in let y = x * 2; return [y] } }
func t7(_ b: any Box) { let e = b.e; let o = b.opt; let i = b.i; let p = b.pair(); _ = (e, o, i, p); _ = use(b) }
func t8(_ b: inout any Box<Int>, _ m: any Box<Int>.Type) { use9(&b, 3); _ = use8(m); _ = m.make().e + 1; _ = type(of: b).make() }
func t9(_ b: [any Box<Int>], _ d: [String: any Box<String>]) -> Int { b.map { use($0) }.count + b.filter { $0.e > 1 }.map(\.e).count }
func t10(_ b: (any Box<Int>)?) -> Int { guard let b else { return b?.e ?? 0 }; if let x = b as? B1 { return x.e }; switch b { case let c as B1: return c.e; case is any Seq: return 1; default: return b.i.first() ?? 0 } }
func t11(_ b: any Box<Int>, _ s: any Seq<Int>) -> Bool { s.first() == b.e && b.i.all.contains(3) && s.all.first == b.opt && use7(s) == nil }
func t12(_ b: any Box<Int> & Seq<Int>) -> Int { b.e + (b.first() ?? 0) + use(b) + use6(b).count }
struct H { var b: any Box<Int>; lazy var c: Int = b.e; var d: Int { use(b) }; mutating func f() { b = B1(); use9(&b, d); b = B1.make() } }
extension Box { func all2() -> [E] { [e] }; func same<B: Box>(_ o: B) -> Bool where B.E == E, E: Equatable { o.e == e }; static func + (a: Self, b: E) -> E { b } }
func t13(_ b: any Box<Int>, _ c: any Box<Int>) -> Bool { let x = b.all2(); let y = b.all2().map { $0 + 1 }; _ = (x, y); return b.same(B1()) }
func t14(_ b: any Box<[Int]>) -> Int { b.e.count + b.e[0] + (b.opt?.first ?? 1) + b.map { $0.reduce(0, +) } + use5(b) { $0.count + $1.count } }
