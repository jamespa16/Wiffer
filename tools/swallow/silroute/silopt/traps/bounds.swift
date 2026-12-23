// Loops over arrays, some of which run out of bounds: `bounds <shape> <count> <from> <to> <more>`.
// traps.sh runs each with ranges that trap at the first, a middle or the last index, are empty,
// or overflow.

@inline(never) func say(_ v: Int) { print(v, terminator: " ") }
@inline(never) func number(_ k: Int) -> Int {
    let args = Process.args
    if k >= args.count { return 0 }
    var n = 0, isNegative = false
    for c in args[k].utf8 { if c == 45 { isNegative = true } else { n = n &* 10 &+ Int(c - 48) } }
    return isNegative ? 0 &- n : n
}
final class Item {
    let n: Int
    /// What the last reference does when it goes.
    nonisolated(unsafe) static var onEnd: (() -> Void)?
    init(_ n: Int) { self.n = n }
    deinit { Item.onEnd?() }
}
final class Holder {
    var list: [Int], other: [Int]
    init(_ l: [Int], _ o: [Int]) { list = l; other = o }
    @inline(never) func shrink() { if !list.isEmpty { list.removeLast() } }
}
struct Two { var a: [Int], b: [Int] }
nonisolated(unsafe) var shared: [Int] = []
@inline(never) func shrinkShared() { if shared.count > 1 { shared.removeLast() } }

// What the loops do is not known where they are called, and the other way around.
@inline(never) func sum(_ a: [Int], _ x: Int, _ y: Int) -> Int { var s = 0; for i in x ..< y { s = s &* 3 &+ a[i] }; return s }
@inline(never) func each(_ a: [Int], _ x: Int, _ y: Int) { for i in x ..< y { say(a[i]) } }
@inline(never) func through(_ a: [Int], _ x: Int, _ y: Int) { for i in x ... y { say(a[i]) } }
@inline(never) func offset(_ a: [Int], _ x: Int, _ y: Int, _ k: Int) { for i in x ..< y { say(i); say(a[i + k]) } }
@inline(never) func wrapping(_ a: [Int], _ x: Int, _ y: Int, _ k: Int) { for i in x ..< y { say(i); say(a[i &+ k]) } }
@inline(never) func before(_ a: [Int], _ x: Int, _ y: Int) { for i in x ..< y { say(a[i - 1]) } }
@inline(never) func after(_ a: [Int], _ x: Int, _ y: Int) { for i in x ..< y { say(a[i + 1]) } }
@inline(never) func sometimes(_ a: [Int], _ x: Int, _ y: Int) { for i in x ..< y { say(i); if i % 3 == 1 { say(a[i]) } } }
@inline(never) func guarded(_ a: [Int], _ x: Int, _ y: Int) { for i in x ..< y { if i >= 0 && i < a.count { say(a[i]) } } }
@inline(never) func leaves(_ a: [Int], _ x: Int, _ y: Int, _ k: Int) { for i in x ..< y { if i == k { break }; say(a[i]) } }
@inline(never) func returns(_ a: [Int], _ x: Int, _ y: Int, _ k: Int) -> Int { for i in x ..< y { if a[i] == k { return i }; say(i) }; return -1 }
@inline(never) func shrinks(_ a: inout [Int], _ x: Int, _ y: Int, _ k: Int) { for i in x ..< y { say(a[i]); if i == k { a.removeLast() } } }
@inline(never) func grows(_ a: inout [Int], _ x: Int, _ y: Int) { for i in x ..< y { say(a[i]); a.append(i) } }
@inline(never) func replaced(_ a: inout [Int], _ b: [Int], _ x: Int, _ y: Int, _ k: Int) { for i in x ..< y { say(a[i]); if i == k { a = b } } }
@inline(never) func writes(_ a: inout [Int], _ x: Int, _ y: Int) { for i in x ..< y { a[i] = i; say(a[i]) } }
@inline(never) func swaps(_ a: inout [Int], _ x: Int, _ y: Int) { for i in x ..< y { a.swapAt(i, 0); say(a[0]) } }
@inline(never) func rows(_ a: inout [[Int]], _ x: Int, _ y: Int) {
    for i in 0 ..< a.count { for j in x ..< y { say(a[i][j]); if j == 1 && i == 1 { a[i].removeLast() } } }
}
@inline(never) func rowEnds(_ a: inout [[Int]], _ x: Int, _ y: Int) { for i in x ..< y { say(a[0][i]); a[0] = [i] } }
@inline(never) func slice(_ a: ArraySlice<Int>, _ x: Int, _ y: Int) { for i in x ..< y { say(a[i]) } }
@inline(never) func sliceCount(_ a: ArraySlice<Int>) { for i in 0 ..< a.count { say(a[i]) } }
@inline(never) func contiguous(_ a: ContiguousArray<Int>, _ x: Int, _ y: Int) { for i in x ..< y { say(a[i]) } }
@inline(never) func pairs(_ a: [Int], _ b: [Int]) { for i in 0 ..< a.count { say(a[i]); say(b[i]) } }
@inline(never) func whileLoop(_ a: [Int], _ x: Int, _ y: Int) { var i = x; while i < y { say(a[i]); i += 1 } }
@inline(never) func untilLoop(_ a: [Int], _ x: Int, _ y: Int) { var i = x; while i != y { say(a[i]); i += 1 } }
@inline(never) func strides(_ a: [Int], _ x: Int, _ y: Int) { for i in stride(from: x, to: y, by: 2) { say(a[i]) } }
@inline(never) func backwards(_ a: [Int], _ x: Int, _ y: Int) { for i in (x ..< y).reversed() { say(a[i]) } }
@inline(never) func global(_ x: Int, _ y: Int) { for i in x ..< y { say(shared[i]); shrinkShared() } }
@inline(never) func globalQuiet(_ x: Int, _ y: Int) -> Int { var s = 0; for i in x ..< y { s = s &* 3 &+ shared[i] }; return s }
@inline(never) func field(_ h: Holder, _ x: Int, _ y: Int) { for i in x ..< y { say(h.list[i]); h.shrink() } }
@inline(never) func fields(_ h: Holder, _ x: Int, _ y: Int) { for i in x ..< y { say(h.list[i]); h.other.append(i); h.list[i] = i } }
@inline(never) func alias(_ h: Holder, _ g: Holder, _ x: Int, _ y: Int) { for i in x ..< y { say(h.list[i]); if !g.list.isEmpty { g.list.removeLast() } } }
@inline(never) func two(_ t: inout Two, _ x: Int, _ y: Int) { for i in x ..< y { say(t.a[i]); if !t.b.isEmpty { t.b.removeLast() }; if i == 1 { t = Two(a: t.b, b: t.a) } } }
@inline(never) func twice(_ a: [Int], _ x: Int, _ y: Int) { say(a[x]); say(a[y]); say(a[x]); say(a[y]) }
@inline(never) func twiceChanged(_ a: inout [Int], _ x: Int) { say(a[x]); a.removeLast(); say(a[x]) }
@inline(never) func items(_ a: [Item], _ x: Int, _ y: Int) { for i in x ..< y { say(a[i].n) } }
@inline(never) func itemsEnd(_ a: inout [Item], _ x: Int, _ y: Int) { for i in x ..< y { say(shared[i]); a[i] = Item(i) } }
@inline(never) func invariant(_ a: [Int], _ x: Int, _ y: Int, _ k: Int) { for i in x ..< y { say(i); say(a[k]) } }
@inline(never) func literal(_ a: [Int]) { for i in 0 ... 4 { say(a[i]) } }
@inline(never) func spanLoop(_ a: [Int], _ x: Int, _ y: Int) { let s = a.span; for i in x ..< y { say(s[i]) } }
@inline(never) func spanCount(_ a: [Int]) { let s = a.span; for i in 0 ..< s.count { say(s[i]) } }
@inline(never) func fixed(_ a: InlineArray<4, Int>, _ x: Int, _ y: Int) { for i in x ..< y { say(a[i]) } }
@inline(never) func triangle(_ a: [Int], _ x: Int, _ y: Int) { for i in x ..< y { for j in i ..< y { say(a[j]) } } }
@inline(never) func innerEnd(_ a: [Int], _ x: Int, _ y: Int) { for i in x ..< y { var j = i; while j > 0 { say(a[j - 1]); j -= 1 } } }

let shape = number(1), count = number(2), x = number(3), y = number(4), k = number(5)
var a: [Int] = []
for i in 0 ..< count { a.append(i * 7 + 1) }
let b = Array(a.dropLast(2))
switch shape {
case 0: say(sum(a, x, y))
case 1: each(a, x, y)
case 2: through(a, x, y)
case 3: offset(a, x, y, k)
case 4: wrapping(a, x, y, k)
case 5: before(a, x, y)
case 6: after(a, x, y)
case 7: sometimes(a, x, y)
case 8: guarded(a, x, y)
case 9: leaves(a, x, y, k)
case 10: say(returns(a, x, y, k * 7 + 1))
case 11: shrinks(&a, x, y, k)
case 12: grows(&a, x, y)
case 13: replaced(&a, b, x, y, k)
case 14: writes(&a, x, y)
case 15: swaps(&a, x, y)
case 16: var r = [a, a, b]; rows(&r, x, y)
case 17: var r = [a]; rowEnds(&r, x, y)
case 18: slice(a[min(1, count)...], x, y)
case 19: sliceCount(a[min(k, count)...])
case 20: contiguous(ContiguousArray(a), x, y)
case 21: pairs(a, b); pairs(b, a)
case 22: whileLoop(a, x, y)
case 23: untilLoop(a, x, y)  // From behind `y` it runs into the end of the array.
case 24: strides(a, x, y)
case 25: backwards(a, x, y)
case 26: shared = a; global(x, y)
case 27: shared = a; say(globalQuiet(x, y))
case 28: field(Holder(a, b), x, y)
case 29: fields(Holder(a, b), x, y)
case 30: let h = Holder(a, b); alias(h, h, x, y)
case 31: var t = Two(a: a, b: b); two(&t, x, y)
case 32: twice(a, x, y)
case 33: twiceChanged(&a, x)
case 34: items(a.map { Item($0) }, x, y)
case 35: shared = a; Item.onEnd = { shrinkShared() }; var list = a.map { Item($0) }; itemsEnd(&list, x, y); Item.onEnd = nil
case 36: invariant(a, x, y, k)
case 37: literal(a)
case 38: spanLoop(a, x, y)
case 39: spanCount(a)
case 40: fixed([3, 1, 4, 1], x, y)
case 41: triangle(a, x, y)
case 42: innerEnd(a, x, y)
default: puts("no such shape")
}
puts("done\n")
