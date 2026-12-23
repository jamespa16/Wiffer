// lib/silload: SIL text into NativeSIL (SELF_HOST_ROADMAP.md SH5). siltext says what
// the text says; here names become declarations, types, functions and values.
//
//   sld_context.swift     SldLoader, its errors, and what it keeps
//   sld_scope.swift       generic parameters: signatures and requirements
//   sld_decls.swift       nominal types, protocols, conformances, from the headers
//   sld_types.swift       types
//   sld_members.swift     `#C.m!getter`
//   sld_functions.swift   functions: header, attributes, arguments, blocks
//   sld_insts.swift       instructions
//   sld_keypath.swift     patterns of key paths, both ways
//   sld_items.swift       globals, vtables, witness tables, debug scopes, whole modules
//   sld_print.swift       and back: SldPrinter, functions, globals and tables as siltext's
//                         model, and so as text
//   sld_print_body.swift  blocks, instructions, their numbers and comments
//   sld_print_types.swift types, signatures, `#C.m!getter`, conformances
//   sld_verify.swift      sldVerify, for functions that anybody made; its steps are in
//                         sld_verify_{types,flow,ownership}.swift
//
// The text can come from anywhere: whatever it says ends in a value or an SldError.

struct SldError: Error {
    var message: String
    /// The function, global or table, and the number of the instruction, or -1.
    var item = StxName.none
    var instruction = -1
    init(_ message: String) { self.message = message }
}

/// Words that the loader looks for.
struct SldWords {
    let anyObject, any, selfWord, optional, swift, copyable, escapable, fixedArray, borrow: StxName
    let thin, thick, objcMetatype, weak, unowned, unmanaged, moveOnly, blockStorage, dynamicSelf, packElement: StxName
    let direct, indirect, escaping, lifetime, _lifetime, tailElems, none, opDeref, never, nonisolated: StxName
    init(_ c: StxContext) {
        anyObject = c.intern("AnyObject"); any = c.intern("Any"); selfWord = c.intern("Self"); optional = c.intern("Optional")
        swift = c.intern("Swift"); copyable = c.intern("Copyable"); escapable = c.intern("Escapable")
        fixedArray = c.intern("FixedArray"); borrow = c.intern("Borrow")
        thin = c.intern("thin"); thick = c.intern("thick"); objcMetatype = c.intern("objc_metatype")
        weak = c.intern("sil_weak"); unowned = c.intern("sil_unowned"); unmanaged = c.intern("sil_unmanaged")
        moveOnly = c.intern("moveOnly"); blockStorage = c.intern("block_storage"); dynamicSelf = c.intern("dynamic_self")
        packElement = c.intern("pack_element"); direct = c.intern("direct"); indirect = c.intern("indirect")
        escaping = c.intern("escaping"); lifetime = c.intern("lifetime"); _lifetime = c.intern("_lifetime")
        tailElems = c.intern("tail_elems"); none = c.intern("none"); opDeref = c.intern("op_deref"); never = c.intern("Never"); nonisolated = c.intern("nonisolated")
    }
}

/// What NativeSIL has no use for and the text shows.
final class SldNames {
    /// The numbers in `@opened(3, any P) Self` and `@pack_element(3) T`, by environment.
    var opened: [Int: StxName] = [:]
    /// The names in the signature of an open_pack_element, by environment.
    var packParameters: [Int: [StxName]] = [:]
}

/// Loads one module. The loader must outlive every reference to something in the module
/// (nativesil's README.md); it owns both.
final class SldLoader {
    let ctx: StxContext
    let table: StxTypeTable
    let library, main: ModuleDecl
    let words: SldWords
    /// The scope of types outside anything generic.
    let root: SldScope

    // sld_scope.swift
    var scopes: [SldScopeKey: SldScope] = [:]
    var scopeCount = 1
    var associatedTypeOwners: [StxName: [Int]]? = nil
    // sld_types.swift
    var typeDepth = 0
    /// The number that stands for the text of an `@opened("...")`, and back.
    var openedIDs: [StxName: Int] = [:]
    /// What only printing needs.
    let names = SldNames()
    var localTypes: [(SldScope, UInt64)] = []
    /// The signature of open_pack_element's archetypes, by number, in this function.
    var packScopes: [Int: SldScope] = [:]
    var existentialScopes: [StxType: SldScope] = [:]
    // sld_decls.swift
    var indexed = 0
    var libraryIndex: [StxName: Int] = [:], mainIndex: [StxName: Int] = [:]
    var nominals: [Int: NominalTypeDecl] = [:]
    var declIndex: [SwiftObject: Int] = [:]
    var declScopes: [Int: SldScope] = [:]
    var inProgress: Set<Int> = []
    var conformancesByDecl: [Int: [StxDeclConformance]]? = nil
    var unknownDecls: [StxName: NominalTypeDecl] = [:]
    var protocolNames: Set<StxName> = [], scannedTypes = 0
    /// Modules that a type may be qualified with.
    var moduleNames: Set<StxName> = []
    // sld_members.swift
    var members: [SldMemberKey: Decl] = [:]
    var membersByPath: [StxDeclRef: [Decl]] = [:]
    // sld_functions.swift
    let attributeKinds: [StxName: SldFunctionAttribute]
    var defined: Set<SwiftObject> = []
    var parameterDecls: [StxName: ParamDecl] = [:]
    // sld_insts.swift
    let instAttributes: [StxName: SldAttribute]
    let instKinds: [NsilInstKind?]
    // sld_items.swift
    var debugScopes: [UInt32: NsilDebugScope] = [:]
    /// Raw SIL of a program: its variables have declarations, which the text only shows by
    /// their names. Passes for -Onone keep the values of such variables alive. Off for the
    /// library's functions, whose variables have none in swiftc either.
    public var declaresVariables = false
    var variableDecls: [StxName: (var: VarDecl?, let: VarDecl?)] = [:]
    /// As upstream's reader, a function's own scope for its body, if the module's text has no
    /// scopes: to dead-debug-variable-elimination a variable without a scope is dead.
    var bodyScope: NsilDebugScope? = nil
    /// The line of the instruction that is being read, if the text comes with lines.
    var instLine: UInt32 = 0
    /// Functions whose scope has not come yet.
    var unplaced: [UInt32: [(Function, StxLocation)]] = [:]

    /// Names of types that no header declares, in the order in which they were met. Such a
    /// type is a struct (or a protocol, where only one makes sense) of unknown layout.
    private(set) var unknownTypes: [StxName] = []
    /// Problems with declarations, found when somebody asked for a layout.
    var problems: [SldError] = []
    /// Attributes of functions and instructions that NativeSIL keeps as text.
    var otherAttributes: [StxName: Int] = [:]

    // Stored properties are released in this order, and nothing may refer to a declaration
    // or a function when its context goes.
    let module: NsilModule
    let ast: NsilASTContext

    /// `types`: the declarations of the standard library, up to `endLibrary()`, and then
    /// the program's. All must be there before anything else is loaded.
    init(_ types: StxTypeTable, moduleName: String = "main") {
        table = types
        ctx = types.ctx
        words = SldWords(ctx)
        ast = NsilASTContext()
        library = ast.makeModule("Swift")
        main = ast.makeModule(moduleName)
        module = NsilModule(ast, swiftModule: main)
        root = SldScope(id: 0)
        attributeKinds = SldFunctionAttribute.names(ctx)
        instAttributes = SldAttribute.names(ctx)
        instKinds = sldInstKinds()
        moduleNames = [words.swift, ctx.intern(moduleName), ctx.intern("SwiftShims"), ctx.intern("__C")]
        // The callbacks only run while the loader is there: it owns the context.
        unowned(unsafe) let me = self
        ast.declProvider = { me.provideLayout($0) }
        ast.typeWitnessProvider = { me.typeWitness($0, $1) }
        ast.stdlibDeclProvider = { me.libraryDecl($0) }
        ast.protocolRequirementsProvider = { me.protocolRequirements($0) }
    }

    deinit { ast.declProvider = nil; ast.stdlibDeclProvider = nil; ast.typeWitnessProvider = nil; ast.protocolRequirementsProvider = nil }

    func identifier(_ n: StxName) -> swift.Identifier { ast.intern(string(n)) }

    /// The bytes of a name, which stay where they are as long as the AST context.
    func string(_ n: StxName) -> BridgedStringRef { interned(Array(ctx.bytes(n))) }

    func interned(_ b: [UInt8]) -> BridgedStringRef {
        if b.isEmpty { return BridgedStringRef() }
        return b.withUnsafeBufferPointer { ast.intern(BridgedStringRef(data: $0.baseAddress, count: $0.count)).str() }
    }

    func noteUnknown(_ n: StxName) { unknownTypes.append(n) }

    func unsupported(_ what: String) -> SldError { SldError("NativeSIL has no " + what) }
}
