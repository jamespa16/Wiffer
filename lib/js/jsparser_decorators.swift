// T12: decorator and auto-accessor syntax (the decorators proposal).
//
//   Decorator : @ DecoratorMemberExpression
//             | @ DecoratorParenthesizedExpression
//             | @ DecoratorCallExpression
//   DecoratorMemberExpression : IdentifierReference
//             | DecoratorMemberExpression . IdentifierName
//             | DecoratorMemberExpression . PrivateIdentifier
//   DecoratorCallExpression : DecoratorMemberExpression Arguments
//   DecoratorParenthesizedExpression : ( Expression )
//
// A class's decorators come before `class` (also `@d export class`,
// `export @d class`, `export default @d class`, and class expressions);
// they become .decorator nodes at the front of the class's member list.
// A member's decorators are the property node's c/d list. Static blocks
// and the constructor take none.
//
//   FieldDefinition : accessor [no LineTerminator here] ClassElementName Initializer?
//
// is a property of kind .accessor (value: the initializer or -1).

extension JSParser {
    /// Zero or more decorators (tok at `@` for one or more).
    func parseDecorators() throws(JSParseFail) -> [Int32] {
        var out: [Int32] = []
        while tok.kind == .at {
            try advance() // @
            let s = tok.start
            var e: Int32
            if tok.kind == .lparen {
                try advance()
                e = try parseExpression(noIn: false)
                try expect(.rparen)
                ast.nodes[Int(e)].flags |= JSNodeFlags.parenthesized
            } else {
                guard tok.kind == .name else { throw unexpected() }
                let t = tok
                try checkIdentifier(t, binding: false)
                try advance()
                e = try node(.identifier, s, t.value)
                while tok.kind == .dot {
                    try advance()
                    if tok.kind == .privateName {
                        let name = tok.value
                        try usePrivate(name, tok.start)
                        try advance()
                        e = try node(.privateMember, s, e, name)
                    } else if tok.kind == .name {
                        let name = tok.value
                        try advance()
                        e = try node(.member, s, e, name)
                    } else {
                        throw unexpected()
                    }
                }
                if tok.kind == .lparen {
                    let (ls, lc) = try parseArguments()
                    if ast.nodes[Int(e)].kind == .identifier && ast.nodes[Int(e)].a == JSWord.eval { fn.hasEval = true }
                    e = try node(.call, s, e, ls, lc)
                }
            }
            out.append(e)
        }
        return out
    }

    /// A statement list item starting with `@`: a decorated class
    /// declaration, or (module top level) `@d export [default] class`.
    func parseDecoratedDeclaration() throws(JSParseFail) -> Int32 {
        let pos = tok.start
        let decs = try parseDecorators()
        if isWord(JSWord.class_) {
            pendingDecorators = decs
            return try parseClass(isDecl: true)
        }
        if isWord(JSWord.export_) && opts.module && scopes.count == 1 && fnStack.isEmpty {
            pendingDecorators = decs
            let n = try parseExport()
            if !pendingDecorators.isEmpty { throw error("decorators must be followed by a class", pos) }
            return n
        }
        throw error("decorators must be followed by a class", pos)
    }

    /// A decorated class expression (tok at `@`).
    func parseDecoratedClassExpression() throws(JSParseFail) -> Int32 {
        let pos = tok.start
        let decs = try parseDecorators()
        if !isWord(JSWord.class_) { throw error("decorators must be followed by a class", pos) }
        pendingDecorators = decs
        return try parseClass(isDecl: false)
    }

    /// `export @d class` / `export default @d class` (tok at `@`).
    func parseExportDecorators() throws(JSParseFail) {
        let pos = tok.start
        if !pendingDecorators.isEmpty { throw error("decorators may come before or after 'export', not both", pos) }
        pendingDecorators = try parseDecorators()
        if !isWord(JSWord.class_) { throw error("decorators must be followed by a class", pos) }
    }

    /// The class's own decorators as .decorator nodes (parseClass takes
    /// them from pendingDecorators).
    func takeClassDecorators() throws(JSParseFail) -> [Int32] {
        let decs = pendingDecorators
        pendingDecorators = []
        var out: [Int32] = []
        for d in decs {
            out.append(try node(.decorator, Int(ast.nodes[Int(d)].start), d))
        }
        return out
    }

    /// Attach a member's decorators (parsed before it) to the member node.
    func attachMemberDecorators(_ m: Int32, _ decs: [Int32], _ pos: Int) throws(JSParseFail) {
        let mn = ast.nodes[Int(m)]
        if mn.kind != .property { throw error("decorators are not valid on a static block", pos) }
        if mn.b >= 0 && k(mn.b) == .function && mn.op != JSPropertyKind.field.rawValue
            && mn.op != JSPropertyKind.accessor.rawValue {
            let fk = ast.nodes[Int(mn.b)].op
            if fk == JSFunctionKind.classConstructor.rawValue || fk == JSFunctionKind.derivedConstructor.rawValue {
                throw error("decorators are not valid on a constructor", pos)
            }
        }
        let mark = scratch.count
        scratch.append(contentsOf: decs)
        let (ls, lc) = finishList(mark)
        ast.nodes[Int(m)].c = ls
        ast.nodes[Int(m)].d = lc
    }

    /// `accessor` starts an auto-accessor when a class element name follows
    /// on the same line (`accessor\nx` is two fields, `accessor()` a method).
    func isAutoAccessor() throws(JSParseFail) -> Bool {
        guard isWord(JSWord.accessor) else { return false }
        let p = try peek()
        if p.nl { return false }
        return p.kind != .lparen && p.kind != .assign && p.kind != .semicolon && p.kind != .rbrace
    }

    /// The rest of `[static] accessor Name [= init];` (tok after `accessor`).
    func parseAutoAccessor(_ start: Int, isStatic: Bool) throws(JSParseFail) -> Int32 {
        let keyStart = tok.start
        var flags: UInt16 = isStatic ? JSNodeFlags.isStatic : 0
        let key = try parsePropertyKey(allowPrivate: true, &flags)
        let isPrivate = flags & JSNodeFlags.privateKey != 0
        let computed = flags & JSNodeFlags.computed != 0
        let keyName: Int32 = (!computed && (k(key) == .identifierName || k(key) == .string || k(key) == .privateName))
            ? ast.nodes[Int(key)].a : -1
        if keyName == JSWord.constructor && !isPrivate {
            throw error("classes may not have an accessor named 'constructor'", keyStart)
        }
        if isStatic && keyName == JSWord.prototype && !isPrivate {
            throw error("classes may not have a static accessor named 'prototype'", keyStart)
        }
        // A private auto-accessor clashes with any other use of the name.
        if isPrivate { try declarePrivate(keyName, 4 | (isStatic ? 8 : 0), keyStart) }
        var value: Int32 = -1
        if tok.kind == .assign {
            try advance()
            value = try parseFieldInitializer()
        }
        try semicolon()
        return try node(.property, start, op: JSPropertyKind.accessor.rawValue, flags: flags, key, value)
    }

    /// A field's (or auto-accessor's) initializer expression: a method-like
    /// context (no `arguments`, `super.x` allowed, no labels). tok is after `=`.
    func parseFieldInitializer() throws(JSParseFail) -> Int32 {
        var f = fn
        f.arrow = false
        f.async = false
        f.generator = false
        f.awaitReserved = true
        f.isFunction = false
        f.superProp = true
        f.superCall = false
        f.newTarget = true
        f.noArguments = true
        f.inParams = false
        f.usesThis = false
        f.usesArgs = false
        f.hasEval = false
        f.loopDepth = 0
        f.breakDepth = 0
        pushFn(f)
        let savedLabels = labels
        labels = []
        defer { labels = savedLabels }
        let value = try parseAssignment(noIn: false)
        let child = fn
        fn = fnStack.removeLast()
        if child.hasEval { fn.hasEval = true }
        return value
    }
}
