final class C { var n = 0; weak var k: C? }
func a(_ c: C) -> () -> Int { unowned let u = c; func i() -> Int { u.n }; return { i() } }
func b(_ c: C) -> Int { unowned let u = c; func i() -> Int { u.n }; return i() }
func d(_ c: C) -> () -> Int { unowned let u = c; func i() -> Int { u.n }; func j() -> Int { i() }; return j }
func e(_ c: C) -> () -> Int { { [unowned c] in func i() -> Int { c.n }; return i() } }
func f(_ c: C) -> () -> Int { { [unowned c] in func i() -> Int { c.n }; return { i() }() } }
func g(_ c: C) -> () -> Int { { [unowned(unsafe) c] in func i() -> Int { c.n }; return i() } }
func h(_ c: C) -> () -> Int { { [weak c] in func i() -> Int { c?.n ?? 0 }; return i() } }
func j(_ c: C) -> () -> () -> Int { { [unowned c] in { c.n } } }
func k(_ c: C) -> () -> () -> Int { { [unowned c] in { [c] in c.n } } }
func l(_ c: C) -> Int { weak var w: C? = c; return w?.n ?? 1 }
func wa(_ c: C) -> Int { weak var w = c; return w?.n ?? 1 }
func wb(_ c: C?) -> Int { weak var w = c; return w?.n ?? 1 }
func wd(_ c: C) -> Int { weak var w = c; w = nil; w = c; return w?.n ?? 1 }
func we(_ c: C) -> Int { weak let w = c; return w?.n ?? 1 }
func wg(_ c: C) -> () -> Int { { [weak w = c.k] in w?.n ?? 1 } }
