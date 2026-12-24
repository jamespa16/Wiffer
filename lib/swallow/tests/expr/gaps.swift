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

// MARK: What becomes an `AnyObject` is cast as a whole

class Boxed { }
struct Unboxed { var a = 1 }
func boxes1(_ s: String?, _ k: Boxed?, _ i: Int?, _ a: Any?) { _ = s as? AnyObject; _ = k as? AnyObject; _ = a as? AnyObject; _ = i as? Boxed; _ = a as? Boxed }
func boxes2(_ a: Any?, _ kk: Boxed??) { _ = a as? AnyObject?; _ = kk as? AnyObject; _ = a is AnyObject; if case let x as AnyObject = a { _ = x } }
func boxes3(_ a: Any?, _ kk: Boxed??) { _ = a as! AnyObject; _ = kk as! AnyObject? }
func boxes4(_ t: [Unboxed]?, _ k: [Boxed]?, _ d: [Int: Unboxed]?, _ x: Any) { _ = t as? [AnyObject]; _ = t as? [AnyObject]?; _ = d as? [Int: AnyObject]; _ = d as? [Int: AnyObject]?; _ = x as? AnyObject; _ = x as! AnyObject; _ = k as? [AnyObject] }
func boxes5(_ t: [Unboxed], _ d: [Int: Unboxed], _ o: [Unboxed?]) { _ = t as? [AnyObject]; _ = t as! [AnyObject]; _ = t is [AnyObject]; _ = d as? [Int: AnyObject]; _ = d is [Int: AnyObject]; _ = o as? [AnyObject]; _ = [t] as? [[AnyObject]] }
func boxes6<T>(_ t: T, _ u: T?) { _ = t as? AnyObject; _ = u as? AnyObject; _ = u is AnyObject; _ = u is AnyObject? }
func pointers(_ s: String?, _ t: String) { _ = s as? UnsafePointer<Int>?; _ = t as? UnsafePointer<UInt8>; _ = [t] as? UnsafePointer<String> }

// MARK: C functions beside Swift's

func conventions1(_ c: @escaping @convention(c) (Int) -> Int, _ b: Bool) {
    _ = [c, { (x: Int) -> Int in x }]; _ = [{ (x: Int) -> Int in x }, c]; _ = ["a": c, "b": { (x: Int) -> Int in x }]; _ = ["a": { (x: Int) -> Int in x }, "b": c]
    let r: (Int) -> Int = b ? c : c; let s: (Int) throws -> Int = b ? c : c; let t: ((Int) -> Int)? = b ? c : c; _ = r; _ = s; _ = t; _ = passed(c) { x in [x, { (x: Int) -> Int in x }] }
}

// MARK: The more special of two existentials

protocol Emits<E> { associatedtype E; var e: E { get } }
protocol Plain { }
func special1(_ b: Bool, _ w: any Emits<Int>, _ p: any Plain.Type) { let r: any Emits = b ? w : w; _ = r; let s: Any.Type = b ? p : p; _ = s }
func conventions2(_ c: @escaping @convention(c) (Int) -> Int) { _ = firstOrNot({ (x: Int) -> Int in x }, c); _ = firstOrNot(c, { (x: Int) -> Int in x }) }
func firstOrNot<T>(_ x: T?, _ y: T) -> T { y }

// MARK: What a capture list throws comes out of the call around the closure

func gives(_ x: Int) throws -> Int { x }
func again(_ x: @autoclosure () throws -> Int) rethrows -> Int { try x() }
func calling(_ x: () throws -> Int) rethrows -> Int { try x() }
func lists1(_ i: Int) throws -> Int { try again({ [n = try gives(i)] in n }()) }
func lists2(_ i: Int) throws -> Int { try calling { [n = try gives(i)] in n } }
func lists3(_ i: Int) -> Int { again({ [n = i] in n }()) + calling { [n = i] in n } }
func lists4(_ i: Int) throws -> Int { try calling { let f = { [n = try gives(i)] in n }; return f() } }

// MARK: `.self` in a chain

func chains1(_ c: Linked?) { let r = c?.self.up; _ = r; let q = c?.up.self; _ = q; let p = (c?.up).self; _ = p }
func chains3(_ c: Linked?) { c?.self.up = nil; c?.up?.self.up = c }
func chains2(_ c: Linked?) { let r = c?.self.number(); _ = r; let q = c?.up?.self.number(); _ = q }
final class Linked { var up: Linked?; func number() -> Int { 1 } }

// MARK: `.self` of a place is the place

final class PlaceK { var up: PlaceK?; var n = 0; func m() -> PlaceK { self } }
struct PlaceP { var a = 1; mutating func placet() { } }
func placet<T>(_ x: T) -> T { x }
func placeb1(_ k: PlaceK) { var v = 1; _ = v.self; v.self = 2; v.self += 1; _ = v.self + 1; _ = placet(v.self); let r = v.self; _ = r }
func placeb2(_ k: PlaceK) { _ = k.n.self; k.n.self = 3; _ = k.up.self; _ = k.up.self?.n; _ = k.up!.self.n; _ = (k.n.self) }
func placeb3(_ k: PlaceK?) { _ = k?.up.self; _ = k?.n.self; _ = k?.m().self; _ = k!.up.self; k?.n.self = 2; _ = k?.up.self?.n }
func placeb4(_ p: inout PlaceP, _ a: [PlaceP]) { _ = p.a.self; p.self.a = 2; p.self.placet(); _ = a[0].self; _ = a[0].self.a; var a = a; a[0].self.a = 3; a[0].a.self = 3; _ = a[0].self; _ = a[0].a.self + 1 }
func placeb5(_ p: inout PlaceP, _ b: Bool) { _ = b ? p.a.self : 1; _ = [p.a.self]; _ = p.self; let q: Int? = p.a.self; _ = q; _ = p.a.self as Int?; _ = "\(p.a.self)"; placeb6(&p.a.self) }
func placeb6(_ i: inout Int) { if i.self == 1 { }; switch i.self { case 1: break; default: break }; for _ in 0..<i.self { }; while i.self > 1 { }; return () }
func placeb7(_ k: PlaceK) { var v = 1, w = 2; _ = (v, w).self; (v, w) = (w, v); _ = (v.self, w.self); let r: (Int, Int?) = (v, w).self; _ = r; v = w.self; w = v }
struct PlaceQ { var p = PlaceP(); let c = 1; init() { self.p.self.a = 2; self.self.p = PlaceP() }; mutating func m() { self.self.p = PlaceP(); self.self = PlaceQ(); p.self = PlaceP() } }
func placeb8() { var v = 1, w = 2; let r: (Int, Int?) = (v, w).self; _ = r; (v, w) = (w, v).self; _ = (v, w).self.0; _ = (((v, w).self, 1).self); _ = ((v, w)).self }

// MARK: Which closures have the thrown type that is wanted

enum ThrownF: Error { case a }
func thrownth(_ i: Int) throws(ThrownF) -> Int { i }
func throwna1(_ u: Int) -> (Int) throws(ThrownF) -> Int { return { p2 in u } }
func throwna2(_ u: Int) { let g: (Int) throws(ThrownF) -> Int = { p2 in u }; _ = g }
func throwna3(_ u: Int) -> (Int) -> (Int) throws(ThrownF) -> Int { return { (p1: Int) -> (Int) throws(ThrownF) -> Int in { p2 in u } } }
func throwna4(_ u: Int) -> (Int) -> (Int) throws(ThrownF) -> Int { return { (p1: Int) -> (Int) throws(ThrownF) -> Int in return { p2 in u } } }
func throwna5(_ u: Int) -> (Int) -> (Int) throws(ThrownF) -> Int { return { (p1: Int) -> (Int) throws(ThrownF) -> Int in { (p2: Int) -> Int in u } } }
func throwna6(_ u: Int) -> (Int) -> (Int) throws(ThrownF) -> Int { return { p1 in { p2 in u } } }
func throwna7(_ u: Int) { let g = { (p1: Int) -> (Int) throws(ThrownF) -> Int in { p2 in u } }; _ = g }
func throwna8(_ u: Int) -> (Int) throws(ThrownF) -> (Int) throws(ThrownF) -> Int { return { p1 in { p2 in u } } }
func throwna9(_ u: Int) { let g = { (p1: Int) -> Int in let h: (Int) throws(ThrownF) -> Int = { p2 in u }; _ = h; return 1 }; _ = g }
func thrownb1(_ u: Int) { let g = { (p1: Int) -> (Int) throws(ThrownF) -> Int in _ = p1; return { p2 in u } }; _ = g }
func thrownb2(_ u: Int) -> (Int) throws(ThrownF) -> Int { ({ p2 in u }) }
func thrownb3(_ u: Int, _ b: Bool) -> (Int) throws(ThrownF) -> Int { return b ? { p2 in u } : { p2 in 2 } }
func thrownb4(_ u: Int) { var g: (Int) throws(ThrownF) -> Int; g = { p2 in u }; _ = g }
func thrownb5(_ u: Int) -> ((Int) throws(ThrownF) -> Int)? { return { p2 in u } }
func thrownb6(_ u: Int) { let g = { p2 in u } as (Int) throws(ThrownF) -> Int; _ = g }
func thrownb7(_ u: Int, _ b: Bool) -> (Int) throws(ThrownF) -> Int { if b { { p2 in u } } else { { p2 in 1 } } }
func thrownb8(_ u: Int, _ b: Bool) { let g: (Int) throws(ThrownF) -> Int = if b { { p2 in u } } else { { p2 in 1 } }; _ = g }
func thrownc1(_ u: Int) { func h() -> (Int) throws(ThrownF) -> Int { { p2 in u } }; _ = h; let k = { func h() -> (Int) throws(ThrownF) -> Int { { p2 in u } }; _ = h }; _ = k }
func thrownc2(_ u: Int) -> (Int) throws(ThrownF) -> Int { return { p2 throws(ThrownF) in try thrownth(u) } }
func thrownc3(_ u: Int) -> (Int) throws(ThrownF) -> Int { return { p2 in try thrownth(u) } }
struct ThrownT { var g: (Int) throws(ThrownF) -> Int = { p2 in 1 }; var h: (Int) throws(ThrownF) -> Int { { p2 in 1 } }; lazy var l: (Int) throws(ThrownF) -> Int = { p2 in 1 } }
func thrownc4(_ g: (Int) throws(ThrownF) -> Int = { p2 in 1 }) { }
func thrownc5(_ u: Int) { let g = { (p1: Int) -> (Int) throws(ThrownF) -> Int in let q = 1; if p1 == q { return { p2 in u } }; return { p2 in q } }; _ = g }

// MARK: Local functions hide those further out

func hidingc4(_ u: Int) { func h() -> Int { 1 }; _ = h; let k = { func h() -> Int { 2 }; _ = h }; _ = k }
func hidingc5(_ u: Int) { func h() -> Int { u }; _ = h; let k = { func h() -> Int { u }; _ = h }; _ = k }
func hiding2c4(_ u: Int) { func h() -> Int { 1 }; let k = { func h() -> Int { 2 }; _ = h }; _ = k }
func hiding2c5(_ u: Int) { func h() -> Int { 1 }; do { func h() -> Int { 2 }; _ = h }; _ = h }
func hiding2c6(_ u: Int) { func h() -> Int { 1 }; let k = { func h() -> Int { 2 }; return h() }; _ = k }
func hiding2c7(_ u: Int) { let h = 1; let k = { func h() -> Int { 2 }; _ = h }; _ = k }
func hiding2c8(_ u: Int) { func h() -> Int { 1 }; func g() { func h() -> Int { 2 }; _ = h }; _ = h }
func hiding2c9(_ u: Int) { func h() -> Int { 1 }; let k = { let h = 1; _ = h }; _ = k }

// MARK: `.self` everywhere else

enum SameX: Error { case a }
func samet1() throws -> Int { 1 }
func samet2(_ i: Int) throws -> Int { i }
func sameok(_ i: Int) -> Int { i }
func samerr(_ f: (Int) throws -> Int) rethrows -> Int { try f(1) }
func samer2(_ f: (Int) throws -> Int) rethrows -> Int { try f.self(1) }
func samer3(_ f: (Int) throws -> Int) rethrows -> Int { try samerr(f.self) }
func sameu1() { _ = samerr(sameok.self); _ = samerr { $0 }; _ = samerr({ $0 }.self); _ = try? samet1.self(); _ = (sameok.self)(1); _ = sameok.self(1) }
func sameu2() throws { _ = try samerr(samet2.self); _ = try samet2.self(1) }
struct SameV { var a = 1; let b: Int; var c: Int { didSet { self.self.c = 3; a.self = 2 } }; init() { self.b = 1; self.self.c = 2; self.c.self = 3 }; init(x: Int) { self.self = SameV() }
 mutating func m() { let g = { [self] in self.self.a }; _ = g; self.self.a += 1; withUnsafePointer(to: &self.a.self) { _ in }; withUnsafePointer(to: &self.self.a) { _ in } } }
class SameK { var n = 1; let l: Int; lazy var z = 3; init() { self.l = 1; self.self.n = 2 }
 convenience init(q: Int) { self.init(); self.self.n = 3 }
 deinit { self.self.n = 2 }
 func m() { self.self.n = 1; self.self.z = 2; let g = { self.self.n }; _ = g; let h = { [weak self] in self.self?.n }; _ = h; n.self += 1 } }
class SameL: SameK { override init() { super.init(); self.self.n = 1 }; override func m() { super.m(); self.self.m(); super.n = 2 } }
func sames1(_ k: SameK, _ a: inout [Int]) { a.self.append(1); a[0].self += 1; swap(&a.self[0], &a.self[1]); k.self.self.n = 2; let i = 0; a[i.self].self = 3; k.n.self.self = 4; a.self[0].self = 1 }
func sames2(_ o: Int?) { if let p = o.self { _ = p }; guard let q = (o.self) else { return }; _ = q; switch o.self { case .some(let r): _ = r; case nil: break } }
func sames3() { let f = sameok(_:).self; _ = f(1); let k = SameK.self.self; _ = k; _ = SameK.self.init(); _ = Int.self.self; _ = 1.self; _ = "a".self; let e: SameX = .a.self; _ = e; _ = [1].self; _ = [1: 2].self; _ = { 1 }.self() }
func sames4<T>(_ t: T, _ u: T.Type) -> T.Type { _ = t.self; _ = u.self; return T.self.self }
func sames5(_ i: Int) -> Int { var v = i; v.self += 1; let w = v.self &+ v.self; return -w.self }
struct Maybe { init?(_ b: Bool) { nil }; init!(_ a: Int) { nil }; init?(c: Int) { if c > 1 { return nil } } }

extension String.StringInterpolation { mutating func appendInterpolation(gap x: UInt32, _ w: Int) { let s = String(x); appendLiteral(String(repeating: "0", count: Swift.max(0, w - s.count)) + s) } }
func padded(_ u: UInt32) -> String { "\(gap: u, 2)-\(u)" }

// MARK: Existentials with arguments

protocol Conv<From, To> { associatedtype From; associatedtype To; func go(_ f: From) -> To }
protocol ConvMore<From>: Conv { }
protocol ConvTo<To>: AnyObject { associatedtype To; var out: To { get } }
class ConvK<T> { }
final class ConvL<T>: ConvK<T>, Conv, ConvTo { let v: T; init(_ v: T) { self.v = v }; var out: T { v }; func go(_ x: Int) -> T { v } }
struct ConvFn<A, B>: Conv { let f: (A) -> B; func go(_ x: A) -> B { f(x) } }
extension Conv { func erase() -> any Conv<From, To> { self } }
func conva1<T>(_ c: any Conv<Int, T>) { }
func conva2() { conva1(ConvFn { -$0 }.erase()); let c: any Conv<Int, Int> = ConvFn { -$0 }.erase(); _ = c; let d: any Conv<Int, Int> = ConvFn { $0 }.erase(); _ = d }
func conva3() { let c: [any Conv<Int, Int>] = [ConvFn { $0 * 2 }, ConvFn { -$0 }.erase()]; _ = c; let d: any Conv<Int, Int> = ConvFn { -$0 }; _ = d }
func conva4(_ x: any Collection<Int>) { let c: any Sequence<Int> = x; _ = c; let d: any Sequence = x; _ = d; let e: (any Collection)? = x; _ = e }
func conva5(_ x: any Conv<Int, Int>) { let c: any Conv = x; _ = c; let d: Any = x; _ = d; let e: (any Conv)? = x; _ = e; let f: (any Conv<Int, Int>)? = x; _ = f }
func conva6(_ x: [any Conv<Int, Int>], _ y: [String: any Conv<Int, Int>]) { let c: [any Conv] = x; _ = c; let d: [String: any Conv] = y; _ = d }
func conva7(_ x: any Conv<Int, Int>.Type, _ y: ConvL<Int>.Type) { let c: any Conv.Type = x; _ = c; let d: any Conv<Int, Int>.Type = y; _ = d; let e: any (Conv<Int, Int> & ConvTo<Int>).Type = y; _ = e }
func conva8(_ b: Bool, _ x: any Conv<Int, Int>, _ y: any Conv<Int, String>) { let c: any Conv = b ? x : y; _ = c; let a: [any Conv] = [x, y]; _ = a }
func conva9(_ x: any ConvK<Int> & Conv<Int, Int>) { let c: any Conv<Int, Int> = x; _ = c; let e: ConvK<Int> = x; _ = e }
func convb1(_ f: @escaping (any Conv) -> Void) { let c: (any Conv<Int, Int>) -> Void = f; _ = c }
func convb2(_ x: any ConvTo<Int> & Conv<Int, Int>, _ y: ConvL<Int>) { let a: any Conv<Int, Int> & ConvTo<Int> = x; _ = a; let c: any ConvTo<Int> = x; _ = c; let d: any ConvTo<Int> & Conv<Int, Int> = y; _ = (d, a); _ = [x, a, d] }
func convb3(_ x: Any) { _ = x as? (any Conv).Type; _ = x is (any Conv<Int, Int>).Type }
// What `error` is in a `catch`.
enum CtaE2: Error { case a }
enum CtaE3: Error { case a }
func ctah(_ x: CtaE2) { do { throw x } catch { let a = error; _ = a } }
func ctah2(_ x: CtaE2) { do { throw CtaE2.a } catch { let a = error; _ = a } }
func ctah3(_ x: CtaE2) { do { throw x as any Error } catch { let a = error; _ = a } }
func ctah4() throws(CtaE2) { do { throw CtaE2.a } catch { throw CtaE2.a } }
func ctah6() throws(CtaE2) { do throws(CtaE2) { throw .a } catch { throw error } }
func ctag1(_ f: () throws(CtaE2) -> Void) throws(CtaE2) { do { try f() } catch { throw error } }
func ctac1() { let c = { do { throw CtaE2.a } catch { let a = error; _ = a } }; _ = c }
func ctac2() { let c = { throw CtaE2.a }; _ = c }
func ctac3() throws { let c = { () throws(CtaE2) in throw .a }; do { try c() } catch { let a = error; _ = a } }
func ctbd(_ f: () -> Int) { do { try f() } catch { let a = error; _ = a } }
func ctbe(_ f: () -> Int) { do { _ = f() } catch { let a = error; _ = a } }
enum CtbE2: Error { case a }
func ctbh(_ x: CtbE2) { do { throw x } catch { let a = error; _ = a } }
func ctbi(_ x: CtbE2) { do { throw x } catch CtbE2.a { } catch { let a = error; _ = a } }
func ctbj(_ x: CtbE2) { do { throw x } catch is CtbE2 { } catch { let a = error; _ = a } }
func ctbl(_ x: CtbE2) { do { do { throw x } catch { let a = error; _ = a } } }
func ctbm(_ x: CtbE2) throws { do { throw x } catch let e as CtbE2 where e.a { _ = e } }
extension CtbE2 { var a: Bool { true } }
func ctbn(_ x: CtbE2, _ f: () throws -> Int) { do { _ = try f(); throw x } catch { let a = error; _ = a } }
func ctbo(_ x: CtbE2) { do { throw CtbE2.a } catch { let a = error; _ = a } }
func ctbp(_ x: CtbE2, _ f: () throws(CtbE2) -> Int) { do { _ = try f() } catch { let a = error; _ = a } }
func ctbq(_ x: CtbE2, _ f: () throws(CtbE2) -> Int) { do { _ = try f(); throw x } catch { let a = error; _ = a } }
func ctbr(_ x: CtbE2) { do { } catch { let a = error; _ = a } }
func ctbs(_ x: CtbE2, _ f: () throws(CtbE2) -> Int) { do { _ = try f() } catch let a { _ = a } }
func ctbt(_ x: CtbE2, _ f: () throws(CtbE2) -> Int) { do { _ = try f() } catch let a as CtbE2 { _ = a } }
func ctbu(_ x: Never, _ f: () throws(CtbE2) -> Int) { do { throw x } catch { let a = error; _ = a } }
func ctbv(_ x: Never, _ f: () throws(Never) -> Int) { do { try f() } catch { let a = error; _ = a } }
func lbv1(_ xs: [(a: Int, b: Int)]) { for case let (a: p, q) in xs { _ = (p, q) } }
func lbv2(_ xs: [(Int, String)]) { for case let (b: p, a: q) in xs { _ = (p, q) } }
func lbv3(_ xs: [(Int, Int)]) { for (b: p, a: q) in xs { _ = (p, q) } }
func lbv4(_ x: (Int, Int)) { let (x: p, y: q) = x; _ = (p, q) }
func lbv5(_ x: (Int, Int)) { if case let (x: p, y: q) = x { _ = (p, q) } }
func lbv6(_ x: (a: Int, b: Int)) { switch x { case let (a: p, q): _ = (p, q) } }
func lbv7(_ x: [(a: Int, (c: Int, d: Int))]) { for (a: p, (c: q, d: r)) in x { _ = (p, q, r) } }
func lbv8(_ x: (a: Int, (c: Int, d: Int))) { if case let (p, (c: q, r)) = x { _ = (p, q, r) } }
func lbv9(_ xs: [(a: Int, b: Int)?]) { for case let (a: p, b: q)? in xs { _ = (p, q) } }
func tv1<T>(_ f: () -> ((), T)) { f(); _ = f }
func tv2<T>(_ f: () -> (T, T)) { f(); _ = f }
func tv3() { tv1({ ((), ()) }); tv2({ ((), ()) }); tv2 { (1, 2) }; tv1 { ((), 1) }; let a = (); let b = ((), 1); let c: () -> () = { () }; _ = (a, b, c); _ = [()]; _ = (() -> ()).self }
// A member of a tuple made in place.
struct TupS { var s = ""; var a = [1]; var i: Int { get { 1 } set { } } }
final class TupC { var n = 1 }
func tupb3(_ p: TupS, _ q: TupC) { var s = p; let x = (s, q).0.s; s = p; _ = x }
func tupb4(_ p: TupS, _ q: TupC, _ i: Int) { var s = p; let x = (s, q).0.a[i]; let y = (s.a, q).0[i]; s = p; _ = (x, y) }
func tupb5(_ p: TupS, _ q: TupC, _ i: Int) { var s = p; let x = ((s, q), 1).0.0.i; let y = (a: s, q).a.a.count; s = p; _ = (x, y); print((s, 1).0.a[0]); (s, q).1.n = 1 }
func tupb6(_ p: TupS, _ q: TupC, _ i: Int) { var s = Optional(p); let x = (s, q).0?.a[i]; let y = (s!, q).0.s; let z = [s, s][0]?.s; s = p; _ = (x, y, z) }
func tupb7(_ p: TupS, _ q: TupC, _ i: Int) { var s = p; let x = (s, q).0[keyPath: \.s]; let y = (s).s; let z = (s, q).0.self.s; s = p; _ = (x, y, z) }
