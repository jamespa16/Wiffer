// lib/codegen: loops that only fill memory.
//
// Array(repeating:count:), initialize(repeating:count:) and the like come as a loop with a
// store. If it is nothing but that, the whole loop becomes one `fill` in the block that was
// its header, or a few plain stores for a short constant count. This is the last thing before
// selection, after inlining, so that no other pass has to know the operation.
//
// A `fill` is `rep stosq` and, for what is left, `rep stosb`, `w` or `l`. That needs no memset
// to be linked, and none can become a call of itself. By the byte it would gain nothing: ns
// a byte under QEMU TCG, for pieces of so many bytes (nothing here was timed on a real CPU):
//
//                           8     64    512   4096
//     a loop of bytes     1.62   1.44   1.37   1.37
//     rep stosb           1.44   1.18   1.21   1.16
//     rep stosq, stosb    0.70   0.23   0.18   0.18
//     call memset         1.33   0.29   0.14   0.13
//
// Copies stay loops. `rep movsb` is no faster than one (1.8 to 2.1 against 1.9 to 2.2), and
// `rep movsq` (0.26 to 0.62) is right for bytes only if source and destination are known not
// to overlap.
//
// The loop must be a ring of a few blocks with one way in and one way out, that
//   - does nothing but arithmetic and stores: no load, call, atomic or machine operation, no
//     check that may trap, and no volatile store (which is what Machine.mmio* are);
//   - stores something that is the same every time, to addresses that go up by as many
//     bytes as it writes: constants of any shape that repeat after 1, 2, 4 or 8 bytes, or
//     one value of 1, 2, 4 or 8 bytes;
//   - counts by 1, up or down, to a limit that stays the same (i64).
// How often it goes round is then known on entry, modulo 2^64. Where the number may be 0
// because it is 2^64, or the bytes don't fit, the loop would have written to every address
// there is, and died of it: `trapif` stands for that, unless it can be seen not to happen.
//
// What the loop's values are after it is computed from the number of rounds. New sums don't
// take over what was proved of the old ones (`aux`): they are in another place.
//
// The work is bounded: a loop has at most `maxBlocks` blocks, an expression `fuel` steps.

extension CgFunction {
    /// Replace each value that instruction `i` uses (as forEachUse finds them).
    func mapUses(_ i: Int32, _ body: (Int32) -> Int32) {
        var x = insts[i]
        func pooled(_ at: Int32, _ n: Int32) { for k in 0..<n { pool[at + k] = body(pool[at + k]) } }
        switch x.op {
        case .slotaddr: return
        case .call, .cobegin, .callind, .cobeginind, .tailcall, .tailcallind, .ret, .yield:
            if x.op != .yield && x.a >= 0 { x.a = body(x.a) }
            pooled(x.poolStart, x.poolCount)
        case .coend: x.a = body(x.a); x.b = body(x.b)
        case .jump: pooled(x.poolStart + 2, pool[x.poolStart + 1])
        case .br:
            x.a = body(x.a)
            let n = pool[x.poolStart + 1], e = x.poolStart + 2 + n
            pooled(x.poolStart + 2, n)
            pooled(e + 2, pool[e + 1])
        case .switch_: x.a = body(x.a)
        case .machine where x.poolCount > 0: pooled(x.poolStart, x.poolCount)
        default:
            if x.a >= 0 { x.a = body(x.a) }
            if x.b >= 0 { x.b = body(x.b) }
            if x.c >= 0 { x.c = body(x.c) }
            if x.d >= 0 { x.d = body(x.d) }
        }
        insts[i] = x
    }
}

final class CgFillLoops {
    private struct Store { var address: Int32, offset: Int64, value: Int32, type: CgType, padding: Int }
    /// limit - first + more rounds; if `order` isn't nil, only if `first + more` comes before
    /// the limit in that order, and none if not.
    private struct Rounds { var limit: Int32, first: Int32, isDown: Bool, order: CgCC?, more: Int64 }
    /// What is stored: a value of `unit`, or a constant that repeats after so many bytes.
    private struct Pattern { var unit: CgType, value: Int32, bits: UInt64 }

    private var f: CgFunction! = nil
    private let cfg = CgCFG()
    private let home = CgVec<Int32>()                   // by value: the block that computes it
    private let useHead = CgVec<Int32>(), useNext = CgVec<Int32>(), useBlock = CgVec<Int32>()
    private let after = CgVec<Int32>()                  // by value: what it is after its loop
    private var loop: [Int32] = [], stores: [Store] = []
    private var exitAt = 0, exitEdge: Int32 = 0, goesOnIfTrue = false, isBefore = false
    private var entries: [Int32] = []                   // the edges into the loop; -1: one that isn't known
    private var copies: [(Int32, Int32)] = []
    private var fuel = 0
    /// Loops that became fills.
    private(set) var count = 0

    static let maxBlocks = 6, maxStores = 16, maxPlain: Int64 = 10

    /// Changes `g` in place.
    func run(_ g: CgFunction) {
        f = g
        if !mayLoop() { return }
        cfg.build(f, layout: false)
        let n = cfg.order.count
        home.fill(-1, f.values.count)
        for k in 0..<n {
            let b = cfg.order[k], blk = f.blocks[b]
            for i in 0..<blk.paramCount { home[blk.paramStart + i] = b }
            for i in blk.first..<(blk.first + blk.count) {
                let x = f.insts[i]
                for r in 0..<Int32(x.resultCount) { home[x.result + r] = b }
            }
        }
        useHead.removeAll(); after.removeAll()
        for k in 1..<max(1, n) where collect(cfg.order[k]) { convert(cfg.order[k]) }
        if after.count == 0 { return }
        for k in 0..<n {
            let b = cfg.order[k], blk = f.blocks[b]
            for i in blk.first..<(blk.first + blk.count) {
                f.mapUses(i) { v in
                    var x = v
                    // (A block that was a header still has the parameters it came with.)
                    while Int(x) < after.count && after[x] >= 0 && home[x] != b { x = after[x] }
                    return x
                }
            }
        }
    }
    /// A store, and an edge that doesn't go down the list of blocks: there is one in every loop.
    private func mayLoop() -> Bool {
        var isStored = false, isBack = false
        for b in 0..<Int32(f.blocks.count) {
            let blk = f.blocks[b]
            f.forEachSuccessor(f.terminator(b)) { if $0 <= b { isBack = true } }
            if !isStored { for i in blk.first..<(blk.first + blk.count) where f.insts[i].op == .store { isStored = true; break } }
        }
        return isStored && isBack
    }

    // MARK: The loop

    /// The ring of blocks from `h` back to it, with its stores and its way out.
    private func collect(_ h: Int32) -> Bool {
        var last: Int32 = -1
        entries.removeAll(keepingCapacity: true)
        for p in cfg.predStart[h]..<cfg.predStart[h + 1] {
            let q = cfg.preds[p]
            if cfg.position[q] < 0 { continue }
            if cfg.position[q] < cfg.position[h] { enter(q, h); continue }
            if last >= 0 { return false }
            last = q
        }
        if last < 0 { return false }
        loop.removeAll(keepingCapacity: true)
        var b = last
        while true {
            loop.append(b)
            if b == h { break }
            // One way in, so that the ring is all there is.
            if loop.count == CgFillLoops.maxBlocks || cfg.predStart[b + 1] - cfg.predStart[b] != 1 { return false }
            b = cfg.preds[cfg.predStart[b]]
        }
        loop.reverse()

        var way = -1
        for k in 0..<loop.count {
            let x = f.terminator(loop[k])
            if x.op == .jump { continue }
            guard x.op == .br, way < 0 else { return false }
            let next = loop[k + 1 < loop.count ? k + 1 : 0], t = x.poolStart, e = t + 2 + f.pool[t + 1]
            if f.pool[t] == next && !loop.contains(f.pool[e]) { goesOnIfTrue = true; exitEdge = e } else
            if f.pool[e] == next && !loop.contains(f.pool[t]) { goesOnIfTrue = false; exitEdge = t } else { return false }
            way = k
        }
        if way < 0 { return false }
        exitAt = way

        stores.removeAll(keepingCapacity: true)
        for k in 0..<loop.count {
            let blk = f.blocks[loop[k]]
            for i in blk.first..<(blk.first + blk.count - 1) {
                let x = f.insts[i]
                if x.op != .store { if CgFillLoops.isPlain(x.op) { continue }; return false }
                // All of them as often as each other: before the way out, or after it.
                if x.volatile || stores.count == CgFillLoops.maxStores || stores.count > 0 && isBefore != (k <= exitAt) { return false }
                isBefore = k <= exitAt
                stores.append(Store(address: x.a, offset: x.imm, value: x.b, type: x.type, padding: Int(x.aux)))
            }
        }
        return stores.count > 0
    }
    /// All edges from `q` to `h` are ways in.
    private func enter(_ q: Int32, _ h: Int32) {
        let x = f.terminator(q)
        if x.op != .jump && x.op != .br { entries.append(-1); return }
        if f.pool[x.poolStart] == h { entries.append(x.poolStart) }
        if x.op == .br, f.pool[x.poolStart + 2 + f.pool[x.poolStart + 1]] == h { entries.append(x.poolStart + 2 + f.pool[x.poolStart + 1]) }
    }
    /// Arithmetic without effects or traps.
    private static func isPlain(_ op: CgOp) -> Bool {
        switch op {
        case .iconst, .fconst, .vzero, .symaddr, .symabs, .slotaddr, .add, .sub, .mul, .and, .or, .xor, .shl, .lshr, .ashr,
             .neg, .not, .zext, .sext, .trunc, .bitcast, .icmp, .select, .lea: return true
        default: return false
        }
    }
    /// The only edge from `q` to `b`, in the pool, or -1.
    private func edge(_ q: Int32, _ b: Int32) -> Int32 {
        let x = f.terminator(q)
        if x.op != .jump && x.op != .br { return -1 }
        let t = x.poolStart, isFirst = f.pool[t] == b
        if x.op == .jump { return isFirst ? t : -1 }
        let e = t + 2 + f.pool[t + 1], isSecond = f.pool[e] == b
        return isFirst == isSecond ? -1 : isFirst ? t : e
    }

    // MARK: Values in the loop

    private func isInside(_ v: Int32) -> Bool { let h = home[v]; return h >= 0 && loop.contains(h) }
    private func def(_ v: Int32) -> CgInst? { let d = f.values[v].def; return d < 0 ? nil : f.insts[d] }
    /// What was passed for the parameter of a block other than the header.
    private func resolve(_ v0: Int32) -> Int32 {
        var v = v0, steps = 0
        while f.values[v].def < 0, let k = loop.firstIndex(of: -1 - f.values[v].def), k > 0, steps < loop.count {
            let e = edge(loop[k - 1], loop[k])
            v = f.pool[e + 2 + v - f.blocks[loop[k]].paramStart]
            steps += 1
        }
        return v
    }
    /// v is what is returned, and a constant.
    private func split(_ v0: Int32) -> (Int32, Int64) {
        var v = resolve(v0), sum: Int64 = 0
        for _ in 0..<8 {
            guard isInside(v), let x = def(v), x.type == .i64 else { break }
            if x.op == .add, let c = f.constant(x.b) { sum = sum &+ c } else
            if x.op == .sub, let c = f.constant(x.b) { sum = sum &- c } else
            if x.op == .lea && x.b < 0 { sum = sum &+ x.imm } else { break }
            v = resolve(x.a)
        }
        return (v, sum)
    }
    /// How much more a value is every time, modulo 2^64; nil if that isn't always the same.
    private func stride(_ v0: Int32, _ depth: Int = 0) -> Int64? {
        fuel -= 1
        if fuel < 0 || depth > 8 { return nil }
        let v = resolve(v0)
        if !isInside(v) { return 0 }
        guard let x = def(v) else {
            guard let last = loop.last else { return nil }
            let e = edge(last, loop[0])
            if e < 0 { return nil }
            let (from, more) = split(f.pool[e + 2 + v - f.blocks[loop[0]].paramStart])
            return from == v ? more : nil
        }
        func operand(_ o: Int32) -> Int64? { stride(o, depth + 1) }
        if x.op == .slotaddr { return 0 }
        if x.type == .i64 {
            switch x.op {
            case .add: if let a = operand(x.a), let b = operand(x.b) { return a &+ b }; return nil
            case .sub: if let a = operand(x.a), let b = operand(x.b) { return a &- b }; return nil
            case .lea:
                guard let a = operand(x.a), let b = x.b < 0 ? 0 : operand(x.b) else { return nil }
                return a &+ b &* Int64(x.aux)
            case .shl: if let c = f.constant(x.b), let a = operand(x.a) { return a &<< c }; return operand(x.a) == 0 && operand(x.b) == 0 ? 0 : nil
            case .mul: if let c = f.constant(x.b), let a = operand(x.a) { return a &* c }; return operand(x.a) == 0 && operand(x.b) == 0 ? 0 : nil
            default: break
            }
        }
        var isSame = CgFillLoops.isPlain(x.op)
        f.forEachUse(x) { if isSame && operand($0) != 0 { isSame = false } }
        return isSame ? 0 : nil
    }

    // MARK: The new block

    private func put(_ x: CgInst, _ t: CgType) -> Int32 {
        var i = x
        i.result = t == .void ? -1 : Int32(f.values.count); i.resultCount = t == .void ? 0 : 1
        if t != .void { f.values.append(CgValue(type: t, def: Int32(f.insts.count))); home.append(loop[0]) }
        f.insts.append(i)
        return i.result
    }
    private func number(_ c: Int64) -> Int32 { put(CgInst(op: .iconst, type: .i64, imm: c), .i64) }
    private func compare(_ cc: CgCC, _ a: Int32, _ b: Int32) -> Int32 { put(CgInst(op: .icmp, type: .i64, aux: cc.rawValue, a: a, b: b), .i1) }
    private func plus(_ v: Int32, _ c: Int64) -> Int32 {
        if c == 0 { return v }
        if let k = f.constant(v) { return number(k &+ c) }
        return put(Int32(exactly: c) != nil ? CgInst(op: .lea, type: .i64, aux: 1, a: v, imm: c) : CgInst(op: .add, type: .i64, a: v, b: number(c)), .i64)
    }
    private func minus(_ a: Int32, _ b: Int32) -> Int32 {
        if let k = f.constant(b) { return plus(a, 0 &- k) }
        return put(CgInst(op: .sub, type: .i64, a: a, b: b), .i64)
    }
    /// What the header's parameter v is at first, if it is the same on every way in; else v.
    private func passed(_ v: Int32) -> Int32 {
        let k = 2 + v - f.blocks[loop[0]].paramStart
        guard let e = entries.first, !entries.contains(-1), entries.count <= 8 else { return v }
        let x = f.pool[e + k], c = f.constant(x)
        for o in entries where f.pool[o + k] != x && (c == nil || f.constant(f.pool[o + k]) != c) { return v }
        // (Each may have a constant of its own, in another block.)
        return entries.count == 1 || c == nil ? x : put(CgInst(op: .iconst, type: f.values[v].type, imm: c!), f.values[v].type)
    }
    /// v the first time round, computed in the new block.
    private func first(_ v0: Int32) -> Int32 {
        let v = resolve(v0)
        if !isInside(v) { return v }
        guard var x = def(v) else { return passed(v) }
        for (from, to) in copies where from == v { return to }
        if x.op != .slotaddr {
            if x.a >= 0 { x.a = first(x.a) }
            if x.b >= 0 { x.b = first(x.b) }
            if x.c >= 0 { x.c = first(x.c) }
        }
        // What was proved was true in the loop.
        if x.op == .add || x.op == .sub || x.op == .mul { x.aux = 0 }
        let to = put(x, f.values[v].type)
        copies.append((v, to))
        return to
    }

    /// The bytes that all the stores of a round write.
    private func pattern(_ step: Int64) -> Pattern? {
        let one = stores[0], t = one.type
        if stores.count == 1 && Int64(t.size) == step && t != .v128 && f.constant(one.value) == nil && def(one.value)?.op != .fconst {
            return Pattern(unit: t, value: one.value, bits: 0)
        }
        // Constants: what is in each byte, -1 nothing, -2 anything (padding)
        if step > 64 { return nil }
        var bytes = [Int](repeating: -1, count: Int(step)), low = Int64.max
        let (base, _) = split(one.address)
        for s in stores {
            let (from, more) = split(s.address)
            if from != base { return nil }
            low = min(low, more &+ s.offset)
        }
        for s in stores {
            guard let x = def(resolve(s.value)), x.op == .iconst || x.op == .fconst || x.op == .vzero else { return nil }
            let at = split(s.address).1 &+ s.offset &- low
            if at < 0 || at + Int64(s.type.size) > step { return nil }
            for k in 0..<s.type.size {
                if bytes[Int(at) + k] >= 0 { return nil }
                bytes[Int(at) + k] = k < 8 && x.op != .vzero ? Int(UInt64(bitPattern: x.imm) >> UInt64(8 * k) & 0xff) : 0
            }
            for k in Int(at) + s.type.size ..< min(Int(at) + s.type.size + s.padding, Int(step)) where bytes[k] == -1 { bytes[k] = -2 }
        }
        if bytes.contains(-1) { return nil }
        var size = 1
        while size <= 8 && Int(step) % size == 0 {
            var unit = [Int](repeating: -2, count: size), fits = true
            for k in 0..<bytes.count where bytes[k] >= 0 {
                if unit[k % size] >= 0 && unit[k % size] != bytes[k] { fits = false; break }
                unit[k % size] = bytes[k]
            }
            if fits {
                var bits: UInt64 = 0
                for k in 0..<size where unit[k] > 0 { bits |= UInt64(unit[k]) << UInt64(8 * k) }
                return Pattern(unit: size == 1 ? .i8 : size == 2 ? .i16 : size == 4 ? .i32 : .i64, value: -1, bits: bits)
            }
            size *= 2
        }
        return nil
    }
    /// How often the stores are done.
    private func rounds() -> Rounds? {
        let x = f.terminator(loop[exitAt])
        guard let c = def(resolve(x.a)), c.op == .icmp, c.type == .i64 else { return nil }
        var cc = CgCC(rawValue: c.aux)!, a = c.a, b = c.b
        if !goesOnIfTrue { cc = cc.inverted }
        guard var up = stride(a), let other = stride(b) else { return nil }
        if up == 0 { swap(&a, &b); up = other; cc = cc.swapped } else if other != 0 { return nil }
        if up != 1 && up != -1 { return nil }
        let (from, more) = split(a)
        // (With one more round if the test comes after the stores.)
        switch cc {
        case .ne: return Rounds(limit: b, first: from, isDown: up < 0, order: nil, more: more)
        case .slt, .ult: return up > 0 ? Rounds(limit: b, first: from, isDown: false, order: cc, more: more) : nil
        case .sgt, .ugt: return up < 0 ? Rounds(limit: b, first: from, isDown: true, order: cc, more: more) : nil
        default: return nil
        }
    }

    private func convert(_ h: Int32) {
        fuel = 200
        guard let step = stride(stores[0].address), step > 0 else { return }
        for s in stores { if stride(s.address) != step || stride(s.value) != 0 { return } }
        guard let what = pattern(step), let times = rounds() else { return }
        // What is still wanted after the loop
        var wanted: [Int32] = []
        findUses()
        for k in 0..<loop.count {
            let blk = f.blocks[loop[k]]
            func look(_ v: Int32) -> Bool {
                var u = useHead[v]
                while u >= 0 { if !loop.contains(useBlock[u]) { wanted.append(v); return k <= exitAt && isKnownAfter(v) }; u = useNext[u] }
                return true
            }
            for i in 0..<blk.paramCount where !look(blk.paramStart + i) { return }
            for i in blk.first..<(blk.first + blk.count) where f.insts[i].resultCount == 1 && !look(f.insts[i].result) { return }
        }
        for k in 0..<f.pool[exitEdge + 1] {
            let v = f.pool[exitEdge + 2 + k]
            if !isKnownAfter(v) { return }
        }

        // From here on it is certain.
        count += 1
        copies.removeAll(keepingCapacity: true)
        let start = Int32(f.insts.count), extra: Int64 = isBefore ? 1 : 0
        let limit = first(times.limit), from = first(times.first)
        var n: Int32
        if let order = times.order {
            let at = plus(from, times.more)
            if let p = f.constant(at), let q = f.constant(limit) {
                let isLess = order == .slt ? p < q : order == .sgt ? p > q : order == .ult ? UInt64(bitPattern: p) < UInt64(bitPattern: q) : UInt64(bitPattern: p) > UInt64(bitPattern: q)
                n = number((isLess ? times.isDown ? p &- q : q &- p : 0) &+ extra)
            } else {
                let left = plus(times.isDown ? minus(at, limit) : minus(limit, at), extra)
                n = put(CgInst(op: .select, type: .i64, a: compare(order, at, limit), b: left, c: number(extra)), .i64)
            }
        } else {
            n = times.isDown ? plus(minus(from, limit), times.more &+ extra) : plus(minus(limit, from), extra &- times.more)
        }
        if isBefore, !isNeverZero(n, limit, from, times) { _ = put(CgInst(op: .trapif, type: .void, a: compare(.eq, n, number(0))), .void) }
        fill(what, step, n)

        // Values after k rounds of the test, k = n or n - 1
        func last(_ v: Int32) -> Int32 {
            let s = stride(v)!
            if s == 0 { return first(v) }
            let at = plus(first(v), 0 &- extra &* s)
            if let k = f.constant(n) { return plus(at, k &* s) }
            if s == 1 || s == 2 || s == 4 || s == 8 { return put(CgInst(op: .lea, type: .i64, aux: UInt8(s), a: at, b: n), .i64) }
            return put(CgInst(op: .add, type: .i64, a: at, b: put(CgInst(op: .mul, type: .i64, a: n, b: number(s)), .i64)), .i64)
        }
        fuel = 1 << 20
        var args: [Int32] = [f.pool[exitEdge], f.pool[exitEdge + 1]]
        for k in 0..<f.pool[exitEdge + 1] { args.append(last(f.pool[exitEdge + 2 + k])) }
        for v in wanted {
            let to = last(v)
            while after.count <= Int(v) { after.append(-1) }
            if to != v { after[v] = to }
        }
        let at = Int32(f.pool.count)
        for a in args { f.pool.append(a) }
        _ = put(CgInst(op: .jump, type: .void, poolStart: at, poolCount: Int32(args.count)), .void)
        f.blocks[h].first = start; f.blocks[h].count = Int32(f.insts.count) - start
        for b in loop where b != h {
            f.blocks[b].first = Int32(f.insts.count); f.blocks[b].count = 1
            _ = put(CgInst(op: .trap, type: .void), .void)
        }
    }
    private func isKnownAfter(_ v: Int32) -> Bool { stride(v) != nil }
    private func findUses() {
        if useHead.count > 0 { return }
        useHead.fill(-1, f.values.count); useNext.removeAll(); useBlock.removeAll()
        for k in 0..<cfg.order.count {
            let b = cfg.order[k], blk = f.blocks[b]
            for i in blk.first..<(blk.first + blk.count) {
                f.forEachUse(f.insts[i]) { useNext.append(useHead[$0]); useBlock.append(b); useHead[$0] = Int32(useNext.count - 1) }
            }
        }
    }
    /// The number of rounds isn't 0: a constant, or a test before the loop says so.
    private func isNeverZero(_ n: Int32, _ limit: Int32, _ from: Int32, _ times: Rounds) -> Bool {
        if let c = f.constant(n) { return c != 0 }
        // One or more, unless it is from the first number of all to the last
        if let order = times.order {
            guard let c = f.constant(from) else { return false }
            let ends = order == .slt ? Int64.min : order == .sgt ? Int64.max : order == .ult ? 0 : -1
            return c &+ times.more != ends
        }
        // limit != from, where the test counts from 1 (or down from -1)
        if entries.count != 1 || times.more != (times.isDown ? -1 : 1) { return false }
        var b = loop[0], steps = 0
        while steps < 16 {
            var q: Int32 = -1, ways = 0
            for p in cfg.predStart[b]..<cfg.predStart[b + 1] where cfg.position[cfg.preds[p]] >= 0 && !(b == loop[0] && loop.contains(cfg.preds[p])) { q = cfg.preds[p]; ways += 1 }
            if ways != 1 { return false }
            let x = f.terminator(q)
            if x.op == .br, let c = def(x.a), c.op == .icmp, c.type == .i64 {
                func isSame(_ a: Int32, _ b: Int32) -> Bool { a == b || f.constant(a) != nil && f.constant(a) == f.constant(b) }
                let e = edge(q, b)
                if e >= 0, isSame(c.a, limit) && isSame(c.b, from) || isSame(c.a, from) && isSame(c.b, limit) {
                    let cc = CgCC(rawValue: c.aux)!, way = e == x.poolStart ? cc : cc.inverted
                    switch way {
                    case .ne, .slt, .sgt, .ult, .ugt: return true
                    default: break
                    }
                }
            }
            b = q; steps += 1
        }
        return false
    }

    /// Store `what`, n times `step` bytes.
    private func fill(_ what: Pattern, _ step: Int64, _ n: Int32) {
        let one = lowest(), at = plus(first(one.address), one.offset)
        // As many bytes at a time as each round has; the pattern repeats in 8 bytes in any case.
        let unit: CgType = step % 8 == 0 ? .i64 : step % 4 == 0 ? .i32 : step % 2 == 0 ? .i16 : .i8, each = step / Int64(unit.size)
        let word = what.value >= 0 ? repeated(first(what.value), what.unit) : number(CgFillLoops.repeated(what.bits, what.unit))
        func store(_ t: CgType, _ v: Int32, _ offset: Int64) { _ = put(CgInst(op: .store, type: t, a: at, b: v, imm: offset), .void) }
        if let c = f.constant(n), c >= 0, c < 1 << 40 {
            let bytes = c * step
            if bytes == 0 { return }
            if bytes < 8 {
                var done: Int64 = 0
                for t in [CgType.i32, .i16, .i8] where bytes - done >= Int64(t.size) {
                    store(t, put(CgInst(op: .trunc, type: t, aux: CgType.i64.rawValue, a: word), t), done)
                    done += Int64(t.size)
                }
                return
            }
            // Few enough: plain stores, the last of which may be partly on top of the one before.
            let isWide = what.value < 0 && what.bits == 0 && bytes >= 16 && !f.noSSE, size: Int64 = isWide ? 16 : 8
            if (bytes + size - 1) / size <= CgFillLoops.maxPlain {
                let v = isWide ? put(CgInst(op: .vzero, type: .v128), .v128) : word
                var done: Int64 = 0
                while bytes - done >= size { store(isWide ? .v128 : .i64, v, done); done += size }
                if done < bytes { store(isWide ? .v128 : .i64, v, bytes - size) }
                return
            }
            _ = put(CgInst(op: .fill, type: .i64, a: at, b: word, c: number(bytes / 8)), .void)
            if bytes % 8 != 0 { store(.i64, word, bytes - 8) }
            return
        }
        var count = n
        if each > 1 {
            var x = CgInst(op: .umulo, type: .i64, a: n, b: number(each))
            x.result = Int32(f.values.count); x.resultCount = 2
            for t in [CgType.i64, .i1] { f.values.append(CgValue(type: t, def: Int32(f.insts.count))); home.append(loop[0]) }
            f.insts.append(x)
            _ = put(CgInst(op: .trapif, type: .void, a: x.result + 1), .void)
            count = x.result
        }
        _ = put(CgInst(op: .fill, type: unit, a: at, b: word, c: count), .void)
    }
    private static func repeated(_ bits: UInt64, _ t: CgType) -> Int64 {
        var x = bits, size = t.size
        while size < 8 { x |= x << UInt64(8 * size); size *= 2 }
        return Int64(bitPattern: x)
    }
    /// The value v of type t, again and again in 8 bytes.
    private func repeated(_ v: Int32, _ t: CgType) -> Int32 {
        if t.isFloat {
            let to: CgType = t == .f32 ? .i32 : .i64
            return repeated(put(CgInst(op: .bitcast, type: to, aux: t.rawValue, a: v), to), to)
        }
        if t == .i64 { return v }
        let x = put(CgInst(op: .zext, type: .i64, aux: t.rawValue, a: v), .i64)
        if t == .i32 { return put(CgInst(op: .or, type: .i64, a: x, b: put(CgInst(op: .shl, type: .i64, a: x, b: number(32)), .i64)), .i64) }
        return put(CgInst(op: .mul, type: .i64, a: x, b: number(CgFillLoops.repeated(1, t))), .i64)
    }
    private func lowest() -> Store {
        var best = stores[0], low = split(best.address).1 &+ best.offset
        for s in stores { let o = split(s.address).1 &+ s.offset; if o < low { low = o; best = s } }
        return best
    }
}
