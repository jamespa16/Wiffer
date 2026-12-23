// borrow and mutate accessors.
struct Buf: ~Copyable {
    var a: Int
    var p: UnsafeMutablePointer<Int>
    var item: Int { borrow { a } mutate { &a } }
}
struct Res: ~Copyable { var n: Int; deinit {} }
struct Hold: ~Copyable {
    var r: Res
    var res: Res { borrow { r } mutate { &r } }
}
struct Str { var s: String; var t: String { borrow { s } mutate { &s } } }
struct Gen<T: ~Copyable>: ~Copyable { var v: T; var w: T { borrow { v } mutate { &v } } }
func use(_ b: borrowing Buf) -> Int { b.item }
func change(_ b: inout Buf) { b.item += 1 }
func hold(_ h: borrowing Hold) -> Int { h.res.n }
func hold2(_ h: inout Hold) { h.res.n = 3 }
func str(_ s: Str) -> String { s.t }
func str2(_ s: inout Str) { s.t += "x" }
