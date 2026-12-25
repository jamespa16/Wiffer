// Functions whose parameters are borrowed or consumed, and closures with several for one tuple.
struct N: ~Copyable { }
func w<T: ~Copyable, R>(_ x: borrowing T, _ f: (borrowing T) -> R) -> R { f(x) }
func w2<T, R>(_ x: T, _ f: (borrowing T) -> R) -> R { f(x) }
func w3<T, R>(_ x: T, _ f: (consuming T) -> R) -> R { f(x) }
func t1() -> Int { w((1, "a")) { (a, b) in a + b.count } + w((1, "a")) { (a, _) in a } + w((1, "a")) { $0 + $1.count } + w((1, "a")) { $0.0 } }
func t2() -> Int { w2((1, (2, 3))) { (a, b) in a + b.0 } + w2((1, 2)) { a, b in let c = a; return c + b } + w3((1, 2)) { a, b in a + b } + w3((1, 2)) { $0 + $1 } }
func t3() -> Int { w((), { 3 }) + w2((), { 1 }) + w2(1) { $0 } + w(1) { x in x } }
func f5(_ a: Int, _ b: Int) -> Int { a }; func f6(_ x: (Int, Int)) -> Int { x.0 }
func t5() -> Int { w2((1, 2), f5) + w2((1, 2), f6) + w((1, 2), f6) + w((1, 2), f5) + w((1, 2)) { (x: borrowing (Int, Int)) in x.0 } }
