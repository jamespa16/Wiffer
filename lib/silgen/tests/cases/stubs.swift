// initialisers beside the superclass's own
enum Oops: Error { case bad(Int), worse(Int) }
func apply(_ f: (Int) throws(Oops) -> UInt64, _ x: Int) -> UInt64 { 1 }
func mayFail(_ k: Int) throws(Oops) -> Int { if k == 1 { throw .worse(1) }; return 3 }
func a1() -> Int { var total = 0; for k in 0 ..< 9 { do throws(Oops) { total += try mayFail(k) } catch { total += Int(apply({ (_) throws(Oops) in throw error }, 0)) } }; return total }
func a2(_ e: Oops) -> UInt64 { apply({ (_) throws(Oops) in throw e }, 0) }
func a3(_ e: Oops) -> UInt64 { apply({ (x) throws(Oops) in throw e }, 0) }
func a4(_ e: Oops) -> UInt64 { apply({ (x) throws(Oops) -> UInt64 in throw e }, 0) }
func a5(_ e: Oops) -> UInt64 { apply({ x throws(Oops) in UInt64(x) }, 0) }
class Shape { let n: Int; init(_ s: String, _ k: Int) { n = k } }
class Square: Shape { let side: Double; init(side: Double) { self.side = side; super.init("a", 1) } }
class Named: Square { }
class Dflt: Shape { var q = 1 }
