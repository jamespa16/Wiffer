protocol Hs { static var pal: Self { get }; static func sf() -> Self; static var i: Int { get } }
struct A: Hs { static var pal: A { A() }; static func sf() -> A { A() }; static var i: Int { 1 } }
extension Hs where Self == A { static var con: A { A() }; static func cf() -> A { A() }; static var other: Int { 1 } }
extension Hs { static var ex: Self { fatalError() }; static var anyone: any Hs { A() }; static var con2: A { A() } }
func d1(_ h: any Hs) {}; func d2(_ h: (any Hs)?) {}; func d3<T: Hs>(_ h: T) {}
func a1() { d1(.pal) }  // ! no way to call this with arguments of type (_)
func a2() { d2(.pal) }  // ! no way to call this with arguments of type (_)
func a3() { d1(.sf()) }  // ! no way to call this with arguments of type (_)
func a4() { d1(.con) }
func a5() { d2(.con) }
func a6() { d3(.con) }
func a7() { d3(.cf()) }
func a8() { d1(.cf()) }
func a9() { d1(.ex) }  // ! no way to call this with arguments of type (_)
func b1() { d1(.anyone) }  // ! no way to call this with arguments of type (_)
func b2() { d1(.con2) }  // ! no way to call this with arguments of type (_)
func b3() { d2(.anyone) }  // ! no way to call this with arguments of type (_)
func b4() { d3(.con2) }  // ! no way to call this with arguments of type (_)
