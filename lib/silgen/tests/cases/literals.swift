func ph(_ f: String = #file, _ g: String = #fileID, _ h: StaticString = #filePath, _ l: Int = #line, _ n: String = #function) -> String { f + g }
func pp() -> String { ph() + #file + #fileID + #filePath + #function }
func pq(_ i: Int) { precondition(i > 1); preconditionFailure("x") }
enum K { static let none: UInt32 = 1; static func isN(_ t: UInt32) -> Bool { t == none }; static func isM(_ t: UInt32) -> Bool { t == K.none || t == Self.none || t == self.none }; static var c: Int { 3 }; static func d() -> Int { c + Self.c + dd() }; static func dd() -> Int { 1 } }
class KC { static let s = 1; static func a() -> Int { s }; class func b() -> Int { s + KC.s } }
struct Sy { var name: String; var n = 0; var cc = Cc() }
final class Cc { var s: [Sy] = []; var one = Sy(name: ""); var comp: Sy { get { one } set { one = newValue } } }
final class Cd { let c = Cc(); var cs: [Cc] = [] }
func r1(_ d: Cd, _ i: Int) -> Int { let L = d.cs[i]; let a = L.s[i].name; var b = d.c.s[i].name; b += L.comp.name; let c = L.comp.n; let e = d.cs[i].comp; let f = d.cs[i].s[i].cc.one.name; let g = L.s[i]; return a.utf8.count + b.utf8.count + c + e.n + f.utf8.count + g.n }
func r2(_ d: Cd) -> Int { var t = 0; for var f in d.c.s { f.n += 1; t += f.n }; for (i, x) in d.c.s.enumerated() { t += i * x.n }; return t }
func r3(_ a: [Int]) -> Int { var t = 0; a.withUnsafeBufferPointer { b in a.withUnsafeBufferPointer { c in t += b[0] + c[1] } }; a.withUnsafeBufferPointer { b in _ = b; return a.withUnsafeBufferPointer { c in t += b[0] + c[1] } }; return t }
