// weak, unowned and unowned(unsafe): properties, memberwise initialisers, variables, captures.
final class Node { let n = 1; weak var up: Node? }
class Base { var n = 2 }
protocol C: AnyObject { var n: Int { get } }
final class Holder { unowned let owner: Node; unowned var base: Base; unowned(unsafe) var fast: Node; unowned var maybe: Node?
    init(_ o: Node, _ b: Base) { owner = o; base = b; fast = o; maybe = o } }
struct Link { var tag: Int; weak var to: Node?; var part: Base }
struct Un { var tag: Int; unowned var to: Node; unowned(unsafe) var raw: Base }
struct G<T: AnyObject> { var a: Int; weak var t: T?; unowned var u: T }
func a(_ h: Holder) -> Int { h.owner.n + h.base.n + h.fast.n + (h.maybe?.n ?? 0) }
func b(_ n: Node, _ b: Base) -> Int { let l = Link(tag: 1, to: n, part: b); let u = Un(tag: 1, to: n, raw: b); return (l.to?.n ?? 0) + u.to.n + u.raw.n }
func c(_ h: Holder, _ n: Node) { h.owner.up = n; h.maybe = nil; h.fast = n; h.base = Base() }
func d<T: AnyObject>(_ t: T) -> T { let g = G(a: 1, t: t, u: t); return g.t ?? g.u }
func e(_ n: Node) -> () -> Int { unowned let m = n; unowned var k = n; k = m; return { [unowned n] in m.n + n.n + k.n } }
