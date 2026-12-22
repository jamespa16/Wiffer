// The instructions that aren't terminators, and builtins.

extension SlwModule {
    /// A function of the runtime by its C name: EmbeddedRuntime.swift's, or another object's.
    func runtime(_ name: String) throws(SlwError) -> Int32 {
        if let f = body(ofSymbol: name) { return try symbol(f) }
        return module.symbol(name)
    }
}

extension SlwFunctionLowering {
    func instruction(_ i: Instruction) throws(SlwError) {
        if let t = i as? TermInst { try terminator(t); return }
        switch i.nsilKind {
        // Nothing to do.
        case .debugValueInst, .debugStepInst, .deallocStackInst, .allocGlobalInst, .endAccessInst, .fixLifetimeInst, .endLifetimeInst,
             .extendLifetimeInst, .ignoredUseInst:
            break

        // Literals and addresses.
        case .integerLiteralInst, .floatLiteralInst: try literal(i)
        case .stringLiteralInst: try define(i, f.symaddr(try m.string(try slwStringBytes(i))))
        case .functionRefInst:
            guard let r = i as? FunctionRefInst else { throw SlwError("no function") }
            // A callee is asked for where it is called.
            try define(i, f.symaddr(try m.symbol(r.referencedFunction)))
        case .globalAddrInst:
            guard let g = i as? GlobalAddrInst else { throw SlwError("no global") }
            try define(i, f.symaddr(try m.symbol(g.global)))
        case .metatypeInst:
            guard let v = i as? SingleValueInstruction, try layout(v.type).size == 0 else { throw SlwError("a metatype that is a value") }
            try define(i, value([]))

        // The same scalars under another type.
        case .addressToPointerInst, .beginAccessInst, .uncheckedAddrCastInst, .markDependenceInst, .copyableToMoveOnlyWrapperAddrInst,
             .moveOnlyWrapperToCopyableAddrInst:
            try define(i, try value(i, 0))
        case .pointerToAddressInst: try define(i, try scalar(i, 0))
        case .bindMemoryInst, .rebindMemoryInst: try define(i, f.iconst(.i64, 0))
        case .uncheckedTrivialBitCastInst, .uncheckedBitwiseCastInst, .uncheckedValueCastInst: try bitCast(i)
        case .thinToThickFunctionInst: try define(i, value([try scalar(i, 0), f.iconst(.i64, 0)]))

        // Records.
        case .structInst, .tupleInst: try record(i)
        case .structExtractInst:
            guard let x = i as? StructExtractInst else { throw SlwError("no field") }
            try extract(i, x.fieldIndex)
        case .tupleExtractInst:
            guard let x = i as? TupleExtractInst else { throw SlwError("no field") }
            try extract(i, x.fieldIndex)
        case .structElementAddrInst:
            guard let x = i as? StructElementAddrInst else { throw SlwError("no field") }
            try fieldAddress(i, x.fieldIndex)
        case .tupleElementAddrInst:
            guard let x = i as? TupleElementAddrInst else { throw SlwError("no field") }
            try fieldAddress(i, x.fieldIndex)
        case .vectorBaseAddrInst: try define(i, try address(i, 0))

        // Enums.
        case .enumInst:
            guard let e = i as? EnumInst else { throw SlwError("no case") }
            let has = e.operands.count > 0
            try define(i, try makeCase(try layout(e.type), e.caseIndex, has ? try value(i, 0) : nil, has ? try layout(try operand(i, 0).type) : nil))
        case .uncheckedEnumDataInst:
            guard let e = i as? UncheckedEnumDataInst else { throw SlwError("no case") }
            try define(i, try payload(try value(i, 0), try layout(try operand(i, 0).type), e.caseIndex, try layout(e.type)))
        case .selectEnumInst, .selectEnumAddrInst: try selectEnum(i)
        case .initEnumDataAddrInst: try define(i, try address(i, 0))
        case .injectEnumAddrInst:
            guard let e = i as? InjectEnumAddrInst else { throw SlwError("no case") }
            try writeCase(try layout(try operand(i, 0).type.objectType), e.caseIndex, try address(i, 0))
        case .uncheckedTakeEnumDataAddrInst, .uncheckedInPlaceEnumDataAddrInst:
            guard let e = i as? UncheckedEnumDataAddrInstBase else { throw SlwError("no case") }
            let a = try address(i, 0), l = try layout(try operand(i, 0).type.objectType), k = try enumeration(l, e.caseIndex)
            if k.strategy == .multi && !k.pattern(e.caseIndex).isZero {
                if i.nsilKind == .uncheckedInPlaceEnumDataAddrInst { throw SlwError("a payload that shares its bits with the tag") }
                try clearTag(k, try layout(e.type.objectType), a)
            }
            try define(i, a)

        // Memory.
        case .allocStackInst:
            guard let v = i as? AllocStackInst else { throw SlwError("no type") }
            try define(i, try storage(try layout(v.type.objectType)))
        case .loadInst:
            guard let v = i as? LoadInst else { throw SlwError("no type") }
            let l = try layout(v.type)
            if v.loadOwnership == .copy { try trivial(l, v.type) }
            try define(i, try load(l, try address(i, 0)))
        case .storeInst:
            guard let s = i as? StoreInst else { throw SlwError("no type") }
            let v = try operand(i, 0), l = try layout(v.type)
            if s.storeOwnership == .assign { try trivial(l, v.type) }
            try store(try value(of: v), l, try address(i, 1))
        case .copyAddrInst:
            guard let c = i as? CopyAddrInst else { throw SlwError("no type") }
            let t = c.source.type.objectType, l = try layout(t)
            if !c.isTakeOfSource || !c.isInitializationOfDestination { try trivial(l, t) }
            try copy(l, from: try address(i, 0), to: try address(i, 1))
        case .destroyAddrInst:
            let t = try operand(i, 0).type.objectType
            try trivial(try layout(t), t)
        case .indexAddrInst:
            let l = try layout(try operand(i, 0).type.objectType)
            try define(i, f.ptradd(try address(i, 0), try scalar(i, 1), scale: Int64(l.stride)))
        case .indexRawPointerInst: try define(i, f.ptradd(try scalar(i, 0), try scalar(i, 1)))

        case .condFailInst: f.trapif(try scalar(i, 0))
        case .applyInst:
            guard let a = i as? ApplyInst else { throw SlwError("no callee") }
            let c = try call(a)
            // `apply [nothrow]` of a function that could throw.
            try define(i, c.result)
        case .builtinInst:
            guard let b = i as? BuiltinInst else { throw SlwError("no name") }
            let name = b.name.string
            do throws(SlwError) { try define(i, try builtin(b, name)) } catch { throw SlwError(name + ": " + error.message) }
        default: throw SlwError("not supported")
        }
    }

    /// Copying or destroying needs no code; other types aren't handled yet.
    private func trivial(_ l: SlwLayout, _ t: Type) throws(SlwError) {
        if !l.isTrivial { throw SlwError("copying or destroying " + slwName(t.bridged.ast)) }
    }

    private func literal(_ i: Instruction) throws(SlwError) {
        guard let v = i as? SingleValueInstruction else { throw SlwError("no type") }
        if v.type.bridged.ast.node.kind == .builtinIntegerLiteral { throw SlwError("Builtin.IntLiteral") }
        guard let list = try layout(v.type).leaves else { throw SlwError("an integer without registers") }
        let words = slwLiteralWords(i), width = v.type.bridged.ast.node.kind == .builtinInteger ? v.type.bridged.ast.node.a : 64
        var out: [Int32] = []
        for x in list {
            guard x.offset / 8 < words.count else { throw SlwError("too few words") }
            let w = words[x.offset / 8]
            switch x.type {
            case .f32: out.append(f.fconst(Float(bitPattern: UInt32(truncatingIfNeeded: w))))
            case .f64: out.append(f.fconst(Double(bitPattern: w)))
            case .v128: throw SlwError("a vector")
            default: out.append(f.iconst(x.type, Int64(bitPattern: width < 64 ? w & (1 << UInt64(width) - 1) : w)))
            }
        }
        try define(i, value(out))
    }

    private func bitCast(_ i: Instruction) throws(SlwError) {
        guard let v = i as? SingleValueInstruction else { throw SlwError("no type") }
        let from = try layout(try operand(i, 0).type), to = try layout(v.type), x = try value(i, 0)
        if from.size < to.size { throw SlwError("a cast to a larger type") }
        if to.leaves != nil { try define(i, try repack(try source(x, from), to: try leaves(to))) } else { try define(i, x) }
    }

    // MARK: Records

    private func fields(_ l: SlwLayout, _ k: Int) throws(SlwError) -> [SlwField] {
        guard case .record(let fields) = l.shape, k >= 0, k < fields.count else { throw SlwError("no such field") }
        return fields
    }

    private func record(_ i: Instruction) throws(SlwError) {
        guard let v = i as? SingleValueInstruction else { throw SlwError("no type") }
        let l = try layout(v.type)
        guard case .record(let fields) = l.shape, fields.count == i.operands.count else { throw SlwError("another number of fields than the type has") }
        if l.leaves != nil {
            var out: [Int32] = []
            for k in fields.indices { out += scalars(try value(i, k)) }
            try define(i, value(out))
            return
        }
        let s = try storage(l)
        for (k, x) in fields.enumerated() { try store(try value(i, k), x.layout, s, x.offset) }
        try define(i, .memory(s))
    }

    private func extract(_ i: Instruction, _ k: Int) throws(SlwError) {
        let l = try layout(try operand(i, 0).type), list = try fields(l, k), v = try value(i, 0)
        if v.isMemory {
            let at = list[k].offset, x = list[k].layout
            try define(i, x.leaves == nil ? .memory(f.ptradd(v.at, Int64(at))) : try load(x, v.at, at))
            return
        }
        var first = 0
        for x in list[..<k] { first += try leaves(x.layout).count }
        try define(i, SlwValue(at: v.at + Int32(first), count: Int32(try leaves(list[k].layout).count)))
    }

    private func fieldAddress(_ i: Instruction, _ k: Int) throws(SlwError) {
        let l = try layout(try operand(i, 0).type.objectType)
        try define(i, f.ptradd(try address(i, 0), Int64(try fields(l, k)[k].offset)))
    }

    // MARK: Memory

    func copy(_ l: SlwLayout, from: Int32, to: Int32) throws(SlwError) {
        if let list = l.leaves, !l.isEmpty {
            // Everything is read before anything is written: the two can be the same.
            let v = list.map { f.load($0.type, from, Int64($0.offset)) }
            for (k, x) in list.enumerated() { f.store(v[k], to, Int64(x.offset)) }
            return
        }
        try cg { () throws(CgError) in try f.copyMemory(to, from, size: l.size) }
    }

    // MARK: Enums

    private func selectEnum(_ i: Instruction) throws(SlwError) {
        guard let v = i as? SingleValueInstruction else { throw SlwError("no type") }
        let e = try operand(i, 0), l = try layout(e.type.objectType), result = try valueLayout(v.type), list = try leaves(result)
        var s = e.type.isAddress ? source(at: try address(i, 0), l) : try source(try value(i, 0), l)
        let cases = i.detail?.indices ?? [], n = i.operands.count - 1
        guard n == cases.count || n == cases.count + 1, n > 0 else { throw SlwError("as many values as cases were expected") }
        // Without a default the last case is what is left.
        var out = scalars(try value(i, n))
        for (k, c) in cases.enumerated() where k + 1 < n {
            let test = try isCase(l, c, &s), x = scalars(try value(i, k + 1))
            guard x.count == list.count, out.count == list.count else { throw SlwError("a value of another type") }
            for j in list.indices { out[j] = f.select(test, x[j], out[j]) }
        }
        try define(i, value(out))
    }

    // MARK: Builtins

    private func builtin(_ i: BuiltinInst, _ name: String) throws(SlwError) -> SlwValue {
        var x: [Int32] = []
        for o in i.operands {
            let v = try value(of: o.value)
            if v.isMemory { throw SlwError("an operand of too many scalars") }
            x += scalars(v)
        }
        func need(_ n: Int) throws(SlwError) { if x.count != n { throw SlwError("\(x.count) operands, needs \(n)") } }
        /// The type in `<...>`, as it is stored in memory of its own.
        func type() throws(SlwError) -> SlwLayout {
            let t = i.substitutionMap.replacementTypes
            guard t.count == 1 else { throw SlwError("no type") }
            let l = try layouts.layout(layouts.ast.lower(t[0].bridged, opaquePattern: true))
            if l.isDynamic { throw SlwError("a generic type") }
            return l
        }
        if let b = m.scalarBuiltin(name) {
            try m.check(b, x.map { f.type($0) })
            let args = x
            return value(try cg { () throws(CgError) in try f.builtin(b, args) })
        }
        switch name {
        case "prepareInitialization": return value([])
        case "sizeof": return value([f.iconst(.i64, Int64(try type().size))])
        case "strideof": return value([f.iconst(.i64, Int64(try type().stride))])
        case "alignof": return value([f.iconst(.i64, Int64(try type().align))])
        case "ispod": return value([f.iconst(.i1, try type().isTrivial ? 1 : 0)])
        case "zeroInitializer":
            // Of the memory at an address, or a value.
            if x.count > 0 {
                try need(1)
                guard try operand(i, 0).type.isAddress else { throw SlwError("an operand is not an address") }
                let size = try layout(try operand(i, 0).type.objectType).size
                try cg { () throws(CgError) in try f.zeroMemory(x[0], size: size) }
                return value([])
            }
            let l = try layout(i.type)
            if let list = l.leaves { return value(list.map { zero($0.type) }) }
            let s = try storage(l)
            try cg { () throws(CgError) in try f.zeroMemory(s, size: l.size) }
            return .memory(s)
        case "getEnumTag":
            try need(1)
            let l = try type()
            guard try operand(i, 0).type.isAddress else { throw SlwError("an operand is not an address") }
            var s = source(at: x[0], l)
            return value([resize(try caseIndex(l, &s), to: .i32)])
        case "once":
            try need(2)
            // -1 in the token: done (EmbeddedRuntime.swift's swift_once).
            let slow = f.block(cold: true), done = f.block()
            f.br(f.icmp(.eq, f.load(.i64, x[0]), f.iconst(.i64, -1)), done, [], slow)
            f.start(slow)
            f.call(try m.runtime("swift_once"), try cg { () throws(CgError) in try m.module.libcallSignature([.i64, .i64, .i64], []) }, [x[0], x[1], f.iconst(.i64, 0)])
            f.jump(done)
            f.start(done)
            return value([])
        case "deallocErrorBoxTyped":
            try need(3)
            f.call(try m.runtime("swift_deallocObject"), try cg { () throws(CgError) in try m.module.libcallSignature([.i64, .i64, .i64], []) }, x)
            return value([])
        default: throw SlwError("not supported")
        }
    }
}

extension SlwModule {
    /// lib/codegen's description of a builtin, nil if it isn't one of its own.
    func scalarBuiltin(_ name: String) -> CgBuiltin? {
        if let b = builtins[name] { return b }
        let b = cgParseBuiltin(name)
        builtins[name] = .some(b)
        return b
    }

    /// The builtin's name says what its operands are; the SIL has to agree.
    func check(_ b: CgBuiltin, _ types: [CgType]) throws(SlwError) {
        var want: [CgType]
        let t = b.fromType, wide = b.from == 128
        switch b.kind {
        case .arith, .compare, .checked: want = wide ? [.i64, .i64, .i64, .i64] : [t, t]
        case .floatCompare: want = [t, t]
        case .convert, .checkedTrunc: want = wide ? [.i64, .i64] : [t]
        case .bitcast, .unary, .expect: want = wide ? [.i64, .i64] : [t]
        case .condfail: want = [.i1]
        case .math: want = [CgType](repeating: t, count: b.name == "fma" ? 3 : b.name == "fmod" ? 2 : 1)
        case .memmove, .memcpy: want = [.i64, .i64]
        case .memset: want = [.i64]
        case .atomicLoad: want = [.i64]
        case .atomicStore, .atomicRMW: want = [.i64, t]
        case .cmpxchg: want = [.i64, t, t]
        case .fence, .nothing, .constant, .trap: want = []
        }
        if types.count < want.count { throw SlwError("too few operands") }
        for (k, w) in want.enumerated() where types[k] != w { throw SlwError("operand \(k) is \(types[k].name), not \(w.name)") }
    }
}
