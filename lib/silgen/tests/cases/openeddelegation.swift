// self.init with what is in a protocol value.
protocol Ctx { var n: Int { get } }
protocol Setlike { associatedtype Element; init<C: Ctx>(_ c: C); mutating func insert(_ e: Element) }
extension Setlike {
  init(insert e: Element, _ c: any Ctx) { self.init(c); insert(e) }
}
struct IS: Setlike { var l: [Int]; init<C: Ctx>(_ c: C) { l = [c.n] }; mutating func insert(_ e: Int) { l.append(e) }
  init(two c: any Ctx) { self.init(c) } }
class K { var n: Int; init<C: Ctx>(_ c: C) { n = c.n }; convenience init(b c: any Ctx) { self.init(c) } }
