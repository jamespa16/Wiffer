// lib/codegen: constants stored next to each other are stored together.
//
// Setting up a value field by field is one `movq $0, x(%rsp)`, 12 bytes, after another.
// In each block, stores of constants to one object are collected until something could see
// or change what they write; then neighbours become wider stores where the last one was.
// Runs after the optimizer, on its copy.

final class CgStoreMerger {
    private struct Item { var offset: Int64, size: Int, value: UInt64, high: UInt64, inst: Int32 }
    /// `base` is a value that points `start` bytes into the object.
    private struct Group { var root: Int64, base: Int32, start: Int64, items: [Item] = [] }

    private var f: CgFunction! = nil
    private let out = CgVec<CgInst>()
    private let escapes = CgVec<Bool>()
    private var groups: [Group] = []
    /// What stands in place of an instruction of the block (from `first`): it goes, or these.
    private var gone: [Bool] = [], instead: [(after: Int32, number: Int, inst: CgInst)] = []

    func run(_ g: CgFunction) {
        f = g
        var some = false
        for i in 0..<f.insts.count where f.insts[i].op == .store { some = true; break }
        if !some { return }
        findEscapes()
        out.removeAll()
        for b in 0..<f.blocks.count {
            let blk = f.blocks[b], first = Int32(out.count)
            merge(blk)
            var k = 0
            instead.sort { $0.after != $1.after ? $0.after < $1.after : $0.number < $1.number }
            for i in blk.first..<(blk.first + blk.count) {
                if !gone[Int(i - blk.first)] { out.append(f.insts[i]) }
                while k < instead.count && instead[k].after == i { out.append(instead[k].inst); k += 1 }
            }
            f.blocks[b].first = first; f.blocks[b].count = Int32(out.count) - first
        }
        f.insts.removeAll()
        f.insts.append(out.base, out.count)
        // Only now: until here the definitions were looked up in the old list.
        for i in 0..<f.insts.count {
            let x = f.insts[i]
            for r in 0..<Int32(x.resultCount) { f.values[x.result + r].def = Int32(i) }
        }
    }

    private func def(_ v: Int32) -> CgInst? { let d = f.values[v].def; return d < 0 ? nil : f.insts[d] }
    /// The object that an address is in, the value that is its address, and the offset.
    private func place(_ v: Int32, _ imm: Int64) -> (root: Int64, base: Int32, offset: Int64) {
        var x = v, offset = imm, steps = 0
        while steps < 16, let i = def(x) {
            steps += 1
            if i.op == .slotaddr { return (-2 - Int64(i.a), x, offset &+ i.imm) }
            guard i.op == .lea, i.b < 0 else { break }
            offset = offset &+ i.imm; x = i.a
        }
        return (Int64(x), x, offset)
    }
    /// The slot that `v` may point into, or -1.
    private func slot(_ v: Int32) -> Int32 {
        var x = v, steps = 0
        while steps < 64, let i = def(x) {
            steps += 1
            if i.op == .slotaddr { return i.a }
            guard i.op == .lea else { return -1 }
            x = i.a
        }
        return steps < 64 ? -1 : -2
    }
    private func findEscapes() {
        escapes.fill(false, f.slots.count)
        func give(_ v: Int32) { let s = slot(v); if s >= 0 { escapes[s] = true } else if s < -1 { for k in 0..<f.slots.count { escapes[k] = true } } }
        for i in 0..<f.insts.count {
            let x = f.insts[i]
            switch x.op {
            case .slotaddr, .load: break
            case .lea: if x.b >= 0 { give(x.b) }
            case .store: give(x.b)
            default: f.forEachUse(x, give)
            }
        }
    }
    private func isPrivate(_ root: Int64) -> Bool { root <= -2 && !escapes[Int(-2 - root)] }

    /// Whether an access at (root, offset) may touch what the group writes.
    private func touches(_ g: Group, _ v: Int32, _ p: (root: Int64, base: Int32, offset: Int64), _ size: Int) -> Bool {
        if p.root == g.root {
            for i in g.items where p.offset < i.offset + Int64(i.size) && i.offset < p.offset &+ Int64(size) { return true }
            return false
        }
        if g.root <= -2 {
            // A pointer into the slot at a place that isn't known
            let s = slot(v)
            if s == Int32(-2 - g.root) || s < -1 { return true }
            return s < 0 && !isPrivate(g.root)
        }
        return slot(v) < 0
    }

    private func merge(_ blk: CgBlock) {
        gone = [Bool](repeating: false, count: Int(blk.count))
        instead.removeAll(keepingCapacity: true)
        groups.removeAll(keepingCapacity: true)
        for i in blk.first..<(blk.first + blk.count) {
            let x = f.insts[i]
            switch x.op {
            case .load, .store:
                if x.volatile { flush(blk); continue }
                let p = place(x.a, x.imm), size = x.type.size
                var k = 0, mine = -1
                while k < groups.count {
                    if touches(groups[k], x.a, p, size) { write(groups[k], blk); groups.remove(at: k); continue }
                    if groups[k].root == p.root { mine = k }
                    k += 1
                }
                guard x.op == .store, let (v, high) = constant(x.b, x.type), p.offset.magnitude < 1 << 28 else { continue }
                if mine < 0 {
                    if groups.count == 4 { write(groups[0], blk); groups.removeFirst() }
                    groups.append(Group(root: p.root, base: p.base, start: p.root <= -2 ? def(p.base)!.imm : 0)); mine = groups.count - 1
                }
                groups[mine].items.append(Item(offset: p.offset, size: size, value: v, high: high, inst: i))
                if groups[mine].items.count == 64 { write(groups[mine], blk); groups.remove(at: mine) }
            case .trapif:
                // What only we can see may be written later.
                var k = 0
                while k < groups.count { if isPrivate(groups[k].root) { k += 1 } else { write(groups[k], blk); groups.remove(at: k) } }
            default: if CgStoreMerger.hasEffect(x.op) { flush(blk) }
            }
        }
        flush(blk)
    }
    private static func hasEffect(_ op: CgOp) -> Bool {
        switch op {
        case .atomicload, .atomicstore, .atomicrmw, .cmpxchg, .fence, .barrier, .call, .callind, .cobegin, .cobeginind, .coend,
             .machine, .alloca, .stacksave, .stackrestore: return true
        default: return op.isTerminator
        }
    }
    private func flush(_ blk: CgBlock) {
        for g in groups { write(g, blk) }
        groups.removeAll(keepingCapacity: true)
    }
    private func constant(_ v: Int32, _ t: CgType) -> (UInt64, UInt64)? {
        guard let x = def(v) else { return nil }
        if x.op == .vzero { return (0, 0) }
        if x.op != .iconst && x.op != .fconst { return nil }
        return (UInt64(bitPattern: x.imm) & (t.size >= 8 ? ~0 : (1 << UInt64(8 * t.size)) - 1), 0)
    }

    /// Put the stores of a group together where that makes fewer.
    private func write(_ g: Group, _ blk: CgBlock) {
        if g.items.count < 2 { return }
        let list = g.items.sorted { $0.offset < $1.offset }
        var last: Int32 = 0
        for i in list { last = max(last, i.inst) }
        func add(_ t: CgType, _ at: Int64, _ value: Int32) {
            instead.append((last, instead.count, CgInst(op: .store, type: t, a: g.base, b: value, imm: at &- g.start)))
        }
        func number(_ i: CgInst) -> Int32 {
            var x = i
            x.result = Int32(f.values.count); x.resultCount = 1
            f.values.append(CgValue(type: x.type, def: -1))
            instead.append((last, instead.count, x))
            return x.result
        }
        var k = 0
        while k < list.count {
            // As many as are next to each other, 16 bytes or less
            var n = k, bytes = 0, best = k, bestSize = 0, zero = true, value: UInt64 = 0, bestValue: UInt64 = 0
            while n < list.count, list[n].offset == list[k].offset + Int64(bytes), bytes + list[n].size <= 16 {
                let i = list[n]
                if i.value != 0 || i.high != 0 { zero = false }
                if bytes < 8 { value |= i.value << UInt64(8 * bytes) }
                bytes += i.size; n += 1
                let fits: Bool
                switch bytes {
                case 2, 4: fits = true
                case 8: fits = Int32(exactly: Int64(bitPattern: value)) != nil
                case 16: fits = zero && !f.noSSE
                default: fits = false
                }
                if fits { best = n; bestSize = bytes; bestValue = value }
            }
            if best < k + 2 { k += 1; continue }
            for m in k..<best { gone[Int(list[m].inst - blk.first)] = true }
            let t: CgType = bestSize == 2 ? .i16 : bestSize == 4 ? .i32 : bestSize == 8 ? .i64 : .v128
            add(t, list[k].offset, number(t == .v128 ? CgInst(op: .vzero, type: t) : CgInst(op: .iconst, type: t, imm: Int64(bitPattern: bestValue))))
            k = best
        }
    }
}
