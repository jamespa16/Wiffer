// The Swift declarations in the header of a SIL file (StxItem.declaration), read
// for what lowering needs: the types, their generic parameters, stored
// properties and cases, typealiases, and whether a type is noncopyable or has a
// deinit. Everything else (functions, computed properties, requirements) is
// skipped. Upstream prints one member per line, with nested types indented.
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
}

struct StxCase {
    var name: StxName
    /// The associated values as a tuple type; none if it has none.
    var payload = StxType.none
    var isIndirect = false
}

struct StxTypeDecl {
    enum Kind: UInt8 { case `struct`, `class`, `enum`, `protocol` }
    var kind: Kind
    /// Qualified without the module: `Dictionary._Variant`.
    var path: StxName
    /// Its own parameters; those of the types around it are theirs.
    var parameters: [StxName] = []
    /// Superclass and protocols, `~Copyable` included.
    var inherited: [StxType] = []
    var fields: [StxField] = []
    var cases: [StxCase] = []
    var hasDeinit = false
    var isNoncopyable = false
    /// `@_rawLayout(...)`: storage that no field describes.
    var hasRawLayout = false
    /// Another type with the same path was declared before. Upstream doesn't
    /// tell private types of different files apart.
    var isDuplicate = false
}

extension StxTypeTable {
    /// Reads one declaration. Lines it doesn't understand are skipped, and
    /// counted if they declare storage, a case or a type.
    func add(_ text: [UInt8]) {
        text.withUnsafeBufferPointer { b in
            let q = StxParser(ctx, b, mode: .printed)
            /// What each open brace belongs to: a declaration, a path that an
            /// extension adds to, or neither.
            var scopes: [(decl: Int, path: StxName)] = []
            while q.pos < q.end {
                q.newlines(); q.blanks()
                if q.pos >= q.end { break }
                if q.c == 0x7d { if !scopes.isEmpty { scopes.removeLast() }; q.line(); continue }
                let depth = scopes.count
                do { try member(q, &scopes) } catch { unread += 1 }
                // The rest of the line, and whether it opens a brace.
                q.line()
                var e = q.pos
                while e > 0 && q.p[e - 1] == 0x20 { e -= 1 }
                if e > 0 && q.p[e - 1] == 0x7b && scopes.count == depth { scopes.append((-1, .none)) }
            }
        }
    }

    /// One line. Pushes a scope if it opens a type or an extension.
    private func member(_ q: StxParser, _ scopes: inout [(decl: Int, path: StxName)]) throws(StxError) {
        let outer = scopes.last?.path ?? .none
        let decl = scopes.last?.decl ?? -1
        if !scopes.isEmpty && outer.isEmpty { return }
        var stored = false, isStatic = false, isIndirect = false, rawLayout = false
        var ownership = StxField.Ownership.strong
        while true {
            q.blanks()
            if q.c == 0x40 { // an attribute
                q.pos += 1
                if q.looking(atWord: "_hasStorage") { stored = true }
                if q.looking(atWord: "_rawLayout") { rawLayout = true }
                while StxParser.isIdent(q.c) { q.pos += 1 }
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
            if isWord("weak") { ownership = .weak; continue }
            if isWord("unowned") {
                ownership = .unowned
                if q.looking(at: "(unsafe)") { ownership = .unmanaged }
                skipParentheses(q)
                continue
            }
            if isWord("let") || isWord("var") {
                guard stored else { return }
                let isLet = isWord("let")
                let name = try q.word()
                try q.expect(0x3a, "expected ':'")
                q.blanks()
                let field = StxField(name: name, type: try q.type(), isLet: isLet, isStatic: isStatic || decl < 0, ownership: ownership)
                if decl >= 0 { decls[decl].fields.append(field) }
                return
            }
            if isWord("case") {
                guard decl >= 0 else { return }
                repeat {
                    q.blanks()
                    var c = StxCase(name: try q.word(), isIndirect: isIndirect || indirectEnums.contains(decl))
                    if q.c == 0x28 { c.payload = try q.type() }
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
            let kind: StxTypeDecl.Kind
            if isWord("struct") { kind = .struct }
            else if isWord("enum") { kind = .enum }
            else if isWord("class") || isWord("actor") {
                q.blanks()
                if q.looking(atWord: "func") || q.looking(atWord: "var") || q.looking(atWord: "subscript") { isStatic = true; continue }
                kind = .class
            } else if isWord("protocol") { kind = .protocol }
            else if isWord("extension") {
                q.blanks()
                let t = try q.type()
                scopes.append((-1, path(t)))
                scopes[scopes.count - 1].decl = index(scopes[scopes.count - 1].path)
                return
            } else if isWord("func") || isWord("init") || isWord("subscript") || isWord("associatedtype") || isWord("import")
                        || isWord("operator") || isWord("precedencegroup") || isWord("macro") || isWord("get") || isWord("set") {
                return
            } else { // a modifier, `private(set)`
                if q.c == 0x28 { skipParentheses(q) }
                continue
            }
            var d = StxTypeDecl(kind: kind, path: qualified(outer, try q.word()))
            d.hasRawLayout = rawLayout
            q.blanks()
            if q.c == 0x3c { d.parameters = names(try q.genericSignature()) }
            if q.accept(0x3a) {
                repeat {
                    q.blanks()
                    if q.looking(at: "~") { // ~Copyable
                        if q.looking(at: "~Copyable") { d.isNoncopyable = true }
                    }
                    d.inherited.append(try q.type())
                } while q.accept(0x2c)
            }
            let i = declare(d)
            if kind == .enum && isIndirect { indirectEnums.insert(i) }
            // `where` clauses only constrain parameters.
            scopes.append((i, d.path))
            q.line()
            var e = q.pos
            while e > 0 && q.p[e - 1] == 0x20 { e -= 1 }
            if e == 0 || q.p[e - 1] != 0x7b { scopes.removeLast() }
            return
        }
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
