// Calls of generic functions one of whose parameters is a member of another's type: what isn't
// known yet when the first argument is looked at.
struct Pt: Hashable { var x = 1, y = 2; var next: Pt { get { self } set { } }; subscript(i: Int) -> Int { i } }
func groups<S: Sequence, K: Hashable>(_ s: S, by key: KeyPath<S.Element, K>) -> [K: [S.Element]] { s.reduce(into: [:]) { $0[$1[keyPath: key], default: []].append($1) } }
func least<S: Sequence, K>(_ s: S, by key: KeyPath<S.Element, K>) -> K { fatalError() }
func whole<T, K>(_ s: T, by key: KeyPath<T, K>) -> K { s[keyPath: key] }
func each<T, K>(_ s: [T], by key: KeyPath<T, K>) -> K { s[0][keyPath: key] }
func ints<S: Sequence>(_ s: S, by key: KeyPath<S.Element, Int>) { }
func mapped<S: Sequence, K>(_ s: S, by f: (S.Element) -> K) -> [K] { s.map(f) }
func before<S: Sequence, K>(by key: KeyPath<S.Element, K>, _ s: S) -> K { fatalError() }
func same<S: Collection>(_ s: S, _ key: WritableKeyPath<S.Element, S.Element>) { }
func has<S: Sequence>(_ s: S, _ e: S.Element) -> Bool where S.Element: Equatable { s.contains(e) }
func pick<S: Sequence>(_ s: S, _ f: (S.Element, S.Element) -> Bool) -> S.Element { fatalError() }
func grown<C: RangeReplaceableCollection>(_ c: C, _ more: [C.Element]) -> C { c + more }
func paths(_ names: [String], _ p: Pt) {
    _ = groups(["ant", "bee", "crab"], by: \.count)
    _ = groups(["ant", "bee"] as Set, by: \.first)
    _ = groups([1, 2, 3], by: \.description)
    _ = groups(names, by: \.count)
    _ = least([1], by: \.description)
    _ = least([1.5], by: \.description)
    _ = least(["a"], by: \String.count)
    _ = least(["a"], by: \.self)
    _ = least([(1, "a")], by: \.1)
    _ = least([[1, 2]], by: \.[0])
    _ = least([p, Pt()], by: \.next.x)
    _ = least([p], by: \.[3])
    _ = least([.init()] as [String], by: \.count)
    _ = least(1...3, by: \.description)
    _ = least("abc", by: \.isLetter)
    _ = least(["a": 1], by: \.key)
    _ = whole(p, by: \.next.y)
    _ = whole([1, 2], by: \.count)
    _ = each([1], by: \.description)
    ints(["a"], by: \.count)
    ints([p], by: \.x)
    _ = before(by: \.count, ["a", "b"])
    _ = before(by: \.x, [p])
    same([p], \.next)
}
func closures(_ names: [String], _ p: Pt) {
    _ = mapped([1, 2]) { $0 + 1 }
    _ = mapped([1, 2]) { Double($0) }
    _ = mapped([1, 2], by: \.description)
    _ = mapped(["a"], by: \.count).reduce(0, +)
    _ = mapped([p, Pt()]) { ($0.x, $0.y) }
    _ = mapped(zip(names, 1...)) { "\($0)\($1)" }
    _ = mapped([[1], []]) { $0.first }
    _ = has([1, 2], 3)
    _ = has([1, 2], 2.5)
    _ = has([1, nil], 2)
    _ = has("abc", "a")
    _ = has([p], .init())
    _ = pick([1, 2], <)
    _ = pick([1, 2]) { $0 > $1 }
    _ = pick(["a"], { $0.count < $1.count })
    _ = grown([1], [2, 3])
    _ = grown("a", ["b"])
    _ = grown([], [1])
}
class Base { }
final class Leaf: Base { }
func upcasts(_ c: [Leaf], _ o: [Leaf]?, _ an: Any, _ b: Bool, _ d: [String: Leaf]) {
    let _: [Base] = c as [Leaf]
    let _: [Base] = an as! [Leaf]
    let _: [Base] = b ? c as [Leaf] : (c)
    let _: [Base] = (o ?? c) as [Leaf]
    let _: [Base] = c + c as [Leaf]
    let _: [String: Base] = d as [String: Leaf]
    let _: [Bool?] = [an is Leaf] as [Bool]
    _ = has([1] as [Int], nil)
}
