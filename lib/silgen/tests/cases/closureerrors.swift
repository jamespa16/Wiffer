// Closures whose thrown error or result isn't the one that is wanted.
enum F: Error { case x }
struct S { var s = "", n = 1 }
enum E<T> { case a(T), b(T, Int), c }
struct G<T> { var v: T; init(_ v: T) { self.v = v } }
func same<T>(_ x: T) -> T { x }
func f1<T>(_ e: E<(Int) throws(F) -> T>, _ t: T) {}
func f2<T, U>(_ f: @escaping (T) throws(F) -> U, _ t: T) {}
func f3<T>(_ f: T, _ t: Int) {}
func f4<T>(_ f: @escaping (Int) throws(F) -> T, _ t: T) {}
func a1(_ x: S) { f1(E.b({ p in x }, 1), x) }
func a2(_ x: S) { f1(E.a({ p in x }), x) }
func a3(_ x: S) { f4({ p in x }, x) }
func a4(_ x: S) { f2({ (p: Int) in x }, 1) }
func a5(_ x: S) { f3({ p in x } as (Int) throws(F) -> S, 1) }
func a6(_ x: S) { let e: E<(Int) throws(F) -> S> = .b({ p in x }, 1); _ = e; let g = G<(Int) throws(F) -> S>({ p in x }); _ = g }
func a7(_ x: S) { let e: [(Int) throws(F) -> S] = [{ p in x }]; _ = e; let g: ((Int) throws(F) -> S, Int) = ({ p in x }, 1); _ = g }
func a8(_ x: S) { let e: ((Int) throws(F) -> S)? = { p in x }; _ = e; f3(({ p in x }, 1) as ((Int) throws(F) -> S, Int), 1) }
func a9<T>(_ x: T) { f1(E.b({ p in x }, 1), x) }
