enum F: Error { case a, b(Int) }
struct T1 {
let a: Int, b: Int
init() { a = 1 }
init(x: Int) { self.a = x; self.b = x; self.a = 2 }
mutating func m() { a = 2 }  // ! cannot assign to property: 'a' is a 'let' constant
var c: Int { didSet { c = 1; a = 1 } }  // ! cannot assign to property: 'a' is a 'let' constant
}
func a1(_ x: Int, _ y: String, z: Double = 1) -> Int { 1 }
func a2() {
let x: String = a1(1, "a")  // ! cannot convert value of type 'Swift.Int' to specified type 'Swift.String'
let y = a1("a", 1)  // ! no way to call this with arguments of type (Swift.String, Swift.Int)
let z = a1(1, "a", z: "b")  // ! no way to call this with arguments of type (Swift.Int, Swift.String, Swift.String)
let w: Int = a1(1, "a", z: 1.5) + 1.5  // ! operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.Double'
_ = (x, y, z, w)
}
func a3() {
let a: [Int] = ["a"]  // ! cannot convert value of type '[Swift.String]' to specified type '[Swift.Int]'
let b: [String: Int] = ["a": "b"]  // ! cannot convert value of type '[Swift.String : Swift.String]' to specified type '[Swift.String : Swift.Int]'
let c: Set<Int> = [1, "a"]  // ! cannot convert value of type '[Any]' to specified type 'Swift.Set<Swift.Int>'
let d: (Int, String) = ("a", 1)  // ! cannot convert value of type '(Swift.String, Swift.Int)' to specified type '(Swift.Int, Swift.String)'
let e: [Int] = [1, nil]  // ! cannot convert value of type '[Swift.Int?]' to specified type '[Swift.Int]'
let f: Int? = "a"  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Int?'
_ = (a, b, c, d, e, f)
}
func a4(_ o: Int?) {
let a: Int = o  // ! cannot convert value of type 'Swift.Int?' to specified type 'Swift.Int'
let b = o + 1  // ! operator '+' cannot be applied to operands of type 'Swift.Int?' and 'Swift.Int'
let c = o.count  // ! value of type 'Swift.Int?' has no member 'count'
o.map { $0.foo }  // ! no way to call this with arguments of type ((_) -> _)
let d: String = o ?? 1  // ! cannot convert value of type 'Swift.Int' to specified type 'Swift.String'
let e = o?.foo  // ! value of type 'Swift.Int' has no member 'foo'
let f = o!.foo  // ! value of type 'Swift.Int' has no member 'foo'
let g = 1!  // ! cannot unwrap a value of non-optional type 'Swift.Int'
let h = 1?.x  // ! cannot unwrap a value of non-optional type 'Swift.Int'
if o { }  // ! cannot convert value of type 'Swift.Int?' to condition type 'Swift.Bool'
_ = (a, b, c, d, e, f, g, h)
}
func a5(_ s: String) {
s[0]  // ! no subscript of 'Swift.String' takes arguments of type (Swift.Int)
s.foo  // ! value of type 'Swift.String' has no member 'foo'
s.foo()  // ! value of type 'Swift.String' has no member 'foo'
s.count = 1  // ! cannot assign to property: 'count' is a get-only property
s.count()  // ! cannot call value of non-function type 'Swift.Int'
s(1)  // ! cannot call value of non-function type 'Swift.String'
String.foo  // ! type 'Swift.String' has no member 'foo'
s.uppercased  // ! function is unused
s + 1  // ! operator '+' cannot be applied to operands of type 'Swift.String' and 'Swift.Int'
s - s  // ! operator '-' cannot be applied to operands of type 'Swift.String' and 'Swift.String'
s == 1  // ! operator '==' cannot be applied to operands of type 'Swift.String' and 'Swift.Int'
s < 1  // ! operator '<' cannot be applied to operands of type 'Swift.String' and 'Swift.Int'
!s  // ! operator '!' cannot be applied to an operand of type 'Swift.String'
-s  // ! operator '-' cannot be applied to an operand of type 'Swift.String'
s && true  // ! operator '&&' cannot be applied to operands of type 'Swift.String' and 'Swift.Bool'
s ? 1 : 2  // ! result values in '? :' expression have mismatching types 'Swift.Int' and 'Swift.Int'
}
func a6(_ e: F) {
switch e { case .a: break; case .c: break }  // ! type 'mixtures.F' has no member 'c'
switch e { case .b: break }  // ? switch must be exhaustive
switch e { case .b(let x, let y): _ = (x, y); default: break }  // ! tuple pattern has the wrong length for enum element 'b'
switch e { case .a(1): break; default: break }  // ! enum element 'a' has no associated values
if e == .a { }  // ! operator '==' cannot be applied to operands of type 'mixtures.F' and '_'
if case .b = e { }
if case F.z = e { }  // ! type 'mixtures.F' has no member 'z'
let x: F = .q  // ! type 'mixtures.F' has no member 'q'
let y: F = .b  // ! cannot convert value of type '<<error type>>' to specified type 'mixtures.F'
let z = F.b("a")  // ! no way to call this with arguments of type (Swift.String)
_ = (x, y, z)
}
func a7() {
let f = { x in x }  // ! pattern cannot match values of type '(<<error type>>) -> <<error type>>'
let g = { $0 + $1 }  // ! ambiguous use of '+(_:_:)'
let h: (Int) -> Int = { "a" }  // ! contextual closure type '(Swift.Int) -> Swift.Int' expects 1 argument, but 0 were used in closure body
let i: (Int) -> Int = { x, y in x }  // ! contextual closure type '(Swift.Int) -> Swift.Int' expects 1 argument, but 2 were used in closure body
let j: () -> Int = { $0 }  // ! contextual closure type '() -> Swift.Int' expects 0 arguments, but 1 was used in closure body
let k: (Int, Int) -> Int = { $0 }  // ! contextual closure type '(Swift.Int, Swift.Int) -> Swift.Int' expects 2 arguments, but 1 was used in closure body
let l: (Int) -> Void = { return $0 }  // ! cannot convert value of type '(<<error type>>) -> <<error type>>' to specified type '(Swift.Int) -> ()'
_ = (f, g, h, i, j, k, l)
}
func a8() {
[1, 2].map { $0.foo }  // ! no way to call this with arguments of type ((_) -> _)
[1, 2].map { "\($0)" }.foo  // ! value of type '[Swift.String]' has no member 'foo'
[1, 2].filter { $0 }  // ! no way to call this with arguments of type ((_) -> _)
[1, 2].reduce(0) { $0 + "a" }  // ! no way to call this with arguments of type (Swift.Int, (Swift.String) -> Swift.String)
[1, 2].sorted { $0 }  // ! no way to call this with arguments of type ((_) -> _)
[1, 2].forEach { x, y in }  // ! no way to call this with arguments of type ((_, _) -> ())
[1, 2].map(foo)  // ! cannot find 'foo' in scope
[1, 2].map(\.foo)  // ! no way to call this with arguments of type (_)
["a"].joined(1)  // ! no way to call this with arguments of type (Swift.Int)
[1].contains("a")  // ! no way to call this with arguments of type (Swift.String)
[T1(), T1()].sorted()  // ! no way to call this with arguments of type ()
[T1(x: 1)].contains(T1(x: 1))  // ! no way to call this with arguments of type (mixtures.T1)
}
func a9<T>(_ t: T) {
t.foo  // ! value of type 'A' has no member 'foo'
t == t  // ! operator '==' cannot be applied to operands of type 'A' and 'A'
t + t  // ! operator '+' cannot be applied to operands of type 'A' and 'A'
let x: Int = t  // ! cannot convert value of type 'A' to specified type 'Swift.Int'
let y = t as Int  // ! pattern cannot match values of type '<<error type>>'
let z: T = 1  // ! cannot convert value of type 'Swift.Int' to specified type 'A'
T()  // ! no way to call this with arguments of type ()
T.foo  // ! type 'A' has no member 'foo'
T.self.foo  // ! type 'A' has no member 'foo'
_ = (x, y, z)
}
func b1<T: Equatable, U: Collection>(_ t: T, _ u: U) where U.Element == T {
t < t  // ! operator '<' cannot be applied to operands of type 'A' and 'A'
u.first == 1  // ! operator '==' cannot be applied to operands of type 'A?' and 'Swift.Int'
u[0]  // ! no subscript of 'B' takes arguments of type (Swift.Int)
u.count + "a"  // ! operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
u.sorted()  // ! no way to call this with arguments of type ()
let x: [Int] = Array(u)  // ! cannot convert value of type '[A]' to specified type '[Swift.Int]'
let y: U = u.dropFirst()  // ! cannot convert value of type 'B.SubSequence' to specified type 'B'
let z: U.Index = 0  // ! cannot convert value of type 'Swift.Int' to specified type 'B.Index'
_ = (x, y, z)
}
func b2() {
b1(1, ["a"])  // ! no way to call this with arguments of type (Swift.Int, [Swift.String])
b1(T1(), [T1()])  // ! no way to call this with arguments of type (mixtures.T1, [mixtures.T1])
b1(1, 2)  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
b1<Int, [Int]>(1, [1])
a9<Int>(1)
let f = a9  // ! pattern cannot match values of type '(<<error type>>) -> ()'
_ = f
let g: (Int) -> Void = a9
g("a")  // ! no way to call this with arguments of type (Swift.String)
}
func b3() throws(F) {
throw 1  // ! cannot convert value of type 'Swift.Int' to thrown error type 'mixtures.F'
throw F.c  // ! type 'mixtures.F' has no member 'c'
throw F.a
throw "x"  // ! cannot convert value of type 'Swift.String' to thrown error type 'mixtures.F'
}
func b4() {
try b3()  // ? errors thrown from here are not handled
b3()  // ? call can throw, but it is not marked with 'try' and the error is not handled
do { try b3() } catch F.a { }  // ? errors thrown from here are not handled because the enclosing catch is not exhaustive
do { try b3() } catch let e as String { _ = e }  // ? errors thrown from here are not handled because the enclosing catch is not exhaustive
let x = try? b3()
x.foo  // ! value of type '()?' has no member 'foo'
let y = try! a1("a", 1)  // ! no way to call this with arguments of type (Swift.String, Swift.Int)
_ = y
try 1
}
protocol W {
var v: Int { get }
func f() -> Self
static func s()
associatedtype A
func g(_ a: A)
}
func b5(_ w: any W) {
w.v = 1  // ! cannot assign to property: 'v' is a get-only property
w.f().foo  // ! value of type 'mixtures.W' has no member 'foo'
w.s()  // ! static member 's' cannot be used on instance of type 'mixtures.W'
W.s()  // ! type 'mixtures.W' has no member 's'
w.g(1)  // ! value of type 'mixtures.W' has no member 'g'
let x: W = w
let y = w == w  // ! operator '==' cannot be applied to operands of type 'mixtures.W' and 'mixtures.W'
let z: any W.A = 1  // ! 'A' is not a member type of type 'mixtures.W'
_ = (x, y, z)
}
class K {  // ! class 'K' has no initializers
let a = 1
var b: Int
weak var c: Int?  // ! 'weak' may only be applied to class and class-bound protocol types, not 'Swift.Int'
weak let d: K  // ! 'weak' variable should have optional type 'mixtures.K?'
unowned var e: K?
lazy var f: Int  // ! lazy properties must have an initializer
func g() {
self = K()  // ! no way to call this with arguments of type ()
super.g()  // ! 'super' members cannot be referenced in a root class
a = 2  // ! cannot assign to property: 'a' is a 'let' constant
b = "a"  // ! cannot assign value of type 'Swift.String' to type 'Swift.Int'
}
}
class J: K {
override func h() { }  // ! 'h()' does not override any member of its superclass
func g() { }  // ! overriding declaration requires an 'override' keyword
override var a: Int { 1 }  // ! cannot override immutable 'let' property 'a' with the getter of a 'var'
override init() { }  // ! 'init()' does not override any member of its superclass
}
func b6(_ k: K) {
k.a = 1  // ! cannot assign to property: 'a' is a 'let' constant
k.zz = 1  // ! value of type 'mixtures.K' has no member 'zz'
K.g()  // ! no way to call this with arguments of type ()
K.g(k)  // ! function is unused
K().g(1)  // ! no way to call this with arguments of type ()
let j: J = k  // ! cannot convert value of type 'mixtures.K' to specified type 'mixtures.J'
let l = k as J  // ! pattern cannot match values of type '<<error type>>'
let m = k as! String
let n: K = J()
_ = (j, l, m, n)
k === 1  // ! operator '===' cannot be applied to operands of type 'mixtures.K' and 'Swift.Int'
k == k  // ! operator '==' cannot be applied to operands of type 'mixtures.K' and 'mixtures.K'
k is Int
k as? Int
}
func b7() {
for i in 5 { }  // ! for-in loop requires 'Swift.Int' to conform to 'Sequence'
for i in "a" { i + 1 }  // ! operator '+' cannot be applied to operands of type 'Swift.Character' and 'Swift.Int'
for (a, b) in [1] { }  // ! tuple pattern has the wrong length for tuple type 'Swift.Int'
for i: String in [1] { }  // ! for-in loop requires '[Swift.Int]' to conform to 'Sequence'
for case let i? in [1] { }  // ! '?' pattern cannot match values of type 'Swift.Int'
while 1 { }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
repeat { } while "a"  // ! cannot convert value of type 'Swift.String' to condition type 'Swift.Bool'
guard 1 else { return }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
guard true else { }
if let x = 1 { }
if 1 == 1.5 { }
for i in 0..<"a" { }  // ! operator '..<' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
for i in stride(from: 0, to: 1) { }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
}
func b8(_ x: inout Int, _ y: Int) {
b8(1, 1)  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
b8(&y, 1)  // ! cannot pass immutable value as inout argument: 'y' is a 'let' constant
b8(x, 1)  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
b8(&x, &x)  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
y = 1  // ! cannot assign to value: 'y' is a 'let' constant
y += 1  // ! left side of mutating operator isn't mutable: 'y' is a 'let' constant
x += "a"  // ! operator '+=' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
let z = &x  // ! '&' may only be used to pass an argument to an inout parameter
_ = z
(x, y) = (1, 2)  // ! cannot assign value of type '(Swift.Int, Swift.Int)' to type '(inout Swift.Int, Swift.Int)'
1 = x  // ! cannot assign value of type 'Swift.Int' to type 'Swift.Int'
x + 1 = 2  // ! cannot assign value of type 'Swift.Int' to type 'Swift.Int'
a1(1, "") = 1  // ! cannot assign value of type 'Swift.Int' to type 'Swift.Int'
[1][0] = 2  // ! cannot assign value of type 'Swift.Int' to type 'Swift.Int'
}
