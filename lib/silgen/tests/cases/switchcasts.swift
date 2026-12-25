// Casts to a class in a switch: the value is lent to the cast, and a switch that isn't
// proven exhaustive ends with _diagnoseUnexpectedEnumCase.
class I { var i = 0 }
final class G: I { }
enum B { case box(G), un }
enum M: ~Copyable { case a(G), b }
struct S { var g: G }
func d1(_ b: B) -> Int { switch b { case .box(let v as I): return v.i; case .un: return 2 } }
func d2(_ b: G) -> Int { switch b { case let v as I: return v.i } }
func d3(_ b: (B, B)) -> Int { switch b { case (.box(let v as I), _): return v.i; case (.un, _): return 2 } }
func d4(_ b: B?) -> Int { switch b { case .some(.box(let v as I)): return v.i; case .some(.un): return 2; case nil: return 1 } }
func d5<T>(_ b: B, _ t: T) -> Int { switch b { case .box(is I): return 1; case .un: return 2 } }
func d6(_ b: B) -> Int { switch b { case .box(_ as I): return 1; case .un: return 2 } }
func d7(_ b: borrowing M) -> Int { switch b { case .a(let v as I): return v.i; case .b: return 2 } }
func mk() -> B { .un }
func d8() -> Int { switch mk() { case .box(let v as I): return v.i; case .un: return 2 } }
func d9(_ b: inout B) -> Int { switch b { case .box(let v as I): return v.i; case .un: return 2 } }
func da(_ b: Int) -> Int { switch b { case let v as Int: return v } }
