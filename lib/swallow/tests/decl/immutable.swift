protocol P {
    associatedtype A: P
    var getOnly: A { mutating get set }
    subscript(getOnly _: Int) -> A { mutating get set }
    var setOnly: (A) -> Void { get set }
    subscript(setOnly _: Int) -> (A) -> Void { get set }
    var plain: A { get set }
}
func takes(_: inout any P) {}
func a(p: any P, c: @escaping (any P) -> Void) {
    let r: any P = p
    _ = r.getOnly  // ! value of type 'immutable.P' has no member 'getOnly'
    _ = r[getOnly: 1]  // ! no subscript of 'immutable.P' takes arguments of type (Swift.Int)
    _ = r.setOnly  // ! value of type 'immutable.P' has no member 'setOnly'
    _ = r[setOnly: 1]  // ! no subscript of 'immutable.P' takes arguments of type (Swift.Int)
    _ = r.plain
}
func a2(p: any P, c: @escaping (any P) -> Void) { let r = p; r.getOnly = p }  // ! value of type 'immutable.P' has no member 'getOnly'
func a3(p: any P, c: @escaping (any P) -> Void) { let r = p; r.plain = p }  // ! cannot assign to property: 'r' is a 'let' constant
func b1(p: any P) { var l: any P = p; l.getOnly = p }  // ! cannot assign value of type 'immutable.P' to type 'immutable.P'
func b2(p: any P) { var l: any P = p; takes(&l.getOnly) }  // ! cannot pass immutable value as inout argument
func b3(p: any P) { var l: any P = p; l[getOnly: 1] = p }  // ! cannot assign value of type 'immutable.P' to type 'immutable.P'
func b4(p: any P) { var l: any P = p; takes(&l[getOnly: 1]) }  // ! cannot pass immutable value as inout argument
func b5(p: any P) { var l: any P = p; _ = l.setOnly }  // ! value of type 'immutable.P' has no member 'setOnly'
func b6(p: any P, c: @escaping (any P) -> Void) { var l: any P = p; l.setOnly = c }  // ! value of type 'immutable.P' has no member 'setOnly'
func b7(p: any P) { var l: any P = p; l.plain = p }  // ! cannot assign value of type 'immutable.P' to type 'immutable.P'
struct S { var m: Int { mutating get { 1 } }; subscript(i: Int) -> Int { mutating get { i } }; mutating func f() {} }
func s1() { let s = S(); _ = s.m }  // ! value of type 'immutable.S' has no member 'm'
func s2() { let s = S(); _ = s[1] }  // ! no subscript of 'immutable.S' takes arguments of type (Swift.Int)
func s3() { let s = S(); s.f() }  // ! cannot use mutating member on immutable value: 's' is a 'let' constant
func s4() { _ = S().m }  // ! value of type 'immutable.S' has no member 'm'
func s5(s: S) { _ = s.m }  // ! value of type 'immutable.S' has no member 'm'
func s6(s: S) { s.f() }  // ! cannot use mutating member on immutable value: 's' is a 'let' constant
func s7(s: S) { let f = { s.m }; _ = f }  // ! this expression has no valid type
struct T { let s = S(); var v = S(); func f() -> Int { v.m }; func g() -> Int { s.m }; mutating func h() -> Int { s.m }; func k() { v.f() } }  // ! cannot use mutating member on immutable value: 'self' is immutable | value of type 'immutable.S' has no member 'm' | value of type 'immutable.S' has no member 'm' | value of type 'immutable.S' has no member 'm'
@available(*, unavailable) struct Never1 { init() {} }
@available(*, unavailable) func never() {}
@available(swift, obsoleted: 4) struct Old { init() {} }
@available(swift, introduced: 6) func later() {}
func u1(_ x: Never1) {}  // ! 'Never1' is unavailable
func u2() -> Never1? { nil }  // ! 'Never1' is unavailable
func u3() { let x: Never1? = nil; _ = x }  // ! 'Never1' is unavailable
var u4: [Never1] = []  // ! 'Never1' is unavailable
struct U5 { var x: Old? }  // ! 'Old' is unavailable
func u6() { later() }  // ! 'later' is unavailable
func u7() { never() }  // ! 'never' is unavailable
@available(*, unavailable) func u8() { never() }  // ! 'never' is unavailable
@available(swift, obsoleted: 4) func u9(_ x: Never1) {}  // ! 'Never1' is unavailable
extension Never1 {}  // ! 'Never1' is unavailable
typealias U10 = Never1  // ! 'Never1' is unavailable
@available(foo, *) func u11() {}  // ! unknown platform or option 'foo' in '@available' attribute
@available(foo, unavailable) func u12() {}
@available(foo 10, *) func u13() {}
