struct SwiftType<T> { init(_: T) {} }
struct Pair<T1, T2> { init(typeOf: T1, type2: SwiftType<T2>.Type) {}; mutating func same() where T1 == T2 {} }
struct Struct<T> { class Nested {} }
class Class<T> {}
protocol P1 { associatedtype A where A == any P1; func m(_: A.Type); func n(_: A) -> A; var p: A.Type { get } }
protocol P2 { associatedtype A where A == Bool; func m(_: Struct<A>) -> Struct<A>; func f(_: () -> A); func c() -> Class<Struct<A>.Nested> }
protocol P3 { associatedtype A where A == Bool; func c() -> any Class<Struct<A>.Nested> & P3 }
protocol P4 { associatedtype A5 where A5 == Bool; associatedtype A7 where A7 == A8.A5; associatedtype A8: P4; func m(_: A7); func k() -> Struct<A7>; func n() -> any Class<Struct<A7>.Nested> & P4 }
func t1(_ e: any P1) { var t = Pair(typeOf: e.m, type2: SwiftType<((any P1).Type) -> ()>.self); t.same() }
func t2(_ e: any P1) { var t = Pair(typeOf: e.n, type2: SwiftType<(any P1) -> any P1>.self); t.same() }
func t3(_ e: any P1) { var t = Pair(typeOf: e.p, type2: SwiftType<(any P1).Type>.self); t.same() }
func t4(_ e: any P2) { var t = Pair(typeOf: e.m, type2: SwiftType<(Struct<Bool>) -> Struct<Bool>>.self); t.same() }
func t5(_ e: any P2) { var t = Pair(typeOf: e.f, type2: SwiftType<(() -> Bool) -> ()>.self); t.same() }
func t6(_ e: any P2) { var t = Pair(typeOf: e.c, type2: SwiftType<() -> Class<Struct<Bool>.Nested>>.self); t.same() }
func t7(_ e: any P3) { var t = Pair(typeOf: e.c, type2: SwiftType<() -> any Class<Struct<Bool>.Nested> & P3>.self); t.same() }
func t8(_ e: any P4) { var t = Pair(typeOf: e.m, type2: SwiftType<(Bool) -> ()>.self); t.same() }
func t9(_ e: any P4) { var t = Pair(typeOf: e.k, type2: SwiftType<() -> Struct<Bool>>.self); t.same() }
func u1(_ e: any P4) { var t = Pair(typeOf: e.n, type2: SwiftType<() -> any Class<Struct<Bool>.Nested> & P4>.self); t.same() }
