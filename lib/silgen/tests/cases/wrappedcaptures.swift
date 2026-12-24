// Closures and local functions that use `consuming` and `borrowing` parameters; explicit copies.
final class C { var n = 0 }
struct S { var c: C; var i: Int; init(_ c: borrowing C, _ i: borrowing Int) { self.c = copy c; self.i = copy i } }
@inline(never) func now(_ f: () -> Int) -> Int { f() }
@inline(never) func gen<R>(_ f: () throws -> R) rethrows -> R { try f() }
func k1(_ s: borrowing S) -> Int { let t = copy s; return now { t.i } }
func k2(_ s: consuming S) -> Int { now { s.i + s.c.n } }
func k3(_ s: consuming S) -> Int { now { s.i += 1; return s.i } }
func k4(_ i: consuming Int) -> Int { i += 1; return now { i } + i }
func k5<T>(_ t: consuming T) -> T { gen { t } }
func k6<T>(_ t: consuming T, _ u: T) -> T { gen { t = u }; return t }
func k7(_ i: borrowing Int) -> Int { copy i }
func k8(_ c: consuming C) -> Int { func g() -> Int { c.n }; return g() + now(g) }
func k9(_ a: consuming [Int]) -> [Int] { now { a.append(3); return 0 }; return a }
func ka(_ s: consuming S) -> Int { defer { s.i = 0 }; return s.i }
func kb(_ p: borrowing UnsafeRawPointer) -> UnsafeRawPointer? { copy p }
func kc<T>(_ t: borrowing T) -> [T] { [copy t] }
func ke(_ c: consuming C) -> () -> Int { let f = { 1 }; c = C(); return f }
func kf(_ s: consuming S) -> Int { gen { gen { s.i += 1; return s.c.n } } }
struct Q { var c: C; var i: Int
  consuming func eat() -> Int { now { i + c.n } }
  borrowing func look() -> Int { let j = i; return now { j } }
  consuming func put() -> Q { now { i += 1; c = C(); return i }; return self }
}
