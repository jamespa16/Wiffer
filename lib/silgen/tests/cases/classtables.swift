// Calls through the tables of classes below a generic class: as abstract as the entry above.
class Base<T> { var v: T; init(_ v: T) { self.v = v }; init(made f: () -> T) { v = f() }; var g: T { get { v } set { v = newValue } }; func put(_ x: T) -> T { v = x; return v }; subscript(i: Int) -> T { get { v } set { v = newValue } } }
class Mid: Base<Int> { override init(_ v: Int) { super.init(v + 1) }; override init(made f: () -> Int) { super.init(made: f) }; override var g: Int { get { super.g } set { super.g = newValue } }; override func put(_ x: Int) -> Int { super.put(x) }; override subscript(i: Int) -> Int { get { i } set { v = newValue } } }
class Low: Mid { override init(_ v: Int) { super.init(v) }; override var g: Int { get { 1 } set {} }; override func put(_ x: Int) -> Int { x } }
class Fn: Base<(Int) -> Int> { override init(_ v: @escaping (Int) -> Int) { super.init(v) }; override func put(_ x: @escaping (Int) -> Int) -> (Int) -> Int { x } }
class Pair<T> { func put(_ x: (T, Int)) -> (T, Int) { x }; func one(_ f: (T) -> Void) {} }
class Tm: Pair<Int> { override func put(_ x: (Int, Int)) -> (Int, Int) { x }; override func one(_ f: (Int) -> Void) { super.one(f) } }
func a(_ m: Mid, _ l: Low) -> Int { m.g = 1; l.g = 2; m[1] = 3; m.g += 1; return m.put(1) + l.put(2) + m.g + m[2] }
func b() -> Int { Mid(1).v + Low(2).v + Mid(made: { 4 }).v }
func c(_ f: Fn) -> Int { Fn { $0 + 1 }.put { $0 }(1) + f.v(2) }
func d(_ m: Tm) -> Int { let (e, f) = m.put((1, 2)); m.one { _ in }; return e + f }
