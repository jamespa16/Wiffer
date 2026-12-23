// Variables of functions with observers, and lazy ones.
func say(_ x: Int) {}
func a() -> Int {
    var x = 1 { didSet { say(oldValue) } }
    x = 5
    x += 1
    return x
}
func b() -> Int {
    var x: Int = 2 { willSet { say(newValue) } didSet { say(x) } }
    x = 3
    return x
}
func c() -> Int {
    lazy var y = 4 + 1
    return y + y
}
func d(_ n: Int) -> String {
    lazy var s: String = { "a" }()
    if n > 1 { return s }
    s = "z"
    return s
}
func e() -> () -> Int {
    var x = 1 { didSet { say(x) } }
    return { x += 1; return x }
}
func g(_ n: Int) -> Int {
    let k = n
    var sum = 0
    var x: Int = k { didSet { sum += x + n } }
    x = 5
    return x + sum
}
func h(_ n: Int) -> Int {
    let k = n
    lazy var y: Int = k + 1
    func twice() -> Int { y * 2 }
    return twice() + y
}
struct S { var v = 1; var w = 2 }
func fields() -> Int {
    var s = S() { didSet { say(s.v) } }
    s.v = 3
    s.w += 1
    return s.v + s.w
}
func list() -> [Int] {
    var l: [Int] = [] { willSet { say(newValue.count) } }
    l.append(1)
    l[0] = 5
    return l
}
func u() { lazy var never: Int = 5 }
func o<T>(_ t: T) -> T { let k = t; lazy var g: T = k; return g }
func values(_ o: Int?) -> Int {
    let first = { 0 }
    var x: () -> Int = { 1 } { didSet { say(x()) } }
    x = { 2 }
    var y: Int = Optional(3) ?? 4 { didSet { say(y) } }
    y += o ?? 5
    return x() + y + first()
}
