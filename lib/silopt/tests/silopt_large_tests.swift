// Time on large functions: each pass on one of n and one of 4n instructions. A pass whose
// time grows much faster than the function is not usable on real programs, whose largest
// functions have 60,000 instructions.

/// A function like real code: loops with branches in them, loads and stores of fields,
/// copies and borrows of a class, arithmetic, and calls.
private func stMakeLarge(_ w: NtWorld, _ name: String, _ rounds: Int) -> (f: NtFunction, instructions: Int) {
    let callee = w.module.function(named: "opaque")
    let callee2 = callee ?? w.function("opaque", [(w.c, .Direct_Guaranteed), (w.int, .Direct_Unowned)], [(w.int, .Unowned)]).f
    if callee == nil {
        // Only a declaration: nobody knows what it does.
        w.module.eraseBody(callee2)
    }
    let f = w.function(name, [(w.c, .Direct_Guaranteed), (w.i1, .Direct_Unowned), (w.int, .Direct_Unowned)], [(w.int, .Unowned)])
    var at = f.entry
    var value: Value = f.args(2)
    let stack = f.b.createAllocStack(w.int)
    f.at(at).createStore(source: value, destination: stack, ownership: .trivial)
    for i in 0 ..< rounds {
        let header = f.block(), left = f.block(), right = f.block(), latch = f.block(), exit = f.block()
        let b = f.at(at)
        let copy = b.createCopyValue(operand: f.args(0)), borrow = b.createBeginBorrow(of: copy)
        let address = b.createRefElementAddrForTest(borrow, fieldIndex: 0, w)
        let x = b.createLoad(fromAddress: address, ownership: .trivial)
        b.createStore(source: x, destination: stack, ownership: .trivial)
        if i % 4 == 0 {
            let r = b.createFunctionRef(callee2)
            value = b.createApply(function: r, SubstitutionMap(), arguments: [borrow, x])
        }
        b.createEndBorrow(of: borrow)
        b.createDestroyValue(operand: copy)
        _ = b.createBranch(to: header, arguments: [value])
        let phi = header.addArgument(type: w.int, ownership: .none, f.context)
        let h = f.at(header)
        let y = h.createLoad(fromAddress: stack, ownership: .trivial)
        let raw = h.createStructExtract(struct: phi, fieldIndex: 0), raw2 = h.createStructExtract(struct: y, fieldIndex: 0)
        let sum = h.createBuiltinBinaryFunction(name: "add", operandType: w.i64, resultType: w.i64, arguments: [raw, raw2])
        let next = h.createStruct(type: w.int, elements: [sum])
        _ = h.createCondBranch(condition: f.args(1), trueBlock: left, falseBlock: right)
        f.at(left).createStore(source: next, destination: stack, ownership: .trivial)
        _ = f.at(left).createBranch(to: latch)
        f.at(right).createStore(source: y, destination: stack, ownership: .trivial)
        _ = f.at(right).createBranch(to: latch)
        let back = f.block()
        _ = f.at(latch).createCondBranch(condition: f.args(1), trueBlock: back, falseBlock: exit)
        _ = f.at(back).createBranch(to: header, arguments: [next])
        value = next
        at = exit
    }
    f.at(at).createDeallocStack(stack)
    _ = f.at(at).createReturn(of: value)
    return (f, f.f.instructions.count(where: { _ in true }))
}

/// Many objects alive at a time, and calls that may do anything to each of them.
private func stMakeNested(_ w: NtWorld, _ name: String, _ n: Int) -> Int {
    let callee = w.function("opaque2", [], [(w.int, .Unowned)]).f
    w.module.eraseBody(callee)
    let f = w.function(name, [(w.c, .Direct_Guaranteed)], [])
    let borrow = f.b.createBeginBorrow(of: f.args(0))
    let field = f.b.createRefElementAddrForTest(borrow, fieldIndex: 1, w)
    let r = f.b.createFunctionRef(callee)
    var objects: [Value] = []
    for _ in 0 ..< n {
        objects.append(f.b.createLoad(fromAddress: field, ownership: .copy))
        f.b.createApply(function: r, SubstitutionMap(), arguments: [])
    }
    for o in objects { f.b.createDestroyValue(operand: o); f.b.createApply(function: r, SubstitutionMap(), arguments: []) }
    f.b.createEndBorrow(of: borrow)
    f.ret()
    return f.f.instructions.count(where: { _ in true })
}

/// They do nothing before ownership is lowered.
private let stAfterOwnership = ["arc-sequence-opts", "retain-sinking", "release-hoisting", "late-release-hoisting", "deadobject-elim"]

/// Many variables that all live to the end of a block without a call.
private func stMakeVariables(_ w: NtWorld, _ name: String, _ n: Int) -> Int {
    let f = w.function(name, [(w.c, .Direct_Guaranteed), (w.int, .Direct_Unowned)], [(w.int, .Unowned)])
    var stacks: [AllocStackInst] = []
    for _ in 0 ..< n {
        let s = f.b.createAllocStack(w.c)
        f.b.createStore(source: f.b.createCopyValue(operand: f.args(0)), destination: s, ownership: .initialize)
        stacks.append(s)
    }
    for s in stacks { f.b.createDestroyAddr(address: s) }
    for s in stacks.reversed() { f.b.createDeallocStack(s) }
    _ = f.b.createReturn(of: f.args(1))
    return f.f.instructions.count(where: { _ in true })
}

func stTestLarge(_ t: Tests) {
    t.section("large functions")
    var report = ""
    for p in soptAllPasses() where p.isFunctionPass {
        let isLate = stAfterOwnership.contains { p.name == $0 }
        func time(_ rounds: Int) -> (ms: Double, instructions: Int) {
            var r = (ms: 0.0, instructions: 0)
            ntRun(t) { t, w in
                r.instructions = stMakeLarge(w, "large", rounds).instructions
                let m = SoptPassManager(w.module)
                if isLate {
                    r.instructions += stMakeNested(w, "nested", rounds)
                    _ = m.run(named: ["ownership-model-eliminator"])
                }
                let start = clock()
                _ = m.run(named: [p.name])
                r.ms = Double(clock() - start) / 1000      // CLOCKS_PER_SEC is a million
                for e in soptVerify(w.module.function(named: "large")!, m, limit: 3) { t.check(false, p.name + " on a large function", e) }
            }
            return r
        }
        let small = time(650), large = time(2600)
        // 4 times the size; n log n and caches make it a bit more.
        if large.ms > 40 || isLate { report += "  \(p.name): \(Int(small.ms)) ms, \(Int(large.ms)) ms for \(large.instructions) instructions\n" }
        t.check(large.ms < 60 || large.ms < 9 * max(small.ms, 1), p.name + " takes too long on large functions", "\(small.ms) ms, then \(large.ms) ms")
    }
    func hoist(_ n: Int) -> (ms: Double, instructions: Int, first: Bool) {
        var r = (ms: 0.0, instructions: 0, first: false)
        ntRun(t) { t, w in
            r.instructions = stMakeVariables(w, "variables", n)
            let m = SoptPassManager(w.module), f = w.module.function(named: "variables")!
            let start = clock()
            _ = m.run(named: ["destroy-addr-hoisting"])
            r.ms = Double(clock() - start) / 1000
            for e in soptVerify(f, m, limit: 3) { t.check(false, "destroy-addr-hoisting with many variables", e) }
            var i = f.instructions.first { $0 is StoreInst }
            i = i?.next
            r.first = i is DestroyAddrInst
        }
        return r
    }
    let few = hoist(3000), many = hoist(12000)
    report += "  destroy-addr-hoisting, many variables: \(Int(few.ms)) ms, \(Int(many.ms)) ms for \(many.instructions) instructions\n"
    t.check(few.first && many.first, "the first variable's destroy goes up to its store")
    t.check(many.ms < 9 * max(few.ms, 1), "destroy-addr-hoisting takes too long with many variables", "\(few.ms) ms, then \(many.ms) ms")
    if !report.isEmpty { print("silopt: the slowest passes\n" + report) }
}
