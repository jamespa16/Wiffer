@used var a1 = 1
@used func a2() { }
@used var a3: Int { 1 }  // ! '@used' must not be used on computed properties
@section("x") @used let a4 = 1
@section("x") var a5: Int { 1 }  // ! '@section' must not be used on computed properties
@section("x") func a6() { @used func f() { }; f() }  // ! '@used' can only be used in a non-local scope
@section("x") func a7() { @section("y") func f() { }; f() }
struct S { @used var b1 = 1; @used static var b2 = 1; @used func b3() { }; @used static var b4: Int { 1 }; @section("b") static func b5() { } }  // ! '@used' must not be used on computed properties | properties with '@used' must be static
struct G<T> { @used func c1() { }; @section("a") func c2() { } }  // ! '@used' cannot be used in a generic context
struct G2<T> { @section("a") static var c3: Int { 1 } }  // ! '@section' cannot be used in a generic context
@used func d1<T>(_ t: T) { }
extension G where T == Int { @used func c4() { }; @section("a") static var c5: Int { 1 } }  // ! '@section' must not be used on computed properties
class C { @used func e1() { }; @section("q") final let e2 = 1 }  // ! properties with '@section' must be static
protocol P { @used func f1() }  // ! '@used' cannot be used in a generic context
extension P { @used func f2() { } }  // ! '@used' cannot be used in a generic context
@section("") var g1 = 1  // ! '@section' section name cannot be empty
