// Types: one parser for SIL types ("lowered", in signatures after `$`) and the
// AST types that SIL text also carries (interface types of methods, witness
// tables, generic arguments). It keeps its own stack, so nesting costs heap up
// to StxLimits.typeDepth and never the machine stack.

enum StxFrameKind: UInt8 {
    case tuple, bracket, box, arguments, boxArguments, substitutions
    case attribute, attributeType, prefix, inverse, composition, pack
    /// `phase`: 0 the thrown type, 1 the yields, 2 the result.
    case function
    /// `phase`: 0 a parameter, 1 a value parameter's type, 2 an inline
    /// constraint, 3 a requirement's left side, 4 its right side.
    case signature
    /// Waiting for the type after a signature; elems[0] is the signature.
    case generic
}

struct StxTypeFrame {
    var kind: StxFrameKind
    var phase: UInt8 = 0
    var flags: UInt8 = 0
    /// A signature on its own rather than in front of a type.
    var standalone = false
    var name: StxName = .none
    /// Where this frame's elements start in elemStack (and requirements).
    var start: Int
    var requirementStart: Int = 0
    /// What ends a signature.
    var close: UInt8 = 0x3e
    var pending = StxTypeElem(.none)
}

extension StxParser {
    // MARK: entry points

    /// `$T` or `$*T`.
    func silType() throws(StxError) -> StxSILType {
        gap()
        guard c == 0x24 else { throw error("expected a type ($...)") }
        pos &+= 1
        let isAddress = c == 0x2a
        if isAddress { pos &+= 1 }
        return StxSILType(try type(), isAddress: isAddress)
    }

    /// An AST type, without a `$`.
    func type() throws(StxError) -> StxType { try runTypes(signature: false) }

    /// After `where`: requirements up to `close` (a `]`), as a .whereClause.
    func whereClause(close: UInt8 = 0x5d) throws(StxError) -> StxType {
        elemStack.removeAll(keepingCapacity: true)
        requirements.removeAll(keepingCapacity: true)
        frames.removeAll(keepingCapacity: true)
        try push(StxTypeFrame(kind: .signature, phase: 3, standalone: true, start: 0, close: close))
        return try run(floor: 0)
    }

    /// `<A, B where ...>`. With several depths, `<A><B>`, a .generic of the
    /// first and the rest.
    func genericSignature() throws(StxError) -> StxType {
        gap()
        guard c == 0x3c else { throw error("expected a generic signature") }
        var list = [try runTypes(signature: true)]
        while c == 0x3c { list.append(try runTypes(signature: true)) }
        var out = list.removeLast()
        while let outer = list.popLast() {
            elemStack.append(StxTypeElem(outer))
            elemStack.append(StxTypeElem(out))
            out = try make(.generic, from: elemStack.count - 2)
        }
        return out
    }

    // MARK: the machine

    private func push(_ f: StxTypeFrame) throws(StxError) {
        if frames.count >= limits.typeDepth { throw error("type nested too deeply") }
        frames.append(f)
    }

    private func make(_ kind: StxTypeKind, flags: UInt8 = 0, name: StxName = .none, from start: Int) throws(StxError) -> StxType {
        if ctx.typeCount >= limits.types { throw error("too many types") }
        let t = ctx.internType(kind, flags: flags, name: name, elemStack[start...])
        elemStack.removeSubrange(start...)
        return t
    }

    private func make1(_ kind: StxTypeKind, name: StxName = .none, _ child: StxType) throws(StxError) -> StxType {
        elemStack.append(StxTypeElem(child))
        return try make(kind, name: name, from: elemStack.count - 1)
    }

    /// Runs until the type (or signature) that starts here is complete.
    private func runTypes(signature: Bool) throws(StxError) -> StxType {
        let floor = frames.count
        if floor == 0 { elemStack.removeAll(keepingCapacity: true); requirements.removeAll(keepingCapacity: true) }
        if signature {
            pos += 1
            try push(StxTypeFrame(kind: .signature, standalone: true, start: elemStack.count, requirementStart: requirements.count))
            try beginSignatureParameter()
        }
        return try run(floor: floor)
    }

    private func run(floor: Int) throws(StxError) -> StxType {
        var have = StxType.none
        var closed = false      // `have` just came out of brackets or a name: postfixes apply
        while true {
            if have.isNone {
                have = try beginType()
                closed = true
                continue
            }
            if closed {
                closed = false
                // T.Name, T.Type, T?, T!
                postfix: while true {
                    switch c {
                    case 0x2e where Self.isIdent(at(1)) || at(1) == 0x60:
                        pos &+= 1
                        let n = try word()
                        let escaped = wordEscaped
                        if !escaped && n == ctx.words.typeWord { have = try make1(.metatype, have) }
                        else if !escaped && n == ctx.words.protocolWord { have = try make1(.protocolMetatype, have) }
                        else {
                            elemStack.append(StxTypeElem(have))
                            if c == 0x3c {
                                pos &+= 1
                                try push(StxTypeFrame(kind: .arguments, flags: escaped ? 1 : 0, name: n, start: elemStack.count - 1,
                                                      pending: StxTypeElem(have)))
                                have = .none
                                break postfix
                            }
                            have = try make(.member, flags: escaped ? StxTypeFlags.escaped : 0, name: n, from: elemStack.count - 1)
                        }
                    case 0x3f: pos &+= 1; have = try make1(.optional, have)
                    case 0x21: pos &+= 1; have = try make1(.implicitlyUnwrapped, have)
                    default: break postfix
                    }
                }
                if have.isNone { continue }
                // `(params) effects -> result`
                if ctx[have].kind == .tuple, !(frames.count > floor && frames[frames.count - 1].kind == .function
                    && frames[frames.count - 1].phase == 1), let flags = arrowFollows() {
                    try push(StxTypeFrame(kind: .function, flags: flags, start: elemStack.count))
                    elemStack.append(StxTypeElem(have))
                    have = .none
                    try functionEffects()
                    continue
                }
            }
            if frames.count > floor, frames[frames.count - 1].kind == .inverse {
                frames.removeLast()
                have = try make1(.inverse, have)
            }
            // `A & B`
            let save = pos
            gap()
            if c == 0x26 {
                pos &+= 1
                if frames.count == floor || frames[frames.count - 1].kind != .composition {
                    try push(StxTypeFrame(kind: .composition, start: elemStack.count))
                }
                elemStack.append(StxTypeElem(have))
                have = .none
                continue
            }
            if frames.count == floor { pos = save; return have }
            have = try complete(have, save: save, floor: floor, closed: &closed)
            if frames.count == floor {
                let k = ctx[have].kind
                if k == .genericSignature || k == .whereClause { return have }
            }
        }
    }

    /// If a function arrow or its effects follow the parameters, returns the
    /// flags with the position still before them.
    private func arrowFollows() -> UInt8? {
        let save = pos
        gap()
        if c == 0x2d && at(1) == 0x3e { return 0 }
        if c == 0x61 && looking(atWord: "async") || c == 0x74 && looking(atWord: "throws")
            || c == 0x72 && looking(atWord: "rethrows") || c == 0x79 && looking(atWord: "yields") { return 0 }
        pos = save
        return nil
    }

    /// Between a function's parameters and its result: reads effects up to the
    /// `->`, or up to a type it needs first (a thrown type, the yields).
    private func functionEffects() throws(StxError) {
        let f = frames.count - 1
        while true {
            gap()
            if accept("->") { frames[f].phase = 2; return }
            if accept(word: "async") { frames[f].flags |= StxTypeFlags.async; continue }
            if accept(word: "rethrows") { frames[f].flags |= StxTypeFlags.`rethrows`; continue }
            if accept(word: "throws") {
                frames[f].flags |= StxTypeFlags.throwing
                if c == 0x28 {
                    pos += 1
                    frames[f].flags |= StxTypeFlags.typedThrows
                    frames[f].phase = 0
                    return
                }
                continue
            }
            if accept(word: "yields") { frames[f].flags |= StxTypeFlags.yields; frames[f].phase = 1; return }
            throw error("expected '->'")
        }
    }

    /// At the start of a type. Returns it if it is one token (or closed), or
    /// pushes a frame and returns none.
    private func beginType() throws(StxError) -> StxType {
        gap()
        let start = pos
        switch c {
        case 0x40: // @
            try attribute()
            return .none
        case 0x28: // (
            pos &+= 1
            gap()
            if c == 0x29 { pos &+= 1; return try make(.tuple, from: elemStack.count) }
            try push(StxTypeFrame(kind: .tuple, start: elemStack.count))
            try tupleLabel()
            return .none
        case 0x5b: // [
            pos &+= 1
            try push(StxTypeFrame(kind: .bracket, start: elemStack.count))
            return .none
        case 0x7b: // {
            pos &+= 1
            gap()
            if c == 0x7d { pos &+= 1; return try make(.box, from: elemStack.count) }
            try push(StxTypeFrame(kind: .box, start: elemStack.count))
            try boxField()
            return .none
        case 0x3c: // <
            pos &+= 1
            try push(StxTypeFrame(kind: .signature, start: elemStack.count, requirementStart: requirements.count))
            try beginSignatureParameter()
            return .none
        case 0x7e: // ~
            pos &+= 1
            try push(StxTypeFrame(kind: .inverse, start: elemStack.count))
            return .none
        case 0x2d, 0x30...0x39: // an integer argument
            if c == 0x2d { pos &+= 1 }
            _ = try digits()
            return try make(.integer, name: try name(start, pos), from: elemStack.count)
        default: break
        }
        let n = try word("expected a type")
        let escaped = wordEscaped
        let w = ctx.words
        if !escaped && n.id <= w.Pack.id && n.id >= w.any.id {
            if n == w.Pack && c == 0x7b {
                pos &+= 1
                gap()
                if c == 0x7d { pos &+= 1; return try make(.pack, from: elemStack.count) }
                try push(StxTypeFrame(kind: .pack, start: elemStack.count))
                return .none
            }
            if n == w.nonisolated && c == 0x28 { // nonisolated(nonsending)
                pos &+= 1
                let arg = try word()
                try expect(0x29, "expected ')'")
                elemStack.append(StxTypeElem(.none))
                elemStack.append(StxTypeElem(label: arg))
                try push(StxTypeFrame(kind: .prefix, name: n, start: elemStack.count - 2))
                return .none
            }
            if n != w.Pack && (c == 0x20 || c == 0x28 || c == 10) {
                elemStack.append(StxTypeElem(.none))
                try push(StxTypeFrame(kind: .prefix, name: n, start: elemStack.count - 1))
                return .none
            }
        }
        if c == 0x3c {
            pos &+= 1
            try push(StxTypeFrame(kind: .arguments, flags: escaped ? 1 : 0, name: n, start: elemStack.count))
            return .none
        }
        if c == 0x28, frames.last?.kind == .signature, frames.last?.phase == 4 || frames.last?.phase == 2 { // _Trivial(64, 8)
            pos &+= 1
            let from = elemStack.count
            repeat {
                gap()
                let s = pos
                _ = try digits()
                elemStack.append(StxTypeElem(label: try name(s, pos)))
            } while accept(0x2c)
            try expect(0x29, "expected ')'")
            return try make(.layout, name: n, from: from)
        }
        return try make(.name, flags: escaped ? StxTypeFlags.escaped : 0, name: n, from: elemStack.count)
    }

    private func digits() throws(StxError) -> Int {
        let s = pos
        while pos < end && Self.isDigit(p[pos]) { pos &+= 1 }
        if pos == s { throw error("expected a number") }
        return pos - s
    }

    /// `have` is a complete type inside the innermost frame: gives it to the
    /// frame. Returns the frame's own type when that completes it, else none.
    private func complete(_ have: StxType, save: Int, floor: Int, closed: inout Bool) throws(StxError) -> StxType {
        let f = frames.count - 1
        let frame = frames[f]
        switch frame.kind {
        case .tuple:
            var e = frame.pending
            e.type = have
            if looking(at: "...") { pos &+= 3; e.flags |= StxElemFlags.variadic; gap() }
            elemStack.append(e)
            if skipsDefaultValues { try defaultValue() }
            if c == 0x2c { pos &+= 1; try tupleLabel(); return .none }
            guard c == 0x29 else { throw error("expected ',' or ')'") }
            pos &+= 1
            frames.removeLast()
            closed = true
            return try make(.tuple, from: frame.start)
        case .arguments, .boxArguments, .substitutions:
            elemStack.append(StxTypeElem(have))
            if c == 0x2c { pos &+= 1; return .none }
            guard c == 0x3e else { throw error("expected ',' or '>'") }
            pos &+= 1
            frames.removeLast()
            if frame.kind == .boxArguments { closed = true; return try make(.boxArguments, from: frame.start) }
            if frame.kind == .substitutions { return try withSubstitutions(try make(.substituted, from: frame.start), floor) }
            closed = true
            return try make(frame.pending.type.isNone ? .name : .member, flags: frame.flags, name: frame.name, from: frame.start)
        case .pack:
            elemStack.append(StxTypeElem(have))
            if c == 0x2c { pos &+= 1; return .none }
            guard c == 0x7d else { throw error("expected ',' or '}'") }
            pos &+= 1
            frames.removeLast()
            closed = true
            return try make(.pack, from: frame.start)
        case .bracket:
            elemStack.append(StxTypeElem(have))
            if frame.phase == 0 {
                if c == 0x3a { pos &+= 1; frames[f].phase = 1; return .none }
                if looking(atWord: "of") { pos &+= 2; frames[f].phase = 2; return .none }
            }
            guard c == 0x5d else { throw error("expected ']'") }
            pos &+= 1
            frames.removeLast()
            closed = true
            return try make(frame.phase == 0 ? .array : frame.phase == 1 ? .dictionary : .inlineArray, from: frame.start)
        case .box:
            var e = frame.pending
            e.type = have
            elemStack.append(e)
            if c == 0x2c { pos &+= 1; try boxField(); return .none }
            guard c == 0x7d else { throw error("expected ',' or '}'") }
            pos &+= 1
            frames.removeLast()
            return try make(.box, from: frame.start)
        case .attribute:
            pos = save
            frames.removeLast()
            elemStack[frame.start].type = have
            return try make(.attributed, name: frame.name, from: frame.start)
        case .attributeType:
            // The type inside an attribute's parentheses.
            elemStack.append(StxTypeElem(label: .none, type: have, flags: frame.flags))
            frames[f].kind = .attribute
            frames[f].flags = 0
            if c == 0x2c { pos &+= 1; try attributeWords(comma: true) }
            else { try expect(0x29, "expected ')'") }
            return .none
        case .prefix:
            pos = save
            frames.removeLast()
            elemStack[frame.start].type = have
            return try make(.prefixed, name: frame.name, from: frame.start)
        case .inverse:
            throw error("expected a type")      // handled by the caller
        case .composition:
            pos = save
            frames.removeLast()
            elemStack.append(StxTypeElem(have))
            return try make(.composition, from: frame.start)
        case .function:
            elemStack.append(StxTypeElem(have))
            if frame.phase < 2 {
                if frame.phase == 0 { try expect(0x29, "expected ')'") }
                try functionEffects()
                return .none
            }
            pos = save
            frames.removeLast()
            return try withSubstitutions(try make(.function, flags: frame.flags, from: frame.start), floor)
        case .generic:
            pos = save
            frames.removeLast()
            elemStack.append(StxTypeElem(have))
            let t = try make(.generic, from: frame.start)
            // `<T><U> { var T } <Int, Bool>`
            var inner = have
            while ctx[inner].kind == .generic { inner = ctx.elem(inner, 1).type }
            if ctx[inner].kind == .box, frames.count == floor || frames[frames.count - 1].kind != .generic {
                gap()
                if c == 0x3c {
                    pos &+= 1
                    try push(StxTypeFrame(kind: .boxArguments, start: elemStack.count))
                    elemStack.append(StxTypeElem(t))
                    return .none
                }
                pos = save
            }
            return t
        case .signature:
            return try signatureStep(have)
        }
    }

    /// After a function type: reads on into ` for <...>` if the type is
    /// `@substituted` or has a signature of its own. (Otherwise a `for` belongs
    /// further out.) Returns `t` if there is none.
    private func withSubstitutions(_ t: StxType, _ floor: Int) throws(StxError) -> StxType {
        var i = frames.count - 1
        while i >= floor, frames[i].kind == .attribute, frames[i].name != ctx.words.substituted { i -= 1 }
        guard i >= floor, frames[i].kind == .generic || frames[i].kind == .attribute else { return t }
        let save = pos
        gap()
        guard looking(atWord: "for") else { pos = save; return t }
        pos &+= 3
        try expect(0x3c, "expected '<'")
        try push(StxTypeFrame(kind: .substitutions, start: elemStack.count))
        elemStack.append(StxTypeElem(t))
        return .none
    }

    // MARK: pieces

    /// After a tuple element of an enum case: skips ` = nil`, any expression up to the comma
    /// or parenthesis that ends the element.
    private func defaultValue() throws(StxError) {
        gap()
        guard c == 0x3d else { return }
        // Without an end, reading goes on here.
        let start = pos
        var depth = 0, angles = 0
        while pos < end {
            switch c {
            case 0x28, 0x5b, 0x7b: depth += 1
            case 0x29 where depth == 0: return
            case 0x29, 0x5d, 0x7d: depth -= 1
            case 0x2c where depth <= 0 && angles == 0: return
            // Generic arguments; an operator has blanks around it.
            case 0x3c where depth == 0 && Self.isIdent(p[pos - 1]): angles += 1
            case 0x3e where depth == 0 && angles > 0 && p[pos - 1] != 0x2d: angles -= 1
            case 0x22:
                pos &+= 1
                while pos < end && c != 0x22 && c != 10 { pos += c == 0x5c ? 2 : 1 }
                if pos >= end || c == 10 { pos = start; throw error("a string without an end") }
            default: break
            }
            pos &+= 1
        }
        pos = start
        throw error("expected ',' or ')'")
    }

    /// At a tuple element: reads `label:` or `label second:` into the frame.
    private func tupleLabel() throws(StxError) {
        let f = frames.count - 1
        frames[f].pending = StxTypeElem(.none)
        gap()
        guard atWord else { return }
        let save = pos
        // Look before interning: most elements have no label.
        func scan() -> Bool {
            if c == 0x60 { pos &+= 1; while pos < end && p[pos] != 0x60 && p[pos] != 10 { pos &+= 1 }; if c != 0x60 { return false }; pos &+= 1 }
            else { while pos < end && Self.isIdent(p[pos]) { pos &+= 1 } }
            return true
        }
        guard scan() else { pos = save; return }
        gap()
        var two = false
        if atWord { two = true; if !scan() { pos = save; return }; gap() }
        guard c == 0x3a, at(1) != 0x3a else { pos = save; return }
        pos = save
        var e = StxTypeElem(label: try word())
        if wordEscaped { e.flags |= StxElemFlags.labelEscaped }
        if two { e.second = try word(); if wordEscaped { e.flags |= StxElemFlags.secondEscaped } }
        try expect(0x3a, "expected ':'")
        frames[f].pending = e
    }

    /// `var` or `let` in front of a box field.
    private func boxField() throws(StxError) {
        let n = try word("expected 'var' or 'let'")
        guard n == ctx.words.var || n == ctx.words.let else { throw error("expected 'var' or 'let'") }
        frames[frames.count - 1].pending = StxTypeElem(label: n)
    }

    /// `@name`, `@name(...)`: pushes the frame that waits for its type.
    private func attribute() throws(StxError) {
        pos &+= 1
        if !printed { space() }
        let start = pos
        while pos < end && (Self.isIdent(p[pos]) || p[pos] == 0x2e) { pos &+= 1 }
        if pos == start { throw error("expected an attribute name") }
        let n = try name(start, pos)
        try push(StxTypeFrame(kind: .attribute, name: n, start: elemStack.count))
        elemStack.append(StxTypeElem(.none))
        // `@attr(...)`; `@escaping (Int) -> ()` has a space first. People also
        // write `@convention (thin)` and `@callee_guaranteed()`.
        if n == ctx.words.convention && !printed { space() }
        if c == 0x28 && (printed || takesArguments(n)) { pos &+= 1; try attributeWords(comma: false) }
    }

    /// In hand-written SIL `@owned(C, C)` is an attribute of a tuple.
    private func takesArguments(_ n: StxName) -> Bool {
        let list: [StaticString] = ["convention", "opened", "pack_element", "differentiable", "execution", "isolated",
            "callable", "_opaqueReturnTypeOf", "lifetime", "_lifetime"]
        let b = ctx.bytes(n)
        for s in list where b.elementsEqual(UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount)) { return true }
        return false
    }

    /// Inside an attribute's parentheses: words, numbers and strings up to the
    /// `)`, or up to a place where a type is due.
    private func attributeWords(comma: Bool) throws(StxError) {
        let f = frames.count - 1
        var comma = comma, first = !comma, previous = StxName.none
        while true {
            gap()
            let ch = c
            if ch == 0x29 { pos &+= 1; return }
            if ch == 0x2c { pos &+= 1; if first { throw error("expected an attribute argument") }; comma = true; continue }
            var e = StxTypeElem(.none)
            if comma { e.flags |= StxElemFlags.comma }
            if ch == 0x22 {
                e.label = try string()
                e.flags |= StxElemFlags.string
            } else if frames[f].name == ctx.words.opened && comma || previous == ctx.words.witness_method {
                // `@opened("...", any P)`, `@convention(witness_method: P)`
                frames[f].kind = .attributeType
                frames[f].flags = comma ? StxElemFlags.comma : 0
                return
            } else {
                let s = pos
                while pos < end && (Self.isIdent(p[pos]) || p[pos] == 0x26 || p[pos] == 0x2e || p[pos] == 0x2d || p[pos] == 0x2a) { pos &+= 1 }
                if pos == s { throw error("expected an attribute argument") }
                e.label = try name(s, pos)
                if !printed { space() }
                if c == 0x3a {
                    pos &+= 1
                    e.flags |= StxElemFlags.colon
                    if frames[f].name == ctx.words.convention { previous = e.label }
                }
            }
            elemStack.append(e)
            comma = false; first = false
        }
    }

    private func beginSignatureParameter() throws(StxError) {
        let f = frames.count - 1
        frames[f].phase = 0
        frames[f].pending = StxTypeElem(.none)
        gap()
        if looking(atWord: "let") {
            pos &+= 3
            let n = try word()
            try expect(0x3a, "expected ':'")
            frames[f].pending = StxTypeElem(label: n)
            frames[f].phase = 1
        }
    }

    /// A type is complete inside a signature.
    private func signatureStep(_ have: StxType) throws(StxError) -> StxType {
        let f = frames.count - 1
        switch frames[f].phase {
        case 0:
            elemStack.append(StxTypeElem(have))
            if c == 0x3a { pos &+= 1; frames[f].pending.type = have; frames[f].phase = 2; return .none }
        case 1:
            let t = try make1(.valueParameter, name: frames[f].pending.label, have)
            elemStack.append(StxTypeElem(t))
        case 2, 4:
            let lhs = frames[f].pending
            elemStack.append(StxTypeElem(lhs.type))
            elemStack.append(StxTypeElem(have))
            requirements.append(StxTypeElem(try make(lhs.flags == 0 ? .conforms : .sameType, from: elemStack.count - 2)))
            if frames[f].phase == 4 {
                if c == 0x2c { pos &+= 1; frames[f].phase = 3; return .none }
                guard c == frames[f].close else { throw error("expected ',' or the end of the requirements") }
                return try endSignature()
            }
        default: // 3
            frames[f].pending = StxTypeElem(have)
            if c == 0x3a { pos &+= 1 }
            else if looking(at: "==") { pos &+= 2; frames[f].pending.flags = 1 }
            else { throw error("expected ':' or '=='") }
            frames[f].phase = 4
            return .none
        }
        if c == 0x2c { pos &+= 1; try beginSignatureParameter(); return .none }
        if looking(atWord: "where") { pos &+= 5; frames[f].phase = 3; return .none }
        guard c == 0x3e else { throw error("expected ',', 'where' or '>'") }
        return try endSignature()
    }

    private func endSignature() throws(StxError) -> StxType {
        let frame = frames.removeLast()
        if frame.close == 0x3e { pos &+= 1 }
        elemStack.append(contentsOf: requirements[frame.requirementStart...])
        requirements.removeSubrange(frame.requirementStart...)
        let sig = try make(frame.close == 0x3e ? .genericSignature : .whereClause, from: frame.start)
        if frame.standalone { return sig }
        try push(StxTypeFrame(kind: .generic, start: elemStack.count))
        elemStack.append(StxTypeElem(sig))
        return .none
    }
}

// MARK: - printing

/// Output with what upstream's formatted stream knows: the column.
struct StxOutput {
    var bytes: [UInt8] = []
    /// Where the current line starts in `bytes`.
    var lineStart = 0

    @inline(__always) mutating func put(byte c: UInt8) {
        bytes.append(c)
        if c == 10 { lineStart = bytes.count }
    }

    @inline(__always) mutating func newline() { bytes.append(10); lineStart = bytes.count }

    /// Text without a line break.
    @inline(__always) mutating func put(_ s: StaticString) {
        bytes.append(contentsOf: UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount))
    }

    @inline(__always) mutating func put(_ s: ArraySlice<UInt8>) { bytes.append(contentsOf: s) }

    mutating func put(_ v: UInt64) {
        if v < 10 { bytes.append(0x30 + UInt8(v)); return }
        var v = v, tmp: (UInt64, UInt64, UInt64) = (0, 0, 0)
        withUnsafeMutableBytes(of: &tmp) { b in
            var i = 24
            while v != 0 { i -= 1; b[i] = 0x30 + UInt8(v % 10); v /= 10 }
            bytes.append(contentsOf: UnsafeRawBufferPointer(rebasing: b[i...]))
        }
    }

    @inline(__always) mutating func put(_ v: UInt32) { put(UInt64(v)) }

    /// Spaces up to column `to`, at least one (formatted_raw_ostream::PadToColumn).
    mutating func pad(to: Int) {
        var col = 0
        var i = lineStart
        let n = bytes.count
        bytes.withUnsafeBufferPointer { b in
            while i < n {
                let ch = b[i]
                if ch < 0x80 { col &+= ch == 9 ? 8 &- (col & 7) : 1; i &+= 1 }
                else {
                    var len = ch >= 0xf0 ? 4 : ch >= 0xe0 ? 3 : 2
                    var v = UInt32(ch) & (ch >= 0xf0 ? 7 : ch >= 0xe0 ? 15 : 31)
                    var k = i &+ 1
                    while len > 1 && k < n && b[k] & 0xc0 == 0x80 { v = v << 6 | UInt32(b[k] & 0x3f); k &+= 1; len &-= 1 }
                    col &+= stxWidth(v)
                    i = k
                }
            }
        }
        var spaces = max(to - col, 1)
        while spaces > 0 { bytes.append(0x20); spaces -= 1 }
    }
}

private struct StxTypeOp {
    enum Kind: UInt8 { case type, name, escapedName, byte, text, string }
    var kind: Kind
    var a: UInt32 = 0
    var text: StaticString = ""
    init(_ t: StxType) { kind = .type; a = t.id }
    init(name: StxName, escaped: Bool = false) { kind = escaped ? .escapedName : .name; a = name.id }
    init(_ s: StaticString) { kind = .text; text = s }
    init(string: StxName) { kind = .string; a = string.id }
}

extension StxContext {
    func text(_ t: StxType) -> String {
        var out = StxOutput()
        write(t, &out)
        return String(decoding: out.bytes, as: UTF8.self)
    }

    func text(_ d: StxDeclRef) -> String {
        var out = StxOutput()
        write(d, &out)
        return String(decoding: out.bytes, as: UTF8.self)
    }

    func write(_ t: StxSILType, _ out: inout StxOutput) {
        out.put(byte: 0x24)
        if t.isAddress { out.put(byte: 0x2a) }
        write(t.type, &out)
    }

    /// The type as upstream prints it.
    func write(_ t: StxType, _ out: inout StxOutput) {
        let cached = textRanges[Int(t.id)]
        if cached != 0 {
            let from = Int(cached >> 24)
            out.put(textBytes[from..<from + Int(cached & 0xff_ffff)])
            return
        }
        let start = out.bytes.count
        var work: [StxTypeOp] = [StxTypeOp(t)]
        while let op = work.popLast() {
            switch op.kind {
            case .name: out.put(bytes(StxName(id: op.a)))
            case .escapedName: out.put(byte: 0x60); out.put(bytes(StxName(id: op.a))); out.put(byte: 0x60)
            case .byte: out.put(byte: UInt8(op.a))
            case .text: out.put(op.text)
            case .string: stxQuote(bytes(StxName(id: op.a)), &out)
            case .type:
                let r = textRanges[Int(op.a)]
                if r != 0 {
                    let from = Int(r >> 24)
                    out.put(textBytes[from..<from + Int(r & 0xff_ffff)])
                    continue
                }
                let first = work.count
                expand(StxType(id: op.a), &work)
                // In reading order; the stack wants the last first.
                var i = first, j = work.count - 1
                while i < j { work.swapAt(i, j); i += 1; j -= 1 }
            }
        }
        let n = out.bytes.count - start
        if n < 1 << 16 && textBytes.count < 128 << 20 && t.id != 0 {
            textRanges[Int(t.id)] = UInt64(textBytes.count) << 24 | UInt64(n)
            textBytes.append(contentsOf: out.bytes[start...])
        }
    }

    private func expand(_ t: StxType, _ w: inout [StxTypeOp]) {
        let n = self[t], es = elems(t)
        func list(_ from: Int, _ open: StaticString, _ close: StaticString) {
            w.append(StxTypeOp(open))
            for i in from..<Int(n.count) {
                if i > from { w.append(StxTypeOp(", ")) }
                w.append(StxTypeOp(es[es.startIndex + i].type))
            }
            w.append(StxTypeOp(close))
        }
        func child(_ i: Int) -> StxType { es[es.startIndex + i].type }
        switch n.kind {
        case .none: break
        case .name:
            w.append(StxTypeOp(name: n.name, escaped: n.flags & StxTypeFlags.escaped != 0))
            if n.count > 0 { list(0, "<", ">") }
        case .member:
            w.append(StxTypeOp(child(0)))
            w.append(StxTypeOp("."))
            w.append(StxTypeOp(name: n.name, escaped: n.flags & StxTypeFlags.escaped != 0))
            if n.count > 1 { list(1, "<", ">") }
        case .metatype: w.append(StxTypeOp(child(0))); w.append(StxTypeOp(".Type"))
        case .protocolMetatype: w.append(StxTypeOp(child(0))); w.append(StxTypeOp(".Protocol"))
        case .tuple:
            w.append(StxTypeOp("("))
            var first = true
            for e in es {
                if !first { w.append(StxTypeOp(", ")) }
                first = false
                if !e.label.isEmpty {
                    w.append(StxTypeOp(name: e.label, escaped: e.flags & StxElemFlags.labelEscaped != 0))
                    if !e.second.isEmpty {
                        w.append(StxTypeOp(" "))
                        w.append(StxTypeOp(name: e.second, escaped: e.flags & StxElemFlags.secondEscaped != 0))
                    }
                    w.append(StxTypeOp(": "))
                }
                w.append(StxTypeOp(e.type))
                if e.flags & StxElemFlags.variadic != 0 { w.append(StxTypeOp("...")) }
            }
            w.append(StxTypeOp(")"))
        case .function:
            var i = 1
            w.append(StxTypeOp(child(0)))
            if n.flags & StxTypeFlags.async != 0 { w.append(StxTypeOp(" async")) }
            if n.flags & StxTypeFlags.`rethrows` != 0 { w.append(StxTypeOp(" rethrows")) }
            if n.flags & StxTypeFlags.throwing != 0 { w.append(StxTypeOp(" throws")) }
            if n.flags & StxTypeFlags.typedThrows != 0 {
                w.append(StxTypeOp("(")); w.append(StxTypeOp(child(i))); w.append(StxTypeOp(")"))
                i += 1
            }
            if n.flags & StxTypeFlags.yields != 0 { w.append(StxTypeOp(" yields ")); w.append(StxTypeOp(child(i))); i += 1 }
            w.append(StxTypeOp(" -> "))
            w.append(StxTypeOp(child(i)))
        case .attributed:
            w.append(StxTypeOp("@"))
            w.append(StxTypeOp(name: n.name))
            if n.count > 1 { w.append(StxTypeOp("(")); words(es.dropFirst(), &w); w.append(StxTypeOp(")")) }
            w.append(StxTypeOp(" "))
            w.append(StxTypeOp(child(0)))
        case .prefixed:
            w.append(StxTypeOp(name: n.name))
            if n.count > 1 { w.append(StxTypeOp("(")); words(es.dropFirst(), &w); w.append(StxTypeOp(")")) }
            w.append(StxTypeOp(" "))
            w.append(StxTypeOp(child(0)))
        case .inverse: w.append(StxTypeOp("~")); w.append(StxTypeOp(child(0)))
        case .composition:
            for i in 0..<Int(n.count) {
                if i > 0 { w.append(StxTypeOp(" & ")) }
                w.append(StxTypeOp(child(i)))
            }
        case .optional: w.append(StxTypeOp(child(0))); w.append(StxTypeOp("?"))
        case .implicitlyUnwrapped: w.append(StxTypeOp(child(0))); w.append(StxTypeOp("!"))
        case .array: list(0, "[", "]")
        case .dictionary, .inlineArray:
            w.append(StxTypeOp("["))
            w.append(StxTypeOp(child(0)))
            w.append(StxTypeOp(n.kind == .dictionary ? " : " : " of "))
            w.append(StxTypeOp(child(1)))
            w.append(StxTypeOp("]"))
        case .box:
            w.append(StxTypeOp("{"))
            var first = true
            for e in es {
                w.append(StxTypeOp(first ? " " : ", "))
                first = false
                w.append(StxTypeOp(name: e.label))
                w.append(StxTypeOp(" "))
                w.append(StxTypeOp(e.type))
            }
            w.append(StxTypeOp(" }"))
        case .boxArguments: w.append(StxTypeOp(child(0))); list(1, " <", ">")
        case .pack: list(0, "Pack{", "}")
        case .integer: w.append(StxTypeOp(name: n.name))
        case .generic: // `<A><B where ...> (B) -> A`: one list per depth
            w.append(StxTypeOp(child(0)))
            if self[child(1)].kind != .generic && self[child(1)].kind != .genericSignature { w.append(StxTypeOp(" ")) }
            w.append(StxTypeOp(child(1)))
        case .substituted: w.append(StxTypeOp(child(0))); list(1, " for <", ">")
        case .genericSignature:
            w.append(StxTypeOp("<"))
            var phase = 0
            for e in es {
                let k = self[e.type].kind
                if k == .conforms || k == .sameType {
                    w.append(StxTypeOp(phase == 2 ? ", " : " where "))
                    phase = 2
                } else {
                    if phase == 1 { w.append(StxTypeOp(", ")) }
                    phase = 1
                }
                w.append(StxTypeOp(e.type))
            }
            w.append(StxTypeOp(">"))
        case .conforms: w.append(StxTypeOp(child(0))); w.append(StxTypeOp(" : ")); w.append(StxTypeOp(child(1)))
        case .sameType: w.append(StxTypeOp(child(0))); w.append(StxTypeOp(" == ")); w.append(StxTypeOp(child(1)))
        case .valueParameter:
            w.append(StxTypeOp("let ")); w.append(StxTypeOp(name: n.name)); w.append(StxTypeOp(" : ")); w.append(StxTypeOp(child(0)))
        case .layout:
            w.append(StxTypeOp(name: n.name))
            w.append(StxTypeOp("("))
            var first = true
            for e in es { if !first { w.append(StxTypeOp(", ")) }; first = false; w.append(StxTypeOp(name: e.label)) }
            w.append(StxTypeOp(")"))
        case .declRef: words(es, &w)
        case .words:
            w.append(StxTypeOp("["))
            w.append(StxTypeOp(name: n.name))
            if n.count > 0 { w.append(StxTypeOp(n.flags & StxTypeFlags.assigned != 0 ? "=" : " ")); words(es, &w) }
            w.append(StxTypeOp("]"))
        case .whereClause:
            var first = true
            for e in es { w.append(StxTypeOp(first ? "where " : ", ")); first = false; w.append(StxTypeOp(e.type)) }
        }
    }

    /// The words of an attribute's arguments or a declaration reference.
    private func words(_ es: ArraySlice<StxTypeElem>, _ w: inout [StxTypeOp]) {
        var space = false, path = false
        for e in es {
            if e.flags & StxElemFlags.bang != 0 { w.append(StxTypeOp("!")) }
            else if e.flags & StxElemFlags.dot != 0 { w.append(StxTypeOp(".")) }
            else if e.flags & StxElemFlags.path != 0 {
                if path && e.flags & StxElemFlags.joined == 0 { w.append(StxTypeOp(".")) }
                path = true
            } else if e.flags & StxElemFlags.comma != 0 { w.append(StxTypeOp(", ")) }
            else if space { w.append(StxTypeOp(" ")) }
            space = true
            if !e.type.isNone { w.append(StxTypeOp(e.type)); continue }
            if e.flags & StxElemFlags.string != 0 { w.append(StxTypeOp(string: e.label)) }
            else { w.append(StxTypeOp(name: e.label, escaped: e.flags & StxElemFlags.labelEscaped != 0)) }
            if e.flags & StxElemFlags.colon != 0 { w.append(StxTypeOp(":")) }
        }
    }

    func write(_ d: StxDeclRef, _ out: inout StxOutput) {
        out.put(byte: 0x23)
        write(StxType(id: d.id), &out)
    }
}

/// `s` in quotes with upstream's escapes (swift::printAsQuotedString).
func stxQuote(_ s: ArraySlice<UInt8>, _ out: inout StxOutput) {
    out.bytes.append(0x22)
    for ch in s {
        switch ch {
        case 0x5c: out.put("\\\\")
        case 9: out.put("\\t")
        case 10: out.put("\\n")
        case 13: out.put("\\r")
        case 0x22: out.put("\\\"")
        case 0: out.put("\\0")
        case 1..<0x20, 0x7f:
            out.put("\\u{")
            out.bytes.append(stxHexDigit(ch >> 4)); out.bytes.append(stxHexDigit(ch & 15))
            out.bytes.append(0x7d)
        default: out.bytes.append(ch)
        }
    }
    out.bytes.append(0x22)
}

@inline(__always) func stxHexDigit(_ d: UInt8) -> UInt8 { d < 10 ? 0x30 + d : 0x41 + d - 10 }
