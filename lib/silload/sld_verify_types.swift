// The verifier's third step: that the types of operands, results, arguments and what an
// instruction refers to fit each other. The numbers of operands and targets do by now.

extension SldVerifier {
    func types() {
        entryTypes()
        forEachBlock { k, _ in forEachInst(k) { _, n in if !isFull { check(BridgedInstruction(SwiftObject(n)), n) } } }
    }

    /// The entry block has the arguments of the function's type.
    private func entryTypes() {
        let info = fn.nsilType.node.function!, arguments = nsilBlock(blocks[0]).nsilArguments
        if info.hasSelf && info.parameters.isEmpty { return report("a method without parameters") }
        let want = nsilArgumentTypes(f.nsilTypeInEnvironment().getRawType(), loweredAddresses)
        if want.count != arguments.count { return report("the entry block has \(arguments.count) arguments, the function's type \(want.count)") }
        for (i, a) in arguments.enumerated() {
            let v = a.getAs(NsilValueNode.self)
            if v.nsilValueType != want[i] { report(argument: i, of: 0, "its type is \(nsilDescribe(v.nsilValueType)), not \(nsilDescribe(want[i]))"); continue }
            if !isOSSA || (f.hasOwnershipForTrivialValues() && ast.properties(of: want[i].ast).contains(.trivial)) { continue }
            let ownership = BridgedValueOwnership_init(f, want[i], f.nsilArgumentConvention(i)!)
            if v.storedOwnership != ownership { report(argument: i, of: 0, "it is \(sldName(v.storedOwnership)), but \(sldName(ownership)) by the function's type") }
        }
    }

    private func same(_ a: BridgedType, _ b: BridgedType, _ what: @autoclosure () -> String) {
        // `@dynamic_self C` is a C.
        func isSelf(_ x: BridgedType, _ y: BridgedType) -> Bool { x.ast.node.kind == .dynamicSelf && x.isAddress() == y.isAddress() && x.ast.node.children[0].type == y.ast.type }
        if a.isNull() || b.isNull() { return report("\(what()) has no type") }
        if a != b && !isSelf(a, b) && !isSelf(b, a) { report("\(what()) is \(nsilDescribe(a)), not \(nsilDescribe(b))") }
    }
    private func need(_ ok: Bool, _ message: @autoclosure () -> String) { if !ok { report(message()) } }

    /// The types of a successor's arguments.
    private func target(_ n: NsilInstNode, _ i: Int) -> [BridgedType] {
        nsilBlock(n.extra!.successors![i].target!).nsilArguments.map { $0.getAs(NsilValueNode.self).nsilValueType }
    }

    private func arguments(_ n: NsilInstNode, _ i: Int, _ want: [BridgedType], _ what: String) {
        let have = target(n, i)
        if have.count != want.count { return report("\(what) has \(have.count) arguments instead of \(want.count)") }
        for (a, b) in zip(have, want) { same(a, b, "the argument of \(what)") }
    }

    private func isReference(_ t: BridgedType) -> Bool { !t.isAddress() && t.ast.node.kind != .unownedStorage && BridgedType(unwrapped(t)).isReferenceCounted(f) }
    private func instance(_ t: BridgedType) -> BridgedASTType? {
        t.ast.isMetatypeType() || t.ast.isExistentialMetatypeType() ? t.ast.getInstanceTypeOfMetatype() : nil
    }
    private func function(_ t: BridgedType) -> NsilFunctionInfo? { t.isAddress() || !t.ast.isLoweredFunction() ? nil : t.ast.node.function }

    private func check(_ i: BridgedInstruction, _ n: NsilInstNode) {
        let count = Int(n.numOperands - n.numTypeDependent), result = n.nsilValueType
        func operand(_ k: Int) -> BridgedType { n.nsilOperands![k].value!.getAs(NsilValueNode.self).nsilValueType }
        func value(_ k: Int) -> SwiftObject { n.nsilOperands![k].value! }
        /// The instruction that makes operand `k`, if it's one with a single result.
        func maker(_ k: Int) -> NsilInstNode? { let v = value(k).getAs(NsilValueNode.self); return v.nodeKind == .singleValueInstruction ? nsilInst(value(k)) : nil }
        func isUndef(_ k: Int) -> Bool { value(k).getAs(NsilValueNode.self).nodeKind == .undef }
        func address(_ k: Int = 0) { need(operand(k).isAddress(), "operand \(k) is \(nsilDescribe(operand(k))), not an address") }
        func object(_ k: Int = 0) { need(!operand(k).isAddress(), "operand \(k) is an address: \(nsilDescribe(operand(k)))") }
        func kind(_ k: Int, _ kinds: NsilTypeKind...) { need(!operand(k).isAddress() && kinds.contains(operand(k).ast.node.kind), "operand \(k) is \(nsilDescribe(operand(k)))") }
        func integer(_ k: Int) { need(!operand(k).isAddress() && operand(k).ast.isBuiltinInteger(), "operand \(k) is \(nsilDescribe(operand(k))), not an integer") }
        func resultKind(_ kinds: NsilTypeKind...) { need(!result.isAddress() && kinds.contains(result.ast.node.kind), "the result is \(nsilDescribe(result))") }
        func resultAddress() { need(result.isAddress(), "the result is \(nsilDescribe(result)), not an address") }
        func resultObject() { need(!result.isAddress(), "the result is an address: \(nsilDescribe(result))") }
        func resultIs(_ t: BridgedType) { same(result, t, "the result") }
        func ossa(_ needed: Bool = true) { need(isOSSA == needed, needed ? "only in functions with ownership" : "not in functions with ownership") }
        func raw() { need(isRaw, "only in raw SIL") }
        func nontrivial(_ k: Int = 0) { need(!operand(k).isTrivial(f), "operand \(k) is trivial: \(nsilDescribe(operand(k)))") }
        func reference(_ k: Int = 0) { need(isReference(operand(k)), "operand \(k) is not a reference: \(nsilDescribe(operand(k)))") }
        func child(_ k: Int, _ kinds: NsilTypeKind...) -> BridgedType? {
            let t = operand(k).ast.node
            if !kinds.contains(t.kind) { report("operand \(k) is \(nsilDescribe(operand(k)))"); return nil }
            return BridgedType(t.children[0])
        }

        var returned: BridgedType { nsilResultType(f.nsilTypeInEnvironment().getRawType(), loweredAddresses) }

        switch n.nsilKind {
        // MARK: allocation
        case .allocStackInst, .baseAddrForOffsetInst: resultAddress()
        case .allocPackInst: need(result.isAddress() && result.ast.node.kind == .silPack, "the result is not the address of a pack")
        case .allocRefInst, .allocRefDynamicInst:
            // The metatype comes last.
            let tails = n.nsilKind == .allocRefInst ? count : count - 1
            if tails < count { need(instance(operand(tails)) != nil, "operand \(tails) is not a metatype") }
            need(!result.isAddress() && (n.flags[NsilBit.objc] || result.ast.getClassOrBoundClass() != nil), "the result is \(nsilDescribe(result)), not a class")
            need(tails == n.detail?.loweredTypes.count ?? 0, "\(tails) counts for \(n.detail?.loweredTypes.count ?? 0) tail-allocated types")
            for k in 0 ..< tails { integer(k) }
        case .allocBoxInst: resultKind(.box)
        case .allocExistentialBoxInst: need(!result.isAddress() && result.ast.isExistential(), "the result is \(nsilDescribe(result)), not an existential")
        case .deallocStackInst:
            var isOne = isUndef(0)
            if let m = maker(0) { isOne = m.nsilKind == .allocStackInst || (m.nsilKind == .partialApplyInst && m.flags[NsilBit.onStack]) }
            else if let (b, k) = beginApply(value(0)) { isOne = k == b.extra!.results.count - 1 && calleeKind(b) == 3 }
            need(isOne, "the operand was not allocated on the stack")
        case .deallocPackInst: need(isUndef(0) || maker(0)?.nsilKind == .allocPackInst, "the operand is not an alloc_pack")
        case .deallocStackRefInst: need(maker(0).map { ($0.nsilKind == .allocRefInst || $0.nsilKind == .allocRefDynamicInst) && $0.flags[NsilBit.onStack] } ?? false, "the operand is not an alloc_ref [stack]")
        case .deallocRefInst: need(!operand(0).isAddress() && operand(0).ast.getClassOrBoundClass() != nil, "the operand is \(nsilDescribe(operand(0))), not a class")
        case .deallocPartialRefInst:
            need(!operand(0).isAddress() && operand(0).ast.getClassOrBoundClass() != nil, "operand 0 is \(nsilDescribe(operand(0))), not a class")
            need(instance(operand(1))?.getClassOrBoundClass() != nil, "operand 1 is \(nsilDescribe(operand(1))), not the metatype of a class")
        case .deallocBoxInst:
            kind(0, .box)
            need(!n.flags[NsilBit.deadEnd] || isDeadEnd[atBlock], "[dead_end] where the function can still return")
        case .deallocExistentialBoxInst, .projectExistentialBoxInst:
            need(!operand(0).isAddress() && operand(0).ast.isExistential(), "the operand is \(nsilDescribe(operand(0))), not an existential")
            if n.nsilKind == .projectExistentialBoxInst { resultAddress() }

        // MARK: constants
        case .integerLiteralInst: need(!result.isAddress() && result.ast.isBuiltinInteger(), "the result is \(nsilDescribe(result)), not an integer")
        case .floatLiteralInst: resultKind(.builtinFloat)
        case .stringLiteralInst: resultKind(.builtinRawPointer)
        case .hasSymbolInst: resultIs(BridgedType(ast.builtinInteger(width: 1)))
        case .functionRefInst, .dynamicFunctionRefInst, .previousDynamicFunctionRefInst:
            let g = n.payloadObject!.getAs(NsilFunctionNode.self)
            need(g.nsilModule != nil && g.module === module, "a function of another module")
            resultIs(BridgedType(g.nsilType))
        case .globalAddrInst, .globalValueInst:
            let g = n.payloadObject!.getAs(NsilGlobalNode.self)
            // Its type is in no function's context.
            let t = f.mapTypeIntoEnvironment(g.nsilType)
            resultIs(n.nsilKind == .globalAddrInst ? t.getAddressType() : t.getObjectType())

        // MARK: addresses
        case .indexAddrInst, .tailAddrInst:
            address(); integer(1)
            if n.nsilKind == .indexAddrInst { resultIs(operand(0)) } else { resultAddress() }
        case .indexRawPointerInst: kind(0, .builtinRawPointer); integer(1); resultKind(.builtinRawPointer)
        case .addressToPointerInst: address(); resultKind(.builtinRawPointer)
        case .pointerToAddressInst: kind(0, .builtinRawPointer); resultAddress()
        case .bindMemoryInst: kind(0, .builtinRawPointer); kind(1, .builtinWord); resultKind(.builtinWord); need(n.detail?.loweredTypes.count == 1, "no type to bind the memory to")
        case .rebindMemoryInst: kind(0, .builtinRawPointer); kind(1, .builtinWord); resultKind(.builtinWord)
        case .beginAccessInst:
            address(); resultIs(operand(0))
            access(n)
            need(isRaw || n.flags[NsilBit.enforcement] != 0, "[unknown] access outside raw SIL")
        case .beginUnpairedAccessInst: address(0); need(operand(1).ast.node.kind == .builtinUnsafeValueBuffer && operand(1).isAddress(), "operand 1 is \(nsilDescribe(operand(1)))"); access(n)
        case .endUnpairedAccessInst: need(operand(0).ast.node.kind == .builtinUnsafeValueBuffer && operand(0).isAddress(), "operand 0 is \(nsilDescribe(operand(0)))")
        case .endAccessInst:
            guard let b = maker(0), b.nsilKind == .beginAccessInst else { return report("the operand is not a begin_access") }
            // init and deinit
            need(!n.flags[NsilBit.aborting] || b.flags[NsilBit.accessKind] == 0 || b.flags[NsilBit.accessKind] == 3, "[abort] of an access that is not [init] or [deinit]")

        // MARK: memory
        case .loadInst:
            address(); resultIs(operand(0).getObjectType())
            need(operand(0).isLoadable(f) || !loweredAddresses, "a value of type \(nsilDescribe(operand(0).ast)) can't be loaded")
            qualified(n.flags[NsilBit.ownership], operand(0), isStore: false)
        case .storeInst:
            object(0); address(1); same(operand(1).getObjectType(), operand(0), "the destination")
            need(operand(0).isLoadable(f) || !loweredAddresses, "a value of type \(nsilDescribe(operand(0).ast)) can't be stored")
            let q = n.flags[NsilBit.ownership]
            // [trivial] depends on the value's ownership: a later step.
            if q != 3 || !isOSSA { qualified(q, operand(0), isStore: true) }
        case .loadBorrowInst:
            ossa(); address(); resultIs(operand(0).getObjectType())
            need(operand(0).isLoadable(f) || !loweredAddresses, "a value of type \(nsilDescribe(operand(0).ast)) can't be loaded")
        case .storeBorrowInst:
            object(0); address(1); same(operand(1).getObjectType(), operand(0), "the destination"); resultIs(operand(1))
            var d = maker(1)
            if d?.nsilKind == .markUnresolvedNonCopyableValueInst, let p = d?.nsilOperands![0].value, p.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction { d = nsilInst(p) }
            need(d?.nsilKind == .allocStackInst, "the destination is not an alloc_stack")
        case .assignInst: raw(); object(0); address(1); same(operand(1).getObjectType(), operand(0), "the destination")
        case .assignOrInitInst: raw()
        case .copyAddrInst, .explicitCopyAddrInst, .markUnresolvedMoveAddrInst:
            address(0); address(1); same(operand(1), operand(0), "the destination")
            switch n.nsilKind {
            case .copyAddrInst: need(isRaw || n.flags[NsilBit.take] || !operand(0).isMoveOnly(), "a noncopyable value is copied")
            case .markUnresolvedMoveAddrInst: ossa(); raw()
            default: ossa()
            }
        case .destroyAddrInst: address()
        case .loadWeakInst, .loadUnownedInst:
            address()
            if let t = child(0, n.nsilKind == .loadWeakInst ? .weakStorage : .unownedStorage) { resultIs(t) }
        case .storeWeakInst, .storeUnownedInst:
            object(0); address(1)
            if let t = child(1, n.nsilKind == .storeWeakInst ? .weakStorage : .unownedStorage) { same(operand(0), t, "operand 0") }
        case .markUninitializedInst:
            raw(); resultIs(operand(0))
            let t = operand(0)
            need(t.isAddress() || t.ast.getClassOrBoundClass() != nil || t.ast.node.kind == .box, "the operand is \(nsilDescribe(t)), not an address, a class or a box")
        case .markFunctionEscapeInst: raw(); for k in 0 ..< count { address(k) }
        case .projectBoxInst:
            let t = operand(0).ast.node
            guard !operand(0).isAddress(), t.kind == .box else { return report("the operand is \(nsilDescribe(operand(0))), not a box") }
            guard n.small >= 0, Int(n.small) < t.b else { return report("the box has \(t.b) fields, not \(Int(n.small) + 1)") }
            resultIs(BridgedType.getBoxFieldType(operand(0).getCanType(), Int(n.small), f).getAddressType())
        case .allocGlobalInst, .debugValueInst, .debugStepInst, .fixLifetimeInst, .specifyTestInst, .ignoredUseInst, .extendLifetimeInst: break
        case .tupleAddrConstructorInst:
            address(0)
            var leaves: [BridgedType] = [], work = [operand(0)]
            while let t = work.popLast() {
                if t.ast.isTuple() { for k in (0 ..< t.getNumTupleElements()).reversed() { work.append(t.getTupleElementType(k)) } } else { leaves.append(t.getObjectType()) }
                if leaves.count > count { break }
            }
            guard leaves.count == count - 1 else { return report("\(count - 1) values for a tuple with \(leaves.count) leaves") }
            for (k, t) in leaves.enumerated() { same(operand(k + 1).getObjectType(), t, "operand \(k + 1)") }

        // MARK: ownership
        case .copyValueInst, .explicitCopyValueInst:
            object(); nontrivial(); resultIs(operand(0))
            if loweredAddresses || n.nsilKind == .explicitCopyValueInst { ossa() }
            need(isRaw || n.nsilKind == .explicitCopyValueInst || !operand(0).isMoveOnly(), "a noncopyable value is copied")
        case .moveValueInst: object(); ossa(); resultIs(operand(0))
        case .dropDeinitInst: resultIs(operand(0))
        case .beginBorrowInst: object(); ossa(); resultIs(operand(0))
        case .borrowedFromInst:
            ossa(); resultIs(operand(0))
            // The vendored verifier relies on it.
            let v = value(0).getAs(NsilValueNode.self)
            guard v.nodeKind == .argument, let b = value(0).getAs(NsilOwnedValueNode.self).owner, isPhi(b) else { return report("the borrowed value is not a phi") }
        case .uncheckedOwnershipConversionInst, .uncheckedOwnershipInst: resultIs(operand(0)); ossa()
        case .endBorrowInst: ossa(); need(!operand(0).isAddress() || maker(0)?.nsilKind == .storeBorrowInst || isUndef(0), "the operand is an address and not a store_borrow")
        case .destroyValueInst:
            object()
            need(!operand(0).isTrivial(f) || isFromVarDecl(value(0)), "the operand is trivial: \(nsilDescribe(operand(0)))")
            if loweredAddresses { ossa() }
            need(!n.flags[NsilBit.deadEnd] || isDeadEnd[atBlock], "[dead_end] where the function can still return")
        case .endLifetimeInst: nontrivial(); if loweredAddresses { ossa() }
        case .strongRetainInst, .strongReleaseInst: reference(); ossa(false)
        case .retainValueInst, .releaseValueInst: object(); ossa(false)
        case .retainValueAddrInst, .releaseValueAddrInst: address(); ossa(false)
        case .autoreleaseValueInst, .unmanagedRetainValueInst, .unmanagedReleaseValueInst, .unmanagedAutoreleaseValueInst: object()
        case .beginDeallocRefInst:
            reference(0); resultIs(operand(0))
            need(maker(1).map { $0.nsilKind == .allocRefInst || $0.nsilKind == .allocRefDynamicInst } ?? false, "operand 1 is not an alloc_ref")
        case .endInitLetRefInst: reference(); resultIs(operand(0))
        case .endCOWMutationInst, .markUnresolvedNonCopyableValueInst, .markUnresolvedReferenceBindingInst: resultIs(operand(0))
        case .beginCOWMutationInst:
            object()
            let r = n.extra!.results.map { $0.getAs(NsilValueNode.self).nsilValueType }
            guard r.count == 2 else { return report("\(r.count) results instead of 2") }
            same(r[0], BridgedType(ast.builtinInteger(width: 1)), "result 0"); same(r[1], operand(0), "result 1")
        case .markDependenceInst: resultIs(operand(0))
        case .isUniqueInst: address(); resultIs(BridgedType(ast.builtinInteger(width: 1)))
        case .destroyNotEscapedClosureInst: object(); resultIs(BridgedType(ast.builtinInteger(width: 1)))
        case .copyableToMoveOnlyWrapperValueInst, .copyableToMoveOnlyWrapperAddrInst: resultIs(BridgedType(ast.moveOnlyWrapped(operand(0).ast), isAddress: operand(0).isAddress()))
        case .moveOnlyWrapperToCopyableValueInst, .moveOnlyWrapperToCopyableAddrInst:
            if let t = child(0, .moveOnlyWrapped) { resultIs(operand(0).isAddress() ? t.getAddressType() : t) }
        case .refToUnownedInst, .refToUnmanagedInst:
            object()
            let r = result.ast.node
            guard !result.isAddress(), r.kind == (n.nsilKind == .refToUnownedInst ? .unownedStorage : .unmanagedStorage) else { return report("the result is \(nsilDescribe(result))") }
            same(operand(0), BridgedType(r.children[0]), "the operand")
        case .unownedToRefInst, .strongCopyUnownedValueInst: object(); if let t = child(0, .unownedStorage) { resultIs(t) }
        case .unmanagedToRefInst, .strongCopyUnmanagedValueInst: object(); if let t = child(0, .unmanagedStorage) { resultIs(t) }
        case .strongRetainUnownedInst, .unownedRetainInst, .unownedReleaseInst: kind(0, .unownedStorage); ossa(false)

        // MARK: aggregates
        case .tupleInst:
            guard !result.isAddress(), result.ast.isTuple() else { return report("the result is \(nsilDescribe(result)), not a tuple") }
            guard result.getNumTupleElements() == count else { return report("\(count) values for \(result.getNumTupleElements()) elements") }
            for k in 0 ..< count { same(operand(k), result.getTupleElementType(k), "element \(k)") }
        case .tupleExtractInst, .tupleElementAddrInst:
            let t = operand(0)
            guard isTuple(t) else { return report("the operand is \(nsilDescribe(t)), not a tuple") }
            if n.nsilKind == .tupleExtractInst { object() } else { address() }
            guard n.small >= 0, Int(n.small) < t.getNumTupleElements() else { return report("\(nsilDescribe(t)) has no element \(n.small)") }
            resultIs(t.getTupleElementType(Int(n.small)))
        case .destructureTupleInst, .destructureStructInst:
            object()
            let t = operand(0), isTuple = n.nsilKind == .destructureTupleInst
            guard isTuple ? self.isTuple(t) : isStruct(t) else { return report("the operand is \(nsilDescribe(t)), not a \(isTuple ? "tuple" : "struct")") }
            let want = isTuple ? (0 ..< t.getNumTupleElements()).map { t.getTupleElementType($0) } : (0 ..< t.getNumNominalFields()).map { t.getFieldType($0, f, false) }
            let have = n.extra!.results.map { $0.getAs(NsilValueNode.self).nsilValueType }
            guard have.count == want.count else { return report("\(have.count) results for \(want.count) \(isTuple ? "elements" : "fields")") }
            for (k, (a, b)) in zip(have, want).enumerated() { same(a, b, "result \(k)") }
        case .structInst:
            guard !result.isAddress(), isStruct(result) else { return report("the result is \(nsilDescribe(result)), not a struct") }
            guard result.getNumNominalFields() == count else { return report("\(count) values for the \(result.getNumNominalFields()) fields of \(nsilDescribe(result))") }
            for k in 0 ..< count { same(operand(k), result.getFieldType(k, f, false), "field \(k)") }
        case .structExtractInst, .structElementAddrInst:
            let t = operand(0)
            guard isStruct(t) else { return report("the operand is \(nsilDescribe(t)), not a struct") }
            if n.nsilKind == .structExtractInst { object() } else { address() }
            guard n.small >= 0, Int(n.small) < t.getNumNominalFields() else { return report("\(nsilDescribe(t)) has no field \(n.small)") }
            resultIs(t.getFieldType(Int(n.small), f, false))
        case .refElementAddrInst:
            reference()
            let t = operand(0)
            guard isClass(t) else { return report("the operand is \(nsilDescribe(t)), not a class") }
            guard n.small >= 0, Int(n.small) < t.getNumNominalFields() else { return report("\(nsilDescribe(t)) has no field \(n.small)") }
            resultIs(t.getFieldType(Int(n.small), f, false))
        case .refTailAddrInst: reference(); need(isClass(operand(0)), "the operand is \(nsilDescribe(operand(0))), not a class"); resultAddress()
        case .objectInst: need(!result.isAddress() && isClass(result), "the result is \(nsilDescribe(result)), not a class")
        case .vectorInst: for k in 0 ..< count { same(operand(k).getObjectType(), result.getObjectType(), "operand \(k)") }
        case .vectorBaseAddrInst: address(); resultAddress()

        // MARK: enums
        case .enumInst:
            guard let p = payload(result, Int(n.small)) else { return report("\(nsilDescribe(result)) has no case \(n.small)") }
            resultObject()
            if p.isNull() { need(count == 0, "a payload for a case without one") } else if count == 0 { report("no payload") } else { same(operand(0), p, "the payload") }
        case .uncheckedEnumDataInst, .initEnumDataAddrInst, .uncheckedTakeEnumDataAddrInst, .uncheckedBorrowEnumDataAddrInst, .uncheckedInPlaceEnumDataAddrInst:
            if n.nsilKind == .uncheckedEnumDataInst { object() } else { address() }
            guard let p = payload(operand(0), Int(n.small)) else { return report("\(nsilDescribe(operand(0))) has no case \(n.small)") }
            if p.isNull() { report("case \(n.small) has no payload") } else { resultIs(p) }
        case .injectEnumAddrInst: address(); need(payload(operand(0), Int(n.small)) != nil, "\(nsilDescribe(operand(0))) has no case \(n.small)")
        case .selectEnumInst, .selectEnumAddrInst:
            if n.nsilKind == .selectEnumInst { object() } else { address() }
            resultObject()
            if cases(n, operand(0)) { for k in 1 ..< count { same(operand(k), result, "value \(k - 1)") } }
            if n.nsilKind == .selectEnumInst { need(result.isTrivial(f), "the result is not trivial: \(nsilDescribe(result))") }

        // MARK: existentials
        case .initExistentialAddrInst, .initExistentialRefInst, .initExistentialValueInst:
            let isAddress = n.nsilKind == .initExistentialAddrInst, e = isAddress ? operand(0) : result
            if isAddress { address() } else { object(); resultObject() }
            guard e.ast.isExistential() else { return report("\(nsilDescribe(e)) is not an existential") }
            let concrete = BridgedType(ast.lower(n.detail!.types[0], opaquePattern: true), isAddress: isAddress)
            same(isAddress ? result : operand(0), concrete, "what is put in")
            if n.nsilKind == .initExistentialRefInst { need(e.ast.isClassExistential(), "\(nsilDescribe(e)) is not for classes only"); reference() }
        case .deinitExistentialAddrInst, .deinitExistentialValueInst:
            if n.nsilKind == .deinitExistentialAddrInst { address() } else { object() }
            need(operand(0).ast.isExistential(), "the operand is \(nsilDescribe(operand(0))), not an existential")
        case .openExistentialAddrInst, .openExistentialRefInst, .openExistentialBoxInst, .openExistentialBoxValueInst, .openExistentialValueInst, .openCOMExistentialInst:
            if n.nsilKind == .openExistentialAddrInst { address() } else { object() }
            need(unwrapped(operand(0)).isExistential(), "the operand is \(nsilDescribe(operand(0))), not an existential")
            if n.nsilKind == .openExistentialRefInst { need(operand(0).ast.isClassExistential(), "\(nsilDescribe(operand(0))) is not for classes only") }
            need(result.isAddress() == (n.nsilKind == .openExistentialAddrInst || n.nsilKind == .openExistentialBoxInst), "the result is \(nsilDescribe(result))")
            need(result.ast.node.kind == .archetype && result.ast.hasLocalArchetype(), "the result is \(nsilDescribe(result)), not an opened type")
            opener(n)
        case .openExistentialMetatypeInst:
            need(!operand(0).isAddress() && operand(0).ast.isExistentialMetatypeType(), "the operand is \(nsilDescribe(operand(0))), not an existential metatype")
            need(instance(result)?.hasLocalArchetype() == true, "the result is \(nsilDescribe(result)), not the metatype of an opened type")
            opener(n)
        case .initExistentialMetatypeInst:
            need(instance(operand(0)) != nil && !operand(0).isAddress(), "the operand is \(nsilDescribe(operand(0))), not a metatype")
            resultKind(.existentialMetatype)

        // MARK: metatypes
        case .metatypeInst: resultKind(.metatype); need(result.ast.node.a != 0, "a metatype without a representation")
        case .valueMetatypeInst:
            resultKind(.metatype); need(result.ast.node.a != 0, "a metatype without a representation")
        case .existentialMetatypeInst: need(unwrapped(operand(0)).isExistential() || operand(0).ast.isExistentialMetatypeType(), "the operand is \(nsilDescribe(operand(0))), not an existential"); resultKind(.existentialMetatype)
        case .thickToObjCMetatypeInst, .objCToThickMetatypeInst:
            guard let a = instance(operand(0)), let b = instance(result) else { return report("not metatypes") }
            need(a.type == b.type && operand(0).ast.node.kind == result.ast.node.kind, "\(nsilDescribe(operand(0))) can't become \(nsilDescribe(result))")

        // MARK: casts
        case .upcastInst: upcast(operand(0), result)
        case .uncheckedRefCastInst: object(); resultObject()
        case .uncheckedAddrCastInst: address(); resultAddress(); need(operand(0).ast.node.kind != .moveOnlyWrapped || result.ast.node.kind == .moveOnlyWrapped, "the cast removes @moveOnly")
        case .uncheckedTrivialBitCastInst: object(); resultObject(); need(result.isTrivial(f), "the result is not trivial: \(nsilDescribe(result))")
        case .uncheckedBitwiseCastInst: object(); resultObject()
        case .uncheckedValueCastInst: object(); resultObject(); ossa()
        case .uncheckedRefCastAddrInst, .unconditionalCheckedCastAddrInst: address(0); address(1)
        case .unconditionalCheckedCastInst: if loweredAddresses { object(); resultObject() }
        case .refToRawPointerInst: reference(); resultKind(.builtinRawPointer)
        case .rawPointerToRefInst: kind(0, .builtinRawPointer); need(isReference(result), "the result is not a reference: \(nsilDescribe(result))")
        case .refToBridgeObjectInst: reference(0); kind(1, .builtinWord); resultKind(.builtinBridgeObject)
        case .bridgeObjectToRefInst: kind(0, .builtinBridgeObject); need(isReference(result), "the result is not a reference: \(nsilDescribe(result))")
        case .bridgeObjectToWordInst: kind(0, .builtinBridgeObject); resultKind(.builtinWord)
        case .classifyBridgeObjectInst: kind(0, .builtinBridgeObject)
        case .valueToBridgeObjectInst: object(); resultKind(.builtinBridgeObject)

        // MARK: functions
        case .thinToThickFunctionInst, .convertFunctionInst, .convertEscapeToNoEscapeInst:
            guard let from = function(operand(0)), let to = function(result) else { return report("\(nsilDescribe(operand(0))) and \(nsilDescribe(result)) are not both functions") }
            convert(from, to, n.nsilKind)
        case .classMethodInst, .superMethodInst, .objCMethodInst, .objCSuperMethodInst, .comMethodInst:
            object(); resultKind(.silFunction)
        case .witnessMethodInst: resultKind(.silFunction)
        case .applyInst, .tryApplyInst, .beginApplyInst, .partialApplyInst: call(i, n, count)
        case .endApplyInst, .abortApplyInst:
            guard let (b, k) = beginApply(value(0)) else { return report("the operand is not from a begin_apply") }
            let kind = calleeKind(b)
            need(k == b.extra!.results.count - (kind == 3 ? 2 : 1), "the operand is not the token of the begin_apply")
            // What is wrong with the begin_apply is reported there.
            if n.nsilKind == .endApplyInst { if substitutions(b) == nil { resultIs(nsilResultType(BridgedInstruction(SwiftObject(b)).ApplySite_getSubstitutedCalleeType().getRawType(), loweredAddresses)) } }
            else { need(kind != 3, "abort_apply of a yield_once_2 coroutine") }
        case .condFailInst: same(operand(0), BridgedType(ast.builtinInteger(width: 1)), "the condition")
        case .hopToExecutorInst: object()
        case .functionExtractIsolationInst: need(function(operand(0))?.hasErasedIsolation == true, "the operand is \(nsilDescribe(operand(0))), not an @isolated(any) function")

        // MARK: terminators
        case .branchInst:
            let want = target(n, 0)
            guard want.count == count else { return report("\(count) values for the \(want.count) arguments of the target") }
            for k in 0 ..< count { same(operand(k), want[k], "value \(k)") }
        case .condBranchInst:
            same(operand(0), BridgedType(ast.builtinInteger(width: 1)), "the condition")
            arguments(n, 0, [], "the true block"); arguments(n, 1, [], "the false block")
        case .switchValueInst:
            integer(0)
            var seen: Set<SwiftObject> = []
            for k in 1 ..< count { same(operand(k), operand(0), "case \(k - 1)"); need(seen.insert(value(k)).inserted, "case \(k - 1) is there twice") }
            for k in 0 ..< n.extra!.numSuccessors { arguments(n, k, [], "target \(k)") }
        case .switchEnumInst, .switchEnumAddrInst: switchEnum(n, operand(0))
        case .checkedCastBranchInst:
            // The cast value goes to the first target, the unchanged one to the second.
            if loweredAddresses { object() }
            let a = target(n, 0), b = target(n, 1)
            need(a.count == 1, "the success block has \(a.count) arguments instead of 1")
            if let t = n.detail!.loweredTypes.first, let x = a.first, loweredAddresses { same(x, t.getObjectType(), "the argument of the success block") }
            if isOSSA { arguments(n, 1, [operand(0)], "the failure block") } else { need(b.count <= 1, "the failure block has \(b.count) arguments"); if let x = b.first { same(x, operand(0), "the argument of the failure block") } }
        case .checkedCastAddrBranchInst:
            address(0); if count > 1 { address(1); same(operand(1), n.detail!.loweredTypes[0].getAddressType(), "the destination") }
            // test_only
            need((count == 1) == (n.flags[NsilBit.consumption] == 4), "the destination doesn't fit the kind of consumption")
            arguments(n, 0, [], "the success block"); arguments(n, 1, [], "the failure block")
        case .dynamicMethodBranchInst: need(target(n, 0).count == 1, "the first target needs one argument"); arguments(n, 1, [], "the second target")
        case .returnInst: same(operand(0), returned, "what is returned")
        case .returnBorrowInst: same(operand(0), returned, "what is returned"); ossa()
        case .throwInst:
            let t = f.nsilTypeInEnvironment().node.function!
            guard let e = t.errorResult, let want = error(t) else { return report(t.errorResult == nil ? "the function doesn't throw" : "the function's error is indirect") }
            _ = e
            same(operand(0), want, "what is thrown")
        case .throwAddrInst: need(fn.nsilType.node.function!.errorResult?.convention == .Indirect, "the function has no indirect error")
        case .unwindInst: need(fn.nsilType.node.function!.coroutineKind != 0, "the function is not a coroutine")
        case .yieldInst:
            let t = f.nsilTypeInEnvironment().node.function!
            need(t.coroutineKind != 0, "the function is not a coroutine")
            guard t.yields.count == count else { return report("\(count) values instead of the \(t.yields.count) of the function's type") }
            for (k, y) in t.yields.enumerated() {
                same(operand(k), BridgedType(y.type.getRawType().substLowered(t.patternSubstitutions), isAddress: nsilIsIndirect(y.convention, loweredAddresses)), "value \(k)")
            }
            arguments(n, 0, [], "the resume block"); arguments(n, 1, [], "the unwind block")
        default: break
        }
    }

    // MARK: parts

    private func unwrapped(_ t: BridgedType) -> BridgedASTType { t.ast.node.kind == .moveOnlyWrapped ? t.ast.node.children[0] : t.ast }
    private func isTuple(_ t: BridgedType) -> Bool { unwrapped(t).isTuple() }
    private func isStruct(_ t: BridgedType) -> Bool { nominal(t) is StructDecl }
    private func isClass(_ t: BridgedType) -> Bool { nominal(t) is ClassDecl }
    private func nominal(_ t: BridgedType) -> Decl? {
        var n = t.ast.node
        if n.kind == .moveOnlyWrapped { n = n.children[0].node }
        return n.kind == .nominal ? n.decl.decl : nil
    }
    /// Every predecessor ends with `br`.
    private func isPhi(_ b: SwiftObject) -> Bool {
        guard let k = number[b], !predecessors[k].isEmpty else { return false }
        return predecessors[k].allSatisfy { nsilInst(nsilBlock(blocks[$0]).last!).nsilKind == .branchInst }
    }
    private func isFromVarDecl(_ v: SwiftObject) -> Bool {
        let n = v.getAs(NsilValueNode.self)
        return n.nodeKind == .singleValueInstruction && (n.nsilKind == .beginBorrowInst || n.nsilKind == .moveValueInst) && n.flags[NsilBit.fromVarDecl]
    }

    /// The begin_apply that a value is a result of, and the index.
    func beginApply(_ v: SwiftObject) -> (NsilInstNode, Int)? {
        guard v.getAs(NsilValueNode.self).nodeKind == .multiValueResult, case let r = v.getAs(NsilOwnedValueNode.self), nsilInst(r.owner!).nsilKind == .beginApplyInst else { return nil }
        return (nsilInst(r.owner!), r.nsilIndex)
    }
    /// 1: yield_once, 3: yield_once_2, whose memory the callee allocates.
    func calleeKind(_ n: NsilInstNode) -> UInt8 { n.nsilOperands![0].value!.getAs(NsilValueNode.self).nsilValueType.ast.node.function?.coroutineKind ?? 0 }

    /// 0: none, 1: take or init, 2: copy or assign, 3: trivial.
    private func qualified(_ q: Int, _ t: BridgedType, isStore: Bool) {
        if q == 0 { return need(!isOSSA, "no ownership qualifier in a function with ownership") }
        if !isOSSA { return report("an ownership qualifier in a function without ownership") }
        if q == 3 { need(t.isTrivial(f), "[trivial] for \(nsilDescribe(t))") } else { need(!t.isTrivial(f), "[\(isStore ? q == 1 ? "init" : "assign" : q == 1 ? "take" : "copy")] for the trivial type \(nsilDescribe(t))") }
    }

    private func access(_ n: NsilInstNode) {
        // Signed ones keep their marker until the end.
        let enforcement = n.flags[NsilBit.enforcement]
        need(n.flags[NsilBit.accessKind] != 0 || enforcement == 1 || enforcement == 4, "an [init] access that is not static")
    }

    /// The payload's type, null if the case has none; nil: no such case.
    private func payload(_ t: BridgedType, _ i: Int) -> BridgedType? {
        guard let e = nominal(t) as? EnumDecl, i >= 0, i < e.nsilCases.count else { return nil }
        return t.getEnumCasePayload(i, f)
    }

    /// The cases exist and are there once, and all of them unless there is a default.
    private func cases(_ n: NsilInstNode, _ t: BridgedType) -> Bool {
        guard let e = nominal(t) as? EnumDecl else { report("the operand is \(nsilDescribe(t)), not an enum"); return false }
        var seen: Set<Int> = []
        for i in n.detail?.indices ?? [] {
            if i < 0 || i >= e.nsilCases.count { report("\(nsilDescribe(t)) has no case \(i)"); return false }
            if !seen.insert(i).inserted { report("case \(i) is there twice"); return false }
        }
        if !n.flags[NsilBit.hasDefault] && seen.count < e.nsilCases.count { report("no default, and only \(seen.count) of \(e.nsilCases.count) cases"); return false }
        return true
    }

    private func switchEnum(_ n: NsilInstNode, _ t: BridgedType) {
        let isAddress = n.nsilKind == .switchEnumAddrInst
        need(t.isAddress() == isAddress, "the operand is \(nsilDescribe(t))")
        if !cases(n, t) { return }
        let indices = n.detail?.indices ?? []
        func check(_ k: Int, _ index: Int) {
            let p = isAddress ? BridgedType() : t.getEnumCasePayload(index, f)
            // Without ownership the payload may be ignored.
            if p.isNull() || (!isOSSA && target(n, k).isEmpty) { return arguments(n, k, [], "target \(k)") }
            // Only trivial payloads lose @moveOnly before their enum does.
            let have = target(n, k)
            if have.count == 1, p.ast.node.kind == .moveOnlyWrapped, have[0].isTrivial(f), have[0] == BridgedType(p.ast.node.children[0]) { return }
            arguments(n, k, [p], "target \(k)")
        }
        for (k, index) in indices.enumerated() { check(k, index) }
        if !n.flags[NsilBit.hasDefault] { return }
        let all = (nominal(t) as! EnumDecl).nsilCases.count, k = indices.count
        if isAddress || !isOSSA { return arguments(n, k, [], "the default target") }
        // A default for one case is like a target for it.
        if all == k + 1, let only = (0 ..< all).first(where: { !indices.contains($0) }) { return check(k, only) }
        arguments(n, k, [t], "the default target")
    }

    private func opener(_ n: NsilInstNode) {
        need(module.archetypes[n.detail!.environment!.id] == SwiftObject(n), "the opened type belongs to another instruction")
    }

    private func upcast(_ from: BridgedType, _ to: BridgedType) {
        if from == to { return report("an upcast to the same type") }
        if to.isAddress() || from.isAddress() { return report("an upcast of an address") }
        var a = from.ast, b = to.ast
        if a.isMetatypeType(), b.isMetatypeType() { a = a.getInstanceTypeOfMetatype(); b = b.getInstanceTypeOfMetatype() }
        else if a.isOptional() && b.isOptional() { a = a.node.children[0]; b = b.node.children[0] }
        if a.node.kind == .moveOnlyWrapped && b.node.kind == .moveOnlyWrapped { a = a.node.children[0]; b = b.node.children[0] }
        if a.node.kind == .dynamicSelf { a = a.node.children[0]; if a.type == b.type { return } }
        guard b.node.kind == .nominal, b.node.decl.decl is ClassDecl else { return report("\(nsilDescribe(to)) is not a class") }
        need(BridgedType(b).isExactSuperclassOf(BridgedType(a)), "\(nsilDescribe(to)) is not a superclass of \(nsilDescribe(from))")
    }

    /// What must not change when a function value becomes one of another type.
    private func convert(_ a: NsilFunctionInfo, _ b: NsilFunctionInfo, _ kind: NsilInstKind) {
        need(a.coroutineKind == b.coroutineKind && a.yields.count == b.yields.count, "another kind of coroutine")
        if kind == .thinToThickFunctionInst {
            if a.representation != .Thin || b.representation != .Thick { return report("not from a thin function to a thick one") }
            // Only what comes with the context may differ.
            let c = a.copy()
            c.representation = .Thick; c.isNoEscape = b.isNoEscape; c.executionSemantics = b.executionSemantics; c.calleeConvention = b.calleeConvention
            // An error result may come or go, as below.
            if a.errorResult == nil || b.errorResult == nil { c.errorResult = b.errorResult }
            if !c.isSame(b) { report(incompatible(c, b, ignoringEscape: true) ?? "the types differ in more than the representation") }
            return
        }
        if kind == .convertEscapeToNoEscapeInst {
            need(b.isNoEscape, "the result can escape")
            need(!a.isNoEscape, "the operand can't escape already")
        }
        if let why = incompatible(a, b, ignoringEscape: kind == .convertEscapeToNoEscapeInst) { report(why) }
    }

    /// Why a function of type `a` can't be called as one of type `b`, if it can't
    /// (SILFunctionType::isABICompatibleWith). A list instead of recursion: function types nest.
    private func incompatible(_ a: NsilFunctionInfo, _ b: NsilFunctionInfo, ignoringEscape: Bool) -> String? {
        var functions = [(a: a, b: b, place: "", ignoringEscape: ignoringEscape)]
        while let (a, b, place, ignoringEscape) = functions.popLast() {
            if a.representation != b.representation { return place + "another representation" }
            if a.isAsync != b.isAsync { return place + (b.isAsync ? "only the result is async" : "the result is not async") }
            if b.hasErasedIsolation && !a.hasErasedIsolation { return place + "only the result is @isolated(any)" }
            if a.results.count != b.results.count { return place + "\(a.results.count) results become \(b.results.count)" }
            if a.parameters.count != b.parameters.count { return place + "\(a.parameters.count) parameters become \(b.parameters.count)" }
            if !ignoringEscape && a.isNoEscape != b.isNoEscape && a.representation == .Thick { return place + (b.isNoEscape ? "only the result is @noescape" : "the result is not @noescape") }

            /// The function types within two types that are compatible otherwise, or the complaint.
            func compare(_ x: BridgedCanType, _ y: BridgedCanType, _ what: String) -> String? {
                let from = x.getRawType().substLowered(a.patternSubstitutions), to = y.getRawType().substLowered(b.patternSubstitutions)
                var pairs = [(from, to)]
                while let (x, y) = pairs.popLast() {
                    switch compatible(x, y) {
                    case .yes: break
                    case .no: return place + "\(what) is \(nsilDescribe(BridgedType(from))), which is not compatible with \(nsilDescribe(BridgedType(to)))"
                    case .ifParts(let parts): pairs += parts
                    case .ifFunctions(let f, let g): functions.append((f, g, place + what + ": ", false))
                    }
                }
                return nil
            }
            for (k, (x, y)) in zip(a.results, b.results).enumerated() {
                if x.convention != y.convention { return place + "another convention for result \(k)" }
                if isAddress(x.convention) { continue }
                if let why = compare(x.type, y.type, "result \(k)") { return why }
            }
            // A caller that expects an error can call a function without one, and the other way around.
            if let x = a.errorResult, let y = b.errorResult {
                if x.convention != y.convention { return place + "another convention for the error" }
                if !isAddress(x.convention), let why = compare(x.type, y.type, "the error") { return why }
            } else if a.isAsync && (a.errorResult == nil) != (b.errorResult == nil) { return place + "only one of two async functions throws" }
            for (k, (x, y)) in zip(a.parameters, b.parameters).enumerated() {
                if x.convention != y.convention { return place + "another convention for parameter \(k)" }
                if nsilIsIndirect(x.convention, loweredAddresses) { continue }
                if let why = compare(x.type, y.type, "parameter \(k)") { return why }
            }
        }
        return nil
    }

    /// Two results' or errors' types don't matter if both are addresses.
    private func isAddress(_ c: BridgedResultConvention) -> Bool {
        switch c {
        case .Indirect, .GuaranteedAddress: return loweredAddresses
        case .Pack, .Inout: return true
        default: return false
        }
    }

    private enum Compatible { case yes, no, ifParts([(BridgedASTType, BridgedASTType)]), ifFunctions(NsilFunctionInfo, NsilFunctionInfo) }

    /// Whether a value of type `a` can be read as one of type `b`: areABICompatibleParamsOrReturns
    /// for one level of the type, without what only exists with Objective-C.
    private func compatible(_ a: BridgedASTType, _ b: BridgedASTType) -> Compatible {
        if a.type == b.type { return .yes }
        if a.isTuple() || b.isTuple() {
            // One element is the same as a tuple of it.
            let x = a.isTuple() ? a.node.children : [a], y = b.isTuple() ? b.node.children : [b]
            return x.count == y.count ? .ifParts(Array(zip(x, y))) : .no
        }
        // Upstream looks up what is behind an opaque type; for a parameter it can't say either.
        if a.hasOpaqueArchetype() || b.hasOpaqueArchetype() || a.hasTypeParameter() || b.hasTypeParameter() { return .yes }
        // isBridgeableObjectType: classes, what is bound to one, and `AnyObject` with or without a class but no protocols.
        func isObject(_ t: BridgedASTType) -> Bool {
            if t.getClassOrBoundClass() != nil || t.archetypeRequiresClass() || t.node.kind == .dynamicSelf { return true }
            return t.node.kind == .existential && t.isClassExistential() && t.node.protocols.allSatisfy { $0.nsilNominal?.isMarker == true }
        }
        func isMetatype(_ t: BridgedASTType) -> Bool { t.node.kind == .metatype }
        func sameMetatypes(_ x: BridgedASTType, _ y: BridgedASTType) -> Bool { isMetatype(x) && isMetatype(y) && x.getRepresentationOfMetatype() == y.getRepresentationOfMetatype() }
        if isObject(a) && isObject(b) { return .yes }
        if a.isOptional() && b.isOptional() { return .ifParts([(a.node.children[0], b.node.children[0])]) }
        if a.isOptional() || b.isOptional() {
            // `nil` is a null pointer.
            let x = a.isOptional() ? a.node.children[0] : a, y = b.isOptional() ? b.node.children[0] : b
            return isObject(x) && isObject(y) || sameMetatypes(x, y) && x.getRepresentationOfMetatype() != .Thin ? .yes : .no
        }
        if a.isLoweredFunction(), b.isLoweredFunction(), let f = a.node.function, let g = b.node.function { return .ifFunctions(f, g) }
        return sameMetatypes(a, b) ? .yes : .no
    }

    /// The type of what the function throws, if it's a value.
    private func error(_ t: NsilFunctionInfo) -> BridgedType? {
        guard let e = t.errorResult, !(e.convention == .Indirect && loweredAddresses) else { return nil }
        return BridgedType(e.type.getRawType().substLowered(t.patternSubstitutions))
    }

    /// Why there is no substituted type of the callee.
    private func substitutions(_ n: NsilInstNode) -> String? {
        let callee = n.nsilOperands![0].value!.getAs(NsilValueNode.self).nsilValueType
        guard let info = function(callee) else { return "the callee is \(nsilDescribe(callee)), not a function" }
        let parameters = info.invocationSignature.isNull ? 0 : info.invocationSignature.node.params.count, given = n.payloadSubstitutions.replacements.count
        return given != parameters ? "\(given) substitutions for \(parameters) parameters" : nil
    }

    private func call(_ i: BridgedInstruction, _ n: NsilInstNode, _ count: Int) {
        func operand(_ k: Int) -> BridgedType { n.nsilOperands![k].value!.getAs(NsilValueNode.self).nsilValueType }
        let callee = operand(0)
        if let why = substitutions(n) { return report(why) }
        let t = callee.ast.nsilSubstGenericArgs(n.payloadSubstitutions), substituted = i.ApplySite_getSubstitutedCalleeType().getRawType()
        if t.type != substituted.type { return report("the callee's type with substitutions is \(nsilDescribe(substituted)), not \(nsilDescribe(t))") }
        let callee_ = t.node.function!, want = nsilArgumentTypes(t, loweredAddresses), isPartial = n.nsilKind == .partialApplyInst
        let first = want.count - (count - 1)
        if isPartial ? count - 1 > callee_.parameters.count : first != 0 { return report("\(count - 1) arguments for \(isPartial ? callee_.parameters.count : want.count) parameters") }
        for k in 1 ..< count {
            same(operand(k), want[first + k - 1], "argument \(k - 1)")
        }
        if isPartial { return partial(n, callee_, count - 1) }

        need(!callee_.isAsync || fn.nsilType.node.function!.isAsync || n.flags[NsilBit.nonAsync], "an async function called by one that isn't")
        need(callee_.isAsync || !n.flags[NsilBit.nonAsync], "[noasync] for a function that isn't async")
        let result = nsilResultType(t, loweredAddresses)
        if n.nsilKind == .tryApplyInst {
            need(callee_.coroutineKind == 0, "a coroutine")
            if callee_.errorResult == nil { return report("the callee doesn't throw") }
            arguments(n, 0, [result], "the normal block")
            return arguments(n, 1, error(callee_).map { [$0] } ?? [], "the error block")
        }
        need((callee_.errorResult != nil) == n.flags[NsilBit.nonThrowing], callee_.errorResult != nil ? "the callee throws" : "[nothrow] for a function that doesn't throw")
        if n.nsilKind == .applyInst {
            need(callee_.coroutineKind == 0, "a coroutine")
            return same(n.nsilValueType, result, "the result")
        }
        if callee_.coroutineKind != 1 && callee_.coroutineKind != 3 { return report("the callee doesn't yield once") }
        let have = n.extra!.results.map { $0.getAs(NsilValueNode.self).nsilValueType }
        guard have.count == callee_.yields.count + (callee_.coroutineKind == 3 ? 2 : 1) else { return report("\(have.count) results for \(callee_.yields.count) yields") }
        for (k, y) in callee_.yields.enumerated() {
            same(have[k], BridgedType(y.type.getRawType().substLowered(callee_.patternSubstitutions), isAddress: nsilIsIndirect(y.convention, loweredAddresses)), "result \(k)")
        }
        need(have[callee_.yields.count].ast.node.kind == .builtinSILToken, "the token has another type")
    }

    /// The result takes the parameters that are left.
    private func partial(_ n: NsilInstNode, _ callee: NsilFunctionInfo, _ count: Int) {
        guard let r = function(n.nsilValueType) else { return report("the result is \(nsilDescribe(n.nsilValueType)), not a function") }
        need(r.representation == .Thick, "the result is not a thick function")
        need(r.isNoEscape == n.flags[NsilBit.onStack], "[on_stack] and @noescape go together")
        guard r.parameters.count + count == callee.parameters.count else { return report("\(r.parameters.count) parameters are left, not \(callee.parameters.count - count)") }
        for (k, p) in r.parameters.enumerated() where p.type.type != callee.parameters[k].type.type || p.convention != callee.parameters[k].convention { report("parameter \(k) of the result is not the callee's") }
        guard r.results.count == callee.results.count else { return report("\(r.results.count) results instead of \(callee.results.count)") }
        for (k, x) in r.results.enumerated() {
            var c = callee.results[k].convention
            if c == .Autoreleased { c = .Owned } else if c == .UnownedInnerPointer { c = .Unowned }
            if x.type.type != callee.results[k].type.type || x.convention != c { report("result \(k) of the result is not the callee's") }
        }
        if n.flags[NsilBit.onStack] && r.executionSemantics == nil {
            for p in callee.parameters.suffix(count) where p.convention == .Direct_Owned || p.convention == .Indirect_In { report("a closure on the stack with an owned argument") }
        }
    }
}

func sldName(_ o: BridgedValue.Ownership) -> String {
    switch o { case .None: return "without ownership"; case .Owned: return "owned"; case .Guaranteed: return "guaranteed"; case .Unowned: return "unowned" }
}
