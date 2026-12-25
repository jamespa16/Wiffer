// Casts of metatypes stay out of memory; a thin one is made thick for the cast.
protocol P { }
protocol Q: AnyObject { }
class I: Q { }
final class G: I { }
struct T: P { }
enum N { case x }
func a1(_ x: I.Type) -> Bool { (x as? G.Type) != nil }
func a2(_ x: G.Type) -> Bool { x is I.Type }
func a3<A>(_ x: A.Type) -> Bool { (x as? T.Type) != nil }
func a4<A>(_ x: A.Type) -> Bool { (x as? I.Type) != nil }
func a5<A, B>(_ x: A.Type, _ b: B.Type) -> Bool { (x as? B.Type) != nil }
func a6(_ x: T.Type) -> Bool { (x as? N.Type) != nil }
func a7(_ x: I.Type) -> G.Type { x as! G.Type }
func a8<A>(_ x: A.Type) -> T.Type { x as! T.Type }
func a9(_ x: I.Type?) -> Bool { (x as? G.Type) != nil }
func b1<A: I>(_ x: A.Type) -> Bool { switch x { case let g as G.Type: _ = g; return true; default: return false } }
func c1(_ x: any P.Type) -> Bool { (x as? T.Type) != nil }
func c4(_ x: any P.Type) -> Bool { switch x { case is T.Type: return true; case let y as N.Type: _ = y; return true; default: return false } }
func c5(_ x: T.Type) -> Bool { switch x { case is N.Type: return true; default: return false } }
