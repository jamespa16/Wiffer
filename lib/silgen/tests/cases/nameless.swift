// inherited initialisers with nameless parameters, self through capture lists
class A { init(_ : Int, b _: String) {}; init(x: Int) {} }
class B: A { var k = 3 }
func f() -> B { B(1, b: "a") }
class A3 { init(x: Int, _: String, _ y: Int) {}; init(_: A) throws {} }
class B3: A3 { var k = "" }
class W { var n = 0; func g() { let f = { [weak self] in guard let self else { return }; self.n = 1 }; f(); let h = { [unowned self] in self.n = 2 }; h(); let k = { [self] in let q = { [self] in n = 3 }; q() }; k() } }
