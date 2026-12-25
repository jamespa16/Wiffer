struct S0<T> { var t: T }
protocol P0 { associatedtype A; init(a: A); static var s: A { get }; func f() -> A }
extension P0 { static func make() -> Self { Self(a: s) } }
struct I0: P0 { var a: Int; static let s = 4; func f() -> Int { a } }
func a1<T: P0>(_: T.Type = T.self) -> T.A { T.make().f() }
func a2() -> Int { let x: I0.A = a1(I0.self); return x }
func a3(_ x: borrowing [Int]) -> Int { x.count }
func a4(_ x: inout [Int]) { x.withUnsafeMutableBufferPointer { b in b[0] += 1; for i in b.indices.dropFirst() { b[i] ^= b[i - 1] } } }
func a5<T>(_ x: T) -> T where T: FixedWidthInteger & UnsignedInteger { (x &<< 3) | (x &>> (T(T.bitWidth) - 3)) }
func a6(_ x: [[Int]]) -> Int { var n = 0; for case let r in x where !r.isEmpty { for case 1...5 in r { n += 1 } }; return n }
func a7(_ x: [Int?]) -> Int { var n = 0; for case let v? in x { n += v }; for case .some(let v) in x { n -= v }; return n }
func a8(_ s: String) -> [Substring] { s.split(whereSeparator: \.isWhitespace) }
func a9(_ x: Int) -> String { switch x { case Int.min..<0: "neg"; case let y where y.isMultiple(of: 2): "even"; case 1, 3, 5: fallthrough_(); default: "odd" } }
func fallthrough_() -> String { "small" }
func b1(_ x: Int) -> Int { switch x { case 1: fallthrough; case 2: return 5; default: return 0 } }
func b2() -> (Int, (String, [Int])) { let (a, (b, c)) = (1, ("x", [2])); return (a, (b, c)) }
func b3() -> [String: [Int]] { var d: [String: [Int]] = [:]; d["a", default: []].append(1); d["a"]?.append(2); d["a"]![0] = 9; return d }
func b4(_ f: ((Int) -> Int)?) -> Int { f?(2) ?? f.map { $0(3) } ?? 0 }
func b5() -> Int { let f: (Int, Int) -> Int = max; let g = min as (Int, Int) -> Int; return f(1, 2) + g(3, 4) }
func b6(_ a: UnsafeRawPointer) -> UInt16 { a.load(fromByteOffset: 2, as: UInt16.self).bigEndian }
func b7() -> Int { MemoryLayout<S0<Int32>>.stride * MemoryLayout.size(ofValue: 1 as UInt8) }
func b8() -> UInt32 { var x: UInt32 = 1; return withUnsafeMutablePointer(to: &x) { $0.pointee += 1; return $0.pointee } + withUnsafeBytes(of: x) { $0.reduce(0) { $0 + UInt32($1) } } }
func b9(_ e: any Error) -> Int { switch e { case is E0: 1; default: 0 } }
enum E0: Error { case a; case b(code: Int, String? = nil) }
func c1() -> Bool { let e = E0.b(code: 3); if case .b(3, nil) = e { return true }; if case let .b(code: c, _) = e, c > 2 { return false }; return false }
func c2() throws { do { throw E0.a } catch E0.b(code: let c, _) where c > 1 { _ = c } catch let e as E0 { throw e } }
func c3(_ x: Int?) -> Int { guard let x, case let y = x * 2, y > 3 else { return 0 }; return y }
func c4(_ x: Int) -> Int { let y = if x > 0 { x } else if x == 0 { 1 } else { -x }; let z: UInt8 = switch y { case 1: 2; default: 3 }; return y + Int(z) }
func c5() -> [Int] { (0..<10).filter { $0 % 2 == 0 }.map { $0 * $0 }.reversed() }
func c6(_ a: [Int], _ b: [Int]) -> Bool { a == b || a.elementsEqual(b, by: <) || a.lexicographicallyPrecedes(b) || a != [] && !(a.first! > b.last ?? 0) }
func c7() -> String { "\(1, radix: 16)" + """
  a\
  b\("c" + "\("d")")
  """ + #"\n\#(1)"# }
extension String.StringInterpolation { mutating func appendInterpolation(_ x: Int, radix: Int) { appendLiteral(String(x, radix: radix)) } }
func c8() -> Character { let u: Unicode.Scalar = "x"; return Character(u) }
func c9() -> [Double] { [1, 2.5, -3, .pi, .infinity, 1e3, 0x1p4, Double(3 as Int)] }
func d1(_ x: Int) -> Int { { a, b in a - b }(x, 1) }
func d2() -> () -> Int { var n = 0; func next() -> Int { n += 1; return n }; return next }
func d3() -> Int { lazy var x = 5; x += 1; return x }
func d4<T>(_ a: T, _ b: T) -> (T, T) { var a = a, b = b; swap(&a, &b); return (a, b) }
class C0 { var x = 1; weak var w: AnyObject? = nil; deinit { }; subscript(_ i: Int) -> Int { get { x + i } set { x = newValue - i } }; func m() -> () -> Int { { [self] in x } }; func n() -> () -> Int { { [x] in x } } }
func d5(_ c: C0?) -> Int { c?[1] += 2; c?.x = 4; let v = c?[2] ?? 0; let o: Int? = c?.m()(); return v + (o ?? 0) }
func d6(_ a: C0, _ b: C0?) -> Bool { a === b || b == nil || ObjectIdentifier(a) == b.map(ObjectIdentifier.init) }
struct Op0: OptionSet { let rawValue: UInt8; static let a = Op0(rawValue: 1), b = Op0(rawValue: 2), all: Op0 = [.a, .b] }
func d7(_ o: Op0) -> Bool { o.contains(.a) && !o.subtracting(.b).isEmpty && o != [] && [.all, .a].contains(o) }
func d8() -> Int { var a = [3, 1, 2]; a.sort(by: >); a.swapAt(0, a.count - 1); a[1...] = [7, 8]; a.removeSubrange(..<1); a.insert(contentsOf: [1, 2], at: 0); return a[a.startIndex] &+ a[^1] }
extension Array { subscript(_ x: End) -> Element { self[count - x.n] } }
struct End { var n: Int }
prefix operator ^
prefix func ^ (n: Int) -> End { End(n: n) }
func d9() -> StaticString { #function }
func e1(_ line: UInt = #line, file: StaticString = #fileID, _ c: Int = #column) -> UInt { line }
func e2(_ n: Int) -> Never { if n > 0 { fatalError("x \(n)") }; while true { } }
func e3(_ x: Any) -> Int { (x as? [Int])?.count ?? (x as? Int ?? 0) }
func e4(_ x: UInt8) -> Bool { switch x { case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "_"): true; case 0x30 ... 0x39: x != 0x35; default: false } }
func e5() -> Set<Int> { Set([1, 2]).symmetricDifference([2, 3]).union(1..<2) }
func e6<S: Sequence<(Int, String)>>(_ s: S) -> [Int: String] { Dictionary(uniqueKeysWithValues: s.map { ($0, $1) }).filter { $0.key > 0 && !$0.value.isEmpty } }
func e7() -> Int { let t = (a: 1, b: (c: 2, d: "x")); var u = t; u.b.c += t.0; return u.b.c + u.1.d.count }
func e8(_ x: Int) -> Int { defer { _ = x }; return x > 0 ? x < 10 ? 1 : 2 : 3 }
func e9(_ p: UnsafeMutablePointer<UInt8>) { p[0] = 1; (p + 1).pointee = 2; p.advanced(by: 2).initialize(repeating: 0, count: 2); p.update(from: p + 1, count: 1); UnsafeMutableRawPointer(p).storeBytes(of: 7, as: UInt16.self) }
