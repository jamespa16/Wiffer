// What a SIL function type says, decoded from the type's syntax.

enum StxConvention: UInt8 {
    /// No attribute: passed directly, unowned (or trivial).
    case unowned
    // parameters
    case guaranteed, owned, `in`, inGuaranteed, `inout`, inoutAliasable, inCXX
    case packGuaranteed, packOwned, packInout
    // results (`owned`, `guaranteed`, `inout` too)
    case out, packOut, error, errorIndirect, autoreleased, unownedInnerPointer, guaranteedAddress

    static let names: [StaticString] = ["", "guaranteed", "owned", "in", "in_guaranteed", "inout", "inout_aliasable",
        "in_cxx", "pack_guaranteed", "pack_owned", "pack_inout", "out", "pack_out", "error", "error_indirect", "autoreleased",
        "unowned_inner_pointer", "guaranteed_address"]

    /// Whether the value is passed by address.
    var isIndirect: Bool {
        switch self {
        case .in, .inGuaranteed, .inout, .inoutAliasable, .inCXX, .packGuaranteed, .packOwned, .packInout, .out, .packOut,
             .errorIndirect, .guaranteedAddress: return true
        default: return false
        }
    }
}

struct StxParameter {
    var type: StxType
    var convention = StxConvention.unowned
    /// The other attributes: sil_isolated, sil_sending, sil_implicit_leading_param,
    /// lifetime, noDerivative, const.
    var attributes: [StxName] = []
}

struct StxFunctionType {
    /// `<T where ...>` in front of the parameters, or none.
    var signature = StxType.none
    /// `@substituted <A> (A) -> A for <Int>`: the types below are in terms of
    /// `substitutedSignature`; `substitutions` are its arguments.
    var substitutedSignature = StxType.none
    var substitutions: [StxType] = []
    /// `@convention(...)`'s word: thin, method, witness_method, c, block,
    /// objc_method, ...; none means thick.
    var convention = StxName.none
    /// `@convention(witness_method: P)`'s protocol.
    var witnessProtocol = StxType.none
    /// `@callee_guaranteed`, `@callee_owned`; none is unowned (a thin function).
    var callee = StxName.none
    /// noescape, async, yield_once, Sendable, pseudogeneric, ... in order.
    var attributes: [StxName] = []
    var parameters: [StxParameter] = []
    var yields: [StxParameter] = []
    /// Without the error.
    var results: [StxParameter] = []
    var error: StxParameter?
}

extension StxContext {
    private func convention(_ n: StxName) -> StxConvention? {
        for i in 1..<conventionNames.count where conventionNames[i] == n { return StxConvention(rawValue: UInt8(i)) }
        return n == words.in_constant ? .in : nil       // its old name
    }

    /// Takes the attributes that belong to the parameter or result off its type.
    /// By hand they may be written after one of the type's: `@noescape @guaranteed () -> ()`.
    private func parameter(_ t: StxType) -> StxParameter {
        var isYield = false
        return parameter(t, &isYield)
    }

    private func parameter(_ t: StxType, _ isYield: inout Bool) -> StxParameter {
        var out = StxParameter(type: t), t = t, own: [StxType] = []
        while self[t].kind == .attributed {
            let n = self[t].name
            var isOwn = false
            if let c = convention(n) { out.convention = c }
            else if n == words.yields { isYield = true }
            else if parameterAttributes.contains(n) { out.attributes.append(n) }
            else { own.append(t); isOwn = true }
            t = elem(t, 0).type
            if !isOwn {
                out.type = t
                for a in own.reversed() {
                    out.type = internType(.attributed, flags: self[a].flags, name: self[a].name, [StxTypeElem(out.type)] + elems(a).dropFirst())
                }
            }
        }
        return out
    }

    /// nil if `t` isn't a function type.
    func functionType(_ t: StxType) -> StxFunctionType? {
        var out = StxFunctionType(), t = t, isSubstituted = false
        while true {
            let n = self[t]
            switch n.kind {
            case .attributed:
                if n.name == words.convention {
                    out.convention = elem(t, 1).label
                    // `witness_method: P`
                    if n.count > 2 { out.witnessProtocol = elem(t, 2).type }
                } else if n.name == words.substituted { isSubstituted = true }
                else if bytes(n.name).starts(with: [0x63, 0x61, 0x6c, 0x6c, 0x65, 0x65, 0x5f]) { out.callee = n.name } // callee_
                else { out.attributes.append(n.name) }
                t = elem(t, 0).type
            case .generic:
                if isSubstituted { out.substitutedSignature = elem(t, 0).type } else if out.signature.isNone { out.signature = elem(t, 0).type }
                else { out.signature = internType(.generic, [StxTypeElem(out.signature), elem(t, 0)]) }
                t = elem(t, 1).type
            case .substituted:
                out.substitutions = elems(t).dropFirst().map { $0.type }
                t = elem(t, 0).type
            case .tuple where n.count == 1: t = elem(t, 0).type        // `(function type)`
            case .function:
                let es = elems(t)
                out.parameters = elems(es[es.startIndex].type).map { parameter($0.type) }
                if n.flags & StxTypeFlags.yields != 0 {
                    let y = es[es.endIndex - 2].type
                    out.yields = self[y].kind == .tuple ? elems(y).map { parameter($0.type) } : [parameter(y)]
                }
                if n.flags & StxTypeFlags.async != 0 { out.attributes.append(words.async) }
                var r = es[es.endIndex - 1].type
                // `@lifetime(copy 0) (@out A, @error B)` is about all of them.
                var inside = r
                while self[inside].kind == .attributed, bytes(self[inside].name).elementsEqual([0x6c, 0x69, 0x66, 0x65, 0x74, 0x69, 0x6d, 0x65]) { inside = elem(inside, 0).type }
                if self[inside].kind == .tuple { r = inside }
                // The elements of a tuple are results, but labels say that one result is
                // a tuple: specialized functions have such.
                let results = self[r].kind == .tuple && elems(r).allSatisfy({ $0.label.isEmpty }) ? elems(r).map { $0.type } : [r]
                for t in results {
                    var isYield = false
                    let x = parameter(t, &isYield)
                    if isYield { out.yields.append(x) } else if x.convention == .error || x.convention == .errorIndirect { out.error = x } else { out.results.append(x) }
                }
                return out
            default: return nil
            }
        }
    }
}
