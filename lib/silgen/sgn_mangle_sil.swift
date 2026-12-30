// The mangling of SIL's own types, which only reabstraction thunks have in their names.
//
// Ported from Swift's lib/AST/ASTMangler.cpp, appendImplFunctionType (Apache License 2.0
// with Runtime Library Exception; swift.org).

extension BridgedASTType {
    /// Whether a function type of SIL, or a metatype in one of its representations, is anywhere in it.
    var sgnHasLoweredFunction: Bool {
        var list = [self], next = 0
        while next < list.count {
            let n = list[next].node
            next += 1
            if n.kind == .silFunction || (n.kind == .metatype || n.kind == .existentialMetatype) && n.a != 0 { return true }
            if n.kind == .function { continue }
            list += n.children
            if list.count > 10_000 { return true }
        }
        return false
    }
}

extension SgnEmitter {
    /// The checker's type for one of NativeSIL without lowered functions.
    func lifted(_ t: BridgedASTType, _ depth: Int = 0) -> SwlType? {
        if let known = typeOrigin[t.type] { return known }
        if BridgedType(t) == BridgedType(type(types.anyError)) { return types.anyError }
        guard depth < 200 else { return nil }
        let n = t.node
        var children: [SwlType] = []
        if n.kind != .silFunction, n.kind != .function, n.kind != .archetype {
            for c in n.children {
                guard let u = lifted(c, depth + 1) else { return nil }
                children.append(u)
            }
        }
        switch n.kind {
        case .nominal: return n.decl.decl.flatMap { origin($0) }.map { types.nominal($0, children) }
        case .tuple:
            return types.tuple(children.enumerated().map { (i, c) in (c, i < n.labels.count ? types.name(String(n.labels[i].str())) : .empty) })
        case .metatype: return types.metatype(children[0])
        case .existentialMetatype: return types.make(.existentialMetatype, 0, [children[0].id])
        case .genericParam: return types.param(n.a, n.b)
        case .dependentMember:
            guard let p = n.decl.decl.flatMap({ origin($0) }) else { return nil }
            let name = types.name(String(n.name.str()))
            return p.members.first { $0.kind == .associatedType && $0.name == name }.map { types.member(children[0], $0) }
        case .archetype: return lifted(t.mapOutOfEnvironment(), depth + 1)
        case .weakStorage: return types.make(.reference, SwlReferenceKind.weak.rawValue, [children[0].id])
        case .unownedStorage: return types.make(.reference, SwlReferenceKind.unowned.rawValue, [children[0].id])
        default: return nil
        }
    }

    /// Nil if it has something that isn't known here.
    func mangled(thunk from: BridgedASTType, _ to: BridgedASTType, _ sig: SwlSignature?) -> String? {
        var m = SgnMangler(names), isGood = true
        // Associated types always with their protocols, as if there were no signature.
        m.lowered(from, nil, self, &isGood, 0)
        m.lowered(to, nil, self, &isGood, 0)
        m.signature(sig)
        m.op("TR")
        return isGood ? m.text : nil
    }
}

extension SgnMangler {
    fileprivate mutating func lowered(_ given: BridgedASTType, _ sig: SwlSignature?, _ e: SgnEmitter, _ isGood: inout Bool, _ depth: Int) {
        guard depth < 200, isGood else { isGood = false; return }
        let t = given.mapOutOfEnvironment(), n = t.node
        if !t.sgnHasLoweredFunction {
            guard let u = e.lifted(t) else { isGood = false; return }
            type(u, sig)
            return
        }
        switch n.kind {
        case .silFunction: function(n.function!, sig, e, &isGood, depth)
        case .metatype:
            lowered(n.children[0], sig, e, &isGood, depth + 1)
            op(n.a == 1 ? "XMt" : n.a == 2 ? "XMT" : "XMo")
        case .existentialMetatype:
            lowered(n.children[0], sig, e, &isGood, depth + 1)
            op(n.a == 1 ? "Xmt" : n.a == 2 ? "XmT" : "Xmo")
        case .tuple:
            var isFirst = true
            for (i, c) in n.children.enumerated() {
                lowered(c, sig, e, &isGood, depth + 1)
                if i < n.labels.count, !n.labels[i].empty() { identifier(String(n.labels[i].str())) }
                separator(&isFirst)
            }
            op("t")
        case .nominal:
            let key = SgnMangleKey.sil(Int(bitPattern: t.type))
            if substitute(key) { return }
            guard let d = n.decl.decl.flatMap({ e.origin($0) }), d.nominalParent == nil else { isGood = false; return }
            if d.id == e.types.optionalID(e.sema) {
                lowered(n.children[0], sig, e, &isGood, depth + 1)
                op("Sg")
            } else {
                nominal(d)
                op("y")
                for c in n.children { lowered(c, sig, e, &isGood, depth + 1) }
                op("G")
            }
            add(key)
        default: isGood = false
        }
    }

    private func letter(_ c: BridgedArgumentConvention) -> UInt8 {
        switch c {
        case .Indirect_In: return UInt8(ascii: "i")
        case .Indirect_Inout: return UInt8(ascii: "l")
        case .Indirect_InoutAliasable: return UInt8(ascii: "b")
        case .Indirect_In_Guaranteed: return UInt8(ascii: "n")
        case .Indirect_In_CXX: return UInt8(ascii: "X")
        case .Direct_Owned: return UInt8(ascii: "x")
        case .Direct_Unowned: return UInt8(ascii: "y")
        case .Direct_Guaranteed: return UInt8(ascii: "g")
        case .Pack_Owned: return UInt8(ascii: "v")
        case .Pack_Inout: return UInt8(ascii: "m")
        case .Pack_Guaranteed, .Pack_Out, .Indirect_Out: return UInt8(ascii: "p")
        }
    }
    private func letter(_ c: BridgedResultConvention) -> UInt8 {
        switch c {
        case .Indirect: return UInt8(ascii: "r")
        case .Owned: return UInt8(ascii: "o")
        case .Unowned: return UInt8(ascii: "d")
        case .UnownedInnerPointer: return UInt8(ascii: "u")
        case .Autoreleased: return UInt8(ascii: "a")
        case .Pack: return UInt8(ascii: "k")
        case .GuaranteedAddress: return UInt8(ascii: "l")
        case .Guaranteed: return UInt8(ascii: "g")
        case .Inout: return UInt8(ascii: "m")
        }
    }

    private mutating func function(_ f: NsilFunctionInfo, _ sig: SwlSignature?, _ e: SgnEmitter, _ isGood: inout Bool, _ depth: Int) {
        // Thunks are between functions without parameters of their own.
        guard f.invocationSignature.isNull, f.invocationSubstitutions.isEmpty(), !f.isAsync else { isGood = false; return }
        let pattern = f.patternSubstitutions
        var s: [UInt8] = []
        if !pattern.isEmpty() { s.append(UInt8(ascii: "s")) }
        if !f.isNoEscape { s.append(UInt8(ascii: "e")) }
        switch f.representation {
        case .Thick: s.append(letter(f.calleeConvention))
        case .Thin: s.append(UInt8(ascii: "t"))
        case .CFunctionPointer: s += [UInt8(ascii: "t"), UInt8(ascii: "C")]
        default: isGood = false; return
        }
        if f.coroutineKind == 1 { s.append(UInt8(ascii: "A")) }
        if f.isSendable { s.append(UInt8(ascii: "h")) }
        // In a pattern the types are in the pattern's parameters.
        let own = pattern.isEmpty() ? sig : nil
        for p in f.parameters {
            s.append(letter(p.convention))
            lowered(p.type.getRawType(), own, e, &isGood, depth + 1)
        }
        for r in f.results {
            s.append(letter(r.convention))
            lowered(r.type.getRawType(), own, e, &isGood, depth + 1)
        }
        for y in f.yields {
            s += [UInt8(ascii: "Y"), letter(y.convention)]
            lowered(y.type.getRawType(), own, e, &isGood, depth + 1)
        }
        if let r = f.errorResult {
            s += [UInt8(ascii: "z"), letter(r.convention)]
            lowered(r.type.getRawType(), own, e, &isGood, depth + 1)
        }
        if !pattern.isEmpty() {
            let g = pattern.map == nil ? BridgedGenericSignature() : pattern.signature
            guard !g.isNull else { isGood = false; return }
            for r in g.node.requirements {
                guard case .layout(let p, let name, isClass: true) = r, p.node.kind == .genericParam else { isGood = false; return }
                parameterIndex("Rl", p.node.a, p.node.b)
                op(name.isEmpty ? "C" : "D")
            }
            // They aren't known to be Copyable, Deinitable or Escapable.
            for p in g.node.params {
                for bit in [0, 2, 1] {
                    op("Ri", index: bit)
                    parameterIndex("", p.node.a, p.node.b)
                }
            }
            if g.node.params.count == 1 { op("l") } else { op("r"); index(g.node.params.count - 1); op("l") }
            op("y")
            for t in pattern.replacements { lowered(t, sig, e, &isGood, depth + 1) }
        }
        s.append(UInt8(ascii: "_"))
        op("I", s)
    }
}
