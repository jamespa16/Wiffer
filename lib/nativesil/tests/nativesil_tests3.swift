// Cloning, debug information, the verifier, applies, effects, tables, and a large function.

func ntTestCloner(_ t: Tests, _ w: NtWorld) {
    t.section("cloner")
    // A loop, so that a block refers to a phi and a successor of its own.
    let f = w.function("orig", [(w.c, .Direct_Guaranteed), (w.i1, .Direct_Unowned)], [(w.c, .Owned)])
    // The cloner makes the blocks in this order.
    let loop = f.block(), back = f.block(), exit = f.block()
    let start = f.b.createCopyValue(operand: f.args(0))
    _ = f.b.createBranch(to: loop, arguments: [start])
    let phi = loop.addArgument(type: w.c, ownership: .owned, f.context)
    let next = f.at(loop).createCopyValue(operand: phi)
    f.at(loop).createDestroyValue(operand: phi)
    _ = f.at(loop).createCondBranch(condition: f.args(1), trueBlock: back, falseBlock: exit)
    _ = f.at(back).createBranch(to: loop, arguments: [next])
    _ = f.at(exit).createReturn(of: next)
    t.equal(f.verify(), "", "the original verifies")

    let target = w.module.makeFunction("clone", f.f.bridged.node.nsilType)!
    let native = NsilContext(w.module, function: target), context = NsilPassContext(native)
    var cloner = Cloner(cloneToEmptyFunction: target, context)
    cloner.cloneFunctionBody(from: f.f)
    cloner.deinitialize()
    func body(_ x: Function) -> String {
        let s = x.description
        return String(s[s.firstIndex(of: "{")!...])
    }
    t.equal(body(target), body(f.f), "same body")
    t.check(native.isCleared, "the cloner is given back")
    nsilVerify(target, native)
    t.equal(w.module.verifierErrors.count, 0, "the clone verifies")

    // Within a function, and into a global.
    let g = w.function("partial", [])
    let lit = g.b.createIntegerLiteral(7, type: w.i64)
    let s = g.b.createStruct(type: w.int, elements: [lit])
    g.ret()
    var c2 = Cloner(cloneBefore: g.entry.terminator, g.context)
    let copy = c2.cloneRecursively(value: s)
    c2.deinitialize()
    if let c = copy as? StructInst { t.check(c != s && c.operands[0].value != lit, "cloned with its operand") }
    t.equal(g.kinds(g.entry), "integer_literal struct tuple integer_literal struct return", "inserted before the terminator")
    let global = w.module.makeGlobal("g", w.int.bridged, isLet: true)!
    var c3 = Cloner(cloneToGlobal: global, g.context)
    _ = c3.cloneRecursively(globalInitValue: s)
    c3.deinitialize()
    if let value = global.staticInitValue as? StructInst {
        t.check(value.type == w.int && value.isInStaticInitializer && global.isLet, "static initialiser")
    } else { t.check(false, "static initialiser") }

    // With substitution: a generic function becomes one for C.
    let param = w.ast.genericParam(depth: 0, index: 0), sig = w.ast.genericSignature([param])
    let arch = BridgedType(sig.mapTypeIntoEnvironment(param), isAddress: false).type
    let gt = w.functionType([(BridgedType(param).type, .Indirect_In_Guaranteed)], [(BridgedType(param).type, .Indirect)]) { $0.invocationSignature = sig }
    let generic = w.module.makeFunction("generic", gt)!
    let gc = NsilPassContext(NsilContext(w.module, function: generic))
    let ge = generic.appendNewBlock(gc)
    let out = ge.addFunctionArgument(type: arch.addressType, gc), input = ge.addFunctionArgument(type: arch.addressType, gc)
    let gb = Builder(atEndOf: ge, location: generic.location, gc)
    gb.createCopyAddr(from: input, to: out, takeSource: false, initializeDest: true)
    _ = gb.createReturn(of: gb.createTuple(type: w.empty, elements: []))
    t.check(!arch.isLoadable(in: generic) && !arch.isTrivial(in: generic) && generic.isGeneric, "archetypes")
    let subs = w.ast.substitutionMap(sig, [w.c.rawType.bridged])
    let special = w.module.makeFunction("special", gt.subst(subs).type == nil ? gt : w.functionType([(w.c, .Indirect_In_Guaranteed)], [(w.c, .Indirect)]))!
    let sn = NsilContext(w.module, function: special), sc = NsilPassContext(sn)
    var tc = TypeSubstitutionCloner(fromFunction: generic, toEmptyFunction: special, substitutions: SubstitutionMap(bridged: subs), sc)
    tc.cloneFunctionBody()
    tc.deinitialize()
    t.check(special.arguments.count == 2 && special.arguments[0].type == w.c.addressType, "substituted argument types")
    t.check(special.entryBlock.instructions.first is CopyAddrInst && sn.isCleared, "substituted body")
}

func ntTestDebugInfo(_ t: Tests, _ w: NtWorld) {
    t.section("debug information")
    let f = w.function("dbg", [(w.c, .Direct_Guaranteed), (w.i64, .Direct_Unowned)])
    var v = BridgedSILDebugVariable()
    v.name = w.ast.string("x")
    v.constant = true
    let copy = f.b.createCopyValue(operand: f.args(0))
    let d = f.b.createDebugValue(value: copy, debugVariable: v)
    f.b.createDestroyValue(operand: copy)
    let int = f.b.createStruct(type: w.int, elements: [f.args(1)])
    let d2 = f.b.createDebugValue(value: int, debugVariable: v)
    f.ret()
    t.check(d.debugVariable.map { String($0.name) == "x" } ?? false, "variable")
    t.equal(ntCount(copy.uses.ignoreDebugUses), 1, "ignoreDebugUses")
    f.context.erase(instructionIncludingAllUsers: copy)
    t.check(!d.isDeleted && d.operands[0].value == f.args(0), "debug_value moves to the copied value")
    f.context.erase(instruction: int)
    t.check(!d2.isDeleted && d2.operands[0].value == f.args(1), "debug_value of a struct uses its field")
    if let b = d2.bridged.node.debugExtra?.block {
        t.equal(f.kinds(BridgedBasicBlock(b).block), "struct return", "reconstruction")
        t.check(BridgedBasicBlock(b).block.isDebugReconstructionBlock, "reconstruction block")
    } else { t.check(false, "reconstruction block") }
    // The clone of a debug_value has its own block.
    var c = Cloner(cloneBefore: f.entry.terminator, f.context)
    let d3 = c.clone(instruction: d2)
    c.deinitialize()
    t.check(d3.bridged.node.debugExtra?.block != nil && d3.bridged.node.debugExtra?.block != d2.bridged.node.debugExtra?.block, "cloned block")
    t.equal(f.verify(), "", "verifies")
    // Without a way to compute the value the operand becomes undef.
    let load = Builder(before: f.entry.terminator, f.context)
    let stack = load.createAllocStack(w.int)
    let val = load.createLoad(fromAddress: stack, ownership: .trivial)
    let d4 = load.createDebugValue(value: val, debugVariable: v)
    load.createDeallocStack(stack)
    f.context.erase(instruction: val)
    t.check(d4.operands[0].value is Undef, "undef when the value is lost")

    // Scopes and locations.
    let scope = w.module.makeScope(loc: w.module.fileLocation("a.swift", line: 3, column: 7), parent: nil, function: f.f)
    let l = w.module.fileLocation("a.swift", line: 4, column: 1, scope: scope), l2 = w.module.fileLocation("a.swift", line: 4, column: 1, scope: scope)
    t.check(l.isEqualTo(l2) && l.getFilenameAndLocation().line == 4, "file locations")
    let loc = Location(bridged: l)
    let i = Builder(before: f.entry.terminator, location: loc, f.context).createIntegerLiteral(1, type: w.i64)
    t.check(i.location == loc && i.location.hasValidLineNumber || i.location.fileNameAndPosition != nil, "location of an instruction")
}

func ntTestVerifier(_ t: Tests, _ w: NtWorld) {
    t.section("verifier")
    let f = w.function("bad", [(w.i1, .Direct_Unowned)])
    let l = f.block()
    _ = f.b.createBranch(to: l)
    _ = f.at(l).createBranch(to: l)
    t.equal(f.verify(), "function has infinite loop; function has infinite loop", "infinite loop")
    let g = w.function("unreachable", [])
    g.ret()
    g.ret(g.block())
    t.equal(g.verify(), "block is unreachable", "unreachable block")
    let h = w.function("index", [])
    let a = h.b.createIntegerLiteral(1, type: w.i64), b = h.b.createIntegerLiteral(2, type: w.i64)
    h.ret()
    t.check(a.dominatesInBlock(b), "order")
    a.bridged.node.order = b.bridged.node.order + 100
    t.equal(h.verify(), "inconsistent instruction indices", "broken order numbers")
    // A stale reborrow flag, an unforwarded guaranteed result.
    let r = w.function("reborrow", [(w.c, .Direct_Guaranteed)])
    let j = r.block()
    let phi = j.addArgument(type: w.c, ownership: .guaranteed, r.context)
    _ = r.b.createBranch(to: j, arguments: [r.args(0)])
    let bf = r.at(j).createBorrowedFrom(borrowedValue: phi, enclosingValues: [r.args(0)])
    r.ret(j)
    t.equal(r.verify(), "", "good borrowed-from")
    phi.set(reborrow: true, r.context)
    t.check(ntHas(r.verify(), "stale reborrow flag"), "stale flag", r.verify())
    phi.set(reborrow: false, r.context)
    _ = bf
    let bad = w.function("guaranteed", [(w.c, .Direct_Guaranteed)])
    let cp = bad.b.createCopyValue(operand: bad.args(0))
    cp.bridged.node.storedOwnership = .Guaranteed
    bad.b.createDestroyValue(operand: cp)
    bad.ret()
    t.check(cp.ownership == .owned && bad.verify().isEmpty, "copy_value's ownership is fixed by its kind")
}

func ntTestApplies(_ t: Tests, _ w: NtWorld) {
    t.section("applies")
    let callee = w.function("callee", [(w.c, .Direct_Guaranteed), (w.int, .Direct_Unowned), (w.c, .Direct_Owned)], [(w.c, .Owned)], error: w.c)
    let f = w.function("caller", [(w.c, .Direct_Guaranteed), (w.int, .Direct_Unowned)], [(w.c, .Owned)])
    let ref = f.b.createFunctionRef(callee.f)
    t.check(ref.referencedFunction == callee.f && callee.f.bridged.node.refCount == 1, "function_ref")
    t.check(!w.module.eraseFunction(callee.f), "a function in use can't be erased")
    let copy = f.b.createCopyValue(operand: f.args(0))
    let normal = f.block(), error = f.block()
    let result = normal.addArgument(type: w.c, ownership: .owned, f.context), thrown = error.addArgument(type: w.c, ownership: .owned, f.context)
    let ta = f.b.createTryApply(function: ref, SubstitutionMap(), arguments: [f.args(0), f.args(1), copy], normalBlock: normal, errorBlock: error)
    _ = f.at(normal).createReturn(of: result)
    f.at(error).createDestroyValue(operand: thrown)
    f.at(error).createUnreachable()
    t.equal(f.verify(), "", "verifies")
    t.check(ta.normalBlock == normal && ta.errorBlock == error && ta.numArguments == 3, "try_apply")
    let site: FullApplySite = ta
    t.check(site.referencedFunction == callee.f && site.convention(of: ta.operands[3]) == .directOwned
            && site.convention(of: ta.operands[1]) == .directGuaranteed, "argument conventions")
    t.check(ta.operands[3].endsLifetime && !ta.operands[1].endsLifetime && ta.operands[1].ownership == .instantaneousUse, "operand ownership")
    t.check(site.calleeArgumentIndex(of: ta.operands[2]) == 1 && !ta.operands[0].endsLifetime, "argument index")
    t.check(ta.mayWriteToMemory && ta.mayCallFunction0, "memory behaviour")

    // apply, partial_apply, begin_apply.
    let plain = w.function("plain", [(w.int, .Direct_Unowned), (w.c, .Direct_Guaranteed)], [(w.int, .Unowned), (w.c, .Owned)])
    let g = w.function("uses", [(w.int, .Direct_Unowned), (w.c, .Direct_Guaranteed)])
    let r = g.b.createFunctionRef(plain.f)
    let ap = g.b.createApply(function: r, SubstitutionMap(), arguments: [g.args(0), g.args(1)])
    t.equal(ap.type.description, "$(Int, C)", "several results make a tuple")
    t.check(ap.ownership == .owned, "ownership of the result")
    let captured = g.b.createCopyValue(operand: g.args(1))
    let pa = g.b.createPartialApply(function: r, substitutionMap: SubstitutionMap(), capturedArguments: [captured], calleeConvention: .directGuaranteed,
                                    hasUnknownResultIsolation: false, isOnStack: false, isNested: true, executionSemantics: nil)
    t.equal(pa.type.description, "$@callee_guaranteed (Int) -> (Int, @owned C)", "partial_apply type")
    let method = w.functionType([(w.int, .Direct_Unowned), (w.c, .Direct_Guaranteed)], [(w.c, .Autoreleased)]) {
        $0.representation = .WitnessMethod; $0.hasSelf = true; $0.isPseudogeneric = true
        $0.witnessConformance = w.ast.abstractConformance(w.ast.genericParam(depth: 0, index: 0), w.protoDecl)
    }
    t.check(nsilPartialApplyType(method, 1, .Direct_Guaranteed, isOnStack: false, erasedIsolation: false, nil).type
            == w.functionType([(w.int, .Direct_Unowned)], [(w.c, .Owned)]) { $0.representation = .Thick; $0.calleeConvention = .Direct_Guaranteed }.type,
            "what a partial_apply drops from a method's type")
    t.check(pa.numArguments == 1 && pa.calleeArgumentIndex(of: pa.operands[1]) == 1 && !pa.isOnStack, "partial_apply")
    let call = g.b.createApply(function: pa, SubstitutionMap(), arguments: [g.args(0)])
    g.b.createDestroyValue(operand: ap); g.b.createDestroyValue(operand: call); g.b.createDestroyValue(operand: pa)
    let coro = w.module.makeFunction("coro", w.functionType([(w.c, .Direct_Guaranteed)], []) {
        $0.coroutineKind = 1
        $0.yields = [BridgedParameterInfo(w.c.bridged.getCanType(), .Direct_Guaranteed), BridgedParameterInfo(w.int.bridged.getCanType(), .Indirect_Inout)]
    })!
    let ba = g.b.createBeginApply(function: g.b.createFunctionRef(coro), SubstitutionMap(), arguments: [g.args(1)])
    t.check(ba.results.count == 3 && ntCount(ba.yieldedValues) == 2 && ba.yieldedValues[0].ownership == .guaranteed
            && ba.yieldedValues[1].type == w.int.addressType, "begin_apply results")
    let coro2 = w.module.makeFunction("coro2", w.functionType([], []) { $0.coroutineKind = 3 })!
    let ba2 = g.b.createBeginApply(function: g.b.createFunctionRef(coro2), SubstitutionMap(), arguments: [])
    t.check(ba2.results.count == 2 && ba2.results[1].type.description == "$*Builtin.SILToken", "yield_once_2 has an allocation")
    let end = g.b.createEndApply(beginApply: ba)
    t.check(ba.token.ownership == .guaranteed && end.operand.endsLifetime, "the token is a borrow scope")
    t.check(end.beginApply == ba && ba.token.uses.singleUse?.instruction == end, "end_apply")
    g.ret()
    t.equal(g.verify(), "", "verifies")

    // Generic call.
    let param = w.ast.genericParam(depth: 0, index: 0), sig = w.ast.genericSignature([param]), pt = BridgedType(param).type
    let id = w.module.makeFunction("id", w.functionType([(pt, .Indirect_In_Guaranteed)], [(pt, .Indirect)]) { $0.invocationSignature = sig })!
    let h = w.function("generic", [(w.c, .Indirect_In_Guaranteed)], [(w.c, .Indirect)])
    let subs = SubstitutionMap(bridged: w.ast.substitutionMap(sig, [w.c.rawType.bridged]))
    let ga = h.b.createApply(function: h.b.createFunctionRef(id), subs, arguments: [h.args(0), h.args(1)])
    t.check(ga.hasSubstitutions && ga.type.isVoid && ga.substitutionMap.replacementTypes[0] == w.c.rawType, "generic apply")
    t.equal(ga.functionConvention.description.isEmpty ? "" : "ok", "ok", "function convention")
    t.check(ga.convention(of: ga.operands[1]) == .indirectOut && ga.isIndirectResult(operand: ga.operands[1]), "indirect result")
}
extension Instruction { var mayCallFunction0: Bool { mayCallFunction } }

/// What sil-combine needs.
func ntTestCombining(_ t: Tests, _ w: NtWorld) {
    t.section("select_enum")
    let f = w.function("combining", [(w.optC, .Direct_Guaranteed), (w.i64, .Direct_Unowned), (w.c, .Direct_Guaranteed)])
    let e = f.args(0).bridged, x = f.args(1).bridged
    let all = f.b.bridged.createSelectEnum(e, w.i64.bridged, [(index: 0, value: x), (index: 1, value: x)], OptionalBridgedValue(obj: nil))
    let one = f.b.bridged.createSelectEnum(e, w.i64.bridged, [(index: 1, value: x)], OptionalBridgedValue(obj: x.obj))
    t.check(all.SelectEnumInst_cases() == [0, 1] && !all.SelectEnumInst_hasDefault() && all.instruction.operands.count == 3, "all cases")
    t.check(one.SelectEnumInst_cases() == [1] && one.SelectEnumInst_hasDefault() && one.SelectEnumInst_getUniqueCaseForDefault() == 0, "one and a default")
    t.check(one.instruction.operands[2].value == f.args(1), "the default is the last operand")
    let raw = f.b.bridged.createRefToRawPointer(f.args(2).bridged, BridgedType(w.ast.builtinType(.builtinRawPointer)))
    t.check(raw.instruction is RefToRawPointerInst && raw.instruction.operands[0].value == f.args(2), "ref_to_raw_pointer")
    f.ret()
    t.equal(f.verify(), "", "verifies")
}

/// Small rules that upstream's test files brought up.
func ntTestUpstreamRules(_ t: Tests, _ w: NtWorld) {
    t.section("rules as upstream's")
    // A variable takes what it doesn't say from its instruction, and what it has in common is left out.
    do {
      let g = w.function("twice", [(w.i64, .Direct_Unowned)])
      let pair = g.b.createTuple(type: w.pair, elements: [g.args(0), g.args(0)])
      t.equal(g.args(0).uses.map { String($0.index) }.joined(separator: " "), "1 0", "a value used twice: the last operand is the first use")
      _ = pair
    }
    let f = w.function("vars", [(w.i64, .Direct_Unowned)])
    let scope = w.module.makeScope(loc: w.module.fileLocation("a.swift", line: 3, column: 7), parent: nil, function: f.f)
    let l = w.module.fileLocation("a.swift", line: 4, column: 1, scope: scope)
    let at = Builder(atEndOf: f.entry, location: Location(bridged: l), f.context)
    var v = BridgedSILDebugVariable()
    v.name = w.ast.string("x")
    v.type = w.int.bridged
    let s = at.createAllocStack(w.int, debugVariable: v)
    t.check(s.bridged.node.debugExtra!.variable!.type?.ast.type == w.int.canonicalType.bridged.getRawType().type, "the type of the memory is kept, as upstream prints it")
    let full = s.debugVariable!
    t.check(full.type?.type == w.int && full.location != nil && full.debugScope.scope != nil, "the whole variable")
    let d = at.createDebugValue(value: f.args(0), debugVariable: full)
    t.check(d.bridged.node.debugExtra!.variable!.location == nil && d.bridged.node.debugExtra!.variable!.type?.type == w.int, "another type stays")
    at.createDeallocStack(s)

    // Move-only values and Builtin.Borrow.
    let decl = w.ast.makeStruct("M", in: w.main)
    _ = decl.nsilSetFields([("x", w.i64.bridged.ast, false)])
    decl.nsilSetTraits(.moveOnly)
    let m = BridgedType(w.ast.nominalType(decl)).type
    let made = f.b.createStruct(type: m, elements: [f.args(0)])
    t.check(!m.isTrivial(in: f.f) && made.ownership == .owned, "a move-only struct of trivial parts is owned")
    f.b.createDestroyValue(operand: made)
    let param = w.ast.genericParam(depth: 0, index: 0), sig = w.ast.genericSignature([param])
    let g = w.module.makeFunction("generic", w.functionType([], []) { $0.invocationSignature = sig }, signature: sig)!
    func borrow(_ x: BridgedASTType) -> Type { BridgedType(w.ast.builtinBorrow(x)).type }
    let known = borrow(m.bridged.ast), unknown = borrow(g.bridged.mapTypeIntoEnvironment(param))
    t.check(known.isTrivial(in: f.f) && !known.isEscapable(in: f.f) && known.isLoadable(in: f.f), "a borrow is trivial, though not escapable")
    t.check(unknown.isTrivial(in: g) && !unknown.isLoadable(in: g), "a borrow of an unknown layout")
    let two = BridgedType(w.ast.tupleType([known.bridged.ast, w.i64.bridged.ast])).type
    t.check(two.isTrivial(in: f.f), "a tuple with a borrow")
    let view = w.ast.makeStruct("View", in: w.main)
    _ = view.nsilSetFields([("x", known.bridged.ast, false)])
    view.nsilSetTraits(.nonEscapable)
    let vt = BridgedType(w.ast.nominalType(view)).type
    t.check(!vt.isTrivial(in: f.f) && !BridgedType(w.ast.tupleType([vt.bridged.ast, w.i64.bridged.ast])).type.isTrivial(in: f.f),
            "a non-escapable struct is not trivial, nor what contains it")

    // A parameter that depends on another one, once its type is escapable.
    let dependent = w.functionType([(BridgedType(param).type, .Indirect_Inout), (w.int, .Direct_Unowned)], []) {
        $0.invocationSignature = sig
        var d = BridgedLifetimeDependenceInfo()
        d.scope = [1]
        $0.lifetimes = [d]
    }
    func dependences(_ x: BridgedASTType) -> Int { dependent.nsilSubstGenericArgs(w.ast.substitutionMap(sig, [x])).node.function!.lifetimes.count }
    t.check(dependences(vt.bridged.ast) == 1 && dependences(w.i64.bridged.ast) == 0, "an escapable type depends on nothing")

    // The metatype of `any P` as an instance type is P.
    let any = w.ast.existentialType([w.ast.nominalType(w.protoDecl)])
    t.check(w.ast.metatype(of: any, .Thick, existential: true).getInstanceTypeOfMetatype().type == w.ast.nominalType(w.protoDecl).type,
            "instance type of an existential metatype")

    // The generic function's type is the same in the "context"; its body sees archetypes.
    let gt = w.module.makeFunction("generic2", w.functionType([(BridgedType(param).type, .Indirect_In_Guaranteed)], []) { $0.invocationSignature = sig }, signature: sig)!
    t.check(gt.convention.parameters[0].type.hasTypeParameter && gt.argumentTypes[0].rawType.hasTypeParameter
            && gt.bridged.nsilTypeInEnvironment().getRawType().hasArchetype(), "types of a generic function")

    // A witness of a protocol with associated types, in a generic extension: the pattern's
    // substitutions name the parameters of the signature next to it.
    let witness = w.functionType([(BridgedType(param).type, .Indirect_In_Guaranteed)], []) {
        $0.invocationSignature = sig
        $0.patternSignature = sig
        $0.patternSubstitutions = w.ast.substitutionMap(sig, [param])
    }
    t.check(!witness.hasTypeParameter(), "a function type's own parameters are no parameters from outside")

    // The metadata of the dynamic Self.
    let own = BridgedType(w.ast.metatype(of: w.ast.dynamicSelfType(w.c.bridged.ast), .Thick)).type
    let plain = BridgedType(w.ast.metatype(of: w.c.bridged.ast, .Thick)).type
    let x = w.function("dynamic", [(w.int, .Direct_Unowned), (own, .Direct_Unowned)]), y = w.function("static", [(plain, .Direct_Unowned)])
    // As swiftc's inliner has it: the last parameter if it is a class's type or an object, whatever the function is.
    let object = w.function("object", [(w.c, .Direct_Guaranteed)]), number = w.function("number", [(plain, .Direct_Unowned), (w.int, .Direct_Unowned)])
    t.check(x.f.dynamicSelfMetadata.map { $0 == x.args(1) } ?? false, "dynamic Self")
    t.check(y.f.dynamicSelfMetadata.map { $0 == y.args(0) } ?? false && object.f.dynamicSelfMetadata.map { $0 == object.args(0) } ?? false,
            "a class's type or an object says what Self is")
    t.check(number.f.dynamicSelfMetadata == nil, "only the last parameter does")
    x.ret(); y.ret(); object.ret(); number.ret()
    t.check(w.ast.lower(w.ast.dynamicSelfType(w.c.bridged.ast), opaquePattern: false).type == w.c.bridged.ast.type, "values of the dynamic Self are values of the class")
    let cf = w.module.makeFunction("cf", w.functionType([], []) { $0.representation = .CFunctionPointer })!
    t.check(cf.abi == .C && y.f.abi == .Swift, "the language comes with the type")

    // What a pass has to repair after it.
    let n = f.f.bridged.node
    t.check(!n.needBreakInfiniteLoops && !n.needCompleteLifetimes, "nothing to repair")
    let dead = f.block()
    _ = f.at(dead).createUnreachable()
    t.check(!n.needBreakInfiniteLoops && n.needCompleteLifetimes, "an unreachable cuts lifetimes off")
    f.context.erase(block: dead)
    t.check(n.needBreakInfiniteLoops, "an erased block may have been the exit of a loop")
    n.needBreakInfiniteLoops = false; n.needCompleteLifetimes = false
    f.ret()
    t.equal(f.verify(), "", "verifies")
}

func ntTestEffects(_ t: Tests, _ w: NtWorld) {
    t.section("effects and builtins")
    let f = w.function("effects", [(w.i64, .Direct_Unowned), (w.int, .Indirect_Inout)])
    let e = Function.nsilEffectFunctions()
    // The caller takes the square brackets off, as ParseSIL.cpp does.
    for text in ["global: read,copy,deinit_barrier", "%1: read v**"] {
        let r = e.parse(f.f.bridged, w.ast.string(text), .multipleEffectsFromSIL, -1, BridgedArrayRef())
        t.check(r.message == nil, "parse effects", r.message.map { String(cString: $0) } ?? "")
    }
    t.equal(f.f.effects.description, "[%1: read v**]\n[global: read,copy,deinit_barrier]\n", "effects")
    t.check(e.hasComputedSideEffects(f.f.bridged) && e.isDeinitBarrier(f.f.bridged) && e.memBehavior(f.f.bridged, false) == .MayRead, "effect queries")
    let bad = e.parse(f.f.bridged, w.ast.string("global: rea"), .multipleEffectsFromSIL, -1, BridgedArrayRef())
    t.check(bad.message != nil, "a syntax error is reported")

    let args = [f.args(0), f.args(0)] as [Value]
    let cmp = f.b.createBuiltinBinaryFunction(name: "cmp_eq", operandType: w.i64, resultType: w.i1, arguments: args)
    t.check(cmp.id == .ICMP_EQ && cmp.name == "cmp_eq_Int64", "builtin", cmp.name.string)
    t.check(!cmp.mayReadOrWriteMemory && !cmp.mayHaveSideEffects, "a pure builtin")
    let add = f.b.createBuiltin(name: "sadd_with_overflow_Int64", type: BridgedType(w.ast.tupleType([w.i64.rawType.bridged, w.i1.rawType.bridged])).type,
                                arguments: args)
    t.check(add.id == .SAddOver, "a longer name")
    let fail = f.b.createCondFail(condition: cmp, message: "arithmetic overflow")
    t.check(fail.message == "arithmetic overflow" && fail.mayTrap, "cond_fail")
    for (value, width) in [(-1, 64), (255, 8), (1, 1), (0x7fff_ffff, 32)] {
        let l = f.b.createIntegerLiteral(value, type: BridgedType(w.ast.builtinInteger(width: width)).type)
        t.check(l.value == (width == 64 || width == 32 ? value : -1), "integer_literal of \(width) bits", "\(l.value ?? 0)")
    }
    let load = f.b.createLoad(fromAddress: f.args(1), ownership: .trivial)
    t.check(load.mayReadFromMemory && !load.mayWriteToMemory && !load.mayRelease, "load")
    let store = f.b.createStore(source: load, destination: f.args(1), ownership: .trivial)
    t.check(store.mayWriteToMemory && !store.mayReadFromMemory && store.destinationOperand.value == f.args(1), "store")
    f.ret()
}

/// Ownership and memory rules that the comparison with upstream (lib/silload) found wrong.
func ntTestRules(_ t: Tests, _ w: NtWorld) {
    t.section("rules")
    func use(_ i: Instruction, _ k: Int) -> NsilOperandUse { nsilOperandOwnership(i.operands[k].bridged) }
    // A result `C` without @owned: a retain follows, so it counts as owned.
    let plain = w.function("unowned", [], [(w.c, .Unowned)])
    let f = w.function("rules", [(w.c, .Direct_Guaranteed), (w.i64, .Direct_Unowned)], [(w.c, .Unowned)])
    let r = f.b.createFunctionRef(plain.f)
    let a = f.b.createApply(function: r, SubstitutionMap(), arguments: [])
    t.check(a.ownership == .owned, "an unowned result is owned")
    let back = f.b.createReturn(of: a)
    t.check(use(back, 0) == .ForwardingConsume, "and returned like that")
    // What a return does follows from the function's type, whatever the value is.
    let o = w.function("enum", [], [(w.optC, .Owned)])
    let none = o.b.createEnum(caseIndex: 0, payload: nil, enumType: w.optC)
    let ret = o.b.createReturn(of: none)
    t.check(none.ownership == .none && use(ret, 0) == .ForwardingConsume, "a value without ownership is returned as an owned one")
    t.check(nsilCanAccept(use(ret, 0), none.bridged.getOwnership()), "which is allowed")

    // struct File: ~Copyable { var fd: Builtin.Int64 }
    let file = w.ast.makeStruct("File", in: w.main)
    _ = file.nsilSetFields([("fd", w.i64.rawType.bridged, false)])
    file.nsilSetTraits([.moveOnly])
    let fileType = BridgedType(w.ast.nominalType(file)).type
    let g = w.function("noncopyable", [(w.i64, .Direct_Unowned)])
    let s = g.b.createStruct(type: fileType, elements: [g.args(0)])
    let tuple = g.b.createTuple(type: BridgedType(w.ast.tupleType([w.i64.rawType.bridged, w.i64.rawType.bridged])).type, elements: [g.args(0), g.args(0)])
    t.check(s.ownership == .owned && tuple.ownership == .none, "a noncopyable struct of trivial values is owned")

    // An effect is found through what wraps the function.
    let h = w.function("wrapped", [])
    let pure = w.function("pure", [])
    pure.f.bridged.node.nsilEffectAttribute = .ReadNone
    let ref = h.b.createFunctionRef(pure.f)
    let thick = h.b.createThinToThickFunction(thinFunction: ref, resultType: ref.type.bridged.getFunctionTypeWithRepresentation(.Thick).type)
    let call = h.b.createApply(function: thick, SubstitutionMap(), arguments: [])
    t.check(!call.mayReadOrWriteMemory, "[readnone] through thin_to_thick_function")

    // Casts: between classes the object stays the same; AnyObject may be a box with a value.
    func cast(_ from: BridgedASTType, _ to: BridgedASTType) -> Bool {
        let k = w.function("cast\(w.module.functions.count)", [(BridgedType(from).type, .Direct_Owned)])
        var spec = NsilInstSpec(.unconditionalCheckedCastInst)
        spec.operands = [k.args(0)]; spec.types = [BridgedType(to)]; spec.formalTypes = [from, to]
        return nsilCastPreservesOwnership(w.module.append(spec, to: k.entry)!.bridged)
    }
    let c = w.c.rawType.bridged, d = w.d.rawType.bridged, any = w.ast.existentialType([], flags: NsilExistentialFlags.anyObject)
    t.check(cast(c, d) && cast(w.optC.rawType.bridged, d) && cast(c, any), "casts of an object")
    t.check(!cast(any, d) && !cast(w.int.rawType.bridged, any), "casts that may make or open a box")
}

func ntTestTables(_ t: Tests, _ w: NtWorld) {
    t.section("tables")
    let m = w.ast.makeFunc("run", in: w.classDecl), pm = w.ast.makeFunc("run", in: w.protoDecl)
    let impl = w.function("C.run", [(w.c, .Direct_Guaranteed)])
    impl.ret()
    let ref = BridgedDeclRef(m, .function)
    _ = w.module.makeVTable(w.classDecl, entries: [.create(.Normal, false, ref, impl.f.bridged)])
    let context = NsilPassContext(NsilContext(w.module))
    let vt = context.lookupVTable(for: w.classDecl)
    t.check(vt?.class == w.classDecl && vt?.entries.count == 1, "vtable")
    t.check(vt?.lookup(method: DeclRef(bridged: ref))?.implementation == impl.f, "method lookup")
    t.check(context.lookupVTable(for: w.subDecl) == nil, "no vtable")
    let conf = w.ast.declareConformance(w.classDecl, w.protoDecl)
    _ = w.module.makeWitnessTable(conf, entries: [.createMethod(BridgedDeclRef(pm, .function), impl.f.bridged.optionalForTest)])
    let wt = context.lookupWitnessTable(for: conf.conformance)
    t.check(wt?.entries.count == 1 && w.c.canonicalType.rawType.nominal == w.classDecl, "witness table")
    if case .method(_, let witness)? = wt?.entries[0] { t.check(witness == impl.f, "witness") } else { t.check(false, "witness") }
    t.check(impl.f.bridged.node.refCount == 2 && context.lookupFunction(name: "C.run") == impl.f, "functions in tables are referenced")
}
extension BridgedFunction { var optionalForTest: OptionalBridgedFunction { OptionalBridgedFunction(obj: obj) } }

/// Erasing what refers to each other, as dead function elimination does.
func ntTestErasingMany(_ t: Tests, _ w: NtWorld) {
    t.section("erasing many")
    // By name: the module frees blocks and globals, whoever holds a reference.
    do {
        let a = w.function("ea", []), b = w.function("eb", []), c = w.function("ec", []), d = w.function("ed", [])
        _ = a.b.createFunctionRef(b.f)
        _ = b.b.createFunctionRef(a.f)
        _ = c.b.createFunctionRef(d.f)
        for f in [a, b, c, d] { f.ret() }
    }
    func f(_ n: String) -> Function? { w.module.function(named: n) }
    let conf = w.ast.declareConformance(w.classDecl, w.protoDecl), pm = w.ast.makeFunc("run", in: w.protoDecl)
    let table = w.module.makeWitnessTable(conf, entries: [.createMethod(BridgedDeclRef(pm, .function), f("eb")!.bridged.optionalForTest)])
    let left = w.module.eraseFunctions { $0.name.string != "ec" && $0.name.string.hasPrefix("e") }.map { $0.name.string }
    t.check(left == ["eb", "ed"] && !f("eb")!.isDefinition && !f("ed")!.isDefinition, "what is still referred to stays without a body")
    t.check(w.module.hasDeleted && f("ea") == nil && f("ec")!.isDefinition, "the others are gone")
    t.check(table.clearMethods { $0.name.string == "eb" } && !table.clearMethods { $0.name.string == "eb" }, "an entry loses its function once")
    t.check(w.module.eraseFunctions { $0.name.string == "eb" }.isEmpty && f("eb") == nil, "then it goes")
    t.check(w.module.eraseWitnessTables { $0 === table } && !w.module.eraseWitnessTables { $0 === table }, "tables")
    w.module.flushDeleted()

    for n in ["eg", "eh", "ek"] { _ = w.module.makeGlobal(n, w.int.bridged) }
    let gone = w.module.global(named: "eh").map { SwiftObject($0) }
    w.module.eraseGlobals { $0.name.string == "eh" }
    // Addresses are keys in clients' tables.
    t.check((0 ..< 50).allSatisfy { w.module.makeGlobal("em\($0)", w.int.bridged).map { SwiftObject($0) } != gone }, "no new global where an erased one was")
    t.check(w.module.global(named: "eg")!.bridged.node.nextInModule == w.module.global(named: "ek").map { SwiftObject($0) }
            && w.module.global(named: "eh") == nil, "globals")
}

func ntTestOrders(_ t: Tests, _ w: NtWorld) {
    t.section("orders")
    let f = w.function("orders", [(w.i64, .Direct_Unowned), (w.i1, .Direct_Unowned)])
    let a = f.block(), j = f.block()
    var users: [Operand] = []
    for _ in 0 ..< 3 { users.append(f.b.createStruct(type: w.int, elements: [f.args(0)]).operands[0]) }
    _ = f.b.createCondBranch(condition: f.args(1), trueBlock: a, falseBlock: j)
    _ = f.at(a).createCondBranch(condition: f.args(1), trueBlock: j, falseBlock: j)
    f.ret(j)
    t.check(Array(f.args(0).uses).first == users[2], "a new use comes first")
    let order = [users[1], users[2], users[0]]
    t.check(w.module.setUseOrder(of: f.args(0), order) && Array(f.args(0).uses) == order, "order of uses")
    t.check(!w.module.setUseOrder(of: f.args(0), [users[0], users[1]]) && !w.module.setUseOrder(of: f.args(0), [users[0], users[1], users[1]])
            && Array(f.args(0).uses) == order, "a wrong list changes nothing")
    t.check(w.module.setPredecessorOrder(of: j, [a, f.entry, a]) && Array(j.predecessors) == [a, f.entry, a], "order of predecessors")
    t.check(!w.module.setPredecessorOrder(of: j, [a, f.entry]) && !w.module.setPredecessorOrder(of: j, [a, f.entry, f.entry]), "wrong predecessors")
    t.equal(f.verify(), "", "verifies")
}

// MARK: - Size

func ntTestLarge(_ t: Tests, _ w: NtWorld) {
    t.section("a large function")
    let blocks = 10_000, perBlock = 10
    do {
        let f = w.function("large", [(w.i64, .Direct_Unowned), (w.i1, .Direct_Unowned)])
        let before = ntHeapBytes()
        var b = f.entry
        for _ in 0 ..< blocks {
            let builder = f.at(b)
            var v: Value = f.args(0)
            for _ in 0 ..< perBlock / 2 - 1 {
                v = builder.createStruct(type: w.int, elements: [v])
                v = builder.createStructExtract(struct: v, fieldIndex: 0)
            }
            _ = builder.createStruct(type: w.int, elements: [v])
            let next = f.block()
            _ = builder.createBranch(to: next)
            b = next
        }
        f.ret(b)
        let bytes = ntHeapBytes() - before
        t.equal(w.module.liveInstructions, blocks * perBlock + 2, "instructions")
        t.check(before == 0 || bytes / (blocks * perBlock) < 260, "bytes per instruction with its share of blocks", "\(bytes / (blocks * perBlock))")
        t.equal(f.verify(), "", "verifies")
        var n = 0
        for i in f.f.instructions { if i is StructInst { n += 1 } }
        t.equal(n, blocks * perBlock / 2, "walk")
        ntReport("nativesil: \(blocks * perBlock) instructions in \(blocks) blocks take \(bytes / 1024) KB, \(bytes / (blocks * perBlock)) bytes each")
        // One block with everything, inserted at its front.
        let g = w.function("front", [(w.i64, .Direct_Unowned)])
        g.ret()
        for _ in 0 ..< 100_000 { _ = Builder(atBeginOf: g.entry, g.context).createStruct(type: w.int, elements: [g.args(0)]) }
        t.check(g.entry.instructions.first!.dominatesInBlock(g.entry.terminator), "order of a long block")
        t.equal(ntCount(g.args(0).uses), 100_000, "a value with many uses")
    }
}
func ntReport(_ s: String) { print(s) }

/// Every builtin is found by its name, and with a type after it.
func ntTestBuiltinNames(_ t: Tests, _ w: NtWorld) {
    typealias K = BridgedInstruction.BuiltinValueKind
    t.section("builtin names")
    func find(_ s: String) -> K { s._withBridgedStringRef { K.nsilFind($0) } }
    var wrong = 0
    for i in 1 ..< K.nsilCount {
        let k = K(rawValue: UInt16(i))!
        let name = String(BridgedStringRef(k.baseName))
        if find(name) != k || find(name + "_Int64") != k { wrong += 1 }
    }
    t.equal(wrong, 0, "all are found")
    for (n, k) in [("", K.None), ("ad", .None), ("addx_Int64", .None), ("int_ctpop_Int64", .None), ("_", .None), ("generic_sdiv_Int64", .GenericSDiv)] {
        t.check(find(n) == k, "the kind of " + n)
    }
}

/// What a pass manager and an inliner (lib/silopt) need from the storage.
func ntTestClients(_ t: Tests, _ w: NtWorld) {
    t.section("clients")
    let a = w.function("a", []), b = w.function("b", []), c = w.function("c", [])
    let na = a.f.bridged.node, nb = b.f.bridged.node, nc = c.f.bridged.node
    t.check(na.nextInModule == SwiftObject(b.f) && nb.nextInModule == SwiftObject(c.f) && nc.nextInModule == nil, "functions are linked")
    a.ret()
    t.check(!w.module.hasDeleted, "nothing is deleted")
    t.check(w.module.eraseFunction(b.f), "erased")
    t.check(na.nextInModule == SwiftObject(c.f) && nb.nextInModule == SwiftObject(c.f), "the link skips an erased function, which keeps its own")
    t.check(w.module.hasDeleted, "something is deleted")
    w.module.flushDeleted()
    t.check(!w.module.hasDeleted, "flushed")
    let g = w.module.makeGlobal("g", w.int.bridged)!, h = w.module.makeGlobal("h", w.int.bridged)!
    t.check(g.bridged.node.nextInModule == SwiftObject(h), "globals are linked")

    // Numbers of blocks: never used twice, and below the function's counter.
    let x = c.block(), y = c.block()
    let numbers = [c.entry, x, y].map { nsilBlock($0.bridged.obj).nsilNumber }
    t.check(numbers[0] == 0 && numbers[1] == 1 && numbers[2] == 2 && nc.blockNumbers == 3, "block numbers")
    c.context.erase(block: y)
    let z = c.context.createBlock(after: c.entry)
    t.check(nsilBlock(z.bridged.obj).nsilNumber == 3 && nc.blockNumbers == 4, "a new block has a new number")
    c.context.erase(block: z)

    // An operand that a pass still holds when its instruction gets others: nobody else's.
    do {
        let f = w.function("operands", [(w.i64, .Direct_Unowned)]), next = f.block()
        _ = next.addArgument(type: w.i64, ownership: .none, f.context)
        let br = f.b.createBranch(to: next, arguments: [f.args(0)]), old = br.operands[0].bridged.op
        br.bridged.node.module!.setOperands(SwiftObject(br), [], typeDependent: [])
        let s = f.at(next).createStruct(type: w.int, elements: [f.args(0)])
        t.check(s.operands[0].bridged.op != old && old.pointee.value == nil, "the memory of an operand isn't used again in a pass")
    }

    // A function that takes another one's body: the marks of old sets don't count in its sets.
    do {
        let from = w.function("from", [(w.i64, .Direct_Unowned)]), to = w.module.makeFunction("to", w.functionType([], []))!
        _ = from.b.createReturn(of: from.b.createStruct(type: w.int, elements: [from.args(0)]))
        for _ in 0 ..< 5 {
            var blocks = BasicBlockSet(from.context), values = ValueSet(from.context), instructions = InstructionSet(from.context)
            _ = blocks.insert(from.entry); _ = values.insert(from.args(0))
            for i in from.entry.instructions { _ = instructions.insert(i) }
            instructions.deinitialize(); values.deinitialize(); blocks.deinitialize()
        }
        w.module.moveBody(from.f.bridged.node, to.bridged.node)
        let context = NsilPassContext(NsilContext(w.module, function: to))
        var blocks = BasicBlockSet(context), values = ValueSet(context), instructions = InstructionSet(context)
        let b = to.entryBlock
        t.check(!blocks.contains(b) && !values.contains(b.arguments[0]) && !b.instructions.contains { instructions.contains($0) }, "new sets are empty")
        instructions.deinitialize(); values.deinitialize(); blocks.deinitialize()
    }

    // Cloning blocks into another function: the clones' scopes are inlined at the call.
    let inner = w.module.makeScope(loc: w.module.fileLocation("x.swift", line: 1, column: 1), parent: nil, function: c.f)
    let place = w.module.fileLocation("x.swift", line: 2, column: 3, scope: inner)
    _ = c.b.createBranch(to: x)
    var s = NsilInstSpec(.integerLiteralInst)
    s.location = place; s.types = [w.i64.bridged]; s.payload = 5
    _ = c.at(x).ntAppend(w, s)
    c.ret(x)
    let d = w.function("d", [])
    let outer = w.module.makeScope(loc: w.module.fileLocation("y.swift", line: 9, column: 9), parent: nil, function: d.f)
    let cloner = NsilInstCloner(w.module)
    cloner.function = d.f.bridged.node
    cloner.scopes = [:]
    cloner.inlinedAt = outer
    let order = cloner.cloneBlocks(from: c.entry.bridged.obj, to: d.entry.bridged.obj)
    t.check(order.count == 2 && order[0] == c.entry.bridged.obj && order[1] == x.bridged.obj, "blocks in dominance order")
    t.equal(ntCount(d.f.blocks), 2, "cloned blocks")
    if let i = Array(d.f.blocks)[1].instructions.first, let scope = i.bridged.node.nsilLocation.scope?.getAs(NsilDebugScope.self) {
        t.check(scope !== inner && scope.inlinedCallSite === outer && scope.function == SwiftObject(c.f), "the scope is inlined")
        // 48 bytes of NsilInstExtra and 8 for the block: with more than 128 it takes 272 in the guest.
        t.check(MemoryLayout<BridgedSILDebugVariable?>.size <= 72, "a variable has \(MemoryLayout<BridgedSILDebugVariable?>.size) bytes")
        // Copies of scopes go when nothing refers to them any more; `scope` is a location's, with
        // what it refers to itself.
        let m = w.module, loc = m.fileLocation("z.swift", line: 1, column: 1)
        m.freeUnusedScopes(always: true)
        let before = m.copiedScopeCount
        var chain: NsilDebugScope? = nil
        for _ in 0 ..< 1000 { chain = m.makeScopeCopy(loc: loc, parent: chain, function: nil, inlinedAt: chain) }
        do {
            let own = m.makeScopeCopy(loc: loc, parent: chain, function: nil, inlinedAt: nil), variable = m.makeScopeCopy(loc: loc, parent: nil, function: nil, inlinedAt: scope)
            chain = nil
            m.freeUnusedScopes()
            t.equal(m.copiedScopeCount, before + 1002, "a few aren't looked for")
            i.bridged.node.nsilLocation.scope = nsilHeader(own)
            let e = NsilDebugExtra()
            e.variable = BridgedSILDebugVariable()
            e.variable!.debugScope = OptionalBridgedDebugScope(scope: nsilHeader(variable))
            let v = m.makeInst(.debugValueInst, NsilLocation(), operands: [i.bridged.obj], extra: e)
            m.insert(v, in: i.parentBlock.bridged.obj, before: nsilInst(i.bridged.obj).nsilNext)
            m.freeUnusedScopes(always: true)
            t.equal(m.copiedScopeCount, before + 1002, "a location and a variable keep their scopes and all that these refer to")
            t.check(own.parent?.parent != nil && variable.inlinedCallSite === scope && scope.inlinedCallSite === outer, "with their links")
            i.bridged.node.nsilLocation.scope = nsilHeader(scope)
            m.eraseInst(v)
            m.flushDeleted()
        }
        m.freeUnusedScopes(always: true)
        t.equal(m.copiedScopeCount, before, "the others go, a long chain too")
        t.check(scope.inlinedCallSite === outer && inner.function == SwiftObject(c.f), "a client's own scope stays")
    } else { t.check(false, "the clone has a scope") }
    t.equal(d.verify(), "", "the clone verifies")

    let e = w.function("e", [(w.c, .Direct_Owned)], [(w.c, .Owned)])
    let moved = e.b.bridged.createMoveValue(e.args(0).bridged, true, false, true).instruction as! MoveValueInst
    t.check(moved.isLexical && moved.isFromVarDecl && !moved.hasPointerEscape, "move_value's flags")
    _ = e.b.createReturn(of: moved)
}
