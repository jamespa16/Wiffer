// Statements and scopes: wrong ones.
func a1() { x = 1; let x = 2; _ = x }  // ! cannot find 'x' in scope
func a2() { let f = { f() }; f() }  // ! cannot find 'f' in scope
func a3() { func g() { h() }; let k = 1; func h() { _ = k }; g() }
func a4() { g4(); let k = 1; func g4() { _ = k } }
func a5(_ x: Int, _ x: Int) { }  // ! invalid redeclaration of 'x'
func a6<T, T>(_ x: T) { }  // ! generic parameter 'T' is not used in function signature | invalid redeclaration of 'T'
func a7() { outer: for _ in 0..<1 { inner: for _ in 0..<1 { break other; continue outer } } }  // ! cannot find label 'other' in scope
func a8() { switch 1 { case 1: let y = 1; case 2: _ = y; default: () } }  // ! cannot find 'y' in scope
func a9() { if let a = Optional(1), a > "b" { }; if var b = 1 { b += 1 } }  // ! operator '>' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func b1() { guard case let (a, b) = (1, 2) else { return }; _ = a + b; guard let a = Optional(3) else { return }; _ = a }
func b2() { for (i, x) in [1, 2] { _ = (i, x) }; for (i, x, y) in [1].enumerated() { _ = (i, x, y) } }  // ! tuple pattern has the wrong length for tuple type '(offset: Swift.Int, element: Swift.Int)' | tuple pattern has the wrong length for tuple type 'Swift.Int'
func b3() { for x in [1] where x { }; for case let x? in [1] { _ = x }; for var x in [1] { x += 1 } }  // ! '?' pattern cannot match values of type 'Swift.Int' | cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
func b4() -> Int { do { return 1 } }
func b5() -> Int { while true { } }
func b6() -> Int { repeat { return 1 } while true }
func b7() -> Int { for _ in 0..<1 { return 1 } }
func b8() -> Never { }
func b9() -> Int { fatalError(); }
func c1() -> Int { switch 1 { case 1: return 1; default: break } }
func c2() -> (Int) -> Int { { x in if x > 0 { return 1 }; return "a" } }  // ! this expression has no valid type
func c3() -> (Int) -> Int { { x in if x > 0 { return 1 } } }
func c4() { let x: Int; print(x); x = 1; x = 2 }
func c5() { lazy var x = 1; lazy let y = 1; static let z = 1; _ = (x, y, z) }  // ! 'lazy' cannot be used on a let | 'static' cannot be used on a local variable
func c6() { private let x = 1; public func f() { }; _ = x }  // ! 'private' cannot be used on a local variable | 'public' can only be used in a non-local scope
func c7() { let (x, y): (Int, Int, Int) = (1, 2, 3); let (a, b): Int = 1; _ = (x, y, a, b) }  // ! tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.Int, Swift.Int)' | tuple pattern has the wrong length for tuple type 'Swift.Int'
func c8() { var x: Int { 1 }; x = 2; var y: Int { get { 1 } set { y = "a" } }; y = 3 }  // ! cannot assign to value: 'x' is a get-only property | cannot assign value of type 'Swift.String' to type 'Swift.Int'
func c9() { let x: Int = { return 1 }; let y: Int = { "a" }(); let z = { () -> Int in }(); _ = (x, y, z) }  // ! cannot convert value of type '() -> Swift.Int' to specified type 'Swift.Int' | cannot convert value of type 'Swift.String' to specified type 'Swift.Int'
func d1() { struct L { let v = k }; let k = 1; _ = (L(), k) }  // ! cannot find 'k' in scope
func d2<T>(_ t: T) { struct L { let v: T }; enum M { case a(T) }; _ = L(v: 1); _ = M.a("x") }  // ! no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.String) | type 'L' cannot be nested in generic function 'd2' | type 'M' cannot be nested in generic function 'd2'
func d3() { protocol P { }; extension Int { }; import Swift }  // ! an extension is only valid at file scope | an import is only valid at file scope | this declaration is only valid at file scope
func d4() { deinit { }; init() { }; subscript(i: Int) -> Int { 1 } }  // ! 'init' may only be declared within a type | 'subscript' may only be declared within a type | deinitializers may only be declared within a class or noncopyable type
func d5() { let x = 1; { _ = x }(); x() ; (x) = 2 }  // ! cannot assign to property: 'x' is a 'let' constant | cannot call value of non-function type 'Swift.Int'
func d6(_ a: [Int]) { a.forEach { if $0 == 1 { continue }; break } }  // ! 'continue' is only allowed inside a loop | unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func d7(_ a: Int...) { d7([1]); d7(a); d7(1, "a"); let s: Int = a; _ = s }  // ! cannot convert value of type '[Swift.Int]' to specified type 'Swift.Int' | no way to call this with arguments of type (Swift.Int, Swift.String) | no way to call this with arguments of type ([Swift.Int]) | no way to call this with arguments of type ([Swift.Int])
func d8(_ f: (Int, Int) -> Int) { _ = f(1); _ = f((1, 2)); d8 { $0 }; d8 { a in a }; d8 { a, b, c in a }; d8 { (a: String, b) in 1 } }  // ! no way to call this with arguments of type ((Swift.Int, Swift.Int)) | no way to call this with arguments of type ((Swift.String, _) -> Swift.Int) | no way to call this with arguments of type ((_) -> _) | no way to call this with arguments of type ((_) -> _) | no way to call this with arguments of type ((_, _, _) -> _) | no way to call this with arguments of type (Swift.Int)
func d9() { let c = { (a: Int = 1) in a }; let d = { (a: Int...) in a }; let e = { (inout a: Int) in }; _ = (c, d, e) }  // ! expected 'inout' in type specifier | unexpected 'inout' keyword before parameter | unexpected code '= 1' in parameter clause
func e1() { #error("no"); #warning("w"); _ = #line + "a"; _ = #foo; _ = #file as Int }  // ! cannot convert value of type 'Swift.String' to type 'Swift.Int' in coercion | no macro named 'error' | no macro named 'foo' | no macro named 'warning' | operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func e2() { _ = "\(undefined)"; _ = "\(1, radix: 2)"; _ = "\(1 +)"; }  // ! cannot find 'undefined' in scope | expected an expression | expected expression after operator | this expression is not supported here
func e3() { _ = [1, 2, 3,]; _ = [,]; _ = ["a": 1, "b"]; }  // ! expected ':' and value in dictionary element | expected an expression | expected an expression | expected value in array element
func e4() { let a = [1: "a", 1.5: "b"]; let b: Set = [1, "a"]; _ = (a, b) }  // ! cannot convert value of type '[Any]' to specified type 'Swift.Set<$0>'
func e5() { let s: String = nil; let i: Int? = "a"; let c: Character? = 1; let u: () = 1; _ = (s, i, c, u) }  // ! cannot convert value of type '<<error type>>' to specified type 'Swift.String' | cannot convert value of type 'Swift.Int' to specified type '()' | cannot convert value of type 'Swift.Int' to specified type 'Swift.Character?' | cannot convert value of type 'Swift.String' to specified type 'Swift.Int?'
func e6() { typealias A = Undefined; let a: A? = nil; _ = a; typealias B = Int; let b: B = "a"; _ = b }  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Int' | cannot find type 'Undefined' in scope
func e7(_ x: Int) -> String { switch x { case ..<0: "neg"; case 0: 0; case 1...: "pos" } }  // ! branches have mismatching types
func e8(_ x: Int) -> Int { let y = switch x { case 0: "a"; default: 1 }; return y }  // ! branches have mismatching types
func e9(_ s: String) -> Int { switch s { case "a": 1; case 1: 2; default: 3 } }  // ! branches have mismatching types
