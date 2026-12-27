// Closures and what they take with them; one function type as another.
// SELF_HOST_ROADMAP.md SH9.
//
// After Swift's lib/SILGen/SILGenFunction.cpp (emitCaptures, emitClosureValue),
// SILGenPoly.cpp and lib/SIL/IR/TypeLowering.cpp's getDeclCaptureKind (Apache License 2.0
// with Runtime Library Exception; swift.org).

extension SwlTypes {
    func sgnEscaping(_ t: SwlType) -> SwlType {
        guard kind(t) == .function else { return t }
        var flags = SwlFunctionFlags(rawValue: payload(t))
        if !flags.insert(.escaping).inserted { return t }
        return function(functionParams(t), typeOperand(t, 0), throwing: typeOperand(t, 1), flags)
    }
    /// The Swift type of a closure that becomes a C function: such a one always escapes.
    func sgnForSwift(_ t: SwlType) -> SwlType {
        guard kind(t) == .function else { return t }
        var flags = SwlFunctionFlags(rawValue: payload(t))
        guard flags.contains(.conventionC) else { return t }
        flags.insert(.escaping); flags.remove(.conventionC)
        return function(functionParams(t), typeOperand(t, 0), throwing: typeOperand(t, 1), flags)
    }
}

extension SgnFunction {
    // MARK: What a closure uses

    /// What a local function captures, in the order of its first uses; what the local
    /// functions that it calls capture comes where they are named.
    private func uses(of b: SwlBody) -> [SwlDecl] {
        let own = throughAccessors(b.captures)
        return ordered(own + localsOfMain(in: b.root, except: own, of: b), b.root, of: b)
    }
    /// The accessors of a local variable that has some: they capture like local functions.
    private func localAccessors(_ d: SwlDecl) -> [SwlDecl] { d.kind == .variable && d.isLocal && !d.isInTypeContext ? d.accessors : [] }
    private func isComputed(_ d: SwlDecl) -> Bool { !localAccessors(d).isEmpty && sema.storage(of: d).read != .stored }
    /// The body of a local function or accessor, also of one that hasn't been declared yet.
    private func inner(_ d: SwlDecl, _ b: SwlBody) -> SwlBody? { b.nested.first { $0.owner === d && $0.parameter < 0 } ?? body.nested.first { $0.owner === d && $0.parameter < 0 } ?? e.localBodies[d.id] }
    /// A computed variable can't be captured itself: what its accessors capture is.
    private func throughAccessors(_ list: [SwlDecl]) -> [SwlDecl] {
        if !list.contains(where: { !localAccessors($0).isEmpty || e.isLocalLazy($0) }) { return list }
        var out: [SwlDecl] = [], seen: Set<Int32> = [], work = Array(list.reversed())
        while let d = work.popLast() {
            guard seen.insert(d.id).inserted else { continue }
            if !isComputed(d) { out.append(d) }
            if e.isLocalLazy(d), let b = e.localBodies[e.accessor(d, .get).id] { work += b.captures.reversed() }
            for a in localAccessors(d).reversed() { if let b = inner(a, body) { work += b.captures.reversed() } }
        }
        return out
    }
    /// `captures` of what is at `root` in that order.
    private func ordered(_ captures: [SwlDecl], _ root: Int32, of b: SwlBody? = nil) -> [SwlDecl] {
        if captures.count < 2 { return captures }
        var out: [SwlDecl] = [], seen: Set<Int32> = [], entered: Set<Int32> = []
        let b = b ?? body, given = Set(captures.map(\.id))
        func nested(_ d: SwlDecl) -> SwlBody? { inner(d, b) }
        // One list of what is left, not a call for each function: local functions can call
        // each other in a long row.
        var work = [(body: b, node: root, isInner: false, function: Int32(-1))]
        func enter(_ d: SwlDecl) { if !entered.contains(d.id), let inner = nested(d) { work.append((inner, inner.root, true, d.id)) } }
        while let (b, id, isInner, function) = work.popLast() {
            guard id >= 0, function < 0 || entered.insert(function).inserted else { continue }
            let n = b[id]
            for c in b.children(id).reversed() { work.append((b, c, isInner, -1)) }
            // What `root` itself holds is evaluated outside, and `[self]` counts where it is used.
            if n.kind == .closure || n.kind == .autoclosure && n.value >= 0, isInner || id != root { for c in b.closures[Int(n.value)].captureList.reversed() { work.append((b, c.value, isInner, -1)) } }
            // The functions' own come before the rest: they are last in the list.
            switch n.kind {
            case .superRef: if let d = b.selfDecl, given.contains(d.id), seen.insert(d.id).inserted { out.append(d) }
            case .declRef where n.decl >= 0:
                let d = sema.decls[Int(n.decl)]
                if given.contains(d.id), seen.insert(d.id).inserted { out.append(d) }
                for a in (localAccessors(d) + (e.isLocalLazy(d) ? [e.accessor(d, .get)] : [])).reversed() { enter(a) }
                if d.kind == .function, d.isLocal { enter(d) }
            case .localDecl where n.decl >= 0:
                // What it captures counts where it is declared.
                let d = sema.decls[Int(n.decl)]
                if d.kind == .function { enter(d) }
            default: break
            }
        }
        // What only the checker knows of.
        for d in captures where seen.insert(d.id).inserted { out.append(d) }
        return out
    }

    /// Variables of the functions around `root` that it uses, in the order in which
    /// they first appear.
    private func used(in root: Int32) -> [SwlDecl] {
        var own: Set<Int32> = [], out: [SwlDecl] = [], seen: Set<Int32> = [], work = [root]
        func add(_ d: SwlDecl) {
            if own.contains(d.id) || variables[d.id] == nil || !seen.insert(d.id).inserted { return }
            out.append(d)
        }
        // What a capture list evaluates comes before what the closure uses.
        func addUses(of closure: Int32) { for d in ordered(throughAccessors(body.closures[Int(body[closure].value)].captures), closure) { add(d) } }
        while let id = work.popLast() {
            if id < -1 { addUses(of: -2 - id); continue }
            let n = body[id]
            switch n.kind {
            case .superRef: if let d = body.selfDecl { add(d) }
            case .declRef:
                if n.decl >= 0 {
                    let d = sema.decls[Int(n.decl)]
                    if d.kind == .variable {
                        add(d)
                        for a in localAccessors(d) { for x in captures(ofFunction: a) { add(x.decl) } }
                        if e.isLocalLazy(d) { for x in captures(ofFunction: e.accessor(d, .get)) { add(x.decl) } }
                    } else if d.kind == .function { for x in captures(ofFunction: d) { add(x.decl) } }
                }
            case .namedPattern: own.insert(n.decl)
            case .tap: own.insert(n.decl)
            case .closure:
                let list = body.closures[Int(n.value)].captureList
                if list.isEmpty { addUses(of: id); continue }
                work.append(-2 - id)
                work += list.reversed().map(\.value)
                continue
            case .autoclosure where n.value >= 0 && id != root:
                for c in body.closures[Int(n.value)].captureList { own.insert(c.decl.id); work.append(c.value) }
            default: break
            }
            work += body.children(id).reversed()
        }
        return out.filter { !own.contains($0.id) }
    }

    /// The variables that something inside keeps for longer than a call: they need their
    /// boxes, also in a closure around it that doesn't escape itself.
    private func escaping(in root: Int32) -> Set<Int32> {
        var out: Set<Int32> = [], work: [(id: Int32, keeps: Bool)] = [(root, false)]
        while let (id, keeps) = work.popLast() {
            let n = body[id]
            var keeps = keeps
            switch n.kind {
            case .declRef where n.decl >= 0:
                let d = sema.decls[Int(n.decl)]
                if keeps, d.kind == .variable { out.insert(d.id) }
                if d.kind == .function { for x in captures(ofFunction: d) { out.insert(x.decl.id) } }
                for a in localAccessors(d) { for x in captures(ofFunction: a) { out.insert(x.decl.id) } }
                // Those that nobody wrote take the storage's box.
                if e.hasLocalAccessors(d) { for x in captures(ofFunction: e.accessor(d, e.isLocalLazy(d) ? .get : .set)) { out.insert(x.decl.id) } }
            case .closure, .autoclosure:
                // The values of its capture list are made where it is.
                if id != root, n.value >= 0 { for c in body.closures[Int(n.value)].captureList { work.append((c.value, keeps)) } }
                if id != root, types.kind(n.type) == .function, SwlFunctionFlags(rawValue: types.payload(n.type)).contains(.escaping) { keeps = true }
            default: break
            }
            for c in body.children(id) { work.append((c, keeps)) }
        }
        return out
    }

    /// `Self` of a class, which comes as the last capture if something in there has it in its type,
    /// or a local function or variable that is used there: their own captures may not be known yet.
    private func dynamicSelf(_ b: SwlBody, _ root: Int32) -> [SgnCapture] {
        guard let nominal = owner.selfNominalAround, nominal.kind == .class else { return [] }
        var bodies = [(b, root)], seen: Set<Int32> = []
        while let (b, root) = bodies.popLast() {
            var work = [root]
            while let id = work.popLast() {
                guard id >= 0 else { continue }
                let n = b[id]
                if !n.type.isNone, types.flags(n.type).contains(.hasDynamicSelf) { return [SgnCapture(decl: nominal, kind: .selfMetatype)] }
                if n.kind == .declRef, n.decl >= 0 {
                    let d = sema.decls[Int(n.decl)]
                    for x in [n.decl] + (d.kind == .variable && d.isLocal ? d.accessors.map { $0.id } : []) {
                        if let inner = e.localBodies[x], seen.insert(x).inserted { bodies.append((inner, inner.root)) }
                    }
                }
                work += b.children(id)
                if n.kind == .closure || n.kind == .autoclosure && n.value >= 0 { for c in b.closures[Int(n.value)].captureList { work.append(c.value) } }
            }
        }
        return []
    }

    /// getDeclCaptureKind
    func capture(_ d: SwlDecl, isNoEscape: Bool) -> SgnCapture {
        // An initialiser's `self` is a place that it fills.
        let isMade = d.id == selfDecl?.id && d.parent?.kind == .initializer && d.parent?.parent?.selfNominal?.kind != .class
        if isMade || isInOut(d) || d.selfFlags.contains(.inout) || variables[d.id].map({ $0.box == nil && $0.enforcement >= 0 && $0.value.bridged.getType().isAddress() && isMutableCapture(d) }) == true {
            return SgnCapture(decl: d, kind: .address)
        }
        let t = lowered(e.captureType(SgnCapture(decl: d, kind: .constant)))
        if !isMutableCapture(d) || d.modifiers.contains(.unowned) && variables[d.id]?.box != nil && e.isCaptureListItem(d) {
            if !isLoadable(t) { return SgnCapture(decl: d, kind: .immutable) }
            if t.isMoveOnly(), !isNoEscape { return SgnCapture(decl: d, kind: .immutableBox) }
            return SgnCapture(decl: d, kind: .constant)
        }
        if d.modifiers.contains(.weak) { return SgnCapture(decl: d, kind: .box) }
        return SgnCapture(decl: d, kind: isNoEscape ? .address : .box)
    }

    // MARK: The function of a closure

    private func entity(_ node: Int32, _ s: SgnClosureEntity) -> SgnConstant {
        e.closures.append(s)
        let k = SgnConstant(kind: .closure, decl: Int32(e.closures.count - 1))
        closureIndices[ObjectIdentifier(body), default: [:]][node] = k
        return k
    }

    /// `expected`: what it should be as a value, which decides how its parameters come.
    func closure(_ node: Int32, _ expected: BridgedType) throws(SgnError) -> SgnConstant {
        if let k = closureIndices[ObjectIdentifier(body)]?[node] { return k }
        guard let name = bodyNames.closures[node] else { throw error("internal error: a closure without a number", node) }
        let n = body[node], isForC = expected.ast.node.function?.representation == .CFunctionPointer
        var t = type(node)
        guard types.kind(t) == .function else { throw error("internal error: a closure that isn't a function", node) }
        if isForC {
            t = types.sgnForSwift(t)
        }
        let isNoEscape = !SwlFunctionFlags(rawValue: types.payload(t)).contains(.escaping)
        var s = SgnClosureEntity(name: names.mangle(owner) { $0.closure(name) }, body: body, node: node, context: .closure(name), type: t, owner: owner)
        // One with parameters stands for a function.
        s.isAuto = n.kind == .autoclosure && n.value < 0
        if !s.isAuto, n.kind == .autoclosure, let first = body.closures[Int(n.value)].captureList.first { s.isTransparent = types.text(first.decl.name) == "$kp$" }
        s.isNoEscape = isNoEscape
        s.names = bodyNames
        var used: [SwlDecl]
        if n.kind == .closure {
            let c = body.closures[Int(n.value)]
            s.params = c.params
            s.paramFlags = c.paramFlags
            // What the capture list makes is a variable of this function.
            for x in c.captureList where !captureLists.contains(x.decl.id) { try emitCaptureList(x.decl, x.value) }
            let own = throughAccessors(c.captures)
            used = ordered(own + localsOfMain(in: node, except: own), node)
        } else {
            if n.value >= 0 {
                let c = body.closures[Int(n.value)]
                s.params = c.params
                for x in c.captureList where !captureLists.contains(x.decl.id) { try emitCaptureList(x.decl, x.value) }
            }
            used = self.used(in: node)
        }
        used = used.filter { !e.isGlobal($0) }
        let escaping = isNoEscape ? self.escaping(in: node) : []
        s.captures = used.map { capture($0, isNoEscape: isNoEscape && !escaping.contains($0.id)) } + dynamicSelf(body, node)
        s.lowered = isForC ? lowered(t).ast : expected.ast
        return entity(node, s)
    }
    /// What `guard let` makes in the main file is a variable of its function, which the
    /// checker doesn't say.
    private func localsOfMain(in root: Int32, except known: [SwlDecl], of given: SwlBody? = nil) -> [SwlDecl] {
        guard isTopLevel || !e.localsOfMain.isEmpty else { return [] }
        let body = given ?? self.body
        var out: [SwlDecl] = [], seen = Set(known.map(\.id)), work = [root]
        while let id = work.popLast() {
            let n = body[id]
            if n.kind == .declRef, n.decl >= 0, e.localsOfMain.contains(n.decl) || isTopLevel && given == nil && variables[n.decl] != nil, let d = Optional(sema.decls[Int(n.decl)]), d.kind == .variable, !e.isGlobal(d), seen.insert(d.id).inserted { out.append(d) }
            if n.kind == .declRef, n.decl >= 0, let list = e.usesOfMain[n.decl] ?? e.localUses[n.decl]?.filter({ e.localsOfMain.contains($0.id) }) { for d in list where seen.insert(d.id).inserted { out.append(d) } }
            work += body.children(id)
        }
        return out
    }
    /// Finds the functions of the main file that use its `guard let`s, also by way of
    /// another function: they capture them like local ones.
    func findUsesOfMain(_ parts: [(body: SwlBody, node: Int32)]) {
        var own: Set<Int32> = []
        for (b, node) in parts where b[node].kind == .guardStmt {
            var work = Array(b.children(node).prefix(Int(b[node].value)))
            while let id = work.popLast() {
                if id < 0 { continue }
                if b[id].kind == .namedPattern, b[id].decl >= 0 { own.insert(b[id].decl) }
                if b[id].kind != .closure { work += b.children(id) }
            }
        }
        e.localsOfMain = own
        if own.isEmpty { return }
        // What each names, in the order of the source.
        var named: [(d: SwlDecl, uses: [SwlDecl])] = []
        for d in e.mainModule.members where d.kind == .function && d.file == e.mainFile {
            guard let b = sema.checkBody(of: d) else { continue }
            var uses: [SwlDecl] = [], seen: Set<Int32> = [], work = [(b, b.root)]
            while let (b, id) = work.popLast() {
                if id < 0 { continue }
                let n = b[id]
                if n.kind == .declRef, n.decl >= 0, let x = Optional(sema.decls[Int(n.decl)]), own.contains(x.id) || x.kind == .function && !x.isLocal, seen.insert(x.id).inserted { uses.append(x) }
                if n.kind == .localDecl, let inner = b.nested.first(where: { $0.owner.id == n.decl && $0.parameter < 0 }) { work.append((inner, inner.root)) }
                for c in b.children(id).reversed() { work.append((b, c)) }
            }
            named.append((d, uses))
        }
        var isChanged = true
        while isChanged {
            isChanged = false
            for (d, uses) in named {
                var all: [SwlDecl] = [], seen: Set<Int32> = []
                for x in uses { for v in x.kind == .variable ? [x] : e.usesOfMain[x.id] ?? [] where seen.insert(v.id).inserted { all.append(v) } }
                if all.count != e.usesOfMain[d.id]?.count ?? 0 { e.usesOfMain[d.id] = all; isChanged = true }
            }
        }
    }
    private var names: SgnNames { e.names }

    private func emitCaptureList(_ d: SwlDecl, _ value: Int32) throws(SgnError) {
        captureLists.insert(d.id)
        e.captureListItems.insert(d.id)
        let isStorage = d.modifiers.contains(.weak) || d.modifiers.contains(.unowned) || d.modifiers.contains(.unmanaged)
        if isStorage {
            let i = try SgnBoxInit(self, d, nil, isDescribed: false, isFromVarDecl: false)
            return try scope { () throws(SgnError) in try self.emit(value, into: i) }
        }
        let i = try SgnLetInit(self, d, isUninitialized: false, hasDebugValue: false)
        try scope { () throws(SgnError) in try self.emit(value, into: i) }
    }

    /// The function of a `defer`.
    func deferred(_ node: Int32) throws(SgnError) -> SgnConstant {
        if let k = closureIndices[ObjectIdentifier(body)]?[node] { return k }
        guard case .deferred(let i, let context)? = bodyNames.defers[node] else { throw error("internal error: a `defer` without a number", node) }
        var s = SgnClosureEntity(name: names.mangle(owner) { $0.deferred(i, context) }, body: body, node: node, context: .deferred(i, context),
                                 type: types.function([], .void, throwing: types.never, []), owner: owner)
        s.isDefer = true
        s.isNoEscape = true
        s.names = bodyNames
        let escaping = self.escaping(in: node)
        s.captures = used(in: node).filter { variables[$0.id] != nil && !e.isGlobal($0) }.map { capture($0, isNoEscape: !escaping.contains($0.id)) } + dynamicSelf(body, node)
        return entity(node, s)
    }

    /// A local function that has been declared.
    func localFunction(_ d: SwlDecl) throws(SgnError) -> SgnConstant? {
        guard e.localBodies[d.id] != nil else { return nil }
        resolveCaptures(of: d)
        return e.constant(.function, d)
    }
    /// Makes the functions inside a body known, with what they capture.
    /// `root`: only those in this statement.
    func declareLocalFunctions(for root: Int32 = -1) {
        func isInside(_ d: SwlDecl) -> Bool { root < 0 || d.offset >= body[root].start && d.offset < body[root].end }
        var new: [SwlBody] = []
        for b in body.nested where b.parameter < 0 && e.localBodies[b.owner.id] == nil && isInside(b.owner) {
            e.localBodies[b.owner.id] = b
            new.append(b)
        }
        for n in body.nodes where n.kind == .localDecl && n.decl >= 0 {
            let d = sema.decls[Int(n.decl)]
            if e.hasLocalAccessors(d), isInside(d) { declareAccessors(of: d) }
        }
        // The kinds follow when the variables are there.
        for b in new {
            // An observer uses the variable's storage.
            if b.owner.kind == .accessor, let d = b.owner.storage, e.hasLocalAccessors(d), !b.captures.contains(where: { $0 === d }), b.nodes.contains(where: { $0.kind == .declRef && $0.decl == d.id }) { b.captures.append(d) }
            e.localUses[b.owner.id] = uses(of: b)
        }
        for n in body.nodes where n.kind == .localDecl && n.decl >= 0 {
            let d = sema.decls[Int(n.decl)]
            if d.kind.isNominal || d.kind == .extension, !e.localTypes.contains(where: { $0 === d }) { e.localTypes.append(d) }
        }
    }
    /// The accessors that nobody wrote are local functions like others. The first thing that
    /// they use is the variable's storage.
    private func declareAccessors(of d: SwlDecl) {
        let isLazy = d.modifiers.contains(.lazy)
        for kind in isLazy ? [SwlAccessorKind.get, .set] : [.set] {
            let a = e.accessor(d, kind)
            if e.localBodies[a.id] != nil { continue }
            // The getter goes on with the tree of the value.
            let value = kind == .get ? inner(d, body) : nil
            if kind == .get, value == nil { continue }
            var list = [d] + (value?.captures ?? [])
            for o in d.accessors { if let b = inner(o, body) { list += b.captures } }
            guard let b = try? e.accessorBody(a, first: value) else { continue }
            var seen: Set<Int32> = []
            b.captures = list.filter { seen.insert($0.id).inserted }
            e.localBodies[a.id] = b
            e.localUses[a.id] = [d] + throughAccessors(b.captures.filter { $0.id != d.id }).filter { $0.id != d.id }
        }
    }
    /// The declaration of a variable with such accessors, as a statement.
    func emitLocalStorage(_ d: SwlDecl) throws(SgnError) {
        if e.isLocalLazy(d) {
            // Its value is made by the getter.
            let i = try SgnBoxInit(self, d, nil)
            let t = i.to.bridged.getType().getObjectType()
            if isLoadable(t) { try store(try none(t), i.to) } else { try injectEnum(i.to, noneIndex) }
            // It is there even if nobody asks for it.
            declared.append(e.accessor(d, .get))
            return try i.finish(self)
        }
        guard let own = body.nested.first(where: { $0.owner === d && $0.parameter < 0 }) else {
            return try initialization(d, isLet: false, isUninitialized: true).finish(self)
        }
        let outer = (body, bodyNames)
        (body, bodyNames) = (own, bodyNames.values[d.id] ?? SgnBodyNames())
        defer { (body, bodyNames) = outer }
        try emitBinding(own.root)
    }
    private func captures(ofFunction d: SwlDecl) -> [SgnCapture] {
        resolveCaptures(of: d)
        return (d.isLocal ? e.localCaptures[d.id] : e.capturesOfMain[d.id]) ?? []
    }
    func resolveCaptures(of d: SwlDecl) {
        if let list = e.usesOfMain[d.id], isTopLevel, e.capturesOfMain[d.id] == nil { e.capturesOfMain[d.id] = list.map { capture($0, isNoEscape: false) } }
        guard e.localCaptures[d.id] == nil, let list = e.localUses[d.id] else { return }
        e.localCaptures[d.id] = list.filter { !e.isGlobal($0) }.map { capture($0, isNoEscape: false) } + (e.localBodies[d.id].map { dynamicSelf($0, $0.root) } ?? [])
    }

    // MARK: Capturing

    /// The arguments for captures. `isImmediate`: for a call, not for a function value.
    func captured(_ list: [SgnCapture], isImmediate: Bool) throws(SgnError) -> [SgnValue] {
        var out: [SgnValue] = [], escaping: [Value] = []
        for c in list {
            if c.kind == .selfMetatype { out.append(SgnValue(try metatype(BridgedType(ast.metatype(of: formal(e.captureType(c)), .Thick))))); continue }
            guard let at = variables[c.decl.id] else { throw error("'\(types.text(c.decl.name))' is captured before it is declared") }
            var v = at.value
            if isWrapped(v), v.bridged.getType().isAddress(), c.kind != .box, c.kind != .immutableBox, c.kind != .constant { v = try unwrapped(v) }
            let t = v.bridged.getType()
            switch c.kind {
            case .constant:
                let own = lowered(e.captureType(c))
                if !t.isAddress() {
                    if t.ast.node.kind.isReference || isImmediate { out.append(try lent(v, isImmediate && !t.ast.node.kind.isReference)) } else { out.append(managed(try copy(v))) }
                    continue
                }
                if own.ast.node.kind.isReference {
                    if own.ast.node.kind == .unmanagedStorage {
                        let strong = managed(try simple(.strongCopyUnmanagedValueInst, [try load(v)], lowered(sema.valueType(of: c.decl))))
                        let u = try simple(.refToUnmanagedInst, [strong.value!], own)
                        try destroy(try forward(strong))
                        out.append(SgnValue(u))
                        continue
                    }
                    let b = try loadBorrow(v)
                    let strong = managed(try simple(.strongCopyUnownedValueInst, [b], lowered(sema.valueType(of: c.decl))))
                    try ends(.endBorrowInst, [b])
                    let u = try copy(try simple(.refToUnownedInst, [strong.value!], own))
                    try destroy(try forward(strong))
                    out.append(managed(u))
                    continue
                }
                out.append(managed(try load(t.isMoveOnly() ? try markUnresolved(v, 2) : v)))
            case .consuming: out.append(managed(try load(t.isMoveOnly() ? try markUnresolved(v, 1) : v, take: true)))
            case .immutable:
                if isImmediate { out.append(SgnValue(v)); continue }
                let a = try temporary(t)
                try copyAddr(v, a, take: false, initialize: true)
                out.append(SgnValue(a))
            case .address: out.append(SgnValue(v, isLValue: true))
            case .box, .immutableBox:
                guard let box = at.box else { throw unsupported("capturing a variable without a box") }
                var given = isImmediate ? try lent(box, true) : managed(try copy(box))
                if isWrapped(v) {
                    // The same box of the type itself.
                    let own = BridgedType(environment(e.box(v.bridged.getType().ast.node.children[0], sig)))
                    var s = NsilInstSpec(.moveOnlyWrapperToCopyableBoxInst)
                    s.operands = [given.value!]; s.types = [own]
                    let x = try value(s)
                    if given.hasCleanup, !isImmediate { try forward(given.cleanup); given = managed(x) } else { given = SgnValue(x, given.cleanup) }
                }
                out.append(given)
                escaping.append(v)
            case .selfMetatype: break
            }
        }
        if !escaping.isEmpty { try ends(.markFunctionEscapeInst, escaping) }
        return out
    }
    private func lent(_ v: Value, _ isImmediate: Bool) throws(SgnError) -> SgnValue {
        if !isImmediate { return managed(try copy(v)) }
        guard v.bridged.getOwnership() == .Owned, !isTrivial(v) else { return SgnValue(v) }
        let b = try beginBorrow(v)
        push(.endBorrow(b))
        return SgnValue(b)
    }

    /// emitClosureValue
    func closureValue(_ c: SgnConstant, _ subs: [SwlType], _ t: SwlType, _ want: BridgedType?) throws(SgnError) -> SgnValue {
        let expected = want ?? lowered(t)
        if expected.ast.node.function?.representation == .CFunctionPointer {
            var k = c
            k.isForeign = true
            guard e.info(c).shape.captures.isEmpty else { throw error("internal error: a C function that captures") }
            return SgnValue(try functionRef(e.function(k)))
        }
        var c = c
        if c.isForeign { c.isForeign = false; c.isNative = true }
        // Its captures decide its type.
        let g = e.function(c), i = e.info(c), f = i.type.node.function!
        let fn = try functionRef(g)
        try markCaptures(of: c)
        let map = f.invocationSignature.isNull ? BridgedSubstitutionMap() : e.substitutions(f.invocationSignature, subs.map { formal($0) })
        var v = SgnValue(fn)
        if !i.shape.captures.isEmpty || !map.isEmpty() {
            var operands = [fn]
            for x in try captured(i.shape.captures, isImmediate: false) { operands.append(try forward(x)) }
            var s = NsilInstSpec(.partialApplyInst)
            s.operands = operands; s.substitutions = map
            let plain = i.type.nsilSubstGenericArgs(map)
            s.types = [BridgedType(nsilPartialApplyType(plain, operands.count - 1, .Direct_Guaranteed, isOnStack: false, erasedIsolation: false, nil))]
            s.flags = 1 << UInt32(NsilBit.unknownIsolation)
            v = managed(try value(s))
        }
        // A function with a name has its own type first.
        if c.kind != .closure, want != nil, !isCompatible(v.type.ast, lowered(t).ast) { v = try converted(v, lowered(t)) }
        return try converted(v, expected)
    }

    func markCaptures(of c: SgnConstant) throws(SgnError) {
        if isTopLevel { try markGlobals(e.ownUses(of: c)) }
    }
    /// Variables of the main file that a function uses may change whenever it is called.
    func markGlobals(_ uses: [SwlDecl]) throws(SgnError) {
        var list: [Value] = []
        for d in uses { if let at = variables[d.id], at.value.bridged.getType().isAddress() { list.append(at.value) } }
        if !list.isEmpty { try ends(.markFunctionEscapeInst, list) }
    }

    // MARK: Conversions

    /// The value as one of the lowered type `to`, whose formal type is the same.
    func converted(_ v: SgnValue, _ to: BridgedType) throws(SgnError) -> SgnValue {
        guard let value = v.value else { return v }
        let from = value.bridged.getType().getObjectType(), want = to.getObjectType()
        if from == want { return v }
        // Memory of a wrapped type takes the value as it is.
        if want.ast.node.kind == .moveOnlyWrapped { return try converted(v, BridgedType(want.ast.node.children[0], isAddress: to.isAddress())) }
        if isWrapped(value) {
            // As it is; whoever uses it takes it out.
            if BridgedType(from.ast.node.children[0]) == want { return v }
            return try converted(SgnValue(try unwrapped(value), v.cleanup, isLValue: v.isLValue), to)
        }
        if from.ast.isLoweredFunction(), want.ast.isLoweredFunction() { return try function(v, want) }
        if from.ast.isMetatypeType(), want.ast.isMetatypeType() { return SgnValue(try metatype(want)) }
        if !v.isAddress, want.ast.isOptional() { return try optional(v, want) }
        if want.sgnIsTuple, from.sgnIsTuple, want.getNumTupleElements() == from.getNumTupleElements(), isLoadable(want) {
            // Piece by piece (Transform::transformTuple).
            var parts: [SgnValue] = []
            for (i, x) in try elements(v).enumerated() { parts.append(try converted(x, want.getTupleElementType(i).getObjectType())) }
            let isOwned = parts.contains { $0.hasCleanup }
            var values: [Value] = []
            for x in parts { values.append(isOwned ? try forward(x) : x.value!) }
            let t = try tuple(values, want)
            return isOwned ? managed(t) : SgnValue(t)
        }
        if v.isAddress { throw unsupported("\(nsilDescribe(from)) in memory as \(nsilDescribe(want))") }
        if want.ast.isClassExistential(), let made = try classExistential(v, want) { return made }
        if from.ast.sgnIsReference, want.ast.sgnIsReference { return try upcast(v, want) }
        throw unsupported("\(nsilDescribe(from)) as \(nsilDescribe(want))")
    }

    /// An object as a value of a protocol type for classes. Nil if that isn't what it is.
    private func classExistential(_ v: SgnValue, _ want: BridgedType) throws(SgnError) -> SgnValue? {
        let from = v.type.ast
        guard from.node.kind == .nominal, from.getClassOrBoundClass() != nil, want.ast.node.kind == .existential else { return nil }
        var s = NsilInstSpec(.initExistentialRefInst)
        for p in want.ast.node.protocols {
            let c = ast.lookupConformance(from, p)
            guard c.isValid() else { return nil }
            s.conformances.append(c)
        }
        s.operands = [try forward(try plusOne(v))]; s.types = [want]; s.formalTypes = [from]
        return managed(try value(s))
    }

    /// Whether both are references to objects, which are the same bits as optionals, too
    /// (checkForABIDifferences): neither has witness tables with it.
    private func isSameReference(_ a: BridgedASTType, _ b: BridgedASTType) -> Bool {
        func isPlain(_ t: BridgedASTType) -> Bool {
            t.getClassOrBoundClass() != nil || t.node.kind == .existential && t.isClassExistential() && t.node.protocols.isEmpty
        }
        return isPlain(a) && isPlain(b)
    }

    /// An optional whose value has to be converted (emitOptionalToOptional), or a value as one.
    private func optional(_ v: SgnValue, _ want: BridgedType) throws(SgnError) -> SgnValue {
        let inner = want.getEnumCasePayload(someIndex, fb), t = v.type
        guard t.ast.isOptional(), isLoadable(want) else {
            guard isLoadable(want) else { throw unsupported("\(nsilDescribe(t)) as \(nsilDescribe(want))") }
            let x = try converted(v, inner)
            return x.hasCleanup ? managed(try enumValue(want, someIndex, try forward(x))) : SgnValue(try enumValue(want, someIndex, x.value!))
        }
        if let e = v.value as? EnumInst, e.caseIndex == noneIndex { return SgnValue(try none(want)) }
        if isTranslating, isSameReference(t.getEnumCasePayload(someIndex, fb).ast, inner.ast) {
            let isOwned = v.hasCleanup, x = try simple(.uncheckedRefCastInst, [isOwned ? try forward(v) : v.value!], want)
            return isOwned ? managed(x) : SgnValue(x)
        }
        let next = makeBlock(), no = makeBlock(), yes = makeBlock(), x = try forward(try plusOne(v))
        // What is known to be a function without a context is passed on as if it had one.
        try switchEnum(x, [(someIndex, yes), (noneIndex, no)])
        block = yes
        let some = managed(forwardingArgument(yes, t.getEnumCasePayload(someIndex, fb), .owned))
        let made = try scope { () throws(SgnError) in try self.enumValue(want, self.someIndex, try self.forward(try self.plusOne(try self.converted(some, inner)))) }
        try branch(next, [made])
        block = no
        try branch(next, [try none(want)])
        block = next
        return managed(argument(next, want))
    }

    /// Whether a function of one type can be called as one of the other.
    func isCompatible(_ a: BridgedASTType, _ b: BridgedASTType) -> Bool {
        let f = a.node.function!, g = b.node.function!
        guard f.parameters.count == g.parameters.count, f.results.count == g.results.count, f.coroutineKind == g.coroutineKind else { return false }
        if f.errorResult != nil, g.errorResult == nil { return false }
        // An error of its own type isn't the box that an `any Error` is.
        if let x = f.errorResult, let y = g.errorResult {
            guard x.convention == y.convention, BridgedType(x.type.getRawType().substLowered(f.patternSubstitutions)) == BridgedType(y.type.getRawType().substLowered(g.patternSubstitutions)) else { return false }
        }
        if f.errorResult == nil, g.errorResult?.convention == .Indirect { return false }
        for (x, y) in zip(f.parameters, g.parameters) where x.convention != y.convention { return false }
        for (x, y) in zip(f.results, g.results) where x.convention != y.convention { return false }
        func parts(_ t: BridgedASTType) -> [BridgedType] {
            let i = t.node.function!
            return i.results.map { BridgedType($0.type.getRawType().substLowered(i.patternSubstitutions)) } + i.parameters.map { BridgedType($0.type.getRawType().substLowered(i.patternSubstitutions)) }
        }
        return zip(parts(a), parts(b)).allSatisfy { x, y in
            // Functions of two types aren't one representation, even if both could be called alike.
            if x == y { return true }
            func object(_ t: BridgedType) -> BridgedASTType { t.ast.isOptional() ? t.getEnumCasePayload(someIndex, fb).ast : t.ast }
            return !x.isAddress() && !y.isAddress() && isSameReference(object(x), object(y))
        }
    }

    private func function(_ given: SgnValue, _ to: BridgedType) throws(SgnError) -> SgnValue {
        var v = given
        let f = v.type.ast.node.function!, g = to.ast.node.function!
        if f.representation == .CFunctionPointer || g.representation == .CFunctionPointer {
            if g.representation == .CFunctionPointer { throw unsupported("a Swift function as a C function") }
            return try reabstracted(v, to)
        }
        let fits = isCompatible(v.type.ast, to.ast)
        if f.representation != .Thick {
            if g.representation != .Thick { return SgnValue(try single(builder().createConvertFunction(v.value!.bridged, to, 0))) }
            if fits { return SgnValue(try single(builder().createThinToThickFunction(v.value!.bridged, to))) }
            let own = f.copy()
            own.representation = .Thick; own.calleeConvention = .Direct_Guaranteed
            v = SgnValue(try single(builder().createThinToThickFunction(v.value!.bridged, BridgedType(ast.silFunctionType(own)))))
            return try function(v, to)
        }
        func withEscape(_ i: NsilFunctionInfo, _ isNoEscape: Bool) -> BridgedType {
            let c = i.copy()
            c.isNoEscape = isNoEscape
            return BridgedType(ast.silFunctionType(c))
        }
        if !fits {
            // The thunk calls the function, which it only borrows if it doesn't escape.
            if g.isNoEscape, !f.isNoEscape, !isTranslating { v = try noEscape(v, withEscape(f, true)) }
            v = try reabstracted(v, withEscape(g, false))
        }
        let have = v.type.ast.node.function!
        if g.isNoEscape, !have.isNoEscape {
            let escaping = withEscape(g, false)
            if v.type != escaping { v = try convertFunction(v, escaping) }
            return try noEscape(v, to)
        }
        if v.type == to { return v }
        return try convertFunction(have.isNoEscape || isTranslating ? try plusOne(v) : v, to)
    }
    private func convertFunction(_ v: SgnValue, _ to: BridgedType) throws(SgnError) -> SgnValue {
        if v.hasCleanup { return managed(try single(builder().createConvertFunction(try forward(v).bridged, to, 0))) }
        return SgnValue(try single(builder().createConvertFunction(v.value!.bridged, to, 0)))
    }
    private func noEscape(_ v: SgnValue, _ to: BridgedType) throws(SgnError) -> SgnValue {
        // What it is made of lives on: a cleanup destroys it after the last use.
        let owned = try plusOne(v)
        let n = try single(builder().createConvertEscapeToNoEscape(owned.value!.bridged, to, false))
        return n.bridged.getOwnership() == .Owned ? managed(n) : SgnValue(n)
    }

    /// For `withoutActuallyEscaping`: a function that owns nothing. When nobody has it any
    /// more, it says whether it has got away (createWithoutActuallyEscapingClosure).
    func temporarilyEscapable(_ v: SgnValue, _ to: BridgedType) throws(SgnError) -> SgnValue {
        guard to.ast.node.function?.representation == .Thick else { throw unsupported("withoutActuallyEscaping of a C function") }
        guard let held = v.value else { throw error("internal error: no function") }
        let made = try reabstracted(managed(try copy(held)), to, isTemporary: true)
        let b = try single(builder().createMarkDependence(try forward(made).bridged, held.bridged, .Escaping))
        push(.custom { (s, _) throws(SgnError) in
            var i = NsilInstSpec(.destroyNotEscapedClosureInst)
            i.operands = [b]; i.types = [BridgedType(s.ast.builtinInteger(width: 1))]
            let escaped = try s.value(i)
            _ = try s.builder().createCondFail(escaped.bridged, s.ast.string("non-escaping closure has escaped"))
        })
        let lent = try beginBorrow(b)
        push(.endBorrow(lent))
        return SgnValue(lent)
    }
    /// A function that calls another one whose arguments come in another form (createThunk).
    private func reabstracted(_ given: SgnValue, _ to: BridgedType, isTemporary: Bool = false) throws(SgnError) -> SgnValue {
        var v = given
        let from = BridgedType(ast.silFunctionType(v.type.ast.node.function!.sgnUnsubstituted()))
        let plain = BridgedType(ast.silFunctionType(to.ast.node.function!.sgnUnsubstituted()))
        if v.type != from { v = try convertFunction(v, from) }
        let g = try e.reabstractionThunk(from.ast, plain.ast, info.shape.signature, names: f.nsilParameterNames)
        if isTemporary { g.nsilFlags.insert(.isWithoutActuallyEscapingThunk) }
        v = try plusOne(v)
        let fn = try functionRef(g), f = g.bridged.getLoweredFunctionType().getRawType()
        // In a thunk the owner is something else than what the parameters belong to.
        let params = info.shape.signature?.params ?? [], own = owner.kind == .module ? params : e.identity(owner)
        var s = NsilInstSpec(.partialApplyInst)
        s.operands = [fn, try forward(v)]
        s.substitutions = f.node.function!.invocationSignature.isNull ? BridgedSubstitutionMap() : e.substitutions(f.node.function!.invocationSignature, (own.count == params.count ? own : params).map { formal($0) })
        s.types = [BridgedType(nsilPartialApplyType(f.nsilSubstGenericArgs(s.substitutions), 1, .Direct_Guaranteed, isOnStack: false, erasedIsolation: false, nil))]
        s.flags = 1 << UInt32(NsilBit.unknownIsolation)
        let made = managed(try value(s))
        return plain == to ? made : try convertFunction(made, to)
    }
}
