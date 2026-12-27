// Local functions, closures and variables that need `Self` of a class only through others.
class Printer {
  class var order: Int { 10 }
  func through(_ n: Int) -> [Int] {
    var all: [Int] = []
    func add(_ s: Int) { all.append(s + Self.order) }
    func flag(_ x: Bool, _ s: Int) { if x { add(s) } }
    flag(n > 1, 1)
    return all
  }
  func before(_ n: Int) -> Int {
    func outer(_ s: Int) -> Int { return inner(s) + 1 }
    func inner(_ s: Int) -> Int { return s + Self.order }
    return outer(n)
  }
  func mutual(_ n: Int) -> Int {
    func even(_ k: Int) -> Int { return k > 0 ? odd(k - 1) : last(k) }
    func odd(_ k: Int) -> Int { return k > 0 ? even(k - 1) : last(k + 1) }
    func last(_ k: Int) -> Int { return k + Self.order }
    let each = { (k: Int) -> Int in even(k) }
    return each(n)
  }
  func variable(_ n: Int) -> Int {
    var ordered: Int { return n + Self.order }
    func twice() -> Int { return ordered * 2 }
    let c = { () -> Int in ordered + 1 }
    return twice() + c()
  }
  func without(_ n: Int) -> Int {
    func even(_ k: Int) -> Int { return k > 0 ? odd(k - 1) : 0 }
    func odd(_ k: Int) -> Int { return k > 0 ? even(k - 1) : 1 }
    return even(n)
  }
  class func onType(_ n: Int) -> Int {
    func add(_ s: Int) -> Int { return s + Self.order }
    func call(_ s: Int) -> Int { return add(s) }
    return call(n)
  }
}
final class Loud: Printer { override class var order: Int { 100 } }
