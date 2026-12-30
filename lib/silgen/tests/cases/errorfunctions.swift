// A function value with an error of its own type as one that throws `any Error`: a thunk makes
// the box. For a parameter that doesn't escape, the signature is changed first.
final class Keep { var n = 0 }
enum Bad: Error { case plain, text(String) }
enum Small: Error { case a, b }
func a(_ b: @escaping (Keep) throws(Bad) -> Keep) -> (Keep) throws -> Keep { b }
func b(_ b: @escaping () throws(Bad) -> Int) -> () throws -> Int { b }
func c(_ b: @escaping () throws(Small) -> Int) -> () throws -> Int { b }
func d(_ b: @escaping () throws(Small) -> ()) -> () throws -> () { b }
func e(_ b: @escaping () -> Int) -> () throws(Bad) -> Int { b }
func f(_ b: @escaping () -> Int) -> () throws -> Int { b }
func g(_ b: @escaping () throws(Never) -> Int) -> () throws(Bad) -> Int { b }
func h(_ b: () throws(Bad) -> Int) throws -> Int { try i(b) }
func i(_ b: () throws -> Int) throws -> Int { try b() }
func j(_ b: [() throws(Bad) -> Int]) throws -> Int { try i(b[0]) }
func k(_ b: (() throws(Bad) -> Int)?) -> (() throws -> Int)? { b }
func l(_ b: @escaping (Int) throws(Bad) -> Keep) -> (Int) throws -> Keep? { b }
func m() throws(Bad) -> Int { throw .plain }
func n() throws -> Int { try i(m) }
func o() -> () throws -> Int { m }
struct T { func m() throws(Bad) -> Int { 0 }; init() throws(Bad) { throw .plain } }
func p(_ t: T) -> () throws -> Int { t.m }
func q() -> () throws -> T { T.init }
func r() -> (T) -> () throws -> Int { T.m }
func i2(_ b: () -> Int?) {}
func j2(_ b: [() -> Int]) { i2(b[0]) }
func j3(_ b: @escaping () -> Int) { i2(b) }
func j4(_ b: @escaping () throws(Bad) -> Int) throws -> Int { let c = b; return try i(c) }
func made() -> () throws(Bad) -> Int { { 0 } }
func j5() throws -> Int { try i(made()) }
