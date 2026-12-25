struct SwiftType<T> { init(_: T) {} }
struct Pair<T1, T2> { init(typeOf: T1, type2: SwiftType<T2>.Type) {}; mutating func same() where T1 == T2 {} }
protocol Q {}
func g<T>(_ t: T) -> T.Type { T.self }
struct G<T> { var t: T; func m() -> T.Type { T.self }; typealias M = T.Type }
func t1(_ e: any Q) { var t = Pair(typeOf: g(e), type2: SwiftType<(any Q).Type>.self); t.same() }
func t2(_ e: G<any Q>) { var t = Pair(typeOf: e.m(), type2: SwiftType<(any Q).Type>.self); t.same() }
func t3(_ e: G<any Q>.M) { var t = Pair(typeOf: e, type2: SwiftType<(any Q).Type>.self); t.same() }
protocol R { associatedtype A; func a() -> A.Type }
func t4<T: R>(_ e: T) where T.A == any Q { var t = Pair(typeOf: e.a(), type2: SwiftType<(any Q).Type>.self); t.same() }
extension R where A == any Q { func b() { var t = Pair(typeOf: a(), type2: SwiftType<(any Q).Type>.self); t.same() } }
struct RI: R { func a() -> (any Q).Type { (any Q).self } }
protocol R2: R where A == any Q { func c() -> A.Type }
func t5<T: R2>(_ e: T) { var t = Pair(typeOf: e.c(), type2: SwiftType<(any Q).Type>.self); t.same() }
