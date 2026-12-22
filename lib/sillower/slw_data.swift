// Static data: globals with the values their initialisers compute.

/// The storage of a constant, with addresses to be filled in by the linker.
struct SlwConstant {
    var bytes: [UInt8]
    var relocs: [CgDataReloc] = []

    init(size: Int) { bytes = [UInt8](repeating: 0, count: size) }

    mutating func put(_ v: UInt64, at: Int, size: Int) {
        for k in 0 ..< size where at + k < bytes.count { bytes[at + k] = UInt8(truncatingIfNeeded: k < 8 ? v >> UInt64(8 * k) : 0) }
    }
    mutating func put(_ c: SlwConstant, at: Int) {
        for k in c.bytes.indices where at + k < bytes.count { bytes[at + k] = c.bytes[k] }
        for var r in c.relocs { r.offset += at; relocs.append(r) }
    }
}

extension SlwModule {
    /// More than this in one global is an error.
    static let maxGlobalSize = 1 << 30

    func lowerGlobal(_ g: GlobalVariable) throws(SlwError) {
        let s = try symbol(g)
        if g.isDefinedExternally && g.staticInitializerInstructions == nil { return }
        let l = try layouts.layout(g.type.bridged)
        if l.isDynamic || l.size > SlwModule.maxGlobalSize { throw SlwError("a global of the type " + slwName(g.type.bridged.ast)) }
        var d = CgData(symbol: s, size: l.size, align: max(l.align, 1))
        d.retain = g.nsilMarkedAsUsed
        if let list = g.staticInitializerInstructions {
            let c = try constant(list)
            guard c.bytes.count == l.size else { throw SlwError("an initialiser of another size") }
            d.bytes = c.bytes; d.relocs = c.relocs
            d.writable = !g.isLet
        }
        d.section = SlwModule.attribute("section", g.nsilOtherAttributes)
        let data = d
        try cg { () throws(CgError) in try self.module.define(data) }
    }

    /// The value of the last instruction.
    private func constant(_ list: InstructionList) throws(SlwError) -> SlwConstant {
        var values: [SwiftObject: SlwConstant] = [:], last: SlwConstant? = nil
        for i in list {
            let c = try constant(i, &values)
            if let v = i as? SingleValueInstruction { values[SwiftObject(v)] = c }
            last = c
        }
        guard let last else { throw SlwError("an empty initialiser") }
        return last
    }

    private func constant(_ i: Instruction, _ values: inout [SwiftObject: SlwConstant]) throws(SlwError) -> SlwConstant {
        func operand(_ k: Int) throws(SlwError) -> SlwConstant {
            guard k < i.operands.count, let c = values[i.operands[k].value.bridged.obj] else { throw SlwError("an initialiser uses a value from elsewhere") }
            return c
        }
        guard let v = i as? SingleValueInstruction else { throw SlwError("\(i.nsilKind.name) in an initialiser") }
        let t = v.type.bridged
        if t.isAddress() {
            guard i.nsilKind == .globalAddrInst, let g = i as? GlobalAddrInst else { throw SlwError("\(i.nsilKind.name) in an initialiser") }
            return try address(try symbol(g.global))
        }
        if i.nsilKind == .vectorInst {
            // Its type is the element's: the array is what it is stored in.
            guard i.operands.count > 0 else { throw SlwError("vector: no elements") }
            let e = try layouts.layout(i.operands[0].value.type.bridged), n = i.operands.count
            var c = SlwConstant(size: e.stride * n)
            for k in 0 ..< n { c.put(try operand(k), at: k * e.stride) }
            return c
        }
        let l = try layouts.layout(t)
        var c = SlwConstant(size: l.size)
        switch i.nsilKind {
        case .integerLiteralInst, .floatLiteralInst:
            if t.ast.node.kind == .builtinIntegerLiteral { throw SlwError("integer_literal of Builtin.IntLiteral") }
            for (k, w) in slwLiteralWords(i).enumerated() where k * 8 < l.size { c.put(w, at: k * 8, size: min(8, l.size - k * 8)) }
            // Beyond the width of an odd integer there is nothing.
            if t.ast.node.kind == .builtinInteger { c.mask(t.ast.node.a) }
        case .stringLiteralInst: return try address(try string(slwStringBytes(i)))
        case .structInst, .tupleInst:
            guard case .record(let fields) = l.shape, fields.count == i.operands.count else { throw SlwError("\(i.nsilKind.name): not a record") }
            for (k, f) in fields.enumerated() {
                let x = try operand(k)
                guard x.bytes.count == f.layout.size else { throw SlwError("\(i.nsilKind.name): a field of another size") }
                c.put(x, at: f.offset)
            }
        case .enumInst:
            guard let e = i as? EnumInst, case .enumeration(let layout) = l.shape, e.caseIndex >= 0, e.caseIndex < layout.payloads.count else { throw SlwError("enum: not an enum") }
            if e.operands.count > 0 { c.put(try operand(0), at: 0) }
            let p = layout.pattern(e.caseIndex)
            for k in 0 ..< l.size { c.bytes[k] |= UInt8(truncatingIfNeeded: p.extract(k * 8, 8)) }
        case .functionRefInst:
            guard let f = i as? FunctionRefInst else { throw SlwError("function_ref") }
            return try address(try symbol(f.referencedFunction))
        case .addressToPointerInst: return try operand(0)
        case .builtinInst:
            guard let b = i as? BuiltinInst else { throw SlwError("builtin") }
            let name = b.name.string
            // A pointer and an integer of its size are the same bytes.
            guard name == "inttoptr_Word" || name == "inttoptr_Int64" || name == "ptrtoint_Word" || name == "ptrtoint_Int64" else {
                throw SlwError("builtin \"" + name + "\" in an initialiser")
            }
            let x = try operand(0)
            guard x.bytes.count == 8, l.size == 8 else { throw SlwError("builtin \"" + name + "\" in an initialiser: another size") }
            return x
        case .thinToThickFunctionInst: c.put(try operand(0), at: 0)
        default: throw SlwError("\(i.nsilKind.name) in an initialiser")
        }
        return c
    }

    private func address(_ s: Int32) throws(SlwError) -> SlwConstant {
        var c = SlwConstant(size: 8)
        c.relocs.append(CgDataReloc(offset: 0, symbol: s))
        return c
    }
}

extension SlwConstant {
    /// Clears everything from bit `width` on.
    mutating func mask(_ width: Int) {
        for k in bytes.indices where k * 8 + 8 > width { bytes[k] &= width <= k * 8 ? 0 : UInt8(truncatingIfNeeded: 1 << (width - k * 8) - 1) }
    }
}

/// The words of integer_literal and float_literal, sign-extended to 128 bits.
func slwLiteralWords(_ i: Instruction) -> [UInt64] {
    if let d = i.detail, !d.words.isEmpty {
        var w = d.words.map { UInt64(truncatingIfNeeded: $0) }
        while w.count < 2 { w.append(w[w.count - 1] >> 63 != 0 ? ~0 : 0) }
        return w
    }
    return [UInt64(bitPattern: Int64(i.nsilPayload)), i.nsilPayload < 0 ? ~0 : 0]
}

func slwStringBytes(_ i: Instruction) throws(SlwError) -> [UInt8] {
    guard let s = i as? StringLiteralInst else { throw SlwError("string_literal") }
    switch s.encoding {
    case .Bytes, .UTF8, .UTF8_OSLOG: break
    default: throw SlwError("string_literal of this encoding")
    }
    let r = s.bridged.StringLiteralInst_getValue()
    return Array(UnsafeBufferPointer(start: r.data, count: r.count))
}
