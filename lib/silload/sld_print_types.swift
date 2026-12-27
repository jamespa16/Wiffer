// NativeSIL's types, signatures and declaration references as siltext's (the rules of
// ASTPrinter.cpp and SILDeclRef::print). NativeSIL has only canonical types: `[Int]` and
// `Int?` come back as `Array<Int>` and `Optional<Int>`, as upstream prints them everywhere
// but in the interface types of declarations.

/// Which names a type's own generic parameters get. An archetype of the function has the
/// function's names everywhere.
enum SldNaming: Int {
    /// `τ_0_0`
    case positions
    /// The function's: in its own type.
    case function
    /// Those of the declaration whose interface type this is.
    case declaration
}

struct SldPrintWords {
    let `let`, `var`, convention, substituted, opened, packElement, lifetime, selfWord, any, each, `repeat`, isolated, builtin: StxName
    init(_ c: StxContext) {
        `let` = c.intern("let"); `var` = c.intern("var"); convention = c.intern("convention"); substituted = c.intern("substituted")
        opened = c.intern("opened"); packElement = c.intern("pack_element"); lifetime = c.intern("lifetime")
        selfWord = c.intern("Self"); any = c.intern("any"); each = c.intern("each"); `repeat` = c.intern("repeat")
        isolated = c.intern("isolated"); builtin = c.intern("Builtin")
    }
}

/// What the lexer takes for a keyword (TokenKinds.def), but for `init`.
private let sldKeywords: [StaticString] = [
    "associatedtype", "class", "deinit", "enum", "extension", "func", "import", "inout", "let", "operator", "precedencegroup",
    "protocol", "struct", "subscript", "typealias", "var", "fileprivate", "internal", "private", "public", "static", "defer",
    "if", "guard", "do", "repeat", "else", "for", "in", "while", "return", "break", "continue", "fallthrough", "switch", "case",
    "default", "where", "catch", "throw", "as", "Any", "false", "is", "nil", "rethrows", "super", "self", "Self", "true", "try",
    "throws", "undef", "sil", "sil_stage", "sil_vtable", "sil_global", "sil_witness_table", "sil_default_witness_table",
    "sil_differentiability_witness", "sil_coverage_map", "sil_scope", "sil_property", "sil_moveonlydeinit",
    "sil_default_override_table",
]

extension SldPrinter {
    // MARK: building

    func name(_ s: BridgedStringRef) -> StxName {
        guard let p = s.data, s.count > 0 else { return .none }
        return ctx.intern(UnsafeBufferPointer(start: p, count: s.count))
    }
    private func simple(_ n: StxName) -> StxType { ctx.internType(.name, name: n) }
    private func simple(_ n: String) -> StxType { ctx.internType(.name, name: ctx.intern(n)) }
    private func one(_ k: StxTypeKind, _ t: StxType, name: StxName = .none) -> StxType { ctx.internType(k, name: name, [StxTypeElem(t)]) }
    private func parens(_ t: StxType) -> StxType { one(.tuple, t) }
    private func word(_ s: StaticString, _ flags: UInt8 = 0) -> StxTypeElem { StxTypeElem(label: ctx.intern(s), flags: flags) }
    /// `@name(arguments) t`
    private func attributed(_ t: StxType, _ n: StaticString, _ arguments: [StxTypeElem] = []) -> StxType {
        ctx.internType(.attributed, name: ctx.intern(n), ([StxTypeElem(t)] + arguments)[...])
    }

    /// Sets the names that `naming` stands for. A name that is there already gets a number.
    func setNames(_ list: [swift.Identifier], of signature: BridgedGenericSignature, _ naming: SldNaming) {
        if parameterNames[naming.rawValue].isEmpty && list.isEmpty { return }
        memo[naming.rawValue].removeAll(keepingCapacity: true)
        // Archetypes have the function's names whoever mentions them.
        if naming == .function { memo[0].removeAll(keepingCapacity: true); memo[2].removeAll(keepingCapacity: true) }
        parameterNames[naming.rawValue] = [:]
        if signature.isNull { return }
        var used: Set<StxName> = [], counter = 1
        for (p, n) in zip(signature.node.params, list) {
            let base = name(n.str())
            if base.isEmpty { continue }
            var unique = base
            while !used.insert(unique).inserted { unique = ctx.intern(Array(ctx.bytes(base)) + Array(String(counter).utf8)); counter += 1 }
            parameterNames[naming.rawValue][Self.key(p.node)] = unique
        }
    }
    private static func key(_ n: NsilTypeNode) -> Int { n.a << 24 | n.b }

    // MARK: types

    func type(_ t: BridgedType, _ s: SldNaming = .positions) -> StxSILType { StxSILType(type(t.ast, s), isAddress: t.isAddress()) }
    func type(_ t: BridgedCanType, _ s: SldNaming) -> StxType { type(t.getRawType(), s) }

    /// Recursion is bounded by NsilASTContext.maxTypeDepth.
    func type(_ t: BridgedASTType, _ s: SldNaming = .positions) -> StxType {
        guard let p = t.type else { return simple("<null type>") }
        if let r = memo[s.rawValue][p] { return r }
        let r = make(t.node, s)
        memo[s.rawValue][p] = r
        return r
    }

    private func make(_ n: NsilTypeNode, _ s: SldNaming) -> StxType {
        func child(_ i: Int) -> StxType { type(n.children[i], s) }
        func builtin(_ name: String, _ args: [StxType] = []) -> StxType {
            ctx.internType(.member, name: ctx.intern(name), ([StxTypeElem(simple(words.builtin))] + args.map { StxTypeElem($0) })[...])
        }
        switch n.kind {
        case .error: return simple("<<error type>>")
        case .builtinInteger: return builtin("Int" + String(n.a))
        case .builtinIntegerLiteral: return builtin("IntLiteral")
        case .builtinWord: return builtin("Word")
        case .builtinFloat: return builtin("FPIEEE" + String(n.a))
        case .builtinRawPointer: return builtin("RawPointer")
        case .builtinNativeObject: return builtin("NativeObject")
        case .builtinBridgeObject: return builtin("BridgeObject")
        case .builtinUnsafeValueBuffer: return builtin("UnsafeValueBuffer")
        case .builtinRawUnsafeContinuation: return builtin("RawUnsafeContinuation")
        case .builtinJob: return builtin("Job")
        case .builtinExecutor: return builtin("Executor")
        case .builtinDefaultActorStorage: return builtin("DefaultActorStorage")
        case .builtinNonDefaultDistributedActorStorage: return builtin("NonDefaultDistributedActorStorage")
        case .builtinPackIndex: return builtin("PackIndex")
        case .builtinSILToken: return builtin("SILToken")
        case .builtinImplicitActor: return builtin("ImplicitActor")
        case .builtinVector: return builtin("Vec" + String(n.a) + "x" + String(nsilDescribe(n.children[0]).dropFirst(8)))
        case .builtinFixedArray: return builtin("FixedArray", [child(0), child(1)])
        case .builtinBorrow: return builtin("Borrow", [child(0)])
        case .nominal: return nominal(n.decl.decl, n.children, s)
        case .tuple:
            var es: [StxTypeElem] = []
            for i in 0..<n.children.count {
                var label = i < n.labels.count ? name(n.labels[i].str()) : .none
                if n.children.count == 1 && label.isEmpty && n.children[0].node.kind != .packExpansion { label = ctx.intern("_") }
                es.append(StxTypeElem(label: label, type: child(i)))
            }
            return ctx.internType(.tuple, es[...])
        case .function: return formalFunction(n, s)
        case .silFunction: return function(n.function!, s)
        case .metatype, .existentialMetatype:
            var r: StxType
            if n.kind == .existentialMetatype {
                // `any (P & Q).Type`; only the outermost says `any`.
                var levels = 0, i = n.children[0]
                while i.node.kind == .existentialMetatype { levels += 1; i = i.node.children[0] }
                r = i.node.kind == .existential ? constraint(i.node, s) : type(i, s)
                if ctx[r].kind == .composition || ctx[r].kind == .inverse { r = parens(r) }
                for _ in 0...levels { r = one(.metatype, r) }
                r = ctx.internType(.prefixed, name: words.any, [StxTypeElem(r)])
            } else {
                let i = n.children[0].node
                if i.kind == .existential {
                    // `(any Any).Type`, though the value's type is only `Any`.
                    r = parens(one(.prefixed, constraint(i, s), name: words.any))
                } else { r = parenthesised(n.children[0], s) }
                r = one(.metatype, r)
            }
            switch n.a {
            case 1: return attributed(r, "thin")
            case 2: return attributed(r, "thick")
            case 3: return attributed(r, "objc_metatype")
            default: return r
            }
        case .existential:
            let c = constraint(n, s)
            if n.children.isEmpty && n.a & ~NsilExistentialFlags.anyObject == 0 { return c }       // Any, AnyObject
            return one(.prefixed, c, name: words.any)
        case .dynamicSelf: return attributed(child(0), "dynamic_self")
        case .archetype: return archetype(n)
        case .genericParam:
            var r: StxType
            if let known = parameterNames[s.rawValue][Self.key(n)] { r = simple(known) } else { r = simple("τ_" + String(n.a) + "_" + String(n.b)) }
            if n.c == Int(swift.GenericTypeParamKind.pack.rawValue) { r = one(.prefixed, r, name: words.each) }
            return r
        case .dependentMember:
            var base = child(0)
            if ctx[base].kind == .prefixed { base = parens(base) }
            return ctx.internType(.member, name: name(n.name.str()), [StxTypeElem(base)])
        case .box: return box(n, s)
        case .weakStorage: return attributed(child(0), "sil_weak")
        case .unownedStorage: return attributed(child(0), "sil_unowned")
        case .unmanagedStorage: return attributed(child(0), "sil_unmanaged")
        case .pack, .silPack:
            let r = ctx.internType(.pack, n.children.map { StxTypeElem(type($0, s)) }[...])
            return n.kind == .silPack && n.a != 1 ? attributed(r, "direct") : r
        case .packExpansion: return one(.prefixed, child(0), name: words.repeat)
        case .integer: return ctx.internType(.integer, name: ctx.intern(String(n.a)))
        case .moveOnlyWrapped: return attributed(parenthesised(n.children[0], s), "moveOnly")
        case .blockStorage: return attributed(child(0), "block_storage")
        }
    }

    private func isUnnamed(_ t: StxType) -> Bool { ctx[t].kind == .name && ctx.bytes(ctx[t].name).starts(with: [0xcf, 0x84, 0x5f]) }     // τ_
    /// Of the function that is being printed.
    private var hasNamedParameter: Bool {
        parameterNames[SldNaming.function.rawValue].values.contains { !ctx.bytes($0).starts(with: [0xcf, 0x84, 0x5f]) }
    }

    /// In parentheses if the type is more than a name (TypeBase::hasSimpleTypeRepr).
    private func parenthesised(_ t: BridgedASTType, _ s: SldNaming) -> StxType {
        let r = type(t, s), n = t.node
        switch n.kind {
        case .function, .silFunction, .packExpansion: return parens(r)
        case .existential, .existentialMetatype: return ctx[r].kind == .prefixed ? parens(r) : r
        case .archetype:
            // `(@opened(1, any P) Self).Type`
            let k = NsilArchetypeKind(rawValue: n.a)
            return k == .opened || k == .element || ctx[r].kind == .prefixed ? parens(r) : r
        case .genericParam: return ctx[r].kind == .prefixed ? parens(r) : r
        default: return r
        }
    }

    /// `P & AnyObject & ~Copyable`
    private func constraint(_ n: NsilTypeNode, _ s: SldNaming) -> StxType {
        var parts = n.children.map { StxTypeElem(type($0, s)) }
        if n.a & NsilExistentialFlags.anyObject != 0 { parts.append(StxTypeElem(simple("AnyObject"))) }
        if n.a & NsilExistentialFlags.noCopy != 0 { parts.append(StxTypeElem(one(.inverse, simple("Copyable")))) }
        if n.a & NsilExistentialFlags.noEscape != 0 { parts.append(StxTypeElem(one(.inverse, simple("Escapable")))) }
        if parts.isEmpty { return simple("Any") }
        return parts.count == 1 ? parts[0].type : ctx.internType(.composition, parts[...])
    }

    /// `Outer<A>.Inner<B>`: the arguments go to the types that have the parameters.
    private func nominal(_ d: Decl?, _ args: [BridgedASTType], _ s: SldNaming) -> StxType {
        guard let d else { return simple("<<no declaration>>") }
        func arguments(_ list: ArraySlice<BridgedASTType>) -> [StxTypeElem] {
            var out: [StxTypeElem] = []
            for a in list {
                // The argument for `each T` is spread out.
                if a.node.kind == .pack { for x in a.node.children { out.append(StxTypeElem(type(x, s))) } } else { out.append(StxTypeElem(type(a, s))) }
            }
            return out
        }
        let n = name(d.nsilName)
        guard let outer = d.nsilParent?.getAs(Decl.self) as? NominalTypeDecl else { return ctx.internType(.name, name: n, arguments(args[...])[...]) }
        let own = (d as? NominalTypeDecl)?.nsilOwnGenericParamCount ?? 0
        let split = own < 0 ? 0 : max(0, args.count - own)
        return ctx.internType(.member, name: n, ([StxTypeElem(nominal(outer, Array(args[..<split]), s))] + arguments(args[split...]))[...])
    }

    private func archetype(_ n: NsilTypeNode) -> StxType {
        switch NsilArchetypeKind(rawValue: n.a) {
        case .opened:
            var es = [StxTypeElem(label: environmentName(n.b))]
            es.append(StxTypeElem(label: .none, type: openedExistential(n.signature), flags: StxElemFlags.comma))
            var path: [StxName] = [], t = n.children[0].node
            while t.kind == .dependentMember { path.append(name(t.name.str())); t = t.children[0].node }
            var r = attributed(simple(words.selfWord), "opened", es)
            if !path.isEmpty { r = parens(r) }
            for p in path.reversed() { r = ctx.internType(.member, name: p, [StxTypeElem(r)]) }
            return r
        case .element:
            let old = parameterNames[SldNaming.declaration.rawValue], kept = memo[SldNaming.declaration.rawValue]
            parameterNames[SldNaming.declaration.rawValue] = [:]
            memo[SldNaming.declaration.rawValue] = [:]
            enterPack(n.b, n.signature)
            let r = attributed(type(n.children[0], .declaration), "pack_element", [StxTypeElem(label: environmentName(n.b))])
            parameterNames[SldNaming.declaration.rawValue] = old
            memo[SldNaming.declaration.rawValue] = kept
            return r
        case .opaque: return one(.prefixed, type(n.children[0], .function), name: ctx.intern("some"))
        default:
            let r = type(n.children[0], .function)
            // `(τ_0_1).Iterator`: a parameter without a name next to one with a name is `some P`.
            // In signatures it has no parentheses.
            var names: [StxName] = [], base = r
            while ctx[base].kind == .member && ctx[base].count == 1 { names.append(ctx[base].name); base = ctx.elem(base, 0).type }
            if names.isEmpty || !isUnnamed(base) || !hasNamedParameter { return r }
            return names.reversed().reduce(parens(base)) { ctx.internType(.member, name: $1, [StxTypeElem($0)]) }
        }
    }

    /// The number of an opened environment. Those that passes make are above all others.
    func environmentName(_ id: Int) -> StxName { names.opened[id] ?? ctx.intern(String(id)) }

    /// The names in the signature of an open_pack_element.
    func enterPack(_ id: Int, _ g: BridgedGenericSignature) {
        setNames((names.packParameters[module.ast.environmentOrigins[id] ?? id] ?? []).map { module.ast.identifier(ctx.string($0)) }, of: g, .declaration)
    }

    /// `any P & Q` from `<Self where Self : P, Self : Q>`.
    private func openedExistential(_ g: BridgedGenericSignature) -> StxType {
        // `AnyObject` comes after the protocols, wherever the signature has it.
        var parts: [StxTypeElem] = [], last: [StxTypeElem] = [], isPlain = true
        for r in g.isNull ? [] : g.requirements {
            switch r {
            case .conformance(let t, let p) where t.node.kind == .genericParam:
                isPlain = false
                // `any P<Int>`: the arguments are same-type requirements on the primary types.
                var args: [StxTypeElem] = []
                for q in g.requirements {
                    if case .sameType(let m, let u) = q, m.node.kind == .dependentMember, m.node.children[0].node.kind == .genericParam { args.append(StxTypeElem(type(u))) }
                }
                let n = nominal(p, [], .positions)
                parts.append(StxTypeElem(args.isEmpty ? n : ctx.internType(.name, name: ctx[n].name, args[...])))
            case .superclass(_, let c): isPlain = false; parts.append(StxTypeElem(type(c)))
            case .layout(_, let n, _):
                if n.isEmpty { last.insert(StxTypeElem(simple("AnyObject")), at: 0); continue }
                let b = String(n.str())
                if b.hasPrefix("~") { isPlain = false; last.append(StxTypeElem(one(.inverse, simple(String(b.dropFirst()))))) } else { isPlain = false; parts.append(StxTypeElem(simple(b))) }
            default: break
            }
        }
        parts += last
        if parts.isEmpty { return simple("Any") }
        let c = parts.count == 1 ? parts[0].type : ctx.internType(.composition, parts[...])
        return isPlain ? c : one(.prefixed, c, name: words.any)
    }

    private func box(_ n: NsilTypeNode, _ s: SldNaming) -> StxType {
        let own: SldNaming = n.signature.isNull ? s : .positions
        var es: [StxTypeElem] = []
        for i in 0..<n.b { es.append(StxTypeElem(label: i < 62 && n.a >> i & 1 != 0 ? words.var : words.let, type: type(n.children[i], own))) }
        var r = ctx.internType(.box, es[...])
        if !n.signature.isNull { r = generic(n.signature, r, .positions) }
        let args = n.children[n.b...].map { StxTypeElem(type($0, s)) }
        return args.isEmpty ? r : ctx.internType(.boxArguments, ([StxTypeElem(r)] + args)[...])
    }

    // MARK: signatures

    private func generic(_ g: BridgedGenericSignature, _ t: StxType, _ s: SldNaming) -> StxType {
        ctx.internType(.generic, [StxTypeElem(signature(g, s)), StxTypeElem(t)])
    }

    /// `<A where A : P><B where B : Q>`: one list per depth.
    func signature(_ g: BridgedGenericSignature, _ s: SldNaming) -> StxType {
        if g.isNull { return .none }
        var levels: [[StxTypeElem]] = [], depth = -1
        for p in g.node.params {
            let n = p.node
            if n.a != depth { levels.append([]); depth = n.a }
            var t = type(p, s)
            if n.c == Int(swift.GenericTypeParamKind.value.rawValue) { t = one(.valueParameter, simple("Int"), name: ctx[t].name) }
            levels[levels.count - 1].append(StxTypeElem(t))
        }
        if levels.isEmpty { levels.append([]) }
        let first = g.node.params.first?.node.a ?? 0
        for r in g.requirements {
            var depth = -1
            func note(_ t: BridgedASTType) { module.ast.forEachLeaf(t) { if $0.node.kind == .genericParam { depth = max(depth, $0.node.a) } } }
            switch r {
            case .conformance(let t, _), .layout(let t, _, _): note(t)
            case .superclass(let t, let u), .sameType(let t, let u): note(t); note(u)
            }
            // With the parameters of its depth (getDepthOfRequirement).
            levels[min(max(0, depth - first), levels.count - 1)].append(StxTypeElem(requirement(r, s)))
        }
        var out = ctx.internType(.genericSignature, levels[0][...])
        for l in levels.dropFirst() { out = ctx.internType(.generic, [StxTypeElem(out), StxTypeElem(ctx.internType(.genericSignature, l[...]))]) }
        return out
    }

    private func requirement(_ r: NsilRequirement, _ s: SldNaming) -> StxType {
        func pair(_ k: StxTypeKind, _ a: BridgedASTType, _ b: StxType) -> StxType { ctx.internType(k, [StxTypeElem(type(a, s)), StxTypeElem(b)]) }
        switch r {
        case .conformance(let t, let p): return pair(.conforms, t, nominal(p, [], s))
        case .superclass(let t, let c): return pair(.conforms, t, type(c, s))
        case .sameType(let t, let u): return pair(.sameType, t, type(u, s))
        case .layout(let t, let n, _):
            let b = n.isEmpty ? "AnyObject" : String(n.str())
            return pair(.conforms, t, b.hasPrefix("~") ? one(.inverse, simple(String(b.dropFirst()))) : simple(b))
        }
    }

    // MARK: functions

    private func differentiable(_ f: NsilFunctionInfo, _ t: StxType) -> StxType {
        switch f.differentiability {
        case 0: return t
        case 1: return attributed(t, "differentiable", [word("_forward")])
        case 2: return attributed(t, "differentiable", [word("reverse")])
        case 4: return attributed(t, "differentiable", [word("_linear")])
        default: return attributed(t, "differentiable")
        }
    }
    private func semantics(_ f: NsilFunctionInfo, _ t: StxType) -> StxType {
        switch f.executionSemantics {
        case nil: return t
        case .once?: return attributed(t, "once")
        case .atMostOnce?: return attributed(t, "callable", [word("once")])
        }
    }

    private func convention(_ f: NsilFunctionInfo, _ t: StxType, _ s: SldNaming) -> StxType {
        let n: StaticString
        switch f.representation {
        case .Thick: return t
        case .Thin: n = "thin"
        case .Block: n = "block"
        case .CFunctionPointer: n = "c"
        case .Method: n = "method"
        case .ObjCMethod: n = "objc_method"
        case .CXXMethod: n = "cxx_method"
        case .COMMethod: n = "com_method"
        case .Closure: n = "closure"
        case .KeyPathAccessorGetter: n = "keypath_accessor_getter"
        case .KeyPathAccessorSetter: n = "keypath_accessor_setter"
        case .KeyPathAccessorEquals: n = "keypath_accessor_equals"
        case .KeyPathAccessorHash: n = "keypath_accessor_hash"
        case .WitnessMethod:
            guard f.witnessConformance.isValid() else { n = "witness_method"; break }
            return attributed(t, "convention", [word("witness_method", StxElemFlags.colon), StxTypeElem(nominal(f.witnessConformance.node.proto, [], s))])
        }
        return attributed(t, "convention", [word(n)])
    }

    /// `@lifetime(copy 0, borrow 1)`
    private func lifetime(_ d: BridgedLifetimeDependenceInfo, _ t: StxType) -> StxType {
        var es: [StxTypeElem] = []
        func add(_ kind: StaticString, _ more: StaticString?, _ i: Int?) {
            es.append(word(kind, es.isEmpty ? 0 : StxElemFlags.comma))
            if let more { es.append(word(more)) }
            if let i { es.append(StxTypeElem(label: ctx.intern(String(i)))) }
        }
        if d.hasImmortalSpecifier { add("immortal", nil, nil) }
        if d.hasCaptures { add("captures", nil, nil) }
        for i in d.inherit { add("copy", nil, i) }
        for i in d.scope { add("borrow", d.addressable.contains(i) ? "address" : d.conditionallyAddressable.contains(i) ? "address_for_deps" : nil, i) }
        return ctx.internType(.attributed, name: words.lifetime, ([StxTypeElem(t)] + es)[...])
    }

    private func function(_ f: NsilFunctionInfo, _ outer: SldNaming) -> StxType {
        let isPattern = !f.patternSignature.isNull
        // A substituted type's parts are in terms of its own parameters.
        let s: SldNaming = isPattern ? .positions : outer
        func parameter(_ p: BridgedParameterInfo, _ index: Int?) -> StxType {
            var t = type(p.type, s)
            let c: StaticString?
            switch p.convention {
            case .Direct_Unowned: c = nil
            case .Direct_Guaranteed: c = "guaranteed"
            case .Direct_Owned: c = "owned"
            case .Indirect_In: c = "in"
            case .Indirect_In_Guaranteed: c = "in_guaranteed"
            case .Indirect_Inout: c = "inout"
            case .Indirect_InoutAliasable: c = "inout_aliasable"
            case .Indirect_In_CXX: c = "in_cxx"
            case .Pack_Guaranteed: c = "pack_guaranteed"
            case .Pack_Owned: c = "pack_owned"
            case .Pack_Inout: c = "pack_inout"
            case .Indirect_Out: c = "out"
            case .Pack_Out: c = "pack_out"
            }
            if let c { t = attributed(t, c) }
            if p.options & 8 != 0 { t = attributed(t, "sil_implicit_leading_param") }
            if let index, let d = f.lifetimes.first(where: { $0.targetIndex == index }) { t = lifetime(d, t) }
            if p.options & 16 != 0 { t = attributed(t, "const") }
            if p.options & 4 != 0 { t = attributed(t, "sil_isolated") }
            if p.options & 2 != 0 { t = attributed(t, "sil_sending") }
            if p.options & 1 != 0 { t = attributed(t, "noDerivative") }
            return t
        }
        func result(_ r: BridgedResultInfo) -> StxType {
            var t = type(r.type, s)
            let c: StaticString?
            switch r.convention {
            case .Indirect: c = "out"
            case .Owned: c = "owned"
            case .Unowned: c = nil
            case .UnownedInnerPointer: c = "unowned_inner_pointer"
            case .Autoreleased: c = "autoreleased"
            case .Pack: c = "pack_out"
            case .GuaranteedAddress: c = "guaranteed_address"
            case .Guaranteed: c = "guaranteed"
            case .Inout: c = "inout"
            }
            if let c { t = attributed(t, c) }
            if r.options & 2 != 0 { t = attributed(t, "sil_sending") }
            if r.options & 1 != 0 { t = attributed(t, "noDerivative") }
            return t
        }
        var params: [StxTypeElem] = [], out: [StxTypeElem] = [], last: BridgedCanType? = nil
        for (i, p) in f.parameters.enumerated() { params.append(StxTypeElem(parameter(p, i))) }
        for y in f.yields { out.append(StxTypeElem(attributed(parameter(y, nil), "yields"))); last = y.type }
        for r in f.results { out.append(StxTypeElem(result(r))); last = r.type }
        if let e = f.errorResult { out.append(StxTypeElem(attributed(type(e.type, s), e.convention == .Indirect ? "error_indirect" : e.convention == .Unowned ? "error_unowned" : "error"))); last = e.type }
        let isSubstituted = isPattern || !f.invocationSubstitutions.isEmpty()
        var r = out.count == 1 && !(isSubstituted && last!.node.kind == .silFunction) ? out[0].type : ctx.internType(.tuple, out[...])
        if let d = f.lifetimes.first(where: { $0.targetIndex == f.parameters.count }) { r = lifetime(d, r) }

        var t = ctx.internType(.function, [StxTypeElem(ctx.internType(.tuple, params[...])), StxTypeElem(r)])
        func substituted(_ m: BridgedSubstitutionMap) { t = ctx.internType(.substituted, ([StxTypeElem(t)] + m.replacements.map { StxTypeElem(type($0, outer)) })[...]) }
        if isPattern {
            substituted(f.patternSubstitutions)
            t = attributed(generic(f.patternSignature, t, .positions), "substituted")
        } else if !f.invocationSubstitutions.isEmpty() { substituted(f.invocationSubstitutions) }
        if !f.invocationSignature.isNull { t = generic(f.invocationSignature, t, outer) }

        switch f.calleeConvention {
        case .Direct_Owned: t = attributed(t, "callee_owned")
        case .Direct_Guaranteed: t = attributed(t, "callee_guaranteed")
        default: break
        }
        t = semantics(f, t)
        if f.isAsync { t = attributed(t, "async") }
        if f.isSendable { t = attributed(t, "Sendable") }
        if f.isNoEscape { t = attributed(t, "noescape") }
        if f.isPseudogeneric { t = attributed(t, "pseudogeneric") }
        if f.isUnimplementable { t = attributed(t, "unimplementable") }
        if f.hasErasedIsolation { t = attributed(t, "isolated", [StxTypeElem(label: words.any)]) }
        if f.isCallerIsolated { t = attributed(t, "caller_isolated") }
        t = differentiable(f, convention(f, t, outer))
        switch f.coroutineKind {
        case 1: return attributed(t, "yield_once")
        case 2: return attributed(t, "yield_many")
        case 3: return attributed(t, "yield_once_2")
        default: return t
        }
    }

    /// `(inout Int, String) async throws(E) -> R`
    private func formalFunction(_ n: NsilTypeNode, _ s: SldNaming) -> StxType {
        let f = n.function!, count = n.children.count - 1
        var params: [StxTypeElem] = [], flags: UInt8 = 0
        for i in 0..<count {
            var t = type(n.children[i], s)
            if let p = n.children[i].node.function, n.children[i].node.kind == .function, !p.isNoEscape { t = attributed(t, "escaping") }
            if i < f.parameters.count {
                let p = f.parameters[i]
                switch p.convention {
                case .Indirect_Inout: t = one(.prefixed, t, name: ctx.words.inout)
                case .Direct_Owned: t = one(.prefixed, t, name: p.options & 32 != 0 ? ctx.words.consuming : ctx.words.__owned)
                case .Direct_Guaranteed: t = one(.prefixed, t, name: p.options & 32 != 0 ? ctx.words.borrowing : ctx.words.__shared)
                default: break
                }
                if p.options & 2 != 0 { t = one(.prefixed, t, name: ctx.words.sending) }
                if p.options & 4 != 0 { t = one(.prefixed, t, name: ctx.words.isolated) }
                if p.options & 16 != 0 { t = one(.prefixed, t, name: ctx.words._const) }
            }
            params.append(StxTypeElem(t))
        }
        var es = [StxTypeElem(ctx.internType(.tuple, params[...]))]
        if f.isAsync { flags |= StxTypeFlags.async }
        if f.isThrowing { flags |= StxTypeFlags.throwing }
        if let e = f.errorResult { flags |= StxTypeFlags.typedThrows; es.append(StxTypeElem(type(e.type, s))) }
        if !f.yields.isEmpty {
            flags |= StxTypeFlags.yields
            es.append(StxTypeElem(ctx.internType(.tuple, f.yields.map {
                let t = type($0.type, s)
                return StxTypeElem($0.convention == .Indirect_Inout ? one(.prefixed, t, name: ctx.words.inout) : t)
            }[...])))
        }
        es.append(StxTypeElem(type(n.children[count], s)))
        var t = ctx.internType(.function, flags: flags, es[...])
        if !f.invocationSignature.isNull { t = generic(f.invocationSignature, t, s) }
        t = convention(f, t, s)
        if f.coroutineKind != 0 { t = attributed(t, "yield_once") }
        t = semantics(f, t)
        // #BorrowingIteratorProtocol.nextSpan : (inout Self) -> @lifetime(copy 1) (Int) -> Span<Self.Element>
        if let d = f.lifetimes.first(where: { $0.targetIndex == count }) { t = lifetime(d, t) }
        if f.isSendable { t = attributed(t, "Sendable") }
        if f.isCallerIsolated { t = ctx.internType(.prefixed, name: ctx.intern("nonisolated"), [StxTypeElem(t), word("nonsending")]) }
        if f.hasErasedIsolation { t = attributed(t, "isolated", [StxTypeElem(label: words.any)]) }
        return differentiable(f, t)
    }

    // MARK: declaration references

    /// `#Outer.Inner.name`: the path's components.
    private func path(_ d: Decl, _ es: inout [StxTypeElem]) {
        if let p = d.nsilParent?.getAs(Decl.self) as? NominalTypeDecl { path(p, &es) }
        let n = name(d.nsilName), b = ctx.bytes(n)
        var flags = StxElemFlags.path
        if d.nsilFlags.contains(.isLocal) {
            es.append(StxTypeElem(label: ctx.intern("<abstract function>"), flags: StxElemFlags.path))
            flags |= StxElemFlags.joined
        }
        if let c = b.first, !StxParser.isIdent(c), c != 0x3c || b.count < 2 || !StxParser.isIdent(b[b.startIndex + 1]) { flags |= StxElemFlags.string }
        else if isKeyword(n), !(d is NominalTypeDecl), !(d is ConstructorDecl), !(d is DestructorDecl), !isSubscript(d, n) { flags |= StxElemFlags.labelEscaped }
        es.append(StxTypeElem(label: n, flags: flags))
    }
    private func isSubscript(_ d: Decl, _ n: StxName) -> Bool {
        let s: StaticString = "subscript"
        return !(d is EnumElementDecl) && ctx.bytes(n).elementsEqual(UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount))
    }
    private func isKeyword(_ n: StxName) -> Bool {
        let b = ctx.bytes(n)
        for k in sldKeywords where k.utf8CodeUnitCount == b.count && b.elementsEqual(UnsafeBufferPointer(start: k.utf8Start, count: b.count)) { return true }
        return false
    }

    /// `#S.x`: a field, a case, or a type.
    /// `escapes`: a keyword as a name gets backticks.
    func reference(_ d: Decl, suffix: StaticString? = nil, escapes: Bool = true) -> StxDeclRef {
        var es: [StxTypeElem] = []
        path(d, &es)
        if !escapes { es[es.count - 1].flags &= ~StxElemFlags.labelEscaped }
        if let suffix { es.append(word(suffix, StxElemFlags.bang)) }
        return StxDeclRef(id: ctx.internType(.declRef, es[...]).id)
    }

    func reference(_ r: BridgedDeclRef) -> StxDeclRef {
        var es: [StxTypeElem] = [], isDot = true
        let d = r.decl
        func add(_ s: StaticString) { es.append(word(s, StxElemFlags.bang)) }
        if r.kind == .ivarInitializer || r.kind == .ivarDestroyer, let p = d.nsilParent?.getAs(Decl.self) { path(p, &es) } else { path(d, &es) }
        switch r.kind {
        case .function, .entryPoint, .asyncEntryPoint:
            if d.nsilAccessorKind.isEmpty { isDot = false } else { es.append(StxTypeElem(label: name(d.nsilAccessorKind), flags: StxElemFlags.bang)) }
        case .allocator: add("allocator")
        case .initializer: add("initializer")
        case .enumElement: add("enumelt")
        case .destroyer: add("destroyer")
        case .deallocator: add("deallocator")
        case .isolatedDeallocator: add("isolateddeallocator")
        case .globalAccessor: add("globalaccessor")
        case .defaultArgGenerator: add("defaultarg"); es.append(StxTypeElem(label: ctx.intern(String(r.defaultArgIndex)), flags: StxElemFlags.dot))
        case .storedPropertyInitializer: add("propertyinit")
        case .ivarInitializer: add("ivarinitializer")
        case .ivarDestroyer: add("ivardestroyer")
        case .propertyWrapperBackingInitializer: add("backinginit")
        case .propertyWrapperInitFromProjectedValue: add("projectedvalueinit")
        case .propertyWrappedFieldInitAccessor: add("wrappedfieldinitaccessor")
        }
        if r.isForeign { es.append(word("foreign", isDot ? StxElemFlags.dot : StxElemFlags.bang)) }
        let more = name(r.suffix), b = ctx.bytes(more)
        if b.count > 1 { es.append(StxTypeElem(label: ctx.intern(Array(b.dropFirst())), flags: b.first == 0x21 ? StxElemFlags.bang : StxElemFlags.dot)) }
        return StxDeclRef(id: ctx.internType(.declRef, es[...]).id)
    }

    /// The interface type that follows the reference, or none; with the declaration's own names.
    func interfaceType(_ r: BridgedDeclRef) -> StxType {
        let key = r.object
        if let t = interfaceTypes[key] { return t }
        let t = r.decl.nsilInterfaceType
        if t.type == nil { return .none }
        setNames(r.decl.nsilParameterNames, of: t.node.function?.invocationSignature ?? BridgedGenericSignature(), .declaration)
        let out = type(t, .declaration)
        interfaceTypes[key] = out
        return out
    }

    /// Field `i` of a struct or class; a class's superclasses' fields come first.
    func field(_ i: Int, of t: BridgedType) -> StxDeclRef {
        guard var d = nominalDecl(t) else { return .none }
        var chain = [d]
        while let s = d.nsilSuperclass?.node.decl.decl as? NominalTypeDecl, chain.count < 1000 { chain.append(s); d = s }
        var i = i
        for c in chain.reversed() {
            if i < c.nsilFields.count { return reference(c.nsilFields[i], escapes: false) }
            i -= c.nsilFields.count
        }
        return .none
    }
    func enumCase(_ i: Int, of t: BridgedType) -> StxDeclRef {
        guard let e = nominalDecl(t) as? EnumDecl, i >= 0 && i < e.nsilCases.count else { return .none }
        return reference(e.nsilCases[i], suffix: "enumelt")
    }
    private func nominalDecl(_ t: BridgedType) -> NominalTypeDecl? {
        let n = t.ast.node
        return (n.kind == .moveOnlyWrapped ? n.children[0].node : n).decl.decl as? NominalTypeDecl
    }

    // MARK: conformances

    /// The types in `specialize <T.A>` are in terms of the declaration entered last.
    func conformance(_ c: BridgedConformance) -> StxConformance {
        var out = StxConformance(), at = c, steps = 0
        guard c.isValid() else { return out }
        while steps < 100 {
            steps += 1
            if at.isSpecializedConformance() {
                out.steps.append(StxConformance.Step(type: type(at.node.type, .declaration), arguments: at.node.substitutions.replacements.map { type($0, .declaration) }))
            } else if at.isInheritedConformance() { out.steps.append(StxConformance.Step(type: type(at.node.type, .declaration), arguments: nil)) } else { break }
            at = at.node.base
        }
        let d = at.node.type.node.decl.decl
        setNames(d?.nsilParameterNames ?? [], of: (d as? NominalTypeDecl)?.nsilSignature ?? BridgedGenericSignature(), .declaration)
        if let d = d as? NominalTypeDecl { out.signature = signature(at.node.signature.isNull ? d.nsilSignature : at.node.signature, .declaration) }
        out.type = type(at.node.type, .declaration)
        out.protocol = name(at.node.proto.nsilName)
        out.module = name(at.node.moduleName.str())
        return out
    }
}
