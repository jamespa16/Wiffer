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
