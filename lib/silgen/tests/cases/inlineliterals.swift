// Array literals as an InlineArray.
struct R { var a: Int; var b: Int; init(_ a: Int, _ b: Int) { self.a = a; self.b = b } }
func f(_ n: Int) -> Int { let x: InlineArray<3, R> = [R(n, 1), R(2, n), R(n, n)]; return x[1].a }
func g(_ s: String) -> InlineArray<2, String> { [s, s + "a"] }
func h() -> [2 of Int] { [1, 2] }
func i<T>(_ t: T) -> [2 of T] { [t, t] }
