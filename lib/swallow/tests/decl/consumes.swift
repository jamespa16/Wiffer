struct N: ~Copyable { var x = 1; let y = 2; var c: Int { 1 }; consuming func f() { _ = consume self } }
struct S { var a = [1]; let b = 2; var c: Int { 1 } }
class K { var s = S(); func f() { _ = consume s; _ = consume self } }  // ! 'consume' can only be used to partially consume storage of a noncopyable type
var g = S()
let h = S()
func f() -> S { S() }
func a1() { let s = S(); _ = consume s }
func a2(_ s: S) { _ = consume s }
func a3() { let s = S(); _ = consume s.a }  // ! 'consume' can only be used to partially consume storage of a noncopyable type
func a4() { _ = consume g }
func a5() { _ = consume h }
func a6() { _ = consume f() }  // ! 'consume' can only be used to partially consume storage of a noncopyable type
func a8(_ k: K) { _ = consume k.s }  // ! 'consume' can only be used to partially consume storage of a noncopyable type
func a9(_ s: S) { _ = consume s.c }  // ! 'consume' can only be used to partially consume storage of a noncopyable type
func b1() { let n = N(); _ = consume n.x }  // ! 'consume' can only be used to partially consume storage of a noncopyable type
func b2() { let n = N(); _ = consume n.c }  // ! 'consume' can only be used to partially consume storage of a noncopyable type
func b3(_ s: inout S) { _ = consume s; s = S() }
func b4(_ a: [Int]) { _ = consume a[0] }  // ! 'consume' can only be used to partially consume storage of a noncopyable type
func b6(_ a: S?) { _ = consume a!; if let b = consume a { _ = b } }  // ! 'consume' can only be applied to a local binding ('let', 'var', or parameter)
func b7(_ a: S) { _ = copy a; _ = copy f(); _ = copy a.a }  // ! 'copy' can only be applied to a local binding ('let', 'var', or parameter) | 'copy' can only be applied to a local binding ('let', 'var', or parameter)
func b8() { let n = N(); _ = copy n }  // ! 'copy' cannot be applied to noncopyable types
func b9(_ a: S) { _ = consume a.a.count }  // ! 'consume' can only be used to partially consume storage of a noncopyable type
struct T { static var s = S(); func f() { _ = consume T.s } }  // ! 'consume' can only be applied to a local binding ('let', 'var', or parameter)
func c1() { let (a, b) = (S(), 1); _ = consume a; _ = consume b }
func c2() { _ = consume f }
func c3() { lazy var z = S(); _ = consume z; var w: S { S() }; _ = consume w; var v = S() { didSet { } }; _ = consume v; v = S() }
func c4() { var t = (S(), 1); _ = consume t.0; t = (S(), 2) }  // ! 'consume' can only be applied to a local binding ('let', 'var', or parameter)
func c6() { let s = S(); let q = { _ = consume s }; q() }
