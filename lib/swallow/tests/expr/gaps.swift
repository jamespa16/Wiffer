// Valid code that once got a wrong tree without an error: which conversion, which overload,
// which joined type. Compared with swiftc's typed tree, like the other files here.

// MARK: Arrays as pointers

func raw(_ p: UnsafeRawPointer) { }
func maybeRaw(_ p: UnsafeRawPointer?) { }
func ints(_ p: UnsafePointer<Int>) { }
func maybeInts(_ p: UnsafePointer<Int>?) { }
func writes(_ p: UnsafeMutablePointer<Int>, _ count: Int) { }
func writesRaw(_ p: UnsafeMutableRawPointer) { }
func arrays(_ p: UnsafePointer<[Int]>) { }
func writesArrays(_ p: UnsafeMutablePointer<[Int]>) { }
func pointee<T>(_ p: UnsafeMutablePointer<T>) -> T { p.pointee }

struct Buffer {
    var bytes: [UInt8] = []
    var words = [1, 2]
    var count = 0
    mutating func use() {
        raw(&bytes); writesRaw(&bytes); raw(bytes); ints(&words); writes(&words, words.count)
        raw(&count); ints(&count); writes(&count, 1)
    }
}
func pointers(_ a: inout [Int], _ b: [Int], _ m: inout [[Int]]) {
    raw(&a); maybeRaw(&a); ints(&a); maybeInts(&a); writes(&a, 1); writesRaw(&a)
    arrays(&a); writesArrays(&a)
    raw(b); maybeRaw(b); ints(b); maybeInts(b); raw([1, 2]); ints([1, 2])
    raw(&m[0]); ints(&m[0]); writes(&m[0], 1); arrays(&m); writes(&m[0][1], 1)
    var i = 1
    raw(&i); ints(&i); writes(&i, 1); writesRaw(&i)
    _ = pointee(&i)
    var u: UInt8 = 1
    raw(&u); writesRaw(&u)
}

// MARK: Functions in properties beside methods

struct Both {
    let f: (String) -> Int
    func f(_ s: String) -> Int { 1 }
    let g: (Int) -> Int
    func g(_ s: String) -> Int { 2 }
    var h: (Int) -> Int
    func h(_ i: Int) -> Int { 3 }
}
func both(_ b: Both, _ v: inout Both) -> Int {
    var n = b.f("x")
    n += b.g(1)
    n += b.g("x")
    n += b.h(1)
    n += v.h(1)
    return n
}

// MARK: Double's operators

func sums(_ a: [Double], _ f: [Float], _ i: [Int]) -> Double {
    let x = a.reduce(into: 0) { $0 += $1 }
    let y = a.reduce(0) { $0 + $1 }
    let z = a.reduce(0, +)
    let k = f.reduce(into: 0) { $0 += $1 }
    let l = i.reduce(into: 0) { $0 += $1 }
    var t = 0.0
    for v in a { t += v * 2 }
    let m = a.map { $0 * 0.5 }
    let n = i.reduce(into: 0.0) { $0 += Double($1) }
    return x + y + z + Double(k) + Double(l) + t + m[0] + n
}

// MARK: Closures that give nothing, in an optional

func maybeVoid(_ f: () -> ()?) { _ = f() }
func optionals(_ b: Bool, _ o: Both?) {
    let f: () -> ()? = { let a = 1; _ = a }
    let g: (Int) -> Void? = { i in if i > 1 { return }; _ = i }
    maybeVoid { let a = 1; _ = a }
    maybeVoid { if b { return nil }; return () }
    maybeVoid { }
    let h: () -> Void = { let a = 1; _ = a }
    _ = f(); _ = g(1); h()
}

// MARK: What several types join to

class Base { }
class One: Base { }
class Two: Base { }
protocol Named { }
extension One: Named { }
func same<T>(_ a: T, _ b: T) -> T { b }
func three<T>(_ a: T, _ b: T, _ c: T) -> T { b }
func joins(_ a: Any, _ b: Any?, _ x: One, _ y: Two, _ z: One?, _ n: any Named, _ m: (any Named)?, _ i: Int?) {
    let l1: [Any] = [a, b as Any]
    _ = l1
    _ = same(x, y); _ = same(x, z); _ = same(z, y); _ = same(n, x); _ = same(x, n); _ = same(m, x)
    _ = same(1, i); _ = same(i, 1.5 == 1 ? 1 : 2); _ = three(x, y, z); _ = three(z, y, x)
    _ = [x, y]; _ = [x, z]; _ = [n, x]; _ = [1, i]; _ = ["a": x, "b": y]
    _ = same([x], [y]); _ = same(One.self, Two.self)
    let c = 1.5 > 1 ? x : y
    _ = c
}

// MARK: Existentials that are opened

struct Rack {
    subscript<T: Equatable>(_ t: T) -> Int { 1 }
    subscript<T: Named>(named t: T) -> T? { get { nil } set { } }
    func find<T: Equatable>(_ t: T) -> Int { 1 }
}
func + <T: Named>(_ a: T, _ b: Int) -> Int { b }
func opened(_ r: Rack, _ e: any Equatable, _ n: any Named) -> Int {
    r[e] + r.find(e) + r[1] + (n + 1)
}

// MARK: The same choice whatever was asked for before

func first(_ a: [Int], _ i: Int) -> Bool { _ = a.first; return a.first { $0 > 1 } == i }
func last(_ a: [Int], _ i: Int?) -> Bool { a.last == i && a.last(where: { $0 > 1 }) == i }

// MARK: What a class says of `any C & P`

class Key: Hashable {
    static func == (a: Key, b: Key) -> Bool { a === b }
    func hash(into h: inout Hasher) { }
}
class Tiny: Key { }
func hashed<T: Hashable>(_ t: T) -> Int { t.hashValue }
func either<T: Hashable>(_ a: T, _ b: T) -> T { a }
func among<T: Hashable>(_ a: [T], _ b: T) -> Bool { a.contains(b) }
struct Wants<T: Hashable> { var value: T; init(_ v: T) { value = v } }
func composed(_ x: any Key & Named, _ k: Key, _ t: Tiny, _ o: (any Key & Named)?) -> Bool {
    _ = hashed(x); _ = either(x, k); _ = either(k, x); _ = either(x, x); _ = either(t, x)
    _ = [x: 1]; _ = [x: x]; _ = Set([x, k]); _ = Wants(x)
    if let o { _ = hashed(o) }
    switch k { case x: return true; default: break }
    return x == k && among([k], x) && among([x], k)
}

// MARK: Closures that decide a type together with what is around them

struct Kept<T> { var o: T?; init(_ x: T) { o = x } }
class Slots { var n = 1; subscript<T>(t: T, line: Int = #line, all: [T] = []) -> T { get { t } set { } } }
func paired<T>(_ f: @escaping (T, T) -> T?) -> (T, T) -> T? { f }
func passed<T, U>(_ t: T, _ f: (T) -> U) -> U { f(t) }
func together(_ i: Int, _ o: Int?, _ s: Slots?, _ k: Slots, _ l: [Key]) -> Int? {
    _ = paired { (a: Both, b) in b }; _ = paired { (a: Both, b: Both) in b }; _ = paired { (a: Both?, b: Both?) in b }
    let g: (Key?, Key?) -> Key?? = paired { (a: Key?, b: Key?) in b }
    _ = g(nil, nil)
    _ = passed(1.5) { x in [x, (1, i)] }; _ = passed(1) { x in [x, 2] }; _ = passed(i) { x in x + 1 }
    let f = [1, 2].map { [o] x in [3].map { [x, k = x + 1] z in (o ?? x) + z + k } }
    let h = [1, 2].map { x in [3].map { [x] z in let y = x + z; return y } }
    k["s"] += "t"
    let e: Int? = Kept({ [n = (o ?? i), weak s] y in n + y + (s?.n ?? 0) }).o?(1)
    _ = f; _ = h; _ = e
    return Kept({ [n = i, weak s] y in n + y + (s?.n ?? 0) }).o?((o ?? i))
}

// MARK: Which `nil` a chain, a `try?` and an `as?` give

// Where an optional of an optional is wanted. Upstream decides it by whether the type is
// known before the search begins: a variable's and a result's are, an argument's isn't.
class LinkBase { }; class Link: LinkBase { var p = 1; var o: Int? = 1; var c: Link { self }; var f: (Int) -> Int { { $0 } }; func g<T>(_ t: T) -> T { t }; var t: (Int, Int?) { (1, 1) }; var a: [Int] { [] } }
func gives() throws -> Int { 1 }
func givesMaybe() throws -> Int? { 1 }
func givesBack<T>(_ t: T) throws -> T { t }
func wrapped<T>(_ t: T) -> T? { t }
func nils1(_ c: Link?) { let r: Int?? = c?.p; _ = r }
func nils2(_ c: Link?) { let r: Int??? = c?.p; _ = r }
func nils3(_ c: Link?) { let r: Int?? = c?.o; _ = r }
func nils4(_ c: Link?) { let r: Any? = c?.p; _ = r }
func nils5(_ c: Link?) { let r: Any? = c?.o; _ = r }
func nils6(_ c: Link?) { let r: Any?? = c?.o; _ = r }
func nils7(_ c: Link?) { let r: LinkBase?? = c?.c; _ = r }
func nils8(_ c: Link?) { let r: Int?? = c?.g(1); _ = r }
func nils9(_ c: Link?) { let r: Int?? = c?.g(nil); _ = r }
func nils10(_ c: Link?) { let r: Any?? = c?.g(1); _ = r }
func nils11() { let r: Int?? = try? gives(); _ = r }
func nils12() { let r: Int?? = try? givesMaybe(); _ = r }
func nils13() { let r: Int?? = try? givesBack(1); _ = r }
func nils14() { let r: Int?? = try? givesBack(nil); _ = r }
func nils15() { let r: Any? = try? gives(); _ = r }
func nils16() { let r: Any?? = try? givesMaybe(); _ = r }
func nils17() { let r: Int?? = wrapped(1); _ = r }
func nils18() { let r: Any? = wrapped(1); _ = r }
func nils19(_ c: Link?) -> Int?? { return c?.p }
func nils20(_ c: Link?) -> Int?? { c?.p }
func nils21(_ c: Link?) { _ = c?.p as Int?? }
func nils22(_ c: Link?) { _ = c?.p as Any }
func nils23(_ c: Link?) { _ = c?.p as Any? }
func nils24() { _ = (try? gives()) as Int?? }
func nils25(_ c: Link?) { let r: (Int??, Int) = (c?.p, 1); _ = r }
func nils26(_ c: Link?) { var r: Int?? = nil; r = c?.p; _ = r }
func nils27(_ c: Link?, _ b: Bool) { let r: Int?? = b ? c?.p : nil; _ = r }
func nils28(_ c: Link?) { let f = { let r: Int?? = c?.p; _ = r }; f() }
func nils29(_ c: Link?) { let f: () -> Int?? = { c?.p }; _ = f }
func nils30(_ c: Link?) { let f: () -> Int?? = { let x = 1; _ = x; return c?.p }; _ = f }
func nils31(_ c: Link?, _ b: Bool) { let r: Int?? = if b { c?.p } else { nil }; _ = r }
func nils32(_ c: Link?) { let r: (Int, Int?)?? = c?.t; _ = r }
func nils33(_ c: Link?) { let r: [Any]?? = c?.a; _ = r }
func nils34(_ c: Link?) { let r: ((Int) -> Any)?? = c?.f; _ = r }
func nils35(_ c: Link?) { let r: Int?? = c?.c.c.p; _ = r; let s: Int?? = c?.a.first; _ = s }
func nils36(_ c: Link?) { let r: Double?? = try? givesBack(1); _ = r; let s: Double?? = c?.g(1); _ = s }
func nils37(_ c: Link?) { if let r: Int? = c?.p { _ = r }; if let r = c?.p { _ = r } }
func nils38(_ c: Link?) { guard let r: Int? = c?.p else { return }; _ = r }
func nils39(_ c: Link?, _ x: Int?? = (try? gives())) { }
struct Stored { var x: Int?? = try? gives(); lazy var y: Int?? = try? gives(); static let z: Any? = try? gives() }
func nils40(_ d: [String: Link]) { let r: Int?? = d["a"]?.p; _ = r; let s: Any?? = d["a"]?.c; _ = s }
func nils41(_ c: Link?) { let r: Any?? = c?.p; _ = r; let s: AnyObject?? = c?.c; _ = s }
func nils42(_ c: Link?) { switch c?.p { case 1: break; default: break }; for i in c?.a ?? [] { _ = i } }
func nils43<T>(_ c: Link?, _ t: T) { let r: T?? = c?.g(t); _ = r; let s: T?? = try? givesBack(t); _ = s }
func nils44(_ s: String) throws -> Int?? { return try? gives() }
func nils45(_ c: Link?) { let r: Int?? = c?.o!; _ = r; let s: Int?? = try? c?.p; _ = s }
func takes(_ i: Int??) { }
func takesAny(_ i: Any??) { }
func results1(_ c: Link?) -> [Int??] { return [c?.p, try? gives(), c?.o] }
func results2(_ a: Any) -> Int?? { return a as? Int }
func results3(_ a: Any) -> Int?? { a as? Int? }
func results4() throws -> Any?? { try? givesMaybe() }
func arguments(_ c: Link?, _ a: Any, _ l: Link) {
    takes(c?.p); takes(c?.o); takes(try? gives()); takes(try? givesMaybe()); takes(a as? Int); takes(a as? Int?); takes(try? givesBack(1)); takes(c?.g(1))
    takesAny(c?.p); takesAny(try? gives()); takesAny(a as? Int); takes(l.o); takes((c?.p)); takes(c?.c.o)
    let r: Int?? = a as? Int; let s: Int?? = a as? Int?; let t: Any?? = a as? Int; _ = r; _ = s; _ = t
    let u: [Int??] = [c?.p, try? gives(), a as? Int, a as? Int?, nil, 1, c?.o]; _ = u
    let v: [String: Int??] = ["a": c?.p, "b": try? gives(), "c": a as? Int]; _ = v
    let w: [Any??] = [c?.p, try? gives(), a as? Int]; _ = w
    var x: Int?? = try? c?.p; x = try? gives(); x = a as? Int; x = c?.p; _ = x
    let y: LinkBase?? = a as? Link; let z: LinkBase?? = l as? Link; _ = y; _ = z
}

// MARK: Which closure and which literal decides the elements' type

struct TwoInts { init(_ a: Int, _ b: Int) { } }
func literals1(_ f: @escaping () -> (), _ g: @escaping () -> Int) {
    _ = [{ }, { 1 }]; _ = [{ 1 }, { }]; _ = ["a": { }, "b": { 1 }]; _ = ["a": { 1 }, "b": { }]
    _ = [f, { 1 }]; _ = [{ 1 }, f]; _ = ["a": f, "b": { 1 }]; _ = [{ }, g]
    _ = [{ }, { "a" }]; _ = [{ 1 }, { "a" }]; _ = [{ }, { 1 }, { "a" }]; let x = [{ }, { 1 }]; _ = x
    _ = [g, g].map { $0 }; _ = [{ }, { 1 }].count
}
func literals2(_ o: Int??, _ i: Int?) { _ = [{ 1 }, o]; _ = [o, { 1 }]; _ = ["a": { 1 }, "b": o]; _ = [{ 1 }, i]; _ = [{ 1 }, TwoInts.init]; _ = [TwoInts.init, { 1 }] }
func literals3(_ c: Link, _ b: LinkBase, _ i: Int?, _ s: TwoInts) {
    _ = [[c], [1, 2]]; _ = [[c, b], [1, 2]]; _ = [[c], [i, 1]]; _ = [[c], [c, s]]; _ = [[c, b], [c, s]]
    _ = [["a": c], ["a": 1]]; _ = [[[c]], [[1]]]; _ = [[1], [i]]; _ = [[1], [2.5]]; _ = [[c], []]; _ = [[], [c]]; _ = ["a": [c], "b": [1]]
}
func literals4(_ i: Int) { _ = passed({ }) { x in [x, { 1 }] }; _ = passed({ i }) { x in [x, { }] }; _ = passed([i]) { x in [x, ["a"]] } }
