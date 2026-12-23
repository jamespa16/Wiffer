// Calls of what is in the module `Builtin`. SELF_HOST_ROADMAP.md SH9.
//
// After Swift's lib/SILGen/SILGenBuiltin.cpp and CallEmission::applySpecializedEmitter in
// SILGenApply.cpp (Apache License 2.0 with Runtime Library Exception; swift.org). Most
// names are a `builtin` instruction with the substituted types; the others here stand for
// instructions of their own, and some look at their arguments before they are evaluated.

extension SgnFunction {
    private var pointerType: BridgedType { BridgedType(ast.builtinType(.builtinRawPointer)) }
    private var wordType: BridgedType { BridgedType(ast.builtinType(.builtinWord)) }
    private func integerType(_ width: Int) -> BridgedType { BridgedType(ast.builtinInteger(width: width)) }
    /// The empty tuple that upstream returns.
    private func nothing() throws(SgnError) -> SgnRValue { _ = try emptyTuple(); return SgnRValue(.void, []) }

    func isBuiltin(_ d: SwlDecl) -> Bool { d.kind == .function && d.parent === sema.builtin }

    /// A pointer as the address of a value.
    private func address(_ p: Value, _ t: BridgedType, isStrict: Bool = true, isInvariant: Bool = false, alignment: UInt64 = 0) throws(SgnError) -> Value {
        try single(builder().createPointerToAddress(p.bridged, t.getAddressType(), isStrict, isInvariant, alignment))
    }
    private func pointer(_ a: Value, isProtected: Bool = false) throws(SgnError) -> Value {
        try single(builder().createAddressToPointer(a.bridged, pointerType, isProtected))
    }
    /// The value as another type of the same reference: who looked after it still does.
    private func forwarding(_ kind: NsilInstKind, _ v: SgnValue, _ t: BridgedType, _ more: [Value] = []) throws(SgnError) -> SgnValue {
        guard v.hasCleanup else { return SgnValue(try simple(kind, [v.value!] + more, t)) }
        return managed(try simple(kind, [try forward(v)] + more, t))
    }

    func callBuiltin(_ d: SwlDecl, _ subs: [SwlType], _ args: [SgnArg], _ t: SwlType, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let name = types.text(d.name)
        return try evaluation { () throws(SgnError) -> SgnRValue in
            if let v = try self.early(name, subs, args, t, want) { return v }
            return try self.late(d, name, subs, args, t, want)
        }
    }

    // MARK: Those that evaluate their arguments themselves

    private func early(_ name: String, _ subs: [SwlType], _ args: [SgnArg], _ t: SwlType, _ want: SgnWant) throws(SgnError) -> SgnRValue? {
        func node(_ i: Int) throws(SgnError) -> Int32 {
            guard i < args.count, case .node(let id) = args[i] else { throw error("internal error: an argument of Builtin.\(name) without a node") }
            return id
        }
        func plain(_ i: Int) throws(SgnError) -> Value {
            let v = try single(try emit(try node(i), .none))
            return try forward(v)
        }
        switch name {
        case "initialize":
            let to = try single(try emit(try node(1), .none))
            let a = try address(to.value!, lowered(subs[0]))
            let i = SgnAddressInit(a, .none)
            let v = try emit(try node(0), SgnWant(i))
            if !v.isInContext { try into(try plusOne(v), i) }
            return try nothing()
        case "addressof", "unprotectedAddressOf":
            let l = try lvalue(try node(0), .readWrite)
            guard l.parts.allSatisfy({ $0.isPhysical }) else { throw error("Builtin.\(name) of something that isn't in memory") }
            return SgnRValue(t, SgnValue(try pointer(try addressOf(l).value!, isProtected: name == "addressof")))
        case "addressOfBorrow", "unprotectedAddressOfBorrow":
            let id = try node(0)
            let v = isBorrowedPlace(id) ? try borrowedValue(try lvalue(stripped(id), .borrowedAddress)) : try single(try emit(id, .guaranteed))
            guard !v.hasCleanup, let a = v.value, a.bridged.getType().isAddress() else { throw error("Builtin.\(name) of something that isn't in memory") }
            return SgnRValue(t, SgnValue(try pointer(a, isProtected: name == "addressOfBorrow")))
        case "allocRawTyped":
            let size = try plain(0), alignment = try plain(1)
            return SgnRValue(t, SgnValue(try builtin(name, pointerType, [size, alignment], subs.map { formal($0) })))
        case "deallocRawTyped":
            let p = try plain(0), size = try plain(1), alignment = try plain(2)
            _ = try builtin(name, BridgedType(e.voidType), [p, size, alignment], subs.map { formal($0) })
            return try nothing()
        case "sizeof", "strideof", "alignof":
            // The type is in the substitutions.
            var x = stripped(try node(0))
            while body[x].kind == .dotSelf { x = stripped(body.child(x, 0)) }
            if body[x].kind != .typeRef { return nil }
            return SgnRValue(t, SgnValue(try builtin(name, wordType, [], subs.map { formal($0) })))
        case "convertUnownedUnsafeToGuaranteed":
            let base = try borrowed(try single(try emit(try node(0), .guaranteed)))
            var l = try lvalue(try node(1), .borrowedAddress)
            if case .ownership? = l.parts.last { l.parts.removeLast() }
            guard l.parts.allSatisfy({ $0.isPhysical }) else { throw error("Builtin.\(name) of something that isn't in memory") }
            let v = try load(try addressOf(l).value!)
            let r = try simple(.unmanagedToRefInst, [v], lowered(t))
            let lent = try single(builder().createUncheckedOwnershipConversion(r.bridged, .Guaranteed))
            return SgnRValue(t, SgnValue(try single(builder().createMarkDependence(lent.bridged, base.value!.bridged, .Escaping))))
        default: return nil
        }
    }

    // MARK: The others

    private func late(_ d: SwlDecl, _ name: String, _ subs: [SwlType], _ args: [SgnArg], _ t: SwlType, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        // The function with the types in it: nothing is abstract about a builtin.
        let context = sema.contextParams(of: d)
        let params = d.params.map { SwlParam(type: sema.substitute($0.type, context, subs), flags: $0.flags) }
        let k = e.constant(.function, d)
        var shape = SgnShape()
        shape.params = params
        shape.result = t
        let ft = lowered(types.function(params, t)).ast
        let c = SgnCallee(target: .constant(k), shape: shape, type: ft, substitutions: BridgedSubstitutionMap())
        let formals = subs.map { formal($0) }

        if isInstruction(name) {
            let v = try self.arguments(c, ft, nil, args, captured: [])
            for x in v where x.value == nil { throw error("internal error: an argument of Builtin.\(name) without a value") }
            return try instruction(name, subs, formals, v, t, want)
        }
        let info = ft.node.function!
        guard info.results.contains(where: { $0.convention == .Indirect }) else {
            let v = try arguments(c, ft, nil, args, captured: [])
            var operands: [Value] = []
            for (i, x) in v.enumerated() { operands.append(isConsumed(info.parameters[i].convention) ? try forward(x) : x.value!) }
            let made = try builtin(name, nsilResultType(ft, module.hasLoweredAddresses), operands, formals)
            return try rvalue(t, managed(made))
        }
        let v = try buffer(lowered(t), want) { (to) throws(SgnError) in
            let depth = self.cleanups.count
            var operands = [to]
            for (i, x) in try self.arguments(c, ft, nil, args, captured: []).enumerated() { operands.append(self.isConsumed(info.parameters[i].convention) ? try self.forward(x) : x.value!) }
            _ = try self.builtin(name, BridgedType(self.e.voidType), operands, formals)
            try self.popCleanups(to: depth)
        }
        return try rvalue(t, v)
    }

    /// Whether SILGen makes something else than a `builtin` with these operands from it.
    private func isInstruction(_ name: String) -> Bool {
        switch name {
        case "load", "loadRaw", "loadInvariant", "take", "assign", "storeRaw", "destroy", "retain", "release", "autorelease", "fixLifetime",
             "markDependence", "castToNativeObject", "unsafeCastToNativeObject", "castFromNativeObject", "bridgeToRawPointer", "bridgeFromRawPointer",
             "takeFromRawPointer", "gepRaw", "gep", "gepProjection", "unprotectedGepProjection", "getTailAddr", "beginUnpairedModifyAccess",
             "performInstantaneousReadAccess", "endUnpairedAccess", "condfail", "castReference", "reinterpretCast", "castToBridgeObject",
             "castReferenceFromBridgeObject", "castBitPatternFromBridgeObject", "classifyBridgeObject", "valueToBridgeObject", "isUnique",
             "isUnique_native", "beginCOWMutation", "beginCOWMutation_native", "endCOWMutation", "bindMemory", "rebindMemory", "projectTailElems",
             "sizeof", "strideof", "alignof", "typedAllocationID", "canBeClass", "zeroInitializer", "emplace", "makeBorrow", "dereferenceBorrow": return true
        default: break
        }
        let n = name.utf8
        return n.starts(with: "gepRaw_".utf8) || n.starts(with: "gep_".utf8) || n.starts(with: "gepProjection_".utf8) || n.starts(with: "unprotectedGepProjection_".utf8)
            || n.starts(with: "getTailAddr_".utf8) || n.starts(with: "allocWithTailElems_".utf8)
    }

    private func instruction(_ whole: String, _ subs: [SwlType], _ formals: [BridgedASTType], _ v: [SgnValue], _ t: SwlType, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        // Some have a type in their names, which the operands say as well.
        var name = whole
        for base in ["gepRaw", "gep", "gepProjection", "unprotectedGepProjection", "getTailAddr", "allocWithTailElems"] where whole.utf8.starts(with: (base + "_").utf8) { name = base }
        func operand(_ i: Int) throws(SgnError) -> Value {
            guard i < v.count, let x = v[i].value else { throw error("internal error: Builtin.\(name) with too few arguments") }
            return x
        }
        func one(_ x: Value) -> SgnRValue { SgnRValue(t, SgnValue(x)) }
        switch name {
        case "load", "loadRaw", "loadInvariant", "take":
            let a = try address(try operand(0), lowered(subs[0]), isStrict: name == "load" || name == "take", isInvariant: name == "loadInvariant", alignment: name == "loadRaw" ? 1 : 0)
            return try rvalue(t, try load(a, want, take: name == "take"))
        case "assign", "storeRaw":
            let a = try address(try operand(1), lowered(subs[0]), isStrict: name == "assign", alignment: name == "storeRaw" ? 1 : 0)
            try assign(v[0], a)
            return try nothing()
        case "destroy":
            let lt = lowered(subs[0])
            if isTrivial(lt) { return try nothing() }
            try destroy(try address(try operand(1), lt))
            return try nothing()
        case "retain", "release", "autorelease":
            try ends(name == "retain" ? .unmanagedRetainValueInst : name == "release" ? .unmanagedReleaseValueInst : .unmanagedAutoreleaseValueInst, [try operand(0)])
            return try nothing()
        case "fixLifetime":
            for i in v.indices { _ = try builder().createFixLifetime(try operand(i).bridged) }
            return try nothing()
        case "markDependence":
            return one(try single(builder().createMarkDependence(try operand(0).bridged, try operand(1).bridged, .Escaping)))
        case "castToNativeObject", "unsafeCastToNativeObject":
            return SgnRValue(t, try forwarding(.uncheckedRefCastInst, try reference(v[0], name), lowered(t)))
        case "castFromNativeObject":
            guard lowered(t).isHeapObjectReferenceType() || lowered(t).ast.isOptional() else { throw error("the result of Builtin.\(name) isn't a reference") }
            return SgnRValue(t, try forwarding(.uncheckedRefCastInst, v[0], lowered(t)))
        case "bridgeToRawPointer":
            guard isLoadable(v[0].type), !v[0].isAddress else { throw error("the argument of Builtin.\(name) isn't a reference") }
            return one(try simple(.refToRawPointerInst, [try operand(0)], pointerType))
        case "bridgeFromRawPointer", "takeFromRawPointer":
            let lt = lowered(t)
            guard isLoadable(lt) else { throw error("the result of Builtin.\(name) isn't a reference") }
            if name == "bridgeFromRawPointer" {
                // It doesn't own anything: what it says is used, not what it holds.
                let r = try simple(.rawPointerToRefInst, [try operand(0)], lt)
                return SgnRValue(t, managed(r))
            }
            let r = try single(builder().createUncheckedBitwiseCast(try operand(0).bridged, lt))
            return SgnRValue(t, managed(try single(builder().createUncheckedOwnershipConversion(r.bridged, .Owned))))
        case "gepRaw": return one(try single(builder().createIndexRawPointer(try operand(0).bridged, try operand(1).bridged)))
        case "gep", "gepProjection", "unprotectedGepProjection":
            let isProtected = name != "unprotectedGepProjection"
            let a = try address(try operand(0), lowered(subs[0]))
            let b = try single(builder().createIndexAddr(a.bridged, try operand(1).bridged, isProtected, name != "gep"))
            return one(try pointer(b, isProtected: isProtected))
        case "getTailAddr":
            let a = try address(try operand(0), lowered(subs[0]))
            return one(try pointer(try simple(.tailAddrInst, [a, try operand(1)], lowered(subs[1]).getAddressType())))
        case "beginUnpairedModifyAccess", "performInstantaneousReadAccess", "endUnpairedAccess":
            let bt = BridgedType(ast.builtinType(.builtinUnsafeValueBuffer)), fromBuiltin = UInt32(1) << UInt32(NsilBit.fromBuiltin), dynamic = UInt32(2) << 10
            if name == "endUnpairedAccess" {
                try ends(.endUnpairedAccessInst, [try address(try operand(0), bt)], fromBuiltin | dynamic)
                return try nothing()
            }
            let isRead = name == "performInstantaneousReadAccess"
            let a = try address(try operand(0), lowered(subs[0]))
            let b = isRead ? try temporary(bt) : try address(try operand(1), bt)
            try ends(.beginUnpairedAccessInst, [a, b], fromBuiltin | dynamic | (isRead ? 1 << 8 | 1 << UInt32(NsilBit.noNestedConflict) : 2 << 8))
            return try nothing()
        case "condfail":
            _ = try builder().createCondFail(try operand(0).bridged, ast.string("unknown runtime failure"))
            return try nothing()
        case "castReference":
            let from = lowered(subs[0]), to = lowered(subs[1])
            if isLoadable(from) || isLoadable(to), canRefCast(v[0].type, to) { return SgnRValue(t, try forwarding(.uncheckedRefCastInst, v[0], to)) }
            let x = try forward(try plusOne(v[0]))
            var a = x
            if !x.bridged.getType().isAddress() {
                a = try temporary(x.bridged.getType())
                try store(x, a)
            }
            let b = try temporary(to)
            var s = NsilInstSpec(.uncheckedRefCastAddrInst)
            s.operands = [a, b]; s.formalTypes = formals
            try add(s)
            if !isLoadable(to) { return SgnRValue(t, isTrivial(to) ? SgnValue(b) : SgnValue(b, push(.destroy(b)))) }
            return SgnRValue(t, managed(try load(b, take: true)))
        case "reinterpretCast":
            let from = lowered(subs[0]), to = lowered(subs[1])
            guard isLoadable(from), isLoadable(to) else {
                let a = try materialize(try plusOne(v[0]))
                let b = try single(builder().createUncheckedAddrCast(a.value!.bridged, to.getAddressType()))
                if isLoadable(to) { return try rvalue(t, managed(try load(b))) }
                if isTrivial(to) { return try rvalue(t, SgnValue(b)) }
                return try rvalue(t, try buffer(to, want) { (x) throws(SgnError) in try self.copyAddr(b, x, take: false, initialize: true) })
            }
            // createUncheckedBitCast
            if isTrivial(to) { return try rvalue(t, SgnValue(try single(builder().createUncheckedTrivialBitCast(try operand(0).bridged, to)))) }
            if canRefCast(v[0].type, to) { return SgnRValue(t, try forwarding(.uncheckedRefCastInst, v[0], to)) }
            return try rvalue(t, managed(try copy(try single(builder().createUncheckedBitwiseCast(try operand(0).bridged, to)))))
        case "castToBridgeObject":
            return SgnRValue(t, try forwarding(.refToBridgeObjectInst, try reference(v[0], name), lowered(t), [try operand(1)]))
        case "castReferenceFromBridgeObject":
            guard lowered(t).isHeapObjectReferenceType() || lowered(t).ast.isOptional() else { throw error("the result of Builtin.\(name) isn't a reference") }
            return SgnRValue(t, try forwarding(.bridgeObjectToRefInst, v[0], lowered(t)))
        case "castBitPatternFromBridgeObject": return one(try simple(.bridgeObjectToWordInst, [try operand(0)], wordType))
        case "classifyBridgeObject": return try rvalue(t, SgnValue(try simple(.classifyBridgeObjectInst, [try operand(0)], lowered(t))))
        case "valueToBridgeObject": return SgnRValue(t, SgnValue(try simple(.valueToBridgeObjectInst, [try operand(0)], lowered(t))))
        case "isUnique": return one(try simple(.isUniqueInst, [try operand(0)], integerType(1)))
        case "isUnique_native":
            let a = try single(builder().createUncheckedAddrCast(try operand(0).bridged, BridgedType(ast.builtinType(.builtinNativeObject)).getAddressType()))
            return one(try simple(.isUniqueInst, [a], integerType(1)))
        case "beginCOWMutation", "beginCOWMutation_native":
            let a = try operand(0), r = try load(a, take: true)
            var s = NsilInstSpec(.beginCOWMutationInst)
            s.operands = [r]; s.types = [integerType(1), r.bridged.getType()]
            if name == "beginCOWMutation_native" { s.flags = 1 << UInt32(NsilBit.keepUnique) }
            let made = Array(try add(s).results)
            guard made.count == 2 else { throw error("internal error: begin_cow_mutation without two results") }
            try store(made[1], a)
            return one(made[0])
        case "endCOWMutation":
            let a = try operand(0), r = try load(a, take: true)
            try store(try single(builder().createEndCOWMutation(r.bridged, false)), a)
            return try nothing()
        case "bindMemory":
            var s = NsilInstSpec(.bindMemoryInst)
            s.operands = [try operand(0), try operand(1)]; s.types = [wordType]; s.loweredTypes = [lowered(subs[0]).getAddressType()]
            return one(try value(s))
        case "rebindMemory": return one(try simple(.rebindMemoryInst, [try operand(0), try operand(1)], wordType))
        case "projectTailElems":
            let r = try borrowed(v[0])
            return one(try pointer(try simple(.refTailAddrInst, [r.value!], lowered(subs[1]).getAddressType())))
        case "allocWithTailElems":
            let m = try operand(0)
            var s = NsilInstSpec(m is MetatypeInst ? .allocRefInst : .allocRefDynamicInst)
            s.types = [lowered(subs[0])]
            s.loweredTypes = subs.dropFirst().map { lowered($0) }
            for i in s.loweredTypes.indices { s.operands.append(try operand(i * 2 + 1)) }
            if s.kind == .allocRefDynamicInst { s.operands.append(m) }
            return SgnRValue(t, managed(try value(s)))
        case "sizeof", "strideof", "alignof": return one(try builtin(name, wordType, [], formals))
        case "typedAllocationID": return one(try builtin(name, integerType(64), [], formals))
        case "canBeClass":
            switch formals[0].canBeClass() {
            case .IsNot: return one(try integerLiteral(ast.builtinInteger(width: 8), 0))
            case .Is: return one(try integerLiteral(ast.builtinInteger(width: 8), 1))
            case .CanBe: return one(try builtin(name, integerType(8), [try operand(0)], formals))
            }
        case "zeroInitializer":
            let lt = lowered(t)
            if isLoadable(lt) { return try rvalue(t, managed(try builtin(name, lt, []))) }
            return try rvalue(t, try buffer(lt, want) { (a) throws(SgnError) in _ = try self.builtin(name, BridgedType(self.e.voidType), [a]) })
        case "emplace": return try rvalue(t, try emplace(v, t, want))
        default: throw unsupported("Builtin.\(name)")
        }
    }

    /// SILType::canRefCast
    private func canRefCast(_ from: BridgedType, _ to: BridgedType) -> Bool {
        func inside(_ t: BridgedType) -> BridgedType { t.ast.isOptional() ? t.getObjectType().getEnumCasePayload(someIndex, fb) : t.getObjectType() }
        return inside(from).isHeapObjectReferenceType() && inside(to).isHeapObjectReferenceType()
    }

    /// The object itself, without what it is known to conform to.
    private func reference(_ v: SgnValue, _ name: String) throws(SgnError) -> SgnValue {
        if v.type.ast.isClassExistential() { throw unsupported("Builtin.\(name) of an existential") }
        guard v.type.isHeapObjectReferenceType() else { throw error("the argument of Builtin.\(name) isn't an object") }
        return v
    }

    /// `emplace { pointer in ... }`: the closure fills the memory of the result.
    private func emplace(_ v: [SgnValue], _ t: SwlType, _ want: SgnWant) throws(SgnError) -> SgnValue {
        guard let f = v.first?.value, let info = f.bridged.getType().ast.node.function else { throw error("internal error: Builtin.emplace without a function") }
        let lt = lowered(t)
        // The memory is asked for before the closure runs.
        var own: SgnAddressInit?
        let to: Value
        if let i = want.initialization, let a = try i.address(self, of: lt) { to = a } else {
            own = try temporaryInit(lt)
            to = own!.to
        }
        _ = try builtin("prepareInitialization", BridgedType(e.voidType), [to])
        let p = try pointer(to, isProtected: true)
        if info.errorResult != nil {
            let normal = makeBlock(), failure = makeBlock()
            var operands = [f]
            if info.errorResult!.convention == .Indirect {
                guard let a = throwAddress else { throw unsupported("Builtin.emplace in a function that doesn't throw the same way") }
                operands.append(a)
            }
            var s = NsilInstSpec(.tryApplyInst)
            s.operands = operands + [p]; s.successors = [normal, failure]
            try add(s)
            block = failure
            try ends(.endLifetimeInst, [to])
            guard let d = throwDest else { throw error("internal error: an error without a place") }
            try branchThroughCleanups(d, [], isUnwind: true)
            block = normal
            _ = argument(normal, BridgedType(e.voidType))
        } else {
            var s = NsilInstSpec(.applyInst)
            s.operands = [f, p]; s.types = [BridgedType(e.voidType)]
            _ = try value(s)
        }
        if let own {
            try own.finish(self)
            return isLoadable(lt) ? managed(try load(try forward(own.managed), take: true)) : own.managed
        }
        try want.initialization!.finish(self)
        return .inContext
    }
}
