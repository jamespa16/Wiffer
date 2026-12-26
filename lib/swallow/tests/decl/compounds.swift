final class A {
    func v(of x: Int) -> [Int] { [x] }
    func w(_ x: Int) -> [Int] { [x] }
    func a(_ l: [Int]) -> [Int] { l.flatMap(v(of:)) }
    func b(_ l: [Int]) -> [Int] { l.flatMap(self.v(of:)) }
    func c(_ l: [Int]) -> [Int] { l.flatMap(w) }
    func d(_ l: [Int]) -> [Int] { l.flatMap(w(_:)) }
    func e(_ l: [Int]) -> [Int] { v(of:)(1) }
}
struct B {
    func v(of x: Int) -> [Int] { [x] }
    func a(_ l: [Int]) -> [Int] { l.flatMap(v(of:)) }
    static func s(of x: Int) -> [Int] { [x] }
    static func b(_ l: [Int]) -> [Int] { l.flatMap(s(of:)) }
}
func g(of x: Int) -> [Int] { [x] }
func h(_ l: [Int]) -> [Int] { l.flatMap(g(of:)) }
