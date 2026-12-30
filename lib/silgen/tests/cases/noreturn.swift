// main
func die(_ s: String) -> Never { fatalError(s) }
func a(_ x: Int) -> Int { if x > 2 { die("x") }; return x }
func b(_ x: Int) -> Int { switch x { case 0: die("a"); default: break }; die("b") }
func c(_ x: Int?) -> Int { guard let y = x else { die("a") }; return y }
func d() -> Never { while true {} }
func e() { die("q"); a(1) }
func f(_ x: Int) -> Int { die("r") }
class K { init() {}; func g() -> Never { die("k") } }
var k = K()
a(1)
k.g()
