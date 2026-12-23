// Values that are pointed into: lent and passed where they are.
func sum(_ s: Span<Int>) -> Int { var n = 0; for i in s.indices { n += s[i] }; return n }
func a1(_ a: [3 of Int]) -> Int { sum(a.span) }
func a2() -> Int { let a: [3 of Int] = [1, 2, 3]; return sum(a.span) }
func a3() -> Int { var a: [3 of Int] = [1, 2, 3]; a[0] = 4; let s = a.span; return sum(s) + s[1] }
struct Hold { var b: [4 of UInt8] = [1, 2, 3, 4]; let k: Int = 3; func one() -> Int { let s = b.span; return Int(s[2]) } }
final class Keep { let b: [2 of Int] = [5, 6]; var c: [2 of Int] = [7, 8]; func two() -> Int { sum(b.span) + sum(c.span) } }
func a4(_ h: Hold) -> Int { let s = h.b.span; return Int(s[0]) }
func a6(_ x: inout [2 of Int]) { var m = x.mutableSpan; m[0] = 9 }
func a7(_ x: [Int]?) -> Int { switch x { case let y?: return y.span.count; case nil: return 0 } }
func a5<T: BitwiseCopyable>(_ x: [2 of T]) -> Int { x.span.count }
func bor<T: ~Copyable>(_ n: Int, _ x: borrowing T) -> Int { n }
