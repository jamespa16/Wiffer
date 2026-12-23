// Random IR programs, always valid and deterministic: addresses never reach
// results, NaNs are canonicalised before their bits can be seen, and loops
// are bounded.

struct GenOptions {
    var functions = 5
    var statements = 10           // per region
    var depth = 3                 // nesting
    var coroutines = true
    var throwsErrors = true
    var allocas = true
    var stackArgs = true
    var vectors = true
}

final class Gen {
    let m: CgModule
    var f: CgFunction
    var rng: TestRandom
    let opt: GenOptions
    /// Values in scope, by type (indexed by CgType.rawValue).
    var pool = [[Int32]](repeating: [], count: 9)
    var arena: Int32 = -1
    var budget = 0
    /// Begun and not ended here: there is no way out of the function.
    var openCoroutines = 0

    struct Callee { var sym: Int32; var sig: Int32; var arenaParam: Int; var noSSE: Bool }
    var callees: [Callee] = [], coroutines: [Callee] = []
    var functions: [Int32: CgFunction] = [:]
    var global: Int32 = -1
    var globalBytes: [UInt8] = []
    static let arenaSize = 1024

    init(_ m: CgModule, seed: UInt64, _ opt: GenOptions) {
        self.m = m; f = CgFunction(m); rng = TestRandom(seed: seed); self.opt = opt
    }

    func chance(_ percent: Int) -> Bool { rng.below(100) < percent }
    func add(_ v: Int32) { pool[Int(f.type(v).rawValue)].append(v) }
    func add(_ r: Int32, count: Int) { for k in 0..<count { add(r + Int32(k)) } }

    static let ints: [CgType] = [.i8, .i16, .i32, .i64, .i32, .i64, .i64, .i1]
    func anyType() -> CgType {
        if f.noSSE { return Gen.ints[rng.below(Gen.ints.count)] }
        switch rng.below(12) {
        case 0: return .f32
        case 1, 2: return .f64
        case 3: return opt.vectors ? .v128 : .f64
        default: return Gen.ints[rng.below(Gen.ints.count)]
        }
    }
    func anyInt() -> CgType { Gen.ints[rng.below(7)] }

    func interesting(_ t: CgType) -> Int64 {
        switch rng.below(10) {
        case 0: return 0
        case 1: return 1
        case 2: return -1
        case 3: return Int64(1) << Int64(rng.below(t.bits))
        case 4: return (Int64(1) << Int64(rng.below(t.bits))) &- 1
        case 5: return Int64(bitPattern: rng.next())
        case 6: return Int64(Int32(truncatingIfNeeded: rng.next()))
        default: return Int64(rng.below(300)) - 100
        }
    }
    func const(_ t: CgType) -> Int32 {
        switch t {
        case .f32: return f.fconst([Float(0), 1, -1.5, 3.25e10, 1e-20, Float(rng.below(1000))][rng.below(6)])
        case .f64: return f.fconst([0.0, 1, -2.5, 1e100, 1e-300, Double(rng.below(100000)) / 8][rng.below(6)])
        case .v128: return f.vzero()
        default: return f.iconst(t, interesting(t))
        }
    }
    func pick(_ t: CgType) -> Int32 {
        let p = pool[Int(t.rawValue)]
        if p.isEmpty || chance(12) { return const(t) }
        // Mostly recent values, sometimes old ones: both kinds of live range.
        if chance(60) { return p[p.count - 1 - rng.below(min(p.count, 6))] }
        return p[rng.below(p.count)]
    }

    // MARK: Memory

    /// An address with at least 16 valid bytes, and an offset to use with it.
    func address() -> (Int32, Int64) {
        var b = arena
        if chance(25) { b = f.symaddr(global, Int64(rng.below(8) * 8)) }
        var off = Int64(rng.below(Gen.arenaSize / 4))
        if chance(50) {
            let idx = f.bin(.and, pick(.i64), f.iconst(.i64, 63))
            let scale: Int64 = [1, 2, 4, 8, 3][rng.below(5)]
            if chance(50) { b = f.ptradd(b, idx, scale: scale, off); off = Int64(rng.below(32)) }
            else {
                let s = f.bin(.shl, idx, f.iconst(.i64, Int64(rng.below(4))))
                b = f.bin(.add, chance(50) ? f.ptradd(b, 8) : b, s)
            }
        }
        return (b, off)
    }
    /// NaN bits differ between machines: replace them.
    func canonical(_ v: Int32) -> Int32 {
        let t = f.type(v)
        if !t.isFloat { return v }
        return f.select(f.fcmp(.uno, v, v), t == .f32 ? f.fconst(Float(77)) : f.fconst(77.0), v)
    }
    func store(_ v: Int32, _ a: Int32, _ off: Int64) { f.store(canonical(v), a, off) }
    func loadValue(_ t: CgType, _ a: Int32, _ off: Int64) {
        if t == .i1 {
            // Memory has any byte: make it a bool first.
            add(f.icmp(.slt, f.load(.i8, a, off), f.iconst(.i8, 40)))
        } else { add(f.load(t, a, off, volatile: chance(5))) }
    }

    // MARK: One operation

    func op() {
        budget -= 1
        switch rng.below(40) {
        case 0...5:
            let t = anyInt(), o: [CgOp] = [.add, .sub, .mul, .and, .or, .xor]
            add(f.bin(o[rng.below(6)], pick(t), pick(t)))
        case 6, 7:
            let t = anyInt(), o: [CgOp] = [.shl, .lshr, .ashr]
            var c = pick(t)
            if t.size < 4 { c = f.bin(.and, c, f.iconst(t, Int64(t.bits - 1))) }
            add(f.bin(o[rng.below(3)], pick(t), c))
        case 8:
            let t = anyInt(), signed = chance(50), rem = chance(50)
            var d = f.bin(.or, pick(t), f.iconst(t, 1)), n = pick(t)
            if signed {
                n = f.bin(.lshr, n, f.iconst(t, 1))
                if chance(50) { n = f.un(.neg, n) }
            }
            if chance(40) { d = f.iconst(t, [3, 7, 10, 100, 641, 8, 1024, -5, 60][rng.below(t == .i8 ? 3 : 9)]) }
            add(f.divide(signed ? (rem ? .srem : .sdiv) : (rem ? .urem : .udiv), n, d))
        case 9:
            let t: CgType = chance(50) ? .i32 : .i64
            switch rng.below(4) {
            case 0: add(f.bin(.umulhi, pick(t), pick(t)))
            case 1: add(f.bin(.smulhi, pick(t), pick(t)))
            case 2: add(f.bin(.rotl, pick(t), pick(t)))
            default: add(f.funnel(chance(50) ? .fshl : .fshr, pick(t), pick(t), pick(t)))
            }
        case 10, 11:
            let t = anyInt(), o: [CgOp] = [.saddo, .uaddo, .ssubo, .usubo, .smulo, .umulo]
            let (v, c) = f.checked(o[rng.below(6)], pick(t), pick(t))
            add(v); add(c)
        case 12:
            // The usual shape: checked arithmetic that traps, on small values.
            let t: CgType = chance(50) ? .i32 : .i64, k = f.iconst(t, 0xffff)
            let a = f.bin(.and, pick(t), k), b = f.bin(.and, pick(t), k)
            let (v, c) = f.checked(chance(50) ? .saddo : .smulo, a, chance(40) ? f.iconst(t, Int64(rng.below(9000))) : b)
            if chance(50) { add(v) }
            f.trapif(c)
            add(v)
            if chance(40) { subscript_(t) }
        case 13:
            let a = f.wide(pick(.i64), pick(.i64)), b = f.wide(pick(.i64), pick(.i64))
            switch rng.below(5) {
            case 0: let r = f.addWide(a, b); add(r.lo); add(r.hi)
            case 1: let r = f.subWide(a, b); add(r.lo); add(r.hi)
            case 2: let r = f.mulWide(a, b); add(r.lo); add(r.hi)
            case 3:
                let o: [CgOp] = [.uadd128o, .usub128o, .sadd128o, .ssub128o]
                let r = f.checkedWide(o[rng.below(4)], a, b)
                add(r.value.lo); add(r.value.hi); add(r.overflow)
            default: add(f.icmpWide([.eq, .ne, .ult, .sge, .sgt, .ule][rng.below(6)], a, b))
            }
        case 14:
            let t = anyInt(), o: [CgOp] = [.neg, .not, .bswap, .ctlz, .cttz, .ctpop]
            let k = rng.below(t == .i8 ? 2 : 6)
            add(f.un(o[k], pick(t)))
        case 15, 16:
            let from = anyInt(), to = anyInt()
            if from.size < to.size { add(f.conv(chance(50) ? .zext : .sext, pick(from), to: to)) }
            else if from.size > to.size { add(f.conv(.trunc, pick(from), to: to)) }
            else if chance(50) { add(f.conv(.trunc, pick(from), to: .i1)) }
            else { add(f.conv(chance(50) ? .zext : .sext, pick(.i1), to: to)) }
        case 17...20:
            let t = anyInt()
            add(f.icmp([.eq, .ne, .ult, .uge, .ule, .ugt, .slt, .sge, .sle, .sgt][rng.below(10)], pick(t), pick(t)))
        case 21:
            let o: [CgOp] = [.and, .or, .xor]
            add(f.bin(o[rng.below(3)], pick(.i1), pick(.i1)))
        case 22, 23:
            if chance(30) {
                let t = anyInt(), k = interesting(t), one = f.iconst(t, k), far = f.iconst(t, 1 << Int64(t.bits - 1 - rng.below(3)))
                let other = chance(60) ? f.iconst(t, k &+ (chance(50) ? 1 : -1)) : f.iconst(t, 0)
                let pair = chance(70) ? (one, other) : (far, f.iconst(t, 0))
                add(chance(50) ? f.select(pick(.i1), pair.0, pair.1) : f.select(pick(.i1), pair.1, pair.0))
                break
            }
            let t = anyType()
            add(f.select(pick(.i1), pick(t), pick(t)))
        case 24...26:
            let (a, off) = address()
            loadValue(anyType(), a, off)
        case 27, 28:
            let (a, off) = address()
            store(pick(anyType()), a, off)
        case 29:
            // read-modify-write
            let (a, off) = address(), t = anyInt(), o: [CgOp] = [.add, .sub, .and, .or, .xor]
            f.store(f.bin(o[rng.below(5)], f.load(t, a, off), pick(t)), a, off)
        case 30: atomic()
        case 31: add(f.icmp(.ne, f.bin(.and, pick(.i64), f.iconst(.i64, interesting(.i64))), f.iconst(.i64, 0)))
        case 32, 33: bounds()
        case 34: if chance(50) { fields() } else { copies() }
        case 35: if chance(50) { halves() } else { tags() }
        default: if f.noSSE { op() } else { floatOp() }
        }
    }
    /// A small number, maybe below 0, against a length: what array accesses check.
    func bounds() {
        let t: CgType = chance(30) ? .i32 : .i64
        func k(_ v: Int) -> Int32 { f.iconst(t, Int64(v)) }
        var i = f.bin(.and, pick(t), k(7))
        if chance(40) { i = f.bin(.sub, i, k(rng.below(4))) }
        let n = chance(40) ? k(rng.below(9)) : f.bin(.sub, f.bin(.and, pick(t), k(15)), k(rng.below(3) * rng.below(3)))
        let low = f.icmp(chance(80) ? .slt : .sle, i, k(0)), high = f.icmp(chance(80) ? .sge : .ugt, i, n)
        let isIn = chance(40)
        let c = isIn ? f.bin(.and, f.icmp(.sge, i, k(0)), f.icmp(.slt, i, n)) : f.bin(.or, low, high)
        if chance(30) {
            // Out of range: a trap, but not often.
            f.trapif(f.bin(.or, f.icmp(.eq, f.bin(.and, pick(.i64), f.iconst(.i64, 0xfff)), f.iconst(.i64, 77)), f.icmp(.sgt, i, k(7))))
            add(f.icmp(.sge, i, k(8)))
        } else { add(c) }
        if chance(50) { add(f.icmp([.slt, .sge, .sgt, .sle][rng.below(4)], chance(50) ? i : n, k(rng.below(3) - 1))) }
    }
    /// An index checked against a count in memory that isn't negative.
    func subscript_(_ t: CgType) {
        let n = f.bin(.lshr, pick(t), f.iconst(t, Int64(rng.below(t.bits - 1)) + 1)), s = f.slotaddr(f.slot(size: 8, align: 8))
        f.store(n, s)
        if chance(70) { f.fence(.seqcst) }
        let i = chance(70) ? f.bin(.and, pick(t), f.iconst(t, Int64(rng.below(4)))) : pick(t)
        if chance(90) { f.trapif(f.icmp(.slt, i, f.iconst(t, 0))) }
        if chance(20) { add(f.bin(.xor, i, pick(t))) }
        let c = f.load(t, s)
        if chance(80) { f.assumeNonNegative(c) }
        f.trapif(f.icmp(chance(90) ? .sge : .sgt, i, c))
        add(i); add(c)
    }
    /// A value of several fields copied: loads, then stores, or both by turns.
    func copies() {
        var list: [(CgType, Int64)] = [], at: Int64 = 0
        while list.count < 2 + rng.below(9) && at < 56 {
            let t = chance(10) && !f.noSSE ? CgType.f64 : [.i8, .i8, .i16, .i32, .i64, .i64][rng.below(6)]
            at = (at + Int64(t.size) - 1) / Int64(t.size) * Int64(t.size)
            list.append((t, at)); at += Int64(t.size)
        }
        let size = (at + 7) / 8 * 8
        // From where to where: the same object at times, even overlapping
        var from = arena, to = arena, a = Int64(rng.below(20)) * 8, b = a + (chance(80) ? 64 + Int64(rng.below(8)) * 8 : Int64(rng.below(64)))
        if chance(40) {
            from = f.slotaddr(f.slot(size: Int(size), align: 8)); a = 0
            for k in 0..<(size / 8) { f.store(pick(.i64), from, 8 * k) }
        } else if chance(30) { from = f.ptradd(arena, f.bin(.and, pick(.i64), f.iconst(.i64, 15)), scale: 8) }
        if chance(30) {
            to = f.slotaddr(f.slot(size: Int(size), align: 8)); b = 0
            for k in 0..<(size / 8) { f.store(f.iconst(.i64, 0), to, 8 * k) }
        }
        // (What is read must not be padding that was written over.)
        let turns = chance(25), apart = to != arena && from != to || f.values[from].def >= 0 && f.insts[f.values[from].def].op == .slotaddr
        let padded = chance(60) && (!turns || apart)
        func put(_ k: Int, _ v: Int32) {
            let next = k + 1 < list.count ? list[k + 1].1 : size, end = list[k].1 + Int64(list[k].0.size)
            f.store(v, to, b + list[k].1, padding: padded ? Int(next - end) : 0)
        }
        var v: [Int32] = []
        for k in 0..<list.count {
            v.append(f.load(list[k].0, from, a + list[k].1))
            if turns { put(k, v[k]) }
            if chance(4) { f.store(pick(.i16), from, a + Int64(rng.below(Int(size) - 1))) }
        }
        // (Not between stores that may have written padding and what covers it: the function
        // could read it, or trap, and then the arena is compared as it is.)
        if chance(15) && !(turns && padded) { call() }
        if !turns { for k in 0..<list.count { put(k, chance(4) && list[k].0.isInt ? f.iconst(list[k].0, 0) : v[k]) } }
        // What is in the padding now is nobody's business.
        if padded {
            var end: Int64 = 0
            for k in 0...list.count {
                let next = k < list.count ? list[k].1 : size
                while end < next { f.store(f.iconst(.i8, 7), to, b + end); end += 1 }
                if k < list.count { end = next + Int64(list[k].0.size) }
            }
        }
        for k in 0..<list.count where chance(15) && list[k].0.isInt { add(v[k]) }
        for k in 0..<(size / 8) where chance(30) || to != arena { add(f.load(.i64, to, b + 8 * k)) }
    }
    /// Runs of bits of a word, as tagged values keep them: masked, moved and compared.
    func tags() {
        let low = rng.below(62), high = low + 1 + rng.below(64 - low)
        let ones: UInt64 = high - low == 64 ? ~0 : (1 << UInt64(high - low)) - 1, mask = (chance(85) ? ones : rng.next()) << UInt64(low)
        func some() -> UInt64 { chance(30) ? 0 : chance(40) ? mask : rng.next() & mask }
        // Often a word that has this tag, or nearly
        var w = pick(.i64)
        let tag = some()
        if chance(60) { w = f.bin(.or, f.bin(.and, w, f.iconst(.i64, Int64(bitPattern: chance(50) ? ~mask : rng.next()))), f.iconst(.i64, Int64(bitPattern: tag))) }
        let p = f.bin(.and, w, f.iconst(.i64, Int64(bitPattern: mask)))
        switch rng.below(5) {
        case 0: add(p)
        case 1: add(f.bin(.lshr, p, f.iconst(.i64, Int64(chance(70) ? low : rng.below(64)))))
        case 2, 3: add(f.icmp(chance(50) ? .eq : .ne, p, f.iconst(.i64, Int64(bitPattern: tag))))
        default:
            let k = tag &- UInt64(rng.below(2))
            add(f.icmp([.ult, .uge, .ule, .ugt][rng.below(4)], chance(80) ? w : p, f.iconst(.i64, Int64(bitPattern: k))))
        }
        if chance(15) { add(p) }
    }
    /// Numbers below 2^32 in 64 bits, compared with such numbers, and signs turned around.
    func halves() {
        let edge: [Int64] = [0xffff_ffff, 0x8000_0000, 0x7fff_ffff, 0x1_0000_0000, 0xffff_fffe]
        func half() -> Int32 {
            switch rng.below(4) {
            case 0: return f.conv(.zext, pick(.i32), to: .i64)
            case 1: return f.bin(.lshr, pick(.i64), f.iconst(.i64, 32 + Int64(rng.below(20))))
            case 2: let (a, off) = address(); return f.bin(.and, f.load(.i64, a, off), f.iconst(.i64, [0xff, 0xffff, 0xffff_ffff][rng.below(3)]))
            default: return f.bin(.and, pick(.i64), f.iconst(.i64, edge[rng.below(3)]))
            }
        }
        add(f.icmp([.eq, .ne, .ult, .uge, .ule, .ugt, .slt, .sge, .sle, .sgt][rng.below(10)], half(), f.iconst(.i64, chance(70) ? edge[rng.below(5)] : 0)))
        let t = anyInt(), one = f.iconst(t, chance(50) ? 1 : -1), a = f.bin(.sub, f.iconst(t, 0), pick(t))
        add(f.bin(chance(50) ? .add : .sub, chance(50) ? a : f.un(.not, pick(t)), one))
        add(chance(50) ? f.bin(chance(50) ? .add : .sub, pick(t), a) : f.un(.neg, a))
    }
    /// Constants stored next to each other, in any order, with other accesses between them.
    func fields() {
        let inSlot = chance(50), size = 48
        var a = arena, start = Int64(rng.below(64))
        if inSlot {
            a = f.slotaddr(f.slot(size: size, align: 8)); start = 0
            for k in 0..<(size / 8) { f.store(pick(.i64), a, Int64(8 * k)) }
        }
        var list: [(CgType, Int64)] = [], at: Int64 = 0
        while at < Int64(size) - 8 && list.count < 12 {
            let t = !f.noSSE && chance(8) ? CgType.f64 : anyInt()
            if chance(80) { at = (at + Int64(t.size) - 1) / Int64(t.size) * Int64(t.size) }
            list.append((t, at)); at += Int64(t.size)
            if chance(10) { at += 1 }
        }
        if chance(40) { for k in 0..<list.count { list.swapAt(k, rng.below(list.count)) } }
        for (t, o) in list {
            let p = chance(30) ? f.ptradd(a, start + o - 4) : a, off = p == a ? start + o : 4
            if t == .f64 { f.store(f.fconst(chance(50) ? 0.0 : 1.5), p, off) }
            else { f.store(f.iconst(t, chance(65) ? 0 : interesting(t)), p, off) }
            if chance(12) { add(f.load(.i64, a, start + Int64(rng.below(size - 8)))) }
            if chance(8) { f.store(pick(.i32), a, start + Int64(rng.below(size - 8))) }
            if chance(8) { f.store(pick(.i32), f.ptradd(a, f.bin(.and, pick(.i64), f.iconst(.i64, 3)), scale: 8), start) }
            if chance(4) { f.trapif(f.icmp(.eq, f.bin(.and, pick(.i64), f.iconst(.i64, 0xfff)), f.iconst(.i64, 78))) }
        }
        for k in 0..<(size / 8) where chance(50) || inSlot { add(f.load(.i64, a, start + Int64(8 * k))) }
    }
    /// A condition for a branch: often two comparisons.
    func condition() -> Int32 {
        if chance(60) { return pick(.i1) }
        func one() -> Int32 { let t = anyInt(); return f.icmp([.eq, .ne, .ult, .sge, .sgt, .slt][rng.below(6)], pick(t), chance(50) ? f.iconst(t, Int64(rng.below(5) - 1)) : pick(t)) }
        let c = f.bin(chance(50) ? .or : .and, one(), chance(80) ? one() : pick(.i1))
        return chance(30) ? f.bin(chance(50) ? .or : .and, c, one()) : c
    }
    func atomic() {
        let t = anyInt()
        // Aligned: base + 8k.
        let a = f.ptradd(arena, f.bin(.and, pick(.i64), f.iconst(.i64, 31)), scale: 8, 0)
        switch rng.below(5) {
        case 0: add(f.atomicLoad(t, a, .seqcst))
        case 1: f.atomicStore(pick(t), a, chance(50) ? .seqcst : .release)
        case 2:
            let r = f.cmpxchg(a, expected: chance(60) ? f.load(t, a) : pick(t), new: pick(t))
            if chance(50) { add(r.old) }
            add(r.ok)
        default:
            let r = f.atomicRMW(CgRMW(rawValue: UInt8(rng.below(11)))!, a, pick(t))
            if chance(60) { add(r) }
        }
    }
    func floatOp() {
        let t: CgType = chance(70) ? .f64 : .f32
        switch rng.below(12) {
        case 0...3: add(f.bin([.fadd, .fsub, .fmul, .fdiv][rng.below(4)], pick(t), pick(t)))
        case 4: add(f.un([.fneg, .fabs, .fsqrt][rng.below(3)], pick(t)))
        case 5: add(f.bin(.fcopysign, canonical(pick(t)), canonical(pick(t))))
        case 6, 7: add(f.fcmp(CgFCC(rawValue: UInt8(rng.below(14)))!, pick(t), pick(t)))
        case 8: add(t == .f64 ? f.conv(.fpext, pick(.f32), to: .f64) : f.conv(.fptrunc, pick(.f64), to: .f32))
        case 9: add(f.conv(chance(60) ? .sitofp : .uitofp, pick(anyInt()), to: t))
        case 10:
            // Only values in range: the rest is unspecified.
            let v = pick(t), limit = t == .f64 ? f.fconst(1e4) : f.fconst(Float(1e4)), zero = t == .f64 ? f.fconst(0.0) : f.fconst(Float(0))
            let ok = f.fcmp(.olt, f.un(.fabs, v), limit)
            let x = f.select(ok, chance(50) ? f.un(.fabs, v) : v, zero)
            let u = f.select(f.fcmp(.oge, x, zero), x, zero)
            if chance(50) { add(f.conv(.fptosi, x, to: chance(50) ? .i32 : .i64)) } else { add(f.conv(.fptoui, u, to: chance(50) ? .i32 : .i64)) }
        default: add(f.conv(.bitcast, canonical(pick(t)), to: t == .f64 ? .i64 : .i32))
        }
    }

    // MARK: Control flow

    func scoped(_ body: () -> Void) {
        let counts = pool.map { $0.count }
        body()
        for k in 0..<9 { pool[k].removeLast(pool[k].count - counts[k]) }
    }
    func types(_ n: Int) -> [CgType] { (0..<n).map { _ in anyType() } }

    func region(_ depth: Int) {
        for _ in 0..<(1 + rng.below(opt.statements)) {
            if budget <= 0 { return }
            switch rng.below(28) {
            case 27: early()
            case 24 where depth > 0: twoWaysIn(depth)
            case 25 where depth > 0: chain(depth)
            case 26: somewhere()
            case 0 where depth > 0, 1 where depth > 0: ifElse(depth)
            case 2 where depth > 0: loop(depth)
            case 3 where depth > 0: switcher(depth)
            case 4, 5: call()
            case 6 where depth > 0 && opt.coroutines && !f.noSSE: coroutine(depth)
            case 7 where depth > 0 && opt.allocas: alloca(depth)
            case 8: if chance(50) { slot() } else { temporaries(depth) }
            case 9:
                // Rarely true.
                f.trapif(f.icmp(.eq, pick(.i64), f.iconst(.i64, 12345)))
            default: op()
            }
        }
    }
    func ifElse(_ depth: Int) {
        let ts = types(rng.below(4)), a = f.block(), b = f.block(cold: chance(20)), j = f.block()
        let direct = chance(30)
        let ps = ts.map { f.param(j, $0) }
        if direct { f.br(condition(), a, [], j, ts.map { pick($0) }) } else { f.br(condition(), a, [], b, []) }
        f.start(a)
        scoped { region(depth - 1); f.jump(j, ts.map { pick($0) }) }
        if !direct {
            f.start(b)
            scoped { region(depth - 1); f.jump(j, ts.map { pick($0) }) }
        } else {
            f.start(b); f.trap()      // unreachable
        }
        f.start(j)
        for p in ps { add(p) }
    }
    func loop(_ depth: Int) {
        let ts = types(rng.below(5)), head = f.block(), exit = f.block()
        let i = f.param(head, .i32), ps = ts.map { f.param(head, $0) }
        let outTypes = types(rng.below(3)), outs = outTypes.map { f.param(exit, $0) }
        let n = Int64(1 + rng.below(5))
        budget -= 4
        f.jump(head, [f.iconst(.i32, 0)] + ts.map { pick($0) })
        f.start(head)
        scoped {
            add(i)
            for p in ps { add(p) }
            region(depth - 1)
            if chance(30) {
                let go = f.block()
                f.br(pick(.i1), exit, outTypes.map { pick($0) }, go, [])
                f.start(go)
                region(depth - 1)
            }
            let next = f.bin(.add, i, f.iconst(.i32, 1))
            // Permuting the parameters makes cycles of moves.
            let args = chance(40) && ts.count > 1 ? ts.indices.map { k -> Int32 in
                let other = (k + 1) % ts.count
                return ts[other] == ts[k] ? ps[other] : pick(ts[k])
            } : ts.map { pick($0) }
            f.br(f.icmp(.slt, next, f.iconst(.i32, n)), head, [next] + args, exit, outTypes.map { pick($0) })
        }
        f.start(exit)
        for p in outs { add(p) }
    }
    /// A condition that the optimizer can decide, or not.
    func maybeDecided() -> Int32 {
        if chance(35) { return condition() }
        let t = anyInt(), a = Int64(rng.below(2)), cc: CgCC = chance(50) ? .eq : .ne
        if chance(50) { return f.icmp(cc, f.iconst(t, 1), f.iconst(t, a)) }
        // Known from the contents of a slot
        let s = f.slotaddr(f.slot(size: 8, align: 8))
        f.store(f.iconst(t, 1), s)
        return f.icmp(cc, f.load(t, s), f.iconst(t, a))
    }
    /// A loop of two or three blocks that can be entered at each of them; the ways in may be
    /// cut by conditions that are decided.
    func twoWaysIn(_ depth: Int) {
        let n = 2 + rng.below(2), ts = types(rng.below(4)), exit = f.block(), limit = Int64(2 + rng.below(6))
        var heads: [CgBlockID] = [], ps: [[Int32]] = []
        for _ in 0..<n { let b = f.block(); heads.append(b); ps.append([f.param(b, .i32)] + ts.map { f.param(b, $0) }) }
        let outs = ts.map { f.param(exit, $0) }
        budget -= 6
        func enter(_ k: Int) -> [Int32] { [f.iconst(.i32, Int64(rng.below(2)))] + ts.map { pick($0) } }
        // The ways in, in any order, with blocks of their own or without
        var ways = Array(0..<n)
        for k in 0..<n { ways.swapAt(k, rng.below(n)) }
        if chance(30) { ways.append(-1) }
        for (k, w) in ways.enumerated() {
            if k == ways.count - 1 { if w < 0 { f.jump(exit, ts.map { pick($0) }) } else { f.jump(heads[w], enter(w)) }; break }
            let next = f.block(), c = maybeDecided()
            if chance(50) {
                let own = f.block()
                if chance(50) { f.br(c, own, [], next, []) } else { f.br(c, next, [], own, []) }
                f.start(own)
                scoped { if chance(60) { region(depth - 1) }; f.jump(heads[w], enter(w)) }
            } else if chance(50) { f.br(c, heads[w], enter(w), next, []) } else { f.br(c, next, [], heads[w], enter(w)) }
            f.start(next)
        }
        for k in 0..<n {
            f.start(heads[k])
            scoped {
                for p in ps[k] { add(p) }
                store(ps[k][0], arena, Int64(64 + 8 * k))
                if chance(60) { region(depth - 1) } else { op() }
                let i = f.bin(.add, ps[k][0], f.iconst(.i32, 1)), to = heads[(k + 1) % n], args = [i] + ts.map { t in chance(30) && ts.count > 0 ? ps[k][1 + ts.firstIndex(of: t)!] : pick(t) }
                if k > 0 && chance(40) { f.jump(to, args) } else {
                    let more = f.icmp(.slt, i, f.iconst(.i32, limit)), out = ts.map { pick($0) }
                    if chance(50) { f.br(more, to, args, exit, out) } else { f.br(f.bin(.xor, more, f.iconst(.i1, 1)), exit, out, to, args) }
                }
            }
        }
        f.start(exit)
        for p in outs { add(p) }
    }
    /// Comparisons of one value, one after the other, that are also entered in the middle,
    /// where something else is known about the values that they pass on.
    func chain(_ depth: Int) {
        let t: CgType = chance(50) ? .i64 : .i32, x = f.bin(.and, pick(t), f.iconst(t, 7)), w = f.bin(.and, pick(t), f.iconst(t, 3))
        let count = 4 + rng.below(5), end = f.block(), no = f.block(), r = f.param(end, t), z = f.param(end, .i1), j = f.block(), out = f.param(j, t)
        var c: [CgBlockID] = []
        for _ in 0..<count { c.append(f.block()) }
        let isTwo = f.icmp(.eq, w, f.iconst(t, 2)), other = pick(t)
        func way(_ k: Int) {
            let cc = f.icmp(chance(70) ? .eq : .ne, x, f.iconst(t, Int64(k)))
            let args = [chance(70) ? w : other, chance(50) ? isTwo : f.icmp(.ne, w, f.iconst(t, 1))], next = k == count - 1 ? no : c[k + 1]
            if f.insts[f.values[cc].def].aux == CgCC.eq.rawValue { f.br(cc, end, args, next, []) } else { f.br(cc, next, [], end, args) }
        }
        // Two or three ways in, each where w is known to be something else
        let first = f.block(), rest = f.block()
        f.br(chance(70) ? isTwo : f.icmp(.eq, w, f.iconst(t, 2)), first, [], rest, [])
        f.start(first); scoped { if chance(40) { op() }; f.jump(c[0]) }
        f.start(rest)
        if chance(50) {
            let a = f.block(), b = f.block()
            f.br(f.icmp(.eq, w, f.iconst(t, 1)), a, [], b, [])
            f.start(a); f.jump(c[rng.below(count)])
            f.start(b)
        }
        f.br(f.icmp(.eq, w, f.iconst(t, 0)), no, [], c[rng.below(3)], [])
        for k in 0..<count { f.start(c[k]); way(k) }
        f.start(end); f.jump(j, [f.select(z, r, f.bin(.add, r, f.iconst(t, 100)))])
        f.start(no); f.jump(j, [w])
        f.start(j)
        add(out)
    }
    /// Stores through a pointer that may be a slot's address or the arena, or to a place in
    /// the slot that isn't known, with loads and stores through the slot between them.
    func somewhere() {
        let words = 6, s = f.slotaddr(f.slot(size: words * 8, align: 8)), away = f.ptradd(arena, 128 + Int64(8 * rng.below(8)))
        for k in 0..<words { f.store(pick(.i64), s, Int64(8 * k)) }
        var p: Int32
        switch rng.below(4) {
        case 0: p = f.select(pick(.i1), s, away)
        case 1: p = f.ptradd(s, f.bin(.and, pick(.i64), f.iconst(.i64, 1)), scale: 8)
        default:
            let a = f.block(), b = f.block(), j = f.block()
            p = f.param(j, .i64)
            f.br(condition(), a, [], b, [])
            f.start(a); scoped { if chance(30) { op() } else { store(pick(.i64), arena, 72) }; f.jump(j, [s]) }
            f.start(b); scoped { if chance(30) { op() } else { store(pick(.i64), arena, 80) }; f.jump(j, [chance(70) ? away : f.ptradd(s, 8)]) }
            f.start(j)
        }
        if chance(20) { p = f.ptradd(p, 8) }
        let t: CgType = [.i8, .i16, .i32, .i32][rng.below(4)]
        for k in 0..<(2 + rng.below(5)) {
            let through = chance(75) ? p : s
            f.store(chance(70) ? f.iconst(t, Int64(rng.below(9))) : pick(t), through, Int64(k * t.size))
            if chance(50) { add(f.load(chance(50) ? t : .i32, chance(75) ? s : p, Int64(4 * rng.below(4)))) }
        }
        for k in 0..<words where chance(60) { add(f.load(.i64, s, Int64(8 * k))) }
        if chance(50) { add(f.load(.i64, p)) }
    }
    func switcher(_ depth: Int) {
        let t: CgType = [.i8, .i32, .i64][rng.below(3)], n = 1 + rng.below(9)
        let ts = types(rng.below(3)), j = f.block()
        let ps = ts.map { f.param(j, $0) }
        var blocks: [Int32] = [], list: [(Int64, CgBlockID)] = []
        for _ in 0..<(1 + rng.below(4)) { blocks.append(f.block()) }
        let sparse = chance(40)
        for k in 0..<n {
            let c = sparse ? Int64(k * k * 1000003) &* (t == .i64 ? 4096 : 1) : Int64(k + 3)
            if t == .i8 && sparse && k > 0 { continue }
            list.append((c, blocks[rng.below(blocks.count)]))
        }
        var v = pick(t)
        if !sparse { v = f.bin(.and, v, f.iconst(t, 15)) } else if chance(50) && !list.isEmpty {
            v = f.select(pick(.i1), v, f.iconst(t, list[rng.below(list.count)].0))
        }
        f.switch_(v, list, default: blocks[0])
        for b in blocks {
            f.start(b)
            scoped { region(depth - 1); f.jump(j, ts.map { pick($0) }) }
        }
        f.start(j)
        for p in ps { add(p) }
    }
    func slot() {
        let align = [1, 8, 16, 32, 64][rng.below(5)], size = 32 + rng.below(5) * 16
        let s = f.slot(size: size, align: align)
        let a = f.slotaddr(s)
        // Every byte is written before it is read.
        for k in 0..<(size / 8) { f.store(pick(.i64), a, Int64(8 * k)) }
        if align > 1 { add(f.icmp(.eq, f.bin(.and, a, f.iconst(.i64, Int64(align - 1))), f.iconst(.i64, 0))) }
        for _ in 0..<(1 + rng.below(4)) {
            let i = f.bin(.and, pick(.i64), f.iconst(.i64, size > 16 ? 1 : 0))
            if chance(50) { store(pick(anyType()), f.ptradd(a, i, scale: 8), 0) } else { loadValue(anyType(), chance(50) ? a : f.slotaddr(s, 8), 0) }
        }
        if chance(40) { f.store(f.load(.i64, a), arena, 512) }
    }
    /// Temporaries that may share memory: each is written after its slotaddr, and read, or
    /// given to a call, while others come and go.
    func temporaries(_ depth: Int) {
        var open: [(at: Int32, words: Int)] = []
        for _ in 0..<(2 + rng.below(7)) {
            if open.count > 0 && chance(45) {
                let k = rng.below(open.count), t = open[k]
                for w in 0..<t.words where chance(60) || w == 0 { add(f.load(.i64, chance(50) ? t.at : f.ptradd(t.at, Int64(8 * w)), 0)) }
                if chance(60) { open.remove(at: k) }
            } else {
                let words = 1 + rng.below(5), a = f.slotaddr(f.slot(size: words * 8, align: chance(80) ? 8 : 32, temporary: true))
                let from = open.last
                for w in 0..<words {
                    // Some are copies of another one.
                    let v = from != nil && w < from!.words && chance(50) ? f.load(.i64, from!.at, Int64(8 * w)) : pick(.i64)
                    f.store(v, a, Int64(8 * w))
                }
                open.append((a, words))
            }
            if depth > 0 && budget > 0 && chance(25) { let kept = open; scoped { region(depth - 1) }; open = kept }
        }
        for t in open { add(f.load(.i64, t.at, Int64(8 * (t.words - 1)))) }
    }
    func alloca(_ depth: Int) {
        let save = f.stacksave()
        let n = chance(50) ? f.iconst(.i64, 64) : f.ptradd(f.bin(.and, pick(.i64), f.iconst(.i64, 255)), 32)
        let a = f.alloca(n, align: chance(80) ? 16 : 64)
        f.store(pick(.i64), a); f.store(pick(.i64), a, 8); f.store(pick(.i64), a, 16); f.store(pick(.i64), a, 24)
        scoped { region(depth - 1) }
        let v = f.load(.i64, a, 8)
        f.stackrestore(save)
        add(v)
    }

    // MARK: Calls

    func arguments(_ c: Callee) -> [Int32] {
        m.signatures[Int(c.sig)].params.enumerated().map { $0.offset == c.arenaParam ? arena : pick($0.element.type) }
    }
    func call() {
        let usable = f.noSSE ? callees.filter { $0.noSSE } : callees
        if usable.isEmpty { return }
        budget -= 5
        let c = usable[rng.below(usable.count)], sig = m.signatures[Int(c.sig)]
        let args = arguments(c)
        let r = chance(75) ? f.call(c.sym, c.sig, args) : f.call(indirect: f.symaddr(c.sym), c.sig, args)
        let keep = chance(85)
        if keep { add(r, count: sig.results.count) }
        if sig.canThrow {
            let t = r + Int32(sig.results.count)
            if chance(70) {
                let bad = f.block(cold: true), good = f.block()
                f.br(t, bad, [], good, [])
                f.start(bad)
                scoped { op(); f.store(f.conv(.zext, t, to: .i64), arena, 40); f.jump(good) }
                f.start(good)
            } else { add(t) }
        }
    }
    /// Leaves the function in the middle of it, with an error or without, as `throw` and `return` do.
    func early() {
        let sig = f.signature
        if sig.isCoroutine || openCoroutines > 0 { return }
        let go = f.block(cold: chance(50)), on = f.block()
        f.br(condition(), go, [], on, [])
        f.start(go)
        scoped {
            op()
            f.store(pick(.i64), arena, 72)
            f.ret(sig.results.map { pick($0) }, threw: sig.canThrow ? (chance(70) ? f.iconst(.i1, chance(60) ? 1 : 0) : pick(.i1)) : -1)
        }
        f.start(on)
    }
    func coroutine(_ depth: Int) {
        if coroutines.isEmpty { return }
        budget -= 8
        let c = coroutines[rng.below(coroutines.count)], sig = m.signatures[Int(c.sig)]
        let args = arguments(c)
        let r = chance(75) ? f.beginCoroutine(c.sym, c.sig, args) : f.beginCoroutine(indirect: f.symaddr(c.sym), c.sig, args)
        let n = Int32(sig.results.count)
        openCoroutines += 1
        scoped { add(r, count: Int(n)); region(depth - 1) }
        openCoroutines -= 1
        f.endCoroutine(r + n, r + n + 1, c.sig, unwind: chance(30))
    }

    // MARK: Functions

    func symbolAndSignature(_ name: String, coroutine: Bool, noSSE: Bool) -> Callee {
        let sse = f.noSSE
        f.noSSE = noSSE
        defer { f.noSSE = sse }
        let c = !coroutine && !noSSE && chance(20)
        var params = types(rng.below(opt.stackArgs ? 14 : 5)).map { CgParam($0) }
        var results = types(rng.below(c ? 2 : 6)), at = rng.below(params.count + 1)
        if c { results = results.filter { $0 != .v128 }; params = params.filter { $0.type != .v128 }; at = min(at, params.count) }
        params.insert(CgParam(.i64, c || chance(50) ? .plain : .selfContext), at: at)
        while !CgSignature.fits(results, c ? .c : .swallow) { results.removeLast() }
        let s = CgSignature(c ? .c : .swallow, params, results, canThrow: !c && !coroutine && opt.throwsErrors && chance(35), isCoroutine: coroutine)
        let sig = try! m.signature(s)
        return Callee(sym: m.symbol(name, chance(50) ? .internal : .hidden), sig: sig, arenaParam: at, noSSE: noSSE)
    }
    private func open(_ c: Callee) {
        let g = CgFunction(m)
        f = g
        g.begin(symbol: c.sym, sig: c.sig)
        g.noSSE = c.noSSE
        for k in 0..<9 { pool[k].removeAll() }
        arena = g.arg(c.arenaParam)
        for (k, _) in m.signatures[Int(c.sig)].params.enumerated() where k != c.arenaParam { add(g.arg(k)) }
        // An i1 argument is exact, narrow ones are not: nothing to do here.
        budget = 30 + rng.below(opt.statements * 12)
    }
    func body(_ c: Callee) {
        open(c)
        region(opt.depth)
        let sig = m.signatures[Int(c.sig)]
        if !sig.isCoroutine, chance(25), let d = callees.first(where: { $0.noSSE == c.noSSE && same(m.signatures[Int($0.sig)], sig) }) {
            if chance(70) { f.tailcall(d.sym, d.sig, arguments(d)) } else { f.tailcall(indirect: f.symaddr(d.sym), d.sig, arguments(d)) }
        } else if sig.isCoroutine {
            let resume = f.block(), unwind = f.block()
            f.yield(sig.results.map { pick($0) }, resume: resume, unwind: unwind)
            for b in [resume, unwind] {
                f.start(b)
                scoped { region(1); store(pick(.i64), arena, b == resume ? 48 : 56); f.ret() }
            }
        } else {
            f.ret(sig.results.map { pick($0) }, threw: sig.canThrow ? pick(.i1) : -1)
        }
    }
    private func same(_ a: CgSignature, _ b: CgSignature) -> Bool {
        a.results == b.results && a.canThrow == b.canThrow && a.conv == b.conv && !a.isCoroutine
    }

    /// i64 (arena, i64, i64, f64), C convention: mixes everything it knows
    /// into one number.
    func top(_ name: String) -> Callee {
        let sig = try! m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64]))
        let c = Callee(sym: m.symbol(name), sig: sig, arenaParam: 0, noSSE: false)
        open(c)
        budget = 60 + rng.below(opt.statements * 25)
        region(opt.depth)
        var h = f.iconst(.i64, 0x1234_5678)
        for t in [CgType.i1, .i8, .i16, .i32, .i64, .f32, .f64] {
            for v in pool[Int(t.rawValue)].suffix(8) {
                var x = v
                if t.isFloat { x = f.conv(.bitcast, canonical(v), to: t == .f64 ? .i64 : .i32) }
                if f.type(x) != .i64 { x = f.conv(.zext, x, to: .i64) }
                h = f.bin(.add, f.bin(.mul, h, f.iconst(.i64, 0x100_0000_01b3)), x)
            }
        }
        for v in pool[Int(CgType.v128.rawValue)].suffix(3) { f.store(v, arena, 960) }
        f.ret([h])
        return c
    }

    /// Everything a program needs, compiled; returns its entry point.
    func program(_ prefix: String, keep: (CgFunction) -> Void) throws(CgError) -> Callee {
        global = m.symbol("\(prefix)_data", .internal)
        globalBytes = (0..<(Gen.arenaSize + 64)).map { _ in UInt8(truncatingIfNeeded: rng.next()) }
        try m.define(CgData(symbol: global, bytes: globalBytes, align: 16))
        for k in 0..<opt.functions {
            let co = opt.coroutines && k % 3 == 1, noSSE = !co && chance(15)
            let c = symbolAndSignature("\(prefix)_f\(k)", coroutine: co, noSSE: noSSE)
            body(c)
            try m.compile(f)
            keep(f)
            if co { coroutines.append(c) } else { callees.append(c) }
        }
        let c = top("\(prefix)_top")
        try m.compile(f)
        keep(f)
        return c
    }
}
