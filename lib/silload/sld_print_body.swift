// A function's body, or a global's initial value, as siltext's StxBody. An instruction's
// arguments go by StxGrammar.rows: each opcode's values, types, words and so on are put in
// queues, and its format says in which order they come.

/// What an instruction's format takes its arguments from.
private struct SldQueues {
    var values: ArraySlice<SwiftObject> = []
    var types: ArraySlice<StxSILType> = []
    var formal: ArraySlice<StxType> = []
    var decls: ArraySlice<StxDeclRef> = []
    var ints: ArraySlice<Int> = []
    var words: ArraySlice<StxName> = []
    var blocks: ArraySlice<UInt32> = []
    /// Of case labels.
    var cases: ArraySlice<StxDeclRef> = []
    var substitutions: [StxType] = []
    /// ` !true_count(5)`, one per counter.
    var counts: ArraySlice<StxArg> = []
    var text: StxName? = nil
    var symbol = StxName.none
    var number: StxArg? = nil
    var signature = StxType.none
    /// Texts of attributes: `callee_isolation=nonisolated`.
    var other: [BridgedStringRef] = []
    /// br, cond_br: how many values go to the first block.
    var firstCount = 0
    var hasDefault = false
}

struct SldBodyPrinter {
    let p: SldPrinter
    let debugInfo: Bool
    var body = StxBody()
    private var ctx: StxContext { p.ctx }
    private var numbers: [SwiftObject: UInt32] = [:]
    private var blocks: [SwiftObject: UInt32] = [:]
    private var next: UInt32 = 0
    private var hasOwnership = false
    /// Values with a lower number are in this block or one that is printed already: what
    /// uses them doesn't repeat their type.
    private var known: UInt32 = 0

    init(_ p: SldPrinter, debugInfo: Bool) { self.p = p; self.debugInfo = debugInfo }

    // MARK: blocks

    mutating func function(_ f: Function) {
        hasOwnership = f.hasOwnership
        var list: [SwiftObject] = []
        for b in f.blocks { blocks[b.bridged.obj] = UInt32(list.count); list.append(b.bridged.obj) }
        for b in list { number(nsilBlock(b)) }
        body.numberCount = next
        for (i, b) in list.enumerated() { block(nsilBlock(b), isEntry: i == 0) }
        orders(list)
    }

    mutating func initializer(_ b: SwiftObject) {
        number(nsilBlock(b))
        body.numberCount = next
        block(nsilBlock(b), isEntry: false)
    }

    private func each(_ b: NsilBlockNode, _ f: (NsilInstNode, SwiftObject) -> Void) {
        var i = b.first
        while let q = i { let n = nsilInst(q); f(n, q); i = n.nsilNext }
    }

    /// Arguments, then results; an instruction without results takes a number too.
    private mutating func number(_ b: NsilBlockNode) {
        for a in b.nsilArguments { numbers[a] = next; next += 1 }
        var i = b.first
        while let q = i {
            let n = nsilInst(q)
            numbers[q] = next
            if n.nsilKind.category == .multiple, let r = n.extra?.results, !r.isEmpty { for v in r { numbers[v] = next; next += 1 } } else { next += 1 }
            i = n.nsilNext
        }
    }

    private mutating func block(_ b: NsilBlockNode, isEntry: Bool) {
        var out = StxBlock()
        out.firstArg = body.blockArgs.count
        out.argCount = b.nsilArguments.count
        out.firstNumber = b.nsilArguments.first.map { numbers[$0]! } ?? 0
        for a in b.nsilArguments { body.blockArgs.append(argument(BridgedArgument(obj: a))) }
        if let l = b.last { known = numbers[l]! + 1 }
        out.firstInst = body.insts.count
        var i = b.first
        while let q = i {
            var made: [StxArg] = []
            let n = nsilInst(q)
            let inst = instruction(n, q, &made)
            body.insts.append(place(inst, made))
            if debugInfo { body.locations.append(p.location(n.nsilLocation)) }
            i = n.nsilNext
        }
        out.instCount = body.insts.count - out.firstInst
        body.blocks.append(out)
    }

    private mutating func place(_ inst: StxInst, _ made: [StxArg]) -> StxInst {
        var inst = inst
        inst.firstArg = UInt32(body.args.count)
        inst.argCount = UInt32(made.count)
        body.args += made
        // The operators of a debug expression follow the variable.
        for (k, a) in made.enumerated() where a.kind == .debugVariable {
            let n = body.debugVariables[Int(a.a)].expr.count, from = Int(inst.firstArg) + k + 1
            body.debugVariables[Int(a.a)].expr = from ..< from + n
        }
        return inst
    }

    private func ownership(_ o: BridgedValue.Ownership) -> StxName {
        switch o {
        case .Owned: return ctx.words.owned
        case .Guaranteed: return ctx.words.guaranteed
        case .Unowned: return ctx.words.unowned
        default: return .none
        }
    }

    private func argument(_ a: BridgedArgument) -> StxBlockArgument {
        let n = a.obj.getAs(NsilValueNode.self), flags = n.flags, f = StxBlockArgument.Flags.self
        var out = StxBlockArgument(type: p.type(n.nsilValueType))
        // Upstream leaves out what `@reborrow` implies.
        if !a.isReborrow() { out.ownership = ownership(BridgedValue(obj: a.obj).getOwnership()) }
        if a.nsilNoImplicitCopy { out.flags |= f.noImplicitCopy }
        if flags[BridgedArgument.lexicalKnownBit] { out.flags |= flags[BridgedArgument.lexicalBit] ? f.lexical : f.eagerMove }
        if a.FunctionArgument_isClosureCapture() { out.flags |= f.closureCapture }
        if a.isReborrow() { out.flags |= f.reborrow }
        if a.nsilHasPointerEscape { out.flags |= f.pointerEscape }
        if a.nsilInferredImmutable { out.flags |= f.inferredImmutable }
        if let d = a.getDecl().obj { out.name = p.name(d.getAs(Decl.self).nsilName) }
        return out
    }

    // MARK: orders

    /// The order of uses and predecessors, where it is not the usual one.
    private mutating func orders(_ list: [SwiftObject]) {
        var uses = StxUses()
        uses.compute(body.insts[...], body, ctx, numbers: Int(body.numberCount))
        var found: [(key: UInt32, users: [UInt32])] = []
        func check(_ v: SwiftObject) {
            let key = numbers[v]!, usual = uses.users(of: Int(key))
            var u = v.getAs(NsilValueNode.self).firstUse, users: [UInt32] = []
            if usual.count < 2 { return }
            while let q = u { users.append(numbers[q.pointee.user] ?? UInt32.max); u = q.pointee.nextUse }
            if !usual.elementsEqual(users) && usual.sorted() == users.sorted() { found.append((key, users)) }
        }
        for b in list {
            for a in nsilBlock(b).nsilArguments { check(a) }
            each(nsilBlock(b)) { n, q in
                switch n.nsilKind.category {
                case .single: check(q)
                case .multiple: for r in n.extra?.results ?? [] { check(r) }
                default: break
                }
            }
        }
        func keep(_ key: UInt32, _ list: [UInt32]) -> StxOrder {
            let from = body.words.count
            body.words += list
            return StxOrder(transform: 0, key: key, words: from ..< body.words.count)
        }
        found.sort { $0.key < $1.key }
        // Those of transforms are there already, and come after these.
        body.useOrders = found.map { keep($0.key, $0.users) } + body.useOrders

        let usual = body.predecessors()
        for (i, b) in list.enumerated() {
            var s = nsilBlock(b).firstPred, have: [UInt32] = []
            while let e = s { have.append(blocks[nsilInst(e.pointee.terminator).parent!] ?? UInt32.max); s = e.pointee.next }
            if have != usual[i] && have.sorted() == usual[i].sorted() { body.predecessorOrders.append(keep(UInt32(i), have)) }
        }
    }

    // MARK: instructions

    private func value(_ v: SwiftObject, typed: Bool) -> StxArg {
        let n = v.getAs(NsilValueNode.self)
        let number = numbers[v] ?? StxArg.undef
        return StxArg(.value, number, typed && (number >= known || p.printsTypes) ? p.type(n.nsilValueType).bits : 0)
    }

    private mutating func instruction(_ n: NsilInstNode, _ q: SwiftObject, _ out: inout [StxArg]) -> StxInst {
        let results = n.nsilKind.category == .multiple ? n.extra?.results ?? [] : n.nsilKind.category == .single ? [q] : []
        let op = p.opcodes[Int(n.nsilKind.rawValue)] ?? .unreachable
        var inst = StxInst(op: op, resultCount: UInt16(clamping: results.count), number: numbers[q]!, firstArg: 0, argCount: 0, extra: 0)
        var x = queues(n, op)
        let g = ctx.grammar
        format(g.starts[Int(op.rawValue)], g.starts[Int(op.rawValue) + 1], n, op, &x, &out)

        // What upstream says in a comment.
        var extra = StxInstExtra(), hasExtra = false
        if n.numTypeDependent > 0 {
            switch op {
            case .pack_element_get, .tuple_pack_element_addr, .tuple_pack_extract: break
            default:
                let from = body.words.count
                for i in Int(n.numOperands - n.numTypeDependent) ..< Int(n.numOperands) { body.words.append(numbers[(n.nsilOperands! + i).pointee.value!] ?? 0) }
                extra.typeDefs = from ..< body.words.count
                hasExtra = true
            }
        }
        if hasOwnership, results.contains(where: p.printsOwnership ? { !$0.getAs(NsilValueNode.self).nsilValueType.isAddress() } : isUnusual) {
            let from = body.words.count
            for r in results {
                let v = r.getAs(NsilValueNode.self)
                let o = ownership(BridgedValue(obj: r).getOwnership())
                body.words.append(v.nsilValueType.isAddress() ? 0 : o.isEmpty ? ctx.intern("none").id : o.id)
            }
            extra.ownership = from ..< body.words.count
            hasExtra = true
        }
        if op == .switch_enum || op == .switch_enum_addr {
            let i = BridgedInstruction(q).SwitchEnumInst_getUniqueCaseForDefault()
            if i >= 0 { extra.defaultCase = p.enumCase(i, of: operand(n, 0)!.getAs(NsilValueNode.self).nsilValueType); hasExtra = true }
        }
        if hasExtra { body.extras.append(extra); inst.extra = UInt32(body.extras.count) }
        return inst
    }

    /// An object without ownership whose type is not trivial (hasUnusualResultOwnership).
    private func isUnusual(_ r: SwiftObject) -> Bool {
        let t = r.getAs(NsilValueNode.self).nsilValueType, v = BridgedValue(obj: r)
        guard !t.isAddress(), v.getOwnership() == .None, let f = v.function else { return false }
        return !t.isTrivial(BridgedFunction(obj: f))
    }

    private func operand(_ n: NsilInstNode, _ i: Int) -> SwiftObject? {
        i < n.numOperands ? (n.nsilOperands! + i).pointee.value : nil
    }

    private func queues(_ n: NsilInstNode, _ op: StxOpcode) -> SldQueues {
        var x = SldQueues()
        let real = Int(n.numOperands - n.numTypeDependent)
        x.values = (0 ..< real).map { (n.nsilOperands! + $0).pointee.value! }[...]
        let detail = n.detail, type = n.nsilValueType
        func types(_ list: StxSILType...) { x.types = list[...] }
        func object(_ t: BridgedASTType) -> StxSILType { StxSILType(p.type(t), isAddress: false) }
        func detailType(_ i: Int) -> BridgedASTType { detail.map { i < $0.types.count ? $0.types[i] : BridgedASTType(type: nil) } ?? BridgedASTType(type: nil) }
        func result() -> StxSILType { p.type(type) }
        func operandType(_ i: Int) -> BridgedType { operand(n, i)?.getAs(NsilValueNode.self).nsilValueType ?? BridgedType() }
        func word(_ s: StaticString) { x.words.append(ctx.intern(s)) }

        for a in n.extra?.attributes ?? [] {
            if a.data?.pointee == 0x21 { x.counts += count(a) } else { x.other.append(a) }
        }
        if let e = n.extra, e.numSuccessors > 0 { x.blocks = (0 ..< e.numSuccessors).map { blocks[(e.successors! + $0).pointee.target!] ?? 0 }[...] }

        switch op {
        case .alloc_stack, .alloc_pack, .alloc_pack_metadata, .base_addr_for_offset, .ref_tail_addr, .tail_addr, .project_existential_box:
            types(object(type.ast))
        case .alloc_ref, .alloc_ref_dynamic, .alloc_box, .metatype, .value_metatype, .existential_metatype, .upcast, .address_to_pointer,
             .unchecked_ref_cast, .unchecked_addr_cast, .unchecked_trivial_bit_cast, .unchecked_bitwise_cast, .unchecked_value_cast,
             .ref_to_raw_pointer, .raw_pointer_to_ref, .convert_function, .convert_escape_to_noescape, .thin_to_thick_function,
             .thick_to_objc_metatype, .objc_to_thick_metatype, .objc_metatype_to_object, .objc_existential_metatype_to_object,
             .bridge_object_to_ref, .bridge_object_to_word, .ref_to_unowned, .unowned_to_ref, .ref_to_unmanaged, .unmanaged_to_ref, .struct,
             .tuple_pack_element_addr, .tuple_pack_extract, .pack_element_get, .pointer_to_address, .end_apply, .object, .select_enum, .select_enum_addr,
             .init_existential_metatype, .open_existential_addr, .open_existential_ref, .open_com_existential, .open_existential_metatype,
             .open_existential_box, .open_existential_box_value, .open_existential_value:
            types(result())
            if op == .open_existential_addr { word(n.flags[NsilBit.immutable] ? "immutable_access" : "mutable_access") }
        case .integer_literal:
            types(result())
            x.number = detail.map { $0.words.isEmpty ? StxArg(int: Int64(n.nsilPayload)) : StxArg(.bigInt, ctx.intern(decimal($0.words)).id) } ?? StxArg(int: Int64(n.nsilPayload))
        case .float_literal:
            types(result())
            let w = detail?.words ?? [], lo = w.first ?? UInt(bitPattern: n.nsilPayload)
            x.number = StxArg(.hex, UInt32(truncatingIfNeeded: lo), UInt32(truncatingIfNeeded: lo >> 32), flags: w.count > 1 ? UInt16(truncatingIfNeeded: w[1]) : 0)
        case .string_literal:
            switch n.flags[NsilBit.encoding] {
            case 0:
                word("bytes")
                var hex: [UInt8] = []
                let t = n.payloadText
                for i in 0 ..< t.count { let c = t.data![i]; hex.append(stxHexDigit(c >> 4)); hex.append(stxHexDigit(c & 15)) }
                x.text = ctx.intern(hex)
            case 1: word("utf8"); x.text = p.name(n.payloadText)
            case 2: word("objc_selector"); x.text = p.name(n.payloadText)
            default: word("oslog"); x.text = p.name(n.payloadText)
            }
        case .function_ref, .dynamic_function_ref, .prev_dynamic_function_ref:
            types(result())
            x.symbol = p.name(BridgedFunction(obj: n.payloadObject!).getName())
        case .global_addr, .global_value, .alloc_global:
            if op != .alloc_global { types(result()) }
            x.symbol = p.name(n.payloadObject!.getAs(NsilGlobalNode.self).nameIdentifier.str())
        case .objc_protocol:
            types(result())
            if let d = n.payloadObject { x.decls = [p.reference(d.getAs(Decl.self))] }
        case .type_value: types(result()); x.formal = [p.type(detailType(0))]
        case .has_symbol: if let t = x.other.first, let d = declRef(t) { x.decls = [d]; x.other = [] }
        case .get_async_continuation, .get_async_continuation_addr: x.formal = [p.type(detailType(0))]
        case .unchecked_ownership_conversion:
            for o in [operand(n, 0).map { BridgedValue(obj: $0).getOwnership() } ?? .None, n.storedOwnership] {
                let w = ownership(o)
                x.words.append(w.isEmpty ? ctx.intern("none") : w)
            }
        case .bind_memory: x.types = (detail?.loweredTypes ?? []).map { p.type($0) }[...]

        case .struct_extract, .struct_element_addr, .ref_element_addr: x.decls = [p.field(Int(n.small), of: operandType(0))]
        case .tuple:
            // Upstream leaves out what the elements say.
            if type.ast.node.labels.contains(where: { !$0.isEmpty }) { types(result()) }
        case .tuple_extract, .tuple_element_addr, .project_box: x.ints = [Int(n.small)]
        case .enum: types(result()); x.decls = [p.enumCase(Int(n.small), of: type)]
        case .unchecked_enum_data, .init_enum_data_addr, .inject_enum_addr, .unchecked_take_enum_data_addr, .unchecked_inplace_enum_data_addr,
             .unchecked_borrow_enum_data_addr: x.decls = [p.enumCase(Int(n.small), of: operandType(0))]

        case .alloc_existential_box: types(result(), object(detailType(0)))
        case .init_existential_value, .init_existential_ref: types(object(detailType(0)), result())
        case .init_existential_addr, .dealloc_existential_box, .pack_length, .dynamic_pack_index: types(object(detailType(0)))
        case .scalar_pack_index, .pack_pack_index: types(object(detailType(0))); x.ints = [Int(n.small)]
        case .open_pack_element:
            if let e = detail?.environment {
                p.enterPack(e.id, e.signature)
                x.signature = p.signature(e.signature, .declaration)
                types(StxSILType(p.type(detailType(0), .declaration), isAddress: false))
                if let v = Int(ctx.string(p.environmentName(e.id))) { x.ints = [Int(v)] }
            }
            x.substitutions = (detail?.substitutions.replacements ?? []).map { p.type($0) }

        case .unconditional_checked_cast: x.formal = [p.type(detailType(1))]
        case .unconditional_checked_cast_addr, .unchecked_ref_cast_addr, .checked_cast_br, .checked_cast_addr_br:
            x.formal = [p.type(detailType(0)), p.type(detailType(1))]
            if op == .checked_cast_addr_br {
                switch n.flags[NsilBit.consumption] {
                case 0: word("take_always")
                case 1: word("take_on_success")
                case 2: word("copy_on_success")
                default: word("test_only")
                }
            }

        case .class_method, .super_method, .objc_method, .objc_super_method, .com_method, .dynamic_method_br, .witness_method:
            if let m = detail?.member {
                x.decls = [p.reference(m)]
                let t = p.interfaceType(m)
                if !t.isNone && op != .dynamic_method_br { x.formal = [t] }
            }
            if op == .witness_method {
                types(object(detailType(0)), result())
                if n.numTypeDependent > 0 { x.values = [operand(n, real)!] }
            } else if op != .dynamic_method_br { types(result()) }
        case .assign_or_init:
            if let m = detail?.member { x.decls = [p.reference(m)] }
            if let w = x.other.popLast() { x.words = [p.name(w)] }
        case .apply, .begin_apply, .try_apply, .partial_apply:
            types(p.type(operandType(0)))
            x.substitutions = n.payloadSubstitutions.replacements.map { p.type($0) }
        case .builtin:
            types(result())
            x.text = p.name(n.payloadText)
            x.substitutions = (detail?.substitutions.replacements ?? []).map { p.type($0) }
        case .thunk: types(p.type(operandType(0))); x.substitutions = (detail?.substitutions.replacements ?? []).map { p.type($0) }
        case .keypath: types(result()); x.substitutions = (detail?.substitutions.replacements ?? []).map { p.type($0) }
        case .cond_fail: x.text = p.name(n.payloadText)
        case .specify_test: x.text = p.name(n.payloadText)
        case .increment_profiler_counter: x.text = p.name(n.payloadText); x.ints = (detail?.indices ?? [])[...]
        case .cond_br: x.firstCount = Int(n.small)
        case .br: x.firstCount = real
        case .switch_enum, .switch_enum_addr, .switch_value: break
        default: break
        }
        switch op {
        case .switch_enum, .switch_enum_addr, .select_enum, .select_enum_addr:
            x.cases = (detail?.indices ?? []).map { p.enumCase($0, of: operandType(0)) }[...]
            x.hasDefault = n.flags[NsilBit.hasDefault]
        case .switch_value: x.hasDefault = n.flags[NsilBit.hasDefault]
        default: break
        }
        return x
    }

    /// Two's complement, least significant word first, in decimal digits.
    private func decimal(_ words: [UInt]) -> [UInt8] {
        var w = words
        let isNegative = w[w.count - 1] >> 63 != 0
        if isNegative {
            var carry = true
            for k in w.indices { w[k] = ~w[k]; if carry { let (v, o) = w[k].addingReportingOverflow(1); w[k] = v; carry = o } }
        }
        var out: [UInt8] = []
        while let l = w.last {
            if l == 0 { w.removeLast(); continue }
            var r: UInt = 0
            for k in w.indices.reversed() { let (q, m) = (10 as UInt).dividingFullWidth((r, w[k])); w[k] = q; r = m }
            out.append(0x30 + UInt8(r))
        }
        if out.isEmpty { out = [0x30] }
        if isNegative { out.append(0x2d) }
        return out.reversed()
    }

    /// `!true_count(5)`
    private func count(_ s: BridgedStringRef) -> [StxArg] {
        let b = Array(ctx.bytes(p.name(s)))
        guard let open = b.firstIndex(of: 0x28), let v = Int64(String(decoding: b[(open + 1)...].dropLast(), as: UTF8.self)) else { return [] }
        return [StxArg(.word, ctx.intern(Array(b[1 ..< open])).id), StxArg(int: v)]
    }

    private func declRef(_ s: BridgedStringRef) -> StxDeclRef? {
        let r = StxParser(ctx, UnsafeBufferPointer(start: s.data, count: s.count), mode: .printed)
        return try? r.declRef()
    }

    // MARK: formats

    /// `name=word`, `name 1 2`
    private func attribute(_ s: BridgedStringRef, _ out: inout [StxArg]) {
        let b = Array(ctx.bytes(p.name(s))), end = b.firstIndex { !StxParser.isIdent($0) } ?? b.count
        var payload: [StxArg] = []
        if end < b.count {
            let rest = b[(end + 1)...]
            if b[end] == 0x3d { payload = [StxArg(.word, ctx.intern(Array(rest)).id)] } else {
                for w in rest.split(separator: 0x20) { payload.append(StxArg(int: Int64(String(decoding: w, as: UTF8.self)) ?? 0)) }
            }
        }
        out.append(StxArg(.attribute, ctx.intern(Array(b[..<end])).id, flags: UInt16(payload.count)))
        out += payload
    }

    private func attributes(_ set: [StxName], _ n: NsilInstNode, _ op: StxOpcode, _ x: inout SldQueues, _ out: inout [StxArg]) {
        for name in set {
            var isSet = false
            if let a = p.attributes[name] {
                switch (op, a) {
                case (.partial_apply, .calleeGuaranteed): isSet = n.nsilValueType.ast.node.function?.calleeConvention == .Direct_Guaranteed
                case (.partial_apply, .isolatedAny): isSet = n.nsilValueType.ast.node.function?.hasErasedIsolation ?? false
                case (.partial_apply, .atMostOnce): isSet = n.nsilValueType.ast.node.function?.executionSemantics == .atMostOnce
                case (.partial_apply, .once): isSet = n.nsilValueType.ast.node.function?.executionSemantics == .once
                case (.copyable_to_moveonlywrapper, _), (.moveonlywrapper_to_copyable, _): isSet = n.storedOwnership == (a == .owned ? .Owned : .Guaranteed)
                case (_, .align):
                    if n.nsilPayload != 0 { out.append(StxArg(.attribute, name.id, flags: 1)); out.append(StxArg(int: Int64(n.nsilPayload))) }
                case (.alloc_stack, .moveable): isSet = n.flags[NsilBit.moveable] && !n.nsilValueType.isMoveOnly()
                case (.alloc_box, .moveable):
                    let box = n.nsilValueType.ast.node
                    isSet = n.flags[NsilBit.moveable]
                    if isSet, box.kind == .box, box.b > 0, let f = BridgedValue(obj: n).function { isSet = !BridgedType.getBoxFieldType(n.nsilValueType.getCanType(), 0, BridgedFunction(obj: f)).isMoveOnly() }
                case (.debug_value, .moveable):
                    isSet = n.flags[NsilBit.moveable] && n.numOperands == 1 && !operand(n, 0)!.getAs(NsilValueNode.self).nsilValueType.isMoveOnly()
                case (_, .tailElems):
                    for t in n.detail?.loweredTypes ?? [] {
                        guard let v = x.values.popFirst() else { break }
                        out.append(StxArg(.attribute, name.id, flags: 2))
                        out.append(StxArg(.type, p.type(t).bits))
                        out.append(value(v, typed: true))
                    }
                default: if let e = a.encoding(op) { isSet = n.flags.bits & e.mask == e.value }
                }
            }
            if isSet { out.append(StxArg(.attribute, name.id)); continue }
            for t in x.other where starts(t, with: name) { attribute(t, &out) }
        }
    }

    private func starts(_ t: BridgedStringRef, with name: StxName) -> Bool {
        let b = ctx.bytes(name)
        guard t.count >= b.count, UnsafeBufferPointer(start: t.data, count: b.count).elementsEqual(b) else { return false }
        return t.count == b.count || !StxParser.isIdent(t.data![b.count])
    }

    private mutating func format(_ from: Int, _ to: Int, _ n: NsilInstNode, _ op: StxOpcode, _ x: inout SldQueues, _ out: inout [StxArg]) {
        let g = ctx.grammar
        func values(_ count: Int, typed: Bool) {
            for _ in 0 ..< count { if let v = x.values.popFirst() { out.append(value(v, typed: typed)) } }
        }
        var k = from, block = 0
        while k < to {
            let f = g.ops[k]
            k += 1
            switch f.code {
            case .text: break
            case .attributes: attributes(g.sets[f.a], n, op, &x, &out)
            case .value:
                if op == .init_existential_ref || op == .witness_method, let v = x.values.popFirst() {
                    // Upstream always gives this type.
                    out.append(StxArg(.value, numbers[v] ?? StxArg.undef, p.type(v.getAs(NsilValueNode.self).nsilValueType).bits))
                } else { values(1, typed: true) }
            case .bareValue: values(1, typed: false)
            case .values:
                // The elements of a tuple whose type is there.
                values(x.values.count, typed: !(op == .tuple && out.first?.kind == .type))
            case .bareValues: values(x.values.count, typed: false)
            case .valueOrList: values(x.values.count, typed: true)
            case .type: if let t = x.types.popFirst() { out.append(StxArg(.type, t.bits)) }
            case .optionalType: if let t = x.types.popFirst() { out.append(StxArg(.type, t.bits)) }
            case .astType: if let t = x.formal.popFirst() { out.append(StxArg(.astType, t.id)) }
            case .signature: out.append(StxArg(.astType, x.signature.id))
            case .typeArguments: for t in x.substitutions { out.append(StxArg(.typeArgument, t.id)) }
            case .decl: if let d = x.decls.popFirst() { out.append(StxArg(.decl, d.id)) }
            case .symbol: out.append(StxArg(.symbol, x.symbol.id))
            case .string: if let t = x.text { out.append(StxArg(.string, t.id)) }
            case .int: if let v = x.number { out.append(v) } else if let v = x.ints.popFirst() { out.append(StxArg(int: Int64(v))) }
            case .hex: if let v = x.number { out.append(v) }
            case .word, .wordOf: if let w = x.words.popFirst() { out.append(StxArg(.word, w.id)) }
            case .block: if let b = x.blocks.popFirst() { out.append(StxArg(.block, b)) }
            case .branch:
                if let b = x.blocks.popFirst() { out.append(StxArg(.block, b)) }
                values(block == 0 ? x.firstCount : x.values.count, typed: true)
                block += 1
            case .counts: out += x.counts; x.counts = []
            case .forwarding: forwarding(n, op, &out)
            case .objectElements:
                values(Int(n.small), typed: true)
                if !x.values.isEmpty { out.append(StxArg(.attribute, ctx.words.tail_elems.id)); values(x.values.count, typed: true) }
            case .blockCases, .valueCases, .valueBlockCases:
                let perCase = x.counts.count == x.blocks.count * 2
                while true {
                    if f.code == .valueBlockCases {
                        if let v = x.values.popFirst() { out.append(value(v, typed: false)) } else if x.hasDefault { x.hasDefault = false; out.append(StxArg(.defaultCase)) } else { break }
                    } else if let d = x.cases.popFirst() { out.append(StxArg(.decl, d.id)) } else if x.hasDefault { x.hasDefault = false; out.append(StxArg(.defaultCase)) } else { break }
                    if f.code == .valueCases { values(1, typed: false) } else {
                        if let b = x.blocks.popFirst() { out.append(StxArg(.block, b)) }
                        if perCase { out += x.counts.prefix(2); x.counts = x.counts.dropFirst(2) }
                    }
                }
            case .debugVariable: debugVariable(n, &out)
            case .transform:
                if let b = n.debugExtra?.block { transform(b, &out) }
            case .keyPath:
                if let k = n.detail?.keyPath { p.keyPath(k, x.substitutions, &out) }
                values(x.values.count, typed: true)
            case .optional:
                let first = g.ops[k], second = g.ops[min(k + 1, to - 1)], isThere: Bool
                switch first.code == .text ? second.code : first.code {
                case .value, .bareValue: isThere = !x.values.isEmpty
                case .type: isThere = !x.types.isEmpty
                case .astType: isThere = !x.formal.isEmpty
                case .string: isThere = x.text != nil
                case .block: isThere = !x.blocks.isEmpty
                case .signature: isThere = !x.signature.isNone
                default: isThere = !x.words.isEmpty
                }
                if !isThere { k = f.a }
            }
        }
    }

    /// `, forwarding: @owned`, if no operand says so (printForwardingOwnershipKind).
    private func forwarding(_ n: NsilInstNode, _ op: StxOpcode, _ out: inout [StxArg]) {
        var count = Int(n.numOperands - n.numTypeDependent)
        if count == 0 || !BridgedInstruction(nsilHeader(n)).shouldBeForwarding() { return }
        switch op {
        case .struct, .tuple: break
        case .convert_escape_to_noescape: return      // upstream doesn't say
        default: count = 1
        }
        for i in 0 ..< count where BridgedValue(obj: operand(n, i)!).getOwnership() == n.storedOwnership { return }
        let o = ownership(n.storedOwnership)
        out.append(StxArg(.forwarding, o.isEmpty ? ctx.intern("none").id : o.id))
    }

    // MARK: debug information

    private mutating func debugVariable(_ n: NsilInstNode, _ out: inout [StxArg]) {
        let hasDeref = n.nsilKind == .debugValueInst && n.flags[NsilBit.deref]
        guard let v = n.debugExtra?.variable ?? (hasDeref ? BridgedSILDebugVariable() : nil) else { return }
        var x = StxDebugVariable()
        x.isLet = v.constant
        x.name = p.name(v.name)
        x.argno = UInt32(clamping: v.argumentNumber)
        if let t = v.type { x.type = p.type(t.ast) }
        if debugInfo, let l = v.location { x.loc = p.location(l.location) }
        var expr: [StxArg] = []
        if hasDeref { expr.append(StxArg(.word, ctx.intern("op_deref").id)) }
        // Their text, as the module keeps it.
        for f in v.fragments { expr.append(StxArg(.word, p.name(f).id)) }
        x.expr = 0 ..< expr.count       // place() moves it
        body.debugVariables.append(x)
        out.append(StxArg(.debugVariable, UInt32(body.debugVariables.count - 1)))
        out += expr
    }

    /// The block that computes a variable. It numbers its values from 0.
    private mutating func transform(_ q: SwiftObject, _ out: inout [StxArg]) {
        let b = nsilBlock(q), id = UInt32(body.transforms.count)
        let outer = numbers, outerNext = next, outerKnown = known
        defer { numbers = outer; next = outerNext; known = outerKnown }
        numbers = [:]
        next = 0
        number(b)
        known = next
        var made = StxBlock()
        made.firstArg = body.blockArgs.count
        made.argCount = b.nsilArguments.count
        for a in b.nsilArguments { body.blockArgs.append(argument(BridgedArgument(obj: a))) }
        body.transforms.append(made)
        out.append(StxArg(.transform, id))
        var insts: [StxInst] = [], locations: [StxLocation] = []
        var i = b.first
        while let s = i {
            var args: [StxArg] = []
            let n = nsilInst(s), inst = instruction(n, s, &args)
            insts.append(place(inst, args))
            if debugInfo { locations.append(p.location(n.nsilLocation)) }
            i = n.nsilNext
        }
        body.transforms[Int(id)].firstInst = body.transformInsts.count
        body.transforms[Int(id)].instCount = insts.count
        body.transformInsts += insts
        body.transformLocations += locations
        transformOrders(b, id)
    }

    private mutating func transformOrders(_ b: NsilBlockNode, _ id: UInt32) {
        let t = body.transforms[Int(id)], count = body.numbers(ofTransform: t)
        var uses = StxUses()
        uses.compute(body.transformInsts[t.insts], body, ctx, numbers: count)
        var values = b.nsilArguments
        each(b) { n, q in if n.nsilKind.category == .single { values.append(q) } else { values += n.extra?.results ?? [] } }
        for v in values {
            guard let key = numbers[v], Int(key) < count else { continue }
            let usual = uses.users(of: Int(key))
            var u = v.getAs(NsilValueNode.self).firstUse, users: [UInt32] = []
            while let q = u { users.append(numbers[q.pointee.user] ?? UInt32.max); u = q.pointee.nextUse }
            if usual.elementsEqual(users) || usual.sorted() != users.sorted() { continue }
            let from = body.words.count
            body.words += users
            body.useOrders.append(StxOrder(transform: id + 1, key: key, words: from ..< body.words.count))
        }
    }
}
