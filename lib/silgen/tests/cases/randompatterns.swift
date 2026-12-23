// The first of patterns.py's functions for seed 1: patterns.py FILE 1 120
class C { var n = 0 }; final class D: C { var s = "" }
protocol P { var p: Int { get } }; struct S: P { var p = 1, s = "" }; extension C: P { var p: Int { n } }
enum E { case a, b(Int), c(String, Int), d(S?), e(C) }
indirect enum T { case leaf(String), pair(T, T), none }
enum G<X> { case one(X), two(X, Int), zero }
enum F: Error { case x, y(Int), z(String) }
struct Z: Equatable { var a = 0; static func == (a: Z, b: Z) -> Bool { a.a == b.a } }
func use(_ x: Int) -> Int { x }
func ok(_ x: Int) -> Bool { x > 0 }
func some<V>(_ x: V) -> Int { 1 }
func change<V>(_ x: inout V) {}
func f0(_ a: (G<String>, String), _ q: Bool) -> Int { var n = 0; switch a { case (.two("a", 1...3), let v1) where q: n = 1 + v1.count; if q { break }; n += 1; case (.two("b", -1), "b"): return 1; case (let v2, ""): n += 1 + some(v2); case (.zero, "b") where q: n = 1; if q { break }; n += 1; case _: break }; return n }
func f1<X>(_ a: (Bool?, G<X>), _ q: Bool) -> Int { var n = 0; switch a { case (_?, .zero): n += 1; case (false?, .zero): n = 1; if q { break }; n += 1; case (.none, .two(let v1, var v2)): n += 1 + some(v1) + v2; case (let v4, _): n = 1 + (v4 == nil ? 1 : 2); if q { break }; n += 1; case (_, .one(let v5)): n += 1 + some(v5); default: return 0 }; return n }
func f2<X>(_ a: (E, Int, X), _ q: Bool) -> Int { if case (.d(_), var v2, var v3) = a, ok(v2) { return 1 + v2 } else { return 0 } }
func f3<X>(_ a: (Bool, X), _ q: Bool) -> Int { var n = 0; switch a { case (_, let v1): n = 1 + some(v1); if q { break }; n += 1; case (true, let v2): n = 1; if q { break }; n += 1; case (false, let v3): n += 1; default: return 0 }; return n }
func f4(_ a: inout (C, F), _ q: Bool) -> Int { var n = 0; switch a { case (let v1, _) where q: n += 1 + v1.p; case (is D, .z("b")) where q: return 1; case (let v2 as D, .y(_)): n += 1 + v2.p; case (is D, _) where q: return 1; case (let v4, _): n += 1 + v4.p; case _: break }; return n }
func f5<X>(_ a: (X?, Int?), _ q: Bool) -> Int { var n = 0; switch a { case (let v1?, nil) where q: n = 1 + some(v1); if q { break }; n += 1; case _: break }; return n }
func f6(_ a: [(F, Z)], _ q: Bool) -> Int { var n = 0; for case (.y(..<9), let v3) in a where q { n += 1 + some(v3) }; return n }
func f7(_ a: (String?, String), _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case (.none, _): n += 1; default: n -= 1 }; return n }
func f8(_ a: (T, Int?), _ q: Bool) -> Int { var n = 0; switch a { case (_, let v1): n += 1 + (v1 == nil ? 1 : 2); case (_, .some(-1)): n = 1; if q { break }; n += 1; case (.pair(.pair(let v2, .none), .pair(let v3, let v4)), 1) where q: n += 1 + some(v2) + some(v3) + some(v4); case (.none, let v5): n += 1 + (v5 == nil ? 1 : 2); case (let v6, var v7?) where ok(v7): n = 1 + some(v6) + v7; if q { break }; n += 1; case _: break }; return n }
func f9<X>(_ a: [(G<X>, Bool)], _ q: Bool) -> Int { var n = 0; for case (.one(let v1), false) in a { n += 1 }; return n }
func f10(_ a: (Z, Int?), _ q: Bool) -> Int { guard case (Z(a: 1), .some(0)) = a else { return 0 }; return 1 }
func f11(_ a: (C?, G<String>, Int), _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case (.some(var v1), .one("a"), -1) where q: return 1; case (.none, _, -1): n += 1; default: n -= 1 }; return n }
func f12(_ a: C?, _ q: Bool) -> Int { guard case .some(let v1) = a else { return 0 }; return 1 + v1.p }
func f13<X>(_ a: (E?, X, Z), _ q: Bool) -> Int { var a = a; if q { change(&a) }; guard case (.b?, let v2, Z(a: 1)) = a else { return 0 }; return 1 + some(v2) }
func f14(_ a: (F, Z), _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case (.z("b"), Z(a: 1)) where q: n = 1; if q { break }; n += 1; default: n -= 1 }; return n }
func f15(_ a0: String, _ a1: G<Int?>, _ q: Bool) -> Int { guard case ("a", .one(_)) = (a0, a1) else { return 0 }; return 1 }
func f16(_ a: [(G<Int?>, Bool?, C?)], _ q: Bool) -> Int { var n = 0; for case (.two(.some(100...), 0), true?, let v2) in a { n += 1 + some(v2) }; return n }
func f17<X>(_ a: ((T, G<X>?), F), _ q: Bool) -> Int { var a = a; if q { change(&a) }; guard case ((.leaf("b"), _), .x) = a else { return 0 }; return 1 }
func f18(_ a: Bool, _ q: Bool) -> Int { return switch a { case false: 1; default: 0 } }
func f19<X>(_ a0: E, _ a1: G<X>?, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case (.c("a", -1), nil) where q: n = 1; if q { break }; n += 1; case (.d(.none), var v1) where q: n += 1 + some(v1); default: n -= 1 }; return n }
func f20<X>(_ a: G<X>, _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case .one(let v2): n += 1 + some(v2); case .one(let v3): return 1 + some(v3); default: return 0 }; return n }
func f21<X>(_ a: [(E?, G<X>, C)], _ q: Bool) -> Int { var n = 0; for case (nil, _, let v2 as D) in a { n += 1 }; return n }
func f22<X>(_ a0: X?, _ a1: (any P)?, _ a2: Bool?, _ q: Bool) -> Int { var n = 0; switch (a0, a1, a2) { case (_?, let v1, _) where q: n += 1 + some(v1); case (let v2, _, .none): n = 1 + some(v2); if q { break }; n += 1; case (let v3?, var v4, let v5) where q: n = 1 + some(v3) + some(v4) + (v5 == nil ? 1 : 2); if q { break }; n += 1; case (_?, _, .some(false)): n = 1; if q { break }; n += 1; case (.none, _, .some(false)): n += 1; default: return 0 }; return n }
func f23<X>(_ a: (C?, G<X>?), _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case (_?, _): return 1; case (let v3?, .some(.two(var v4, 1...3))): n += 1 + v3.p; case (var v6?, _): return 1 + v6.p; case (_, .two(var v7, 1...3)?) where q: return 1 + some(v7); case (nil, nil): n += 1; case _: break }; return n }
func f24(_ a: inout (Int?, String?, C?), _ q: Bool) -> Int { var n = 0; switch a { case (let v1, "b"?, _): n += 1 + (v1 == nil ? 1 : 2); case (nil, nil, .none): return 1; case (_, .some("b"), _), (7, ""?, nil): n += 1; case _: break }; return n }
func f25<X>(_ a: (Bool, G<X>), _ q: Bool) -> Int { guard case (false, _) = a, q else { return 0 }; return 1 }
func f26<X>(_ a: (G<X>, S), _ q: Bool) -> Int { return switch a { case (.two(let v1, 1...3), var v2): 1 + some(v1) + v2.p; case (.two(let v3, _), _) where q: 1 + some(v3); case (.one(let v4), let v5): 1 + v5.p; default: 0 } }
func f27(_ a: (F, G<Int?>), _ q: Bool) -> Int { var n = 0; switch a { case (let v2, _): return 1 + some(v2); case (let v4, .two(let v5, -1)) where q: n = 1 + some(v4) + (v5 == nil ? 1 : 2); if q { break }; n += 1; case (.z(_), let v6) where q: n += 1 + some(v6); case (let v7, let v8): return 1 + some(v8); case (_, _): n += 1; default: return 0 }; return n }
func f28<X>(_ a: (Bool?, X), _ q: Bool) -> Int { var n = 0; switch a { case (let v1, let v2): return 1 + (v1 == nil ? 1 : 2); case (.some(true), _): return 1; case (.some(false), let v3): n += 1 + some(v3); case (nil, let v4) where q: n += 1; case _: break }; return n }
func f29(_ a: (((any P)?, T), Bool), _ q: Bool) -> Int { var n = 0; switch a { case ((_, .leaf("a")), true): n += 1; case ((.none, .leaf("a")), _), _: return 1; default: n -= 1 }; return n }
func f30(_ a0: String?, _ a1: G<Int?>, _ a2: (any P)?, _ q: Bool) -> Int { var n = 0; switch (a0, a1, a2) { case (_, .zero, let v1?): n += 1; case (nil, .zero, _?): return 1; case (let v3?, .one(.some(100...)), var v4?): n += 1 + v3.count + some(v4); case (.none, .two(.none, 1...3), let v5?): n += 1 + some(v5); case (_, .zero, _) where q: n += 1; default: n -= 1 }; return n }
func f31(_ a: (Bool?, Z), _ q: Bool) -> Int { var n = 0; switch a { case (_?, Z(a: 1)) where q: n = 1; if q { break }; n += 1; case (_, Z(a: 1)): n = 1; if q { break }; n += 1; case (_?, Z(a: 1)) where q: n += 1; case _: break }; return n }
func f32<X>(_ a: [(G<Int?>, X?)], _ q: Bool) -> Int { var n = 0; for case (.two(.some(1...3), let v2), let v3?) in a where ok(v2) { n += 1 }; return n }
func f33<X>(_ a: [(Z, G<X>?)], _ q: Bool) -> Int { var n = 0; for case (Z(a: 1), nil) in a { n += 1 }; return n }
func f34(_ a: C?, _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case .some(var v1 as D) where q: n += 1 + v1.p; case .none: n += 1; default: n -= 1 }; return n }
func f35(_ a: [((Bool?, E?), String?)], _ q: Bool) -> Int { var n = 0; for case ((nil, .b(1...3)?), let v2) in a { n += 1 }; return n }
func f36(_ a: (Bool?, Int?), _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case (true?, _) where q: n += 1; case (_?, _?): return 1; case (var v3, .none) where q: return 1 + (v3 == nil ? 1 : 2); case _: break }; return n }
func f37(_ a: (C?, C), _ q: Bool) -> Int { var n = 0; switch a { case (nil, _): return 1; case (.some(let v2 as D), let v3): n = 1 + v2.p + v3.p; if q { break }; n += 1; case (var v4?, is D): n = 1; if q { break }; n += 1; case _: break }; return n }
func f38<X>(_ a: ((C?, G<X>?), X?), _ q: Bool) -> Int { var n = 0; switch a { case ((let v1, .some(.zero)), .none): n += 1 + some(v1); case ((_, .some(.one(let v2))), nil) where q: n += 1 + some(v2); case (let v3, let v4?): n += 1 + some(v3) + some(v4); case ((let v5, _?), var v6) where q: n += 1 + some(v5) + some(v6); case (_, .none) where q: return 1; default: n -= 1 }; return n }
func f39(_ a: inout G<Int?>, _ q: Bool) -> Int { var n = 0; switch a { case .one(1) where q: n += 1; default: n -= 1 }; return n }
func f40(_ a: (C, String?), _ q: Bool) -> Int { var n = 0; switch a { case _: return 1; case (_, _) where q: n += 1; case (_, .none): n = 1; if q { break }; n += 1; case (is D, "a"?): n = 1; if q { break }; n += 1; default: return 0 }; return n }
func f41<X>(_ a0: G<X>?, _ a1: S, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case (.some(.two(let v1, ..<9)), let v2) where q: n += 1 + some(v1) + v2.p; case (.some(_), _): return 1; case (_, let v3): n += 1 + v3.p; case (.some(var v4), _) where q: n += 1 + some(v4); default: n -= 1 }; return n }
func f42<X>(_ a: inout (X, Int?), _ q: Bool) -> Int { return switch a { case (let v3, _): 1 + some(v3); default: 0 } }
func f43(_ a: [(C?, G<String>)], _ q: Bool) -> Int { var n = 0; for case (.some(let v1 as D), _) in a { n += 1 + v1.p }; return n }
func f44<X>(_ a0: String, _ a1: G<X>?, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case ("b", _?): n += 1; case ("b", .some(_)) where q: n += 1; default: return 0 }; return n }
func f45<X>(_ a0: X, _ a1: X?, _ q: Bool) -> Int { if case (var v2, .none) = (a0, a1) { return 1 + some(v2) } else { return 0 } }
func f46(_ a0: Bool?, _ a1: (any P)?, _ q: Bool) -> Int { return switch (a0, a1) { case (_, let v1) where q: 1 + some(v1); case (false?, let v2?): 1 + some(v2); default: 0 } }
func f47(_ a: [(C?, any P)], _ q: Bool) -> Int { var n = 0; for case (let v1, is C) in a { n += 1 + some(v1) }; return n }
func f48<X>(_ a: ((any P, G<X>?), Bool), _ q: Bool) -> Int { guard case (_, false) = a, q else { return 0 }; return 1 }
func f49<X>(_ a: [(((any P)?, X), any P)], _ q: Bool) -> Int { var n = 0; for case ((.none, let v1), var v2 as D) in a { n += 1 + some(v1) + v2.p }; return n }
func f50<X>(_ a0: C?, _ a1: G<X>, _ a2: C?, _ q: Bool) -> Int { var n = 0; switch (a0, a1, a2) { case (_?, .two(let v1, let v2), _?): n += 1 + v2; default: return 0 }; return n }
func f51(_ a: inout (E, String?), _ q: Bool) -> Int { var n = 0; switch a { case (var v1, "x"): n += 1 + some(v1); case (.b(_), _) where q: n += 1; case (.c, "b"?) where q: n = 1; if q { break }; n += 1; default: n -= 1 }; return n }
func f52<X>(_ a: [(E, G<X>, E)], _ q: Bool) -> Int { var n = 0; for case (E.a, .two(let v1, 100...), let v2) in a { n += 1 + some(v1) + some(v2) }; return n }
func f53(_ a: Bool?, _ q: Bool) -> Int { var n = 0; switch a { case false?: n = 1; if q { break }; n += 1; case .some(true) where q: n += 1; case .some(_) where q: n = 1; if q { break }; n += 1; case true? where q: n += 1; case .some(let v6) where q: return 1 + (v6 ? 1 : 2); case _: break }; return n }
func f54(_ a: [T], _ q: Bool) -> Int { var n = 0; for case .none in a { n += 1 }; return n }
func f55(_ a: String?, _ q: Bool) -> Int { guard case .none = a, q else { return 0 }; return 1 }
func f56<X>(_ a: X, _ q: Bool) -> Int { var n = 0; switch a { case var v5: n += 1 + some(v5); case _: n += 1; case let v13: return 1 + some(v13); case var v17: n = 1 + some(v17); if q { break }; n += 1; case let v20 where q: return 1 + some(v20); default: return 0 }; return n }
func f57<X>(_ a: (G<X>?, Bool, G<String>), _ q: Bool) -> Int { var a = a; if q { change(&a) }; if case (var v1, false, .two("a", ..<9)) = a { return 1 + some(v1) } else { return 0 } }
func f58(_ a: (G<Int?>, String?, G<Int?>), _ q: Bool) -> Int { var a = a; if q { change(&a) }; if case (.one(nil), .some("b"), _) = a { return 1 } else { return 0 } }
func f59(_ a: inout (C?, Bool), _ q: Bool) -> Int { guard case (let v1, true) = a else { return 0 }; return 1 + some(v1) }
func f60(_ a: inout ((any P)?, Int), _ q: Bool) -> Int { return switch a { case (_?, 0) where q: 1; default: 0 } }
func f61<X>(_ a: G<X>?, _ q: Bool) -> Int { var n = 0; switch a { case .none where q: n += 1; default: n -= 1 }; return n }
func f62(_ a: (Bool?, G<String>, E?), _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case (_, let v1, .a?) where q: n += 1 + some(v1); case (nil, .zero, _): n += 1; default: n -= 1 }; return n }
func f63(_ a: inout (S, String?), _ q: Bool) -> Int { var n = 0; switch a { case (var v2, .none) where q: n += 1 + v2.p; case (var v3, nil): n += 1; case (_, "y"): n += 1; case (_, .some("b")) where q: return 1; default: return 0 }; return n }
func f64(_ a: E?, _ q: Bool) -> Int { return switch a { case nil where q: 1; default: 0 } }
func f65(_ a: Bool?, _ q: Bool) -> Int { var n = 0; switch a { case .some(false): n += 1; case _: break }; return n }
func f66(_ a: ((any P)?, any P), _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case (.some(let v1), let v2 as S) where q: n += 1 + some(v1) + v2.p; case (nil, is C) where q: n = 1; if q { break }; n += 1; default: n -= 1 }; return n }
func f67(_ a: (any P, S), _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case (is C, let v2) where q: n += 1 + v2.p; case (is S, var v3) where q: n += 1 + v3.p; case (is S, let v5): return 1 + v5.p; case (let v7 as D, var v8): n += 1 + v7.p + v8.p; default: return 0 }; return n }
func f68<X>(_ a: ((String?, T), G<X>?), _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case (_, var v1): return 1 + some(v1); case _: break }; return n }
func f69(_ a: [T], _ q: Bool) -> Int { var n = 0; for case .none in a where q { n += 1 }; return n }
func f70<X>(_ a: (X, String?), _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case (let v1, .none) where q: return 1; default: n -= 1 }; return n }
func f71(_ a: inout Bool, _ q: Bool) -> Int { return switch a { case true: 1; case false: 1; default: 0 } }
func f72(_ a: T, _ q: Bool) -> Int { var a = a; if q { change(&a) }; var n = 0; switch a { case .pair(.pair(.pair(.leaf(_), .none), .pair(_, .none)), .leaf("a")): n += 1; case .none: n += 1; case .none: n = 1; if q { break }; n += 1; case .leaf(var v2): n = 1 + v2.count; if q { break }; n += 1; case _: break }; return n }
func f73(_ a: inout (G<Int?>, G<Int?>, E), _ q: Bool) -> Int { return switch a { case (.one(.none), .zero, _): 1; case (let v3, _, .c("b", var v4)): 1 + some(v3) + v4; case (_, .one(let v5), .d(let v6?)) where q: 1 + (v5 == nil ? 1 : 2); default: 0 } }
func f74(_ a: (any P, F, Int), _ q: Bool) -> Int { var n = 0; switch a { case (is S, _, 0): return 1; case (let v1, _, 1...3): n += 1 + v1.p; case (var v2, .y(-1), let v3): n += 1 + v2.p + v3; case (_, .x, 1...3): n += 1; default: n -= 1 }; return n }
func f75(_ a: inout (Z, T), _ q: Bool) -> Int { if case (_, _) = a { return 1 } else { return 0 } }
func f76(_ a: (C, String?), _ q: Bool) -> Int { var a = a; if q { change(&a) }; guard case (is D, _) = a else { return 0 }; return 1 }
func f77<X>(_ a0: G<X>, _ a1: X?, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case (.zero, nil): return 1; case _: break }; return n }
func f78(_ a: (T, G<Int?>), _ q: Bool) -> Int { return switch a { case (.leaf(""), _): 1; case (.none, _): 1; default: 0 } }
func f79(_ a: inout (G<Int?>, S, E), _ q: Bool) -> Int { if case (var v1, var v2, let v3) = a { return 1 + some(v1) + some(v3) } else { return 0 } }
func f80<X>(_ a: ((X?, X), G<String>), _ q: Bool) -> Int { return switch a { case ((_, let v1), .zero): 1 + some(v1); default: 0 } }
func f81<X>(_ a0: String?, _ a1: X?, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case ("x", nil) where q: return 1; case (.none, _): n += 1; case ("a"?, nil): n += 1; default: n -= 1 }; return n }
func f82(_ a: (String, Int, G<Int?>), _ q: Bool) -> Int { var n = 0; switch a { case ("a", ..<9, .zero): return 1; case (_, ..<9, _) where q: n += 1; case (_, _, .one(.none)): return 1; case (_, let v4, _) where ok(v4): n += 1 + v4; case ("", 0, .zero): n += 1; case _: break }; return n }
func f83(_ a: (F, S), _ q: Bool) -> Int { var n = 0; switch a { case (let v1, let v2): n += 1 + some(v1); case (.x, var v3) where q: n += 1 + v3.p; case (.y(0), let v5): n = 1 + v5.p; if q { break }; n += 1; default: n -= 1 }; return n }
func f84(_ a: (S, Z), _ q: Bool) -> Int { guard case (let v1, Z(a: 1)) = a else { return 0 }; return 1 + v1.p }
func f85(_ a0: (any P)?, _ a1: Int?, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case (.some(let v1), 7): return 1; case (.some(_), .some(_)) where q: n += 1; case (let v2, _): n += 1 + some(v2); case (.some(var v3), nil): n += 1 + some(v3); case (var v4?, let v5): n = 1; if q { break }; n += 1; case _: break }; return n }
func f86(_ a0: C, _ a1: F, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case (let v1 as D, .y(var v2)): n += 1 + v1.p + v2; default: n -= 1 }; return n }
func f87<X>(_ a0: Z, _ a1: G<X>?, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case (Z(a: 1), let v1): n += 1 + some(v1); case (let v2, .some(.one(var v3))) where q: n += 1 + some(v2) + some(v3); case (Z(a: 1), .none): n += 1; case (Z(a: 1), _?) where q: n = 1; if q { break }; n += 1; case (Z(a: 1), .some(.two(let v4, _))) where q: n += 1 + some(v4); default: return 0 }; return n }
func f88(_ a: (Bool, F), _ q: Bool) -> Int { var n = 0; switch a { case (false, .x): n += 1; case (true, .y(let v2)): n += 1 + v2; case (var v4, let v5): return 1 + (v4 ? 1 : 2) + some(v5); case (_, .x) where q: n = 1; if q { break }; n += 1; case (_, .z("")): return 1; default: return 0 }; return n }
func f89(_ a: (C, String), _ q: Bool) -> Int { var n = 0; switch a { case (let v1, "b") where q: n += 1 + v1.p; case (_, "b") where q: n = 1; if q { break }; n += 1; case (let v2 as D, ""): n = 1 + v2.p; if q { break }; n += 1; case (let v3, "a"): n += 1; case (is D, let v6): return 1; case _: break }; return n }
func f90<X>(_ a: (X?, Bool?, G<X>), _ q: Bool) -> Int { if case (nil, let v1, .one(var v2)) = a, q { return 1 + (v1 == nil ? 1 : 2) + some(v2) } else { return 0 } }
func f91(_ a: (any P)?, _ q: Bool) -> Int { var n = 0; switch a { case nil: n = 1; if q { break }; n += 1; case .some(let v2): return 1; case nil: n = 1; if q { break }; n += 1; case .none: n = 1; if q { break }; n += 1; case _: break }; return n }
func f92(_ a: inout (String?, C?), _ q: Bool) -> Int { var n = 0; switch a { case (nil, let v1?): return 1; case (let v2, .none): n = 1; if q { break }; n += 1; case (let v3, .none) where q: return 1 + (v3 == nil ? 1 : 2); default: n -= 1 }; return n }
func f93<X>(_ a: (X?, T), _ q: Bool) -> Int { var n = 0; switch a { case (_, _) where q: n += 1; case (_, _): return 1; default: n -= 1 }; return n }
func f94(_ a: ((C?, Int), S), _ q: Bool) -> Int { var n = 0; switch a { case ((nil, ..<9), _): n += 1; case ((.some(let v1), var v2), var v3) where ok(v2): return 1 + v1.p + v3.p; case ((nil, 1...3), let v4) where q: n = 1 + v4.p; if q { break }; n += 1; case (_, var v5): n += 1 + v5.p; case ((.none, let v7), let v8): n += 1 + v7 + v8.p; default: n -= 1 }; return n }
func f95(_ a: (E?, Bool?), _ q: Bool) -> Int { return switch a { case (.c("", -1)?, _) where q: 1; case (_, _): 1; case (.c?, true?) where q: 1; default: 0 } }
func f96<X>(_ a0: X?, _ a1: Bool?, _ a2: E, _ q: Bool) -> Int { return switch (a0, a1, a2) { case (let v1?, nil, .e(let v2)): 1 + some(v1) + v2.p; case (.some(let v3), false?, .a) where q: 1 + some(v3); default: 0 } }
func f97(_ a: [((any P)?, any P)], _ q: Bool) -> Int { var n = 0; for case (var v1, let v2) in a where q { n += 1 + some(v1) + v2.p }; return n }
func f98<X>(_ a0: X, _ a1: G<X>?, _ q: Bool) -> Int { if case (let v2, _) = (a0, a1) { return 1 + some(v2) } else { return 0 } }
func f99(_ a0: E, _ a1: Bool, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case (.c("a", let v2), false) where ok(v2): return 1 + v2; case (var v3, _): return 1 + some(v3); case (.d(nil), _): return 1; default: return 0 }; return n }
func f100<X>(_ a: (G<X>, (any P)?, X), _ q: Bool) -> Int { var n = 0; switch a { case (.one(let v1), let v2, let v3): return 1 + some(v1) + some(v2) + some(v3); case (.zero, let v4?, _): n += 1 + some(v4); case (var v5, var v6?, let v7): n += 1 + some(v6) + some(v7); case (let v8, let v9?, _): n = 1; if q { break }; n += 1; case _: break }; return n }
func f101(_ a: String, _ q: Bool) -> Int { var n = 0; switch a { case "a", "": n += 1; case _: break }; return n }
func f102(_ a: inout (C, G<Int?>), _ q: Bool) -> Int { var n = 0; switch a { case (let v1 as D, var v2): n += 1 + v1.p + some(v2); case _: break }; return n }
func f103<X>(_ a: inout ((X, G<Int?>), X), _ q: Bool) -> Int { var n = 0; switch a { case (_, _) where q: n = 1; if q { break }; n += 1; default: return 0 }; return n }
func f104(_ a: (String, T), _ q: Bool) -> Int { var n = 0; switch a { case ("a", let v1): return 1 + some(v1); case ("b", _): return 1; default: return 0 }; return n }
func f105(_ a0: E, _ a1: C, _ a2: C?, _ q: Bool) -> Int { if case (.c, var v1, .none) = (a0, a1, a2) { return 1 + v1.p } else { return 0 } }
func f106(_ a: (T, E?), _ q: Bool) -> Int { var n = 0; switch a { case (.none, .c?) where q: return 1; default: return 0 }; return n }
func f107(_ a0: Int?, _ a1: E, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case (.none, .b(0)): n += 1; case (nil, .a) where q: n = 1; if q { break }; n += 1; case (var v1, .c("b", 0)): n += 1 + (v1 == nil ? 1 : 2); case (7, .e(is D)) where q: return 1; case _: break }; return n }
func f108(_ a: (E?, E?), _ q: Bool) -> Int { return switch a { case (var v1, _): 1 + some(v1); default: 0 } }
func f109(_ a: [(Bool, C?)], _ q: Bool) -> Int { var n = 0; for case (false, var v1) in a { n += 1 + some(v1) }; return n }
func f110<X>(_ a0: G<X>?, _ a1: Bool, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case (var v1, true): return 1 + some(v1); case (.two(let v2, _)?, _): n += 1 + some(v2); case (.some(.two(var v5, _)), _): n = 1 + some(v5); if q { break }; n += 1; case (_, false) where q: n = 1; if q { break }; n += 1; case (_?, false): return 1; default: return 0 }; return n }
func f111<X>(_ a0: X?, _ a1: (any P)?, _ q: Bool) -> Int { var n = 0; switch (a0, a1) { case (_, _?): return 1; case (.some(_), _) where q: n = 1; if q { break }; n += 1; case (let v1?, _): return 1; case (_, let v2?): return 1 + some(v2); case _: break }; return n }
func f112(_ a: inout (F, G<Int?>, G<Int?>), _ q: Bool) -> Int { guard case (_, .one(_), _) = a, q else { return 0 }; return 1 }
func f113<X>(_ a: (X?, X?), _ q: Bool) -> Int { guard case (let v1, let v2) = a else { return 0 }; return 1 + some(v2) }
func f114(_ a: [(C, T, Int)], _ q: Bool) -> Int { var n = 0; for case (is D, .none, -1) in a { n += 1 }; return n }
func f115<X>(_ a: (G<X>?, G<X>), _ q: Bool) -> Int { return switch a { case (_, .one(let v3)): 1 + some(v3); case (.some(_), .one(let v5)): 1; default: 0 } }
func f116(_ a: C, _ q: Bool) -> Int { var a = a; if q { change(&a) }; guard case is D = a else { return 0 }; return 1 }
func f117(_ a: (Int, E?, any P), _ q: Bool) -> Int { if case (let v1, var v2, let v3 as S) = a { return 1 + some(v2) + v3.p } else { return 0 } }
func f118(_ a: inout Bool?, _ q: Bool) -> Int { if case true? = a { return 1 } else { return 0 } }
func f119(_ a0: Int?, _ a1: any P, _ a2: E, _ q: Bool) -> Int { var n = 0; switch (a0, a1, a2) { case (_, let v2 as S, .d(let v3?)): n += 1 + v2.p + v3.p; case (nil, let v4, let v5): return 1 + v4.p + some(v5); case _: break }; return n }
