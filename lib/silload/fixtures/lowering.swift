// How function types and what holds them are lowered: every generic function type that is
// stored has a pattern of its own (`@substituted`).

public class Item { var n = 0 }

struct Unfold<Element, State> {
    var state: State
    let next: (inout State) -> Element?
    var last: ((Element, State) -> Element)?
    let use: (consuming State, borrowing State) -> ()
    let check: ((Element) -> Bool, Int) throws -> [Element]
    mutating func step() -> Element? { next(&state) }
    func done(_ e: Element) -> Element { last?(e, state) ?? e }
    func call(_ f: (Element) -> Bool) throws -> Int { try check(f, 1).count }
}

enum Action<T> { case run((T) -> T), pair(first: () -> T, (T, Int)), none }

struct Holder<T> { var value: T; var type: T.Type }

func run<T>(_ a: Action<T>, _ x: T) -> T {
    switch a {
    case .run(let f): return f(x)
    case .pair(let f, let y): return y.1 == 0 ? f() : y.0
    case .none: return x
    }
}

public func concrete(_ i: Item) -> Int {
    var u = Unfold<Int, Item>(state: i, next: { $0.n += 1; return $0.n }, last: { $0 + $1.n }, use: { _, _ in }, check: { f, n in f(n) ? [n] : [] })
    let a = u.step() ?? 0
    let h = Holder<(Int) -> Int>(value: { $0 + a }, type: ((Int) -> Int).self)
    let o: ((Int) -> Int)? = h.value
    let list: [() -> Int] = [{ a }, { i.n }]
    return u.done(o!(1)) + list[0]() + run(.run({ $0 + 1 }), 2) + run(.pair(first: { 1 }, (2, 3)), 4)
}

func typed<E: Error, T>(_ f: () throws(E) -> T) throws(E) -> T { try f() }
enum Failure: Error { case bad(Int) }
public func throwing(_ i: Int) -> Int {
    do throws(Failure) { return try typed { () throws(Failure) in if i > 1 { throw .bad(i) }; return i } } catch { return 0 }
}

func each<each T>(_ x: repeat each T, with f: (repeat each T) -> Int) -> Int { f(repeat each x) }
func pairs<each T, each U>(_ x: (repeat (each T, each U))) -> (repeat (each U, each T)) {
    (repeat { ($0.1, $0.0) }(each x))
}
public func packs(_ i: Item) -> Int { each(1, i, with: { $0 + $1.n }) }

struct Token: ~Copyable { var id: Int; let owner: Item?; deinit { print("") } }
enum Slot: ~Copyable { case empty, full(Token, Int) }
func take(_ t: consuming Token) -> Int { t.id }
func swap(_ t: inout Token, with f: (inout Token, consuming Token) -> ()) { f(&t, Token(id: 1, owner: nil)) }
func fits(_ i: consuming Item, _ s: consuming Slot) -> Int {
    switch consume s { case .empty: return i.n; case .full(let t, let n): return take(t) + n }
}
public func tokens(_ i: Item) -> Int {
    var t = Token(id: 2, owner: i)
    swap(&t) { a, b in a.id = b.id }
    return fits(i, .full(t, 2))
}

func name<T: ~Copyable & ~Escapable>(_ t: T.Type) -> Bool { (t as any (~Copyable & ~Escapable).Type) == (Int.self as any (~Copyable & ~Escapable).Type) }
public func names() -> Bool { name(Item.self) }

public func labelled(_ list: inout [(key: Int, item: Item)]) -> (key: Int, item: Item) { list.removeLast() }
public func reversed(_ x: [Int], _ y: UnsafeMutableBufferPointer<Int>) -> Int { x.reversed()._copyContents(initializing: y).1 }

struct Refs<T: AnyObject> { let f: (T) -> T; let g: (T?, inout T) -> (); let h: (T.Type, [T]) -> T?
  func go(_ t: T) -> T { var u = f(t); g(t, &u); return h(T.self, [u])! } }
struct Keys<K: Hashable> { let f: (K, [K: Int]) -> Set<K>; func go(_ k: K) -> Int { f(k, [k: 1]).count } }
protocol Figure { associatedtype U: Equatable; func area() -> U }
struct Plan<S: Figure> { let s: S; let f: (S, S.U, [S.U]) -> S.U; let own: (Plan<S>) -> Plan<S>; let m: (S) -> any Figure.Type
  func go() -> Bool { f(own(self).s, s.area(), []) == s.area() } }
struct Pointers<T> { let f: (UnsafeMutablePointer<T>, (T, T), T.Type) -> (T, Int); let t: @convention(thin) (T) -> T
  let nested: ((T) -> (T) -> T) -> [T]; let maybe: (((T) -> T)?) -> ((T) -> T)?
  func go(_ x: T, _ p: UnsafeMutablePointer<T>) -> T { _ = t(f(p, (x, x), T.self).0); return maybe({ $0 })!(nested({ a in { b in a } })[0]) } }
struct Owned<T: ~Copyable>: ~Copyable { let f: (consuming T) -> T; let g: (borrowing T, inout T) -> Int
  func go(_ t: consuming T) -> T { var u = f(t); let v = f(u); u = f(v); return u } }
struct Pair<T, U> { let p: (Pair<U, T>) -> Pair<T, U>?; let q: (Result<T, any Error>) -> T?
  func go(_ x: Pair<U, T>) -> Pair<T, U>? { p(x) } }
struct Sq: Figure { func area() -> Int { 1 } }
public func all(_ i: Item, _ p: UnsafeMutablePointer<Int>) -> Bool {
  let r = Refs<Item>(f: { $0 }, g: { a, b in b = a! }, h: { t, l in l.first })
  return r.go(i) === i && Keys<Int>(f: { k, d in Set(d.keys) }).go(1) == 1
}

struct Words { var `repeat`: Int; let `default`: Bool; static let `class` = 1; func `in`() -> Int { self.repeat + Words.class } }
func words(_ n: Int) -> Int { Words(repeat: n, default: true).in() }
struct Listed { var list: [(id: Int, run: (Item) -> ())]; mutating func drop(_ i: Int) { list.removeAll { $0.id == i } } }

// What the standard library had and our programs hadn't.

enum Trouble: Error { case early(offset: Int), late(Int), none }

func trouble(_ t: Trouble) -> Int {
    switch t {
    case .early(offset: let n): return n
    case .late(let n): return n
    case .none: return Trouble.early(offset: 1) == t ? 0 : 1
    }
}

func == (a: Trouble, b: Trouble) -> Bool {
    if case .early(let m) = a, case .early(let n) = b { return m == n }
    return false
}

func identity<T>(_ x: T) -> T { x }
func metatypes<T>(_ x: T) -> Bool {
    _ = identity(T.self)
    let kept: T.Type? = identity(Optional(T.self))
    return kept != nil && identity(Int.self) == Int.self
}

struct Stack<Element> {
    var items: [Element] = []
    // A box with a list of parameters for each depth.
    mutating func push<S: Sequence>(all s: S) where S.Element == Element {
        var rest = s.makeIterator()
        let next = { rest.next() }
        while let x = next() { items.append(x) }
    }
    mutating func push(some s: some Sequence<Element>) {
        var rest = s.makeIterator()
        while let x = rest.next() { items.append(x) }
    }
}

protocol Buffered: RandomAccessCollection where Indices == Range<Int> {}
extension Buffered {
    // `Index` is `Indices.Element`, so Int.
    func fromStart(_ n: Int) -> Int { startIndex + n + identity(endIndex) }
}

func plain(_ n: Int) -> Int { n }
func thinly() -> Int { identity(plain as @convention(thin) (Int) -> Int)(1) + identity(Optional(plain as @convention(thin) (Int) -> Int))!(2) }
