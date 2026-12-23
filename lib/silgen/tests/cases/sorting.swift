// Library functions with functions of tuples and operators.
func s(_ a: [Int], _ f: (Int, Int) -> Bool) -> [Int] { a.sorted(by: f) }
func t(_ a: [Int]) -> [Int] { a.sorted(by: >) + [a.reduce(0, +), a.reduce(0, max)] }
func u(_ a: [(Int, String)]) -> [String] { a.map { $1 } + a.map { k, v in v } }
func v(_ d: [String: Int]) -> [(String, Int)] { d.map { ($0, $1) }.sorted { $0.1 < $1.1 } }
