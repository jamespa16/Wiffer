enum B: Error { case a, b(Int) }
struct N: ~Copyable { var x = 1; consuming func eat() { } ; mutating func up() { x += 1 } }
func g1<T>(_ t: T) { }
func t01() { g1(N()) }  // ! no way to call this with arguments of type (noncopyable.N)
func t02() { let a = [N()]; _ = a }  // ! this expression has no valid type
func t03() { let o: Any = N(); _ = o }  // ! cannot convert value of type 'noncopyable.N' to specified type 'Any'
func t04() { let d: [Int: N] = [:]; _ = d }  // ! type 'noncopyable.N' does not conform to protocol 'Copyable'
struct S1 { var n: N }  // ! stored property 'n' of 'Copyable'-conforming struct 'S1' has non-'Copyable' type 'noncopyable.N'
enum E1 { case n(N) }  // ! associated value 'n' of 'Copyable'-conforming enum 'E1' has non-'Copyable' type 'noncopyable.N'
func t05(_ n: N) { }  // ! parameter of noncopyable type 'noncopyable.N' must specify ownership
func t06(_ n: inout N) { n.up(); let c: () -> N = { N() }; _ = c }
func t07() -> (N, Int) { (N(), 1) }  // ! tuple with noncopyable element type 'noncopyable.N' is not supported | tuple with noncopyable element type 'noncopyable.N' is not supported
func t08() { let n = N(); n.up() }  // ! cannot use mutating member on immutable value: 'n' is a 'let' constant
func t09(_ n: borrowing N) { n.up() }  // ! cannot use mutating member on immutable value: 'n' is a 'let' constant
func t10(_ n: borrowing N) { n.x = 2 }  // ! cannot assign to property: 'n' is a 'let' constant
func t11() throws(B) { throw .c }  // ! type 'noncopyable.B' has no member 'c'
func t12() throws(B) { throw .b }  // ! cannot convert value of type '<<error type>>' to thrown error type 'noncopyable.B'
func t13() throws(B) { throw .b("") }  // ! cannot convert value of type '<<error type>>' to thrown error type 'noncopyable.B'
func t14() throws(B) { throw 1 }  // ! cannot convert value of type 'Swift.Int' to thrown error type 'noncopyable.B'
func t15() throws(Int) { }  // ! thrown type 'Swift.Int' does not conform to the 'Error' protocol
func t16() throws(B) { try t17() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'noncopyable.B'
func t17() throws { }
func t18() { do throws(B) { try t17() } catch { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'noncopyable.B'
func t19() { do { try t11() } catch .a { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func t20() { do { try t11() } catch { let x: Int = error; _ = x } }  // ! cannot convert value of type 'noncopyable.B' to specified type 'Swift.Int'
func t21() { do { try t11() } catch { switch error { case .a: break; case .z: break } } }  // ! type 'noncopyable.B' has no member 'z'
func t22() -> Int { let f: () throws(B) -> Int = { try t17(); return 1 }; return f() }  // ! call can throw but is not marked with 'try'
func t23() { let f: () -> Void = t11; f() }  // ! cannot convert value of type '() throws(noncopyable.B) -> ()' to specified type '() -> ()'
func t24() { let f: () throws(B) -> Void = t17; _ = f }  // ! cannot convert value of type '() throws -> ()' to specified type '() throws(noncopyable.B) -> ()'
func t25<E: Error>(_ f: () throws(E) -> Void) throws(E) { try f() }
func t26() { t25 { throw B.a } }  // ! call can throw but is not marked with 'try'
func t27() { t25(t17) }  // ! call can throw but is not marked with 'try'
func t28() throws(B) { try t25(t17) }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'noncopyable.B'
extension N: Equatable { static func == (a: N, b: N) -> Bool { true } }  // ! parameter of noncopyable type 'noncopyable.N' must specify ownership
extension N: Sequence { }  // ! type 'noncopyable.N' does not conform to protocol 'Copyable', which 'Sequence' requires | type 'noncopyable.N' does not conform to protocol 'Sequence': 'noncopyable.N' does not conform to 'Copyable' | type 'noncopyable.N' does not conform to protocol 'Sequence': can't infer 'Element' | type 'noncopyable.N' does not conform to protocol 'Sequence': nothing witnesses '_copyContents(initializing:)' | type 'noncopyable.N' does not conform to protocol 'Sequence': nothing witnesses '_copyToContiguousArray()' | type 'noncopyable.N' does not conform to protocol 'Sequence': nothing witnesses '_customContainsEquatableElement(_:)' | type 'noncopyable.N' does not conform to protocol 'Sequence': nothing witnesses 'makeIterator()'
struct M: ~Copyable, Hashable { }
class K: ~Copyable { }  // ! classes cannot be '~Copyable'
protocol P: ~Copyable { func f() }
extension N: P { func f() { } }
func t29(_ p: any P) { p.f() }
func t30() { t29(N()) }  // ! no way to call this with arguments of type (noncopyable.N)
func t31(_ p: consuming any P & ~Copyable) { p.f(); t29(p) }  // ! no way to call this with arguments of type (any noncopyable.P<Self: ~Swift.Copyable>)
func t32<T: ~Copyable>(_ t: borrowing T) -> T { t }
func t33() { var n = N(); let f = { n.up() }; f(); let m = n == n; _ = m }
func t34(_ s: borrowing [N]) { }  // ! type 'noncopyable.N' does not conform to protocol 'Copyable'
func t35() { let n: N? = N(); if let n { _ = n }; switch n { case let m?: _ = m; case nil: break }; let k = n!; _ = k }
func t36() { let (a, b) = (N(), N()); _ = a; _ = b }  // ! tuple with noncopyable element type 'noncopyable.N' is not supported | tuple with noncopyable element type 'noncopyable.N' is not supported
func t37() { for n in [N()] { _ = n } }  // ! this expression has no valid type
struct Q { let n = N(); lazy var l = N() }  // ! stored property 'l' of 'Copyable'-conforming struct 'Q' has non-'Copyable' type 'noncopyable.N?' | stored property 'n' of 'Copyable'-conforming struct 'Q' has non-'Copyable' type 'noncopyable.N'
func t38() -> some ~Copyable { N() }
func t39() -> some Equatable { N() }  // ! return type of 't39()' requires that 'noncopyable.N' conform to 'Swift.Equatable'
func t40(_ x: ~Copyable) { }  // ! parameter of noncopyable type 'any Any<Self: ~Swift.Copyable>' must specify ownership
func t41(_ x: some ~Copyable) { }  // ! parameter of noncopyable type 'A' must specify ownership
typealias U = ~Copyable
typealias V = N & ~Copyable  // ! only protocols and a class can be composed with '&'
struct N2: ~Copyable { var x = 1 }
func k_a1() { let n: N2? = N2(); switch n { case let m?: _ = m; case nil: break } }
func k_a2() { let n: N2? = N2(); if let n { _ = n } }
func k_a3() { let m = N2() == N2(); _ = m }  // ! operator '==' cannot be applied to operands of type 'noncopyable.N2' and 'noncopyable.N2'
func k_a4(_ s: borrowing [N2]) { }  // ! type 'noncopyable.N2' does not conform to protocol 'Copyable'
func k_a5(_ s: [N2]) { }  // ! type 'noncopyable.N2' does not conform to protocol 'Copyable'
func k_a6(_ s: N2) { }  // ! parameter of noncopyable type 'noncopyable.N2' must specify ownership
func k_a7(_ s: N2?) { }  // ! parameter of noncopyable type 'noncopyable.N2?' must specify ownership
func k_a8(_ s: (N2, Int)) { }  // ! parameter of noncopyable type '(noncopyable.N2, Swift.Int)' must specify ownership | tuple with noncopyable element type 'noncopyable.N2' is not supported
func k_a9() -> [N2] { fatalError() }  // ! type 'noncopyable.N2' does not conform to protocol 'Copyable'
func k_b1(_ f: (N2) -> Void) { }  // ! parameter of noncopyable type 'noncopyable.N2' must specify ownership
func k_b2(_ f: (borrowing N2) -> N2) { }
let k_b3: (N2) -> Void = { _ in }  // ! parameter of noncopyable type 'noncopyable.N2' must specify ownership
let k_b4 = { (n: N2) in }  // ! parameter of noncopyable type 'noncopyable.N2' must specify ownership
let k_b5 = { (n: borrowing N2) -> Int in n.x }
var k_b6: [N2] { [] }  // ! type 'noncopyable.N2' does not conform to protocol 'Copyable'
var k_b7: Set<Int>.Type { Array<N2>.self }  // ! cannot convert value of type '[noncopyable.N2].Type' to return type 'Swift.Set<Swift.Int>.Type' | type 'noncopyable.N2' does not conform to protocol 'Copyable'
