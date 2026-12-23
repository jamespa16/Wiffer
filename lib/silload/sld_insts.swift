// Instructions: what StxGrammar.rows says an opcode's arguments are, as an NsilInstSpec.
//
// Types that the text leaves out are computed. Where it states the type of a value that
// was loaded before, the two are compared: a wrong rule here, or bad SIL, is an error.

enum SldAttribute: UInt8 {
    case dynamicLifetime, lexical, varDecl, moveable, nonNested, bare, objc, stack, tailElems, reflection, inferredImmutable
    case deadEnd, trace, take, copy, trivial, initialize, assign, unchecked, pointerEscape, reassign, reinit
    case v0, v1, v2, v3, v4, v5, v6, v7, strict, consumable, noConsume, notConsumable, initable
    case owned, guaranteed, stackProtection, projection, read, modify, deinitialize, unknown, isStatic, dynamic, unsafe, signed
    case noNestedConflict, builtin, abort, nonatomic, native, keepUnique, unresolved, nonescaping, allowsDiagnostics
    case nothrow, noasync, calleeGuaranteed, isolatedAny, onStack, atMostOnce, once, immutable, invariant, align, immortal
    case withoutActuallyEscaping, withoutActuallyDiscarding, notGuaranteed, prohibitIsolated, unpermittedCopy, letReinit, fixed, set

    static func names(_ c: StxContext) -> [StxName: SldAttribute] {
        let list: [(StaticString, SldAttribute)] = [
            ("dynamic_lifetime", .dynamicLifetime), ("lexical", .lexical), ("var_decl", .varDecl), ("moveable_value_debuginfo", .moveable),
            ("non_nested", .nonNested), ("bare", .bare), ("objc", .objc), ("stack", .stack), ("tail_elems", .tailElems),
            ("reflection", .reflection), ("inferred_immutable", .inferredImmutable), ("dead_end", .deadEnd), ("trace", .trace),
            ("take", .take), ("copy", .copy), ("trivial", .trivial), ("init", .initialize), ("assign", .assign), ("unchecked", .unchecked),
            ("pointer_escape", .pointerEscape), ("reassign", .reassign), ("reinit", .reinit), ("var", .v0), ("rootself", .v1),
            ("crossmodulerootself", .v2), ("derivedself", .v3), ("derivedselfonly", .v4), ("delegatingself", .v5),
            ("delegatingselfallocated", .v6), ("out", .v7), ("strict", .strict), ("consumable_and_assignable", .consumable),
            ("no_consume_or_assign", .noConsume), ("assignable_but_not_consumable", .notConsumable), ("initable_but_not_consumable", .initable),
            ("owned", .owned), ("guaranteed", .guaranteed), ("stack_protection", .stackProtection), ("projection", .projection),
            ("read", .read), ("modify", .modify), ("deinit", .deinitialize), ("unknown", .unknown), ("static", .isStatic),
            ("dynamic", .dynamic), ("unsafe", .unsafe), ("signed", .signed), ("no_nested_conflict", .noNestedConflict),
            ("builtin", .builtin), ("abort", .abort), ("nonatomic", .nonatomic), ("native", .native), ("keep_unique", .keepUnique),
            ("unresolved", .unresolved), ("nonescaping", .nonescaping), ("allows_diagnostics", .allowsDiagnostics), ("nothrow", .nothrow),
            ("noasync", .noasync), ("callee_guaranteed", .calleeGuaranteed), ("isolated_any", .isolatedAny), ("on_stack", .onStack),
            ("called_at_most_once", .atMostOnce), ("called_once", .once), ("immutable", .immutable), ("invariant", .invariant),
            ("align", .align), ("immortal", .immortal), ("without_actually_escaping", .withoutActuallyEscaping),
            ("without_actually_discarding", .withoutActuallyDiscarding), ("not_guaranteed", .notGuaranteed),
            ("prohibit_isolated_conformances", .prohibitIsolated), ("unpermitted_copy", .unpermittedCopy), ("let_reinit", .letReinit), ("fixed", .fixed), ("set", .set),
        ]
        var out: [StxName: SldAttribute] = [:]
        for (n, a) in list { out[c.intern(n)] = a }
        return out
    }
}

extension SldAttribute {
    /// The bits of an instruction's flags that say it has this attribute; nil if other parts
    /// of it do, or none. The loader and the printer both go by this.
    func encoding(_ op: StxOpcode) -> (mask: UInt32, value: UInt32)? {
        func bit(_ i: Int) -> (mask: UInt32, value: UInt32)? { (1 << UInt32(i), 1 << UInt32(i)) }
        func field(_ f: (at: Int, width: Int), _ v: Int) -> (mask: UInt32, value: UInt32)? {
            ((1 << UInt32(f.width) - 1) << UInt32(f.at), UInt32(v) << UInt32(f.at))
        }
        func clear(_ i: Int) -> (mask: UInt32, value: UInt32)? { (1 << UInt32(i), 0) }
        switch op {
        case .alloc_stack, .alloc_box, .debug_value:
            switch self {
            case .dynamicLifetime: return bit(NsilBit.dynamicLifetime)
            case .lexical: return bit(NsilBit.lexical)
            case .varDecl: return bit(NsilBit.fromVarDecl)
            case .moveable: return bit(NsilBit.moveable)
            case .trace: return bit(NsilBit.trace)
            case .reflection: return bit(NsilBit.reflection)
            case .inferredImmutable: return bit(NsilBit.inferredImmutable)
            default: return nil
            }
        case .alloc_ref, .alloc_ref_dynamic, .alloc_pack_metadata, .global_value:
            switch self {
            case .bare: return bit(NsilBit.bare)
            case .objc: return bit(NsilBit.objc)
            case .stack: return bit(NsilBit.onStack)
            case .nonNested: return bit(NsilBit.notNested)
            default: return nil
            }
        case .load, .store, .assign:
            switch self {
            case .take: return field(NsilBit.ownership, 1)
            case .copy: return field(NsilBit.ownership, 2)
            case .trivial: return field(NsilBit.ownership, 3)
            case .initialize: return field(NsilBit.ownership, op == .assign ? 3 : 1)
            case .assign, .reinit: return field(NsilBit.ownership, 2)
            case .reassign: return field(NsilBit.ownership, 1)
            default: return nil
            }
        case .load_borrow: return self == .unchecked ? bit(NsilBit.unchecked) : nil
        case .begin_borrow, .move_value:
            switch self {
            case .lexical: return bit(NsilBit.isLexical)
            case .pointerEscape: return bit(NsilBit.pointerEscape)
            case .varDecl: return bit(NsilBit.fromVarDecl)
            case .allowsDiagnostics: return bit(NsilBit.allowDiagnostics)
            case .fixed: return bit(NsilBit.isFixed)
            default: return nil
            }
        case .mark_uninitialized:
            guard rawValue >= Self.v0.rawValue && rawValue <= Self.v7.rawValue else { return nil }
            return field(NsilBit.kind, Int(rawValue - Self.v0.rawValue))
        case .mark_unresolved_non_copyable_value:
            switch self {
            case .strict: return bit(NsilBit.checkStrict)
            case .consumable: return field(NsilBit.kind, 1)
            case .noConsume: return field(NsilBit.kind, 2)
            case .notConsumable: return field(NsilBit.kind, 3)
            case .initable: return field(NsilBit.kind, 4)
            default: return nil
            }
        case .assign_or_init: return self == .initialize ? field(NsilBit.kind, 1) : self == .set ? field(NsilBit.kind, 2) : nil
        case .tuple_addr_constructor: return self == .initialize ? bit(NsilBit.initialize) : self == .assign ? clear(NsilBit.initialize) : nil
        case .copy_addr, .explicit_copy_addr, .load_weak, .load_unowned, .store_weak, .store_unowned:
            return self == .take ? bit(NsilBit.take) : self == .initialize ? bit(NsilBit.initialize) : nil
        case .index_addr, .address_to_pointer:
            return self == .stackProtection ? bit(NsilBit.stackProtection) : self == .projection ? bit(NsilBit.projection) : nil
        case .begin_access, .begin_unpaired_access, .end_access, .end_unpaired_access:
            switch self {
            case .initialize: return field(NsilBit.accessKind, 0)
            case .read: return field(NsilBit.accessKind, 1)
            case .modify: return field(NsilBit.accessKind, 2)
            case .deinitialize: return field(NsilBit.accessKind, 3)
            case .unknown: return field(NsilBit.enforcement, 0)
            case .isStatic: return field(NsilBit.enforcement, 1)
            case .dynamic: return field(NsilBit.enforcement, 2)
            case .unsafe: return field(NsilBit.enforcement, 3)
            case .signed: return field(NsilBit.enforcement, 4)
            case .noNestedConflict: return bit(NsilBit.noNestedConflict)
            case .builtin: return bit(NsilBit.fromBuiltin)
            case .abort: return bit(NsilBit.aborting)
            case .unresolved: return bit(NsilBit.unresolved)
            default: return nil
            }
        case .begin_cow_mutation, .end_cow_mutation: return self == .native || self == .keepUnique ? bit(NsilBit.keepUnique) : nil
        case .mark_dependence, .mark_dependence_addr:
            // Without an attribute it is escaping, 1.
            return self == .unresolved ? field(NsilBit.dependence, 0) : self == .nonescaping ? field(NsilBit.dependence, 2) : nil
        case .destroy_value, .dealloc_box: return self == .deadEnd ? bit(NsilBit.deadEnd) : nil
        case .apply, .begin_apply, .try_apply:
            return self == .nothrow ? bit(NsilBit.nonThrowing) : self == .noasync ? bit(NsilBit.nonAsync) : self == .unresolved ? bit(NsilBit.unresolved) : nil
        case .partial_apply: return self == .onStack ? bit(NsilBit.onStack) : self == .nonNested ? bit(NsilBit.notNested) : nil
        case .ref_element_addr, .ref_tail_addr: return self == .immutable ? bit(NsilBit.immutable) : nil
        case .pointer_to_address: return self == .strict ? bit(NsilBit.strict) : self == .invariant ? bit(NsilBit.invariant) : nil
        case .raw_pointer_to_ref: return self == .immortal ? bit(NsilBit.immortal) : nil
        case .convert_function: return field(NsilBit.kind, self == .withoutActuallyEscaping ? 1 : 2)
        case .convert_escape_to_noescape: return clear(NsilBit.lifetimeGuaranteed)
        case .unconditional_checked_cast, .unconditional_checked_cast_addr, .checked_cast_br, .checked_cast_addr_br:
            return self == .prohibitIsolated ? field(NsilBit.castOptions, 1) : self == .copy ? bit(NsilBit.castIsCopy) : nil
        case .diagnose: return field(NsilBit.kind, self == .unpermittedCopy ? 1 : 2)
        default: return self == .nonatomic ? bit(1) : nil
        }
    }
}

/// NativeSIL's kind of each opcode, by name; nil for copy_unowned_value.
func sldInstKinds() -> [NsilInstKind?] {
    var out: [NsilInstKind?] = []
    for r in StxGrammar.rows {
        let name = UnsafeBufferPointer(start: r.name.utf8Start, count: r.name.utf8CodeUnitCount)
        var found: NsilInstKind? = nil
        NsilInstKind.forEach { k, n in
            if UnsafeBufferPointer(start: n.utf8Start, count: n.utf8CodeUnitCount).elementsEqual(name) { found = k }
        }
        out.append(found)
    }
    out[Int(StxOpcode.is_escaping_closure.rawValue)] = .destroyNotEscapedClosureInst
    return out
}

/// An instruction's arguments, sorted by kind. Their order within a kind is the text's.
struct SldArguments {
    var values: [Value] = []
    var types: [StxSILType] = []
    var formal: [StxType] = []
    var substitutions: [StxType] = []
    var decls: [StxDeclRef] = []
    var blocks: [BasicBlock] = []
    var ints: [Int] = []
    var words: [StxName] = []
    var text: StxName = .none
    var symbol: StxName = .none
    /// How many values came before the first and the second block.
    var valuesBefore: (Int, Int) = (0, 0)
    var tailTypes: [StxSILType] = []
    var hasDefault = false
    var tailStart = -1
    var debug = -1, transform = -1
    /// Which values are an undef whose type only the instruction tells.
    var untyped: [Int] = []
}

extension SldLoader {
    func loadBlock(_ k: Int, _ b: inout SldBody) throws(SldError) {
        let r = b.body.blocks[k].insts
        for i in r {
            instLine = i < b.body.lines.count ? b.body.lines[i] : 0
            try load(b.body.insts[i], i < b.body.locations.count ? b.body.locations[i] : nil, into: b.blocks[k], &b)
        }
    }

    func load(_ inst: StxInst, _ loc: StxLocation?, into block: BasicBlock, _ b: inout SldBody) throws(SldError) {
        do throws(SldError) { try make(inst, loc, block, &b) } catch {
            var e = error
            if e.instruction < 0 {
                e.instruction = Int(inst.number)
                e.message = ctx.string(ctx.grammar.opNames[Int(inst.op.rawValue)]) + ": " + e.message
            }
            throw e
        }
    }

    // MARK: operands

    func value(_ a: StxArg, _ b: inout SldBody) throws(SldError) -> Value {
        if a.a == StxArg.undef {
            let t = a.b == 0 ? BridgedType(ast.builtinInteger(width: 1)) : try value(type: a.b, &b)
            return undef(t, b)
        }
        guard Int(a.a) < b.values.count, let p = b.values[Int(a.a)] else { throw SldError("%\(a.a) is used before its definition") }
        let v = BridgedValue(obj: p)
        if a.b != 0 {
            let t = try value(type: a.b, &b)
            if v.getType() != t { throw SldError("%\(a.a) is " + nsilDescribe(v.getType()) + ", not " + nsilDescribe(t)) }
        }
        return v.value
    }

    private func undef(_ t: BridgedType, _ b: SldBody) -> Value { BridgedValue(obj: nsilUndef(b.function, t)).value }

    private func attributeText(_ a: ArraySlice<StxArg>) -> BridgedStringRef {
        let name = StxName(id: a[a.startIndex].a), isAssign = instAttributes[name] == .assign      // `[assign=0]`
        var out = ctx.string(name)
        for x in a.dropFirst() { out += x.kind == .word ? "=" + ctx.string(StxName(id: x.a)) : (isAssign ? "=" : " ") + String(x.int) }
        return interned(Array(out.utf8))
    }

    private func set(_ a: SldAttribute, _ op: StxOpcode, _ s: inout NsilInstSpec) -> Bool {
        switch op {
        case .copyable_to_moveonlywrapper, .moveonlywrapper_to_copyable:
            s.forwardingOwnership = a == .owned ? .owned : .guaranteed
            return true
        case .partial_apply:
            switch a {
            case .calleeGuaranteed, .isolatedAny, .atMostOnce, .once: return true      // in the type
            default: break
            }
        default: break
        }
        guard let e = a.encoding(op) else { return false }
        s.flags = s.flags & ~e.mask | e.value
        return true
    }

    private func collect(_ inst: StxInst, _ s: inout NsilInstSpec, _ attributes: inout [SldAttribute], _ b: inout SldBody) throws(SldError) -> SldArguments {
        var x = SldArguments()
        let args = b.body.args(inst)
        var i = args.startIndex
        while i < args.endIndex {
            let a = args[i]
            i += 1
            switch a.kind {
            case .value:
                if a.a == StxArg.undef && a.b == 0 { x.untyped.append(x.values.count) }
                x.values.append(try value(a, &b))
            case .type: x.types.append(StxSILType(bits: a.a))
            case .astType: x.formal.append(StxType(id: a.a))
            case .typeArgument: x.substitutions.append(StxType(id: a.a))
            case .decl: x.decls.append(StxDeclRef(id: a.a))
            case .symbol: x.symbol = StxName(id: a.a)
            case .string: x.text = StxName(id: a.a)
            case .word: x.words.append(StxName(id: a.a))
            case .int: x.ints.append(Int(a.int))
            case .bigInt, .hex: s.words = try bits(a)
            case .block:
                guard Int(a.a) < b.blocks.count else { throw SldError("unknown block") }
                if x.blocks.isEmpty { x.valuesBefore.0 = x.values.count }
                x.valuesBefore.1 = x.values.count
                x.blocks.append(b.blocks[Int(a.a)])
            case .attribute:
                let end = i + Int(a.flags), n = StxName(id: a.a)
                defer { i = end }
                if n == words.tailElems {
                    if a.flags == 2 {
                        x.tailTypes.append(StxSILType(bits: args[i].a))
                        x.values.append(try value(args[i + 1], &b))
                    } else { x.tailStart = x.values.count }
                    continue
                }
                if let k = instAttributes[n] {
                    attributes.append(k)
                    if k == .align && a.flags == 1 { s.payload = Int(args[i].int); continue }
                    if a.flags == 0 && set(k, inst.op, &s) { continue }
                }
                otherAttributes[n, default: 0] += 1
                s.attributes.append(attributeText(args[(i - 1)..<end]))
            case .forwarding:
                switch StxName(id: a.a) {
                case ctx.words.owned: s.forwardingOwnership = .owned
                case ctx.words.guaranteed: s.forwardingOwnership = .guaranteed
                case ctx.words.unowned: s.forwardingOwnership = .unowned
                case words.none: s.forwardingOwnership = Ownership.none
                default: throw SldError("unknown ownership")
                }
            case .debugVariable:
                x.debug = Int(a.a)
                i += b.body.debugVariables[x.debug].expr.count
            case .transform: x.transform = Int(a.a)
            case .defaultCase: x.hasDefault = true
            case .indices: throw SldError("unexpected indices")
            }
        }
        return x
    }

    /// Digits, or a float's bits, as words with the least significant one first.
    private func bits(_ a: StxArg) throws(SldError) -> [UInt] {
        if a.kind == .hex {
            let lo = UInt(a.b) << 32 | UInt(a.a)
            return a.flags == 0 ? [lo] : [lo, UInt(a.flags)]
        }
        let t = ctx.bytes(StxName(id: a.a))
        var out: [UInt] = [0], negative = false, base: UInt = 10
        if t.count > 20_000 { throw unsupported("integer of this size") }
        for c in t {
            if c == 0x2d { negative = true; continue }
            if c == 0x78 || c == 0x58 { base = 16; continue }
            var carry: UInt = UInt(c >= 0x61 ? c - 0x57 : c >= 0x41 ? c - 0x37 : c - 0x30)
            for k in out.indices {
                let (h, l) = out[k].multipliedFullWidth(by: base), (sum, o) = l.addingReportingOverflow(carry)
                out[k] = sum
                carry = h + (o ? 1 : 0)
            }
            if carry != 0 { out.append(carry) }
        }
        if out[out.count - 1] >> 63 != 0 { out.append(0) }
        if negative {
            var carry = true
            for k in out.indices { out[k] = ~out[k]; if carry { let (v, o) = out[k].addingReportingOverflow(1); out[k] = v; carry = o } }
        }
        return out
    }

    private func hexBytes(_ n: StxName) throws(SldError) -> [UInt8] {
        var out: [UInt8] = [], high: UInt8? = nil
        for c in ctx.bytes(n) {
            guard let d = StxParser.hexDigit(c) else { throw SldError("expected hexadecimal digits") }
            if let h = high { out.append(h << 4 | UInt8(d)); high = nil } else { high = UInt8(d) }
        }
        if high != nil { throw SldError("half a byte") }
        return out
    }

    // MARK: result types

    /// A type question about the function; the arguments may be archetypes.
    private func payload(_ t: BridgedType, _ i: Int, _ f: BridgedFunction) throws(SldError) -> BridgedType {
        let p = t.getEnumCasePayload(i, f)
        if p.isNull() { throw SldError("the case has no payload") }
        return p
    }

    private func environment(_ t: BridgedType) throws(SldError) -> BridgedGenericEnvironment {
        var found: BridgedGenericEnvironment? = nil
        ast.forEachLeaf(t.ast) { x in
            let n = x.node
            if n.kind == .archetype && n.a == NsilArchetypeKind.opened.rawValue { found = BridgedGenericEnvironment(signature: n.signature, id: n.b) }
        }
        guard let found else { throw SldError("expected an opened type, not " + nsilDescribe(t)) }
        return found
    }

    private func child(_ t: BridgedType, _ kinds: NsilTypeKind...) throws(SldError) -> BridgedType {
        guard kinds.contains(t.ast.node.kind) else { throw SldError("wrong type of operand: " + nsilDescribe(t)) }
        return BridgedType(t.ast.node.children[0])
    }

    private func make(_ inst: StxInst, _ loc: StxLocation?, _ block: BasicBlock, _ b: inout SldBody) throws(SldError) {
        let op = inst.op
        guard let kind = instKinds[Int(op.rawValue)] else { throw unsupported("instruction of this kind") }
        switch op {
        case .keypath: return try keyPath(inst, NsilInstSpec(kind), loc, block, &b)
        case .differentiable_function, .linear_function, .differentiable_function_extract, .linear_function_extract,
             .differentiability_witness_function: throw unsupported("reader for this instruction yet")
        default: break
        }
        var s = NsilInstSpec(kind), attributes: [SldAttribute] = []
        if op == .mark_dependence || op == .mark_dependence_addr { s.flags = 1 << 8 }
        if op == .convert_escape_to_noescape { s.flags = 1 << UInt32(NsilBit.lifetimeGuaranteed) }
        var x = try collect(inst, &s, &attributes, &b)
        if let loc, !loc.isEmpty { s.location = try location(loc) } else if bodyScope != nil { s.location = try location(StxLocation()) }
        // Upstream's reader takes the place in the SIL text then.
        if instLine != 0, s.location.location.source == 0 { s.location.location.source = UInt64(instLine) }
        if !x.untyped.isEmpty { try typeUndefs(op, &x, &b) }
        s.operands = x.values
        s.successors = x.blocks
        let f = b.function.bridged
        func operand(_ i: Int) throws(SldError) -> BridgedType {
            guard i < x.values.count else { throw SldError("missing operand") }
            return x.values[i].bridged.getType()
        }
        func stated(_ i: Int, _ b: inout SldBody) throws(SldError) -> BridgedType {
            guard i < x.types.count else { throw SldError("missing type") }
            return try value(type: x.types[i].bits, &b)
        }
        func formal(_ t: StxType, _ b: inout SldBody) throws(SldError) -> BridgedASTType { try inContext(t, lowered: false, &b) }
        func one(_ t: BridgedType) { s.types = [t] }
        func builtin(_ k: NsilTypeKind) -> BridgedType { BridgedType(ast.builtinType(k)) }
        let bool = BridgedType(ast.builtinInteger(width: 1))

        switch op {
        // The type is in the text.
        case .alloc_stack, .base_addr_for_offset:
            one(try stated(0, &b).getAddressType())
            // The text leaves this out where it follows from the type.
            if op == .alloc_stack && s.types[0].isMoveOnly() { s.flags |= 1 << UInt32(NsilBit.moveable) }
        case .alloc_pack, .alloc_pack_metadata: one(try stated(0, &b).getAddressType())
        case .alloc_ref, .alloc_ref_dynamic:
            one(try stated(0, &b))
            for t in x.tailTypes { s.loweredTypes.append(try value(type: t.bits, &b)) }
        case .alloc_box, .metatype, .value_metatype, .existential_metatype, .upcast, .address_to_pointer, .unchecked_ref_cast, .unchecked_addr_cast,
             .unchecked_trivial_bit_cast, .unchecked_bitwise_cast, .unchecked_value_cast, .ref_to_raw_pointer, .raw_pointer_to_ref,
             .convert_function, .convert_escape_to_noescape, .thin_to_thick_function, .thick_to_objc_metatype, .objc_to_thick_metatype,
             .objc_metatype_to_object, .objc_existential_metatype_to_object, .bridge_object_to_ref, .bridge_object_to_word,
             .ref_to_unowned, .unowned_to_ref, .ref_to_unmanaged, .unmanaged_to_ref, .ref_tail_addr,
             .tuple_pack_element_addr, .tuple_pack_extract, .pack_element_get:
            var t = try stated(0, &b)
            if op == .ref_tail_addr { t = t.getAddressType() }
            // As with alloc_stack.
            if op == .alloc_box, t.ast.node.kind == .box, t.ast.node.b > 0, BridgedType(t.ast.node.children[0]).isMoveOnly() { s.flags |= 1 << UInt32(NsilBit.moveable) }
            one(t)
        case .pointer_to_address:
            let t = try stated(0, &b)
            guard t.isAddress() else { throw SldError("the result is not an address") }
            one(t)
        case .integer_literal:
            let t = try stated(0, &b)
            one(t)
            if s.words.count == 1 { s.payload = Int(bitPattern: s.words[0]); s.words = [] } else { s.payload = x.ints.first ?? Int(bitPattern: s.words[0]) }
            // Held sign-extended from the type's width: `Int1, 1` is -1.
            if t.ast.isBuiltinFixedWidthInteger(1) && s.words.isEmpty { s.payload = -(s.payload & 1) }
        case .float_literal:
            one(try stated(0, &b))
            if s.words.count == 1 { s.payload = Int(bitPattern: s.words[0]); s.words = [] }
        case .string_literal:
            one(builtin(.builtinRawPointer))
            s.text = string(x.text)
            switch ctx.string(x.words[0]) {
            case "bytes": s.text = interned(try hexBytes(x.text))
            case "utf8": s.flags |= 1 << 8
            case "objc_selector": s.flags |= 2 << 8
            default: s.flags |= 3 << 8
            }
        case .function_ref, .dynamic_function_ref, .prev_dynamic_function_ref:
            let t = try type(x.types[0].type, root, lowered: true)
            s.function = try functionReference(x.symbol, t)
            one(BridgedType(t))
        case .global_addr, .global_value:
            let t = try stated(0, &b)
            s.global = try globalReference(x.symbol, t)
            one(op == .global_addr ? t.getAddressType() : t)
        case .alloc_global:
            guard let g = module.global(named: ctx.string(x.symbol)) else { throw SldError("unknown global @" + ctx.string(x.symbol)) }
            s.global = g
        case .objc_protocol:
            one(try stated(0, &b))
            guard let p = try nominalDecl(ctx.internType(.name, name: ctx.path(x.decls[0]).last ?? .none), expectProtocol: true) else { throw SldError("unknown protocol") }
            s.decl = p
        case .type_value: one(try stated(0, &b)); s.formalTypes = [try formal(x.formal[0], &b)]
        case .has_symbol: one(bool); s.attributes.append(interned(Array(ctx.text(x.decls[0]).utf8)))

        // The type of an operand.
        case .begin_dealloc_ref, .end_init_let_ref, .mark_uninitialized, .mark_unresolved_non_copyable_value, .mark_unresolved_reference_binding,
             .begin_borrow, .borrowed, .copy_value, .explicit_copy_value, .move_value, .drop_deinit, .unchecked_ownership, .end_cow_mutation,
             .begin_access, .mark_dependence, .index_addr, .index_raw_pointer, .copy_block, .copy_block_without_escaping:
            one(try operand(0))
        case .unchecked_ownership_conversion:
            one(try operand(0))
            let to = x.words.last ?? .none
            s.forwardingOwnership = to == ctx.words.owned ? .owned : to == ctx.words.guaranteed ? .guaranteed : to == ctx.words.unowned ? .unowned : Ownership.none
        case .store_borrow: one(try operand(1))
        case .load, .load_borrow:
            guard try operand(0).isAddress() else { throw SldError("the operand is not an address") }
            one(try operand(0).getObjectType())
        case .load_weak, .load_unowned, .strong_copy_unowned_value, .strong_copy_unmanaged_value, .strong_copy_weak_value:
            one(try child(operand(0), .weakStorage, .unownedStorage, .unmanagedStorage))
        case .unowned_copy_value: one(BridgedType(ast.referenceStorage(.unownedStorage, try operand(0).ast)))
        case .weak_copy_value: one(BridgedType(ast.referenceStorage(.weakStorage, try operand(0).ast)))
        case .copyable_to_moveonlywrapper, .copyable_to_moveonlywrapper_addr:
            one(BridgedType(ast.moveOnlyWrapped(try operand(0).ast), isAddress: try operand(0).isAddress()))
        case .moveonlywrapper_to_copyable, .moveonlywrapper_to_copyable_addr:
            one(BridgedType(try child(operand(0), .moveOnlyWrapped).ast, isAddress: try operand(0).isAddress()))
        case .moveonlywrapper_to_copyable_box:
            let n = try operand(0).ast.node
            guard n.kind == .box, n.b == 1, n.children[0].node.kind == .moveOnlyWrapped else { throw SldError("expected a box of a @moveOnly type") }
            one(BridgedType(ast.boxType(fields: [(n.children[0].node.children[0], n.a & 1 != 0)], arguments: Array(n.children.dropFirst()), signature: n.signature)))
        case .make_borrow, .make_addr_borrow: one(BridgedType(ast.builtinBorrow(try operand(0).ast)))
        case .dereference_borrow: one(try child(operand(0), .builtinBorrow))
        case .dereference_addr_borrow, .dereference_borrow_addr: one(try child(operand(0), .builtinBorrow).getAddressType())
        case .is_unique, .is_escaping_closure, .destroy_not_escaped_closure: one(bool)
        case .tail_addr: one(try stated(0, &b).getAddressType())
        case .bind_memory: one(builtin(.builtinWord)); s.loweredTypes = [try stated(0, &b)]
        case .rebind_memory: one(builtin(.builtinWord))
        case .project_block_storage: one(try child(operand(0), .blockStorage).getAddressType())
        case .ref_to_bridge_object, .value_to_bridge_object: one(builtin(.builtinBridgeObject))
        case .classify_bridge_object: one(BridgedType(ast.tupleType([bool.ast, bool.ast])))
        case .extract_executor: one(builtin(.builtinExecutor))
        case .get_async_continuation, .get_async_continuation_addr:
            one(builtin(.builtinRawUnsafeContinuation)); s.formalTypes = [try formal(x.formal[0], &b)]
        case .function_extract_isolation, .implicitactor_to_opaqueisolation_cast:
            let actor = StxTypeElem(ctx.internType(.prefixed, name: ctx.words.any, [StxTypeElem(ctx.internType(.name, name: ctx.intern("Actor")))]))
            one(BridgedType(try type(ctx.internType(.name, name: words.optional, [actor]), root, lowered: true)))

        // Aggregates.
        case .struct:
            let t = try stated(0, &b), n = t.getNumNominalFields()
            // A type that is declared in a function has no fields here unless somebody gave its
            // declaration (README.md). Its values would have no size.
            if n != x.values.count {
                throw SldError("\(x.values.count) values for the \(n) fields of " + nsilDescribe(t) + (n == 0 ? ": the layout of the type is not known" : ""))
            }
            one(t)
        case .struct_extract, .struct_element_addr, .ref_element_addr:
            let t = try operand(0)
            s.small = try fieldIndex(x.decls[0], t)
            one(t.getFieldType(s.small, f, false))
        case .tuple:
            if x.types.isEmpty { one(BridgedType(ast.tupleType(x.values.map { $0.bridged.getType().ast }, keepsOne: true))) } else { one(try stated(0, &b)) }
        case .tuple_extract, .tuple_element_addr:
            let t = try operand(0)
            guard let i = x.ints.first, i >= 0 && i < t.getNumTupleElements() else { throw SldError("no such element") }
            s.small = i
            one(t.getTupleElementType(i))
        case .destructure_struct:
            let t = try operand(0)
            s.types = (0 ..< t.getNumNominalFields()).map { t.getFieldType($0, f, false) }
        case .destructure_tuple:
            let t = try operand(0)
            s.types = (0 ..< t.getNumTupleElements()).map { t.getTupleElementType($0) }
        case .object: one(try stated(0, &b)); s.small = x.tailStart < 0 ? x.values.count : x.tailStart
        case .vector: one(try operand(0))
        case .vector_base_addr:
            let t = try operand(0), n = t.ast.node
            one(BridgedType(n.kind == .builtinFixedArray ? n.children[1] : t.ast, isAddress: true))
        case .enum:
            one(try stated(0, &b))
            s.small = try caseIndex(x.decls[0], s.types[0])
        case .unchecked_enum_data, .init_enum_data_addr, .unchecked_take_enum_data_addr, .unchecked_inplace_enum_data_addr, .unchecked_borrow_enum_data_addr:
            let t = try operand(0)
            s.small = try caseIndex(x.decls[0], t)
            one(try payload(t, s.small, f))
        case .inject_enum_addr: s.small = try caseIndex(x.decls[0], try operand(0))
        case .select_enum, .select_enum_addr, .switch_enum, .switch_enum_addr:
            for d in x.decls { s.indices.append(try caseIndex(d, try operand(0))) }
            if x.hasDefault { s.flags |= 1 << UInt32(NsilBit.hasDefault) }
            if op == .select_enum || op == .select_enum_addr { one(try stated(0, &b)) }
        case .switch_value: if x.hasDefault { s.flags |= 1 << UInt32(NsilBit.hasDefault) }
        case .project_box:
            let box = try operand(0).getCanType()
            guard box.node.kind == .box, let i = x.ints.first, i >= 0 && i < box.node.b else { throw SldError("no such field in the box") }
            s.small = i
            one(BridgedType.getBoxFieldType(box, i, f).getAddressType())

        // Existentials.
        case .alloc_existential_box, .init_existential_addr, .init_existential_ref, .init_existential_value:
            let isBox = op == .alloc_existential_box
            let concrete = try formal(x.types[isBox ? 1 : 0].type, &b), existential: BridgedType
            switch op {
            case .alloc_existential_box: existential = try stated(0, &b); one(existential)
            case .init_existential_addr: existential = try operand(0); one(BridgedType(ast.lower(concrete, opaquePattern: true), isAddress: true))
            default: existential = try stated(1, &b); one(existential)
            }
            guard existential.ast.isExistential() else { throw SldError("not an existential: " + nsilDescribe(existential)) }
            s.formalTypes = [concrete]
            s.conformances = concrete.canonical.collectExistentialConformances(existential.getCanType()).conformances
        case .init_existential_metatype:
            let t = try stated(0, &b)
            one(t)
            guard t.ast.isExistentialMetatypeType(), case let o = try operand(0).ast, o.isMetatypeType() || o.isExistentialMetatypeType() else { throw SldError("expected metatypes") }
            s.conformances = o.getInstanceTypeOfMetatype().canonical.collectExistentialConformances(t.ast.getInstanceTypeOfMetatype().canonical).conformances
        case .open_existential_addr:
            if ctx.string(x.words[0]) == "immutable_access" { s.flags |= 1 << UInt32(NsilBit.immutable) }
            one(try stated(0, &b).getAddressType())
            s.environment = try environment(s.types[0])
        case .open_existential_ref, .open_com_existential, .open_existential_metatype, .open_existential_box, .open_existential_box_value, .open_existential_value:
            one(try stated(0, &b))
            s.environment = try environment(s.types[0])
        case .project_existential_box: one(try stated(0, &b).getAddressType())
        case .dealloc_existential_box: s.formalTypes = [try formal(x.types[0].type, &b)]

        // Packs.
        case .pack_length: one(builtin(.builtinWord)); s.formalTypes = [try formal(x.types[0].type, &b)]
        case .dynamic_pack_index, .scalar_pack_index, .pack_pack_index:
            one(builtin(.builtinPackIndex))
            s.formalTypes = [try formal(x.types[0].type, &b)]
            if op == .dynamic_pack_index { break }
            guard let i = x.ints.first, i >= 0 && i < 1 << 24 else { throw SldError("no such element") }
            s.small = i
            if op == .pack_pack_index {
                // Where the inner pack ends in this one.
                guard let inner = x.values[0].nsilAsAnyPackIndexInst else { throw SldError("the operand is not a pack index") }
                s.payload = i + inner.indexedPackType.bridged.getRawType().node.children.count
            }
        case .open_pack_element:
            guard let n = x.ints.last, let own = packScopes[openedID(ctx.intern("\(n)"))] else { throw SldError("no signature") }
            one(builtin(.builtinSILToken))
            s.environment = BridgedGenericEnvironment(signature: own.signature, id: openedID(ctx.intern("\(n)")))
            // The shape is a parameter of that signature.
            s.formalTypes = [try type(x.types[0].type, own, lowered: false)]
            s.substitutions = try substitutions(own, x.substitutions, &b, lowered: false)

        // Casts.
        case .unconditional_checked_cast:
            let to = try formal(x.formal[0], &b)
            one(BridgedType(ast.lower(to, opaquePattern: true), isAddress: try operand(0).isAddress()))
            s.formalTypes = [try operand(0).ast, to]
        case .unconditional_checked_cast_addr, .unchecked_ref_cast_addr, .checked_cast_br, .checked_cast_addr_br:
            s.formalTypes = [try formal(x.formal[0], &b), try formal(x.formal[1], &b)]
            if op != .checked_cast_addr_br { break }
            s.loweredTypes = [x.values.count > 1 ? try operand(1) : BridgedType(ast.lower(s.formalTypes[1], opaquePattern: true), isAddress: true)]
            switch ctx.string(x.words.removeFirst()) {
            case "take_always": break
            case "take_on_success": s.flags |= 1 << UInt32(NsilBit.consumption.at)
            case "copy_on_success": s.flags |= 2 << UInt32(NsilBit.consumption.at)
            case "test_only": s.flags |= 4 << UInt32(NsilBit.consumption.at)
            default: throw unsupported("consumption kind borrow_always")
            }

        // Methods and calls.
        case .class_method, .super_method, .objc_method, .objc_super_method, .com_method, .dynamic_method_br:
            s.member = try member(x.decls[0], x.formal.first ?? .none)
            if op != .dynamic_method_br { one(try stated(0, &b)) }
        case .witness_method:
            let lookup = try formal(x.types[0].type, &b)
            let m = try member(x.decls[0], x.formal.first ?? .none)
            guard let p = m.decl.nsilParent?.getAs(Decl.self) as? ProtocolDecl else { throw SldError("not a requirement: " + ctx.text(x.decls[0])) }
            s.member = m
            s.formalTypes = [lookup]
            // The value that opened the lookup type isn't an operand, and nothing at all if the
            // type isn't an opened one.
            if !x.values.isEmpty { s.operands = []; s.typeDependentOperands = lookup.hasLocalArchetype() ? x.values : [] }
            let c = ast.lookupConformance(lookup, p)
            guard c.isValid() else { throw SldError(nsilDescribe(lookup) + " doesn't conform to " + String(p.nsilName)) }
            s.conformances = [c]
            one(try stated(1, &b))
        case .apply, .begin_apply, .try_apply, .partial_apply:
            try call(op, x, attributes, &s, &b)
        case .builtin:
            one(try stated(0, &b))
            s.text = string(x.text)
            if !x.substitutions.isEmpty {
                let sig = ast.genericSignature((0 ..< x.substitutions.count).map { ast.genericParam(depth: 0, index: $0) })
                var types: [BridgedASTType] = []
                for t in x.substitutions { types.append(try formal(t, &b)) }
                s.substitutions = ast.substitutionMap(sig, types)
            }
        case .end_apply: one(x.types.isEmpty ? BridgedType(ast.tupleType([])) : try stated(0, &b))
        case .init_block_storage_header: throw unsupported("blocks")
        case .thunk:
            let t = try operand(0)
            guard t.ast.isLoweredFunction() else { throw SldError("not a function") }
            guard try stated(0, &b) == t else { throw SldError("the function is " + nsilDescribe(t)) }
            s.substitutions = try substitutions(t.ast.node.function!.invocationSignature, x.substitutions, &b)
            one(BridgedType(nsilPartialApplyType(t.ast.nsilSubstGenericArgs(s.substitutions), 0, .Direct_Guaranteed, isOnStack: false, erasedIsolation: false, nil)))
        case .begin_cow_mutation: s.types = [bool, try operand(0)]
        case .cond_br: s.small = x.valuesBefore.1 - x.valuesBefore.0
        case .cond_fail: s.text = string(x.text)
        case .specify_test:
            // Upstream keeps it without the blanks around it.
            let t = ctx.string(x.text).utf8, isBlank: (UInt8) -> Bool = { $0 == 32 || $0 == 10 || $0 == 9 || $0 == 13 }
            s.text = interned(Array(t.drop(while: isBlank).reversed().drop(while: isBlank).reversed()))
        case .increment_profiler_counter: s.text = string(x.text); s.indices = x.ints
        case .assign_or_init:
            s.member = try member(x.decls[0])
            s.attributes.append(string(x.words.removeFirst()))
        case .debug_value: if x.values.count == 1, try operand(0).isMoveOnly() { s.flags |= 1 << UInt32(NsilBit.moveable) }
        default: break       // no result, nothing but operands
        }
        // Profile counts: ` !true_count(5)`.
        switch op {
        case .cond_br, .try_apply, .checked_cast_br, .checked_cast_addr_br, .switch_enum, .switch_enum_addr, .switch_value:
            let n = x.ints
            for (w, v) in zip(x.words, n) { s.attributes.append(interned(Array(("!" + ctx.string(w) + "(\(v))").utf8))) }
        default: break
        }
        if kind.category == .single && s.types.count != 1 { throw SldError("this instruction's type is not known") }
        if x.debug >= 0 { try debugVariable(b.body.debugVariables[x.debug], &s, &b) }

        // Upstream's comments say which ownership differs from what follows from the types.
        if inst.extra != 0, case let r = b.body.extras[Int(inst.extra) - 1].ownership, !r.isEmpty, kind.category == .multiple { s.resultOwnership = nil }
        guard let made = module.append(s, to: block) else { throw SldError("malformed instruction") }
        if x.transform >= 0 { try transform(x.transform, made, &b) }
        let p = made.bridged.obj, n = Int(inst.number)
        b.users[n] = p
        switch kind.category {
        case .single: b.values[n] = p
        case .multiple:
            let results = nsilInst(p).extra!.results
            guard results.count == Int(inst.resultCount) else { throw SldError("the instruction has \(results.count) results, not \(inst.resultCount)") }
            for (k, r) in results.enumerated() { b.values[n + k] = r }
        default: break
        }
    }

    /// Gives the undefs their types.
    private func typeUndefs(_ op: StxOpcode, _ x: inout SldArguments, _ b: inout SldBody) throws(SldError) {
        switch op {
        case .cond_br where x.untyped == [0]: break       // the placeholder's type
        case .tuple:
            guard let t = x.types.first, case let t = try value(type: t.bits, &b), t.ast.node.kind == .tuple, t.getNumTupleElements() == x.values.count else { throw SldError("undef without a type") }
            for i in x.untyped { x.values[i] = undef(t.getTupleElementType(i), b) }
        case .apply, .begin_apply, .try_apply, .partial_apply:
            guard let t = x.types.first, case let t = try value(type: t.bits, &b), t.ast.isLoweredFunction() else { throw SldError("the callee is not a function") }
            if x.untyped[0] == 0 { x.values[0] = undef(t, b) }
            if x.untyped == [0] { break }
            let subs = try substitutions(t.ast.node.function!.invocationSignature, x.substitutions, &b)
            let expected = nsilArgumentTypes(t.ast.nsilSubstGenericArgs(subs), module.hasLoweredAddresses)
            for i in x.untyped where i > 0 {
                guard case let k = expected.count - x.values.count + i, k >= 0 && k < expected.count else { throw SldError("undef without a type") }
                x.values[i] = undef(expected[k], b)
            }
        case .store, .assign, .store_weak, .store_unowned:
            guard x.untyped == [0] && x.values.count == 2 else { throw SldError("undef without a type") }
            x.values[0] = undef(x.values[1].bridged.getType().getObjectType(), b)
        case .copy_addr, .explicit_copy_addr:
            guard x.values.count == 2, x.untyped.count == 1 else { throw SldError("undef without a type") }
            x.values[x.untyped[0]] = undef(x.values[1 - x.untyped[0]].bridged.getType(), b)
        default: throw SldError("undef without a type")
        }
    }

    // MARK: calls

    /// `<A, B>` in a body, for a signature.
    private func substitutions(_ own: SldScope, _ args: [StxType], _ b: inout SldBody, lowered: Bool) throws(SldError) -> BridgedSubstitutionMap {
        try substitutions(own.signature, args, &b)
    }

    func substitutions(_ sig: BridgedGenericSignature, _ args: [StxType], _ b: inout SldBody) throws(SldError) -> BridgedSubstitutionMap {
        let params = sig.isNull ? [] : sig.node.params
        var types: [BridgedASTType] = []
        for a in args { types.append(try inContext(a, lowered: false, &b)) }
        guard params.count == types.count else { throw SldError("\(types.count) substitutions for \(params.count) parameters") }
        return ast.substitutionMap(sig, types)
    }

    private func call(_ op: StxOpcode, _ x: SldArguments, _ attributes: [SldAttribute], _ s: inout NsilInstSpec, _ b: inout SldBody) throws(SldError) {
        guard let callee = x.values.first?.bridged.getType(), callee.ast.isLoweredFunction() else { throw SldError("the callee is not a function") }
        let stated = try value(type: x.types[0].bits, &b)
        guard stated == callee else { throw SldError("the callee is " + nsilDescribe(callee) + ", not " + nsilDescribe(stated)) }
        s.substitutions = try substitutions(callee.ast.node.function!.invocationSignature, x.substitutions, &b)
        let t = callee.ast.nsilSubstGenericArgs(s.substitutions)
        let expected = nsilArgumentTypes(t, module.hasLoweredAddresses), count = x.values.count - 1
        guard op == .partial_apply ? count <= t.node.function!.parameters.count : count == expected.count else {
            throw SldError("\(count) arguments for \(expected.count) parameters")
        }
        for i in 0 ..< count {
            let have = x.values[i + 1].bridged.getType(), want = expected[expected.count - count + i]
            // `@dynamic_self C` is a C.
            if have.ast.node.kind == .dynamicSelf && have.ast.node.children[0].type == want.ast.type { continue }
            // A non-escaping function may be passed for an escaping one, and the like.
            if have != want && !(have.ast.isLoweredFunction() && want.ast.isLoweredFunction()) {
                throw SldError("argument \(i) is " + nsilDescribe(have) + ", not " + nsilDescribe(want))
            }
        }
        if op == .apply { s.types = [nsilResultType(t, module.hasLoweredAddresses)] }
        guard op == .partial_apply else { return }
        let semantics: swift.ExecutionSemantics? = attributes.contains(.once) ? .once : attributes.contains(.atMostOnce) ? .atMostOnce : nil
        let erased = attributes.contains(.isolatedAny)
        var r = nsilPartialApplyType(t, count, attributes.contains(.calleeGuaranteed) ? .Direct_Guaranteed : .Direct_Owned,
                                     isOnStack: attributes.contains(.onStack), erasedIsolation: erased, semantics)
        if erased && !r.node.function!.hasErasedIsolation {
            let c = r.node.function!.copy()
            c.hasErasedIsolation = true
            r = ast.silFunctionType(c)
        }
        if !erased { s.flags |= 1 << UInt32(NsilBit.unknownIsolation) }
        s.types = [BridgedType(r)]
    }

    // MARK: debug information

    func location(_ l: StxLocation) throws(SldError) -> BridgedLocation {
        var scope = bodyScope
        // "scope 0" is also what upstream prints where there is none.
        if l.scope > 1 || l.scope == 1 && debugScopes[0] != nil {
            guard let s = debugScopes[l.scope - 1] else { throw SldError("unknown scope \(l.scope - 1)") }
            scope = s
        }
        if l.file.isEmpty {
            var r = BridgedLocation()
            r.location.scope = scope.map { nsilHeader($0) }
            return r
        }
        var r = module.fileLocation(ctx.string(l.file), line: Int(l.line), column: Int(l.column), scope: scope)
        r.location.isAutoGenerated = l.isAutoGenerated
        return r
    }

    private func debugVariable(_ v: StxDebugVariable, _ s: inout NsilInstSpec, _ b: inout SldBody) throws(SldError) {
        var expr = b.body.args[v.expr]
        if let first = expr.first, first.kind == .word, StxName(id: first.a) == words.opDeref {
            if s.kind != .debugValueInst { throw unsupported("op_deref here") }
            s.flags |= 1 << UInt32(NsilBit.deref)
            expr = expr.dropFirst()
        }
        if v.name.isEmpty && expr.isEmpty { return }
        var r = BridgedSILDebugVariable()
        r.name = string(v.name)
        r.constant = v.isLet
        r.argumentNumber = Int(v.argno)
        if !v.type.isNone {
            let t = BridgedType(try inContext(v.type, lowered: true, &b))
            // Upstream's reader drops an alloc_stack's own type.
            if s.kind != .allocStackInst || t != s.types[0].getObjectType() { r.type = t }
        }
        if !v.loc.isEmpty {
            let l = try location(v.loc)
            r.location = l
            r.debugScope = OptionalBridgedDebugScope(scope: l.location.scope)
        }
        var text = "", parts: [String] = []
        for a in expr {
            var one = ""
            switch a.kind {
            case .word:
                if StxName(id: a.a) == words.opDeref { throw unsupported("op_deref after another operator") }
                if !text.isEmpty { parts.append(text); text = "" }
                one = ctx.string(StxName(id: a.a))
            case .decl: one = ctx.text(StxDeclRef(id: a.a))
            case .type: one = "$" + ctx.text(StxSILType(bits: a.a).type)
            default: one = String(a.int)
            }
            text += text.isEmpty ? one : ":" + one
        }
        if !text.isEmpty { parts.append(text) }
        r.fragments = parts.map { interned(Array($0.utf8)) }
        s.variable = r
        if declaresVariables && !v.name.isEmpty {
            var d = variableDecls[v.name] ?? (nil, nil)
            let old = v.isLet ? d.let : d.var
            s.decl = old ?? ast.makeVar(ctx.string(v.name), in: main, type: BridgedASTType(type: nil), isLet: v.isLet)
            if old == nil {
                if v.isLet { d.let = s.decl as? VarDecl } else { d.var = s.decl as? VarDecl }
                variableDecls[v.name] = d
            }
        }
    }

    /// `transform { ... }`: the block that computes the variable from the operands.
    private func transform(_ i: Int, _ d: Instruction, _ b: inout SldBody) throws(SldError) {
        let p = module.makeBlock(), n = nsilBlock(p), t = b.body.transforms[i], inst = nsilInst(d.bridged.obj)
        n.isDebugReconstruction = true
        n.parent = SwiftObject(b.function)
        if inst.debugExtra == nil { inst.extra = NsilDebugExtra() }
        inst.debugExtra!.block = p      // which now frees it
        let outer = b.values, outerUsers = b.users
        defer { b.values = outer; b.users = outerUsers }
        b.values = [SwiftObject?](repeating: nil, count: t.args.count + t.insts.reduce(0) { $0 + max(1, Int(b.body.transformInsts[$1].resultCount)) })
        b.users = b.values
        for (k, a) in b.body.blockArgs[t.args].enumerated() {
            b.values[k] = module.addArgument(p, at: k, try value(type: a.type.bits, &b), .None, isFunctionArgument: false)
        }
        let block = p.getAs(BasicBlock.self)
        for k in t.insts {
            let x = b.body.transformInsts[k]
            guard Int(x.number) + max(1, Int(x.resultCount)) <= b.values.count else { throw SldError("wrong numbers in a transform") }
            try load(x, k < b.body.transformLocations.count ? b.body.transformLocations[k] : nil, into: block, &b)
        }
        try setUseOrders(&b, transform: i + 1)
    }

    // MARK: the order of uses

    /// Upstream prints use lists as they are; siltext keeps the ones that aren't in the
    /// usual order.
    func setUseOrders(_ b: inout SldBody, transform: Int = 0) throws(SldError) {
        for o in b.body.useOrders where Int(o.transform) == transform {
            guard Int(o.key) < b.values.count, let p = b.values[Int(o.key)] else { continue }
            // By the user's number; one that uses the value twice is there twice.
            var byUser: [SwiftObject: [UnsafeMutablePointer<NsilOperand>]] = [:], count = 0
            var u = p.getAs(NsilValueNode.self).firstUse
            while let q = u { byUser[q.pointee.user, default: []].append(q); count += 1; u = q.pointee.nextUse }
            var list: [UnsafeMutablePointer<NsilOperand>] = []
            for w in b.body.words[o.words].reversed() {
                guard let user = b.users[Int(w)], let q = byUser[user]?.popLast() else { throw SldError("the order of uses of %\(o.key) names other users") }
                list.append(q)
            }
            guard list.count == count else { throw SldError("the order of uses of %\(o.key) is incomplete") }
            for q in list { q.unlink(); q.link(to: p) }
        }
    }
}
