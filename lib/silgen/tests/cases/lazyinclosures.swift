// Variables with accessors in closures that don't escape: the accessors need their boxes.
func say(_ x: Int) {}
func a(_ l: Bool) -> Bool {
    lazy var y: Bool = false
    lazy var z: Bool = { true }()
    return l && !y || z
}
func b(_ l: Int?) -> Int {
    var x: Int = 1 { didSet { say(x) } }
    let r = l ?? x
    x = r
    return x
}
func with<T>(_ f: () -> T) -> T { f() }
func c() -> Int {
    var x: Int = 1 { didSet { say(x) } }
    lazy var y: Int = 2
    with { x += y }
    with { with { y = 5 } }
    return with { x } + with { y }
}
