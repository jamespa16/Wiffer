struct S { var a = "" }; class C {}; final class D: C {}
func a(_ s: S) -> Int { switch s { case let v as S: return v.a.count; default: return 0 } }
func b(_ s: S) -> Int { if case let v as S = s { return v.a.count }; return 0 }
func c(_ s: D) -> C? { if case let v as C = s { return v }; return nil }
func d(_ s: D) -> Bool { if case is C = s { return true }; return false }
func e(_ s: D) -> Bool { switch s { case is C: return true; default: return false } }
func f(_ s: D) -> C? { switch s { case let v as C: return v; default: return nil } }
func g<X>(_ s: X) -> X? { switch s { case let v as X: return v; default: return nil } }
func h(_ s: (D, S)) -> C? { switch s { case (let v as C, is S): return v; default: return nil } }
func i(_ s: S?) -> Int { if let v = s as? S { return v.a.count }; return 0 }
func j(_ s: [D]) -> Int { var n = 0; for case let v as C in s { n += 1; _ = v }; return n }
