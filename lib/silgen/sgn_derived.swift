// The members that the compiler writes itself: `==`, `<`, `hash(into:)`, `hashValue`,
// `rawValue`, `init(rawValue:)`, `allCases`. SELF_HOST_ROADMAP.md SH9.
//
// swiftc builds their trees by hand (lib/Sema/DerivedConformance*.cpp). Here they are
// source that says the same, which the parser and the checker turn into the tree.

extension SgnEmitter {
    /// The body of a member with `derivedFor`, or of its getter.
    func derivedBody(_ d: SwlDecl) throws(SgnError) -> SwlBody {
        let member = d.kind == .accessor ? d.storage! : d
        guard let nominal = member.parent?.selfNominal, let requirement = member.derivedFor else { throw SgnError("internal error: not a derived member") }
        let text = try derivedSource(types.text(requirement.name), nominal)
        let module = sema.front.addModule("", [SwlSource(path: "<derived " + sema.fullName(member) + ">", bytes: Array(("func f() {\n" + text + "}\n").utf8))])
        guard let file = module.files.first, let statement = file.resolved.statements.first, case .decl(let f) = statement.item,
              let list = f.as(FunctionDeclSyntax.self)?.body?.statements, file.diagnostics.isEmpty else { throw SgnError("internal error: what was derived isn't Swift:\n" + text) }
        let c = SwlExprChecker(sema, d, file)
        c.checkFunction(list)
        c.settleCaptures()
        c.body.hasErrors = c.hasErrors
        if c.hasErrors { throw SgnError("internal error: what was derived has errors:\n" + text) }
        return c.body
    }

    private func quoted(_ n: SwlName) -> String { "`" + types.text(n) + "`" }

    /// `case .a: index = 0` for each case.
    private func indexing(_ value: String, _ to: String, _ cases: [(decl: SwlDecl, payload: [SwlParamDecl])]) -> String {
        var out = "var \(to): Int\nswitch \(value) {\n"
        for (i, c) in cases.enumerated() { out += "case .\(quoted(c.decl.name)): \(to) = \(i)\n" }
        return out + "}\n"
    }
    /// `.a(let a0, let a1)`
    private func pattern(_ c: (decl: SwlDecl, payload: [SwlParamDecl]), _ prefix: String) -> String {
        var out = "." + quoted(c.decl.name)
        if c.payload.isEmpty { return out }
        out += "("
        for (i, p) in c.payload.enumerated() {
            if i > 0 { out += ", " }
            if !p.label.isEmpty { out += quoted(p.label) + ": " }
            out += "let \(prefix)\(i)"
        }
        return out + ")"
    }

    private func derivedSource(_ name: String, _ n: SwlDecl) throws(SgnError) -> String {
        let cases = n.kind == .enum ? sema.enumElements(of: n) : []
        let isPlain = cases.allSatisfy { $0.payload.isEmpty }
        let fields = sema.storedProperties(of: n).map { quoted($0.decl.name) }
        var out = ""
        switch name {
        case "==":
            if n.kind == .struct {
                for f in fields { out += "guard a.\(f) == b.\(f) else { return false }\n" }
                return out + "return true\n"
            }
            if cases.isEmpty { return "switch a {}\n" }
            if isPlain { return indexing("a", "index_a", cases) + indexing("b", "index_b", cases) + "return index_a == index_b\n" }
            out = "switch (a, b) {\n"
            for c in cases {
                out += "case (\(pattern(c, "l")), \(pattern(c, "r"))):\n"
                for i in c.payload.indices { out += "guard l\(i) == r\(i) else { return false }\n" }
                out += "return true\n"
            }
            return out + (cases.count > 1 ? "default: return false\n}\n" : "}\n")
        case "<":
            guard isPlain else {
                out = "switch (a, b) {\n"
                for c in cases where !c.payload.isEmpty {
                    out += "case (\(pattern(c, "l")), \(pattern(c, "r"))):\n"
                    for i in c.payload.indices { out += "guard l\(i) == r\(i) else { return l\(i) < r\(i) }\n" }
                    out += "return false\n"
                }
                return out + "default: break\n}\n" + indexing("a", "index_a", cases) + indexing("b", "index_b", cases) + "return index_a < index_b\n"
            }
            return indexing("a", "index_a", cases) + indexing("b", "index_b", cases) + "return index_a < index_b\n"
        case "hash":
            if n.kind == .struct {
                for f in fields { out += "hasher.combine(self.\(f))\n" }
                return out
            }
            if cases.isEmpty { return "switch self {}\n" }
            if isPlain { return indexing("self", "discriminator", cases) + "hasher.combine(discriminator)\n" }
            out = "switch self {\n"
            for (i, c) in cases.enumerated() {
                out += "case \(pattern(c, "a")):\nhasher.combine(\(i))\n"
                for k in c.payload.indices { out += "hasher.combine(a\(k))\n" }
            }
            return out + "}\n"
        case "hashValue": return "return _hashValue(for: self)\n"
        case "allCases":
            return "return [" + cases.map { "Self." + quoted($0.decl.name) }.joined(separator: ", ") + "]\n"
        case "rawValue", "init":
            guard let raw = sema.checkRawValues(of: n), !raw.hasErrors, raw.children(raw.root).count == cases.count else { throw SgnError("the raw values have errors") }
            var isString = false, values: [String] = []
            for id in raw.children(raw.root) {
                let node = raw[id], text = node.value >= 0 ? raw.texts[Int(node.value)] : ""
                isString = isString || node.kind == .stringLiteral
                values.append(node.kind == .stringLiteral ? literal(text) : text)
            }
            if name == "rawValue" {
                if cases.isEmpty { return "switch self {}\n" }
                out = "switch self {\n"
                for (c, v) in zip(cases, values) { out += "case .\(quoted(c.decl.name)): return \(v)\n" }
                return out + "}\n"
            }
            if cases.isEmpty { return "return nil\n" }
            let isText = isString && types.kind(sema.rawType(of: n)) == .nominal && sema.known("String").map { types.payload(sema.rawType(of: n)) == $0.id } == true
            out = isText ? "switch _findStringSwitchCase(cases: [" + values.joined(separator: ", ") + "], string: rawValue) {\n" : "switch rawValue {\n"
            for (i, c) in cases.enumerated() { out += "case \(isText ? String(i) : values[i]): self = .\(quoted(c.decl.name))\n" }
            return out + "default: return nil\n}\n"
        default: throw SgnError("not supported yet: the compiler's own '\(name)'")
        }
    }
    /// A string literal whose characters are all plain.
    private func literal(_ text: String) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var out: [UInt8] = [0x22]
        for s in text.unicodeScalars {
            let v = s.value
            if v < 0x7f, v >= 0x20, v != 0x22, v != 0x5c { out.append(UInt8(v)); continue }
            out += Array("\\u{".utf8)
            var shift: UInt32 = 20
            while true {
                out.append(digits[Int(v >> shift & 15)])
                if shift == 0 { break }
                shift -= 4
            }
            out.append(0x7d)
        }
        out.append(0x22)
        return String(decoding: out, as: UTF8.self)
    }
}
