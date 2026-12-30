// Opaque results, `some P`: the module is whole and is optimised as one, so what is behind
// one is used everywhere, as TypeConverter and SILGenFunction do for a type expansion context
// that sees the function's body (Swift's lib/SIL/IR/TypeLowering.cpp and
// lib/AST/TypeSubstitution.cpp, ReplaceOpaqueTypesWithUnderlyingTypes; Apache License 2.0 with
// Runtime Library Exception; swift.org). Only the convention stays that of an unknown type:
// it is returned in memory. SELF_HOST_ROADMAP.md SH9.

extension SgnEmitter {
    /// `t` with what is behind the opaque types in it; these stay where that isn't known.
    func expanded(_ t: SwlType) -> SwlType {
        if t.isNone { return t }
        if let known = expandedTypes[t] { return known }
        let made = expand(t)
        expandedTypes[t] = made
        return made
    }
    private func expand(_ t: SwlType) -> SwlType {
        var t = t
        // One may stand for another one.
        for _ in 0 ..< 20 {
            var list: [(key: SwlType, value: SwlType)] = []
            _ = types.contains(t) { x in
                if self.types.kind(x) == .opaque, !list.contains(where: { $0.key == x }), let u = self.underlying(x) { list.append((x, u)) }
                return false
            }
            if list.isEmpty { return t }
            // Members of an opaque type become those of the real one.
            let depth = 30_000, found = list
            let open = types.transform(t) { x in found.firstIndex { $0.key == x }.map { self.types.param(depth, $0) } }
            t = sema.substitute(open) { x in
                for i in found.indices where self.types.param(depth, i) == x { return found[i].value }
                return nil
            }
        }
        return t
    }

    /// The type of what the function or variable that declares it returns.
    private func underlying(_ t: SwlType) -> SwlType? {
        let owner = sema.decls[Int(types.payload(t))], index = Int(types.operand(t, 0))
        if underlyingTypes[owner.id] == nil {
            // Asked for again by its own body, it isn't known yet.
            underlyingTypes[owner.id] = []
            underlyingTypes[owner.id] = findUnderlying(owner)
        }
        guard let known = underlyingTypes[owner.id], index < known.count, !known[index].isNone else { return nil }
        let params = sema.contextParams(of: owner)
        return sema.substitute(known[index], params, params.indices.map { SwlType(id: types.operand(t, 1 + $0)) })
    }

    private func findUnderlying(_ owner: SwlDecl) -> [SwlType] {
        var out = [SwlType](repeating: .none, count: owner.opaqueConstraints.count), bodies: [SwlBody] = []
        if owner.kind == .function { if let b = sema.checkBody(of: owner) { bodies.append(b) } } else {
            for a in owner.accessors where a.accessorKind == .get || a.accessorKind == .read { if let b = sema.checkBody(of: a) { bodies.append(b) } }
            if bodies.isEmpty, let b = sema.checkInitializer(of: owner) { bodies.append(b) }
        }
        for b in bodies {
            for n in b.nodes where n.kind == .underlyingToOpaque && n.first >= 0 {
                var work = [(n.type, b[n.first].type)], steps = 0
                while let (hidden, real) = work.popLast(), steps < 10_000 {
                    steps += 1
                    if types.kind(hidden) == .opaque {
                        let i = Int(types.operand(hidden, 0))
                        if Int(types.payload(hidden)) == Int(owner.id), i < out.count, out[i].isNone { out[i] = real }
                    } else if types.kind(hidden) == types.kind(real) {
                        var inner: [SwlType] = []
                        types.forEachOperand(hidden) { inner.append($0) }
                        var at = 0
                        types.forEachOperand(real) { if at < inner.count { work.append((inner[at], $0)) }; at += 1 }
                    }
                }
            }
        }
        return out
    }
}
