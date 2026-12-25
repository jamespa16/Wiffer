// What looks like the errors of oddities.swift and isn't.
class Tr<K, V> { init() { } }
class Good: Tr<Int, [Good]> { }
class Other: Tr<Good, Int> { }
class G2<T>: Tr<T, Int> { }
struct In1: StringInterpolationProtocol { init(literalCapacity: Int, interpolationCount: Int) { }; mutating func appendLiteral(_ s: String) { }; typealias StringLiteralType = String }
extension In1 { mutating func appendInterpolation(_ x: Int) { } }
struct D2 { var a: Int; private var b = 1 }
extension D2 { init(b: Int) { self.a = b } }
struct D4 { var a: Int }
extension D4 { init(a: String) { self.a = 1 }; init(_ a: Int) { self.a = a }; init?(a: Double) { return nil } }
struct D5<T> { var a: T }
extension D5 where T == Int { init(a: Int) { self.a = a } }
extension D5 { init(a: T, b: Int) { self.a = a } }
struct D6 { let a = 1; var b: Int = 2 }
extension D6 { init(b: Int, c: Int) { } }
func cl(_ x: consuming @escaping () -> Void, _ y: borrowing () -> Void, _ z: consuming (() -> Void)?) { x() }
struct Nc: ~Copyable { var x = 1 }
struct Rs: ~Copyable { var a = Nc(); var n: Nc { _read { yield a } _modify { yield &a } }; var m: Nc { get { Nc() } set { a = newValue } } }
