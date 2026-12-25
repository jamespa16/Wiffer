// `consuming` and `borrowing` parameters of copyable types: values that aren't copied implicitly.
final class C { var n = 0 }
struct S { var c: C; var i: Int; func b() -> Int { i }; consuming func eat() -> C { c }; mutating func m() { i += 1 }; borrowing func look() -> Int { i } }
func use(_ s: borrowing S) -> Int { s.i }
func take(_ s: consuming S) -> C { s.c }
func give(_ s: consuming S) -> S { s }
func giveInt(_ i: consuming Int) -> Int { i }
func change(_ s: consuming S) -> S { s.i = 3; s.m(); return s }
func again(_ s: consuming S) -> S { let t = copy s; s = t; return s }
func lookC(_ c: borrowing C) -> Int { c.n }
func both(_ s: borrowing S) -> S { copy s }
func gen<T>(_ t: consuming T) -> T { t }
func genb<T>(_ t: borrowing T) -> T { copy t }
