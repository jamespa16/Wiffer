struct G<T>: Hashable { var a = 1 }
struct G1<T: Hashable>: Hashable { var a: T }
struct G2<T> { enum E { case a, b }; struct F: Hashable { var x = 1 }; struct H<U: Hashable>: Hashable { var u: U }; enum I: Int { case a = 1, b }; enum J: Hashable { case a(Int), b } }
struct G3<T>: Comparable { var a = 1; static func < (_ l: G3, _ r: G3) -> Bool { l.a < r.a } }
enum G4<T: Comparable> { case a, b }
extension G4 { enum K { case a, b } }
struct G5<T>: Collection { var startIndex: Int { 0 }; var endIndex: Int { 1 }; func index(after i: Int) -> Int { i + 1 }; subscript(_ i: Int) -> Int { i } }
protocol P1 { func a() }; protocol P2: P1 { func b() }; protocol P3: P2 { associatedtype A: P1; var x: A { get } }
struct G6<T>: P2 { func a() {}; func b() {}; struct N: P2 { func a() {}; func b() {} } }
struct G7<T>: P3 { func a() {}; func b() {}; var x: G6<T> { G6<T>() }; struct N: P3 { func a() {}; func b() {}; var x: G6<T>.N { G6<T>.N() } } }
final class C1<T> { enum S { case a, b }; struct M: P2 { func a() {}; func b() {} }
 init(_ x: Int) throws { _ = x }; init(b: Bool) throws(ER) { if b { throw ER.a } } ; init?(c: Bool) throws(ER) { if c { throw ER.a }; return nil } }
enum ER: Error { case a, b(String) }
final class C2 { let x: Int; init(_ x: Int) throws(ER) { if x == 1 { throw ER.a }; self.x = x }; init(b: Bool) throws { x = 1 } }
class C3 { let x: String; init(_ x: Int) throws(ER) { if x == 1 { throw ER.a }; self.x = "" } }
class C4: C3 { let y = 1; override init(_ x: Int) throws(ER) { try super.init(x) }; convenience init() throws(ER) { try self.init(1) } }
