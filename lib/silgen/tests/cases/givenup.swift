// noncopyable parameters and variables that are lent, changed and given up
struct U: ~Copyable { var n: Int; var s: String; deinit { print1(n) }; consuming func end() -> Int { n }; borrowing func see() -> Int { n }; mutating func up() { n += 1 } }
func print1(_ n: Int) {}
func take(_ u: consuming U) -> Int { u.n }
func see(_ u: borrowing U) -> Int { u.n + u.see() }
func mk() -> U { let a = U(n: 1, s: "a"); return a }
func use() -> Int { let a = U(n: 1, s: "a"); var b = U(n: 2, s: "b"); b.n = 3; let k = see(a) + see(b); return k + take(a) + take(b) }
func use2(_ f: Bool) -> Int { let a = mk(); if f { return a.end() }; return a.see() }
func use3() -> Int { var a = mk(); a.up(); a = mk(); let c = a; return c.n }
func own(_ u: __owned U) -> Int { u.n }
func use4() -> Int { var a = mk(); let k = a.see() + see(a); a.n = 5; return k + a.end() }
func two(_ a: consuming U, _ b: consuming U) -> Int { a.n + b.n }
func use5() -> Int { let a = mk(); var b = mk(); b.up(); return two(b, a) }
