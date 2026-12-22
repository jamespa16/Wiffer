// `silroute layouts`: every type of a program, what lib/sillower makes of it, and a SIL
// file with which layout_oracle.py asks swiftc the same.

/// Types met in the program and in each other, each once.
struct SlrTypeSet {
    var seen: Set<UnsafeMutableRawPointer> = []
    var list: [BridgedASTType] = []
    var generic = 0
    mutating func add(_ t: BridgedASTType) {
        guard let p = t.type, seen.insert(p).inserted else { return }
        if t.hasArchetype() || t.hasTypeParameter() { generic += 1; return }
        list.append(t)
    }
}

private func pattern(_ b: SlwBits) -> String { b.hex.isEmpty ? "-" : b.hex }

func slrLayouts(library: String, sil: String, out: String) -> Bool {
    guard let p = SlrProgram(library: library, sil: sil) else { return false }
    // The loader must outlive every reference into its module: to the end of the process.
    _ = Unmanaged.passRetained(p)
    let ast = p.loader.ast, layouts = p.layouts
    var set = SlrTypeSet()
    p.eachBody { f in
        for b in f.blocks {
            for a in b.arguments { set.add(a.type.bridged.ast) }
            for i in b.instructions { for r in i.results { set.add(r.type.bridged.ast) } }
        }
    }
    for g in p.loader.module.globals { set.add(g.type.bridged.ast) }
    // What they contain.
    var k = 0
    while k < set.list.count {
        let t = set.list[k], n = t.node
        k += 1
        switch n.kind {
        case .nominal:
            for c in n.children { set.add(ast.lower(c, opaquePattern: true)) }
            guard let d = n.decl.decl as? NominalTypeDecl, d.nsilLayoutIsKnown else { continue }
            for f in d.nsilFields { set.add(layouts.memberType(f.nsilInterfaceType, in: t)) }
            for c in d.nsilCases where c.nsilInterfaceType.type != nil && c.nsilInterfaceType.node.kind != .box { set.add(layouts.memberType(c.nsilInterfaceType, in: t)) }
        case .tuple: for c in n.children { set.add(c) }
        case .builtinFixedArray: set.add(ast.lower(n.children[1], opaquePattern: true))
        default: break
        }
    }

    // Enums around each type: how many extra inhabitants it has, and which.
    let counts = [1, 3, 254, 255, 256, 4095, 4096, 4097]
    var s = "\n", expect = "", skipped = SlrTally(), failed = SlrTally()
    let main = p.loader.main
    let one = ast.genericSignature([ast.genericParam(depth: 0, index: 0)])
    var wrappers: [NominalTypeDecl] = []
    for c in counts {
        s += "enum Orc\(c)<T : ~Copyable & ~Escapable> : ~Copyable, ~Escapable { case p(T)"
        for i in 0 ..< c { s += "; case e\(i)" }
        s += " }\n"
        let e = ast.makeEnum("Orc\(c)", in: main, one)
        e.nsilSetCases([(name: "p", payload: ast.genericParam(depth: 0, index: 0))] + (0 ..< c).map { (name: "e\($0)", payload: nil) })
        wrappers.append(e)
    }
    var id = 0
    func function(_ name: String, _ type: String, _ body: String) {
        s += "sil @\(name) : $@convention(thin) (@inout \(type)) -> () {\nbb0(%0 : $*\(type)):\n  \(body)\n  %r = tuple ()\n  return %r\n}\n"
    }
    /// Case `c`, put into storage that was all 0 and all 1.
    func inject(_ name: String, _ type: String, _ path: String, _ l: SlwLayout, _ e: SlwEnum, _ c: Int, _ what: String) {
        let q = e.pattern(c)
        var on = SlwBits.ones(l.size * 8), free = SlwBits()
        if e.payloads[c] == nil { on = q } else {
            on.subtract(e.tagBits)
            if e.extraTagBytes > 0 { var x = SlwBits(count: e.payloadSize * 8); x.append(e.extraTagBytes * 8, set: true); on.subtract(x) }
            on.formUnion(q)
            if let p = e.payloads[c] {
                free = p.spare
                free.append((e.payloadSize - p.size) * 8, set: true)
                free.subtract(e.tagBits)
                free.pad(to: l.size * 8)
            }
        }
        function(name, type, "inject_enum_addr %0, #\(path)!enumelt")
        expect += "P \(name) \(l.size) \(pattern(q)) \(pattern(on)) \(pattern(free)) \(what)\n"
    }
    /// Size and alignment of a type that no builtin takes, as a lowered function type: from
    /// where a tuple has it and what follows.
    func sizes(_ name: String, _ text: String, _ l: SlwLayout) {
        let t = "(Builtin.Int8, " + text + ", Builtin.Int8)", at = slwAlign(1, l.align)
        for i in 1 ... 2 {
            if i == 1 && l.size == 0 { continue }
            s += "sil @\(name)_\(i) : $@convention(thin) (@inout \(t)) -> Builtin.RawPointer {\nbb0(%0 : $*\(t)):\n  %1 = tuple_element_addr %0, \(i)\n  %2 = address_to_pointer %1 to $Builtin.RawPointer\n  return %2\n}\n"
            expect += "O \(name)_\(i) \(i == 1 ? at : (l.size == 0 ? 1 : at + l.size)) \(t).\(i)\n"
        }
    }
    var texts: Set<String> = []
    for t in set.list where t.node.kind != .integer {
        let l: SlwLayout
        do throws(SlwError) { l = try layouts.layout(t) } catch { failed.add(error.message, slwName(t)); continue }
        guard let text = slrText(t, formal: false) else { skipped.add("can't be written", slwName(t)); continue }
        if !texts.insert(text).inserted { continue }
        id += 1
        let formal = slrText(t, formal: true)
        if formal == nil { sizes("t\(id)", text, l) } else {
        let text = formal!
        s += "sil @s\(id) : $@convention(thin) () -> (Builtin.Word, Builtin.Word, Builtin.Word, Builtin.Int1) {\nbb0:\n"
        s += "  %0 = metatype $@thick (\(text)).Type\n"
        for (i, b) in ["sizeof", "strideof", "alignof"].enumerated() { s += "  %\(i + 1) = builtin \"\(b)\"<\(text)>(%0) : $Builtin.Word\n" }
        s += "  %4 = builtin \"ispod\"<\(text)>(%0) : $Builtin.Int1\n  %5 = tuple (%1, %2, %3, %4)\n  return %5\n}\n"
        expect += "S s\(id) \(l.size) \(l.stride) \(l.align) \(l.isTrivial ? 1 : 0) \(text)\n"
        }
        if l.isDynamic { failed.add("dynamic", text); continue }
        // Its own cases, and the offsets of its fields. swiftc's parser stops at a name that
        // both the standard library and SwiftShims declare.
        if text == "HeapObject" { skipped.add("ambiguous", text) } else if let d = t.node.decl.decl as? NominalTypeDecl, t.node.kind == .nominal {
            let path = slrPath(d)
            if case .enumeration(let e) = l.shape {
                for (i, c) in d.nsilCases.enumerated() where i < 40 || i > d.nsilCases.count - 3 {
                    inject("c\(id)_\(i)", text, path + "." + String(c.nsilName), l, e, i, text + "." + String(c.nsilName))
                }
            } else if d is StructDecl, case .record(let fields) = l.shape {
                for (i, f) in d.nsilFields.enumerated() where fields[i].layout.size > 0 {
                    let name = String(f.nsilName)
                    s += "sil @o\(id)_\(i) : $@convention(thin) (@inout \(text)) -> Builtin.RawPointer {\nbb0(%0 : $*\(text)):\n  %1 = struct_element_addr %0, #\(path).\(name)\n  %2 = address_to_pointer %1 to $Builtin.RawPointer\n  return %2\n}\n"
                    expect += "O o\(id)_\(i) \(fields[i].offset) \(text).\(name)\n"
                }
            } else if d is ClassDecl {
                if !t.node.children.isEmpty { s += "// class \(formal ?? text)\n" }
                do throws(SlwError) {
                    let c = try layouts.classInstance(t)
                    guard case .record(let fields) = c.shape else { continue }
                    // Only its own: a superclass's are printed for that.
                    let first = fields.count - d.nsilFields.count
                    for (i, f) in d.nsilFields.enumerated() where fields[first + i].layout.size > 0 {
                        let name = String(f.nsilName)
                        s += "sil @o\(id)_\(i) : $@convention(thin) (@guaranteed \(text)) -> Builtin.RawPointer {\nbb0(%0 : $\(text)):\n  %1 = ref_element_addr %0, #\(path).\(name)\n  %2 = address_to_pointer %1 to $Builtin.RawPointer\n  return %2\n}\n"
                        expect += "O o\(id)_\(i) \(fields[first + i].offset) \(text).\(name)\n"
                    }
                } catch { failed.add(error.message, text + " (instance)") }
            }
        }
        if case .tuple = t.node.kind, case .record(let fields) = l.shape {
            for i in fields.indices where fields[i].layout.size > 0 {
                s += "sil @o\(id)_\(i) : $@convention(thin) (@inout \(text)) -> Builtin.RawPointer {\nbb0(%0 : $*\(text)):\n  %1 = tuple_element_addr %0, \(i)\n  %2 = address_to_pointer %1 to $Builtin.RawPointer\n  return %2\n}\n"
                expect += "O o\(id)_\(i) \(fields[i].offset) \(text).\(i)\n"
            }
        }
        // Extra inhabitants: sizes of enums around it, and the patterns of their last cases.
        guard let text = formal else { skipped.add("not a type argument", text); continue }
        for (w, n) in counts.enumerated() {
            let x = ast.nominalType(wrappers[w], [t])
            do throws(SlwError) {
                let y = try layouts.layout(x)
                guard case .enumeration(let e) = y.shape else { continue }
                let name = "Orc\(n)<\(text)>"
                                expect += "S w\(id)_\(n) \(y.size) \(y.stride) \(y.align) \(y.isTrivial ? 1 : 0) \(name)\n"
                s += "sil @w\(id)_\(n) : $@convention(thin) () -> (Builtin.Word, Builtin.Word, Builtin.Word, Builtin.Int1) {\nbb0:\n  %0 = metatype $@thick \(name).Type\n"
                for (i, b) in ["sizeof", "strideof", "alignof"].enumerated() { s += "  %\(i + 1) = builtin \"\(b)\"<\(name)>(%0) : $Builtin.Word\n" }
                s += "  %4 = builtin \"ispod\"<\(name)>(%0) : $Builtin.Int1\n  %5 = tuple (%1, %2, %3, %4)\n  return %5\n}\n"
                for c in Set([1, 2, n]).sorted() where c <= n { inject("x\(id)_\(n)_\(c)", name, "Orc\(n).e\(c - 1)", y, e, c, name + ".e\(c - 1)") }
            } catch { failed.add(error.message, text + " (Orc)") }
        }
        // Spare bits: an enum with several of it.
        let e = ast.makeEnum("OrcM\(id)", in: main)
        e.nsilSetCases([(name: "a", payload: t), (name: "b", payload: t), (name: "c", payload: t), (name: "d", payload: nil), (name: "e", payload: nil)])
        do throws(SlwError) {
            let y = try layouts.layout(ast.nominalType(e))
            guard case .enumeration(let x) = y.shape else { continue }
            s += "enum OrcM\(id) : ~Copyable, ~Escapable { case a(\(text)); case b(\(text)); case c(\(text)); case d; case e }\n"
            for (i, c) in ["a", "b", "c", "d", "e"].enumerated() { inject("m\(id)_\(i)", "OrcM\(id)", "OrcM\(id).\(c)", y, x, i, "enum of three \(text).\(c)") }
            // And one around that: the extra inhabitants of a multi-payload enum.
            let z = try layouts.layout(ast.nominalType(wrappers[1], [ast.nominalType(e)]))
            if case .enumeration(let x) = z.shape {
                for c in 1 ... 3 { inject("n\(id)_\(c)", "Orc3<OrcM\(id)>", "Orc3.e\(c - 1)", z, x, c, "Orc3 of an enum of three \(text).e\(c - 1)") }
            }
        } catch { failed.add(error.message, text + " (OrcM)") }
    }
    guard hostWriteFile(out + ".query.sil", Array(s.utf8)), hostWriteFile(out + ".expect", Array(expect.utf8)) else { print("can't write \(out).*"); return false }
    print("\(set.list.count) types (\(set.generic) with type parameters left out), \(id) different ones asked about")
    p.problems.report("loader")
    failed.report("no layout")
    skipped.report("skipped", limit: 12)
    return true
}
