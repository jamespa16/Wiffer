class A { var v = 1; var s = ""; init() {} }
final class B: A { override var v: Int { didSet { } }; override var s: String { didSet { v = 1 } } }
class C: A { override var v: Int { didSet { } }; override var s: String { didSet { _ = oldValue } } }
final class D: C { override var v: Int { willSet { } }; override var s: String { didSet { } } }
final class E: A { override final var v: Int { didSet { v = 2 } }; var w: Int { didSet { } }; override init() { w = 1; super.init(); v += 1; w += 1 } }
extension C { func g() { v += 1; s += "x" } }
func f(_ a: A, _ b: B, _ c: C, _ d: D, _ e: E) { a.v += 1; b.v += 1; b.s += "x"; c.v += 1; c.s += "y"; d.v += 1; d.s += "z"; e.v += 1; e.w += 1; b.v = 2; d.s = ""; g(&b.v); g(&d.s) }
func g<T>(_ x: inout T) {}
struct S { var v: Int { didSet { } }; var w = "" { didSet { v = 1 } }; mutating func h() { v += 1; w += "a"; g(&v) } }
