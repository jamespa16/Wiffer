// Each kind of key path component once (lib/sillower/slw_keypaths.swift), all from one type
// to `Int`: small enough for lib/sillower/fixtures. keypaths.swift has the combinations.

@inline(never) func say(_ what: StaticString, _ x: Int) { puts(what); puts(" "); printHex(UInt64(bitPattern: Int64(x))); newline() }

final class Node { var n = 1; var twice: Int { get { n * 2 } set { n = newValue / 2 } } }
struct Part {
    var a: UInt8 = 9; let k = 2; var b = 3; var t: (UInt8, Int) = (4, 5); var node = Node(); var maybe: Int? = nil
    var half: Int { get { b / 2 } set { b = newValue * 2 } }
    var sum: Int { b + k }
    subscript(i: Int) -> Int { get { b * i } set { b = newValue - i } }
}
@inline(never) func get(_ r: Part, _ k: KeyPath<Part, Int>) -> Int { r[keyPath: k] }
@inline(never) func set(_ r: inout Part, _ k: WritableKeyPath<Part, Int>, _ v: Int) { r[keyPath: k] = v }
@inline(never) func index(_ i: Int) -> WritableKeyPath<Part, Int> { \.[i] }
@inline(never) func same(_ a: KeyPath<Part, Int>, _ b: KeyPath<Part, Int>) -> Int { a == b ? 1 : 0 }

@inline(never) func run() {
    var p = Part()
    say("let", get(p, \.k)); say("computed", get(p, \.sum)); say("index", get(p, index(7)))
    set(&p, \.b, 20); say("field", p.b)
    set(&p, \.t.1, 21); say("element", p.t.1 + Int(p.t.0) * 256)
    set(&p, \.half, 22); say("setter", p.b)
    set(&p, index(1), 24); say("index set", p.b)
    set(&p, \.node.n, 25); say("class", p.node.n)
    set(&p, \.node.twice, 52); say("nonmutating", p.node.n)
    p.maybe = 27
    set(&p, \.maybe!, get(p, \.maybe!) + 1); say("force", p.maybe ?? 0)
    say("same", same(\.b, \.b) + 2 * same(\.b, \.half) + 4 * same(index(1), index(1)) + 8 * same(index(1), index(2)))
}
run()
