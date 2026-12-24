// What a value of a type can't be used for: patterns of another enum, `x = x`, a call of a
// value that is a type, functions that must not escape.
enum UaN: Int { case a, b }
enum UaE2: Error { case a, b(Int) }
enum UaE1<T> { case a, b(T) }
func uaa(_ x: UaN?) { switch x { case UaN.a: break; default: break } }  // ! pattern of type 'UaN' cannot match 'UaN?'
func uab(_ x: UaE2?) { switch x { case UaE2.a: break; default: break } }  // ! pattern of type 'UaE2' cannot match 'UaE2?'
func uac(_ x: UaE2?) { switch x { case UaE2.b(let y): _ = y; default: break } }  // ! pattern of type 'UaE2' cannot match 'UaE2?'
func uad(_ x: UaE1<Int>?) { switch x { case UaE1<Int>.b(let y): _ = y; default: break } }  // ! pattern of type 'UaE1<Int>' cannot match 'UaE1<Int>?'
func uae(_ x: UaE1<Int>?) { switch x { case UaE1.a: break; default: break } }  // ! generic enum type 'UaE1' is ambiguous without explicit generic parameters when matching value of type 'UaE1<Int>?'
func uaf(_ x: UaE1<Int>?) { switch x { case UaE1<Int>.a: break; default: break } }  // ! pattern of type 'UaE1<Int>' cannot match 'UaE1<Int>?'
func uag(_ x: UaE1<Int>??) { switch x { case UaE1<Int>.a: break; default: break } }  // ! pattern of type 'UaE1<Int>' cannot match 'UaE1<Int>??'
func uah(_ x: UaE2??) { switch x { case UaE2.a: break; default: break } }  // ! pattern of type 'UaE2' cannot match 'UaE2??'
func uai(_ x: (UaE2?, Int)) { switch x { case (UaE2.a, 1): break; default: break } }  // ! pattern of type 'UaE2' cannot match 'UaE2?'
func uaj(_ x: (any Error)?) { switch x { case UaE2.a: break; case UaE2.a?: break; default: break } }  // ! pattern of type 'UaE2' cannot match '(any Error)?'
func uak(_ x: (any Error)?) { switch x { case UaE2.b(1)?: break; default: break } }
func ual(_ x: (any Error)?) { switch x { case UaE2.b(1): break; default: break } }  // ! pattern of type 'UaE2' cannot match '(any Error)?'
func uam(_ x: UaE2) { switch x { case Optional.some(UaE2.a): break; default: break } }  // ! generic enum type 'Optional' is ambiguous without explicit generic parameters when matching value of type 'UaE2'
func uan(_ x: UaE2?) { switch x { case Optional.some(.a): break; case Optional<UaE2>.none: break; default: break } }
func uao(_ x: AnyObject) { switch x { case UaE2.a: break; case UaE2.b(let i): _ = i; default: break } }
func uap(_ x: Any) { switch x { case UaE2.a: break; case UaE2.b(let i): _ = i; default: break } }
func uaq(_ x: Any?) { switch x { case UaE2.a: break; case UaE2.b(let i): _ = i; default: break } }  // ! pattern of type 'UaE2' cannot match 'Any?'
func uar(_ x: any Hashable) { switch x { case UaE2.a: break; case UaE2.b(let i): _ = i; default: break } }  // ! pattern of type 'UaE2' cannot match 'any Hashable'
func uas(_ x: AnyObject) { switch x { case is UaE2: break; case let y as UaN: _ = y; default: break }; _ = x as? UaE2 }
class UdF<T> { required init() { } }
struct UdS { }
func uda(_ x: UdF<Int>.Type) { _ = x() }  // ! initializing from a metatype value must reference 'init' explicitly
func udb(_ x: UdF<Int>.Type) { _ = try? x() }  // ! initializing from a metatype value must reference 'init' explicitly
func udc(_ x: UdF<Int>.Type) { _ = try! x() }  // ! initializing from a metatype value must reference 'init' explicitly
func udd(_ x: UdF<Int>.Type) { _ = (x()) }  // ! initializing from a metatype value must reference 'init' explicitly
func ude(_ x: UdS.Type) { _ = try? x(); _ = [x()] }  // ! initializing from a metatype value must reference 'init' explicitly
func udf(_ x: UdF<Int>.Type) { _ = [x()] }  // ! initializing from a metatype value must reference 'init' explicitly
func udg(_ x: UdF<Int>.Type) { _ = x().self }  // ! initializing from a metatype value must reference 'init' explicitly
func udh(_ x: UdF<Int>.Type) { x() }  // ! initializing from a metatype value must reference 'init' explicitly
func udi(_ x: UdF<Int>.Type) { _ = try? (x()) }  // ! initializing from a metatype value must reference 'init' explicitly
func udj(_ x: UdF<Int>.Type) { _ = (x)() }  // ! initializing from a metatype value must reference 'init' explicitly
func udk(_ x: UdF<Int>.Type) throws { _ = try x() }  // ! initializing from a metatype value must reference 'init' explicitly
func udl(_ x: UdF<Int>.Type) throws { try x() }  // ! initializing from a metatype value must reference 'init' explicitly
func udm(_ x: UdF<Int>.Type) { let y = x(); _ = y; let z: UdF<Int> = x(); _ = z }  // ! initializing from a metatype value must reference 'init' explicitly
func udn(_ x: UdF<Int>.Type) -> UdF<Int> { x() }  // ! initializing from a metatype value must reference 'init' explicitly
func udo(_ x: UdF<Int>.Type) -> UdF<Int> { return x() }  // ! initializing from a metatype value must reference 'init' explicitly
func udp(_ x: UdF<Int>.Type) -> UdF<Int> { let c = { x() }; return c() }  // ! initializing from a metatype value must reference 'init' explicitly
func udq(_ x: UdF<Int>.Type) -> UdF<Int>? { x() }  // ! initializing from a metatype value must reference 'init' explicitly
func udr(_ x: UdF<Int>.Type) { _ = x.self() }  // ! initializing from a metatype value must reference 'init' explicitly
func uds(_ x: UdF<Int>.Type) { _ = type(of: x())  }  // ! initializing from a metatype value must reference 'init' explicitly
struct UeS { init() { } }
class UeF<T> { required init() { } }
typealias UeFA = UeF<Int>
struct UeW<T: AnyObject> { static func m() { _ = T.self } ; typealias X = UeS }
func uea(_ x: UeS.Type) { _ = UeS.self(); _ = (UeS)(); _ = (UeS.self)(); _ = UeFA(); _ = UeFA.self(); _ = UeW<UeFA>.X() }
func ueb<T: RangeReplaceableCollection>(_ x: T.Type) { _ = T(); _ = T.self() }
func uec<T: RangeReplaceableCollection>(_ x: T.Type) { _ = x() }  // ! initializing from a metatype value must reference 'init' explicitly
func ued(_ x: UeS) { _ = type(of: x)() }  // ! initializing from a metatype value must reference 'init' explicitly
extension UeF { static func m() { _ = self.init(); _ = self() }; func n() { _ = Self() ; _ = type(of: self)(); _ = Self.self() } }  // ! initializing from a metatype value must reference 'init' explicitly
func uee(_ x: (UeS.Type)?) { _ = x!() }  // ! initializing from a metatype value must reference 'init' explicitly
func uef() { let y = UeS.self; _ = y() }  // ! initializing from a metatype value must reference 'init' explicitly
func ueg(_ x: Int.Type) { _ = x("1"); _ = x(1) }  // ! initializing from a metatype value must reference 'init' explicitly
class UfBase { struct Nested { } ; typealias Me = UfBase; required init() { } ; static var it: UfBase.Type { UfBase.self }; class Sub: UfBase { } }
func ufa() { let _: UfBase = .Me(); let _: UfBase = .Sub(); let _: UfBase = .init(); let _: UfBase = .it.init() }
func ufb() { let _: UfBase = .it() }
enum UfE { case a(Int); static func mk() -> UfE { .a(1) } }
func ufc() { let _: UfE = .a(1); let _: UfE = .mk(); let _: UfE = UfE.a(1); let x = [Int](); _ = x; _ = [Int].self(); _ = Array<Int>(); _ = (Int)(1); _ = Int?(1); _ = Swift.Int(1) }
func ufd<T: UfBase>(_ t: T.Type) { let _: T = .init(); _ = T.self.init(); _ = T.Me() }
protocol UfP { init() ; associatedtype A: UfP }
extension UfP { static func z() { _ = Self(); _ = A(); _ = Self.A(); _ = A.self() }; func y() { _ = Self.init() } }
extension UfBase { func w() { _ = Self(); _ = Self.self.init() } }
func uga(_ x: (Int) -> Int) { let y: some Any = x; _ = y }  // ! using non-escaping parameter 'x' in a context expecting an '@escaping' closure
func ugb(_ x: (Int) -> Int) -> some Any { x }  // ! using non-escaping parameter 'x' in a context expecting an '@escaping' closure
func ugc(_ x: (Int) -> Int) { func g() -> some Any { x }; _ = g() }  // ! using non-escaping parameter 'x' in a context expecting an '@escaping' closure
func ugd(_ x: (Int) -> Int) { lazy var y = x; _ = y }  // ! the 'get' accessor cannot return a non-'Escapable' result
func uge(_ x: (Int) -> Int) -> some Any { return x }  // ! using non-escaping parameter 'x' in a context expecting an '@escaping' closure
func ugf(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { _ = z ?? x }  // ! converting non-escaping parameter 'x' to generic parameter 'T' may allow it to escape
func ugg(_ x: (Int, Int) -> Int?) { _ = x ?? nil }  // ! type '(Int, Int) -> Int?' cannot conform to 'Escapable'
func ugh(_ x: @escaping (Int, Int) -> Int?) { _ = x ?? nil }
func ugi(_ x: Int) { _ = x ?? nil }
func uhu<T>(_ x: T) { }
func uhu2<T>(_ x: T, _ y: T) { }
func uhu3<T>(_ x: T?) { }
func uha(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { uhu(x) }  // ! converting non-escaping parameter 'x' to generic parameter 'T' may allow it to escape
func uhb(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { uhu2(x, x) }  // ! converting non-escaping parameter 'x' to generic parameter 'T' may allow it to escape
func uhc(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { uhu3(x) }  // ! passing non-escaping parameter 'x' to function expecting an '@escaping' closure
func uhd(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { uhu2(z, x) }  // ! converting non-escaping parameter 'x' to generic parameter 'T' may allow it to escape
func uhe(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { _ = z ?? x }  // ! converting non-escaping parameter 'x' to generic parameter 'T' may allow it to escape
func uhf(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { _ = [x] }  // ! using non-escaping parameter 'x' in a context expecting an '@escaping' closure
func uhg(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { _ = [z, x] }  // ! type '(Int) -> Int' cannot conform to 'Escapable'
func uhh(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { _ = (x, 1) }
func uhi(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { let y: Any = x; _ = y }  // ! converting non-escaping value to 'Any' may allow it to escape
func uhj(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { _ = Optional(x) }  // ! converting non-escaping parameter 'x' to generic parameter 'Wrapped' may allow it to escape
func uhk(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { let y: ((Int) -> Int)? = x; _ = y }  // ! using non-escaping parameter 'x' in a context expecting an '@escaping' closure
func uhl(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { let y = x; _ = y }
func uhm(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { _ = z! == nil ? 1 : 2 }
func uhn(_ x: (Int) -> Int, _ b: Bool, _ z: @escaping (Int) -> Int) { let y = b ? x : z; _ = y }
func uho(_ x: (Int) -> Int) -> (Int) -> Int { x }  // ! using non-escaping parameter 'x' in a context expecting an '@escaping' closure
func uhp(_ x: (Int) -> Int) { _ = { x } }  // ! function is unused
func uhq(_ x: (Int) -> Int) { _ = x; x; _ = x.self; _ = (x) }  // ! function is unused
func uhr(_ x: (Int) -> Int) { switch x { case let y: _ = y } }
func uhs(_ x: (Int) -> Int) { var y = { $0 + 1 }; y = x; _ = y(1) }  // ! assigning non-escaping parameter 'x' to an '@escaping' closure
func uie(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { _ = z ?? x }  // ! converting non-escaping parameter 'x' to generic parameter 'T' may allow it to escape
func uiac<T>(_ x: @autoclosure () -> T) { }
func uif(_ x: (Int) -> Int) { uiac(x) }  // ! converting non-escaping parameter 'x' to generic parameter 'T' may allow it to escape
func uig(_ x: (Int) -> Int) { let c = { x }; _ = c }  // ! function is unused
func uig2(_ x: (Int) -> Int) { let c = { return x }; _ = c }  // ! using non-escaping parameter 'x' in a context expecting an '@escaping' closure
func uig3(_ x: (Int) -> Int) { let c: () -> (Int) -> Int = { x }; _ = c }  // ! using non-escaping parameter 'x' in a context expecting an '@escaping' closure
func uja(_ z: ((Int) -> Int)?) { let y: (Int) -> Int = z!; let w: ((Int) -> Int)? = z; _ = (y, w) }
func ujb(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { _ = [z, x] }  // ! type '(Int) -> Int' cannot conform to 'Escapable'
func ujb2(_ x: (Int) -> Int, _ z: [(Int) -> Int]) { _ = z + [x] }  // ! using non-escaping parameter 'x' in a context expecting an '@escaping' closure
func ujc<T>(_ a: T?, _ b: @autoclosure () -> T) { }
func ujd(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { ujc(z, x) }  // ! cannot find 'c' in scope
infix operator +++
func +++ <T>(_ a: T?, _ b: T) { }
func uje(_ x: (Int) -> Int, _ z: ((Int) -> Int)?) { z +++ x }  // ! converting non-escaping parameter 'x' to generic parameter 'T' may allow it to escape
func uka(_ x: Int) { l: do { break l }; m: if x == 1 { break m }; n: for _ in 0..<1 { continue n }; o: switch x { default: break o }; p: while true { break p }; q: repeat { } while false }
func ukb(_ x: Int) { l: break }  // ! labels are only valid on loops, if, and switch statements
func ukc(_ x: Int) { l: return }  // ! labels are only valid on loops, if, and switch statements
func uke(_ x: Int) { l: let y = 1; _ = y }  // ! consecutive statements on a line must be separated by ';'
func ukf(_ x: Int) { l: guard x == 1 else { return } }  // ! labels are only valid on loops, if, and switch statements
func ukg(_ x: Int) { l: do { } catch { break l } }
func ukh(_ x: Int) throws { l: throw UkE.a }  // ! labels are only valid on loops, if, and switch statements
enum UkE: Error { case a }
func uki(_ x: Int) { l: defer { } }  // ! labels are only valid on loops, if, and switch statements
