// Initialisers that fail, throw and delegate, in structs, classes and enums.
struct Sock: ~Copyable { var fd: Int32; init?(_ n: Int32) { guard n >= 0 else { return nil }; fd = n }; init(raw: Int32) throws { if raw == 1 { throw Er.a }; fd = raw; if raw == 2 { throw Er.b(raw) } }; deinit { _ = fd } }
enum Er: Error { case a, b(Int32) }
class C1 { let a: Int; var b: String; init?(_ n: Int) { guard n > 0 else { return nil }; a = n; b = "\(n)"; if n == 5 { return nil } }; init(t n: Int) throws { a = n; if n == 1 { throw Er.a }; b = "x" }; convenience init?(s: String) { guard let n = Int(s) else { return nil }; self.init(n) }; convenience init(u: Int) throws { try self.init(t: u); if b.isEmpty { throw Er.a } } }
class C2: C1 { let c: [Int]; var d = Array(1...3); override init?(_ n: Int) { c = [n]; super.init(n); if d.count == n { return nil }; d.append(a) }; override init(t n: Int) throws { c = []; try super.init(t: n); b += "y" } }
struct S1 { var a: Int, b: [Int]; init?(_ x: Int?) { guard let x else { return nil }; self.init(a: x, b: [x]); if x == 3 { return nil } }; init(a: Int, b: [Int]) { self.a = a; self.b = b }; init(_ s: S1) { self = s; a += 1 }; init(f: Bool) { if f { a = 1; b = [] } else { a = 2; b = [2] }; b.append(a) } }
enum E1 { case a(Int), b; init(_ n: Int) { self = n > 1 ? .a(n) : .b }; init?(o: Int) { if o == 0 { return nil }; self.init(o) } }
func a() -> Int { (C2(4)?.d.count ?? 0) + ((try? C2(t: 2))?.b.count ?? 0) + (C1(s: "7")?.a ?? 0) + (S1(3)?.a ?? S1(S1(f: true)).a) + ((try? C1(u: 3))?.a ?? 0) }
func b() throws -> Int32 { let s = try Sock(raw: 3); if let t = Sock(4) { return t.fd + s.fd }; return s.fd }
func c() -> E1? { E1(o: 2) }
