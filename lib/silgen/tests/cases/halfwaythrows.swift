// Tuples in memory whose later parts throw.
protocol P { associatedtype V; func g() throws -> V }
func a<A: P, B: P>(_ x: A, _ y: B) throws -> (A.V, B.V) { (try x.g(), try y.g()) }
func b<A: P>(_ x: A) throws -> (A.V, Int) { (try x.g(), try Int(x.g() is Int ? 1 : 2)) }
func c<A: P>(_ x: A) throws -> (Int, (A.V, String), A.V) { (1, (try x.g(), "a"), try x.g()) }
func d<A: P>(_ x: [A]) throws -> [(A.V, A.V)] { try x.map { (try $0.g(), try $0.g()) } }
func e<A: P>(_ x: A, _ f: Bool) throws -> (A.V, A.V)? { f ? (try x.g(), try x.g()) : nil }
func f<A: P>(_ x: A) throws -> ((A.V, A.V), A.V) { let p = (try x.g(), try x.g()); return (p, try x.g()) }
func h<A: P>(_ x: A, _ n: Int) throws -> (A.V, A.V) { switch n { case 0: (try x.g(), try x.g()); default: try h(x, n - 1) } }
func i<T>(_ f: () throws -> T) rethrows -> T { try f() }
func j<A: P>(_ x: A) throws -> (A.V, String) { try i { (try x.g(), try String(i { "a" })) } }
func k<A: P>(_ x: A) -> (A.V, A.V)? { guard let a = try? x.g(), let b = try? x.g() else { return nil }; return (a, b) }
