// Closures with one tuple, functions named with their labels, superclass requirements of existentials.
struct P { var k: [(job: Int, prefix: String)] = [] }
func b1(_ p: P) -> [(job: Int, prefix: String)] { p.k.map { ($0.job, $0.prefix) } }
func b2(_ p: [Int]) -> [(job: Int, prefix: String)] { p.map { ($0, "a") } }
func b3(_ p: [Int]) -> [(job: Int, prefix: String)] { p.map { return ($0, "a") } }
func b4(_ p: [Int]) -> [(job: Int, prefix: String)] { p.map { let x = $0; return (x, "a") } }
func b5(_ p: [Int]) -> [(job: Int, prefix: String)] { p.compactMap { $0 > 1 ? ($0, "a") : nil } }
func b6(_ p: [Int]) -> [(job: Int, prefix: String)] { p.compactMap { ($0, "a") } }
func b7(_ p: [Int]) -> (job: Int, prefix: String)? { p.first.map { ($0, "a") } }
func b8(_ p: [Int]) { let x: [(a: Int, b: Int)] = p.map { ($0, $0) }; _ = x }
func b9(_ p: [Int]) { var x: [(a: Int, b: Int)] = []; x = p.map { ($0, $0) }; x += p.map { ($0, $0) }; x.append(contentsOf: p.map { ($0, $0) }) }
func c1(_ p: [Int]) -> [(a: Int, b: Double)] { p.map { ($0, 1) } }
func c2(_ p: [(x: Int, y: Int)]) -> [(a: Int, b: Int)] { p.map { ($0.x, $0.y) } }
func c3(_ p: [(x: Int, y: Int)]) -> [(a: Int, b: Int)] { p.lazy.map { ($0.x, $0.y) }.map { $0 } }
func c4(_ p: [Int]) -> [(a: Int, b: Int)]? { p.map { ($0, $0) } }
func c5(_ t: (Int, Int)) -> [(a: Int, b: Int)] { [1].map { _ in t } }
func id<T>(_ f: () -> T) -> T { f() }
func c6() -> (a: Int, b: Int) { id { (1, 2) } }
func c7(_ x: Int) -> (a: Int, b: Int) { id { (x, x) } }
func c8(_ x: Int) -> (a: Int, b: Int)? { id { (x, x) } }
final class A {
    func v(of x: Int) -> [Int] { [x] }
    func w(_ x: Int) -> [Int] { [x] }
    func a(_ l: [Int]) -> [Int] { l.flatMap(v(of:)) }
    func b(_ l: [Int]) -> [Int] { l.flatMap(self.v(of:)) }
    func c(_ l: [Int]) -> [Int] { l.flatMap(w) }
    func d(_ l: [Int]) -> [Int] { l.flatMap(w(_:)) }
    func e(_ l: [Int]) -> [Int] { v(of:)(1) }
}
struct B {
    func v(of x: Int) -> [Int] { [x] }
    func a(_ l: [Int]) -> [Int] { l.flatMap(v(of:)) }
    static func s(of x: Int) -> [Int] { [x] }
    static func b(_ l: [Int]) -> [Int] { l.flatMap(s(of:)) }
}
func g(of x: Int) -> [Int] { [x] }
func h(_ l: [Int]) -> [Int] { l.flatMap(g(of:)) }
class SB { var n = 1 }; protocol CB: SB { func q() }; class SI: SB, CB { func q() {} }
func mc<T: SB>(_ t: T) {}; func ma<T: SB>(_ t: [T]) {}; func mo<T: SB>(_ t: T?) {}; func mp<T: SB>(_ t: T, _ u: T) {}
func an<T: AnyObject>(_ t: T) {}
struct GC<T: SB> { let t: T }
func a1(_ x: any CB) { mc(x) }
func a2(_ x: any CB) { ma([x]) }
func a3(_ x: any CB) { mo(x) }
func a4(_ x: any CB) { mp(x, x) }
func a5(_ x: any CB) { _ = GC(t: x) }
func a7(_ x: any SB & CB) { ma([x]) }
// More closures whose one parameter is a tuple.
func ta1(_ d: [String: Int]) -> [(name: String, n: Int)] { d.map { ($0.key, $0.value) } }
func ta2(_ d: [String: Int]) -> [(name: String, n: Int)] { d.map { (k, v) in (k, v) } }
func ta3(_ d: [String: Int]) -> [(name: String, n: Int)] { d.map { e in (e.key, e.value + 1) } }
func ta4(_ d: [String: Int]) -> [String] { d.sorted { $0.value > $1.value }.map { $0.key } }
func ta5(_ d: [String: Int]) -> [String] { d.filter { $0.value > 1 }.map(\.key) }
func ta6(_ z: [(Int, String)]) -> [String: Int] { Dictionary(uniqueKeysWithValues: z.map { ($0.1, $0.0) }) }
func ta7(_ z: [(Int, String)]) -> Int? { z.first { $0.0 > 1 }?.0 }
func ta8(_ z: [(Int, String)]) -> [Double] { z.map { Double($0.0) * 2 } }
func ta9(_ z: [(Int, String)]) -> Int { z.reduce(0) { $0 + $1.0 } }
func tb1(_ z: [(Int, String)]) -> [(Int, String)?] { z.map { $0 } }
func tb2(_ z: [(Int, String)]) { z.forEach { _ = ($0.0, $0.1) }; for (i, e) in z.enumerated().filter({ $0.offset > 0 && $0.element.1 != "a" }) { _ = (i, e.0) } }
func tb3(_ z: [(Int, String)]) -> [Any] { z.map { $0.0 } }
func tb4(_ z: [(Int, String)]) -> [Int?] { z.map { $0.0 } }
func tb5(_ z: [(Int, String)]) -> [(Int?, String)] { z.map { ($0.0, $0.1) } }
func tb6(_ a: [Int], _ b: [Int]) -> Int { zip(a, b).map { $0.0 * $0.1 }.reduce(0, +) + zip(a, b).map(*).reduce(0, +) + zip(a, b).lazy.filter { $0 == $1 }.count }
func tb7(_ a: [Int], _ b: [Int]) -> [(x: Int, y: Int)] { zip(a, b).map { (x: $0.0, y: $0.1) } }
func tb8(_ a: [Int], _ b: [Int]) -> [(x: Int, y: Int)] { zip(a, b).map { ($0, $1) } }
func tb9(_ a: [Int]) -> (offset: Int, element: Int)? { a.enumerated().max { $0.element < $1.element } }
func tc1(_ f: ((Int, Int)) -> Int, _ g: ((a: Int, b: Int)) -> (Int, Int)) {}
func tc2() { tc1({ $0.0 }) { ($0.a, $0.b) }; tc1({ $0 + $1 }) { $0 }; tc1({ x in x.1 }, { x in let y = x; return (y.a, y.b) }); tc1({ (x: (Int, Int)) in x.0 }) { (a, b) in (b, a) } }
func tc3(_ f: (Void) -> Int) {}; func tc4() { tc3 { 1 }; tc3 { _ in 1 } }
func tc5(_ f: (inout (Int, Int)) -> Void) {}; func tc6() { tc5 { $0.0 = 1 }; tc5 { x in x.1 += 1; x = (1, 2) }; tc5 { swap(&$0.0, &$0.1) } }
func tc7(_ z: [(Int, Int)]?) -> [(a: Int, b: Int)] { z?.map { ($0.0, $0.1) } ?? [] }
func tc8(_ z: [(k: Int, v: [Int])]) -> [(a: Int, b: Int)] { z.flatMap { e in e.v.map { (e.k, $0) } } }
func tc9(_ z: [(k: Int, v: [Int])]) -> [(a: Int, b: Int)] { z.flatMap { e in e.v.map { v in (e.k, v) } }.sorted { ($0.a, $0.b) < ($1.a, $1.b) } }

// Key paths beside optionals: which `==` is taken, and the path's own type.
enum KeyPathContexts {
  struct Nd { var i = 0; var b: Int; let d: Int }
  static func p5(_ t: AnyKeyPath?) -> Bool { t == \Nd.b }
  static func p6(_ t: AnyKeyPath?) -> Bool { t == \Nd.d }
  static func p7(_ t: AnyKeyPath?) -> Bool { t != \Nd.b }
  static func p8(_ t: AnyKeyPath) -> Bool { t == \Nd.b }
  static func p9(_ t: PartialKeyPath<Nd>?) -> Bool { t == \Nd.b }
  static func q1(_ t: PartialKeyPath<Nd>?) -> Bool { t == \.b }
  static func q2(_ t: AnyKeyPath?) -> Bool { guard let t, t == \Nd.b else { return false }; return true }
  static func q3(_ t: AnyKeyPath?, _ u: KeyPath<Nd, Int>) -> Bool { t == u }
  class K: Equatable { static func == (a: K, b: K) -> Bool { true } }
    class L: K {}
  static func q4(_ t: K?, _ u: L) -> Bool { t == u }
  static func q5(_ t: L?, _ u: K) -> Bool { t == u }
  static func q6(_ t: K?, _ u: L?) -> Bool { t == u && t != u && u != t }
  static func q7(_ t: AnyKeyPath?) -> Bool { switch t { case \Nd.b, \Nd.d: true; default: false } }
}

// Default arguments of functions that `rethrows`: any but `nil` counts as throwing.
enum DefaultThrows {
  struct E1: Error {}
  struct O { init(_ a: Int, h: (E1) throws -> Void = { throw $0 }) rethrows { try h(E1()) }
    init(b: Int, h: (E1) throws -> Void = { _ in }) rethrows { try h(E1()) }
    init(c: Int, h: ((E1) throws -> Void)? = nil) rethrows { try h?(E1()) }
    init(d: Int, h: (E1) -> Void = { _ in }) {} }
  static func th(_ e: E1) throws {}; static func nt(_ e: E1) {}
  static func f1(_ x: Int = 0, _ g: (E1) throws -> Void = th) rethrows { try g(E1()) }
  static func f2(_ x: Int = 0, _ g: (E1) throws -> Void = nt) rethrows { try g(E1()) }
  static func f3<T>(_ x: T, _ g: (T) throws -> Void = { _ in }) rethrows { try g(x) }
  static func a1() { _ = try! O(1); _ = try? O(1); try! f1(); try! f2(); try? f3(1) }
  static func a2() throws { _ = try O(1); try f1(); _ = try O(b: 1); try f2(1); try f1(1) { throw $0 }; f1(1) { _ in } }
  static func a3() { _ = O(c: 1); _ = O(d: 1) }
}

// What a class with protocols beside it says of a key path.
enum SendablePaths {
  struct Un {}
  struct Nd { var i = 0
    var a: Un? { get { nil } set(v) { self.i = 1 } }
    var c: Int
    let d: Int
    static let s1: [AnyKeyPath & Sendable] = [\Self.a, \Self.c, \Self.d]
    static let s2: AnyKeyPath & Sendable = \Self.c
    static let s3: any Sendable = \Self.c
    static let s4: KeyPath<Nd, Int> & Sendable = \Self.c
    static let s5: [WritableKeyPath<Nd, Int> & Sendable] = [\Self.c]
    static let s6: PartialKeyPath<Nd> & Sendable = \.c
    static let s7: St = .layout([\Self.a, \Self.c])
  }
  enum St: Sendable { case layout([AnyKeyPath & Sendable]) }
}

// `try` in front of an `if` or `switch` covers its branches.
struct TE: Error {}; func th() throws -> Int { 1 }; func tn(_ f: () throws -> Int) rethrows -> Int { try f() }
func t1(_ b: Bool) throws -> Int { let z = try if b { th() } else { 1 }; return z }
func t2(_ b: Bool) throws -> Int { try if b { th() } else { try th() } }
func t3(_ b: Bool) -> Int { try! if b { th() } else { 1 } }
func t4(_ b: Bool) -> Int? { try? if b { th() } else { 1 } }
func t5(_ b: Bool) throws -> Int { try switch b { case true: th(); case false: tn { try th() } } }
func t6(_ b: Bool) throws -> Int { let x = if b { try th() } else { throw TE() }; return x }

// `.self` after `self.init` is of the statement.
struct Again { var a = 0; init(_ a: [Int]) { self.a = a.count }; init(b: Int) { self.init([1]).self }; init(c: Int) { if c > 0 { (self.init([c])).self } else { self.init([]).self.self } }; init?(d: Int) { self.init(b: d).self } }
class AgainA { init() { }; init(x: Int) throws { }; convenience init(y: Int) { self.init().self } }
class AgainB: AgainA { override init() { super.init().self }; init(z: Int) throws { try super.init(x: z).self }; init?(w: Int) { try! super.init(x: w).self } }
