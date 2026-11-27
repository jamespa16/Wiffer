// The bytecode compiler (ROADMAP Phase 9B): JSAST + JSScopeAnalysis ->
// JSCode (jsbytecode.swift documents the format). This file has the
// emitter infrastructure, functions and statements; jscompiler_expr.swift
// has expressions, references, destructuring and classes.
//
//   JSCompiler.compileScript(ast, realm:, source:) throws(JSCompileError) -> JSCode
//   JSCompiler.compileEval(ast, realm:, source:, strict:) throws(JSCompileError) -> JSCode
//
// Every heap value the compiler makes (atoms, scope infos, code objects)
// is rooted on the heap's root stack until the compile returns; the
// caller keeps the returned code's codeObject alive (a closure or root).
//
// Stack depth is tracked statically (see jsbytecode.swift); any mismatch
// is a JSCompileError("internal compiler error ..."), never bad bytecode.
// Recursion follows the AST except along left spines (binary chains,
// member/call chains), which are walked iteratively; the rest is bounded
// by a stack guard like the parser's (JSLimits.maxParseStackBytes from the
// compile's entry), so deep input is a SyntaxError, never a crash.
//
// Syntax the runtime does not support yet compiles to code that throws
// "not supported yet: ..." where it runs (BigInt literals). Phase 9E:
// generators and async functions (jsgenerator.swift documents the
// suspension protocol), private names (jsvm_private.swift) and module
// bodies (JSCompiler.compileModule in jsmodule.swift).

struct JSCompileError: Error {
    var message: String
    var offset: Int
}

/// A jump target. Fixups are (operand position, end of instruction).
struct JSCodeLabel {
    var pc = -1
    var depth = -1
    var fixups: [(Int, Int)] = []
}

enum JSControlKind { case loop, switch_, label, env, finally_, forOf }

enum JSExitMode { case break_, continue_, return_ }

struct JSControl {
    var kind: JSControlKind
    var labels: [Int32] = []
    var breakLabel = -1
    var continueLabel = -1
    var breakDepth = 0
    var continueDepth = 0
    /// forOf: depth with the iterator pair on the stack; finally: try depth.
    var depth = 0
    /// forOf: `for await` (closing the iterator awaits its return()).
    var isAsync = false
    var finallyLabel = -1
    var exits: [(target: Int, mode: JSExitMode)] = []
    /// A labeled statement's own label set is consumed by the next loop.
    var isLoop: Bool { kind == .loop || kind == .forOf }
}

final class JSFuncState {
    let code = JSCode()
    var depth = 0
    var maxDepth = 0
    var nlocals = 0
    var scope: Int32 = 0
    var fnScope: Int32 = 0
    var labels: [JSCodeLabel] = []
    var controls: [JSControl] = []
    var numberConsts: [UInt64: Int] = [:]
    var valueConsts: [UInt64: Int] = [:]
    var keyIndex: [UInt64: Int] = [:]
    var freeTemps: [Int] = []
    var completionLocal = -1
    var returnLocal = -1
    var hasBlockEnvs = false
    var lastPos: UInt32 = UInt32.max
    var pos: UInt32 = 0
    /// Labels on the statement being compiled (for the loop they label).
    var pendingLabels: [Int32] = []
    /// Optional-chain short-circuit labels.
    var optLabels: [Int] = []
    var isDerivedCtor = false
    var isClassCtor = false
    /// JSGenKind of the function being compiled (0: ordinary).
    var genKind: UInt8 = 0
    /// Compiling parameter initializers (direct eval there may not
    /// declare `arguments`).
    var inParams = false
    /// T6: locals holding the dispose capabilities of the enclosing `using`
    /// regions (innermost last).
    var usingCaps: [Int] = []
    /// T10: call / tagged-template nodes in tail position of the return
    /// being compiled, and the pcs of the tailCall ops emitted.
    var tailCalls: [Int32] = []
    var tailCallPCs: [Int] = []
}

final class JSCompiler {
    let ast: JSAST
    let sa: JSScopeAnalysis
    unowned(unsafe) let realm: JSRealm
    let heap: JSHeap
    let source: JSScriptSource
    var stackFloor: UInt = 0
    var fs = JSFuncState()
    var fsStack: [JSFuncState] = []
    var atoms: [Int32: JSValue] = [:]
    var scopeInfos: [Int32: JSValue] = [:]
    /// Script / eval Annex B var binding -> local holding whether it was
    /// created (emitAnnexBDeclarations).
    var annexFlags: [Int32: Int] = [:]
    /// A module body awaits at its top level (jsmodule.swift).
    var moduleHasTLA = false

    init(ast: JSAST, analysis: JSScopeAnalysis, realm: JSRealm, source: JSScriptSource) {
        self.ast = ast
        self.sa = analysis
        self.realm = realm
        self.heap = realm.heap
        self.source = source
        let here = jsStackAddress()
        let budget = UInt(max(32 << 10, realm.limits.maxParseStackBytes))
        stackFloor = here > budget ? here - budget : 0
    }

    // MARK: Entry points

    static func compileScript(_ ast: JSAST, realm: JSRealm, source: JSScriptSource) throws(JSCompileError) -> JSCode {
        let sa = JSScopeAnalysis(ast: ast)
        sa.run(evalCode: false, strict: false)
        let c = JSCompiler(ast: ast, analysis: sa, realm: realm, source: source)
        return try c.compileTop(eval: false)
    }

    static func compileEval(_ ast: JSAST, realm: JSRealm, source: JSScriptSource, strict: Bool) throws(JSCompileError) -> JSCode {
        let sa = JSScopeAnalysis(ast: ast)
        sa.run(evalCode: true, strict: strict)
        let c = JSCompiler(ast: ast, analysis: sa, realm: realm, source: source)
        return try c.compileTop(eval: true)
    }

    // MARK: Errors and guards

    func fail(_ msg: String, _ n: Int32 = -1) -> JSCompileError {
        JSCompileError(message: msg, offset: n >= 0 && Int(n) < ast.nodes.count ? Int(ast[n].start) : 0)
    }

    func internalError(_ what: String) -> JSCompileError {
        JSCompileError(message: "internal compiler error: " + what, offset: Int(fs.pos))
    }

    @inline(__always) func guardStack(_ n: Int32) throws(JSCompileError) {
        if jsStackAddress() < stackFloor { throw fail("nesting too deep", n) }
    }

    // MARK: Emission

    @inline(__always) func adjust(_ d: Int) throws(JSCompileError) {
        fs.depth += d
        if fs.depth < 0 { throw internalError("stack underflow") }
        if fs.depth > fs.maxDepth { fs.maxDepth = fs.depth }
    }

    func markPos() {
        if fs.pos != fs.lastPos {
            fs.code.lines.append(JSLineEntry(pc: UInt32(fs.code.bytes.count), offset: fs.pos))
            fs.lastPos = fs.pos
        }
    }

    func setPos(_ n: Int32) { if n >= 0 { fs.pos = ast[n].start } }

    /// Emit an operand-less instruction with a stack effect.
    func emit(_ op: JSOp, _ effect: Int) throws(JSCompileError) {
        markPos()
        fs.code.bytes.append(op.rawValue)
        try adjust(effect)
    }

    func emitU8(_ op: JSOp, _ a: UInt8, _ effect: Int) throws(JSCompileError) {
        try emit(op, effect)
        fs.code.bytes.append(a)
    }

    func emitU16(_ op: JSOp, _ a: Int, _ effect: Int) throws(JSCompileError) {
        guard a >= 0 && a <= 0xFFFF else { throw fail("too many arguments") }
        try emit(op, effect)
        put16(a)
    }

    func emitU32(_ op: JSOp, _ a: Int, _ effect: Int) throws(JSCompileError) {
        try emit(op, effect)
        put32(a)
    }

    func put16(_ v: Int) {
        fs.code.bytes.append(UInt8(truncatingIfNeeded: v))
        fs.code.bytes.append(UInt8(truncatingIfNeeded: v >> 8))
    }

    func put32(_ v: Int) {
        let u = UInt32(truncatingIfNeeded: v)
        fs.code.bytes.append(UInt8(truncatingIfNeeded: u))
        fs.code.bytes.append(UInt8(truncatingIfNeeded: u >> 8))
        fs.code.bytes.append(UInt8(truncatingIfNeeded: u >> 16))
        fs.code.bytes.append(UInt8(truncatingIfNeeded: u >> 24))
    }

    func patch32(_ at: Int, _ v: Int) {
        let u = UInt32(truncatingIfNeeded: v)
        fs.code.bytes[at] = UInt8(truncatingIfNeeded: u)
        fs.code.bytes[at + 1] = UInt8(truncatingIfNeeded: u >> 8)
        fs.code.bytes[at + 2] = UInt8(truncatingIfNeeded: u >> 16)
        fs.code.bytes[at + 3] = UInt8(truncatingIfNeeded: u >> 24)
    }

    func pushInt(_ v: Int32) throws(JSCompileError) {
        try emit(.pushInt, 1)
        put32(Int(v))
    }

    func popN(_ n: Int) throws(JSCompileError) {
        if n <= 0 { return }
        if n == 1 { try emit(.pop, -1); return }
        try emitU32(.popN, n, -n)
    }

    func newLabel() -> Int {
        fs.labels.append(JSCodeLabel())
        return fs.labels.count - 1
    }

    /// Record that `label` is reached with the current depth.
    func noteTarget(_ label: Int, depth: Int) throws(JSCompileError) {
        if fs.labels[label].depth < 0 { fs.labels[label].depth = depth }
        else if fs.labels[label].depth != depth {
            throw internalError("label depth \(fs.labels[label].depth) vs \(depth)")
        }
    }

    /// A jump-family instruction to label; `targetEffect` is the stack
    /// effect on the jumping path, `effect` on the fall-through path.
    func emitJump(_ op: JSOp, _ label: Int, effect: Int = 0, targetEffect: Int? = nil) throws(JSCompileError) {
        markPos()
        fs.code.bytes.append(op.rawValue)
        let at = fs.code.bytes.count
        put32(0)
        let end = fs.code.bytes.count
        let tdepth = fs.depth + (targetEffect ?? effect)
        if tdepth < 0 { throw internalError("jump underflow") }
        try noteTarget(label, depth: tdepth)
        if fs.labels[label].pc >= 0 { patch32(at, fs.labels[label].pc - end) }
        else { fs.labels[label].fixups.append((at, end)) }
        try adjust(effect)
    }

    func jumpIfNullish(_ label: Int, pos: Int, pop: Int) throws(JSCompileError) {
        markPos()
        fs.code.bytes.append(JSOp.jumpIfNullish.rawValue)
        let at = fs.code.bytes.count
        put32(0)
        fs.code.bytes.append(UInt8(pos))
        fs.code.bytes.append(UInt8(pop))
        let end = fs.code.bytes.count
        try noteTarget(label, depth: fs.depth - pop)
        if fs.labels[label].pc >= 0 { patch32(at, fs.labels[label].pc - end) }
        else { fs.labels[label].fixups.append((at, end)) }
    }

    /// Place a label here. After an unconditional transfer (`dead`), the
    /// depth comes from the label.
    func place(_ label: Int, dead: Bool = false) throws(JSCompileError) {
        let pc = fs.code.bytes.count
        if dead {
            if fs.labels[label].depth >= 0 { fs.depth = fs.labels[label].depth }
            else { fs.labels[label].depth = fs.depth }
        } else {
            try noteTarget(label, depth: fs.depth)
        }
        fs.labels[label].pc = pc
        for (at, end) in fs.labels[label].fixups { patch32(at, pc - end) }
        fs.labels[label].fixups = []
        fs.lastPos = UInt32.max
    }

    func newLocal() -> Int {
        let i = fs.nlocals
        fs.nlocals += 1
        return i
    }

    func tempLocal() -> Int { fs.freeTemps.popLast() ?? newLocal() }
    func freeTemp(_ i: Int) { fs.freeTemps.append(i) }

    // MARK: Constants

    /// The heap atom for a pool string (rooted for the compile).
    func atom(_ id: Int32) -> JSValue {
        if let v = atoms[id] { return v }
        let units = Array(ast.str(id))
        let v = heap.intern(heap.newString(utf16: units))
        _ = heap.root(v)
        atoms[id] = v
        return v
    }

    func atomValue(_ s: String) -> JSValue {
        let v = heap.atom(s)
        _ = heap.root(v)
        return v
    }

    func addConst(_ v: JSValue) -> Int {
        if v.isNumber || v.isString {
            let k = v.bits   // the tag keeps strings and numbers apart (-0 has bit 63 set)
            if let i = fs.valueConsts[k] { return i }
            fs.code.constants.append(v)
            fs.valueConsts[k] = fs.code.constants.count - 1
            return fs.code.constants.count - 1
        }
        fs.code.constants.append(v)
        return fs.code.constants.count - 1
    }

    func addKey(_ k: JSPropertyKey) -> Int {
        if let i = fs.keyIndex[k.bits] { return i }
        fs.code.keys.append(k)
        fs.keyIndex[k.bits] = fs.code.keys.count - 1
        return fs.code.keys.count - 1
    }

    /// Key index for a pool string.
    func key(_ id: Int32) -> Int {
        let v = atom(id)
        return addKey(heap.propertyKey(v) ?? .atom(v.handle))
    }

    func keyNamed(_ s: String) -> Int {
        let v = atomValue(s)
        return addKey(heap.propertyKey(v) ?? .atom(v.handle))
    }

    func pushNumber(_ d: Double) throws(JSCompileError) {
        let v = JSValue.number(d)
        if v.isInt32 { try pushInt(v.asInt32); return }
        try emitU32(.pushConst, addConst(v), 1)
    }

    func pushString(_ id: Int32) throws(JSCompileError) {
        try emitU32(.pushConst, addConst(atom(id)), 1)
    }

    func throwError(_ kind: JSErrorKind, _ msg: String) throws(JSCompileError) {
        let m = atomValue(msg)
        try emit(.throwError, 0)
        fs.code.bytes.append(kind.rawValue)
        put32(addConst(m))
    }

    func notSupported(_ what: String) throws(JSCompileError) {
        try throwError(.syntaxError, "not supported yet: " + what)
    }

    // MARK: Scopes

    /// The scope info object for a scope with an environment.
    func scopeInfo(_ s: Int32) -> JSValue {
        if let v = scopeInfos[s] { return v }
        let sc = sa.scopes[Int(s)]
        let info = heap.newObject(proto: .null, kind: .internalObject, flags: [.extensible])
        _ = heap.root(info)
        var template = [JSValue](repeating: .undefined, count: max(0, Int(sc.envCount) - 2))
        for b in sc.bindings {
            let bd = sa.bindings[Int(b)]
            guard bd.inEnv && bd.slot >= 2 else { continue }
            let t = Int(bd.slot) - 2
            if t < template.count && (bd.isLexical || bd.kind == .param || bd.kind == .this_ && isDerivedScope(s)) { template[t] = .hole }
            if bd.name <= -0x4000_0000 {
                let id = -0x4000_0000 - bd.name
                let a = heap.intern(heap.newString(utf16: Array(("#" + ast.text(id)).utf16)))
                _ = heap.defineOwnProperty(info, heap.propertyKey(a) ?? .atom(a.handle),
                                           .data(.int32(bd.slot), [.writable]))
            }
            if bd.name >= 0 {
                var v = bd.slot
                if bd.isConst { v |= JSScopeSlot.constFlag }
                if bd.kind == .calleeName { v |= JSScopeSlot.silentConstFlag }
                if bd.isLexical || (bd.kind == .param && sa.functionBodyScope[s] != nil) { v |= JSScopeSlot.lexicalFlag }
                if bd.kind == .catchParam { v |= JSScopeSlot.catchFlag }
                let a = atom(bd.name)
                _ = heap.defineOwnProperty(info, heap.propertyKey(a) ?? .atom(a.handle),
                                           .data(.int32(v), [.writable]))
            }
        }
        heap.setSlots(info, template)
        var flags: Int64 = 0
        if (sc.isFunctionLike || sa.functionBodyScope.values.contains(s)) && !(sc.kind == .eval && !sc.strict) { flags |= 1 }
        // Direct eval inherits syntax and home object from its lexical
        // function environment, including after an arrow escapes its creator.
        // Bit 0 remains the variable-environment marker. Bits 1...5 carry
        // eval context; upper bits encode the home binding slot plus one.
        if sc.isFunctionLike && sc.kind != .eval && !sc.isArrow {
            flags |= 2
            let method = sc.kind == .fieldInit || sc.funcKind == .method || sc.funcKind == .getter
                || sc.funcKind == .setter || sc.funcKind == .classConstructor || sc.funcKind == .derivedConstructor
            if method { flags |= 4 }
            if sc.funcKind == .derivedConstructor { flags |= 8 }
            if sc.kind == .function || sc.kind == .fieldInit { flags |= 16 }
            if sc.kind == .fieldInit { flags |= 32 }
            if let b = sc.names[JSPseudoName.home] {
                let bd = sa.bindings[Int(b)]
                if bd.inEnv { flags |= Int64(bd.slot + 1) << 8 }
            }
        }
        heap.setInternalInt(info, flags)
        scopeInfos[s] = info
        return info
    }

    func isDerivedScope(_ s: Int32) -> Bool {
        let sc = sa.scopes[Int(s)]
        return sc.kind == .function && sc.funcKind == .derivedConstructor
    }

    /// Enter a scope: locals for its stack bindings, its environment, TDZ.
    func enterScope(_ s: Int32) throws(JSCompileError) {
        fs.scope = s
        let sc = sa.scopes[Int(s)]
        for b in sc.bindings {
            let bd = sa.bindings[Int(b)]
            if bd.inEnv || bd.slot >= 0 || sc.kind == .script { continue }
            if bd.name < 0 && !bd.used { continue }
            sa.bindings[Int(b)].slot = Int32(newLocal())
        }
        if sc.hasEnv {
            try emitU32(.pushEnv, addConst(scopeInfo(s)), 0)
            fs.controls.append(JSControl(kind: .env))
        }
        for b in sc.bindings {
            let bd = sa.bindings[Int(b)]
            if !bd.inEnv && bd.slot >= 0 && (bd.isLexical || bd.kind == .param) && bd.needsTDZ && sc.kind != .script {
                try emit(.pushHole, 1)
                try emitU32(.putLocal, Int(bd.slot), -1)
            }
        }
    }

    func exitScope(_ s: Int32) throws(JSCompileError) {
        let sc = sa.scopes[Int(s)]
        if sc.hasEnv {
            try emit(.popEnv, 0)
            fs.controls.removeLast()
        }
        fs.scope = sc.parent
    }

    /// Environments between the current scope and `target` (exclusive).
    func hops(to target: Int32) throws(JSCompileError) -> Int {
        var n = 0
        var s = fs.scope
        while s != target {
            if s < 0 { throw internalError("scope not on chain") }
            if sa.scopes[Int(s)].hasEnv { n += 1 }
            s = sa.scopes[Int(s)].parent
        }
        return n
    }

    // MARK: Bindings

    func bindingKeyName(_ b: Int32) -> Int {
        let bd = sa.bindings[Int(b)]
        if bd.name >= 0 { return key(bd.name) }
        return keyNamed(bd.kind == .this_ ? "this" : "new.target")
    }

    func needsCheck(_ b: Int32) -> Bool {
        let bd = sa.bindings[Int(b)]
        if bd.kind == .this_ { return isDerivedScope(bd.scope) }
        return (bd.isLexical || bd.kind == .param) && bd.needsTDZ
    }

    func emitGetBinding(_ b: Int32, checked: Bool? = nil) throws(JSCompileError) {
        let bd = sa.bindings[Int(b)]
        let check = checked ?? needsCheck(b)
        if bd.inEnv {
            let h = try hops(to: bd.scope)
            guard h <= 0xFFFF else { throw fail("nesting too deep") }
            try emit(check ? .getEnvChecked : .getEnv, 1)
            put16(h); put32(Int(bd.slot))
            if check { put32(bindingKeyName(b)) }
            // An import: dereference the import record (live binding).
            if bd.kind == .import_ { try emitU32(.getModuleBinding, bindingKeyName(b), 0) }
        } else {
            guard bd.slot >= 0 else { throw internalError("binding without slot") }
            if check {
                try emit(.getLocalChecked, 1)
                put32(Int(bd.slot)); put32(bindingKeyName(b))
            } else {
                try emitU32(.getLocal, Int(bd.slot), 1)
            }
        }
    }

    /// Store the top of stack into a binding (consumes it). `initialize`:
    /// a declaration's initialization (no TDZ or const check).
    func emitPutBinding(_ b: Int32, initialize: Bool) throws(JSCompileError) {
        let bd = sa.bindings[Int(b)]
        if !initialize {
            if bd.isConst {
                if bd.needsTDZ { try emitGetBinding(b); try emit(.pop, -1) }
                try throwError(.typeError, "Assignment to constant variable.")
                try adjust(-1)
                return
            }
            if bd.kind == .calleeName {
                if sa.scopes[Int(bd.scope)].strict {
                    try throwError(.typeError, "Assignment to constant variable.")
                    try adjust(-1)
                } else {
                    try emit(.pop, -1)
                }
                return
            }
        }
        let check = !initialize && (bd.isLexical || bd.kind == .param) && bd.needsTDZ
        if bd.inEnv {
            let h = try hops(to: bd.scope)
            guard h <= 0xFFFF else { throw fail("nesting too deep") }
            try emit(check ? .putEnvChecked : .putEnv, -1)
            put16(h); put32(Int(bd.slot))
            if check { put32(bindingKeyName(b)) }
        } else {
            guard bd.slot >= 0 else { throw internalError("binding without slot") }
            if check {
                try emit(.putLocalChecked, -1)
                put32(Int(bd.slot)); put32(bindingKeyName(b))
            } else {
                try emitU32(.putLocal, Int(bd.slot), -1)
            }
        }
    }

    /// The binding for a pseudo name visible from the current scope.
    func pseudoBinding(_ name: Int32) -> Int32 {
        var s = fs.scope
        while s >= 0 {
            if let b = sa.scopes[Int(s)].names[name] { return b }
            s = sa.scopes[Int(s)].parent
        }
        return -1
    }

    /// Push `this` as seen from the current scope.
    func emitThis() throws(JSCompileError) {
        let b = pseudoBinding(JSPseudoName.this_)
        if b < 0 { try emit(.loadGlobalThis, 1); return }
        if sa.bindings[Int(b)].slot < 0 && !sa.bindings[Int(b)].inEnv {
            try emit(.loadThis, 1)   // unused binding never materialized
            return
        }
        try emitGetBinding(b)
    }

    func emitPseudo(_ name: Int32) throws(JSCompileError) {
        let b = pseudoBinding(name)
        if b < 0 || (sa.bindings[Int(b)].slot < 0 && !sa.bindings[Int(b)].inEnv) {
            try emit(.pushUndefined, 1)
            return
        }
        try emitGetBinding(b, checked: false)
    }

    // MARK: Top level

    func compileTop(eval: Bool) throws(JSCompileError) -> JSCode {
        let root = ast.root
        if ast.isModule { throw fail("not supported yet: modules") }
        let top: Int32 = 0
        fs = JSFuncState()
        fs.code.kind = eval ? .eval : .script
        fs.code.strict = sa.scopes[0].strict
        fs.code.source = source
        fs.code.sourceStart = 0
        fs.code.sourceEnd = UInt32(truncatingIfNeeded: ast.source.count)
        fs.fnScope = top
        fs.scope = top
        computeBlockEnvs(top)
        fs.completionLocal = newLocal()
        let rn = ast[root]
        let stmts = ast.list(rn.a, rn.b)
        if eval {
            try enterScope(top)
            try emitPseudoPrologue(top)
            if !sa.scopes[0].strict {
                // EvalDeclarationInstantiation: every check, then the bindings.
                for b in sa.scopes[0].bindings {
                    let bd = sa.bindings[Int(b)]
                    guard bd.name >= 0 else { continue }
                    if bd.kind == .function {
                        try emitCheckDeclare(bd.name, JSDeclCheck.eval | JSDeclCheck.function)
                    } else if bd.kind == .var_ && !sa.annexOnly.contains(b) {
                        try emitCheckDeclare(bd.name, JSDeclCheck.eval)
                    }
                }
                try emitAnnexBDeclarations()
                for b in sa.scopes[0].bindings {
                    let bd = sa.bindings[Int(b)]
                    if bd.name == JSWord.arguments && (bd.kind == .var_ || bd.kind == .function) { fs.code.declaresArguments = true }
                    if bd.kind == .var_ && bd.name >= 0 && !sa.annexOnly.contains(b) { try emitU32(.declareVar, key(bd.name), 0) }
                }
            }
        } else {
            try emitGlobalDeclarations()
        }
        try hoistFunctions(stmts, scope: top)
        for s in stmts { try emitStatement(s) }
        try emitU32(.getLocal, fs.completionLocal, 1)
        try emit(.ret, -1)
        return try finishFunction(name: .string(0), nameHint: nil)
    }

    func computeBlockEnvs(_ fnScope: Int32) {
        fs.hasBlockEnvs = false
        for (i, s) in sa.scopes.enumerated() where s.fn == fnScope && Int32(i) != fnScope && s.hasEnv {
            fs.hasBlockEnvs = true
            break
        }
    }

    func emitCheckDeclare(_ name: Int32, _ flags: UInt8) throws(JSCompileError) {
        try emit(.checkDeclare, 0)
        put32(key(name))
        fs.code.bytes.append(flags)
    }

    /// Annex B var bindings of script or sloppy eval code (B.3.2.2,
    /// B.3.2.3): created at run time when allowed; a local remembers
    /// whether, for the copy at each declaration.
    func emitAnnexBDeclarations() throws(JSCompileError) {
        for b in sa.scopes[0].bindings where sa.annexOnly.contains(b) {
            let l = newLocal()
            annexFlags[b] = l
            try emitU32(.declareAnnexB, key(sa.bindings[Int(b)].name), 1)
            try emitU32(.putLocal, l, -1)
        }
    }

    /// GlobalDeclarationInstantiation: every check (lexical names, then
    /// functions, then vars), then the Annex B vars, lexical bindings and
    /// vars; functions are bound by hoistFunctions.
    func emitGlobalDeclarations() throws(JSCompileError) {
        let sc = sa.scopes[0]
        for b in sc.bindings {
            let bd = sa.bindings[Int(b)]
            if bd.name >= 0 && bd.isLexical { try emitCheckDeclare(bd.name, JSDeclCheck.lexical) }
        }
        for b in sc.bindings {
            let bd = sa.bindings[Int(b)]
            if bd.name >= 0 && bd.kind == .function { try emitCheckDeclare(bd.name, JSDeclCheck.function) }
        }
        for b in sc.bindings {
            let bd = sa.bindings[Int(b)]
            if bd.name >= 0 && bd.kind == .var_ && !sa.annexOnly.contains(b) { try emitCheckDeclare(bd.name, 0) }
        }
        try emitAnnexBDeclarations()
        for b in sc.bindings {
            let bd = sa.bindings[Int(b)]
            guard bd.name >= 0 else { continue }
            if bd.isLexical {
                try emit(.declareLex, 0)
                put32(key(bd.name))
                fs.code.bytes.append(bd.isConst ? 1 : 0)
            }
        }
        for b in sc.bindings {
            let bd = sa.bindings[Int(b)]
            guard bd.name >= 0 else { continue }
            if bd.kind == .var_ && !sa.annexOnly.contains(b) { try emitU32(.declareVar, key(bd.name), 0) }
        }
    }

    /// Prologue for the pseudo bindings of a function-like scope.
    func emitPseudoPrologue(_ s: Int32) throws(JSCompileError) {
        let sc = sa.scopes[Int(s)]
        for b in sc.bindings {
            let bd = sa.bindings[Int(b)]
            guard bd.slot >= 0 || bd.inEnv else { continue }
            switch bd.kind {
            case .this_:
                if sc.kind == .function && sc.funcKind == .derivedConstructor {
                    try emit(.pushHole, 1)
                } else {
                    try emit(.loadThis, 1)
                }
            case .newTarget: try emit(.loadNewTarget, 1)
            case .home: try emit(.loadHomeObject, 1)
            case .funcObj, .calleeName: try emit(.loadCallee, 1)
            default: continue
            }
            try emitPutBinding(b, initialize: true)
        }
    }

    /// Function declarations at the top of a statement list (scope entry).
    func hoistFunctions(_ stmts: ArraySlice<Int32>, scope: Int32) throws(JSCompileError) {
        let sc = sa.scopes[Int(scope)]
        for s in stmts {
            let n = ast[s]
            guard n.kind == .function, n.a >= 0,
                  n.flags & JSNodeFlags.declaration != 0, n.flags & JSNodeFlags.expression == 0 else { continue }
            try hoistBlockFunctionNode(s, scope: scope)
        }
    }

    /// Emit the closure for one block-level function declaration and store
    /// it in its (lexical) binding. The binding is created by the scope
    /// entry; the Annex B var binding copy happens in the `.function`
    /// emission (at the declaration's own statement).
    func hoistBlockFunctionNode(_ n: Int32, scope: Int32) throws(JSCompileError) {
        setPos(n)
        let code = try compileFunction(n, name: atom(ast[ast[n].a].a))
        try emitU32(.closure, addConst(code.codeObject), 1)
        let sc = sa.scopes[Int(scope)]
        let name = ast[ast[n].a].a
        if sc.kind == .script || (sc.kind == .eval && !sc.strict) {
            try emitU32(.declareFunc, key(name), -1)
        } else {
            guard let b = sc.names[name] else { throw internalError("function binding") }
            try emitPutBinding(b, initialize: true)
        }
    }

    // MARK: Functions

    /// Compile a function node into a new JSCode (with its code object).
    func compileFunction(_ n: Int32, name: JSValue) throws(JSCompileError) -> JSCode {
        try guardStack(n)
        let node = ast[n]
        let fkind = JSFunctionKind(rawValue: node.op) ?? .normal
        if sa.stubs.contains(n) && false {
            let what = node.flags & JSNodeFlags.generator != 0 ? "generator functions" : "async functions"
            return try stubFunction(n, name: name, what: what)
        }
        guard let fscope = sa.nodeScope[n] else { throw internalError("function scope") }
        fsStack.append(fs)
        fs = JSFuncState()
        defer { fs = fsStack.removeLast() }
        let code = fs.code
        code.source = source
        code.sourceStart = node.start
        code.sourceEnd = node.end
        code.strict = node.flags & JSNodeFlags.strict != 0
        switch fkind {
        case .normal: code.kind = .function; code.hasPrototype = true; code.isConstructor = true
        case .arrow: code.kind = .arrow
        case .method: code.kind = .method
        case .getter: code.kind = .getter
        case .setter: code.kind = .setter
        case .classConstructor: code.kind = .classConstructor; code.isConstructor = true
        case .derivedConstructor: code.kind = .derivedConstructor; code.isConstructor = true
        }
        fs.isDerivedCtor = fkind == .derivedConstructor
        fs.isClassCtor = fkind == .classConstructor || fkind == .derivedConstructor
        let isGen = node.flags & JSNodeFlags.generator != 0, isAsync = node.flags & JSNodeFlags.async != 0
        if isGen || isAsync {
            code.genKind = isGen ? (isAsync ? JSGenKind.asyncGenerator : JSGenKind.generator) : JSGenKind.asyncFunction
            code.hasPrototype = false
            code.isConstructor = false
            fs.genKind = code.genKind
        }
        fs.fnScope = fscope
        fs.scope = fscope
        computeBlockEnvs(fscope)
        // Parameters arrive in locals 0..<nparams.
        let params = ast.list(node.b, node.c)
        var simple: [Int32: Int] = [:]
        var np = 0
        var length = -1
        var hasRest = false
        for (i, p) in params.enumerated() {
            let pk = ast.kind(p)
            if pk == .rest { hasRest = true; break }
            if pk == .assignPattern && length < 0 { length = i }
            np += 1
        }
        code.nparams = np
        code.length = length < 0 ? np : length
        fs.nlocals = np
        if hasRest {
            code.restLocal = newLocal()
        }
        // Simple parameters bind their own local (the last duplicate wins).
        let fsc = sa.scopes[Int(fscope)]
        for (i, p) in params.enumerated() where i < np && ast.kind(p) == .identifier {
            if let b = fsc.names[ast[p].a], sa.functionBodyScope[fscope] == nil { simple[b] = i }
        }
        for (b, i) in simple {
            sa.bindings[Int(b)].needsTDZ = false
            if !sa.bindings[Int(b)].inEnv { sa.bindings[Int(b)].slot = Int32(i) }
        }
        // The arguments object.
        var argsBinding: Int32 = -1
        if let b = fsc.names[JSWord.arguments] {
            let k = sa.bindings[Int(b)].kind
            if k == .arguments || sa.bindings[Int(b)].isArgumentsVar { argsBinding = b }
        }
        try enterScope(fscope)
        if argsBinding >= 0 {
            let bd = sa.bindings[Int(argsBinding)]
            if bd.inEnv {
                let t = newLocal()
                code.argumentsLocal = t
                try emitU32(.getLocal, t, 1)
                try emitPutBinding(argsBinding, initialize: true)
            } else {
                code.argumentsLocal = Int(bd.slot)
            }
        }
        // Async functions start at once: parameter errors reject the promise.
        if fs.genKind == JSGenKind.asyncFunction { try emit(.generatorStart, 0) }
        try emitPseudoPrologue(fscope)
        // Captured simple parameters move to the environment.
        for (b, i) in simple where sa.bindings[Int(b)].inEnv {
            try emitU32(.getLocal, i, 1)
            try emitPutBinding(b, initialize: true)
        }
        // A non-simple parameter list gets an unmapped arguments object
        // (callee is the %ThrowTypeError% accessor, as in strict code).
        if !hasRest && params.allSatisfy({ ast.kind($0) == .identifier }) {} else { code.unmappedArguments = true }
        // Mapped arguments (sloppy, simple parameters): alias each parameter's
        // environment slot from the arguments object (jsarguments.swift).
        if argsBinding >= 0 && !code.strict && np > 0 && !hasRest && code.argumentsLocal >= 0
            && params.allSatisfy({ ast.kind($0) == .identifier }) {
            var pairs: [(Int, Int)] = []
            for (b, i) in simple where sa.bindings[Int(b)].inEnv { pairs.append((i, Int(sa.bindings[Int(b)].slot))) }
            if !pairs.isEmpty {
                code.mappedArguments = true
                pairs.sort { $0.0 < $1.0 }
                try emitU32(.getLocal, code.argumentsLocal, 1)
                for (i, slot) in pairs {
                    try emit(.mapArg, 0)
                    put32(i); put32(slot)
                }
                try emit(.pop, -1)
            }
        }
        // Patterns, defaults and the rest parameter.
        fs.inParams = fkind != .arrow || (fsc.names[JSWord.arguments].map { sa.bindings[Int($0)].kind == .param } ?? false)
        defer { fs.inParams = false }
        for (i, p) in params.enumerated() {
            let pk = ast.kind(p)
            if pk == .identifier && sa.functionBodyScope[fscope] == nil { continue }
            setPos(p)
            if pk == .rest {
                try emitU32(.getLocal, code.restLocal, 1)
                try emitBindingInit(ast[p].a, mode: .initialize)
            } else {
                try emitU32(.getLocal, i, 1)
                try emitBindingInit(p, mode: .initialize)
            }
        }
        fs.inParams = false
        let bodyScope = sa.functionBodyScope[fscope] ?? fscope
        if bodyScope != fscope {
            try enterScope(bodyScope)
            // Body var bindings copy parameter values before body functions
            // are instantiated; closures created by defaults retain the
            // distinct parameter environment.
            for b in sa.scopes[Int(bodyScope)].bindings {
                let bd = sa.bindings[Int(b)]
                if bd.kind == .var_, let parameter = fsc.names[bd.name] {
                    try emitGetBinding(parameter)
                    try emitPutBinding(b, initialize: true)
                }
            }
        }
        if let lexicalScope = sa.functionLexicalScope[fscope] {
            try enterScope(lexicalScope)
        }
        // Generators suspend after the parameters are bound.
        if fs.genKind == JSGenKind.generator || fs.genKind == JSGenKind.asyncGenerator {
            try emit(.generatorStart, 0)
        }
        if fkind == .classConstructor {
            try emitThis()
            try emit(.loadCallee, 1)
            try emit(.runFieldInit, -2)
        }
        // Body.
        let body = node.d
        if node.flags & JSNodeFlags.exprBody != 0 || ast.kind(body) != .functionBody {
            setPos(body)
            markTailCalls(body)
            defer { fs.tailCalls.removeAll() }
            try emitExpr(body)
            try emitReturn(fromValue: true)
        } else {
            let stmts = ast.list(ast[body].a, ast[body].b)
            try hoistFunctions(stmts, scope: bodyScope)
            try emitStatements(stmts)
            fs.pos = node.end > 0 ? node.end - 1 : 0
            try emitReturn(fromValue: false)
        }
        return try finishFunction(name: name, nameHint: nil)
    }

    func stubFunction(_ n: Int32, name: JSValue, what: String) throws(JSCompileError) -> JSCode {
        fsStack.append(fs)
        fs = JSFuncState()
        defer { fs = fsStack.removeLast() }
        let node = ast[n]
        fs.code.source = source
        fs.code.sourceStart = node.start
        fs.code.sourceEnd = node.end
        fs.code.stub = what
        fs.code.kind = (JSFunctionKind(rawValue: node.op) ?? .normal) == .arrow ? .arrow : .function
        var np = 0
        for p in ast.list(node.b, node.c) {
            let k = ast.kind(p)
            if k == .rest || k == .assignPattern { break }
            np += 1
        }
        fs.code.length = np
        fs.pos = node.start
        try notSupported(what)
        return try finishFunction(name: name, nameHint: nil)
    }

    func finishFunction(name: JSValue, nameHint: JSValue?) throws(JSCompileError) -> JSCode {
        for l in fs.labels where !l.fixups.isEmpty { throw internalError("unplaced label") }
        let code = fs.code
        code.name = name.isString ? name : .string(0)
        code.nlocals = fs.nlocals
        code.maxStack = fs.maxDepth + 2
        finishTailCalls()
        code.finish()
        code.codeObject = realm.makeCodeObject(code)
        _ = heap.root(code.codeObject)
        return code
    }

    // MARK: T10 tail calls

    /// Record the calls in tail position of a returned expression
    /// (HasCallInTailPosition): the expression itself, both arms of `?:`,
    /// the right operand of `&&` `||` `??`, the last of a comma list, and
    /// an optional chain ending in a call. Only for a `return` that leaves
    /// the frame directly: strict, not a generator or async function, not a
    /// class constructor (its result is checked after the body), and not
    /// inside try/finally, `using` or for-of (they have cleanup to run).
    func markTailCalls(_ e: Int32) {
        guard fs.code.strict, fs.genKind == 0, !fs.isClassCtor, fs.usingCaps.isEmpty else { return }
        for c in fs.controls where c.kind == .finally_ || c.kind == .forOf { return }
        var x = e
        var work: [Int32] = []
        while true {
            let n = ast[x]
            switch n.kind {
            case .call:
                // Not super(...): a construct. A direct-eval form is a tail
                // call when the callee turns out not to be %eval%.
                if ast.kind(n.a) != .superExpr { fs.tailCalls.append(x) }
            case .taggedTemplate:
                fs.tailCalls.append(x)
            case .optionalChain:
                if ast.kind(n.a) == .call && isChainLink(n.a) { fs.tailCalls.append(n.a) }
            case .conditional:
                work.append(n.c)
                x = n.b
                continue
            case .binary:
                let op = JSBinaryOp(rawValue: n.op) ?? .add
                if op == .logicalAnd || op == .logicalOr || op == .nullish { x = n.b; continue }
            case .sequence:
                if n.b > 0, let last = ast.list(n.a, n.b).last { x = last; continue }
            default: break
            }
            guard let next = work.popLast() else { return }
            x = next
        }
    }

    @inline(__always) func isTailCall(_ n: Int32) -> Bool {
        !fs.tailCalls.isEmpty && fs.tailCalls.contains(n)
    }

    /// A tail call is only correct where no handler can catch what the
    /// callee throws (the frame would be gone). Handler regions are known
    /// only once the function is finished, so demote any tailCall inside
    /// one to a plain call (same operands).
    func finishTailCalls() {
        let code = fs.code
        for pc in fs.tailCallPCs {
            let p = UInt32(truncatingIfNeeded: pc)
            for h in code.handlers where p >= h.start && p < h.end {
                switch JSOp(rawValue: code.bytes[pc]) {
                case .tailCall: code.bytes[pc] = JSOp.call.rawValue
                case .tailCallArray: code.bytes[pc] = JSOp.callArray.rawValue
                default: code.bytes[pc + 2] &= 0xBF   // directEval(Array): clear bit 14 of the u16
                }
                break
            }
        }
    }

    /// `return` (value on the stack when fromValue): through finally blocks
    /// and for-of iterator closes.
    func emitReturn(fromValue: Bool) throws(JSCompileError) {
        if !fromValue { try emit(.pushUndefined, 1) }
        var needsWalk = false
        for c in fs.controls where c.kind == .finally_ || c.kind == .forOf { needsWalk = true; break }
        if !needsWalk {
            try emitFinalReturn()
            return
        }
        if fs.returnLocal < 0 { fs.returnLocal = newLocal() }
        try emitU32(.putLocal, fs.returnLocal, -1)
        try emitJumpOut(target: -1, mode: .return_, from: fs.controls.count - 1)
    }

    /// The value is on the stack.
    func emitFinalReturn() throws(JSCompileError) {
        if fs.isDerivedCtor {
            let b = pseudoBinding(JSPseudoName.this_)
            if b >= 0 && (sa.bindings[Int(b)].inEnv || sa.bindings[Int(b)].slot >= 0) {
                try emitGetBinding(b, checked: false)
            } else {
                try emit(.pushHole, 1)
            }
            try emit(.retDerived, -2)
        } else {
            try emit(.ret, -1)
        }
    }

    /// Leave nested controls down to `target` (an index in fs.controls, -1
    /// for return), starting at control `from`. Routes through finally
    /// blocks; the code after this is unreachable.
    func emitJumpOut(target: Int, mode: JSExitMode, from: Int) throws(JSCompileError) {
        // A terminal return discards its frame's environments. Keep them
        // available until derived-constructor return validation reads `this`,
        // which may be captured by an arrow. Exits routed through finally
        // still restore the environment expected at that block's entry.
        var terminalReturn = mode == .return_
        if from > target {
            for i in (target + 1)...from where fs.controls[i].kind == .finally_ { terminalReturn = false }
        }
        var j = from
        while j > target {
            let c = fs.controls[j]
            switch c.kind {
            case .env:
                if !terminalReturn { try emit(.popEnv, 0) }
            case .forOf:
                try popN(fs.depth - c.depth)
                try emitIterClose(async: c.isAsync)
            case .finally_:
                try popN(fs.depth - c.depth)
                if mode == .return_ { try emitU32(.getLocal, fs.returnLocal, 1) } else { try emit(.pushUndefined, 1) }
                fs.controls[j].exits.append((target, mode))
                try pushInt(Int32(fs.controls[j].exits.count + 1))
                try emitJump(.jump, c.finallyLabel)
                try adjust(-2)
                return
            default: break
            }
            j -= 1
        }
        if mode == .return_ {
            try emitU32(.getLocal, fs.returnLocal, 1)
            try emitFinalReturn()
            try adjust(1)   // dead code continues at the pre-return depth
            try adjust(-1)
            return
        }
        let c = fs.controls[target]
        let (label, depth) = mode == .break_ ? (c.breakLabel, c.breakDepth) : (c.continueLabel, c.continueDepth)
        let saved = fs.depth
        if c.kind == .forOf && mode == .break_ {
            try popN(fs.depth - c.depth)
            try emitIterClose(async: c.isAsync)
        }
        try popN(fs.depth - depth)
        try emitJump(.jump, label)
        fs.depth = saved
    }

    /// [it next] -> []: IteratorClose, or AsyncIteratorClose (awaits).
    func emitIterClose(async: Bool) throws(JSCompileError) {
        if !async { try emit(.iterClose, -2); return }
        try emitU8(.asyncReturnCall, 0, -1)
        let skip = newLabel()
        try emit(.dup, 1)
        try emit(.pushHole, 1)
        try emit(.strictEq, -1)
        try emitJump(.jumpIfTrue, skip, effect: -1)
        try emitAwait()
        try emit(.checkObject, 0)
        try place(skip)
        try emit(.pop, -1)
    }

    /// [v] -> [awaited v] (throws the rejection).
    func emitAwait() throws(JSCompileError) {
        if fs.genKind == JSGenKind.module { moduleHasTLA = true }
        try emit(.await_, 1)
        try emit(.checkResume, -1)
        put32(0)
    }

    /// A two-target jump (yieldStarResult).
    func emitJump2(_ op: JSOp, _ l1: Int, _ l2: Int, effect: Int, targetEffect: Int) throws(JSCompileError) {
        markPos()
        fs.code.bytes.append(op.rawValue)
        let at1 = fs.code.bytes.count
        put32(0)
        let at2 = fs.code.bytes.count
        put32(0)
        let end = fs.code.bytes.count
        let tdepth = fs.depth + targetEffect
        if tdepth < 0 { throw internalError("jump underflow") }
        for (at, l) in [(at1, l1), (at2, l2)] {
            try noteTarget(l, depth: tdepth)
            if fs.labels[l].pc >= 0 { patch32(at, fs.labels[l].pc - end) } else { fs.labels[l].fixups.append((at, end)) }
        }
        try adjust(effect)
    }

    /// yield / yield* (the expression's value is left on the stack).
    func emitYield(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        let async = fs.genKind == JSGenKind.asyncGenerator
        if node.flags & JSNodeFlags.delegate != 0 { try emitYieldStar(n); return }
        if node.a >= 0 { try emitExpr(node.a) } else { try emit(.pushUndefined, 1) }
        setPos(n)
        if async {
            try emitAwait()
            try emit(.asyncGenYield, 1)
        } else {
            try emit(.yield_, 1)
        }
        let ret = newLabel(), end = newLabel()
        try emitJump(.checkResume, ret, effect: -1, targetEffect: -1)
        try emitJump(.jump, end)
        try place(ret, dead: true)
        if async { try emitAwait() }
        try emitReturn(fromValue: true)
        try place(end, dead: true)
    }

    func emitYieldStar(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        let async = fs.genKind == JSGenKind.asyncGenerator
        try emitExpr(node.a)
        setPos(n)
        try emit(async ? .getAsyncIterator : .getIterator, 1)
        try emit(.pushUndefined, 1)
        try pushInt(0)
        let loop = newLabel(), done = newLabel(), retL = newLabel(), end = newLabel()
        try place(loop)
        try emitJump(.yieldStarCall, retL, effect: 0, targetEffect: -1)
        if async { try emitAwait() }
        try emitJump2(.yieldStarResult, done, retL, effect: -1, targetEffect: -1)
        if async {
            try emitU32(.getField, keyNamed("value"), 0)
            try emit(.asyncGenYield, 1)
            let r2 = newLabel()
            try emitJump(.resumeIsReturn, r2, effect: 0, targetEffect: -1)
            try emitJump(.jump, loop)
            try place(r2, dead: true)
            try emitAwait()
            try pushInt(2)
            try emitJump(.jump, loop)
        } else {
            try emit(.yieldRaw, 1)
            try emitJump(.jump, loop)
        }
        try place(done, dead: true)
        try emit(.rot3, 0)
        try popN(2)
        try emitJump(.jump, end)
        try place(retL, dead: true)
        try emit(.rot3, 0)
        try popN(2)
        if async { try emitAwait() }
        try emitReturn(fromValue: true)
        try place(end, dead: true)
    }

    // MARK: Statements

    func emitStatements(_ stmts: ArraySlice<Int32>) throws(JSCompileError) {
        var i = stmts.startIndex
        while i < stmts.endIndex {
            if let kind = usingKind(stmts[i]) {
                // T6: the rest of the list runs in a using region.
                var async = kind == .awaitUsing
                for s in stmts[i...] where usingKind(s) == .awaitUsing { async = true }
                let rest = stmts[i...]
                try emitUsingRegion(async: async) { () throws(JSCompileError) in
                    for s in rest { try emitStatement(s) }
                }
                return
            }
            try emitStatement(stmts[i])
            i += 1
        }
    }

    /// The kind of a `using` / `await using` declaration node.
    func usingKind(_ n: Int32) -> JSVarKind? {
        guard n >= 0, ast.kind(n) == .varDecl, let k = JSVarKind(rawValue: ast[n].op), k.isUsing else { return nil }
        return k
    }

    /// A new dispose capability, then `body` with a finally that runs
    /// DisposeResources on it: each disposer is called (and its result
    /// awaited for async-dispose) in bytecode; a throw goes to disposeError,
    /// and disposeEnd throws the new completion if any disposer threw.
    func emitUsingRegion(async: Bool, _ body: () throws(JSCompileError) -> Void) throws(JSCompileError) {
        let cap = tempLocal()
        try emit(.disposeNew, 1)
        try emitU32(.putLocal, cap, -1)
        fs.usingCaps.append(cap)
        try emitWithFinally(body, finallyBody: { () throws(JSCompileError) in
            fs.usingCaps.removeLast()
            let base = fs.depth   // [value kind]
            try emitU32(.getLocal, cap, 1)
            try emit(.disposeBegin, -1)
            let loop = newLabel(), done = newLabel(), landing = newLabel()
            try place(loop)
            try emitU32(.getLocal, cap, 1)
            try emitJump(.disposeNext, done, effect: 1, targetEffect: -1)
            let start = fs.code.bytes.count
            try emitU16(.call, 0, -1)
            if async {
                try emitU32(.getLocal, cap, 1)
                try emit(.disposeAwaitCheck, 0)
                let skip = newLabel()
                try emitJump(.jumpIfFalse, skip, effect: -1)
                try emitAwait()
                try place(skip)
            }
            let end = fs.code.bytes.count
            try emit(.pop, -1)
            try emitJump(.jump, loop)
            // A disposer threw: record it and go on with the rest.
            fs.labels[landing].depth = base
            try place(landing, dead: true)
            fs.code.handlers.append(JSHandler(start: UInt32(start), end: UInt32(end),
                                              target: UInt32(fs.labels[landing].pc), depth: UInt32(base)))
            try adjust(1)
            try emitU32(.getLocal, cap, 1)
            try emit(.disposeError, -2)
            try emitJump(.jump, loop)
            try place(done, dead: true)
            try emitU32(.getLocal, cap, 1)
            try emit(.disposeEnd, -1)
        })
        freeTemp(cap)
    }

    func emitStatement(_ n: Int32) throws(JSCompileError) {
        try guardStack(n)
        let node = ast[n]
        setPos(n)
        let startDepth = fs.depth
        // These statements apply UpdateEmpty with undefined, rather than
        // inheriting the preceding StatementList's value. Blocks and labels
        // deliberately retain it, including across an empty break/continue.
        switch node.kind {
        case .ifStmt, .whileStmt, .doWhile, .forStmt, .forIn, .forOf,
             .switchStmt, .tryStmt, .withStmt:
            try resetCompletion()
        default: break
        }
        switch node.kind {
        case .empty, .debugger:
            break
        case .exprStmt:
            try emitExpr(node.a)
            if fs.completionLocal >= 0 { try emitU32(.putLocal, fs.completionLocal, -1) }
            else { try emit(.pop, -1) }
        case .varDecl:
            try emitVarDecl(n)
        case .function:
            // Hoisted; Annex B copies a block function into its var binding.
            if let vb = sa.annexB[n], node.a >= 0, let bb = sa.scopes[Int(fs.scope)].names[ast[node.a].a] {
                let skip = newLabel()
                if let fl = annexFlags[vb] {
                    try emitU32(.getLocal, fl, 1)
                    try emitJump(.jumpIfFalse, skip, effect: -1)
                }
                try emitGetBinding(bb, checked: false)
                let vs = sa.scopes[Int(sa.bindings[Int(vb)].scope)]
                if vs.kind == .script {
                    try emitU32(.putGlobal, key(ast[node.a].a), -1)
                } else if vs.kind == .eval && !vs.strict {
                    // The var lives in the caller's variable environment.
                    try emitU32(.putVarName, key(ast[node.a].a), -1)
                } else {
                    try emitPutBinding(vb, initialize: true)
                }
                try place(skip)
            }
        case .classNode:
            try emitClass(n, nameHint: nil)
            if node.a >= 0 { try emitDeclInit(node.a) } else { try emit(.pop, -1) }
        case .returnStmt:
            if node.a >= 0 {
                markTailCalls(node.a)
                defer { fs.tailCalls.removeAll() }
                try emitExpr(node.a)
                if fs.genKind == JSGenKind.asyncGenerator { try emitAwait() }
                try emitReturn(fromValue: true)
            } else {
                try emitReturn(fromValue: false)
            }
            fs.depth = startDepth
        case .ifStmt:
            // Clause functions (if (x) function f() {}) arrive wrapped in a
            // synthetic block by the parser (B.3.3).
            let elseL = newLabel(), endL = newLabel()
            try emitCondition(node.a, falseLabel: elseL)
            try emitStatement(node.b)
            if node.c >= 0 {
                try emitJump(.jump, endL)
                try place(elseL, dead: true)
                try emitStatement(node.c)
                try place(endL)
            } else {
                try place(elseL)
                try place(endL)
            }
        case .block:
            try emitBlock(n)
        case .whileStmt:
            try emitWhile(n)
        case .doWhile:
            try emitDoWhile(n)
        case .forStmt:
            try emitFor(n)
        case .forIn:
            try emitForIn(n)
        case .forOf:
            try emitForOf(n)
        case .continueStmt, .breakStmt:
            try emitBreakContinue(n)
            fs.depth = startDepth
        case .throwStmt:
            try emitExpr(node.a)
            setPos(n)
            try emit(.throwOp, -1)
        case .tryStmt:
            try emitTry(n)
        case .switchStmt:
            try emitSwitch(n)
        case .labeled:
            try emitLabeled(n)
        case .withStmt:
            try emitExpr(node.a)
            guard let w = sa.nodeScope[n] else { throw internalError("with scope") }
            try emit(.enterWith, -1)
            fs.scope = w
            fs.controls.append(JSControl(kind: .env))
            try emitStatement(node.b)
            fs.controls.removeLast()
            try emit(.popEnv, 0)
            fs.scope = sa.scopes[Int(w)].parent
        case .importDecl, .exportNamed, .exportDefault, .exportAll:
            try emitModuleStatement(n)
        default:
            // An expression in statement position (should not happen).
            try emitExpr(n)
            try emit(.pop, -1)
        }
        if fs.depth != startDepth { throw internalError("statement depth \(fs.depth) vs \(startDepth)") }
    }

    func resetCompletion() throws(JSCompileError) {
        if fs.completionLocal >= 0 {
            try emit(.pushUndefined, 1)
            try emitU32(.putLocal, fs.completionLocal, -1)
        }
    }

    func emitBlock(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        let stmts = ast.list(node.a, node.b)
        if let s = sa.nodeScope[n] {
            try enterScope(s)
            try hoistFunctions(stmts, scope: s)
            try emitStatements(stmts)
            try exitScope(s)
        } else {
            try emitStatements(stmts)
        }
    }

    func emitVarDecl(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        let kind = JSVarKind(rawValue: node.op) ?? .var
        for d in ast.list(node.a, node.b) {
            let dn = ast[d]
            setPos(d)
            if kind == .var && dn.b >= 0 && ast.kind(dn.a) == .identifier {
                let ref = try prepareRef(dn.a)
                try emitExpr(dn.b, nameHint: atom(ast[dn.a].a))
                try storeRefKeep(ref)
                try emit(.pop, -1)
                continue
            }
            if dn.b < 0 {
                if kind == .var { continue }
                try emit(.pushUndefined, 1)
            } else {
                let hint: JSValue? = ast.kind(dn.a) == .identifier ? atom(ast[dn.a].a) : nil
                try emitExpr(dn.b, nameHint: hint)
            }
            if kind.isUsing { try emitDisposeAdd(kind) }
            try emitBindingInit(dn.a, mode: kind == .var ? .assignVar : .initialize)
        }
    }

    /// AddDisposableResource for the value on the stack (kept there).
    func emitDisposeAdd(_ kind: JSVarKind) throws(JSCompileError) {
        guard let cap = fs.usingCaps.last else { throw internalError("using outside a using region") }
        try emitU32(.getLocal, cap, 1)
        markPos()
        fs.code.bytes.append(JSOp.disposeAdd.rawValue)
        fs.code.bytes.append(kind == .awaitUsing ? 1 : 0)
        try adjust(-1)
    }

    /// Initialize the declared identifier `idNode` from the stack.
    func emitDeclInit(_ idNode: Int32) throws(JSCompileError) {
        let r = sa.ref(idNode)
        try emitStoreRef(r, name: ast[idNode].a, initialize: true)
    }

    /// Jump to falseLabel when the expression is falsy (with && / || / !
    /// short circuits).
    func emitCondition(_ n: Int32, falseLabel: Int) throws(JSCompileError) {
        try emitExpr(n)
        try emitJump(.jumpIfFalse, falseLabel, effect: -1)
    }

    func takeLabels() -> [Int32] {
        let l = fs.pendingLabels
        fs.pendingLabels = []
        return l
    }

    func pushLoop(_ breakL: Int, _ contL: Int, labels: [Int32], kind: JSControlKind = .loop,
                  contDepth: Int? = nil) {
        var c = JSControl(kind: kind)
        c.labels = labels
        c.breakLabel = breakL
        c.continueLabel = contL
        c.breakDepth = fs.depth
        c.continueDepth = contDepth ?? fs.depth
        c.depth = contDepth ?? fs.depth
        fs.controls.append(c)
    }

    func emitWhile(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        let labels = takeLabels()
        let top = newLabel(), brk = newLabel()
        try place(top)
        try emitCondition(node.a, falseLabel: brk)
        pushLoop(brk, top, labels: labels)
        try emitStatement(node.b)
        fs.controls.removeLast()
        try emitJump(.jump, top)
        try place(brk, dead: true)
    }

    func emitDoWhile(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        let labels = takeLabels()
        let top = newLabel(), cont = newLabel(), brk = newLabel()
        try place(top)
        pushLoop(brk, cont, labels: labels)
        try emitStatement(node.a)
        fs.controls.removeLast()
        try place(cont)
        try emitExpr(node.b)
        try emitJump(.jumpIfTrue, top, effect: -1)
        try place(brk)
    }

    func emitFor(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        let labels = takeLabels()
        let scope = sa.nodeScope[n]
        if let s = scope { try enterScope(s) }
        if let k = usingKind(node.a) {
            // `for (using x = ...; ;)`: disposed when the loop ends.
            try emitUsingRegion(async: k == .awaitUsing) { () throws(JSCompileError) in
                try emitForLoop(n, labels: labels, scope: scope)
            }
        } else {
            try emitForLoop(n, labels: labels, scope: scope)
        }
        if let s = scope { try exitScope(s) }
    }

    func emitForLoop(_ n: Int32, labels: [Int32], scope: Int32?) throws(JSCompileError) {
        let node = ast[n]
        if node.a >= 0 {
            if ast.kind(node.a) == .varDecl { try emitVarDecl(node.a) }
            else { try emitExpr(node.a); try emit(.pop, -1) }
        }
        // The initializer environment remains visible to closures created there.
        if let s = scope, sa.scopes[Int(s)].hasEnv, ast[node.a].op == JSVarKind.let.rawValue {
            try emit(.cloneEnv, 0)
        }
        let top = newLabel(), cont = newLabel(), brk = newLabel()
        try place(top)
        if node.b >= 0 { try emitCondition(node.b, falseLabel: brk) }
        pushLoop(brk, cont, labels: labels)
        try emitStatement(node.d)
        fs.controls.removeLast()
        try place(cont)
        if let s = scope, sa.scopes[Int(s)].hasEnv { try emit(.cloneEnv, 0) }
        if node.c >= 0 { try emitExpr(node.c); try emit(.pop, -1) }
        try emitJump(.jump, top)
        try place(brk, dead: true)
    }

    /// Assign the value on the stack to a for-in/of left side.
    func emitForTarget(_ left: Int32) throws(JSCompileError) {
        if ast.kind(left) == .varDecl {
            let vd = ast[left]
            let kind = JSVarKind(rawValue: vd.op) ?? .var
            guard let d = ast.list(vd.a, vd.b).first else { throw internalError("for declaration") }
            if kind.isUsing { try emitDisposeAdd(kind) }
            try emitBindingInit(ast[d].a, mode: kind == .var ? .assignVar : .initialize)
        } else {
            try emitBindingInit(left, mode: .assign)
        }
    }

    func emitForIn(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        let labels = takeLabels()
        // Annex B: for (var x = init in o)
        if ast.kind(node.a) == .varDecl, let d = ast.list(ast[node.a].a, ast[node.a].b).first, ast[d].b >= 0 {
            try emitExpr(ast[d].b)
            try emitBindingInit(ast[d].a, mode: .assignVar)
        }
        let scope = sa.nodeScope[n]
        if let s = scope { try enterScope(s) }
        try emitExpr(node.b)
        if let s = scope { try exitScope(s) }
        try emit(.forInStart, 0)
        let cont = newLabel(), done = newLabel(), brk = newLabel()
        try place(cont)
        try emitJump(.forInNext, done, effect: 1, targetEffect: 0)
        if let s = scope { try enterScope(s) }
        try emitForTarget(node.a)
        pushLoop(brk, cont, labels: labels, contDepth: fs.depth)
        fs.controls[fs.controls.count - 1].breakDepth = fs.depth - 1
        if let s = scope, sa.scopes[Int(s)].hasEnv {
            // The per-iteration env is popped before continuing.
            fs.controls[fs.controls.count - 1].continueLabel = newLabel()
            let c2 = fs.controls[fs.controls.count - 1].continueLabel
            try emitStatement(node.c)
            fs.controls.removeLast()
            try place(c2)
            try exitScope(s)
            try emitJump(.jump, cont)
        } else {
            try emitStatement(node.c)
            fs.controls.removeLast()
            if let s = scope { try exitScope(s) }
            try emitJump(.jump, cont)
        }
        try place(done, dead: true)
        try emit(.pop, -1)
        try place(brk)
    }

    func emitForOf(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        let labels = takeLabels()
        let isAsync = node.flags & JSNodeFlags.await != 0
        let scope = sa.nodeScope[n]
        if let s = scope { try enterScope(s) }
        try emitExpr(node.b)
        if let s = scope { try exitScope(s) }
        setPos(n)
        try emit(isAsync ? .getAsyncIterator : .getIterator, 1)
        let iterDepth = fs.depth
        let cont = newLabel(), done = newLabel(), brk = newLabel(), landing = newLabel()
        try place(cont)
        if isAsync {
            // [it next] -> [it next result] -> await -> [it next value] or done.
            try emit(.dup2, 2)
            try emit(.swap, 0)
            try emitU16(.call, 0, -1)
            try emitAwait()
            try emitJump(.asyncIterResult, done, effect: 0, targetEffect: -1)
        } else {
            try emitJump(.iterNext, done, effect: 1, targetEffect: 0)
        }
        let start = fs.code.bytes.count
        if let s = scope { try enterScope(s) }
        let usingHead = usingKind(node.a)
        var headValue = -1
        if usingHead != nil {
            // The value waits in a local: the using region (inside the loop
            // control, so break and continue dispose first) binds it.
            headValue = tempLocal()
            try emitU32(.putLocal, headValue, -1)
        } else {
            try emitForTarget(node.a)
        }
        var c = JSControl(kind: .forOf)
        c.isAsync = isAsync
        c.labels = labels
        c.breakLabel = brk
        c.continueLabel = cont
        c.breakDepth = iterDepth - 2
        c.continueDepth = iterDepth
        c.depth = iterDepth
        func body() throws(JSCompileError) {
            if let k = usingHead {
                try emitUsingRegion(async: k == .awaitUsing) { () throws(JSCompileError) in
                    try emitU32(.getLocal, headValue, 1)
                    try emitForTarget(node.a)
                    try emitStatement(node.c)
                }
                freeTemp(headValue)
            } else {
                try emitStatement(node.c)
            }
        }
        if let s = scope, sa.scopes[Int(s)].hasEnv {
            // Remove the env control pushed by enterScope from under the
            // loop: continue pops it explicitly.
            c.continueLabel = newLabel()
            fs.controls.append(c)
            try body()
            fs.controls.removeLast()
            try place(c.continueLabel)
            try exitScope(s)
        } else {
            fs.controls.append(c)
            try body()
            fs.controls.removeLast()
            if let s = scope { try exitScope(s) }
        }
        let end = fs.code.bytes.count
        try emitJump(.jump, cont)
        // An exception in the body closes the iterator.
        fs.depth = iterDepth
        try place(landing, dead: true)
        fs.labels[landing].depth = iterDepth
        try adjust(1)
        if isAsync {
            // AsyncIteratorClose with a throw completion: await return(),
            // ignore its outcome, rethrow.
            let exc = tempLocal()
            try emitU32(.putLocal, exc, -1)
            try emitU8(.asyncReturnCall, 1, -1)
            let skip = newLabel()
            try emit(.dup, 1)
            try emit(.pushHole, 1)
            try emit(.strictEq, -1)
            try emitJump(.jumpIfTrue, skip, effect: -1)
            try emit(.await_, 1)
            try popN(2)
            try emit(.pushUndefined, 1)
            try place(skip)
            try emit(.pop, -1)
            try emitU32(.getLocal, exc, 1)
            try emit(.throwOp, -1)
            freeTemp(exc)
        } else {
            try emit(.iterCloseThrow, -3)
        }
        fs.code.handlers.append(JSHandler(start: UInt32(start), end: UInt32(end), target: UInt32(fs.labels[landing].pc),
                                          depth: UInt32(iterDepth)))
        try place(done, dead: true)
        try popN(2)
        try place(brk)
    }

    func emitBreakContinue(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        let isBreak = node.kind == .breakStmt
        let label = node.a
        var target = -1
        var i = fs.controls.count - 1
        while i >= 0 {
            let c = fs.controls[i]
            if label >= 0 {
                if c.labels.contains(label) && (isBreak || c.isLoop) { target = i; break }
            } else if isBreak ? (c.isLoop || c.kind == .switch_) : c.isLoop {
                target = i
                break
            }
            i -= 1
        }
        guard target >= 0 else { throw fail("break or continue target not found", n) }
        try emitJumpOut(target: target, mode: isBreak ? .break_ : .continue_, from: fs.controls.count - 1)
    }

    func emitLabeled(_ n: Int32) throws(JSCompileError) {
        // Collect a chain of labels: `a: b: while (...)`.
        var labels: [Int32] = []
        var body = n
        while ast.kind(body) == .labeled {
            labels.append(ast[body].a)
            body = ast[body].b
        }
        switch ast.kind(body) {
        case .whileStmt, .doWhile, .forStmt, .forIn, .forOf:
            fs.pendingLabels = labels
            try emitStatement(body)
            fs.pendingLabels = []
        default:
            let brk = newLabel()
            var c = JSControl(kind: .label)
            c.labels = labels
            c.breakLabel = brk
            c.breakDepth = fs.depth
            fs.controls.append(c)
            try emitStatement(body)
            fs.controls.removeLast()
            try place(brk)
        }
    }

    func emitSwitch(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        try emitExpr(node.a)
        let scope = sa.nodeScope[n]
        let cases = Array(ast.list(node.b, node.c))
        if let s = scope {
            // BlockDeclarationInstantiation, before any case selector runs.
            try enterScope(s)
            var all: [Int32] = []
            for c in cases { all.append(contentsOf: ast.list(ast[c].b, ast[c].c)) }
            try hoistFunctions(all[...], scope: s)
        }
        var caseLabels: [Int] = []
        var defaultIndex = -1
        for (i, c) in cases.enumerated() {
            let l = newLabel()
            caseLabels.append(l)
            let cn = ast[c]
            if cn.a < 0 { defaultIndex = i; continue }
            setPos(c)
            try emit(.dup, 1)
            try emitExpr(cn.a)
            try emit(.strictEq, -1)
            try emitJump(.jumpIfTrue, l, effect: -1)
        }
        let endL = newLabel(), brk = newLabel()
        try emitJump(.jump, defaultIndex >= 0 ? caseLabels[defaultIndex] : endL)
        var ctl = JSControl(kind: .switch_)
        ctl.breakLabel = brk
        ctl.breakDepth = fs.depth - 1
        fs.controls.append(ctl)
        for (i, c) in cases.enumerated() {
            try place(caseLabels[i], dead: true)
            try emitStatements(ast.list(ast[c].b, ast[c].c))
        }
        fs.controls.removeLast()
        try place(endL)
        try emit(.pop, -1)
        try place(brk)
        if let s = scope { try exitScope(s) }
    }

    func emitTry(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        if node.d >= 0 {
            try emitWithFinally({ () throws(JSCompileError) in try emitTryCatch(n) },
                                finallyBody: { () throws(JSCompileError) in try emitBlock(node.d) })
        } else {
            try emitTryCatch(n)
        }
    }

    /// try { a } catch { c } (or just the try block).
    func emitTryCatch(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        let tryDepth = fs.depth
        var envSave = -1
        if fs.hasBlockEnvs && node.c >= 0 {
            envSave = tempLocal()
            try emitU32(.saveEnv, envSave, 0)
        }
        let after = newLabel()
        // try block
        let start = fs.code.bytes.count
        try emitBlock(node.a)
        let end = fs.code.bytes.count
        if node.c >= 0 {
            try emitJump(.jump, after)
            // catch
            let landing = newLabel()
            fs.labels[landing].depth = tryDepth
            try place(landing, dead: true)
            fs.code.handlers.append(JSHandler(start: UInt32(start), end: UInt32(end),
                                              target: UInt32(fs.labels[landing].pc), depth: UInt32(tryDepth)))
            try adjust(1)
            if envSave >= 0 { try emitU32(.restoreEnv, envSave, 0) }
            guard let cs = sa.nodeScope[node.c] else { throw internalError("catch scope") }
            try resetCompletion()
            try enterScope(cs)
            if node.b >= 0 { try emitBindingInit(node.b, mode: .initialize) } else { try emit(.pop, -1) }
            let h = ast[node.c]
            let stmts = ast.list(h.a, h.b)
            let body = sa.catchBodyScope[node.c] ?? cs
            if body != cs { try enterScope(body) }
            try hoistFunctions(stmts, scope: body)
            try emitStatements(stmts)
            if body != cs { try exitScope(body) }
            try exitScope(cs)
        }
        try place(after)
        if envSave >= 0 { freeTemp(envSave) }
    }

    /// `body` runs protected; `finallyBody` runs however it completes, with
    /// (value, kind) on the stack (see "Exceptions" in jsbytecode.swift),
    /// then break / continue / return / throw resume.
    func emitWithFinally(_ body: () throws(JSCompileError) -> Void,
                         finallyBody: () throws(JSCompileError) -> Void) throws(JSCompileError) {
        let tryDepth = fs.depth
        var envSave = -1
        if fs.hasBlockEnvs {
            envSave = tempLocal()
            try emitU32(.saveEnv, envSave, 0)
        }
        let fin = newLabel()
        let finallyStart = fs.code.bytes.count
        var c = JSControl(kind: .finally_)
        c.depth = tryDepth
        c.finallyLabel = fin
        fs.controls.append(c)
        try body()
        do {
            let finEnd = fs.code.bytes.count
            var ctl = fs.controls.removeLast()
            // Normal completion.
            try emit(.pushUndefined, 1)
            try pushInt(0)
            try emitJump(.jump, fin)
            // Exception: (exc, 1).
            let landing = newLabel()
            fs.depth = tryDepth
            try place(landing, dead: true)
            fs.labels[landing].depth = tryDepth
            fs.code.handlers.append(JSHandler(start: UInt32(finallyStart), end: UInt32(finEnd),
                                              target: UInt32(fs.labels[landing].pc), depth: UInt32(tryDepth)))
            try adjust(1)
            if envSave >= 0 { try emitU32(.restoreEnv, envSave, 0) }
            try pushInt(1)
            try emitJump(.jump, fin)
            fs.depth = tryDepth + 2
            try place(fin, dead: true)
            // A normally completing finally does not replace the try/catch
            // value. Its abrupt completions use its own statement value.
            var completionSave = -1
            if fs.completionLocal >= 0 {
                completionSave = tempLocal()
                try emitU32(.getLocal, fs.completionLocal, 1)
                try emitU32(.putLocal, completionSave, -1)
                try resetCompletion()
            }
            try finallyBody()
            if completionSave >= 0 {
                try emitU32(.getLocal, completionSave, 1)
                try emitU32(.putLocal, fs.completionLocal, -1)
                freeTemp(completionSave)
            }
            // Dispatch: kind 0 falls through, 1 rethrows, k >= 2 exits.
            ctl.exits = fs.controls.count >= 0 ? ctl.exits : []
            let exits = ctl.exits
            markPos()
            fs.code.bytes.append(JSOp.finallyDispatch.rawValue)
            put16(exits.count)
            var tableAt: [Int] = []
            for _ in exits { tableAt.append(fs.code.bytes.count); put32(0) }
            let tableEnd = fs.code.bytes.count
            var exitLabels: [Int] = []
            for at in tableAt {
                let l = newLabel()
                fs.labels[l].fixups.append((at, tableEnd))
                fs.labels[l].depth = tryDepth + 1
                exitLabels.append(l)
            }
            let fallDepth = tryDepth
            let done = newLabel()
            fs.depth = fallDepth
            try emitJump(.jump, done)
            for (i, e) in exits.enumerated() {
                try place(exitLabels[i], dead: true)
                if e.mode == .return_ {
                    if fs.returnLocal < 0 { fs.returnLocal = newLocal() }
                    try emitU32(.putLocal, fs.returnLocal, -1)
                } else {
                    try emit(.pop, -1)
                }
                try emitJumpOut(target: e.target, mode: e.mode, from: fs.controls.count - 1)
                fs.depth = tryDepth
            }
            try place(done, dead: true)
        }
        if envSave >= 0 { freeTemp(envSave) }
    }
}
