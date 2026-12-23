// A generic list of nodes with weak references, a sequence in an extension.
final class List<T> { final class Node { var v: T; var next: Node?; weak var prev: Node?; init(_ v: T) { self.v = v } }; var head: Node?, tail: Node?, count = 0
 func push(_ v: T) { let n = Node(v); if let t = tail { t.next = n; n.prev = t } else { head = n }; tail = n; count += 1 }
 func pop() -> T? { guard let h = head else { return nil }; head = h.next; if head == nil { tail = nil }; h.next = nil; count -= 1; return h.v }
 func reverse() { var c = head; swap(&head, &tail); while let n = c { c = n.next; let p = n.prev; n.prev = n.next; n.next = p } } }
extension List: Sequence { struct It: IteratorProtocol { var n: Node?; mutating func next() -> T? { defer { n = n?.next }; return n?.v } }; func makeIterator() -> It { It(n: head) } }
extension List where T == Int { var sum: Int { reduce(0) { $0 + $1 } } }
func a() -> Int { let l = List<Int>(); for i in 0..<5 { l.push(i) }; l.reverse(); let p = l.pop() ?? 0, m = l.max() ?? 0, f = l.first { $0 > 2 } ?? 0; return l.sum + p + m + f + l.count }
