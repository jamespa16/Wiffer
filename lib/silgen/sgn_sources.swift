// What the program has where a pass finds a mistake: the user's types and numbers for its
// message (NsilASTContext.sourceNode). Kept small, and made into text only when asked for.

/// An expression or statement that messages can be about.
struct SgnSourceNode {
    var kind: NsilSourceNode.Kind
    var type = SwlType.none
    var arguments: [SwlType] = []
    var text = ""
    var isImplicit = false, isImplicitConversion = false
    /// What a `switch` looks at.
    var subject = swift.SourceLoc()
}

extension SgnEmitter {
    /// From now on the program's own code has positions that messages can give back
    /// (`sourceLoc`), instead of files' names and lines, which mean another module's code.
    /// SIL text has no places for such instructions.
    func keepSources() {
        keepsSources = true
        ast.sourceNode = { [unowned(unsafe) self] l in
            guard let n = sources[l.getSourceLocation().position] else { return nil }
            var out = NsilSourceNode(n.kind, type: n.type.isNone ? "" : shown(n.type))
            out.argumentTypes = n.arguments.map { shown($0) }
            out.text = n.text
            out.isImplicit = n.isImplicit; out.isImplicitConversion = n.isImplicitConversion
            out.subject = n.subject
            return out
        }
    }
    /// A type as messages have it: without the modules' names.
    func shown(_ t: SwlType) -> String {
        let text = Array(sema.text(t).utf8), names = Set(sema.modules.map { types.text($0.name) })
        var out: [UInt8] = [], i = 0
        while i < text.count {
            var j = i
            while j < text.count, text[j] >= 0x80 || text[j] == 0x5F || (text[j] | 0x20) &- 0x61 < 26 || text[j] &- 0x30 < 10 { j += 1 }
            if j == i { out.append(text[i]); i += 1; continue }
            let isModule = j < text.count && text[j] == 0x2E && out.last != 0x2E && names.contains(String(decoding: text[i..<j], as: UTF8.self))
            if !isModule { out += text[i..<j] }
            i = isModule ? j + 1 : j
        }
        return String(decoding: out, as: UTF8.self)
    }
    /// What messages call a declaration.
    func kindText(_ d: SwlDecl) -> String {
        if d.kind == .accessor {
            switch d.accessorKind {
            case .get: return "getter"
            case .set: return "setter"
            default: return "accessor"
            }
        }
        if d.kind != .function { return "function" }
        if let c = types.text(d.name).utf8.first, !(c | 0x20 >= 0x61 && c | 0x20 <= 0x7A || c == 0x5F || c >= 0x80) { return "operator function" }
        if !d.isInTypeContext { return d.isLocal ? "local function" : "global function" }
        return d.modifiers.contains(.class) ? "class method" : d.isStatic ? "static method" : "instance method"
    }
    var isKeepingSources: Bool { keepsSources && mainModule === programModule }
}

extension SgnFunction {
    /// Passes for -Onone ask whether a value is a variable that the user wrote, and keep it
    /// until the end of its scope. Its name is all that they and the messages use.
    func variableDecl(_ v: BridgedSILDebugVariable) -> VarDecl {
        let name = String(v.name), key = (v.constant ? "let " : "var ") + name
        if let known = variableDecls[key] { return known }
        let made = ast.makeVar(name, in: ast.makeModule(types.text(e.mainModule.name)), type: BridgedASTType(type: nil), isLet: v.constant)
        variableDecls[key] = made
        return made
    }

    /// Where a message about an expression points: an operator, a member's name, `as`.
    func place(_ id: Int32) -> Int32 {
        var at = id
        while at >= 0 {
            switch body[at].kind {
            case .binary, .prefixUnary, .postfixUnary, .call, .dotSyntaxCall:
                guard body[at].first >= 0 else { return body[at].start }
                at = body[at].first
            // What the checker put around it, `try` and `( )` have no place of their own.
            case .load, .tryExpr, .forceTry, .optionalTry, .optionalEvaluation, .paren, .injectIntoOptional, .functionConversion, .covariantReturnConversion,
                 .covariantFunctionConversion, .metatypeConversion, .erasure, .derivedToBase, .underlyingToOpaque, .anyHashableErasure:
                guard body[at].first >= 0 else { return body[at].start }
                at = body[at].first
            case .forcedCast, .conditionalCast, .isCast:
                return body[at].first < 0 ? body[at].start : next(UInt8(ascii: "a"), body[at].first)
            // The type that `.none` leaves out is at the dot.
            case .typeRef:
                let p = body[at].start
                if body[at].flags.contains(.implicit), p > 0, let f = e.file(body.file), Int(p) < f.source.count, f.source[Int(p) - 1] == 0x2E { return p - 1 }
                return p
            default: return position(at)
            }
        }
        return body[id].start
    }

    /// Somewhere else in the program's own code: for the instructions that follow.
    func move(to offset: Int32, isCleanup: Bool = false) {
        guard e.isKeepingSources, !isPlaceHeld, callSite == nil, scopeOfFunction != nil, offset >= 0 else { return }
        location = BridgedLocation(e.sourceLoc(body.file, offset), scope: scopeOfFunction)
        if isCleanup { location = location.getCleanupLocation() }
    }
    /// To a stored property's name or to its initial value, which an initialiser starts with.
    func move(toProperty d: SwlDecl, isValue: Bool) {
        guard e.isKeepingSources, !isPlaceHeld, callSite == nil, scopeOfFunction != nil, let f = e.file(d.file), d.offset >= 0 else { return }
        var at = d.offset
        if isValue, let v = d.syntax?.as(PatternBindingSyntax.self)?.initializer?.value { at = Int32(clamping: f.offset(of: v.positionAfterSkippingLeadingTrivia)) }
        location = BridgedLocation(e.sourceLoc(d.file, at), scope: scopeOfFunction)
    }
    /// An initialiser that nobody wrote.
    var isUnwritten: Bool { info.constant.kind != .closure && owner.kind == .initializer && owner.modifiers.contains(.implicit) }
    /// `self` of an initialiser is where the initialiser is.
    func moveToInit() {
        guard e.isKeepingSources, !isPlaceHeld, callSite == nil, scopeOfFunction != nil, owner.kind == .initializer, e.file(owner.file) != nil else { return }
        let at = nameOffset(owner)
        if at >= 0 { location = BridgedLocation(e.sourceLoc(owner.file, at), scope: scopeOfFunction) }
    }
    /// What an initialiser returns, and its cleanups, are at its closing brace.
    func moveToInitEnd() {
        if bodyEnd >= 0 { ending = bodyEnd; move(to: bodyEnd) } else if isUnwritten { moveToInit(); ending = nameOffset(owner) }
    }
    /// To the end of a statement, for what follows it and the cleanups there.
    func moveToEnd(of id: Int32) {
        ending = max(body[id].end, body[id].start)
        move(to: ending)
    }
    /// A function without a body of its own, such as a thunk, is where its declaration is.
    func placeAtOwner() {
        guard e.isKeepingSources, scopeOfFunction == nil else { return }
        var file = owner.file, at = nameOffset(owner)
        if info.constant.kind == .closure { let c = e.closures[Int(info.constant.decl)]; file = c.body.file; at = c.body[c.node].start }
        guard file >= 0, at >= 0 else { return }
        let p = e.sourceLoc(file, at)
        scopeOfFunction = module.makeScope(loc: BridgedLocation(p), parent: nil, function: f)
        location = BridgedLocation(p, scope: scopeOfFunction)
    }
    /// Where a declaration's name is written.
    func nameOffset(_ d: SwlDecl) -> Int32 {
        // An initialiser that nobody wrote is where the type's name is.
        if d.kind == .initializer, d.modifiers.contains(.implicit), let up = d.parent?.selfNominal { return nameOffset(up) }
        guard let f = e.file(d.file), let s = d.syntax else { return d.offset }
        let name = s.as(FunctionDeclSyntax.self)?.name ?? s.as(StructDeclSyntax.self)?.name ?? s.as(ClassDeclSyntax.self)?.name ?? s.as(EnumDeclSyntax.self)?.name
        if let name { return Int32(clamping: f.offset(of: name.positionAfterSkippingLeadingTrivia)) }
        return d.offset
    }
    /// To `throws`.
    func moveToThrows() {
        guard e.isKeepingSources, info.constant.kind != .closure, owner.file == body.file, let f = e.file(owner.file), let s = owner.syntax else { return }
        let clause = s.as(FunctionDeclSyntax.self)?.signature.effectSpecifiers?.throwsClause ?? s.as(InitializerDeclSyntax.self)?.signature.effectSpecifiers?.throwsClause
        if let clause { move(to: Int32(clamping: f.offset(of: clause.positionAfterSkippingLeadingTrivia))) }
    }
    /// To a variable's name.
    func move(to d: SwlDecl) {
        guard e.isKeepingSources, d.file == body.file, !d.name.isEmpty else { return }
        if d.isParameter || d.offset == owner.offset, owner.syntax != nil, types.text(d.name) == "self", info.constant.kind != .closure { return move(to: nameOffset(owner)) }
        // `catch { }` declares `error` at the brace.
        if d.offset >= 0, let f = e.file(d.file), f.source[min(Int(d.offset), f.source.count)...].starts(with: "catch".utf8) {
            var i = Int(d.offset) + 5
            while i < f.source.count, f.source[i] != 0x7B { i += 1 }
            return move(to: Int32(clamping: i))
        }
        // A parameter begins with its label.
        guard d.isParameter, let f = e.file(d.file), d.offset >= 0 else { return move(to: d.offset) }
        let name = Array(types.text(d.name).utf8), end = f.source.count
        // What the compiler derives has its own text, longer than the file perhaps.
        guard !isDerived, Int(d.offset) < end else { return }
        func isPart(_ i: Int) -> Bool { let c = f.source[i]; return c >= 0x80 || c == 0x5F || (c | 0x20) &- 0x61 < 26 || c &- 0x30 < 10 }
        var at = Int(d.offset)
        for _ in 0..<2 {
            var i = at
            while i < end, isPart(i) { i += 1 }
            if f.source[min(at, end)..<i].elementsEqual(name) { return move(to: Int32(clamping: at)) }
            while i < end, f.source[i] == 0x20 || f.source[i] == 0x0A || f.source[i] == 0x0D || f.source[i] == 0x09 { i += 1 }
            at = i
        }
        move(to: d.offset)
    }
    func at(_ d: SwlDecl, _ make: () throws(SgnError) -> Void) throws(SgnError) {
        let place = location
        defer { location = place }
        move(to: d)
        try make()
    }
    /// Default arguments are where the arguments begin.
    func moveToArguments(_ b: SwlBody, _ id: Int32) {
        guard e.isKeepingSources, !isPlaceHeld, callSite == nil else { return }
        guard let call = calls.last, b.children(call).contains(id) else { return move(to: b[id].start) }
        move(to: next(UInt8(ascii: "("), b[call].first))
    }

    /// The body's closing brace, which the tree doesn't have: a body ends with its last statement.
    func findEnd() {
        guard e.isKeepingSources, body.root >= 0, let f = e.file(body.file) else { return }
        if info.constant.kind == .closure {
            let n = e.closures[Int(info.constant.decl)].node
            guard n >= 0 else { bodyEnd = body[body.root].end; return }
            bodyEnd = max(body[n].end, body[n].start)
            return
        }
        guard let s = owner.syntax else { return }
        var brace: TokenSyntax?
        if let d = s.as(FunctionDeclSyntax.self) { brace = d.body?.rightBrace }
        else if let d = s.as(InitializerDeclSyntax.self) { brace = d.body?.rightBrace }
        else if let d = s.as(DeinitializerDeclSyntax.self) { brace = d.body?.rightBrace }
        else if let d = s.as(AccessorDeclSyntax.self) { brace = d.body?.rightBrace }
        else if let d = s.as(PatternBindingSyntax.self) { brace = d.accessorBlock?.rightBrace }
        else if let d = s.as(SubscriptDeclSyntax.self) { brace = d.accessorBlock?.rightBrace }
        else if let d = s.as(AccessorBlockSyntax.self) { brace = d.rightBrace }
        if let brace { bodyEnd = Int32(clamping: f.offset(of: brace.positionAfterSkippingLeadingTrivia)) }
    }
    /// The closing brace, where the function should have returned something by then.
    func keepEnd() {
        guard e.isKeepingSources, bodyEnd >= 0 else { return }
        let isClosure = info.constant.kind == .closure
        var n = SgnSourceNode(kind: .functionEnd, type: info.shape.result)
        n.text = isClosure ? "" : e.kindText(owner)
        e.sources[e.sourceLoc(body.file, bodyEnd).position] = n
        move(to: bodyEnd)
    }

    func keepSource(_ id: Int32, at p: swift.SourceLoc, isExplicit: Bool = false) {
        let n = body[id]
        var s: SgnSourceNode
        switch n.kind {
        case .binary, .prefixUnary, .postfixUnary, .call:
            s = SgnSourceNode(kind: .call, type: n.type)
            var c = n.first < 0 ? -1 : body[n.first].next
            while c >= 0, s.arguments.count < 4 { s.arguments.append(body[c].type); c = body[c].next }
            s.isImplicit = n.flags.contains(.implicit)
            s.isImplicitConversion = s.isImplicit && n.first >= 0 && body[n.first].kind == .constructorRefCall && e.shown(n.type) != "Double"
        case .integerLiteral, .floatLiteral:
            s = SgnSourceNode(kind: .literal, type: n.type)
            s.text = n.value >= 0 ? body.texts[Int(n.value)] : ""
            s.isImplicitConversion = !isExplicit
        case .coerce:
            // `Float(0.1)` asks for the literal as it is; `0.1 as Float` doesn't.
            var c = n.first
            if c >= 0, n.start >= body[c].start { return }
            while c >= 0, body[c].kind == .paren { c = body[c].first }
            if c >= 0, body[c].kind == .integerLiteral || body[c].kind == .floatLiteral { keepSource(c, at: e.sourceLoc(body.file, place(c)), isExplicit: true) }
            return
        case .forcedCast, .conditionalCast: s = SgnSourceNode(kind: .explicitCast, type: n.type)
        case .availableCondition: s = SgnSourceNode(kind: .statementCondition)
        case .switchStmt:
            s = SgnSourceNode(kind: .switch)
            if n.first >= 0 { s.subject = e.sourceLoc(body.file, place(n.first)) }
        default: return
        }
        // The outer one of two at a place is located first.
        if e.sources[p.position] == nil { e.sources[p.position] = s }
    }
}
