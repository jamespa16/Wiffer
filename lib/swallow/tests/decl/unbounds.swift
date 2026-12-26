enum E<T> { case x }; struct Outer<T> { enum Inner { case x }; enum GI<U> { case x } }
protocol P<A> { associatedtype A }; extension E: P { typealias A = T }
func a1(_ v: Any) { switch v { case E.x: (); default: () } }  // ! generic enum type 'unbounds.E' is ambiguous without explicit generic parameters when matching value of type 'Any'
func a2(_ v: Any) { switch v { case E<E>.x: (); default: () } }  // ! generic enum type 'unbounds.E<unbounds.E>' is ambiguous without explicit generic parameters when matching value of type 'Any'
func a3(_ v: Any) { if case E.x = v {} }  // ! generic enum type 'unbounds.E' is ambiguous without explicit generic parameters when matching value of type 'Any'
func a4(_ v: Any) { if case E<E>.x = v {} }  // ! generic enum type 'unbounds.E<unbounds.E>' is ambiguous without explicit generic parameters when matching value of type 'Any'
func a5(_ v: Any) { _ = { switch v { case E<E>.x: (); default: () } } }  // ! generic enum type 'unbounds.E<unbounds.E>' is ambiguous without explicit generic parameters when matching value of type 'Any'
func a6(_ v: any P<Int>) { switch v { case E<Int>.x: (); case E<E<Int>>.x: (); default: () } }  // ! pattern of type 'unbounds.E<unbounds.E<Swift.Int>>' cannot match 'any unbounds.P<Self.A == Swift.Int>'
func a7(_ v: any P<Int>) { if case E<E<Int>>.x = v {} }  // ! pattern of type 'unbounds.E<unbounds.E<Swift.Int>>' cannot match 'any unbounds.P<Self.A == Swift.Int>'
func a8(_ v: any P<Int>) { _ = { switch v { case E<E<Int>>.x: (); default: () } } }  // ! pattern of type 'unbounds.E<unbounds.E<Swift.Int>>' cannot match 'any unbounds.P<Self.A == Swift.Int>'
func a9(_ v: any P<Int>) { if case E.x = v {} }  // ! generic enum type 'unbounds.E' is ambiguous without explicit generic parameters when matching value of type 'any unbounds.P<Self.A == Swift.Int>'
func b1(_ v: Any) { switch v { case Outer.Inner.x: (); default: () } }  // ! generic enum type 'unbounds.Outer.Inner' is ambiguous without explicit generic parameters when matching value of type 'Any'
func b2(_ v: Any) { switch v { case Outer.GI<Int>.x: (); default: () } }  // ! generic enum type 'unbounds.Outer.GI<Swift.Int>' is ambiguous without explicit generic parameters when matching value of type 'Any'
func b3(_ v: Any) { switch v { case Outer<Int>.GI.x: (); default: () } }  // ! generic enum type 'unbounds.Outer.GI<Swift.Int>' is ambiguous without explicit generic parameters when matching value of type 'Any'
func b4(_ v: Any) { switch v { case Outer<Int>.GI<Int>.x: (); case Outer<Int>.Inner.x: (); default: () } }
func b5(_ v: Any) { if case Outer.GI<Int>.x = v {} }  // ! generic enum type 'unbounds.Outer.GI<Swift.Int>' is ambiguous without explicit generic parameters when matching value of type 'Any'
func b6(_ v: Any) { if case Outer<Int>.GI.x = v {} }  // ! generic enum type 'unbounds.Outer.GI<Swift.Int>' is ambiguous without explicit generic parameters when matching value of type 'Any'
func b7(_ v: Any) { if case Outer.Inner.x = v {} }  // ! generic enum type 'unbounds.Outer.Inner' is ambiguous without explicit generic parameters when matching value of type 'Any'
func b8(_ v: Outer<Int>.Inner) { switch v { case Outer.Inner.x: () } }  // ! generic enum type 'unbounds.Outer.Inner' is ambiguous without explicit generic parameters when matching value of type 'unbounds.Outer<Swift.Int>.Inner'
func b9(_ v: E<E<Int>>) { switch v { case E<E>.x: () } }  // ! generic enum type 'unbounds.E<unbounds.E>' is ambiguous without explicit generic parameters when matching value of type 'unbounds.E<unbounds.E<Swift.Int>>'
enum WH<T: Hashable> { case x }; struct NH {}
func c1(_ v: Any) { switch v { case WH<NH>.x: (); default: () } }  // ! type 'unbounds.NH' does not conform to protocol 'Hashable'
func c2(_ v: Any) { if case WH<NH>.x = v {} }  // ! type 'unbounds.NH' does not conform to protocol 'Hashable'
func c3(_ v: Any) { if case E<(a: Int, a: Int)>.x = v {} }  // ! cannot create a tuple with a duplicate element label
func c4(_ v: Any) { if case E<any (any P)>.x = v {} }  // ! redundant 'any' in type 'any (any P)'
func c5() { var (let y) = 42; _ = y }  // ! 'let' cannot appear nested inside another 'var' or 'let' pattern
func c6() { let (var z) = 42; _ = z }  // ! 'var' cannot appear nested inside another 'var' or 'let' pattern
func c7() { for (let x) in 0...3 { _ = x } }  // ! 'let' pattern cannot appear nested in an already immutable context
enum SP<T> { case x; func foo() { switch self { case Self<Int>.x: break; default: break } } }  // ! cannot specialize 'Self'
func c8(_ e: any Error) { do { throw e } catch E<Int>.x { } catch {} }  // ! pattern of type 'unbounds.E<Swift.Int>' cannot match 'Swift.Error'
func c9() { do { throw NHE() } catch Tw.p(1) { } catch {} }  // ! pattern of type 'unbounds.Tw' cannot match 'Swift.Error'
struct NHE: Error {}; enum Tw { case p(Int) }
func d1() { do { throw NHE() } catch NHE() { } catch {} }  // ! expression pattern of type 'unbounds.NHE' cannot match values of type 'Swift.Error'
func d2(_ a: any Error) { do { throw NHE() } catch a { } catch {} }  // ! expression pattern of type 'Swift.Error' cannot match values of type 'Swift.Error'
func d3(_ i: Int) { switch i {} }  // ! 'switch' statement body must have at least one 'case' or 'default' block; do you want to add a default case?
func d4(_ i: Int) { switch i { case { 1 }: break; default: break } }  // ! expression pattern of type '() -> Swift.Int' cannot match values of type 'Swift.Int'
class Z { init(a: Int) {}; convenience init() { let _: () -> Z = self.init; self.init(a: 1) } }  // ! cannot reference 'self.init' initializer delegation as function value
class Z2 { init(a: Int) {}; convenience init() { let _ = self.init(a:); self.init(a: 1) } }  // ! cannot reference 'self.init(a:)' initializer delegation as function value
struct Z6 { init() {}; init(x: Int) { let _: () -> Z6 = self.init; self.init() } }  // ! cannot reference 'self.init' initializer delegation as function value
func d5() { let _: (_ x: Int, _ y: Int) -> Int = { (a x, b y) in x + y } }  // ! closure cannot have keyword arguments | closure cannot have keyword arguments
class V1 { func foo() {} }
func d6(_ v: V1) { let f = { [v, weak v] in }; _ = f }  // ! invalid redeclaration of 'v'
func d7() { ; }  // ! standalone ';' statements are not allowed
protocol Hs { static var pal: Self { get }; static func sf() }
func d8<T: Hs>(_ t: T) {}
func d9(_ h: (any Hs)?) {}
func e1() { d9(.pal) }  // ! no way to call this with arguments of type (_)
func e2() { d8(.pal) }  // ! no way to call this with arguments of type (_)
@available(*, unavailable) extension NH: P { typealias A = Int }
func e3() -> any P { NH() }
func e4() -> some P { NH() }  // ! conformance of 'unbounds.NH' to 'P' is unavailable
func e5() -> [AnyHashable: Int] { ["x": 1] }  // ! 'AnyHashable' is unavailable | conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable | conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable
