// A SIL file and the standard library's declarations, loaded into NativeSIL.

/// What went wrong, each cause once, with a count and one example.
struct SlrTally {
    var causes: [String: (count: Int, example: String)] = [:]
    var total = 0
    mutating func add(_ cause: String, _ example: String) {
        total += 1
        causes[cause, default: (0, example)].count += 1
    }
    func report(_ title: String, limit: Int = 60) {
        if total == 0 { return }
        print("\(title): \(total) of \(causes.count) kinds")
        let all = causes.sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
        for (k, v) in all.prefix(limit) { print("  \(v.count)  \(k)   e.g. \(v.example)") }
    }
}

/// `@_alignment(n)` in a printed header, which siltext drops: by path.
func slrAlignments(_ text: [UInt8], into out: inout [String: Int]) {
    let mark = Array("@_alignment(".utf8)
    var outer: [UInt8] = []
    for line in text.split(separator: 10) {
        guard let first = line.first else { continue }
        let words = line.split(separator: 32)
        func name(after keywords: [String]) -> [UInt8]? {
            for (i, w) in words.enumerated() where i + 1 < words.count {
                for k in keywords where w.elementsEqual(k.utf8) { return Array(words[i + 1].prefix { $0 != 0x3c && $0 != 0x3a && $0 != 0x7b }) }
            }
            return nil
        }
        if first != 32, let n = name(after: ["extension", "struct", "enum", "class"]) { outer = n }
        guard line.count > mark.count, let at = (0 ... line.count - mark.count).first(where: { line[(line.startIndex + $0)...].starts(with: mark) }),
              let n = name(after: ["struct"]) else { continue }
        var v = 0
        for c in line[(line.startIndex + at + mark.count)...] { if c < 0x30 || c > 0x39 || v > 4096 { break }; v = v * 10 + Int(c - 0x30) }
        out[String(decoding: first == 32 ? outer + [0x2e] + n : n, as: UTF8.self)] = v
    }
}

final class SlrProgram {
    let loader: SldLoader
    let layouts: SlwLayouts
    var functions: [(text: StxFunction, function: Function)] = []
    var problems = SlrTally()
    let context: NsilContext

    init?(library: String, sil: String) {
        guard let lib = hostReadFile(library) else { print("can't read \(library)"); return nil }
        guard let text = hostReadFile(sil) else { print("can't read \(sil)"); return nil }
        let ctx = StxContext()
        let types = StxTypeTable(ctx)
        types.add(lib)
        types.addShims()
        types.endLibrary()
        let reader = StxReader(ctx, text, mode: .printed)
        var items: [StxItem] = []
        do throws(StxError) { while let i = try reader.next() { items.append(i) } } catch {
            print("\(sil): \(error.message)")
            return nil
        }
        for i in items { if case .declaration(let d) = i { types.add(d) } }
        let l = SldLoader(types)
        loader = l
        layouts = SlwLayouts(l.ast)
        context = NsilContext(l.module)
        var alignments: [String: Int] = [:]
        slrAlignments(lib, into: &alignments)
        for i in items { if case .declaration(let d) = i { slrAlignments(d, into: &alignments) } }
        layouts.declInfo = { d in
            let path = slrPath(d)
            return SlwDeclInfo(alignment: alignments[path] ?? 0, isC: path == "_SwiftArrayBodyStorage" || path == "_SwiftHashingParameters")
        }
        for i in items {
            switch i {
            case .function(let f): attempt { () throws(SldError) in functions.append((f, try l.declare(f))) }
            case .vtable, .witnessTable, .moveOnlyDeinit: break
            default: attempt { () throws(SldError) in try l.load(i) }
            }
        }
        for i in items {
            switch i {
            case .vtable, .witnessTable, .moveOnlyDeinit: attempt { () throws(SldError) in try l.load(i) }
            default: break
            }
        }
    }

    func attempt(_ what: () throws(SldError) -> Void) {
        do throws(SldError) { try what() } catch {
            problems.add(error.message, error.item.isEmpty ? "" : "@" + loader.ctx.string(error.item))
        }
    }

    /// All of them, to stay.
    func loadBodies() {
        for (text, f) in functions where text.body != nil {
            var ok = false
            attempt { () throws(SldError) in try loader.loadBody(text, f); ok = true }
            // Half a body is none.
            if !ok { loader.module.eraseBody(f); loader.module.flushDeleted() }
        }
    }

    /// Calls `body` with each function that has a body, which is gone afterwards.
    func eachBody(_ body: (Function) -> Void) {
        for (text, f) in functions where text.body != nil {
            var ok = false
            attempt { () throws(SldError) in try loader.loadBody(text, f); ok = true }
            if ok { body(f) }
            loader.module.eraseBody(f)
            loader.module.flushDeleted()
        }
    }
}

/// The name with those of the types around it.
func slrPath(_ d: Decl) -> String {
    var r = String(d.nsilName), p = d.nsilParent
    for _ in 0 ..< 100 {
        guard let q = p?.getAs(Decl.self), !(q is ModuleDecl) else { break }
        r = String(q.nsilName) + "." + r
        p = q.nsilParent
    }
    return r
}
