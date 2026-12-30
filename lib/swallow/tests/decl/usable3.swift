@usableFromInline internal class A { @inlinable internal init(_ x: Int) {}; @usableFromInline init(b: Int) {}; init(c: Int) {} }
@usableFromInline internal class B: A { }
@usableFromInline internal final class C: B {
  @inlinable internal override init(_ x: Int) { super.init(x) }
  @inlinable internal override init(b: Int) { super.init(b: b) }
  @inlinable internal override init(c: Int) {
    super.init(c: c)  // ! B.init(c:) is internal and cannot be referenced from an '@inlinable' function
  }
}
@usableFromInline internal class D: B { }
@inlinable public func f() { _ = D(1); _ = D(b: 1) }
@inlinable public func g() { _ = D(c: 1) }  // ! D.init(c:) is internal and cannot be referenced from an '@inlinable' function
func ib() -> Int { 1 }
@frozen public struct F1 {
  private var v0: Int = 0
  private var v1 = 1
  var v2: Int = 1
  public var v3 = ib()  // ! ib() is internal and cannot be referenced from a property initializer in a '@frozen' type
  private var v4: (Int, Int) = (1, 2)
  private let (a, b) = (1, 2)  // ! binding multiple 'let' stored properties from a single initializer expression in a struct is unsupported
  public var c: Int = { ib() }()  // ! ib() is internal and cannot be referenced from a property initializer in a '@frozen' type
  private static let k = 1
  var q = F1.k  // ! F1.k is private and cannot be referenced from a property initializer in a '@frozen' type
}
struct A1 { let (a, b) = (1, 2) }  // ! binding multiple 'let' stored properties from a single initializer expression in a struct is unsupported
struct A2 { var (a, b) = (1, 2) }
struct A3 { let (a): Int = 1 }
struct A4 { static let (a, b) = (1, 2) }
final class A5 { let (a, b) = (1, 2) }
struct A6 { let (a, _) = (1, 2) }  // ! binding multiple 'let' stored properties from a single initializer expression in a struct is unsupported
struct A8 { let a = 1, b = 2 }
struct A9<T> { let (a, b): (Int, Int) = (1, 2); var c: T }  // ! binding multiple 'let' stored properties from a single initializer expression in a struct is unsupported
enum B1 { static let (a, b) = (1, 2) }
struct B2 { private let ((a), _) = (1, 2); init() { } }  // ! binding multiple 'let' stored properties from a single initializer expression in a struct is unsupported
struct B3 { let ((a, b), c) = ((1, 2), 3); init() { } }  // ! binding multiple 'let' stored properties from a single initializer expression in a struct is unsupported
struct B4 { let (a, b): (Int, Int); init() { (a, b) = (1, 2) } }
struct B5: ~Copyable { let (a, b) = (1, 2) }  // ! binding multiple 'let' stored properties from a single initializer expression in a struct is unsupported
func letf() { struct L { let (a, b) = (1, 2) }; _ = L() }  // ! binding multiple 'let' stored properties from a single initializer expression in a struct is unsupported
enum DefaultClosures {
  static func a1(_ a: @autoclosure () -> () -> Void = { { } }) { a()() }  // ! cannot convert value of type '() -> () -> ()' to default argument type '() -> ()'
  static func a2(_ a: @autoclosure () -> Any = { 1 }) { _ = a() }
  static func a3(_ a: @autoclosure () -> (() -> Int)? = { 1 }) { _ = a() }  // ! cannot convert value of type '() -> Swift.Int' to default argument type '(() -> Swift.Int)?'
  static func a4(_ a: @autoclosure () -> () -> Int = ({ 1 })) { _ = a() }
  static func a5(_ a: @autoclosure () -> (Int) -> Int = { $0 }) { _ = a() }  // ! cannot convert value of type '(<<error type>>) -> <<error type>>' to default argument type '(Swift.Int) -> Swift.Int'
  static func a6(_ a: @autoclosure () -> (Int) -> Int = { x in x }) { _ = a() }  // ! cannot convert value of type '(<<error type>>) -> <<error type>>' to default argument type '(Swift.Int) -> Swift.Int'
  static func ident(_ x: Int) -> Int { x }
  static func a7(_ a: @autoclosure () -> (Int) -> Int = ident) { _ = a() }
  static func a8(_ a: @autoclosure () -> (() -> Int, Int) = ({ 1 }, 2)) { _ = a() }
  static let c0 = { 1 }
  static func a9(_ a: @autoclosure () -> () -> Int = c0) { _ = a() }
  static func b1(_ a: @autoclosure () -> () -> Int = true ? { 1 } : { 2 }) { _ = a() }
  static func b2(_ a: @autoclosure () -> [() -> Int] = [{ 1 }]) { _ = a() }
}
enum DefaultClosures2 {
  static func f1<T>(_ a: @autoclosure () -> T = { }) -> T { a() }  // ! cannot convert value of type '() -> ()' to default argument type 'A'
  static func f2<T>(_ a: @autoclosure () -> T = 1) -> T { a() }
  static func f3<T>(_ a: @autoclosure () -> T = { 1 }) -> T { a() }  // ! cannot convert value of type '() -> Swift.Int' to default argument type 'A'
  static func f4<T>(_ a: T = { }) -> T { a }
  static func f5<T>(_ a: () -> T = { }) -> T { a() }
  static func f6<T>(_ a: () -> T = { 1 }) -> T { a() }
  static func f7(_ a: @autoclosure () -> Int = { 1 }) -> Int { a() }  // ! cannot convert value of type '() -> Swift.Int' to default argument type 'Swift.Int'
  static func f8(_ a: @autoclosure () -> Void = { }) { a() }  // ! cannot convert value of type '() -> ()' to default argument type '()'
  static func f9(_ a: @autoclosure () -> Any = { }) { _ = a() }  // ! cannot convert value of type '() -> ()' to default argument type 'Any'
  static func g1<T>(_ a: @autoclosure () -> T = { }()) -> T { a() }
  static func g2<T>(_ a: @autoclosure () -> T = (1, "a")) -> T { a() }
  static func g3<T>(_ a: @autoclosure () -> T = [1, 2]) -> T { a() }
  static func g4<T>(_ a: @autoclosure () -> T = f2) -> T { a() }  // ! cannot convert value of type '(@autoclosure () -> <<error type>>) -> <<error type>>' to default argument type 'A'
  static func g5<T>(_ a: @autoclosure () -> T = f7) -> T { a() }
  static func g6<T: Equatable>(_ a: @autoclosure () -> T = 2.5) -> T { a() }
  static func g7(_ a: @autoclosure () -> () -> Void = { }) { a()() }  // ! cannot convert value of type '() -> ()' to default argument type '() -> ()'
  static func g8<T>(_ a: T = f7) -> T { a }
  static func g9<T>(_ a: @autoclosure () -> T = nil) -> T { a() }  // ! cannot convert value of type '<<error type>>' to default argument type 'A'
}
