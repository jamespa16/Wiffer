// lib/codegen: the optimizer of the machine-level IR, on a copy of the function:
//
//   - constants, algebraic identities, comparisons and branches that are decided, also
//     because a branch or a check before them decided the same thing;
//   - value numbering: what a dominating instruction computed isn't computed again,
//     unless keeping it in a register costs more than the instruction;
//   - loads of what the block (or the blocks that only lead here) stored or loaded, and
//     stores to stack slots that nobody reads;
//   - block parameters that are always the same, blocks that only jump, branches on a
//     parameter that a predecessor knows, blocks with one predecessor that jumps to them;
//   - checks for overflow and comparisons that can only come out one way (ranges.swift);
//   - what nobody uses.
//
// SIL has been through SIL's own optimizer; what is left is what lowering brings: the
// parts of string literals and enums, checks of constants, values in memory. Everything
// is linear in the function, with a fixed number of rounds, and nothing recurses.

/// Dominators of the reachable blocks (Cooper, Harvey, Kennedy), as intervals.
final class CgDominators {
    let idom = CgVec<Int32>()
    private let enter = CgVec<Int32>(), leave = CgVec<Int32>()
    private let childHead = CgVec<Int32>(), childNext = CgVec<Int32>(), stack = CgVec<Int32>()

    func build(_ cfg: CgCFG, _ n: Int) {
        let order = cfg.order, pos = cfg.position
        idom.fill(-1, n)
        idom[0] = 0
        var changed = true
        while changed {
            changed = false
            for k in 1..<max(1, order.count) {
                let b = order[k]
                var new: Int32 = -1
                for p in Int(cfg.predStart[b])..<Int(cfg.predStart[b + 1]) {
                    let q = cfg.preds[p]
                    if idom[q] < 0 { continue }
                    if new < 0 { new = q; continue }
                    var x = q, y = new
                    while x != y {
                        while pos[x] > pos[y] { x = idom[x] }
                        while pos[y] > pos[x] { y = idom[y] }
                    }
                    new = x
                }
                if new != idom[b] { idom[b] = new; changed = true }
            }
        }
        childHead.fill(-1, n); childNext.fill(-1, n); enter.fill(-1, n); leave.fill(-1, n)
        for k in 1..<max(1, order.count) { let b = order[k]; childNext[b] = childHead[idom[b]]; childHead[idom[b]] = b }
        var clock: Int32 = 0
        stack.removeAll(); stack.append(0); enter[0] = 0
        while stack.count > 0 {
            let b = stack[stack.count - 1], c = childHead[b]
            clock += 1
            if c >= 0 { childHead[b] = childNext[c]; enter[c] = clock; stack.append(c) } else { leave[b] = clock; stack.removeLast() }
        }
    }
    /// Whether every way to `b` goes through `a`.
    @inline(__always) func dominates(_ a: Int32, _ b: Int32) -> Bool {
        enter[a] >= 0 && enter[a] <= enter[b] && leave[b] <= leave[a]
    }
}

/// What makes two instructions the same.
private struct CgKey {
    var op: CgOp, type: CgType, aux: UInt8
    var a: Int32, b: Int32, c: Int32, sym: Int32, imm: Int64
    func same(_ o: CgKey) -> Bool {
        op == o.op && type == o.type && aux == o.aux && a == o.a && b == o.b && c == o.c && sym == o.sym && imm == o.imm
    }
    var hash: UInt64 {
        var h = UInt64(op.rawValue) | UInt64(type.rawValue) << 8 | UInt64(aux) << 16 | UInt64(UInt32(bitPattern: sym)) << 24
        h = (h ^ UInt64(UInt32(bitPattern: a))) &* 0x9e37_79b9_7f4a_7c15; h ^= h >> 29
        h = (h ^ UInt64(UInt32(bitPattern: b))) &* 0x9e37_79b9_7f4a_7c15; h ^= h >> 29
        h = (h ^ UInt64(UInt32(bitPattern: c))) &* 0x9e37_79b9_7f4a_7c15; h ^= h >> 29
        h = (h ^ UInt64(bitPattern: imm)) &* 0x9e37_79b9_7f4a_7c15
        return h ^ h >> 32
    }
}
private struct CgSeen { var key: CgKey; var value: Int32; var block: Int32; var epoch: Int32; var next: Int32 }

/// Memory whose contents are known: `type` at root + offset is `value`.
private struct CgKnown { var root: Int64; var offset: Int64; var type: CgType; var value: Int32 }
/// An address: something, and a constant after it (known: false if there is more).
private struct CgPlace { var root: Int64; var offset: Int64; var known: Bool }

/// A case of a switch: the edge is in the pool.
private struct CgLink { var value: UInt64; var edge: Int32; var order: Int32 }

final class CgOptimizer {
    let f: CgFunction
    let cfg = CgCFG(), dom = CgDominators()
    /// What stands for a value; itself if nothing does.
    private let repl = CgVec<Int32>()
    /// Value number * 2, + 1 for the opposite (i1).
    let number = CgVec<Int32>()
    private let heads = CgVec<Int32>(), seen = CgVec<CgSeen>()
    /// By value number: a constant it is known to be, in `factBlock` and below.
    private let factValue = CgVec<Int64>(), factBlock = CgVec<Int32>()
    /// By value number: it isn't negative, in this block and below.
    let signBlock = CgVec<Int32>()
    /// By value number: how it compares with others; by value: the block that computes it,
    /// and for an overflow bit the block that checks it (ranges.swift).
    let boundHead = CgVec<Int32>(), boundList = CgVec<CgBound>(), homes = CgVec<Int32>(), testedIn = CgVec<Int32>()
    var fuel = 0
    private let sharing = CgSlotSharing()
    private let live = CgVec<Bool>()
    let visited = CgVec<Bool>()
    /// The symbols that instructions refer to which are unreachable since this round.
    private let cut = CgVec<Int32>()
    /// The instructions of each block after the pass, as indices.
    let list = CgVec<Int32>(), listStart = CgVec<Int32>(), listCount = CgVec<Int32>()
    /// Constants, which all go to the start of the entry block.
    private let prelude = CgVec<Int32>()
    private let known = CgVec<CgKnown>()
    private var knownBlock: Int32 = -1
    private let slotOf = CgVec<Int32>()
    private let slotEscapes = CgVec<Bool>(), slotIsRead = CgVec<Bool>()
    private let needed = CgVec<Bool>(), work = CgVec<Int32>()
    private let out = CgVec<CgInst>(), incoming = CgVec<Int32>(), usedElsewhere = CgVec<Bool>()
    private let uses = CgVec<Int32>()
    private var links: [CgLink] = []
    private(set) var block: Int32 = 0
    private var epoch: Int32 = 0
    private(set) var changes = 0

    init(_ module: CgModule) { f = CgFunction(module) }

    /// An optimized copy of `g`, which is valid until the next call.
    func run(_ g: CgFunction) throws(CgError) -> CgFunction {
        f.copy(g)
        sharing.run(f)
        for round in 0..<4 {
            changes = 0
            pass()
            thread()
            if round < 3 { try chains() }
            if changes == 0 || round == 3 { break }
        }
        return f
    }

    // MARK: Values

    func find(_ v: Int32) -> Int32 {
        var x = v
        while repl[x] != x { x = repl[x] }
        var y = v
        while repl[y] != x { let n = repl[y]; repl[y] = x; y = n }
        return x
    }
    private func replace(_ v: Int32, _ by: Int32) {
        if v == by { return }
        repl[v] = by; number[v] = number[by]
        changes += 1
    }
    func def(_ v: Int32) -> CgInst? {
        let d = f.values[v].def
        return d < 0 ? nil : f.insts[d]
    }
    func constant(_ v: Int32) -> UInt64? {
        guard let x = def(v), x.op == .iconst else { return nil }
        return UInt64(bitPattern: x.imm)
    }
    static func mask(_ t: CgType) -> UInt64 { t.bits >= 64 ? ~0 : (1 << UInt64(t.bits)) - 1 }
    static func signed(_ v: UInt64, _ t: CgType) -> Int64 {
        let s = Int64(64 - t.bits)
        return (Int64(bitPattern: v) << s) >> s
    }

    private func newValue(_ i: CgInst, _ t: CgType) -> Int32 {
        var x = i
        x.result = Int32(f.values.count); x.resultCount = 1
        f.values.append(CgValue(type: t, def: Int32(f.insts.count)))
        f.insts.append(x)
        repl.append(x.result); number.append(x.result * 2)
        factValue.append(0); factBlock.append(-1); signBlock.append(-1)
        boundHead.append(-1); homes.append(block); testedIn.append(-1)
        return x.result
    }
    private func shared(_ i: CgInst) -> Int32 {
        let k = CgKey(op: i.op, type: i.type, aux: 0, a: i.a, b: -1, c: -1, sym: i.sym, imm: i.imm)
        if let s = lookup(k) { return s.value }
        let v = newValue(i, i.type)
        homes[v] = 0
        prelude.append(f.values[v].def)
        insert(k, v, 0)
        return v
    }
    private func const(_ t: CgType, _ v: UInt64) -> Int32 {
        shared(CgInst(op: .iconst, type: t, imm: Int64(bitPattern: v & CgOptimizer.mask(t))))
    }
    // MARK: The table of instructions

    private func lookup(_ k: CgKey) -> CgSeen? {
        var e = heads[Int(k.hash & UInt64(heads.count - 1))], steps = 0
        while e >= 0 && steps < 64 {
            let s = seen[e]
            if s.key.same(k) && (s.block == 0 || dom.dominates(s.block, block)) { return s }
            e = s.next; steps += 1
        }
        return nil
    }
    private func insert(_ k: CgKey, _ v: Int32, _ b: Int32) {
        let h = Int(k.hash & UInt64(heads.count - 1))
        seen.append(CgSeen(key: k, value: v, block: b, epoch: epoch, next: heads[h]))
        heads[h] = Int32(seen.count - 1)
    }

    // MARK: Facts

    /// `v` is `c` from here on, in this block and those it dominates.
    private func learn(_ v0: Int32, _ c0: UInt64) {
        var todo: [(Int32, UInt64)] = [(v0, c0)], steps = 0
        while let (v, c) = todo.popLast(), steps < 16 {
            steps += 1
            let t = f.values[v].type, n = number[v]
            if !t.isInt || constant(v) != nil { continue }
            factValue[n >> 1] = Int64(bitPattern: t == .i1 ? c ^ UInt64(n & 1) : c)
            factBlock[n >> 1] = block
            guard t == .i1, let x = def(v) else { continue }
            switch x.op {
            case .icmp:
                learnSign(x, c == 1)
                if x.type != .i1 { let cc = CgCC(rawValue: x.aux)!; learnOrder(c == 1 ? cc : cc.inverted, find(x.a), find(x.b)) }
                // x == constant
                if x.aux == (c == 1 ? CgCC.eq : CgCC.ne).rawValue, let k = constant(find(x.b)) { todo.append((find(x.a), k)) }
            case .and: if c == 1 { todo.append((find(x.a), 1)); todo.append((find(x.b), 1)) }
            case .or: if c == 0 { todo.append((find(x.a), 0)); todo.append((find(x.b), 0)) }
            case .xor: if let k = constant(find(x.b)) { todo.append((find(x.a), c ^ k)) }
            default: break
            }
        }
    }
    /// The comparison `x` came out as `yes`: is one of its operands not negative now?
    private func learnSign(_ x: CgInst, _ yes: Bool) {
        var cc = CgCC(rawValue: x.aux)!
        if !yes { cc = cc.inverted }
        var a = find(x.a), b = find(x.b)
        // The bigger one first
        switch cc {
        case .slt, .sle, .ult, .ule: swap(&a, &b); cc = cc.swapped
        case .sgt, .sge, .ugt, .uge: break
        default: return
        }
        if cc == .sgt || cc == .sge {
            // More than -1
            if let k = constant(b), cc == .sgt, k == CgOptimizer.mask(x.type) { signBlock[number[a] >> 1] = block; return }
            if constant(a) == nil && !hasSign(a) && isPositive(b) { signBlock[number[a] >> 1] = block }
        } else if constant(b) == nil && !hasSign(b) && isPositive(a) { signBlock[number[b] >> 1] = block }
    }
    /// A comparison said that `v` isn't negative.
    private func hasSign(_ v: Int32) -> Bool { let k = signBlock[number[v] >> 1]; return k >= 0 && dom.dominates(k, block) }
    /// `v` isn't negative, as far as we know here.
    private func isPositive(_ v: Int32) -> Bool { isPositive(v, 0) || constant(v) == nil && isNeverNegative(v) }
    private func isPositive(_ v: Int32, _ depth: Int) -> Bool {
        let t = f.values[v].type
        if let c = constant(v) { return CgOptimizer.signed(c, t) >= 0 }
        if hasSign(v) { return true }
        guard depth < 4, let x = def(v) else { return false }
        func operand(_ o: Int32) -> Bool { isPositive(find(o), depth + 1) }
        switch x.op {
        case .zext: return true
        case .lshr: if let c = constant(find(x.b)) { return c > 0 && c < UInt64(t.bits) }; return false
        case .and: return operand(x.b) || operand(x.a)
        case .or, .xor, .urem: return operand(x.a) && operand(x.b)
        case .ashr, .udiv: return operand(x.a)
        case .select: return operand(x.b) && operand(x.c)
        case .saddo, .smulo:
            let o = find(v + 1)
            return v == x.result && (constant(o) ?? fact(o)) == 0 && operand(x.a) && operand(x.b)
        default: return false
        }
    }
    func fact(_ v: Int32) -> UInt64? {
        let n = number[v], b = factBlock[n >> 1]
        if b < 0 || !dom.dominates(b, block) { return nil }
        let c = UInt64(bitPattern: factValue[n >> 1])
        return f.values[v].type == .i1 ? c ^ UInt64(n & 1) : c
    }
    /// What an instruction uses for `v`.
    private func use(_ v: Int32) -> Int32 {
        let x = find(v)
        if f.values[x].type.isInt, constant(x) == nil, let c = fact(x) { changes += 1; return const(f.values[x].type, c) }
        return x
    }

    /// The check `c`, i >= n, right after the check i < 0: i >= n without signs does for
    /// both, if n isn't negative, and not only because i isn't. The first check goes.
    private func bounds(_ c: Int32) -> Int32 {
        guard let x = def(c), x.op == .icmp, x.aux == CgCC.sge.rawValue || x.aux == CgCC.uge.rawValue else { return c }
        let i = find(x.a), n = find(x.b)
        if constant(i) != nil || number[i] == number[n] { return c }
        if let k = constant(n) { if CgOptimizer.signed(k, x.type) < 0 { return c } } else {
            let k = signBlock[number[n] >> 1]
            if !(k >= 0 && dom.dominates(k, block)) {
                guard let y = def(n), y.op == .load, y.aux == 1 else { return c }
            }
        }
        let start = Int(listStart[block])
        var at = list.count - 1, steps = 0
        while at >= start && steps < 24 {
            let y = f.insts[list[at]]
            if y.op == .trapif {
                guard let z = def(find(y.a)), z.op == .icmp, z.type == x.type, z.aux == CgCC.slt.rawValue, find(z.a) == i, constant(find(z.b)) == 0 else { return c }
                for k in at..<(list.count - 1) { list[k] = list[k + 1] }
                list.removeLast()
                changes += 1
                if x.aux == CgCC.uge.rawValue { return c }
                let v = newValue(CgInst(op: .icmp, type: x.type, aux: CgCC.uge.rawValue, a: i, b: n), .i1)
                list.append(f.values[v].def)
                return v
            }
            if y.op == .load {
                // Not from an address that i may have been checked for
                let p = place(y.a, y.imm)
                if y.volatile || p.root == Int64(number[i] >> 1) { return c }
                if p.root >= 0 && p.root < 1 << 40, let z = def(Int32(p.root)), z.op != .load && z.op != .call && z.op != .callind { return c }
            } else if y.resultCount == 0 || CgSelector.hasEffect(y) { return c }
            at -= 1; steps += 1
        }
        return c
    }

    // MARK: Arithmetic

    private func fold(_ op: CgOp, _ t: CgType, _ x: UInt64, _ y: UInt64) -> UInt64? {
        let bits = UInt64(t.bits), sx = CgOptimizer.signed(x, t), sy = CgOptimizer.signed(y, t)
        let wraps = t == .i32 || t == .i64
        if (op == .shl || op == .lshr || op == .ashr) && !wraps && y >= bits { return nil }
        let r: UInt64
        switch op {
        case .add: r = x &+ y
        case .sub: r = x &- y
        case .mul: r = x &* y
        case .and: r = x & y
        case .or: r = x | y
        case .xor: r = x ^ y
        case .shl: r = x << (y & (bits - 1))
        case .lshr: r = x >> (y & (bits - 1))
        case .ashr: r = UInt64(bitPattern: sx >> Int64(y & (bits - 1)))
        case .udiv: if y == 0 { return nil }; r = x / y
        case .urem: if y == 0 { return nil }; r = x % y
        case .sdiv: if y == 0 || sy == -1 { return nil }; r = UInt64(bitPattern: sx / sy)
        case .srem: if y == 0 || sy == -1 { return nil }; r = UInt64(bitPattern: sx % sy)
        default: return nil
        }
        return r & CgOptimizer.mask(t)
    }
    private func foldChecked(_ op: CgOp, _ t: CgType, _ x: UInt64, _ y: UInt64) -> (UInt64, Bool)? {
        let m = CgOptimizer.mask(t), sx = CgOptimizer.signed(x, t), sy = CgOptimizer.signed(y, t)
        func sign(_ r: (partialValue: Int64, overflow: Bool)) -> (UInt64, Bool) {
            let v = UInt64(bitPattern: r.partialValue) & m
            return (v, r.overflow || CgOptimizer.signed(v, t) != r.partialValue)
        }
        func plain(_ r: (partialValue: UInt64, overflow: Bool)) -> (UInt64, Bool) {
            (r.partialValue & m, r.overflow || r.partialValue & ~m != 0)
        }
        switch op {
        case .saddo: return sign(sx.addingReportingOverflow(sy))
        case .ssubo: return sign(sx.subtractingReportingOverflow(sy))
        case .smulo: return sign(sx.multipliedReportingOverflow(by: sy))
        case .uaddo: return plain(x.addingReportingOverflow(y))
        case .usubo: return (x &- y & m, x < y)
        case .umulo: return plain(x.multipliedReportingOverflow(by: y))
        default: return nil
        }
    }
    private static func compare(_ cc: CgCC, _ t: CgType, _ x: UInt64, _ y: UInt64) -> Bool {
        let a = signed(x, t), b = signed(y, t)
        switch cc {
        case .eq: return x == y
        case .ne: return x != y
        case .ult: return x < y
        case .ule: return x <= y
        case .ugt: return x > y
        case .uge: return x >= y
        case .slt: return a < b
        case .sle: return a <= b
        case .sgt: return a > b
        case .sge: return a >= b
        }
    }

    /// What `x` (its operands already looked up) is, if that is something simpler. May
    /// change x to a better instruction with the same result.
    private func simplify(_ x: inout CgInst) -> Int32? {
        let t = x.type
        switch x.op {
        case .add, .sub, .mul, .and, .or, .xor, .shl, .lshr, .ashr, .udiv, .urem, .sdiv, .srem:
            if t == .v128 { return nil }
            if x.op == .add || x.op == .mul || x.op == .and || x.op == .or || x.op == .xor, constant(x.a) != nil, constant(x.b) == nil {
                swap(&x.a, &x.b)
            }
            let ones = CgOptimizer.mask(t)
            if x.a == x.b {
                if x.op == .sub || x.op == .xor { return const(t, 0) }
                if x.op == .and || x.op == .or { return x.a }
            }
            if t == .i1, x.op == .or || x.op == .and, let r = range(&x) { return r }
            if t != .i1, x.op == .sub || x.op == .add {
                if x.op == .sub && constant(x.a) == 0 && constant(x.b) == nil { x = CgInst(op: .neg, type: t, a: x.b); changes += 1; return nil }
                if let y = def(x.b), y.op == .neg { x.op = x.op == .add ? .sub : .add; x.b = find(y.a); changes += 1; return nil }
                if let c = constant(x.b), let y = def(x.a) {
                    if y.op == .symaddr && t == .i64 {
                        let at = y.imm &+ Int64(bitPattern: x.op == .add ? c : 0 &- c)
                        if at.magnitude < 1 << 20 { x = y; x.imm = at; x.result = -1; x.resultCount = 0; changes += 1; return shared(x) }
                    }
                    // -a - 1 is ~a, ~a + 1 is -a
                    let isDown = c == (x.op == .sub ? 1 : ones), isUp = c == (x.op == .add ? 1 : ones)
                    if y.op == .neg && isDown { x = CgInst(op: .not, type: t, a: find(y.a)); changes += 1; return nil }
                    if y.op == .not && isUp { x = CgInst(op: .neg, type: t, a: find(y.a)); changes += 1; return nil }
                }
            }
            // A count is taken modulo the width.
            if x.op == .shl || x.op == .lshr || x.op == .ashr, t == .i32 || t == .i64, let y = def(x.b), y.op == .and,
               let m = constant(find(y.b)), ~m & UInt64(t.bits - 1) == 0 { x.b = find(y.a); changes += 1; return nil }
            guard let c = constant(x.b) else { return nil }
            if let k = constant(x.a) { return fold(x.op, t, k, c).map { const(t, $0) } }
            switch x.op {
            case .add, .sub, .or, .xor, .shl, .lshr, .ashr: if c == 0 { return x.a }
            case .mul: if c == 0 { return x.b }; if c == 1 { return x.a }
            case .and: if c == 0 { return x.b }; if c == ones { return x.a }
            case .udiv, .sdiv: if c == 1 { return x.a }
            default: break
            }
            if x.op == .or && c == ones { return x.b }
            // (y op k) op c
            if x.op == .and || x.op == .or || x.op == .xor || x.op == .add, let y = def(x.a), y.op == x.op, let k = constant(find(y.b)),
               let r = fold(x.op, t, k, c) {
                x.a = find(y.a); x.b = const(t, r)
                changes += 1
                return simplify1(x)
            }
            if x.op == .shl || x.op == .lshr { return shifted(&x, c) }
            // The bits that a shift or a conversion leaves
            if x.op == .and, let y = def(x.a) {
                var top = ones
                if y.op == .zext { top = CgOptimizer.mask(f.values[y.a].type) } else if y.op == .lshr, let s = constant(find(y.b)), s < UInt64(t.bits) { top = ones >> s }
                else if y.op == .shl, let s = constant(find(y.b)), s < UInt64(t.bits) { top = ones & ones << s }
                if top & c == top { return x.a }
                if top & c == 0 { return const(t, 0) }
            }
            return nil
        case .not: if let c = constant(x.a) { return const(t, ~c) }; if let y = def(x.a), y.op == .not { return find(y.a) }
        case .neg: if let c = constant(x.a) { return const(t, 0 &- c) }; if let y = def(x.a), y.op == .neg { return find(y.a) }
        case .bswap:
            if let c = constant(x.a) { return const(t, c.byteSwapped >> UInt64(64 - t.bits)) }
            if let y = def(x.a), y.op == .bswap { return find(y.a) }
        case .zext, .sext, .trunc:
            let from = f.values[x.a].type
            if let c = constant(x.a) { return const(t, x.op == .sext ? UInt64(bitPattern: CgOptimizer.signed(c, from)) : c) }
            guard let y = def(x.a) else { return nil }
            if x.op == .trunc && (y.op == .zext || y.op == .sext) {
                let z = find(y.a), zt = f.values[z].type
                if zt == t { return z }
                if zt.bits > t.bits { x.a = z; x.aux = zt.rawValue; changes += 1 }
            } else if x.op == y.op {
                x.a = find(y.a); x.aux = f.values[x.a].type.rawValue; changes += 1
            }
        case .bitcast:
            if let y = def(x.a) {
                if y.op == .bitcast, f.values[find(y.a)].type == t { return find(y.a) }
                if y.op == .iconst { return shared(CgInst(op: .fconst, type: t, imm: y.imm)) }
                if y.op == .fconst { return const(t, UInt64(bitPattern: y.imm)) }
            }
        case .icmp: return comparison(&x)
        case .select:
            if let c = constant(x.a) { return c == 1 ? x.b : x.c }
            if x.b == x.c { return x.b }
            if t == .i1, let y = constant(x.b), let n = constant(x.c), y != n {
                if y == 1 { return x.a }
                x = CgInst(op: .xor, type: .i1, a: x.a, b: const(.i1, 1)); changes += 1
                return simplify1(x)
            }
            if t.isInt, t != .i1, let y = constant(x.b), let n = constant(x.c) { return chosen(&x, y, n) }
        case .lea:
            if x.b >= 0, let c = constant(x.b) {
                x.imm = x.imm &+ Int64(bitPattern: c) &* Int64(x.aux); x.b = -1; x.aux = 1; changes += 1
            }
            if x.b < 0 && x.imm == 0 { return x.a }
            guard x.b < 0, let y = def(x.a) else { return nil }
            let sum = x.imm.addingReportingOverflow(y.imm)
            if sum.overflow { return nil }
            switch y.op {
            case .iconst: return const(.i64, UInt64(bitPattern: sum.partialValue))
            case .slotaddr: if sum.partialValue.magnitude < 1 << 30 { return shared(CgInst(op: .slotaddr, type: .i64, a: y.a, imm: sum.partialValue)) }
            case .symaddr: if sum.partialValue.magnitude < 1 << 30 { return shared(CgInst(op: .symaddr, type: .i64, sym: y.sym, imm: sum.partialValue)) }
            case .lea where y.b < 0:
                x.a = find(y.a); x.imm = sum.partialValue; changes += 1
                if x.imm == 0 { return x.a }
            default: break
            }
        default: break
        }
        return nil
    }
    /// `x` is y << c or y >> c: with what y is, one operation (positions in a string are packed
    /// into 64 bits, and taken apart and put together again at every step).
    private func shifted(_ x: inout CgInst, _ by: UInt64) -> Int32? {
        let t = x.type, bits = UInt64(t.bits), ones = CgOptimizer.mask(t), isLeft = x.op == .shl
        var c = by, steps = 0
        func become(_ op: CgOp, _ z: Int32, _ k: UInt64) { x.op = op; x.a = z; x.b = const(t, k); changes += 1 }
        while c < bits, steps < 8, let y = def(x.a), y.type == t, y.b >= 0, let k = constant(find(y.b)) {
            steps += 1
            let z = find(y.a), leaves = isLeft ? ones >> c : ones & ones << c      // the bits of y that count
            switch y.op {
            case .and where leaves & ~k == 0, .or where leaves & k == 0, .xor where leaves & k == 0:
                become(x.op, z, c)
            case .shl where isLeft && k < bits, .lshr where !isLeft && k < bits:
                if k + c >= bits { return const(t, 0) }
                c += k
                become(x.op, z, c)
            case .lshr where isLeft && k == c && (c < 32 || bits <= 32):
                become(.and, z, ones & ones << c)
                return nil
            case .shl where !isLeft && k < bits:
                fuel = 64
                if range(z, 0, facts: true).high > ones >> k {
                    if k == c && ones >> c <= 0xffff_ffff { become(.and, z, ones >> c) }
                    return nil
                }
                if k == c { return z }
                if k > c { become(.shl, z, k - c); return nil }
                c -= k
                become(.lshr, z, c)
            default: return nil
            }
        }
        return nil
    }
    /// i < 0 || i >= n, i >= 0 && i < n: one comparison, if n isn't negative.
    private func range(_ x: inout CgInst) -> Int32? {
        guard let p = def(x.a), let q = def(x.b), p.op == .icmp, q.op == .icmp, p.type == q.type, find(p.a) == find(q.a) else { return nil }
        let isOut = x.op == .or, zero = isOut ? CgCC.slt.rawValue : CgCC.sge.rawValue, end = isOut ? CgCC.sge.rawValue : CgCC.slt.rawValue
        for (y, z) in [(p, q), (q, p)] where y.aux == zero && z.aux == end && constant(find(y.b)) == 0 && isPositive(find(z.b)) {
            x = CgInst(op: .icmp, type: p.type, aux: isOut ? CgCC.uge.rawValue : CgCC.ult.rawValue, a: find(p.a), b: find(z.b)); changes += 1
            return comparison(&x)
        }
        return nil
    }
    /// c ? y : n with constants whose difference is 1, or of which one is 0 and the other a
    /// far bit: arithmetic with the condition.
    private func chosen(_ x: inout CgInst, _ y: UInt64, _ n: UInt64) -> Int32? {
        let t = x.type, d = (y &- n) & CgOptimizer.mask(t)
        let isOne = d == 1 || d == CgOptimizer.mask(t), bit = y | n
        if !isOne && !((y == 0 || n == 0) && bit > 0xffff_ffff && bit & (bit - 1) == 0) { return nil }
        let isInverted = isOne ? d != 1 : y == 0
        var c = x.a
        if isInverted {
            if let i = def(c), i.op == .icmp { c = here(CgInst(op: .icmp, type: i.type, aux: i.aux ^ 1, a: find(i.a), b: find(i.b)), .i1) }
            else { c = here(CgInst(op: .xor, type: .i1, a: c, b: const(.i1, 1)), .i1) }
        }
        changes += 1
        let z = here(CgInst(op: .zext, type: t, aux: CgType.i1.rawValue, a: c), t)
        if !isOne { x = CgInst(op: .shl, type: t, a: z, b: const(t, UInt64(bit.trailingZeroBitCount))); return nil }
        let base = isInverted ? y : n
        if base == 0 { return z }
        x = CgInst(op: .add, type: t, a: z, b: const(t, base))
        return nil
    }
    /// A new instruction before the one that is looked at.
    private func here(_ i: CgInst, _ t: CgType) -> Int32 {
        list.append(Int32(f.insts.count))
        return newValue(i, t)
    }
    /// `simplify` once more for what it made, without going on from there.
    private func simplify1(_ x: CgInst) -> Int32? {
        guard let c = constant(x.b) else { return nil }
        if let k = constant(x.a) { return fold(x.op, x.type, k, c).map { const(x.type, $0) } }
        if c == 0 { return x.op == .and ? x.b : x.a }
        return nil
    }

    private func comparison(_ x: inout CgInst) -> Int32? {
        var cc = CgCC(rawValue: x.aux)!
        let t = x.type
        if constant(x.a) != nil && constant(x.b) == nil { swap(&x.a, &x.b); cc = cc.swapped; x.aux = cc.rawValue }
        if x.a == x.b { return const(.i1, cc == .eq || cc == .ule || cc == .uge || cc == .sle || cc == .sge ? 1 : 0) }
        if t != .i1, let yes = decide(cc, x.a, x.b) { return const(.i1, yes ? 1 : 0) }
        // Signed comparisons of what isn't negative with what is
        if cc == .slt || cc == .sge, let c = constant(x.b), CgOptimizer.signed(c, t) <= 0, isPositive(x.a) { return const(.i1, cc == .sge ? 1 : 0) }
        if cc == .sgt || cc == .sle, let c = constant(x.b), CgOptimizer.signed(c, t) <= 0, isPositive(x.a) {
            if c != 0 { return const(.i1, cc == .sgt ? 1 : 0) }
            cc = cc == .sgt ? .ne : .eq; x.aux = cc.rawValue; changes += 1
        }
        guard let c = constant(x.b) else {
            if cc == .eq || cc == .ne, let y = def(x.a), let z = def(x.b), y.op == z.op, y.op == .bswap || y.op == .zext || y.op == .sext {
                let a = find(y.a), b = find(z.a)
                if f.values[a].type == f.values[b].type {
                    x.a = a; x.b = b; x.type = f.values[a].type; changes += 1
                    if a == b { return const(.i1, cc == .eq ? 1 : 0) }
                }
            }
            return nil
        }
        if let k = constant(x.a) { return const(.i1, CgOptimizer.compare(cc, t, k, c) ? 1 : 0) }
        let ones = CgOptimizer.mask(t), low: UInt64 = 1 << UInt64(t.bits - 1)
        switch cc {
        case .ult: if c == 0 { return const(.i1, 0) }; if c == 1 { cc = .eq; x.b = const(t, 0) }
        case .uge: if c == 0 { return const(.i1, 1) }; if c == 1 { cc = .ne; x.b = const(t, 0) }
        case .ugt: if c == ones { return const(.i1, 0) }; if c == 0 { cc = .ne }
        case .ule: if c == ones { return const(.i1, 1) }; if c == 0 { cc = .eq }
        case .slt: if c == low { return const(.i1, 0) }
        case .sge: if c == low { return const(.i1, 1) }
        case .sgt: if c == low - 1 { return const(.i1, 0) }
        case .sle: if c == low - 1 { return const(.i1, 1) }
        default: break
        }
        if x.aux != cc.rawValue { x.aux = cc.rawValue; changes += 1 }
        guard cc == .eq || cc == .ne, let c = constant(x.b) else { return nil }
        if t == .i1 {
            // b == 1, b != 0: b itself
            if (cc == .eq) == (c == 1) { return x.a }
            x = CgInst(op: .xor, type: .i1, a: x.a, b: const(.i1, 1)); changes += 1
            return nil
        }
        guard let y = def(x.a) else { return nil }
        switch y.op {
        case .zext:
            let z = find(y.a), zt = f.values[z].type
            if c & ~CgOptimizer.mask(zt) != 0 { return const(.i1, cc == .eq ? 0 : 1) }
            x.a = z; x.type = zt; x.b = const(zt, c); changes += 1
            return comparison1(&x)
        case .and:
            if let k = constant(find(y.b)), c & ~k != 0 { return const(.i1, cc == .eq ? 0 : 1) }
        case .or:
            if let k = constant(find(y.b)), k & ~c != 0 { return const(.i1, cc == .eq ? 0 : 1) }
        case .bswap: x.a = find(y.a); x.b = const(t, c.byteSwapped >> UInt64(64 - t.bits)); changes += 1
        case .xor: if let k = constant(find(y.b)) { x.a = find(y.a); x.b = const(t, c ^ k); changes += 1 }
        case .add: if let k = constant(find(y.b)) { x.a = find(y.a); x.b = const(t, c &- k); changes += 1 }
        case .select:
            // (b ? 3 : 5) == 3
            if let p = constant(find(y.b)), let q = constant(find(y.c)) {
                let yes = (p == c) == (cc == .eq), no = (q == c) == (cc == .eq)
                if yes == no { return const(.i1, yes ? 1 : 0) }
                if yes { return find(y.a) }
                x = CgInst(op: .xor, type: .i1, a: find(y.a), b: const(.i1, 1)); changes += 1
            }
        default: break
        }
        return nil
    }
    private func comparison1(_ x: inout CgInst) -> Int32? {
        guard x.type == .i1, let c = constant(x.b) else { return nil }
        if (x.aux == CgCC.eq.rawValue) == (c == 1) { return x.a }
        x = CgInst(op: .xor, type: .i1, a: x.a, b: const(.i1, 1))
        return nil
    }

    // MARK: Memory

    private func place(_ v: Int32, _ imm: Int64) -> CgPlace {
        var x = v, offset = imm, steps = 0
        while let i = def(x), steps < 32 {
            steps += 1
            if i.op == .slotaddr { return CgPlace(root: -2 - Int64(i.a), offset: offset &+ i.imm, known: true) }
            if i.op == .symaddr { return CgPlace(root: 1 << 40 + Int64(i.sym), offset: offset &+ i.imm, known: true) }
            if i.op == .lea {
                if i.b < 0 { offset = offset &+ i.imm; x = find(i.a); continue }
                if slotOf[v] >= 0 { return CgPlace(root: -2 - Int64(slotOf[v]), offset: 0, known: false) }
            }
            break
        }
        // (A long way from the slot: more steps than we take.)
        if Int(v) < slotOf.count && slotOf[v] >= 0 { return CgPlace(root: -2 - Int64(slotOf[v]), offset: 0, known: false) }
        return CgPlace(root: Int64(number[x] >> 1), offset: offset, known: true)
    }
    private func isPrivate(_ root: Int64) -> Bool { root <= -2 && !slotEscapes[Int(-2 - root)] }
    /// A write there may change what is known of `k`.
    private func mayTouch(_ p: CgPlace, _ size: Int, _ k: CgKnown) -> Bool {
        if p.root == k.root {
            return !p.known || (p.offset < k.offset &+ Int64(k.type.size) && k.offset < p.offset &+ Int64(size))
        }
        if isPrivate(p.root) || isPrivate(k.root) { return false }
        // Two slots, a slot and a symbol, two symbols that this module defines. (Others may
        // be bounds of a section that a symbol of ours is in.)
        let a = p.root <= -2, b = k.root <= -2, s = p.root >= 1 << 40, u = k.root >= 1 << 40
        if s && u { return !(isDefined(p.root) && isDefined(k.root)) }
        return !((a || s) && (b || u))
    }
    private func isDefined(_ root: Int64) -> Bool { f.module.symbols[Int(root - 1 << 40)].defined }
    private func forget(_ p: CgPlace, _ size: Int) {
        var n = 0
        for k in 0..<known.count where !mayTouch(p, size, known[k]) { known[n] = known[k]; n += 1 }
        known.truncate(n)
    }
    /// Somebody else may write now: only slots whose address nobody has keep their contents.
    private func forgetShared() {
        var n = 0
        for k in 0..<known.count where isPrivate(known[k].root) { known[n] = known[k]; n += 1 }
        known.truncate(n)
    }
    private func remember(_ p: CgPlace, _ t: CgType, _ v: Int32) {
        if !p.known { return }
        if known.count >= 48 { for k in 1..<known.count { known[k - 1] = known[k] }; known.removeLast() }
        known.append(CgKnown(root: p.root, offset: p.offset, type: t, value: v))
    }
    private func contents(_ p: CgPlace, _ t: CgType) -> Int32? {
        if !p.known { return nil }
        for i in stride(from: known.count - 1, through: 0, by: -1) {
            let k = known[i]
            if k.root != p.root { continue }
            if k.offset == p.offset && k.type == t { return find(k.value) }
            let at = p.offset &- k.offset
            if at < 0 || at + Int64(t.size) > Int64(k.type.size) || !t.isInt { continue }
            // Part of a constant
            let v = find(k.value)
            if def(v)?.op == .vzero { return const(t, 0) }
            if let c = constant(v), t != .i1 || c >> UInt64(8 * at) & 0xff <= 1 { return const(t, c >> UInt64(8 * at)) }
        }
        return nil
    }

    // MARK: One pass over the function

    /// Which slots' addresses are only used to load and store, and which are never read.
    private func findSlots() {
        slotEscapes.fill(false, f.slots.count); slotIsRead.fill(false, f.slots.count)
        slotOf.fill(-1, f.values.count)
        for k in 0..<cfg.order.count {
            let b = f.blocks[cfg.order[k]]
            for i in b.first..<(b.first + b.count) {
                let x = f.insts[i]
                if x.op == .slotaddr { slotOf[x.result] = x.a; continue }
                if x.op == .lea, slotOf[x.a] >= 0, x.b < 0 || slotOf[x.b] < 0 { slotOf[x.result] = slotOf[x.a]; continue }
                if x.op == .load, slotOf[x.a] >= 0 { slotIsRead[slotOf[x.a]] = true; continue }
                if x.op == .store, slotOf[x.a] >= 0 {
                    if x.volatile { slotIsRead[slotOf[x.a]] = true }
                    if slotOf[x.b] >= 0 { slotEscapes[slotOf[x.b]] = true }
                    continue
                }
                f.forEachUse(x) { if slotOf[$0] >= 0 { slotEscapes[slotOf[$0]] = true } }
            }
        }
    }

    private func pass() {
        let n = f.blocks.count
        cfg.build(f, layout: false)
        dom.build(cfg, n)
        findSlots()
        repl.removeAll(); number.removeAll()
        for v in 0..<f.values.count { repl.append(Int32(v)); number.append(Int32(v) * 2) }
        factValue.fill(0, f.values.count); factBlock.fill(-1, f.values.count); signBlock.fill(-1, f.values.count)
        var size = 64
        while size < f.insts.count { size *= 2 }
        heads.fill(-1, size); seen.removeAll()
        findHomes()
        live.fill(false, n); visited.fill(false, n)
        list.removeAll(); listStart.fill(0, n); listCount.fill(0, n); prelude.removeAll()
        known.removeAll(); knownBlock = -1
        live[0] = true
        uses.fill(0, f.values.count)
        for k in 0..<cfg.order.count {
            let blk = f.blocks[cfg.order[k]]
            for i in blk.first..<(blk.first + blk.count) { f.forEachUse(f.insts[i]) { uses[$0] += 1 } }
        }
        cut.removeAll()
        // What isn't live at its turn stays unreachable: that is what `visit` and `parameters`
        // rely on. Only a loop with more than one way in breaks that rule, where a block may
        // be reached from a later one that it doesn't dominate. If what dominates such a block
        // is reachable, it is visited as it is, and looked at again when all is decided.
        // (Then every visited block's dominators were visited, too. A later block r that
        // reaches b for the first time isn't dominated by b, so b is such a block; but what
        // dominates b dominates r, was visited, and so b was.)
        var doubtful = false
        for k in 0..<cfg.order.count {
            let b = cfg.order[k]
            if live[b] { visit(b); continue }
            if visited[dom.idom[b]] && isEnteredLate(b) { doubtful = true; visit(b) }
        }
        if doubtful { onlyReachable() }
        reportCut()
        rebuild()
    }
    /// Whether a block that comes later and isn't dominated by `b` goes to it.
    private func isEnteredLate(_ b: Int32) -> Bool {
        for p in cfg.predStart[b]..<cfg.predStart[b + 1] {
            let q = cfg.preds[p]
            if cfg.position[q] > cfg.position[b] && !dom.dominates(b, q) { return true }
        }
        return false
    }
    /// Blocks that were visited in case something leads to them count only if something does.
    private func onlyReachable() {
        live.fill(false, f.blocks.count); work.removeAll()
        live[0] = true; work.append(0)
        while work.count > 0 {
            let b = work[work.count - 1]
            work.removeLast()
            f.forEachSuccessor(f.insts[list[listStart[b] + listCount[b] - 1]]) { if !live[$0] { live[$0] = true; work.append($0) } }
        }
        for b in 0..<f.blocks.count where !live[b] { visited[b] = false }
    }

    /// What this round proved unreachable: blocks that a decided branch doesn't go to any
    /// more, and what stands after a check that always traps. The functions that they refer
    /// to, and what is left does not, go to `module.unreached`. (Not blocks that nothing
    /// led to before: no branch was decided for them here, so losing their calls is not
    /// explained by it.) An address is in the function's first block since an earlier round
    /// or since before the code was inlined here: it goes away with the last use of it.
    private func reportCut() {
        func address(_ v: Int32) -> Int32? {
            guard let x = def(find(v)), x.op == .symaddr || x.op == .symabs else { return nil }
            return x.sym
        }
        for k in 0..<cfg.order.count where !visited[cfg.order[k]] {
            let blk = f.blocks[cfg.order[k]]
            for i in blk.first..<(blk.first + blk.count) {
                if f.insts[i].sym >= 0 { cut.append(f.insts[i].sym) }
                f.forEachUse(f.insts[i]) { if let s = address($0) { cut.append(s) } }
            }
        }
        if cut.count == 0 { return }
        var left: Set<Int32> = []
        for b in 0..<f.blocks.count where visited[b] {
            for k in listStart[b]..<(listStart[b] + listCount[b]) {
                if f.insts[list[k]].sym >= 0 { left.insert(f.insts[list[k]].sym) }
                f.forEachUse(f.insts[list[k]]) { if let s = address($0) { left.insert(s) } }
            }
        }
        for k in 0..<cut.count where left.insert(cut[k]).inserted { f.module.unreached.append(CgReference(from: f.symbol, to: cut[k])) }
    }

    /// The edges from `p` to `b`: `body` gets where the arguments are in the pool, and which.
    func forEachEdge(_ p: Int32, _ b: Int32, _ body: (Int32, Int) -> Void) {
        let x = visited[p] ? f.insts[list[Int(listStart[p] + listCount[p]) - 1]] : f.terminator(p)
        switch x.op {
        case .jump: if f.pool[x.poolStart] == b { body(x.poolStart + 2, 0) }
        case .br:
            if f.pool[x.poolStart] == b { body(x.poolStart + 2, 0) }
            let e = x.poolStart + 2 + f.pool[x.poolStart + 1]
            if f.pool[e] == b { body(e + 2, 1) }
        case .switch_:
            for k in 0...f.pool[x.poolStart + 1] where f.pool[x.poolStart + (k == 0 ? 0 : 1 + k)] == b { body(-1, Int(k)) }
        case .yield: if x.b == b { body(-1, 0) }; if x.c == b { body(-1, 1) }
        default: break
        }
    }

    private func visit(_ b: Int32) {
        block = b; epoch += 1
        listStart[b] = Int32(list.count)
        // Who can come here?
        var edges = 0, from: Int32 = -1, which = 0
        for p in cfg.predStart[b]..<cfg.predStart[b + 1] {
            let q = cfg.preds[p]
            if !visited[q] && cfg.position[q] <= cfg.position[b] && q != b { continue }      // unreachable
            // (A predecessor with two edges is in the list twice.)
            if p > cfg.predStart[b] && cfg.preds[p - 1] == q { continue }
            forEachEdge(q, b) { _, k in edges += 1; from = q; which = k }
        }
        // (Not live: what is passed may come from a block that is never visited.)
        if b != 0 && live[b] { parameters(b) }
        let only = edges == 1 && visited[from]
        if !(only && knownBlock == from) { known.removeAll() }
        if only {
            let x = f.insts[list[Int(listStart[from] + listCount[from]) - 1]]
            if x.op == .br { learn(x.a, which == 0 ? 1 : 0) } else if x.op == .switch_ && which > 0 {
                learn(x.a, UInt64(bitPattern: f.cases[Int(x.imm) + which - 1]) & CgOptimizer.mask(x.type))
            }
        }
        rotated(b)
        let blk = f.blocks[b]
        for i in blk.first..<(blk.first + blk.count) where !instruction(i) {
            for j in (i + 1)..<max(i + 1, blk.first + blk.count) where f.insts[j].sym >= 0 { cut.append(f.insts[j].sym) }
            break
        }
        listCount[b] = Int32(list.count) - listStart[b]
        visited[b] = true
        knownBlock = b
        f.forEachSuccessor(f.insts[list[list.count - 1]]) { live[$0] = true }
    }

    /// Parameters that every predecessor passes the same value.
    private func parameters(_ b: Int32) {
        let first = f.blocks[b].paramStart
        for k in 0..<f.blocks[b].paramCount {
            var same: Int32 = -1, differs = false
            for p in cfg.predStart[b]..<cfg.predStart[b + 1] {
                let q = cfg.preds[p]
                if !visited[q] && cfg.position[q] <= cfg.position[b] && q != b { continue }
                forEachEdge(q, b) { at, _ in
                    let v = find(f.pool[at + k])
                    if v == first + k || v == same { return }
                    if same >= 0 { differs = true }
                    same = v
                }
                if differs { break }
            }
            if !differs && same >= 0 { replace(first + k, same) }
        }
    }

    /// False: the block ends here.
    private func instruction(_ i: Int32) -> Bool {
        var x = f.insts[i]
        operands(&x)
        if x.resultCount == 2, uses[x.result + 1] == 0 {
            // Nobody asks whether it overflows.
            var op = x.op
            switch x.op {
            case .saddo, .uaddo: op = .add
            case .ssubo, .usubo: op = .sub
            case .smulo, .umulo: op = .mul
            default: break
            }
            if op != x.op { x.op = op; x.resultCount = 1; f.values[x.result + 1].def = -1; f.insts[i] = x; changes += 1 }
        }
        if x.resultCount == 2, x.type != .i1, let (op, sum, flag) = CgOptimizer.unchecked(x.op) {
            // Can it overflow?
            let flags = proved(sum, x.type, x.a, x.b)
            if flags & flag != 0 {
                replace(x.result + 1, const(.i1, 0))
                x.op = op; x.aux = flags; x.resultCount = 1; f.values[x.result + 1].def = -1; f.insts[i] = x
            }
        }
        switch x.op {
        case .iconst, .fconst, .vzero, .symaddr, .symabs, .slotaddr:
            let v = shared(CgInst(op: x.op, type: x.type, a: x.a, sym: x.sym, imm: x.imm))
            repl[x.result] = v; number[x.result] = number[v]
            return true
        case .load:
            if x.volatile { f.insts[i] = x; list.append(i); return true }
            let p = place(x.a, x.imm)
            if let v = contents(p, x.type) {
                if x.aux == 1 && constant(v) == nil && !isPositive(v) { signBlock[number[v] >> 1] = block }
                replace(x.result, v); return true
            }
            f.insts[i] = x; list.append(i)
            remember(p, x.type, x.result)
            return true
        case .store:
            let p = place(x.a, x.imm)
            if !x.volatile {
                if isPrivate(p.root) && !slotIsRead[Int(-2 - p.root)] { changes += 1; return true }
                // It is there already
                if let v = contents(p, x.type), v == x.b { changes += 1; return true }
            }
            // The padding after it, too: a wider store may write it (stores.swift).
            forget(p, x.type.size + Int(x.aux))
            f.insts[i] = x; list.append(i)
            if !x.volatile { remember(p, x.type, x.b) }
            return true
        case .trapif:
            if let c = constant(x.a) {
                changes += 1
                if c == 0 { return true }
                f.insts[i] = CgInst(op: .trap, type: .void); list.append(i)
                return false
            }
            if let y = def(x.a), y.op == .or {
                // Two checks: the flags of each comparison are there anyway.
                changes += 1
                f.insts[i] = CgInst(op: .barrier, type: .void)
                for v in [y.a, y.b] {
                    let c = use(find(v))
                    if constant(c) == 0 { continue }
                    let u = bounds(c)
                    list.append(Int32(f.insts.count))
                    f.insts.append(CgInst(op: .trapif, type: .void, a: u, imm: x.imm))
                    if u != c { learn(u, 0) }
                    learn(c, 0)
                }
                return true
            }
            let c = x.a
            x.a = bounds(c)
            f.insts[i] = x; list.append(i)
            if x.a != c { learn(x.a, 0) }
            learn(c, 0)
            return true
        case .br:
            let t = x.poolStart, e = t + 2 + f.pool[t + 1]
            var to: Int32 = -1
            if let c = constant(x.a) { to = c == 1 ? t : e } else if f.pool[t] == f.pool[e] {
                to = t
                for k in 0..<f.pool[t + 1] where f.pool[t + 2 + k] != f.pool[e + 2 + k] { to = -1; break }
            }
            if to >= 0 {
                x = CgInst(op: .jump, type: .void, poolStart: to, poolCount: 2 + f.pool[to + 1]); changes += 1
            } else if let y = def(x.a), y.op == .xor, y.type == .i1, constant(find(y.b)) == 1 {
                // br !c, a, b
                let at = Int32(f.pool.count)
                for k in 0..<(2 + f.pool[e + 1]) { f.pool.append(f.pool[e + k]) }
                for k in 0..<(2 + f.pool[t + 1]) { f.pool.append(f.pool[t + k]) }
                x.a = find(y.a); x.poolStart = at; x.poolCount = Int32(f.pool.count) - at; changes += 1
            }
            f.insts[i] = x; list.append(i)
            return true
        case .switch_:
            if let c = constant(x.a) {
                var to = f.pool[x.poolStart]
                for k in 0..<f.pool[x.poolStart + 1] where UInt64(bitPattern: f.cases[Int(x.imm) + Int(k)]) & CgOptimizer.mask(x.type) == c { to = f.pool[x.poolStart + 2 + k]; break }
                let at = Int32(f.pool.count)
                f.pool.append(to); f.pool.append(0)
                x = CgInst(op: .jump, type: .void, poolStart: at, poolCount: 2); changes += 1
            }
            f.insts[i] = x; list.append(i)
            return true
        case .fill, .call, .callind, .cobegin, .cobeginind, .coend, .machine, .atomicload, .atomicstore, .atomicrmw, .cmpxchg, .fence, .barrier,
             .alloca, .stacksave, .stackrestore, .yield:
            forgetShared()
            epoch += 1
            f.insts[i] = x; list.append(i)
            return true
        case .jump, .ret, .tailcall, .tailcallind, .trap:
            f.insts[i] = x; list.append(i)
            return true
        case .saddo, .uaddo, .ssubo, .usubo, .smulo, .umulo:
            if constant(x.a) != nil && constant(x.b) == nil && x.op != .ssubo && x.op != .usubo { swap(&x.a, &x.b) }
            if let c = constant(x.b) {
                if let k = constant(x.a), let (v, o) = foldChecked(x.op, x.type, k, c) {
                    replace(x.result, const(x.type, v)); replace(x.result + 1, const(.i1, o ? 1 : 0))
                    return true
                }
                let isMul = x.op == .smulo || x.op == .umulo
                if c == (isMul ? 1 : 0) { replace(x.result, x.a); replace(x.result + 1, const(.i1, 0)); return true }
                if c == 0 { replace(x.result, x.b); replace(x.result + 1, const(.i1, 0)); return true }
            }
        case .add128, .sub128, .uadd128o, .usub128o, .sadd128o, .ssub128o, .umulwide, .smulwide, .udivwide:
            // (Four operands, or rare.)
            f.insts[i] = x; list.append(i)
            return true
        default:
            // What was proved about a sum is about these operands.
            let before = x.op, flags = x.aux, a = x.a, b = x.b, isSum = x.op == .add || x.op == .sub || x.op == .mul
            if isSum { x.aux = 0 }
            if let v = simplify(&x) { replace(x.result >= 0 ? x.result : f.insts[i].result, v); return true }
            if x.op != before { x.result = f.insts[i].result; x.resultCount = 1 }
            else if isSum && (x.a == a && x.b == b || x.op != .sub && x.a == b && x.b == a) { x.aux = flags }
        }
        f.insts[i] = x
        // Computed before?
        var k = CgKey(op: x.op, type: x.type, aux: x.aux, a: x.a, b: x.b, c: x.c, sym: x.sym, imm: x.imm), opposite: Int32 = 0
        if x.op == .icmp { opposite = normalize(&k) } else if x.op == .xor && x.type == .i1 && constant(x.b) == 1 {
            number[x.result] = number[x.a] ^ 1
        } else {
            if x.op == .add || x.op == .sub || x.op == .mul { k.aux = 0 }
            if x.op == .add || x.op == .mul || x.op == .and || x.op == .or || x.op == .xor, k.a > k.b { swap(&k.a, &k.b) }
        }
        if let s = lookup(k) {
            let same = number[s.value] ^ opposite ^ (x.op == .icmp ? opposites(s.value) : 0)
            if x.op == .icmp { number[x.result] = same } else if x.resultCount == 1 { number[x.result] = number[s.value] }
            let isHere = s.block == block && s.epoch == epoch
            if (isHere || !isCheap(x)) && (x.op != .icmp || same == number[s.value]) {
                for r in 0..<Int32(x.resultCount) { replace(x.result + r, s.value + r) }
                return true
            }
            if x.op == .icmp, let c = fact(x.result) { replace(x.result, const(.i1, c)); return true }
        } else if x.op == .icmp { sign(x.result, opposite) }
        list.append(i)
        insert(k, x.result, block)
        return true
    }
    /// Comparisons have a number for one of `a < b` and `a >= b`; the other is its opposite.
    private func sign(_ v: Int32, _ opposite: Int32) { number[v] = v * 2 + opposite }
    private func opposites(_ v: Int32) -> Int32 { number[v] & 1 }
    private func normalize(_ k: inout CgKey) -> Int32 {
        var cc = CgCC(rawValue: k.aux)!
        if constant(k.b) == nil && k.a > k.b { swap(&k.a, &k.b); cc = cc.swapped }
        k.aux = cc.rawValue & ~1
        return Int32(cc.rawValue & 1)
    }
    /// Cheaper to do again than to keep in a register from another block or over a call.
    private func isCheap(_ x: CgInst) -> Bool {
        switch x.op {
        case .lea, .icmp, .fcmp, .zext, .sext, .trunc, .bitcast, .neg, .not, .select: return true
        case .add, .sub, .and, .or, .xor, .shl, .lshr, .ashr: return constant(x.b) != nil || x.type == .i1
        default: return false
        }
    }

    private func operands(_ x: inout CgInst) {
        func pooled(_ at: Int32, _ n: Int32) {
            for k in 0..<n {
                let v = f.pool[at + k], u = use(v)
                if u != v { f.pool[at + k] = u }
            }
        }
        switch x.op {
        case .iconst, .fconst, .vzero, .symaddr, .symabs, .slotaddr, .fence, .barrier, .stacksave, .trap: break
        case .call, .cobegin, .callind, .cobeginind, .tailcall, .tailcallind, .ret, .yield:
            if x.op != .yield && x.a >= 0 { x.a = use(x.a) }
            pooled(x.poolStart, x.poolCount)
        case .coend: x.a = use(x.a); x.b = use(x.b)
        case .jump: pooled(x.poolStart + 2, f.pool[x.poolStart + 1])
        case .br:
            x.a = use(x.a)
            pooled(x.poolStart + 2, f.pool[x.poolStart + 1])
            let e = x.poolStart + 2 + f.pool[x.poolStart + 1]
            pooled(e + 2, f.pool[e + 1])
        case .switch_: x.a = use(x.a)
        case .machine where x.poolCount > 0: pooled(x.poolStart, x.poolCount)
        default:
            if x.a >= 0 { x.a = use(x.a) }
            if x.b >= 0 { x.b = use(x.b) }
            if x.c >= 0 { x.c = use(x.c) }
            if x.d >= 0 { x.d = use(x.d) }
        }
    }

    // MARK: Putting it together again

    /// The sum without a check, and which of the proofs (ranges.swift) makes it do.
    private static func unchecked(_ op: CgOp) -> (CgOp, CgSum, UInt8)? {
        switch op {
        case .saddo: return (.add, .add, 1)
        case .uaddo: return (.add, .add, 2)
        case .ssubo: return (.sub, .sub, 1)
        case .usubo: return (.sub, .sub, 2)
        case .smulo: return (.mul, .mul, 1)
        case .umulo: return (.mul, .mul, 2)
        default: return nil
        }
    }
    private static func hasEffect(_ x: CgInst) -> Bool {
        switch x.op {
        case .store, .fill, .atomicload, .atomicstore, .atomicrmw, .cmpxchg, .fence, .barrier, .call, .callind, .cobegin, .cobeginind,
             .coend, .machine, .alloca, .stackrestore, .trapif: return true
        case .load: return x.volatile
        default: return x.op.isTerminator
        }
    }

    private func rebuild() {
        let n = f.blocks.count
        // What is used, from what has an effect. (An operand was looked up when its
        // instruction was visited; what a loop passes back may have been replaced since.)
        needed.fill(false, f.values.count); work.removeAll()
        func need(_ v: Int32) { if !needed[v] { needed[v] = true; work.append(v) } }
        for b in 0..<Int32(n) where visited[b] {
            for k in listStart[b]..<(listStart[b] + listCount[b]) {
                let x = f.insts[list[k]]
                if !CgOptimizer.hasEffect(x) { continue }
                if x.op == .jump { continue }
                if x.op == .br { need(find(x.a)); continue }
                f.forEachUse(x) { need(find($0)) }
            }
        }
        while work.count > 0 {
            let v = work[work.count - 1]
            work.removeLast()
            let d = f.values[v].def
            if d >= 0 { let x = f.insts[d]; if !x.op.isTerminator { f.forEachUse(x) { need(find($0)) } }; continue }
            let b = -1 - d
            if b == 0 { continue }
            let k = v - f.blocks[b].paramStart
            for p in cfg.predStart[b]..<cfg.predStart[b + 1] where visited[cfg.preds[p]] {
                forEachEdge(cfg.preds[p], b) { at, _ in need(find(f.pool[at + k])) }
            }
        }
        incoming.fill(0, n)
        for b in 0..<Int32(n) where visited[b] {
            f.forEachSuccessor(f.insts[list[listStart[b] + listCount[b] - 1]]) { incoming[$0] += 1 }
        }
        // An argument that nobody needs is a constant.
        block = 0
        func edge(_ at: Int32) {
            let b = f.pool[at]
            for k in 0..<f.pool[at + 1] {
                let p = f.blocks[b].paramStart + k
                if needed[p] && repl[p] == p { f.pool[at + 2 + k] = find(f.pool[at + 2 + k]); continue }
                let t = f.values[p].type
                let c = t.isInt ? const(t, 0) : t == .v128 ? shared(CgInst(op: .vzero, type: t)) : shared(CgInst(op: .fconst, type: t))
                // It may have been there without being needed until now.
                if Int(c) < needed.count { needed[c] = true }
                f.pool[at + 2 + k] = c
            }
        }
        for b in 0..<Int32(n) where visited[b] {
            let i = list[listStart[b] + listCount[b] - 1], x = f.insts[i]
            if x.op == .jump { edge(x.poolStart) } else if x.op == .br { edge(x.poolStart); edge(x.poolStart + 2 + f.pool[x.poolStart + 1]) }
        }
        out.removeAll()
        func copy(_ i: Int32) {
            var x = f.insts[i]
            if !CgOptimizer.hasEffect(x) {
                var wanted = false
                for r in 0..<Int32(x.resultCount) where Int(x.result + r) >= needed.count || needed[x.result + r] { wanted = true }
                if !wanted { changes += 1; return }
            }
            // Values that were replaced after the instruction was visited (loops).
            settle(&x)
            for r in 0..<Int32(x.resultCount) { f.values[x.result + r].def = Int32(out.count) }
            out.append(x)
        }
        for b in 0..<Int32(n) where !isMerged(b) {
            let first = Int32(out.count)
            if !visited[b] {
                out.append(CgInst(op: .trap, type: .void))
                f.blocks[b].first = first; f.blocks[b].count = 1
                continue
            }
            if b == 0 { for k in 0..<prelude.count { copyConstant(prelude[k]) } }
            var c = b
            while true {
                let end = listStart[c] + listCount[c] - 1, x = f.insts[list[end]]
                for k in listStart[c]..<end { copy(list[k]) }
                if x.op == .jump, isMerged(f.pool[x.poolStart]) { c = f.pool[x.poolStart]; changes += 1; continue }
                copy(list[end])
                break
            }
            f.blocks[b].first = first; f.blocks[b].count = Int32(out.count) - first
        }
        // Blocks that became part of another one
        for b in 1..<max(1, Int32(n)) where isMerged(b) {
            f.blocks[b].first = Int32(out.count); f.blocks[b].count = 1
            out.append(CgInst(op: .trap, type: .void))
        }
        f.insts.removeAll()
        f.insts.append(out.base, out.count)
    }
    private func copyConstant(_ i: Int32) {
        let x = f.insts[i]
        if Int(x.result) < needed.count && !needed[x.result] { return }
        f.values[x.result].def = Int32(out.count)
        out.append(x)
    }
    /// `b` has one predecessor, which only jumps to it: it is written there.
    private func isMerged(_ b: Int32) -> Bool {
        if b == 0 || !visited[b] || incoming[b] != 1 { return false }
        for k in 0..<f.blocks[b].paramCount { let v = f.blocks[b].paramStart + k; if repl[v] == v { return false } }
        for p in cfg.predStart[b]..<cfg.predStart[b + 1] where visited[cfg.preds[p]] {
            let q = cfg.preds[p], x = f.insts[list[listStart[q] + listCount[q] - 1]]
            if x.op == .jump && f.pool[x.poolStart] == b { return q != b }
        }
        return false
    }
    private func settle(_ x: inout CgInst) {
        func pooled(_ at: Int32, _ n: Int32) { for k in 0..<n { let v = f.pool[at + k], u = find(v); if u != v { f.pool[at + k] = u } } }
        switch x.op {
        case .iconst, .fconst, .vzero, .symaddr, .symabs, .slotaddr, .jump: break
        case .call, .cobegin, .callind, .cobeginind, .tailcall, .tailcallind, .ret, .yield:
            if x.op != .yield && x.a >= 0 { x.a = find(x.a) }
            pooled(x.poolStart, x.poolCount)
        case .coend: x.a = find(x.a); x.b = find(x.b)
        case .br, .switch_: x.a = find(x.a)
        case .machine where x.poolCount > 0: pooled(x.poolStart, x.poolCount)
        default:
            if x.a >= 0 { x.a = find(x.a) }
            if x.b >= 0 { x.b = find(x.b) }
            if x.c >= 0 { x.c = find(x.c) }
            if x.d >= 0 { x.d = find(x.d) }
        }
    }

    // MARK: Jumps

    /// Edges to blocks that only jump on, or branch on a parameter which this edge decides.
    private func thread() {
        let n = Int32(f.blocks.count)
        // Parameters used outside of their block: it has to stay in the way.
        usedElsewhere.fill(false, Int(n))
        for b in 0..<n {
            let blk = f.blocks[b]
            for i in blk.first..<(blk.first + blk.count) {
                f.forEachUse(f.insts[i]) { let d = f.values[$0].def; if d < 0 && -1 - d != b { usedElsewhere[-1 - d] = true } }
            }
        }
        for b in 0..<n {
            let i = f.blocks[b].first + f.blocks[b].count - 1
            var steps = 0
            while steps < 8 {
                steps += 1
                let x = f.insts[i]
                if x.op == .jump {
                    guard let to = onward(x.poolStart, from: b) else { break }
                    f.insts[i].poolStart = to
                    f.insts[i].poolCount = 2 + f.pool[to + 1]
                } else if x.op == .br {
                    let e = x.poolStart + 2 + f.pool[x.poolStart + 1]
                    let s = onward(x.poolStart, from: b), u = onward(e, from: b)
                    if s == nil && u == nil { break }
                    let at = Int32(f.pool.count)
                    for p in [s ?? x.poolStart, u ?? e] { for k in 0..<(2 + f.pool[p + 1]) { f.pool.append(f.pool[p + k]) } }
                    f.insts[i].poolStart = at
                    f.insts[i].poolCount = Int32(f.pool.count) - at
                } else { break }
                changes += 1
            }
        }
    }
    // MARK: Switches

    /// Comparisons of one value with one constant after another become a switch, and a
    /// switch that only decides which constants another block gets becomes arithmetic, a
    /// word of bits or a table.
    private func chains() throws(CgError) {
        uses.fill(0, f.values.count)
        for b in 0..<f.blocks.count {
            let blk = f.blocks[b]
            for i in blk.first..<(blk.first + blk.count) { f.forEachUse(f.insts[i]) { uses[$0] += 1 } }
        }
        conditions()
        let n = Int32(f.blocks.count)
        incoming.fill(0, Int(n))
        for b in 0..<n { f.forEachSuccessor(f.terminator(b)) { incoming[$0] += 1 } }
        cfg.build(f, layout: false)
        usedElsewhere.fill(false, Int(n))       // (here: already part of a chain)
        for b in 0..<n where cfg.position[b] >= 0 && !usedElsewhere[b] {
            let x = f.terminator(b)
            links.removeAll(keepingCapacity: true)
            var v: Int32 = -1, otherwise: Int32 = -1
            if x.op == .br {
                guard let (value, k, equal, other) = link(x) else { continue }
                // Only where the chain starts
                if f.blocks[b].count == 2, incoming[b] == 1, isLinked(b, value) { continue }
                v = value; otherwise = other
                add(k, equal)
                var steps = 0
                while steps < 4096 {
                    steps += 1
                    let c = f.pool[otherwise], blk = f.blocks[c]
                    if c == b || blk.count != 2 || blk.paramCount != 0 { break }
                    let y = f.insts[blk.first + 1]
                    guard y.op == .br, y.a == f.insts[blk.first].result, uses[y.a] == 1, let (w, k, equal, other) = link(y), w == v else { break }
                    add(k, equal)
                    if incoming[c] == 1 { usedElsewhere[c] = true }
                    otherwise = other
                }
                if links.count < 4 { continue }
            } else if x.op == .switch_ {
                v = x.a
                otherwise = beyond(f.pool[x.poolStart])
                let count = f.pool[x.poolStart + 1]
                if count > 4096 { continue }
                for k in 0..<count {
                    add(UInt64(bitPattern: f.cases[Int(x.imm) + Int(k)]) & CgOptimizer.mask(x.type), beyond(f.pool[x.poolStart + 2 + k]))
                }
                if links.count < 4 { continue }
            } else { continue }
            // The first of two with the same value counts.
            links.sort { $0.value != $1.value ? $0.value < $1.value : $0.order < $1.order }
            var kept = 1
            for k in 1..<links.count where links[k].value != links[kept - 1].value { links[kept] = links[k]; kept += 1 }
            links.removeLast(links.count - kept)
            if kept < 4 { continue }
            let t = f.values[v].type
            let made = try choose(b, v, t, otherwise)
            if made { changes += 1; continue }
            if x.op != .br { continue }
            let at = Int32(f.pool.count), first = f.cases.count
            for _ in 0..<(links.count + 2) { f.pool.append(-1) }
            f.pool[at] = plainBlock(otherwise); f.pool[at + 1] = Int32(links.count)
            for k in 0..<links.count {
                f.cases.append(Int64(bitPattern: links[k].value))
                let to = plainBlock(links[k].edge)
                f.pool[at + 2 + Int32(k)] = to
            }
            f.insts[f.blocks[b].first + f.blocks[b].count - 1] =
                CgInst(op: .switch_, type: t, a: v, imm: Int64(first), poolStart: at, poolCount: Int32(links.count + 2))
            changes += 1
        }
    }
    /// A branch on `p || q` or `p && q`: two branches, if q is a comparison.
    private func conditions() {
        var b: Int32 = 0
        while b < Int32(f.blocks.count) {
            let i = f.blocks[b].first + f.blocks[b].count - 1, x = f.insts[i]
            guard x.op == .br, let y = def(x.a), y.type == .i1, y.op == .or || y.op == .and, uses[x.a] == 1, constant(y.a) == nil, constant(y.b) == nil else { b += 1; continue }
            var p = y.a, q = y.b
            if def(q)?.op != .icmp || uses[q] != 1 { swap(&p, &q) }
            guard var z = def(q), z.op == .icmp, uses[q] == 1 else { b += 1; continue }
            let t = x.poolStart, e = t + 2 + f.pool[t + 1]
            func edge(_ at: Int32) { for k in 0..<(2 + f.pool[at + 1]) { f.pool.append(f.pool[at + k]) } }
            let second = newBlock(cold: f.blocks[b].cold)
            z.result = -1
            let c = put(z, .i1)
            var at = Int32(f.pool.count)
            edge(t); edge(e)
            put(CgInst(op: .br, type: .void, a: c, poolStart: at, poolCount: Int32(f.pool.count) - at))
            f.blocks[second].count = 2
            at = Int32(f.pool.count)
            if y.op == .or { edge(t); f.pool.append(second); f.pool.append(0) } else { f.pool.append(second); f.pool.append(0); edge(e) }
            f.insts[i] = CgInst(op: .br, type: .void, a: p, poolStart: at, poolCount: Int32(f.pool.count) - at)
            // Its values are used once, now by these.
            while uses.count < f.values.count { uses.append(1) }
            changes += 1
        }
    }
    /// What a branch compares with which constant, where it goes if they are equal, and if not.
    private func link(_ x: CgInst) -> (Int32, UInt64, Int32, Int32)? {
        guard let y = def(x.a), y.op == .icmp, y.type != .i1, let k = constant(y.b) else { return nil }
        let t = x.poolStart, e = t + 2 + f.pool[t + 1]
        if y.aux == CgCC.eq.rawValue { return (y.a, k, t, e) }
        if y.aux == CgCC.ne.rawValue { return (y.a, k, e, t) }
        return nil
    }
    /// Whether the only way to `b` is the "not equal" of a comparison of the same value.
    private func isLinked(_ b: Int32, _ v: Int32) -> Bool {
        for p in cfg.predStart[b]..<cfg.predStart[b + 1] {
            let x = f.terminator(cfg.preds[p])
            if x.op == .br, let (w, _, _, other) = link(x), w == v, f.pool[other] == b { return true }
        }
        return false
    }
    private func add(_ k: UInt64, _ edge: Int32) {
        links.append(CgLink(value: k, edge: edge, order: Int32(links.count)))
    }
    /// The edge to `b`, or where it goes if it only jumps: an edge in the pool, to read. (It
    /// may be the one of an instruction that stays.)
    private func beyond(_ b: Int32) -> Int32 {
        let blk = f.blocks[b]
        if blk.count == 1, blk.paramCount == 0, f.insts[blk.first].op == .jump { return f.insts[blk.first].poolStart }
        let at = Int32(f.pool.count)
        f.pool.append(b); f.pool.append(0)
        return at
    }
    /// A block without parameters that is, or does, the edge at `at`. It gets an edge of its
    /// own: the block that the edge is from may stay, for others who come there, and what is
    /// known in one of the two isn't in the other.
    private func plainBlock(_ at: Int32) -> Int32 {
        if f.pool[at + 1] == 0 { return f.pool[at] }
        let b = newBlock(cold: f.blocks[f.pool[at]].cold), new = Int32(f.pool.count)
        for k in 0..<(2 + f.pool[at + 1]) { f.pool.append(f.pool[at + k]) }
        put(CgInst(op: .jump, type: .void, poolStart: new, poolCount: 2 + f.pool[at + 1]))
        f.blocks[b].count = 1
        return b
    }
    private func newBlock(cold: Bool) -> Int32 {
        f.blocks.append(CgBlock(first: Int32(f.insts.count), cold: cold))
        return Int32(f.blocks.count - 1)
    }
    private func put(_ x: CgInst) { f.insts.append(x) }
    private func put(_ x: CgInst, _ t: CgType) -> Int32 {
        var i = x
        i.result = Int32(f.values.count); i.resultCount = 1
        f.values.append(CgValue(type: t, def: Int32(f.insts.count)))
        f.insts.append(i)
        return i.result
    }
    private func number(_ t: CgType, _ v: UInt64) -> Int32 {
        put(CgInst(op: .iconst, type: t, imm: Int64(bitPattern: v & CgOptimizer.mask(t))), t)
    }

    /// If all cases between the lowest and the highest go to one block with constants: the
    /// constants from the value. `links` is sorted.
    private func choose(_ b: Int32, _ v: Int32, _ t: CgType, _ otherwise: Int32) throws(CgError) -> Bool {
        let low = links[0].value, span = links[links.count - 1].value - low
        if span >= 1024 || span >= UInt64(links.count) * 4 + 8 { return false }
        let to = f.pool[links[0].edge], count = Int(f.pool[links[0].edge + 1])
        if count == 0 || count > 4 || to == b { return false }
        func fits(_ e: Int32) -> Bool {
            if f.pool[e] != to { return false }
            for k in 0..<Int32(count) where constant(f.pool[e + 2 + k]) == nil { return false }
            return true
        }
        for k in 0..<links.count where !fits(links[k].edge) { return false }
        let holes = Int(span) + 1 != links.count
        if holes && !fits(otherwise) { return false }
        // The arguments, by parameter and then by case
        var table = [UInt64](repeating: 0, count: count * (Int(span) + 1)), next = 0
        for i in 0...Int(span) {
            var e = otherwise
            if links[next].value == low + UInt64(i) { e = links[next].edge; next += 1 }
            for k in 0..<count { table[k * (Int(span) + 1) + i] = constant(f.pool[e + 2 + Int32(k)])! }
        }
        // Block b again, at the end, with another end
        let old = f.blocks[b], first = Int32(f.insts.count)
        for i in old.first..<(old.first + old.count - 1) {
            let x = f.insts[i]
            for r in 0..<Int32(x.resultCount) { f.values[x.result + r].def = Int32(f.insts.count) }
            f.insts.append(x)
        }
        f.blocks[b].first = first
        let index = low == 0 ? v : put(CgInst(op: .sub, type: t, a: v, b: number(t, low)), t)
        let inside = number(t, span)
        let test = put(CgInst(op: .icmp, type: t, aux: CgCC.ule.rawValue, a: index, b: inside), .i1)
        let block = Int32(f.blocks.count), at = Int32(f.pool.count)
        f.pool.append(block); f.pool.append(0)
        f.pool.append(f.pool[otherwise]); f.pool.append(f.pool[otherwise + 1])
        for k in 0..<f.pool[otherwise + 1] { f.pool.append(f.pool[otherwise + 2 + k]) }
        put(CgInst(op: .br, type: .void, a: test, poolStart: at, poolCount: Int32(f.pool.count) - at))
        f.blocks[b].count = Int32(f.insts.count) - first

        _ = newBlock(cold: f.blocks[to].cold)
        var args: [Int32] = []
        for k in 0..<count {
            let from = k * (Int(span) + 1), type = f.values[f.blocks[to].paramStart + Int32(k)].type
            args.append(try pick(Array(table[from..<(from + Int(span) + 1)]), type, index, t))
        }
        let jump = Int32(f.pool.count)
        f.pool.append(to); f.pool.append(Int32(count))
        for a in args { f.pool.append(a) }
        put(CgInst(op: .jump, type: .void, poolStart: jump, poolCount: Int32(count) + 2))
        f.blocks[block].count = Int32(f.insts.count) - f.blocks[block].first
        return true
    }
    /// The entry of `list` at `index`, a value of type t that is below its count.
    private func pick(_ list: [UInt64], _ type: CgType, _ index: Int32, _ t: CgType) throws(CgError) -> Int32 {
        var same = true, linear = type.isInt && type != .i1, two = true
        let other = list.first { $0 != list[0] } ?? list[0]
        for (i, x) in list.enumerated() {
            if x != list[0] { same = false }
            if x != other && x != list[0] { two = false }
            if x != (list[0] &+ UInt64(i)) & CgOptimizer.mask(type) { linear = false }
        }
        if same { return number(type, list[0]) }
        if linear {
            var x = index
            if type.bits < t.bits { x = put(CgInst(op: .trunc, type: type, aux: t.rawValue, a: x), type) }
            if type.bits > t.bits { x = put(CgInst(op: .zext, type: type, aux: t.rawValue, a: x), type) }
            if list[0] == 0 { return x }
            return put(CgInst(op: .add, type: type, a: x, b: number(type, list[0])), type)
        }
        let wide = t == .i64 ? index : put(CgInst(op: .zext, type: .i64, aux: t.rawValue, a: index), .i64)
        if two && list.count <= 64 {
            var bits: UInt64 = 0
            for (i, x) in list.enumerated() where x == (type == .i1 ? 1 : other) { bits |= 1 << UInt64(i) }
            let shifted = put(CgInst(op: .lshr, type: .i64, a: number(.i64, bits), b: wide), .i64)
            let bit = put(CgInst(op: .and, type: .i64, a: shifted, b: number(.i64, 1)), .i64)
            let isSet = put(CgInst(op: .icmp, type: .i64, aux: CgCC.ne.rawValue, a: bit, b: number(.i64, 0)), .i1)
            if type == .i1 { return isSet }
            return put(CgInst(op: .select, type: type, a: isSet, b: number(type, other), c: number(type, list[0])), type)
        }
        var bytes: [UInt8] = []
        for x in list { for k in 0..<type.size { bytes.append(UInt8(truncatingIfNeeded: x >> UInt64(8 * k))) } }
        let table = put(CgInst(op: .symaddr, type: .i64, sym: try f.module.table(bytes, align: type.size)), .i64)
        let place = put(CgInst(op: .lea, type: .i64, aux: UInt8(type.size), a: table, b: wide), .i64)
        return put(CgInst(op: .load, type: type, a: place), type)
    }

    /// Where the edge at `at` in the pool leads, a block further: a new edge in the pool.
    private func onward(_ at: Int32, from: Int32) -> Int32? {
        let b = f.pool[at], blk = f.blocks[b]
        if blk.count != 1 || b == from || usedElsewhere[b] || (blk.cold && !f.blocks[from].cold) { return nil }
        let x = f.insts[blk.first]
        let next: Int32
        if x.op == .jump { next = x.poolStart } else if x.op == .br {
            let d = f.values[x.a].def
            if d >= 0 || -1 - d != b { return nil }
            guard let c = constant(f.pool[at + 2 + x.a - blk.paramStart]) else { return nil }
            next = c == 1 ? x.poolStart : x.poolStart + 2 + f.pool[x.poolStart + 1]
        } else { return nil }
        if f.pool[next] == b { return nil }
        let new = Int32(f.pool.count), count = f.pool[next + 1]
        f.pool.append(f.pool[next]); f.pool.append(count)
        for k in 0..<count {
            var v = f.pool[next + 2 + k]
            let d = f.values[v].def
            if d < 0 && -1 - d == b { v = f.pool[at + 2 + v - blk.paramStart] }
            f.pool.append(v)
        }
        return new
    }
}
