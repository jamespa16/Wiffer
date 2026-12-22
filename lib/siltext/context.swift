// lib/siltext: a reader and printer for the SIL text that the pinned upstream
// swiftc prints (SELF_HOST_ROADMAP.md SH5). The model is syntax level: what the
// text says, structured, with nothing resolved. NativeSIL is built from it.
//
//   context.swift   StxContext: interned names, types and declaration references
//   lexer.swift     StxParser's scanner, errors and limits
//   types.swift     the type parser (no recursion) and printer
//   function.swift  what a function type says: conventions, parameters, results
//   insts.swift     the instruction table: one format string per opcode
//   model.swift     items, functions, blocks, instructions
//   parse.swift     functions, blocks and instructions: text -> model
//   items.swift     the other top-level items: text -> model
//   uses.swift      value numbering, use lists, predecessors, loop headers
//   print.swift     model -> text
//   reader.swift    StxReader: a file as a stream of top-level items
//   width.swift     columns of characters (generated)
//   float.swift     the comment of a float_literal
//   decls.swift     the Swift declarations in a file's header
//   typetable.swift StxTypeTable: fields, cases and triviality of types, from them

/// An interned byte string: an identifier, a symbol, a string literal's bytes.
/// 0 is the empty string.
struct StxName: Equatable, Hashable {
    var id: UInt32
    static let none = StxName(id: 0)
    var isEmpty: Bool { id == 0 }
}

/// An interned type (or a part of one: a generic signature, a requirement, an
/// attribute's argument). Equal ids mean equal types, as written. 0 is "none".
struct StxType: Equatable, Hashable {
    var id: UInt32
    static let none = StxType(id: 0)
    var isNone: Bool { id == 0 }
}

/// A SIL type, `$T` or `$*T`.
struct StxSILType: Equatable {
    /// type id << 1 | isAddress; 0 is "none".
    var bits: UInt32
    static let none = StxSILType(bits: 0)
    init(bits: UInt32) { self.bits = bits }
    init(_ type: StxType, isAddress: Bool) { bits = type.id << 1 | (isAddress ? 1 : 0) }
    var type: StxType { StxType(id: bits >> 1) }
    var isAddress: Bool { bits & 1 != 0 }
    var isNone: Bool { bits == 0 }
}

/// An interned declaration reference, `#Optional.some!enumelt`.
struct StxDeclRef: Equatable, Hashable {
    var id: UInt32
    static let none = StxDeclRef(id: 0)
    var isNone: Bool { id == 0 }
}

enum StxTypeKind: UInt8 {
    case none
    /// `Name<args>`; elems are the generic arguments. Also a generic
    /// parameter (`T`, `τ_0_0`): only its declaration tells the two apart.
    case name
    /// `Base.Name<args>`; elems[0] is the base.
    case member
    /// `T.Type`, `T.Protocol`; elems[0].
    case metatype, protocolMetatype
    /// `(label: T, ...)`. One unlabelled element is a parenthesised type.
    case tuple
    /// `params effects -> result`. elems: the parameters (a tuple), the thrown
    /// type if flag `typedThrows`, the yields (a tuple) if `yields`, the result.
    case function
    /// `@name(arguments) T`; elems[0] is T, the rest the arguments' words
    /// (StxElemFlags.word / string / comma / colon).
    case attributed
    /// `any T`, `inout T`, `repeat T`, ...: name is the keyword.
    case prefixed
    /// `~T`
    case inverse
    /// `A & B`
    case composition
    case optional, implicitlyUnwrapped
    /// `[T]`, `[K : V]`, `[3 of T]`
    case array, dictionary, inlineArray
    /// `{ var T, let U }`: the elements' labels are `var` and `let`.
    case box
    /// `{ ... } <args>`: elems[0] is the box (or its .generic).
    case boxArguments
    /// `Pack{A, B}`
    case pack
    /// A value generic argument; name is its digits.
    case integer
    /// `<sig> T`: elems[0] the signature, elems[1] the type.
    case generic
    /// `T for <args>`: elems[0] is T.
    case substituted
    /// `<A, B where ...>`: the parameters, then the requirements, which are the
    /// elements of kind .conforms and .sameType.
    case genericSignature
    /// `A : B`, `A == B`: elems[0], elems[1].
    case conforms, sameType
    /// `let N : Int` in a signature: name N, elems[0] the type.
    case valueParameter
    /// `_Trivial(64, 8)`: name and integer elements.
    case layout
    /// A declaration reference: elements are its words.
    case declRef
    /// An attribute of a function or global, `[name words]`.
    case words
    /// `where A, B`: requirements on their own (in `[_specialize ...]`).
    case whereClause
}

struct StxTypeFlags {
    // name, member, valueParameter
    static let escaped: UInt8 = 1       // written `like this`
    // function
    static let async: UInt8 = 1, throwing: UInt8 = 2, typedThrows: UInt8 = 4, yields: UInt8 = 8
    static let `rethrows`: UInt8 = 16
    // words
    static let assigned: UInt8 = 1      // `[stage=raw]`
}

struct StxElemFlags {
    // tuple
    static let variadic: UInt8 = 1
    static let path: UInt8 = 1          // a path component (declRef)
    static let joined: UInt8 = 16       // follows the last path component without a dot
    static let labelEscaped: UInt8 = 2, secondEscaped: UInt8 = 4
    // attribute arguments (label is the word), declaration references
    static let string: UInt8 = 8        // "label"
    static let comma: UInt8 = 16        // preceded by `, `
    static let colon: UInt8 = 32        // followed by `:`
    static let bang: UInt8 = 64         // preceded by `!` (declRef)
    static let dot: UInt8 = 128         // preceded by `.` (declRef)
}

struct StxTypeElem: Equatable {
    var label: StxName
    var second: StxName
    var type: StxType
    var flags: UInt8
    init(_ type: StxType) { label = .none; second = .none; self.type = type; flags = 0 }
    init(label: StxName, second: StxName = .none, type: StxType = .none, flags: UInt8 = 0) {
        self.label = label; self.second = second; self.type = type; self.flags = flags
    }
}

struct StxTypeNode {
    var kind: StxTypeKind
    var flags: UInt8
    var name: StxName
    var start: UInt32
    var count: UInt32
}

/// What a file's items share: names, types and declaration references are
/// interned here, so an item is a few flat arrays of ids. One context can serve
/// any number of files. It only grows.
final class StxContext {
    private(set) var nameBytes: [UInt8] = []
    private var nameEnds: [UInt32] = [0]           // nameEnds[id]; starts are the previous end
    private var nameTable = [UInt32](repeating: 0, count: 1 << 12)
    private(set) var types: [StxTypeNode] = []
    private(set) var elems: [StxTypeElem] = []
    private var typeHashes: [UInt32] = [0]
    private var typeTable = [UInt32](repeating: 0, count: 1 << 12)
    /// Rendered text of types (types.swift): offset and length in `textBytes`.
    var textBytes: [UInt8] = []
    var textRanges: [UInt64] = []
    /// Demangled names, as upstream's comments give them, by symbol. Learnt
    /// from the first mention; the printer writes every mention from here.
    var demangled: [StxName: StxName] = [:]
    let words: StxWords
    /// StxConvention's names, and the other attributes of parameters.
    private(set) var conventionNames: [StxName] = []
    private(set) var parameterAttributes: [StxName] = []
    /// `[name]` in front of a top-level item's name.
    private(set) var itemAttributes: Set<StxName> = []
    let grammar: StxGrammar

    var nameCount: Int { nameEnds.count - 1 }
    var typeCount: Int { types.count - 1 }

    init() {
        types.append(StxTypeNode(kind: .none, flags: 0, name: .none, start: 0, count: 0))
        textRanges.append(0)
        words = StxWords()
        grammar = StxGrammar()
        // StxWords' names have fixed ids: 1, 2, ... in order.
        for w in StxWords.all { _ = intern(w) }
        for i in 0..<StxGrammar.rows.count { grammar.opNames.append(intern(StxGrammar.rows[i].name)) }
        grammar.build(self)
        conventionNames = StxConvention.names.map { intern($0) }
        let others: [StaticString] = ["sil_isolated", "sil_sending", "sil_implicit_leading_param", "lifetime", "_lifetime",
                                      "noDerivative", "const", "isolated"]
        parameterAttributes = others.map { intern($0) }
        // What upstream's parser takes (parseDeclSILOptional), and `let` of
        // globals and the kinds of differentiability witnesses.
        let known: [StaticString] = [
            "_semantics", "_specialize", "always_inline", "asmname", "available", "back_deployed_thunk", "canonical", "clang",
            "distributed", "distributed_proxy_adapter_thunk", "distributed_thunk", "dynamic_replacement_for", "dynamically_replacable",
            "exact_self_class", "export_implementation", "export_interface", "global_init", "global_init_once_fn",
            "heuristic_always_inline", "isolation", "lazy_getter", "lexical_lifetimes", "manual_ownership", "no_allocation",
            "no_existentials", "no_locks", "no_objc_bridging", "no_onstack_pack_metadata", "no_runtime", "noinline",
            "objc_replacement_for", "Onone", "opaque", "Osize", "Ospeed", "ossa", "ownership_for_trivial", "perf_constraint",
            "reabstraction_thunk", "readnone", "readonly", "readwrite", "ref_adhoc_requirement_witness", "releasenone",
            "runtime_accessible", "section", "serialized", "serialized_for_package", "signature_optimized_thunk", "specialized",
            "stack_protection", "stage", "thunk", "transparent", "unsafe_nonescapable_result", "used", "weak_imported",
            "without_actually_escaping", "let", "normal", "forward", "reverse", "linear", "parameters", "results",
        ]
        itemAttributes = Set(known.map { intern($0) })
    }

    // MARK: names

    func bytes(_ n: StxName) -> ArraySlice<UInt8> {
        n.id == 0 ? nameBytes[0..<0] : nameBytes[Int(nameEnds[Int(n.id) - 1])..<Int(nameEnds[Int(n.id)])]
    }

    func string(_ n: StxName) -> String { String(decoding: bytes(n), as: UTF8.self) }

    func intern(_ s: StaticString) -> StxName {
        intern(UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount))
    }

    func intern(_ s: String) -> StxName { intern(Array(s.utf8)) }

    func intern(_ s: [UInt8]) -> StxName { s.withUnsafeBufferPointer { intern($0) } }

    static func hash(_ b: UnsafeBufferPointer<UInt8>) -> UInt32 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325 ^ UInt64(b.count)
        var i = 0
        let n = b.count
        while i &+ 8 <= n {
            let w = UnsafeRawPointer(b.baseAddress! + i).loadUnaligned(as: UInt64.self)
            h = (h ^ w) &* 0x9e37_79b9_7f4a_7c15
            h ^= h >> 29
            i &+= 8
        }
        while i < n { h = (h ^ UInt64(b[i])) &* 0x100_0000_01b3; i &+= 1 }
        h ^= h >> 32
        return UInt32(truncatingIfNeeded: h &* 0x9e37_79b9_7f4a_7c15 >> 32)
    }

    func intern(_ b: UnsafeBufferPointer<UInt8>) -> StxName {
        let n = b.count
        if n == 0 { return .none }
        let mask = nameTable.count - 1
        var slot = Int(Self.hash(b)) & mask
        while true {
            let id = nameTable[slot]
            if id == 0 { break }
            let start = Int(nameEnds[Int(id) - 1]), end = Int(nameEnds[Int(id)])
            if end - start == n && nameBytes.withUnsafeBufferPointer({ p in
                var i = 0
                while i < n && p[start &+ i] == b[i] { i &+= 1 }
                return i == n
            }) { return StxName(id: id) }
            slot = (slot + 1) & mask
        }
        // 4 GB of distinct names can't be indexed; the reader's limits keep
        // inputs far below that.
        guard nameBytes.count + n < Int(UInt32.max) else { return .none }
        nameBytes.append(contentsOf: b)
        let id = UInt32(nameEnds.count)
        nameEnds.append(UInt32(nameBytes.count))
        nameTable[slot] = id
        if nameEnds.count * 2 > nameTable.count { growNames() }
        return StxName(id: id)
    }

    private func growNames() {
        nameTable = [UInt32](repeating: 0, count: nameTable.count * 2)
        let mask = nameTable.count - 1
        nameBytes.withUnsafeBufferPointer { p in
            for id in 1..<nameEnds.count {
                let start = Int(nameEnds[id - 1]), end = Int(nameEnds[id])
                var slot = Int(Self.hash(UnsafeBufferPointer(rebasing: p[start..<end]))) & mask
                while nameTable[slot] != 0 { slot = (slot + 1) & mask }
                nameTable[slot] = UInt32(id)
            }
        }
    }

    // MARK: types

    subscript(_ t: StxType) -> StxTypeNode { types[Int(t.id)] }

    func elems(_ t: StxType) -> ArraySlice<StxTypeElem> {
        let n = types[Int(t.id)]
        return elems[Int(n.start)..<Int(n.start) + Int(n.count)]
    }

    func elem(_ t: StxType, _ i: Int) -> StxTypeElem {
        let n = types[Int(t.id)]
        return i < Int(n.count) ? elems[Int(n.start) + i] : StxTypeElem(.none)
    }

    func internType(_ kind: StxTypeKind, flags: UInt8 = 0, name: StxName = .none,
                    _ children: ArraySlice<StxTypeElem> = []) -> StxType {
        var h = UInt64(kind.rawValue) | UInt64(flags) << 8 | UInt64(name.id) << 16
        h = (h ^ UInt64(children.count) << 48) &* 0x9e37_79b9_7f4a_7c15
        for e in children {
            h ^= h >> 31
            h = (h ^ UInt64(e.label.id) ^ UInt64(e.type.id) << 32) &* 0x9e37_79b9_7f4a_7c15
            h ^= h >> 31
            h = (h ^ UInt64(e.second.id) ^ UInt64(e.flags) << 32) &* 0xbf58_476d_1ce4_e5b9
        }
        let hash = UInt32(truncatingIfNeeded: h >> 32)
        let mask = typeTable.count - 1
        var slot = Int(hash) & mask
        while true {
            let id = typeTable[slot]
            if id == 0 { break }
            if typeHashes[Int(id)] == hash {
                let n = types[Int(id)]
                if n.kind == kind && n.flags == flags && n.name == name && Int(n.count) == children.count {
                    var same = true, i = Int(n.start)
                    for e in children { if elems[i] != e { same = false; break }; i += 1 }
                    if same { return StxType(id: id) }
                }
            }
            slot = (slot + 1) & mask
        }
        let id = UInt32(types.count)
        types.append(StxTypeNode(kind: kind, flags: flags, name: name, start: UInt32(elems.count),
                                 count: UInt32(children.count)))
        elems.append(contentsOf: children)
        typeHashes.append(hash)
        textRanges.append(0)
        typeTable[slot] = id
        if types.count * 2 > typeTable.count {
            typeTable = [UInt32](repeating: 0, count: typeTable.count * 2)
            let mask = typeTable.count - 1
            for i in 1..<types.count {
                var slot = Int(typeHashes[i]) & mask
                while typeTable[slot] != 0 { slot = (slot + 1) & mask }
                typeTable[slot] = UInt32(i)
            }
        }
        return StxType(id: id)
    }

    // MARK: declaration references

    /// `#Optional.some!enumelt` without the `#`: the path's components, then
    /// the suffixes. Suffixes have flag `bang` or `dot`; the path's do not.
    func elems(_ d: StxDeclRef) -> ArraySlice<StxTypeElem> { elems(StxType(id: d.id)) }

    /// The path's components: `Optional`, `some`.
    func path(_ d: StxDeclRef) -> [StxName] {
        var out: [StxName] = []
        for e in elems(d) {
            if e.flags & (StxElemFlags.bang | StxElemFlags.dot) != 0 { break }
            out.append(e.label)
        }
        return out
    }

    /// The suffixes: `enumelt`; `getter`, `foreign`.
    func suffixes(_ d: StxDeclRef) -> [StxName] {
        var out: [StxName] = []
        for e in elems(d) where e.flags & (StxElemFlags.bang | StxElemFlags.dot) != 0 { out.append(e.label) }
        return out
    }
}

/// Words the library compares against, interned first so their ids are constants.
struct StxWords {
    static let all: [StaticString] = [
        "Type", "Protocol", "any", "some", "inout", "repeat", "each", "__owned", "__shared", "borrowing",
        "consuming", "isolated", "sending", "nonisolated", "_const", "Pack", "async", "throws", "rethrows",
        "yields", "where", "let", "var", "for", "of", "substituted", "opened", "convention", "undef",
        "owned", "guaranteed", "unowned", "none", "tail_elems", "noImplicitCopy", "_lexical", "_eagerMove",
        "closureCapture", "reborrow", "pointer_escape", "inferredImmutable", "to", "in", "loc", "scope",
        "name", "argno", "type", "expr", "transform", "default", "case", "Builtin", "_",
        "witness_method",
        "parameters", "results", "external", "stored_property", "gettable_property", "settable_property",
        "tuple_element", "pack_element", "in_constant",
    ]
    let typeWord = StxName(id: 1), protocolWord = StxName(id: 2), any = StxName(id: 3), some = StxName(id: 4)
    let `inout` = StxName(id: 5), `repeat` = StxName(id: 6), each = StxName(id: 7)
    let __owned = StxName(id: 8), __shared = StxName(id: 9), borrowing = StxName(id: 10)
    let consuming = StxName(id: 11), isolated = StxName(id: 12), sending = StxName(id: 13)
    let nonisolated = StxName(id: 14), _const = StxName(id: 15), Pack = StxName(id: 16)
    let async = StxName(id: 17), `throws` = StxName(id: 18), `rethrows` = StxName(id: 19)
    let yields = StxName(id: 20), `where` = StxName(id: 21), `let` = StxName(id: 22), `var` = StxName(id: 23)
    let `for` = StxName(id: 24), of = StxName(id: 25), substituted = StxName(id: 26), opened = StxName(id: 27)
    let convention = StxName(id: 28), undef = StxName(id: 29)
    let owned = StxName(id: 30), guaranteed = StxName(id: 31), unowned = StxName(id: 32), none = StxName(id: 33)
    let tail_elems = StxName(id: 34)
    let noImplicitCopy = StxName(id: 35), _lexical = StxName(id: 36), _eagerMove = StxName(id: 37)
    let closureCapture = StxName(id: 38), reborrow = StxName(id: 39), pointer_escape = StxName(id: 40)
    let inferredImmutable = StxName(id: 41), to = StxName(id: 42), `in` = StxName(id: 43)
    let loc = StxName(id: 44), scope = StxName(id: 45), name = StxName(id: 46), argno = StxName(id: 47)
    let type = StxName(id: 48), expr = StxName(id: 49), transform = StxName(id: 50)
    let `default` = StxName(id: 51), `case` = StxName(id: 52), Builtin = StxName(id: 53)
    let underscore = StxName(id: 54), witness_method = StxName(id: 55)
    let parameters = StxName(id: 56), results = StxName(id: 57), external = StxName(id: 58)
    let stored_property = StxName(id: 59), gettable_property = StxName(id: 60), settable_property = StxName(id: 61)
    let tuple_element = StxName(id: 62), pack_element = StxName(id: 63)
    let in_constant = StxName(id: 64)
}
