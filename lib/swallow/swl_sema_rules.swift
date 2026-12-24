// Rules that a program can break although every name in it means something: what
// `checkAll` reports beyond the questions it asks. None of these change an answer.

/// `Foo<A, B>` as written somewhere: Foo's requirements are checked at the end, when
/// asking about conformances can't get in the way of finding them.
struct SwlGenericUse {
    var decl: SwlDecl
    var args: [SwlType]
    /// Where it is written; its signature says what the arguments' parameters are.
    var owner: SwlDecl
    var syntax: Syntax

    struct Key: Hashable { var decl: Int32; var args: [SwlType]; var owner: Int32 }
    var key: Key { Key(decl: decl.id, args: args, owner: owner.id) }
}

extension SwlSema {
    private func kindText(_ decl: SwlDecl) -> String { decl.kind == .struct ? "struct" : decl.kind == .enum ? "enum" : "class" }

    func checkRules(_ decl: SwlDecl) {
        switch decl.kind {
        case .struct, .class, .enum:
            checkInheritance(decl)
            checkStoredTypes(decl)
            checkRedeclarations(decl.memberTable)
        case .protocol, .module: checkRedeclarations(decl.memberTable)
        case .extension: checkInheritance(decl)
        case .associatedType: if decl.parent?.kind != .protocol { report("associated types can only be defined in a protocol", decl, id: "place") }
        case .enumElement: if decl.parent?.kind != .enum { report("enum 'case' is not allowed outside of an enum", decl, id: "place") }
        case .function, .initializer, .deinitializer, .subscript, .variable:
            checkPlace(decl)
            if decl.kind == .variable, !decl.opaqueConstraints.isEmpty, decl.binding?.initializer == nil, decl.accessors.isEmpty {
                report("property declares an opaque return type, but has no initializer expression from which to infer an underlying type", decl, id: "opaque")
            }
            checkParams(decl)
            checkOverride(decl)
            checkThrown(decl)
            for accessor in decl.accessors { checkThrown(accessor) }
        default: break
        }
    }

    /// Generic arguments that don't meet the type's requirements.
    func checkGenericUses() {
        var next = 0
        while next < genericUses.count {
            let use = genericUses[next]
            next += 1
            guard let wanted = signature(of: use.decl) else { continue }
            let params = contextParams(of: use.decl), mine = signature(of: use.owner)
            guard params.count == use.args.count else { continue }
            for (param, arg) in zip(params, use.args) where !param.modifiers.contains(.pack) && (types.kind(arg) == .integer) != param.modifiers.contains(.value) {
                if types.isTypeParameter(arg) || arg.isError { continue }
                report("cannot pass type '\(shown(arg))' as a \(param.modifiers.contains(.value) ? "value for generic value" : "type for generic parameter") '\(types.text(param.name))'", use.syntax, in: use.owner, id: "arguments")
            }
            for r in wanted.requirements {
                let subject = substitute(r.subject, params, use.args)
                let other = r.type.isNone ? r.type : substitute(r.type, params, use.args)
                if subject.isError || other.isError || isSatisfied(r.with(subject, other), mine) { continue }
                let name = types.text(use.decl.name)
                switch r.kind {
                case .conformance: report("type '\(shown(subject))' does not conform to protocol '\(types.text(r.proto!.name))'", use.syntax, in: use.owner, id: "arguments")
                case .sameType: report("'\(name)' requires the types '\(shown(subject))' and '\(shown(other))' be equivalent", use.syntax, in: use.owner, id: "arguments")
                case .superclass: report("'\(name)' requires that '\(shown(subject))' inherit from '\(shown(other))'", use.syntax, in: use.owner, id: "arguments")
                case .layout: report("'\(name)' requires that '\(shown(subject))' be a class type", use.syntax, in: use.owner, id: "arguments")
                }
                break
            }
        }
        genericUses = []
    }

    private func checkInheritance(_ decl: SwlDecl) {
        for (i, entry) in inherited(by: decl).enumerated() where entry.suppressed == nil {
            if entry.type.isError || types.kind(entry.type) == .existential { continue }
            let what = shown(entry.type)
            if types.kind(entry.type) == .nominal, decl.kind == .class {
                let base = decls[Int(types.payload(entry.type))]
                if base.kind == .class {
                    if i > 0 { report("superclass '\(what)' must appear first in the inheritance clause", entry.syntax, in: decl, id: "inheritance") }
                    else if base.modifiers.contains(.final) { report("inheritance from a final class '\(what)'", entry.syntax, in: decl, id: "inheritance") }
                    continue
                }
            }
            if decl.kind == .enum {
                if i > 0 { report("raw type '\(what)' must appear first in the enum inheritance clause", entry.syntax, in: decl, id: "inheritance") }
                let literals = ["Integer", "Float", "String", "ExtendedGraphemeCluster", "UnicodeScalar", "Boolean"]
                if !literals.contains(where: { known("ExpressibleBy" + $0 + "Literal").map { satisfies(entry.type, $0, nil) } ?? false }) {
                    report("raw type '\(what)' is not expressible by a string, integer, or floating-point literal", entry.syntax, in: decl, id: "inheritance")
                }
                continue
            }
            report("inheritance from non-protocol\(decl.kind == .class ? ", non-class" : "") type '\(what)'", entry.syntax, in: decl, id: "inheritance")
        }
    }

    /// A copyable type can't hold one that isn't, nor an escapable one a nonescapable.
    private func checkStoredTypes(_ nominal: SwlDecl) {
        for name in [names.Copyable, names.Escapable] where nominal.kind != .class || name == names.Escapable {
            guard let proto = known(name), let ref = conformance(of: selfType(of: nominal), to: proto) else { continue }
            let mine = signature(of: ref.normal?.context ?? nominal)
            func check(_ type: SwlType, _ decl: SwlDecl, _ what: String) {
                if type.isError || satisfies(type, proto, mine) { return }
                let p = types.text(name)
                report("\(what) '\(types.text(decl.name))' of '\(p)'-conforming \(kindText(nominal)) '\(types.text(nominal.name))' has non-'\(p)' type '\(shown(type))'", decl, id: "stored")
            }
            if nominal.kind == .enum { for e in enumElements(of: nominal) { for p in e.payload { check(p.type, e.decl, "associated value") } } }
            else { for p in storedProperties(of: nominal) { check(p.type, p.decl, "stored property") } }
        }
    }

    private func checkRedeclarations(_ table: [SwlName: [SwlDecl]]) {
        // As they are written: a table's order is another one in every run.
        for list in table.values.filter({ $0.count > 1 }).sorted(by: { ($0[0].file, $0[0].offset) < ($1[0].file, $1[0].offset) }) {
            for (i, decl) in list.enumerated() where i > 0 && !decl.modifiers.contains(.implicit) && !has(decl, names.available) {
                for other in list[..<i] where !other.modifiers.contains(.implicit) && !has(other, names.available) && isRepeated(decl, other) {
                    report("invalid redeclaration of '\(fullName(decl))'", decl, id: "redeclaration")
                    break
                }
            }
        }
    }
    private func isRepeated(_ a: SwlDecl, _ b: SwlDecl) -> Bool {
        let types = (a.kind.isNominal || a.kind == .typealias, b.kind.isNominal || b.kind == .typealias)
        // An extension's member is a requirement's default.
        guard a.module === b.module, a.parent?.kind != .protocol || b.parent?.kind == .protocol, b.parent?.kind != .protocol || a.parent?.kind == .protocol, isVisible(a, from: b), isVisible(b, from: a) else { return false }
        if types.0 || types.1 { return types.0 && types.1 && signature(of: a.parent!) === signature(of: b.parent!) }
        guard a.kind == b.kind, a.isStatic == b.isStatic, a.labels == b.labels,
              a.modifiers.intersection([.prefix, .postfix]) == b.modifiers.intersection([.prefix, .postfix]) else { return false }
        let mine = signature(of: a) ?? signature(of: a.parent!), theirs = signature(of: b) ?? signature(of: b.parent!)
        guard mine?.requirements ?? [] == theirs?.requirements ?? [], mine?.params.count == theirs?.params.count else { return false }
        switch a.kind {
        case .variable, .enumElement: return true
        case .function, .initializer, .subscript: return !interfaceType(of: a).isError && interfaceType(of: a) == interfaceType(of: b)
        default: return false
        }
    }

    private func checkPlace(_ decl: SwlDecl) {
        guard decl.kind == .subscript || decl.kind == .initializer || decl.kind == .deinitializer else { return }
        guard let nominal = decl.nominalParent, decl.kind != .deinitializer || (decl.parent === nominal && nominal.kind != .protocol) else {
            report(decl.kind == .deinitializer ? "deinitializers may only be declared within a class or noncopyable type"
                    : "'\(types.text(decl.name))' may only be declared within a type", decl, id: "place")
            return
        }
        if decl.kind == .deinitializer, nominal.kind != .class, let copyable = known(names.Copyable), conformance(of: selfType(of: nominal), to: copyable) != nil {
            report("deinitializer cannot be declared in \(kindText(nominal)) '\(types.text(nominal.name))' that conforms to 'Copyable'", decl, id: "place")
        }
    }

    private func checkParams(_ decl: SwlDecl) {
        guard decl.kind == .function || decl.kind == .initializer, !decl.modifiers.contains(.implicit), let copyable = known(names.Copyable) else { return }
        for p in params(of: decl) where p.flags.isDisjoint(with: [.inout, .owned, .shared, .noImplicitCopy]) && !satisfies(p.type, copyable, signature(of: decl)) {
            report("parameter of noncopyable type '\(shown(p.type))' must specify ownership", decl, id: "ownership")
        }
    }

    private func checkThrown(_ decl: SwlDecl) {
        let type = thrownType(of: decl)
        guard !type.isNone, type != types.anyError, let error = known(names.Error), !satisfies(type, error, signature(of: decl)) else { return }
        report("thrown type '\(shown(type))' does not conform to the 'Error' protocol", decl, id: "thrown")
    }

    private func checkOverride(_ decl: SwlDecl) {
        guard decl.parent?.kind == .class, decl.kind != .deinitializer, !decl.modifiers.contains(.implicit) else { return }
        let isMarked = decl.modifiers.contains(.override) || (decl.kind == .initializer && decl.modifiers.contains(.required))
        guard let base = isMarked ? overridden(by: decl) : inheritedMatch(decl) else { return }
        if decl.kind == .initializer {
            if !isMarked, !base.modifiers.contains(.convenience) { report("overriding declaration requires an 'override' keyword", decl, id: "override") }
            return
        }
        guard isVisible(base, from: decl) else { return }
        if base.modifiers.contains(.final) || (base.isStatic && !base.modifiers.contains(.class)) {
            report("'\(fullName(decl))' overrides a \(base.modifiers.contains(.final) ? "'final'" : "'static'") declaration", decl, id: "override")
        } else if !isMarked { report("overriding declaration requires an 'override' keyword", decl, id: "override") }
    }
}
