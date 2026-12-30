// functions that become ones that may throw, that don't escape
enum Oops: Error { case bad(Int), worse(Int) }
func ap(_ f: (Int) throws(Oops) -> UInt64) -> UInt64 { 1 }
func aa(_ f: (Int) throws -> UInt64) -> UInt64 { 1 }
func ae(_ f: @escaping (Int) throws -> UInt64) -> UInt64 { 1 }
func wr(_ a: UInt64) -> (Int) -> UInt64 { { a &+ UInt64($0) } }
func we(_ a: UInt64) -> (Int) throws -> UInt64 { { a &+ UInt64($0) } }
func t1() -> UInt64 { ap(wr(1)) + aa(wr(1)) + ae(wr(1)) }
func t2(_ f: (Int) -> UInt64, _ g: @escaping (Int) -> UInt64) -> UInt64 { ap(f) + aa(f) + ap(g) + aa(g) + ae(g) }
func t3() -> UInt64 { let f = wr(3), g = we(3); return ap(f) + aa(f) + aa(g) }
func t4(_ f: ((Int) -> UInt64)?) -> UInt64 { let q: ((Int) throws -> UInt64)? = f; return q == nil ? 1 : aa(q!) }
