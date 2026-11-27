// Array.fromAsync (JS_ROADMAP T6). The spec runs an abstract closure as an
// async function; here it is a Swift state machine resumed by promise
// reactions. The state object (kind .internalObject) holds:
//
//   slot 0 result promise   1 C (this)        2 mapfn (undefined: none)
//   slot 3 thisArg          4 A (the result)  5 iterator (undefined:
//   array-like input)       6 next method     7 array-like object
//   slot 8 the error being thrown while the iterator closes
//   slot 9 the array-like length
//
// internalInt is k << 3 | phase: 1 awaiting next()'s result, 2 awaiting the
// mapped value (iterator), 3 awaiting an element, 4 awaiting the mapped
// value (array-like), 5 awaiting return() while closing the iterator.
// Every Await is PromiseResolve + PerformPromiseThen, so it takes the same
// number of ticks as the spec's.

extension JSRealm {
    fileprivate func fromAsyncAwait(_ s: JSValue, _ v: JSValue, phase: Int64, k: Int) throws(JSThrow) {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(s)
        let p = try promiseResolve(v)
        _ = heap.root(p)
        heap.setInternalInt(s, Int64(k) << 3 | phase)
        let onF = nativeClosure(es.fromAsyncFulfillFn, [s])
        _ = heap.root(onF)
        let onR = nativeClosure(es.fromAsyncRejectFn, [s])
        performPromiseThen(p, onF, onR, JSCapability(promise: .undefined, resolve: .undefined, reject: .undefined))
    }

    fileprivate func fromAsyncSettle(_ s: JSValue, ok: Bool, _ v: JSValue) throws(JSThrow) {
        let r = heap.root(v)
        defer { heap.popRoots(to: r.slot) }
        heap.setInternalInt(s, 0)
        try settleCapability(JSCapability(promise: heap.slot(s, 0), resolve: .undefined, reject: .undefined), ok: ok, v)
    }

    /// AsyncIteratorClose with a throw completion (error): call return() and
    /// await its result, then reject with error whatever happens.
    fileprivate func fromAsyncClose(_ s: JSValue, _ error: JSValue) throws(JSThrow) {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(error)
        heap.setSlot(s, 8, error)
        let it = heap.slot(s, 5)
        do throws(JSThrow) {
            guard let ret = try getMethodOrNil(it, heap.key("return")) else {
                try fromAsyncSettle(s, ok: false, error)
                return
            }
            _ = heap.root(ret)
            let r = try call(ret, this: it, args: [])
            try fromAsyncAwait(s, r, phase: 5, k: 0)
        } catch {
            if isTerminating { throw error }
            _ = takeException()
            try fromAsyncSettle(s, ok: false, heap.slot(s, 8))
        }
    }

    /// Resume the closure with an awaited value (or rejection).
    func fromAsyncResume(_ s: JSValue, _ value: JSValue, rejected: Bool) throws(JSThrow) {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(s); _ = heap.root(value)
        let st = heap.internalInt(s)
        var phase = st & 7
        var k = Int(st >> 3)
        var v = value
        let mapfn = heap.slot(s, 2), a = heap.slot(s, 4), it = heap.slot(s, 5)
        if phase == 5 {
            try fromAsyncSettle(s, ok: false, heap.slot(s, 8))
            return
        }
        // Steps that close the iterator on a throw (mapping and defining).
        if phase == 2 {
            if rejected { try fromAsyncClose(s, v); return }
            do throws(JSThrow) { try arrDefine(a, k, v) } catch {
                if isTerminating { throw error }
                try fromAsyncClose(s, takeException())
                return
            }
            k += 1
            phase = 0
        }
        do throws(JSThrow) {
            if it.isUndefined {
                let src = heap.slot(s, 7)
                let len = Int(heap.slot(s, 9).numberValue)
                while true {
                    switch phase {
                    case 3:
                        if rejected { throw throwValue(v) }
                        if !mapfn.isUndefined {
                            let m = try call(mapfn, this: heap.slot(s, 3), args: [v, .number(k)])
                            try fromAsyncAwait(s, m, phase: 4, k: k)
                            return
                        }
                        try arrDefine(a, k, v)
                        k += 1
                    case 4:
                        if rejected { throw throwValue(v) }
                        try arrDefine(a, k, v)
                        k += 1
                    default: break
                    }
                    if k >= len {
                        try arrSetLength(a, len)
                        try fromAsyncSettle(s, ok: true, a)
                        return
                    }
                    let e = try arrGet(src, k)
                    try fromAsyncAwait(s, e, phase: 3, k: k)
                    return
                }
            }
            if phase == 1 {
                if rejected { throw throwValue(v) }
                guard v.isObject else { throw throwTypeError("Iterator result " + describeForError(v) + " is not an object") }
                if heap.toBoolean(try getV(v, heap.names.done)) {
                    try arrSetLength(a, k)
                    try fromAsyncSettle(s, ok: true, a)
                    return
                }
                v = try getV(v, heap.names.value)
                _ = heap.root(v)
                var closing: JSValue? = nil
                do throws(JSThrow) {
                    if !mapfn.isUndefined {
                        let m = try call(mapfn, this: heap.slot(s, 3), args: [v, .number(k)])
                        try fromAsyncAwait(s, m, phase: 2, k: k)
                        return
                    }
                    try arrDefine(a, k, v)
                } catch {
                    if isTerminating { throw error }
                    closing = takeException()
                }
                if let e = closing { try fromAsyncClose(s, e); return }
                k += 1
            }
            let r = try call(heap.slot(s, 6), this: it, args: [])
            try fromAsyncAwait(s, r, phase: 1, k: k)
        } catch {
            if isTerminating { throw error }
            try fromAsyncSettle(s, ok: false, takeException())
        }
    }
}

func jsInstallArrayFromAsync(_ realm: JSRealm) {
    let ac = realm.intrinsic(.arrayConstructor)
    guard ac.isObject else { return }
    realm.es.fromAsyncFulfillFn = realm.registerNative("", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.fromAsyncResume(realm.heap.slot(args.callee, 0), args[0], rejected: false)
        return .undefined
    }
    realm.es.fromAsyncRejectFn = realm.registerNative("", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.fromAsyncResume(realm.heap.slot(args.callee, 0), args[0], rejected: true)
        return .undefined
    }
    realm.defineMethod(ac, "fromAsync", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let depth = h.rootDepth
        defer { h.popRoots(to: depth) }
        let p = realm.newPromise()
        _ = h.root(p)
        let s = h.newObject(proto: .null, kind: .internalObject)
        _ = h.root(s)
        let c = args.this, items = args[0], mapfn = args[1]
        h.setSlots(s, [p, c, mapfn, args[2], .undefined, .undefined, .undefined, .undefined, .undefined, .number(0)])
        do throws(JSThrow) {
            if !mapfn.isUndefined && !h.isCallable(mapfn) {
                throw realm.throwTypeError(realm.describeForError(mapfn) + " is not a function")
            }
            let w = h.symbolsWellKnown
            let am = try realm.getMethodOrNil(items, .symbol(w.asyncIterator.handle))
            var sm: JSValue? = nil
            if am == nil { sm = try realm.getMethodOrNil(items, .symbol(w.iterator.handle)) }
            if let m = am ?? sm {
                _ = h.root(m)
                var it = try realm.call(m, this: items, args: [])
                guard it.isObject else { throw realm.throwTypeError("Result of the iterator method is not an object") }
                _ = h.root(it)
                var next = try realm.getV(it, h.names.next)
                if am == nil {
                    // CreateAsyncFromSyncIterator.
                    _ = h.root(next)
                    let wrap = h.newObject(proto: realm.intrinsic(.asyncFromSyncIteratorPrototype))
                    h.setSlots(wrap, [it, next])
                    it = wrap
                    _ = h.root(it)
                    next = try realm.getV(it, h.names.next)
                }
                _ = h.root(next)
                let a = realm.isConstructor(c) ? try realm.construct(c, args: []) : realm.jsNewArray()
                h.setSlot(s, 4, a)
                h.setSlot(s, 5, it)
                h.setSlot(s, 6, next)
                try realm.fromAsyncResume(s, .undefined, rejected: false)
                return p
            }
            let src = try realm.toObject(items)
            _ = h.root(src)
            let len = try realm.arrLength(src)
            let a = realm.isConstructor(c) ? try realm.construct(c, args: [.number(len)]) : try realm.jsArrayCreate(len)
            h.setSlot(s, 4, a)
            h.setSlot(s, 7, src)
            h.setSlot(s, 9, .number(len))
            try realm.fromAsyncResume(s, .undefined, rejected: false)
        } catch {
            if realm.isTerminating { throw error }
            let e = realm.takeException()
            _ = h.root(e)
            realm.rejectPromise(p, e)
        }
        return p
    }
}
