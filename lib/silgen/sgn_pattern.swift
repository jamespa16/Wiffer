// Variables and patterns. SELF_HOST_ROADMAP.md SH9.
//
// After Swift's lib/SILGen/SILGenDecl.cpp (what a binding initialises) and
// SILGenPattern.cpp (the matrix of a `switch`) (Apache License 2.0 with Runtime Library
// Exception; swift.org).

// MARK: Initialising variables

/// A `let`: its value itself, or memory for one that has to have an address.
final class SgnLetInit: SgnInit {
    let decl: SwlDecl
    let to: Value?
    let cleanup: SgnCleanupHandle
    let hasDebugValue: Bool
    /// The same place, if its elements are initialised one by one.
    private var whole: SgnAddressInit?
    /// Memory for a value that something points into, and its loan.
    private var buffer: Value?
    private var lent = SgnCleanupHandle.none

    init(_ s: SgnFunction, _ d: SwlDecl, isUninitialized: Bool, hasDebugValue: Bool) throws(SgnError) {
        decl = d; self.hasDebugValue = hasDebugValue
        let place = s.location
        defer { s.location = place }
        s.move(to: d)
        let t = s.lowered(s.mapped(s.sema.valueType(of: d)))
        if isUninitialized || !s.isLoadable(t) || t.isMoveOnly() {
            var a = try s.allocStack(t, s.isDerived ? BridgedSILDebugVariable() : s.debugVariable(s.types.text(d.name), isLet: true), lexical: s.isLexical(t))
            s.push(.deallocStack(a))
            if isUninitialized { a = try s.markUninitialized(a, .variable) }
            to = a
            cleanup = s.push(.endLet(a), .dormant)
        } else {
            to = nil
            cleanup = s.push(.nothing, .dormant)
            if s.isPointedInto(d) {
                let a = try s.allocStack(t, BridgedSILDebugVariable(), isFromVarDecl: false)
                s.push(.deallocStack(a))
                buffer = a
                lent = s.push(.nothing, .dormant)
            }
        }
    }
    override func address(_ s: SgnFunction) throws(SgnError) -> Value? { to }
    override func split(_ s: SgnFunction, _ type: SwlType) throws(SgnError) -> [SgnInit]? {
        guard let to else { return nil }
        let i = SgnAddressInit(to, cleanup)
        whole = i
        return try i.split(s, type)
    }
    override func store(_ s: SgnFunction, _ v: SgnValue, isInit: Bool) throws(SgnError) {
        if let to { return try s.initialize(to, v, isInit: isInit) }
        guard let given = v.value else { throw s.error("internal error: a `let` without a value") }
        var value = isInit ? given : try s.copy(given)
        let isOwned = !isInit || v.hasCleanup
        if isInit, v.hasCleanup { try s.forward(v.cleanup) }
        let t = value.bridged.getType()
        if !t.ast.isMetatypeType() {
            if !isOwned, !s.isTrivial(value), value.bridged.getOwnership() == .Guaranteed { value = try s.beginBorrow(value, isLexical: s.isLexical(t), fromVarDecl: true) }
            else { value = try s.single(s.builder().createMoveValue(value.bridged, s.isLexical(t), false, true)) }
        }
        s.variables[decl.id] = SgnVarLoc(value: value, box: nil)
        s.cleanups[Int(cleanup.index)].action = .endLet(value)
        if let buffer {
            let b = try s.single(s.builder().createStoreBorrow(value.bridged, buffer.bridged))
            s.cleanups[Int(lent.index)].action = .endBorrow(b)
            s.addressBuffers[decl.id] = b
        }
        if hasDebugValue, !decl.name.isEmpty, !s.isDerived {
            try s.at(decl) { () throws(SgnError) in try s.debugValue(value, s.types.text(self.decl.name), isLet: self.decl.modifiers.contains(.let)) }
        }
    }
    override func finish(_ s: SgnFunction) throws(SgnError) {
        if let to { s.variables[decl.id] = SgnVarLoc(value: to, box: nil) }
        if let whole { try whole.finish(s) }
        try s.set(cleanup, .active)
        if lent.index >= 0 { try s.set(lent, .active) }
    }
}

/// A `var`: a box, which later passes put on the stack.
final class SgnBoxInit: SgnAddressInit {
    override var isVariable: Bool { true }
    let decl: SwlDecl
    let box: Value
    private let variable: Value
    private let uninitialized: SgnCleanupHandle
    private let release: SgnCleanupHandle

    init(_ s: SgnFunction, _ d: SwlDecl, _ mark: SgnMark?, argument: Int = 0, isDescribed: Bool = true, isFromVarDecl: Bool = true, isVar: Bool = false, isWrapped: Bool = false) throws(SgnError) {
        decl = d
        let place = s.location
        defer { s.location = place }
        s.move(to: d)
        let formal = s.e.captureType(SgnCapture(decl: d, kind: .box)), isLet = d.modifiers.contains(.let) && !isVar
        var l = s.e.lowered(formal, s.sig)
        // One that isn't copied implicitly, as what it is.
        if isWrapped { l = s.ast.moveOnlyWrapped(l) }
        let t = BridgedType(s.environment(l))
        let boxType = s.environment(s.e.box(l, s.sig, isMutable: !t.isMoveOnly() || !isLet))
        var a = NsilInstSpec(.allocBoxInst)
        a.types = [BridgedType(boxType)]
        if isDescribed, !s.isDerived { a.variable = s.debugVariable(s.e.variableName(d), isLet: isLet, argument: argument) }
        if t.isMoveOnly(), !isWrapped { a.flags |= 1 << UInt32(NsilBit.moveable) }
        var b = try s.value(a)
        if let mark { b = try s.markUninitialized(b, mark) }
        let borrow = try s.beginBorrow(b, isLexical: !isWrapped && s.isLexical(t), fromVarDecl: isFromVarDecl)
        box = borrow
        let p = try s.projectBox(borrow)
        variable = p
        release = s.push(.endBox(address: p, borrow: borrow, box: b), .dormant)
        uninitialized = s.push(.custom { (s, _) throws(SgnError) in
            try s.ends(.endBorrowInst, [borrow])
            try s.ends(.deallocBoxInst, [b])
        })
        super.init(isWrapped ? try s.unwrapped(p) : p)
    }
    override func finish(_ s: SgnFunction) throws(SgnError) {
        s.variables[decl.id] = SgnVarLoc(value: variable, box: box)
        try super.finish(s)
        try s.set(uninitialized, .dead)
        try s.set(release, .active)
    }
    override func store(_ s: SgnFunction, _ v: SgnValue, isInit: Bool) throws(SgnError) {
        if to.bridged.getType().ast.node.kind.isReference { return try s.storeReference(try s.plusOne(v), to, isInit: true) }
        try super.store(s, v, isInit: isInit)
    }
    override func address(_ s: SgnFunction) throws(SgnError) -> Value? { to.bridged.getType().ast.node.kind.isReference ? nil : to }
}

/// A global variable where a file's statements give it its value.
final class SgnGlobalInit: SgnAddressInit {
    override var isVariable: Bool { true }
    let decl: SwlDecl
    init(_ s: SgnFunction, _ d: SwlDecl, isUninitialized: Bool) throws(SgnError) {
        decl = d
        let place = s.location
        defer { s.location = place }
        s.move(to: d)
        guard let g = s.e.global(d) else { throw s.error("internal error: a global without a place") }
        var a = NsilInstSpec(.allocGlobalInst)
        a.global = g
        try s.add(a)
        var p = try s.single(s.builder().createGlobalAddr(g.bridged, OptionalBridgedValue(obj: nil)))
        if isUninitialized { p = try s.markUninitialized(p, .variable) }
        super.init(p)
        s.variables[d.id] = SgnVarLoc(value: p, box: nil, enforcement: p.bridged.getType().isMoveOnly() ? 3 : -1)
    }
}

/// What a pattern that may not match does with a value.
final class SgnRefutableInit: SgnInit {
    let pattern: Int32
    let inner: SgnInit?
    let failure: SgnJumpDest
    init(_ p: Int32, _ i: SgnInit?, _ f: SgnJumpDest) { pattern = p; inner = i; failure = f }

    override func store(_ s: SgnFunction, _ v: SgnValue, isInit: Bool) throws(SgnError) {
        let node = s.body[pattern]
        switch node.kind {
        case .somePattern: try payload(s, v, s.someIndex, s.type(s.body.child(pattern, 0)))
        case .enumPattern:
            guard let i = s.e.caseIndex(s.sema.decls[Int(node.decl)]) else { throw s.error("internal error: no such case", pattern) }
            try payload(s, v, i, node.first >= 0 ? s.type(node.first) : .none)
        case .boolPattern:
            let c = try s.structExtract(try s.forward(v), 0)
            let next = s.makeBlock(), out = try s.block(for: failure)
            try s.condBranch(c, node.value == 1 ? next : out, node.value == 1 ? out : next)
            s.block = next
        case .exprPattern:
            try s.scope { () throws(SgnError) in
                try s.bindMatch(pattern, v, isInit: true)
                let c = try s.scope { () throws(SgnError) in try s.structExtract(try s.single(try s.emit(s.body.child(pattern, 0), .none)).value!, 0) }
                let next = s.makeBlock(), out = try s.block(for: failure)
                try s.condBranch(c, next, out)
                s.block = next
            }
        case .isPattern:
            let r = try s.conditionalCast(v, s.type(pattern), node.thrown, .none)
            try payload(s, r, s.someIndex, node.first >= 0 ? s.type(node.first) : .none)
        default: throw s.unsupported("this pattern in a condition (\(node.kind.rawValue))", pattern)
        }
    }
    private func payload(_ s: SgnFunction, _ v: SgnValue, _ index: Int, _ t: SwlType) throws(SgnError) {
        let next = s.makeBlock()
        // The variables' own cleanups were there before.
        try s.scope { () throws(SgnError) in try self.matched(s, v, index, t) }
        try s.branch(next)
        s.block = next
    }
    private func matched(_ s: SgnFunction, _ v: SgnValue, _ index: Int, _ t: SwlType) throws(SgnError) {
        let et = v.type, count = s.caseCount(et)
        let some = s.makeBlock(), other = s.makeBlock()
        let isAddress = v.isAddress, hadCleanup = v.hasCleanup
        let hasPayload = et.nsilHasPayload(index, s.fb)
        // In memory it is there until the end of the expression, or until its payload is taken.
        let value = isAddress ? v.value! : try s.forward(v)
        // With two cases the other one is named.
        try s.switchEnum(value, count == 2 ? (index == 1 ? [(1, some), (0, other)] : [(index, some), (1 - index, other)]) : [(index, some)], count == 2 ? nil : other)
        s.block = other
        if !isAddress {
            if count == 2 {
                if et.nsilHasPayload(1 - index, s.fb) {
                    let a = s.forwardingArgument(other, et.getEnumCasePayload(1 - index, s.fb), value.ownership)
                    if a.bridged.getOwnership() == .Owned { try s.destroy(a) }
                }
            } else {
                let a = s.forwardingArgument(other, et, value.ownership)
                if a.bridged.getOwnership() == .Owned { try s.destroy(a) }
            }
        }
        try s.branchThroughCleanups(failure)
        s.block = some
        guard hasPayload else { return }
        let pt = et.getEnumCasePayload(index, s.fb)
        var p: SgnValue
        if isAddress {
            guard inner != nil else { return }
            _ = try s.forward(v)
            let a = try s.enumPayload(.uncheckedTakeEnumDataAddrInst, value, index)
            p = s.isTrivial(a) ? SgnValue(a) : SgnValue(a, s.push(.destroy(a)))
            if s.isLoadable(a) { p = s.managed(try s.load(try s.forward(p), take: true)) }
        } else {
            let a = s.forwardingArgument(some, pt, value.ownership)
            p = a.bridged.getOwnership() == .Owned ? s.managed(a) : SgnValue(a)
        }
        guard let inner else { return try s.end(p) }
        if pt.ast.node.kind == .box {
            let a = try s.projectBox(p.value!)
            let held = s.isLoadable(a) ? try s.scope { () throws(SgnError) in try s.copy(try s.load(a, .guaranteed, isGuaranteed: true).value!) } : try { () throws(SgnError) in
                let to = try s.temporary(a.bridged.getType())
                try s.copyAddr(a, to, take: false, initialize: true)
                return to
            }()
            p = s.isTrivial(held) ? SgnValue(held) : SgnValue(held, s.push(.destroy(held)))
        }
        // `(grab: Int)` is a tuple of one.
        if p.type.getObjectType().sgnIsTuple, p.type.getObjectType().getNumTupleElements() == 1, !s.isTuple(t) {
            if inner is SgnTupleInit { return try inner.store(s, p, isInit: true) }
            p = try s.elements(p)[0]
        }
        try inner.store(s, try s.natural(p, t), isInit: true)
    }
    override func finish(_ s: SgnFunction) throws(SgnError) { try inner?.finish(s) }
}

/// The kinds of mark_uninitialized.
enum SgnMark: Int { case variable = 0, rootSelf, crossModuleRootSelf, derivedSelf, derivedSelfOnly, delegatingSelf, delegatingSelfAllocated, out }

extension SgnFunction {
    func isLexical(_ t: BridgedType) -> Bool { ast.properties(of: t.ast).contains(.lexical) }
    func markUninitialized(_ v: Value, _ k: SgnMark) throws(SgnError) -> Value { try single(builder().createMarkUninitialized(v.bridged, k.rawValue)) }
    func projectBox(_ b: Value) throws(SgnError) -> Value {
        var s = NsilInstSpec(.projectBoxInst)
        s.operands = [b]
        s.types = [BridgedType.getBoxFieldType(b.bridged.getType().getCanType(), 0, fb).getAddressType()]
        return try value(s)
    }
    func caseCount(_ t: BridgedType) -> Int { t.sgnCaseCount }
    /// A block that runs the cleanups and goes there. emitBlockForCleanups
    func block(for d: SgnJumpDest) throws(SgnError) -> BasicBlock {
        let b = makeBlock()
        try at(b) { () throws(SgnError) in try self.branchThroughCleanups(d) }
        return b
    }
    func end(_ v: SgnValue) throws(SgnError) { if v.hasCleanup { try destroy(try forward(v)) } }

    /// emitInitializationForVarDecl
    func initialization(_ d: SwlDecl, isLet: Bool, hasDebugValue: Bool = true, isUninitialized: Bool = false) throws(SgnError) -> SgnInit {
        if !sema.isStored(d) { return SgnIgnored() }
        if e.isGlobal(d) { return try SgnGlobalInit(self, d, isUninitialized: isUninitialized) }
        let isReference = sema.referenceType(of: d) != sema.valueType(of: d)
        if isLet, !isReference, !lowered(sema.valueType(of: d)).isMoveOnly() { return try SgnLetInit(self, d, isUninitialized: isUninitialized, hasDebugValue: hasDebugValue) }
        return try SgnBoxInit(self, d, isUninitialized ? .variable : nil)
    }

    /// InitializationForPattern
    func initialization(pattern id: Int32, _ failure: SgnJumpDest?, isUninitialized: Bool = false) throws(SgnError) -> SgnInit {
        let node = body[id]
        switch node.kind {
        case .typedPattern: return try initialization(pattern: node.first, failure, isUninitialized: isUninitialized)
        case .anyPattern: return SgnIgnored()
        case .namedPattern:
            let d = sema.decls[Int(node.decl)]
            return try initialization(d, isLet: d.modifiers.contains(.let), isUninitialized: isUninitialized)
        case .tuplePattern:
            if isTooDeep { throw error("patterns nested too deeply", id) }
            var parts: [SgnInit] = []
            for c in body.children(id) { parts.append(try initialization(pattern: c, failure, isUninitialized: isUninitialized)) }
            return SgnTupleInit(parts)
        case .isPattern where isWildcardCast(node): return SgnIgnored()
        case .isPattern, .somePattern, .enumPattern, .boolPattern, .exprPattern:
            guard let failure else { throw error("internal error: a pattern that has to match", id) }
            let hasInner = node.kind != .exprPattern && node.first >= 0
            return SgnRefutableInit(id, hasInner ? try initialization(pattern: node.first, failure) : nil, failure)
        default: throw unsupported("this pattern (\(node.kind.rawValue))", id)
        }
    }

    /// The variable that a pattern's `~=` compares with.
    func bindMatch(_ pattern: Int32, _ v: SgnValue, isInit: Bool) throws(SgnError) {
        let t = type(pattern)
        var value = v
        if !isInit || !v.hasCleanup, !isPlusOne(v) { value = try plusOne(v) }
        guard let x = value.value else { throw error("internal error: nothing to match", pattern) }
        if x.bridged.getType().isAddress() || x.bridged.getType().ast.isMetatypeType() { matchValue = value; return }
        let lt = x.bridged.getType()
        let moved = try single(builder().createMoveValue(try forward(value).bridged, isLexical(lt), false, true))
        push(.endLet(moved))
        if isInit { try debugValue(moved, "$match", isLet: true) }
        matchValue = SgnValue(moved)
        _ = t
    }

    // MARK: Bindings

    func emitBinding(_ id: Int32) throws(SgnError) {
        let children = body.children(id), hasValue = body[children[1]].kind != .none
        let i = try initialization(pattern: children[0], nil, isUninitialized: !hasValue)
        guard hasValue else { return try i.finish(self) }
        try scope { () throws(SgnError) in try self.emit(children[1], into: i) }
    }

    // MARK: Conditions

    /// isWildcardIsPattern
    func isWildcardCast(_ n: SwlNode) -> Bool { n.value == SwlCastKind.coercion.rawValue && (n.first < 0 || body[n.first].kind == .anyPattern) }
    /// `is T` without a pattern below it looks at the value where it is
    /// (IsPatternInitialization::tryInitializeFromStorageReference).
    func testInPlace(_ p: Int32, _ failure: SgnJumpDest, _ operand: () throws(SgnError) -> SgnValue) throws(SgnError) -> Bool {
        let n = body[p]
        guard n.kind == .isPattern, n.value == SwlCastKind.value.rawValue, n.first < 0 || body[n.first].kind == .anyPattern,
              !isMoveOnly(type(p)), isTestable(type(p), mapped(n.thrown)) else { return false }
        try evaluation { () throws(SgnError) in
            let v = try operand(), next = self.makeBlock()
            try self.testBranch(v, self.type(p), self.mapped(n.thrown), next, try self.block(for: failure))
            self.block = next
        }
        return true
    }
    func emitConditions(_ list: [Int32], _ failure: SgnJumpDest) throws(SgnError) {
        for c in list {
            let node = body[c]
            if node.kind == .bindingCondition {
                let p = body.child(c, 0), i = try initialization(pattern: p, failure)
                if try testInPlace(p, failure, { () throws(SgnError) in try self.testOperand(self.body.child(c, 1)) }) {
                    try i.finish(self)
                    continue
                }
                try scope { () throws(SgnError) in try self.emit(self.body.child(c, 1), into: i) }
                continue
            }
            let test: Value, place = location
            defer { location = place }
            if node.kind != .availableCondition { locate(c) } else { keepSource(c, at: location.getSourceLocation()) }
            if node.kind == .availableCondition { test = try integerLiteral(ast.builtinInteger(width: 1), 1) } else {
                test = try scope { () throws(SgnError) in try self.structExtract(try self.forward(try self.single(try self.emit(c, .none))), 0) }
            }
            let out = try block(for: failure), next = makeBlock()
            try condBranch(test, next, out)
            block = next
        }
    }
}

// MARK: Switches

/// A `case` whose body several patterns or a `fallthrough` lead to.
final class SgnCaseBody {
    let clause: Int32
    var shared: BasicBlock?
    let isFallthroughTarget: Bool
    /// The variables of the first pattern; those of the others have the same names.
    var variables: [SwlDecl] = []
    var temporaries: [Int32: Value] = [:]
    init(_ c: Int32, isFallthroughTarget: Bool) { clause = c; self.isFallthroughTarget = isFallthroughTarget }
}

enum SgnConsumption { case takeAlways, takeOnSuccess, copyOnSuccess, borrow }
struct SgnMatched {
    var value: SgnValue
    var how: SgnConsumption
}
private struct SgnRow {
    var item: Int32
    var cases: SgnCaseBody
    /// -1: anything.
    var columns: [Int32]
    var condition: Int32
}

final class SgnMatch {
    unowned(unsafe) let s: SgnFunction
    let node: Int32
    var cases: [SgnCaseBody] = []
    var depth = 0
    /// Emits a case's body and what comes after it.
    let finish: (SgnCaseBody) throws(SgnError) -> Void
    /// What a switch that consumes a noncopyable value takes apart once a case is found; until
    /// then the value is lent, and the borrow's cleanups are those above `lent`.
    var consumed: SgnValue?
    var lent = 0
    private var found: [(cases: SgnCaseBody, pattern: Int32, block: BasicBlock)] = []
    typealias Failure = () throws(SgnError) -> Void
    init(_ s: SgnFunction, _ node: Int32, _ finish: @escaping (SgnCaseBody) throws(SgnError) -> Void) { self.s = s; self.node = node; self.finish = finish }

    private func variables(_ pattern: Int32) -> [SwlDecl] {
        var out: [SwlDecl] = [], work = [pattern]
        while let p = work.popLast() {
            let n = s.body[p]
            if n.kind == .namedPattern { out.append(s.sema.decls[Int(n.decl)]) } else if n.kind != .exprPattern { work += s.body.children(p).reversed() }
        }
        return out
    }

    fileprivate func rows(_ clauses: [Int32]) throws(SgnError) -> [SgnRow] {
        var out: [SgnRow] = [], falls = false
        for c in clauses {
            let items = Array(s.body.children(c).prefix(Int(s.body[c].value)))
            let made = SgnCaseBody(c, isFallthroughTarget: falls)
            cases.append(made)
            if let i = items.first { made.variables = variables(s.body.child(i, 0)) }
            if falls || items.count > 1 {
                let b = s.makeBlock()
                made.shared = b
                for v in made.variables {
                    let t = s.lowered(s.mapped(s.sema.valueType(of: v)))
                    if s.isLoadable(t) { _ = s.argument(b, t) }
                }
            }
            for i in items {
                let guarded = s.body.child(i, 1)
                out.append(SgnRow(item: i, cases: made, columns: [s.body.child(i, 0)], condition: guarded >= 0 && s.body[guarded].kind != .none ? guarded : -1))
            }
            falls = endsInFallthrough(c)
        }
        for c in cases where c.shared != nil {
            for v in c.variables {
                let t = s.lowered(s.mapped(s.sema.valueType(of: v)))
                if !s.isLoadable(t) { c.temporaries[v.id] = try s.temporary(t) }
            }
        }
        depth = s.cleanups.count
        return out
    }
    private func endsInFallthrough(_ clause: Int32) -> Bool {
        // Only at the end of the body, or inside of its statements.
        var work = [s.body.children(clause).last ?? -1]
        while let x = work.popLast() {
            if x < 0 { continue }
            let k = s.body[x].kind
            if k == .fallthroughStmt { return true }
            if k == .switchStmt || !k.isStatement { continue }
            work += s.body.children(x)
        }
        return false
    }

    // MARK: The matrix

    /// The pattern without what changes nothing; -1 for one that matches everything and
    /// binds nothing.
    private func plain(_ p: Int32) -> Int32 {
        var at = p
        while at >= 0 {
            let n = s.body[at]
            switch n.kind {
            case .typedPattern: at = n.first
            case .isPattern where s.isWildcardCast(n): return -1
            case .anyPattern: return -1
            default: return at
            }
        }
        return -1
    }
    private func specializing(_ p: Int32) -> Int32? {
        let q = plain(p)
        if q < 0 { return nil }
        switch s.body[q].kind {
        case .namedPattern, .exprPattern: return nil
        default: return q
        }
    }
    private func similar(_ p: Int32, _ first: Int32) -> Int32? {
        guard let q = specializing(p) else { return nil }
        func group(_ k: SwlNodeKind) -> SwlNodeKind { k == .somePattern ? .enumPattern : k }
        if s.body[q].kind == .isPattern, s.body[q].thrown != s.body[first].thrown { return nil }
        return group(s.body[q].kind) == group(s.body[first].kind) ? q : nil
    }
    private func column(_ rows: [SgnRow], _ first: Int) -> Int? {
        let n = rows[first].columns.count
        if n <= 1 { return n == 1 && specializing(rows[first].columns[0]) != nil ? 0 : nil }
        var best: Int?, longest = 0
        for c in 0..<n {
            guard let p = specializing(rows[first].columns[c]) else { continue }
            var r = first + 1
            while r < rows.count, similar(rows[r].columns[c], p) != nil { r += 1 }
            if r - first > longest { longest = r - first; best = c }
        }
        return best
    }
    private func isIrrefutable(_ p: Int32) -> Bool {
        let q = plain(p)
        if q < 0 { return true }
        switch s.body[q].kind {
        case .namedPattern: return true
        case .tuplePattern: return s.body.children(q).allSatisfy { isIrrefutable($0) }
        default: return false
        }
    }

    fileprivate func dispatch(_ rows: [SgnRow], _ args: [SgnMatched], _ outer: @escaping Failure) throws(SgnError) {
        s.depth += 1
        defer { s.depth -= 1 }
        if s.isTooDeep { throw s.error("patterns nested too deeply", node) }
        if rows.isEmpty { return try s.unreachable() }
        var first = 0
        while true {
            if first == rows.count { return try outer() }
            let depth = s.cleanups.count, access = s.accesses.count
            let exit = SgnJumpDest(block: s.makeBlock(), depth: depth)
            let c = column(rows, first), start = first
            if c == nil { first += 1 } else {
                let p = specializing(rows[start].columns[c!])!
                first += 1
                while first < rows.count, similar(rows[first].columns[c!], p) != nil { first += 1 }
            }
            let last = first
            let failure: Failure = { () throws(SgnError) in
                if last == rows.count { return try outer() }
                try self.s.branchThroughCleanups(exit)
            }
            if let c { try specialize(rows, args, start, last, c, failure) } else { try wildcard(rows, args, start, failure) }
            if s.block != nil { throw s.error("internal error: a case that goes on", node) }
            try s.endAccesses(to: access)
            try s.popCleanups(to: depth)
            // What comes after a match of everything can't be reached, but is made.
            if first == rows.count, !s.hasPredecessors(exit.block) { return s.erase(exit.block) }
            s.block = exit.block
        }
    }

    /// The value for a part of the matrix after which others may still need it
    /// (ArgForwarder). Puts the state of its cleanup into `saved`.
    private func forward(_ a: SgnMatched, isFinal: Bool, _ saved: inout [(SgnCleanupHandle, SgnCleanup.State)]) throws(SgnError) -> SgnMatched {
        guard a.value.hasCleanup else { return a }
        if !isFinal, !a.value.isAddress { return SgnMatched(value: try s.scopeBorrowed(a.value), how: .borrow) }
        saved.append((a.value.cleanup, try s.state(a.value.cleanup)))
        try s.set(a.value.cleanup, .persistentlyActive)
        return isFinal ? a : SgnMatched(value: a.value, how: .takeOnSuccess)
    }
    private func restore(_ saved: [(SgnCleanupHandle, SgnCleanup.State)]) throws(SgnError) { for (h, st) in saved.reversed() { try s.set(h, st) } }

    private func wildcard(_ rows: [SgnRow], _ given: [SgnMatched], _ row: Int, _ failure: @escaping Failure) throws(SgnError) {
        var saved: [(SgnCleanupHandle, SgnCleanup.State)] = [], args: [SgnMatched] = []
        for a in given { args.append(try forward(a, isFinal: row + 1 == rows.count, &saved)) }
        let r = rows[row]
        for (p, a) in zip(r.columns, args) {
            let q = plain(p)
            if q < 0 || s.body[q].kind != .exprPattern { continue }
            let place = s.location, wasHeld = s.isPlaceHeld
            defer { (s.location, s.isPlaceHeld) = (place, wasHeld) }
            if s.e.isKeepingSources, [.switchStmt, .switchExpr].contains(s.body[node].kind) {
                s.move(to: s.place(s.body.child(node, 0)))
                s.isPlaceHeld = true
            }
            try s.scope { () throws(SgnError) in
                let outerValue = s.matchValue
                try s.bindMatch(q, SgnValue(a.value.value!), isInit: false)
                try branch(on: s.body.child(q, 0), failure)
                s.matchValue = outerValue
            }
        }
        let isShared = r.cases.shared != nil, isTake = r.condition < 0
        for (p, a) in zip(r.columns, args) {
            let q = plain(p)
            if q < 0 || s.body[q].kind != .namedPattern { continue }
            if consumed != nil { continue }
            let d = s.sema.decls[Int(s.body[q].decl)], v = try s.natural(a.value, s.type(q))
            let take = a.how == .takeAlways || a.how == .takeOnSuccess && isTake
            if s.isMoveOnly(s.type(q)), !take { try lend(v, to: d); continue }
            let i = try s.initialization(d, isLet: isShared || d.modifiers.contains(.let), hasDebugValue: false)
            try i.store(s, take ? v : SgnValue(v.value!), isInit: take)
            try i.finish(s)
        }
        if consumed != nil {
            if r.condition >= 0 {
                try branch(on: r.condition, failure) { () throws(SgnError) in
                    for (p, a) in zip(r.columns, args) {
                        let q = self.plain(p)
                        if q < 0 || self.s.body[q].kind != .namedPattern { continue }
                        let d = self.s.sema.decls[Int(self.s.body[q].decl)], v = try self.s.natural(a.value, self.s.type(q))
                        if self.s.isMoveOnly(self.s.type(q)) { try self.lend(v, to: d); continue }
                        let i = try self.s.initialization(d, isLet: d.modifiers.contains(.let), hasDebugValue: false)
                        try i.store(self.s, SgnValue(v.value!), isInit: false)
                        try i.finish(self.s)
                    }
                }
            }
            try s.emitCleanups(to: lent)
            if let b = s.block { found.append((r.cases, s.body.child(r.item, 0), b)) }
            s.block = nil
            return try restore(saved)
        }
        if r.condition >= 0 { try branch(on: r.condition, failure) }
        try complete(r)
        try restore(saved)
    }
    /// bindBorrow: the case's variable is the value itself, which it can't consume.
    private func lend(_ v: SgnValue, to d: SwlDecl) throws(SgnError) {
        guard let x = v.value else { return }
        let m = try s.markUnresolved(v.isAddress ? try s.lent(x) : try s.copy(x), 2, isStrict: true)
        if !v.isAddress { s.push(.destroy(m)) }
        s.variables[d.id] = SgnVarLoc(value: m, box: nil)
    }

    /// emitDestructiveCaseBlocks: the value is no longer lent, and each case takes it apart.
    func emitConsuming() throws(SgnError) {
        guard let value = consumed else { return }
        try s.popCleanups(to: lent)
        for (c, pattern, block) in found {
            if c.shared != nil { throw s.unsupported("several patterns for one case of a noncopyable value", c.clause) }
            s.block = block
            var saved: [(SgnCleanupHandle, SgnCleanup.State)] = []
            if value.hasCleanup {
                saved.append((value.cleanup, try s.state(value.cleanup)))
                try s.set(value.cleanup, .persistentlyActive)
            }
            try s.scope { () throws(SgnError) in
                var subject = try self.s.forward(value)
                if value.isAddress {
                    subject = try self.s.beginAccess(subject, 3, 1, noNestedConflict: true)
                    self.s.push(.endAccess(subject))
                }
                if !c.variables.isEmpty { try self.take(pattern, self.s.managed(subject)) } else { _ = self.s.managed(subject) }
                try self.finish(c)
            }
            try restore(saved)
        }
        for c in cases { if let b = c.shared, !s.hasPredecessors(b) { s.erase(b); c.shared = nil } }
        s.block = nil
    }
    /// ConsumingPatternBindingVisitor. No deeper than the pattern was in `dispatch`.
    private func take(_ pattern: Int32, _ v: SgnValue) throws(SgnError) {
        s.depth += 1
        defer { s.depth -= 1 }
        if s.isTooDeep { throw s.error("patterns nested too deeply", node) }
        let q = plain(pattern)
        if q < 0 { return }
        let n = s.body[q]
        switch n.kind {
        case .namedPattern:
            let d = s.sema.decls[Int(n.decl)], isLet = d.modifiers.contains(.let)
            let i = try s.initialization(d, isLet: isLet, hasDebugValue: false)
            try i.store(s, try s.natural(v, s.type(q)), isInit: true)
            try i.finish(s)
            if !s.isDerived, let at = s.variables[d.id] { try s.at(d) { () throws(SgnError) in try self.s.debugValue(at.value, self.s.types.text(d.name), isLet: isLet) } }
        case .tuplePattern:
            let parts = s.body.children(q), t = v.type
            if v.isAddress {
                let base = try s.forward(v)
                for (i, p) in parts.enumerated() {
                    let a = try s.tupleElementAddr(base, i)
                    try take(p, s.managed(s.isLoadable(a) ? try s.load(a, take: true) : a))
                }
            } else {
                var d = NsilInstSpec(.destructureTupleInst)
                d.operands = [try s.forward(v)]
                d.types = (0..<t.getNumTupleElements()).map { t.getTupleElementType($0) }
                for (p, x) in zip(parts, Array(try s.add(d).results)) { try take(p, s.managed(x)) }
            }
        case .enumPattern, .somePattern:
            guard let i = n.kind == .somePattern ? s.someIndex : s.e.caseIndex(s.sema.decls[Int(n.decl)]) else { throw s.error("internal error: no such case", q) }
            if !v.type.nsilHasPayload(i, s.fb) { return }
            let part: Value
            if v.isAddress {
                let a = try s.enumPayload(.uncheckedTakeEnumDataAddrInst, try s.forward(v), i)
                part = s.isLoadable(a) ? try s.load(a, take: true) : a
            } else {
                var d = NsilInstSpec(.uncheckedEnumDataInst)
                d.operands = [try s.forward(v)]; d.small = i
                d.types = [v.type.getEnumCasePayload(i, s.fb)]
                part = try s.value(d)
            }
            if part.bridged.getType().ast.node.kind == .box { throw s.unsupported("an indirect case of a consumed noncopyable value", q) }
            if n.first >= 0 { try take(n.first, s.managed(part)) } else { _ = s.managed(part) }
        case .exprPattern, .boolPattern: return
        default: throw s.unsupported("this pattern for a consumed noncopyable value (\(n.kind.rawValue))", q)
        }
    }
    private func branch(on condition: Int32, _ failure: @escaping Failure, bind: () throws(SgnError) -> Void = {}) throws(SgnError) {
        let no = s.makeBlock(), yes = s.makeBlock()
        let place = s.location
        defer { s.location = place }
        let test = try s.scope { () throws(SgnError) in
            try bind()
            return try s.single(try s.emit(condition, .none)).value!
        }
        s.locate(condition)
        if [.switchStmt, .switchExpr].contains(s.body[node].kind) { s.move(to: s.place(s.body.child(node, 0))) }
        try s.condBranch(try s.structExtract(test, 0), yes, no)
        s.location = place
        s.block = no
        try failure()
        s.block = yes
    }

    private func complete(_ r: SgnRow) throws(SgnError) {
        let own = variables(s.body.child(r.item, 0))
        guard let shared = r.cases.shared else {
            for d in own {
                guard let at = s.variables[d.id] else { continue }
                if !s.isDerived { try s.at(d) { () throws(SgnError) in try self.s.debugValue(at.value, self.s.types.text(d.name), isLet: d.modifiers.contains(.let)) } }
            }
            return try finish(r.cases)
        }
        try s.branchThroughCleanups(SgnJumpDest(block: shared, depth: depth), try arguments(r.cases, from: own))
    }
    /// The variables of a shared case from those of a pattern that leads there.
    func arguments(_ c: SgnCaseBody, from own: [SwlDecl]) throws(SgnError) -> [Value] {
        var out: [Value] = []
        for v in c.variables {
            guard let d = own.first(where: { $0.name == v.name }), let at = s.variables[d.id] else { throw s.error("internal error: a case without \(s.types.text(v.name))", node) }
            if let t = c.temporaries[v.id] { try s.copyAddr(at.value, t, take: false, initialize: true); continue }
            out.append(at.value.bridged.getType().isAddress() ? try s.load(at.value) : try s.copy(at.value))
        }
        return out
    }

    func emitShared() throws(SgnError) {
        for c in cases {
            guard let b = c.shared else { continue }
            guard let p = b.predecessors.first else { s.erase(b); continue }
            s.move(b, after: p)
            s.block = b
            let depth = s.cleanups.count, access = s.accesses.count
            var next = 0
            let arguments = Array(b.arguments)
            // The other patterns' variables are the same ones to the body.
            var all: [SwlDecl] = []
            for i in s.body.children(c.clause).prefix(Int(s.body[c.clause].value)) { all += variables(s.body.child(i, 0)) }
            for v in c.variables {
                let value: Value
                if let t = c.temporaries[v.id] { value = t } else { value = arguments[next]; next += 1 }
                if !s.isTrivial(value) { s.push(.destroy(value)) }
                let isLet = v.modifiers.contains(.let)
                try s.at(v) { () throws(SgnError) in try self.s.debugValue(value, self.s.types.text(v.name), isLet: isLet) }
                s.push(.endFormalScope(value))
                var at = SgnVarLoc(value: value, box: nil)
                if !isLet {
                    s.variables[v.id] = nil
                    let i = try SgnBoxInit(s, v, nil)
                    let top = s.cleanups.count
                    _ = top
                    try i.store(s, SgnValue(value), isInit: false)
                    try i.finish(s)
                    at = s.variables[v.id]!
                }
                for d in all where d.name == v.name { s.variables[d.id] = at }
            }
            try finish(c)
            try s.endAccesses(to: access)
            try s.popCleanups(to: depth)
        }
    }

    // MARK: Taking values apart

    private func specialize(_ rows: [SgnRow], _ args: [SgnMatched], _ from: Int, _ to: Int, _ column: Int, _ failure: @escaping Failure) throws(SgnError) {
        let first = specializing(rows[from].columns[column])!, isFinal = to == rows.count
        var saved: [(SgnCleanupHandle, SgnCleanup.State)] = []
        let arg = try forward(args[column], isFinal: isFinal, &saved)
        /// The rows with a column replaced by those for its parts.
        func inner(_ parts: [SgnMatched], _ list: [(row: Int, patterns: [Int32])], _ failure: @escaping Failure) throws(SgnError) {
            var kept: [(SgnCleanupHandle, SgnCleanup.State)] = [], out: [SgnMatched] = []
            func add(_ i: Int) throws(SgnError) { out.append(try self.forward(args[i], isFinal: isFinal, &kept)) }
            for i in args.indices { if i == column { out.append(args[i]) } else { try add(i) } }
            // Not `Self.`: swiftc's ClosureSpecialization crashes on a closure that has it.
            SgnMatch.replace(&out, column, parts)
            var made: [SgnRow] = []
            for (r, patterns) in list {
                var x = rows[r]
                SgnMatch.replace(&x.columns, column, patterns)
                made.append(x)
            }
            try self.dispatch(made, out, failure)
            try self.restore(kept)
        }
        let list = (from..<to).map { (row: $0, pattern: specializing(rows[$0].columns[column])!) }
        switch s.body[first].kind {
        case .tuplePattern: try tuple(list, arg, inner, failure)
        case .enumPattern, .somePattern:
            try cases(list, arg, inner, failure) { row, p in
                rows[row].condition < 0 && (s.body[p].first < 0 || self.isIrrefutable(s.body[p].first))
                    && rows[row].columns.indices.allSatisfy { $0 == column || self.isIrrefutable(rows[row].columns[$0]) }
            }
        case .boolPattern: try bools(list, arg, inner, failure)
        case .isPattern:
            // emitIsDispatch
            if s.isMoveOnly(s.type(first)) { throw s.unsupported("a cast of a noncopyable value in a switch", first) }
            let from = s.type(first), to = s.mapped(s.body[first].thrown), rows = list.map { (row: $0.row, patterns: [s.body[$0.pattern].first]) }
            // tryEmitNoncopyableIsDispatch, which is for copyable values too: without a use of the
            // result there is no copy.
            if arg.value.isAddress, s.isTestable(from, to), s.body[first].value == SwlCastKind.value.rawValue,
               list.allSatisfy({ s.body[$0.pattern].first < 0 || s.body[s.body[$0.pattern].first].kind == .anyPattern }) {
                let no = s.makeBlock(), yes = s.makeBlock()
                try s.testBranch(SgnValue(arg.value.value!), from, to, yes, no)
                s.block = no
                try failure()
                s.block = yes
                try inner([SgnMatched(value: SgnValue(s.undef(s.lowered(to).getAddressType())), how: .copyOnSuccess)], rows, failure)
                return try restore(saved)
            }
            var operand = arg
            if s.isScalarCast(from, to) {
                if arg.value.isAddress { operand.value = try s.load(arg.value.value!, .guaranteed, isGuaranteed: true) }
                var x = operand.value.value!
                if x.bridged.getOwnership() == .Owned { x = try s.beginBorrow(x); s.push(.endBorrow(x)) }
                operand = SgnMatched(value: SgnValue(x), how: .borrow)
            } else {
                if !arg.value.isAddress {
                    let gf = s.general(from), t = try s.temporaryInit(gf)
                    try s.store(try s.forward(try s.converted(try s.plusOne(arg.value), gf)), t.to)
                    try t.finish(s)
                    operand.value = SgnValue(t.to)
                }
                operand = SgnMatched(value: SgnValue(operand.value.value!), how: .copyOnSuccess)
            }
            let fail = try undoing(arg, [], failure)
            try s.castBranch(operand, from, to, nil) { (v) throws(SgnError) in
                try inner([SgnMatched(value: v, how: .takeAlways)], rows, fail)
            } _: { () throws(SgnError) in try fail() }
        default: throw s.unsupported("this pattern in a switch (\(s.body[first].kind.rawValue))", first)
        }
        try restore(saved)
    }
    /// The first part takes the place of the whole, the others go to the end (specializeInPlace).
    private static func replace<T>(_ list: inout [T], _ i: Int, _ parts: [T]) {
        if let first = parts.first { list[i] = first; list += parts.dropFirst() } else { let last = list.removeLast(); if i < list.count { list[i] = last } }
    }
    private typealias Inner = ([SgnMatched], [(row: Int, patterns: [Int32])], @escaping Failure) throws(SgnError) -> Void

    private func tuple(_ list: [(row: Int, pattern: Int32)], _ given: SgnMatched, _ inner: Inner, _ failure: @escaping Failure) throws(SgnError) {
        let rows = list.map { (row: $0.row, patterns: s.body.children($0.pattern)) }
        var src = given
        guard var v = src.value.value else { throw s.error("internal error: nothing to match", node) }
        if v.bridged.getType().isAddress(), s.isLoadable(v) {
            src = SgnMatched(value: try s.load(v, .guaranteed, isGuaranteed: true), how: .borrow)
            v = src.value.value!
        }
        let t = v.bridged.getType()
        if !t.isAddress() {
            let isOwned = src.value.hasCleanup
            var d = NsilInstSpec(.destructureTupleInst)
            d.operands = [isOwned ? try s.forward(src.value) : v]
            d.types = (0..<t.getNumTupleElements()).map { t.getTupleElementType($0) }
            let parts = Array(try s.add(d).results).map { SgnMatched(value: isOwned ? s.managed($0) : SgnValue($0), how: src.how) }
            return try inner(parts, rows, failure)
        }
        let isOwned = src.value.hasCleanup
        if isOwned { try s.forward(src.value.cleanup) }
        var parts: [SgnMatched] = [], kept: [SgnValue] = []
        for i in 0..<t.getNumTupleElements() {
            let a = try s.tupleElementAddr(v, i)
            if s.isLoadable(a) {
                if src.how == .takeAlways { parts.append(SgnMatched(value: s.managed(try s.load(a, take: true)), how: .takeAlways)) }
                else if src.how == .takeOnSuccess {
                    if isOwned, !s.isTrivial(a) { kept.append(SgnValue(a, s.push(.destroy(a)))) }
                    parts.append(SgnMatched(value: try s.load(a, .guaranteed, isGuaranteed: true), how: .borrow))
                } else { parts.append(SgnMatched(value: try s.load(a, .guaranteed, isGuaranteed: true), how: .borrow)) }
            } else { parts.append(SgnMatched(value: isOwned && !s.isTrivial(a) ? SgnValue(a, s.push(.destroy(a))) : SgnValue(a), how: src.how)) }
        }
        try inner(parts, rows, try undoing(src, parts.map(\.value) + kept, failure))
    }
    /// A failure after which the whole is there again, not its parts (ArgUnforwarder).
    private func undoing(_ whole: SgnMatched, _ parts: [SgnValue], _ failure: @escaping Failure) throws(SgnError) -> Failure {
        guard whole.how == .takeOnSuccess, whole.value.hasCleanup else { return failure }
        return { () throws(SgnError) in
            var saved = [(whole.value.cleanup, try self.s.state(whole.value.cleanup))]
            try self.s.set(whole.value.cleanup, .active)
            for p in parts where p.hasCleanup {
                saved.append((p.cleanup, try self.s.state(p.cleanup)))
                try self.s.set(p.cleanup, .dormant)
            }
            try failure()
            try self.restore(saved)
        }
    }

    private func cases(_ list: [(row: Int, pattern: Int32)], _ given: SgnMatched, _ inner: Inner, _ failure: @escaping Failure, _ isFinalRow: (Int, Int32) -> Bool) throws(SgnError) {
        struct Case { var index: Int; var rows: [(row: Int, patterns: [Int32])]; var block: BasicBlock; var isIrrefutable: Bool; var pattern: Int32 }
        var src = given
        guard var v = src.value.value else { throw s.error("internal error: nothing to match", node) }
        if v.bridged.getType().isAddress(), s.isLoadable(v) {
            src = SgnMatched(value: try s.load(v, .guaranteed, isGuaranteed: true), how: .borrow)
            v = src.value.value!
        }
        let t = v.bridged.getType()
        var out: [Case] = [], last = s.block!
        for (row, p) in list {
            let n = s.body[p]
            guard let i = n.kind == .somePattern ? s.someIndex : s.e.caseIndex(s.sema.decls[Int(n.decl)]) else { throw s.error("internal error: no such case", p) }
            let sub = n.first
            if let k = out.firstIndex(where: { $0.index == i }) {
                out[k].rows.append((row, [sub]))
                if isFinalRow(row, p) { out[k].isIrrefutable = true }
            } else {
                last = s.makeBlock(after: last)
                out.append(Case(index: i, rows: [(row, [sub])], block: last, isIrrefutable: isFinalRow(row, p), pattern: p))
            }
        }
        let other = out.count < s.caseCount(t) ? s.makeBlock(after: last) : nil
        if t.isAddress(), src.how == .takeOnSuccess, out.contains(where: { !$0.isIrrefutable }) { src = SgnMatched(value: SgnValue(v), how: .copyOnSuccess) }
        let isOwned = src.value.hasCleanup
        if !t.isAddress(), isOwned { try s.forward(src.value.cleanup) }
        try s.switchEnum(v, out.map { ($0.index, $0.block) }, other)
        for c in out {
            s.block = c.block
            let depth = s.cleanups.count, access = s.accesses.count
            var saved: [(SgnCleanupHandle, SgnCleanup.State)] = []
            var part: SgnMatched, fail = failure
            let hasPayload = t.nsilHasPayload(c.index, s.fb)
            if t.isAddress(), isOwned {
                saved.append((src.value.cleanup, try s.state(src.value.cleanup)))
                try s.set(src.value.cleanup, .persistentlyActive)
            }
            if !hasPayload {
                if t.isAddress(), isOwned { try s.forward(src.value.cleanup) }
                part = SgnMatched(value: SgnValue(s.undef(BridgedType(s.e.voidType))), how: .borrow)
            } else if !t.isAddress() {
                let a = s.forwardingArgument(c.block, t.getEnumCasePayload(c.index, s.fb), v.ownership)
                part = a.bridged.getOwnership() == .Owned ? SgnMatched(value: s.managed(a), how: .takeAlways) : SgnMatched(value: SgnValue(a), how: .borrow)
            } else {
                var how = src.how
                if c.isIrrefutable, how == .takeOnSuccess { how = .takeAlways }
                var from = v
                switch how {
                case .copyOnSuccess:
                    from = try s.temporary(t)
                    try s.copyAddr(v, from, take: false, initialize: true)
                    how = .takeAlways
                case .takeAlways, .takeOnSuccess: if isOwned { try s.forward(src.value.cleanup) }
                case .borrow: break
                }
                let a: Value
                if how == .borrow, s.isDestructive(t) {
                    // Taking it out in place would change the value that is only lent.
                    let scratch = try s.temporary(t)
                    a = try s.single(s.builder().createUncheckedBorrowEnumDataAddr(from.bridged, scratch.bridged, c.index))
                } else { a = try s.enumPayload(.uncheckedTakeEnumDataAddrInst, from, c.index) }
                if s.isLoadable(a) { part = how == .borrow ? SgnMatched(value: try s.load(a, .guaranteed, isGuaranteed: true), how: .borrow) : SgnMatched(value: s.managed(try s.load(a, take: true)), how: .takeAlways) }
                else { part = SgnMatched(value: how == .borrow || s.isTrivial(a) ? SgnValue(a) : SgnValue(a, s.push(.destroy(a))), how: how) }
            }
            fail = try undoing(src, [part.value], failure)
            if hasPayload, part.value.type.ast.node.kind == .box {
                let a = try s.projectBox(part.value.value!)
                part = s.isLoadable(a) ? SgnMatched(value: try s.load(a, .guaranteed, isGuaranteed: true), how: .borrow) : SgnMatched(value: SgnValue(a), how: .copyOnSuccess)
            }
            // Functions in it may be stored more abstractly (emitReabstractedSubobject).
            if hasPayload, let own = try payload(c.pattern), own != part.value.type.getObjectType() {
                part = SgnMatched(value: try s.converted(try s.plusOne(part.value), own), how: .takeAlways)
            }
            try inner([part], c.rows, fail)
            if s.block != nil { throw s.error("internal error: a case that goes on", node) }
            try s.endAccesses(to: access)
            try s.popCleanups(to: depth)
            try restore(saved)
        }
        if let other {
            s.block = other
            let rest = (0..<s.caseCount(t)).filter { i in !out.contains { $0.index == i } }
            if !t.isAddress(), rest.count > 1 || t.nsilHasPayload(rest[0], s.fb) {
                // What none of them is; the payload if only one is left.
                let t = rest.count == 1 ? t.getEnumCasePayload(rest[0], s.fb) : t
                let a = s.forwardingArgument(other, t, v.ownership)
                if a.bridged.getOwnership() == .Owned { s.push(.destroy(a)) }
            }
            try failure()
        }
    }

    /// What a case carries, as a value of its type is stored on its own.
    private func payload(_ p: Int32) throws(SgnError) -> BridgedType? {
        let n = s.body[p], t = s.type(p)
        if n.kind == .somePattern { return nil }
        guard n.decl >= 0, s.types.kind(t) == .nominal else { return nil }
        let d = s.sema.decls[Int(n.decl)]
        guard let own = s.e.payloadType(d), let owner = d.parent?.selfNominal else { return nil }
        let (params, args) = s.sema.contextSubstitution(of: owner, for: t)
        if args.isEmpty { return nil }
        let r = s.lowered(s.sema.substitute(own, params, args)).getObjectType()
        return s.leafTypes(r).contains { $0.ast.isLoweredFunction() || $0.ast.isOptional() || $0.ast.isMetatypeType() } ? r : nil
    }
    private func bools(_ list: [(row: Int, pattern: Int32)], _ given: SgnMatched, _ inner: Inner, _ failure: @escaping Failure) throws(SgnError) {
        var out: [(isTrue: Bool, rows: [(row: Int, patterns: [Int32])], block: BasicBlock, literal: Value)] = [], last = s.block!
        for (row, p) in list {
            let isTrue = s.body[p].value == 1
            if let k = out.firstIndex(where: { $0.isTrue == isTrue }) { out[k].rows.append((row, [-1])) } else {
                last = s.makeBlock(after: last)
                out.append((isTrue, [(row, [-1])], last, try s.integerLiteral(s.ast.builtinInteger(width: 1), isTrue ? 1 : 0)))
            }
        }
        let other = out.count < 2 ? s.makeBlock(after: last) : nil
        var i = NsilInstSpec(.switchValueInst)
        i.operands = [try s.structExtract(given.value.value!, 0)] + out.map(\.literal)
        i.successors = out.map(\.block) + (other.map { [$0] } ?? [])
        if other != nil { i.flags = 1 << UInt32(NsilBit.hasDefault) }
        try s.add(i)
        s.block = nil
        for c in out {
            s.block = c.block
            // What was borrowed for this case alone isn't there in the others.
            let depth = s.cleanups.count
            try inner([SgnMatched(value: SgnValue(s.undef(BridgedType(s.e.voidType))), how: .borrow)], c.rows, failure)
            if s.block == nil { try s.popCleanups(to: depth) }
        }
        if let other {
            s.block = other
            try failure()
        }
    }
}

extension SgnFunction {
    func emitSwitch(_ id: Int32) throws(SgnError) {
        let children = body.children(id), t = type(children[0])
        if t == types.never || children.count == 1 {
            try ignored(children[0])
            if block != nil { try unreachable() }
            return
        }
        let m = SgnMatch(self, id) { (c) throws(SgnError) in try self.caseBody(c.clause, id) }
        let rows = try m.rows(Array(children.dropFirst()))
        let next = makeBlock(), depth = cleanups.count, access = accesses.count
        if isMoveOnly(t) { return try emitNoncopyableSwitch(id, m, rows, next) }
        var v = try single(try emit(children[0], .guaranteed))
        if let x = v.value, isWrapped(x) { v = SgnValue(try unwrapped(x), v.cleanup, isLValue: v.isLValue) }
        var subject: SgnMatched
        if isPlusOne(v) {
            var x = v
            if x.isAddress, isLoadable(x.type) { x = managed(try load(try forward(x), take: true)) }
            subject = SgnMatched(value: x, how: .takeAlways)
        } else if v.isAddress, isLoadable(v.type) { subject = SgnMatched(value: try load(v.value!, .guaranteed, isGuaranteed: true), how: .borrow) }
        else if !v.isAddress { subject = SgnMatched(value: v, how: .borrow) }
        else { subject = SgnMatched(value: try plusOne(v), how: .takeAlways) }
        subject.value.isLValue = false
        jumps.append((node: id, breakDest: SgnJumpDest(block: next, depth: depth), continueDest: nil))
        matches.append(m)
        // The type is taken before the value is matched, and goes if nothing can fail.
        let mt = types.metatype(t), kind = try simple(.valueMetatypeInst, [subject.value.value!], general(mt))
        var isUsed = false
        let failure: SgnMatch.Failure = { () throws(SgnError) in
            isUsed = true
            _ = try self.callLibrary("_diagnoseUnexpectedEnumCase", [t], [SgnValue(kind)], [mt], self.types.never)
            if self.block != nil { try self.unreachable() }
        }
        try m.dispatch(rows, [subject], failure)
        if !isUsed, let i = kind.definingInstruction { module.eraseInst(SwiftObject(i)) }
        try endAccesses(to: access)
        try popCleanups(to: depth)
        try m.emitShared()
        matches.removeLast()
        jumps.removeLast()
        block = nil
        if hasPredecessors(next) { block = next } else { erase(next) }
    }
    /// A noncopyable value is lent while the cases are tried. If the switch only borrows it, the
    /// bodies are inside of the borrow; if not, each takes the value apart after it.
    private func emitNoncopyableSwitch(_ id: Int32, _ m: SgnMatch, _ rows: [SgnRow], _ next: BasicBlock) throws(SgnError) {
        let subject = body.child(id, 0), depth = cleanups.count, access = accesses.count
        let isLent = isBorrowable(subject) && !rows.contains { bindsNoncopyableVar($0.columns[0]) }
        if let c = m.cases.first(where: { $0.shared != nil }) { throw unsupported("several patterns for one case of a noncopyable value", c.clause) }
        var value: SgnValue
        if isLent {
            if isBorrowedPlace(subject) {
                let place = stripped(subject)
                value = try borrowedValue(try lvalue(place, isLoadable(lowered(type(subject))) ? .borrowedObject : .borrowedAddress))
            } else { value = try single(try emit(subject, .guaranteed)) }
            if value.isAddress {
                value = SgnValue(try lent(value.value!))
                if isLoadable(value.type) {
                    let b = try isTrivial(value.type) ? load(value.value!) : loadBorrow(value.value!)
                    if !isTrivial(value.type) { self.access(.endBorrow(b)) }
                    value = SgnValue(b)
                }
            } else {
                let b = try fixedBorrow(value.value!)
                self.access(.endBorrow(b))
                value = SgnValue(b)
            }
        } else {
            value = try evaluation { () throws(SgnError) in try self.plusOne(try self.single(try self.emit(subject, .none))) }
            if value.isAddress, isLoadable(value.type) { value = managed(try load(try forward(value), take: true)) }
            m.consumed = value
            m.lent = cleanups.count
            if value.isAddress { value = SgnValue(try lent(value.value!)) } else {
                let b = try fixedBorrow(value.value!)
                push(.endBorrow(b))
                value = SgnValue(b)
            }
        }
        value.isLValue = false
        let inside = cleanups.count, insideAccess = accesses.count
        jumps.append((node: id, breakDest: SgnJumpDest(block: next, depth: isLent ? inside : depth), continueDest: nil))
        matches.append(m)
        let failure: SgnMatch.Failure = { () throws(SgnError) in try self.unconditionalFail("unexpected enum case") }
        try m.dispatch(rows, [SgnMatched(value: value, how: .borrow)], failure)
        try m.emitConsuming()
        matches.removeLast()
        jumps.removeLast()
        try endAccesses(to: isLent ? insideAccess : access)
        try popCleanups(to: isLent ? inside : depth)
        block = hasPredecessors(next) ? next : nil
        if block == nil { erase(next) }
        try endAccesses(to: access)
        try popCleanups(to: depth)
    }
    /// createOpaqueBorrowBeginAccess: the move checker leaves what is inside alone.
    func lent(_ v: Value) throws(SgnError) -> Value {
        let a = try beginAccess(v, 1, 1, noNestedConflict: true)
        push(.endAccess(a))
        return a
    }
    private func fixedBorrow(_ v: Value) throws(SgnError) -> Value {
        let b = try beginBorrow(v)
        b.definingInstruction?.flags[NsilBit.isFixed] = true
        return b
    }
    /// isBorrowableSubject
    private func isBorrowable(_ id: Int32) -> Bool {
        var at = id
        while true {
            let k = body[at].kind
            guard k == .load || k == .forceValue || stripped(at) != at else { break }
            at = k == .load || k == .forceValue ? body.child(at, 0) : stripped(at)
        }
        let n = body[at]
        switch n.kind {
        case .borrow: return true
        case .declRef, .memberRef, .subscriptRef:
            let d = sema.decls[Int(n.decl)]
            guard d.kind == .variable || d.kind == .subscript else { return false }
            if n.kind == .declRef, variables[d.id] != nil, !isThroughAccessor(d, .borrowedObject) { return true }
            switch strategy(d, isDirect: n.flags.contains(.direct), .borrowedObject) {
            case .storage: return true
            case .accessor(let k, _): return k != .get
            case .materialize: return false
            }
        default: return false
        }
    }
    /// Pattern::getOwnership: a `var` of a noncopyable type takes the value.
    private func bindsNoncopyableVar(_ pattern: Int32) -> Bool {
        var work = [pattern]
        while let p = work.popLast() {
            if p < 0 { continue }
            let n = body[p]
            if n.kind == .namedPattern { if !sema.decls[Int(n.decl)].modifiers.contains(.let), isMoveOnly(type(p)) { return true } }
            else if n.kind != .exprPattern { work += body.children(p) }
        }
        return false
    }
    func unconditionalFail(_ message: String) throws(SgnError) {
        var s = NsilInstSpec(.condFailInst)
        s.operands = [try integerLiteral(ast.builtinInteger(width: 1), 1)]
        s.text = ast.string(message)
        try add(s)
        try unreachable()
    }
    private func caseBody(_ clause: Int32, _ id: Int32) throws(SgnError) {
        try emitStatement(body.children(clause).last!)
        if block != nil, let j = jumps.last(where: { $0.node == id }) { try branchThroughCleanups(j.breakDest) }
    }
    func emitFallthrough(_ id: Int32) throws(SgnError) {
        guard let m = matches.last else { throw error("internal error: fallthrough outside of a switch", id) }
        // To the case after the one that it is in.
        let at = body[id].start
        guard let k = m.cases.lastIndex(where: { body[$0.clause].start <= at }), k + 1 < m.cases.count, let b = m.cases[k + 1].shared else { throw error("internal error: fallthrough to nowhere", id) }
        try branchThroughCleanups(SgnJumpDest(block: b, depth: m.depth), try m.arguments(m.cases[k + 1], from: m.cases[k].variables))
    }

    /// emitCatchDispatch
    func emitCatch(_ id: Int32, _ clauses: [Int32], _ exn: SgnValue, _ after: SgnJumpDest) throws(SgnError) {
        let m = SgnMatch(self, id) { (c) throws(SgnError) in
            try self.emitStatement(self.body.children(c.clause).last!)
            if self.block != nil { try self.branchThroughCleanups(after) }
        }
        let rows = try m.rows(clauses)
        let failed = throwDest == nil ? nil : SgnJumpDest(block: makeBlock(), depth: cleanups.count)
        let depth = cleanups.count, access = accesses.count
        let isAddress = exn.isAddress
        let subject = SgnMatched(value: isAddress ? SgnValue(exn.value!) : try scopeBorrowed(exn), how: isAddress ? .copyOnSuccess : .borrow)
        let failure: SgnMatch.Failure = { () throws(SgnError) in
            guard let failed else { return try self.unreachable() }
            try self.branchThroughCleanups(failed)
        }
        matches.append(m)
        try m.dispatch(rows, [subject], failure)
        try endAccesses(to: access)
        try popCleanups(to: depth)
        try m.emitShared()
        matches.removeLast()
        block = nil
        if let failed {
            if hasPredecessors(failed.block) {
                block = failed.block
                try scope { () throws(SgnError) in
                    // Thrown on, not again.
                    let isAddress = exn.isAddress
                    try self.rethrow(try self.forward(exn), isAddress: isAddress)
                }
            } else { erase(failed.block) }
        }
    }
}
