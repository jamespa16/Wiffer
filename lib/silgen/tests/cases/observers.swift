struct P { var a = 1 { willSet { use(newValue) } didSet { use(oldValue) } }
  var b: [Int] = [] { didSet { use(b.count) } }
  var c = 2 { willSet { use(1) } } }
class Q { var a: [Int] = [] { willSet { use(newValue.count) } didSet { use(oldValue.count) } }
  lazy var z: [Int] = [a.count]
  var k: Int { get { 1 } set { use(newValue) } } }
class R: Q { override var a: [Int] { didSet { use(3) } }; override var k: Int { get { super.k + 1 } set { super.k = newValue } } }
struct Z { lazy var s = "a" }
func use(_ x: Int) {}
func f(_ p: inout P, _ q: Q, _ z: inout Z) -> String { p.a = 3; p.b.append(1); p.c += 1; q.a = [2]; q.z.append(3); return z.s }
struct W<T> { var v: T; func m<U>(_ f: (T) -> U) -> U { f(v) } }
func g(_ w: W<Int>) -> Int { w.m { $0 + 1 } }
func h(_ o: Int?, _ a: [Int]) -> Int { let x = o.map { $0 * 2 } ?? 0; let b = a.map { $0 + x }; return b.reduce(0, +) }
func pick(_ f: @escaping (Int) -> Int) -> W<(Int) -> Int> { W(v: f) }
func call(_ w: W<(Int) -> Int>) -> Int { w.v(2) }
