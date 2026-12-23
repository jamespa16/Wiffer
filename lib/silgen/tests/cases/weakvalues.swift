// Weak and unowned properties of a memberwise initialiser.
final class C { var n = 1 }
struct W { weak var c: C?; unowned let u: C }
func h(_ c: C) -> W { W(c: c, u: c) }
func i(_ w: W) -> Int { (w.c?.n ?? 0) + w.u.n }
