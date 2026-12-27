// Statements, patterns, closures, errors and accessors, and what they leave to the
// compiler to work out. statements.facts comes from swiftc.

enum Token { case end, number(Int), name(String, line: Int), pair(left: Int, right: Int); indirect case list([Token]) }
enum Failure: Error { case empty, bad(Int) }
struct Other: Error { var code = 1 }

func patterns(_ t: Token, _ o: Int?, _ list: [Int?], _ pair: (Int, Bool)) -> Int {
    switch t {
    case .end: break
    case .number(let n) where n > 3: return n
    case .number(0), .number(1...2): return 0
    case let .name(text, line: l): return text.utf8.count + l
    case .pair(left: let a, right: 5), .pair(let a, _): return a
    case .list(let all): for case .number(let n) in all { return n }
    default: return -1
    }
    switch pair { case (0, true): return 1; case (let n, false): return n; case (_, true): break }
    switch o { case 1?: return 1; case let x?: return x; case nil: break }
    switch o { case .some(let x) where x < 0: return x; case .some, .none: break }
    if case .number(let n) = t, n != 0 { return n }
    guard let o, o > 0, case let half = o / 2 else { return list.count }
    for case let x? in list where x != half { return x }
    for (i, x) in list.enumerated() { if let x { return i + x } }
    var total = 0, i = 0
    while let last = list.dropFirst(i).first { total += last ?? 0; i += 1; if i > 10 { break } else { continue } }
    repeat { total -= 1 } while total > 100
    outer: for a in 0..<3 { for b in stride(from: 0, to: 10, by: 2) { if a * b > 5 { break outer }; if b == 2 { continue outer } } }
    return total
}

func fail(_ n: Int) throws -> Int { if n < 0 { throw Failure.bad(n) }; return n }
func typed(_ n: Int) throws(Failure) -> Int { guard n > 0 else { throw .empty }; return n }
func twice<E: Error>(_ f: (Int) throws(E) -> Int) throws(E) -> Int { try f(1) + f(2) }
func again(_ f: () throws -> Int) rethrows -> Int { try f() }

func errors() -> Int {
    do { _ = try typed(1) } catch { switch error { case .empty: return 1; case .bad(let n): return n } }
    do { return try fail(1) } catch Failure.empty { return 2 } catch let f as Failure { _ = f; return 3 } catch { _ = error }
    let a = try? fail(2), b = try! typed(3), c = twice { $0 * 2 }, d = again { 4 }, e = (try? twice(typed)) ?? 0
    return (a ?? 0) + b + c + d + e
}

final class Counter {
    var count = 0 { didSet { if count > oldValue { changes += 1 } } }
    private(set) var changes = 0
    lazy var text: String = "count \(count)"
    static let shared = Counter()
    var doubled: Int { get { count * 2 } set { count = newValue / 2 } }
    subscript(_ i: Int, plus n: Int = 0) -> Int { get { count + i + n } set { count = newValue - i } }
    func each(_ f: (Int) -> Void) { for i in 0..<count { f(i) } }
    func later() -> () -> Int { { [weak self] in self?.count ?? 0 } }
}

func closures(_ c: Counter, _ words: [String]) -> Int {
    var sum = 0
    c.each { sum += $0 }
    c.each { i in let twice = i * 2; if twice > 3 { sum += twice } }
    let add: (Int, Int) -> Int = { $0 + $1 }, longest = words.max { $0.utf8.count < $1.utf8.count }, sorted = words.sorted(by: >)
    let lengths = words.map { word -> Int in var n = 0; for _ in word.utf8 { n += 1 }; return n }
    let mixed = words.compactMap { w -> UInt8? in if w.isEmpty { return nil }; return w.utf8.first }
    func local(_ n: Int) -> Int { n <= 0 ? sum : local(n - 1) + lengths.count }
    let size = if sorted.isEmpty { 0 } else if sorted.count > 5 { 5 } else { sorted.count }
    let kind: UInt8 = switch size { case 0: 1; case 1, 2: 2; default: UInt8(size) }
    c.doubled += 2; c[1] = 3; c[1, plus: 2] -= 1
    let copy = { [sum, n = c.count] in sum + n }
    defer { sum = 0 }
    return add(sum, local(3)) + (longest?.count ?? 0) + mixed.count + Int(kind) + copy() + c.later()() + "a\(size)b\(words[0], c.text)".utf8.count
}
extension DefaultStringInterpolation { mutating func appendInterpolation(_ a: String, _ b: String) { appendInterpolation(a); appendLiteral(b) } }

struct Stack<Element> {
    private var items: [Element] = []
    var isEmpty: Bool { items.isEmpty }
    init() {}
    init(_ first: Element) { items = [first] }
    init?(all: [Element]) { if all.isEmpty { return nil }; self.init(all[0]); for x in all.dropFirst() { push(x) } }
    mutating func push(_ x: Element) { items.append(x) }
    mutating func pop() -> Element? { items.popLast() }
    func map<T>(_ f: (Element) -> T) -> Stack<T> { var out = Stack<T>(); for x in items { out.push(f(x)) }; return out }
}
extension Stack: Sequence { func makeIterator() -> IndexingIterator<[Element]> { items.makeIterator() } }
extension Stack where Element: Comparable { func largest() -> Element? { var best = items.first; for x in items { if let b = best, x > b { best = x } }; return best } }
func stacks() -> Int { var s = Stack(1); s.push(2); var n = 0; for x in s { n += x }; for y in s.map({ Double($0) }) { n += Int(y) }; return n + (s.largest() ?? 0) + (Stack(all: [1])?.map { $0 + 1 }.largest() ?? 0) }
// Where the `~=` of a pattern is, what an `unsafe` goes around, and `true` behind a `try`.
struct PatM: Equatable { var a = 1; init(_ a: Int = 1) {}; func f() -> PatM { self }; subscript(i: Int) -> PatM { self }; static let s = PatM() }
struct PatG<T> { init(_ a: Int) {} }
struct PatE: Error {}
func ~= <T>(a: PatG<T>, b: Int) -> Bool { true }
func ~= (a: Any.Type, b: Int) -> Bool { true }
func patTry(_ x: Int) throws -> Int { x }
func patOwn(_ x: Int) throws(PatE) -> Int { x }
func patAuto(_ x: @autoclosure () throws -> Int) -> Int { 1 }
func patPlace(_ x: Int, _ b: Int, _ m: PatM, _ l: [Int], _ o: Int?) throws -> Int {
    if case try patTry(1) = x { return 1 }
    if case try (patTry(1)) = x { return 2 }
    if case try patTry(1) + 1 = x { return 3 }
    if case try (patTry(b) + 1) = x { return 4 }
    if case try m.f().a = x { return 5 }
    if case try m[1].f() = m { return 6 }
    if case try l[0] = x { return 7 }
    if case try o! = x { return 8 }
    if case try -b = x { return 9 }
    if case (try patTry(b)).self = x { return 10 }
    if case b.self = x { return 11 }
    if case l[0].self = x { return 12 }
    if case PatM.s.self = m { return 13 }
    if case Int?.self = x { return 14 }
    if case Swift.Int.self = x { return 15 }
    if case PatG<Int>.self = x { return 16 }
    if case PatG<Int>(1) = x { return 17 }
    if case (patAuto)(1) = x { return 18 }
    if case ({ b })() = x { return 19 }
    if case try! patTry(1) = x { return 20 }
    if case (try? patOwn(1)) = o { return 21 }
    return 0
}
func patUnsafe(_ x: Int, _ b: Int, _ o: Int?) throws -> Int {
    if case unsafe b = x { return 1 }
    if case unsafe b + 1 = x { return 2 }
    if case try unsafe b = x { return 3 }
    if case unsafe try patTry(b) = x { return 4 }
    if case (unsafe b, 1) = (x, b) { return 5 }
    if case unsafe nil = o { return 6 }
    for case unsafe -b in [x] { return 7 }
    switch x { case unsafe b: return 8; default: return 0 }
}
func patBool(_ x: Bool, _ o: Bool?) throws -> Int {
    if case try (true) = x { return 1 }
    if case unsafe false = o { return 2 }
    if case true.self = x { return 3 }
    if case try! false = x { return 4 }
    switch x { case try true: return 5; case unsafe try false: return 6 }
}
func patCaught(_ x: Int) -> Int { do { if case try! patTry(1) = x { return 1 } } catch { }; if case patAuto(try patTry(1)) = x { return 2 }; return 3 }
