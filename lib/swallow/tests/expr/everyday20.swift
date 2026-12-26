struct PTE: RawRepresentable, Equatable { var rawValue: UInt64
    struct Flags: OptionSet, Sendable { let rawValue: UInt64; static let present = Flags(rawValue: 1), write = Flags(rawValue: 1 << 1), user = Flags(rawValue: 1 << 2), nx = Flags(rawValue: 1 << 63); static let kernel: Flags = [present, write] }
    static let mask: UInt64 = 0x000f_ffff_ffff_f000
    init(rawValue: UInt64 = 0) { self.rawValue = rawValue }
    init(_ frame: UInt64, _ f: Flags) { self.init(rawValue: frame & Self.mask | f.rawValue) }
    var frame: UInt64 { get { rawValue & Self.mask } set { rawValue = rawValue & ~Self.mask | newValue & Self.mask } }
    var flags: Flags { Flags(rawValue: rawValue & ~Self.mask) } }
@inline(never) func walk(_ root: UnsafeMutablePointer<PTE>, _ va: UInt, make: () -> UnsafeMutablePointer<PTE>?) -> UnsafeMutablePointer<PTE>? {
    var table = root
    for level in (1...3).reversed() { let i = Int(va >> UInt(12 + 9 * level) & 0x1ff)
        if !table[i].flags.contains(.present) { guard let new = make() else { return nil }; new.initialize(repeating: PTE(), count: 512); table[i] = PTE(UInt64(UInt(bitPattern: new)), [.present, .write, .user]) }
        guard let next = UnsafeMutablePointer<PTE>(bitPattern: UInt(table[i].frame)) else { return nil }; table = next }
    return table + Int(va >> 12 & 0x1ff) }
struct Volatile<T: FixedWidthInteger> { let address: UInt; var value: T { get { UnsafePointer<T>(bitPattern: address)!.pointee } nonmutating set { UnsafeMutablePointer<T>(bitPattern: address)!.pointee = newValue } } }
enum MMIO { static let base: UInt = 0xfee0_0000; enum Reg: UInt { case id = 0x20, eoi = 0xb0, icrLow = 0x300; var at: Volatile<UInt32> { Volatile(address: base + rawValue) } }
    static func ipi(_ cpu: UInt8, vector: UInt8, _ mode: UInt32 = 0) { Reg.icrLow.at.value = UInt32(vector) | mode << 8; while Reg.icrLow.at.value & 1 << 12 != 0 { } ; _ = cpu } }
struct SpinLock: ~Copyable { private var held = false; mutating func withLock<R: ~Copyable>(_ f: () throws -> R) rethrows -> R { held = true; defer { held = false }; return try f() } }
final class Task { enum State: Equatable { case ready, running(cpu: Int), blocked(on: UInt, until: UInt64?), dead(code: Int32) }
    let id: Int; var state = State.ready; var next: Unmanaged<Task>?; var name: StaticString; init(id: Int, name: StaticString) { self.id = id; self.name = name }
    var isRunnable: Bool { switch state { case .ready, .running: true; case .blocked(_, until: let t?): t == 0; case .blocked, .dead: false } } }
struct RunQueue { private(set) var tasks: [Task] = []; private var cursor = 0
    mutating func pick(cpu: Int, now: UInt64) -> Task? {
        for t in tasks { if case .blocked(on: _, until: let u?) = t.state, u <= now { t.state = .ready } }
        guard let k = (0..<tasks.count).lazy.map({ [cursor, count = tasks.count] in (cursor + $0) % count }).first(where: { tasks[$0].isRunnable }) else { return nil }
        cursor = k + 1; tasks[k].state = .running(cpu: cpu); return tasks[k] }
    mutating func add(_ make: @autoclosure () -> Task) { tasks.append(make()) }
    mutating func reap() -> [Int32] { let dead = tasks.compactMap { if case .dead(let c) = $0.state { c } else { nil } }; tasks.removeAll { Task.State.dead ~= $0.state }; return dead } }
func ~= (p: (Int32) -> Task.State, s: Task.State) -> Bool { if case .dead = s { true } else { false } }
struct Ext2 { struct Super { var inodes: UInt32, blocks: UInt32, magic: UInt16 }
    static func read(_ raw: UnsafeRawBufferPointer) -> Super? { func le<T: FixedWidthInteger>(_ o: Int, _: T.Type = T.self) -> T { T(littleEndian: raw.loadUnaligned(fromByteOffset: o, as: T.self)) }
        guard raw.count >= 1024, case let s = Super(inodes: le(0), blocks: le(4), magic: le(56)), s.magic == 0xef53 else { return nil }; return s } }
func hex(_ b: some Sequence<UInt8>, sep: Character? = nil) -> String { var s = ""; for (i, x) in b.enumerated() { if i > 0, let sep { s.append(sep) }; s += [x >> 4, x & 15].map { String($0, radix: 16) }.joined() }; return s }
func syscall(_ n: Int, _ a: UInt...) -> Result<Int, Errno> { switch (n, a.count) { case (0, _): .success(Int(bitPattern: a.first ?? 0)); case (1...9, 1...): .failure(.inval); case (let n, _) where n < 0: .failure(Errno(rawValue: Int32(truncatingIfNeeded: -n)) ?? .nosys); default: .failure(.nosys) } }
enum Errno: Int32, Error { case perm = 1, noent, inval = 22, nosys = 38; static func check(_ r: Int) throws(Errno) -> Int { if r < 0 { throw Errno(rawValue: Int32(-r)) ?? .nosys }; return r } }
func demo(_ mem: UnsafeMutableRawPointer) throws -> String {
    var q = RunQueue(); q.add(Task(id: 1, name: "init")); q.add(.init(id: 2, name: "shell")); q.tasks[1].state = .blocked(on: 7, until: 5)
    let first = q.pick(cpu: 0, now: 9)?.id ?? -1; q.tasks[0].state = .dead(code: 3); let codes = q.reap(); let raw = UnsafeRawBufferPointer(start: mem, count: 4)
    var lock = SpinLock(); let n = try lock.withLock { try Errno.check(12) }; let r = (try? syscall(3, 1, 2).get()) ?? syscall(0, 4).map { $0 * 2 }.flatMap { $0 > 4 ? .success($0) : .failure(.perm) }.fold { Int($0.rawValue) }
    return "\(first) \(codes) \(hex(raw, sep: ":")) \(n) \(r) \(PTE(0x1234_5000, .kernel).flags.isSubset(of: [.kernel, .user]))" }
extension Result { func fold(_ f: (Failure) -> Success) -> Success { switch self { case let .success(s): s; case let .failure(e): f(e) } } }
class Node<T> { var value: T; weak var dummy: AnyObject? = nil; private(set) var children: [Node<T>] = []; init(_ v: T) { value = v }
    @discardableResult func add(_ v: T) -> Node<T> { let n = Node(v); children.append(n); return n }
    func walk(_ depth: Int = 0, _ f: (T, Int) throws -> Bool) rethrows -> Bool { guard try f(value, depth) else { return false }; return try children.allSatisfy { try $0.walk(depth + 1, f) } }
    func map<U>(_ f: (T) -> U) -> Node<U> { let n = Node<U>(f(value)); n.children = children.map { $0.map(f) }; return n } }
final class Named<T>: Node<T> { let name: String; init(name: String, _ v: T) { self.name = name; super.init(v) }; convenience init(_ v: T, index: Int) { self.init(name: "#\(index)", v) }
    override func add(_ v: T) -> Named<T> { fatalError("no") } }
protocol Codec { associatedtype Value; static func encode(_ v: Value, into out: inout [UInt8]); static func decode(_ s: inout ArraySlice<UInt8>) -> Value? }
enum U8: Codec { static func encode(_ v: UInt8, into out: inout [UInt8]) { out.append(v) }; static func decode(_ s: inout ArraySlice<UInt8>) -> UInt8? { s.popFirst() } }
enum ListOf<C: Codec>: Codec { static func encode(_ v: [C.Value], into out: inout [UInt8]) { out.append(UInt8(v.count)); for x in v { C.encode(x, into: &out) } }
    static func decode(_ s: inout ArraySlice<UInt8>) -> [C.Value]? { guard let n = s.popFirst() else { return nil }; var out: [C.Value] = []; for _ in 0..<n { guard let v = C.decode(&s) else { return nil }; out.append(v) }; return out } }
enum Pair<A: Codec, B: Codec>: Codec { typealias Value = (A.Value, B.Value)
    static func encode(_ v: Value, into out: inout [UInt8]) { A.encode(v.0, into: &out); B.encode(v.1, into: &out) }
    static func decode(_ s: inout ArraySlice<UInt8>) -> Value? { guard let a = A.decode(&s), let b = B.decode(&s) else { return nil }; return (a, b) } }
func roundTrip<C: Codec>(_: C.Type, _ v: C.Value) -> C.Value? { var out: [UInt8] = []; C.encode(v, into: &out); var s = out[...]; return C.decode(&s) }
struct Sorted<Base: RandomAccessCollection>: RandomAccessCollection where Base.Element: Comparable { private let base: Base, order: [Base.Index]
    init(_ b: Base) { base = b; order = b.indices.sorted { b[$0] < b[$1] } }
    var startIndex: Int { 0 }; var endIndex: Int { order.count }; subscript(i: Int) -> Base.Element { base[order[i]] } }
extension RandomAccessCollection where Element: Comparable { func ordered() -> Sorted<Self> { Sorted(self) }
    func lowerBound(_ x: Element) -> Index { var (lo, n) = (startIndex, count); while n > 0 { let h = n / 2, m = index(lo, offsetBy: h); if self[m] < x { lo = index(after: m); n -= h + 1 } else { n = h } }; return lo } }
extension Optional where Wrapped: Comparable { static func maxed(_ a: Wrapped?, _ b: Wrapped?) -> Wrapped? { switch (a, b) { case let (a?, b?): max(a, b); case (let x?, nil), (nil, let x?): x; case (nil, nil): nil } } }
struct Money: Comparable, CustomStringConvertible, ExpressibleByIntegerLiteral { var cents: Int; init(integerLiteral v: Int) { cents = v * 100 }; init(cents: Int) { self.cents = cents }
    static func < (l: Self, r: Self) -> Bool { l.cents < r.cents }; static func + (l: Self, r: Self) -> Self { .init(cents: l.cents + r.cents) }
    var description: String { let (d, c) = cents.quotientAndRemainder(dividingBy: 100); return "$\(d).\(c < 10 ? "0" : "")\(c)" } }
func local(_ n: Int) -> [String] {
    struct Entry { var k: String, v: Money; static func make(_ i: Int) -> Entry { Entry(k: "e\(i)", v: Money(cents: i * 7 % 13)) } }
    enum Order { case up, down; func callAsFunction(_ a: Entry, _ b: Entry) -> Bool { switch self { case .up: a.v < b.v; case .down: b.v < a.v } } }
    func show(_ xs: [Entry], _ o: Order) -> String { xs.sorted(by: { o($0, $1) }).map { "\($0.k):\($0.v)" }.joined(separator: " ") }
    let xs = (1...n).map(Entry.make); return [show(xs, .up), show(xs, .down)] }
class Base { func f(_ x: Int) -> Base? { self }; subscript(_ i: Int, default d: Int = 0) -> Int { i + d }; var p: Int { get { 1 } set { } } }
class Derived: Base { override func f(_ x: Int) -> Derived { self }; override subscript(_ i: Int, default d: Int) -> Int { super[i, default: d] * 2 }; override var p: Int { get { super.p } set { super.p = newValue } }; func only() -> String { "d" } }
func go() -> String {
    let root = Node("a"); root.add("b").add("c"); root.add("d"); var seen: [String] = []; _ = root.walk { v, d in seen.append(String(repeating: ".", count: d) + v); return seen.count < 10 }
    let sizes = root.map(\.count); var total = 0; _ = sizes.walk { v, _ in total += v; return true }
    let rt = roundTrip(Pair<U8, ListOf<Pair<U8, U8>>>.self, (7, [(1, 2), (3, 4)])); let ok = rt.map { $0.0 == 7 && $0.1.map(\.1) == [2, 4] } ?? false
    let s = [5, 3, 9, 1].ordered(); let at = s.lowerBound(4), pairs = zip(s, s.dropFirst()).map { $1 - $0 }
    let b: Base = Derived(); b.p += 1; let k = (b as? Derived)?.f(1).only() ?? "?", m = Optional.maxed(3, nil) ?? 0, w = [Money(cents: 250), 3].max()!
    let any: Any = b[2, default: 3]; let txt = switch any { case let i as Int where i > 5: "big \(i)"; case is Int: "int"; default: "none" }
    return "\(seen) \(total) \(ok) \(at) \(pairs) \(k) \(m) \(w + 1) \(txt) \(local(3))" }
