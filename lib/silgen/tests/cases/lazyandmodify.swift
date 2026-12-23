// A lazy property left out of a memberwise initialiser, _modify, pointers.
struct P { var x: Int; static func == (a: P, b: P) -> Bool { a.x == b.x }; static let zero = P(x: 0); lazy var l = x + 1; @inline(__always) var d: Int { _read { yield x } _modify { yield &x } } }
extension P { init?(text: String) { guard let n = Int(text) else { return nil }; self.init(x: n) } }
func w(_ t: [String]) -> [P] { t.compactMap(P.init(text:)) }
func x(_ p: inout P) { p.d += 1; swap(&p.x, &p.d); withUnsafeMutablePointer(to: &p.x) { $0.pointee = 3 } }
