// Instead of libwiffer for the programs in tools/swallow/silroute/answers: what they say
// goes to a page at a fixed address (SilLowerTests.swift), which starts with its length and argc.

let page = UnsafeMutablePointer<UInt64>(bitPattern: 0x1_0080_0000)!
var wifferArgc: Int { Int(page[1]) }
@inline(never) func put(_ c: UInt8) {
    let n = Int(page[0])
    UnsafeMutablePointer<UInt8>(bitPattern: 0x1_0080_0010)![n] = c
    page[0] = UInt64(n + 1)
}
func puts(_ s: StaticString) { let p = s.utf8Start; for i in 0 ..< s.utf8CodeUnitCount { put(p[i]) } }
func newline() { put(10) }
@inline(never) func printHex(_ v: UInt64) {
    puts("0x")
    for i in 0 ..< 16 { let d = UInt8(truncatingIfNeeded: v >> UInt64(60 - 4 * i)) & 15; put(d < 10 ? 48 + d : 87 + d) }
}
