// The types that a program's SIL reaches, resolved through the declarations in
// the headers of its own SIL and the stdlib's.

/// Reads a file's items. False if it can't be read.
func eachItem(_ ctx: StxContext, _ path: String, _ body: (StxItem) -> Bool) -> Bool {
    guard let f = path.hasSuffix(".zst") ? host_popen("zstd -dcq '\(path)' 2>/dev/null") : fopen(path, "rb") else { return false }
    defer { if path.hasSuffix(".zst") { _ = host_pclose(f) } else { fclose(f) } }
    let r = StxReader(ctx, mode: .printed) { Int(fread($0.baseAddress, 1, $0.count, f)) }
    do { while let i = try r.next() { if !body(i) { break } } } catch {
        print("  \(path):\(error.line):\(error.column): \(error.message)")
        return false
    }
    return true
}

struct ReachedTypes {
    /// The types the SIL mentions, then those their fields and cases mention.
    var mentioned = 0, all = 0, structs = 0, enums = 0, classes = 0, other = 0
    var trivial = 0, nontrivial = 0
    /// Names no declaration was found for; types with no answer to triviality.
    var unresolved: [String] = [], unknown: [String] = []
}

func reach(_ table: StxTypeTable, _ roots: [StxType]) -> ReachedTypes {
    let ctx = table.ctx
    var r = ReachedTypes(), seen: Set<StxType> = [], work: [StxType] = []
    func visit(_ t: StxType) { let c = table.canonical(t); if !c.isNone && seen.insert(c).inserted { work.append(c) } }
    for t in roots { visit(t) }
    r.mentioned = seen.count
    while let t = work.popLast() {
        r.all += 1
        switch table.triviality(t) {
        case .trivial: r.trivial += 1
        case .nontrivial: r.nontrivial += 1
        case .unknown: r.unknown.append(ctx.text(t))
        }
        if let f = ctx.functionType(t) {
            r.other += 1
            if f.signature.isNone && f.substitutedSignature.isNone {
                for p in f.parameters + f.results + f.yields { visit(p.type) }
                if let e = f.error { visit(e.type) }
            }
            for s in f.substitutions { visit(s) }
            continue
        }
        let n = ctx[t]
        switch n.kind {
        case .name, .member:
            if let d = table.decl(t), let m = table.members(t) {
                switch d.kind { case .struct: r.structs += 1; case .enum: r.enums += 1; default: r.classes += 1 }
                for f in m.fields { visit(f.type) }
                for c in m.cases { visit(c.payload) }
            } else if table.isExistential(t) { r.other += 1
            } else if n.kind == .member && ctx.elem(t, 0).type == ctx.internType(.name, name: ctx.words.Builtin) { r.other += 1
            } else { r.unresolved.append(ctx.text(t)) }
        case .tuple: r.other += 1; for e in ctx.elems(t) { visit(e.type) }
        case .attributed: r.other += 1; visit(ctx.elem(t, 0).type)
        default: r.other += 1
        }
    }
    return r
}

/// The type of every value, function and global of the code that will be
/// lowered: the functions that aren't generic.
func mentionedTypes(_ ctx: StxContext, _ item: StxItem, _ out: inout Set<StxType>) {
    func body(_ b: StxBody) {
        for a in b.blockArgs { out.insert(a.type.type) }
        for a in b.args {
            if a.kind == .type { out.insert(StxSILType(bits: a.a).type) }
            if a.kind == .value && a.b != 0 { out.insert(StxSILType(bits: a.b).type) }
        }
    }
    switch item {
    case .function(let f):
        guard let b = f.body, let t = ctx.functionType(f.type), t.signature.isNone else { return }
        out.insert(f.type)
        body(b)
    case .global(let g): out.insert(g.type.type); if let b = g.initializer { body(b) }
    default: break
    }
}

/// `list`: the stdlib's SIL, then programs' SIL, comma-separated.
/// `complete`: every type must be found.
func typeTables(_ t: Tests, _ list: String, complete: Bool = false) {
    let paths = list.split(separator: ",").map { String($0) }
    for path in paths.dropFirst() {
        let start = hostMillis()
        let ctx = StxContext(), table = StxTypeTable(ctx)
        var started = false
        _ = eachItem(ctx, paths[0]) { i in
            switch i {
            case .declaration(let text): started = true; table.add(text); return true
            default: return !started
            }
        }
        table.addShims()
        table.endLibrary()
        let library = table.decls.count
        var types: Set<StxType> = []
        t.check(eachItem(ctx, path) { i in
            if case .declaration(let text) = i { table.add(text) } else { mentionedTypes(ctx, i, &types) }
            return true
        }, "read \(path)")
        let roots = types.sorted { $0.id < $1.id }
        let r = reach(table, roots)
        print("  \(path): \(library) stdlib types, \(table.decls.count - library) of its own; \(table.duplicates) duplicates, \(table.unread) lines not read")
        print("    \(r.mentioned) types mentioned, \(r.all) reached: \(r.structs) structs, \(r.enums) enums, \(r.classes) classes, \(r.other) other; "
            + "\(r.trivial) trivial, \(r.nontrivial) not, \(r.unknown.count) unknown; \(r.unresolved.count) unresolved; \(hostMillis() - start) ms")
        for d in table.decls where d.isDuplicate { print("      declared twice: \(ctx.string(d.path))") }
        for n in table.shadowed { print("      also in the stdlib: \(ctx.string(n))") }
        if complete { t.check(r.unresolved.isEmpty && r.unknown.isEmpty && table.unread == 0 && r.structs > 50, "a complete type table for \(path)") }
        for x in r.unresolved.prefix(40) { print("      unresolved: \(x)") }
        for x in r.unknown.prefix(10) { print("      unknown: \(x)") }
    }
}
