struct S { var s: String; var n: Int }
struct G<T> { var v: T }
func pick<T>(_ a: T, _ b: T) -> T { a }; func mayFail(_ x: Int) throws -> Int { x }; func text() throws -> String { "" }
func a(_ s: String, _ i: Int) throws -> [String: Int] { [s: try mayFail(i)] }
func b(_ s: String, _ i: Int) throws -> [String: Int] { [pick(s, s): try mayFail(i)] }
func c(_ s: String, _ i: Int) throws -> [String: String] { [s: try text(), try text(): s] }
func d(_ s: String, _ i: Int) throws -> [(String, Int)] { [(s, try mayFail(i))] }
func e(_ s: String, _ i: Int) throws -> [(String, String)] { [(s, s), (s, try text())] }
func f<X>(_ s: X, _ i: Int) throws -> [(X, Int)] { [(s, try mayFail(i))] }
func g<X>(_ s: X, _ i: Int) throws -> G<(X, Int)> { G(v: (s, try mayFail(i))) }
func h<X>(_ s: X, _ i: Int) throws -> G<(X, (X, Int))> { G(v: (s, (s, try mayFail(i)))) }
func j<X: Hashable>(_ s: X, _ i: Int) throws -> [X: Int] { [s: try mayFail(i)] }
func k(_ s: String, _ i: Int) throws -> [Int: (String, Int)] { [i: (s, try mayFail(i))] }
func l(_ s: String, _ i: Int) throws -> [((String, String), Int)] { [((s, try text()), try mayFail(i))] }
func m(_ s: String, _ i: Int?) -> [String: Int]? { i.map { [s: $0] } }
func n(_ s: S?, _ i: Int) throws -> [String: Int?] { [s!.s: try mayFail(i), "": s?.n] }
