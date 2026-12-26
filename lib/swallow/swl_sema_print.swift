// Types as text, for messages and for comparing with swiftc: the form that
// `swift-demangle -compact` prints, less what it says about where extensions and
// private declarations are (tools/swallow/oracle strips that).

extension SwlSema {
    /// A generic parameter's name there: A, B, ... and A1, B1, ... one level in.
    func paramText(_ payload: Int32) -> String {
        if let name = shortParamNames?[payload] { return name }
        let depth = Int(payload >> 16)
        var index = Int(payload & 0xffff) >> 2
        var out = ""
        repeat { out.append(Character(UnicodeScalar(UInt8(65 + index % 26)))); index /= 26 } while index > 0
        return depth == 0 ? out : out + "\(depth)"
    }

    func text(_ list: [SwlType]) -> String { listed(list.count) { text(list[$0]) } }

    /// As many as `shown` has parts left for.
    private func listed(_ count: Int, _ one: (Int) -> String) -> String {
        var out: [String] = []
        for i in 0..<count {
            if partsLeft == 0 { out.append("..."); break }
            out.append(one(i))
        }
        return swlJoined(out, ", ")
    }

    /// A type in a message: `...` for what comes after its first `maxShown` parts. A type can
    /// have 65,536 of them, and what a message costs doesn't depend on it.
    public func shown(_ type: SwlType) -> String {
        let outer = partsLeft
        partsLeft = SwlSema.maxShown
        defer { partsLeft = outer }
        return text(type)
    }
    static let maxShown = 100

    /// All of a type, for facts and keys. Messages take `shown`.
    public func text(_ type: SwlType) -> String {
        if type.isNone { return "<none>" }
        if let left = partsLeft {
            if left == 0 { return "..." }
            partsLeft = left - 1
        }
        switch types.kind(type) {
        case .error: return "<<error type>>"
        case .tuple:
            let elements = types.tupleElements(type)
            return "(" + listed(elements.count) { (elements[$0].label.isEmpty ? "" : types.text(elements[$0].label) + ": ") + text(elements[$0].type) } + ")"
        case .nominal: return nominalText(type)
        case .builtin: return "Builtin." + builtinText(type)
        case .param: return paramText(types.payload(type))
        case .member where types.hasOpened(type): return text(closed(type))
        case .member: return text(types.typeOperand(type, 0)) + "." + types.text(decls[Int(types.payload(type))].name)
        case .nameMember: return text(types.typeOperand(type, 0)) + "." + types.text(SwlName(id: types.payload(type)))
        case .function: return functionText(type)
        case .existential: return existentialText(type)
        case .opened: return text(types.typeOperand(type, 0))
        case .metatype:
            var base = types.typeOperand(type, 0)
            // Of what is in an existential: what the type is known to be.
            if types.kind(base) == .member, types.hasOpened(base) { base = closed(base) }
            let whole = types.kind(base) == .opened ? types.typeOperand(base, 0) : base
            if types.kind(whole) == .existential, !isComposition(whole), !types.existentialMembers(whole).isEmpty { return "(" + text(whole) + ").Type" }
            return wrapped(base) + ([.existential, .existentialMetatype, .opened].contains(types.kind(base)) ? ".Protocol" : ".Type")
        // `any A & P.Type`, as the compiler's own dump has it.
        case .existentialMetatype: return text(types.typeOperand(type, 0)) + ".Type"
        case .reference:
            let word: String
            switch SwlReferenceKind(rawValue: types.payload(type))! {
            case .weak: word = "weak "
            case .unowned: word = "unowned "
            case .unmanaged: word = "unowned(unsafe) "
            }
            return word + text(types.typeOperand(type, 0))
        case .integer: return "\(types.integerValue(type))"
        case .packExpansion: return "repeat " + text(types.typeOperand(type, 0))
        case .pack: return "Pack{" + text((0..<types.operandCount(type)).map { types.typeOperand(type, $0) }) + "}"
        case .opaque: return "<<opaque return type of \(decls[Int(types.payload(type))].isLocal && decls[Int(types.payload(type))].kind == .variable ? types.text(decls[Int(types.payload(type))].name) : qualifiedName(decls[Int(types.payload(type))]))>>.\(types.operand(type, 0))"
        case .dynamicSelf: return "Self"
        case .lvalue: return "inout " + text(types.typeOperand(type, 0))
        case .variable: return "$\(types.payload(type))"
        case .module: return types.text(decls[Int(types.payload(type))].name)
        }
    }

    private func wrapped(_ type: SwlType) -> String {
        let text = text(type)
        let type = types.kind(type) == .opened ? types.typeOperand(type, 0) : type
        return types.kind(type) == .function || (types.kind(type) == .existential && isComposition(type)) ? "(" + text + ")" : text
    }

    /// The name of a function in that of a type inside it.
    private func outerName(_ decl: SwlDecl) -> String {
        guard decl.kind == .accessor, let storage = decl.storage else { return fullName(decl) }
        let kind = decl.accessorKind.text
        let part = kind == "get" ? "getter" : kind == "set" ? "setter" : kind == "didSet" ? "didset" : kind == "willSet" ? "willset" : kind
        if storage.kind != .subscript { return fullName(storage) + "." + part }
        return "subscript." + part + " : (" + swlJoined(storage.labels.map { ($0.isEmpty ? "_" : types.text($0)) + ":" }, "") + ")"
    }

    /// Whether it is written with `&`.
    private func isComposition(_ type: SwlType) -> Bool {
        let flags = SwlExistentialFlags(rawValue: types.payload(type))
        let hasClass = !SwlType(id: types.operand(type, 0)).isNone
        return types.existentialProtocols(type).count + (hasClass || flags.contains(.anyObject) ? 1 : 0) > 1
    }

    /// The names around a declaration: `Swift.Dictionary`.
    func qualifiedName(_ decl: SwlDecl) -> String {
        var out = types.text(decl.name)
        var at = decl.parent
        while let next = at {
            if next.kind == .extension {
                if let nominal = next.extended { return qualifiedName(nominal) + "." + out }
            } else if next.kind == .module { if shortParamNames == nil { out = types.text(next.name) + "." + out } }
            else if next.kind.isNominal { out = types.text(next.name) + "." + out }
            else { out = outerName(next) + "." + out }
            at = next.parent
        }
        return out
    }

    private func nominalText(_ type: SwlType) -> String {
        let decl = decls[Int(types.payload(type))]
        let args = (0..<types.operandCount(type)).map { types.typeOperand(type, $0) }
        if decl.parent === swift, shortParamNames == nil {
            if args.count == 1, decl === known("Array") { return "[" + text(args[0]) + "]" }
            if args.count == 1, decl === known("Optional") { return wrapped(args[0]) + "?" }
            if args.count == 2, decl === known("Dictionary") { return "[" + text(args[0]) + " : " + text(args[1]) + "]" }
        }
        // Each type around it takes the arguments of its own parameters.
        var parts: [String] = []
        var end = args.count
        var at: SwlDecl? = decl
        while let next = at {
            if next.kind == .extension { at = next.extended; continue }
            if next.kind == .module { if shortParamNames == nil { parts.append(types.text(next.name)) }; break }
            let own = next.kind == .protocol ? 0 : genericParams(of: next).count
            var part = next.kind.isNominal ? types.text(next.name) : outerName(next)
            if own > 0, own <= end { part += "<" + text(Array(args[(end - own)..<end])) + ">"; end -= own }
            parts.append(part)
            at = next.parent
        }
        return swlJoined(parts.reversed(), ".")
    }

    func paramText(_ param: SwlParam) -> String {
        var out = param.label.isEmpty ? "" : types.text(param.label) + ": "
        if param.flags.contains(.isolated) { out += "isolated " }
        if param.flags.contains(.sending) { out += "sending " }
        if param.flags.contains(.inout) { out += "inout " }
        if param.flags.contains(.owned) { out += "__owned " }
        if param.flags.contains(.shared) { out += "__shared " }
        if param.flags.contains(.autoclosure) { out += "@autoclosure " }
        return out + text(param.type) + (param.flags.contains(.variadic) ? "..." : "")
    }

    private func functionText(_ type: SwlType) -> String {
        let flags = SwlFunctionFlags(rawValue: types.payload(type))
        var out = ""
        if flags.contains(.conventionC) { out += "@convention(c) " }
        if flags.contains(.thin) { out += "@convention(thin) " }
        if flags.contains(.sendable) { out += "@Sendable " }
        let params = types.functionParams(type)
        out += "(" + listed(params.count) { paramText(params[$0]) } + ")"
        if flags.contains(.async) { out += " async" }
        out += throwsText(flags.contains(.throwing), SwlType(id: types.operand(type, 1)))
        return out + " -> " + (flags.contains(.sendingResult) ? "sending " : "") + text(types.typeOperand(type, 0))
    }
    func throwsText(_ throwing: Bool, _ type: SwlType) -> String {
        !throwing ? "" : type.isNone ? " throws" : " throws(" + text(type) + ")"
    }

    private func existentialText(_ type: SwlType) -> String {
        let flags = SwlExistentialFlags(rawValue: types.payload(type))
        var parts: [String] = []
        let superclass = SwlType(id: types.operand(type, 0))
        if !superclass.isNone { parts.append(text(superclass)) }
        for id in types.existentialProtocols(type) { parts.append(qualifiedName(decls[Int(id)])) }
        if flags.contains(.anyObject), superclass.isNone { parts.append("Swift.AnyObject") }
        var out = parts.isEmpty ? "Any" : swlJoined(parts, " & ")
        var rest: [String] = []
        for m in types.existentialMembers(type) { rest.append("Self" + text(m.member).dropFirst() + " == " + text(m.type)) }
        if flags.contains(.noncopyable) { rest.append("Self: ~Swift.Copyable") }
        if flags.contains(.nonescapable) { rest.append("Self: ~Swift.Escapable") }
        if flags.contains(.nondeinitable) { rest.append("Self: ~Swift.Deinitable") }
        if !rest.isEmpty { out = "any " + out + "<" + swlJoined(rest, ", ") + ">" }
        return out
    }

    private func builtinText(_ type: SwlType) -> String {
        let width = types.operand(type, 0)
        let element = SwlType(id: types.operand(type, 1))
        switch SwlBuiltinType(rawValue: types.payload(type))! {
        case .int: return "Int\(width)"
        case .word: return "Word"
        case .intLiteral: return "IntLiteral"
        case .fpIEEE: return "FPIEEE\(width)"
        case .rawPointer: return "RawPointer"
        case .nativeObject: return "NativeObject"
        case .bridgeObject: return "BridgeObject"
        case .unsafeValueBuffer: return "UnsafeValueBuffer"
        case .vector: return "Vec\(width)x" + builtinText(element)
        case .fixedArray: return "FixedArray<" + text(types.typeOperand(type, 0)) + ", " + text(element) + ">"
        case .rawUnsafeContinuation: return "RawUnsafeContinuation"
        case .executor: return "Executor"
        case .job: return "Job"
        case .defaultActorStorage: return "DefaultActorStorage"
        case .packIndex: return "PackIndex"
        case .borrow: return "Borrow<" + text(element) + ">"
        case .silToken: return "SILToken"
        case .implicitActor: return "ImplicitActor"
        case .nonDefaultDistributedActorStorage: return "NonDefaultDistributedActorStorage"
        }
    }

    /// A rewrite system's word, for looking at one that doesn't settle.
    func wordText(_ term: SwlTerm) -> String {
        swlJoined(term.map { symbol in
            let entry = rewriteSymbols.entries[Int(symbol)]
            switch entry.kind {
            case .proto: return "[" + types.text(decls[Int(entry.a)].name) + "]"
            case .assoc: return "[" + types.text(decls[Int(entry.a)].name) + ":" + types.text(SwlName(id: entry.b)) + "]"
            case .name: return types.text(SwlName(id: entry.a))
            case .param: return paramText(entry.a)
            }
        }, ".")
    }

    /// `A: Swift.Sequence`, `A.Element == B`.
    public func text(_ r: SwlRequirement) -> String {
        switch r.kind {
        case .conformance: return text(r.subject) + ": " + qualifiedName(r.proto!)
        case .superclass: return text(r.subject) + ": " + text(r.type)
        case .layout: return text(r.subject) + ": AnyObject"
        case .sameType: return text(r.subject) + " == " + text(r.type)
        }
    }
    /// `<A, B where A: Swift.Sequence>`
    public func text(_ signature: SwlSignature) -> String {
        "<" + text(signature.params) + (signature.requirements.isEmpty ? "" : " where " + swlJoined(signature.requirements.map { text($0) }, ", ")) + ">"
    }
}

extension SwlSema {
    /// As swiftc's debugging output has it: no module names, and generic parameters
    /// under the names that `decl` and what's around it gives them.
    func shortText(_ type: SwlType, in decl: SwlDecl) -> String {
        var names: [Int32: String] = [:]
        var at: SwlDecl? = decl
        while let next = at {
            for p in genericParams(of: next) { names[types.payload(self.type(of: p))] = types.text(p.name) }
            at = next.kind == .extension ? next.extended : next.parent
        }
        shortParamNames = names
        defer { shortParamNames = nil }
        return text(type)
    }
}

func swlJoined(_ parts: [String], _ separator: String) -> String {
    var out = ""
    for (i, part) in parts.enumerated() { if i > 0 { out += separator }; out += part }
    return out
}
