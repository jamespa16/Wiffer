// Operators, computed properties of nested values, a lazy value, arrays of arrays.
struct Pt { var x: Double, y: Double; static let zero = Pt(x: 0, y: 0); static prefix func - (p: Pt) -> Pt { Pt(x: -p.x, y: -p.y) }; static func += (a: inout Pt, b: Pt) { a.x += b.x; a.y += b.y }; var len: Double { (x * x + y * y).squareRoot() }; func with(x: Double? = nil, y: Double? = nil) -> Pt { Pt(x: x ?? self.x, y: y ?? self.y) } }
infix operator <->: AdditionPrecedence
func <-> (a: Pt, b: Pt) -> Double { (a.with(x: a.x - b.x, y: a.y - b.y)).len }
struct Rect { var o = Pt.zero, s: (w: Double, h: Double); var area: Double { get { s.w * s.h } set { s.w = newValue / s.h } }; var mid: Pt { get { Pt(x: o.x + s.w / 2, y: o.y) } set { o.x = newValue.x - s.w / 2 } } }
func a(_ r: inout Rect) -> Double { r.area *= 2; r.mid.x += 1; r.mid += Pt(x: 1, y: 2); r.o = -r.o; (r.s.w, r.s.h) = (r.s.h, r.s.w); return r.mid <-> .zero }
struct Lazy<T> { private var v: T?; let f: () -> T; init(_ f: @escaping () -> T) { self.f = f }; mutating func get() -> T { if let v { return v }; let n = f(); v = n; return n } }
func b() -> Int { var l = Lazy { [1, 2, 3].count }; return l.get() + l.get() }
func c(_ a: [[Int]]) -> [Int] { var a = a; a[0][1] = 5; a[1].append(contentsOf: a[0]); a.sort { $0.count < $1.count }; a[0].withUnsafeMutableBufferPointer { b in for i in b.indices { b[i] &+= 1 } }; return a.flatMap { $0 } + Array(zip(a[0], a[1])).map(+) }
