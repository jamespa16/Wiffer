// The functions of the module `Builtin`, which only the standard library and files with
// `import Builtin` can name. Nothing declares them in source: a name has a function if it
// is in one of the tables here, and the types in it, `add_Int8` or `zext_Int8_Int16`, are
// part of its type. The tables are include/swift/AST/Builtins.def of the pinned compiler
// for the functions that its embedded standard library names; others are an error.
//
// A type is written with one letter:
//
//   P  RawPointer      W  Word          I  Int1           L  Int64         i  Int32
//   N  NativeObject    O  BridgeObject  B  Int8           S  Swift.String  !  Never
//   0  1  2  the types in the name      b  Int1, for each element of type 0
//   e  the element of type 0            T  U  V  a type parameter; T* its metatype
//   R  Borrow<T>       M  any (~Copyable & ~Escapable).Type
//   c  @convention(c) (P) -> (), or () -> () if it is the last; E  (P) throws(U) -> ()
//
// `&` before a parameter is inout, `=` is __owned, `+` is __shared.

extension SwlSema {
    /// Functions that have all of their types in their names.
    private static let typedBuiltins: [(names: String, type: String)] = [
        ("add sub mul and or xor shl lshr ashr sdiv udiv srem urem fadd fsub fmul fdiv frem", "00>0"),
        ("add_nsw add_nuw sub_nsw sub_nuw mul_nsw mul_nuw sdiv_exact udiv_exact", "00>0"),
        ("cmp_eq cmp_ne cmp_sge cmp_sgt cmp_sle cmp_slt cmp_uge cmp_ugt cmp_ule cmp_ult", "00>b"),
        ("fcmp_oeq fcmp_une fcmp_oge fcmp_ogt fcmp_ole fcmp_olt fcmp_one fcmp_ord fcmp_uno fcmp_ueq fcmp_uge fcmp_ugt fcmp_ule fcmp_ult", "00>b"),
        ("fneg assumeNonNegative int_bswap int_bitreverse int_ctpop int_ceil int_floor int_fabs int_rint int_nearbyint int_round int_roundeven int_trunc int_sqrt", "0>0"),
        ("int_cos int_sin int_exp int_exp2 int_log int_log10 int_log2", "0>0"),
        ("int_ctlz int_cttz", "0I>0"),
        ("int_copysign int_minnum int_maxnum", "00>0"),
        ("int_fma int_fmuladd", "000>0"),
        ("int_expect stringObjectOr", "00>0"),
        ("assume", "0>0"),
        ("int_is_constant", "0>I"),
        ("trunc zext sext truncOrBitCast zextOrBitCast sextOrBitCast fptrunc fpext fptosi fptoui sitofp uitofp bitcast itofp_with_overflow", "0>1"),
        ("s_to_s_checked_trunc s_to_u_checked_trunc u_to_s_checked_trunc u_to_u_checked_trunc", "0>(1I)"),
        ("sadd_with_overflow uadd_with_overflow ssub_with_overflow usub_with_overflow smul_with_overflow umul_with_overflow", "00I>(0I)"),
        ("ptrtoint", "P>0"),
        ("inttoptr", "0>P"),
        ("gepRaw", "P0>P"),
        ("gep gepProjection unprotectedGepProjection", "P0T*>P"),
        ("getTailAddr", "P0T*U*>P"),
        ("extractelement", "01>e"),
        ("insertelement", "012>0"),
        ("shufflevector", "001>0"),
        ("int_vector_reduce_smax int_vector_reduce_smin int_vector_reduce_umax int_vector_reduce_umin int_vector_reduce_add int_vector_reduce_mul int_vector_reduce_and int_vector_reduce_or int_vector_reduce_xor", "0>e"),
        ("int_memcpy int_memmove", "PP2I>()"),
        ("bitWidth", "0>W"),
        ("isNegative", "0>I"),
        ("wordAtIndex", "0W>W"),
    ]
    /// Functions of the pointer they are given, with an ordering or two in their names.
    private static let atomicBuiltins: [(name: String, orderings: Int, type: String)] = [
        ("atomicload", 1, "P>0"), ("atomicstore", 1, "P0>()"), ("cmpxchg", 2, "P00>(0I)"),
        ("atomicrmw_add", 1, "P0>0"), ("atomicrmw_sub", 1, "P0>0"), ("atomicrmw_xchg", 1, "P0>0"), ("atomicrmw_and", 1, "P0>0"), ("atomicrmw_or", 1, "P0>0"),
        ("atomicrmw_xor", 1, "P0>0"), ("atomicrmw_max", 1, "P0>0"), ("atomicrmw_min", 1, "P0>0"), ("atomicrmw_umax", 1, "P0>0"), ("atomicrmw_umin", 1, "P0>0"),
    ]
    private static let builtins: [(names: String, type: String)] = [
        ("sizeof strideof alignof", "T*>W"),
        ("ispod isbitwisetakable isConcrete isOptional", "T*>I"),
        ("canBeClass", "T*>B"),
        ("typedAllocationID", "T*>L"),
        ("is_same_metatype", "MM>I"),
        ("addressof unprotectedAddressOf", "&T>P"),
        ("addressOfBorrow unprotectedAddressOfBorrow", "T>P"),
        ("addressOfRawLayout", "+T>P"),
        ("load take loadRaw loadInvariant", "P>T"),
        ("initialize assign storeRaw", "=TP>()"),
        ("destroy", "T*P>()"),
        ("destroyArray", "T*PW>()"),
        ("copyArray takeArrayNoAlias takeArrayFrontToBack takeArrayBackToFront assignCopyArrayNoAlias assignCopyArrayFrontToBack assignCopyArrayBackToFront assignTakeArray", "T*PPW>()"),
        ("allocRaw", "WW>P"),
        ("allocRawTyped", "WWT*>P"),
        ("deallocRaw", "PWW>()"),
        ("deallocRawTyped", "PWWT*>()"),
        ("allocErrorBoxTyped", "PWW>P"),
        ("deallocErrorBoxTyped", "PWW>()"),
        ("stackAlloc unprotectedStackAlloc", "WWW>P"),
        ("stackDealloc endUnpairedAccess", "P>()"),
        ("bindMemory", "PWT*>W"),
        ("rebindMemory", "PW>W"),
        ("assumeAlignment", "PW>P"),
        ("projectTailElems", "TU*>P"),
        ("beginUnpairedModifyAccess", "PPT*>()"),
        ("performInstantaneousReadAccess", "PT*>()"),
        ("retain release autorelease fixLifetime", "T>()"),
        ("isUnique isUnique_native beginCOWMutation beginCOWMutation_native", "&T>I"),
        ("endCOWMutation", "&T>()"),
        ("COWBufferForReading", "=T>T"),
        ("bridgeToRawPointer", "T>P"),
        ("bridgeFromRawPointer", "P>T"),
        ("castToNativeObject unsafeCastToNativeObject", "=T>N"),
        ("castFromNativeObject", "=N>T"),
        ("castToBridgeObject", "=TW>O"),
        ("castReferenceFromBridgeObject", "=O>T"),
        ("castBitPatternFromBridgeObject", "O>W"),
        ("classifyBridgeObject", "O>(II)"),
        ("valueToBridgeObject", "T>O"),
        ("castReference reinterpretCast", "=T>U"),
        ("markDependence", "TU>T"),
        ("convertUnownedUnsafeToGuaranteed", "T&U>V"),
        ("makeBorrow", "+T>R"),
        ("dereferenceBorrow", "+R>T"),
        ("zeroInitializer", ">T"),
        ("condfail_message", "IP>()"),
        ("staticReport", "IIP>()"),
        ("int_trap unreachable conditionallyUnreachable", ">!"),
        ("onFastPath", ">()"),
        ("assert_configuration", ">i"),
        ("globalStringTablePointer", "S>P"),
        // With a function for a parameter: made below.
        ("once", "Pc>()"),
        ("onceWithContext", "PcP>()"),
        ("emplace", "+E>T"),
        ("injectEnumTag", "&Ti>()"),
    ]

    /// Whether a declaration can name what is in `Builtin`.
    func seesBuiltin(from context: SwlDecl) -> Bool {
        let module = context.kind == .module ? context : context.module
        if module === swift || module?.name == names.SwiftShims || module == nil { return true }
        guard context.file >= 0 else { return false }
        return importsBuiltin(Int(context.file))
    }
    func importsBuiltin(_ file: Int) -> Bool {
        front.files[file].resolved.statements.contains { item in
            guard case .decl(let d) = item.item, let i = d.as(ImportDeclSyntax.self), i.path.count == 1 else { return false }
            return i.path.first?.name.text == "Builtin"
        }
    }

    /// The function of that name in `Builtin`.
    func builtinFunction(_ name: SwlName) -> SwlDecl? {
        if let done = builtin.memberTable[name] { return done.first }
        let decl = makeBuiltin(name)
        builtin.memberTable[name] = decl.map { [$0] } ?? []
        return decl
    }

    private func makeBuiltin(_ name: SwlName) -> SwlDecl? {
        let text = types.text(name)
        if text.utf8.count > 200 { return nil }
        for (list, type) in SwlSema.builtins where swlHas(list, text) { return makeBuiltin(name, type, []) }
        let words = swlSplit(text, 95)
        if words.count == 2, words[0] == "allocWithTailElems", let n = swlSmall(words[1]), n > 0, n < 20 { return makeTailAllocation(name, n) }
        // The types are at the end.
        var start = words.count
        var named: [SwlType] = []
        while start > 1, named.count < 3, let type = builtinType(words[start - 1], []) { named.insert(type, at: 0); start -= 1 }
        if named.isEmpty { return nil }
        let base = swlJoined(Array(words[0..<start]), "_")
        for (list, type) in SwlSema.typedBuiltins where swlHas(list, base) { return makeBuiltin(name, type, named) }
        for (atomic, count, type) in SwlSema.atomicBuiltins where base.utf8.starts(with: atomic.utf8) {
            var rest = Array(words[swlSplit(atomic, 95).count..<start])
            while let last = rest.last, rest.count > count, last == "volatile" || last == "singlethread" { rest.removeLast() }
            if rest.count == count, rest.allSatisfy({ ["unordered", "monotonic", "acquire", "release", "acqrel", "seqcst"].contains($0) }), named.count == 1 { return makeBuiltin(name, type, named) }
        }
        return nil
    }

    private func makeBuiltin(_ name: SwlName, _ rule: String, _ named: [SwlType]) -> SwlDecl? {
        let letters = Array(rule.utf8)
        var params: [SwlParamDecl] = [], count = 0, used = 0, isWrong = false
        var at = 0
        func parameter(_ i: Int) -> SwlType { count = max(count, i + 1); return types.param(0, i) }
        func one() -> SwlType {
            let c = letters[at]
            at += 1
            var type: SwlType
            switch c {
            case UInt8(ascii: "P"): return types.builtin(.rawPointer)
            case UInt8(ascii: "W"): return types.builtin(.word)
            case UInt8(ascii: "I"): return types.builtin(.int, 1)
            case UInt8(ascii: "B"): return types.builtin(.int, 8)
            case UInt8(ascii: "i"): return types.builtin(.int, 32)
            case UInt8(ascii: "L"): return types.builtin(.int, 64)
            case UInt8(ascii: "N"): return types.builtin(.nativeObject)
            case UInt8(ascii: "O"): return types.builtin(.bridgeObject)
            case UInt8(ascii: "S"): return known("String").map { types.nominal($0) } ?? .error
            case UInt8(ascii: "!"): return known("Never").map { types.nominal($0) } ?? .error
            case UInt8(ascii: "M"): return types.make(.existentialMetatype, 0, [types.existential([], [.noncopyable, .nonescapable]).id])
            case UInt8(ascii: "R"): return types.builtin(.borrow, 0, parameter(0))
            case UInt8(ascii: "c"):
                var list = [SwlParam(type: types.builtin(.rawPointer))]
                if at >= letters.count || letters[at] == UInt8(ascii: ">") { list = [] }
                return types.function(list, .void, [.conventionC, .escaping])
            case UInt8(ascii: "E"): return types.function([SwlParam(type: types.builtin(.rawPointer))], .void, throwing: parameter(1), .throwing)
            case UInt8(ascii: "0"), UInt8(ascii: "1"), UInt8(ascii: "2"):
                let i = Int(c - UInt8(ascii: "0"))
                used = max(used, i + 1)
                if i < named.count { return named[i] }
                isWrong = true
                return .error
            case UInt8(ascii: "b"):
                guard let first = named.first else { isWrong = true; return .error }
                return vector(first).map { types.builtin(.vector, $0.count, types.builtin(.int, 1)) } ?? types.builtin(.int, 1)
            case UInt8(ascii: "e"):
                guard let first = named.first, let v = vector(first) else { isWrong = true; return .error }
                return v.element
            case UInt8(ascii: "T"): type = parameter(0)
            case UInt8(ascii: "U"): type = parameter(1)
            case UInt8(ascii: "V"): type = parameter(2)
            case UInt8(ascii: "("):
                var list: [SwlType] = []
                while letters[at] != UInt8(ascii: ")") { list.append(one()) }
                at += 1
                return list.isEmpty ? .void : types.tuple(list.map { ($0, .empty) })
            default: isWrong = true; return .error
            }
            if at < letters.count, letters[at] == UInt8(ascii: "*") { at += 1; type = types.metatype(type) }
            return type
        }
        while letters[at] != UInt8(ascii: ">") {
            var flags: SwlParamFlags = []
            switch letters[at] {
            case UInt8(ascii: "&"): flags = .inout; at += 1
            case UInt8(ascii: "="): flags = .owned; at += 1
            case UInt8(ascii: "+"): flags = .shared; at += 1
            default: break
            }
            params.append(SwlParamDecl(name: .empty, label: .empty, type: one(), flags: flags))
        }
        at += 1
        let result = one()
        if isWrong || named.count != used { return nil }
        let decl = finish(builtin: name, params, result, count)
        if name == types.name("emplace") { decl.modifiers.insert(.throwing); decl.thrownType = types.param(0, 1) }
        return decl
    }
    /// `(C.Type, count, Element.Type, ...) -> C`
    private func makeTailAllocation(_ name: SwlName, _ n: Int) -> SwlDecl {
        var list = [types.metatype(types.param(0, 0))]
        for i in 1...n { list.append(types.builtin(.word)); list.append(types.metatype(types.param(0, i))) }
        return finish(builtin: name, list.map { SwlParamDecl(name: .empty, label: .empty, type: $0, flags: []) }, types.param(0, 0), n + 1)
    }
    private func finish(builtin name: SwlName, _ params: [SwlParamDecl], _ result: SwlType, _ count: Int) -> SwlDecl {
        let decl = makeDecl(.function, name, in: builtin)
        decl.access = .public
        decl.labels = params.map(\.label)
        decl.params = params
        decl.type = result
        decl.typeState = .done
        decl.depthOfParams = 0
        for i in 0..<count {
            let param = makeDecl(.genericParam, types.name(["T", "U", "V"].indices.contains(i) ? ["T", "U", "V"][i] : "T\(i)"), in: decl)
            param.index = Int32(i)
            decl.genericParams.append(param)
        }
        // Any type at all will do, copyable or not.
        if count > 0 { decl.signature = SwlSignature(self, (0..<count).map { types.param(0, $0) }, []) }
        decl.signatureState = .done
        return decl
    }
    private func vector(_ type: SwlType) -> (count: Int, element: SwlType)? {
        guard types.kind(type) == .builtin, types.payload(type) == SwlBuiltinType.vector.rawValue else { return nil }
        return (Int(types.operand(type, 0)), types.typeOperand(type, 1))
    }
}

/// Whether a word is in a list with spaces between.
private func swlHas(_ list: String, _ word: String) -> Bool {
    var rest = word.utf8.makeIterator(), isSame = true
    for c in list.utf8 {
        if c == 32 {
            if isSame, rest.next() == nil { return true }
            rest = word.utf8.makeIterator()
            isSame = true
        } else if isSame, rest.next() != c { isSame = false }
    }
    return isSame && rest.next() == nil
}
private func swlSplit(_ text: String, _ separator: UInt8) -> [String] {
    text.utf8.split(separator: separator, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
}
private func swlSmall(_ text: String) -> Int? {
    var n = 0
    if text.isEmpty || text.utf8.count > 3 { return nil }
    for c in text.utf8 { guard c >= 48, c <= 57 else { return nil }; n = n * 10 + Int(c - 48) }
    return n
}
