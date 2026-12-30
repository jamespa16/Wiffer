// lib/asm: expressions. Parsed with an explicit operator stack (no
// recursion on nesting depth) into reverse Polish, and evaluated with an
// explicit value stack. Precedence follows LLVM's GNU mode:
//   || (1)  && (2)  == != <> < <= > >= (3)  + - (4)  | ^ & ! (5)
//   * / % << >> (6)  unary - ~ ! + (7)

enum AsmExprOp: UInt8 {
    case add, sub, mul, div, mod, shl, shr, and, or, xor, orNot
    case eq, ne, lt, le, gt, ge, land, lor
    case neg, not, lnot, pos      // unary

    var isUnary: Bool { self == .neg || self == .not || self == .lnot || self == .pos }
    var precedence: Int {
        switch self {
        case .lor: return 1
        case .land: return 2
        case .eq, .ne, .lt, .le, .gt, .ge: return 3
        case .add, .sub: return 4
        case .or, .xor, .and, .orNot: return 5
        case .mul, .div, .mod, .shl, .shr: return 6
        case .neg, .not, .lnot, .pos: return 7
        }
    }
}

enum AsmExprItem: Equatable {
    case num(Int64)
    case sym(Int)        // index into the assembler's symbol table
    case op(AsmExprOp)
}

/// An expression in reverse Polish order.
struct AsmExpr {
    var items: [AsmExprItem]
    init(_ items: [AsmExprItem]) { self.items = items }
    init(constant: Int64) { items = [.num(constant)] }

    /// The value if the expression has no symbols (computed now), else nil.
    var constant: Int64? {
        for it in items { if case .sym = it { return nil } }
        guard let v = try? asmEvaluate(self, { _ in nil }) else { return nil }
        return v.isConstant ? v.c : nil
    }
}

/// A relocatable value: c + add - sub, where add/sub are symbol indices
/// (-1 for none).
struct AsmValue {
    var c: Int64
    var add: Int = -1
    var sub: Int = -1
    var isConstant: Bool { add < 0 && sub < 0 }
}

private func asmBinaryOp(_ t: AsmTok) -> AsmExprOp? {
    guard t.kind == .punct else { return nil }
    let s = t.text
    if s.count == 1 {
        switch s[0] {
        case 0x2b: return .add
        case 0x2d: return .sub
        case 0x2a: return .mul
        case 0x2f: return .div
        case 0x25: return .mod
        case 0x26: return .and
        case 0x7c: return .or
        case 0x5e: return .xor
        case 0x21: return .orNot
        case 0x3c: return .lt
        case 0x3e: return .gt
        default: return nil
        }
    }
    if s.count == 2 {
        switch (s[0], s[1]) {
        case (0x3c, 0x3c): return .shl
        case (0x3e, 0x3e): return .shr
        case (0x3d, 0x3d): return .eq
        case (0x21, 0x3d), (0x3c, 0x3e): return .ne
        case (0x3c, 0x3d): return .le
        case (0x3e, 0x3d): return .ge
        case (0x26, 0x26): return .land
        case (0x7c, 0x7c): return .lor
        default: return nil
        }
    }
    return nil
}

/// Parse an expression starting at toks[i]; on return i is past it. Leaf
/// tokens other than numbers (identifiers, `.`, numeric label references)
/// go to `leaf`, which returns the item for them (a symbol, or a number
/// for an absolute symbol). Stops before a token that can't continue the
/// expression (`,`, `(` after an operand, end).
func asmParseExpr(_ toks: [AsmTok], _ i: inout Int, line: Int,
                  _ leaf: (AsmTok) throws(AsmError) -> AsmExprItem) throws(AsmError) -> AsmExpr {
    var out: [AsmExprItem] = []
    // Operator stack: nil is a "(" marker.
    var ops: [AsmExprOp?] = []
    var depth = 0
    var expectOperand = true
    while true {
        if expectOperand {
            guard i < toks.count else { throw AsmError("expected an expression", line: line) }
            let t = toks[i]
            switch t.kind {
            case .number:
                out.append(.num(t.num)); i += 1; expectOperand = false
            case .ident, .numRef:
                out.append(try leaf(t)); i += 1; expectOperand = false
                // `sym@PLT` (a branch to a PLT entry): the same relocation
                // branches get anyway.
                if i + 1 < toks.count && toks[i].isPunct("@") && toks[i + 1].kind == .ident
                    && asmBytesEqual(toks[i + 1].text, "PLT") { i += 2 }
            case .punct:
                if t.isPunct("(") { ops.append(nil); depth += 1; i += 1 }
                else if t.isPunct("-") { ops.append(.neg); i += 1 }
                else if t.isPunct("~") { ops.append(.not); i += 1 }
                else if t.isPunct("!") { ops.append(.lnot); i += 1 }
                else if t.isPunct("+") { ops.append(.pos); i += 1 }
                else { throw AsmError("expected an expression, found '\(t.string)'", line: line) }
                if ops.count > asmMaxTokens { throw AsmError("expression too deep", line: line) }
            default:
                throw AsmError("expected an expression", line: line)
            }
            continue
        }
        if i < toks.count && depth > 0 && toks[i].isPunct(")") {
            while let top = ops.last, let op = top { out.append(.op(op)); ops.removeLast() }
            if !ops.isEmpty { ops.removeLast() }   // the "(" marker
            depth -= 1
            i += 1
            continue
        }
        if i < toks.count, let op = asmBinaryOp(toks[i]) {
            while let top = ops.last, let t = top, t.precedence >= op.precedence {
                out.append(.op(t)); ops.removeLast()
            }
            ops.append(op)
            expectOperand = true
            i += 1
            continue
        }
        break
    }
    if depth != 0 { throw AsmError("missing ')'", line: line) }
    while let top = ops.popLast() {
        guard let op = top else { throw AsmError("missing ')'", line: line) }
        out.append(.op(op))
    }
    return AsmExpr(out)
}

/// Evaluate. `resolve` maps a symbol to its value (constant for an absolute
/// symbol, `AsmValue(c: 0, add: sym)` for a label), or nil to keep it as a
/// symbol term. Only + and - accept symbol terms; at most one added and one
/// subtracted symbol survive.
func asmEvaluate(_ e: AsmExpr, _ resolve: (Int) -> AsmValue?) throws(AsmError) -> AsmValue {
    var st: [AsmValue] = []
    st.reserveCapacity(8)
    for it in e.items {
        switch it {
        case .num(let v): st.append(AsmValue(c: v))
        case .sym(let s): st.append(resolve(s) ?? AsmValue(c: 0, add: s))
        case .op(let op):
            if op.isUnary {
                guard var a = st.popLast() else { throw AsmError("bad expression") }
                if op == .pos { st.append(a); continue }
                guard a.isConstant else { throw AsmError("unary operator on a symbol") }
                switch op {
                case .neg: a.c = 0 &- a.c
                case .not: a.c = ~a.c
                default: a.c = a.c == 0 ? 1 : 0
                }
                st.append(a)
                continue
            }
            guard let b = st.popLast(), let a = st.popLast() else { throw AsmError("bad expression") }
            var r = AsmValue(c: 0)
            switch op {
            case .add:
                if (a.add >= 0 && b.add >= 0) || (a.sub >= 0 && b.sub >= 0) {
                    throw AsmError("expression too complex for a relocation")
                }
                r = AsmValue(c: a.c &+ b.c, add: a.add >= 0 ? a.add : b.add, sub: a.sub >= 0 ? a.sub : b.sub)
            case .sub:
                r = AsmValue(c: a.c &- b.c, add: a.add, sub: a.sub)
                if b.sub >= 0 {
                    if r.add >= 0 { throw AsmError("expression too complex for a relocation") }
                    r.add = b.sub
                }
                if b.add >= 0 {
                    if r.sub >= 0 { throw AsmError("expression too complex for a relocation") }
                    r.sub = b.add
                }
                if r.add >= 0 && r.add == r.sub { r.add = -1; r.sub = -1 }
            default:
                guard a.isConstant && b.isConstant else { throw AsmError("operator needs absolute values") }
                let x = a.c, y = b.c
                switch op {
                case .mul: r.c = x &* y
                case .div:
                    if y == 0 { throw AsmError("division by zero") }
                    r.c = (x == Int64.min && y == -1) ? x : x / y
                case .mod:
                    if y == 0 { throw AsmError("division by zero") }
                    r.c = (x == Int64.min && y == -1) ? 0 : x % y
                case .shl: r.c = (y < 0 || y > 63) ? 0 : x << y
                case .shr: r.c = (y < 0 || y > 63) ? (x < 0 ? -1 : 0) : x >> y
                case .and: r.c = x & y
                case .or: r.c = x | y
                case .xor: r.c = x ^ y
                case .orNot: r.c = x | ~y
                case .eq: r.c = x == y ? -1 : 0
                case .ne: r.c = x != y ? -1 : 0
                case .lt: r.c = x < y ? -1 : 0
                case .le: r.c = x <= y ? -1 : 0
                case .gt: r.c = x > y ? -1 : 0
                case .ge: r.c = x >= y ? -1 : 0
                case .land: r.c = (x != 0 && y != 0) ? 1 : 0
                case .lor: r.c = (x != 0 || y != 0) ? 1 : 0
                default: throw AsmError("bad expression")
                }
            }
            st.append(r)
        }
    }
    guard st.count == 1 else { throw AsmError("bad expression") }
    return st[0]
}
