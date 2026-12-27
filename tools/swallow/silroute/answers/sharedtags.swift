// Payloads that share their bits with the enum's tag, and are copied by code of their own type.
protocol Data { var at: Range<Int> { get }; var new: Node { get } }
final class Raw { let n: Int; init(_ n: Int) { self.n = n } }
struct Node { var raw: Raw, k: Int; var end: Int { raw.n + k } }
struct Child<T>: Data { var node: Node, extra: T; var at: Range<Int> { node.k ..< node.end }; var new: Node { Node(raw: node.raw, k: node.k + 1) } }
struct Edit { var range: Range<Int>, text: String }
enum Change {
  case replace(old: Node, new: Node)
  case leading(Node, [Int])
  case trailing(Node, [Int])
  case child(any Data)
  case text(Range<Int>, String, Node)
  @inline(never) var edit: Edit? {
    switch self {
    case .replace(let a, let b): return a.k == b.k ? nil : Edit(range: a.k ..< a.end, text: "r\(b.end)")
    case .leading(let a, let t): return Edit(range: a.k ..< a.k + t.count, text: "l")
    case .trailing(let a, let t): return Edit(range: a.k ..< a.k + t.count, text: "t")
    case .child(let d): return Edit(range: d.at, text: "c\(d.new.end)")
    case .text(let r, let s, let n): return Edit(range: r, text: s + "\(n.k)")
    }
  }
}
@inline(never) func all(_ n: Int) -> [Change] {
  let a = Node(raw: Raw(n), k: 1), b = Node(raw: Raw(n + 1), k: 2)
  return [.replace(old: a, new: b), .replace(old: a, new: a), .leading(a, [1, 2]), .trailing(b, [n]), .child(Child(node: a, extra: 7 as Int8)),
    .child(Child(node: b, extra: [n, n, n])), .child(Child(node: b, extra: (n, "a string that is long enough", n))), .text(3 ..< n, "some text", b)]
}
var kept: [Change] = []
for n in 5 ..< 8 { var x = all(n); let y = x; x.append(contentsOf: y); kept += x[n...]; x.removeAll() }
for c in kept { if let e = c.edit { print("\(e.range.lowerBound) \(e.range.upperBound) \(e.text)") } else { print("none") } }
