enum Sh: Error { case int, never; case ptr(Int); case fn(Int, Bool)
 var a1: Int { switch self { case int: 1; default: 2 } }  // ! static member 'int' cannot be used on instance of type 'Sh'
 var a2: Int { switch self { case ptr(let x): x; default: 2 } }  // ! 'let x' is a pattern, which can only appear in 'case' and bindings | cannot find 'x' in scope | static member 'ptr' cannot be used on instance of type 'Sh'
 var a3: Int { switch self { case let fn(a, _): a; default: 2 } }  // ! '_' can only appear in a pattern or on the left side of an assignment | 'a' is a pattern, which can only appear in 'case' and bindings | cannot find 'a' in scope | static member 'fn' cannot be used on instance of type 'Sh'
 var a4: Int { switch self { case ptr: 1; default: 2 } }  // ! static member 'ptr' cannot be used on instance of type 'Sh'
 static func b1(_ s: Sh) -> Int { switch s { case int: 1; default: 2 } }
 static func b2(_ s: Sh) -> Int { switch s { case ptr(let x): x; default: 2 } }
 static func b3(_ s: Sh) -> Int { switch s { case ptr: 1; default: 2 } }
 func c1() -> Bool { if case int = self { true } else { false } }  // ! static member 'int' cannot be used on instance of type 'Sh'
 func c2() -> Bool { if case ptr(1) = self { true } else { false } }  // ! static member 'ptr' cannot be used on instance of type 'Sh'
 func c3() -> Bool { let f = { if case ptr(let q) = self { return q == 1 }; return false }; return f() }  // ! 'let q' is a pattern, which can only appear in 'case' and bindings | cannot find 'q' in scope | static member 'ptr' cannot be used on instance of type 'Sh'
 func c4() -> Bool { let f = { if case never = self { return true }; return false }; return f() }  // ! static member 'never' cannot be used on instance of type 'Sh'
 init(_ s: Sh) { switch s { case int: self = s; default: self = .never } }  // ! static member 'int' cannot be used on instance of type 'Sh'
 func d1() { do { throw self } catch int { } catch { } }  // ! static member 'int' cannot be used on instance of type 'Sh'
 func d2() { do { throw self } catch ptr(let x) { _ = x } catch { } }  // ! 'let x' is a pattern, which can only appear in 'case' and bindings | cannot find 'x' in scope | static member 'ptr' cannot be used on instance of type 'Sh'
 enum In { case k; func f(_ s: Sh) -> Int { switch s { case int: 1; default: 2 } } }
 struct Is { func f(_ s: Sh) -> Int { switch s { case ptr(let x): x; default: 2 } } }
 func e1() -> Bool { self == int }  // ! static member 'int' cannot be used on instance of type 'Sh'
 func e2(_ s: Sh?) -> Bool { if case int? = s { true } else { false } }  // ! static member 'int' cannot be used on instance of type 'Sh'
 func e3(_ s: Sh?) -> Bool { if case (int, 1) = (s, 1) { true } else { false } }  // ! static member 'int' cannot be used on instance of type 'Sh'
}
