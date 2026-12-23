// Reference counts: copying and destroying values of any type, by the shape of its layout.
//
// An enum whose cases need different things gets a function of its own per layout, so the
// tests are there once. The runtime's functions ignore null, which makes most Optionals
// as simple as what they wrap.

enum SlwCount: UInt8 { case copy, destroy }

/// Code that isn't a SIL function's: made when everything that asks for it is known.
enum SlwHelper {
    /// Copies or destroys a value of an enum, passed as its scalars or by its address.
    case count(SlwCount, SlwLayout, inMemory: Bool)
    /// The destroyer of a box or closure context: these fields, then the memory.
    case destroyer(SlwLayout)
    /// Copies an enum to another address, if that isn't only counting.
    case placeCopier(SlwLayout)
    case valueWitness(SlwValueWitness, SlwLayout)
    case existential(SlwExistentialHelper)
    /// A closure's entry: `SlwForwarder` has the callee and what was captured.
    case forwarder(SlwForwarder)
    /// Copies or destroys what a key path captured.
    case keyPathArguments(SlwCount, SlwLayout)
}

struct SlwCountKey: Hashable {
    var layout: ObjectIdentifier
    var op: SlwCount
    var inMemory: Bool
}

extension SlwModule {
    /// The function that copies or destroys an enum.
    func counter(_ op: SlwCount, _ l: SlwLayout, inMemory: Bool) -> Int32 {
        let key = SlwCountKey(layout: ObjectIdentifier(l), op: op, inMemory: inMemory)
        if let s = counters[key] { return s }
        let s = module.symbol((op == .copy ? ".Lslw.copy." : ".Lslw.destroy.") + "\(counters.count)", .internal)
        counters[key] = s; keyLayouts.append(l)
        helpers.append((s, .count(op, l, inMemory: inMemory)))
        return s
    }
    /// The function that makes a copy of an enum in memory.
    func placeCopier(_ l: SlwLayout) -> Int32 {
        let key = SlwCountKey(layout: ObjectIdentifier(l), op: .copy, inMemory: true)
        if let s = counters[key] { return s }
        let s = module.symbol(".Lslw.copy.\(counters.count)", .internal)
        counters[key] = s; keyLayouts.append(l)
        helpers.append((s, .placeCopier(l)))
        return s
    }
    func counterSignature(_ l: SlwLayout, inMemory: Bool) throws(SlwError) -> Int32 {
        let list: [CgParam]
        if inMemory { list = [CgParam(.i64)] } else {
            guard let x = l.leaves else { throw SlwError("too many scalars") }
            list = x.map { CgParam($0.type) }
        }
        return try cg { () throws(CgError) in try self.module.signature(CgSignature(.swallow, list, [])) }
    }
    /// The runtime's function for one reference.
    func counting(_ op: SlwCount, _ r: SlwRef) -> String {
        switch r {
        case .bridge: return op == .copy ? "swift_bridgeObjectRetain" : "swift_bridgeObjectRelease"
        case .unowned: return op == .copy ? "swift_unownedRetain" : "swift_unownedRelease"
        default: return op == .copy ? "swift_retain" : "swift_release"
        }
    }
}

extension SlwModule {
    /// The `deinit` of a noncopyable type.
    func deinitializer(_ t: BridgedASTType) -> Function? {
        for d in sil.specializedDeinits where d.type.ast.type == t.type { return d.function.getAs(Function.self) }
        guard t.node.children.isEmpty, let own = t.node.decl.decl else { return nil }
        for d in sil.deinits where d.decl === own { return d.function.getAs(Function.self) }
        return nil
    }
}

extension SlwLayout {
    /// How many calls a copy takes: one per reference and per enum.
    func countingCalls() -> Int {
        if isTrivial { return 0 }
        if deinitOf != nil { return 1 }
        switch shape {
        case .record(let fields): return fields.reduce(0) { min(1000, $0 + $1.layout.countingCalls()) }
        case .array(let e, let n): return min(1000, min(n, 4) * e.countingCalls())
        default: return plainReferences()?.count ?? 1
        }
    }
    /// The references that a copy counts whatever the value is, if that is all there is to
    /// it: an enum is among them if all its other cases are null.
    func plainReferences(_ at: Int = 0) -> [SlwLeaf]? {
        if isTrivial { return [] }
        if deinitOf != nil { return nil }
        switch shape {
        case .scalars(let s): return s.compactMap { $0.ref == .none ? nil : SlwLeaf(offset: at + $0.offset, type: $0.type, ref: $0.ref) }
        case .record(let fields):
            var out: [SlwLeaf] = []
            for f in fields {
                guard let r = f.layout.plainReferences(at + f.offset) else { return nil }
                out += r
            }
            return out
        case .array: return nil
        case .enumeration(let e):
            if e.strategy == .singleton { return e.payloads.first.flatMap { $0 }?.plainReferences(at) }
            guard e.strategy == .single, e.emptyCount == 1, e.inhabitantTags == 1 else { return nil }
            for case let p? in e.payloads {
                // The one reference has to be the word that tells the cases apart.
                guard let r = p.plainReferences(), r.count == 1, p.inhabitant(0).isZero,
                      p.inhabitantMask.extract(r[0].offset * 8, 64) == ~0 else { return nil }
                return [SlwLeaf(offset: at + r[0].offset, type: r[0].type, ref: r[0].ref)]
            }
            return nil
        case .opaque, .dynamic: return nil
        }
    }
}

extension SlwFunctionLowering {
    func runtimeCall(_ name: String, _ args: [Int32], returns: [CgType] = []) throws(SlwError) -> Int32 {
        let types = args.map { f.type($0) }
        return f.call(try m.runtime(name), try cg { () throws(CgError) in try m.module.libcallSignature(types, returns) }, args)
    }
    func count(_ op: SlwCount, _ r: SlwRef, _ v: Int32) throws(SlwError) {
        if r == .none || f.constant(v) == 0 { return }
        _ = try runtimeCall(m.counting(op, r), [v])
    }

    /// Copies (that is, counts) or destroys a value.
    func count(_ op: SlwCount, _ l: SlwLayout, _ v: SlwValue, onlyFields: Bool = false) throws(SlwError) {
        if l.isTrivial { return }
        if v.isMemory { try count(op, l, at: v.at, onlyFields: onlyFields); return }
        guard let list = l.leaves, list.count == Int(v.count) else { throw SlwError("a value of another type") }
        if let r = l.plainReferences() {
            for x in r {
                guard let k = list.firstIndex(where: { $0.offset == x.offset && $0.type == .i64 }) else { throw SlwError("a reference that isn't a scalar") }
                try count(op, x.ref, pool[Int(v.at) + k])
            }
            return
        }
        if let t = l.deinitOf, !onlyFields { try destroyWithDeinit(op, t, l, v); return }
        switch l.shape {
        case .record(let fields):
            var at = v.at
            for x in fields where x.layout.size > 0 {
                let n = Int32(try leaves(x.layout).count)
                try count(op, x.layout, SlwValue(at: at, count: n))
                at += n
            }
        case .array(let e, let n):
            let k = Int32(try leaves(e).count)
            for i in 0 ..< Int32(n) { try count(op, e, SlwValue(at: v.at + i * k, count: k)) }
        case .enumeration: f.call(m.counter(op, l, inMemory: false), try m.counterSignature(l, inMemory: false), scalars(v))
        default: throw SlwError("copying or destroying this type")
        }
    }

    /// The same in memory; a copy leaves the bytes alone.
    func count(_ op: SlwCount, _ l: SlwLayout, at address: Int32, _ offset: Int = 0, onlyFields: Bool = false) throws(SlwError) {
        if l.isTrivial { return }
        if !inHelper, l.deinitOf == nil, case .record = l.shape, l.countingCalls() >= SlwFunctionLowering.countedByHelper {
            // Many references: a function of their own reads them where they are.
            f.call(m.counter(op, l, inMemory: true), try m.counterSignature(l, inMemory: true), [f.ptradd(address, Int64(offset))])
            return
        }
        if let r = l.plainReferences() {
            for x in r { try count(op, x.ref, f.load(.i64, address, Int64(offset + x.offset))) }
            return
        }
        if let t = l.deinitOf, !onlyFields { try destroyWithDeinit(op, t, l, .memory(f.ptradd(address, Int64(offset)))); return }
        switch l.shape {
        case .record(let fields): for x in fields { try count(op, x.layout, at: address, offset + x.offset) }
        case .array(let e, let n):
            if n <= 4 { for i in 0 ..< n { try count(op, e, at: address, offset + i * e.stride) } } else {
                try loop(f.iconst(.i64, Int64(n))) { (i) throws(SlwError) in try count(op, e, at: f.ptradd(address, i, scale: Int64(e.stride), Int64(offset))) }
            }
        case .enumeration: f.call(m.counter(op, l, inMemory: true), try m.counterSignature(l, inMemory: true), [f.ptradd(address, Int64(offset))])
        case .opaque where op == .destroy: try destroySpecial(l, at: f.ptradd(address, Int64(offset)))
        default: throw SlwError("copying or destroying this type")
        }
    }

    /// Calls the type's `deinit`, which also destroys the fields.
    private func destroyWithDeinit(_ op: SlwCount, _ t: BridgedASTType, _ l: SlwLayout, _ v: SlwValue) throws(SlwError) {
        guard op == .destroy else { throw SlwError("a copy of a value that has a deinit") }
        guard let function = m.deinitializer(t) else { throw SlwError("no sil_moveonlydeinit for " + slwName(t)) }
        let s = try m.signature(function.loweredFunctionType.rawType.bridged)
        guard s.arguments.count == 1, !s.resultInMemory, !s.canThrow, !s.isC else { throw SlwError("a deinit of another type") }
        var args: [Int32] = []
        if s.arguments[0].layout == nil { args.append(try inMemory(v, l)) } else { try pass(v.isMemory && l.leaves != nil ? try load(l, v.at) : v, s.arguments[0], &args) }
        f.call(try m.symbol(function), s.sig, args)
    }

    /// `body` for 0 ..< n, or from the last to the first.
    func loop(_ n: Int32, backwards: Bool = false, _ body: (Int32) throws(SlwError) -> Void) throws(SlwError) {
        let head = f.block(), end = f.block(), i = f.param(head, .i64), zero = f.iconst(.i64, 0), one = f.iconst(.i64, 1)
        f.br(f.icmp(.sgt, n, zero), head, [backwards ? n : zero], end)
        f.start(head)
        if backwards {
            let k = f.bin(.sub, i, one)
            try body(k)
            f.br(f.icmp(.sgt, k, zero), head, [k], end)
        } else {
            try body(i)
            let k = f.bin(.add, i, one)
            f.br(f.icmp(.slt, k, n), head, [k], end)
        }
        f.start(end)
    }

    /// copy_addr in all four forms.
    func copyAddress(_ l: SlwLayout, from: Int32, to: Int32, take: Bool, initialize: Bool) throws(SlwError) {
        if l.isTrivial || (take && initialize) { try copy(l, from: from, to: to); return }
        if l.isCopiedInPlace && !take {
            let old: SlwValue? = initialize ? nil : try load(l, to)
            try copyInPlace(l, from: from, to: to)
            if let old { try count(.destroy, l, old) }
            return
        }
        if !take { try count(.copy, l, at: from) }
        if initialize { try copy(l, from: from, to: to); return }
        // The old value goes last: its deinit may look at the new one.
        let old = try load(l, to)
        try copy(l, from: from, to: to)
        try count(.destroy, l, old)
    }

    // MARK: Helpers

    func run(_ h: SlwHelper, _ symbol: Int32) throws(SlwError) {
        switch h {
        case .count(let op, let l, let inMemory):
            f.begin(symbol: symbol, sig: try m.counterSignature(l, inMemory: inMemory))
            f.clearsCarry = true
            inHelper = true
            if case .record = l.shape, inMemory { try count(op, l, at: f.arg(0)); f.ret(); return }
            guard case .enumeration(let e) = l.shape else { throw SlwError("not an enum") }
            let v: SlwValue = inMemory ? .memory(f.arg(0)) : value(try leaves(l).indices.map { f.arg($0) })
            var s = try source(v, l), targets: [(Int, CgBlockID)] = []
            let end = f.block()
            for (k, p) in e.payloads.enumerated() { if let p, !p.isTrivial { targets.append((k, f.block())) } }
            if targets.isEmpty { f.jump(end) } else { try dispatch(l, &s, targets, other: end) }
            for (k, b) in targets {
                guard let p = e.payloads[k] else { continue }
                f.start(b)
                try count(op, p, try payload(v, l, k, p))
                f.jump(end)
            }
            f.start(end)
            f.ret()
        case .destroyer(let l):
            inHelper = true
            f.begin(symbol: symbol, sig: try cg { () throws(CgError) in try m.module.signature(CgSignature(.swallow, [CgParam(.i64, .selfContext)], [])) })
            f.clearsCarry = true
            try count(.destroy, l, at: f.arg(0))
            _ = try runtimeCall("swift_deallocObject", [f.arg(0), f.iconst(.i64, Int64(l.size)), f.iconst(.i64, Int64(l.align - 1))])
            f.ret()
        case .forwarder(let x): try forward(x, symbol)
        case .placeCopier(let l): try runPlaceCopier(l, symbol)
        case .valueWitness(let w, let l): try run(w, l, symbol)
        case .existential(let h): try run(h, symbol)
        case .keyPathArguments(let op, let l): try runKeyPathArguments(op, l, symbol)
        }
    }
}
