func a1() { func g() -> Int { 1 }; struct L { func f() -> Int { g() } } }
func a2() { let x = 1; struct L { var p: Int { x } } }  // ! struct declaration cannot close over value 'x' defined in outer scope
func a3() { let x = 1; struct L { var p = x } }  // ! cannot find 'x' in scope
func a4() { let x = 1; struct L { static let p = x } }  // ! cannot find 'x' in scope
func a5(_ x: Int) { struct L { func f(_ y: Int = x) {} } }  // ! struct declaration cannot close over value 'x' defined in outer scope
func a6(_ x: Int) { struct L { func f() { let c = { x }; _ = c } } }  // ! struct declaration cannot close over value 'x' defined in outer scope
func a7(_ x: Int) { enum L { case a(Int = x) } }  // ! enum declaration cannot close over value 'x' defined in outer scope
func a8() { struct L { func f() { h() } }; func h() {} }
func a9() { struct M {}; struct L { func f() { _ = M() } } }
func b1() { let x = 1; func g() { struct L { func f() { _ = x } } } }  // ! struct declaration cannot close over value 'x' defined in outer scope
func b2() { struct L { func f() { let y = 1; func g() { _ = y }; g(); let c = { y }; _ = c } } }
func b3() { let c = { (z: Int) in struct L { func f() { _ = z } } }; _ = c }  // ! struct declaration cannot close over value 'z' defined in outer scope
func b4() { let x = 1; class L { init() { _ = x }; deinit { _ = x } } }  // ! class declaration cannot close over value 'x' defined in outer scope | class declaration cannot close over value 'x' defined in outer scope
func b5() { let x = 1; struct L { subscript(_ i: Int) -> Int { x } } }  // ! struct declaration cannot close over value 'x' defined in outer scope
func b6<T>(_ t: T) { struct L { func f() { _ = T.self } } }  // ! type 'L' cannot be nested in generic function 'b6'
struct S { var q = 1; func m() { struct L { func f() { _ = q } } }; func n() { struct L { func f() { _ = self } } }; func k() { struct L { func f() { m() } } } }  // ! instance member 'q' cannot be used on type 'nested.S' | no way to call this with arguments of type ()
func b7(_ q: Int) { struct L { var q = 2; func f() { _ = q } } }
