// The model as text, laid out as upstream prints it (SILPrinter.cpp).

final class StxPrinter {
    let ctx: StxContext
    var out = StxOutput()
    /// Upstream's comments: users, predecessors, demangled names.
    var comments = true

    private var uses = StxUses()
    private var transformUses = StxUses()

    init(_ ctx: StxContext) { self.ctx = ctx }

    private func put(_ n: StxName) { out.put(ctx.bytes(n)) }

    // MARK: items

    func print(_ item: StxItem) {
        switch item {
        case .stage(let n): out.put("sil_stage "); put(n); out.newline(); out.newline()
        case .imports(let names):
            for n in names { out.put("import "); put(n); out.newline() }
            out.newline()
        case .declaration(let text):
            out.put(text[...])
            out.lineStart = out.bytes.count
            out.newline(); out.newline()
        case .global(let g): global(g)
        case .function(let f): function(f)
        case .vtable(let t): vtable(t)
        case .witnessTable(let t): witnessTable(t)
        case .defaultOverrideTable(let t):
            out.put("sil_default_override_table ")
            linkage(t.linkage)
            put(t.className)
            out.put(" {"); out.newline()
            for e in t.entries {
                out.put("  ")
                ctx.write(e.replacement, &out); out.put(": ")
                ctx.write(e.original, &out); out.put(": ")
                ctx.write(e.type, &out); out.put(" : ")
                functionEntry(e.function)
                out.newline()
            }
            out.put("}"); out.newline(); out.newline()
        case .moveOnlyDeinit(let d):
            out.put("sil_moveonlydeinit ")
            attributes(d.attributes)
            if d.type.isNone { put(d.typeName) } else { ctx.write(d.type, &out) }
            out.put(" {"); out.newline(); out.put("  ")
            functionEntry(d.function)
            out.newline(); out.put("}"); out.newline(); out.newline()
        case .property(let p):
            out.put("sil_property ")
            attributes(p.attributes)
            ctx.write(p.property, &out)
            ctx.write(p.signature, &out)
            out.put(" (")
            var i = 0
            if !p.body.args.isEmpty { keyPathComponent(p.body.args[...], &i) }
            out.put(")"); out.newline()
        case .differentiabilityWitness(let w): differentiabilityWitness(w)
        case .coverageMap(let m):
            out.put("sil_coverage_map ")
            stxQuote(ctx.bytes(m.file), &out); out.put(" ")
            stxQuote(ctx.bytes(m.name), &out); out.put(" ")
            stxQuote(ctx.bytes(m.pgoName), &out); out.put(" ")
            put(m.hash)
            out.put(" {")
            if comments, let d = ctx.demangled[m.name] { out.put(byte: 9); out.put("// "); put(d) }
            out.newline()
            for r in m.regions {
                out.put("  "); out.put(r.startLine); out.put(":"); out.put(r.startColumn); out.put(" -> ")
                out.put(r.endLine); out.put(":"); out.put(r.endColumn); out.put(" : ")
                put(r.counter); out.newline()
            }
            out.put("}"); out.newline(); out.newline()
        case .scope(let s):
            out.put("sil_scope "); out.put(s.id); out.put(" { ")
            location(s.loc, comma: false)
            out.put(" parent ")
            if s.parentFunction.isEmpty { out.put(s.parentScope) } else {
                symbol(s.parentFunction); out.put(" : $"); ctx.write(s.parentType, &out)
            }
            if s.inlinedAt != 0 { out.put(" inlined_at "); out.put(s.inlinedAt - 1) }
            out.put(" }"); out.newline()
        case .visibleDecls(let names):
            out.put("/* externally visible decls: "); out.newline()
            for n in names { put(n); out.newline() }
            out.put("*/"); out.newline()
        case .fileMap(let entries):
            out.newline(); out.newline()
            out.put("// Mappings from '#fileID' to '#filePath':"); out.newline()
            for e in entries {
                out.put("//   '"); put(e.id); out.put("' => '"); put(e.path); out.put("'")
                if e.isAlternate { out.put(" (alternate)") }
                out.newline()
            }
        case .end: out.newline(); out.newline()
        }
    }

    private func linkage(_ n: StxName) { if !n.isEmpty { put(n); out.put(" ") } }

    private func attributes(_ list: [StxType]) { for a in list { ctx.write(a, &out); out.put(" ") } }

    private func symbol(_ n: StxName) {
        out.put("@")
        var plain = !n.isEmpty
        for c in ctx.bytes(n) where !(StxParser.isIdent(c) || c == 0x2e) { plain = false }
        if plain { put(n) } else { stxQuote(ctx.bytes(n), &out) }
    }

    /// `@f`, tab, `// name`
    private func functionEntry(_ f: StxName) {
        symbol(f)
        if comments, let d = ctx.demangled[f] { out.put(byte: 9); out.put("// "); put(d) }
    }

    private func headComment(_ n: StxName) -> Bool {
        guard comments, let d = ctx.demangled[n] else { return false }
        out.put("// "); put(d)
        return true
    }

    private func global(_ g: StxGlobal) {
        if headComment(g.name) { out.newline() }
        if comments && !g.clangName.isEmpty { out.put("// clang name: "); put(g.clangName); out.newline() }
        out.put("sil_global ")
        linkage(g.linkage)
        attributes(g.attributes)
        symbol(g.name)
        out.put(" : ")
        ctx.write(g.type, &out)
        if let b = g.initializer {
            out.put(" = {"); out.newline()
            prepare(b)
            let n = b.insts.count
            for i in 0..<n { instruction(b, b.insts[i], i, transform: 0, isInitializerValue: i == n - 1) }
            out.put("}"); out.newline()
        }
        out.newline(); out.newline()
    }

    private func function(_ f: StxFunction) {
        let debug = !f.location.isEmpty
        if debug { out.newline() }
        if headComment(f.name) {
            if debug { location(f.location, comma: true) }
            out.newline()
        }
        if comments && !f.isolation.isEmpty { out.put("// Isolation: "); put(f.isolation); out.newline() }
        if comments && !f.clangName.isEmpty { out.put("// clang name: "); put(f.clangName); out.newline() }
        out.put("sil ")
        linkage(f.linkage)
        attributes(f.attributes)
        symbol(f.name)
        out.put(" : $")
        ctx.write(f.type, &out)
        if f.body != nil || !f.effects.isEmpty {
            if let n = f.entryCount { out.put(" !function_entry_count("); out.put(n); out.put(")") }
            out.put(" {"); out.newline()
            effects(f.effects)
            if let b = f.body { body(b) }
            out.put("} // end sil function '"); put(f.name); out.put("'")
        }
        out.newline(); out.newline()
    }

    private func effects(_ list: [StxEffects]) {
        for g in list {
            out.put("[")
            if g.argument < 0 { out.put("global: ") } else { out.put("%"); out.put(UInt32(g.argument)); out.put(": ") }
            var first = true
            for e in g.effects {
                if !first { out.put(g.argument < 0 ? "," : ", ") }
                first = false
                switch e.kind {
                case .noescape: out.put(e.isStated ? "noescape!" : "noescape")
                case .escape: out.put(e.isStated ? "escape!" : "escape")
                case .read: out.put("read")
                case .write: out.put("write")
                case .copy: out.put("copy")
                case .destroy: out.put("destroy")
                case .allocate: out.put("allocate")
                case .deinitBarrier: out.put("deinit_barrier")
                }
                // Upstream prints `read ` with its path even if that is empty.
                let always = g.argument >= 0 && e.kind != .noescape && e.kind != .escape
                if always || !e.path.isEmpty { out.put(" "); path(e.path) }
                if e.kind == .escape {
                    out.put(e.isExclusive ? " => " : " -> ")
                    if e.toArgument < 0 { out.put("%r") } else { out.put("%"); out.put(UInt32(e.toArgument)) }
                    if !e.toPath.isEmpty { out.put("."); path(e.toPath) }
                }
            }
            out.put("]"); out.newline()
        }
    }

    private func path(_ p: [StxPathComponent]) {
        var first = true
        for c in p {
            if !first { out.put(".") }
            first = false
            switch c.kind {
            case .structField: out.put("s"); out.put(c.index)
            case .tupleField: out.put(c.index)
            case .enumCase: out.put("e"); out.put(c.index)
            case .classField: out.put("c"); out.put(c.index)
            case .indexedElement: out.put("i"); out.put(c.index)
            case .tailElements: out.put("ct")
            case .existential: out.put("x")
            case .vectorBase: out.put("b")
            case .anyClassField: out.put("c*")
            case .anyIndexedElement: out.put("i*")
            case .anyValueFields: out.put("v**")
            case .anything: out.put("**")
            }
        }
    }

    // MARK: tables

    private func vtable(_ t: StxVTable) {
        out.put("sil_vtable ")
        attributes(t.attributes)
        if t.classType.isNone { put(t.className) } else { ctx.write(t.classType, &out) }
        out.put(" {"); out.newline()
        for c in t.conformances {
            if let conf = c.conformance { out.put("  conformance "); conformance(conf) }
            else { out.put("  no_conformance "); put(c.protocol) }
            out.newline()
        }
        for e in t.entries {
            out.put("  ")
            ctx.write(e.method, &out)
            out.put(": ")
            if !e.type.isNone { ctx.write(e.type, &out); out.put(" : ") }
            symbol(e.function)
            switch e.kind {
            case .normal: break
            case .inherited: out.put(" [inherited]")
            case .override: out.put(" [override]")
            }
            if e.isNonOverridden { out.put(" [nonoverridden]") }
            if comments, let d = ctx.demangled[e.function] { out.put(byte: 9); out.put("// "); put(d) }
            out.newline()
        }
        out.put("}"); out.newline(); out.newline()
    }

    private func conformance(_ c: StxConformance) {
        for s in c.steps {
            ctx.write(s.type, &out)
            if let args = s.arguments {
                out.put(": specialize <")
                var first = true
                for a in args { if !first { out.put(", ") }; first = false; ctx.write(a, &out) }
                out.put("> (")
            } else { out.put(": inherit (") }
        }
        if !c.signature.isNone { ctx.write(c.signature, &out); out.put(" ") }
        ctx.write(c.type, &out)
        out.put(": ")
        put(c.protocol)
        if !c.builtinType.isNone { out.put(" type "); ctx.write(c.builtinType, &out) }
        else if !c.module.isEmpty { out.put(" module "); put(c.module) }
        for _ in c.steps { out.put(")") }
    }

    private func witnessTable(_ t: StxWitnessTable) {
        out.put(t.isDefault ? "sil_default_witness_table " : "sil_witness_table ")
        linkage(t.linkage)
        attributes(t.attributes)
        if t.isDefault { put(t.protocol) } else { conformance(t.conformance) }
        if t.isDeclaration { out.newline(); out.newline(); return }
        out.put(" {"); out.newline()
        for e in t.entries {
            out.put("  ")
            switch e {
            case .method(let d, let type, let f):
                out.put("method ")
                ctx.write(d, &out); out.put(": ")
                if !type.isNone { ctx.write(type, &out); out.put(" : ") }
                if f.isEmpty { out.put("nil") } else { functionEntry(f) }
            case .associatedType(let n, let type):
                out.put("associated_type "); put(n); out.put(": "); ctx.write(type, &out)
            case .associatedConformance(let names, let proto, let conf, let type):
                out.put("associated_conformance (")
                var first = true
                for n in names { if !first { out.put(".") }; first = false; put(n) }
                out.put(": "); put(proto); out.put("): ")
                if let conf { conformance(conf) } else { out.put("dependent "); ctx.write(type, &out) }
            case .baseProtocol(let n, let conf):
                out.put("base_protocol "); put(n); out.put(": "); conformance(conf)
            case .conditionalConformance(let type, let proto, let conf, let dependent):
                out.put("conditional_conformance ("); ctx.write(type, &out)
                out.put(": "); put(proto); out.put("): ")
                if let conf { conformance(conf) } else { out.put("dependent "); ctx.write(dependent, &out) }
            case .noDefault: out.put("no_default")
            }
            out.newline()
        }
        out.put("}"); out.newline(); out.newline()
    }

    private func differentiabilityWitness(_ w: StxDifferentiabilityWitness) {
        if comments, let d = ctx.demangled[w.original] { out.put("// differentiability witness for "); put(d); out.newline() }
        out.put("sil_differentiability_witness ")
        linkage(w.linkage)
        attributes(w.attributes)
        if !w.signature.isNone { ctx.write(w.signature, &out); out.put(" ") }
        symbol(w.original); out.put(" : $"); ctx.write(w.type, &out)
        guard let ds = w.derivatives else { out.newline(); out.newline(); return }
        out.put(" {"); out.newline()
        for d in ds {
            out.put("  "); put(d.kind); out.put(": "); symbol(d.function); out.put(" : $"); ctx.write(d.type, &out); out.newline()
        }
        out.put("}"); out.newline(); out.newline()
    }

    // MARK: bodies

    private func prepare(_ b: StxBody) {
        guard comments else { return }
        uses.compute(b.insts[...], b, ctx, numbers: Int(b.numberCount))
        uses.apply(b.useOrders.prefix { $0.transform == 0 }, b)
    }

    private func body(_ b: StxBody) {
        prepare(b)
        var predecessors: [[UInt32]] = []
        var headers: [Bool] = []
        if comments {
            predecessors = b.blocks.count > 1 || !b.blocks.isEmpty && !b.successors(0).isEmpty ? b.predecessors() : [[]]
            for o in b.predecessorOrders { predecessors[Int(o.key)] = Array(b.words[o.words]) }
            headers = b.loopHeaders()
        }
        for (i, block) in b.blocks.enumerated() {
            if i > 0 { out.newline() }
            if comments {
                argumentComments(b, block, uses)
                if !block.debugName.isEmpty { out.put("// "); put(block.debugName); out.newline() }
                if headers[i] != block.loopHeaderDiffers { out.put("// Loop header"); out.newline() }
            }
            blockLabel(b, block, UInt32(i))
            if comments, !predecessors[i].isEmpty {
                out.pad(to: 50)
                out.put("// Preds:")
                for p in predecessors[i] { out.put(" bb"); out.put(p) }
            }
            out.newline()
            for k in block.insts { instruction(b, b.insts[k], k, transform: 0, isInitializerValue: false) }
        }
    }

    private func argumentComments(_ b: StxBody, _ block: StxBlock, _ uses: StxUses) {
        for i in 0..<block.argCount {
            let number = block.firstNumber + UInt32(i)
            let users = uses.users(of: Int(number))
            let name = b.blockArgs[block.firstArg + i].name
            if users.isEmpty && name.isEmpty { continue }
            out.put("// %"); out.put(number)
            if !name.isEmpty { out.put(" \""); put(name); out.put("\"") }
            if !users.isEmpty {
                out.pad(to: 50)
                out.put("// user"); userList(users)
            }
            out.newline()
        }
    }

    /// `s: %1, %2`
    private func userList(_ users: ArraySlice<UInt32>) {
        if users.count != 1 { out.put("s") }
        out.put(": ")
        var first = true
        for u in users { out.put(first ? "%" : ", %"); first = false; out.put(u) }
    }

    private func blockLabel(_ b: StxBody, _ block: StxBlock, _ index: UInt32) {
        out.put("bb"); out.put(index)
        if block.argCount > 0 {
            out.put("(")
            for i in 0..<block.argCount {
                if i > 0 { out.put(", ") }
                let a = b.blockArgs[block.firstArg + i]
                out.put("%"); out.put(block.firstNumber + UInt32(i)); out.put(" : ")
                let f = StxBlockArgument.Flags.self
                if a.flags & f.noImplicitCopy != 0 { out.put("@noImplicitCopy ") }
                if a.flags & f.eagerMove != 0 { out.put("@_eagerMove ") }
                if a.flags & f.lexical != 0 { out.put("@_lexical ") }
                if a.flags & f.closureCapture != 0 { out.put("@closureCapture ") }
                if a.flags & f.reborrow != 0 { out.put("@reborrow ") }
                if a.flags & f.pointerEscape != 0 { out.put("@pointer_escape ") }
                if a.flags & f.inferredImmutable != 0 { out.put("@inferredImmutable ") }
                if !a.ownership.isEmpty { out.put("@"); put(a.ownership); out.put(" ") }
                ctx.write(a.type, &out)
            }
            out.put(")")
        }
        out.put(":")
    }

    private func value(_ a: StxArg) {
        if a.a == StxArg.undef { out.put("undef") } else { out.put("%"); out.put(a.a) }
        if a.b != 0 { out.put(" : "); ctx.write(StxSILType(bits: a.b), &out) }
    }

    private func location(_ l: StxLocation, comma: Bool) {
        if !l.file.isEmpty {
            out.put(comma ? ", loc " : "loc ")
            if l.isAutoGenerated { out.put("* ") }
            stxQuote(ctx.bytes(l.file), &out)
            out.put(":"); out.put(l.line); out.put(":"); out.put(l.column)
        }
        if l.scope != 0 { out.put(comma || !l.file.isEmpty ? ", scope " : "scope "); out.put(l.scope - 1) }
    }

    private func instruction(_ b: StxBody, _ inst: StxInst, _ index: Int, transform: UInt32, isInitializerValue: Bool) {
        let args = b.args(inst)
        if comments, inst.op == .function_ref || inst.op == .dynamic_function_ref || inst.op == .prev_dynamic_function_ref,
           let s = args.first, let d = ctx.demangled[StxName(id: s.a)] {
            out.put(transform == 0 ? "  // " : "    // ")
            put(ctx.grammar.opNames[Int(inst.op.rawValue)])
            out.put(" ")
            put(d)
            out.newline()
            // Upstream indents the comment instead of the instruction.
            out.put("  ")
        } else { out.put(transform == 0 ? "  " : "    ") }
        if inst.resultCount == 1 {
            if isInitializerValue { out.put("%initval = ") } else { out.put("%"); out.put(inst.number); out.put(" = ") }
        } else if inst.resultCount > 1 {
            for i in 0..<UInt32(inst.resultCount) { out.put(i == 0 ? "(%" : ", %"); out.put(inst.number + i) }
            out.put(") = ")
        }
        put(ctx.grammar.opNames[Int(inst.op.rawValue)])
        out.put(" ")
        let g = ctx.grammar
        var i = args.startIndex
        format(g.starts[Int(inst.op.rawValue)], g.starts[Int(inst.op.rawValue) + 1], b, args, &i, transform)
        let locations = transform == 0 ? b.locations : b.transformLocations
        if index < locations.count { location(locations[index], comma: true) }
        if comments { lineComment(b, inst, args, transform) }
        out.newline()
    }

    private func lineComment(_ b: StxBody, _ inst: StxInst, _ args: ArraySlice<StxArg>, _ transform: UInt32) {
        var started = false
        func section() {
            if started { out.put("; ") } else { out.pad(to: 50); out.put("// "); started = true }
        }
        let extra = inst.extra == 0 ? StxInstExtra() : b.extras[Int(inst.extra) - 1]
        if !extra.defaultCase.isNone { section(); ctx.write(extra.defaultCase, &out) }
        if !extra.typeDefs.isEmpty {
            section()
            out.put("type-defs: ")
            var first = true
            for w in b.words[extra.typeDefs] { out.put(first ? "%" : ", %"); first = false; out.put(w) }
        }
        if inst.resultCount == 0 { section(); out.put("id: %"); out.put(inst.number) } else {
            let n = Int(inst.number), m = n + Int(inst.resultCount)
            let users = transform == 0 ? uses.users[Int(uses.starts[n])..<Int(uses.starts[m])]
                : transformUses.users[Int(transformUses.starts[n])..<Int(transformUses.starts[m])]
            if !users.isEmpty { section(); out.put("user"); userList(users) }
        }
        if !extra.ownership.isEmpty {
            section()
            out.put("ownership: ")
            var first = true
            for w in b.words[extra.ownership] {
                if !first { out.put(", ") }
                first = false
                if w == 0 { out.put("-") } else { put(StxName(id: w)) }
            }
        }
    }

    /// The transform of a debug_value, in its braces.
    private func transformBlock(_ b: StxBody, _ id: UInt32) {
        out.put(", transform {"); out.newline()
        let t = b.transforms[Int(id)]
        if comments {
            transformUses.compute(b.transformInsts[t.insts], b, ctx, numbers: b.numbers(ofTransform: t))
            if !b.useOrders.isEmpty { transformUses.apply(orders(b, id + 1), b) }
            argumentComments(b, t, transformUses)
        }
        out.put("  ")
        blockLabel(b, t, 0)
        out.newline()
        for k in t.insts { instruction(b, b.transformInsts[k], k, transform: id + 1, isInitializerValue: false) }
        out.put("  }")
    }

    private func orders(_ b: StxBody, _ transform: UInt32) -> ArraySlice<StxOrder> {
        var lo = 0, hi = b.useOrders.count
        while lo < hi { let m = (lo + hi) / 2; if b.useOrders[m].transform < transform { lo = m + 1 } else { hi = m } }
        var end = lo
        while end < b.useOrders.count && b.useOrders[end].transform == transform { end += 1 }
        return b.useOrders[lo..<end]
    }

    // MARK: formats

    private func values(_ args: ArraySlice<StxArg>, _ i: inout Int) {
        var first = true
        while i < args.endIndex, args[i].kind == .value {
            if !first { out.put(", ") }
            first = false
            value(args[i])
            i += 1
        }
    }

    private func types(_ args: ArraySlice<StxArg>, _ i: inout Int, limit: Int = Int.max) {
        guard i < args.endIndex, args[i].kind == .typeArgument, limit > 0 else { return }
        var n = 0
        while i < args.endIndex, args[i].kind == .typeArgument, n < limit {
            out.put(n == 0 ? "<" : ", ")
            ctx.write(StxType(id: args[i].a), &out)
            i += 1
            n += 1
        }
        out.put(">")
    }

    private func integer(_ a: StxArg) {
        if a.kind == .bigInt { put(StxName(id: a.a)); return }
        let v = a.int
        if v < 0 { out.put("-") }
        out.put(v.magnitude)
    }

    private func counts(_ args: ArraySlice<StxArg>, _ i: inout Int) {
        while i + 1 < args.endIndex, args[i].kind == .word {
            out.put(" !"); put(StxName(id: args[i].a)); out.put("("); integer(args[i + 1]); out.put(")")
            i += 2
        }
    }

    /// Prints the arguments from `i` on by the format; the mirror image of
    /// StxParser.format.
    private func format(_ from: Int, _ to: Int, _ b: StxBody, _ args: ArraySlice<StxArg>, _ i: inout Int, _ transform: UInt32) {
        let g = ctx.grammar
        var k = from
        while k < to {
            let op = g.ops[k]
            k += 1
            switch op.code {
            case .text: out.put(g.texts[op.a][...])
            case .attributes:
                while i < args.endIndex, args[i].kind == .attribute { attribute(args, &i) }
            case .values, .bareValues: values(args, &i)
            case .optionalType:
                if i < args.endIndex, args[i].kind == .type { ctx.write(StxSILType(bits: args[i].a), &out); out.put(" "); i += 1 }
            case .typeArguments: types(args, &i)
            case .branch:
                guard i < args.endIndex else { return }
                out.put("bb"); out.put(args[i].a)
                i += 1
                if i < args.endIndex, args[i].kind == .value { out.put("("); values(args, &i); out.put(")") }
            case .counts: counts(args, &i)
            case .forwarding:
                if i < args.endIndex, args[i].kind == .forwarding { out.put(", forwarding: @"); put(StxName(id: args[i].a)); i += 1 }
            case .valueOrList:
                var n = 0
                while i + n < args.endIndex, args[i + n].kind == .value { n += 1 }
                if n != 1 { out.put("(") }
                values(args, &i)
                if n != 1 { out.put(")") }
            case .objectElements:
                values(args, &i)
                if i < args.endIndex, args[i].kind == .attribute { out.put(", [tail_elems] "); i += 1; values(args, &i) }
            case .blockCases, .valueCases, .valueBlockCases:
                while i < args.endIndex {
                    if args[i].kind == .defaultCase { out.put(", default "); i += 1 }
                    else if args[i].kind == .decl { out.put(", case "); ctx.write(StxDeclRef(id: args[i].a), &out); out.put(": "); i += 1 }
                    else if op.code == .valueBlockCases, args[i].kind == .value { out.put(", case "); value(args[i]); out.put(": "); i += 1 }
                    else { break }
                    guard i < args.endIndex else { break }
                    if op.code == .valueCases { value(args[i]); i += 1 } else {
                        out.put("bb"); out.put(args[i].a)
                        i += 1
                        counts(args, &i)
                    }
                }
            case .debugVariable:
                if i < args.endIndex, args[i].kind == .debugVariable {
                    let v = b.debugVariables[Int(args[i].a)]
                    i += 1
                    debugVariable(b, v)
                    i += v.expr.count
                }
            case .transform:
                if i < args.endIndex, args[i].kind == .transform { transformBlock(b, args[i].a); i += 1 }
            case .keyPath: keyPathPattern(args, &i)
            case .optional:
                let first = g.ops[k], second = g.ops[min(k + 1, to - 1)]
                let kind: StxArgKind
                switch first.code == .text ? second.code : first.code {
                case .value, .bareValue: kind = .value
                case .type: kind = .type
                case .string: kind = .string
                case .signature, .astType: kind = .astType
                case .block: kind = .block
                default: kind = .word
                }
                if !(i < args.endIndex && args[i].kind == kind) { k = op.a }
            default:
                guard i < args.endIndex else { return }
                let a = args[i]
                i += 1
                switch op.code {
                case .value, .bareValue: value(a)
                case .type: ctx.write(StxSILType(bits: a.a), &out)
                case .astType, .signature: ctx.write(StxType(id: a.a), &out)
                case .decl: ctx.write(StxDeclRef(id: a.a), &out)
                case .symbol: symbol(StxName(id: a.a))
                case .string: stxQuote(ctx.bytes(StxName(id: a.a)), &out)
                case .int: integer(a)
                case .hex: hexFloat(a, args)
                case .block: out.put("bb"); out.put(a.a)
                case .word: put(StxName(id: a.a))
                default: put(StxName(id: a.a)); out.put(" ")     // wordOf
                }
            }
        }
    }

    private func attribute(_ args: ArraySlice<StxArg>, _ i: inout Int) {
        let a = args[i]
        i += 1
        out.put("["); put(StxName(id: a.a))
        if a.a == ctx.words.tail_elems.id, a.flags == 2, i + 1 < args.endIndex {
            out.put(" "); ctx.write(StxSILType(bits: args[i].a), &out); out.put(" * "); value(args[i + 1])
            i += 2
        } else if a.flags > 0 {
            let isList = a.a == ctx.words.parameters.id || a.a == ctx.words.results.id
            for _ in 0..<a.flags where i < args.endIndex {
                out.put(isList ? " " : "=")
                if args[i].kind == .word { put(StxName(id: args[i].a)) } else { integer(args[i]) }
                i += 1
            }
        }
        out.put("] ")
    }

    private func hexFloat(_ a: StxArg, _ args: ArraySlice<StxArg>) {
        out.put("0x")
        let lo = UInt64(a.b) << 32 | UInt64(a.a)
        var started = false
        var shift = 76
        while shift >= 0 {
            let d = shift >= 64 ? UInt8(a.flags >> UInt16(shift - 64) & 15) : UInt8(lo >> UInt64(shift) & 15)
            if d != 0 || started || shift == 0 { out.bytes.append(stxHexDigit(d)); started = true }
            shift -= 4
        }
        guard comments, let t = args.first, t.kind == .type else { return }
        out.put(" // ")
        stxFloatText(low: lo, high: a.flags, format: StxFloatFormat(ctx, StxSILType(bits: t.a)), &out)
    }

    private func debugVariable(_ b: StxBody, _ v: StxDebugVariable) {
        if !v.name.isEmpty {
            out.put(v.isLet ? ", let, " : ", var, ")
            if !v.loc.isEmpty {
                out.put("(name "); stxQuoteRaw(ctx.bytes(v.name), &out)
                location(v.loc, comma: true)
                out.put(")")
            } else { out.put("name "); stxQuoteRaw(ctx.bytes(v.name), &out) }
            if v.argno != 0 { out.put(", argno "); out.put(v.argno) }
            if !v.type.isNone { out.put(", type $"); ctx.write(v.type, &out) }
        }
        guard !v.expr.isEmpty else { return }
        out.put(", expr ")
        var first = true
        for a in b.args[v.expr] {
            if !first { out.put(":") }
            first = false
            switch a.kind {
            case .word: put(StxName(id: a.a))
            case .decl: ctx.write(StxDeclRef(id: a.a), &out)
            case .type: ctx.write(StxSILType(bits: a.a), &out)
            default: integer(a)
            }
        }
    }

    // MARK: key paths

    private func keyPathPattern(_ args: ArraySlice<StxArg>, _ i: inout Int) {
        if i < args.endIndex, args[i].kind == .astType { ctx.write(StxType(id: args[i].a), &out); out.put(" "); i += 1 }
        out.put("(")
        if i < args.endIndex, args[i].kind == .string { out.put("objc "); stxQuote(ctx.bytes(StxName(id: args[i].a)), &out); out.put("; "); i += 1 }
        guard i < args.endIndex else { return }
        out.put("root "); ctx.write(StxSILType(bits: args[i].a), &out)
        i += 1
        while i < args.endIndex, args[i].kind == .word { out.put("; "); keyPathComponent(args, &i) }
        out.put(")")
        if i < args.endIndex, args[i].kind == .typeArgument { out.put(" "); types(args, &i) }
        if i < args.endIndex, args[i].kind == .value { out.put(" ("); values(args, &i); out.put(")") }
    }

    /// The mirror image of StxParser.keyPathComponent.
    private func keyPathComponent(_ args: ArraySlice<StxArg>, _ i: inout Int) {
        func next() -> StxArg { defer { i += 1 }; return i < args.endIndex ? args[i] : StxArg(.word) }
        func function() { symbol(StxName(id: next().a)); out.put(" : "); ctx.write(StxSILType(bits: next().a), &out) }
        let kind = StxName(id: next().a), w = ctx.words
        put(kind)
        if kind == w.stored_property {
            out.put(" "); ctx.write(StxDeclRef(id: next().a), &out)
            out.put(" : "); ctx.write(StxSILType(bits: next().a), &out)
            return
        }
        if kind == w.tuple_element {
            out.put(" #"); integer(next()); out.put(" : "); ctx.write(StxSILType(bits: next().a), &out)
            return
        }
        guard kind == w.gettable_property || kind == w.settable_property else { // optional_*
            out.put(" : "); ctx.write(StxSILType(bits: next().a), &out)
            return
        }
        out.put(" "); ctx.write(StxSILType(bits: next().a), &out)
        out.put(",  id ")
        guard i < args.endIndex else { return }
        switch args[i].kind {
        case .decl: ctx.write(StxDeclRef(id: next().a), &out); out.put(" : "); ctx.write(StxType(id: next().a), &out)
        case .symbol: function()
        default: _ = next(); out.put("#"); ctx.write(StxDeclRef(id: next().a), &out)
        }
        out.put(", getter "); function()
        if i < args.endIndex, args[i].kind == .symbol { out.put(", setter "); function() }
        if i < args.endIndex, args[i].kind == .indices {
            out.put(", indices [")
            for k in 0..<next().flags {
                out.put(k == 0 ? "%$" : ", %$"); integer(next())
                out.put(" : "); ctx.write(StxSILType(bits: next().a), &out)
                out.put(" : "); ctx.write(StxSILType(bits: next().a), &out)
            }
            out.put("], indices_equals "); function()
            out.put(", indices_hash "); function()
        }
        if i < args.endIndex, args[i].kind == .word, args[i].a == w.external.id {
            let n = Int(next().flags)
            out.put(", external "); ctx.write(StxDeclRef(id: next().a), &out)
            types(args, &i, limit: n)
        }
    }
}

/// Upstream prints debug variables' names between quotes without escapes.
func stxQuoteRaw(_ s: ArraySlice<UInt8>, _ out: inout StxOutput) {
    out.bytes.append(0x22); out.put(s); out.bytes.append(0x22)
}
