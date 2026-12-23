struct P { var a: Int?; var q: Q? }
struct Q { var b: Int? = 1; mutating func go() {} }
func f(_ i: inout Int) {}
func t1(_ p: inout P) { p.a! += 1 }
func t2(_ p: inout P) { p.q!.b! += 1 }
func t3(_ p: inout P) { p.a! = 1 }
func t4(_ p: inout P) { p.q!.go() }
func t5(_ p: inout P) { f(&p.a!) }
func t6(_ p: inout P) { let x = p.q!.b!; f(&p.q!.b!); _ = x }
func t7(_ p: P) -> Int { p.q!.b! + p.a! }
func t8(_ p: inout P) { p.q!.b! = p.a!; p.q!.b = 1; let z = p.q!.b; _ = z }
func t9(_ a: inout [Int?]) { a[0]! += 1; a[1]! = a[2]! }
struct R { var m: S? }
struct U { var l: [Int] = [], m: Int?; var g: Int { 1 }; func h(_ i: Int) -> Int { i } }
struct S { var r: U?; var t = (1, 2); subscript(i: Int) -> Int? { get { i } set {} }; subscript(k k: Int) -> Int { k } }
class T { var r: U?; var s: [S?] = []; var o: T? }
func t10(_ r: inout R) { let x = r.m!.r!.l[2]; r.m!.r!.l[3] = x; (r.m!.r, _) = (nil, 1); let y = r.m![4]!; r.m![5]! = y; print1(r.m!.t.1) }
func t11(_ t: T) -> Int { t.r!.l.append(1); t.o!.o!.r!.l[1] = t.s[0]!.r!.l[2]; t.o! = t; t.o!.s[1]!.r = t.o!.s[2]!.r; return t.r!.g + t.o!.r!.h(2) + t.o!.s[1]![k: 3] }
func t12(_ t: T) { let k = t.o!.r!.l; for x in t.r!.l { print1(x) }; if let q = t.o!.s[2] { print1(q.t.0) }; switch t.s[0]!.r!.m { case nil: print1(k.count); default: break }; t.o!.s[t.r!.l[0]]!.t.0 += 1 }
func print1(_ x: Int) {}
