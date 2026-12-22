// lib/nativesil: functions built by hand through the vendored Builder, checked through
// the vendored API. NtWorld is the module that all the tests use.

func libTests(_ t: Tests) {
    ntRun(t, ntTestStorage)
    ntRun(t, ntTestTerminators)
    ntRun(t, ntTestKinds)
    ntRun(t, ntTestTypes)
    ntRun(t, ntTestRequirements)
    ntRun(t, ntTestBoxes)
    ntRun(t, ntTestStructures)
    ntRun(t, ntTestWalkers)
    ntRun(t, ntTestSSAUpdater)
    ntRun(t, ntTestCloner)
    ntRun(t, ntTestDebugInfo)
    ntRun(t, ntTestVerifier)
    ntRun(t, ntTestApplies)
    ntRun(t, ntTestEffects)
    ntRun(t, ntTestRules)
    ntRun(t, ntTestTables)
    ntRun(t, ntTestOrders)
    let start = ntHeapBytes()
    ntRun(t, ntTestLarge)
    let rest = ntHeapBytes() - start
    t.section("teardown")
    t.check(rest < 200_000, "everything is freed", "\(rest) bytes remain")
}

/// The module must outlive every reference to something in it: a release of a node after
/// its module has gone touches freed memory. So the world belongs to the caller.
@inline(never) func ntRun(_ t: Tests, _ test: (Tests, NtWorld) -> Void) {
    let w = NtWorld()
    test(t, w)
    withExtendedLifetime(w) {}
}

/// struct Int { var _value: Builtin.Int64 }, enum Optional<T>, class C { x: Int; next: Optional<C> },
/// class D: C, struct Pair { a: C; b: Int }, protocol P.
final class NtWorld {
    let main: ModuleDecl
    let int, optC, pair, bool: Type
    let c, d: Type
    let i1, i64: Type
    let pairDecl: StructDecl, classDecl: ClassDecl, subDecl: ClassDecl, protoDecl: ProtocolDecl
    let optionalDecl: EnumDecl
    // Released last: declarations go with their context.
    let module: NsilModule
    let ast = NsilASTContext()

    init() {
        let swiftModule = ast.makeModule("Swift")
        main = ast.makeModule("main")
        let b64 = ast.builtinInteger(width: 64), b1 = ast.builtinInteger(width: 1)
        i64 = BridgedType(b64).type
        i1 = BridgedType(b1).type
        let intDecl = ast.makeStruct("Int", in: swiftModule)
        _ = intDecl.nsilSetFields([("_value", b64, false)])
        let boolDecl = ast.makeStruct("Bool", in: swiftModule)
        _ = boolDecl.nsilSetFields([("_value", b1, false)])
        let param = ast.genericParam(depth: 0, index: 0)
        optionalDecl = ast.makeEnum("Optional", in: swiftModule, ast.genericSignature([param]))
        _ = optionalDecl.nsilSetCases([("none", nil), ("some", param)])
        protoDecl = ast.makeProtocol("P", in: main)
        classDecl = ast.makeClass("C", in: main)
        let cType = ast.nominalType(classDecl), intType = ast.nominalType(intDecl)
        let optType = ast.nominalType(optionalDecl, [cType])
        _ = classDecl.nsilSetFields([("x", intType, false), ("next", optType, false)])
        subDecl = ast.makeClass("D", in: main, superclass: cType)
        _ = subDecl.nsilSetFields([("y", intType, true)])
        pairDecl = ast.makeStruct("Pair", in: main)
        _ = pairDecl.nsilSetFields([("a", cType, false), ("b", intType, false)])
        int = BridgedType(intType).type
        bool = BridgedType(ast.nominalType(boolDecl)).type
        optC = BridgedType(optType).type
        c = BridgedType(cType).type
        d = BridgedType(ast.nominalType(subDecl)).type
        pair = BridgedType(ast.nominalType(pairDecl)).type
        module = NsilModule(ast, swiftModule: main)
    }

    func functionType(_ parameters: [(Type, BridgedArgumentConvention)], _ results: [(Type, BridgedResultConvention)],
                      error: Type? = nil, _ configure: (NsilFunctionInfo) -> Void = { _ in }) -> BridgedASTType {
        let f = NsilFunctionInfo()
        f.representation = .Thin
        f.parameters = parameters.map { BridgedParameterInfo($0.0.bridged.getCanType(), $0.1) }
        f.results = results.map { BridgedResultInfo($0.0.bridged.getCanType(), $0.1) }
        f.errorResult = error.map { BridgedResultInfo($0.bridged.getCanType(), .Owned) }
        configure(f)
        return ast.silFunctionType(f)
    }

    /// A function with an entry block that has the arguments of its type.
    func function(_ name: String, _ parameters: [(Type, BridgedArgumentConvention)], _ results: [(Type, BridgedResultConvention)] = [],
                  error: Type? = nil, _ configure: (NsilFunctionInfo) -> Void = { _ in }) -> NtFunction {
        let f = module.makeFunction(name, functionType(parameters, results, error: error, configure))!
        return NtFunction(self, f)
    }
    var empty: Type { BridgedType(ast.tupleType([])).type }
}

final class NtFunction {
    let world: NtWorld
    let f: Function
    let native: NsilContext
    let context: NsilPassContext
    let entry: BasicBlock

    init(_ w: NtWorld, _ f: Function) {
        world = w
        self.f = f
        native = NsilContext(w.module, function: f)
        context = NsilPassContext(native)
        entry = f.appendNewBlock(context)
        for type in nsilArgumentTypes(f.bridged.node.nsilType, w.module.hasLoweredAddresses) { _ = entry.addFunctionArgument(type: type.type, context) }
    }
    func args(_ i: Int) -> Value { entry.arguments[i] }
    func block() -> BasicBlock { f.appendNewBlock(context) }
    func at(_ b: BasicBlock) -> Builder { Builder(atEndOf: b, location: f.location, context) }
    var b: Builder { at(entry) }
    /// `return ()`
    func ret(_ block: BasicBlock? = nil) {
        let b = at(block ?? entry)
        _ = b.createReturn(of: b.createTuple(type: world.empty, elements: []))
    }
    /// The verifier's errors, joined.
    func verify() -> String {
        world.module.verifierErrors = []
        nsilVerify(f, native)
        var r = ""
        for e in world.module.verifierErrors { r += (r.isEmpty ? "" : "; ") + e.message }
        world.module.verifierErrors = []
        return r
    }
    /// The block's instruction kinds.
    func kinds(_ block: BasicBlock) -> String {
        var r = ""
        for i in block.instructions { r += (r.isEmpty ? "" : " ") + String(BridgedStringRef(i.bridged.kind.name)) }
        return r
    }
}

func ntCount<S: Sequence>(_ s: S) -> Int { var n = 0; for _ in s { n += 1 }; return n }

// MARK: - Storage

private func ntTestStorage(_ t: Tests, _ w: NtWorld) {
    t.section("storage")
    let f = w.function("f", [(w.c, .Direct_Owned), (w.int, .Direct_Unowned)], [(w.c, .Owned)])
    t.equal(f.entry.arguments.count, 2, "arguments")
    t.check(f.args(0).ownership == .owned && f.args(1).ownership == .none, "argument ownership")
    t.check(f.args(0) is FunctionArgument && !(f.args(0) is Instruction), "argument casts")

    storageBeforeFlush(t, w, f)
    let live = w.module.liveInstructions
    w.module.flushDeleted()
    t.equal(w.module.liveInstructions, live, "flush")
    t.equal(live, 3, "live instructions")

    guard let copy2 = f.entry.instructions.first as? CopyValueInst, let destroy = copy2.next as? DestroyValueInst, let ret = destroy.next else {
        t.check(false, "what remains after the flush"); return
    }

    // Moving.
    destroy.move(before: copy2, f.context)
    t.equal(f.kinds(f.entry), "destroy_value copy_value return", "move")
    copy2.move(before: destroy, f.context)
    t.check(copy2.dominatesInBlock(destroy) && destroy.dominatesInBlock(ret), "order after moving")

    // Many insertions at one place exhaust the gaps between order numbers.
    for _ in 0 ..< 200 { _ = Builder(before: destroy, f.context).createIntegerLiteral(1, type: w.i64) }
    var previous: Instruction? = nil, ok = true
    for i in f.entry.instructions {
        if let p = previous { ok = ok && p.dominatesInBlock(i) && !i.dominatesInBlock(p) }
        previous = i
    }
    t.check(ok, "order after many insertions")
    t.equal(ntCount(f.entry.instructions), 203, "count")
    var back = 0
    for _ in f.entry.instructions.reversed() { back += 1 }
    t.equal(back, 203, "reversed")
    t.check(w.module.shortDescription.utf8.count > 100, "description")
}

/// Deletes instructions that it holds references to. They end with this function: a release
/// of a node after flushDeleted() touches freed memory, which an unoptimised build does.
@inline(never) private func storageBeforeFlush(_ t: Tests, _ w: NtWorld, _ f: NtFunction) {
    let b = f.b
    let copy = b.createCopyValue(operand: f.args(0))
    let borrow = b.createBeginBorrow(of: copy)
    let addr = b.createRefElementAddrForTest(borrow, fieldIndex: 0, w)
    let load = b.createLoad(fromAddress: addr, ownership: .trivial)
    let end = b.createEndBorrow(of: borrow)
    let destroy = b.createDestroyValue(operand: copy)
    let ret = b.createReturn(of: f.args(0))

    t.equal(ntCount(f.args(0).uses), 2, "uses of the argument")
    t.equal(ntCount(copy.uses), 2, "uses of the copy")
    t.equal(ntCount(load.uses), 0, "no uses")
    t.check(load.type == w.int && addr.type.isAddress && addr.type.objectType == w.int, "types")
    t.check(copy.uses.singleUse == nil && load.operand.value == addr, "singleUse")
    t.check(addr.uses.singleUse?.instruction == load, "single user")
    t.equal(ntCount(f.entry.instructions), 7, "instruction count")
    t.equal(f.kinds(f.entry), "copy_value begin_borrow ref_element_addr load end_borrow destroy_value return", "order")
    t.check(f.entry.instructions.first == copy && f.entry.terminator == ret, "first and last")
    t.check(copy.next == borrow && borrow.previous == copy && ret.next == nil && copy.previous == nil, "next and previous")
    t.check(copy.dominatesInBlock(load) && !load.dominatesInBlock(copy), "order in a block")
    t.check(copy.ownership == .owned && borrow.ownership == .guaranteed && load.ownership == .none, "result ownership")

    // Downcasts.
    let any: Instruction = load
    t.check(any is LoadInst && any as? StoreInst == nil && any is SingleValueInstruction && !(any is TermInst), "class casts")
    t.check((copy as Value) as? CopyValueInst === copy, "cast from Value")
    t.check(any.nsilAsUnaryInstruction != nil && any.nsilAsForwardingInstruction == nil, "protocol casts")
    t.check(copy.definingInstruction == copy && copy.parentBlock == f.entry && copy.parentFunction == f.f, "parents")

    t.equal(f.verify(), "", "verifies")

    // Replacing uses, setting operands.
    let copy2 = Builder(before: borrow, f.context).createCopyValue(operand: f.args(0))
    copy.uses.replaceAll(with: copy2, f.context)
    t.check(copy.uses.isEmpty && ntCount(copy2.uses) == 2 && borrow.operand.value == copy2 && destroy.operand.value == copy2, "replaceAll")
    borrow.operand.set(to: copy, f.context)
    t.check(ntCount(copy2.uses) == 1 && ntCount(copy.uses) == 1, "set operand")
    borrow.operand.set(to: copy2, f.context)

    // Deletion, also while iterating.
    f.context.erase(instruction: copy)
    t.check(copy.isDeleted && f.entry.instructions.first == copy2, "erased")
    t.equal(ntCount(f.args(0).uses), 2, "uses after erasing")
    f.context.erase(instruction: load)
    for i in f.entry.instructions where i is EndBorrowInst || i is RefElementAddrInst || i is BeginBorrowInst {
        f.context.erase(instructionIncludingAllUsers: i)
    }
    t.check(end.isDeleted && borrow.isDeleted && addr.isDeleted, "erased while iterating")
    t.equal(f.kinds(f.entry), "copy_value destroy_value return", "what remains")
    t.check(f.native.changes & 1 != 0, "change notification")
}

extension Builder {
    /// The vendored Builder has no ref_element_addr: nothing upstream creates one in Swift.
    func createRefElementAddrForTest(_ object: Value, fieldIndex: Int, _ w: NtWorld) -> RefElementAddrInst {
        let type = w.classDecl.nsilFields[fieldIndex].nsilInterfaceType
        var s = NsilInstSpec(.refElementAddrInst)
        s.operands = [object]; s.types = [BridgedType(type, isAddress: true)]; s.small = fieldIndex
        return ntAppend(w, s) as! RefElementAddrInst
    }
    func ntAppend(_ w: NtWorld, _ s: NsilInstSpec) -> Instruction {
        guard case .atEndOf(let block) = insertionPoint else { fatalError("the builder is not at the end of a block") }
        return w.module.append(s, to: block)!
    }
}

// MARK: - Terminators and blocks

private func ntTestTerminators(_ t: Tests, _ w: NtWorld) {
    t.section("terminators")
    let f = w.function("g", [(w.i1, .Direct_Unowned), (w.i64, .Direct_Unowned)], [(w.i64, .Unowned)])
    let left = f.block(), right = f.block(), join = f.block()
    let phi = join.addArgument(type: w.i64, ownership: .none, f.context)
    let cond = f.b.createCondBranch(condition: f.args(0), trueBlock: left, falseBlock: right)
    let one = f.at(left).createIntegerLiteral(1, type: w.i64)
    let toJoin = f.at(left).createBranch(to: join, arguments: [one])
    _ = f.at(right).createBranch(to: join, arguments: [f.args(1)])
    let ret = f.at(join).createReturn(of: phi)
    t.equal(f.verify(), "", "verifies")
    t.check(f.entry.successors.count == 2 && f.entry.successors[0] == left && f.entry.successors[1] == right, "successors")
    t.check(cond.trueBlock == left && cond.falseBlock == right, "cond_br targets")
    t.equal(ntCount(join.predecessors), 2, "predecessors")
    t.check(join.singlePredecessor == nil && left.singlePredecessor == f.entry && left.singleSuccessor == join, "single")
    t.check(join.isReachableExitBlock && !left.isReachableExitBlock, "exit block")
    t.equal(ntCount(f.f.blocks), 4, "blocks")
    t.equal(right.name, "bb2", "name")
    guard let p = Phi(phi) else { t.check(false, "Phi"); return }
    var incoming = ""
    for v in p.incomingValues { incoming += v == one ? "one " : v == f.args(1) ? "argument " : "? " }
    t.check(incoming == "one argument " || incoming == "argument one ", "incoming values", incoming)
    t.check(Phi(using: toJoin.operands[0])?.value == phi, "phi of a branch operand")
    t.check(Phi(f.args(0)) == nil, "a function argument is no phi")

    // Splitting.
    let after = f.context.splitBlock(before: ret)
    t.check(after.arguments.count == 0 && join.instructions.first == nil && after.terminator == ret && ret.parentBlock == after, "split")
    _ = f.at(join).createBranch(to: after)
    t.check(join.next == after && after.previous == join && after.singlePredecessor == join, "the new block follows")
    t.equal(f.verify(), "", "verifies after the split")
    let mid = f.context.splitBlock(after: one)
    t.check(left.terminator0 == one && mid.terminator == toJoin && toJoin.parentBlock == mid, "split after")
    t.check(ntCount(join.predecessors) == 2, "the moved terminator is still a predecessor")
    _ = f.at(left).createBranch(to: mid)
    t.equal(f.verify(), "", "verifies after the second split")

    // Changing terminators and erasing blocks.
    f.context.erase(instruction: cond)
    _ = f.b.createBranch(to: mid)
    t.check(ntCount(left.predecessors) == 0 && ntCount(mid.predecessors) == 2, "predecessors follow")
    t.check(f.verify().split(separator: ";").count >= 2, "unreachable blocks are found", f.verify())

    // moveAllInstructions.
    let x = f.block(), y = f.block()
    let i0 = f.at(x).createIntegerLiteral(1, type: w.i64), i1 = f.at(y).createIntegerLiteral(2, type: w.i64)
    x.moveAllInstructions(toEndOf: y, f.context)
    t.check(x.instructions.first == nil && y.instructions.first == i1 && i1.next == i0 && i1.dominatesInBlock(i0), "move to the end")
    y.moveAllInstructions(toBeginOf: x, f.context)
    let i2 = f.at(y).createIntegerLiteral(3, type: w.i64)
    y.moveAllInstructions(toBeginOf: x, f.context)
    t.check(x.instructions.first == i2 && i2.next == i1 && i2.parentBlock == x, "move to the beginning")
    f.context.erase(block: y)
    t.equal(ntCount(f.f.blocks), 7, "blocks at the end")

    // switch_enum.
    let g = w.function("sw", [(w.optC, .Direct_Owned)])
    let some = g.block(), none = g.block()
    let payload = some.addArgument(type: w.c, ownership: .owned, g.context)
    let sw = g.b.createSwitchEnum(enum: g.args(0), cases: [(1, some), (0, none)])
    _ = g.at(some).createDestroyValue(operand: payload)
    g.ret(some)
    g.ret(none)
    t.equal(g.verify(), "", "switch_enum verifies")
    t.check(sw.getUniqueSuccessor(forCaseIndex: 1) == some && sw.getUniqueSuccessor(forCaseIndex: 0) == none, "case blocks")
    t.check(sw.getUniqueCase(forSuccessor: none) == 0, "case of a block")
    t.check(TerminatorResult(payload)?.terminator == sw, "terminator result")
}

/// Whether `s` contains `x`.
func ntHas(_ s: String, _ x: String) -> Bool {
    let a = Array(s.utf8), b = Array(x.utf8)
    if b.count > a.count { return false }
    for i in 0 ... a.count - b.count where a[i ..< i + b.count].elementsEqual(b) { return true }
    return false
}

extension BasicBlock {
    /// The last instruction, which need not be a terminator.
    var terminator0: Instruction? { bridged.getLastInst().instruction }
}
