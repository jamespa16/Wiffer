struct Err: Error {}
enum My: Error { case fail, other }
enum Ho: Error { case dog, forgot }
struct GE<T>: Error {}
func a2(_ fn: () throws -> Int) rethrows -> Int { do { return try fn() } catch { throw error } }
func a3(_ x: Bool) -> Int { let y = if x { 1 } else { print(2) }; return y }  // ! branches have mismatching types
func a4(_ x: Bool) -> Int { let y = if x { 1 } else { do { 2 } }; return y }  // ! non-expression branch of 'if' expression may only end with a 'throw'
func bar<T>(_ f: () -> T) {}
func a5() { bar { return if .random() { 0 } else { "" } } }  // ! this expression has no valid type
func a6() { bar { return if .random() { () } else { 0 } } }  // ! this expression has no valid type
func a7() { bar { return if .random() { if .random() { 0 } else { [0] } } else { [1] } } }  // ! this expression has no valid type
func a8() { let _: () throws(Never) -> Void = { throw My.fail } }  // ! cannot convert value of type '() throws -> ()' to specified type '() -> ()'
func th() throws(My) {}
func a9() throws(Ho) { try th() }  // ! thrown expression type 'leftovers2.My' cannot be converted to error type 'leftovers2.Ho'
func b1(_ c: Bool) throws(Ho) { do { if c { throw .dog } else { try th() } } catch let e as Never { throw .forgot } }  // ! cannot convert value of type '<<error type>>' to thrown error type 'Swift.Error'
func ge() throws(GE<Int>) {}
func b2() throws(GE<String>) { try ge() }  // ! thrown expression type 'leftovers2.GE<Swift.Int>' cannot be converted to error type 'leftovers2.GE<Swift.String>'
func b3() throws(GE<String>) { throw GE<Int>() }  // ! cannot convert value of type 'leftovers2.GE<Swift.Int>' to thrown error type 'leftovers2.GE<Swift.String>'
func gi() throws -> Int { 0 }
func ta<E: Error>(_ f: @autoclosure () throws(E) -> Int, _ e: E.Type) {}
func tm(_ f: @autoclosure () throws(My) -> Int) {}
func tn(_ f: @autoclosure () throws(Never) -> Int) {}
func b4() { tm(try gi()) }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'leftovers2.My'
func b5() { tn(try gi()) }  // ! call can throw, but it is executed in a non-throwing autoclosure
func b6() throws(Never) { throw My.fail }  // ! errors thrown from here are not handled
func b7() throws(Never) { try th() }  // ! thrown expression type 'leftovers2.My' cannot be converted to error type 'Swift.Never'
protocol Ex { }
extension Ex { mutating func mm() {}; var mg: Int { mutating get { 1 } set {} }; var np: Int { get { 1 } nonmutating set {} } }
class Ce: Ex {}
class Sc: Ce {}
func c1(_ c: Ce) { c.mm() }  // ! cannot use mutating member on immutable value: 'c' is a 'let' constant
func c2(_ c: Ce) { _ = c.mg }  // ! value of type 'leftovers2.Ce' has no member 'mg'
func c3(_ c: Sc) { _ = c.mg }  // ! value of type 'leftovers2.Sc' has no member 'mg'
func c4(_ c: Sc) { c.mg = 1 }  // ! value of type 'leftovers2.Sc' has no member 'mg'
func c5(_ c: Sc) { c.np = 1 }
func c6() { var c = Ce(); c.mm(); _ = c.mg; c.mg = 2 }
protocol P4<A> { associatedtype A }; protocol PP4<A>: P4 {}
func d1(_ a: (any P4<Int>).Type) { var _: any P4<Int>.Type = a }  // ! cannot convert value of type '(any leftovers2.P4<Self.A == Swift.Int>).Type' to specified type 'any leftovers2.P4<Self.A == Swift.Int>.Type'
func d2(_ a: any P4<Int>.Type) { var _: (any P4<Int>).Type = a }  // ! cannot convert value of type 'any leftovers2.P4<Self.A == Swift.Int>.Type' to specified type '(any leftovers2.P4<Self.A == Swift.Int>).Type'
func d3(_ a: (any PP4<Int>).Type) { var _: (any P4<Int>).Type = a }  // ! cannot convert value of type '(any leftovers2.PP4<Self.A == Swift.Int>).Type' to specified type '(any leftovers2.P4<Self.A == Swift.Int>).Type'
func d4(_ a: any PP4<Int>.Type) { var _: any P4<Int>.Type = a }
protocol Ps { func bar(_ x: Int); mutating func mut(); static func tum() }
func d5(_ p: any Ps.Type) { _ = p.bar }  // ! value of type 'leftovers2.Ps.Type' has no member 'bar'
func d6(_ p: any Ps.Type) { _ = p.mut }  // ! value of type 'leftovers2.Ps.Type' has no member 'mut'
func d7(_ p: any Ps.Type) { let _: () -> () = p.tum }
class Z { convenience init(a: Int) { let _: () -> Z = self.init }; init() {} }  // ! cannot reference 'self.init' initializer delegation as function value
struct Zs { init(a: Int) { self.init(); let _ = self.init }; init() {} }  // ! cannot reference 'self.init' initializer delegation as function value
class Zc { convenience init(a: Int) { self.init(); let _: Zc = self.init() }; init() {} }  // ! cannot convert value of type '()' to specified type 'leftovers2.Zc' | initializer delegation ('self.init') cannot be nested in another expression
enum Fo { case foo, bar }
func e1(_ a: Fo) { switch a { case .foo: break; case .bar where 1 != 100: break } }  // ! switch must be exhaustive: add missing case '.bar'
func e2(_ a: Fo) { switch a { case .foo, .bar where 1 != 100: break } }  // ! switch must be exhaustive: add missing case '.bar'
func e3(_ a: Fo) { switch a { case .foo where 1 != 100, .bar where 1 != 100: break } }  // ! switch must be exhaustive: add missing case '_'
func e4(_ a: Int?) { switch a { case .some(42): break; case nil: break } }  // ! switch must be exhaustive: add missing case '.some(_)'
func e5(_ a: Fo) { switch a { } }  // ! 'switch' statement body must have at least one 'case' or 'default' block; do you want to add a default case?
enum En<T> { case x, y(T) }
struct Ou<T> { enum Inn { case x }; enum Gi<U> { case x } }
func f1(_ p: Int) { if case En<En<Int>>.x = p {} }  // ! pattern of type 'leftovers2.En<leftovers2.En<Swift.Int>>' cannot match 'Swift.Int'
func f2(_ p: Int) { switch p { case En.x: (); default: () } }  // ! pattern of type 'leftovers2.En' cannot match 'Swift.Int'
func f3(_ p: Int) { if case Ou.Inn.x = p {} }  // ! pattern of type 'leftovers2.Ou.Inn' cannot match 'Swift.Int'
func f4(_ f: Float) { if case f = 0 {} }  // ! expression pattern of type 'Swift.Float' cannot match values of type 'Swift.Int'
func f5(_ f: Int) { switch f { case { }: break; default: break } }  // ! expression pattern of type '() -> ()' cannot match values of type 'Swift.Int'
func f6(_ p: Ou<Int>.Inn) { if case Ou.Inn.x = p {}; switch p { case Ou.Inn.x: () } }  // ! generic enum type 'leftovers2.Ou.Inn' is ambiguous without explicit generic parameters when matching value of type 'leftovers2.Ou<Swift.Int>.Inn' | generic enum type 'leftovers2.Ou.Inn' is ambiguous without explicit generic parameters when matching value of type 'leftovers2.Ou<Swift.Int>.Inn'
func f7(_ p: Ou<Int>.Gi<String>) { if case Ou.Gi<String>.x = p {} }  // ! generic enum type 'leftovers2.Ou.Gi<Swift.String>' is ambiguous without explicit generic parameters when matching value of type 'leftovers2.Ou<Swift.Int>.Gi<Swift.String>'
func f8(_ p: Ou<Int>.Gi<String>) { if case Ou<Int>.Gi.x = p {} }  // ! generic enum type 'leftovers2.Ou.Gi<Swift.Int>' is ambiguous without explicit generic parameters when matching value of type 'leftovers2.Ou<Swift.Int>.Gi<Swift.String>'
func f9(_ p: Any) { if case En.x = p {} }  // ! generic enum type 'leftovers2.En' is ambiguous without explicit generic parameters when matching value of type 'Any'
func g1() { rethrowing { if .random() { 0 } else { throw Err() } } }  // ! call can throw but is not marked with 'try'
@discardableResult func rethrowing<T>(_ fn: () throws -> T) rethrows -> T { try fn() }
func g2() { _ = [Int.self, String.self as Any.Type].map { (ObjectIdentifier($0), false) } }  // ! no way to call this with arguments of type ((_) -> (Swift.ObjectIdentifier, Swift.Bool))
func g3(_ f: @escaping () -> Void) {}
final class Wk { func a() {}; func b() { g3 { [weak self] in g3 { [self] in a() } } } ; func c() { g3 { [weak self] in a() } } }  // ! call to method 'a' in closure requires explicit use of 'self' to make capture semantics explicit | call to method 'a' in closure requires explicit use of 'self' to make capture semantics explicit
protocol Sp { static func generic<T>(_ x: T) -> G2<T> }; struct G2<T> {}
func tst<T: Sq>(_ x: T) {}; protocol Sq {}; extension Sq { static func gen<T>(_ x: T) -> G3<T> { G3() }; static var pp: G3<Int> { G3() } }; struct G3<T>: Sq {}
func g4() { tst(.gen(1)) }  // ! no way to call this with arguments of type (_)
func g5() { tst(.pp) }  // ! no way to call this with arguments of type (_)
