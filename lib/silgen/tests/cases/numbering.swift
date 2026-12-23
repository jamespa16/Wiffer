// main
func p(_ x: Int) {}
func f(_ x: () -> Int) {}
func th() throws {}
let o: Int? = 1; let b = true; let c = false
if b { f { 1 }; do { try th() } catch { p(1) }; do { try th() } catch { p(2) }; do { try th() } catch { p(2) } }
f { 3 }
if b { f { 1 }; for _ in 0..<3 { p(1) }; for _ in 0..<3 { p(1) }; for _ in 0..<3 { p(1) } }
f { 3 }
if b { f { 1 }; do { try th() } catch { p(1); do { try th() } catch { p(2) } } }
f { 3 }
if b { func g() { f { 1 } }; g() }
if b { f { 1 }; func g() { let q = 1; let r = 2; do { let q = 3 }; do { let q = 3 } }; g(); struct S { var a = 1; func b() { let q = 1; do { let q = 2} } }; struct S2 {} }
f { 3 }
if b { f { 1 }; switch o { case let x?: p(x); default: break }; switch o { case let x?: p(x); default: break }; switch o { case let x?: p(x); case nil: break }  }
f { 3 }
if b { f { 1 }; _ = "\(b)"; _ = "\(b)"; _ = "\(b)" }
f { 3 }
defer { p(3) }
if b { defer { p(1) }; defer { p(3) }; p(2) }
let d = b && c
if b { defer { p(1) }; f { 1 }; f { 2 } }
if b { let x = 1; f { x }; do { let x = 2; do { let x = 3; p(x) } } }
for i in 0..<3 { f { i }; for i in 0..<2 { p(i) } }
if b { f { let x = 1; f { x }; f { 4 }; return x } }
do { try th() } catch { p(1) }
do { try th(); f { 1 } } catch { f { 2 } }
f { 3 }
defer { p(4) }
