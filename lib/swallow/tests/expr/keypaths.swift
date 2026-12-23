// Key paths, as expressions, as functions and applied.

// MARK: kp
struct AKP { var n = 1; var b: BKP; let c: Int = 2; subscript(i: Int) -> Int { i } }
struct BKP { var o: Int?; var p: CKP }
final class CKP { var q = 1; var r: CKP? }
func aKP(_ x: [AKP]) -> [Int] { x.map(\.n) }
func bKP(_ x: [AKP]) -> [Int?] { x.map(\.b.o) }
func cKP() -> KeyPath<AKP, Int> { \.n }
func dKP() -> WritableKeyPath<AKP, Int> { \AKP.b.p.q }
func eKP(_ x: AKP) -> Int { x[keyPath: \.n] }
func fKP(_ x: inout AKP) { x[keyPath: \.n] = 3; x[keyPath: \AKP.b.p.q] += 1 }
func hKP(_ x: [AKP]) -> [Int?] { x.map(\.b.p.r?.q) }
func iKP(_ x: [AKP]) -> [AKP] { x.map(\.self) }
func jKP(_ x: [AKP], _ k: Int) -> [Int] { x.map(\.[3]) }

// MARK: kp1
struct AKP1 { var n: BKP1? = nil; var t: (a: Int, Int) = (1, 2); func m() -> Int { 1 }; static var s = 2; var mg: Int { mutating get { 1 } } }
struct BKP1 { var o = 1 }
struct OKP1 { struct I { var x = 1 } }
func cKP1() -> KeyPath<AKP1, Int?> { \.n?.o }
func dKP1() -> KeyPath<AKP1, Int> { \.n!.o }
func eKP1() -> KeyPath<AKP1, Int> { \.t.a }
func e1KP1() -> KeyPath<AKP1, Int> { \.t.1 }
func fKP1() -> KeyPath<AKP1, AKP1> { \.self }
func gKP1(_ x: [AKP1]) -> [Int] { x.map(\.t.a) }
func hKP1() -> KeyPath<OKP1.I, Int> { \OKP1.I.x }
func iKP1(_ a: AKP1, _ k: AnyKeyPath, _ p: PartialKeyPath<AKP1>) { _ = a[keyPath: k]; _ = a[keyPath: p] }
func jKP1() { let k = \AKP1.n; let l = \AKP1.t.a; _ = [\AKP1.n?.o, \.t.a]; _ = (k, l) }
func kKP1() -> PartialKeyPath<AKP1> { \.n }
func lKP1<T>(_ t: T, _ k: KeyPath<T, Int>) -> Int { t[keyPath: k] }
func mKP1(_ a: AKP1) -> Int { lKP1(a, \.t.a) }

// MARK: kp2
struct NodeKP2 { var name = ""; var kids: [NodeKP2] = []; var up: Int? = nil; let id = 0; private(set) var seen = false; var isError: Bool { name == "" }
    func with<T>(_ p: WritableKeyPath<NodeKP2, T>, _ v: T) -> NodeKP2 { var n = self; n[keyPath: p] = v; return n }
    static let layout: [KeyPath<Self, Int?>] = [\Self.up, \.up]
    subscript(i: Int) -> NodeKP2 { get { kids[i] } set { kids[i] = newValue } }
    subscript(named n: String, default d: Int = 3) -> Int { d }
}
final class BoxKP2 { var v = 1; let w = NodeKP2(); var node = NodeKP2() }
protocol HasNameKP2 { var name: String { get } }
extension NodeKP2: HasNameKP2 {}
extension Sequence {
    func pick<T>(_ p: KeyPath<Element, T>) -> [T] { var o: [T] = []; for x in self { o.append(x[keyPath: p]) }; return o }
}
func aKP2(_ l: [NodeKP2]) -> [String] { l.map(\.name) }
func bKP2(_ l: [NodeKP2]) -> Bool { l.contains(where: \.isError) }
func cKP2(_ n: NodeKP2) -> NodeKP2 { n.with(\.name, "x").with(\.up, 3).with(\.kids, []) }
func dKP2(_ l: [NodeKP2]) -> Int { l.map(\.kids.count).reduce(0, +) }
func eKP2(_ l: [NodeKP2]) -> [Int] { l.compactMap(\.up) }
func fKP2(_ l: [Int?]) -> [Int] { l.compactMap(\.self) }
func gKP2(_ l: [NodeKP2]) { let p = l.pick(\.id); let q: [String] = l.pick(\.name); _ = (p, q) }
func hKP2(_ b: BoxKP2) { b[keyPath: \.v] = 3; b[keyPath: \.node.name] = "a"; let k = \BoxKP2.v; b[keyPath: k] += 1; _ = \BoxKP2.w }
func iKP2() -> [PartialKeyPath<NodeKP2>] { [\.name, \.up, \NodeKP2[0].name, \.[named: "x"], \.[1], \NodeKP2.[named: "q", default: 2]] }
func jKP2<T: HasNameKP2>(_ l: [T]) -> [String] { l.map(\.name) }
func kKP2(_ n: inout NodeKP2) { n[keyPath: \.name] = "s"; n[keyPath: \NodeKP2.kids[0].up] = nil; let r = n[keyPath: \.seen]; _ = r }
func lKP2(_ l: [NodeKP2]) -> [NodeKP2] { l.filter(\.seen).filter { $0.isError } }
func mKP2(_ l: [NodeKP2]) { let f: (NodeKP2) -> String = \.name; let g: (NodeKP2) -> Int? = \.id; _ = (f, g); _ = l.first.map(\.name) }
func nKP2(_ l: [NodeKP2]) -> [Int?] { l.map(\.kids.first?.up) }
func oKP2(_ d: [String: NodeKP2]) -> [String] { d.values.map(\.name) + d.map(\.key) + d.map(\.value.name) }
func pKP2(_ n: NodeKP2, _ c: Bool) { let k = c ? \NodeKP2.name : \NodeKP2[0].name; _ = n[keyPath: k]; let t = (1, 2)[keyPath: \.0]; _ = t }
func qKP2(_ l: [NodeKP2]) -> [(String, Int)] { zip(l.map(\.name), l.map(\.id)).map { ($0, $1) } }
