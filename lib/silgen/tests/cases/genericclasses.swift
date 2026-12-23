// A protocol with a tree of children; a subclass of a generic class.
protocol Node: AnyObject { associatedtype Child: Node; var kids: [Child] { get set }; init(); static var kind: Int { get } }
extension Node { func walk(_ f: (Child) -> Void) { for k in kids { f(k); k.kids.forEach { _ in } } }; static func make(_ n: Int) -> Self { let s = Self(); for _ in 0..<n { s.kids.append(Child()) }; return s } }
final class N: Node { var kids: [N] = []; init() {}; static let kind = 3 }
class Base<T> { var t: T; init(t: T) { self.t = t }; func get() -> T { t }; class func k() -> Int { 1 }; var c: Int { 1 } }
final class Der: Base<[Int]> { override func get() -> [Int] { super.get() + t }; override class func k() -> Int { super.k() + 1 }; override var c: Int { get { super.c } set { t.append(newValue) } }; convenience init() { self.init(t: [1]) } }
func a() -> Int { let n = N.make(2); var c = 0; n.walk { c += $0.kids.count }; return c + N.kind }
func b(_ d: Der) -> Int { d.c += 1; let x: Base<[Int]> = d; return x.get().count + type(of: x).k() + (x as! Der).c }
func c<T: Node>(_ t: T) -> Int where T.Child == N { T.kind + T.Child.kind + t.kids.count }
