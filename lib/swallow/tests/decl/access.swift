let _: Int = 3  // ! global variable declaration does not bind any variables
var _ = 4  // ! global variable declaration does not bind any variables
let (_, _) = (1, 2)  // ! global variable declaration does not bind any variables
let (a4, _) = (1, 2)
let g5: Int  // ! global 'let' declaration requires an initializer expression or an explicitly stated getter
var g6: Int  // ! global 'var' declaration requires an initializer expression or an explicitly stated getter
var g7: Int?
let g8: Int?  // ! global 'let' declaration requires an initializer expression or an explicitly stated getter
struct S9 { let _: Int = 3 }  // ! property declaration does not bind any variables
struct S10 { var _ = 1 }  // ! property declaration does not bind any variables
func f11() { let _: Int = 3; let _ = 4 }
private struct Pr {}
struct In {}
public func f14() throws(E15) {}  // ! function cannot be declared public because its thrown error uses an internal type
struct E15: Error {}
public func f16(_ a: In) {}  // ! function cannot be declared public because its parameter uses an internal type
public func f17() -> In { In() }  // ! function cannot be declared public because its result uses an internal type
func f18(_ a: Pr) {}  // ! function must be declared private or fileprivate because its parameter uses a fileprivate type
func f19<T: PP20>(_ t: T) {}  // ! function must be declared private or fileprivate because its generic parameter uses a fileprivate type
private protocol PP20 {}
struct S21<T: PP20> {}  // ! struct must be declared private or fileprivate because its generic parameter uses a fileprivate type
struct S22 { init(_ p: Pr) {} }  // ! initializer must be declared fileprivate because its parameter uses a fileprivate type
struct S23 { subscript(p: Pr) -> Int { 1 } }  // ! subscript must be declared fileprivate because its index uses a fileprivate type
struct S24 { var p: Pr = Pr() }  // ! property must be declared fileprivate because its type uses a fileprivate type
struct S25 { private var p: Pr = Pr() }
public struct S26 { public init(_ i: In) {} }  // ! initializer cannot be declared public because its parameter uses an internal type
enum E27 { case a(Pr) }  // ! enum case must be declared fileprivate because its associated value uses a fileprivate type
typealias T28 = Pr  // ! type alias must be declared private or fileprivate because its underlying type uses a fileprivate type
class C29: Pr30 {}  // ! class must be declared private or fileprivate because its superclass uses a fileprivate type
private class Pr30 {}
protocol P31: PP20 {}  // ! protocol must be declared private or fileprivate because it refines a fileprivate type
enum E32: PrR { case a }  // ! enum must be declared private or fileprivate because its raw type uses a fileprivate type
private struct PrR: ExpressibleByIntegerLiteral, Equatable { init(integerLiteral: Int) {} }
extension Pr { func x() {} }
protocol P35 { associatedtype A: PP20 }  // ! associated type cannot be declared internal because its requirement uses a fileprivate type
protocol P36 { associatedtype A = Pr }  // ! associated type cannot be declared internal because its default definition uses a fileprivate type
protocol P37 { func f(_ p: Pr) }  // ! method cannot be declared internal because its parameter uses a fileprivate type
var v38: Pr = Pr()  // ! variable must be declared private or fileprivate because its type uses a fileprivate type
let v39 = Pr()  // ! constant must be declared private or fileprivate because its type uses a fileprivate type
struct S40 { let v = Pr() }  // ! property must be declared fileprivate because its type uses a fileprivate type
public var v41: In = In()  // ! variable cannot be declared public because its type uses an internal type
public let v42 = In()  // ! constant cannot be declared public because its type uses an internal type
