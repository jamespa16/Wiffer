// Initialisers in extensions of other modules' types assign self.
extension Array where Element == Int { init(a: Int) { self = [a] }; init(b: Int) { self = []; append(b) }; init?(c: Int) { self = []; if c == 0 { return nil } }; init(d: Int) { self.init(repeating: d, count: 1) }; init?(e: Int) { var x = [1]; guard e > 0 else { return nil }; x.append(e); self = x } }
extension Int { init(q: Bool) { self = q ? 1 : 0 }; init?(r: Bool) { if r { return nil }; self = 1 } }
struct Loc { var a = 1; init(b: Int) { self = Loc(c: b) }; init(c: Int) { a = c }; init?(d: Int) { if d == 0 { return nil }; self = Loc(c: d) } }
extension Loc { init(e: Int) { self = Loc(c: e) } }
extension Optional where Wrapped == Int { init(z: Int) { self = z == 0 ? nil : z }; init?(y: Int) { self = .some(y); if y == 1 { return nil } } }
