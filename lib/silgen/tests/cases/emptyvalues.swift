struct C { var v: (); var w: ((), Int); var u: Int
  init(_ x: ()) { v = x; w = (x, 1); u = 0 }
  mutating func f(_ x: ()) { v = x; v = (); w = ((), 2); w.0 = x; w.0 = () } }
final class D { var v: (); init() { v = () }; func f(_ x: (), _ g: () -> ()) { v = x; v = g(); var l: (); l = x; l = g(); _ = l } }
func f(_ x: inout (), _ y: inout ((), ())) { x = (); y = (x, ()); y.0 = x; }
