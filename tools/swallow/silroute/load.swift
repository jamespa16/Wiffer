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

/// `@_rawLayout(like: T...) struct S<..., T, ...>` in a printed header, where siltext keeps
/// only that there is a raw layout: T's number, by path.
func slrRawLayouts(_ text: [UInt8], into out: inout [String: Int]) {
    let mark = Array("@_rawLayout(like: ".utf8)
    for line in text.split(separator: 10) where line.first == 0x40 && line.count > mark.count {
        guard let at = (0 ... line.count - mark.count).first(where: { line[(line.startIndex + $0)...].starts(with: mark) }) else { continue }
        let like = Array(line[(line.startIndex + at + mark.count)...].prefix { $0 != 0x2c && $0 != 0x29 })
        let words = line.split(separator: 32)
        guard let k = words.firstIndex(where: { $0.elementsEqual("struct".utf8) }), k + 1 < words.count, let open = words[k + 1].firstIndex(of: 0x3c) else { continue }
        let name = Array(words[k + 1][..<open])
        // `<A, B>`: the parameters, without what is said about them.
        var rest = Array(line[open...].dropFirst().prefix { $0 != 0x3e }), n = 0
        while !rest.isEmpty {
            let p = rest.prefix { $0 != 0x2c }
            if p.drop(while: { $0 == 0x20 }).prefix(while: { $0 != 0x20 && $0 != 0x3a }).elementsEqual(like) { out[String(decoding: name, as: UTF8.self)] = n }
            rest.removeFirst(min(rest.count, p.count + 1)); n += 1
        }
    }
}

/// The declarations without the default values of enum payloads (`case run(String? = nil)`),
/// at which siltext gives the whole case up.
func slrWithoutDefaults(_ text: [UInt8]) -> [UInt8] {
    var out: [UInt8] = []
    out.reserveCapacity(text.count)
    for line in text.split(separator: 10, omittingEmptySubsequences: false) {
        let words = line.split(separator: 32, maxSplits: 3)
        if !words.prefix(2).contains(where: { $0.elementsEqual("case".utf8) }) || !line.contains(0x3d) { out += line; out.append(10); continue }
        var depth = 0, skipping: Int? = nil, quoted = false, last: UInt8 = 0
        for c in line {
            if c == 0x22 && last != 0x5c { quoted.toggle() }
            if !quoted {
                if c == 0x29 || c == 0x5d { depth -= 1 }
                if let d = skipping, depth < d || (c == 0x2c && depth == d) { skipping = nil }
                if c == 0x3d && last == 0x20 && skipping == nil { skipping = depth }
                if c == 0x28 || c == 0x5b { depth += 1 }
            }
            if skipping == nil { out.append(c) }
            last = c
        }
        out.append(10)
    }
    return out
}

final class SlrProgram {
    let loader: SldLoader
    let layouts: SlwLayouts
    var functions: [(text: StxFunction, function: Function)] = []
    private var texts: [SwiftObject: StxFunction] = [:]
    var problems = SlrTally()
    let context: NsilContext

    init?(library: String, sil: String, modules: [String] = []) {
        guard let lib = hostReadFile(library) else { print("can't read \(library)"); return nil }
        let isPacked = sil.hasSuffix(".zst")
        guard let file = isPacked ? host_popen("zstd -dc '\(sil)'") : fopen(sil, "rb") else { print("can't read \(sil)"); return nil }
        defer { if isPacked { _ = host_pclose(file) } else { fclose(file) } }
        let ctx = StxContext()
        let types = StxTypeTable(ctx)
        types.add(lib)
        types.addShims()
        types.endLibrary()
        var alignments: [String: Int] = [:], rawLayouts: [String: Int] = [:]
        slrAlignments(lib, into: &alignments); slrRawLayouts(lib, into: &rawLayouts)
        for m in modules {
            guard let text = hostReadFile(m) else { print("can't read \(m)"); return nil }
            let r = StxReader(ctx, text, mode: .printed)
            do throws(StxError) {
                while let i = try r.next() { if case .declaration(let d) = i { types.add(slrWithoutDefaults(d)); slrAlignments(d, into: &alignments); slrRawLayouts(d, into: &rawLayouts) } }
            } catch { print("\(m): \(error.message)"); return nil }
        }
        let reader = StxReader(ctx, mode: .printed) { Int(fread($0.baseAddress, 1, $0.count, file)) }
        var items: [StxItem] = []
        do throws(StxError) {
            while let i = try reader.next() {
                if case .declaration(let d) = i { types.add(slrWithoutDefaults(d)); slrAlignments(d, into: &alignments); slrRawLayouts(d, into: &rawLayouts) } else { items.append(i) }
            }
        } catch {
            print("\(sil): \(error.message)")
            return nil
        }
        // Types that are declared in functions: the printer leaves them out.
        let name = sil.split(separator: "/").last.map { String($0.prefix { $0 != "." }) } ?? ""
        if let local = hostReadFile("tools/swallow/silcorpus/local/\(name).decls") { types.add(local) }
        let l = SldLoader(types)
        loader = l
        layouts = SlwLayouts(l.ast)
        context = NsilContext(l.module)
        layouts.declInfo = { d in
            let path = slrPath(d)
            return SlwDeclInfo(alignment: alignments[path] ?? 0, isC: path == "_SwiftArrayBodyStorage" || path == "_SwiftHashingParameters", rawLayoutParameter: rawLayouts[path])
        }
        for phase in 0 ..< SldLoader.phases {
            for i in items where SldLoader.phase(i) == phase {
                if case .function(let f) = i {
                    attempt { () throws(SldError) in
                        let r = try l.declare(f)
                        functions.append((f, r))
                        if f.body != nil { texts[SwiftObject(r)] = f }
                    }
                } else { attempt { () throws(SldError) in try l.load(i) } }
            }
        }
    }

    func attempt(_ what: () throws(SldError) -> Void) {
        do throws(SldError) { try what() } catch {
            problems.add(error.message, error.item.isEmpty ? "" : "@" + loader.ctx.string(error.item))
        }
    }

    /// The functions with a body in the file.
    var defined: [Function] { functions.compactMap { $0.text.body == nil ? nil : $0.function } }

    /// One body at a time: all of a large program's don't fit.
    func load(_ f: Function) -> Bool {
        guard let text = texts[SwiftObject(f)] else { return false }
        var ok = false
        attempt { () throws(SldError) in try loader.loadBody(text, f); ok = true }
        return ok
    }
    func drop(_ f: Function) {
        loader.module.eraseBody(f)
        loader.module.flushDeleted()
    }

    /// Calls `body` with each function that has a body, which is gone afterwards.
    func eachBody(_ body: (Function) -> Void) {
        for f in defined where load(f) { body(f); drop(f) }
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
