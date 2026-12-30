// lib/asm: the AT&T-syntax reader. Statements come from an explicit stack
// of frames (the file, macro expansions, .rept bodies), so nesting never
// recurses; every expansion counts against AsmLimits.maxStatements.
//
// Supported: labels (named, numeric `1:` with `1f`/`1b`, `.L` temporaries),
// `sym = expr`, the directives listed in `directive(_:_:)`, `.macro` with
// `\arg`, `\@`, `\()` and defaults, `.altmacro` `%expr` arguments, `.rept`,
// `.irp`, `.irpc`, `.if` family, and the instructions in encode.swift.

struct AsmFrame {
    var lines: [AsmLine]
    var pos = 0
    var repeatLeft = 1
}

struct AsmCond {
    var active: Bool
    var taken: Bool
    var parentActive: Bool
}

enum AsmCaptureKind { case macro, rept, irp, irpc }

struct AsmCapture {
    var kind: AsmCaptureKind
    var depth = 1
    var lines: [AsmLine] = []
    var name = ""                 // macro name, or the .irp parameter
    var params: [String] = []
    var defaults: [[UInt8]?] = []
    var required: [Bool] = []
    var vararg = false
    var count = 0                 // .rept
    var values: [[UInt8]] = []    // .irp / .irpc
}

struct AsmMacro {
    var params: [String]
    var defaults: [[UInt8]?]
    var required: [Bool]
    var vararg: Bool
    var body: [AsmLine]
}

/// Assemble AT&T source into an ELF64 relocatable object. `include` reads
/// a file named by `.incbin` (nil if it can't).
func asmAssemble(_ source: [UInt8], limits: AsmLimits = AsmLimits(),
                 include: (String) -> [UInt8]?) throws(AsmError) -> [UInt8] {
    let a = AsmAssembler(limits: limits)
    try a.assemble(source, include: include)
    try a.finish()
    return try asmWriteELF(a)
}

private func asmTrim(_ b: ArraySlice<UInt8>) -> [UInt8] {
    var s = b.startIndex, e = b.endIndex
    while s < e && asmIsSpace(b[s]) { s += 1 }
    while e > s && asmIsSpace(b[e - 1]) { e -= 1 }
    return Array(b[s..<e])
}

extension AsmAssembler {

    /// Read a whole source file (more than one may be fed before finish()).
    func assemble(_ source: [UInt8], include: (String) -> [UInt8]?) throws(AsmError) {
        if source.count > limits.maxSourceBytes { throw AsmError("source too large") }
        if finished { throw AsmError("already finished") }
        let clean = try asmStripComments(source)
        var lines: [AsmLine] = []
        asmSplitStatements(clean, firstLine: 1, into: &lines)
        frames = [AsmFrame(lines: lines)]
        while let l = try nextLine() {
            line = l.line
            if l.text.count > limits.maxStatementBytes { throw AsmError("statement too long", line: line) }
            try process(l, include)
        }
        if capture != nil { throw AsmError("missing .endm or .endr at end of file", line: line) }
        if !conds.isEmpty { throw AsmError("missing .endif at end of file", line: line) }
    }

    private func nextLine() throws(AsmError) -> AsmLine? {
        while let top = frames.last {
            if top.pos < top.lines.count {
                frames[frames.count - 1].pos += 1
                statementCount += 1
                if statementCount > limits.maxStatements { throw AsmError("too many statements after expansion", line: line) }
                return top.lines[top.pos]
            }
            if top.repeatLeft > 1 {
                frames[frames.count - 1].repeatLeft -= 1
                frames[frames.count - 1].pos = 0
                if top.lines.isEmpty { frames.removeLast() }
                continue
            }
            frames.removeLast()
        }
        return nil
    }

    private func pushFrame(_ f: AsmFrame) throws(AsmError) {
        if frames.count >= limits.maxNesting { throw AsmError("macro or .rept nesting too deep", line: line) }
        frames.append(f)
    }

    /// Leading `label:` words and the first word after them (raw scan).
    private func rawHead(_ t: [UInt8]) -> (labelsEnd: Int, word: String, rest: Int) {
        var i = 0
        var labelsEnd = 0
        while true {
            while i < t.count && asmIsSpace(t[i]) { i += 1 }
            let st = i
            while i < t.count && (asmIsIdentChar(t[i])) { i += 1 }
            let w = asmString(Array(t[st..<i]))
            var j = i
            while j < t.count && asmIsSpace(t[j]) { j += 1 }
            if !w.isEmpty && j < t.count && t[j] == 0x3a && !(j + 1 < t.count && t[j + 1] == 0x3d) {
                i = j + 1
                labelsEnd = i
                continue
            }
            return (labelsEnd, w, i)
        }
    }

    private func process(_ l: AsmLine, _ include: (String) -> [UInt8]?) throws(AsmError) {
        let head = rawHead(l.text)
        let word = head.word
        // Capturing a .macro / .rept body.
        if var cap = capture {
            switch cap.kind {
            case .macro:
                if word == ".macro" { cap.depth += 1 }
                if word == ".endm" || word == ".endmacro" { cap.depth -= 1 }
            default:
                if word == ".rept" || word == ".irp" || word == ".irpc" { cap.depth += 1 }
                if word == ".endr" { cap.depth -= 1 }
            }
            if cap.depth == 0 {
                capture = nil
                try endCapture(cap)
            } else {
                cap.lines.append(l)
                capture = cap
            }
            return
        }
        // Conditionals (also seen while skipping).
        switch word {
        case ".if", ".ifne", ".ifeq", ".ifdef", ".ifndef", ".ifnotdef", ".ifb", ".ifnb", ".ifge", ".ifgt", ".ifle", ".iflt":
            if conds.count >= limits.maxNesting { throw AsmError(".if nesting too deep", line: line) }
            if let top = conds.last, !top.active {
                conds.append(AsmCond(active: false, taken: true, parentActive: false))
                return
            }
            let c = try condition(word, Array(l.text[head.rest...]))
            conds.append(AsmCond(active: c, taken: c, parentActive: true))
            return
        case ".else":
            guard var top = conds.popLast() else { throw AsmError(".else without .if", line: line) }
            top.active = top.parentActive && !top.taken
            top.taken = true
            conds.append(top)
            return
        case ".elseif":
            guard var top = conds.popLast() else { throw AsmError(".elseif without .if", line: line) }
            if top.parentActive && !top.taken {
                let c = try condition(".if", Array(l.text[head.rest...]))
                top.active = c; top.taken = c
            } else {
                top.active = false
            }
            conds.append(top)
            return
        case ".endif":
            if conds.popLast() == nil { throw AsmError(".endif without .if", line: line) }
            return
        default: break
        }
        if let top = conds.last, !top.active { return }
        // Macro invocation (raw text arguments).
        if let m = macros[word] {
            if head.labelsEnd > 0 {
                let toks = try asmTokenize(Array(l.text[0..<head.labelsEnd]), line: line)
                try defineLabels(toks)
            }
            try expandMacro(m, Array(l.text[head.rest...]))
            return
        }
        switch word {
        case ".macro":
            let toks = try asmTokenize(Array(l.text[head.rest...]), line: line)
            try beginMacro(toks)
            return
        case ".rept":
            let toks = try asmTokenize(Array(l.text[head.rest...]), line: line)
            var i = 0
            let n = try constExpr(toks, &i)
            try expectEnd(toks, i)
            if n < 0 || n > Int64(limits.maxStatements) { throw AsmError(".rept count out of range", line: line) }
            capture = AsmCapture(kind: .rept, count: Int(n))
            return
        case ".irp", ".irpc":
            let rest = Array(l.text[head.rest...])
            var c = AsmCapture(kind: word == ".irp" ? .irp : .irpc)
            var i = 0
            while i < rest.count && asmIsSpace(rest[i]) { i += 1 }
            let st = i
            while i < rest.count && asmIsIdentChar(rest[i]) { i += 1 }
            c.name = asmString(Array(rest[st..<i]))
            if c.name.isEmpty { throw AsmError("\(word) needs a parameter name", line: line) }
            while i < rest.count && (asmIsSpace(rest[i]) || rest[i] == 0x2c) { i += 1 }
            let list = Array(rest[i...])
            if word == ".irp" {
                c.values = splitArgs(list, forceCommas: false)
            } else {
                for ch in asmTrim(list[...]) { c.values.append([ch]) }
            }
            capture = c
            return
        case ".endm", ".endmacro":
            throw AsmError("\(word) without .macro", line: line)
        case ".endr":
            throw AsmError(".endr without .rept", line: line)
        default: break
        }
        let toks = try asmTokenize(l.text, line: line)
        try statement(toks, include)
    }

    private func condition(_ word: String, _ rest: [UInt8]) throws(AsmError) -> Bool {
        switch word {
        case ".ifb", ".ifnb":
            let blank = asmTrim(rest[...]).isEmpty
            return word == ".ifb" ? blank : !blank
        default: break
        }
        let toks = try asmTokenize(rest, line: line)
        if word == ".ifdef" || word == ".ifndef" || word == ".ifnotdef" {
            guard toks.count == 1, toks[0].kind == .ident else { throw AsmError("\(word) needs a symbol", line: line) }
            let name = toks[0].string
            var def = false
            if let i = symbolIndex[name] { def = symbols[i].defined || symbols[i].isSet }
            return word == ".ifdef" ? def : !def
        }
        var i = 0
        let v = try constExpr(toks, &i)
        try expectEnd(toks, i)
        switch word {
        case ".ifeq": return v == 0
        case ".ifge": return v >= 0
        case ".ifgt": return v > 0
        case ".ifle": return v <= 0
        case ".iflt": return v < 0
        default: return v != 0
        }
    }

    // MARK: macros

    private func beginMacro(_ toks: [AsmTok]) throws(AsmError) {
        guard let first = toks.first, first.kind == .ident else { throw AsmError(".macro needs a name", line: line) }
        var c = AsmCapture(kind: .macro)
        c.name = first.string
        var i = 1
        while i < toks.count {
            if toks[i].isPunct(",") { i += 1; continue }
            guard toks[i].kind == .ident else { throw AsmError("bad .macro parameter", line: line) }
            c.params.append(toks[i].string)
            var def: [UInt8]? = nil
            var req = false
            i += 1
            if i + 1 < toks.count && toks[i].isPunct(":") && toks[i + 1].kind == .ident {
                let q = toks[i + 1].string
                if q == "req" { req = true } else if q == "vararg" { c.vararg = true }
                else { throw AsmError("unknown parameter qualifier :\(q)", line: line) }
                i += 2
            }
            if i < toks.count && toks[i].isPunct("=") {
                i += 1
                var d: [UInt8] = []
                while i < toks.count && !toks[i].isPunct(",") {
                    switch toks[i].kind {
                    case .number: d.append(contentsOf: Array(String(toks[i].num).utf8))
                    case .reg: d.append(0x25); d.append(contentsOf: toks[i].text)
                    default: d.append(contentsOf: toks[i].text)
                    }
                    i += 1
                }
                def = d
            }
            c.defaults.append(def)
            c.required.append(req)
        }
        capture = c
    }

    private func endCapture(_ c: AsmCapture) throws(AsmError) {
        switch c.kind {
        case .macro:
            macros[c.name] = AsmMacro(params: c.params, defaults: c.defaults, required: c.required, vararg: c.vararg, body: c.lines)
        case .rept:
            if c.count > 0 && !c.lines.isEmpty { try pushFrame(AsmFrame(lines: c.lines, repeatLeft: c.count)) }
        case .irp, .irpc:
            var out: [AsmLine] = []
            for v in c.values {
                for l in c.lines {
                    var t = l
                    t.text = try substitute(l.text, [c.name], [v])
                    out.append(t)
                    if out.count > limits.maxStatements { throw AsmError("too many statements after expansion", line: line) }
                }
            }
            if !out.isEmpty { try pushFrame(AsmFrame(lines: out)) }
        }
    }

    /// Split macro arguments at top-level commas, or at blanks if there are
    /// no commas.
    private func splitArgs(_ t: [UInt8], forceCommas: Bool) -> [[UInt8]] {
        var hasComma = false
        var inStr = false
        var depth = 0
        for c in t {
            if c == 0x22 { inStr.toggle() }
            if inStr { continue }
            if c == 0x28 { depth += 1 } else if c == 0x29 { depth -= 1 }
            if c == 0x2c && depth == 0 { hasComma = true }
        }
        var out: [[UInt8]] = []
        var cur: [UInt8] = []
        inStr = false
        depth = 0
        if hasComma || forceCommas {
            for c in t {
                if c == 0x22 { inStr.toggle() }
                if !inStr {
                    if c == 0x28 { depth += 1 } else if c == 0x29 { depth -= 1 }
                    if c == 0x2c && depth == 0 { out.append(asmTrim(cur[...])); cur = []; continue }
                }
                cur.append(c)
            }
            out.append(asmTrim(cur[...]))
        } else {
            for c in t {
                if c == 0x22 { inStr.toggle() }
                if !inStr && asmIsSpace(c) {
                    if !cur.isEmpty { out.append(cur); cur = [] }
                    continue
                }
                cur.append(c)
            }
            if !cur.isEmpty { out.append(cur) }
        }
        if out.count == 1 && out[0].isEmpty { return [] }
        return out
    }

    private func expandMacro(_ m: AsmMacro, _ rest: [UInt8]) throws(AsmError) {
        var args = splitArgs(rest, forceCommas: false)
        if args.count > m.params.count {
            if m.vararg && !m.params.isEmpty {
                var joined = args[m.params.count - 1]
                for k in m.params.count..<args.count { joined.append(0x2c); joined.append(contentsOf: args[k]) }
                args = Array(args[0..<(m.params.count - 1)]) + [joined]
            } else {
                throw AsmError("too many macro arguments", line: line)
            }
        }
        var values: [[UInt8]] = []
        for k in 0..<m.params.count {
            var v: [UInt8]
            if k < args.count && !args[k].isEmpty { v = args[k] }
            else if let d = m.defaults[k] { v = d }
            else if m.required[k] { throw AsmError("missing macro argument '\(m.params[k])'", line: line) }
            else { v = [] }
            // .altmacro: %expr is replaced by its value.
            if altMacro && v.first == 0x25 {
                let toks = try asmTokenize(Array(v[1...]), line: line)
                var i = 0
                let n = try constExpr(toks, &i)
                try expectEnd(toks, i)
                v = Array(String(n).utf8)
            }
            values.append(v)
        }
        var out: [AsmLine] = []
        for l in m.body {
            var t = l
            t.text = try substitute(l.text, m.params, values)
            t.line = line   // diagnostics point at the invocation
            out.append(t)
        }
        macroCounter += 1
        if !out.isEmpty { try pushFrame(AsmFrame(lines: out)) }
    }

    /// Replace \param, \@ and \() in a macro body line.
    private func substitute(_ t: [UInt8], _ params: [String], _ values: [[UInt8]]) throws(AsmError) -> [UInt8] {
        var out: [UInt8] = []
        var i = 0
        while i < t.count {
            let c = t[i]
            if c == 0x5c && i + 1 < t.count {
                let d = t[i + 1]
                if d == 0x40 { out.append(contentsOf: Array(String(macroCounter).utf8)); i += 2; continue }
                if d == 0x28 && i + 2 < t.count && t[i + 2] == 0x29 { i += 3; continue }
                var j = i + 1
                while j < t.count && (asmIsIdentStart(t[j]) || asmIsDigit(t[j])) && t[j] != 0x2e { j += 1 }
                let name = asmString(Array(t[(i + 1)..<j]))
                var matched = false
                for k in 0..<params.count where params[k] == name {
                    out.append(contentsOf: values[k]); matched = true; break
                }
                if matched { i = j; continue }
            }
            out.append(c)
            i += 1
            if out.count > limits.maxStatementBytes { throw AsmError("macro expansion too long", line: line) }
        }
        return out
    }

    // MARK: statements

    private func defineLabels(_ toks: [AsmTok]) throws(AsmError) {
        var i = 0
        while i + 1 < toks.count && toks[i + 1].isPunct(":") {
            try defineLabelToken(toks[i])
            i += 2
        }
    }

    private func defineLabelToken(_ t: AsmTok) throws(AsmError) {
        switch t.kind {
        case .ident:
            let idx = try symbolRef(t.string)
            try defineLabel(idx)
        case .number:
            let n = t.num
            let k = numericLabels[n] ?? 0
            numericLabels[n] = k + 1
            let idx = try symbolRef("\u{1}\(n).\(k)")
            try defineLabel(idx)
        default:
            throw AsmError("bad label", line: line)
        }
    }

    /// The expression leaf: symbols, `.` and numeric label references.
    func exprLeaf(_ t: AsmTok) throws(AsmError) -> AsmExprItem {
        if t.kind == .numRef {
            let k = numericLabels[t.num] ?? 0
            if t.text.first == 0x62 { // b
                if k == 0 { throw AsmError("no previous label \(t.num)", line: line) }
                let idx = try symbolRef("\u{1}\(t.num).\(k - 1)")
                symbols[idx].referenced = true
                return .sym(idx)
            }
            let idx = try symbolRef("\u{1}\(t.num).\(k)")
            symbols[idx].referenced = true
            if symbols[idx].line == 0 { symbols[idx].line = line }
            return .sym(idx)
        }
        let name = t.string
        if name == "." { return .sym(try tempLabelHere()) }
        let idx = try symbolRef(name)
        symbols[idx].referenced = true
        if symbols[idx].line == 0 { symbols[idx].line = line }
        if symbols[idx].isSet && symbols[idx].section == -2 { return .num(symbols[idx].value) }
        return .sym(idx)
    }

    func parseExpr(_ toks: [AsmTok], _ i: inout Int) throws(AsmError) -> AsmExpr {
        try asmParseExpr(toks, &i, line: line) { (t: AsmTok) throws(AsmError) -> AsmExprItem in try self.exprLeaf(t) }
    }

    func constExpr(_ toks: [AsmTok], _ i: inout Int) throws(AsmError) -> Int64 {
        let e = try parseExpr(toks, &i)
        guard let c = e.constant else { throw AsmError("expected an absolute expression", line: line) }
        return c
    }

    func expectEnd(_ toks: [AsmTok], _ i: Int) throws(AsmError) {
        if i < toks.count { throw AsmError("unexpected '\(toks[i].kind == .punct || toks[i].kind == .ident ? toks[i].string : "token")'", line: line) }
    }

    private func expectComma(_ toks: [AsmTok], _ i: inout Int) throws(AsmError) {
        guard i < toks.count && toks[i].isPunct(",") else { throw AsmError("expected ','", line: line) }
        i += 1
    }

    private func statement(_ toks: [AsmTok], _ include: (String) -> [UInt8]?) throws(AsmError) {
        var i = 0
        while i + 1 < toks.count && toks[i + 1].isPunct(":") && (toks[i].kind == .ident || toks[i].kind == .number) {
            try defineLabelToken(toks[i])
            i += 2
        }
        if i >= toks.count { return }
        let first = toks[i]
        guard first.kind == .ident else { throw AsmError("expected an instruction or directive", line: line) }
        let name = first.string
        // sym = expr
        if i + 1 < toks.count && toks[i + 1].isPunct("=") {
            var j = i + 2
            try assign(name, toks, &j)
            try expectEnd(toks, j)
            return
        }
        if name.hasPrefix(".") {
            try directive(name, Array(toks[(i + 1)...]), include)
            return
        }
        try instruction(toks, i)
    }

    private func assign(_ name: String, _ toks: [AsmTok], _ i: inout Int) throws(AsmError) {
        let idx = try symbolRef(name)
        if symbols[idx].defined && !symbols[idx].isSet {
            throw AsmError("symbol '\(name)' is already defined", line: line)
        }
        let e = try parseExpr(toks, &i)
        symbols[idx].isSet = true
        symbols[idx].line = line
        if let c = e.constant {
            symbols[idx].section = -2
            symbols[idx].value = c
            symbols[idx].defined = true
            symbols[idx].equated = nil
        } else {
            symbols[idx].equated = e
            symbols[idx].section = -1
            symbols[idx].defined = false
        }
    }

    // MARK: sections

    private func switchSection(_ name: String, flags: UInt64?, type: UInt32?, entsize: Int) {
        previousSection = cur
        for (k, s) in sections.enumerated() where s.name == name { cur = k; return }
        var t = asmSHT_PROGBITS
        var f: UInt64 = 0
        let n = name
        if n == ".text" || n.hasPrefix(".text.") { f = asmSHF_ALLOC | asmSHF_EXECINSTR }
        else if n == ".data" || n.hasPrefix(".data.") || n == ".data1" { f = asmSHF_ALLOC | asmSHF_WRITE }
        else if n == ".rodata" || n.hasPrefix(".rodata.") || n == ".rodata1" { f = asmSHF_ALLOC }
        else if n == ".bss" || n.hasPrefix(".bss.") { f = asmSHF_ALLOC | asmSHF_WRITE; t = asmSHT_NOBITS }
        else if n == ".tdata" || n.hasPrefix(".tdata.") { f = asmSHF_ALLOC | asmSHF_WRITE | asmSHF_TLS }
        else if n == ".tbss" || n.hasPrefix(".tbss.") { f = asmSHF_ALLOC | asmSHF_WRITE | asmSHF_TLS; t = asmSHT_NOBITS }
        else if n == ".init_array" || n.hasPrefix(".init_array.") { f = asmSHF_ALLOC | asmSHF_WRITE; t = asmSHT_INIT_ARRAY }
        else if n == ".fini_array" || n.hasPrefix(".fini_array.") { f = asmSHF_ALLOC | asmSHF_WRITE; t = asmSHT_FINI_ARRAY }
        else if n == ".preinit_array" { f = asmSHF_ALLOC | asmSHF_WRITE; t = asmSHT_PREINIT_ARRAY }
        else if n.hasPrefix(".note") { t = asmSHT_NOTE }
        if let fl = flags { f = fl }
        if let ty = type { t = ty }
        sections.append(AsmSection(name: name, type: t, flags: f, align: 1, entsize: entsize))
        cur = sections.count - 1
    }

    private func sectionDirective(_ args: [AsmTok]) throws(AsmError) {
        var i = 0
        var name = ""
        // A section name: identifier pieces (.text.foo), or a string.
        if i < args.count && args[i].kind == .string { name = args[i].string; i += 1 }
        else {
            while i < args.count && (args[i].kind == .ident || args[i].isPunct("-") || args[i].kind == .number) {
                name += args[i].kind == .number ? String(args[i].num) : args[i].string
                i += 1
            }
        }
        if name.isEmpty { throw AsmError(".section needs a name", line: line) }
        var flags: UInt64? = nil
        var type: UInt32? = nil
        var entsize = 0
        if i < args.count {
            try expectComma(args, &i)
            guard i < args.count, args[i].kind == .string else { throw AsmError("expected a flags string", line: line) }
            var f: UInt64 = 0
            for c in args[i].text {
                switch c {
                case 0x61: f |= asmSHF_ALLOC
                case 0x77: f |= asmSHF_WRITE
                case 0x78: f |= asmSHF_EXECINSTR
                case 0x4d: f |= asmSHF_MERGE
                case 0x53: f |= asmSHF_STRINGS
                case 0x54: f |= asmSHF_TLS
                default: throw AsmError("unsupported section flag '\(asmString([c]))'", line: line)
                }
            }
            flags = f
            i += 1
            if i < args.count {
                try expectComma(args, &i)
                guard i + 1 < args.count, args[i].isPunct("@") || args[i].isPunct("%"), args[i + 1].kind == .ident else {
                    throw AsmError("expected @type", line: line)
                }
                switch args[i + 1].string {
                case "progbits": type = asmSHT_PROGBITS
                case "nobits": type = asmSHT_NOBITS
                case "note": type = asmSHT_NOTE
                case "init_array": type = asmSHT_INIT_ARRAY
                case "fini_array": type = asmSHT_FINI_ARRAY
                case "preinit_array": type = asmSHT_PREINIT_ARRAY
                default: throw AsmError("unsupported section type", line: line)
                }
                i += 2
                if i < args.count {
                    try expectComma(args, &i)
                    let n = try constExpr(args, &i)
                    if n < 0 || n > 4096 { throw AsmError("bad entry size", line: line) }
                    entsize = Int(n)
                }
            }
        }
        try expectEnd(args, i)
        switchSection(name, flags: flags, type: type, entsize: entsize)
    }

    // MARK: directives

    private func symbolNames(_ args: [AsmTok]) throws(AsmError) -> [Int] {
        var out: [Int] = []
        var i = 0
        while i < args.count {
            guard args[i].kind == .ident else { throw AsmError("expected a symbol name", line: line) }
            out.append(try symbolRef(args[i].string))
            i += 1
            if i < args.count { try expectComma(args, &i) }
        }
        return out
    }

    private func directive(_ name: String, _ args: [AsmTok], _ include: (String) -> [UInt8]?) throws(AsmError) {
        var i = 0
        switch name {
        case ".text", ".data", ".bss":
            try expectEnd(args, 0)
            switchSection(name, flags: nil, type: nil, entsize: 0)
        case ".section":
            try sectionDirective(args)
        case ".pushsection":
            if sectionStack.count >= limits.maxNesting { throw AsmError("section stack too deep", line: line) }
            sectionStack.append((cur, previousSection))
            try sectionDirective(args)
        case ".popsection":
            guard let (c, p) = sectionStack.popLast() else { throw AsmError(".popsection without .pushsection", line: line) }
            cur = c; previousSection = p
        case ".previous":
            let c = cur; cur = previousSection; previousSection = c
        case ".globl", ".global", ".weak", ".local", ".hidden", ".protected", ".internal":
            for s in try symbolNames(args) {
                symbols[s].declared = true
                switch name {
                case ".weak": symbols[s].bind = .weak
                case ".local": symbols[s].bind = .local
                case ".hidden": symbols[s].visibility = 2
                case ".protected": symbols[s].visibility = 3
                case ".internal": symbols[s].visibility = 1
                default: if symbols[s].bind != .weak { symbols[s].bind = .global }
                }
            }
        case ".type":
            guard args.count >= 3, args[0].kind == .ident, args[1].isPunct(",") else { throw AsmError(".type sym, @type", line: line) }
            let s = try symbolRef(args[0].string)
            symbols[s].declared = true
            var k = 2
            if args[k].isPunct("@") || args[k].isPunct("%") { k += 1 }
            guard k < args.count, args[k].kind == .ident || args[k].kind == .string else { throw AsmError("bad .type", line: line) }
            switch args[k].string {
            case "function", "STT_FUNC": symbols[s].type = asmSTT_FUNC
            case "object", "STT_OBJECT": symbols[s].type = asmSTT_OBJECT
            case "notype", "STT_NOTYPE": symbols[s].type = asmSTT_NOTYPE
            case "tls_object", "STT_TLS": symbols[s].type = asmSTT_TLS
            default: throw AsmError("unsupported symbol type", line: line)
            }
            try expectEnd(args, k + 1)
        case ".size":
            guard args.count >= 3, args[0].kind == .ident, args[1].isPunct(",") else { throw AsmError(".size sym, expr", line: line) }
            let s = try symbolRef(args[0].string)
            i = 2
            symbols[s].sizeExpr = try parseExpr(args, &i)
            try expectEnd(args, i)
        case ".p2align", ".balign", ".align":
            let v = try constExpr(args, &i)
            var align: Int64
            if name == ".p2align" {
                if v < 0 || v > 16 { throw AsmError("alignment too large", line: line) }
                align = Int64(1) << v
            } else {
                if v < 0 || v > 65536 { throw AsmError("alignment too large", line: line) }
                align = v == 0 ? 1 : v
                if align & (align - 1) != 0 { throw AsmError("alignment must be a power of 2", line: line) }
            }
            var fill: UInt8? = nil
            var maxSkip = 0
            if i < args.count {
                try expectComma(args, &i)
                if i < args.count && !args[i].isPunct(",") {
                    let f = try constExpr(args, &i)
                    fill = UInt8(truncatingIfNeeded: f)
                }
                if i < args.count {
                    try expectComma(args, &i)
                    let m = try constExpr(args, &i)
                    if m < 0 || m > 65536 { throw AsmError("bad max skip", line: line) }
                    maxSkip = Int(m)
                }
            }
            try expectEnd(args, i)
            try emitAlign(Int(align), fill: fill, maxSkip: maxSkip)
        case ".byte", ".short", ".word", ".hword", ".value", ".2byte", ".long", ".int", ".4byte", ".quad", ".8byte":
            let size: Int
            switch name {
            case ".byte": size = 1
            case ".short", ".word", ".hword", ".value", ".2byte": size = 2
            case ".long", ".int", ".4byte": size = 4
            default: size = 8
            }
            if args.isEmpty { return }
            while true {
                let e = try parseExpr(args, &i)
                try emitValue(e, size: size)
                if i >= args.count { break }
                try expectComma(args, &i)
            }
        case ".ascii", ".asciz", ".string":
            while i < args.count {
                guard args[i].kind == .string else { throw AsmError("expected a string", line: line) }
                var b = args[i].text
                if name != ".ascii" { b.append(0) }
                try emit(b)
                i += 1
                if i < args.count { try expectComma(args, &i) }
            }
        case ".zero", ".skip", ".space":
            let n = try constExpr(args, &i)
            var fill: Int64 = 0
            if i < args.count && name != ".zero" { try expectComma(args, &i); fill = try constExpr(args, &i) }
            try expectEnd(args, i)
            if n < 0 || n > Int64(limits.maxSectionBytes) { throw AsmError("size out of range", line: line) }
            try emitFill(Int(n), UInt8(truncatingIfNeeded: fill))
        case ".fill":
            let n = try constExpr(args, &i)
            var size: Int64 = 1
            var value: Int64 = 0
            if i < args.count { try expectComma(args, &i); size = try constExpr(args, &i) }
            if i < args.count { try expectComma(args, &i); value = try constExpr(args, &i) }
            try expectEnd(args, i)
            if size < 0 || size > 8 { throw AsmError(".fill size must be 0 to 8", line: line) }
            if n < 0 || n > Int64(limits.maxSectionBytes) || n * size > Int64(limits.maxSectionBytes) { throw AsmError("size out of range", line: line) }
            if value == 0 || size <= 1 { try emitFill(Int(n * size), UInt8(truncatingIfNeeded: value)) }
            else {
                var unit: [UInt8] = []
                asmAppendLE(&unit, value, Int(size))
                // GNU as: the value is at most 4 bytes, the rest zero.
                for k in 4..<max(4, Int(size)) where k < unit.count { unit[k] = 0 }
                var b: [UInt8] = []
                for _ in 0..<n { b.append(contentsOf: unit) }
                try emit(b)
            }
        case ".incbin":
            guard i < args.count, args[i].kind == .string else { throw AsmError(".incbin needs a file name", line: line) }
            let path = args[i].string
            i += 1
            var skip: Int64 = 0
            var count: Int64 = -1
            if i < args.count { try expectComma(args, &i); skip = try constExpr(args, &i) }
            if i < args.count { try expectComma(args, &i); count = try constExpr(args, &i) }
            try expectEnd(args, i)
            guard let data = include(path) else { throw AsmError("can't read '\(path)'", line: line) }
            includedBytes += data.count
            if includedBytes > limits.maxIncludeBytes { throw AsmError("too much .incbin data", line: line) }
            if skip < 0 || skip > Int64(data.count) { throw AsmError(".incbin skip out of range", line: line) }
            var end = data.count
            if count >= 0 { if count > Int64(data.count) - skip { throw AsmError(".incbin count out of range", line: line) }; end = Int(skip + count) }
            try emit(Array(data[Int(skip)..<end]))
        case ".set", ".equ", ".equiv":
            guard args.count >= 3, args[0].kind == .ident, args[1].isPunct(",") else { throw AsmError("\(name) sym, expr", line: line) }
            let sname = args[0].string
            if name == ".equiv", let s = symbolIndex[sname], symbols[s].defined || symbols[s].isSet {
                throw AsmError("symbol '\(sname)' is already defined", line: line)
            }
            i = 2
            try assign(sname, args, &i)
            try expectEnd(args, i)
        case ".purgem":
            guard args.count == 1, args[0].kind == .ident else { throw AsmError(".purgem needs a macro name", line: line) }
            if macros.removeValue(forKey: args[0].string) == nil { throw AsmError("no macro '\(args[0].string)'", line: line) }
        case ".altmacro": altMacro = true
        case ".noaltmacro": altMacro = false
        case ".file", ".ident", ".code64", ".att_syntax", ".warning", ".loc", ".globl_end":
            break
        case ".intel_syntax":
            throw AsmError("Intel syntax is not supported", line: line)
        case ".error", ".err", ".abort":
            var msg = "\(name) directive"
            if let s = args.first, s.kind == .string { msg = s.string }
            throw AsmError(msg, line: line)
        case ".end":
            frames.removeAll()
        default:
            throw AsmError("unsupported directive \(name)", line: line)
        }
    }

    // MARK: instructions

    private func instruction(_ toks: [AsmTok], _ start: Int) throws(AsmError) {
        var i = start
        var inst = AsmInst(mnemonic: asmLower(toks[i].string))
        i += 1
        // rep / lock written before the instruction on the same line.
        while i < toks.count && toks[i].kind == .ident && inst.prefixes.count < 4 {
            let p: UInt8
            switch inst.mnemonic {
            case "rep", "repe", "repz": p = 0xf3
            case "repne", "repnz": p = 0xf2
            case "lock": p = 0xf0
            default: p = 0
            }
            if p == 0 { break }
            inst.prefixes.append(p)
            inst.mnemonic = asmLower(toks[i].string)
            i += 1
        }
        while i < toks.count {
            if toks[i].isPunct("*") {
                inst.indirect = true
                i += 1
            }
            inst.ops.append(try operand(toks, &i))
            if inst.ops.count > 4 { throw AsmError("too many operands", line: line) }
            if i < toks.count { try expectComma(toks, &i) }
            else { break }
        }
        let enc: AsmEncoded
        do { enc = try asmEncode(inst) } catch { throw AsmError(error.message, line: line) }
        switch enc {
        case .bytes(let b, let f): try emit(b, f)
        case .branch(let cc, let t): try emitBranch(cc: cc, target: t)
        }
    }

    private func operand(_ toks: [AsmTok], _ i: inout Int) throws(AsmError) -> AsmOperand {
        guard i < toks.count else { throw AsmError("expected an operand", line: line) }
        let t = toks[i]
        if t.isPunct("$") {
            i += 1
            return .imm(try parseExpr(toks, &i))
        }
        var seg = -1
        if t.kind == .reg {
            guard let r = asmRegister(t.text) else { throw AsmError("unknown register %\(t.string)", line: line) }
            i += 1
            if i < toks.count && toks[i].isPunct(":") {
                guard r.kind == .seg else { throw AsmError("expected a segment register before ':'", line: line) }
                seg = Int(r.num)
                i += 1
            } else {
                return .reg(r)
            }
        }
        var m = AsmMem()
        m.seg = seg
        let startsMem = i < toks.count && toks[i].isPunct("(") &&
            (i + 1 < toks.count && (toks[i + 1].kind == .reg || toks[i + 1].isPunct(",")))
        if !startsMem { m.disp = try parseExpr(toks, &i) }
        if i < toks.count && toks[i].isPunct("(") {
            i += 1
            if i < toks.count && toks[i].kind == .reg {
                guard let b = asmRegister(toks[i].text) else { throw AsmError("unknown register", line: line) }
                m.base = b
                i += 1
            }
            if i < toks.count && toks[i].isPunct(",") {
                i += 1
                if i < toks.count && toks[i].kind == .reg {
                    guard let x = asmRegister(toks[i].text) else { throw AsmError("unknown register", line: line) }
                    m.index = x
                    i += 1
                }
                if i < toks.count && toks[i].isPunct(",") {
                    i += 1
                    let s = try constExpr(toks, &i)
                    guard s == 1 || s == 2 || s == 4 || s == 8 else { throw AsmError("scale must be 1, 2, 4 or 8", line: line) }
                    m.scale = UInt8(s)
                }
            }
            guard i < toks.count && toks[i].isPunct(")") else { throw AsmError("expected ')'", line: line) }
            i += 1
        } else {
            m.bare = true
        }
        return .mem(m)
    }
}

/// ASCII lowercase (mnemonics are case-insensitive).
func asmLower(_ s: String) -> String {
    var b = Array(s.utf8)
    for k in 0..<b.count where b[k] >= 0x41 && b[k] <= 0x5a { b[k] += 0x20 }
    return asmString(b)
}
