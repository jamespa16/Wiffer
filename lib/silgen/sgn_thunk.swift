// Functions that call another one whose arguments and results have another form: witnesses
// of protocols, and functions as values of a more or less abstract type.
//
// After Swift's lib/SILGen/SILGenPoly.cpp (Apache License 2.0 with Runtime Library
// Exception; swift.org). There, the formal types say how tuples are taken apart; here, the
// lowered ones do.

extension NsilFunctionInfo {
    /// Without `@substituted` (getUnsubstitutedType).
    func sgnUnsubstituted() -> NsilFunctionInfo {
        let f = copy(), map = patternSubstitutions
        if map.isEmpty() { return f }
        f.parameters = parameters.map { BridgedParameterInfo($0.type.getRawType().substLowered(map).canonical, $0.convention, $0.options) }
        f.results = results.map { BridgedResultInfo($0.type.getRawType().substLowered(map).canonical, $0.convention, $0.options) }
        f.yields = yields.map { BridgedParameterInfo($0.type.getRawType().substLowered(map).canonical, $0.convention, $0.options) }
        f.errorResult = errorResult.map { BridgedResultInfo($0.type.getRawType().substLowered(map).canonical, $0.convention, $0.options) }
        f.patternSignature = BridgedGenericSignature()
        f.patternSubstitutions = BridgedSubstitutionMap()
        return f
    }
    func sgnMapped(_ map: (BridgedASTType) -> BridgedASTType) -> NsilFunctionInfo {
        let f = copy()
        f.parameters = parameters.map { BridgedParameterInfo(map($0.type.getRawType()).canonical, $0.convention, $0.options) }
        f.results = results.map { BridgedResultInfo(map($0.type.getRawType()).canonical, $0.convention, $0.options) }
        f.yields = yields.map { BridgedParameterInfo(map($0.type.getRawType()).canonical, $0.convention, $0.options) }
        f.errorResult = errorResult.map { BridgedResultInfo(map($0.type.getRawType()).canonical, $0.convention, $0.options) }
        return f
    }
}

extension BridgedType { var sgnIsTuple: Bool { ast.node.kind == .tuple } }

extension SgnEmitter {
    /// `from` and `to` without patterns; `to` escapes.
    /// `names`: of the parameters, those of the function that needs it.
    func reabstractionThunk(_ from: BridgedASTType, _ to: BridgedASTType, _ sig: SwlSignature?, names given: [swift.Identifier]) throws(SgnError) -> Function {
        let isGeneric = from.contains(.archetype) || to.contains(.archetype), own = isGeneric ? sig : nil
        guard let name = mangled(thunk: from, to, own) else { throw SgnError("not supported yet: \(nsilDescribe(from)) as \(nsilDescribe(to))") }
        if let f = module.function(named: name) { return f }
        let t = to.node.function!.sgnMapped { $0.mapOutOfEnvironment() }
        t.representation = .Thin
        t.calleeConvention = .Direct_Unowned
        t.isNoEscape = false
        let source = from.mapOutOfEnvironment()
        t.parameters.append(BridgedParameterInfo(source.canonical, from.node.function!.representation == .Thick ? .Direct_Guaranteed : .Direct_Unowned))
        let g = signature(own)
        t.invocationSignature = g
        let lowered = ast.silFunctionType(t)
        guard let f = module.makeFunction(name, lowered, linkage: .Shared) else { throw SgnError("internal error: not a function type: \(name)") }
        f.nsilFlags.insert(.isTransparent)
        f.nsilThunkKind = .IsReabstractionThunk
        if own != nil { f.nsilParameterNames = given }
        f.nsilSerialized = .IsSerialized
        var shape = SgnShape()
        shape.signature = own
        let none = SgnConstant(kind: .function, decl: -1)
        try fill(f) { () throws(SgnError) in try SgnFunction(self, f, SgnConstantInfo(none, name, shape, lowered, g), SwlBody(owner: mainModule, file: -1), owner: mainModule).emitReabstraction() }
        return f
    }
}

/// A result, or a part of one, that the caller wants.
private struct SgnResultLeaf {
    var type: BridgedType
    /// In memory.
    var address: Value?
    /// Which of the values returned directly.
    var index = 0
    /// Whose element it is, until its own address is needed.
    var tuple: Value?
    var element = 0
}
/// An argument of a thunk, or what is left of a tuple in memory from its element `next` on.
private struct SgnGiven {
    var value: SgnValue
    var next = -1
    /// Of what comes next, as a value.
    var type: BridgedType { next < 0 ? value.type.getObjectType() : value.type.getTupleElementType(next).getObjectType() }
}
/// What becomes of a result of the function called.
private struct SgnResultStep {
    /// Memory for it alone, or nil: it is returned directly, or already in its place.
    var room: Value?
    /// Its elements, if they go to different places.
    var parts: [Value] = []
    var isDirect = false
    var leaves: [SgnResultLeaf] = []
}

extension SgnFunction {
    /// The function that is called is the last argument.
    func emitReabstraction() throws(SgnError) {
        try makeEntry()
        try emitResultParameters()
        var given = try givenArguments()
        try prepareEpilog(hasResult: false)
        let fn = given.removeLast()
        let c = SgnCallee(target: .value(SgnValue(fn.value!)), shape: SgnShape(), type: fn.type.ast, substitutions: BridgedSubstitutionMap())
        try emitThrough(c, given)
    }

    /// Calls the override with what the overridden method's callers give.
    func emitOverride(_ k: SgnConstant) throws(SgnError) {
        try makeEntry()
        try emitResultParameters()
        let given = try givenArguments()
        try prepareEpilog(hasResult: false)
        try emitThrough(callee(.constant(k), k, e.identity(owner)), given, isWitness: false)
    }

    /// The parameters as they come.
    func givenArguments() throws(SgnError) -> [SgnValue] {
        var given: [SgnValue] = []
        for p in info.type.node.function!.parameters {
            let a = try nextParameter(), isOwned = p.convention == .Direct_Owned || p.convention == .Indirect_In
            given.append(SgnValue(a, isOwned && !isTrivial(a) ? push(.destroy(a)) : .none, isLValue: p.convention == .Indirect_Inout))
        }
        return given
    }

    /// Calls the function with the arguments, returns its results, and ends this one.
    func emitThrough(_ c: SgnCallee, _ given: [SgnValue], isWitness: Bool = true) throws(SgnError) {
        isTranslating = true
        let target = c.type.nsilSubstGenericArgs(c.substitutions), theirs = target.node.function!
        let wanted = nsilArgumentTypes(target, module.hasLoweredAddresses).suffix(theirs.parameters.count)
        var queue = given.map { SgnGiven(value: $0) }, args: [SgnValue] = []
        for (t, p) in zip(wanted, theirs.parameters) {
            let v = try translated(&queue, t, p.convention, 0)
            args.append(p.convention == .Direct_Guaranteed ? try scopeBorrowed(v) : v)
        }
        // A closure without parameters for one `Void`: nothing is passed on.
        while let g = queue.first, g.next < 0, isEmpty(g.type) { queue.removeFirst() }
        guard queue.isEmpty else { throw unsupported("a function whose arguments come in another number") }
        if theirs.coroutineKind != 0 { return try yielding(c, args) }

        // A witness comes before the places for its results.
        var known: Value?
        if isWitness, case .constant = c.target { known = try function(c, nil) }
        // The results: what is in memory there goes where it is wanted, if it can.
        var leaves: [SgnResultLeaf] = [], direct = 0, steps: [SgnResultStep] = [], rooms: [Value] = [], own = returnAddresses.makeIterator()
        for (r, t) in zip(info.type.node.function!.results, nsilResultTypes(info.type)) {
            if r.convention == .Indirect, let a = own.next() { leaves.append(SgnResultLeaf(type: a.bridged.getType().getObjectType(), address: a)) } else {
                leaves.append(SgnResultLeaf(type: t, index: direct))
                direct += 1
            }
        }
        leaves.reverse()
        for (r, t) in zip(theirs.results, nsilResultTypes(target)) {
            var s = SgnResultStep(isDirect: r.convention != .Indirect)
            try take(&leaves, t, &s.leaves, 0)
            if !s.isDirect {
                if s.leaves.count == 1, s.leaves[0].type == t, let a = s.leaves[0].address { rooms.append(a); continue }
                let room = try temporary(t)
                rooms.append(room)
                s.room = room
                if s.leaves.count != 1 || t.sgnIsTuple && !s.leaves[0].type.sgnIsTuple {
                    try explode(room, &s.parts, 0)
                    if s.parts.count != s.leaves.count { s.parts.removeAll { isEmpty($0.bridged.getType().getObjectType()) } }
                }
            }
            steps.append(s)
        }
        try skipEmpty(&leaves)
        guard leaves.isEmpty else { throw unsupported("a function whose results come in another number") }

        var made = try apply(c, args, rooms, function: known)
        let count = steps.reduce(0) { $0 + ($1.isDirect ? 1 : 0) }
        if count > 1, made.count == 1 { made = Array(try add(destructuring(made[0])).results) }
        var out = [Value?](repeating: nil, count: direct), next = 0
        for s in steps {
            var parts: [SgnValue] = []
            if !s.parts.isEmpty { for p in s.parts { parts.append(SgnValue(p, isTrivial(p) ? .none : push(.destroy(p)))) } } else {
                let v: SgnValue
                if let room = s.room { v = SgnValue(room, isTrivial(room) ? .none : push(.destroy(room))) } else {
                    guard next < made.count else { throw error("internal error: a result too few") }
                    v = managed(made[next])
                    next += 1
                }
                parts = s.leaves.count != 1 || v.type.getObjectType().sgnIsTuple && !s.leaves[0].type.sgnIsTuple ? try flat(v, 0) : [v]
            }
            guard parts.count == s.leaves.count else { throw unsupported("a function whose results come in other tuples") }
            for (p, l) in zip(parts, s.leaves) {
                let v = try plusOne(try converted(try loaded(p), l.type))
                if let a = l.address { try initialize(a, v, isInit: true) } else { out[l.index] = try forward(v.isAddress ? managed(try load(try forward(v), take: true)) : v) }
            }
        }
        let v = try returnValue(out.compactMap { $0 })
        try emitCleanups(to: 0)
        cleanups = []
        try emitReturn(value: v)
        returnDest.map { erase($0.block) }
        returnDest = nil
        try emitOtherWaysOut()
    }

    func nsilResultTypes(_ t: BridgedASTType) -> [BridgedType] {
        let f = t.node.function!
        return f.results.map { r in
            let u = r.type.getRawType().substLowered(f.patternSubstitutions)
            return BridgedType(sig.isNull ? u : sig.mapTypeIntoEnvironment(u))
        }
    }
    /// What can be a value is one.
    private func loaded(_ v: SgnValue) throws(SgnError) -> SgnValue {
        guard v.isAddress, let a = v.value, isLoadable(a) else { return v }
        return managed(try load(try forward(v), take: true))
    }
    private func explode(_ a: Value, _ out: inout [Value], _ depth: Int) throws(SgnError) {
        let t = a.bridged.getType().getObjectType()
        guard t.sgnIsTuple, depth < 50 else { return out.append(a) }
        for i in 0..<t.getNumTupleElements() { try explode(try tupleElementAddr(a, i), &out, depth + 1) }
    }
    private func flat(_ v: SgnValue, _ depth: Int) throws(SgnError) -> [SgnValue] {
        guard v.type.getObjectType().sgnIsTuple, depth < 50 else { return [v] }
        var out: [SgnValue] = []
        for x in try elements(v) { out += try flat(x, depth + 1) }
        return out
    }

    private func isEmpty(_ t: BridgedType) -> Bool { t.sgnIsTuple && t.getNumTupleElements() == 0 }
    /// Nothing is written to memory for `()`.
    private func skipEmpty(_ leaves: inout [SgnResultLeaf]) throws(SgnError) {
        while let l = leaves.last, isEmpty(l.type) {
            _ = try found(&leaves)
            leaves.removeLast()
        }
    }
    /// The next place. Where an element is comes after the elements of those before it.
    private func found(_ leaves: inout [SgnResultLeaf]) throws(SgnError) -> SgnResultLeaf? {
        guard var l = leaves.last else { return nil }
        if let t = l.tuple {
            l.address = try tupleElementAddr(t, l.element); l.tuple = nil
            leaves[leaves.count - 1] = l
        }
        return l
    }
    /// The places for a result of type `t`.
    private func take(_ leaves: inout [SgnResultLeaf], _ t: BridgedType, _ out: inout [SgnResultLeaf], _ depth: Int) throws(SgnError) {
        guard depth < 50 else { throw unsupported("tuples in tuples") }
        if !isEmpty(t) { try skipEmpty(&leaves) }
        if let l = try found(&leaves), l.type == t || l.type.sgnIsTuple == t.sgnIsTuple && !t.sgnIsTuple { out.append(l); leaves.removeLast(); return }
        if t.sgnIsTuple {
            for i in 0..<t.getNumTupleElements() { try take(&leaves, t.getTupleElementType(i).getObjectType(), &out, depth + 1) }
            return
        }
        guard let l = leaves.last else { throw unsupported("a function whose results come in another number") }
        guard let a = l.address else { throw unsupported("a result that is a tuple") }
        leaves.removeLast()
        var parts: [SgnResultLeaf] = []
        for i in 0..<l.type.getNumTupleElements() { parts.append(SgnResultLeaf(type: l.type.getTupleElementType(i).getObjectType(), tuple: a, element: i)) }
        leaves += parts.reversed()
        try take(&leaves, t, &out, depth + 1)
    }

    /// The next argument, or a tuple of the next ones.
    /// The next argument; the elements of a tuple in memory are only read when they are needed.
    private func pop(_ queue: inout [SgnGiven]) throws(SgnError) -> SgnValue {
        let g = queue[0]
        guard g.next >= 0, let v = g.value.value else {
            queue.removeFirst()
            return g.value
        }
        if g.next + 1 == v.bridged.getType().getNumTupleElements() { queue.removeFirst() } else { queue[0].next += 1 }
        return try element(v, g.next)
    }
    private func split(_ v: SgnValue, _ queue: inout [SgnGiven]) throws(SgnError) {
        if v.isAddress, !v.hasCleanup, v.type.getNumTupleElements() > 0 { queue.insert(SgnGiven(value: v, next: 0), at: 0) } else {
            queue.insert(contentsOf: try elements(v).map { SgnGiven(value: $0) }, at: 0)
        }
    }

    private func translated(_ queue: inout [SgnGiven], _ t: BridgedType, _ c: BridgedArgumentConvention, _ depth: Int) throws(SgnError) -> SgnValue {
        guard depth < 50 else { throw unsupported("tuples in tuples") }
        let want = t.getObjectType()
        if let g = queue.first, g.next < 0, g.value.isLValue, want.sgnIsTuple { return try lent(try pop(&queue), want) }
        if want.sgnIsTuple, queue.first?.type != want {
            if let g = queue.first, g.type.sgnIsTuple { try split(try pop(&queue), &queue) }
            let to = try temporary(want)
            for i in 0..<want.getNumTupleElements() { try translate(&queue, into: try tupleElementAddr(to, i), depth + 1) }
            let whole = SgnValue(to, isTrivial(to) ? .none : push(.destroy(to)))
            return try adjusted(whole, t, c)
        }
        if !want.sgnIsTuple { while let g = queue.first, g.next < 0, isEmpty(g.type) { queue.removeFirst() } }
        guard !queue.isEmpty else { throw unsupported("a function whose arguments come in another number") }
        let v = try pop(&queue)
        // One that isn't `mutating` only reads what it gets for one that is.
        if v.isLValue, !t.isAddress(), c == .Direct_Guaranteed || isTrivial(v.value!) { return try load(v.value!, .guaranteed, isGuaranteed: true) }
        if v.isLValue { return try lent(v, want) }
        if v.type.getObjectType().sgnIsTuple, !want.sgnIsTuple {
            try split(v, &queue)
            return try translated(&queue, t, c, depth + 1)
        }
        if t.isAddress(), isConsumed(c) || c == .Indirect_In_Guaranteed, v.type.getObjectType() != want, isLoadable(v.type), isLoadable(want) {
            // Its memory comes first.
            let to = try temporary(want), x = try converted(try read(v), want)
            if isConsumed(c) || isTrivial(want) {
                try store(try forward(try plusOne(x)), to)
                return isTrivial(to) ? SgnValue(to) : SgnValue(to, push(.destroy(to)))
            }
            // It is only lent what is made (StoreBorrowInitialization).
            let made = x.value!
            let b = try single(builder().createStoreBorrow(made.bridged, to.bridged))
            push(.endBorrow(b))
            return SgnValue(b)
        }
        // Another function has to be a value.
        if v.isAddress, v.type.getObjectType() != want, isLoadable(v.type) {
            return try adjusted(try read(v), t, c)
        }
        if v.isAddress, v.hasCleanup, !t.isAddress(), !isConsumed(c), isLoadable(v.type) {
            // The caller's to give away, and only lent on.
            return try adjusted(try scopeBorrowed(managed(try load(try forward(v), take: true))), t, c)
        }
        let r = try adjusted(v, t, c)
        if c == .Indirect_In, let a = r.value, r.value === v.value, r.isAddress, !r.hasCleanup, isTrivial(a) {
            // The callee may write to it.
            let to = try temporary(r.type.getObjectType())
            try copyAddr(a, to, take: false, initialize: true)
            return SgnValue(to)
        }
        return r
    }

    private func read(_ v: SgnValue) throws(SgnError) -> SgnValue {
        !v.isAddress ? v : v.hasCleanup ? managed(try load(try forward(v), take: true)) : try load(v.value!, .guaranteed, isGuaranteed: true)
    }
    /// The next argument, or as many as its elements need, into memory (processSingleInto).
    private func translate(_ queue: inout [SgnGiven], into at: Value, _ depth: Int) throws(SgnError) {
        guard depth < 50 else { throw unsupported("tuples in tuples") }
        let want = at.bridged.getType().getObjectType()
        if want.sgnIsTuple, queue.first?.type != want {
            if let g = queue.first, g.type.sgnIsTuple { try split(try pop(&queue), &queue) }
            for i in 0..<want.getNumTupleElements() { try translate(&queue, into: try tupleElementAddr(at, i), depth + 1) }
            return
        }
        if !want.sgnIsTuple { while let g = queue.first, g.next < 0, isEmpty(g.type) { queue.removeFirst() } }
        guard !queue.isEmpty else { throw unsupported("a function whose arguments come in another number") }
        let v = try pop(&queue)
        if v.type.getObjectType() == want { return try initialize(at, v, isInit: v.hasCleanup) }
        if v.type.getObjectType().sgnIsTuple, !want.sgnIsTuple {
            try split(v, &queue)
            return try translate(&queue, into: at, depth + 1)
        }
        try initialize(at, try plusOne(try converted(try read(v), want)), isInit: true)
    }

    /// Something that can be changed, for one who sees it in another abstraction: a changed
    /// copy goes back (processInOut).
    private func lent(_ v: SgnValue, _ want: BridgedType) throws(SgnError) -> SgnValue {
        guard let place = v.value, v.type.getObjectType() != want else { return v }
        let own = v.type.getObjectType()
        guard isLoadable(own), isLoadable(want) else { throw unsupported("\(nsilDescribe(own)) that is changed as \(nsilDescribe(want))") }
        let copy = try temporary(want)
        try store(try forward(try plusOne(try converted(managed(try load(place, take: true)), want))), copy)
        push(.custom { (s, _) throws(SgnError) in
            try s.store(try s.forward(try s.plusOne(try s.converted(s.managed(try s.load(copy, take: true)), own))), place)
        })
        return SgnValue(copy, isLValue: true)
    }

    private func destructuring(_ v: Value) -> NsilInstSpec {
        var s = NsilInstSpec(.destructureTupleInst)
        s.operands = [v]
        s.types = (0..<v.bridged.getType().getNumTupleElements()).map { v.bridged.getType().getTupleElementType($0) }
        return s
    }
    /// translateYields
    private func yielded(_ queue: inout [SgnValue], _ type: BridgedType, _ c: BridgedArgumentConvention) throws(SgnError) -> SgnValue {
        let t = sig.isNull ? type : BridgedType(sig.mapTypeIntoEnvironment(type.ast)), isIndirect = nsilIsIndirect(c, true)
        guard let v = queue.first else { throw unsupported("a witness that yields in another number") }
        if t.sgnIsTuple, !v.type.getObjectType().sgnIsTuple, isIndirect {
            let to = try temporary(t.getObjectType())
            try fill(to, &queue, 0)
            return isTrivial(to) ? SgnValue(to) : SgnValue(to, push(.destroy(to)))
        }
        queue.removeFirst()
        if v.isLValue { return try lent(v, t.getObjectType()) }
        if v.isAddress == isIndirect { return v }
        return isIndirect ? try materialize(v, isMarked: true) : try load(v.value!, .guaranteed, isGuaranteed: true)
    }
    private func fill(_ to: Value, _ queue: inout [SgnValue], _ depth: Int) throws(SgnError) {
        guard depth < 50 else { throw unsupported("tuples in tuples") }
        for i in 0..<to.bridged.getType().getNumTupleElements() {
            let a = try tupleElementAddr(to, i), t = a.bridged.getType()
            guard let v = queue.first else { throw unsupported("a witness that yields in another number") }
            if t.sgnIsTuple, !v.type.getObjectType().sgnIsTuple { try fill(a, &queue, depth + 1); continue }
            queue.removeFirst()
            try initialize(a, try plusOne(v), isInit: true)
        }
    }
    private func yielding(_ c: SgnCallee, _ args: [SgnValue]) throws(SgnError) {
        let depth = cleanups.count
        let (values, _) = try beginApply(c, args)
        guard let u = unwindDest else { throw error("internal error: not a coroutine") }
        let y = info.type.node.function!.yields
        var queue = values, out: [Value] = []
        for p in y {
            let t = info.type.node.function!.patternSubstitutions
            out.append(try yielded(&queue, BridgedType(p.type.getRawType().substLowered(t)), p.convention).value!)
        }
        guard queue.isEmpty else { throw unsupported("a witness that yields in another number") }
        try yield(out, u, isThunk: true)
        try popCleanups(to: depth)
        let v = try returnValue([])
        try emitCleanups(to: 0)
        cleanups = []
        try emitReturn(value: v)
        returnDest.map { erase($0.block) }
        returnDest = nil
        try emitOtherWaysOut()
    }
}
