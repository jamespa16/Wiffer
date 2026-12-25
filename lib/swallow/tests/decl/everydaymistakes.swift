// Wrong programs of the everyday kind: each line has one mistake.
struct P1 { var a = 1; let b = 2; func f(_ x: Int, by y: Int = 1) -> Int { x }; mutating func g() { a += 1 }; static func s() { } }
class K1 { var n: Int; init(n: Int) { self.n = n }; func m() -> Self { self } }; class K2: K1 { }
enum E1 { case one, two(Int), three(x: String) }; protocol Q1 { associatedtype T; func q() -> T }
func a01(_ p: P1) { p.a = 2 }  // ! cannot assign to property: 'p' is a 'let' constant
func a02(_ p: P1) { p.g() }  // ! cannot use mutating member on immutable value: 'p' is a 'let' constant
func a03() { var p = P1(); p.b = 3; _ = p }  // ! cannot assign to property: 'b' is a 'let' constant
func a04(_ p: P1) -> Int { p.f(1, 2) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
func a05(_ p: P1) -> Int { p.f(by: 1) }  // ! no way to call this with arguments of type (Swift.Int)
func a06(_ p: P1) -> String { p.f(1) }  // ! cannot convert value of type 'Swift.Int' to return type 'Swift.String'
func a07(_ p: P1) { p.s() }  // ! static member 's' cannot be used on instance of type 'everydaymistakes.P1'
func a08() -> P1 { P1(b: 2) }  // ! no way to call this with arguments of type (Swift.Int)
func a09(_ e: E1) -> Int { switch e { case .one: 1; case .two(let i): i } }  // ! switch must be exhaustive: add missing case '.three(x: _)'
func a10(_ e: E1) -> Int { switch e { case .one: return 1; case .two(let i, let j): return i; default: return 0 } }  // ! tuple pattern has the wrong length for enum element 'two'
func a11(_ e: E1) -> Bool { e == .one }  // ! operator '==' cannot be applied to operands of type 'everydaymistakes.E1' and '_'
func a12() { let x: Int = "a"; _ = x }  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Int'
func a13() { let x = [1, 2].map { $0.foo }; _ = x }  // ! no way to call this with arguments of type ((_) -> _)
func a14() { let x = ["a": 1]; let y: Int = x["a"]; _ = y }  // ! cannot convert value of type 'Swift.Int?' to specified type 'Swift.Int'
func a15(_ o: Int?) -> Int { o + 1 }  // ! operator '+' cannot be applied to operands of type 'Swift.Int?' and 'Swift.Int'
func a16(_ o: P1?) -> Int { o.a }  // ! value of type 'everydaymistakes.P1?' has no member 'a'
func a17() { for i in 5 { _ = i } }  // ! for-in loop requires 'Swift.Int' to conform to 'Sequence'
func a18() { if 1 { } }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
func a19() { let f: (Int) -> Int = { x, y in x }; _ = f }  // ! contextual closure type '(Swift.Int) -> Swift.Int' expects 1 argument, but 2 were used in closure body
func a20() { let f: (Int) -> Int = { "\($0)" }; _ = f }  // ! cannot convert value of type '(<<error type>>) -> Swift.String' to specified type '(Swift.Int) -> Swift.Int'
func a21() throws { a22() }; func a22() throws { }  // ! call can throw but is not marked with 'try'
func a23() { do { try a22() } catch let e as Int { _ = e } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func a24() { try a22() }  // ! errors thrown from here are not handled
func a25(_ q: any Q1) -> Int { q.q() }  // ! cannot convert value of type 'Any' to return type 'Swift.Int'
func a26<T: Q1>(_ t: T) -> Int { t.q() }  // ! cannot convert value of type 'A.T' to return type 'Swift.Int'
func a27<T>(_ a: T, _ b: T) -> Bool { a == b }  // ! operator '==' cannot be applied to operands of type 'A' and 'A'
func a28() { a27(1, "a") }  // ! no way to call this with arguments of type (Swift.Int, Swift.String)
func a29() { _ = K2(n: 1).m() as Int }  // ! cannot convert value of type 'everydaymistakes.K2' to type 'Swift.Int' in coercion
func a30() { _ = K1() }  // ! no way to call this with arguments of type ()
func a31() { let k: K2 = K1(n: 1); _ = k }  // ! cannot convert value of type 'everydaymistakes.K1' to specified type 'everydaymistakes.K2'
func a32() { let (a, b) = (1, 2, 3); _ = (a, b) }  // ! tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.Int, Swift.Int)'
func a33() -> Int { let x = 1 }
func a34() -> Int { return }  // ! non-void function should return a value
func a35() { return 1 }  // ! cannot convert value of type 'Swift.Int' to return type '()'
func a36() { let x = 1; x = 2 }  // ! cannot assign to value: 'x' is a 'let' constant
func a37() { let a = [1, "a"]; _ = a }  // ! heterogeneous collection literal could only be inferred to '[Any]'; add explicit type annotation if this is intentional
func a38() { let a: [Int] = [1, "a"]; _ = a }  // ! cannot convert value of type '[Any]' to specified type '[Swift.Int]'
func a39() { let n = nil; _ = n }  // ! 'nil' requires a contextual type
func a40() { _ = [].first }
func a41(_ x: Int) { x += 1 }  // ! left side of mutating operator isn't mutable: 'x' is a 'let' constant
func a42(_ x: inout Int) { }; func a43() { var i = 1; a42(i) }  // ! no way to call this with arguments of type (Swift.Int)
func a44() { let i = 1; a42(&i) }  // ! cannot pass immutable value as inout argument: 'i' is a 'let' constant
func a45() { a42(&1) }  // ! cannot pass immutable value as inout argument
func a46() { _ = 1 + 2.5 + "a" }  // ! operator '+' cannot be applied to operands of type 'Swift.Double' and 'Swift.String'
func a47() { let x: UInt8 = 256; _ = x }
func a48(_ s: String) -> Character { s[0] }  // ! no subscript of 'Swift.String' takes arguments of type (Swift.Int)
func a49() { while let x = 5 { _ = x } }
func a50() { guard let x = Int("1") else { }; _ = x }
func a51() { break }  // ! unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func a52() { defer { return } }  // ! 'return' cannot transfer control out of a defer statement
func a53() { let c = { (x: Int) in x }; _ = c("a") }  // ! no way to call this with arguments of type (Swift.String)
func a54() { _ = P1.init.a }  // ! value of type '(Swift.Int) -> everydaymistakes.P1' has no member 'a'
func a55() { print(undefined) }  // ! cannot find 'undefined' in scope
func a56() { let x = x; _ = x }  // ! cannot find 'x' in scope
func a57(_ a: [Int]) { a.append(1) }  // ! cannot use mutating member on immutable value: 'a' is a 'let' constant
func a58(_ a: [Int]) { _ = a.sorted(by: { $0 }) }  // ! no way to call this with arguments of type ((_) -> _)
func a59(_ a: [P1]) { _ = a.sorted() }  // ! no way to call this with arguments of type ()
func a60(_ a: [P1]) { _ = a.max(by: \.a) }  // ! failed to produce a type for this expression
func a61() { let s: some Q1 = 1; _ = s }  // ! cannot convert value of type 'Swift.Int' to specified type '<<opaque return type of everydaymistakes.a61().s>>.0'
struct A62: Q1 { }  // ! type 'everydaymistakes.A62' does not conform to protocol 'Q1': can't infer 'T' | type 'everydaymistakes.A62' does not conform to protocol 'Q1': nothing witnesses 'q()'
struct A63: Q1 { func q() { }; func q() -> Int { 1 } }  // ! type 'everydaymistakes.A63' does not conform to protocol 'Q1': 'T' could be more than one type
class A64: K1 { override func z() { } }  // ! 'z()' does not override any member of its superclass
class A65: K1 { func m() -> Self { self } }  // ! overriding declaration requires an 'override' keyword
class A66: K1 { var z: Int }  // ! class 'A66' has no initializers
class A67: K1 { init() { } }
struct A68 { var x: Int; init() { self.x = "a" } }  // ! cannot assign value of type 'Swift.String' to type 'Swift.Int'
struct A69 { let a: A69 }  // ! value type 'A69' cannot have a stored property that recursively contains it
func a70(_ x: Any) { _ = x + 1 }  // ! operator '+' cannot be applied to operands of type 'Any' and 'Swift.Int'
func a71(_ x: Any) { let y: Int = x; _ = y }  // ! cannot convert value of type 'Any' to specified type 'Swift.Int'
func a72() { _ = (1...3).map { i in i * 2.5 } }  // ! no way to call this with arguments of type ((Swift.Double) -> Swift.Double)
func a73() { let t = (a: 1, b: 2); _ = t.c }  // ! value of type '(a: Swift.Int, b: Swift.Int)' has no member 'c'
func a74() { _ = \P1.zz }  // ! value of type 'everydaymistakes.P1' has no member 'zz'
func a75() { let k: KeyPath<P1, String> = \.a; _ = k }  // ! cannot convert value of type 'Swift.WritableKeyPath<everydaymistakes.P1, Swift.Int>' to expected type 'Swift.KeyPath<everydaymistakes.P1, Swift.String>'
func a76() { switch 3 { case "a": break; default: break } }  // ! expression pattern of type 'Swift.String' cannot match values of type 'Swift.Int'
func a77() { switch (1, 2) { case (1, 2, 3): break; default: break } }  // ! tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.Int)'
func a78(_ f: () -> Void) { let g = f; let h: () -> Void = { f() }; _ = (g, h) }
func a79(_ f: () -> Void) -> () -> Void { f }  // ! using non-escaping function in a context expecting an '@escaping' closure
func a80() { let a = [1, 2, 3]; let s = a.reduce("") { $0 + $1 }; _ = s }  // ! no way to call this with arguments of type (Swift.String, (Swift.Double, Swift.Double) -> Swift.Double)
func a81() { let a = [1, 2, 3]; let s = a.filter { $0 * 2 }; _ = s }  // ! no way to call this with arguments of type ((Swift.Int) -> Swift.Int)
func a82() { if let x = 1 { _ = x } }
func a83() { _ = 5 as? String as Int }  // ! cannot convert value of type 'Swift.String?' to type 'Swift.Int' in coercion
func a84(_ x: Int) -> Int { if x > 1 { 1 } }
func a85(_ x: Int) -> Int { let y = if x > 1 { 1 } else { "a" }; return y }  // ! branches have mismatching types
func a86(_ x: Int) -> Int { x > 1 ? 1 : "a" }  // ! result values in '? :' expression have mismatching types 'Swift.Int' and 'Swift.String'
func a87(_ x: Int?) { switch x { case .some(let y) where y: break; default: break } }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
