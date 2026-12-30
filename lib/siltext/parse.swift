// Functions, blocks and instructions: text -> model.

/// Per-function working storage, reused from one function to the next.
struct StxFunctionScratch {
    /// By number: what the text calls the value (a number, or nameBit | name),
    /// `noResult` for an instruction without results.
    var defs: [UInt32] = []
    /// The function's `defs` while a transform's are being read.
    var outerDefs: [UInt32] = []
    var blockDefs: [UInt32] = []
    var definitions: [StxName: UInt32] = [:]
    /// The names in the text aren't already the values' (blocks') numbers.
    var remapValues = false, remapBlocks = false
    /// Comments of printed SIL: the value or block, and its list in `lists`.
    var useComments: [StxListComment] = []
    var predecessorComments: [StxListComment] = []
    var lists: [UInt32] = []
    /// The arguments' names, by number, until the block's header is read.
    var argumentNames: [(number: UInt32, name: StxName)] = []
    /// Source position per instruction, for errors found at the end.
    var positions: [Int] = []
    var loopHeaders: [UInt32] = []
    var uses = StxUses()
}

struct StxListComment {
    /// 0, or index + 1 of the transform.
    var transform: UInt32
    var first: UInt32
    /// Results of one instruction share a comment.
    var valueCount: UInt32
    var list: Range<Int>
}

extension StxParser {
    static let nameBit: UInt32 = 1 << 30
    static let noResult = UInt32.max - 1

    // MARK: values and blocks

    /// `%5`, `%name`, `undef`: the raw name until the function's end.
    @inline(__always) func valueName() throws(StxError) -> UInt32 {
        if c == 0x25 {
            pos &+= 1
            return try rawName()
        }
        if looking(atWord: "undef") { pos &+= 5; return StxArg.undef }
        throw error("expected a value")
    }

    /// A number, or an identifier as nameBit | id.
    private func rawName() throws(StxError) -> UInt32 {
        var i = pos
        var v: UInt32 = 0
        // (`%00` is a name, not `%0`.)
        while i < end && Self.isDigit(p[i]) && !(v == 0 && i != pos) && i &- pos < 9 { v = v &* 10 &+ UInt32(p[i] &- 0x30); i &+= 1 }
        if i > pos && !(i < end && Self.isIdent(p[i])) && v < Self.nameBit { pos = i; return v }
        let n = try word("expected a value's name")
        if n.id >= Self.nameBit { throw error("too many names") }
        return Self.nameBit | n.id
    }

    @inline(__always) var atValue: Bool { c == 0x25 || c == 0x75 && looking(atWord: "undef") }

    /// Reads a value; `typed`: also ` : $T` if it is there. Only an undef must
    /// have one, unless the instruction gives it (`tuple $(A, B) (undef, %1)`).
    func value(_ body: StxBody, typed: Bool) throws(StxError) {
        gap()
        let v = try valueName()
        var t = StxSILType.none
        if typed {
            let save = pos
            gap()
            if c == 0x3a {
                pos &+= 1
                gap()
                // `init_existential_ref %1 : $A : $B`: the second one isn't ours.
                t = try silType()
            } else { pos = save }
        }
        body.args.append(StxArg(.value, v, t.bits))
    }

    /// A comma-separated list of values, maybe empty.
    func values(_ body: StxBody, typed: Bool) throws(StxError) {
        gap()
        guard atValue else { return }
        while true {
            try value(body, typed: typed)
            let save = pos
            gap()
            guard c == 0x2c else { pos = save; return }
            pos &+= 1
            gap()
            if !atValue { pos = save; return }
        }
    }

    /// A block's raw name: N for `bbN`, else nameBit | id.
    func blockName() throws(StxError) -> UInt32 {
        gap()
        if c == 0x62 && at(1) == 0x62 && Self.isDigit(at(2)) {
            let save = pos
            pos &+= 2
            let v = try index()
            if !Self.isIdent(c) { return v }
            pos = save
        }
        let n = try word("expected a block")
        return Self.nameBit | n.id
    }

    // MARK: declaration references

    func declRef() throws(StxError) -> StxDeclRef {
        gap()
        guard c == 0x23 else { throw error("expected a declaration reference (#...)") }
        pos &+= 1
        elemStack.removeAll(keepingCapacity: true)
        // The path.
        var joined = false
        while true {
            var e = StxTypeElem(label: .none, flags: StxElemFlags.path | (joined ? StxElemFlags.joined : 0))
            joined = false
            if c == 0x22 { // an operator
                e.label = try string()
                e.flags |= StxElemFlags.string
            } else if c == 0x3c, Self.isIdent(at(1)) { // <anonymous function>
                let s = pos
                while pos < end && p[pos] != 0x3e && p[pos] != 10 { pos &+= 1 }
                guard c == 0x3e else { throw error("expected '>'") }
                pos &+= 1
                e.label = try name(s, pos)
                // `#<abstract function>Frame.kind`: a type in a function.
                if Self.isIdent(c) { joined = true; elemStack.append(e); continue }
            } else {
                e.label = try declWord()
                if wordEscaped { e.flags |= StxElemFlags.labelEscaped }
            }
            elemStack.append(e)
            guard c == 0x2e, pos + 1 < end, p[pos + 1] != 0x2e else { break }
            pos &+= 1
        }
        // `!getter.foreign`
        while c == 0x21 || c == 0x2e && elemStack.count > 1 && elemStack[elemStack.count - 1].flags & (StxElemFlags.bang | StxElemFlags.dot) != 0 {
            let flag = c == 0x21 ? StxElemFlags.bang : StxElemFlags.dot
            pos &+= 1
            if c == 0x3c { // !jvp.SUS.<T>
                let keep = elemStack
                let sig = try genericSignature()
                elemStack = keep
                elemStack.append(StxTypeElem(label: .none, type: sig, flags: flag))
                continue
            }
            elemStack.append(StxTypeElem(label: try declWord(), flags: flag))
        }
        if ctx.typeCount >= limits.types { throw error("too many types") }
        let t = ctx.internType(.declRef, elemStack[...])
        elemStack.removeAll(keepingCapacity: true)
        return StxDeclRef(id: t.id)
    }

    /// An identifier, or an unquoted operator as older SIL writes it.
    private func declWord() throws(StxError) -> StxName {
        if atWord || Self.isDigit(c) || c == 0x24 { return try word() }
        let s = pos
        while pos < end, isOperator(p[pos]) { pos &+= 1 }
        if s == pos { throw error("expected a declaration's name") }
        wordEscaped = false
        return try name(s, pos)
    }

    private func isOperator(_ ch: UInt8) -> Bool {
        switch ch {
        case 0x2b, 0x2d, 0x2a, 0x2f, 0x25, 0x3d, 0x3c, 0x3e, 0x26, 0x7c, 0x5e, 0x7e, 0x3f: return true
        case 0x21: return !Self.isIdent(at(1))
        default: return false
        }
    }

    // MARK: symbols

    func symbol() throws(StxError) -> StxName {
        gap()
        guard c == 0x40 else { throw error("expected a symbol (@...)") }
        pos &+= 1
        if c == 0x22 { return try string() }
        let start = pos
        while pos < end && (Self.isIdent(p[pos]) || p[pos] == 0x2e) { pos &+= 1 }
        if pos == start { throw error("expected a symbol's name") }
        return try name(start, pos)
    }

    // MARK: formats

    /// Text from a format string. Word characters at its end must end a word.
    func match(_ t: [UInt8]) -> Bool {
        let save = pos
        // As printed.
        var i = 0
        let n = t.count
        if pos &+ n <= end {
            while i < n && p[pos &+ i] == t[i] { i &+= 1 }
            if i == n {
                if !(Self.isIdent(t[n - 1]) && Self.isIdent(at(n))) { pos &+= n; return true }
                return false
            }
        }
        // With other spacing.
        i = 0
        while i < n {
            if t[i] == 0x20 { i += 1; continue }
            gap()
            var last: UInt8 = 0
            while i < n && t[i] != 0x20 {
                // Punctuation may be spaced out too: `) : `, `',' @`.
                if last != 0 && !(Self.isIdent(last) && Self.isIdent(t[i])) { gap() }
                if c != t[i] || pos >= end { pos = save; return false }
                last = t[i]
                pos &+= 1
                i += 1
            }
            if Self.isIdent(last) && Self.isIdent(c) { pos = save; return false }
        }
        return true
    }

    private func unexpected(_ t: [UInt8]) -> StxError {
        // The first character that matters; StaticString messages only.
        for ch in t where ch != 0x20 {
            switch ch {
            case 0x2c: return error("expected ','")
            case 0x3a: return error("expected ':'")
            case 0x28: return error("expected '('")
            case 0x29: return error("expected ')'")
            case 0x23: return error("expected '#'")
            default: return error("expected a keyword of this instruction")
            }
        }
        return error("unexpected text")
    }

    /// The arguments of an instruction, by its format.
    func format(_ from: Int, _ to: Int, _ body: StxBody) throws(StxError) {
        let g = ctx.grammar
        var i = from
        while i < to {
            let op = g.ops[i]
            i &+= 1
            switch op.code {
            case .text: if !match(g.texts[op.a]) { throw unexpected(g.texts[op.a]) }
            case .value:
                try value(body, typed: true)
                let v = body.args[body.args.count - 1]
                if v.a == StxArg.undef && v.b == 0 { throw error("undef needs a type") }
            case .bareValue: try value(body, typed: false)
            case .values: try values(body, typed: true)
            case .bareValues: try values(body, typed: false)
            case .type: body.args.append(StxArg(.type, try silType().bits))
            case .optionalType:
                gap()
                if c == 0x24 { body.args.append(StxArg(.type, try silType().bits)) }
            case .astType: gap(); body.args.append(StxArg(.astType, try type().id))
            case .signature: body.args.append(StxArg(.astType, try genericSignature().id))
            case .typeArguments: try typeArguments(body)
            case .decl: body.args.append(StxArg(.decl, try declRef().id))
            case .symbol: body.args.append(StxArg(.symbol, try symbol().id))
            case .string: body.args.append(StxArg(.string, try string().id))
            case .int: try integer(body)
            case .hex: try hexFloat(body)
            case .word: body.args.append(StxArg(.word, try word().id))
            case .wordOf:
                gap()
                let at = pos
                let n = try word()
                var known = false
                for w in g.sets[op.a] where w == n { known = true }
                if !known { throw error("unexpected word in this instruction", at: at) }
                body.args.append(StxArg(.word, n.id))
            case .attributes: try attributes(g.sets[op.a], body)
            case .block: body.args.append(StxArg(.block, try blockName()))
            case .branch:
                body.args.append(StxArg(.block, try blockName()))
                let save = pos
                gap()
                if c == 0x28 {
                    pos &+= 1
                    try values(body, typed: true)
                    try expect(0x29, "expected ')'")
                } else { pos = save }
            case .counts: try counts(body)
            case .forwarding:
                let save = pos
                gap()
                guard c == 0x2c else { pos = save; break }
                pos &+= 1
                gap()
                guard looking(atWord: "forwarding") else { pos = save; break }
                pos &+= 10
                try expect(0x3a, "expected ':'")
                try expect(0x40, "expected '@'")
                body.args.append(StxArg(.forwarding, try word().id))
            case .valueOrList:
                gap()
                if c == 0x28 {
                    pos &+= 1
                    try values(body, typed: true)
                    try expect(0x29, "expected ')'")
                } else { try value(body, typed: true) }
            case .objectElements:
                try values(body, typed: true)
                let save = pos
                gap()
                if c == 0x2c { pos &+= 1; gap() }
                if c == 0x5b {
                    pos &+= 1
                    try expect(word: "tail_elems", "expected 'tail_elems'")
                    try expect(0x5d, "expected ']'")
                    body.args.append(StxArg(.attribute, ctx.words.tail_elems.id))
                    try values(body, typed: true)
                } else { pos = save }
            case .blockCases, .valueCases, .valueBlockCases: try cases(op.code, body)
            case .debugVariable: try debugVariable(body)
            case .transform: break        // instruction() reads it, after the arguments
            case .keyPath: try keyPathPattern(body)
            case .optional:
                // Its text, then the start of its first argument.
                let save = pos
                let first = g.ops[i], second = g.ops[min(i + 1, to - 1)]
                if first.code == .text {
                    if match(g.texts[first.a]) {
                        gap()
                        let here: Bool
                        switch second.code {
                        case .value, .bareValue: here = atValue
                        case .type: here = c == 0x24
                        case .string: here = c == 0x22
                        case .symbol: here = c == 0x40
                        // `#A.f : (A) -> () -> (), $T`; hand-written SIL may
                        // go straight to the `$T`.
                        case .astType: here = c != 0x24
                        default: here = true
                        }
                        if here { i += 1; continue }
                    }
                } else { gap(); if c == 0x3c { continue } }     // {g ' '}
                pos = save
                i = op.a
            }
        }
    }

    /// `<A, B>` or nothing.
    func typeArguments(_ body: StxBody) throws(StxError) {
        let save = pos
        gap()
        guard c == 0x3c else { pos = save; return }
        repeat {
            pos &+= 1
            body.args.append(StxArg(.typeArgument, try type().id))
            gap()
        } while c == 0x2c
        guard c == 0x3e else { throw error("expected ',' or '>'") }
        pos &+= 1
    }

    private func integer(_ body: StxBody) throws(StxError) {
        gap()
        let start = pos
        let negative = c == 0x2d
        if negative { pos &+= 1 }
        if c == 0x30 && (at(1) == 0x78 || at(1) == 0x58) { // 0x..., as people write it
            pos &+= 2
            var v: UInt64 = 0, n = 0, big = false
            while let d = Self.hexDigit(c) { if v >> 60 != 0 { big = true }; v = v << 4 | UInt64(d); n += 1; pos &+= 1 }
            if n == 0 { throw error("expected a number") }
            if big { body.args.append(StxArg(.bigInt, try name(start, pos).id)); return }
            let s = Int64(bitPattern: v)
            body.args.append(StxArg(int: negative ? 0 &- s : s))
            return
        }
        let digits = pos
        var v: Int64 = 0, big = false
        while pos < end && Self.isDigit(p[pos]) {
            if !big {
                let (m, o1) = v.multipliedReportingOverflow(by: 10)
                let d = Int64(p[pos] &- 0x30)
                let (a, o2) = negative ? m.subtractingReportingOverflow(d) : m.addingReportingOverflow(d)
                if o1 || o2 { big = true } else { v = a }
            }
            pos &+= 1
        }
        if pos == digits { throw error("expected a number") }
        if big { body.args.append(StxArg(.bigInt, try name(start, pos).id)) } else { body.args.append(StxArg(int: v)) }
    }

    private func hexFloat(_ body: StxBody) throws(StxError) {
        gap()
        if c == 0x30 && at(1) == 0x78 { pos &+= 2 } else if printed { throw error("expected a float's bits (0x...)") }
        var lo: UInt64 = 0, hi: UInt16 = 0, n = 0
        while let d = Self.hexDigit(c) {
            if hi >> 12 != 0 { throw error("float literal too long") }
            hi = hi << 4 | UInt16(lo >> 60)
            lo = lo << 4 | UInt64(d)
            n += 1
            pos &+= 1
        }
        if n == 0 { throw error("expected a float's bits (0x...)") }
        body.args.append(StxArg(.hex, UInt32(truncatingIfNeeded: lo), UInt32(truncatingIfNeeded: lo >> 32), flags: hi))
    }

    /// Any number of `[name]`, `[name=value]`, `[tail_elems $T * %1 : $Word]`.
    private func attributes(_ allowed: [StxName], _ body: StxBody) throws(StxError) {
        while true {
            let save = pos
            gap()
            guard c == 0x5b else { pos = save; return }
            pos &+= 1
            gap()
            let at = pos
            let n = try word("expected an attribute")
            var known = false
            for w in allowed where w == n { known = true }
            if !known { throw error("this instruction has no such attribute", at: at) }
            let index = body.args.count
            body.args.append(StxArg(.attribute, n.id))
            gap()
            if n == ctx.words.tail_elems {
                body.args.append(StxArg(.type, try silType().bits))
                try expect(0x2a, "expected '*'")
                try value(body, typed: true)
            } else if c == 0x3d {
                pos &+= 1
                gap()
                if Self.isDigit(c) { try integer(body) } else {
                    // An actor isolation; it can hold a type.
                    let s = pos
                    while pos < end && p[pos] != 0x5d && p[pos] != 10 { pos &+= 1 }
                    if s == pos { throw error("expected a value") }
                    body.args.append(StxArg(.word, try name(s, pos).id))
                }
            } else {
                while Self.isDigit(c) { try integer(body); gap() }
            }
            let count = body.args.count - index - 1
            if count > 0xffff { throw error("too many arguments") }
            body.args[index].flags = UInt16(count)
            try expect(0x5d, "expected ']'")
        }
    }

    /// ` !true_count(5)`, any number of them.
    private func counts(_ body: StxBody) throws(StxError) {
        while true {
            let save = pos
            gap()
            guard c == 0x21, Self.isIdent(at(1)) else { pos = save; return }
            pos &+= 1
            body.args.append(StxArg(.word, try word().id))
            try expect(0x28, "expected '('")
            try integer(body)
            try expect(0x29, "expected ')'")
        }
    }

    private func cases(_ code: StxFormatCode, _ body: StxBody) throws(StxError) {
        while true {
            let save = pos
            gap()
            guard c == 0x2c else { pos = save; return }
            pos &+= 1
            gap()
            let isDefault = looking(atWord: "default")
            if isDefault {
                pos &+= 7
                body.args.append(StxArg(.defaultCase))
            } else {
                guard looking(atWord: "case") else { pos = save; return }
                pos &+= 4
                if code == .valueBlockCases { try value(body, typed: false) }
                else { body.args.append(StxArg(.decl, try declRef().id)) }
                try expect(0x3a, "expected ':'")
            }
            if code == .valueCases { try value(body, typed: false) }
            else { body.args.append(StxArg(.block, try blockName())); try counts(body) }
        }
    }

    // MARK: debug information

    /// `loc "file":1:2`, `loc * "file":1:2`; after the word `loc`.
    func location(_ loc: inout StxLocation) throws(StxError) {
        gap()
        if c == 0x2a { pos &+= 1; loc.isAutoGenerated = true }
        loc.file = try string()
        try expect(0x3a, "expected ':'")
        loc.line = try index()
        try expect(0x3a, "expected ':'")
        loc.column = try index()
    }

    /// `, let, name "x", argno 1, type T, expr a:b` or nothing.
    private func debugVariable(_ body: StxBody) throws(StxError) {
        var v = StxDebugVariable()
        var slot = -1
        let w = ctx.words
        while true {
            let save = pos
            gap()
            guard c == 0x2c else { pos = save; break }
            pos &+= 1
            gap()
            let parenthesised = c == 0x28
            if parenthesised { pos &+= 1; gap() }
            guard atWord else { pos = save; break }
            let n = try word()
            if n == w.let { v.isLet = true }
            else if n == w.var { v.isLet = false }
            else if n == w.name {
                v.name = try string()
                if parenthesised {
                    while accept(0x2c) {
                        if accept(word: "loc") { try location(&v.loc) }
                        else { try expect(word: "scope", "expected 'loc' or 'scope'"); v.loc.scope = try index() + 1 }
                    }
                    try expect(0x29, "expected ')'")
                }
            } else if n == w.argno { v.argno = try index() }
            else if n == w.type { gap(); if c == 0x24 { pos &+= 1 }; v.type = try type() }
            else if n == w.expr {
                // The variable is the argument, its expression follows it.
                if slot < 0 { slot = body.args.count; body.args.append(StxArg(.debugVariable, UInt32(body.debugVariables.count))) }
                let from = body.args.count
                repeat { try debugOperand(body) } while accept(0x3a)
                v.expr = from..<body.args.count
            } else { pos = save; break } // transform, loc, scope
            if slot < 0 { slot = body.args.count; body.args.append(StxArg(.debugVariable, UInt32(body.debugVariables.count))) }
        }
        if slot >= 0 { body.debugVariables.append(v) }
    }

    private func debugOperand(_ body: StxBody) throws(StxError) {
        gap()
        switch c {
        case 0x23: body.args.append(StxArg(.decl, try declRef().id))
        case 0x24: body.args.append(StxArg(.type, try silType().bits))
        case 0x2d, 0x30...0x39: try integer(body)
        default: body.args.append(StxArg(.word, try word("expected a debug expression").id))
        }
    }

    // MARK: instructions

    /// Records a definition; its number is its position in `defs`.
    @inline(__always) func define(_ raw: UInt32) {
        if raw != UInt32(truncatingIfNeeded: scratch.defs.count) { scratch.remapValues = true }
        scratch.defs.append(raw)
    }

    /// One instruction, up to the end of its line.
    func instruction(_ body: StxBody, transform: UInt32) throws(StxError) {
        let start = pos
        if body.insts.count + body.transformInsts.count >= limits.instructions { throw error("too many instructions") }
        let number = UInt32(scratch.defs.count)
        var results = 0
        if c == 0x25 {
            pos &+= 1
            if looking(atWord: "initval") && printed {
                pos &+= 7
                scratch.defs.append(number)
            } else { define(try rawName()) }
            results = 1
            try expect(0x3d, "expected '='")
        } else if c == 0x28 {
            pos &+= 1
            gap()
            while c == 0x25 {
                pos &+= 1
                define(try rawName())
                results += 1
                if !accept(0x2c) { break }
                gap()
            }
            try expect(0x29, "expected ')'")
            try expect(0x3d, "expected '='")
        }
        gap()
        let opAt = pos
        let opName = try word("expected an instruction")
        guard let op = ctx.grammar.opcode(opName) else { throw error("unknown instruction", at: opAt) }
        if results == 0 { scratch.defs.append(Self.noResult) }
        if results > 0xffff { throw error("too many results", at: start) }
        let index = transform == 0 ? body.insts.count : body.transformInsts.count
        let inst = StxInst(op: op, resultCount: UInt16(results), number: number,
                           firstArg: UInt32(body.args.count), argCount: 0, extra: 0)
        if transform == 0 { body.insts.append(inst); scratch.positions.append(start) } else { body.transformInsts.append(inst) }

        let g = ctx.grammar
        try format(g.starts[Int(op.rawValue)], g.starts[Int(op.rawValue) + 1], body)
        var argEnd = body.args.count
        if op == .debug_value { try transformBlock(body, transform, &argEnd) }
        if transform == 0 { body.insts[index].argCount = UInt32(argEnd) - inst.firstArg }
        else { body.transformInsts[index].argCount = UInt32(argEnd) - inst.firstArg }

        // `, loc "f":1:2, scope 3`
        let save = pos
        gap()
        if c == 0x2c {
            pos &+= 1
            gap()
            var loc = StxLocation()
            var found = false
            if looking(atWord: "loc") {
                pos &+= 3
                try location(&loc)
                found = true
                let s = pos
                gap()
                if c == 0x2c { pos &+= 1; gap() } else { pos = s }
            }
            if looking(atWord: "scope") { pos &+= 5; loc.scope = try self.index() + 1; found = true }
            if !found { throw error("unexpected ','", at: save) }
            if transform == 0 {
                while body.locations.count < index { body.locations.append(StxLocation()) }
                body.locations.append(loc)
            } else {
                while body.transformLocations.count < index { body.transformLocations.append(StxLocation()) }
                body.transformLocations.append(loc)
            }
        } else { pos = save }

        if printed { try instructionComment(body, index, transform, number, results) }
    }

    /// `, transform {` arguments and instructions `}`.
    private func transformBlock(_ body: StxBody, _ transform: UInt32, _ argEnd: inout Int) throws(StxError) {
        let save = pos
        gap()
        guard c == 0x2c else { pos = save; return }
        pos &+= 1
        gap()
        guard looking(atWord: "transform") else { pos = save; return }
        if transform != 0 { throw error("a transform inside a transform") }
        pos &+= 9
        try expect(0x7b, "expected '{'")
        let id = UInt32(body.transforms.count)
        body.args.append(StxArg(.transform, id))
        argEnd = body.args.count
        body.transforms.append(StxBlock())
        // Its values have numbers of their own.
        swap(&scratch.defs, &scratch.outerDefs)
        scratch.defs.removeAll(keepingCapacity: true)
        let remap = scratch.remapValues
        scratch.remapValues = false
        var block = StxBlock()
        block.firstInst = body.transformInsts.count
        block.firstArg = body.blockArgs.count
        let firstArg = body.args.count
        if printed {
            blanks(); newlines()
            while c == 0x2f && at(3) == 0x25 { try argumentComment(id + 1) }
            blanks()
        } else { space() }
        _ = try blockName()
        try blockHeader(body, &block)
        while true {
            if printed { newlines(); blanks() } else { space() }
            if c == 0x7d { pos &+= 1; break }
            if pos >= end { throw error("unterminated transform") }
            if printed && c == 0x2f { try referenceComment(); continue }
            try instruction(body, transform: id + 1)
        }
        block.instCount = body.transformInsts.count - block.firstInst
        body.transforms[Int(id)] = block
        if scratch.remapValues { try remapValues(body, firstArg..<body.args.count, at: save) }
        else { try checkValues(body, firstArg..<body.args.count, at: save) }
        swap(&scratch.defs, &scratch.outerDefs)
        scratch.remapValues = remap
    }

    @inline(__always) func newlines() { while pos < end && p[pos] == 10 { pos &+= 1 } }

    // MARK: blocks

    /// After a block's name: its arguments and the colon.
    func blockHeader(_ body: StxBody, _ block: inout StxBlock) throws(StxError) {
        block.firstArg = body.blockArgs.count
        block.firstNumber = UInt32(scratch.defs.count)
        gap()
        if c == 0x28 {
            pos &+= 1
            gap()
            while c == 0x25 {
                pos &+= 1
                define(try rawName())
                try expect(0x3a, "expected ':'")
                var a = StxBlockArgument(type: .none)
                gap()
                while c == 0x40 {
                    pos &+= 1
                    let at = pos
                    let n = try word(), w = ctx.words
                    if n == w.owned || n == w.guaranteed || n == w.unowned || n == w.none { a.ownership = n }
                    else if n == w.noImplicitCopy { a.flags |= StxBlockArgument.Flags.noImplicitCopy }
                    else if n == w._eagerMove { a.flags |= StxBlockArgument.Flags.eagerMove }
                    else if n == w._lexical { a.flags |= StxBlockArgument.Flags.lexical }
                    else if n == w.closureCapture { a.flags |= StxBlockArgument.Flags.closureCapture }
                    else if n == w.reborrow { a.flags |= StxBlockArgument.Flags.reborrow }
                    else if n == w.pointer_escape { a.flags |= StxBlockArgument.Flags.pointerEscape }
                    else if n == w.inferredImmutable { a.flags |= StxBlockArgument.Flags.inferredImmutable }
                    else { throw error("unknown attribute of a block argument", at: at) }
                    gap()
                }
                a.type = try silType()
                body.blockArgs.append(a)
                gap()
                guard c == 0x2c else { break }
                pos &+= 1
                gap()
            }
            try expect(0x29, "expected ')'")
        }
        block.argCount = body.blockArgs.count - block.firstArg
        for n in scratch.argumentNames where n.number >= block.firstNumber && n.number - block.firstNumber < UInt32(block.argCount) {
            body.blockArgs[block.firstArg + Int(n.number - block.firstNumber)].name = n.name
        }
        scratch.argumentNames.removeAll(keepingCapacity: true)
        try expect(0x3a, "expected ':'")
    }

    /// Whether a block's label starts here rather than an instruction.
    private var atLabel: Bool {
        guard atWord else { return false }
        var i = pos
        while i < end && (Self.isIdent(p[i]) || p[i] == 0x60) { i += 1 }
        let nameEnd = i
        if !printed { while i < end && p[i] == 0x20 { i += 1 } }
        if i < end && p[i] == 0x3a { return true }
        guard nameEnd < end && p[nameEnd] == 0x28 || i < end && p[i] == 0x28 && nameEnd != i else { return false }
        // `bb0(%0 : $T):` against `tuple(%0)`.
        return ctx.grammar.opcode(ctx.intern(UnsafeBufferPointer(start: p + pos, count: nameEnd - pos))) == nil
    }

    /// The blocks up to the `}` (which is consumed).
    func blocks(_ body: StxBody) throws(StxError) {
        beginBody()
        while true {
            // In printed SIL comment lines in front of a block belong to it.
            var debugName = StxName.none
            if printed {
                newlines()
                while c == 0x2f {
                    if at(3) == 0x25 { try argumentComment(0); continue }
                    if looking(at: "// Loop header\n") { scratch.loopHeaders.append(UInt32(body.blocks.count)); line(); newlines(); continue }
                    pos &+= 3
                    let s = pos
                    line()
                    debugName = try name(min(s, pos), pos)
                    newlines()
                }
            } else { space() }
            if c == 0x7d { pos &+= 1; break }
            if pos >= end { throw error("unterminated body") }
            if body.blocks.count >= limits.blocks { throw error("too many blocks") }
            let number = UInt32(body.blocks.count)
            var block = StxBlock()
            block.debugName = debugName
            block.firstInst = body.insts.count
            if number == 0 && !printed && !atLabel {
                // The entry block's label may be left out.
                scratch.blockDefs.append(StxArg.undef)
                scratch.remapBlocks = true
            } else {
                let raw = try blockName()
                if raw != number { scratch.remapBlocks = true }
                scratch.blockDefs.append(raw)
                try blockHeader(body, &block)
            }
            if printed { try predecessorComment(number) }
            while true {
                if printed { newlines(); blanks() } else { space() }
                if pos >= end { throw error("unterminated body") }
                if c == 0x7d || atLabel { break }
                if printed && c == 0x2f {
                    if at(3) == 0x25 || pos == 0 || p[pos - 1] != 0x20 { break }
                    try referenceComment()
                    continue
                }
                try instruction(body, transform: 0)
            }
            block.instCount = body.insts.count - block.firstInst
            body.blocks.append(block)
        }
        try endBody(body)
    }

    /// A static initialiser: instructions up to the `}`.
    func initializer(_ body: StxBody) throws(StxError) {
        beginBody()
        var block = StxBlock()
        while true {
            if printed { newlines(); blanks() } else { space() }
            if pos >= end { throw error("unterminated initialiser") }
            if c == 0x7d { pos &+= 1; break }
            if printed && c == 0x2f { try referenceComment(); continue }
            try instruction(body, transform: 0)
        }
        block.instCount = body.insts.count
        body.blocks.append(block)
        scratch.blockDefs.append(0)
        try endBody(body)
    }

    private func beginBody() {
        scratch.defs.removeAll(keepingCapacity: true)
        scratch.blockDefs.removeAll(keepingCapacity: true)
        scratch.positions.removeAll(keepingCapacity: true)
        scratch.useComments.removeAll(keepingCapacity: true)
        scratch.predecessorComments.removeAll(keepingCapacity: true)
        scratch.lists.removeAll(keepingCapacity: true)
        scratch.loopHeaders.removeAll(keepingCapacity: true)
        scratch.remapValues = false
        scratch.remapBlocks = false
    }

    /// Resolves names, checks that every value and block is defined, and
    /// compares the comments with what the model implies.
    private func endBody(_ body: StxBody) throws(StxError) {
        body.numberCount = UInt32(scratch.defs.count)
        if recordsLines {
            var line = baseLine, at = 0
            for start in scratch.positions {
                while at < start { if p[at] == 10 { line += 1 }; at += 1 }
                body.lines.append(UInt32(clamping: line))
            }
        }
        if scratch.remapValues { scratch.definitions.removeAll(keepingCapacity: true); try defineNames() }
        for (i, inst) in body.insts.enumerated() {
            let r = Int(inst.firstArg)..<Int(inst.firstArg) + Int(inst.argCount)
            if scratch.remapValues { try resolve(body, r, at: scratch.positions[i]) }
            else { try checkValues(body, r, at: scratch.positions[i]) }
        }
        var blockIndex: [UInt32: UInt32] = [:]
        if scratch.remapBlocks {
            for (i, raw) in scratch.blockDefs.enumerated() {
                if blockIndex[raw] != nil { throw error("a block is defined twice in the body that ends here") }
                blockIndex[raw] = UInt32(i)
            }
        }
        for (i, inst) in body.insts.enumerated() {
            for k in Int(inst.firstArg)..<Int(inst.firstArg) + Int(inst.argCount) where body.args[k].kind == .block {
                if scratch.remapBlocks {
                    guard let b = blockIndex[body.args[k].a] else { throw error("undefined block", at: scratch.positions[i]) }
                    body.args[k].a = b
                } else if body.args[k].a >= UInt32(body.blocks.count) { throw error("undefined block", at: scratch.positions[i]) }
            }
        }
        if printed { checkComments(body) }
    }

    private func defineNames() throws(StxError) {
        for (i, raw) in scratch.defs.enumerated() where raw != Self.noResult {
            // StxName as a key type: the raw name's 31 bits.
            if scratch.definitions.updateValue(UInt32(i), forKey: StxName(id: raw)) != nil { throw error("a value is defined twice in the body that ends here") }
        }
    }

    private func resolve(_ body: StxBody, _ r: Range<Int>, at: Int) throws(StxError) {
        for k in r where body.args[k].kind == .value && body.args[k].a != StxArg.undef {
            guard let v = scratch.definitions[StxName(id: body.args[k].a)] else { throw error("undefined value", at: at) }
            body.args[k].a = v
        }
    }

    private func remapValues(_ body: StxBody, _ r: Range<Int>, at: Int) throws(StxError) {
        scratch.definitions.removeAll(keepingCapacity: true)
        try defineNames()
        try resolve(body, r, at: at)
    }

    private func checkValues(_ body: StxBody, _ r: Range<Int>, at: Int) throws(StxError) {
        for k in r where body.args[k].kind == .value {
            let v = body.args[k].a
            if v == StxArg.undef { continue }
            if v >= UInt32(scratch.defs.count) || scratch.defs[Int(v)] == Self.noResult { throw error("undefined value", at: at) }
        }
    }

    // MARK: comments of printed SIL

    /// `// %0 "name"      // users: %5, %2`, a line in front of a block.
    private func argumentComment(_ transform: UInt32) throws(StxError) {
        pos &+= 4
        let v = try index()
        blanks()
        if c == 0x22 {
            // The parameter's name, printed without escapes.
            let s = pos + 1
            pos &+= 1
            while pos < end && p[pos] != 0x22 && p[pos] != 10 { pos &+= 1 }
            scratch.argumentNames.append((v, try name(s, pos)))
            if c == 0x22 { pos &+= 1 }
            blanks()
        }
        if looking(at: "// user") {
            pos &+= 7
            try userList(transform, v, 1)
        }
        line()
        newlines()
    }

    /// `s: %5, %2` after `user`.
    private func userList(_ transform: UInt32, _ first: UInt32, _ count: Int) throws(StxError) {
        if c == 0x73 { pos &+= 1 }
        guard c == 0x3a else { return }
        pos &+= 1
        let from = scratch.lists.count
        repeat {
            blanks()
            guard c == 0x25 else { break }
            pos &+= 1
            scratch.lists.append(try index())
            if c != 0x2c { break }
            pos &+= 1
        } while true
        scratch.useComments.append(StxListComment(transform: transform, first: first, valueCount: UInt32(count),
                                                  list: from..<scratch.lists.count))
    }

    /// `// Preds: bb1 bb2` after a block's label.
    private func predecessorComment(_ block: UInt32) throws(StxError) {
        blanks()
        guard looking(at: "// Preds:") else { return }
        pos &+= 9
        let from = scratch.lists.count
        while true {
            blanks()
            guard c == 0x62, at(1) == 0x62 else { break }
            pos &+= 2
            scratch.lists.append(try index())
        }
        scratch.predecessorComments.append(StxListComment(transform: 0, first: block, valueCount: 1, list: from..<scratch.lists.count))
    }

    /// `  // function_ref name`: the name belongs to the next line's symbol.
    private func referenceComment() throws(StxError) {
        pos &+= 3
        while pos < end && p[pos] != 0x20 && p[pos] != 10 { pos &+= 1 }
        if c == 0x20 { pos &+= 1 }
        let s = pos
        line()
        let n = try name(s, pos)
        let e = pos
        newlines()
        // `%5 = function_ref @symbol : `
        var i = pos
        while i < end && p[i] != 0x40 && p[i] != 10 { i &+= 1 }
        guard i < end, p[i] == 0x40 else { pos = e; return }
        let save = pos
        pos = i
        let sym = try symbol()
        pos = save
        learn(sym, n)
    }

    func learn(_ symbol: StxName, _ demangled: StxName) {
        if ctx.demangled[symbol] == nil { ctx.demangled[symbol] = demangled }
    }

    /// The comment at the end of an instruction's line.
    private func instructionComment(_ body: StxBody, _ index: Int, _ transform: UInt32, _ number: UInt32, _ results: Int) throws(StxError) {
        blanks()
        var extra = StxInstExtra()
        var used = false
        while c == 0x2f || c == 0x3b {
            if c == 0x3b { pos &+= 1 } else { pos &+= 2 }
            blanks()
            if looking(at: "user") {
                pos &+= 4
                try userList(transform, number, results)
            } else if looking(at: "id: %") {
                pos &+= 5
                _ = try self.index()
            } else if looking(at: "type-defs: ") {
                pos &+= 11
                let from = body.words.count
                repeat {
                    blanks()
                    guard c == 0x25 else { break }
                    pos &+= 1
                    body.words.append(try self.index())
                    if c != 0x2c { break }
                    pos &+= 1
                } while true
                extra.typeDefs = from..<body.words.count
                used = true
            } else if looking(at: "ownership: ") {
                pos &+= 11
                let from = body.words.count
                repeat {
                    blanks()
                    if c == 0x2d { pos &+= 1; body.words.append(0) } else { body.words.append(try word().id) }
                    if c != 0x2c { break }
                    pos &+= 1
                } while true
                extra.ownership = from..<body.words.count
                used = true
            } else if c == 0x23 {
                extra.defaultCase = try declRef()
                used = true
            } else {
                // A float's value (recomputed), or something unknown. The
                // float's comes before the location.
                let from = pos
                while pos < end && p[pos] != 10 && p[pos] != 0x3b && !(p[pos] == 0x2f && at(1) == 0x2f) {
                    if p[pos] == 0x2c && transform == 0 && body.insts[index].op == .float_literal && looking(at: ", loc ") { break }
                    pos &+= 1
                }
                if c == 0x2c && pos > from {
                    pos &+= 5
                    var loc = StxLocation()
                    try location(&loc)
                    if accept(0x2c) { try expect(word: "scope", "expected 'scope'"); loc.scope = try self.index() + 1 }
                    while body.locations.count < index { body.locations.append(StxLocation()) }
                    body.locations.append(loc)
                }
            }
            blanks()
        }
        if c != 10 && pos < end { throw error("unexpected text after an instruction") }
        if used {
            body.extras.append(extra)
            if transform == 0 { body.insts[index].extra = UInt32(body.extras.count) }
            else { body.transformInsts[index].extra = UInt32(body.extras.count) }
        }
    }
}
