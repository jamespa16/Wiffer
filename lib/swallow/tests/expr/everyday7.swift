// Compiler-like code: interned types, indices, work lists, tables of functions.
struct ID<Tag>: Hashable, Comparable { var raw: Int32; static func < (a: Self, b: Self) -> Bool { a.raw < b.raw }; static var none: Self { .init(raw: -1) }; var isNone: Bool { self == .none } }
enum TyTag {}; enum FnTag {}; typealias Ty = ID<TyTag>; typealias Fn = ID<FnTag>
struct Table<Tag, Row> { private var rows: [Row] = []; subscript(_ i: ID<Tag>) -> Row { _read { yield rows[Int(i.raw)] } _modify { yield &rows[Int(i.raw)] } }
  @discardableResult mutating func add(_ r: Row) -> ID<Tag> { rows.append(r); return .init(raw: Int32(rows.count - 1)) }; var ids: some Sequence<ID<Tag>> { rows.indices.lazy.map { ID<Tag>(raw: Int32($0)) } } }
enum Shape: Hashable { case int(bits: Int, signed: Bool), ptr(Ty), tuple([Ty]), fn([Ty], to: Ty), never
  var parts: [Ty] { switch self { case .int, .never: []; case .ptr(let t): [t]; case .tuple(let ts): ts; case let .fn(ps, to: r): ps + [r] } } }
final class Pool { private var table = Table<TyTag, Shape>(); private var known: [Shape: Ty] = [:]; private(set) lazy var void = make(.tuple([])); lazy var bool: Ty = { [unowned self] in self.make(.int(bits: 1, signed: false)) }()
  func make(_ s: Shape) -> Ty { if let t = known[s] { return t }; let t = table.add(s); known[s] = t; return t }
  func map(_ t: Ty, _ f: (Ty) -> Ty?) -> Ty { if let new = f(t) { return new }; return switch table[t] { case .int, .never: t; case .ptr(let p): make(.ptr(map(p, f))); case .tuple(let ts): make(.tuple(ts.map { map($0, f) })); case .fn(let ps, let r): make(.fn(ps.map { p in map(p, f) }, to: map(r, f))) } }
  func text(_ t: Ty) -> String { func list(_ ts: some Collection<Ty>) -> String { "(" + ts.map(text).joined(separator: ", ") + ")" }
    switch table[t] { case .int(1, _): return "Bool"; case .int(let n, signed: let s): return "\(s ? "" : "U")Int\(n)"; case .ptr(let p): return "*\(text(p))"; case .tuple(let ts) where ts.isEmpty: return "()"; case .tuple(let ts): return list(ts); case .fn(let ps, let r): return "\(list(ps)) -> \(text(r))"; case .never: return "!" } }
  func depth(_ t: Ty) -> Int { var most = 0, work = [(t, 1)]; while let (at, n) = work.popLast() { most = max(most, n); work += table[at].parts.map { ($0, n + 1) } }; return most } }
protocol Pass: AnyObject { static var name: StaticString { get }; init(_ pool: Pool); func run(_ f: inout Body) -> Bool }
extension Pass { static func make(_ p: Pool) -> any Pass { Self(p) } }
struct Body { struct Block { var ops: [Op] = []; var next: [Int] = [] }; var blocks: [Block] = [.init()]; var at = 0 }
indirect enum Op { case const(Int), add(Op, Op), call(Fn, [Op]), br(Int), ret(Op?)
  func fold() -> Op { switch self { case .add(.const(let a), .const(let b)): return .const(a &+ b); case .add(let a, let b): let x = a.fold(), y = b.fold(); if case (.const(0), let z) = (x, y) { return z }; if case .const = x, case .const = y { return Op.add(x, y).fold() }; return .add(x, y)
    case .call(let f, let xs): return .call(f, xs.map { $0.fold() }); case .ret(let x?): return .ret(x.fold()); case .const, .br, .ret(nil): return self } } }
final class Fold: Pass { static let name: StaticString = "fold"; let pool: Pool; required init(_ p: Pool) { pool = p }; func run(_ f: inout Body) -> Bool { for i in f.blocks.indices { for j in f.blocks[i].ops.indices { f.blocks[i].ops[j] = f.blocks[i].ops[j].fold() } }; return true } }
final class Drop: Pass { class var name: StaticString { "drop" }; init(_ p: Pool) {}; func run(_ f: inout Body) -> Bool { let n = f.blocks.count; var seen: Set = [0], work = [0]; while let i = work.popLast() { work.append(contentsOf: f.blocks[i].next.filter { seen.insert($0).inserted }) }
  f.blocks = zip(f.blocks, f.blocks.indices).compactMap { seen.contains($1) ? $0 : nil }; return f.blocks.count != n } }
let passes: [(name: StaticString, make: (Pool) -> any Pass)] = [(Fold.name, Fold.make), (Drop.name, Drop.make)]
func drive(_ f: inout Body, _ pool: Pool, limit: Int = .max) -> Int { var rounds = 0; repeat { rounds += 1 } while passes.map({ $0.make(pool) }).reduce(false, { $1.run(&f) || $0 }) && rounds < limit; return rounds }
func order(_ next: [[Int]]) -> [Int] { var out: [Int] = [], state = [UInt8](repeating: 0, count: next.count); var stack: [(node: Int, i: Int)] = [(0, 0)]; state[0] = 1
  while !stack.isEmpty { let top = stack.count - 1; if stack[top].i < next[stack[top].node].count { let n = next[stack[top].node][stack[top].i]; stack[top].i += 1; if state[n] == 0 { state[n] = 1; stack.append((n, 0)) } } else { out.append(stack.removeLast().node) } }; return out.reversed() }
func hash(_ s: some StringProtocol) -> UInt64 { s.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 } }
func edges(_ b: Body) -> [Int: Set<Int>] { Dictionary(grouping: b.blocks.enumerated().flatMap { i, x in x.next.map { (from: i, to: $0) } }, by: \.to).mapValues { Set($0.map(\.from)) } }
func align(_ n: Int, _ a: Int) -> Int { (n + a - 1) & ~(a - 1) }
func lay(_ xs: [(size: Int, align: Int)]) -> (offsets: [Int], size: Int) { var at = 0, a = 1; let o = xs.map { x in at = align(at, x.align); a = max(a, x.align); defer { at += x.size }; return at }; return (o, align(at, a)) }
