// Bodies and tables of other modules, made when something asks for them. Swallow has no
// .swiftmodule: a program needs raw SIL for all that it reaches of the standard library, and
// has its typed tree. SELF_HOST_ROADMAP.md SH9.

extension SgnEmitter {
    /// From here on the program's module is done: `load` makes what else it needs, and the
    /// module's loaders of tables answer.
    func beginLibrary() {
        guard !isOnDemand else { return }
        isOnDemand = true
        for m in sema.modules where m !== mainModule {
            for d in m.members where d.kind == .function {
                if let n = cName(d) {
                    var c = constant(.function, d)
                    c.isForeign = true
                    if n.isDefined { runtimeNames[n.name] = c }
                } else if has(d, "_silgen_name"), let b = d.syntax, sgnHasBody(b) {
                    let c = constant(.function, d)
                    runtimeNames[info(c).name] = c
                }
            }
        }
        for d in nominalOrigin.values.sorted(by: { $0.id < $1.id }) { deinitializer(d) }
        module.witnessTableLoader = { [unowned(unsafe) self] c in self.loadTable(c) }
        module.vTableLoader = { [unowned(unsafe) self] d in self.loadTable(d) }
    }

    /// The function with its raw body, or nil if there is no source for it. `fresh` has what
    /// was made on the way.
    func load(_ name: String) -> Function? {
        guard isOnDemand else { return nil }
        beginStack()
        if let f = module.function(named: name), f.isDefinition { return f }
        let count = module.functionList.count
        // Closures, thunks and what else came with it are at the end.
        defer { for p in module.functionList[count...] { let f = p.getAs(Function.self); if f.isDefinition, f.name.string != name { fresh.append(f) } } }
        if let work = later.removeValue(forKey: name) {
            within(work.module) { work.make() }
            guard let f = module.function(named: name), f.isDefinition else { return nil }
            fresh.append(f)
            return f
        }
        guard let c = runtimeNames[name] ?? waiting[name], let m = decl(c).module else { return nil }
        return within(m) { () -> Function? in
            guard isDefined(c) else { return nil }
            let f = function(c)
            waiting[name] = nil
            f.nsilLinkage = .Shared
            f.nsilFlags.insert(.hasOwnership)
            if !info(c).type.node.function!.invocationSignature.isNull { f.nsilParameterNames = parameterNames(decl(c)) }
            make(c)
            guard f.isDefinition else { return nil }
            fresh.append(f)
            return f
        }
    }

    /// The function that gives a library's variable its value if nothing that uses the variable
    /// refers to that function, as with `@_silgen_name`. Each is said once.
    func initializer(of g: GlobalVariable) -> String? {
        guard isOnDemand, let d = staticGlobals.removeValue(forKey: SwiftObject(g)), let m = d.module else { return nil }
        let c = constant(.onceFunction, sema.siblings(of: d)[0])
        return within(m) { isDefined(c) ? function(c).name.string : nil }
    }

    /// Whether a function is only declared for now: nothing of the library is made before
    /// something asks for it, but for what belongs to a body that is being made.
    func waits(_ c: SgnConstant) -> Bool { isOnDemand && !isInner(c) }

    private func within<T>(_ m: SwlDecl, _ body: () -> T) -> T {
        let outer = mainModule
        mainModule = m
        defer { mainModule = outer }
        return body()
    }

    private func loadTable(_ c: BridgedConformance) {
        guard c.isConcrete() else { return }
        let root = c.isSpecializedConformance() ? c.getGenericConformance() : c
        guard let key = root.opaqueValue, let own = conformanceOrigin.removeValue(forKey: key), hasTable(own.proto), let m = own.context.module, m !== programModule else { return }
        within(m) { attempt("\(sema.fullName(own.nominal)): \(types.text(own.proto.name))", at: own.context) { () throws(SgnError) in try witnessTable(own) } }
    }
    private func loadTable(_ d: ClassDecl) {
        guard let own = nominalOrigin[SwiftObject(d)], let m = own.module, m !== programModule, visited.insert(own.id).inserted else { return }
        within(m) { attempt(sema.fullName(own), at: own) { () throws(SgnError) in try vtable(own) } }
    }
    /// A noncopyable type's `deinit`, once the type is known.
    func deinitializer(_ d: SwlDecl) {
        guard isOnDemand, d.kind == .struct || d.kind == .enum, d.module !== programModule, let x = d.members.first(where: { $0.kind == .deinitializer }), visited.insert(d.id).inserted else { return }
        module.setDeinit(nominal(d), function(constant(.deallocator, x)))
    }
    /// `d`: where an error is that doesn't say so itself.
    func attempt(_ what: String, at d: SwlDecl, _ body: () throws(SgnError) -> Void) {
        do throws(SgnError) { try body() } catch {
            var e = error
            if e.file < 0 { e.file = d.file; e.offset = d.offset }
            e.message += " [\(what)]"
            errors.append(e)
        }
    }
}

/// A function that is made from something else than a constant, like a witness.
struct SgnLater {
    var module: SwlDecl
    var make: () -> Void
}
