// Top-level items: text -> model.

extension StxParser {
    /// Between the parts of an item.
    private func skip() {
        if printed { while pos < end && (p[pos] == 10 || p[pos] == 0x20 || p[pos] == 9) { pos &+= 1 } } else { space() }
    }

    /// The next item, or nil at the end of the buffer.
    func item() throws(StxError) -> StxItem? {
        var comment = StxName.none, isolation = StxName.none, clangName = StxName.none
        var location = StxLocation()
        skip()
        while printed && c == 0x2f && at(1) == 0x2f {
            if looking(at: "// Mappings from ") { return .fileMap(try fileMap()) }
            if looking(at: "// Isolation: ") { pos &+= 14; isolation = try restOfLine() }
            else if looking(at: "// clang name: ") { pos &+= 15; clangName = try restOfLine() }
            else if looking(at: "// differentiability witness for ") { pos &+= 33; comment = try restOfLine() }
            else {
                pos &+= 2
                if c == 0x20 { pos &+= 1 }
                comment = try demangledName(&location)
            }
            skip()
        }
        if pos >= end { return nil }
        if printed && looking(at: "/* externally visible decls:") { return .visibleDecls(try visibleDecls()) }
        guard looking(at: "sil"), at(3) == 0x5f || !Self.isIdent(at(3)) else {
            if looking(atWord: "import") {
                var names: [StxName] = []
                while accept(word: "import") { names.append(try word()); while Self.isIdent(c) || c == 0x2e { pos &+= 1 }; skip() }
                return .imports(names)
            }
            return .declaration(try declarationText())
        }
        if accept(word: "sil") {
            let f = StxFunction()
            f.isolation = isolation; f.clangName = clangName; f.location = location
            if recordsLines { f.line = UInt32(clamping: line(at: pos)) }
            try function(f)
            if !comment.isEmpty { learn(f.name, comment) }
            return .function(f)
        }
        if accept(word: "sil_global") {
            let g = StxGlobal()
            g.clangName = clangName
            g.linkage = try linkage()
            g.attributes = try attributeList()
            g.name = try symbol()
            try expect(0x3a, "expected ':'")
            g.type = try silType()
            let save = pos
            gap()
            if c == 0x3d {
                pos &+= 1
                try expect(0x7b, "expected '{'")
                let b = StxBody()
                try initializer(b)
                g.initializer = b
            } else { pos = save }
            if !comment.isEmpty { learn(g.name, comment) }
            return .global(g)
        }
        if accept(word: "sil_stage") {
            blanks()
            for s: StaticString in ["raw", "canonical", "lowered"] where looking(atWord: s) { return .stage(try word()) }
            throw error("expected raw, canonical or lowered")
        }
        if accept(word: "sil_vtable") { return .vtable(try vtable()) }
        if accept(word: "sil_witness_table") { return .witnessTable(try witnessTable(isDefault: false)) }
        if accept(word: "sil_default_witness_table") { return .witnessTable(try witnessTable(isDefault: true)) }
        if accept(word: "sil_default_override_table") {
            var t = StxDefaultOverrideTable()
            t.linkage = try linkage()
            t.className = try word()
            try expect(0x7b, "expected '{'")
            while true {
                skip()
                if accept(0x7d) { break }
                let a = try declRef()
                try expect(0x3a, "expected ':'")
                let b = try declRef()
                try expect(0x3a, "expected ':'")
                let ty = try type()
                try expect(0x3a, "expected ':'")
                t.entries.append(.init(replacement: a, original: b, type: ty, function: try functionEntry()))
            }
            return .defaultOverrideTable(t)
        }
        if accept(word: "sil_moveonlydeinit") {
            var d = StxMoveOnlyDeinit()
            d.attributes = try attributeList()
            gap()
            if c == 0x24 { d.type = try silType() } else { d.typeName = try word() }
            try expect(0x7b, "expected '{'")
            skip()
            d.function = try functionEntry()
            skip()
            try expect(0x7d, "expected '}'")
            return .moveOnlyDeinit(d)
        }
        if accept(word: "sil_property") {
            let q = StxProperty()
            q.attributes = try attributeList()
            q.property = try declRef()
            gap()
            if c == 0x3c { q.signature = try genericSignature() }
            try expect(0x28, "expected '('")
            gap()
            if c != 0x29 { try keyPathComponent(q.body) }
            try expect(0x29, "expected ')'")
            return .property(q)
        }
        if accept(word: "sil_differentiability_witness") {
            let w = try differentiabilityWitness()
            if !comment.isEmpty { learn(w.original, comment) }
            return .differentiabilityWitness(w)
        }
        if accept(word: "sil_coverage_map") { return .coverageMap(try coverageMap()) }
        if accept(word: "sil_scope") { return .scope(try scope()) }
        throw error("unknown kind of item")
    }

    // MARK: comments of printed SIL

    private func restOfLine() throws(StxError) -> StxName {
        let s = pos
        line()
        return try name(s, pos)
    }

    /// A demangled name; with debug information `, loc "f":1:2, scope 3` too.
    private func demangledName(_ location: inout StxLocation) throws(StxError) -> StxName {
        let s = pos
        line()
        let e = pos
        var i = s
        while i < e {
            if p[i] == 0x2c {
                pos = i
                if looking(at: ", loc ") || looking(at: ", scope ") { break }
            }
            i &+= 1
        }
        if i == e { pos = e; return try name(s, e) }
        pos = i + 1
        var l = StxLocation()
        if accept(word: "loc") { try self.location(&l); _ = accept(0x2c) }
        if accept(word: "scope") { l.scope = try index() + 1 }
        blanks()
        guard pos == e else { pos = e; return try name(s, e) }
        location = l
        return try name(s, i)
    }

    private func fileMap() throws(StxError) -> [(id: StxName, path: StxName, isAlternate: Bool)] {
        var out: [(id: StxName, path: StxName, isAlternate: Bool)] = []
        line(); newlines()
        while looking(at: "//   '") {
            pos &+= 6
            let s = pos
            while pos < end && p[pos] != 10 && !looking(at: "' => '") { pos &+= 1 }
            guard c == 0x27 else { throw error("expected '=>'") }
            let id = try name(s, pos)
            pos &+= 6
            let from = pos
            line()
            var e = pos, alternate = false
            let note: StaticString = " (alternate)"
            if e - from > note.utf8CodeUnitCount {
                pos = e - note.utf8CodeUnitCount
                if looking(at: note) { alternate = true; e -= note.utf8CodeUnitCount }
                pos = pos == e ? e + note.utf8CodeUnitCount : e
            }
            guard e > from, p[e - 1] == 0x27 else { throw error("expected a quoted path") }
            out.append((id, try name(from, e - 1), alternate))
            newlines()
        }
        return out
    }

    private func visibleDecls() throws(StxError) -> [StxName] {
        var out: [StxName] = []
        line(); newlines()
        while !looking(at: "*/") {
            if pos >= end { throw error("unterminated comment") }
            out.append(try restOfLine())
            newlines()
        }
        pos &+= 2
        return out
    }

    /// `@f`, and its demangled name in a comment.
    private func functionEntry() throws(StxError) -> StxName {
        let f = try symbol()
        try entryComment(f)
        return f
    }

    private func entryComment(_ f: StxName) throws(StxError) {
        guard printed else { return }
        blanks()
        if looking(at: "// ") { pos &+= 3; learn(f, try restOfLine()) }
    }

    // MARK: linkage and attributes

    func linkage() throws(StxError) -> StxName {
        gap()
        let words: [StaticString] = ["public", "hidden", "private", "shared", "package", "public_external", "hidden_external",
            "shared_external", "private_external", "package_external", "public_non_abi", "package_non_abi", "non_abi"]
        for w in words where looking(atWord: w) { return try word() }
        return .none
    }

    /// `[name]`, `[name words]`: any number, as .words types.
    func attributeList() throws(StxError) -> [StxType] {
        var out: [StxType] = []
        while true {
            gap()
            guard c == 0x5b else { return out }
            pos &+= 1
            let start = pos
            let n = try word("expected an attribute")
            if !ctx.itemAttributes.contains(n) { throw error("unknown attribute", at: start) }
            elemStack.removeAll(keepingCapacity: true)
            var flags: UInt8 = 0, comma = false
            if accept(0x3d) { flags = StxTypeFlags.assigned }
            while true {
                gap()
                if pos >= end { throw error("unterminated attribute") }
                if c == 0x5d { pos &+= 1; break }
                if c == 0x2c { pos &+= 1; comma = true; continue }
                var e = StxTypeElem(.none)
                if comma { e.flags = StxElemFlags.comma; comma = false }
                if c == 0x22 {
                    e.label = try string()
                    e.flags |= StxElemFlags.string
                } else if looking(atWord: "where") {
                    pos &+= 5
                    let keep = elemStack
                    e.type = try whereClause()
                    elemStack = keep
                } else {
                    let s = pos
                    while pos < end && (Self.isIdent(p[pos]) || p[pos] == 0x2e || p[pos] == 0x2d || p[pos] == 0x2a || p[pos] == 0x3b) { pos &+= 1 }
                    if pos == s { throw error("expected ']'") }
                    e.label = try name(s, pos)
                    if c == 0x3a { pos &+= 1; e.flags |= StxElemFlags.colon }
                }
                elemStack.append(e)
            }
            if ctx.typeCount >= limits.types { throw error("too many types") }
            out.append(ctx.internType(.words, flags: flags, name: n, elemStack[...]))
            if out.count > 1000 { throw error("too many attributes") }
        }
    }

    // MARK: functions

    private func function(_ f: StxFunction) throws(StxError) {
        f.linkage = try linkage()
        f.attributes = try attributeList()
        f.name = try symbol()
        try expect(0x3a, "expected ':'")
        let t = try silType()
        if t.isAddress { throw error("expected a function type") }
        f.type = t.type
        let save = pos
        gap()
        if looking(at: "!function_entry_count") {
            pos &+= 21
            try expect(0x28, "expected '('")
            f.entryCount = try number()
            try expect(0x29, "expected ')'")
            gap()
        }
        guard c == 0x7b else { pos = save; return }
        pos &+= 1
        skip()
        while c == 0x5b { f.effects.append(try effectGroup()); skip() }
        if c == 0x7d {
            if f.effects.isEmpty { throw error("a function body needs a block") }
            pos &+= 1
        } else {
            let b = StxBody()
            try blocks(b)
            f.body = b
        }
        if printed { line() }       // ` // end sil function 'name'`
    }

    /// `[%0: noescape **, escape v** => %r.v**]`, `[global: read,write]`
    func effectGroup() throws(StxError) -> StxEffects {
        pos &+= 1
        var out = StxEffects(argument: -1, effects: [])
        gap()
        if c == 0x25 { pos &+= 1; out.argument = Int(try index()) } else { try expect(word: "global", "expected an argument or 'global'") }
        try expect(0x3a, "expected ':'")
        while true {
            gap()
            if c == 0x5d { pos &+= 1; return out }
            let start = pos
            let kind: StxEffect.Kind
            if accept(word: "noescape") { kind = .noescape }
            else if accept(word: "escape") { kind = .escape }
            else if accept(word: "read") { kind = .read }
            else if accept(word: "write") { kind = .write }
            else if accept(word: "copy") { kind = .copy }
            else if accept(word: "destroy") { kind = .destroy }
            else if accept(word: "allocate") { kind = .allocate }
            else if accept(word: "deinit_barrier") { kind = .deinitBarrier }
            else { throw error("unknown effect", at: start) }
            var e = StxEffect(kind: kind)
            if c == 0x21 { pos &+= 1; e.isStated = true }
            gap()
            if c != 0x2c && c != 0x5d && c != 0x2d && c != 0x3d { e.path = try effectPath() }
            if kind == .escape {
                gap()
                if accept("=>") { e.isExclusive = true } else { try expect("->", "expected '->' or '=>'") }
                try expect(0x25, "expected '%'")
                if c == 0x72 { pos &+= 1 } else { e.toArgument = Int(try index()) }
                if c == 0x2e { pos &+= 1; e.toPath = try effectPath() }
            }
            out.effects.append(e)
            gap()
            if c == 0x2c { pos &+= 1 } else if c != 0x5d { throw error("expected ',' or ']'") }
        }
    }

    private func effectPath() throws(StxError) -> [StxPathComponent] {
        var out: [StxPathComponent] = []
        while true {
            if looking(at: "v**") { pos &+= 3; out.append(.init(kind: .anyValueFields)) }
            else if looking(at: "**") { pos &+= 2; out.append(.init(kind: .anything)) }
            else if looking(at: "c*") { pos &+= 2; out.append(.init(kind: .anyClassField)) }
            else if looking(at: "i*") { pos &+= 2; out.append(.init(kind: .anyIndexedElement)) }
            else if looking(atWord: "ct") { pos &+= 2; out.append(.init(kind: .tailElements)) }
            else if looking(atWord: "x") { pos &+= 1; out.append(.init(kind: .existential)) }
            else if looking(atWord: "b") { pos &+= 1; out.append(.init(kind: .vectorBase)) }
            else if Self.isDigit(c) { out.append(.init(kind: .tupleField, index: try index())) }
            else {
                let kind: StxPathComponent.Kind
                switch c {
                case 0x73: kind = .structField
                case 0x65: kind = .enumCase
                case 0x63: kind = .classField
                case 0x69: kind = .indexedElement
                default: throw error("expected a path")
                }
                guard Self.isDigit(at(1)) else { throw error("expected a path") }
                pos &+= 1
                out.append(.init(kind: kind, index: try index()))
            }
            guard c == 0x2e else { return out }
            pos &+= 1
        }
    }

    // MARK: tables

    private func vtable() throws(StxError) -> StxVTable {
        let t = StxVTable()
        t.attributes = try attributeList()
        gap()
        if c == 0x24 { t.classType = try silType() } else { t.className = try word() }
        try expect(0x7b, "expected '{'")
        while true {
            skip()
            if c == 0x7d { pos &+= 1; return t }
            if accept(word: "conformance") { t.conformances.append(.init(conformance: try conformance())); continue }
            if accept(word: "no_conformance") { t.conformances.append(.init(conformance: nil, protocol: try word())); continue }
            var e = StxVTable.Entry(method: try declRef(), function: .none)
            try expect(0x3a, "expected ':'")
            gap()
            if let f = try lastSymbol() { e.function = f } else {
                e.type = try type()
                try expect(0x3a, "expected ':'")
                e.function = try symbol()
            }
            while true {
                let save = pos
                gap()
                guard c == 0x5b else { pos = save; break }
                pos &+= 1
                if accept(word: "inherited") { e.kind = .inherited }
                else if accept(word: "override") { e.kind = .override }
                else if accept(word: "nonoverridden") { e.isNonOverridden = true }
                else { throw error("unknown attribute of a vtable entry") }
                try expect(0x5d, "expected ']'")
            }
            try entryComment(e.function)
            t.entries.append(e)
        }
    }

    /// `@f` where a type could also start with an attribute: the symbol if
    /// nothing that belongs to a type follows it.
    private func lastSymbol() throws(StxError) -> StxName? {
        guard c == 0x40 else { return nil }
        let save = pos
        let f = try symbol()
        let after = pos
        blanks()
        if c == 10 || c == 13 || c == 0x5b || c == 0x2f || c == 0x7d || pos >= end { pos = after; return f }
        pos = save
        return nil
    }

    private func conformance() throws(StxError) -> StxConformance {
        var out = StxConformance()
        while true {
            gap()
            if c == 0x3c { out.signature = try genericSignature() }
            let t = try type()
            try expect(0x3a, "expected ':'")
            gap()
            let isInherit = looking(atWord: "inherit")
            if isInherit || looking(atWord: "specialize") {
                if out.steps.count >= limits.typeDepth { throw error("conformance nested too deeply") }
                if !out.signature.isNone { throw error("unexpected generic signature") }
                pos &+= isInherit ? 7 : 10
                var step = StxConformance.Step(type: t)
                if !isInherit {
                    var arguments: [StxType] = []
                    try expect(0x3c, "expected '<'")
                    repeat { arguments.append(try type()) } while accept(0x2c)
                    try expect(0x3e, "expected '>'")
                    step.arguments = arguments
                }
                try expect(0x28, "expected '('")
                out.steps.append(step)
                continue
            }
            out.type = t
            out.protocol = try word()
            let save = pos
            if accept(word: "module") { out.module = try word() }
            else if accept(word: "type") { out.builtinType = try type() }
            else { pos = save }
            for _ in out.steps { try expect(0x29, "expected ')'") }
            return out
        }
    }

    /// A conformance, or `dependent T`.
    private func conformanceOrType() throws(StxError) -> (StxConformance?, StxType) {
        if accept(word: "dependent") { return (nil, try type()) }
        return (try conformance(), .none)
    }

    private func witnessTable(isDefault: Bool) throws(StxError) -> StxWitnessTable {
        let t = StxWitnessTable()
        t.isDefault = isDefault
        t.linkage = try linkage()
        t.attributes = try attributeList()
        if isDefault { t.protocol = try word() } else { t.conformance = try conformance() }
        let save = pos
        gap()
        guard c == 0x7b else { pos = save; t.isDeclaration = true; return t }
        pos &+= 1
        while true {
            skip()
            if c == 0x7d { pos &+= 1; return t }
            if accept(word: "method") {
                let d = try declRef()
                try expect(0x3a, "expected ':'")
                gap()
                var ty = StxType.none
                if let f = try lastSymbol() { try entryComment(f); t.entries.append(.method(d, .none, f)); continue }
                if accept(word: "nil") { t.entries.append(.method(d, .none, .none)); continue }
                ty = try type()
                try expect(0x3a, "expected ':'")
                if accept(word: "nil") { t.entries.append(.method(d, ty, .none)) }
                else { t.entries.append(.method(d, ty, try functionEntry())) }
            } else if accept(word: "associated_type") {
                let n = try word()
                try expect(0x3a, "expected ':'")
                t.entries.append(.associatedType(n, try type()))
            } else if accept(word: "associated_conformance") || accept(word: "associated_type_protocol") {
                try expect(0x28, "expected '('")
                var names = [try word()]
                while c == 0x2e { pos &+= 1; names.append(try word()) }
                try expect(0x3a, "expected ':'")
                let q = try word()
                try expect(0x29, "expected ')'")
                try expect(0x3a, "expected ':'")
                let (conf, ty) = try conformanceOrType()
                t.entries.append(.associatedConformance(names, q, conf, ty))
            } else if accept(word: "base_protocol") {
                let n = try word()
                try expect(0x3a, "expected ':'")
                t.entries.append(.baseProtocol(n, try conformance()))
            } else if accept(word: "conditional_conformance") {
                try expect(0x28, "expected '('")
                let ty = try type()
                try expect(0x3a, "expected ':'")
                let q = try word()
                try expect(0x29, "expected ')'")
                try expect(0x3a, "expected ':'")
                let (conf, dependent) = try conformanceOrType()
                t.entries.append(.conditionalConformance(ty, q, conf, dependent))
            } else if accept(word: "no_default") { t.entries.append(.noDefault) }
            else { throw error("unknown witness table entry") }
        }
    }

    private func differentiabilityWitness() throws(StxError) -> StxDifferentiabilityWitness {
        var w = StxDifferentiabilityWitness()
        w.linkage = try linkage()
        w.attributes = try attributeList()
        gap()
        if c == 0x3c { w.signature = try genericSignature() }
        w.original = try symbol()
        try expect(0x3a, "expected ':'")
        w.type = try silType().type
        let save = pos
        gap()
        guard c == 0x7b else { pos = save; return w }
        pos &+= 1
        var ds: [(kind: StxName, function: StxName, type: StxType)] = []
        while true {
            skip()
            if c == 0x7d { pos &+= 1; break }
            let k = try word()
            try expect(0x3a, "expected ':'")
            let f = try symbol()
            try expect(0x3a, "expected ':'")
            ds.append((k, f, try silType().type))
        }
        w.derivatives = ds
        return w
    }

    private func coverageMap() throws(StxError) -> StxCoverageMap {
        var m = StxCoverageMap()
        m.file = try string()
        m.name = try string()
        m.pgoName = try string()
        gap()
        let s = pos
        _ = try number()
        m.hash = try name(s, pos)
        try expect(0x7b, "expected '{'")
        try entryComment(m.name)
        while true {
            skip()
            if c == 0x7d { pos &+= 1; return m }
            let a = try index()
            try expect(0x3a, "expected ':'")
            let b = try index()
            try expect("->", "expected '->'")
            let d = try index()
            try expect(0x3a, "expected ':'")
            let e = try index()
            try expect(0x3a, "expected ':'")
            gap()
            let from = pos
            line()
            var to = pos
            while to > from && p[to - 1] == 0x20 { to -= 1 }
            m.regions.append(.init(startLine: a, startColumn: b, endLine: d, endColumn: e, counter: try name(from, to)))
        }
    }

    private func scope() throws(StxError) -> StxScope {
        var s = StxScope(id: try index())
        try expect(0x7b, "expected '{'")
        if accept(word: "loc") { try location(&s.loc) }
        try expect(word: "parent", "expected 'parent'")
        gap()
        if Self.isDigit(c) { s.parentScope = try index() } else {
            s.parentFunction = try symbol()
            try expect(0x3a, "expected ':'")
            s.parentType = try silType().type
        }
        if accept(word: "inlined_at") { s.inlinedAt = try index() + 1 }
        try expect(0x7d, "expected '}'")
        return s
    }

    // MARK: key paths

    /// `@f : $T` as .symbol .type.
    private func functionReference(_ body: StxBody) throws(StxError) {
        body.args.append(StxArg(.symbol, try symbol().id))
        try expect(0x3a, "expected ':'")
        body.args.append(StxArg(.type, try silType().bits))
    }

    /// `[<sig> ](objc "x"; root $T; component; ...)[ <A>][ (%1, %2)]`
    func keyPathPattern(_ body: StxBody) throws(StxError) {
        gap()
        if c == 0x3c { body.args.append(StxArg(.astType, try genericSignature().id)) }
        try expect(0x28, "expected '('")
        if accept(word: "objc") {
            body.args.append(StxArg(.string, try string().id))
            try expect(0x3b, "expected ';'")
        }
        try expect(word: "root", "expected 'root'")
        body.args.append(StxArg(.type, try silType().bits))
        while accept(0x3b) { try keyPathComponent(body) }
        try expect(0x29, "expected ')'")
        try typeArguments(body)
        let save = pos
        gap()
        guard c == 0x28 else { pos = save; return }
        pos &+= 1
        try values(body, typed: true)
        try expect(0x29, "expected ')'")
    }

    /// The component's name (.word), then what it has, in this order:
    ///   stored_property     .decl .type
    ///   tuple_element       .int .type
    ///   optional_*          .type
    ///   gettable_property,  .type; the id: .decl .astType (a method), .symbol
    ///   settable_property   .type (a function) or .defaultCase .decl (a
    ///                       property); getter .symbol .type; setter .symbol
    ///                       .type; .indices(n), n * (.int .type .type), equals
    ///                       .symbol .type, hash .symbol .type;
    ///                       .word("external")(n) .decl n * .typeArgument
    func keyPathComponent(_ body: StxBody) throws(StxError) {
        let start = pos
        let kind = try word("expected a key path component"), w = ctx.words
        body.args.append(StxArg(.word, kind.id))
        if kind == w.stored_property {
            body.args.append(StxArg(.decl, try declRef().id))
            try expect(0x3a, "expected ':'")
            body.args.append(StxArg(.type, try silType().bits))
            return
        }
        if kind == w.tuple_element {
            try expect(0x23, "expected '#'")
            body.args.append(StxArg(int: Int64(try index())))
            try expect(0x3a, "expected ':'")
            body.args.append(StxArg(.type, try silType().bits))
            return
        }
        guard kind == w.gettable_property || kind == w.settable_property else {
            guard ctx.bytes(kind).starts(with: [0x6f, 0x70, 0x74, 0x69, 0x6f, 0x6e, 0x61, 0x6c, 0x5f]) else {
                throw error("unknown key path component", at: start)
            }
            try expect(0x3a, "expected ':'")
            body.args.append(StxArg(.type, try silType().bits))
            return
        }
        body.args.append(StxArg(.type, try silType().bits))
        try expect(0x2c, "expected ','")
        try expect(word: "id", "expected 'id'")
        gap()
        if c == 0x23 && at(1) == 0x23 {
            pos &+= 1
            body.args.append(StxArg(.defaultCase))
            body.args.append(StxArg(.decl, try declRef().id))
        } else if c == 0x23 {
            body.args.append(StxArg(.decl, try declRef().id))
            try expect(0x3a, "expected ':'")
            body.args.append(StxArg(.astType, try type().id))
        } else { try functionReference(body) }
        try expect(0x2c, "expected ','")
        try expect(word: "getter", "expected 'getter'")
        try functionReference(body)
        while accept(0x2c) {
            if accept(word: "setter") { try functionReference(body) }
            else if accept(word: "indices") {
                try expect(0x5b, "expected '['")
                let slot = body.args.count
                body.args.append(StxArg(.indices))
                var n = 0
                repeat {
                    try expect("%$", "expected '%$'")
                    body.args.append(StxArg(int: Int64(try index())))
                    try expect(0x3a, "expected ':'")
                    body.args.append(StxArg(.type, try silType().bits))
                    try expect(0x3a, "expected ':'")
                    body.args.append(StxArg(.type, try silType().bits))
                    n += 1
                    if n > 0xffff { throw error("too many indices") }
                } while accept(0x2c)
                body.args[slot].flags = UInt16(n)
                try expect(0x5d, "expected ']'")
                try expect(0x2c, "expected ','")
                try expect(word: "indices_equals", "expected 'indices_equals'")
                try functionReference(body)
                try expect(0x2c, "expected ','")
                try expect(word: "indices_hash", "expected 'indices_hash'")
                try functionReference(body)
            } else {
                try expect(word: "external", "expected 'external'")
                let slot = body.args.count
                body.args.append(StxArg(.word, w.external.id))
                body.args.append(StxArg(.decl, try declRef().id))
                try typeArguments(body)
                let n = body.args.count - slot - 2
                if n > 0xffff { throw error("too many arguments") }
                body.args[slot].flags = UInt16(n)
            }
        }
    }

    // MARK: Swift declarations

    /// The number of the line, counted from the last one that was asked for.
    private func line(at end: Int) -> Int {
        if end < countedTo.pos || countedTo.line < baseLine { countedTo = (0, baseLine) }
        for i in countedTo.pos ..< end where p[i] == 10 { countedTo.line += 1 }
        countedTo.pos = end
        return countedTo.line
    }

    /// The text of the Swift declaration that starts here. In printed SIL the
    /// reader has cut the buffer to one item, so it is the rest of it.
    private func declarationText() throws(StxError) -> [UInt8] {
        let start = pos
        if recordsLines { declarationLines.append(line(at: pos)) }
        if printed {
            var e = end
            while e > start && p[e - 1] == 10 { e -= 1 }
            pos = end
            return Array(UnsafeBufferPointer(start: p + start, count: e - start))
        }
        // It ends where, outside brackets, a line starts another item after
        // the keyword of this one has been seen.
        var depth = 0, seen = false, last = start
        while pos < end {
            let ch = p[pos]
            if ch == 0x2f && (at(1) == 0x2f || at(1) == 0x2a) { if at(1) == 0x2f { line() } else { blockComment() }; continue }
            if ch == 10 || ch == 0x20 || ch == 9 || ch == 13 || ch == 0x3b {
                pos &+= 1
                if ch == 10 && depth == 0 && seen {
                    space()
                    if startsItem() { break }
                }
                continue
            }
            if ch == 0x22 {
                if looking(at: "\"\"\"") {
                    pos &+= 3
                    while pos < end && !looking(at: "\"\"\"") { pos &+= p[pos] == 0x5c ? 2 : 1 }
                    pos = min(pos &+ 3, end)
                } else { _ = try string() }
                last = pos
                continue
            }
            if Self.isIdent(ch) {
                let s = pos
                while pos < end && Self.isIdent(p[pos]) { pos &+= 1 }
                if depth == 0 && Self.isDeclKeyword(UnsafeBufferPointer(start: p + s, count: pos - s)) { seen = true }
                last = pos
                continue
            }
            if ch == 0x23 && depth == 0 && !seen { seen = true }        // #if, #endif
            if ch == 0x28 || ch == 0x5b || ch == 0x7b { depth += 1 }
            if ch == 0x29 || ch == 0x5d || ch == 0x7d { depth -= 1; if depth < 0 { throw error("unbalanced bracket") } }
            pos &+= 1
            last = pos
        }
        if depth != 0 { throw error("unterminated declaration", at: start) }
        if !seen { throw error("expected a declaration", at: start) }
        return Array(UnsafeBufferPointer(start: p + start, count: last - start))
    }

    private func startsItem() -> Bool {
        if pos >= end || c == 0x40 || c == 0x23 { return true }
        guard atWord else { return false }
        if looking(at: "sil"), at(3) == 0x5f || !Self.isIdent(at(3)) { return true }
        var i = pos
        while i < end && Self.isIdent(p[i]) { i &+= 1 }
        let w = UnsafeBufferPointer(start: p + pos, count: i - pos)
        return Self.isDeclKeyword(w) || Self.isModifier(w)
    }

    private static func isOne(_ w: UnsafeBufferPointer<UInt8>, of list: [StaticString]) -> Bool {
        for s in list where s.utf8CodeUnitCount == w.count
            && w.elementsEqual(UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount)) { return true }
        return false
    }

    private static let declKeywords: [StaticString] = ["struct", "class", "enum", "protocol", "extension", "func", "var", "let",
        "typealias", "actor", "import", "operator", "precedencegroup", "init", "subscript", "macro"]
    private static let modifiers: [StaticString] = ["public", "private", "fileprivate", "internal", "open", "package", "final",
        "indirect", "static", "infix", "prefix", "postfix", "nonisolated", "distributed", "dynamic", "weak", "unowned", "lazy",
        "borrowing", "consuming", "mutating"]
    static func isDeclKeyword(_ w: UnsafeBufferPointer<UInt8>) -> Bool { isOne(w, of: declKeywords) }
    static func isModifier(_ w: UnsafeBufferPointer<UInt8>) -> Bool { isOne(w, of: modifiers) }
}
