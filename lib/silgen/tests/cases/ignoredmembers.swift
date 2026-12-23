// Members and elements that are read and ignored.
class C { var s = "", n = 1 }
struct G<T> { var v: T }
func a5<T>(_ a: (G<T>, C)) { _ = a.1.s }
func a6(_ a: (Int, C)) { _ = a.1.s }
func a7(_ a: C) { _ = a.s }
func a8(_ a: C) { _ = [a][0].s }
func a9(_ a: (Int, C)) { _ = (a.1).s; _ = (1, a).1.1.n }
