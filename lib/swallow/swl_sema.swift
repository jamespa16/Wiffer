// Swallow's declaration checker (SELF_HOST_ROADMAP.md SH7): what every
// declaration of a program and the stdlib means. Types of variables and functions,
// generic signatures, conformances with their witnesses, and stored layouts; not
// what is inside function bodies (SH8).
//
//   let front = SwlFrontEnd(...); front.addModule("Swift", ...); front.addModule("main", ...)
//   let sema = SwlSema(front)
//   sema.checkAll(sema.modules[1])              // or ask about single declarations:
//   sema.interfaceType(of: decl); sema.signature(of: decl); sema.conformance(of: type, to: proto)
//   for d in sema.diagnostics { print(front.format(d)) }
//
// # Representation
//
// - Declarations (swl_sema_decls.swift) are objects of one class, made from the
//   resolved trees when a module is added. They keep their syntax nodes; bodies and
//   initial values are not looked at. The checker never uses `SwlFile.tree`.
// - Types (swl_sema_types.swift) are interned: 32-bit numbers, equal if and only if
//   the types are. No sugar, no archetypes.
// - What is known about generic parameters is in a SwlSignature: a minimal list of
//   requirements (swl_sema_generics.swift), and the rewrite system that answers
//   questions about it (swl_sema_rewrite.swift). Protocols share one rewrite system,
//   to which each group of mutually dependent protocols is added once.
//
// # Requests
//
// Everything is worked out when first asked for and kept in the declaration. A
// request marks its field as running; if it is asked again meanwhile, that is a
// cycle: it is reported where it makes the program wrong (`struct A { let a: A }`,
// `class A: A`), or answered with what is known so far where Swift allows it. Requests
// nest as deep as declarations depend on each other, so `enter` counts them and
// gives up with an error at `maxRequestDepth`.
//
// Work that a program can make arbitrarily large has a limit, with an error where it is
// reached: rules looked at for a signature (`maxRuleWork`, `maxMinimizing`), inherited
// protocols (`maxInherited`), steps of `reduce` and of the associated type search.
//
// # What it reports
//
// Whatever makes an answer impossible is reported by the request that needed it: an
// unknown type, a cycle, a missing witness. `checkAll` asks everything about a module,
// and then the rules that are broken without that (swl_sema_rules.swift): arguments
// that don't meet a generic type's requirements, repeated declarations, `override`,
// noncopyable values in copyable types, inheritance clauses. Not reported: what needs
// an expression's type, availability, concurrency, and a type less accessible than
// the declaration that uses it.
//
// # Size
//
// Declarations, types and rules are small next to the syntax trees: the stdlib's
// 17,000 declarations with all answers about them are 65 MB on 102 MB of trees.
//
// # Who uses it
//
// - SH8 asks `lookup…` for names, `interfaceType`, `signature(of:)` with its queries,
//   `conformance` and `substitute`; inside a body, SwiftLexicalLookup finds local
//   names, and `lookupUnqualified` starts where it stops, at the enclosing
//   declaration. A variable whose type comes from its initial value asks
//   `inferInitializerType`, which knows the simple cases; SH8 replaces the rest.
// - SH9 and the layout query use `storedProperties(of:)`, `enumElements(of:)`,
//   `witness(for:in:)` and `requirementSignature`.
//
// SwiftLexicalLookup is not used for declarations: its answers are syntax nodes
// that would have to be mapped back, and our own walk over `parent` is a few lines.

/// Names the checker looks for.
struct SwlNames {
    let `init`, `deinit`, `subscript`, bigSelf, bigAny: SwlName
    let Copyable, Escapable, Deinitable, BitwiseCopyable, Sendable, SendableMetatype, Error, AnyObject: SwlName
    let Swift, SwiftShims, Builtin: SwlName
    let rawValue, RawValue, allCases, AllCases, hashValue, hash, into, equals: SwlName
    let usableFromInline, silgenName, available, implements, nonoverride, reparentable, borrowed, marker, objc: SwlName
    let unchecked, frozen, inlinable, transparent, nonEphemeral: SwlName

    init(_ t: SwlTypes) {
        // Not the name that `init` in backquotes is: a case or a function can be called that.
        `init` = t.special("init"); `deinit` = t.name("deinit"); `subscript` = t.name("subscript")
        bigSelf = t.name("Self"); bigAny = t.name("Any")
        Copyable = t.name("Copyable"); Escapable = t.name("Escapable"); Deinitable = t.name("Deinitable")
        BitwiseCopyable = t.name("BitwiseCopyable"); Sendable = t.name("Sendable"); SendableMetatype = t.name("SendableMetatype")
        Error = t.name("Error"); AnyObject = t.name("AnyObject")
        Swift = t.name("Swift"); SwiftShims = t.name("SwiftShims"); Builtin = t.name("Builtin")
        rawValue = t.name("rawValue"); RawValue = t.name("RawValue"); allCases = t.name("allCases"); AllCases = t.name("AllCases")
        hashValue = t.name("hashValue"); hash = t.name("hash"); into = t.name("into"); equals = t.name("==")
        usableFromInline = t.name("usableFromInline"); silgenName = t.name("_silgen_name"); available = t.name("available"); implements = t.name("_implements")
        nonoverride = t.name("_nonoverride"); reparentable = t.name("reparentable"); borrowed = t.name("_borrowed"); marker = t.name("_marker"); objc = t.name("objc")
        unchecked = t.name("unchecked"); frozen = t.name("frozen"); inlinable = t.name("inlinable"); transparent = t.name("_transparent")
        nonEphemeral = t.name("_nonEphemeral")
    }
}

/// Whether and how willingly a declaration is used.
struct SwlUsability: OptionSet {
    let rawValue: UInt8
    static let unavailable = SwlUsability(rawValue: 1), unavailableInEmbedded = SwlUsability(rawValue: 2), disfavored = SwlUsability(rawValue: 4), unavailableInSwift = SwlUsability(rawValue: 8), deprecated = SwlUsability(rawValue: 16)
}

public final class SwlSema {
    public let front: SwlFrontEnd
    public let types = SwlTypes()
    let names: SwlNames
    /// Every declaration; `SwlDecl.id` is its index.
    public internal(set) var decls: [SwlDecl] = []
    public internal(set) var modules: [SwlDecl] = []
    /// The module called Swift, or the first one if there is none (small tests).
    private(set) var swift: SwlDecl!
    private(set) var builtin: SwlDecl!
    public internal(set) var diagnostics: [SwlDiagnostic] = []
    /// Variables whose type needs SH8, with why.
    var shortParamNames: [Int32: String]?
    public internal(set) var needsExpressionChecker: [SwlDecl] = []

    // Requests.
    /// Of one protocol, directly or not: each is a rule for each that inherits it. No
    /// protocol of the stdlib has a third as many.
    static let maxInherited = 64
    /// From a class up to the last above it, both included. What looks at all of them for each
    /// is that much work.
    static let maxClasses: Int32 = 900
    /// Up to 2.7 KB of stack each. The programs here and the stdlib need 9.
    static let maxRequestDepth = 64
    private var requestDepth = 0
    private(set) var deepestRequest = 0

    // Caches of the other files.
    var knownDecls: [SwlName: SwlDecl] = [:]
    var opaqueParams: [SyntaxIdentifier: SwlDecl] = [:]
    var opaqueResults: [SyntaxIdentifier: SwlType] = [:]
    /// `_` in a type: something that is worked out, as the arguments that `Array` lacks.
    lazy var placeholder: SwlDecl = {
        let made = makeDecl(.struct, types.name("_"), in: swift ?? modules.first), param = makeDecl(.genericParam, types.name("_"), in: made)
        made.depthOfParams = 0
        param.depth = 0
        param.index = 0
        made.genericParams = [param]
        return made
    }()
    var rewriteSymbols = SwlSymbolTable()
    var protocolRules: SwlRewriteSystem!
    var signatures: [SwlSignatureKey: SwlSignature] = [:]
    /// Type parameters that are a concrete type and have other requirements, by signature and by declaration.
    var concreteClashes: [SwlSignatureKey: [SwlClash]] = [:]
    var conflicts: [SwlSignatureKey: (SwlType, SwlType)] = [:]
    var clashes: [Int32: [SwlClash]] = [:]
    /// Protocols whose rules are being made. A signature made meanwhile may lack some of
    /// them, so it isn't kept.
    var openProtocols = 0
    /// Rules looked at while completing systems of rules, to stop where a program makes
    /// that too much; and the most that one declaration's minimal requirements took.
    var ruleWork = 0
    /// The concrete types that `reduce` is working on, and how often it was asked.
    var reducing: [(type: SwlType, system: SwlRewriteSystem)] = []
    var reduceSteps = 0
    /// Set by a type that is found inside itself: `T == [T]`.
    var sawEndless = false
    var mostMinimizing = 0
    /// Declarations with `@_implements(P, name)`, by protocol.
    var implementers: [Int32: [SwlDecl]] = [:]
    /// By protocol: `namedTypes(of:)`.
    var namedAssociatedTypes: [Int32: [SwlDecl]] = [:]
    /// Extensions of an associated type, `extension String.StringInterpolation`.
    var boundByWitness: Set<Int32> = []
    /// The class of `protocol P: C`, or none.
    var protocolSuperclasses: [Int32: SwlType] = [:]
    var writtenSelfSuperclasses: [Int32: SwlType] = [:]
    var hiddenAliasNames: [Int32: Set<SwlName>] = [:]

    /// As swiftc's `-package-name`: without one `package` is an error.
    public var packageName: String?
    /// `SwlExprChecker.behavior` of the nominal types that were asked about.
    var behaviors: [SwlBehavior?] = []
    /// Steps of the solver for one expression.
    var workLimit = SwlExprChecker.maxWork

    public init(_ front: SwlFrontEnd) {
        self.front = front
        names = SwlNames(types)
        builtin = makeDecl(.module, names.Builtin, in: nil)
        protocolRules = SwlRewriteSystem(base: nil)
        for module in front.modules { add(module) }
        if let never = known("Never") { types.never = types.nominal(never) }
        if let error = known(names.Error) { types.anyError = types.existential([error]) }
        for decl in decls where !decl.attributes.isEmpty {
            guard let attribute = decl.attributes.first(where: { $0.name == names.implements }), case .implementsArguments(let args)? = attribute.syntax.arguments,
                  let proto = nominal(namedBy: args.type, from: decl) else { continue }
            implementers[proto.id, default: []].append(decl)
        }
    }

    /// A module's declarations, and the types its extensions extend.
    private func add(_ module: SwlModule) {
        let decl = makeDecl(.module, types.name(module.name), in: nil)
        modules.append(decl)
        if swift == nil || decl.name == names.Swift { swift = decl }
        for file in module.files where !file.isOverLimit { collect(file, into: decl) }
        for member in decl.members where member.kind != .extension { decl.memberTable[member.name, default: []].append(member) }
        decl.hasMemberTable = true
        fillMemberTables(of: decl)
        bindExtensions(of: decl)
    }

    deinit {
        // Declarations refer to each other both ways.
        for decl in decls {
            decl.members = []; decl.accessors = []; decl.extensions = []; decl.memberTable = [:]
            decl.genericParams = []; decl.synthesized = []; decl.conformances = nil; decl.signature = nil
            decl.allInherited = []; decl.writtenRequirements = []; decl.requirementSignature = []
        }
    }

    // MARK: Requests

    /// Bodies being checked for what is around them: closures in closures (about 1.2 KB of
    /// stack each), and initial values that a variable's type comes from and `settleChain`
    /// didn't find (5.5 KB each), which count as `openValue`.
    var openBodies = 0
    static let openValue: Int = 6
    /// Variables that `settleChain` is at, and those that it found in a circle.
    var settling: Set<Int32> = [], tangled: Set<Int32> = []
    static let maxOpenBodies = 120

    /// Runs one request, unless requests are nested too deeply.
    func enter<T>(_ decl: SwlDecl, _ fallback: T, _ body: () -> T) -> T {
        guard requestDepth < SwlSema.maxRequestDepth else {
            report("'\(describe(decl))' depends on too long a chain of other declarations", decl)
            return fallback
        }
        requestDepth += 1
        if requestDepth > deepestRequest { deepestRequest = requestDepth }
        defer { requestDepth -= 1 }
        return body()
    }

    // MARK: Messages

    func report(_ message: String, _ node: some SyntaxProtocol, _ file: SwlFile, id: String = "sema") {
        report(message, file: Int32(file.index), file.range(of: node), id)
    }
    func report(_ message: String, _ node: some SyntaxProtocol, in decl: SwlDecl, id: String = "sema") {
        guard decl.file >= 0 else { return }
        report(message, node, front.files[Int(decl.file)], id: id)
    }
    func report(_ message: String, _ decl: SwlDecl, id: String = "sema") {
        guard decl.file >= 0 else { return }
        report(message, file: decl.file, SwlRange(Int(decl.offset), Int(decl.offset)), id)
    }
    func report(_ message: String, file: Int32, _ range: SwlRange, _ id: String) {
        // The same type can be resolved for more than one reason.
        if diagnostics.count > 10_000 { return }
        if let last = diagnostics.last, last.range == range, last.file == Int(file), last.message == message { return }
        if reported.insert("\(file):\(range.start):" + message).inserted {
            diagnostics.append(SwlDiagnostic(severity: .error, message: message, id: "Swallow." + id, file: Int(file), range: range))
        }
    }
    private var reported: Set<String> = []
    /// How many parts of a type `text` still writes below `shown`; nil is all of them.
    var partsLeft: Int?
    private(set) lazy var attributeKinds = makeAttributeKinds()
    private(set) lazy var simpleAttributes = makeSimpleAttributes()
    private(set) lazy var attributeNames = Set(swlAttributeNames.split(whereSeparator: { $0 == " " || $0 == "\n" }).map { String($0) })
    /// Takes back what was said after the first `count` messages.
    func withdraw(after count: Int) {
        for d in diagnostics[count...] { reported.remove("\(d.file):\(d.range.start):" + d.message) }
        diagnostics.removeSubrange(count...)
    }

    // MARK: Of the expression checker (swl_stmt_check.swift)
    var specializedCache: [Int64: Bool] = [:]
    var operatorTable: [SwlName: [SwlDecl]]?
    var assignmentOperators: [SwlName: Bool] = [:]
    /// Initial values that were checked for the types of their variables.
    var initializers: [Int32: SwlBody] = [:]
    /// The body that a local variable with accessors, or a lazy one, is in, until it has
    /// been checked there: its value can use what is around it.
    var localHomes: [Int32: (checker: SwlExprChecker, node: Int32)] = [:]
    /// The same for default values that a call has asked for, by function and parameter.
    var defaults: [Int64: SwlBody] = [:]
    var defaultTypes: [Int64: SwlType] = [:]
    var initializing: Set<Int32> = []
    /// The statements outside of declarations, by file, once a name in them is asked for.
    var topLevels: [Int: SwlTopLevel] = [:]
    /// By a declaration's id: whether it, or what it is in, can't be used in Embedded Swift.
    var unavailableDecls: [Int32: SwlUsability] = [:]
    var usabilities: [Int32: SwlUsability] = [:]
    /// Whether a file has a `guard` outside of declarations.
    var hasTopLevelGuard: [Int: Bool] = [:]
    public internal(set) var exprWork = 0
    /// Pairs of operators' functions, by their ids: whether the first refines the second.
    var refinements: [Int64: Bool] = [:]
    public internal(set) var mostExprWork = 0
    var genericUses: [SwlGenericUse] = []
    /// `throws(E)` in function types: E is checked at the end too.
    var thrownUses: [(type: SwlType, owner: SwlDecl, syntax: Syntax)] = []
    var knownUses: Set<SwlGenericUse.Key> = []
    /// Tuples' elements, and function types' and closures' parameters that don't say who
    /// owns them: these have to be copyable.
    var copyUses: [(type: SwlType, isParam: Bool, owner: SwlDecl, syntax: Syntax)] = []
    var inlineParams: [Int32: [Int]] = [:]
    /// `T: ~Copyable` and the like, and compositions with `~Copyable` in them.
    var suppressions: [(subject: SwlType, proto: SwlDecl, owner: SwlDecl)] = []
    var mixedCompositions: [(type: SwlType, owner: SwlDecl, syntax: Syntax)] = []
    struct CopyKey: Hashable { var type: SwlType; var isParam: Bool; var owner: Int32 }
    var knownCopies: Set<CopyKey> = []

    func file(of decl: SwlDecl) -> SwlFile { front.files[Int(decl.file)] }

    /// A declaration's name for a message: `f(a:_:)`, `S.init(x:)`.
    public func describe(_ decl: SwlDecl) -> String {
        var out = fullName(decl)
        var at = decl.parent
        while let parent = at {
            if let nominal = parent.selfNominal { out = types.text(nominal.name) + "." + out }
            at = parent.kind == .extension ? nil : parent.parent
        }
        return out
    }

    /// Name and labels: `f(a:_:)`.
    public func fullName(_ decl: SwlDecl) -> String {
        var out = types.text(decl.name)
        switch decl.kind {
        case .function, .initializer, .subscript: break
        case .enumElement: if decl.labels.isEmpty { return out }
        case .accessor: return decl.accessorKind.text + " for " + (decl.storage.map { fullName($0) } ?? out)
        case .extension: return "extension of " + (decl.extended.map { types.text($0.name) } ?? "unknown")
        default: return out
        }
        out += "("
        for label in decl.labels { out += (label.isEmpty ? "_" : types.text(label)) + ":" }
        return out + ")"
    }
}
