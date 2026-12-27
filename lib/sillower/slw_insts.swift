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
        case .debugValueInst, .debugStepInst, .allocGlobalInst, .endAccessInst, .fixLifetimeInst, .endLifetimeInst,
             .extendLifetimeInst, .ignoredUseInst, .deallocStackRefInst, .markDependenceAddrInst,
             // Exclusivity isn't checked at run time, as upstream without EmbeddedDynamicExclusivity.
             .beginUnpairedAccessInst, .endUnpairedAccessInst:
            break

        // Literals and addresses.
        case .integerLiteralInst, .floatLiteralInst: try literal(i)
        case .stringLiteralInst: try define(i, f.symaddr(try m.string(try slwStringBytes(i))))
        case .functionRefInst:
            guard let r = i as? FunctionRefInst else { throw SlwError("no function") }
            // A callee is asked for where it is called (what is an instruction there is no
            // function of its own then).
            if !slwHasBody(r.referencedFunction), r.uses.allSatisfy({ $0.index == 0 && $0.instruction is ApplyInst }) { break }
            try define(i, f.symaddr(try m.symbol(r.referencedFunction)))
        case .globalAddrInst:
            guard let g = i as? GlobalAddrInst else { throw SlwError("no global") }
            try define(i, try globalAddress(g.global, isObject: false))
        case .metatypeInst:
            guard let v = i as? SingleValueInstruction else { throw SlwError("no type") }
            if try layout(v.type).size == 0 { try define(i, value([])) } else { try define(i, try metatype(v.type.bridged.ast.node.children[0])) }

        case .valueMetatypeInst:
            guard let v = i as? SingleValueInstruction else { throw SlwError("no type") }
            let x = try operand(i, 0), t = v.type.bridged.ast.node.children[0]
            if try layout(v.type).size == 0 { try define(i, value([])) } else if x.type.bridged.ast.getClassOrBoundClass() != nil {
                try define(i, f.load(.i64, x.type.isAddress ? f.load(.i64, try scalar(i, 0)) : try scalar(i, 0)))
            } else if x.type.bridged.ast.node.kind == .archetype, !x.type.isAddress { try define(i, f.load(.i64, try scalar(i, 0))) } else { try define(i, try metatype(t)) }

        // The same scalars under another type.
        case .addressToPointerInst, .beginAccessInst, .uncheckedAddrCastInst, .markDependenceInst, .copyableToMoveOnlyWrapperAddrInst,
             .moveOnlyWrapperToCopyableAddrInst, .upcastInst, .rawPointerToRefInst, .refToRawPointerInst, .valueToBridgeObjectInst,
             .refToBridgeObjectInst, .bridgeObjectToWordInst, .endCOWMutationInst, .endInitLetRefInst,
             .refToUnmanagedInst, .unmanagedToRefInst, .refToUnownedInst, .unownedToRefInst, .convertFunctionInst,
             .convertEscapeToNoEscapeInst, .moveValueInst, .beginBorrowInst, .copyableToMoveOnlyWrapperValueInst,
             .moveOnlyWrapperToCopyableValueInst, .uncheckedOwnershipConversionInst, .dropDeinitInst:
            try define(i, try value(i, 0))
        case .beginDeallocRefInst: try beginDealloc(i)
        case .bridgeObjectToRefInst: try define(i, f.bin(.and, try scalar(i, 0), f.iconst(.i64, 0x0FFF_FFFF_FFFF_FFF8)))
        case .uncheckedRefCastInst: try bitCast(i)

        // Reference counts.
        case .strongRetainInst, .retainValueInst, .unmanagedRetainValueInst, .strongReleaseInst, .releaseValueInst, .unmanagedReleaseValueInst, .destroyValueInst:
            let isCopy = i.nsilKind == .strongRetainInst || i.nsilKind == .retainValueInst || i.nsilKind == .unmanagedRetainValueInst
            let v = try operand(i, 0)
            try count(isCopy ? .copy : .destroy, try layout(v.type), try value(i, 0), onlyFields: v is DropDeinitInst)
        case .retainValueAddrInst, .releaseValueAddrInst:
            try count(i.nsilKind == .retainValueAddrInst ? .copy : .destroy, try layout(try operand(i, 0).type.objectType), at: try address(i, 0))
        case .copyValueInst, .strongCopyUnmanagedValueInst:
            guard let v = i as? SingleValueInstruction else { throw SlwError("no type") }
            // As what comes out: what is unmanaged itself isn't counted.
            try count(.copy, try layout(v.type), try value(i, 0))
            try define(i, try value(i, 0))
        case .isUniqueInst:
            let l = try layout(try operand(i, 0).type.objectType), a = try address(i, 0)
            guard let r = l.plainReferences(), r.count == 1 else { throw SlwError("not one reference") }
            try define(i, try isUnique(f.load(.i64, a, Int64(r[0].offset)), r[0].ref, l))
        case .beginCOWMutationInst:
            guard let b = i as? BeginCOWMutationInst else { throw SlwError("no results") }
            try beginCOW(b)

        // Classes.
        case .allocRefInst:
            guard let a = i as? AllocRefInst else { throw SlwError("no type") }
            try allocRef(a)
        case .deallocRefInst: try deallocRef(i)
        case .deallocPartialRefInst: try deallocPartialRef(i)
        case .refElementAddrInst:
            guard let r = i as? RefElementAddrInst else { throw SlwError("no field") }
            try refElement(r)
        case .refTailAddrInst: try refTail(i)
        case .tailAddrInst: try tailAddress(i)
        case .classMethodInst:
            guard let c = i as? ClassMethodInst else { throw SlwError("no method") }
            try classMethod(c)
        case .globalValueInst:
            guard let g = i as? GlobalValueInst else { throw SlwError("no global") }
            try define(i, try globalAddress(g.global, isObject: true))

        // Boxes, closures, coroutines.
        case .allocBoxInst:
            guard let a = i as? AllocBoxInst else { throw SlwError("no type") }
            try allocBox(a)
        case .projectBoxInst:
            guard let p = i as? ProjectBoxInst else { throw SlwError("no type") }
            try projectBox(p)
        case .deallocBoxInst: try deallocBox(i)
        case .partialApplyInst:
            guard let p = i as? PartialApplyInst else { throw SlwError("no callee") }
            try partialApply(p)
        case .beginApplyInst:
            guard let b = i as? BeginApplyInst else { throw SlwError("no callee") }
            try beginApply(b)
        case .endApplyInst:
            try endApply(try operand(i, 0), unwind: false)
            try define(i, value([]))
        case .abortApplyInst: try endApply(try operand(i, 0), unwind: true)
        case .pointerToAddressInst: try define(i, try scalar(i, 0))
        case .bindMemoryInst, .rebindMemoryInst: try define(i, f.iconst(.i64, 0))
        case .uncheckedTrivialBitCastInst, .uncheckedBitwiseCastInst, .uncheckedValueCastInst: try bitCast(i)
        case .destroyNotEscapedClosureInst:
            // (closure) -> whether somebody else still has it
            let v = scalars(try value(i, 0))
            guard let x = v.last else { throw SlwError("not a closure") }
            let none = f.iconst(.i32, 0)
            let r = try runtimeCall("swift_isEscapingClosureAtFileLocation", [x, f.symaddr(try m.string([])), none, none, none, none], returns: [.i8])
            try count(.destroy, .strong, x)
            try define(i, f.conv(.trunc, r, to: .i1))
        case .thinToThickFunctionInst: try define(i, value([try scalar(i, 0), f.iconst(.i64, 0)]))
        case .keyPathInst:
            guard let k = i as? KeyPathInst else { throw SlwError("no pattern") }
            try keyPath(k)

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
                let p = try layout(e.type.objectType)
                if i.nsilKind == .uncheckedInPlaceEnumDataAddrInst {
                    // The enum stays as it is: the payload is read from a copy of its bits.
                    guard isOnlyRead(e) else { throw SlwError("changing a payload in place that shares its bits with the tag") }
                    let s = try storage(p)
                    try copy(p, from: a, to: s)
                    try clearTag(k, p, s)
                    try define(i, s)
                    break
                }
                try clearTag(k, p, a)
            }
            try define(i, a)

        // Memory.
        case .deallocStackInst: _ = try endDynamicStorage(i)
        case .allocStackInst:
            guard let v = i as? AllocStackInst else { throw SlwError("no type") }
            if v.type.bridged.ast.node.kind == .archetype, try layouts.layout(v.type.objectType.bridged).isDynamic { try dynamicStorage(i, v.type.bridged.ast) } else if let at = stackOffsets[SwiftObject(i)] { try define(i, f.slotaddr(stackSlot, Int64(at))) } else { try define(i, try storage(try layout(v.type.objectType), kept: true)) }
        case .loadInst:
            guard let v = i as? LoadInst else { throw SlwError("no type") }
            let l = try layout(v.type)
            let x = try load(l, try address(i, 0))
            if v.loadOwnership == .copy { try count(.copy, l, x) }
            try define(i, x)
        case .storeInst:
            guard let s = i as? StoreInst else { throw SlwError("no type") }
            let v = try operand(i, 0), l = try layout(v.type)
            let to = try address(i, 1)
            if s.storeOwnership == .assign && !l.isTrivial {
                let old = try load(l, to)
                try store(try value(of: v), l, to)
                try count(.destroy, l, old)
            } else { try store(try value(of: v), l, to) }
        case .copyAddrInst:
            guard let c = i as? CopyAddrInst else { throw SlwError("no type") }
            if try layouts.layout(c.source.type.objectType.bridged).isDynamic {
                try copyDynamic(c.source.type.bridged.ast, from: try address(i, 0), to: try address(i, 1), take: c.isTakeOfSource, initialize: c.isInitializationOfDestination)
                break
            }
            try copyAddress(try layout(c.source.type.objectType), from: try address(i, 0), to: try address(i, 1),
                            take: c.isTakeOfSource, initialize: c.isInitializationOfDestination)
        case .destroyAddrInst:
            let t = try operand(i, 0).type.objectType
            if try layouts.layout(t.bridged).isDynamic { try destroyDynamic(t.bridged.ast, try address(i, 0)); break }
            try count(.destroy, try layout(t), at: try address(i, 0), onlyFields: try operand(i, 0) is DropDeinitInst)
        case .indexAddrInst:
            let l = try layout(try operand(i, 0).type.objectType)
            try define(i, f.ptradd(try address(i, 0), try scalar(i, 1), scale: Int64(l.stride)))
        case .baseAddrForOffsetInst: try define(i, f.iconst(.i64, 0))
        case .indexRawPointerInst: try define(i, f.ptradd(try scalar(i, 0), try scalar(i, 1)))

        case .condFailInst: f.trapif(try scalar(i, 0))
        case .applyInst:
            guard let a = i as? ApplyInst else { throw SlwError("no callee") }
            let c = try call(a)
            // `apply [nothrow]` of a function that could throw.
            try define(i, try result(c))
        case .builtinInst:
            guard let b = i as? BuiltinInst else { throw SlwError("no name") }
            let name = b.name.string
            do throws(SlwError) { try define(i, try builtin(b, name)) } catch { throw SlwError(name + ": " + error.message) }
        case .unconditionalCheckedCastAddrInst:
            guard let c = i as? UnconditionalCheckedCastAddrInst else { throw SlwError("no types") }
            // It doesn't come back without a value.
            _ = try castAddress(i, c.isCopy ? 1 : 3)
        case .unconditionalCheckedCastInst: try castOrTrap(i)
        case .storeWeakInst:
            let isInit = i.flags[NsilBit.initialize], v = try value(i, 0)
            guard let x = scalars(v).first else { throw SlwError("not a reference") }
            _ = try runtimeCall(isInit ? "swift_weakInit" : "swift_weakAssign", [try address(i, 1), x], returns: [.i64])
        case .loadWeakInst:
            let take = i.flags[NsilBit.take]
            try define(i, try runtimeCall(take ? "swift_weakTakeStrong" : "swift_weakLoadStrong", [try address(i, 0)], returns: [.i64]))
        case .loadUnownedInst:
            let l = try layout(try operand(i, 0).type.objectType), v = try load(l, try address(i, 0))
            guard let x = scalars(v).first else { throw SlwError("not a reference") }
            _ = try runtimeCall("swift_unownedRetainStrong", [x], returns: [.i64])
            if i.flags[NsilBit.take] { try count(.destroy, .unowned, x) }
            try define(i, v)
        case .storeUnownedInst:
            let l = try layout(try operand(i, 1).type.objectType), v = try value(i, 0), to = try address(i, 1)
            guard let x = scalars(v).first else { throw SlwError("not a reference") }
            try count(.copy, .unowned, x)
            let old: SlwValue? = i.flags[NsilBit.initialize] ? nil : try load(l, to)
            try store(v, l, to)
            if let old { try count(.destroy, l, old) }
        case .strongCopyUnownedValueInst:
            let v = try value(i, 0)
            guard let x = scalars(v).first else { throw SlwError("not a reference") }
            _ = try runtimeCall("swift_unownedRetainStrong", [x], returns: [.i64])
            try define(i, v)
        case .unownedRetainInst, .unownedReleaseInst:
            guard let x = scalars(try value(i, 0)).first else { throw SlwError("not a reference") }
            try count(i.nsilKind == .unownedRetainInst ? .copy : .destroy, .unowned, x)
        case .strongRetainUnownedInst:
            guard let x = scalars(try value(i, 0)).first else { throw SlwError("not a reference") }
            _ = try runtimeCall("swift_unownedRetainStrong", [x], returns: [.i64])
        default: if !(try existential(i)) { throw SlwError("not supported") }
        }
    }

    private func globalAddress(_ g: GlobalVariable, isObject: Bool) throws(SlwError) -> Int32 {
        let s = try m.symbol(g)
        // The objects that empty arrays and boxes share are plain globals.
        if m.dataAlias != 0 && (isObject || slwIsSharedObject(g)) { return f.symabs(s, m.dataAlias) }
        return f.symaddr(s)
    }

    /// The value of a type; only told apart from others, never looked into, unless it is
    /// a class.
    func metatype(_ t: BridgedASTType) throws(SlwError) -> Int32 {
        if t.node.kind == .dynamicSelf {
            // What `self` is, not what the class around the method is.
            guard let me = function?.entryBlock.arguments.last, try layout(me.type).size > 0 else { return try metatype(t.node.children[0]) }
            return me.type.isMetatype ? try scalar(try value(of: me)) : f.load(.i64, try scalar(try value(of: me)))
        }
        if t.node.kind == .archetype { return try fullMetadata(t) }
        if t.node.decl.decl is ClassDecl {
            if m.walksKeyPaths { try m.wantReferenceWitnesses() }
            return try metadataAddress(t)
        }
        return f.symaddr(try m.typeSymbol(t), 8)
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
        try define(i, .memory(try build(v, l)))
    }

    private func extract(_ i: Instruction, _ k: Int) throws(SlwError) {
        let l = try layout(try operand(i, 0).type), list = try fields(l, k), v = try value(i, 0)
        if v.isMemory {
            guard let x = i as? SingleValueInstruction else { throw SlwError("no type") }
            let from = place(of: try operand(i, 0)) ?? SlwPlace(base: v.at, offset: 0)
            try bindField(x, list[k].layout, SlwPlace(base: from.base, offset: from.offset + list[k].offset))
            return
        }
        var first = 0
        for x in list[..<k] { first += try leaves(x.layout).count }
        try define(i, SlwValue(at: v.at + Int32(first), count: Int32(try leaves(list[k].layout).count)))
        // A part of something small that was taken out of something large.
        if let x = i as? SingleValueInstruction, let p = place(of: try operand(i, 0)) { places[SwiftObject(x)] = SlwPlace(base: p.base, offset: p.offset + list[k].offset) }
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
        if n > 4 {
            // Many cases that are constants (a raw value): a switch, which codegen makes
            // arithmetic or a table.
            var all: [[Int32]] = [], isConstant = out.count == list.count && !out.isEmpty
            for x in out where f.constant(x) == nil { isConstant = false }
            for k in 0 ..< n - 1 where isConstant {
                let x = scalars(try value(i, k + 1))
                if x.count != list.count { throw SlwError("a value of another type") }
                for v in x where f.constant(v) == nil { isConstant = false }
                all.append(x)
            }
            if isConstant {
                let end = f.block(), params = list.map { f.param(end, $0.type) }, other = f.block()
                var targets: [(Int, CgBlockID)] = []
                for k in 0 ..< n - 1 { targets.append((cases[k], f.block())) }
                try dispatch(l, &s, targets, other: other)
                for (k, t) in targets.enumerated() { f.start(t.1); f.jump(end, all[k]) }
                f.start(other); f.jump(end, out)
                f.start(end)
                try define(i, value(params))
                return
            }
        }
        for (k, c) in cases.enumerated() where k + 1 < n {
            let test = try isCase(l, c, &s), x = scalars(try value(i, k + 1))
            guard x.count == list.count, out.count == list.count else { throw SlwError("a value of another type") }
            for j in list.indices { out[j] = f.select(test, x[j], out[j]) }
        }
        try define(i, value(out))
    }

    /// Nobody writes to the address or takes the value away.
    private func isOnlyRead(_ v: Value) -> Bool {
        var all: [Value] = [v], n = 0
        while let a = all.popLast() {
            for u in a.uses {
                n += 1
                if n > 1000 { return false }
                // Says which type was opened, and does nothing with the memory.
                if u.isTypeDependent { continue }
                let i = u.instruction
                switch i.nsilKind {
                case .structElementAddrInst, .tupleElementAddrInst, .uncheckedInPlaceEnumDataAddrInst, .openExistentialAddrInst:
                    if i.nsilKind == .openExistentialAddrInst && !i.bridged.OpenExistentialAddr_isImmutable() { return false }
                    guard let x = i as? SingleValueInstruction else { return false }
                    all.append(x)
                case .debugValueInst, .fixLifetimeInst, .loadBorrowInst, .retainValueAddrInst, .switchEnumAddrInst, .selectEnumAddrInst, .existentialMetatypeInst, .valueMetatypeInst: break
                case .loadInst: if (i as? LoadInst)?.loadOwnership == .take { return false }
                case .copyAddrInst: if u.index != 0 || (i as? CopyAddrInst)?.isTakeOfSource != false { return false }
                case .applyInst, .tryApplyInst, .beginApplyInst:
                    let f = i.operands[0].value.type.bridged.ast.node.function
                    guard let f, u.index > 0 else { return false }
                    let before = i.bridged.ApplySite_getNumArguments() - f.parameters.count
                    guard u.index - 1 >= before, u.index - 1 - before < f.parameters.count, f.parameters[u.index - 1 - before].convention == .Indirect_In_Guaranteed else { return false }
                default: return false
                }
            }
        }
        return true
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
        if m.dataAlias != 0, name == "ptrtoint_Word", let s = i.operands[0].value as? StringLiteralInst {
            // Only as part of a String does its address have to leave room for tags.
            return value([f.symabs(try m.string(try slwStringBytes(s)), m.dataAlias)])
        }
        if let b = m.scalarBuiltin(name) {
            try m.check(b, x.map { f.type($0) })
            let args = x
            return value(try cg { () throws(CgError) in try f.builtin(b, args) })
        }
        switch name {
        case "prepareInitialization": return value([])
        case "COWBufferForReading":
            // The buffer itself: only the optimizer knows what else it says.
            try need(1)
            return value(x)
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
        case "injectEnumTag":
            try need(2)
            let l = try type()
            guard try operand(i, 0).type.isAddress else { throw SlwError("an operand is not an address") }
            // KeyPath.swift has it for every type, where only an Optional can come.
            guard case .enumeration(let e) = l.shape else { f.trapif(f.iconst(.i1, 1)); return value([]) }
            guard e.payloads.count <= 1024 else { throw SlwError("an enum with so many cases") }
            let end = f.block()
            for k in e.payloads.indices {
                let yes = f.block(), no = f.block()
                f.br(f.icmp(.eq, x[1], f.iconst(f.type(x[1]), Int64(e.index(k)))), yes, [], no)
                f.start(yes)
                try writeCase(l, k, x[0])
                f.jump(end)
                f.start(no)
            }
            f.trap()
            f.start(end)
            return value([])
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
        case "allocRaw": return value([try runtimeCall("swift_slowAlloc", [try word(x, 0), try alignMask(x, 1)], returns: [.i64])])
        case "allocRawTyped": return value([try runtimeCall("swift_slowAlloc", [try word(x, 0), try alignMask(x, 1)], returns: [.i64])])
        case "deallocRaw", "deallocRawTyped":
            _ = try runtimeCall("swift_slowDealloc", [try word(x, 0), try word(x, 1), try alignMask(x, 2)])
            return value([])
        case "allocErrorBoxTyped":
            try need(3)
            return value([try runtimeCall("swift_allocObject", x, returns: [.i64])])
        case "stackAlloc", "unprotectedStackAlloc":
            // (size, stride, alignment)
            // The standard library asks for more than 16 only with a constant.
            try need(3)
            let a = f.constant(x[2]) ?? 16
            guard a > 0, a <= 4096, a & (a - 1) == 0 else { throw SlwError("no alignment") }
            let old = f.stacksave(), align = max(Int(a), 16)
            let size = f.bin(.and, f.ptradd(f.bin(.mul, x[0], x[1]), 15), f.iconst(.i64, -16)), p = f.alloca(size, align: align)
            stackAllocs.append((p, old))
            open.append(SwiftObject(i))
            return value([p])
        case "addressOfRawLayout":
            try need(1)
            return value([x[0]])
        case "stackDealloc":
            try need(1)
            guard let k = stackAllocs.lastIndex(where: { $0.address == x[0] }), let last = open.last,
                  (last.getAs(NsilInstNode.self) as? BuiltinInst)?.name.string.hasSuffix("tackAlloc") == true else { throw SlwError("not the last memory from stackAlloc") }
            f.stackrestore(stackAllocs[k].old)
            open.removeLast()
            return value([])
        case "copyArray", "takeArrayNoAlias", "takeArrayFrontToBack", "takeArrayBackToFront",
             "assignCopyArrayNoAlias", "assignCopyArrayFrontToBack", "assignCopyArrayBackToFront", "assignTakeArray":
            // (metatype,) to, from, count
            if x.count == 4 { x.removeFirst() }
            try need(3)
            try copyArray(name, try type(), to: x[0], from: x[1], count: x[2])
            return value([])
        case "destroyArray":
            if x.count == 3 { x.removeFirst() }
            try need(2)
            let l = try type(), p = x[0]
            if l.isTrivial { return value([]) }
            try loop(x[1]) { (k) throws(SlwError) in try count(.destroy, l, at: f.ptradd(p, k, scale: Int64(l.stride))) }
            return value([])
        case "willThrow": return value([])       // for debuggers
        case "errorInMain":
            try need(1)
            f.call(try m.runtime("swift_errorInMain"), try m.swallow(1, []), x)
            return value([])
        case "unexpectedError":
            // (error, file, its length, whether it is ASCII, line)
            guard x.count == 5, f.type(x[3]) == .i1 else { throw SlwError("other operands") }
            f.call(try m.runtime("swift_unexpectedError"), try cg { () throws(CgError) in
                try m.module.signature(CgSignature(.swallow, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.i1), CgParam(.i64)], []))
            }, x)
            return value([])
        case "is_same_metatype":
            try need(2)
            return value([f.icmp(.eq, x[0], x[1])])
        case "deallocErrorBoxTyped":
            try need(3)
            f.call(try m.runtime("swift_deallocObject"), try cg { () throws(CgError) in try m.module.libcallSignature([.i64, .i64, .i64], []) }, x)
            return value([])
        default: throw SlwError("not supported")
        }
    }
}

extension SlwFunctionLowering {
    private func word(_ x: [Int32], _ k: Int) throws(SlwError) -> Int32 {
        guard k < x.count, f.type(x[k]) == .i64 else { throw SlwError("too few operands") }
        return x[k]
    }
    /// The runtime takes a mask; no alignment is all ones, "whatever malloc gives".
    private func alignMask(_ x: [Int32], _ k: Int) throws(SlwError) -> Int32 {
        let a = try word(x, k)
        if let c = f.constant(a) { return f.iconst(.i64, c - 1) }
        return f.bin(.sub, a, f.iconst(.i64, 1))
    }

    /// The builtins that copy or move `n` elements.
    private func copyArray(_ name: String, _ l: SlwLayout, to: Int32, from: Int32, count n: Int32) throws(SlwError) {
        if l.size == 0 { return }
        let isAssign = name.hasPrefix("assign"), isTake = name == "assignTakeArray" || name.hasPrefix("take")
        if !l.isTrivial && isAssign {
            let backwards = name == "assignCopyArrayBackToFront"
            try loop(n, backwards: backwards) { (k) throws(SlwError) in
                try copyAddress(l, from: f.ptradd(from, k, scale: Int64(l.stride)), to: f.ptradd(to, k, scale: Int64(l.stride)), take: isTake, initialize: false)
            }
            return
        }
        if l.isCopiedInPlace && !isTake {
            try loop(n) { (k) throws(SlwError) in try copyInPlace(l, from: f.ptradd(from, k, scale: Int64(l.stride)), to: f.ptradd(to, k, scale: Int64(l.stride))) }
            return
        }
        if !l.isTrivial && !isTake {
            try loop(n) { (k) throws(SlwError) in try count(.copy, l, at: f.ptradd(from, k, scale: Int64(l.stride))) }
        }
        if m.copiesWords && l.align >= 4 {
            let word = l.align >= 8 ? CgType.i64 : .i32, bytes = l.align >= 8 ? 8 : 4
            let words = l.stride == bytes ? n : f.bin(.mul, n, f.iconst(.i64, Int64(l.stride / bytes)))
            try loop(words, backwards: name.hasSuffix("BackToFront")) { (k) throws(SlwError) in
                f.store(f.load(word, f.ptradd(from, k, scale: Int64(bytes))), f.ptradd(to, k, scale: Int64(bytes)))
            }
            return
        }
        let overlaps = name.hasSuffix("BackToFront") || name.hasSuffix("FrontToBack")
        if let c = f.constant(n), c >= 0, c <= 128 {
            try cg { () throws(CgError) in try f.copyMemory(to, from, size: Int(c) * l.stride, overlapping: overlaps) }
            return
        }
        let size = f.bin(.mul, n, f.iconst(.i64, Int64(l.stride)))
        try cg { () throws(CgError) in try f.libcall(overlaps ? "memmove" : "memcpy", [to, from, size]) }
    }
}

/// `_swiftEmptyArrayStorage` and its like: objects that are declared as plain globals.
func slwIsSharedObject(_ g: GlobalVariable) -> Bool {
    let n = Array(g.name.string.utf8)
    func has(_ s: StaticString) -> Bool {
        let c = s.utf8CodeUnitCount
        if n.count < c { return false }
        for i in 0 ... n.count - c where (0 ..< c).allSatisfy({ n[i + $0] == s.utf8Start[$0] }) { return true }
        return false
    }
    return has("_swiftEmpty") || (has("_empty") && has("Storage"))
}

extension Instruction {
    var nsilExact: Bool { extra?.attributes.contains { let s = $0; return s.count >= 5 && (0 ... s.count - 5).contains { k in (0 ..< 5).allSatisfy { s.data![k + $0] == ("exact" as StaticString).utf8Start[$0] } } } ?? false }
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
