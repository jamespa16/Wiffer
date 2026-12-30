enum IE: Error { case mal, b }
struct BR { var n = 0; mutating func dec() -> Int { n -= 1; return n } }
func dp(_ br: inout BR, _ total: Int) throws(IE) -> [Int] {
    var px = [Int](repeating: 0, count: total), ca = [Int](repeating: 0, count: 4)
    var i = 0
    try px.withUnsafeMutableBufferPointer { (out: inout UnsafeMutableBufferPointer<Int>) throws(IE) in
        try ca.withUnsafeMutableBufferPointer { (cp: inout UnsafeMutableBufferPointer<Int>) throws(IE) in
            while i < total {
                let s = br.dec()
                if s < 0 { throw IE.mal }
                out[i] = s; cp[s & 3] = i
                i += 1
            }
        }
    }
    return px
}
func dq(_ br: inout BR, _ total: Int) throws(IE) -> [Int] {
    var px = [Int](repeating: 0, count: total)
    try px.withUnsafeMutableBufferPointer { (out: inout UnsafeMutableBufferPointer<Int>) throws(IE) in
        if total < 0 { throw IE.mal }
        out[0] = br.dec()
    }
    try px.withUnsafeMutableBufferPointer { (out) throws(IE) in
        if total < 0 { throw .b }
        out[1] = br.dec()
    }
    return px
}
func ld(_ p: UnsafePointer<UInt8>) -> UInt32 { UInt32(p[0]) }
func words(_ nonce: [UInt8]) -> (UInt32, UInt32, UInt32) {
    nonce.withUnsafeBufferPointer { p in (ld(p.baseAddress!), ld(p.baseAddress! + 4), ld(p.baseAddress! + 8)) }
}
func words2(_ nonce: [UInt8]) -> (UInt32, String) {
    nonce.withUnsafeBufferPointer { p in
        if p.count == 3 { return (1, "a") }
        return (ld(p.baseAddress!), "\(p.count)")
    }
}
struct CK { var k: (UInt32, UInt32, UInt32); var s: (String, Int)
    init(words w: [UInt32]) { k = (w[0], w[1], w[2]); s = ("a", 1); s = ("b", w.count) }
    mutating func set(_ a: String) { s = (a, 2); s.0 = a; (k.0, k.1) = (3, 4) }
}
final class NI {
    var d = 0
    @inline(never) func render(_ x: Int?, _ y: Bool) { defer { d -= 1 }; if y || d > 3 { d += x ?? 7 }; func loc() -> Int { d }; d = loc(); let f = { [d] in d + 1 }; d = f() }
    @inline(__always) func aw(_ y: Bool) { defer { d -= 1 }; if y || d > 3 { d = 1 }; func loc() -> Int { d }; d = loc(); let f = { [d] in d + 1 }; d = f() }
}
struct Tq { var h: (UInt64, String) = Tq.mk(); var g: (Int, (String, Int))
    static func mk() -> (UInt64, String) { (1, "a") }
    static func ge<T>(_ t: T) -> (T, (T, Int)) { (t, (t, 1)) }
    init() { g = (1, ("b", 2)) }
    init(_ x: Int) { let (a, b) = Tq.ge(x); var (c, (d, _)) = Tq.ge("s"); c = "\(a)"; d = c + "\(b.0)"; g = (a, (d, b.1)); var e = Tq.ge("z"); e.0 = "y"; (g.1.0, _) = Tq.ge(d); h = Tq.mk() }
}
func rdx(_ n: Int) -> [UInt8] { [UInt8](unsafeUninitializedCapacity: n) { p, c in p[0] = UInt8(n); c = 1 } }
