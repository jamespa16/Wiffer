// main
struct D { var n = "", k = 1 }
enum E { case a(D), b(String), c(Int), d(D, Int) }
indirect enum F { case a(D), b(F), c }
func pr(_ s: String) {}
func l() -> [E] { [] }
func t1() { for n in l() { if case .a(let d) = n { pr("\(d.n) \(d.k)") } } }
func t2(_ x: E) { if case .a(let d) = x { pr("\(d.n) \(d.k)") } }
func t3(_ x: E?) { if case .a(let d)? = x { pr("\(d.n) \(d.k)") }; if case .d(let d, let i) = x { pr("\(d.n) \(i)") }; if case .c(let d)? = x { pr("\(d)") } }
func t4() { guard case .a(let d) = l()[0] else { return }; pr(d.n) }
func t5(_ x: [F]) { for case .a(let d) in x { pr(d.n) }; while case .b(let f) = x[0] { if case .b(.a(let q)) = f { pr(q.n) } } }
for n in l() { if case .a(let d) = n { pr("\(d.n) \(d.k)") } }
let gg = l()
for n in gg { if case .a(let d) = n { pr("\(d.n) \(d.k)") }; if case .c(let d) = n { pr("\(d)") }; guard case .b(let q) = n else { continue }; pr(q) }
if case .a(let d) = gg[0] { pr("\(d.n) \(d.k)") }
var vv = gg[1]
if case .a(let d) = vv { pr("\(d.n) \(d.k)") }
switch vv { case .a(let d): pr("\(d.n) \(d.k)"); case .b(let s): pr(s); default: break }
do { for n in l() { if case .a(let d) = n { pr("\(d.n) \(d.k)") } } }
indirect enum G<T> { case a(T), b, c(Int, T), d(g: T) }
func u1(_ x: [F]) { for y in x { if case .a(let d) = y { pr(d.n) }; if case .b(let d) = y, case .a(let q) = d { pr(q.n) } }; guard case .b(let f) = x[0] else { return }; _ = f; if case .a(_) = x[0] { pr("") }; if case .b = x[0] { pr("") } }
func u2<T>(_ x: [G<T>]) { for y in x { if case .a(let d) = y { _ = d; pr("") }; if case .c(let d, let e) = y { _ = e; pr("\(d)") }; if case .d(g: let d) = y { _ = d } }; guard case .d(let f) = x[0] else { return }; _ = f }
func u3(_ x: [G<Int>], _ z: F?) { if case .a(let d) = x[0] { pr("\(d)") }; if case .c(let d, _) = x[0] { pr("\(d)") }; if case .a(let d)? = z { pr(d.n) }; if case .a(var d)? = z { d.n = ""; pr(d.n) } }
func ~= (_ a: D, _ b: D) -> Bool { a.k == b.k }
func ~= (_ a: Int, _ b: G<Int>) -> Bool { true }
let ff: [F] = []
for y in ff { if case .a(let d) = y { pr(d.n) }; if case .b(let d) = y, case .a(let q) = d { pr(q.n) } }
