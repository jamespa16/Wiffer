// The verifier's fourth step: what has to happen in order on every way through the function.
// Stack allocations go in reverse order, accesses and coroutine calls end once, a coroutine
// yields once, and all ways to a block agree about it (FlowSensitiveVerifier.cpp).

/// What is going on at a point of the function.
private struct FlowState: Equatable {
    var stack: [SwiftObject] = []
    var active: Set<SwiftObject> = []
    var continuation: SwiftObject? = nil
    /// 0: before the yield, 1: after it, 2: on the unwind path.
    var phase = 0
}

/// Blocks that lead to each other and to no exit, seen from outside: a way in need not agree
/// with the others about what is still there, since nothing of it can end inside. The ways
/// inside do have to agree.
private struct FlowRegion {
    var waysIn = 0
    var shared: FlowState? = nil
    var entries: [Int] = []
}

extension SldVerifier {
    func flow() {
        let (region, count) = deadEndRegions()
        var regions = [FlowRegion](repeating: FlowRegion(), count: count)
        var states = [FlowState?](repeating: nil, count: blocks.count), work = [0], seen = [Bool](repeating: false, count: blocks.count)
        seen[0] = true
        while let k = work.popLast() {
            for t in successors[k] {
                if region[t] >= 0 && region[t] != region[k] { regions[region[t]].waysIn += 1 }
                if !seen[t] { seen[t] = true; work.append(t) }
            }
        }
        func disagree(_ t: Int, _ k: Int) { report("bb\(k) and another way to bb\(t) disagree about stack allocations, accesses or calls that have not ended") }

        states[0] = FlowState()
        work = [0]
        while let k = work.popLast() {
            if isFull { return }
            var s = states[k]!
            forEachInst(k) { p, n in run(p, n, &s) }
            atBlock = k; atIndex = -1
            for (i, t) in successors[k].enumerated() {
                let next = after(k, i, s), r = region[t]
                if r >= 0 && r != region[k] {
                    regions[r].waysIn -= 1
                    let isLast = regions[r].waysIn == 0
                    if !isLast || regions[r].shared != nil {
                        if !regions[r].entries.contains(t) { regions[r].entries.append(t) }
                        if var old = regions[r].shared {
                            if old.phase != next.phase || old.continuation != next.continuation { disagree(t, k) }
                            if old.stack != next.stack { old.stack = [] }
                            old.active.formIntersection(next.active)
                            regions[r].shared = old
                        } else { regions[r].shared = next }
                        if isLast { for e in regions[r].entries { states[e] = regions[r].shared; work.append(e) } }
                        continue
                    }
                }
                if let old = states[t] { if old != next { disagree(t, k) } } else { states[t] = next; work.append(t) }
            }
        }
        atBlock = -1
    }

    /// The strongly connected parts of the dead ends, by block; -1: an exit can be reached.
    private func deadEndRegions() -> ([Int], Int) {
        var region = [Int](repeating: -1, count: blocks.count), count = 0, next = 0
        var index = [Int](repeating: -1, count: blocks.count), low = index, stack: [Int] = [], isOnStack = [Bool](repeating: false, count: blocks.count)
        for root in 0 ..< blocks.count where isDeadEnd[root] && index[root] < 0 {
            var path = [(block: root, at: 0)]
            while let (k, at) = path.last {
                if at == 0 { index[k] = next; low[k] = next; next += 1; stack.append(k); isOnStack[k] = true }
                if at < successors[k].count {
                    path[path.count - 1].at += 1
                    let t = successors[k][at]
                    if index[t] < 0 { path.append((t, 0)) } else if isOnStack[t] { low[k] = min(low[k], index[t]) }
                    continue
                }
                if low[k] == index[k] {
                    while let t = stack.popLast() { isOnStack[t] = false; region[t] = count; if t == k { break } }
                    count += 1
                }
                path.removeLast()
                if let up = path.last?.block { low[up] = min(low[up], low[k]) }
            }
        }
        return (region, count)
    }

    private func after(_ k: Int, _ i: Int, _ s: FlowState) -> FlowState {
        if nsilInst(nsilBlock(blocks[k]).last!).nsilKind != .yieldInst { return s }
        var r = s
        if i == 1 { r.phase = 2 } else if fn.nsilType.node.function!.coroutineKind == 1 && !isRaw { r.phase = 1 }
        return r
    }

    private func run(_ p: SwiftObject, _ n: NsilInstNode, _ s: inout FlowState) {
        func complain(_ m: @autoclosure () -> String) { report(m()) }
        func begin(_ v: SwiftObject) { if !s.active.insert(v).inserted { complain("it begins again before it has ended") } }
        func end(_ v: SwiftObject) { if s.active.remove(v) == nil { complain("what it ends has ended already") } }
        let i = BridgedInstruction(p), operand = n.numOperands > 0 ? n.nsilOperands![0].value! : p
        func allocation() -> SwiftObject {
            var v = operand
            while case let m = v.getAs(NsilValueNode.self), m.nodeKind == .singleValueInstruction, m.nsilKind == .moveValueInst { v = nsilInst(v).nsilOperands![0].value! }
            return v
        }
        let builtin = n.nsilKind == .builtinInst ? i.BuiltinInst_getID() : .None

        if nsilMaySuspend(i) {
            if n.nsilKind == .awaitAsyncContinuationInst {
                if s.continuation != operand { complain("it waits for another continuation than the one that was made") }
                s.continuation = nil
            } else if s.continuation != nil { complain("the task may suspend before it waits for the continuation") }
        }

        switch n.nsilKind {
        case .allocStackInst, .allocPackInst: s.stack.append(p)
        case .allocPackMetadataInst: if n.flags[NsilBit.notNested] { begin(p) } else { s.stack.append(p) }
        case .allocRefInst, .allocRefDynamicInst: if n.flags[NsilBit.onStack] { if n.flags[NsilBit.notNested] { begin(p) } else { s.stack.append(p) } }
        // With ownership it is a value, which destroy_value ends.
        case .partialApplyInst: if n.flags[NsilBit.onStack] && !isOSSA { if n.flags[NsilBit.notNested] { begin(p) } else { s.stack.append(p) } }
        case .beginApplyInst:
            let r = n.extra!.results, isOnStack = calleeKind(n) == 3
            if isOnStack { s.stack.append(r[r.count - 1]) }
            begin(r[r.count - (isOnStack ? 2 : 1)])
        case .deallocStackInst, .deallocPackInst, .deallocStackRefInst, .deallocPackMetadataInst:
            let operand = allocation(), v = operand.getAs(NsilValueNode.self)
            if v.nodeKind == .singleValueInstruction, v.flags[NsilBit.notNested], [.allocRefInst, .allocRefDynamicInst, .partialApplyInst, .allocPackMetadataInst].contains(v.nsilKind) { end(operand) }
            else if s.stack.last == operand { s.stack.removeLast() }
            else if v.nodeKind != .undef { complain("not the last stack allocation that is still there") }
        case .beginAccessInst, .storeBorrowInst: begin(p)
        case .endAccessInst, .endApplyInst, .abortApplyInst: end(operand)
        case .endBorrowInst:
            let v = operand.getAs(NsilValueNode.self)
            if v.nodeKind == .singleValueInstruction && v.nsilKind == .storeBorrowInst { end(operand) }
        case .getAsyncContinuationInst, .getAsyncContinuationAddrInst:
            if s.continuation != nil { complain("a second continuation before the task waited for the first") }
            s.continuation = p
        case .builtinInst:
            switch builtin {
            case .StackAlloc, .UnprotectedStackAlloc, .StartAsyncLetWithLocalBuffer, .AddTaskLocalValue, .TaskAddPriorityEscalationHandler,
                 .TaskAddCancellationHandler, .TaskAddCancellationHandlerWithReason, .TaskPushDeadline, .TaskCancellationScopePush: s.stack.append(p)
            case .StackDealloc, .FinishAsyncLet, .RemoveTaskLocalValue, .TaskRemovePriorityEscalationHandler, .TaskRemoveCancellationHandler,
                 .TaskPopDeadline, .TaskCancellationScopePop:
                if s.stack.last == allocation() { s.stack.removeLast() } else { complain("not the last stack allocation that is still there") }
            default: break
            }
        case .yieldInst:
            if s.phase == 1 { complain("a second yield on the same way") } else if s.phase == 2 { complain("a yield on the unwind path") }
            if s.continuation != nil { complain("a yield before the task waited for the continuation") }
        case .returnInst, .returnBorrowInst, .throwInst, .throwAddrInst, .unwindInst:
            if !s.stack.isEmpty { complain("stack allocations that are still there: \(s.stack.count)") }
            if !s.active.isEmpty { complain("accesses or coroutine calls that have not ended: \(s.active.count)") }
            if s.continuation != nil { complain("the task never waited for the continuation") }
            if n.nsilKind == .unwindInst { if s.phase != 2 { complain("unwind on another path") } }
            else if s.phase == 2 { complain("the unwind path ends with something else than unwind") }
            else if n.nsilKind == .returnInst && s.phase == 0 && fn.nsilType.node.function!.coroutineKind == 1 && !isRaw { complain("the coroutine returns before it yields") }
        default: break
        }
    }
}
