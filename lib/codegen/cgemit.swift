// lib/codegen: from allocated machine instructions to bytes: frames, the
// allocator's moves, block order and branches, through lib/asm's emitter.
//
// # Frames
//
//   incoming stack arguments
//   return address
//   [saved rbp, if there is a frame pointer]
//   saved callee-saved registers (only those used)
//   spill slots and stack slots
//   outgoing stack arguments          <- rsp, 16-byte aligned
//
// The prologue may come after the entry (frame.swift): blocks before it are "bare".
// rsp stays put after the prologue and everything is addressed from it. In a
// "dynamic" function (allocas, coroutines and their callers) rsp moves:
// the frame is addressed from rbp and stack arguments are pushed around
// each call. There is no red zone: nothing below rsp is ever live, which
// interrupt handlers need.

/// Compiles functions one after another, keeping its buffers.
final class CgCompiler {
    private unowned(unsafe) let module: CgModule
    private let mir = CgMIR()
    private let alloc: CgAllocator
    private let forwarder: CgForwarder
    private let frames: CgFramePlacer
    private let turner: CgLoopTurner
    private var selector: CgSelector? = nil
    private let emitter: CgCodeEmitter

    /// For debugging: sees each function's machine form after allocation.
    var inspect: ((CgFunction, CgMIR, CgVec<CgMove>) -> Void)? = nil

    init(_ module: CgModule) {
        self.module = module
        alloc = CgAllocator(mir)
        forwarder = CgForwarder(mir)
        frames = CgFramePlacer(mir)
        turner = CgLoopTurner(mir, frames)
        emitter = CgCodeEmitter(module, mir, frames)
    }

    func compile(_ f: CgFunction) throws(CgError) {
        let s = selector ?? CgSelector(module, mir, f)
        selector = s
        do throws(CgError) {
            try s.select(f)
            var rbp = module.options.framePointers || mir.dynamicStack
            try alloc.run(noSSE: f.noSSE, framePointer: rbp)
            if !rbp && module.options.optimize && alloc.usedCalleeSaved & (1 << 5) != 0 && frameUses() > module.options.frameBaseUses {
                // Its frame is worth a register: once more without rbp, for the emitter.
                try s.select(f)
                rbp = true
                try alloc.run(noSSE: f.noSSE, framePointer: true)
            }
            if module.options.optimize { forwarder.run(alloc.moves, slots: alloc.slotSizes, place: { alloc.parameterLocation($0) }, home: { alloc.slot(of: $0) }) }
            frames.run(alloc.moves, saved: module.options.optimize && !module.options.framePointers ? alloc.usedCalleeSaved : nil)
            if frames.start != 0 { module.stats.lateFrames += 1; module.stats.copiedReturns += frames.copies }
            if module.options.optimize { turner.run(alloc.moves); module.stats.turnedTests += turner.tests; module.stats.hoistedMoves += turner.hoisted }
            inspect?(f, mir, alloc.moves)
            if module.options.check {
                let c = CgChecker(mir)
                for k in 0..<mir.params.count { c.paramLoc[mir.params[k]] = alloc.parameterLocation(mir.params[k]) }
                try c.check(alloc.moves, slots: alloc.slotSizes, reserved: rbp ? 1 << 5 : 0, saved: alloc.usedCalleeSaved, frames)
            }
            try emitter.emit(f, alloc)
        } catch {
            throw CgError("\(module.symbols[Int(f.symbol)].name): \(error.message)")
        }
    }

    /// How many operands are in the frame.
    private func frameUses() -> Int {
        var n = 0
        for i in 0..<mir.insts.count where mir.insts[i].memKind == .slot { n += 1 }
        for k in 0..<mir.operands.count where mir.operands[k].loc >= cgSlotBase { n += 1 }
        for k in 0..<alloc.moves.count { if alloc.moves[k].src >= cgSlotBase { n += 1 }; if alloc.moves[k].dst >= cgSlotBase { n += 1 } }
        return n
    }

    /// Bytes of working storage, for the tests.
    var bytesReserved: Int { mir.bytesReserved + alloc.bytesReserved }
}

final class CgCodeEmitter {
    private unowned(unsafe) let module: CgModule
    private let m: CgMIR
    private let e = AsmEmitter()
    private let frames: CgFramePlacer
    private let resolver = CgMoveResolver()
    private let placer: CgPlacer
    private let slotOffset = CgVec<Int32>(), spillOffset = CgVec<Int32>()
    /// Per block: where jumps to it go, its first move, and whether it has any.
    private let thread = CgVec<Int32>(), moveAt = CgVec<Int32>(), hasMoves = CgVec<Bool>()
    private var frameSize: Int32 = 0        // what the prologue subtracts from rsp
    private var pushed: Int32 = 0           // bytes of pushes, with rbp
    private var saved: [Int] = []
    private var usesRBP = false, dynamic = false
    /// rbp is `bias` bytes above rsp and the frame is addressed from it.
    private var basedOnRBP = false, bias: Int32 = 0
    private var carry = false
    /// The carry flag differs between the returns, and an epilogue is worth a jump.
    private var hasTwoReturns = false
    private let slotUses = CgVec<Int32>()
    /// The block that is being written has no frame.
    private var bare = false
    private var adjust: Int32 = 0           // bytes pushed at the moment
    private var trapLabel: Int32 = -1
    private var traps: [(label: Int32, inst: Int32)] = []
    private var moves: CgVec<CgMove>

    init(_ module: CgModule, _ m: CgMIR, _ frames: CgFramePlacer) { self.module = module; self.m = m; self.frames = frames; moves = CgVec<CgMove>(); placer = CgPlacer(m) }

    // MARK: The function

    func emit(_ f: CgFunction, _ alloc: CgAllocator) throws(CgError) {
        moves = alloc.moves
        e.reset()
        adjust = 0; trapLabel = -1; traps.removeAll()
        layoutFrame(f, alloc)
        resolver.prepare(slots: alloc.slotSizes.count)
        let nb = m.blocks.count
        e.newLabels(nb)
        threadJumps()

        placer.run(thread)

        bare = frames.start != 0
        if !bare { prologue() }
        hasTwoReturns = returnsDiffer()
        for k in 0..<placer.sequence.count {
            let b = placer.sequence[k], blk = m.blocks[b]
            e.bind(b)
            bare = frames.isBare(b)
            if b == frames.start && b != 0 { prologue(); e.mark() }
            let follower = k + 1 < placer.sequence.count ? placer.sequence[k + 1] : -1
            let end = blk.first + blk.count
            var i = blk.first, mv = Int(moveAt[b])
            while i < end {
                let x = m.insts[i]
                e.mark()
                addSource = -1
                if mv < moves.count && moves[mv].gap == 2 * i { mv = gap(mv, flags: x.readsFlags || (x.op == .head && x.keepFlags), addAt: isPlainAdd(i) ? i : -1); e.mark() }
                if x.op == .jcc && i + 2 == end && thread[Int32(x.imm)] == follower {
                    // The taken side comes next: test the opposite.
                    e.jcc(x.cc ^ 1, thread[Int32(m.insts[i + 1].imm)])
                    break
                }
                if x.op == .jcc && i + 2 == end && thread[Int32(m.insts[i + 1].imm)] != follower && isRound(b, m.insts[i + 1], x) {
                    // Neither does: the way around the loop gets the condition, the way out the jump.
                    e.jcc(x.cc ^ 1, thread[Int32(m.insts[i + 1].imm)])
                    e.endWithJump(thread[Int32(x.imm)], isNext: false)
                    if placer.isWritten(thread[Int32(x.imm)], by: k) { module.stats.jumpsBack += 1 }
                    break
                }
                carry = (x.op == .aluRI) && readsCarry(after: i)
                switch x.op {
                case .jmp where i + 1 == end:
                    let to = thread[Int32(x.imm)]
                    e.endWithJump(to, isNext: to == follower)
                    if to != follower && placer.isWritten(to, by: k) { module.stats.jumpsBack += 1 }
                case .ret, .tail, .tailR, .trap: inst(x); e.end()
                default: inst(x)
                }
                if mv < moves.count && moves[mv].gap == 2 * i + 1 {
                    e.mark()
                    mv = gap(mv, flags: x.keepFlags || (i + 1 < end && m.insts[i + 1].readsFlags))
                }
                i += 1
            }
        }
        // Unemitted blocks still need a bound label.
        for b in 0..<nb where thread[b] != Int32(b) { e.bind(Int32(b)) }
        if trapLabel >= 0 { e.bind(trapLabel); e.ud2() }
        for t in traps { e.bind(t.label); e.ud2() }
        if module.options.mergeTails { e.mergeTails(); e.threadJumps() }
        if !e.finish() { throw CgError("a label was never placed, or the function is over 1 GiB") }
        for t in traps { module.trapSites.append(CgTrapSite(symbol: f.symbol, offset: Int32(e.offset(of: t.label)), inst: t.inst)) }
        try write(f)

        module.stats.functions += 1
        module.stats.irInsts += f.insts.count
        module.stats.machineInsts += m.insts.count
        module.stats.codeBytes += e.code.count
        module.stats.virtualRegisters += m.vregs.count
        module.stats.segments += alloc.segmentCount
        module.stats.spilledValues += alloc.spilled
        module.stats.reloads += alloc.reloads
        module.stats.moves += moves.count
        module.stats.rematerialised += alloc.remats
        module.stats.frameBytes += Int(frameSize + pushed)
    }

    /// The jump stays in the loop of `b`, and the condition leaves it.
    private func isRound(_ b: Int32, _ jump: CgMInst, _ x: CgMInst) -> Bool {
        let stay = m.blocks[thread[Int32(jump.imm)]], out = m.blocks[thread[Int32(x.imm)]]
        return module.options.optimize && stay.depth == m.blocks[b].depth && !stay.cold && (out.depth < stay.depth || out.cold)
    }

    /// inc and dec leave the carry flag as it was: whether somebody wants what `add` puts there.
    private func readsCarry(after i: Int32) -> Bool {
        var j = i + 1, some = false
        let n = Int32(m.insts.count)
        while j < n && m.insts[j].op == .head && m.insts[j].keepFlags { j += 1 }
        while j < n && m.insts[j].readsFlags {
            let y = m.insts[j]
            some = true
            if y.op == .aluRR || y.op == .aluRI || (y.cc & 15) >> 1 == 1 || (y.cc & 15) >> 1 == 3 { return true }
            j += 1
        }
        return !some && m.insts[i].keepFlags
    }

    private func write(_ f: CgFunction) throws(CgError) {
        try module.markDefined(f.symbol)
        let o = module.object
        let canMerge = module.options.mergeFunctions && module.options.optimize && f.section == nil && !f.retain
        if canMerge, let s = same(f) {
            o.define(module.symbols[Int(f.symbol)].object, section: s, value: 0, size: UInt64(e.code.count), type: asmSTT_FUNC)
            module.stats.mergedFunctions += 1; module.stats.mergedBytes += e.code.count
            return
        }
        let name = module.symbols[Int(f.symbol)].name, obj = module.symbols[Int(f.symbol)].object
        let flags = asmSHF_ALLOC | asmSHF_EXECINSTR | (f.retain ? asmSHF_GNU_RETAIN : 0)
        let s: Int32
        if let sec = f.section { s = o.section(sec, type: asmSHT_PROGBITS, flags: flags, align: f.align) }
        else { s = o.section(prefix: ".text.", symbol: obj, name: name, type: asmSHT_PROGBITS, flags: flags, align: f.align) }
        o.append(s, e.code.base, e.code.count)
        for k in 0..<e.relocs.count {
            let r = e.relocs[k]
            o.reloc(s, offset: Int(r.offset), type: r.type, symbol: module.symbols[Int(r.symbol)].object, addend: r.addend)
        }
        o.define(obj, section: s, value: 0, size: UInt64(e.code.count), type: asmSTT_FUNC)
        if canMerge { remember(f, s) }
    }

    // MARK: Functions that are the same

    private struct Written { var section: Int32, symbol: Int32, align: Int32, firstReloc: Int32, relocCount: Int32, next: Int32 }
    private var written: [Written] = [], writtenRelocs: [AsmEmitReloc] = []
    /// By hash, the last one written; and what a merged function's symbol is the same as.
    private var writtenAt: [UInt64: Int32] = [:], sameAs: [Int32: Int32] = [:]
    private var codeHash: UInt64 = 0

    /// A relocation in terms of functions that are left: -7 is the function itself.
    private func canonical(_ r: AsmEmitReloc, _ f: CgFunction) -> AsmEmitReloc {
        var x = r
        x.symbol = r.symbol == f.symbol ? -7 : sameAs[r.symbol] ?? r.symbol
        return x
    }
    private func same(_ f: CgFunction) -> Int32? {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        func add(_ v: UInt64) { h = (h ^ v) &* 0x100_0000_01b3; h ^= h >> 29 }
        for k in 0..<e.code.count { add(UInt64(e.code[k])) }
        for k in 0..<e.relocs.count { let r = canonical(e.relocs[k], f); add(UInt64(UInt32(bitPattern: r.symbol))); add(UInt64(bitPattern: r.addend)) }
        codeHash = h
        var at = writtenAt[h] ?? -1, steps = 0
        while at >= 0 && steps < 16 {
            let w = written[Int(at)]
            steps += 1; at = w.next
            if Int(w.relocCount) != e.relocs.count || Int(w.align) < f.align || !module.object.isSection(w.section, e.code.base, e.code.count) { continue }
            var isSame = true
            for k in 0..<e.relocs.count {
                let p = writtenRelocs[Int(w.firstReloc) + k], q = canonical(e.relocs[k], f)
                if p.offset != q.offset || p.type != q.type || p.symbol != q.symbol || p.addend != q.addend { isSame = false; break }
            }
            if isSame { sameAs[f.symbol] = w.symbol; return w.section }
        }
        return nil
    }
    private func remember(_ f: CgFunction, _ s: Int32) {
        written.append(Written(section: s, symbol: f.symbol, align: Int32(f.align), firstReloc: Int32(writtenRelocs.count),
                               relocCount: Int32(e.relocs.count), next: writtenAt[codeHash] ?? -1))
        writtenAt[codeHash] = Int32(written.count - 1)
        for k in 0..<e.relocs.count { writtenRelocs.append(canonical(e.relocs[k], f)) }
    }

    /// Where jumps to each block really go: past blocks that only jump on.
    private func threadJumps() {
        let nb = m.blocks.count
        thread.fill(-1, nb)
        moveAt.fill(0, nb); hasMoves.fill(false, nb)
        var mv = 0
        for b in 0..<nb {
            let x = m.blocks[b], end = 2 * (x.first + x.count)
            let from = mv
            while mv < moves.count && moves[mv].gap < end { mv += 1 }
            moveAt[b] = Int32(from); hasMoves[b] = mv > from
        }
        for b in 0..<nb where thread[b] < 0 {
            var at = Int32(b), steps = 0
            while true {
                let x = m.blocks[at]
                let empty = at != 0 && at != frames.start && x.count == 2 && !hasMoves[at] && m.insts[x.first + 1].op == .jmp
                if !empty || steps > 16 { break }
                at = Int32(m.insts[x.first + 1].imm)
                steps += 1
            }
            thread[b] = at
        }
        // A chain cut short (or an empty endless loop) must end at a block
        // that is emitted.
        for b in 0..<nb where thread[thread[b]] != thread[b] { thread[thread[b]] = thread[b] }
    }

    // MARK: Frame

    private func layoutFrame(_ f: CgFunction, _ alloc: CgAllocator) {
        dynamic = m.dynamicStack
        usesRBP = dynamic || module.options.framePointers
        saved.removeAll()
        for r in [3, 5, 12, 13, 14, 15] where alloc.usedCalleeSaved & (1 << UInt32(r)) != 0 && !(r == 5 && usesRBP) { saved.append(r) }
        pushed = Int32(saved.count * 8 + (usesRBP ? 8 : 0))
        var at: Int32 = dynamic ? 0 : m.outgoingBytes
        // What is used most for its size comes first: short displacements.
        let spills = alloc.slotSizes.count
        spillOffset.fill(-1, spills); slotOffset.fill(-1, f.slots.count)
        slotUses.fill(0, spills + f.slots.count)
        var uses = 0
        for i in 0..<m.insts.count {
            let x = m.insts[i]
            if x.memKind == .slot { slotUses[spills + Int(x.ref)] += 1; uses += 1 }
            for k in x.opStart..<(x.opStart + Int32(x.opCount)) where m.operands[k].loc >= cgSlotBase {
                slotUses[m.operands[k].loc - cgSlotBase] += 1; uses += 1
            }
        }
        for k in 0..<moves.count {
            let v = moves[k]
            if v.src >= cgSlotBase { slotUses[v.src - cgSlotBase] += 1; uses += 1 }
            if v.dst >= cgSlotBase { slotUses[v.dst - cgSlotBase] += 1; uses += 1 }
            let r = m.vregs[v.vreg].remat
            if v.src < 0 && r >= 0 && m.remats[r].kind == .slot { slotUses[spills + Int(m.remats[r].sym)] += 1; uses += 1 }
        }
        var order: [Int32] = []
        for k in 0..<Int32(spills) where alloc.slotSizes[k] != 0 { order.append(k) }
        for k in 0..<Int32(f.slots.count) where slotUses[Int32(spills) + k] > 0 { order.append(Int32(spills) + k) }
        func shape(_ k: Int32) -> (size: Int32, align: Int32) {
            if k < Int32(spills) { return alloc.slotSizes[k] == 2 ? (16, 16) : (8, 8) }
            // More than 16 is made up inside the slot (select's slotaddr).
            let s = f.slots[k - Int32(spills)]
            return (s.align > 16 ? s.size + s.align : s.size, min(s.align, 16))
        }
        func weight(_ k: Int32) -> Int64 { (Int64(slotUses[k]) << 20) / Int64(max(8, shape(k).size)) }
        order.sort { let a = weight($0), b = weight($1); return a != b ? a > b : $0 < $1 }
        // From an rbp above the frame, what is highest is nearest.
        if dynamic { order.reverse() }
        for k in order {
            let s = shape(k)
            at = (at + s.align - 1) & ~(s.align - 1)
            if k < Int32(spills) { spillOffset[k] = at } else { slotOffset[k - Int32(spills)] = at }
            at += s.size
        }
        // rbp, if nothing else is in it, makes each of these a byte shorter, and reaches twice as far.
        basedOnRBP = !usesRBP && alloc.usedCalleeSaved & (1 << 5) == 0 && uses > 12 && module.options.optimize
        bias = at > 128 ? 120 : 0
        if basedOnRBP { pushed += 8 }
        var calls = dynamic
        if !calls { for i in 0..<m.insts.count { switch m.insts[i].op { case .call, .callR, .callM: calls = true; default: break }; if calls { break } } }
        if at > 0 || calls {
            // The return address and the pushes are above; rsp ends up aligned.
            let above = 8 + pushed
            at = ((at + above + 15) & ~15) - above
        }
        frameSize = at
    }

    private func prologue() {
        if usesRBP { e.push(5); e.mov(8, .reg(5), 4) }
        if basedOnRBP { e.push(5) }
        for r in saved { e.push(r) }
        if frameSize == 8 { e.push(0) } else { addSP(-frameSize, flags: false) }
        if basedOnRBP { if bias == 0 { e.mov(8, .reg(5), 4) } else { e.lea(8, 5, .mem(4, bias)) } }
    }
    private func addSP(_ n: Int32, flags: Bool) {
        if n == 0 { return }
        if flags || n > 0 { e.lea(8, 4, .mem(4, n)) } else { e.aluImm(5, 8, .reg(4), -n) }
    }
    /// Saved registers' offset from rbp in a dynamic frame.
    private func savedOffset(_ k: Int) -> Int32 { -8 * Int32(k + 1) }
    /// `r11`: it holds something (the target of a tail call, the threw flag).
    /// Flags are set after this, or `flags`: before it, and they stay.
    private func epilogue(r11: Bool, flags: Bool = false) {
        if bare { return }
        if dynamic {
            for (k, r) in saved.enumerated() { e.movLoad(8, r, .mem(5, savedOffset(k))) }
            e.mov(8, .reg(4), 5)
        } else {
            if frameSize == 8 && !r11 { e.pop(11) }
            else if frameSize != 0 { if flags { e.lea(8, 4, .mem(4, frameSize)) } else { e.aluImm(0, 8, .reg(4), frameSize) } }
            for r in saved.reversed() { e.mark(); e.pop(r) }
        }
        if usesRBP || basedOnRBP { e.mark(); e.pop(5) }
        e.mark()
    }

    private func returnsDiffer() -> Bool {
        if !module.options.mergeTails || !module.options.optimize { return false }
        var size = (frameSize == 0 || frameSize == 8 ? 2 : frameSize < 128 ? 5 : 8) + (basedOnRBP || usesRBP ? 1 : 0), first: UInt8? = nil
        for r in saved { size += dynamic ? 4 : r < 8 ? 1 : 2 }
        if size < 6 { return false }
        for k in 0..<placer.sequence.count {
            if frames.isBare(placer.sequence[k]) { continue }
            let b = m.blocks[placer.sequence[k]]
            for i in b.first..<(b.first + b.count) where m.insts[i].op == .ret {
                if let c = first, c != UInt8(truncatingIfNeeded: m.insts[i].cc) { return true }
                first = UInt8(truncatingIfNeeded: m.insts[i].cc)
            }
        }
        return false
    }

    /// A frame offset (from rsp after the prologue) as an address.
    private func frame(_ off: Int32) -> AsmRM {
        dynamic ? .mem(5, off - frameSize - pushed + 8) : basedOnRBP ? .mem(5, off - bias) : .mem(4, off + adjust)
    }
    private func incoming(_ off: Int32) -> AsmRM {
        dynamic ? .mem(5, 16 + off) : .mem(4, (bare ? 0 : frameSize + pushed) + 8 + off + adjust)
    }
    private func spill(_ loc: Int32, _ plus: Int32 = 0) -> AsmRM { frame(spillOffset[loc - cgSlotBase] + plus) }
    private func place(_ loc: Int32) -> AsmRM { loc < 32 ? .reg(Int(loc) & 15) : spill(loc) }

    // MARK: Moves

    /// Where the operand of an addition still is, instead of in its result: lea. Or -1.
    private var addSource = -1
    private func isPlainAdd(_ i: Int32) -> Bool {
        let x = m.insts[i]
        guard module.options.optimize, x.size >= 4, !x.keepFlags, i + 1 >= Int32(m.insts.count) || !m.insts[i + 1].readsFlags else { return false }
        switch x.op {
        case .aluRI: return (x.sub == 0 && x.imm == Int64(Int32(truncatingIfNeeded: x.imm))) || (x.sub == 5 && x.imm > -0x7fff_ffff && x.imm < 0x7fff_ffff)
        case .aluRR: return x.sub == 0 && loc(x, 2) < 16 && loc(x, 2) != loc(x, 0)
        default: return false
        }
    }

    /// `addAt`: the instruction there is an addition that can be a lea instead of a copy
    /// and an addition: then the copy is left out and `addSource` says where it is from.
    private func gap(_ from: Int, flags: Bool, addAt: Int32 = -1) -> Int {
        var to = from + 1
        let g = moves[from].gap
        while to < moves.count && moves[to].gap == g { to += 1 }
        resolver.resolve(moves, from, to)
        var skip = -1
        if addAt >= 0 {
            // The last copy to the register that is added to, if nothing touches both after it
            let d = loc(m.insts[addAt], 0)
            var k = resolver.steps.count - 1
            while k >= 0 {
                let s = resolver.steps[k]
                if s.dst == d && s.kind == .move { if s.src < 16 { skip = k; addSource = Int(s.src) }; break }
                if s.kind != .move && s.kind != .remat || s.dst == d || s.src == d { break }
                k -= 1
            }
            if skip >= 0 {
                for j in (skip + 1)..<max(skip + 1, resolver.steps.count) where resolver.steps[j].dst == resolver.steps[skip].src { skip = -1; addSource = -1; break }
            }
        }
        for k in 0..<resolver.steps.count where k != skip {
            let s = resolver.steps[k]
            e.mark()
            let t = m.vregs[s.vreg].type
            switch s.kind {
            case .move: move(s.dst, s.src, t, wide: m.vregs[s.vreg].wide)
            case .swap: e.xchg(8, .reg(Int(s.dst)), Int(s.src))
            case .save: push(s.src, t)
            case .restore: pop(s.dst, t)
            case .remat: remat(s.dst, m.remats[m.vregs[s.vreg].remat], flags)
            }
        }
        return to
    }
    private func move(_ d: Int32, _ s: Int32, _ t: CgType, wide: Bool = false) {
        // Up to 32 bits: 4-byte moves are shorter. The upper half, if anyone
        // looks at it (CgVReg.wide), is zero, which a 4-byte move to a
        // register keeps; one to a spill slot would not write it.
        let n = t.size <= 4 && (d < 16 || !wide) ? 4 : 8
        if d < 16 {
            if s < 16 { e.mov(n, .reg(Int(d)), Int(s)) } else { e.movLoad(n, Int(d), place(s)) }
        } else if s < 16 {
            e.mov(n, place(d), Int(s))
        } else if d < 32 {
            if s < 32 { e.sse(0, 0x28, Int(d) - 16, .reg(Int(s) - 16)) } else { fload(t.size, Int(d) - 16, spill(s)) }
        } else if s < 32 {
            fstore(t.size, spill(d), Int(s) - 16)
        } else {
            push(s, t); pop(d, t)
        }
    }
    private func fload(_ size: Int, _ x: Int, _ a: AsmRM) { e.sse(size == 4 ? 0xf3 : size == 8 ? 0xf2 : 0, 0x10, x, a) }
    private func fstore(_ size: Int, _ a: AsmRM, _ x: Int) { e.sse(size == 4 ? 0xf3 : size == 8 ? 0xf2 : 0, 0x11, x, a) }

    private func push(_ s: Int32, _ t: CgType) {
        if s < 16 { e.push(Int(s)); adjust += 8; return }
        if s < 32 {
            let n: Int32 = t == .v128 ? 16 : 8
            e.lea(8, 4, .mem(4, -n)); adjust += n
            fstore(t.size, .mem(4), Int(s) - 16)
            return
        }
        if t == .v128 { e.push(spill(s, 8)); adjust += 8 }
        e.push(spill(s)); adjust += 8
    }
    private func pop(_ d: Int32, _ t: CgType) {
        if d < 16 { e.pop(Int(d)); adjust -= 8; return }
        if d < 32 {
            let n: Int32 = t == .v128 ? 16 : 8
            fload(t.size, Int(d) - 16, .mem(4))
            e.lea(8, 4, .mem(4, n)); adjust -= n
            return
        }
        // pop computes an %rsp-based address after adding to %rsp.
        adjust -= 8; e.pop(spill(d))
        if t == .v128 { adjust -= 8; e.pop(spill(d, 8)) }
    }

    private func remat(_ d: Int32, _ r: CgRemat, _ flags: Bool) {
        if d < 16 {
            let g = Int(d)
            switch r.kind {
            case .int, .float, .zero:
                if r.value == 0 && !flags { e.alu(6, 4, .reg(g), g) } else { e.movConst(g, r.value) }
            case .symaddr: e.lea(8, g, .sym(r.sym, Int32(truncatingIfNeeded: r.value)))
            case .symabs: e.movAbs(g, symbol: r.sym, r.value)
            case .slot: e.lea(8, g, slotAddress(r.sym, Int32(truncatingIfNeeded: r.value)))
            }
        } else if d < 32 {
            let x = Int(d) - 16
            if r.kind == .zero { e.sse(0, 0x57, x, .reg(x)) }
            else {
                let s = module.constant(UInt64(bitPattern: r.value), size: Int(r.size))
                fload(Int(r.size), x, .sym(s))
            }
        } else {
            // Straight into a spill slot.
            if r.kind == .zero || r.kind == .int || r.kind == .float, let n = Int32(exactly: r.value) {
                e.movImm(8, spill(d), n)
                if r.size == 16 { e.movImm(8, spill(d, 8), 0) }
                return
            }
            e.push(0); adjust += 8
            remat(0, r, true)
            e.mov(8, spill(d), 0)
            e.pop(0); adjust -= 8
        }
    }
    private func slotAddress(_ s: Int32, _ disp: Int32) -> AsmRM { frame(slotOffset[s] + disp) }

    // MARK: Instructions

    private func loc(_ x: CgMInst, _ k: Int) -> Int32 { m.operands[x.opStart + Int32(k)].loc }
    /// The register number (0...15 in either file) of operand k.
    private func r(_ x: CgMInst, _ k: Int) -> Int { Int(loc(x, k)) & 15 }
    private func rm(_ x: CgMInst, _ k: Int) -> AsmRM { place(loc(x, k)) }
    private func mem(_ x: CgMInst) -> AsmRM {
        var a: AsmRM
        switch x.memKind {
        case .sym: return .sym(x.ref, x.disp)
        case .slot: a = slotAddress(x.ref, x.disp)
        case .outArg: a = .mem(4, x.disp + adjust)
        case .inArg: a = incoming(x.disp)
        default: a = .mem(x.memBase >= 0 ? r(x, Int(x.memBase)) : -1, x.disp)
        }
        if x.memIndex >= 0 { a.index = Int8(r(x, Int(x.memIndex))); a.scale = x.scale }
        return a
    }
    private func trap(_ x: CgMInst) -> Int32 {
        if module.options.separateTraps {
            let l = e.newLabel()
            traps.append((l, Int32(x.imm)))
            return l
        }
        if trapLabel < 0 { trapLabel = e.newLabel() }
        return trapLabel
    }
    private func alignToFour(_ size: Int) -> Int { size == 8 ? 8 : 4 }

    private func inst(_ x: CgMInst) {
        let size = Int(x.size), sub = x.sub
        let imm = Int32(truncatingIfNeeded: x.imm)
        switch x.op {
        case .head, .entry: break
        case .copy:
            let d = loc(x, 0), s = loc(x, 1)
            if d < 16 {
                if s < 16 {
                    // A 4-byte copy also clears the upper half, if that matters.
                    if d != s || (size == 4 && m.vregs[m.operands[x.opStart].vreg].wide) { e.mov(size, .reg(Int(d)), Int(s)) }
                } else { e.movLoad(size, Int(d), spill(s)) }
            } else if d != s { move(d, s, size == 4 ? .f32 : size == 8 ? .f64 : .v128) }
        case .movzx: e.movzx(from: size, r(x, 0), x.memKind == .none ? rm(x, 1) : mem(x))
        case .movsx: e.movsx(from: size, to: Int(sub), r(x, 0), x.memKind == .none ? rm(x, 1) : mem(x))
        case .store: e.mov(size, mem(x), r(x, 0))
        case .storeImm: e.movImm(size, mem(x), imm)
        case .lea:
            let a = mem(x)
            if a.base >= 0 && a.index < 0 && a.disp == 0 { e.mov(size, .reg(r(x, 0)), Int(a.base)) } else { e.lea(size, r(x, 0), a) }
        case .aluRR where addSource >= 0: e.lea(size, r(x, 0), .mem(addSource, index: r(x, 2), scale: 0))
        case .aluRR:
            let s = rm(x, 2)
            if s.isReg { e.alu(sub, size, .reg(r(x, 0)), Int(s.base)) } else { e.aluLoad(sub, size, r(x, 0), s) }
        case .aluRI where addSource >= 0: e.lea(size, r(x, 0), .mem(addSource, sub == 0 ? imm : -imm))
        case .aluRI:
            if imm == 1 || imm == -1, sub == 0 || sub == 5, !carry { e.incdec(dec: (sub == 5) == (imm == 1), size, .reg(r(x, 0))) }
            else { e.aluImm(sub, size, .reg(r(x, 0)), imm) }
        case .aluRM: e.aluLoad(sub, size, r(x, 0), mem(x))
        case .aluSelf: e.alu(sub, size, .reg(r(x, 0)), r(x, 0))
        case .aluMR: e.alu(sub, size, mem(x), r(x, 0))
        case .aluMI:
            if imm == 1 || imm == -1, sub == 0 || sub == 5 { e.incdec(dec: (sub == 5) == (imm == 1), size, mem(x)) } else { e.aluImm(sub, size, mem(x), imm) }
        case .cmpRR: e.alu(7, size, rm(x, 0), r(x, 1))
        case .cmpRI:
            if imm == 0 && loc(x, 0) < 16 { e.test(size, .reg(r(x, 0)), r(x, 0)) } else { e.aluImm(7, size, rm(x, 0), imm) }
        case .cmpRM: e.aluLoad(7, size, r(x, 0), mem(x))
        case .cmpMR: e.alu(7, size, mem(x), r(x, 0))
        case .cmpMI: e.aluImm(7, size, mem(x), imm)
        case .testRR: e.test(size, rm(x, 0), r(x, 1))
        case .testRI: e.testImm(size, rm(x, 0), imm)
        case .btRI: e.btImm(size, rm(x, 0), UInt8(truncatingIfNeeded: x.imm))
        case .bitRI: e.btImm(size, .reg(r(x, 0)), UInt8(truncatingIfNeeded: x.imm), digit: Int(sub))
        case .unary:
            switch sub {
            case 8: e.bswap(size, r(x, 0))
            case 9: e.shiftImm(0, 2, .reg(r(x, 0)), 8)
            default: e.unary(sub, size, .reg(r(x, 0)))
            }
        case .imulRR: e.imul(size, r(x, 0), rm(x, 2))
        case .imulRM: e.imul(size, r(x, 0), mem(x))
        case .imulRI: e.imulImm(size, r(x, 0), rm(x, 1), imm)
        case .imulSelf: e.imul(size, r(x, 0), .reg(r(x, 0)))
        case .mulWide: e.unary(sub, size, rm(x, Int(x.opCount) - 1))
        case .div:
            if x.cc == 1 {} else if sub == 7 { e.signExtendAcc(size) } else { e.alu(6, 4, .reg(2), 2) }
            e.unary(sub, size, rm(x, 3))
        case .shiftRI: e.shiftImm(sub, size, .reg(r(x, 0)), UInt8(truncatingIfNeeded: x.imm))
        case .shiftRC: e.shiftCL(sub, size, .reg(r(x, 0)))
        case .shldRI: e.shiftDouble(left: sub == 1, size, .reg(r(x, 0)), r(x, 2), imm: UInt8(truncatingIfNeeded: x.imm))
        case .shldRC: e.shiftDouble(left: sub == 1, size, .reg(r(x, 0)), r(x, 2), imm: nil)
        case .setcc: e.setcc(x.cc, .reg(r(x, 0)))
        case .cmov: e.cmov(x.cc, size, r(x, 0), rm(x, 2))
        case .fcmov:
            let over = e.newLabel()
            e.jcc(x.cc ^ 1, over)
            move(loc(x, 0), loc(x, 2), size == 4 ? .f32 : size == 8 ? .f64 : .v128)
            e.bind(over)
        case .bitscan: e.bitScan(sub, prefix: x.cc, size, r(x, 0), rm(x, 1))
        case .jcc: e.jcc(x.cc, thread[Int32(x.imm)])
        case .jmp: e.jmp(thread[Int32(x.imm)])
        case .trapcc: e.jcc(x.cc, trap(x))
        case .trap: e.ud2()
        case .switchTable: switchTable(x)
        case .switchTree: switchTree(x)
        case .call: e.call(symbol: x.ref)
        case .callR: e.call(rm(x, 0))
        case .callM: e.call(mem(x))
        case .tail: epilogue(r11: false); e.jmp(symbol: x.ref)
        case .tailR: epilogue(r11: true); e.jmp(.reg(11))
        case .ret:
            // The carry flag is cleared by `testl %eax, %eax`: for a clc alone QEMU works
            // out all the other flags, on every return.
            func setCarry() { if x.cc == 1 { e.bytes(0x85, 0xc0) } else if x.cc == 2 { e.byte(0xf9) } else if x.cc == 3 { e.shiftImm(5, 4, .reg(11), 1) } }
            // Returns that differ in it only: it comes first, and mergeTails keeps one epilogue.
            if hasTwoReturns { setCarry(); e.mark() }
            epilogue(r11: x.cc == 3 && !hasTwoReturns, flags: hasTwoReturns)
            if !hasTwoReturns { setCarry() }
            e.ret()
        case .fload: fload(size, r(x, 0), mem(x))
        case .fstore: fstore(size, mem(x), r(x, 0))
        case .farith: e.sse(size == 4 ? 0xf3 : 0xf2, sub, r(x, 0), rm(x, 2))
        case .farithM: e.sse(size == 4 ? 0xf3 : 0xf2, sub, r(x, 0), mem(x))
        case .flogic: e.sse(0, sub, r(x, 0), .reg(r(x, 2)))
        case .flogicM: e.sse(0, sub, r(x, 0), mem(x))
        case .fsqrt: e.sse(size == 4 ? 0xf3 : 0xf2, 0x51, r(x, 0), rm(x, 1))
        case .fround: e.round(size, r(x, 0), rm(x, 1), mode: UInt8(truncatingIfNeeded: x.imm))
        case .ucomis: e.sse(size == 4 ? 0 : 0x66, 0x2e, r(x, 0), rm(x, 1))
        case .ucomisM: e.sse(size == 4 ? 0 : 0x66, 0x2e, r(x, 0), mem(x))
        case .cvtIF:
            // cvtsi2s* keeps the upper bits: break the false dependency.
            e.sse(0, 0x57, r(x, 0), .reg(r(x, 0)))
            e.sse(sub == 4 ? 0xf3 : 0xf2, 0x2a, r(x, 0), rm(x, 1), wide: size == 8)
        case .cvtFI: e.sse(sub == 4 ? 0xf3 : 0xf2, 0x2c, r(x, 0), rm(x, 1), wide: size == 8)
        case .cvtFF: e.sse(size == 4 ? 0xf3 : 0xf2, 0x5a, r(x, 0), rm(x, 1))
        case .cvtFFM: e.sse(size == 4 ? 0xf3 : 0xf2, 0x5a, r(x, 0), mem(x))
        case .movGX:
            if loc(x, 1) >= 32 { fload(size, r(x, 0), rm(x, 1)) } else { e.movGX(size, r(x, 0), rm(x, 1)) }
        case .movXG:
            if loc(x, 1) >= 32 { e.movLoad(size, r(x, 0), rm(x, 1)) } else { e.movXG(size, .reg(r(x, 0)), r(x, 1)) }
        case .lockAluR: e.lock(); e.alu(sub, size, mem(x), r(x, 0))
        case .lockAluI: e.lock(); e.aluImm(sub, size, mem(x), imm)
        case .xadd: e.lock(); e.xadd(size, mem(x), r(x, 0))
        case .xchg: e.xchg(size, mem(x), r(x, 0))
        case .cmpxchg: e.lock(); e.cmpxchg(size, mem(x), r(x, 2))
        case .rmwLoop: rmwLoop(x)
        case .fill:
            // (The direction flag is clear: the ABI says so, and cpu.S on the kernel's ways in.)
            if size < 8 {
                let n = r(x, 2)
                e.mov(8, .reg(1), n)
                e.shiftImm(5, 8, .reg(1), size == 1 ? 3 : size == 2 ? 2 : 1)
                e.bytes(0xf3, 0x48, 0xab)
                e.mov(4, .reg(1), n)
                e.aluImm(4, 4, .reg(1), Int32(8 / size - 1))
                if size == 2 { e.byte(0x66) }
                e.bytes(0xf3, size == 1 ? 0xaa : 0xab)
            } else { e.bytes(0xf3, 0x48, 0xab) }
        case .mfence: e.bytes(0x0f, 0xae, 0xf0)
        case .adjustSP: addSP(imm, flags: x.keepFlags)
        case .alloca:
            let d = r(x, 0)
            e.mov(8, .reg(d), 4)
            e.aluLoad(5, 8, d, rm(x, 1))
            if imm > 16 { e.aluImm(4, 8, .reg(d), -imm) }
            e.mov(8, .reg(4), d)
        case .saveSP: e.mov(8, .reg(r(x, 0)), 4)
        case .restoreSP: e.mov(8, .reg(4), r(x, 0))
        case .machine: machine(x)
        case .yield:
            // Results are in place. Hand back our caller's registers, leave
            // the frame where it is, and "return" without popping.
            let resume = e.newLabel()
            e.lea(8, 10, .label(resume))
            e.mov(8, .reg(11), 5)
            for (k, r) in saved.enumerated() { e.movLoad(8, r, .mem(5, savedOffset(k))) }
            e.movLoad(8, 5, .mem(5))
            e.jmp(.mem(11, 8))
            // The end of the access calls here with r11 = our frame and eax
            // = 1 to unwind. Its return address replaces the first one's.
            e.bind(resume)
            e.mov(8, .mem(11), 5)
            e.mov(8, .reg(5), 11)
            for (k, r) in saved.enumerated() { e.mov(8, .mem(5, savedOffset(k)), r) }
            e.pop(.mem(5, 8))
        case .coend:
            // The token may be in eax: load the flag last, from there on
            // the target is in r10.
            let t = loc(x, 1)
            if t != 10 { e.movLoad(8, 10, place(t)) }
            e.movConst(0, x.imm)
            e.call(.reg(10))
        }
    }

    private func switchTable(_ x: CgMInst) {
        let s = m.switches[x.ref], size = Int(x.size)
        let v = r(x, 0), t = r(x, 1), u = r(x, 2)
        let table = e.newLabel()
        if size == 4 {
            // The low half is all there is; the lea clears the rest.
            e.lea(4, t, .mem(v, Int32(truncatingIfNeeded: 0 &- s.low)))
        } else if let n = Int32(exactly: 0 &- s.low) {
            e.lea(8, t, .mem(v, n))
        } else {
            e.movConst(t, 0 &- s.low)
            e.alu(0, 8, .reg(t), v)
        }
        let span = s.high &- s.low
        e.aluImm(7, size, .reg(t), Int32(truncatingIfNeeded: span))
        e.jcc(7, thread[s.defaultTarget])
        e.lea(8, u, .label(table))
        e.form(size: 8, 0x63, reg: t, .mem(u, index: t, scale: 2))
        e.alu(0, 8, .reg(t), u)
        e.jmp(.reg(t))
        e.jumpTable(table, count: Int(span) + 1)
        var k = s.first
        for i in 0...span {
            if k < s.first + s.count && m.switchCases[k].value == s.low &+ i {
                e.jumpTableEntry(thread[m.switchCases[k].target]); k += 1
            } else { e.jumpTableEntry(thread[s.defaultTarget]) }
        }
    }

    private func switchTree(_ x: CgMInst) {
        let s = m.switches[x.ref], size = Int(x.size)
        let v = r(x, 0), t = r(x, 1)
        func compare(_ c: Int64) {
            if size == 4 || Int32(exactly: c) != nil { e.aluImm(7, size, .reg(v), Int32(truncatingIfNeeded: c)) }
            else { e.movConst(t, c); e.alu(7, 8, .reg(v), t) }
        }
        var stack: [(Int32, Int32, Int32)] = [(s.first, s.first + s.count, -1)]
        while let (lo, hi, label) = stack.popLast() {
            if label >= 0 { e.bind(label) }
            if hi - lo <= 3 {
                for k in lo..<hi { compare(m.switchCases[k].value); e.jcc(4, thread[m.switchCases[k].target]) }
                e.jmp(thread[s.defaultTarget])
                continue
            }
            let mid = (lo + hi) / 2, upper = e.newLabel()
            compare(m.switchCases[mid].value)
            e.jcc(3, upper)
            stack.append((mid, hi, upper))
            stack.append((lo, mid, -1))
        }
    }

    private func rmwLoop(_ x: CgMInst) {
        let size = Int(x.size), wide = alignToFour(size)
        let s = r(x, 1), t = r(x, 2), a = mem(x)
        let op = CgRMW(rawValue: x.sub)!
        e.movzx(from: size, 0, a)
        let again = e.newLabel()
        e.bind(again)
        func minmax(_ cc: UInt8) {
            // t = the old value if `cc` holds for (old, new), else the new one
            e.mov(wide, .reg(t), s)
            e.alu(7, size, .reg(0), s)
            e.cmov(cc, wide, t, .reg(0))
        }
        switch op {
        case .smax: minmax(15)
        case .smin: minmax(12)
        case .umax: minmax(7)
        case .umin: minmax(2)
        default:
            e.mov(wide, .reg(t), 0)
            let digit: UInt8 = op == .and || op == .nand ? 4 : op == .or ? 1 : op == .xor ? 6 : op == .sub ? 5 : 0
            if op == .xchg { e.mov(wide, .reg(t), s) } else { e.alu(digit, wide, .reg(t), s) }
            if op == .nand { e.unary(2, wide, .reg(t)) }
        }
        e.lock()
        e.cmpxchg(size, a, t)
        e.jcc(5, again)
    }

    private func machine(_ x: CgMInst) {
        func r0() -> Int { r(x, 0) }
        /// 0F op /digit with a register or memory operand.
        func sys(_ op: UInt8, _ digit: Int, _ rm: AsmRM, size: Int = 4) { e.form(size: size, map: 1, op, reg: digit, rm) }
        func combine() { e.shiftImm(4, 8, .reg(2), 32); e.alu(1, 8, .reg(0), 2) }
        switch CgMachine(rawValue: x.sub)! {
        case .outb: e.byte(0xee)
        case .outw: e.bytes(0x66, 0xef)
        case .outl: e.byte(0xef)
        case .inb: e.byte(0xec)
        case .inw: e.bytes(0x66, 0xed)
        case .inl: e.byte(0xed)
        case .sti: e.byte(0xfb)
        case .cli: e.byte(0xfa)
        case .hlt: e.byte(0xf4)
        case .stihlt: e.bytes(0xfb, 0xf4)
        case .pause: e.bytes(0xf3, 0x90)
        case .wbinvd: e.bytes(0x0f, 0x09)
        case .fninit: e.bytes(0xdb, 0xe3)
        case .stac: e.bytes(0x0f, 0x01, 0xcb)
        case .clac: e.bytes(0x0f, 0x01, 0xca)
        case .mfence: e.bytes(0x0f, 0xae, 0xf0)
        case .swapgs: e.bytes(0x0f, 0x01, 0xf8)
        case .invlpg: sys(0x01, 7, .mem(r0()))
        case .lidt: sys(0x01, 3, .mem(r0()))
        case .lgdt: sys(0x01, 2, .mem(r0()))
        case .sidt: sys(0x01, 1, .mem(r0()))
        case .sgdt: sys(0x01, 0, .mem(r0()))
        case .ltr: sys(0x00, 3, .reg(r0()))
        case .readtr: sys(0x00, 1, .reg(r0()))
        case .loadss: e.form(size: 4, 0x8e, reg: 2, .reg(r0()))
        case .readcs: e.form(size: 4, 0x8c, reg: 1, .reg(r0()))
        case .readss: e.form(size: 4, 0x8c, reg: 2, .reg(r0()))
        case .readcr0: sys(0x20, 0, .reg(r0()))
        case .readcr2: sys(0x20, 2, .reg(r0()))
        case .readcr3: sys(0x20, 3, .reg(r0()))
        case .readcr4: sys(0x20, 4, .reg(r0()))
        case .writecr0: sys(0x22, 0, .reg(r0()))
        case .writecr3: sys(0x22, 3, .reg(r0()))
        case .writecr4: sys(0x22, 4, .reg(r0()))
        case .readflags: e.byte(0x9c); e.pop(r0())
        case .readmxcsr:
            // stmxcsr wants memory: borrow a stack word.
            e.push(0)
            sys(0xae, 3, .mem(4))
            e.pop(r0())
            e.mov(4, .reg(r0()), r0())
        case .writemxcsr:
            e.push(r0())
            sys(0xae, 2, .mem(4))
            e.lea(8, 4, .mem(4, 8))
        case .rdtsc: e.bytes(0x0f, 0x31); combine()
        case .rdmsr: e.bytes(0x0f, 0x32); combine()
        case .wrmsr:
            e.mov(8, .reg(2), 0)
            e.shiftImm(5, 8, .reg(2), 32)
            e.bytes(0x0f, 0x30)
        case .readgs:
            var a = AsmRM.mem(-1, Int32(truncatingIfNeeded: x.imm))
            a.seg = 0x65
            e.movLoad(8, r0(), a)
        case .cpuid: e.bytes(0x0f, 0xa2)
        case .rdrand: sys(0xc7, 6, .reg(r0()), size: 8); e.setcc(2, .reg(r(x, 1)))
        case .rdseed: sys(0xc7, 7, .reg(r0()), size: 8); e.setcc(2, .reg(r(x, 1)))
        case .switchstack:
            e.mov(8, .reg(4), r0())
            e.alu(6, 4, .reg(5), 5)
            e.call(.reg(r(x, 1)))
            e.ud2()
        case .syscall: e.bytes(0x0f, 0x05)
        }
    }
}
