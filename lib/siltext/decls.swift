// The Swift declarations in the header of a SIL file (StxItem.declaration), read
// for what lowering needs: the types, their generic parameters, stored
// properties and cases, typealiases, and whether a type is noncopyable or has a
// deinit. Everything else (functions, computed properties, requirements) is
// skipped. Hand-written SIL declares its types as in Swift source, where a stored
// property is one without a getter; printed SIL says @_hasStorage.
//
// A program's file declares only its own types. The standard library's come
// from the header of the stdlib's own SIL (tools/swallow/silcorpus/stdlib.sh).

struct StxField {
    enum Ownership: UInt8 { case strong, weak, unowned, unmanaged }
    var name: StxName
    var type: StxType
    var isLet = false
    var isStatic = false
    var ownership = Ownership.strong
    /// `= ...` or `@_hasInitialValue`
    var hasInitialValue = false
    /// Where it is in the text if `add` was told where that starts, or 0.
    var line = 0
}

/// `var x: Int { @storageRestrictions(initializes: _x, accesses: _y) init; set }`
struct StxInitAccessor {
    var name: StxName, type: StxType
    var initializes: [StxName] = [], accesses: [StxName] = []
    var hasSetter = false
    /// `@Wrapper var x`, which initialises `_x`.
    var isWrapper = false
}

struct StxCase {
    var name: StxName
    /// The associated values as a tuple type; none if it has none.
    var payload = StxType.none
    var isIndirect = false
}

/// `@_rawLayout(...)`: storage that no field describes. `size: 4, alignment: 4`, `like: T`, or
/// `likeArrayOf: T, count: N`; the latter two can say `movesAsLike`.
struct StxRawLayout {
    /// Both 0 if it is like a type.
    var size = 0, alignment = 0
    var like = StxType.none
    /// An integer or a parameter.
    var count = StxType.none
    var movesAsLike = false
}

struct StxTypeDecl {
    enum Kind: UInt8 { case `struct`, `class`, `enum`, `protocol` }
    var kind: Kind
    /// Qualified without the module: `Dictionary._Variant`.
    var path: StxName
    /// Its own parameters; those of the types around it are theirs.
    var parameters: [StxName] = []
    /// The same as the header writes them, `<let N : Int, T>`, and the `where` clause.
    var signature = StxType.none
    var requirements = StxType.none
    /// Of a protocol: `associatedtype A : P = X where Self.A.B : Q`.
    var associatedTypes: [(name: StxName, inherited: [StxType], defaultType: StxType, requirements: StxType)] = []
    /// Superclass and protocols, `~Copyable` included.
    var inherited: [StxType] = []
    var fields: [StxField] = []
    var initAccessors: [StxInitAccessor] = []
    var cases: [StxCase] = []
    var hasDeinit = false
    var isNoncopyable = false
    var rawLayout: StxRawLayout? = nil
    var hasRawLayout: Bool { rawLayout != nil }
    /// `@objc protocol P`, which only classes conform to.
    var isObjC = false
    /// `@_eagerMove`, `@_lexical`: when values of the type end.
    var isEagerMove = false, isLexical = false
    var isFinal = false
    /// `actor A`; then `kind` is `.class`.
    var isActor = false
    enum Access: UInt8 { case `private`, `fileprivate`, `internal`, package, `public`, open }
    /// As declared, whatever is around it; `@usableFromInline` is as good as public.
    var access = Access.internal
    /// `@_addressableForDependencies`
    var isAddressableForDeps = false
    /// `@_alignment(16)`; 0: none.
    var alignment = 0
    /// Another type with the same path was declared before. Upstream doesn't
    /// tell private types of different files apart.
    var isDuplicate = false
}

/// `T : P` as a declaration of T or an extension states it.
struct StxDeclConformance {
    /// The type as written, without generic arguments.
    var type: StxType
    /// Index in StxTypeTable.decls, or -1 if no declaration was seen yet.
    var decl: Int
    /// A protocol, a class or `~Copyable`; not a composition, without attributes.
    var `protocol`: StxType
    var requirements = StxType.none
}

extension StxTypeTable {
    /// Reads declarations. Members it doesn't understand are skipped and counted.
    /// `line`: of the start of the text, if the lines of the fields matter.
    func add(_ text: [UInt8], line: Int = 0) {
        text.withUnsafeBufferPointer { b in
            let q = StxParser(ctx, b, mode: .printed)
            /// What each open brace belongs to: a declaration, a path that an
            /// extension adds to, or neither.
            var scopes: [(decl: Int, path: StxName)] = []
            while q.pos < q.end {
                between(q)
                if q.pos >= q.end { break }
                if q.c == 0x7d { if !scopes.isEmpty { scopes.removeLast() }; q.pos += 1; continue }
                let depth = scopes.count
                do { try member(q, &scopes, line) } catch {
                    unread += 1
                    if scopes.count > depth { scopes.removeLast() }
                }
                if scopes.count == depth { rest(q) }
            }
        }
    }

    /// Blanks, line ends, semicolons and comments.
    private func between(_ q: StxParser) {
        while q.pos < q.end {
            if q.c == 0x20 || q.c == 9 || q.c == 10 || q.c == 13 || q.c == 0x3b { q.pos += 1 }
            else if q.looking(at: "//") { q.line() }
            else if q.looking(at: "/*") { q.blockComment() }
            else { return }
        }
    }

    /// The rest of a member: up to the end of the line, a `;` or the `}` around it. Braces
    /// that it opens are its own.
    private func rest(_ q: StxParser) {
        var depth = 0
        while q.pos < q.end {
            switch q.c {
            case 0x7b: depth += 1
            case 0x7d: if depth == 0 { return }; depth -= 1
            case 10, 0x3b: if depth == 0 { return }
            case 0x22:
                q.pos += 1
                while q.pos < q.end && q.c != 0x22 && q.c != 10 { q.pos += q.c == 0x5c ? 2 : 1 }
                if q.pos >= q.end { q.pos = q.end; return }
                if q.c == 10 { continue }
            case 0x2f:
                if q.looking(at: "//") { q.line(); continue }
                if q.looking(at: "/*") { q.blockComment(); continue }
            default: break
            }
            q.pos += 1
        }
    }

    /// `(like: T, movesAsLike)`
    private func rawLayout(_ q: StxParser) throws(StxError) -> StxRawLayout {
        func number() throws(StxError) -> Int {
            q.blanks()
            var n = 0
            let start = q.pos
            while StxParser.isDigit(q.c), n < 1 << 40 { n = n * 10 + Int(q.c - 0x30); q.pos += 1 }
            if q.pos == start || StxParser.isDigit(q.c) { throw q.error("expected a size") }
            return n
        }
        var r = StxRawLayout()
        try q.expect(0x28, "expected '('")
        repeat {
            if q.accept(word: "movesAsLike") { r.movesAsLike = true; continue }
            let isSize = q.accept(word: "size"), isAlignment = !isSize && q.accept(word: "alignment")
            let isLike = !isSize && !isAlignment && (q.accept(word: "likeArrayOf") || q.accept(word: "like"))
            if !isSize && !isAlignment && !isLike { try q.expect(word: "count", "expected what @_rawLayout can say") }
            try q.expect(0x3a, "expected ':'")
            q.blanks()
            if isSize { r.size = try number() }
            else if isAlignment { r.alignment = try number() }
            else if isLike { r.like = try q.type() }
            else { r.count = try q.type() }
        } while q.accept(0x2c)
        try q.expect(0x29, "expected ')'")
        // Attributes on a line of their own.
        let save = q.pos
        q.blanks()
        if q.c == 10 { q.newlines() } else { q.pos = save }
        return r
    }

    /// One member. Pushes a scope if it opens a type or an extension, and leaves the
    /// position after the brace.
    private func member(_ q: StxParser, _ scopes: inout [(decl: Int, path: StxName)], _ firstLine: Int) throws(StxError) {
        let outer = scopes.last?.path ?? .none
        let decl = scopes.last?.decl ?? -1
        if !scopes.isEmpty && outer.isEmpty { return }
        var stored = false, isStatic = false, isIndirect = false, rawLayout: StxRawLayout? = nil, isObjC = false, eagerMove = false, lexical = false, final = false, addressable = false, alignment = 0, initialValue = false
        var isWrapper = false, wrapper = StxName.none
        var ownership = StxField.Ownership.strong, access = StxTypeDecl.Access.internal, usableFromInline = false
        while true {
            q.blanks()
            if q.c == 0x40 { // an attribute
                q.pos += 1
                if q.looking(atWord: "_hasStorage") { stored = true }
                if q.looking(atWord: "_hasInitialValue") { initialValue = true }
                if q.looking(atWord: "objc") { isObjC = true }
                if q.looking(atWord: "_eagerMove") { eagerMove = true }
                if q.looking(atWord: "_lexical") { lexical = true }
                if q.looking(atWord: "usableFromInline") { usableFromInline = true }
                if q.looking(atWord: "_addressableForDependencies") { addressable = true }
                if q.looking(atWord: "propertyWrapper") { isWrapper = true }
                let name = q.pos, isAlignment = q.looking(atWord: "_alignment"), isRawLayout = q.looking(atWord: "_rawLayout")
                while StxParser.isIdent(q.c) { q.pos += 1 }
                if !propertyWrappers.isEmpty {
                    let w = ctx.intern(Array(UnsafeBufferPointer(start: q.p + name, count: q.pos - name)))
                    if propertyWrappers.contains(w) { wrapper = w }
                }
                if isRawLayout {
                    rawLayout = StxRawLayout()
                    if q.c == 0x28 { rawLayout = try self.rawLayout(q); continue }
                }
                if isAlignment && q.c == 0x28 {
                    var i = q.pos + 1
                    while i < q.end, StxParser.isDigit(q.p[i]), alignment < 1 << 20 { alignment = alignment * 10 + Int(q.p[i] - 0x30); i += 1 }
                }
                if q.c == 0x28 { skipParentheses(q) }
                // Attributes on a line of their own.
                let save = q.pos
                q.blanks()
                if q.c == 10 { q.newlines() } else { q.pos = save }
                continue
            }
            let start = q.pos
            while StxParser.isIdent(q.c) { q.pos += 1 }
            if q.pos == start { return }
            let word = UnsafeBufferPointer(start: q.p + start, count: q.pos - start)
            func isWord(_ s: StaticString) -> Bool {
                word.count == s.utf8CodeUnitCount && word.elementsEqual(UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount))
            }
            if isWord("static") { isStatic = true; continue }
            if isWord("indirect") { isIndirect = true; continue }
            if isWord("final") { final = true; continue }
            if isWord("weak") { ownership = .weak; continue }
            if isWord("unowned") {
                ownership = .unowned
                if q.looking(at: "(unsafe)") { ownership = .unmanaged }
                skipParentheses(q)
                continue
            }
            if isWord("let") || isWord("var") {
                guard decl >= 0 && decls[decl].kind != .protocol else { return }
                let isLet = isWord("let")
                let line = firstLine == 0 ? 0 : UnsafeBufferPointer(start: q.p, count: start).reduce(firstLine) { $0 + ($1 == 10 ? 1 : 0) }
                func add(_ list: [StxName], _ type: StxType, hasInitialValue: Bool) {
                    for name in list {
                        decls[decl].fields.append(StxField(name: name, type: type, isLet: isLet, isStatic: isStatic, ownership: ownership,
                                                           hasInitialValue: hasInitialValue, line: line))
                    }
                }
                repeat {
                    q.blanks()
                    var list = [try q.word()]
                    while q.accept(0x2c) { q.blanks(); list.append(try q.word()) }      // `var a, b: Int`
                    // `var c = C()`, `var n = 0`: hand-written tests have no more than that.
                    if !stored && q.accept(0x3d) {
                        q.blanks()
                        guard let type = try initialType(q) else { return }
                        add(list, type, hasInitialValue: true)
                        return
                    }
                    // Only a stored property matters; another's type may be anything.
                    if !stored && !q.accept(0x3a) { return }
                    if stored { try q.expect(0x3a, "expected ':'") }
                    q.blanks()
                    let type = try q.type()
                    q.blanks()
                    if !stored && q.c == 0x7b && !hasObservers(q) {
                        guard !isStatic, let name = list.first else { return }
                        var a = StxInitAccessor(name: name, type: type)
                        if !initAccessor(q, &a) {
                            // Printed SIL has `@Wrapper var x: T { get set }` and then the `_x`.
                            if wrapper.isEmpty { return }
                            a.initializes = [underscored(name)]
                            a.isWrapper = true
                        }
                        decls[decl].initAccessors.append(a)
                        return
                    }
                    // `@Box var x: T` in a hand-written test; printed SIL has the fields themselves.
                    if !wrapper.isEmpty && !stored && !isStatic {
                        let storage = ctx.internType(.name, name: wrapper, [StxTypeElem(type)])
                        for x in list {
                            add([underscored(x)], storage, hasInitialValue: false)
                            decls[decl].initAccessors.append(StxInitAccessor(name: x, type: type, initializes: [underscored(x)], hasSetter: !isLet, isWrapper: true))
                        }
                    } else { add(list, type, hasInitialValue: initialValue) }
                } while q.accept(0x2c)
                return
            }
            if isWord("case") {
                guard decl >= 0 else { return }
                repeat {
                    q.blanks()
                    var c = StxCase(name: try q.word(), isIndirect: isIndirect || indirectEnums.contains(decl))
                    q.blanks()
                    if q.c == 0x28 {
                        q.skipsDefaultValues = true
                        defer { q.skipsDefaultValues = false }
                        c.payload = try q.type()
                    }
                    decls[decl].cases.append(c)
                } while q.accept(0x2c)
                return
            }
            if isWord("deinit") { if decl >= 0 { decls[decl].hasDeinit = true }; return }
            if isWord("typealias") {
                let name = try q.word()
                var parameters: [StxName] = []
                if q.c == 0x3c { parameters = names(try q.genericSignature()) }
                try q.expect(0x3d, "expected '='")
                q.blanks()
                addAlias(qualified(outer, name), parameters, try q.type())
                return
            }
            if isWord("associatedtype") {
                guard decl >= 0 else { return }
                let name = try q.word()
                let inherited = try inheritance(q)
                let defaultType = q.accept(0x3d) ? try q.type() : StxType.none
                decls[decl].associatedTypes.append((name, inherited, defaultType, try whereClause(q, close: 10)))
                return
            }
            let kind: StxTypeDecl.Kind
            var isActor = false
            if isWord("struct") { kind = .struct }
            else if isWord("enum") { kind = .enum }
            else if isWord("class") || isWord("actor") {
                q.blanks()
                if q.looking(atWord: "func") || q.looking(atWord: "var") || q.looking(atWord: "subscript") { isStatic = true; continue }
                kind = .class
                isActor = isWord("actor")
            } else if isWord("protocol") { kind = .protocol }
            else if isWord("extension") {
                q.blanks()
                let t = extended(try q.type())
                scopes.append((-1, path(t)))
                let decl = index(scopes[scopes.count - 1].path)
                scopes[scopes.count - 1].decl = decl
                let inherited = try inheritance(q)
                let requirements = try whereClause(q)
                for p in inherited { conformances.append(StxDeclConformance(type: t, decl: decl, protocol: p, requirements: requirements)) }
                try open(q)
                return
            } else if isWord("func") || isWord("init") || isWord("subscript") || isWord("import")
                        || isWord("operator") || isWord("precedencegroup") || isWord("macro") || isWord("get") || isWord("set") {
                return
            } else { // a modifier, `private(set)`
                if q.c == 0x28 { skipParentheses(q); continue }
                if isWord("private") { access = .private }
                else if isWord("fileprivate") { access = .fileprivate }
                else if isWord("package") { access = .package }
                else if isWord("public") { access = .public }
                else if isWord("open") { access = .open }
                continue
            }
            var d = StxTypeDecl(kind: kind, path: qualified(outer, try q.word()))
            d.rawLayout = rawLayout
            if isWrapper { propertyWrappers.append(d.path) }
            d.isObjC = isObjC
            d.isEagerMove = eagerMove
            d.isLexical = lexical
            d.isFinal = final
            d.isActor = isActor
            d.access = usableFromInline ? .public : access
            d.isAddressableForDeps = addressable
            d.alignment = alignment
            q.blanks()
            if q.c == 0x3c { d.signature = try q.genericSignature(); d.parameters = names(d.signature) }
            d.inherited = try inheritance(q)
            for t in d.inherited where ctx[t].kind == .inverse {
                if ctx.bytes(ctx[ctx.elem(t, 0).type].name).elementsEqual([0x43, 0x6f, 0x70, 0x79, 0x61, 0x62, 0x6c, 0x65]) { d.isNoncopyable = true }
            }
            d.requirements = try whereClause(q)
            let i = declare(d)
            if kind == .enum && isIndirect { indirectEnums.insert(i) }
            // `where` clauses only constrain parameters.
            scopes.append((i, d.path))
            try open(q)
            return
        }
    }

    private func open(_ q: StxParser) throws(StxError) {
        while q.c == 0x20 || q.c == 10 { q.pos += 1 }
        try q.expect(0x7b, "expected '{'")
    }

    /// The type of `C()`, `7`, `"a"` or `true`; nil for anything else.
    private func initialType(_ q: StxParser) throws(StxError) -> StxType? {
        func swift(_ s: StaticString) -> StxType { ctx.internType(.name, name: ctx.intern(s)) }
        if q.c == 0x22 { return swift("String") }
        if q.c == 0x2d || StxParser.isDigit(q.c) {
            while q.c == 0x2d || StxParser.isIdent(q.c) { q.pos += 1 }
            return swift(q.c == 0x2e ? "Double" : "Int")
        }
        if q.looking(atWord: "true") || q.looking(atWord: "false") { return swift("Bool") }
        guard StxParser.isIdent(q.c) || q.c == 0x5b else { return nil }
        let t = try q.type()
        return q.c == 0x28 ? t : nil
    }

    /// At the `{` after a property's type: `{ didSet {...} }`.
    private func hasObservers(_ q: StxParser) -> Bool {
        let save = q.pos
        defer { q.pos = save }
        q.pos += 1
        between(q)
        return q.looking(atWord: "willSet") || q.looking(atWord: "didSet")
    }

    private func underscored(_ n: StxName) -> StxName { ctx.intern([UInt8(ascii: "_")] + ctx.bytes(n)) }

    /// What the accessors in the braces are; false if there is no `init`. Leaves the position
    /// where it is.
    private func initAccessor(_ q: StxParser, _ a: inout StxInitAccessor) -> Bool {
        let save = q.pos
        defer { q.pos = save }
        q.pos += 1
        var isInit = false
        func list() -> [StxName] {
            var out: [StxName] = []
            guard q.accept(0x3a) else { return out }
            repeat {
                let at = q.pos
                q.blanks()
                guard let w = try? q.word() else { break }
                if q.c == 0x3a { q.pos = at - 1; break }        // `, accesses:`
                out.append(w)
            } while q.accept(0x2c)
            return out
        }
        while q.pos < q.end {
            between(q)
            if q.c == 0x7d { break }
            if q.accept(word: "init") { isInit = true }
            else if q.accept(word: "set") { a.hasSetter = true }
            else if q.looking(at: "@storageRestrictions(") {
                q.pos += "@storageRestrictions(".utf8.count
                repeat {
                    if q.accept(word: "initializes") { a.initializes = list() } else if q.accept(word: "accesses") { a.accesses = list() } else { break }
                } while q.accept(0x2c)
                if !q.accept(0x29) { return false }
                continue
            } else if StxParser.isIdent(q.c) { while StxParser.isIdent(q.c) { q.pos += 1 } }
            else if q.c == 0x7b { q.pos += 1; var depth = 1; while q.pos < q.end && depth > 0 { depth += q.c == 0x7b ? 1 : q.c == 0x7d ? -1 : 0; q.pos += 1 } }
            else { q.pos += 1 }
        }
        return isInit
    }

    /// `: A, @unchecked B & C`, or nothing.
    private func inheritance(_ q: StxParser) throws(StxError) -> [StxType] {
        var out: [StxType] = []
        guard q.accept(0x3a) else { return out }
        repeat {
            q.blanks()
            var t = try q.type()
            while ctx[t].kind == .attributed { t = ctx.elem(t, 0).type }
            if ctx[t].kind == .composition { out += ctx.elems(t).map { $0.type } } else { out.append(t) }
        } while q.accept(0x2c)
        return out
    }

    /// `where A : B` in front of a `{` or the end of the line, or nothing.
    private func whereClause(_ q: StxParser, close: UInt8 = 0x7b) throws(StxError) -> StxType {
        q.blanks()
        guard q.looking(atWord: "where") else { return .none }
        q.pos += 5
        return try q.whereClause(close: close)
    }

    private func skipParentheses(_ q: StxParser) {
        guard q.c == 0x28 else { return }
        var depth = 0
        while q.pos < q.end && q.c != 10 {
            let ch = q.c
            if ch == 0x22 {
                q.pos += 1
                while q.pos < q.end && q.c != 0x22 && q.c != 10 { q.pos += q.c == 0x5c ? 2 : 1 }
            }
            if ch == 0x28 { depth += 1 }
            if ch == 0x29 { depth -= 1; if depth == 0 { q.pos += 1; return } }
            q.pos = min(q.pos + 1, q.end)
        }
    }

    /// The parameters' names of a signature.
    private func names(_ sig: StxType) -> [StxName] {
        var out: [StxName] = []
        for e in ctx.elems(sig) {
            var t = e.type
            if ctx[t].kind == .prefixed { t = ctx.elem(t, 0).type }     // `each T`
            if ctx[t].kind == .name || ctx[t].kind == .valueParameter { out.append(ctx[t].name) }
        }
        return out
    }
}
