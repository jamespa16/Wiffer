// Literals of the program's own types.
struct T: ExpressibleByNilLiteral, ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral { var n: Int; init(nilLiteral: ()) { n = 0 }; init(dictionaryLiteral e: (String, Int)...) { n = e.count }; init(arrayLiteral e: Int...) { n = e.count } }
func q() -> Int { let a: T = nil, b: T = ["a": 1], c: T = [1, 2]; return a.n + b.n + c.n }
func r() -> Set<Int> { [1, 2] }
