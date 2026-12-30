// The verifier's step for memory: what is in an alloc_stack, an indirect argument or a yielded
// address is initialised before it is read and destroyed, and is gone at the end, on every way
// through a function in ownership form (MemoryLifetimeVerifier.cpp, MemoryLocations.cpp and
// BitDataflow.cpp). Only memory that no unknown instruction uses is looked at: with one of
// those, a location is left out as a whole.
// Upstream counts an enum as trivial if one of its cases is, and says nothing if it is destroyed
// twice. Here what was destroyed or taken on some way must not be destroyed again.

struct SldBits: Equatable {
    var words: [UInt64]
    init(count: Int = 0, all: Bool = false) {
        words = [UInt64](repeating: all ? ~0 : 0, count: (count + 63) / 64)
        if all && count % 64 != 0 { words[words.count - 1] = 1 << UInt64(count % 64) - 1 }
    }
    /// Those past the end are not set.
    subscript(_ i: Int) -> Bool {
        get { i >> 6 < words.count && words[i >> 6] >> UInt64(i & 63) & 1 != 0 }
        set {
            while i >> 6 >= words.count { if !newValue { return }; words.append(0) }
            if newValue { words[i >> 6] |= 1 << UInt64(i & 63) } else { words[i >> 6] &= ~(1 << UInt64(i & 63)) }
        }
    }
    mutating func formUnion(_ b: SldBits) {
        while words.count < b.words.count { words.append(0) }
        for i in 0 ..< b.words.count { words[i] |= b.words[i] }
    }
    mutating func subtract(_ b: SldBits) { for i in 0 ..< min(words.count, b.words.count) { words[i] &= ~b.words[i] } }
    mutating func formIntersection(_ b: SldBits) { for i in 0 ..< words.count { words[i] &= i < b.words.count ? b.words[i] : 0 } }
    func intersection(_ b: SldBits) -> SldBits { var r = self; r.formIntersection(b); return r }
    func subtracting(_ b: SldBits) -> SldBits { var r = self; r.subtract(b); return r }
    func forEach(_ body: (Int) -> Void) {
        for (i, w) in words.enumerated() {
            var w = w
            while w != 0 { body(i << 6 + w.trailingZeroBitCount); w &= w - 1 }
        }
    }
}

/// Memory and its parts: each struct or tuple element, enum payload or opened existential that
/// something projects is a location of its own below the whole.
struct SldMemoryLocations {
    struct Location {
        var value: Value
        let parent: Int
        let isTrivial: Bool
        /// Itself, unless it is wholly made up of parts, and all that is below.
        var parts = SldBits()
        var selfAndParents = SldBits()
        /// Elements that are no location of their own; -1: not counted yet.
        var uncovered = -1, uncoveredNonTrivial = -1
    }
    private(set) var all: [Location] = []
    private var index: [SwiftObject: Int] = [:]
    private var trivial: [UnsafeRawPointer: Bool] = [:]
    private let function: Function
    /// More than this in a function are not looked at: the time is quadratic.
    static let limit = 4096

    init(_ f: Function) { function = f }

    mutating func clear() { all = []; index = [:] }

    /// Of an address, nil: none that is looked at.
    subscript(_ v: Value) -> Int? {
        var v = v
        while true {
            if let a = v as? BeginAccessInst { v = a.address } else if let d = v as? MarkDependenceInst { v = d.value } else { break }
        }
        return index[v.bridged.obj]
    }

    mutating func nonTrivial() -> SldBits {
        var r = SldBits(count: all.count)
        for i in all.indices { count(i); if all[i].uncoveredNonTrivial != 0 { r[i] = true } }
        return r
    }

    /// With all that is below; then nothing of it, or an unknown use, is left out.
    mutating func add(_ root: Value) {
        if root.type.isEmpty(in: function) || hasUnreferenceableStorage(root.type) || all.count >= Self.limit { return }
        let first = all.count
        all.append(location(root, -1, isTrivial(root.type)))
        var added: [Value] = [root], work = [(root, first)], known: [Int: Int] = [:]
        index[root.bridged.obj] = first
        while let (v, at) = work.popLast() {
            var isKnown = all.count < Self.limit
            for u in v.uses where isKnown && !u.isTypeDependent { isKnown = use(u, at, &work, &known, &added) }
            if !isKnown {
                all.removeSubrange(first...)
                for a in added { index[a.bridged.obj] = nil }
                return
            }
        }
    }

    private func location(_ v: Value, _ parent: Int, _ isTrivial: Bool) -> Location {
        var l = Location(value: v, parent: parent, isTrivial: isTrivial)
        l.parts[all.count] = true
        if parent >= 0 { l.selfAndParents = all[parent].selfAndParents }
        l.selfAndParents[all.count] = true
        return l
    }

    /// False: not known to be harmless.
    private mutating func use(_ u: Operand, _ at: Int, _ work: inout [(Value, Int)], _ known: inout [Int: Int], _ added: inout [Value]) -> Bool {
        let i = u.instruction
        switch i.bridged.node.nsilKind {
        case .structElementAddrInst: return project(i, at, (i as! StructElementAddrInst).fieldIndex, &work, &known, &added)
        case .tupleElementAddrInst: return project(i, at, (i as! TupleElementAddrInst).fieldIndex, &work, &known, &added)
        case .beginAccessInst: work.append((i as! BeginAccessInst, at))
        case .uncheckedBorrowEnumDataAddrInst:
            // Not of its scratch space.
            return u.index != 0 || project(i, at, 0, &work, &known, &added)
        case .initExistentialAddrInst, .openExistentialAddrInst, .initEnumDataAddrInst, .uncheckedTakeEnumDataAddrInst, .uncheckedInPlaceEnumDataAddrInst,
             .storeBorrowInst:
            return project(i, at, 0, &work, &known, &added)
        case .loadBorrowInst: return !(i as! LoadBorrowInst).uses.contains { $0.instruction is BranchInst }
        case .markDependenceInst: if u.index == 0 { work.append((i as! MarkDependenceInst, at)) }
        case .applyInst: if (i as! ApplyInst).type.isAddress { return project(i, at, 0, &work, &known, &added) }
        case .debugValueInst, .injectEnumAddrInst, .selectEnumAddrInst, .existentialMetatypeInst, .valueMetatypeInst, .isUniqueInst, .fixLifetimeInst,
             .loadInst, .storeInst, .endAccessInst, .destroyAddrInst, .checkedCastAddrBranchInst, .uncheckedRefCastAddrInst, .unconditionalCheckedCastAddrInst,
             .tryApplyInst, .beginApplyInst, .partialApplyInst, .copyAddrInst, .yieldInst, .deallocStackInst, .switchEnumAddrInst, .witnessMethodInst,
             .endBorrowInst: break
        default: return false
        }
        return true
    }

    private mutating func project(_ i: Instruction, _ parent: Int, _ field: Int, _ work: inout [(Value, Int)], _ known: inout [Int: Int], _ added: inout [Value]) -> Bool {
        let v = i as! SingleValueInstruction
        if v.type.isEmpty(in: function) || hasUnreferenceableStorage(v.type) { return false }
        let key = parent << 24 | min(field, 1 << 24 - 1)
        let own: Int
        if let k = known[key] {
            own = k
            if !(v is OpenExistentialAddrInst), all[k].value.type != v.type {
                // One type of payload for a location, or of what is in an existential. An
                // opened one has no parts and makes no difference.
                if !(all[k].value is OpenExistentialAddrInst) { return false }
                all[k].value = v
            }
        } else {
            own = all.count
            known[key] = own
            all.append(location(v, parent, isTrivial(v.type) || all[parent].isTrivial))
            var p = parent
            while p >= 0 { all[p].parts[own] = true; p = all[p].parent }
            count(parent)
            update(parent, v.type, -1)
            if all[parent].uncovered == 0 {
                p = parent
                while p >= 0 { all[p].parts[parent] = false; p = all[p].parent }
            }
        }
        index[v.bridged.obj] = own
        added.append(v)
        work.append((v, own))
        return true
    }

    /// How many elements there are.
    private mutating func count(_ i: Int) {
        if all[i].uncovered >= 0 { return }
        all[i].uncovered = 0; all[i].uncoveredNonTrivial = 0
        let t = all[i].value.type
        if t.isStruct {
            guard let fields = t.getNominalFields(in: function) else { all[i].uncovered = 1 << 40; return }
            for f in fields { update(i, f, 1) }
        } else if t.isTuple { for e in t.tupleElements { update(i, e, 1) } } else { update(i, t, 1) }
    }
    private mutating func update(_ i: Int, _ t: Type, _ n: Int) {
        if t.isEmpty(in: function) { return }
        all[i].uncovered += n
        if isTrivial(t) || all[i].isTrivial { return }
        all[i].uncoveredNonTrivial += n
    }

    private func hasUnreferenceableStorage(_ t: Type) -> Bool {
        // Each type once: a struct with two of a struct with two of … has 2^n fields.
        var work = [t], seen: Set<UnsafeRawPointer> = []
        while let t = work.popLast() {
            guard seen.insert(UnsafeRawPointer(t.bridged.ast.type!)).inserted else { continue }
            if seen.count > 10_000 { return true }
            if t.isTuple { for e in t.tupleElements { work.append(e) } }
            guard t.isStruct else { continue }
            // Nor one whose fields are not known.
            guard let fields = t.getNominalFields(in: function) else { return true }
            for f in fields { work.append(f) }
        }
        return false
    }

    /// Unlike the type's own answer: an enum is trivial if any case is, since that may be what
    /// is in it; and so is an opened existential, whose type may be known to an optimisation
    /// that has removed the destroy.
    private mutating func isTrivial(_ t: Type) -> Bool {
        let key = UnsafeRawPointer(t.bridged.ast.type!)
        if let r = trivial[key] { return r }
        trivial[key] = t.isTrivial(in: function)        // a type inside itself
        let r = compute(t)
        trivial[key] = r
        return r
    }
    private mutating func compute(_ t: Type) -> Bool {
        if t.bridged.ast.node.kind == .archetype && t.bridged.ast.node.a == NsilArchetypeKind.opened.rawValue { return true }
        if t.isTuple {
            for e in t.tupleElements { if !isTrivial(e) { return false } }
            return true
        }
        if t.isStruct {
            guard let fields = t.getNominalFields(in: function) else { return false }
            for f in fields { if !isTrivial(f) { return false } }
            return true
        }
        if t.isFunction { return true }
        if t.isEnum, let cases = t.getEnumCases(in: function) {
            for c in cases { guard let p = c.payload else { return true }; if isTrivial(p) { return true } }
        }
        return t.isTrivial(in: function)
    }
}

extension SldVerifier {
    func memory() {
        var c = SldMemoryCheck(self)
        c.run()
    }

    /// Reachable blocks, those before others that they dominate.
    func order() -> [Int] {
        var r: [Int] = [], path = [(block: 0, at: 0)], seen = [Bool](repeating: false, count: blocks.count)
        seen[0] = true
        while let (k, at) = path.last {
            if at == successors[k].count { r.append(k); path.removeLast(); continue }
            path[path.count - 1].at += 1
            let t = successors[k][at]
            if !seen[t] { seen[t] = true; path.append((t, 0)) }
        }
        return r.reversed()
    }

    func place(of v: SwiftObject) -> String {
        let n = v.getAs(NsilValueNode.self)
        switch n.nodeKind {
        case .argument, .functionArgument:
            guard let b = v.getAs(NsilOwnedValueNode.self).owner, let k = number[b] else { return "an argument" }
            return "bb\(k) argument \(nsilBlock(b).nsilArguments.firstIndex(of: v) ?? -1)"
        case .instruction, .singleValueInstruction:
            var i = 0, q = nsilInst(v).nsilPrevious
            while let y = q { i += 1; q = nsilInst(y).nsilPrevious }
            return "\(nsilInst(v).nsilKind.name) at bb\(number[nsilInst(v).parent!] ?? -1) #\(i)"
        default: return "a call's result"
        }
    }
}

private struct SldMemoryState: Equatable {
    /// What is initialised on every way here, and what was destroyed or taken on some way.
    var full: SldBits, gone: SldBits
}

private struct SldMemoryCheck {
    let v: SldVerifier
    let function: Function
    var locations: SldMemoryLocations
    /// Memory that store_borrow writes to.
    var borrowed = SldBits()
    var nonTrivial = SldBits()
    /// Enums, too, that have a trivial case.
    var destroyable = SldBits()
    let effects = Function.nsilEffectFunctions()

    init(_ v: SldVerifier) {
        self.v = v
        function = v.f.obj.getAs(Function.self)
        locations = SldMemoryLocations(function)
    }

    mutating func run() {
        for a in function.arguments {
            switch a.convention {
            case .indirectIn, .indirectInGuaranteed, .indirectOut: if v.loweredAddresses { locations.add(a) }
            case .indirectInout: locations.add(a)
            default: break
            }
        }
        var local: [[AllocStackInst]] = Array(repeating: [], count: v.blocks.count)
        for (k, b) in function.blocks.enumerated() {
            for i in b.instructions {
                if let s = i as? AllocStackInst, !s.hasDynamicLifetime {
                    // On the way to an unreachable the dealloc_stack may be missing.
                    let ends = s.uses.filter { $0.instruction is DeallocStackInst }
                    if ends.count == 1 && ends.allSatisfy({ $0.instruction.parentBlock == b }) { local[k].append(s) } else { locations.add(s) }
                }
                if let a = i as? BeginApplyInst { for y in a.yieldedValues where isInMemory(a, y) { locations.add(y) } }
            }
        }
        if !locations.all.isEmpty { wholeFunction() }
        // What stays in a block needs no data flow.
        for (k, b) in function.blocks.enumerated() where !local[k].isEmpty {
            locations.clear()
            for s in local[k] { locations.add(s) }
            if locations.all.isEmpty { continue }
            findNonTrivial()
            borrowed = SldBits(count: locations.all.count)
            for i in b.instructions { if let s = i as? StoreBorrowInst { borrow(s) } }
            var state = SldMemoryState(full: SldBits(count: locations.all.count), gone: SldBits(count: locations.all.count))
            check(k, b, &state)
        }
    }

    // MARK: data flow

    private mutating func wholeFunction() {
        let n = locations.all.count, blocks = Array(function.blocks)
        findNonTrivial()
        borrowed = SldBits(count: n)
        for b in blocks { for i in b.instructions { if let s = i as? StoreBorrowInst { borrow(s) } } }
        let none = SldBits(count: n), all = SldBits(count: n, all: true)
        var start = SldMemoryState(full: none, gone: none)
        for a in function.arguments where a.convention != .indirectOut { set(&start, a) }
        var entry = [SldMemoryState](repeating: SldMemoryState(full: all, gone: none), count: blocks.count), exit = entry
        entry[0] = start
        let order = v.order()
        // What each block does to nothing and to everything: a bit doesn't depend on another one.
        var least = [SldMemoryState](repeating: SldMemoryState(full: none, gone: none), count: blocks.count)
        var most = [SldMemoryState](repeating: SldMemoryState(full: all, gone: all), count: blocks.count)
        for k in order {
            transfer(k, blocks[k], &least[k])
            transfer(k, blocks[k], &most[k])
        }
        var changes = true, first = true
        while changes {
            changes = false
            for k in order {
                var state = k == 0 ? start : SldMemoryState(full: all, gone: none)
                for p in v.predecessors[k] where v.reachable[p] {
                    state.full.formIntersection(exit[p].full)
                    state.gone.formUnion(exit[p].gone)
                }
                if !first && state == entry[k] { continue }
                changes = true
                entry[k] = state
                state.full.formIntersection(most[k].full); state.full.formUnion(least[k].full)
                state.gone.formIntersection(most[k].gone); state.gone.formUnion(least[k].gone)
                exit[k] = state
            }
            first = false
        }

        var atReturn = SldMemoryState(full: none, gone: none), atThrow = atReturn
        for a in function.arguments {
            switch a.convention {
            case .indirectInout, .indirectInGuaranteed: set(&atReturn, a); set(&atThrow, a)
            case .indirectOut: if a.index == errorIndex(v.fn.nsilType.node.function!) { set(&atThrow, a) } else { set(&atReturn, a) }
            default: break
            }
        }
        for k in order where !v.isDeadEnd[k] {
            var state = entry[k]
            check(k, blocks[k], &state)
            for p in v.predecessors[k] where v.reachable[p] {
                let e = exit[p].full
                let differs = entry[k].full.subtracting(e), other = e.subtracting(entry[k].full)
                var both = differs; both.formUnion(other)
                fail(both.intersection(nonTrivial), "is initialised on one way to bb\(k) and not on another", at: blocks[p].terminator, notTrivialEnums: true)
            }
            let t = blocks[k].terminator
            switch t.bridged.node.nsilKind {
            case .returnInst, .returnBorrowInst, .unwindInst:
                fail(atReturn.full.subtracting(exit[k].full), "is not initialised at the return", at: t)
                fail(exit[k].full.subtracting(atReturn.full).intersection(nonTrivial), "is still initialised at the return", at: t, notTrivialEnums: true)
            case .throwInst, .throwAddrInst:
                fail(atThrow.full.subtracting(exit[k].full), "is not initialised at the throw", at: t)
                fail(exit[k].full.subtracting(atThrow.full).intersection(nonTrivial), "is still initialised at the throw", at: t, notTrivialEnums: true)
            default: break
            }
        }
    }

    private func set(_ s: inout SldMemoryState, _ a: Value) {
        if let l = locations[a] { s.full.formUnion(locations.all[l].parts); s.gone.subtract(locations.all[l].parts) }
    }
    private func clear(_ s: inout SldMemoryState, _ a: Value) {
        if let l = locations[a] { s.full.subtract(locations.all[l].parts); s.gone.formUnion(locations.all[l].parts) }
    }
    private mutating func findNonTrivial() {
        nonTrivial = locations.nonTrivial()
        destroyable = SldBits(count: locations.all.count)
        for (i, l) in locations.all.enumerated() { destroyable[i] = !l.value.type.isTrivial(in: function) }
    }

    private mutating func borrow(_ s: StoreBorrowInst) {
        if let l = locations[s.destination] { borrowed.formUnion(locations.all[l].parts) }
    }

    /// What the terminator of the only predecessor does on the way here.
    private func onEntry(_ k: Int, _ b: BasicBlock, _ state: inout SldMemoryState) {
        guard let p = b.singlePredecessor else { return }
        if let a = p.terminator as? TryApplyInst {
            for o in a.argumentOperands where a.convention(of: o) == .indirectOut && isErrorResult(a, o) == (b != a.normalBlock) { set(&state, o.value) }
        } else if let c = p.terminator as? CheckedCastAddrBranchInst {
            switch c.consumptionKind {
            case .TakeAlways: clear(&state, c.source)
            case .TakeOnSuccess: if b == c.successBlock { clear(&state, c.source) }
            default: break
            }
            if b == c.successBlock, let d = c.destination { set(&state, d) }
        }
    }

    private func isErrorResult(_ a: ApplySite, _ o: Operand) -> Bool {
        a.calleeArgumentIndex(of: o) == errorIndex(a.substitutedCalleeType.bridged.node.function!)
    }
    /// It comes after the other results. -1: it isn't in memory, or there is none.
    private func errorIndex(_ f: NsilFunctionInfo) -> Int {
        guard let e = f.errorResult, e.convention == .Indirect else { return -1 }
        return f.results.filter { $0.convention == .Indirect || $0.convention == .Pack }.count
    }
    /// How a closure takes what it captures. It owns it, unless it is on the stack.
    private func captured(_ o: Operand, _ c: ArgumentConvention, _ i: Instruction) -> ArgumentConvention {
        guard let p = i as? PartialApplyInst else { return c }
        switch c {
        case .indirectIn, .indirectInGuaranteed, .indirectInCXX:
            if !p.isOnStack { return .indirectIn }
            return c == .indirectIn && p.hasCalledAtMostOnceSemantics && o.value.type.isAddress && o.value.type.isMoveOnly ? c : .indirectInGuaranteed
        default: return c
        }
    }
    private func isInMemory(_ a: BeginApplyInst, _ y: Value) -> Bool { y.type.isAddress && yielded(a, y).isIndirect }
    private func yielded(_ a: BeginApplyInst, _ y: Value) -> ArgumentConvention { a.convention(of: y as! MultipleValueInstructionResult) }

    /// checkBlock without the checks: what is initialised afterwards.
    private func transfer(_ k: Int, _ b: BasicBlock, _ state: inout SldMemoryState) { walk(k, b, &state, checks: false) }
    private func check(_ k: Int, _ b: BasicBlock, _ state: inout SldMemoryState) { walk(k, b, &state, checks: true) }

    // MARK: instructions

    private func walk(_ k: Int, _ b: BasicBlock, _ state: inout SldMemoryState, checks: Bool) {
        onEntry(k, b, &state)
        /// It has to be initialised.
        func need(_ a: Value, _ i: Instruction) {
            if checks, let l = locations[a] { fail(locations.all[l].parts.subtracting(state.full), "is not initialised", at: i) }
        }
        /// The same, but it may have been trivial.
        func needNonTrivial(_ a: Value, _ i: Instruction) {
            guard checks, let l = locations[a] else { return }
            let parts = locations.all[l].parts, wrong = parts.intersection(nonTrivial).subtracting(state.full)
            fail(wrong, "is not initialised", at: i)
            fail(parts.intersection(destroyable).intersection(state.gone).subtracting(wrong), "was destroyed or taken before", at: i)
        }
        func needEmpty(_ a: Value, _ i: Instruction, trivial: Bool = false) {
            guard checks, let l = locations[a] else { return }
            let full = locations.all[l].parts.intersection(state.full)
            fail(trivial ? full : full.intersection(nonTrivial), "is initialised already", at: i, notTrivialEnums: true)
        }
        func needWritable(_ a: Value, _ i: Instruction) {
            if checks, let l = locations[a], locations.all[l].parts.intersection(borrowed).words.contains(where: { $0 != 0 }) {
                fail(l, "belongs to a store_borrow and can't be written to or taken", at: i)
            }
        }
        for i in b.instructions {
            if checks && v.isFull { return }
            switch i.bridged.node.nsilKind {
            case .loadInst:
                let l = i as! LoadInst
                need(l.address, i)
                if l.loadOwnership == .take { clear(&state, l.address); needWritable(l.address, i) }
            case .storeInst:
                let s = i as! StoreInst
                switch s.storeOwnership {
                case .initialize: needEmpty(s.destination, i)
                case .assign: needNonTrivial(s.destination, i)
                default: break
                }
                set(&state, s.destination)
                needWritable(s.destination, i)
            case .storeBorrowInst: set(&state, (i as! StoreBorrowInst).destination)
            case .copyAddrInst:
                let c = i as! CopyAddrInst
                need(c.source, i)
                if c.isTakeOfSource { clear(&state, c.source); needWritable(c.source, i) }
                if c.isInitializationOfDestination { needEmpty(c.destination, i) } else { needNonTrivial(c.destination, i) }
                set(&state, c.destination)
                needWritable(c.destination, i)
            case .injectEnumAddrInst:
                // Without a payload the whole enum is initialised by this alone.
                let e = i as! InjectEnumAddrInst
                if hasNoPayload(e) { needEmpty(e.enum, i); set(&state, e.enum) }
                needWritable(e.enum, i)
            case .initExistentialAddrInst: needEmpty(i.operands[0].value, i); needWritable(i.operands[0].value, i)
            case .initEnumDataAddrInst: needWritable(i.operands[0].value, i)
            case .openExistentialAddrInst, .selectEnumAddrInst, .existentialMetatypeInst, .valueMetatypeInst, .isUniqueInst, .fixLifetimeInst:
                need(i.operands[0].value, i)
            case .uncheckedTakeEnumDataAddrInst: need(i.operands[0].value, i); needWritable(i.operands[0].value, i)
            case .destroyAddrInst:
                let a = i.operands[0].value
                needNonTrivial(a, i); clear(&state, a); needWritable(a, i)
            case .endBorrowInst:
                if let s = i.operands[0].value as? StoreBorrowInst { need(s.destination, i); clear(&state, s.destination) }
                else if let l = i.operands[0].value as? LoadBorrowInst, !l.isUnchecked { need(l.address, i) }
            case .uncheckedRefCastAddrInst, .unconditionalCheckedCastAddrInst:
                let from = i.operands[0].value, to = i.operands[1].value
                need(from, i)
                if !((i as? UnconditionalCheckedCastAddrInst)?.isCopy ?? false) { clear(&state, from) }
                needEmpty(to, i); set(&state, to); needWritable(to, i)
            case .checkedCastAddrBranchInst:
                let c = i as! CheckedCastAddrBranchInst
                need(c.source, i)
                if let d = c.destination { needEmpty(d, i) }
            case .tupleAddrConstructorInst:
                for o in i.operands.dropFirst() where o.value.type.isAddress { clear(&state, o.value) }
                set(&state, i.operands[0].value)
            case .applyInst, .tryApplyInst, .partialApplyInst, .beginApplyInst:
                let a = i.nsilAsApplySite!
                if i is BeginApplyInst {
                    let begin = i as! BeginApplyInst
                    for y in begin.yieldedValues where isInMemory(begin, y) { needEmpty(y, i, trivial: true); set(&state, y) }
                    // Upstream doesn't look at what goes in.
                    break
                }
                for o in a.argumentOperands { if let c = a.convention(of: o) { argument(o, captured(o, c, i), i) } }
            case .endApplyInst, .abortApplyInst:
                guard let begin = (i.operands[0].value as? MultipleValueInstructionResult)?.parentInstruction as? BeginApplyInst else { break }
                for y in begin.yieldedValues where isInMemory(begin, y) {
                    switch yielded(begin, y) {
                    case .indirectInout, .indirectInoutAliasable, .indirectInGuaranteed: needNonTrivial(y, i); clear(&state, y)
                    case .indirectIn, .indirectInCXX: needEmpty(y, i); clear(&state, y)
                    default: break
                    }
                }
            case .yieldInst: for o in i.operands { argument(o, (i as! YieldInst).convention(of: o), i) }
            case .deallocStackInst:
                let a = i.operands[0].value
                if !v.isDeadEnd[k] { needEmpty(a, i) }
                clear(&state, a)
            case .markDependenceInst, .markDependenceAddrInst:
                // A closure's base may be a `self` that is not whole yet.
                let base = i.operands[1].value
                if base.type.isAddress, !((i as? MarkDependenceInst)?.type.isFunction ?? false) { need(base, i) }
            default: break
            }
        }
        func argument(_ o: Operand, _ c: ArgumentConvention, _ i: Instruction) {
            if c != .indirectInGuaranteed { needWritable(o.value, i) }
            switch c {
            case .indirectIn, .indirectInCXX:
                need(o.value, i)
                if !(o.value.type.isTrivial(in: function) && !(i is YieldInst) && !mayWrite(i, o)) { clear(&state, o.value) }
            case .indirectOut:
                needEmpty(o.value, i)
                // In the successors.
                if i is TryApplyInst { break }
                if let a = i as? ApplyInst, a.isNonThrowing, isErrorResult(a, o) { break }
                set(&state, o.value)
            case .indirectInGuaranteed: need(o.value, i)
            case .indirectInout: needIfRead(o, i)
            case .indirectInoutAliasable: if !(i is PartialApplyInst) { needIfRead(o, i) }
            default: break
            }
        }
        /// An inout argument that isn't initialised is wrong only if the callee reads it.
        func needIfRead(_ o: Operand, _ i: Instruction) {
            guard checks, let l = locations[o.value] else { return }
            locations.all[l].parts.subtracting(state.full).forEach { m in
                let e = locations.all[m], isPartly = e.uncovered >= 0 && e.parts != only(m)
                if mayRead(i, o, isPartly ? nil : e.value) { fail(m, "is an argument and not initialised", at: i) }
            }
        }
    }

    private func only(_ i: Int) -> SldBits { var b = SldBits(); b[i] = true; return b }

    private func callee(_ i: Instruction) -> Function? { i.nsilAsFullApplySite?.referencedFunction }
    /// `address` nil: parts of the argument that have no address.
    private func mayRead(_ i: Instruction, _ o: Operand, _ address: Value?) -> Bool {
        if i is PartialApplyInst { return false }
        guard let f = callee(i) else { return true }
        guard let address else { return false }
        return effects.hasComputedSideEffects(f.bridged) && effects.argumentMayRead(f.bridged, o.bridged, address.bridged)
    }
    private func mayWrite(_ i: Instruction, _ o: Operand) -> Bool {
        guard let f = callee(i) else { return true }
        return !effects.hasComputedSideEffects(f.bridged) || effects.argumentMayWrite(f.bridged, o.bridged, o.value.bridged)
    }

    private func hasNoPayload(_ e: InjectEnumAddrInst) -> Bool {
        guard let p = payload(e.enum.type, e.caseIndex) else { return true }
        return p.isEmpty(in: function)
    }
    private func payload(_ t: Type, _ index: Int) -> Type? {
        guard let cases = t.getEnumCases(in: function) else { return nil }
        for c in cases where c.index == index { return c.payload }
        return nil
    }
    private func isTrivialCase(_ t: Type, _ index: Int) -> Bool { payload(t, index).map { $0.isTrivial(in: function) } ?? true }

    // MARK: reports

    private func fail(_ wrong: SldBits, _ what: String, at i: Instruction, notTrivialEnums: Bool = false) {
        wrong.forEach { l in if !v.isFull, !notTrivialEnums || !isTrivial(l, at: i) { fail(l, what, at: i) } }
    }
    private func fail(_ l: Int, _ what: String, at i: Instruction) {
        let x = locations.all[l].value
        v.report("the memory of \(v.place(of: x.bridged.obj)) \(what)", at: i.bridged.obj)
    }

    /// Whether there is something trivial in it at `i`, whatever its type: an enum case without a
    /// payload, a thin function.
    private func isTrivial(_ l: Int, at i: Instruction) -> Bool {
        let start = i.parentBlock
        var seen = Set([start.bridged.obj]), work = [start]
        while let b = work.popLast() {
            var at: Instruction? = b == start ? i : b.terminator, isStored: Bool? = nil
            while let x = at, isStored == nil { isStored = storesTrivial(l, x); at = x.previous }
            if isStored == true { continue }
            if b == function.entryBlock { return false }
            for p in b.predecessors where !leadsToTrivial(p, b) && seen.insert(p.bridged.obj).inserted { work.append(p) }
        }
        return true
    }

    /// Nil: it doesn't write to it.
    private func storesTrivial(_ l: Int, _ i: Instruction) -> Bool? {
        func contains(_ a: Value) -> Bool { locations[a].map { locations.all[$0].parts[l] } ?? false }
        if let e = i as? InjectEnumAddrInst, contains(e.enum) { return isTrivialCase(e.enum.type, e.caseIndex) }
        if let s = i as? StoreInst, contains(s.destination), s.source.type.isFunction || hasEnum(s.source.type) { return s.storeOwnership == .trivial }
        return nil
    }
    private func hasEnum(_ t: Type) -> Bool {
        var work = [t], steps = 0
        while let t = work.popLast() {
            steps += 1
            if t.isEnum || steps > 10_000 { return true }
            if t.isTuple { for e in t.tupleElements { work.append(e) } }
            if t.isStruct, let fields = t.getNominalFields(in: function) { for f in fields { work.append(f) } }
        }
        return false
    }
    private func leadsToTrivial(_ from: BasicBlock, _ to: BasicBlock) -> Bool {
        if from.terminator is SwitchValueInst { return true }
        guard let s = from.terminator as? SwitchEnumInstBase else { return false }
        guard let c = s.getUniqueCase(forSuccessor: to) else { return true }
        return isTrivialCase(s.enumOp.type, c)
    }
}
