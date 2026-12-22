// Whole files through the loader and the verifier.

struct LoadStats {
    var files = 0, clean = 0, functions = 0, bodies = 0, loaded = 0, instructions = 0, verified = 0
    var unknownTypes: [String: Int] = [:]
    var printed = PrintStats()
    /// `file function` of the bodies that the verifier rejects.
    var rejected: [String] = []
    /// The same of functions that don't load; of other items, the file and the cause.
    var notLoaded: [String] = []
    /// Causes, most frequent first, with one example each.
    var errors: [String: (count: Int, example: String)] = [:]
    var verifier: [String: (count: Int, example: String)] = [:]

    mutating func fail(_ cause: String, _ example: String) { errors[cause, default: (0, example)].count += 1 }
    mutating func reject(_ cause: String, _ example: String) { verifier[cause, default: (0, example)].count += 1 }
}

/// The cause without the names in it.
func generalized(_ message: String) -> String {
    var out: [UInt8] = [], inNumber = false
    for c in message.utf8.prefix(400) {
        if c >= 0x30 && c <= 0x39 { if !inNumber { out.append(0x4e) }; inNumber = true; continue }
        inNumber = false
        out.append(c)
    }
    return String(decoding: out, as: UTF8.self)
}

func printCauses(_ title: String, _ all: [String: (count: Int, example: String)], limit: Int = 40) {
    if all.isEmpty { return }
    print("  \(title): \(all.values.reduce(0) { $0 + $1.count }) in \(all.count) kinds")
    for (k, v) in all.sorted(by: { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }).prefix(limit) {
        print("    \(v.count)  \(k)   e.g. \(v.example)")
    }
}

/// The library's types for all files that are read with this context.
func stdlibTypes(_ ctx: StxContext, _ text: [UInt8]) -> StxTypeTable {
    let t = StxTypeTable(ctx)
    t.add(text)
    t.addShims()
    t.endLibrary()
    return t
}

@inline(never) func withLoader(_ library: StxTypeTable, _ items: [StxItem], _ body: (SldLoader) -> Void) {
    let types = StxTypeTable(copying: library)
    for i in items { if case .declaration(let d) = i { types.add(d) } }
    let l = SldLoader(types)
    body(l)
    withExtendedLifetime(l) {}
}

func contains(_ text: [UInt8], _ s: StaticString) -> Bool {
    let n = s.utf8CodeUnitCount, want = UnsafeBufferPointer(start: s.utf8Start, count: n)
    if text.count < n { return false }
    for i in 0 ... text.count - n where text[i] == want[0] && text[i ..< i + n].elementsEqual(want) { return true }
    return false
}

/// SILLOAD_WITH=types,ownership: the files were printed with sil-opt's -sil-print-types and
/// -sil-print-ownership. The names of fixtures say it: `typed.sil`, `owned.sil`.
nonisolated(unsafe) var printedWith = getenv("SILLOAD_WITH").map { String(cString: $0) } ?? ""

extension SldLoader {
    func printer() -> SldPrinter {
        let p = SldPrinter(self), with = printedWith.split(separator: ",")
        p.printsTypes = with.contains("types"); p.printsOwnership = with.contains("ownership")
        return p
    }
}

/// Loads everything in the file; `verify`: and runs the verifier on each function.
func loadFile(_ library: StxTypeTable, _ text: [UInt8], _ mode: StxMode, _ name: String, _ stats: inout LoadStats, verify: Bool = true, print shouldPrint: Bool = false, isOpaque: Bool = false) {
    stats.files += 1
    let reader = StxReader(library.ctx, text, mode: mode)
    var items: [StxItem] = []
    do { while let i = try reader.next() { items.append(i) } } catch {
        stats.fail("siltext: \(error.message)", name)
        stats.notLoaded.append("\(name): siltext: line \(error.line): \(error.message)")
        return
    }
    var s = stats, before = 0
    for e in s.errors.values { before += e.count }
    // Upstream's tests say in a comment how their SIL is to be read.
    let opaque = isOpaque || mode == .source && contains(text, "-enable-sil-opaque-values")
    withLoader(library, items) { l in
        if opaque { l.module.hasLoweredAddresses = false }
        // Upstream's tests are for the Mac, where any class may be an NSError.
        if mode == .source { l.module.usesObjCInterop = true }
        /// `of`: the function's name, if it is one.
        func tryLoad(_ of: StxName? = nil, _ what: () throws(SldError) -> Void) -> Bool {
            do throws(SldError) { try what(); return true } catch {
                let at = error.item.isEmpty ? "" : " @\(l.ctx.string(error.item))" + (error.instruction >= 0 ? " %\(error.instruction)" : "")
                s.fail(generalized(error.message), name + at)
                s.notLoaded.append(name + (of.map { " " + l.ctx.string($0) } ?? "") + ": " + error.message.replacing(10, by: 32))
                return false
            }
        }
        var functions: [(StxFunction, Function)] = []
        for phase in 0 ..< SldLoader.phases {
            for i in items where SldLoader.phase(i) == phase {
                if case .function(let f) = i {
                    s.functions += 1
                    if f.body != nil { s.bodies += 1 }
                    _ = tryLoad(f.name) { () throws(SldError) in functions.append((f, try l.declare(f))) }
                } else { _ = tryLoad { () throws(SldError) in try l.load(i) } }
            }
        }
        let context = NsilContext(l.module), types = l.table
        var printer: SldPrinter? = nil, hasScopes = false
        for i in items { if case .scope = i { hasScopes = true } }
        var missing = Set<StxName>()      // bodies that don't load: counted there
        for (f, r) in functions where f.body != nil {
            missing.insert(f.name)
            guard tryLoad(f.name, { () throws(SldError) in try l.loadBody(f, r) }) else { continue }
            missing.remove(f.name)
            s.loaded += 1
            s.instructions += f.body!.insts.count
            checkRules(r, name, l.ctx.string(f.name))
            if shouldPrint && !hasScopes {
                if printer == nil { printer = l.printer() }
                let item = StxItem.function(printer!.function(r, debugInfo: hasScopes))
                compare(withoutBareError(l.ctx, f, itemText(l.ctx, withoutSugar(.function(f), types))), itemText(l.ctx, item), name + " @" + l.ctx.string(f.name), &s.printed)
            }
            if !verify { continue }
            if getenv("SILLOAD_TRACE") != nil { print("  @" + l.ctx.string(f.name)) }
            context.function = r
            let found = sldVerify(r, context, lifetimes: mode == .printed && l.module.stage == .Raw ? .incomplete : .complete)
            if found.isEmpty { s.verified += 1 } else { s.rejected.append("\(name) \(l.ctx.string(f.name))") }
            if getenv("SILLOAD_REJECTS") != nil { print("BODY\t\(name)\t\(l.ctx.string(f.name))"); for e in found { print("REJECT\t\(name)\t\(l.ctx.string(f.name))\t\(e.step.name)\t\(e.place)\t\(e.message.replacing(10, by: 32))") } }
            for e in found { s.reject(e.step.name + ": " + generalized(e.message), "\(name) @\(l.ctx.string(f.name)): \(e.place)") }
        }
        // Scopes are numbered as they are met, so with a body missing the rest differ.
        if shouldPrint && !(hasScopes && !missing.isEmpty) {
            // Everything but the bodies above, in order.
            func isCompared(_ i: StxItem) -> Bool {
                switch i { case .stage, .imports, .declaration, .visibleDecls, .fileMap, .end: return false; default: return true }
            }
            func text(_ i: StxItem) -> [UInt8] {
                if case .function(let f) = i, f.body != nil && !hasScopes || missing.contains(f.name) { return Array("sil @".utf8) + Array(l.ctx.bytes(f.name)) }
                return itemText(l.ctx, i)
            }
            var have: [[UInt8]] = []
            (printer ?? l.printer()).each(debugInfo: hasScopes) { have.append(text($0)) }
            let want = items.filter(isCompared).map { text(withoutSugar($0, types)) }
            compareItems(want, have, name, &s.printed)
        }
        for e in l.problems { s.fail("layout: " + generalized(e.message), "\(name) \(l.ctx.string(e.item))") }
        for u in l.unknownTypes { s.unknownTypes[l.ctx.string(u), default: 0] += 1 }
    }
    var after = 0
    for e in s.errors.values { after += e.count }
    if after == before { s.clean += 1 }
    stats = s
}

extension String {
    func replacing(_ a: UInt8, by b: UInt8) -> String { String(decoding: utf8.map { $0 == a ? b : $0 }, as: UTF8.self) }
}

/// fixtures/not-loaded.txt: what doesn't load of the files whose name `isAbout` accepts, with
/// the error, and nothing else. Each group has its reason in a comment.
func checkNotLoaded(_ t: Tests, _ s: LoadStats, _ isAbout: (Substring) -> Bool) {
    guard let text = t.readFile("lib/silload/fixtures/not-loaded.txt") else { return }
    var expected: [String] = []
    for line in text.split(separator: 10) where line.first != 0x23 {
        let l = String(decoding: line, as: UTF8.self)
        if isAbout(l.prefix { $0 != " " && $0 != ":" }) { expected.append(l) }
    }
    let known = Set(expected), found = Set(s.notLoaded)
    for x in s.notLoaded where !known.contains(x) { t.check(false, "loads", x) }
    for x in expected.sorted() where !found.contains(x) { t.check(false, "still doesn't load (or for another reason): take it out of not-loaded.txt", x) }
    t.equal(s.notLoaded.count, expected.count, "items that don't load, all of them known")
}

func report(_ s: LoadStats) {
    print("  \(s.files) files, \(s.clean) without errors; \(s.functions) functions, \(s.bodies) with bodies, \(s.loaded) loaded (\(s.instructions) instructions), \(s.verified) pass the verifier")
    printCauses("errors", s.errors)
    if getenv("SILLOAD_VERBOSE") != nil { for x in s.notLoaded { print("    not loaded: \(x)") } }
    report(s.printed)
    printCauses("verifier", s.verifier)
    if !s.unknownTypes.isEmpty {
        let names = s.unknownTypes.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(30)
        print("  \(s.unknownTypes.count) types without a declaration: " + names.map { "\($0.key) (\($0.value))" }.joined(separator: ", "))
    }
}

/// SILLOAD_FILES=a.sil,b.sil or a directory; SILLOAD_LIB: the stdlib's declarations.
func loadFiles(_ t: Tests, _ list: String) {
    guard let lib = getenv("SILLOAD_LIB"), let text = hostReadFile(String(cString: lib)) else { t.check(false, "SILLOAD_LIB"); return }
    var s = LoadStats()
    let start = hostMillis()
    var paths: [String] = []
    for p in list.split(separator: ",") { paths += p.hasSuffix(".sil") ? [String(p)] : hostLines("find '\(p)' -name '*.sil' | sort") }
    // What upstream printed no longer says how to read it.
    let opaque = Set(hostLines("grep -rl -- -enable-sil-opaque-values vendor/swift-tests/SILOptimizer").map { String($0.split(separator: "/").last!) })
    var ctx = StxContext(), library = stdlibTypes(ctx, text)
    for (i, p) in paths.enumerated() {
        if i % 100 == 99 { ctx = StxContext(); library = stdlibTypes(ctx, text) }
        guard let sil = hostReadFile(p) else { t.check(false, p); continue }
        let name = String(p.split(separator: "/").last!)
        host_guard_label("silload: \(name)")
        if getenv("SILLOAD_TRACE") != nil { print(name) }
        let printed = sil.starts(with: Array("sil_stage".utf8)) && getenv("SILLOAD_PRINTED") != nil
        loadFile(library, sil, printed ? .printed : .source, name, &s, verify: getenv("SILLOAD_NOVERIFY") == nil, print: getenv("SILLOAD_PRINT") != nil, isOpaque: opaque.contains(name))
    }
    report(s)
    print("  \(hostMillis() - start) ms")
}

func hostLines(_ command: String) -> [String] {
    guard let f = host_popen(command) else { return [] }
    defer { _ = host_pclose(f) }
    var out: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = buf.withUnsafeMutableBytes { fread($0.baseAddress, 1, 65536, f) }
        if n <= 0 { break }
        out.append(contentsOf: buf[0..<n])
    }
    return out.split(separator: 10).map { String(decoding: $0, as: UTF8.self) }
}
