// Which of two solutions wins depends on how deep in the expression their overloads are:
// a list of arguments is a level of its own, a statement in a closure is none.
protocol RkP { var p: Int { get } }
struct RkS: RkP { var p: Int { 1 } }
func rkHp(_ x: some RkP) -> Int { x.p }
func rkHp(_ x: any RkP, k: Int = 1) -> any RkP { x }
func rkHg<T, U>(_ t: T, _ f: (T) throws -> U) rethrows -> U { try f(t) }
func rkIi<T: CustomStringConvertible>(_ t: T) -> Int { 1 }
func rkIi<T>(_ t: T) -> Int { 1 }
func rkW<T>(_ t: T) -> T { t }
func rkId<U>(_ f: () -> U) -> U { f() }
extension Int { func rkMe() -> Int { self } }

func rk1(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { "\($0)" } }
func rk2(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { "\($0)" } }
func rk3(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { "\($0)" } }
func rk4(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { "\($0)" } }
func rk5(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkIi($0) } }
func rk6(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkIi($0) } }
func rk7(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkIi($0) } }
func rk8(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkIi($0) } }
func rk9(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkIi($0)) } }
func rk10(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkIi($0)) } }
func rk11(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkIi($0)) } }
func rk12(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkIi($0)) } }
func rk13(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))) } }
func rk14(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))) } }
func rk15(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))) } }
func rk16(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))) } }
func rk17(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkW(rkIi($0)))) } }
func rk18(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkW(rkIi($0)))) } }
func rk19(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkW(rkIi($0)))) } }
func rk20(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkW(rkIi($0)))) } }
func rk21(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { _ = 1; return rkW(rkW(rkIi($0))) } }
func rk22(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { _ = 1; return rkW(rkW(rkIi($0))) } }
func rk23(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { _ = 1; return rkW(rkW(rkIi($0))) } }
func rk24(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { _ = 1; return rkW(rkW(rkIi($0))) } }
func rk25(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { let x = rkW(rkW(rkIi($0))); return x } }
func rk26(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { let x = rkW(rkW(rkIi($0))); return x } }
func rk27(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { let x = rkW(rkW(rkIi($0))); return x } }
func rk28(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { let x = rkW(rkW(rkIi($0))); return x } }
func rk29(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { let x = $0; return rkW(rkW(rkIi(x))) } }
func rk30(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { let x = $0; return rkW(rkW(rkIi(x))) } }
func rk31(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { let x = $0; return rkW(rkW(rkIi(x))) } }
func rk32(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { let x = $0; return rkW(rkW(rkIi(x))) } }
func rk33(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { if b { return rkW(rkW(rkIi($0))) } else { return 1 } } }
func rk34(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { if b { return rkW(rkW(rkIi($0))) } else { return 1 } } }
func rk35(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { if b { return rkW(rkW(rkIi($0))) } else { return 1 } } }
func rk36(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { if b { return rkW(rkW(rkIi($0))) } else { return 1 } } }
func rk37(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { b ? rkW(rkW(rkIi($0))) : 1 } }
func rk38(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { b ? rkW(rkW(rkIi($0))) : 1 } }
func rk39(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { b ? rkW(rkW(rkIi($0))) : 1 } }
func rk40(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { b ? rkW(rkW(rkIi($0))) : 1 } }
func rk41(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { 1 + rkW(rkW(rkIi($0))) } }
func rk42(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { 1 + rkW(rkW(rkIi($0))) } }
func rk43(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { 1 + rkW(rkW(rkIi($0))) } }
func rk44(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { 1 + rkW(rkW(rkIi($0))) } }
func rk45(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))) + 1 } }
func rk46(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))) + 1 } }
func rk47(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))) + 1 } }
func rk48(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))) + 1 } }
func rk49(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { -rkW(rkW(rkIi($0))) } }
func rk50(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { -rkW(rkW(rkIi($0))) } }
func rk51(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { -rkW(rkW(rkIi($0))) } }
func rk52(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { -rkW(rkW(rkIi($0))) } }
func rk53(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { [rkW(rkW(rkIi($0)))] } }
func rk54(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { [rkW(rkW(rkIi($0)))] } }
func rk55(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { [rkW(rkW(rkIi($0)))] } }
func rk56(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { [rkW(rkW(rkIi($0)))] } }
func rk57(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { [1: rkW(rkW(rkIi($0)))] } }
func rk58(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { [1: rkW(rkW(rkIi($0)))] } }
func rk59(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { [1: rkW(rkW(rkIi($0)))] } }
func rk60(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { [1: rkW(rkW(rkIi($0)))] } }
func rk61(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { (rkW(rkW(rkIi($0))), 1) } }
func rk62(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { (rkW(rkW(rkIi($0))), 1) } }
func rk63(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { (rkW(rkW(rkIi($0))), 1) } }
func rk64(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { (rkW(rkW(rkIi($0))), 1) } }
func rk65(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { (rkW(rkW(rkIi($0)))) } }
func rk66(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { (rkW(rkW(rkIi($0)))) } }
func rk67(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { (rkW(rkW(rkIi($0)))) } }
func rk68(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { (rkW(rkW(rkIi($0)))) } }
func rk69(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))).rkMe() } }
func rk70(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))).rkMe() } }
func rk71(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))).rkMe() } }
func rk72(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))).rkMe() } }
func rk73(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { [1][rkW(rkW(rkIi($0)))] } }
func rk74(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { [1][rkW(rkW(rkIi($0)))] } }
func rk75(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { [1][rkW(rkW(rkIi($0)))] } }
func rk76(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { [1][rkW(rkW(rkIi($0)))] } }
func rk77(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))) as Int } }
func rk78(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))) as Int } }
func rk79(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))) as Int } }
func rk80(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))) as Int } }
func rk81(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { x in rkId { rkW(rkW(rkIi(x))) } } }
func rk82(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { x in rkId { rkW(rkW(rkIi(x))) } } }
func rk83(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { x in rkId { rkW(rkW(rkIi(x))) } } }
func rk84(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { x in rkId { rkW(rkW(rkIi(x))) } } }
func rk85(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { "\(rkW(rkW(rkIi($0))))" } }
func rk86(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { "\(rkW(rkW(rkIi($0))))" } }
func rk87(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { "\(rkW(rkW(rkIi($0))))" } }
func rk88(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { "\(rkW(rkW(rkIi($0))))" } }
func rk89(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { if b { rkW(rkW(rkIi($0))) } else { 1 } } }
func rk90(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { if b { rkW(rkW(rkIi($0))) } else { 1 } } }
func rk91(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { if b { rkW(rkW(rkIi($0))) } else { 1 } } }
func rk92(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { if b { rkW(rkW(rkIi($0))) } else { 1 } } }
func rk93(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { switch 1 { case 1: rkW(rkW(rkIi($0))); default: 1 } } }
func rk94(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { switch 1 { case 1: rkW(rkW(rkIi($0))); default: 1 } } }
func rk95(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { switch 1 { case 1: rkW(rkW(rkIi($0))); default: 1 } } }
func rk96(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { switch 1 { case 1: rkW(rkW(rkIi($0))); default: 1 } } }
func rk97(_ st: RkS, _ b: Bool) { let _: Int = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))) } }
func rk98(_ st: RkS, _ b: Bool) { let _: Int = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))) } }
func rk99(_ st: RkS, _ b: Bool) { let _: Int = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))) } }
func rk100(_ st: RkS, _ b: Bool) { let _: Int = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))) } }
func rk101(_ st: RkS, _ b: Bool) { let x = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))) }; _ = x }
func rk102(_ st: RkS, _ b: Bool) { let x = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))) }; _ = x }
func rk103(_ st: RkS, _ b: Bool) { let x = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))) }; _ = x }
func rk104(_ st: RkS, _ b: Bool) { let x = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))) }; _ = x }
func rk105(_ st: RkS, _ b: Bool) { rkHg(rkW(rkW(rkHp(st)))) { _ = rkW(rkW(rkIi($0))) } }
func rk106(_ st: RkS, _ b: Bool) { rkHg(rkW(rkW(rkW(rkHp(st))))) { _ = rkW(rkW(rkIi($0))) } }
func rk107(_ st: RkS, _ b: Bool) { rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { _ = rkW(rkW(rkIi($0))) } }
func rk108(_ st: RkS, _ b: Bool) { rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { _ = rkW(rkW(rkIi($0))) } }
func rk109(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { [1: (rkW(rkW(rkIi($0))))] } }
func rk110(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { [1: (rkW(rkW(rkIi($0))))] } }
func rk111(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { [1: (rkW(rkW(rkIi($0))))] } }
func rk112(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { [1: (rkW(rkW(rkIi($0))))] } }
func rk113(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { [rkW(rkW(rkIi($0))): 1] } }
func rk114(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { [rkW(rkW(rkIi($0))): 1] } }
func rk115(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { [rkW(rkW(rkIi($0))): 1] } }
func rk116(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { [rkW(rkW(rkIi($0))): 1] } }
func rk117(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { [1: 2][rkW(rkW(rkIi($0)))] } }
func rk118(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { [1: 2][rkW(rkW(rkIi($0)))] } }
func rk119(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { [1: 2][rkW(rkW(rkIi($0)))] } }
func rk120(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { [1: 2][rkW(rkW(rkIi($0)))] } }
func rk121(_ st: RkS, _ b: Bool) { _ = try! rkHg(rkW(rkW(rkHp(st)))) { try rkW(rkW(rkIi($0))) } }
func rk122(_ st: RkS, _ b: Bool) { _ = try! rkHg(rkW(rkW(rkW(rkHp(st))))) { try rkW(rkW(rkIi($0))) } }
func rk123(_ st: RkS, _ b: Bool) { _ = try! rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { try rkW(rkW(rkIi($0))) } }
func rk124(_ st: RkS, _ b: Bool) { _ = try! rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { try rkW(rkW(rkIi($0))) } }
func rk125(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { try? rkW(rkW(rkIi($0))) } }
func rk126(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { try? rkW(rkW(rkIi($0))) } }
func rk127(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { try? rkW(rkW(rkIi($0))) } }
func rk128(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { try? rkW(rkW(rkIi($0))) } }
func rk129(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { try! (rkW(rkW(rkIi($0)))) } }
func rk130(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { try! (rkW(rkW(rkIi($0)))) } }
func rk131(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { try! (rkW(rkW(rkIi($0)))) } }
func rk132(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { try! (rkW(rkW(rkIi($0)))) } }
func rk133(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))) > 1 && b } }
func rk134(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))) > 1 && b } }
func rk135(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))) > 1 && b } }
func rk136(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))) > 1 && b } }
func rk137(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { b && rkW(rkW(rkIi($0))) > 1 } }
func rk138(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { b && rkW(rkW(rkIi($0))) > 1 } }
func rk139(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { b && rkW(rkW(rkIi($0))) > 1 } }
func rk140(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { b && rkW(rkW(rkIi($0))) > 1 } }
func rk141(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { b || (b && rkW(rkW(rkIi($0))) > 1) } }
func rk142(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { b || (b && rkW(rkW(rkIi($0))) > 1) } }
func rk143(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { b || (b && rkW(rkW(rkIi($0))) > 1) } }
func rk144(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { b || (b && rkW(rkW(rkIi($0))) > 1) } }
func rk145(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { Optional.some(rkW(rkW(rkIi($0)))) } }
func rk146(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { Optional.some(rkW(rkW(rkIi($0)))) } }
func rk147(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { Optional.some(rkW(rkW(rkIi($0)))) } }
func rk148(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { Optional.some(rkW(rkW(rkIi($0)))) } }
func rk149(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { .some(rkW(rkW(rkIi($0)))) as Int? } }
func rk150(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { .some(rkW(rkW(rkIi($0)))) as Int? } }
func rk151(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { .some(rkW(rkW(rkIi($0)))) as Int? } }
func rk152(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { .some(rkW(rkW(rkIi($0)))) as Int? } }
func rk153(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { [rkW(rkW(rkIi($0)))].first?.rkMe() } }
func rk154(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { [rkW(rkW(rkIi($0)))].first?.rkMe() } }
func rk155(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { [rkW(rkW(rkIi($0)))].first?.rkMe() } }
func rk156(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { [rkW(rkW(rkIi($0)))].first?.rkMe() } }
func rk157(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { [rkW(rkW(rkIi($0)))].first!.rkMe() } }
func rk158(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { [rkW(rkW(rkIi($0)))].first!.rkMe() } }
func rk159(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { [rkW(rkW(rkIi($0)))].first!.rkMe() } }
func rk160(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { [rkW(rkW(rkIi($0)))].first!.rkMe() } }
func rk161(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))) is Int } }
func rk162(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))) is Int } }
func rk163(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))) is Int } }
func rk164(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))) is Int } }
func rk165(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))) as? Int } }
func rk166(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))) as? Int } }
func rk167(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))) as? Int } }
func rk168(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))) as? Int } }
func rk169(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { Int(rkW(rkW(rkIi($0)))) } }
func rk170(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { Int(rkW(rkW(rkIi($0)))) } }
func rk171(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { Int(rkW(rkW(rkIi($0)))) } }
func rk172(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { Int(rkW(rkW(rkIi($0)))) } }
func rk173(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { [1].map(rkW(rkW(rkIi($0))).advanced) } }
func rk174(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { [1].map(rkW(rkW(rkIi($0))).advanced) } }
func rk175(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { [1].map(rkW(rkW(rkIi($0))).advanced) } }
func rk176(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { [1].map(rkW(rkW(rkIi($0))).advanced) } }
func rk177(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { \[Int].[rkW(rkW(rkIi($0)))] } }
func rk178(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { \[Int].[rkW(rkW(rkIi($0)))] } }
func rk179(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { \[Int].[rkW(rkW(rkIi($0)))] } }
func rk180(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { \[Int].[rkW(rkW(rkIi($0)))] } }
func rk181(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { [1][keyPath: \[Int].[rkW(rkW(rkIi($0)))]] } }
func rk182(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { [1][keyPath: \[Int].[rkW(rkW(rkIi($0)))]] } }
func rk183(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { [1][keyPath: \[Int].[rkW(rkW(rkIi($0)))]] } }
func rk184(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { [1][keyPath: \[Int].[rkW(rkW(rkIi($0)))]] } }
func rk185(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { type(of: rkW(rkW(rkIi($0)))) } }
func rk186(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { type(of: rkW(rkW(rkIi($0)))) } }
func rk187(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { type(of: rkW(rkW(rkIi($0)))) } }
func rk188(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { type(of: rkW(rkW(rkIi($0)))) } }
func rk189(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { x in [1].map { $0 + rkW(rkW(rkIi(x))) } } }
func rk190(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { x in [1].map { $0 + rkW(rkW(rkIi(x))) } } }
func rk191(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { x in [1].map { $0 + rkW(rkW(rkIi(x))) } } }
func rk192(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { x in [1].map { $0 + rkW(rkW(rkIi(x))) } } }
func rk193(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { for i in 1...rkW(rkW(rkIi($0))) { _ = i }; return 1 } }
func rk194(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { for i in 1...rkW(rkW(rkIi($0))) { _ = i }; return 1 } }
func rk195(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { for i in 1...rkW(rkW(rkIi($0))) { _ = i }; return 1 } }
func rk196(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { for i in 1...rkW(rkW(rkIi($0))) { _ = i }; return 1 } }
func rk197(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { guard rkW(rkW(rkIi($0))) > 1 else { return 1 }; return 2 } }
func rk198(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { guard rkW(rkW(rkIi($0))) > 1 else { return 1 }; return 2 } }
func rk199(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { guard rkW(rkW(rkIi($0))) > 1 else { return 1 }; return 2 } }
func rk200(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { guard rkW(rkW(rkIi($0))) > 1 else { return 1 }; return 2 } }
func rk201(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { switch rkW(rkW(rkIi($0))) { case 1: return 1; default: return 2 } } }
func rk202(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { switch rkW(rkW(rkIi($0))) { case 1: return 1; default: return 2 } } }
func rk203(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { switch rkW(rkW(rkIi($0))) { case 1: return 1; default: return 2 } } }
func rk204(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { switch rkW(rkW(rkIi($0))) { case 1: return 1; default: return 2 } } }
func rk205(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { x in switch 1 { case rkW(rkW(rkIi(x))): return 1; default: return 2 } } }
func rk206(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { x in switch 1 { case rkW(rkW(rkIi(x))): return 1; default: return 2 } } }
func rk207(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { x in switch 1 { case rkW(rkW(rkIi(x))): return 1; default: return 2 } } }
func rk208(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { x in switch 1 { case rkW(rkW(rkIi(x))): return 1; default: return 2 } } }
func rk209(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { var y = 1; y = rkW(rkW(rkIi($0))); return y } }
func rk210(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { var y = 1; y = rkW(rkW(rkIi($0))); return y } }
func rk211(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { var y = 1; y = rkW(rkW(rkIi($0))); return y } }
func rk212(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { var y = 1; y = rkW(rkW(rkIi($0))); return y } }
func rk213(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { var y = 1; y += rkW(rkW(rkIi($0))); return y } }
func rk214(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { var y = 1; y += rkW(rkW(rkIi($0))); return y } }
func rk215(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { var y = 1; y += rkW(rkW(rkIi($0))); return y } }
func rk216(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { var y = 1; y += rkW(rkW(rkIi($0))); return y } }
func rk217(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))).self } }
func rk218(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))).self } }
func rk219(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))).self } }
func rk220(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))).self } }
func rk221(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { (0...rkW(rkW(rkIi($0)))).count } }
func rk222(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { (0...rkW(rkW(rkIi($0)))).count } }
func rk223(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { (0...rkW(rkW(rkIi($0)))).count } }
func rk224(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { (0...rkW(rkW(rkIi($0)))).count } }
func rk225(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { x in do { return rkW(rkW(rkIi(x))) } } }
func rk226(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { x in do { return rkW(rkW(rkIi(x))) } } }
func rk227(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { x in do { return rkW(rkW(rkIi(x))) } } }
func rk228(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { x in do { return rkW(rkW(rkIi(x))) } } }
func rk229(_ st: RkS, _ b: Bool) { if rkHg(rkW(rkW(rkHp(st))), { rkW(rkW(rkIi($0))) }) == 1 { } }
func rk230(_ st: RkS, _ b: Bool) { if rkHg(rkW(rkW(rkW(rkHp(st)))), { rkW(rkW(rkIi($0))) }) == 1 { } }
func rk231(_ st: RkS, _ b: Bool) { if rkHg(rkW(rkW(rkW(rkW(rkHp(st))))), { rkW(rkW(rkIi($0))) }) == 1 { } }
func rk232(_ st: RkS, _ b: Bool) { if rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st)))))), { rkW(rkW(rkIi($0))) }) == 1 { } }
func rk233(_ st: RkS, _ b: Bool) { switch rkHg(rkW(rkW(rkHp(st))), { rkW(rkW(rkIi($0))) }) { default: break } }
func rk234(_ st: RkS, _ b: Bool) { switch rkHg(rkW(rkW(rkW(rkHp(st)))), { rkW(rkW(rkIi($0))) }) { default: break } }
func rk235(_ st: RkS, _ b: Bool) { switch rkHg(rkW(rkW(rkW(rkW(rkHp(st))))), { rkW(rkW(rkIi($0))) }) { default: break } }
func rk236(_ st: RkS, _ b: Bool) { switch rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st)))))), { rkW(rkW(rkIi($0))) }) { default: break } }
func rk237(_ st: RkS, _ b: Bool) { for _ in 0...rkHg(rkW(rkW(rkHp(st))), { rkW(rkW(rkIi($0))) }) { } }
func rk238(_ st: RkS, _ b: Bool) { for _ in 0...rkHg(rkW(rkW(rkW(rkHp(st)))), { rkW(rkW(rkIi($0))) }) { } }
func rk239(_ st: RkS, _ b: Bool) { for _ in 0...rkHg(rkW(rkW(rkW(rkW(rkHp(st))))), { rkW(rkW(rkIi($0))) }) { } }
func rk240(_ st: RkS, _ b: Bool) { for _ in 0...rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st)))))), { rkW(rkW(rkIi($0))) }) { } }
func rk241(_ st: RkS, _ b: Bool) { _ = b ? rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))) } : 1 }
func rk242(_ st: RkS, _ b: Bool) { _ = b ? rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))) } : 1 }
func rk243(_ st: RkS, _ b: Bool) { _ = b ? rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))) } : 1 }
func rk244(_ st: RkS, _ b: Bool) { _ = b ? rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))) } : 1 }
func rk245(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { "\(rkW(rkW(rkIi($0)))) \($0) x" } }
func rk246(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { "\(rkW(rkW(rkIi($0)))) \($0) x" } }
func rk247(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { "\(rkW(rkW(rkIi($0)))) \($0) x" } }
func rk248(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { "\(rkW(rkW(rkIi($0)))) \($0) x" } }
func rk249(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi(($0)))) + 1 + 2 + 3 } }
func rk250(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi(($0)))) + 1 + 2 + 3 } }
func rk251(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi(($0)))) + 1 + 2 + 3 } }
func rk252(_ st: RkS, _ b: Bool) { _ = rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi(($0)))) + 1 + 2 + 3 } }
func rk253(_ st: RkS, _ b: Bool) { _ = 1 + rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))) } + 2 }
func rk254(_ st: RkS, _ b: Bool) { _ = 1 + rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))) } + 2 }
func rk255(_ st: RkS, _ b: Bool) { _ = 1 + rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))) } + 2 }
func rk256(_ st: RkS, _ b: Bool) { _ = 1 + rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))) } + 2 }
func rk257(_ st: RkS, _ b: Bool) { _ = [rkHg(rkW(rkW(rkHp(st)))) { rkW(rkW(rkIi($0))) }] }
func rk258(_ st: RkS, _ b: Bool) { _ = [rkHg(rkW(rkW(rkW(rkHp(st))))) { rkW(rkW(rkIi($0))) }] }
func rk259(_ st: RkS, _ b: Bool) { _ = [rkHg(rkW(rkW(rkW(rkW(rkHp(st)))))) { rkW(rkW(rkIi($0))) }] }
func rk260(_ st: RkS, _ b: Bool) { _ = [rkHg(rkW(rkW(rkW(rkW(rkW(rkHp(st))))))) { rkW(rkW(rkIi($0))) }] }

// A `let` that gets its value later is only read in a closure.
func rkLate1(_ i: Int) { let v: Int; v = i; let w = { v }(), x = { () -> Int in v }(); _ = (w, x); _ = { v }; _ = [1].map { _ in v } }
func rkLate2(_ i: Int) { let v: Int; v = switch i { case 1: i; default: i + 2 }; let w = { switch i { case 3...: v; default: -i } }(); _ = { if i > 1 { v } else { 2 } }(); _ = w }

// Closures for a function type with `inout`, as branches.
func rkInout(_ b: Bool, _ n: inout Int) {
    let f: (inout Int) -> Void = b ? { $0 += 1 } : { $0 -= 1 }
    let g: ((inout Int) -> Void)? = b ? { (x: inout Int) in x += 1 } : nil
    f(&n); g?(&n)
}

// The small part of an expression is solved before the large one.
struct RkFeed { mutating func feed(_ a: [UInt8]) { } }
func rkParts(_ s: inout [UInt8], _ d: RkFeed) {
    s[5 + 4 + 2 + 32 + 1 + 1 + 1 + 1] = 0x05
    var c = d
    func altered(_ f: (inout [UInt8]) -> Void) -> [UInt8] { [] }
    c.feed(altered { $0[5 + 4 + 2 + 32 + 1 + 1] = 0x05 })
}

// Closures whose `$0` is `inout` as a part of other types.
func inoutPair<S: Sequence>(_ s: S, _ k: S.Element) -> (Int, S.Element) { fatalError() }
func inoutPair<S: Sequence>(last k: S.Element?, _ s: S) -> (Int, S.Element) { fatalError() }
func inoutParts(_ b: Bool) {
    _ = inoutPair([], { $0 += 1 })
    _ = inoutPair([nil], { $0 += 1 })
    _ = inoutPair(last: { $0 += 1 }, [nil])
    let maybe: ((inout Int) -> Void)? = b ? { $0 += 1 } : nil
    _ = maybe
}
// swiftc takes the closure for the parameter's own function here.
func defaultClosure(_ a: @autoclosure () -> Any = { 1 }) { _ = a() }
func defaultClosure2(_ a: @autoclosure () -> () -> Int = ({ 1 })) { _ = a() }
// A set of overloads that waits for its base comes after those made since.
func mappedCounts(_ v: [Int]) -> Int { v.map { $0 + 1 }.count + v.map { $0 + 2 }.count + v.map { $0 + 3 }.count }
func mappedArrays(_ s: [UInt8]) -> [UInt8] { Array(s[1...]) + Array(s[2...]) + Array(s[3...]) }
// The parts of a key path count as much as the key path itself.
class RkPaths { var p: Int = 0 }
func rkPath<S: Sequence>(_ s: S, _ k: KeyPath<S, S.Element>) -> (Int, S.Element) { fatalError() }
func rkPath<S: Sequence>(path k: KeyPath<S, S.Element>, _ s: S) -> (Int, S.Element) { fatalError() }
func rkLazy(_ a: [RkPaths]) {
    _ = rkPath(a.lazy.map { $0.p }, \.[0])
    _ = rkPath(path: \.[0], a.lazy.map { $0.p })
}
// A `try` in a `defer` doesn't make the closure throw.
func rkRun(_ f: () throws -> Void) rethrows { try f() }
func rkDefers() {
    rkRun { defer { try print("a") }; print("b") }
    let f = { if true { defer { try print("a") }; print("b") } }
    f()
}

// What has a type already still connects the parts of an expression: the array is one of optionals.
enum RkRaw: Int { case a, b }
func rkParts(_ n: RkRaw, _ i: Int, _ s: String) {
    _ = [RkRaw.b, n].flatMap { $0 == RkRaw(rawValue: 1) }
    _ = [n, n].map { $0 == RkRaw(rawValue: 1) }
    _ = [n].map { $0 == RkRaw(rawValue: 1) }
    _ = [n, n].filter { $0 == RkRaw(rawValue: 1) }
    let r: [Bool] = [n, n].map { $0 != RkRaw(rawValue: 1) }
    _ = [i, 1].map { Int(s) == $0 }
    _ = r
}

// Which of a type's protocols is looked through first: a worse solution ends the search for
// other types after some overloads and not after others.
class RkA {}
class RkB: RkA {}
protocol RkP0 { }
extension RkP0 { func f(_ x: Int) -> Int { 1 }; func h() -> Int { 1 } }
protocol RkP1: RkP0 { }
extension RkP1 { func f(_ x: Double) -> Double { 1 }; func h() -> Double { 1 } }
protocol RkP2 { }
extension RkP2 { func f(_ x: Float) -> Float { 1 }; func h() -> Float { 1 } }
struct RkS1: RkP1, RkP2 { }
struct RkS2: RkP2 { }
extension RkS2: RkP1 { }
class RkC1: RkP1 { }
class RkC2: RkC1, RkP2 { func h() -> String { "" } }
func rkOrder(_ c: AnyObject, _ a: RkA, _ b: RkB, _ s: [Int: RkA], _ t: String) {
    _ = [c, b].lazy.filter { $0 === c }.first
    _ = [a, b].lazy.filter { $0 === a }.first
    _ = [a, a].lazy.filter { $0 === a }
    _ = [a, a].lazy.filter { $0 === a }.isEmpty
    _ = [a, a].lazy.prefix(1).filter { $0 === a }.first
    _ = [a].reversed().lazy.filter { $0 === a }.first
    _ = s.lazy.filter { $0.value === c }.first
    _ = t.lazy.filter { $0 == "a" }.first
    let r: Any = RkS2().f(1.0), q: Any = [RkS1()].lazy.map { $0.f(2) }.first, u: Any = RkC2().h() as String
    _ = (r, q, u, RkS1().f(1), RkC2().f(1))
}

// Which of a branch's literals comes last decides which variable gets a type first, and what was
// tried before decides that.
func rkLiterals(_ ia: [Int], _ i: Int, _ o: Int?) {
    let r = [ia].flatMap { $0 == ia ? 1 : 2.5 }
    let q = [ia].compactMap { $0 == ia ? 1 : 2.5 }
    let u = [[], [1]].flatMap { $0 == [i] + ia ? 1 : 2.5 }
    let v = [o].flatMap { x in x == o ? 1 : 2.5 }
    _ = (r, q, u, v)
}

// Where an array becomes one of optionals: a set of overloads that a choice is undone for goes
// before what stood behind it, wherever that is by then, and what an element's type is counts
// only if it was known when the constraint about it was made.
func rkOrder(_ a: [Int], _ i: Int) {
    var r: [Int?] = Array(Array(a.reversed()))
    r = Array(Array(a.reversed()).reversed())
    r = Array(Array(a.filter { $0 > i }.reversed()).reversed())
    r = Array(Array(a.filter { $0 > i }.reversed()))
    r = Array(a.filter { $0 > i }.reversed())
    let s: [Int] = Array(Array(a.filter { $0 > i }.reversed()).reversed())
    _ = (r, s)
}

// A literal that something else is made from already counts for nothing further on: `T` is `Int??`.
func rkOne<T>(_ x: T, _ y: T) -> T { x }
func rkMade<T>(_ x: T, _ y: () -> T) -> T { x }
func rkCovered(_ i: Int, _ b: Bool, _ oi: Int?) {
    var r: Int?? = rkOne(i, b ? rkMade(1) { i } : nil)
    r = rkOne([i, i][0], oi == nil ? rkMade(1) { i } : nil)
    r = rkOne(b ? rkMade(1) { i } : nil, i)
    r = rkOne(i, b ? rkMade(i) { i } : nil)
    r = rkOne(i, b ? 1 : nil)
    let s: [Any]?? = rkOne([i], b ? rkMade([]) { [i] } : nil)
    _ = (r, s)
}

// What `T` is counts between two solutions, though other choices were made before it was one:
// the `T` of `map`, and what a set is of when only the closure is left.
func rkSame(_ x: Int) -> Int { x }
func rkSame(_ x: String) -> Int? { nil }
func rkBefore(_ a: [Int], _ d: [String: Int]) {
    var r: Int? = [].map(rkSame).first ?? a.first
    r = [].map(rkSame).first ?? Array(a).first
    r = [].map(rkSame).first ?? Array(d.values).first
    let f = { () -> Int? in [].map(rkSame).first ?? a.first }
    _ = (r, f)
}
func rkSet(_ x: Double) {
    let r: Any = Set([2 * 1.5]).filter { $0 == nil }.first
    let s = Set([2 * 1.5]).filter { $0 == nil }
    let t = Set([x * x]).filter { $0 == nil }
    let u = Array([2 * 1.5]).filter { $0 == nil }
    _ = (r, s, t, u)
}
// What is left of `==`'s argument is of the part that its closure is of, so nothing is solved
// by itself, and the second `==` finds the literals as the first one did.
class RkEqual: Equatable { static func == (a: RkEqual, b: RkEqual) -> Bool { true } }
class RkBelow: RkEqual { }
func rkParts(_ a: [RkBelow], _ b: RkEqual) {
    _ = [[RkBelow()], [b]].flatMap { $0 == a ? 1 : 2.5 }
    _ = [[RkBelow()], [b], [], []].flatMap { $0 == a ? 1 : 2.5 }
    _ = [[RkBelow()], [b]].map { $0 == a ? 1 : 2.5 }
}
