// Interned types for the declaration checker (swl_sema.swift has the overview).
//
// A type is a 32-bit index into one table, so equality is integer equality and a
// decl can keep as many as it likes. Types are canonical: no sugar is kept
// (`[Int]` and `Array<Int>`, a typealias and what it stands for, are one type).
// A generic parameter is its depth and index; an associated type of one is a
// `member` whose declaration is the one that introduced the name (its anchor).
// There are no archetypes: inside a generic declaration its parameters are used
// as they are, and what is known about them comes from its signature
// (swl_sema_generics.swift), whose `reduce` picks one spelling of equal types.

public struct SwlType: Hashable {
    let id: Int32
    /// Stands for anything that couldn't be worked out; one was already reported.
    static let error = SwlType(id: 0)
    /// `()`
    static let void = SwlType(id: 1)
    static let none = SwlType(id: -1)
    var isError: Bool { id == 0 }
    var isNone: Bool { id < 0 }
}

/// An interned name. 0 is the empty name, which `_` as an argument label also is.
public struct SwlName: Hashable {
    let id: Int32
    static let empty = SwlName(id: 0)
    var isEmpty: Bool { id == 0 }
}

/// What the operands (`SwlTypes.operands`) of each kind are.
public enum SwlTypeKind: UInt8 {
    /// No operands.
    case error
    /// (type, label)*
    case tuple
    /// `a`: the declaration. Generic arguments, outermost context first.
    case nominal
    /// `a`: SwlBuiltinType. Two numbers: a width or count, and an element type.
    case builtin
    /// `a`: depth << 16 | index << 2 | 0 for a type, 1 for a pack, 2 for an integer.
    case param
    /// `a`: the associated type. Its base.
    case member
    /// `a`: the name, before the associated type is known. Its base.
    case nameMember
    /// `a`: SwlFunctionFlags. Result, thrown type or -1, then (type, flags, label)*.
    case function
    /// `a`: SwlExistentialFlags. Superclass or -1, number of protocols, the
    /// protocols (declarations, in canonical order), then (member of Self, type)*.
    case existential
    /// The instance type. `P.Protocol` is the metatype of `any P`.
    case metatype
    /// `any P.Type`: the existential.
    case existentialMetatype
    /// `a`: SwlReferenceKind. The type.
    case reference
    /// An integer generic argument. Low and high half.
    case integer
    /// `repeat P`: the pattern, and a parameter pack that gives the length.
    case packExpansion
    /// Pack{...}
    case pack
    /// `some P`: `a` is the declaration it belongs to. Which one, then the
    /// generic arguments.
    case opaque
    /// The type of the value in an existential while an expression has it open. `a`: a
    /// number, another for each place that opens one. The existential.
    case opened
    /// `Self` in a class. The class type.
    case dynamicSelf
    /// `inout T` as an accessor's yield; SH8's lvalues.
    case lvalue
    /// SH8's solver: `a` numbers it.
    case variable
    /// `a`: the module.
    case module
}

public enum SwlBuiltinType: Int32 {
    case int, word, intLiteral, fpIEEE, rawPointer, nativeObject, bridgeObject, unsafeValueBuffer
    case vector, fixedArray, rawUnsafeContinuation, executor, job, defaultActorStorage, packIndex, borrow
    case silToken, implicitActor, nonDefaultDistributedActorStorage
}

public enum SwlReferenceKind: Int32 { case weak, unowned, unmanaged }

public struct SwlFunctionFlags: OptionSet {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    static let throwing = SwlFunctionFlags(rawValue: 1)
    static let async = SwlFunctionFlags(rawValue: 2)
    static let escaping = SwlFunctionFlags(rawValue: 4)
    static let sendable = SwlFunctionFlags(rawValue: 8)
    static let thin = SwlFunctionFlags(rawValue: 16)
    static let conventionC = SwlFunctionFlags(rawValue: 32)
    static let sendingResult = SwlFunctionFlags(rawValue: 64)
    static let isolatedAny = SwlFunctionFlags(rawValue: 128)
}

public struct SwlParamFlags: OptionSet, Hashable {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    static let `inout` = SwlParamFlags(rawValue: 1)
    /// `consuming` and `__owned`.
    static let owned = SwlParamFlags(rawValue: 2)
    /// `borrowing` and `__shared`.
    static let shared = SwlParamFlags(rawValue: 4)
    static let variadic = SwlParamFlags(rawValue: 8)
    static let autoclosure = SwlParamFlags(rawValue: 16)
    static let sending = SwlParamFlags(rawValue: 32)
    static let isolated = SwlParamFlags(rawValue: 64)
    /// What was written, where the type is the same: `consuming` or `borrowing`,
    /// not the underscored spelling, which doesn't stop implicit copies.
    static let noImplicitCopy = SwlParamFlags(rawValue: 128)
    static let nonEphemeral = SwlParamFlags(rawValue: 256)
    static let addressable = SwlParamFlags(rawValue: 512)
    static let const = SwlParamFlags(rawValue: 1024)
    /// `T!`
    static let unwrapped = SwlParamFlags(rawValue: 2048)
    /// The part that is in a function's type.
    static let typeMask: Int32 = 127
    /// `(borrowing T) -> U` is another type than `(T) -> U`, though it is written and mangled
    /// the same: in a type, `noImplicitCopy` alone says so.
    var inType: SwlParamFlags {
        let kept = SwlParamFlags(rawValue: rawValue & SwlParamFlags.typeMask)
        return contains(.noImplicitCopy) && !contains(.owned) ? kept.subtracting(.shared).union(.noImplicitCopy) : kept
    }
    /// For overrides, whose function types may differ in that.
    var written: SwlParamFlags { subtracting(.noImplicitCopy) }
}

public struct SwlExistentialFlags: OptionSet {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    static let anyObject = SwlExistentialFlags(rawValue: 1)
    static let noncopyable = SwlExistentialFlags(rawValue: 2)
    static let nonescapable = SwlExistentialFlags(rawValue: 4)
    static let nondeinitable = SwlExistentialFlags(rawValue: 8)
}

/// One parameter of a function type.
public struct SwlParam {
    var type: SwlType
    var flags: SwlParamFlags = []
    var label = SwlName.empty
}

struct SwlTypeFlags: OptionSet {
    let rawValue: UInt8
    static let hasParam = SwlTypeFlags(rawValue: 1)
    static let hasError = SwlTypeFlags(rawValue: 2)
    static let hasNameMember = SwlTypeFlags(rawValue: 4)
    static let hasVariable = SwlTypeFlags(rawValue: 8)
    static let hasMember = SwlTypeFlags(rawValue: 16)
    static let hasDynamicSelf = SwlTypeFlags(rawValue: 32)
    static let hasPack = SwlTypeFlags(rawValue: 64)
    static let hasLValue = SwlTypeFlags(rawValue: 128)
}

/// What is known of some types while one is walked through. A few are found faster in a
/// list than in a table.
struct SwlTypeMemo {
    private var list: [(key: SwlType, value: SwlType)] = [], table: [SwlType: SwlType] = [:]
    subscript(_ t: SwlType) -> SwlType? {
        get { table.isEmpty ? list.first { $0.key == t }?.value : table[t] }
        set {
            guard let newValue else { return }
            if table.isEmpty, list.count < 16 { list.append((t, newValue)); return }
            if table.isEmpty { for (k, v) in list { table[k] = v } }
            table[t] = newValue
        }
    }
}

/// Every name and type of a program.
public final class SwlTypes {
    struct Node {
        var kind: SwlTypeKind
        var flags: SwlTypeFlags
        /// Height of the type, which bounds every recursion over one.
        var depth: UInt8
        var a: Int32
        var first: Int32
        var count: Int32
        /// Types in it, counting one that is there twice twice: `(T, T)` of `(U, U)` of ...
        var size: Int32
    }
    private(set) var nodes: [Node] = []
    private(set) var operands: [Int32] = []
    private(set) var variableLists: [Int32] = []
    private var variableTypes: [SwlType] = []
    private var variableRanges: [(first: Int32, count: Int32)] = []
    private var table: [Int32]
    private var names: [String] = [""]
    private var nameIDs: [String: Int32] = ["": 0]
    /// A type taller than this is an error: nothing real comes close.
    static let maxDepth = 120
    static let maxSize = 1 << 16
    /// Less in a test that wants every type to be too large somewhere.
    var sizeLimit = maxSize
    /// Set when a type went over `maxDepth` or `maxSize`, and cleared by whoever reports it.
    var overflowed = false
    /// `Never` and `any Error`, once the stdlib's declarations are known: a function
    /// that throws(Never) doesn't throw, and `throws(any Error)` is `throws`.
    var never = SwlType.none
    var anyError = SwlType.none

    init() {
        table = [Int32](repeating: -1, count: 1 << 14)
        _ = make(.error, flags: .hasError)
        _ = make(.tuple)
    }

    var count: Int { nodes.count }

    // MARK: Names

    func name(_ text: String) -> SwlName {
        if let id = nameIDs[text] { return SwlName(id: id) }
        let id = Int32(names.count)
        names.append(text)
        nameIDs[text] = id
        return SwlName(id: id)
    }
    /// A name that no identifier has, whatever its text is.
    func special(_ text: String) -> SwlName {
        names.append(text)
        return SwlName(id: Int32(names.count - 1))
    }
    func text(_ name: SwlName) -> String { names[Int(name.id)] }

    // MARK: Making types

    /// Which operands of a kind are types: the others are numbers, labels or decls.
    @inline(__always)
    private func isTypeOperand(_ kind: SwlTypeKind, _ index: Int, _ protocols: Int, _ a: Int32) -> Bool {
        switch kind {
        case .error, .param, .integer, .variable, .module: return false
        case .builtin: return index == 1 || a == SwlBuiltinType.fixedArray.rawValue
        case .tuple: return index % 2 == 0
        case .function: return index < 2 || (index - 2) % 3 == 0
        case .existential: return index == 0 || index >= 2 + protocols
        case .opaque: return index > 0
        case .nominal, .member, .nameMember, .metatype, .existentialMetatype, .reference, .packExpansion, .pack,
             .dynamicSelf, .lvalue, .opened: return true
        }
    }

    func make(_ kind: SwlTypeKind, _ a: Int32 = 0, _ ops: [Int32] = [], flags extra: SwlTypeFlags = []) -> SwlType {
        if kind == .function, ops[1] >= 0, ops[1] == never.id || ops[1] == anyError.id {
            var ops = ops
            let throwing = SwlFunctionFlags.throwing.rawValue
            let a = ops[1] == never.id ? a & ~throwing : a | throwing
            ops[1] = -1
            return make(kind, a, ops, flags: extra)
        }
        var hash = UInt64(kind.rawValue) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(UInt32(bitPattern: a))
        for op in ops { hash = (hash ^ UInt64(UInt32(bitPattern: op))) &* 0x0000_0100_0000_01B3; hash ^= hash >> 29 }
        hash = (hash ^ (hash >> 32)) &* 0xD6E8_FEB8_6659_FD93
        hash ^= hash >> 32
        var slot = Int(truncatingIfNeeded: hash) & (table.count - 1)
        while table[slot] >= 0 {
            let id = Int(table[slot])
            let node = nodes[id]
            if node.kind == kind, node.a == a, Int(node.count) == ops.count {
                var same = true
                for i in 0..<ops.count where operands[Int(node.first) + i] != ops[i] { same = false; break }
                if same { return SwlType(id: Int32(id)) }
            }
            slot = (slot + 1) & (table.count - 1)
        }
        var flags = extra
        var depth = 0, size = 1
        let protocols = kind == .existential ? Int(ops[1]) : 0
        for (i, op) in ops.enumerated() where op >= 0 && isTypeOperand(kind, i, protocols, a) {
            // The members of Self in an existential don't make it generic.
            if kind == .existential, i >= 2 + protocols, (i - 2 - protocols) % 2 == 0 { continue }
            let node = nodes[Int(op)]
            flags.formUnion(node.flags)
            depth = max(depth, Int(node.depth))
            size += Int(node.size)
        }
        switch kind {
        case .param: flags.insert(.hasParam)
        case .member: flags.insert(.hasMember)
        case .nameMember: flags.insert(.hasNameMember)
        case .variable: flags.insert(.hasVariable)
        case .dynamicSelf: flags.insert(.hasDynamicSelf)
        case .pack, .packExpansion: flags.insert(.hasPack)
        case .lvalue where a == 0: flags.insert(.hasLValue)
        default: break
        }
        if depth >= SwlTypes.maxDepth || size > sizeLimit || nodes.count >= 1 << 30 { overflowed = true; return .error }
        let id = Int32(nodes.count)
        nodes.append(Node(kind: kind, flags: flags, depth: UInt8(depth + 1), a: a, first: Int32(operands.count), count: Int32(ops.count), size: Int32(size)))
        operands.append(contentsOf: ops)
        table[slot] = id
        if nodes.count * 2 > table.count { grow() }
        return SwlType(id: id)
    }

    private func grow() {
        let old = table
        table = [Int32](repeating: -1, count: old.count * 2)
        for id in old where id >= 0 {
            let node = nodes[Int(id)]
            var hash = UInt64(node.kind.rawValue) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(UInt32(bitPattern: node.a))
            for i in 0..<Int(node.count) {
                hash = (hash ^ UInt64(UInt32(bitPattern: operands[Int(node.first) + i]))) &* 0x0000_0100_0000_01B3
                hash ^= hash >> 29
            }
            hash = (hash ^ (hash >> 32)) &* 0xD6E8_FEB8_6659_FD93
            hash ^= hash >> 32
            var slot = Int(truncatingIfNeeded: hash) & (table.count - 1)
            while table[slot] >= 0 { slot = (slot + 1) & (table.count - 1) }
            table[slot] = id
        }
    }

    // MARK: Reading types

    /// `none` is as good as an error.
    @inline(__always) func kind(_ t: SwlType) -> SwlTypeKind { t.id < 0 ? .error : nodes[Int(t.id)].kind }
    @inline(__always) func flags(_ t: SwlType) -> SwlTypeFlags { t.id < 0 ? .hasError : nodes[Int(t.id)].flags }
    @inline(__always) func payload(_ t: SwlType) -> Int32 { t.id < 0 ? 0 : nodes[Int(t.id)].a }
    @inline(__always) func operandCount(_ t: SwlType) -> Int { t.id < 0 ? 0 : Int(nodes[Int(t.id)].count) }
    /// None (-1) if there is none: a type can be an error where a function or tuple was meant.
    @inline(__always) func operand(_ t: SwlType, _ i: Int) -> Int32 {
        if t.id < 0 { return -1 }
        let node = nodes[Int(t.id)]
        return i < Int(node.count) ? operands[Int(node.first) + i] : -1
    }
    func allOperands(_ t: SwlType) -> [Int32] {
        if t.id < 0 { return [] }
        let node = nodes[Int(t.id)]
        return Array(operands[Int(node.first)..<Int(node.first + node.count)])
    }
    /// `Array` without its argument has none: an error, not what is stored after it.
    func typeOperand(_ t: SwlType, _ i: Int) -> SwlType {
        if t.id < 0 { return .error }
        let node = nodes[Int(t.id)]
        return i < Int(node.count) ? SwlType(id: operands[Int(node.first) + i]) : .error
    }

    func param(_ depth: Int, _ index: Int, _ modifiers: SwlModifiers = []) -> SwlType {
        make(.param, Int32(depth << 16 | index << 2 | (modifiers.contains(.pack) ? 1 : modifiers.contains(.value) ? 2 : 0)))
    }
    func isInteger(param type: SwlType) -> Bool { kind(type) == .param && payload(type) & 3 == 2 }
    func isPack(_ param: SwlType) -> Bool { kind(param) == .param && payload(param) & 3 == 1 }
    func tupleOrPackElements(_ t: SwlType) -> [SwlType] {
        kind(t) == .tuple ? tupleElements(t).map(\.type) : allOperands(t).map { SwlType(id: $0) }
    }
    func nominal(_ decl: SwlDecl, _ args: [SwlType] = []) -> SwlType { make(.nominal, decl.id, args.map(\.id)) }
    func member(_ base: SwlType, _ assoc: SwlDecl) -> SwlType {
        base.isError ? .error : make(.member, assoc.id, [base.id])
    }
    func nameMember(_ base: SwlType, _ name: SwlName) -> SwlType {
        base.isError ? .error : make(.nameMember, name.id, [base.id])
    }
    func metatype(_ t: SwlType) -> SwlType { t.isError ? .error : make(.metatype, 0, [t.id]) }
    func reference(_ kind: SwlReferenceKind, _ t: SwlType) -> SwlType { t.isError ? .error : make(.reference, kind.rawValue, [t.id]) }
    func integer(_ value: Int) -> SwlType {
        make(.integer, 0, [Int32(truncatingIfNeeded: value), Int32(truncatingIfNeeded: value >> 32)])
    }
    func integerValue(_ t: SwlType) -> Int {
        Int(UInt32(bitPattern: operand(t, 0))) | Int(operand(t, 1)) << 32
    }
    func builtin(_ kind: SwlBuiltinType, _ width: Int = 0, _ element: SwlType = .none) -> SwlType {
        make(.builtin, kind.rawValue, [Int32(truncatingIfNeeded: width), element.id])
    }

    /// A tuple of one unlabelled element is that element.
    func tuple(_ elements: [(type: SwlType, label: SwlName)]) -> SwlType {
        if elements.count == 1, kind(elements[0].type) != .packExpansion { return elements[0].type }
        var ops: [Int32] = []
        for e in elements { ops.append(e.type.id); ops.append(e.label.id) }
        return make(.tuple, 0, ops)
    }
    func tupleElements(_ t: SwlType) -> [(type: SwlType, label: SwlName)] {
        (0..<operandCount(t) / 2).map { (typeOperand(t, $0 * 2), SwlName(id: operand(t, $0 * 2 + 1))) }
    }

    func function(_ params: [SwlParam], _ result: SwlType, throwing: SwlType = .none, _ flags: SwlFunctionFlags = []) -> SwlType {
        var ops: [Int32] = [result.id, throwing.id]
        for p in params { ops.append(p.type.id); ops.append(p.flags.inType.rawValue); ops.append(p.label.id) }
        return make(.function, flags.rawValue, ops)
    }
    func functionParams(_ t: SwlType) -> [SwlParam] {
        (0..<(operandCount(t) - 2) / 3).map {
            SwlParam(type: typeOperand(t, 2 + $0 * 3), flags: SwlParamFlags(rawValue: operand(t, 3 + $0 * 3)), label: SwlName(id: operand(t, 4 + $0 * 3)))
        }
    }

    func existential(_ protocols: [SwlDecl], superclass: SwlType = .none, _ flags: SwlExistentialFlags = [],
                     members: [(member: SwlType, type: SwlType)] = []) -> SwlType {
        var ops: [Int32] = [superclass.id, Int32(protocols.count)]
        for p in protocols { ops.append(p.id) }
        for m in members { ops.append(m.member.id); ops.append(m.type.id) }
        return make(.existential, flags.rawValue, ops)
    }
    func existentialProtocols(_ t: SwlType) -> [Int32] { (0..<max(0, Int(operand(t, 1)))).map { operand(t, 2 + $0) } }
    func existentialMembers(_ t: SwlType) -> [(member: SwlType, type: SwlType)] {
        let start = 2 + Int(operand(t, 1))
        return stride(from: start, to: operandCount(t), by: 2).map { (typeOperand(t, $0), typeOperand(t, $0 + 1)) }
    }

    // MARK: Walking types

    /// A type parameter: a generic parameter or an associated type of one.
    /// What is in an existential, or in one of metatypes, that is opened at a place.
    func opened(_ t: SwlType, _ number: Int32) -> SwlType {
        kind(t) == .existentialMetatype ? metatype(make(.opened, number, [typeOperand(t, 0).id])) : make(.opened, number, [t.id])
    }
    func hasOpened(_ t: SwlType) -> Bool { contains(t) { self.kind($0) == .opened } }
    /// The type outside of where it is open; an error if there is none.
    func closed(_ t: SwlType) -> SwlType {
        if !hasOpened(t) { return t }
        return transform(t) { v in
            switch self.kind(v) {
            case .opened: return self.typeOperand(v, 0)
            case .metatype:
                let inner = self.typeOperand(v, 0)
                return self.kind(inner) == .opened ? self.make(.existentialMetatype, 0, [self.typeOperand(inner, 0).id]) : nil
            case .member: return self.hasOpened(v) ? .error : nil
            default: return nil
            }
        }
    }
    /// An integer, or a parameter that stands for one.
    func isValue(_ t: SwlType) -> Bool { kind(t) == .integer || kind(t) == .param && payload(t) & 3 == 2 }
    func isTypeParameter(_ t: SwlType) -> Bool {
        var t = t
        while true {
            switch kind(t) {
            case .param: return true
            case .member, .nameMember: t = typeOperand(t, 0)
            default: return false
            }
        }
    }
    func rootParam(_ t: SwlType) -> SwlType {
        var t = t
        while kind(t) == .member || kind(t) == .nameMember { t = typeOperand(t, 0) }
        return t
    }

    /// The same type with its type operands replaced.
    func mapOperands(_ t: SwlType, _ f: (SwlType) -> SwlType) -> SwlType {
        let node = nodes[Int(t.id)]
        let count = Int(node.count)
        if count == 0 { return t }
        let protocols = node.kind == .existential ? Int(operands[Int(node.first) + 1]) : 0
        var ops = allOperands(t)
        var changed = false, failed = false
        for i in 0..<count where ops[i] >= 0 && isTypeOperand(node.kind, i, protocols, node.a) {
            if node.kind == .existential, i >= 2 + protocols, (i - 2 - protocols) % 2 == 0 { continue }
            var new = f(SwlType(id: ops[i]))
            // The parameter of a closure turned out to be `inout`, which its flags say.
            if node.kind == .function, i >= 2, kind(new) == .lvalue, payload(new) == 1 {
                new = typeOperand(new, 0)
                ops[i + 1] |= SwlParamFlags.inout.rawValue
            }
            if new.id != ops[i] { ops[i] = new.id; changed = true }
            if new.isError { failed = true }
        }
        if !changed { return t }
        if failed, node.kind != .tuple, node.kind != .function { return .error }
        return make(node.kind, node.a, ops)
    }

    /// Type operands, in order.
    func forEachOperand(_ t: SwlType, _ f: (SwlType) -> Void) {
        if t.id < 0 { return }
        let node = nodes[Int(t.id)]
        let protocols = node.kind == .existential ? Int(operands[Int(node.first) + 1]) : 0
        for i in 0..<Int(node.count) where isTypeOperand(node.kind, i, protocols, node.a) {
            if node.kind == .existential, i >= 2 + protocols, (i - 2 - protocols) % 2 == 0 { continue }
            let op = operands[Int(node.first) + i]
            if op >= 0 { f(SwlType(id: op)) }
        }
    }

    /// A variable of the solver, by its number.
    func variable(_ i: Int) -> SwlType {
        if i < variableTypes.count { return variableTypes[i] }
        let type = make(.variable, Int32(i))
        if i == variableTypes.count { variableTypes.append(type) }
        return type
    }
    /// The variables that a type is written with, each once, as places in `variableLists`;
    /// nil if there are many. Worked out once for each type.
    func variables(of t: SwlType) -> Range<Int>? {
        let id = Int(t.id)
        while variableRanges.count <= id { variableRanges.append((-1, 0)) }
        let known = variableRanges[id]
        if known.first >= 0 { return Int(known.first)..<Int(known.first + known.count) }
        if known.first == -2 { return nil }
        let first = variableLists.count
        var seen: [Int32] = [], stack = [t]
        while let next = stack.popLast() {
            if !self.flags(next).contains(.hasVariable) || seen.contains(next.id) { continue }
            seen.append(next.id)
            if seen.count > 64 {
                variableLists.removeSubrange(first...)
                variableRanges[id] = (-2, 0)
                return nil
            }
            if kind(next) == .variable { variableLists.append(payload(next)) } else { forEachOperand(next) { stack.append($0) } }
        }
        variableRanges[id] = (Int32(first), Int32(variableLists.count - first))
        return first..<variableLists.count
    }

    /// Replaces types from the outside in: where `f` answers, its answer is not
    /// looked into. Each distinct type is visited once.
    func transform(_ t: SwlType, only flags: SwlTypeFlags = SwlTypeFlags(rawValue: 255), _ f: (SwlType) -> SwlType?) -> SwlType {
        // Not itself remembered: most types are no deeper than this.
        if flags.rawValue != 255 && self.flags(t).isDisjoint(with: flags) { return t }
        if let new = f(t) { return new }
        if t.id < 0 { return t }
        var memo = SwlTypeMemo()
        return mapOperands(t) { transform($0, flags, &memo, f) }
    }
    private func transform(_ t: SwlType, _ flags: SwlTypeFlags, _ memo: inout SwlTypeMemo, _ f: (SwlType) -> SwlType?) -> SwlType {
        if self.flags(t).isDisjoint(with: flags) && flags.rawValue != 255 { return t }
        if let known = memo[t] { return known }
        let result: SwlType
        if t.id < 0 || nodes[Int(t.id)].count == 0 { return f(t) ?? t }
        if let new = f(t) {
            result = new
        } else {
            result = mapOperands(t) { transform($0, flags, &memo, f) }
        }
        memo[t] = result
        return result
    }

    func contains(_ t: SwlType, _ test: (SwlType) -> Bool) -> Bool {
        if t.id < 0 || nodes[Int(t.id)].count == 0 { return test(t) }
        var seen = SwlTypeMemo()
        var stack = [t]
        while let next = stack.popLast() {
            if nodes[Int(next.id)].count == 0 { if test(next) { return true }; continue }
            if seen[next] != nil { continue }
            seen[next] = next
            if test(next) { return true }
            forEachOperand(next) { stack.append($0) }
        }
        return false
    }
}
