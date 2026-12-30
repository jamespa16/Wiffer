// The reference: runs the IR itself, one instruction at a time, written for
// obviousness and sharing nothing with the back end but the IR.
// Values are kept zero-extended at exactly their type's width.

struct EvValue: Equatable { var lo: UInt64 = 0; var hi: UInt64 = 0 }

enum EvStop: Equatable {
    case none, trap, tooLong
    case error(String)
}

final class EvFrame {
    let f: CgFunction
    var vals: [EvValue]
    var pc = 0
    var slots: [UInt64] = []
    var sp: UInt64 = 0
    init(_ f: CgFunction) { self.f = f; vals = [EvValue](repeating: EvValue(), count: f.values.count) }
}

enum EvOutcome {
    case returned([EvValue], Bool)
    case yielded([EvValue])
    case stopped
}

final class Evaluator {
    var functions: [Int32: CgFunction] = [:]
    var symbolAddress: [Int32: UInt64] = [:]
    var functionAt: [UInt64: Int32] = [:]
    /// Routines outside the IR, by symbol.
    var externals: [Int32: (Evaluator, [EvValue]) -> [EvValue]] = [:]
    let base: UInt64 = 0x10_0000
    let mem: UnsafeMutableRawPointer
    let size: Int
    var sp: UInt64
    var stop = EvStop.none
    /// Writes at or above this address are recorded as (address, size, value, where).
    var traceFrom: UInt64 = 0, traceTo: UInt64 = 0
    var trace: [(UInt64, Int, UInt64, Int32, Int)] = []
    private var current: (Int32, Int) = (0, 0)
    var steps = 0, limit = 2_000_000
    /// A claim of the optimizer that turned out wrong, and how many were looked at.
    var broken: String? = nil, claims = 0
    private var coroutines: [EvFrame] = []

    init(size: Int) {
        self.size = size
        mem = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 4096)
        mem.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        sp = base + UInt64(size)
    }
    deinit { mem.deallocate() }

    func fail(_ s: String) { if stop == .none { stop = .error(s) } }
    func read(_ a: UInt64, _ n: Int) -> UInt64 {
        if a < base || a &+ UInt64(n) > base + UInt64(size) || a > UInt64(1) << 60 { fail("evaluator: bad address \(hex64(a))"); return 0 }
        var v: UInt64 = 0
        for k in 0..<n { v |= UInt64((mem + Int(a - base) + k).load(as: UInt8.self)) << UInt64(8 * k) }
        return v
    }
    func write(_ a: UInt64, _ n: Int, _ v: UInt64) {
        if a < base || a &+ UInt64(n) > base + UInt64(size) || a > UInt64(1) << 60 { fail("evaluator: bad address \(hex64(a))"); return }
        if a >= traceFrom && a < traceTo { trace.append((a - traceFrom, n, v & (n == 8 ? ~0 : (1 << UInt64(8 * n)) - 1), current.0, current.1)) }
        for k in 0..<n { (mem + Int(a - base) + k).storeBytes(of: UInt8(truncatingIfNeeded: v >> UInt64(8 * k)), as: UInt8.self) }
    }

    /// Run a function from its start.
    func run(_ sym: Int32, _ args: [EvValue], depth: Int = 0) -> EvOutcome {
        guard let f = functions[sym] else {
            if let e = externals[sym] { return .returned(e(self, args), false) }
            fail("evaluator: call to an unknown symbol"); return .stopped
        }
        let fr = EvFrame(f)
        fr.sp = sp
        for (i, a) in args.enumerated() { fr.vals[i] = a }
        for s in 0..<f.slots.count {
            let x = f.slots[s]
            sp = (sp - UInt64(x.size)) & ~UInt64(max(x.align, 16) - 1)
            fr.slots.append(sp)
        }
        fr.pc = Int(f.blocks[0].first)
        let o = resume(fr, depth)
        if case .yielded = o { return o }
        sp = fr.sp
        return o
    }

    static func mask(_ t: CgType) -> UInt64 {
        switch t {
        case .i1: return 1
        case .i8: return 0xff
        case .i16: return 0xffff
        case .i32, .f32: return 0xffff_ffff
        default: return ~0
        }
    }
    static func sext(_ v: UInt64, _ t: CgType) -> Int64 {
        switch t {
        case .i1: return v & 1 != 0 ? -1 : 0
        case .i8: return Int64(Int8(truncatingIfNeeded: v))
        case .i16: return Int64(Int16(truncatingIfNeeded: v))
        case .i32: return Int64(Int32(truncatingIfNeeded: v))
        default: return Int64(bitPattern: v)
        }
    }

    private func enter(_ fr: EvFrame, _ b: Int32, _ args: [EvValue]) {
        let blk = fr.f.blocks[b]
        for (i, a) in args.enumerated() { fr.vals[Int(blk.paramStart) + i] = a }
        fr.pc = Int(blk.first)
    }

    /// The optimizer says that this sum doesn't overflow (ranges.swift): `r` and `u` are what
    /// it comes to. If it does, only a trap may follow, with no effect before it.
    private func claim(_ i: CgInst, _ r: (partialValue: Int64, overflow: Bool), _ u: (partialValue: UInt64, overflow: Bool), _ t: CgType, _ m: UInt64) {
        claims += 1
        let isOut = r.overflow || Evaluator.sext(UInt64(bitPattern: r.partialValue), t) != r.partialValue, isOutPlain = u.overflow || u.partialValue & ~m != 0
        if i.aux & 1 != 0 && isOut || i.aux & 2 != 0 && isOutPlain { if broken == nil { broken = "a sum that can't overflow does, in \(current.0) at \(current.1)" } }
    }
    private func resume(_ fr: EvFrame, _ depth: Int) -> EvOutcome {
        let f = fr.f
        if depth > 200 { fail("evaluator: too deep"); return .stopped }
        while stop == .none {
            steps += 1
            if steps > limit { stop = .tooLong; break }
            let i = f.insts[fr.pc]
            current = (f.symbol, fr.pc)
            fr.pc += 1
            let t = i.type, m = Evaluator.mask(t)
            func v(_ x: Int32) -> UInt64 { fr.vals[Int(x)].lo }
            func set(_ x: UInt64, _ k: Int32 = 0) { fr.vals[Int(i.result + k)] = EvValue(lo: x & Evaluator.mask(f.values[i.result + k].type)) }
            func sx(_ x: Int32) -> Int64 { Evaluator.sext(v(x), f.values[x].type) }
            func dbl(_ x: Int32) -> Double { Double(bitPattern: v(x)) }
            func flt(_ x: Int32) -> Float { Float(bitPattern: UInt32(truncatingIfNeeded: v(x))) }
            func list(_ at: Int32, _ n: Int32) -> [EvValue] { (0..<Int(n)).map { fr.vals[Int(f.pool[Int(at) + $0])] } }
            func deliver(_ o: EvOutcome, _ sig: CgSignature) {
                if case .returned(let r, let threw) = o {
                    for (k, x) in r.enumerated() { fr.vals[Int(i.result) + k] = x }
                    if sig.canThrow { fr.vals[Int(i.result) + sig.results.count] = EvValue(lo: threw ? 1 : 0) }
                }
            }
            let bits = UInt64(t.bits)
            if broken != nil && i.op != .trapif && i.op != .trap && (i.resultCount == 0 || CgSelector.hasEffect(i)) && !(i.op == .jump || i.op == .br) { fail("evaluator: \(broken!)"); break }
            switch i.op {
            case .iconst, .fconst: set(UInt64(bitPattern: i.imm))
            case .vzero: fr.vals[Int(i.result)] = EvValue()
            case .symaddr, .symabs: set((symbolAddress[i.sym] ?? 0) &+ UInt64(bitPattern: i.imm))
            case .slotaddr: set(fr.slots[Int(i.a)] &+ UInt64(bitPattern: i.imm))
            case .add: set(v(i.a) &+ v(i.b)); if i.aux != 0 { claim(i, sx(i.a).addingReportingOverflow(sx(i.b)), v(i.a).addingReportingOverflow(v(i.b)), t, m) }
            case .sub: set(v(i.a) &- v(i.b)); if i.aux != 0 { claim(i, sx(i.a).subtractingReportingOverflow(sx(i.b)), v(i.a).subtractingReportingOverflow(v(i.b)), t, m) }
            case .mul: set(v(i.a) &* v(i.b)); if i.aux != 0 { claim(i, sx(i.a).multipliedReportingOverflow(by: sx(i.b)), v(i.a).multipliedReportingOverflow(by: v(i.b)), t, m) }
            case .and, .or, .xor:
                let a = fr.vals[Int(i.a)], b = fr.vals[Int(i.b)]
                let r = i.op == .and ? EvValue(lo: a.lo & b.lo, hi: a.hi & b.hi) : i.op == .or ? EvValue(lo: a.lo | b.lo, hi: a.hi | b.hi)
                    : EvValue(lo: a.lo ^ b.lo, hi: a.hi ^ b.hi)
                fr.vals[Int(i.result)] = r
            case .shl, .lshr, .ashr:
                var c = v(i.b)
                if bits >= 32 { c %= bits } else if c >= bits { fail("evaluator: shift count"); break }
                set(i.op == .shl ? v(i.a) << c : i.op == .lshr ? v(i.a) >> c : UInt64(bitPattern: sx(i.a) >> Int64(c)))
            case .sdiv, .srem:
                let a = sx(i.a), b = sx(i.b)
                if b == 0 || (b == -1 && a == Evaluator.sext(1 << (bits - 1), t) && bits >= 32) { stop = .trap; break }
                set(UInt64(bitPattern: i.op == .sdiv ? a / b : a % b))
            case .udiv, .urem:
                if v(i.b) == 0 { stop = .trap; break }
                set(i.op == .udiv ? v(i.a) / v(i.b) : v(i.a) % v(i.b))
            case .umulhi: set(t == .i64 ? v(i.a).multipliedFullWidth(by: v(i.b)).high : (v(i.a) * v(i.b)) >> bits)
            case .smulhi: set(t == .i64 ? UInt64(bitPattern: sx(i.a).multipliedFullWidth(by: sx(i.b)).high) : UInt64(bitPattern: (sx(i.a) * sx(i.b)) >> Int64(bits)))
            case .umulwide: let p = v(i.a).multipliedFullWidth(by: v(i.b)); set(p.low); set(p.high, 1)
            case .smulwide: let p = sx(i.a).multipliedFullWidth(by: sx(i.b)); set(p.low); set(UInt64(bitPattern: p.high), 1)
            case .udivwide:
                if v(i.b) >= v(i.c) { stop = .trap; break }
                let r = v(i.c).dividingFullWidth((v(i.b), v(i.a)))
                set(r.quotient); set(r.remainder, 1)
            case .rotl: let c = v(i.b) % bits; set(c == 0 ? v(i.a) : v(i.a) << c | v(i.a) >> (bits - c))
            case .fshl: let c = v(i.c) % bits; set(c == 0 ? v(i.a) : v(i.a) << c | v(i.b) >> (bits - c))
            case .fshr: let c = v(i.c) % bits; set(c == 0 ? v(i.b) : v(i.b) >> c | v(i.a) << (bits - c))
            case .saddo, .ssubo, .smulo:
                let a = sx(i.a), b = sx(i.b)
                let r: (partialValue: Int64, overflow: Bool) = i.op == .saddo ? a.addingReportingOverflow(b) : i.op == .ssubo ? a.subtractingReportingOverflow(b) : a.multipliedReportingOverflow(by: b)
                set(UInt64(bitPattern: r.partialValue))
                set(r.overflow || Evaluator.sext(UInt64(bitPattern: r.partialValue), t) != r.partialValue ? 1 : 0, 1)
            case .uaddo, .usubo, .umulo:
                let a = v(i.a), b = v(i.b)
                let r = i.op == .uaddo ? a.addingReportingOverflow(b) : i.op == .usubo ? a.subtractingReportingOverflow(b) : a.multipliedReportingOverflow(by: b)
                set(r.partialValue)
                set(r.overflow || r.partialValue & ~m != 0 ? 1 : 0, 1)
            case .add128, .sub128, .uadd128o, .usub128o, .sadd128o, .ssub128o:
                let a = UInt128(v(i.b)) << 64 | UInt128(v(i.a)), b = UInt128(v(i.d)) << 64 | UInt128(v(i.c))
                let add = i.op == .add128 || i.op == .uadd128o || i.op == .sadd128o
                let u = add ? a.addingReportingOverflow(b) : a.subtractingReportingOverflow(b)
                let s = add ? Int128(bitPattern: a).addingReportingOverflow(Int128(bitPattern: b)) : Int128(bitPattern: a).subtractingReportingOverflow(Int128(bitPattern: b))
                set(UInt64(truncatingIfNeeded: u.partialValue)); set(UInt64(truncatingIfNeeded: u.partialValue >> 64), 1)
                if i.resultCount > 2 { set((i.op == .sadd128o || i.op == .ssub128o ? s.overflow : u.overflow) ? 1 : 0, 2) }
            case .neg: set(0 &- v(i.a))
            case .not: set(~v(i.a))
            case .bswap:
                var r: UInt64 = 0
                for k in 0..<UInt64(t.size) { r |= (v(i.a) >> (8 * k) & 0xff) << (8 * (UInt64(t.size) - 1 - k)) }
                set(r)
            case .ctlz: var n: UInt64 = 0; while n < bits && v(i.a) >> (bits - 1 - n) & 1 == 0 { n += 1 }; set(n)
            case .cttz: var n: UInt64 = 0; while n < bits && v(i.a) >> n & 1 == 0 { n += 1 }; set(n)
            case .ctpop: set(UInt64(v(i.a).nonzeroBitCount))
            case .zext, .trunc, .bitcast: set(v(i.a))
            case .sext: set(UInt64(bitPattern: sx(i.a)))
            case .sitofp: set(t == .f64 ? Double(sx(i.a)).bitPattern : UInt64(Float(sx(i.a)).bitPattern))
            case .uitofp: set(t == .f64 ? Double(v(i.a)).bitPattern : UInt64(Float(v(i.a)).bitPattern))
            case .fptosi, .fptoui:
                let x = f.values[i.a].type == .f64 ? dbl(i.a) : Double(flt(i.a))
                let r = x.rounded(.towardZero)
                // Out of range: whatever x86 does, which only the builder's
                // own expansions rely on.
                if i.op == .fptosi && t == .i64 { set(r >= -9223372036854775808.0 && r < 9223372036854775808.0 ? UInt64(bitPattern: Int64(r)) : 1 << 63) }
                else if i.op == .fptosi { set(r >= -2147483648.0 && r < 2147483648.0 ? UInt64(bitPattern: Int64(r)) : 0x8000_0000) }
                else { set(r >= 0 && r < 4294967296.0 ? UInt64(r) : 0) }
            case .fpext: set(Double(flt(i.a)).bitPattern)
            case .fptrunc: set(UInt64(Float(dbl(i.a)).bitPattern))
            case .icmp:
                let a = v(i.a), b = v(i.b), p = Evaluator.sext(a, t), q = Evaluator.sext(b, t)
                let r: Bool
                switch CgCC(rawValue: i.aux)! {
                case .eq: r = a == b
                case .ne: r = a != b
                case .ult: r = a < b
                case .ule: r = a <= b
                case .ugt: r = a > b
                case .uge: r = a >= b
                case .slt: r = p < q
                case .sle: r = p <= q
                case .sgt: r = p > q
                case .sge: r = p >= q
                }
                set(r ? 1 : 0)
            case .fcmp:
                let x = t == .f64 ? dbl(i.a) : Double(flt(i.a)), y = t == .f64 ? dbl(i.b) : Double(flt(i.b))
                let u = x.isNaN || y.isNaN, r: Bool
                switch CgFCC(rawValue: i.aux)! {
                case .oeq: r = !u && x == y
                case .ogt: r = !u && x > y
                case .oge: r = !u && x >= y
                case .olt: r = !u && x < y
                case .ole: r = !u && x <= y
                case .one: r = !u && x != y
                case .ord: r = !u
                case .uno: r = u
                case .ueq: r = u || x == y
                case .ugt: r = u || x > y
                case .uge: r = u || x >= y
                case .ult: r = u || x < y
                case .ule: r = u || x <= y
                case .une: r = u || x != y
                }
                set(r ? 1 : 0)
            case .select: fr.vals[Int(i.result)] = fr.vals[Int(v(i.a) != 0 ? i.b : i.c)]
            case .fadd: set(t == .f64 ? (dbl(i.a) + dbl(i.b)).bitPattern : UInt64((flt(i.a) + flt(i.b)).bitPattern))
            case .fsub: set(t == .f64 ? (dbl(i.a) - dbl(i.b)).bitPattern : UInt64((flt(i.a) - flt(i.b)).bitPattern))
            case .fmul: set(t == .f64 ? (dbl(i.a) * dbl(i.b)).bitPattern : UInt64((flt(i.a) * flt(i.b)).bitPattern))
            case .fdiv: set(t == .f64 ? (dbl(i.a) / dbl(i.b)).bitPattern : UInt64((flt(i.a) / flt(i.b)).bitPattern))
            case .fsqrt: set(t == .f64 ? dbl(i.a).squareRoot().bitPattern : UInt64(flt(i.a).squareRoot().bitPattern))
            case .fneg: set(v(i.a) ^ 1 << (bits - 1))
            case .fabs: set(v(i.a) & ~(1 << (bits - 1)))
            case .fcopysign: set(v(i.a) & ~(1 << (bits - 1)) | v(i.b) & 1 << (bits - 1))
            case .fround:
                let rule: FloatingPointRoundingRule = i.aux == 0 ? .toNearestOrEven : i.aux == 1 ? .down : i.aux == 2 ? .up : .towardZero
                set(t == .f64 ? dbl(i.a).rounded(rule).bitPattern : UInt64(flt(i.a).rounded(rule).bitPattern))
            case .load, .atomicload:
                let a = v(i.a) &+ UInt64(bitPattern: i.imm)
                if t == .v128 { fr.vals[Int(i.result)] = EvValue(lo: read(a, 8), hi: read(a + 8, 8)) } else { set(read(a, t.size)) }
            case .store, .atomicstore:
                let a = v(i.a) &+ UInt64(bitPattern: i.imm)
                write(a, min(t.size, 8), v(i.b))
                if t == .v128 { write(a + 8, 8, fr.vals[Int(i.b)].hi) }
            case .fill:
                var a = v(i.a), left = v(i.c)
                while left > 0 && stop == .none { write(a, t.size, v(i.b)); a &+= UInt64(t.size); left -= 1 }
            case .lea: set(v(i.a) &+ (i.b >= 0 ? v(i.b) &* UInt64(i.aux) : 0) &+ UInt64(bitPattern: i.imm))
            case .atomicrmw:
                let old = read(v(i.a), t.size), x = v(i.b)
                let p = Evaluator.sext(old, t), q = Evaluator.sext(x, t)
                let new: UInt64
                switch CgRMW(rawValue: UInt8(i.imm))! {
                case .add: new = old &+ x
                case .sub: new = old &- x
                case .and: new = old & x
                case .or: new = old | x
                case .xor: new = old ^ x
                case .xchg: new = x
                case .nand: new = ~(old & x)
                case .smax: new = p > q ? old : x
                case .smin: new = p < q ? old : x
                case .umax: new = old > x ? old : x
                case .umin: new = old < x ? old : x
                }
                write(v(i.a), t.size, new & m)
                set(old)
            case .cmpxchg:
                let old = read(v(i.a), t.size)
                if old == v(i.b) { write(v(i.a), t.size, v(i.c)) }
                set(old); set(old == v(i.b) ? 1 : 0, 1)
            case .fence, .barrier: break
            case .alloca: sp = (sp - v(i.a)) & ~UInt64(i.imm - 1); set(sp)
            case .stacksave: set(sp)
            case .stackrestore: sp = v(i.a)
            case .call, .callind:
                let sym = i.op == .call ? i.sym : functionAt[v(i.a)] ?? -1
                let o = run(sym, list(i.poolStart, i.poolCount), depth: depth + 1)
                if case .yielded = o { fail("evaluator: a plain call yielded"); break }
                deliver(o, f.module.signatures[Int(i.b)])
            case .cobegin, .cobeginind:
                let sym = i.op == .cobegin ? i.sym : functionAt[v(i.a)] ?? -1
                guard let g = functions[sym] else { fail("evaluator: unknown coroutine"); break }
                let c = EvFrame(g)
                c.sp = sp
                for (k, a) in list(i.poolStart, i.poolCount).enumerated() { c.vals[k] = a }
                for s in 0..<g.slots.count { sp = (sp - UInt64(g.slots[s].size)) & ~UInt64(max(g.slots[s].align, 16) - 1); c.slots.append(sp) }
                c.pc = Int(g.blocks[0].first)
                guard case .yielded(let r) = resume(c, depth + 1) else { if stop == .none { fail("evaluator: coroutine did not yield") }; break }
                for (k, x) in r.enumerated() { fr.vals[Int(i.result) + k] = x }
                coroutines.append(c)
                set(UInt64(coroutines.count), Int32(r.count)); set(7, Int32(r.count) + 1)
            case .coend:
                guard v(i.a) == UInt64(coroutines.count), let c = coroutines.popLast() else { fail("evaluator: coroutine ends out of order"); break }
                let y = c.f.insts[c.pc - 1]
                enter(c, i.imm != 0 ? y.c : y.b, [])
                guard case .returned = resume(c, depth + 1) else { if stop == .none { fail("evaluator: second yield") }; break }
                sp = c.sp
            case .machine: fail("evaluator: machine operation")
            case .trapif: if v(i.a) != 0 { stop = .trap }
            case .trap: stop = .trap
            case .jump: enter(fr, f.pool[i.poolStart], list(i.poolStart + 2, f.pool[i.poolStart + 1]))
            case .br:
                let n = f.pool[i.poolStart + 1], e = i.poolStart + 2 + n
                if v(i.a) != 0 { enter(fr, f.pool[i.poolStart], list(i.poolStart + 2, n)) } else { enter(fr, f.pool[e], list(e + 2, f.pool[e + 1])) }
            case .switch_:
                var to = f.pool[i.poolStart]
                for k in 0..<Int(f.pool[i.poolStart + 1]) where UInt64(bitPattern: f.cases[Int(i.imm) + k]) & m == v(i.a) { to = f.pool[Int(i.poolStart) + 2 + k]; break }
                enter(fr, to, [])
            case .ret: return .returned(list(i.poolStart, i.poolCount), i.a >= 0 && v(i.a) != 0)
            case .yield: return .yielded(list(i.poolStart, i.poolCount))
            case .tailcall, .tailcallind:
                let sym = i.op == .tailcall ? i.sym : functionAt[v(i.a)] ?? -1
                return run(sym, list(i.poolStart, i.poolCount), depth: depth + 1)
            }
        }
        return .stopped
    }
}
