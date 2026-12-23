// Default arguments of generic parameters, and an optional in memory that is taken apart.
protocol P { var a: Int { get } }
struct S: P { var a = 1 }
struct N {
    var base: Int
    init(base: (some P)? = S?.none, b: Int = 2) { self.base = (base?.a ?? 0) + b }
}
func f<T: P>(_ x: T? = Optional<S>.none) -> Int { x == nil ? 0 : 1 }
func g<T: P>(_ x: T = S()) -> Int { x.a }
func h() -> Int { N().base + f() + g() + N(b: 3).base + f(S()) }
