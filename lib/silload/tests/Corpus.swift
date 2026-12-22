// SILLOAD_CORPUS=build/silcorpus: what tools/swallow/silcorpus wrote, loaded, verified and
// printed back. The big ones are hundreds of megabytes, so a file is read twice: for
// everything but bodies, and then one body at a time.

/// Every item of a file, decompressed by zstd if its name says so. False if it can't be read.
func eachItem(_ ctx: StxContext, _ path: String, _ s: inout LoadStats, _ body: (StxItem) -> Void) -> Bool {
    guard let f = path.hasSuffix(".zst") ? host_popen("zstd -dc '\(path)'") : fopen(path, "rb") else { return false }
    defer { if path.hasSuffix(".zst") { _ = host_pclose(f) } else { fclose(f) } }
    let r = StxReader(ctx, mode: .printed) { Int(fread($0.baseAddress, 1, $0.count, f)) }
    do { while let i = try r.next() { body(i) } } catch {
        s.fail("siltext: \(error.message)", "\(path):\(error.line)")
        return false
    }
    return true
}

/// `isLibrary`: the standard library itself, whose declarations are `declarations`.
func corpusFile(_ path: String, _ declarations: [UInt8], isLibrary: Bool = false, _ stats: inout LoadStats) {
    let ctx = StxContext(), types = stdlibTypes(ctx, declarations), name = String(path.split(separator: "/").last!)
    let verify = getenv("SILLOAD_NOVERIFY") == nil
    var s = stats, items: [StxItem] = [], hasBody = Set<StxName>(), hasScopes = false
    var before = 0
    for e in s.errors.values { before += e.count }
    s.files += 1
    let ok = eachItem(ctx, path, &s) { i in
        if case .function(let f) = i, f.body != nil { f.body = StxBody(); hasBody.insert(f.name) }
        if case .scope = i { hasScopes = true }
        if case .declaration(let d) = i { if !isLibrary { types.add(d) } } else { items.append(i) }
    }
    if hasBody.isEmpty { s.fail("no functions", path) }
    if !ok || hasBody.isEmpty { stats = s; return }
    // What the printed header leaves out: types that are declared in functions.
    if let local = hostReadFile("tools/swallow/silcorpus/local/\(name.split(separator: ".")[0]).decls") { types.add(local) }
    let l = SldLoader(types)
    corpusModule(l, path, name, items, hasBody, hasScopes, verify, before, &s)
    stats = s
    // Whoever holds a function must be gone by now.
    withExtendedLifetime(l) {}
}

@inline(never) private func corpusModule(_ l: SldLoader, _ path: String, _ name: String, _ all: [StxItem], _ hasBody: Set<StxName>, _ hasScopes: Bool, _ verify: Bool, _ before: Int, _ stats: inout LoadStats) {
    let ctx = l.ctx, types = l.table
    var s = stats
    defer { stats = s }
    var items = all
    func attempt(_ what: () throws(SldError) -> Void) -> Bool {
        do throws(SldError) { try what(); return true } catch {
            let at = error.item.isEmpty ? "" : " @\(ctx.string(error.item))" + (error.instruction >= 0 ? " %\(error.instruction)" : "")
            s.fail(generalized(error.message), name + at)
            return false
        }
    }
    var functions: [StxName: Function] = [:]
    for phase in 0 ..< SldLoader.phases {
        for i in items where SldLoader.phase(i) == phase {
            if case .function(let f) = i {
                s.functions += 1
                _ = attempt { () throws(SldError) in functions[f.name] = try l.declare(f) }
            } else { _ = attempt { () throws(SldError) in try l.load(i) } }
        }
    }
    s.bodies += hasBody.count
    let printer = SldPrinter(l)
    // Everything but bodies.
    func text(_ i: StxItem) -> [UInt8] {
        if case .function(let f) = i, hasBody.contains(f.name) { return Array("sil @".utf8) + Array(ctx.bytes(f.name)) }
        return itemText(ctx, i)
    }
    if !hasScopes {
        var have: [[UInt8]] = [], want: [[UInt8]] = []
        printer.each(debugInfo: false) { have.append(text($0)) }
        for i in items {
            switch i {
            case .stage, .imports, .declaration, .visibleDecls, .fileMap, .end: break
            default: want.append(text(withoutSugar(i, types)))
            }
        }
        compareItems(want, have, name, &s.printed)
    }
    items = []
    let context = NsilContext(l.module)
    _ = eachItem(ctx, path, &s) { i in
        guard case .function(let f) = i, let b = f.body, let r = functions[f.name] else { return }
        guard attempt({ () throws(SldError) in try l.loadBody(f, r) }) else { return }
        s.loaded += 1
        s.instructions += b.insts.count
        if !hasScopes {
            compare(withoutBareError(ctx, f, itemText(ctx, withoutSugar(i, types))), itemText(ctx, .function(printer.function(r))), name + " @" + ctx.string(f.name), &s.printed)
        }
        if verify {
            context.function = r
            let found = sldVerify(r, context, lifetimes: l.module.stage == .Raw ? .incomplete : .complete)
            if let e = found.first { s.rejected.append("\(name) @\(ctx.string(f.name)): \(e.message.replacing(10, by: 32))") } else { s.verified += 1 }
            for e in found { s.reject(e.step.name + ": " + generalized(e.message), "\(name) @\(ctx.string(f.name)): \(e.place)") }
        }
        l.module.eraseBody(r)
    }
    for e in l.problems { s.fail("layout: " + generalized(e.message), "\(name) \(ctx.string(e.item))") }
    for u in l.unknownTypes { s.unknownTypes[ctx.string(u), default: 0] += 1 }
    var after = 0
    for e in s.errors.values { after += e.count }
    if after == before { s.clean += 1 }
}

/// fixtures/corpus-known.txt: the functions that the verifier rejects or that print
/// differently, exactly these, each group with its reason in a comment.
func checkKnown(_ t: Tests, _ s: LoadStats, _ form: String, _ files: [String]) {
    guard let text = t.readFile("lib/silload/fixtures/corpus-known.txt") else { return }
    var expected: [String] = []
    for line in text.split(separator: 10) where line.first != 0x23 {
        let l = String(decoding: line, as: UTF8.self)
        // `rejected Swift.sil.zst @name: message`
        if files.contains(where: { $0.hasSuffix("/" + l.split(separator: " ")[1]) }) { expected.append(l) }
    }
    let have = s.rejected.map { "rejected " + $0 } + s.printed.different.map { "printed " + $0 }
    for x in have where !expected.contains(x) { t.check(false, form, x) }
    for x in expected where !have.contains(x) { t.check(false, "\(form): no longer true, take it out of corpus-known.txt", x) }
}

/// SILLOAD_FORMS=Osize,Raw: these only. A path of a file or directory works too.
func corpus(_ t: Tests, _ dir: String) {
    t.section("corpus")
    guard let declarations = hostReadFile("\(dir)/Stdlib/Swift.decls") else { t.check(false, "\(dir)/Stdlib/Swift.decls"); return }
    let forms = getenv("SILLOAD_FORMS").map { String(cString: $0) } ?? "Osize,Onone,Raw,Stdlib"
    for form in forms.split(separator: ",") {
        let at = form.contains("/") ? String(form) : "\(dir)/\(form)"
        // The small ones first.
        let paths = hostLines("find '\(at)' -name '*.sil.zst' -o -name '*.sil' | xargs ls -Sr")
        if paths.isEmpty { t.check(false, "\(form): no files") }
        var s = LoadStats()
        let start = hostMillis()
        for p in paths {
            host_guard_label("silload: \(p)")
            let from = hostMillis(), old = s
            corpusFile(p, declarations, isLibrary: p.hasSuffix("/Swift.sil.zst"), &s)
            print("  \(p.split(separator: "/").suffix(2).joined(separator: "/")): \(s.loaded - old.loaded) of \(s.bodies - old.bodies) bodies, \(s.instructions - old.instructions) instructions, \(s.verified - old.verified) verified; \(s.printed.equal - old.printed.equal) of \(s.printed.items - old.printed.items) items equal, \(s.printed.differing - old.printed.differing) of \(s.printed.lines - old.printed.lines) lines differ; \(hostMillis() - from) ms, peak \(host_peak_rss_mb()) MiB")
            // A new cause, when it is found and not after an hour.
            for (k, v) in s.errors where old.errors[k] == nil { print("    error: \(k): \(v.example)") }
            for (k, v) in s.verifier where old.verifier[k] == nil { print("    verifier: \(k): \(v.example)") }
            for (k, v) in s.printed.causes where old.printed.causes[k] == nil { print("    printed: \(k): \(v.example)") }
            fflush(nil)
        }
        print("  == \(form): \(hostMillis() - start) ms, peak \(host_peak_rss_mb()) MiB")
        report(s)
        t.equal(s.loaded, s.bodies, "\(form): bodies load")
        t.equal(s.errors.count, 0, "\(form): errors")
        t.equal(s.unknownTypes.count, 0, "\(form): types without a declaration")
        if getenv("SILLOAD_NOVERIFY") == nil {
            t.equal(s.verified + s.rejected.count, s.bodies, "\(form): bodies verify")
            checkKnown(t, s, String(form), paths)
        }
        t.equal(s.printed.equal + s.printed.different.count, s.printed.items, "\(form): items print equal")
    }
}
