struct S13 { enum `Type` { case a } }
open class OB { public init() {}; open func m() {}; open class func c() {} }
open class OD: OB { override public func m() {}; override public class func c() {} }
open class OE: OB { override public final func m() {} }
struct Table { protocol Delegate { func f() }; class C {} }
enum Button { protocol Delegate {} }
struct T1: Table.Delegate { func f() {} }
struct T2: Button.Delegate {}
func g(_ t: any Table.Delegate) { t.f() }
func h<T: Table.Delegate>(_ t: T) { t.f() }
class Fac { required init() {} }
protocol FP { init(factory: Self) }
protocol FactoryPattern { init(factory: @autoclosure () -> Self) }
extension FactoryPattern { init(factory: @autoclosure () -> Self) { self = factory() } }
final class FinalFactory: FactoryPattern {
  init(_string: String) {}
  convenience init(string: String) { self.init(factory: FinalFactory(_string: string)) }
}
class Superclass { func foo() {} }
struct Bx { init(_ x: Int) {} }
protocol PC { associatedtype Foo }
extension PC where Self: Superclass, Foo == Bx { func t() -> Foo { foo(); self.foo(); return Foo(5) } }
class Generic<T> { init() {}; func gen(_ t: T) {}; typealias ConcreteAlias = String; typealias GenericAlias = (T, T) }
protocol PR: Generic<Int> { func rq(_: ConcreteAlias, _: GenericAlias) }
extension PR { func e(_: ConcreteAlias, _: GenericAlias) { gen(1) } }
class Good: Generic<Int>, PR { func rq(_ x: ConcreteAlias, _ y: GenericAlias) { _ = ConcreteAlias.self } }
func u(_ t: any PR) { t.gen(3) }
