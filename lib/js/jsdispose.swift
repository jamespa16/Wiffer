// Explicit resource management (JS_ROADMAP T6): dispose capabilities,
// SuppressedError, DisposableStack, AsyncDisposableStack and the iterator
// prototypes' @@dispose / @@asyncDispose.
//
// A dispose capability ([[DisposeCapability]]) is an internal object:
// slot 0 holds the error of the completion being disposed, then one
// (value, method, hint) triple per resource in the order added (hint
// true = async-dispose). internalInt holds the DisposeResources state
// (JSDisposeState). DisposeResources runs one resource at a time:
// disposeNext pops the top resource and says what to call, the caller
// calls it (and awaits the result for async-dispose), and reports a throw
// with disposeError. The `using` lowering does the calls in bytecode
// (jscompiler.swift emitUsingRegion), so dispose methods run like any
// other call and `await using` awaits with the await_ op; the built-ins
// below drive the same steps from Swift (sync) or from promise reactions
// (disposeAsync). On termination nothing is disposed: handlers are
// skipped, as for finally.
//
// DisposableStack / AsyncDisposableStack objects are kind .disposableStack:
// slot 0 is the capability, flag user0 = async, user1 = disposed.

enum JSDisposeState {
    /// The completion is a throw (slot 0 is its value).
    static let hasError: Int64 = 1
    /// A disposer threw: slot 0 replaced the completion.
    static let changed: Int64 = 2
    static let needsAwait: Int64 = 4
    static let hasAwaited: Int64 = 8
    /// What the resource disposeNext returned needs: 1 a call, 2 a call and
    /// an await of its result, 3 only an await (of undefined).
    static let currentShift: Int64 = 4
    static let currentMask: Int64 = 3 << 4
}

extension JSHeap {
    /// Append a resource triple (false if the heap cap refused it).
    func appendResource(_ o: JSValue, _ a: JSValue, _ b: JSValue, _ c: JSValue) -> Bool {
        guard let i = objectIndex(o), noteGrowth(24) else { return false }
        objects[i].slots.append(a)
        objects[i].slots.append(b)
        objects[i].slots.append(c)
        return true
    }

    /// Drop the last n internal slots.
    func removeLastSlots(_ o: JSValue, _ n: Int) {
        guard let i = objectIndex(o), n > 0 else { return }
        objects[i].slots.removeLast(min(n, objects[i].slots.count))
    }
}

extension JSRealm {
    func newDisposeCapability() -> JSValue {
        let c = heap.newObject(proto: .null, kind: .internalObject)
        heap.setSlots(c, [.undefined])
        return c
    }

    /// GetDisposeMethod(V, hint): undefined when there is none.
    func getDisposeMethod(_ v: JSValue, async: Bool) throws(JSThrow) -> JSValue {
        let w = heap.symbolsWellKnown
        if async {
            if let m = try getMethodOrNil(v, .symbol(w.asyncDispose.handle)) { return m }
            guard let m = try getMethodOrNil(v, .symbol(w.dispose.handle)) else { return .undefined }
            // A sync @@dispose behind await using: its result is not awaited
            // and its throw becomes a rejection.
            return nativeClosure(es.disposeSyncWrapFn, [m], length: 0)
        }
        return try getMethodOrNil(v, .symbol(w.dispose.handle)) ?? .undefined
    }

    /// AddDisposableResource(capability, V, hint[, method]).
    func addDisposableResource(_ cap: JSValue, _ v: JSValue, async: Bool, method: JSValue? = nil) throws(JSThrow) {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(cap); _ = heap.root(v)
        var value = v
        var m: JSValue = .undefined
        if let mm = method {
            m = mm
        } else if v.isNullish {
            if !async { return }
            value = .undefined
        } else {
            guard v.isObject else { throw throwTypeError(describeForError(v) + " is not an object, so it cannot be disposed") }
            m = try getDisposeMethod(v, async: async)
            guard !m.isUndefined else {
                throw throwTypeError(describeForError(v) + " has no Symbol." + (async ? "asyncDispose or Symbol.dispose" : "dispose") + " method")
            }
        }
        _ = heap.root(m)
        guard heap.appendResource(cap, value, m, .bool(async)) else { throw JSThrow() }
    }

    /// Start DisposeResources with the current completion.
    func disposeBegin(_ cap: JSValue, isThrow: Bool, _ value: JSValue) {
        heap.setInternalInt(cap, isThrow ? JSDisposeState.hasError : 0)
        if isThrow { heap.setSlot(cap, 0, value) }
    }

    /// The next disposal step: (method, this) to call, or nil when done.
    func disposeNext(_ cap: JSValue) -> (JSValue, JSValue)? {
        var f = heap.internalInt(cap) & ~JSDisposeState.currentMask
        defer { heap.setInternalInt(cap, f) }
        while true {
            let n = heap.slotCount(cap)
            let pendingAwait = f & JSDisposeState.needsAwait != 0 && f & JSDisposeState.hasAwaited == 0
            if n < 4 {
                if pendingAwait {
                    f &= ~JSDisposeState.needsAwait
                    f |= 3 << JSDisposeState.currentShift
                    return (intrinsic(.disposeNoop), .undefined)
                }
                return nil
            }
            let value = heap.slot(cap, n - 3), method = heap.slot(cap, n - 2)
            let async = heap.slot(cap, n - 1) == .true
            if !async && pendingAwait {
                // Await(undefined) before a sync resource that follows an
                // await using of null or undefined.
                f &= ~JSDisposeState.needsAwait
                f |= 3 << JSDisposeState.currentShift
                return (intrinsic(.disposeNoop), .undefined)
            }
            heap.removeLastSlots(cap, 3)
            if method.isUndefined {
                f |= JSDisposeState.needsAwait
                continue
            }
            f |= (async ? 2 : 1) << JSDisposeState.currentShift
            return (method, value)
        }
    }

    /// After a step's call returned: whether its result is awaited.
    func disposeAwaitCheck(_ cap: JSValue) -> Bool {
        let f = heap.internalInt(cap)
        let cur = (f & JSDisposeState.currentMask) >> JSDisposeState.currentShift
        if cur == 2 { heap.setInternalInt(cap, f | JSDisposeState.hasAwaited) }
        return cur >= 2
    }

    /// A disposer threw (or its awaited result rejected) with exc.
    func disposeError(_ cap: JSValue, _ exc: JSValue) {
        let f = heap.internalInt(cap)
        var e = exc
        if f & JSDisposeState.hasError != 0 {
            e = makeSuppressedError(exc, suppressed: heap.slot(cap, 0))
        }
        heap.setSlot(cap, 0, e)
        heap.setInternalInt(cap, f | JSDisposeState.hasError | JSDisposeState.changed)
    }

    /// The error that replaces the completion, if a disposer threw.
    func disposeEnd(_ cap: JSValue) -> JSValue? {
        let f = heap.internalInt(cap)
        let e = heap.slot(cap, 0)
        heap.setSlot(cap, 0, .undefined)
        heap.setInternalInt(cap, 0)
        return f & JSDisposeState.changed != 0 ? e : nil
    }

    /// A SuppressedError for DisposeResources.
    func makeSuppressedError(_ error: JSValue, suppressed: JSValue) -> JSValue {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(error); _ = heap.root(suppressed)
        let m = heap.newString("An error was suppressed during disposal")
        _ = heap.root(m)
        let e = makeErrorObject(.suppressedError, message: m, proto: .undefined)
        _ = heap.root(e)
        _ = heap.defineOwnProperty(e, heap.key("error"), .data(error, [.writable, .configurable]))
        _ = heap.defineOwnProperty(e, heap.key("suppressed"), .data(suppressed, [.writable, .configurable]))
        return e
    }

    /// DisposeResources for a sync capability with a normal completion.
    func disposeResourcesSync(_ cap: JSValue) throws(JSThrow) {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(cap)
        disposeBegin(cap, isThrow: false, .undefined)
        var n = 0
        while let (m, t) = disposeNext(cap) {
            n += 1
            try jsTick(n)
            let sd = heap.rootDepth
            _ = heap.root(m); _ = heap.root(t)
            do throws(JSThrow) { _ = try call(m, this: t, args: []) } catch {
                if isTerminating { throw error }
                disposeError(cap, takeException())
            }
            heap.popRoots(to: sd)
            if heap.termination != nil { throw JSThrow() }
        }
        if let e = disposeEnd(cap) { throw throwValue(e) }
    }

    /// DisposeResources for an async capability, from Swift: state is
    /// [capability, promise, resolve, reject]; the promise settles when done.
    func disposeResourcesAsync(_ state: JSValue) throws(JSThrow) {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(state)
        let cap = heap.slot(state, 0)
        var n = 0
        while let (m, t) = disposeNext(cap) {
            n += 1
            try jsTick(n)
            let sd = heap.rootDepth
            _ = heap.root(m); _ = heap.root(t)
            do throws(JSThrow) {
                let r = try call(m, this: t, args: [])
                if disposeAwaitCheck(cap) {
                    _ = heap.root(r)
                    let p = try promiseResolve(r)
                    _ = heap.root(p)
                    let onF = nativeClosure(es.asyncDisposeFulfillFn, [state])
                    _ = heap.root(onF)
                    let onR = nativeClosure(es.asyncDisposeRejectFn, [state])
                    performPromiseThen(p, onF, onR, JSCapability(promise: .undefined, resolve: .undefined, reject: .undefined))
                    return
                }
            } catch {
                if isTerminating { throw error }
                disposeError(cap, takeException())
            }
            heap.popRoots(to: sd)
            if heap.termination != nil { throw JSThrow() }
        }
        let pc = JSCapability(promise: heap.slot(state, 1), resolve: heap.slot(state, 2), reject: heap.slot(state, 3))
        if let e = disposeEnd(cap) {
            _ = heap.root(e)
            try settleCapability(pc, ok: false, e)
        } else {
            try settleCapability(pc, ok: true, .undefined)
        }
    }
}

func jsInstallDispose(_ realm: JSRealm) {
    let heap = realm.heap
    let d = heap.rootDepth
    defer { heap.popRoots(to: d) }
    let w = heap.symbolsWellKnown
    let es = realm.es

    // Natives used by the capability code.
    let noop = realm.newNativeFunction(realm.registerNative("", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in .undefined })
    realm.setIntrinsic(.disposeNoop, noop)
    es.disposeSyncWrapFn = realm.registerNative("", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let m = h.slot(args.callee, 0)
        let p = realm.newPromise()
        let r = h.root(p)
        defer { h.popRoots(to: r.slot) }
        do throws(JSThrow) { _ = try realm.call(m, this: args.this, args: []) } catch {
            if realm.isTerminating { throw error }
            let e = realm.takeException()
            _ = h.root(e)
            realm.rejectPromise(p, e)
            return p
        }
        try realm.resolvePromise(p, .undefined)
        return p
    }
    es.disposeAdoptFn = realm.registerNative("", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        return try realm.call(h.slot(args.callee, 1), this: .undefined, args: [h.slot(args.callee, 0)])
    }
    es.asyncDisposeFulfillFn = realm.registerNative("", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.disposeResourcesAsync(realm.heap.slot(args.callee, 0))
        return .undefined
    }
    es.asyncDisposeRejectFn = realm.registerNative("", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let s = realm.heap.slot(args.callee, 0)
        realm.disposeError(realm.heap.slot(s, 0), args[0])
        try realm.disposeResourcesAsync(s)
        return .undefined
    }

    // SuppressedError ( error, suppressed, message )
    let sp = heap.newObject(proto: realm.intrinsic(.errorPrototype))
    _ = heap.root(sp)
    realm.setIntrinsic(.suppressedErrorPrototype, sp)
    realm.defineValue(sp, "name", realm.string("SuppressedError"))
    realm.defineValue(sp, "message", .string(0))
    let sc = realm.defineConstructor("SuppressedError", length: 3, prototype: sp) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let depth = h.rootDepth
        defer { h.popRoots(to: depth) }
        let proto = args.isConstruct ? try realm.prototype(forNewTarget: args.newTarget, default: .suppressedErrorPrototype)
                                     : realm.intrinsic(.suppressedErrorPrototype)
        _ = h.root(proto)
        var msg: JSValue = .undefined
        if !args[2].isUndefined { msg = try realm.toStringValue(args[2]); _ = h.root(msg) }
        let e = realm.makeErrorObject(.suppressedError, message: msg, proto: proto)
        _ = h.root(e)
        _ = h.defineOwnProperty(e, h.key("error"), .data(args[0], [.writable, .configurable]))
        _ = h.defineOwnProperty(e, h.key("suppressed"), .data(args[1], [.writable, .configurable]))
        return e
    }
    realm.setIntrinsic(.suppressedErrorConstructor, sc)
    let ec = realm.intrinsic(.errorConstructor)
    if ec.isObject { _ = heap.setPrototypeOf(sc, ec) }

    // DisposableStack and AsyncDisposableStack.
    for async in [false, true] {
        let name = async ? "AsyncDisposableStack" : "DisposableStack"
        let protoID: JSIntrinsic = async ? .asyncDisposableStackPrototype : .disposableStackPrototype
        let proto = heap.newObject(proto: realm.objectPrototype)
        _ = heap.root(proto)
        realm.setIntrinsic(protoID, proto)
        realm.defineConstructor(name, length: 0, prototype: proto) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            guard args.isConstruct else { throw realm.throwTypeError("Constructor " + name + " requires 'new'") }
            let h = realm.heap
            let depth = h.rootDepth
            defer { h.popRoots(to: depth) }
            let p = try realm.prototype(forNewTarget: args.newTarget, default: protoID)
            _ = h.root(p)
            return realm.newDisposableStack(proto: p, async: async)
        }
        func this(_ realm: JSRealm, _ args: JSArgs, _ method: String) throws(JSThrow) -> JSValue {
            let t = args.this
            guard t.isObject, realm.heap.kind(t) == .disposableStack, realm.heap.flags(t).contains(.user0) == async else {
                throw realm.throwTypeError(name + ".prototype." + method + " called on an incompatible receiver")
            }
            return t
        }
        func pending(_ realm: JSRealm, _ args: JSArgs, _ method: String) throws(JSThrow) -> JSValue {
            let t = try this(realm, args, method)
            if realm.heap.flags(t).contains(.user1) { throw realm.throwReferenceError(name + " has already been disposed") }
            return t
        }
        realm.defineGetter(proto, "disposed") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            .bool(realm.heap.flags(try this(realm, args, "disposed")).contains(.user1))
        }
        let disposeName = async ? "disposeAsync" : "dispose"
        let disposeFn: JSValue
        if async {
            disposeFn = realm.defineMethod(proto, disposeName, length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
                let h = realm.heap
                let depth = h.rootDepth
                defer { h.popRoots(to: depth) }
                let p = realm.newPromise()
                _ = h.root(p)
                let t = args.this
                guard t.isObject, h.kind(t) == .disposableStack, h.flags(t).contains(.user0) else {
                    let e = realm.makeError(.typeError, "AsyncDisposableStack.prototype.disposeAsync called on an incompatible receiver")
                    _ = h.root(e)
                    realm.rejectPromise(p, e)
                    return p
                }
                if h.flags(t).contains(.user1) {
                    try realm.resolvePromise(p, .undefined)
                    return p
                }
                h.setFlags(t, h.flags(t).union(.user1))
                let cap = h.slot(t, 0)
                realm.disposeBegin(cap, isThrow: false, .undefined)
                let state = h.newObject(proto: .null, kind: .internalObject)
                _ = h.root(state)
                h.setSlots(state, [cap, p, .undefined, .undefined])
                try realm.disposeResourcesAsync(state)
                return p
            }
        } else {
            disposeFn = realm.defineMethod(proto, disposeName, length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
                let h = realm.heap
                let t = try this(realm, args, "dispose")
                if h.flags(t).contains(.user1) { return .undefined }
                h.setFlags(t, h.flags(t).union(.user1))
                try realm.disposeResourcesSync(h.slot(t, 0))
                return .undefined
            }
        }
        realm.defineMethod(proto, "use", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let t = try pending(realm, args, "use")
            try realm.addDisposableResource(realm.heap.slot(t, 0), args[0], async: async)
            return args[0]
        }
        realm.defineMethod(proto, "adopt", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let h = realm.heap
            let t = try pending(realm, args, "adopt")
            guard h.isCallable(args[1]) else { throw realm.throwTypeError("onDispose" + (async ? "Async" : "") + " is not a function") }
            let f = realm.nativeClosure(realm.es.disposeAdoptFn, [args[0], args[1]])
            let r = h.root(f)
            defer { h.popRoots(to: r.slot) }
            try realm.addDisposableResource(h.slot(t, 0), .undefined, async: async, method: f)
            return args[0]
        }
        realm.defineMethod(proto, "defer", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let h = realm.heap
            let t = try pending(realm, args, "defer")
            guard h.isCallable(args[0]) else { throw realm.throwTypeError("onDispose" + (async ? "Async" : "") + " is not a function") }
            try realm.addDisposableResource(h.slot(t, 0), .undefined, async: async, method: args[0])
            return .undefined
        }
        realm.defineMethod(proto, "move", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let h = realm.heap
            let depth = h.rootDepth
            defer { h.popRoots(to: depth) }
            let t = try pending(realm, args, "move")
            let n = realm.newDisposableStack(proto: realm.intrinsic(protoID), async: async)
            _ = h.root(n)
            let fresh = h.slot(n, 0)
            h.setSlot(n, 0, h.slot(t, 0))
            h.setSlot(t, 0, fresh)
            h.setFlags(t, h.flags(t).union(.user1))
            return n
        }
        _ = heap.defineOwnProperty(proto, .symbol((async ? w.asyncDispose : w.dispose).handle), .data(disposeFn, [.writable, .configurable]))
        _ = heap.defineOwnProperty(proto, .symbol(w.toStringTag.handle), .data(realm.string(name), [.configurable]))
    }

    // %IteratorPrototype%[@@dispose] and %AsyncIteratorPrototype%[@@asyncDispose].
    let itp = realm.intrinsic(.iteratorPrototype)
    if itp.isObject {
        let idx = realm.registerNative("[Symbol.dispose]", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            if let r = try realm.getMethodOrNil(args.this, realm.heap.key("return")) {
                _ = try realm.call(r, this: args.this, args: [])
            }
            return .undefined
        }
        let f = realm.newNativeFunction(idx)
        _ = heap.root(f)
        _ = heap.defineOwnProperty(itp, .symbol(w.dispose.handle), .data(f, [.writable, .configurable]))
    }
    let aitp = realm.intrinsic(.asyncIteratorPrototype)
    if aitp.isObject {
        let unwrap = realm.registerNative("", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in .undefined }
        let idx = realm.registerNative("[Symbol.asyncDispose]", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let h = realm.heap
            let depth = h.rootDepth
            defer { h.popRoots(to: depth) }
            let p = realm.newPromise()
            _ = h.root(p)
            do throws(JSThrow) {
                guard let r = try realm.getMethodOrNil(args.this, h.key("return")) else {
                    try realm.resolvePromise(p, .undefined)
                    return p
                }
                _ = h.root(r)
                let result = try realm.call(r, this: args.this, args: [])
                _ = h.root(result)
                let wrapper = try realm.promiseResolve(result)
                _ = h.root(wrapper)
                let onF = realm.newNativeFunction(unwrap)
                _ = h.root(onF)
                realm.performPromiseThen(wrapper, onF, .undefined, JSCapability(promise: p, resolve: .undefined, reject: .undefined))
            } catch {
                if realm.isTerminating { throw error }
                let e = realm.takeException()
                _ = h.root(e)
                realm.rejectPromise(p, e)
            }
            return p
        }
        let f = realm.newNativeFunction(idx)
        _ = heap.root(f)
        _ = heap.defineOwnProperty(aitp, .symbol(w.asyncDispose.handle), .data(f, [.writable, .configurable]))
    }
}

extension JSRealm {
    func newDisposableStack(proto: JSValue, async: Bool) -> JSValue {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(proto)
        let cap = newDisposeCapability()
        _ = heap.root(cap)
        var flags: JSObjectFlags = [.extensible]
        if async { flags.insert(.user0) }
        let o = heap.newObject(proto: proto, kind: .disposableStack, flags: flags)
        heap.setSlots(o, [cap])
        return o
    }
}
