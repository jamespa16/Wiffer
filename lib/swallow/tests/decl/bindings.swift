enum E { case pair(left: Int, right: Int), one(Int) }
func f1(_ e: E) -> Int { switch e { case .pair(left: let a, right: 5), .pair(var a, _): return a; default: return 0 } }  // ! 'var' pattern binding must match previous 'let' pattern binding
func f2(_ e: E) -> Int { switch e { case .pair(left: var a, right: 5), .one(let a): return a; default: return 0 } }  // ! 'let' pattern binding must match previous 'var' pattern binding
func f3(_ e: E) -> Int { switch e { case .one(let a): fallthrough; case .pair(var a, _): return a; default: return 0 } }
func f4(_ e: E) -> Int { switch e { case let .pair(a, b), .one(let a) where a > 0: return a; default: return 0 } }  // ! 'b' must be bound in every pattern
struct V { var v = 1 }
struct Out { var l: [V] = []; var i = V() }
func k1() { var o = Out(); o[keyPath: \.l[1].v] += 2 }
func k2() { _ = \Out.l[1].v; _ = \Out.l.v }  // ! value of type '[bindings.V]' has no member 'v'
struct W<T> { let k: KeyPath<T, Int>; init(_ k: KeyPath<T, Int>) { self.k = k } }
func k3() { _ = W(\Out.i.v); _ = W<Out>(\.i.v); _ = W<Out>(\.i.w) }  // ! no way to call this with arguments of type (_)
