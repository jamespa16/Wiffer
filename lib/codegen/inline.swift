// lib/codegen: the inliner. With CgOptions.inline, compile() only keeps a function, after the
// optimizer; finish() goes through the call graph from the leaves up, puts small functions
// and those with a single caller into their callers, optimizes those again and compiles them.
//
// Not inlined: what is marked so (CgFunction.noInline), has a section of its own, uses the
// stack in special ways (alloca, coroutines), may be replaced by another object's (weak), has
// large slots, or would bring SSE registers where none may be.
// Functions of a cycle in the call graph aren't inlined into the ones they came from.

struct CgInlineLimits {
    /// Instructions (without constants) of a function that is always inlined. (No bigger than
    /// the call that goes: with 4, js and browse get smaller, and js's benchmarks run as many
    /// instructions as with 10, also if 10 is only for calls in loops. More is only bigger.)
    var small = 4
    /// Of one that has a single caller and that nobody else can see,
    var single = 600
    /// and of a caller that doesn't get any bigger.
    var caller = 6000
    /// Bytes of slots: a caller has its callee's on the stack all the time, also when it goes
    /// another way, and once more for every level if it is recursive.
    var slots = 1024
}

final class CgInliner {
    private struct Body {
        var f: CgFunction
        var size: Int
        var calls = 0               // from functions of this module
        var state: UInt8 = 0        // 1: its callees are being done, 2: done
        var isOK: Bool              // may be inlined at all
        var isDropped = false
    }
    private unowned(unsafe) let module: CgModule
    private var bodies: [Body] = []
    /// Symbol -> body.
    private var bodyOf: [Int32: Int] = [:]
    /// Symbols whose address is somewhere.
    private var isTaken: Set<Int32> = []
    private let cfg = CgCFG()
    private let blockMap = CgVec<Int32>(), valueMap = CgVec<Int32>()
    private var limits: CgInlineLimits { module.options.inlineLimits }
    /// Functions that aren't in the object because every call was inlined.
    private(set) var dropped: [Int32] = []
    /// Functions with an outside name whose calls here were all inlined: they are in the
    /// object, but a linker that collects garbage may leave them out.
    private(set) var unused: [Int32] = []
    private(set) var inlined = 0
    /// Symbols whose address a call passed to a parameter that the function in its place doesn't use.
    private var ignored: [Int32] = []

    init(_ m: CgModule) { module = m }

    var isEmpty: Bool { bodies.isEmpty }

    /// Keep a compact copy of `g`, which the optimizer made.
    func add(_ g: CgFunction) {
        let f = pack(g)
        bodyOf[f.symbol] = bodies.count
        bodies.append(Body(f: f, size: CgInliner.size(f), isOK: isOK(f)))
    }
    func take(address s: Int32) { isTaken.insert(s) }

    private static func size(_ f: CgFunction) -> Int {
        var n = 0
        for i in 0..<f.insts.count {
            switch f.insts[i].op {
            case .iconst, .fconst, .vzero, .symaddr, .symabs, .slotaddr, .jump, .ret, .trap: break
            case .call, .callind: n += 3 + Int(f.insts[i].poolCount) / 2
            default: n += 1
            }
        }
        return n
    }
    private func isOK(_ f: CgFunction) -> Bool {
        if f.noInline || f.section != nil || f.align > 16 { return false }
        let s = f.signature
        if s.isCoroutine || s.params.contains(where: { $0.kind == .byval }) { return false }
        for i in 0..<f.insts.count {
            switch f.insts[i].op {
            case .alloca, .stacksave, .stackrestore, .cobegin, .cobeginind, .coend, .yield, .tailcall, .tailcallind, .machine: return false
            default: break
            }
        }
        if module.symbols[Int(f.symbol)].linkage == .weak { return false }
        var bytes = 0
        for k in 0..<f.slots.count {
            if f.slots[k].align > 16 { return false }
            bytes += Int(f.slots[k].size)
        }
        return bytes <= limits.slots
    }

    // MARK: Everything

    func finish() throws(CgError) {
        for b in bodies {
            let f = b.f
            for i in 0..<f.insts.count {
                let x = f.insts[i]
                switch x.op {
                case .symaddr, .symabs, .cobegin: isTaken.insert(x.sym)
                case .call, .tailcall:
                    if let k = bodyOf[x.sym] { bodies[k].calls += 1 }
                    if x.op == .tailcall { isTaken.insert(x.sym) }
                default: break
                }
            }
        }
        // Callees first, with a stack of our own: (body, instruction to go on at).
        var stack: [(Int, Int)] = []
        for start in 0..<bodies.count where bodies[start].state == 0 {
            stack.append((start, 0)); bodies[start].state = 1
            while let (b, from) = stack.last {
                let f = bodies[b].f
                var i = from, next = -1
                while i < f.insts.count && next < 0 {
                    let x = f.insts[i]
                    if x.op == .call, let k = bodyOf[x.sym], bodies[k].state == 0 { next = k }
                    i += 1
                }
                stack[stack.count - 1].1 = i
                if next >= 0 { bodies[next].state = 1; stack.append((next, 0)); continue }
                try complete(b)
                bodies[b].state = 2
                stack.removeLast()
            }
        }
        // Those that may have been left out: every caller is done now.
        func isLeftOut(_ b: Int) -> Bool { bodies[b].calls == 0 && isPrivate(b) && bodies[b].isDropped }
        for b in 0..<bodies.count {
            if isLeftOut(b) { dropped.append(bodies[b].f.symbol); continue }
            if module.options.check {
                let f = bodies[b].f
                for i in 0..<f.insts.count {
                    switch f.insts[i].op {
                    case .call, .tailcall, .cobegin, .symaddr, .symabs:
                        if let k = bodyOf[f.insts[i].sym], isLeftOut(k) { throw CgError("a function that was left out is still used: " + module.symbols[Int(f.insts[i].sym)].name) }
                    default: break
                    }
                }
            }
            // One with an outside name stays, but a linker may find that nobody uses it.
            if bodies[b].calls == 0 && bodies[b].isDropped && !isTaken.contains(bodies[b].f.symbol) { unused.append(bodies[b].f.symbol) }
            try module.emit(bodies[b].f)
        }
        bodies = []; bodyOf = [:]
    }
    /// Nobody outside of this module's calls can reach it.
    private func isPrivate(_ b: Int) -> Bool {
        let s = bodies[b].f.symbol
        return !isTaken.contains(s) && !bodies[b].f.retain && module.symbols[Int(s)].linkage == .internal
    }

    private func wants(_ x: CgInst, into f: CgFunction, _ size: Int, cold: Bool) -> Int? {
        guard x.op == .call, let k = bodyOf[x.sym], bodies[k].state == 2, bodies[k].isOK, x.sym != f.symbol else { return nil }
        let g = bodies[k].f, a = g.signature, b = module.signatures[Int(x.b)]
        if f.noSSE && !g.noSSE { return nil }
        if a.canThrow != b.canThrow || a.results != b.results || a.params.count != b.params.count { return nil }
        for i in 0..<a.params.count where a.params[i].type != b.params[i].type || b.params[i].kind == .byval { return nil }
        let isSingle = bodies[k].calls == 1 && isPrivate(k)
        if bodies[k].size > (isSingle ? limits.single : cold ? limits.small / 2 : limits.small) || (size > limits.caller && bodies[k].size > limits.small) { return nil }
        return k
    }

    /// Inline what is wanted into body b, whose callees are done, and optimize it again.
    private func complete(_ b: Int) throws(CgError) {
        let f = bodies[b].f
        var size = bodies[b].size, any = false
        for i in 0..<f.insts.count where wants(f.insts[i], into: f, size, cold: false) != nil { any = true; break }
        if !any { return }
        let r = CgFunction(module, capacity: f.insts.count * 2 + 16)
        r.begin(like: f)
        r.values.append(f.values.base, f.values.count)
        r.slots.append(f.slots.base, f.slots.count)
        for k in 0..<f.blocks.count { r.blocks.append(f.blocks[k]) }
        ignored.removeAll()
        // The slots of functions that are inlined one after the other can be the same.
        var shared: [Int32] = []
        for k in 0..<Int32(f.blocks.count) {
            let blk = f.blocks[k]
            r.blocks[k].first = Int32(r.insts.count)
            var current = k
            for i in blk.first..<(blk.first + blk.count) {
                let x = f.insts[i]
                if let g = wants(x, into: f, size, cold: blk.cold) {
                    size += bodies[g].size; inlined += 1; bodies[g].calls -= 1
                    if bodies[g].calls == 0 { bodies[g].isDropped = true }
                    // Its calls are there twice now, unless it goes away.
                    let from = bodies[g].f
                    noteIgnored(from, x, of: f)
                    if !(bodies[g].calls == 0 && isPrivate(g)) { for j in 0..<from.insts.count where from.insts[j].op == .call { if let c = bodyOf[from.insts[j].sym] { bodies[c].calls += 1 } } }
                    current = paste(from, x, of: f, r, current, &shared)
                } else { append(transplant(x, f, r, { $0 }, { $0 }, { $0 }), r, current) }
            }
        }
        if module.options.check { do throws(CgError) { try cgVerify(r) } catch { throw CgError("after inlining: " + error.message) } }
        let g = try module.optimizer.run(r)
        if module.options.check { do throws(CgError) { try cgVerify(g) } catch { throw CgError("inlined and optimized: " + error.message) } }
        let p = pack(g)
        bodies[b].f = p
        bodies[b].size = CgInliner.size(p)
        bodies[b].isOK = isOK(p)
        reportIgnored(p)
        module.stats.inlinedCalls = inlined
    }
    /// The addresses that f's call x passes to parameters which `g` has no use for: they go
    /// away with the call, and nothing that the program does is lost with them.
    private func noteIgnored(_ g: CgFunction, _ x: CgInst, of f: CgFunction) {
        func address(_ k: Int) -> Int32? {
            let d = f.values[f.pool[x.poolStart + Int32(k)]].def
            guard d >= 0, f.insts[d].op == .symaddr || f.insts[d].op == .symabs else { return nil }
            return f.insts[d].sym
        }
        let n = g.signature.params.count
        guard (0..<n).contains(where: { address($0) != nil }) else { return }
        var used = [Bool](repeating: false, count: n)
        for i in 0..<g.insts.count { g.forEachUse(g.insts[i]) { if $0 < Int32(n) { used[Int($0)] = true } } }
        for k in 0..<n where !used[k] { if let s = address(k) { ignored.append(s) } }
    }
    /// Those that `f` doesn't refer to any more go to `module.unreached`.
    private func reportIgnored(_ f: CgFunction) {
        if ignored.isEmpty { return }
        var left: Set<Int32> = []
        for i in 0..<f.insts.count where f.insts[i].sym >= 0 { left.insert(f.insts[i].sym) }
        for s in ignored where left.insert(s).inserted { module.unreached.append(CgReference(from: f.symbol, to: s)) }
    }
    private func append(_ x: CgInst, _ r: CgFunction, _ block: Int32) {
        for k in 0..<Int32(x.resultCount) { r.values[x.result + k].def = Int32(r.insts.count) }
        r.insts.append(x)
        r.blocks[block].count = Int32(r.insts.count) - r.blocks[block].first
    }

    /// `g` in place of f's call x at the end of r's block `at`; the block where r goes on,
    /// whose parameters are what the call returned.
    private func paste(_ g: CgFunction, _ x: CgInst, of f: CgFunction, _ r: CgFunction, _ at: Int32, _ shared: inout [Int32]) -> Int32 {
        let values = Int32(r.values.count), blocks = Int32(r.blocks.count), n = Int32(g.signature.params.count)
        r.values.append(g.values.base, g.values.count)
        for k in 1..<max(1, Int32(g.blocks.count)) {
            var b = g.blocks[k]
            b.paramStart += values; b.cold = b.cold || r.blocks[at].cold
            r.blocks.append(b)
            for i in 0..<b.paramCount { r.values[b.paramStart + i].def = -1 - (blocks + k - 1) }
        }
        let cont = Int32(r.blocks.count)
        var c = CgBlock()
        c.cold = r.blocks[at].cold; c.paramStart = max(0, x.result); c.paramCount = Int32(x.resultCount)
        r.blocks.append(c)
        var slots: [Int32] = []
        for k in 0..<g.slots.count {
            let s = g.slots[k]
            if s.size < 32 { r.slots.append(s); slots.append(Int32(r.slots.count - 1)); continue }
            var at: Int32 = -1
            for q in shared where !slots.contains(q) && (at < 0 || abs(r.slots[q].size - s.size) < abs(r.slots[at].size - s.size)) { at = q }
            if at < 0 { r.slots.append(s); at = Int32(r.slots.count - 1); shared.append(at) }
            r.slots[at].size = max(r.slots[at].size, s.size); r.slots[at].align = max(r.slots[at].align, s.align)
            slots.append(at)
        }
        let args = x.poolStart
        func value(_ v: Int32) -> Int32 { v < n ? f.pool[args + v] : values + v }
        for k in 0..<Int32(g.blocks.count) {
            let blk = g.blocks[k], to = k == 0 ? at : blocks + k - 1
            if k > 0 { r.blocks[to].first = Int32(r.insts.count) }
            for i in blk.first..<(blk.first + blk.count) {
                let y = g.insts[i]
                if y.op != .ret { append(transplant(y, g, r, value, { blocks + $0 - 1 }, { slots[Int($0)] }), r, to); continue }
                var threw: Int32 = -1
                if g.signature.canThrow {
                    if y.a >= 0 { threw = value(y.a) } else {
                        threw = Int32(r.values.count)
                        r.values.append(CgValue(type: .i1, def: -1))
                        var zero = CgInst(op: .iconst, type: .i1)
                        zero.result = threw; zero.resultCount = 1
                        append(zero, r, to)
                    }
                }
                let start = Int32(r.pool.count)
                r.pool.append(cont); r.pool.append(Int32(x.resultCount))
                for j in 0..<y.poolCount { let v = value(g.pool[y.poolStart + j]); r.pool.append(v) }
                if threw >= 0 { r.pool.append(threw) }
                append(CgInst(op: .jump, type: .void, poolStart: start, poolCount: Int32(r.pool.count) - start), r, to)
            }
        }
        for k in 0..<Int32(x.resultCount) { r.values[x.result + k].def = -1 - cont }
        r.blocks[cont].first = Int32(r.insts.count)
        return cont
    }

    /// Instruction x of `g` for `f`, with its operands in f's pool.
    private func transplant(_ x: CgInst, _ g: CgFunction, _ f: CgFunction, _ value: (Int32) -> Int32, _ block: (Int32) -> Int32,
                            _ slot: (Int32) -> Int32) -> CgInst {
        var y = x
        let at = Int32(f.pool.count)
        func edge(_ e: Int32) {
            f.pool.append(block(g.pool[e])); f.pool.append(g.pool[e + 1])
            for k in 0..<g.pool[e + 1] { f.pool.append(value(g.pool[e + 2 + k])) }
        }
        func pooled() { for k in 0..<x.poolCount { f.pool.append(value(g.pool[x.poolStart + k])) } }
        if x.result >= 0 { y.result = value(x.result) }
        switch x.op {
        case .iconst, .fconst, .vzero, .symaddr, .symabs, .fence, .barrier, .stacksave, .trap: return y
        case .slotaddr: y.a = slot(x.a); return y
        case .call, .cobegin, .callind, .cobeginind, .tailcall, .tailcallind, .ret, .yield:
            if x.op == .yield { y.b = block(x.b); y.c = block(x.c) } else if x.a >= 0 { y.a = value(x.a) }
            pooled()
        case .coend: y.a = value(x.a); y.b = value(x.b); return y
        case .jump: edge(x.poolStart)
        case .br: y.a = value(x.a); edge(x.poolStart); edge(x.poolStart + 2 + g.pool[x.poolStart + 1])
        case .switch_:
            y.a = value(x.a); y.imm = Int64(f.cases.count)
            f.pool.append(block(g.pool[x.poolStart])); f.pool.append(g.pool[x.poolStart + 1])
            for k in 0..<g.pool[x.poolStart + 1] { f.pool.append(block(g.pool[x.poolStart + 2 + k])); f.cases.append(g.cases[Int(x.imm) + Int(k)]) }
        case .machine where x.poolCount > 0: pooled()
        default:
            if x.a >= 0 { y.a = value(x.a) }
            if x.b >= 0 { y.b = value(x.b) }
            if x.c >= 0 { y.c = value(x.c) }
            if x.d >= 0 { y.d = value(x.d) }
            return y
        }
        y.poolStart = at; y.poolCount = Int32(f.pool.count) - at
        return y
    }

    /// A copy without the blocks, values and operands that nothing refers to any more.
    private func pack(_ g: CgFunction) -> CgFunction {
        cfg.build(g, layout: false)
        blockMap.fill(-1, g.blocks.count); valueMap.fill(-1, g.values.count)
        var insts = 0
        for k in 0..<cfg.order.count { insts += Int(g.blocks[cfg.order[k]].count) }
        let f = CgFunction(module, capacity: insts + 4)
        f.begin(like: g)
        for k in 0..<cfg.order.count {
            let b = cfg.order[k], old = g.blocks[b]
            blockMap[b] = Int32(k)
            var new = CgBlock()
            new.cold = old.cold; new.paramCount = old.paramCount; new.paramStart = Int32(f.values.count)
            for i in 0..<old.paramCount {
                valueMap[old.paramStart + i] = Int32(f.values.count)
                f.values.append(CgValue(type: g.values[old.paramStart + i].type, def: -1 - Int32(k)))
            }
            f.blocks.append(new)
        }
        for k in 0..<cfg.order.count {
            let b = g.blocks[cfg.order[k]]
            for i in b.first..<(b.first + b.count) {
                let x = g.insts[i]
                for r in 0..<Int32(x.resultCount) {
                    valueMap[x.result + r] = Int32(f.values.count)
                    f.values.append(CgValue(type: g.values[x.result + r].type, def: -1))
                }
            }
        }
        // Slots that are still there
        var slots = [Int32](repeating: -1, count: g.slots.count)
        for k in 0..<cfg.order.count {
            let b = g.blocks[cfg.order[k]]
            f.blocks[k].first = Int32(f.insts.count)
            for i in b.first..<(b.first + b.count) {
                let x = g.insts[i]
                if x.op == .slotaddr, slots[Int(x.a)] < 0 { slots[Int(x.a)] = Int32(f.slots.count); f.slots.append(g.slots[x.a]) }
                append(transplant(x, g, f, { valueMap[$0] }, { blockMap[$0] }, { slots[Int($0)] }), f, Int32(k))
            }
        }
        return f
    }
}
