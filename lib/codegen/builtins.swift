// lib/codegen: Swift's scalar `Builtin` operations as IR. The SIL lowering
// parses each distinct name once (cgParseBuiltin) and then calls
// f.builtin(parsed, operands).
//
// Operand and result values, by Builtin type:
//
//   Int1                       i1
//   Int8 Int16 Int32 Int64     i8...i64
//   Word RawPointer            i64
//   Int5 Int7                  i8    (any other width up to 64: the next
//   Int14 Int24                i16 i32   bigger type, always zero-extended)
//   Int128 IntLiteral          two values, i64 low half first
//   FPIEEE16 32 64             i16, f32, f64
//
// Operations that depend on a Swift type or call the runtime are the
// lowering's own: cgLoweringBuiltins says how each one is meant to be done.

struct CgBuiltin {
    enum Kind: UInt8 {
        case arith          // op on (a, b)
        case checked        // op -> (value, overflow); a third operand is ignored
        case compare, floatCompare
        case convert        // op from -> to
        case checkedTrunc   // to a signed or unsigned narrower integer -> (value, overflow)
        case bitcast
        case unary          // neg-like integer and float operations
        case math           // a library routine by name
        case memmove, memcpy, memset
        case atomicLoad, atomicStore, atomicRMW, cmpxchg, fence
        case expect         // the first operand (aux 1: which isn't negative)
        case nothing        // no code
        case constant       // imm
        case trap, condfail
    }
    var kind: Kind
    var op = CgOp.add
    var aux: UInt8 = 0
    /// Widths of the operand and the result, for integers; 0 for floats.
    var from = 0, to = 0
    var fromType = CgType.i64, toType = CgType.i64
    /// The source of a checked truncation is signed.
    var fromSigned = false
    var imm: Int64 = 0
    var order = CgOrder.monotonic
    var name = ""
}

/// Builtins below the lowering's level, and what they become there.
let cgLoweringBuiltins: [(String, String)] = [
    ("allocRaw", "call swift_slowAlloc"),
    ("allocRawTyped", "call swift_slowAllocTyped"),
    ("allocErrorBoxTyped", "call the typed-throws box allocator"),
    ("deallocRaw", "call swift_slowDealloc"),
    ("deallocRawTyped", "call swift_slowDeallocTyped"),
    ("deallocErrorBoxTyped", "call the typed-throws box deallocator"),
    ("copyArray", "trivial: copyMemory or call memcpy; else a loop of retains and stores"),
    ("takeArrayBackToFront", "call memmove, or copyMemory(overlapping:)"),
    ("takeArrayFrontToBack", "call memmove, or copyMemory(overlapping:)"),
    ("takeArrayNoAlias", "call memcpy, or copyMemory"),
    ("assignCopyArrayBackToFront", "trivial: memmove; else a loop"),
    ("assignCopyArrayFrontToBack", "trivial: memmove; else a loop"),
    ("assignCopyArrayNoAlias", "trivial: memcpy; else a loop"),
    ("destroyArray", "trivial: nothing; else a loop of releases"),
    ("getEnumTag", "load the tag as the type's layout says"),
    ("sizeof", "iconst, from the layout"),
    ("strideof", "iconst, from the layout"),
    ("ispod", "iconst.i1, from the layout"),
    ("is_same_metatype", "icmp eq of the metatype addresses"),
    ("once", "load the token, br if done, else (cold) call swift_once"),
    ("prepareInitialization", "nothing: the address is written next"),
    ("zeroInitializer", "zero constants, one per scalar; or zeroMemory for an address"),
    ("stackAlloc", "stacksave, alloca"),
    ("stackDealloc", "stackrestore"),
]

private func cgIntType(_ bits: Int) -> CgType {
    bits <= 1 ? .i1 : bits <= 8 ? .i8 : bits <= 16 ? .i16 : bits <= 32 ? .i32 : .i64
}

/// nil: not a scalar operation (see cgLoweringBuiltins), or unknown.
func cgParseBuiltin(_ name: String) -> CgBuiltin? {
    var parts: [String] = []
    var cur: [UInt8] = []
    for c in name.utf8 {
        if c == 0x5f { parts.append(String(decoding: cur, as: UTF8.self)); cur = [] } else { cur.append(c) }
    }
    parts.append(String(decoding: cur, as: UTF8.self))

    switch name {
    case "int_trap": return CgBuiltin(kind: .trap)
    case "condfail_message": return CgBuiltin(kind: .condfail)
    case "onFastPath", "conditionallyUnreachable": return CgBuiltin(kind: .nothing)
    case "infinite_loop_true_condition": return CgBuiltin(kind: .constant, to: 1, imm: 1)
    default: break
    }

    /// Trailing type names: (bits, type), bits 0 for floats, 128 for Int128 and IntLiteral.
    func type(_ s: String) -> (Int, CgType)? {
        switch s {
        case "Word", "RawPointer": return (64, .i64)
        case "IntLiteral": return (128, .i64)
        case "FPIEEE16": return (16, .i16)
        case "FPIEEE32": return (0, .f32)
        case "FPIEEE64": return (0, .f64)
        default:
            let u = Array(s.utf8)
            guard u.count > 3, u.count < 7, u[0] == 0x49, u[1] == 0x6e, u[2] == 0x74 else { return nil }
            var n = 0
            for c in u[3...] { if c < 0x30 || c > 0x39 { return nil }; n = n * 10 + Int(c - 0x30) }
            if n < 1 || (n > 64 && n != 128) { return nil }
            return (n, cgIntType(n))
        }
    }
    func order(_ s: String) -> CgOrder? {
        switch s {
        case "unordered", "monotonic", "relaxed": return .monotonic
        case "acquire": return .acquire
        case "release": return .release
        case "acqrel": return .acqrel
        case "seqcst": return .seqcst
        default: return nil
        }
    }

    // Atomics: options (volatile, singlethread, weak) don't change the code.
    let first = parts[0]
    if first == "atomicload" || first == "atomicstore" || first == "atomicrmw" || first == "cmpxchg" || first == "fence" {
        var rest = parts[1...].filter { $0 != "volatile" && $0 != "singlethread" && $0 != "weak" }
        var b = CgBuiltin(kind: .fence)
        if first == "atomicrmw" {
            let ops: [(String, CgRMW)] = [("add", .add), ("sub", .sub), ("and", .and), ("or", .or), ("xor", .xor), ("xchg", .xchg), ("nand", .nand), ("max", .smax), ("min", .smin), ("umax", .umax), ("umin", .umin)]
            guard !rest.isEmpty, let o = ops.first(where: { $0.0 == rest[rest.startIndex] }) else { return nil }
            rest.removeFirst()
            b.aux = o.1.rawValue
        }
        guard !rest.isEmpty, let o = order(rest[rest.startIndex]) else { return nil }
        b.order = o
        if first == "fence" { return rest.count == 1 ? b : nil }
        guard let l = rest.last, let t = type(l), t.0 > 1, t.0 < 128 else { return nil }
        b.fromType = t.1; b.from = t.0
        b.kind = first == "atomicload" ? .atomicLoad : first == "atomicstore" ? .atomicStore : first == "atomicrmw" ? .atomicRMW : .cmpxchg
        return b
    }

    // Everything else ends in one or two type names.
    guard let last = type(parts[parts.count - 1]) else { return nil }
    var opName = "", two: (Int, CgType)? = nil
    var end = parts.count - 1
    if end > 1, let t = type(parts[end - 1]) { two = t; end -= 1 }
    if end > 1, two != nil, type(parts[end - 1]) != nil { end -= 1 }        // memmove's third
    for k in 0..<end { opName += (k > 0 ? "_" : "") + parts[k] }
    let source = two ?? last
    var b = CgBuiltin(kind: .arith, from: source.0, to: last.0, fromType: source.1, toType: last.1)
    b.name = opName
    func set(_ k: CgBuiltin.Kind, _ op: CgOp? = nil, aux: UInt8 = 0) -> CgBuiltin {
        b.kind = k; b.aux = aux
        if let o = op { b.op = o }
        return b
    }
    let isFloat = source.0 == 0

    if two != nil {
        switch opName {
        case "trunc", "truncOrBitCast": return set(.convert, .trunc)
        case "zext", "zextOrBitCast": return set(.convert, .zext)
        case "sext", "sextOrBitCast": return set(.convert, .sext)
        case "sitofp": return set(.convert, .sitofp)
        case "uitofp": return set(.convert, .uitofp)
        case "fptosi": return set(.convert, .fptosi)
        case "fptoui": return set(.convert, .fptoui)
        case "fpext": return set(.convert, .fpext)
        case "fptrunc": return set(.convert, .fptrunc)
        case "bitcast": return set(.bitcast)
        case "s_to_s_checked_trunc": b.fromSigned = true; return set(.checkedTrunc, .sext)
        case "s_to_u_checked_trunc": b.fromSigned = true; return set(.checkedTrunc, .zext)
        case "u_to_s_checked_trunc": return set(.checkedTrunc, .sext)
        case "u_to_u_checked_trunc": return set(.checkedTrunc, .zext)
        case "int_memmove": return set(.memmove)
        case "int_memcpy": return set(.memcpy)
        case "int_memset": return set(.memset)
        case "int_expect": return set(.expect)
        default: return nil
        }
    }
    if isFloat {
        switch opName {
        case "fadd": return set(.arith, .fadd)
        case "fsub": return set(.arith, .fsub)
        case "fmul": return set(.arith, .fmul)
        case "fdiv": return set(.arith, .fdiv)
        case "frem": b.name = "fmod"; return set(.math)
        case "fneg": return set(.unary, .fneg)
        case "int_fabs": return set(.unary, .fabs)
        case "int_sqrt": return set(.unary, .fsqrt)
        case "int_copysign": return set(.arith, .fcopysign)
        case "int_ceil", "int_floor", "int_round", "int_rint", "int_trunc", "int_fma":
            b.name = parts[1]
            return set(.math)
        default: break
        }
        let ccs = ["oeq", "ogt", "oge", "olt", "ole", "one", "ord", "uno", "ueq", "ugt", "uge", "ult", "ule", "une"]
        if parts.count == 3 && first == "fcmp", let k = ccs.firstIndex(of: parts[1]) { return set(.floatCompare, .fcmp, aux: UInt8(k)) }
        return nil
    }
    switch opName {
    case "add": return set(.arith, .add)
    case "sub": return set(.arith, .sub)
    case "mul": return set(.arith, .mul)
    case "and": return set(.arith, .and)
    case "or", "stringObjectOr": return set(.arith, .or)
    case "xor": return set(.arith, .xor)
    case "shl": return set(.arith, .shl)
    case "lshr": return set(.arith, .lshr)
    case "ashr": return set(.arith, .ashr)
    case "sdiv", "sdiv_exact": return set(.arith, .sdiv)
    case "udiv", "udiv_exact": return set(.arith, .udiv)
    case "srem": return set(.arith, .srem)
    case "urem": return set(.arith, .urem)
    case "sadd_with_overflow": return set(.checked, .saddo)
    case "uadd_with_overflow": return set(.checked, .uaddo)
    case "ssub_with_overflow": return set(.checked, .ssubo)
    case "usub_with_overflow": return set(.checked, .usubo)
    case "smul_with_overflow": return set(.checked, .smulo)
    case "umul_with_overflow": return set(.checked, .umulo)
    case "int_ctlz": return set(.unary, .ctlz)
    case "int_cttz": return set(.unary, .cttz)
    case "int_ctpop": return set(.unary, .ctpop)
    case "int_bswap": return set(.unary, .bswap)
    case "ptrtoint": b.from = 64; b.fromType = .i64; return set(.convert, .trunc)
    case "inttoptr": b.to = 64; b.toType = .i64; return set(.convert, .zext)
    case "int_expect": return set(.expect)
    case "assumeNonNegative": return set(.expect, aux: 1)
    case "int_is_constant": b.to = 1; return set(.constant)
    default: break
    }
    let ccs: [(String, CgCC)] = [("eq", .eq), ("ne", .ne), ("ult", .ult), ("ule", .ule), ("ugt", .ugt), ("uge", .uge), ("slt", .slt), ("sle", .sle), ("sgt", .sgt), ("sge", .sge)]
    if parts.count == 3 && first == "cmp", let c = ccs.first(where: { $0.0 == parts[1] }) { return set(.compare, .icmp, aux: c.1.rawValue) }
    return nil
}

extension CgFunction {
    /// Keep an odd width zero-extended in its type.
    private func narrowed(_ v: Int32, _ bits: Int) -> Int32 {
        let t = type(v)
        return bits == t.bits || bits > 64 ? v : bin(.and, v, iconst(t, (1 << Int64(bits)) - 1))
    }
    /// An odd-width value sign-extended within its type.
    private func signExtended(_ v: Int32, _ bits: Int) -> Int32 {
        let t = type(v), n = t.bits - bits
        if n <= 0 { return v }
        return bin(.ashr, bin(.shl, v, iconst(t, Int64(n))), iconst(t, Int64(n)))
    }
    /// zext, sext or trunc from one width to another, equal ones included.
    private func resized(_ v: Int32, _ from: Int, _ to: Int, signed: Bool) -> Int32 {
        let t = cgIntType(to), x = signed ? signExtended(v, from) : v, s = type(x)
        if t.bits > s.bits { return narrowed(conv(signed ? .sext : .zext, x, to: t), to) }
        return narrowed(t.bits < s.bits ? conv(.trunc, x, to: t) : x, to)
    }

    /// Emit a scalar builtin. The results, as the table at the top says.
    @discardableResult
    func builtin(_ b: CgBuiltin, _ x: [Int32]) throws(CgError) -> [Int32] {
        func wide(_ k: Int) -> CgWide { CgWide(lo: x[2 * k], hi: x[2 * k + 1]) }
        func pair(_ w: CgWide) -> [Int32] { [w.lo, w.hi] }
        let need: Int
        switch b.kind {
        case .arith, .compare, .checked: need = b.from == 128 ? 4 : 2
        case .floatCompare, .atomicStore, .atomicRMW: need = 2
        case .convert, .checkedTrunc: need = b.from == 128 ? 2 : 1
        case .bitcast, .unary, .atomicLoad, .expect, .condfail: need = 1
        case .math: need = b.name == "fma" ? 3 : b.name == "fmod" ? 2 : 1
        case .memmove, .memcpy, .memset, .cmpxchg: need = 3
        case .fence, .nothing, .constant, .trap: need = 0
        }
        if x.count < need { throw CgError("builtin \(b.name): \(x.count) operands, needs \(need)") }

        switch b.kind {
        case .arith:
            if b.from == 128 {
                switch b.op {
                case .add: return pair(addWide(wide(0), wide(1)))
                case .sub: return pair(subWide(wide(0), wide(1)))
                case .mul: return pair(mulWide(wide(0), wide(1)))
                case .and, .or, .xor: return pair(bitsWide(b.op, wide(0), wide(1)))
                case .shl, .lshr, .ashr: return pair(shiftWide(b.op, wide(0), x[2]))
                default: return pair(try divWide(b.op, wide(0), wide(1)))
                }
            }
            if b.from == 1 {
                // Arithmetic on one bit.
                switch b.op {
                case .add, .sub, .xor: return [bin(.xor, x[0], x[1])]
                case .mul, .and: return [bin(.and, x[0], x[1])]
                case .or: return [bin(.or, x[0], x[1])]
                default: throw CgError("builtin \(b.name) on Int1")
                }
            }
            switch b.op {
            case .sdiv, .srem: return [narrowed(divide(b.op, signExtended(x[0], b.from), signExtended(x[1], b.from)), b.from)]
            case .udiv, .urem: return [divide(b.op, x[0], x[1])]
            case .ashr: return [narrowed(bin(.ashr, signExtended(x[0], b.from), x[1]), b.from)]
            case .add, .sub, .mul, .shl: return [narrowed(bin(b.op, x[0], x[1]), b.from)]
            default: return [bin(b.op, x[0], x[1])]
            }
        case .checked:
            if b.from == 128 {
                switch b.op {
                case .uaddo, .usubo, .saddo, .ssubo:
                    let r = checkedWide(b.op == .uaddo ? .uadd128o : b.op == .usubo ? .usub128o : b.op == .saddo ? .sadd128o : .ssub128o, wide(0), wide(1))
                    return [r.value.lo, r.value.hi, r.overflow]
                case .umulo: let r = umulWideChecked(wide(0), wide(1)); return [r.value.lo, r.value.hi, r.overflow]
                default: throw CgError("builtin \(b.name) on Int128")
                }
            }
            if b.from != b.fromType.bits || b.from == 1 { throw CgError("builtin \(b.name) on Int\(b.from)") }
            let r = checked(b.op, x[0], x[1])
            return [r.value, r.overflow]
        case .compare:
            let cc = CgCC(rawValue: b.aux)!
            if b.from == 128 { return [icmpWide(cc, wide(0), wide(1))] }
            if cc.rawValue >= 12 { return [icmp(cc, signExtended(x[0], b.from), signExtended(x[1], b.from))] }
            return [icmp(cc, x[0], x[1])]
        case .floatCompare: return [fcmp(CgFCC(rawValue: b.aux)!, x[0], x[1])]
        case .convert:
            switch b.op {
            case .trunc, .zext, .sext:
                if b.from == 128 { return b.to == 128 ? [x[0], x[1]] : [resized(x[0], 64, b.to, signed: false)] }
                if b.to == 128 {
                    let v = resized(x[0], b.from, 64, signed: b.op == .sext)
                    return pair(b.op == .sext ? sextWide(v) : zextWide(v))
                }
                return [resized(x[0], b.from, b.to, signed: b.op == .sext)]
            case .sitofp: return [conv(.sitofp, signExtended(x[0], b.from), to: b.toType)]
            default: return [conv(b.op, x[0], to: b.toType)]
            }
        case .checkedTrunc:
            // Overflow: extending the result back doesn't give the operand.
            // A signed value that must be unsigned: negative is overflow too.
            let signedResult = b.op == .sext
            let low = resized(x[0], min(b.from, 64), b.to, signed: false)
            if b.from == 128 {
                if b.to == 128 { return [x[0], x[1], signedResult == b.fromSigned ? iconst(.i1, 0) : icmp(.slt, x[1], iconst(.i64, 0))] }
                let back = resized(low, b.to, 64, signed: signedResult)
                let high = signedResult ? bin(.ashr, back, iconst(.i64, 63)) : iconst(.i64, 0)
                var o = icmpWide(.ne, wide(0), CgWide(lo: back, hi: high))
                if signedResult && !b.fromSigned { o = bin(.or, o, icmp(.slt, x[1], iconst(.i64, 0))) }
                return [low, o]
            }
            let back = resized(low, b.to, b.from, signed: signedResult)
            var o = icmp(.ne, x[0], back)
            if signedResult && !b.fromSigned { o = bin(.or, o, icmp(.slt, signExtended(x[0], b.from), iconst(b.fromType, 0))) }
            return [low, o]
        case .bitcast:
            if b.fromType.isFloat == b.toType.isFloat { return [x[0]] }
            return [conv(.bitcast, x[0], to: b.toType)]
        case .unary:
            if b.from == 128 { throw CgError("builtin \(b.name) on Int128") }
            if b.op == .ctlz && b.from != b.fromType.bits {
                return [bin(.sub, un(.ctlz, x[0]), iconst(b.fromType, Int64(b.fromType.bits - b.from)))]
            }
            if b.op == .cttz && b.from != b.fromType.bits {
                return [un(.cttz, bin(.or, x[0], iconst(b.fromType, 1 << Int64(b.from))))]
            }
            return [un(b.op, x[0])]
        case .math: return [try math(b.name, x.count > need ? Array(x[0..<need]) : x)]
        case .memmove, .memcpy:
            if let n = constant(x[2]), n >= 0 { try copyMemory(x[0], x[1], size: Int(n), overlapping: b.kind == .memmove); return [] }
            try libcall(b.kind == .memmove ? "memmove" : "memcpy", [x[0], x[1], x[2]])
            return []
        case .memset:
            if let n = constant(x[2]), let v = constant(x[1]), v == 0, n >= 0 { try zeroMemory(x[0], size: Int(n)); return [] }
            try libcall("memset", [x[0], type(x[1]) == .i64 ? x[1] : conv(.zext, x[1], to: .i64), x[2]])
            return []
        case .atomicLoad: return [atomicLoad(b.fromType, x[0], b.order)]
        case .atomicStore: atomicStore(x[1], x[0], b.order); return []
        case .atomicRMW: return [atomicRMW(CgRMW(rawValue: b.aux)!, x[0], x[1], b.order)]
        case .cmpxchg: let r = cmpxchg(x[0], expected: x[1], new: x[2], b.order); return [r.old, r.ok]
        case .fence: fence(b.order); return []
        case .expect:
            if b.aux == 1 && type(x[0]).bits == b.from { assumeNonNegative(x[0]) }
            return [x[0]]
        case .nothing: return []
        case .constant: return [iconst(cgIntType(b.to), b.imm)]
        case .trap: trapif(iconst(.i1, 1)); return []
        case .condfail: trapif(x[0]); return []
        }
    }
}
