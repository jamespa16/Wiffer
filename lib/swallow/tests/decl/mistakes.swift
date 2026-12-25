// Slips people make, one to a line, several kinds that a changed token doesn't make.
struct P { var a = 1; let b = 2; private var c = 3; mutating func up() { a += 1 }; static func s() { } }
class K { var n = 0; init() { }; func m() { } }
protocol Q { var v: Int { get }; func r() -> Int }
enum E: Error { case x, y(Int) }
func a1() { let p = P(); p.a = 2 }  // ! cannot assign to property: 'p' is a 'let' constant
func a2() { let p = P(); p.up() }  // ! cannot use mutating member on immutable value: 'p' is a 'let' constant
func a3(_ p: P) { p.a = 2 }  // ! cannot assign to property: 'p' is a 'let' constant
func a4() { var p = P(); p.b = 3; _ = p.c }  // ! cannot assign to property: 'b' is a 'let' constant | value of type 'mistakes.P' has no member 'c'
func a5() { P().up() }  // ! cannot use mutating member on immutable value
func a6() { P.up(); P().s() }  // ! no way to call this with arguments of type () | static member 's' cannot be used on instance of type 'mistakes.P'
func a7() { K.m(); K().n() }  // ! cannot call value of non-function type 'Swift.Int' | no way to call this with arguments of type ()
func a8() -> Int { if true { return 1 } }
func a9() -> Int { let x: Int; if false { x = 1 } else { return 2 }; return x }
struct B1: Q { var v: Int { 1 } }  // ! type 'mistakes.B1' does not conform to protocol 'Q': nothing witnesses 'r()'
struct B2: Q { func r() -> Int { 1 }; var v: String { "" } }  // ! type 'mistakes.B2' does not conform to protocol 'Q': nothing witnesses 'v'
func b3(_ e: E) -> Int { switch e { case .x: 1 } }  // ! switch must be exhaustive: add missing case '.y(_)'
func b4(_ n: Int) -> Int { switch n { case 0: return 1 } }  // ! switch must be exhaustive: add missing case '_'
func b5(_ n: Int?) -> Int { n + 1 }  // ! operator '+' cannot be applied to operands of type 'Swift.Int?' and 'Swift.Int'
func b6() throws { }
func b7() { b6() }  // ! call can throw but is not marked with 'try'
func b8() { try b6() }  // ! errors thrown from here are not handled
func b9() throws(E) { try b6() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'mistakes.E'
func c1(_ q: Q) -> Int { q.r }  // ! cannot convert value of type '() -> Swift.Int' to return type 'Swift.Int'
func c2(_ q: any Q) -> Q.Type { type(of: q) }
func c3() { for i in 5 { } }  // ! for-in loop requires 'Swift.Int' to conform to 'Sequence'
func c4() { var a = [1]; a.append("x"); a[0] = nil; a["k"] = 1 }  // ! cannot assign value of type '_' to type 'Swift.Int' | no subscript of '[Swift.Int]' takes arguments of type (Swift.String) | no way to call this with arguments of type (Swift.String)
func c5() { let s = "abc"; _ = s[0]; _ = s.length }  // ! no subscript of 'Swift.String' takes arguments of type (Swift.Int) | value of type 'Swift.String' has no member 'length'
func c6() { let x = 1; let x = 2; _ = x }  // ! invalid redeclaration of 'x'
func c7() { let f = { x in x }; _ = f }  // ! pattern cannot match values of type '(<<error type>>) -> <<error type>>'
func c8() -> String { "a" + 1 }  // ! operator '+' cannot be applied to operands of type 'Swift.String' and 'Swift.Int'
func c9() -> Int { 1.5 }  // ! cannot convert value of type 'Swift.Double' to return type 'Swift.Int'
func d1() -> Double { let i = 1; return i * 2.0 }  // ! operator '*' cannot be applied to operands of type 'Swift.Int' and 'Swift.Double'
func d2() { let u: UInt8 = 256; let v: UInt = -1; _ = (u, v) }
func d3() { K().m; 1 + 2; "s" }  // ! ambiguous use of 'm()'
func d4() { guard let x = Optional(1) else { }; _ = x }
func d5(_ x: Int) { x = 2; x += 1 }  // ! cannot assign to value: 'x' is a 'let' constant | left side of mutating operator isn't mutable: 'x' is a 'let' constant
func d6<T>(_ a: T, _ b: T) -> Bool { a == b }  // ! operator '==' cannot be applied to operands of type 'A' and 'A'
func d7() { let d = ["a": 1]; let n: Int = d["a"]; _ = n }  // ! cannot convert value of type 'Swift.Int?' to specified type 'Swift.Int'
func d8() { let c: Character = "ab"; _ = c }  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Character'
func d9(_ x: inout Int) { d9(x); d9(&1); let y = 1; d9(&y) }  // ! cannot pass immutable value as inout argument | cannot pass immutable value as inout argument: 'y' is a 'let' constant | no way to call this with arguments of type (Swift.Int)
extension P { var z = 1; init(q: Int) { b = q } }  // ! extensions must not contain stored properties
extension K { init(z: Int) { }; deinit { } ; override func m() { } }  // ! 'm()' does not override any member of its superclass | deinitializers may only be declared within a class or noncopyable type | designated initializer cannot be declared in an extension of 'K'; did you mean this to be a convenience initializer? | invalid redeclaration of 'm()'
class L: K { func m() { }; init(l: Int) { }; override func zz() { }; override var n: Int }  // ! 'zz()' does not override any member of its superclass | cannot override with a stored property 'n' | overriding declaration requires an 'override' keyword
class M: K { override init() { n = 1; super.init() }; override func m() -> Int { 1 } }  // ! 'm()' does not override any member of its superclass
struct N { var x: N?; var y: Int = self.z; let z = 1 }  // ! cannot find 'self' in scope | value type 'N' cannot have a stored property that recursively contains it
enum R: Int { case a = 1, b = 1, c = "x" }  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Int' | raw value for enum case is not unique
func e1() { let r = R(rawValue: "1"); if r == .q { } }  // ! no way to call this with arguments of type (Swift.String)
func e2(_ k: K?) { k.m(); k!.m()!; if k { }; if let k = k!.n { } }  // ! cannot convert value of type 'mistakes.K?' to condition type 'Swift.Bool' | cannot unwrap a value of non-optional type '()' | value of type 'mistakes.K?' has no member 'm'
func e3() { let t = (1, "a"); _ = t.2; let (a, b, c) = t; _ = (a, b, c) }  // ! tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.String)' | value of type '(Swift.Int, Swift.String)' has no member '2'
func e4() { while 1 { }; if 1 == "1" { }; repeat { } while "x" }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool' | cannot convert value of type 'Swift.String' to condition type 'Swift.Bool' | operator '==' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func e5() { return 1 }  // ! cannot convert value of type 'Swift.Int' to return type '()'
func e6() -> Int { return }  // ! non-void function should return a value
func e7() { defer { return }; break }  // ! 'return' cannot transfer control out of a defer statement | unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func e8(a: Int, b: Int = 1) { e8(1); e8(b: 1, a: 2); e8(a: 1, c: 2); e8(a: 1, 2) }  // ! no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int) | no way to call this with arguments of type (Swift.Int, Swift.Int)
func e9() { let a: [Int] = [1, "b"]; let b: [String: Int] = ["a": "b"]; let c = []; _ = (a, b, c) }  // ! cannot convert value of type '[Any]' to specified type '[Swift.Int]' | cannot convert value of type '[Swift.String : Swift.String]' to specified type '[Swift.String : Swift.Int]' | empty collection literal requires an explicit type
func f1() { let x = nil; let y = [:]; var z; _ = (x, y) }  // ! 'nil' requires a contextual type | conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable | empty collection literal requires an explicit type | type annotation missing in pattern
func f2(_ s: String) { s.append("x"); s += "y" }  // ! cannot use mutating member on immutable value: 's' is a 'let' constant | left side of mutating operator isn't mutable: 's' is a 'let' constant
func f3() { K() = K(); K().n = 1; self.x = 1 }  // ! cannot assign value of type 'mistakes.K' to type 'mistakes.K' | cannot find 'self' in scope
func f4() { let f: (Int) -> Int = { $0 + $1 }; let g: () -> Int = { $0 }; let h: (Int, Int) -> Int = { 1 }; _ = (f, g, h) }  // ! contextual closure type '() -> Swift.Int' expects 0 arguments, but 1 was used in closure body | contextual closure type '(Swift.Int) -> Swift.Int' expects 1 argument, but 2 were used in closure body | contextual closure type '(Swift.Int, Swift.Int) -> Swift.Int' expects 2 arguments, but 0 were used in closure body
func f5(_ x: Any) { x.foo(); x + 1; let i: Int = x; _ = i }  // ! cannot convert value of type 'Any' to specified type 'Swift.Int' | operator '+' cannot be applied to operands of type 'Any' and 'Swift.Int' | value of type 'Any' has no member 'foo'
