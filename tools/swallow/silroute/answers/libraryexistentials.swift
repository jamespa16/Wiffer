// A key path as `any Hashable`: the conformance is inherited from AnyKeyPath, a class of the
// library, so nothing but the existential says that the library's witnesses are needed.
struct Point { var x = 3; var y = 4 }
struct Line { var from = Point(); var to = Point() }
@inline(never) func say(_ s: StaticString, _ n: Int) { puts(s); puts(" "); printHex(UInt64(bitPattern: Int64(n))); newline() }
@inline(never) func hash(_ h: any Hashable) -> Int { h.hashValue }
@inline(never) func feed(_ h: any Hashable, _ n: Int) -> Int { var s = Hasher(); s.combine(n); h.hash(into: &s); return s.finalize() }
@inline(never) func end(_ b: Bool) -> KeyPath<Line, Int> { b ? \.to.x : \.from.x }
let x: KeyPath<Point, Int> = \.x, writable: WritableKeyPath<Point, Int> = \.x, y: KeyPath<Point, Int> = \.y
say("same", hash(x) == hash(writable) ? 1 : 0)
say("other", hash(x) == hash(y) ? 1 : 0)
say("as it is", hash(x) == x.hashValue ? 1 : 0)
say("longer", hash(end(true)) == hash(end(true)) ? 1 : 0)
say("other end", hash(end(true)) == hash(end(false)) ? 1 : 0)
say("into", feed(x, 1) == feed(writable, 1) ? 1 : 0)
say("into another", feed(x, 1) == feed(x, 2) ? 1 : 0)
let all: [any Hashable] = [x, y, end(true), 5]
say("in an array", all.map { hash($0) == hash(x) ? 1 : 0 }.reduce(0, +))
// Protocols without a default method: the table is AnyKeyPath's.
@inline(never) func count(_ a: [any _AppendKeyPath]) -> Int { a.count }
@inline(never) func count(_ a: [any Equatable]) -> Int { a.count }
say("without methods", count([x, writable, y] as [any _AppendKeyPath]))
say("equatable", count([x, writable] as [any Equatable]))
