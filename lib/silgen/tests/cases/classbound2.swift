// The same inside of functions that are parameters: thunks with such patterns in their names.
class V { var n = 0 }; final class L: V {}
struct S<T: V> { var f: ((T, Int) -> Int) -> Int }
struct A<T: AnyObject> { var f: ((T, Int) -> Int) -> Int }
struct G<T: V, U> { var f: ((T, U) -> U) -> U }
struct W<T> { var f: T }
func a(_ s: @escaping ((L, Int) -> Int) -> Int) -> Int { S(f: s).f { $0.n + $1 } }
func b(_ s: @escaping ((L, Int) -> Int) -> Int) -> Int { A(f: s).f { $0.n + $1 } }
func c(_ s: @escaping ((V, Int) -> Int) -> Int) -> Int { G(f: s).f { $0.n + $1 } }
func d<T: V>(_ s: @escaping ((T, Int) -> Int) -> Int) -> W<((T, Int) -> Int) -> Int> { W(f: s) }
func e<T: AnyObject>(_ s: @escaping ((T, Int) -> Int) -> Int) -> W<((T, Int) -> Int) -> Int> { W(f: s) }
