// Tuples with a part in memory: what is destroyed when a row doesn't match.
final class C { var n = 1 }
func ff<X>(_ a0: String, _ a1: G<X>) -> Int { switch (a0, a1) { case ("a", .zero): return 1; default: return 2 } }
func hh<X>(_ a: (String, G<X>)) -> Int { switch a { case ("a", .zero): return 1; default: return 2 } }
func gg(_ a0: C?, _ a1: any Error) -> Int { switch (a0, a1) { case (nil, is Bad): return 1; default: return 2 } }
struct Bad: Error {}
enum G<X> { case one(X), two(X, Int), zero }
func a<X>(_ a: (G<X>, Bool)) -> Int { switch a { case (.zero, true): 1; case (.one, false): 2; default: 0 } }
func b<X>(_ a: (G<X>, Bool)) -> Int { switch a { case (.zero, true): 1; default: 0 } }
func c<X>(_ a: (G<X>, Int)) -> Int { switch a { case (.zero, 1): 1; case (_, 2): 2; default: 0 } }
func d<X>(_ a: (G<X>, String)) -> Int { switch a { case (.one(_), let v): v.count; default: 0 } }
func e<X>(_ a: (X, String)) -> Int { switch a { case (let v, "a"): 1; case (_, let s): s.count } }
