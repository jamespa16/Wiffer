// Checking bodies: which there are, and their statements in order. After lib/Sema's
// TypeCheckStmt.cpp, and CSSyntacticElement.cpp for the statements of closures
// (swl_expr.swift).

/// The statements of a main file, checked one after another, as far as was needed.
final class SwlTopLevel {
    var checker: SwlExprChecker?
    var list: [Int32] = []
    var next = 0
    var isRunning = false
    /// What a `guard` binds: where that ends, and its place in the list.
    var variables: [(name: SwlName, decl: SwlDecl, end: Int, item: Int)] = []
}

extension SwlSema {
    // MARK: Bodies

    /// The typed body of a function, initialiser, deinitialiser or accessor; nil for one
    /// without a body. It isn't kept.
    public func checkBody(of d: SwlDecl) -> SwlBody? {
        guard let statements = statements(of: d) else { return nil }
        let c = SwlExprChecker(self, d, file(of: d))
        c.checkFunction(statements)
        return finished(c)
    }

    /// Whether a `didSet` without a parameter uses `oldValue`. If it doesn't, setting the
    /// property doesn't read it first.
    func usesOldValue(_ d: SwlDecl) -> Bool {
        guard let statements = statements(of: d) else { return false }
        var isNamed = false
        for token in statements.tokens(viewMode: .sourceAccurate) where token.text == "oldValue" || token.text == "`oldValue`" { isNamed = true; break }
        if !isNamed { return false }
        // It could be another variable's name.
        let c: SwlExprChecker
        if let home = localHome(of: d) {
            guard let made = home.checker.localBody(of: d, home.node) else { return false }
            c = made
        } else {
            c = SwlExprChecker(self, d, file(of: d))
            c.checkFunction(statements)
        }
        return c.body.nodes.contains { $0.kind == .declRef && $0.decl == c.oldValue?.id } || c.body.uses.contains { $0 === c.oldValue } || c.body.closures.contains { $0.uses.contains { $0 === c.oldValue } }
    }

    /// The typed initial value of the variables of one binding, `let (a, b) = f()`: ask with
    /// the first of them. The root is a bindingDecl.
    public func checkInitializer(of d: SwlDecl) -> SwlBody? {
        guard d.kind == .variable, d.file >= 0, let binding = d.binding else { return nil }
        if let home = localHome(of: d) { return home.checker.localValue(of: d, home.node)?.body }
        if let done = initializers.removeValue(forKey: d.id) { return done }
        guard initializing.insert(d.id).inserted else { return nil }
        openBodies += SwlSema.openValue
        defer { initializing.remove(d.id); openBodies -= SwlSema.openValue }
        if openBodies > SwlSema.maxOpenBodies {
            report("'\(describe(d))' depends on too long a chain of other declarations", d)
            return nil
        }
        let c = SwlExprChecker(self, d, file(of: d))
        c.checkBinding(binding, siblings(of: d))
        return finished(c)
    }
    /// The body that a declaration is local to, while it hasn't been checked there. Nothing
    /// of it can be checked without that: it uses what is around it.
    func localHome(of d: SwlDecl) -> (checker: SwlExprChecker, node: Int32)? {
        if localHomes.isEmpty { return nil }
        var at: SwlDecl? = d.kind == .accessor ? d.storage : d
        while let next = at, next.kind != .module {
            if let home = localHomes[next.id] { return home }
            at = next.parent
        }
        return nil
    }
    /// Whether a variable has one, if only the `nil` of `var a: Int?`.
    func hasInitialValue(_ d: SwlDecl) -> Bool {
        guard let binding = d.binding else { return false }
        if binding.initializer != nil { return true }
        if d.modifiers.contains(.lazy) || d.modifiers.contains(.override) || d.nominalParent?.kind == .protocol { return false }
        if let block = binding.accessorBlock {
            guard case .accessors(let list) = block.accessors, list.allSatisfy({ $0.accessorSpecifier.tokenKind == .keyword(.willSet) || $0.accessorSpecifier.tokenKind == .keyword(.didSet) }) else { return false }
        }
        guard let type = swlWrittenType(binding), !d.attributes.contains(where: { types.text($0.name) == "_extern" }) else { return false }
        return !d.modifiers.contains(.let) && startsAsNil(type)
    }
    /// The literals that an enum's elements stand for, in order, each of the raw type: the
    /// children of the root, a brace.
    public func checkRawValues(of d: SwlDecl) -> SwlBody? {
        guard d.kind == .enum, d.file >= 0 else { return nil }
        let raw = rawType(of: d)
        if raw.isNone || raw.isError { return nil }
        let c = SwlExprChecker(self, d, file(of: d))
        c.checkRawValues(d.members.filter { $0.kind == .enumElement }, raw)
        return finished(c)
    }
    /// All the variables of a binding, in order.
    func siblings(of d: SwlDecl) -> [SwlDecl] {
        guard let binding = d.binding, !d.patternPath.isEmpty, let parent = d.parent else { return [d] }
        return parent.members.filter { $0.binding?.id == binding.id }
    }

    func writtenDefault(of d: SwlDecl, _ index: Int) -> ExprSyntax? {
        let params = params(of: d)
        guard d.file >= 0, index >= 0, index < params.count, params[index].hasDefault else { return nil }
        if let p = params[index].syntax?.as(FunctionParameterSyntax.self) { return p.defaultValue?.value }
        return params[index].syntax?.as(EnumCaseParameterSyntax.self)?.defaultValue?.value
    }
    /// The typed default argument of a parameter; nil if it has none.
    public func checkDefaultArgument(of d: SwlDecl, _ index: Int) -> SwlBody? { checkDefaultArgument(of: d, index, []) }
    /// A local function's can use what is around it.
    func checkDefaultArgument(of d: SwlDecl, _ index: Int, _ scopes: [(name: SwlName, decl: SwlDecl)], isInPattern: Bool = false, _ keep: (SwlExprChecker) -> Void = { _ in }) -> SwlBody? {
        guard let value = writtenDefault(of: d, index) else { return nil }
        let params = params(of: d)
        let key = Int64(d.id) << 16 | Int64(index)
        if scopes.isEmpty, let done = defaults.removeValue(forKey: key) { return done }
        openBodies += SwlSema.openValue
        defer { openBodies -= SwlSema.openValue }
        if openBodies > SwlSema.maxOpenBodies {
            report("'\(describe(d))' depends on too long a chain of other declarations", d)
            return nil
        }
        let type = params[index].type, isAutoclosure = params[index].flags.contains(.autoclosure) && types.kind(type) == .function
        func check(opensParameters: Bool) -> SwlExprChecker {
            let c = SwlExprChecker(self, d, file(of: d))
            c.body.parameter = Int32(index)
            c.noSelf = "default argument expression"
            c.isInPattern = isInPattern
            if !isAutoclosure {
                c.scopes = scopes.map { ($0.name, $0.decl, -1) }
            }
            // An autoclosure is evaluated when the function calls it.
            c.checkValue(value, isAutoclosure ? types.typeOperand(type, 0) : type, autoclosure: isAutoclosure ? type : .none, opensParameters: opensParameters)
            return c
        }
        // As upstream (typeCheckParameterDefault): for every type that the parameter can
        // have, and if that is wrong, for the one that the value has.
        let before = diagnostics.count
        var c = check(opensParameters: false)
        if c.hasErrors, !value.is(MacroExpansionExprSyntax.self), types.flags(type).contains(.hasParam), canSay(parameter: index, of: d) {
            let after = diagnostics.count, second = check(opensParameters: true)
            if second.hasErrors { diagnostics.removeSubrange(after...) } else {
                c = second
                let range = file(of: d).range(of: value)
                let messages = diagnostics[before..<after].filter { $0.file != Int(d.file) || $0.range.start < range.start || $0.range.end > range.end }
                diagnostics.replaceSubrange(before..<after, with: messages)
            }
        }
        keep(c)
        return finished(c)
    }
    /// Whether the default value of a parameter can say what its type parameters are: no other
    /// parameter has them, and no requirement ties them to another's.
    private func canSay(parameter index: Int, of d: SwlDecl) -> Bool {
        func used(_ t: SwlType) -> Set<SwlType> {
            var out: Set<SwlType> = []
            if t.isNone { return out }
            _ = types.contains(t) { if self.types.kind($0) == .param { out.insert($0) }; return false }
            return out
        }
        let params = params(of: d), own = used(params[index].type)
        /// Not those of which only a member is there: `(T.Element) -> Void`.
        func named(_ t: SwlType) -> Set<SwlType> {
            var out: Set<SwlType> = [], stack = [t], seen: Set<SwlType> = []
            while let t = stack.popLast() {
                if types.kind(t) == .param { out.insert(t) }
                if t.isNone || types.kind(t) == .member || !seen.insert(t).inserted { continue }
                types.forEachOperand(t) { stack.append($0) }
            }
            return out
        }
        for i in params.indices where i != index && !named(params[i].type).isDisjoint(with: named(params[index].type)) { return false }
        for r in signature(of: d)?.requirements ?? [] {
            let subject = used(r.subject), other = used(r.type)
            if subject.isDisjoint(with: own), other.isDisjoint(with: own) { continue }
            if r.kind == .sameType, types.kind(r.subject) == .member, types.kind(r.type) == .member { continue }
            if !subject.isSubset(of: own) || !other.isSubset(of: own) { return false }
        }
        return true
    }
    /// The type of a default value that says what the parameter's type is; none if the
    /// caller does, or if the value fits whatever that is.
    func defaultArgumentType(of d: SwlDecl, _ index: Int) -> SwlType {
        let key = Int64(d.id) << 16 | Int64(index)
        if let known = defaultTypes[key] { return known }
        // A default value that needs its own type.
        defaultTypes[key] = SwlType.none
        guard let body = checkDefaultArgument(of: d, index) else { return .none }
        defaults[key] = body
        if body.hasErrors || body.root < 0 { return .none }
        var type = body[body.root].type
        if params(of: d)[index].flags.contains(.autoclosure), types.kind(type) == .function { type = types.typeOperand(type, 0) }
        if type.isError || types.flags(type).contains(.hasParam) { return .none }
        defaultTypes[key] = type
        return type
    }

    /// The statements of a program's main file that aren't in any declaration.
    public func checkTopLevel(_ file: SwlFile, in module: SwlDecl) -> SwlBody? {
        // Asked for again: from the start.
        if let done = topLevels[file.index], done.checker == nil { topLevels[file.index] = nil }
        let top = topLevel(file, module)
        guard let c = top.checker, !top.list.isEmpty else { return nil }
        if !isMainOrEmpty(file) { return nil }
        advance(top, to: top.list.count)
        top.checker = nil
        c.finishBody()
        return finished(c)
    }
    private func topLevel(_ file: SwlFile, _ module: SwlDecl) -> SwlTopLevel {
        if let made = topLevels[file.index] { return made }
        module.file = Int32(file.index)
        let top = SwlTopLevel(), c = SwlExprChecker(self, module, file)
        topLevels[file.index] = top
        c.makeTopLevel(top)
        top.checker = c
        return top
    }
    private func advance(_ top: SwlTopLevel, to end: Int) {
        guard !top.isRunning, let c = top.checker else { return }
        top.isRunning = true
        while top.next < end {
            c.check(top.list[top.next])
            top.next += 1
        }
        top.isRunning = false
    }
    /// What a `guard` outside of declarations binds is seen by what comes after it, in
    /// declarations too.
    func topLevelVariable(_ name: SwlName, _ file: SwlFile, before offset: Int, _ context: SwlDecl) -> SwlDecl? {
        var module = context
        while let next = module.parent { module = next }
        if module === context { return nil }
        let hasGuard = hasTopLevelGuard[file.index] ?? file.resolved.statements.contains { if case .stmt(let s) = $0.item { return s.is(GuardStmtSyntax.self) }; return false }
        hasTopLevelGuard[file.index] = hasGuard
        if !hasGuard { return nil }
        let top = topLevel(file, module)
        guard let found = top.variables.last(where: { $0.name == name && $0.end <= offset }) else { return nil }
        advance(top, to: found.item + 1)
        return found.item < top.next ? found.decl : nil
    }

    private func finished(_ c: SwlExprChecker) -> SwlBody {
        exprWork += c.totalWork
        mostExprWork = max(mostExprWork, c.mostWork)
        c.settleCaptures()
        c.checkSelfUses()
        // The types that are written in it.
        if openBodies == 0 {
            let count = diagnostics.count
            checkGenericUses()
            if diagnostics.count > count { c.hasErrors = true }
        }
        c.body.hasErrors = c.hasErrors
        return c.body
    }

    func statements(of d: SwlDecl) -> CodeBlockItemListSyntax? {
        guard let syntax = d.syntax else { return nil }
        switch d.kind {
        case .function: return syntax.as(FunctionDeclSyntax.self)?.body?.statements
        case .initializer: return syntax.as(InitializerDeclSyntax.self)?.body?.statements
        case .deinitializer: return syntax.as(DeinitializerDeclSyntax.self)?.body?.statements
        case .accessor:
            if let accessor = syntax.as(AccessorDeclSyntax.self) { return accessor.body?.statements }
            if let block = syntax.as(AccessorBlockSyntax.self), case .getter(let list) = block.accessors { return list }
            return nil
        default: return nil
        }
    }

    // MARK: Names

    /// The functions of an operator, wherever they are declared.
    func operatorFunctions(_ name: SwlName) -> [SwlDecl] {
        if operatorTable == nil {
            var table: [SwlName: [SwlDecl]] = [:]
            for d in decls where d.kind == .function && !d.isLocal && isOperatorName(d.name) {
                // One in an extension of an unknown type is nobody's.
                if d.isInTypeContext, d.nominalParent == nil { continue }
                table[d.name, default: []].append(d)
            }
            // A requirement is only listed once, not again with what an extension of its
            // protocol implements it as.
            for name in table.keys.sorted(by: { $0.id < $1.id }) {
                let list = table[name]!
                table[name] = list.filter { d in
                    guard let parent = d.parent, parent.kind == .extension, let proto = parent.extended, proto.kind == .protocol, signature(of: parent)?.requirements == signature(of: proto)?.requirements else { return true }
                    return !list.contains { r in
                        r.parent === proto && genericParams(of: r).count == genericParams(of: d).count && resultType(of: r) == resultType(of: d)
                            && params(of: r).map(\.type) == params(of: d).map(\.type) && params(of: r).map(\.flags) == params(of: d).map(\.flags)
                    }
                }
            }
            operatorTable = table
        }
        return operatorTable![name] ?? []
    }
    func isAssignmentOperator(_ name: SwlName) -> Bool {
        if let known = assignmentOperators[name] { return known }
        let text = types.text(name)
        var answer = false
        for module in modules {
            guard let front = front.modules.first(where: { $0.name == types.text(module.name) }), let op = front.operators.infixOperators[text] else { continue }
            if let group = op.precedenceGroup, let found = front.operators.precedenceGraph.lookupGroup(group) { answer = found.assignment }
        }
        assignmentOperators[name] = answer
        return answer
    }
    func lookup(_ name: SwlName, inModule module: SwlDecl, from context: SwlDecl) -> [SwlDecl] {
        (module.memberTable[name] ?? []).filter { isUsable($0, from: context) }
    }
}

/// Where a declaration of variables starts: at `static`, not at other modifiers.
func swlStart(_ d: VariableDeclSyntax) -> AbsolutePosition {
    let modifier = d.modifiers.first { $0.name.tokenKind == .keyword(.static) || $0.name.tokenKind == .keyword(.class) }
    return (modifier?.name ?? d.bindingSpecifier).positionAfterSkippingLeadingTrivia
}

/// The type that a variable is declared with, which can be at the end: `var a, b: Int`.
func swlWrittenType(_ b: PatternBindingSyntax) -> TypeSyntax? {
    if let type = b.typeAnnotation?.type { return type }
    guard b.initializer == nil, let list = b.parent?.as(PatternBindingListSyntax.self) else { return nil }
    var isAfter = false
    for other in list {
        if isAfter {
            if let type = other.typeAnnotation?.type { return type }
            if other.initializer != nil { return nil }
        }
        if other.id == b.id { isAfter = true }
    }
    return nil
}

/// `inout` and `consuming`, not `__owned`: the function can change its parameter.
func swlIsChangeable(_ flags: SwlParamFlags) -> Bool { flags.contains(.inout) || flags.contains([.owned, .noImplicitCopy]) }

extension SwlExprChecker {
    /// The value of `var a: Int?`, which has none written: `nil`; of a tuple of such, one of them.
    /// One that overrides another has no storage of its own.
    func implicitNil(_ b: PatternBindingSyntax, _ d: VariableDeclSyntax) -> Int32? {
        guard b.initializer == nil, !d.modifiers.contains(where: { $0.name.tokenKind == .keyword(.override) }), d.bindingSpecifier.tokenKind == .keyword(.var), let type = swlWrittenType(b), sema.startsAsNil(type) else { return nil }
        return implicitNil(type, SwlRange(offset(swlStart(d)), span(d.bindings.last ?? b).end))
    }
    private func implicitNil(_ type: TypeSyntax, _ range: SwlRange) -> Int32 {
        guard let tuple = type.as(TupleTypeSyntax.self) else { return body.add(.nilLiteral, range, [], .implicit) }
        if tuple.elements.count == 1, let only = tuple.elements.first { return implicitNil(only.type, range) }
        return body.add(.tuple, range, tuple.elements.map { e in
            let id = implicitNil(e.type, range)
            body[id].label = sema.label(e.firstName)
            return id
        }, .implicit)
    }

    // MARK: What is in scope at the start

    /// `self` and the parameters.
    private func enter() {
        var function = context
        while !function.kind.isFunction, let up = function.parent, !up.kind.isNominal, up.kind != .extension, up.kind != .module { function = up }
        declareSelf(function)
        guard function.kind.isFunction else { return }
        var params = function.kind == .accessor ? [] : sema.params(of: function)
        if function.kind == .accessor, let storage = function.storage {
            if storage.kind == .subscript { params = sema.params(of: storage) }
        }
        for p in params where !p.name.isEmpty { declareParameter(p) }
        guard function.kind == .accessor, let storage = function.storage else { return }
        let value = sema.valueType(of: storage)
        let written = function.syntax?.as(AccessorDeclSyntax.self)?.parameters?.name
        func add(_ name: String) {
            let decl = makeLocal(written.map { sema.name($0) } ?? types.name(name), Int(function.offset), isLet: true)
            decl.modifiers.insert(.implicit)
            decl.type = value
            declare(decl)
            body.params.append(decl)
        }
        switch function.accessorKind {
        case .set, .willSet, .`init`: add("newValue")
        case .didSet:
            // The accessor has it only if it is used (`usesOldValue`).
            add("oldValue")
            if written == nil { oldValue = scopes.last?.decl }
        default: break
        }
    }

    func declareParameter(_ p: SwlParamDecl) {
        let decl = makeLocal(p.name, p.syntax.map { offset($0.positionAfterSkippingLeadingTrivia) } ?? Int(context.offset), isLet: !swlIsChangeable(p.flags))
        decl.type = p.flags.contains(.variadic) ? arrayDecl.map { types.nominal($0, [p.type]) } ?? .error : p.type
        decl.isUnwrapped = p.flags.contains(.unwrapped)
        decl.isParameter = true
        declare(decl)
        body.params.append(decl)
    }

    private func declareSelf(_ function: SwlDecl) {
        guard let nominal = function.isInTypeContext ? function.nominalParent : nil else { return }
        let isVariable = !function.kind.isFunction
        // A property's initial value has no `self`, unless it is lazy.
        if isVariable, !function.modifiers.contains(.lazy) { return }
        var type = sema.selfType(of: nominal)
        if nominal.kind == .protocol, let parent = function.parent, parent.kind == .extension { type = types.param(0, 0) }
        type = reduce(type)
        var isLet = true
        if nominal.kind == .class {
            if usesDynamicSelf(function) { type = types.make(.dynamicSelf, 0, [type.id]) }
        } else if isVariable || function.kind == .initializer || function.modifiers.contains(.mutating) || function.modifiers.contains(.consuming) { isLet = false }
        else if function.kind == .accessor, let storage = function.storage, !storage.isStatic {
            switch function.accessorKind {
            case .set, .modify, .yieldingMutate, .unsafeMutableAddress, .mutate, .`init`, .willSet, .didSet: isLet = function.modifiers.contains(.nonmutating)
            default: isLet = !function.modifiers.contains(.mutating) && !function.modifiers.contains(.consuming)
            }
        }
        if function.isStatic || function.kind == .accessor && function.storage?.isStatic == true { type = types.metatype(type); isLet = true }
        let decl = makeLocal(types.name("self"), Int(function.offset), isLet: isLet)
        decl.modifiers.insert(.implicit)
        decl.type = type
        selfDecl = decl
        body.selfDecl = decl
        home[decl.id] = -1
    }
    private func usesDynamicSelf(_ function: SwlDecl) -> Bool {
        switch function.kind {
        case .function: return types.flags(sema.resultType(of: function)).contains(.hasDynamicSelf)
        case .accessor: return function.storage.map { types.flags(sema.valueType(of: $0)).contains(.hasDynamicSelf) } ?? false
        case .initializer: return function.modifiers.contains(.convenience) && function.nominalParent?.modifiers.contains(.final) == false
        default: return false
        }
    }

    // MARK: Each kind of body

    func checkFunction(_ statements: CodeBlockItemListSyntax) {
        enter()
        setResult()
        let range = SwlRange(statements.isEmpty ? Int(context.offset) : span(statements).start, statements.isEmpty ? Int(context.offset) : span(statements).end)
        let list = make(statements: statements)
        body.root = body.add(.brace, range, list)
        // `{ 1 }` returns it.
        if list.count == 1, !(resultType == .void) || context.kind == .initializer, context.kind != .deinitializer {
            let only = list[0]
            let gives = !isAssigning || !(context.kind == .accessor && context.accessorKind != .get)
            if gives, context.kind != .initializer || body[only].kind == .nilLiteral && context.modifiers.contains(.failable) {
                if !body[only].kind.isStatement {
                    let value = moved(below: only, .returnStmt)
                    body[value].flags.insert(.impliedResult)
                    body[only].flags = [.implicit, .single]
                } else if body[only].kind == .ifStmt || body[only].kind == .switchStmt, canBeValue(only) {
                    let statement = moved(below: only, .returnStmt)
                    let value = whole(statement, SwlRange(Int(body[statement].start), Int(body[statement].end)))
                    body[value].flags.insert(.impliedResult)
                    body.setChildren(only, [value])
                    body[only].flags = [.implicit, .single]
                }
            }
        }
        if hasErrors { body.hasErrors = true }
        for id in body.children(body.root) { check(id) }
        if !opaqueResult.isNone, underlying.isNone, !hasErrors {
            let owner = context.kind == .accessor ? context.storage ?? context : context
            fail(SwlRange(Int(owner.offset), Int(owner.offset)), "'\(sema.fullName(owner))' declares an opaque return type, but has no return statements in its body from which to infer an underlying type")
        }
        finishBody()
    }
    /// The local declarations that waited for variables after them. Then each that this
    /// body has must have been checked: one that is left out would be accepted unseen.
    func settleLocals() {
        let list = lateLocals
        lateLocals = []
        for id in list where !checkedLocals.contains(id) { checkLocal(id) }
        if hasErrors || checkedLocals.count == localIDs.count { return }
        for id in localIDs where !checkedLocals.contains(id) { fail(id, "internal error: this declaration was not checked"); return }
    }
    /// The variables declared after a local function or type that have their name in it.
    private func laterVariables(_ id: Int32) -> [(name: SwlName, decl: SwlDecl, closure: Int32)] {
        let blocks = localBlocks.filter { $0.first <= id && id <= $0.last }
        guard !blocks.isEmpty, let syntax = sema.decls[Int(body[id].decl)].syntax else { return [] }
        var out: [(name: SwlName, decl: SwlDecl, closure: Int32)] = [], seen: Set<SwlName> = []
        for token in syntax.tokens(viewMode: .sourceAccurate) {
            guard case .identifier = token.tokenKind else { continue }
            let name = sema.name(token)
            guard let entry = blocks.lazy.compactMap({ $0.variables[name] }).first, seen.insert(name).inserted else { continue }
            if entry.decl.offset > body[id].start { out.append(entry) }
        }
        return out
    }
    private var isAssigning: Bool { context.kind == .accessor && [.set, .willSet, .didSet, .read, .modify, .yieldingBorrow, .yieldingMutate].contains(context.accessorKind) }

    private func setResult() {
        switch context.kind {
        case .function: resultType = sema.resultType(of: context)
        case .initializer: resultType = .void
        case .accessor:
            let value = context.storage.map { sema.valueType(of: $0) } ?? .error
            switch context.accessorKind {
            case .get: resultType = value
            case .unsafeAddress: resultType = pointerDecls[0].map { types.nominal($0, [value]) } ?? .error
            case .unsafeMutableAddress: resultType = pointerDecls[1].map { types.nominal($0, [value]) } ?? .error
            case .borrow: resultType = value
            case .mutate: resultType = inout_(value)
            default: resultType = .void
            }
        default: resultType = .void
        }
        if types.contains(resultType, { types.kind($0) == .opaque && isOwn(opaque: $0) }) {
            // The type behind `some P` is whatever is returned: the last type that is known.
            opaqueResult = resultType
        }
    }

    /// Whether an opaque type is defined here: by what is returned or by a variable's initial
    /// value. Another function's or variable's is a type like any other: `let x: S.A`.
    func isOwn(opaque type: SwlType, pattern: Int32 = -1) -> Bool {
        let owner = sema.decls[Int(types.payload(type))]
        if owner === context || owner === context.storage { return true }
        if context.kind == .accessor, owner === context.parent { return true }
        guard pattern >= 0, owner.kind.isStorage, owner.file == context.file else { return false }
        return owner.offset >= body[pattern].start && owner.offset <= body[pattern].end
    }

    /// `isInside`: a local variable's, with what is around it in `scopes` and `selfDecl`.
    func checkBinding(_ binding: PatternBindingSyntax, _ variables: [SwlDecl], isInside: Bool = false) {
        // What is wrong with its type is known.
        if binding.initializer == nil, let d = variables.first, sema.variableType(of: d).isError { return }
        if !isInside { enter() }
        if !isInside, let d = variables.first, d.isInTypeContext, !d.modifiers.contains(.lazy) { noSelf = "stored property initializer" }
        guard let value = binding.initializer.map({ make($0.value) }) ?? binding.parent?.parent?.as(VariableDeclSyntax.self).flatMap({ implicitNil(binding, $0) }) else { return }
        existingDecls = variables
        patternDecls = []
        var pattern = inPattern(variables.first?.modifiers.contains(.let) ?? true) { make(pattern: binding.pattern) }
        if let type = swlWrittenType(binding) { pattern = typed(pattern, type, binding.initializer?.value) }
        existingDecls = nil
        let start = binding.parent?.parent?.as(VariableDeclSyntax.self).map { swlStart($0) }
        let range = SwlRange(start.map { offset($0) } ?? span(binding).start, span(binding).end)
        body.root = body.add(.bindingDecl, range, [pattern, value])
        check(body.root)
        finishBody()
    }

    func checkValue(_ value: ExprSyntax, _ wanted: SwlType, autoclosure: SwlType = .none, opensParameters: Bool = false) {
        let node = make(value)
        body.root = node
        run(SwlGoal(node: node, wanted: wanted, purpose: .argument, opensParameters: opensParameters, isAutoclosure: !autoclosure.isNone))
        if !autoclosure.isNone, !hasErrors {
            // With the type that the value says, if that is what says it.
            let value = opensParameters ? body[body.root].type : wanted
            let autoclosure = types.function([], value, throwing: throwsOperand(autoclosure), functionFlags(autoclosure))
            let made = types.function([], value, throwing: throwsOperand(autoclosure), functionFlags(autoclosure).union(.escaping))
            body.root = make(.autoclosure, [body.root], made, at: body.root)
            if made != autoclosure { body.root = make(.functionConversion, [body.root], autoclosure, at: body.root) }
        }
        finishBody()
    }

    /// `case a = 1, b`: what isn't written counts on, or is the element's name.
    func checkRawValues(_ elements: [SwlDecl], _ raw: SwlType) {
        let isString = proto("ExpressibleByStringLiteral").map { conforms(raw, $0) } ?? false
        var next: (magnitude: UInt64, isNegative: Bool)? = (0, false)
        var seen: Set<String> = []
        var list: [Int32] = []
        for d in elements {
            guard let syntax = d.syntax?.as(EnumCaseElementSyntax.self) else { continue }
            let node: Int32
            if let value = syntax.rawValue?.value {
                node = make(value)
                if literalProtocol(node) == nil || [.interpolatedString, .nilLiteral, .magicLiteral].contains(body[node].kind) { fail(node, "raw value for enum case must be a literal"); continue }
                next = body[node].kind == .integerLiteral ? swlInteger(body.texts[Int(body[node].value)]) : nil
            } else {
                let place = SwlRange(offset(syntax.name.positionAfterSkippingLeadingTrivia), offset(syntax.name.positionAfterSkippingLeadingTrivia))
                node = body.add(isString ? .stringLiteral : .integerLiteral, place, [], .implicit)
                if isString { body[node].value = body.text(types.text(d.name)) }
                else {
                    guard let value = next else { fail(node, "enum case must declare a raw value when the preceding raw value is not an integer"); continue }
                    body[node].value = body.text((value.isNegative ? "-" : "") + String(value.magnitude))
                }
            }
            if let value = next {
                next = value.isNegative ? (value.magnitude - 1, value.magnitude > 1) : value.magnitude == .max ? nil : (value.magnitude + 1, false)
            }
            if body[node].value >= 0, body[node].kind != .booleanLiteral {
                let text = body.texts[Int(body[node].value)]
                let key = body[node].kind == .integerLiteral ? swlInteger(text).map { ($0.isNegative ? "-" : "") + String($0.magnitude) } ?? text : text
                if !seen.insert(key).inserted { fail(node, "raw value for enum case is not unique") }
            }
            list.append(node)
        }
        body.root = body.add(.brace, list.isEmpty ? SwlRange(Int(context.offset), Int(context.offset)) : SwlRange(Int(body[list[0]].start), Int(body[list.last!].end)), list)
        for i in list.indices {
            run(SwlGoal(node: list[i], wanted: raw, purpose: .initialization))
            list[i] = body.child(body.root, i)
        }
        finishBody()
    }

    func makeTopLevel(_ top: SwlTopLevel) {
        for item in file.resolved.statements {
            if case .decl(let d) = item.item {
                if let d = d.as(VariableDeclSyntax.self), sema.isMain(file) { top.list += make(topLevel: d) }
                continue
            }
            let count = scopes.count
            top.list += make(item: item)
            for entry in scopes[count...] { top.variables.append((entry.name, entry.decl, top.list.isEmpty ? 0 : Int(body[top.list.last!].end), top.list.count - 1)) }
        }
        if top.list.isEmpty { return }
        body.root = body.add(.brace, SwlRange(Int(body[top.list[0]].start), Int(body[top.list.last!].end)), top.list)
    }

    /// A local function or type, once what is around it has its types.
    private func checkLocal(_ id: Int32) {
        checkedLocals.insert(id)
        let d = sema.decls[Int(body[id].decl)]
        let scopes = snapshots[id]?.entries ?? [], outer = context.memberTable
        for entry in scopes where entry.decl.kind.isType && entry.decl.isLocal { context.memberTable[entry.decl.name] = [entry.decl] }
        defer { context.memberTable = outer }
        func take(_ c: SwlExprChecker?, _ d: SwlDecl) {
            guard let c else { return }
            hasErrors = hasErrors || c.hasErrors
            totalWork += c.totalWork
            mostWork = max(mostWork, c.mostWork)
            body.nested.append(c.body)
            localBodies[id, default: []].append(c)
            localValues[d.id] = nil
            if c.isObservedValue, c.body.root >= 0 { observedThrows[d.id] = c.thrown(c.body.root, isTried: false) }
            // What it could see isn't asked for again.
            c.scopes = []; c.later = []; c.snapshots = [:]; c.snapshotBase = []; c.localBlocks = []
            // A property's value has nothing from around the type.
            if !d.kind.isStorage || !d.isInTypeContext { locals.append((d, c, localHome[id] ?? -1)) }
        }
        var stack = [d]
        let isInPattern = d.modifiers.contains(.inPattern)
        while let d = stack.popLast() {
            sema.check(d)
            sema.checkRules(d)
            if d.kind == .function || d.kind == .initializer || d.kind == .enumElement || d.kind == .subscript {
                for i in sema.params(of: d).indices {
                    // What catches its errors matters inside a pattern (`checkThrownTypes`).
                    guard let value = sema.checkDefaultArgument(of: d, i, scopes.map { ($0.name, $0.decl) }, isInPattern: isInPattern, { if isInPattern { localBodies[id, default: []].append($0) } }) else { continue }
                    body.nested.append(value)
                    hasErrors = hasErrors || value.hasErrors
                }
            }
            if d.kind.isStorage {
                if d.kind == .variable, sema.siblings(of: d).first === d { take(localValue(of: d, id), d) }
                for a in d.accessors { take(localBody(of: a, id), a) }
            } else if d.kind == .enum, let values = sema.checkRawValues(of: d) {
                body.nested.append(values)
                hasErrors = hasErrors || values.hasErrors
            } else { take(localBody(of: d, id), d) }
            stack += d.members.reversed()
        }
        sema.localHomes[d.id] = nil
        snapshots[id] = nil
    }
    /// The body of a local function, or of one in a local type or variable. Checked once.
    func localBody(of d: SwlDecl, _ id: Int32) -> SwlExprChecker? {
        if let done = localValues[d.id] { return done }
        guard let statements = sema.statements(of: d) else { return nil }
        let scopes = snapshots[id]?.entries ?? [], later = laterVariables(id) + self.later
        let c = SwlExprChecker(sema, d, file)
        c.scopes = scopes.map { ($0.name, $0.decl, -1) }
        c.later = later.map { ($0.name, $0.decl, -1) }
        c.isInPattern = sema.decls[Int(body[id].decl)].modifiers.contains(.inPattern)
        if !d.isInTypeContext { (c.selfDecl, c.selves) = (selfDecl, selves(at: id)) }
        c.checkFunction(statements)
        localValues[d.id] = c
        return c
    }

    /// The initial value of a local variable that is lazy or has observers, or of a local
    /// type's property, with what is around it. Checked once: for the variable's type, if it
    /// says none, or when its turn comes.
    func localValue(of d: SwlDecl, _ id: Int32) -> SwlExprChecker? {
        if let done = localValues[d.id] { return done }
        guard let value = d.binding, sema.hasInitialValue(d) else { return nil }
        let scopes = snapshots[id]?.entries ?? [], outer = context.memberTable
        for entry in scopes where entry.decl.kind.isType && entry.decl.isLocal { context.memberTable[entry.decl.name] = [entry.decl] }
        defer { context.memberTable = outer }
        let c = SwlExprChecker(sema, d, file)
        c.scopes = scopes.filter { $0.decl.kind != .variable || !d.isInTypeContext }.map { ($0.name, $0.decl, -1) }
        c.isInPattern = sema.decls[Int(body[id].decl)].modifiers.contains(.inPattern)
        if !d.isInTypeContext {
            (c.selfDecl, c.selves) = (selfDecl, selves(at: id))
            if isNested {
                // In a closure whose types aren't final.
                for entry in scopes {
                    guard let type = localTypes[entry.decl.id] else { continue }
                    let known = simplify(type)
                    c.givenTypes[entry.decl.id] = types.flags(known).contains(.hasVariable) ? .error : known
                }
            }
        }
        c.isObservedValue = !d.isInTypeContext && !d.modifiers.contains(.lazy)
        c.checkBinding(value, sema.siblings(of: d), isInside: !d.isInTypeContext)
        if !isNested, d.modifiers.contains(.lazy), types.kind(d.type) == .function, !functionFlags(d.type).contains(.escaping) {
            sema.report("the 'get' accessor cannot return a nonescapable result", d, id: "suppressed")
        }
        if !isNested { localValues[d.id] = c }
        return c
    }
    /// In a closure that is being solved: the type of such a variable, for the statements
    /// after it. All of it is looked at again when the closure's types are final.
    private func typeLocal(_ id: Int32) {
        let d = sema.decls[Int(body[id].decl)]
        guard d.kind == .variable, d.typeSyntax == nil, d.typeState == .none else { return }
        let before = sema.diagnostics.count
        guard let c = localValue(of: d, id) else { return }
        totalWork += c.totalWork
        let type = d.type
        d.type = .none
        d.typeState = .none
        if c.hasErrors || type.isNone || type.isError {
            if failure == nil, sema.diagnostics.count > before { failure = (id, sema.diagnostics[before].message) }
            failed = true
        } else { setLocal(d, type) }
        sema.withdraw(after: before)
    }

    // MARK: Statements

    /// The type of a checked expression's value.
    private func currentType(_ id: Int32) -> SwlType {
        if !isNested { return rvalues(body[id].type) }
        guard let t = typed.last(where: { $0.node == id })?.type else { return .error }
        return rvalues(simplify(t))
    }

    func check(_ id: Int32) {
        if isNested, failed { return }
        let node = body[id]
        let children = body.children(id)
        switch node.kind {
        case .brace: for c in children { check(c) }
        case .ifStmt:
            // And every `else if`.
            var at = id
            while body[at].kind == .ifStmt {
                let children = body.children(at), n = Int(body[at].value)
                for c in children.prefix(n) { check(condition: c) }
                check(children[n])
                if isNested, failed { return }
                at = children[n + 1]
            }
            check(at)
        case .guardStmt, .whileStmt:
            let n = Int(node.value)
            for c in children.prefix(n) { check(condition: c) }
            for c in children.dropFirst(n) { check(c) }
        case .repeatStmt: check(children[0]); check(condition: children[1])
        case .forStmt:
            run(SwlGoal(node: children[1], purpose: .sequence, pattern: children[0], loop: id))
            if body[children[2]].kind != .none { check(condition: children[2]) }
            check(children[3])
        case .switchStmt: checkSwitch(id, children)
        case .caseClause:
            for item in children.prefix(Int(node.value)) where body[body.child(item, 1)].kind != .none { check(condition: body.child(item, 1)) }
            check(children.last!)
        case .doStmt:
            let explicit = node.flags.contains(.explicit) ? node.thrown : .none
            if children.count > 1 { caught.append(explicit) }
            check(children[0])
            if children.count > 1 { caught.removeLast() }
            if isNested, failed { return }
            var type = explicit
            if type.isNone { type = children.count == 1 || isNested ? types.anyError : thrown(in: children[0]) }
            if type.isNone {
                // Nothing throws. A clause that takes everything has its `error` all the same.
                let takesAll = children.dropFirst().contains { clause in
                    body.children(clause).prefix(Int(body[clause].value)).contains { item in
                        body[body.child(item, 1)].kind == .none && body[body[item].first].kind != .isPattern && isIrrefutable(body[item].first)
                    }
                }
                type = takesAll ? types.anyError : types.never
            }
            if !isNested { body[id].type = type }
            // The clauses of a `do` in which nothing throws are checked all the same.
            if type == types.never, explicit.isNone { type = types.anyError }
            for clause in children.dropFirst() {
                for item in body.children(clause).prefix(Int(body[clause].value)) { match(body.child(item, 0), type) }
                check(clause)
            }
        case .bindingDecl:
            let pattern = children[0]
            let written = body[pattern].kind == .typedPattern ? body[pattern].thrown : .none
            if body[children[1]].kind == .none {
                if written.isNone { fail(pattern, "type annotation missing in pattern"); poison(pattern) } else { match(pattern, written) }
                return
            }
            run(SwlGoal(node: children[1], wanted: written, purpose: .initialization, pattern: pattern))
        case .returnStmt: checkReturn(id, children)
        case .throwStmt:
            guard let value = children.first else { return }
            run(SwlGoal(node: value, wanted: thrownHere(), purpose: .thrown))
        case .yieldStmt:
            guard context.kind == .accessor, let storage = context.storage else { fail(id, "'yield' can only be used in an accessor"); return }
            let type = sema.valueType(of: storage)
            let isRead = context.accessorKind == .read || context.accessorKind == .yieldingBorrow
            for c in children { run(SwlGoal(node: c, wanted: isRead ? type : inout_(type), purpose: .returned)) }
        case .thenStmt:
            guard let value = children.first else { return }
            if !branchType.isNone { run(SwlGoal(node: value, wanted: branchType, purpose: .branch)) }
            else {
                run(SwlGoal(node: value, purpose: .branch, whole: branchWhole))
                if !failed { branchTypes.append((currentType(value), SwlLoc(node: value, part: .branch, index: Int32(branchTypes.count)))) }
            }
        case .localDecl: if isNested { typeLocal(id); pendingLocals.append(id) } else if !laterVariables(id).isEmpty { lateLocals.append(id) } else { checkLocal(id) }
        case .deferStmt: check(children[0])
        case .discardStmt: if let c = children.first { run(SwlGoal(node: c, purpose: .subject)) }
        case .breakStmt, .continueStmt, .fallthroughStmt, .availableCondition, .none, .error: break
        default: run(SwlGoal(node: id))
        }
    }

    private func check(condition id: Int32) {
        switch body[id].kind {
        case .bindingCondition:
            let pattern = body.child(id, 0), value = body.child(id, 1)
            run(SwlGoal(node: value, purpose: .initialization, pattern: pattern, isOptional: body[id].flags.contains(.explicit)))
        case .availableCondition, .none: break
        default: run(SwlGoal(node: id, wanted: boolType, purpose: .condition))
        }
    }

    /// A pattern alone, against a value whose type is known.
    private func match(_ pattern: Int32, _ type: SwlType) {
        if isNested {
            if hasVariables(type) { failed = true; return }
            bind(pattern: pattern, type)
            targets.append(SwlGoal(node: -1, wanted: type, pattern: pattern))
        } else {
            targets.removeAll()
            finish(pattern: pattern, type)
            runMatches()
        }
    }
    func runMatches() {
        let list = pendingMatches
        pendingMatches = []
        for t in list { run(t) }
    }
    /// Its variables have no type that is worth another message.
    func poison(_ pattern: Int32) {
        body[pattern].type = .error
        if body[pattern].kind == .namedPattern { settle(sema.decls[Int(body[pattern].decl)], .error) }
        for c in body.children(pattern) { poison(c) }
    }

    private func checkSwitch(_ id: Int32, _ children: [Int32]) {
        let isFine = run(SwlGoal(node: children[0], purpose: .subject))
        if isNested, failed { return }
        let type = isFine ? currentType(children[0]) : .error
        for clause in children.dropFirst() {
            for item in body.children(clause).prefix(Int(body[clause].value)) {
                let pattern = body.child(item, 0)
                if type.isError { poison(pattern) } else { match(pattern, type) }
                if isNested, failed { return }
            }
            check(clause)
        }
        if !isNested, isFine { finish(switch: id) } else if isNested { pendingSwitches.append(id) }
    }

    /// What is only known when the patterns have their types.
    private func finish(switch id: Int32) {
        for f in fallsInto where f.node == id {
            let from = localTypes[f.from.id] ?? f.from.type, to = localTypes[f.to.id] ?? f.to.type
            if from != to, !from.isError, !to.isError {
                fail(SwlRange(Int(f.from.offset), Int(f.from.offset)), "pattern variable bound to type '\(sema.shown(from))', fallthrough case bound to type '\(sema.shown(to))'")
            }
        }
        checkExhaustive(id)
    }

    private func checkReturn(_ id: Int32, _ children: [Int32]) {
        if closure >= 0, isNested {
            // `return` gives a `()`, which can be an `Any` or be in an optional.
            let value = children.first ?? body.add(.tuple, SwlRange(Int(body[id].start), Int(body[id].start)), [], .implicit)
            if children.isEmpty { body.setChildren(id, [value]) }
            run(SwlGoal(node: value, wanted: resultType, purpose: .closureResult))
            return
        }
        guard let value = children.first else {
            if resultType != .void, !resultType.isError { fail(id, "non-void function should return a value") }
            return
        }
        if context.kind == .initializer {
            guard body[value].kind == .nilLiteral, context.modifiers.contains(.failable) else { fail(id, "'nil' is the only return value permitted in an initializer"); return }
            body[id].kind = .failStmt
            body.setChildren(id, [])
            return
        }
        if !opaqueResult.isNone {
            guard run(SwlGoal(node: value, wanted: resultType, purpose: .returned)), body[value].kind == .underlyingToOpaque else { return }
            let type = self.type(body[value].first)
            if types.contains(type, { self.types.kind($0) == .dynamicSelf }) { fail(value, "function with opaque return type cannot return the covariant 'Self' type of a class"); return }
            // `return f()` in `f` says nothing about what it gives.
            if type == resultType {
                // It has that type already.
                body.setChildren(id, [body[value].first])
                return
            }
            var own: [Int32] = []
            _ = types.contains(resultType) { if self.types.kind($0) == .opaque, self.isOwn(opaque: $0) { own.append(self.types.payload($0)) }; return false }
            if types.contains(type, { self.types.kind($0) == .opaque && own.contains(self.types.payload($0)) }) {
                fail(value, "the opaque return type was inferred as '\(sema.shown(type))', which defines the opaque type in terms of itself")
                return
            }
            if !underlying.isNone, underlying != type {
                let owner = context.kind == .accessor ? context.parent ?? context : context
                fail(value, "'\(sema.fullName(context.storage ?? owner))' declares an opaque return type, but the return statements in its body do not have matching underlying types")
            }
            underlying = type
            return
        }
        run(SwlGoal(node: value, wanted: resultType, purpose: .returned))
    }

    /// What a `throw` here has to give.
    private func thrownHere() -> SwlType {
        for type in caught.reversed() { return type.isNone ? types.anyError : type }
        if closure >= 0 {
            guard let type = closureInfo[closure] else { return types.anyError }
            let t = SwlType(id: types.operand(type, 1))
            return t.isNone ? types.anyError : simplify(t)
        }
        guard context.kind.isFunction else { return types.anyError }
        let type = sema.thrownType(of: context)
        return type.isNone ? types.anyError : type
    }

    // MARK: What a target requires

    /// Its constraints. Upstream looks at none before it has them all; the sets of
    /// conversions that ours looked at again meanwhile come after the others.
    func generate(_ t: inout SwlGoal) {
        let outer = lookedEarly
        lookedEarly = []
        t.closure = closure
        makeConstraints(&t)
        for id in lookedEarly ?? [] where listNext[Int(id) + 1] >= 0 { lift(id); place(id, before: 0) }
        lookedEarly = outer
    }
    private func makeConstraints(_ t: inout SwlGoal) {
        let loc = SwlLoc(node: t.node, part: .contextual)
        if t.isOptional {
            // `if let x: T = e`
            let inner = body[t.pattern].first
            let written = body[inner].kind == .typedPattern ? body[inner].thrown : .none
            let v = generate(t.node)
            let payload = written.isNone ? body[inner].kind == .tuplePattern ? open(inner) : fresh(SwlLoc(node: t.pattern, part: .optionalPayload), .noescape) : openUnbounds(in: written, loc)
            t.wanted = optional(payload)
            unwrapEarly(t.node, v, t.wanted, loc)
            require(.conversion, v, t.wanted, loc)
            return
        }
        switch t.purpose {
        case .sequence:
            let v = generate(t.node)
            if failed || v.isError { failed = true; return }
            let s = fresh(SwlLoc(node: t.node, part: .sequence), [.subtype, .noescape])
            require(.equal, s, v, loc)
            let written = body[t.pattern].kind == .typedPattern ? body[t.pattern].thrown : .none
            let element = !written.isNone ? written : body[t.pattern].kind == .enumPattern ? open(t.pattern) : fresh(SwlLoc(node: t.pattern, part: .pattern), .noescape)
            add(SwlConstraint(kind: .forEach, a: s, b: element, loc: SwlLoc(node: t.node, part: .sequence)), active: true)
        default:
            if t.wanted.isError { failed = true; isReported = true; return }
            if t.purpose == .returned || t.purpose == .initialization, !t.wanted.isNone, types.contains(t.wanted, { self.types.kind($0) == .opaque && self.isOwn(opaque: $0, pattern: t.pattern) }) {
                // `() -> some P` from a closure by itself: its body would have to give a `some P`.
                if body[t.node].kind == .closure, types.kind(t.wanted) == .function, body.closures[Int(body[t.node].value)].resultType.isNone {
                    fail(body[t.node].first >= 0 ? body[t.node].first : t.node, "a closure without a result type cannot be returned as '\(sema.shown(t.wanted))'")
                    failed = true
                    isReported = true
                    return
                }
                // swiftc sees through a closure's own variables: with `let w: some P = 1` in one,
                // `w` is an `Int`, and `w.f()` the `f` of `Int`.
                if t.pattern >= 0, types.contains(t.wanted, { self.types.kind($0) == .opaque && self.home[self.types.payload($0)] ?? -1 >= 0 }) {
                    fail(t.pattern, "a 'some' type for a variable in a closure is not supported")
                    failed = true
                    isReported = true
                    return
                }
                t.opaque = t.wanted
                t.wanted = openOpaques(in: t.wanted, loc, pattern: t.pattern)
            }
            if !t.wanted.isNone { t.wanted = t.opensParameters ? openParameters(in: t.wanted, loc) : openUnbounds(in: t.wanted, loc) }
            // Of a closure whose result isn't written, and of a branch, upstream knows a variable
            // here, whatever its type is by now: `[]` is not at once the array that is wanted.
            let outer = isWantedOpen
            isWantedOpen = t.purpose == .branch || t.purpose == .closureResult && closure >= 0 && body.closures[Int(closure)].resultType.isNone
            let v = generate(t.node, t.wanted)
            isWantedOpen = outer
            if failed { return }
            if v.isError { failed = true; return }
            // `_ a: @autoclosure () -> T = { ... }`: swiftc takes the parameter's own function
            // for the closure's, so `T` is what the closure gives, and the closure itself.
            if t.isAutoclosure, body[t.node].kind == .closure, body.closures[Int(body[t.node].value)].resultType.isNone, let made = closureInfo[body[t.node].value] {
                require(.bind, result(made), t.wanted, loc)
                if failed { return }
            }
            if !t.wanted.isNone {
                unwrapEarly(t.node, v, t.wanted, loc)
                require(.conversion, v, t.wanted, loc)
            }
            // `let (a, b) = c ? x : y`: each branch can lose its labels, not the result; and
            // a generic result needn't have them.
            else if t.purpose == .initialization, t.pattern >= 0, body[t.pattern].kind == .tuplePattern { require(.conversion, v, open(t.pattern), loc) }
            // `if case let x? = e` needs an Optional, and makes one of what isn't.
            else if t.purpose == .initialization, t.pattern >= 0, body[t.pattern].kind == .somePattern {
                let type = open(t.pattern)
                var at = t.pattern
                while body[at].kind == .somePattern { at = body[at].first }
                if body[at].kind == .namedPattern || body[at].kind == .anyPattern { t.wanted = type }
                require(.conversion, v, type, loc)
            }
            // `if case E.a = .b`
            else if t.purpose == .initialization, t.pattern >= 0, body[t.pattern].kind == .enumPattern, !body[t.pattern].thrown.isNone, isVariable(resolved(v)) {
                require(.conversion, v, open(t.pattern), loc)
            }
            // `if case 1 = .max`: the pattern can say what the value is, but only when nothing
            // else does. In `if case x = 0` the value is an `Int`, whatever `x` is.
            else if t.purpose == .initialization, t.pattern >= 0, body[t.pattern].kind == .exprPattern, solvesPattern, hasVariables(simplify(v)) {
                let match = comparison(in: t.pattern)
                if body[body.child(match, 2)].kind != .matchVariable || body[body.child(match, 1)].kind == .nilLiteral { return }
                let type = fresh(SwlLoc(node: t.pattern, part: .pattern), .noescape)
                require(.conversion, v, type, loc)
                hasPatternBody = true
                add(SwlConstraint(kind: .patternBody, a: type, b: .none, loc: SwlLoc(node: match), extra: t.pattern))
            }
        }
    }
    /// `let r: Int?? = c?.p` and `= try? f()`: what the chain gives is an `Int`, not an `Int?`
    /// that is `nil` in another place. Upstream looks for something to repair as soon as it
    /// adds the constraint, except inside a closure, and binds the type while it looks
    /// (repairViaOptionalUnwrap). Which `nil` comes out depends on it.
    private func unwrapEarly(_ node: Int32, _ from: SwlType, _ wanted: SwlType, _ loc: SwlLoc) {
        if isNested || failed { return }
        let kind = body[node].kind
        guard kind == .optionalEvaluation || kind == .optionalTry, var inner = object(resolved(from)), object(resolved(wanted)) != nil else { return }
        let given = resolved(part(body[node].first))
        if var next = object(given) {
            // `oc?.map { 1 }`: what the closure gives.
            if kind == .optionalTry { return }
            while true { inner = resolved(next); guard let more = object(inner) else { break }; next = more }
        } else if kind == .optionalEvaluation, isVariableOrMember(given), body[body[node].first].kind != .unresolvedChain { return }
        var to = resolved(wanted)
        while let next = object(to) { to = resolved(next) }
        guard isVariable(resolved(inner)), kind == .optionalTry || !isVariable(to) else { return }
        require(.bind, resolved(inner), to, loc)
        unwrapped = node
    }
    private func open(_ pattern: Int32) -> SwlType {
        if body[pattern].kind == .somePattern { return optional(open(body[pattern].first)) }
        guard body[pattern].kind == .tuplePattern else {
            let v = fresh(SwlLoc(node: pattern, part: .pattern), .noescape)
            let loc = SwlLoc(node: pattern, part: .contextual)
            if body[pattern].kind == .enumPattern, !body[pattern].thrown.isNone { require(.conversion, openUnbounds(in: body[pattern].thrown, loc), v, loc) }
            return v
        }
        return types.tuple(body.children(pattern).map { (open($0), body[$0].label) })
    }

    /// The type that a target's pattern is matched with, once it is solved.
    func patternType(_ t: SwlGoal, _ type: SwlType) -> SwlType {
        switch t.purpose {
        case .sequence: return shape(t.pattern, elementType(type))
        default:
            if !t.opaque.isNone { return t.opaque }
            // `if case let x? = 1` is an error: only an Optional becomes one more.
            let isWrapped = t.purpose == .initialization && !t.isOptional && t.pattern >= 0 && body[t.pattern].kind == .somePattern && object(rvalues(type)) == nil
            if !t.wanted.isNone, !isWrapped { return simplify(t.wanted) }
            return shape(t.pattern, rvalues(type))
        }
    }
    /// A tuple pattern's own labels, `(a, b)`, are what its type has.
    func shape(_ pattern: Int32, _ type: SwlType) -> SwlType {
        // `weak var a = b` is a `B?`.
        if body[pattern].kind == .namedPattern, sema.decls[Int(body[pattern].decl)].modifiers.contains(.weak), object(type) == nil, !type.isError { return optional(type) }
        if body[pattern].kind == .somePattern, let inner = object(type) {
            let new = shape(body[pattern].first, inner)
            return new == inner ? type : optional(new)
        }
        guard body[pattern].kind == .tuplePattern, types.kind(type) == .tuple else { return type }
        let parts = body.children(pattern), elements = types.tupleElements(type)
        guard parts.count == elements.count else { return type }
        return types.tuple(zip(parts, elements).map { (shape($0, $1.type), body[$0].label) })
    }
    /// `for (b: x, a: y) in s` over `(a: Int, b: Int)`, or `if case (b: let x, a: let y)? = v`,
    /// binds by the labels, in another order, which the tree has no node for.
    func checkLabels(_ pattern: Int32, _ type: SwlType) {
        var list = [(pattern, type)]
        while let (at, type) = list.popLast() {
            switch body[at].kind {
            case .typedPattern: list.append((body[at].first, type))
            case .somePattern: if let inner = object(type) { list.append((body[at].first, inner)) }
            case .tuplePattern:
                guard types.kind(type) == .tuple else { continue }
                let parts = body.children(at), elements = types.tupleElements(type)
                guard parts.count == elements.count else { continue }
                for (p, e) in zip(parts, elements) {
                    if !body[p].label.isEmpty, !e.label.isEmpty, body[p].label != e.label {
                        let isOther = elements.contains { $0.label == body[p].label }
                        fail(at, isOther ? "a tuple pattern with its labels in another order is not supported" : "pattern cannot match values of type '\(sema.shown(type))'")
                        return
                    }
                    list.append((p, e.type))
                }
            default: break
            }
        }
    }
    func elementType(_ sequence: SwlType) -> SwlType {
        guard let proto = proto("Sequence"), let element = sema.associatedType(types.name("Element"), in: proto) else { return .error }
        let t = rvalues(sequence)
        return reduce(sema.memberType(element, of: types.kind(t) == .dynamicSelf ? types.typeOperand(t, 0) : t))
    }

    /// Which `makeIterator` and `next` a loop calls.
    func finish(loop id: Int32, _ type: SwlType) {
        guard let sequence = proto("Sequence"), let iterator = proto("IteratorProtocol"), let assoc = sema.associatedType(types.name("Iterator"), in: sequence) else { return }
        var loop = SwlLoop()
        let me = types.kind(type) == .dynamicSelf ? types.typeOperand(type, 0) : type
        loop.element = elementType(type)
        loop.iterator = reduce(sema.memberType(assoc, of: me))
        if isUnavailable(me, sequence) { fail(body.child(id, 1), "for-in loop requires '\(sema.shown(me))' to conform to 'Sequence', which is unavailable") }
        (loop.makeIterator, loop.makeSubs) = witness("makeIterator", of: me, sequence)
        (loop.next, loop.nextSubs) = witness("next", of: loop.iterator, iterator)
        body.loops[Int(body[id].value)] = loop
    }
    /// A requirement as a type meets it, with generic arguments.
    func witness(_ name: String, of type: SwlType, _ proto: SwlDecl) -> (SwlDecl?, SwlType) {
        guard let requirement = proto.memberTable[types.name(name)]?.first(where: { $0.kind == .function && $0.parent === proto }) else { return (nil, .none) }
        guard !types.isTypeParameter(type), let ref = sema.conformance(of: type, to: proto), let found = sema.witness(for: requirement, in: ref) else { return (requirement, types.make(.pack, 0, [type.id])) }
        let args = found.nominalParent?.kind == .protocol ? [type] : sema.contextSubstitution(of: found.parent!, for: type).args
        return (found, args.isEmpty ? .none : types.make(.pack, 0, args.map(\.id)))
    }

    // MARK: Bodies inside expressions

    /// Checks the statements of a closure, a string's interpolation, or the branches of an
    /// `if` expression, when nothing else can say more about their types.
    func solveBody(_ c: SwlConstraint) {
        let outer = (isNested, closure, resultType, caught, branchType, branchTypes, branchWhole)
        isNested = true
        // Interpolations in interpolations: swiftc gives up at 12 of them.
        let weight = c.kind == .tapBody ? SwlSema.openValue : 1
        sema.openBodies += weight
        defer {
            (isNested, closure, resultType, caught, branchType, branchTypes, branchWhole) = outer
            sema.openBodies -= weight
        }
        if sema.openBodies > SwlSema.maxOpenBodies {
            fail(c.loc.node, "\(c.kind == .tapBody ? "string interpolations" : "closures") are nested too deeply here")
            failed = true
            isReported = true
            return
        }
        switch c.kind {
        case .closureBody:
            let info = body.closures[Int(c.extra)]
            solveCaptures(info)
            if failed { return }
            closure = c.extra
            caught = []
            let type = simplify(c.a)
            setClosureType(c.extra, type)
            resultType = result(type)
            let statements = body.children(info.node)
            for s in statements { check(s); if failed { return } }
        case .tapBody:
            let statements = body.children(c.extra), type = simplify(c.a)
            // What it makes is what the literal's type wants, not always a DefaultStringInterpolation.
            if !hasVariables(type), !type.isNone { body[body[statements[0]].first].type = types.metatype(type) }
            run(SwlGoal(node: statements[0], wanted: type, purpose: .argument))
            for s in statements.dropFirst() { if failed { return }; run(SwlGoal(node: s)) }
        case .patternBody:
            body[body.child(comparison(in: c.extra), 2)].type = simplify(c.a)
            run(SwlGoal(node: body[c.extra].first, wanted: boolType, purpose: .condition))
        case .statementBody:
            // What is thrown in a branch is for the closure to throw, not for a `do` around it.
            if let own = statementClosures[c.extra], own != closure, let info = closureInfo[own] {
                closure = own
                caught = []
                resultType = result(simplify(info))
            }
            let type = simplify(c.a)
            // A type that is known in part helps each branch: `if let x = if b { f() } else { nil }`.
            branchType = isVariableOrMember(type) ? .none : type
            branchWhole = type
            branchTypes = []
            check(body[c.extra].first)
            if failed || !branchType.isNone || hasNoValue(body[c.extra].first) { return }
            if branchTypes.isEmpty { failed = true; return }
            solveNested(SwlGoal(node: c.extra, purpose: .branch), joined: c)
        default: failed = true
        }
    }
    private func solveCaptures(_ closure: SwlClosure) {
        for (decl, value) in closure.captureList {
            run(SwlGoal(node: value, purpose: .initialization))
            if failed { return }
            let type = currentType(value)
            let isWrapped = decl.modifiers.contains(.weak) && object(type) == nil
            setLocal(decl, isWrapped ? optional(type) : type)
            if isWrapped, let i = targets.lastIndex(where: { $0.node == value }) { targets[i].wanted = optional(type) }
        }
    }
    /// A closure that is one expression and has a capture list whose types can be found
    /// now. Those come first; then the expression is one with what is around the closure.
    func selectCaptures() -> Int32? {
        for id in scopeConstraints where states[Int(id)] != .retired && constraints[Int(id)].kind == .closureBody {
            let closure = body.closures[Int(constraints[Int(id)].extra)]
            if closure.captureList.isEmpty || !body[closure.node].flags.contains(.single) || singleValue(closure.node) == nil { continue }
            var stack = closure.captureList.map(\.value), isReady = true
            while isReady, let at = stack.popLast() {
                if body[at].kind == .declRef, body[at].decl >= 0, let type = localTypes[body[at].decl], hasVariables(simplify(type)) { isReady = false }
                if body[at].kind == .closure { stack += body.closures[Int(body[at].value)].captureList.map(\.value) }
                stack += body.children(at)
            }
            if isReady { return id }
        }
        return nil
    }
    func openCaptures(_ c: SwlConstraint) {
        let closure = body.closures[Int(c.extra)]
        let outer = (isNested, caught)
        isNested = true
        caught = []
        sema.openBodies += 1
        defer { (isNested, caught) = outer; sema.openBodies -= 1 }
        if sema.openBodies > SwlSema.maxOpenBodies {
            fail(c.loc.node, "closures are nested too deeply here")
            failed = true
            isReported = true
            return
        }
        solveCaptures(closure)
        if !failed, let value = singleValue(closure.node) { generate(value, of: c.extra, simplify(c.a)) }
    }
    /// Whether a statement has a `return` with a value in it.
    func returnsValue(_ id: Int32) -> Bool {
        switch body[id].kind {
        case .failStmt: return true
        case .returnStmt: return body[id].first >= 0 && !isNothing(body[id].first)
        case .closure, .localDecl: return false
        default: return body[id].kind.isStatement && body.children(id).contains { returnsValue($0) }
        }
    }
    /// The `()` of a `return` that has no value.
    func isNothing(_ id: Int32) -> Bool { body[id].kind == .tuple && body[id].first < 0 && body[id].flags.contains(.implicit) }
    /// What had to wait for the end of the expression around it.
    func runPending() {
        while !pendingLocals.isEmpty || !pendingSwitches.isEmpty {
            let locals = pendingLocals.filter { !laterVariables($0).isEmpty ? { lateLocals.append($0); return false }($0) : true }, switches = pendingSwitches
            pendingLocals = []
            pendingSwitches = []
            var seen: Set<Int32> = []
            for id in locals where seen.insert(id).inserted { checkLocal(id) }
            for id in switches where seen.insert(id).inserted { finish(switch: id) }
        }
    }

    // MARK: Messages

    func diagnoseAmbiguity(_ t: SwlGoal, _ solutions: [SwlSolution]) {
        for (i, o) in solutions[0].overloads.enumerated() where i < solutions[1].overloads.count {
            guard let other = solutions[1].overloads.first(where: { $0.loc == o.loc }), other.choice.decl != o.choice.decl, o.choice.kind == .decl, o.choice.decl >= 0 else { continue }
            fail(o.loc.node, "ambiguous use of '\(sema.fullName(sema.decls[Int(o.choice.decl)]))'")
            return
        }
        fail(t.node, "type of expression is ambiguous without a type annotation")
    }

    /// Finds the smallest part of an expression that is wrong by itself: with a few times
    /// the work that it took to find out that something is, all parts together.
    func diagnose(_ t: SwlGoal) {
        if let failure { fail(failure.node, failure.message); self.failure = nil; return }
        let limit = sema.workLimit
        var left = min(work * 4 + 20_000, limit)
        defer { sema.workLimit = limit }
        var list: [Int32] = []
        var stack = [t.node]
        while let id = stack.popLast() {
            // A string's interpolations are solved with the string, but the values in them can
            // be looked at by themselves.
            if body[id].kind == .tap {
                for call in body.children(id).dropFirst() where body[call].kind == .call { stack += body.children(call).dropFirst() }
                continue
            }
            list.append(id)
            if body[id].kind != .closure, body[id].kind != .ifExpr, body[id].kind != .switchExpr { stack += body.children(id) }
        }
        let kept = body.nodes
        var known: [Int32: SwlType] = [:]
        for id in list.reversed() {
            if body[id].kind == .superRef || body[id].kind == .matchVariable { continue }
            reset()
            sema.workLimit = left
            allowsFree = true
            let type = generate(id)
            var solutions: [SwlSolution] = []
            if !failed { solve(&solutions, mark()) }
            allowsFree = false
            left -= work
            totalWork += work
            if isReported { return }
            if solutions.isEmpty, !isTooComplex { explain(id, known); body.nodes = kept; return }
            if let s = solutions.first {
                commit(s)
                let type = simplify(type)
                known[id] = types.transform(type) { self.types.kind($0) == .variable ? .error : nil }
            }
            if left <= 0 { break }
        }
        body.nodes = kept
        if explain(target: t, known[t.node]) { return }
        let written = t.opaque.isNone ? t.wanted : t.opaque
        if !t.opaque.isNone, types.kind(written) == .opaque, let type = known[t.node].map({ rvalue($0) }), !type.isError {
            let owner = sema.decls[Int(types.payload(written))], index = Int(types.operand(written, 0))
            if index < owner.opaqueConstraints.count, types.kind(owner.opaqueConstraints[index]) == .existential {
                fail(t.node, "return type of '\(sema.fullName(owner))' requires that '\(sema.shown(type))' conform to '\(sema.shown(owner.opaqueConstraints[index]))'")
                return
            }
        }
        // Right by itself, but `unwrapEarly` says what it has to be made from.
        if !t.isOptional, body[t.node].kind == .optionalEvaluation, object(t.wanted) != nil, let type = known[t.node], type == t.wanted || types.flags(type).contains(.hasError) {
            fail(t.node, "'\(sema.shown(withoutOptionals(t.wanted)))' is not what this optional chain gives, without '?'")
            return
        }
        if takesPack(t.node) { fail(t.node, SwlExprChecker.noPacks); return }
        if !t.wanted.isNone, let type = known[t.node] {
            fail(t.node, t.isOptional ? "initializer for conditional binding must have Optional type, not '\(sema.shown(type))'"
                 : "cannot convert value of type '\(sema.shown(rvalue(type)))' to \(what(t.purpose)) type '\(sema.shown(written))'")
        } else if t.purpose == .sequence, let type = known[t.node] { fail(t.node, "for-in loop requires '\(sema.shown(rvalue(type)))' to conform to 'Sequence'") }
        else if t.pattern >= 0, let type = known[t.node], !types.flags(type).contains(.hasError) { fail(t.node, "pattern cannot match values of type '\(sema.shown(rvalue(type)))'") }
        else { fail(t.node, "failed to produce a type for this expression") }
    }
    /// Whether a function with a parameter pack is named, but not called.
    private func takesPack(_ id: Int32) -> Bool {
        var at = id
        while body[at].kind == .paren { at = body[at].first }
        guard body[at].decl >= 0 else { return false }
        let all = body[at].kind == .unresolvedName ? body.alternatives[Int(body[at].decl)] : body[at].kind == .declRef ? [sema.decls[Int(body[at].decl)]] : []
        return all.contains { sema.genericParams(of: $0).contains { $0.modifiers.contains(.pack) } }
    }
    func what(_ p: SwlGoal.Purpose) -> String {
        switch p {
        case .initialization: return "specified"
        case .returned: return "return"
        case .closureResult: return "closure result"
        case .condition: return "condition"
        case .thrown: return "thrown error"
        case .argument: return "default argument"
        default: return "expected"
        }
    }
}
