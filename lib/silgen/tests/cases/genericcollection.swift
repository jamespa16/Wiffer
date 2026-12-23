// A generic collection type with conditional conformances.
struct Stack<Element> { private var items: [Element] = []; var top: Element? { items.last }; mutating func push(_ e: Element) { items.append(e) }; mutating func pop() -> Element? { items.popLast() }; var count: Int { items.count } }
extension Stack: Sequence { func makeIterator() -> AnyIterator<Element> { var i = items.count; return AnyIterator { i -= 1; return i >= 0 ? self.items[i] : nil } } }
extension Stack where Element: Comparable { func largest() -> Element? { items.max() }; static func + (a: Stack, b: Stack) -> Stack { var s = a; for x in b.items { s.push(x) }; return s } }
extension Stack: ExpressibleByArrayLiteral { init(arrayLiteral elements: Element...) { items = elements } }
extension Stack: Equatable where Element: Equatable {}
func a() -> Int { var s: Stack = [1, 2, 3]; s.push(4); let t: Stack = s + ([9] as Stack); _ = s.pop(); return (t.largest() ?? 0) + s.count + (s == t ? 1 : 0) + s.reduce(0, +) }
