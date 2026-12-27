// lib/codegen: what a loop would compute again in every round is computed in front of it.
//
// SIL's optimizer moves what it sees; what is left is what lowering and inlining make: the
// count, the end and the encoding of a String from the bits of its two words, the mask of a
// table, a pointer made of bits. This moves
//
//   - arithmetic that can't trap and has no effect. No loads: another store may be to the
//     same place, and the address may be good only behind the check in front of the load;
//   - only expressions of three instructions or more, with the copy that most of them need of
//     a value that is kept. One is no more work than getting the result from where it was kept,
//     and an x86 instruction often takes it in (an address, a comparison, an extension); with
//     two js runs as many instructions, and the code is bigger;
//   - branches that go the same way every time and only choose between such values: these
//     become `select`s in front of the loop, and where the ways part it goes straight on to
//     where they meet;
//   - nothing from cold blocks.
//
// Outer loops first, so that a value goes as far out as it can at once. A block that isn't
// reached in every round counts as one that is: wrong for a loop that never needs the value,
// which then has computed it once for nothing.
//
// `aux` of a sum says what is true where the sum was, below the comparisons that proved it
// (ranges.swift). In front of the loop it isn't, so it goes. What was decided because of it,
// such as a check that is gone, is still true for whoever uses the value: all of them are where
// they were, and an operation that wraps gives them the same bits. Nothing may use `aux` of
// these values again: this is the last thing before selection, behind the fills.
//
// The work is bounded: `maxBlocks` for a loop, `maxRegion` for branches, and in all as many
// steps as blocks times 32.

final class CgHoister {
    private var f: CgFunction! = nil
    private let cfg = CgCFG(), dom = CgDominators()
    /// By value: the block that computes it.
    private let home = CgVec<Int32>()
    /// By block: the header of the last loop that was looked at and has it.
    private let mark = CgVec<Int32>()
    /// By block: the only one that still leads to it, where the ways between were taken out; or -1.
    private let only = CgVec<Int32>()
    /// By value: how many instructions it is, if it could go in front of the loop; 0 if not. And whether something that stays wants it.
    private let cost = CgVec<Int32>(), wanted = CgVec<Bool>()
    /// By value: another one that is the same.
    private let same = CgVec<Int32>()
    private let body = CgVec<Int32>(), stack = CgVec<Int32>(), region = CgVec<Int32>()
    /// What each block of `region` comes to, for the parameter that is looked at.
    private let result = CgVec<Int32>()
    /// What was moved, as (instruction, the block at whose end it is now), in order; and by instruction, whether.
    private var moved: [(Int32, Int32)] = []
    private var order: [UInt64] = []
    private let isMoved = CgVec<Bool>()
    private let out = CgVec<CgInst>()
    private var header: Int32 = 0, front: Int32 = -1, firstMoved = 0, values = 0, isChanged = false
    /// Instructions that were moved in front of loops, and branches that became `select`s there.
    private(set) var count = 0, choices = 0

    static let maxBlocks = 64, maxValues = 10, maxRegion = 6

    /// Changes `g` in place.
    func run(_ g: CgFunction) {
        f = g
        if !hasLoop() { return }
        cfg.build(f, layout: false)
        dom.build(cfg, f.blocks.count)
        let n = cfg.order.count
        home.fill(-1, f.values.count); cost.fill(0, f.values.count); wanted.fill(false, f.values.count); same.fill(-1, f.values.count)
        mark.fill(-1, f.blocks.count); only.fill(-1, f.blocks.count); isMoved.fill(false, f.insts.count); moved.removeAll(keepingCapacity: true)
        for k in 0..<n {
            let b = cfg.order[k], blk = f.blocks[b]
            for i in 0..<blk.paramCount { home[blk.paramStart + i] = b }
            for i in blk.first..<(blk.first + blk.count) { for r in 0..<Int32(f.insts[i].resultCount) { home[f.insts[i].result + r] = b } }
        }
        var budget = 32 * n + 256
        isChanged = false
        for k in 1..<max(1, n) where budget > 0 {
            let h = cfg.order[k]
            if f.blocks[h].cold || !collect(h, &budget) { continue }
            header = h; front = -1; values = 0
            measure()
            choose()
        }
        if isChanged { rebuild() }
    }

    private func hasLoop() -> Bool {
        var some = false
        for b in 0..<Int32(f.blocks.count) { f.forEachSuccessor(f.terminator(b)) { if $0 <= b { some = true } } }
        return some
    }

    // MARK: The loop

    private func forEachPred(_ b: Int32, _ body: (Int32) -> Void) {
        if only[b] >= 0 { body(only[b]); return }
        for p in cfg.predStart[b]..<cfg.predStart[b + 1] { let q = cfg.preds[p]; if cfg.position[q] >= 0 { body(q) } }
    }
    /// The blocks of the loop with header `h`, in order, into `body`.
    private func collect(_ h: Int32, _ budget: inout Int) -> Bool {
        stack.removeAll()
        var entries = 0
        for p in cfg.predStart[h]..<cfg.predStart[h + 1] {
            let q = cfg.preds[p]
            if cfg.position[q] < 0 { continue }
            if dom.dominates(h, q) { if mark[q] != h { mark[q] = h; stack.append(q) }; continue }
            // A way in that isn't one (a loop with two headers), or that can't take a block in between
            if cfg.position[q] > cfg.position[h] { return false }
            let op = f.terminator(q).op
            if op != .jump && op != .br { return false }
            entries += 1
        }
        if stack.count == 0 || entries == 0 { return false }
        mark[h] = h
        var blocks = 1
        while stack.count > 0 {
            let b = stack[stack.count - 1]
            stack.removeLast()
            if b == h { continue }
            blocks += 1
            if blocks > CgHoister.maxBlocks { return false }
            forEachPred(b) { q in
                budget -= 1
                if self.mark[q] != h { self.mark[q] = h; self.stack.append(q) }
            }
        }
        body.removeAll()
        var k = Int(cfg.position[h]), left = blocks
        while left > 0 && k < cfg.order.count { let b = cfg.order[k]; k += 1; budget -= 1; if mark[b] == h { body.append(b); left -= 1 } }
        return left == 0
    }

    // MARK: What can go

    /// Instructions for x, without its operands; 0 if it can't go, or not alone.
    private func weight(_ x: CgInst) -> Int32 {
        switch x.op {
        case .and:
            // A mask that is no immediate is two shifts, or a constant in a register.
            if !x.type.isInt { return 0 }
            if x.type == .i64, let c = constant(final(x.b)), c > 0x7fff_ffff && c < 0xffff_ffff_8000_0000 { return c == 0xffff_ffff ? 1 : 2 + copy(x) }
            return 1 + copy(x)
        case .or, .xor, .shl, .lshr, .ashr, .neg, .not: return x.type.isInt ? 1 + copy(x) : 0
        case .add, .sub, .mul, .zext, .sext, .trunc, .select, .icmp: return x.type.isInt ? 1 : 0
        case .lea: return 1
        default: return 0
        }
    }
    /// These change their operand, so one that is kept must be copied first.
    private func copy(_ x: CgInst) -> Int32 { isInside(final(x.a)) ? 0 : 1 }
    /// Constants cost nothing where they are, but go along with what needs them.
    private func isConstant(_ v: Int32) -> Bool {
        let d = f.values[v].def
        if d < 0 { return false }
        switch f.insts[d].op {
        case .iconst, .fconst, .vzero, .symaddr, .symabs, .slotaddr: return true
        default: return false
        }
    }
    private func constant(_ v: Int32) -> UInt64? {
        if v < 0 { return nil }
        let d = f.values[v].def
        return d >= 0 && f.insts[d].op == .iconst ? UInt64(bitPattern: f.insts[d].imm) : nil
    }
    private func final(_ v: Int32) -> Int32 { v >= 0 && same[v] >= 0 ? same[v] : v }
    private func isInside(_ v: Int32) -> Bool { let h = home[v]; return h >= 0 && mark[h] == header }
    /// The same in every round.
    private func isFixed(_ v: Int32) -> Bool { !isInside(v) || cost[v] > 0 || isConstant(v) }

    /// What is fixed in the loop, and how much it is. Branches that are go at once.
    private func measure() {
        for k in 0..<body.count {
            let b = body[k], blk = f.blocks[b]
            if mark[b] != header { continue }
            if k > 0 && blk.paramCount > 0 && !blk.cold { straighten(b) }
            for i in blk.first..<(blk.first + blk.count) where !isMoved[i] && f.insts[i].resultCount == 1 {
                let w = weight(f.insts[i])
                var n = w, all = w > 0
                if all { f.forEachUse(f.insts[i]) { v in let u = self.final(v); if !self.isFixed(u) { all = false } else if self.isInside(u) { n += self.cost[u] } } }
                cost[f.insts[i].result] = all ? min(n, 100) : 0
            }
        }
    }

    /// What stays wants values: those that are worth it go in front of the loop, the longest
    /// expressions first.
    private func choose() {
        for least in [5, 3] as [Int32] {
            for k in stride(from: body.count - 1, through: 0, by: -1) where mark[body[k]] == header && !f.blocks[body[k]].cold {
                let blk = f.blocks[body[k]]
                for i in stride(from: blk.first + blk.count - 1, through: blk.first, by: -1) where !isMoved[i] {
                    let x = f.insts[i], isFixed = x.resultCount == 1 && cost[x.result] > 0
                    if isFixed && !wanted[x.result] { continue }
                    // (A condition is no more work than looking at one that was kept.)
                    if isFixed && cost[x.result] >= least && x.op != .icmp && f.values[x.result].type != .i1 && values < CgHoister.maxValues {
                        values += 1
                        pull(x.result)
                        continue
                    }
                    // A test of some bits takes a mask in.
                    if x.op == .icmp, constant(final(x.b)) == 0, isMask(final(x.a)) { let y = f.insts[f.values[final(x.a)].def]; wanted[final(y.a)] = true; continue }
                    f.forEachUse(x) { self.wanted[self.final($0)] = true }
                }
            }
        }
        if front >= 0 { share() }
        for k in 0..<body.count {
            let blk = f.blocks[body[k]]
            for i in blk.first..<(blk.first + blk.count) { for r in 0..<Int32(f.insts[i].resultCount) { cost[f.insts[i].result + r] = 0; wanted[f.insts[i].result + r] = false } }
            for i in 0..<blk.paramCount { wanted[blk.paramStart + i] = false }
        }
    }
    private func isMask(_ v: Int32) -> Bool {
        let d = f.values[v].def
        return d >= 0 && f.insts[d].op == .and && isInside(v) && isConstant(final(f.insts[d].b))
    }
    /// What stayed, but is the same as something that went.
    private func share() {
        for k in 0..<body.count where mark[body[k]] == header {
            let blk = f.blocks[body[k]]
            for i in blk.first..<(blk.first + blk.count) where !isMoved[i] && f.insts[i].resultCount == 1 && cost[f.insts[i].result] > 0 {
                var x = f.insts[i]
                x.a = final(x.a); x.b = final(x.b); x.c = final(x.c)
                if let v = twin(x) { same[x.result] = v; isMoved[i] = true }
            }
        }
    }

    // MARK: Branches

    /// If the ways that meet in `m` part at a branch that is the same every time, and only
    /// bring different values for its parameters, which are the same every time, too: the
    /// parameters become `select`s in front of the loop.
    private func straighten(_ m: Int32) {
        if values + Int(f.blocks[m].paramCount) > CgHoister.maxValues { return }
        // The blocks between, last ones first, and then `d`
        let d = dom.idom[m]
        if mark[d] != header || only[m] >= 0 { return }
        // (A block that nothing leads to still passes something.)
        for p in cfg.predStart[m]..<cfg.predStart[m + 1] where cfg.position[cfg.preds[p]] < 0 { return }
        region.removeAll()
        var k = -1
        func look(_ b: Int32) -> Bool {
            for j in 0..<region.count where region[j] == b { return true }
            if mark[b] != header || b != d && (region.count > CgHoister.maxRegion || !dom.dominates(d, b) || f.blocks[b].paramCount > 0) || f.blocks[b].cold { return false }
            region.append(b)
            return true
        }
        while k < region.count {
            let b = k < 0 ? m : region[k]
            k += 1
            if b == d { continue }
            var isGood = true
            forEachPred(b) { if !look($0) { isGood = false } }
            if !isGood { return }
        }
        // In reverse order, so that where a block goes on to is known before it
        var some = true
        while some {
            some = false
            for j in 1..<max(1, region.count) where cfg.position[region[j - 1]] < cfg.position[region[j]] { let x = region[j]; region[j] = region[j - 1]; region[j - 1] = x; some = true }
        }
        if region.count == 0 || region[region.count - 1] != d || f.terminator(d).op != .br { return }
        // Nothing happens there, and all goes on to `m`.
        var branches = 0
        for j in 0..<region.count {
            let b = region[j], blk = f.blocks[b], x = f.terminator(b)
            if b != d { for i in blk.first..<(blk.first + blk.count - 1) where !isMoved[i] && !isPlain(f.insts[i]) { return } }
            if x.op == .br { branches += 1; if !isFixed(final(x.a)) { return } } else if x.op != .jump { return }
            var stays = true
            f.forEachSuccessor(x) { s in
                if s == m { return }
                var isLater = false
                for i in 0..<j where region[i] == s { isLater = true }
                if !isLater { stays = false }
            }
            if !stays { return }
        }
        // All that comes in is fixed.
        for j in 0..<region.count {
            let x = f.terminator(region[j])
            var all = true
            func edge(_ e: Int32) { if f.pool[e] == m { for i in 0..<f.pool[e + 1] where !isFixed(final(f.pool[e + 2 + i])) { all = false } } }
            edge(x.poolStart)
            if x.op == .br { edge(x.poolStart + 2 + f.pool[x.poolStart + 1]) }
            if !all { return }
        }
        let blk = f.blocks[m]
        for i in 0..<blk.paramCount { if !f.values[blk.paramStart + i].type.isInt { return } }
        for i in 0..<blk.paramCount {
            result.removeAll()
            for j in 0..<region.count {
                let x = f.terminator(region[j])
                func way(_ e: Int32) -> Int32 {
                    if f.pool[e] == m { return final(f.pool[e + 2 + i]) }
                    for r in 0..<j where region[r] == f.pool[e] { return result[r] }
                    return -1
                }
                if x.op == .jump { result.append(way(x.poolStart)); continue }
                let yes = way(x.poolStart), no = way(x.poolStart + 2 + f.pool[x.poolStart + 1])
                if yes == no { result.append(yes); continue }
                pull(final(x.a)); pull(yes); pull(no)
                let t = f.values[blk.paramStart + i].type
                result.append(add(CgInst(op: .select, type: t, a: final(x.a), b: final(yes), c: final(no)), t))
            }
            let v = result[region.count - 1]
            pull(v)
            same[blk.paramStart + i] = final(v)
        }
        // From where the ways part straight on
        let last = f.blocks[d].first + f.blocks[d].count - 1
        var x = CgInst(op: .jump, type: .void)
        x.poolStart = Int32(f.pool.count); x.poolCount = 2
        f.pool.append(m); f.pool.append(0)
        f.insts[last] = x
        f.blocks[m].paramCount = 0
        only[m] = d
        for j in 0..<(region.count - 1) {
            let b = region[j]
            f.insts[f.blocks[b].first + f.blocks[b].count - 1] = CgInst(op: .trap, type: .void)
            mark[b] = -1
        }
        values += Int(blk.paramCount); choices += branches; isChanged = true
    }
    private func isPlain(_ x: CgInst) -> Bool { x.resultCount == 1 && (cost[x.result] > 0 || isConstant(x.result)) }

    // MARK: In front of it

    /// Moves what computes `v`, and all that needs.
    private func pull(_ v: Int32) {
        stack.removeAll(); stack.append(v)
        while stack.count > 0 {
            let u = final(stack[stack.count - 1]), d = f.values[u].def
            if !isInside(u) || d < 0 { stack.removeLast(); continue }
            var isReady = true
            f.forEachUse(f.insts[d]) { let w = self.final($0); if self.isInside(w) { isReady = false; self.stack.append(w) } }
            if isReady { move(d); stack.removeLast() }
        }
    }
    private func move(_ i: Int32) {
        if front < 0 { front = entry(header); firstMoved = moved.count; isChanged = true }
        f.mapUses(i) { self.final($0) }
        if f.insts[i].op == .add || f.insts[i].op == .sub || f.insts[i].op == .mul { f.insts[i].aux = 0 }
        isMoved[i] = true
        let x = f.insts[i]
        if let v = twin(x) { same[x.result] = v; return }
        home[x.result] = front
        moved.append((i, front))
        if !isConstant(x.result) { count += 1 }
    }
    /// The same as another one that went with it?
    private func twin(_ x: CgInst) -> Int32? {
        let isSum = x.op == .add || x.op == .sub || x.op == .mul
        for j in firstMoved..<moved.count where moved[j].1 == front {
            let y = f.insts[moved[j].0]
            if x.op == y.op && x.type == y.type && (isSum || x.aux == y.aux) && x.a == y.a && x.b == y.b && x.c == y.c && x.sym == y.sym && x.imm == y.imm { return y.result }
        }
        return nil
    }
    /// A new instruction in front of the loop.
    private func add(_ x0: CgInst, _ t: CgType) -> Int32 {
        var x = x0
        let v = Int32(f.values.count)
        x.result = v; x.resultCount = 1
        f.values.append(CgValue(type: t, def: Int32(f.insts.count)))
        f.insts.append(x); isMoved.append(false)
        home.append(-1); cost.append(0); wanted.append(false); same.append(-1)
        move(Int32(f.insts.count - 1))
        return final(v)
    }

    /// The block in front of the loop that every way in goes through; made if there is none.
    private func entry(_ h: Int32) -> Int32 {
        var from: Int32 = -1, n = 0
        for p in cfg.predStart[h]..<cfg.predStart[h + 1] where cfg.position[cfg.preds[p]] >= 0 && !dom.dominates(h, cfg.preds[p]) { from = cfg.preds[p]; n += 1 }
        if n == 1 && f.terminator(from).op == .jump && f.pool[f.terminator(from).poolStart] == h { return from }
        let new = Int32(f.blocks.count), blk = f.blocks[h]
        for p in cfg.predStart[h]..<cfg.predStart[h + 1] where cfg.position[cfg.preds[p]] >= 0 && !dom.dominates(h, cfg.preds[p]) {
            let x = f.terminator(cfg.preds[p])
            if f.pool[x.poolStart] == h { f.pool[x.poolStart] = new }
            if x.op == .br { let e = x.poolStart + 2 + f.pool[x.poolStart + 1]; if f.pool[e] == h { f.pool[e] = new } }
        }
        var b = CgBlock()
        b.paramStart = Int32(f.values.count); b.paramCount = blk.paramCount
        b.first = Int32(f.insts.count); b.count = 1
        var x = CgInst(op: .jump, type: .void)
        x.poolStart = Int32(f.pool.count); x.poolCount = 2 + blk.paramCount
        f.pool.append(h); f.pool.append(blk.paramCount)
        for k in 0..<blk.paramCount {
            f.pool.append(b.paramStart + k)
            f.values.append(CgValue(type: f.values[blk.paramStart + k].type, def: -1 - new))
            home.append(new); cost.append(0); wanted.append(false); same.append(-1)
        }
        f.insts.append(x); isMoved.append(false)
        f.blocks.append(b); mark.append(-1); only.append(-1)
        return new
    }

    private func rebuild() {
        // By block; those of one block stay in order.
        order.removeAll(keepingCapacity: true)
        for k in 0..<moved.count { order.append(UInt64(UInt32(bitPattern: moved[k].1)) << 32 | UInt64(k)) }
        order.sort()
        out.removeAll()
        var next = 0
        func nextMoved() -> (Int32, Int32)? { next < order.count ? moved[Int(order[next] & 0xffff_ffff)] : nil }
        func put(_ i: Int32) {
            let x = f.insts[i]
            for r in 0..<Int32(x.resultCount) { f.values[x.result + r].def = Int32(out.count) }
            out.append(x)
        }
        for i in 0..<Int32(f.insts.count) where !isMoved[i] { f.mapUses(i) { self.final($0) } }
        for b in 0..<Int32(f.blocks.count) {
            let blk = f.blocks[b], first = Int32(out.count), last = blk.first + blk.count - 1
            for i in blk.first..<last where !isMoved[i] { put(i) }
            while let (i, to) = nextMoved(), to == b { put(i); next += 1 }
            put(last)
            f.blocks[b].first = first; f.blocks[b].count = Int32(out.count) - first
        }
        f.insts.removeAll()
        f.insts.append(out.base, out.count)
    }
}
