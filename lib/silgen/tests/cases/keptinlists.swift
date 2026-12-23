func keep(_ f: @escaping (Int) -> Int) -> (Int) -> Int { f }
func pick<T>(_ a: T, _ b: @autoclosure () -> T) -> T { a }
func run(_ f: (Int) -> Int) -> Int { f(1) }
func a() -> (Int) -> Int { var i = 0; i = 1; return { [n = keep { $0 + i }(i)] y in n + y } }
func b(_ f: @escaping (Int) -> Int) -> (Int) -> Int { var i = 0; i = 1; return pick(f, { [n = keep { $0 + i }(i)] y in n + y }) }
func c(_ f: @escaping (Int) -> Int) -> (Int) -> Int { var i = 0; i = 1; return pick(f, keep { $0 + i }) }
func d() -> Int { var i = 0; i = 1; return run({ [n = keep { $0 + i }(i)] y in n + y }) }
func e(_ f: @escaping (Int) -> Int) -> (Int) -> Int { var i = 0; i = 1; return pick(f, { [i] y in y + i }) }
func f(_ f: @escaping (Int) -> Int) -> (Int) -> Int { var i = 0; i = 1; return pick(f, { y in y + i }) }
func g() -> Int { var i = 0; i = 1; return run { y in run { y + i + $0 } + keep { $0 + i }(1) } }
