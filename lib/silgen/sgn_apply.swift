// Calls. SELF_HOST_ROADMAP.md SH9.
//
// After Swift's lib/SILGen/SILGenApply.cpp and ResultPlan.cpp (Apache License 2.0 with
// Runtime Library Exception; swift.org). The order in which things are made is part of
// the language: room for indirect results, `self`, the arguments, then the accesses for
// `inout` ones, the function, the call; and everything ends in the opposite order.

/// An argument that isn't evaluated yet, or is.
indirect enum SgnArg {
    case node(Int32)
    case value(SgnRValue)
    /// For `inout`.
    case place(SgnLValue)
}

struct SgnCallee {
    indirect enum Target {
        case constant(SgnConstant)
        case classMethod(SgnConstant)
        case superMethod(SgnConstant)
        /// Of a protocol, for this type.
        case witness(SgnConstant, SwlType)
        case value(SgnValue)
    }
    var target: Target
    var shape: SgnShape
    /// Before the substitutions.
    var type: BridgedASTType
    var substitutions: BridgedSubstitutionMap
    /// A local function's or a closure's.
    var captures: [SgnCapture] = []
}

/// Where the parts of a call's result go.
private struct SgnResultSlot {
    var type: SwlType
    /// Indirect: the memory. If it is in context, it is asked for only at the call.
    var address: Value?
    var isInContext = false
    var isOwned = false
    /// Where it goes.
    var to: SgnInit?
}

/// A tuple of results that goes somewhere, after the slot `end` - 1.
private struct SgnResultGroup {
    var end: Int
    var to: SgnInit
    var type: SwlType
    /// Its elements' places are known, and have their values by then.
    var isSplit: Bool
}

extension SgnFunction {
    func callee(_ target: SgnCallee.Target, _ c: SgnConstant, _ subs: [SwlType]) -> SgnCallee {
        if case .witness(let k, let t) = target, let first = e.firstRequirement(k) { return callee(.witness(first, t), first, subs) }
        let i = e.info(c)
        var type = i.type, shape = i.shape
        switch target {
        case .classMethod, .superMethod:
            let entry = e.tableType(c)
            type = entry.type
            guard entry.base != c else { break }
            // A tuple stays whole where the method above has a type parameter.
            let above = e.info(entry.base).shape
            if types.kind(shape.result) == .tuple { shape.result = above.result }
            for (k, p) in above.params.enumerated() where k < shape.params.count && types.kind(shape.params[k].type) == .tuple { shape.params[k].type = p.type }
        default: break
        }
        let f = type.node.function!
        let map = f.invocationSignature.isNull ? BridgedSubstitutionMap() : e.substitutions(f.invocationSignature, subs.map { formal($0) })
        return SgnCallee(target: target, shape: shape, type: type, substitutions: map, captures: shape.captures)
    }
    /// A function value with the formal type `t`.
    func callee(_ v: SgnValue, _ t: SwlType) -> SgnCallee {
        var s = SgnShape()
        s.params = types.functionParams(t)
        s.result = types.typeOperand(t, 0)
        // A tuple that is a generic parameter's stays in one piece.
        if let f = v.type.ast.node.function, isTuple(s.result) || s.params.contains(where: { isTuple($0.type) }) {
            if let r = nsilResultTypes(v.type.ast).first, r.sgnIsTuple { s.result = types.anyError }
            let own = Array(nsilArgumentTypes(v.type.ast, module.hasLoweredAddresses).suffix(f.parameters.count))
            var at = 0
            for (i, p) in s.params.enumerated() where at < own.count {
                if isTuple(p.type), !own[at].sgnIsTuple { at += leafCount(p.type); continue }
                if isTuple(p.type) { s.params[i].type = types.anyError }
                at += 1
            }
        }
        s.thrown = thrown(by: t)
        return SgnCallee(target: .value(v), shape: s, type: v.type.ast, substitutions: BridgedSubstitutionMap())
    }
    /// `none`: a function of the type doesn't throw.
    func thrown(by t: SwlType) -> SwlType {
        guard types.kind(t) == .function, SwlFunctionFlags(rawValue: types.payload(t)).contains(.throwing) else { return .none }
        let e = types.typeOperand(t, 1)
        return e.isNone ? types.anyError : e == types.never ? .none : e
    }

    // MARK: Arguments

    /// How many SIL parameters a formal one is.
    private func count(_ p: SwlParam) -> Int { p.flags.contains(.inout) ? 1 : leafCount(e.full(p.type, p.flags)) }

    /// Evaluates the arguments; in the order of the SIL parameters.
    func arguments(_ c: SgnCallee, _ t: BridgedASTType, _ me: SgnArg?, _ args: [SgnArg], captured held: [SgnValue]) throws(SgnError) -> [SgnValue] {
        let f = t.node.function!, all = nsilArgumentTypes(t, module.hasLoweredAddresses)
        let expected = Array(all.suffix(f.parameters.count))
        var slots = [SgnValue?](repeating: nil, count: f.parameters.count)
        var delayed: [(slot: Int, arg: SgnArg, type: SwlType, flags: SwlParamFlags)] = []
        guard args.count == c.shape.params.count else { throw error("internal error: \(args.count) arguments for \(c.shape.params.count) parameters") }

        // What the result points into isn't copied.
        let places = pointedInto(c.type)

        func isDelayed(_ a: SgnArg, _ flags: SwlParamFlags) -> Bool {
            if flags.contains(.inout) { return true }
            guard case .node(let id) = a else { return false }
            switch body[stripped(id)].kind {
            case .defaultArgument:
                let n = body[stripped(id)]
                return e.callSideDefault(sema.decls[Int(n.decl)], Int(n.value)) == nil
            case .inoutToPointer, .arrayToPointer, .stringToPointer: return true
            case .injectIntoOptional:
                let inner = body[stripped(body.child(stripped(id), 0))].kind
                return inner == .inoutToPointer || inner == .arrayToPointer || inner == .stringToPointer
            default: return isBorrowedPlace(id) && (!flags.contains(.owned) || isConsumedPlace(id))
            }
        }
        func one(_ a: SgnArg, _ k: Int, _ pattern: SwlType, _ flags: SwlParamFlags) throws(SgnError) {
            if isDelayed(a, flags), !places.contains(k) || flags.contains(.inout) || isConsumed(f.parameters[k].convention) {
                var a = a
                // The place is found now, the access starts later.
                if flags.contains(.inout), case .node(let id) = a {
                    var l = try lvalue(id, .readWrite)
                    l.position = body[id].start
                    l.place = place(id)
                    a = .place(l)
                }
                delayed.append((k, a, pattern, flags))
                return
            }
            if places.contains(k), case .node(let id) = a, !isConsumed(f.parameters[k].convention), let v = try addressable(id) {
                return slots[k] = expected[k].isAddress() ? v : try load(v.value!, .guaranteed, isGuaranteed: true)
            }
            slots[k] = try argument(a, expected[k], f.parameters[k].convention)
        }
        func several(_ a: SgnArg, _ k: Int, _ pattern: SwlType, _ flags: SwlParamFlags) throws(SgnError) {
            guard isTuple(pattern), !flags.contains(.inout) else { return try one(a, k, pattern, flags) }
            if isTooDeep { throw error("expression nested too deeply") }
            var at = k
            let inner = types.tupleElements(pattern)
            if case .node(let id) = a, body[stripped(id)].kind == .tuple {
                for (x, p) in zip(body.children(stripped(id)), inner) {
                    try several(.node(x), at, p.type, flags)
                    at += leafCount(p.type)
                }
                return
            }
            let v: SgnRValue
            switch a {
            case .node(let id): v = try emit(id, .none)
            case .value(let r): v = r
            case .place: throw error("internal error: a place for a tuple")
            }
            for (x, p) in zip(elements(v), inner) {
                try several(.value(x), at, p.type, flags)
                at += leafCount(p.type)
            }
        }

        var at = 0, positions: [Int] = []
        for p in c.shape.params { positions.append(at); at += count(p) }
        if let m = c.shape.me {
            guard let me else { throw unsupported("a method that is called through its type") }
            try one(me, at, m.type, m.flags)
            at += 1
        }
        for (i, p) in c.shape.params.enumerated() { try several(args[i], positions[i], e.full(p.type, p.flags), p.flags) }
        for d in delayed { slots[d.slot] = try delayedArgument(d.arg, expected[d.slot], f.parameters[d.slot].convention) }
        for v in held { slots[at] = v; at += 1 }
        var out: [SgnValue] = []
        for s in slots {
            guard let s else { throw error("internal error: an argument is missing") }
            out.append(s)
        }
        return out
    }

    /// A noncopyable value that is only lent: it stays where it is.
    func isBorrowedPlace(_ id: Int32) -> Bool {
        var at = stripped(id), isForced = false, isLoaded = false
        while true {
            let k = body[at].kind
            if k == .forceValue, !isForced { isForced = true } else if k == .load, !isLoaded { isLoaded = true } else { break }
            at = stripped(body.child(at, 0))
        }
        // Through what is only a part (findStorageReferenceExprForBorrow).
        var isPart = false
        while [.forceValue, .bindOptional, .tupleElement].contains(body[at].kind) { at = stripped(body.child(at, 0)); isPart = true }
        let n = body[at]
        switch n.kind {
        case .borrow: return true
        case .memberRef, .subscriptRef: return isMoveOnly(type(at))
        case .declRef:
            let d = sema.decls[Int(n.decl)]
            // What isn't in memory is a value, which is lent as others are.
            return d.kind == .variable && (isLoaded || isForced || isPart || e.isGlobal(d)) && (isMoveOnly(type(at)) || !isPart && isOfWrapped(at) && !isTrivial(lowered(type(at))))
        default: return false
        }
    }

    /// A noncopyable variable that is given up (tryEmitConsumedMoveOnly).
    private func isConsumedPlace(_ id: Int32) -> Bool {
        let n = body[stripped(id)]
        return n.kind == .load && (isMoveOnly(type(stripped(id))) || isOfWrapped(id))
    }

    private func delayedArgument(_ a: SgnArg, _ t: BridgedType, _ c: BridgedArgumentConvention) throws(SgnError) -> SgnValue {
        if case .node(let id) = a, isConsumed(c), isConsumedPlace(id) {
            let v = try addressOf(try lvalue(stripped(id), .addressConsume))
            return t.isAddress() ? v : managed(try unwrapped(try loadAsIs(v.value!, take: true)))
        }
        if case .place(let l) = a {
            let here = location
            defer { location = here }
            move(to: l.place)
            return try addressOf(l, as: t)
        }
        if case .node(let id) = a, isBorrowedPlace(id) {
            let v = try borrowedValue(try lvalue(stripped(id), t.isAddress() ? .borrowedAddress : .borrowedObject))
            // The move checker turns the copy into a borrow.
            // Memory for a value that is only lent: for as long as the access.
            if !v.isAddress, t.isAddress(), !v.hasCleanup, v.type.isMoveOnly() { return try adjusted(try inMemory(v, untilThen: true), t, c) }
            if v.isAddress, !t.isAddress(), [.load, .forceValue].contains(body[stripped(id)].kind) { return try formal(managed(try loadAsIs(v.value!))) }
            return try adjusted(v, t, c)
        }
        // A pointer's access lasts until the call is over.
        return try argument(a, t, c, isDelayed: true)
    }

    func isConsumed(_ c: BridgedArgumentConvention) -> Bool { c == .Direct_Owned || c == .Indirect_In }

    /// The type for a closure that becomes a `t`: a function, or one in an optional.
    func functionInside(_ t: BridgedType) -> BridgedType? {
        var p = t.getObjectType()
        while p.ast.isOptional() { p = p.getEnumCasePayload(someIndex, fb) }
        return p.ast.isLoweredFunction() ? t.getObjectType() : nil
    }

    /// The value for one SIL parameter.
    func argument(_ a: SgnArg, _ t: BridgedType, _ c: BridgedArgumentConvention, isDelayed: Bool = false, isPart: Bool = false, isElement: Bool = false, isErased: Bool = false, place: Value? = nil) throws(SgnError) -> SgnValue {
        let v: SgnValue
        switch a {
        case .value(let r):
            // Another abstraction: the memory comes first, a tuple's before the tuple.
            var to: SgnAddressInit?
            if t.isAddress(), t.getObjectType().sgnIsTuple, isTuple(r.type), isLoadable(t), t.getObjectType() != lowered(r.type).getObjectType(), r.values.count == leafCount(r.type) { to = try temporaryInit(t.getObjectType()) }
            var x = try single(r)
            let isStored = t.isAddress() && !x.isAddress && x.value != nil && x.type != t.getObjectType() && !t.sgnIsTuple && isLoadable(t)
            if isStored { to = try temporaryInit(t.getObjectType()) }
            // An initialiser's own parameter that it passes on is lent for the call.
            if let a = x.value as? FunctionArgument, !x.hasCleanup, a.bridged.getOwnership() == .Owned {
                let b = try beginBorrow(a)
                push(.endBorrow(b))
                x = SgnValue(b)
            } else if let a = x.value as? TupleInst, !x.hasCleanup, isTuple(r.type) {
                // A tuple of parameters that an inherited initialiser passes on: a copy, taken apart.
                if !isTrivial(a), a.bridged.getOwnership() == .Owned {
                    let b = try beginBorrow(a)
                    push(.endBorrow(b))
                    x = managed(try copy(b))
                }
                x = try single(try rvalue(r.type, x))
            }
            if let to {
                // A tuple as a whole.
                try to.store(self, try plusOne(try converted(x, t)), isInit: true)
                try to.finish(self)
                return to.managed
            }
            v = x
        case .place(let l):
            let here = location
            defer { location = here }
            move(to: l.place)
            if c == .Indirect_Inout || c == .Indirect_InoutAliasable { return try addressOf(l) }
            // An iterator whose `next` isn't `mutating`, as a class's.
            v = try single(try load(SgnLValue(parts: l.parts, kind: .ownedObject, type: l.type), .none))
        case .node(let id):
            var want = isConsumed(c) ? SgnWant.none : .guaranteed
            if t.isAddress(), t.ast.isLoweredFunction() || t.ast.isOptional() || t.ast.node.kind == .metatype || t.getObjectType().sgnIsTuple, t.getObjectType() != lowered(type(id)) {
                // Another abstraction: the memory comes first.
                let to = try temporaryInit(t.getObjectType())
                try emit(id, as: t, to)
                return SgnValue(to.to, to.cleanup)
            }
            // The other elements are ignored once this one has been converted.
            if isPart, !t.isAddress(), body[stripped(id)].kind == .tupleElement, functionInside(t) != nil, t != lowered(type(id)) {
                let held = SgnResultInit()
                try emit(id, as: t, held)
                guard let v = held.value else { throw error("internal error: no value for a case", id) }
                return v
            }
            // A closure that becomes an existential is one of its own type first.
            if !isErased { want.function = functionInside(t) }
            // An optional that is made here holds what is converted already, a tuple too.
            if want.function == nil, !t.isAddress(), t.ast.isOptional(), body[stripped(id)].kind == .injectIntoOptional, t != lowered(type(id)) { want.function = t }
            // What a function gives as it is stored isn't converted to and fro.
            if isElement, !t.isAddress(), t.sgnIsTuple, t != lowered(type(id)) { want.kept = t; want.place = place }
            want.isPart = isPart
            if isPart, !t.isAddress(), t.sgnIsTuple || t.ast.isMetatypeType(), want.function == nil { want.kept = t }
            // What a conversion needs ends with it, but not an element's of a literal.
            if isConsumed(c), !isDelayed, !isElement, !isPart, !t.isAddress(), want.function != nil, t != lowered(type(id)) {
                let r = want
                return try preserving { () throws(SgnError) in try self.adjusted(try self.single(try self.emit(id, r)), t, c) }
            }
            // The same for one that is only lent, unless it can't be kept (emitConvertedArgument).
            if !isConsumed(c), !isElement, want.function != nil, !t.isAddress(), t != lowered(type(id)), !t.ast.isNoEscapeFunction() {
                let r = want
                return try preserving { () throws(SgnError) in
                    let x = try self.single(try self.emit(id, r))
                    let isThunk = !x.isAddress && x.value != nil && x.type.ast.isLoweredFunction() && !self.isCompatible(x.type.ast, t.ast)
                    return try self.adjusted(isThunk ? try self.plusOne(x) : x, t, c)
                }
            }
            if isConsumed(c) || isDelayed { v = try single(try emit(id, want)) } else {
                let r = want
                v = try evaluation { () throws(SgnError) in
                    let x = try self.single(try self.emit(id, r))
                    // One that is converted is taken over by that.
                    return !x.isAddress && x.value != nil && x.type.ast.isLoweredFunction() && t.ast.isLoweredFunction() && x.type.getObjectType() != t.getObjectType() ? try self.plusOne(x) : x
                }
            }
        }
        let place = location, end = ending
        defer { location = place; ending = end }
        if e.isKeepingSources, case .node(let id) = a, body[stripped(id)].kind != .defaultArgument { if id == sequence { move(to: body[id].start) } else { locate(id) } }
        return try adjusted(v, t, c)
    }
    /// In the form that the parameter has.
    func adjusted(_ v: SgnValue, _ t: BridgedType, _ c: BridgedArgumentConvention) throws(SgnError) -> SgnValue {
        var v = try converted(v, t)
        if isConsumed(c) { v = try plusOne(v) }
        if t.isAddress() { return try materialize(v) }
        if let x = v.value, isWrapped(x), !x.bridged.getType().isAddress() { return v }
        guard let value = v.value, value.bridged.getType().isAddress() else { return v }
        if isConsumed(c) { return managed(try load(try forward(v), take: v.hasCleanup)) }
        return try load(value, .guaranteed, isGuaranteed: true)
    }

    // MARK: Results

    private func slots(_ pattern: SwlType, _ t: SwlType, _ f: NsilFunctionInfo, _ at: inout Int, _ addresses: inout Int, _ all: [BridgedType], _ want: SgnInit?, _ out: inout [SgnResultSlot], _ groups: inout [SgnResultGroup]) throws(SgnError) {
        if isTuple(pattern) {
            // Its elements go straight to where they belong (TupleInitializationResultPlan).
            let parts = try want?.split(self, t)
            for (i, (p, x)) in zip(types.tupleElements(pattern), types.tupleElements(t)).enumerated() {
                try slots(p.type, x.type, f, &at, &addresses, all, parts?[i], &out, &groups)
            }
            if let want { groups.append(SgnResultGroup(end: out.count, to: want, type: t, isSplit: parts != nil)) }
            return
        }
        guard at < f.results.count else { throw error("internal error: a result too many") }
        let r = f.results[at]
        at += 1
        var s = SgnResultSlot(type: t)
        s.isOwned = r.convention == .Owned || r.convention == .Indirect
        s.to = want
        if r.convention == .Indirect {
            let st = all[addresses]
            addresses += 1
            if let i = want, try i.room(self) == st.getObjectType() {
                s.isInContext = true
            } else {
                let a = try temporary(st)
                s.address = st.isMoveOnly() ? try markUnresolved(a, 1) : a
            }
        }
        out.append(s)
    }

    /// The value in the form that a value of the formal type has by itself.
    /// `kept`: also as this type.
    func natural(_ v: SgnValue, _ t: SwlType, kept: BridgedType? = nil) throws(SgnError) -> SgnValue {
        guard let value = v.value else { return v }
        let own = lowered(t), have = value.bridged.getType()
        var v = v
        if have.isAddress(), isLoadable(have) {
            v = v.hasCleanup ? managed(try load(try forward(v), take: true)) : isTrivial(have) ? SgnValue(try load(value)) : managed(try load(value))
        }
        if let kept, v.type == kept { return v }
        return try converted(v, own)
    }

    // MARK: Applying

    /// The function of a call; made last.
    func function(_ c: SgnCallee, _ me: SgnValue?) throws(SgnError) -> Value {
        switch c.target {
        case .value(let v):
            guard v.hasCleanup, let value = v.value else { return v.value! }
            let b = try beginBorrow(value)
            access(.endBorrow(b))
            return b
        case .constant(let k): return try functionRef(e.function(k))
        case .classMethod(let k), .superMethod(let k):
            guard let me = me?.value else { throw unsupported("a method that is called through its type") }
            var isSuper = false
            if case .superMethod = c.target { isSuper = true }
            var s = NsilInstSpec(isSuper ? .superMethodInst : .classMethodInst)
            s.operands = [me]; s.member = e.member(k); s.types = [BridgedType(c.type)]
            return try value(s)
        case .witness(let k, let t):
            guard let proto = e.decl(k).parent else { throw error("internal error: not a requirement") }
            var s = NsilInstSpec(.witnessMethodInst)
            let lookup = formal(t)
            s.member = e.member(k); s.formalTypes = [lookup]; s.types = [BridgedType(c.type)]
            s.conformances = [e.conformance(lookup, proto)]
            if !s.conformances[0].isValid() { throw error("internal error: \(sema.text(t)) doesn't conform to \(types.text(proto.name))") }
            return try value(s)
        }
    }

    /// The call itself: the results that are returned directly. `values` in the order of
    /// the parameters.
    private func raw(_ f: Value, _ c: SgnCallee, _ t: BridgedASTType, _ indirect: [Value], _ values: [SgnValue], _ isCoroutine: Bool = false, isNoThrow: Bool = false) throws(SgnError) -> [Value] {
        let info = t.node.function!
        var operands = [f] + indirect
        for (i, v) in values.enumerated() {
            let isGiven = isConsumed(info.parameters[i].convention)
            let x = !isGiven && v.hasCleanup && isWrapped(v.value!) ? try borrowed(v) : v
            operands.append(try unwrapped(isGiven ? try forward(x) : x.value!))
        }
        var s = NsilInstSpec(isCoroutine ? .beginApplyInst : .applyInst)
        s.substitutions = c.substitutions
        try e.useConformances(c.substitutions)
        if info.errorResult != nil {
            s.kind = .tryApplyInst
            s.operands = operands
            let normal = makeBlock(), failure = try errorBlock(info, t, isNoThrow, info.errorResult!.convention == .Indirect ? indirect.last : nil)
            s.successors = [normal, failure]
            try add(s)
            block = normal
            let r = nsilResultType(t, module.hasLoweredAddresses)
            return [argument(normal, r)]
        }
        s.operands = operands
        if isCoroutine { return Array(try add(s).results) }
        s.types = [nsilResultType(t, module.hasLoweredAddresses)]
        return [try value(s)]
    }

    func call(_ c: SgnCallee, _ me: SgnArg?, _ args: [SgnArg], _ result: SwlType, _ want: SgnWant, functionFirst: Bool = false, isNoThrow: Bool = false) throws(SgnError) -> SgnRValue {
        let t = c.type.nsilSubstGenericArgs(c.substitutions), info = t.node.function!
        return try evaluation { () throws(SgnError) -> SgnRValue in
            let known = functionFirst ? try function(c, nil) : nil
            // What a local function captures comes last, but is looked up first, and is lent
            // for longer than the call.
            let held = try captured(c.captures, isImmediate: true)
            var out: [SgnResultSlot] = [], groups: [SgnResultGroup] = [], at = 0, addresses = 0
            let all = nsilArgumentTypes(t, module.hasLoweredAddresses)
            try slots(c.shape.result, result, info, &at, &addresses, all, isNever(result) ? nil : want.initialization, &out, &groups)
            let depth = cleanups.count, access = accesses.count
            let values = try arguments(c, t, me, args, captured: held)
            let f: Value
            // A function that is a value is lent after that.
            var failed: Value?
            if case .value = c.target, let r = info.errorResult, r.convention == .Indirect { failed = try errorAddress(all[addresses]) }
            var indirect: [Value] = [], isValue = false
            if case .value = c.target { isValue = true }
            // One that is a value is lent after that, too.
            if isValue { for s in out { if let a = s.isInContext ? try s.to!.address(self) : s.address { indirect.append(a) } } }
            if let known { f = known } else { f = try function(c, c.shape.me == nil ? nil : values[values.count - 1 - c.captures.count]) }
            if !isValue { for s in out { if let a = s.isInContext ? try s.to!.address(self) : s.address { indirect.append(a) } } }
            if let failed { indirect.append(failed) } else if let r = info.errorResult, r.convention == .Indirect { indirect.append(try errorAddress(all[addresses])) }
            let place = location
            if case .node(let id)? = me, id == sequence { move(to: body[id].start) }
            let made = try raw(f, c, t, indirect, values, isNoThrow: isNoThrow)
            location = place
            try endAccesses(to: access)
            try popCleanups(to: depth)
            return try self.received(made, info, out, groups, result, want)
        }
    }
    /// What a call returned, put where it is wanted. Apart from the call, whose frame is on the
    /// stack for each call in a call's arguments.
    @inline(never)
    private func received(_ made: [Value], _ info: NsilFunctionInfo, _ out: [SgnResultSlot], _ groups: [SgnResultGroup], _ result: SwlType, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        // The direct results in one piece or in parts.
        let direct = info.results.filter { $0.convention != .Indirect }.count
        var parts: [Value] = made
        if direct == 0 { parts = [] } else if direct > 1 {
            var s = NsilInstSpec(.destructureTupleInst)
            s.operands = made
            let tt = made[0].bridged.getType()
            s.types = (0..<direct).map { tt.getTupleElementType($0) }
            parts = Array(try add(s).results)
        }
        var leaves: [SgnValue] = [], next = 0, group = 0
        func close(_ i: Int) throws(SgnError) {
            while group < groups.count, groups[group].end <= i {
                let g = groups[group]
                group += 1
                if g.isSplit { try g.to.finish(self); continue }
                try into(try plusOne(SgnRValue(g.type, leaves)), g.to)
                leaves = []
            }
        }
        // All of them are held before the first goes anywhere: that may be the way out.
        var results: [SgnValue] = []
        for s in out where s.address == nil && !s.isInContext {
            guard next < parts.count else { throw error("internal error: a result is missing") }
            let d = parts[next]
            next += 1
            results.append(s.isOwned ? managed(d) : isTrivial(d) ? SgnValue(d) : managed(try copy(d)))
        }
        next = 0
        try close(0)
        for (i, s) in out.enumerated() {
            var v: SgnValue
            if s.isInContext { try s.to?.finish(self); try close(i + 1); continue }
            if let a = s.address {
                v = isTrivial(a) ? SgnValue(a) : SgnValue(a, push(.destroy(a)))
            } else {
                v = results[next]
                next += 1
            }
            v = try natural(v, s.type, kept: (s.to as? SgnConvertedInit)?.type.getObjectType() ?? want.kept ?? want.function)
            // It goes where it is wanted before the accesses around the call end.
            if let i = s.to { try i.store(self, v, isInit: true); try i.finish(self) } else if out.count == 1, v.type.sgnIsTuple, v.type == want.kept {
                if let to = want.place {
                    try store(try forward(try plusOne(v)), to)
                    return .inContext
                }
                leaves = [v]
            } else { leaves += try rvalue(s.type, v).values }
            try close(i + 1)
        }
        if want.initialization != nil, !isNever(result) { return .inContext }
        return SgnRValue(result, leaves)
    }
    func isNever(_ t: SwlType) -> Bool { t == types.never }

    /// The bare call, with arguments as the function takes them and memory for its results.
    func apply(_ c: SgnCallee, _ values: [SgnValue], _ indirect: [Value], function given: Value? = nil) throws(SgnError) -> [Value] {
        let t = c.type.nsilSubstGenericArgs(c.substitutions), info = t.node.function!
        var rooms = indirect
        if let r = info.errorResult, r.convention == .Indirect { rooms.append(try errorAddress(nsilArgumentTypes(t, module.hasLoweredAddresses)[indirect.count])) }
        let f = if let given { given } else { try function(c, values.last) }
        return try raw(f, c, t, rooms, values)
    }
    func beginApply(_ c: SgnCallee, _ values: [SgnValue]) throws(SgnError) -> ([SgnValue], SgnCleanupHandle) {
        let t = c.type.nsilSubstGenericArgs(c.substitutions), info = t.node.function!
        let made = try raw(try function(c, values.last), c, t, [], values, true)
        guard let token = made.last else { throw error("internal error: a coroutine without a token") }
        let end = push(.abortOrEndApply(token, []))
        var out: [SgnValue] = []
        for (v, y) in zip(made, info.yields) { out.append(SgnValue(v, isLValue: y.convention == .Indirect_Inout)) }
        return (out, end)
    }

    /// `begin_apply`: what it yields and the cleanup that ends it.
    func callCoroutine(_ c: SgnCallee, _ me: SgnArg?, _ args: [SgnArg]) throws(SgnError) -> ([SgnValue], SgnCleanupHandle) {
        let t = c.type.nsilSubstGenericArgs(c.substitutions), info = t.node.function!
        // The arguments live as long as the access: they are lent.
        var values = try arguments(c, t, me, args, captured: try captured(c.captures, isImmediate: true))
        for (i, v) in values.enumerated() where v.hasCleanup && !v.isAddress && !isConsumed(info.parameters[i].convention) { values[i] = try borrowed(v) }
        let f = try function(c, c.shape.me == nil ? nil : values[values.count - 1 - c.captures.count])
        let made = try raw(f, c, t, [], values, true)
        guard let token = made.last else { throw error("internal error: a coroutine without a token") }
        let end = push(.abortOrEndApply(token, []))
        var out: [SgnValue] = []
        var lent: [Value] = []
        for (v, y) in zip(made, info.yields) {
            let isInout = y.convention == .Indirect_Inout
            if !v.bridged.getType().isMoveOnly() { out.append(SgnValue(v, isLValue: isInout)); continue }
            if v.bridged.getType().isAddress() { out.append(SgnValue(try markUnresolved(v, isInout ? 1 : 2), isLValue: isInout)); continue }
            let b = try beginBorrow(try markUnresolved(try copy(v), 2))
            lent.append(b)
            out.append(SgnValue(b))
        }
        if !lent.isEmpty { cleanups[Int(end.index)].action = .abortOrEndApply(token, lent) }
        return (out, end)
    }

    /// The place that a `borrow` or `mutate` accessor gives (applyBorrowMutateAccessor).
    func callPlace(_ c: SgnCallee, _ me: SgnArg?, _ args: [SgnArg]) throws(SgnError) -> SgnValue {
        let t = c.type.nsilSubstGenericArgs(c.substitutions), isMutable = t.node.function!.results.first?.convention == .Inout
        var values = try arguments(c, t, me, args, captured: [])
        // What is lent has to be the thing itself, not a copy that is looked after here.
        if let at = values.indices.last, let v = values[at].value, !v.bridged.getType().isAddress() {
            if v.bridged.getType().isMoveOnly() { values[at] = SgnValue(checkedCopySource(v), values[at].cleanup) }
            if values[at].value is LoadBorrowInst, t.node.function!.results.first?.convention == .Guaranteed {
                values[at] = SgnValue(try simple(.uncheckedOwnershipInst, [values[at].value!], v.bridged.getType()), values[at].cleanup)
            }
        }
        for v in values where v.hasCleanup { accesses.append(SgnAccess(cleanup: v.cleanup, place: location)) }
        let f = try function(c, c.shape.me == nil ? nil : values[values.count - 1 - c.captures.count])
        guard let v = try raw(f, c, t, [], values).first else { throw error("internal error: an accessor without a result") }
        if !v.bridged.getType().isAddress() { return v.bridged.getType().isMoveOnly() ? try formal(managed(try markUnresolved(try copy(v), 2))) : SgnValue(v) }
        return SgnValue(v.bridged.getType().isMoveOnly() ? try markUnresolved(v, isMutable ? 3 : 2) : v, isLValue: true)
    }

    /// lookThroughMoveOnlyCheckerPattern
    func checkedCopySource(_ v: Value) -> Value {
        let m = (v as? BeginBorrowInst)?.borrowedValue ?? v
        if let mark = m as? MarkUnresolvedNonCopyableValueInst, let c = mark.operand.value as? CopyValueInst { return c.fromValue }
        return v
    }

    // MARK: Errors

    /// Memory for an error that is thrown indirectly; it isn't a part of the arguments.
    private func errorAddress(_ t: BridgedType) throws(SgnError) -> Value {
        return try temporary(t)
    }

    /// Where a call goes that throws (getTryApplyErrorDest).
    /// `isNoThrow`: one that could throw by its type but doesn't here. `address`: where the
    /// function leaves an error that is thrown indirectly.
    private func errorBlock(_ info: NsilFunctionInfo, _ t: BridgedASTType, _ isNoThrow: Bool, _ address: Value?) throws(SgnError) -> BasicBlock {
        let b = makeBlock(postmatter: true), r = info.errorResult!
        let et = BridgedType(r.type.getRawType().substLowered(info.patternSubstitutions))
        let isIndirect = r.convention == .Indirect
        let isNever = et.ast.node.kind == .nominal && et.ast.node.decl.obj == e.type(types.never).node.decl.obj
        try at(b, postmatter: true) { () throws(SgnError) in
            let v: SgnValue? = isIndirect ? nil : SgnValue(self.argument(b, et))
            guard !isNever, !isNoThrow, self.throwDest != nil else { return try self.unreachable() }
            if let v { try self.rethrow(v.value!, isAddress: false) } else if let address { try self.rethrow(address, isAddress: true) } else { throw self.error("internal error: an error without a place") }
        }
        return b
    }

    /// Hands an error to the `catch` or the caller; the value is given up.
    func rethrow(_ v: Value, isAddress: Bool) throws(SgnError) {
        guard let d = throwDest else { return try unreachable() }
        thrownAt = ending
        let t = v.bridged.getType()
        if let to = throwAddress {
            if to === v { return try branchThroughCleanups(d, [], isUnwind: true) }
            var value = v
            if t.getObjectType() != to.bridged.getType().getObjectType() {
                let isThunk = f.nsilThunkKind != .IsNotThunk
                value = try erased(v, to.bridged.getType().getObjectType(), into: isThunk ? to : nil)
                if isThunk { return try branchThroughCleanups(d, [], isUnwind: true) }
            }
            if value.bridged.getType().isAddress() {
                // A thunk loads it first, which for this one means another copy (emitApplyWithRethrow).
                if f.nsilThunkKind != .IsNotThunk {
                    value = try scope { () throws(SgnError) in
                        let own = try self.temporary(value.bridged.getType().getObjectType())
                        try self.copyAddr(value, own, take: true, initialize: true)
                        try self.copyAddr(own, to, take: true, initialize: true)
                        return own
                    }
                } else { try copyAddr(value, to, take: true, initialize: true) }
                return try branchThroughCleanups(d, [], isUnwind: true)
            }
            // A thunk stores a value at once, other functions last.
            if f.nsilThunkKind != .IsNotThunk {
                try store(value, to)
                return try branchThroughCleanups(d, [], isUnwind: true)
            }
            try emitCleanups(to: d.depth, isUnwind: true)
            try store(value, to)
            return try branch(d.block)
        }
        if d.discards {
            // One in memory, whatever its type.
            if t.isAddress(), isTrivial(v) { _ = try builder().createDestroyAddr(v.bridged) } else { try destroy(v) }
            return try branchThroughCleanups(d, [], isUnwind: true)
        }
        // A temporary's room is freed on the way.
        let want = d.block.arguments.first?.bridged.getType()
        let value = if let want, want != t.getObjectType() { try erased(v, want) } else if t.isAddress() { try load(v, take: true) } else { v }
        try branchThroughCleanups(d, d.block.arguments.isEmpty ? [] : [value], isUnwind: true)
    }
    /// An error as an `any Error`; one in memory is taken from there. `place`: where it is stored.
    func erased(_ v: Value, _ to: BridgedType, into place: Value? = nil) throws(SgnError) -> Value {
        guard to.ast.isExistential(), !v.bridged.getType().ast.isExistential() else { throw error("internal error: an error of another type") }
        var s = NsilInstSpec(.allocExistentialBoxInst)
        let concrete = v.bridged.getType().ast
        s.types = [to]; s.formalTypes = [concrete]
        s.conformances = concrete.canonical.collectExistentialConformances(to.getCanType()).conformances
        return try scope { () throws(SgnError) in
            let a = try self.temporary(to)
            var v = v
            if v.bridged.getType().isAddress() {
                if !self.isLoadable(v.bridged.getType()) {
                    let own = try self.temporary(v.bridged.getType().getObjectType())
                    try self.copyAddr(v, own, take: true, initialize: true)
                    v = own
                } else { v = try self.load(v, take: true) }
            }
            let box = try self.value(s)
            let p = try self.simple(.projectExistentialBoxInst, [box], v.bridged.getType().getAddressType())
            try self.store(box, a)
            if v.bridged.getType().isAddress() { try self.copyAddr(v, p, take: true, initialize: true) } else { try self.store(v, p) }
            let made = try self.load(a, take: true)
            if let place { try self.store(made, place) }
            return made
        }
    }

    // MARK: Expressions

    func emitCall(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let children = body.children(id), t = type(id)
        let args = children.dropFirst().map { SgnArg.node($0) }
        calls.append(id)
        defer { calls.removeLast() }
        return try apply(children[0], args, t, want, id)
    }

    /// Calls what the node `function` stands for.
    func apply(_ function: Int32, _ args: [SgnArg], _ t: SwlType, _ want: SgnWant, _ id: Int32) throws(SgnError) -> SgnRValue {
        let fn = stripped(function), node = body[fn], isNoThrow = body[id].thrown.isNone
        switch node.kind {
        case .declRef where sema.decls[Int(node.decl)].kind != .variable:
            let d = sema.decls[Int(node.decl)]
            if isBuiltin(d) { return try callBuiltin(d, arguments(fn), args, t, want) }
            if d.kind == .function { return try call(plain(d, arguments(fn)), nil, args, t, want, isNoThrow: isNoThrow) }
        case .dotSyntaxCall, .constructorRefCall:
            let parts = body.children(fn), r = stripped(parts[0]), base = parts[1]
            let ref = body[r]
            guard ref.decl >= 0 else { break }
            let d = sema.decls[Int(ref.decl)]
            if d.kind == .enumElement {
                try ignored(base, isMetatype: true)
                return try inject(d, args, t, want)
            }
            if d.kind == .function || d.kind == .initializer {
                // `super.f()`: the object as itself.
                let isSuper = ref.kind == .otherConstructorRef || ref.flags.contains(.viaSuper) || body[stripped(base)].kind == .superRef
                return try method(d, arguments(r), base, args, t, want, isSuper: isSuper, isDelegating: ref.kind == .otherConstructorRef, isNoThrow: isNoThrow)
            }
        case .dotSyntaxBaseIgnored:
            let parts = body.children(fn)
            try ignored(parts[0], isMetatype: types.kind(type(parts[0])) == .metatype)
            return try apply(parts[1], args, t, want, id)
        case .closure, .autoclosure:
            // One with a capture list is a value first (it is a CaptureListExpr).
            if body[fn].kind == .closure, !body.closures[Int(body[fn].value)].captureList.isEmpty { break }
            // Called where it is written: its captures are only lent.
            let k = try closure(fn, lowered(type(fn)))
            let c = callee(.constant(k), k, e.identity(owner))
            return try call(c, nil, args, t, want, isNoThrow: isNoThrow)
        default: break
        }
        let ft = type(fn)
        guard types.kind(ft) == .function else { throw error("internal error: a call of a value that isn't a function", id) }
        return try evaluation { () throws(SgnError) in
            var called = SgnWant.none
            called.isCalled = true
            let f = try single(try emit(function, called))
            return try call(callee(f, ft), nil, args, t, want, isNoThrow: isNoThrow)
        }
    }

    /// A function that isn't a member.
    func plain(_ d: SwlDecl, _ subs: [SwlType]) throws(SgnError) -> SgnCallee {
        if d.isLocal, d.isInTypeContext == false, let k = try localFunction(d) { return callee(.constant(k), k, subs) }
        resolveCaptures(of: d)
        var k = e.constant(.function, d)
        if let n = e.cName(d), !n.isDefined || e.isOnlyC(d) { k.isForeign = true }
        return callee(.constant(k), k, subs)
    }

    /// Whether calls go through the class's table (getMethodDispatch).
    func isDispatched(_ d: SwlDecl) -> Bool { d.parent?.kind == .class && !isFinal(d) && !e.isOnlyForProtocol(d) }

    /// A method on something that is already at hand.
    func callMethod(_ d: SwlDecl, _ subs: [SwlType], _ base: SgnArg, _ args: [SgnArg], _ t: SwlType, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let k = e.constant(.function, d)
        let target: SgnCallee.Target = d.parent?.kind == .protocol ? .witness(k, subs[0]) : isDispatched(d) ? .classMethod(k) : .constant(k)
        return try call(callee(target, k, subs), base, args, t, want)
    }

    private func method(_ d: SwlDecl, _ subs: [SwlType], _ base: Int32, _ args: [SgnArg], _ t: SwlType, _ want: SgnWant,
                        isSuper: Bool, isDelegating: Bool, isNoThrow: Bool) throws(SgnError) -> SgnRValue {
        let owner = d.parent?.selfNominal
        if d.kind == .initializer {
            if owner?.kind == .protocol, d.parent?.kind == .protocol {
                let k = e.constant(.allocator, d)
                if isDelegating, let own = allocatorMetatype {
                    return try call(callee(.witness(k, subs[0]), k, subs), .value(SgnRValue(types.metatype(subs[0]), SgnValue(own))), args, t, want, isNoThrow: isNoThrow)
                }
                return try call(callee(.witness(k, subs[0]), k, subs), .node(base), args, t, want, isNoThrow: isNoThrow)
            }
            if isDelegating, owner?.kind == .class { return try delegate(d, subs, base, args, t, want, isNoThrow: isNoThrow) }
            let k = e.constant(.allocator, d)
            if isDelegating {
                // `self.init` of a value type makes a new one.
                guard let own = allocatorMetatype else { throw error("internal error: `self.init` without a type", base) }
                let m = SgnRValue(types.metatype(sema.substitute(sema.selfType(of: owner!), sema.contextParams(of: d), subs)), SgnValue(own))
                return try call(callee(.constant(k), k, subs), .value(m), args, t, want, isNoThrow: isNoThrow)
            }
            // An initialiser isn't `final` in a final class.
            let isDynamic = d.parent?.kind == .class && d.modifiers.contains(.required) && !isStaticMetatype(base)
            return try call(callee(isDynamic ? .classMethod(k) : .constant(k), k, subs), .node(base), args, t, want, isNoThrow: isNoThrow)
        }
        let k = e.constant(.function, d)
        if d.parent?.kind == .protocol { return try call(callee(.witness(k, subs[0]), k, subs), .node(base), args, t, want, isNoThrow: isNoThrow) }
        // `super` is an object of its own for the call.
        if isSuper { return try call(callee(.constant(k), k, subs), .value(try emit(base, .none)), args, t, want, isNoThrow: isNoThrow) }
        return try call(callee(isDispatched(d) ? .classMethod(k) : .constant(k), k, subs), .node(base), args, t, want, isNoThrow: isNoThrow)
    }
    private func isStaticMetatype(_ id: Int32) -> Bool {
        let s = stripped(id)
        return body[s].kind == .typeRef || body[s].kind == .dotSelf && isStaticMetatype(body.child(s, 0))
    }

    // MARK: Cases of enums

    /// A case with its payload (emitInjectEnum).
    func inject(_ d: SwlDecl, _ args: [SgnArg], _ t: SwlType, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        guard let i = e.caseIndex(d) else { throw error("internal error: no such case") }
        let et = lowered(t)
        guard e.payloadType(d) != nil, !args.isEmpty else {
            if isLoadable(et) { return SgnRValue(t, managed(try enumValue(et, i, nil))) }
            let v = try buffer(et, want) { (a) throws(SgnError) in try self.injectEnum(a, i) }
            return try rvalue(t, v)
        }
        let isIndirect = e.isIndirect(d)
        let pt = et.getEnumCasePayload(i, fb)
        if isIndirect {
            let box = try value({ var s = NsilInstSpec(.allocBoxInst); s.types = [pt]; return s }())
            let h = push(.deallocBox(box))
            let a = try value({ var s = NsilInstSpec(.projectBoxInst); s.operands = [box]; s.types = [BridgedType.getBoxFieldType(pt.getCanType(), 0, fb).getAddressType()]; return s }())
            try payload(args, d, into: a)
            try forward(h)
            if isLoadable(et) { return SgnRValue(t, managed(try enumValue(et, i, box))) }
            let v = try buffer(et, want) { (a) throws(SgnError) in
                try self.store(box, try self.enumPayload(.initEnumDataAddrInst, a, i))
                try self.injectEnum(a, i)
            }
            return try rvalue(t, v)
        }
        if isLoadable(et) {
            let v = try payload(args, d, pt)
            return SgnRValue(t, managed(try enumValue(et, i, v)))
        }
        let v = try buffer(et, want) { (a) throws(SgnError) in
            let p = try self.enumPayload(.initEnumDataAddrInst, a, i)
            if self.isLoadable(pt) { try self.store(try self.payload(args, d, pt), p) } else { try self.payload(args, d, into: p) }
            try self.injectEnum(a, i)
        }
        return try rvalue(t, v)
    }
    /// The payload as a value.
    private func payload(_ args: [SgnArg], _ d: SwlDecl, _ pt: BridgedType) throws(SgnError) -> Value {
        let isTupled = pt.ast.node.kind == .tuple && (args.count > 1 || !sema.params(of: d)[0].label.isEmpty)
        var parts: [SgnValue] = [], values: [Value] = []
        for (k, a) in args.enumerated() {
            parts.append(try argument(a, isTupled ? pt.getTupleElementType(k) : pt, .Direct_Owned, isPart: true))
        }
        for p in parts { values.append(try forward(p)) }
        return isTupled ? try tuple(values, pt) : values[0]
    }
    private func payload(_ args: [SgnArg], _ d: SwlDecl, into a: Value) throws(SgnError) {
        let t = a.bridged.getType()
        let isTupled = t.ast.node.kind == .tuple && (args.count > 1 || !sema.params(of: d)[0].label.isEmpty)
        var places: [Value] = []
        guard isTupled else { return try emit(args[0], original: a) }

        for k in args.indices { places.append(try tupleElementAddr(a, k)) }
        // What is there already goes if a later one throws.
        let held = places.map { isTrivial($0) ? .none : push(.destroy($0), .dormant) }
        for (k, x) in args.enumerated() {
            try emit(x, original: places[k])
            if held[k].index >= 0 { try set(held[k], .active) }
        }
        for h in held where h.index >= 0 { try set(h, .dead) }
    }
    /// Into memory of a type that is another abstraction of the value's own, converted on the way.
    func emit(_ id: Int32, as t: BridgedType, _ to: SgnInit, isReturned: Bool = false) throws(SgnError) {
        var want = SgnWant(function: functionInside(t))
        want.kept = t.getObjectType()
        // What is loaded is converted before its object goes.
        if isReturned, body[id].kind == .load { return try emit(id, into: SgnConvertedInit(to, t), kept: want.kept, function: want.function) }
        if !t.sgnIsTuple {
            let i = SgnConvertedInit(to, t)
            want.initialization = i
            let w = want
            return try evaluation { () throws(SgnError) in
                let v = try self.emit(id, w)
                if !v.isInContext { try self.into(try self.plusOne(v), i) }
            }
        }
        if !isReturned || body[stripped(id)].kind == .tupleElement { want.place = try to.address(self) }
        let w = want
        try evaluation { () throws(SgnError) in
            let r = try self.emit(id, w)
            if r.isInContext { return try to.finish(self) }
            let isWhole = r.values.count == 1 && r.values[0].type == t.getObjectType()
            let v = try self.plusOne(try self.converted(try self.single(r), t))
            guard isWhole || isReturned || self.body[self.stripped(id)].kind == .call, let a = try to.address(self) else { return try self.into(try self.rvalue(self.type(id), v), to) }
            try self.store(try self.forward(v), a)
            try to.finish(self)
        }
    }
    /// Into memory whose type may be more abstract than the value's own.
    func emit(_ a: SgnArg, original to: Value, isElement: Bool = false) throws(SgnError) { try emit(a, original: SgnAddressInit(to), isElement: isElement) }
    /// `isValue`: a variable's value is loaded first (emitRValueAsOrig), not copied from there to here.
    func emit(_ a: SgnArg, original i: SgnInit, isElement: Bool = false, isValue: Bool = false) throws(SgnError) {
        guard let t = try i.room(self) else { throw error("internal error: no memory for a value") }
        switch a {
        case .node(let id):
            if lowered(type(id)).getObjectType() == t {
                if !isValue || body[id].kind != .load { return try emit(id, into: i) }
                let v = try emit(id, SgnWant(i))
                if !v.isInContext { try into(try plusOne(v), i) }
                return
            }
            if isElement, !isValue, !t.sgnIsTuple { return try emit(id, as: t, i) }
            let v = try argument(a, t, .Direct_Owned, isElement: isElement, isErased: isElement && isValue, place: isElement && !isValue ? try i.address(self) : nil)
            if v.isInContext { return try i.finish(self) }
            // An element of a literal that has been converted is put there in pieces.
            if isElement, !isValue, v.value is TupleInst, body[stripped(id)].kind != .call { return try into(try rvalue(type(id), v), i) }
            try i.store(self, v, isInit: true)
        case .value(let r):
            let v = try converted(try single(r), t)
            if v.type.sgnIsTuple { return try into(try rvalue(r.type, v), i) }
            try i.store(self, v, isInit: true)
        case .place: throw error("internal error: a place as a value")
        }
        try i.finish(self)
    }

    // MARK: Library functions

    /// A function of the standard library that the language needs.
    func library(_ name: String, _ labels: [String]? = nil) throws(SgnError) -> SwlDecl {
        guard let d = e.libraryFunction(name) else { throw error("the standard library has no \(name)") }
        return d
    }
    func callLibrary(_ name: String, _ subs: [SwlType], _ args: [SgnValue], _ argTypes: [SwlType], _ result: SwlType) throws(SgnError) -> SgnRValue {
        let c = try plain(try library(name), subs)
        var a: [SgnArg] = []
        for (v, t) in zip(args, argTypes) { a.append(.value(SgnRValue(t, v))) }
        return try call(c, nil, a, result, .none, functionFirst: true)
    }

    /// An initialiser as `T(...)` calls it, for literals.
    func initialize(with d: SwlDecl, _ t: SwlType, _ args: [SgnRValue], _ result: SwlType, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let k = e.constant(.allocator, d), mt = types.metatype(t)
        let subs: [SwlType]
        if d.parent?.kind == .protocol {
            subs = [t]
            return try call(callee(.witness(k, t), k, subs), .value(try metatypeValue(mt)), args.map { .value($0) }, result, want)
        }
        subs = e.contextArguments(of: d, for: t)
        let c = try callee(.constant(k), k, subs)
        // An extension of a protocol wants to know the type at run time.
        let own = c.type.nsilSubstGenericArgs(c.substitutions).node.function!.parameters.last?.type.getRawType()
        let me = SgnRValue(mt, SgnValue(try metatype(own.map { $0.isMetatypeType() ? BridgedType($0) : lowered(mt) } ?? lowered(mt))))
        return try call(c, .value(me), args.map { .value($0) }, result, want)
    }
    func metatypeValue(_ t: SwlType) throws(SgnError) -> SgnRValue { SgnRValue(t, SgnValue(try metatype(lowered(t)))) }
}
