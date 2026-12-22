// The verifier's fifth step, for functions with ownership: each operand accepts what its value
// is, an owned value is consumed exactly once on every way, and nothing uses it after that;
// a borrow ends once on every way, and all uses of what was borrowed come before
// (SILOwnershipVerifier.cpp, LinearLifetimeChecker.cpp).

private typealias Use = UnsafeMutablePointer<NsilOperand>

/// Scratch for one value at a time: a block counts as marked if its number is the current one.
private struct Marks {
    private var numbers: [Int32]
    private var current: Int32 = 0
    init(_ count: Int) { numbers = [Int32](repeating: 0, count: count) }
    mutating func clear() { current += 1 }
    func contains(_ k: Int) -> Bool { numbers[k] == current }
    mutating func insert(_ k: Int) -> Bool { if numbers[k] == current { return false }; numbers[k] = current; return true }
}

private final class Lifetimes {
    /// Blocks which the value is still alive at the end of.
    var live: Marks
    /// Blocks in which it ends, with the number of the instruction.
    var ends: [Int: (order: Int32, user: SwiftObject)] = [:]
    var ending: [Use] = [], uses: [Use] = [], extending: [Use] = []
    init(_ count: Int) { live = Marks(count) }
}

extension SldVerifier {
    func ownership() {
        let l = Lifetimes(blocks.count)
        forEachBlock { k, n in
            for a in n.nsilArguments { check(a, l) }
            forEachInst(k) { p, n in
                if isFull { return }
                accept(n)
                forward(n)
            }
            forEachInst(k) { p, n in
                if isFull { return }
                if n.nsilKind.category == .single { check(p, l) }
                for r in n.extra?.results ?? [] { check(r, l) }
            }
        }
    }

    private func kind(_ v: SwiftObject) -> NsilOwnership { BridgedValue(obj: v).getOwnership() }

    private func accept(_ n: NsilInstNode) {
        // An enum case without a payload has no ownership either.
        if n.nsilKind == .storeInst, n.flags[NsilBit.ownership] == 3, kind(n.nsilOperands![0].value!) != .None {
            return report("[trivial] for a value that is \(sldName(kind(n.nsilOperands![0].value!)))")
        }
        if n.nsilKind == .borrowedFromInst, case let have = kind(n.nsilOperands![0].value!), have != .Guaranteed {
            return report("the borrowed value is \(sldName(have)), not guaranteed")
        }
        for i in 0 ..< Int(n.numOperands - n.numTypeDependent) {
            let o = BridgedOperand(op: n.nsilOperands! + i), have = kind(n.nsilOperands![i].value!), use = nsilOperandOwnership(o)
            if nsilCanAccept(use, have) { continue }
            let want = nsilConstraint(use).kind
            report("operand \(i) is \(sldName(have))" + (want.map { ", not \(sldName($0))" } ?? ", which can't be used like this"))
        }
    }

    /// The results of a terminator that forwards its operand have the operand's ownership.
    private func forward(_ n: NsilInstNode) {
        switch n.nsilKind {
        case .switchEnumInst, .checkedCastBranchInst: break
        default: return
        }
        let stored = n.storedOwnership
        for i in 0 ..< n.extra!.numSuccessors {
            for a in nsilBlock(n.extra!.successors![i].target!).nsilArguments {
                let have = kind(a)
                if have == stored || have == .None && a.getAs(NsilValueNode.self).nsilValueType.isTrivial(f) { continue }
                report("the argument of target \(i) is \(sldName(have)), but the operand \(sldName(stored))")
            }
        }
    }

    // MARK: one value

    private func isLinkedTo(_ u: Use, _ k: NsilInstKind) -> Bool { nsilInst(u.pointee.user).nsilKind == k }

    private func forEachUse(_ v: SwiftObject, _ body: (Use, NsilOperandUse) -> Void) {
        var u = v.getAs(NsilValueNode.self).firstUse
        while let q = u {
            u = q.pointee.nextUse
            let use = nsilOperandOwnership(BridgedOperand(op: q))
            if use != .NonUse && use != .DebugUse { body(q, use) }
        }
    }

    /// Only values that begin a lifetime: what a guaranteed value is made of ends with it.
    private func check(_ v: SwiftObject, _ l: Lifetimes) {
        let n = v.getAs(NsilValueNode.self), have = kind(v)
        l.ending = []; l.uses = []; l.extending = []
        switch have {
        case .None, .Unowned: return
        case .Owned:
            forEachUse(v) { u, use in
                if isLinkedTo(u, .extendLifetimeInst) { l.extending.append(u); return }
                if nsilConstraint(use).endsLifetime { l.ending.append(u); return }
                l.uses.append(u)
                addScope(of: u, to: &l.uses)
            }
            // From unowned: "trust me, I know what I'm doing".
            if l.ending.isEmpty, n.nodeKind == .singleValueInstruction, n.nsilKind == .uncheckedOwnershipConversionInst, kind(nsilInst(v).nsilOperands![0].value!) == .Unowned { return }
            if l.ending.isEmpty && isForgotten(v) { return }
            if l.ending.isEmpty && l.extending.isEmpty { return report("the owned value is never consumed", value: v) }
        case .Guaranteed:
            let begins: Bool
            var mayEnd = false
            switch n.nodeKind {
            case .argument: begins = isPhiArgument(v) && BridgedArgument(obj: v).isReborrow()
            case .singleValueInstruction:
                // Its phi says when it ends.
                if n.nsilKind == .borrowedFromInst { return }
                // From something else to guaranteed: the instruction may have an end, it needn't.
                if n.nsilKind == .uncheckedOwnershipConversionInst { mayEnd = true }
                begins = n.nsilKind == .beginBorrowInst || n.nsilKind == .loadBorrowInst || mayEnd
            case .multiValueResult:
                // What a coroutine yields lasts until the call ends.
                guard let (b, k) = beginApply(v) else { begins = false; break }
                let results = b.extra!.results, token = results.count - (calleeKind(b) == 3 ? 2 : 1)
                if k == token {
                    forEachUse(v) { u, use in if nsilConstraint(use).endsLifetime { l.ending.append(u) } }
                    // No end at all: the step before has seen that nothing returns after it.
                    if !l.ending.isEmpty { linear(v, l) }
                    return
                }
                gather(v, l)
                if !l.ending.isEmpty { return report("the borrow is not its own to end", at: l.ending[0].pointee.user) }
                forEachUse(results[token]) { u, use in if nsilConstraint(use).endsLifetime { l.ending.append(u) } }
                if l.ending.isEmpty { return }
                return linear(v, l)
            default: begins = false
            }
            gather(v, l)
            if !begins {
                if let e = l.ending.first { report("the borrow is not its own to end", at: e.pointee.user) }
                return
            }
            if mayEnd && l.ending.isEmpty { return }
            if l.ending.isEmpty && isForgotten(v) { return }
            if l.ending.isEmpty && l.extending.isEmpty { return report("the borrow never ends", value: v) }
        }
        linear(v, l)
    }

    private func isPhiArgument(_ v: SwiftObject) -> Bool {
        let k = number[v.getAs(NsilOwnedValueNode.self).owner!]!
        return k > 0 && predecessors[k].allSatisfy { nsilInst(nsilBlock(blocks[$0]).last!).nsilKind == .branchInst }
    }

    /// The uses of a guaranteed value, of what is taken out of it and of addresses inside.
    private func gather(_ v: SwiftObject, _ l: Lifetimes) {
        var work = [v], seen: Set<SwiftObject> = [v]
        func push(_ r: SwiftObject) { if seen.insert(r).inserted { work.append(r) } }
        while let p = work.popLast() {
            let isAddress = p.getAs(NsilValueNode.self).nsilValueType.isAddress()
            forEachUse(p) { u, use in
                let n = nsilInst(u.pointee.user)
                if n.nsilKind == .extendLifetimeInst { if p == v { l.extending.append(u) }; return }
                if isAddress {
                    l.uses.append(u)
                    // Projections, accesses and what is borrowed from memory.
                    if n.nsilKind == .loadBorrowInst || n.nsilKind == .storeBorrowInst || n.nsilKind == .beginApplyInst { addScope(of: u, to: &l.uses) }
                    if n.nsilKind.category == .single, n.nsilValueType.isAddress(), n.nsilKind != .storeBorrowInst, u == n.nsilOperands! { push(u.pointee.user) }
                    return
                }
                if nsilConstraint(use).endsLifetime {
                    // The borrowed-from of a phi stands for it.
                    let isPhi = p != v && nsilInst(p).nsilKind == .borrowedFromInst && nsilInst(p).nsilOperands![0].value == v
                    if p == v || isPhi { l.ending.append(u) } else if p.getAs(NsilValueNode.self).nodeKind != .singleValueInstruction || nsilInst(p).nsilKind != .borrowedFromInst {
                        report("the borrow is not its own to end", at: u.pointee.user)
                    }
                    return
                }
                l.uses.append(u)
                switch use {
                case .GuaranteedForwarding:
                    if n.nsilKind == .branchInst { return }
                    if n.nsilKind.category == .single && kind(u.pointee.user) == .Guaranteed { push(u.pointee.user) }
                    for r in n.extra?.results ?? [] where kind(r) == .Guaranteed { push(r) }
                    if n.nsilKind.category == .term {
                        for k in 0 ..< n.extra!.numSuccessors { for a in nsilBlock(n.extra!.successors![k].target!).nsilArguments where kind(a) == .Guaranteed { push(a) } }
                    }
                case .Borrow: addScope(of: u, to: &l.uses)
                case .InteriorPointer, .AnyInteriorPointer:
                    if n.nsilKind.category == .single && n.nsilValueType.isAddress() { push(u.pointee.user) }
                default: break
                }
            }
        }
    }

    /// A use that begins a scope of its own lasts until that ends.
    private func addScope(of u: Use, to uses: inout [Use]) {
        let n = nsilInst(u.pointee.user)
        var work: [SwiftObject]
        switch n.nsilKind {
        case .beginBorrowInst, .storeBorrowInst, .loadBorrowInst, .borrowedFromInst: work = [u.pointee.user]
        case .partialApplyInst: if !n.flags[NsilBit.onStack] { return }; work = [u.pointee.user]
        // What it returns ends the scope only if it is an owned value and copies don't matter.
        case .markDependenceInst:
            if nsilOperandOwnership(BridgedOperand(op: u)) != .Borrow || kind(u.pointee.user) != .Owned || !n.nsilValueType.isEscapable(f) { return }
            work = [u.pointee.user]
        case .beginApplyInst:
            let r = n.extra!.results
            forEachUse(r[r.count - (calleeKind(n) == 3 ? 2 : 1)]) { e, use in if nsilConstraint(use).endsLifetime { uses.append(e) } }
            return
        default: return
        }
        // An owned one, such as a closure, may go through conversions before it is destroyed.
        var seen = Set(work)
        while let p = work.popLast() {
            forEachUse(p) { e, use in
                guard nsilConstraint(use).endsLifetime else { return }
                uses.append(e)
                let m = nsilInst(e.pointee.user)
                if use == .ForwardingConsume, m.nsilKind.category == .single, kind(e.pointee.user) == .Owned, seen.insert(e.pointee.user).inserted { work.append(e.pointee.user) }
            }
        }
    }

    /// Incomplete lifetimes: nothing ends it, and nothing leads from here to an exit.
    private func isForgotten(_ v: SwiftObject) -> Bool { lifetimes == .incomplete && isDeadEnd[startBlock(v)] }

    // MARK: linear lifetimes

    private func startBlock(_ v: SwiftObject) -> Int {
        switch v.getAs(NsilValueNode.self).nodeKind {
        case .argument, .functionArgument: return number[v.getAs(NsilOwnedValueNode.self).owner!]!
        case .multiValueResult: return position(v.getAs(NsilOwnedValueNode.self).owner!).block
        default: return position(v).block
        }
    }

    private func position(_ p: SwiftObject) -> (block: Int, order: Int32) { (number[nsilInst(p).parent!]!, nsilInst(p).order) }

    /// `ending` once on every way from the definition, and `uses` before it.
    private func linear(_ v: SwiftObject, _ l: Lifetimes) {
        let start = startBlock(v), isOwned = kind(v) == .Owned
        let end = isOwned ? "consumed" : "ended"
        l.ends.removeAll(keepingCapacity: true)
        l.live.clear()
        var work: [Int] = []
        for u in l.ending {
            let (k, order) = position(u.pointee.user)
            if let other = l.ends[k] { return report(other.user == u.pointee.user ? "the value is \(end) twice by one instruction" : "\(origin(v)) is \(end) a second time in this block", at: u.pointee.user) }
            l.ends[k] = (order, u.pointee.user)
            if k != start { work += predecessors[k] }
        }
        // extend_lifetime stands for the rest of a way that ends nowhere.
        var extended: [Int: Int32] = [:]
        for u in l.extending {
            let (k, order) = position(u.pointee.user)
            if let e = l.ends[k], e.order < order { return report("\(origin(v)) is used after it was \(end)", at: u.pointee.user) }
            extended[k] = max(order, extended[k] ?? order)
            if k != start && l.ends[k] == nil { work += predecessors[k] }
        }
        var visited: [Int] = []
        while let k = work.popLast() {
            if !l.live.insert(k) { continue }
            visited.append(k)
            if let e = l.ends[k] { return report("\(origin(v)) is \(end) here and again later", at: e.user) }
            if k != start { work += predecessors[k] }
        }
        for k in visited {
            for s in successors[k] where !l.live.contains(s) && l.ends[s] == nil && extended[s] == nil {
                if lifetimes == .incomplete && isDeadEnd[s] { continue }
                return report("the value is not \(end) on the way through bb\(s)", value: v)
            }
        }
        for u in l.uses {
            let (k, order) = position(u.pointee.user)
            if l.live.contains(k) { continue }
            if let e = l.ends[k], order < e.order || (order == e.order && isParallel(u)) { continue }
            if let e = extended[k], order <= e { continue }
            // Forgotten on the way to here, but not ended.
            if lifetimes == .incomplete && isDeadEnd[k] && l.ends[k] == nil && !isAfterEnd(k, l, start) { continue }
            return report("\(origin(v)) is used after it was \(end)", at: u.pointee.user)
        }
    }

    /// Whether the value may have ended before block `k`.
    private func isAfterEnd(_ k: Int, _ l: Lifetimes, _ start: Int) -> Bool {
        var seen = [Bool](repeating: false, count: blocks.count), work = Array(l.ends.keys)
        while let b = work.popLast() {
            for s in successors[b] where s != start && !seen[s] {
                if s == k { return true }
                seen[s] = true
                work.append(s)
            }
        }
        return false
    }

    /// A use by the instruction that also ends the lifetime. Upstream allows these
    /// (isParallelOperand), and wonders about mark_dependence.
    private func isParallel(_ u: Use) -> Bool {
        let use = nsilOperandOwnership(BridgedOperand(op: u))
        return use == .Reborrow || use == .GuaranteedForwarding || isLinkedTo(u, .markDependenceInst)
    }
}
