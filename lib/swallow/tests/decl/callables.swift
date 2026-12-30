class Th { required init() {} }
class M {
    func sp<T: Th>(_ type: T.Type = Th.self) -> T { type.init() }
    func sq<T: Th>(_ type: T.Type) -> T { type.init() }
}
func a1(_ m: M) { let x = m.sp(); _ = x }
func sr<T: Th>(_ t: T = Th()) -> T { t }
func ss<T: Collection>(_ t: T = [1]) -> T { t }
func st<T: Collection>(_ t: T.Type = [Int].self) {}
func a2() { _ = sr(); _ = ss(); st() }
enum O { case a }
struct Al {
    mutating func callAsFunction(_ c: some Collection<O>) -> [Int: O] { [:] }
}
struct Am { func callAsFunction(_ c: some Collection<O>) -> [Int: O] { [:] }; func f(_ c: some Collection<O>) {} }
struct An { mutating func callAsFunction(_ c: some Collection) -> [Int: O] { [:] } }
struct Ao { mutating func callAsFunction<T>(_ c: T) -> [Int: O] { [:] } }
struct Ap { mutating func callAsFunction(_ c: [O]) -> [Int: O] { [:] } }
func b1() { var a = Al(); let x = a([O.a]); _ = x }
func b2() { let a = Am(); let x = a([O.a]); _ = x; a.f([.a]) }
func b3() { var a = An(); let x = a([O.a]); _ = x }
func b4() { var a = Ao(); let x = a([O.a]); _ = x }
func b5() { var a = Ap(); let x = a([O.a]); _ = x }
func b6(_ o: [O]) { var a = Al(); let x = a(o); _ = x }
func b7(_ o: [O]) { var a = Al(), b = 1; let x = a(o); _ = x; b += 1 }
struct Aq { let l: Int; var free: [Int]; init(l: Int) { self.l = l; free = [] }; mutating func callAsFunction(_ c: some Collection<O>) -> [Int: O] { [:] } }
func b8(_ o: [O]) { var a = Aq(l: 3), b = 1; let x = a(o); _ = x; b += 1 }

// `S() { }` as `S().callAsFunction { }`, and what is wrong with it.
struct CaS { var n = 0; init() { }; init(_ n: Int) { self.n = n }; func callAsFunction(_ f: () -> Int) -> Int { f() + n } }
struct CaN { init() { } }
func ca1() { let a = CaS.init(2) { 5 }; _ = a }  // ! no way to call this with arguments of type (Swift.Int, () -> Swift.Int)
func ca2() { let a = CaN() { 1 }; _ = a }  // ! no way to call this with arguments of type (() -> Swift.Int)
func ca3() { let a = CaS(1, 2) { 1 }; _ = a }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int, () -> Swift.Int)
func ca4() { let a = CaS("a") { 1 }; _ = a }  // ! no way to call this with arguments of type (Swift.String, () -> Swift.Int)
func ca5() { let a = CaS() { "a" }; _ = a }  // ! no way to call this with arguments of type (() -> Swift.String)
func ca6() { let a = CaS() { 1 } g: { 2 }; _ = a }  // ! no way to call this with arguments of type (() -> Swift.Int, () -> Swift.Int)
func ca7() { let a = CaS() { x in 1 }; _ = a }  // ! no way to call this with arguments of type ((_) -> Swift.Int)
func ep1(_ s: Int8) { if case s = 1 { } }  // ! expression pattern of type 'Swift.Int8' cannot match values of type 'Swift.Int'
func ep2(_ s: [Int]) { if case s = [] { } }  // ! empty collection literal requires an explicit type | expression pattern of type '[Swift.Int]' cannot match values of type '[Any]'
func ep3(_ s: UInt8) { guard case s = 1 else { return } }  // ! expression pattern of type 'Swift.UInt8' cannot match values of type 'Swift.Int'
func ep4(_ s: UInt8) { while case s = 2 { } }  // ! expression pattern of type 'Swift.UInt8' cannot match values of type 'Swift.Int'
func ep5() { let c = { let w: some Equatable = 1; _ = w == w }; c() }  // ! a 'some' type for a variable in a closure is not supported
func ep6() { [1].forEach { let w: some Collection<Int> = [$0]; _ = w.count } }  // ! a 'some' type for a variable in a closure is not supported
