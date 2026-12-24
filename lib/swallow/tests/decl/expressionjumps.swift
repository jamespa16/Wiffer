struct Er: Error {}
func b() -> Bool { true }
func a1() { switch b() { case true: let _ = if b() { if b() { fallthrough }; throw Er() } else { 1 }; case false: break } }  // ! cannot use 'fallthrough' to transfer control out of 'if' expression
func a2() throws { switch b() { case true: let _ = if b() { if b() { fallthrough }; throw Er() } else { 1 }; case false: break } }  // ! cannot use 'fallthrough' to transfer control out of 'if' expression
func a3() throws { while b() { let _ = if b() { if b() { break }; throw Er() } else { 1 } } }  // ! cannot use 'break' to transfer control out of 'if' expression
func a4() throws { while b() { let _ = if b() { if b() { continue }; throw Er() } else { 1 } } }  // ! cannot use 'continue' to transfer control out of 'if' expression
func a5() throws { x: while b() { let _ = if b() { if b() { continue x }; throw Er() } else { 1 } } }  // ! cannot use 'continue' to transfer control out of 'if' expression
func a6() throws { let _ = if b() { while b() { break }; throw Er() } else { 1 } }
func a7() throws { let _ = if b() { switch b() { case true: fallthrough; case false: break }; throw Er() } else { 1 } }
func a8() throws { let _ = if b() { if b() { return }; throw Er() } else { 1 } }  // ! cannot use 'return' to transfer control out of 'if' expression
func a9() throws { let _ = if b() { { return }(); throw Er() } else { 1 } }
func b1(_ x: Int?) -> Int { if let x = if b() { 0 } else { Int?.none } { x } else { 0 } }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func b2(_ x: Int?) -> Int { if case let x? = if b() { 0 } else { Int?.none } { x } else { 0 } }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func b3(_ x: Int?) -> Int { guard let x = if b() { 0 } else { Int?.none } else { return 1 }; return x }
func b4() { while let x = if b() { 0 } else { Int?.none } { _ = x } }
func b5() { if let x = (if b() { 0 } else { Int?.none }) { _ = x } }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func b6(_ x: Int?) { if let x = switch x { case let y?: y; case nil: Int?.none } { _ = x } }
func b7() { if let x: Int? = if b() { 0 } else { nil } { _ = x } }
