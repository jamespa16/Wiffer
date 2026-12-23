// How functions are called: which scalars of which argument travel in the back end's
// signature. Both sides of a call compute this from the function type alone.

/// One argument of a SIL function: an address, or a value of a type.
struct SlwArgument {
    enum Pass {
        /// An address, or the address of a value that stays in memory; the callee doesn't
        /// change it.
        case address
        /// Each scalar.
        case leaves
        /// C: the parts of a struct, by register.
        case pieces([CgCPiece])
        /// C: a copy on the stack.
        case byval
    }
    /// nil: SIL passes an address.
    var layout: SlwLayout?
    var pass: Pass
}

final class SlwSignature {
    let sig: Int32
    /// Indirect results, the indirect error, then the parameters: as a SIL function's
    /// entry block has them.
    let arguments: [SlwArgument]
    /// The direct results as SIL sees them: one value, or a tuple.
    let result: SlwLayout
    /// The result goes through a pointer that is the first argument.
    let resultInMemory: Bool
    /// C: the result's registers.
    let resultPieces: [CgCPiece]?
    /// The scalars that come back, results or error: wide enough for both.
    let returned: [CgType]
    let canThrow: Bool
    /// The error that a throwing function returns directly.
    let error: SlwLayout?
    /// The last parameter is a closure's context, which isn't in `arguments`.
    let hasContext: Bool
    let isC: Bool
    /// What a coroutine yields, instead of results; nil: an address.
    var isCoroutine = false
    var yields: [SlwLayout?] = []
    /// Words behind the arguments that SIL doesn't have: a key path accessor's.
    var extraWords = 0

    init(sig: Int32, arguments: [SlwArgument], result: SlwLayout, resultInMemory: Bool, resultPieces: [CgCPiece]?, returned: [CgType],
         canThrow: Bool, error: SlwLayout?, hasContext: Bool, isC: Bool) {
        self.sig = sig; self.arguments = arguments; self.result = result; self.resultInMemory = resultInMemory
        self.resultPieces = resultPieces; self.returned = returned; self.canThrow = canThrow; self.error = error
        self.hasContext = hasContext; self.isC = isC
    }
}

extension CgCPiece {
    /// The piece as a scalar; an odd size is widened.
    var leaf: SlwLeaf {
        let t: CgType = isFloat ? (size <= 4 ? .f32 : .f64) : size == 1 ? .i8 : size == 2 ? .i16 : size <= 4 ? .i32 : .i64
        return SlwLeaf(offset: offset, type: t)
    }
}

extension SlwModule {
    /// The signature of a lowered function type.
    func signature(_ t: BridgedASTType) throws(SlwError) -> SlwSignature {
        guard let key = t.type, let f = t.node.function, t.node.kind == .silFunction else { throw SlwError("not a function type: " + slwName(t)) }
        if let s = signatures[key] { return s }
        let s = try makeSignature(t, f)
        signatures[key] = s
        return s
    }

    private func makeSignature(_ t: BridgedASTType, _ f: NsilFunctionInfo) throws(SlwError) -> SlwSignature {
        if f.isAsync { throw SlwError("async functions") }
        if f.coroutineKind > 1 { throw SlwError("coroutines that aren't yield_once") }
        var isC = false, isMethod = false, words = -1
        switch f.representation {
        case .Thick, .Thin, .Closure: break
        case .Method, .WitnessMethod: isMethod = true
        case .CFunctionPointer: isC = true
        // What KeyPath.swift calls with an address of captured arguments and their size,
        // whether there are any or not.
        case .KeyPathAccessorGetter: words = 3
        case .KeyPathAccessorSetter: words = 3
        case .KeyPathAccessorEquals: words = 2
        case .KeyPathAccessorHash: words = 1
        default: throw SlwError("the calling convention of " + slwName(t))
        }
        func layout(_ c: BridgedCanType) throws(SlwError) -> SlwLayout {
            var u = c.getRawType()
            if !f.patternSubstitutions.isEmpty() { u = u.subst(f.patternSubstitutions) }
            if !f.invocationSubstitutions.isEmpty() { u = u.subst(f.invocationSubstitutions) }
            let l = try layouts.layout(u)
            if l.isDynamic { throw SlwError("a generic function type: " + slwName(t)) }
            return l
        }

        var arguments: [SlwArgument] = [], results: [SlwLayout] = []
        for r in f.results {
            switch r.convention {
            case .Indirect: arguments.append(SlwArgument(layout: nil, pass: .address))
            case .Owned, .Unowned, .UnownedInnerPointer, .Autoreleased, .Guaranteed: results.append(try layout(r.type))
            default: throw SlwError("a result convention of " + slwName(t))
            }
        }
        var error: SlwLayout? = nil
        if let e = f.errorResult {
            if e.convention == .Indirect { arguments.append(SlwArgument(layout: nil, pass: .address)) } else { error = try layout(e.type) }
        }
        for p in f.parameters {
            switch p.convention {
            case .Indirect_In, .Indirect_In_Guaranteed, .Indirect_Inout, .Indirect_InoutAliasable, .Indirect_In_CXX:
                arguments.append(SlwArgument(layout: nil, pass: .address))
            case .Direct_Owned, .Direct_Unowned, .Direct_Guaranteed:
                let l = try layout(p.type)
                arguments.append(SlwArgument(layout: l, pass: isC ? try pieces(l) : l.leaves != nil ? .leaves : .address))
            default: throw SlwError("a parameter convention of " + slwName(t))
            }
        }
        if f.coroutineKind != 0 && (f.errorResult != nil || !results.isEmpty || f.representation == .CFunctionPointer) { throw SlwError("a coroutine that throws or returns something") }
        var yields: [SlwLayout?] = [], yielded: [CgType] = []
        for y in f.yields {
            switch y.convention {
            case .Indirect_In, .Indirect_In_Guaranteed, .Indirect_Inout, .Indirect_InoutAliasable: yields.append(nil); yielded.append(.i64)
            default:
                let l = try layout(y.type)
                guard let x = l.leaves else { throw SlwError("a coroutine that yields too much") }
                yields.append(l); yielded += x.map { $0.type }
            }
        }
        if !CgSignature.fits(yielded) { throw SlwError("a coroutine that yields too much") }
        let result: SlwLayout
        if results.count == 1 { result = results[0] } else {
            var b = SlwRecordBuilder()
            for r in results { try b.add(r) }
            result = b.finish()
        }

        var returned: [CgType] = [], inMemory = false, resultPieces: [CgCPiece]? = nil
        if isC {
            if case .pieces(let p) = try pieces(result) { resultPieces = p; returned = p.map { $0.leaf.type } } else { inMemory = true; returned = [.i64] }
        } else {
            if let l = result.leaves, CgSignature.fits(l.map { $0.type }) { returned = l.map { $0.type } } else { inMemory = true }
            if let e = error {
                guard let l = e.leaves, CgSignature.fits(l.map { $0.type }) else { throw SlwError("an error too large for registers in " + slwName(t)) }
                guard let both = SlwSignature.merge(returned, l.map { $0.type }) else { throw SlwError("float and double as result and error of " + slwName(t)) }
                returned = both
            }
        }

        var params: [CgParam] = inMemory ? [CgParam(.i64)] : []
        for (k, a) in arguments.enumerated() {
            let isSelf = isMethod && f.hasSelf && k == arguments.count - 1
            switch a.pass {
            case .address: params.append(CgParam(.i64, isSelf ? .selfContext : .plain))
            case .leaves:
                let l = a.layout!.leaves!
                if isSelf && l.count == 1 && l[0].type == .i64 { params.append(CgParam(.i64, .selfContext)) } else { for x in l { params.append(CgParam(x.type)) } }
            case .pieces(let p):
                // C wants narrow signed integers extended by their sign.
                let signed = a.layout!.leaves?.count == 1 && isSigned(f.parameters[k - (arguments.count - f.parameters.count)].type.getRawType())
                for x in p { params.append(CgParam(x.leaf.type, signed: signed)) }
            case .byval: params.append(.byval(size: a.layout!.size, align: a.layout!.align))
            }
        }
        var extra = 0
        if words >= 0 {
            guard arguments.count <= words, params.count == arguments.count, params.allSatisfy({ $0.type == .i64 }), f.errorResult == nil else { throw SlwError("another key path accessor than KeyPath.swift calls: " + slwName(t)) }
            extra = words + 1 - arguments.count
            params += [CgParam](repeating: CgParam(.i64), count: extra)
        }
        let hasContext = f.representation == .Thick
        if hasContext { params.append(CgParam(.i64, .selfContext)) }
        let throwing = f.errorResult != nil
        let isCoroutine = f.coroutineKind != 0
        if isCoroutine { returned = yielded }
        let sig = try cg { () throws(CgError) in try self.module.signature(CgSignature(isC ? .c : .swallow, params, returned, canThrow: throwing, isCoroutine: isCoroutine)) }
        let s = SlwSignature(sig: sig, arguments: arguments, result: result, resultInMemory: inMemory, resultPieces: resultPieces, returned: returned,
                            canThrow: throwing, error: error, hasContext: hasContext, isC: isC)
        s.isCoroutine = isCoroutine; s.yields = yields; s.extraWords = extra
        return s
    }

    private func isSigned(_ t: BridgedASTType) -> Bool {
        guard let d = t.node.decl.decl else { return false }
        return layouts.ast.isStdlibDecl(d, "Int8") || layouts.ast.isStdlibDecl(d, "Int16")
    }

    private func pieces(_ l: SlwLayout) throws(SlwError) -> SlwArgument.Pass {
        if l.size == 0 { return .pieces([]) }
        guard let leaves = l.leaves else {
            if l.size <= 16 { throw SlwError("a C argument without scalars") }
            return .byval
        }
        for x in leaves where x.type == .v128 { throw SlwError("a vector as a C argument") }
        guard let p = cgClassifyC(leaves.map { ($0.offset, $0.type == .i1 ? .i8 : $0.type) }, size: l.size) else { return .byval }
        return .pieces(p)
    }
}

extension SlwSignature {
    /// One list of registers for two lists of scalars, each in its order; nil: there is none.
    static func merge(_ a: [CgType], _ b: [CgType]) -> [CgType]? {
        var out: [CgType] = []
        for sse in [false, true] {
            let x = a.filter { $0.isSSE == sse }, y = b.filter { $0.isSSE == sse }
            for k in 0 ..< max(x.count, y.count) {
                if k >= x.count { out.append(y[k]) } else if k >= y.count || x[k] == y[k] { out.append(x[k]) } else if sse { return nil } else { out.append(.i64) }
            }
        }
        return out
    }
    /// Where in `returned` each scalar of a result or error is.
    static func places(_ list: [CgType], in returned: [CgType]) -> [Int] {
        var used = [Bool](repeating: false, count: returned.count), out: [Int] = []
        for t in list {
            for k in returned.indices where !used[k] && returned[k].isSSE == t.isSSE { used[k] = true; out.append(k); break }
        }
        return out
    }
}
