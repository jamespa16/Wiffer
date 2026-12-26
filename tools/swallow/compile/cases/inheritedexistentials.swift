// ../../silroute/answers/inheritedtypes.swift with existentials. swiftc stops at an assertion here, so
// inheritedexistentials.expected has the answers (those of swiftc for macOS, which isn't Embedded Swift).
// What else looks at an inherited conformance: associated types and their conformances, protocols
// that refine it, requirements with `Self`, constraints, conditional conformances, existentials.
protocol Named { static var code: Int { get } }
extension UInt8: Named { static var code: Int { 8 } }
extension UInt16: Named { static var code: Int { 16 } }
extension Array: Named where Element: Named { static var code: Int { Element.code * 10 + 1 } }
protocol Holder: AnyObject {
  associatedtype Item: Named
  associatedtype Items: Sequence where Items.Element == Item
  init(item: Item)
  var item: Item { get }
  var items: Items { get }
  func me() -> Self
}
protocol Counted: Holder { var count: Int { get } }
extension Holder {
  var code: Int { Item.code }
  func total() -> Int { var n = 0; for x in items { n += type(of: x).code }; return n }
}
extension Holder where Item == UInt8 { var bytes: Int { Int(item) * 1000 } }
class Base<A, T: Named>: Counted {
  let item: T, a: A?
  required init(item: T) { self.item = item; a = nil }
  var items: [T] { [item, item, item] }
  func me() -> Self { self }
  var count: Int { MemoryLayout<A>.size * 100 + MemoryLayout<T>.size }
}
class Bytes: Base<UInt32, UInt8> {}
class Lists<T: Named>: Base<T, [T]> {}
final class Words: Lists<UInt16> {}
extension Array: Holds where Element: Counted { var inside: Int { reduce(0) { $0 * 1000 + $1.count + Element.Item.code } } }
protocol Holds { var inside: Int { get } }
@inline(never) func ask<H: Counted>(_ h: H) -> (Int, Int, Int) { (h.code, h.total(), h.me().count) }
@inline(never) func made<H: Holder>(_ t: H.Type, _ i: H.Item) -> H { t.init(item: i) }
@inline(never) func inside<X: Holds>(_ x: X) -> Int { x.inside }
@inline(never) func bytes<H: Holder>(_ h: H) -> Int where H.Item == UInt8 { h.bytes + Int(h.item) }
@inline(never) func same<G: Holder, H: Holder>(_ g: G, _ h: H) -> Int where G.Item == H.Item { G.Item.code + H.Item.code }
@inline(never) func any(_ x: any Counted) -> Int { x.count }
func show<H: Counted>(_ name: String, _ h: H) { let r = ask(h); print("\(name): \(r.0) \(r.1) \(r.2) \(any(h))") }
show("Bytes", Bytes(item: 1)); show("Lists", Lists<UInt8>(item: [1])); show("Words", Words(item: [1, 2])); show("Base", Base<UInt8, UInt16>(item: 1))
print("\(made(Bytes.self, 7).item) \(made(Words.self, [5, 6]).item[1]) \(inside([Bytes(item: 1), Bytes(item: 2)])) \(inside([Words(item: [])]))")
print("\(bytes(Bytes(item: 3))) \(same(Bytes(item: 3), Base<Int, UInt8>(item: 4))) \(same(Words(item: []), Lists<UInt16>(item: [])))")
let item: Bytes.Item = 200, list: Words.Item = [1, 2, 3], all: Lists<UInt8>.Items = [[1]]
print("\(MemoryLayout.size(ofValue: item)) \(list.count) \(all[0][0]) \(any([Bytes(item: 1)][0]))")
