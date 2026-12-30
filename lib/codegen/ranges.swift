// lib/codegen: how small and how big a number can be at a place, for the optimizer, so that
// a check for overflow (or a comparison) that can only come out one way goes.
//
// A check is a safety check, so nothing here is a guess. What is known about a value comes from
//   - how it is computed: a constant, a conversion, a mask, a shift, a sum of what is known;
//   - comparisons that decided the way here: a branch or a check in a block that dominates
//     this one, about the same value, with the comparison's own signedness;
//   - loops: a parameter that starts at e and only gets bigger, by sums that are checked or
//     can't overflow, is at least e; and one that goes up by 1 from e <= n, and is compared
//     with n every time before it does, isn't more than n; and what comparisons say of the
//     arguments on every edge into a loop is true of its parameters.
//
// Which time round a loop a fact is about: a fact of a block F about a value v holds in every
// block that F dominates, because v can't be computed again on the way there without passing F
// again. What a loop's parameter was given is different: along a back edge that is an older
// v. So facts are used for an argument only if its definition dominates the block with the
// parameter and is outside it; for others only how they are computed counts (`facts: false`),
// which is true every time.
//
// Checks may go because of each other: i only goes up because its sums are checked, so i >= 0
// and j > i >= 0 can't overflow at j - 5, so j only goes down, and i < j <= 100 can't overflow at
// i + 5: neither check is left. That is sound because every proof about a sum uses only what
// was computed and checked before that sum, in the order of execution: the first sum to
// overflow would have had a proof from checks that all held, which said that it doesn't. A new
// rule must keep to that: nothing about a sum from what happens after it, not even from its
// own check, nor from a later time round the loop.
//
// `aux` of add, sub and mul says what was proved: 1, no overflow with signs; 2, without. It is
// lost when the operands change. It is true where the sum is, below the comparisons that proved
// it: nothing may move such a sum above them. (Nothing hoists today. What does must drop `aux`,
// and with it whatever was decided because of it.)
//
// The work is bounded: a depth, and so many values for a question (`fuel`).

/// From lo to hi read with a sign, and from low to high read without.
struct CgRange {
    var lo: Int64, hi: Int64, low: UInt64, high: UInt64

    static func most(_ t: CgType) -> Int64 { Int64(bitPattern: ~0 >> UInt64(65 - t.bits)) }
    static func least(_ t: CgType) -> Int64 { -most(t) - 1 }
    static func all(_ t: CgType) -> CgRange { CgRange(lo: least(t), hi: most(t), low: 0, high: CgOptimizer.mask(t)) }
    static func one(_ c: UInt64, _ t: CgType) -> CgRange {
        let s = CgOptimizer.signed(c, t), u = c & CgOptimizer.mask(t)
        return CgRange(lo: s, hi: s, low: u, high: u)
    }
    /// What each reading says about the other. Nothing at all: the code is never reached.
    mutating func settle(_ t: CgType) {
        let top = UInt64(CgRange.most(t)), mask = CgOptimizer.mask(t)
        if lo > hi || low > high { self = .all(t); return }
        if lo >= 0 || hi < 0 { low = max(low, UInt64(bitPattern: lo) & mask); high = min(high, UInt64(bitPattern: hi) & mask) }
        if low > high { self = .all(t); return }
        if high <= top || low > top { lo = max(lo, CgOptimizer.signed(low, t)); hi = min(hi, CgOptimizer.signed(high, t)) }
        if lo > hi { self = .all(t) }
    }
    mutating func include(_ r: CgRange) {
        lo = min(lo, r.lo); hi = max(hi, r.hi); low = min(low, r.low); high = max(high, r.high)
    }
}

/// The value compared with `other` is known to have come out as `cc`, in `block` and below.
struct CgBound { var cc: CgCC; var other: Int32; var block: Int32; var next: Int32 }

/// How two values can still compare: 1 less, 2 equal, 4 more.
struct CgRelation {
    var signed: UInt8 = 7, plain: UInt8 = 7
    mutating func know(_ cc: CgCC) {
        switch cc {
        case .eq: signed &= 2; plain &= 2
        case .ne: signed &= 5; plain &= 5
        case .slt: signed &= 1; plain &= 5
        case .sle: signed &= 3
        case .sgt: signed &= 4; plain &= 5
        case .sge: signed &= 6
        case .ult: plain &= 1; signed &= 5
        case .ule: plain &= 3
        case .ugt: plain &= 4; signed &= 5
        case .uge: plain &= 6
        }
    }
}

enum CgSum { case add, sub, mul }

extension CgOptimizer {
    // MARK: Ranges

    /// The result of a sum: exact if it fits, else cut off at the ends of the type, which
    /// holds only if something else says that it didn't overflow.
    static func compute(_ op: CgSum, _ t: CgType, _ a: CgRange, _ b: CgRange) -> (range: CgRange, fits: Bool, fitsPlain: Bool) {
        let least = CgRange.least(t), most = CgRange.most(t), mask = CgOptimizer.mask(t)
        var fits = true, fitsPlain = true
        func cut(_ r: (partialValue: Int64, overflow: Bool), _ isNegative: Bool) -> Int64 {
            if r.overflow { fits = false; return isNegative ? least : most }
            if r.partialValue < least { fits = false; return least }
            if r.partialValue > most { fits = false; return most }
            return r.partialValue
        }
        func cutPlain(_ r: (partialValue: UInt64, overflow: Bool), _ isNegative: Bool) -> UInt64 {
            if r.overflow { fitsPlain = false; return isNegative ? 0 : mask }
            if r.partialValue > mask { fitsPlain = false; return mask }
            return r.partialValue
        }
        var r = CgRange.all(t)
        switch op {
        case .add:
            r.lo = cut(a.lo.addingReportingOverflow(b.lo), a.lo < 0); r.hi = cut(a.hi.addingReportingOverflow(b.hi), a.hi < 0)
            r.low = cutPlain(a.low.addingReportingOverflow(b.low), false); r.high = cutPlain(a.high.addingReportingOverflow(b.high), false)
        case .sub:
            r.lo = cut(a.lo.subtractingReportingOverflow(b.hi), a.lo < 0); r.hi = cut(a.hi.subtractingReportingOverflow(b.lo), a.hi < 0)
            r.low = cutPlain(a.low.subtractingReportingOverflow(b.high), true); r.high = cutPlain(a.high.subtractingReportingOverflow(b.low), true)
        case .mul:
            r.lo = most; r.hi = least
            for x in [a.lo, a.hi] {
                for y in [b.lo, b.hi] {
                    let p = cut(x.multipliedReportingOverflow(by: y), (x < 0) != (y < 0))
                    r.lo = min(r.lo, p); r.hi = max(r.hi, p)
                }
            }
            r.low = cutPlain(a.low.multipliedReportingOverflow(by: b.low), false); r.high = cutPlain(a.high.multipliedReportingOverflow(by: b.high), false)
        }
        return (r, fits, fitsPlain)
    }

    /// What `v0` can be here (`facts`), or whenever it is computed.
    func range(_ v0: Int32, _ depth: Int, facts: Bool) -> CgRange {
        let v = find(v0), t = f.values[v].type
        if let c = constant(v) { return .one(c, t) }
        var r = CgRange.all(t)
        fuel -= 1
        if fuel < 0 { return r }
        if depth < 6 {
            if let x = def(v) { r = computed(v, x, t, depth + 1, facts) } else {
                let b = -1 - f.values[v].def
                if b > 0 { r = passed(v, b, t, depth + 1, facts) }
            }
        }
        if !facts { return r }
        if let c = fact(v) { return .one(c, t) }
        let n = number[v] >> 1
        if signBlock[n] >= 0 && dom.dominates(signBlock[n], block) { r.lo = max(r.lo, 0) }
        var e = boundHead[n], steps = 0, isUnequal = false
        while e >= 0 && steps < 24 {
            let b = boundList[e]
            e = b.next; steps += 1
            if !dom.dominates(b.block, block) { continue }
            if b.cc == .ne { isUnequal = isUnequal || constant(find(b.other)) != nil; continue }
            let o = depth < 3 ? range(b.other, depth + 2, facts: true) : constant(find(b.other)).map { CgRange.one($0, t) } ?? .all(t)
            switch b.cc {
            case .eq: r.lo = max(r.lo, o.lo); r.hi = min(r.hi, o.hi); r.low = max(r.low, o.low); r.high = min(r.high, o.high)
            case .slt: if o.hi > CgRange.least(t) { r.hi = min(r.hi, o.hi - 1) }
            case .sle: r.hi = min(r.hi, o.hi)
            case .sgt: if o.lo < CgRange.most(t) { r.lo = max(r.lo, o.lo + 1) }
            case .sge: r.lo = max(r.lo, o.lo)
            case .ult: if o.high > 0 { r.high = min(r.high, o.high - 1) }
            case .ule: r.high = min(r.high, o.high)
            case .ugt: if o.low < CgOptimizer.mask(t) { r.low = max(r.low, o.low + 1) }
            case .uge: r.low = max(r.low, o.low)
            case .ne: break
            }
        }
        r.settle(t)
        if isUnequal {
            e = boundHead[n]; steps = 0
            while e >= 0 && steps < 24 {
                let b = boundList[e]
                e = b.next; steps += 1
                guard b.cc == .ne, dom.dominates(b.block, block), let c = constant(find(b.other)), r.low < r.high, r.lo < r.hi else { continue }
                let s = CgOptimizer.signed(c, t)
                if s == r.lo { r.lo += 1 }
                if s == r.hi { r.hi -= 1 }
                if c == r.low { r.low += 1 }
                if c == r.high { r.high -= 1 }
            }
            r.settle(t)
        }
        return r
    }

    /// From how it is computed.
    private func computed(_ v: Int32, _ x: CgInst, _ t: CgType, _ depth: Int, _ facts: Bool) -> CgRange {
        var r = CgRange.all(t)
        func get(_ o: Int32) -> CgRange { range(o, depth, facts: facts) }
        func sum(_ op: CgSum, _ flags: UInt8) {
            let a = get(x.a), b = get(x.b), s = CgOptimizer.compute(op, t, a, b)
            if s.fits || flags & 1 != 0 {
                r.lo = s.range.lo; r.hi = s.range.hi
                if op == .sub && facts {
                    let k = related(find(x.a), find(x.b)).signed
                    if k & 1 == 0 { r.lo = max(r.lo, k & 2 == 0 ? 1 : 0) }
                }
            }
            if s.fitsPlain || flags & 2 != 0 { r.low = s.range.low; r.high = s.range.high }
        }
        /// The overflow bit of `x` is known not to be set.
        func isChecked() -> Bool {
            if !facts || v != x.result { return false }
            let o = find(x.result + 1)
            return (constant(o) ?? fact(o)) == 0
        }
        switch x.op {
        case .load: if x.aux == 1 { r.lo = 0 }
        case .zext:
            let a = get(x.a)
            r.low = a.low; r.high = a.high
        case .sext:
            let a = get(x.a)
            r.lo = a.lo; r.hi = a.hi
        case .trunc:
            let a = get(x.a)
            if a.high <= CgOptimizer.mask(t) { r.low = a.low; r.high = a.high }
            if a.lo >= r.lo && a.hi <= r.hi { r.lo = a.lo; r.hi = a.hi }
        case .and: r.high = min(get(x.a).high, get(x.b).high)
        case .or, .xor:
            let top = get(x.a).high | get(x.b).high
            r.high = top == 0 ? 0 : ~0 >> UInt64(top.leadingZeroBitCount)
        case .lshr:
            let a = get(x.a)
            r.high = a.high
            if let c = constant(find(x.b)), c < UInt64(t.bits) { r.low = a.low >> c; r.high = a.high >> c }
        case .ashr:
            if let c = constant(find(x.b)), c < UInt64(t.bits) { let a = get(x.a); r.lo = a.lo >> Int64(c); r.hi = a.hi >> Int64(c) }
        // (By a constant it is the high half of a product: expand.swift.)
        case .udiv: r.high = get(x.a).high
        case .urem:
            let b = get(x.b)
            r.high = min(get(x.a).high, b.high > 0 ? b.high - 1 : 0)
        case .umulhi, .smulhi:
            let a = get(x.a), b = get(x.b)
            if x.op == .smulhi && (a.lo < 0 || b.lo < 0) { return r }
            func half(_ p: UInt64, _ q: UInt64) -> UInt64 { t == .i64 ? p.multipliedFullWidth(by: q).high : (p &* q) >> UInt64(t.bits) }
            r.low = half(a.low, b.low); r.high = half(a.high, b.high)
        case .ctlz, .cttz, .ctpop: r.high = min(r.high, UInt64(t.bits))
        case .select:
            r = get(x.b); r.include(get(x.c))
        case .add: sum(.add, x.aux)
        case .sub: sum(.sub, x.aux)
        case .mul: sum(.mul, x.aux)
        case .saddo where v == x.result: sum(.add, isChecked() ? 1 : 0)
        case .uaddo where v == x.result: sum(.add, isChecked() ? 2 : 0)
        case .ssubo where v == x.result: sum(.sub, isChecked() ? 1 : 0)
        case .usubo where v == x.result: sum(.sub, isChecked() ? 2 : 0)
        case .smulo where v == x.result: sum(.mul, isChecked() ? 1 : 0)
        case .umulo where v == x.result: sum(.mul, isChecked() ? 2 : 0)
        default: return r
        }
        r.settle(t)
        return r
    }

    /// Where a value is computed.
    private func home(_ v: Int32) -> Int32 { f.values[v].def < 0 ? -1 - f.values[v].def : homes[v] }
    /// `v` is from outside the block `b` and what it leads to: it is the same as long as the
    /// parameters of `b` are.
    private func isOutside(_ v: Int32, _ b: Int32) -> Bool {
        if constant(v) != nil { return true }
        let h = home(v)
        return h != b && dom.dominates(h, b)
    }

    /// A parameter of `b`: everything that is passed, and which way a loop changes it.
    private func passed(_ v: Int32, _ b: Int32, _ t: CgType, _ depth: Int, _ facts: Bool) -> CgRange {
        let k = v - f.blocks[b].paramStart, first = cfg.predStart[b], end = cfg.predStart[b + 1]
        if end - first > 8 { return .all(t) }
        var r: CgRange? = nil, ways: UInt8 = 15, isUnknown = false
        for p in first..<end {
            let q = cfg.preds[p]
            if cfg.position[q] < 0 { continue }
            let isBack = dom.dominates(b, q)
            forEachEdge(q, b) { at, _ in
                if at < 0 { isUnknown = true }
                if isUnknown { return }
                let e = find(f.pool[at + k])
                if e == v { return }
                if isBack { let w = way(e, v, q); if w != 0 { ways &= w; return } }
                let x = range(e, depth, facts: facts && isOutside(e, b))
                if r == nil { r = x } else { r!.include(x) }
            }
            if isUnknown || fuel < 0 { return .all(t) }
        }
        guard var s = r else { return .all(t) }
        let all = CgRange.all(t)
        if ways & 1 == 0 { s.lo = all.lo }
        if ways & 2 == 0 { s.hi = all.hi }
        if ways & 4 == 0 { s.low = all.low }
        if ways & 8 == 0 { s.high = all.high }
        s.settle(t)
        return s
    }
    /// How `e`, passed from `q`, differs from `v`: 1, not less with a sign; 2, not more;
    /// 4 and 8, the same without. 0: not known.
    private func way(_ e: Int32, _ v: Int32, _ q: Int32) -> UInt8 {
        var x = e, ways: UInt8 = 15
        for _ in 0..<4 {
            guard let y = def(x), x == y.result else { return 0 }
            var flags: UInt8 = 0, isAdd = true
            switch y.op {
            case .add: flags = y.aux
            case .sub: flags = y.aux; isAdd = false
            case .saddo: flags = isTested(x + 1, q) ? 1 : 0
            case .uaddo: flags = isTested(x + 1, q) ? 2 : 0
            case .ssubo: flags = isTested(x + 1, q) ? 1 : 0; isAdd = false
            case .usubo: flags = isTested(x + 1, q) ? 2 : 0; isAdd = false
            default: return 0
            }
            if flags == 0 { return 0 }
            let b = range(y.b, 4, facts: false)
            var w: UInt8 = 0
            if flags & 1 != 0 { if b.lo >= 0 { w |= isAdd ? 1 : 2 }; if b.hi <= 0 { w |= isAdd ? 2 : 1 } }
            if flags & 2 != 0 { w |= isAdd ? 4 : 8 }
            ways &= w
            x = find(y.a)
            if x == v { return ways }
            if ways == 0 { return 0 }
        }
        return 0
    }
    /// Every way to the end of `q` went through a check that traps if `o` is set.
    private func isTested(_ o: Int32, _ q: Int32) -> Bool { testedIn[o] >= 0 && dom.dominates(testedIn[o], q) }

    /// Before a pass: where values are computed, and which overflow bits are checked where.
    func findHomes() {
        homes.fill(0, f.values.count); testedIn.fill(-1, f.values.count)
        boundHead.fill(-1, f.values.count); boundList.removeAll()
        for k in 0..<cfg.order.count {
            let b = cfg.order[k], blk = f.blocks[b]
            for i in blk.first..<(blk.first + blk.count) {
                let x = f.insts[i]
                for r in 0..<Int32(x.resultCount) { homes[x.result + r] = b }
                guard x.op == .trapif else { continue }
                var v = x.a, steps = 0
                while steps < 8, let y = def(v) {
                    if y.op == .or {
                        if let z = def(y.b), z.resultCount == 2, y.b == z.result + 1 { testedIn[y.b] = b }
                        v = y.a; steps += 1; continue
                    }
                    if y.resultCount == 2 && v == y.result + 1 { testedIn[v] = b }
                    break
                }
            }
        }
    }

    // MARK: Comparisons

    /// What the comparisons on the way here say about `a` against `b`.
    private func related(_ a: Int32, _ b: Int32) -> CgRelation {
        var r = CgRelation()
        if f.values[a].type == .i1 { return r }
        if number[a] == number[b] { r.know(.eq); return r }
        var e = constant(a) == nil ? boundHead[number[a] >> 1] : -1, steps = 0
        while e >= 0 && steps < 24 {
            let x = boundList[e]
            e = x.next; steps += 1
            if number[find(x.other)] == number[b] && dom.dominates(x.block, block) { r.know(x.cc) }
        }
        // a = b + 1
        for isTurned in [false, true] {
            let u = isTurned ? b : a, w = isTurned ? a : b
            guard let y = def(u), y.op == .add || y.op == .sub, y.aux & 1 != 0, find(y.a) == w, let c = constant(find(y.b)), c != 0 else { continue }
            let isMore = (CgOptimizer.signed(c, y.type) > 0) == (y.op == .add)
            r.know(isMore != isTurned ? .sgt : .slt)
        }
        return r
    }
    private func relation(_ a: Int32, _ b: Int32) -> CgRelation {
        var r = related(a, b)
        let x = range(a, 0, facts: true), y = range(b, 0, facts: true)
        if x.hi < y.lo { r.know(.slt) } else if x.hi == y.lo { r.know(.sle) }
        if x.lo > y.hi { r.know(.sgt) } else if x.lo == y.hi { r.know(.sge) }
        if x.high < y.low { r.know(.ult) } else if x.high == y.low { r.know(.ule) }
        if x.low > y.high { r.know(.ugt) } else if x.low == y.high { r.know(.uge) }
        if x.lo >= 0 && y.lo >= 0 || x.hi < 0 && y.hi < 0 { r.signed &= r.plain; r.plain = r.signed }
        return r
    }
    /// How the comparison comes out, if that is known.
    func decide(_ cc: CgCC, _ a: Int32, _ b: Int32) -> Bool? {
        fuel = 64
        let r = relation(a, b)
        // (Nothing is possible: this is never reached. Leave it.)
        if r.signed == 0 || r.plain == 0 { return nil }
        var yes = CgRelation()
        yes.know(cc)
        let isPlain = cc == .ult || cc == .ule || cc == .ugt || cc == .uge, can = isPlain ? r.plain : r.signed, want = isPlain ? yes.plain : yes.signed
        return can & ~want == 0 ? true : can & want == 0 ? false : nil
    }
    func isNeverNegative(_ v: Int32) -> Bool { fuel = 64; return range(v, 0, facts: true).lo >= 0 }

    /// Which kinds of overflow (1 with signs, 2 without) the sum of a and b can't have.
    func proved(_ op: CgSum, _ t: CgType, _ a: Int32, _ b: Int32) -> UInt8 {
        fuel = 64
        let s = CgOptimizer.compute(op, t, range(a, 0, facts: true), range(b, 0, facts: true))
        var flags: UInt8 = (s.fits ? 1 : 0) | (s.fitsPlain ? 2 : 0)
        if op == .sub && flags & 2 == 0 {
            fuel = 64
            let r = relation(a, b)
            if r.plain != 0 && r.plain & 1 == 0 { flags |= 2 }
        }
        return flags
    }

    // MARK: Learning

    /// a cc b, from here on.
    func learnOrder(_ cc: CgCC, _ a: Int32, _ b: Int32) {
        note(a, cc, b); note(b, cc.swapped, a)
        if cc == .ne { counted(a, b); counted(b, a) }
    }
    private func add(_ v: Int32, _ cc: CgCC, _ other: Int32) {
        if constant(v) != nil { return }
        boundList.append(CgBound(cc: cc, other: other, block: block, next: boundHead[number[v] >> 1]))
        boundHead[number[v] >> 1] = Int32(boundList.count - 1)
    }
    /// v + 1 <= o says v < o, too, if that sum didn't overflow.
    private func note(_ v0: Int32, _ cc: CgCC, _ other: Int32) {
        var v = v0
        add(v, cc, other)
        let isLess = cc == .slt || cc == .sle
        if !isLess && cc != .sgt && cc != .sge { return }
        for _ in 0..<3 {
            guard let x = def(v), v == x.result, x.op == .add || x.op == .sub || x.op == .saddo || x.op == .ssubo, let k = constant(find(x.b)), k != 0 else { return }
            if x.op == .add || x.op == .sub { if x.aux & 1 == 0 { return } } else {
                let o = find(x.result + 1)
                if (constant(o) ?? fact(o)) != 0 { return }
            }
            if (CgOptimizer.signed(k, x.type) > 0) == (x.op == .add || x.op == .saddo) ? !isLess : isLess { return }
            v = find(x.a)
            add(v, isLess ? .slt : .sgt, other)
        }
    }

    /// `v` isn't `n` here. If `v` is a loop's parameter that goes up by 1 only after this was
    /// found, and it wasn't more than `n` at first, it is less.
    private func counted(_ v: Int32, _ n: Int32) {
        let h = -1 - f.values[v].def
        guard h > 0, constant(v) == nil, f.values[v].type != .i1, isOutside(n, h) else { return }
        guard let w = steps(v, h, { q, _ in self.dom.dominates(self.block, q) }) else { return }
        starts(v, h, n, w, isStrict: false)
    }
    /// A loop that tests at the end, and before it starts: `i < n` for what is passed on every
    /// edge is `i < n` for the parameter. Or a parameter that goes up by 1, and round again
    /// only if that isn't `n`, and that was less than `n` at first.
    func rotated(_ h: Int32) {
        if h == 0 || cfg.predStart[h + 1] - cfg.predStart[h] > 8 { return }
        var isLoop = false
        for p in cfg.predStart[h]..<cfg.predStart[h + 1] where dom.dominates(h, cfg.preds[p]) { isLoop = true }
        if !isLoop { return }
        guarded(h)
        for k in 0..<min(f.blocks[h].paramCount, 16) {
            let v = f.blocks[h].paramStart + k
            if find(v) != v || !f.values[v].type.isInt || f.values[v].type == .i1 { continue }
            var n: Int32 = -1
            guard let w = steps(v, h, { q, e in
                let o = self.unequal(q, h, e, n)
                if o < 0 { return false }
                n = o
                return true
            }), n >= 0, isOutside(n, h) else { continue }
            starts(v, h, n, w, isStrict: true)
        }
    }
    /// All that a loop does to its parameter `v` is to add 1 (true) or to take 1 away, on edges
    /// that are `ok`.
    private func steps(_ v: Int32, _ h: Int32, _ ok: (Int32, Int32) -> Bool) -> Bool? {
        let k = v - f.blocks[h].paramStart
        var isUp: Bool? = nil, isBad = false
        if cfg.predStart[h + 1] - cfg.predStart[h] > 8 { return nil }
        for p in cfg.predStart[h]..<cfg.predStart[h + 1] {
            let q = cfg.preds[p]
            if cfg.position[q] < 0 || !dom.dominates(h, q) { continue }
            forEachEdge(q, h) { at, _ in
                if isBad { return }
                isBad = true
                guard at >= 0 else { return }
                let e = find(f.pool[at + k])
                guard let y = def(e), e == y.result else { return }
                let isAdd = y.op == .add || y.op == .saddo || y.op == .uaddo
                guard isAdd || y.op == .sub || y.op == .ssubo || y.op == .usubo, find(y.a) == v, let c = constant(find(y.b)) else { return }
                let isOne = c == 1
                guard isOne || c == CgOptimizer.mask(y.type) else { return }
                if isUp != nil && isUp! != (isOne == isAdd) { return }
                isUp = isOne == isAdd
                if ok(q, e) { isBad = false }
            }
            if isBad { return nil }
        }
        return isUp
    }
    /// The loop `h` changes `v` by 1 towards `n` and never past it: see how it starts, and learn.
    private func starts(_ v: Int32, _ h: Int32, _ n: Int32, _ isUp: Bool, isStrict: Bool) {
        let k = v - f.blocks[h].paramStart
        var r = CgRelation(signed: 0, plain: 0), isKnown = true
        for p in cfg.predStart[h]..<cfg.predStart[h + 1] {
            let q = cfg.preds[p]
            if cfg.position[q] < 0 || dom.dominates(h, q) { continue }
            forEachEdge(q, h) { at, _ in
                guard isKnown, at >= 0 else { isKnown = false; return }
                let e = find(f.pool[at + k])
                // (h doesn't dominate q, so e isn't from inside the loop: there are facts about it
                // here only if its definition dominates h, and then it is the same e.)
                fuel = 64
                var x = relation(e, n)
                if isStrict && unequal(q, h, e, n) >= 0 { x.know(.ne) }
                r.signed |= x.signed; r.plain |= x.plain
            }
        }
        if !isKnown { return }
        let bad: UInt8 = (isUp ? 4 : 1) | (isStrict ? 2 : 0)
        if r.signed != 0 && r.signed & bad == 0 { add(v, isUp ? .slt : .sgt, n); add(n, isUp ? .sgt : .slt, v) }
        if r.plain != 0 && r.plain & bad == 0 { add(v, isUp ? .ult : .ugt, n); add(n, isUp ? .ugt : .ult, v) }
    }
    /// The comparisons that all edges into `h` agree on, between two parameters or one and a
    /// value from outside.
    private func guarded(_ h: Int32) {
        let first = f.blocks[h].paramStart, count = min(f.blocks[h].paramCount, 24)
        // Candidates: what the first back edge tested
        var pairs: [(Int32, Int32)] = []
        for p in cfg.predStart[h]..<cfg.predStart[h + 1] where pairs.isEmpty && dom.dominates(h, cfg.preds[p]) {
            let q = cfg.preds[p]
            forEachEdge(q, h) { at, _ in
                if at < 0 { return }
                conditions(q, h) { _, a, b in
                    for (l, r) in [(a, b), (b, a)] {
                        for k in 0..<count where find(f.pool[at + k]) == l && find(first + k) == first + k {
                            if isOutside(r, h) { if pairs.count < 8 { pairs.append((k, r)) }; continue }
                            for j in 0..<count where j != k && find(f.pool[at + j]) == r && find(first + j) == first + j && pairs.count < 8 { pairs.append((k, -1 - j)) }
                        }
                    }
                }
            }
        }
        for (k, other) in pairs {
            var all = CgRelation(signed: 0, plain: 0), isKnown = true
            for p in cfg.predStart[h]..<cfg.predStart[h + 1] {
                let q = cfg.preds[p]
                if cfg.position[q] < 0 { continue }
                forEachEdge(q, h) { at, _ in
                    if at < 0 { isKnown = false }
                    if !isKnown { return }
                    let l = find(f.pool[at + k]), r = other >= 0 ? other : find(f.pool[at - other - 1])
                    // The same ones again
                    if l == first + k && (other >= 0 || r == first - other - 1) { return }
                    var x = CgRelation()
                    conditions(q, h) { cc, a, b in
                        if number[a] == number[l] && number[b] == number[r] { x.know(cc) }
                        if number[a] == number[r] && number[b] == number[l] { x.know(cc.swapped) }
                    }
                    // (Facts are about this time round only: see above.)
                    if !dom.dominates(h, q) {
                        fuel = 64
                        let y = relation(l, r)
                        x.signed &= y.signed; x.plain &= y.plain
                    }
                    all.signed |= x.signed; all.plain |= x.plain
                }
            }
            if !isKnown { continue }
            let v = first + k, w = other >= 0 ? other : first - other - 1
            func learn(_ m: UInt8, _ list: [CgCC]) {
                let cc: CgCC
                switch m { case 1: cc = list[0]; case 3: cc = list[1]; case 4: cc = list[2]; case 6: cc = list[3]; default: return }
                add(v, cc, w); add(w, cc.swapped, v)
            }
            learn(all.signed, [.slt, .sle, .sgt, .sge]); learn(all.plain, [.ult, .ule, .ugt, .uge])
        }
    }
    /// The comparisons that hold on the edge from `q0` to `b0`, from the branches that lead
    /// there with nothing else on the way.
    private func conditions(_ q0: Int32, _ b0: Int32, _ found: (CgCC, Int32, Int32) -> Void) {
        var q = q0, b = b0
        for _ in 0..<4 {
            let x = visited[q] ? f.insts[list[Int(listStart[q] + listCount[q]) - 1]] : f.terminator(q)
            if x.op == .br {
                let yes = f.pool[x.poolStart] == b, no = f.pool[x.poolStart + 2 + f.pool[x.poolStart + 1]] == b
                if yes != no {
                    var todo: [(Int32, Bool)] = [(find(x.a), yes)], steps = 0
                    while let (c, isTrue) = todo.popLast(), steps < 6 {
                        steps += 1
                        guard let y = def(c) else { continue }
                        switch y.op {
                        case .icmp where y.type != .i1:
                            let cc = CgCC(rawValue: y.aux)!
                            found(isTrue ? cc : cc.inverted, find(y.a), find(y.b))
                        case .and: if isTrue { todo.append((find(y.a), true)); todo.append((find(y.b), true)) }
                        case .or: if !isTrue { todo.append((find(y.a), false)); todo.append((find(y.b), false)) }
                        case .xor: if constant(find(y.b)) == 1 { todo.append((find(y.a), !isTrue)) }
                        default: break
                        }
                    }
                }
            }
            if q == 0 || cfg.predStart[q + 1] - cfg.predStart[q] != 1 { return }
            b = q; q = cfg.preds[cfg.predStart[q]]
            if cfg.position[q] < 0 { return }
        }
    }
    /// The edge from `q` to `b` is taken only if `e` isn't `n`; if `n` is -1, only if it isn't
    /// what is returned. -1: neither.
    private func unequal(_ q: Int32, _ b: Int32, _ e: Int32, _ n: Int32) -> Int32 {
        var r: Int32 = -1
        conditions(q, b) { cc, x, y in
            if r >= 0 || cc == .eq || cc == .sle || cc == .sge || cc == .ule || cc == .uge { return }
            if number[x] == number[e] && (n < 0 || number[y] == number[n]) { r = y } else if number[y] == number[e] && (n < 0 || number[x] == number[n]) { r = x }
        }
        return r
    }
}
