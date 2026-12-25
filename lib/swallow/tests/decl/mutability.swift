protocol P1 { var g: Int { get }; var mg: Int { mutating get }; var s: Int { get set }; var ns: Int { get nonmutating set }; subscript(i: Int) -> Int { get set }; mutating func m(); func n() }
func a2(_ p: any P1) { _ = p.g }
func a3(_ p: any P1) { _ = p.mg }  // ! value of type 'mutability.P1' has no member 'mg'
func a4(_ p: any P1) { p.s = 1 }  // ! cannot assign to property: 'p' is a 'let' constant
func a5(_ p: any P1) { p.ns = 1 }
func a6(_ p: any P1) { p[1] = 1 }  // ! cannot assign to property: 'p' is a 'let' constant
func a7(_ p: any P1) { p.m() }  // ! cannot use mutating member on immutable value: 'p' is a 'let' constant
func a8() { let p: any P1; p.s = 1 }  // ! cannot assign to property: 'p' is a 'let' constant
func a9(_ p: inout any P1) { p.s = 1; p[1] = 2; p.m(); _ = p.mg }
struct S10 { var x: Int { mutating get { 1 } }; subscript(i: Int) -> Int { mutating get { 1 } } }
func a11(_ s: S10) { _ = s.x }  // ! value of type 'mutability.S10' has no member 'x'
func a12(_ s: S10) { _ = s[1] }  // ! no subscript of 'mutability.S10' takes arguments of type (Swift.Int)
func a13() { _ = S10().x }  // ! value of type 'mutability.S10' has no member 'x'
func a14() { var s = S10(); _ = s.x; _ = s[1] }
struct S15 { var a = 1; func f() { a = 2 } }  // ! cannot assign to property: 'self' is immutable
struct S16 { var a = 1; func f() { self.a += 2 } }  // ! left side of mutating operator isn't mutable: 'self' is immutable
struct S17 { var a = 1; func f() { self = S17() } }  // ! cannot assign to value: 'self' is immutable
struct S18 { var a = 1; mutating func f() { a = 2 } ; func g() { f() } }  // ! cannot use mutating member on immutable value: 'self' is immutable
class C19 { let a = 1; func f() { a = 2 } }  // ! cannot assign to property: 'a' is a 'let' constant
class C20 { let a: Int; init() { a = 2 } }
struct S21 { let a = 1; init() { a = 2 } }
class C22 { var a = 1; func f() { self = C22() } }  // ! cannot assign value of type 'mutability.C22' to type 'mutability.C22'
func a23(_ x: Int) { x = 1 }  // ! cannot assign to value: 'x' is a 'let' constant
func a24(_ x: Int) { x += 1 }  // ! left side of mutating operator isn't mutable: 'x' is a 'let' constant
func a25() { for i in 0..<3 { i = 1 } }  // ! cannot assign to value: 'i' is a 'let' constant
func a26() { let (a, b) = (1, 2); a = b }  // ! cannot assign to value: 'a' is a 'let' constant
func a27(_ o: Int?) { if let o { o = 1 } }  // ! cannot assign to value: 'o' is a 'let' constant
func a28(_ o: Int?) { if var o { o = 1; _ = o } }
func a29(_ x: inout Int) {}
func a30() { let y = 1; a29(&y) }  // ! cannot pass immutable value as inout argument: 'y' is a 'let' constant
func a31(_ y: Int) { a29(&y) }  // ! cannot pass immutable value as inout argument: 'y' is a 'let' constant
func a32() { a29(&1) }  // ! cannot pass immutable value as inout argument
func a33(_ s: S15) { a29(&s.a) }  // ! cannot pass immutable value as inout argument: 's' is a 'let' constant
struct S34 { private(set) var p = 1; var c: Int { 1 } }
func a35() { var s = S34(); a29(&s.c) }  // ! cannot pass immutable value as inout argument: 'c' is a get-only property
func a36() { [1, 2].append(3) }  // ! cannot use mutating member on immutable value
func a37() { let a = [1]; a[0] = 2 }  // ! cannot assign to property: 'a' is a 'let' constant
func a38() { (1, 2).0 = 3 }  // ! cannot assign value of type 'Swift.Int' to type 'Swift.Int'
func a39() { let f = 1; f.negate() }  // ! cannot use mutating member on immutable value: 'f' is a 'let' constant
func a40() { var t = (1, 2); t.0 = 3; _ = t }
