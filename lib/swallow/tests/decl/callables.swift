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
