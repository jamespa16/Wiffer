// One SIL function into lib/codegen's IR: blocks, arguments, calls and terminators. The
// other instructions are in slw_insts.swift.
//
// The SIL can come from a file: whatever doesn't fit together is an SlwError, and so is
// every instruction that isn't handled, by its name.

final class SlwFunctionLowering {
    static let maxSlot = 1 << 26
    /// So many references of a struct in memory are counted by a helper.
    static let countedByHelper = 4
    /// This is that helper: nothing in it is left to another one of its kind.
    var inHelper = false

    unowned(unsafe) let m: SlwModule
    unowned(unsafe) let f: CgFunction
    unowned(unsafe) let layouts: SlwLayouts
    /// nil: a helper.
    let function: Function?
    private let ownSignature: SlwSignature?
    var signature: SlwSignature { ownSignature! }
    /// Coroutines that were begun: their two tokens and their signature.
    var coroutines: [SwiftObject: (Int32, Int32, Int32)] = [:]
    var opened: [SlwArchetype: SlwOpened] = [:]
    /// The witness tables that a generic function gets for members of its type parameters.
    var memberTables: [UInt: [SlwTablePath]] = [:]
    var stackAllocs: [(address: Int32, old: Int32)] = []
    /// Where alloc_stacks are in `stackSlot` (shareStack).
    var stackOffsets: [SwiftObject: Int] = [:], stackSlot: Int32 = -1
    /// Those that haven't ended, the last one last; and how it is at the start of a block.
    var open: [SwiftObject] = []
    private var openAt: [SwiftObject: [SwiftObject]] = [:]

    /// The scalars of all values.
    var pool: [Int32] = []
    private var values: [SwiftObject: SlwValue] = [:]
    /// Where values are that were taken out of one in memory, and the slot of a struct whose
    /// fields come from a block's arguments (slw_fields.swift).
    var places: [SwiftObject: SlwPlace] = [:], joinedStructs: [SwiftObject: Int32] = [:]
    /// Addresses of fields in memory that are values themselves.
    var placeOfAddress: [Int32: SlwPlace] = [:]
    /// The slots behind the addresses of block arguments.
    var slotOfAddress: [Int32: Int32] = [:]
    /// The scalar arguments of a block, and the slots of those that stay in memory.
    private struct Block {
        var id: CgBlockID
        var layouts: [SlwLayout] = []
        var values: [SlwValue] = []
        var slots: [Int32] = []        // -1: scalars
        /// Arguments that are fields of one struct (slw_fields.swift): the struct's slot, and
        /// per argument its offset in it, or -1.
        var joinedSlot: Int32 = -1
        var joined: [Int32] = []
        func isJoined(_ k: Int) -> Bool { joinedSlot >= 0 && joined[k] >= 0 }
        /// Coming here takes more than handing over scalars.
        var hasMemory: Bool { joinedSlot >= 0 || slots.contains { $0 >= 0 } }
    }
    private var blocks: [SwiftObject: Block] = [:]
    private var resultAddress: Int32 = -1

    init(_ m: SlwModule, _ function: Function) throws(SlwError) {
        self.m = m; f = m.code; layouts = m.layouts
        self.function = function
        ownSignature = try m.signature(function.loweredFunctionType.rawType.bridged)
    }
    /// For a helper, which has no SIL.
    init(_ m: SlwModule) {
        self.m = m; f = m.code; layouts = m.layouts
        function = nil; ownSignature = nil
    }

    // MARK: Values

    func layout(_ t: Type) throws(SlwError) -> SlwLayout {
        let l = try layouts.layout(t.bridged)
        if l.isDynamic { throw SlwError("a value of the generic type " + slwName(t.bridged.ast)) }
        return l
    }
    /// Of a value: one address, if that is what it is.
    func valueLayout(_ t: Type) throws(SlwError) -> SlwLayout {
        if t.isAddress { return layouts.word }
        // The token of `once` only orders things.
        return t.bridged.ast.node.kind == .builtinSILToken ? layouts.empty : try layout(t)
    }

    func operand(_ i: Instruction, _ k: Int) throws(SlwError) -> Value {
        guard k < i.operands.count else { throw SlwError("too few operands") }
        return i.operands[k].value
    }
    func known(_ v: Value) -> SlwValue? { values[v.bridged.obj] }
    func value(of v: Value) throws(SlwError) -> SlwValue {
        if let x = values[v.bridged.obj] { return x }
        if v is Undef {
            let l = try valueLayout(v.type)
            guard let list = l.leaves else { return .memory(try storage(l)) }
            return value(list.map { zero($0.type) })
        }
        throw SlwError("a value is used before its definition")
    }
    func value(_ i: Instruction, _ k: Int) throws(SlwError) -> SlwValue { try value(of: try operand(i, k)) }
    /// Operand `k` as an address or another single word.
    func scalar(_ i: Instruction, _ k: Int) throws(SlwError) -> Int32 { try scalar(try value(i, k)) }
    func address(_ i: Instruction, _ k: Int) throws(SlwError) -> Int32 {
        guard try operand(i, k).type.isAddress else { throw SlwError("an operand is not an address") }
        return try scalar(i, k)
    }
    func bind(_ v: Value, _ x: SlwValue) throws(SlwError) {
        // A mistake here would be silent later.
        let l = try valueLayout(v.type)
        if let list = l.leaves {
            guard list.count == Int(x.count) else { throw SlwError("the result has another number of scalars than its type") }
            for (k, e) in list.enumerated() where f.type(pool[Int(x.at) + k]) != e.type { throw SlwError("the result has other scalars than its type") }
        } else if !x.isMemory { throw SlwError("the result has another number of scalars than its type") }
        values[v.bridged.obj] = x
    }
    func define(_ i: Instruction, _ x: SlwValue) throws(SlwError) {
        guard let v = i as? SingleValueInstruction else { throw SlwError("no result") }
        try bind(v, x)
    }
    func define(_ i: Instruction, _ x: Int32) throws(SlwError) { try define(i, value([x])) }

    func zero(_ t: CgType) -> Int32 {
        switch t {
        case .f32: return f.fconst(Float(0))
        case .f64: return f.fconst(Double(0))
        case .v128: return f.vzero()
        default: return f.iconst(t, 0)
        }
    }

    // MARK: The function

    func run() throws(SlwError) {
        guard let function else { throw SlwError("no body") }
        f.begin(symbol: try m.symbol(function), sig: signature.sig)
        // Its address may be used as that of a function that throws: `convert_function`
        // changes nothing then.
        f.clearsCarry = !signature.canThrow
        f.noSSE = m.runsWithoutSIMD(SlwModule.symbolName(function))
        f.retain = function.nsilFlags.contains(.markedAsUsed)
        f.noInline = function.nsilInlineStrategy == .NoInline
        f.section = SlwModule.attribute("section", function.nsilOtherAttributes)
        f.align = 1
        guard let entry = function.blocks.first else { throw SlwError("no body") }
        let order = try SlwFunctionLowering.order(entry)
        for b in order.dropFirst() {
            var x = Block(id: f.block())
            if let j = try join(b) { x.joinedSlot = j.slot; x.joined = j.offsets }
            for (k, a) in b.arguments.enumerated() {
                let l = try valueLayout(a.type)
                x.layouts.append(l)
                if x.isJoined(k) { x.values.append(.memory(-1)); x.slots.append(-1); continue }
                if let list = l.leaves {
                    x.values.append(value(list.map { f.param(x.id, $0.type) }))
                    x.slots.append(-1)
                } else {
                    if l.size > SlwFunctionLowering.maxSlot { throw SlwError("a stack slot of \(l.size) bytes") }
                    x.values.append(.memory(-1))
                    x.slots.append(f.slot(size: l.size, align: l.align))
                }
            }
            blocks[SwiftObject(b)] = x
        }
        shareStack(order)
        try arguments(entry)
        for (n, b) in order.enumerated() {
            if n > 0, let x = blocks[SwiftObject(b)] {
                f.start(x.id)
                func slotAddress(_ s: Int32) -> Int32 { let a = f.slotaddr(s); slotOfAddress[a] = s; return a }
                let struc = x.joinedSlot >= 0 ? slotAddress(x.joinedSlot) : -1
                for (k, a) in b.arguments.enumerated() {
                    if x.isJoined(k) {
                        try bindField(a, x.layouts[k], SlwPlace(base: struc, offset: Int(x.joined[k])))
                    } else { try bind(a, x.slots[k] < 0 ? x.values[k] : .memory(slotAddress(x.slots[k]))) }
                }
            }
            if !openAt.isEmpty { open = openAt[SwiftObject(b)] ?? [] }
            for i in b.instructions {
                do throws(SlwError) { try instruction(i) } catch { throw SlwError("\(i.nsilKind.name): " + error.message) }
            }
            if f.isOpen { throw SlwError("a block without a terminator") }
            if !coroutines.isEmpty || !stackAllocs.isEmpty {
                // Frames of coroutines nest whichever way a block is reached.
                if b.successors.count == 0 && !open.isEmpty && !(b.terminator is UnreachableInst) { throw SlwError("a coroutine that isn't ended") }
                for t in b.successors {
                    if let o = openAt[SwiftObject(t)], o != open { throw SlwError("a block that is reached with other coroutines open") }
                    openAt[SwiftObject(t)] = open
                }
            }
        }
    }

    /// One slot for all alloc_stacks, where those that never live at once share memory: what is
    /// open is the same on every way to a block. If that isn't so, each has its own.
    private func shareStack(_ order: [BasicBlock]) {
        struct Item: Equatable { var object: SwiftObject, end: Int }
        var openAt: [SwiftObject: [Item]] = [:], offsets: [SwiftObject: Int] = [:], size = 0, align = 1
        for b in order {
            var open = openAt[SwiftObject(b)] ?? []
            for i in b.instructions {
                if let a = i as? AllocStackInst {
                    guard let l = try? layout(a.type.objectType), !l.isDynamic, l.size <= SlwFunctionLowering.maxSlot else { return }
                    let start = (open.reduce(0) { max($0, $1.end) } + l.align - 1) & -l.align
                    offsets[SwiftObject(a)] = start
                    open.append(Item(object: SwiftObject(a), end: start + l.size))
                    size = max(size, start + l.size); align = max(align, l.align)
                } else if i.nsilKind == .deallocStackInst, let a = i.operands[0].value as? AllocStackInst {
                    guard let k = open.lastIndex(where: { $0.object == SwiftObject(a) }) else { return }
                    open.remove(at: k)
                }
            }
            for t in b.successors {
                if let o = openAt[SwiftObject(t)] { if o != open { return } } else { openAt[SwiftObject(t)] = open }
            }
        }
        if offsets.count < 2 || size > SlwFunctionLowering.maxSlot { return }
        stackOffsets = offsets
        stackSlot = f.slot(size: size, align: align)
    }

    /// The blocks that can be reached, each after those that dominate it.
    private static func order(_ entry: BasicBlock) throws(SlwError) -> [BasicBlock] {
        var out: [BasicBlock] = [], seen: Set<SwiftObject> = [SwiftObject(entry)]
        var stack: [(block: BasicBlock, next: Int)] = [(entry, 0)]
        while let top = stack.last {
            if top.next == 0, !(top.block.instructions.reversed().first is TermInst) { throw SlwError("a block that ends without a terminator") }
            let s = top.block.successors
            if top.next < s.count {
                // The last successor first: the first one then follows its block.
                let b = s[s.count - 1 - top.next]
                stack[stack.count - 1].next += 1
                if seen.insert(SwiftObject(b)).inserted { stack.append((b, 0)) }
            } else {
                out.append(top.block)
                stack.removeLast()
            }
        }
        out.reverse()
        return out
    }

    private func arguments(_ entry: BasicBlock) throws(SlwError) {
        guard entry.arguments.count == signature.arguments.count else { throw SlwError("the entry block has other arguments than the type") }
        var at = 0
        func next() -> Int32 { at += 1; return f.arg(at - 1) }
        if signature.resultInMemory { resultAddress = next() }
        var all: [SlwValue] = []
        for a in signature.arguments { all.append(try receive(a, next)) }
        for (k, a) in entry.arguments.enumerated() {
            guard a.type.isAddress == (signature.arguments[k].layout == nil) else { throw SlwError("the entry block has other arguments than the type") }
            try bind(a, all[k])
        }
        try typeParameters(entry, next)
    }
    private func receive(_ a: SlwArgument, _ next: () -> Int32) throws(SlwError) -> SlwValue {
        guard let l = a.layout else { return value([next()]) }
        switch a.pass {
        case .address: return .memory(next())
        case .leaves: return value(try leaves(l).map { _ in next() })
        case .pieces(let p):
            return try repack(SlwBitSource(leaves: p.map { $0.leaf }, values: p.map { _ in next() }), to: try leaves(l))
        case .byval:
            let p = next()
            return l.leaves == nil ? .memory(p) : try load(l, p)
        }
    }

    // MARK: Calls

    /// Appends what the callee gets for an argument.
    func pass(_ v: SlwValue, _ a: SlwArgument, _ out: inout [Int32]) throws(SlwError) {
        guard let l = a.layout else { out.append(try scalar(v)); return }
        switch a.pass {
        case .address, .byval: out.append(try inMemory(v, l))
        case .leaves:
            guard Int(v.count) == (try leaves(l)).count else { throw SlwError("an argument of another type") }
            out += scalars(v)
        case .pieces(let p): out += scalars(try repack(try source(v, l), to: p.map { $0.leaf }))
        }
    }

    struct Call {
        var signature: SlwSignature
        /// The first of the values it returns, and where the result is if not among them.
        var first: Int32, memory: Int32
        /// Of a throwing function: whether it threw.
        var threw: Int32 { signature.canThrow ? first + Int32(signature.returned.count) : -1 }
    }

    /// The call itself: the first of the values it returns, and where the result is if not
    /// among them.
    func callCode<A: ApplySite>(_ i: A, _ s: SlwSignature) throws(SlwError) -> (first: Int32, result: Int32) {
        let callee = i.callee, n = i.numArguments
        guard n == s.arguments.count, i.operands.count > n else { throw SlwError("another number of arguments than the callee has") }
        var args: [Int32] = [], result: Int32 = -1
        if s.resultInMemory { result = try storage(s.result); args.append(result) }
        for k in 0 ..< n {
            let v = i.operands[k + 1].value
            guard v.type.isAddress == (s.arguments[k].layout == nil) else { throw SlwError("an argument of another type") }
            try pass(try value(of: v), s.arguments[k], &args)
        }
        if !s.hidden.isEmpty { let map = i.substitutionMap.bridged; for h in s.hidden { args.append(try hiddenArgument(h, map)) } }
        for _ in 0 ..< s.extraWords { args.append(f.iconst(.i64, 0)) }
        let first: Int32
        if let r = callee as? FunctionRefInst {
            // Of bridge.h: no call, but the instruction.
            if !slwHasBody(r.referencedFunction), !s.canThrow, !s.resultInMemory,
               let v = try m.machineOperation(SlwModule.symbolName(r.referencedFunction), m.module.signatures[Int(s.sig)], args) {
                return (v.first ?? -1, -1)
            }
            let target = try m.symbol(r.referencedFunction)
            first = s.isCoroutine ? f.beginCoroutine(target, s.sig, args) : f.call(target, s.sig, args)
        } else {
            let c = try value(of: callee)
            if s.hasContext {
                guard c.count == 2 else { throw SlwError("the callee is not a closure") }
                args.append(pool[Int(c.at) + 1])
                first = f.call(indirect: pool[Int(c.at)], s.sig, args)
            } else {
                let target = try scalar(c)
                first = s.isCoroutine ? f.beginCoroutine(indirect: target, s.sig, args) : f.call(indirect: target, s.sig, args)
            }
        }
        return (first, result)
    }

    /// The callee's type: the one it was declared with, if it wants to know its type parameters.
    func calleeType<A: ApplySite>(_ i: A) throws(SlwError) -> BridgedASTType {
        let t = i.callee.type.bridged.ast
        if let h = try m.hiddenArguments(t), !h.isEmpty { return t }
        if let f = t.node.function, let own = m.witnessSelf(f), !f.invocationSignature.requiresClass(own) {
            // The witness may want to know its other parameters, and nothing here says that it does.
            // (swiftc rejects such a protocol's existentials.)
            let g = f.invocationSignature
            for p in g.node.params where p.type != own.type && g.concreteType(of: p) == nil && g.requiresClass(p) { throw SlwError("a requirement that is generic itself, of a protocol that isn't for classes") }
        }
        return i.substitutedCalleeType.rawType.bridged
    }

    func call<A: ApplySite>(_ i: A) throws(SlwError) -> Call {
        let s = try m.signature(try calleeType(i))
        if s.isCoroutine { throw SlwError("a coroutine isn't called like a function") }
        let (first, result) = try callCode(i, s)
        return Call(signature: s, first: first, memory: result)
    }
    /// What a call returned, for the block that we are in.
    func result(_ c: Call) throws(SlwError) -> SlwValue {
        let s = c.signature
        if s.resultInMemory { return s.result.leaves == nil ? .memory(c.memory) : try load(s.result, c.memory) }
        if let p = s.resultPieces {
            return try repack(SlwBitSource(leaves: p.map { $0.leaf }, values: p.indices.map { c.first + Int32($0) }), to: try leaves(s.result))
        }
        return try returned(try leaves(s.result), s, c.first)
    }
    private func error(_ c: Call) throws(SlwError) -> SlwValue {
        guard let e = c.signature.error else { return value([]) }
        return try returned(try leaves(e), c.signature, c.first)
    }
    /// The scalars of a result or an error out of the registers for both.
    private func returned(_ list: [SlwLeaf], _ s: SlwSignature, _ first: Int32) throws(SlwError) -> SlwValue {
        let places = SlwSignature.places(list.map { $0.type }, in: s.returned)
        return value(list.enumerated().map { (k, l) in l.type.isInt ? resize(first + Int32(places[k]), to: l.type) : first + Int32(places[k]) })
    }

    // MARK: Leaving

    private func leave(_ v: SlwValue, _ l: SlwLayout, threw: Bool) throws(SlwError) {
        let flag = signature.canThrow ? f.iconst(.i1, threw ? 1 : 0) : -1
        if !threw && signature.resultInMemory {
            try store(v, l, resultAddress)
            // C wants the address back; in the other convention nobody looks.
            f.ret(signature.isC ? [resultAddress] : signature.returned.map { zero($0) }, threw: flag)
            return
        }
        if let p = signature.resultPieces {
            f.ret(scalars(try repack(try source(v, l), to: p.map { $0.leaf })), threw: flag)
            return
        }
        let list = try leaves(l)
        guard list.count == Int(v.count) else { throw SlwError("a result of another type") }
        var out = [Int32](repeating: -1, count: signature.returned.count)
        for (k, p) in SlwSignature.places(list.map { $0.type }, in: signature.returned).enumerated() {
            let x = pool[Int(v.at) + k]
            out[p] = signature.returned[p].isInt ? resize(x, to: signature.returned[p]) : x
        }
        for k in out.indices where out[k] < 0 { out[k] = zero(signature.returned[k]) }
        f.ret(out, threw: flag)
    }

    // MARK: Terminators

    private func block(_ b: BasicBlock) throws(SlwError) -> Block {
        guard let x = blocks[SwiftObject(b)] else { throw SlwError("a branch to the entry block") }
        return x
    }
    /// The scalars that go along to a block; the arguments that stay in memory are copied.
    /// `sources`: the arguments in SIL, if they are values there.
    private func prepare(_ x: Block, _ args: [SlwValue], _ sources: [Value] = []) throws(SlwError) -> [Int32] {
        guard args.count == x.layouts.count else { throw SlwError("another number of arguments than the block has") }
        var out: [Int32] = [], copies: [(from: Int32, slot: Int32, size: Int)] = [], pieces: [SlwPiece] = []
        // What is written here: nothing is read from it after the first write.
        let written = (x.slots + [x.joinedSlot]).filter { $0 >= 0 }
        func isWritten(_ base: Int32) -> Bool { slotOfAddress[base].map { written.contains($0) } ?? false }
        for (k, v) in args.enumerated() {
            if x.isJoined(k) {
                guard sources.count == args.count else { throw SlwError("a branch that can't fill a struct") }
                try flatten(sources[k], x.layouts[k], Int(x.joined[k]), &pieces)
            } else if x.slots[k] < 0 {
                guard v.count == x.values[k].count else { throw SlwError("a block argument of another type") }
                out += scalars(v)
            } else {
                guard v.isMemory else { throw SlwError("a block argument of another type") }
                copies.append((v.at, x.slots[k], x.layouts[k].size))
            }
        }
        // What is copied can be in a slot that is written here: everything is read first.
        for c in copies.indices {
            let n = copies[c].size, t = f.slotaddr(f.slot(size: n, align: 16, temporary: true)), from = copies[c].from
            try cg { () throws(CgError) in try f.copyMemory(t, from, size: n) }
            copies[c].from = t
        }
        if x.joinedSlot >= 0 {
            var ready: [SlwPiece] = []
            for p in pieces {
                guard case .place(let from) = p.source, isWritten(from.base) else { ready.append(p); continue }
                var q = p
                if slotOfAddress[from.base] == x.joinedSlot && from.offset == p.offset { q.source = .there; ready.append(q); continue }
                q.source = p.value.isMemory ? .value(.memory(try temporary(p.layout, from))) : .value(p.value)
                ready.append(q)
            }
            // The arguments can be in another order than the fields.
            ready.sort { $0.offset < $1.offset }
            try write(ready, to: f.slotaddr(x.joinedSlot))
        }
        for c in copies { try cg { () throws(CgError) in try f.copyMemory(f.slotaddr(c.slot), c.from, size: c.size) } }
        return out
    }

    func terminator(_ i: TermInst) throws(SlwError) {
        switch i.nsilKind {
        case .unreachableInst: f.trap()
        case .returnInst where signature.isCoroutine: f.ret()
        case .returnInst: try leave(try value(i, 0), signature.result, threw: false)
        case .throwInst:
            guard let e = signature.error else { throw SlwError("not in a throwing function") }
            try leave(try value(i, 0), e, threw: true)
        case .throwAddrInst:
            guard signature.canThrow, signature.error == nil else { throw SlwError("not in a throwing function") }
            f.ret(signature.returned.map { zero($0) }, threw: f.iconst(.i1, 1))
        case .branchInst:
            let x = try block(i.successors[0])
            var args: [SlwValue] = []
            for o in i.operands { args.append(try value(of: o.value)) }
            f.jump(x.id, try prepare(x, args, i.operands.map { $0.value }))
        case .condBranchInst: try conditional(i)
        case .switchEnumInst, .switchEnumAddrInst: try switchEnum(i)
        case .switchValueInst: try switchValue(i)
        case .yieldInst:
            guard signature.isCoroutine, i.operands.count == signature.yields.count else { throw SlwError("another number of values than the coroutine yields") }
            var out: [Int32] = []
            for (k, l) in signature.yields.enumerated() {
                let v = try operand(i, k), n = try leaves(l ?? layouts.word).count
                guard v.type.isAddress == (l == nil) else { throw SlwError("a value of another type than the coroutine yields") }
                let x = scalars(try value(of: v))
                guard x.count == n else { throw SlwError("a value of another type than the coroutine yields") }
                out += x
            }
            let resume = try block(i.successors[0]), unwind = try block(i.successors[1])
            guard resume.layouts.isEmpty, unwind.layouts.isEmpty else { throw SlwError("a block with arguments") }
            f.yield(out, resume: resume.id, unwind: unwind.id)
        case .unwindInst:
            guard signature.isCoroutine else { throw SlwError("not in a coroutine") }
            f.ret()
        case .checkedCastBranchInst:
            guard let c = i as? CheckedCastBranchInst else { throw SlwError("no type") }
            let yes = try block(i.successors[0]), no = try block(i.successors[1]), v = try value(i, 0)
            guard yes.layouts.count <= 1, no.layouts.count <= 1 else { throw SlwError("a block with other arguments") }
            // Without the witness tables, if there are any.
            let r = value(Array(scalars(v).prefix(1)))
            f.br(try checkedCast(c), yes.id, try prepare(yes, yes.layouts.isEmpty ? [] : [r]), no.id, try prepare(no, no.layouts.isEmpty ? [] : [v]))
        case .checkedCastAddrBranchInst:
            guard let c = i as? CheckedCastAddrBranchInst else { throw SlwError("no types") }
            let yes = try block(i.successors[0]), no = try block(i.successors[1])
            guard yes.layouts.isEmpty, no.layouts.isEmpty else { throw SlwError("a block with arguments") }
            // Take the source if it succeeds, 2; destroy it if not, 4.
            let flags: Int64
            switch c.consumptionKind {
            case .TakeAlways: flags = 6
            case .TakeOnSuccess: flags = 2
            default: flags = 0
            }
            f.br(try castAddress(i, flags, testOnly: c.consumptionKind == .TestOnly), yes.id, [], no.id, [])
        case .tryApplyInst: try tryApply(i)
        default: throw SlwError("not supported")
        }
    }

    private func conditional(_ i: TermInst) throws(SlwError) {
        let t = try block(i.successors[0]), e = try block(i.successors[1])
        guard i.operands.count == 1 + t.layouts.count + e.layouts.count else { throw SlwError("another number of arguments than the blocks have") }
        var args: [SlwValue] = []
        for o in i.operands.dropFirst() { args.append(try value(of: o.value)) }
        let c = try scalar(i, 0), a = Array(args.prefix(t.layouts.count)), b = Array(args.suffix(e.layouts.count))
        if !t.hasMemory && !e.hasMemory {
            f.br(c, t.id, try prepare(t, a), e.id, try prepare(e, b))
            return
        }
        // Copies belong on the edges.
        let p = f.block(), q = f.block()
        f.br(c, p, [], q)
        let all = i.operands.dropFirst().map { $0.value }
        f.start(p); f.jump(t.id, try prepare(t, a, Array(all.prefix(a.count))))
        f.start(q); f.jump(e.id, try prepare(e, b, Array(all.suffix(b.count))))
    }

    private func switchEnum(_ i: TermInst) throws(SlwError) {
        let v = try operand(i, 0), l = try layout(v.type.objectType), x = try value(of: v)
        var s = v.type.isAddress ? source(at: try scalar(x), l) : try source(x, l)
        let cases = i.detail?.indices ?? [], all = i.successors
        guard all.count == cases.count || all.count == cases.count + 1 else { throw SlwError("as many cases as blocks were expected") }
        var targets: [(Int, CgBlockID)] = [], edges: [(CgBlockID, Int, Block)] = []
        for (k, c) in cases.enumerated() {
            _ = try enumeration(l, c)
            let b = try block(all[k])
            if b.layouts.isEmpty { targets.append((c, b.id)); continue }
            let e = f.block()
            targets.append((c, e)); edges.append((e, c, b))
        }
        var other: CgBlockID? = nil
        if all.count > cases.count {
            let b = try block(all[cases.count])
            guard b.layouts.isEmpty else { throw SlwError("a default block with an argument") }
            other = b.id
        }
        try dispatch(l, &s, targets, other: other)
        for (e, c, b) in edges {
            guard b.layouts.count == 1, !v.type.isAddress else { throw SlwError("a case's block with several arguments") }
            f.start(e)
            f.jump(b.id, try prepare(b, [try payload(x, l, c, b.layouts[0])]))
        }
    }

    /// (value, a literal for each case); the blocks of the cases, and the default's if there is one.
    private func switchValue(_ i: TermInst) throws(SlwError) {
        let all = i.successors, n = i.operands.count - 1
        guard n >= 0, all.count == n || all.count == n + 1, let any = all.last else { throw SlwError("as many cases as blocks were expected") }
        let v = try scalar(i, 0)
        guard f.type(v).isInt else { throw SlwError("not an integer") }
        func target(_ b: BasicBlock) throws(SlwError) -> CgBlockID {
            let b = try block(b)
            guard b.layouts.isEmpty else { throw SlwError("a block with arguments") }
            return b.id
        }
        var cases: [(Int64, CgBlockID)] = [], seen: Set<Int64> = []
        for k in 0 ..< n {
            let o = try operand(i, k + 1)
            guard let l = o as? IntegerLiteralInst, o.type.bridged.ast.node.kind == .builtinInteger, let w = slwLiteralWords(l).first else { throw SlwError("a case that isn't an integer literal") }
            let width = o.type.bridged.ast.node.a
            let x = Int64(bitPattern: width < 64 ? w & (1 << UInt64(width) - 1) : w)
            let to = try target(all[k])
            // The first of two that are equal counts.
            if seen.insert(x).inserted { cases.append((x, to)) }
        }
        // Without a default every value has a case: the last one is what is left.
        let last = try target(any)
        if all.count == n { cases.removeAll { $0.1 == last } }
        if cases.isEmpty { f.jump(last) } else if cases.count == 1 {
            f.br(f.icmp(.eq, v, f.iconst(f.type(v), cases[0].0)), cases[0].1, [], last)
        } else { f.switch_(v, cases, default: last) }
    }

    private func tryApply(_ i: TermInst) throws(SlwError) {
        guard let a = i as? TryApplyInst else { throw SlwError("not a call") }
        let normal = try block(i.successors[0]), failed = try block(i.successors[1])
        let c = try call(a)
        guard c.threw >= 0 else { throw SlwError("the callee doesn't throw") }
        let p = f.block(cold: true), q = f.block()
        f.br(c.threw, p, [], q)
        // Nothing comes between the call and the branch, which reads the flag of the call.
        f.start(q); f.jump(normal.id, try prepare(normal, normal.layouts.isEmpty ? [] : [try result(c)]))
        f.start(p); f.jump(failed.id, try prepare(failed, failed.layouts.isEmpty ? [] : [try error(c)]))
    }
}
