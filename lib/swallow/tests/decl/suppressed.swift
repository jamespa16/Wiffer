protocol P2 { func f() }
protocol P3: ~Copyable { func f() }
protocol A1: ~Copyable, P2 {}  // ! 'A' required to be 'Copyable' but is marked with '~Copyable'
func a2<T: ~Copyable & P2>(_ t: borrowing T) {}  // ! 'A' required to be 'Copyable' but is marked with '~Copyable' | composition cannot contain '~Copyable' when another member requires 'Copyable'
func a3<T: ~Copyable>(_ t: borrowing T) where T: P2 {}  // ! 'A' required to be 'Copyable' but is marked with '~Copyable'
func a4<T: P2>(_ t: borrowing T) where T: ~Copyable {}  // ! 'A' required to be 'Copyable' but is marked with '~Copyable'
struct A5<T: ~Copyable> where T: P2 {}  // ! 'A' required to be 'Copyable' but is marked with '~Copyable'
struct A6: ~Copyable, P2 { func f() {} }  // ! type 'suppressed.A6' does not conform to protocol 'Copyable', which 'P2' requires | type 'suppressed.A6' does not conform to protocol 'P2': 'suppressed.A6' does not conform to 'Copyable'
struct A7<T>: ~Copyable {}
extension A7: P2 { func f() {} }  // ! type 'suppressed.A7<A>' does not conform to protocol 'Copyable', which 'P2' requires | type 'suppressed.A7<A>' does not conform to protocol 'P2': 'f()' has more than one possible witness | type 'suppressed.A7<A>' does not conform to protocol 'P2': 'suppressed.A7<A>' does not conform to 'Copyable'
extension A7: P3 { func f() {} }  // ! invalid redeclaration of 'f()' | type 'suppressed.A7<A>' does not conform to protocol 'P3': 'f()' has more than one possible witness
struct A8<T: ~Copyable>: ~Copyable {}
extension A8: P3 where T: P3 {  func f() {} }
extension A8: Copyable where T: P3 { }  // ! conditional conformance to 'Copyable' must explicitly state whether 'T' is required to conform to 'Copyable' or not | conditional conformance to suppressible protocol 'Copyable' cannot depend on 'A'
extension A8: Copyable {}  // ! conditional conformance to 'Copyable' must explicitly state whether 'T' is required to conform to 'Copyable' or not | redundant conformance of 'A8' to protocol 'Copyable'
struct B1<T: ~Copyable>: ~Copyable {}
extension B1: Copyable where T: P2 {}  // ! conditional conformance to 'Copyable' must explicitly state whether 'T' is required to conform to 'Copyable' or not | conditional conformance to suppressible protocol 'Copyable' cannot depend on 'A'
struct B2<T: ~Copyable>: ~Copyable {}
extension B2: Copyable where T: Copyable {}
extension B2: P2 where T: Copyable { func f() {} }
struct B3<T: ~Copyable>: ~Copyable {}
extension B3: P2 where T: ~Copyable { func f() {} }  // ! type 'suppressed.B3<A>' does not conform to protocol 'Copyable', which 'P2' requires | type 'suppressed.B3<A>' does not conform to protocol 'P2': 'suppressed.B3<A>' does not conform to 'Copyable'
func b4<T: ~Copyable>(_ t: borrowing T) -> T { t }
protocol B5: ~Copyable { associatedtype A: ~Copyable; func g() -> A }
protocol B6: ~Copyable { associatedtype A; }
protocol B7 { associatedtype A: ~Copyable, P2 }  // ! 'A.A' required to be 'Copyable' but is marked with '~Copyable'
class B8<T: ~Copyable> { var t: T; init(t: consuming T) { self.t = t } }
extension B8 { func f() -> Int { 1 } }
extension B8 where T: ~Copyable { func g() -> Int { 1 } }
func b9(_ x: B8<A7<Int>>) -> Int { x.g() + x.f() }  // ! value of type 'suppressed.B8<suppressed.A7<Swift.Int>>' has no member 'f'
func c1(_ x: any P3) { }
func c2(_ x: any P3 & ~Copyable) { }  // ! parameter of noncopyable type 'any suppressed.P3<Self: ~Swift.Copyable>' must specify ownership
func c3(_ x: borrowing any P3 & ~Copyable) { x.f() }
func c4(_ x: consuming A7<Int>) -> any P3 & ~Copyable { x }
func c5(_ x: consuming A7<Int>) -> any P3 { x }  // ! cannot convert value of type 'suppressed.A7<Swift.Int>' to return type 'suppressed.P3'
struct C6 { var x: any P3 & ~Copyable }  // ! stored property 'x' of 'Copyable'-conforming struct 'C6' has non-'Copyable' type 'any suppressed.P3<Self: ~Swift.Copyable>'
struct C7: ~Copyable { var x: any P3 & ~Copyable }
func c8(_ x: Int) where Int: ~Copyable {}  // ! 'where' clause cannot be applied to a non-generic top-level declaration
struct C9<T> where T: ~Copyable, T: Copyable {}  // ! 'A' required to be 'Copyable' but is marked with '~Copyable'
typealias D1<T: ~Copyable> = (borrowing T) -> T
typealias D2 = D1<A7<Int>>
extension Int: ~Copyable {}  // ! cannot suppress 'Copyable' in extension
struct D3 {}
extension D3: ~Copyable {}  // ! cannot suppress 'Copyable' in extension
let d4 = A7<Int>()
let d5 = [A7<Int>()]  // ! this expression has no valid type
var d6: A7<Int>? = A7<Int>()
let d7 = { (x: borrowing A7<Int>) in 1 }
