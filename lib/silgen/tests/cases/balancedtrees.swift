// A balanced tree as an indirect enum.
struct Tree<K: Comparable, V> { indirect enum N { case leaf, node(N, K, V, N, Int) }; var root = N.leaf
 static func h(_ n: N) -> Int { if case .node(_, _, _, _, let h) = n { h } else { 0 } }
 static func mk(_ l: N, _ k: K, _ v: V, _ r: N) -> N { .node(l, k, v, r, max(h(l), h(r)) + 1) }
 static func bal(_ l: N, _ k: K, _ v: V, _ r: N) -> N { if h(l) > h(r) + 1, case let .node(ll, lk, lv, lr, _) = l { if h(ll) >= h(lr) { return mk(ll, lk, lv, mk(lr, k, v, r)) }; if case let .node(a, ak, av, b, _) = lr { return mk(mk(ll, lk, lv, a), ak, av, mk(b, k, v, r)) } }; if h(r) > h(l) + 1, case let .node(rl, rk, rv, rr, _) = r { if h(rr) >= h(rl) { return mk(mk(l, k, v, rl), rk, rv, rr) }; if case let .node(a, ak, av, b, _) = rl { return mk(mk(l, k, v, a), ak, av, mk(b, rk, rv, rr)) } }; return mk(l, k, v, r) }
 static func ins(_ n: N, _ k: K, _ v: V) -> N { switch n { case .leaf: mk(.leaf, k, v, .leaf); case .node(let l, let nk, _, let r, _) where k == nk: mk(l, k, v, r); case let .node(l, nk, nv, r, _): k < nk ? bal(ins(l, k, v), nk, nv, r) : bal(l, nk, nv, ins(r, k, v)) } }
 subscript(k: K) -> V? { get { var n = root; while case let .node(l, nk, v, r, _) = n { if k == nk { return v }; n = k < nk ? l : r }; return nil } set { if let newValue { root = Self.ins(root, k, newValue) } } } }
func a() -> Int { var t = Tree<String, Int>(); for (i, c) in "hello".enumerated() { t[String(c)] = i }; t["q"]? += 1; t["h"]? += 5; return (t["l"] ?? 0) + (t["h"] ?? 0) + Tree<String, Int>.h(t.root) }
