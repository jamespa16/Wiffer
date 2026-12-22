// What upstream's comments state and the model implies: use lists,
// predecessors, loop headers. The printer computes them; the parser compares
// them with the comments and keeps only what differs (an order).

/// Use lists of one body (or one transform block), reused between bodies.
struct StxUses {
    /// Per value number: where its users start in `users`.
    var starts: [UInt32] = []
    /// The users' numbers. A value's users are in the usual order of upstream's
    /// use lists, the reverse of the order in which the uses were added.
    var users: [UInt32] = []

    func users(of v: Int) -> ArraySlice<UInt32> { users[Int(starts[v])..<Int(starts[v + 1])] }

    mutating func compute(_ insts: ArraySlice<StxInst>, _ body: StxBody, _ ctx: StxContext, numbers: Int) {
        starts.removeAll(keepingCapacity: true)
        for _ in 0...numbers { starts.append(0) }
        var opened: [UInt32: UInt32] = [:], haveOpened = false
        body.args.withUnsafeBufferPointer { args in
            /// Every use of an instruction, in order.
            func each(_ inst: StxInst, _ use: (Int) -> Void) {
                let types = inst.extra == 0 ? 0..<0 : body.extras[Int(inst.extra) - 1].typeDefs
                // The value a witness_method names is its type-def, not another use.
                if inst.op != .witness_method || types.isEmpty {
                    for k in Int(inst.firstArg)..<Int(inst.firstArg) + Int(inst.argCount)
                    where args[k].kind == .value && args[k].a != StxArg.undef { use(Int(args[k].a)) }
                }
                for k in types where Int(body.words[k]) < numbers { use(Int(body.words[k])) }
                // These use the value that opened their element's type too, but
                // upstream leaves the `type-defs` comment out.
                switch inst.op {
                case .pack_element_get, .tuple_pack_element_addr, .tuple_pack_extract:
                    if !haveOpened { haveOpened = true; opened = body.openedElements(insts, ctx) }
                    for a in body.args(inst) where a.kind == .type {
                        for id in ctx.openedIDs(StxSILType(bits: a.a).type) {
                            if let v = opened[id], Int(v) < numbers { use(Int(v)) }
                        }
                    }
                default: break
                }
            }
            for inst in insts { each(inst) { starts[$0] += 1 } }
            // Ends first; filling moves each back to its start, last user first.
            var sum: UInt32 = 0
            for i in 0...numbers { sum += starts[i]; starts[i] = sum }
            users.removeAll(keepingCapacity: true)
            users.reserveCapacity(Int(sum))
            for _ in 0..<sum { users.append(0) }
            for inst in insts {
                each(inst) { v in
                    starts[v] -= 1
                    users[Int(starts[v])] = inst.number
                }
            }
        }
    }

    /// Replaces the lists that `orders` give for this transform (0: the body).
    mutating func apply(_ orders: ArraySlice<StxOrder>, _ body: StxBody) {
        for o in orders {
            var i = Int(starts[Int(o.key)])
            for k in o.words { users[i] = body.words[k]; i += 1 }
        }
    }
}

extension StxContext {
    /// The ids of the opened types in a type, `@pack_element(3) T` and
    /// `@opened(3, any P) Self`: each once, in the order of the text.
    func openedIDs(_ t: StxType) -> [UInt32] {
        var out: [UInt32] = [], seen: Set<UInt32> = [], work = [t]
        while let t = work.popLast() {
            if !seen.insert(t.id).inserted { continue }
            let n = self[t]
            if n.kind == .attributed && n.count > 1 && (n.name == words.opened || n.name == words.pack_element) {
                var v: UInt32 = 0
                for ch in bytes(elem(t, 1).label) where StxParser.isDigit(ch) { v = v &* 10 &+ UInt32(ch - 0x30) }
                if !out.contains(v) { out.append(v) }
            }
            for e in elems(t).reversed() where !e.type.isNone { work.append(e.type) }
        }
        return out
    }
}

extension StxBody {
    /// The values that open pack elements and existentials, by the id in
    /// `@pack_element(3)` and `@opened(3, any P)`.
    func openedElements(_ insts: ArraySlice<StxInst>, _ ctx: StxContext) -> [UInt32: UInt32] {
        var out: [UInt32: UInt32] = [:]
        for i in insts {
            switch i.op {
            case .open_pack_element:
                if let a = arg(i, .int) { out[a.a] = i.number }
            case .open_existential_addr, .open_existential_ref, .open_existential_metatype, .open_existential_box,
                 .open_existential_box_value, .open_existential_value:
                if let a = arg(i, .type), let id = ctx.openedIDs(StxSILType(bits: a.a).type).first { out[id] = i.number }
            default: break
            }
        }
        return out
    }

    /// Per block, its predecessors in the usual order (the last one first).
    func predecessors() -> [[UInt32]] {
        var out = [[UInt32]](repeating: [], count: blocks.count)
        var b = blocks.count - 1
        while b >= 0 {
            for t in successors(b).reversed() { out[Int(t)].append(UInt32(b)) }
            b -= 1
        }
        return out
    }

    func successors(_ block: Int) -> [UInt32] {
        guard let last = blocks[block].insts.last else { return [] }
        var out: [UInt32] = []
        for a in args(insts[last]) where a.kind == .block { out.append(a.a) }
        return out
    }

    /// The targets of back edges of a depth-first walk from the entry (what
    /// upstream's findLoopHeaders finds), for the `// Loop header` comments.
    func loopHeaders() -> [Bool] {
        var header = [Bool](repeating: false, count: blocks.count)
        guard blocks.count > 1 else {
            if blocks.count == 1 && successors(0).contains(0) { header[0] = true }
            return header
        }
        var state = [UInt8](repeating: 0, count: blocks.count) // 1 on the stack, 2 done
        var stack: [(block: Int, next: Int, successors: [UInt32])] = [(0, 0, successors(0))]
        state[0] = 1
        while let top = stack.last {
            if top.next == top.successors.count { state[top.block] = 2; stack.removeLast(); continue }
            stack[stack.count - 1].next += 1
            let t = Int(top.successors[top.next])
            if state[t] == 0 { state[t] = 1; stack.append((t, 0, successors(t))) }
            else if state[t] == 1 { header[t] = true }
        }
        return header
    }
}

extension StxParser {
    /// Compares the comments with the model, and keeps orders that differ.
    func checkComments(_ body: StxBody) {
        let lists = scratch.lists
        // Uses. The function's own comments, then each transform's.
        scratch.uses.compute(body.insts[...], body, ctx, numbers: Int(body.numberCount))
        var transform: UInt32 = 0
        var later: [StxListComment] = []
        for n in scratch.useComments {
            if n.transform != 0 { later.append(n); continue }
            compareUses(n, body, lists)
        }
        for n in later {
            if n.transform != transform {
                transform = n.transform
                let t = body.transforms[Int(transform) - 1]
                scratch.uses.compute(body.transformInsts[t.insts], body, ctx, numbers: transformNumbers(body, t))
            }
            compareUses(n, body, lists)
        }
        body.useOrders.sort { $0.transform != $1.transform ? $0.transform < $1.transform : $0.key < $1.key }

        guard !scratch.predecessorComments.isEmpty || !scratch.loopHeaders.isEmpty else { return }
        let predecessors = body.predecessors()
        for n in scratch.predecessorComments {
            let want = lists[n.list]
            let have = predecessors[Int(n.first)]
            if have.elementsEqual(want) { continue }
            if have.sorted().elementsEqual(want.sorted()) { keep(want[...], 0, n.first, &body.predecessorOrders, body) }
        }
        let headers = body.loopHeaders()
        var printed = [Bool](repeating: false, count: headers.count)
        for h in scratch.loopHeaders where Int(h) < printed.count { printed[Int(h)] = true }
        for i in 0..<headers.count where headers[i] != printed[i] { body.blocks[i].loopHeaderDiffers = true }
    }

    private func transformNumbers(_ body: StxBody, _ t: StxBlock) -> Int { body.numbers(ofTransform: t) }

    private func compareUses(_ n: StxListComment, _ body: StxBody, _ lists: [UInt32]) {
        var at = n.list.lowerBound
        let numbers = scratch.uses.starts.count - 1
        for v in Int(n.first)..<Int(n.first) + Int(n.valueCount) where v < numbers {
            let have = scratch.uses.users(of: v)
            guard at + have.count <= n.list.upperBound else { return }
            let want = lists[at..<at + have.count]
            at += have.count
            if have.elementsEqual(want) { continue }
            // Another order of the same users is worth keeping; anything else
            // is a comment that doesn't fit, and printing shows it.
            if have.sorted() == want.sorted() { keep(want, n.transform, UInt32(v), &body.useOrders, body) }
        }
    }

    private func keep(_ list: ArraySlice<UInt32>, _ transform: UInt32, _ key: UInt32, _ orders: inout [StxOrder], _ body: StxBody) {
        let from = body.words.count
        body.words.append(contentsOf: list)
        orders.append(StxOrder(transform: transform, key: key, words: from..<body.words.count))
    }
}

extension StxBody {
    /// How many numbers a transform's values and instructions have.
    func numbers(ofTransform t: StxBlock) -> Int {
        guard let last = t.insts.last else { return t.argCount }
        return Int(transformInsts[last].number) + max(1, Int(transformInsts[last].resultCount))
    }
}
