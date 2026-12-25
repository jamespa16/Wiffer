struct Er: Error {}
func b() -> Bool { true }
func a1() throws -> Int { if b() { if b() { return 1 }; throw Er() } else { 1 } }
func a2() throws -> Int { if b() { if b() { return 1 }; throw Er() } else { return 1 } }
func a3() throws { if b() { if b() { return }; throw Er() } else { print("a") } }
func a4() throws { let c = { if b() { if b() { return }; throw Er() } else { () } }; try c() }
func a5() throws { let c = { switch b() { case true: if b() { break }; throw Er(); case false: 1 } }; _ = c }
func a6() throws -> Int { switch b() { case true: if b() { break }; throw Er(); case false: 1 } }
func a7() throws -> Int { if b() { switch b() { case true: if b() { break }; throw Er(); case false: 1 } } else { 1 } }
