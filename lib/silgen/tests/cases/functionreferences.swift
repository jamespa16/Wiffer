// Operators, initialisers and methods given as functions, also with borrowing parameters.
func a(_ s: [String]) -> [String] { s.sorted(by: >) }
func b(_ s: [Int]) -> [Int] { s.sorted(by: >) }
func c(_ s: [Substring]) -> [String] { s.map(String.init) }
func d(_ s: [Int]) -> [String] { s.map(String.init(describing:)) }
func h(_ s: [Int]) -> [Double] { s.map(Double.init) }
func e(_ s: [Int]) -> [Int] { s.map(abs) }
func f(_ s: [String]) -> [String] { s.map { $0.uppercased() } + s.sorted(by: <) }
func g(_ s: [String]) -> String { s.reduce("", +) }
func i(_ s: [Int]) -> Int { s.reduce(0, +) + s.reduce(0, max) }
struct P { var x: Int; func m(_ y: Int) -> Int { x + y }; static func s(_ y: Int) -> P { P(x: y) } }
func j(_ s: [Int], _ p: P) -> [Int] { s.map(P.init(x:)).map(P.m).map { $0(1) } + s.map(p.m) + s.map(P.s).map(\.x) }
func k(_ s: String) -> [String] { s.split(separator: ",").map(String.init).sorted(by: >) }
func l(_ s: String) -> [String] { s.split(separator: ",").map(String.init) + s.split(separator: ",").map { String($0) } }
