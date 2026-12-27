// Declarations for the declaration checker, and making them from syntax trees.
//
// There is one class for every kind of declaration. Making one reads only its
// syntax: names, modifiers, attributes, and the declarations inside it. Everything
// that needs another declaration is a request (swl_sema.swift), answered when first
// asked for and kept in the fields below under "Answers".

public struct SwlModifiers: OptionSet {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    static let `static` = SwlModifiers(rawValue: 1 << 0)
    /// `class func`: static, but can be overridden.
    static let `class` = SwlModifiers(rawValue: 1 << 1)
    static let final = SwlModifiers(rawValue: 1 << 2)
    static let override = SwlModifiers(rawValue: 1 << 3)
    static let mutating = SwlModifiers(rawValue: 1 << 4)
    static let nonmutating = SwlModifiers(rawValue: 1 << 5)
    static let borrowing = SwlModifiers(rawValue: 1 << 6)
    static let consuming = SwlModifiers(rawValue: 1 << 7)
    static let lazy = SwlModifiers(rawValue: 1 << 8)
    static let weak = SwlModifiers(rawValue: 1 << 9)
    static let unowned = SwlModifiers(rawValue: 1 << 10)
    static let unmanaged = SwlModifiers(rawValue: 1 << 11)
    static let indirect = SwlModifiers(rawValue: 1 << 12)
    static let required = SwlModifiers(rawValue: 1 << 13)
    static let convenience = SwlModifiers(rawValue: 1 << 14)
    static let prefix = SwlModifiers(rawValue: 1 << 15)
    static let postfix = SwlModifiers(rawValue: 1 << 16)
    static let `let` = SwlModifiers(rawValue: 1 << 17)
    /// Made by the compiler: a memberwise initialiser, a derived `==`.
    static let implicit = SwlModifiers(rawValue: 1 << 18)
    static let failable = SwlModifiers(rawValue: 1 << 19)
    /// `init!`
    static let failableIUO = SwlModifiers(rawValue: 1 << 20)
    static let throwing = SwlModifiers(rawValue: 1 << 21)
    static let async = SwlModifiers(rawValue: 1 << 22)
    static let `rethrows` = SwlModifiers(rawValue: 1 << 23)
    static let legacyConsuming = SwlModifiers(rawValue: 1 << 24)
    /// A generic parameter `each T` or `let n: Int`.
    static let pack = SwlModifiers(rawValue: 1 << 25)
    static let value = SwlModifiers(rawValue: 1 << 26)
    static let dynamic = SwlModifiers(rawValue: 1 << 27)
    static let infix = SwlModifiers(rawValue: 1 << 28)
    /// Declared in a statement that is itself outside of declarations.
    static let inStatement = SwlModifiers(rawValue: 1 << 29)
    /// Declared inside an expression pattern, by a closure: upstream finds no such name.
    static let inPattern = SwlModifiers(rawValue: 1 << 30)
}

public enum SwlAccess: UInt8, Comparable {
    case `private`, `fileprivate`, `internal`, package, `public`, `open`
    public static func < (a: SwlAccess, b: SwlAccess) -> Bool { a.rawValue < b.rawValue }
    var text: String {
        switch self {
        case .private: return "private"
        case .fileprivate: return "fileprivate"
        case .internal: return "internal"
        case .package: return "package"
        case .public: return "public"
        case .open: return "open"
        }
    }
}

public enum SwlDeclKind: UInt8 {
    case module
    case `struct`, `class`, `enum`, `protocol`
    case `extension`
    case `typealias`, associatedType, genericParam
    case function, initializer, deinitializer, accessor
    case variable, `subscript`, enumElement
    case infixOperator, prefixOperator, postfixOperator, precedenceGroup
    case macro
    var isNominal: Bool { self == .struct || self == .class || self == .enum || self == .protocol }
    var isType: Bool { isNominal || self == .typealias || self == .associatedType || self == .genericParam }
    var isFunction: Bool { self == .function || self == .initializer || self == .deinitializer || self == .accessor }
    var isStorage: Bool { self == .variable || self == .subscript }
    var isOperator: Bool { self == .infixOperator || self == .prefixOperator || self == .postfixOperator }
}

public enum SwlAccessorKind: UInt8 {
    case get, set, read, modify, willSet, didSet, unsafeAddress, unsafeMutableAddress, borrow, mutate, `init`
    /// `yielding borrow` and `yielding mutate`: `_read` and `_modify` with another ABI.
    case yieldingBorrow, yieldingMutate
    var text: String {
        switch self {
        case .get: return "get"
        case .set: return "set"
        case .read: return "_read"
        case .modify: return "_modify"
        case .willSet: return "willSet"
        case .didSet: return "didSet"
        case .unsafeAddress: return "unsafeAddress"
        case .unsafeMutableAddress: return "unsafeMutableAddress"
        case .borrow: return "borrow"
        case .mutate: return "mutate"
        case .`init`: return "init"
        case .yieldingBorrow: return "yielding_borrow"
        case .yieldingMutate: return "yielding_mutate"
        }
    }
}

/// How far a request about a declaration has got.
enum SwlState: UInt8 { case none, running, done }

struct SwlAttribute {
    var name: SwlName
    var syntax: AttributeSyntax
}

/// A parameter as declared. `name` is what the body calls it.
public struct SwlParamDecl {
    var name: SwlName
    var label: SwlName
    var type: SwlType
    var flags: SwlParamFlags
    var hasDefault = false
    /// Its FunctionParameterSyntax or EnumCaseParameterSyntax; none if implicit.
    var syntax: Syntax?
}

public final class SwlDecl {
    /// Index into `SwlSema.decls`.
    let id: Int32
    public let kind: SwlDeclKind
    public internal(set) var name: SwlName
    /// Argument labels of a function, initialiser, subscript or enum element.
    var labels: [SwlName] = []
    /// The declaration this one is inside: a type, extension, function or module.
    unowned(unsafe) let parent: SwlDecl?
    unowned(unsafe) let module: SwlDecl?
    /// Index into the front end's files; -1 for modules and what they make up.
    /// A module's is that of its main file, while the statements in that are checked.
    internal(set) var file: Int32
    /// Where its introducer (`struct`, `func`, a variable's or element's name) is.
    let offset: Int32
    let syntax: Syntax?
    var modifiers: SwlModifiers = []
    var attributes: [SwlAttribute] = []
    /// As written, on it.
    var writtenAccess: SwlAccess?
    var writtenSetterAccess: SwlAccess?

    /// In source order; for a type, not those of its extensions.
    public internal(set) var members: [SwlDecl] = []
    var genericParams: [SwlDecl] = []
    /// Of `some P` parameters, after the written ones.
    var hasOpaqueParams = false
    var genericClause: GenericParameterClauseSyntax?
    var whereClause: GenericWhereClauseSyntax?
    var inheritance: InheritanceClauseSyntax?

    // A generic parameter's place.
    var depth: Int32 = 0
    var index: Int32 = 0

    // Variables and subscripts.
    var accessors: [SwlDecl] = []
    var binding: PatternBindingSyntax?
    /// Where the name is in the binding's tuple pattern.
    var patternPath: [Int] = []
    var typeSyntax: TypeSyntax?
    var accessorKind = SwlAccessorKind.get
    /// An accessor's variable or subscript.
    unowned(unsafe) var storage: SwlDecl?

    // An operator's precedence group, by name.
    var precedenceGroup: SwlName = .empty

    // MARK: Answers

    /// Extensions of a nominal type, in the order of the files.
    var extensions: [SwlDecl] = []
    var conditionalInvertibles: [Int32]?
    /// The type an extension extends, and the form it was written in.
    unowned(unsafe) var extended: SwlDecl?
    var extendedType = SwlType.none
    var extendedState = SwlState.none
    /// A nominal type's members by name, its extensions' included. For a protocol
    /// also its associated types.
    var memberTable: [SwlName: [SwlDecl]] = [:]
    var hasMemberTable = false

    var depthOfParams: Int32 = -1

    var signature: SwlSignature?
    var signatureState = SwlState.none

    /// What the inheritance clause lists.
    var inherited: [SwlInherited] = []
    var inheritedState = SwlState.none
    /// Of Copyable, Escapable and Deinitable: once the clause is known.
    var suppressed: [SwlDecl]?
    /// A protocol with more than `maxInherited`: an error, after which it inherits nothing.
    /// Otherwise each one below it would be as much work, and an error too.
    var inheritsTooMany = false
    var superclass = SwlType.none
    var superclassState = SwlState.none
    /// How many classes there are above; -1 as long as that isn't known.
    var superclassCount: Int32 = -1
    var rawType = SwlType.none

    /// Protocols: everything inherited, itself not included.
    var allInherited: [SwlDecl] = []
    var allInheritedState = SwlState.none
    var allInheritedSet: Set<Int32> = []

    /// The type of a variable, the underlying type of a typealias, the element type
    /// of a subscript, a function's result.
    var type = SwlType.none
    var typeState = SwlState.none
    /// What a function's `throws(E)` names; `any Error` for a plain `throws`.
    var thrownType = SwlType.none
    /// `throws(Never)`, which is no `throws` at all.
    var throwsNever = false
    var params: [SwlParamDecl] = []
    /// The type was written `T!`.
    var isUnwrapped = false
    /// Also `init!`.
    var isImplicitlyUnwrapped: Bool { isUnwrapped || modifiers.contains(.failableIUO) }
    /// A parameter, as the body sees it.
    var isParameter = false
    var hasSendingResult = false
    /// A function's or accessor's `self`, if it is a member.
    var selfFlags: SwlParamFlags = []
    var access: SwlAccess?
    var setterAccess: SwlAccess?
    /// The declaration in a superclass, or the protocol requirement, this one overrides.
    unowned(unsafe) var overridden: SwlDecl?
    var overriddenState = SwlState.none
    /// Associated types: the one that introduced the name.
    unowned(unsafe) var anchorDecl: SwlDecl?

    var conformances: SwlConformanceTable?
    var hasSynthesized = false
    var synthesized: [SwlDecl] = []
    var opaqueConstraints: [SwlType] = []
    /// Associated types while they are being inferred (swl_sema_infer.swift).
    var tentativeWitnesses: [SwlName: SwlType] = [:]
    /// Its conformances are being asked for their associated types, in order.
    var isAskingWitnesses = false
    /// An initialiser of the superclass that this class doesn't have: its entry in the
    /// vtable stops the program.
    var isStub = false
    /// Made to witness this requirement.
    unowned(unsafe) var derivedFor: SwlDecl?
    var bitwiseState = SwlState.none
    var isBitwise = false
    /// `: ~BitwiseCopyable`
    var isNotBitwise = false
    var layoutState = SwlState.none

    /// Rewrite system bookkeeping of a protocol (swl_sema_rewrite.swift).
    var protocolState = SwlState.none
    var protocolComponent: Int32 = -1
    /// Its requirements were given up, or those of one that it names: nothing is worked
    /// out from them any more.
    var isTooComplicated = false
    var writtenRequirements: [SwlRequirement] = []
    var hasWrittenRequirements = false
    var requirementSignature: [SwlRequirement] = []

    init(id: Int32, kind: SwlDeclKind, name: SwlName, parent: SwlDecl?, file: Int32, offset: Int32, syntax: Syntax?) {
        self.id = id
        self.kind = kind
        self.name = name
        self.parent = parent
        self.module = parent.map { $0.kind == .module ? $0 : $0.module! }
        self.file = file
        self.offset = offset
        self.syntax = syntax
    }

    /// The nominal type whose member this is, looking through an extension, once
    /// extensions are bound.
    var nominalParent: SwlDecl? {
        guard let parent else { return nil }
        if parent.kind == .extension { return parent.extended }
        return parent.kind.isNominal ? parent : nil
    }
    /// The nominal type itself, or what an extension extends.
    var selfNominal: SwlDecl? { kind == .extension ? extended : kind.isNominal ? self : nil }
    var isStatic: Bool {
        !modifiers.isDisjoint(with: [.static, .class])
    }
    var isInTypeContext: Bool { parent.map { $0.kind == .extension || $0.kind.isNominal } ?? false }
    /// Whether it is inside a function or a statement, at any depth.
    var isLocal: Bool {
        if modifiers.contains(.inStatement) { return true }
        var at = parent
        while let decl = at {
            if decl.kind.isFunction || decl.kind.isStorage || decl.kind == .enumElement || decl.modifiers.contains(.inStatement) { return true }
            at = decl.parent
        }
        return false
    }
}

/// One entry of an inheritance clause.
struct SwlInherited {
    var type: SwlType
    var syntax: InheritedTypeSyntax
    var isUnchecked = false
    /// `~Copyable` and the like: the protocol taken away.
    var suppressed: SwlDecl?
}

// MARK: - From syntax

extension SwlSema {
    func makeDecl(_ kind: SwlDeclKind, _ name: SwlName, in parent: SwlDecl?, file: Int32 = -1, offset: Int32 = -1, _ syntax: Syntax? = nil) -> SwlDecl {
        let decl = SwlDecl(id: Int32(decls.count), kind: kind, name: name, parent: parent, file: file, offset: offset, syntax: syntax)
        decls.append(decl)
        return decl
    }

    /// Every declaration of a file, with their members.
    func collect(_ file: SwlFile, into module: SwlDecl) {
        for item in file.resolved.statements {
            if case .decl(let decl) = item.item { module.members += makeDecls(decl, in: module, file) }
        }
    }

    func offset(_ node: some SyntaxProtocol, _ file: SwlFile) -> Int32 {
        Int32(file.offset(of: node.positionAfterSkippingLeadingTrivia))
    }

    /// The name of an identifier token, without backquotes.
    func name(_ token: TokenSyntax) -> SwlName {
        types.name(token.identifier.map { id in withExtendedLifetime(token) { id.name } } ?? token.text)
    }
    /// An argument label: `_` is the empty name.
    func label(_ token: TokenSyntax?) -> SwlName {
        guard let token, token.tokenKind != .wildcard else { return .empty }
        return name(token)
    }

    /// A declaration can hold several (`var a, b: Int`). The recursion is over nested
    /// types, bounded by the front end's limit on a tree's height.
    func makeDecls(_ syntax: DeclSyntax, in parent: SwlDecl, _ file: SwlFile) -> [SwlDecl] {
        let index = Int32(file.index)
        func finish(_ decl: SwlDecl, _ attributes: AttributeListSyntax, _ modifiers: DeclModifierListSyntax) {
            addAttributes(attributes, to: decl)
            addModifiers(modifiers, to: decl)
        }
        func nominal(_ kind: SwlDeclKind, _ name: TokenSyntax, _ keyword: TokenSyntax, _ block: MemberBlockSyntax,
                     generics: GenericParameterClauseSyntax?, _ whereClause: GenericWhereClauseSyntax?, _ inheritance: InheritanceClauseSyntax?,
                     _ attributes: AttributeListSyntax, _ modifiers: DeclModifierListSyntax) -> SwlDecl {
            let decl = makeDecl(kind, self.name(name), in: parent, file: index, offset: offset(keyword, file), syntax._syntaxNode)
            decl.genericClause = generics
            decl.whereClause = whereClause
            decl.inheritance = inheritance
            finish(decl, attributes, modifiers)
            for member in block.members { decl.members += makeDecls(member.decl, in: decl, file) }
            return decl
        }
        switch syntax.as(DeclSyntaxEnum.self) {
        case .structDecl(let d):
            return [nominal(.struct, d.name, d.structKeyword, d.memberBlock, generics: d.genericParameterClause, d.genericWhereClause,
                            d.inheritanceClause, d.attributes, d.modifiers)]
        case .classDecl(let d):
            return [nominal(.class, d.name, d.classKeyword, d.memberBlock, generics: d.genericParameterClause, d.genericWhereClause,
                            d.inheritanceClause, d.attributes, d.modifiers)]
        case .actorDecl(let d):
            report("actors are not supported: Wiffer has no concurrency", d.actorKeyword, file)
            return [nominal(.class, d.name, d.actorKeyword, d.memberBlock, generics: d.genericParameterClause, d.genericWhereClause,
                            d.inheritanceClause, d.attributes, d.modifiers)]
        case .enumDecl(let d):
            return [nominal(.enum, d.name, d.enumKeyword, d.memberBlock, generics: d.genericParameterClause, d.genericWhereClause,
                            d.inheritanceClause, d.attributes, d.modifiers)]
        case .protocolDecl(let d):
            return [nominal(.protocol, d.name, d.protocolKeyword, d.memberBlock, generics: nil, d.genericWhereClause,
                            d.inheritanceClause, d.attributes, d.modifiers)]
        case .extensionDecl(let d):
            let decl = makeDecl(.extension, .empty, in: parent, file: index, offset: offset(d.extensionKeyword, file), syntax._syntaxNode)
            decl.whereClause = d.genericWhereClause
            decl.inheritance = d.inheritanceClause
            decl.typeSyntax = d.extendedType
            finish(decl, d.attributes, d.modifiers)
            for member in d.memberBlock.members { decl.members += makeDecls(member.decl, in: decl, file) }
            return [decl]
        case .typeAliasDecl(let d):
            let decl = makeDecl(.typealias, name(d.name), in: parent, file: index, offset: offset(d.typealiasKeyword, file), syntax._syntaxNode)
            decl.genericClause = d.genericParameterClause
            decl.whereClause = d.genericWhereClause
            decl.typeSyntax = d.initializer.value
            finish(decl, d.attributes, d.modifiers)
            return [decl]
        case .associatedTypeDecl(let d):
            let decl = makeDecl(.associatedType, name(d.name), in: parent, file: index, offset: offset(d.associatedtypeKeyword, file), syntax._syntaxNode)
            decl.whereClause = d.genericWhereClause
            decl.inheritance = d.inheritanceClause
            decl.typeSyntax = d.initializer?.value
            finish(decl, d.attributes, d.modifiers)
            return [decl]
        case .functionDecl(let d):
            let text: SwlName
            if case .identifier = d.name.tokenKind { text = name(d.name) } else { text = types.name(d.name.text) }
            let decl = makeDecl(.function, text, in: parent, file: index, offset: offset(d.funcKeyword, file), syntax._syntaxNode)
            decl.genericClause = d.genericParameterClause
            decl.whereClause = d.genericWhereClause
            if case .identifier = d.name.tokenKind { decl.labels = labels(d.signature.parameterClause.parameters) }
            else { decl.labels = d.signature.parameterClause.parameters.map { $0.secondName == nil ? .empty : label($0.firstName) } }
            finish(decl, d.attributes, d.modifiers)
            addEffects(d.signature.effectSpecifiers, to: decl)
            return [decl]
        case .initializerDecl(let d):
            let decl = makeDecl(.initializer, names.`init`, in: parent, file: index, offset: offset(d.initKeyword, file), syntax._syntaxNode)
            decl.genericClause = d.genericParameterClause
            decl.whereClause = d.genericWhereClause
            decl.labels = labels(d.signature.parameterClause.parameters)
            finish(decl, d.attributes, d.modifiers)
            addEffects(d.signature.effectSpecifiers, to: decl)
            if let mark = d.optionalMark { decl.modifiers.formUnion(mark.tokenKind == .exclamationMark ? [.failable, .failableIUO] : .failable) }
            return [decl]
        case .deinitializerDecl(let d):
            let decl = makeDecl(.deinitializer, names.`deinit`, in: parent, file: index, offset: offset(d.deinitKeyword, file), syntax._syntaxNode)
            finish(decl, d.attributes, d.modifiers)
            return [decl]
        case .subscriptDecl(let d):
            let decl = makeDecl(.subscript, names.subscript, in: parent, file: index, offset: offset(d.subscriptKeyword, file), syntax._syntaxNode)
            decl.genericClause = d.genericParameterClause
            decl.whereClause = d.genericWhereClause
            decl.typeSyntax = d.returnClause.type
            // A subscript's parameter names are labels only if written twice.
            decl.labels = d.parameterClause.parameters.map { $0.secondName == nil ? .empty : label($0.firstName) }
            finish(decl, d.attributes, d.modifiers)
            if let block = d.accessorBlock { addAccessors(block, to: decl, file) }
            return [decl]
        case .variableDecl(let d):
            return variables(d, in: parent, file)
        case .enumCaseDecl(let d):
            return d.elements.map { element in
                let decl = makeDecl(.enumElement, name(element.name), in: parent, file: index, offset: offset(element.name, file), Syntax(element))
                decl.labels = element.parameterClause?.parameters.map { label($0.firstName) } ?? []
                finish(decl, d.attributes, d.modifiers)
                return decl
            }
        case .operatorDecl(let d):
            let kind: SwlDeclKind
            switch d.fixitySpecifier.tokenKind {
            case .keyword(.prefix): kind = .prefixOperator
            case .keyword(.postfix): kind = .postfixOperator
            default: kind = .infixOperator
            }
            let decl = makeDecl(kind, types.name(d.name.text), in: parent, file: index, offset: offset(d.operatorKeyword, file), syntax._syntaxNode)
            if let group = d.operatorPrecedenceAndTypes?.precedenceGroup { decl.precedenceGroup = name(group) }
            return [decl]
        case .precedenceGroupDecl(let d):
            return [makeDecl(.precedenceGroup, name(d.name), in: parent, file: index, offset: offset(d.precedencegroupKeyword, file), syntax._syntaxNode)]
        case .macroDecl(let d):
            let decl = makeDecl(.macro, name(d.name), in: parent, file: index, offset: offset(d.macroKeyword, file), syntax._syntaxNode)
            finish(decl, d.attributes, d.modifiers)
            return [decl]
        case .importDecl, .poundSourceLocation, .ifConfigDecl, .missingDecl, .macroExpansionDecl, .editorPlaceholderDecl, .accessorDecl:
            return []
        case .fileDefaultDecl, .unexpectedCodeDecl: return []
        }
    }

    private func labels(_ parameters: FunctionParameterListSyntax) -> [SwlName] { parameters.map { label($0.firstName) } }

    private func variables(_ d: VariableDeclSyntax, in parent: SwlDecl, _ file: SwlFile) -> [SwlDecl] {
        var out: [SwlDecl] = []
        let bindings = Array(d.bindings)
        let isLet = d.bindingSpecifier.tokenKind == .keyword(.let)
        if bindings.contains(where: { $0.accessorBlock != nil }) {
            if bindings.count > 1 { report("'var' declarations with multiple variables cannot have explicit getters/setters", d.bindingSpecifier, file) }
            else if bindings[0].pattern.is(TuplePatternSyntax.self) { report("getter/setter can only be defined for a single variable", bindings[0].pattern, file) }
        }
        for (i, binding) in bindings.enumerated() {
            // `var a, b: Int`: one without a type or a value has the next one's type.
            var type = binding.typeAnnotation?.type
            var next = i + 1
            while type == nil, binding.initializer == nil, bindings[next - 1].initializer == nil, next < bindings.count, bindings[next].initializer == nil {
                type = bindings[next].typeAnnotation?.type
                next += 1
            }
            // Its own stack: tuple patterns nest.
            var stack: [(pattern: PatternSyntax, path: [Int])] = [(binding.pattern, [])]
            var found: [SwlDecl] = []
            while let (pattern, path) = stack.popLast() {
                if let id = pattern.as(IdentifierPatternSyntax.self) {
                    let decl = makeDecl(.variable, name(id.identifier), in: parent, file: Int32(file.index), offset: offset(id.identifier, file), Syntax(d))
                    decl.binding = binding
                    decl.typeSyntax = type
                    decl.patternPath = path
                    if isLet { decl.modifiers.insert(.let) }
                    addAttributes(d.attributes, to: decl)
                    addModifiers(d.modifiers, to: decl)
                    if path.isEmpty, let block = binding.accessorBlock { addAccessors(block, to: decl, file) }
                    found.append(decl)
                } else if let tuple = pattern.as(TuplePatternSyntax.self) {
                    // `var (a): Int` is only in parentheses.
                    if tuple.elements.count == 1, let only = tuple.elements.first, only.label == nil { stack.append((only.pattern, path)); continue }
                    for (k, element) in Array(tuple.elements).enumerated().reversed() { stack.append((element.pattern, path + [k])) }
                }
            }
            if found.isEmpty, parent.kind == .module || parent.selfNominal != nil, !(parent.kind == .module && isMain(file)) {
                report("\(parent.kind == .module ? "global variable" : "property") declaration does not bind any variables", binding.pattern, file)
            }
            // swiftc has no initializer for those (`let` with one value, not a variable each).
            if isLet, let first = found.first, !first.patternPath.isEmpty, binding.initializer != nil, parent.kind == .struct, !first.modifiers.contains(.static) {
                report("binding multiple 'let' stored properties from a single initializer expression in a struct is unsupported", binding.pattern, file)
            }
            out += found
        }
        return out
    }

    private func addAccessors(_ block: AccessorBlockSyntax, to storage: SwlDecl, _ file: SwlFile) {
        func add(_ kind: SwlAccessorKind, _ offset: Int32, _ syntax: Syntax) -> SwlDecl {
            let decl = makeDecl(.accessor, storage.name, in: storage.parent, file: Int32(file.index), offset: offset, syntax)
            decl.accessorKind = kind
            decl.storage = storage
            decl.modifiers.formUnion(storage.modifiers.intersection([.static, .class, .final]))
            storage.accessors.append(decl)
            return decl
        }
        switch block.accessors {
        case .getter:
            _ = add(.get, offset(block, file), Syntax(block))
        case .accessors(let list):
            for accessor in list {
                let kind: SwlAccessorKind
                switch accessor.accessorSpecifier.text {
                case "get": kind = .get
                case "set": kind = .set
                case "_read": kind = .read
                case "read": kind = .yieldingBorrow
                case "_modify": kind = .modify
                case "modify": kind = .yieldingMutate
                case "willSet": kind = .willSet
                case "didSet": kind = .didSet
                case "unsafeAddress": kind = .unsafeAddress
                case "unsafeMutableAddress": kind = .unsafeMutableAddress
                case "borrow": kind = accessor.modifiers.contains { $0.name.text == "yielding" } ? .yieldingBorrow : .borrow
                case "mutate": kind = accessor.modifiers.contains { $0.name.text == "yielding" } ? .yieldingMutate : .mutate
                case "init": kind = .`init`
                default: continue
                }
                let decl = add(kind, offset(accessor.accessorSpecifier, file), Syntax(accessor))
                addAttributes(accessor.attributes, to: decl)
                for modifier in accessor.modifiers { addModifier(modifier, to: decl) }
                if let effects = accessor.effectSpecifiers, effects.throwsClause != nil { decl.modifiers.insert(.throwing) }
            }
        }
    }

    private func addAttributes(_ list: AttributeListSyntax, to decl: SwlDecl) {
        for case .attribute(let attribute) in list {
            guard let name = attribute.attributeName.as(IdentifierTypeSyntax.self)?.name else { continue }
            decl.attributes.append(SwlAttribute(name: self.name(name), syntax: attribute))
        }
    }

    func addModifiers(_ list: DeclModifierListSyntax, to decl: SwlDecl) {
        for modifier in list { addModifier(modifier, to: decl) }
    }

    private func addModifier(_ modifier: DeclModifierSyntax, to decl: SwlDecl) {
        guard case .keyword(let keyword) = modifier.name.tokenKind else { return }
        func access(_ level: SwlAccess) {
            if modifier.detail != nil { decl.writtenSetterAccess = level } else { decl.writtenAccess = level }
        }
        switch keyword {
        case .private: access(.private)
        case .fileprivate: access(.fileprivate)
        case .internal: access(.internal)
        case .package: access(.package)
        case .public: access(.public)
        case .open: access(.open)
        case .static: decl.modifiers.insert(.static)
        case .class: decl.modifiers.insert(.class)
        case .final: decl.modifiers.insert(.final)
        case .override: decl.modifiers.insert(.override)
        case .mutating: decl.modifiers.insert(.mutating)
        case .nonmutating: decl.modifiers.insert(.nonmutating)
        case .borrowing, .__shared: decl.modifiers.insert(.borrowing)
        case .consuming: decl.modifiers.insert(.consuming)
        case .__consuming: decl.modifiers.insert(.legacyConsuming)
        case .lazy: decl.modifiers.insert(.lazy)
        case .weak: decl.modifiers.insert(.weak)
        case .unowned: decl.modifiers.insert(modifier.detail?.detail.text == "unsafe" ? .unmanaged : .unowned)
        case .indirect: decl.modifiers.insert(.indirect)
        case .required: decl.modifiers.insert(.required)
        case .convenience: decl.modifiers.insert(.convenience)
        case .prefix: decl.modifiers.insert(.prefix)
        case .postfix: decl.modifiers.insert(.postfix)
        case .infix: decl.modifiers.insert(.infix)
        case .dynamic: decl.modifiers.insert(.dynamic)
        default: break
        }
    }

    static let noConcurrency = "'_Concurrency' module not imported, required for async"

    private func addEffects(_ effects: FunctionEffectSpecifiersSyntax?, to decl: SwlDecl) {
        guard let effects else { return }
        if let async = effects.asyncSpecifier {
            decl.modifiers.insert(.async)
            if decl.module !== swift { report(Self.noConcurrency, async, in: decl, id: "concurrency") }
        }
        if let clause = effects.throwsClause {
            decl.modifiers.insert(.throwing)
            if clause.throwsSpecifier.tokenKind == .keyword(.rethrows) { decl.modifiers.insert(.`rethrows`) }
        }
    }

    func has(_ decl: SwlDecl, _ attribute: SwlName) -> Bool { decl.attributes.contains { $0.name == attribute } }
}
