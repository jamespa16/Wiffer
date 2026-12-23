struct S: Equatable, ExpressibleByArrayLiteral { init(arrayLiteral e: Int...) {}; static func == (x: S, y: S) -> Bool { true } }
struct D: Equatable, ExpressibleByDictionaryLiteral { init(dictionaryLiteral e: (Int, Int)...) {}; static func == (x: D, y: D) -> Bool { true } }
struct I: Equatable, ExpressibleByIntegerLiteral { init(integerLiteral e: Int) {}; static func == (x: I, y: I) -> Bool { true } }
func a(_ s: S) -> Bool { s == [1] }
func b(_ s: D) -> Bool { s == [1: 2] }
func c(_ s: I) -> Bool { s == 1 }
func d(_ s: S) -> Bool { [1] == s }
func e(_ s: Set<Int>) -> Bool { s == [1] }
func f(_ s: [Int]) -> Bool { s == [1] }
