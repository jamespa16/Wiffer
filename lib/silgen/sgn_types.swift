// From the checker's types and declarations to nativesil's. SELF_HOST_ROADMAP.md SH9.
//
// Both sides intern their types, so a table from one to the other is all it takes. A
// nominal type is declared when something first mentions it; its fields, cases and
// conformances follow when somebody asks for its layout, because types refer to each
// other in circles.

/// Why a function couldn't be made: input that isn't supported, or a bug here.
struct SgnError: Error {
    var message: String
    /// Index into the front end's files and an offset there, or -1.
    var file: Int32 = -1
    var offset: Int32 = -1
    /// Of a declaration that already has one.
    var isRepeated = false
    init(_ message: String) { self.message = message }
}

/// Makes the raw SIL of a program's functions, one at a time.
final class SgnEmitter {
    let sema: SwlSema
    unowned(unsafe) let types: SwlTypes
    let names: SgnNames

    // MARK: Tables
    private var typeTable: [SwlType: BridgedASTType] = [:]
    /// Types with something opened in them, of the body that is being made.
    var openedTypes: [SwlType: BridgedASTType] = [:]
    var openedBody: ObjectIdentifier?
    /// The parameters of the function that opens them.
    var openedOuter = BridgedGenericSignature()
    var openedNumbers: [SgnOpening: Int] = [:]
    /// The entries of the class table that was made last (sgn_module.swift).
    var lastEntries: (of: SwlDecl?, entries: [Entry]) = (nil, [])
    var openedSignatures: [SwlType: BridgedGenericSignature] = [:]
    var hasOpened = false
    /// The other way round.
    var typeOrigin: [UnsafeMutableRawPointer?: SwlType] = [:]
    private var nominals: [Int32: NominalTypeDecl] = [:]
    /// The checker's declaration for nativesil's, by address.
    var nominalOrigin: [SwiftObject: SwlDecl] = [:]
    private var memberDecls: [Int32: Decl] = [:]
    private var hasLayout: Set<Int32> = []
    private var signatureTable: [Int32: BridgedGenericSignature] = [:]
    private var signatureOfNode: [ObjectIdentifier: BridgedGenericSignature] = [:]
    private var typeDepth = 0
    var constants: [SgnConstant: SgnConstantInfo] = [:]
    var functions: [SgnConstant: Function] = [:]
    var queue: [SgnConstant] = []
    var queued: Set<SgnConstant> = []
    /// Closures of the function that is being made.
    var closures: [SgnClosureEntity] = []
    /// The module whose functions are being made: `programModule`, or for `load` another one.
    var mainModule: SwlDecl
    let programModule: SwlDecl
    /// For sgn_library.swift: functions that are only declared, by name; those with a name
    /// for the linker; what makes other functions; and whose conformance is whose.
    var isOnDemand = false
    /// What is behind the opaque types that a declaration returns, by its number, and types with that in them.
    var underlyingTypes: [Int32: [SwlType]] = [:], expandedTypes: [SwlType: SwlType] = [:]
    var waiting: [String: SgnConstant] = [:], runtimeNames: [String: SgnConstant] = [:], later: [String: SgnLater] = [:]
    var conformanceOrigin: [UnsafeMutableRawPointer: SwlConformance] = [:]
    /// Functions that `load` made, until its caller has seen them.
    var fresh: [Function] = []
    /// What couldn't be made, with where it was.
    var errors: [SgnError] = []
    /// Bytes of the stack that emitModule and load are called on; the client says so if it
    /// has more than a Wiffer program's 1 MiB, along with SwlLimits(stack:). Nested source
    /// can use half of it, and is an error from there on. The other half is for what isn't
    /// checked: types and names, whose depth the checker limits, and the client's frames.
    var stack = 1 << 20
    private var stackStart: UInt = 0
    private static func stackNow() -> UInt { var here: UInt8 = 0; return withUnsafeMutablePointer(to: &here) { UInt(bitPattern: $0) } }
    func beginStack() { stackStart = SgnEmitter.stackNow() }
    /// Frames differ a lot between builds, so that levels alone say little.
    var isStackUsed: Bool { let now = SgnEmitter.stackNow(); return now < stackStart && stackStart - now > UInt(max(0, stack / 2)) }
    /// What the types mention that nothing here represents.
    var unsupportedTypes: Set<String> = []
    /// Declarations that were refused for their types, and the first such type that was asked
    /// for without one, with the place of what was being made.
    var refusedDecls: Set<Int32> = []
    var refusedType: SgnError?
    var place: (file: Int32, offset: Int32) = (-1, -1)

    /// Closures and local functions still to be made: they need the body around them.
    var inner: [SgnConstant] = []
    /// Of the functions inside the one that is being made, by declaration.
    /// Whether types can be kept, by type.
    var escaping: [SwlType: Bool] = [:]
    var localBodies: [Int32: SwlBody] = [:]
    var localUses: [Int32: [SwlDecl]] = [:]
    var localCaptures: [Int32: [SgnCapture]] = [:]
    var captureListItems: Set<Int32> = []
    /// Functions of the main file that use what a `guard let` there made: the variables,
    /// and then how each is captured.
    var localsOfMain: Set<Int32> = [], usesOfMain: [Int32: [SwlDecl]] = [:], capturesOfMain: [Int32: [SgnCapture]] = [:]
    /// Whether `any Error: Error` has its table; numbers for opened existentials.
    var hasErrorTable = false, openedCount = 0
    var localTypes: [SwlDecl] = []
    /// Without them, instructions have no source.
    var hasLocations = true
    /// sgn_sources.swift; the nodes by their positions.
    var keepsSources = false, sources: [UInt64: SgnSourceNode] = [:]
    /// The file whose statements are the program, or -1.
    var mainFile: Int32 = -1

    var accessorTable: [Int64: SwlDecl] = [:]
    /// `tableType`'s answers.
    var tableTypes: [SgnConstant: (type: BridgedASTType, base: SgnConstant)] = [:]
    var globals: [Int32: GlobalVariable] = [:]
    var tokens: [Int32: GlobalVariable] = [:]
    /// The library's variables that are used without asking for their value.
    var staticGlobals: [SwiftObject: SwlDecl] = [:]
    var libraryTable: [String: SwlDecl] = [:]
    var memberTable: [SgnConstant: Decl] = [:]
    var oldValueTable: [Int32: Bool] = [:]
    var defaultTable: [SgnConstant: SwlBody] = [:]
    var visited: Set<Int32> = []

    let voidType: BridgedASTType

    /// The last ones: they free every function, global and declaration that the tables above
    /// refer to, and stored properties are released in this order (lib/nativesil/README.md,
    /// "Rules for a client").
    let module: NsilModule
    let ast: NsilASTContext

    init(_ sema: SwlSema, moduleName: String) {
        self.sema = sema
        types = sema.types
        names = SgnNames(sema)
        programModule = sema.module(named: sema.types.name(moduleName)) ?? sema.modules[sema.modules.count - 1]
        mainModule = programModule
        ast = NsilASTContext()
        ast.features = [.Embedded, .NoncopyableGenerics]
        let swift = ast.makeModule("Swift")
        module = NsilModule(ast, swiftModule: moduleName == "Swift" ? swift : ast.makeModule(moduleName))
        voidType = ast.tupleType([])
        ast.declProvider = { [unowned(unsafe) self] d in self.layOut(d) }
        ast.protocolRequirementsProvider = { [unowned(unsafe) self] p in self.requirements(ofProtocol: p) }
        ast.typeWitnessProvider = { [unowned(unsafe) self] c, name in self.typeWitness(c, name) }
        // Lookups by name in nativesil find only what has been declared.
        for name in ["Optional", "Error", "Copyable", "Escapable", "BitwiseCopyable", "Never", "Int", "Bool", "String", "Array", "AnyObject"] {
            if let d = sema.known(name), d.kind.isNominal { _ = nominal(d) }
        }
    }

    // MARK: Types

    /// The formal type: as the checker has it, in terms of type parameters.
    func type(_ t: SwlType) -> BridgedASTType {
        if let known = typeTable[t] { return known }
        if let known = openedTypes[t] { hasOpened = true; return known }
        if typeDepth > 200 {
            refuse("a type nested too deeply")
            return ast.errorType
        }
        typeDepth += 1
        defer { typeDepth -= 1 }
        let outer = hasOpened
        hasOpened = false
        let made = make(t)
        if hasOpened { openedTypes[t] = made } else { typeTable[t] = made; hasOpened = outer }
        // A place's type is the thing's own here.
        if types.kind(t) != .lvalue { typeOrigin[made.type] = t }
        return made
    }

    /// Whatever walks up from a class, here and in the libraries after this one, stops at 1000.
    static let maxSuperclasses = 900

    /// An error of its own, once: there is no function here that could throw it.
    private func refuse(_ what: String, _ d: SwlDecl? = nil) {
        guard unsupportedTypes.insert(what).inserted else { return }
        var e = SgnError("not supported yet: " + what)
        if let d { e.file = d.file; e.offset = d.offset }
        errors.append(e)
    }
    /// What a type of the program is made of that nothing here can represent, for a message.
    func unsupportedPart(_ t: SwlType) -> String? {
        let flags = types.flags(t)
        if flags.isDisjoint(with: [.hasPack, .hasExistentialMembers]) || isOnDemand { return nil }
        if flags.contains(.hasPack) { return "parameter packs" }
        var found = t
        _ = types.contains(t) {
            guard types.kind($0) == .existential, !types.existentialMembers($0).isEmpty else { return false }
            found = $0
            return true
        }
        // As it is written, if that is plain.
        let protocols = types.existentialProtocols(found), members = types.existentialMembers(found)
        if protocols.count == 1, members.count == 1, types.typeOperand(found, 0).isNone {
            return "a value of type 'any \(sema.qualifiedName(sema.decls[Int(protocols[0])]))<\(sema.shown(members[0].type))>'"
        }
        return "a value of type '\(sema.shown(found))'"
    }
    /// The error for a declaration whose own type has such a part: at the property for an
    /// initialiser that nobody wrote, and once for everything that is made of a declaration.
    func refusal(_ d: SwlDecl) -> SgnError? {
        guard let what = unsupportedPart(sema.interfaceType(of: d)) else { return nil }
        var at = d.storage ?? d
        if d.kind == .initializer, d.modifiers.contains(.implicit), let owner = d.parent?.selfNominal,
           let p = sema.storedProperties(of: owner).first(where: { unsupportedPart($0.type) != nil }) { at = p.decl }
        var e = SgnError("not supported yet: " + what)
        (e.file, e.offset) = (at.file, at.offset)
        e.isRepeated = !refusedDecls.insert(at.id).inserted
        return e
    }
    private func unsupported(_ t: SwlType) -> BridgedASTType {
        unsupportedTypes.insert(sema.text(t))
        return ast.errorType
    }

    private func make(_ t: SwlType) -> BridgedASTType {
        func operand(_ i: Int) -> BridgedASTType { type(types.typeOperand(t, i)) }
        switch types.kind(t) {
        case .error, .variable, .module, .nameMember: return unsupported(t)
        case .tuple:
            let elements = types.tupleElements(t)
            return ast.tupleType(elements.map { type($0.type) },
                                 labels: elements.contains { !$0.label.isEmpty } ? elements.map { identifier($0.label) } : [],
                                 keepsOne: true)
        case .nominal:
            let decl = sema.decls[Int(types.payload(t))]
            return ast.nominalType(nominal(decl), (0..<types.operandCount(t)).map { operand($0) })
        case .builtin: return builtin(t)
        case .param:
            let payload = Int(types.payload(t))
            let kind: swift.GenericTypeParamKind = payload & 3 == 1 ? .pack : payload & 3 == 2 ? .value : .type
            return ast.genericParam(depth: payload >> 16, index: (payload & 0xffff) >> 2, kind: kind)
        case .opened: return openedType(t) ?? unsupported(t)
        case .member:
            if types.hasOpened(t), let made = openedType(t) { return made }
            let assoc = sema.decls[Int(types.payload(t))]
            return ast.dependentMember(operand(0), identifier(assoc.name), in: assoc.parent.flatMap { nominal($0) as? ProtocolDecl })
        case .function: return function(t)
        case .existential: return existential(t)
        case .metatype: return ast.metatype(of: operand(0), nil)
        case .existentialMetatype: return ast.metatype(of: operand(0), nil, existential: true)
        case .reference:
            switch SwlReferenceKind(rawValue: types.payload(t)) {
            case .weak: return ast.referenceStorage(.weakStorage, operand(0))
            case .unowned: return ast.referenceStorage(.unownedStorage, operand(0))
            default: return ast.referenceStorage(.unmanagedStorage, operand(0))
            }
        case .integer: return ast.integerType(types.integerValue(t))
        case .packExpansion: return ast.packExpansion(pattern: operand(0), count: operand(1))
        case .pack: return ast.packType((0..<types.operandCount(t)).map { operand($0) })
        case .opaque:
            let u = expanded(t)
            return u == t ? unsupported(t) : type(u)
        case .dynamicSelf: return ast.dynamicSelfType(operand(0))
        case .lvalue: return operand(0)
        }
    }

    func identifier(_ name: SwlName) -> swift.Identifier { name.isEmpty ? swift.Identifier() : ast.identifier(types.text(name)) }

    private func builtin(_ t: SwlType) -> BridgedASTType {
        let width = Int(types.operand(t, 0))
        func element() -> BridgedASTType { type(types.typeOperand(t, 1)) }
        switch SwlBuiltinType(rawValue: types.payload(t)) {
        case .int: return ast.builtinInteger(width: width)
        case .word: return ast.builtinType(.builtinWord)
        case .intLiteral: return ast.builtinType(.builtinIntegerLiteral)
        case .fpIEEE: return ast.builtinFloat(width: width)
        case .rawPointer: return ast.builtinType(.builtinRawPointer)
        case .nativeObject: return ast.builtinType(.builtinNativeObject)
        case .bridgeObject: return ast.builtinType(.builtinBridgeObject)
        case .unsafeValueBuffer: return ast.builtinType(.builtinUnsafeValueBuffer)
        case .vector: return ast.builtinVector(count: width, element: element())
        case .fixedArray: return ast.builtinFixedArray(size: type(SwlType(id: types.operand(t, 0))), element: element())
        case .borrow: return ast.builtinBorrow(element())
        case .rawUnsafeContinuation: return ast.builtinType(.builtinRawUnsafeContinuation)
        case .executor: return ast.builtinType(.builtinExecutor)
        case .job: return ast.builtinType(.builtinJob)
        case .defaultActorStorage: return ast.builtinType(.builtinDefaultActorStorage)
        case .nonDefaultDistributedActorStorage: return ast.builtinType(.builtinNonDefaultDistributedActorStorage)
        case .packIndex: return ast.builtinType(.builtinPackIndex)
        case .silToken: return ast.builtinType(.builtinSILToken)
        case .implicitActor: return ast.builtinType(.builtinImplicitActor)
        case nil: return unsupported(t)
        }
    }

    private func existential(_ t: SwlType) -> BridgedASTType {
        let flags = SwlExistentialFlags(rawValue: types.payload(t))
        var members: [BridgedASTType] = [], out = 0
        let superclass = types.typeOperand(t, 0)
        if !superclass.isNone { members.append(type(superclass)) }
        for id in types.existentialProtocols(t) { members.append(ast.nominalType(nominal(sema.decls[Int(id)]))) }
        if flags.contains(.anyObject) { out |= NsilExistentialFlags.anyObject }
        if flags.contains(.noncopyable) { out |= NsilExistentialFlags.noCopy }
        if flags.contains(.nonescapable) { out |= NsilExistentialFlags.noEscape }
        if !types.existentialMembers(t).isEmpty {
            if refusedType == nil, let what = unsupportedPart(t) {
                var e = SgnError("not supported yet: " + what)
                (e.file, e.offset) = place
                refusedType = e
            }
            return unsupported(t)
        }
        return ast.existentialType(members, flags: out)
    }

    /// The ownership that a parameter's flags ask for, as `lower` reads it.
    func written(_ flags: SwlParamFlags) -> BridgedArgumentConvention {
        flags.contains(.inout) ? .Indirect_Inout : flags.contains(.owned) ? .Direct_Owned : flags.contains(.shared) ? .Direct_Guaranteed : .Direct_Unowned
    }

    /// The same for a formal function type, where `borrowing` isn't `__shared`.
    func writtenParameter(_ t: BridgedASTType, _ flags: SwlParamFlags) -> BridgedParameterInfo {
        let isNew = flags.contains(.noImplicitCopy)
        var c = written(flags)
        if isNew, c == .Direct_Unowned { c = .Direct_Guaranteed }
        return BridgedParameterInfo(t.canonical, c, isNew && (c == .Direct_Owned || c == .Direct_Guaranteed) ? 32 : 0)
    }

    /// A parameter's type with `T...` as an array.
    func full(_ type: SwlType, _ flags: SwlParamFlags) -> SwlType {
        guard flags.contains(.variadic), let array = sema.known("Array") else { return type }
        return types.nominal(array, [type])
    }

    private func function(_ t: SwlType) -> BridgedASTType {
        let flags = SwlFunctionFlags(rawValue: types.payload(t)), info = NsilFunctionInfo()
        info.representation = flags.contains(.conventionC) ? .CFunctionPointer : flags.contains(.thin) ? .Thin : .Thick
        info.isNoEscape = !flags.contains(.escaping) && info.representation == .Thick
        info.isAsync = flags.contains(.async)
        info.isSendable = flags.contains(.sendable)
        let thrown = types.typeOperand(t, 1)
        if flags.contains(.throwing), thrown.isNone || thrown != types.never {
            info.isThrowing = true
            if !thrown.isNone, thrown != types.anyError { info.errorResult = BridgedResultInfo(type(thrown).canonical, .Owned) }
        }
        var params: [BridgedASTType] = []
        for p in types.functionParams(t) {
            let u = type(full(p.type, p.flags))
            params.append(u)
            info.parameters.append(writtenParameter(u, p.flags))
        }
        if info.parameters.allSatisfy({ $0.convention == .Direct_Unowned }) { info.parameters = [] }
        return ast.functionType(parameters: params, result: type(types.typeOperand(t, 0)), info)
    }

    // MARK: Nominal types

    func nominal(_ decl: SwlDecl) -> NominalTypeDecl {
        if let known = nominals[decl.id] { return known }
        let name = types.text(decl.name)
        // An extension's members belong to what it extends.
        var parent: Decl = module.swiftModule, at = decl.parent, isLocal = false
        while let p = at {
            if p.kind == .module { if !isLocal { parent = ast.makeModule(types.text(p.name)) }; break }
            if let n = p.selfNominal {
                // The recursion goes outwards through the source's nesting.
                if !isLocal { parent = nominal(n) }
                break
            }
            isLocal = true
            at = p.parent
        }
        let made: NominalTypeDecl
        // The declaration has to be known before anything that may mention it.
        switch decl.kind {
        case .struct: made = ast.makeStruct(name, in: parent, signature(of: decl))
        case .enum: made = ast.makeEnum(name, in: parent, signature(of: decl))
        case .class:
            // The top one first, as with protocols below.
            var above: [SwlDecl] = [], up = sema.superclass(of: decl)
            while types.kind(up) == .nominal, above.count <= Self.maxSuperclasses {
                above.append(sema.decls[Int(types.payload(up))])
                up = sema.superclass(of: above[above.count - 1])
            }
            if above.count > Self.maxSuperclasses {
                refuse("a class with more than \(Self.maxSuperclasses) classes above it", decl)
            }
            for d in above.reversed() where nominals[d.id] == nil { _ = nominal(d) }
            made = ast.makeClass(name, in: parent, signature(of: decl))
        default:
            let all = sema.allInheritedProtocols(of: decl)
            // The farthest first, so that a long chain isn't a deep recursion.
            for p in all.reversed() { _ = nominal(p) }
            // What a protocol in the list brings along needn't be in it (a chain of 300 took minutes).
            var direct: [SwlDecl] = []
            for p in all where !direct.contains(where: { sema.inherits($0, from: p) }) { direct.append(p) }
            let inherited = direct.compactMap { nominal($0) as? ProtocolDecl }
            let me = types.param(0, 0)
            made = ast.makeProtocol(name, in: parent, inherits: inherited,
                                    requiresClass: sema.signature(of: decl)?.isClass(me) ?? false, isMarker: names.isMarker(decl))
        }
        if let raced = nominals[decl.id] { return raced }
        nominals[decl.id] = made
        nominalOrigin[SwiftObject(made)] = decl
        if isLocal { made.nsilFlags.insert(.isLocal) }
        made.nsilAccess = access(sema.access(of: decl))
        if decl.kind == .class {
            if decl.modifiers.contains(.final) { made.nsilFlags.insert(.isFinal) }
            let superclass = sema.superclass(of: decl)
            if !superclass.isNone, !superclass.isError { made.nsilSetSuperclass(type(superclass)) }
        }
        // `protocol P where Self: C`
        if decl.kind == .protocol, let up = sema.signature(of: decl)?.superclass(of: types.param(0, 0)), !up.isNone, !up.isError { made.nsilSetSuperclass(type(up)) }
        if decl.kind != .protocol { declareConformances(decl, made) }
        deinitializer(decl)
        return made
    }

    func access(_ a: SwlAccess) -> swift.AccessLevel {
        switch a {
        case .private: return .Private
        case .fileprivate: return .FilePrivate
        case .internal: return .Internal
        case .package: return .Package
        case .public: return .Public
        case .open: return .Open
        }
    }

    func origin(_ d: Decl) -> SwlDecl? { nominalOrigin[SwiftObject(d)] }

    private func declareConformances(_ decl: SwlDecl, _ made: NominalTypeDecl) {
        var conditions: [(BridgedConformance, SwlConformanceRef)] = []
        let me = sema.selfType(of: decl)
        // What a superclass has is found through it, and is another conformance than one's own.
        for c in sema.conformances(of: decl).list where c.source != .inherited {
            guard let p = nominal(c.proto) as? ProtocolDecl, !made.nsilConformances.contains(where: { $0.node.proto === p }) else { continue }
            let one = ast.declareConformance(made, p)
            one.node.moduleName = ast.identifier(types.text((c.context.module ?? mainModule).name))
            if let key = one.opaqueValue { conformanceOrigin[key] = c }
            conditions.append((one, SwlConformanceRef(type: me, proto: c.proto, normal: c)))
        }
        for (made, ref) in conditions {
            if let c = ref.normal, let sig = sema.signature(of: c.context) { made.node.signature = signature(sig) }
            made.node.conditionalRequirements = sema.conditionalRequirements(of: ref).filter { r in
                !(r.kind == .conformance && sema.isInvertible(r.proto!))
            }.map { requirement($0) }
        }
    }

    /// NsilASTContext.declProvider.
    private func layOut(_ d: NominalTypeDecl) {
        guard let decl = nominalOrigin[SwiftObject(d)], decl.kind != .protocol, hasLayout.insert(decl.id).inserted else { return }
        var traits = NsilDeclTraits()
        func lacks(_ name: String, _ always: NsilDeclTraits, _ byArguments: NsilDeclTraits) {
            guard let p = sema.known(name), sema.lacks(decl, p) else { return }
            // `lacks` doesn't look for `extension S: Copyable where ...` if `~Copyable` is there.
            let isConditional = decl.extensions.contains { x in
                x.inheritance?.inheritedTypes.contains { $0.type.lastToken(viewMode: .sourceAccurate)?.text == name && sema.invertible($0.type, from: x) === p } ?? false
            }
            traits.insert(isConditional ? byArguments : always)
        }
        lacks("Copyable", .moveOnly, .copyableIfArguments)
        lacks("Escapable", .nonEscapable, .escapableIfArguments)
        for a in decl.attributes {
            switch types.text(a.name) {
            case "_eagerMove": traits.insert(.eagerMove)
            case "_lexicalLifetimes": traits.insert(.lexical)
            case "_addressableForDependencies": traits.insert(.addressableForDeps)
            case "_rawLayout": traits.insert(.unreferenceableStorage)
            case "_alignment":
                if let list = a.syntax.arguments, let n = swlIntegerValue(list.trimmedDescription) { d.nsilSetAlignment(n) }
            default: break
            }
        }
        if traits != [] { d.nsilSetTraits(traits) }
        if decl.kind != .class, decl.members.contains(where: { $0.kind == .deinitializer }) { d.nsilSetDestructor() }
        if let a = decl.attributes.first(where: { types.text($0.name) == "_rawLayout" }) { rawLayout(d, decl, a); return }
        if let e = d as? EnumDecl {
            let elements = sema.enumElements(of: decl)
            let raw = sema.rawType(of: decl)
            let made = e.nsilSetCases(elements.map { (types.text($0.decl.name), payload($0.decl, decl)) }, rawType: raw.isNone ? nil : type(raw))
            for (i, x) in elements.enumerated() { memberDecls[x.decl.id] = made[i]; made[i].nsilAccess = d.nsilAccess }
        } else {
            let fields = sema.storedProperties(of: decl)
            let made = d.nsilSetFields(fields.map { (storageName($0.decl), type($0.type), $0.decl.modifiers.contains(.let)) })
            for (i, x) in fields.enumerated() {
                memberDecls[x.decl.id] = made[i]
                made[i].nsilAccess = access(sema.access(of: x.decl))
                describe(made[i], x.decl)
                if decl.kind == .struct || x.decl.modifiers.contains(.final) || x.decl.modifiers.contains(.let) || decl.modifiers.contains(.final) {
                    made[i].nsilFlags.insert(.isFinal)
                }
            }
        }
    }

    private func storageName(_ decl: SwlDecl) -> String {
        (decl.modifiers.contains(.lazy) ? "$__lazy_storage_$_" : "") + types.text(decl.name)
    }

    /// `@_rawLayout(like: T)`, `(likeArrayOf: T, count: n)`, `(size:alignment:)`.
    private func rawLayout(_ d: NominalTypeDecl, _ decl: SwlDecl, _ a: SwlAttribute) {
        var l = NsilRawLayout()
        // The attribute has a syntax of its own for this: read as text.
        let text = a.syntax.trimmedDescription.utf8.split { [UInt8(ascii: "("), UInt8(ascii: ")"), UInt8(ascii: ","), UInt8(ascii: " "), UInt8(ascii: "\n")].contains($0) }.map { String(Substring($0)) }
        func parameter(_ name: String) -> BridgedASTType? { sema.contextParams(of: decl).first { types.text($0.name) == name }.map { type(sema.type(of: $0)) } }
        for (i, w) in text.enumerated() {
            let next = i + 1 < text.count ? text[i + 1] : ""
            switch w {
            case "like:", "likeArrayOf:": if let t = parameter(next) { l.like = t } else { _ = unsupported(sema.selfType(of: decl)) }
            case "count:": if let t = parameter(next) { l.count = t } else if let n = swlIntegerValue(next) { l.count = ast.integerType(n) }
            case "size:": l.size = swlIntegerValue(next) ?? 0
            case "alignment:": l.alignment = swlIntegerValue(next) ?? 0
            case "movesAsLike": l.movesAsLike = true
            default: break
            }
        }
        d.nsilSetFields([])
        d.nsilSetRawLayout(l)
    }

    /// A case's payload: `(offset: Int)` is a tuple of one element, `(Int)` isn't.
    private func payload(_ element: SwlDecl, _ owner: SwlDecl) -> BridgedASTType? {
        guard let t = payloadType(element) else { return nil }
        let formal = type(t)
        if !isIndirect(element) { return formal }
        let sig = signature(of: owner)
        return ast.boxType(fields: [(ast.lower(formal, pattern: formal, in: sig), true)], arguments: sig.isNull ? [] : sig.node.params, signature: sig)
    }

    func isIndirect(_ element: SwlDecl) -> Bool {
        sema.hasPayload(element) && (element.modifiers.contains(.indirect) || element.parent?.modifiers.contains(.indirect) == true)
    }

    /// The type that a case carries, or nil.
    func payloadType(_ element: SwlDecl) -> SwlType? {
        guard sema.hasPayload(element) else { return nil }
        let params = sema.params(of: element)
        if params.count == 1, params[0].label.isEmpty { return params[0].type }
        // `(z: Int)` stays a tuple here.
        if params.count == 1 { return types.make(.tuple, 0, [params[0].type.id, params[0].label.id]) }
        return types.tuple(params.map { ($0.type, $0.label) })
    }

    /// A stored property's or an enum case's.
    func member(_ decl: SwlDecl) -> Decl? {
        if let known = memberDecls[decl.id] { return known }
        if let owner = decl.parent?.selfNominal { _ = nominal(owner).nsilResolve() }
        return memberDecls[decl.id]
    }
    func setMember(_ decl: SwlDecl, _ made: Decl) { memberDecls[decl.id] = made }
    /// A stored property's place among its type's.
    func fieldIndex(_ decl: SwlDecl) -> Int? {
        guard let owner = decl.parent?.selfNominal else { return nil }
        return sema.storedProperties(of: owner).firstIndex { $0.decl === decl }
    }
    func caseIndex(_ decl: SwlDecl) -> Int? {
        decl.parent.flatMap { sema.enumElements(of: $0).firstIndex { $0.decl === decl } }
    }

    // MARK: Generics

    func requirement(_ r: SwlRequirement) -> NsilRequirement {
        let subject = type(r.subject)
        switch r.kind {
        case .conformance:
            if let p = nominal(r.proto!) as? ProtocolDecl { return .conformance(subject, p) }
            return .sameType(subject, subject)
        case .superclass: return .superclass(subject, type(r.type))
        case .layout: return .layout(subject, name: swift.Identifier(), isClass: true)
        case .sameType: return .sameType(subject, type(r.type))
        }
    }

    /// Null without parameters.
    func signature(_ sig: SwlSignature?) -> BridgedGenericSignature {
        guard let sig, !sig.params.isEmpty else { return BridgedGenericSignature() }
        if let known = signatureOfNode[ObjectIdentifier(sig)] { return known }
        let (requirements, missing) = names.split(sig)
        var out = requirements.map { requirement($0) }
        for m in missing { out.append(.layout(type(m.subject), name: ast.identifier(m.bit == 0 ? "~Copyable" : "~Escapable"), isClass: false)) }
        let made = ast.genericSignature(sig.params.map { type($0) }, out)
        signatureOfNode[ObjectIdentifier(sig)] = made
        return made
    }
    func signature(of decl: SwlDecl) -> BridgedGenericSignature {
        if let known = signatureTable[decl.id] { return known }
        let made = signature(sema.signature(of: decl))
        signatureTable[decl.id] = made
        return made
    }

    /// NsilASTContext.protocolRequirementsProvider: what holds for the associated types.
    private func requirements(ofProtocol p: ProtocolDecl) -> [NsilRequirement] {
        guard let decl = nominalOrigin[SwiftObject(p)] else { return [] }
        sema.ensureRules(for: decl)
        let me = types.param(0, 0)
        var out = decl.requirementSignature.filter { r in
            (r.subject != me || r.kind == .sameType) && !(r.kind == .conformance && sema.isInvertible(r.proto!))
        }.map { requirement($0) }
        // Those that needn't be copyable; one that was there before says it itself.
        for a in decl.members where a.kind == .associatedType {
            if sema.allInheritedProtocols(of: decl).contains(where: { q in q.members.contains { $0.kind == .associatedType && $0.name == a.name } }) { continue }
            let t = types.member(me, a)
            for (name, inverse) in [("Copyable", "~Copyable"), ("Escapable", "~Escapable")] {
                guard let q = sema.known(name), !sema.satisfies(t, q, sema.signature(of: decl)) else { continue }
                out.append(.layout(type(t), name: ast.identifier(inverse), isClass: false))
            }
        }
        return out
    }

    /// NsilASTContext.typeWitnessProvider: in terms of the conforming type's parameters.
    private func typeWitness(_ c: BridgedConformance, _ name: swift.Identifier) -> BridgedASTType? {
        guard let d = c.node.type.node.decl.decl, let decl = nominalOrigin[SwiftObject(d)], let proto = nominalOrigin[SwiftObject(c.node.proto)] else { return nil }
        guard let ref = sema.conformance(of: sema.selfType(of: decl), to: proto), let normal = ref.normal else { return nil }
        let own = types.name(String(name.str()))
        func declares(_ p: SwlDecl) -> SwlDecl? { p.members.first { $0.kind == .associatedType && $0.name == own } }
        // The witness of one that a protocol above it declares is in the conformance to that protocol.
        let above = declares(proto) == nil ? sema.allInheritedProtocols(of: proto).lazy.compactMap(declares).first : nil
        let t = above.map { sema.typeWitness($0, in: ref) } ?? sema.typeWitness(own, normal)
        return t.isError || t.isNone ? nil : type(t)
    }

    /// The conformance of a formal type; invalid if there is none.
    func conformance(_ t: BridgedASTType, _ proto: SwlDecl) -> BridgedConformance {
        guard let p = nominal(proto) as? ProtocolDecl else { return BridgedConformance() }
        // The declared type's own is the conformance as it is written, not one for its parameters.
        if t.node.kind == .nominal, let d = t.node.decl.decl as? NominalTypeDecl, let c = d.nsilConformances.first(where: { $0.node.proto === p }), c.node.type.type == t.type { return c }
        return ast.lookupConformance(t, p)
    }

    /// The generic arguments of a reference to `decl`: a Pack type of the checker's.
    func arguments(_ subs: SwlType) -> [SwlType] {
        if subs.isNone { return [] }
        return (0..<types.operandCount(subs)).map { types.typeOperand(subs, $0) }
    }
    func substitutions(_ sig: BridgedGenericSignature, _ arguments: [BridgedASTType]) -> BridgedSubstitutionMap {
        sig.isNull ? BridgedSubstitutionMap() : ast.substitutionMap(sig, arguments)
    }
}

extension SwlDecl {
    /// The type whose member it is, or that a function around it is a member of.
    var selfNominalAround: SwlDecl? {
        var at: SwlDecl? = self
        while let d = at { if let n = d.selfNominal { return n }; at = d.parent }
        return nil
    }
}
