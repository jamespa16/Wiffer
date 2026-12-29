// Function bodies: the parameters, the statements, the ways out.
// SELF_HOST_ROADMAP.md SH9.
//
// After Swift's lib/SILGen/SILGenProlog.cpp, SILGenEpilog.cpp and SILGenStmt.cpp (Apache
// License 2.0 with Runtime Library Exception; swift.org).

extension SgnFunction {
    static let maxDepth = 1000
    /// Whether what follows is nested too deeply.
    var isTooDeep: Bool { depth > SgnFunction.maxDepth || e.isStackUsed }

    /// How often an expression may be begun again inside of itself, in other ways; how many
    /// places may stand for each other. More is a mistake here that would never end.
    static let maxAgain: Int32 = 20
    static let maxSteps = 60
    /// Around whatever hands a place to another function for the same place.
    func step<T>(_ make: () throws(SgnError) -> T) throws(SgnError) -> T {
        let before = (steps, stepsDepth)
        (steps, stepsDepth) = (depth == stepsDepth ? steps + 1 : 0, depth)
        defer { (steps, stepsDepth) = before }
        if steps > SgnFunction.maxSteps || e.isStackUsed { throw error("internal error: this access needs itself") }
        return try make()
    }

    // MARK: The beginning

    /// The entry block with an argument for each SIL parameter.
    func makeEntry() throws(SgnError) {
        let b = makeBlock(postmatter: false)
        block = b
        parameterTypes = nsilArgumentTypes(info.type, module.hasLoweredAddresses).map { environment($0) }
        parameterNext = 0
    }
    private func environment(_ t: BridgedType) -> BridgedType {
        guard !sig.isNull else { return t }
        let u = BridgedType(sig.mapTypeIntoEnvironment(t.ast))
        return t.isAddress() ? u.getAddressType() : u
    }
    func nextParameter() throws(SgnError) -> Value {
        guard let entry = f.blocks.first, parameterNext < parameterTypes.count else { throw error("internal error: a parameter too many") }
        let t = parameterTypes[parameterNext]
        parameterNext += 1
        return entry.bridged.addFunctionArgument(t).argument
    }

    /// Room for what the function returns indirectly.
    func emitResultParameters() throws(SgnError) {
        let i = info.type.node.function!
        for r in i.results where r.convention == .Indirect { returnAddresses.append(try nextParameter()) }
        if let e = i.errorResult, e.convention == .Indirect { indirectError = try nextParameter() }
    }

    /// A parameter's value as its own type has it. Tuples come in pieces.
    func parameterValue(_ t: SwlType, isInOut: Bool, isLoaded: Bool = true) throws(SgnError) -> SgnRValue {
        if isWhole(t) { return try rvalue(t, try wholeParameter(t, isInOut: isInOut, isLoaded: isLoaded)) }
        if !isInOut, isTuple(t) {
            var parts: [SgnValue] = []
            for x in types.tupleElements(t) { parts += try parameterValue(x.type, isInOut: false, isLoaded: isLoaded).values }
            return SgnRValue(t, parts)
        }
        return SgnRValue(t, try wholeParameter(t, isInOut: isInOut, isLoaded: isLoaded))
    }
    private func parameterPieces(_ t: SwlType, _ i: SgnInit) throws(SgnError) {
        guard isTuple(t), !isWhole(t), let parts = try i.split(self, t) else { return try into(SgnRValue(t, try wholeParameter(t, isInOut: false)), i) }
        for (x, p) in zip(types.tupleElements(t), parts) { try parameterPieces(x.type, p) }
        try i.finish(self)
    }
    /// A tuple for a type parameter doesn't come in pieces.
    private func isWhole(_ t: SwlType) -> Bool { isTuple(t) && isWhole(t, parameterNext) }
    private func isWhole(_ t: SwlType, _ at: Int) -> Bool {
        // What is captured isn't a parameter that somebody wrote.
        guard at < parameterTypes.count - info.shape.captures.count else { return false }
        return hasShape(parameterTypes[at].getObjectType(), t)
    }
    /// Whether a type is the lowered tuple `t` in some abstraction: with `((T, T))` for a pair
    /// `T`, the first pair isn't all of the parameter, although both have two elements.
    private func hasShape(_ x: BridgedType, _ t: SwlType) -> Bool {
        guard isTuple(t), x.sgnIsTuple else { return isTuple(t) == x.sgnIsTuple }
        let list = types.tupleElements(t)
        guard x.getNumTupleElements() == list.count else { return false }
        return list.enumerated().allSatisfy { hasShape(x.getTupleElementType($0.offset).getObjectType(), $0.element.type) }
    }
    /// Whether a tuple that comes in pieces has one that comes whole.
    private func hasWholePart(_ t: SwlType, _ at: inout Int) -> Bool {
        guard isTuple(t) else { at += 1; return false }
        if isWhole(t, at) { return true }
        for x in types.tupleElements(t) where hasWholePart(x.type, &at) { return true }
        return false
    }
    /// A tuple that is only lent, of its pieces as they come.
    private func parameterTuple(_ t: SwlType) throws(SgnError) -> SgnValue {
        if !isTuple(t) || isWhole(t) { return try wholeParameter(t, isInOut: false) }
        var parts: [SgnValue] = [], values: [Value] = []
        for x in types.tupleElements(t) { parts.append(try parameterTuple(x.type)) }
        let isOwned = parts.contains { $0.hasCleanup && !$0.isAddress }
        for x in parts {
            let v = x.isAddress ? try load(x.value!, .guaranteed, isGuaranteed: true) : x
            values.append(isOwned ? try forward(try plusOne(v)) : v.value!)
        }
        let made = try tuple(values, lowered(t))
        return isOwned ? managed(made) : SgnValue(made)
    }
    private func wholeParameter(_ t: SwlType, isInOut: Bool, isLoaded: Bool = true) throws(SgnError) -> SgnValue {
        let a = try nextParameter(), convention = conventionOfLast()
        if isInOut {
            return SgnValue(a, isLValue: true)
        }
        let isOwned = convention == .Direct_Owned || convention == .Indirect_In
        var v = isOwned && !isTrivial(a) ? SgnValue(a, push(.destroy(a))) : SgnValue(a)
        if !isLoaded { return v }
        if v.isAddress, isLoadable(v.type) {
            if isOwned { v = managed(try load(try forward(v), take: true)) } else { v = try load(a, .guaranteed, isGuaranteed: true) }
        }
        if v.type.getObjectType().sgnIsTuple || v.type.ast.isLoweredFunction(), v.type.getObjectType() != lowered(t).getObjectType() { v = try plusOne(v) }
        let want = lowered(t)
        // `self` of a class function that knows `Self`.
        if types.kind(t) == .metatype, types.kind(types.typeOperand(t, 0)) == .dynamicSelf, v.type != want, let own = v.value {
            return SgnValue(try simple(.uncheckedTrivialBitCastInst, [own], want))
        }
        return try converted(v, want)
    }
    private func conventionOfLast() -> BridgedArgumentConvention {
        let i = info.type.node.function!, at = parameterNext - 1 - (parameterTypes.count - i.parameters.count)
        return i.parameters[at].convention
    }

    /// Makes a parameter known by its name.
    func bind(_ d: SwlDecl, _ p: SwlParam) throws(SgnError) {
        let place = location
        defer { location = place }
        move(to: d)
        argumentCount += 1
        let n = argumentCount, isInOut = p.flags.contains(.inout), t = e.full(p.type, p.flags)
        let isMutable = isInOut || p.flags.contains([.owned, .noImplicitCopy]) || isConsuming(d)
        // `consuming` or `borrowing`, and not `__owned` or `__shared`.
        let isNew = p.flags.contains(.noImplicitCopy) || flags(d).contains(.noImplicitCopy)
        // What a `borrow` accessor returns is a part of the parameter itself.
        let isLoaded = info.shape.place == .none
        let name = types.text(d.name), comesWhole = isWhole(t) || !isLoaded
        let depth = cleanups.count, access = accesses.count, first = parameterNext
        // Pieces that need memory are put together in the variable itself.
        let isMade = !comesWhole && !isInOut && isTuple(t) && !isLoadable(lowered(t)) && !isMutable && name != "_" && !name.isEmpty
        let v: SgnValue
        if isMade {
            wholeVariable = debugVariable(name, isLet: true, argument: n)
            let to = try temporaryInit(lowered(t))
            try parameterPieces(t, to)
            v = to.managed
        } else {
            var at = parameterNext
            if comesWhole { v = try wholeParameter(t, isInOut: isInOut, isLoaded: isLoaded) }
            else if !isInOut, isLoadable(lowered(t)), hasWholePart(t, &at) { v = try parameterTuple(t) }
            else { v = try single(try parameterValue(t, isInOut: isInOut), isLent: true) }
        }
        guard let value = v.value else { throw error("internal error: a parameter without a value") }
        let st = value.bridged.getType()
        if isNew, !st.isMoveOnly(), let entry = f.blocks.first {
            for a in Array(entry.arguments).suffix(parameterNext - first) {
                a.bridged.nsilNoImplicitCopy = true
                if isMutable { a.bridged.nsilSetLexical(false) }
            }
        }
        if isMade {
            variables[d.id] = SgnVarLoc(value: value, box: nil, enforcement: -1)
            push(.endFormalScope(value))
            return
        }
        if name == "_" || name.isEmpty {
            try debugValue(value, "_\(n - 1)", isLet: !isInOut, argument: n)
            // It is never used (emitAnonymousParam's scope).
            try endAccesses(to: access)
            return try popCleanups(to: depth)
        }
        if isMutable, !isInOut {
            let i = try SgnBoxInit(self, d, nil, argument: st.isMoveOnly() || isNew ? 0 : n, isVar: true, isWrapped: isNew && !st.isMoveOnly())
            try i.store(self, try plusOne(v), isInit: true)
            return try i.finish(self)
        }
        if isInOut {
            try debugValue(value, name, isLet: false, argument: n)
            let held = st.isMoveOnly() ? try markUnresolved(value, 1) : value
            variables[d.id] = SgnVarLoc(value: held, box: nil, enforcement: st.isMoveOnly() || true ? staticEnforcement : 0)
            push(.endFormalScope(held))
            return
        }
        var held = value, isCopy = false
        if isNew, !st.isMoveOnly() {
            held = try wrapped(value)
            if st.isAddress() {
                try debugValue(held, name, isLet: true, argument: n)
                held = try markUnresolved(held, 2)
            } else {
                held = try markUnresolved(try single(isTrivial(value) ? builder().createMoveValue(held.bridged, true, false, false) : builder().createCopyValue(held.bridged)), 2)
                push(.destroy(held))
                isCopy = true
                try debugValue(held, name, isLet: true, argument: n)
            }
        } else if st.isMoveOnly() {
            if st.isAddress() {
                try debugValue(value, name, isLet: true, argument: n)
                held = try markUnresolved(value, p.flags.contains(.owned) ? 1 : 2)
            } else if v.hasCleanup {
                let mine = e.lowered(e.captureType(SgnCapture(decl: d, kind: .box)), sig)
                var a = NsilInstSpec(.allocBoxInst)
                a.types = [BridgedType(environment(e.box(mine, sig, isMutable: false)))]
                a.variable = debugVariable(name, isLet: true, argument: n)
                a.flags |= 1 << UInt32(NsilBit.moveable)
                let box = try self.value(a), to = try projectBox(box)
                try store(try forward(v), to)
                push(.destroy(box))
                variables[d.id] = SgnVarLoc(value: to, box: box, enforcement: -1)
                push(.endFormalScope(value))
                return
            } else {
                let c = managed(try copy(value))
                held = try markUnresolved(try forward(c), 2)
                push(.destroy(held))
                isCopy = true
                try debugValue(held, name, isLet: true, argument: n)
            }
        } else { try debugValue(value, name, isLet: true, argument: n) }
        variables[d.id] = SgnVarLoc(value: held, box: nil, enforcement: -1)
        push(.endFormalScope(isCopy ? value : held))
        try holdInMemory(d, held)
    }
    /// begin_access of an `inout` parameter: later passes find out that it is static.
    var staticEnforcement: Int { 0 }
    /// `consuming`: the function may change it.
    private func isConsuming(_ d: SwlDecl) -> Bool {
        flags(d).contains([.owned, .noImplicitCopy])
    }
    /// `consuming` or `borrowing`, so that nothing copies it implicitly.
    private func isHeld(_ d: SwlDecl) -> Bool {
        flags(d).contains(.noImplicitCopy) || d.selfFlags.contains(.noImplicitCopy)
    }
    /// As the function's declaration has them.
    private func flags(_ d: SwlDecl) -> SwlParamFlags {
        if !d.isParameter, types.text(d.name) == "self", d.binding == nil, let f = d.parent, f.kind == .function { return f.selfFlags }
        guard d.isParameter, let f = d.parent, let p = sema.params(of: f).first(where: { $0.name == d.name }) else { return [] }
        return p.flags
    }
    func isInOut(_ d: SwlDecl) -> Bool {
        guard d.isParameter, let f = d.parent, let p = sema.params(of: f).first(where: { $0.name == d.name }) else { return false }
        return p.flags.contains(.inout)
    }

    /// An error is a variable to the debugger.
    func describeError() throws(SgnError) {
        guard !isErrorDescribed, let r = info.type.node.function!.errorResult, r.convention != .Indirect else { return }
        isErrorDescribed = true
        let t = environment(BridgedType(r.type.getRawType().substLowered(info.type.node.function!.patternSubstitutions)))
        if t == lowered(types.never) { return }
        argumentCount += 1
        let place = location
        defer { location = place }
        moveToThrows()
        try debugValue(undef(t), "$error", isLet: false, argument: argumentCount)
    }

    /// What a closure or local function uses of the functions around it.
    func bindCaptures(_ list: [SgnCapture]) throws(SgnError) {
        for c in list {
            if c.kind == .selfMetatype { _ = try nextParameter(); continue }
            argumentCount += 1
            let a = try nextParameter(), d = c.decl, name = e.variableName(d), isLet = !isMutableCapture(d)
            (a as? FunctionArgument)?.bridged.nsilSetClosureCapture(true)
            var v = a, at = SgnVarLoc(value: a, box: nil)
            switch c.kind {
            case .selfMetatype: break
            case .constant:
                at.enforcement = -1
                if a.bridged.getType().isMoveOnly() {
                    v = try markUnresolved(try copy(a), 2)
                    push(.destroy(v))
                } else if !isLet || d.binding != nil && !d.isInTypeContext && !sema.hasInitialValue(d), !a.bridged.getType().isAddress() {
                    // One that gets its value in a statement has a place.
                    let to = try allocStack(a.bridged.getType(), debugVariable(name, isLet: isLet, argument: argumentCount), isFromVarDecl: false)
                    push(.deallocStack(to))
                    try store(try copy(a), to)
                    if !isTrivial(to) { push(.destroy(to)) }
                    at.value = to
                    variables[d.id] = at
                    push(.endFormalScope(to))
                    continue
                }
            case .box, .immutableBox:
                v = try projectBox(a)
                if isHeld(d), !isTrivial(v), !v.bridged.getType().isMoveOnly() { v = try wrapped(v) }
                at.box = a
                if c.kind == .immutableBox { at.enforcement = -1 }
            case .address:
                if a.bridged.getType().isMoveOnly() { v = try markUnresolved(a, 1) } else if isHeld(d), !isTrivial(a) { v = try markUnresolved(try wrapped(a), 1) }
            case .immutable: at.enforcement = -1
            case .consuming:
                if !a.bridged.getType().isAddress() {
                    let t = try temporary(a.bridged.getType())
                    try store(a, t)
                    v = t
                }
                push(.destroy(v))
                v = try markUnresolved(v, 1)
            }
            at.value = v
            at.isHeldCapture = c.kind == .address && isConsuming(d) && (isTrivial(a) || isWrapped(v))
            variables[d.id] = at
            push(.endFormalScope(v))
            try debugValue(v, name, isLet: isLet, argument: argumentCount)
        }
    }
    func isMutableCapture(_ d: SwlDecl) -> Bool {
        if d.kind == .variable, !d.isParameter { return !d.modifiers.contains(.let) }
        return isInOut(d) || isConsuming(d) || d.selfFlags.contains(.inout)
    }

    // MARK: The end

    /// Where `return` and `throw` go.
    func prepareEpilog(hasResult: Bool = true) throws(SgnError) {
        let i = info.type.node.function!
        let b = makeBlock()
        mustReturn = hasResult && !i.results.isEmpty && info.shape.result != .void
        if hasResult { for t in directResultTypes() { _ = argument(b, t) } }
        returnDest = SgnJumpDest(block: b, depth: cleanups.count, end: bodyEnd)
        if let r = i.errorResult {
            let t = makeBlock(postmatter: true)
            if r.convention != .Indirect { _ = argument(t, environment(BridgedType(r.type.getRawType().substLowered(i.patternSubstitutions)))) }
            throwDest = SgnJumpDest(block: t, depth: cleanups.count, end: bodyEnd)
            throwAddress = indirectError
        }
        if i.coroutineKind != 0 { unwindDest = SgnJumpDest(block: makeBlock(postmatter: true), depth: cleanups.count) }
    }
    func directResultTypes() -> [BridgedType] {
        let i = info.type.node.function!
        return i.results.filter { $0.convention != .Indirect }.map { environment(BridgedType($0.type.getRawType().substLowered(i.patternSubstitutions))) }
    }

    /// The end of the function where all returns meet; the direct results.
    /// Nil if nothing gets there.
    func finishEpilog() throws(SgnError) -> [Value]? {
        guard let d = returnDest else { throw error("internal error: no epilogue") }
        returnDest = nil
        let direct = d.block.arguments.count
        if block != nil {
            if direct > 0 || mustReturn {
                keepEnd()
                try unreachable()
            } else { try branchThroughCleanups(d) }
        }
        var values: [Value]
        var predecessor: BasicBlock?, count = 0
        let written = lastReturn
        lastReturn = nil
        for p in d.block.predecessors { predecessor = p; count += 1 }
        if count == 0 { erase(d.block); return nil }
        if count == 1, let p = predecessor, let br = p.terminator as? BranchInst {
            values = Array(br.operands.map { $0.value })
            if let written { lastReturn = written }
            module.eraseInst(SwiftObject(br))
            erase(d.block)
            block = p
        } else {
            // Not `[Argument]` as `[Value]`: that is a cast that Embedded Swift doesn't have.
            values = d.block.arguments.map { $0 }
            moveToEnd(d.block, isOrdinary: true)
            block = d.block
        }
        return values
    }

    func emitReturn(_ values: [Value]) throws(SgnError) { try emitReturn(value: try returnValue(values)) }
    func returnValue(_ values: [Value]) throws(SgnError) -> Value {
        if values.isEmpty { return try emptyTuple() }
        if values.count == 1 { return values[0] }
        return try tuple(values, BridgedType(ast.tupleType(values.map { $0.bridged.getType().ast })))
    }
    func emitReturn(value v: Value) throws(SgnError) {
        try ends(.returnInst, [v])
        block = nil
    }
    /// The rest: every return, then the errors' and the coroutine's ways out.
    func emitEpilog() throws(SgnError) {
        if let values = try finishEpilog() {
            if bodyEnd >= 0 { move(to: bodyEnd); ending = bodyEnd }
            try emitCleanups(to: 0)
            let v = try returnValue(values)
            if let lastReturn { location = lastReturn }
            try emitReturn(value: v)
        }
        try emitOtherWaysOut()
    }
    func emitOtherWaysOut() throws(SgnError) {
        if let t = throwDest {
            throwDest = nil
            if let v = try enterWayOut(t.block) {
                if bodyEnd >= 0 { move(to: bodyEnd); ending = bodyEnd }
                try emitCleanups(to: 0, isUnwind: true)
                if wayOut != nil { move(to: thrownAt, isCleanup: true) }
                if let v = v.first { try ends(.throwInst, [v]) } else { try ends(.throwAddrInst, []) }
                block = nil
            }
        }
        if let u = unwindDest {
            unwindDest = nil
            if try enterWayOut(u.block) != nil {
                try emitCleanups(to: 0, isUnwind: true)
                try ends(.unwindInst, [])
                block = nil
            }
        }
        cleanups = []
    }
    /// Continues there, or in the only block that jumps there; what it is given.
    /// Nil if nothing does. prepareExtraEpilog
    private func enterWayOut(_ b: BasicBlock) throws(SgnError) -> [Value]? {
        guard let p = b.predecessors.first else { erase(b); return nil }
        wayOut = nil
        var values: [Value] = b.arguments.map { $0 }, count = 0
        for _ in b.predecessors { count += 1 }
        if count == 1, let br = p.terminator as? BranchInst {
            values = br.operands.map { $0.value }
            if e.isKeepingSources { wayOut = br.location.bridged }
            module.eraseInst(SwiftObject(br))
            erase(b)
            block = p
        } else {
            moveToEnd(b)
            block = b
        }
        return values
    }

    /// emitReturnExpr
    func emitReturn(expression id: Int32) throws(SgnError) {
        guard let d = returnDest else { throw error("internal error: `return` from nowhere", id) }
        let t = type(id), i = info.type.node.function!
        if info.shape.place != .none { return try branchThroughCleanups(d, [try returnedPlace(id)]) }
        var direct: [Value] = []
        try scope { () throws(SgnError) in
            if returnAddresses.isEmpty {
                let v = try plusOne(try emit(id, SgnWant(function: resultFunctionType())))
                let wanted = directResultTypes()
                for (x, w) in zip(v.values, wanted) { direct.append(try forward(try plusOne(try converted(x, w)))) }
                return
            }
            // `()` for a generic result: there is nothing to write, but a call may want the place.
            if returnAddresses.count == 1, i.results.count == 1, isTuple(t), leafCount(t) == 0 { return try emit(id, into: SgnAddressInit(returnAddresses[0])) }
            // What is there already is destroyed if a later part throws, also one that isn't returned: `(x, try f()).0`.
            var made: [SgnCleanupHandle] = []
            func place(_ a: Value) -> SgnInit {
                if isTrivial(a) { return SgnAddressInit(a) }
                made.append(push(.destroy(a), .dormant))
                return SgnAddressInit(a, made[made.count - 1])
            }
            /// The same for an element, which may be there in another abstraction.
            func place(_ a: Value, _ t: SwlType) -> SgnInit {
                let own = a.bridged.getType().getObjectType()
                return own == lowered(t).getObjectType() ? place(a) : SgnConvertedInit(place(a), own)
            }
            // `() -> (T, Int)` for a pair `T`: a tuple is split only as far as the type says.
            if isTuple(t), let slots = resultSlots(t) {
                var held: [SgnResultInit] = [], next = 0, address = 0
                func make(_ t: SwlType) -> SgnInit {
                    guard next < slots.count, !isTuple(t) || hasShape(slots[next].type, t) else { return SgnTupleInit(types.tupleElements(t).map { make($0.type) }) }
                    next += 1
                    if slots[next - 1].isIndirect { address += 1; return place(returnAddresses[address - 1], t) }
                    held.append(SgnResultInit())
                    return held[held.count - 1]
                }
                try emit(id, into: make(t))
                for c in made { try set(c, .dead) }
                guard block != nil else { return }
                for (h, w) in zip(held, directResultTypes()) {
                    guard let v = h.value else { throw error("internal error: a result without a value", id) }
                    direct.append(try forward(try converted(v, w)))
                }
                return
            }
            // A tuple for a generic result.
            if returnAddresses.count == 1, i.results.count == 1, isTuple(t) {
                let to = place(returnAddresses[0])
                if lowered(t) != returnAddresses[0].bridged.getType().getObjectType() { try emit(id, as: returnAddresses[0].bridged.getType(), to, isReturned: true) } else { try emit(id, into: to) }
                for c in made { try set(c, .dead) }
                return
            }
            // One indirect result for all of it: made in place.
            if returnAddresses.count == i.results.count, i.results.count == leafCount(t) {
                let own = leafTypes(t)
                let list = isTuple(t) ? returnAddresses.enumerated().map { place($1, own[$0]) } : [place(returnAddresses[0])]
                let o = isTuple(t) ? tupleInit(t, list) : list[0]
                if !isTuple(t), lowered(t) != returnAddresses[0].bridged.getType().getObjectType() { return try emit(id, as: returnAddresses[0].bridged.getType(), SgnAddressInit(returnAddresses[0]), isReturned: true) }
                try emit(id, into: o)
                for c in made { try set(c, .dead) }
                return
            }
            if i.results.count == leafCount(t), isTuple(t) {
                // The ones in memory are made there.
                let wanted = directResultTypes()
                var list: [SgnInit] = [], held: [SgnResultInit] = [], next = 0
                let own = leafTypes(t)
                for (k, r) in i.results.enumerated() {
                    if r.convention == .Indirect { list.append(place(returnAddresses[next], own[k])); next += 1 } else { held.append(SgnResultInit()); list.append(held[held.count - 1]) }
                }
                try emit(id, into: tupleInit(t, list))
                for c in made { try set(c, .dead) }
                guard block != nil else { return }
                for (h, w) in zip(held, wanted) {
                    guard let v = h.value else { throw error("internal error: a result without a value", id) }
                    direct.append(try forward(try converted(v, w)))
                }
                return
            }
            let v = try plusOne(try emit(id, .none))
            var next = 0
            for (x, r) in zip(v.values, i.results) {
                if r.convention == .Indirect {
                    let to = returnAddresses[next]
                    next += 1
                    try initialize(to, try converted(x, to.bridged.getType().getObjectType()), isInit: true)
                } else { direct.append(try forward(try plusOne(x))) }
            }
        }
        if block != nil { try branchThroughCleanups(d, direct) }
    }
    /// The results' types if one of them is a tuple that is only a part of `t`. Nil: all of `t`, or its leaves.
    private func resultSlots(_ t: SwlType) -> [(type: BridgedType, isIndirect: Bool)]? {
        var addresses = returnAddresses[...], direct = directResultTypes()[...]
        var out: [(type: BridgedType, isIndirect: Bool)] = []
        for r in info.type.node.function!.results {
            let isIndirect = r.convention == .Indirect
            guard let x = isIndirect ? addresses.popFirst()?.bridged.getType() : direct.popFirst() else { return nil }
            out.append((x.getObjectType(), isIndirect))
        }
        guard out.contains(where: { $0.type.sgnIsTuple }), !(out.count == 1 && hasShape(out[0].type, t)) else { return nil }
        return out
    }
    /// emitBorrowOrMutateAccessorResult
    private func returnedPlace(_ id: Int32) throws(SgnError) -> Value {
        guard let me = f.arguments.last else { throw error("internal error: an accessor without `self`", id) }
        let isObject = !me.bridged.getType().isAddress(), isValue = info.type.node.function!.results.first?.convention == .Guaranteed
        returnPlace = isObject ? 1 : 2
        defer { returnPlace = 0 }
        return try evaluation { () throws(SgnError) in
            var v = try self.projected(try self.lvalue(id, isObject ? .borrowedObject : self.info.shape.place == .borrowed ? .borrowedAddress : .write)).value!
            guard isValue else { return v }
            if me.bridged.getType().isMoveOnly() { v = self.checkedCopySource(v) }
            if v.bridged.getType().isAddress() {
                let b = try self.loadBorrow(v)
                v = try self.simple(.uncheckedOwnershipInst, [b], b.bridged.getType())
            }
            return v
        }
    }
    private func resultFunctionType() -> BridgedType? {
        let t = directResultTypes()
        return t.count == 1 && t[0].ast.isLoweredFunction() ? t[0] : nil
    }
    private func tupleInit(_ t: SwlType, _ list: [SgnInit]) -> SgnInit {
        var next = 0
        func make(_ t: SwlType) -> SgnInit {
            guard isTuple(t) else { next += 1; return list[next - 1] }
            return SgnTupleInit(types.tupleElements(t).map { make($0.type) })
        }
        return make(t)
    }

    // MARK: Statements

    func emitStatement(_ id: Int32) throws(SgnError) {
        depth += 1
        defer { depth -= 1 }
        if isTooDeep { throw error("statements nested too deeply", id) }
        let node = body[id]
        guard block != nil else { return try declare(id) }
        let place = location, end = ending
        defer { location = place; ending = end }
        locate(id)
        switch node.kind {
        case .none: break
        case .brace:
            let depth = cleanups.count, access = accesses.count
            for c in body.children(id) { try emitStatement(c) }
            locate(id)
            if id == body.root, bodyEnd >= 0 { ending = bodyEnd }
            try endAccesses(to: access)
            try popCleanups(to: depth)
        case .returnStmt:
            let isWritten = !node.flags.contains(.implicit) && (node.first < 0 || body[node.first].start != node.start)
            if isWritten || info.constant.kind == .closure && bodyEnd < 0 { lastReturn = location }
            if node.first >= 0 {
                // Nothing comes back: not a return.
                if type(node.first) == types.never { return try ignored(node.first) }
                if isFunctionWithoutResult(node.first) {
                    try ignored(node.first)
                    if block != nil, let d = returnDest { try branchThroughCleanups(d) }
                } else { try emitReturn(expression: node.first) }
            } else if let d = returnDest { try branchThroughCleanups(d) }
            block = nil
        case .failStmt:
            guard let d = failDest else { throw error("internal error: `return nil` outside of an initialiser", id) }
            try branchThroughCleanups(d)
        case .throwStmt:
            try scope { () throws(SgnError) in
                let t = self.type(node.first)
                let v = try self.single(try self.plusOne(try self.emit(node.first, .none)))
                if self.block != nil { try self.emitThrow(v, t) }
            }
        case .thenStmt:
            guard let r = branchResults.last else { throw error("internal error: a value for nothing", id) }
            try scope { () throws(SgnError) in
                if let r { try self.emit(node.first, into: SgnAddressInit(r)) } else { try self.ignored(node.first) }
            }
        case .breakStmt:
            guard let j = jumps.last(where: { $0.node == node.value }) else { throw error("internal error: `break` out of nothing", id) }
            try branchThroughCleanups(j.breakDest)
        case .continueStmt:
            guard let j = jumps.last(where: { $0.node == node.value }), let c = j.continueDest else { throw error("internal error: `continue` of nothing", id) }
            try branchThroughCleanups(c)
        case .fallthroughStmt: try emitFallthrough(id)
        case .yieldStmt: try emitYield(id)
        case .discardStmt: try evaluation { () throws(SgnError) in try self.emitDiscard(id) }
        case .ifStmt: try emitIf(id)
        case .guardStmt: try emitGuard(id)
        case .whileStmt: try emitWhile(id)
        case .repeatStmt: try emitRepeat(id)
        case .forStmt: try emitFor(id)
        case .switchStmt: try emitSwitch(id)
        case .doStmt: try emitDo(id)
        case .deferStmt: try emitDefer(id)
        case .bindingDecl: try emitBinding(id)
        case .localDecl:
            try declare(id)
            if node.decl >= 0, e.hasLocalAccessors(sema.decls[Int(node.decl)]) { try emitLocalStorage(sema.decls[Int(node.decl)]) }
        default:
            if node.kind.isStatement || node.kind.isPattern { throw error("internal error: a \(node.kind.rawValue) as a statement", id) }
            try ignored(id)
        }
        if block == nil, node.kind == .bindingDecl || !node.kind.isStatement { return }
    }
    private func isFunctionWithoutResult(_ id: Int32) -> Bool { info.type.node.function!.results.isEmpty && (!isTuple(type(id)) || types.tupleElements(type(id)).isEmpty) }
    /// A local function is known even where nothing arrives.
    private func declare(_ id: Int32) throws(SgnError) {
        if body[id].kind == .brace { for c in body.children(id) where body[c].kind == .localDecl { try declare(c) } }
        if body[id].kind == .localDecl, body[id].decl >= 0, let d = Optional(sema.decls[Int(body[id].decl)]), d.kind == .function { declared.append(d) }
    }

    func emitThrow(_ v: SgnValue, _ t: SwlType) throws(SgnError) {
        guard throwDest != nil else { throw error("internal error: `throw` to nowhere") }
        guard var value = v.value else { return }
        if value.bridged.getType().ast.isExistential() {
            value = try forward(v)
            _ = try builtin("willThrow", BridgedType(e.voidType), [value])
            return try rethrow(value, isAddress: false)
        }
        // The runtime is told, as with the other kind.
        let m = try materialize(v)
        _ = try callLibrary("_willThrowTyped", [t], [SgnValue(m.value!)], [t], .void)
        value = try forward(m)
        if throwAddress != nil { return try rethrow(value, isAddress: true) }
        try rethrow(value, isAddress: true)
    }

    private func emitIf(_ id: Int32) throws(SgnError) {
        let children = body.children(id), n = Int(body[id].value)
        let next = makeBlock(), hasElse = children.count > n + 1 && body[children[n + 1]].kind != .none
        let after = SgnJumpDest(block: next, depth: cleanups.count)
        let no = hasElse ? SgnJumpDest(block: makeBlock(), depth: cleanups.count) : after
        let depth = cleanups.count, access = accesses.count
        jumps.append((node: id, breakDest: after, continueDest: nil))
        try emitConditions(Array(children[0..<n]), no)
        let place = location, end = ending
        try emitStatement(children[n])
        moveToEnd(of: children[n])
        try endAccesses(to: access)
        try popCleanups(to: depth)
        if block != nil { try branch(next) }
        location = place; ending = end
        if hasElse {
            // Also if nothing leads to it.
            block = no.block
            try emitStatement(children[n + 1])
            moveToEnd(of: children[n + 1])
            if block != nil { try branch(next) }
        }
        jumps.removeLast()
        block = nil
        if hasPredecessors(next) { block = next } else { erase(next) }
    }

    private func emitGuard(_ id: Int32) throws(SgnError) {
        let children = body.children(id), n = Int(body[id].value)
        let no = SgnJumpDest(block: makeBlock(postmatter: nil), depth: cleanups.count)
        // Its body can't see what the conditions bind, and doesn't come back.
        try at(no.block) { () throws(SgnError) in
            try self.emitStatement(children[n])
            if self.block != nil { try self.unreachable() }
        }
        try emitConditions(Array(children[0..<n]), no)
    }

    private func emitWhile(_ id: Int32) throws(SgnError) {
        let children = body.children(id), n = Int(body[id].value)
        let loop = makeBlock()
        try emit(loop)
        let end = SgnJumpDest(block: makeBlock(), depth: cleanups.count, end: e.isKeepingSources ? max(body[id].end, body[id].start) : -1), again = SgnJumpDest(block: loop, depth: cleanups.count)
        jumps.append((node: id, breakDest: end, continueDest: again))
        let depth = cleanups.count, access = accesses.count
        try emitConditions(Array(children[0..<n]), end)
        let place = location, last = ending
        try emitStatement(children[n])
        moveToEnd(of: children[n])
        try endAccesses(to: access)
        try popCleanups(to: depth)
        if block != nil { try branch(loop) }
        location = place; ending = last
        jumps.removeLast()
        block = nil
        if hasPredecessors(end.block) { block = end.block } else { erase(end.block) }
    }

    private func emitRepeat(_ id: Int32) throws(SgnError) {
        let children = body.children(id), loop = makeBlock()
        try emit(loop)
        let end = SgnJumpDest(block: makeBlock(), depth: cleanups.count), condition = SgnJumpDest(block: makeBlock(), depth: cleanups.count)
        jumps.append((node: id, breakDest: end, continueDest: condition))
        try emitStatement(children[0])
        jumps.removeLast()
        try join(condition.block)
        if block != nil {
            let c = try structExtract(try scope { () throws(SgnError) in try self.forward(try self.single(try self.emit(children[1], .none))) }, 0)
            let next = makeBlock(), no = makeBlock(), yes = makeBlock()
            locate(children[1])
            try condBranch(c, yes, no)
            block = yes
            try branch(loop)
            block = no
            try branch(next)
            block = next
        }
        try join(end.block)
    }
    /// emitOrDeleteBlock
    func join(_ b: BasicBlock) throws(SgnError) {
        if !hasPredecessors(b) { erase(b) } else {
            if block != nil { try branch(b) }
            block = b
        }
    }

    private func alwaysMatches(_ id: Int32) -> Bool {
        let n = body[id]
        switch n.kind {
        case .anyPattern, .namedPattern: return true
        case .typedPattern: return n.first < 0 || alwaysMatches(n.first)
        case .tuplePattern: return body.children(id).allSatisfy { alwaysMatches($0) }
        case .isPattern: return isWildcardCast(n)
        default: return false
        }
    }
    private func emitFor(_ id: Int32) throws(SgnError) {
        let node = body[id], children = body.children(id)
        guard node.value >= 0, let make = body.loops[Int(node.value)].makeIterator, let nextDecl = body.loops[Int(node.value)].next else { throw unsupported("this loop", id) }
        let l = body.loops[Int(node.value)], outerDepth = cleanups.count, outerAccess = accesses.count
        let iterator = mapped(l.iterator), element = mapped(l.element), optional = sema.optional(element)
        let binding = body[children[0]]
        var name = "$generator"
        // `for var x` has no name of its own.
        func namesVar(_ n: SwlNode) -> Bool { n.kind == .namedPattern && n.decl >= 0 && !sema.decls[Int(n.decl)].modifiers.contains(.let) }
        let isVar = namesVar(binding) || binding.first >= 0 && namesVar(body[binding.first])
        if isVar {} else if binding.kind == .namedPattern, !node.flags.contains(.explicit) { name = "$" + types.text(sema.decls[Int(binding.decl)].name) + "$generator" }
        // var $generator = sequence.makeIterator()
        let place = location, end0 = ending, before = sequence
        defer { sequence = before }
        sequence = children[1]
        ending = node.start
        move(to: body[children[1]].start)
        let g = sema.makeDecl(.variable, types.name(name), in: body.owner)
        g.modifiers.insert(.inStatement)
        g.type = iterator; g.typeState = .done
        let i = try SgnBoxInit(self, g, nil)
        location = place
        try scope { () throws(SgnError) in
            let v = try self.callMethod(make, self.e.arguments(self.mapped(l.makeSubs)), .node(children[1]), [], iterator, SgnWant(i))
            if !v.isInContext { try self.into(v, i) }
        }
        let loop = makeBlock()
        try emit(loop)
        let end = SgnJumpDest(block: makeBlock(), depth: cleanups.count, end: e.isKeepingSources ? max(body[id].end, body[id].start) : -1), again = SgnJumpDest(block: loop, depth: cleanups.count)
        jumps.append((node: id, breakDest: end, continueDest: again))
        let depth = cleanups.count, access = accesses.count
        let d = sema.makeDecl(.variable, types.name("$element"), in: body.owner)
        d.modifiers.insert(.let)
        d.modifiers.insert(.inStatement)
        d.type = element; d.typeState = .done
        // while let $element = $generator.next()
        let bound = try SgnLetInit(self, d, isUninitialized: false, hasDebugValue: true)
        try scope { () throws(SgnError) in
            let place = SgnLValue(parts: [.value(SgnValue(self.variables[g.id]!.value, isLValue: true), enforcement: 0, isRValue: false)], kind: .readWrite, type: iterator)
            let v = try self.single(try self.callMethod(nextDecl, self.e.arguments(self.mapped(l.nextSubs)), .place(place), [], optional, .none))
            let next = self.makeBlock(), yes = self.makeBlock(), no = self.makeBlock()
            let hadCleanup = v.hasCleanup, isAddress = v.isAddress
            let value = try self.forward(v)
            try self.switchEnum(value, [(self.someIndex, yes), (self.noneIndex, no)])
            self.block = no
            if isAddress, hadCleanup { try self.destroy(value) }
            try self.branchThroughCleanups(end)
            self.block = yes
            var p: SgnValue
            if isAddress {
                let a = try self.enumPayload(.uncheckedTakeEnumDataAddrInst, value, self.someIndex)
                p = self.isTrivial(a) ? SgnValue(a) : SgnValue(a, self.push(.destroy(a)))
            } else { p = self.managed(self.forwardingArgument(yes, value.bridged.getType().getEnumCasePayload(self.someIndex, self.fb), .owned)) }
            p = try self.natural(p, element)
            try bound.store(self, p, isInit: true)
            try self.branch(next)
            self.block = next
        }
        try bound.finish(self)
        ending = end0
        // `for case` is an `if case` around the body, with the condition.
        let hasPattern = !alwaysMatches(children[0]), hasCondition = body[children[2]].kind != .none
        var rest = SgnJumpDest(block: makeBlock(), depth: cleanups.count)
        let accessOfPattern = accesses.count
        let x = try initialization(pattern: children[0], rest)
        try scope { () throws(SgnError) in
            let at = self.variables[d.id]!.value
            // A tuple is taken apart unless all of it goes to one place.
            let place = try x.address(self), isOnePlace = !self.isTuple(element) || self.type(children[0]) == element && place != nil
            if at.bridged.getType().isAddress(), isOnePlace, !at.bridged.getType().isMoveOnly() {
                if try self.testInPlace(children[0], rest, { () throws(SgnError) in SgnValue(at) }) { return try x.finish(self) }
                try x.store(self, x is SgnIgnored || x is SgnRefutableInit ? try self.plusOne(SgnValue(at)) : SgnValue(at), isInit: false)
                return try x.finish(self)
            }
            let v = at.bridged.getType().isAddress() ? try self.plusOne(SgnValue(at)) : try self.readLet(at, .none)
            let whole = try self.plusOne(try self.rvalue(element, v))
            guard self.isTuple(element), self.type(children[0]) != element, let parts = try x.split(self, element) else { return try self.into(whole, x) }
            // Without its labels: another tuple, made of the elements.
            var made: [SgnRValue] = []
            for one in self.elements(whole) { made.append(self.isTuple(one.type) ? SgnRValue(one.type, try self.single(one)) : one) }
            for (one, p) in zip(made, parts) { try self.into(self.isTuple(one.type) && one.values.count == 1 ? try self.rvalue(one.type, one.values[0]) : one, p) }
            try x.finish(self)
        }
        if hasCondition || hasPattern {
            // `if condition { body }`
            if !hasPattern { rest.depth = cleanups.count }
            let access = hasPattern ? accessOfPattern : accesses.count
            if hasCondition { try emitConditions([children[2]], rest) }
            try emitStatement(children[3])
            try endAccesses(to: access)
            try popCleanups(to: rest.depth)
            try join(rest.block)
        } else { erase(rest.block); try emitStatement(children[3]) }
        moveToEnd(of: children[3])
        try endAccesses(to: access)
        try popCleanups(to: depth)
        if block != nil { try branch(loop) }
        jumps.removeLast()
        block = nil
        if hasPredecessors(end.block) { block = end.block } else { erase(end.block) }
        try endAccesses(to: outerAccess)
        try popCleanups(to: outerDepth)
    }

    private func emitDo(_ id: Int32) throws(SgnError) {
        let children = body.children(id)
        var end = SgnJumpDest(block: makeBlock(), depth: cleanups.count)
        jumps.append((node: id, breakDest: end, continueDest: end))
        defer { jumps.removeLast() }
        if children.count == 1 {
            try emitStatement(children[0])
            return try join(end.block)
        }
        // In a closure the checker leaves it open: what it says itself or any error.
        let node = body[id], known = node.type.isNone && node.flags.contains(.explicit) ? node.thrown : node.type
        let t = known.isNone ? types.anyError : mapped(known)
        let saved = (throwDest, throwAddress)
        var caught: SgnJumpDest?
        var room: Value?
        if t != types.never, !t.isNone {
            let et = lowered(t)
            if !isLoadable(et) {
                // It is freed where the ways meet again.
                room = try temporary(et)
                end.depth = cleanups.count
                jumps[jumps.count - 1] = (node: id, breakDest: end, continueDest: end)
            }
            let b = makeBlock(postmatter: true)
            if room == nil { _ = argument(b, et) }
            caught = SgnJumpDest(block: b, depth: cleanups.count)
        }
        (throwDest, throwAddress) = (caught, room)
        do { try emitStatement(children[0]) }
        (throwDest, throwAddress) = saved
        if let caught {
            if hasPredecessors(caught.block) {
                try at(caught.block, postmatter: true) { () throws(SgnError) in
                    try self.scope { () throws(SgnError) in
                        let v = room ?? caught.block.arguments[0]
                        let exn = self.isTrivial(v) ? SgnValue(v) : SgnValue(v, self.push(.destroy(v)))
                        try self.emitCatch(id, Array(children.dropFirst()), exn, end)
                    }
                }
            } else { erase(caught.block) }
        }
        let place = location
        defer { location = place }
        move(to: max(body[children[0]].end, body[children[0]].start))
        try join(end.block)
    }

    /// The call of a builtin that is all of a `defer` (shouldUseInlineDefer).
    private func inlineDefer(_ id: Int32) -> Int32? {
        guard let block = body.children(id).first else { return nil }
        let list = body[block].kind == .brace ? body.children(block) : [block]
        guard list.count == 1, body[stripped(list[0])].kind == .call else { return nil }
        var fn = stripped(body.child(stripped(list[0]), 0))
        while body[fn].kind == .dotSyntaxBaseIgnored { fn = body.child(fn, 1) }
        guard body[fn].kind == .declRef, body[fn].decl >= 0, isBuiltin(sema.decls[Int(body[fn].decl)]) else { return nil }
        return list[0]
    }
    private func emitDefer(_ id: Int32) throws(SgnError) {
        if let call = inlineDefer(id) {
            let b = body
            return _ = push(.custom { (s, _) throws(SgnError) in
                let saved = s.body
                s.body = b
                defer { s.body = saved }
                try s.ignored(call)
            })
        }
        let k = try deferred(id), b = body
        try markCaptures(of: k)
        push(.custom { (s, _) throws(SgnError) in
            let saved = s.body
            s.body = b
            defer { s.body = saved }
            try s.scope { () throws(SgnError) in _ = try s.call(s.callee(.constant(k), k, s.e.identity(s.owner)), nil, [], .void, .none) }
        })
    }

    private func leaves(_ v: SgnValue, _ depth: Int) throws(SgnError) -> [SgnValue] {
        guard v.type.getObjectType().sgnIsTuple, depth < 50 else { return [v] }
        var out: [SgnValue] = []
        guard let a = v.value, !v.isAddress else {
            for x in try elements(v) { out += try leaves(x, depth + 1) }
            return out
        }
        for i in 0..<a.bridged.getType().getNumTupleElements() { out += try leaves(SgnValue(try single(builder().createTupleExtract(a.bridged, i))), depth + 1) }
        return out
    }
    private func emitYield(_ id: Int32) throws(SgnError) {
        let info = self.info.type.node.function!
        guard let u = unwindDest else { throw error("internal error: `yield` outside of an accessor", id) }
        try evaluation { () throws(SgnError) in
            let depth = cleanups.count
            var values: [Value] = [], given = body.children(id)
            if given.count == 1, info.yields.count > 1, isTuple(type(given[0])) {
                // The elements of one tuple.
                let whole = try scopeBorrowed(try single(try emit(given[0], .none)))
                for v in try leaves(whole, 0) { values.append(v.value!) }
                guard values.count == info.yields.count, zip(values, info.yields).allSatisfy({ $0.bridged.getType().isAddress() == nsilIsIndirect($1.convention, true) }) else { throw unsupported("a tuple yielded in another form", id) }
                given = []
            }
            for (c, y) in zip(given, info.yields) {
                let t = BridgedType(y.type.getRawType().substLowered(info.patternSubstitutions))
                if y.convention == .Indirect_Inout { values.append(try addressOf(try lvalue(c, .readWrite, at: body[c].start)).value!); continue }
                let isIndirect = nsilIsIndirect(y.convention, true)
                // Whatever is a place is lent as it is (ArgEmitter::IsYield), but not what is trivial.
                let isPlace = isBorrowedPlace(c) || (y.convention == .Direct_Guaranteed || y.convention == .Indirect_In_Guaranteed) && [.load, .memberRef, .subscriptRef].contains(body[stripped(c)].kind)
                var v = isPlace ? try borrowedValue(try lvalue(stripped(c), isIndirect ? .borrowedAddress : .borrowedObject)) : try single(try emit(c, .guaranteed))
                // `x!` of a place is one as well, whose value is lent.
                if !isPlace, !isIndirect, !v.isAddress, body[stripped(c)].kind == .forceValue, y.convention == .Direct_Guaranteed { v = try scopeBorrowed(v) }
                var x = try converted(v, environment(t))
                if isIndirect { x = try materialize(x) } else if x.isAddress {
                    if x.type.isMoveOnly() {
                        x = SgnValue(try load(x.value!))
                        if !isTrivial(x.type) { access(.destroy(x.value!)) }
                    } else { x = try load(x.value!, .guaranteed, isGuaranteed: true) }
                }
                values.append(x.value!)
            }
            try yield(values, u)
            _ = depth
        }
    }
    /// A coroutine that this one uses is aborted by a thunk; other code ends it.
    func yield(_ values: [Value], _ u: SgnJumpDest, isThunk: Bool = false) throws(SgnError) {
        var s = NsilInstSpec(.yieldInst)
        let resume = makeBlock()
        if isThunk, !hasActiveCleanups(above: u.depth) {
            s.operands = values
            s.successors = [resume, u.block]
            try add(s)
            block = resume
            return
        }
        let unwind = makeBlock(postmatter: true)
        s.operands = values
        s.successors = [resume, unwind]
        try add(s)
        block = nil
        try at(unwind, postmatter: true) { () throws(SgnError) in
            // What the yielded value needed ends here too.
            try self.branchThroughCleanups(u, [], isUnwind: isThunk)
        }
        block = resume
    }

    // MARK: Where

    /// The source of the instructions that follow.
    func locate(_ id: Int32) {
        guard id >= 0 else { return }
        // What stands for `#line` in a library's default argument is where the call is.
        if callSite != nil || isPlaceHeld { return }
        placed = (body.file, body[id].start)
        e.place = placed
        guard e.hasLocations else { return }
        if e.isKeepingSources {
            let p = e.sourceLoc(body.file, isUnwritten && body[id].start == owner.offset ? nameOffset(owner) : place(id))
            ending = max(body[id].end, body[id].start)
            keepSource(id, at: p)
            if scopeOfFunction == nil { scopeOfFunction = module.makeScope(loc: BridgedLocation(p), parent: nil, function: f) }
            location = BridgedLocation(p, scope: scopeOfFunction)
        } else { location = e.location(body.file, Int(body[id].start), &scopeOfFunction, f) }
        switch body[id].kind {
        case .closure, .autoclosure: location.location.node = .closure
        case .deferStmt: location.location.node = .defer
        case .assign: location.location.node = .assignment
        case .returnStmt, .failStmt: location.location.kind = .return
        default: break
        }
    }
}
