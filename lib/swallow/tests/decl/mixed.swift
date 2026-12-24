enum Bad: Error { case x }
class A0 {}
class B0: A0 {}
class M1 { func h() -> A0 { A0() }; func k(_: B0) {} }
class M2: M1 { override func h() -> B0 { B0() }; override func h() -> A0 { A0() } }  // ! 'h()' has already been overridden
class M3: M1 { override func k(_: A0) {}; override func k(_: B0) {} }  // ! 'k(_:)' has already been overridden
class M4 { func collect(x: Int...) {} }
class M5: M4 { override func collect(x: [Int]) {} }  // ! 'collect(x:)' does not override any member of its superclass
class M6 { var holes: Int { 1 }; subscript(i: Int) -> Int { 1 } ; func f() {} }
class M7: M6 { override var holes: Int { get throws { 1 } } }  // ! cannot override non-throwing property 'holes' with a throwing one
class M8: M6 { override subscript(i: Int) -> Int { get throws { 1 } } }  // ! cannot override non-throwing property 'subscript' with a throwing one
class M9: M6 { override func f() throws {} }  // ! cannot override non-throwing 'f()' with a throwing one
class R1 { required init(s: Int) {} }
class R2: R1 { init(t: Int) { super.init(s: t) } }  // ! 'required' initializer 'init(s:)' must be provided by a subclass
class R3: R1 { var x: Int; init(t: Int) { x = 1; super.init(s: t) } }  // ! 'required' initializer 'init(s:)' must be provided by a subclass
class R4: R1 { let x = 1 }  // ? 'required' initializer 'init(s:)' must be provided by subclass of 'R1'
class I1 { var a = 1; convenience init() { self.init() } }  // ? invalid redeclaration of synthesized 'init()'
struct I2 { var foo: Int }
extension I2 { init(foo: Int) { self.foo = foo } }  // ? invalid redeclaration of synthesized memberwise 'init(foo:)'
struct I3 { var foo = 1 }
extension I3 { init() { self.foo = 2 } }  // ! invalid redeclaration of synthesized 'init()'
extension I3 { init(foo: Int) { self.foo = foo } }  // ? invalid redeclaration of synthesized memberwise 'init(foo:)'
func t1() throws(any Hashable & Error) {}  // ! thrown type 'Swift.Error & Swift.Hashable' does not conform to the 'Error' protocol
func t2() throws(Int) {}  // ! thrown type 'Swift.Int' does not conform to the 'Error' protocol
func t3(_ f: () throws(Int) -> Void) {}  // ! thrown type 'Swift.Int' does not conform to the 'Error' protocol
func t4<T: Error>() throws(T) {}  // ! generic parameter 'T' is not used in function signature
func t5() { let f: () throws(Int) -> Void = {}; _ = f }  // ! thrown type 'Swift.Int' does not conform to the 'Error' protocol
infix operator +++
func +++ (lhs lhs: Int, x: Int) -> Int { lhs }  // ! operator cannot have keyword arguments
func +++ (lhs: Int, rhs x: Int) -> Int { lhs }  // ! operator cannot have keyword arguments
enum E1: String { case x = #file }  // ! raw value for enum case must be a literal
enum E2: Int { case x = 1 + 1 }  // ! raw value for enum case must be a literal
enum E3: Int { case x = 1, y = 1 }  // ! raw value for enum case is not unique
enum E4: Int { case x = "a" }  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Int'
enum E5: Double { case x = 1.5, y }  // ! enum case must declare a raw value when the preceding raw value is not an integer
enum E6: Int { case x = -1, y, z = 0 }  // ! raw value for enum case is not unique
enum E7: String { case x, y = "x" }  // ! raw value for enum case is not unique
enum E8: Character { case x }  // ! cannot convert value of type 'Swift.Int' to specified type 'Swift.Character'
enum E9: Int { case x(Int) }  // ! enum with raw type cannot have cases with arguments
protocol W1 { func foo(_ i: Int, x: Int) }
struct W2: W1 { func foo(_ i: Int, _ x: Int) {} }  // ! type 'mixed.W2' does not conform to protocol 'W1': nothing witnesses 'foo(_:x:)'
struct W3: W1 { func foo(_ i: Int, y: Int) {} }  // ! type 'mixed.W3' does not conform to protocol 'W1': nothing witnesses 'foo(_:x:)'
struct W4: W1 { func foo(i: Int, x: Int) {} }  // ! type 'mixed.W4' does not conform to protocol 'W1': nothing witnesses 'foo(_:x:)'
protocol W5 { static func bar(f: Int) -> Self }
enum W6: W5 { case bar(_ f: Int) }  // ! type 'mixed.W6' does not conform to protocol 'W5': nothing witnesses 'bar(f:)'
enum W7: W5 { case bar(Int) }  // ! type 'mixed.W7' does not conform to protocol 'W5': nothing witnesses 'bar(f:)'
enum W8: W5 { case bar(f: Int) }
protocol PT { associatedtype T }
class CT: PT { typealias T = CT }
protocol Q1 { func foo<T: PT>(_: T, _: Self) where T.T == Self }
class C1: Q1 { func foo<T: PT>(_: T, _: C1) where T.T == C1 {} }  // ! method 'foo(_:_:)' in non-final class 'C1' cannot be used to satisfy requirement 'foo(_:_:)' (in protocol 'Q1') due to same-type requirement involving 'Self'
struct Un {}
infix operator %%%
protocol P3 { static func %%% (l: P3, r: Un) -> Un }  // ! member operator '%%%' must have at least one argument of type 'P3'
extension P3 { static func +++ (l: Un, r: Un) -> Un { l } }  // ! member operator '+++' must have at least one argument of type 'P3'
struct P4 { static func %%% (l: Un, r: Un) -> Un { l } }  // ! member operator '%%%' must have at least one argument of type 'P4'
protocol T1 { associatedtype `Type` }
struct T2 { struct `Protocol` {} }
struct T3 { enum `Type` {} }
protocol InternalP {}
public struct G1<T> { public init() {} }
extension G1 where T: InternalP { public func no() {} }  // ! cannot declare a public member in an extension with internal requirements
public extension G1 where T: InternalP { func no2() {} }  // ! extension cannot be declared public because its generic requirement uses an internal type
protocol Z1 { associatedtype Z = Z }  // ! associated type 'Z' references itself
protocol Z2 { associatedtype Z = Self.Z }  // ! associated type 'Z' references itself
protocol Con { associatedtype El }
extension Con where El == Int { typealias Content = String }
extension Con where El == String { func use() -> Content { "" } }  // ! 'Con' requires the types 'A.El' and 'Swift.Int' be equivalent
struct Sub { subscript(x: Int) -> Int { x } }
func s1() { _ = Sub().subscript(1) }  // ! value of type 'mixed.Sub' has no member 'subscript'
struct Init2 { var a: Int; var b: Int = 2; private var c = 3 }
func i2() { _ = Init2(a: 1, b: 2, c: 3) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int)
func l1(_ s: Sub) { _ = s[x: 1] }  // ! no subscript of 'mixed.Sub' takes arguments of type (Swift.Int)
func l2(_ a: Int, b: Int) {}
func l3() { l2(1, 2) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
func l4() { l2(1, c: 2) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
func l5() { l2(1, b: 2, c: 3) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int)
func l6() { l2(b: 2, 1) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
func th1() { try t2x() }  // ! errors thrown from here are not handled
func t2x() throws {}
func th2() { t2x() }  // ! call can throw but is not marked with 'try'
func th3() { do { try t2x() } catch Bad.x {} }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func th4(_ f: () throws -> Void) rethrows { try t2x() }  // ! call can throw, but the error is not handled; a function declared 'rethrows' may only throw if its parameter does
func th5(_ f: () throws -> Void) rethrows { throw Bad.x }  // ! a function declared 'rethrows' may only throw if its parameter does
func th6(_ f: () throws -> Void) rethrows { do { try f() } catch { throw error } }
func th7(_ f: () throws -> Void) rethrows { do { try f() } catch { throw Bad.x } }
func th8(_ f: () throws -> Void) rethrows { let g = f; try g() }  // ! call can throw, but the error is not handled; a function declared 'rethrows' may only throw if its parameter does
func th9() { var x: Int { get throws { 1 } }; _ = x }  // ! property access can throw but is not marked with 'try'
struct Fx { var p: Int { get throws { 1 } }; subscript(i: Int) -> Int { get throws { i } } }
func fx1(_ f: Fx) { _ = f.p }  // ! property access can throw but is not marked with 'try'
func fx2(_ f: Fx) { _ = f[1] }  // ! property access can throw but is not marked with 'try'
func fx3(_ f: Fx) throws { _ = f.p }  // ! property access can throw but is not marked with 'try'
func fx4(_ f: Fx) { let s = "\(f.p)"; _ = s }  // ! cannot declare entity named '$interpolation'; the '$' prefix is reserved for implicitly-synthesized declarations
func ty1() throws(Bad) { throw 1 }  // ! cannot convert value of type 'Swift.Int' to thrown error type 'mixed.Bad'
func ty2() throws(Bad) { try t2x() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'mixed.Bad'
func ty3() throws(Bad) { do { throw Bad.x } catch { let e: Int = error; _ = e } }  // ! cannot convert value of type 'mixed.Bad' to specified type 'Swift.Int'
