struct E1: Error { var n = 0 }
func thr(_ x: Int, _ l: inout [Int]) throws(E1) -> Int { if x > 3 { throw E1(n: x) }; l.append(x); return x }
final class Q {
    var unread = 0
    let limit: Int
    var f: (UnsafeMutableBufferPointer<UInt8>) -> Int = { _ in 0 }
    var aliases: [Int: (parameters: [Int], type: Q?, isLibrary: Bool)] = [:]
    init(_ a: Int, mode: Bool, read: @escaping (UnsafeMutableBufferPointer<UInt8>) -> Int) { limit = a; f = read }
    convenience init(_ a: Int, _ t: [UInt8]) {
        var at = 0
        self.init(a, mode: true) { out in at += t.count; return at }
    }
    func add(_ text: [UInt8]) {
        text.withUnsafeBufferPointer { b in
            var l: [Int] = []
            while l.count < 3 {
                do { _ = try thr(b.count, &l) } catch {
                    unread += 1
                    if l.count > 2 { l.removeLast() }
                }
                if l.count == 2 { l.append(3) }
            }
        }
    }
    func add2(_ text: [UInt8]) -> Int {
        text.withUnsafeBufferPointer { b in
            var l: [Int] = []
            do { return try thr(b.count, &l) } catch { return 7 }
        }
    }
    func ext(_ t: Int) -> Bool {
        var t = t
        for _ in 0 ..< 8 {
            guard let a = aliases[t], a.type != nil, a.type!.limit != t else { break }
            t = a.type!.limit == 3 ? a.type!.limit : a.parameters.count
        }
        guard let a = aliases[t], !a.isLibrary else { return false }
        return true
    }
}
func lits(_ x: Int, _ l: inout [Int]) throws(E1) -> [Int] {
    var a = [try thr(x, &l)]
    while a.count < 3 { a.append(try thr(x, &l)) }
    return a
}
func rep(_ x: Int, _ l: inout [Int]) throws(E1) {
    let from = l.count
    repeat {
        if x == from { break }
        l.append(try thr(x, &l))
        if l.count != 2 { break }
    } while true
    l.append(9)
}
struct Fl { static let a = 1, b = 2; let k = 3 }
func meta(_ x: Int, _ c: Int) -> Int {
    var r = 0
    for i in 0..<c {
        if i > 0 { r += 1 }
        let f = Fl.self
        if x & f.a != 0 { r += 2 }
        if x & f.b != 0 { r += 2 }
    }
    return r
}
struct U {
    var starts: [Int] = []
    mutating func compute(_ insts: ArraySlice<Int>, _ body: Q, numbers: Int) {
        var have = false
        [1, 2].withUnsafeBufferPointer { args in
            func each(_ i: Int, _ use: (Int) -> Void) {
                if body.limit < numbers { use(args[i]) }
                if !have { have = true; use(insts.count) }
            }
            for i in insts { each(i) { starts[$0] += 1 } }
            for n in 0..<numbers { starts[n] += 1 }
        }
    }
}
func gens(_ x: StaticString) -> Int {
    var n = 0
    for (s, k) in [("a", 1), ("b", 2)] as [(StaticString, Int)] { n += k + s.utf8CodeUnitCount }
    for s: StaticString in ["a", "b"] { n += s.utf8CodeUnitCount }
    for s in ["a", "b", "c"] as [StaticString] where s.utf8CodeUnitCount > 1 { n += 1 }
    return n
}
