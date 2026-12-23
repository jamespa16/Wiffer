// Values that something points into: they have to be passed where they are, not as copies.
// SELF_HOST_ROADMAP.md SH9.
//
// After SILGenFunction::tryEmitAddressableParameterAsAddress in Swift's
// lib/SILGen/SILGenApply.cpp and getVariableAddressableBuffer in SILGenDecl.cpp (Apache
// License 2.0 with Runtime Library Exception; swift.org).
//
// `array.span` of an InlineArray points into `array`. A variable that is no more than a
// value gets memory for it. Upstream puts that in afterwards, where the variable was
// declared; here the body is looked through first.

extension SgnFunction {
    /// Whether what `t` lends points into it (isAddressableForDependencies).
    func isPointedInto(_ t: SwlType) -> Bool { ast.properties(of: lowered(t).ast).contains(.addressableForDeps) }
    func escapes(_ t: SwlType) -> Bool {
        if let known = e.escaping[t] { return known }
        guard let p = sema.known("Escapable") else { return true }
        var x = t
        if types.kind(x) == .lvalue { x = types.typeOperand(x, 0) }
        // Of anything that isn't generic the answer is the same everywhere.
        let answer = [.metatype, .function, .builtin].contains(types.kind(x)) || x == .void || sema.satisfies(x, p, sema.signature(of: owner))
        if !types.flags(x).contains(.hasParam) { e.escaping[t] = answer }
        return answer
    }
    /// Which of a function's SIL parameters are pointed into by what it returns.
    func pointedInto(_ t: BridgedASTType) -> Set<Int> {
        var out: Set<Int> = []
        for l in t.node.function?.lifetimes ?? [] { out.formUnion(l.conditionallyAddressable); out.formUnion(l.addressable) }
        return out
    }

    /// The variables of this body that need memory of their own if they have none.
    func pointedIntoVariables() -> Set<Int32> {
        var out: Set<Int32> = []
        func add(_ id: Int32) {
            var at = stripped(id), steps = 0
            while steps < 1000 {
                switch body[at].kind {
                case .load, .borrow: at = stripped(body.child(at, 0))
                case .memberRef where body[at].decl >= 0 && sema.isStored(sema.decls[Int(body[at].decl)]) && sema.decls[Int(body[at].decl)].parent?.selfNominal?.kind != .class: at = stripped(body.child(at, 0))
                case .declRef: if body[at].decl >= 0, sema.decls[Int(body[at].decl)].kind == .variable { out.insert(body[at].decl) }; return
                default: return
                }
                steps += 1
            }
        }
        for i in body.nodes.indices {
            let n = body.nodes[i], id = Int32(i)
            switch n.kind {
            case .memberRef, .subscriptRef:
                if !escapes(n.type), isPointedInto(objectType(type(body.child(id, 0)))) { add(body.child(id, 0)) }
            case .call:
                if escapes(n.type) { continue }
                var fn = stripped(body.child(id, 0)), me: Int32?
                if body[fn].kind == .dotSyntaxCall { me = body.child(fn, 1); fn = stripped(body.child(fn, 0)) }
                guard body[fn].kind == .declRef, body[fn].decl >= 0 else { continue }
                let d = sema.decls[Int(body[fn].decl)]
                guard d.kind == .function, !isBuiltin(d) else { continue }
                let f = e.info(e.constant(.function, d)), places = pointedInto(f.type)
                if places.isEmpty { continue }
                let count = f.type.node.function!.parameters.count
                if let me, places.contains(count - 1) { add(me) }
                for (k, x) in body.children(id).dropFirst().enumerated() where k < f.shape.params.count && places.contains(k) { add(x) }
            default: break
            }
        }
        return out
    }

    func isPointedInto(_ d: SwlDecl) -> Bool {
        if pointed == nil || pointedBody !== body { pointed = pointedIntoVariables(); pointedBody = body }
        return pointed!.contains(d.id)
    }
    /// Memory that holds a variable's value for as long as the variable lives.
    func holdInMemory(_ d: SwlDecl, _ v: Value) throws(SgnError) {
        guard isPointedInto(d), !v.bridged.getType().isAddress() else { return }
        let a = try allocStack(v.bridged.getType(), BridgedSILDebugVariable(), isFromVarDecl: false)
        push(.deallocStack(a))
        let b = try single(builder().createStoreBorrow(v.bridged, a.bridged))
        push(.endBorrow(b))
        addressBuffers[d.id] = b
    }

    /// The place itself; nil if it is no more than a value.
    func addressable(_ id: Int32) throws(SgnError) -> SgnValue? {
        var at = stripped(id)
        if body[at].kind == .load { at = stripped(body.child(at, 0)) }
        let n = body[at]
        guard n.decl >= 0 else { return nil }
        let d = sema.decls[Int(n.decl)]
        switch n.kind {
        case .declRef:
            guard d.kind == .variable, let v = variables[d.id] else { return nil }
            if v.value.bridged.getType().isAddress() {
                return SgnValue(isMutable(d) && v.enforcement >= 0 ? try enterAccess(v.value, .borrowedAddress, v.box != nil ? 2 : 1) : v.value)
            }
            guard let b = addressBuffers[d.id] else { return nil }
            return SgnValue(b.bridged.getType().isMoveOnly() ? try markUnresolved(b, 2) : b)
        case .memberRef, .subscriptRef:
            switch strategy(d, isDirect: n.flags.contains(.direct), .borrowedAddress) {
            case .storage:
                guard !d.isStatic else { return nil }
                if d.parent?.selfNominal?.kind == .class {
                    guard d.modifiers.contains(.let) else { return nil }
                    return SgnValue(try addressOf(try lvalue(at, .borrowedAddress)).value!)
                }
                guard let base = try addressable(body.child(at, 0)), let i = e.fieldIndex(d) else { return nil }
                return SgnValue(try structElementAddr(base.value!, i))
            case .accessor(let k, _) where k == .unsafeAddress || k == .unsafeMutableAddress:
                return SgnValue(try addressOf(try lvalue(at, .borrowedAddress)).value!)
            default: return nil
            }
        default: return nil
        }
    }
}
