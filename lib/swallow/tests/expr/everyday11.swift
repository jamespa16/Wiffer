// A text buffer: pieces, undo, patterns, styled ranges.
struct Pieces: RandomAccessCollection, MutableCollection, RangeReplaceableCollection {
    typealias Element = UInt8
    struct Piece { var bytes: ArraySlice<UInt8>; var isOriginal = true }
    struct Index: Comparable, Strideable {
        var offset: Int
        static func < (l: Index, r: Index) -> Bool { l.offset < r.offset }
        func distance(to other: Index) -> Int { other.offset - offset }
        func advanced(by n: Int) -> Index { .init(offset: offset + n) }
    }
    private var pieces: [Piece] = []
    private(set) var count = 0
    init() {}
    var startIndex: Index { Index(offset: 0) }
    var endIndex: Index { Index(offset: count) }
    private func find(_ at: Index) -> (piece: Int, inside: Int) {
        var rest = at.offset
        for (i, p) in pieces.enumerated() { if rest < p.bytes.count { return (i, p.bytes.startIndex + rest) }; rest -= p.bytes.count }
        return (pieces.count, rest)
    }
    subscript(position: Index) -> UInt8 {
        get { let (p, i) = find(position); return pieces[p].bytes[i] }
        set { let (p, i) = find(position); pieces[p].bytes[i] = newValue; pieces[p].isOriginal = false }
    }
    mutating func replaceSubrange<C: Collection>(_ range: Range<Index>, with new: C) where C.Element == UInt8 {
        func split(_ at: Index) -> Int {
            let (p, i) = find(at)
            guard p < pieces.count, i > pieces[p].bytes.startIndex else { return p }
            let tail = pieces[p].bytes[i...]
            pieces[p].bytes = pieces[p].bytes[..<i]
            pieces.insert(Piece(bytes: tail, isOriginal: pieces[p].isOriginal), at: p + 1)
            return p + 1
        }
        let end = split(range.upperBound), before = pieces.count
        let start = split(range.lowerBound)
        pieces.replaceSubrange(start..<(end + pieces.count - before), with: new.isEmpty ? [] : [Piece(bytes: ArraySlice(new), isOriginal: false)])
        count += new.count - range.count
    }
}
extension Pieces: ExpressibleByStringLiteral { init(stringLiteral s: StaticString) { self.init(); s.withUTF8Buffer { append(contentsOf: $0) } } }
extension Pieces: Equatable, Hashable {
    static func == (a: Pieces, b: Pieces) -> Bool { a.count == b.count && a.elementsEqual(b) }
    func hash(into h: inout Hasher) { for b in self { h.combine(b) } }
}
extension Collection {
    func splitted(by test: (Element) throws -> Bool) rethrows -> [SubSequence] {
        var out: [SubSequence] = [], from = startIndex, at = startIndex
        while at != endIndex { if try test(self[at]) { out.append(self[from..<at]); formIndex(after: &at); from = at } else { formIndex(after: &at) } }
        out.append(self[from...])
        return out
    }
    subscript(safe i: Index) -> Element? { indices.contains(i) ? self[i] : nil }
}
extension Sequence where Element: Hashable {
    var counts: [Element: Int] { reduce(into: [:]) { $0[$1, default: 0] += 1 } }
    func unique() -> some Sequence<Element> { var seen = Set<Element>(); return filter { seen.insert($0).inserted } }
}
extension Sequence { func sorted<T: Comparable>(on path: KeyPath<Element, T>, _ order: (T, T) -> Bool = { $0 < $1 }) -> [Element] { sorted { order($0[keyPath: path], $1[keyPath: path]) } } }

protocol Matcher { func match(_ text: Pieces.SubSequence) -> Pieces.Index? }
struct Literal: Matcher { let bytes: [UInt8]; func match(_ t: Pieces.SubSequence) -> Pieces.Index? { t.starts(with: bytes) ? t.startIndex.advanced(by: bytes.count) : nil } }
struct OneOf: Matcher { let test: (UInt8) -> Bool; func match(_ t: Pieces.SubSequence) -> Pieces.Index? { t.first.map(test) == true ? t.index(after: t.startIndex) : nil } }
struct Many<M: Matcher>: Matcher {
    let one: M; var atLeast = 0
    func match(_ text: Pieces.SubSequence) -> Pieces.Index? {
        var at = text.startIndex, n = 0
        while let next = one.match(text[at...]), next > at { (at, n) = (next, n + 1) }
        return n >= atLeast ? at : nil
    }
}
struct Then<A: Matcher, B: Matcher>: Matcher { let a: A, b: B; func match(_ t: Pieces.SubSequence) -> Pieces.Index? { a.match(t).flatMap { b.match(t[$0...]) } } }
struct Either: Matcher { let all: [any Matcher]; func match(_ t: Pieces.SubSequence) -> Pieces.Index? { all.lazy.compactMap { $0.match(t) }.first } }
extension Matcher where Self == OneOf { static var digit: OneOf { .init { 48...57 ~= $0 } }; static func byte(_ b: UInt8) -> Self { OneOf { $0 == b } } }
extension Matcher where Self == Literal { static func word(_ s: String) -> Literal { Literal(bytes: Array(s.utf8)) } }
extension Matcher {
    func then<M: Matcher>(_ next: M) -> Then<Self, M> { Then(a: self, b: next) }
    func many(_ n: Int = 0) -> Many<Self> { Many(one: self, atLeast: n) }
    static func | (a: Self, b: some Matcher) -> Either { Either(all: [a, b]) }
}
class Edit {
    let range: Range<Pieces.Index>; fileprivate(set) var text: [UInt8]
    init(_ range: Range<Pieces.Index>, _ text: some Sequence<UInt8>) { self.range = range; self.text = .init(text) }
    func apply(to b: inout Pieces) -> Edit {
        let old = b[range]
        let undo = Edit(range.lowerBound..<range.lowerBound.advanced(by: text.count), old)
        b.replaceSubrange(range, with: text)
        return undo
    }
    func merged(with next: Edit) -> Edit? { nil }
}
class Insertion: Edit {
    convenience init(at i: Pieces.Index, _ s: String) { self.init(i..<i, s.utf8) }
    override func merged(with next: Edit) -> Edit? {
        guard let next = next as? Insertion, next.range.lowerBound == range.lowerBound.advanced(by: text.count) else { return super.merged(with: next) }
        return Insertion(range, text + next.text)
    }
}
final class Group: Edit {
    var parts: [Edit] = []
    override func apply(to b: inout Pieces) -> Edit { let g = Group(range, []); g.parts = parts.map { $0.apply(to: &b) }.reversed(); return g }
}
struct Style: OptionSet, Hashable { let rawValue: UInt8; static let bold = Style(rawValue: 1 << 0), italic = Self(rawValue: 1 << 1), link: Style = [.bold, .init(rawValue: 4)] }
struct Runs<Value: Equatable> {
    private var runs: [(end: Int, value: Value)] = []
    var isEmpty: Bool { runs.isEmpty }
    subscript(at: Int) -> Value? { runs.first { at < $0.end }?.value }
    mutating func add(_ value: Value, count: Int) {
        let end = (runs.last?.end ?? 0) + count
        if let last = runs.indices.last, runs[last].value == value { runs[last].end = end } else { runs.append((end, value)) }
    }
    func map<T>(_ f: (Value) throws -> T) rethrows -> Runs<T> { var out = Runs<T>(); var from = 0; for (end, v) in runs { out.add(try f(v), count: end - from); from = end }; return out }
}
extension Runs where Value: OptionSet, Value.Element == Value { func covering(_ s: Value) -> Int { runs.count { $0.value.isSuperset(of: s) } } }
final class Document {
    enum Failure: Error { case readOnly, outside(Int, count: Int) }
    private(set) var text = Pieces() { didSet { version += 1; onChange.forEach { $0(self) } } }
    private var undos: [Edit] = [], redos: [Edit] = []
    private(set) var version = 0
    var isReadOnly = false, onChange: [(Document) -> Void] = []
    var selection: Range<Int>? { didSet { if let s = selection, s.upperBound > text.count { selection = oldValue.flatMap { $0.upperBound <= text.count ? $0 : nil } } } }
    func perform(_ edit: Edit) throws(Failure) {
        if isReadOnly { throw .readOnly }
        guard edit.range.upperBound <= text.endIndex else { throw .outside(edit.range.upperBound.offset, count: text.count) }
        undos.append(edit.apply(to: &text)); redos.removeAll()
    }
    @discardableResult func undo() -> Bool { swap(&undos, &redos); defer { swap(&undos, &redos) }; return redo() }
    @discardableResult func redo() -> Bool { guard let edit = redos.popLast() else { return false }; undos.append(edit.apply(to: &text)); return true }
    func ranges(of m: some Matcher) -> [Range<Pieces.Index>] {
        var out: [Range<Pieces.Index>] = [], at = text.startIndex
        while at < text.endIndex {
            if let end = m.match(text[at...]), end > at { out.append(at..<end); at = end } else { at = text.index(after: at) }
        }
        return out
    }
    func replaceAll(_ m: some Matcher, _ make: (Pieces.SubSequence) throws -> String) rethrows -> Int {
        let found = ranges(of: m), group = Group(text.startIndex..<text.startIndex, [])
        group.parts = try found.reversed().map { r in Edit(r, try make(text[r]).utf8) }
        do { try perform(group) } catch .readOnly { return -1 } catch { return -2 }
        return found.count
    }
}
func highlight(_ d: Document) -> Runs<Style> {
    var runs = Runs<Style>()
    let number = OneOf.digit.many(1), word = OneOf { (97...122).contains($0) || $0 == UInt8(ascii: "_") }.many(1)
    var at = d.text.startIndex
    while let c = d.text[safe: at] {
        let rest = d.text[at...]
        let (style, end): (Style, Pieces.Index) = switch c {
        case _ where number.match(rest) != nil: (.bold, number.match(rest)!)
        case UInt8(ascii: "a")...UInt8(ascii: "z"): (.italic, word.match(rest) ?? at)
        case UInt8(ascii: "@"): ([.link, .italic], rest.firstIndex(of: 32) ?? d.text.endIndex)
        default: ([], d.text.index(after: at))
        }
        runs.add(style, count: d.text.distance(from: at, to: end))
        at = end
    }
    return runs
}
func check() throws -> [String] {
    let d = Document(), log = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    log.initialize(to: 0)
    defer { log.deinitialize(count: 1); log.deallocate() }
    d.onChange.append { [weak d] in log.pointee += $0 === d ? 1 : 0 }
    try d.perform(Insertion(at: d.text.endIndex, "let x_1 = 42 @home 7"))
    let n = try d.replaceAll(.digit.many(1).then(.byte(32).many())) { s in guard s.count < 9 else { throw Document.Failure.readOnly }; return "<\(s.count)>" }
    d.undo(); d.redo(); d.undo()
    d.selection = 0..<3; d.selection = 5..<500
    let lines = d.text.splitted { $0 == 32 }.map { String(decoding: $0, as: UTF8.self) }
    let runs = highlight(d), depth = runs.map(\.rawValue)
    let best = d.text.counts.sorted(on: \.value, >).prefix(2).map { String(UnicodeScalar($0.key)) }
    let same: Pieces = "let"
    return lines + best + ["\(n)", "\(runs.covering(.bold))", "\(depth[0] ?? 9)", "\(d.selection?.count ?? 0)", "\(same == Pieces(d.text.prefix(3)))", "\(log.pointee)", "\(Array(d.text.unique()).count)"]
}
