struct Lk<T: ~Copyable>: ~Copyable { let p: UnsafeMutablePointer<Int>; var v: T; var c = ""; var t = (1, "") }
struct Tk: ~Copyable { var x = 0; var s = "" }
func a<T: ~Copyable>(_ p: UnsafeMutablePointer<Lk<T>>) -> T { let l = p.move(); let q = l.p; q.deallocate(); return l.v }
func b<T: ~Copyable>(_ p: UnsafeMutablePointer<Lk<T>>) -> T { let l = p.move(); var h = l.p; h += 1; h = l.p; return l.v }
func c<T: ~Copyable>(_ p: UnsafeMutablePointer<Lk<T>>, _ h: inout UnsafeMutablePointer<Int>, _ s: inout String) -> T { let l = p.move(); h = l.p; s = l.c; s = l.t.1; (_, s) = l.t; return l.v }
func d<T: ~Copyable>(_ p: UnsafeMutablePointer<Lk<T>>) -> T { var l = p.move(); let q = l.p; q.pointee += l.t.0; l.c = l.t.1; return l.v }
struct H: ~Copyable { var h: UnsafeMutablePointer<Int>; var s = ""; mutating func g<T: ~Copyable>(_ p: UnsafeMutablePointer<Lk<T>>) { let l = p.move(); h = l.p; s = l.c }; func e<T: ~Copyable>(_ l: borrowing Lk<T>) -> Int { let k = l.p; var s = l.c; s = l.t.1; return k.pointee + s.utf8.count } }
func f<T: ~Copyable>(_ l: consuming Lk<T>, _ s: inout String) -> Int { s = l.c; let k = l.t; return k.0 + l.p.pointee }
func g<T: ~Copyable>(_ l: borrowing Lk<T>, _ s: inout [String]) -> Int { s[0] = l.c; s = [l.c, l.t.1]; return [l.t.0].count }
