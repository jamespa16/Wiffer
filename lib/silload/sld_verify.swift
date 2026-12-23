// Whether a function is valid SIL: own checks, for whatever made it - this library, SILGen
// or a pass. Upstream's are in lib/SIL/Verifier (SILVerifier.cpp, FlowSensitiveVerifier.cpp,
// SILOwnershipVerifier.cpp, LinearLifetimeChecker.cpp). Nothing here may trap, whatever the
// function looks like, as long as its pointers point to nodes of the module. Each step relies
// on the ones before, so the first one with errors is the last:
//
//   this file              lists, use lists, edges, numbers of operands; dominance
//   sld_verify_types.swift the types of operands and results
//   sld_verify_flow.swift  stack discipline, access scopes, coroutines
//   sld_verify_ownership.swift  ownership, and each value consumed once on every path
//   sld_verify_memory.swift  memory initialised before its use and gone at the end
//   the vendored verifier  borrowed-from, writes in load_borrow scopes, infinite loops

public struct SldVerifierError {
    public let message: String
    /// `bb2 #3 load`: the fourth instruction of the third block. `bb2 argument 0`. Or empty:
    /// it's about the function.
    public let place: String
    /// Which step found it.
    public let step: Step
    public enum Step { case structure, dominance, types, flow, ownership, memory, vendored
        public var name: String {
            switch self {
            case .structure: return "structure"
            case .dominance: return "dominance"
            case .types: return "types"
            case .flow: return "flow"
            case .ownership: return "ownership"
            case .memory: return "memory"
            case .vendored: return "vendored"
            }
        }
    }
    public var text: String { place.isEmpty ? message : place + ": " + message }
}

public enum SldLifetimes { case complete, incomplete }

/// No errors: the function is valid as far as this can tell. A declaration is.
/// `lifetimes`: `.incomplete` for what SILGen makes. There a value may be forgotten on the way
/// to an `unreachable`; a pass completes the lifetimes later, and upstream's verifier, too,
/// doesn't ask before.
public func sldVerify(_ f: Function, _ context: NsilContext, lifetimes: SldLifetimes = .complete, limit: Int = 20) -> [SldVerifierError] {
    let v = SldVerifier(f, lifetimes: lifetimes, limit: limit)
    v.run()
    if !v.errors.isEmpty || v.blocks.isEmpty { return v.errors }
    let m = f.bridged.node.module, before = m.verifierErrors.count
    context.function = f
    nsilVerify(f, context)
    let found = m.verifierErrors[before...].prefix(limit).map { SldVerifierError(message: $0.message, place: $0.location, step: .vendored) }
    m.verifierErrors.removeSubrange(before...)
    return found
}

final class SldVerifier {
    let f: BridgedFunction
    let fn: NsilFunctionNode
    let module: NsilModule
    let ast: NsilASTContext
    let limit: Int
    let lifetimes: SldLifetimes
    let isOSSA: Bool, isRaw: Bool, loweredAddresses: Bool
    var errors: [SldVerifierError] = []
    var step = SldVerifierError.Step.structure

    var blocks: [SwiftObject] = []
    var number: [SwiftObject: Int] = [:]
    var successors: [[Int]] = [], predecessors: [[Int]] = []
    // Dominance; empty if there is one block.
    var reachable: [Bool] = [], enter: [Int32] = [], leave: [Int32] = []
    /// No way from here to a return, throw or unwind.
    var isDeadEnd: [Bool] = []

    // Where we are, for messages.
    var atBlock = -1, atIndex = -1
    var at: NsilInstNode? = nil

    init(_ function: Function, lifetimes: SldLifetimes, limit: Int) {
        f = function.bridged
        fn = f.node
        module = fn.module
        ast = module.ast
        self.limit = max(1, limit)
        self.lifetimes = lifetimes
        isOSSA = f.hasOwnership()
        isRaw = fn.nsilStage == 0
        loweredAddresses = module.hasLoweredAddresses
    }

    func run() {
        if fn.firstBlock == nil { return }
        structure()
        if !errors.isEmpty { return }
        step = .dominance
        dominance()
        if !errors.isEmpty { return }
        step = .types
        types()
        if !errors.isEmpty { return }
        step = .flow
        flow()
        step = .ownership
        if isOSSA { ownership() }
        if !errors.isEmpty { return }
        step = .memory
        if isOSSA && !ast.hadError { memory() }
    }

    // MARK: reports

    var isFull: Bool { errors.count >= limit }

    /// At the current instruction.
    func report(_ message: String) {
        if isFull { return }
        var place = ""
        if atBlock >= 0 {
            place = "bb\(atBlock)"
            if let i = at { place += " #\(atIndex) \(i.nsilKind.name)" }
        }
        errors.append(SldVerifierError(message: message, place: place, step: step))
    }

    func report(argument i: Int, of block: Int, _ message: String) {
        if isFull { return }
        errors.append(SldVerifierError(message: message, place: "bb\(block) argument \(i)", step: step))
    }

    /// About an instruction somewhere. The lists must have been checked.
    func report(_ message: String, at p: SwiftObject) {
        let (b, i, n) = (atBlock, atIndex, at)
        defer { (atBlock, atIndex, at) = (b, i, n) }
        let x = nsilInst(p)
        guard let parent = x.parent, let k = number[parent] else { atBlock = -1; report(message); return }
        atBlock = k; atIndex = 0; at = x
        var q = x.nsilPrevious
        while let y = q { atIndex += 1; q = nsilInst(y).nsilPrevious }
        report(message)
    }

    /// About a value, at what defines it.
    func report(_ message: String, value v: SwiftObject) {
        let n = v.getAs(NsilValueNode.self)
        switch n.nodeKind {
        case .argument, .functionArgument:
            guard let b = v.getAs(NsilOwnedValueNode.self).owner, let k = number[b] else { return report(message) }
            report(argument: nsilBlock(b).nsilArguments.firstIndex(of: v) ?? -1, of: k, message)
        case .multiValueResult: report(message, at: v.getAs(NsilOwnedValueNode.self).owner!)
        case .instruction, .singleValueInstruction: report(message, at: v)
        case .undef, .placeholder: report(message)
        }
    }

    /// `bb2 #3 load`, `bb1 argument 0`: where a value comes from.
    func origin(_ v: SwiftObject) -> String {
        let old = errors, place: String
        errors = []
        report("", value: v)
        place = errors.first?.place ?? ""
        errors = old
        return place.isEmpty ? "the value" : "the value of " + place
    }

    // MARK: going through the function

    func forEachBlock(_ body: (Int, NsilBlockNode) -> Void) {
        for (k, p) in blocks.enumerated() {
            if isFull { return }
            atBlock = k; atIndex = -1; at = nil
            body(k, nsilBlock(p))
        }
        atBlock = -1
    }

    func forEachInst(_ k: Int, _ body: (SwiftObject, NsilInstNode) -> Void) {
        atBlock = k; atIndex = 0
        var i = nsilBlock(blocks[k]).first
        while let p = i {
            let n = nsilInst(p)
            at = n
            body(p, n)
            atIndex += 1
            i = n.nsilNext
        }
        at = nil; atIndex = -1
    }

    // MARK: structure

    private func structure() {
        let me = SwiftObject(fn)
        guard fn.nsilType.type != nil, fn.nsilType.isLoweredFunction() else { report("the function has no lowered function type"); return }
        var next = fn.firstBlock, previous: SwiftObject? = nil
        while let p = next {
            let n = nsilBlock(p)
            // The second condition would also hold for a list that runs into itself.
            if number[p] != nil || n.nsilPrevious != previous { report("the list of blocks is broken"); return }
            if n.isInGlobal || n.parent != me { report("a block belongs to something else"); return }
            number[p] = blocks.count
            blocks.append(p)
            previous = p
            next = n.nsilNext
        }
        if fn.lastBlock != previous { report("the list of blocks is broken"); return }
        successors = [[Int]](repeating: [], count: blocks.count)
        predecessors = successors

        // The lists of instructions, before anything looks at a value.
        var isBroken = false
        forEachBlock { _, n in
            let block = blocks[atBlock]
            for (i, a) in n.nsilArguments.enumerated() {
                let v = a.getAs(NsilValueNode.self), isFirst = atBlock == 0
                guard v.nodeKind == .argument || v.nodeKind == .functionArgument, a.getAs(NsilOwnedValueNode.self).owner == block else {
                    report(argument: i, of: atBlock, "it belongs to something else"); isBroken = true; continue
                }
                if v.nsilValueType.isNull() { report(argument: i, of: atBlock, "it has no type"); isBroken = true }
                if (v.nodeKind == .functionArgument) != isFirst {
                    report(argument: i, of: atBlock, isFirst ? "not a function argument, in the entry block" : "a function argument, not in the entry block"); isBroken = true
                }
            }
            if n.first == nil { report("the block is empty"); isBroken = true; return }
            var i = n.first, last: SwiftObject? = nil, order = Int32.min
            atIndex = 0
            while let p = i {
                let x = nsilInst(p)
                at = x
                if x.nsilPrevious != last || x.parent != block || x.flags.isDeleted { report("the list of instructions is broken"); isBroken = true; return }
                if n.hasOrder {
                    if x.order <= order { report("the instructions' numbers are not in order"); isBroken = true; return }
                    order = x.order
                }
                let isLast = x.nsilNext == nil
                if (x.nsilKind.category == .term) != isLast {
                    report(isLast ? "the block doesn't end with a terminator" : "a terminator that isn't the last instruction"); isBroken = true
                }
                last = p
                atIndex += 1
                i = x.nsilNext
            }
            if n.last != last { report("the list of instructions is broken"); isBroken = true }
            if !n.hasOrder { module.recomputeOrder(block) }
        }
        if isBroken { return }
        forEachBlock { k, _ in forEachInst(k) { p, n in shape(p, n) } }
        if !errors.isEmpty { return }
        // Now that every operand of the function is known to be in the right list.
        forEachBlock { k, n in
            for a in n.nsilArguments { uses(of: a) }
            forEachInst(k) { p, n in
                uses(of: p)
                for r in n.extra?.results ?? [] { uses(of: r) }
            }
        }
        edges()
    }

    /// All users are instructions of this function.
    private func uses(of v: SwiftObject) {
        var u = v.getAs(NsilValueNode.self).firstUse
        while let q = u {
            guard q.pointee.value == v, let b = nsilInst(q.pointee.user).parent, number[b] != nil else {
                // Blocks that compute debug variables only use what they define.
                report("an instruction that is not in the function uses it", value: v)
                return
            }
            u = q.pointee.nextUse
        }
    }

    /// Why nothing in this function can use the value. Nil: it can.
    private func whyInvalid(_ v: SwiftObject) -> String? {
        let n = v.getAs(NsilValueNode.self)
        func instruction(_ p: SwiftObject) -> String? {
            let i = nsilInst(p)
            if i.flags.isDeleted { return "it was deleted" }
            guard let b = i.parent else { return "it is in no block" }
            return number[b] == nil ? "it is in another function" : nil
        }
        switch n.nodeKind {
        case .placeholder: return "it is a placeholder"
        case .undef: return v.getAs(NsilOwnedValueNode.self).owner == SwiftObject(fn) ? nil : "it is the undef of another function"
        case .singleValueInstruction: return instruction(v)
        case .instruction: return "it is an instruction without a result"
        case .multiValueResult:
            guard let i = v.getAs(NsilOwnedValueNode.self).owner else { return "it belongs to no instruction" }
            if let s = instruction(i) { return s }
            let r = nsilInst(i).extra?.results ?? [], k = v.getAs(NsilOwnedValueNode.self).nsilIndex
            return k >= 0 && k < r.count && r[k] == v ? nil : "it isn't one of the instruction's results"
        case .argument, .functionArgument:
            guard let b = v.getAs(NsilOwnedValueNode.self).owner, number[b] != nil else { return "it is an argument of another function" }
            return nsilBlock(b).nsilArguments.contains(v) ? nil : "it isn't one of the block's arguments any more"
        }
    }

    /// What everything else relies on when it looks at an instruction.
    private func shape(_ p: SwiftObject, _ n: NsilInstNode) {
        let kind = n.nsilKind, count = Int(n.numOperands - n.numTypeDependent)
        if n.numOperands < 0 || n.numTypeDependent < 0 || count < 0 || (n.numOperands > 0 && n.nsilOperands == nil) { return report("wrong number of operands") }
        let (low, high) = kind.sldOperandCount
        if count < low || count > high { return report("\(count) operands instead of \(low == high ? "\(low)" : high == Int.max ? "at least \(low)" : "\(low) to \(high)")") }
        for i in 0 ..< Int(n.numOperands) {
            let o = n.nsilOperands! + i
            guard let v = o.pointee.value else { report("operand \(i) is missing"); continue }
            if o.pointee.user != p { report("operand \(i) belongs to another instruction"); continue }
            if let why = whyInvalid(v) {
                if i < count || v.getAs(NsilValueNode.self).nodeKind != .instruction { report("operand \(i): \(why)"); continue }
            }
            let isLinked = o.pointee.previousUse.map { $0.pointee.nextUse == o } ?? (v.getAs(NsilValueNode.self).firstUse == o)
            if !isLinked || !(o.pointee.nextUse.map { $0.pointee.previousUse == o } ?? true) { report("operand \(i) is not in the value's list of uses") }
        }
        if kind.category == .single && n.nsilValueType.isNull() { report("the result has no type") }
        for r in n.extra?.results ?? [] where r.getAs(NsilValueNode.self).nsilValueType.isNull() { report("a result has no type") }
        if n.nodeKind != (kind.category == .single ? .singleValueInstruction : .instruction) { report("the instruction is of another category than its kind") }

        // Terminators.
        if kind.category == .term {
            guard let e = n.extra else { return report("a terminator without targets") }
            for i in 0 ..< e.numSuccessors {
                let s = e.successors! + i
                guard let t = s.pointee.target, let k = number[t] else { report("target \(i) is not in the function"); continue }
                let isLinked = s.pointee.previous.map { $0.pointee.next == s } ?? (nsilBlock(t).firstPred == s)
                if s.pointee.terminator != p || !isLinked || !(s.pointee.next.map { $0.pointee.previous == s } ?? true) {
                    report("target \(i) doesn't have this as a predecessor")
                }
                successors[atBlock].append(k)
                predecessors[k].append(atBlock)
            }
        }
        details(n, count)
    }

    /// What isn't an operand and has to be there.
    private func details(_ n: NsilInstNode, _ count: Int) {
        let d = n.detail, have = n.extra?.numSuccessors ?? 0
        func need(_ ok: Bool, _ what: String) { if !ok { report("no " + what) } }
        func targets(_ k: Int) { if have != k { report("\(have) targets instead of \(k)") } }
        switch n.nsilKind {
        case .functionRefInst, .dynamicFunctionRefInst, .previousDynamicFunctionRefInst: need(n.payloadObject != nil, "function")
        case .globalAddrInst, .globalValueInst, .allocGlobalInst: need(n.payloadObject != nil, "global")
        case .objCProtocolInst: need(n.payloadObject != nil, "protocol")
        case .classMethodInst, .superMethodInst, .objCMethodInst, .objCSuperMethodInst, .comMethodInst: need(d?.member != nil, "member")
        case .dynamicMethodBranchInst: need(d?.member != nil, "member"); targets(2)
        case .witnessMethodInst: need(d?.member != nil, "member"); need(d?.conformances.count == 1, "conformance"); need(d?.types.isEmpty == false, "type to look the member up in")
        case .unconditionalCheckedCastInst, .unconditionalCheckedCastAddrInst: need(d?.types.count == 2, "types of the cast")
        case .checkedCastBranchInst: need(d?.types.count == 2, "types of the cast"); targets(2)
        case .checkedCastAddrBranchInst: need(d?.types.count == 2 && d?.loweredTypes.isEmpty == false, "types of the cast"); targets(2)
        case .initExistentialAddrInst, .initExistentialRefInst, .initExistentialValueInst, .allocExistentialBoxInst: need(d?.types.isEmpty == false, "type of what is put in")
        case .openExistentialAddrInst, .openExistentialRefInst, .openExistentialBoxInst, .openExistentialBoxValueInst, .openExistentialValueInst,
             .openExistentialMetatypeInst, .openCOMExistentialInst, .openPackElementInst: need(d?.environment != nil, "opened type")
        case .selectEnumInst, .selectEnumAddrInst, .switchEnumInst, .switchEnumAddrInst:
            let cases = (d?.indices.count ?? 0) + (n.flags[NsilBit.hasDefault] ? 1 : 0)
            if n.nsilKind == .selectEnumInst || n.nsilKind == .selectEnumAddrInst {
                if count != 1 + cases { report("\(count - 1) values for \(cases) cases") }
            } else { targets(cases) }
        case .switchValueInst: targets(count - 1 + (n.flags[NsilBit.hasDefault] ? 1 : 0))
        case .branchInst: targets(1)
        case .condBranchInst, .tryApplyInst, .yieldInst: targets(2)
        case .awaitAsyncContinuationInst: if have != 1 && have != 2 { targets(1) }
        case .unreachableInst, .returnInst, .returnBorrowInst, .throwInst, .throwAddrInst, .unwindInst: targets(0)
        default: break
        }
    }

    private func edges() {
        if !predecessors[0].isEmpty { atBlock = 0; report("the entry block has a predecessor") }
        var exits: [NsilInstKind: Int] = [:]
        forEachBlock { k, n in
            var s = n.firstPred, count = 0
            while let e = s {
                guard e.pointee.target == blocks[k], let b = nsilInst(e.pointee.terminator).parent, number[b] != nil else {
                    report("a predecessor is not in the function"); return
                }
                count += 1
                s = e.pointee.next
            }
            if count != predecessors[k].count { report("\(count) predecessors instead of \(predecessors[k].count)"); return }
            // Critical edges are split, and only `br` goes to a block with other predecessors.
            guard let last = n.last else { return }
            let kind = nsilInst(last).nsilKind
            if kind != .branchInst {
                for t in successors[k] where predecessors[t].count != 1 { report("a critical edge, to bb\(t)") }
            }
            let exit: NsilInstKind
            switch kind {
            case .returnInst, .returnBorrowInst: exit = .returnInst
            case .throwInst, .throwAddrInst: exit = .throwInst
            case .unwindInst: exit = .unwindInst
            default: return
            }
            if let other = exits[exit] { report("a second block that ends with \(exit.name), after bb\(other)") }
            exits[exit] = k
        }
    }

    // MARK: dominance

    private func dominance() {
        let count = blocks.count
        isDeadEnd = [Bool](repeating: true, count: count)
        var work: [Int] = []
        for k in 0 ..< count where successors[k].isEmpty {
            switch nsilInst(nsilBlock(blocks[k]).last!).nsilKind {
            case .unreachableInst: break
            default: isDeadEnd[k] = false; work.append(k)
            }
        }
        while let k = work.popLast() { for p in predecessors[k] where isDeadEnd[p] { isDeadEnd[p] = false; work.append(p) } }
        reachable = [Bool](repeating: count == 1, count: count)
        if count > 1 { makeTree() }

        forEachBlock { k, n in
            for (i, a) in n.nsilArguments.enumerated() {
                localTypes(a.getAs(NsilValueNode.self).nsilValueType) { report(argument: i, of: k, $0) }
            }
            forEachInst(k) { p, n in
                for i in 0 ..< Int(n.numOperands) {
                    let v = n.nsilOperands![i].value!
                    if !isAvailable(v, at: p, in: k) { report("operand \(i) is not available here: its definition doesn't dominate the use") }
                }
                if n.nsilKind.category == .single { localTypes(n.nsilValueType, by: p) { report($0) } }
                for r in n.extra?.results ?? [] { localTypes(r.getAs(NsilValueNode.self).nsilValueType, by: p) { report($0) } }
            }
        }
    }

    /// Cooper, Harvey and Kennedy: "A Simple, Fast Dominance Algorithm".
    private func makeTree() {
        let count = blocks.count
        var order: [Int] = [], position = [Int](repeating: -1, count: count), stack: [(block: Int, next: Int)] = [(0, 0)]
        reachable[0] = true
        while let (b, i) = stack.last {
            if i < successors[b].count {
                stack[stack.count - 1].next += 1
                let s = successors[b][i]
                if !reachable[s] { reachable[s] = true; stack.append((s, 0)) }
            } else { position[b] = order.count; order.append(b); stack.removeLast() }
        }
        var idom = [Int](repeating: -1, count: count), isChanged = true
        idom[0] = 0
        while isChanged {
            isChanged = false
            for b in order.reversed() where b != 0 {
                var new = -1
                for p in predecessors[b] where idom[p] >= 0 {
                    if new < 0 { new = p; continue }
                    var x = p, y = new
                    while x != y {
                        while position[x] < position[y] { x = idom[x] }
                        while position[y] < position[x] { y = idom[y] }
                    }
                    new = x
                }
                if idom[b] != new { idom[b] = new; isChanged = true }
            }
        }
        // Numbers from a walk of the tree: a block dominates those between its two.
        var children = [[Int]](repeating: [], count: count)
        for b in order where b != 0 { children[idom[b]].append(b) }
        enter = [Int32](repeating: -1, count: count); leave = enter
        var clock: Int32 = 0
        stack = [(0, 0)]
        while let (b, i) = stack.last {
            if i == 0 { enter[b] = clock; clock += 1 }
            if i < children[b].count { stack[stack.count - 1].next += 1; stack.append((children[b][i], 0)) }
            else { leave[b] = clock; clock += 1; stack.removeLast() }
        }
    }

    /// What is in an unreachable block may use anything of other blocks.
    func dominates(_ a: Int, _ b: Int) -> Bool {
        a == b || !reachable[b] || (reachable[a] && enter[a] < enter[b] && leave[b] < leave[a])
    }

    /// Whether `v` is defined before instruction `p` of block `k`, on every way to it.
    func isAvailable(_ v: SwiftObject, at p: SwiftObject, in k: Int) -> Bool {
        let n = v.getAs(NsilValueNode.self)
        switch n.nodeKind {
        case .undef, .placeholder: return true
        case .argument, .functionArgument: return dominates(number[v.getAs(NsilOwnedValueNode.self).owner!]!, k)
        case .multiValueResult, .instruction, .singleValueInstruction:
            let i = n.nodeKind == .multiValueResult ? v.getAs(NsilOwnedValueNode.self).owner! : v, d = nsilInst(i)
            let b = nsilInst(p).parent!
            if d.parent == b { return d.order < nsilInst(p).order }
            return dominates(number[d.parent!]!, k)
        }
    }

    /// Whatever opened a type that is mentioned has been executed.
    private func localTypes(_ t: BridgedType, by p: SwiftObject? = nil, _ complain: (String) -> Void) {
        if !t.ast.hasLocalArchetype() { return }
        ast.forEachLeaf(t.ast) { x in
            let n = x.node
            guard n.kind == .archetype, x.hasLocalArchetype() else { return }
            guard let i = module.archetypes[n.b] else { return complain("nothing opened \(nsilDescribe(x))") }
            if i == p { return }
            guard let b = nsilInst(i).parent, let k = number[b] else { return complain("\(nsilDescribe(x)) was opened in another function") }
            if p.map({ !isAvailable(i, at: $0, in: atBlock) }) ?? !dominates(k, atBlock) { complain("\(nsilDescribe(x)) is not opened yet") }
        }
    }
}

extension NsilInstKind {
    /// How many operands an instruction may have, without the type-dependent ones.
    var sldOperandCount: (Int, Int) {
        let any = Int.max
        switch self {
        case .allocStackInst, .allocPackInst, .allocPackMetadataInst, .allocBoxInst, .allocExistentialBoxInst, .functionRefInst, .dynamicFunctionRefInst,
             .previousDynamicFunctionRefInst, .baseAddrForOffsetInst, .globalValueInst, .integerLiteralInst, .floatLiteralInst,
             .stringLiteralInst, .hasSymbolInst, .metatypeInst, .objCProtocolInst, .typeValueInst, .packLengthInst, .scalarPackIndexInst,
             .getAsyncContinuationInst, .unreachableInst, .throwAddrInst, .unwindInst, .debugStepInst, .allocGlobalInst, .incrementProfilerCounterInst,
             .differentiabilityWitnessFunctionInst, .witnessMethodInst: return (0, 0)
        case .enumInst, .globalAddrInst: return (0, 1)
        case .allocRefInst, .builtinInst, .objectInst, .vectorInst, .tupleInst, .structInst, .keyPathInst, .yieldInst, .branchInst, .debugValueInst,
             .markFunctionEscapeInst, .specifyTestInst: return (0, any)
        case .allocRefDynamicInst, .applyInst, .partialApplyInst, .beginApplyInst, .tryApplyInst, .switchValueInst, .returnBorrowInst,
             .selectEnumInst, .selectEnumAddrInst, .borrowedFromInst, .tupleAddrConstructorInst, .differentiableFunctionInst, .linearFunctionInst: return (1, any)
        case .checkedCastAddrBranchInst: return (1, 2)
        case .mergeIsolationRegionInst: return (2, any)
        case .indexAddrInst, .tailAddrInst, .indexRawPointerInst, .refToBridgeObjectInst, .markDependenceInst, .markDependenceAddrInst,
             .copyBlockWithoutEscapingInst, .storeBorrowInst, .tuplePackElementAddrInst, .tuplePackExtractInst, .packElementGetInst,
             .initBlockStorageHeaderInst, .beginDeallocRefInst, .bindMemoryInst, .rebindMemoryInst, .deallocPartialRefInst, .beginUnpairedAccessInst,
             .storeInst, .assignInst, .storeWeakInst, .storeUnownedInst, .copyAddrInst, .explicitCopyAddrInst, .unconditionalCheckedCastAddrInst,
             .uncheckedRefCastAddrInst, .markUnresolvedMoveAddrInst, .initBorrowAddrInst: return (2, 2)
        case .packElementSetInst: return (3, 3)
        case .assignOrInitInst: return (4, 4)
        default: return (1, 1)
        }
    }
}
