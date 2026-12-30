// A tiny virtual machine with a register allocator and a scheduler of green threads.
protocol Instruction { associatedtype Operand: Hashable; var uses: [Operand] { get }; var defines: Operand? { get }; func rewritten(_ map: (Operand) -> Operand) -> Self }
extension Instruction { var isDead: Bool { defines == nil && uses.isEmpty } }
struct Register: Hashable, Comparable { let number: Int; static func < (a: Self, b: Self) -> Bool { a.number < b.number }; static let zero = Register(number: 0) }
enum Op: Instruction, Equatable {
    case load(Register, Int64), move(to: Register, from: Register)
    case arithmetic(Arithmetic, Register, Register, Register)
    case jump(Int), branch(if: Register, to: Int), yield, halt(Register?)
    enum Arithmetic: UInt8 { case add, sub, mul, xor, shift
        static func random(_ seed: inout UInt32) -> Arithmetic { seed = seed &* 1664525 &+ 1013904223; return Arithmetic(rawValue: UInt8(truncatingIfNeeded: seed >> 24) % 5)! }
        func callAsFunction(_ a: Int64, _ b: Int64) -> Int64 {
            switch self { case .add: a &+ b; case .sub: a &- b; case .mul: a &* b; case .xor: a ^ b; case .shift: b < 0 ? a >> -b : a << b }
        }
    }
    var uses: [Register] {
        switch self {
        case .move(_, let from): [from]
        case .arithmetic(_, _, let a, let b): a == b ? [a] : [a, b]
        case .branch(let r, _), .halt(let r?): [r]
        default: []
        }
    }
    var defines: Register? { if case .load(let r, _) = self { r } else if case .move(let r, _) = self { r } else if case .arithmetic(_, let r, _, _) = self { r } else { nil } }
    func rewritten(_ map: (Register) -> Register) -> Op {
        switch self {
        case let .load(r, x): .load(map(r), x)
        case let .move(to: a, from: b): .move(to: map(a), from: map(b))
        case .arithmetic(let op, let r, let a, let b): .arithmetic(op, map(r), map(a), map(b))
        case let .branch(r, to): .branch(if: map(r), to: to)
        case let .halt(r): .halt(r.map(map))
        case .jump, .yield: self
        }
    }
}
struct Block<I: Instruction> {
    var body: ContiguousArray<I> = [], successors: Set<Int> = []
    @inline(__always) mutating func append(_ i: I...) { body.append(contentsOf: i) }
    subscript(at: Int) -> I { _read { yield body[at] } _modify { yield &body[at] } }
}
extension Block: CustomStringConvertible where I == Op { var description: String { "\(body.count) ops, next \(successors.sorted())" } }
struct Liveness<I: Instruction> {
    private(set) var into: [Set<I.Operand>], out: [Set<I.Operand>]
    init(_ blocks: [Block<I>]) {
        into = .init(repeating: [], count: blocks.count); out = into
        var again = true
        while again {
            again = false
            for (i, block) in blocks.enumerated().reversed() {
                let live = block.successors.reduce(into: Set<I.Operand>()) { $0.formUnion(into[$1]) }
                var now = live
                for op in block.body.reversed() { if let d = op.defines { now.remove(d) }; now.formUnion(op.uses) }
                if (now, live) != (into[i], out[i]) { (into[i], out[i], again) = (now, live, true) }
            }
        }
    }
}
struct Allocator {
    struct Interval { let register: Register; var range: ClosedRange<Int>; var length: Int { range.upperBound - range.lowerBound } }
    enum Place: Hashable { case hardware(UInt8), spilled(slot: Int) }
    let limit: UInt8
    var free: [UInt8], slots = 0
    init(limit: UInt8) { self.limit = limit; free = (0..<limit).reversed() }
    mutating func callAsFunction(_ code: some Collection<Op>) -> [Register: Place] {
        var intervals: [Register: Interval] = [:]
        for (i, op) in code.enumerated() {
            for r in op.uses + [op.defines].compactMap({ $0 }) {
                intervals[r, default: Interval(register: r, range: i...i)].range = (intervals[r]?.range.lowerBound ?? i)...i
            }
        }
        var active: [(Interval, UInt8)] = [], out: [Register: Place] = [:]
        for next in intervals.values.sorted(by: { ($0.range.lowerBound, $0.register) < ($1.range.lowerBound, $1.register) }) {
            active.removeAll { old, at in
                guard old.range.upperBound < next.range.lowerBound else { return false }
                free.append(at)
                return true
            }
            if let at = free.popLast() { active.append((next, at)); out[next.register] = .hardware(at) }
            else if let (i, longest) = active.enumerated().max(by: { $0.element.0.length < $1.element.0.length }), longest.0.length > next.length {
                defer { slots += 1 }
                out[longest.0.register] = .spilled(slot: slots)
                out[next.register] = .hardware(longest.1)
                active[i] = (next, longest.1)
            } else { out[next.register] = .spilled(slot: slots); slots += 1 }
        }
        return out
    }
}
class Thread {
    enum State { case ready, waiting(until: UInt64, then: (Thread) -> Void), done(Int64) }
    unowned let machine: Machine
    fileprivate(set) var state = State.ready { willSet { if case .done = newValue { machine.finished += 1 } } }
    var pc = 0, registers = [Int64](repeating: 0, count: 16)
    weak var parent: Thread?
    required init(_ machine: Machine, parent: Thread? = nil) { self.machine = machine; self.parent = parent }
    func fork() -> Self { let t = Self(machine, parent: self); t.registers = registers; t.pc = pc + 1; return t }
    func step(_ code: UnsafeBufferPointer<Op>) -> Bool {
        guard code.indices ~= pc else { state = .done(-1); return false }
        defer { pc += 1 }
        switch code[pc] {
        case .load(let r, let x): registers[r.number] = x
        case .move(let a, let b): registers[a.number] = registers[b.number]
        case let .arithmetic(op, r, a, b): registers[r.number] = op(registers[a.number], registers[b.number])
        case .jump(let to): pc = to - 1
        case .branch(let r, let to) where registers[r.number] != 0: pc = to - 1
        case .branch: break
        case .yield: return false
        case .halt(let r): state = .done(r.map { registers[$0.number] } ?? 0); return false
        }
        return true
    }
}
final class Traced: Thread {
    var log: [Int] = []
    override func step(_ code: UnsafeBufferPointer<Op>) -> Bool { log.append(pc); return super.step(code) }
}
final class Machine {
    var threads: [Thread] = [], clock: UInt64 = 0, finished = 0
    let code: [Op]
    init(_ code: [Op]) { self.code = code }
    @discardableResult func spawn<T: Thread>(_ type: T.Type, _ prepare: (T) throws -> Void) rethrows -> T {
        let t = type.init(self); try prepare(t); threads.append(t); return t
    }
    func run(quantum: Int = 8, until isOver: ((Machine) -> Bool)? = nil) -> [Int64?] {
        code.withUnsafeBufferPointer { code in
            loop: while finished < threads.count, !(isOver?(self) ?? false) {
                for t in threads {
                    switch t.state {
                    case .done: continue
                    case let .waiting(until, then) where until <= clock: then(t); t.state = .ready; fallthrough
                    case .ready: for _ in 0..<quantum where !t.step(code) { break }
                    case .waiting: break
                    }
                    clock += 1
                    if clock == .max { break loop }
                }
            }
        }
        return threads.map { if case .done(let x) = $0.state { x } else { nil } }
    }
}
func fibonacci(_ n: Int64) -> [Op] {
    let r = (0...4).map(Register.init(number:)), (a, b, i, one) = (r[1], r[2], r[3], r[4])
    return [.load(a, 0), .load(b, 1), .load(i, n), .load(one, 1)] + [
        .arithmetic(.add, .zero, a, b), .move(to: a, from: b), .move(to: b, from: .zero),
        .arithmetic(.sub, i, i, one), .yield, .branch(if: i, to: 4), .halt(a),
    ]
}
func demo() -> (results: [Int64?], places: Int, live: [Int]) {
    let machine = Machine(fibonacci(10))
    machine.spawn(Thread.self) { _ in }
    let traced = machine.spawn(Traced.self) { $0.registers[5] = 1 }
    machine.threads.append(traced.fork())
    let results = machine.run { $0.clock > 10_000 }
    var allocator = Allocator(limit: 3), block = Block<Op>()
    let places = allocator(machine.code)
    block.append(.load(.zero, 1), .halt(.zero))
    block[0] = block[0].rewritten { Register(number: $0.number + 1) }
    let live = Liveness([block, Block()])
    return (results, places.values.count { if case .spilled = $0 { true } else { false } }, live.into.map(\.count) + [traced.log.count])
}
