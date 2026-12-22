// NativeSIL as siltext's model, and so as text. Everything here comes from the module: what
// NativeSIL doesn't keep is not printed (README.md, "What printing loses").

final class SldPrinter {
    let ctx: StxContext
    let module: NsilModule
    let names: SldNames
    let words: SldPrintWords
    /// Per opcode, the attributes it can have, in the order of the text.
    let attributes: [StxName: SldAttribute]
    /// The opcode of each kind, by its raw value.
    let opcodes: [StxOpcode?]

    /// Upstream's -sil-print-types and -sil-print-ownership: at every operand, its type;
    /// and at every result, its ownership.
    var printsTypes = false, printsOwnership = false

    // sld_print_types.swift; by SldNaming.
    var memo: [[UnsafeMutableRawPointer: StxType]] = [[:], [:], [:]]
    var parameterNames: [[Int: StxName]] = [[:], [:], [:]]
    var interfaceTypes: [SwiftObject: StxType] = [:]
    // Debug scopes, in the order in which the text needs them.
    var scopeIDs: [UnsafeMutablePointer<BridgedSwiftObject>: UInt32] = [:]
    var newScopes: [StxScope] = []

    init(_ module: NsilModule, _ ctx: StxContext, _ names: SldNames) {
        self.module = module; self.ctx = ctx; self.names = names
        words = SldPrintWords(ctx)
        attributes = SldAttribute.names(ctx)
        var all = [StxOpcode?](repeating: nil, count: 256)
        for (i, k) in sldInstKinds().enumerated() where i != Int(StxOpcode.is_escaping_closure.rawValue) {
            if let k { all[Int(k.rawValue)] = StxOpcode(rawValue: UInt16(i)) }
        }
        opcodes = all
    }

    convenience init(_ l: SldLoader) { self.init(l.module, l.ctx, l.names) }

    // MARK: text

    /// A function as upstream prints it; `debugInfo`: with its scopes and locations.
    func text(_ f: Function, debugInfo: Bool = false, comments: Bool = true) -> [UInt8] {
        let p = StxPrinter(ctx)
        p.comments = comments
        let item = function(f, debugInfo: debugInfo)
        for s in newScopes { p.print(.scope(s)) }
        p.print(.function(item))
        return p.out.bytes
    }

    /// The whole module, in upstream's order. `declarations`: the Swift declarations, which
    /// NativeSIL doesn't have.
    func text(debugInfo: Bool = false, declarations: [StxItem] = []) -> [UInt8] {
        let p = StxPrinter(ctx)
        p.print(stage())
        for d in declarations { p.print(d) }
        each(debugInfo: debugInfo) { p.print($0) }
        p.print(.end)
        return p.out.bytes
    }

    // MARK: items

    func stage() -> StxItem {
        .stage(ctx.intern(module.stage == .Raw ? "raw" : module.stage == .Canonical ? "canonical" : "lowered"))
    }

    /// Every item, after the declarations.
    func each(debugInfo: Bool, _ body: (StxItem) -> Void) {
        for g in module.globals { body(.global(global(g))) }
        for f in module.functions where !f.nsilIsOnlyMentioned {
            let item = function(f, debugInfo: debugInfo)
            for s in newScopes { body(.scope(s)) }
            body(.function(item))
        }
        for t in module.vTables { body(.vtable(vtable(t))) }
        for t in module.witnessTables { body(.witnessTable(witnessTable(t))) }
        for t in module.defaultWitnessTables { body(.witnessTable(witnessTable(t))) }
        for x in module.properties {
            let p = StxProperty()
            p.property = reference(x.property)
            p.signature = signature(x.signature, .positions)
            p.attributes = x.attributes.map { inBrackets($0) }
            if let c = x.component {
                var out: [StxArg] = []
                keyPathComponent(c, &out)
                p.body.args = out
            }
            body(.property(p))
        }
        for d in module.deinits {
            var x = StxMoveOnlyDeinit()
            x.typeName = name(d.decl.nsilName)
            if d.isSerialized { x.attributes = [bracketed(Array("serialized".utf8))] }
            x.function = name(BridgedFunction(obj: d.function).getName())
            body(.moveOnlyDeinit(x))
        }
        for d in module.specializedDeinits {
            var x = StxMoveOnlyDeinit()
            x.type = type(d.type)
            x.function = name(BridgedFunction(obj: d.function).getName())
            body(.moveOnlyDeinit(x))
        }
    }

    func linkage(_ l: BridgedLinkage, isDefinition: Bool) -> StxName {
        switch l {
        case .Public: return isDefinition ? .none : ctx.intern("public")
        case .PublicExternal: return isDefinition ? ctx.intern("public_external") : .none
        case .PublicNonABI: return ctx.intern("non_abi")
        case .Package: return ctx.intern("package")
        case .PackageNonABI: return ctx.intern("package_non_abi")
        case .Hidden: return ctx.intern("hidden")
        case .Shared: return ctx.intern("shared")
        case .Private: return ctx.intern("private")
        case .PackageExternal: return ctx.intern("package_external")
        case .HiddenExternal: return ctx.intern("hidden_external")
        }
    }

    /// `[text]`. The text is all in the name, which is printed as it is.
    private func bracketed(_ s: [UInt8]) -> StxType { ctx.internType(.words, name: ctx.intern(s)) }
    /// From text that has its brackets.
    private func inBrackets(_ t: BridgedStringRef) -> StxType { bracketed(Array(ctx.bytes(name(t)).dropFirst().dropLast())) }

    // MARK: functions

    /// The order in which upstream prints attributes (SILFunction::print).
    private static let attributeOrder: [StaticString] = [
        "transparent", "serialized_for_package", "serialized", "back_deployed_thunk", "thunk", "signature_optimized_thunk",
        "reabstraction_thunk", "distributed_thunk", "distributed_proxy_adapter_thunk", "dynamically_replacable", "distributed",
        "runtime_accessible", "lexical_lifetimes", "no_onstack_pack_metadata", "unsafe_nonescapable_result", "exact_self_class",
        "without_actually_escaping", "ownership_for_trivial", "global_init", "global_init_once_fn", "lazy_getter", "weak_imported",
        "export_interface", "export_implementation", "available", "isolation", "noinline", "heuristic_always_inline", "always_inline",
        "Onone", "Ospeed", "Osize", "no_locks", "no_allocation", "no_runtime", "no_existentials", "no_objc_bridging",
        "manual_ownership", "perf_constraint", "readonly", "readnone", "readwrite", "releasenone", "dynamic_replacement_for",
        "ref_adhoc_requirement_witness", "objc_replacement_for", "_semantics", "_specialize", "specialized", "used", "section",
        "asmname", "clang", "canonical", "stage", "ossa", "opaque", "stack_protection",
    ]

    private func rank(_ text: BridgedStringRef) -> Int {
        guard let p = text.data else { return Self.attributeOrder.count }
        var n = 1       // after the bracket
        while n < text.count, StxParser.isIdent(p[n]) { n += 1 }
        for (i, s) in Self.attributeOrder.enumerated() where s.utf8CodeUnitCount == n - 1 {
            if UnsafeBufferPointer(start: s.utf8Start, count: n - 1).elementsEqual(UnsafeBufferPointer(start: p + 1, count: n - 1)) { return i }
        }
        return Self.attributeOrder.count
    }

    private func functionAttributes(_ f: Function) -> [StxType] {
        var all: [(rank: Int, type: StxType)] = []
        func add(_ s: StaticString) {
            let r = Self.attributeOrder.firstIndex { $0.utf8Start == s.utf8Start }
                ?? rank(module.ast.string("[" + String(BridgedStringRef(s)) + "]"))
            all.append((r, ctx.internType(.words, name: ctx.intern(s))))
        }
        func flag(_ x: NsilFunctionFlags, _ s: StaticString) { if f.nsilFlags.contains(x) { add(s) } }
        flag(.isTransparent, "transparent")
        switch f.nsilSerialized {
        case .IsNotSerialized: break
        case .IsSerialized: add("serialized")
        case .IsSerializedForPackage: add("serialized_for_package")
        }
        switch f.nsilThunkKind {
        case .IsNotThunk: break
        case .IsThunk: add("thunk")
        case .IsReabstractionThunk: add("reabstraction_thunk")
        case .IsSignatureOptimizedThunk: add("signature_optimized_thunk")
        case .IsBackDeployedThunk: add("back_deployed_thunk")
        case .IsDistributedThunk: add("distributed_thunk")
        case .IsDistributedProxyAdapterThunk: add("distributed_proxy_adapter_thunk")
        }
        flag(.isDynamicReplaceable, "dynamically_replacable")
        flag(.isDistributed, "distributed")
        flag(.isRuntimeAccessible, "runtime_accessible")
        flag(.hasUnsafeNonEscapableResult, "unsafe_nonescapable_result")
        flag(.isExactSelfClass, "exact_self_class")
        flag(.isWithoutActuallyEscapingThunk, "without_actually_escaping")
        flag(.ownershipForTrivialValues, "ownership_for_trivial")
        flag(.isGlobalInit, "global_init")
        flag(.isGlobalInitOnce, "global_init_once_fn")
        switch f.nsilInlineStrategy {
        case .InlineDefault: break
        case .NoInline: add("noinline")
        case .AlwaysInline: add("always_inline")
        case .HeuristicAlwaysInline: add("heuristic_always_inline")
        }
        flag(.hasOptimizeNone, "Onone")
        switch f.nsilPerformanceConstraints {
        case .None: break
        case .NoAllocation: add("no_allocation")
        case .NoLocks: add("no_locks")
        case .NoRuntime: add("no_runtime")
        case .NoExistentials: add("no_existentials")
        case .NoObjCBridging: add("no_objc_bridging")
        case .ManualOwnership: add("manual_ownership")
        }
        flag(.isPerformanceConstraint, "perf_constraint")
        switch f.nsilEffectAttribute {
        case .ReadNone: add("readnone")
        case .ReadOnly: add("readonly")
        case .ReadWrite: add("readwrite")
        case .ReleaseNone: add("releasenone")
        default: break
        }
        let semantics = rank(module.ast.string("[_semantics]"))
        for s in f.nsilSemanticsAttrs {
            if s.isSame(BridgedStringRef("lazy_getter")) { add("lazy_getter"); continue }
            all.append((semantics, ctx.internType(.words, name: ctx.intern("_semantics"), [StxTypeElem(label: name(s), flags: StxElemFlags.string)])))
        }
        flag(.markedAsUsed, "used")
        if module.stage == .Raw { flag(.wasDeserializedCanonical, "canonical") }
        let floor = module.stage == .Raw ? 0 : module.stage == .Canonical ? 1 : 2
        if f.nsilStage > floor { all.append((rank(module.ast.string("[stage]")), bracketed(Array(f.nsilStage == 1 ? "stage=canonical".utf8 : "stage=lowered".utf8)))) }
        if f.isDefinition { flag(.hasOwnership, "ossa") }
        flag(.needsStackProtection, "stack_protection")
        for t in f.nsilOtherAttributes {
            all.append((rank(t), inBrackets(t)))
        }
        // Stable: several `_semantics` stay in order.
        var out: [StxType] = []
        for r in 0...Self.attributeOrder.count { for a in all where a.rank == r { out.append(a.type) } }
        return out
    }

    private func enter(_ f: Function) { setNames(f.nsilParameterNames, of: f.signature, .function) }

    func function(_ f: Function, debugInfo: Bool = false) -> StxFunction {
        let out = StxFunction()
        newScopes = []
        enter(f)
        out.name = name(f.nameIdentifier.str())
        out.linkage = linkage(f.nsilLinkage, isDefinition: f.isDefinition)
        out.attributes = functionAttributes(f)
        out.type = type(f.nsilType, .function)
        out.isolation = name(f.nsilIsolation)
        out.clangName = name(f.nsilClangName)
        out.entryCount = f.nsilEntryCount
        out.effects = effects(f)
        if f.isDefinition {
            var b = SldBodyPrinter(self, debugInfo: debugInfo)
            b.function(f)
            out.body = b.body
        }
        if debugInfo {
            out.location = location(f.nsilLocation)
            if !out.location.isEmpty && out.location.scope == 0 { out.location.scope = 1 }     // "scope 0"
        }
        return out
    }

    /// The vendored effects print themselves; siltext reads that.
    private func effects(_ f: Function) -> [StxEffects] {
        let s = f.effects.description
        if s.isEmpty { return [] }
        var out: [StxEffects] = []
        for line in s.utf8.split(separator: 10) {
            Array(line).withUnsafeBufferPointer {
                if let e = try? StxParser(ctx, $0, mode: .printed).effectGroup() { out.append(e) }
            }
        }
        return out
    }

    // MARK: globals and tables

    func global(_ g: GlobalVariable) -> StxGlobal {
        let out = StxGlobal()
        out.name = name(g.nameIdentifier.str())
        out.linkage = linkage(g.nsilLinkage, isDefinition: true)
        out.clangName = name(g.nsilClangName)
        out.type = type(g.nsilType)
        var all: [(rank: Int, type: StxType)] = []
        if g.nsilIsLet { all.append((2, ctx.internType(.words, name: words.let))) }
        if g.nsilMarkedAsUsed { all.append((3, ctx.internType(.words, name: ctx.intern("used")))) }
        for t in g.nsilOtherAttributes {
            let a = inBrackets(t)
            all.append((ctx.bytes(ctx[a].name).starts(with: Array("serialized".utf8)) ? 1 : 4, a))
        }
        for r in 1...4 { for a in all where a.rank == r { out.attributes.append(a.type) } }
        if let b = g.initializer {
            var p = SldBodyPrinter(self, debugInfo: false)
            p.initializer(b)
            out.initializer = p.body
        }
        return out
    }

    func vtable(_ t: NsilVTable) -> StxVTable {
        let out = StxVTable()
        out.attributes = t.attributes.map { inBrackets($0) }
        if let s = t.specializedType { out.classType = type(s) } else { out.className = name(t.classDecl.nsilName) }
        for c in t.conformances { out.conformances.append(StxVTable.Conformance(conformance: c.conformance.map { conformance($0) }, protocol: name(c.proto.nsilName))) }
        for e in t.entries {
            let hasType: Bool
            switch e.method.kind {
            case .ivarDestroyer, .destroyer, .deallocator, .isolatedDeallocator: hasType = false
            default: hasType = true
            }
            var x = StxVTable.Entry(method: reference(e.method), type: hasType ? interfaceType(e.method) : .none, function: name(e.implementation.getName()))
            x.kind = e.kind == .Normal ? .normal : e.kind == .Inherited ? .inherited : .override
            x.isNonOverridden = e.nonOverridden
            out.entries.append(x)
        }
        return out
    }

    func witnessTable(_ t: NsilWitnessTable) -> StxWitnessTable {
        let out = StxWitnessTable()
        out.linkage = linkage(t.linkage, isDefinition: !t.isDeclaration)
        out.isDeclaration = t.isDeclaration
        out.attributes = t.attributes.map { inBrackets($0) }
        if let p = t.defaultProtocol { out.isDefault = true; out.protocol = name(p.nsilName) } else { out.conformance = conformance(t.conformance) }
        enter(t)
        for e in t.entries {
            switch e.storage {
            case .invalid: out.entries.append(.noDefault)
            case .method(let m, let f):
                let d = reference(m), type = interfaceType(m)
                out.entries.append(.method(d, type, f.obj.map { name(BridgedFunction(obj: $0).getName()) } ?? .none))
            case .associatedType(let d, let u): out.entries.append(.associatedType(name(d.decl.nsilName), witness(u.getRawType(), t)))
            case .baseProtocol(let p, let c): enter(t); out.entries.append(.baseProtocol(name(p.decl.nsilName), conformance(c)))
            case .associatedConformance(let u, let c):
                var path: [StxName] = [], n = u.getRawType().node
                while n.kind == .dependentMember { path.insert(name(n.name.str()), at: 0); n = n.children[0].node }
                let isDependent = c.isValid() && !c.isConcrete()
                enter(t)
                out.entries.append(.associatedConformance(path, c.isValid() ? name(c.node.proto.nsilName) : .none,
                                                          isDependent ? nil : conformance(c), isDependent ? witness(c.node.type, t) : .none))
            }
        }
        for (u, c) in t.conditionalConformances {
            let isDependent = c.isValid() && !c.isConcrete()
            enter(t)
            out.entries.append(.conditionalConformance(witness(u, t), c.isValid() ? name(c.node.proto.nsilName) : .none,
                                                       isDependent ? nil : conformance(c), isDependent ? witness(c.node.type, t) : .none))
        }
        return out
    }

    /// A type in terms of the conforming type's parameters.
    private func witness(_ u: BridgedASTType, _ t: NsilWitnessTable) -> StxType {
        enter(t)
        return type(u, .declaration)
    }
    private func enter(_ t: NsilWitnessTable) {
        if t.conformance.isValid(), let d = t.conformance.node.type.node.decl.decl as? NominalTypeDecl { setNames(d.nsilParameterNames, of: d.nsilSignature, .declaration) }
    }

    // MARK: locations

    func location(_ l: NsilLocation) -> StxLocation {
        var out = StxLocation()
        if l.isFileName, let p = UnsafeMutablePointer<BridgedSwiftObject>(bitPattern: UInt(l.source)) {
            let f = p.getAs(NsilFileLocation.self)
            out.file = name(f.path); out.line = UInt32(clamping: f.line); out.column = UInt32(clamping: f.column)
            out.isAutoGenerated = l.isAutoGenerated
        }
        if let s = l.scope { out.scope = scope(s) + 1 }
        return out
    }

    /// The number of a scope; it and those around it are printed when first mentioned.
    private func scope(_ p: UnsafeMutablePointer<BridgedSwiftObject>) -> UInt32 {
        if let i = scopeIDs[p] { return i }
        let s = p.getAs(NsilDebugScope.self)
        // Chains of scopes come from the input and can be long.
        var work = [(p, s)]
        while let (p, s) = work.last {
            if scopeIDs[p] != nil { work.removeLast(); continue }
            if let q = s.parent, scopeIDs[nsilHeader(q)] == nil { work.append((nsilHeader(q), q)); continue }
            if let q = s.inlinedCallSite, scopeIDs[nsilHeader(q)] == nil { work.append((nsilHeader(q), q)); continue }
            work.removeLast()
            let id = UInt32(scopeIDs.count + 1)
            scopeIDs[p] = id
            var x = StxScope(id: id)
            var loc = s.location
            loc.scope = nil
            x.loc = location(loc)
            if let f = s.function?.getAs(Function.self) {
                x.parentFunction = name(f.nameIdentifier.str())
                x.parentType = type(f.nsilType, .positions)
            } else if let q = s.parent { x.parentScope = scopeIDs[nsilHeader(q)]! }
            if let q = s.inlinedCallSite { x.inlinedAt = scopeIDs[nsilHeader(q)]! + 1 }
            newScopes.append(x)
        }
        return scopeIDs[p]!
    }
}
