// Types. "Lowered" is the type of a value: functions have conventions, metatypes a
// representation. Generic arguments, the types in casts and those of declarations are
// formal, as the source has them. The text only tells the two apart by where they are.
//
// This recurses on the type; `maxDepth` keeps that within what NativeSIL takes.

extension SldLoader {
    private static var maxDepth: Int { 200 }

    /// `$T` as the type of a value.
    func silType(_ bits: UInt32, _ s: SldScope) throws(SldError) -> BridgedType {
        let t = StxSILType(bits: bits)
        return BridgedType(try type(t.type, s, lowered: true), isAddress: t.isAddress)
    }

    func type(_ t: StxType, _ s: SldScope, lowered: Bool) throws(SldError) -> BridgedASTType {
        let key = UInt64(t.id) << 1 | (lowered ? 1 : 0)
        if let r = s.memo[key] { return r }
        if typeDepth >= Self.maxDepth { throw SldError("type nested too deeply") }
        typeDepth += 1
        defer { typeDepth -= 1 }
        let r = try make(t, s, lowered)
        if r.node.kind == .error { throw SldError("type nested too deeply") }
        s.memo[key] = r
        if r.hasLocalArchetype() { localTypes.append((s, key)) }
        return r
    }

    private func make(_ t: StxType, _ s: SldScope, _ lowered: Bool) throws(SldError) -> BridgedASTType {
        let n = ctx[t]
        switch n.kind {
        case .name, .member: return try named(t, n, s, lowered)
        case .optional, .implicitlyUnwrapped, .array, .dictionary, .inlineArray:
            return try type(table.canonical(t), s, lowered: lowered)
        case .tuple:
            let es = ctx.elems(t)
            if es.count == 1, let e = es.first, e.label.isEmpty, e.flags & StxElemFlags.variadic == 0,
               ctx[e.type].kind != .prefixed || ctx[e.type].name != ctx.words.repeat { return try type(e.type, s, lowered: lowered) }
            var types: [BridgedASTType] = [], labels: [swift.Identifier] = []
            // `_:` is no label; `(_: T)` is a tuple of one element, `(T)` isn't.
            var isOne = false
            for e in es {
                types.append(try element(e, s, lowered))
                let isUnnamed = ctx.bytes(e.label).elementsEqual([0x5f])
                labels.append(isUnnamed ? swift.Identifier() : identifier(e.label))
                if isUnnamed && es.count == 1 { isOne = true }
            }
            return ast.tupleType(types, labels: labels, keepsOne: isOne)
        case .metatype:
            let base = ctx.elem(t, 0).type, i = try type(base, s, lowered: false)
            // `(any P).Type` is the type of the value `(any P).self`; not so `any (P & Q).Type`.
            var isValue = false
            if ctx[base].kind == .tuple, case let e = ctx[ctx.elem(base, 0).type] { isValue = e.kind != .composition && e.kind != .inverse }
            return ast.metatype(of: i, nil, existential: isExistentialOrMetatype(i) && !isValue)
        case .protocolMetatype: return ast.metatype(of: try type(ctx.elem(t, 0).type, s, lowered: false), nil)
        case .prefixed:
            let base = ctx.elem(t, 0).type
            if n.name == ctx.words.repeat {
                let p = try type(base, s, lowered: lowered)
                guard let count = firstPack(p) else { throw SldError("no pack in " + ctx.text(t)) }
                return ast.packExpansion(pattern: p, count: count)
            }
            if n.name == ctx.words.some { throw unsupported("opaque type " + ctx.text(t)) }
            if n.name == words.nonisolated && ctx.functionType(base) != nil {
                let r = try type(base, s, lowered: lowered)
                guard let c = r.node.function?.copy() else { return r }
                c.isCallerIsolated = true
                return ast.functionType(parameters: Array(r.node.children.dropLast()), result: r.node.children[r.node.children.count - 1], c)
            }
            return try type(base, s, lowered: lowered)      // any, each, and what parameters have
        case .inverse, .composition: return try existential(t, s)
        case .box: return try box(t, [], nil, s)
        case .boxArguments:
            var base = ctx.elem(t, 0).type, signature = StxType.none
            var args: [BridgedASTType] = []
            for e in ctx.elems(t).dropFirst() { args.append(try type(e.type, s, lowered: true)) }
            // `<τ_0_0><τ_1_0 where ...> { var τ_1_0 } <Element, S>`: a list for each depth.
            while ctx[base].kind == .generic {
                let g = ctx.elem(base, 0)
                signature = signature.isNone ? g.type : ctx.internType(.generic, [StxTypeElem(signature), g])
                base = ctx.elem(base, 1).type
            }
            return try box(base, args, signature.isNone ? nil : try scope(signature), s)
        case .pack:
            var types: [BridgedASTType] = []
            for e in ctx.elems(t) { types.append(try type(e.type, s, lowered: lowered)) }
            return lowered ? ast.silPackType(types, elementsAreAddresses: true) : ast.packType(types)
        case .integer:
            var v = 0, negative = false
            for c in ctx.bytes(n.name) {
                if c == 0x2d { negative = true; continue }
                let (m, o) = v.multipliedReportingOverflow(by: 10), (a, p) = m.addingReportingOverflow(Int(c) - 0x30)
                if o || p || c < 0x30 || c > 0x39 { throw unsupported("integer " + ctx.string(n.name)) }
                v = a
            }
            return ast.integerType(negative ? -v : v)
        case .function, .substituted: return try function(t, s, lowered)
        case .generic:
            if ctx.functionType(t) == nil { throw SldError("a signature in front of " + ctx.text(ctx.elem(t, 1).type)) }
            return try function(t, s, lowered)
        case .attributed: return try attributed(t, n, s, lowered)
        default: throw SldError("not a type: " + ctx.text(t))
        }
    }

    private func isExistentialOrMetatype(_ t: BridgedASTType) -> Bool { t.isExistential() || t.isExistentialMetatypeType() }

    /// `Int...` is an array.
    private func element(_ e: StxTypeElem, _ s: SldScope, _ lowered: Bool) throws(SldError) -> BridgedASTType {
        if e.flags & StxElemFlags.variadic == 0 { return try type(e.type, s, lowered: lowered) }
        return try type(table.canonical(ctx.internType(.array, [StxTypeElem(e.type)])), s, lowered: false)
    }

    /// The first pack parameter in a pattern stands for its shape.
    private func firstPack(_ t: BridgedASTType) -> BridgedASTType? {
        var found: BridgedASTType? = nil
        ast.forEachLeaf(t) { x in
            let n = x.node
            if found == nil, n.kind == .genericParam && n.c == Int(swift.GenericTypeParamKind.pack.rawValue)
                || n.kind == .archetype && n.a == NsilArchetypeKind.pack.rawValue { found = x }
        }
        return found
    }

    // MARK: names

    /// `τ_1_0`
    private func positional(_ n: StxName) -> BridgedASTType? {
        let b = ctx.bytes(n), i = b.startIndex
        guard b.count >= 6, b[i] == 0xcf, b[i + 1] == 0x84, b[i + 2] == 0x5f else { return nil }
        var v = [0, 0], k = 0, digits = 0
        for c in b[(i + 3)...] {
            if c == 0x5f { if k == 1 || digits == 0 { return nil }; k = 1; digits = 0; continue }
            guard c >= 0x30 && c <= 0x39 && digits < 6 else { return nil }
            v[k] = v[k] * 10 + Int(c) - 0x30
            digits += 1
        }
        return k == 1 && digits > 0 ? ast.genericParam(depth: v[0], index: v[1]) : nil
    }

    private func parameter(_ n: StxTypeNode, _ s: SldScope) -> BridgedASTType? {
        n.kind == .name && n.count == 0 ? s.names[n.name] ?? positional(n.name) : nil
    }

    /// `T.Element.Index`, `(each T).Element`: the innermost base is a parameter.
    private func isMemberOfParameter(_ t: StxType, _ s: SldScope) -> Bool {
        var t = t
        while true {
            let n = ctx[t]
            switch n.kind {
            case .member: t = ctx.elem(t, 0).type
            case .tuple where n.count == 1: t = ctx.elem(t, 0).type
            case .prefixed where n.name == ctx.words.each: t = ctx.elem(t, 0).type
            default: return parameter(n, s) != nil
            }
        }
    }

    /// `(@opened("id", any P) Self).A`
    private func isLocalArchetype(_ t: StxType) -> Bool {
        var t = t
        while case let n = ctx[t], n.kind == .member || n.kind == .tuple && n.count == 1 { t = ctx.elem(t, 0).type }
        return ctx[t].kind == .attributed && (ctx[t].name == ctx.words.opened || ctx[t].name == words.packElement)
    }

    private func named(_ t: StxType, _ n: StxTypeNode, _ s: SldScope, _ lowered: Bool) throws(SldError) -> BridgedASTType {
        if let p = parameter(n, s) { return p }
        if n.kind == .name {
            if n.count == 0 && (n.name == words.any || n.name == words.anyObject) { return try existential(t, s) }
        } else {
            let base = ctx.elem(t, 0).type
            if ctx[base].kind == .name && ctx[base].name == ctx.words.Builtin { return try builtin(t, n, s) }
            if isLocalArchetype(base) { return try memberType(ofArchetype: try type(base, s, lowered: false), n.name) }
            if isMemberOfParameter(base, s) { return memberType(try type(base, s, lowered: false), n.name, s) }
        }
        let c = table.canonical(t)
        if c != t { return try type(c, s, lowered: lowered) }
        guard let d = try nominalDecl(t) else { throw SldError("unknown type " + ctx.text(t)) }
        if d is ProtocolDecl { return try existential(t, s) }
        return try nominalType(d, t, s, lowered: lowered && ctx[t].kind == .name && ctx[t].name == words.optional)
    }

    /// `Outer<A>.Inner<B>` of declaration `d`. `lowered`: Optional's argument is a value.
    private func nominalType(_ d: NominalTypeDecl, _ t: StxType, _ s: SldScope, lowered: Bool) throws(SldError) -> BridgedASTType {
        var levels: [ArraySlice<StxTypeElem>] = [], u = t
        while ctx[u].kind == .member { levels.append(ctx.elems(u).dropFirst()); u = ctx.elem(u, 0).type }
        levels.append(ctx.elems(u))
        var args: [BridgedASTType] = []
        for l in levels.reversed() { for e in l { args.append(try type(e.type, s, lowered: lowered)) } }
        if d.nsilSignature.isNull {
            if !args.isEmpty && declIndex[SwiftObject(d)] != nil { throw SldError("not a generic type: " + ctx.text(t)) }
            return ast.nominalType(d, args)
        }
        let params = d.nsilAllParams
        // Inside the declaration itself, a name may stand for the type with its parameters.
        if args.isEmpty { return ast.nominalType(d, params) }
        let packs = params.filter { $0.node.c == Int(swift.GenericTypeParamKind.pack.rawValue) }.count
        if packs == 1, args.count != params.count || !args.contains(where: { $0.isPack() || $0.node.kind == .silPack }) {
            let at = params.firstIndex { $0.node.c == Int(swift.GenericTypeParamKind.pack.rawValue) }!, n = args.count - params.count + 1
            if n >= 0 { args.replaceSubrange(at..<at + n, with: [ast.packType(Array(args[at..<at + n]))]) }
        }
        guard args.count == params.count else { throw SldError("wrong number of generic arguments: " + ctx.text(t)) }
        return ast.nominalType(d, args)
    }

    private func builtin(_ t: StxType, _ n: StxTypeNode, _ s: SldScope) throws(SldError) -> BridgedASTType {
        let name = ctx.string(n.name), args = ctx.elems(t).dropFirst()
        func number(_ s: Substring) -> Int? {
            var v = 0
            if s.isEmpty || s.utf8.count > 7 { return nil }
            for c in s.utf8 { guard c >= 0x30 && c <= 0x39 else { return nil }; v = v * 10 + Int(c) - 0x30 }
            return v
        }
        if !args.isEmpty {
            if n.name == words.fixedArray && args.count == 2 {
                return ast.builtinFixedArray(size: try type(ctx.elem(t, 1).type, s, lowered: false), element: try type(ctx.elem(t, 2).type, s, lowered: false))
            }
            if n.name == words.borrow && args.count == 1 { return ast.builtinBorrow(try type(ctx.elem(t, 1).type, s, lowered: false)) }
            throw unsupported("builtin type " + name)
        }
        switch name {
        case "RawPointer": return ast.builtinType(.builtinRawPointer)
        case "Word": return ast.builtinType(.builtinWord)
        case "NativeObject": return ast.builtinType(.builtinNativeObject)
        case "BridgeObject": return ast.builtinType(.builtinBridgeObject)
        case "AnyObject", "UnknownObject": return ast.existentialType([], flags: NsilExistentialFlags.anyObject)
        case "IntLiteral": return ast.builtinType(.builtinIntegerLiteral)
        case "SILToken": return ast.builtinType(.builtinSILToken)
        case "ImplicitActor": return ast.builtinType(.builtinImplicitActor)
        case "PackIndex": return ast.builtinType(.builtinPackIndex)
        case "UnsafeValueBuffer": return ast.builtinType(.builtinUnsafeValueBuffer)
        case "RawUnsafeContinuation": return ast.builtinType(.builtinRawUnsafeContinuation)
        case "Job": return ast.builtinType(.builtinJob)
        case "Executor": return ast.builtinType(.builtinExecutor)
        case "DefaultActorStorage": return ast.builtinType(.builtinDefaultActorStorage)
        case "NonDefaultDistributedActorStorage": return ast.builtinType(.builtinNonDefaultDistributedActorStorage)
        default: break
        }
        func scalar(_ s: Substring) -> BridgedASTType? {
            if s.hasPrefix("Int"), let w = number(s.dropFirst(3)), w > 0 { return ast.builtinInteger(width: w) }
            if s.hasPrefix("FPIEEE"), let w = number(s.dropFirst(6)), [16, 32, 64, 80, 128].contains(w) { return ast.builtinFloat(width: w) }
            if s == "RawPointer" { return ast.builtinType(.builtinRawPointer) }
            return nil
        }
        if let r = scalar(name[...]) { return r }
        if name.hasPrefix("Vec"), let x = name.utf8.firstIndex(of: 0x78),
           let count = number(name[name.utf8.index(name.startIndex, offsetBy: 3)..<x]), let e = scalar(name[name.utf8.index(after: x)...]) {
            return ast.builtinVector(count: count, element: e)
        }
        throw unsupported("builtin type " + name)
    }

    // MARK: existentials

    /// `P`, `any P & Q`, `any C & ~Copyable`, `Any`, `AnyObject`.
    private func existential(_ t: StxType, _ s: SldScope) throws(SldError) -> BridgedASTType {
        var members: [BridgedASTType] = [], flags = 0, work = [t]
        while let u = work.popLast() {
            let n = ctx[u]
            switch n.kind {
            case .composition: for e in ctx.elems(u).reversed() { work.append(e.type) }
            case .tuple where n.count == 1: work.append(ctx.elem(u, 0).type)
            case .prefixed where n.name == ctx.words.any: work.append(ctx.elem(u, 0).type)
            case .inverse:
                let p = ctx[ctx.elem(u, 0).type].name
                if p == words.copyable { flags |= NsilExistentialFlags.noCopy }
                else if p == words.escapable { flags |= NsilExistentialFlags.noEscape }
                else { throw unsupported("inverse constraint " + ctx.text(u)) }
            case .name where n.count == 0 && n.name == words.any: break
            case .name where n.count == 0 && n.name == words.anyObject: flags |= NsilExistentialFlags.anyObject
            case .name, .member:
                let c = table.canonical(u)
                if c != u { work.append(c); continue }
                guard let d = try nominalDecl(u, expectProtocol: true) else { throw SldError("unknown type " + ctx.text(u)) }
                if d is ProtocolDecl {
                    var args: [BridgedASTType] = []
                    if n.kind == .name { for a in ctx.elems(u) { args.append(try type(a.type, s, lowered: false)) } }
                    members.append(ast.nominalType(d, args))
                } else { members.append(try type(u, s, lowered: false)) }
            default: throw SldError("not a constraint: " + ctx.text(u))
            }
        }
        return ast.existentialType(members.count > 1 ? canonical(members) : members, flags: flags)
    }

    /// The class first, then the protocols that no other one implies, by module and name
    /// (canonicalizeProtocols).
    private func canonical(_ members: [BridgedASTType]) -> [BridgedASTType] {
        var classes: [BridgedASTType] = [], protocols: [(type: BridgedASTType, decl: ProtocolDecl, key: (String, String))] = []
        func module(_ d: Decl) -> String {
            var d = d
            while let p = d.nsilParent?.getAs(Decl.self) { d = p }
            return String(d.nsilName)
        }
        for m in members {
            guard let p = m.node.decl.obj?.getAs(Decl.self) as? ProtocolDecl else { classes.append(m); continue }
            if protocols.contains(where: { $0.type.type == m.type }) { continue }
            protocols.append((m, p, (module(p), String(p.nsilName))))
        }
        // With arguments, `any Collection<Int> & Sequence<Int>`, all stay.
        if !protocols.contains(where: { !$0.type.node.children.isEmpty }) {
            let all = protocols
            protocols.removeAll { p in all.contains { q in q.decl.nsilInheritedProtocols.contains { $0 === p.decl } } }
        }
        return classes + protocols.sorted { $0.key < $1.key }.map { $0.type }
    }

    /// `<Self where Self : P>` for the type that opening `any P` gives.
    /// `s`: the scope around it, whose parameters can be in P's arguments.
    private func existentialScope(_ t: StxType, _ s: SldScope) throws(SldError) -> SldScope {
        if s.params.isEmpty, let known = existentialScopes[t] { return known }
        var c = t
        while ctx[c].kind == .prefixed || ctx[c].kind == .metatype || (ctx[c].kind == .tuple && ctx[c].count == 1) || ctx[c].kind == .attributed { c = ctx.elem(c, 0).type }
        let me = StxTypeElem(ctx.internType(.name, name: words.selfWord))
        var sig = [me]
        if !(ctx[c].kind == .name && ctx[c].name == words.any) { sig.append(StxTypeElem(ctx.internType(.conforms, [me, StxTypeElem(c)]))) }
        // (What can't be resolved is reported below.)
        let isGeneric = !s.params.isEmpty && (try? type(c, s, lowered: false))?.hasTypeParameter() ?? false
        let own = try scope(ctx.internType(.genericSignature, sig[...]), outside: isGeneric ? s : nil)
        if s.params.isEmpty { existentialScopes[t] = own }
        return own
    }

    /// An `@opened` type belongs to the function that opens it: hand-written SIL uses the
    /// same id in several.
    func forgetLocalTypes() {
        openedIDs = [:]
        packScopes = [:]
        for (s, k) in localTypes { s.memo[k] = nil }
        localTypes = []
    }

    /// The number of an opened type's environment.
    func openedID(_ label: StxName) -> Int {
        if let i = openedIDs[label] { return i }
        let i = names.opened.count + 1
        names.opened[i] = label
        openedIDs[label] = i
        return i
    }

    // MARK: attributes

    private func attributed(_ t: StxType, _ n: StxTypeNode, _ s: SldScope, _ lowered: Bool) throws(SldError) -> BridgedASTType {
        if ctx.functionType(t) != nil && n.name != words.blockStorage { return try function(t, s, lowered) }
        let base = ctx.elem(t, 0).type
        switch n.name {
        case words.thin, words.thick, words.objcMetatype:
            let m = try type(base, s, lowered: false), k = m.node
            guard k.kind == .metatype || k.kind == .existentialMetatype else { throw SldError("expected a metatype in " + ctx.text(t)) }
            return ast.metatype(of: k.children[0], n.name == words.thin ? .Thin : n.name == words.thick ? .Thick : .ObjC, existential: k.kind == .existentialMetatype)
        case words.weak: return ast.referenceStorage(.weakStorage, try type(base, s, lowered: lowered))
        case words.unowned: return ast.referenceStorage(.unownedStorage, try type(base, s, lowered: lowered))
        case words.unmanaged: return ast.referenceStorage(.unmanagedStorage, try type(base, s, lowered: lowered))
        case words.moveOnly: return ast.moveOnlyWrapped(try type(base, s, lowered: lowered))
        case words.blockStorage: return ast.blockStorage(try type(base, s, lowered: lowered))
        case words.dynamicSelf:
            let t = try type(base, s, lowered: false)
            if t.node.kind != .metatype { return ast.dynamicSelfType(t) }
            return ast.metatype(of: ast.dynamicSelfType(t.node.children[0]), nil)       // `@dynamic_self C.Type`
        case words.direct, words.indirect:
            let p = try type(base, s, lowered: true)
            guard p.node.kind == .silPack else { throw SldError("expected a pack in " + ctx.text(t)) }
            return ast.silPackType(p.node.children, elementsAreAddresses: n.name == words.indirect)
        case ctx.words.opened:
            // `@opened("id", any P) Self`; once `@opened("id") P`.
            let constraint = n.count > 2 ? ctx.elem(t, 2).type : base
            let own = try existentialScope(constraint, s)
            let i = n.count > 2 ? try type(base, own, lowered: false) : own.params[0]
            return ast.archetype(.opened, i, own.signature, id: openedID(ctx.elem(t, 1).label))
        case words.packElement:
            let id = openedID(ctx.elem(t, 1).label)
            guard let own = packScopes[id] else { throw SldError("no open_pack_element for " + ctx.text(t)) }
            return ast.archetype(.element, try type(base, own, lowered: false), own.signature, id: id)
        case words.escaping: return try type(base, s, lowered: lowered)
        default: throw unsupported("type attribute @" + ctx.string(n.name))
        }
    }

    // MARK: boxes

    private func box(_ t: StxType, _ args: [BridgedASTType], _ own: SldScope?, _ s: SldScope) throws(SldError) -> BridgedASTType {
        guard ctx[t].kind == .box else { throw SldError("expected a box: " + ctx.text(t)) }
        var fields: [(type: BridgedASTType, isMutable: Bool)] = []
        for e in ctx.elems(t) { fields.append((try type(e.type, own ?? s, lowered: true), e.label == ctx.words.var)) }
        if fields.count > 62 { throw unsupported("box with more than 62 fields") }
        if let own, own.params.count != args.count { throw SldError("wrong number of generic arguments for a box") }
        return ast.boxType(fields: fields, arguments: args, signature: own?.signature ?? BridgedGenericSignature())
    }

    // MARK: functions

    private func function(_ t: StxType, _ s: SldScope, _ lowered: Bool) throws(SldError) -> BridgedASTType {
        guard let f = ctx.functionType(t) else { throw SldError("expected a function type: " + ctx.text(t)) }
        let info = NsilFunctionInfo()
        var inner = s
        if !f.signature.isNone { inner = try scope(f.signature); info.invocationSignature = inner.signature }
        info.representation = try representation(f.convention)
        try functionAttributes(t, info)
        // `@callee_guaranteed` is for lowered types, wherever they are.
        if !lowered && f.callee.isEmpty {
            try lifetime(t, f.parameters.count, info)
            return try formalFunction(t, info, inner)
        }
        // Without a context there is nothing that could escape: upstream drops it.
        if info.representation != .Thick && info.representation != .Block { info.isNoEscape = false }

        if !f.substitutedSignature.isNone {
            let outer = inner
            inner = try scope(f.substitutedSignature)
            info.patternSignature = inner.signature
            info.patternSubstitutions = try substitutions(inner.signature, f.substitutions, outer, lowered: false)
        } else if !f.substitutions.isEmpty {
            info.invocationSubstitutions = try substitutions(info.invocationSignature, f.substitutions, s, lowered: false)
        }
        if !f.callee.isEmpty {
            switch ctx.string(f.callee) {
            case "callee_owned": info.calleeConvention = .Direct_Owned
            case "callee_guaranteed": info.calleeConvention = .Direct_Guaranteed
            case "callee_unowned": info.calleeConvention = .Direct_Unowned
            default: throw unsupported("callee convention " + ctx.string(f.callee))
            }
        }
        switch info.representation {
        case .Method, .ObjCMethod, .WitnessMethod, .CXXMethod, .COMMethod: info.hasSelf = true
        default: break
        }
        if !f.witnessProtocol.isNone, let p = try nominalDecl(table.canonical(f.witnessProtocol), expectProtocol: true) as? ProtocolDecl {
            info.witnessConformance = ast.abstractConformance(ast.genericParam(depth: 0, index: 0), p)
        }
        for p in f.parameters { info.parameters.append(try parameter(p, inner)) }
        for y in f.yields { info.yields.append(try parameter(y, inner)) }
        for r in f.results { info.results.append(try result(r, inner)) }
        if let e = f.error {
            // `@error @unowned E` too: the convention of an error is one word in siltext.
            let c: BridgedResultConvention = e.convention == .errorIndirect ? .Indirect : .Owned
            info.errorResult = BridgedResultInfo(try type(e.type, inner, lowered: true).canonical, c)
        }
        try lifetimes(t, info)
        return ast.silFunctionType(info)
    }

    private func representation(_ n: StxName) throws(SldError) -> NsilFunctionInfo.Representation {
        if n.isEmpty { return .Thick }
        switch ctx.string(n) {
        case "thin": return .Thin
        case "thick": return .Thick
        case "block": return .Block
        case "c": return .CFunctionPointer
        case "method": return .Method
        case "objc_method": return .ObjCMethod
        case "witness_method": return .WitnessMethod
        case "closure": return .Closure
        case "cxx_method": return .CXXMethod
        case "com_method": return .COMMethod
        case "keypath_accessor_getter": return .KeyPathAccessorGetter
        case "keypath_accessor_setter": return .KeyPathAccessorSetter
        case "keypath_accessor_equals": return .KeyPathAccessorEquals
        case "keypath_accessor_hash": return .KeyPathAccessorHash
        default: throw unsupported("calling convention " + ctx.string(n))
        }
    }

    /// The attributes in front of a function type that are not conventions.
    private func functionAttributes(_ t: StxType, _ info: NsilFunctionInfo) throws(SldError) {
        var t = t
        while true {
            let n = ctx[t]
            guard n.kind == .attributed else {
                if n.kind == .generic { t = ctx.elem(t, 1).type; continue }
                if n.kind == .substituted || (n.kind == .tuple && n.count == 1) { t = ctx.elem(t, 0).type; continue }
                if n.kind == .function && n.flags & StxTypeFlags.async != 0 { info.isAsync = true }
                return
            }
            let name = ctx.string(n.name)
            switch name {
            case "convention", "substituted", "callee_owned", "callee_guaranteed", "callee_unowned", "escaping", "autoclosure": break
            case "noescape": info.isNoEscape = true
            case "async": info.isAsync = true
            case "Sendable": info.isSendable = true
            case "pseudogeneric": info.isPseudogeneric = true
            case "unimplementable": info.isUnimplementable = true
            case "yield_once": info.coroutineKind = 1
            case "yield_many": info.coroutineKind = 2
            case "yield_once_2": info.coroutineKind = 3
            case "isolated":
                guard ctx.elem(t, 1).label == ctx.words.any else { throw unsupported("function type attribute @" + name) }
                info.hasErasedIsolation = true
            case "differentiable":
                // DifferentiabilityKind: Forward, Reverse, Normal, Linear.
                switch ctx.string(ctx.elem(t, 1).label) {
                case "": info.differentiability = 3
                case "_forward": info.differentiability = 1
                case "reverse": info.differentiability = 2
                case "_linear": info.differentiability = 4
                default: throw unsupported("kind of @differentiable")
                }
            case "caller_isolated": info.isCallerIsolated = true
            case "once": info.executionSemantics = .once
            case "callable":
                guard ctx.string(ctx.elem(t, 1).label) == "once" else { throw unsupported("function type attribute @" + name) }
                info.executionSemantics = .atMostOnce
            case "lifetime", "_lifetime": break      // in front of a formal function type
            default: throw unsupported("function type attribute @" + name)
            }
            t = ctx.elem(t, 0).type
        }
    }

    private func options(_ p: StxParameter) throws(SldError) -> UInt8 {
        var o: UInt8 = 0
        for a in p.attributes {
            switch ctx.string(a) {
            case "noDerivative": o |= 1
            case "sil_sending": o |= 2
            case "sil_isolated": o |= 4
            case "sil_implicit_leading_param": o |= 8
            case "const": o |= 16
            case "lifetime", "_lifetime": break      // lifetimes(_:_:)
            default: throw unsupported("parameter attribute @" + ctx.string(a))
            }
        }
        return o
    }

    private func parameter(_ p: StxParameter, _ s: SldScope) throws(SldError) -> BridgedParameterInfo {
        let c: BridgedArgumentConvention
        switch p.convention {
        case .unowned: c = .Direct_Unowned
        case .guaranteed: c = .Direct_Guaranteed
        case .owned: c = .Direct_Owned
        case .in: c = .Indirect_In
        case .inGuaranteed: c = .Indirect_In_Guaranteed
        case .inout: c = .Indirect_Inout
        case .inoutAliasable: c = .Indirect_InoutAliasable
        case .inCXX: c = .Indirect_In_CXX
        case .packGuaranteed: c = .Pack_Guaranteed
        case .packOwned: c = .Pack_Owned
        case .packInout: c = .Pack_Inout
        default: throw SldError("not a parameter's convention: @" + ctx.string(ctx.conventionNames[Int(p.convention.rawValue)]))
        }
        return BridgedParameterInfo(try type(p.type, s, lowered: true).canonical, c, try options(p))
    }

    private func result(_ r: StxParameter, _ s: SldScope) throws(SldError) -> BridgedResultInfo {
        let c: BridgedResultConvention
        switch r.convention {
        case .unowned: c = .Unowned
        case .owned: c = .Owned
        case .out: c = .Indirect
        case .packOut: c = .Pack
        case .autoreleased: c = .Autoreleased
        case .unownedInnerPointer: c = .UnownedInnerPointer
        case .guaranteedAddress: c = .GuaranteedAddress
        case .guaranteed: c = .Guaranteed
        case .inout: c = .Inout
        default: throw SldError("not a result's convention: @" + ctx.string(ctx.conventionNames[Int(r.convention.rawValue)]))
        }
        return BridgedResultInfo(try type(r.type, s, lowered: true).canonical, c, try options(r))
    }

    /// `@lifetime(copy 0, borrow 1)` on parameters and on the result.
    private func lifetimes(_ t: StxType, _ info: NsilFunctionInfo) throws(SldError) {
        var t = t
        while ctx[t].kind != .function {
            let n = ctx[t]
            t = ctx.elem(t, n.kind == .generic ? 1 : 0).type
        }
        let es = ctx.elems(t)
        guard let first = es.first, let last = es.last else { return }
        for (i, p) in ctx.elems(first.type).enumerated() { try lifetime(p.type, i, info) }
        // In front of the results, before the first of several too.
        try lifetime(last.type, info.parameters.count, info)
        if ctx[last.type].kind == .tuple { for r in ctx.elems(last.type) { try lifetime(r.type, info.parameters.count, info) } }
    }

    private func lifetime(_ t: StxType, _ target: Int, _ info: NsilFunctionInfo) throws(SldError) {
        var t = t
        while ctx[t].kind == .attributed {
            if ctx[t].name == words.lifetime || ctx[t].name == words._lifetime {
                var d = BridgedLifetimeDependenceInfo(), kind = ""
                d.targetIndex = target
                for e in ctx.elems(t).dropFirst() {
                    let w = ctx.string(e.label)
                    switch w {
                    case "immortal": d.hasImmortalSpecifier = true
                    case "captures": d.hasCaptures = true
                    case "copy", "borrow", "address", "address_for_deps": kind = w
                    default:
                        var i = 0
                        for c in w.utf8 { guard c >= 0x30 && c <= 0x39 && i < 100_000 else { throw unsupported("lifetime dependence on " + w) }; i = i * 10 + Int(c) - 0x30 }
                        switch kind {
                        case "copy": d.inherit.append(i)
                        case "borrow": d.scope.append(i)
                        case "address": d.scope.append(i); d.addressable.append(i)
                        case "address_for_deps": d.scope.append(i); d.conditionallyAddressable.append(i)
                        default: throw SldError("expected a kind of lifetime dependence")
                        }
                    }
                }
                info.lifetimes.append(d)
            }
            t = ctx.elem(t, 0).type
        }
    }

    /// `(inout Int, String) async throws(E) -> R` as the source has it.
    private func formalFunction(_ t: StxType, _ info: NsilFunctionInfo, _ s: SldScope) throws(SldError) -> BridgedASTType {
        var t = t
        while ctx[t].kind != .function { t = ctx.elem(t, ctx[t].kind == .generic ? 1 : 0).type }
        let n = ctx[t], es = Array(ctx.elems(t))
        if n.flags & (StxTypeFlags.throwing | StxTypeFlags.rethrows | StxTypeFlags.typedThrows) != 0 { info.isThrowing = true }
        if n.flags & StxTypeFlags.typedThrows != 0 {
            info.errorResult = BridgedResultInfo(try type(es[1].type, s, lowered: false).canonical, .Owned)
        }
        if n.flags & StxTypeFlags.yields != 0 {
            info.coroutineKind = 1
            for e in ctx.elems(es[es.count - 2].type) {
                let isInout = ctx[e.type].kind == .prefixed && ctx[e.type].name == ctx.words.inout
                let t = isInout ? ctx.elem(e.type, 0).type : e.type
                info.yields.append(BridgedParameterInfo(try type(t, s, lowered: false).canonical, isInout ? .Indirect_Inout : .Direct_Unowned))
            }
        }
        var params: [BridgedASTType] = [], modified: [BridgedParameterInfo] = [], isModified = false
        for e in ctx.elems(es[0].type) {
            var p = e.type, c = BridgedArgumentConvention.Direct_Unowned, o: UInt8 = 0
            while ctx[p].kind == .prefixed {
                let w = ctx[p].name
                if w == ctx.words.inout { c = .Indirect_Inout }
                else if w == ctx.words.__owned { c = .Direct_Owned } else if w == ctx.words.__shared { c = .Direct_Guaranteed }
                else if w == ctx.words.consuming { c = .Direct_Owned; o |= 32 }     // the same, spelled the new way
                else if w == ctx.words.borrowing { c = .Direct_Guaranteed; o |= 32 }
                else if w == ctx.words.isolated { o |= 4 } else if w == ctx.words.sending { o |= 2 }
                else if w == ctx.words._const { o |= 16 } else { break }
                p = ctx.elem(p, 0).type
            }
            var x = p == e.type ? try element(e, s, false) : try type(p, s, lowered: false)
            if x.node.kind == .function && !isEscaping(p) { x = notEscaping(x) }
            params.append(x)
            modified.append(BridgedParameterInfo(x.canonical, c, o))
            if p != e.type { isModified = true }
        }
        // What the types alone don't say.
        if isModified { info.parameters = modified }
        return ast.functionType(parameters: params, result: try type(es[es.count - 1].type, s, lowered: false), info)
    }

    /// A parameter that is a function doesn't escape unless it says `@escaping`.
    private func isEscaping(_ t: StxType) -> Bool {
        var t = t
        while ctx[t].kind == .attributed {
            if ctx[t].name == words.escaping { return true }
            t = ctx.elem(t, 0).type
        }
        return false
    }
    private func notEscaping(_ t: BridgedASTType) -> BridgedASTType {
        let c = t.node.function!.copy()
        c.isNoEscape = true
        return ast.functionType(parameters: Array(t.node.children.dropLast()), result: t.node.children[t.node.children.count - 1], c)
    }

    // MARK: substitutions

    /// `<A, B>` for the parameters of a signature; conformances are looked up.
    func substitutions(_ sig: BridgedGenericSignature, _ args: [StxType], _ s: SldScope, lowered: Bool) throws(SldError) -> BridgedSubstitutionMap {
        let params = sig.isNull ? [] : sig.node.params
        guard params.count == args.count else { throw SldError("wrong number of substitutions") }
        var types: [BridgedASTType] = []
        for a in args { types.append(try type(a, s, lowered: lowered)) }
        return ast.substitutionMap(sig, types)
    }
}
