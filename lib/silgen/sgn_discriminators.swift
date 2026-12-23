// Numbers for what has no name of its own or one that isn't unique: closures, `defer`
// blocks and local declarations, counted in the order of the source.
//
// Ported from SetLocalDiscriminators in Swift's lib/Sema/TypeCheckStmt.cpp (Apache
// License 2.0 with Runtime Library Exception; swift.org).

/// The names of what is inside one body, by node.
struct SgnBodyNames {
    var closures: [Int32: SgnClosureName] = [:]
    var defers: [Int32: SgnContext] = [:]
    /// Those of the values of local variables with observers: they are trees of their own.
    var values: [Int32: SgnBodyNames] = [:]
}

private struct SgnCounters {
    var closures = 0
    var autoclosures = 0
    var names: [Int32: Int] = [:]
    var defers = 0
    /// Top-level code goes on where the statement before stopped.
    var first = 0
    init(_ first: Int = 0) { closures = first; autoclosures = first; defers = first; self.first = first }
    var highest: Int { names.values.reduce(max(closures, autoclosures, defers)) { max($0, $1) } }
}

extension SgnNames {
    /// Whether a node is all of an expression.
    private func isWhole(_ id: Int32, of root: Int32, _ body: SwlBody) -> Bool {
        var at = root
        while at >= 0, at != id {
            switch body[at].kind {
            case .paren, .functionConversion: at = body.child(at, 0)
            default: return false
            }
        }
        return at == id
    }
    /// Numbers everything in a body and sets the numbers of its local declarations.
    func number(_ body: SwlBody, _ context: SgnContext) -> SgnBodyNames {
        var out = SgnBodyNames(), next = 0
        number(body, context, body.root, &next, &out)
        return out
    }
    /// Whether a statement of a file has closures, or else functions, of its own: swiftc
    /// numbers only such, and those with closures first, as the checker asks for them.
    func numbered(_ body: SwlBody, _ root: Int32) -> (closures: Bool, functions: Bool) {
        var work = [root], functions = false
        while let id = work.popLast() {
            guard id >= 0 else { continue }
            switch body[id].kind {
            case .closure, .autoclosure: return (true, functions)
            case .deferStmt: functions = true; continue
            case .localDecl: functions = true
            default: break
            }
            work += body.children(id)
        }
        return (false, functions)
    }
    /// One statement of a file, say. `next`: the number to begin with, and the next one's.
    func number(_ whole: SwlBody, _ context: SgnContext, _ root: Int32, _ next: inout Int, _ out: inout SgnBodyNames) {
        guard root >= 0 else { return }
        // Contexts and their counters; a closure's own start at 0.
        var scopes: [(context: SgnContext, counters: Int)] = [(context, 0)]
        var counters = [SgnCounters(next)]
        func local(_ d: SwlDecl, _ c: Int) {
            let n = counters[c].names[d.name.id] ?? counters[c].first
            counters[c].names[d.name.id] = n + 1
            localIndex[d.id] = n
        }
        func count(_ name: Int32, _ n: Int, _ c: Int) { counters[c].names[name] = (counters[c].names[name] ?? counters[c].first) + n }
        if case .decl(let d) = context, d.kind.isFunction {
            for p in sema.params(of: d) where !p.name.isEmpty { counters[0].names[p.name.id] = 1 }
        }
        func isForC(_ t: SwlType) -> Bool { sema.types.kind(t) == .function && SwlFunctionFlags(rawValue: sema.types.payload(t)).contains(.conventionC) }
        var forC: Set<Int64> = [], evaluated: Set<Int64> = []
        var body = whole, at: Int32 = -1, own = SgnBodyNames()
        var stack: [(node: Int32, scope: Int, value: Int32)] = [(root, 0, -1)], values: [Int32: SwlBody] = [:]
        while let (id, scope, value) = stack.popLast() {
            if id == -2 {
                // The end of such a value.
                out.values[at] = own
                (body, at) = (whole, -1)
                continue
            }
            if value != at { (body, at, own) = (values[value]!, value, SgnBodyNames()) }
            let node = body[id]
            let c = scopes[scope].counters
            var inner = scope
            switch node.kind {
            case .closure where !body.closures[Int(node.value)].captureList.isEmpty && evaluated.insert(Int64(at) << 32 | Int64(id)).inserted:
                // What its capture list evaluates comes before it.
                stack.append((id, scope, at))
                for x in body.closures[Int(node.value)].captureList.reversed() { stack.append((x.value, scope, at)) }
                continue
            case .closure:
                var type = sema.types.sgnForSwift(node.type)
                // A C function always escapes.
                if isForC(node.type) || forC.contains(Int64(at) << 32 | Int64(id)) { type = sema.types.sgnEscaping(type) }
                // The generator's result escapes, whatever the parameter is.
                if case .defaultArgument = scopes[scope].context, isWhole(id, of: root, body) { type = sema.types.sgnEscaping(type) }
                let name = SgnClosureName(type: type, index: counters[c].closures, isAuto: false, context: scopes[scope].context)
                counters[c].closures += 1
                if at < 0 { out.closures[id] = name } else { own.closures[id] = name }
                counters.append(SgnCounters())
                for p in body.closures[Int(node.value)].params { local(p, counters.count - 1) }
                scopes.append((.closure(name), counters.count - 1))
                inner = scopes.count - 1
            case .autoclosure:
                let name = SgnClosureName(type: node.type, index: counters[c].autoclosures, isAuto: true, context: scopes[scope].context)
                counters[c].autoclosures += 1
                if at < 0 { out.closures[id] = name } else { own.closures[id] = name }
                scopes.append((.closure(name), c))
                inner = scopes.count - 1
                if node.value >= 0 { for p in body.closures[Int(node.value)].captureList { stack.append((p.value, scope, at)) } }
            case .deferStmt:
                let place = SgnContext.deferred(counters[c].defers, scopes[scope].context)
                counters[c].defers += 1
                if at < 0 { out.defers[id] = place } else { own.defers[id] = place }
                counters.append(SgnCounters())
                scopes.append((place, counters.count - 1))
                inner = scopes.count - 1
            case .localDecl, .namedPattern:
                // A value's own variable has its number.
                if node.decl >= 0, node.decl != at, sema.decls[Int(node.decl)].isLocal {
                    local(sema.decls[Int(node.decl)], c)
                    switch scopes[scope].context {
                    case .closure, .deferred: localContext[node.decl] = scopes[scope].context
                    default: break
                    }
                    let d = sema.decls[Int(node.decl)]
                    if node.kind == .localDecl, at < 0, d.kind == .variable, !d.modifiers.contains(.lazy), let v = body.nested.first(where: { $0.owner === d && $0.parameter < 0 }), v.root >= 0 {
                        values[d.id] = v
                        stack.append((-2, scope, d.id))
                        stack.append((v.root, scope, d.id))
                    }
                }
            case .caseClause:
                // The variables of its body are others than those of its patterns.
                var names: Set<Int32> = [], work: [Int32] = []
                for item in body.children(id) where item >= 0 && body[item].kind == .caseItem { work.append(body.child(item, 0)) }
                while let p = work.popLast() {
                    guard p >= 0 else { continue }
                    if body[p].kind == .namedPattern, body[p].decl >= 0 { names.insert(sema.decls[Int(body[p].decl)].name.id) }
                    work += body.children(p)
                }
                for n in names { count(n, 1, c) }
            case .functionConversion where isForC(node.type):
                var x = body.child(id, 0)
                while x >= 0, body[x].kind == .paren || body[x].kind == .functionConversion { x = body.child(x, 0) }
                if x >= 0 { forC.insert(Int64(at) << 32 | Int64(x)) }
            case .forStmt: count(-2, 1, c)
            case .tap: count(-3, 1, c)
            default: break
            }
            var children = body.children(id)
            // `x.f` that isn't called: `x` comes before the closure that is made for it.
            if node.kind == .dotSyntaxCall, children.count == 2, body[children[0]].kind == .autoclosure { children.reverse() }
            for child in children.reversed() { stack.append((child, inner, at)) }
        }
        next = counters[0].highest
    }
}
