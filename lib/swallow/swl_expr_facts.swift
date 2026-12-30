// The typed tree as text, a line for each node, for comparing with swiftc:
// tools/swallow/oracle/expressions.py makes the same lines from its output.
//
//   <file>:<start>-<end>\t<kind>\t<type> | <what it refers to>
//
// The end is where the last token starts. Patterns are at the start of their statement.

extension SwlSema {
    /// The facts of every body of a module: functions, initial values, default
    /// arguments, and the statements of its files.
    public func expressionFacts(of module: SwlDecl, _ emit: (String) -> Void, body done: (SwlDecl, SwlBody) -> Void = { _, _ in }) {
        checkBodies(of: module, emit, isDumped: true, done)
    }

    /// Checks every body of a module. What is wrong is in `diagnostics`.
    public func checkBodies(of module: SwlDecl, body done: (SwlDecl, SwlBody) -> Void = { _, _ in }) {
        checkBodies(of: module, { _ in }, isDumped: false, done)
    }

    private func checkBodies(of module: SwlDecl, _ emit: (String) -> Void, isDumped: Bool, _ done: (SwlDecl, SwlBody) -> Void) {
        var count = SwlBodyCount()
        func one(_ d: SwlDecl, _ body: SwlBody?) {
            guard let body else { return }
            count.add(body, self)
            // A dump doesn't have a subscript's.
            if isDumped, d.kind != .subscript { facts(of: body, emit) }
            done(d, body)
        }
        var stack = Array(module.members.reversed())
        while let d = stack.popLast() {
            if d.modifiers.contains(.implicit) { continue }
            switch d.kind {
            case .function, .initializer, .deinitializer: one(d, checkBody(of: d))
            case .variable:
                if siblings(of: d).first === d {
                    if hasInitialValue(d) { one(d, checkInitializer(of: d)) } else if isDumped { patternFacts(of: d, emit) }
                }
            case .enum: one(d, checkRawValues(of: d))
            default: break
            }
            for a in d.accessors { one(a, checkBody(of: a)) }
            if d.kind == .function || d.kind == .initializer || d.kind == .enumElement || d.kind == .subscript {
                for i in params(of: d).indices { one(d, checkDefaultArgument(of: d, i)) }
            }
            stack += d.members.reversed()
        }
        for file in front.modules.first(where: { $0.name == types.text(module.name) })?.files ?? [] { one(module, checkTopLevel(file, in: module)) }
        reportUnchecked(in: module, count)
    }

    /// Where a body has an opened type that no `openedValue` in it opens, if it does. The facts
    /// write it as the existential, so they can't tell.
    public func strayOpened(in body: SwlBody) -> Int32? {
        func collect(_ type: SwlType, _ into: inout Set<SwlType>) {
            if type.isNone { return }
            _ = types.contains(type) { if types.kind($0) == .opened { into.insert($0) }; return false }
        }
        var bodies = [body]
        while let body = bodies.popLast() {
            var known: Set<SwlType> = []
            var used: [(type: SwlType, at: Int32)] = []
            var stack = body.root < 0 ? [] : [body.root]
            while let id = stack.popLast() {
                let n = body[id]
                var own: Set<SwlType> = []
                if n.kind == .openedValue { collect(n.type, &known) } else { collect(n.type, &own); collect(n.subs, &own) }
                used += own.map { ($0, n.start) }
                stack += body.children(id)
                if n.kind == .closure || n.kind == .autoclosure, n.value >= 0 { stack += body.closures[Int(n.value)].captureList.map(\.value) }
            }
            if let first = used.first(where: { !known.contains($0.type) }) { return first.at }
            bodies += body.nested
        }
        return nil
    }

    /// An error for each function and closure in a module's source that isn't in one of the
    /// bodies that were checked: it would be accepted unseen. A program with other errors
    /// has such; there it says nothing.
    public func reportUnchecked(in module: SwlDecl, _ count: SwlBodyCount) {
        if !diagnostics.isEmpty { return }
        for file in front.modules.first(where: { $0.name == types.text(module.name) })?.files ?? [] {
            var stack = [Syntax(file.resolved)]
            while let node = stack.popLast() {
                stack += node.children(viewMode: .sourceAccurate)
                guard SwlBodyCount.isBody(node) else { continue }
                let start = file.offset(of: node.positionAfterSkippingLeadingTrivia)
                if !count.places.contains(SwlBodyCount.place(Int32(file.index), start)) {
                    report("internal error: the body of this was not checked", file: Int32(file.index), SwlRange(start, start), "expr")
                }
            }
        }
    }

    /// `var a: Int { ... }` has no value but a pattern.
    private func patternFacts(of d: SwlDecl, _ emit: (String) -> Void) {
        guard let binding = d.binding, let list = binding.parent, let whole = list.parent?.as(VariableDeclSyntax.self) else { return }
        let file = file(of: d)
        let start = file.path + ":\(file.offset(of: swlStart(whole)))\t"
        for s in siblings(of: d) {
            if d.typeSyntax != nil, s === d, swlWrittenType(binding) != nil { emit(start + "pattern_typed\t" + text(variableType(of: s))) }
            emit(start + "pattern_named\t" + text(variableType(of: s)) + " | " + types.text(s.name))
        }
    }

    private func factKind(_ kind: SwlNodeKind) -> String? {
        switch kind {
        case .integerLiteral: return "integer_literal"
        case .floatLiteral: return "float_literal"
        case .booleanLiteral: return "boolean_literal"
        case .nilLiteral: return "nil_literal"
        case .stringLiteral: return "string_literal"
        case .magicLiteral: return "magic_identifier_literal"
        case .interpolatedString: return "interpolated_string_literal"
        case .tap: return "tap"
        case .declRef, .matchVariable: return "declref"
        case .memberRef: return "member_ref"
        case .subscriptRef: return "subscript"
        case .tupleElement: return "tuple_element"
        case .call: return "call"
        case .binary: return "binary"
        case .prefixUnary: return "prefix_unary"
        case .postfixUnary: return "postfix_unary"
        case .dotSyntaxCall: return "dot_syntax_call"
        case .constructorRefCall: return "constructor_ref_call"
        case .otherConstructorRef: return "other_constructor_ref"
        case .rebindSelf: return "rebind_self_in_constructor"
        case .dotSyntaxBaseIgnored: return "dot_syntax_base_ignored"
        case .superRef: return "super_ref"
        case .typeRef: return "type"
        case .typeValue: return "type_value"
        case .tuple: return "tuple"
        case .array: return "array"
        case .dictionary: return "dictionary"
        case .closure: return "closure"
        case .autoclosure: return "autoclosure"
        case .ternary: return "ternary"
        case .assign: return "assign"
        case .discardAssignment: return "discard_assignment"
        case .tryExpr: return "try"
        case .forceTry: return "force_try"
        case .optionalTry: return "optional_try"
        case .bindOptional: return "bind_optional"
        case .optionalEvaluation: return "optional_evaluation"
        case .forceValue: return "force_value"
        case .coerce: return "coerce"
        case .isCast: return "is_subtype"
        case .enumIsCase: return "enum_is_case"
        case .forcedCast: return "forced_checked_cast"
        case .conditionalCast: return "conditional_checked_cast"
        case .dotSelf: return "dot_self"
        case .dynamicType: return "metatype"
        case .defaultArgument: return "default_argument"
        case .varargs: return "vararg_expansion"
        case .ifExpr, .switchExpr: return "single_value_stmt"
        case .consume: return "consume"
        case .copy: return "copy"
        case .borrow: return "borrow"
        case .unsafeExpr: return "unsafe"
        case .keyPath: return "keypath"
        case .keyPathApplication: return "keypath_application"
        case .makeTemporarilyEscapable: return "make_temporarily_escapable"
        case .load: return "load"
        case .inoutRef: return "inout"
        case .injectIntoOptional: return "inject_into_optional"
        case .functionConversion: return "function_conversion"
        case .covariantReturnConversion: return "covariant_return_conversion"
        case .covariantFunctionConversion: return "covariant_function_conversion"
        case .metatypeConversion: return "metatype_conversion"
        case .bridgeToObjC: return "bridge_to_objc"
        case .erasure: return "erasure"
        case .derivedToBase: return "derived_to_base"
        case .archetypeToSuper: return "archetype_to_super"
        case .underlyingToOpaque: return "underlying_to_opaque"
        case .arrayToPointer: return "array_to_pointer"
        case .stringToPointer: return "string_to_pointer"
        case .inoutToPointer: return "inout_to_pointer"
        case .pointerToPointer: return "pointer_to_pointer"
        case .destructureTuple: return "destructure_tuple"
        case .collectionUpcast: return "collection_upcast"
        case .anyHashableErasure: return "any_hashable_erasure"
        case .openExistential: return "open_existential"
        case .unreachable: return "unreachable"
        case .namedPattern: return "pattern_named"
        case .anyPattern: return "pattern_any"
        case .tuplePattern: return "pattern_tuple"
        case .typedPattern: return "pattern_typed"
        case .enumPattern: return "pattern_enum_element"
        case .somePattern: return "pattern_optional_some"
        case .boolPattern: return "pattern_bool"
        case .isPattern: return "pattern_is"
        case .exprPattern: return "pattern_expr"
        case .error: return "error"
        default: return nil
        }
    }

    /// As a dump names it: a local variable by its name, which is all it has.
    private func refText(_ d: SwlDecl, _ subs: SwlType) -> String {
        let name: String
        if d.kind == .variable || d.kind == .function, d.isLocal, !d.isInTypeContext { name = types.text(d.name) }
        else if d.module === builtin { name = types.text(d.name) }
        else if d.modifiers.contains(.implicit) || d.file < 0 {
            var path = d.nominalParent.map { types.text($0.name) + "." } ?? ""
            var at = d.nominalParent?.parent?.selfNominal
            while let next = at { path = types.text(next.name) + "." + path; at = next.parent?.selfNominal }
            name = "implicit " + path + (d.kind == .function || d.kind == .initializer ? fullName(d) : types.text(d.name))
        } else { name = key(d) }
        return name + subsText(subs)
    }
    private func subsText(_ subs: SwlType) -> String {
        subs.isNone ? "" : "<" + swlJoined((0..<types.operandCount(subs)).map { text(types.typeOperand(subs, $0)) }, ", ") + ">"
    }
    private func packed(_ d: SwlDecl, _ type: SwlType) -> SwlType {
        guard let parent = d.parent else { return .none }
        let args = d.nominalParent?.kind == .protocol ? [type] : contextSubstitution(of: parent, for: type).args
        return args.isEmpty ? .none : types.make(.pack, 0, args.map(\.id))
    }

    func facts(of body: SwlBody, _ emit: (String) -> Void) {
        guard body.root >= 0 else { return }
        let path = front.files[Int(body.file)].path
        let c = SwlExprChecker(self, body.owner, front.files[Int(body.file)], body)
        let own = body.owner.kind == .module ? [] : contextParams(of: body.owner).map { p in text(signature(of: body.owner)?.reduce(type(of: p)) ?? type(of: p)) }
        func rvalue(_ t: SwlType) -> SwlType {
            if t.isNone { return .error }
            if types.kind(t) == .lvalue, types.payload(t) == 0 { return types.typeOperand(t, 0) }
            if types.kind(t) == .tuple { return c.rvalues(t) }
            return t
        }
        func details(_ id: Int32) -> String {
            let n = body[id]
            var out: [String] = []
            switch n.kind {
            case .integerLiteral, .floatLiteral, .booleanLiteral, .nilLiteral, .stringLiteral, .magicLiteral, .array, .dictionary:
                let list = c.literalInitializers(id)
                if let d = list.builtin { out.append(refText(d, packed(d, list.builtinType))) }
                if let d = list.initializer { out.append(refText(d, packed(d, list.type.isNone ? n.type : list.type))) }
            case .defaultArgument: out = [refText(decls[Int(n.decl)], n.subs), "#\(n.value)"]
            case .tupleElement: out = [".\(n.value)"]
            case .keyPath:
                out = [swlJoined(body.children(id).map { c in
                    let one = body[c]
                    var name: String
                    switch one.kind {
                    case .keyPathMember, .keyPathSubscript: name = one.decl < 0 ? "?" : refText(decls[Int(one.decl)], one.subs)
                    case .keyPathTuple: name = ".\(one.value)"
                    case .keyPathChain: name = "optional_chain"
                    case .keyPathForce: name = "optional_force"
                    case .keyPathWrap: name = "optional_wrap"
                    default: name = "identity"
                    }
                    return name + ": " + text(one.type)
                }, "; ")]
            case .closure: out = ["captures(" + swlJoined(body.closures[Int(n.value)].uses.map { $0.isLocal || $0.isInTypeContext ? types.text($0.name) : key($0) }.sorted { swlLess($0, $1) }, ", ") + ")"]
            case .namedPattern: out = [types.text(decls[Int(n.decl)].name)]
            case .enumPattern: out = [n.decl >= 0 ? types.text(decls[Int(n.decl)].name) : "?"]
            case .tap, .interpolatedString: break
            case .matchVariable: out = ["$match"]
            // Whether it is opened as a value that was read from a place.
            case .openExistential: if body[n.first].kind == .load { out.append("loaded") }
            default: if n.decl >= 0 { out = [refText(decls[Int(n.decl)], n.subs)] }
            }
            if n.flags.contains(.direct) { out.append("direct") }
            if n.flags.contains(.viaSuper), n.kind != .declRef { out.append("super") }
            if !n.thrown.isNone, n.kind == .call || n.kind == .declRef || n.kind == .binary || n.kind == .prefixUnary || n.kind == .postfixUnary || n.kind == .memberRef || n.kind == .subscriptRef { out.append("throws " + text(n.thrown)) }
            return out.isEmpty ? "" : " | " + swlJoined(out, " | ")
        }
        /// Where an expression ends: `a || x is T` with `x`, if that asks an optional. swiftc's
        /// call of the closure in `withoutActuallyEscaping(f) { }` ends where the whole begins.
        var ends: [Int32: Int32] = [:]
        func end(_ id: Int32) -> Int32 {
            if let known = ends[id] { return known }
            var at = id
            while true {
                switch body[at].kind {
                case .binary, .prefixUnary, .ternary, .assign, .tryExpr, .forceTry, .optionalTry, .unsafeExpr:
                    guard let last = body.children(at).last else { return body[id].end }
                    at = last
                case .autoclosure, .injectIntoOptional: at = body[at].first
                case .functionConversion where body[body[at].first].kind == .autoclosure: at = body[at].first
                case .enumIsCase: return body[at].end
                default: return body[id].end
                }
                if at < 0 { return body[id].end }
            }
        }
        func inside(_ id: Int32) -> Int32 {
            var at = id
            while body[at].kind == .paren { at = body[at].first }
            return at
        }
        /// Whether a `?` pattern is there because of the cast in it.
        func isForCast(_ id: Int32) -> Bool {
            var at = id
            while body[at].kind == .somePattern, body[at].flags.contains(.implicit) { at = body[at].first }
            return at != id && body[at].kind == .isPattern
        }
        var stack: [(id: Int32, statement: Int32)] = [(body.root, body[body.root].start)]
        while let (id, statement) = stack.popLast() {
            let n = body[id]
            var here = statement
            if n.kind.isStatement, n.kind != .caseItem, n.kind != .bindingCondition, n.kind != .none { here = n.start }
            if n.kind == .forStmt {
                let loop = body.loops[Int(n.value)]
                var refs: [String] = []
                if let d = loop.makeIterator { refs.append(refText(d, loop.makeSubs)) }
                if let d = loop.next { refs.append(refText(d, loop.nextSubs)) }
                emit(path + ":\(n.start)-\(n.end)\tfor\t" + swlJoined(refs.sorted { swlLess($0, $1) }, " "))
            } else if n.kind == .somePattern, isForCast(id) {
                emit(path + ":\(statement)\tpattern_enum_element\t" + text(n.type) + " | some")
            } else if n.kind == .paren, case let named = inside(id), body[named].kind == .typeRef {
                // `(T)` is a type of its own.
                emit(path + ":\(n.start)-\(n.end)\ttype\t" + text(body[named].type) + details(named))
                continue
            } else if let kind = factKind(n.kind) {
                if n.kind == .tuplePattern, body.children(id).count == 1 {
                    emit(path + ":\(statement)\tpattern_tuple\t(" + types.text(body[n.first].label) + ": " + text(rvalue(n.type)) + ")")
                } else if n.kind.isPattern, n.kind != .matchVariable { emit(path + ":\(statement)\t" + kind + "\t" + text(rvalue(n.type)) + details(id)) }
                else if n.kind == .varargs, n.first < 0 || body[n.first].kind != .declRef || body[n.first].type != n.type {
                    // swiftc has an array inside.
                    emit(path + ":\(n.start)-\(n.end)\tvararg_expansion\t" + text(n.type))
                    emit(path + ":\(n.start)-\(n.end)\tarray\t" + text(n.type))
                } else { emit(path + ":\(n.start)-\(end(id))\t" + kind + "\t" + text(rvalue(n.type)) + details(id)) }
            }
            if n.kind == .deferStmt {
                emit(path + ":\(n.start)-\(n.start)\tcall\t()")
                emit(path + ":\(n.start)-\(n.start)\tdeclref\t() -> () | $defer" + (own.isEmpty ? "" : "<" + swlJoined(own, ", ") + ">"))
            }
            if n.kind == .localDecl { continue }
            var children = body.children(id)
            if n.kind == .tap { children.removeFirst() }
            if n.kind == .makeTemporarilyEscapable, children.count > 1 { ends[children[1]] = n.start }
            if n.kind == .closure || n.kind == .autoclosure && n.value >= 0 && body.closures[Int(n.value)].captureList.first.map({ types.text($0.0.name) }) == "$kp$" {
                for (d, value) in body.closures[Int(n.value)].captureList {
                    emit(path + ":\(d.offset)\tpattern_named\t" + text(c.localTypes[d.id] ?? d.type) + " | " + types.text(d.name))
                    stack.append((value, here))
                }
            }
            if n.kind == .dictionary {
                for i in stride(from: 0, to: children.count - 1, by: 2) {
                    let k = body[children[i]], v = body[children[i + 1]]
                    emit(path + ":\(k.start)-\(v.end)\ttuple\t" + text(types.tuple([(k.type, .empty), (v.type, .empty)])))
                }
            }
            for c in children.reversed() { stack.append((c, here)) }
        }
        for inner in body.nested where inner.parameter < 0 || inner.owner.kind != .subscript { facts(of: inner, emit) }
        for n in body.nodes where n.kind == .localDecl {
            var stack = [decls[Int(n.decl)]]
            while let d = stack.popLast() {
                if d.kind == .variable, siblings(of: d).first === d, !hasInitialValue(d) { patternFacts(of: d, emit) }
                if d.kind.isNominal { stack += d.members }
            }
        }
    }
}

/// Where the functions and closures of checked bodies start: to compare with the source.
public struct SwlBodyCount {
    var places: Set<Int64> = []
    public init() {}

    static func place(_ file: Int32, _ offset: Int) -> Int64 { Int64(file) << 32 | Int64(offset) }
    static func isBody(_ node: Syntax) -> Bool {
        if node.is(ClosureExprSyntax.self) { return true }
        if let d = node.as(FunctionDeclSyntax.self) { return d.body != nil }
        if let d = node.as(InitializerDeclSyntax.self) { return d.body != nil }
        if let d = node.as(DeinitializerDeclSyntax.self) { return d.body != nil }
        if let d = node.as(AccessorDeclSyntax.self) { return d.body != nil }
        if let d = node.as(AccessorBlockSyntax.self), case .getter = d.accessors { return true }
        return false
    }

    /// A body with all that is nested in it.
    public mutating func add(_ body: SwlBody, _ sema: SwlSema) {
        var bodies = [body]
        while let body = bodies.popLast() {
            bodies += body.nested
            guard body.root >= 0 else { continue }
            if body.parameter < 0, body.owner.kind.isFunction, let syntax = body.owner.syntax {
                places.insert(SwlBodyCount.place(body.file, sema.front.files[Int(body.file)].offset(of: syntax.positionAfterSkippingLeadingTrivia)))
            }
            // Only what is still in the tree and has a type.
            var stack = [body.root]
            while let id = stack.popLast() {
                let node = body[id]
                if node.kind == .closure, !node.type.isNone { places.insert(SwlBodyCount.place(body.file, Int(node.start))) }
                if node.kind == .closure || node.kind == .autoclosure, node.value >= 0 { stack += body.closures[Int(node.value)].captureList.map(\.value) }
                stack += body.children(id)
            }
        }
    }
}

/// By bytes, as Python sorts what is ASCII.
func swlLess(_ a: String, _ b: String) -> Bool {
    var x = a.utf8.makeIterator(), y = b.utf8.makeIterator()
    while let q = y.next() {
        guard let p = x.next() else { return true }
        if p != q { return p < q }
    }
    return false
}
