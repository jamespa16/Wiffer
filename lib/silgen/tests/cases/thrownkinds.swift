// Errors of a generic type.
func a<T, E: Error>(_ t: T, _ f: (T) throws(E) -> T) throws(E) -> T { do { return try f(t) } catch { throw error } }
func b<E: Error>(_ e: E) throws(E) { throw e }
func c<E: Error>(_ e: E?) throws(E) -> Int { if let e { throw e }; return 1 }
func d<E: Error>(_ r: Result<Int, E>) throws(E) -> Int { switch r { case .success(let x): return x; case .failure(let e): throw e } }
func e<E: Error>(_ m: () -> E) throws(E) { throw m() }
func f<E: Error>(_ e: E) throws { throw e }
struct S<E: Error> { var e: E; func f() throws(E) { throw e }; var g: Int { get throws(E) { throw e } } }
