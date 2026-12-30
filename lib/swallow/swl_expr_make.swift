// The first step of the expression checker: nodes from syntax, with names looked up,
// expressions that name types recognised, and `-1` folded into a literal.
//
// A local declaration is a SwlDecl like any other, made here when its scope is
// entered; its type is set when its statement is checked. The recursion follows the
// syntax tree, whose height the front end limits.

struct SwlLiteral {
    var proto: SwlDecl?
    var isNegative = false
}

extension SwlExprChecker {
    // MARK: Places

    func offset(_ position: AbsolutePosition) -> Int { file.offset(of: position) }
    /// From the first token to the start of the last one; a string is one token.
    func span(_ node: some SyntaxProtocol) -> SwlRange {
        let start = offset(node.positionAfterSkippingLeadingTrivia)
        guard let last = node.lastToken(viewMode: .sourceAccurate) else { return SwlRange(start, start) }
        switch last.tokenKind {
        case .stringQuote, .multilineStringQuote, .rawStringPoundDelimiter:
            var up = last.parent
            while let next = up, !next.is(StringLiteralExprSyntax.self), !next.is(SimpleStringLiteralExprSyntax.self) { up = next.parent }
            if let up { return SwlRange(start, offset(up.positionAfterSkippingLeadingTrivia)) }
        case .identifier:
            // `#function` is one token too.
            if let macro = last.parent?.as(MacroExpansionExprSyntax.self), macro.macroName.id == last.id { return SwlRange(start, offset(macro.positionAfterSkippingLeadingTrivia)) }
        default: break
        }
        return SwlRange(start, offset(last.positionAfterSkippingLeadingTrivia))
    }
    func span(_ from: some SyntaxProtocol, _ to: some SyntaxProtocol) -> SwlRange { SwlRange(span(from).start, span(to).end) }

    func error(_ syntax: some SyntaxProtocol, _ message: String) -> Int32 {
        fail(span(syntax), message)
        return body.add(.error, span(syntax))
    }

    // MARK: Scopes

    func inScope<T>(_ body: () -> T) -> T {
        let count = scopes.count, names = blockNames
        blockNames = []
        defer { scopes.removeLast(scopes.count - count); blockNames = names }
        return body()
    }
    /// `swiftc` looks up a name by its place in the source, and what is in an expression pattern
    /// has none: it doesn't find what a closure there declares, but something of that name
    /// further out. Taking the closure's would be another program than that.
    private func unseen(_ name: SwlName) -> String { "cannot find '\(types.text(name))' in scope: names that are declared inside a pattern aren't found there" }
    private func isInPattern(_ decl: SwlDecl) -> Bool {
        var at: SwlDecl? = decl
        while let d = at, d.kind != .module { if d.modifiers.contains(.inPattern) { return true }; at = d.parent }
        return false
    }
    func declare(_ decl: SwlDecl) {
        if context.kind == .module { decl.modifiers.insert(.inStatement) }
        if isInPattern { decl.modifiers.insert(.inPattern) }
        home[decl.id] = closure
        if defers > 0 { deferHome[decl.id] = defers }
        scopes.append((decl.name, decl, closure))
    }
    /// The statements that a local declaration is one of.
    private func block(of decl: SwlDecl) -> SyntaxIdentifier? {
        var at = decl.syntax
        while let next = at, !next.is(CodeBlockItemListSyntax.self) { at = next.parent }
        return at?.id
    }
    /// A variable of a `let`, `var` or `guard` statement: each name once in a block.
    func declareVariable(_ decl: SwlDecl) {
        if blockNames.contains(decl.name) { fail(SwlRange(Int(decl.offset), Int(decl.offset)), "invalid redeclaration of '\(types.text(decl.name))'") }
        blockNames.append(decl.name)
        declare(decl)
    }
    func makeLocal(_ name: SwlName, _ position: Int, isLet: Bool, isWritten: Bool = true) -> SwlDecl {
        let decl = sema.makeDecl(.variable, name, in: context, file: Int32(file.index), offset: Int32(position))
        if isWritten, sema.isReserved(name) { fail(SwlRange(position, position), sema.reservedMessage(name)) }
        if isLet { decl.modifiers.insert(.let) }
        if context.kind == .module { decl.modifiers.insert(.inStatement) }
        decl.typeState = .done
        return decl
    }
    var typeScope: SwlTypeScope { SwlTypeScope(decl: context, allowsUnbound: true, noSelf: noSelf, isBody: true) }
    /// The same for a type in a place of its own.
    func place(_ place: SwlTypePlace) -> SwlTypeScope {
        var scope = typeScope
        scope.place = place
        return scope
    }

    /// A use of a local variable inside closures that it is outside of.
    func capture(_ decl: SwlDecl) { _ = capture(decl, in: closure) }
    /// Whether that is news.
    private func capture(_ decl: SwlDecl, in closure: Int32, isSettling: Bool = false) -> Bool {
        if decl.kind == .function, decl.isLocal, !decl.isInTypeContext {
            functionUses.append((decl, closure))
            return true
        }
        if decl.kind == .variable, !decl.isLocal, !decl.isInTypeContext, Int(decl.file) == file.index { use(decl, in: closure) }
        guard decl.kind == .variable || decl === selfDecl else { return false }
        // What isn't declared in here is from a function around it.
        let isOuter = home[decl.id] == nil
        if isOuter, decl !== selfDecl, !decl.isLocal || decl.isInTypeContext { return false }
        if !isSettling { use(decl, in: closure) }
        var isNew = false
        if isOuter, !body.captures.contains(where: { $0 === decl }) { body.captures.append(decl); isNew = true }
        let from = home[decl.id] ?? -1
        var at = closure
        while at >= 0, at != from {
            if !body.closures[Int(at)].captures.contains(where: { $0 === decl }) { body.closures[Int(at)].captures.append(decl); isNew = true }
            at = body.closures[Int(at)].parent
        }
        return isNew
    }
    private func use(_ decl: SwlDecl, in closure: Int32) {
        // The closure whose own it is; -1 for the body's, nil for something from around it.
        let from = decl.kind == .function ? locals.first { $0.decl === decl }?.home : home[decl.id]
        if from == nil, !body.uses.contains(where: { $0 === decl }) { body.uses.append(decl) }
        var at = closure
        while at >= 0, at != from {
            if !body.closures[Int(at)].uses.contains(where: { $0 === decl }) { body.closures[Int(at)].uses.append(decl) }
            at = body.closures[Int(at)].parent
        }
    }
    /// What a local function captures is also captured by whatever has it or uses it. They
    /// can use each other, in any order.
    func settleCaptures() {
        if locals.isEmpty { return }
        var all: [SwlExprChecker] = [], functions: [Int32: SwlExprChecker] = [:]
        var stack = [self]
        while let c = stack.popLast() {
            all.append(c)
            for l in c.locals {
                if l.decl.kind == .function { functions[l.decl.id] = l.checker }
                stack.append(l.checker)
            }
        }
        for c in all.reversed() {
            for u in c.functionUses { c.use(u.decl, in: u.closure) }
            for l in c.locals { for d in l.checker.body.uses { c.use(d, in: l.home) } }
        }
        var isChanged = true
        while isChanged {
            isChanged = false
            for c in all.reversed() {
                for l in c.locals { for d in l.checker.body.captures where c.capture(d, in: l.home, isSettling: true) { isChanged = true } }
                for use in c.functionUses { for d in functions[use.decl.id]?.body.captures ?? [] where c.capture(d, in: use.closure, isSettling: true) { isChanged = true } }
            }
        }
        // `struct L { func f() { g() } }` with a local `g` that has captures: nothing has them
        // where `f` is called. swiftc makes an undefined value of that.
        for c in all where c !== self && c.context.isInTypeContext && !c.hasErrors && c.body.root >= 0 {
            for d in c.body.captures where d !== c.selfDecl {
                guard let word = c.typeBetween(d) else { continue }
                c.fail(c.body.root, "\(word) declaration cannot close over value '\(types.text(d.name))' defined in outer scope")
                hasErrors = true
            }
        }
    }

    // MARK: Names

    func declRef(_ decl: SwlDecl, _ range: SwlRange, _ flags: SwlNodeFlags = []) -> Int32 {
        capture(decl)
        let id = body.add(.declRef, range, [], flags)
        body[id].decl = decl.id
        if closure != home[decl.id] ?? -1 || defers != deferHome[decl.id] ?? 0 { nested.insert(id) }
        return id
    }

    /// Puts a statement in the place of the expression `id`, which moves below it.
    func moved(below id: Int32, _ kind: SwlNodeKind) -> Int32 {
        let value = body.wrap(id, kind, .none)
        if nested.remove(id) != nil { nested.insert(value) }
        if writtenParents.remove(id) != nil { writtenParents.insert(value) }
        if let start = body.nameStarts.removeValue(forKey: id) { body.nameStarts[value] = start }
        return value
    }

    func typeNode(_ type: SwlType, _ range: SwlRange, _ flags: SwlNodeFlags = []) -> Int32 {
        let id = body.add(.typeRef, range, [], flags)
        body[id].type = types.metatype(reduce(type))
        return id
    }

    /// `self`, not written.
    func implicitSelf(_ range: SwlRange) -> Int32? {
        guard let selfDecl else { return nil }
        // After `[weak self]`, what `guard let self` calls so.
        if isInWeak(closure), let near = scopes.last(where: { $0.name == selfDecl.name })?.decl, selves.unwrapped.contains(near.id) {
            return declRef(near, SwlRange(range.start, range.start), .implicit)
        }
        // Or what `[self]` calls so; elsewhere not what `let self` does.
        let captured = scopes.last { $0.name == selfDecl.name && selves.captured.contains($0.decl.id) }?.decl
        return declRef(captured ?? selfDecl, SwlRange(range.start, range.start), .implicit)
    }

    /// Whether the innermost closure, also from a local function in it, has `[weak self]`.
    func isInWeak(_ closure: Int32) -> Bool { closure < 0 ? selves.isInWeak : weakClosures.contains(closure) }
    /// What a local function or variable sees of it.
    func selves(at id: Int32) -> SwlSelves {
        var out = selves
        out.isInWeak = isInWeak(localHome[id] ?? -1)
        return out
    }

    func unresolved(_ kind: SwlNodeKind, _ name: SwlName, _ range: SwlRange, _ children: [Int32] = [], _ flags: SwlNodeFlags = []) -> Int32 {
        let id = body.add(kind, range, children, flags)
        body[id].label = .empty
        body[id].value = name.id
        return id
    }

    /// What a name means here.
    func make(name syntax: DeclReferenceExprSyntax, at place: SwlRange? = nil) -> Int32 {
        let range = place ?? span(syntax)
        let token = syntax.baseName
        // The name of `if let x` isn't in the tree, and has no place of its own.
        func error(_ syntax: DeclReferenceExprSyntax, _ message: String) -> Int32 {
            fail(range, message)
            return body.add(.error, range)
        }
        switch token.tokenKind {
        case .wildcard: return make(discard: syntax)
        case .keyword(.self):
            guard let selfDecl else { return error(syntax, "cannot find 'self' in scope") }
            for entry in scopes.reversed() where entry.name == selfDecl.name {
                return entry.decl.modifiers.contains(.inPattern) ? error(syntax, unseen(entry.name)) : declRef(entry.decl, range)
            }
            return declRef(selfDecl, range)
        case .keyword(.super):
            let id = body.add(.superRef, range)
            guard let selfDecl else { return error(syntax, "'super' cannot be used outside of class members") }
            capture(selfDecl)
            return id
        default: break
        }
        if case .dollarIdentifier(let text) = token.tokenKind { return anonymous(text, syntax) }
        let labels = syntax.argumentNames.map { $0.arguments.map { sema.label($0.name) } }
        let name: SwlName
        switch token.tokenKind {
        case .identifier, .keyword: name = sema.name(token)
        default: name = types.name(token.text)
        }
        var near = scopes.lastIndex { $0.name == name }.map { scopes[$0].decl }
        if near == nil { near = later.firstIndex { $0.name == name && canUse(later: $0.decl) }.map { later[$0].decl } }
        if let local = near, !isHidden(local, name) {
            if local.modifiers.contains(.inPattern) { return error(syntax, unseen(name)) }
            if local.kind.isType { return typeNode(declaredLocal(local, syntax), range) }
            if local.kind != .function, let word = typeBetween(local) { return error(syntax, "\(word) declaration cannot close over value '\(types.text(name))' defined in outer scope") }
            if local.kind == .function {
                // Those of the same block. They hide the ones further out, whatever the arguments.
                let here = block(of: local)
                let all = scopes.filter { $0.name == name && $0.decl.kind == .function && block(of: $0.decl) == here }.map(\.decl)
                if all.count > 1 { return named(name, all, range, labels) }
            }
            return declRef(local, range)
        }
        if let type = typeNamed(syntax, nil) { return typeNode(type, range) }
        if let param = namedValue {
            let id = body.add(.typeValue, range)
            body[id].type = known("Int")
            body[id].subs = reduce(sema.type(of: param))
            return id
        }
        let isOperator = sema.isOperatorName(name)
        if isOperator { return named(name, operators(name), range, nil) }
        var (found, base) = lookup(name)
        if base == nil, let d = sema.topLevelVariable(name, file, before: range.start, context) {
            if let word = typeBetween(d) { return error(syntax, "\(word) declaration cannot close over value '\(types.text(name))' defined in outer scope") }
            use(d, in: closure)
            return declRef(d, range)
        }
        if let labels { found = found.filter { $0.labels == labels } }
        if found.isEmpty {
            if name == types.name("dynamicType") || name.isEmpty { return error(syntax, "expected an expression") }
            return error(syntax, "cannot find '\(types.text(name))' in scope")
        }
        if let base, isInPattern, isInPattern(base) { return error(syntax, unseen(name)) }
        if let base {
            // A member of a type around it. Functions further out are alternatives.
            var target: Int32
            if let me = implicitSelf(range), isSelf(base) {
                target = me
                // Where `name(label:)` is, to its end.
                if labels != nil { body[me].end = Int32(range.end) }
            } else {
                guard let nominal = base.selfNominal else { return error(syntax, "cannot find '\(types.text(name))' in scope") }
                target = typeNode(sema.selfType(of: nominal), SwlRange(range.start, range.start), .implicit)
            }
            if found.allSatisfy({ $0.kind == .enumElement || $0.isStatic || $0.kind == .initializer }), let me = selfDecl, types.kind(me.type) != .metatype, body[target].kind == .declRef {
                return error(syntax, "static member '\(types.text(name))' cannot be used on instance of type '\(types.text(base.selfNominal!.name))'")
            }
            target = unresolved(.unresolvedDot, name, range, [target], labels == nil ? [] : .compound)
            if labels != nil { body.nameStarts[target] = Int32(range.start) }
            // Only `min` and `max`, and then only if every member is there on conditions.
            if ["min", "max"].contains(types.text(name)) {
                body.alternatives.append(sema.lookupInModules(name, from: context).filter { $0.kind == .function && sema.isUsable($0, from: context) })
                body[target].decl = Int32(body.alternatives.count - 1)
            }
            return target
        }
        return named(name, found, range, labels)
    }
    /// Whether a type between here and a local declaration has a member of its name.
    /// The word for the innermost type around this context that `decl` is outside of. Types
    /// can't capture anything.
    func typeBetween(_ decl: SwlDecl) -> String? {
        var at: SwlDecl? = context
        while let next = at, next !== decl.parent, next.kind != .module {
            if next.kind.isNominal { return next.kind == .class ? "class" : next.kind == .enum ? "enum" : next.kind == .protocol ? "protocol" : "struct" }
            if next.kind == .extension { return "extension" }
            at = next.parent
        }
        return nil
    }
    private func isHidden(_ decl: SwlDecl, _ name: SwlName) -> Bool {
        var at: SwlDecl? = context, hasType = false
        while let next = at, next !== decl.parent, next.kind != .module {
            if next.selfNominal != nil { hasType = true }
            at = next.parent
        }
        guard hasType, at === decl.parent, let base = lookup(name).base else { return false }
        at = context
        while let next = at, next !== decl.parent {
            if next === base || next.selfNominal != nil && next.selfNominal === base.selfNominal { return true }
            at = next.parent
        }
        return false
    }
    /// A variable of the function around this one: not in its closures, only in functions.
    private func canUse(later decl: SwlDecl) -> Bool { decl.parent !== context }
    func isSelf(_ scope: SwlDecl) -> Bool {
        var at: SwlDecl? = context
        while let next = at {
            if next.selfNominal != nil { return next === scope || next.selfNominal === scope.selfNominal }
            at = next.parent
        }
        return false
    }

    func named(_ name: SwlName, _ found: [SwlDecl], _ range: SwlRange, _ labels: [SwlName]?) -> Int32 {
        if found.count == 1 {
            let id = declRef(found[0], range)
            if labels != nil { body[id].flags.insert(.compound) }
            return id
        }
        let id = unresolved(.unresolvedName, name, range, [], labels == nil ? [] : .compound)
        if found.contains(where: \.isLocal) { overloadHome[id] = closure }
        body.alternatives.append(found)
        body[id].decl = Int32(body.alternatives.count - 1)
        return id
    }

    /// Values and functions of a name, outside of local scopes: the innermost type
    /// that has it, or the module.
    func lookup(_ name: SwlName) -> (found: [SwlDecl], base: SwlDecl?) {
        let (found, base) = sema.lookupUnqualified(name, from: context)
        var usable = found.filter { $0.kind != .macro && $0.kind != .extension && !$0.kind.isOperator && $0.kind != .precedenceGroup && sema.isUsable($0, from: context) }
        if base == nil {
            removeShadowed(&usable)
            if usable.contains(where: { !$0.kind.isType }) { usable.removeAll { $0.kind.isType } }
        }
        return (usable, base)
    }

    /// An operator's functions, wherever they are declared: at the top level and in
    /// types, whether or not they are seen from here.
    /// Not those of a protocol's extension that only refine a protocol's requirement, as
    /// upstream (generateOverloadConstraints): a chain of `<<` would try both each time.
    func operators(_ name: SwlName) -> [SwlDecl] {
        let found = sema.operatorFunctions(name).filter { !$0.modifiers.contains(.implicit) && sema.isUsable($0, from: context) }
        // Those of this module come before what it imports: of two that are the same to
        // whoever asks, as requirements of two protocols, the first one is taken.
        let all = found.filter { $0.module === context.module } + found.filter { $0.module !== context.module }
        let required = all.filter { $0.parent?.kind == .protocol && !sema.isUnavailable($0, from: context) }
        let kept = required.isEmpty ? all : all.filter { d in
            guard let ext = d.parent, ext.kind == .extension, ext.extended?.kind == .protocol else { return true }
            return !required.contains { sema.isRefinement(d, of: $0) }
        }
        // Those that aren't generic first, then by the depth of their parameters, as upstream
        // (PreCheckTarget.cpp): of several that are as good, the first one tried is taken.
        let levels = kept.map { sema.genericLevels(of: $0) }
        return (0...(levels.max() ?? 0)).flatMap { level in kept.indices.filter { levels[$0] == level }.map { kept[$0] } }
    }

    /// `$0`
    private func anonymous(_ text: String, _ syntax: DeclReferenceExprSyntax) -> Int32 {
        guard let index = Int(text.dropFirst()), index < 1000 else { return error(syntax, "cannot find '\(text)' in scope") }
        // The innermost closure without parameters of its own.
        var at = closure
        while at >= 0, body.closures[Int(at)].hasSignature { at = body.closures[Int(at)].parent }
        guard at >= 0 else { return error(syntax, "anonymous closure argument not contained in a closure") }
        while body.closures[Int(at)].params.count <= index {
            let k = body.closures[Int(at)].params.count
            let decl = makeLocal(types.name("$\(k)"), Int(body[body.closures[Int(at)].node].start), isLet: true, isWritten: false)
            home[decl.id] = at
            body.closures[Int(at)].params.append(decl)
        }
        body.closures[Int(at)].anonymous = max(body.closures[Int(at)].anonymous, index + 1)
        return declRef(body.closures[Int(at)].params[index], span(syntax))
    }

    // MARK: Types as expressions

    private func declaredLocal(_ decl: SwlDecl, _ syntax: some SyntaxProtocol) -> SwlType {
        sema.use(SwlSema.FoundType(decl: decl), nil, syntax, typeScope)
    }

    /// The type that a plain name means, unless a value is found first.
    private func typeNamed(_ syntax: DeclReferenceExprSyntax, _ args: GenericArgumentClauseSyntax?) -> SwlType? {
        namedValue = nil
        if syntax.argumentNames != nil { return nil }
        let token = syntax.baseName
        if token.tokenKind == .keyword(.Self) { 
            if args != nil { fail(span(syntax), "cannot specialize 'Self'"); return .error }
            guard let type = sema.contextSelf(typeScope) else { return nil }
            if let noSelf, types.kind(type) == .dynamicSelf { fail(span(token), "covariant 'Self' type cannot be referenced from a \(noSelf)"); return .error }
            return type
        }
        if token.tokenKind == .keyword(.Any) { return types.existential([]) }
        guard case .identifier = token.tokenKind else { return nil }
        let name = sema.name(token)
        for entry in scopes.reversed() where entry.name == name {
            if entry.decl.modifiers.contains(.inPattern) { fail(span(token), unseen(name)); return .error }
            if !entry.decl.kind.isType { return nil }
            break
        }
        let (found, _) = sema.lookupUnqualified(name, from: context)
        if isInPattern, let first = found.first, isInPattern(first) { fail(span(token), unseen(name)); return .error }
        // Upstream tries a function `Array` of the module and the type; here only the function counts.
        let isBase = syntax.parent?.as(MemberAccessExprSyntax.self)?.base?.id == syntax.id
        if let first = found.first, !first.kind.isType, !found.contains(where: { $0.kind.isType && (args != nil || isBase || $0.module === first.module) }) { return nil }
        guard let type = sema.lookupType(name, from: context) else { return nil }
        if type.decl.kind == .genericParam, type.decl.modifiers.contains(.value) { namedValue = type.decl; return nil }
        var list: [SwlType]?
        if let args {
            list = sema.resolve(arguments: args, typeScope)
            if list!.contains(where: \.isError) { return .error }
        }
        let result = sema.use(type, list, syntax, typeScope)
        return result
    }

    /// The type that an expression names, or nil if it is a value. `a.b.c` from its start.
    func type(of expr: ExprSyntax) -> SwlType? {
        var chain: [ExprSyntax] = [], next = Optional(expr)
        while let e = next, namedTypes[e.id] == nil {
            chain.append(e)
            next = typeBase(e)
        }
        for e in chain.reversed() { namedTypes[e.id] = findType(of: e).map { reduce($0) } ?? SwlType.none }
        let found = namedTypes[expr.id] ?? SwlType.none
        return found.isNone ? nil : found
    }
    /// `P & Q`
    private func isComposition(_ e: InfixOperatorExprSyntax) -> Bool { e.operator.as(BinaryOperatorExprSyntax.self)?.operator.text == "&" }
    /// See SwlSema.isConstraint.
    private func isConstraint(_ expr: ExprSyntax) -> Bool {
        var expr = expr
        while let tuple = expr.as(TupleExprSyntax.self), tuple.elements.count == 1, let only = tuple.elements.first { expr = only.expression }
        switch expr.as(ExprSyntaxEnum.self) {
        case .infixOperatorExpr(let e): return isComposition(e)
        case .typeExpr(let e): return sema.isConstraint(e.type, from: context)
        case .declReferenceExpr(let e):
            if e.baseName.tokenKind == .keyword(.Any) { return true }
            return sema.lookupType(sema.name(e.baseName), from: context).map { sema.isConstraint($0.decl) } ?? false
        case .genericSpecializationExpr(let e): return isConstraint(e.expression)
        case .memberAccessExpr(let e):
            guard let base = e.base else { return false }
            let name = sema.name(e.declName.baseName)
            if let module = moduleNamed(base) { return sema.lookup(name, inModule: module, from: context).contains { sema.isConstraint($0) } }
            return type(of: base).map { sema.isConstraint(name, memberOf: $0, from: context) } ?? false
        default: return false
        }
    }
    /// What has to name a type for the expression around it to name one.
    private func typeBase(_ expr: ExprSyntax) -> ExprSyntax? {
        switch expr.as(ExprSyntaxEnum.self) {
        case .genericSpecializationExpr(let e): return e.expression.as(MemberAccessExprSyntax.self)?.base.flatMap { moduleNamed($0) == nil ? $0 : nil }
        case .memberAccessExpr(let e):
            guard let base = e.base, e.declName.argumentNames == nil, e.declName.baseName.tokenKind != .keyword(.self), e.declName.baseName.tokenKind != .keyword(.`init`) else { return nil }
            return moduleNamed(base) == nil ? base : nil
        case .optionalChainingExpr(let e): return e.expression
        case .infixOperatorExpr(let e): return e.operator.is(ArrowExprSyntax.self) || isComposition(e) ? e.rightOperand : nil
        default: return nil
        }
    }
    private func findType(of expr: ExprSyntax) -> SwlType? {
        switch expr.as(ExprSyntaxEnum.self) {
        case .declReferenceExpr(let e): return typeNamed(e, nil)
        case .genericSpecializationExpr(let e):
            if let base = e.expression.as(DeclReferenceExprSyntax.self) { return typeNamed(base, e.genericArgumentClause) }
            if let member = e.expression.as(MemberAccessExprSyntax.self), let base = member.base, member.declName.argumentNames == nil, let module = moduleNamed(base) {
                // `Swift.Array<Int>()`
                guard let decl = sema.lookup(sema.name(member.declName.baseName), inModule: module, from: context).first, decl.kind.isType,
                      let args = sema.resolve(arguments: e.genericArgumentClause, typeScope) else { return nil }
                return sema.use(SwlSema.FoundType(decl: decl), args, e, typeScope)
            }
            if let member = e.expression.as(MemberAccessExprSyntax.self), let base = member.base, let type = type(of: base), !type.isError,
               let args = sema.resolve(arguments: e.genericArgumentClause, typeScope) {
                noteExtension(of: sema.name(member.declName.baseName), in: type, e)
                return sema.memberType(named: sema.name(member.declName.baseName), of: type, from: context, args: args)
            }
            return nil
        case .memberAccessExpr(let e):
            guard let base = e.base, e.declName.argumentNames == nil, e.declName.baseName.tokenKind != .keyword(.self), e.declName.baseName.tokenKind != .keyword(.`init`) else { return nil }
            let name = sema.name(e.declName.baseName)
            if let module = moduleNamed(base) {
                let found = sema.lookup(name, inModule: module, from: context)
                guard let decl = found.first, decl.kind.isType else { return nil }
                return sema.use(SwlSema.FoundType(decl: decl), nil, e, typeScope)
            }
            guard let type = type(of: base), !type.isError else { return nil }
            noteExtension(of: name, in: type, e)
            let word = e.declName.baseName.text
            if word == "Type", types.kind(type) == .existential, isConstraint(base) { return types.make(.existentialMetatype, 0, [type.id]) }
            if word == "Type", types.kind(type) == .existentialMetatype, base.is(MemberAccessExprSyntax.self) { fail(span(e), "'\(e.trimmedDescription)' is not supported"); return .error }
            if word == "Type" || word == "Protocol" && types.kind(type) == .existential { return types.metatype(type) }
            if types.isTypeParameter(type) { return sema.memberType(named: name, ofParameter: type, signature, from: context) }
            guard types.kind(type) == .nominal || types.kind(type) == .existential || types.kind(type) == .dynamicSelf else { return nil }
            if types.kind(type) == .nominal, let found = sema.lookupMemberType(name, in: decl(type), from: context), found.decl.kind.isNominal, found.decl.kind != .protocol, isUnbound(type) || !sema.genericParams(of: found.decl).isEmpty {
                // `Box.Inner(x)`: what isn't written is found by the solver.
                guard found.decl.parent.map({ sema.contextParams(of: $0).count == sema.contextParams(of: decl(type)).count }) == true else { return nil }
                return types.nominal(found.decl, (0..<types.operandCount(type)).map { types.typeOperand(type, $0) })
            }
            // Without the arguments that `Array.Index` leaves out there is nothing to say.
            if isUnbound(type) { return nil }
            return sema.memberType(named: name, of: type, from: context)
        case .arrayExpr(let e):
            guard e.elements.count == 1, let only = e.elements.first, let element = type(ofElement: only.expression), let decl = arrayDecl else { return nil }
            return element.isError ? .error : types.nominal(decl, [element])
        case .dictionaryExpr(let e):
            guard case .elements(let list) = e.content, list.count == 1, let only = list.first, let decl = dictionaryDecl,
                  let key = type(ofElement: only.key), let value = type(ofElement: only.value) else { return nil }
            return key.isError || value.isError ? .error : types.nominal(decl, [key, value])
        case .optionalChainingExpr(let e): return type(of: e.expression).map { $0.isError ? .error : optional($0) }
        case .tupleExpr(let e):
            // `()` is a value here.
            if e.elements.isEmpty { return nil }
            var out: [(type: SwlType, label: SwlName)] = []
            for element in e.elements {
                guard let type = type(of: element.expression) else { return nil }
                if type.isError { return .error }
                out.append((type, sema.label(element.label)))
            }
            return types.tuple(out)
        case .typeExpr(let e): return sema.resolve(e.type, typeScope)
        case .infixOperatorExpr(let e):
            if isComposition(e) {
                guard let left = type(of: e.leftOperand), let right = type(of: e.rightOperand) else { return nil }
                if left.isError || right.isError { return .error }
                return sema.composition([left, right])
            }
            // `(Int, inout T) throws(E) -> Void`
            guard let arrow = e.operator.as(ArrowExprSyntax.self), let list = e.leftOperand.as(TupleExprSyntax.self) else { return nil }
            var params: [SwlParam] = [], thrown = SwlType.none
            for element in list.elements {
                var flags: SwlParamFlags = [], type: SwlType
                if let written = element.expression.as(TypeExprSyntax.self) { (type, flags) = sema.resolveParameter(written.type, place(.parameter)) }
                else if let named = typeOrVoid(element.expression) { type = sema.settingEscaping(named, false) } else { return nil }
                if type.isError { return .error }
                params.append(SwlParam(type: type, flags: flags))
            }
            guard let result = typeOrVoid(e.rightOperand) else { return nil }
            var flags = SwlFunctionFlags.escaping
            if let clause = arrow.effectSpecifiers?.throwsClause {
                flags.insert(.throwing)
                if let type = clause.type { thrown = resolve(thrown: type) }
            }
            if let async = arrow.effectSpecifiers?.asyncSpecifier { noConcurrency(async); flags.insert(.async) }
            return result.isError || thrown.isError ? .error : types.function(params, result, throwing: thrown, flags)
        default: return nil
        }
    }
    /// `Swift` in `Swift.min(a, b)`.
    private func moduleNamed(_ expr: ExprSyntax) -> SwlDecl? {
        guard let e = expr.as(DeclReferenceExprSyntax.self), case .identifier = e.baseName.tokenKind else { return nil }
        let name = sema.name(e.baseName)
        if scopes.contains(where: { $0.name == name }) { return nil }
        guard let module = sema.module(named: name), lookup(name).found.isEmpty else { return nil }
        return module !== sema.builtin || sema.seesBuiltin(from: context) ? module : nil
    }

    /// The arguments that a generic type is used without become variables: `Array(x)`.
    func isUnbound(_ type: SwlType) -> Bool {
        guard types.kind(type) == .nominal else { return false }
        let d = decl(type)
        return d.kind == .typealias || types.operandCount(type) < sema.contextParams(of: d).count
    }

    // MARK: Expressions

    /// What is in the expression without brackets around it is made first, from left to
    /// right, and waits in `premade` for what it belongs to: `a + b + c` and `a.b().c()`
    /// are as deep as they are long. Brackets nest only as far as the front end allows.
    func make(_ expr: ExprSyntax) -> Int32 {
        if let done = premade.removeValue(forKey: expr.id) { return done }
        var order: [ExprSyntax] = [], stack = [expr]
        while let e = stack.popLast() {
            order.append(e)
            if let e = e.as(InfixOperatorExprSyntax.self), e.operator.is(AssignmentExprSyntax.self) { allowDiscards(in: e.leftOperand) }
            stack += operands(e)
        }
        for e in order.reversed() where e.id != expr.id { premade[e.id] = makeOne(e) }
        return makeOne(expr)
    }
    /// `_` is something that a value can be given to, alone or in a tuple, and nothing else.
    /// (PreCheckTarget::markAcceptableDiscardExprs)
    private func allowDiscards(in place: ExprSyntax) {
        var stack = [place]
        while let e = stack.popLast() {
            switch e.as(ExprSyntaxEnum.self) {
            case .tupleExpr(let e): for element in e.elements { stack.append(element.expression) }
            case .optionalChainingExpr(let e): stack.append(e.expression)
            case .discardAssignmentExpr(let e): discards.insert(span(e).start)
            case .declReferenceExpr(let e): if e.baseName.tokenKind == .wildcard { discards.insert(span(e).start) }
            default: break
            }
        }
    }
    private func make(discard e: some ExprSyntaxProtocol) -> Int32 {
        discards.contains(span(e).start) ? body.add(.discardAssignment, span(e)) : error(e, "'_' can only appear in a pattern or on the left side of an assignment")
    }
    /// `_` in `[_](x)`, for a type that is to be found.
    /// A type in an `extension [T] where T: P` is only there for these.
    private func noteExtension(of name: SwlName, in type: SwlType, _ e: some SyntaxProtocol) {
        guard types.kind(type) == .nominal, let ext = sema.lookupMemberType(name, in: decl(type), from: context)?.decl.parent else { return }
        sema.note(member: ext, of: type, e, typeScope)
    }
    private func type(ofElement e: ExprSyntax) -> SwlType? { e.is(DiscardAssignmentExprSyntax.self) ? types.nominal(sema.placeholder) : type(of: e) }

    /// The parts of an expression that aren't in brackets.
    private func operands(_ expr: ExprSyntax) -> [ExprSyntax] {
        switch expr.as(ExprSyntaxEnum.self) {
        case .memberAccessExpr(let e):
            guard let base = e.base, type(of: expr) == nil else { return [] }
            return e.declName.baseName.tokenKind != .keyword(.self) && moduleNamed(base) != nil ? [] : [base]
        case .genericSpecializationExpr(let e): return type(of: expr) == nil ? [e.expression] : []
        case .optionalChainingExpr(let e): return type(of: expr) == nil ? [e.expression] : []
        case .functionCallExpr(let e): return type(of: e.calledExpression) == nil ? [e.calledExpression] : []
        case .subscriptCallExpr(let e): return [e.calledExpression]
        case .infixOperatorExpr(let e):
            // `(P & Q).self`
            if e.operator.as(BinaryOperatorExprSyntax.self)?.operator.text == "&", type(of: expr) != nil { return [] }
            return e.operator.is(AssignmentExprSyntax.self) || e.operator.is(BinaryOperatorExprSyntax.self) ? [e.leftOperand, e.rightOperand] : []
        case .prefixOperatorExpr(let e): return [e.expression]
        case .postfixOperatorExpr(let e): return [e.expression]
        case .ternaryExpr(let e): return [e.condition, e.thenExpression, e.elseExpression]
        case .inOutExpr(let e): return [e.expression]
        case .forceUnwrapExpr(let e): return [e.expression]
        case .tryExpr(let e): return [e.expression]
        case .asExpr(let e): return [e.expression]
        case .isExpr(let e): return [e.expression]
        case .consumeExpr(let e): return [e.expression]
        case .copyExpr(let e): return [e.expression]
        case .borrowExpr(let e): return [e.expression]
        case .unsafeExpr(let e): return [e.expression]
        default: return []
        }
    }
    private func makeOne(_ expr: ExprSyntax) -> Int32 {
        let id = made(expr)
        if body[id].kind == .typeRef, !body[id].flags.contains(.implicit), !mayNameType(expr) {
            fail(span(expr), "expected member name or initializer call after type name")
        }
        guard context.kind == .initializer, isDelegation(expr) else { return id }
        var at = expr
        while let inner = insideDelegation(at) { at = inner }
        if at.as(FunctionCallExprSyntax.self)?.calledExpression.as(MemberAccessExprSyntax.self)?.base?.is(SuperExprSyntax.self) != true { delegates = true }
        return body.add(.rebindSelf, span(expr), [id])
    }
    /// Beside an arrow `()` is a type.
    private func typeOrVoid(_ expr: ExprSyntax) -> SwlType? {
        if let tuple = expr.as(TupleExprSyntax.self), tuple.elements.isEmpty { return .void }
        return type(of: expr)
    }
    /// `T.self` gives the type; `T` alone is only what is called or has members.
    private func mayNameType(_ expr: ExprSyntax) -> Bool {
        if expr.as(MemberAccessExprSyntax.self)?.declName.baseName.tokenKind == .keyword(.self) { return true }
        var at = Syntax(expr)
        while let up = at.parent {
            if let argument = up.as(LabeledExprSyntax.self), let list = up.parent?.as(LabeledExprListSyntax.self), let place = list.parent {
                if list.count != 1 || argument.label != nil { return false }
                // An argument of a subscript is only a warning, for the sake of old source.
                if place.is(SubscriptCallExprSyntax.self) { return true }
                guard place.is(TupleExprSyntax.self) else { return false }
                at = place
                continue
            }
            if let call = up.as(FunctionCallExprSyntax.self) { return call.calledExpression.id == at.id }
            return up.is(MemberAccessExprSyntax.self) || up.is(SubscriptCallExprSyntax.self) || up.is(GenericSpecializationExprSyntax.self)
        }
        return true
    }
    /// What may be around `self.init()`: `(...)`, `!`, `try` and `unsafe`.
    private func insideDelegation(_ expr: ExprSyntax) -> ExprSyntax? {
        switch expr.as(ExprSyntaxEnum.self) {
        case .tupleExpr(let e): return e.elements.count == 1 && e.elements.first?.label == nil ? e.elements.first?.expression : nil
        case .forceUnwrapExpr(let e): return e.expression
        case .tryExpr(let e): return e.expression
        case .unsafeExpr(let e): return e.expression
        case .memberAccessExpr(let e): return e.declName.baseName.tokenKind == .keyword(.self) ? e.base : nil
        default: return nil
        }
    }
    /// `self.init()` or `super.init()` with all that belongs to it. It changes `self`.
    private func isDelegation(_ expr: ExprSyntax) -> Bool {
        if !expr.is(FunctionCallExprSyntax.self), insideDelegation(expr) == nil { return false }
        var up = expr.parent
        if up?.is(LabeledExprSyntax.self) == true { up = up?.parent?.parent }
        if let up = up?.as(ExprSyntax.self), insideDelegation(up)?.id == expr.id { return false }
        var at = expr
        while let inner = insideDelegation(at) { at = inner }
        guard let member = at.as(FunctionCallExprSyntax.self)?.calledExpression.as(MemberAccessExprSyntax.self),
              member.declName.baseName.tokenKind == .keyword(.`init`), let base = member.base else { return false }
        return base.is(SuperExprSyntax.self) || base.as(DeclReferenceExprSyntax.self)?.baseName.tokenKind == .keyword(.`self`)
    }
    /// `if` and `switch` as a value: what is returned, thrown, assigned or an initial value,
    /// with nothing around it but `as`, `try` and `unsafe`. (diagnoseOutOfPlaceSingleValueStmtExprs)
    private func checkPlace(of expr: ExprSyntax, _ word: String) {
        var at = Syntax(expr)
        while let up = at.parent {
            if up.is(CodeBlockItemSyntax.self) || up.is(ReturnStmtSyntax.self) || up.is(ThrowStmtSyntax.self) || up.is(ExpressionStmtSyntax.self) { return }
            if up.is(InitializerClauseSyntax.self), let holder = up.parent, holder.is(PatternBindingSyntax.self) || holder.is(OptionalBindingConditionSyntax.self) || holder.is(MatchingPatternConditionSyntax.self) { return }
            if let e = up.as(InfixOperatorExprSyntax.self), e.operator.is(AssignmentExprSyntax.self), e.rightOperand.id == at.id { return }
            let isTransparent = up.as(AsExprSyntax.self).map { $0.questionOrExclamationMark == nil } ?? (up.is(TryExprSyntax.self) || up.is(AwaitExprSyntax.self) || up.is(UnsafeExprSyntax.self))
            if !isTransparent { break }
            at = up
        }
        fail(span(expr), "'\(word)' may only be used as expression in return, throw, or as the source of an assignment")
    }
    private func made(_ expr: ExprSyntax) -> Int32 {
        if body.nodes.count > SwlBody.maxNodes { return body.add(.error, span(expr)) }
        // Only what can name a type: the search is over the names in it.
        switch expr.as(ExprSyntaxEnum.self) {
        case .genericSpecializationExpr, .memberAccessExpr, .typeExpr, .arrayExpr, .dictionaryExpr, .optionalChainingExpr, .tupleExpr, .infixOperatorExpr:
            if let e = expr.as(TupleExprSyntax.self), e.elements.count < 2 { break }
            if let type = type(of: expr) { return type.isError ? body.add(.error, span(expr)) : typeNode(type, span(expr)) }
        default: break
        }
        switch expr.as(ExprSyntaxEnum.self) {
        case .integerLiteralExpr(let e): return literal(.integerLiteral, e.literal.text, e)
        case .floatLiteralExpr(let e): return literal(.floatLiteral, e.literal.text, e)
        case .booleanLiteralExpr(let e): return literal(.booleanLiteral, e.literal.text, e)
        case .nilLiteralExpr(let e): return literal(.nilLiteral, "nil", e)
        case .stringLiteralExpr(let e): return make(string: e)
        case .declReferenceExpr(let e): return make(name: e)
        case .superExpr(let e):
            guard let selfDecl else { return error(e, "'super' cannot be used outside of class members") }
            if let seen = scopes.last(where: { $0.name == types.name("self") }), seen.decl !== selfDecl { fail(span(e), "using 'super' in a closure where 'self' is explicitly captured is not yet supported") }
            let member = e.parent?.as(MemberAccessExprSyntax.self)
            if member == nil || member?.declName.baseName.tokenKind == .keyword(.self), e.parent?.is(SubscriptCallExprSyntax.self) != true {
                fail(span(e), "'super' may be used only to access a superclass member, subscript, or initializer")
            }
            capture(selfDecl)
            return body.add(.superRef, span(e))
        case .discardAssignmentExpr(let e): return make(discard: e)
        case .tupleExpr(let e):
            if e.elements.count == 1, let only = e.elements.first, only.label == nil {
                let inner = make(only.expression)
                return body.add(.paren, span(e), [inner])
            }
            if e.elements.count == 1 { return error(e, "cannot create a single-element tuple with an element label") }
            let children = e.elements.map { element -> Int32 in
                let child = make(element.expression)
                body[child].label = sema.label(element.label)
                return child
            }
            for (i, c) in children.enumerated() where !body[c].label.isEmpty && children[..<i].contains(where: { body[$0].label == body[c].label }) {
                fail(span(e), "cannot create a tuple with a duplicate element label")
                break
            }
            return body.add(.tuple, span(e), children)
        case .arrayExpr(let e): return body.add(.array, span(e), e.elements.map { make($0.expression) })
        case .dictionaryExpr(let e):
            var children: [Int32] = []
            if case .elements(let list) = e.content { for element in list { children.append(make(element.key)); children.append(make(element.value)) } }
            return body.add(.dictionary, span(e), children)
        case .memberAccessExpr(let e): return make(member: e)
        case .functionCallExpr(let e): return make(call: e)
        case .subscriptCallExpr(let e):
            return make(subscript: e, ExprSyntax(e), e.trailingClosure, e.additionalTrailingClosures)
        case .prefixOperatorExpr(let e):
            let name = e.operator.text
            if name == "-", isNumber(e.expression) {
                let inner = make(e.expression)
                body[inner].start = Int32(offset(e.operator.positionAfterSkippingLeadingTrivia))
                body.texts[Int(body[inner].value)] = "-" + body.texts[Int(body[inner].value)]
                return inner
            }
            let function = operatorRef(e.operator, .prefix)
            return body.add(.prefixUnary, span(e), [function, make(e.expression)])
        case .postfixOperatorExpr(let e):
            let operand = make(e.expression)
            return chain(body.add(.postfixUnary, span(e), [operatorRef(e.operator, .postfix), operand]), e)
        case .infixOperatorExpr(let e): return make(infix: e)
        case .ternaryExpr(let e):
            let id = body.add(.ternary, span(e), [make(e.condition), make(e.thenExpression), make(e.elseExpression)])
            body[id].value = Int32(offset(e.questionMark.positionAfterSkippingLeadingTrivia))
            return id
        case .inOutExpr(let e): return make(address: e)
        case .forceUnwrapExpr(let e):
            let value = make(e.expression)
            var at = value
            while [.paren, .tryExpr, .unsafeExpr].contains(body[at].kind) { at = body[at].first }
            if body[at].kind == .nilLiteral { fail(at, "'nil' literal cannot be force unwrapped") }
            return chain(body.add(.forceValue, span(e), [value]), e)
        case .optionalChainingExpr(let e):
            let inner = make(e.expression)
            // `_? = x` is `_ = x`.
            return body[inner].kind == .discardAssignment ? inner : chain(body.add(.bindOptional, span(e), [inner]), e)
        case .tryExpr(let e):
            let kind: SwlNodeKind = e.questionOrExclamationMark == nil ? .tryExpr : e.questionOrExclamationMark!.tokenKind == .exclamationMark ? .forceTry : .optionalTry
            return body.add(kind, span(e), [make(e.expression)])
        case .asExpr(let e):
            let kind: SwlNodeKind = e.questionOrExclamationMark == nil ? .coerce : e.questionOrExclamationMark!.tokenKind == .exclamationMark ? .forcedCast : .conditionalCast
            let id = body.add(kind, span(e), [make(e.expression)])
            body.nameStarts[id] = Int32(offset(e.asKeyword.positionAfterSkippingLeadingTrivia))
            let type = sema.resolve(e.type, typeScope)
            if type.isError { hasErrors = true }
            body[id].type = reduce(sema.settingEscaping(type, true))
            return id
        case .isExpr(let e):
            let id = body.add(.isCast, span(e), [make(e.expression)])
            body.nameStarts[id] = Int32(offset(e.isKeyword.positionAfterSkippingLeadingTrivia))
            let type = sema.resolve(e.type, typeScope)
            if type.isError { hasErrors = true }
            body[id].thrown = reduce(type)
            return id
        case .closureExpr(let e): return make(closure: e)
        case .consumeExpr(let e): return body.add(.consume, span(e), [make(e.expression)])
        case .copyExpr(let e): return body.add(.copy, span(e), [make(e.expression)])
        case .borrowExpr(let e): return body.add(.borrow, span(e), [make(e.expression)])
        case .unsafeExpr(let e): return body.add(.unsafeExpr, span(e), [make(e.expression)])
        case .genericSpecializationExpr(let e):
            // A function with its arguments: `f<Int>(1)`.
            let id = body.add(.unresolvedSpecialize, span(e), [make(e.expression)])
            let args = sema.resolve(arguments: e.genericArgumentClause, typeScope) ?? []
            if args.contains(where: \.isError) { hasErrors = true }
            body[id].subs = types.make(.pack, 0, args.map(\.id))
            return id
        case .macroExpansionExpr(let e): return make(macro: e)
        case .ifExpr(let e):
            checkPlace(of: ExprSyntax(e), "if")
            return make(if: e, isExpression: true)
        case .switchExpr(let e):
            checkPlace(of: ExprSyntax(e), "switch")
            return make(switch: e, isExpression: true)
        case .packExpansionExpr(let e): return body.add(.packExpansion, span(e), [make(e.repetitionPattern)])
        case .packElementExpr(let e): return body.add(.packElement, span(e), [make(e.pack)])
        case .typeExpr(let e):
            let type = sema.resolve(e.type, typeScope)
            return type.isError ? body.add(.error, span(e)) : typeNode(type, span(e))
        case .awaitExpr(let e): return error(e, "'await' is not supported: Wiffer has no concurrency")
        case .regexLiteralExpr(let e): return error(e, "regular expression literals are not supported")
        case .keyPathExpr(let e): return make(keyPath: e)
        case .patternExpr(let e): return error(e, "'\(e.pattern.trimmedDescription)' is a pattern, which can only appear in 'case' and bindings")
        case .editorPlaceholderExpr(let e): return error(e, "editor placeholder in source file")
        case .missingExpr(let e): return error(e, "expected an expression")
        default: return error(expr, "this expression is not supported")
        }
    }

    private func isNumber(_ e: ExprSyntax) -> Bool { e.is(IntegerLiteralExprSyntax.self) || e.is(FloatLiteralExprSyntax.self) }

    private func literal(_ kind: SwlNodeKind, _ text: String, _ syntax: some SyntaxProtocol) -> Int32 {
        let id = body.add(kind, span(syntax))
        body[id].value = body.text(text)
        return id
    }

    /// The end of a chain that starts with `.member` or has a `?` in it: what is
    /// neither continued by a member, a call, a subscript, `!` or `?`.
    private func chain(_ id: Int32, _ syntax: some SyntaxProtocol) -> Int32 {
        guard let parent = syntax.parent else { return finishChain(id) }
        if let up = parent.as(MemberAccessExprSyntax.self), up.base?.id == syntax.id { return id }
        if let up = parent.as(FunctionCallExprSyntax.self), up.calledExpression.id == syntax.id { return id }
        if let up = parent.as(SubscriptCallExprSyntax.self), up.calledExpression.id == syntax.id { return id }
        if let up = parent.as(ForceUnwrapExprSyntax.self), up.expression.id == syntax.id { return id }
        if let up = parent.as(OptionalChainingExprSyntax.self), up.expression.id == syntax.id { return id }
        if let up = parent.as(GenericSpecializationExprSyntax.self), up.expression.id == syntax.id { return id }
        if let up = parent.as(PostfixOperatorExprSyntax.self), up.expression.id == syntax.id { return finishChain(id, isOperand: true) }
        // `x?.y = z` assigns inside the chain.
        if let up = parent.as(InfixOperatorExprSyntax.self), up.leftOperand.id == syntax.id, isAssigning(up) { return id }
        return finishChain(id)
    }
    private func isAssigning(_ e: InfixOperatorExprSyntax) -> Bool {
        if e.operator.is(AssignmentExprSyntax.self) { return true }
        guard let op = e.operator.as(BinaryOperatorExprSyntax.self) else { return false }
        return isAssignment(types.name(op.operator.text))
    }
    func isAssignment(_ name: SwlName) -> Bool { sema.isAssignmentOperator(name) }

    /// A postfix operator goes on with a chain of `?`, but not with one of `.member`:
    /// `x?.y++.f()`, `(.a)++`. (getMemberChainSubExpr)
    private func finishChain(_ id: Int32, isOperand: Bool = false) -> Int32 {
        var out = id, at = id
        while [.bindOptional, .unresolvedDot, .call, .subscriptRef, .forceValue, .unresolvedSpecialize, .dotSelf].contains(body[at].kind) { at = body[at].first }
        if body[at].kind == .unresolvedMember { out = body.add(.unresolvedChain, at: id, [id]) }
        return !isOperand && hasOpenBind(out) ? body.add(.optionalEvaluation, at: id, [out]) : out
    }

    private func operatorRef(_ token: TokenSyntax, _ fixity: SwlModifiers) -> Int32 {
        let name = types.name(token.text)
        let position = offset(token.positionAfterSkippingLeadingTrivia)
        let range = SwlRange(position, position)
        for entry in scopes.reversed() where entry.name == name && entry.decl.kind == .function { return declRef(entry.decl, range) }
        let found = operators(name).filter { decl in
            fixity.isEmpty ? decl.modifiers.isDisjoint(with: [.prefix, .postfix]) && decl.labels.count == 2 : decl.modifiers.contains(fixity)
        }
        if found.isEmpty { fail(range, "'\(token.text)' is not a \(fixity.isEmpty ? "binary" : fixity == .prefix ? "prefix unary" : "postfix unary") operator"); return body.add(.error, range) }
        let id = named(name, found, range, nil)
        body[id].flags.insert(.applied)
        return id
    }

    func resolve(thrown syntax: TypeSyntax) -> SwlType {
        // All of it is written: nothing would say what a `_` in it is.
        var scope = typeScope
        scope.allowsUnbound = false
        let type = sema.resolve(syntax, scope)
        guard !type.isError, !hasUnbound(type), let error = sema.known(sema.names.Error), !sema.satisfies(type, error, signature) else { return type }
        fail(span(syntax), "thrown type '\(sema.shown(type))' does not conform to the 'Error' protocol")
        return .error
    }
    /// There is no `_Concurrency` module, and nothing that would run a task.
    private func noConcurrency(_ word: TokenSyntax) {
        if context.module !== sema.swift { fail(span(word), SwlSema.noConcurrency) }
    }

    private func make(infix e: InfixOperatorExprSyntax) -> Int32 {
        if let assign = e.operator.as(AssignmentExprSyntax.self) {
            let place = make(e.leftOperand)
            let id = body.add(.assign, span(e), [place, make(e.rightOperand)])
            body[id].value = Int32(offset(assign.positionAfterSkippingLeadingTrivia))
            return hasOpenBind(place) ? body.add(.optionalEvaluation, at: id, [id]) : id
        }
        guard let op = e.operator.as(BinaryOperatorExprSyntax.self) else { return error(e, "unexpected operator") }
        if let word = effect(e.rightOperand), !isAssignment(types.name(op.operator.text)) {
            fail(span(e.rightOperand), "'\(word)' cannot appear to the right of a non-assignment operator")
        }
        // With an operator that binds less than `=` or `? :`.
        let last = e.leftOperand.as(TernaryExprSyntax.self)?.elseExpression ?? e.leftOperand.as(InfixOperatorExprSyntax.self).flatMap { left in
            left.operator.is(AssignmentExprSyntax.self) || left.operator.as(BinaryOperatorExprSyntax.self).map { isAssignment(types.name($0.operator.text)) } == true ? left.rightOperand : nil
        }
        if let last, let word = effect(last) {
            fail(span(last), "'\(word)' following \(e.leftOperand.is(TernaryExprSyntax.self) ? "conditional" : "assignment") operator does not cover everything to its right")
        }
        let left = make(e.leftOperand)
        let function = operatorRef(op.operator, [])
        let id = body.add(.binary, span(e), [function, left, make(e.rightOperand)])
        return isAssignment(types.name(op.operator.text)) && hasOpenBind(left) ? body.add(.optionalEvaluation, at: id, [id]) : id
    }
    /// `try` and the like, which cover everything to the right of them.
    private func effect(_ e: ExprSyntax) -> String? {
        if let e = e.as(TryExprSyntax.self) { return e.questionOrExclamationMark.map { "try" + $0.text } ?? "try" }
        return e.is(AwaitExprSyntax.self) ? "await" : e.is(UnsafeExprSyntax.self) ? "unsafe" : nil
    }
    private func hasOpenBind(_ id: Int32) -> Bool {
        var at = id
        while at >= 0 {
            switch body[at].kind {
            case .bindOptional: return true
            case .unresolvedDot, .call, .subscriptRef, .forceValue, .dotSelf, .unresolvedSpecialize, .unresolvedChain: at = body[at].first
            case .postfixUnary: at = body.child(at, 1)
            default: return false
            }
        }
        return false
    }

    private func make(member e: MemberAccessExprSyntax) -> Int32 {
        let range = span(e)
        let token = e.declName.baseName
        guard let base = e.base else {
            let labels = e.declName.argumentNames != nil
            return chain(unresolved(.unresolvedMember, token.tokenKind == .keyword(.`init`) ? sema.names.`init` : sema.name(token), range, [], labels ? .compound : []), e)
        }
        if token.tokenKind == .keyword(.self) { return chain(body.add(.dotSelf, range, [make(base)]), e) }
        if let module = moduleNamed(base) {
            let name = sema.name(token)
            if module === sema.builtin, let type = sema.builtinType(types.text(name), []) { return chain(typeNode(type, range), e) }
            let found = module === sema.builtin ? sema.builtinFunction(name).map { [$0] } ?? [] : sema.lookup(name, inModule: module, from: context)
            if found.isEmpty { return error(e, "module '\(types.text(module.name))' has no member named '\(types.text(name))'") }
            return named(name, found, span(token), nil)
        }
        let inner = make(base)
        let name: SwlName
        switch token.tokenKind {
        case .integerLiteral(let text): name = types.name(text)
        case .keyword(.`init`):
            name = sema.names.`init`
            if context.kind == .initializer, let base = e.base, base.is(SuperExprSyntax.self) || base.as(DeclReferenceExprSyntax.self)?.baseName.tokenKind == .keyword(.`self`) {
                if e.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.id != ExprSyntax(e).id { return error(e, "cannot reference '\(e.trimmedDescription)' initializer delegation as function value") }
            }
        case .identifier, .keyword: name = sema.name(token)
        default: name = types.name(token.text)
        }
        let id = unresolved(.unresolvedDot, name, range, [inner], e.declName.argumentNames == nil ? [] : .compound)
        if e.declName.argumentNames != nil { body.nameStarts[id] = Int32(offset(e.declName.positionAfterSkippingLeadingTrivia)) }
        if let names = e.declName.argumentNames { body[id].subs = types.make(.tuple, 0, names.arguments.flatMap { [SwlType.void.id, sema.label($0.name).id] }) }
        return chain(id, e)
    }

    func arguments(_ list: LabeledExprListSyntax, _ trailing: ClosureExprSyntax?, _ more: MultipleTrailingClosureElementListSyntax) -> ([Int32], SwlNodeFlags) {
        var out = list.map { argument -> Int32 in
            let id = make(argument.expression)
            body[id].label = sema.label(argument.label)
            return id
        }
        if let trailing { out.append(make(closure: trailing)); body[out.last!].flags.insert(.trailing) }
        for closure in more {
            let id = make(closure: closure.closure)
            body[id].label = sema.label(closure.label)
            body[id].flags.insert(.trailing)
            out.append(id)
        }
        return (out, trailing == nil ? [] : .trailing)
    }

    /// `&x` is an argument, or what the accessors that change something give.
    private func make(address e: InOutExprSyntax) -> Int32 {
        let misplaced = "'&' may only be used to pass an argument to an inout parameter"
        func made() -> Int32 { body.add(.inoutRef, span(e), [make(e.expression)], .explicit) }
        var at = Syntax(e), isInParens = false
        while let up = at.parent {
            if up.is(LabeledExprSyntax.self), let list = up.parent?.as(LabeledExprListSyntax.self), let place = list.parent {
                if let tuple = place.as(TupleExprSyntax.self) {
                    if list.count != 1 || list.first?.label != nil { break }
                    at = Syntax(tuple)
                    isInParens = true
                    continue
                }
                if place.is(SubscriptCallExprSyntax.self) || place.is(KeyPathSubscriptComponentSyntax.self) { return error(e, "an inout argument cannot be passed to a subscript") }
                // `f((&x))`: understood, but wrong.
                if isInParens { fail(span(e), misplaced) }
                return made()
            }
            // `&x == pointer`. What is `inout` isn't written with `&` here: `x += 1`.
            if up.is(PrefixOperatorExprSyntax.self) || up.is(PostfixOperatorExprSyntax.self) || up.as(InfixOperatorExprSyntax.self)?.operator.is(BinaryOperatorExprSyntax.self) == true {
                if isInParens { fail(span(e), misplaced) }
                return made()
            }
            break
        }
        if context.kind == .accessor, [.modify, .mutate, .unsafeMutableAddress, .yieldingMutate].contains(context.accessorKind) { return made() }
        return error(e, misplaced)
    }
    private func make(subscript e: SubscriptCallExprSyntax, _ whole: ExprSyntax, _ closure: ClosureExprSyntax?, _ more: MultipleTrailingClosureElementListSyntax) -> Int32 {
        let base = make(e.calledExpression)
        let (args, trailing) = arguments(e.arguments, closure, more)
        let id = body.add(.subscriptRef, span(whole), [base] + args, trailing)
        body[id].value = Int32(offset(e.leftSquare.positionAfterSkippingLeadingTrivia))
        return chain(id, whole)
    }
    private func make(call e: FunctionCallExprSyntax) -> Int32 {
        // `if f(1) { $0 } {`: in a condition the parser makes `f(1)` a call of its own, and the
        // closure one of what that gives. swiftc has one call, as everywhere else.
        var written = e
        if e.leftParen == nil, e.trailingClosure != nil {
            if let inner = e.calledExpression.as(FunctionCallExprSyntax.self), inner.leftParen != nil, inner.trailingClosure == nil { written = inner }
            if let inner = e.calledExpression.as(SubscriptCallExprSyntax.self), inner.trailingClosure == nil { return make(subscript: inner, ExprSyntax(e), e.trailingClosure, e.additionalTrailingClosures) }
        }
        let callee = written.calledExpression
        var function: Int32
        if let type = type(of: callee) {
            if type.isError { return body.add(.error, span(e)) }
            function = typeNode(type, span(callee))
        } else { function = make(callee) }
        if body[function].kind == .paren, body[body[function].first].kind == .typeRef { function = body[function].first }
        let (args, trailing) = arguments(written.arguments, e.trailingClosure, e.additionalTrailingClosures)
        // `type(of: x)`
        if body[function].kind == .declRef || body[function].kind == .unresolvedName, let ref = callee.as(DeclReferenceExprSyntax.self), ref.baseName.text == "type",
           args.count == 1, types.text(body[args[0]].label) == "of" { return chain(body.add(.dynamicType, span(e), [args[0]]), e) }
        if let id = literalInit(function, args, span(e)) { return chain(id, e) }
        body[function].flags.insert(.applied)
        let id = body.add(.call, span(e), [function] + args, trailing)
        if e.trailingClosure != nil { body.argumentEnds[id] = written.rightParen.map { Int32(offset($0.positionAfterSkippingLeadingTrivia)) } ?? body[function].end }
        // Where arguments that aren't written are.
        body[id].value = Int32(written.leftParen.map { offset($0.positionAfterSkippingLeadingTrivia) } ?? args.first.map { Int(body[$0].start) } ?? span(e).end)
        return chain(id, e)
    }

    /// `UInt8(5)` is the literal as a UInt8, not a conversion of an Int.
    private func literalInit(_ function: Int32, _ args: [Int32], _ range: SwlRange) -> Int32? {
        guard body[function].kind == .typeRef, args.count == 1, body[args[0]].label.isEmpty else { return nil }
        var literal = args[0]
        while body[literal].kind == .paren { literal = body[literal].first }
        let type = types.typeOperand(body[function].type, 0)
        guard types.kind(type) == .nominal, let name = literalProtocol(literal), let p = proto(name), sema.conformance(of: type, to: p) != nil else { return nil }
        let id = body.add(.coerce, range, [literal])
        body[id].type = type
        return id
    }
    private func make(string e: StringLiteralExprSyntax) -> Int32 {
        let range = SwlRange(span(e).start, span(e).start)
        let hasExpression = e.segments.contains { if case .expressionSegment = $0 { return true }; return false }
        if !hasExpression {
            guard let text = e.representedLiteralValue else { return error(e, "invalid escape sequence in literal") }
            let id = body.add(.stringLiteral, range)
            body[id].value = body.text(text)
            return id
        }
        // What the parser found wrong in a segment has no value.
        for case .stringSegment(let s) in e.segments where s.hasError { return error(e, "invalid escape sequence in literal") }
        // A `tap`: the call that makes the interpolation, then its appending calls.
        let variable = makeLocal(types.name("$interpolation"), range.start, isLet: false, isWritten: false)
        declare(variable)
        var children: [Int32] = [-1]
        var literals = 0, interpolations = 0
        var last = range.start
        // The parser gives each line of the text its own segment: together they are one.
        var text = "", hasText = false, start = 0
        let segments = Array(e.segments)
        for (i, segment) in segments.enumerated() {
            switch segment {
            case .stringSegment(let s):
                if !hasText { text = ""; hasText = true; start = i == 0 ? offset(e.openingQuote.endPositionBeforeTrailingTrivia) : offset(s.content.positionAfterSkippingLeadingTrivia) }
                s.appendUnescapedLiteralValue(stringLiteralKind: e.stringLiteralKind ?? .singleLine, delimiterLength: e.delimiterLength, to: &text)
                if i + 1 < segments.count, case .stringSegment = segments[i + 1] { continue }
                hasText = false
                literals += text.utf8.count
                let position = children.count == 1 ? range.start : start
                last = position
                let argument = body.add(.stringLiteral, SwlRange(position, position), [], .implicit)
                body[argument].value = body.text(text)
                children.append(append(variable, "appendLiteral", SwlRange(start, position), [argument], []))
            case .expressionSegment(let s):
                interpolations += 1
                let (args, trailing) = arguments(s.expressions, nil, [])
                let start = offset(s.leftParen.positionAfterSkippingLeadingTrivia)
                let call = append(variable, "appendInterpolation", SwlRange(start, offset(s.rightParen.positionAfterSkippingLeadingTrivia)), args, trailing)
                body[body[call].first].end = Int32(start)
                body[call].value = Int32(start)
                children.append(call)
            }
        }
        _ = scopes.popLast()
        let type = known("DefaultStringInterpolation")
        let function = typeNode(type, range, .implicit)
        body[function].flags.insert(.applied)
        func number(_ value: Int, _ label: String) -> Int32 {
            let id = body.add(.integerLiteral, range, [], .implicit)
            body[id].value = body.text("\(value)")
            body[id].label = types.name(label)
            return id
        }
        children[0] = body.add(.call, range, [function, number(literals, "literalCapacity"), number(interpolations, "interpolationCount")], .implicit)
        let tap = body.add(.tap, SwlRange(range.start, last), children, .implicit)
        body[tap].decl = variable.id
        return body.add(.interpolatedString, range, [tap])
    }
    private func append(_ variable: SwlDecl, _ name: String, _ range: SwlRange, _ args: [Int32], _ flags: SwlNodeFlags) -> Int32 {
        let base = declRef(variable, SwlRange(range.start, range.start), .implicit)
        let member = unresolved(.unresolvedDot, types.name(name), range, [base], [.implicit, .applied])
        return body.add(.call, range, [member] + args, flags.union(.implicit))
    }

    private func make(macro e: MacroExpansionExprSyntax) -> Int32 {
        let place = span(e)
        let id = body.add(.magicLiteral, SwlRange(Int(place.start), Int(place.start)))
        let location = file.location(offset(e.positionAfterSkippingLeadingTrivia))
        switch e.macroName.text {
        case "line": body[id].value = body.text("\(location.line)"); body[id].decl = 1
        case "column": body[id].value = body.text("\(location.column)"); body[id].decl = 1
        case "file", "fileID", "filePath": body[id].value = body.text(file.path)
        case "function": body[id].value = body.text(sema.fullName(context.storage ?? context))
        default: return error(e, "no macro named '\(e.macroName.text)'")
        }
        return id
    }

    // MARK: Closures

    private func make(closure e: ClosureExprSyntax) -> Int32 {
        let id = body.add(.closure, span(e))
        let index = Int32(body.closures.count)
        body.closures.append(SwlClosure(node: id, parent: closure))
        body[id].value = index
        var captured: [(decl: SwlDecl, value: Int32)] = []
        if let list = e.signature?.capture {
            for item in list.items {
                let name = sema.name(item.name)
                let value: Int32
                if let initializer = item.initializer { value = make(initializer.value) }
                else { value = make(name: DeclReferenceExprSyntax(baseName: item.name), at: span(item.name)) }
                let decl = makeLocal(name, offset(item.name.positionAfterSkippingLeadingTrivia), isLet: item.specifier?.specifier.tokenKind != .keyword(.weak))
                if let specifier = item.specifier {
                    if specifier.specifier.tokenKind == .keyword(.weak) { decl.modifiers.insert(.weak) }
                    else { decl.modifiers.insert(specifier.detail?.tokenKind == .keyword(.unsafe) ? .unmanaged : .unowned) }
                }
                if captured.contains(where: { $0.decl.name == name }) { fail(span(item.name), "invalid redeclaration of '\(types.text(name))'") }
                captured.append((decl, value))
                if !decl.modifiers.isDisjoint(with: [.weak, .unowned, .unmanaged]) { ownedLocals.append(decl) }
                guard let me = selfDecl, name == me.name else { continue }
                if decl.modifiers.contains(.weak) { weakClosures.insert(index) }
                // `[self]` of the function's own, not `[self = other]`.
                else if body[value].kind == .declRef, body[value].decl == me.id || selves.captured.contains(body[value].decl) { selves.captured.insert(decl.id) }
            }
        }
        let outer = closure, around = (isInDefer, jumps)
        // `break` can't leave a closure.
        (isInDefer, jumps) = (false, [])
        defer { (isInDefer, jumps) = around }
        inScope {
            for (decl, _) in captured { declare(decl) }
            closure = index
            defer { closure = outer }
            if let signature = e.signature {
                body.closures[Int(index)].hasSignature = signature.parameterClause != nil
                var params: [SwlDecl] = []
                func param(_ token: TokenSyntax, _ type: TypeSyntax?, isVariadic: Bool = false) {
                    let decl = makeLocal(token.tokenKind == .wildcard ? .empty : sema.name(token), offset(token.positionAfterSkippingLeadingTrivia), isLet: true)
                    var written = SwlType.none, ownership: SwlParamFlags = []
                    if let type {
                        let (resolved, flags) = sema.resolveParameter(type, place(isVariadic ? .variadic : .parameter))
                        written = flags.contains(.inout) ? inout_(resolved) : resolved
                        if resolved.isError { hasErrors = true }
                        if swlIsChangeable(flags) { decl.modifiers.remove(.let) }
                        decl.isUnwrapped = !isVariadic && swlIsUnwrapped(type)
                        ownership = flags.intersection([.owned, .shared, .noImplicitCopy])
                        if !isVariadic, !sema.saysOwner(flags) { sema.note(copyOf: resolved, isParam: true, type, typeScope) }
                    }
                    body.closures[Int(index)].paramFlags.append(ownership)
                    if !decl.name.isEmpty, params.contains(where: { $0.name == decl.name }) { fail(span(token), "invalid redeclaration of '\(types.text(decl.name))'") }
                    params.append(decl)
                    body.closures[Int(index)].paramTypes.append(written)
                    declare(decl)
                }
                switch signature.parameterClause {
                case .simpleInput(let list)?: for p in list { param(p.name, nil) }
                case .parameterClause(let clause)?: for p in clause.parameters {
                    if p.secondName != nil, p.firstName.tokenKind != .wildcard { fail(span(p.firstName), "closure cannot have keyword arguments") }
                    param(p.secondName ?? p.firstName, p.type, isVariadic: p.ellipsis != nil)
                }
                case nil: break
                }
                body.closures[Int(index)].params = params
                if let result = signature.returnClause {
                    if result.type.is(ImplicitlyUnwrappedOptionalTypeSyntax.self) { fail(span(result.type), "using '!' is not allowed here; perhaps '?' was intended?") }
                    body.closures[Int(index)].resultType = sema.resolve(result.type, place(.result))
                }
                if let async = signature.effectSpecifiers?.asyncSpecifier { noConcurrency(async) }
                if let clause = signature.effectSpecifiers?.throwsClause {
                    body.closures[Int(index)].hasExplicitThrows = true
                    body.closures[Int(index)].throwsClause = clause.type.map { resolve(thrown: $0) } ?? types.anyError
                }
            }
            let statements = make(statements: e.statements)
            body.setChildren(id, statements)
            // One expression is what the closure returns.
            if statements.count == 1, !body[statements[0]].kind.isStatement {
                let value = moved(below: statements[0], .returnStmt)
                body[value].flags.formUnion([.impliedResult, .onlyResult])
                body[statements[0]].flags = [.implicit, .single]
                body[id].flags.insert(.single)
            } else if statements.count == 1, body[statements[0]].kind == .returnStmt {
                body[id].flags.insert(.single)
                // `{ return }` gives a value, too: `()`.
                if body[statements[0]].first < 0 {
                    let start = Int(body[statements[0]].start)
                    body.setChildren(statements[0], [body.add(.tuple, SwlRange(start, start), [], .implicit)])
                }
                if let value = body.children(statements[0]).first { body[value].flags.insert(.onlyResult) }
            }
            else if statements.count == 1, body[statements[0]].kind == .ifStmt || body[statements[0]].kind == .switchStmt, canBeValue(statements[0]) {
                let statement = moved(below: statements[0], .returnStmt)
                let value = whole(statement, SwlRange(Int(body[statement].start), Int(body[statement].end)))
                body[value].flags.insert(.impliedResult)
                markResults(value)
                body.setChildren(statements[0], [value])
                body[statements[0]].flags = [.implicit, .single]
                body[id].flags.insert(.single)
            }
        }
        body.closures[Int(index)].captureList = captured
        if body.closures[Int(index)].paramTypes.count < body.closures[Int(index)].params.count {
            body.closures[Int(index)].paramTypes = body.closures[Int(index)].params.map { _ in .none }
            body.closures[Int(index)].paramFlags = body.closures[Int(index)].params.map { _ in [] }
        }
        return id
    }
}
