// `if` and `switch` whose value is a tuple.
func a(_ n: Int, _ p: (Int, Int)) -> (Int, Int) { switch n { case 0: (1, 2); case 1: p; default: (p.0, p.1 + 1) } }
func b(_ n: Int, _ p: (Int, String)) -> (Int, String) { if n > 0 { p } else { (2, "a") } }
func c(_ n: Int, _ p: ((Int, Int), String)) -> ((Int, Int), String) { if n > 0 { (p.0, "x") } else if n < 0 { p } else { ((1, 2), p.1) } }
func d(_ n: Int) -> (Int, Int) { let x: (Int, Int) = if n > 0 { a(n, (1, 2)) } else { (3, 4) }; let y = switch n { case 1: (1, "a"); default: (2, "b") }; return (x.0 + y.0, x.1) }
func e<T>(_ n: Int, _ p: (T, Int)) -> (T, Int) { if n > 0 { p } else { (p.0, 1) } }
func f(_ n: Int, _ v: inout (Int, Int)) { v = if n > 0 { (v.1, v.0) } else { v } }
