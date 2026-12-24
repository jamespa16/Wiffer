struct max {}
func abs(_ s: String) -> String { s }
struct S { func max(_ a: Int) -> Int { a }; func f() -> Int { max(1, 2) } }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
func a1() { _ = max(1, 2) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
func a3() { func max(_ a: Bool) {}; max(1, 2) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
func a4() { _ = abs(1, 2) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
