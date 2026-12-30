// What upstream has in C++ and lib/silopt in Swift, one by one: closures, casts, calls with
// array semantics, names of specialised functions; and the passes that depend on them.

/// A thin function (Int, C) -> Int that adds the object's field to its argument, to be a
/// closure's body. The closure owns the object.
private func stClosureBody(_ w: NtWorld, _ name: String, _ capture: BridgedArgumentConvention = .Direct_Guaranteed) -> NtFunction {
    let f = w.function(name, [(w.int, .Direct_Unowned), (w.c, capture)], [(w.int, .Unowned)])
    let owned = capture == .Direct_Owned
    let object: Value = owned ? f.b.createBeginBorrow(of: f.args(1)) : f.args(1)
    let x = f.b.createLoad(fromAddress: f.b.createRefElementAddrForTest(object, fieldIndex: 0, w), ownership: .trivial)
    let sum = f.b.createBuiltinBinaryFunction(name: "add", operandType: w.i64, resultType: w.i64, arguments: [
        f.b.createStructExtract(struct: f.args(0), fieldIndex: 0), f.b.createStructExtract(struct: x, fieldIndex: 0)])
    if owned { f.b.createEndBorrow(of: object); f.b.createDestroyValue(operand: f.args(1)) }
    _ = f.b.createReturn(of: f.b.createStruct(type: w.int, elements: [sum]))
    return f
}

private extension Builder {
    func closure(_ body: NtFunction, _ captures: [Value], onStack: Bool = false) -> PartialApplyInst {
        createPartialApply(function: createFunctionRef(body.f), substitutionMap: SubstitutionMap(), capturedArguments: captures,
                           calleeConvention: .directGuaranteed, hasUnknownResultIsolation: false, isOnStack: onStack, isNested: true,
                           executionSemantics: nil)
    }
}

func stTestClosures(_ t: Tests, _ w: NtWorld) {
    t.section("closures")
    w.module.stage = .Canonical      // in raw SIL a borrowed closure stays
    let body = stClosureBody(w, "body"), eats = stClosureBody(w, "eats", .Direct_Owned)
    func fold(_ f: NtFunction) -> String {
        stPass(w, f.f) { f, c in
            let made = f.instructions.first(where: { $0 is PartialApplyInst })! as! PartialApplyInst
            _ = BridgedPassContext(c._bridged).tryOptimizeApplyOfPartialApply(made.bridged)
            _ = BridgedPassContext(c._bridged).tryDeleteDeadClosure(made.bridged, true)
        }
    }
    for (name, callee, onStack) in [("heap", body, false), ("heapOwned", eats, false), ("stack", body, true)] {
        let f = w.function(name, [(w.int, .Direct_Unowned), (w.c, onStack ? .Direct_Guaranteed : .Direct_Owned)], [(w.int, .Unowned)])
        do {
            let p = f.b.closure(callee, [f.args(1)], onStack: onStack)
            let b = f.b.createBeginBorrow(of: p)
            let x = f.b.createApply(function: b, SubstitutionMap(), arguments: [f.args(0)])
            let y = f.b.createApply(function: b, SubstitutionMap(), arguments: [x])
            f.b.createEndBorrow(of: b)
            f.b.createDestroyValue(operand: p)
            _ = f.b.createReturn(of: y)
        }
        t.equal(fold(f), "", name + ": verifies")
        let direct = "CHECK: [[F:%[0-9]+]] = function_ref @\(callee.f.name.string)\nCHECK-NOT: partial_apply\n"
            + "CHECK: [[X:%[0-9]+]] = apply [[F]] {{.*}}, %0 : $Int, %\nCHECK: [[Y:%[0-9]+]] = apply [[F]] {{.*}}, [[X]] : $Int, %\n"
        stExpect(t, f.f, direct + (onStack ? "CHECK-NOT: destroy_value\n" : "CHECK: destroy_value\n") + "CHECK: return [[Y]]", name + ": direct calls")
    }

    // A call on one way only. The object dies on both.
    let g = w.function("ways", [(w.i1, .Direct_Unowned), (w.int, .Direct_Unowned), (w.c, .Direct_Owned)], [(w.int, .Unowned)])
    do {
        let yes = g.block(), no = g.block(), end = g.block()
        let p = g.b.closure(body, [g.args(2)])
        _ = g.b.createCondBranch(condition: g.args(0), trueBlock: yes, falseBlock: no)
        let x = g.at(yes).createApply(function: p, SubstitutionMap(), arguments: [g.args(1)])
        _ = g.at(yes).createBranch(to: end, arguments: [x])
        _ = g.at(no).createBranch(to: end, arguments: [g.args(1)])
        let phi = end.addArgument(type: w.int, ownership: .none, g.context)
        g.at(end).createDestroyValue(operand: p)
        _ = g.at(end).createReturn(of: phi)
    }
    t.equal(fold(g), "", "ways: verifies")
    stExpect(t, g.f, "CHECK: cond_br\nCHECK-NOT: partial_apply\nCHECK: apply\nCHECK: return", "ways: a direct call")

    // Closures that nothing calls.
    let h = w.function("dead", [(w.c, .Direct_Owned), (w.i1, .Direct_Unowned)])
    do {
        let a = h.block(), b = h.block()
        let p = h.b.closure(body, [h.args(0)])
        let copy = h.b.createCopyValue(operand: p)
        _ = h.b.createCondBranch(condition: h.args(1), trueBlock: a, falseBlock: b)
        for x in [a, b] {
            h.at(x).createDestroyValue(operand: copy)
            h.at(x).createDestroyValue(operand: p)
        }
        let end = h.block()
        for x in [a, b] { _ = h.at(x).createBranch(to: end) }
        h.ret(end)
    }
    t.equal(fold(h), "", "dead: verifies")
    stExpect(t, h.f, "CHECK: cond_br\nCHECK-NOT: partial_apply\nCHECK-COUNT-2: destroy_value %0\nCHECK-NOT: destroy_value", "dead: the object is destroyed on both ways")
    // A closure that escapes stays.
    let e = w.function("escapes", [(w.c, .Direct_Owned)])
    do {
        let p = e.b.closure(body, [e.args(0)])
        let s = e.b.createAllocStack(p.type)
        e.b.createStore(source: p, destination: s, ownership: .initialize)
        e.b.createDestroyAddr(address: s)
        e.b.createDeallocStack(s)
        e.ret()
    }
    t.equal(fold(e), "", "escapes: verifies")
    stExpect(t, e.f, "CHECK: partial_apply\nCHECK: store", "escapes: nothing changes")
}

/// Passes that make specialised functions: their names and declarations.
func stTestSpecializedFunctions(_ t: Tests, _ w: NtWorld) {
    t.section("specialized functions")
    let body = stClosureBody(w, "body")
    let closureType = BridgedType(w.functionType([(w.int, .Direct_Unowned)], [(w.int, .Unowned)]) {
        $0.representation = .Thick; $0.calleeConvention = .Direct_Guaranteed
    }).type
    // Calls its closure in a loop.
    let callee = w.function("callee", [(closureType, .Direct_Guaranteed), (w.int, .Direct_Unowned), (w.i1, .Direct_Unowned)], [(w.int, .Unowned)])
    do {
        let loop = callee.block(), end = callee.block()
        _ = callee.b.createBranch(to: loop, arguments: [callee.args(1)])
        let phi = loop.addArgument(type: w.int, ownership: .none, callee.context)
        let x = callee.at(loop).createApply(function: callee.args(0), SubstitutionMap(), arguments: [phi])
        let back = callee.block()
        _ = callee.at(loop).createCondBranch(condition: callee.args(2), trueBlock: back, falseBlock: end)
        _ = callee.at(back).createBranch(to: loop, arguments: [x])
        _ = callee.at(end).createReturn(of: x)
    }
    let f = w.function("caller", [(w.int, .Direct_Unowned), (w.c, .Direct_Owned), (w.i1, .Direct_Unowned)], [(w.int, .Unowned)])
    do {
        let p = f.b.closure(body, [f.args(1)])
        let x = f.b.createApply(function: f.b.createFunctionRef(callee.f), SubstitutionMap(), arguments: [p, f.args(0), f.args(2)])
        f.b.createDestroyValue(operand: p)
        _ = f.b.createReturn(of: x)
    }
    // Closures of constants.
    let adds = w.function("adds", [(w.int, .Direct_Unowned), (w.int, .Direct_Unowned)], [(w.int, .Unowned)])
    do {
        let sum = adds.b.createBuiltinBinaryFunction(name: "add", operandType: w.i64, resultType: w.i64, arguments: [
            adds.b.createStructExtract(struct: adds.args(0), fieldIndex: 0), adds.b.createStructExtract(struct: adds.args(1), fieldIndex: 0)])
        _ = adds.b.createReturn(of: adds.b.createStruct(type: w.int, elements: [sum]))
    }
    let g = w.function("constant", [], [(closureType, .Owned)])
    do {
        let five = g.b.createStruct(type: w.int, elements: [w.literal(g, 5)])
        _ = g.b.createReturn(of: g.b.closure(adds, [five]))
    }
    let before = ntCount(w.module.functions)
    t.equal(stRun(w, ["closure-specialization", "constant-capture-propagation"]), "", "no errors")
    t.equal(ntCount(w.module.functions) - before, 2, "new functions")
    stExpect(t, f.f, "CHECK-NOT: partial_apply\nCHECK: [[F:%[0-9]+]] = function_ref @[[N:\\$s[A-Za-z0-9_]*callee[A-Za-z0-9_]*]]\nCHECK: apply [[F]]", "the caller calls the specialised function")
    stExpect(t, g.f, "CHECK-NOT: partial_apply\nCHECK: thin_to_thick_function", "a closure without a context")
    var names: [String] = []
    for x in w.module.functions where x.name.string != "callee" && ntHas(x.name.string, "callee") { names.append(x.name.string) }
    if names.count == 1, let s = w.module.function(named: names[0]) {
        stExpect(t, s, "CHECK-NOT: partial_apply\nCHECK: function_ref @body\nCHECK: apply", "the specialised function calls the closure's body")
        t.check(s.linkage == .shared && s.hasOwnership, "its declaration")
    } else { t.check(false, "one specialised function", "\(names.count)") }
    // The same call again finds the function that is there.
    let again = ntCount(w.module.functions)
    let f2 = w.function("caller2", [(w.int, .Direct_Unowned), (w.c, .Direct_Owned), (w.i1, .Direct_Unowned)], [(w.int, .Unowned)])
    do {
        let p = f2.b.closure(body, [f2.args(1)])
        let x = f2.b.createApply(function: f2.b.createFunctionRef(callee.f), SubstitutionMap(), arguments: [p, f2.args(0), f2.args(2)])
        f2.b.createDestroyValue(operand: p)
        _ = f2.b.createReturn(of: x)
    }
    t.equal(stRun(w, ["closure-specialization"]), "", "no errors the second time")
    t.equal(ntCount(w.module.functions) - again, 1, "only the new caller")
}

func stTestCasts(_ t: Tests, _ w: NtWorld) {
    t.section("casts")
    let f = w.function("f", []).f.bridged
    func classify(_ a: Type, _ b: Type, exact: Bool = false) -> BridgedDynamicCastResult {
        classifyDynamicCastBridged(a.bridged.getCanType(), b.bridged.getCanType(), f, exact)
    }
    let other = BridgedType(w.ast.nominalType(w.ast.makeClass("Other", in: w.main))).type
    t.check(classify(w.d, w.c) == .willSucceed, "to a superclass")
    t.check(classify(w.c, w.d) == .maySucceed, "to a subclass")
    t.check(classify(w.c, w.d, exact: true) == .willFail, "to a subclass of the exact class")
    t.check(classify(w.c, other) == .willFail, "to an unrelated class")
    t.check(classify(w.int, w.int) == .willSucceed, "to the same type")
    t.check(classify(w.int, w.pair) == .willFail, "to another struct")
    t.check(classify(w.c, w.optC) == .willSucceed, "into an Optional")
    t.check(classify(w.optC, w.c) == .maySucceed, "out of an Optional")
    t.check(classify(w.int, w.c) != .willSucceed, "a struct to a class")
}

/// array.get_count of an array that is loaded in a loop goes in front of the loop.
func stTestArrayCalls(_ t: Tests, _ w: NtWorld) {
    t.section("array calls")
    let count = w.function("getCount", [(w.pair, .Direct_Guaranteed)], [(w.int, .Unowned)]) { $0.representation = .Method; $0.hasSelf = true }
    count.f.bridged.node.nsilSemanticsAttrs = [w.ast.identifier("array.get_count").str()]
    let f = w.function("f", [(w.pair, .Indirect_In_Guaranteed), (w.i1, .Direct_Unowned)], [(w.int, .Unowned)])
    do {
        let loop = f.block(), back = f.block(), end = f.block()
        _ = f.b.createBranch(to: loop)
        let l = f.at(loop).createLoadBorrow(fromAddress: f.args(0))
        let n = f.at(loop).createApply(function: f.at(loop).createFunctionRef(count.f), SubstitutionMap(), arguments: [l])
        f.at(loop).createEndBorrow(of: l)
        _ = f.at(loop).createCondBranch(condition: f.args(1), trueBlock: back, falseBlock: end)
        _ = f.at(back).createBranch(to: loop)
        _ = f.at(end).createReturn(of: n)
    }
    var kind = ArrayCallKind.none, can = false
    let errors = stPass(w, f.f) { f, c in
        let call = f.instructions.first(where: { $0 is ApplyInst })!
        kind = BridgedPassContext.getArraySemanticsCallKind(call.bridged)
        can = BridgedPassContext(c._bridged).canHoistArraySemanticsCall(call.bridged, f.entryBlock.terminator.bridged)
        if can { BridgedPassContext(c._bridged).hoistArraySemanticsCall(call.bridged, f.entryBlock.terminator.bridged) }
        c.notifyInstructionsChanged()
        c.notifyCallsChanged()
    }
    t.equal(errors, "", "verifies")
    t.check(kind == .getCount && can, "the call is known")
    stExpect(t, f.f, "CHECK: bb0(\nCHECK: load_borrow\nCHECK: function_ref @getCount\nCHECK: [[N:%[0-9]+]] = apply\nCHECK: end_borrow\nCHECK: br bb1\nCHECK-NOT: apply\nCHECK: return [[N]]", "the call is in front of the loop")
}
