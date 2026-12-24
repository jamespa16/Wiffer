// Functions of a program that share their names with the standard library's: each hides only what is the same.
func max(_ a: Int8, _ b: String) -> Int8 { a }
func min<T: Comparable>(_ x: T, _ y: T) -> T { x < y ? x : y }
func abs(_ s: String) -> String { s }
func swap(_ a: Int) -> Int { a }
func print(_ a: Int, to b: Int) {}
func zip(_ a: Int) -> Int { a }
struct precond {}; func stride(_ x: Int) -> Int { x }
let fatal = 1
func a1() { _ = max(1, 2); _ = max(1, "a"); _ = min(1, 2); _ = abs(-1); _ = abs("a"); var x = 1, y = 2; swap(&x, &y); _ = swap(1); print("a"); print(1, to: 2); _ = zip([1], [2]); _ = zip(1); _ = stride(1) }
func a2(_ l: [Int]) -> Int { l.reduce(0, max) + l.reduce(.max, min) }
struct S { func max(_ a: Int) -> Int { a }; func f() -> Int { max(1) }; func min() {}; func g() -> Int { Swift.min(1, 2) } }
func a3() { func max(_ a: Bool) {}; max(true) }
func assert(_ x: Int) {}
func a4() { assert(1); assert(true); assert(1 == 1, "x") }
func Array(_ x: Int) -> Int { x }
func a5() { let x: Array<Int> = [1]; _ = x; _ = Array(1) + 1; let y = Array([1]); _ = y }
