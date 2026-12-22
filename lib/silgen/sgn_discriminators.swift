// Numbers for what has no name of its own or one that isn't unique: closures, `defer`
// blocks and local declarations, counted in the order of the source.
//
// Ported from SetLocalDiscriminators in Swift's lib/Sema/TypeCheckStmt.cpp (Apache
// License 2.0 with Runtime Library Exception; swift.org).

/// The names of what is inside one body, by node.
struct SgnBodyNames {
    var closures: [Int32: SgnClosureName] = [:]
    var defers: [Int32: SgnContext] = [:]
}

private struct SgnCounters {
    var closures = 0
    var autoclosures = 0
    var names: [Int32: Int] = [:]
    var defers = 0
}

extension SgnNames {
    /// Numbers everything in a body and sets the numbers of its local declarations.
    func number(_ body: SwlBody, _ context: SgnContext) -> SgnBodyNames {
        var out = SgnBodyNames()
        guard body.root >= 0 else { return out }
        // Contexts and their counters; a closure's own start at 0.
        var scopes: [(context: SgnContext, counters: Int)] = [(context, 0)]
        var counters = [SgnCounters()]
        func local(_ d: SwlDecl, _ c: Int) {
            let n = counters[c].names[d.name.id] ?? 0
            counters[c].names[d.name.id] = n + 1
            localIndex[d.id] = n
        }
        if case .decl(let d) = context, d.kind.isFunction {
            for p in sema.params(of: d) where !p.name.isEmpty { counters[0].names[p.name.id] = 1 }
        }
        var stack: [(node: Int32, scope: Int)] = [(body.root, 0)]
        while let (id, scope) = stack.popLast() {
            let node = body[id]
            let c = scopes[scope].counters
            var inner = scope
            switch node.kind {
            case .closure:
                let name = SgnClosureName(type: node.type, index: counters[c].closures, isAuto: false, context: scopes[scope].context)
                counters[c].closures += 1
                out.closures[id] = name
                counters.append(SgnCounters())
                for p in body.closures[Int(node.value)].params { local(p, counters.count - 1) }
                scopes.append((.closure(name), counters.count - 1))
                inner = scopes.count - 1
            case .autoclosure:
                let name = SgnClosureName(type: node.type, index: counters[c].autoclosures, isAuto: true, context: scopes[scope].context)
                counters[c].autoclosures += 1
                out.closures[id] = name
                scopes.append((.closure(name), c))
                inner = scopes.count - 1
            case .deferStmt:
                let place = SgnContext.deferred(counters[c].defers, scopes[scope].context)
                counters[c].defers += 1
                out.defers[id] = place
                counters.append(SgnCounters())
                scopes.append((place, counters.count - 1))
                inner = scopes.count - 1
            case .localDecl, .namedPattern:
                if node.decl >= 0 { local(sema.decls[Int(node.decl)], c) }
            default: break
            }
            for child in body.children(id).reversed() { stack.append((child, inner)) }
        }
        return out
    }
}
