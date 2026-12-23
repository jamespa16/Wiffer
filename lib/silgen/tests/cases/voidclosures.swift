final class Ev<T> { func on(_ h: @escaping (T) -> Void) {}; func fire(_ v: T) {} }
func a() { var t = 0; let v = Ev<Void>(); v.on { t += 1 }; v.fire(()) }
func b(_ f: (Void) -> Int) -> Int { f(()) }
func c() -> Int { b { 1 } + b { _ in 2 } }
func g<T>(_ x: T, _ f: (T) -> Int) -> Int { f(x) }
func d() -> Int { g(()) { 3 } }
func h(_ q: Bool) -> Int { let e = Ev<(Int, Int)>(); e.on { a, b in _ = a + b }; e.on { _ in }; let f = Ev<((), Int)>(); f.on { _, n in _ = n }; let k = Ev<Int>(); k.on { _ in }; return g((1, "s")) { $0.0 } + g((1, 2)) { a, b in a - b } + g(((), 3)) { $1 } }
func i(_ f: @escaping () -> Void) -> (Ev<Void>) -> Void { { e in e.on { f() }; e.on(f) } }
func j() -> Int? { let v: Void? = (); return v.map { 4 } }
func k(_ r: Result<Void, E>) -> Result<Int, E> { r.map { 1 }.flatMap { $0 > 0 ? .success($0) : .failure(.x) } }
enum E: Error { case x }
