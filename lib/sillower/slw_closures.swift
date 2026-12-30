// Boxes, closures with contexts, and coroutines.
//
// A closure is the address of code and a context, a heap object (or a stack slot) with
// what was captured. `partial_apply` makes a forwarder: called with the closure's own
// arguments and the context as `self`, it adds the captured ones and calls the function.

final class SlwForwarder {
    struct Capture {
        /// The argument of the callee it is for.
        var index: Int
        var offset: Int
        /// The context has the value of an argument that SIL passes by address.
        var isIndirectValue = false
        /// The callee consumes it: every call passes a copy.
        var isOwned = false
        var layout: SlwLayout
    }
    let callee: Int32               // a symbol, or -1: the context has the closure at `calleeAt`
    let calleeAt: Int
    let calleeSignature: SlwSignature, signature: SlwSignature
    let captures: [Capture]
    /// Where the context has what a generic callee is told.
    let hidden: [Int]
    /// A call uses the context up.
    let consumesContext: Bool

    init(callee: Int32, calleeAt: Int, calleeSignature: SlwSignature, signature: SlwSignature, captures: [Capture], hidden: [Int], consumesContext: Bool) {
        self.callee = callee; self.calleeAt = calleeAt
        self.calleeSignature = calleeSignature; self.signature = signature
        self.captures = captures; self.hidden = hidden; self.consumesContext = consumesContext
    }
}

struct SlwForwarderKey: Hashable {
    var callee: Int32
    var calleeType: UInt, type: UInt
    var onStack: Bool
}

extension SlwModule {
    func forwarder(_ x: SlwForwarder, _ key: SlwForwarderKey) -> Int32 {
        if let s = forwarders[key] { return s }
        let s = module.symbol(".Lslw.closure.\(forwarders.count)", .internal)
        forwarders[key] = s
        helpers.append((s, .forwarder(x)))
        return s
    }
}

extension SlwLayout {
    /// What destroying the value releases, for a list to read: offsets, and by what.
    func releases(_ at: Int, _ add: (Int, String) -> Void) {
        if isTrivial { return }
        if deinitOf != nil { add(at, "deinit"); return }
        if let r = plainReferences(at) {
            for x in r { add(x.offset, x.ref == .bridge ? "swift_bridgeObjectRelease" : x.ref == .unowned ? "swift_unownedRelease" : "swift_release") }
            return
        }
        switch shape {
        case .record(let fields): for x in fields { x.layout.releases(at + x.offset, add) }
        case .enumeration: add(at, "enum")
        case .array(_, let n): add(at, "array\(n)")
        default: add(at, "special")
        }
    }
}

extension SlwLayouts {
    /// A heap object with these fields behind its header: one layout for equal lists, which
    /// lives as long as this, and its fields with it. Tables have layouts' identities as keys.
    func context(_ list: [SlwLayout]) throws(SlwError) -> SlwLayout {
        let key = list.map { ObjectIdentifier($0) }
        if let l = contexts[key] { return l }
        var b = SlwRecordBuilder(heapObject: ())
        for l in list { try b.add(l) }
        let l = b.finish()
        l.isTrivial = !list.contains { !$0.isTrivial }
        if !l.isDynamic { contexts[key] = l }
        return l
    }
}

extension SlwFunctionLowering {
    // MARK: Boxes

    /// The layout of a box with its header; it has one field.
    private func box(_ t: Type) throws(SlwError) -> SlwLayout {
        let u = t.bridged.getCanType()
        guard t.bridged.ast.isBox(), BridgedType.getNumBoxFields(u) == 1, let function else { throw SlwError("not a box with one field") }
        let l = try layouts.layout(BridgedType.getBoxFieldType(u, 0, function.bridged))
        if l.isDynamic { throw SlwError("a box of a generic type") }
        return try layouts.context([l])
    }
    private func fieldOffset(_ l: SlwLayout, _ k: Int) -> Int {
        if case .record(let f) = l.shape, k < f.count { return f[k].offset }
        return 0
    }
    private func allocate(_ l: SlwLayout) throws(SlwError) -> Int32 {
        let metadata = try m.boxMetadata(l)
        if m.listsBoxes {
            var line = m.module.symbols[Int(f.symbol)].name + "\t" + m.module.symbols[Int(metadata)].name + "\t\(l.size)\t"
            l.releases(0) { line += "\($0):" + $1 + " " }
            m.boxes.append(line)
        }
        return try runtimeCall("swift_allocObject", [f.symaddr(metadata, 8), f.iconst(.i64, Int64(l.size)), f.iconst(.i64, Int64(l.align - 1))], returns: [.i64])
    }
    func allocBox(_ i: AllocBoxInst) throws(SlwError) { try define(i, try allocate(try box(i.type))) }
    func projectBox(_ i: ProjectBoxInst) throws(SlwError) {
        try define(i, f.ptradd(try scalar(i, 0), Int64(fieldOffset(try box(i.box.type), 0))))
    }
    func deallocBox(_ i: Instruction) throws(SlwError) {
        let l = try box(try operand(i, 0).type)
        _ = try runtimeCall("swift_deallocUninitializedObject", [try scalar(i, 0), f.iconst(.i64, Int64(l.size)), f.iconst(.i64, Int64(l.align - 1))])
    }

    // MARK: Closures

    func partialApply(_ i: PartialApplyInst) throws(SlwError) {
        let type = try calleeType(i), s = try m.signature(type)
        let result = i.type.bridged.ast, own = try m.signature(result), n = i.numArguments
        guard let info = type.node.function, let resultInfo = result.node.function else { throw SlwError("not a function") }
        guard own.hasContext, own.arguments.count + n == s.arguments.count, i.operands.count > n else { throw SlwError("another number of arguments than the callee has") }
        if s.isC { throw SlwError("a closure of a C function") }
        guard own.canThrow == s.canThrow, own.returned == s.returned, own.resultInMemory == s.resultInMemory else { throw SlwError("the closure returns something else than its callee") }
        let onStack = i.bridged.PartialApplyInst_isOnStack(), first = own.arguments.count, before = s.arguments.count - info.parameters.count

        var fields: [SlwLayout] = [], values: [SlwValue] = [], captures: [SlwForwarder.Capture] = []
        for k in 0 ..< n {
            let v = i.operands[k + 1].value, a = s.arguments[first + k]
            guard first + k >= before, v.type.isAddress == (a.layout == nil) else { throw SlwError("an argument of another type") }
            let c = info.parameters[first + k - before].convention
            var x = SlwForwarder.Capture(index: first + k, offset: 0, layout: a.layout ?? layouts.word)
            x.isOwned = c == .Direct_Owned || c == .Indirect_In
            if a.layout != nil { values.append(try value(of: v)) } else if !onStack && (c == .Indirect_In || c == .Indirect_In_Guaranteed) {
                // The closure lives longer than the storage.
                x.isIndirectValue = true
                x.layout = try layout(v.type.objectType)
                values.append(.memory(try scalar(try value(of: v))))
            } else {
                if x.isOwned { throw SlwError("an argument that the first call would use up") }
                values.append(try value(of: v))
            }
            fields.append(x.layout)
            captures.append(x)
        }
        let hidden = fields.count
        if !s.hidden.isEmpty {
            let map = i.substitutionMap.bridged
            for h in s.hidden { fields.append(layouts.word); values.append(value([try hiddenArgument(h, map)])) }
        }
        var callee: Int32 = -1
        if let r = i.callee as? FunctionRefInst { callee = try m.symbol(r.referencedFunction) } else {
            let v = i.callee
            fields.append(try layout(v.type)); values.append(try value(of: v))
        }
        let l = try layouts.context(fields)
        for k in captures.indices { captures[k].offset = fieldOffset(l, k) }

        let context: Int32
        if onStack { context = f.slotaddr(f.slot(size: l.size, align: max(l.align, 16))) } else if fields.isEmpty { context = f.iconst(.i64, 0) } else { context = try allocate(l) }
        for (k, v) in values.enumerated() { try store(v, fields[k], context, fieldOffset(l, k)) }

        let consumes = resultInfo.calleeConvention == .Direct_Owned
        let x = SlwForwarder(callee: callee, calleeAt: fieldOffset(l, hidden + s.hidden.count), calleeSignature: s, signature: own, captures: captures, hidden: s.hidden.indices.map { fieldOffset(l, hidden + $0) }, consumesContext: consumes)
        let key = SlwForwarderKey(callee: callee, calleeType: UInt(bitPattern: type.type), type: UInt(bitPattern: result.type), onStack: onStack)
        try define(i, value([f.symaddr(m.forwarder(x, key)), context]))
    }

    func forward(_ x: SlwForwarder, _ symbol: Int32) throws(SlwError) {
        let s = x.calleeSignature
        f.begin(symbol: symbol, sig: x.signature.sig)
        f.clearsCarry = true
        let own = m.module.signatures[Int(x.signature.sig)].params.count - 1, context = f.arg(own)
        var args = (0 ..< own).map { f.arg($0) }
        for c in x.captures {
            if c.isOwned { try count(.copy, c.layout, at: context, c.offset) }
            let a = s.arguments[c.index]
            if c.isIndirectValue {
                if !c.isOwned { args.append(f.ptradd(context, Int64(c.offset))); continue }
                let t = try storage(c.layout)
                try copy(c.layout, from: f.ptradd(context, Int64(c.offset)), to: t)
                args.append(t)
            } else if a.layout != nil, case .address = a.pass { args.append(f.ptradd(context, Int64(c.offset))) } else {
                args += scalars(try load(c.layout, context, c.offset))
            }
        }
        for at in x.hidden { args.append(f.load(.i64, context, Int64(at))) }
        var target: Int32 = -1
        if x.callee < 0 {
            target = f.load(.i64, context, Int64(x.calleeAt))
            if s.hasContext { args.append(f.load(.i64, context, Int64(x.calleeAt + 8))) }
        } else if s.hasContext { throw SlwError("a function that needs a context") }
        let usesStack = x.captures.contains { $0.isIndirectValue && $0.isOwned }
        if !x.consumesContext && !usesStack {
            if x.callee >= 0 { f.tailcall(x.callee, s.sig, args) } else { f.tailcall(indirect: target, s.sig, args) }
            return
        }
        let first = x.callee >= 0 ? f.call(x.callee, s.sig, args) : f.call(indirect: target, s.sig, args)
        if x.consumesContext { try count(.destroy, .strong, context) }
        let n = Int32(s.returned.count)
        f.ret((0 ..< n).map { first + $0 }, threw: s.canThrow ? first + n : -1)
    }

    // MARK: Coroutines

    func beginApply(_ i: BeginApplyInst) throws(SlwError) {
        if i.isCalleeAllocated { throw SlwError("a coroutine with a frame of its own") }
        let s = try m.signature(try calleeType(i))
        guard s.isCoroutine else { throw SlwError("not a coroutine") }
        let first = try callCode(i, s).first
        var at = 0
        let results = Array(i.yieldedValues)
        guard results.count == s.yields.count else { throw SlwError("another number of results than the coroutine yields") }
        for (k, l) in s.yields.enumerated() {
            let n = try leaves(l ?? layouts.word).count
            try bind(results[k], value((0 ..< n).map { first + Int32(at + $0) }))
            at += n
        }
        try bind(i.token, value([]))
        let object = SwiftObject(i)
        coroutines[object] = (first + Int32(at), first + Int32(at + 1), s.sig)
        open.append(object)
    }
    func endApply(_ token: Value, unwind: Bool) throws(SlwError) {
        guard let b = token.definingInstruction as? BeginApplyInst, let c = coroutines[SwiftObject(b)] else { throw SlwError("not a coroutine's token") }
        // The frames are on this function's stack.
        guard open.last == SwiftObject(b) else { throw SlwError("coroutines end in another order than they began") }
        open.removeLast()
        f.endCoroutine(c.0, c.1, c.2, unwind: unwind)
    }
}
