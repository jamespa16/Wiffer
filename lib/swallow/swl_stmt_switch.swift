// Whether a `switch` has a case for every value: a matrix of patterns is taken apart
// column by column until a row covers everything or a value is left that none does.
// What counts as covered follows lib/Sema's TypeCheckSwitchStmt.cpp; the method is
// Maranget's ("Warnings for pattern matching", 2007), not its algebra of spaces.

/// A pattern without its names.
private indirect enum SwlShape {
    case any
    /// An enum element's declaration, or 0 and -1 for false and true; -2 for a tuple.
    case part(Int32, [SwlShape])
}

extension SwlExprChecker {
    private static let maxSwitchWork = 400_000

    /// Nil for a pattern that may not match for reasons that aren't its form.
    private func shape(_ id: Int32) -> SwlShape? {
        let node = body[id]
        func all(_ list: [Int32]) -> [SwlShape]? {
            var out: [SwlShape] = []
            for c in list { guard let s = shape(c) else { return nil }; out.append(s) }
            return out
        }
        switch node.kind {
        case .namedPattern, .anyPattern: return .any
        case .typedPattern: return shape(node.first)
        case .tuplePattern: return all(body.children(id)).map { .part(-2, $0) }
        case .boolPattern: return .part(node.value == 1 ? -1 : 0, [])
        case .somePattern:
            guard let some = optionalDecl?.memberTable[types.name("some")]?.first(where: { $0.kind == .enumElement }) else { return nil }
            return shape(node.first).map { .part(some.id, [$0]) }
        case .isPattern:
            guard node.value == SwlCastKind.coercion.rawValue else { return nil }
            return node.first < 0 ? .any : shape(node.first)
        case .enumPattern:
            guard node.decl >= 0 else { return nil }
            let count = sema.params(of: sema.decls[Int(node.decl)]).count
            if count == 0 { return .part(node.decl, []) }
            guard node.first >= 0, let inner = shape(node.first) else { return nil }
            switch inner {
            case .any: return .part(node.decl, [SwlShape](repeating: .any, count: count))
            case .part(-2, let list) where list.count == count && (count > 1 || body.children(node.first).count == 1 && types.kind(body[node.first].type) != .tuple): return .part(node.decl, list)
            default: return count == 1 ? .part(node.decl, [inner]) : nil
            }
        default: return nil
        }
    }

    private struct Constructor { var id: Int32; var name: String; var payload: [SwlType] }

    /// The forms that values of a type have; nil if there are too many to list.
    private func constructors(_ type: SwlType) -> [Constructor]? {
        if types.kind(type) == .tuple { return [Constructor(id: -2, name: "", payload: types.tupleElements(type).map(\.type))] }
        if type == boolType { return [Constructor(id: -1, name: "true", payload: []), Constructor(id: 0, name: "false", payload: [])] }
        guard let d = nominal(type), d.kind == .enum else { return nil }
        return sema.enumElements(of: d).compactMap { element, payload in
            if sema.isUnavailable(element) { return nil }
            let context = sema.contextSubstitution(of: element.parent!, for: type)
            let list = payload.map { sema.substitute($0.type, context.params, context.args) }
            if list.contains(where: { isStructurallyEmpty($0) }) { return nil }
            return Constructor(id: element.id, name: "." + sema.fullName(element), payload: list)
        }
    }
    private func isStructurallyEmpty(_ t: SwlType) -> Bool {
        if types.kind(t) == .tuple { return types.tupleElements(t).contains { isStructurallyEmpty($0.type) } }
        guard let d = nominal(t), d.kind == .enum else { return false }
        return sema.enumElements(of: d).isEmpty
    }

    /// A value that no row matches, as text for each column; nil if there is none.
    private func missing(_ rows: [[SwlShape]], _ columns: [SwlType], _ work: inout Int) -> [String]? {
        work += rows.count + 1
        if work > SwlExprChecker.maxSwitchWork { return nil }
        guard let type = columns.first else { return rows.isEmpty ? [] : nil }
        if rows.isEmpty { return columns.map { _ in "_" } }
        let rest = Array(columns.dropFirst())
        let hasParts = rows.contains { if case .part = $0[0] { return true }; return false }
        guard hasParts, let list = constructors(type) else {
            let left = rows.compactMap { row -> [SwlShape]? in if case .any = row[0] { return Array(row.dropFirst()) }; return nil }
            return missing(left, rest, &work).map { ["_"] + $0 }
        }
        for c in list {
            var inside: [[SwlShape]] = []
            for row in rows {
                switch row[0] {
                case .any: inside.append([SwlShape](repeating: .any, count: c.payload.count) + row.dropFirst())
                case .part(let id, let parts): if id == c.id, parts.count == c.payload.count { inside.append(parts + row.dropFirst()) }
                }
            }
            guard let found = missing(inside, c.payload + rest, &work) else { if work > SwlExprChecker.maxSwitchWork { return nil }; continue }
            let own = found.prefix(c.payload.count)
            var text = c.name
            if c.id == -2 { text = "(" + swlJoined(Array(own), ", ") + ")" }
            else if !own.isEmpty, own.contains(where: { $0 != "_" }) || c.payload.count == 1 {
                let d = sema.decls[Int(c.id)]
                text = "." + types.text(d.name) + "(" + swlJoined(own.enumerated().map { i, v in (i < d.labels.count && !d.labels[i].isEmpty ? types.text(d.labels[i]) + ": " : "") + v }, ", ") + ")"
            }
            return [text] + found.dropFirst(c.payload.count)
        }
        return nil
    }

    private func rows(_ clauses: [Int32]) -> [[SwlShape]] {
        var out: [[SwlShape]] = []
        for clause in clauses {
            for item in body.children(clause).prefix(Int(body[clause].value)) where body[body.child(item, 1)].kind == .none {
                if let s = shape(body[item].first) { out.append([s]) }
            }
        }
        return out
    }

    func checkExhaustive(_ id: Int32) {
        if hasErrors { return }
        let children = body.children(id)
        let type = rvalues(body[children[0]].type)
        if type.isError { return }
        if children.count == 1 {
            if !isStructurallyEmpty(type) { fail(id, "'switch' statement body must have at least one 'case' or 'default' block; do you want to add a default case?") }
            return
        }
        var work = 0
        let left = missing(rows(Array(children.dropFirst())), [type], &work)
        if work > SwlExprChecker.maxSwitchWork { fail(id, "the compiler is unable to check that this switch is exhaustive in reasonable time; do you want to add a default clause?") }
        else if let left { fail(id, "switch must be exhaustive: add missing case '\(left[0])'") }
    }

    /// Whether the clauses of a `do` catch every value of a type.
    func catchesAll(_ id: Int32, _ type: SwlType) -> Bool {
        var work = 0
        return missing(rows(Array(body.children(id).dropFirst())), [type], &work) == nil && work <= SwlExprChecker.maxSwitchWork
    }
}
