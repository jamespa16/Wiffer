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
extension Link { var up: Link? { nil }; func maybe<U>(_ f: () -> U) -> U? { f() }; static var one: Link? { nil } }
func chain0(_ c: Link?) { let r: Int?? = c?.up.map { $0.p }; _ = r; let s: Int??? = c?.up?.up.map { $0.p }; _ = s }
func chain1(_ c: Link?) { let r: Double?? = c?.maybe { 1 }; _ = r; let s: Any?? = c?.maybe { 1 }; _ = s }
func chain2(_ c: Link?) -> Int?? { c?.up.flatMap { $0.o } }
func chain3(_ c: Link?) { let r: Link?? = .one?.up; _ = r; let s: Link?? = .one?.c; _ = s }
func chain4(_ c: Link?) { let f = { () -> Int?? in c?.up.map { $0.p } }; _ = f; let r: Int?? = (c?.up.map { $0.p }); _ = r }
func chain5(_ c: Link?) { var r: Int?? = nil; r = c?.up.map { $0.p }; r = [c?.up.map { $0.p }][0]; _ = r }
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

// MARK: Found with random programs

func iw3_a1(_ b: Bool, _ r: Int?) { if let y = if b { r } else { r } { _ = y } }
func iw3_a2(_ b: Bool, _ r: Int?) { if let y = if b { r } else { nil } { _ = y } }
func iw3_a4(_ b: Bool, _ r: Int?) { if let y = b ? r : nil { _ = y } }
func iw3_a6(_ b: Bool, _ r: Int?) { if let y: Int = if b { nil } else { r } { _ = y } }
func iw3_a7(_ b: Bool, _ r: Int?) { if let y = if b { 1 } else { nil } { _ = y } }
func iw3_a8(_ b: Bool, _ r: Int?) { guard let y = switch b { case true: r; case false: nil } else { return }; _ = y }
func iw3_a9(_ b: Bool, _ r: Int??) { if let y = if b { r } else { nil } { _ = y } }
func iw3_b1(_ b: Bool, _ r: Int?) { if let y = if b { r } else { 1 } { _ = y } }
func iw3_b2(_ b: Bool, _ r: Int?, _ s: String?) { if let y = if b { if b { r } else { nil } } else { nil } { _ = y } }
func iw3_b3(_ b: Bool, _ r: [Int]?) { if case let y? = if b { r } else { nil } { _ = y } }
func iw3_b5(_ b: Bool, _ r: [Int]?) { if let y = { if b { r } else { nil } }() { _ = y } }
func iw3_b6(_ b: Bool, _ r: Int) { if let y = if b { r } else { Int("1") } { _ = y } }
func iw3_b7(_ b: Bool, _ r: Int?) { while let y = if b { r } else { nil } { _ = y } }

enum Iw4EE { case a(Int), b }
func iw4_a1(_ r: Int?) { if case let y? = r { _ = y } }
func iw4_a3(_ r: Int?) { if case let y?? = r { _ = y } }
func iw4_a4(_ r: Int??) { if case let y? = r { _ = y } }
func iw4_a5(_ r: Int??) { if case let y?? = r { _ = y } }
func iw4_a6(_ r: (Int, Int)?) { if case let (a, b)? = r { _ = a + b } }
func iw4_a7(_ r: (x: Int, y: Int)?) { if case let (a, b)? = r { _ = a + b } }
func iw4_a8(_ r: (x: Int, y: Int)?) { if case let (x: a, y: b)? = r { _ = a + b } }
func iw4_a9(_ r: Iw4EE?) { if case .a(let a)? = r { _ = a } }
func iw4_b1(_ r: Int?) { if case 5? = r { } }
func iw4_b2(_ r: Int?) { if case _? = r { } }
func iw4_b3(_ b: Bool, _ r: [Int]?) { if case let y? = if b { r } else { nil } { _ = y } }
func iw4_b4(_ b: Bool, _ r: [Int]?) { if case let y? = b ? r : nil { _ = y } }
func iw4_b5(_ r: [Int?]) { for case let y? in r { _ = y } }
func iw4_b6(_ r: Any?) { if case let y as Int? = r { _ = y } }
func iw4_b7(_ r: [Int: String]) { while case let y? = r[0]?.count { _ = y } }
func iw4_b8(_ r: String) { guard case let y? = Int(r) else { return }; _ = y }
func iw4_b9(_ r: [Any]) { if case let y? = r.first as? Int { _ = y } }
func iw4_c1(_ r: Int?) { if case let y? = r.map({ $0 + 1 }) { _ = y } }
func iw4_c2(_ r: Int?) { if case let y? = try? { r }() { _ = y } }
func iw4_c3() { if case let y? = [1, 2].first { _ = y } }
func iw4_c4() { if case (let y)? = "a".first { _ = y } }
func iw4_c5(_ r: Int?) { if case .some(let y) = r { _ = y } }
func iw4_c6(_ r: (Int?, Int)) { if case (let y?, 3) = r { _ = y } }
func iw4_c7(_ r: Int?) { if case let y? = r, y > 3 { _ = y } }
func iw4_c8(_ r: (Int, (Int, Int)?)) { if case let (a, (b, c)?) = r { _ = a + b + c } }
func iw4_c9(_ r: ((Int, (Int, Int)))?) { if case let (a, (b, c))? = r { _ = a + b + c } }

protocol CmzP { }
class CmzA { init() { } }
final class CmzC: CmzA, CmzP { }
func cmz_tg<T>(_ t: T) throws -> T { t }
func cmz_b(_ cmz_b: Bool, _ c: CmzC, _ oc: CmzC?) { let r: [any CmzP] = [oc, c].compactMap { $0 }; _ = r }
func cmz_d(_ cmz_b: Bool, _ c: CmzC, _ oc: CmzC?) { let r: [any CmzP] = [try? cmz_tg(c), c].compactMap { $0 }; _ = r }
func cmz_e(_ cmz_b: Bool, _ c: CmzC, _ oc: CmzC?) { let r: [any CmzP] = [oc, cmz_b ? c : .init()].compactMap { $0 }; _ = r }
func cmz_f(_ cmz_b: Bool, _ c: CmzC, _ oc: CmzC?) { let r: [any CmzP] = [oc, cmz_b ? c : c].compactMap { $0 }; _ = r }
func cmz_i(_ cmz_b: Bool, _ c: CmzC, _ oc: CmzC?) { let r: [Any] = [try? cmz_tg(c), cmz_b ? c : oc].compactMap { $0 }; _ = r }

class CmxA { init() { } }
final class CmxC: CmxA { }
func cmx_q<T>(_ x: T, _ y: T) -> T { x }
func cmx_a(_ c: CmxC) { let r = [nil, .init()].compactMap { $0 } + [c]; _ = r }
func cmx_b(_ c: CmxC) { let r = [nil, .init()].compactMap { $0 } + [cmx_q(CmxC(), .init())]; _ = r }
func cmx_d(_ c: CmxC) { let r: [CmxC] = [nil, .init()].compactMap { $0 }; _ = r }
func cmx_e(_ c: CmxC) { let r = ([nil, .init()].compactMap { $0 } + [c]) as? Int; _ = r }
func cmx_f(_ c: CmxC) { let r = [nil, c].compactMap { $0 } + [c]; _ = r }
func cmx_g(_ c: CmxC?) { let r = [nil, c].compactMap { $0 } + [cmx_q(CmxC(), .init())]; _ = r }

func fmx_a(_ i: Int, _ oi: Int?) { let r: [Int?] = Array(0..<1).flatMap { [$0, oi ?? i] }; _ = r }
func fmx_b(_ i: Int, _ oi: Int?) { let r: [Int?] = Array([1]).flatMap { [$0, oi ?? i] }; _ = r }
func fmx_c(_ i: Int, _ oi: Int?) { let r: [Int?] = Array(0..<1).flatMap { [$0, i + 1] }; _ = r }
func fmx_d(_ i: Int, _ oi: Int?) { let r: [Int?] = Array(0..<i).flatMap { [$0, oi ?? i] }; _ = r }
func fmx_e(_ i: Int, _ oi: Int?) { let r: [Int?] = Array(0..<1).map { oi ?? $0 }; _ = r }
func fmx_f(_ i: Int, _ oi: Int?) { let r: [Int?] = Array(0..<1).flatMap { [oi ?? $0] }; _ = r }
func fmx_g(_ i: Int, _ oi: Int?) { let r: [Int?] = Array(0..<1).flatMap { [$0, oi!] }; _ = r }

func fmy_th0() throws -> Int { 1 }
func fmy_a(_ i: Int, _ oi: Int?) { let r: [Int?] = Array(0..<1).flatMap { [$0, (try? fmy_th0()) ?? i] }; _ = r }
func fmy_b(_ i: Int, _ oi: Int?) { let r: [Int?] = Array(0..<1).flatMap { [$0, (oi) ?? i] }; _ = r }
func fmy_c(_ i: Int, _ oi: Int?) { let r: [Int?] = Array(0..<1).flatMap { [$0, oi ?? i, i] }; _ = r }
func fmy_d(_ i: Int, _ oi: Int?) { let r: [Int?] = [i].flatMap { [$0, (try? fmy_th0()) ?? i] }; _ = r }
func fmy_e(_ i: Int, _ oi: Int?) { let r = [i].flatMap { [$0, (try? fmy_th0()) ?? i] }; _ = r }
func fmy_f(_ i: Int, _ oi: Int?) { let r: [Int?] = Array(0..<1).map { fmy_q($0, (try? fmy_th0()) ?? i) }; _ = r }
func fmy_q<T>(_ x: T, _ y: T) -> T { x }

protocol Ex1Conv<From, To> { associatedtype From; associatedtype To; func go(_ f: From) -> To }
struct Ex1Fn<A, B>: Ex1Conv { let f: (A) -> B; func go(_ x: A) -> B { f(x) } }
extension Ex1Conv { func erase() -> any Ex1Conv<From, To> { self } }
func ex1_run<F, T>(_ c: any Ex1Conv<F, T>, _ x: F) -> T { c.go(x) }
func ex1_r1<T>(_ c: any Ex1Conv<Int, T>) { }
func ex1_t1() { ex1_r1(Ex1Fn { -$0 }.erase()) }
func ex1_t2() { let c: any Ex1Conv<Int, Int> = Ex1Fn { -$0 }.erase(); _ = c }
func ex1_t3() { let c: any Ex1Conv<Int, Int> = Ex1Fn { $0 }.erase(); _ = c }
func ex1_t4() { let c: [any Ex1Conv<Int, Int>] = [Ex1Fn { $0 * 2 }, Ex1Fn { -$0 }.erase()]; _ = c }
func ex1_t5() { let c: any Ex1Conv<Int, Int> = Ex1Fn { -$0 }; _ = c }

protocol Cm2P { }
class Cm2A { }
func cm2_a(_ x: (any Cm2A & Cm2P).Type, _ y: any Cm2A & Cm2P) { let t = x; _ = t; _ = [t]; let f: (any (Cm2A & Cm2P).Type) -> Void = { _ in }; _ = f; let o: (any (Cm2A & Cm2P).Type)? = nil; _ = o; let q: (any Cm2A & Cm2P)? = y; _ = q }

class NnC { init() {} }
func nn_a(_ oc: NnC?) { let r: Any = oc ?? .none; _ = r }
func nn_b(_ oc: NnC?) { let r: Any = oc ?? nil; _ = r }
func nn_c(_ oc: Int?) { let r: Any = oc ?? .none; _ = r }
func nn_d(_ oc: Int?) { let r = oc ?? .none; _ = r }
func nn_e(_ oc: NnC?) { let r = oc ?? .none; _ = r }
func nn_f(_ oc: NnC?) { let r: Any? = oc ?? .none; _ = r }
func nn_g(_ oc: NnC?) { let r: AnyObject? = oc ?? .none; _ = r }
func nn_h(_ oc: NnC?) -> Any { oc ?? .none }
struct NnS { static var none: NnS { NnS() } }
func nn_i(_ oc: NnS?) { let r: Any = oc ?? .none; _ = r }

protocol Nn2P { }
class Nn2C: Nn2P { init() {} }
extension Optional: Nn2P where Wrapped: Nn2P { }
class Nn2D { }
func nn2_a1(_ oc: Nn2C?) { let r: any Nn2P = oc ?? .none; _ = r }
func nn2_a2(_ oc: Nn2C?) { let r: any Nn2P = oc ?? nil; _ = r }
func nn2_a3(_ oc: Int?) { let r: Any = oc ?? nil; _ = r }
func nn2_a4(_ oc: Int?) { let r: any ExpressibleByNilLiteral = oc ?? nil; _ = r }
func nn2_a5(_ oc: Int?) { let r: any Equatable = oc ?? nil; _ = r }
func nn2_a6(_ oc: Int?) { let r: any Hashable = oc ?? oc; _ = r }
func nn2_a7(_ oc: Int?) { let r: Any = oc ?? oc; _ = r }
func nn2_a8(_ oc: Int?) { let r: Any = [oc ?? oc, oc ?? nil]; _ = r }
func nn2_a9(_ oc: Int?) { let r: [Any] = [oc ?? oc, oc ?? nil]; _ = r }
infix operator >+<
func >+< <T>(_ a: T, _ b: T) -> T { a }
func >+< (_ a: Int, _ b: Int) -> Int { a }
func nn2_b1() { let r: Any = 1 >+< 2; _ = r }
func nn2_b2() { let r: any Nn2P = Optional<Nn2C>.none >+< nil; _ = r }
func nn2_b3(_ x: Int) { let r: any Equatable = x >+< 2; _ = r }
func nn2_b4(_ x: Int) { let r: Any = x >+< 2; _ = r }
infix operator >-<
func >-< <T: Equatable>(_ a: T, _ b: T) -> T { a }
func >-< <T: Equatable>(_ a: T, _ b: T) -> [T] { [a] }
func nn2_c2(_ x: Int) { let r: any Collection = x >-< 2; _ = r }
infix operator >*<
func >*< <T: Equatable>(_ a: T?, _ b: T) -> T { b }
func >*< <T: Equatable>(_ a: T?, _ b: T?) -> T? { b }
func >*< <T: Equatable>(_ a: T?, _ b: T?) -> [T] { [] }
func nn2_d4(_ x: Int?) { let r: any ExpressibleByNilLiteral = x >*< nil; _ = r }

class Nn3C { init() {} }
protocol Nn3Q: AnyObject { }
class Nn3D: Nn3C, Nn3Q { }
func nn3_a1(_ x: Nn3D?) { let r: AnyObject = x ?? Nn3D(); _ = r }
func nn3_a2(_ x: Nn3D?) { let r: AnyObject? = x ?? nil; _ = r }
func nn3_a3(_ x: Nn3D?) { let r: any Nn3Q = x ?? Nn3D(); _ = r }
func nn3_a4(_ x: Nn3D?) { let r: (any Nn3Q)? = x ?? x; _ = r }
func nn3_a5(_ x: Nn3D?) { let r: Nn3C? = x ?? x; _ = r }
func nn3_a6(_ x: Int?, _ y: Int) { let r: Any = x ?? y; _ = r }
func nn3_a7(_ x: Int?, _ y: String?) { let r: Any = x ?? 1; _ = r; let s: Any = y ?? "a"; _ = s }
func nn3_a8<T>(_ x: T?, _ y: T) { let r: Any = x ?? y; _ = r }
func nn3_a9<T: Hashable>(_ x: T?, _ y: T) { let r: any Hashable = x ?? y; _ = r }
func nn3_b1<T: Hashable>(_ x: T?) { let r: any Hashable = x ?? x; _ = r }
func nn3_b2<T: Hashable>(_ x: T?) { let r: Any = x ?? x ?? nil; _ = r }
func nn3_b3(_ x: Any) { }
func nn3_b4(_ x: Int?) { nn3_b3(x ?? x); nn3_b3(x ?? nil); nn3_b3(x ?? 1) }
func nn3_b5(_ x: Any?) { }
func nn3_b6(_ x: Int?) { nn3_b5(x ?? x); nn3_b5(x ?? nil); nn3_b5(x ?? 1) }
func nn3_b7(_ x: [Int]?) { let a: any Collection = x ?? []; _ = a; let b: any Sequence<Int> = x ?? [1]; _ = b }
func nn3_b8(_ x: Int?) -> Any { x ?? x }
func nn3_b9(_ x: Int?) -> Any { x ?? nil }
func nn3_c1(_ x: (() -> Int)?) { let a: Any = x ?? { 1 }; _ = a; let b: Any = x ?? x; _ = b }
func nn3_c2(_ x: Int?) { let a: Any = (x ?? x, x ?? nil); _ = a; let b: (Any, Any) = (x ?? x, x ?? nil); _ = b }
func nn3_c3(_ x: Int, _ y: Double) { let a: Any = x + 1; let b: Any = y * 2; let c: any Equatable = x - 1; _ = (a, b, c); let d: any Numeric = -x; _ = d }
func nn3_c4(_ x: Int?) { let a: Any = x == nil; _ = a; let b: Any = x.map { $0 + 1 } ?? 0; _ = b }
func nn3_c5(_ x: Int?, _ b: Bool) { let a: Any = b ? x ?? x : nil; _ = a; let c: Any = b ? x ?? x : x; _ = c }

class Mt4Base { typealias Me = Mt4Base; required init() { }; class Sub: Mt4Base { } }
struct Mt4S { struct T { init() {} ; init(_ i: Int) {} }; typealias Me = Mt4S; typealias N = Int; init() {} ; static func mk() -> Mt4S.Type { Mt4S.self } }
func mt4_a1() { let _: Mt4Base = .Me() }
func mt4_a2() { let _: Mt4Base = .Sub() }
func mt4_a3() { let _: Mt4S = .Me() }
func mt4_a4() { let _: Mt4S = .Me.init() }
func mt4_a5() { let _: Mt4S.Me = .Me() }
func mt4_a6() { let _: Mt4S = .mk().init() }
func mt4_a7(_ x: [Mt4S]) { let _: [Mt4S] = x + [.Me()] }
enum Mt4E { typealias A = Mt4E; case b; init() { self = .b } }
func mt4_a8() { let _: Mt4E = .A(); let _: Mt4E = .A.b }
extension Optional { typealias W = Wrapped }
func mt4_b1() { let _: Mt4S? = .Me() }
func mt4_b2<T: RangeReplaceableCollection>(_ x: T.Type) { _ = T.self() }
func mt4_b3<T: RangeReplaceableCollection>(_ x: T.Type) { _ = T.self.init() }
func mt4_b4() { _ = Mt4S.self() }
func mt4_b5<T: RangeReplaceableCollection>(_ x: T.Type) -> T { T.self() }
func mt4_b6<T: Mt4Base>(_ x: T.Type) -> T { T.self() }

class Mt5Base { required init() { } }
protocol Mt5P { init() }
extension Mt5P {
  static func z1() -> Self { Self.self() }
  static func z2() -> Self { return Self.self() }
  static func z3() { _ = Self.self() }
  static func z4() { let a = Self.self(); _ = a }
  func z5() { _ = Self.self() }
  func z6() { _ = Self.self.init() }
}
func mt5_b1<T: Mt5P>(_ x: T.Type) { _ = T.self() }
func mt5_b2<T: Mt5P>(_ x: T.Type) -> T { T.self() }
func mt5_b3<T: Mt5P>(_ x: T.Type) -> T { (T.self)() }
func mt5_b4<T: Mt5P>(_ x: T.Type) -> T { (T).self() }
func mt5_b5<T: Mt5P>(_ x: T.Type) { let a = T.self(); _ = a }
func mt5_b6<T: Mt5P>(_ x: T.Type) -> (T, Int) { (T.self(), 1) }
extension Mt5Base { func c1() { _ = Self.self() }; func c2() -> Self { Self.self() }; static func c3() { _ = Self.self() } }
struct Mt5G<T: Mt5P> { func d1() -> T { T.self() }; func d2() { _ = T.self() }; func d3() { _ = Mt5G<T>.self() }; init() { } }

protocol Op1W<E> { associatedtype E; var e: E { get } }
func op1_q6<T: Op1W>(_ x: T) -> T.E { x.e }
func op1_q7<T: Op1W>(_ x: T) -> [T.E] { [x.e] }
func op1_q8<T: Op1W>(_ x: T) -> T.E? { x.e }
func op1_q9<T: Op1W>(_ x: T) -> (T, T.E) { (x, x.e) }
func op1_qa<T: Op1W>(_ x: T) -> T? { x }
func op1_f(_ y: any Op1W) { let a = op1_q6(y); _ = a }
func op1_g(_ y: any Op1W<Int>) { let a = op1_q6(y); _ = a }
func op1_h(_ y: any Op1W<Int>) { let a = op1_q8(y); _ = a }
func op1_i(_ y: any Op1W<Int>) { let a = op1_qa(y); _ = a }
func op1_j(_ y: any Op1W<Int>) { let a = op1_q9(y); _ = a }
func op1_k(_ y: any Op1W<Int>) { let a = op1_q7(y); _ = a }
func op1_k2(_ y: any Op1W) { let a = op1_q7(y); _ = a }

protocol Op2W<E> { associatedtype E; associatedtype G = Int; var e: E { get }; var g: G { get } }
protocol Op2V: Op2W { func same(_ x: Self) -> Bool }
class Op2C1 { }
final class Op2CW<T>: Op2C1, Op2W { let e: T; var g: Int { 1 }; init(_ e: T) { self.e = e } }
struct Op2Bx<T> { var t: T }
func op2_a1<T: Op2W>(_ x: T, _ f: (T.E) -> Void) { f(x.e) }
func op2_a2<T: Op2W>(_ x: T, _ e: T.E?) { }
func op2_a3<T: Op2W>(_ x: T) -> Op2Bx<T.E> { Op2Bx(t: x.e) }
func op2_a4<T: Op2W>(_ x: T) -> [String: T.E] { ["a": x.e] }
func op2_a5<T: Op2W>(_ x: T) -> [T.G: Int] where T.G: Hashable { [x.g: 1] }
func op2_a6<T: Op2W>(_ x: T) -> (T.E) -> Void { { _ in } }
func op2_a7<T: Op2W>(_ x: T) -> () -> T.E { fatalError() }
func op2_a8<T: Op2W>(_ x: T) -> T.E.Type { T.E.self }
func op2_a9<T: Op2W>(_ x: T, _ y: inout T.E) { }
func op2_b1<T: Op2W, U>(_ x: T, _ y: U) -> (T.E, U) { (x.e, y) }
func op2_b2<T: Op2W>(_ x: T.Type) -> T.E.Type { T.E.self }
func op2_b3<T: Op2W>(_ x: T?) -> T.E? { x?.e }
func op2_b4<T: Op2V>(_ x: T, _ y: T) -> Bool { x.same(y) }
func op2_b5<T: Op2W>(_ x: T) -> some Op2W { x }
func op2_b6<T: Op2W>(_ x: T) -> T { x }
func op2_t01(_ y: any Op2W<Int>) { op2_a1(y) { _ in }; op2_a2(y, nil); op2_a2(y, 1) }
func op2_t02(_ y: any Op2W) { op2_a1(y) { _ in } }
func op2_t04(_ y: any Op2W<Int>) { let a = op2_a3(y); _ = a }
func op2_t06(_ y: any Op2W) { let a = op2_a4(y); _ = a }
func op2_t08(_ y: any Op2W<Int>) { let a = op2_a6(y); _ = a }
func op2_t10(_ y: any Op2W) { let a = op2_a7(y); _ = a }
func op2_t11(_ y: any Op2W) { let a = op2_a8(y); _ = a }
func op2_t12(_ y: any Op2W<Int>) { var i = 1; op2_a9(y, &i) }
func op2_t14(_ y: any Op2W<Int>, _ z: any Op2W) { let a = op2_b1(y, z); _ = a; let b = op2_b1(z, y); _ = b }
func op2_t15(_ y: any Op2W.Type, _ z: any Op2W<Int>.Type) { let a = op2_b2(y); _ = a; let b = op2_b2(z); _ = b }
func op2_t16(_ y: any Op2W<Int>) { let a = op2_b3(y); _ = a }
func op2_t18(_ y: any Op2W<Int>) { let a = op2_b5(y); _ = a }
func op2_t19(_ y: any Op2C1 & Op2W<Int>) { let a = op2_b6(y); _ = a; let b = op2_a1(y) { _ in }; _ = b }
func op2_t20(_ y: any Op2W<Int>) { let a = op2_b6(y).e; _ = a; let c = op2_b6(y).g; _ = c }

protocol Op3W<E> { associatedtype E; var e: E { get } }
func op3_b2<T: Op3W>(_ x: T.Type) -> T.E.Type { T.E.self }
func op3_a8<T: Op3W>(_ x: T) -> T.E.Type { T.E.self }
func op3_t1(_ z: any Op3W<Int>.Type) { let b = op3_b2(z); _ = b }
func op3_t2(_ z: any Op3W.Type) { let b = op3_b2(z); _ = b }

protocol DgaX { associatedtype A: DgaX; associatedtype E: DgaX; associatedtype B }
protocol DgaY { associatedtype B: DgaX; associatedtype A }
func dga_i1<T: DgaY, U: DgaX>(_ t: borrowing T, _ u: borrowing U, _ e: U.E) where U == T, T.B == U { }
func dga_i2<T: DgaY, U: DgaX>(_ t: borrowing T, _ u: borrowing U, _ e: T.B.E) where U == T, T.B == U { }
func dga_i3<T: DgaY>(_ t: borrowing T, _ e: T.E) where T.B == T { }
func dga_i4<T: DgaY>(_ t: borrowing T, _ e: T.B.E) where T.B == T { }
func dga_i5<T: DgaY, U: DgaX>(_ t: borrowing T, _ e: U.E) where T.B == U { }
func dga_i6<T: DgaY, U>(_ t: borrowing T, _ e: U.E) where T.B == U { }
func dga_need<T: DgaX>(_: borrowing T) { }
func dga_i7<T: DgaY>(_ t: borrowing T) where T.B == T { dga_need(t) }
func dga_i8<T: Sequence>(_ t: borrowing T, _ e: T.Element) where T.Iterator == T { }
func dga_i9<T: Sequence>(_ t: T) where T.Iterator == T { var t = t; _ = t.next() }

protocol DgbX { associatedtype A: DgbX; associatedtype E: DgbX; associatedtype B }
protocol DgbY { associatedtype B: DgbX; associatedtype A }
struct DgbG4<T: DgbY, U: DgbX> where U == T { func f<W>(_ w: W) where T.B == U, U.E: AnyObject { } }
struct DgbG5<T: DgbY, U: DgbX> where U == T { func f<W>(_ w: W) where T.B == U { }; func g<W>(_ w: W, _ e: U.E) where T.B == U { } }
struct DgbG6<T: DgbY, U: DgbX> where U == T { func f<W>(_ w: W) where U.E: AnyObject, T.B == U { } }
struct DgbG7<T: DgbY, U: DgbX> where U == T { func f<W>(_ w: W) where T.B == U, T.E: AnyObject { } }
func dgb_i1<T: DgbY, U: DgbX>(_ t: borrowing T, _ u: borrowing U) where U == T, T.B == U, U.E: AnyObject { }
struct DgbG8<T: DgbY, U: DgbX> where U == T { func f() where T.B == T, T.E: AnyObject { } }
struct DgbG9<T: DgbY & DgbX> { func f() where T.B == T, T.E: AnyObject { } }
struct DgbGA<T: DgbY & DgbX> { func f() where T.B == T { }; func g(_ x: T.E) where T.B == T { } }

protocol DgcX { associatedtype A: DgcX; associatedtype E: DgcX; associatedtype B }
protocol DgcY { associatedtype B: DgcX; associatedtype A }
func dgc_a1<T: DgcY & DgcX>(_ t: borrowing T, _ e: T.E) where T.B == T { }
struct DgcG<T: DgcY & DgcX> { func a2(_ e: T.E) where T.B == T { } }
struct DgcH<T: DgcY & DgcX> { func a3<W>(_ t: borrowing W, _ e: T.E) where T.B == T { } }
extension DgcG where T.B == T { func a4(_ e: T.E) { } }
func dgc_a5<T: DgcY>(_ t: borrowing T, _ e: T.E) where T: DgcX, T.B == T { }
struct DgcK<T: DgcY> where T: DgcX { func a6(_ e: T.E) where T.B == T { }; func a7(_ e: T.B.E) where T.B == T { }; func a8() where T.B == T { } }

func es2_a() { lazy var y = { 1 }; _ = y(); lazy var z = { (x: Int) in x }; _ = z(1); lazy var w: (Int) -> Int = { $0 }; _ = w }
func es2_b(_ f: @escaping (Int) -> Int) { lazy var y = f; _ = y(1); _ = { lazy var q = f; _ = q(1); lazy var r = { 2 }; _ = r() } }
func es2_g(_ x: Int) -> Int { x }
func es2_c() { lazy var y = es2_g; _ = y(1); lazy var h = (es2_g, 1); _ = h.0(1) }

struct Rt1H: Error { }
func rt1_hh() throws(Rt1H) -> Int { 1 }
func rt1_gg() throws -> Int { 1 }
func rt1_run<X>(_ f: () throws -> X) rethrows -> X { try f() }
func rt1_runt<X, Y: Error>(_ f: () throws(Y) -> X) throws(Y) -> X { try f() }
func rt1_a1(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = try ia.map { v -> String in return s }; return true } }
func rt1_a2(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = try ia.map { v in return s }; return true } }
func rt1_a3(_ ia: [Int], _ s: String) throws { _ = try rt1_run { let a = 1; return a } }
func rt1_a4(_ ia: [Int], _ s: String) throws { _ = try rt1_run { try ia.map { v -> String in return s } } }
func rt1_a5(_ ia: [Int], _ s: String) throws { _ = try rt1_run { try 1 } }
func rt1_a6(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = try 1; return 2 } }
func rt1_a7(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = try rt1_run { 1 }; return 2 } }
func rt1_a8(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = try rt1_runt { 1 }; return 2 } }
func rt1_a9(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = try rt1_runt { () throws(Rt1H) in try rt1_hh() }; return 2 } }
func rt1_b1(_ ia: [Int], _ s: String) throws { _ = try ia.map { v -> Int in return 1 } }
func rt1_b2(_ ia: [Int], _ s: String) throws { _ = try ia.map { v -> Int in _ = try ia.map { $0 }; return 1 } }
func rt1_b3(_ ia: [Int], _ s: String) throws { _ = try ia.filter { v -> Bool in _ = try ia.map { $0 }; return true } }
func rt1_b4(_ ia: [Int], _ s: String) throws { _ = try rt1_run { do { _ = try rt1_gg() } catch { }; return true } }
func rt1_b5(_ ia: [Int], _ s: String) throws { _ = try rt1_run { do { } catch is Rt1H { }; return true } }
func rt1_b6(_ ia: [Int], _ s: String) throws { _ = try rt1_run { () throws -> Int in 1 } }
func rt1_b7(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = try ia.map { v -> String in _ = try ia.map { $0 }; return s }; return true } }
func rt1_b8(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = try ia.map { v -> String in return s } } }
func rt1_b9(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = try ia.map { (v: Int) -> String in return s }; return true } }
func rt1_c1(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = try ia.map { v in let q = 1; return s }; return true } }
func rt1_c2(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = try ia.filter { v in let q = 1; return true }; return true } }
func rt1_c3(_ ia: [Int], _ s: String) throws { _ = try rt1_run { _ = ia.map { v -> String in return s }; return true } }
func rt1_c4(_ ia: [Int], _ s: String) { _ = rt1_run { _ = ia.map { v -> String in return s }; return true } }

func rt2_gg() throws -> Int { 1 }
func rt2_run<X>(_ f: () throws -> X) rethrows -> X { try f() }
func rt2_run1<X>(_ f: (Int) throws -> X) rethrows -> X { try f(1) }
func rt2_rnn(_ f: (Int) throws -> Bool) rethrows -> Int { _ = try f(1); return 1 }
extension Array { func rf(_ f: (Element) throws -> Bool) rethrows -> Int { _ = try f(self[0]); return 1 } }
func rt2_a1(_ ia: [Int]) throws { _ = try rt2_run1 { v in _ = try 1; return true } }
func rt2_a2(_ ia: [Int]) throws { _ = try rt2_rnn { v in _ = try 1; return true } }
func rt2_a3(_ ia: [Int]) throws { _ = try ia.rf { v in _ = try 1; return true } }
func rt2_a4(_ ia: [Int]) throws { _ = try ia.filter { v in _ = try 1; return true } }
func rt2_a5(_ ia: [Int]) throws { _ = try ia.filter { v in try true } }
func rt2_a6(_ ia: [Int]) throws { _ = try ia.first { v in _ = try 1; return true } }
func rt2_a7(_ ia: [Int]) throws { _ = try ia.contains { v in _ = try 1; return true } }
func rt2_a8(_ ia: [Int]) throws { _ = try ia.sorted { v, w in _ = try 1; return true } }
func rt2_a9(_ ia: [Int]) throws { _ = try ia.reduce(0) { v, w in _ = try 1; return 1 } }
func rt2_b1(_ ia: [Int]) throws { _ = try rt2_rnn { v in _ = try 1; return true } }
func rt2_b2(_ ia: [Int]) throws { _ = try rt2_rnn { v in try true } }
func rt2_b3(_ ia: [Int]) throws { _ = try rt2_rnn { v in do { _ = try rt2_gg() } catch { }; return true } }
func rt2_b4(_ ia: [Int]) throws { _ = try rt2_rnn { v in do { _ = try rt2_gg() } catch { _ = try 1 }; return true } }
func rt2_b5(_ ia: [Int]) throws { _ = try rt2_rnn({ (v: Int) throws -> Bool in return true }) }
func rt2_b6(_ ia: [Int]) throws { _ = try rt2_rnn { v in defer { }; return try! 1 == 1 } }
func rt2_b7(_ ia: [Int]) throws { _ = try rt2_rnn { v in do { _ = try 1 } catch where v > 1 { }; return true } }
func rt2_b8(_ ia: [Int]) throws { _ = try rt2_rnn { v in do { _ = try 1 } catch let e as any Error { }; return true } }
func rt2_b9(_ ia: [Int], _ o: Int?) throws { _ = try o.map { v in _ = try 1; return 2 } }
func rt2_c1(_ ia: [Int], _ o: Int?) throws { _ = try o.flatMap { v in _ = try 1; return 2 } }

func lo1_ta() throws -> String { "" }
struct Lo1F: Error {}
func lo1_tf() throws(Lo1F) -> Int { 1 }
func lo1_a1() throws { var n = 0; var v: String = try lo1_ta() { didSet { n += 1 } }; v = "" }
func lo1_a2() throws { var n = 0; var v = try lo1_ta() { didSet { n += 1 } }; v = "" }
func lo1_a4() throws { var v: String { try! lo1_ta() }; _ = v }
func lo1_a5() throws(Lo1F) { var n = 0; var v = try lo1_tf() { willSet { n += 1 } }; v = 2 }
func lo1_a8() { do { var n = 0; var v = try lo1_ta() { willSet { n += 1 } }; v = "" } catch { } }
func lo1_a9() throws { let f = { var n = 0; var v = try lo1_ta() { willSet { n += 1 } }; v = "" }; try f() }

enum Tc1F: Error { case x, y(Int) }
struct Tc1H: Error { }
func tc1_a1() { do { } catch Tc1F.x { } }
func tc1_a2() throws { do { } catch Tc1F.x { } }
func tc1_a3() { do { } catch { } }
func tc1_a4() { do { } catch Tc1F.x { } catch { } }
func tc1_a5(_ b: Bool) { do { } catch where b { } }
func tc1_a9(_ b: Bool) { do { do { } catch where b { } } catch { _ = error } }
func tc1_b2(_ b: Bool) { do throws(Tc1H) { } catch where b { } }
func tc1_b3(_ b: Bool) { do throws(Tc1H) { } catch { } }
func tc1_b4(_ b: Bool) { do throws(Tc1F) { } catch Tc1F.x { } }
func tc1_b5(_ b: Bool) { do throws(Tc1F) { } catch .x { } catch .y { } }
func tc1_b6(_ b: Bool) { do { } catch is Tc1H { } catch let e as Tc1F { _ = e } catch let e { _ = e } }
func tc1_b7(_ b: Bool) { let f = { do { } catch Tc1F.x { } }; f() }
func tc1_b8(_ b: Bool) { let f = { do { } catch where b { } }; f() }
func tc1_b9(_ b: Bool) { let f = { do { } catch where b { }; return 1 }; _ = f() }
func tc1_c1(_ b: Bool, _ an: Any) throws { do { _ = 1 } catch where b { if b, let v5 = an as? Int { } } }
func tc1_c2(_ b: Bool, _ an: Any) throws { do { do { var v3 = !b } } catch where b { if b, let v5 = an as? Int { } } }
func tc1_c3(_ b: Bool, _ an: Any) throws { do throws(Tc1H) { do { var v3 = !b } } catch where b { if b, let v5 = an as? Int { } } }
func tc1_c4(_ b: Bool, _ an: Any) throws { do throws(Tc1H) { } catch where b { } }
enum Tc1N: Int { case a, b }
func tc1_c6(_ b: Bool, _ an: Any) throws { if case Tc1N.b = .b, let v5 = an as? Int { } }
func tc1_c7(_ b: Bool, _ an: Any) throws { if case Tc1N.b = .b { } }
func tc1_c8(_ b: Bool, _ an: Any) throws { if case .b = Tc1N.b { }; switch Tc1N.b { case .b: break; default: break } }

enum Tc2F: Error { case x, y(Int) }
struct Tc2H: Error { }
func tc2_a3(_ b: Bool) throws(Tc2H) { do { do { } catch is Tc2F { } } catch { } }
func tc2_a5(_ b: Bool) throws(Tc2H) { do { } }
func tc2_a7(_ b: Bool) { let f = { () in do { } catch where b { } }; f() }
func tc2_a9(_ b: Bool) { do { do { } catch where b { } } catch { let e: any Error = error } }
func tc2_b1(_ b: Bool) { do throws(Tc2H) { do { } catch { } } catch { } }
func tc2_b3(_ b: Bool) { do throws(Tc2H) { do throws(Tc2H) { } catch where b { } } catch { } }
func tc2_b5(_ b: Bool) throws(any Error) { do { } catch where b { } }
func tc2_b9(_ b: Bool) { defer { do { } catch where b { } } }
func tc2_c1(_ b: Bool) throws(Tc2H) { do throws(Tc2H) { } catch where b { } }
func tc2_c3(_ b: Bool) { do throws(Tc2F) { } catch where b { } }

func ln1_a1(_ i: Int, x: [Int]) { struct V<X> { var v: X; func map<Y>(_ f: (X) -> Y) -> V<Y> { V<Y>(v: f(v)) } }; let n = V(v: i).map { [$0] }; _ = n.v }
func ln1_a2(_ i: Int) { func l(_ i: Int = 1) -> Int? { enum V { case a(Int), b; var it: Int { 1 } }; let v = V.a(i); return v.it }; _ = l() }
func ln1_a3(_ i: Int) throws { func l(_ i: Int) throws -> Int { struct V { var p = 1; func get() -> Int { p } }; let v = V(); return v.get() }; _ = try l(1) }

func ln2_b3(_ i: Int) -> Set<Int> { struct V { var v: Int }; let n = V(v: i); return [n.v] }

extension FixedWidthInteger {
  func a1<N: FixedWidthInteger>(_ n: N) -> Self { return (self &<< ((n &+ 1) &>> 1)) &<< (n &>> 1) }
  func a2<N: FixedWidthInteger>(_ n: N) -> Self { return self &<< (n &>> 1) }
  func a3<N: FixedWidthInteger>(_ n: N) -> N { return n &>> 1 }
  func a4<N: FixedWidthInteger>(_ n: N) { let x = n &>> 1; _ = x }
  func a5<N: FixedWidthInteger>(_ n: N) -> Self { return self << (n >> 1) }
}

class Sg1C1: Sg1P1 { }
protocol Sg1P1 { }
protocol Sg1P2: Sg1C2 { }
class Sg1C2: Sg1P2 { }
func sg1_a1<T: Sg1C2 & Sg1P2>(_: T) { }
func sg1_a2<T: Sg1C1 & Sg1P1>(_: T) { }
protocol Sg1Q1 { associatedtype E: Sg1Q1 where E.B == E; associatedtype B }
struct Sg1G1<T: Sg1Q1, U: Sg1Q1> { func h<W>(_ w: W) where T.E.B == W { }; func i<W: Sg1Q1>(_ w: W) where W.E == T.E.B { } }
protocol Sg1R1 { associatedtype A: Sg1R1 where Self.A == Self.A.A }
protocol Sg1R2 { associatedtype B: Sg1R1 where Self == Self.B.A }
func sg1_b1<T: Sg1R1, U: Sg1R2>(_: T, _: U) where T.A.A == U.B.A, T.A.A: AnyObject { }
func sg1_b2<T: Sg1R1, U: Sg1R1>(_: T, _: U) where T.A.A == U.A.A { }
func sg1_b3<T: Sg1R1, U>(_: T, _: U) where T.A.A.A == U { }
protocol Sg1X1 { associatedtype B: Sg1X1 }
protocol Sg1X2: Sg1X1 { associatedtype E }
extension Sg1X1 where Self.B: Hashable, Self.B.B == Self, Self.B: Sg1X2 { func g0<T: Sg1X1>(_: T) where Self.B: AnyObject { } }
func sg1_c1<T: Sg1X1, U: Sg1X1>(_: T, _: U) where T.B == U.B, T.B.B == T { }
func sg1_c2<T: Sequence, U: Sequence>(_: T, _: U) where T.Iterator.Element == U, U.Element == T.Element { }
func sg1_c3<T: Collection>(_: T) where T.SubSequence == T, T.Element: Equatable { }
func sg1_c4<T: Collection>(_: T) where T.SubSequence.SubSequence: Hashable { }
protocol Sg1Y1 { associatedtype A: Sg1Y1, AnyObject where Self.E == Self; associatedtype E }
protocol Sg1Y2 { associatedtype E: Sg1Y1, Sequence; associatedtype A }
func sg1_d1<T: Sg1Y2>(_: T) where T == T.E, T: Sg1Y1 { }
func sg1_d2<T: Sg1Y2 & Sg1Y1>(_: T) { }
func sg1_d3<T: Sg1Y2, U: Sg1Y1>(_: T, _: U) where T.E == U { }
func sg1_d4<T: Sg1Y2, U: Sg1Y1>(_: T, _: U) where T.E == U, U.E == T.E { }

struct En1ES<Base: Sequence> { var _base: Base; init(_ b: Base) { _base = b } }
extension En1ES {
  struct Iterator { var _base: Base.Iterator; var _count = 0 }
}
extension En1ES.Iterator: IteratorProtocol, Sequence {
  typealias Element = (offset: Int, element: Base.Element)
  mutating func next() -> Element? { fatalError() }
}
extension En1ES: Sequence {
  func makeIterator() -> Iterator { fatalError() }
}
extension En1ES: Collection where Base: Collection {
  struct Index { let base: Base.Index; let offset: Int }
  var startIndex: Index { fatalError() }
  var endIndex: Index { fatalError() }
  var count: Int { _base.count }
  var isEmpty: Bool { _base.isEmpty }
  func index(after index: Index) -> Index { fatalError() }
  func index(_ i: Index, offsetBy distance: Int) -> Index { fatalError() }
  func distance(from start: Index, to end: Index) -> Int { fatalError() }
  subscript(_ position: Index) -> Element { fatalError() }
}
extension En1ES.Index: Comparable where Base: Collection {
  static func ==(lhs: Self, rhs: Self) -> Bool { return lhs.base == rhs.base }
  static func <(lhs: Self, rhs: Self) -> Bool { return lhs.base < rhs.base }
}

protocol Ox2W<E> { associatedtype E; var e: E { get } }
func ox2_a1<T: Ox2W>(_ x: T, _ f: (T.E) -> Void) { f(x.e) }
func ox2_a2<T: Ox2W>(_ x: T, _ f: @escaping (T.E) -> Void) { f(x.e) }
func ox2_a3<T: Ox2W>(_ x: T, _ f: (T) -> Void) { f(x) }
func ox2_a4<T: Ox2W>(_ x: T, _ f: (Int) -> T.E) { }
func ox2_h(_ a: Any) { }
func ox2_t1(_ y: any Ox2W) { ox2_a1(y) { _ in } }
func ox2_t2(_ y: any Ox2W) { ox2_a2(y) { _ in } }
func ox2_t3(_ y: any Ox2W) { ox2_a3(y) { _ in } }
func ox2_t4(_ y: any Ox2W) { ox2_a1(y) { z in ox2_h(z) } }
func ox2_t5(_ y: any Ox2W) { ox2_a1(y, ox2_h) }
func ox2_t6(_ y: any Ox2W) { ox2_a3(y, ox2_h) }
func ox2_t7(_ y: any Ox2W, _ f: (Any) -> Void) { ox2_a1(y, f) }
func ox2_b1<T: Ox2W>(_ x: T, _ f: (T) -> Int, _ ox2_g: (T.E, Int) -> T?) { }
func ox2_b2<T: Ox2W>(_ f: (T) -> Void, _ x: T) { f(x) }
func ox2_b3<T: Ox2W>(_ x: T, _ f: ((T, T.E)) -> Void) { }
func ox2_b4<T: Ox2W>(_ x: T, _ f: ([T], T.E?) -> Void) { }
func ox2_b5<T: Ox2W>(_ x: T, _ f: ((T) -> Void) -> Void) { }
func ox2_b6<T: Ox2W>(_ x: T, _ f: (T.Type) -> Void) { }
func ox2_g<T: Ox2W>(_ x: T) { }
func ox2_k<T>(_ x: T) { }
func ox2_t8(_ y: any Ox2W) { ox2_a3(y, ox2_g) }
func ox2_t9(_ y: any Ox2W) { ox2_a3(y, ox2_k) }
func ox2_tb(_ y: any Ox2W) { ox2_b3(y) { p in ox2_k(p) } }
func ox2_tc(_ y: any Ox2W) { ox2_b4(y) { p, q in ox2_k(p); ox2_k(q) } }
func ox2_td(_ y: any Ox2W) { ox2_b6(y) { p in ox2_k(p) } }
func ox2_te(_ y: any Ox2W) { ox2_a3(y) { z in ox2_g(z) } }
func ox2_tf(_ y: any Ox2W) { ox2_a3(y) { ox2_a1($0) { _ in } } }
func ox2_tg(_ y: any Ox2W<Int>) { ox2_a1(y) { let n: Int = $0; _ = n }; ox2_a3(y) { _ = $0.e + 1 } }

enum ArE: Error { case a(Int), b, c(x: Int), d(Int, y: Int), e((Int, Int)), f(x: (Int, Int)) }
func ar_p1(_ e: ArE) -> Int { if case .a(b: let k) = e { k } else { 0 } }
func ar_p2(_ e: ArE) -> Int { if case .a(b: 1) = e { 1 } else { 0 } }
func ar_p4(_ e: ArE) -> Int { if case .c(let k) = e { k } else { 0 } }
func ar_p7(_ e: ArE) -> Int { if case .e(b: let k) = e { k.0 } else { 0 } }
func ar_p8(_ e: ArE) -> Int { if case let .a(b: k) = e { k } else { 0 } }
func ar_p9(_ e: Int?) -> Int { if case .some(b: let k) = e { k } else { 0 } }
func ar_q3(_ e: ArE) -> Int { if case .f(x: (let k, _)) = e { k } else { 0 } }
func ar_q4(_ e: ArE) -> Int { if case .e(b: (let k, _)) = e { k } else { 0 } }
func ar_q5(_ e: ArE) -> Int { if case .a((b: let k)) = e { k } else { 0 } }
func ar_q6(_ e: ArE) throws(ArE) -> Int { do throws(ArE) { throw e } catch .a(b: let k) where k > 6 { return k } catch .d(1, y: let k), .c(let k) { return k } catch { throw e } }
func ar_r2(_ x: Int) { var a = 1; (a, _) = (1, 2); (_) = 1; _ = a }
func ar_r3(_ x: Int?) { _? = x; (_, _) = (x, 1) }
func ar_a1() -> [Int] { [_]([1, 2]) }
func ar_a2() -> [String: Int] { [String: _](uniqueKeysWithValues: [("a", 1)]) }
func ar_a3() -> [Int] { Array<_>([1]) }
func ar_a4() { let x: [_] = [1]; _ = x }
func ar_a6() -> Int? { Optional<_>(1) }
func ar_a7() { let f: (_) -> Int = { (x: Int) in x }; _ = f }
func ar_a8(_ x: Int?) { let y = x as _?; _ = y }
func ar_a9() -> Int { [_](repeating: 1, count: 2).count }

func ba_gen<T: Comparable>(_ a: [T]) -> some RandomAccessCollection<T> { a.sorted() }
func ba_same<T>(_ a: T, _ b: T) -> Bool { true }
func ba_one<T>(_ a: T) -> T { a }
func ba_t1() { _ = ba_same(ba_gen([1]), ba_gen([2])) }
func ba_t2() { _ = [ba_gen([1]), ba_gen([2])] }
func ba_t3(_ b: Bool) { _ = b ? ba_gen([1]) : ba_gen([2]) }
func ba_t4() { _ = ba_same(ba_gen([1 as Int]), ba_gen([2 as Int])) }
func ba_t5() { _ = ba_one(ba_gen([1])) }
func ba_t6(_ b: Bool) { var x = ba_gen([1]); x = ba_gen([2]); _ = x }
func ba_t7() { _ = ba_gen([1]).elementsEqual(ba_gen([2])) }
func ba_t9(_ b: Bool) { let r = { b ? ba_gen([1]) : ba_gen([1]) }; _ = r() }
func ba_hs(_ x: some Equatable & Hashable) -> some Hashable { [x] }
func ba_u1() { _ = ba_hs(1) == ba_hs(2) }
func ba_u2() { _ = ba_hs("a") == ba_hs("b") }
func ba_u3() { _ = ba_hs(1 as Int) == ba_hs(2 as Int) }
func ba_u4() { let a = ba_gen([1]).dropFirst(), b = ba_gen([2]).dropFirst(); _ = ba_same(a, b); _ = ba_same(ba_gen([1]).dropFirst(), ba_gen([2]).dropFirst()); _ = [ba_gen([1]).indices, ba_gen([3]).indices] }
struct BaGx<T> { let t: T; func o() -> some Collection<T> { [t] }; var p: some Equatable { 1 }; static func q<U>(_ u: U) -> (some Equatable, some Collection<U>) { (1, [u]) } }
func ba_u6() { _ = ba_same(BaGx(t: 1).o(), BaGx(t: 2).o()); _ = BaGx(t: 1).p == BaGx(t: 2).p; _ = ba_same(BaGx<Int>.q(1), BaGx<Int>.q(2)) }
func ba_u8<T>(_ t: T) -> Bool { BaGx(t: t).p == BaGx(t: t).p }
func ba_u9() { let d = [1: ba_gen([1])]; _ = d[1] ?? ba_gen([2]); let o: Optional = ba_gen([1]); if let o, ba_same(o, ba_gen([3])) { }; var s = [ba_gen([1])]; s.append(ba_gen([1, 2])); s[0] = ba_gen([]); _ = s }

// bb
func bb_a1(_ b: Bool) -> (some Sequence<Int>)? { b ? [1, 2] : nil }
func bb_a2() -> [some Equatable & Hashable] { [1, 2] }
func bb_a3() -> (some Equatable, [String: some Comparable]) { ("a", ["x": 1]) }
func bb_a5() -> some Equatable { if bb_a6() { return 1 }; return 2 }
func bb_a6() -> Bool { true }
func bb_a7(_ n: Int) -> some Collection<Int> { guard n > 0 else { return [] as [Int] }; return [n] + bb_a7(n - 1) }
func bb_b1() -> Int { bb_a1(true)?.reduce(0, +) ?? (bb_a1(false) == nil ? 0 : 1) }
func bb_b2() -> Bool { let x = bb_a2(); return x[0] == x[1] && Set(x).contains(x[0]) && x.first == bb_a2().last }
func bb_b3() -> Bool { let (p, d) = bb_a3(); return p == bb_a3().0 && d["x"]! < bb_a3().1["x"]! }
func bb_b5() -> Int { let c = bb_a7(3); var n = 0; for x in c { n += x }; return n + c.count + (c.first ?? 0) }
class BbA { init() { }; func f() -> some Sequence<Int> { [1] }; var v: some Hashable { get { 1 } }; final func g<T: Hashable>(_ t: T) -> some Hashable { [t: 1] } }
class BbB: BbA { func h() -> Int { f().max() ?? v.hashValue + g("a").hashValue } }
func bb_b6(_ b: BbB) -> Bool { b.v == BbB().v && b.g(1) == BbA().g(2) }
struct BbS<T: Equatable> { let t: T; var o: some Equatable { t }; func with(_ f: (Self) -> some Equatable) -> Bool { f(self) == f(self) } }
func bb_b7() -> Bool { BbS(t: 1).o == BbS(t: 2).o && BbS(t: "a").with { $0.o } && BbS(t: 1).with { [$0.t] } }
func bb_b8(_ a: some Collection<Int>, _ b: some Collection<Int>) -> Bool { a.elementsEqual(b) && a.count == b.count }
func bb_b9() -> Bool { bb_b8([1], bb_a7(1)) && bb_b8(bb_a7(1), bb_a7(2)) && bb_b8(1..<3, [1, 2][...]) }
func bb_c1(_ x: some Collection<some Comparable>) -> Bool { x.max() == x.min() }
func bb_c2() -> Bool { bb_c1([1, 2]) && bb_c1(["a"]) && bb_c1(bb_a7(2)) }
let bb_c3: some Collection<String> = ["a", "b"]
func bb_c4() -> String { bb_c3.joined() + bb_c3.map { $0 + "!" }[0] + (bb_c3.randomElementless ?? "") }
extension Collection { var randomElementless: Element? { first } ; func pairs() -> some Sequence<(Element, Element)> { zip(self, dropFirst()) } }
func bb_c5() -> Int { [1, 2, 3].pairs().map { $0 * $1 }.reduce(0, +) + bb_a7(3).pairs().reduce(into: 0) { $0 += $1.0 } }
enum BbE { case a(Int); var s: some StringProtocol { switch self { case .a(let n): "\(n)" } }; static var all: some Collection<BbE> { [.a(1), .a(2)] } }
func bb_c6() -> [String] { BbE.all.map { String($0.s) + $0.s.uppercased() } + [BbE.a(1).s + "x"] }
protocol BbP { associatedtype BbA: Equatable; func a() -> BbA; var b: BbA { get } }
struct BbR: BbP { typealias BbA = Int; func a() -> Int { 1 }; var b: Int { 2 } }
func bb_c7(_ p: some BbP) -> Bool { p.a() == p.b && [p.a()] == [p.b] }
func bb_c8() -> some BbP { BbR() }
func bb_c9() -> Bool { bb_c7(bb_c8()) && bb_c8().a() == bb_c8().b && bb_c7(BbR()) }
func bb_d1(_ xs: [any BbP]) -> [Bool] { xs.map { bb_c7($0) } + xs.map { x in bb_c7(x) } }
func bb_d2() -> some BbP { bb_d3(BbR()) }
func bb_d3<T: BbP>(_ t: T) -> some BbP { t }

// bc
func bc_s1() -> some StringProtocol { "ab" }
func bc_s2() -> some BinaryInteger { 3 }
func bc_s3() -> some FixedWidthInteger & SignedInteger { 3 }
func bc_s4() -> some RawRepresentable<Int> { BcR.a }
enum BcR: Int { case a = 1 }
func bc_t1() -> String { let s = bc_s1(); return s + "x" + s.uppercased() + String(s.reversed()) + "\(s.first == "a")" + s.map { "\($0)-" }.joined() + s.split(separator: "a").joined() }
func bc_t2() -> Int { let n = bc_s2(), m = bc_s3(); return Int(n) + Int(n * 2) + Int(m.magnitude) + Int(m &+ 1) + n.words.count + (m > 1 ? 1 : 0) + (n == 3 ? 1 : 0) }
func bc_t3() -> Int { bc_s4().rawValue + (BcR(rawValue: bc_s4().rawValue)?.rawValue ?? 0) }
func bc_t4() -> Bool { bc_s1().utf8.first == 97 && bc_s1().prefix(1) == "a" && bc_s1().dropFirst().contains("b") && bc_s1().unicodeScalars.count == 2 }
func bc_t5(_ a: some StringProtocol, _ b: some StringProtocol) -> Bool { a == b && a.first == b.first && (a + "x") == "abx" && Substring(a) < Substring(b) }
func bc_t6() -> some Sequence<Character> { bc_s1().lazy.filter { $0 != "a" } }
func bc_t7() -> Int { bc_t6().reduce(0) { n, c in c == "b" ? n + 1 : n } }
func bc_t8(_ x: any StringProtocol) -> Int { x.count + (x.first == "a" ? 1 : 0) + x.uppercased().count + String(x).count }

// bd
// What protocols say of their associated types, seen through existentials and parameters.
protocol BdSrc { associatedtype El: Hashable; associatedtype Sub: BdSrc where Sub.El == El; var head: El? { get }; var sub: Sub { get }; associatedtype Fixed: Sequence where Fixed.Element == Int; var fixed: Fixed { get } }
struct BdSr: BdSrc { var head: String?; var sub: BdSr { self }; var fixed: [Int] { [1] } }
func bd_a1(_ s: some BdSrc) -> Bool { s.head == s.sub.head && s.sub.sub.head == s.head && s.fixed.reduce(0, +) == s.sub.fixed.max() }
func bd_a2(_ s: any BdSrc) -> Int { s.fixed.reduce(0) { $0 + $1 } }
func bd_a3() -> some BdSrc { BdSr() }
func bd_a4() -> Int { let s = bd_a3(); return s.fixed.reduce(0, +) + s.sub.fixed.map { $0 + 1 }[0] + (s.head == s.sub.sub.head ? 1 : 0) }
func bd_a5(_ s: any BdSrc) -> Bool { s.sub.head == nil && s.head?.hashValue != 3 }
func bd_a6(_ x: any Collection<Int>) -> Int { x.reduce(0, +) + (x.first ?? 0) + x.map { $0 * 2 }.count + x.sorted()[0] }
func bd_a7(_ x: any Sequence<String>) -> String { x.joined() + x.map { $0 + "a" }.joined(separator: ",") + (x.max() ?? "") + (x.first { $0 == "a" } ?? "") }
func bd_a8(_ x: any BinaryInteger) -> Int { Int(x) + x.words.count + x.trailingZeroBitCount }
func bd_a9(_ x: any StringProtocol) -> Bool { x.first == "a" && x.contains("b") && x.map { $0 == "x" }.isEmpty && x.utf8.count == 1 }
func bd_b1(_ d: any RawRepresentable<Int>) -> Int { d.rawValue + 1 }
func bd_b2(_ s: any SetAlgebra<Int>) -> Bool { s.contains(1) || s.isEmpty }
func bd_b3(_ x: any FixedWidthInteger, _ y: any FloatingPoint) -> String { "\(x.bitWidth) \(x.leadingZeroBitCount) \(y.isNaN) \(String(x, radix: 2))" }
func bd_b4(_ x: any IteratorProtocol<Int>) -> Int? { var i = x; return i.next().map { $0 + 1 } }
func bd_b5(_ x: any RandomAccessCollection<Character>) -> String { String(x) + x.reversed().map { String($0) }.joined() + String(x.first ?? "a") }
func bd_b6(_ x: any Hashable, _ y: any Equatable, _ z: any Comparable) -> Bool { var h = Hasher(); x.hash(into: &h); return x.hashValue == h.finalize() }
func bd_b7(_ x: any CaseIterable.Type, _ y: any Strideable) -> Int { x.allCases.count }
func bd_b8(_ x: any Error & CustomStringConvertible) -> String { x.description + "\(x)" }
func bd_b9(_ x: [any Numeric]) -> [String] { x.map { "\($0.magnitude)" } }

// `S(1) { }` where no initializer takes the closure is `S(1).callAsFunction { }`.
enum CallAs {
    struct S { var n = 0; init() { }; init(_ n: Int) { self.n = n }; init(name: Int, _ n: Int = 2) { self.n = name + n }
        func callAsFunction(_ f: () -> Int) -> Int { f() + n }
        func callAsFunction(_ f: (Int) -> Int, other: (Int) -> Int) -> Int { f(n) + other(1) } }
    struct G<T> { var a: T; init(_ a: T) { self.a = a }; func callAsFunction<U>(_ f: (T) -> U) -> U { f(a) } }
    struct Q { init(_ f: () -> Void) { f() }; init(a: Int) { }; func callAsFunction(_ f: () -> Void) { f() } }
    struct R { var n = 0; func callAsFunction(b: Int = 4, _ f: () throws -> Void) rethrows -> R { try f(); return self } }
    enum Bad: Error { case a }
    static func t() throws {
        let a = S() { 1 }, b = S(3) { 2 }, c = S(name: 1) { 2 }, d = S { 4 }
        let e = S(1) { $0 } other: { $0 + 1 }
        let g = G(1) { $0 + 1 }, h = G("a") { [$0] }, i = G.init(2) { $0 + 5 }
        Q { }
        Q(a: 1) { }
        let k = R() { }, l = R(n: 2) { }.n
        let m = try R { throw Bad.a }
        let n: Int? = S() { 1 }, o = [S() { 1 }, S(2) { 3 }]
        let p = S() { S() { 2 } }, q = (S() { 1 }) + 2
        _ = (a, b, c, d, e, g, h, i, k, l, m, n, o, p, q)
    }
}

// An expression as a pattern says what the value is.
enum ValuePatterns {
    static func f1(_ n: Int) -> Bool { if case 1 = .max { return true }; return n == 1 }
    static func f3() -> Bool { if case 1.5 = 2 { return true }; return false }
    static func f4() -> Bool { if case 1 = 2 { return true }; if case "a" = "b" { return false }; return false }
    static func f5(_ c: Character) -> Bool { if case "a" = c { return true }; if case 1...3 = 2 { return false }; return false }
    static func f6() -> Bool { guard case UInt8(3) = .max else { return false }; while case 2 = 3 { break }; return true }
    static func f7() -> Int { let c = { () -> Int in if case 1 = .max { return 1 }; return 2 }; return c() }
    static func g<T>(_ a: Int) -> T? { nil }
    static func f8() -> Bool { if case 1 = g(1) { return true }; return false }
    static func f9() -> Bool { if case nil = g(1) as Int? { return true }; if case true = .random() { return true }; return false }
}

// Local variables with an opaque type.
enum LocalOpaques {
    static func f1(_ ys: [Int]) -> Int { let w: some Collection<Int> = ys; return w.count }
    static func f2(_ ys: [Int]) -> Int { let w: some Collection<Int> = ys.lazy.map { $0 + 1 }, v: some Sequence = ys.lazy.filter { $0 > 1 }; _ = v; return w.reduce(0, +) }
    static func f5(_ b: Bool) { var a: (some Comparable)? = b ? 1 : nil; a = nil; _ = a }
}

// Only a warning in swiftc.
@frozen enum FrozenInternal: UInt8, CaseIterable { case a }

// What a parameter asks of a generic parameter, with a word before its type.
enum ParameterSources {
    struct R1<S: IteratorProtocol<UInt8>> { var s: S }
    struct R2<S: IteratorProtocol> where S.Element == UInt8 { var s: S }
    struct R3<S: IteratorProtocol> { var s: S }
    static func a<S>(_ r: inout R1<S>) -> UInt8? { r.s.next() }
    static func b<S>(_ r: inout R2<S>) -> UInt8? { r.s.next() }
    static func c<S>(_ r: inout R3<S>) -> S.Element? { r.s.next() }
    static func d<T>(_ s: consuming Set<T>, _ d: borrowing [T: Int]) -> Int { s.count + d.count }
    static func e<T>(_ s: inout Set<T>, _ x: T) { s.insert(x) }
}
// `yield(x)` in a coroutine is the statement, elsewhere a call.
struct YieldCell { var y = 1, z = (1, 2)
    var x: Int { _read { yield(y) } _modify { yield(&y) } }
    var both: (Int, Int) { _read { yield (z) } _modify { yield(&z) } }
    subscript(i: Int) -> Int { _read { if i == 0 { yield(y) } else { yield(z.0 + i) } } _modify { defer { y += 1 }; yield(&z.1) } } }
func yield(_ x: Int) -> Int { x }
func yieldAll(_ c: inout YieldCell) -> Int { c.x += 1; c[1] = 4; c.both.0 = 3; return yield(c.x) + c[0] }
// An `if` or `switch` whose branches all throw is `()`.
enum NoValue: Error { case x }
func noValues(_ n: Int, _ b: Bool) throws { let v1 = switch n { case 1: throw NoValue.x; default: throw NoValue.x }; let v2 = if b { throw NoValue.x } else { throw NoValue.x }; let v3: Void = if b { throw NoValue.x } else { throw NoValue.x }; _ = v1; _ = (v2, v3) }
func someValues(_ n: Int, _ b: Bool) throws -> Int { let v = if b { switch n { case 1: throw NoValue.x; default: 3 } } else { throw NoValue.x }; return v }
// A pattern that says what a literal is, in a condition of a branch that is itself a value or in a closure.
func literalPatterns(_ i: Int) -> Bool {
    let a = if case 3... = 1 { true } else { false }, b = if case ...3 = 1, case 1...3 = i { 1 } else { 2 }
    let c = { if case 3... = 1 { return true }; return false }
    return if case 3... = 1 { a } else { b == 1 && c() }
}
// Which way of converting to an Optional is found first depends on what was tried before.
protocol TriedP { var p: Int { get } }
final class TriedC { func id<T>(_ t: T) -> T { t } }
func tried(_ x: some TriedP) -> Int { x.p }
func tried(_ x: any TriedP, k: Int = 1) -> any TriedP { x }
func triedAll(_ b: Bool, _ c: TriedC?, _ s: some TriedP, _ i: Int) {
    let r1: Int?? = b ? nil : c?.id(tried(s)); let r2: Int?? = b ? nil : c?.id(i); let r3: Int?? = b ? c?.id(1) : c?.id(i); _ = (r1, r2, r3)
}
// In a condition the parser takes `f(1)` and the closure after it for two calls.
struct InCondition { var a = [1]; func g(_ i: Int, _ f: (Int) -> Int) -> InCondition? { self }; subscript(i: Int, f: (Int) -> Bool) -> Int { i }
  static func make(_ i: Int, f: () -> Int) -> InCondition { InCondition() } }
func inCondition<T>(_ t: T, _ g: (T, Int) -> T) -> T { t }
func inConditions(_ t: InCondition, _ o: InCondition?, _ x: [Int]) -> Int {
    if t[1] { $0 > 1 } > 2 { }; if t.g(1) { $0 } != nil { }; if let u = t.g(2) { $0 + 1 } { _ = u }; if x.contains { $0 > 1 } { }
    if let u = o?.g(1) { $0 } { _ = u }; while inCondition(1) { $0 + $1 } > 3, x.isEmpty { }; guard inCondition(2) { a, b in a * b } == 4 else { return 0 }
    for i in x.reduce(into: [Int]()) { $0.append($1) } { _ = i }; for i in x.sorted(by: >) where inCondition(i) { $0 + $1 } > 1 { _ = i }
    switch inCondition("a") { a, _ in a } { case "a": break; default: break }
    let r = { z -> Int in if z > x.reduce(7) { $0 + $1 } { return z }; return 1 }; _ = r
    return if InCondition.make(1) { 2 }.a.count > 1 { 1 } else if case let n? = t.g(1) { $0 }?.a.first, n > 0 { n } else { 0 }
}

// The best variable to try next loses its default `Any`, or an integer literal among
// floating-point ones, also if a list of choices is tried instead: the elements' type is
// then decided before the closure's parameter.
enum LeftOut {
    class D: Hashable {
        static func == (a: D, b: D) -> Bool { a === b }
        func hash(into h: inout Hasher) {}
    }
    class N: D {}
    class M: D {}
    final class T: N {}
    static func two(_ a: N, _ b: N, _ d: N) -> Bool { [a, b].contains(where: { $0 == d }) }
    static func apart(_ a: N, _ b: M, _ d: N) -> Bool { [a, b].contains(where: { $0 == d }) }
    static func turned(_ a: N, _ b: N, _ d: N) -> Bool { [a, b].contains { $0 == d || d == $0 } }
    static func filtered(_ a: N, _ b: N, _ d: N) -> Int { [a, b].filter { $0 == d }.count }
    static func first(_ a: N, _ b: N, _ d: N) -> N? { [a, b].first { $0 == d } }
    static func values(_ a: N, _ b: N, _ d: N) -> [Int: N] { [1: a, 2: b].filter { $0.value == d } }
    static func below(_ a: N, _ b: T, _ d: T) -> Bool { [a, b, d].allSatisfy { $0 == d } }
    static func optional(_ a: N, _ b: N?, _ d: N) -> Bool { [a, b].contains { $0 == d } }
    static func mapped(_ a: N, _ b: N, _ d: N) -> Bool { [a, b].map { $0 }.contains { $0 == d } }
    static func above(_ a: N, _ b: N, _ d: D) -> Bool { [a, b].contains { x in x == d && x != a } }
    static func numbers(_ a: Double) -> Bool { [1, 2.5].contains { a * $0 > 1 } }
    static func most(_ a: Double) -> Double { max(1, 2.5, a * 2) - min(1, 0.5) }
}

// What says a variable's type first decides where it is looked for: constraints that have
// something new are worked through in their order, as swiftc does.
enum InOrder {
    class A: Equatable {
        var l: [B] { [] }
        static func == (a: A, b: A) -> Bool { a === b }
    }
    class B: A {}
    final class C: B {}
    enum N: Int { case a, b }
    static func index(_ a: [B], _ b: B, _ c: C) -> Int? { [a, [c, b]].firstIndex(of: a) }
    static func has(_ a: [C], _ c: C) -> Bool { [a, [c]].contains(a) }
    static func has(_ a: [B], _ c: C) -> Bool { [[c], a].contains([c]) }
    static func upcast(_ a: [C], _ b: B, _ c: C) -> Bool { zip([a], [[c, b]]).contains { $0.0 == $0.1 } }
    static func element(_ t: ([C], n: [C]), _ x: [[C]]) -> ([B], [B], [B]) { (t.0, t.n, x[0]) }
    // The statements inside decide the parameter's type, and nothing around them knows it.
    static func inside(_ n: N, _ i: Int8) {
        let a = Optional(.a).map { if $0 == N(rawValue: 1)! { 1 } else { 2 } }
        let b = Optional(.a).map { x in if n == .b { 0 } else if x == n { 1 } else { 2 } }
        let c = Optional(1).map { x in if x == i { 1 } else { 2 } }
        let d = Optional(1).map { x in if x > 0 { x } else { i } }
        let e = [1, 2].map { x in if i == x { "a" } else { "b" } }
        _ = (a, b, c, d, e)
    }
}

// Where the elements of an array are converted: at the name, the subscript or the `?` that gives it.
enum Upcasts {
    class B { var l: [C] { [] }; func m() -> [C] { [] } }
    final class C: B {}
    struct T { var t: ([C], n: [C]); var s: [[C]]; var o: [C]? { nil }; var all: T? { nil } }
    static func plain(_ t: ([C], n: [C]), _ b: C, _ u: T, _ w: Bool) {
        let a: [B] = t.0, c: [B] = b.l, d: [B] = b.m(), e: [B] = u.t.0, f: [B] = u.s[0], g: [B] = (t.n)
        let h: [B] = u.s.first!, i: [B] = w ? t.0 : b.l, j: [B] = u.s[0].map { $0 }, k: [B] = u.s.first ?? []
        let l: [String: B] = ["a": b] as [String: C], m: [B] = t.0 + b.l, n: Set<Int> = []
        _ = (a, c, d, e, f, g, h, i, j, k, l, m, n)
    }
    static func optional(_ u: T, _ o: T?, _ x: ([C], n: [C])?, _ s: [[C]]?) {
        let a: [B] = u.all!.s[0], b: [B] = u.o!, c: [B]? = o?.s[0], d: [B]? = o?.o, e: [B] = x!.1, f: [B]? = x?.0
        let g: [B] = (u.o)!, h: [B]? = s?.first, i: [B] = s![0], j: [B]? = u.o, k: [B]? = u.o!, l: [B]? = s?[0]
        let m: [B]? = u.s.first, n: [B]? = x?.n, p: [B]? = (u.o), q: [B]? = o.flatMap { $0.o }
        _ = (a, b, c, d, e, f, g, h, i, j, k, l, m, n, p, q)
    }
}

// A closure's parameter that something is done with inside: what is wanted of it there
// says nothing about the elements of a literal outside.
enum Inside {
    class A { var p = 1; var o: A? { nil } }
    final class B: A {}
    static func literal(_ b: B, _ w: Bool, _ s: [String]) {
        let c = [b, b].map { $0?.p }, d = [b, b].compactMap { $0?.p }, e = [b, A()].map { $0?.o?.p }
        let f = [b, A(), w ? b : B()].filter { $0?.p == 1 }
        let h: [Any] = [s.first, "x"].compactMap { if w { return $0 }; return nil }
        let i = [[b], []].map { $0?.count }, j = Set([1, 2]).map { ($0 as Int?)! }
        _ = (c, d, e, f, h, i, j)
    }
    // Where every branch throws there is no value, and `()` is what it is.
    enum E: Error { case e }
    static func run<T>(_ f: () throws -> T) rethrows -> T { try f() }
    static func branches(_ w: Bool) throws {
        let a: Any = if w { throw E.e } else { throw E.e }
        let b: Any? = switch w { case true: throw E.e; case false: throw E.e }
        let c: Any = if w { throw E.e } else { if w { throw E.e } else { throw E.e } }
        let d: Any = try run { if w { throw E.e } else { throw E.e } }
        let e: Any = try run { return if w { throw E.e } else { throw E.e } }
        let f = try [1].map { _ in if w { throw E.e } else { throw E.e } }
        let g: Int = try run { if w { throw E.e } else { throw E.e } }
        _ = (a, b, c, d, e, f, g)
    }
}

// Where a closure's result isn't written, and in a branch, an array literal isn't at once
// the array that is wanted: its elements can still be `Any`.
enum Open {
    static func a<T>(_ f: ([T]) -> [Double]) -> Bool { true }
    static func a<T>(_ f: ([Double]) -> [T]) -> Double { 1 }
    static func b<T>(_ f: ([T]) throws -> [T]) rethrows -> String { "" }
    static func c<K: Hashable, V>(_ f: ([K: V]) throws -> [K: V]) rethrows -> String { "" }
    static func d(_ f: (()) -> ()?) -> String { "" }
    static func d<T>(_ f: (T) -> ()?) -> Double { 1 }
    static func d<T>(_ f: (T) -> T) -> Int { 1 }
    static func e(_ f: () -> [Any]) -> Int { 1 }
    static func use(_ w: Bool, _ i: Int, _ l: [Int], _ m: [Int: Int]) {
        let v = a { x in let y = x; _ = y; return [] }
        let x = b { x in if w { [i, 2.5] } else { l.map { $0 } } }, y = b { x in if w { [i] } else { l } }
        let z = b { _ in return [i, 2.5] }, z2 = b { _ -> [Any] in [i, 2.5] }
        let c1 = c { _ in if w { [1: i, 2: "a"] } else { m } }, c2 = c { _ in return [1: 1, 2: 2.5] }
        // The only statement of a closure, as an expression, is one with what is around it.
        let d1 = d { x in switch w { case true: print(""); default: w } }, d2 = d { x in if w { () } else { print("") } }
        let e1 = e { if w { [] } else { [i, "a"] } }, e2: [Any] = if w { [i, "a"] } else { [] }
        _ = (v, x, y, z, z2, c1, c2, d1, d2, e1, e2)
    }
    // What the branches say of a closure's parameter is known outside of them.
    protocol P {}
    class A {}
    class B: A, P {}
    final class C: B {}
    static func f<T>(_ f: (T) -> UInt8) -> Int { 1 }
    static func f<T>(_ v: [T], _ f: ([Any]) -> [Int]) -> Double { 1 }
    static func f<T>(_ v: [Int], _ f: ([T]) -> [Double]) -> Int { 1 }
    static func g<T>(_ f: (() -> Int) -> T) -> Bool { true }
    static func g<T>(_ f: (T) -> (Int) -> Int) -> Double { 1 }
    static func g(_ f: ((Int) -> Int) -> (Int) -> Int?) -> Int { 1 }
    static func h(_ f: (Set<Int>) throws -> [Int]) rethrows -> Double { 1 }
    static func h<T>(_ f: ([T]) -> [Any]) -> String { "" }
    static func branches(_ w: Bool, _ i: Int, _ l: [Int]) {
        let a: Int = f { x in if w { x } else { x + 1 } }, b = f(l) { x in switch w { case true: x; default: x } }
        let c = g { x in if w { x } else { { $0 } } }, d = h { x in switch w { case true: [i, 2.5]; default: x } }
        _ = (a, b, c, d)
    }
    // `return` gives a `()`, which can be an `Any`.
    static func j(_ f: (Int) -> Any) -> Int { 1 }
    static func j<T>(_ f: (Int) throws -> T) rethrows -> Bool { true }
    static func k(_ f: (Int) -> Any?) {}
    static func m(_ v: AnyObject, _ f: (C) -> any P) -> Int { 1 }
    static func m<T>(_ v: B, _ f: (C?) -> T?) -> String { "" }
    static func returns(_ w: Bool, _ p: any P, _ v: B) {
        let a = j { x in _ = x; return }, b = j { x in if w { return }; return 1 }
        k { x in if w { return }; return }
        // Only what becomes an `Any` counts as that, not an `AnyObject`.
        let c = m(v) { x in let y = p; return y }
        // A `return` without a value in it says nothing about which function is better, either.
        let d = n { x in if w { return }; _ = x }
        _ = (a, b, c, d)
    }
    static func n(_ f: (String) throws -> Any) rethrows -> Int { 1 }
    static func n<T>(_ f: (String) -> T) -> Bool { true }
    // What a branch throws is what its closure throws, whatever is around the call.
    enum Bad: Error { case no }
    enum Worse: Error { case no, other }
    enum Node { case file([UInt8]), folder }
    static func at<T>(_ n: inout Node, _ f: (inout Node) throws(Bad) -> T) throws(Bad) -> T { try f(&n) }
    static func throwing(_ v: Node, _ w: Bool) -> Int? {
        var n = v
        do throws(Worse) {
            let c = try? at(&n) { (n) throws(Bad) in switch n { case .file(let b): b.count; case .folder: throw .no } }
            if c == nil { throw .other }
        } catch { return nil }
        return try? at(&n) { (n) throws(Bad) in if case .file(let b) = n { b.count } else { throw .no } }
    }
    static func inClosures(_ v: Node) throws(Bad) -> [Int] {
        var n = v
        let f = { (w: Bool) throws(Worse) in if w { 1 } else { throw .other } }
        let g = { (w: Bool) throws(Worse) -> Int in try { (u: Bool) throws(Worse) in if u { try f(u) } else { throw .no } }(w) }
        return try at(&n) { (n) throws(Bad) in if case .file = n { [(try? g(true)) ?? 0] } else { throw .no } }
    }
    // Only what is an argument itself is tried with other elements, not what a closure
    // gives or what is in a tuple.
    static func q<T>(_ a: T, _ b: (T, Int)) {}
    static func q2<T>(_ a: T, _ b: (T, T)) -> T { a }
    static func s<T>(_ a: T, _ g: () -> T) {}
    static func s2<T>(_ a: T, _ b: T, _ g: () -> T) {}
    static func s3<T>(_ g: () -> T, _ h: () -> T) -> T { g() }
    static func s4<T>(_ a: [T], _ b: T) {}
    class D: A {}
    static func elements(_ b: [B], _ d: [D], _ m: [String: B], _ n: [String: D]) {
        q([1], (["a"], 1)); q(b, (d, 1)); _ = q2(b, (d, d)); q(m, (n, 1))
        s2(b, d) { b }; s2(b, [D()]) { d }; s(b) { d }; s(m) { n }; s4([b], d); s4([[1]], ["a"])
        let x = s3({ b }, { d }), y: [A] = s3({ b }, { d })
        _ = (x, y)
    }
    // `type(of:)` is a call: its argument can be converted.
    static func u<T>(_ a: T, _ b: T) -> T { a }
    static func u2<T: AnyObject>(_ a: T.Type, _ b: T.Type) -> T? { nil }
    static func u3<T>(_ a: T.Type, _ b: T) -> T { b }
    static func types(_ a: A, _ c: C, _ i: Int, _ p: any P, _ w: Bool, _ l: [C]) {
        let x = [A.self, C.self].map { x in u(x, type(of: c)) }, y = [A.self, A.self].compactMap { x in u(type(of: c), x) }
        for r in l.map({ u(type(of: $0), type(of: a)) }) { _ = r }
        let z = [type(of: c), type(of: a)], v = u2(type(of: c), type(of: a)), s = u3(type(of: a), c)
        let up: A.Type = type(of: c), any: Any = type(of: c), m: (any P.Type)? = type(of: p), e = u(type(of: i), type(of: c))
        let f = { (w: Bool) in if w { return type(of: a) }; return type(of: c) }, t = w ? type(of: c) : type(of: a)
        _ = (x, y, z, v, s, up, any, m, e, f, t, type(of: c) == type(of: a), type(of: type(of: i)))
    }
}
