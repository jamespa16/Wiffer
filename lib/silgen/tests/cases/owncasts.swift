struct S { var a = "" }; class C {}; final class D: C {}
func a(_ s: S) -> S? { s as? S }
func b(_ d: D) -> C? { d as? C }
func c(_ d: D) -> D? { d as? D }
func e<X>(_ x: X) -> X? { x as? X }
func f(_ s: S) -> S { s as! S }
func g(_ d: D) -> C { d as! C }
func h(_ d: D) -> D { d as! D }
func i(_ s: S) -> Bool { s is S }
func j(_ d: D) -> Bool { d is C }
func k(_ s: S) -> S? { var s = s; s.a = "b"; return s as? S }
func l(_ s: S) -> S? { (s as? S) as S? }
func m(_ s: S?) -> S? { s as? S }
func o(_ s: S) -> S?? { s as? S? }
func p(_ s: S) -> S? { s as! S? }
func r(_ x: Int) -> Int? { x as? Int }
