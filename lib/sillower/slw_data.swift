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
        if let list = g.staticInitializerInstructions, let o = SlwModule.last(list) as? ObjectInst {
            // An object that nobody allocates; its count says so, and is never written.
            var d = CgData(symbol: s, align: max(16, try objectAlignment(o)))
            let c = try constant(list)
            d.bytes = c.bytes; d.relocs = c.relocs; d.size = c.bytes.count
            d.writable = false
            d.retain = g.nsilMarkedAsUsed
            let data = d
            try cg { () throws(CgError) in try self.module.define(data) }
            return
        }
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

    private static func last(_ list: InstructionList) -> Instruction? {
        var r: Instruction? = nil
        for i in list { r = i }
        return r
    }
    private func objectAlignment(_ o: ObjectInst) throws(SlwError) -> Int {
        var a = 8
        for x in o.operands { a = max(a, try layouts.layout(x.value.type.bridged).align) }
        return a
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
            return try address(try symbol(g.global), slwIsSharedObject(g.global) ? dataAlias : 0)
        }
        if i.nsilKind == .vectorInst {
            // Its type is the element's: the array is what it is stored in.
            guard i.operands.count > 0 else { throw SlwError("vector: no elements") }
            let e = try layouts.layout(i.operands[0].value.type.bridged), n = i.operands.count
            var c = SlwConstant(size: e.stride * n)
            for k in 0 ..< n { c.put(try operand(k), at: k * e.stride) }
            return c
        }
        if let o = i as? ObjectInst {
            let class_ = o.type.bridged.ast, l = try layouts.classInstance(class_)
            guard case .record(let fields) = l.shape, fields.count == o.baseOperands.count else { throw SlwError("object: another number of fields than the class has") }
            var tail = 0, at = l.size
            if let e = o.tailOperands.first {
                let e = try layouts.layout(e.value.type.bridged)
                tail = e.stride
                at = slwAlign(l.size, e.align)
            }
            let n = o.tailOperands.count, end = tail.multipliedReportingOverflow(by: n)
            if end.overflow || end.partialValue > SlwModule.maxGlobalSize { throw SlwError("object: too large") }
            var c = SlwConstant(size: at + end.partialValue)
            c.relocs.append(CgDataReloc(offset: 0, symbol: try metadata(class_), addend: 8))
            c.put(~0, at: 8, size: 8)
            for (k, x) in fields.enumerated() {
                let v = try operand(k)
                guard v.bytes.count == x.layout.size else { throw SlwError("object: a field of another size") }
                c.put(v, at: x.offset)
            }
            for k in 0 ..< n {
                let v = try operand(fields.count + k)
                guard v.bytes.count <= tail else { throw SlwError("object: elements of different types") }
                c.put(v, at: at + k * tail)
            }
            return c
        }
        let l = try layouts.layout(t)
        var c = SlwConstant(size: l.size)
        switch i.nsilKind {
        case .globalValueInst:
            guard let g = i as? GlobalValueInst else { throw SlwError("global_value") }
            return try address(try symbol(g.global), dataAlias)
        case .upcastInst, .uncheckedRefCastInst, .valueToBridgeObjectInst, .convertFunctionInst, .rawPointerToRefInst, .refToRawPointerInst,
             .uncheckedTrivialBitCastInst, .uncheckedBitwiseCastInst, .uncheckedValueCastInst, .pointerToAddressInst:
            let x = try operand(0)
            guard x.bytes.count == l.size else { throw SlwError("\(i.nsilKind.name) in an initialiser: another size") }
            return x
        case .structExtractInst, .tupleExtractInst:
            let k = (i as? StructExtractInst)?.fieldIndex ?? (i as? TupleExtractInst)?.fieldIndex ?? -1
            guard case .record(let fields) = try layouts.layout(i.operands[0].value.type.bridged).shape, k >= 0, k < fields.count else { throw SlwError("no such field") }
            return try operand(0).part(fields[k].offset, l.size)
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
            if name == "zextOrBitCast_Word_Int64" || name == "sextOrBitCast_Word_Int64" || name == "truncOrBitCast_Int64_Word" { return try operand(0) }
            if name == "usub_with_overflow_Int64" || name == "stringObjectOr_Int64" || name == "or_Int64" || name == "add_Int64" || name == "sub_Int64" {
                // How a String of a literal is made: the address less 32, and flags above it.
                let x = try operand(0), y = try operand(1)
                guard x.bytes.count == 8, y.bytes.count == 8, y.relocs.isEmpty, x.relocs.count <= 1 else { throw SlwError("builtin \"" + name + "\" in an initialiser") }
                let a = x.word(0), b = y.word(0), isSub = name == "usub_with_overflow_Int64" || name == "sub_Int64"
                if var r = x.relocs.first {
                    // `or` is an addition as long as the address hasn't those bits.
                    if !isSub && name != "add_Int64" && b & 0xFFFF_FFFF_FFFF != 0 { throw SlwError("builtin \"" + name + "\" in an initialiser: address bits") }
                    r.addend = isSub ? r.addend &- Int64(bitPattern: b) : r.addend &+ Int64(bitPattern: b)
                    r.offset = 0
                    c.relocs = [r]
                } else {
                    c.put(isSub ? a &- b : name == "add_Int64" ? a &+ b : a | b, at: 0, size: 8)
                    if name == "usub_with_overflow_Int64" && a < b { c.put(1, at: 8, size: 1) }
                }
                return c
            }
            // A pointer and an integer of its size are the same bytes.
            guard name == "inttoptr_Word" || name == "inttoptr_Int64" || name == "ptrtoint_Word" || name == "ptrtoint_Int64" else {
                throw SlwError("builtin \"" + name + "\" in an initialiser")
            }
            let x = try operand(0)
            guard x.bytes.count == 8, l.size == 8 else { throw SlwError("builtin \"" + name + "\" in an initialiser: another size") }
            if dataAlias != 0, name == "ptrtoint_Word", i.operands[0].value is StringLiteralInst, var r = x.relocs.first {
                r.addend += dataAlias
                var y = x
                y.relocs = [r]
                return y
            }
            return x
        case .thinToThickFunctionInst: c.put(try operand(0), at: 0)
        default: throw SlwError("\(i.nsilKind.name) in an initialiser")
        }
        return c
    }

    private func address(_ s: Int32, _ offset: Int64 = 0) throws(SlwError) -> SlwConstant {
        var c = SlwConstant(size: 8)
        c.relocs.append(CgDataReloc(offset: 0, symbol: s, addend: offset))
        return c
    }
}

extension SlwConstant {
    func word(_ at: Int) -> UInt64 {
        var r: UInt64 = 0
        for k in 0 ..< 8 where at + k < bytes.count { r |= UInt64(bytes[at + k]) << UInt64(8 * k) }
        return r
    }
    func part(_ at: Int, _ size: Int) -> SlwConstant {
        var c = SlwConstant(size: size)
        for k in 0 ..< size where at + k < bytes.count { c.bytes[k] = bytes[at + k] }
        for var r in relocs where r.offset >= at && r.offset + 8 <= at + size { r.offset -= at; c.relocs.append(r) }
        return c
    }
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
