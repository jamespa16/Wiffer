// Expressions. SELF_HOST_ROADMAP.md SH9.
//
// After Swift's lib/SILGen/SILGenExpr.cpp and SILGenConvert.cpp (Apache License 2.0 with
// Runtime Library Exception; swift.org).

extension SgnFunction {
    /// The value of an expression, or where `want` has it.
    func emit(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        depth += 1
        let place = location, end = ending, outer = current, times = again
        defer { depth -= 1; location = place; ending = end; current = outer; again = times }
        if isTooDeep { throw error("expression nested too deeply", id) }
        (current, again) = (id, id == outer ? times + 1 : 0)
        if again > SgnFunction.maxAgain { throw error("internal error: this expression needs itself", id) }
        // What follows a call that doesn't return is still made, and removed later.
        if block == nil { block = makeBlock() }
        locate(id)
        try checkType(id)
        // What nests deeply in ordinary programs, with little on the stack; the rest has a large frame.
        switch body[id].kind {
        case .paren, .unsafeExpr, .tryExpr, .dotSelf, .coerce: return try emit(body.child(id, 0), want)
        case .call, .binary, .prefixUnary, .postfixUnary: return try emitCall(id, want)
        case .tuple: return try tuple(id, want)
        case .ternary: return try ternary(id, want)
        case .ifExpr, .switchExpr: return try statementValue(id, want)
        case .optionalEvaluation: return try optionalEvaluation(id, want)
        default: return try emitOther(id, want)
        }
    }
    @inline(never)
    private func emitOther(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let node = body[id], t = type(id)
        func child(_ i: Int = 0) -> Int32 { body.child(id, i) }
        switch node.kind {
        case .integerLiteral, .floatLiteral, .booleanLiteral, .stringLiteral, .magicLiteral: return try literal(id, want)
        case .nilLiteral:
            if object(t) != nil { return try nothing(t, want) }
            guard let d = e.literalInitializers(node, t, sema.signature(of: owner)).initializer else { throw unsupported("this nil literal", id) }
            return try initialize(with: d, t, [SgnRValue(.void, [])], t, want)
        case .interpolatedString:
            guard let d = e.literalInitializers(node, t, sema.signature(of: owner)).initializer else { throw error("internal error: no init(stringInterpolation:)", id) }
            let v = try emit(child(), .none)
            return try initialize(with: d, t, [v], t, want)
        case .tap: return try tap(id, want)
        case .declRef: return try reference(id, want)
        case .memberRef, .subscriptRef:
            return try evaluation { () throws(SgnError) in try self.load(try self.lvalue(id, .ownedObject, at: self.position(id)), want.afterSideEffects) }
        case .load:
            return try evaluation { () throws(SgnError) in try self.load(try self.lvalue(child(), .ownedObject, at: self.position(child())), want.afterSideEffects) }
        case .tupleElement where isLateLet(child()):
            return try evaluation { () throws(SgnError) in try self.load(try self.lvalue(id, .ownedObject, at: self.position(id)), want.afterSideEffects) }
        case .tupleElement:
            if let i = want.initialization {
                // The other elements are ignored one by one.
                let n = types.tupleElements(type(child())).count
                guard node.value >= 0, Int(node.value) < n else { throw error("internal error: no such element", id) }
                // Destroyed if a later element throws, unless whoever wants it sees to that.
                var i = i, held = SgnCleanupHandle.none
                if let plain = i as? SgnAddressInit, !plain.isVariable, plain.cleanup.index < 0, !isTrivial(plain.to) {
                    held = push(.destroy(plain.to), .dormant)
                    i = SgnAddressInit(plain.to, held)
                }
                let list = (0..<n).map { $0 == Int(node.value) ? i : SgnIgnored() }
                try emit(child(), into: SgnTupleInit(list))
                if held.index >= 0 { try set(held, .dead) }
                return .inContext
            }
            let form = (want.function ?? want.kept)?.getObjectType(), isConverted = form.map { $0 != lowered(t).getObjectType() } ?? false
            if want.isPart || isConverted {
                // The other elements are ignored one by one here, too; what is wanted is converted before they come.
                let n = types.tupleElements(type(child())).count, held = SgnResultInit()
                guard node.value >= 0, Int(node.value) < n else { throw error("internal error: no such element", id) }
                // A tuple is stored before they come.
                let to = isConverted && form!.sgnIsTuple ? want.place : nil
                let mine: SgnInit = isConverted ? SgnConvertedInit(to.map { SgnAddressInit($0) } ?? held, form!) : held
                let list: [SgnInit] = (0..<n).map { $0 == Int(node.value) ? mine : SgnIgnored() }
                try emit(child(), into: SgnTupleInit(list))
                if to != nil { return .inContext }
                if let v = held.value { return SgnRValue(t, v) }
                throw error("internal error: no value for a case", id)
            }
            let v = try emit(child(), want.ofProjection)
            let list = elements(v)
            guard node.value >= 0, Int(node.value) < list.count else { throw error("internal error: no such element", id) }
            return list[Int(node.value)]
        case .dotSyntaxBaseIgnored:
            try ignored(child(), isMetatype: types.kind(type(child())) == .metatype)
            return try emit(child(1), want)
        case .dotSyntaxCall, .constructorRefCall: return try unapplied(id, want)
        case .rebindSelf: return try rebindSelf(id)
        case .superRef: return SgnRValue(t, try upcast(try single(try reference(id, want)), lowered(t)))
        case .typeRef: return try metatypeValue(t)
        case .array:
            let t0 = types.kind(t), element = t0 == .nominal && types.payload(t) == sema.known("Array")?.id ? types.typeOperand(t, 0) : nil
            if t0 == .nominal, ["InlineArray", "_InlineArray"].contains(where: { sema.known($0)?.id == types.payload(t) }) { return SgnRValue(t, try preserving { () throws(SgnError) in try self.inlineArray(id, t) }) }
            guard let element else {
                // `init(arrayLiteral:)` gets an array.
                guard let d = e.literalInitializers(node, t, sema.signature(of: owner)).initializer, let proto = sema.known("ExpressibleByArrayLiteral"), let a = sema.associatedType(types.name("ArrayLiteralElement"), in: proto),
                      let array = sema.known("Array") else { throw unsupported("an array literal of another type", id) }
                let member = sema.memberType(a, of: t), x = sema.signature(of: owner)?.reduce(member) ?? member, at = types.nominal(array, [x])
                let v = SgnRValue(at, try preserving { () throws(SgnError) in try self.array(self.body.children(id).map { [$0] }, x, at) })
                return try initialize(with: d, t, [v], t, want)
            }
            return SgnRValue(t, try preserving { () throws(SgnError) in try self.array(self.body.children(id).map { [$0] }, element, t) })
        case .varargs: return SgnRValue(t, try preserving { () throws(SgnError) in try self.array(self.body.children(id).map { [$0] }, self.types.typeOperand(t, 0), t) })
        case .dictionary: return try dictionary(id, want)
        case .closure, .autoclosure:
            if let f = want.function, f != lowered(t), f.ast.node.function?.representation != .CFunctionPointer, lendsCopyable(id) {
                return SgnRValue(t, try closureAsWritten(id, as: f))
            }
            let k = try closure(id, want.function ?? lowered(t))
            return SgnRValue(t, try closureValue(k, e.identity(owner), t, want.function))
        case .assign:
            try assignment(id)
            return SgnRValue(.void, [])
        case .discardAssignment: throw error("internal error: `_` as a value", id)
        case .forceTry: return try forceTry(id, want)
        case .optionalTry: return try optionalTry(id, want)
        case .bindOptional:
            let from = lowered(type(child()))
            if isLoadable(from) { return try rvalue(t, try bindOptional(try single(try emit(child(), .none)))) }
            // Its memory comes before what it is made from.
            let room = try temporaryInit(from), v = try emit(child(), SgnWant(room))
            if !v.isInContext { try into(try plusOne(v), room) }
            return try rvalue(t, try bindOptional(room.managed))
        case .forceValue:
            var v = try single(try emit(child(), .none))
            if isMoveOnly(type(child())), !v.isAddress { v = try plusOne(v) }
            return try rvalue(t, try natural(try forced(v, isLValue: false, at: id), t))
        case .injectIntoOptional: return try some(t, want) { (w) throws(SgnError) in try self.emit(child(), w) }
        case .defaultArgument: return try defaultArgument(id, want)
        case .dynamicType: return try dynamicType(id)
        case .functionConversion:
            let inner = stripped(child()), wanted = want.function ?? lowered(t)
            // `{ $0 + $1 }` for a function of a tuple: taken apart by a thunk.
            if types.kind(type(inner)) == .function, types.functionParams(type(inner)).count != types.functionParams(t).count {
                if body[inner].kind == .autoclosure { return SgnRValue(t, try closureAsWritten(inner, as: wanted)) }
                return SgnRValue(t, try converted(try single(try emit(child(), SgnWant(zero: want.zero))), wanted))
            }
            if isFunctionReference(inner), wanted.ast.node.function?.representation != .CFunctionPointer {
                // By way of its own type and the one that the conversion is to.
                let v = try single(try emit(inner, SgnWant(zero: want.zero)))
                return SgnRValue(t, try converted(try converted(v, lowered(types.sgnEscaping(t))), wanted))
            }
            if body[inner].kind == .closure || body[inner].kind == .autoclosure, wanted.ast.node.function?.representation != .CFunctionPointer, !isSameButEffects(inner, t) || throwsInOwnWay(inner, t, wanted) {
                // It keeps its own type (canEmitClosureFunctionUnderConversion).
                return SgnRValue(t, try closureAsWritten(inner, as: wanted))
            }
            if body[inner].kind == .closure || body[inner].kind == .autoclosure || isFunctionReference(inner) {
                return SgnRValue(t, try single(try emit(inner, SgnWant(zero: want.zero, function: wanted))))
            }
            if wanted.ast.node.function?.representation == .CFunctionPointer, body[inner].kind == .functionConversion { return SgnRValue(t, try single(try emit(inner, SgnWant(zero: want.zero, function: wanted)))) }
            var v = try single(try emit(child(), .none))
            let to = lowered(t)
            // Another signature first, then no escaping.
            if let f = v.type.ast.node.function, let g = to.ast.node.function, !f.isNoEscape, g.isNoEscape, f.representation == .Thick, g.representation == .Thick, !isCompatible(v.type.ast, to.ast) { v = try converted(v, lowered(types.sgnEscaping(t))) }
            return SgnRValue(t, try converted(v, to))
        case .metatypeConversion:
            let v = try single(try emit(child(), .none)), to = lowered(t)
            // `Self` as the class, or a class as one above it.
            if v.type != to, types.kind(t) == .metatype, lowered(types.typeOperand(t, 0)).ast.sgnIsReference { return SgnRValue(t, try upcast(v, to)) }
            return SgnRValue(t, try converted(v, to))
        case .erasure: return SgnRValue(t, try erasure(child(), t, want))
        // The same type here; a function would have to be made one of the most general kind.
        case .underlyingToOpaque:
            if types.kind(t) == .function { throw unsupported("an opaque type with a function behind it", id) }
            return try emit(child(), want)
        case .derivedToBase:
            let v = try single(try emit(child(), want.ofProjection))
            return SgnRValue(t, try upcast(v, lowered(t)))
        case .archetypeToSuper:
            let v = try single(try emit(child(), .none)), to = lowered(t)
            return SgnRValue(t, v.type == to ? v : try upcast(v, to))
        case .destructureTuple:
            let v = elements(try emit(child(), .none))
            let made = child(1)
            let open = openedNodes(made, inExistentials: false)
            // Each in one piece; taken apart again where it is used.
            for (n, x) in zip(open, v) { opaqueRValues[n] = isTuple(x.type) && !x.values.isEmpty ? SgnRValue(x.type, try single(x)) : x }
            defer { for n in open { opaqueRValues[n] = nil } }
            return try emit(made, want)
        case .openedValue:
            if let v = opaqueRValues[id] { return isTuple(v.type) && v.values.count == 1 ? try rvalue(v.type, v.values[0]) : v }
            if let v = opaqueValues[id] {
                // manageOpaqueValue
                if isPlusOne(v) || isTrivial(v.type) || want.zero != .none { return SgnRValue(t, v) }
                if let i = want.initialization { try i.store(self, v, isInit: false); try i.finish(self); return .inContext }
                return SgnRValue(t, try plusOne(SgnValue(v.value!)))
            }
            if openedPlaces[id] != nil { return try evaluation { () throws(SgnError) in try self.load(try self.lvalue(id, .ownedObject), want.afterSideEffects) } }
            throw error("internal error: an opened value without its source", id)
        case .openExistential:
            if isMoveOnly(t) { return try opening(id) { (x) throws(SgnError) in try self.emit(x, want) } }
            return try evaluation { () throws(SgnError) in try self.opening(id) { (x) throws(SgnError) in try self.emit(x, want) } }
        case .matchVariable:
            guard let v = matchValue else { throw error("internal error: nothing is being matched", id) }
            if let x = v.value, !v.isAddress, !v.hasCleanup { return try rvalue(t, try readLet(x, want)) }
            return try rvalue(t, want.zero != .none ? v : try plusOne(v))
        case .arrayToPointer, .stringToPointer, .inoutToPointer, .pointerToPointer: return SgnRValue(t, try pointer(id))
        case .consume:
            if body[child()].kind == .load || types.kind(body[child()].type) == .lvalue {
                if !isLoadable(lowered(t)) || body[child()].kind == .load {
                    return try evaluation { () throws(SgnError) in
                        let a = try self.addressOf(try self.lvalue(child(), .readWrite))
                        let to = try self.moved(a.value!)
                        return try self.rvalue(t, self.isLoadable(to.type) ? self.managed(try self.load(try self.forward(to), take: true)) : to)
                    }
                }
                return try evaluation { () throws(SgnError) in
                    let a = try self.addressOf(try self.lvalue(child(), .objectConsume))
                    return try self.rvalue(t, self.managed(try self.load(a.value!, take: true)))
                }
            }
            if !isLoadable(lowered(t)) {
                let to = try temporaryInit(lowered(t).getObjectType())
                let a = try single(try emit(child(), .immediate)).value!
                return try rvalue(t, try moved(a, to))
            }
            let v = try plusOne(try single(try emit(child(), .none)))
            if v.isAddress || isTrivial(v.type) && !v.type.isMoveOnly() { return try rvalue(t, v) }
            let m = try single(builder().createMoveValue(try forward(v).bridged, false, false, false))
            m.definingInstruction?.flags[NsilBit.allowDiagnostics] = true
            return try rvalue(t, managed(v.type.isMoveOnly() ? try markUnresolved(m, 1) : m))
        case .copy:
            var from = stripped(child())
            while body[from].kind == .load || body[from].kind == .paren { from = stripped(body.child(from, 0)) }
            var isNew = false
            if body[from].decl >= 0, let at = variables[body[from].decl] { isNew = isWrapped(at.value) }
            guard isNew, body[from].kind == .declRef else { return try rvalue(t, try plusOne(SgnValue(try single(try emit(child(), .guaranteed)).value!))) }
            // `copy x` is how one that isn't copied implicitly is.
            if let at = variables[body[from].decl], !at.value.bridged.getType().isAddress(), !isTrivial(at.value) {
                let v = try unwrapped(try readLet(at.value, .guaranteed).value!)
                return try rvalue(t, isTrivial(v) ? SgnValue(v) : managed(try single(builder().createExplicitCopyValue(v.bridged))))
            }
            return try evaluation { () throws(SgnError) in
                var v = try self.borrowedValue(try self.lvalue(from, .borrowedAddress)).value!
                let own = BridgedType(v.bridged.getType().ast.node.children[0])
                if v.bridged.getType().isAddress() {
                    if !self.isLoadable(own) {
                        let to = try self.temporary(own)
                        _ = try self.builder().createExplicitCopyAddr(try self.unwrapped(v).bridged, to.bridged, false, true)
                        return try self.rvalue(t, SgnValue(to, self.push(.destroy(to))))
                    }
                    if self.isTrivial(own) { return try self.rvalue(t, SgnValue(try self.load(v))) }
                    v = try self.loadBorrow(v)
                    self.access(.endBorrow(v))
                }
                v = try self.unwrapped(v)
                return try self.rvalue(t, self.managed(self.isTrivial(v) ? v : try self.single(self.builder().createExplicitCopyValue(v.bridged))))
            }
        case .borrow:
            return try rvalue(t, try borrowedValue(try lvalue(child(), isLoadable(lowered(t)) ? .borrowedObject : .borrowedAddress)))
        case .unreachable:
            try ignored(child())
            if block != nil { try unreachable() }
            block = makeBlock()
            let lt = lowered(t)
            if isLoadable(lt) { return try rvalue(t, SgnValue(undef(lt))) }
            let room = try temporary(lt)
            try copyAddr(undef(lt.getAddressType()), room, take: true, initialize: true)
            return try rvalue(t, SgnValue(room, isTrivial(lt) ? .none : push(.destroy(room))))
        case .isCast, .forcedCast, .conditionalCast: return try cast(id, want)
        case .enumIsCase: return try boolean(try isSome(try single(try emit(child(), .immediate)).value!))
        case .typeValue:
            // One parameter, not a list of them.
            let n = mapped(node.subs)
            if n.isNone { throw error("internal error: a value of no parameter", id) }
            var s = NsilInstSpec(.typeValueInst)
            s.types = [lowered(t)]; s.formalTypes = [formal(n)]
            return SgnRValue(t, SgnValue(try value(s)))
        case .covariantReturnConversion:
            let v = try single(try emit(child(), .none)), to = lowered(t)
            if v.type == to { return try rvalue(t, v) }
            return SgnRValue(t, managed(try simple(.uncheckedRefCastInst, [try forward(v)], to)))
        case .covariantFunctionConversion:
            let v = try single(try emit(child(), .none))
            return SgnRValue(t, managed(try simple(.convertFunctionInst, [try forward(v)], lowered(t))))
        case .keyPath: return try keyPath(id)
        case .keyPathApplication: return try evaluation { () throws(SgnError) in try self.load(try self.lvalue(id, .ownedObject), want) }
        case .makeTemporarilyEscapable:
            let call = child(1), value = body.child(call, 1)
            guard body[value].kind == .openedValue else { throw error("internal error: withoutActuallyEscaping without its function", id) }
            let v = try temporarilyEscapable(try single(try emit(child(), .none)), lowered(type(value)))
            opaqueValues[value] = v
            defer { opaqueValues[value] = nil }
            return try emit(call, want)
        case .bridgeToObjC: throw unsupported("a conversion that Embedded Swift doesn't have", id)
        case .collectionUpcast:
            // emitCollectionConversion; how each element is converted is the library's business.
            let from = type(child()), casts = ["Array": "_arrayForceCast", "Dictionary": "_dictionaryUpCast", "Set": "_setUpCast"]
            guard types.kind(from) == .nominal, types.kind(t) == .nominal, let name = casts.first(where: { sema.known($0.key)?.id == types.payload(t) })?.value else { throw unsupported("this conversion of a collection", id) }
            let v = try single(try emit(child(), .none))
            let subs = (0..<types.operandCount(from)).map { types.typeOperand(from, $0) } + (0..<types.operandCount(t)).map { types.typeOperand(t, $0) }
            return try callLibrary(name, subs, [v], [from], t)
        default: throw unsupported("this expression (\(node.kind.rawValue))", id)
        }
    }

    /// emitExprInto
    func emit(_ id: Int32, into i: SgnInit, kept: BridgedType? = nil, function: BridgedType? = nil) throws(SgnError) {
        var kept = kept, function = function
        if kept == nil, let c = i as? SgnConvertedInit { kept = c.type.getObjectType(); function = functionInside(c.type) }
        if body[id].kind == .load || body[id].kind == .tupleElement && isLateLet(body.child(id, 0)) {
            var other: SgnRValue?
            try evaluation { () throws(SgnError) in
                let from = self.body[id].kind == .load ? self.body.child(id, 0) : id, place = self.location
                defer { self.location = place }
                self.move(to: self.place(from))
                let l = try self.lvalue(from, .borrowedAddress, at: self.position(from))
                if l.parts.allSatisfy({ $0.isPhysical }), let to = try i.address(self) {
                    let a = try self.addressOf(l).value!, t = a.bridged.getType(), own = to.bridged.getType()
                    // Stored in another abstraction: a value of its own type is made of it in the access.
                    if t != own, self.isLoadable(t) {
                        return other = try self.rvalue(self.type(id), try self.converted(self.managed(try self.load(a)), own.getObjectType()))
                    }
                    try self.copyAddr(a, to, take: false, initialize: true)
                    return try i.finish(self)
                }
                var want = SgnWant(i, function: function)
                want.kept = kept
                let v = try self.load(l, want)
                if !v.isInContext { try self.into(try self.plusOne(v), i) }
            }
            if let other { try into(try plusOne(other), i) }
            return
        }
        // What is stored in another abstraction isn't converted to and fro.
        var want = SgnWant(i)
        if let c = i as? SgnConvertedInit { want.function = functionInside(c.type); want.kept = c.type.getObjectType() }
        let w = want
        try evaluation { () throws(SgnError) in
            let v = try self.emit(id, w), place = self.location
            defer { self.location = place }
            self.move(to: self.place(id))
            if !v.isInContext { try self.into(try self.plusOne(v), i) }
        }
    }

    /// emitIgnoredExpr
    func ignored(_ id: Int32, isMetatype: Bool = false) throws(SgnError) {
        if isMetatype {
            let s = stripped(id)
            if body[s].kind == .typeRef { return _ = try metatypeValue(type(s)) }
            // `self` of a static function.
            if body[s].kind == .declRef, body[s].decl >= 0, variables[body[s].decl] != nil { return }
            return try scope { () throws(SgnError) in _ = try self.emit(id, .immediate) }
        }
        let node = body[id]
        if node.kind == .tuple {
            if isTooDeep { throw error("expression nested too deeply", id) }
            for c in body.children(id) { try ignored(c) }
            return
        }
        let place = location, end = ending
        defer { location = place; ending = end }
        locate(id)
        try scope { () throws(SgnError) in
            if self.types.kind(node.type) == .lvalue { return _ = try self.lvalue(id, .ignoredRead) }
            if node.kind == .load {
                let l = try self.lvalue(self.body.child(id, 0), .ignoredRead, at: self.position(self.body.child(id, 0)))
                let isPure = l.parts.allSatisfy { p in
                    switch p {
                    case .value, .structField, .classField, .tupleElement, .ownership, .opened: return true
                    default: return false
                    }
                }
                if isPure { return }
                if l.parts[l.parts.count - 1].isPhysical { return _ = try self.addressOf(l) }
                return _ = try self.load(l, .immediate)
            }
            // `x!` of a variable looks at it where it is.
            var inner = id
            while self.body[inner].kind == .forceValue { inner = self.body.child(inner, 0) }
            if inner != id, self.body[inner].kind == .load {
                let l = try self.lvalue(id, .ignoredRead, at: self.position(self.body.child(inner, 0)))
                if l.parts[l.parts.count - 1].isPhysical { return _ = try self.addressOf(l) }
                return _ = try self.load(l, .immediate)
            }
            let v = try self.emit(id, .immediate)
            if self.block == nil { return }
            for x in v.values { if let x = x.value { try self.ends(.ignoredUseInst, [x]) } }
        }
    }

    // MARK: Literals

    private func literal(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let node = body[id]
        var text = node.value >= 0 ? body.texts[Int(node.value)] : ""
        if node.kind == .magicLiteral, let m = magicText(id) { text = m }
        return try literal(node, type(id), text, id, want)
    }
    /// One that nobody wrote.
    func literal(_ kind: SwlNodeKind, _ t: SwlType, _ text: String) throws(SgnError) -> SgnValue {
        var node = SwlNode(kind: kind, start: -1, end: -1)
        node.type = t
        return try single(try literal(node, t, text, -1, .none))
    }
    private func literal(_ node: SwlNode, _ t: SwlType, _ text: String, _ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let made = e.literalInitializers(node, t, sema.signature(of: owner))
        guard let first = made.builtin else { throw error("internal error: no initialiser for a literal", id) }
        let kinds = sema.params(of: first).map { $0.type }
        var args: [SgnRValue] = []
        switch node.kind {
        case .floatLiteral: args = [SgnRValue(kinds[0], SgnValue(try floatLiteral(kinds[0], text, id)))]
        case .booleanLiteral: args = [SgnRValue(kinds[0], SgnValue(try integerLiteral(formal(kinds[0]), text == "true" ? 1 : 0)))]
        case .integerLiteral: args = [SgnRValue(kinds[0], SgnValue(try integerLiteral(kinds[0], text, id)))]
        case .magicLiteral where node.decl == 1: args = [SgnRValue(kinds[0], SgnValue(try integerLiteral(kinds[0], text, id)))]
        default:
            if kinds.count == 1 {
                guard let c = text.unicodeScalars.first else { throw error("internal error: no character", id) }
                args = [SgnRValue(kinds[0], SgnValue(try integerLiteral(formal(kinds[0]), Int(c.value))))]
            } else { args = try zipped(kinds, stringArguments(text)) }
        }
        if let second = made.initializer {
            let v = try initialize(with: first, made.builtinType, args, made.builtinType, .none)
            return try initialize(with: second, t, [v], t, want)
        }
        return try initialize(with: first, t, args, t, want)
    }
    private func zipped(_ t: [SwlType], _ v: [Value]) throws(SgnError) -> [SgnRValue] {
        guard t.count == v.count else { throw error("internal error: another initialiser for strings") }
        return zip(t, v).map { SgnRValue($0, SgnValue($1)) }
    }
    /// Pointer, length, whether all of it is ASCII.
    func stringArguments(_ text: String) throws(SgnError) -> [Value] {
        var s = NsilInstSpec(.stringLiteralInst)
        s.types = [lowered(types.builtin(.rawPointer))]
        s.text = ast.string(text)
        s.flags = 1 << UInt32(NsilBit.encoding.at)
        let p = try value(s), n = text.utf8.count
        let count = try integerLiteral(formal(types.builtin(.word)), n)
        return [p, count, try integerLiteral(ast.builtinInteger(width: 1), text.utf8.allSatisfy { $0 < 0x80 } ? 1 : 0)]
    }
    private func integerLiteral(_ t: SwlType, _ text: String, _ id: Int32) throws(SgnError) -> Value {
        guard let words = sgnIntegerWords(text) else { throw error("internal error: not an integer: \(text)", id) }
        var s = NsilInstSpec(.integerLiteralInst)
        s.types = [lowered(t)]
        s.payload = Int(bitPattern: words[0])
        if words.count > 1 { s.words = words }
        return try value(s)
    }
    private func floatLiteral(_ t: SwlType, _ text: String, _ id: Int32) throws(SgnError) -> Value {
        guard let words = sgnFloatWords(text, width: lowered(t).ast.node.a) else { throw error("internal error: not a number: \(text)", id) }
        var s = NsilInstSpec(.floatLiteralInst)
        s.types = [lowered(t)]
        s.payload = Int(bitPattern: words[0])
        if words.count > 1 { s.words = words }
        return try value(s)
    }

    /// What `#function` is there.
    private func functionName(_ d: SwlDecl) -> String {
        if let v = d.storage { return sema.fullName(v) }
        return d.kind == .variable && !d.modifiers.contains(.lazy) ? sema.fullName(d.parent ?? d) : sema.fullName(d)
    }
    func fileID(_ f: SwlFile) -> String { types.text(e.mainModule.name) + "/" + String(f.path.split(separator: "/").last ?? "") }
    /// What `#line` and `#file` are as a default argument: those of the call.
    private func magicText(_ id: Int32) -> String? {
        let node = body[id], own = e.file(body.file), at = Int(node.start)
        guard let f = callSite.map({ e.file($0.body.file) }) ?? own else { return nil }
        guard node.decl == 1 else {
            func says(_ s: StaticString) -> Bool {
                guard let own, at + 1 + s.utf8CodeUnitCount <= own.source.count else { return false }
                return (0..<s.utf8CodeUnitCount).allSatisfy { own.source[at + 1 + $0] == s.utf8Start[$0] }
            }
            if says("function") { return functionName(callSite?.body.owner ?? body.owner) }
            // The library is built so that its `#file` is `#fileID`.
            let isID = says("fileID") || says("file") && !says("filePath") && body.owner.module.map { types.text($0.name) == "Swift" } == true
            if !isID { return callSite != nil || says("file") ? f.path : nil }
            return fileID(f)
        }
        guard let call = callSite else { return nil }
        let isColumn = own.map { at + 7 <= $0.source.count && $0.source[at + 1] == 0x63 } ?? false
        let p = f.location(Int(call.body[call.node].start))
        return String(isColumn ? p.column : p.line)
    }

    // MARK: Interpolation

    private func tap(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let children = body.children(id), d = sema.decls[Int(body[id].decl)], t = type(id)
        let v = try preserving { () throws(SgnError) in
            let i = try SgnBoxInit(self, d, nil, isDescribed: false)
            // The two counts are there before the type that is made of them.
            let made = self.stripped(children[0]), parts = self.body.children(made), ref = parts.isEmpty ? -1 : self.stripped(parts[0])
            if self.body[made].kind == .call, self.body[ref].kind == .constructorRefCall, self.body[self.stripped(self.body[ref].first)].decl >= 0 {
                let of = self.type(made)
                var counts: [SgnRValue] = []
                for x in parts.dropFirst() { counts.append(try self.emit(x, .none)) }
                try self.into(try self.initialize(with: self.sema.decls[Int(self.body[self.stripped(self.body[ref].first)].decl)], of, counts, of, .none), i)
            } else { try self.emit(children[0], into: i) }
            for c in children.dropFirst() { try self.ignored(c) }
            return try self.single(try self.load(self.variables[d.id]!.value, .none, t))
        }
        return try rvalue(t, v)
    }
    private func load(_ a: Value, _ want: SgnWant, _ t: SwlType) throws(SgnError) -> SgnRValue { try rvalue(t, try load(a, want)) }

    // MARK: References

    /// A `let` without storage: borrowed, and copied unless that will do.
    func readLet(_ v: Value, _ want: SgnWant) throws(SgnError) -> SgnValue {
        if isTrivial(v), !v.bridged.getType().isMoveOnly() { return SgnValue(v) }
        var x = v
        if v.bridged.getOwnership() == .Owned {
            x = try beginBorrow(v)
            push(.endBorrow(x))
        }
        if want.zero == .none, isWrapped(x) {
            if isTrivial(x) { return SgnValue(try unwrapped(try single(builder().createCopyValue(x.bridged)))) }
            // A copy of all of it is a move or an error for the move checker.
            return managed(try unwrapped(try single(builder().createCopyValue(x.bridged))))
        }
        if want.zero != .none || x.bridged.getType().isMoveOnly() { return SgnValue(x) }
        return managed(try copy(x))
    }

    func isFunctionReference(_ id: Int32) -> Bool {
        body[id].kind == .declRef && body[id].decl >= 0 && sema.decls[Int(body[id].decl)].kind == .function
    }

    private func reference(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let node = body[id], t = type(id)
        guard let d = node.kind == .superRef ? body.selfDecl : node.decl >= 0 ? sema.decls[Int(node.decl)] : nil else { throw error("internal error: a reference to nothing", id) }
        if d.kind == .function {
            let c = try plain(d, arguments(id))
            guard case .constant(let k) = c.target else { throw error("internal error: a function without a name", id) }
            return SgnRValue(t, try closureValue(k, arguments(id), t, want.function))
        }
        if let at = variables[d.id], !(at.value.bridged.getType().ast.node.kind.isReference), !isThroughAccessor(d, .ownedObject) {
            if !at.value.bridged.getType().isAddress() { return try rvalue(t, try readLet(at.value, want)) }
            if d === selfDecl, let given = try givenSelf(at.value) { return try rvalue(t, want.zero != .none ? SgnValue(given) : managed(try copy(given))) }
            if !isMutable(d), !at.value.bridged.getType().isMoveOnly() || want.zero != .none && !isLoadable(at.value) && at.value is MarkUnresolvedNonCopyableValueInst { return try rvalue(t, try load(at.value, want, isGuaranteed: true)) }
        }
        let isConstant = variables[d.id] != nil && !isMutable(d) && isMoveOnly(t)
        return try evaluation { () throws(SgnError) in try self.load(try self.lvalue(id, .ownedObject), isConstant ? want : want.afterSideEffects, isBaseGuaranteed: isConstant) }
    }

    /// `x.f` that isn't called; the checker makes closures of most.
    private func unapplied(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let ref = body[stripped(body.child(id, 0))], t = type(id)
        if ref.decl >= 0, sema.decls[Int(ref.decl)].kind == .enumElement, types.kind(t) != .function {
            try ignored(body.child(id, 1), isMetatype: true)
            return try inject(sema.decls[Int(ref.decl)], [], t, want)
        }
        // The closure of `self` that the checker makes, called at once.
        if ref.kind == .autoclosure { return try apply(body.child(id, 0), [.node(body.child(id, 1))], t, want, id) }
        throw unsupported("a method that isn't called", id)
    }

    private func dynamicType(_ id: Int32) throws(SgnError) -> SgnRValue {
        let c = body.child(id, 0), t = type(id), mt = lowered(t)
        let vt = lowered(type(c)), isExistential = vt.ast.isExistential()
        guard isExistential || vt.ast.sgnIsReference || vt.ast.isArchetype() else {
            try ignored(c)
            return try metatypeValue(t)
        }
        func made() throws(SgnError) -> SgnRValue {
            try evaluation { () throws(SgnError) in
                // What is in a place is only looked at (emitMetatypeOperand).
                var v: SgnValue
                if self.body[c].kind == .load {
                    v = try self.borrowedValue(try self.lvalue(self.body.child(c, 0), self.isLoadable(vt) ? .borrowedObject : .borrowedAddress))
                    if v.isAddress, self.isLoadable(vt) {
                        let b = try self.loadBorrow(v.value!)
                        self.access(.endBorrow(b))
                        v = SgnValue(b)
                    }
                } else { v = try self.single(try self.emit(c, .immediate)) }
                return SgnRValue(t, SgnValue(try self.simple(isExistential ? .existentialMetatypeInst : .valueMetatypeInst, [v.value!], mt)))
            }
        }
        return isExistential ? try made() : try scope(made)
    }

    // MARK: Tuples and arrays

    /// A `let` that gets its value later than its declaration is a place where it is known.
    func isLateLet(_ id: Int32) -> Bool {
        var at = stripped(id), steps = 0
        while body[at].kind == .tupleElement || body[at].kind == .load, steps < 1000 { at = stripped(body.child(at, 0)); steps += 1 }
        guard body[at].kind == .declRef, body[at].decl >= 0, let v = variables[body[at].decl]?.value else { return false }
        return v is MarkUninitializedInst
    }

    private func tuple(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let t = type(id), children = body.children(id)
        if children.isEmpty { return SgnRValue(t, []) }
        if let i = want.initialization, !(try isWhole(i, t)), let parts = try i.split(self, t), parts.count == children.count {
            for (c, p) in zip(children, parts) { try emit(c, into: p) }
            try i.finish(self)
            return .inContext
        }
        var values: [SgnValue] = [], isOwned = false
        for c in children {
            let v = try emit(c, .none)
            isOwned = isOwned || v.values.contains { $0.hasCleanup }
            values += v.values
        }
        let out = SgnRValue(t, values)
        return isOwned ? try plusOne(out) : out
    }

    /// emitInlineArrayLiteral
    /// What `consume` of something in memory gives: the checker for noncopyable values makes a move of the copy.
    private func moved(_ a: Value, _ given: SgnAddressInit? = nil) throws(SgnError) -> SgnValue {
        let to: SgnAddressInit
        if let given { to = given } else {
            let t = a.bridged.getType()
            to = try temporaryInit(isWrapped(a) ? BridgedType(t.ast.node.children[0]) : t.getObjectType())
        }
        if a.bridged.getType().isMoveOnly() { try copyAddr(a, to.to, take: false, initialize: true) } else { try ends(.markUnresolvedMoveAddrInst, [a, to.to]) }
        try to.finish(self)
        return to.managed
    }
    private func inlineArray(_ id: Int32, _ t: SwlType) throws(SgnError) -> SgnValue {
        let list = body.children(id), lt = lowered(t)
        if list.isEmpty, isLoadable(lt) { return SgnValue(try simple(.uncheckedTrivialBitCastInst, [try emptyTuple()], lt)) }
        let at = try temporary(lt), storage = try structElementAddr(at, 0)
        let et = BridgedType(environment(ast.lower(e.type(types.typeOperand(t, 1)), opaquePattern: true)))
        let base = try simple(.vectorBaseAddrInst, [storage], et.getAddressType())
        var cleanups: [SgnCleanupHandle] = []
        for (i, x) in list.enumerated() {
            let index = try integerLiteral(formal(types.builtin(.word)), i)
            let a = try simple(.indexAddrInst, [base, index], et.getAddressType(), 1 << UInt32(NsilBit.projection))
            var c = SgnCleanupHandle.none
            if !isTrivial(et) { c = push(.destroy(a), .dormant); cleanups.append(c) }
            try emit(.node(x), original: a, isElement: true)
            if c.index >= 0 { try set(c, .active) }
        }
        for c in cleanups { try set(c, .dead) }
        if isLoadable(lt) { return managed(try load(at, take: true)) }
        let whole = try simple(.uncheckedAddrCastInst, [at], lt.getAddressType())
        return isTrivial(whole) ? SgnValue(whole) : SgnValue(whole, push(.destroy(whole)))
    }

    /// `[a, b]`; an element of a dictionary is a pair of nodes.
    private func array(_ list: [[Int32]], _ element: SwlType, _ t: SwlType) throws(SgnError) -> SgnValue {
        let n = try self.integerLiteral(self.formal(self.types.builtin(.word)), list.count)
        let pair = self.types.tuple([(t, ""), (self.types.builtin(.rawPointer), "")].map { ($0.0, self.types.name($0.1)) })
        let made = try self.callLibrary("_allocateUninitializedArray", [element], [SgnValue(n)], [self.types.builtin(.word)], pair)
        let whole = made.values[0]
        if whole.hasCleanup { try self.set(whole.cleanup, .dormant) }
        let value = whole.value!
        let abort = self.push(.custom { (s, _) throws(SgnError) in
            _ = try s.callLibrary("_deallocateUninitializedArray", [element], [s.managed(value)], [t], .void)
        })
        let b = try self.beginBorrow(value), end = self.push(.endBorrow(b))
        let buffer = try self.structExtract(try self.structExtract(b, 0), 0)
        // The elements are held like a generic parameter's.
        let et = BridgedType(self.environment(self.ast.lower(self.e.type(element), opaquePattern: true)))
        let base = try self.simple(.refTailAddrInst, [buffer], et.getAddressType())
        var cleanups: [SgnCleanupHandle] = []
        for (i, x) in list.enumerated() {
            let index = try self.integerLiteral(self.formal(self.types.builtin(.word)), i)
            let a = try self.simple(.indexAddrInst, [base, index], et.getAddressType(), 1 << UInt32(NsilBit.projection))
            var c = SgnCleanupHandle.none
            if !self.isTrivial(et) { c = self.push(.destroy(a), .dormant); cleanups.append(c) }
            if x.count == 1 { try self.emit(.node(x[0]), original: a, isElement: true) } else if self.lowered(element).getObjectType() != et.getObjectType() {
                // The pair is made first, and then converted.
                var values: [SgnValue] = []
                for n in x { values += try self.emit(n, .none).values }
                try self.emit(.value(SgnRValue(element, values)), original: a)
            } else {
                var parts: [Value] = []
                for k in x.indices { parts.append(try self.tupleElementAddr(a, k)) }
                // What is there already is destroyed if a later part throws.
                let made = parts.map { self.isTrivial($0) ? .none : self.push(.destroy($0), .dormant) }
                for (k, n) in x.enumerated() {
                    try self.emit(.node(n), original: parts[k])
                    if made[k].index >= 0 { try self.set(made[k], .active) }
                }
                for c in made where c.index >= 0 { try self.set(c, .dead) }
            }
            if c.index >= 0 { try self.set(c, .active) }
        }
        for c in cleanups { try self.set(c, .dead) }
        try self.set(abort, .dead)
        if whole.hasCleanup { try self.set(whole.cleanup, .active) }
        try self.set(end, .dead)
        try self.ends(.endBorrowInst, [b])
        if list.isEmpty { return whole }
        return try self.callLibrary("_finalizeUninitializedArray", [element], [whole], [t], t).values[0]
    }
    private func dictionary(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let t = type(id), children = body.children(id)
        guard let d = e.literalInitializers(body[id], t, sema.signature(of: owner)).initializer, let array = sema.known("Array"), let proto = sema.known("ExpressibleByDictionaryLiteral") else { throw unsupported("this dictionary literal", id) }
        var parts: [(type: SwlType, label: SwlName)] = []
        for n in ["Key", "Value"] {
            guard let a = sema.associatedType(types.name(n), in: proto) else { throw error("internal error: ExpressibleByDictionaryLiteral without its types", id) }
            let member = sema.memberType(a, of: t)
            parts.append((sema.signature(of: owner)?.reduce(member) ?? member, .empty))
        }
        let pair = types.tuple(parts)
        var list: [[Int32]] = []
        for i in stride(from: 0, to: children.count - 1, by: 2) { list.append([children[i], children[i + 1]]) }
        let at = types.nominal(array, [pair])
        let v = SgnRValue(at, try preserving { () throws(SgnError) in try self.array(list, pair, at) })
        return try initialize(with: d, t, [v], t, want)
    }

    // MARK: Branches

    private func ternary(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let c = body.children(id), t = type(id), lt = lowered(t)
        let isLoaded = isLoadable(lt)
        var room: Value?
        move(to: place(c[0]))
        if !isLoaded { room = try place(for: lt, want) }
        let condition = try structExtract(try scope { () throws(SgnError) in try self.forward(try self.single(try self.emit(c[0], .none))) }, 0)
        let next = makeBlock(), no = makeBlock(), yes = makeBlock()
        let arg = isLoaded ? argument(next, lt) : nil
        try condBranch(condition, yes, no)
        for (b, x) in [(yes, c[1]), (no, c[2])] {
            block = b
            let v = try scope { () throws(SgnError) -> Value? in
                guard let room else { return try self.forward(try self.plusOne(try self.single(try self.emit(x, .none)))) }
                try self.emit(x, into: SgnAddressInit(room))
                return nil
            }
            if block != nil { try branch(next, v.map { [$0] } ?? []) }
        }
        block = next
        if let arg { return try rvalue(t, managed(arg)) }
        return try finished(room!, t, want)
    }
    /// getBufferForExprResult, manageBufferForExprResult
    func place(for t: BridgedType, _ want: SgnWant) throws(SgnError) -> Value {
        if let i = want.initialization, let a = try i.address(self, of: t) { return a }
        return try temporary(t)
    }
    func finished(_ a: Value, _ t: SwlType, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        if let i = want.initialization, try i.room(self) == a.bridged.getType().getObjectType(), try i.address(self) === a {
            try i.finish(self)
            return .inContext
        }
        let v = isTrivial(a) ? SgnValue(a) : SgnValue(a, push(.destroy(a)))
        // A tuple is taken apart where it is.
        return try rvalue(t, isTuple(t) ? v : try natural(v, t))
    }

    /// `if` and `switch` as values: each branch puts its own into the same place.
    private func statementValue(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let t = type(id), s = body.child(id, 0)
        let isVoid = isTuple(t) && types.tupleElements(t).isEmpty
        let room = isVoid ? nil : try place(for: lowered(t), want)
        branchResults.append(room)
        defer { branchResults.removeLast() }
        try emitStatement(s)
        if block == nil { block = makeBlock() }
        guard let room else { return SgnRValue(t, []) }
        return try finished(room, t, want)
    }

    /// Whether a closure says `borrowing` of something copyable, which is another type to
    /// swiftc; the checker's types don't have it.
    private func lendsCopyable(_ id: Int32) -> Bool {
        let n = body[id], borrows: SwlParamFlags = [.shared, .noImplicitCopy]
        guard n.value >= 0 else { return false }
        var flags = body.closures[Int(n.value)].paramFlags
        if n.kind == .autoclosure {
            // A function that is named as a value: what it says itself.
            var at = body.child(id, 0), steps = 0
            while steps < 20, [.tryExpr, .call, .binary, .prefixUnary, .postfixUnary, .dotSyntaxCall, .constructorRefCall, .paren, .functionConversion].contains(body[at].kind) { at = body.child(at, 0); steps += 1 }
            guard body[at].decl >= 0, body[at].kind == .declRef || body[at].kind == .otherConstructorRef else { return false }
            flags = sema.params(of: sema.decls[Int(body[at].decl)]).map(\.flags)
        }
        let params = types.functionParams(type(id))
        return params.count == flags.count && zip(params, flags).contains { $1.contains(borrows) && !isMoveOnly($0.type) }
    }
    /// A closure as a value of its own type; a function that is named can always escape.
    private func closureAsWritten(_ id: Int32, as want: BridgedType) throws(SgnError) -> SgnValue {
        let isNamed = body[id].kind == .autoclosure, t = isNamed ? types.sgnEscaping(type(id)) : type(id), own = lowered(t)
        let v = try closureValue(try closure(id, own), e.identity(owner), t, own)
        guard isNamed, let f = want.ast.node.function?.copy() else { return try converted(v, want) }
        f.isNoEscape = false
        return try converted(try converted(v, BridgedType(ast.silFunctionType(f))), want)
    }
    /// Whether an error of another type would have to go where the closure can't put it: its
    /// place is the caller's (canEmitSpecializedClosureFunction).
    private func throwsInOwnWay(_ id: Int32, _ t: SwlType, _ want: BridgedType) -> Bool {
        func error(_ t: SwlType) -> SwlType { let x = thrown(by: t); return x == types.anyError || x == types.never ? .none : x }
        guard types.kind(type(id)) == .function, types.kind(t) == .function, error(type(id)) != error(t) else { return false }
        return body[id].kind == .autoclosure || want.ast.node.function?.errorResult?.convention == .Indirect
    }
    /// Whether a closure's type is `t` but for `throws` and `@escaping`: not with `consuming`,
    /// `__owned` or `__shared` on one side only, or for one that gives an optional of its result.
    private func isSameButEffects(_ id: Int32, _ t: SwlType) -> Bool {
        let owns: SwlParamFlags = [.owned, .shared], a = type(id)
        guard types.kind(a) == .function, types.kind(t) == .function else { return true }
        return types.typeOperand(a, 0) == types.typeOperand(t, 0) && !lendsCopyable(id) && zip(types.functionParams(a), types.functionParams(t)).allSatisfy { $0.flags.intersection(owns) == $1.flags.intersection(owns) }
    }

    private func forceTry(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let saved = (throwDest, throwAddress)
        let known = body[id].thrown, t = known.isNone || known == types.never ? types.anyError : mapped(known), et = lowered(t)
        let b = makeBlock(postmatter: true)
        var room: Value?
        if isLoadable(et) { _ = argument(b, et) } else { room = try temporary(et) }
        (throwDest, throwAddress) = (SgnJumpDest(block: b, depth: cleanups.count), room)
        defer { (throwDest, throwAddress) = saved }
        let v = try emit(body.child(id, 0), want)
        if !hasPredecessors(b) { erase(b); return v }
        let place = body[id]
        try at(b, postmatter: true) { () throws(SgnError) in
            let isTyped = t != self.types.anyError, exn = room ?? b.arguments[0]
            let c = try self.plain(try self.library(isTyped ? "_unexpectedErrorTyped" : "_unexpectedError"), isTyped ? [t] : [])
            let args = try self.sourceLocation(place.start + 3)
            var error = exn, inMemory: Value?
            if isTyped, room == nil {
                let a = try self.allocStack(et)
                try self.store(exn, a)
                (error, inMemory) = (a, a)
            }
            _ = try self.call(c, nil, [.value(SgnRValue(t, self.isTrivial(error) ? SgnValue(error) : SgnValue(error, self.push(.destroy(error)))))] + args, .void, .none)
            if let inMemory { try self.ends(.deallocStackInst, [inMemory]) }
            if self.block != nil { try self.unreachable() }
        }
        return v
    }
    /// File, its length, whether it is ASCII, line; the column is made and not used.
    private func sourceLocation(_ offset: Int32) throws(SgnError) -> [SgnArg] {
        guard let f = e.file(body.file) else { throw error("internal error: no file") }
        let p = f.location(Int(offset)), word = formal(types.builtin(.word))
        let s = try stringArguments(fileID(f))
        let line = try integerLiteral(word, p.line)
        _ = try integerLiteral(word, p.column)
        return [.value(SgnRValue(types.builtin(.rawPointer), SgnValue(s[0]))), .value(SgnRValue(types.builtin(.word), SgnValue(s[1]))),
                .value(SgnRValue(types.builtin(.int, 1), SgnValue(s[2]))), .value(SgnRValue(types.builtin(.word), SgnValue(line)))]
    }

    private func optionalTry(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let t = type(id), lt = lowered(t), isLoaded = isLoadable(lt) && want.initialization == nil
        var room: Value?, isOurs = false
        if let i = want.initialization, let a = try i.address(self, of: lt) { room = a } else if !isLoaded, !isLoadable(lt) { room = try temporary(lt); isOurs = true }
        let caught = makeBlock(postmatter: true)
        let saved = (throwDest, throwAddress)
        (throwDest, throwAddress) = (SgnJumpDest(block: caught, depth: cleanups.count, discards: true), nil)
        var value: Value?
        do {
            defer { (throwDest, throwAddress) = saved }
            value = try scope { () throws(SgnError) -> Value? in
                if let room { try self.emit(self.body.child(id, 0), into: SgnAddressInit(room)); return nil }
                return try self.forward(try self.plusOne(try self.single(try self.emit(self.body.child(id, 0), .none))))
            }
        }
        if hasPredecessors(caught) {
            let next = makeBlock()
            let arg = room == nil ? argument(next, lt) : nil
            if block != nil { try branch(next, value.map { [$0] } ?? []) }
            try at(caught, postmatter: true) { () throws(SgnError) in
                if let room { try self.injectEnum(room, self.noneIndex); try self.branch(next) } else { try self.branch(next, [try self.none(lt)]) }
            }
            block = next
            value = arg
        } else { erase(caught) }
        if let value { return SgnRValue(t, managed(value)) }
        if !isOurs { try want.initialization!.finish(self); return .inContext }
        return SgnRValue(t, isTrivial(lt) ? SgnValue(room!) : SgnValue(room!, push(.destroy(room!))))
    }

    // MARK: Optionals

    private func nothing(_ t: SwlType, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let lt = lowered(t)
        if isLoadable(lt) { return SgnRValue(t, managed(try none(lt))) }
        return try rvalue(t, try buffer(lt, want) { (a) throws(SgnError) in try self.injectEnum(a, self.noneIndex) })
    }
    /// emitOptionalSome
    private func some(_ t: SwlType, _ want: SgnWant, _ make: (SgnWant) throws(SgnError) -> SgnRValue) throws(SgnError) -> SgnRValue {
        // A closure is made as what is wanted, not as its own type says.
        let lt = (want.function ?? want.kept).flatMap { $0.ast.isOptional() ? $0 : nil } ?? lowered(t), pt = lt.getEnumCasePayload(someIndex, fb)
        guard pt.opaqueValue != nil else { throw error("internal error: not an optional") }
        if isLoadable(lt) {
            var w = SgnWant.none
            w.isPart = want.isPart
            if pt.ast.isLoweredFunction() || want.function != nil, !pt.sgnIsTuple { w.function = pt } else if pt.sgnIsTuple || pt.ast.isMetatypeType(), lt != lowered(t) { w.kept = pt }
            let v = try converted(try plusOne(try single(try make(w))), pt)
            return SgnRValue(t, managed(try enumValue(lt, someIndex, try forward(v))))
        }
        let a = try place(for: lt, want)
        let p = try enumPayload(.initEnumDataAddrInst, a, someIndex)
        // If what comes after the value throws (`(x, try f()).0`), it goes.
        let held = isTrivial(p) ? .none : push(.destroy(p), .dormant), i = SgnAddressInit(p, held)
        let v = try make(SgnWant(i))
        if !v.isInContext { try into(try plusOne(v), i) }
        if held.index >= 0 { try set(held, .dead) }
        try injectEnum(a, someIndex)
        return try finished(a, t, want)
    }

    /// `?`: goes on with what is inside, or to the end of the chain.
    private func bindOptional(_ given: SgnValue) throws(SgnError) -> SgnValue {
        guard let failure = optionalDests.last else { throw error("internal error: `?` outside of a chain") }
        let v = try plusOne(given), t = v.type
        let yes = makeBlock(), no = makeBlock()
        let had = v.hasCleanup, inMemory = t.isAddress(), x = inMemory ? v.value! : try forward(v)
        try switchEnum(x, [(someIndex, yes), (noneIndex, no)])
        block = no
        // What is in memory is destroyed there, too.
        try branchThroughCleanups(failure)
        block = yes
        if inMemory {
            _ = try forward(v)
            let p = try enumPayload(had ? .uncheckedTakeEnumDataAddrInst : .uncheckedInPlaceEnumDataAddrInst, x, someIndex)
            return had && !isTrivial(p) ? SgnValue(p, push(.destroy(p))) : SgnValue(p)
        }
        return managed(forwardingArgument(yes, t.getEnumCasePayload(someIndex, fb), .owned))
    }

    private func optionalEvaluation(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let t = type(id), lt = lowered(t), inner = body.child(id, 0)
        // `x?` made an optional again, and nothing in between.
        if body[inner].kind == .injectIntoOptional, body[body.child(inner, 0)].kind == .bindOptional {
            let source = body.child(body.child(inner, 0), 0)
            if type(source) == t { return try emit(source, want) }
        }
        // In memory if there is some for it already, or it has to be.
        let given = try want.initialization?.room(self)
        let isLoaded = isLoadable(lt) && given != lt.getObjectType()
        let room = isLoaded ? nil : try place(for: lt, want)
        let failure = makeBlock(postmatter: nil)
        optionalDests.append(SgnJumpDest(block: failure, depth: cleanups.count))
        var value: Value?
        do {
            defer { optionalDests.removeLast() }
            value = try scope { () throws(SgnError) -> Value? in
                if let room {
                    let i = SgnAddressInit(room), v = try self.emit(inner, SgnWant(i))
                    if !v.isInContext { try self.into(try self.plusOne(v), i) }
                    return nil
                }
                return try self.forward(try self.plusOne(try self.single(try self.emit(inner, .none))))
            }
        }
        if !hasPredecessors(failure) {
            erase(failure)
            if let value { return SgnRValue(t, managed(value)) }
            return try finished(room!, t, want)
        }
        let next = makeBlock()
        let arg = isLoaded ? argument(next, lt) : nil
        if block != nil { try branch(next, value.map { [$0] } ?? []) }
        block = failure
        if let room { try injectEnum(room, noneIndex); try branch(next) } else { try branch(next, [try none(lt)]) }
        block = next
        if let arg { return SgnRValue(t, managed(arg)) }
        return try finished(room!, t, want)
    }

    /// `!`
    func forced(_ v: SgnValue, isLValue: Bool, at id: Int32 = -1, position: Int32 = -1) throws(SgnError) -> SgnValue {
        let yes = makeBlock(), no = makeBlock()
        let had = v.hasCleanup, isLent = !isPlusOne(v), t = v.type
        guard let given = v.value else { throw error("internal error: `!` of nothing") }
        let x = t.isAddress() ? given : isLent ? given : try forward(v)
        try switchEnum(x, [(someIndex, yes), (noneIndex, no)])
        block = no
        var args = try sourceLocation(position >= 0 ? position : id >= 0 ? forceOffset(id) : 0)
        let implicit = id >= 0 && body[id].flags.contains(.implicit) ? 1 : 0
        args.append(.value(SgnRValue(types.builtin(.int, 1), SgnValue(try integerLiteral(ast.builtinInteger(width: 1), implicit)))))
        _ = try call(try plain(try library("_diagnoseUnexpectedNilOptional"), []), nil, args, .void, .none)
        if block != nil { try unreachable() }
        block = yes
        if t.isAddress() {
            // The payload is destroyed where the optional would have been.
            let isAccess = had && accesses.contains { $0.cleanup == v.cleanup }
            if had { try forward(v.cleanup) }
            let p = try enumPayload(.uncheckedInPlaceEnumDataAddrInst, x, someIndex)
            return had && !isTrivial(p) ? SgnValue(p, isAccess ? access(.destroyAddr(p)) : push(.destroy(p))) : SgnValue(p, isLValue: isLValue || v.isLValue)
        }
        let p = forwardingArgument(yes, t.getEnumCasePayload(someIndex, fb), isLent ? .guaranteed : .owned)
        return isLent ? SgnValue(p) : managed(p)
    }
    /// Where swiftc says that an expression is.
    func position(_ id: Int32) -> Int32 {
        switch body[id].kind {
        case .memberRef, .tupleElement, .forceValue: return body[id].end
        case .subscriptRef: return next(UInt8(ascii: "["), body.child(id, 0))
        default: return body[id].start
        }
    }
    /// The next `c` after an expression.
    func next(_ c: UInt8, _ id: Int32) -> Int32 {
        guard id >= 0, let f = e.file(body.file) else { return 0 }
        var i = Int(max(body[id].end, body[id].start))
        while i < f.source.count { if f.source[i] == c { return Int32(i) }; i += 1 }
        return body[id].start
    }
    /// The `!` itself.
    private func forceOffset(_ id: Int32) -> Int32 { body[id].end >= 0 ? body[id].end : body[id].start }

    // MARK: Assigning

    private func assignment(_ id: Int32) throws(SgnError) {
        let to = body.child(id, 0), from = body.child(id, 1), k = body[stripped(to)].kind, at = next(UInt8(ascii: "="), to)
        let node = location.location.node
        move(to: at)
        location.location.node = node
        if k == .discardAssignment {
            guard body[from].kind == .load else { return try ignored(from) }
            return try scope { () throws(SgnError) in _ = try self.load(try self.lvalue(self.body.child(from, 0), .ignoredRead, at: at), .none) }
        }
        if k == .tuple {
            try scope { () throws(SgnError) in
                var places: [(SgnLValue?, Int)] = []
                try self.destinations(self.stripped(to), &places, at)
                let v = try self.emit(from, .none)
                var at = 0
                for (l, n) in places {
                    let part = Array(v.values[at..<min(at + n, v.values.count)])
                    at += n
                    if let l { try self.assign(.value(SgnRValue(l.type, part)), l) }
                }
            }
            return
        }
        try scope { () throws(SgnError) in
            if self.body[from].kind == .load {
                let place = try self.lvalue(to, .write, at: at)
                return try self.copy(try self.lvalue(self.body.child(from, 0), .borrowedAddress, at: at), place)
            }
            let l = try self.lvalue(to, .write, at: at)
            try self.assign(.node(from), l)
        }
    }
    private func destinations(_ id: Int32, _ out: inout [(SgnLValue?, Int)], _ at: Int32) throws(SgnError) {
        if isTooDeep { throw error("expression nested too deeply", id) }
        for c in body.children(id) {
            let s = stripped(c)
            switch body[s].kind {
            case .tuple: try destinations(s, &out, at)
            case .discardAssignment: out.append((nil, leafCount(objectType(type(s)))))
            default: out.append((try lvalue(s, .write, at: at), leafCount(objectType(type(s)))))
            }
        }
    }

    // MARK: Default arguments

    private func defaultArgument(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let node = body[id], d = sema.decls[Int(node.decl)], subs = arguments(id), t = type(id)
        // Literals are made where the call is.
        if let own = e.callSideDefault(d, Int(node.value)) {
            if own.root < 0 { throw error("internal error: a default argument without a value", id) }
            let saved = (body, bodyMap, callSite)
            let site = callSite ?? (body: body, node: id)
            moveToArguments(site.body, site.node)
            defer { (body, bodyMap, callSite) = saved }
            bodyMap = (params: sema.contextParams(of: d), arguments: subs)
            body = own
            callSite = site
            return try emit(own.root, want)
        }
        let p = sema.params(of: d)
        guard Int(node.value) < p.count else { throw error("internal error: no such parameter", id) }
        let k = e.defaultArgument(d, Int(node.value))
        moveToArguments(body, id)
        let escaping = types.sgnEscaping(t)
        let v = try call(callee(.constant(k), k, k.kind == .initialValue ? e.contextArguments(of: d, for: t) : subs), nil, [], escaping, escaping == t ? want : .none, functionFirst: true)
        if escaping == t { return v }
        // As the function's own type first, if no thunk comes in between.
        let made = try single(v), f = want.function.flatMap { !$0.ast.isLoweredFunction() || isCompatible(lowered(t).ast, $0.ast) ? nil : $0 }
        return SgnRValue(t, try converted(made, f ?? lowered(t)))
    }

    // MARK: Existentials and casts

    private func erasure(_ id: Int32, _ t: SwlType, _ want: SgnWant) throws(SgnError) -> SgnValue {
        let from = type(id), lt = lowered(t), concrete = formal(from)
        // For an `any P.Type` they are of what the metatypes are of.
        var conforming = concrete, existential = formal(t)
        while existential.isExistentialMetatypeType(), conforming.isMetatypeType() || conforming.isExistentialMetatypeType() {
            conforming = conforming.getInstanceTypeOfMetatype()
            existential = existential.getInstanceTypeOfMetatype()
        }
        let conformances = conforming.canonical.collectExistentialConformances(existential.canonical).conformances
        if t == types.anyError {
            let v = try buffer(lt, want) { (a) throws(SgnError) in
                var s = NsilInstSpec(.allocExistentialBoxInst)
                s.types = [lt]; s.formalTypes = [concrete]; s.conformances = conformances
                var box: Value?, p: Value?
                func open() throws(SgnError) -> Value {
                    if let p { return p }
                    box = try self.value(s)
                    p = try self.simple(.projectExistentialBoxInst, [box!], self.lowered(from).getAddressType())
                    try self.store(box!, a)
                    return p!
                }
                let i = SgnExistentialInit(self, self.lowered(from), .custom { (s, _) throws(SgnError) in
                    let b = try s.load(a, take: true)
                    var x = NsilInstSpec(.deallocExistentialBoxInst)
                    x.operands = [b]; x.formalTypes = [concrete]
                    try s.add(x)
                }, open)
                try self.emit(.node(id), original: i, isValue: true)
            }
            if v.isInContext { return v }
            return managed(try load(try forward(v), take: true))
        }
        if types.kind(t) == .existentialMetatype {
            let v = try converted(try single(try emit(id, .none)), BridgedType(ast.metatype(of: formal(from).getInstanceTypeOfMetatype(), .Thick)))
            var s = NsilInstSpec(.initExistentialMetatypeInst)
            s.operands = [v.value!]; s.types = [lt]; s.conformances = conformances
            return SgnValue(try value(s))
        }
        if lt.ast.isClassExistential() {
            let v = try single(try emit(id, .none))
            var s = NsilInstSpec(.initExistentialRefInst)
            s.operands = [try forward(v)]; s.types = [lt]; s.formalTypes = [concrete]; s.conformances = conformances
            return managed(try value(s))
        }
        return try buffer(lt, want) { (a) throws(SgnError) in
            var s = NsilInstSpec(.initExistentialAddrInst)
            s.operands = [a]; s.formalTypes = [concrete]; s.conformances = conformances
            let inside = BridgedType(self.environment(self.ast.lower(self.e.type(from), opaquePattern: true)))
            s.types = [inside.getAddressType()]
            let made = s
            let i = SgnExistentialInit(self, inside, .custom { (s, _) throws(SgnError) in try s.ends(.deinitExistentialAddrInst, [a]) }) { () throws(SgnError) in try self.value(made) }
            try self.emit(.node(id), original: i, isElement: true, isValue: true)
        }
    }

    private func cast(_ id: Int32, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        let node = body[id], t = type(id), child = body.child(id, 0)
        let to = node.kind == .isCast ? mapped(node.thrown) : node.kind == .conditionalCast ? object(t)! : t
        let isCoercion = node.value == SwlCastKind.coercion.rawValue
        // One that always succeeds is made all the same.
        if isCoercion, node.kind == .isCast, isMoveOnly(type(child)) {
            try ignored(child)
            return try boolean(true)
        }
        let from = type(child), lt = lowered(to)
        if node.kind == .forcedCast {
            // The `!` of the cast, not one that nobody wrote.
            var at = child
            while body[at].kind == .forceValue || body[at].kind == .bindOptional { body.nodes[Int(at)].flags.remove(.implicit); at = body.child(at, 0) }
        }
        guard isCoercion || node.value == SwlCastKind.value.rawValue else { throw unsupported("a cast of a collection", id) }
        if node.kind == .conditionalCast { return try rvalue(t, try conditionalCast(try single(try emit(child, .none)), from, to, want)) }
        if !isScalarCast(from, to), node.kind == .forcedCast || !isCoercion && isTestable(from, to) {
            if node.kind == .isCast {
                // emitTypeTestForIsa
                let next = makeBlock(), one = BridgedType(ast.builtinInteger(width: 1)), r = argument(next, one)
                try evaluation { () throws(SgnError) in
                    let v = try self.testOperand(child)
                    let yes = self.makeBlock(), no = self.makeBlock()
                    try self.testBranch(v, from, to, yes, no)
                    self.block = yes
                    try self.branch(next, [try self.integerLiteral(self.ast.builtinInteger(width: 1), 1)])
                    self.block = no
                    try self.branch(next, [try self.integerLiteral(self.ast.builtinInteger(width: 1), 0)])
                    self.block = next
                }
                return try boolean(r)
            }
            let temp = try temporaryInit(general(from)), gt = general(to)
            try emit(.node(child), original: temp, isValue: true)
            let v = SgnValue(temp.to, temp.cleanup)
            let r = try buffer(gt, gt == lt.getObjectType() ? want : .none) { (a) throws(SgnError) in
                _ = try self.builder().createUnconditionalCheckedCastAddr(.init(), self.forward(v).bridged, self.formal(from).canonical, a.bridged, self.formal(to).canonical, false)
            }
            if r.isInContext || !isLoadable(lt) { return try rvalue(t, r) }
            return try rvalue(t, try converted(managed(try load(try forward(r), take: true)), lt))
        }
        if node.kind == .forcedCast {
            let v = try plusOne(try single(try emit(child, .none)))
            var s = NsilInstSpec(.unconditionalCheckedCastInst)
            s.operands = [try forward(try converted(v, general(from)))]; s.types = [general(to)]; s.formalTypes = [formal(from), formal(to)]
            return SgnRValue(t, try converted(managed(try value(s)), lt))
        }
        // emitIsa
        let next = makeBlock(), one = ast.builtinInteger(width: 1)
        let out = SgnJumpDest(block: next, depth: cleanups.count)
        try scope { () throws(SgnError) in
            let v: SgnMatched
            if self.isScalarCast(from, to) { v = SgnMatched(value: try self.plusOne(try self.single(try self.emit(child, .none))), how: .takeAlways) } else {
                let temp = try self.temporaryInit(self.general(from))
                try self.emit(.node(child), original: temp, isValue: true)
                v = SgnMatched(value: temp.managed, how: .takeAlways)
            }
            try self.castBranch(v, from, to, nil) { (x) throws(SgnError) in
                let yes = try self.integerLiteral(one, 1)
                if x.hasCleanup { try self.destroy(try self.forward(x)) }
                try self.branchThroughCleanups(out, [yes])
            } _: { () throws(SgnError) in try self.branchThroughCleanups(out, [try self.integerLiteral(one, 0)]) }
        }
        let r = argument(next, BridgedType(one))
        block = next
        return try boolean(r)
    }
    /// canUseTypeTestForIsa: whether `is` can look at a value where it is.
    func isTestable(_ from: SwlType, _ to: SwlType) -> Bool {
        !isScalarCast(from, to) && general(from) == lowered(from).getObjectType()
    }
    /// The type in memory of something whose type isn't known there: casts look at functions
    /// as `Any` holds them (getMostGeneralAbstraction).
    func general(_ t: SwlType) -> BridgedType { BridgedType(environment(ast.lower(e.type(t), opaquePattern: true))).getObjectType() }
    /// emitTypeTestOperand
    func testOperand(_ id: Int32) throws(SgnError) -> SgnValue {
        let v = try single(try emit(id, .immediate))
        if v.isAddress { return v }
        let a = try temporary(v.type)
        let b = try borrowed(v).value!
        let stored = try single(builder().createStoreBorrow(b.bridged, a.bridged))
        access(.custom { (s, _) throws(SgnError) in try s.ends(.endBorrowInst, [stored]) })
        return SgnValue(stored)
    }
    /// emitTypeTestForIsa
    func testBranch(_ v: SgnValue, _ from: SwlType, _ to: SwlType, _ yes: BasicBlock, _ no: BasicBlock) throws(SgnError) {
        _ = try builder().createCheckedCastAddrBranch(v.value!.bridged, formal(from).canonical, OptionalBridgedValue(obj: nil), formal(to).canonical, .init(), .TestOnly, yes.bridged, no.bridged)
    }
    /// computeCastStrategy: whether the cast is of references, not in memory.
    func isScalarCast(_ from: SwlType, _ to: SwlType) -> Bool {
        let a = lowered(from), b = lowered(to)
        func isReference(_ t: BridgedType) -> Bool { t.ast.sgnIsReference || t.ast.archetypeRequiresClass() }
        func isMetatype(_ t: SwlType) -> Bool { [.metatype, .existentialMetatype].contains(types.kind(t)) }
        return isLoadable(a) && isLoadable(b) && isReference(a) && isReference(b) || isMetatype(from) && isMetatype(to)
    }
    /// CheckedCastEmitter::emitConditional. `into`: where the result goes if it is in memory.
    /// Both ways have to leave the block.
    func castBranch(_ given: SgnMatched, _ from: SwlType, _ to: SwlType, _ into: SgnInit?, _ yes: (SgnValue) throws(SgnError) -> Void, _ no: () throws(SgnError) -> Void) throws(SgnError) {
        let lt = lowered(to), bad = makeBlock(), good = makeBlock(), isScalar = isScalarCast(from, to), gt = general(to)
        var v = given, buffer: Value?, isInPlace = false
        if isScalar {
            v.value = try converted(v.value, general(from))   // a thin metatype
            var s = NsilInstSpec(.checkedCastBranchInst)
            s.operands = [v.how == .takeAlways ? try forward(v.value) : v.value.value!]
            s.formalTypes = [formal(from), formal(to)]; s.loweredTypes = [gt]
            s.successors = [good, bad]
            s.forwardingOwnership = forwarded(v.value.value!, gt)
            try add(s)
        } else {
            if gt == lt.getObjectType(), let into, let a = try into.address(self, of: lt) { buffer = a; isInPlace = true } else { buffer = try temporary(gt) }
            let source = v.how == .copyOnSuccess ? v.value.value! : try forward(v.value)
            _ = try builder().createCheckedCastAddrBranch(source.bridged, formal(from).canonical, OptionalBridgedValue(obj: buffer!.bridged.obj), formal(to).canonical, .init(),
                                                          v.how == .copyOnSuccess ? .CopyOnSuccess : .TakeAlways, good.bridged, bad.bridged)
        }
        let owned: Ownership = v.how == .takeAlways ? .owned : .guaranteed
        block = good
        try scope { () throws(SgnError) in
            var x: SgnValue
            if let buffer {
                if isInPlace { try into!.finish(self); x = .inContext }
                else if self.isLoadable(lt) { x = try self.converted(self.managed(try self.load(buffer, take: true)), lt) }
                else { x = SgnValue(buffer, self.push(.destroy(buffer))) }
            } else {
                let a = self.forwardingArgument(good, gt, owned)
                x = try self.converted(v.how == .takeAlways ? self.managed(a) : try self.plusOne(SgnValue(a)), lt)
            }
            try yes(x)
            if self.block != nil { throw self.error("internal error: a cast that goes on") }
        }
        block = bad
        try scope { () throws(SgnError) in
            if isScalar {
                let a = self.forwardingArgument(bad, v.value.type.getObjectType(), owned)
                if v.how == .takeAlways { try self.destroy(a) }
            }
            try no()
            if self.block != nil { throw self.error("internal error: a cast that goes on") }
        }
    }
    /// emitConditionalCheckedCast
    func conditionalCast(_ given: SgnValue, _ from: SwlType, _ to: SwlType, _ want: SgnWant) throws(SgnError) -> SgnValue {
        let next = makeBlock(), rt = lowered(sema.optional(to)), isScalar = isScalarCast(from, to)
        var v = given
        let gf = general(from), isOther = !isScalar && gf != v.type.getObjectType()
        if isScalar { v = try plusOne(v) } else if !v.isAddress || !v.hasCleanup || isOther {
            let t = try temporaryInit(gf)
            if isOther { try store(try forward(try converted(try plusOne(v.isAddress ? managed(try load(v.value!)) : v), gf)), t.to) } else if v.isAddress { try copyAddr(v.value!, t.to, take: false, initialize: true) } else { try store(try forward(try plusOne(v)), t.to) }
            try t.finish(self)
            v = SgnValue(t.to, t.cleanup)
        }
        let m = SgnMatched(value: v, how: .takeAlways)
        var isInMemory = !isLoadable(rt)
        if let i = want.initialization, try i.room(self) == rt.getObjectType() { isInMemory = true }
        if isInMemory {
            return try buffer(rt, want) { (a) throws(SgnError) in
                let part = try self.enumPayload(.initEnumDataAddrInst, a, self.someIndex)
                try self.scope { () throws(SgnError) in
                    try self.castBranch(m, from, to, SgnAddressInit(part)) { (x) throws(SgnError) in
                        if !x.isInContext { try self.store(try self.forward(x), part) }
                        try self.injectEnum(a, self.someIndex)
                        try self.branch(next)
                    } _: { () throws(SgnError) in
                        try self.injectEnum(a, self.noneIndex)
                        try self.branch(next)
                    }
                }
                self.block = next
            }
        }
        // `branch` would skip the memory's cleanup.
        let exit = SgnJumpDest(block: next, depth: cleanups.count)
        try scope { () throws(SgnError) in
            try self.castBranch(m, from, to, nil) { (x) throws(SgnError) in
                try self.branchThroughCleanups(exit, [try self.enumValue(rt, self.someIndex, try self.forward(x))])
            } _: { () throws(SgnError) in try self.branchThroughCleanups(exit, [try self.none(rt)]) }
        }
        let r = argument(next, rt)
        block = next
        return managed(r)
    }
    private func boolean(_ b: Bool) throws(SgnError) -> SgnRValue { try boolean(try integerLiteral(ast.builtinInteger(width: 1), b ? 1 : 0)) }
    /// `Bool(_builtinBooleanLiteral:)`
    private func boolean(_ v: Value) throws(SgnError) -> SgnRValue {
        guard let d = sema.known("Bool") else { throw error("the standard library has no Bool") }
        let bool = types.nominal(d)
        var node = SwlNode(kind: .booleanLiteral, start: -1, end: -1)
        node.type = bool
        guard let i = e.literalInitializers(node, bool, nil).builtin else { throw error("the standard library has no Bool(_builtinBooleanLiteral:)") }
        return try initialize(with: i, bool, [SgnRValue(types.builtin(.int, 1), SgnValue(v))], bool, .none)
    }

    // MARK: Pointers

    private func pointer(_ id: Int32) throws(SgnError) -> SgnValue {
        let node = body[id], c = body.child(id, 0), t = type(id)
        var kind = node.kind
        // `&array` for a pointer to elements.
        if kind == .inoutToPointer, let array = sema.known("Array"), types.kind(objectType(type(c))) == .nominal, types.payload(objectType(type(c))) == array.id,
           types.operandCount(t) == 0 || types.typeOperand(t, 0) != objectType(type(c)) { kind = .arrayToPointer }
        switch kind {
        case .pointerToPointer:
            let v = try materialize(try single(try emit(c, .none)))
            return try single(try callLibrary("_convertPointerToPointerArgument", [type(c), t], [v], [type(c)], t))
        case .inoutToPointer:
            let isRead = types.kind(t) == .nominal && (types.text(sema.decls[Int(types.payload(t))].name) == "UnsafePointer" || types.text(sema.decls[Int(types.payload(t))].name) == "UnsafeRawPointer")
            let a = try addressOf(try lvalue(c, isRead ? .borrowedAddress : .readWrite))
            let raw = try single(builder().createAddressToPointer(a.value!.bridged, lowered(types.builtin(.rawPointer)), true))
            if !isTrivial(a.type) { access(.custom { (s, _) throws(SgnError) in try s.ends(.fixLifetimeInst, [a.value!]) }) }
            return try single(try callLibrary("_convertInOutToPointerArgument", [t], [SgnValue(raw)], [types.builtin(.rawPointer)], t))
        default:
            let from = objectType(type(c)), isString = kind == .stringToPointer
            let isMutable = !isString && (node.kind == .inoutToPointer || types.kind(body[c].type) == .lvalue)
            var v: SgnValue
            if isMutable { v = try addressOf(try lvalue(c, .readWrite)) } else { v = try single(try emit(c, .none)) }
            v.isLValue = isMutable
            let name = isString ? "_convertConstStringToUTF8PointerArgument" : isMutable ? "_convertMutableArrayToPointerArgument" : "_convertConstArrayToPointerArgument"
            let subs = isString ? [t] : [types.typeOperand(from, 0), t]
            // What `AnyObject?` is depends on the library.
            let declared = sema.resultType(of: try library(name))
            guard types.kind(declared) == .tuple, let owner = types.tupleElements(declared).first?.type else { throw error("internal error: another \(name)") }
            let r = try callLibrary(name, subs, [v], [from], types.tuple([(owner, SwlName.empty), (t, SwlName.empty)]))
            // The pointer is good for as long as the owner lives.
            let held = r.values[0].value!
            var s = NsilInstSpec(.markDependenceInst)
            s.operands = [r.values[1].value!, held]
            s.types = [r.values[1].type]
            s.flags = 1 << UInt32(NsilBit.dependence.at)
            return SgnValue(try value(s))
        }
    }

    /// Whether an optional has a value, as a Builtin.Int1.
    func isSome(_ x: Value) throws(SgnError) -> Value {
        var s = NsilInstSpec(x.bridged.getType().isAddress() ? .selectEnumAddrInst : .selectEnumInst)
        let one = BridgedType(ast.builtinInteger(width: 1))
        let t = try integerLiteral(one.ast, 1), f = try integerLiteral(one.ast, 0)
        s.operands = [x, t, f]; s.types = [one]; s.indices = [someIndex]; s.flags = 1 << UInt32(NsilBit.hasDefault)
        return try value(s)
    }

    // MARK: `self` of an initialiser

    /// What another failable initialiser gave; if that is nil, this one gives nil as well.
    func orFail(_ v: SgnValue) throws(SgnError) -> SgnValue {
        guard let failure = failDest else { throw error("internal error: a failable initialiser in one that isn't") }
        let x = v.value!, yes = makeBlock()
        try condBranch(try isSome(x), yes, try block(for: failure))
        block = yes
        guard v.isAddress else { return managed(try enumPayload(.uncheckedEnumDataInst, try forward(v), someIndex)) }
        try forward(v.cleanup)
        let p = try enumPayload(.uncheckedTakeEnumDataAddrInst, x, someIndex)
        return isTrivial(p) ? SgnValue(p) : SgnValue(p, push(.destroy(p)))
    }
    /// visitRebindSelfInConstructorExpr
    private func rebindSelf(_ id: Int32) throws(SgnError) -> SgnRValue {
        guard let me = selfDecl, let at = variables[me.id] else { throw error("internal error: no `self` to make", id) }
        let c = body.child(id, 0)
        initSelfState = 1
        delegatedSelf = nil
        var v = try single(try emit(c, .none))
        if v.isAddress, isLoadable(v.type) { v = managed(try load(try forward(v), take: true)) }
        if object(type(c)) != nil { v = try orFail(v) }
        let to = at.value, want = to.bridged.getType().getObjectType()
        if !v.isAddress, v.type != want { v = managed(try simple(.uncheckedRefCastInst, [try forward(v)], want)) }
        if initSelfState == 3 { try initialize(to, v, isInit: true) } else { try assign(v, to) }
        initSelfState = 0
        delegatedSelf = nil
        return SgnRValue(.void, [])
    }

}

/// What is inside of an existential: memory that is made when something is ready to go into
/// it, and that has to be given back if nothing arrives (ExistentialInitialization).
final class SgnExistentialInit: SgnInit {
    private let open: () throws(SgnError) -> Value, type: BridgedType, cleanup: SgnCleanupHandle
    private var made: Value?
    init(_ s: SgnFunction, _ t: BridgedType, _ undo: SgnCleanup.Action, _ o: @escaping () throws(SgnError) -> Value) {
        open = o; type = t.getObjectType()
        cleanup = s.push(undo, .dormant)
    }
    override func room(_ s: SgnFunction) throws(SgnError) -> BridgedType? { type }
    override func address(_ s: SgnFunction) throws(SgnError) -> Value? {
        if let made { return made }
        let a = try open()
        made = a
        try s.set(cleanup, .active)
        return a
    }
    override func store(_ s: SgnFunction, _ v: SgnValue, isInit: Bool) throws(SgnError) { try s.initialize(try address(s)!, v, isInit: isInit) }
    override func finish(_ s: SgnFunction) throws(SgnError) { try s.set(cleanup, .dead) }
}

extension NsilTypeKind {
    var isReference: Bool { self == .weakStorage || self == .unownedStorage || self == .unmanagedStorage }
}

/// An integer as a literal has it: `0xff`, `-1_000`; the least significant word first,
/// with the sign in the last one.
func sgnIntegerWords(_ text: String) -> [UInt]? {
    var digits = Array(text.utf8), isNegative = false, base: UInt = 10
    if digits.first == 0x2d { isNegative = true; digits.removeFirst() }
    if digits.count > 2, digits[0] == 0x30 {
        switch digits[1] {
        case 0x78: base = 16
        case 0x6f: base = 8
        case 0x62: base = 2
        default: break
        }
        if base != 10 { digits.removeFirst(2) }
    }
    if digits.count > 5000 { return nil }
    var words: [UInt] = [0]
    for c in digits where c != 0x5f {
        let d: UInt
        switch c {
        case 0x30...0x39: d = UInt(c) - 0x30
        case 0x61...0x66: d = UInt(c) - 0x57
        case 0x41...0x46: d = UInt(c) - 0x37
        default: return nil
        }
        if d >= base { return nil }
        var carry = d
        for i in words.indices {
            let (high, low) = words[i].multipliedFullWidth(by: base)
            let (sum, over) = low.addingReportingOverflow(carry)
            words[i] = sum
            carry = high &+ (over ? 1 : 0)
        }
        if carry != 0 { words.append(carry) }
    }
    if words[words.count - 1] >> 63 != 0 { words.append(0) }
    if isNegative {
        var carry = true
        for i in words.indices {
            let (sum, over) = (~words[i]).addingReportingOverflow(carry ? 1 : 0)
            words[i] = sum
            carry = over
        }
    }
    while words.count > 1, words[words.count - 1] == (words[words.count - 2] >> 63 != 0 ? UInt.max : 0) { words.removeLast() }
    return words
}

/// The bits of a floating-point literal in a format of 32, 64 or 80 bits.
func sgnFloatWords(_ text: String, width: Int) -> [UInt]? {
    guard let v = SgnDecimal(text) else { return nil }
    switch width {
    case 32: return [v.bits(mantissa: 24, exponent: 8)[0]]
    case 64: return [v.bits(mantissa: 53, exponent: 11)[0]]
    case 80: return v.bits(mantissa: 64, exponent: 15)
    default: return nil
    }
}

/// A number as a fraction of two big integers, rounded exactly.
struct SgnDecimal {
    private var above: [UInt32] = []
    private var below: [UInt32] = [1]
    private var isNegative = false

    init?(_ text: String) {
        var c = Array(text.utf8).filter { $0 != 0x5f }
        if c.first == 0x2d { isNegative = true; c.removeFirst() }
        if c.count > 5000 { return nil }
        var isHex = false
        if c.count > 2, c[0] == 0x30, c[1] == 0x78 || c[1] == 0x58 { isHex = true; c.removeFirst(2) }
        let base: UInt32 = isHex ? 16 : 10
        var i = 0, scale = 0, isAfterPoint = false
        while i < c.count {
            let d: UInt32
            switch c[i] {
            case 0x2e: isAfterPoint = true; i += 1; continue
            case 0x30...0x39: d = UInt32(c[i]) - 0x30
            case 0x61...0x66 where isHex: d = UInt32(c[i]) - 0x57
            case 0x41...0x46 where isHex: d = UInt32(c[i]) - 0x37
            default: d = 99
            }
            if d == 99 { break }
            SgnDecimal.multiply(&above, base, d)
            if isAfterPoint { scale += 1 }
            i += 1
        }
        var exponent = 0
        if i < c.count {
            guard c[i] == (isHex ? 0x70 : 0x65) || c[i] == (isHex ? 0x50 : 0x45) else { return nil }
            i += 1
            var isDown = false
            if i < c.count, c[i] == 0x2d || c[i] == 0x2b { isDown = c[i] == 0x2d; i += 1 }
            while i < c.count, c[i] >= 0x30, c[i] <= 0x39 { exponent = min(exponent * 10 + Int(c[i]) - 0x30, 20000); i += 1 }
            if i < c.count { return nil }
            if isDown { exponent = -exponent }
        }
        for _ in 0..<scale { SgnDecimal.multiply(&below, base, 0) }
        let step: UInt32 = isHex ? 2 : 10
        for _ in 0..<abs(exponent) { if exponent > 0 { SgnDecimal.multiply(&above, step, 0) } else { SgnDecimal.multiply(&below, step, 0) } }
    }

    private static func multiply(_ a: inout [UInt32], _ m: UInt32, _ add: UInt32) {
        var carry = UInt64(add)
        for i in a.indices {
            let x = UInt64(a[i]) * UInt64(m) + carry
            a[i] = UInt32(truncatingIfNeeded: x)
            carry = x >> 32
        }
        if carry != 0 { a.append(UInt32(carry)) }
    }
    private static func width(_ a: [UInt32]) -> Int { a.isEmpty ? 0 : a.count * 32 - a[a.count - 1].leadingZeroBitCount }
    private static func shifted(_ a: [UInt32], _ n: Int) -> [UInt32] {
        if a.isEmpty { return a }
        var out = [UInt32](repeating: 0, count: n / 32) + a
        for _ in 0..<(n % 32) { multiply(&out, 2, 0) }
        return out
    }
    private static func isLess(_ a: [UInt32], _ b: [UInt32]) -> Bool {
        if a.count != b.count { return a.count < b.count }
        for i in a.indices.reversed() where a[i] != b[i] { return a[i] < b[i] }
        return false
    }
    private static func subtract(_ a: inout [UInt32], _ b: [UInt32]) {
        var borrow: Int64 = 0
        for i in a.indices {
            var x = Int64(a[i]) - borrow - (i < b.count ? Int64(b[i]) : 0)
            borrow = x < 0 ? 1 : 0
            if x < 0 { x += 1 << 32 }
            a[i] = UInt32(x)
        }
        while a.last == 0 { a.removeLast() }
    }

    /// `mantissa` counts the leading 1, which only the 80-bit format writes down.
    func bits(mantissa p: Int, exponent w: Int) -> [UInt] {
        let bias = 1 << (w - 1) - 1
        let sign: UInt = isNegative ? 1 : 0
        func packed(_ e: UInt, _ m: UInt) -> [UInt] {
            if p == 64 { return [m, sign << 15 | e] }
            return [sign << UInt(p - 1 + w) | e << UInt(p - 1) | (m & (1 << UInt(p - 1) - 1))]
        }
        if above.isEmpty { return packed(0, 0) }
        // above / below = q * 2^e with q in [2^(p-1), 2^p)
        var e = SgnDecimal.width(above) - SgnDecimal.width(below) - p
        var q: UInt = 0, rest: [UInt32] = [], divisor: [UInt32] = []
        for _ in 0..<3 {
            e = max(e, 1 - bias - (p - 1))
            rest = SgnDecimal.shifted(above, max(-e, 0))
            divisor = SgnDecimal.shifted(below, max(e, 0))
            q = 0
            var steps = p + 1
            var tooBig = false
            while steps >= 0 {
                let d = SgnDecimal.shifted(divisor, steps)
                if !SgnDecimal.isLess(rest, d) {
                    if steps >= p { tooBig = true; break }
                    SgnDecimal.subtract(&rest, d)
                    q |= 1 << UInt(steps)
                }
                steps -= 1
            }
            if tooBig { e += 1; continue }
            if q >> UInt(p - 1) == 0, e > 1 - bias - (p - 1) { e -= 1; continue }
            break
        }
        let twice = SgnDecimal.shifted(rest, 1)
        let isUp = SgnDecimal.isLess(divisor, twice) || !SgnDecimal.isLess(twice, divisor) && q & 1 == 1
        if isUp {
            let (r, over) = q.addingReportingOverflow(1)
            q = r
            if over { q = 1 << 63; e += 1 } else if p < 64, q >> UInt(p) != 0 { q >>= 1; e += 1 }
        }
        if q >> UInt(p - 1) == 0 { return packed(0, q) }
        let biased = e + p - 1 + bias
        if biased >= 1 << w - 1 { return packed(UInt(1 << w - 1), p == 64 ? 1 << 63 : 0) }
        return packed(UInt(biased), q)
    }
}
