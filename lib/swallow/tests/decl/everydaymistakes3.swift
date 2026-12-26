struct Pt { var x = 0, y = 0; let z = 1; mutating func move() { x += 1 }; static func make() -> Pt { Pt() } }
final class Nd { var next: Nd?; let v: Int; init(_ v: Int) { self.v = v } }
enum Lv: Int { case lo = 1, hi }
enum Sh { case dot(Pt), line(from: Pt, to: Pt), none }
protocol Dr { func draw() -> String; var n: Int { get } }
struct Ci: Dr { func draw() -> String { "o" }; var n: Int { 1 } }
enum Er: Error { case a, b(Int) }
func th() throws(Er) -> Int { 1 }
func e1() { let p = Pt(); p.move() }  // ! cannot use mutating member on immutable value: 'p' is a 'let' constant
func e2() { var p = Pt(); p.z = 2 }  // ! cannot assign to property: 'z' is a 'let' constant
func e3() -> Int { let a = [1, 2]; return a.first }  // ! cannot convert value of type 'Swift.Int?' to return type 'Swift.Int'
func e4() { let n = Nd(1); n.v = 2 }  // ! cannot assign to property: 'v' is a 'let' constant
func e5() { let n = Nd(1); n.next.next = nil }  // ! value of type 'everydaymistakes3.Nd?' has no member 'next'
func e6() { let l: Lv = 1; _ = l }  // ! cannot convert value of type 'Swift.Int' to specified type 'everydaymistakes3.Lv'
func e7() { let l = Lv(rawValue: 1); switch l { case .lo: (); case .hi: () } }  // ! switch must be exhaustive: add missing case '.none'
func e8(_ s: Sh) { switch s { case .dot: (); case .line(let a): _ = a } }  // ! switch must be exhaustive: add missing case '.none'
func e9(_ s: Sh) -> Int { switch s { case .dot(let p): p.x; case .line(let a, _): a; case .none: 0 } }  // ! branches have mismatching types
func f1() { let d: any Dr = Ci(); d.n = 2 }  // ! cannot assign to property: 'n' is a get-only property
func f2(_ d: some Dr) -> some Dr { if d.n > 1 { return d }; return Ci() }  // ! 'f2(_:)' declares an opaque return type, but the return statements in its body do not have matching underlying types
func f3() { do { _ = try th() } catch .c { } catch { } }  // ! type 'everydaymistakes3.Er' has no member 'c'
func f4() { _ = try th() }  // ! errors thrown from here are not handled
func f5() throws(Er) { throw "x" }  // ! cannot convert value of type 'Swift.String' to thrown error type 'everydaymistakes3.Er'
func f6() { let a = [1, "a"]; _ = a }  // ! heterogeneous collection literal could only be inferred to '[Any]'; add explicit type annotation if this is intentional
func f7() { let a: [String: Int] = ["a": 1, "b"]; _ = a }  // ! expected ':' and value in dictionary element | expected an expression
func f8() { for i in 5 { _ = i } }  // ! for-in loop requires 'Swift.Int' to conform to 'Sequence'
func f9() { for i in 0..<"a".count + 0.5 { _ = i } }  // ! operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.Double'
func g1(_ a: [Int]) { a.append(1) }  // ! cannot use mutating member on immutable value: 'a' is a 'let' constant
func g2(_ a: inout [Int]) { }
func g3() { let a = [1]; g2(&a) }  // ! cannot pass immutable value as inout argument: 'a' is a 'let' constant
func g4() { var a = [1]; g2(a); a = [] }  // ! no way to call this with arguments of type ([Swift.Int])
func g5() { let f = { (x: Int) in x + "a" }; _ = f }  // ! this expression has no valid type
func g6() { let s = "a" + 1; _ = s }  // ! operator '+' cannot be applied to operands of type 'Swift.String' and 'Swift.Int'
func g7() { let s = "a"; _ = s[0] }  // ! no subscript of 'Swift.String' takes arguments of type (Swift.Int)
func g8() { guard let x = Int("1") else { print("no") }; _ = x }
func g9() { if let x = 5 { _ = x } }
func h1() { let x: Int? = 1; let y: Int = x + 1; _ = y }  // ! operator '+' cannot be applied to operands of type 'Swift.Int?' and 'Swift.Int'
func h2() { let t = (a: 1, b: 2); _ = t.c }  // ! value of type '(a: Swift.Int, b: Swift.Int)' has no member 'c'
func h3() { let c: (Int) -> Int = { $0 + $1 }; _ = c }  // ! contextual closure type '(Swift.Int) -> Swift.Int' expects 1 argument, but 2 were used in closure body
func h4() { let c: (Int, Int) -> Int = { $0 }; _ = c }  // ! contextual closure type '(Swift.Int, Swift.Int) -> Swift.Int' expects 2 arguments, but 1 was used in closure body
func h5() -> String { let n = 3; return "n: " + n }  // ! operator '+' cannot be applied to operands of type 'Swift.String' and 'Swift.Int'
func h6() { let u: UInt8 = 256; _ = u }
func h7() { let a: Double = 1, b = 2; _ = a * b }  // ! operator '*' cannot be applied to operands of type 'Swift.Double' and 'Swift.Int'
func h8() { let i = 1; let f: Float = i; _ = f }  // ! cannot convert value of type 'Swift.Int' to specified type 'Swift.Float'
func h9(_ x: Int) { x += 1 }  // ! left side of mutating operator isn't mutable: 'x' is a 'let' constant
func i1() { let v = Pt.make; _ = v.x }  // ! value of type '() -> everydaymistakes3.Pt' has no member 'x'
func i2() { _ = Pt.move() }  // ! no way to call this with arguments of type ()
func i3() { _ = Pt(x: 1, z: 2) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
func i4() { _ = Pt(y: 1, x: 2) }  // ! no way to call this with arguments of type (Swift.Int, Swift.Int)
func i5<T>(_ a: T, _ b: T) -> Bool { a == b }  // ! operator '==' cannot be applied to operands of type 'A' and 'A'
func i6<T: Dr>(_ a: [T]) -> T { a.sorted()[0] }  // ! no way to call this with arguments of type ()
func i7() { let a = [Pt()]; _ = a.contains(Pt()) }  // ! no way to call this with arguments of type (everydaymistakes3.Pt)
func i8() { let a = Set([Pt()]); _ = a }  // ! cannot call value of non-function type '_'
func i9() { let x = [1, 2].map { $0 > 1 ? "a" : 2 }; _ = x }  // ! this expression has no valid type
func j1() { [1, 2].forEach { if $0 > 1 { break } } }  // ! unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func j2() { var i = 0; while i { i += 1 } }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
func j3() { let x = if true { 1 } else { "a" }; _ = x }  // ! branches have mismatching types
func j4() { let x: Int; if true { x = 1 } else { x = "a" }; _ = x }  // ! cannot assign to value: 'x' is a 'let' constant
func j5() { let n = Nd(1) as! String; _ = n }
func j6() { let a = [3, 1].sorted(by: { $0 }); _ = a }  // ! no way to call this with arguments of type ((_) -> _)
func j7() { let z = zip([1], ["a"]).map { a, b, c in a }; _ = z }  // ! no way to call this with arguments of type ((_, _, _) -> _)
func j8() { let r = (1...3).reduce("") { $0 + $1 }; _ = r }  // ! no way to call this with arguments of type (Swift.String, (Swift.Double, Swift.Double) -> Swift.Double)
func j9() { let k = \Pt.w; _ = k }  // ! value of type 'everydaymistakes3.Pt' has no member 'w'
func k1() { var p = Pt(); p[keyPath: \.z] = 3 }  // ! cannot assign value of type 'Swift.Int' to type 'Swift.Int'
func k2() { let o: Pt? = nil; o?.x = 1 }  // ! cannot assign to property: 'o' is a 'let' constant
func k3() { let x = nil; _ = x }  // ! 'nil' requires a contextual type
func k4() { let e = []; _ = e }  // ! empty collection literal requires an explicit type
func k5() { let f = max(1, 2.5 as Float, 3 as Double); _ = f }  // ! no way to call this with arguments of type (Swift.Int, Swift.Float, Swift.Double)
func k6() { func inner() -> Int { return }; _ = inner }  // ! non-void function should return a value
func k7() -> Int { defer { return 1 }; return 2 }  // ! 'return' cannot transfer control out of a defer statement
func k8() { let (a, b) = (1, 2, 3); _ = (a, b) }  // ! tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.Int, Swift.Int)'
func k9(_ s: Sh) { if case .line(from: let a, let b) = s { _ = (a, b) }; if case .dot(1) = s { } }  // ! expression pattern of type 'Swift.Int' cannot match values of type 'everydaymistakes3.Pt'
class Pa { init(a: Int) { }; func m() { }; final func q() { } }
class Ch: Pa { override init(a: Int) { }; override func q() { }; override func zz() { } }  // ! 'q()' overrides a 'final' declaration | 'zz()' does not override any member of its superclass
class Cj: Pa { func m() { } }  // ! overriding declaration requires an 'override' keyword
struct Rs { var a: Rs?; lazy var b = 1; func g() -> Int { b } }  // ! value of type 'everydaymistakes3.Rs' has no member 'b' | value type 'Rs' cannot have a stored property that recursively contains it
struct Ro { var v: Int { get { 1 } }; mutating func s() { v = 2 }; func t() { self = Ro() } }  // ! cannot assign to property: 'v' is a get-only property | cannot assign to value: 'self' is immutable
extension Pt: Dr { func draw() -> Int { 1 } }  // ! type 'everydaymistakes3.Pt' does not conform to protocol 'Dr': nothing witnesses 'draw()' | type 'everydaymistakes3.Pt' does not conform to protocol 'Dr': nothing witnesses 'n'
extension Lv { case mid }  // ! enum 'case' is not allowed outside of an enum
func l1() { let f: () -> Void = { return 1 }; f() }  // ! cannot convert value of type '() -> Swift.Int' to specified type '() -> ()'
func l2(_ f: () -> Void) -> () -> Void { f }  // ! using non-escaping function in a context expecting an '@escaping' closure
func l3(_ f: @autoclosure () -> Bool) { }
func l4() { l3 { true } }  // ! no way to call this with arguments of type (() -> Swift.Bool)
func l5() { _ = Array<Int, Int>() }  // ! generic type 'Array' specialized with too many type parameters (got 2, but expected 1)
func l6() { _ = Optional.none }  // ! failed to produce a type for this expression
func l7() { let a = 1; let a = 2; _ = a }  // ! invalid redeclaration of 'a'
func l8() { _ = undefinedName; undefinedCall(1) }  // ! cannot find 'undefinedCall' in scope | cannot find 'undefinedName' in scope
func l9() -> Never { }
enum EmptyRoots {
  static func a1() { _ = \().self }  // ! invalid component of Swift key path
  static func a2() { _ = \([()], Int).1 }  // ! invalid component of Swift key path
  static func a3() { _ = \((), Int).1 }  // ! invalid component of Swift key path
  static func a4() { _ = \[((), Int)].count }  // ! invalid component of Swift key path
  static func a5() { _ = \[(a: (), b: Int)].count }  // ! invalid component of Swift key path
  static func a6() { _ = \[Int?].count }
  static func a7() { _ = \(([()]) -> Int).self }  // ! invalid component of Swift key path
}
enum EmptyRoots2 {
  static func a1() { _ = \[() -> [()]].count }  // ! invalid component of Swift key path
  static func a2() { _ = \[(()) -> Int].count }  // ! invalid component of Swift key path
  static func a3() { _ = \[([()]) -> Int].count }  // ! invalid component of Swift key path
  static func a4() { _ = \[() -> ()?].count }  // ! invalid component of Swift key path
  static func a5() { _ = \[() -> ((), Int)].count }  // ! invalid component of Swift key path
  static func a6() { _ = \[(Int, ()) -> Int].count }  // ! invalid component of Swift key path
  static func a7() { _ = \[Array<[()]>].count }
  static func a8() { _ = \[[Int]: Int].count }
  static func a9() { _ = \Array<Int>.count }
}
enum EmptyRoots3 {
  static func a1() { _ = \[()].count }  // ! invalid component of Swift key path
  static func a2() { _ = \[Void].count }
  static func a3() { _ = \(Int, Int).0 }
  static func a4() { _ = \[(Int, Int)].count }
  static func a5() { _ = \()?.some }  // ! invalid component of Swift key path
  static func a6() { _ = [()].self }
  static func a7() { _ = [()]() }  // ! cannot call value of non-function type '[()]'
  static func a8() { _ = \[(Int)].count }
  static func a9() { _ = \[() -> ()].count }
  static func b1() { _ = \[Int: ()].count }  // ! invalid component of Swift key path
  static func b2() { _ = \Array<()>.count }
  static func b3() { _ = \Optional<()>.self }
  static func b4() { _ = [(), ()].count }
  static func b5() { _ = [(), Int]() }  // ! cannot call value of non-function type '[Any]' | expected member name or initializer call after type name
  static func b6() { _ = [Int: ()]() }  // ! expected member name or initializer call after type name | this expression has no valid type
  static func b7() { _ = \[()?].count }  // ! invalid component of Swift key path
  static func b8() { _ = \[[()]].count }  // ! invalid component of Swift key path
  static func b9() { _ = [()?]() }  // ! cannot unwrap a value of non-optional type '()'
  static func c1() { _ = [[()]]() }  // ! cannot call value of non-function type '[[()]]'
  static func c2() { _ = ([()], Int).self }  // ! expected member name or initializer call after type name
  static func c3() { let x: Any.Type = [()].self; _ = x }  // ! cannot convert value of type '[()]' to specified type 'Any.Type'
}
// Right: that `B` is a class says it of every word that ends in it.
protocol ClassChain { associatedtype A; associatedtype B: ClassChain, AnyObject where Self.B.B == Self.A }
protocol ClassChain2: AnyObject { associatedtype A where Self.B.B == Self.A; associatedtype B: ClassChain2 }
protocol ClassChain3 { associatedtype A: AnyObject where Self.B.B == Self.A; associatedtype B: ClassChain3; associatedtype E }
