// Statements and patterns from syntax: the first step of the expression checker for
// what isn't an expression (swl_expr_make.swift). After lib/Sema's PreCheckTarget.cpp and
// ResolvePattern in TypeCheckPattern.cpp (swl_expr.swift).

/// Something that `break` and `continue` can leave.
struct SwlJump {
    var node: Int32
    var label: SwlName
    var isLoop: Bool
    /// `break` without a label leaves it.
    var isDefault: Bool
    var isSwitch = false
    /// The `fallthrough`s of the case of a switch that is being made.
    var falls: [Int32] = []
}

/// What a pattern whose meaning depends on the type it is matched with was written as.
struct SwlPatternSource {
    var expr: ExprSyntax
    var scopes: [(name: SwlName, decl: SwlDecl, closure: Int32)]
    var closure: Int32
}

extension SwlExprChecker {
    // MARK: Blocks

    /// The statements of a block, whose declarations go into the current scope.
    func make(statements list: CodeBlockItemListSyntax) -> [Int32] {
        // Functions and types can be used before their place.
        let start = scopes.count
        var locals: [Int: [SwlDecl]] = [:]
        for item in list {
            guard case .decl(let d) = item.item, !d.is(VariableDeclSyntax.self) else { continue }
            if d.is(ImportDeclSyntax.self) { fail(span(d), "an import is only valid at file scope"); continue }
            let made = sema.makeDecls(d, in: context, file)
            for decl in made {
                if decl.kind == .extension || decl.kind.isOperator || decl.kind == .precedenceGroup || decl.kind == .enumElement { fail(span(d), "this declaration is only valid at file scope"); continue }
                if decl.kind.isNominal {
                    for member in decl.members { decl.memberTable[member.name, default: []].append(member) }
                    decl.hasMemberTable = true
                    sema.fillMemberTables(of: decl)
                }
                if decl.kind.isType { context.memberTable[decl.name, default: []].append(decl) }
                declare(decl)
            }
            locals[offset(d.position)] = made
        }
        var out: [Int32] = []
        let first = scopes.count, firstLocal = localIDs.count
        for item in list {
            if case .decl(let d) = item.item {
                if let v = d.as(VariableDeclSyntax.self) { out += make(variables: v) }
                else { for decl in locals[offset(d.position)] ?? [] { out.append(localDecl(decl, span(d))) } }
            } else { out += make(item: item) }
        }
        if start < scopes.count {
            // Two variables are seen where the second one is made.
            let made = scopes[start...].map(\.decl).filter { !$0.modifiers.contains(.implicit) }.sorted { $0.offset < $1.offset }
            var byName: [SwlName: [SwlDecl]] = [:]
            for d in made { byName[d.name, default: []].append(d) }
            let twice = byName.values.filter { $0.count > 1 && $0.contains { $0.kind != .variable } }
            for list in twice.sorted(by: { $0[0].offset < $1[0].offset }) { sema.checkRedeclarations(ofBlock: list) }
        }
        // Every local declaration in here, however deep, can use the variables after it.
        if firstLocal < localIDs.count, first < scopes.count {
            var block = SwlLocalBlock(first: localIDs[firstLocal], last: localIDs.last!)
            for entry in scopes[first...] where entry.decl.kind == .variable { block.variables[entry.name] = entry }
            if !block.variables.isEmpty { localBlocks.append(block) }
        }
        return out
    }
    func make(item: CodeBlockItemSyntax) -> [Int32] {
        switch item.item {
        case .decl: return []
        case .stmt(let s): return [make(statement: s, .empty)]
        case .expr(let e):
            if let e = e.as(IfExprSyntax.self) { return [make(ifStatement: e, .empty)] }
            if let e = e.as(SwitchExprSyntax.self) { return [make(switchStatement: e, .empty)] }
            // swiftc's own parser takes every `yield` of a coroutine for the statement, swift-syntax `yield(x)` for a call.
            if closure < 0, context.kind == .accessor, [.read, .modify, .yieldingBorrow, .yieldingMutate].contains(context.accessorKind),
               let call = e.as(FunctionCallExprSyntax.self), call.trailingClosure == nil, call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text == "yield" {
                return [body.add(.yieldStmt, span(e), call.arguments.map { make($0.expression) })]
            }
            return [make(e)]
        }
    }
    private func snapshot() -> SwlScopeSnapshot {
        var n = 0
        while n < scopes.count, n < snapshotBase.count, scopes[n].decl === snapshotBase[n].decl, scopes[n].closure == snapshotBase[n].closure { n += 1 }
        // A new base only for much that is new: all of them together stay small.
        if scopes.count - n > max(64, n / 16) { snapshotBase = scopes; n = scopes.count }
        return SwlScopeSnapshot(base: snapshotBase, count: n, own: Array(scopes[n...]))
    }
    private func localDecl(_ decl: SwlDecl, _ range: SwlRange) -> Int32 {
        let id = body.add(.localDecl, range)
        body[id].decl = decl.id
        localHome[id] = closure
        snapshots[id] = snapshot()
        localIDs.append(id)
        sema.localHomes[decl.id] = (self, id)
        return id
    }
    func make(block: CodeBlockSyntax) -> Int32 {
        inScope { body.add(.brace, span(block), make(statements: block.statements)) }
    }

    /// `let _ = f()`, `let (_, _) = p`: nothing to declare, only something to do.
    private func bindsNothing(_ binding: PatternBindingSyntax) -> Bool {
        var stack = [binding.pattern]
        while let pattern = stack.popLast() {
            if let tuple = pattern.as(TuplePatternSyntax.self) { stack += tuple.elements.map(\.pattern) }
            else if !pattern.is(WildcardPatternSyntax.self) { return false }
        }
        return true
    }
    /// The bindings outside of any function that aren't a global variable's.
    func make(topLevel d: VariableDeclSyntax) -> [Int32] { make(variables: d, d.bindings.filter { bindsNothing($0) }) }
    private func make(variables d: VariableDeclSyntax) -> [Int32] { make(variables: d, Array(d.bindings)) }
    private func make(variables d: VariableDeclSyntax, _ bindings: [PatternBindingSyntax]) -> [Int32] {
        if bindings.contains(where: { $0.accessorBlock != nil }) || d.modifiers.contains(where: { $0.name.tokenKind == .keyword(.lazy) }) {
            // Computed, observed or lazy: like one that isn't local.
            let made = sema.makeDecls(DeclSyntax(d), in: context, file)
            return made.map { decl in
                let id = localDecl(decl, span(d))
                declare(decl)
                return id
            }
        }
        let isLet = d.bindingSpecifier.tokenKind == .keyword(.let)
        var out: [Int32] = []
        var made: [(SwlDecl)] = []
        for binding in bindings {
            let type = swlWrittenType(binding)
            let value = binding.initializer.map { make($0.value) } ?? implicitNil(binding, d)
            patternDecls = []
            var pattern = inPattern(isLet) { make(pattern: binding.pattern) }
            if let type {
                pattern = typed(pattern, type, binding.initializer?.value, isBinding: true)
                if let owner = patternDecls.first, !owner.opaqueConstraints.isEmpty, binding.initializer == nil, binding.accessorBlock == nil {
                    fail(span(type), "property declares an opaque return type, but has no initializer expression from which to infer an underlying type")
                }
            }
            if binding.id == d.bindings.first?.id, let first = patternDecls.first {
                sema.checkLocalModifiers(d.modifiers, isLet: isLet, first)
                sema.checkLocalAttributes(d.attributes, first)
            }
            checkNames()
            for decl in patternDecls {
                sema.addModifiers(d.modifiers, to: decl)
                if !decl.modifiers.isDisjoint(with: [.weak, .unowned, .unmanaged]) { ownedLocals.append(decl) }
                decl.binding = binding
                if value == nil { uninitialized.insert(decl.id) }
            }
            let range = SwlRange(offset(swlStart(d)), span(binding).end)
            out.append(body.add(.bindingDecl, range, [pattern, value ?? body.add(.none, range)]))
            made += patternDecls
            // Seen from the next one on.
            for decl in patternDecls { declareVariable(decl) }
        }
        return out
    }

    // MARK: Statements

    /// `discard self`, which only a consuming member of what has a deinitializer can say.
    /// (visitDiscardStmt)
    private func whyNotDiscardable(_ e: ExprSyntax) -> String? {
        if closure >= 0 { return "'discard' statement cannot appear in closure" }
        let member = context.kind == .accessor ? context.storage ?? context : context
        guard context.kind.isFunction, member.isInTypeContext, let nominal = member.nominalParent else { return "'discard' statement cannot appear in a function outside a type" }
        if member.isStatic || context.kind == .initializer || context.kind == .deinitializer { return "'discard' statement cannot appear in static method, initializer or deinitializer" }
        if let copyable = sema.known(sema.names.Copyable), sema.satisfies(sema.selfType(of: nominal), copyable, signature) { return "'discard' statement can only appear in noncopyable type's member" }
        if !nominal.members.contains(where: { $0.kind == .deinitializer }) { return "'discard' has no effect for type '\(types.text(nominal.name))' unless it has a deinitializer" }
        if nominal.module !== context.module { return "can only 'discard' type '\(types.text(nominal.name))' from the same module" }
        if e.as(DeclReferenceExprSyntax.self).map({ $0.baseName.tokenKind == .keyword(.self) }) != true { return "you can only discard 'self'" }
        return context.modifiers.isDisjoint(with: [.consuming, .legacyConsuming]) ? "'discard' statement can only appear in consuming instance method" : nil
    }

    private func make(statement s: StmtSyntax, _ label: SwlName) -> Int32 {
        let range = span(s)
        func value(_ kind: SwlNodeKind, _ e: ExprSyntax?) -> Int32 { body.add(kind, range, e.map { [make($0)] } ?? []) }
        switch s.as(StmtSyntaxEnum.self) {
        case .labeledStmt(let s):
            if sema.isReserved(sema.name(s.label)) { fail(span(s.label), sema.reservedMessage(sema.name(s.label))) }
            let isLabelled = [.forStmt, .whileStmt, .repeatStmt, .doStmt].contains(s.statement.kind)
                || s.statement.as(ExpressionStmtSyntax.self).map { [.ifExpr, .switchExpr].contains($0.expression.kind) } ?? false
            if !isLabelled { fail(span(s.label), "labels are only valid on loops, if, and switch statements") }
            let id = make(statement: s.statement, sema.name(s.label))
            body[id].start = Int32(span(s).start)
            return id
        case .expressionStmt(let s):
            if let e = s.expression.as(IfExprSyntax.self) { return make(ifStatement: e, label) }
            if let e = s.expression.as(SwitchExprSyntax.self) { return make(switchStatement: e, label) }
            return make(s.expression)
        case .returnStmt(let s):
            if isInDefer { fail(range, "'return' cannot transfer control out of a defer statement") }
            return value(.returnStmt, s.expression)
        case .throwStmt(let s): return value(.throwStmt, s.expression)
        case .discardStmt(let s):
            let id = value(.discardStmt, s.expression)
            if let message = whyNotDiscardable(s.expression) { fail(span(s.discardKeyword), message) }
            return id
        case .yieldStmt(let s):
            switch s.yieldedExpressions {
            case .single(let e): return value(.yieldStmt, e)
            case .multiple(let list): return body.add(.yieldStmt, range, list.elements.map { make($0.expression) })
            }
        case .breakStmt(let s): return jump(.breakStmt, s.label, range)
        case .continueStmt(let s): return jump(.continueStmt, s.label, range)
        case .fallThroughStmt:
            let id = body.add(.fallthroughStmt, range)
            if let at = jumps.lastIndex(where: { $0.isSwitch }) { jumps[at].falls.append(id) }
            else { fail(range, "'fallthrough' is only allowed inside a switch") }
            return id
        case .deferStmt(let s):
            let outer = (jumps, isInDefer)
            (jumps, isInDefer) = ([], true)
            defers += 1
            defer { (jumps, isInDefer) = outer; defers -= 1 }
            return body.add(.deferStmt, range, [make(block: s.body)])
        case .guardStmt(let s):
            let id = body.add(.guardStmt, range)
            // What the conditions declare is there after the statement, not in its body.
            let before = scopes
            let conditions = make(conditions: s.conditions)
            let after = scopes
            scopes = before
            let block = make(block: s.body)
            scopes = after
            body.setChildren(id, conditions + [block])
            body[id].value = Int32(conditions.count)
            return id
        case .whileStmt(let s):
            let id = body.add(.whileStmt, range)
            inJump(id, label, isLoop: true) {
                inScope {
                    let conditions = make(conditions: s.conditions)
                    body.setChildren(id, conditions + [make(block: s.body)])
                    body[id].value = Int32(conditions.count)
                }
            }
            return id
        case .repeatStmt(let s):
            let id = body.add(.repeatStmt, range)
            inJump(id, label, isLoop: true) { body.setChildren(id, [make(block: s.body), make(s.condition)]) }
            return id
        case .forStmt(let s):
            if s.awaitKeyword != nil { fail(range, "'for await' needs the '_Concurrency' module") }
            let id = body.add(.forStmt, range)
            body[id].value = Int32(body.loops.count)
            body.loops.append(SwlLoop())
            let sequence = make(s.sequence)
            inJump(id, label, isLoop: true) {
                inScope {
                    patternDecls = []
                    var pattern = inPattern(nil) { make(pattern: s.pattern) }
                    if s.caseKeyword == nil {
                        // `for x in` is a `let` already; `for var x in` isn't.
                        var open = [s.pattern]
                        while let p = open.popLast() {
                            if let tuple = p.as(TuplePatternSyntax.self) { open += tuple.elements.map(\.pattern) }
                            else if let bound = p.as(ValueBindingPatternSyntax.self), bound.bindingSpecifier.tokenKind == .keyword(.let) { fail(span(bound), "'let' pattern cannot appear nested in an already immutable context") }
                        }
                    }
                    if s.caseKeyword != nil { body[id].flags.insert(.explicit) }
                    if let type = s.typeAnnotation?.type { pattern = typed(pattern, type) }
                    if s.caseKeyword == nil { checkNames() }
                    for decl in patternDecls { declare(decl) }
                    let clause = s.whereClause.map { make($0.condition) } ?? body.add(.none, range)
                    body.setChildren(id, [pattern, sequence, clause, make(block: s.body)])
                }
            }
            return id
        case .doStmt(let s):
            let id = body.add(.doStmt, range)
            inJump(id, label, isLoop: false, isDefault: false) {
                if s.throwsClause != nil, s.catchClauses.isEmpty { fail(range, "a 'do' statement with a 'throws' clause must have at least one 'catch'") }
                if let clause = s.throwsClause { body[id].thrown = clause.type.map { resolve(thrown: $0) } ?? types.anyError; body[id].flags.insert(.explicit) }
                let block = make(block: s.body)
                body.setChildren(id, [block] + s.catchClauses.map { make(catch: $0) })
            }
            return id
        case .thenStmt(let s): return value(.thenStmt, s.expression)
        case .missingStmt: return error(s, "expected a statement")
        }
    }

    private func inJump(_ id: Int32, _ label: SwlName, isLoop: Bool, isDefault: Bool = true, _ make: () -> Void) {
        open(id, label, isLoop: isLoop, isDefault: isDefault)
        make()
        jumps.removeLast()
    }
    private func open(_ id: Int32, _ label: SwlName, isLoop: Bool, isDefault: Bool) {
        if !label.isEmpty, jumps.contains(where: { $0.label == label }) { fail(id, "label '\(types.text(label))' cannot be reused on an inner statement") }
        jumps.append(SwlJump(node: id, label: label, isLoop: isLoop, isDefault: isDefault))
    }
    private func jump(_ kind: SwlNodeKind, _ label: TokenSyntax?, _ range: SwlRange) -> Int32 {
        let id = body.add(kind, range)
        let name = label.map { sema.name($0) } ?? .empty
        let what = kind == .breakStmt ? "break" : "continue"
        let found = jumps.last { name.isEmpty ? $0.isDefault && (kind == .breakStmt || $0.isLoop) : $0.label == name }
        guard let found else {
            fail(range, name.isEmpty ? (kind == .breakStmt ? "unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do" : "'continue' is only allowed inside a loop")
                                     : "cannot find label '\(types.text(name))' in scope")
            return id
        }
        if kind == .continueStmt, !found.isLoop { fail(range, "'\(what)' cannot be used with a label that is not a loop's") }
        body[id].value = found.node
        return id
    }

    private func make(conditions list: ConditionElementListSyntax) -> [Int32] {
        list.map { element in
            let range = span(element.condition)
            switch element.condition {
            case .expression(let e): return make(e)
            case .availability(let c):
                if c.availabilityKeyword.tokenKind == .poundAvailable, context.module !== sema.swift,
                   !c.availabilityArguments.contains(where: { if case .token(let t) = $0.argument { t.text == "*" } else { false } }) {
                    fail(range, "must handle potential future platforms with '*'")
                }
                return body.add(.availableCondition, range)
            case .matchingPattern(let c):
                let value = make(c.initializer.value)
                patternDecls = []
                var pattern = inPattern(nil) { make(pattern: c.pattern) }
                if let type = c.typeAnnotation?.type { pattern = typed(pattern, type) }
                for decl in patternDecls { declare(decl) }
                return body.add(.bindingCondition, range, [pattern, value])
            case .optionalBinding(let c):
                let value: Int32
                if let given = c.initializer?.value { value = make(given) }
                else if let name = c.pattern.as(IdentifierPatternSyntax.self) { value = make(name: DeclReferenceExprSyntax(baseName: name.identifier), at: span(name)) }
                else { value = error(c, "unwrap condition requires a valid identifier") }
                patternDecls = []
                var pattern = inPattern(c.bindingSpecifier.tokenKind == .keyword(.let)) { make(pattern: c.pattern) }
                var stack = [pattern]
                while let at = stack.popLast() {
                    if [.isPattern, .enumPattern, .somePattern, .boolPattern, .exprPattern].contains(body[at].kind) { fail(range, "pattern matching in a condition requires the 'case' keyword"); break }
                    stack += body.children(at)
                }
                if let type = c.typeAnnotation?.type { pattern = typed(pattern, type) }
                for decl in patternDecls { declare(decl) }
                if let me = selfDecl, patternDecls.count == 1, patternDecls[0].name == me.name, body[value].kind == .declRef || body[value].kind == .paren {
                    var at = value
                    while body[at].kind == .paren { at = body[at].first }
                    if body[at].kind == .declRef, sema.decls[Int(body[at].decl)].name == me.name {
                        selves.unwrapped.insert(patternDecls[0].id)
                        if sema.decls[Int(body[at].decl)].modifiers.contains(.weak) { selves.valid.insert(patternDecls[0].id) }
                    }
                }
                pattern = body.add(.somePattern, at: pattern, [pattern])
                let id = body.add(.bindingCondition, range, [pattern, value])
                body[id].flags.insert(.explicit)
                return id
            }
        }
    }

    // MARK: If and switch

    func make(if e: IfExprSyntax, isExpression: Bool) -> Int32 { whole(make(ifStatement: e, .empty), span(e)) }
    func make(switch e: SwitchExprSyntax, isExpression: Bool) -> Int32 { whole(make(switchStatement: e, .empty), span(e)) }

    /// With all its `else if`s, each the last child of the one before.
    private func make(ifStatement first: IfExprSyntax, _ label: SwlName) -> Int32 {
        var chain: [(id: Int32, children: [Int32])] = [], next = Optional(first)
        let count = jumps.count
        var last: Int32 = -1
        while let e = next {
            let id = body.add(.ifStmt, span(e))
            open(id, chain.isEmpty ? label : .empty, isLoop: false, isDefault: false)
            let children = inScope { () -> [Int32] in
                let conditions = make(conditions: e.conditions)
                body[id].value = Int32(conditions.count)
                return conditions + [make(block: e.body)]
            }
            chain.append((id, children))
            next = nil
            switch e.elseBody {
            case .ifExpr(let other)?: next = other
            case .codeBlock(let block)?: last = make(block: block)
            case nil: last = body.add(.none, span(e))
            }
        }
        jumps.removeLast(jumps.count - count)
        for (id, children) in chain.reversed() {
            body.setChildren(id, children + [last])
            last = id
        }
        return last
    }

    /// `@unknown case _` (checkUnknownAttrRestrictions)
    private func check(unknown label: SwitchCaseLabelSyntax, isLast: Bool) {
        if label.caseItems.count != 1 { fail(span(label), "'@unknown' cannot be applied to multiple patterns") }
        if !isLast { fail(span(label), "'@unknown' can only be applied to the last case in a switch") }
        guard let item = label.caseItems.first else { return }
        if item.whereClause != nil { fail(span(item), "'where' cannot be used with '@unknown'") }
        var pattern = item.pattern.as(ExpressionPatternSyntax.self)?.expression
        while let list = pattern?.as(TupleExprSyntax.self)?.elements, list.count == 1 { pattern = list.first?.expression }
        if !item.pattern.is(WildcardPatternSyntax.self), pattern?.is(DiscardAssignmentExprSyntax.self) != true { fail(span(item), "'@unknown' is only supported for catch-all cases (\"case _\")") }
    }

    private func make(switchStatement e: SwitchExprSyntax, _ label: SwlName) -> Int32 {
        let id = body.add(.switchStmt, span(e))
        let subject = make(e.subject)
        inJump(id, label, isLoop: false) {
            var cases: [Int32] = []
            let here = jumps.count - 1
            jumps[here].isSwitch = true
            // The variables of the case before.
            var before: [SwlDecl] = []
            var hasDefault = false, isLate = false
            for (i, element) in e.cases.enumerated() {
                guard case .switchCase(let c) = element else { continue }
                if c.attribute?.attributeName.trimmedDescription == "unknown", case .case(let label) = c.label { check(unknown: label, isLast: i == e.cases.count - 1) }
                if hasDefault, !isLate { fail(span(c), "additional 'case' blocks cannot appear after the 'default' block of a 'switch'"); isLate = true }
                if case .default = c.label { hasDefault = true }
                cases.append(inScope {
                    var items: [Int32] = []
                    var shared: [SwlDecl] = []
                    switch c.label {
                    case .default(let d):
                        items = [body.add(.caseItem, span(d), [body.add(.anyPattern, span(d), [], .implicit), body.add(.none, span(d))])]
                    case .case(let label):
                        for item in label.caseItems {
                            items.append(make(item: item.pattern, item.whereClause, SwlRange(span(item).start, span(item).end), &shared, isFirst: items.isEmpty))
                        }
                    }
                    // What falls into this case has all its variables.
                    for fall in jumps[here].falls {
                        for d in shared {
                            if let same = before.first(where: { $0.name == d.name }) { fallsInto.append((id, same, d)) }
                            else { fail(fall, "'fallthrough' from a case which doesn't bind variable '\(types.text(d.name))'") }
                        }
                    }
                    jumps[here].falls = []
                    before = shared
                    let block = body.add(.brace, span(c.statements), make(statements: c.statements))
                    if c.statements.isEmpty { fail(span(c), "'case' label in a 'switch' must have at least one executable statement") }
                    let made = body.add(.caseClause, span(c), items + [block])
                    body[made].value = Int32(items.count)
                    return made
                })
            }
            for fall in jumps[here].falls { fail(fall, "'fallthrough' without a following 'case' or 'default' block") }
            body.setChildren(id, [subject] + cases)
        }
        return id
    }

    /// One pattern of a case, with its `where`. The items of a case share their variables.
    private func make(item pattern: PatternSyntax, _ clause: WhereClauseSyntax?, _ range: SwlRange, _ shared: inout [SwlDecl], isFirst: Bool) -> Int32 {
        patternDecls = []
        sharedDecls = isFirst ? nil : shared
        let made = inPattern(nil) { make(pattern: pattern) }
        sharedDecls = nil
        if isFirst {
            shared = patternDecls
            for decl in patternDecls { declare(decl) }
        } else if patternDecls.count != shared.count {
            for decl in shared where !patternDecls.contains(where: { $0 === decl }) { fail(range, "'\(types.text(decl.name))' must be bound in every pattern") }
        }
        let condition = clause.map { make($0.condition) } ?? body.add(.none, range)
        return body.add(.caseItem, range, [made, condition])
    }

    private func make(catch c: CatchClauseSyntax) -> Int32 {
        inScope {
            var items: [Int32] = []
            var shared: [SwlDecl] = []
            let range = span(c)
            for item in c.catchItems {
                guard let pattern = item.pattern else { continue }
                items.append(make(item: pattern, item.whereClause, SwlRange(span(item).start, span(item).end), &shared, isFirst: items.isEmpty))
            }
            if items.isEmpty {
                // `catch { }` declares `error`.
                let decl = makeLocal(types.name("error"), range.start, isLet: true)
                decl.modifiers.insert(.implicit)
                declare(decl)
                let pattern = body.add(.namedPattern, SwlRange(range.start, range.start), [], .implicit)
                body[pattern].decl = decl.id
                // `catch where ...` has a condition and no pattern.
                let condition = c.catchItems.first?.whereClause.map { make($0.condition) } ?? body.add(.none, range)
                items = [body.add(.caseItem, range, [pattern, condition], .implicit)]
            }
            let id = body.add(.caseClause, range, items + [make(block: c.body)])
            body[id].value = Int32(items.count)
            return id
        }
    }

    // MARK: If and switch as values

    /// Whether every branch gives a value or doesn't end, so that the statement can
    /// stand for a `return`.
    func canBeValue(_ id: Int32) -> Bool {
        var values: Set<Int32> = []
        return hasValues(id, &values) && jumpsOutOfValues(id, values).isEmpty
    }
    private func hasValues(_ id: Int32, _ values: inout Set<Int32>) -> Bool {
        values.insert(id)
        var hasValue = false
        func branch(_ block: Int32) -> Bool {
            let list = body.children(block)
            guard list.count == 1, let last = list.last else { return list.last.map { body[$0].kind == .throwStmt } ?? false }
            switch body[last].kind {
            case .throwStmt, .fallthroughStmt: return true
            case .thenStmt: hasValue = true; return true
            case .ifStmt, .switchStmt:
                if !hasValues(last, &values) { return false }
                hasValue = true
                return true
            default:
                if body[last].kind.isStatement { return false }
                hasValue = true
                return true
            }
        }
        for block in branches(id) { if block < 0 || !branch(block) { return false } }
        return hasValue
    }
    /// The `break`s, `continue`s, `return`s and `fallthrough`s below a node that leave an `if`
    /// or `switch` expression, and that expression's statement. `values`: the statements that
    /// are to become expressions.
    func jumpsOutOfValues(_ root: Int32, _ values: Set<Int32> = []) -> [(node: Int32, from: Int32)] {
        var out: [(node: Int32, from: Int32)] = []
        // What each loop and each statement with a label or cases is in.
        var homes: [Int32: Int32] = [:]
        // `isPast`: an expression began since the last `switch`.
        var stack: [(node: Int32, value: Int32, isPast: Bool)] = [(root, -1, false)]
        while let (id, value, wasPast) = stack.popLast() {
            var inside = value, isPast = wasPast
            switch body[id].kind {
            case .closure: (inside, isPast) = (-1, false)
            case .ifExpr, .switchExpr: (inside, isPast) = (body[id].first, true)
            case .returnStmt, .failStmt: if value >= 0 { out.append((id, value)) }
            case .breakStmt, .continueStmt:
                if value >= 0, body[id].value >= 0, homes[body[id].value] != value { out.append((id, value)) }
            case .fallthroughStmt:
                if isPast { out.append((id, value)) }
            case .ifStmt, .switchStmt, .doStmt, .forStmt, .whileStmt, .repeatStmt:
                // A `break` out of the `switch` that is the expression leaves it, too.
                homes[id] = value == id ? -2 : value
                if values.contains(id) { (inside, isPast) = (id, true) }
                if body[id].kind == .switchStmt { isPast = false }
            default: break
            }
            for c in body.children(id) where c >= 0 { stack.append((c, inside, isPast)) }
        }
        return out
    }
    /// What is wrong with `if` and `switch` expressions that only the whole body shows.
    func checkValues() {
        guard body.root >= 0, body.nodes.contains(where: { $0.kind == .ifExpr || $0.kind == .switchExpr }) else { return }
        func name(_ value: Int32) -> String { body[value].kind == .ifStmt ? "if" : "switch" }
        for (jump, value) in jumpsOutOfValues(body.root).reversed() {
            let what = switch body[jump].kind { case .breakStmt: "break"; case .continueStmt: "continue"; case .fallthroughStmt: "fallthrough"; default: "return" }
            fail(jump, "cannot use '\(what)' to transfer control out of '\(name(value))' expression")
        }
        // `if let x = if a { b } else { c } { x } else { d }` isn't one as a value itself.
        for node in body.nodes where node.kind == .ifExpr || node.kind == .switchExpr {
            var at = node.first
            var subjects: [Int32] = []
            if node.kind == .switchExpr { subjects.append(body[at].first) }
            while at >= 0, body[at].kind == .ifStmt {
                subjects += body.children(at).prefix(Int(body[at].value))
                at = body.child(at, Int(body[at].value) + 1)
            }
            while let id = subjects.popLast() {
                if id < 0 || body[id].kind == .closure { continue }
                if body[id].kind == .ifExpr || body[id].kind == .switchExpr {
                    fail(id, "'\(name(body[id].first))' may only be used as expression in return, throw, or as the source of an assignment")
                    continue
                }
                subjects += body.children(id)
            }
        }
    }
    /// The blocks of an `if` or `switch`; -1 for a missing `else`.
    func branches(_ id: Int32) -> [Int32] {
        if body[id].kind == .switchStmt { return body.children(id).dropFirst().map { body.child($0, Int(body[$0].value)) } }
        var out: [Int32] = []
        var at = id
        while body[at].kind == .ifStmt {
            let n = Int(body[at].value)
            out.append(body.child(at, n))
            at = body.child(at, n + 1)
        }
        out.append(body[at].kind == .none ? -1 : at)
        return out
    }
    /// The value of a closure's only expression, and of its branches if it is a statement.
    func markResults(_ value: Int32) {
        var stack = [value]
        while let v = stack.popLast() {
            body[v].flags.insert(.onlyResult)
            guard body[v].kind == .ifExpr || body[v].kind == .switchExpr else { continue }
            for block in branches(body[v].first) where block >= 0 {
                guard let last = body.children(block).last, body[last].kind == .thenStmt, body[last].first >= 0, body[body[last].first].flags.contains(.impliedResult) else { continue }
                stack.append(body[last].first)
            }
        }
    }
    /// Whether every branch of an `if` or `switch` expression throws, or falls through.
    func hasNoValue(_ statement: Int32) -> Bool {
        branches(statement).allSatisfy { block in block >= 0 && body.children(block).last.map { [.throwStmt, .fallthroughStmt].contains(body[$0].kind) } ?? false }
    }
    /// An `if` or `switch` statement as an expression.
    func whole(_ statement: Int32, _ range: SwlRange) -> Int32 {
        let kind: SwlNodeKind = body[statement].kind == .ifStmt ? .ifExpr : .switchExpr
        let what = kind == .ifExpr ? "if" : "switch"
        for block in branches(statement) {
            if block < 0 { fail(range, "'if' must have an unconditional 'else' to be used as expression"); break }
            guard let last = body.children(block).last else { fail(block, "expected expression in branch of '\(what)' expression"); continue }
            switch body[last].kind {
            case .throwStmt, .fallthroughStmt, .thenStmt: continue
            case .ifStmt, .switchStmt:
                let place = moved(below: last, .thenStmt)
                let value = whole(place, SwlRange(Int(body[place].start), Int(body[place].end)))
                body[value].flags.insert(.impliedResult)
                body.setChildren(last, [value])
            default:
                if body[last].kind.isStatement || body.children(block).count > 1 {
                    fail(last, "non-expression branch of '\(what)' expression may only end with a 'throw'")
                    continue
                }
                let value = moved(below: last, .thenStmt)
                body[value].flags.insert(.impliedResult)
            }
        }
        return body.add(kind, range, [statement])
    }

    // MARK: Patterns

    func inPattern<T>(_ isLet: Bool?, _ make: () -> T) -> T {
        let outer = patternLet
        patternLet = isLet
        defer { patternLet = outer }
        return make()
    }
    func typed(_ pattern: Int32, _ type: TypeSyntax, _ value: ExprSyntax? = nil, isBinding: Bool = false) -> Int32 {
        let id = body.add(.typedPattern, at: pattern, [pattern], [])
        var scope = place(.variable)
        if isBinding { scope.opaqueOwner = patternDecls.first }
        let resolved = value.flatMap { sema.countedArray(type, $0, typeScope) } ?? sema.settingEscaping(sema.resolveParameter(type, scope).type, true)
        if resolved.isError { hasErrors = true }
        body[id].type = resolved
        body[id].thrown = resolved
        if type.is(ImplicitlyUnwrappedOptionalTypeSyntax.self) { for decl in patternDecls { decl.isUnwrapped = true } }
        return id
    }

    /// swiftc doesn't look at `$x` in the patterns of conditions and cases.
    private func checkNames() {
        for d in patternDecls where sema.isReserved(d.name) { fail(SwlRange(Int(d.offset), Int(d.offset)), sema.reservedMessage(d.name)) }
    }
    private func variable(_ token: TokenSyntax, _ range: SwlRange) -> Int32 {
        let name = token.tokenKind == .keyword(.self) ? types.name("self") : sema.name(token)
        let position = offset(token.positionAfterSkippingLeadingTrivia)
        let decl: SwlDecl
        if let known = existingDecls?.first(where: { Int($0.offset) == position }) { decl = known }
        else if let shared = sharedDecls {
            guard let known = shared.first(where: { $0.name == name }) else { fail(range, "'\(types.text(name))' must be bound in every pattern"); return body.add(.anyPattern, range) }
            decl = known
            let isLet = patternLet ?? true
            if known.modifiers.contains(.let) != isLet { fail(range, "'\(isLet ? "let" : "var")' pattern binding must match previous '\(isLet ? "var" : "let")' pattern binding") }
        } else { decl = makeLocal(name, position, isLet: patternLet ?? true, isWritten: false) }
        if patternDecls.contains(where: { $0.name == name }) { fail(range, "invalid redeclaration of '\(types.text(name))'") }
        patternDecls.append(decl)
        let id = body.add(.namedPattern, range, [], patternLet ?? true ? .isLet : [])
        body[id].decl = decl.id
        return id
    }

    func make(pattern p: PatternSyntax) -> Int32 {
        let range = span(p)
        switch p.as(PatternSyntaxEnum.self) {
        case .identifierPattern(let p): return variable(p.identifier, range)
        case .wildcardPattern: return body.add(.anyPattern, range)
        case .tuplePattern(let p):
            if p.elements.count == 1, let only = p.elements.first, only.label == nil { return make(pattern: only.pattern) }
            return body.add(.tuplePattern, range, p.elements.map { element in
                let id = make(pattern: element.pattern)
                body[id].label = sema.label(element.label)
                return id
            })
        case .valueBindingPattern(let p):
            if patternLet != nil { fail(range, "'\(p.bindingSpecifier.text)' cannot appear nested inside another 'var' or 'let' pattern") }
            return inPattern(p.bindingSpecifier.tokenKind != .keyword(.var)) { make(pattern: p.pattern) }
        case .isTypePattern(let p): return castPattern(p.type, nil, range)
        case .expressionPattern(let p): return make(patternOrValue: p.expression)
        case .missingPattern: return error(p, "expected a pattern")
        }
    }
    private func castPattern(_ type: TypeSyntax, _ sub: Int32?, _ range: SwlRange) -> Int32 {
        let id = body.add(.isPattern, range, sub.map { [$0] } ?? [])
        let resolved = sema.settingEscaping(sema.resolve(type, typeScope), true)
        if resolved.isError { hasErrors = true }
        body[id].thrown = resolved
        return id
    }

    private func make(patternOrValue e: ExprSyntax) -> Int32 {
        make(patternFrom: e) ?? make(matching: e)
    }
    /// `value ~= $match`; an `unsafe` in front of the value goes around all of it.
    func make(matching e: ExprSyntax) -> Int32 {
        let whole = span(e), location = self.location(e)
        let outer = patternLet
        patternLet = nil
        defer { patternLet = outer }
        var e = e, isUnsafe = false
        if case .unsafeExpr(let u) = e.as(ExprSyntaxEnum.self), !isFolded(e) { (e, isUnsafe) = (u.expression, true) }
        let range = span(e)
        let wasInPattern = isInPattern
        isInPattern = true
        let value = make(e)
        isInPattern = wasInPattern
        let place = SwlRange(range.end, range.end)
        let function = named(types.name("~="), operators(types.name("~=")).filter { $0.labels.count == 2 }, SwlRange(location, location), nil)
        body[function].flags.formUnion([.implicit, .applied])
        let subject = body.add(.matchVariable, place, [], .implicit)
        var match = body.add(.binary, range, [function, value, subject], .implicit)
        if isUnsafe { match = body.add(.unsafeExpr, whole, [match]) }
        return body.add(.exprPattern, whole, [match])
    }
    /// Whether operators were sorted out here, below any `try` and `unsafe` in front:
    /// those were in front of the first operand only.
    private func isFolded(_ e: ExprSyntax) -> Bool {
        var e = e
        while true {
            switch e.as(ExprSyntaxEnum.self) {
            case .tryExpr(let t): e = t.expression
            case .unsafeExpr(let u): e = u.expression
            case .infixOperatorExpr, .ternaryExpr, .asExpr, .isExpr, .sequenceExpr: return true
            default: return false
            }
        }
    }

    /// Where swiftc says that an expression is before its operators are sorted out: at a
    /// member's name, a call's function, what is after a `try`, the start of `a + b`.
    /// (The getLoc of each expression.)
    private func location(_ e: ExprSyntax) -> Int {
        var e = e
        while true {
            switch e.as(ExprSyntaxEnum.self) {
            case .memberAccessExpr(let m):
                // `x.self` is where `x` is.
                guard let base = m.base, m.declName.baseName.tokenKind == .keyword(.self) else { return offset(m.declName.baseName.positionAfterSkippingLeadingTrivia) }
                e = base
            case .functionCallExpr(let c): e = c.calledExpression
            case .tryExpr(let t) where !isFolded(e): e = t.expression
            case .tupleExpr(let t):
                guard t.elements.count == 1, let only = t.elements.first, only.label == nil else { return offset(e.positionAfterSkippingLeadingTrivia) }
                e = only.expression
            case .optionalChainingExpr(let o): return offset(o.questionMark.positionAfterSkippingLeadingTrivia)
            case .genericSpecializationExpr(let g): return offset(g.genericArgumentClause.leftAngle.positionAfterSkippingLeadingTrivia)
            case .subscriptCallExpr(let s): return offset(s.leftSquare.positionAfterSkippingLeadingTrivia)
            case .postfixOperatorExpr(let p): return offset(p.operator.positionAfterSkippingLeadingTrivia)
            case .forceUnwrapExpr(let f): return offset(f.exclamationMark.positionAfterSkippingLeadingTrivia)
            default: return offset(e.positionAfterSkippingLeadingTrivia)
            }
        }
    }

    /// An expression that has the form of a pattern, or nil.
    private func make(patternFrom e: ExprSyntax) -> Int32? {
        let range = span(e)
        func remembered(_ id: Int32) -> Int32 {
            patternSources[id] = SwlPatternSource(expr: e, scopes: scopes, closure: closure)
            return id
        }
        func made(_ name: SwlName, _ decl: SwlDecl?, _ type: SwlType) -> Int32 {
            let id = body.add(.enumPattern, range)
            body[id].value = name.id
            body[id].decl = decl?.id ?? -1
            body[id].thrown = type
            return id
        }
        switch e.as(ExprSyntaxEnum.self) {
        case .patternExpr(let e): return make(pattern: e.pattern)
        case .discardAssignmentExpr: return body.add(.anyPattern, range)
        case .asExpr(let e):
            guard e.questionOrExclamationMark == nil else { return nil }
            return castPattern(e.type, make(patternOrValue: e.expression), range)
        case .tupleExpr(let e):
            if e.elements.count == 1, let only = e.elements.first, only.label == nil { return make(patternOrValue: only.expression) }
            let children = make(elements: e.elements)
            if children.enumerated().contains(where: { i, c in !body[c].label.isEmpty && children[..<i].contains { body[$0].label == body[c].label } }) { fail(range, "cannot create a tuple with a duplicate element label") }
            return body.add(.tuplePattern, range, children)
        case .optionalChainingExpr(let e): return body.add(.somePattern, range, [make(patternOrValue: e.expression)])
        case .memberAccessExpr(let e):
            guard let (name, decl, type) = element(of: e) else { return nil }
            let id = remembered(made(name, decl, type))
            if e.base != nil { writtenParents.insert(id) }
            return id
        case .declReferenceExpr(let e):
            if e.baseName.tokenKind == .wildcard { return body.add(.anyPattern, range) }
            guard let (name, decl, type) = element(named: e) else { return nil }
            return remembered(made(name, decl, type))
        case .functionCallExpr(let e):
            guard e.trailingClosure == nil else { return nil }
            var found: (SwlName, SwlDecl?, SwlType)?
            if let member = e.calledExpression.as(MemberAccessExprSyntax.self) { found = element(of: member) }
            else if let name = e.calledExpression.as(DeclReferenceExprSyntax.self) { found = element(named: name) }
            guard let found else { return nil }
            let id = remembered(made(found.0, found.1, found.2))
            if e.calledExpression.as(MemberAccessExprSyntax.self)?.base != nil { writtenParents.insert(id) }
            let sub: Int32
            if e.arguments.count == 1, let only = e.arguments.first, only.label == nil { sub = make(patternOrValue: only.expression) }
            else { sub = body.add(.tuplePattern, range, make(elements: e.arguments)) }
            body.setChildren(id, [sub])
            return id
        default: return nil
        }
    }
    private func make(elements: LabeledExprListSyntax) -> [Int32] {
        elements.map { element in
            let id = make(patternOrValue: element.expression)
            body[id].label = sema.label(element.label)
            return id
        }
    }
    /// The enum element that `.a` or `E.a` could be.
    private func element(of e: MemberAccessExprSyntax) -> (SwlName, SwlDecl?, SwlType)? {
        switch e.declName.baseName.tokenKind {
        case .identifier: break
        // `case .self`: the name needs no backquotes where only a case can be.
        case .keyword(.self), .keyword(.Self): if e.base != nil { return nil }
        default: return nil
        }
        let name = sema.name(e.declName.baseName)
        guard let base = e.base else { return (name, nil, .none) }
        guard let type = type(of: base), !type.isError, let nominal = nominal(type), nominal.kind == .enum,
              let decl = (nominal.memberTable[name] ?? []).first(where: { $0.kind == .enumElement }) else { return nil }
        if base.tokens(viewMode: .sourceAccurate).contains(where: { $0.tokenKind == .wildcard }) { fail(span(base), "type placeholder not allowed here") }
        return (name, decl, type)
    }
    /// The same for `a`, inside of the enum, where it isn't said of an instance
    /// (filterForEnumElement).
    private func element(named e: DeclReferenceExprSyntax) -> (SwlName, SwlDecl?, SwlType)? {
        guard case .identifier = e.baseName.tokenKind else { return nil }
        let name = sema.name(e.baseName)
        if scopes.contains(where: { $0.name == name }) { return nil }
        let (found, base) = lookup(name)
        guard let decl = found.first(where: { $0.kind == .enumElement }), let nominal = decl.nominalParent else { return nil }
        if let base, let me = selfDecl, types.kind(me.type) != .metatype, isSelf(base) { return nil }
        return (name, decl, sema.selfType(of: nominal))
    }
}
