// Key path patterns, from siltext's arguments (StxParser.keyPathComponent says in which
// order they come) and back.

extension SldLoader {
    func keyPath(_ inst: StxInst, _ kind: NsilInstSpec, _ loc: StxLocation?, _ block: BasicBlock, _ b: inout SldBody) throws(SldError) {
        let args = b.body.args(inst)
        var s = kind, i = args.startIndex
        func at(_ k: StxArgKind) throws(SldError) -> StxArg {
            guard i < args.endIndex, args[i].kind == k else { throw SldError("malformed key path") }
            i += 1
            return args[i - 1]
        }
        s.types = [try value(type: try at(.type).a, &b)]
        if let loc, !loc.isEmpty { s.location = try location(loc) }
        var own = root, signature = BridgedGenericSignature(), string = BridgedStringRef()
        if i < args.endIndex, args[i].kind == .astType {
            own = try scope(StxType(id: args[i].a))
            signature = own.signature
            i += 1
        }
        if i < args.endIndex, args[i].kind == .string { string = self.string(StxName(id: args[i].a)); i += 1 }
        var p = NsilKeyPathPattern(root: try type(StxSILType(bits: try at(.type).a).type, own, lowered: false))
        p.signature = signature
        p.objCString = string
        while i < args.endIndex, args[i].kind == .word { p.components.append(try keyPathComponent(args, &i, own)) }
        var types: [StxType] = []
        while i < args.endIndex, args[i].kind == .typeArgument { types.append(StxType(id: args[i].a)); i += 1 }
        s.substitutions = try substitutions(signature, types, &b)
        while i < args.endIndex { s.operands.append(try value(try at(.value), &b)) }
        for c in p.components { for x in c.indices where x.operand >= s.operands.count { throw SldError("no operand \(x.operand)") } }
        s.keyPath = p
        guard let made = module.append(s, to: block) else { throw SldError("malformed instruction") }
        b.values[Int(inst.number)] = made.bridged.obj
        b.users[Int(inst.number)] = made.bridged.obj
    }

    func keyPathComponent(_ args: ArraySlice<StxArg>, _ i: inout Int, _ own: SldScope) throws(SldError) -> NsilKeyPathComponent {
        func at(_ k: StxArgKind) throws(SldError) -> StxArg {
            guard i < args.endIndex, args[i].kind == k else { throw SldError("malformed key path") }
            i += 1
            return args[i - 1]
        }
        func formal() throws(SldError) -> BridgedASTType { try type(StxSILType(bits: try at(.type).a).type, own, lowered: false) }
        func function() throws(SldError) -> Function {
            let n = StxName(id: try at(.symbol).a)
            return try functionReference(n, try type(StxSILType(bits: try at(.type).a).type, root, lowered: true))
        }
        let word = StxName(id: try at(.word).a), w = ctx.words
        switch word {
        case w.stored_property:
            let d = try member(StxDeclRef(id: try at(.decl).a)).decl
            var c = NsilKeyPathComponent(.storedProperty, try formal())
            c.property = d
            return c
        case w.tuple_element:
            let k = Int(try at(.int).int)
            var c = NsilKeyPathComponent(.tupleElement, try formal())
            c.element = k
            return c
        case w.gettable_property, w.settable_property: break
        default:
            let kind: NsilKeyPathComponent.Kind
            switch ctx.string(word) {
            case "optional_chain": kind = .optionalChain
            case "optional_force": kind = .optionalForce
            case "optional_wrap": kind = .optionalWrap
            default: throw SldError("unknown key path component " + ctx.string(word))
            }
            return NsilKeyPathComponent(kind, try formal())
        }
        var c = NsilKeyPathComponent(word == w.settable_property ? .settableProperty : .gettableProperty, try formal())
        if i < args.endIndex, args[i].kind == .defaultCase {
            i += 1
            c.id = .property(try member(StxDeclRef(id: try at(.decl).a)).decl)
        } else if i < args.endIndex, args[i].kind == .decl {
            let d = StxDeclRef(id: args[i].a)
            i += 1
            c.id = .method(try member(d, StxType(id: try at(.astType).a)))
        } else { c.id = .function(try function()) }
        c.getter = try function()
        if c.kind == .settableProperty { c.setter = try function() }
        if i < args.endIndex, args[i].kind == .indices {
            let n = Int(args[i].flags)
            i += 1
            for _ in 0 ..< n {
                let k = Int(try at(.int).int), t = try formal()
                let u = StxSILType(bits: try at(.type).a), l = BridgedType(try type(u.type, own, lowered: true), isAddress: u.isAddress)
                guard k >= 0 else { throw SldError("no such operand") }
                c.indices.append(NsilKeyPathComponent.Index(operand: k, formalType: t, loweredType: l))
            }
            c.equals = try function()
            c.hash = try function()
        }
        if i < args.endIndex, args[i].kind == .word, StxName(id: args[i].a) == w.external {
            let n = Int(args[i].flags)
            i += 1
            c.external = try member(StxDeclRef(id: try at(.decl).a)).decl
            for _ in 0 ..< n { c.externalArguments.append(try type(StxType(id: try at(.typeArgument).a), own, lowered: false)) }
        }
        return c
    }
}

extension SldPrinter {
    /// Everything but the operands. `substitutions`: those of the instruction.
    func keyPath(_ k: NsilKeyPathPattern, _ substitutions: [StxType], _ out: inout [StxArg]) {
        if !k.signature.isNull { out.append(StxArg(.astType, signature(k.signature, .positions).id)) }
        if k.objCString.count > 0 { out.append(StxArg(.string, name(k.objCString).id)) }
        out.append(formal(k.root))
        for c in k.components { keyPathComponent(c, &out) }
        for t in substitutions { out.append(StxArg(.typeArgument, t.id)) }
    }

    private func formal(_ t: BridgedASTType) -> StxArg { StxArg(.type, StxSILType(type(t, .positions), isAddress: false).bits) }
    private func function(_ f: Function?, _ out: inout [StxArg]) {
        guard let f else { return }
        out.append(StxArg(.symbol, name(f.nameIdentifier.str()).id))
        out.append(formal(f.nsilType))
    }

    func keyPathComponent(_ c: NsilKeyPathComponent, _ out: inout [StxArg]) {
        let w = ctx.words
        func word(_ n: StxName, flags: Int = 0) { out.append(StxArg(.word, n.id, flags: UInt16(clamping: flags))) }
        switch c.kind {
        case .storedProperty:
            word(w.stored_property)
            if let d = c.property { out.append(StxArg(.decl, reference(d).id)) }
            out.append(formal(c.type))
            return
        case .tupleElement:
            word(w.tuple_element)
            out.append(StxArg(int: Int64(c.element)))
            out.append(formal(c.type))
            return
        case .optionalChain: word(ctx.intern("optional_chain")); out.append(formal(c.type)); return
        case .optionalForce: word(ctx.intern("optional_force")); out.append(formal(c.type)); return
        case .optionalWrap: word(ctx.intern("optional_wrap")); out.append(formal(c.type)); return
        case .gettableProperty: word(w.gettable_property)
        case .settableProperty: word(w.settable_property)
        }
        out.append(formal(c.type))
        switch c.id {
        case .none: break
        case .function(let f): function(f, &out)
        case .property(let d): out.append(StxArg(.defaultCase)); out.append(StxArg(.decl, reference(d).id))
        case .method(let m): out.append(StxArg(.decl, reference(m).id)); out.append(StxArg(.astType, interfaceType(m).id))
        }
        function(c.getter, &out)
        function(c.setter, &out)
        if !c.indices.isEmpty {
            out.append(StxArg(.indices, 0, flags: UInt16(clamping: c.indices.count)))
            for x in c.indices {
                out.append(StxArg(int: Int64(x.operand)))
                out.append(formal(x.formalType))
                out.append(StxArg(.type, StxSILType(type(x.loweredType.ast, .positions), isAddress: x.loweredType.isAddress()).bits))
            }
            function(c.equals, &out)
            function(c.hash, &out)
        }
        if let d = c.external {
            word(w.external, flags: c.externalArguments.count)
            out.append(StxArg(.decl, reference(d).id))
            for t in c.externalArguments { out.append(StxArg(.typeArgument, type(t, .positions).id)) }
        }
    }
}
