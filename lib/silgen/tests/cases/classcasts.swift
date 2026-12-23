// casts and conversions of classes and of what must be one
class Ins { func a() -> Int { 1 }; var z = 2 }
class Su: Ins {}
protocol Pr where Self: Ins { }
protocol Q: Pr { }
extension Pr { var up: Ins { self }; func me() -> Ins { let i: Ins = self; return i } }
extension Q { var up2: Ins { self } }
func pass<P: Pr>(_ p: P) -> Int { let i: Ins = p; return i.z }
func thr<I: Ins>(_ i: Ins, _ t: I.Type) -> I { i as! I }
func pat<I: Ins>(_ i: Ins, _ t: I.Type) -> Int { switch i { case let x as I: return x.z; case is Su: return 3; default: return 0 } }
