// What a program's SIL functions are: each has a constant, which says of what it is made,
// and from which its name, type, linkage and attributes follow.
//
// Ported from Swift's lib/SIL/IR/SILDeclRef.cpp, SILFunctionType.cpp, SILFunctionBuilder.cpp
// and TypeLowering.cpp (Apache License 2.0 with Runtime Library Exception; swift.org):
// `linkage` is getDefinitionLinkage, `serialized` getSerializedKind, `lower(_: SgnShape)`
// getSILFunctionType with the conventions it takes. Left out: Objective-C, C++, resilience,
// back deployment, differentiation and distributed actors.

/// SILDeclRef.
struct SgnConstant: Hashable {
    enum Kind: UInt8 {
        /// A function, method or accessor.
        case function
        /// `init` as it is called, and the one that initialises an object that is there.
        case allocator, initializer
        case enumElement
        case destroyer, deallocator
        /// Destroys the fields of an object whose superclass's initialiser failed.
        case ivarDestroyer
        /// Gives a global variable's address after making sure of its value.
        case globalAccessor
        /// What that runs once.
        case onceFunction
        case defaultArgument, initialValue
        /// `decl` indexes SgnEmitter.closures.
        case closure
        case entryPoint
    }
    var kind: Kind
    var decl: Int32
    /// Which default argument.
    var index: Int32 = -1
    /// The function that C calls or that C defines.
    var isForeign = false
    /// Where there is only that one: the Swift function that calls it, for a value.
    var isNative = false
}

/// How a local variable gets into a closure (CaptureKind).
enum SgnCaptureKind: UInt8 { case constant, box, immutableBox, address, immutable, consuming, selfMetatype }
struct SgnCapture {
    var decl: SwlDecl
    var kind: SgnCaptureKind
}

/// A closure, autoclosure, `defer` or local function while the function around it is made.
struct SgnClosureEntity {
    var name: String
    var body: SwlBody
    var node: Int32
    var context: SgnContext
    var params: [SwlDecl] = []
    /// What a written closure says of them.
    var paramFlags: [SwlParamFlags] = []
    var type: SwlType
    var captures: [SgnCapture] = []
    var isAuto = false
    /// `\A.b` as a function.
    var isTransparent = false
    var isDefer = false
    var isNoEscape = false
    /// The declaration whose generic parameters are in scope.
    var owner: SwlDecl
    /// Its lowered type as a value, in the environment of the function around it.
    var lowered: BridgedASTType?
    var names = SgnBodyNames()
}

/// A function's formal type and what decides the ownership of its parameters.
struct SgnShape {
    enum Style: UInt8 { case normal, initializer, allocator, setter, deallocator }
    var params: [SwlParam] = []
    /// `self`, passed last.
    var me: SwlParam?
    var result = SwlType.void
    /// `none`: doesn't throw.
    var thrown = SwlType.none
    var representation = BridgedASTType.FunctionTypeRepresentation.Thin
    var style = Style.normal
    /// 1: `yield_once`. What it yields, `inout` for a `modify`.
    var coroutine: UInt8 = 0
    var yields: [SwlParam] = []
    /// Of a `borrow` or `mutate` accessor: the result is a place, not a value.
    enum Place: UInt8 { case none, borrowed, mutable }
    var place = Place.none
    var captures: [SgnCapture] = []
    var signature: SwlSignature?
    var isEscaping = true
}

final class SgnConstantInfo {
    let constant: SgnConstant
    let name: String
    let shape: SgnShape
    /// The lowered type.
    let type: BridgedASTType
    /// With the parameters that are concrete; what maps types into the environment.
    let signature: BridgedGenericSignature
    init(_ c: SgnConstant, _ name: String, _ shape: SgnShape, _ type: BridgedASTType, _ signature: BridgedGenericSignature) {
        constant = c; self.name = name; self.shape = shape; self.type = type; self.signature = signature
    }
}

extension SgnEmitter {
    func constant(_ kind: SgnConstant.Kind, _ decl: SwlDecl, _ index: Int = -1) -> SgnConstant {
        SgnConstant(kind: kind, decl: decl.id, index: Int32(index))
    }
    func decl(_ c: SgnConstant) -> SwlDecl { c.kind == .closure ? closures[Int(c.decl)].owner : sema.decls[Int(c.decl)] }

    // MARK: Attributes

    func attribute(_ d: SwlDecl, _ name: StaticString) -> SwlAttribute? {
        d.attributes.first { a in name.withUTF8Buffer { b in types.text(a.name).utf8.elementsEqual(b) } }
    }
    func has(_ d: SwlDecl, _ name: StaticString) -> Bool { attribute(d, name) != nil }
    /// The text in quotes in an attribute's arguments.
    func quoted(_ a: SwlAttribute) -> String? {
        let t = Array(a.syntax.trimmedDescription.utf8)
        guard let from = t.firstIndex(of: 0x22), let to = t.lastIndex(of: 0x22), from < to else { return nil }
        return String(decoding: t[(from + 1)..<to], as: UTF8.self)
    }
    /// What is between an attribute's parentheses.
    func argument(_ a: SwlAttribute) -> String {
        let t = Array(a.syntax.trimmedDescription.utf8)
        guard let from = t.firstIndex(of: 0x28), let to = t.lastIndex(of: 0x29), from < to else { return "" }
        return String(decoding: t[(from + 1)..<to], as: UTF8.self)
    }

    /// The name that C knows a function by, if it is defined there or made for it.
    func cName(_ d: SwlDecl) -> (name: String, isDefined: Bool)? {
        guard d.kind == .function else { return nil }
        for a in d.attributes {
            switch types.text(a.name) {
            case "_extern":
                let text = argument(a)
                guard text.hasPrefix("c") else { continue }
                return (quoted(a) ?? types.text(d.name), false)
            case "_cdecl": return (quoted(a) ?? types.text(d.name), true)
            case "c":
                let given = argument(a)
                return (given.isEmpty ? types.text(d.name) : given, true)
            default: break
            }
        }
        return nil
    }

    /// `@c`: Swift calls the function that C calls, too. `@_cdecl` makes one for each
    /// (hasOnlyCEntryPoint).
    func isOnlyC(_ d: SwlDecl) -> Bool { d.kind == .function && has(d, "c") && !has(d, "_cdecl") }
    /// A function that only calls the one with the other convention.
    func isConventionThunk(_ c: SgnConstant) -> Bool { c.isNative || c.isForeign && !(c.kind == .function && isOnlyC(decl(c))) }

    /// The symbol of a variable that is defined elsewhere, `@_extern(c) var x: Int`.
    func externName(_ d: SwlDecl) -> String? {
        guard d.kind == .variable, !d.attributes.isEmpty,
              let a = d.attributes.first(where: { types.text($0.name) == "_extern" && argument($0).hasPrefix("c") }) else { return nil }
        return quoted(a) ?? types.text(d.name)
    }
    /// The name that a variable with `@_silgen_name` has instead of its own. Its value has to be
    /// a constant (the passes check that), so nobody asks its accessor.
    func givenName(_ d: SwlDecl) -> String? { d.kind == .variable ? attribute(d, "_silgen_name").flatMap { quoted($0) } : nil }

    func isTransparent(_ d: SwlDecl) -> Bool {
        has(d, "_transparent") || (d.kind == .accessor && d.storage.map { has($0, "_transparent") } == true)
            || (d.kind == .accessor && d.modifiers.contains(.implicit) && isTransparentAccessor(d))
    }
    /// The type of the whole pattern that a property shares with others.
    func patternType(of d: SwlDecl) -> SwlType? {
        guard d.isInTypeContext, sema.siblings(of: d).count > 1 || !d.patternPath.isEmpty, let own = sema.checkInitializer(of: d), own.root >= 0 else { return nil }
        let t = own[own.child(own.root, 1)].type
        return types.kind(t) == .tuple ? t : nil
    }
    /// The accessors that are made for a stored property are, if a struct's or a final one's.
    private func isTransparentAccessor(_ d: SwlDecl) -> Bool {
        guard let storage = d.storage, storage.parent?.selfNominal != nil else { return false }
        let how = sema.storage(of: storage)
        // One that only calls another.
        switch d.accessorKind {
        case .read where isOnlyForProtocol(d): return false
        case .read where !sema.isStored(storage): return storage.parent?.kind != .protocol
        case .get where how.read == .read || how.read == .yieldingBorrow || how.read == .address: return true
        case .set where how.write == .modify || how.write == .yieldingMutate || how.write == .address: return true
        default: break
        }
        switch how.write {
        // What others do in terms of it isn't more than two calls.
        case _ where d.accessorKind == .modify || d.accessorKind == .yieldingMutate: return !(hasSimpleDidSet(storage) && sema.storage(of: storage).write != .setter)
        case .storedWithObservers, .inheritedWithObservers: return d.accessorKind == .get && !hasSimpleDidSet(storage)
        case .stored, .immutable: return sema.isStored(storage)
        default: return false
        }
    }

    /// Access with `@usableFromInline`.
    func effectiveAccess(_ d: SwlDecl) -> SwlAccess {
        var a = sema.access(of: d)
        // A member is no better known than its type.
        var up = d.kind == .accessor ? d.storage?.parent : d.parent
        while let x = up, a > .private, x.kind != .module {
            if let n = x.selfNominal, !has(n, "usableFromInline") { a = min(a, sema.access(of: n)) }
            up = x.parent
        }
        if a >= .public { return .public }
        if has(d, "usableFromInline") || d.kind == .accessor && d.storage.map({ has($0, "usableFromInline") }) == true { return .public }
        if d.kind == .initializer, d.modifiers.contains(.implicit), a == .public { return .public }
        return a
    }

    /// Whether other modules may see a function's body (ResilienceExpansion::Minimal).
    func isInlinable(_ d: SwlDecl) -> Bool {
        var at: SwlDecl? = d
        while let x = at {
            if x.kind.isFunction || x.kind.isStorage {
                if effectiveAccess(x) >= .public || x.isLocal {
                    if isTransparent(x) || isRawConversion(x) || has(x, "inlinable") || has(x, "_alwaysEmitIntoClient") || has(x, "backDeployed") || has(x, "export") && isExportImplementation(x) { return true }
                    if x.kind == .accessor, let s = x.storage, has(s, "inlinable") || has(s, "_alwaysEmitIntoClient") || has(s, "export") && isExportImplementation(s) { return true }
                }
                if !x.isLocal { return false }
            } else if !x.isLocal { return false }
            at = x.parent
        }
        return false
    }
    /// The compiler's own `rawValue` and `init(rawValue:)` can be inlined.
    private func isRawConversion(_ d: SwlDecl) -> Bool {
        guard let r = d.derivedFor ?? (d.kind == .accessor ? d.storage?.derivedFor : nil), let p = r.kind == .protocol ? r : r.parent else { return false }
        return types.text(p.name) == "RawRepresentable"
    }
    private func isExportImplementation(_ d: SwlDecl) -> Bool { attribute(d, "export").map { argument($0) == "implementation" } ?? false }

    /// Made only because a protocol asks for one (hasForcedStaticDispatch).
    func isOnlyForProtocol(_ d: SwlDecl) -> Bool {
        guard d.kind == .accessor, d.syntax == nil, d.accessorKind == .read, let s = d.storage else { return false }
        // What can't be copied is always lent to others.
        if opaqueRead(s) == .read { return false }
        return !has(s, "_borrowed") && s.parent?.kind != .protocol
    }

    func isSerialized(_ c: SgnConstant) -> Bool {
        let d = decl(c)
        switch c.kind {
        case .entryPoint, .onceFunction, .globalAccessor: return false
        case .closure:
            var at = closures[Int(c.decl)].context
            while true {
                switch at {
                case .closure(let x): at = x.context
                case .deferred(_, let outer): at = outer
                case .defaultArgument(let f, let i): return isSerialized(constant(.defaultArgument, f, i))
                case .initialValue(let v) where v.parent?.selfNominal != nil: return isSerialized(constant(.initialValue, v))
                case .initialValue, .decl: return isInlinable(d)
                }
            }
        case .defaultArgument: return isInlinable(d) || effectiveAccess(d) >= .public
        // One with a layout that may change says it in functions.
        case .initialValue: return d.parent?.selfNominal.map { effectiveAccess($0) >= .public && (has($0, "frozen") || has($0, "_fixed_layout")) } ?? false
        case .enumElement: return effectiveAccess(d) >= .public
        default: break
        }
        // What C calls is called from what others inline.
        if isConventionThunk(c), d.parent?.kind == .module { return effectiveAccess(d) >= .public }
        if d.isLocal { return isInlinable(d) }
        if effectiveAccess(d) < .public { return false }
        if isOnlyForProtocol(d) { return true }
        if c.kind == .allocator, let n = d.parent?.selfNominal, n.kind == .class, !d.modifiers.contains(.convenience) { return true }
        return isInlinable(d)
    }

    // MARK: Linkage

    func linkage(_ c: SgnConstant, isDefinition: Bool) -> BridgedLinkage {
        let l = linkage(c)
        if isDefinition { return l }
        switch l {
        case .Public: return .PublicExternal
        case .PublicNonABI, .Hidden: return .HiddenExternal
        case .Package: return .PackageExternal
        case .PackageNonABI: return .HiddenExternal
        default: return l
        }
    }
    private func linkage(_ c: SgnConstant) -> BridgedLinkage {
        if c.isNative { return .Shared }
        let isShared = isSerialized(c), hidden: BridgedLinkage = isShared ? .Shared : .Private
        switch c.kind {
        case .closure: return hidden
        case .entryPoint: return .Public
        case .onceFunction: return .Private
        case .enumElement where sema.access(of: decl(c)) > .fileprivate: return .Shared
        default: break
        }
        var d = decl(c), isEmitted = false
        switch c.kind {
        case .defaultArgument: isEmitted = isShared
        case .initialValue:
            isEmitted = isShared
            if let n = d.parent?.selfNominal { d = n }
        case .globalAccessor: break
        default:
            if c.isForeign, cName(d)?.isDefined == true, d.parent?.kind != .module { return hidden }
            isEmitted = has(d, "_alwaysEmitIntoClient") || d.kind == .accessor && d.storage.map { has($0, "_alwaysEmitIntoClient") } == true
                || isExportImplementation(d) || d.kind == .accessor && d.storage.map { isExportImplementation($0) } == true
        }
        if d.isLocal { return hidden }
        if isOnlyForProtocol(d) { return .Shared }
        var a = effectiveAccess(d)
        if c.kind == .destroyer || c.kind == .deallocator || c.kind == .ivarDestroyer { a = (d.kind == .deinitializer ? d.parent?.selfNominal : nil).map { effectiveAccess($0) } ?? effectiveAccess(d) }
        if d.kind == .accessor, let s = d.storage {
            switch d.accessorKind {
            case .willSet, .didSet: return hidden
            case .set, .modify, .yieldingMutate, .mutate, .unsafeMutableAddress:
                a = min(effectiveAccess(s), max(a, sema.setterAccess(of: s)))
                if d.accessorKind == .set, effectiveAccess(s) >= .internal { a = max(a, .internal) }
            default: a = effectiveAccess(s)
            }
        }
        switch a {
        case .private, .fileprivate: return hidden
        case _ where c.isForeign && cName(decl(c)) == nil: return .Shared
        case .internal: return .Hidden
        case .package: return isEmitted && isShared ? .PackageNonABI : .Package
        case .package where c.kind == .ivarDestroyer, .public where c.kind == .ivarDestroyer, .open where c.kind == .ivarDestroyer: return .Hidden
        case .public, .open: return isEmitted ? .PublicNonABI : .Public
        }
    }

    // MARK: Names

    func name(_ c: SgnConstant) -> String {
        if c.kind == .closure { return closures[Int(c.decl)].name + (c.isForeign ? "To" : "") }
        if c.kind == .entryPoint { return "main" }
        let d = decl(c)
        let suffix: StaticString = c.isNative ? "TO" : c.isForeign ? "To" : ""
        func mangled(_ of: SwlDecl?, _ body: (inout SgnMangler) -> Void) -> String {
            names.mangle(of) { m in
                body(&m)
                if c.isForeign || c.isNative { m.op(suffix) }
            }
        }
        switch c.kind {
        case .function:
            if !c.isForeign, !c.isNative, let a = attribute(d, "_silgen_name"), let n = quoted(a) { return n }
            if d.kind == .accessor, let s = d.storage { return mangled(s) { $0.entity(d) } }
            return mangled(d) { $0.entity(d) }
        case .allocator:
            if let a = attribute(d, "_silgen_name"), let n = quoted(a) { return n }
            return mangled(d) { $0.initializer(d, allocating: true) }
        case .initializer: return mangled(d) { $0.initializer(d, allocating: false) }
        case .enumElement: return mangled(d) { $0.entity(d) }
        case .destroyer, .deallocator, .ivarDestroyer:
            if c.kind == .ivarDestroyer { return mangled(nil) { $0.nominal(d.kind == .deinitializer ? d.parent!.selfNominal! : d); $0.op("fE") } }
            // A class without a deinit of its own has them too.
            let isDeallocating = c.kind == .deallocator
            if d.kind == .deinitializer { return mangled(d) { $0.deinitializer(d, deallocating: isDeallocating) } }
            return mangled(d) { $0.deinitializer(of: d, deallocating: isDeallocating) }
        case .globalAccessor: return mangled(d) { $0.accessor("au", d, isStatic: false) }
        case .onceFunction: return mangled(nil) { $0.globalInitializer(sema.siblings(of: d), isFunction: true) }
        case .defaultArgument: return mangled(d) { $0.defaultArgument(d, Int(c.index)) }
        case .initialValue: return mangled(d) { $0.initialValue(d) }
        case .closure, .entryPoint: return ""
        }
    }

    // MARK: Shapes

    /// `self` as a function gets it: a value, or a type for a static one.
    func selfParam(_ d: SwlDecl) -> SwlParam? {
        guard d.isInTypeContext, let nominal = d.parent?.selfNominal else { return nil }
        var me = sema.selfType(of: nominal)
        if let sig = sema.signature(of: d) { me = sig.reduce(me) }
        if d.isStatic || d.kind == .enumElement { return SwlParam(type: types.metatype(me)) }
        return SwlParam(type: me, flags: (d.kind == .accessor && d.storage?.isStatic == true) ? [] : d.selfFlags)
    }

    /// Whether something local needs the generic parameters around it (CaptureInfo::hasGenericParamCaptures).
    private func usesGenerics(_ body: SwlBody, _ root: Int32) -> Bool {
        var work = [(body, root)], seen: Set<Int32> = []
        while let (b, id) = work.popLast() {
            guard id >= 0 else { continue }
            let n = b[id]
            // A cast has what it is to in `thrown`.
            for t in [n.type, n.subs, n.kind == .isCast || n.kind == .isPattern ? n.thrown : .none] where !t.isNone { if types.contains(t, types.isTypeParameter) { return true } }
            if n.kind == .declRef, n.decl >= 0 {
                if let local = localBodies[n.decl], seen.insert(n.decl).inserted { work.append((local, local.root)) }
                let d = sema.decls[Int(n.decl)]
                if d.kind == .variable, d.isLocal { for a in d.accessors { if let local = localBodies[a.id], seen.insert(a.id).inserted { work.append((local, local.root)) } } }
            }
            for c in b.children(id) { work.append((b, c)) }
        }
        return false
    }

    func shape(_ c: SgnConstant) -> SgnShape {
        var s = SgnShape()
        if c.kind == .closure {
            let e = closures[Int(c.decl)]
            s.signature = usesGenerics(e.body, e.node) ? sema.signature(of: e.owner) : nil
            s.captures = e.captures
            if types.kind(e.type) == .function {
                s.params = types.functionParams(e.type)
                s.result = types.typeOperand(e.type, 0)
                if SwlFunctionFlags(rawValue: types.payload(e.type)).contains(.throwing) {
                    let t = types.typeOperand(e.type, 1)
                    s.thrown = t.isNone ? types.anyError : t == types.never ? .none : t
                }
            }
            return s
        }
        if c.kind == .entryPoint { return s }
        let d = decl(c)
        s.signature = sema.signature(of: d)
        func reduced(_ t: SwlType) -> SwlType { t.isNone ? t : s.signature?.reduce(t) ?? t }
        func takeParams() {
            s.params = sema.params(of: d).map { SwlParam(type: $0.type, flags: $0.flags.inType.union($0.flags.intersection(.shared)), label: $0.label) }
            s.thrown = sema.thrownType(of: d)
        }
        switch c.kind {
        case .function:
            if c.isForeign { s.representation = .CFunctionPointer }
            takeParams()
            s.result = sema.resultType(of: d)
            s.me = selfParam(d)
            if s.me != nil { s.representation = isRequirement(d) ? .WitnessMethod : .Method }
            if d.isLocal {
                s.captures = localCaptures[d.id] ?? []
                if let up = d.parent, !d.isInTypeContext, let b = localBodies[d.id], sema.contextParams(of: d).count == sema.contextParams(of: up).count,
                   !(s.params.map(\.type) + [s.result, s.thrown]).contains(where: { !$0.isNone && types.contains($0, types.isTypeParameter) }), !usesGenerics(b, b.root) { s.signature = nil }
            }
            if let c = capturesOfMain[d.id] { s.captures = c }
            guard d.kind == .accessor, let storage = d.storage else { break }
            switch d.accessorKind {
            case .set: s.style = .setter
            case .borrow: s.place = .borrowed; s.result = reduced(sema.valueType(of: storage))
            case .mutate: s.place = .mutable; s.result = reduced(sema.valueType(of: storage))
            case .didSet: if s.params.isEmpty, usesOldValue(d) { s.params = [SwlParam(type: reduced(sema.valueType(of: storage)))] }
            case .read, .modify, .yieldingBorrow, .yieldingMutate:
                s.coroutine = 1
                s.yields = [SwlParam(type: reduced(sema.valueType(of: storage)), flags: d.accessorKind == .modify || d.accessorKind == .yieldingMutate ? .inout : [])]
                s.result = .void
            case .unsafeAddress: s.result = pointer("UnsafePointer", to: reduced(sema.valueType(of: storage)))
            case .unsafeMutableAddress: s.result = pointer("UnsafeMutablePointer", to: reduced(sema.valueType(of: storage)))
            default: break
            }
        case .allocator:
            takeParams()
            s.result = sema.resultType(of: d)
            s.style = .allocator
            s.representation = isRequirement(d) ? .WitnessMethod : .Method
            if let me = selfParam(d) { s.me = SwlParam(type: types.metatype(me.type)) }
        case .initializer:
            takeParams()
            s.result = sema.resultType(of: d)
            s.style = .initializer
            s.representation = .Method
            if let me = selfParam(d) { s.me = SwlParam(type: me.type, flags: d.parent?.selfNominal?.kind == .class ? [] : .inout) }
        case .enumElement:
            takeParams()
            s.result = sema.resultType(of: d)
            s.style = .initializer
            s.representation = .Method
            s.me = selfParam(d)
        case .destroyer, .deallocator, .ivarDestroyer:
            let nominal = d.kind == .deinitializer ? d.parent!.selfNominal! : d
            s.representation = .Method
            s.me = SwlParam(type: sema.selfType(of: nominal), flags: c.kind == .deallocator ? .owned : [])
            s.result = c.kind == .destroyer ? types.builtin(.nativeObject) : .void
        case .globalAccessor: s.result = types.builtin(.rawPointer); s.signature = nil
        case .onceFunction:
            s.params = [SwlParam(type: types.builtin(.rawPointer))]
            s.representation = .CFunctionPointer
            s.signature = nil
        case .defaultArgument:
            let p = sema.params(of: d)[Int(c.index)]
            // What it returns outlives the call.
            s.result = types.sgnEscaping(p.type)
            // One for a generic parameter has its value's own type.
            if types.flags(p.type).contains(.hasParam), let b = sema.checkDefaultArgument(of: d, Int(c.index)), b.root >= 0, !b.hasErrors {
                s.result = types.sgnEscaping(reduced(sgnObject(b[b.root].type, types)))
            }
        case .initialValue: s.result = reduced(sgnObject(patternType(of: d) ?? sema.valueType(of: d), types)); if d.modifiers.contains(.lazy) { s.result = sema.optional(s.result) }
        case .closure, .entryPoint: break
        }
        return s
    }
    func pointer(_ name: String, to t: SwlType) -> SwlType { sema.known(name).map { types.nominal($0, [t]) } ?? .error }

    // MARK: Lowered function types

    func lowered(_ t: SwlType, _ sig: BridgedGenericSignature) -> BridgedASTType {
        let f = type(t)
        return ast.lower(f, pattern: f, in: sig)
    }
    func properties(_ t: BridgedASTType, _ sig: BridgedGenericSignature) -> NsilTypeProperties {
        ast.properties(of: sig.isNull ? t : sig.mapTypeIntoEnvironment(t))
    }
    /// A tuple's elements, theirs, and so on.
    func leaves(_ t: BridgedASTType) -> [BridgedASTType] {
        var out: [BridgedASTType] = [], work = [t]
        while let t = work.popLast() {
            if t.node.kind == .tuple, !t.contains(.packExpansion) { work += t.node.children.reversed() } else { out.append(t) }
        }
        return out
    }

    func convention(_ p: NsilTypeProperties, _ flags: SwlParamFlags, _ style: SgnShape.Style, isSelf: Bool, isNoEscape: Bool = false) -> BridgedArgumentConvention {
        if flags.contains(.inout) { return .Indirect_Inout }
        var isOwned = flags.contains(.owned)
        if !isOwned, !flags.contains(.shared) {
            switch style {
            case .initializer, .allocator: isOwned = true
            case .setter: isOwned = !isSelf
            case .deallocator: isOwned = isSelf
            case .normal: break
            }
        }
        if p.contains(.addressOnly) { return isOwned ? .Indirect_In : .Indirect_In_Guaranteed }
        if p.contains(.trivial) { return .Direct_Unowned }
        // A function that doesn't escape is only lent, unless it says otherwise.
        if isNoEscape, !flags.contains(.owned) { return .Direct_Guaranteed }
        return isOwned ? .Direct_Owned : .Direct_Guaranteed
    }

    func parameters(_ p: SwlParam, _ style: SgnShape.Style, isSelf: Bool, _ sig: BridgedGenericSignature) -> [BridgedParameterInfo] {
        let l = lowered(full(p.type, p.flags), sig)
        if p.flags.contains(.inout) { return [BridgedParameterInfo(l.canonical, .Indirect_Inout)] }
        return (isSelf ? [l] : leaves(l)).map {
            BridgedParameterInfo($0.canonical, convention(properties($0, sig), p.flags, style, isSelf: isSelf, isNoEscape: $0.node.function.map { $0.isNoEscape && $0.representation == .Thick } ?? false), p.flags.contains(.sending) ? 2 : 0)
        }
    }
    func results(_ t: SwlType, _ sig: BridgedGenericSignature) -> [BridgedResultInfo] {
        // What is behind `some P` is returned like a type that isn't known.
        if types.kind(t) == .opaque {
            let l = ast.lower(type(t), opaquePattern: true)
            return [BridgedResultInfo(l.canonical, .Indirect)]
        }
        if types.kind(t) == .tuple, types.contains(t, { self.types.kind($0) == .opaque }) { return types.tupleElements(t).flatMap { results($0.type, sig) } }
        return leaves(lowered(t, sig)).map {
            let p = properties($0, sig)
            return BridgedResultInfo($0.canonical, p.contains(.addressOnly) ? .Indirect : p.contains(.trivial) ? .Unowned : .Owned)
        }
    }

    private func isRequirement(_ d: SwlDecl) -> Bool { d.parent?.kind == .protocol }

    /// What a value that can't escape depends on: `@_lifetime` as written, else what is
    /// clear without it (LifetimeDependenceInfo).
    private func lifetimes(_ d: SwlDecl, _ s: SgnShape, _ info: NsilFunctionInfo, _ sig: BridgedGenericSignature) -> [BridgedLifetimeDependenceInfo] {
        guard let escapable = sema.known("Escapable") else { return [] }
        func escapes(_ t: SwlType) -> Bool {
            types.kind(t) == .metatype || types.kind(t) == .function || types.kind(t) == .builtin || types.kind(t) == .tuple && types.tupleElements(t).isEmpty || sema.satisfies(t, escapable, s.signature)
        }
        // Where each parameter starts in the lowered type.
        let declared = d.kind == .accessor && d.storage?.kind == .subscript ? sema.params(of: d.storage!) : sema.params(of: d)
        let offset = max(0, s.params.count - declared.count)
        var list: [(name: String, param: SwlParam, at: Int)] = [], at = 0
        for (i, p) in s.params.enumerated() {
            list.append((i >= offset ? types.text(declared[i - offset].name) : "newValue", p, at))
            at += parameters(p, s.style, isSelf: false, sig).count
        }
        if let me = s.me { list.append(("self", me, at)) }
        var out: [Int: BridgedLifetimeDependenceInfo] = [:]
        let result = info.parameters.count
        func scoped(_ i: BridgedLifetimeDependenceInfo, _ p: (name: String, param: SwlParam, at: Int)) -> BridgedLifetimeDependenceInfo {
            var i = i
            if i.scope.contains(p.at) { return i }
            i.scope.append(p.at)
            let q = properties(lowered(p.param.type, sig), sig)
            if q.contains(.addressableForDeps) { i.conditionallyAddressable.append(p.at) }
            return i
        }
        for a in d.attributes + (d.kind == .accessor ? d.storage?.attributes ?? [] : []) where types.text(a.name) == "_lifetime" || types.text(a.name) == "lifetime" {
            var text = argument(a), target = result
            if let colon = text.firstIndex(of: ":") {
                let name = String(text[..<colon])
                guard let p = list.first(where: { $0.name == name }) else { continue }
                target = p.at
                text = String(text[text.index(after: colon)...])
            }
            if target != result, out[target] != nil { continue }
            var i = out[target] ?? BridgedLifetimeDependenceInfo()
            i.targetIndex = target
            i.fromAnnotation = true
            for item in text.split(separator: ",") {
                let words = item.split(separator: " ")
                guard var name = words.last.map(String.init) else { continue }
                if name == "immortal" { i.hasImmortalSpecifier = true; continue }
                var isScope = words.count > 1 && words[0] == "borrow"
                if name.hasPrefix("&") { name.removeFirst(); isScope = true }
                guard let p = list.first(where: { $0.name == name }) else { continue }
                if words.count == 1, !isScope { isScope = escapes(p.param.type) }
                if isScope { i = scoped(i, p) } else if !i.inherit.contains(p.at) { i.inherit.append(p.at) }
            }
            out[target] = i
        }
        for p in list where p.param.flags.contains(.inout) && out[p.at] == nil && !escapes(p.param.type) {
            var i = BridgedLifetimeDependenceInfo()
            i.targetIndex = p.at
            i.inherit = [p.at]
            out[p.at] = i
        }
        if out[result] == nil, s.coroutine == 0, !escapes(s.result), let p = list.last, s.me != nil && d.kind != .initializer || list.count == 1 {
            var i = BridgedLifetimeDependenceInfo()
            i.targetIndex = result
            if escapes(p.param.type) { i = scoped(i, p) } else { i.inherit = [p.at] }
            out[result] = i
        }
        return out.keys.sorted().compactMap { out[$0]!.empty() ? nil : out[$0]! }
    }

    func lower(_ s: SgnShape, of proto: SwlDecl? = nil, for d: SwlDecl? = nil) -> BridgedASTType {
        let sig = signature(s.signature), info = NsilFunctionInfo()
        info.representation = s.representation
        if s.representation == .WitnessMethod, let p = proto.flatMap({ nominal($0) as? ProtocolDecl }) {
            info.witnessConformance = ast.abstractConformance(ast.genericParam(depth: 0, index: 0), p)
        }
        info.coroutineKind = s.coroutine
        for p in s.params { info.parameters += parameters(p, s.style, isSelf: false, sig) }
        if let me = s.me {
            var own = parameters(me, s.style, isSelf: true, sig)
            // What it lends may point into `self` itself.
            if s.place == .borrowed, own.count == 1, !nsilIsIndirect(own[0].convention, true), properties(lowered(me.type, sig), sig).contains(.addressableForDeps) { own[0] = BridgedParameterInfo(own[0].type, .Indirect_In_Guaranteed) }
            info.parameters += own
            info.hasSelf = true
        }
        for c in s.captures { info.parameters.append(parameter(c, sig)) }
        for y in s.yields {
            let l = lowered(y.type, sig)
            if y.flags.contains(.inout) { info.yields.append(BridgedParameterInfo(l.canonical, .Indirect_Inout)) }
            else { info.yields += leaves(l).map { BridgedParameterInfo($0.canonical, convention(properties($0, sig), [], .normal, isSelf: false)) } }
        }
        info.results = results(s.result, sig)
        if s.place != .none {
            let l = lowered(s.result, sig), p = properties(l, sig)
            info.results = [BridgedResultInfo(l.canonical, s.place == .mutable ? .Inout : p.contains(.addressOnly) || p.contains(.addressableForDeps) ? .GuaranteedAddress : .Guaranteed)]
        }
        if !s.thrown.isNone {
            let e = lowered(s.thrown, sig)
            info.errorResult = BridgedResultInfo(e.canonical, properties(e, sig).contains(.addressOnly) ? .Indirect : .Owned)
        }
        if let d { info.lifetimes = lifetimes(d, s, info, sig) }
        if !sig.isNull, !sig.areAllParamsConcrete() { info.invocationSignature = sig }
        return ast.silFunctionType(info)
    }

    /// lowerCaptureContextParameters.
    private func parameter(_ c: SgnCapture, _ sig: BridgedGenericSignature) -> BridgedParameterInfo {
        let t = captureType(c), l = lowered(t, sig)
        switch c.kind {
        case .constant: return BridgedParameterInfo(l.canonical, properties(l, sig).contains(.trivial) ? .Direct_Unowned : .Direct_Guaranteed)
        case .box, .immutableBox: return BridgedParameterInfo(box(l, sig, isMutable: c.kind == .box).canonical, .Direct_Guaranteed)
        case .address: return BridgedParameterInfo(l.canonical, .Indirect_InoutAliasable)
        case .immutable: return BridgedParameterInfo(l.canonical, .Indirect_In_Guaranteed)
        case .consuming: return BridgedParameterInfo(l.canonical, properties(l, sig).contains(.addressOnly) ? .Indirect_In : .Direct_Owned)
        case .selfMetatype: return BridgedParameterInfo(ast.metatype(of: type(t), .Thick).canonical, .Direct_Unowned)
        }
    }
    func captureType(_ c: SgnCapture) -> SwlType {
        if c.kind == .selfMetatype { return types.make(.dynamicSelf, 0, [sema.selfType(of: c.decl).id]) }
        let t = sema.valueType(of: c.decl)
        if isLocalLazy(c.decl) { return sema.optional(t) }
        if c.decl.modifiers.contains(.weak) { return types.reference(.weak, t) }
        if c.decl.modifiers.contains(.unowned) { return types.reference(.unowned, t) }
        if c.decl.modifiers.contains(.unmanaged) { return types.reference(.unmanaged, t) }
        return t
    }

    /// The box type of a variable: `<τ_0_0> { var τ_0_0 } <T>` in a generic context.
    func box(_ l: BridgedASTType, _ sig: BridgedGenericSignature, isMutable: Bool = true) -> BridgedASTType {
        if sig.isNull || sig.areAllParamsConcrete() || !(l.hasTypeParameter() || l.hasArchetype()) { return ast.boxType(fields: [(l, isMutable)]) }
        return ast.boxType(fields: [(l.hasArchetype() ? l.mapOutOfEnvironment() : l, isMutable)],
                           arguments: sig.node.params.map { l.hasArchetype() ? sig.mapTypeIntoEnvironment($0) : $0 }, signature: sig)
    }

    /// The box of a value of any type, whose type is the box's own argument.
    func opaqueBox(_ l: BridgedASTType) -> BridgedASTType {
        let p = ast.genericParam(depth: 0, index: 0, name: ast.identifier("τ_0_0"))
        let sig = ast.genericSignature([p], ["~Copyable", "~Escapable", "~Deinitable"].map { .layout(p, name: ast.identifier($0), isClass: false) })
        return ast.boxType(fields: [(p, true)], arguments: [l], signature: sig)
    }

    // MARK: Functions

    func info(_ c: SgnConstant) -> SgnConstantInfo {
        if let known = constants[c] { return known }
        var s = shape(c)
        if c.isForeign { s.representation = .CFunctionPointer }
        let t: BridgedASTType
        if c.kind == .entryPoint { t = entryPointType() } else if c.kind == .closure, let own = closures[Int(c.decl)].lowered { t = closureType(own, s) } else { t = lower(s, of: decl(c).parent, for: [.function, .allocator, .initializer].contains(c.kind) ? decl(c) : nil) }
        let made = SgnConstantInfo(c, name(c), s, t, signature(s.signature))
        constants[c] = made
        return made
    }

    /// A closure is made as the place that uses it wants it called.
    private func closureType(_ expected: BridgedASTType, _ s: SgnShape) -> BridgedASTType {
        let sig = signature(s.signature), own = expected.hasArchetype() ? expected.mapOutOfEnvironment() : expected
        let i = sig.isNull || sig.areAllParamsConcrete() ? own.node.function!.copy() : own.node.function!.sgnUnsubstituted()
        i.representation = s.representation == .CFunctionPointer ? .CFunctionPointer : .Thin
        i.isNoEscape = false
        i.calleeConvention = .Direct_Unowned
        for c in s.captures { i.parameters.append(parameter(c, sig)) }
        if !sig.isNull, !sig.areAllParamsConcrete() { i.invocationSignature = sig }
        return ast.silFunctionType(i)
    }

    /// `(argc, argv) -> Int32`
    private func entryPointType() -> BridgedASTType {
        let info = NsilFunctionInfo()
        info.representation = .CFunctionPointer
        guard let int32 = sema.known("Int32"), let int8 = sema.known("Int8") else { return ast.silFunctionType(info) }
        let p = sema.optional(pointer("UnsafeMutablePointer", to: types.nominal(int8)))
        info.parameters = [types.nominal(int32), pointer("UnsafeMutablePointer", to: p)].map { BridgedParameterInfo(type($0).canonical, .Direct_Unowned) }
        info.results = [BridgedResultInfo(type(types.nominal(int32)).canonical, .Unowned)]
        return ast.silFunctionType(info)
    }

    /// The function, declared if nothing did yet, and queued to be made if it is this
    /// module's or something needs a copy.
    func function(_ c: SgnConstant) -> Function {
        if let known = functions[c] { return known }
        let i = info(c), isDefinition = isDefined(c) && !waits(c)
        let made: Function
        if let same = module.function(named: i.name) { made = same } else {
            made = module.makeFunction(i.name, i.type, linkage: isOnDemand && !isDefinition ? .PublicExternal : linkage(c, isDefinition: isDefinition), hasOwnership: isDefinition)!
            attributes(c, made)
            switch c.kind {
            case .closure, .entryPoint, .globalAccessor, .onceFunction, .defaultArgument, .initialValue: break
            default: SwiftObject(made).getAs(NsilFunctionNode.self).nsilDeclRef = member(c)
            }
            if isDefinition { made.nsilParameterNames = i.type.node.function!.invocationSignature.isNull ? [] : parameterNames(decl(c)) }
        }
        functions[c] = made
        if !isDefinition { waiting[i.name] = c }
        if isDefinition, queued.insert(c).inserted { if isInner(c) { inner.append(c) } else { queue.append(c) } }
        return made
    }

    func parameterNames(_ d: SwlDecl) -> [swift.Identifier] {
        var out: [swift.Identifier] = []
        for p in sema.contextParams(of: d.kind == .accessor ? d.storage ?? d : d) {
            // `some P` has no name.
            out.append(p.modifiers.contains(.implicit) && p.parent?.kind != .protocol ? swift.Identifier() : identifier(p.name))
        }
        return out
    }

    /// Whether this module has to make the function's body.
    func isDefined(_ c: SgnConstant) -> Bool {
        if c.kind == .closure || c.kind == .entryPoint { return true }
        let d = decl(c)
        if c.kind == .enumElement || c.isNative { return true }
        guard let m = d.module, m.id == mainModule.id else { return false }
        if c.isForeign, let n = cName(d) { return n.isDefined }
        if let e = cName(d), !e.isDefined || c.kind == .function && isOnlyC(d) { return false }
        if d.kind == .function, let b = d.syntax, !sgnHasBody(b) { return false }
        return true
    }

    private func attributes(_ c: SgnConstant, _ f: Function) {
        let d = decl(c)
        if isSerialized(c) { f.nsilSerialized = .IsSerialized }
        switch c.kind {
        case .entryPoint: return
        case .closure:
            let e = closures[Int(c.decl)]
            if e.isAuto || e.isTransparent { f.nsilFlags.insert(.isTransparent) }
            if c.isForeign { f.nsilThunkKind = .IsThunk }
            // Only the wish to be inlined holds for what is inside.
            if e.isDefer {
                if case .implementation = codeModel(d, [d], signature(sema.signature(of: e.owner))) { f.nsilOtherAttributes.append(ast.string("[export_implementation]")) }
                return
            }
            inlining([d, d.storage ?? d], f)
            if f.nsilInlineStrategy != .HeuristicAlwaysInline { f.nsilInlineStrategy = .InlineDefault }
            return
        case .onceFunction: f.nsilFlags.insert(.isGlobalInitOnce); return
        case .globalAccessor: f.nsilFlags.insert(.isGlobalInit)
        case .enumElement, .initialValue: f.nsilFlags.insert(.isTransparent)
        case .defaultArgument:
            if types.kind(info(c).shape.result) == .metatype { f.nsilFlags.insert(.isTransparent) }
        case .allocator where d.parent?.selfNominal?.kind == .class && !d.modifiers.contains(.convenience): f.nsilFlags.insert(.isExactSelfClass)
        default: break
        }
        if c.kind == .function, d.kind == .accessor, d.accessorKind == .get, d.modifiers.contains(.implicit), d.storage?.modifiers.contains(.lazy) == true {
            f.nsilSemanticsAttrs.append(ast.string("lazy_getter"))
            f.nsilInlineStrategy = .NoInline
        }
        if d.derivedFor != nil, d.parent?.selfNominal?.kind == .enum, types.text(d.name) == "==" { f.nsilSemanticsAttrs.append(ast.string("derived_enum_equals")) }
        if c.kind != .initialValue, isTransparent(d) { f.nsilFlags.insert(.isTransparent) }
        // A deinit that nobody wrote has nothing of what the class says.
        let sources = d.kind == .accessor ? [d, d.storage ?? d] : d.kind.isNominal ? [] : [d]
        inlining(sources, f)
        // What is inside a generic function counts as generic.
        let around = c.kind == .function && d.isLocal ? signature(sema.signature(of: d)) : info(c).signature
        switch codeModel(d, sources, around) {
        case .implementation: f.nsilOtherAttributes.append(ast.string("[export_implementation]"))
        case .interface: f.nsilOtherAttributes.append(ast.string(c.kind == .defaultArgument ? "[export_implementation]" : "[export_interface]"))
        case .inlinable: break
        }
        for x in sources {
            for a in x.attributes {
                switch types.text(a.name) {
                case "_semantics": if let q = quoted(a) { f.nsilSemanticsAttrs.append(ast.string(q)) }
                case "_effects":
                    switch argument(a) {
                    case "readnone": f.nsilEffectAttribute = .ReadNone
                    case "readonly": f.nsilEffectAttribute = .ReadOnly
                    case "releasenone": f.nsilEffectAttribute = .ReleaseNone
                    case "readwrite": f.nsilEffectAttribute = .ReadWrite
                    default: escapes(argument(a), d, f)
                    }
                case "_used", "used": f.nsilFlags.insert(.markedAsUsed)
                case "_noLocks": f.nsilPerformanceConstraints = .NoLocks
                case "_noAllocation": f.nsilPerformanceConstraints = .NoAllocation
                case "_unsafeNonescapableResult": f.nsilFlags.insert(.hasUnsafeNonEscapableResult)
                case "_optimize", "optimize": if argument(a) == "none" { f.nsilFlags.insert(.hasOptimizeNone) }
                default: break
                }
            }
        }
        if c.isNative || c.isForeign && cName(d) == nil { f.nsilThunkKind = .IsThunk }
        if c.isForeign, let e = cName(d) {
            if e.isDefined, !isOnlyC(d) { f.nsilThunkKind = .IsThunk }
            f.nsilOtherAttributes.append(ast.string("[asmname \"" + e.name + "\"]"))
            // The C headers' (EmbeddedShims.h, bridge.h): lib/sillower has their bodies.
            if let m = d.module.map({ types.text($0.name) }), m == "SwiftShims" || m == "Bridge" && e.name.hasPrefix("wm_") { f.nsilOtherAttributes.append(ast.string("[clang " + e.name + "]")) }
        }
    }

    /// `@_effects(notEscaping self.value**)`: about a function's arguments, by their names.
    private func escapes(_ text: String, _ d: SwlDecl, _ f: Function) {
        let list = (sema.params(of: d).map { types.text($0.name) } + (selfParam(d) == nil ? [] : ["self"])).map { ast.string($0) }
        list.withUnsafeBufferPointer { b in
            _ = Function.nsilEffectFunctions().parse(f.bridged, ast.string(text), .argumentEffectsFromSource, 0, BridgedArrayRef(data: UnsafeRawPointer(b.baseAddress), count: b.count))
        }
    }

    private enum CodeModel { case inlinable, implementation, interface }
    /// Decl::getExplicitCodeGenerationModel and getEffectiveCodeGenerationModel.
    private func codeModel(_ d: SwlDecl, _ sources: [SwlDecl], _ sig: BridgedGenericSignature) -> CodeModel {
        for x in sources {
            if let a = attribute(x, "export") { return argument(a) == "interface" ? .interface : .implementation }
            if has(x, "_alwaysEmitIntoClient") { return .implementation }
            if has(x, "_neverEmitIntoClient") { return .interface }
            if has(x, "inlinable") { return .inlinable }
            if let a = attribute(x, "inline"), argument(a) == "always", sema.access(of: x) >= .package { return .inlinable }
        }
        if isTransparent(d) || !(sig.isNull || sig.areAllParamsConcrete()) { return .implementation }
        // The library is built so that its users make what they need of it.
        return d.module.map { types.text($0.name) == "Swift" } == true ? .implementation : .inlinable
    }

    func inlining(_ sources: [SwlDecl], _ f: Function) {
        for x in sources {
            guard let a = attribute(x, "inline") else { continue }
            switch argument(a) {
            case "never": f.nsilInlineStrategy = .NoInline
            case "__always": f.nsilInlineStrategy = .HeuristicAlwaysInline
            case "always": f.nsilInlineStrategy = .AlwaysInline
            default: break
            }
            return
        }
    }
}

func sgnHasBody(_ s: Syntax) -> Bool {
    if let f = s.as(FunctionDeclSyntax.self) { return f.body != nil }
    if let f = s.as(InitializerDeclSyntax.self) { return f.body != nil }
    return true
}
