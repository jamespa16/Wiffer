struct Er: Error {}
func b() -> Bool { true }
func a1() -> Int { let y = if let x = if b() { 0 } else { Int?.none } { x } else { 0 }; return y }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func a2() -> Int { let y = if let x = switch b() { case true: 0; case false: Int?.none } { x } else { 0 }; return y }  // ! 'switch' may only be used as expression in return, throw, or as the source of an assignment
func a3() -> Int { if let x = if b() { 0 } else { Int?.none } { return x } else { return 0 } }
func a4() -> Int { switch b() { case true: if let x = if b() { 0 } else { Int?.none } { x } else { 0 }; case false: 1 } }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func a5() -> Int { let y = if case 1 = if b() { 0 } else { 1 } { 2 } else { 0 }; return y }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func a6() -> Int { let y = if b() { 1 } else if let x = if b() { 0 } else { Int?.none } { x } else { 0 }; return y }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func a7() -> Int { let y = switch if b() { 0 } else { 1 } { case 1: 1; default: 0 }; return y }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func a8() { switch if b() { 0 } else { 1 } { case 1: break; default: break } }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func a9() -> Int { let y = if let z = Optional(1) { if let x = if b() { 0 } else { Int?.none } { x } else { z } } else { 0 }; return y }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func b1() -> Int { let y = if b() { throw Er() } else { 1 }; return y }  // ! errors thrown from here are not handled
func b2() throws -> Int { let y = if b() { do { throw Er() } catch { throw Er() } } else { 1 }; return y }  // ! non-expression branch of 'if' expression may only end with a 'throw'
func b3() -> Int { let y = if b() { fatalError() } else { 1 }; return y }
func b4() throws -> Int { let y = if b() { defer { print("x") }; throw Er() } else { 1 }; return y }
func b5() throws -> Int { let y = if b() { let z = if b() { 1 } else { throw Er() }; print(z); throw Er() } else { 1 }; return y }
func b6() throws -> Int { while b() { return if b() { do { break }; throw Er() } else { 1 } }; return 1 }  // ! cannot use 'break' to transfer control out of 'if' expression
func b7() throws -> Int { while b() { let y = switch b() { case true: if b() { continue }; throw Er(); case false: 1 }; print(y) }; return 1 }  // ! cannot use 'continue' to transfer control out of 'switch' expression
func b8() -> Int { switch b() { case true: fallthrough; case false: 1 } }
func b9() -> Int { let y = switch b() { case true: fallthrough; case false: 1 }; return y }
func c1() throws -> Int { let y = switch b() { case true: if b() { fallthrough }; throw Er(); case false: 1 }; return y }
func c2() throws -> Int { let y = switch b() { case true: if b() { break }; throw Er(); case false: 1 }; return y }  // ! cannot use 'break' to transfer control out of 'switch' expression
func c3() throws -> Int { let y = l: if b() { if b() { break l }; throw Er() } else { 1 }; return y }  // ! cannot find 'l' in scope | cannot find label 'l' in scope | unexpected code ':' in function
func c4() throws -> Int { let y = if b() { l: do { if b() { break l } }; throw Er() } else { 1 }; return y }
func throwsAll(_ b: Bool) throws -> Int { let v: Int = if b { throw Er() } else { throw Er() }; return v }  // ! cannot convert value of type '()' to the type that is wanted: every branch throws
