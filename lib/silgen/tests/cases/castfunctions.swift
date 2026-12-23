struct S<T> { var v: T; var o: T? }
func a(_ x: Any) -> Int { if let f = x as? (Int) -> Int { return f(1) }; return 0 }
func b(_ x: Any) -> Int { switch x { case let f as (Int) -> Int: return f(1); case let f as () -> Void: f(); return 1; default: return 2 } }
func c(_ x: Any) -> (Int) -> Int { x as! (Int) -> Int }
func d(_ x: Any) -> ((Int) -> Int)? { x as? (Int) -> Int }
func e(_ x: Any) -> Bool { x is (Int) -> Int }
func f(_ x: Any, _ h: (@escaping (Int) -> Int) -> Bool) -> Bool { if case let f as (Int) -> Int = x, h(f) { return true }; for case let g as (Int) -> Int in [x] { return h(g) }; return false }
func g(_ x: Any) -> Any { let f: (Int) -> Int = { $0 }; var y: Any = f; y = f; if x is Int { return f }; return y }
func h(_ x: S<(Int) -> Int>?) -> Int { switch x { case let s? where s.o == nil: return s.v(1); case .some(let s): return s.o!(2); case nil: return 0 } }
func i(_ x: ((Int) -> Int, Int)?) -> Int { if case let (f, n)? = x { return f(n) }; return 0 }
func j(_ x: S<((Int) -> Int, Int)>) -> Int { let (f, n) = x.v; if case let (g, m)? = x.o { return g(m) }; return f(n) }
func k(_ x: [(Int) -> Int]) -> Int { var t = 0; for f in x { t += f(1) }; for (i, f) in x.enumerated() where i > 0 { t += f(2) }; if let f = x.first { t += f(3) }; if case let f? = x.last { t += f(4) }; return t }
func l(_ x: Any) -> Int { guard case let (f, n) as ((Int) -> Int, Int) = x else { return 0 }; return f(n) }
func m(_ x: ((Int) -> Int)?) -> Int { switch x as Any { case let f as (Int) -> Int: return f(1); default: break }; switch x { case let f as (Int) -> Int: return f(1); default: return 2 } }
func n(_ x: Any) -> (((Int) -> Int)?, S<(Int) -> Int>?) { (x as? (Int) -> Int, x as? S<(Int) -> Int>) }
func o(_ x: Any) -> Any? { var y: Any? = x as? ((Int) -> Int, Int); y = (x as! () -> Int); return y }
func p<T>(_ x: Any, _ t: T.Type) -> T? { if let f = x as? (T) -> T, let g = x as? T { return f(g) }; return (x as? () -> T)?() }
func q(_ f: @escaping (Int) -> Int, _ g: @escaping () -> Void) -> [Any] { let k: ((Int) -> Int)? = f; return [f, g, k as Any, (f, 1), { (x: Int) in x }, S(v: f, o: k)] }
