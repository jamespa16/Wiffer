// A scheduler of components, composed functions, places given by closures.
@preconcurrency protocol Comp: AnyObject { var deps: [any Comp] { get }; func run() -> Bool }
extension Comp { var deps: [any Comp] { [] } }
final class CA: Comp { var n = 0; func run() -> Bool { n += 1; return n < 3 } }
final class CB: Comp { unowned let a: CA; init(_ a: CA) { self.a = a }; var deps: [any Comp] { [a] }; func run() -> Bool { a.n % 2 == 0 } }
final class Sched { private var q: [any Comp] = []; private var seen: [any Comp] = []; weak var last: (any Comp)?
 func add(_ c: any Comp) { guard !seen.contains(where: { $0 === c }) else { return }; seen.append(c); c.deps.forEach(add); q.append(c) }
 func go() -> Int { var n = 0; while !q.isEmpty, n < 100 { let c = q.removeFirst(); last = c; n += 1; if c.run() { q.append(c) } }; return n }
 func find<T: Comp>(_: T.Type) -> T? { for case let c as T in q { return c }; return nil } }
func a() -> Int { let s = Sched(), x = CA(); s.add(CB(x)); s.add(x); let y = s.find(CA.self) === x; return s.go() + (y ? 100 : 0) + (s.last === x ? 1 : 0) }
protocol Plug { associatedtype In; associatedtype Out = In; func call(_ x: In) -> Out }
struct Then<A: Plug, B: Plug>: Plug where A.Out == B.In { let a: A, b: B; func call(_ x: A.In) -> B.Out { b.call(a.call(x)) } }
struct Fn<I, O>: Plug { let f: (I) -> O; func call(_ x: I) -> O { f(x) } }
extension Plug { func then<B: Plug>(_ b: B) -> Then<Self, B> where B.In == Out { Then(a: self, b: b) }; func callAsFunction(_ x: In) -> Out { call(x) }; var boxed: Fn<In, Out> { Fn(f: call) } }
func b() -> String { let p = Fn { (x: Int) in x + 1 }.then(Fn { "\($0)" }).then(Fn { $0 + "!" }); return p(1) + p.boxed(2) }
@dynamicMemberLookup struct Ref<T> { let get: () -> T; let set: (T) -> Void; var v: T { get { get() } nonmutating set { set(newValue) } }; subscript<U>(dynamicMember k: WritableKeyPath<T, U>) -> Ref<U> { Ref<U>(get: { v[keyPath: k] }, set: { var x = v; x[keyPath: k] = $0; v = x }) } }
