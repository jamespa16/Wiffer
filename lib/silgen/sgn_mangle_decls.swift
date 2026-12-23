// Mangling declarations and the checker's types: which symbol each function, accessor,
// global, closure and witness table gets.
//
// Ported from Swift's lib/AST/ASTMangler.cpp (Apache License 2.0 with Runtime Library
// Exception; swift.org), function by function: `context` is appendContext, `signature`
// is appendGenericSignature, and so on. Left out: Objective-C, macros, property
// wrappers, `@abi`, and what is only for the debugger.

/// What mangling needs to know about a program's declarations, kept between names.
final class SgnNames {
    unowned(unsafe) let sema: SwlSema
    private var files: [Int32: [UInt8]] = [:]
    /// The number that tells local declarations of one name apart, and closures; set
    /// when a function's body has been checked (sgn_discriminators.swift).
    var localIndex: [Int32: Int] = [:]
    /// The closure or `defer` that a local declaration is in.
    var localContext: [Int32: SgnContext] = [:]
    let standardModule: Int32
    let copyable: SwlDecl?, escapable: SwlDecl?

    init(_ sema: SwlSema) {
        self.sema = sema
        standardModule = sema.module(named: sema.types.name("Swift"))?.id ?? -1
        copyable = sema.known("Copyable")
        escapable = sema.known("Escapable")
    }

    /// `_` and 32 digits: what private names of a file are followed by.
    func discriminator(ofFile file: Int32, _ module: SwlDecl) -> [UInt8] {
        if let known = files[file] { return known }
        var path = Array(sema.front.files[Int(file)].path.utf8)
        if let slash = path.lastIndex(of: UInt8(ascii: "/")) { path.removeSubrange(...slash) }
        var out = [UInt8(ascii: "_")]
        for byte in sgnMD5(Array(sema.types.text(module.name).utf8) + path) {
            for d in [byte >> 4, byte & 15] { out.append(d < 10 ? 48 + d : 55 + d) }
        }
        files[file] = out
        return out
    }

    /// Private or fileprivate, in something that is neither and not local.
    func isOutermostPrivate(_ decl: SwlDecl) -> Bool {
        guard sema.access(of: decl) <= .fileprivate else { return false }
        var at = decl
        while let parent = at.parent, parent.kind != .module {
            guard parent.kind == .extension || parent.kind.isNominal else { return false }
            guard let nominal = parent.selfNominal else { return true }
            if sema.access(of: nominal) <= .fileprivate { return false }
            at = nominal
        }
        return true
    }

    /// Bit 1: `Copyable`, 2: `Escapable`; what `@_preInverseGenerics(except:)` leaves.
    func inverses(allowedIn decl: SwlDecl) -> UInt8 {
        var decl = decl
        while true {
            if decl.kind == .accessor, let storage = decl.storage { decl = storage }
            if let a = decl.attributes.first(where: { sema.types.text($0.name) == "_preInverseGenerics" }) {
                let text = a.syntax.trimmedDescription
                var allowed: UInt8 = 0
                if sgnContains(text, "~Copyable") { allowed |= 1 }
                if sgnContains(text, "~Escapable") { allowed |= 2 }
                return allowed
            }
            return 255
        }
    }

    private static let standardStructs: [(StaticString, StaticString)] = [
        ("AutoreleasingUnsafeMutablePointer", "A"), ("Array", "a"), ("Bool", "b"), ("Dictionary", "D"), ("Double", "d"),
        ("Float", "f"), ("Set", "h"), ("DefaultIndices", "I"), ("Int", "i"), ("Character", "J"), ("ClosedRange", "N"),
        ("Range", "n"), ("ObjectIdentifier", "O"), ("UnsafePointer", "P"), ("UnsafeMutablePointer", "p"),
        ("UnsafeBufferPointer", "R"), ("UnsafeMutableBufferPointer", "r"), ("String", "S"), ("Substring", "s"),
        ("UInt", "u"), ("UnsafeRawPointer", "V"), ("UnsafeMutableRawPointer", "v"), ("UnsafeRawBufferPointer", "W"),
        ("UnsafeMutableRawBufferPointer", "w"), ("Optional", "q"),
        ("BinaryFloatingPoint", "B"), ("Encodable", "E"), ("Decodable", "e"), ("FloatingPoint", "F"),
        ("RandomNumberGenerator", "G"), ("Hashable", "H"), ("Numeric", "j"), ("BidirectionalCollection", "K"),
        ("RandomAccessCollection", "k"), ("Comparable", "L"), ("Collection", "l"), ("MutableCollection", "M"),
        ("RangeReplaceableCollection", "m"), ("Equatable", "Q"), ("Sequence", "T"), ("IteratorProtocol", "t"),
        ("UnsignedInteger", "U"), ("RangeExpression", "X"), ("Strideable", "x"), ("RawRepresentable", "Y"),
        ("StringProtocol", "y"), ("SignedInteger", "Z"), ("BinaryInteger", "z"),
    ]
    private lazy var standardLetters: [Int32: [UInt8]] = {
        var out: [Int32: [UInt8]] = [:]
        for (name, letter) in SgnNames.standardStructs {
            guard let decl = sema.known(name.withUTF8Buffer { String(decoding: $0, as: UTF8.self) }), decl.parent?.id == standardModule else { continue }
            out[decl.id] = letter.withUTF8Buffer { Array($0) }
        }
        return out
    }()
    func standardLetter(_ decl: SwlDecl) -> [UInt8]? { standardLetters[decl.id] }

    /// A signature's requirements without those for `Copyable` and `Escapable` on
    /// parameters, and the parameters that lack one: (which, bit).
    func split(_ sig: SwlSignature) -> (requirements: [SwlRequirement], missing: [(subject: SwlType, bit: Int)]) {
        var missing: [(subject: SwlType, bit: Int)] = []
        for p in sig.params where !sema.types.isInteger(param: p) {
            let known = sig.properties(of: p)
            if !known.superclass.isNone || !known.concrete.isNone { continue }
            if let copyable, !sig.conforms(p, to: copyable) { missing.append((p, 0)) }
            if let escapable, !sig.conforms(p, to: escapable) { missing.append((p, 1)) }
        }
        let kept = sig.requirements.filter {
            !($0.kind == .conformance && sema.types.kind($0.subject) == .param && sema.isInvertible($0.proto!))
        }
        return (kept, missing)
    }

    /// The generic signature that mangling uses: none without parameters.
    func signature(of decl: SwlDecl?) -> SwlSignature? {
        guard let decl, decl.kind != .module, let sig = sema.signature(of: decl), !sig.params.isEmpty else { return nil }
        return sig
    }

    /// Whether more than one protocol could be meant by an associated type of this one.
    func isAmbiguous(_ base: SwlType, _ sig: SwlSignature?) -> Bool {
        guard let sig else { return true }
        guard sema.types.isTypeParameter(base), sema.types.isTypeParameter(sig.reduce(base)) else { return true }
        let all = sig.protocols(of: base).filter { !isMarker($0) }
        var count = 0
        for p in all where !all.contains(where: { $0 !== p && sema.inherits($0, from: p) }) { count += 1 }
        return count > 1
    }
    private var markers: [Int32: Bool] = [:]
    func isMarker(_ proto: SwlDecl) -> Bool {
        if let known = markers[proto.id] { return known }
        let answer = proto.attributes.contains { sema.types.text($0.name) == "_marker" }
        markers[proto.id] = answer
        return answer
    }
}

func sgnContains(_ text: String, _ part: String) -> Bool {
    let a = Array(text.utf8), b = Array(part.utf8)
    if b.count > a.count { return false }
    for i in 0...(a.count - b.count) where a[i..<i + b.count] == b[...] { return true }
    return false
}

/// What was mangled of the generic parameters while going out through the contexts of one
/// entity, so that a missing `Copyable` is said once.
struct SgnMangleBase {
    var signature: SwlSignature?
    var isInnermostType = true
    var isExtension = false
    var depth: Int?
    var suppressed: Int?

    init() {}
    init(_ decl: SwlDecl, _ names: SgnNames) {
        switch decl.kind {
        case .variable, .subscript, .initializer, .deinitializer, .function, .accessor, .enum, .struct, .class, .enumElement:
            signature = names.signature(of: decl)
            if decl.parent?.kind == .protocol { depth = 0 }
            if decl.kind == .enumElement, let parent = decl.parent, !names.sema.genericParams(of: parent).isEmpty {
                suppressed = sgnMaxDepth(names.signature(of: parent), names)
            }
        default: break
        }
    }
}

func sgnMaxDepth(_ sig: SwlSignature?, _ names: SgnNames) -> Int? {
    guard let last = sig?.params.last else { return nil }
    return Int(names.sema.types.payload(last) >> 16)
}

/// A closure as mangling sees it.
struct SgnClosureName {
    var type: SwlType
    var index: Int
    var isAuto: Bool
    var context: SgnContext
}

/// Where a declaration or a closure is.
indirect enum SgnContext {
    case decl(SwlDecl)
    case closure(SgnClosureName)
    /// The initial value of a global or a property.
    case initialValue(SwlDecl)
    case defaultArgument(SwlDecl, Int)
    /// The function made of a `defer`, and which one of those around it.
    case deferred(Int, SgnContext)

    /// The innermost declaration, whose generic parameters are in scope.
    var decl: SwlDecl {
        var at = self
        while true {
            switch at {
            case .decl(let d), .defaultArgument(let d, _): return d
            case .initialValue(let d): return d.parent ?? d
            case .closure(let c): at = c.context
            case .deferred(_, let outer): at = outer
            }
        }
    }
}

extension SgnMangler {
    private var sema: SwlSema { names.sema }
    private var types: SwlTypes { names.sema.types }

    // MARK: Contexts

    mutating func context(of decl: SwlDecl, _ base: inout SgnMangleBase) {
        if let c = names.localContext[decl.id] { return context(c, &base) }
        guard let parent = decl.parent else { return }
        context(parent, &base)
    }

    mutating func context(_ decl: SwlDecl, _ base: inout SgnMangleBase) {
        switch decl.kind {
        case .module: module(decl)
        case .struct, .class, .enum, .protocol, .typealias:
            let isInnermost = base.isInnermostType
            base.isInnermostType = false
            nominal(decl, &base)
            if isInnermost { contextualInverses(decl, &base) }
        case .extension: `extension`(decl, &base)
        case .initializer: initializer(decl, allocating: false)
        case .deinitializer: deinitializer(decl, deallocating: false)
        default: entity(decl)
        }
    }

    mutating func context(_ c: SgnContext, _ base: inout SgnMangleBase) {
        switch c {
        case .decl(let d): context(d, &base)
        case .closure(let c): closure(c)
        case .initialValue(let d): initialValue(d)
        case .defaultArgument(let d, let i): defaultArgument(d, i)
        case .deferred(let index, let outer): deferred(index, outer)
        }
    }

    /// `$defer() -> ()`, a local function.
    mutating func deferred(_ index: Int, _ outer: SgnContext) {
        var base = SgnMangleBase(outer.decl, names)
        context(outer, &base)
        identifier("$defer")
        op("L", index: index)
        op("yy")
        if let sig = names.signature(of: outer.decl) {
            let parts = gather(sig, nil, &base)
            if !parts.isEmpty { write(parts, sig) }
        }
        op("F")
    }

    mutating func module(_ decl: SwlDecl) {
        if decl.id == names.standardModule { op("s") } else { identifier(types.text(decl.name)) }
    }

    /// `struct S<T: ~Copyable>`: members of its primary definition say so.
    private mutating func contextualInverses(_ decl: SwlDecl, _ base: inout SgnMangleBase) {
        guard !base.isExtension, decl.kind == .struct || decl.kind == .class || decl.kind == .enum, let sig = names.signature(of: decl) else { return }
        var parts = gather(sig, nil, &base)
        if parts.missing.isEmpty { return }
        parts.requirements = []
        parts.params = []
        parts.depth = (sgnMaxDepth(sig, names) ?? -1) + 1
        module(decl.module ?? decl)
        write(parts, sig)
        op("E")
    }

    mutating func `extension`(_ ext: SwlDecl, _ base: inout SgnMangleBase) {
        guard let decl = ext.extended else { op("Xe"); return }
        let sig = names.signature(of: ext)
        base.isExtension = true
        let parts = gather(sig, names.signature(of: decl), &base)
        nominal(decl)
        if ext.module === decl.module, decl.kind != .protocol, parts.requirements.isEmpty, parts.missing.isEmpty { return }
        if let module = ext.module { self.module(module) }
        if !parts.isEmpty, let sig { write(parts, sig) }
        op("E")
    }

    // MARK: Nominal types

    mutating func nominal(_ decl: SwlDecl) {
        var base = SgnMangleBase(decl, names)
        nominal(decl, &base)
    }
    mutating func nominal(_ decl: SwlDecl, _ base: inout SgnMangleBase) {
        if let letters = names.standardLetter(decl) { standard(letters); return }
        if substitute(.decl(decl.id)) { return }
        context(of: decl, &base)
        name(of: decl)
        switch decl.kind {
        case .struct: op("V")
        case .class: op("C")
        case .enum: op("O")
        case .protocol: op("P")
        default: op("a")
        }
        add(.decl(decl.id))
    }
    mutating func `protocol`(_ decl: SwlDecl) {
        if let letters = names.standardLetter(decl) { standard(letters); return }
        var base = SgnMangleBase(decl, names)
        context(of: decl, &base)
        name(of: decl)
    }

    /// The name, and what tells it from others of its name.
    mutating func name(of decl: SwlDecl) {
        let text = types.text(decl.name)
        if decl.derivedFor != nil, text == "==", let owner = decl.parent?.selfNominal {
            // A name that nobody finds.
            identifier(owner.kind == .enum ? "__derived_enum_equals" : "__derived_struct_equals")
        } else if sema.isOperatorName(decl.name), let letters = SgnMangler.operatorName(text) {
            identifier(letters)
            if decl.modifiers.contains(.prefix) { op("op") } else if decl.modifiers.contains(.postfix) { op("oP") } else { op("oi") }
        } else { identifier(text.isEmpty ? "_" : text) }
        if decl.isLocal, !(decl.parent.map { $0.kind.isNominal || $0.kind == .extension } ?? false) {
            op("L", index: names.localIndex[decl.id] ?? 0)
            return
        }
        privateDiscriminator(decl, "LL")
    }
    private mutating func privateDiscriminator(_ decl: SwlDecl, _ letters: StaticString) {
        guard decl.file >= 0, let module = decl.module, names.isOutermostPrivate(decl) else { return }
        identifier(names.discriminator(ofFile: decl.file, module))
        op(letters)
    }

    // MARK: Entities

    mutating func entity(_ decl: SwlDecl) {
        switch decl.kind {
        case .accessor:
            let letters: StaticString
            switch decl.accessorKind {
            case .get: letters = "g"
            case .set: letters = "s"
            case .willSet: letters = "w"
            case .didSet: letters = "W"
            case .read: letters = "r"
            case .modify: letters = "M"
            case .unsafeAddress: letters = "lu"
            case .unsafeMutableAddress: letters = "au"
            case .`init`: letters = "i"
            case .yieldingMutate: letters = "x"
            case .yieldingBorrow: letters = "y"
            case .borrow: letters = "b"
            case .mutate: letters = "z"
            }
            if let storage = decl.storage { accessor(letters, storage, isStatic: storage.isStatic) }
        case .variable, .subscript: accessor("p", decl, isStatic: decl.isStatic)
        case .initializer: initializer(decl, allocating: true)
        case .deinitializer: deinitializer(decl, deallocating: true)
        case .struct, .class, .enum, .protocol, .typealias: nominal(decl)
        default:
            var base = SgnMangleBase(decl, names)
            context(of: decl, &base)
            name(of: decl)
            type(of: decl, &base, isFunction: true)
            op("F")
            if decl.isStatic { op("Z") }
        }
    }

    mutating func accessor(_ letters: StaticString, _ storage: SwlDecl, isStatic: Bool) {
        var base = SgnMangleBase(storage, names)
        context(of: storage, &base)
        if storage.kind == .variable {
            name(of: storage)
            type(of: storage, &base, isFunction: false)
            op("v")
        } else {
            type(of: storage, &base, isFunction: false)
            privateDiscriminator(storage, "Ll")
            op("i")
        }
        op(letters)
        if isStatic { op("Z") }
    }

    mutating func initializer(_ decl: SwlDecl, allocating: Bool) {
        var base = SgnMangleBase(decl, names)
        context(of: decl, &base)
        type(of: decl, &base, isFunction: false)
        privateDiscriminator(decl, "Ll")
        if allocating { op("fC") } else { op("fc") }
    }
    mutating func deinitializer(_ decl: SwlDecl, deallocating: Bool) {
        var base = SgnMangleBase(decl, names)
        context(of: decl, &base)
        if deallocating { op("fD") } else { op("fd") }
    }
    /// Of a class that has none of its own.
    mutating func deinitializer(of decl: SwlDecl, deallocating: Bool) {
        var base = SgnMangleBase(decl, names)
        context(decl, &base)
        if deallocating { op("fD") } else { op("fd") }
    }
    mutating func initialValue(_ decl: SwlDecl) {
        var base = SgnMangleBase(decl, names)
        context(of: decl, &base)
        if decl.modifiers.contains(.lazy) {
            // Of the storage behind it.
            identifier("$__lazy_storage_$_" + types.text(decl.name))
            if decl.file >= 0, let module = decl.module {
                identifier(names.discriminator(ofFile: decl.file, module))
                op("LL")
            }
            type(sema.optional(sgnObject(sema.valueType(of: decl), types)), names.signature(of: decl.parent), decl)
        } else {
            name(of: decl)
            type(of: decl, &base, isFunction: false)
        }
        op("vp")
        if decl.isStatic { op("Z") }
        op("fi")
    }
    mutating func defaultArgument(_ decl: SwlDecl, _ index: Int) {
        var base = SgnMangleBase(decl, names)
        context(decl, &base)
        op("fA", index: index)
    }
    mutating func closure(_ c: SgnClosureName) {
        var base = SgnMangleBase(c.context.decl, names)
        context(c.context, &base)
        type(c.type, names.signature(of: c.context.decl))
        op(c.isAuto ? "fu" : "fU", index: c.index)
    }

    /// The variables a `let` or `var` declares together.
    mutating func globalInitializer(_ variables: [SwlDecl], isFunction: Bool) {
        for (i, v) in variables.enumerated() {
            if i == 0 {
                var base = SgnMangleBase(v, names)
                context(of: v, &base)
            }
            name(of: v)
            op("_")
        }
        if isFunction { op("WZ") } else { op("Wz") }
    }

    // MARK: The type of a declaration

    private mutating func type(of decl: SwlDecl, _ base: inout SgnMangleBase, isFunction: Bool) {
        let sig = names.signature(of: decl)
        switch decl.kind {
        case .variable:
            let own = sgnObject(sema.valueType(of: decl), types)
            // A variable that is a function has a place for labels as well.
            if types.kind(own) == .function, !types.functionParams(own).isEmpty { op("y") }
            type(sgnObject(sema.valueType(of: decl), types), names.signature(of: decl.parent), decl)
        default:
            let params = sema.params(of: decl)
            labels(params)
            function(decl, params, sig)
            if !isFunction { op("c") }
            guard let sig else { return }
            let isMethod = decl.kind == .subscript || decl.isInTypeContext
            let parts = gather(sig, isMethod ? names.signature(of: decl.parent) : nil, &base)
            if parts.isEmpty { return }
            write(parts, sig)
            if !isFunction { op("u") }
        }
    }

    private mutating func labels(_ params: [SwlParamDecl]) {
        if params.contains(where: { !$0.label.isEmpty }) {
            for p in params { if p.label.isEmpty { op("_") } else { identifier(types.text(p.label)) } }
        } else if !params.isEmpty { op("y") }
    }

    /// Result, parameters and effects of a declared function.
    private mutating func function(_ decl: SwlDecl, _ params: [SwlParamDecl], _ sig: SwlSignature?) {
        let result = sema.resultType(of: decl)
        if result == .void { op("y") } else { type(result, sig, decl) }
        // Nobody wrote how a memberwise initialiser takes its parameters.
        let isMemberwise = decl.kind == .initializer && decl.modifiers.contains(.implicit) && decl.overridden == nil
        let isConsumingByDefault = decl.kind == .initializer || decl.kind == .accessor && (decl.accessorKind == .set || decl.accessorKind == .modify)
        parameters(params.map { p in
            var flags = p.flags
            // `sending` counts only in function types inside this one.
            let isSending = flags.contains(.sending)
            flags.remove(.sending)
            if flags.contains(.noImplicitCopy), flags.contains(isConsumingByDefault ? .owned : .shared) { flags.subtract([.owned, .shared]) }
            if isSending, !isConsumingByDefault, flags.contains(.shared) { flags.remove(.shared) }
            if isMemberwise { flags.subtract([.owned, .shared]) }
            return SwlParam(type: p.type, flags: flags, label: p.label)
        }, sig)
        if decl.modifiers.contains(.async) { op("Ya") }
        if decl.attributes.contains(where: { types.text($0.name) == "Sendable" }) { op("Yb") }
        thrown(sema.thrownType(of: decl), sig)
    }
    private mutating func thrown(_ t: SwlType, _ sig: SwlSignature?) {
        if t.isNone || t == types.never { return }
        if t == types.anyError { op("K") } else { type(t, sig); op("YK") }
    }

    private mutating func parameters(_ params: [SwlParam], _ sig: SwlSignature?) {
        if params.isEmpty { op("y"); return }
        if params.count == 1, params[0].label.isEmpty, !params[0].flags.contains(.variadic), types.kind(params[0].type) != .tuple {
            parameter(params[0], sig)
            return
        }
        var isFirst = true
        for p in params { parameter(p, sig); separator(&isFirst) }
        op("t")
    }
    private mutating func parameter(_ p: SwlParam, _ sig: SwlSignature?) {
        if types.kind(p.type) == .function { function(p.type, sig, isAutoclosure: p.flags.contains(.autoclosure)) } else { type(p.type, sig) }
        if p.flags.contains(.inout) { op("z") } else if p.flags.contains(.shared) { op("h") } else if p.flags.contains(.owned) { op("n") }
        if p.flags.contains(.isolated) { op("Yi") }
        if p.flags.contains(.sending) { op("Yu") }
        if p.flags.contains(.variadic) { op("d") }
    }

    private mutating func function(_ t: SwlType, _ sig: SwlSignature?, isAutoclosure: Bool = false) {
        let flags = SwlFunctionFlags(rawValue: types.payload(t))
        let result = types.typeOperand(t, 0)
        if result == .void { op("y") } else { type(result, sig) }
        parameters(types.functionParams(t).map { SwlParam(type: $0.type, flags: $0.flags) }, sig)
        if flags.contains(.async) { op("Ya") }
        if flags.contains(.sendable) { op("Yb") }
        if types.operand(t, 1) >= 0 { thrown(types.typeOperand(t, 1), sig) } else if flags.contains(.throwing) { op("K") }
        if flags.contains(.isolatedAny) { op("YA") }
        if flags.contains(.sendingResult) { op("YT") }
        if flags.contains(.conventionC) { op("XC") }
        else if flags.contains(.thin) { op("Xf") }
        else if isAutoclosure { if flags.contains(.escaping) { op("XA") } else { op("XK") } }
        else if !flags.contains(.escaping) { op("XE") }
        else { op("c") }
    }

    // MARK: Types

    /// The key of a type, the same for associated types that are written the same.
    private func key(_ t: SwlType, _ sig: SwlSignature?) -> SgnMangleKey {
        if !types.flags(t).contains(.hasMember) { return .type(t.id) }
        let plain = types.transform(t, only: .hasMember) { m in
            guard self.types.kind(m) == .member else { return nil }
            return self.plainMember(m, sig)
        }
        return .type(plain.id)
    }
    private func plainMember(_ t: SwlType, _ sig: SwlSignature?) -> SwlType {
        guard types.kind(t) == .member else { return t }
        let base = types.typeOperand(t, 0), assoc = sema.decls[Int(types.payload(t))]
        let isAmbiguous = names.isAmbiguous(base, sig)
        let plain = plainMember(base, sig)
        return isAmbiguous ? types.member(plain, assoc) : types.nameMember(plain, assoc.name)
    }

    /// `decl`: whose type this is, for `some P`.
    mutating func type(_ t: SwlType, _ sig: SwlSignature?, _ decl: SwlDecl? = nil) {
        switch types.kind(t) {
        case .error, .variable, .module: op("Xe")
        // What is in an existential is `Self` of its protocol.
        case .opened: op("x")
        case .builtin: builtin(t, sig)
        case .tuple:
            let elements = types.tupleElements(t)
            if elements.isEmpty { op("yt"); return }
            var isFirst = true
            for e in elements {
                type(e.type, sig, decl)
                if !e.label.isEmpty { identifier(types.text(e.label)) }
                separator(&isFirst)
            }
            op("t")
        case .nominal: nominalType(t, sig, decl)
        case .param:
            let payload = Int(types.payload(t)), depth = payload >> 16, index = (payload & 0xffff) >> 2
            if depth == 0, index == 0 { op("x") } else { parameterIndex("q", depth, index) }
        case .member, .nameMember:
            let key = key(t, sig)
            if substitute(key) { return }
            let root = types.rootParam(t)
            if types.kind(root) == .param {
                let isDeep = associated(t, sig)
                let payload = Int(types.payload(root)), depth = payload >> 16, index = (payload & 0xffff) >> 2
                if depth == 0, index == 0 { op(isDeep ? "QZ" : "Qz") } else { parameterIndex(isDeep ? "QY" : "Qy", depth, index) }
            } else {
                type(types.typeOperand(t, 0), sig, decl)
                identifier(memberName(t))
                op("Qa")
            }
            add(key)
        case .function: function(t, sig)
        case .existential:
            var isFirst = true
            for id in types.existentialProtocols(t) {
                let p = sema.decls[Int(id)]
                if sema.isInvertible(p) { continue }
                `protocol`(p)
                separator(&isFirst)
            }
            if isFirst { op("y") }
            let superclass = types.typeOperand(t, 0)
            if !superclass.isNone { type(superclass, sig, decl); op("Xc") }
            else if SwlExistentialFlags(rawValue: types.payload(t)).contains(.anyObject) { op("Xl") }
            else { op("p") }
            constrained(t, sig)
        case .metatype: type(types.typeOperand(t, 0), sig, decl); op("m")
        case .existentialMetatype: type(types.typeOperand(t, 0), sig, decl); op("Xp")
        case .reference: type(types.typeOperand(t, 0), sig, decl)
            switch SwlReferenceKind(rawValue: types.payload(t)) {
            case .weak: op("Xw")
            case .unowned: op("Xo")
            default: op("Xu")
            }
        case .integer:
            let v = types.integerValue(t)
            op("$")
            if v < 0 { op("n", index: -v) } else { index(v) }
        case .packExpansion:
            type(types.typeOperand(t, 0), sig, decl)
            type(types.typeOperand(t, 1), sig, decl)
            op("Qp")
        case .pack:
            var isFirst = true
            for i in 0..<types.operandCount(t) { type(types.typeOperand(t, i), sig, decl); separator(&isFirst) }
            if isFirst { op("y") }
            op("QP")
        case .opaque: opaque(t, sig, decl)
        case .dynamicSelf:
            type(types.typeOperand(t, 0), sig, decl)
            if types.kind(types.typeOperand(t, 0)) == .nominal { op("XD") }
        case .lvalue: type(types.typeOperand(t, 0), sig, decl); op("z")
        }
    }

    private func memberName(_ t: SwlType) -> String {
        types.text(types.kind(t) == .member ? sema.decls[Int(types.payload(t))].name : SwlName(id: types.payload(t)))
    }

    private mutating func constrained(_ t: SwlType, _ sig: SwlSignature?) {
        let members = types.existentialMembers(t), flags = SwlExistentialFlags(rawValue: types.payload(t))
        let missing = [SwlExistentialFlags.noncopyable, .nonescapable, .nondeinitable].enumerated().filter { flags.contains($0.element) && inverses & (1 << UInt8($0.offset)) != 0 }
        if members.isEmpty && missing.isEmpty { return }
        // appendConstrainedExistential: the requirements, on a parameter of its own.
        var isFirst = true
        for (member, value) in members {
            type(value, sig)
            // The root is the existential's `Self`, which is parameter 0.
            let isDeep = associated(member, nil)
            op(isDeep ? "RT" : "Rt")
            op("s")
            separator(&isFirst)
        }
        for m in missing {
            op("Ri", index: m.offset)
            op("s")
            separator(&isFirst)
        }
        op("XP")
    }

    private mutating func builtin(_ t: SwlType, _ sig: SwlSignature?) {
        let width = Int(types.operand(t, 0)), element = types.typeOperand(t, 1)
        switch SwlBuiltinType(rawValue: types.payload(t)) {
        case .int: op("Bi", index: width + 1)
        case .word: op("Bw")
        case .intLiteral: op("BI")
        case .fpIEEE: op("Bf"); number(width); op("_")
        case .rawPointer: op("Bp")
        case .nativeObject: op("Bo")
        case .bridgeObject: op("Bb")
        case .unsafeValueBuffer: op("BB")
        case .vector: type(element, sig); op("Bv", index: width + 1)
        case .fixedArray: type(SwlType(id: types.operand(t, 0)), sig); type(element, sig); op("BV")
        case .borrow: type(element, sig); op("BW")
        case .rawUnsafeContinuation: op("Bc")
        case .executor: op("Be")
        case .job: op("Bj")
        case .defaultActorStorage: op("BD")
        case .nonDefaultDistributedActorStorage: op("Bd")
        case .packIndex: op("BP")
        case .silToken: op("Bt")
        case .implicitActor: op("BA")
        case nil: op("Xe")
        }
    }

    private mutating func nominalType(_ t: SwlType, _ sig: SwlSignature?, _ from: SwlDecl?) {
        let decl = sema.decls[Int(types.payload(t))], count = types.operandCount(t)
        if count == 0 { nominal(decl); return }
        let key = key(t, sig)
        if substitute(key) { return }
        if decl.id == types.optionalID(sema) {
            type(types.typeOperand(t, 0), sig, from)
            op("Sg")
        } else {
            nominal(decl)
            var isFirst = true
            arguments(decl, (0..<count).map { types.typeOperand(t, $0) }, sig, &isFirst, from)
            retroactive(t, decl, sig)
            op("G")
        }
        add(key)
    }

    /// `y` and the outermost type's arguments, then `_` and those of the next.
    private mutating func arguments(_ decl: SwlDecl, _ all: [SwlType], _ sig: SwlSignature?, _ isFirst: inout Bool, _ from: SwlDecl?) {
        var chain: [SwlDecl] = [decl], at = decl
        while let outer = at.nominalParent, outer.kind != .protocol { chain.append(outer); at = outer }
        var next = 0
        // Those of a function around a local type.
        let params = sema.contextParams(of: decl).count
        let inChain = chain.reduce(0) { $0 + sema.genericParams(of: $1).count }
        next = max(0, params - inChain)
        for d in chain.reversed() {
            op(isFirst ? "y" : "_")
            isFirst = false
            for _ in sema.genericParams(of: d) where next < all.count { type(all[next], sig, from); next += 1 }
        }
    }

    /// Conformances in a type's arguments that are declared by neither the type's module
    /// nor the protocol's.
    private mutating func retroactive(_ t: SwlType, _ decl: SwlDecl, _ sig: SwlSignature?) {
        guard let own = names.signature(of: decl) else { return }
        var index = 0
        for r in own.requirements where r.kind == .conformance {
            guard let proto = r.proto, !names.isMarker(proto) else { continue }
            defer { index += 1 }
            let (params, args) = sema.contextSubstitution(of: decl, for: t)
            let subject = sema.substitute(r.subject, params, args)
            if types.isTypeParameter(subject) || types.flags(subject).contains(.hasParam) { continue }
            guard let ref = sema.conformance(of: subject, to: proto), let normal = ref.normal, isRetroactive(normal) else { continue }
            conformance(ref, normal, sig)
            op("g", index: index)
        }
    }
    private func isRetroactive(_ c: SwlConformance) -> Bool {
        let module = c.context.module
        return module !== c.nominal.module && module !== c.proto.module && !names.isMarker(c.proto)
    }
    /// appendConcreteProtocolConformance
    private mutating func conformance(_ ref: SwlConformanceRef, _ normal: SwlConformance, _ sig: SwlSignature?) {
        type(ref.type, sig)
        `protocol`(ref.proto)
        if isRetroactive(normal) { if let m = normal.context.module { module(m) } }
        else if normal.context.module === normal.nominal.module { op("HP") }
        else { op("Hp") }
        var isFirst = true
        for r in sema.conditionalRequirements(of: ref) where r.kind == .conformance {
            guard let proto = r.proto, let inner = sema.conformance(of: r.subject, to: proto), let normal = inner.normal else { continue }
            conformance(inner, normal, sig)
            separator(&isFirst)
        }
        if isFirst { op("y") }
        op("HC")
    }

    private mutating func opaque(_ t: SwlType, _ sig: SwlSignature?, _ from: SwlDecl?) {
        let decl = sema.decls[Int(types.payload(t))], which = Int(types.operand(t, 0))
        if decl === from {
            if which == 0 { op("Qr") } else { op("QR", index: which - 1) }
            return
        }
        let key = key(t, sig)
        if substitute(key) { return }
        entity(decl)
        op("QO")
        var isFirst = true
        let args = (1..<types.operandCount(t)).map { types.typeOperand(t, $0) }
        op("y")
        isFirst = false
        for a in args { type(a, sig, from) }
        op("Qo", index: which)
        add(key)
    }

    // MARK: Generic parameters

    /// `z` or `s` for the first parameter, otherwise its place.
    mutating func parameterIndex(_ letters: StaticString, _ depth: Int, _ index: Int, isSelf: Bool = false) {
        op(letters)
        if depth > 0 { op("d"); self.index(depth - 1); self.index(index); return }
        if index == 0 { op(isSelf ? "s" : "z") } else { self.index(index - 1) }
    }

    /// The names from the parameter out; whether there is more than one.
    private mutating func associated(_ t: SwlType, _ sig: SwlSignature?) -> Bool {
        var path: [SwlType] = [], at = t
        while types.kind(at) == .member || types.kind(at) == .nameMember { path.append(at); at = types.typeOperand(at, 0) }
        if path.count == 1 { associatedName(t, sig); return false }
        var isFirst = true
        for m in path.reversed() { associatedName(m, sig); separator(&isFirst) }
        return true
    }
    private mutating func associatedName(_ t: SwlType, _ sig: SwlSignature?) {
        identifier(memberName(t))
        guard types.kind(t) == .member, names.isAmbiguous(types.typeOperand(t, 0), sig) else { return }
        if let proto = sema.decls[Int(types.payload(t))].parent { nominal(proto) }
    }

    struct SignatureParts {
        var params: [SwlType] = []
        var depth = 0
        var requirements: [SwlRequirement] = []
        var missing: [(subject: SwlType, bit: Int)] = []
        var isEmpty: Bool { params.isEmpty && requirements.isEmpty && missing.isEmpty }
    }

    /// What of `sig` isn't known from `outer`.
    private func gather(_ sig: SwlSignature?, _ outer: SwlSignature?, _ base: inout SgnMangleBase) -> SignatureParts {
        var parts = SignatureParts()
        guard let sig else { return parts }
        let split = names.split(sig)
        parts.requirements = split.requirements
        func depth(_ p: SwlType) -> Int { Int(types.payload(types.rootParam(p)) >> 16) }
        parts.missing = split.missing.filter { m in
            if inverses & (1 << UInt8(m.bit)) == 0 { return false }
            let proto = m.bit == 0 ? names.copyable : names.escapable
            // Parameters the entity's own signature doesn't lack it for.
            if let known = base.signature, let proto, known.params.contains(m.subject), known.conforms(m.subject, to: proto) { return false }
            if let limit = base.depth, depth(m.subject) <= limit { return false }
            if let limit = base.suppressed, depth(m.subject) == limit { return false }
            return true
        }
        let deepest = sgnMaxDepth(sig, names) ?? 0
        base.depth = base.depth.map { max($0, deepest) } ?? deepest
        guard let outer else { parts.params = sig.params; return parts }
        let context = names.split(outer).requirements
        if !outer.params.isEmpty { parts.depth = (sgnMaxDepth(outer, names) ?? -1) + 1 }
        if parts.missing.isEmpty, outer.params == sig.params, context == parts.requirements { return SignatureParts() }
        parts.params = sig.params
        var first = parts.params.count
        while first > 1, depth(parts.params[first - 1]) >= parts.depth { first -= 1 }
        parts.params.removeFirst(first)
        if parts.params.isEmpty, outer.params.count == 1, context.isEmpty, parts.missing.isEmpty {
            parts.depth = 0
            parts.params = sig.params
        } else {
            parts.requirements = parts.requirements.filter { !isKnown($0, outer) }
        }
        return parts
    }
    private func isKnown(_ r: SwlRequirement, _ outer: SwlSignature) -> Bool {
        func isInside(_ t: SwlType) -> Bool {
            var ok = true
            _ = types.transform(t, only: .hasParam) { p in
                if self.types.kind(p) == .param, !outer.params.contains(p) { ok = false }
                return nil
            }
            return ok
        }
        guard isInside(r.subject), r.type.isNone || isInside(r.type) else { return false }
        return sema.isSatisfied(r, outer)
    }

    mutating func signature(_ sig: SwlSignature?) {
        guard let sig else { return }
        var base = SgnMangleBase()
        let parts = gather(sig, nil, &base)
        if !parts.isEmpty { write(parts, sig) }
    }

    private mutating func write(_ parts: SignatureParts, _ sig: SwlSignature) {
        func place(_ p: SwlType) -> (Int, Int) { (Int(types.payload(p)) >> 16, (Int(types.payload(p)) & 0xffff) >> 2) }
        for p in parts.params {
            let (depth, index) = place(p)
            if types.isPack(p) { parameterIndex("Rv", depth, index) }
            if types.isInteger(param: p) {
                type(sema.known("Int").map { types.nominal($0) } ?? .error, sig)
                parameterIndex("RV", depth, index)
            }
        }
        for r in parts.requirements { requirement(r, sig) }
        for m in parts.missing {
            op("Ri", index: m.bit)
            let (depth, index) = place(types.rootParam(m.subject))
            parameterIndex("", depth, index)
        }
        if parts.params.count == 1, place(parts.params[0]).0 == parts.depth { op("l"); return }
        op("r")
        var depth = 0, count = 0
        func finish(_ m: inout SgnMangler) {
            if depth < parts.depth { return }
            if count == 0 { m.op("z") } else { m.index(count - 1) }
        }
        for p in parts.params {
            while depth < place(p).0 { finish(&self); depth += 1; count = 0 }
            count += 1
        }
        finish(&self)
        op("l")
    }

    private mutating func requirement(_ r: SwlRequirement, _ sig: SwlSignature) {
        switch r.kind {
        case .conformance: `protocol`(r.proto!)
        case .superclass, .sameType: type(r.type, sig)
        case .layout: break
        }
        let root = types.rootParam(r.subject)
        let payload = Int(types.payload(root)), depth = payload >> 16, index = (payload & 0xffff) >> 2
        let letters: (StaticString, StaticString, StaticString, StaticString)
        switch r.kind {
        case .conformance: letters = ("R", "RQ", "Rp", "RP")
        case .layout: letters = ("Rl", "RL", "Rm", "RM")
        case .superclass: letters = ("Rb", "RB", "Rc", "RC")
        case .sameType: letters = ("Rs", "RS", "Rt", "RT")
        }
        if types.kind(r.subject) == .param { parameterIndex(letters.0, depth, index) }
        else {
            let key = key(r.subject, sig)
            if substitute(key) { op(letters.1) }
            else {
                let isDeep = associated(r.subject, sig)
                add(key)
                parameterIndex(isDeep ? letters.3 : letters.2, depth, index)
            }
        }
        if r.kind == .layout { op("C") }
    }

    // MARK: Conformances

    /// appendProtocolConformance
    mutating func conformance(_ c: SwlConformance) {
        type(sema.selfType(of: c.nominal), nil)
        `protocol`(c.proto)
        if let m = c.context.module { module(m) }
        guard let sig = names.signature(of: c.context) else { return }
        var base = SgnMangleBase()
        let parts = gather(sig, names.signature(of: c.nominal), &base)
        if !parts.isEmpty { write(parts, sig) }
    }
}

/// The type a `weak`, `unowned` or `unowned(unsafe)` variable is of.
func sgnObject(_ t: SwlType, _ types: SwlTypes) -> SwlType {
    types.kind(t) == .reference ? types.typeOperand(t, 0) : t
}

extension SwlTypes {
    func optionalID(_ sema: SwlSema) -> Int32 { sema.known("Optional")?.id ?? -1 }
}

// MARK: - Whole names

extension SgnNames {
    func mangle(_ decl: SwlDecl?, _ body: (inout SgnMangler) -> Void) -> String {
        var m = SgnMangler(self)
        if let decl { m.inverses = inverses(allowedIn: decl) }
        body(&m)
        return m.text
    }
    func witnessTable(_ c: SwlConformance) -> String {
        mangle(c.context) { $0.conformance(c); $0.op("WP") }
    }
    func witness(_ requirement: SwlDecl, _ c: SwlConformance?) -> String {
        mangle(nil) { m in
            if let c { m.conformance(c) }
            m.entity(requirement)
            if c != nil { m.op("TW") }
        }
    }
    func selfConformanceWitness(_ requirement: SwlDecl) -> String { mangle(nil) { $0.entity(requirement); $0.op("TS") } }
    func vtableThunk(_ base: SwlDecl, _ derived: SwlDecl) -> String {
        mangle(nil) { $0.entity(derived); $0.entity(base); $0.op("TV") }
    }
}
