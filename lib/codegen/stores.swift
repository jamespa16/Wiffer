// lib/codegen: neighbouring stores become one.
//
// Setting up a value field by field is one `movq $0, x(%rsp)`, 12 bytes, after another, and
// copying one is a load and a store for each field. In each block, stores of constants and
// of loaded values to one object are collected until something could see or change what
// they write; then neighbours become wider stores where the last one was, and the loads
// they need wider loads where the last of those was. Runs after the optimizer, on its copy.

final class CgStoreMerger {
    /// `load`: the instruction whose result is stored, -1 for a constant. `padding`: bytes
    /// after it that anything may be written to.
    private struct Item { var offset: Int64, size: Int, value: UInt64, high: UInt64, inst: Int32, load: Int32 = -1, padding = 0 }
    /// `base` is a value that points `start` bytes into the object.
    private struct Group { var root: Int64, base: Int32, start: Int64, items: [Item] = [] }

    private var f: CgFunction! = nil
    private let out = CgVec<CgInst>()
    private let escapes = CgVec<Bool>()
    private var groups: [Group] = []
    /// What stands in place of an instruction: it goes, or these.
    private let gone = CgVec<Bool>(), uses = CgVec<Int32>(), blockOf = CgVec<Int32>()
    private var instead: [(after: Int32, number: Int, inst: CgInst)] = []

    func run(_ g: CgFunction) {
        f = g
        var some = false
        for i in 0..<f.insts.count where f.insts[i].op == .store { some = true; break }
        if !some { return }
        findEscapes()
        gone.fill(false, f.insts.count); uses.fill(0, f.values.count); blockOf.fill(-1, f.insts.count)
        instead.removeAll(keepingCapacity: true)
        for b in 0..<f.blocks.count {
            let blk = f.blocks[b]
            for i in blk.first..<(blk.first + blk.count) { blockOf[i] = Int32(b); f.forEachUse(f.insts[i]) { uses[$0] += 1 } }
        }
        for b in 0..<f.blocks.count { merge(f.blocks[b]) }
        if instead.isEmpty { return }
        instead.sort { $0.after != $1.after ? $0.after < $1.after : $0.number < $1.number }
        out.removeAll()
        for b in 0..<f.blocks.count {
            let blk = f.blocks[b], first = Int32(out.count)
            var k = 0, hi = instead.count
            while k < hi { let mid = (k + hi) / 2; if instead[mid].after < blk.first { k = mid + 1 } else { hi = mid } }
            for i in blk.first..<(blk.first + blk.count) {
                if !gone[i] { out.append(f.insts[i]) }
                while k < instead.count && instead[k].after == i { out.append(instead[k].inst); k += 1 }
            }
            f.blocks[b].first = first; f.blocks[b].count = Int32(out.count) - first
        }
        f.insts.removeAll()
        f.insts.append(out.base, out.count)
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
            for i in g.items where p.offset < i.offset + Int64(i.size + i.padding) && i.offset < p.offset &+ Int64(size) { return true }
            return false
        }
        // Each is an address in a slot (at a place that isn't known, maybe), or any pointer,
        // which can't lead to a slot whose address went nowhere.
        let a = slot(g.base), b = slot(v)
        if a < -1 || b < -1 { return true }
        if a >= 0 && b >= 0 { return a == b }
        return a < 0 && b < 0 || escapes[max(a, b)]
    }

    private func merge(_ blk: CgBlock) {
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
                guard x.op == .store, p.offset.magnitude < 1 << 28 else { continue }
                let c = constant(x.b, x.type), from = c == nil ? loaded(x.b, x.type) : -1
                if c == nil && from < 0 { continue }
                if mine < 0 {
                    if groups.count == 4 { write(groups[0], blk); groups.removeFirst() }
                    groups.append(Group(root: p.root, base: p.base, start: p.root <= -2 ? def(p.base)!.imm : 0)); mine = groups.count - 1
                }
                groups[mine].items.append(Item(offset: p.offset, size: size, value: c?.0 ?? 0, high: c?.1 ?? 0, inst: i, load: from, padding: Int(x.aux)))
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
        case .fill, .atomicload, .atomicstore, .atomicrmw, .cmpxchg, .fence, .barrier, .call, .callind, .cobegin, .cobeginind, .coend,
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

    /// The load that makes a value.
    private func loaded(_ v: Int32, _ t: CgType) -> Int32 {
        let d = f.values[v].def
        if d < 0 { return -1 }
        let x = f.insts[d]
        return x.op == .load && !x.volatile && x.type == t && blockOf[d] >= 0 ? d : -1
    }
    /// Whether the loads of these items can be one of `bytes`, where the last of them is.
    private func source(_ list: ArraySlice<Item>, _ bytes: Int) -> (after: Int32, base: Int32, offset: Int64)? {
        let k = list.startIndex, x = f.insts[list[k].load], at = place(x.a, x.imm)
        if at.offset.magnitude >= 1 << 28 { return nil }
        var first = list[k].load, last = first
        for i in list {
            let y = f.insts[i.load], p = place(y.a, y.imm)
            if p.root != at.root || p.offset &- at.offset != i.offset - list[k].offset || blockOf[i.load] != blockOf[first] { return nil }
            first = min(first, i.load); last = max(last, i.load)
        }
        if last - first > 200 { return nil }
        // Nothing between them writes there.
        for i in first..<last {
            let y = f.insts[i]
            if y.op == .store {
                if y.volatile { return nil }
                let g = Group(root: at.root, base: at.base, start: 0, items: [Item(offset: at.offset, size: bytes, value: 0, high: 0, inst: -1)])
                if touches(g, y.a, place(y.a, y.imm), y.type.size) { return nil }
            } else if CgStoreMerger.hasEffect(y.op) { return nil }
        }
        return (last, at.base, at.offset &- (at.root <= -2 ? def(at.base)!.imm : 0))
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
            f.values.append(CgValue(type: x.type, def: -1)); uses.append(1)
            instead.append((last, instead.count, x))
            return x.result
        }
        var k = 0
        while k < list.count {
            // As many as are next to each other, 16 bytes or less
            let isCopy = list[k].load >= 0
            var n = k, end: Int64 = list[k].offset, best = k, bestSize = 0, zero = true, value: UInt64 = 0, bestValue: UInt64 = 0
            while n < list.count, (list[n].load >= 0) == isCopy, list[n].offset >= end, list[n].offset - end <= Int64(n == k ? 0 : list[n - 1].padding),
                  list[n].offset + Int64(list[n].size) - list[k].offset <= 16 {
                let i = list[n], at = Int(i.offset - list[k].offset)
                if i.value != 0 || i.high != 0 { zero = false }
                if at < 8 { value |= i.value << UInt64(8 * at) }
                end = i.offset + Int64(i.size); n += 1
                let bytes = at + i.size
                var size = 2
                while size < bytes { size *= 2 }
                if size > bytes {
                    // The rest is padding; of the source only if more of it follows.
                    if size - bytes > i.padding { continue }
                    if isCopy && !(n < list.count && list[n].load >= 0 && list[n].offset >= list[k].offset + Int64(size) && list[n].offset - end <= Int64(i.padding)) { continue }
                }
                let fits: Bool
                switch size {
                case 2, 4: fits = true
                case 8: fits = isCopy || Int32(exactly: Int64(bitPattern: value)) != nil
                default: fits = (isCopy || zero) && !f.noSSE
                }
                if fits { best = n; bestSize = size; bestValue = value }
            }
            if best < k + 2 { k += 1; continue }
            let t: CgType = bestSize == 2 ? .i16 : bestSize == 4 ? .i32 : bestSize == 8 ? .i64 : .v128
            if isCopy {
                var single = 0
                for m in k..<best where uses[f.insts[list[m].load].result] == 1 { single += 1 }
                guard best - k + single > 2, let from = source(list[k..<best], bestSize) else { k += 1; continue }
                var x = CgInst(op: .load, type: t, a: from.base, imm: from.offset)
                x.result = Int32(f.values.count); x.resultCount = 1
                f.values.append(CgValue(type: t, def: -1)); uses.append(1)
                instead.append((from.after, instead.count, x))
                for m in k..<best where uses[f.insts[list[m].load].result] == 1 { gone[list[m].load] = true }
                add(t, list[k].offset, x.result)
            } else {
                add(t, list[k].offset, number(t == .v128 ? CgInst(op: .vzero, type: t) : CgInst(op: .iconst, type: t, imm: Int64(bitPattern: bestValue))))
            }
            for m in k..<best { gone[list[m].inst] = true }
            k = best
        }
    }
}
