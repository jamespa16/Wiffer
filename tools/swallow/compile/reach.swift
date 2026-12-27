// What a program reaches of the standard library, made by lib/silgen when something refers
// to it (sgn_library.swift). SELF_HOST_ROADMAP.md SH9.

/// Makes the raw SIL of all that `work` can get to: what is called, tables of what goes into
/// existentials and of classes, and of what is passed for a type parameter the witnesses
/// that some witness_method asks for. A generic function's own calls name conformances too,
/// so nothing is left for the specializer.
struct CmpReach {
    let emitter: SgnEmitter
    private(set) var missing: Set<String> = []
    /// Functions that set a library's variable and that no function refers to.
    private(set) var initializers: [String] = []
    private var asked: Set<String> = [], tables: Set<UnsafeMutableRawPointer> = [], classes: Set<SwiftObject> = []
    private var work: [SwiftObject] = []
    private struct Requirement: Hashable { var decl: SwiftObject, kind: UInt8 }
    private var seen: Set<UnsafeMutableRawPointer> = []
    private var called: Set<Requirement> = [], uncalled: [Requirement: [String]] = [:], whole: Set<UnsafeMutableRawPointer> = []

    init(_ e: SgnEmitter) {
        emitter = e
        e.beginLibrary()
    }

    mutating func follow(_ list: [Function]) {
        work += list.map { SwiftObject($0) }
        while let p = work.popLast() {
            for i in p.getAs(Function.self).instructions { visit(i) }
        }
    }
    /// By the linker's name.
    mutating func add(_ name: String) {
        guard asked.insert(name).inserted else { return }
        if emitter.load(name) == nil { missing.insert(name) }
        work += emitter.fresh.map { SwiftObject($0) }
        emitter.fresh = []
    }

    private mutating func add(_ f: Function) { if !f.isDefinition { add(f.name.string) } }
    private mutating func visit(_ i: Instruction) {
        if let r = i as? FunctionRefBaseInst { add(r.referencedFunction) }
        if let g = i as? GlobalAccessInstruction, let n = emitter.initializer(of: g.global) { add(n); initializers.append(n) }
        if let w = i as? WitnessMethodInst {
            let r = Requirement(decl: w.member.bridged.object, kind: w.member.bridged.kind.rawValue)
            if called.insert(r).inserted { for n in uncalled.removeValue(forKey: r) ?? [] { add(n) } }
        }
        let detail = i.bridged.node.detail
        for c in detail?.conformances ?? [] { add(c, isWhole: true) }
        if let a = i.nsilAsApplySite { for c in a.substitutionMap.bridged.conformances { add(c) } }
        else if let d = detail { for c in d.substitutions.conformances { add(c) } }
        // The classes whose tables "mandatory-performance-optimizations" specialises.
        switch i {
        case let a as AllocRefInstBase: add(classOf: a.type)
        case let c as UnconditionalCheckedCastInst: add(classOf: c.type)
        case let c as UncheckedRefCastInst: add(classOf: c.type)
        case let c as UnconditionalCheckedCastAddrInst: add(classOf: c.targetFormalType)
        case let c as CheckedCastBranchInst: add(classOf: c.targetFormalType)
        case let c as CheckedCastAddrBranchInst: add(classOf: c.targetFormalType)
        case let m as MetatypeInst: if let d = m.type.canonicalType.instanceTypeOfMetatype.nominal as? ClassDecl { add(d) }
        case let k as KeyPathInst:
            // A constant object.
            add(classOf: k.staticInstanceClassType ?? k.type)
            var functions: [Function] = []
            k.visitReferencedFunctions { functions.append($0) }
            for f in functions { add(f) }
        default: break
        }
    }
    private mutating func add(classOf t: Type) { if let d = t.nominal as? ClassDecl { add(d) } }
    private mutating func add(classOf t: CanonicalType) { if let d = t.nominal as? ClassDecl { add(d) } }
    private mutating func add(_ first: ClassDecl) {
        var d: ClassDecl? = first
        while let c = d, classes.insert(SwiftObject(c)).inserted {
            if let t = emitter.module.vTable(of: SwiftObject(c)) { for x in t.entries { add(x.getImplementation().function) } }
            d = c.superClass?.nominal as? ClassDecl
        }
    }
    private mutating func add(_ first: BridgedConformance, isWhole: Bool = false) {
        var list = [first]
        while let c = list.popLast() {
            guard let own = c.opaqueValue, isWhole || seen.insert(own).inserted else { continue }
            if c.node.kind == .inherited { list.append(c.node.base); continue }
            if c.isSpecializedConformance() {
                let subs = c.getSpecializedSubstitutions()
                list += subs.conformances
                // What it depends on isn't among the type's own substitutions.
                for r in c.getGenericConformance().node.conditionalRequirements {
                    if case .conformance(let subject, let q) = r { list.append(emitter.ast.lookupConformance(subject.subst(subs), q)) }
                }
            }
            let root = c.isSpecializedConformance() ? c.getGenericConformance() : c
            guard root.isConcrete(), let key = root.opaqueValue, isWhole ? whole.insert(key).inserted : tables.insert(key).inserted, let t = emitter.module.witnessTable(of: root) else { continue }
            for x in t.entries {
                switch x.getKind() {
                case .method:
                    guard let f = x.getMethodWitness().function, !f.isDefinition else { continue }
                    let m = x.getMethodRequirement(), r = Requirement(decl: m.object, kind: m.kind.rawValue)
                    if isWhole || called.contains(r) { add(f) } else { uncalled[r, default: []].append(f.name.string) }
                case .baseProtocol: list.append(x.getBaseProtocolWitness())
                case .associatedConformance: list.append(x.getAssociatedConformanceWitness())
                default: break
                }
            }
        }
    }
}
