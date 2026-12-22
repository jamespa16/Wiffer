// Types as swiftc's SIL parser reads them.

/// Nil if it isn't known how to write it. `formal`: as generic arguments are, also those in
/// lowered types; only Optional's is lowered.
func slrText(_ t: BridgedASTType, formal: Bool) -> String? {
    guard t.type != nil else { return nil }
    let n = t.node
    func list(_ c: [BridgedASTType], formal: Bool = true) -> String? {
        var r = ""
        for (i, x) in c.enumerated() {
            guard let s = slrText(x, formal: formal) else { return nil }
            r += (i > 0 ? ", " : "") + s
        }
        return r
    }
    switch n.kind {
    case .nominal:
        guard let d = n.decl.decl as? NominalTypeDecl else { return nil }
        // A type that is local to a function has no declaration in the file, and no name there.
        guard d.nsilLayoutIsKnown || d.nsilTraits.contains(.unreferenceableStorage) else { return nil }
        var chain: [NominalTypeDecl] = [d]
        while let p = chain.last!.nsilParent?.getAs(Decl.self) as? NominalTypeDecl, chain.count < 100 { chain.append(p) }
        var r = "", used = 0
        for c in chain.reversed() {
            let own = max(0, c === d ? n.children.count - used : c.nsilOwnGenericParamCount)
            guard used + own <= n.children.count else { return nil }
            if !r.isEmpty { r += "." }
            r += String(c.nsilName)
            if own > 0 {
                guard let a = list(Array(n.children[used ..< used + own]), formal: formal || !t.isOptional()) else { return nil }
                r += "<" + a + ">"
            }
            used += own
        }
        return r
    case .tuple:
        // `(length: Int)`: SIL has it as a payload, but nobody can write it.
        if n.children.count == 1 { return nil }
        var r = "("
        for (i, c) in n.children.enumerated() {
            guard let s = slrText(c, formal: formal) else { return nil }
            if i > 0 { r += ", " }
            if i < n.labels.count && !n.labels[i].isEmpty { r += String(n.labels[i].str()) + ": " }
            r += s
        }
        return r + ")"
    case .metatype, .existentialMetatype:
        guard !formal, let c = slrText(n.children[0], formal: true) else { return nil }
        let isAny = n.kind == .existentialMetatype
        if isAny && c.contains("&") { return nil }
        return (n.a == 1 ? "@thin " : n.a == 2 ? "@thick " : "") + (isAny ? "any " : "") + c + ".Type"
    case .builtinInteger, .builtinIntegerLiteral, .builtinWord, .builtinFloat, .builtinRawPointer, .builtinNativeObject,
         .builtinBridgeObject, .builtinVector, .integer, .existential:
        return nsilDescribe(t)
    case .silFunction, .function:
        // Parameters and results don't matter to layout, and NativeSIL's text for them isn't
        // always SIL. A class method's type is as good as a witness method's.
        guard let f = n.function else { return nil }
        if formal && (f.isNoEscape || f.representation == .Method || f.representation == .WitnessMethod) { return nil }
        let r = f.isNoEscape ? "@noescape " : ""
        switch f.representation {
        case .Thick: return formal ? "(() -> ())" : r + "@callee_guaranteed () -> ()"
        case .Thin, .Closure: return r + "@convention(thin) () -> ()"
        case .CFunctionPointer: return r + "@convention(c) () -> ()"
        case .Method, .WitnessMethod: return r + "@convention(method) (@guaranteed AnyObject) -> ()"
        default: return nil
        }
    case .builtinFixedArray:
        guard let a = list(n.children) else { return nil }
        return "Builtin.FixedArray<" + a + ">"
    case .weakStorage: return formal ? nil : slrText(n.children[0], formal: true).map { "@sil_weak " + $0 }
    case .unownedStorage: return formal ? nil : slrText(n.children[0], formal: true).map { "@sil_unowned " + $0 }
    case .unmanagedStorage: return formal ? nil : slrText(n.children[0], formal: true).map { "@sil_unmanaged " + $0 }
    default: return nil
    }
}
