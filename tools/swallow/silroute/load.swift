// A SIL file and the standard library's declarations, loaded into NativeSIL.

final class SlrProgram {
    let loader: SldLoader
    let layouts: SlwLayouts
    var functions: [(text: StxFunction, function: Function)] = []
    private var texts: [SwiftObject: StxFunction] = [:]
    var problems = SlrTally()
    let context: NsilContext

    init?(library: String, sil: String, modules: [String] = []) {
        guard let lib = hostReadFile(library) else { print("can't read \(library)"); return nil }
        guard let file = HostStream(sil) else { print("can't read \(sil)"); return nil }
        var isOpen = true
        defer { if isOpen { _ = file.close() } }
        let ctx = StxContext()
        let types = StxTypeTable(ctx)
        types.add(lib)
        types.addShims()
        types.endLibrary()
        for m in modules {
            guard let text = hostReadFile(m) else { print("can't read \(m)"); return nil }
            let r = StxReader(ctx, text, mode: .printed)
            do throws(StxError) {
                while let i = try r.next() { if case .declaration(let d) = i { types.add(d) } }
            } catch { print("\(m): \(error.message)"); return nil }
        }
        let reader = StxReader(ctx, mode: .printed) { file.read(into: UnsafeMutableRawBufferPointer($0)) }
        var items: [StxItem] = []
        do throws(StxError) {
            while let i = try reader.next() {
                if case .declaration(let d) = i { types.add(d) } else { items.append(i) }
            }
        } catch {
            print("\(sil): \(error.message)")
            return nil
        }
        isOpen = false
        guard file.close() else { print("can't read all of \(sil)"); return nil }
        // Types that are declared in functions: the printer leaves them out.
        let name = sil.split(separator: "/").last.map { String($0.prefix { $0 != "." }) } ?? ""
        if let local = hostReadFile("tools/swallow/silcorpus/local/\(name).decls") { types.add(local) }
        let l = SldLoader(types)
        loader = l
        layouts = SlwLayouts(l.ast)
        context = NsilContext(l.module)
        layouts.declInfo = { d in
            let path = slrPath(d)
            return SlwDeclInfo(alignment: (d as? NominalTypeDecl)?.nsilAlignment ?? 0, isC: path == "_SwiftArrayBodyStorage" || path == "_SwiftHashingParameters")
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

    /// After optimizing: the definitions that are left, with their bodies.
    var optimized: [Function]? = nil
    /// The functions with a body in the file.
    var defined: [Function] { optimized ?? functions.compactMap { $0.text.body == nil ? nil : $0.function } }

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
