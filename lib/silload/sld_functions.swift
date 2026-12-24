// Functions: the header with its attributes, and the body's blocks and arguments.

enum SldFunctionAttribute: UInt8 {
    case ossa, transparent, globalInit, globalInitOnce, exactSelfClass, withoutActuallyEscaping, stackProtection
    case unsafeNonEscapableResult, ownershipForTrivial, used, perfConstraint, distributed, runtimeAccessible, dynamicallyReplaceable
    case onone, canonical, stage, serialized, serializedForPackage
    case noinline, alwaysInline, heuristicAlwaysInline, readnone, readonly, readwrite, releasenone
    case noAllocation, noLocks, noRuntime, noExistentials, noObjCBridging, manualOwnership
    case thunk, reabstractionThunk, signatureOptimizedThunk, backDeployedThunk, distributedThunk, distributedProxyThunk
    case semantics, lazyGetter

    static func names(_ c: StxContext) -> [StxName: SldFunctionAttribute] {
        let list: [(StaticString, SldFunctionAttribute)] = [
            ("ossa", .ossa), ("transparent", .transparent), ("global_init", .globalInit), ("global_init_once_fn", .globalInitOnce),
            ("exact_self_class", .exactSelfClass), ("without_actually_escaping", .withoutActuallyEscaping), ("stack_protection", .stackProtection),
            ("unsafe_nonescapable_result", .unsafeNonEscapableResult), ("ownership_for_trivial", .ownershipForTrivial), ("used", .used),
            ("perf_constraint", .perfConstraint), ("distributed", .distributed), ("runtime_accessible", .runtimeAccessible),
            ("dynamically_replacable", .dynamicallyReplaceable), ("Onone", .onone), ("canonical", .canonical), ("stage", .stage),
            ("serialized", .serialized), ("serialized_for_package", .serializedForPackage), ("noinline", .noinline),
            ("always_inline", .alwaysInline), ("heuristic_always_inline", .heuristicAlwaysInline), ("readnone", .readnone),
            ("readonly", .readonly), ("readwrite", .readwrite), ("releasenone", .releasenone), ("no_allocation", .noAllocation),
            ("no_locks", .noLocks), ("no_runtime", .noRuntime), ("no_existentials", .noExistentials), ("no_objc_bridging", .noObjCBridging),
            ("manual_ownership", .manualOwnership), ("thunk", .thunk), ("reabstraction_thunk", .reabstractionThunk),
            ("signature_optimized_thunk", .signatureOptimizedThunk), ("back_deployed_thunk", .backDeployedThunk),
            ("distributed_thunk", .distributedThunk), ("distributed_proxy_adapter_thunk", .distributedProxyThunk), ("_semantics", .semantics),
            ("lazy_getter", .lazyGetter),
        ]
        var out: [StxName: SldFunctionAttribute] = [:]
        for (n, a) in list { out[c.intern(n)] = a }
        return out
    }
}

/// What a function's instructions are loaded into.
struct SldBody {
    let function: Function
    let scope: SldScope
    let body: StxBody
    var blocks: [BasicBlock] = []
    /// By number.
    var values: [SwiftObject?]
    /// The instructions, by the number of their first result or their own.
    var users: [SwiftObject?]
    /// Types in this function's environment.
    var types: [UInt64: BridgedASTType] = [:]
}

extension SldLoader {
    func linkage(_ n: StxName, isDeclaration: Bool) throws(SldError) -> BridgedLinkage {
        if n.isEmpty { return isDeclaration ? .PublicExternal : .Public }
        switch ctx.string(n) {
        case "public": return .Public
        case "non_abi": return .PublicNonABI
        case "package": return .Package
        case "package_non_abi": return .PackageNonABI
        case "hidden": return .Hidden
        case "shared": return .Shared
        case "private": return .Private
        case "public_external": return .PublicExternal
        case "package_external": return .PackageExternal
        case "hidden_external": return .HiddenExternal
        default: throw SldError("unknown linkage " + ctx.string(n))
        }
    }

    /// The function of this name; made, as a declaration, if something refers to it first.
    func functionReference(_ name: StxName, _ type: BridgedASTType) throws(SldError) -> Function {
        let n = string(name)
        if let p = module.function(named: n) {
            let f = p.getAs(Function.self)
            guard f.nsilType.type == type.type else {
                throw SldError("@" + String(n) + " has type " + nsilDescribe(f.nsilType) + ", not " + nsilDescribe(type))
            }
            return f
        }
        guard let f = module.makeFunction(String(n), type, linkage: .HiddenExternal) else { throw SldError("not a function type: " + nsilDescribe(type)) }
        f.nsilIsOnlyMentioned = true
        return f
    }

    /// The function with everything but its body.
    func declare(_ f: StxFunction) throws(SldError) -> Function {
        do throws(SldError) { return try header(f) } catch {
            var e = error
            e.item = f.name
            throw e
        }
    }

    private func header(_ f: StxFunction) throws(SldError) -> Function {
        var type = try type(f.type, root, lowered: true)
        guard type.isLoweredFunction() else { throw SldError("not a function type: " + ctx.text(f.type)) }
        // `sil @f : $() -> ()`, by hand.
        if type.node.function!.representation == .Thick {
            let info = type.node.function!.copy()
            info.representation = .Thin
            type = ast.silFunctionType(info)
        }
        let r = try functionReference(f.name, type)
        guard defined.insert(SwiftObject(r)).inserted else { throw SldError("two functions with this name") }
        r.nsilIsOnlyMentioned = false
        r.nsilLinkage = try linkage(f.linkage, isDeclaration: f.body == nil)
        r.nsilStage = module.stage == .Raw ? 0 : module.stage == .Canonical ? 1 : 2
        r.nsilFlags.remove(.hasOwnership)
        for a in f.attributes { try attribute(a, r) }
        if let sig = ctx.functionType(f.type)?.signature, !sig.isNone { r.nsilParameterNames = try scope(sig).paramNames.map { identifier($0) } }
        r.nsilIsolation = string(f.isolation)
        if f.line != 0 { r.nsilLocation.source = UInt64(f.line) }
        r.nsilClangName = string(f.clangName)
        // For the errors: what the calls in the code return is named after the functions.
        if module.stage == .Raw, let n = ctx.demangled[f.name] { r.nsilDemangledName = string(n) }
        r.nsilEntryCount = f.entryCount
        // `[%0: noescape **, read v**]`
        if !f.effects.isEmpty { try effects(f, r) }
        if !f.location.isEmpty {
            // A scope names its function, so in a whole module the scopes are not there yet.
            // Scope 0 is none: what upstream prints for a function without a body.
            if f.location.scope <= 1 || debugScopes[f.location.scope - 1] != nil { r.bridged.nsilSetLocation(try location(f.location)) }
            else { unplaced[f.location.scope - 1, default: []].append((r, f.location)) }
        }
        return r
    }

    /// `[_specialize where T == Int]` as upstream prints it, with what is left out.
    private func specializeAttribute(_ text: String) -> [UInt8] {
        var parts = text.dropFirst("[_specialize ".utf8.count).split(separator: ",", omittingEmptySubsequences: false).map { String($0) }
        func has(_ i: Int, _ s: StaticString) -> Bool { i < parts.count && parts[i].utf8.drop { $0 == 32 }.starts(with: UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount)) }
        if !has(0, "exported:") { parts.insert("exported: false", at: 0); parts[1] = " " + parts[1] }
        var i = 1
        while i < parts.count, !has(i, "where"), !has(i, "kind:") { i += 1 }
        if !has(i, "kind:") { parts.insert(" kind: full", at: i) }
        return Array(("[_specialize " + parts.joined(separator: ",")).utf8)
    }

    private func attribute(_ a: StxType, _ r: Function) throws(SldError) {
        let n = ctx[a]
        guard let k = attributeKinds[n.name] else {
            otherAttributes[n.name, default: 0] += 1
            r.nsilOtherAttributes.append(interned(ctx.string(n.name) == "_specialize" ? specializeAttribute(ctx.text(a)) : Array(ctx.text(a).utf8)))
            return
        }
        func set(_ f: NsilFunctionFlags) { r.nsilFlags.insert(f) }
        switch k {
        case .ossa: set(.hasOwnership)
        case .transparent: set(.isTransparent)
        case .globalInit: set(.isGlobalInit)
        case .globalInitOnce: set(.isGlobalInitOnce)
        case .exactSelfClass: set(.isExactSelfClass)
        case .withoutActuallyEscaping: set(.isWithoutActuallyEscapingThunk)
        case .stackProtection: set(.needsStackProtection)
        case .unsafeNonEscapableResult: set(.hasUnsafeNonEscapableResult)
        case .ownershipForTrivial: set(.ownershipForTrivialValues)
        case .used: set(.markedAsUsed)
        case .perfConstraint: set(.isPerformanceConstraint)
        case .distributed: set(.isDistributed)
        case .runtimeAccessible: set(.isRuntimeAccessible)
        case .dynamicallyReplaceable: set(.isDynamicReplaceable)
        case .onone: set(.hasOptimizeNone)
        case .canonical: set(.wasDeserializedCanonical)
        case .stage:
            let s = ctx.string(ctx.elem(a, 0).label)
            r.nsilStage = s == "raw" ? 0 : s == "canonical" ? 1 : 2
        case .serialized: r.nsilSerialized = .IsSerialized
        case .serializedForPackage: r.nsilSerialized = .IsSerializedForPackage
        case .noinline: r.nsilInlineStrategy = .NoInline
        case .alwaysInline: r.nsilInlineStrategy = .AlwaysInline
        case .heuristicAlwaysInline: r.nsilInlineStrategy = .HeuristicAlwaysInline
        case .readnone: r.nsilEffectAttribute = .ReadNone
        case .readonly: r.nsilEffectAttribute = .ReadOnly
        case .readwrite: r.nsilEffectAttribute = .ReadWrite
        case .releasenone: r.nsilEffectAttribute = .ReleaseNone
        case .noAllocation: r.nsilPerformanceConstraints = .NoAllocation
        case .noLocks: r.nsilPerformanceConstraints = .NoLocks
        case .noRuntime: r.nsilPerformanceConstraints = .NoRuntime
        case .noExistentials: r.nsilPerformanceConstraints = .NoExistentials
        case .noObjCBridging: r.nsilPerformanceConstraints = .NoObjCBridging
        case .manualOwnership: r.nsilPerformanceConstraints = .ManualOwnership
        case .thunk: r.nsilThunkKind = .IsThunk
        case .reabstractionThunk: r.nsilThunkKind = .IsReabstractionThunk
        case .signatureOptimizedThunk: r.nsilThunkKind = .IsSignatureOptimizedThunk
        case .backDeployedThunk: r.nsilThunkKind = .IsBackDeployedThunk
        case .distributedThunk: r.nsilThunkKind = .IsDistributedThunk
        case .distributedProxyThunk: r.nsilThunkKind = .IsDistributedProxyAdapterThunk
        case .semantics: r.nsilSemanticsAttrs.append(string(ctx.elem(a, 0).label))
        case .lazyGetter: r.nsilSemanticsAttrs.append(ast.string("lazy_getter"))   // BridgedFunction.isLazyPropertyGetter
        }
    }

    /// The vendored parser reads what upstream's prints, `%0: noescape **`.
    func effects(_ f: StxFunction, _ r: Function) throws(SldError) {
        for e in f.effects {
            let p = StxPrinter(ctx)
            p.effectList(e)
            let error = Function.nsilEffectFunctions().parse(r.bridged, interned(p.out.bytes), .multipleEffectsFromSIL, 0, BridgedArrayRef())
            if let m = error.message { throw SldError("function effects: " + String(cString: UnsafeRawPointer(m).assumingMemoryBound(to: CChar.self))) }
        }
    }

    // MARK: bodies

    /// Loads the body of `r`, which must not have one. After an error it has none.
    func loadBody(_ f: StxFunction, _ r: Function) throws(SldError) {
        guard let body = f.body else { return }
        do throws(SldError) { try load(body, r, f) } catch {
            var e = error
            e.item = f.name
            module.eraseBody(r)
            throw e
        }
    }

    private func load(_ body: StxBody, _ r: Function, _ f: StxFunction) throws(SldError) {
        forgetLocalTypes()
        // `<T>` in the function's own type names what the body calls T.
        let scope = try self.scope(ctx.functionType(f.type)?.signature ?? .none)
        let none = [SwiftObject?](repeating: nil, count: Int(body.numberCount))
        var b = SldBody(function: r, scope: scope, body: body, values: none, users: none)
        for i in body.insts where i.op == .open_pack_element {
            let args = body.args(i)
            if let g = args.first(where: { $0.kind == .astType }), let n = body.arg(i, .int) {
                let id = openedID(ctx.intern("\(n.int)")), own = try self.scope(StxType(id: g.a))
                packScopes[id] = own
                names.packParameters[id] = own.paramNames
            }
        }
        let expected = nsilArgumentTypes(r.bridged.nsilTypeInEnvironment().getRawType(), module.hasLoweredAddresses)
        for (k, block) in body.blocks.enumerated() {
            let n = r.bridged.appendBlock()
            b.blocks.append(n.block)
            if k == 0 && block.argCount != expected.count { throw SldError("the entry block has \(block.argCount) arguments, the type \(expected.count)") }
            for (i, a) in body.blockArgs[block.args].enumerated() {
                let type = try value(type: a.type.bits, &b)
                if k == 0 && type != expected[i] { throw SldError("argument \(i) is " + nsilDescribe(type) + ", not " + nsilDescribe(expected[i])) }
                b.values[Int(block.firstNumber) + i] = try argument(a, type, n, isEntry: k == 0, r).obj
            }
        }
        bodyScope = debugScopes.isEmpty ? module.makeScope(loc: BridgedLocation(), parent: nil, function: r) : nil
        defer { bodyScope = nil }
        for k in order(body) { try loadBlock(k, &b) }
        try finish(&b)
    }

    private func argument(_ a: StxBlockArgument, _ type: BridgedType, _ n: BridgedBasicBlock, isEntry: Bool, _ r: Function) throws(SldError) -> BridgedArgument {
        var ownership = BridgedValue.Ownership.None
        switch a.ownership {
        case .none: if a.flags & StxBlockArgument.Flags.reborrow != 0 { ownership = .Guaranteed }
        case ctx.words.owned: ownership = .Owned
        case ctx.words.guaranteed: ownership = .Guaranteed
        case ctx.words.unowned: ownership = .Unowned
        case words.none: break
        default: throw SldError("unknown ownership @" + ctx.string(a.ownership))
        }
        let i = n.getNumArguments()
        let x = isEntry ? n.insertFunctionArgument(i, type, ownership, OptionalBridgedDeclObj(nil)) : n.insertPhiArgument(i, type, ownership, OptionalBridgedDeclObj(nil))
        if !a.name.isEmpty { x.nsilSetDecl(parameterDecl(a.name)) }
        if a.flags & StxBlockArgument.Flags.reborrow != 0 { x.setReborrow(true) }
        if a.flags & StxBlockArgument.Flags.lexical != 0 { x.nsilSetLexical(true) }
        if a.flags & StxBlockArgument.Flags.eagerMove != 0 { x.nsilSetLexical(false) }
        if a.flags & StxBlockArgument.Flags.closureCapture != 0 { x.nsilSetClosureCapture(true) }
        if a.flags & StxBlockArgument.Flags.noImplicitCopy != 0 { x.nsilNoImplicitCopy = true }
        if a.flags & StxBlockArgument.Flags.pointerEscape != 0 { x.nsilHasPointerEscape = true }
        if a.flags & StxBlockArgument.Flags.inferredImmutable != 0 { x.nsilInferredImmutable = true }
        return x
    }

    /// `// %0 "x"`. One declaration for all parameters of a name: nobody asks for more.
    private func parameterDecl(_ n: StxName) -> Decl {
        if let d = parameterDecls[n] { return d }
        let d = ast.makeParam(ctx.string(n), in: nil, type: BridgedASTType(type: nil))
        parameterDecls[n] = d
        return d
    }

    /// The order in which the blocks are filled, so that values come before their uses:
    /// reverse postorder from the entry, then the same from what can't be reached.
    private func order(_ body: StxBody) -> [Int] {
        let n = body.blocks.count
        var seen = [Bool](repeating: false, count: n), out: [Int] = []
        for root in 0..<n where !seen[root] {
            var post: [Int] = [], stack: [(block: Int, successors: [UInt32], next: Int)] = []
            seen[root] = true
            stack.append((root, body.successors(root), 0))
            while let top = stack.last {
                if top.next < top.successors.count {
                    stack[stack.count - 1].next += 1
                    let t = Int(top.successors[top.next])
                    if !seen[t] { seen[t] = true; stack.append((t, body.successors(t), 0)) }
                } else { post.append(top.block); stack.removeLast() }
            }
            out += post.reversed()
        }
        return out
    }

    /// Puts uses and predecessors into the order they have upstream.
    private func finish(_ b: inout SldBody) throws(SldError) {
        // A new use goes to the front of the list: adding them all again in the order of the
        // text gives the usual order.
        let body = b.body
        for block in b.blocks {
            var i = block.bridged.node.first
            while let p = i {
                let n = nsilInst(p)
                i = n.nsilNext
                if let ops = n.nsilOperands {
                    for k in 0 ..< Int(n.numOperands) { let v = (ops + k).pointee.value!; (ops + k).unlink(); (ops + k).link(to: v) }
                }
                if let e = n.extra, let s = e.successors {
                    for k in 0 ..< e.numSuccessors { let t = (s + k).pointee.target!; (s + k).unlink(); (s + k).link(to: t) }
                }
            }
        }
        for o in body.predecessorOrders where o.transform == 0 {
            let list = body.words[o.words].map { b.blocks[Int($0)] }
            guard Int(o.key) < b.blocks.count, module.setPredecessorOrder(of: b.blocks[Int(o.key)], list) else { throw SldError("the order of predecessors names other blocks") }
        }
        try setUseOrders(&b)
        if b.function.hasOwnership { markReborrows(b.function) }
    }

    /// Hand-written SIL may leave out `@reborrow`; upstream's reader adds it to a phi whose
    /// borrow scope ends at a use. A flag can only cause others before it.
    private func markReborrows(_ r: Function) {
        var phis: [Phi] = []
        for block in r.blocks {
            for a in block.arguments { if let p = Phi(a), a.ownership == .guaranteed, !p.isReborrow { phis.append(p) } }
        }
        var changed = !phis.isEmpty
        while changed {
            let n = phis.count
            phis = phis.reversed().filter { p in
                if !p.hasBorrowEndingUse { return true }
                p.value.bridged.setReborrow(true)
                return false
            }.reversed()
            changed = phis.count != n
        }
    }

    /// The type of a value in the body: parameters are the function's archetypes.
    func value(type bits: UInt32, _ b: inout SldBody) throws(SldError) -> BridgedType {
        let t = StxSILType(bits: bits)
        return BridgedType(try inContext(t.type, lowered: true, &b), isAddress: t.isAddress)
    }

    func inContext(_ t: StxType, lowered: Bool, _ b: inout SldBody) throws(SldError) -> BridgedASTType {
        let r = try type(t, b.scope, lowered: lowered)
        if !r.hasTypeParameter() { return r }
        let key = UInt64(t.id) << 1 | (lowered ? 1 : 0)
        if let m = b.types[key] { return m }
        let m = b.function.signature.mapTypeIntoEnvironment(r)
        b.types[key] = m
        return m
    }
}
