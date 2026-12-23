// Overrides below a generic class: initialisers, accessors, coroutines.
class Base<T> { var t: T; init(t: T) { self.t = t }; func get() -> T { t }; func put(_ x: T) {}; required init(r: T) { t = r } }
final class Der: Base<[Int]> { override func get() -> [Int] { t }; convenience init() { self.init(t: [1]) } }
class Mid: Base<[Int]> { override func get() -> [Int] { t }; override func put(_ x: [Int]) {}; override init(t: [Int]) { super.init(t: t) }; convenience init(z: Int) { self.init(t: [1]) }; convenience init(y: Int) { self.init(r: [1]) }; required init(r: [Int]) { super.init(t: r) }; class func mk() -> Self { self.init(r: [2]) } }
final class Low: Mid { override func get() -> [Int] { super.get() }; override func put(_ x: [Int]) { super.put(x) }; convenience init(z: Int, w: Int) { self.init(t: [1]) } }
func a(_ m: Mid, _ d: Der, _ l: Low) -> [Int] { m.put([1]); l.put([2]); d.put([3]); return m.get() + d.get() + l.get() + Mid.mk().get() + Der(t: [2]).get() + Low(r: [1]).get() }
class Bv<T> { var t: T; init(t: T) { self.t = t }; var c: T { get { t } set { t = newValue } }; subscript(i: Int) -> T { t }; final var fi: T { t } }
class Dv: Bv<[Int]> { override var t: [Int] { didSet { t = oldValue } }; override var c: [Int] { get { super.c } set { super.c = newValue } }; override subscript(i: Int) -> [Int] { super[i] } }
class Ev: Dv { override var c: [Int] { get { super.c } set { super.c = newValue } } }
func b(_ d: Dv, _ e: Ev) -> [Int] { d.t.append(1); d.c.append(2); e.c = d.c; e.t = d[0]; d.c[0] += 1; return e.c + e.t + e[1] + e.fi }
