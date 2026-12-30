// Passes on functions built by hand, and the pass manager. The results are compared by
// FileCheck patterns on nsilDescribe's text. The functions are built in `do` blocks: no
// variable may hold an instruction that a pass erases (lib/nativesil/README.md).

/// Runs passes on everything in the module with all checks on; the errors, joined.
@discardableResult
func stRun(_ w: NtWorld, _ passes: [String], _ configure: (inout SoptOptions) -> Void = { _ in }) -> String {
    var o = SoptOptions()
    o.verifyEach = true
    configure(&o)
    let m = SoptPassManager(w.module, o)
    _ = m.verifyModule()
    var r = ""
    for u in m.run(named: passes) { r += "no pass \(u); " }
    for e in m.errors { r += "\(e.pass) @\(e.function): \(e.message); " }
    return r
}

/// Runs a closure as a function pass on `f`.
func stPass(_ w: NtWorld, _ f: Function, _ run: @escaping (Function, FunctionPassContext) -> ()) -> String {
    var o = SoptOptions()
    o.verifyEach = true
    let m = SoptPassManager(w.module, o)
    m.runPass(FunctionPass(name: "test-pass", run), on: f)
    var r = ""
    for e in m.errors { r += "\(e.function): \(e.message); " }
    return r
}

func stExpect(_ t: Tests, _ f: Function, _ checks: String, _ label: String) {
    let text = nsilDescribe(f.bridged)
    if let e = StFileCheck(Array(checks.utf8), StFileCheck.Options()).run(Array(text.utf8)) { t.check(false, label, e + "\n" + text) }
    else { t.check(true, label) }
}

extension NtWorld {
    func literal(_ f: NtFunction, _ v: Int) -> Value { f.b.createIntegerLiteral(v, type: i64) }
}

func stTestSimplification(_ t: Tests, _ w: NtWorld) {
    t.section("simplification")
    // (3 + 4) with overflow checks.
    let f = w.function("fold", [], [(w.i64, .Unowned)])
    do {
        let b = f.b
        let pair = BridgedType(w.ast.tupleType([w.i64.bridged.ast, w.i1.bridged.ast])).type
        let add = b.createBuiltinBinaryFunction(name: "sadd_with_overflow", operandType: w.i64, resultType: pair,
                                                arguments: [w.literal(f, 3), w.literal(f, 4), b.createBoolLiteral(true)])
        let sum = b.createTupleExtract(tuple: add, elementIndex: 0), overflow = b.createTupleExtract(tuple: add, elementIndex: 1)
        _ = b.createCondFail(condition: overflow, message: "overflow")
        _ = b.createReturn(of: sum)
    }
    t.equal(stRun(w, ["simplification"]), "", "no errors")
    stExpect(t, f.f, "CHECK: bb0:\nCHECK-NOT: builtin\nCHECK-NOT: cond_fail\nCHECK: [[R:%[0-9]+]] = integer_literal 7 : $Builtin.Int64\nCHECK-NOT: tuple\nCHECK: return [[R]]", "constant folding")

    // A branch on a constant, and the block that is left.
    let g = w.function("branch", [(w.i64, .Direct_Unowned)], [(w.i64, .Unowned)])
    do {
        let yes = g.block(), no = g.block()
        _ = g.b.createCondBranch(condition: g.b.createBoolLiteral(true), trueBlock: yes, falseBlock: no)
        _ = g.at(yes).createReturn(of: g.args(0))
        _ = g.at(no).createFixLifetime(operand: g.at(no).createIntegerLiteral(0, type: w.i64))
        _ = g.at(no).createUnreachable()
    }
    t.equal(stRun(w, ["simplification"]), "", "no errors")
    stExpect(t, g.f, "CHECK: sil @branch\nCHECK-NOT: cond_br\nCHECK-NOT: integer_literal 0\nCHECK: return %0", "a branch on a constant")

    // Struct and its field.
    let h = w.function("fields", [(w.i64, .Direct_Unowned)], [(w.i64, .Unowned)])
    do {
        let s = h.b.createStruct(type: w.int, elements: [h.args(0)])
        _ = h.b.createReturn(of: h.b.createStructExtract(struct: s, fieldIndex: 0))
    }
    t.equal(stRun(w, ["simplification"]), "", "no errors")
    stExpect(t, h.f, "CHECK: bb0\nCHECK-NOT: struct\nCHECK: return %0", "a field of a new struct")

    // Turned off by name, and by the number of passes.
    let k = w.function("off", [(w.i64, .Direct_Unowned)], [(w.i64, .Unowned)])
    do {
        let s2 = k.b.createStruct(type: w.int, elements: [k.args(0)])
        _ = k.b.createReturn(of: k.b.createStructExtract(struct: s2, fieldIndex: 0))
    }
    stRun(w, ["simplification"]) { $0.disabledPasses = ["simplification"] }
    stExpect(t, k.f, "CHECK: struct_extract", "a disabled pass")
    stRun(w, ["simplification"]) { $0.maxPasses = 0 }
    stExpect(t, k.f, "CHECK: struct_extract", "no passes allowed")
    t.equal(stRun(w, ["no-such-pass"]), "no pass no-such-pass; ", "an unknown pass")
}

func stTestMemoryPasses(_ t: Tests, _ w: NtWorld) {
    t.section("memory")
    // Two stores, the first of them dead; then a load of what was stored.
    let f = w.function("stores", [(w.int, .Direct_Unowned), (w.int, .Direct_Unowned), (w.int, .Indirect_Inout)], [(w.int, .Unowned)])
    do {
        let b = f.b
        b.createStore(source: f.args(0), destination: f.args(2), ownership: .trivial)
        b.createStore(source: f.args(1), destination: f.args(2), ownership: .trivial)
        _ = b.createReturn(of: b.createLoad(fromAddress: f.args(2), ownership: .trivial))
    }
    t.equal(stRun(w, ["dead-store-elimination"]), "", "no errors")
    stExpect(t, f.f, "CHECK: bb0\nCHECK-NOT: store [trivial] %0\nCHECK: store [trivial] %1{{.*}}, %2\nCHECK: load", "a dead store")
    t.equal(stRun(w, ["redundant-load-elimination"]), "", "no errors")
    stExpect(t, f.f, "CHECK: store [trivial] %1\nCHECK-NOT: load\nCHECK: return %1", "a load of a stored value")

    // The same over blocks: both ways store.
    let g = w.function("diamond", [(w.i1, .Direct_Unowned), (w.int, .Direct_Unowned), (w.int, .Direct_Unowned), (w.int, .Indirect_Inout)],
                       [(w.int, .Unowned)])
    do {
        let left = g.block(), right = g.block(), join = g.block()
        _ = g.b.createCondBranch(condition: g.args(0), trueBlock: left, falseBlock: right)
        g.at(left).createStore(source: g.args(1), destination: g.args(3), ownership: .trivial)
        _ = g.at(left).createBranch(to: join)
        g.at(right).createStore(source: g.args(2), destination: g.args(3), ownership: .trivial)
        _ = g.at(right).createBranch(to: join)
        _ = g.at(join).createReturn(of: g.at(join).createLoad(fromAddress: g.args(3), ownership: .trivial))
    }
    t.equal(stRun(w, ["redundant-load-elimination"]), "", "no errors")
    stExpect(t, g.f, "CHECK: br %1{{.*}}, [[J:bb[0-9]+]]\nCHECK: br %2{{.*}}, [[J]]\nCHECK-NOT: load\nCHECK: return", "a load of either value")

    // An owned value through a stack location.
    let h = w.function("temporary", [(w.c, .Indirect_In_Guaranteed)], [(w.c, .Owned)])
    do {
        let stack = h.b.createAllocStack(w.c)
        h.b.createCopyAddr(from: h.args(0), to: stack, takeSource: false, initializeDest: true)
        let v = h.b.createLoad(fromAddress: stack, ownership: .copy)
        h.b.createDestroyAddr(address: stack)
        h.b.createDeallocStack(stack)
        _ = h.b.createReturn(of: v)
    }
    t.equal(stRun(w, ["temp-rvalue-elimination"]), "", "no errors")
    stExpect(t, h.f, "CHECK: bb0\nCHECK-NOT: alloc_stack\nCHECK: load [copy] %0\nCHECK-NOT: dealloc_stack\nCHECK: return", "a temporary copy")

    // The same computation twice.
    let k = w.function("twice", [(w.pair, .Direct_Guaranteed)], [(w.int, .Unowned), (w.int, .Unowned)])
    do {
        let x = k.b.createStructExtract(struct: k.args(0), fieldIndex: 1), y = k.b.createStructExtract(struct: k.args(0), fieldIndex: 1)
        let two = BridgedType(w.ast.tupleType([w.int.bridged.ast, w.int.bridged.ast])).type
        _ = k.b.createReturn(of: k.b.createTuple(type: two, elements: [x, y]))
    }
    t.equal(stRun(w, ["common-subexpression-elimination"]), "", "no errors")
    stExpect(t, k.f, "CHECK: [[X:%[0-9]+]] = struct_extract\nCHECK-NOT: struct_extract\nCHECK: tuple [[X]]{{.*}}, [[X]]", "common subexpressions")
}

/// Functions that call each other, for the inliner and the callee analysis.
func stTestCalls(_ t: Tests, _ w: NtWorld) {
    t.section("calls")
    let callee = w.function("callee", [(w.i1, .Direct_Unowned), (w.c, .Direct_Guaranteed)], [(w.c, .Owned)])
    let left = callee.block(), right = callee.block()
    _ = callee.b.createCondBranch(condition: callee.args(0), trueBlock: left, falseBlock: right)
    let end = callee.block()
    for x in [left, right] { _ = callee.at(x).createBranch(to: end, arguments: [callee.at(x).createCopyValue(operand: callee.args(1))]) }
    _ = callee.at(end).createReturn(of: end.addArgument(type: w.c, ownership: .owned, callee.context))

    let f = w.function("caller", [(w.i1, .Direct_Unowned), (w.c, .Direct_Owned)], [(w.c, .Owned)])
    do {
    let borrow = f.b.createBeginBorrow(of: f.args(1))
    let call = f.b.createApply(function: f.b.createFunctionRef(callee.f), SubstitutionMap(), arguments: [f.args(0), borrow])
    f.b.createEndBorrow(of: borrow)
    f.b.createDestroyValue(operand: f.args(1))
    _ = f.b.createReturn(of: call)
    }
    t.equal(stPass(w, f.f) { f, c in
        for i in f.instructions { if let a = i as? ApplyInst { c.inlineFunction(apply: a, mandatoryInline: false); return } }
    }, "", "inlining verifies")
    stExpect(t, f.f, "CHECK: cond_br %0\nCHECK-NOT: apply\nCHECK: copy_value\nCHECK: copy_value\nCHECK-NOT: apply\nCHECK: end_borrow\nCHECK: return", "inlined")
    t.check(f.f.blocks.count(where: { _ in true }) >= 4, "blocks of the callee")
    stExpect(t, callee.f, "CHECK: cond_br\nCHECK: copy_value\nCHECK: copy_value\nCHECK: return", "the callee stays")

    // A coroutine: what follows the yield goes to end_apply.
    let coroutine = w.function("read", [(w.c, .Direct_Guaranteed)]) {
        $0.coroutineKind = 1
        $0.yields = [BridgedParameterInfo(w.int.bridged.getCanType(), .Direct_Unowned)]
    }
    let resume = coroutine.block(), unwind = coroutine.block()
    let address = coroutine.b.createRefElementAddrForTest(coroutine.args(0), fieldIndex: 0, w)
    let loaded = coroutine.b.createLoad(fromAddress: address, ownership: .trivial)
    var spec = NsilInstSpec(.yieldInst)
    spec.operands = [loaded]
    spec.successors = [resume, unwind]
    _ = coroutine.b.ntAppend(w, spec)
    coroutine.at(resume).createFixLifetime(operand: coroutine.args(0))
    coroutine.ret(resume)
    _ = w.module.append(NsilInstSpec(.unwindInst), to: unwind)
    let g = w.function("reader", [(w.c, .Direct_Guaranteed)], [(w.int, .Unowned)])
    do {
    let begin = g.b.createBeginApply(function: g.b.createFunctionRef(coroutine.f), SubstitutionMap(), arguments: [g.args(0)])
    _ = g.b.createEndApply(beginApply: begin)
    _ = g.b.createReturn(of: Array(begin.yieldedValues)[0])
    }
    t.equal(stPass(w, g.f) { f, c in
        for i in f.instructions { if let a = i as? BeginApplyInst { c.inlineFunction(apply: a, mandatoryInline: true); break } }
        _ = c.removeDeadBlocks(in: f)      // without an abort_apply nothing leads to the unwind block
        t.check(c.needBreakInfiniteLoops && c.needCompleteLifetimes, "a pass that erases blocks has to look after loops")
        breakInfiniteLoops(in: f, c)
        completeLifetimes(in: f, c)
    }, "", "inlining a coroutine verifies")
    stExpect(t, g.f, "CHECK: ref_element_addr\nCHECK: [[V:%[0-9]+]] = load\nCHECK-NOT: yield\nCHECK: fix_lifetime %0\nCHECK-NOT: end_apply\nCHECK: return [[V]]", "a coroutine")

    // What is known about a function goes when something of it does, even if the pass only
    // reports something else: the next instruction can be at the same address.
    do {
        let g: Function
        do {
            let h = w.function("forgetful", [(w.int, .Direct_Unowned)], [(w.int, .Unowned)])
            g = h.f
            let next = h.block()
            _ = h.b.createBranch(to: next)
            _ = h.at(next).createReturn(of: h.args(0))
        }
        var o = SoptOptions()
        o.verifyEach = true
        let m = SoptPassManager(w.module, o)
        func analyse() { _ = m.aliasCache(g); _ = m.dominators(g); _ = m.shortestPaths(g) }
        analyse()
        m.runPass(FunctionPass(name: "honest") { f, c in
            let b = Builder(atBeginOf: f.entryBlock, c)
            c.erase(instruction: b.createIntegerLiteral(1, type: w.i64))
            let old = BridgedPassContext(c._bridged).getAliasAnalysis()
            c.updateAnalysis()
            t.check(BridgedPassContext(c._bridged).getAliasAnalysis().aa != old.aa, "the memory of the old alias cache isn't used again in the pass")
        }, on: g)
        t.equal(m.errors.count, 0, "an analysis made after the change is good")
        t.check(m.existingInfo(g)?.alias != nil && m.existingInfo(g)?.dominators != nil, "and stays")
        analyse()
        m.runPass(FunctionPass(name: "silent") { f, c in
            let i = Builder(atBeginOf: f.entryBlock, c).createIntegerLiteral(1, type: w.i64)
            BridgedPassContext(c._bridged).context.clearChanges()
            w.module.eraseInst(SwiftObject(i))
            c.notifyEffectsChanged()
        }, on: g)
        t.check(m.existingInfo(g)?.alias == nil, "no alias cache with freed instructions")
        t.check(m.errors.count == 1 && m.errors[0].pass == "silent", "the pass is found out", "\(m.errors.count)")
        m.clearErrors()
        // What was erased between two runs is none of the first pass's doing.
        analyse()
        w.module.eraseBlock(g.bridged.appendBlock().obj)
        m.run([SoptPass(FunctionPass(name: "early") { f, c in _ = m.dominators(f); _ = m.aliasCache(f); c.notifyEffectsChanged() })])
        t.equal(m.errors.count, 0, "a block that was erased before the first pass")
        analyse()
        m.runPass(FunctionPass(name: "silent blocks") { f, c in
            let b = c.createBlock(after: f.entryBlock)
            BridgedPassContext(c._bridged).context.clearChanges()
            w.module.eraseBlock(b.bridged.obj)
            c.notifyEffectsChanged()
        }, on: g)
        t.check(m.existingInfo(g)?.dominators == nil && m.existingInfo(g)?.shortestPaths == nil, "no tree with freed blocks")
        t.equal(m.errors.count, 1, "that pass, too")
        analyse()
        w.module.eraseBody(g)
        t.check(m.existingInfo(g) == nil, "nothing is known about a body that went")
    }

    // A pass that forgets a call is found out, one that has a reason isn't.
    do {
        let outside = w.module.makeFunction("outside", w.functionType([], []))!, h = w.function("careless", [(w.int, .Direct_Unowned)], [(w.int, .Unowned)])
        func call(_ g: Function) { _ = h.b.createApply(function: h.b.createFunctionRef(g), SubstitutionMap(), arguments: []) }
        for _ in 0 ..< 3 { call(outside) }
        _ = h.b.createReturn(of: h.args(0))
        let m = SoptPassManager(w.module, SoptOptions())
        m.watchesCalls = true
        func first(_ f: Function) -> ApplyInst { f.instructions.first { $0 is ApplyInst } as! ApplyInst }
        m.runPass(FunctionPass(name: "replaces") { f, c in
            let a = first(f)
            _ = Builder(before: a, c).createApply(function: a.callee, SubstitutionMap(), arguments: [])
            c.erase(instruction: a)
        }, on: h.f)
        t.equal(m.lostCalls.count, 0, "a call in place of another")
        m.runPass(FunctionPass(name: "forgets") { f, c in c.erase(instruction: first(f)) }, on: h.f)
        t.check(m.lostCalls.count == 1 && m.lostCalls[0] == ("forgets", "careless", "outside"), "a lost call", "\(m.lostCalls.count)")
        m.runPass(FunctionPass(name: "cuts") { f, c in
            _ = c.splitBlock(after: Builder(before: first(f), c).createUnreachable())
            _ = c.removeDeadBlocks(in: f)
            breakInfiniteLoops(in: f, c)
            completeLifetimes(in: f, c)
        }, on: h.f)
        t.equal(m.lostCalls.count, 1, "calls that nothing reaches")
        m.watchesCalls = false
    }

    // Effects of functions, bottom up.
    t.equal(stRun(w, ["compute-side-effects"]), "", "no errors")
    t.check(callee.f.effects.sideEffects != nil && f.f.effects.sideEffects != nil, "effects are there")
    let pure = callee.f.getSideEffects()
    t.check(!pure.memory.write && !pure.allocates, "effects of the callee")
}

/// The class hierarchy: which methods a call can get to, and calling them directly.
func stTestDevirtualization(_ t: Tests, _ w: NtWorld) {
    t.section("devirtualization")
    let method = BridgedDeclRef(w.ast.makeFunc("m", in: w.classDecl), .function)
    let mC = w.function("C.m", [(w.c, .Direct_Guaranteed)], [(w.int, .Unowned)]) { $0.representation = .Method; $0.hasSelf = true }
    let mD = w.function("D.m", [(w.d, .Direct_Guaranteed)], [(w.int, .Unowned)]) { $0.representation = .Method; $0.hasSelf = true }
    for f in [mC, mD] { _ = f.b.createReturn(of: f.b.createStruct(type: w.int, elements: [w.literal(f, f === mC ? 1 : 2)])) }
    _ = w.module.makeVTable(w.classDecl, entries: [.create(.Normal, false, method, mC.f.bridged)])
    _ = w.module.makeVTable(w.subDecl, entries: [.create(.Override, false, method, mD.f.bridged)])

    func caller(_ name: String, _ type: Type, exact: Bool) -> NtFunction {
        let f = w.function(name, exact ? [] : [(type, .Direct_Guaranteed)], [(w.int, .Unowned)])
        let object: Value
        if exact {
            let made = f.b.createAllocRef(type, tailAllocatedTypes: TypeArray(bridged: BridgedSILTypeArray([])), tailAllocatedCounts: [])
            object = type == w.c ? made : f.b.createUpcast(from: made, to: w.c)
        } else { object = f.args(0) }
        let borrow: Value = exact ? f.b.createBeginBorrow(of: object) : object
        var s = NsilInstSpec(.classMethodInst)
        s.operands = [borrow]
        s.types = [BridgedType(mC.f.bridged.node.nsilType)]
        s.member = method
        let m = f.b.ntAppend(w, s) as! ClassMethodInst
        let a = f.b.createApply(function: m, SubstitutionMap(), arguments: [borrow])
        if exact { f.b.createEndBorrow(of: borrow); f.b.createDestroyValue(operand: object) }
        _ = f.b.createReturn(of: a)
        return f
    }
    let any = caller("callAny", w.c, exact: false), exactC = caller("callC", w.c, exact: true), exactD = caller("callD", w.c, exact: true)
    _ = exactD
    let exactSub = caller("callSub", w.d, exact: true)
    func tryAll(_ f: NtFunction) -> String {
        stPass(w, f.f) { f, c in
            for i in f.instructions { if let a = i as? ApplyInst { _ = c.tryDevirtualize(apply: a, isMandatory: false); return } }
        }
    }
    t.equal(tryAll(any) + tryAll(exactC) + tryAll(exactSub), "", "verifies")
    stExpect(t, any.f, "CHECK: [[M:%[0-9]+]] = class_method\nCHECK: apply [[M]]", "a call that can go to both")
    stExpect(t, exactC.f, "CHECK: alloc_ref\nCHECK: [[F:%[0-9]+]] = function_ref @C.m\nCHECK: apply [[F]]", "the class is known")
    stExpect(t, exactSub.f, "CHECK: alloc_ref\nCHECK: [[F:%[0-9]+]] = function_ref @D.m\nCHECK: apply [[F]]", "the subclass is known")
}

/// What the manager keeps, forgets and repeats.
func stTestManager(_ t: Tests, _ w: NtWorld) {
    t.section("pass manager")
    let f = w.function("f", [(w.i1, .Direct_Unowned)]), g = w.function("g", [(w.i1, .Direct_Unowned)])
    for x in [f, g] {
        let a = x.block(), b = x.block()
        _ = x.b.createCondBranch(condition: x.args(0), trueBlock: a, falseBlock: b)
        x.ret(a)
        x.ret(b)
    }
    let m = SoptPassManager(w.module)
    var log = ""
    m.didRun = { name, f, changed in log += name + (f.map { "(" + $0.name.string + ")" } ?? "") + (changed ? "! " : " ") }
    var runs = 0
    let look = FunctionPass(name: "look") { f, c in
        runs += 1
        _ = c.dominatorTree
        _ = c.loopTree
        _ = c.postDominatorTree
        _ = c.deadEndBlocks
    }
    let change = FunctionPass(name: "change") { f, c in
        if f.name.string == "g" { return }
        let b = f.entryBlock.successors[0]
        let d = b.dominates(f.entryBlock, c.dominatorTree)
        _ = c.splitBlock(before: b.terminator)
        Builder(atEndOf: b, location: f.location, c).createBranch(to: b.next!)
        if d { fatalError("dominance") }
    }
    m.runPass(look, on: f.f)
    let before = m.dominators(f.f)
    m.runPass(look, on: f.f)
    t.equal(runs, 1, "a pass that changed nothing does not run again")
    t.check(m.dominators(f.f) === before, "the tree is kept")
    m.runPass(change, on: f.f)
    t.check(m.dominators(f.f) !== before, "a new tree after a change of branches")
    m.runPass(look, on: f.f)
    t.equal(runs, 2, "it runs again after a change")
    t.equal(log, "look(f) change(f)! look(f) ", "what ran")
    t.equal(m.staleAnalyses(f.f).count, 0, "no analysis is stale")

    // A change behind the manager's back is found.
    let last = Array(f.f.blocks)[1]
    _ = f.context.splitBlock(before: last.terminator)
    _ = f.at(last).createBranch(to: last.next!)
    let stale = m.staleAnalyses(f.f)
    t.check(stale.contains("dominator tree") && stale.contains("post-dominator tree"), "stale analyses", stale.joined(separator: ", "))

    // The verifier finds what passes can break.
    func broken(_ name: String, _ what: String, _ make: (NtFunction) -> Void) {
        let x = w.function(name, [(w.c, .Direct_Owned), (w.i1, .Direct_Unowned)])
        make(x)
        let all = soptVerify(x.f, m).joined(separator: "; ")
        t.check(soptContains(all, what), "verifier: " + what, all)
    }
    broken("leak", "never consumed") { $0.ret() }
    broken("twice", "consumed twice") { x in x.b.createDestroyValue(operand: x.args(0)); x.b.createDestroyValue(operand: x.args(0)); x.ret() }
    broken("after", "after its end") { x in x.b.createDestroyValue(operand: x.args(0)); x.b.createFixLifetime(operand: x.args(0)); x.ret() }
    broken("half", "leaks on one way") { x in
        let a = x.block(), b = x.block()
        _ = x.b.createCondBranch(condition: x.args(1), trueBlock: a, falseBlock: b)
        x.at(a).createDestroyValue(operand: x.args(0))
        x.ret(a); x.ret(b)
    }
    broken("loop", "consumed again") { x in
        let a = x.block(), b = x.block()
        _ = x.b.createBranch(to: a)
        x.at(a).createDestroyValue(operand: x.args(0))
        _ = x.at(a).createCondBranch(condition: x.args(1), trueBlock: a, falseBlock: b)
        x.ret(b)
    }
    broken("dominance", "does not dominate") { x in
        let a = x.block(), b = x.block()
        _ = x.b.createCondBranch(condition: x.args(1), trueBlock: a, falseBlock: b)
        let v = x.at(a).createIntegerLiteral(1, type: w.i64)
        x.at(a).createDestroyValue(operand: x.args(0)); x.ret(a)
        x.at(b).createFixLifetime(operand: v)
        x.at(b).createDestroyValue(operand: x.args(0)); x.ret(b)
    }
    broken("stack", "is not that of the last allocation") { x in
        let s = x.b.createAllocStack(w.int), u = x.b.createAllocStack(w.int)
        x.b.createDeallocStack(s); x.b.createDeallocStack(u)
        x.b.createDestroyValue(operand: x.args(0)); x.ret()
    }
    broken("open", "is not deallocated") { x in _ = x.b.createAllocStack(w.int); x.b.createDestroyValue(operand: x.args(0)); x.ret() }

    // ... and the stack is put in order again.
    guard let s = w.module.function(named: "stack") else { t.check(false, "the function is there"); return }
    let changed = soptFixStackNesting(s.bridged)
    t.check(changed == .instructions && soptVerify(s, m).isEmpty, "stack nesting is fixed", soptVerify(s, m).joined(separator: "; "))
}

/// Ownership SSA to retains and releases.
func stTestLowering(_ t: Tests, _ w: NtWorld) {
    t.section("ownership lowering")
    let f = w.function("lower", [(w.c, .Direct_Guaranteed), (w.c, .Indirect_Inout)], [(w.c, .Owned)])
    do {
        let copy = f.b.createCopyValue(operand: f.args(0)), borrow = f.b.createBeginBorrow(of: copy)
        _ = f.b.createLoad(fromAddress: f.b.createRefElementAddrForTest(borrow, fieldIndex: 0, w), ownership: .trivial)
        f.b.createEndBorrow(of: borrow)
        let old = f.b.createLoad(fromAddress: f.args(1), ownership: .copy)
        _ = f.b.createStore(source: copy, destination: f.args(1), ownership: .assign)
        _ = f.b.createReturn(of: old)
    }
    // Something used and given back at once.
    let g = w.function("short", [(w.pair, .Direct_Guaranteed)])
    do {
        let copy = g.b.createCopyValue(operand: g.args(0)), parts = g.b.createDestructureStruct(struct: copy)
        g.b.createFixLifetime(operand: parts.results[0])
        g.b.createDestroyValue(operand: parts.results[0])
        g.ret()
    }
    let caller = w.function("lowered", [(w.pair, .Direct_Guaranteed)])
    do { _ = caller.b.createApply(function: caller.b.createFunctionRef(g.f), SubstitutionMap(), arguments: [caller.args(0)]); caller.ret() }
    t.equal(stRun(w, ["ownership-model-eliminator"]), "", "no errors")
    t.check(!f.f.hasOwnership && !g.f.hasOwnership && !caller.f.hasOwnership, "no function has ownership")
    stExpect(t, f.f, """
        CHECK: strong_retain %0
        CHECK-NOT: borrow
        CHECK: [[OLD:%[0-9]+]] = load %1
        CHECK-NEXT: strong_retain [[OLD]]
        CHECK-NEXT: [[LAST:%[0-9]+]] = load %1
        CHECK-NEXT: store %0 : $C, %1
        CHECK-NEXT: strong_release [[LAST]]
        CHECK-NEXT: return [[OLD]]
        """, "copies, a borrow and an assignment")
    stExpect(t, g.f, "CHECK: retain_value %0\nCHECK: [[A:%[0-9]+]] = struct_extract #0 %0\nCHECK: fix_lifetime [[A]]\nCHECK-NEXT: strong_release [[A]]", "destructure")

    // A body with ownership that is inlined into a function without.
    let h = w.function("callee", [(w.c, .Direct_Guaranteed)])
    do {
        let copy = h.b.createCopyValue(operand: h.args(0))
        h.b.createFixLifetime(operand: copy); h.b.createDestroyValue(operand: copy); h.ret()
    }
    let into = w.function("into", [(w.c, .Direct_Guaranteed)])
    do { _ = into.b.createApply(function: into.b.createFunctionRef(h.f), SubstitutionMap(), arguments: [into.args(0)]); into.ret() }
    into.f.bridged.node.flags.remove(.hasOwnership)
    t.equal(stPass(w, into.f) { f, c in
        for i in f.instructions { if let a = i as? ApplyInst { c.inlineFunction(apply: a, mandatoryInline: true); return } }
    }, "", "inlined")
    stExpect(t, into.f, "CHECK: strong_retain %0\nCHECK: fix_lifetime %0\nCHECK: release_value %0\nCHECK-NOT: apply", "a lowered body")
}

/// The pipelines name passes that exist here or are known to be C++ upstream.
func stTestPipelines(_ t: Tests, _ w: NtWorld) {
    t.section("pipelines")
    let all = soptAllPasses()
    var seen: Set<String> = [], twice = ""
    for p in all where !seen.insert(p.name).inserted { twice += p.name + " " }
    t.equal(twice, "", "names are unique")
    for n in soptOwnershipPasses + soptLoweredPasses { t.check(seen.contains(String(BridgedStringRef(n))), "ownership of a pass that is here") }
    let f = w.function("f", [(w.c, .Direct_Guaranteed)], [(w.int, .Unowned)])
    f.f.nsilLinkage = .Public
    do {
        let copy = f.b.createCopyValue(operand: f.args(0)), borrow = f.b.createBeginBorrow(of: copy)
        let v = f.b.createLoad(fromAddress: f.b.createRefElementAddrForTest(borrow, fieldIndex: 0, w), ownership: .trivial)
        f.b.createEndBorrow(of: borrow)
        f.b.createDestroyValue(operand: copy)
        _ = f.b.createReturn(of: v)
    }
    var o = SoptOptions()
    o.verifyEach = true
    let m = SoptPassManager(w.module, o)
    var used: Set<String> = []
    m.didRun = { n, _, _ in used.insert(n) }
    let missing = m.run(pipelines: SoptPipelines.diagnostic(optimizing: true)) + m.run(pipelines: SoptPipelines.performance())
        + m.run(pipelines: SoptPipelines.lowering())
    t.check(m.errors.isEmpty, "no errors", m.errors.first?.message ?? "")
    t.check(missing.contains("outliner") && !missing.contains("cow-opts") && !missing.contains("semantic-arc-opts") && !missing.contains("devirtualizer") && !missing.contains("sroa") && !missing.contains("dce") && !missing.contains("simplify-cfg") && !missing.contains("sil-combine") && !missing.contains("ownership-model-eliminator") && !missing.contains("simplification"), "missing passes")
    t.check(used.count > 40, "passes ran", "\(used.count)")
    stExpect(t, f.f, "CHECK-NOT: copy_value\nCHECK: ref_element_addr\nCHECK: load\nCHECK-NOT: destroy_value\nCHECK: return", "a copy is not needed")
}
