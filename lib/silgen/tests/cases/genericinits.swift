// Initialisers with parameters of their own in a generic type that has initial values.
struct Bag<E: Hashable> { var c: [E: Int] = [:]; var l: [E] = []
 init<S: Sequence>(a s: S) where S.Element == E { for e in s { l.append(e) } }
 init<S: Sequence>(b s: S) where S.Element == E { l += s }
 init<S: Sequence>(g s: S) where S.Element == E { for e in s { c[e] = 1 } }
 init<S: Sequence>(h s: S) where S.Element == E { for e in s { c[e, default: 0] += 1 } }
 mutating func i<S: Sequence>(_ s: S) where S.Element == E { for e in s { c[e, default: 0] += 1 } }
 mutating func j(_ s: [E]) { for e in s { c[e, default: 0] += 1 } }
 init(k s: [E]) { for e in s { c[e, default: 0] += 1 } }
}
