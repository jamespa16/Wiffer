// /bin/alloc: real Swift allocation in ring 3 (Array, String, Dictionary,
// class instances, large blocks), freed and redone a few rounds, then a
// checksum that doesn't depend on Dictionary order or the hash seed.
// The expected value is checked by the harness and the kernel selftest.
// libwiffer's memmove, memcpy, memset and memcmp are checked against byte loops, too.

final class Node {
    let value: Int
    var next: Node?
    init(_ value: Int, _ next: Node?) { self.value = value; self.next = next }
}

func round() -> UInt64 {
    var total: UInt64 = 0
    var arrays: [[Int]] = []
    for i in 0..<200 {
        var a: [Int] = []
        for j in 0..<(i * 10) { a.append(i * j) }
        arrays.append(a)
    }
    for a in arrays { for x in a { total &+= UInt64(x) } }

    var d: [String: Int] = [:]
    for i in 0..<2000 { d["key\(i)"] = i * i }
    for (k, v) in d { total &+= UInt64(v) &+ UInt64(k.utf8.count) }
    d.removeAll()

    var s = ""
    for i in 0..<1000 { s += String(i) }
    total &+= UInt64(s.utf8.count)

    var head: Node? = nil
    for i in 0..<5000 { head = Node(i, head) }
    while let n = head { total &+= UInt64(n.value); head = n.next }

    let big = [UInt8](repeating: 7, count: 1 << 20)
    var sum: UInt64 = 0
    for b in big { sum &+= UInt64(b) }
    total &+= sum
    return total
}

@_extern(c, "memmove") func cMemmove(_ d: UnsafeMutableRawPointer, _ s: UnsafeRawPointer, _ n: Int) -> UnsafeMutableRawPointer
@_extern(c, "memcpy") func cMemcpy(_ d: UnsafeMutableRawPointer, _ s: UnsafeRawPointer, _ n: Int) -> UnsafeMutableRawPointer
@_extern(c, "memset") func cMemset(_ d: UnsafeMutableRawPointer, _ v: Int32, _ n: Int) -> UnsafeMutableRawPointer
@_extern(c, "memcmp") func cMemcmp(_ a: UnsafeRawPointer, _ b: UnsafeRawPointer, _ n: Int) -> Int32

/// How often libwiffer's memory functions (start.S) differ from byte loops: small sizes,
/// every alignment, overlapping and not.
func memoryErrors() -> UInt64 {
    let room = 420
    let a = UnsafeMutablePointer<UInt8>.allocate(capacity: room), b = UnsafeMutablePointer<UInt8>.allocate(capacity: room)
    defer { a.deallocate(); b.deallocate() }
    func pattern(_ i: Int) -> UInt8 { UInt8(truncatingIfNeeded: i &* 7 &+ i >> 5 &+ 3) }
    func fill() { for i in 0 ..< room { a[i] = pattern(i); b[i] = pattern(i) } }
    func differ() -> UInt64 {
        for i in 0 ..< room where a[i] != b[i] { return 1 }
        return 0
    }
    var bad: UInt64 = 0
    for n in 0 ... 100 {
        for from in 136 ..< 144 {
            for distance in [-105, -65, -33, -32, -31, -9, -8, -7, -1, 0, 1, 7, 8, 9, 31, 32, 33, 64, 110] {
                fill()
                let to = from + distance
                for i in 0 ..< n { b[to + i] = pattern(from + i) }
                if cMemmove(a + to, a + from, n) != UnsafeMutableRawPointer(a + to) { bad += 1 }
                bad += differ()
            }
            fill()
            for i in 0 ..< n { b[i + 8] = pattern(from + i) }
            if cMemcpy(a + 8, a + from, n) != UnsafeMutableRawPointer(a + 8) { bad += 1 }
            bad += differ()
            fill()
            for i in 0 ..< n { b[from + i] = 0xa5 }
            if cMemset(a + from, 0x1a5, n) != UnsafeMutableRawPointer(a + from) { bad += 1 }
            bad += differ()
            fill()
            if cMemcmp(a + from, b + from, n) != 0 { bad += 1 }
            for i in 0 ..< n { // the first difference decides, whatever comes after it
                b[from + i] ^= 0x80
                b[from + n - 1] ^= 0x01
                let less = a[from + i] < b[from + i], c = cMemcmp(a + from, b + from, n), d = cMemcmp(b + from, a + from, n)
                if less ? c >= 0 || d <= 0 : c <= 0 || d >= 0 { bad += 1 }
                b[from + i] = a[from + i]
                b[from + n - 1] = a[from + n - 1]
            }
        }
    }
    return bad
}

/// "é" as one character and as "e" with a combining accent: they are equal, and one key. The
/// library decomposes them for that, with tables that are linked in (libswiftUnicodeDataTables.a).
/// Made of bytes here, so that no compiler compares them.
func textLine() -> String {
    var one: [UInt8] = [0xc3], two: [UInt8] = [0x65, 0xcc]
    one.append(0xa9); two.append(0x81)
    let a = String(decoding: one, as: UTF8.self), b = String(decoding: two, as: UTF8.self)
    var counts: [String: Int] = [:]
    for (i, x) in [a, b, "e", b, a].enumerated() { counts[x, default: 0] += 1 << i }
    let set: Set<String> = [b, a, "e"]
    return "\(a == b) \(a == "e") \(counts.count) \(counts[a] ?? -1) \(counts[b] ?? -1) \(set.count) \(set.contains(a))"
}

var checksum: UInt64 = 0
for _ in 0..<3 { checksum &+= round() }
let wrong = memoryErrors() // (makes the checksum a wrong one, too)
if wrong != 0 { print("alloc: \(wrong) errors of memmove, memcpy, memset or memcmp"); checksum &+= wrong }
print("alloc: text \(textLine())")
print("alloc: checksum \(checksum)")
