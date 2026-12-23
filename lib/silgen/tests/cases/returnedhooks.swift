final class D { var hook: ((Int) -> Int)?; let h2: ((Int) -> Int)? = nil; var f: (Int) -> Int = { $0 }; var s = ""; var os: String?; var t: (Int, (Int) -> Int) = (1, { $0 }) }
func same<T>(_ x: T) -> T { x }
func auto<T>(_ x: @autoclosure () -> T) -> T { x() }
func a(_ d: D) { var d = d; _ = auto(d.hook); _ = auto(d.f); _ = auto(d.s); _ = auto(d.os); _ = auto(d.t); _ = auto(d.h2); d = D() }
func b(_ d: D) { var d = d; _ = same(d.hook); _ = same(d.f); _ = same(d.s); _ = same(d.os); _ = same(d.t); _ = same(d.h2); d = D() }
func c(_ d: D) { _ = auto(d.hook); _ = auto(d.f); _ = auto(d.t); _ = auto(d.t.1); _ = auto(d.h2); _ = same(d.t.1) }
func e(_ d: D) { var d = d; _ = [d.hook, d.h2]; _ = [d.f]; _ = [d.t]; _ = [1: d.hook]; _ = auto(d.t.1); d = D(); _ = auto(D().hook); _ = same(D().hook); _ = auto(D().f); _ = same(D().f); _ = auto(D().t); _ = same(D().t) }
