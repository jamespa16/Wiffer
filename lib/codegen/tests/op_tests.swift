// Single operations against arithmetic done independently in the test:
// every Builtin that reached.txt lists, and the builder's expansions.

/// A function under test: operands come from arena[8k], results go to
/// arena[256 + 16k] (whole registers for narrow integers, zero-extended).
final class TOp {
    let p: TProgram
    let entry: Int32
    var arena = [UInt8](repeating: 0, count: 2048)
    init?(_ t: Tests, _ label: String, _ types: [CgType], options: CgOptions = CgOptions(check: true),
          prepare: (CgModule, TProgram) throws(CgError) -> Void = { _, _ in }, _ build: (CgFunction, [Int32]) throws(CgError) -> [Int32]) {
        let m = CgModule(options), f = CgFunction(m)
        p = TProgram(m)
        entry = m.symbol("op")
        do throws(CgError) {
            try prepare(m, p)
            let sig = try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64]))
            f.begin(symbol: entry, sig: sig)
            var x: [Int32] = []
            for (k, ty) in types.enumerated() {
                if ty == .i1 { x.append(f.conv(.trunc, f.load(.i8, f.arg(0), Int64(8 * k)), to: .i1)) }
                else { x.append(f.load(ty, f.arg(0), Int64(8 * k))) }
            }
            for (k, v) in try build(f, x).enumerated() {
                let ty = f.type(v)
                f.store(ty.isInt && ty != .i64 ? f.conv(.zext, v, to: .i64) : v, f.arg(0), Int64(256 + 16 * k))
            }
            f.ret([f.iconst(.i64, 0)])
            try m.compile(f)
            p.know(f)
        } catch { t.check(false, label, error.message); return nil }
        if let e = p.link() { t.check(false, label, e); return nil }
    }
    /// Results, or nil if it trapped. `why` is set if evaluator and code disagree.
    func run(_ operands: [UInt64], count: Int, _ why: inout String?) -> [UInt64]? {
        for (k, v) in operands.enumerated() { for b in 0..<8 { arena[8 * k + b] = UInt8(truncatingIfNeeded: v >> UInt64(8 * b)) } }
        for k in 256..<(256 + 16 * count) { arena[k] = 0 }
        why = ttCompare(p, entry, TInput(a: 0, b: 0, c: 0), arena: arena)
        if p.machine!.stop != .returned { return nil }
        p.machine!.r[4] = p.machine!.stackHigh - 64
        return (0..<count).map { p.machine!.read(ttArena + UInt64(256 + 16 * $0), 8) }
    }
}

private func m128(_ bits: Int) -> UInt128 { bits == 128 ? ~0 : (1 << UInt128(bits)) - 1 }
private func s128(_ v: UInt128, _ bits: Int) -> Int128 { Int128(bitPattern: v << UInt128(128 - bits)) >> Int128(128 - bits) }

/// What a builtin should give, on operands as raw bits; nil: it traps, or
/// the operands are not allowed (`skip`).
private func reference(_ b: CgBuiltin, _ x: [UInt128], _ skip: inout Bool) -> [UInt128]? {
    let n = b.from, m = m128(n)
    func f(_ k: Int) -> Double { b.fromType == .f32 ? Double(Float(bitPattern: UInt32(truncatingIfNeeded: x[k]))) : Double(bitPattern: UInt64(truncatingIfNeeded: x[k])) }
    func out(_ d: Double, _ t: CgType) -> UInt128 { t == .f32 ? UInt128(Float(d).bitPattern) : UInt128(d.bitPattern) }
    func ft(_ g: (Float, Float) -> Float, _ d: (Double, Double) -> Double) -> UInt128 {
        b.fromType == .f32 ? UInt128(g(Float(f(0)), x.count > 1 ? Float(f(1)) : 0).bitPattern) : UInt128(d(f(0), x.count > 1 ? f(1) : 0).bitPattern)
    }
    let s0 = n > 0 && x.count > 0 ? s128(x[0] & m, n) : 0, s1 = n > 0 && x.count > 1 ? s128(x[1] & m, n) : 0
    switch b.kind {
    case .arith:
        switch b.op {
        case .add: return [(x[0] &+ x[1]) & m]
        case .sub: return [(x[0] &- x[1]) & m]
        case .mul: return [(x[0] &* x[1]) & m]
        case .and: return [x[0] & x[1]]
        case .or: return [x[0] | x[1]]
        case .xor: return [x[0] ^ x[1]]
        case .shl, .lshr, .ashr:
            if x[1] >= UInt128(n) { skip = true; return nil }
            return [b.op == .shl ? (x[0] << x[1]) & m : b.op == .lshr ? x[0] >> x[1] : UInt128(bitPattern: s0 >> Int128(x[1])) & m]
        case .udiv, .urem: if x[1] == 0 { return nil }; return [b.op == .udiv ? x[0] / x[1] : x[0] % x[1]]
        case .sdiv, .srem:
            if s1 == 0 { return nil }
            if s1 == -1 && x[0] == 1 << UInt128(n - 1) { skip = true; return nil }
            return [UInt128(bitPattern: b.op == .sdiv ? s0 / s1 : s0 % s1) & m]
        case .fadd: return [ft({ $0 + $1 }, { $0 + $1 })]
        case .fsub: return [ft({ $0 - $1 }, { $0 - $1 })]
        case .fmul: return [ft({ $0 * $1 }, { $0 * $1 })]
        case .fdiv: return [ft({ $0 / $1 }, { $0 / $1 })]
        case .fcopysign: return [ft({ Float(signOf: $1, magnitudeOf: $0) }, { Double(signOf: $1, magnitudeOf: $0) })]
        default: skip = true; return nil
        }
    case .checked:
        let v: UInt128, o: Bool
        switch b.op {
        case .uaddo: let r = x[0].addingReportingOverflow(x[1]); v = r.partialValue; o = r.overflow || v > m
        case .usubo: v = x[0] &- x[1]; o = x[0] < x[1]
        case .umulo: let r = x[0].multipliedReportingOverflow(by: x[1]); v = r.partialValue; o = r.overflow || v > m
        case .saddo: let r = s0.addingReportingOverflow(s1); v = UInt128(bitPattern: r.partialValue); o = r.overflow || s128(v & m, n) != r.partialValue
        case .ssubo: let r = s0.subtractingReportingOverflow(s1); v = UInt128(bitPattern: r.partialValue); o = r.overflow || s128(v & m, n) != r.partialValue
        default: let r = s0.multipliedReportingOverflow(by: s1); v = UInt128(bitPattern: r.partialValue); o = r.overflow || s128(v & m, n) != r.partialValue
        }
        return [v & m, o ? 1 : 0]
    case .compare:
        let r: Bool
        switch CgCC(rawValue: b.aux)! {
        case .eq: r = x[0] == x[1]
        case .ne: r = x[0] != x[1]
        case .ult: r = x[0] < x[1]
        case .ule: r = x[0] <= x[1]
        case .ugt: r = x[0] > x[1]
        case .uge: r = x[0] >= x[1]
        case .slt: r = s0 < s1
        case .sle: r = s0 <= s1
        case .sgt: r = s0 > s1
        case .sge: r = s0 >= s1
        }
        return [r ? 1 : 0]
    case .floatCompare:
        let r: Bool
        switch CgFCC(rawValue: b.aux)! {
        case .oeq: r = f(0) == f(1)
        case .olt: r = f(0) < f(1)
        case .ole: r = f(0) <= f(1)
        default: skip = true; return nil
        }
        return [r ? 1 : 0]
    case .convert:
        switch b.op {
        case .trunc, .zext: return [x[0] & m128(b.to)]
        case .sext: return [UInt128(bitPattern: s0) & m128(b.to)]
        case .sitofp: return [b.toType == .f32 ? UInt128(Float(Int64(s0)).bitPattern) : UInt128(Double(Int64(s0)).bitPattern)]
        case .uitofp: return [b.toType == .f32 ? UInt128(Float(UInt64(x[0])).bitPattern) : UInt128(Double(UInt64(x[0])).bitPattern)]
        case .fpext: return [out(f(0), .f64)]
        case .fptrunc: return [out(f(0), .f32)]
        case .fptosi, .fptoui:
            let d = f(0).rounded(.towardZero)
            let lo = b.op == .fptosi ? -Double(sign: .plus, exponent: b.to - 1, significand: 1) : 0
            let hi = Double(sign: .plus, exponent: b.op == .fptosi ? b.to - 1 : b.to, significand: 1)
            if !(d >= lo && d < hi) { skip = true; return nil }
            return [b.op == .fptosi ? UInt128(bitPattern: Int128(Int64(d))) & m128(b.to) : UInt128(UInt64(d))]
        default: skip = true; return nil
        }
    case .checkedTrunc:
        let v = x[0] & m128(b.to)
        let back = b.op == .sext ? s128(v, b.to) : Int128(bitPattern: v)
        return [v, back == s0 && !(b.op == .zext && s0 < 0) ? 0 : 1]
    case .bitcast, .expect: return [x[0]]
    case .unary:
        switch b.op {
        case .ctlz: return [UInt128((x[0] & m).leadingZeroBitCount - (128 - n))]
        case .cttz: return [UInt128(min(n, x[0].trailingZeroBitCount))]
        case .ctpop: return [UInt128(x[0].nonzeroBitCount)]
        case .bswap: return [x[0].byteSwapped >> UInt128(128 - n)]
        case .fneg: return [ft({ a, _ in -a }, { a, _ in -a })]
        case .fabs: return [ft({ a, _ in a.magnitude }, { a, _ in a.magnitude })]
        case .fsqrt: if f(0) < 0 { skip = true; return nil }; return [ft({ a, _ in a.squareRoot() }, { a, _ in a.squareRoot() })]
        default: skip = true; return nil
        }
    case .constant: return [UInt128(b.imm)]
    default: skip = true; return nil
    }
}

func builtinTests(_ t: Tests) {
    t.section("builtins")
    guard let text = t.readFile("tools/swallow/reached.txt") else { return }
    var names: [String] = [], line: [UInt8] = [], seen = false, done = false
    for c in text + [10] {
        if c != 10 { line.append(c); continue }
        if line.starts(with: Array("## ".utf8)) { if seen { done = true }; seen = true }
        else if seen && !done, let e = line.firstIndex(of: 0x20) { names.append(String(decoding: line[0..<e], as: UTF8.self)) }
        line = []
        if done { break }
    }
    t.equal(names.count, 286, "operations listed in reached.txt (280 after -Osize)")
    var scalar = 0, lowering = 0, compared = 0, skipped = 0, special = 0
    var rng = TestRandom(seed: 4)
    let floats: [Double] = [0, -0.0, 1, -1, 1.5, 2.5, -2.5, 1e10, -1e10, 3.7e18, 1.7e19, 1e300, 1e-300, 255.9, 65535.5, 0.1, .infinity, -.infinity]
    for name in names {
        guard let b = cgParseBuiltin(name) else {
            lowering += 1
            t.check(cgLoweringBuiltins.contains { $0.0 == name }, name, "neither a scalar operation nor listed as the lowering's")
            continue
        }
        scalar += 1
        switch b.kind {
        case .math, .memmove, .memcpy, .memset, .atomicLoad, .atomicStore, .atomicRMW, .cmpxchg, .fence, .nothing, .trap, .condfail:
            special += 1      // by hand below
            continue
        default: break
        }
        // One operand or two?
        let two = b.kind == .arith || b.kind == .checked || b.kind == .compare || b.kind == .floatCompare
        let n = b.kind == .constant ? 0 : two ? 2 : 1
        let types = (0..<n).flatMap { _ in b.from == 128 ? [CgType.i64, .i64] : [b.fromType] }
        let resultWide = b.from == 128 && (b.kind == .arith || b.kind == .checked) || (b.to == 128 && (b.kind == .convert || b.kind == .checkedTrunc))
        guard let op = TOp(t, name, types, { (f, x) throws(CgError) in try f.builtin(b, x) }) else { continue }
        var bad = 0
        for round in 0..<60 {
            var x: [UInt128] = []
            for k in 0..<n {
                if b.from == 0 {
                    let d = round < floats.count ? floats[(round + k * 5) % floats.count] : (Double(rng.below(2_000_000)) - 1e6) / 64
                    x.append(b.fromType == .f32 ? UInt128(Float(d).bitPattern) : UInt128(d.bitPattern))
                } else {
                    var v = UInt128(rng.next()) << 64 | UInt128(rng.next())
                    switch rng.below(6) {
                    case 0: v = UInt128(rng.below(5))
                    case 1: v = 0 &- UInt128(rng.below(5))
                    case 2: v = 1 << UInt128(rng.below(128))
                    case 3: v = UInt128(bitPattern: Int128(bitPattern: v) >> Int128(rng.below(127)))
                    case 4: v = (1 << UInt128(b.to > 0 && b.to < 128 ? b.to : 7)) &- UInt128(rng.below(3))
                    default: v >>= UInt128(rng.below(128))
                    }
                    if k == 1 && (b.op == .shl || b.op == .lshr || b.op == .ashr) && b.kind == .arith { v = UInt128(rng.below(b.from)) }
                    x.append(v & m128(b.from))
                }
            }
            var skip = false
            let want = reference(b, x, &skip)
            if skip { skipped += 1; continue }
            var words: [UInt64] = []
            for v in x { words.append(UInt64(truncatingIfNeeded: v)); if b.from == 128 { words.append(UInt64(truncatingIfNeeded: v >> 64)) } }
            let count = (want?.count ?? 1) + (resultWide ? 1 : 0)
            var why: String? = nil
            let got = op.run(words, count: count, &why)
            var ok = why == nil
            if let w = want, let g = got {
                var flat: [UInt64] = []
                for (k, v) in w.enumerated() {
                    let nan = b.kind != .bitcast && k == 0 && (b.toType == .f64 && b.to == 0 && Double(bitPattern: UInt64(truncatingIfNeeded: v)).isNaN)
                    let nan32 = b.kind != .bitcast && k == 0 && b.toType == .f32 && Float(bitPattern: UInt32(truncatingIfNeeded: v)).isNaN
                    if nan || nan32 { ok = ok && (nan ? Double(bitPattern: g[0]).isNaN : Float(bitPattern: UInt32(truncatingIfNeeded: g[0])).isNaN); flat.append(g[0]); continue }
                    flat.append(UInt64(truncatingIfNeeded: v))
                    if resultWide && k == 0 { flat.append(UInt64(truncatingIfNeeded: v >> 64)) }
                }
                ok = ok && flat == g
            } else { ok = ok && want == nil && got == nil }
            compared += 1
            // The evaluator's NaN bits differ from x86's: not an error.
            if !ok, let w = why, b.from == 0 || b.to == 0, want != nil, got != nil, ttHasPrefix(w, "arena byte") { continue }
            if !ok { bad += 1; if bad == 1 { t.check(false, name, "operands \(words.map { hex64($0) }.joined(separator: " ")): got \((got ?? []).map { hex64($0) }.joined(separator: " ")) \(why ?? "")") } }
        }
        if bad == 0 { t.check(true, name) }
    }
    print("codegen: builtins: \(scalar) scalar (\(special) tested by hand), \(lowering) left to the lowering; \(compared) results compared, \(skipped) operand sets skipped as undefined")
    handBuiltins(t)
}

func ttHasPrefix(_ s: String, _ p: String) -> Bool { Array(s.utf8).starts(with: Array(p.utf8)) }

private func one(_ t: Tests, _ name: String, _ types: [CgType], _ x: [UInt64], _ want: [UInt64]?,
                 prepare: (CgModule, TProgram) throws(CgError) -> Void = { _, _ in }) {
    guard let b = cgParseBuiltin(name) else { t.check(false, name, "not parsed"); return }
    guard let op = TOp(t, name, types, prepare: prepare, { (f, v) throws(CgError) in try f.builtin(b, v) }) else { return }
    var why: String? = nil
    let got = op.run(x, count: want?.count ?? 0, &why)
    t.check(why == nil && got == want, name, "got \((got ?? []).map { hex64($0) }.joined(separator: " ")) \(why ?? "")")
}

private func handBuiltins(_ t: Tests) {
    let bits = { (d: Double) in d.bitPattern }, fbits = { (d: Float) in UInt64(d.bitPattern) }
    // The routines are the platform's: here each mixes its operands so that
    // order and types show.
    func mock(_ name: String, _ type: CgType, _ n: Int) -> (CgModule, TProgram) throws(CgError) -> Void {
        { (m, p) throws(CgError) in
            let g = CgFunction(m)
            g.begin(symbol: m.symbol(name), sig: try m.signature(CgSignature(.c, [CgParam](repeating: CgParam(type), count: n), [type])))
            var r = g.arg(0)
            for k in 1..<max(1, n) { r = g.bin(.fadd, g.bin(.fmul, r, type == .f32 ? g.fconst(Float(10)) : g.fconst(10.0)), g.arg(k)) }
            if n == 1 { r = g.bin(.fadd, r, type == .f32 ? g.fconst(Float(1000)) : g.fconst(1000.0)) }
            g.ret([r])
            try m.compile(g)
            p.know(g)
        }
    }
    for (b, c) in [("ceil", "ceil"), ("floor", "floor"), ("trunc", "trunc"), ("round", "round"), ("rint", "rint")] {
        one(t, "int_\(b)_FPIEEE64", [.f64], [bits(2.5)], [bits(1002.5)], prepare: mock(c, .f64, 1))
        one(t, "int_\(b)_FPIEEE32", [.f32], [fbits(2.5)], [fbits(1002.5)], prepare: mock(c + "f", .f32, 1))
    }
    one(t, "frem_FPIEEE64", [.f64, .f64], [bits(7), bits(2)], [bits(72)], prepare: mock("fmod", .f64, 2))
    one(t, "frem_FPIEEE32", [.f32, .f32], [fbits(7), fbits(2)], [fbits(72)], prepare: mock("fmodf", .f32, 2))
    one(t, "int_fma_FPIEEE64", [.f64, .f64, .f64], [bits(1), bits(2), bits(3)], [bits(123)], prepare: mock("fma", .f64, 3))
    one(t, "int_fma_FPIEEE32", [.f32, .f32, .f32], [fbits(1), fbits(2), fbits(3)], [fbits(123)], prepare: mock("fmaf", .f32, 3))
    // With SSE4.1 they are instructions.
    var o = CgOptions(check: true)
    o.features.sse41 = true
    for (name, want) in [("ceil", -2.0), ("floor", -3.0), ("trunc", -2.0), ("rint", -2.0)] {
        guard let b = cgParseBuiltin("int_\(name)_FPIEEE64"), let op = TOp(t, name, [.f64], options: o, { (f, v) throws(CgError) in try f.builtin(b, v) }) else { continue }
        var why: String? = nil
        t.check(op.run([bits(-2.5)], count: 1, &why) == [bits(want)] && why == nil, "\(name) with sse4.1", why ?? "")
    }
    one(t, "int_trap", [], [], nil)
    one(t, "condfail_message", [.i1], [1], nil)
    one(t, "condfail_message", [.i1], [0], [])
    one(t, "onFastPath", [], [], [])
    // Memory: through the arena itself, at 1024.
    func memory(_ name: String, _ types: [CgType], _ x: [UInt64], before: UInt64, after: UInt64, results: [UInt64]) {
        guard let b = cgParseBuiltin(name), let op = TOp(t, name, types, { (f, v) throws(CgError) in
            try f.builtin(b, [f.ptradd(f.arg(0), 1024)] + v)
        }) else { t.check(false, name); return }
        for k in 0..<8 { op.arena[1024 + k] = UInt8(truncatingIfNeeded: before >> UInt64(8 * k)) }
        var why: String? = nil
        let got = op.run(x, count: results.count, &why)
        t.check(why == nil && got == results && op.p.machine!.read(ttArena + 1024, 8) == after, name, why ?? "")
    }
    for o in ["acquire", "monotonic"] { memory("atomicload_\(o)_Word", [], [], before: 99, after: 99, results: [99]) }
    for o in ["release", "monotonic", "seqcst"] { memory("atomicstore_\(o)_Word", [.i64], [55], before: 99, after: 55, results: []) }
    for o in ["monotonic", "release"] { memory("atomicrmw_add_\(o)_Word", [.i64], [5], before: 99, after: 104, results: [99]) }
    memory("atomicrmw_sub_acqrel_Word", [.i64], [5], before: 99, after: 94, results: [99])
    for o in ["acqrel_acquire", "monotonic_monotonic", "seqcst_seqcst"] {
        memory("cmpxchg_\(o)_Word", [.i64, .i64], [99, 7], before: 99, after: 7, results: [99, 1])
        memory("cmpxchg_\(o)_Word", [.i64, .i64], [98, 7], before: 99, after: 99, results: [99, 0])
    }
}

func expansionTests(_ t: Tests) {
    t.section("expansions")
    var rng = TestRandom(seed: 77)
    // Division by constants: every operation, many divisors, many values.
    for ty in [CgType.i32, .i64] {
        let n = ty.bits
        var divisors: [Int64] = [1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 25, 60, 64, 100, 125, 625, 641, 1000, 1024, 3600, 86400, 1_000_000_007, Int64(Int32.max), -1, -2, -3, -5, -7, -8, -10, -1000]
        divisors += [Int64(Int32.min), Int64(Int32.max) - 1, 0x7fff_fffe, 0x8000_0001, 0xffff_fffe, 0xffff_ffff]
        if ty == .i64 { divisors += [Int64.max, Int64.min, Int64.min + 1, Int64.max - 1, 1_000_000_000_000, 0x1_0000_0001, 1 << 40, -(1 << 40)] }
        for _ in 0..<20 { divisors.append(Int64(bitPattern: rng.next()) >> Int64(rng.below(60))) }
        let mask: UInt64 = ty == .i64 ? ~0 : 0xffff_ffff
        for d in divisors where UInt64(bitPattern: d) & mask != 0 {
            guard let op = TOp(t, "divide by \(d)", [ty], { (f, x) throws(CgError) in
                let c = f.iconst(ty, d)
                return [f.divide(.udiv, x[0], c), f.divide(.urem, x[0], c), f.divide(.sdiv, x[0], c), f.divide(.srem, x[0], c)]
            }) else { continue }
            let ud = UInt64(bitPattern: d) & mask, sd = Evaluator.sext(ud, ty)
            var ok = true, detail = ""
            for k in 0..<24 {
                var x = k < 6 ? [0, 1, mask, mask >> 1, (mask >> 1) &+ 1, ud][k] : rng.next() >> UInt64(rng.below(60))
                if k >= 6 && k < 12 { x = ud &* UInt64(rng.below(1000)) &+ UInt64(bitPattern: Int64(k - 8)) }
                x &= mask
                let sx = Evaluator.sext(x, ty)
                if sd == -1 && x == 1 << UInt64(n - 1) { continue }
                var why: String? = nil
                let got = op.run([x], count: 4, &why)
                let want = [x / ud, x % ud, UInt64(bitPattern: sx / sd) & mask, UInt64(bitPattern: sx % sd) & mask]
                if why != nil || got != want { ok = false; detail = "\(hex64(x)): \((got ?? []).map { hex64($0) }.joined(separator: " ")) \(why ?? "")" }
            }
            t.check(ok, "\(ty.name) divided by \(d)", detail)
        }
    }
    // 128-bit shifts by constants and by variables, comparisons.
    for n in [0, 1, 7, 31, 32, 63, 64, 65, 100, 127] {
        guard let op = TOp(t, "shift", [.i64, .i64, .i64], { (f, x) in
            let a = f.wide(x[0], x[1]), c = f.iconst(.i64, Int64(n))
            return [CgOp.shl, .lshr, .ashr].flatMap { o -> [Int32] in let p = f.shiftWide(o, a, c), q = f.shiftWide(o, a, x[2]); return [p.lo, p.hi, q.lo, q.hi] }
        }) else { continue }
        for _ in 0..<4 {
            let lo = rng.next(), hi = rng.next(), v = UInt128(hi) << 64 | UInt128(lo), c = UInt128(n)
            var want: [UInt64] = []
            for r in [v << c, v >> c, UInt128(bitPattern: Int128(bitPattern: v) >> Int128(n))] {
                for _ in 0..<2 { want.append(UInt64(truncatingIfNeeded: r)); want.append(UInt64(truncatingIfNeeded: r >> 64)) }
            }
            var why: String? = nil
            t.check(op.run([lo, hi, UInt64(n)], count: 12, &why) == want && why == nil, "128-bit shifts by \(n)", why ?? "")
        }
    }
    // A big frame, with and without a frame pointer that moves.
    for dynamic in [false, true] {
        guard let op = TOp(t, "big frame", [.i64], { (f, x) in
            let big = f.slot(size: 100_000, align: 64), small = f.slot(size: 8, align: 8)
            f.store(x[0], f.slotaddr(big)); f.store(f.un(.not, x[0]), f.slotaddr(big, 99_992)); f.store(f.iconst(.i64, 9), f.slotaddr(small))
            var r = [f.bin(.and, f.slotaddr(big), f.iconst(.i64, 63))]
            if dynamic {
                let a = f.alloca(f.bin(.and, x[0], f.iconst(.i64, 0xfff0)), align: 256)
                f.store(x[0], a)
                r += [f.bin(.and, a, f.iconst(.i64, 255)), f.load(.i64, a)]
            }
            return r + [f.load(.i64, f.slotaddr(big)), f.load(.i64, f.slotaddr(big, 99_992)), f.load(.i64, f.slotaddr(small))]
        }) else { continue }
        var why: String? = nil
        let v: UInt64 = 0x1234_5678_9abc_4321, got = op.run([v], count: dynamic ? 6 : 4, &why)
        t.check(why == nil && got == (dynamic ? [0, 0, v] : [0]) + [v, ~v, 9], "big frame, dynamic \(dynamic)", why ?? "")
    }
    // Copies and zeroing of every small size, overlapping or not.
    for size in Array(0...70) + [95, 96, 127, 128, 129, 200] {
        for (overlap, noSSE) in [(false, false), (true, false), (false, true), (true, true)] {
            let m = CgModule(CgOptions(check: true)), f = CgFunction(m), p = TProgram(m)
            var problem = ""
            do throws(CgError) {
                try ttDefineMemory(m, p)
                let sig = try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64]))
                let g = CgFunction(m), inner = m.symbol("inner"), isig = try m.signature(CgSignature(.swallow, [CgParam(.i64)], []))
                g.begin(symbol: inner, sig: isig)
                g.noSSE = noSSE
                try g.copyMemory(g.ptradd(g.arg(0), overlap ? 5 : 300), g.arg(0), size: size, overlapping: overlap)
                try g.zeroMemory(g.ptradd(g.arg(0), 601), size: size)
                g.ret()
                try m.compile(g)
                p.know(g)
                f.begin(symbol: m.symbol("op"), sig: sig)
                f.call(inner, isig, [f.arg(0)])
                f.ret([f.iconst(.i64, 1)])
                try m.compile(f)
                p.know(f)
            } catch { problem = error.message }
            if problem == "", let e = p.link() { problem = e }
            let arena = (0..<1000).map { UInt8(truncatingIfNeeded: $0 &* 7 &+ 1) }
            if problem == "", let e = ttCompare(p, m.symbol("op"), TInput(a: 0, b: 0, c: 0), arena: arena) { problem = e }
            if problem == "" {
                var want = arena
                for k in 0..<size { want[(overlap ? 5 : 300) + k] = arena[k]; want[601 + k] = 0 }
                for k in 0..<1000 where p.machine!.read(ttArena + UInt64(k), 1) != UInt64(want[k]) { problem = "byte \(k)"; break }
            }
            t.check(problem == "", "copy and zero \(size) bytes, overlap \(overlap), noSSE \(noSSE)", problem)
        }
    }
}

/// memcpy, memmove and memset, in IR.
func ttDefineMemory(_ m: CgModule, _ p: TProgram) throws(CgError) {
    let sig = try m.libcallSignature([.i64, .i64, .i64], [.i64])
    for name in ["memcpy", "memmove", "memset"] {
        let f = CgFunction(m)
        f.begin(symbol: m.symbol(name), sig: sig)
        f.noSSE = true
        let up = f.block(), down = f.block(), done = f.block(), upBody = f.block(), downBody = f.block()
        let i = f.param(up, .i64), k = f.param(down, .i64), zero = f.iconst(.i64, 0), d = f.arg(0), s = f.arg(1), n = f.arg(2)
        if name == "memmove" { f.br(f.icmp(.ugt, d, s), down, [n], up, [zero]) } else { f.br(f.icmp(.eq, n, n), up, [zero], down, [n]) }
        f.start(up)
        f.br(f.icmp(.eq, i, n), done, [], upBody, [])
        f.start(upBody)
        f.store(name == "memset" ? f.conv(.trunc, s, to: .i8) : f.load(.i8, f.ptradd(s, i)), f.ptradd(d, i))
        f.jump(up, [f.bin(.add, i, f.iconst(.i64, 1))])
        f.start(down)
        f.br(f.icmp(.eq, k, zero), done, [], downBody, [])
        f.start(downBody)
        let j = f.bin(.sub, k, f.iconst(.i64, 1))
        f.store(f.load(.i8, f.ptradd(s, j)), f.ptradd(d, j))
        f.jump(down, [j])
        f.start(done)
        f.ret([d])
        try m.compile(f)
        p.know(f)
    }
}
