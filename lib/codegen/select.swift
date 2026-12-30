// lib/codegen: instruction selection.
//
// Blocks are visited after everything they reach, and each block from its
// end to its start, so every use is seen before its definition. That gives
// tree patterns and dead code elimination for free: a value gets a virtual
// register only when some instruction asks for one (`reg`), and an
// instruction whose results nobody asked for is not emitted. Folding is
// asking for the operands of a definition instead of its result.
//
// - Constants, symbol and slot addresses never get a definition: their
//   virtual registers are marked `remat` and the allocator makes them where
//   they are needed.
// - trunc is no instruction (bits above a value's width are unspecified),
//   and neither is a zext whose source is known to be zero above its width.
// - A load is folded into its only user if both are in one block with no
//   memory effect between them (`color` counts effects).
// - Flags: a comparison is redone for each branch, select or trap that uses
//   it. A checked operation, a cmpxchg or a throwing call moves down to the
//   branch or trap that reads its flag, if nothing in between needs its
//   other result.

/// An address being matched: IR values, resolved to registers at the end.
struct CgAddr {
    var kind = CgMemKind.reg
    var base: Int32 = -1, index: Int32 = -1
    var scale: UInt8 = 0
    var disp: Int32 = 0
    var ref: Int32 = -1
    /// An index that is already a virtual register (a big constant offset).
    var indexVReg: Int32 = -1
}

struct CgCond {
    var cc: UInt8
    /// A second condition, 255 none.
    var second: UInt8 = 255
    /// With a second one: true if both must hold, false if either.
    var both = false
    var inverted: CgCond {
        second == 255 ? CgCond(cc: cc ^ 1) : CgCond(cc: cc ^ 1, second: second ^ 1, both: !both)
    }
}

private struct CgTempBlock {
    var revStart: Int32 = 0, revEnd: Int32 = 0
    var succStart: Int32 = 0, succCount: Int32 = 0
    var argStart: Int32 = 0, argCount: Int32 = 0
    var depth: Int32 = 0
    var cold = false
    var edgeStart: Int32 = 0, edgeEnd: Int32 = 0
}

final class CgSelector {
    private unowned(unsafe) let module: CgModule
    private let m: CgMIR
    private let cfg = CgCFG()
    private var f: CgFunction
    private var features = CgFeatures()

    private let vregOf = CgVec<Int32>(capacity: 1024)
    private let uses = CgVec<Int32>(capacity: 1024)
    private let color = CgVec<Int32>(capacity: 1024)
    private let sunk = CgVec<Bool>(capacity: 1024)

    private let ops = CgVec<CgOperand>(capacity: 2048)
    private let seq = CgVec<CgMInst>()
    private let rev = CgVec<CgMInst>(capacity: 1024)
    private var cur = CgMInst(.head)

    private let temp = CgVec<CgTempBlock>()
    private let tempSuccs = CgVec<Int32>()
    private let tempArgs = CgVec<Int32>()
    private let layout = CgVec<Int32>(), layoutIndex = CgVec<Int32>()
    private let edgeOf = CgVec<Int32>()          // switch target -> edge block
    private let constKeys = CgVec<Int32>()       // small constant cache

    private var blockFirst: Int32 = 0, blockEnd: Int32 = 0
    private var curBlock: Int32 = 0
    private var curInst: Int32 = 0
    private var curColor: Int32 = 0

    init(_ module: CgModule, _ mir: CgMIR, _ f: CgFunction) { self.module = module; m = mir; self.f = f }

    // MARK: Driver

    func select(_ function: CgFunction) throws(CgError) {
        f = function
        features = module.options.features
        m.reset()
        cfg.build(f, layout: true)
        let nb = f.blocks.count
        vregOf.fill(-1, f.values.count)
        uses.fill(0, f.values.count)
        color.fill(0, f.insts.count)
        sunk.fill(false, f.insts.count)
        ops.removeAll(); rev.removeAll(); temp.removeAll(); tempSuccs.removeAll(); tempArgs.removeAll()
        edgeOf.fill(-1, nb)
        constKeys.fill(-1, 64)
        temp.fill(CgTempBlock(), nb)
        m.isCoroutine = f.signature.isCoroutine
        m.dynamicStack = m.isCoroutine
        for k in 0..<cfg.order.count {
            let b = f.blocks[cfg.order[k]]
            var c: Int32 = 0
            for i in b.first..<(b.first + b.count) {
                let x = f.insts[i]
                color[i] = c
                if CgSelector.hasEffect(x) { c += 1 }
                f.forEachUse(x) { uses[$0] += 1 }
                switch x.op {
                case .alloca, .stackrestore, .cobegin, .cobeginind, .coend, .yield: m.dynamicStack = true
                default: break
                }
            }
        }
        for k in stride(from: cfg.order.count - 1, through: 0, by: -1) { try block(cfg.order[k]) }
        finish()
    }

    /// Things loads must not move across (a volatile load included).
    static func hasEffect(_ x: CgInst) -> Bool {
        switch x.op {
        case .store, .fill, .atomicload, .atomicstore, .atomicrmw, .cmpxchg, .fence, .barrier, .call, .callind, .cobegin,
             .cobeginind, .coend, .machine, .alloca, .stackrestore, .stacksave: return true
        case .load: return x.volatile
        default: return false
        }
    }
    /// Emitted even if no result is wanted.
    private static func mustEmit(_ x: CgInst) -> Bool {
        if x.op.isTerminator || x.op == .trapif { return true }
        return x.op != .stacksave && hasEffect(x)
    }

    private func block(_ b: Int32) throws(CgError) {
        let blk = f.blocks[b]
        curBlock = b
        blockFirst = blk.first; blockEnd = blk.first + blk.count
        temp[b].revStart = Int32(rev.count)
        temp[b].edgeStart = Int32(temp.count)
        temp[b].depth = cfg.loopDepth[b]
        temp[b].cold = cfg.cold[b] && b != 0
        for i in stride(from: blockEnd - 1, through: blockFirst, by: -1) {
            if sunk[i] { continue }
            let x = f.insts[i]
            if !CgSelector.mustEmit(x) {
                var wanted = false
                for k in 0..<Int32(x.resultCount) where vregOf[x.result + k] >= 0 { wanted = true }
                if !wanted { continue }
            }
            curInst = i
            curColor = color[i]
            seq.removeAll()
            try lower(x)
            for k in stride(from: seq.count - 1, through: 0, by: -1) { rev.append(seq[k]) }
        }
        if b == 0 { entry() }
        temp[b].revEnd = Int32(rev.count)
        temp[b].edgeEnd = Int32(temp.count)
    }

    /// The function's parameters.
    private func entry() {
        seq.removeAll()
        let sig = f.signature
        begin(CgMInst(.entry))
        var any = false
        for (k, l) in sig.argLocs.enumerated() where l.reg >= 0 {
            let v = vregOf[f.arg(k)]
            if v < 0 { continue }
            o(.defFixed, v, Int(l.reg))
            if sig.params[k].kind == .selfContext && !m.isCoroutine { m.selfVReg = v }
            any = true
        }
        if any { end() }
        for (k, l) in sig.argLocs.enumerated() where l.reg < 0 {
            let v = vregOf[f.arg(k)]
            if v < 0 { continue }
            let a = CgAddr(kind: .inArg, disp: l.offset)
            if sig.params[k].kind == .byval {
                begin(CgMInst(.lea, size: 8)); o(.def, v); mem(a); end()
            } else {
                loadInto(v, sig.params[k].type, a)
            }
        }
        for k in stride(from: seq.count - 1, through: 0, by: -1) { rev.append(seq[k]) }
    }

    /// Put the blocks in order and copy the instructions, now forwards.
    private func finish() {
        layout.removeAll()
        for hot in 0..<2 {
            for k in 0..<cfg.order.count {
                let b = cfg.order[k]
                if (hot == 0) != temp[b].cold { layout.append(b) }
                for e in temp[b].edgeStart..<temp[b].edgeEnd where (hot == 0) != temp[e].cold { layout.append(e) }
            }
        }
        layoutIndex.fill(-1, temp.count)
        for k in 0..<layout.count { layoutIndex[layout[k]] = Int32(k) }
        for k in 0..<layout.count {
            let id = layout[k], t = temp[id]
            var x = CgMBlock()
            x.first = Int32(m.insts.count)
            x.depth = t.depth; x.cold = t.cold
            x.ir = Int(id) < f.blocks.count ? id : -1
            m.paramStart.append(Int32(m.params.count))
            if x.ir > 0 {
                let ib = f.blocks[id]
                for p in ib.paramStart..<(ib.paramStart + ib.paramCount) where vregOf[p] >= 0 { m.params.append(vregOf[p]) }
            }
            m.insts.append(CgMInst(.head))
            for r in stride(from: t.revEnd - 1, through: t.revStart, by: -1) {
                var i = rev[r]
                let at = Int32(m.operands.count)
                m.operands.append(ops.base + Int(i.opStart), Int(i.opCount))
                i.opStart = at
                if i.op == .jcc || i.op == .jmp { i.imm = Int64(layoutIndex[Int(i.imm)]) }
                m.insts.append(i)
            }
            if x.ir < 0 { m.insts.append(CgMInst(.jmp, imm: Int64(layoutIndex[tempSuccs[t.succStart]]))) }
            x.count = Int32(m.insts.count) - x.first
            x.succStart = Int32(m.succs.count)
            for s in t.succStart..<(t.succStart + t.succCount) { m.succs.append(layoutIndex[tempSuccs[s]]) }
            x.succCount = t.succCount
            x.argStart = Int32(m.edgeArgs.count)
            for a in 0..<t.argCount { m.edgeArgs.append(tempArgs[t.argStart + a]) }
            x.argCount = t.argCount
            m.blocks.append(x)
        }
        m.paramStart.append(Int32(m.params.count))
        for k in 0..<m.switchCases.count { m.switchCases[k].target = layoutIndex[m.switchCases[k].target] }
        for k in 0..<m.switches.count { m.switches[k].defaultTarget = layoutIndex[m.switches[k].defaultTarget] }
        m.buildPreds()
        for b in 0..<m.blocks.count {
            let x = m.blocks[b]
            for p in x.predStart..<(x.predStart + x.predCount) where m.preds[p] >= Int32(b) {
                m.blocks[b].loopEnd = max(m.blocks[b].loopEnd, m.preds[p])
            }
        }
    }

    // MARK: Building instructions

    @inline(__always) private func begin(_ i: CgMInst) { cur = i; cur.opStart = Int32(ops.count) }
    @inline(__always) private func o(_ c: CgCons, _ v: Int32, _ r: Int = 0) {
        ops.append(CgOperand(vreg: v, cons: c, reg: UInt8(truncatingIfNeeded: r)))
        cur.opCount += 1
    }
    @inline(__always) private func end() { seq.append(cur) }
    /// The memory operand. Its registers are read at E, or late with `late`.
    private func mem(_ a: CgAddr, late: Bool = false) {
        cur.memKind = a.kind
        cur.disp = a.disp
        cur.ref = a.ref
        cur.scale = a.scale
        let c: CgCons = late ? .useLate : .use
        let b = a.base >= 0 ? reg(a.base) : -1
        let x = a.index >= 0 ? reg(a.index) : a.indexVReg
        if b >= 0 { cur.memBase = Int8(cur.opCount); o(c, b) }
        if x >= 0 { cur.memIndex = Int8(cur.opCount); o(c, x) }
    }

    private func newVReg(_ t: CgType) -> Int32 {
        m.vregs.append(CgVReg(type: t, wide: t == .i64))
        return Int32(m.vregs.count - 1)
    }
    private func remat(_ t: CgType, _ r: CgRemat) -> Int32 {
        // A few recent constants are shared, so that one register can serve
        // several nearby uses.
        let h = Int(truncatingIfNeeded: (UInt64(bitPattern: r.value) &* 0x9e37_79b9_7f4a_7c15) >> 40) ^ Int(r.sym &+ 1) ^ Int(r.kind.rawValue) << 3
        let slot = h & 63
        let old = constKeys[slot]
        if old >= 0 {
            let v = m.vregs[old], q = m.remats[v.remat]
            if q.kind == r.kind && q.sym == r.sym && q.value == r.value && q.size == r.size && v.isSSE == t.isSSE { return old }
        }
        m.remats.append(r)
        m.vregs.append(CgVReg(type: t, wide: !t.isSSE, remat: Int32(m.remats.count - 1)))
        constKeys[slot] = Int32(m.vregs.count - 1)
        return Int32(m.vregs.count - 1)
    }
    private func constReg(_ v: Int64) -> Int32 { remat(.i64, CgRemat(kind: .int, value: v)) }

    // MARK: Values

    @inline(__always) private func def(_ v: Int32) -> CgInst? {
        let d = f.values[v].def
        return d < 0 ? nil : f.insts[d]
    }
    @inline(__always) private func inBlock(_ v: Int32) -> Bool {
        let d = f.values[v].def
        return d >= blockFirst && d < blockEnd
    }

    /// Whether the register holding `v` has only zeros above its width.
    private func isClean(_ v: Int32) -> Bool {
        guard let x = def(v) else { return false }
        switch f.values[v].type {
        case .i32:
            switch x.op {
            case .add, .sub, .mul, .and, .or, .xor, .shl, .lshr, .ashr, .rotl, .fshl, .fshr, .sdiv, .udiv, .srem, .urem,
                 .neg, .not, .bswap, .ctlz, .cttz, .zext, .sext, .select, .load, .iconst: return true
            case .saddo, .uaddo, .ssubo, .usubo, .smulo, .umulo: return x.result == v
            default: return false
            }
        case .i8, .i16:
            switch x.op {
            case .load, .zext, .lshr, .udiv, .urem, .ctlz, .cttz, .iconst: return true
            case .and: if let c = f.constant(x.b) { return c < (x.type == .i8 ? 0x80 : 0x8000) }; return false
            default: return false
            }
        case .i1: return x.op == .load || x.op == .iconst
        default: return false
        }
    }

    /// The value whose register `v` shares, if it needs none of its own.
    private func alias(_ v0: Int32, widen: Bool) -> Int32 {
        var v = v0
        while let x = def(v) {
            if x.op == .trunc && x.type != .i1 { v = x.a; continue }
            if x.op == .zext && isClean(x.a) { v = x.a; if widen { wideWanted = true }; continue }
            break
        }
        return v
    }
    private var wideWanted = false

    /// The virtual register holding `v`: this is what asks for its definition.
    private func reg(_ v0: Int32) -> Int32 {
        wideWanted = false
        let v = alias(v0, widen: true)
        let wide = wideWanted
        if vregOf[v] < 0 {
            vregOf[v] = make(v)
        }
        let r = vregOf[v]
        if wide { m.vregs[r].wide = true }
        return r
    }
    private func make(_ v: Int32) -> Int32 {
        let t = f.values[v].type
        if let x = def(v) {
            switch x.op {
            case .iconst: return constReg(x.imm)
            case .fconst: return remat(t, CgRemat(kind: x.imm == 0 ? .zero : .float, value: x.imm, size: UInt8(t.size)))
            case .vzero: return remat(.v128, CgRemat(kind: .zero, size: 16))
            case .symaddr: return remat(.i64, CgRemat(kind: .symaddr, sym: x.sym, value: x.imm))
            case .symabs: return remat(.i64, CgRemat(kind: .symabs, sym: x.sym, value: x.imm))
            case .slotaddr where f.slots[x.a].align <= 16: return remat(.i64, CgRemat(kind: .slot, sym: x.a, value: x.imm))
            default: break
            }
        }
        return newVReg(t)
    }
    /// Whether something later already holds `v` in a register.
    private func isWanted(_ v0: Int32) -> Bool {
        let r = vregOf[alias(v0, widen: false)]
        return r >= 0 && m.vregs[r].remat < 0
    }
    /// The register for result `k` of the instruction being lowered.
    private func dst(_ x: CgInst, _ k: Int32 = 0) -> Int32 {
        let v = x.result + k
        if vregOf[v] < 0 { vregOf[v] = newVReg(f.values[v].type) }
        return vregOf[v]
    }
    private func wanted(_ x: CgInst, _ k: Int32) -> Bool { vregOf[x.result + k] >= 0 }

    /// A register with `v` zero- or sign-extended to at least 32 bits.
    private func extended(_ v: Int32, signed: Bool) -> Int32 {
        let t = f.values[v].type
        if t.size >= 4 { return reg(v) }
        if !signed && isClean(v) { return reg(v) }
        let r = newVReg(.i32)
        begin(CgMInst(signed ? .movsx : .movzx, size: t.size, sub: 4)); o(.def, r); o(.useAny, reg(v)); end()
        return r
    }

    /// The constant as a sign-extended 32-bit immediate for its type.
    private func imm32(_ v: Int32) -> Int32? {
        guard let c = f.constant(alias(v, widen: false)) else { return nil }
        switch f.values[v].type {
        case .i1: return Int32(c & 1)
        case .i8: return Int32(Int8(truncatingIfNeeded: c))
        case .i16: return Int32(Int16(truncatingIfNeeded: c))
        case .i32: return Int32(truncatingIfNeeded: c)
        default: return Int32(exactly: c)
        }
    }

    /// The load defining `v`, if it can happen here instead.
    private func sinkableLoad(_ v: Int32, size: Int? = nil) -> CgInst? {
        guard uses[v] == 1, inBlock(v) else { return nil }
        let d = f.values[v].def, x = f.insts[d]
        guard x.op == .load, !x.volatile, color[d] == curColor, vregOf[v] < 0 else { return nil }
        if let s = size, x.type.size != s { return nil }
        return x
    }

    // MARK: Addresses

    private func log2(_ v: Int64) -> UInt8 { UInt8(truncatingIfNeeded: v.trailingZeroBitCount) }

    private func foldable(_ v: Int32) -> Bool {
        !isWanted(v) && (uses[v] == 1 || (uses[v] <= 4 && inBlock(v)))
    }

    private func address(_ v: Int32, _ offset: Int64, folding: Bool = true) -> CgAddr {
        var a = CgAddr(base: v)
        if let d = Int32(exactly: offset) { a.disp = d } else { a.indexVReg = constReg(offset) }
        if !folding { return a }
        var steps = 0
        while steps < 12, let x = def(a.base) {
            steps += 1
            func bump(_ by: Int64) -> Bool {
                guard let n = Int32(exactly: Int64(a.disp) + by) else { return false }
                a.disp = n
                return true
            }
            let free = a.index < 0 && a.indexVReg < 0
            switch x.op {
            case .lea:
                if x.b < 0 { if !bump(x.imm) { return a }; a.base = x.a; continue }
                if !free || !foldable(a.base) || !bump(x.imm) { return a }
                a.base = x.a; a.index = x.b; a.scale = log2(Int64(x.aux))
                foldIndex(&a)
                continue
            case .add where x.type == .i64:
                if let c = f.constant(x.b) { if !bump(c) { return a }; a.base = x.a; continue }
                if let c = f.constant(x.a) { if !bump(c) { return a }; a.base = x.b; continue }
                if !free || !foldable(a.base) { return a }
                a.base = x.a; a.index = x.b
                foldIndex(&a)
                if a.scale == 0, let y = def(a.base), y.op == .shl || y.op == .mul, foldable(a.base) {
                    (a.base, a.index) = (a.index, a.base) // not swap: `bump` captures a
                    foldIndex(&a)
                }
                continue
            case .sub where x.type == .i64:
                guard let c = f.constant(x.b), c != Int64.min, bump(-c) else { return a }
                a.base = x.a
                continue
            case .slotaddr:
                if f.slots[x.a].align > 16 || !bump(x.imm) { return a }
                a.kind = .slot; a.ref = x.a; a.base = -1
                return a
            case .symaddr:
                if !free || !bump(x.imm) || a.disp > 0x4000_0000 || a.disp < -0x4000_0000 { return a }
                a.kind = .sym; a.ref = x.sym; a.base = -1
                return a
            default: return a
            }
        }
        return a
    }

    private func foldIndex(_ a: inout CgAddr) {
        var steps = 0
        while steps < 4, let x = def(a.index), x.type == .i64 {
            steps += 1
            switch x.op {
            case .shl:
                guard let c = f.constant(x.b), c >= 0, c + Int64(a.scale) <= 3, foldable(a.index) else { return }
                a.scale += UInt8(c); a.index = x.a
            case .mul:
                guard let c = f.constant(x.b), c == 2 || c == 4 || c == 8, foldable(a.index) else { return }
                if Int(log2(c)) + Int(a.scale) > 3 { return }
                a.scale += log2(c); a.index = x.a
            case .add, .lea:
                var c = x.imm, from = x.a
                if x.op == .add {
                    if let k = f.constant(x.b) { c = k } else { return }
                    from = x.a
                } else if x.b >= 0 { return }
                guard c.magnitude < 1 << 28, let n = Int32(exactly: Int64(a.disp) + c << Int64(a.scale)) else { return }
                a.disp = n; a.index = from
            default: return
            }
        }
    }

    // MARK: Loads, stores, moves

    private func loadInto(_ d: Int32, _ t: CgType, _ a: CgAddr) {
        begin(CgMInst(t.isSSE ? .fload : .movzx, size: t.size)); o(.def, d); mem(a); end()
    }
    /// A narrow copy clears the upper half, which `isClean` promises: the
    /// source may have been a wider value.
    private func copy(_ d: Int32, _ s: Int32) {
        let t = m.vregs[d].type
        begin(CgMInst(.copy, size: t.isSSE ? t.size : t == .i64 ? 8 : 4)); o(.def, d); o(.useAny, s); end()
    }
    private func store(_ v: Int32, _ a: CgAddr) {
        let t = f.values[v].type
        if let x = def(v) {
            var c: Int64? = nil
            if x.op == .fconst { c = t == .f32 ? Int64(Int32(truncatingIfNeeded: x.imm)) : x.imm }
            if let k = c, let n = Int32(exactly: k) {
                begin(CgMInst(.storeImm, size: t.size, imm: Int64(n))); mem(a); end()
                return
            }
        }
        if t.isInt, let n = imm32(v) {
            begin(CgMInst(.storeImm, size: t.size, imm: Int64(n))); mem(a); end()
            return
        }
        begin(CgMInst(t.isSSE ? .fstore : .store, size: t.size)); o(.use, reg(v)); mem(a); end()
    }

    private func aluDigit(_ op: CgOp) -> Int? {
        switch op {
        case .add: return 0
        case .or: return 1
        case .and: return 4
        case .sub: return 5
        case .xor: return 6
        default: return nil
        }
    }

    /// `op [mem], x` for store(op(load(p), x), p).
    private func readModifyWrite(_ x: CgInst) -> Bool {
        guard x.type.isInt, uses[x.b] == 1, inBlock(x.b), vregOf[x.b] < 0, let y = def(x.b), y.type == x.type,
              let digit = aluDigit(y.op) else { return false }
        func same(_ v: Int32) -> Bool {
            guard let l = sinkableLoad(v) else { return false }
            return l.a == x.a && l.imm == x.imm
        }
        var other = y.b
        if !same(y.a) {
            if y.op == .sub || !same(y.b) { return false }
            other = y.a
        }
        let a = address(x.a, x.imm)
        if let c = imm32(other) {
            begin(CgMInst(.aluMI, size: x.type.size, sub: digit, imm: Int64(c))); mem(a); end()
        } else {
            begin(CgMInst(.aluMR, size: x.type.size, sub: digit)); o(.use, reg(other)); mem(a); end()
        }
        return true
    }

    // MARK: Integer operations

    private func aluRR(_ digit: Int, _ size: Int, _ d: Int32, _ a: Int32, _ b: Int32) {
        begin(CgMInst(.aluRR, size: size, sub: digit)); o(.defReuse, d); o(.useGap, a); o(.useAny, b); end()
    }
    private func aluRI(_ digit: Int, _ size: Int, _ d: Int32, _ a: Int32, _ c: Int32) {
        begin(CgMInst(.aluRI, size: size, sub: digit, imm: Int64(c))); o(.defReuse, d); o(.useGap, a); end()
    }
    private func shiftImm(_ op: Int, _ size: Int, _ d: Int32, _ a: Int32, _ n: Int64) {
        if n == 0 { copy(d, a); return }
        begin(CgMInst(.shiftRI, size: size, sub: op, imm: n)); o(.defReuse, d); o(.useGap, a); end()
    }

    /// (a, b) -> d with an ALU instruction, choosing which operand to reuse.
    private func alu(_ digit: Int, _ size: Int, _ x: CgInst, _ d: Int32, commutes: Bool, exact: Bool) {
        var a = x.a, b = x.b
        if commutes && imm32(a) != nil && imm32(b) == nil { swap(&a, &b) }
        if let c = imm32(b) { aluRI(digit, size, d, reg(a), c); return }
        if size == 8, commutes, digit != 0, let k = f.constant(b), let bit = CgSelector.oneBit(digit == 4 ? ~k : k) {
            begin(CgMInst(.bitRI, size: 8, sub: digit == 1 ? 5 : digit == 4 ? 6 : 7, imm: Int64(bit))); o(.defReuse, d); o(.useGap, reg(a)); end()
            return
        }
        if exact {
            if commutes && sinkableLoad(b, size: size) == nil && sinkableLoad(a, size: size) != nil { swap(&a, &b) }
            if let l = sinkableLoad(b, size: size) {
                begin(CgMInst(.aluRM, size: size, sub: digit)); o(.defReuse, d); o(.useGap, reg(a)); mem(address(l.a, l.imm)); end()
                return
            }
        }
        if a == b { begin(CgMInst(.aluSelf, size: size, sub: digit)); o(.defReuse, d); o(.useGap, reg(a)); end(); return }
        if commutes && isWanted(a) && !isWanted(b) { swap(&a, &b) }
        aluRR(digit, size, d, reg(a), reg(b))
    }

    private static func oneBit(_ k: Int64) -> Int? { k != 0 && k & (k &- 1) == 0 ? k.trailingZeroBitCount : nil }

    private func lowerAdd(_ x: CgInst) {
        let d = dst(x), size = x.type == .i64 ? 8 : 4
        if x.type == .i64 {
            // Anything an address can compute in one lea.
            var a = CgAddr()
            if let c = f.constant(x.b), let n = Int32(exactly: c) { a = address(x.a, Int64(n)) }
            else if let c = f.constant(x.a), let n = Int32(exactly: c) { a = address(x.b, Int64(n)) }
            else {
                a.base = x.a; a.index = x.b
                foldIndex(&a)
                if a.scale == 0 { swap(&a.base, &a.index); foldIndex(&a) }
            }
            let parts = (a.base >= 0 ? 1 : 0) + (a.index >= 0 || a.indexVReg >= 0 ? 1 : 0) + (a.disp != 0 ? 1 : 0)
            if a.kind != .reg || a.scale != 0 || parts == 3 { lea(d, a); return }
            if a.index < 0 && a.indexVReg < 0 {
                if a.disp == 0 { copy(d, reg(a.base)); return }
                if isWanted(a.base) { lea(d, a) } else { aluRI(0, 8, d, reg(a.base), a.disp) }
                return
            }
        }
        if size == 4 && x.type == .i32 || size == 8 {
            if let c = imm32(x.b) ?? imm32(x.a) {
                let v = imm32(x.b) != nil ? x.a : x.b
                if isWanted(v) { lea(d, CgAddr(base: v, disp: c), size) } else { aluRI(0, size, d, reg(v), c) }
                return
            }
            if isWanted(x.a) && isWanted(x.b) { lea(d, CgAddr(base: x.a, index: x.b), size); return }
        }
        alu(0, size, x, d, commutes: true, exact: x.type.size >= 4)
    }
    private func lea(_ d: Int32, _ a: CgAddr, _ size: Int = 8) { begin(CgMInst(.lea, size: size)); o(.def, d); mem(a); end() }

    private func lowerAnd(_ x: CgInst) {
        let d = dst(x)
        var a = x.a, c = f.constant(x.b)
        if c == nil, let k = f.constant(x.a) { c = k; a = x.b }
        guard let k = c, x.type.isInt else {
            alu(4, x.type == .i64 ? 8 : 4, x, d, commutes: true, exact: x.type.size >= 4)
            return
        }
        if x.type == .i64 || x.type == .i32 {
            if k == 0xff || k == 0xffff || k == 0xffff_ffff, let l = sinkableLoad(a) {
                loadInto(d, k == 0xff ? .i8 : k == 0xffff ? .i16 : .i32, address(l.a, l.imm))
                return
            }
            if k == 0xff { begin(CgMInst(.movzx, size: 1)); o(.def, d); o(.useAny, reg(a)); end(); return }
            if k == 0xffff { begin(CgMInst(.movzx, size: 2)); o(.def, d); o(.useAny, reg(a)); end(); return }
            if k == 0xffff_ffff { begin(CgMInst(.movzx, size: 4)); o(.def, d); o(.useAny, reg(a)); end(); return }
        }
        if k >= 0 && k <= 0xffff_ffff && !(x.type == .i8 && k >= 0x80) && !(x.type == .i16 && k >= 0x8000) {
            // The 32-bit form clears the upper half, as the constant would.
            aluRI(4, 4, d, reg(a), Int32(truncatingIfNeeded: k))
        } else if let n = x.type == .i64 ? Int32(exactly: k) : Int32(truncatingIfNeeded: k) {
            aluRI(4, x.type == .i64 ? 8 : 4, d, reg(a), n)
        } else if let bit = CgSelector.oneBit(~k) {
            begin(CgMInst(.bitRI, size: 8, sub: 6, imm: Int64(bit))); o(.defReuse, d); o(.useGap, reg(a)); end()
        } else if k > 0 && k & (k + 1) == 0 {
            // The low bits: away with the others, and back
            let t = newVReg(.i64), n = Int64(k.leadingZeroBitCount)
            shiftImm(4, 8, t, reg(a), n); shiftImm(5, 8, d, t, n)
        } else if ~k & (~k &+ 1) == 0 {
            let t = newVReg(.i64), n = Int64(k.trailingZeroBitCount)
            shiftImm(5, 8, t, reg(a), n); shiftImm(4, 8, d, t, n)
        } else {
            aluRR(4, 8, d, reg(a), constReg(k))
        }
    }

    /// The `and` that makes `v`, if nobody else wants it and its mask is a constant that no
    /// instruction holds.
    private func farMask(_ v: Int32) -> (a: Int32, mask: UInt64)? {
        guard let y = def(v), y.op == .and, y.type == .i64, uses[v] == 1, vregOf[v] < 0 else { return nil }
        let left = f.constant(y.a) != nil
        guard let k = f.constant(left ? y.a : y.b), Int32(exactly: k) == nil, k < 0 || k > 0xffff_ffff else { return nil }
        return (left ? y.b : y.a, UInt64(bitPattern: k))
    }
    private func andSmall(_ d: Int32, _ a: Int32, _ k: UInt64) {
        if k == 0xff || k == 0xffff { begin(CgMInst(.movzx, size: k == 0xff ? 1 : 2)); o(.def, d); o(.useAny, a); end() }
        else { aluRI(4, 4, d, a, Int32(truncatingIfNeeded: k)) }
    }
    /// A comparison with a constant of which only high bits count: they are moved down, and
    /// the constants fit the instructions.
    private func compareHigh(_ a: Int32, _ cc: CgCC, _ c: UInt64) -> CgCond? {
        func shifted(_ v: Int32, _ n: Int, _ to: UInt64, _ cc: CgCC) -> CgCond {
            let t = newVReg(.i64)
            shiftImm(5, 8, t, reg(v), Int64(n))
            var cc = cc, to = to
            if to == 1 && cc == .ult { cc = .eq; to = 0 } else if to == 1 && cc == .uge { cc = .ne; to = 0 }
            begin(CgMInst(.cmpRI, size: to == 0 ? 8 : 4, imm: Int64(Int32(truncatingIfNeeded: to)))); o(.useAny, t); end()
            return CgCond(cc: cc.rawValue)
        }
        switch cc {
        case .eq, .ne:
            guard let (p, k) = farMask(a), c & ~k == 0 else { return nil }
            let s = k.trailingZeroBitCount, w = k >> UInt64(s)
            if w & (w &+ 1) != 0 || (c == 0 && w == 1) { return nil }
            if s == 0 && c == 0 {
                let t = newVReg(.i64)
                shiftImm(4, 8, t, reg(p), Int64(k.leadingZeroBitCount))
                begin(CgMInst(.cmpRI, size: 8, imm: 0)); o(.useAny, t); end()
                return CgCond(cc: cc.rawValue)
            }
            if s < 32 { return nil }
            if k >> 63 == 1 { return shifted(p, s, c >> UInt64(s), cc) }
            let t = newVReg(.i64)
            shiftImm(5, 8, t, reg(p), Int64(s))
            if c == 0 { begin(CgMInst(.testRI, size: 4, imm: Int64(Int32(truncatingIfNeeded: w)))); o(.useAny, t); end() }
            else {
                let u = newVReg(.i64)
                andSmall(u, t, w)
                begin(CgMInst(.cmpRI, size: 4, imm: Int64(Int32(truncatingIfNeeded: c >> UInt64(s))))); o(.useAny, u); end()
            }
            return CgCond(cc: cc.rawValue)
        case .ult, .uge:
            if c == 0 || c.trailingZeroBitCount < 32 { return nil }
            return shifted(a, c.trailingZeroBitCount, c >> UInt64(c.trailingZeroBitCount), cc)
        case .ugt, .ule:
            let n = c &+ 1
            if n == 0 || n.trailingZeroBitCount < 32 { return nil }
            return shifted(a, n.trailingZeroBitCount, n >> UInt64(n.trailingZeroBitCount), cc == .ugt ? .uge : .ult)
        default: return nil
        }
    }

    private func lowerMul(_ x: CgInst) {
        let d = dst(x), size = x.type == .i64 ? 8 : 4
        var a = x.a, b = x.b
        if f.constant(a) != nil { swap(&a, &b) }
        if let c = imm32(b) {
            if c > 0 && c & (c - 1) == 0 { shiftImm(4, size, d, reg(a), Int64(c.trailingZeroBitCount)); return }
            if c == 3 || c == 5 || c == 9 {
                lea(d, CgAddr(base: a, index: a, scale: log2(Int64(c - 1))), size)
                return
            }
            begin(CgMInst(.imulRI, size: size, imm: Int64(c))); o(.def, d); o(.useAny, reg(a)); end()
            return
        }
        if x.type.size >= 4 {
            if sinkableLoad(b, size: size) == nil && sinkableLoad(a, size: size) != nil { swap(&a, &b) }
            if let l = sinkableLoad(b, size: size) {
                begin(CgMInst(.imulRM, size: size)); o(.defReuse, d); o(.useGap, reg(a)); mem(address(l.a, l.imm)); end()
                return
            }
        }
        if a == b { begin(CgMInst(.imulSelf, size: size)); o(.defReuse, d); o(.useGap, reg(a)); end(); return }
        if isWanted(a) && !isWanted(b) { swap(&a, &b) }
        begin(CgMInst(.imulRR, size: size)); o(.defReuse, d); o(.useGap, reg(a)); o(.useAny, reg(b)); end()
    }

    private func lowerShift(_ x: CgInst) {
        let d = dst(x), size = x.type == .i64 ? 8 : 4
        let op = x.op == .shl ? 4 : x.op == .lshr ? 5 : x.op == .ashr ? 7 : 0
        let a: Int32
        if let c = f.constant(alias(x.b, widen: false)) {
            if x.op == .lshr, x.type == .i64, c & 63 != 0, let (p, k) = farMask(x.a) {
                // (p & k) >> c: the mask fits after the shift.
                let w = k >> UInt64(c & 63)
                if w == ~0 >> UInt64(c & 63) { shiftImm(5, 8, d, reg(p), c & 63); return }
                if w <= 0xffff_ffff {
                    let t = newVReg(.i64)
                    shiftImm(5, 8, t, reg(p), c & 63); andSmall(d, t, w)
                    return
                }
            }
            a = x.op == .lshr ? extended(x.a, signed: false) : x.op == .ashr ? extended(x.a, signed: true) : reg(x.a)
            shiftImm(op, size, d, a, c & Int64(size * 8 - 1))
            return
        }
        a = x.op == .lshr ? extended(x.a, signed: false) : x.op == .ashr ? extended(x.a, signed: true) : reg(x.a)
        begin(CgMInst(.shiftRC, size: size, sub: op)); o(.defReuse, d); o(.useGap, a); o(.useFixed, reg(x.b), 1); end()
    }

    private func lowerDiv(_ x: CgInst) {
        let signed = x.op == .sdiv || x.op == .srem, rem = x.op == .srem || x.op == .urem
        let size = x.type == .i64 ? 8 : 4
        if !signed, let c = f.constant(x.b), c > 0, c & (c - 1) == 0 {
            let a = extended(x.a, signed: false)
            if !rem { shiftImm(5, size, dst(x), a, Int64(c.trailingZeroBitCount)); return }
            if let n = Int32(exactly: c - 1) { aluRI(4, 4, dst(x), a, n); return }
            aluRR(4, 8, dst(x), a, constReg(c - 1))
            return
        }
        let a = extended(x.a, signed: signed), b = extended(x.b, signed: signed)
        let q = rem ? newVReg(x.type) : dst(x), r = rem ? dst(x) : newVReg(x.type)
        begin(CgMInst(.div, size: size, sub: signed ? 7 : 6))
        o(.defFixed, q, 0); o(.defFixedEarly, r, 2); o(.useFixed, a, 0); o(.useAnyLate, b)
        end()
    }

    private func mulWide(_ x: CgInst, lo: Int32, hi: Int32, size: Int, signed: Bool) {
        var a = x.a, b = x.b
        if f.constant(b) != nil { swap(&a, &b) }
        begin(CgMInst(.mulWide, size: size, sub: signed ? 5 : 4))
        o(.defFixed, lo, 0)
        if hi >= 0 { o(.defFixed, hi, 2) }
        o(.useFixed, reg(a), 0); o(.useAny, reg(b))
        end()
    }

    /// saddo and the others. Returns the condition that means overflow.
    private func lowerChecked(_ x: CgInst) -> UInt8 {
        let size = x.type.size, d = dst(x)
        switch x.op {
        case .saddo, .uaddo, .ssubo, .usubo:
            let add = x.op == .saddo || x.op == .uaddo
            var y = x
            if add && imm32(x.a) != nil { swap(&y.a, &y.b) }
            alu(add ? 0 : 5, size, y, d, commutes: add, exact: true)
            seq[seq.count - 1].keepFlags = true
            return x.op == .saddo || x.op == .ssubo ? 0 : 2
        case .smulo where size > 1:
            var a = x.a, b = x.b
            if f.constant(a) != nil { swap(&a, &b) }
            if let c = imm32(b) {
                begin(CgMInst(.imulRI, size: size, imm: Int64(c))); o(.def, d); o(.useAny, reg(a))
            } else if a == b {
                begin(CgMInst(.imulSelf, size: size)); o(.defReuse, d); o(.useGap, reg(a))
            } else {
                begin(CgMInst(.imulRR, size: size)); o(.defReuse, d); o(.useGap, reg(a)); o(.useAny, reg(b))
            }
            cur.keepFlags = true
            end()
            return 0
        default:
            mulWide(x, lo: d, hi: size > 1 ? newVReg(x.type) : -1, size: size, signed: x.op == .smulo)
            seq[seq.count - 1].keepFlags = true
            return 0
        }
    }

    private func lower128(_ x: CgInst) -> UInt8 {
        let add = x.op == .add128 || x.op == .uadd128o || x.op == .sadd128o
        let lo = dst(x, 0), hi = dst(x, 1)
        // The low halves first: their carry feeds the high ones. The copies
        // the allocator puts between them keep the flags.
        if let c = imm32(x.c) { aluRI(add ? 0 : 5, 8, lo, reg(x.a), c) } else { aluRR(add ? 0 : 5, 8, lo, reg(x.a), reg(x.c)) }
        seq[seq.count - 1].keepFlags = true
        if let c = imm32(x.d) { aluRI(add ? 2 : 3, 8, hi, reg(x.b), c) } else { aluRR(add ? 2 : 3, 8, hi, reg(x.b), reg(x.d)) }
        seq[seq.count - 1].keepFlags = true
        return x.op == .sadd128o || x.op == .ssub128o ? 0 : 2
    }

    private func bitCount(_ x: CgInst) {
        let d = dst(x), t = x.type, size = t == .i64 ? 8 : 4
        let bits = Int64(t.bits)
        func scan(_ op: Int, prefix: Int, _ d: Int32, _ s: Int32) {
            begin(CgMInst(.bitscan, size: size, sub: op, cc: prefix)); o(.def, d); o(.useAny, s); end()
        }
        switch x.op {
        case .ctpop:
            scan(0xb8, prefix: 0xf3, d, extended(x.a, signed: false))
        case .cttz:
            if t.size < 4 {
                // A bit just above the width stops the scan there.
                let s = newVReg(.i32)
                aluRI(1, 4, s, reg(x.a), Int32(1 << bits))
                scan(0xbc, prefix: 0, d, s)
            } else if features.bmi {
                scan(0xbc, prefix: 0xf3, d, reg(x.a))
            } else {
                let s = newVReg(t)
                scan(0xbc, prefix: 0, s, reg(x.a))          // ZF if the source is 0
                begin(CgMInst(.cmov, size: size, cc: 4)); o(.defReuse, d); o(.useGap, s); o(.useAny, constReg(bits)); end()
            }
        default:   // ctlz
            if t.size < 4 {
                // 2x + 1 has the top bit one higher, and is never 0.
                let e = extended(x.a, signed: false), s = newVReg(.i32), r = newVReg(.i32)
                begin(CgMInst(.lea, size: 4)); o(.def, s)
                cur.memKind = .reg; cur.memBase = 1; cur.memIndex = 2; cur.disp = 1
                o(.use, e); o(.use, e); end()
                scan(0xbd, prefix: 0, r, s)
                let n = newVReg(.i32)
                begin(CgMInst(.unary, size: 4, sub: 3)); o(.defReuse, n); o(.useGap, r); end()
                aluRI(0, 4, d, n, Int32(bits))
            } else if features.lzcnt {
                scan(0xbd, prefix: 0xf3, d, reg(x.a))
            } else {
                let s = newVReg(t), r = newVReg(t)
                scan(0xbd, prefix: 0, s, reg(x.a))
                begin(CgMInst(.cmov, size: size, cc: 4)); o(.defReuse, r); o(.useGap, s); o(.useAny, constReg(2 * bits - 1)); end()
                aluRI(6, 4, d, r, Int32(bits - 1))
            }
        }
    }

    // MARK: Conditions

    /// Whether the instruction defining `v` can be done at the current one:
    /// nothing between them uses its results. An instruction with effects
    /// also needs that nothing between them touches memory. `user`: an instruction between them
    /// that is done here, too.
    private func canSink(_ v: Int32, for user: Int32 = -1) -> Bool {
        guard uses[v] == 1, inBlock(v), vregOf[v] < 0 else { return false }
        let d = f.values[v].def, x = f.insts[d]
        if curInst - d > 24 || sunk[d] { return false }
        let effect = CgSelector.hasEffect(x)
        for i in (d + 1)..<max(d + 1, curInst) {
            let y = f.insts[i]
            var used = false
            if i != user { f.forEachUse(y) { if $0 >= x.result && $0 < x.result + Int32(x.resultCount) { used = true } } }
            if used { return false }
            if effect && (CgSelector.hasEffect(y) || y.op == .load || y.op == .trapif) { return false }
        }
        return true
    }

    /// Whether a 64-bit value is less than 2^32.
    private func isHalf(_ v: Int32) -> Bool {
        guard let x = def(v) else { return false }
        switch x.op {
        case .zext: return true
        case .and: if let k = f.constant(x.b) ?? f.constant(x.a) { return k >= 0 && k <= 0xffff_ffff }; return false
        case .lshr: if let k = f.constant(x.b) { return k & 63 >= 32 }; return false
        default: return false
        }
    }
    /// The low 8 or 32 bits of something with a constant: the comparison looks at nothing else,
    /// so the mask isn't needed. An atomic load that is only for this happens here, too: what it
    /// reads is part of what it would have read.
    private func compareLow(_ a: Int32, _ cc: CgCC, _ c: Int64, _ size: Int, _ loads: Bool) -> CgCond? {
        guard c > 0, let y = def(a), y.op == .and, uses[a] == 1, vregOf[a] < 0 else { return nil }
        let p = f.constant(y.a) != nil ? y.b : y.a
        guard let k = f.constant(p == y.a ? y.b : y.a), k == 0xff || k == 0xffff_ffff && size == 8, c <= k else { return nil }
        let n = k == 0xff ? 1 : 4, imm = n == 1 ? Int64(Int8(truncatingIfNeeded: c)) : Int64(Int32(truncatingIfNeeded: c))
        if loads, let l = def(p), l.op == .atomicload, canSink(p, for: f.values[a].def) {
            sunk[f.values[p].def] = true
            begin(CgMInst(.cmpMI, size: n, imm: imm)); mem(address(l.a, l.imm)); end()
        } else {
            begin(CgMInst(.cmpRI, size: n, imm: imm)); o(.useAny, reg(p)); end()
        }
        return CgCond(cc: cc.unsigned.rawValue)
    }
    private func compare(_ x: CgInst, loads: Bool) -> CgCond {
        var a = x.a, b = x.b, cc = CgCC(rawValue: x.aux)!
        let size = x.type.size
        if f.constant(a) != nil && f.constant(b) == nil { swap(&a, &b); cc = cc.swapped }
        if x.type == .i64, let c = f.constant(b), let r = compareHigh(a, cc, UInt64(bitPattern: c)) { return r }
        if size >= 4, let c = f.constant(b), let r = compareLow(a, cc, c, size, loads) { return r }
        if let c = imm32(b) {
            // Less than 0 is the sign alone: no processor minds, and an emulator needn't
            // work out the overflow flag for it.
            let code: UInt8 = c != 0 ? cc.rawValue : cc == .slt ? 8 : cc == .sge ? 9 : cc.rawValue
            if c == 0 {
                if let y = def(a), y.op == .and, uses[a] == 1, vregOf[a] < 0 {
                    // test
                    var p = y.a, q = y.b
                    if f.constant(p) != nil { swap(&p, &q) }
                    if let k = f.constant(q) {
                        if cc == .eq || cc == .ne, x.type == .i64, k != 0, k & (k &- 1) == 0, k < 0 || k > 0x7fff_ffff {
                            begin(CgMInst(.btRI, size: 8, imm: Int64(k.trailingZeroBitCount))); o(.useAny, reg(p)); end()
                            return CgCond(cc: cc == .ne ? 2 : 3)
                        }
                        if x.type == .i64, cc == .eq || cc == .ne, k > 0x7fff_ffff, k <= 0xffff_ffff {
                            // Only whether a bit is there counts, not the sign.
                            if k == 0xffff_ffff { begin(CgMInst(.testRR, size: 4)); o(.useAny, reg(p)); o(.use, reg(p)); end() }
                            else { begin(CgMInst(.testRI, size: 4, imm: Int64(Int32(truncatingIfNeeded: k)))); o(.useAny, reg(p)); end() }
                            return CgCond(cc: code)
                        }
                        if x.type == .i64 ? (k >= 0 && k <= 0x7fff_ffff) || Int32(exactly: k) != nil : true {
                            let narrow = x.type == .i64 && k >= 0
                            begin(CgMInst(.testRI, size: narrow ? 4 : size, imm: Int64(Int32(truncatingIfNeeded: imm32(q) ?? 0))))
                            o(.useAny, reg(p)); end()
                            return CgCond(cc: code)
                        }
                    }
                    begin(CgMInst(.testRR, size: size)); o(.useAny, reg(p)); o(.use, reg(q)); end()
                    return CgCond(cc: code)
                }
            }
            if loads, let l = sinkableLoad(a, size: size) {
                begin(CgMInst(.cmpMI, size: size, imm: Int64(c))); mem(address(l.a, l.imm)); end()
            } else {
                begin(CgMInst(.cmpRI, size: size, imm: Int64(c))); o(.useAny, reg(a)); end()
            }
            return CgCond(cc: code)
        }
        if size == 8, let c = f.constant(b), c >= 0, c <= 0xffff_ffff, isHalf(a) {
            begin(CgMInst(.cmpRI, size: 4, imm: Int64(Int32(truncatingIfNeeded: c)))); o(.useAny, reg(a)); end()
            return CgCond(cc: cc.unsigned.rawValue)
        }
        if loads, let l = sinkableLoad(b, size: size) {
            begin(CgMInst(.cmpRM, size: size)); o(.use, reg(a)); mem(address(l.a, l.imm)); end()
        } else if loads, let l = sinkableLoad(a, size: size) {
            begin(CgMInst(.cmpMR, size: size)); o(.use, reg(b)); mem(address(l.a, l.imm)); end()
        } else {
            begin(CgMInst(.cmpRR, size: size)); o(.useAny, reg(a)); o(.use, reg(b)); end()
        }
        return CgCond(cc: cc.rawValue)
    }

    private func compareFloat(_ x: CgInst, loads: Bool) -> CgCond {
        var a = x.a, b = x.b
        var c = CgFCC(rawValue: x.aux)!
        // ucomis sets CF for less or unordered: turn olt around.
        switch c {
        case .olt: c = .ogt; swap(&a, &b)
        case .ole: c = .oge; swap(&a, &b)
        case .ugt: c = .ult; swap(&a, &b)
        case .uge: c = .ule; swap(&a, &b)
        default: break
        }
        if loads, let l = sinkableLoad(b, size: x.type.size) {
            begin(CgMInst(.ucomisM, size: x.type.size)); o(.use, reg(a)); mem(address(l.a, l.imm)); end()
        } else {
            begin(CgMInst(.ucomis, size: x.type.size)); o(.use, reg(a)); o(.useAny, reg(b)); end()
        }
        switch c {
        case .ogt: return CgCond(cc: 7)
        case .oge: return CgCond(cc: 3)
        case .ult: return CgCond(cc: 2)
        case .ule: return CgCond(cc: 6)
        case .one: return CgCond(cc: 5)
        case .ueq: return CgCond(cc: 4)
        case .ord: return CgCond(cc: 11)
        case .uno: return CgCond(cc: 10)
        case .une: return CgCond(cc: 5, second: 10, both: false)
        default: return CgCond(cc: 4, second: 11, both: true)      // oeq
        }
    }

    /// Set the flags for `v`; true when the returned condition holds.
    private func condition(_ v0: Int32) throws(CgError) -> CgCond {
        var v = v0, invert = false, steps = 0, single = uses[v0] == 1
        while steps < 8, let x = def(v), x.op == .xor, x.type == .i1, let c = f.constant(x.b), vregOf[v] < 0 {
            steps += 1
            if c == 1 { invert.toggle() }
            v = x.a
            single = single && uses[v] == 1
        }
        func done(_ c: CgCond) -> CgCond { invert ? c.inverted : c }
        if let x = def(v), vregOf[v] < 0 {
            let saved = curColor
            switch x.op {
            case .icmp: return done(compare(x, loads: single))
            case .fcmp: return done(compareFloat(x, loads: single))
            case .trunc:
                begin(CgMInst(.testRI, size: 1, imm: 1)); o(.useAny, reg(x.a)); end()
                return done(CgCond(cc: 5))
            case .load:
                if single, let l = sinkableLoad(v) {
                    begin(CgMInst(.cmpMI, size: 1, imm: 0)); mem(address(l.a, l.imm)); end()
                    return done(CgCond(cc: 5))
                }
            case .and, .or:
                if single && inBlock(v) && f.constant(x.b) == nil && f.constant(x.a) == nil {
                    sunk[f.values[v].def] = true
                    aluRR(x.op == .and ? 4 : 1, 1, newVReg(.i1), reg(x.a), reg(x.b))
                    seq[seq.count - 1].keepFlags = true
                    return done(CgCond(cc: 5))
                }
            case .saddo, .uaddo, .ssubo, .usubo, .smulo, .umulo:
                if canSink(v) { sunk[f.values[v].def] = true; return done(CgCond(cc: lowerChecked(x))) }
            case .uadd128o, .usub128o, .sadd128o, .ssub128o:
                if canSink(v) { sunk[f.values[v].def] = true; return done(CgCond(cc: lower128(x))) }
            case .cmpxchg:
                if canSink(v) {
                    sunk[f.values[v].def] = true
                    curColor = color[f.values[v].def]
                    lowerCmpxchg(x)
                    curColor = saved
                    return done(CgCond(cc: 4))
                }
            case .call, .callind:
                let sig = module.signatures[Int(x.b)]
                if sig.canThrow && v == x.result + Int32(x.resultCount) - 1 && canSink(v) {
                    sunk[f.values[v].def] = true
                    curColor = color[f.values[v].def]
                    try lowerCall(x)
                    curColor = saved
                    return done(CgCond(cc: 2))
                }
            default: break
            }
        }
        begin(CgMInst(.testRI, size: 1, imm: 1)); o(.useAny, reg(v)); end()
        return done(CgCond(cc: 5))
    }

    private func setcc(_ d: Int32, _ c: CgCond) {
        if c.second == 255 { begin(CgMInst(.setcc, cc: Int(c.cc))); o(.def, d); end(); return }
        let p = newVReg(.i1), q = newVReg(.i1)
        begin(CgMInst(.setcc, cc: Int(c.cc))); o(.def, p); end()
        begin(CgMInst(.setcc, cc: Int(c.second))); o(.def, q); end()
        aluRR(c.both ? 4 : 1, 4, d, p, q)
    }

    private func lowerSelect(_ x: CgInst) throws(CgError) {
        let d = dst(x)
        if x.type.isInt, let a = f.constant(x.b), let b = f.constant(x.c), x.type != .i1, (a == 1 && b == 0) || (a == 0 && b == 1) {
            let c = try condition(x.a), t = newVReg(.i1)
            setcc(t, a == 1 ? c : c.inverted)
            begin(CgMInst(.movzx, size: 1)); o(.def, d); o(.useAny, t); end()
            return
        }
        let copyYes = isWanted(x.c) && !isWanted(x.b)
        var yes = reg(x.b), no = reg(x.c)
        if yes == no { copy(d, yes); return }
        var c = try condition(x.a)
        // d = no; if c { d = yes }. `both` needs two tests of the opposite
        // condition; so does a cheaper copy of `yes`.
        if c.both || (c.second == 255 && copyYes) { c = c.inverted; swap(&yes, &no) }
        let size = x.type.isSSE ? x.type.size : x.type == .i64 ? 8 : 4
        let op: CgMOp = x.type.isSSE ? .fcmov : .cmov
        if c.second == 255 {
            begin(CgMInst(op, size: size, cc: Int(c.cc))); o(.defReuse, d); o(.useGap, no); o(.useAny, yes); end()
        } else {
            let t = newVReg(x.type)
            begin(CgMInst(op, size: size, cc: Int(c.cc))); o(.defReuse, t); o(.useGap, no); o(.useAny, yes); end()
            begin(CgMInst(op, size: size, cc: Int(c.second))); o(.defReuse, d); o(.useGap, t); o(.useAny, yes); end()
        }
    }

    // MARK: Floats

    private func maskConstant(_ t: CgType, sign: Bool) -> CgAddr {
        let one: UInt64 = t == .f64 ? 0x8000_0000_0000_0000 : 0x8000_0000_8000_0000
        let v = sign ? one : ~one
        return CgAddr(kind: .sym, ref: module.constant(v, v, size: 16))
    }
    private func farith(_ x: CgInst, _ opcode: Int, commutes: Bool) {
        let d = dst(x), size = x.type.size
        var a = x.a, b = x.b
        if commutes && sinkableLoad(b, size: size) == nil && sinkableLoad(a, size: size) != nil { swap(&a, &b) }
        if let l = sinkableLoad(b, size: size) {
            begin(CgMInst(.farithM, size: size, sub: opcode)); o(.defReuse, d); o(.useGap, reg(a)); mem(address(l.a, l.imm)); end()
            return
        }
        if commutes && isWanted(a) && !isWanted(b) { swap(&a, &b) }
        begin(CgMInst(.farith, size: size, sub: opcode)); o(.defReuse, d); o(.useGap, reg(a)); o(.useAny, reg(b)); end()
    }
    private func flogicMask(_ d: Int32, _ s: Int32, _ opcode: Int, _ t: CgType, sign: Bool) {
        begin(CgMInst(.flogicM, size: 16, sub: opcode)); o(.defReuse, d); o(.useGap, s); mem(maskConstant(t, sign: sign)); end()
    }

    private func lowerConversion(_ x: CgInst) {
        let d = dst(x), from = f.values[x.a].type, t = x.type
        switch x.op {
        case .zext:
            if from == .i1, let l = sinkableLoad(x.a) { loadInto(d, .i8, address(l.a, l.imm)); return }
            begin(CgMInst(.movzx, size: from.size)); o(.def, d); o(.useAny, reg(x.a)); end()
        case .sext:
            if from == .i1 {
                let z = newVReg(.i32)
                begin(CgMInst(.movzx, size: 1)); o(.def, z); o(.useAny, reg(x.a)); end()
                begin(CgMInst(.unary, size: t == .i64 ? 8 : 4, sub: 3)); o(.defReuse, d); o(.useGap, z); end()
                m.vregs[z].wide = true
                return
            }
            let to = t == .i64 ? 8 : 4
            if let l = sinkableLoad(x.a, size: from.size) {
                begin(CgMInst(.movsx, size: from.size, sub: to)); o(.def, d); mem(address(l.a, l.imm)); end()
            } else {
                begin(CgMInst(.movsx, size: from.size, sub: to)); o(.def, d); o(.useAny, reg(x.a)); end()
            }
        case .trunc:      // to i1
            aluRI(4, 4, d, reg(x.a), 1)
        case .bitcast:
            begin(CgMInst(t.isFloat ? .movGX : .movXG, size: t.size)); o(.def, d); o(.useAny, reg(x.a)); end()
        case .sitofp, .uitofp:
            // uitofp from i64 is expanded by the builder.
            let s: Int32, size: Int
            if x.op == .uitofp && from == .i32 {
                size = 8
                if isClean(x.a) { s = reg(x.a); m.vregs[s].wide = true } else {
                    s = newVReg(.i64)
                    begin(CgMInst(.movzx, size: 4)); o(.def, s); o(.useAny, reg(x.a)); end()
                }
            } else {
                s = extended(x.a, signed: x.op == .sitofp)
                size = from == .i64 ? 8 : 4
            }
            begin(CgMInst(.cvtIF, size: size, sub: t.size)); o(.def, d); o(.useAny, s); end()
        case .fptosi, .fptoui:
            let size = t == .i64 || (t == .i32 && x.op == .fptoui) ? 8 : 4
            begin(CgMInst(.cvtFI, size: size, sub: from.size)); o(.def, d); o(.useAny, reg(x.a)); end()
        default:          // fpext, fptrunc
            if let l = sinkableLoad(x.a, size: from.size) {
                begin(CgMInst(.cvtFFM, size: from.size)); o(.def, d); mem(address(l.a, l.imm)); end()
            } else {
                begin(CgMInst(.cvtFF, size: from.size)); o(.def, d); o(.useAny, reg(x.a)); end()
            }
        }
    }

    // MARK: Atomics

    private func lowerCmpxchg(_ x: CgInst) {
        let old = wanted(x, 0) ? dst(x, 0) : newVReg(x.type)
        begin(CgMInst(.cmpxchg, size: x.type.size))
        o(.defFixed, old, 0); o(.useFixed, reg(x.b), 0); o(.use, reg(x.c)); mem(address(x.a, 0))
        end()
    }
    private func lowerRMW(_ x: CgInst) {
        let size = x.type.size, a = address(x.a, 0)
        let op = CgRMW(rawValue: UInt8(truncatingIfNeeded: x.imm))!
        if !wanted(x, 0) {
            var digit = -1
            switch op {
            case .add: digit = 0
            case .sub: digit = 5
            case .and: digit = 4
            case .or: digit = 1
            case .xor: digit = 6
            default: break
            }
            if digit >= 0 {
                if let c = imm32(x.b) { begin(CgMInst(.lockAluI, size: size, sub: digit, imm: Int64(c))); mem(a); end() }
                else { begin(CgMInst(.lockAluR, size: size, sub: digit)); o(.use, reg(x.b)); mem(a); end() }
                return
            }
        }
        let d = dst(x)
        switch op {
        case .add, .sub, .xchg:
            var s: Int32
            if op == .sub, let c = f.constant(x.b) { s = constReg(size == 8 ? 0 &- c : Int64(UInt32(truncatingIfNeeded: 0 &- c))) }
            else { s = reg(x.b) }
            if op == .sub && f.constant(x.b) == nil {
                let n = newVReg(x.type)
                begin(CgMInst(.unary, size: size == 8 ? 8 : 4, sub: 3)); o(.defReuse, n); o(.useGap, s); end()
                s = n
            }
            begin(CgMInst(op == .xchg ? .xchg : .xadd, size: size)); o(.defReuse, d); o(.useGap, s); mem(a); end()
        default:
            begin(CgMInst(.rmwLoop, size: size, sub: Int(op.rawValue)))
            o(.defFixedEarly, d, 0); o(.useLate, reg(x.b)); o(.defEarly, newVReg(x.type)); mem(a, late: true)
            end()
        }
    }

    // MARK: Calls

    private func passFixed(_ v: Int32, _ p: CgParam, _ sig: CgSignature) -> Int32 {
        if sig.conv == .c && p.type.isInt && p.type.size < 4 && f.constant(v) == nil { return extended(v, signed: p.signed) }
        if sig.conv == .c && p.signed && p.type.size < 4, let n = imm32(v) { return constReg(Int64(UInt32(bitPattern: n))) }
        return reg(v)
    }

    private func stackArguments(_ x: CgInst, _ sig: CgSignature) {
        if sig.stackBytes == 0 { return }
        if m.dynamicStack { begin(CgMInst(.adjustSP, imm: -Int64(sig.stackBytes))); end() }
        else { m.outgoingBytes = max(m.outgoingBytes, sig.stackBytes) }
        for (k, l) in sig.argLocs.enumerated() where l.reg < 0 {
            let v = f.pool[Int(x.poolStart) + k], p = sig.params[k]
            var a = CgAddr(kind: .outArg, disp: l.offset)
            if p.kind == .byval {
                var at: Int32 = 0
                while at < p.size {
                    let n: Int32 = p.size - at >= 8 ? 8 : p.size - at >= 4 ? 4 : p.size - at >= 2 ? 2 : 1
                    let t: CgType = n == 8 ? .i64 : n == 4 ? .i32 : n == 2 ? .i16 : .i8
                    let r = newVReg(t)
                    loadInto(r, t, address(v, Int64(at)))
                    a.disp = l.offset + at
                    begin(CgMInst(.store, size: Int(n))); o(.use, r); mem(a); end()
                    at += n
                }
            } else if sig.conv == .c && p.type.isInt && p.type.size < 4 {
                let r = passFixed(v, p, sig)
                begin(CgMInst(.store, size: 4)); o(.use, r); mem(a); end()
            } else {
                store(v, a)
            }
        }
    }

    private func fixedArguments(_ x: CgInst, _ sig: CgSignature, _ args: [Int32]) {
        for (k, l) in sig.argLocs.enumerated() where l.reg >= 0 { o(.useFixed, args[k], Int(l.reg)) }
    }
    private func argumentRegs(_ x: CgInst, _ sig: CgSignature) -> [Int32] {
        var args: [Int32] = []
        args.reserveCapacity(sig.params.count)
        for (k, l) in sig.argLocs.enumerated() {
            args.append(l.reg >= 0 ? passFixed(f.pool[Int(x.poolStart) + k], sig.params[k], sig) : -1)
        }
        return args
    }

    private func lowerCall(_ x: CgInst) throws(CgError) {
        let sig = module.signatures[Int(x.b)]
        let coroutine = x.op == .cobegin || x.op == .cobeginind
        stackArguments(x, sig)
        let args = argumentRegs(x, sig)
        if x.a < 0 {
            begin(CgMInst(.call)); cur.ref = x.sym
            callOperands(x, sig, args, coroutine)
        } else if let l = sinkableLoad(x.a, size: 8) {
            begin(CgMInst(.callM))
            callOperands(x, sig, args, coroutine)
            mem(address(l.a, l.imm))
        } else {
            begin(CgMInst(.callR))
            o(.useAny, reg(x.a))
            callOperands(x, sig, args, coroutine)
        }
        end()
        if sig.canThrow {
            seq[seq.count - 1].keepFlags = true
            let k = Int32(sig.results.count)
            if wanted(x, k) { begin(CgMInst(.setcc, cc: 2)); o(.def, dst(x, k)); end() }
        }
        if sig.stackBytes > 0 && m.dynamicStack && !coroutine {
            begin(CgMInst(.adjustSP, imm: Int64(sig.stackBytes)))
            cur.keepFlags = sig.canThrow
            end()
        }
    }
    private func callOperands(_ x: CgInst, _ sig: CgSignature, _ args: [Int32], _ coroutine: Bool) {
        fixedArguments(x, sig, args)
        var clobbers = CgReg.callerSaved
        if f.noSSE { clobbers &= CgReg.allGPR }
        for (k, l) in sig.resultLocs.enumerated() where wanted(x, Int32(k)) {
            o(.defFixed, vregOf[x.result + Int32(k)], Int(l.reg))
            clobbers &= ~(1 << UInt32(l.reg))
        }
        if coroutine {
            let n = Int32(sig.results.count)
            for k in 0..<2 where wanted(x, n + Int32(k)) {
                o(.defFixed, vregOf[x.result + n + Int32(k)], 10 + k)
                clobbers &= ~(1 << UInt32(10 + k))
            }
        }
        cur.clobbers = clobbers
    }

    /// `ret`'s cc for a function that can't throw.
    private var quietCarry: Int { f.clearsCarry && f.signature.conv == .swallow && !f.signature.isCoroutine ? 1 : 0 }

    private func lowerTailCall(_ x: CgInst) throws(CgError) {
        let sig = module.signatures[Int(x.b)], own = f.signature
        var ok = sig.stackBytes == 0 && !m.dynamicStack
        for (k, p) in sig.params.enumerated() where p.kind == .selfContext {
            // r13 must come back to our caller unchanged.
            let v = f.pool[Int(x.poolStart) + k]
            var same = false
            for (j, q) in own.params.enumerated() where q.kind == .selfContext && v == f.arg(j) { same = true }
            if !same { ok = false }
        }
        if ok {
            let args = argumentRegs(x, sig)
            let target = x.a >= 0 ? reg(x.a) : -1
            begin(CgMInst(x.a >= 0 ? .tailR : .tail)); cur.ref = x.sym
            fixedArguments(x, sig, args)
            if target >= 0 { o(.useFixed, target, 11) }
            end()
            return
        }
        // Call, then return the results straight from their registers.
        stackArguments(x, sig)
        let args = argumentRegs(x, sig)
        if x.a >= 0 { begin(CgMInst(.callR)); o(.useAny, reg(x.a)) } else { begin(CgMInst(.call)); cur.ref = x.sym }
        fixedArguments(x, sig, args)
        var clobbers = CgReg.callerSaved
        if f.noSSE { clobbers &= CgReg.allGPR }
        var regs: [Int32] = []
        for (k, l) in sig.resultLocs.enumerated() {
            let r = newVReg(sig.results[k])
            regs.append(r)
            o(.defFixed, r, Int(l.reg))
            clobbers &= ~(1 << UInt32(l.reg))
        }
        cur.clobbers = clobbers
        cur.keepFlags = sig.canThrow
        end()
        var flag: Int32 = -1
        if sig.canThrow { flag = newVReg(.i1); begin(CgMInst(.setcc, cc: 2)); o(.def, flag); end() }
        if sig.stackBytes > 0 && m.dynamicStack { begin(CgMInst(.adjustSP, imm: Int64(sig.stackBytes))); end() }
        begin(CgMInst(.ret, cc: flag >= 0 ? 3 : quietCarry))
        for (k, l) in sig.resultLocs.enumerated() { o(.useFixed, regs[k], Int(l.reg)) }
        if flag >= 0 { o(.useFixed, flag, 11) }
        end()
    }

    // MARK: Control flow

    /// The block to jump to for an edge from the current block, making one
    /// for the edge if moves on it would have nowhere to go. finish() gives
    /// that block its jump.
    private func edge(_ target: Int32, _ args: Int32, _ count: Int32) -> Int32 {
        if count == 0 && cfg.predStart[target + 1] - cfg.predStart[target] == 1 { return target }
        var t = CgTempBlock()
        t.depth = min(cfg.loopDepth[curBlock], cfg.loopDepth[target])
        t.cold = temp[curBlock].cold || cfg.cold[target]
        t.succStart = Int32(tempSuccs.count); t.succCount = 1
        tempSuccs.append(target)
        edgeArguments(&t, target, args, count)
        temp.append(t)
        return Int32(temp.count - 1)
    }
    private func edgeArguments(_ t: inout CgTempBlock, _ target: Int32, _ args: Int32, _ count: Int32) {
        t.argStart = Int32(tempArgs.count)
        let blk = f.blocks[target]
        for k in 0..<count {
            let p = blk.paramStart + k
            if uses[p] == 0 { continue }
            if vregOf[p] < 0 {
                // A loop's header comes later: its parameter is wanted if used.
                if cfg.position[target] > cfg.position[curBlock] { continue }
                vregOf[p] = newVReg(f.values[p].type)
            }
            tempArgs.append(vregOf[p]); tempArgs.append(reg(f.pool[args + k]))
        }
        t.argCount = Int32(tempArgs.count) - t.argStart
    }
    private func jump(_ target: Int32) { begin(CgMInst(.jmp, imm: Int64(target))); end() }

    private func branch(_ c: CgCond, _ t: Int32, _ e: Int32) {
        if c.second == 255 {
            begin(CgMInst(.jcc, cc: Int(c.cc), imm: Int64(t))); end()
        } else if c.both {
            begin(CgMInst(.jcc, cc: Int(c.cc ^ 1), imm: Int64(e))); end()
            begin(CgMInst(.jcc, cc: Int(c.second ^ 1), imm: Int64(e))); end()
            jump(t)
            return
        } else {
            begin(CgMInst(.jcc, cc: Int(c.cc), imm: Int64(t))); end()
            begin(CgMInst(.jcc, cc: Int(c.second), imm: Int64(t))); end()
        }
        jump(e)
    }

    private func setSuccs(_ list: [Int32]) {
        temp[curBlock].succStart = Int32(tempSuccs.count)
        temp[curBlock].succCount = Int32(list.count)
        for s in list { tempSuccs.append(s) }
    }

    private func lowerSwitch(_ x: CgInst) {
        let at = x.poolStart, n = f.pool[at + 1]
        var succs: [Int32] = []
        func target(_ b: Int32) -> Int32 {
            if edgeOf[b] >= 0 { return edgeOf[b] }
            // One block per distinct target, however many cases go there.
            let e = edge(b, 0, 0)
            edgeOf[b] = e
            succs.append(e)
            return e
        }
        let d = target(f.pool[at])
        let first = Int32(m.switchCases.count)
        let mask: Int64 = x.type == .i64 ? -1 : (1 << Int64(x.type.size * 8)) - 1
        var list: [CgSwitchCase] = []
        list.reserveCapacity(Int(n))
        for k in 0..<n { list.append(CgSwitchCase(value: f.cases[Int(x.imm) + Int(k)] & mask, target: target(f.pool[at + 2 + k]))) }
        edgeOf[f.pool[at]] = -1
        for k in 0..<n { edgeOf[f.pool[at + 2 + k]] = -1 }
        setSuccs(succs)
        if n == 0 || succs.count == 1 { jump(d); return }
        list.sort { UInt64(bitPattern: $0.value) < UInt64(bitPattern: $1.value) }
        for c in list { m.switchCases.append(c) }
        let low = list[0].value, high = list[list.count - 1].value
        let span = UInt64(bitPattern: high) &- UInt64(bitPattern: low)
        m.switches.append(CgSwitch(first: first, count: n, defaultTarget: d, low: low, high: high))
        let id = Int32(m.switches.count - 1)
        let v = extended(x.a, signed: false)
        let size = x.type == .i64 ? 8 : 4
        // Tables sit after the code, where wld's check for SIMD in functions
        // that must have none (it walks the bytes) would trip over them.
        if n >= 5 && span < UInt64(n) * 4 + 8 && !f.noSSE {
            begin(CgMInst(.switchTable, size: size)); cur.ref = id
            o(.useLate, v); o(.defEarly, newVReg(.i64)); o(.defEarly, newVReg(.i64))
        } else {
            begin(CgMInst(.switchTree, size: size)); cur.ref = id
            o(.useLate, v); o(.defEarly, newVReg(.i64))
        }
        end()
    }

    // MARK: Machine operations

    private func lowerMachine(_ x: CgInst) {
        let op = CgMachine(rawValue: x.aux)!
        func r(_ v: Int32) -> Int32 { reg(v) }
        let regs = (x.a >= 0 ? reg(x.a) : -1, x.b >= 0 ? reg(x.b) : -1, x.c >= 0 ? reg(x.c) : -1)
        var i = CgMInst(.machine, sub: Int(x.aux), imm: x.imm)
        switch op {
        case .outb, .outw, .outl: begin(i); o(.useFixed, regs.0, 2); o(.useFixed, regs.1, 0)
        case .inb, .inw, .inl: begin(i); o(.defFixed, dst(x), 0); o(.useFixed, regs.0, 2)
        case .invlpg, .lidt, .lgdt, .sidt, .sgdt, .ltr, .loadss, .writecr0, .writecr3, .writecr4, .writemxcsr:
            begin(i); o(.use, regs.0)
        case .readtr, .readcs, .readss, .readcr0, .readcr2, .readcr3, .readcr4, .readflags, .readmxcsr, .readgs:
            begin(i); o(.def, dst(x))
        case .rdtsc: i.clobbers = 1 << 2; begin(i); o(.defFixed, dst(x), 0)
        case .rdmsr: i.clobbers = 1 << 2; begin(i); o(.defFixed, dst(x), 0); o(.useFixed, regs.0, 1)
        case .wrmsr: i.clobbers = 1 << 2; begin(i); o(.useFixed, regs.0, 1); o(.useFixed, regs.1, 0)
        case .cpuid:
            begin(i)
            o(.defFixed, dst(x, 0), 0); o(.defFixed, dst(x, 1), 3); o(.defFixed, dst(x, 2), 1); o(.defFixed, dst(x, 3), 2)
            o(.useFixed, regs.0, 0); o(.useFixed, regs.1, 1)
        case .rdrand, .rdseed: begin(i); o(.def, dst(x, 0)); o(.def, dst(x, 1))
        case .switchstack:
            i.clobbers = 1 << 5            // rbp is zeroed before the call
            begin(i); o(.useLate, regs.0); o(.useLate, regs.1); o(.useFixed, regs.2, 7)
        case .syscall:
            let where_ = [0, 7, 6, 2, 10, 8, 9]
            var args: [Int32] = []
            for k in 0..<x.poolCount { args.append(reg(f.pool[x.poolStart + k])) }
            i.clobbers = 1 << 1 | 1 << 11
            begin(i); o(.defFixed, dst(x), 0)
            for (k, a) in args.enumerated() { o(.useFixed, a, where_[k]) }
        default: begin(i)
        }
        end()
    }

    // MARK: The big switch

    private func lower(_ x: CgInst) throws(CgError) {
        switch x.op {
        case .iconst, .fconst, .vzero, .symaddr, .symabs: break      // rematerialised
        case .slotaddr:
            let s = f.slots[x.a]
            if s.align <= 16 { break }
            // The frame is only 16-byte aligned: round up inside a bigger slot.
            let t = newVReg(.i64), u = newVReg(.i64)
            lea(t, CgAddr(kind: .slot, disp: s.align - 1, ref: x.a))
            aluRI(4, 8, x.imm == 0 ? dst(x) : u, t, -s.align)
            if x.imm != 0 {
                if let n = Int32(exactly: x.imm) { aluRI(0, 8, dst(x), u, n) } else { aluRR(0, 8, dst(x), u, constReg(x.imm)) }
            }
        case .add: lowerAdd(x)
        case .sub:
            let d = dst(x), size = x.type == .i64 ? 8 : 4
            if let c = f.constant(x.a), c == 0 {
                begin(CgMInst(.unary, size: size, sub: 3)); o(.defReuse, d); o(.useGap, reg(x.b)); end()
            } else if let c = imm32(x.b), c != Int32.min, x.type.size >= 4, isWanted(x.a) {
                lea(d, CgAddr(base: x.a, disp: -c), size)
            } else {
                alu(5, size, x, d, commutes: false, exact: x.type.size >= 4)
            }
        case .and where x.type != .v128: lowerAnd(x)
        case .or where x.type != .v128, .xor where x.type != .v128:
            if x.op == .xor, x.type != .i1, let c = imm32(x.b), c == -1 {
                begin(CgMInst(.unary, size: x.type == .i64 ? 8 : 4, sub: 2)); o(.defReuse, dst(x)); o(.useGap, reg(x.a)); end()
            } else {
                alu(x.op == .or ? 1 : 6, x.type == .i64 ? 8 : 4, x, dst(x), commutes: true, exact: x.type.size >= 4)
            }
        case .and, .or, .xor:
            begin(CgMInst(.flogic, size: 16, sub: x.op == .and ? 0x54 : x.op == .or ? 0x56 : 0x57))
            let d = dst(x), a = reg(x.a), b = reg(x.b)
            o(.defReuse, d); o(.useGap, a); o(.use, b); end()
        case .mul: lowerMul(x)
        case .shl, .lshr, .ashr, .rotl: lowerShift(x)
        case .fshl, .fshr:
            let left = x.op == .fshl, size = x.type.size
            let d = dst(x), a = reg(left ? x.a : x.b), b = reg(left ? x.b : x.a)
            if let c = f.constant(x.c) {
                begin(CgMInst(.shldRI, size: size, sub: left ? 1 : 0, imm: c & Int64(size * 8 - 1)))
                o(.defReuse, d); o(.useGap, a); o(.use, b); end()
            } else {
                let n = reg(x.c)
                begin(CgMInst(.shldRC, size: size, sub: left ? 1 : 0))
                o(.defReuse, d); o(.useGap, a); o(.use, b); o(.useFixed, n, 1); end()
            }
        case .sdiv, .udiv, .srem, .urem: lowerDiv(x)
        case .umulhi, .smulhi: mulWide(x, lo: newVReg(x.type), hi: dst(x), size: x.type.size, signed: x.op == .smulhi)
        case .udivwide:
            let q = dst(x, 0), r = dst(x, 1), lo = reg(x.a), hi = reg(x.b), d = reg(x.c)
            begin(CgMInst(.div, size: 8, sub: 6, cc: 1))
            o(.defFixed, q, 0); o(.defFixed, r, 2); o(.useFixed, lo, 0); o(.useAnyLate, d); o(.useFixed, hi, 2)
            end()
        case .umulwide, .smulwide: mulWide(x, lo: dst(x, 0), hi: dst(x, 1), size: 8, signed: x.op == .smulwide)
        case .saddo, .uaddo, .ssubo, .usubo, .smulo, .umulo:
            let cc = lowerChecked(x)
            if wanted(x, 1) { setcc(dst(x, 1), CgCond(cc: cc)) }
        case .add128, .sub128, .uadd128o, .usub128o, .sadd128o, .ssub128o:
            let cc = lower128(x)
            if x.resultCount > 2 && wanted(x, 2) { setcc(dst(x, 2), CgCond(cc: cc)) }
        case .neg, .not:
            begin(CgMInst(.unary, size: x.type == .i64 ? 8 : 4, sub: x.op == .neg ? 3 : 2))
            let d = dst(x), a = reg(x.a)
            o(.defReuse, d); o(.useGap, a); end()
        case .bswap:
            begin(CgMInst(.unary, size: x.type.size, sub: x.type == .i16 ? 9 : 8))
            let d = dst(x), a = reg(x.a)
            o(.defReuse, d); o(.useGap, a); end()
        case .ctlz, .cttz, .ctpop: bitCount(x)
        case .zext, .sext, .trunc, .bitcast, .sitofp, .uitofp, .fptosi, .fptoui, .fpext, .fptrunc: lowerConversion(x)
        case .icmp: setcc(dst(x), compare(x, loads: true))
        case .fcmp: setcc(dst(x), compareFloat(x, loads: true))
        case .select: try lowerSelect(x)
        case .fadd: farith(x, 0x58, commutes: true)
        case .fmul: farith(x, 0x59, commutes: true)
        case .fsub: farith(x, 0x5c, commutes: false)
        case .fdiv: farith(x, 0x5e, commutes: false)
        case .fneg: flogicMask(dst(x), reg(x.a), 0x57, x.type, sign: true)
        case .fabs: flogicMask(dst(x), reg(x.a), 0x54, x.type, sign: false)
        case .fcopysign:
            let p = newVReg(x.type), q = newVReg(x.type)
            flogicMask(p, reg(x.a), 0x54, x.type, sign: false)
            flogicMask(q, reg(x.b), 0x54, x.type, sign: true)
            begin(CgMInst(.flogic, size: 16, sub: 0x56)); o(.defReuse, dst(x)); o(.useGap, p); o(.use, q); end()
        case .fsqrt:
            begin(CgMInst(.fsqrt, size: x.type.size)); let d = dst(x), a = reg(x.a); o(.def, d); o(.useAny, a); end()
        case .fround:
            begin(CgMInst(.fround, size: x.type.size, imm: Int64(x.aux))); let d = dst(x), a = reg(x.a); o(.def, d); o(.useAny, a); end()
        case .load, .atomicload:
            loadInto(dst(x), x.type, address(x.a, x.imm))
        case .store: if x.volatile || !readModifyWrite(x) { store(x.b, address(x.a, x.imm)) }
        case .fill:
            var i = CgMInst(.fill, size: x.type.size)
            i.clobbers = 1 << 7 | 1 << 1
            let to = reg(x.a), n = reg(x.c), v = reg(x.b)
            begin(i); o(.useFixed, to, 7); o(.useFixed, v, 0)
            if x.type == .i64 { o(.useFixed, n, 1) } else { o(.useLate, n) }
            end()
        case .lea:
            var a = CgAddr(base: x.a, index: x.b, scale: log2(Int64(x.aux)))
            if x.b >= 0 {
                if let n = Int32(exactly: x.imm) { a.disp = n; foldIndex(&a) }
                else {
                    let t = newVReg(.i64)
                    lea(t, a)
                    aluRR(0, 8, dst(x), t, constReg(x.imm))
                    break
                }
            } else { a = address(x.a, x.imm) }
            if a.kind == .reg && a.index < 0 && a.indexVReg < 0 {
                if a.disp == 0 { copy(dst(x), reg(a.base)) }
                else if isWanted(a.base) { lea(dst(x), a) }
                else { aluRI(0, 8, dst(x), reg(a.base), a.disp) }
            } else if a.kind == .reg && a.scale == 0 && a.disp == 0 && !(isWanted(a.base) && (a.index < 0 || isWanted(a.index))) {
                var p = reg(a.base), q = a.index >= 0 ? reg(a.index) : a.indexVReg
                if p == q { lea(dst(x), a); break }
                if isWanted(a.base) { swap(&p, &q) }
                aluRR(0, 8, dst(x), p, q)
            } else { lea(dst(x), a) }
        case .atomicstore:
            if x.aux == CgOrder.seqcst.rawValue {
                begin(CgMInst(.xchg, size: x.type.size)); let v = reg(x.b)
                o(.defReuse, newVReg(x.type)); o(.useGap, v); mem(address(x.a, 0)); end()
            } else { store(x.b, address(x.a, 0)) }
        case .atomicrmw: lowerRMW(x)
        case .cmpxchg:
            lowerCmpxchg(x)
            if wanted(x, 1) { begin(CgMInst(.setcc, cc: 4)); o(.def, dst(x, 1)); end() }
        case .fence: if x.aux == CgOrder.seqcst.rawValue { begin(CgMInst(.mfence)); end() }
        case .barrier: break
        case .alloca:
            begin(CgMInst(.alloca, size: 8, imm: x.imm)); let d = dst(x), n = reg(x.a); o(.defEarly, d); o(.useAny, n); end()
        case .stacksave: begin(CgMInst(.saveSP)); o(.def, dst(x)); end()
        case .stackrestore: let v = reg(x.a); begin(CgMInst(.restoreSP)); o(.use, v); end()
        case .call, .callind, .cobegin, .cobeginind: try lowerCall(x)
        case .coend:
            let sig = module.signatures[Int(x.c)], t0 = reg(x.a), t1 = reg(x.b)
            var i = CgMInst(.coend, imm: x.imm)
            i.clobbers = f.noSSE ? CgReg.callerSaved & CgReg.allGPR : CgReg.callerSaved
            begin(i); o(.useFixed, t1, 11); o(.useAnyLate, t0); end()
            if sig.stackBytes > 0 { begin(CgMInst(.adjustSP, imm: Int64(sig.stackBytes))); end() }
        case .machine: lowerMachine(x)
        case .trapif:
            if let c = f.constant(x.a) {
                if c != 0 { begin(CgMInst(.trap)); end() }
                break
            }
            var c = try condition(x.a)
            if c.second != 255 && c.both {
                let t = newVReg(.i1)
                setcc(t, c)
                begin(CgMInst(.testRI, size: 1, imm: 1)); o(.useAny, t); end()
                c = CgCond(cc: 5)
            }
            begin(CgMInst(.trapcc, cc: Int(c.cc), imm: Int64(curInst))); end()
            if c.second != 255 { begin(CgMInst(.trapcc, cc: Int(c.second), imm: Int64(curInst))); end() }
        case .jump:
            let t = f.pool[x.poolStart]
            var b = temp[curBlock]
            edgeArguments(&b, t, x.poolStart + 2, f.pool[x.poolStart + 1])
            temp[curBlock] = b
            setSuccs([t])
            jump(t)
        case .br:
            let p1 = x.poolStart, n1 = f.pool[p1 + 1], p2 = p1 + 2 + n1, n2 = f.pool[p2 + 1]
            let t = f.pool[p1], e = f.pool[p2]
            if let c = f.constant(x.a), n1 == 0, n2 == 0, c == 0 || c == 1, cfg.predStart[t] >= 0 {
                // Keep the dead edge out of the way without changing the CFG.
                let te = edge(t, p1 + 2, 0), ee = edge(e, p2 + 2, 0)
                setSuccs(t == e && te == ee ? [te] : [te, ee])
                jump(c == 1 ? te : ee)
                break
            }
            if t == e && n1 == 0 && n2 == 0 {
                let te = edge(t, p1 + 2, 0)
                setSuccs([te])
                jump(te)
                break
            }
            // The arguments' registers are asked for first: they are read
            // after the branch.
            let te = edge(t, p1 + 2, n1), ee = edge(e, p2 + 2, n2)
            setSuccs([te, ee])
            branch(try condition(x.a), te, ee)
        case .switch_: lowerSwitch(x)
        case .ret:
            var first = x
            first.op = .ret
            retFrom(first)
        case .yield:
            let te = edge(x.b, 0, 0), ue = edge(x.c, 0, 0)
            setSuccs([te, ue])
            let sig = f.signature
            var regs: [Int32] = []
            for k in 0..<x.poolCount { regs.append(reg(f.pool[x.poolStart + k])) }
            var i = CgMInst(.yield)
            i.clobbers = (CgReg.allGPR & ~(1 << 0) & ~(1 << 5)) | (f.noSSE ? 0 : CgReg.allXMM)
            begin(i)
            for (k, l) in sig.resultLocs.enumerated() { o(.useFixed, regs[k], Int(l.reg)) }
            let flag = newVReg(.i32)
            o(.defFixed, flag, 0); end()
            begin(CgMInst(.testRR, size: 4)); o(.useAny, flag); o(.use, flag); end()
            branch(CgCond(cc: 4), te, ue)
        case .tailcall, .tailcallind: try lowerTailCall(x)
        case .trap: begin(CgMInst(.trap)); end()
        }
    }

    private func retFrom(_ x: CgInst) {
        let sig = f.signature
        var cc = quietCarry, flag: Int32 = -1
        if x.a >= 0 {
            if let c = f.constant(x.a) { cc = c == 0 ? 1 : 2 } else { cc = 3; flag = reg(x.a) }
        }
        var regs: [Int32] = []
        if !sig.isCoroutine { for k in 0..<sig.resultLocs.count { regs.append(reg(f.pool[Int(x.poolStart) + k])) } }
        begin(CgMInst(.ret, cc: cc))
        for k in 0..<regs.count { o(.useFixed, regs[k], Int(sig.resultLocs[k].reg)) }
        if flag >= 0 { o(.useFixed, flag, 11) }
        end()
    }
}
