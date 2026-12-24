struct Box<T> { var v: T; func map<U>(_ f: (T) -> U) -> Box<U> { Box<U>(v: f(v)) } }; protocol Sh { var area: Double { get }; func scaled(_ k: Double) -> Self; static var unit: Self { get } }
struct Sq: Sh { var side: Double; var area: Double { side * side }; func scaled(_ k: Double) -> Sq { Sq(side: side * k) }; static let unit = Sq(side: 1) }
final class Nd { var next: Nd?; weak var prev: Nd?; let id: Int; init(_ id: Int) { self.id = id } }; enum Tok: Equatable { case num(Int), op(Character), end }
struct Res: ~Copyable { let fd: Int; init(_ f: Int) { fd = f }; borrowing func use() -> Int { fd }; consuming func close() { discard self }; deinit { } }
func a01() { let b = Box(v: 1); let _: Box<String> = b.map { $0 + 1 } }  // ! cannot convert value of type 'everydaymistakes2.Box<Swift.Int>' to specified type 'everydaymistakes2.Box<Swift.String>'
func a02() { let b = Box(v: "a"); _ = b.map { $0 * 2 } }  // ! no way to call this with arguments of type ((Swift.Int) -> Swift.Int)
func a03<T: Sh>(_ t: T) -> any Sh { t.scaled("2") }  // ! no way to call this with arguments of type (Swift.String)
func a04(_ s: any Sh) -> Sq { s.scaled(2) }  // ! cannot convert value of type 'everydaymistakes2.Sh' to return type 'everydaymistakes2.Sq'
func a05(_ s: [any Sh]) -> Double { s.map(\.area).reduce(0) { $0 + $1.area } }  // ! no way to call this with arguments of type (Swift.Int, (Swift.Double, _) -> Swift.Double)
func a06(_ s: some Sh) -> some Sh { if s.area > 1 { return s }; return Sq.unit }  // ! 'a06(_:)' declares an opaque return type, but the return statements in its body do not have matching underlying types
func a07() -> some Sh { }  // ! 'a07()' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
func a08(_ n: Nd) { n.id = 3 }  // ! cannot assign to property: 'id' is a 'let' constant
func a09(_ n: Nd) { n.next.next = nil }  // ! value of type 'everydaymistakes2.Nd?' has no member 'next'
func a10(_ n: Nd?) -> Int { n.id }  // ! value of type 'everydaymistakes2.Nd?' has no member 'id'
func a11(_ t: Tok) -> Int { switch t { case .num(let n): n; case .op: "x"; case .end: 0 } }  // ! branches have mismatching types
func a12(_ t: Tok) -> Int { switch t { case .num(let n, let m): return n; default: return 0 } }  // ! tuple pattern has the wrong length for enum element 'num'
func a13(_ t: Tok) -> Bool { t == .num }  // ! operator '==' cannot be applied to operands of type 'everydaymistakes2.Tok' and '_'
func a14(_ t: Tok) -> Bool { t == .op("ab") }  // ! operator '==' cannot be applied to operands of type 'everydaymistakes2.Tok' and '_'
func a15(_ t: Tok) -> Int { if case .num(let n) = t, n > "0" { return n }; return 0 }  // ! operator '>' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func a16() { for i in 0..<10.5 { _ = i } }  // ! for-in loop requires 'Swift.Range<Swift.Double>' to conform to 'Sequence'
func a17() { for i in 10 { _ = i } }  // ! for-in loop requires 'Swift.Int' to conform to 'Sequence'
func a18(_ d: [String: Int]) -> Int { d["a"] + 1 }  // ! operator '+' cannot be applied to operands of type 'Swift.Int?' and 'Swift.Int'
func a19(_ d: [String: Int]) -> Int { d[1] ?? 0 }  // ! no subscript of '[Swift.String : Swift.Int]' takes arguments of type (Swift.Int)
func a20(_ d: inout [String: Int]) { d["a"] += 1 }  // ! operator '+=' cannot be applied to operands of type 'Swift.Int?' and 'Swift.Int'
func a21(_ v: [Int]) { v.append(1) }  // ! cannot use mutating member on immutable value: 'v' is a 'let' constant
func a22(_ v: [Int]) -> [Int] { v.sorted { $0.x < $1.x } }  // ! no way to call this with arguments of type ((_, _) -> Swift.Bool)
func a23(_ v: [Nd]) -> [Nd] { v.sorted() }  // ! no way to call this with arguments of type ()
func a24(_ v: [Nd]) -> Set<Nd> { Set(v) }  // ! cannot call value of non-function type '_' | type 'everydaymistakes2.Nd' does not conform to protocol 'Hashable'
func a25(_ v: [Int]) -> Int { v.first(where: { $0 }) ?? 0 }  // ! cannot call value of non-function type 'Swift.Int?'
func a26(_ v: [Int]) -> String { v.joined(separator: ",") }  // ! value of type '[Swift.Int]' has no member 'joined'
func a27(_ v: [String]) -> Int { v.map { Int($0) }.reduce(0, +) }  // ! no way to call this with arguments of type (Swift.Int, (Swift.Double, Swift.Double) -> Swift.Double)
func a28(_ s: String) -> Character { s[0] }  // ! no subscript of 'Swift.String' takes arguments of type (Swift.Int)
func a29(_ s: String) -> Int { s.count + "1" }  // ! operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.String'
func a30(_ s: String) -> UInt8 { s.utf8.first }  // ! cannot convert value of type 'Swift.UInt8?' to return type 'Swift.UInt8'
func a31(_ x: Int, _ y: Double) -> Double { x * y }  // ! operator '*' cannot be applied to operands of type 'Swift.Int' and 'Swift.Double'
func a32(_ x: Int, _ y: UInt8) -> Bool { x == y }
func a33(_ x: UInt8) -> Int { x << 8 }  // ! cannot convert value of type 'Swift.UInt8' to return type 'Swift.Int'
func a34() -> UInt8 { 256 }
func a35() -> Int { let x: Int = nil; return x }  // ! cannot convert value of type '<<error type>>' to specified type 'Swift.Int'
func a36() { let f: (Int) -> Int = { x, y in x + y }; _ = f }  // ! contextual closure type '(Swift.Int) -> Swift.Int' expects 1 argument, but 2 were used in closure body
func a37() { let f: (Int, Int) -> Int = { $0 }; _ = f }  // ! contextual closure type '(Swift.Int, Swift.Int) -> Swift.Int' expects 2 arguments, but 1 was used in closure body
func a38() { let f: () -> Int = { "a" }; _ = f }  // ! cannot convert value of type '() -> Swift.String' to specified type '() -> Swift.Int'
func a39() { let f = { (x: Int) -> Int in }; _ = f }
func a40(_ f: () -> Void) -> () -> Void { f }  // ! using non-escaping function in a context expecting an '@escaping' closure
func a41(_ f: () -> Void) { let g = { f() }; _ = g }
func a42(_ x: inout Int) -> () -> Void { { x += 1 } }
func a43(_ x: inout Int) { }; func a44() { var y = 1; a43(y) }  // ! no way to call this with arguments of type (Swift.Int)
func a45() { let y = 1; a43(&y) }  // ! cannot pass immutable value as inout argument: 'y' is a 'let' constant
func a46() { a43(&1) }  // ! cannot pass immutable value as inout argument
func a47(_ r: borrowing Res) { r.close(extra: 1) }  // ! no way to call this with arguments of type (Swift.Int)
func a48(_ r: Res) { }  // ! parameter of noncopyable type 'everydaymistakes2.Res' must specify ownership
func a49() { let r = Res(1); let a = [r]; _ = a }  // ! this expression has no valid type
func a50<T>(_ t: T) { }; func a51() { a50(Res(1)) }  // ! no way to call this with arguments of type (everydaymistakes2.Res)
func a52(_ r: consuming Res) -> Any { r }  // ! cannot convert value of type 'everydaymistakes2.Res' to return type 'Any'
struct Hold { var r: Res }  // ! stored property 'r' of 'Copyable'-conforming struct 'Hold' has non-'Copyable' type 'everydaymistakes2.Res'
func a54() throws(Bad) { throw Bad2() }; struct Bad: Error { }; struct Bad2: Error { }  // ! cannot convert value of type 'everydaymistakes2.Bad2' to thrown error type 'everydaymistakes2.Bad'
func a55() { try a54() }  // ! errors thrown from here are not handled
func a56() { do { try a54() } catch let e { let _: Bad2 = e } }  // ! cannot convert value of type 'everydaymistakes2.Bad' to specified type 'everydaymistakes2.Bad2'
func a57() -> Int { do { try a54(); return 1 } catch { return error } }  // ! cannot convert value of type 'everydaymistakes2.Bad' to return type 'Swift.Int'
func a58() { let x = try? a54(); let _: Int = x }  // ! cannot convert value of type '()?' to specified type 'Swift.Int'
struct S59: Sh { var area: Double }  // ! type 'everydaymistakes2.S59' does not conform to protocol 'Sh': nothing witnesses 'scaled(_:)' | type 'everydaymistakes2.S59' does not conform to protocol 'Sh': nothing witnesses 'unit'
struct S60: Sh { let area = 1; func scaled(_ k: Double) -> Self { self }; static let unit = S60() }  // ! type 'everydaymistakes2.S60' does not conform to protocol 'Sh': nothing witnesses 'area'
extension Sq { var area2: Double { get { side } set { side = newVal } } }  // ! cannot find 'newVal' in scope
extension Box where T: Numeric { func twice() -> T { v + v } }; func a62(_ b: Box<String>) { _ = b.twice() }  // ! value of type 'everydaymistakes2.Box<Swift.String>' has no member 'twice'
extension Int: Sh { }  // ! type 'Swift.Int' does not conform to protocol 'Sh': nothing witnesses 'area' | type 'Swift.Int' does not conform to protocol 'Sh': nothing witnesses 'scaled(_:)' | type 'Swift.Int' does not conform to protocol 'Sh': nothing witnesses 'unit'
func a64(_ x: any Equatable, _ y: any Equatable) -> Bool { x == y }  // ! operator '==' cannot be applied to operands of type 'Swift.Equatable' and 'Swift.Equatable'
func a65<T, U>(_ t: T, _ u: U) -> Bool { t == u }  // ! operator '==' cannot be applied to operands of type 'A' and 'B'
func a66<T: Collection>(_ c: T) -> T.Element { c[0] }  // ! no subscript of 'A' takes arguments of type (Swift.Int)
func a67<T: Collection>(_ c: T) -> Int { c.reduce(0) { $0 + $1 } }  // ! no way to call this with arguments of type (Swift.Int, (Swift.Double, Swift.Double) -> Swift.Double)
func a68() -> (a: Int, b: String) { (a: 1, c: "x") }  // ! cannot convert value of type '(a: Swift.Int, c: Swift.String)' to return type '(a: Swift.Int, b: Swift.String)'
func a69() { let (a, b) = (1, 2, 3); _ = a + b }  // ! tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.Int, Swift.Int)'
func a70() { var (a, b) = (1, "x"); a = b; b = "y" }  // ! cannot assign value of type 'Swift.String' to type 'Swift.Int'
func a71() { let t = (x: 1, y: 2); _ = t.z }  // ! value of type '(x: Swift.Int, y: Swift.Int)' has no member 'z'
class An { func say() -> String { "" }; init() { } }; class Dg: An { func say() -> String { "w" } }  // ! overriding declaration requires an 'override' keyword
class Ct: An { override func sy() -> String { "m" } }  // ! 'sy()' does not override any member of its superclass
class Cw: An { override func say() -> Int { 1 } }  // ! 'say()' does not override any member of its superclass
class Hn: An { var eggs: Int; override init() { eggs = 1 }; init(e: Int) { eggs = "e" } }  // ! cannot assign value of type 'Swift.String' to type 'Swift.Int'
func a76(_ a: An) -> Dg { a }  // ! cannot convert value of type 'everydaymistakes2.An' to return type 'everydaymistakes2.Dg'
func a77(_ a: An) -> Dg { a as Dg }  // ! cannot convert value of type '<<error type>>' to return type 'everydaymistakes2.Dg'
func a78(_ a: Dg) -> Bool { a is Int }
func a79() { let p: UnsafePointer<Int> = UnsafeMutablePointer<UInt8>.allocate(capacity: 1); _ = p }  // ! cannot convert value of type 'Swift.UnsafeMutablePointer<Swift.UInt8>' to specified type 'Swift.UnsafePointer<Swift.Int>'
func a80(_ p: UnsafeRawPointer) -> Int { p.load() }  // ! no way to call this with arguments of type ()
func a81(_ p: UnsafeMutablePointer<Int>) { p.pointee = "x" }  // ! cannot assign to property: 'p' is a 'let' constant
func a82() { let k: KeyPath<Sq, Int> = \.side; _ = k }  // ! cannot convert value of type 'Swift.WritableKeyPath<everydaymistakes2.Sq, Swift.Double>' to expected type 'Swift.KeyPath<everydaymistakes2.Sq, Swift.Int>'
func a83() { let k = \Sq.nope; _ = k }  // ! value of type 'everydaymistakes2.Sq' has no member 'nope'
func a84() { guard let x = Optional(1) else { }; _ = x }
func a85() { guard true else { return 1 } }  // ! cannot convert value of type 'Swift.Int' to return type '()'
func a86() -> Int { if true { return 1 } else { "x" } }
func a87() { let x = if true { 1 } else { "a" }; _ = x }  // ! branches have mismatching types
func a88() { let x: Int = switch 1 { case 1: 2 }; _ = x }  // ! switch must be exhaustive: add missing case '_'
func a89() { defer { return }; }  // ! 'return' cannot transfer control out of a defer statement
func a90() { a91: while true { break a92 } }  // ! cannot find label 'a92' in scope
func a91() { lazy var x: Int; _ = x }  // ! lazy properties must have an initializer
func a92() { static var x = 1; _ = x }  // ! 'static' cannot be used on a local variable
func a93(_ x: Int...) { a93([1, 2]) }  // ! no way to call this with arguments of type ([Swift.Int])
func a94(_ x: Int, _ y: Int = 1) { a94(y: 1) }  // ! no way to call this with arguments of type (Swift.Int)
func a95(x: Int) { a95(1); }  // ! no way to call this with arguments of type (Swift.Int)
func a96(x: Int) { a95(y: 1) }  // ! no way to call this with arguments of type (Swift.Int)
func a97() { print("a" + 1, "b") }  // ! operator '+' cannot be applied to operands of type 'Swift.String' and 'Swift.Int'
func a98() { let c: Character = "ab"; _ = c }  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Character'
func a99() { let s = "\(Nope())"; _ = s }  // ! cannot find 'Nope' in scope
