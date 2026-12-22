// lib/codegen: the verifier and the text dump of the machine-level IR.

/// Check a function: structure, types, and that definitions dominate uses.
func cgVerify(_ f: CgFunction) throws(CgError) {
    let name = f.symbol >= 0 ? f.module.symbols[Int(f.symbol)].name : "?"
    func fail(_ b: Int, _ i: Int, _ why: String) -> CgError { CgError("\(name): b\(b) inst \(i): \(why)") }
    guard f.blocks.count > 0, f.symbol >= 0, f.sig >= 0 else { throw CgError("\(name): no function was begun") }
    if f.isOpen { throw CgError("\(name): the last block has no terminator") }
    let nv = Int32(f.values.count), nb = Int32(f.blocks.count), ns = Int32(f.module.symbols.count)
    let sig = f.signature
    for (k, p) in sig.params.enumerated() where f.type(f.arg(k)) != p.type { throw CgError("\(name): entry parameter types") }
    if Int(f.blocks[0].paramCount) != sig.params.count { throw CgError("\(name): entry parameter count") }

    // Structure first, so that the rest can follow references safely.
    for b in 0..<Int(nb) {
        let blk = f.blocks[b]
        if blk.first < 0 || blk.count == 0 { throw CgError("\(name): block b\(b) was never started") }
        for i in Int(blk.first)..<Int(blk.first + blk.count) {
            let x = f.insts[i]
            if x.op.isTerminator != (i == Int(blk.first + blk.count) - 1) { throw fail(b, i, "terminator in the wrong place") }
            var bad = false
            f.forEachUse(x) { if $0 < 0 || $0 >= nv { bad = true } }
            if bad { throw fail(b, i, "operand is not a value") }
            f.forEachSuccessor(x) { if $0 <= 0 || $0 >= nb { bad = true } }
            if bad { throw fail(b, i, "bad successor (the entry block can't be one)") }
        }
    }

    for b in 0..<Int(nb) {
        let blk = f.blocks[b]
        for i in Int(blk.first)..<Int(blk.first + blk.count) {
            let x = f.insts[i], t = x.type
            // Some operations keep a signature or a slot in a, b or c.
            func ty(_ v: Int32) -> CgType { v < 0 || v >= nv ? .void : f.type(v) }
            func need(_ ok: Bool, _ why: String) throws(CgError) { if !ok { throw fail(b, i, why) } }
            func args(_ params: [CgType]) throws(CgError) {
                try need(Int(x.poolCount) == params.count, "argument count")
                for (k, p) in params.enumerated() { try need(ty(f.pool[Int(x.poolStart) + k]) == p, "type of argument \(k)") }
            }
            func edge(_ at: Int32) throws(CgError) {
                let to = f.pool[at], n = f.pool[at + 1], tb = f.blocks[to]
                try need(n == tb.paramCount, "block argument count for b\(to)")
                for k in 0..<n { try need(ty(f.pool[at + 2 + k]) == ty(tb.paramStart + k), "type of block argument \(k) for b\(to)") }
            }
            let shape: (CgType, CgType, CgType) = (ty(x.a), ty(x.b), ty(x.c))
            switch x.op {
            case .iconst: try need(t.isInt, "type")
            case .fconst: try need(t.isFloat, "type")
            case .vzero: try need(t == .v128, "type")
            case .symaddr, .symabs:
                try need(x.sym >= 0 && x.sym < ns, "symbol")
                if x.op == .symaddr { try need(x.imm >= -0x4000_0000 && x.imm <= 0x4000_0000, "offset too large for symaddr") }
            case .slotaddr: try need(x.a >= 0 && x.a < Int32(f.slots.count), "slot")
            case .add, .sub, .mul, .shl, .lshr, .ashr, .sdiv, .udiv, .srem, .urem, .umulhi, .smulhi, .rotl:
                try need(t.isInt && t != .i1 && shape.0 == t && shape.1 == t, "operand types")
                if x.op == .umulhi || x.op == .smulhi || x.op == .rotl { try need(t == .i32 || t == .i64, "i32 or i64 only") }
            case .and, .or, .xor:
                try need((t.isInt || t == .v128) && shape.0 == t && shape.1 == t, "operand types")
            case .fshl, .fshr:
                try need((t == .i32 || t == .i64) && shape.0 == t && shape.1 == t && shape.2 == t, "operand types")
            case .saddo, .uaddo, .ssubo, .usubo, .smulo, .umulo:
                try need(t.isInt && t != .i1 && shape.0 == t && shape.1 == t, "operand types")
            case .add128, .sub128, .uadd128o, .usub128o, .sadd128o, .ssub128o:
                try need(shape.0 == .i64 && shape.1 == .i64 && shape.2 == .i64 && ty(x.d) == .i64, "operand types")
            case .udivwide: try need(t == .i64 && shape.0 == t && shape.1 == t && shape.2 == t, "operand types")
            case .umulwide, .smulwide: try need(t == .i64 && shape.0 == t && shape.1 == t, "operand types")
            case .neg, .not, .ctlz, .cttz: try need(t.isInt && t != .i1 && shape.0 == t, "operand types")
            case .ctpop: try need((t == .i32 || t == .i64) && shape.0 == t && f.module.options.features.popcnt, "ctpop: use un()")
            case .bswap: try need((t == .i16 || t == .i32 || t == .i64) && shape.0 == t, "operand types")
            case .zext, .sext: try need(t.isInt && shape.0.isInt && shape.0.bits < t.bits, "conversion types")
            case .trunc: try need(t.isInt && shape.0.isInt && shape.0.bits > t.bits, "conversion types")
            case .bitcast: try need(shape.0.size == t.size && t != .v128 && shape.0.isFloat != t.isFloat, "conversion types")
            case .sitofp, .uitofp:
                try need(t.isFloat && shape.0.isInt && shape.0 != .i1, "conversion types")
                try need(x.op == .sitofp || shape.0 != .i64, "uitofp from i64: use conv()")
            case .fptosi, .fptoui:
                try need(t.isInt && t != .i1 && shape.0.isFloat, "conversion types")
                try need(x.op == .fptosi || t != .i64, "fptoui to i64: use conv()")
            case .fpext: try need(t == .f64 && shape.0 == .f32, "conversion types")
            case .fptrunc: try need(t == .f32 && shape.0 == .f64, "conversion types")
            case .icmp: try need(t.isInt && shape.0 == t && shape.1 == t && CgCC(rawValue: x.aux) != nil, "operand types")
            case .fcmp: try need(t.isFloat && shape.0 == t && shape.1 == t && CgFCC(rawValue: x.aux) != nil, "operand types")
            case .select: try need(shape.0 == .i1 && shape.1 == t && shape.2 == t && t != .void, "operand types")
            case .fadd, .fsub, .fmul, .fdiv, .fcopysign: try need(t.isFloat && shape.0 == t && shape.1 == t, "operand types")
            case .fneg, .fabs, .fsqrt: try need(t.isFloat && shape.0 == t, "operand types")
            case .fround: try need(t.isFloat && shape.0 == t && x.aux < 4 && f.module.options.features.sse41, "fround needs sse41")
            case .load, .atomicload: try need(shape.0 == .i64 && t != .void, "address type")
            case .store, .atomicstore: try need(shape.0 == .i64 && shape.1 == t && t != .void, "operand types")
            case .lea:
                try need(shape.0 == .i64 && (x.b < 0 || shape.1 == .i64), "operand types")
                try need(x.aux == 1 || x.aux == 2 || x.aux == 4 || x.aux == 8, "scale")
            case .atomicrmw: try need(shape.0 == .i64 && shape.1 == t && t.isInt && t != .i1 && x.imm >= 0 && x.imm <= 10, "operand types")
            case .cmpxchg: try need(shape.0 == .i64 && shape.1 == t && shape.2 == t && t.isInt && t != .i1, "operand types")
            case .fence, .barrier, .stacksave: break
            case .alloca: try need(shape.0 == .i64 && x.imm >= 16 && x.imm & (x.imm - 1) == 0, "operand types")
            case .stackrestore: try need(shape.0 == .i64, "operand types")
            case .call, .callind, .cobegin, .cobeginind, .tailcall, .tailcallind:
                try need(x.b >= 0 && Int(x.b) < f.module.signatures.count, "signature")
                let s = f.module.signatures[Int(x.b)]
                let indirect = x.op == .callind || x.op == .cobeginind || x.op == .tailcallind
                if indirect { try need(shape.0 == .i64, "callee type") } else { try need(x.sym >= 0 && x.sym < ns, "callee") }
                try need(s.isCoroutine == (x.op == .cobegin || x.op == .cobeginind), "a coroutine is called with cobegin")
                try args(s.params.map { $0.type })
                if x.op == .tailcall || x.op == .tailcallind {
                    try need(s.results == sig.results && s.canThrow == sig.canThrow && s.conv == sig.conv && !sig.isCoroutine, "tail call results differ")
                }
            case .coend:
                try need(x.c >= 0 && Int(x.c) < f.module.signatures.count && shape.0 == .i64 && shape.1 == .i64, "tokens")
            case .machine:
                guard let m = CgMachine(rawValue: x.aux) else { throw fail(b, i, "machine operation") }
                if m == .syscall {
                    try need(x.poolCount >= 1 && x.poolCount <= 7, "syscall arguments")
                    for k in 0..<x.poolCount { try need(ty(f.pool[x.poolStart + k]) == .i64, "syscall argument type") }
                } else {
                    let ps = m.shape.params
                    try need((ps.count > 0 ? ps[0] : .void) == shape.0 && (ps.count > 1 ? ps[1] : .void) == shape.1 &&
                             (ps.count > 2 ? ps[2] : .void) == shape.2, "operand types")
                }
            case .trapif: try need(shape.0 == .i1, "condition type")
            case .jump: try edge(x.poolStart)
            case .br:
                try need(shape.0 == .i1, "condition type")
                try edge(x.poolStart)
                try edge(x.poolStart + 2 + f.pool[x.poolStart + 1])
            case .switch_:
                try need(shape.0 == t && t.isInt, "operand type")
                for k in 0..<(f.pool[x.poolStart + 1] + 1) {
                    let to = f.pool[x.poolStart + (k == 0 ? 0 : 1 + k)]
                    try need(f.blocks[to].paramCount == 0, "switch target b\(to) has parameters")
                }
            case .ret:
                try need(!sig.isCoroutine || x.poolCount == 0, "a coroutine returns nothing")
                try need((x.a >= 0) == sig.canThrow && (x.a < 0 || shape.0 == .i1), "the threw flag")
                if !sig.isCoroutine { try args(sig.results) }
            case .yield:
                try need(sig.isCoroutine, "yield outside a coroutine")
                try args(sig.results)
                try need(f.blocks[x.b].paramCount == 0 && f.blocks[x.c].paramCount == 0, "yield targets take no parameters")
            case .trap: break
            }
            if f.noSSE {
                var sse = t.isSSE && x.op != .fcmp || x.op == .fcmp
                f.forEachUse(x) { if f.type($0).isSSE { sse = true } }
                for k in 0..<Int32(x.resultCount) where f.type(x.result + k).isSSE { sse = true }
                try need(!sse, "SSE type in a noSSE function")
            }
        }
    }
    if f.noSSE { for p in sig.params where p.type.isSSE { throw CgError("\(name): SSE parameter in a noSSE function") } }

    // Dominators (Cooper, Harvey, Kennedy), then every use.
    let cfg = CgCFG()
    cfg.build(f, layout: false)
    let order = cfg.order, pos = cfg.position, preds = cfg.preds, predStart = cfg.predStart
    let idom = CgVec<Int32>()
    idom.fill(-1, Int(nb))
    idom[0] = 0
    var changed = true
    while changed {
        changed = false
        for k in 1..<max(1, order.count) {
            let b = order[k]
            var new: Int32 = -1
            for p in Int(predStart[b])..<Int(predStart[b + 1]) {
                let q = preds[p]
                if idom[q] < 0 { continue }
                if new < 0 { new = q; continue }
                var x = q, y = new
                while x != y {
                    while pos[x] > pos[y] { x = idom[x] }
                    while pos[y] > pos[x] { y = idom[y] }
                }
                new = x
            }
            if new != idom[b] { idom[b] = new; changed = true }
        }
    }
    // Dominator tree intervals, so each check is constant time.
    let childHead = CgVec<Int32>(), childNext = CgVec<Int32>(), enter = CgVec<Int32>(), leave = CgVec<Int32>()
    childHead.fill(-1, Int(nb)); childNext.fill(-1, Int(nb)); enter.fill(-1, Int(nb)); leave.fill(-1, Int(nb))
    for k in 1..<max(1, order.count) { let b = order[k]; childNext[b] = childHead[idom[b]]; childHead[idom[b]] = b }
    let stack = CgVec<Int32>()
    var clock: Int32 = 0
    stack.append(0); enter[0] = 0
    while stack.count > 0 {
        let b = stack[stack.count - 1], c = childHead[b]
        clock += 1
        if c >= 0 { childHead[b] = childNext[c]; enter[c] = clock; stack.append(c) } else { leave[b] = clock; stack.removeLast() }
    }
    for k in 0..<order.count {
        let b = order[k], blk = f.blocks[b]
        for i in blk.first..<(blk.first + blk.count) {
            var bad: Int32 = -1
            f.forEachUse(f.insts[i]) { v in
                let d = f.values[v].def
                if d >= blk.first && d < blk.first + blk.count { if d >= i { bad = v }; return }
                let db = d < 0 ? -1 - d : cgBlockOf(f, d)
                if !(enter[db] >= 0 && enter[db] <= enter[b] && leave[b] <= leave[db]) { bad = v }
            }
            if bad >= 0 { throw fail(Int(b), Int(i), "v\(bad) is used where its definition doesn't dominate") }
        }
    }
}

/// The block holding instruction `i` (blocks may be out of order: checked
/// through a scan only in the verifier's slow path).
private func cgBlockOf(_ f: CgFunction, _ i: Int32) -> Int32 {
    if f.verifierBlockOf.count != f.insts.count {
        f.verifierBlockOf.fill(0, f.insts.count)
        for b in 0..<f.blocks.count {
            let x = f.blocks[b]
            for k in 0..<x.count { f.verifierBlockOf[x.first + k] = Int32(b) }
        }
    }
    return f.verifierBlockOf[i]
}

// MARK: - Dump

func cgOpName(_ op: CgOp) -> String {
    switch op {
    case .iconst: return "iconst"
    case .fconst: return "fconst"
    case .vzero: return "vzero"
    case .symaddr: return "symaddr"
    case .symabs: return "symabs"
    case .slotaddr: return "slotaddr"
    case .add: return "add"
    case .sub: return "sub"
    case .mul: return "mul"
    case .and: return "and"
    case .or: return "or"
    case .xor: return "xor"
    case .shl: return "shl"
    case .lshr: return "lshr"
    case .ashr: return "ashr"
    case .sdiv: return "sdiv"
    case .udiv: return "udiv"
    case .srem: return "srem"
    case .urem: return "urem"
    case .umulhi: return "umulhi"
    case .smulhi: return "smulhi"
    case .rotl: return "rotl"
    case .fshl: return "fshl"
    case .fshr: return "fshr"
    case .saddo: return "saddo"
    case .uaddo: return "uaddo"
    case .ssubo: return "ssubo"
    case .usubo: return "usubo"
    case .smulo: return "smulo"
    case .umulo: return "umulo"
    case .add128: return "add128"
    case .sub128: return "sub128"
    case .uadd128o: return "uadd128o"
    case .usub128o: return "usub128o"
    case .sadd128o: return "sadd128o"
    case .ssub128o: return "ssub128o"
    case .umulwide: return "umulwide"
    case .udivwide: return "udivwide"
    case .smulwide: return "smulwide"
    case .neg: return "neg"
    case .not: return "not"
    case .bswap: return "bswap"
    case .ctlz: return "ctlz"
    case .cttz: return "cttz"
    case .ctpop: return "ctpop"
    case .zext: return "zext"
    case .sext: return "sext"
    case .trunc: return "trunc"
    case .bitcast: return "bitcast"
    case .sitofp: return "sitofp"
    case .uitofp: return "uitofp"
    case .fptosi: return "fptosi"
    case .fptoui: return "fptoui"
    case .fpext: return "fpext"
    case .fptrunc: return "fptrunc"
    case .icmp: return "icmp"
    case .fcmp: return "fcmp"
    case .select: return "select"
    case .fadd: return "fadd"
    case .fsub: return "fsub"
    case .fmul: return "fmul"
    case .fdiv: return "fdiv"
    case .fneg: return "fneg"
    case .fabs: return "fabs"
    case .fsqrt: return "fsqrt"
    case .fcopysign: return "fcopysign"
    case .fround: return "fround"
    case .load: return "load"
    case .store: return "store"
    case .lea: return "lea"
    case .atomicload: return "atomicload"
    case .atomicstore: return "atomicstore"
    case .atomicrmw: return "atomicrmw"
    case .cmpxchg: return "cmpxchg"
    case .fence: return "fence"
    case .barrier: return "barrier"
    case .alloca: return "alloca"
    case .stacksave: return "stacksave"
    case .stackrestore: return "stackrestore"
    case .call: return "call"
    case .callind: return "callind"
    case .cobegin: return "cobegin"
    case .cobeginind: return "cobeginind"
    case .coend: return "coend"
    case .machine: return "machine"
    case .trapif: return "trapif"
    case .jump: return "jump"
    case .br: return "br"
    case .switch_: return "switch"
    case .ret: return "ret"
    case .yield: return "yield"
    case .tailcall: return "tailcall"
    case .tailcallind: return "tailcallind"
    case .trap: return "trap"
    }
}

func cgFCCName(_ c: UInt8) -> String {
    let n = ["oeq", "ogt", "oge", "olt", "ole", "one", "ord", "uno", "ueq", "ugt", "uge", "ult", "ule", "une"]
    return Int(c) < n.count ? n[Int(c)] : "?"
}

/// The function as text, for people and test failures.
func cgDump(_ f: CgFunction) -> String {
    let m = f.module
    var s = "func @\(m.symbols[Int(f.symbol)].name)"
    s += f.noSSE ? " nosse {\n" : " {\n"
    for i in 0..<f.slots.count { s += "  slot \(i): \(f.slots[i].size) align \(f.slots[i].align)\n" }
    for b in 0..<f.blocks.count {
        let blk = f.blocks[b]
        s += "b\(b)("
        for k in 0..<blk.paramCount { s += (k > 0 ? ", " : "") + "v\(blk.paramStart + k): \(f.type(blk.paramStart + k).name)" }
        s += blk.cold ? ") cold:\n" : "):\n"
        if blk.first < 0 { s += "  (never started)\n"; continue }
        for i in blk.first..<(blk.first + blk.count) {
            let x = f.insts[i]
            s += "  "
            for k in 0..<Int32(x.resultCount) { s += (k > 0 ? ", " : "") + "v\(x.result + k)" }
            if x.resultCount > 0 { s += " = " }
            s += cgOpName(x.op)
            if x.type != .void { s += ".\(x.type.name)" }
            if x.volatile { s += " volatile" }
            switch x.op {
            case .icmp: s += " \(CgCC(rawValue: x.aux)?.name ?? "?")"
            case .fcmp: s += " \(cgFCCName(x.aux))"
            case .zext, .sext, .trunc, .bitcast, .sitofp, .uitofp, .fptosi, .fptoui, .fpext, .fptrunc:
                s += " from \(CgType(rawValue: x.aux)?.name ?? "?")"
            case .lea: s += " scale \(x.aux)"
            case .machine: s += " #\(x.aux)"
            case .slotaddr: s += " slot \(x.a)"
            default: break
            }
            if x.sym >= 0 { s += " @\(m.symbols[Int(x.sym)].name)" }
            switch x.op {
            case .jump, .br, .switch_:
                if x.op != .jump { s += " v\(x.a)" }
                var at = x.poolStart
                if x.op == .switch_ {
                    s += " default b\(f.pool[at])"
                    for k in 0..<f.pool[at + 1] { s += ", \(f.cases[Int(x.imm) + Int(k)]): b\(f.pool[at + 2 + k])" }
                } else {
                    for e in 0..<(x.op == .jump ? 1 : 2) {
                        s += e == 0 ? " b\(f.pool[at])(" : ", b\(f.pool[at])("
                        for k in 0..<f.pool[at + 1] { s += (k > 0 ? ", " : "") + "v\(f.pool[at + 2 + k])" }
                        s += ")"
                        at += 2 + f.pool[at + 1]
                    }
                }
            default:
                var first = true
                f.forEachUse(x) { s += (first ? " " : ", ") + "v\($0)"; first = false }
                if x.op == .yield { s += " resume b\(x.b) unwind b\(x.c)" }
            }
            if x.imm != 0 && x.op != .switch_ { s += " imm \(x.imm)" }
            s += "\n"
        }
    }
    return s + "}\n"
}
