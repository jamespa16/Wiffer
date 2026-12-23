// Closures for optional function parameters.
struct S { var n = 1 }
protocol P {}
class C { var n = 1 }
func f<T, U>(_ t: T, _ a: (() -> U)?, _ b: ((T) -> U)?) {}
func g<T>(_ a: ((T) -> T)?) {}
func a1(_ x: any P, _ s: S, _ c: C) { f(s, { x }, { p in x }); f(s, { s }, { p in s }); f(s, { c }, nil); g { (p: any P) in x }; g { (p: C) in c } }
