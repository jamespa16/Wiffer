protocol P {}
extension Int: P {}
func a1() -> () -> some P { { 1 } }  // ! a closure without a result type cannot be returned as '() -> <<opaque return type of opaques.a1>>.0'
func a2() -> () -> some P { ({ 1 }) }
func a3() -> () -> some P { { () in 1 } }  // ! a closure without a result type cannot be returned as '() -> <<opaque return type of opaques.a3>>.0'
func a4() -> () -> some P { { () -> Int in 1 } }
func a5() -> (() -> some P)? { { 1 } }
func a6() -> () -> some P { return { return 1 } }  // ! a closure without a result type cannot be returned as '() -> <<opaque return type of opaques.a6>>.0'
func a7() -> () -> some P { return { let x = 1; return x } }  // ! a closure without a result type cannot be returned as '() -> <<opaque return type of opaques.a7>>.0'
func a8() -> (Int) -> some P { { $0 } }  // ! a closure without a result type cannot be returned as '(Swift.Int) -> <<opaque return type of opaques.a8>>.0'
func a9() -> (Int) -> some P { { x in x } }  // ! a closure without a result type cannot be returned as '(Swift.Int) -> <<opaque return type of opaques.a9>>.0'
let b1: () -> some P = { 1 }  // ! a closure without a result type cannot be returned as '() -> <<opaque return type of opaques.b1>>.0'
func b2() -> (() -> some P, Int) { ({ 1 }, 2) }
func b3(_ b: Bool) -> () -> some P { b ? { 1 } : { 2 } }
func b4() -> () -> some P { let f = { 1 }; return f }
func b5() -> () -> () -> some P { { { 1 } } }  // ! a closure without a result type cannot be returned as '() -> () -> <<opaque return type of opaques.b5>>.0'
func b6() -> () -> (some P)? { { 1 } }  // ! a closure without a result type cannot be returned as '() -> <<opaque return type of opaques.b6>>.0?'
func b7() -> () -> [some P] { { [1] } }  // ! a closure without a result type cannot be returned as '() -> [<<opaque return type of opaques.b7>>.0]'
func b8() -> () -> some P { { fatalError() } }  // ! a closure without a result type cannot be returned as '() -> <<opaque return type of opaques.b8>>.0'
func b9() -> () -> some P { { i() } }  // ! a closure without a result type cannot be returned as '() -> <<opaque return type of opaques.b9>>.0'
func i() -> Int { 1 }
func c1() -> (Int) -> some P { { (x: Int) in x } }  // ! a closure without a result type cannot be returned as '(Swift.Int) -> <<opaque return type of opaques.c1>>.0'
func c2() -> (some P) -> Int { { x in 1 } }  // ! 'some' cannot appear in parameter position in a function type
struct V { var f: () -> some P { { 1 } } }  // ! a closure without a result type cannot be returned as '() -> <<opaque return type of opaques.V.f>>.0'
func c3() -> () throws -> some P { { 1 } }  // ! a closure without a result type cannot be returned as '() throws -> <<opaque return type of opaques.c3>>.0'
func c4() -> () -> some P { i }
