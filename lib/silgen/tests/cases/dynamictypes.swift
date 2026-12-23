// The type of a value that is in a place.
protocol P { static var n: Int { get } }
class C { class var n: Int { 1 }; var p: any P; init(_ p: any P) { self.p = p } }
struct S: P { static var n: Int { 2 }; var c: C, q: any P; mutating func f() -> Int { type(of: self).n + type(of: c).n + type(of: q).n } }
struct G<T: P> { var t: T, o: S; func f() -> Int { type(of: t).n + type(of: o).n }; mutating func g() -> Int { type(of: t).n + type(of: o.c).n + type(of: o).n } }
func a(_ x: inout any P, _ c: inout C) -> Int { type(of: x).n + type(of: c).n + type(of: c.p).n }
func b<T: P>(_ x: inout T, _ y: T) -> Int { type(of: x).n + type(of: y).n }
func c(_ x: any P, _ c: C) -> Int { type(of: x).n + type(of: c).n + type(of: c.p).n }
func mk() -> any P { fatalError() }
func d() -> Int { var x = mk(); x = mk(); let y = mk(); return type(of: x).n + type(of: y).n + type(of: mk()).n }
func e(_ a: [any P]) -> Int { type(of: a[0]).n + type(of: (a[0])).n + type(of: a.first!).n }
nonisolated(unsafe) var gl: any P = mk()
func f() -> Int { type(of: gl).n }
func g<T: C>(_ x: inout T, _ y: inout (any P, Int)) -> Int { type(of: x).n + type(of: y.0).n + type(of: y.1).bitWidth }
