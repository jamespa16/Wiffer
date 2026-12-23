// What a local function captures only because one that it calls does.
final class Box { var n = 1 }
func late(_ x: Int) -> Int {
    func a() -> Int { b() + 1 }
    func b() -> Int { count + box.n }
    var count = x
    let box = Box()
    count += 1
    return a() + b()
}
func closure(_ x: Int) -> () -> Int {
    func b() -> Int { count += 1; return count }
    var count = x
    let f = { b() }
    return { f() + b() }
}
func row(_ x: Int) -> Int {
    func a() -> Int { b() }
    func b() -> Int { c() }
    func c() -> Int { d() * y }
    func d() -> Int { x + z }
    let y = 2, z = x
    return a()
}
func closureOfA(_ x: Int) -> () -> Int {
    func a() -> Int { b() + 1 }
    func b() -> Int { late.n + x }
    let late = Box()
    let f = { a() }
    return f
}
