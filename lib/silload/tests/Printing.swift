// Prints what was loaded and compares the text with that of siltext's model.

struct PrintStats {
    var items = 0, equal = 0, lines = 0, differing = 0
    /// By kind of line, with an example of both.
    var causes: [String: (count: Int, example: String)] = [:]
    /// The functions among the items that differ.
    var different: [String] = []
}

/// The first word that says what a line is.
private func kind(_ l: ArraySlice<UInt8>) -> String {
    let words = l.split(separator: 0x20)
    guard let first = words.first else { return "empty" }
    var k = 0
    if first.first == 0x25 || first.first == 0x28 { while k < words.count, !words[k].elementsEqual([0x3d]) { k += 1 }; k += 1 }
    return k < words.count ? String(decoding: words[k].prefix(40), as: UTF8.self) : "?"
}

func compare(_ want: [UInt8], _ have: [UInt8], _ name: String, _ s: inout PrintStats) {
    s.items += 1
    let a = want.split(separator: 10, omittingEmptySubsequences: false), b = have.split(separator: 10, omittingEmptySubsequences: false)
    s.lines += a.count
    if want == have { s.equal += 1; return }
    s.different.append(name)
    var n = 0
    if a.count != b.count { s.causes["number of lines", default: (0, "\(name): \(a.count), not \(b.count)")].count += 1 }
    for i in 0 ..< min(a.count, b.count) where a[i] != b[i] {
        n += 1
        let k = kind(a[i])
        if s.causes[k] == nil {
            s.causes[k] = (0, "\(name)\n        " + String(decoding: a[i].prefix(1500), as: UTF8.self) + "\n        " + String(decoding: b[i].prefix(1500), as: UTF8.self))
        }
        s.causes[k]!.count += 1
        if a.count != b.count { break }
    }
    s.differing += max(n, 1)
}

/// No `T?`, `[T]`, type aliases, labels, `@escaping` and `T...`, anywhere.
func withoutSugar(_ t: StxType, _ table: StxTypeTable, keepsParens: Bool = false) -> StxType {
    let ctx = table.ctx
    var t = t
    func isSugar(_ t: StxType) -> Bool {
        let n = ctx[t]
        switch n.kind {
        case .optional, .implicitlyUnwrapped, .array, .dictionary, .inlineArray, .name, .member: return true
        case .tuple: return n.count == 1 && ctx.elem(t, 0).label.isEmpty && !keepsParens
        case .attributed: let s = ctx.string(n.name); return s == "autoclosure"
        default: return false
        }
    }
    while isSugar(t) {
        let u = ctx[t].kind == .attributed ? ctx.elem(t, 0).type : table.canonical(t)
        if u == t { break }
        t = u
    }
    let n = ctx[t]
    if n.count == 0 || n.kind == .declRef { return t }
    var es = Array(ctx.elems(t))
    for i in es.indices where !es[i].type.isNone {
        if n.kind == .function && ctx[es[i].type].kind == .tuple && (i == 0 || i == es.count - 2 && n.flags & StxTypeFlags.yields != 0) {
            // A list of parameters.
            es[i].type = ctx.internType(.tuple, ctx.elems(es[i].type).map { e in
                // `Int...` is an array.
                StxTypeElem(withoutSugar(e.flags & StxElemFlags.variadic != 0 ? ctx.internType(.array, [StxTypeElem(e.type)]) : e.type, table))
            }[...])
        } else { es[i].type = withoutSugar(es[i].type, table, keepsParens: n.kind == .metatype || n.kind == .member) }
    }
    return ctx.internType(n.kind, flags: n.flags, name: n.name, es[...])
}

/// The original with what NativeSIL doesn't keep (lib/silload/README.md) taken away: sugar
/// in the interface types of members, and an alloc_stack's type where the variable repeats it
/// (swiftc prints that for an InlineArray; upstream's reader drops it like ours).
func withoutSugar(_ item: StxItem, _ table: StxTypeTable) -> StxItem {
    func desugared(_ t: StxType) -> StxType { withoutSugar(t, table) }
    func desugared(_ c: StxConformance) -> StxConformance {
        var c = c
        for i in c.steps.indices { c.steps[i].type = desugared(c.steps[i].type) }
        c.type = desugared(c.type)
        return c
    }
    switch item {
    case .function(let f):
        guard let b = f.body else { break }
        for i in b.insts {
            switch i.op {
            case .class_method, .super_method, .objc_method, .objc_super_method, .com_method, .witness_method: break
            case .alloc_stack:
                var own = StxType.none
                for a in b.args[Int(i.firstArg) ..< Int(i.firstArg + i.argCount)] {
                    if a.kind == .type { own = StxSILType(bits: a.a).type }
                    if a.kind == .debugVariable, b.debugVariables[Int(a.a)].type == own { b.debugVariables[Int(a.a)].type = .none }
                }
                continue
            default: continue
            }
            for k in Int(i.firstArg) ..< Int(i.firstArg + i.argCount) where b.args[k].kind == .astType { b.args[k].a = desugared(StxType(id: b.args[k].a)).id }
        }
    case .vtable(let t): for i in t.entries.indices where !t.entries[i].type.isNone { t.entries[i].type = desugared(t.entries[i].type) }
    case .witnessTable(let t):
        for i in t.entries.indices {
            switch t.entries[i] {
            case .method(let d, let u, let f) where !u.isNone: t.entries[i] = .method(d, desugared(u), f)
            case .associatedConformance(let path, let p, let c?, let u): t.entries[i] = .associatedConformance(path, p, desugared(c), u)
            default: break
            }
        }
    default: break
    }
    return item
}

/// Item by item. If something could not be loaded, by the first line of each, so that what
/// is missing is one difference.
func compareItems(_ want: [[UInt8]], _ have: [[UInt8]], _ name: String, _ s: inout PrintStats) {
    if want.count == have.count {
        for (a, b) in zip(want, have) { compare(a, b, name, &s) }
        return
    }
    func head(_ t: [UInt8]) -> [UInt8] { Array(t.split(separator: 10, maxSplits: 1).first ?? []) }
    var places: [[UInt8]: ArraySlice<Int>] = [:]
    for (i, b) in have.enumerated() { places[head(b), default: []].append(i) }
    for a in want {
        guard let j = places[head(a)]?.popFirst() else {
            s.items += 1; s.differing += 1
            s.causes["item missing", default: (0, "\(name): " + String(decoding: head(a).prefix(300), as: UTF8.self))].count += 1
            continue
        }
        compare(a, have[j], name, &s)
    }
    for (h, l) in places where !l.isEmpty {
        s.items += l.count; s.differing += l.count
        s.causes["item not in the original", default: (0, "\(name): " + String(decoding: h.prefix(300), as: UTF8.self))].count += l.count
    }
}

/// In the witnesses of Error's conformance to itself, `...TS`, upstream has the protocol as a
/// type of its own. Its reader makes `any Error` of it as well.
func withoutBareError(_ ctx: StxContext, _ f: StxFunction, _ text: [UInt8]) -> [UInt8] {
    if !ctx.bytes(f.name).suffix(2).elementsEqual("TS".utf8) { return text }
    var out: [UInt8] = []
    for l in text.split(separator: 10, omittingEmptySubsequences: false) {
        if !out.isEmpty { out.append(10) }
        for (k, w) in l.split(separator: 0x20, omittingEmptySubsequences: false).enumerated() {
            if k > 0 { out.append(0x20) }
            if w.starts(with: "$*Error".utf8) { out += "$*any Error".utf8; out += w.dropFirst(7) }
            else if w.elementsEqual("Error)".utf8), out.suffix(15).elementsEqual("@in_guaranteed ".utf8) { out += "any Error)".utf8 }
            else { out += w }
        }
    }
    return out
}

func itemText(_ ctx: StxContext, _ i: StxItem) -> [UInt8] {
    let p = StxPrinter(ctx)
    p.print(i)
    return p.out.bytes
}

func report(_ s: PrintStats) {
    if s.items == 0 { return }
    print("  \(s.equal) of \(s.items) items print equal; \(s.differing) of \(s.lines) lines differ")
    for (k, v) in s.causes.sorted(by: { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }).prefix(60) {
        print("    \(v.count)  \(k)   e.g. \(v.example)")
    }
}
