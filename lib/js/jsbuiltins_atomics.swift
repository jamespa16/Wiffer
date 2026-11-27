// SharedArrayBuffer and Atomics (JS_ROADMAP T9).
//
// A SharedArrayBuffer is an .arrayBuffer object whose bytes are a
// JSSharedBlock (jsshared.swift): internalInt = -(index + 1) into
// JSHeap.sharedStores, slot 0 = maxByteLength for a growable one (the same
// slot as a resizable ArrayBuffer's, so length-tracking views work the
// same), else undefined. Typed arrays and DataViews over it go through the
// store accessors in jsbuiltins_typedarray.swift and need no other code.
// ArrayBuffer.prototype rejects it (thisBuffer), it is never detached, and
// SharedArrayBuffer.prototype rejects an ArrayBuffer.
//
// Atomics follow the spec's ValidateIntegerTypedArray / ValidateAtomicAccess
// / RevalidateAtomicAccess order (value conversions can run JS that shrinks
// a resizable buffer), then run one real atomic on the element
// (jsAtomicRMW and friends). They work on ArrayBuffer-backed arrays too.
// wait / waitAsync / notify are DoWait and Atomics.notify over the block's
// waiter list (see jsshared.swift for blocking and the async resolution
// path); pause only validates its argument.

func jsInstallAtomics(_ realm: JSRealm) {
    let heap = realm.heap
    let depth = heap.rootDepth
    defer { heap.popRoots(to: depth) }
    let tagKey = JSPropertyKey.symbol(heap.symbolsWellKnown.toStringTag.handle)
    let speciesKey = JSPropertyKey.symbol(heap.symbolsWellKnown.species.handle)

    // -------------------------------------------------- SharedArrayBuffer
    let sabp = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(sabp)
    realm.setIntrinsic(.sharedArrayBufferPrototype, sabp)
    let ctor = realm.defineConstructor("SharedArrayBuffer", length: 1, prototype: sabp) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.throwTypeError("Constructor SharedArrayBuffer requires 'new'") }
        let n = try realm.toIndex(args[0], "array buffer length")
        var max: Int? = nil
        if args[1].isObject {
            let m = try realm.getV(args[1], realm.heap.key("maxByteLength"))
            if !m.isUndefined { max = try realm.toIndex(m, "array buffer max length") }
        }
        if let mx = max, n > mx { throw realm.throwRangeError("Invalid array buffer max length") }
        let proto = try realm.prototype(forNewTarget: args.newTarget, default: .sharedArrayBufferPrototype)
        return try realm.allocateSharedArrayBuffer(proto: proto, length: n, max: max)
    }
    _ = heap.root(ctor)
    realm.setIntrinsic(.sharedArrayBufferConstructor, ctor)
    realm.defineGetter(ctor, "[Symbol.species]", key: speciesKey) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in args.this }
    realm.defineGetter(sabp, "byteLength") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        .number(realm.heap.bufferByteLength(try realm.thisSharedBuffer(args.this, "byteLength")))
    }
    realm.defineGetter(sabp, "growable") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        .bool(realm.isResizableBuffer(try realm.thisSharedBuffer(args.this, "growable")))
    }
    realm.defineGetter(sabp, "maxByteLength") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let b = try realm.thisSharedBuffer(args.this, "maxByteLength")
        let m = realm.heap.slot(b, 0)
        return m.isNumber ? m : .number(realm.heap.bufferByteLength(b))
    }
    realm.defineMethod(sabp, "grow", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = args.this
        guard realm.heap.kind(o) == .arrayBuffer, realm.isResizableBuffer(o), let block = realm.heap.sharedBlock(ofBuffer: o) else {
            throw realm.throwTypeError("Method SharedArrayBuffer.prototype.grow called on incompatible receiver " + realm.describeForError(o))
        }
        let n = try realm.toIndex(args[0], "length")
        if n > block.capacity || !block.grow(to: n) {
            throw realm.throwRangeError("SharedArrayBuffer.prototype.grow: Invalid length parameter")
        }
        return .undefined
    }
    realm.defineMethod(sabp, "slice", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let o = try realm.thisSharedBuffer(args.this, "slice")
        let len = Double(h.bufferByteLength(o))
        let rs = jsToIntegerOrInfinity(try realm.toNumber(args[0]))
        let first = rs < 0 ? Swift.max(len + rs, 0) : Swift.min(rs, len)
        let re = args[1].isUndefined ? len : jsToIntegerOrInfinity(try realm.toNumber(args[1]))
        let fin = re < 0 ? Swift.max(len + re, 0) : Swift.min(re, len)
        let newLen = Int(Swift.max(fin - first, 0))
        let c = try realm.speciesConstructor(o, default: realm.intrinsic(.sharedArrayBufferConstructor))
        let depth = h.rootDepth
        defer { h.popRoots(to: depth) }
        _ = h.root(c)
        let n = try realm.construct(c, args: [.number(newLen)])
        _ = h.root(n)
        guard h.kind(n) == .arrayBuffer, let nb = h.sharedBlock(ofBuffer: n) else {
            throw realm.throwTypeError("SharedArrayBuffer species constructor did not return a SharedArrayBuffer")
        }
        guard let ob = h.sharedBlock(ofBuffer: o), nb !== ob else {
            throw realm.throwTypeError("SharedArrayBuffer species constructor returned the same buffer")
        }
        if nb.byteLength < newLen { throw realm.throwTypeError("Species constructor returned a too small buffer") }
        if let ss = h.bufferStore(o), let ds = h.bufferStore(n) {
            h.writeStoreBytes(ds, at: 0, h.storeBytes(ss, from: Int(first), count: newLen))
        }
        return n
    }
    _ = heap.defineOwnProperty(sabp, tagKey, .data(realm.string("SharedArrayBuffer"), [.configurable]))

    // ------------------------------------------------------------ Atomics
    let atomics = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(atomics)
    realm.defineGlobal("Atomics", atomics)
    _ = heap.defineOwnProperty(atomics, tagKey, .data(realm.string("Atomics"), [.configurable]))
    let rmw: [(String, JSAtomicOp)] = [("add", .add), ("and", .and), ("exchange", .exchange), ("or", .or), ("sub", .sub), ("xor", .xor)]
    for (name, op) in rmw {
        realm.defineMethod(atomics, name, length: 3) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            try realm.atomicsReadModifyWrite(args, op, name)
        }
    }
    realm.defineMethod(atomics, "compareExchange", length: 4) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let (i, t) = try realm.atomicsValidate(args[0], waitable: false, write: true, "compareExchange")
        let bi = try realm.atomicsAccess(i, t, args[1])
        let depth = h.rootDepth
        defer { h.popRoots(to: depth) }
        let expected = try realm.atomicsConvert(t, args[2])
        let replacement = try realm.atomicsConvert(t, args[3])
        let st = try realm.atomicsRevalidate(i, bi)
        let old = h.withMutableStoreBytes(st) { p -> UInt64 in
            guard let base = p.baseAddress, bi + t.size <= p.count else { return 0 }
            return jsAtomicCAS(base + bi, t.size, expected.bits, replacement.bits, atomic: st >= JSHeap.sharedStoreBase)
        }
        return try realm.atomicsValue(t, old)
    }
    realm.defineMethod(atomics, "isLockFree", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let n = jsToIntegerOrInfinity(try realm.toNumber(args[0]))
        return .bool(n == 1 || n == 2 || n == 4 || n == 8)
    }
    realm.defineMethod(atomics, "load", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let (i, t) = try realm.atomicsValidate(args[0], waitable: false, "load")
        let bi = try realm.atomicsAccess(i, t, args[1])
        let st = try realm.atomicsRevalidate(i, bi)
        let bits = realm.heap.withMutableStoreBytes(st) { p -> UInt64 in
            guard let base = p.baseAddress, bi + t.size <= p.count else { return 0 }
            return jsAtomicLoad(base + bi, t.size, atomic: st >= JSHeap.sharedStoreBase)
        }
        return try realm.atomicsValue(t, bits)
    }
    realm.defineMethod(atomics, "notify", length: 3) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let (i, t) = try realm.atomicsValidate(args[0], waitable: true, "notify")
        let bi = try realm.atomicsAccess(i, t, args[1])
        var c = Double.infinity
        if !args[2].isUndefined { c = Swift.max(jsToIntegerOrInfinity(try realm.toNumber(args[2])), 0) }
        guard let block = realm.heap.sharedBlock(ofBuffer: realm.heap.slot(args[0], 0)) else { return .int32(0) }
        block.lock()
        let woken = block.notifyLocked(bi, c)
        block.unlock()
        for w in woken where w.isAsync {
            if w.signal === realm.agent.signal {
                realm.asyncWaiterNotifiedHere(w)
            } else {
                w.signal.wake()
            }
        }
        return .number(woken.count)
    }
    realm.defineMethod(atomics, "store", length: 3) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let (i, t) = try realm.atomicsValidate(args[0], waitable: false, write: true, "store")
        let bi = try realm.atomicsAccess(i, t, args[1])
        let depth = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: depth) }
        let v = try realm.atomicsConvert(t, args[2])
        let st = try realm.atomicsRevalidate(i, bi)
        realm.heap.withMutableStoreBytes(st) { p in
            guard let base = p.baseAddress, bi + t.size <= p.count else { return }
            jsAtomicStore(base + bi, t.size, v.bits, atomic: st >= JSHeap.sharedStoreBase)
        }
        return v.value
    }
    realm.defineMethod(atomics, "wait", length: 4) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.atomicsDoWait(args, async: false)
    }
    realm.defineMethod(atomics, "waitAsync", length: 4) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.atomicsDoWait(args, async: true)
    }
    realm.defineMethod(atomics, "pause", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let n = args[0]
        if !n.isUndefined {
            guard n.isNumber, n.numberValue.isFinite, jsTrunc(n.numberValue) == n.numberValue else {
                throw realm.throwTypeError("Atomics.pause: the argument must be an integral Number")
            }
        }
        return .undefined
    }
}

extension JSRealm {
    /// AllocateSharedArrayBuffer (the prototype is already looked up).
    func allocateSharedArrayBuffer(proto: JSValue, length n: Int, max: Int?) throws(JSThrow) -> JSValue {
        let cap = maxArrayBufferBytes
        let size = Swift.max(n, max ?? 0)
        if n > cap || size > cap { throw throwRangeError("Array buffer allocation failed") }
        if heap.liveBytes + size > limits.heapBytes {
            let r = heap.root(proto)
            heap.collectGarbage()
            heap.popRoots(to: r.slot)
            if heap.liveBytes + size > limits.heapBytes { throw throwRangeError("Array buffer allocation failed") }
        }
        let block = JSSharedBlock(length: n, capacity: size, growable: max != nil)
        return try makeSharedArrayBuffer(proto: proto, block: block)
    }

    /// SharedArrayBuffer `this` check.
    func thisSharedBuffer(_ v: JSValue, _ fn: String) throws(JSThrow) -> JSValue {
        guard heap.kind(v) == .arrayBuffer, heap.isSharedBuffer(v) else {
            throw throwTypeError("Method SharedArrayBuffer.prototype." + fn + " called on incompatible receiver " + describeForError(v))
        }
        return v
    }

    /// ValidateIntegerTypedArray: (cell index, element type).
    func atomicsValidate(_ v: JSValue, waitable: Bool, write: Bool = false, _ fn: String) throws(JSThrow) -> (Int, JSTypedArrayType) {
        guard let i = heap.objectIndex(v), heap.objects[i].kind == .typedArray else {
            throw throwTypeError("Atomics." + fn + ": " + describeForError(v) + " is not a typed array")
        }
        guard heap.typedArrayView(i) != nil else {
            throw throwTypeError("Atomics." + fn + ": the typed array is detached or out of bounds")
        }
        if write && heap.typedArrayImmutable(i) { throw throwTypeError("Atomics." + fn + " cannot write to an immutable ArrayBuffer") }
        let t = heap.typedArrayType(i)
        let ok: Bool
        if waitable {
            ok = t == .int32 || t == .bigInt64
        } else {
            switch t {
            case .uint8Clamped, .float16, .float32, .float64: ok = false
            default: ok = true
            }
        }
        if !ok { throw throwTypeError("Atomics." + fn + " does not work on " + t.name) }
        return (i, t)
    }

    /// ValidateAtomicAccess: the byte index in the buffer of element
    /// `index` (the length is the one before ToIndex runs).
    func atomicsAccess(_ i: Int, _ t: JSTypedArrayType, _ index: JSValue) throws(JSThrow) -> Int {
        let len = heap.typedArrayLength(i)
        let x = try toIndex(index, "atomic access index")
        if x >= len { throw throwRangeError("Invalid atomic access index") }
        return x * t.size + Int(heap.slot(.object(JSHandle(i)), 2).numberValue)
    }

    /// RevalidateAtomicAccess: the store, after value conversions.
    func atomicsRevalidate(_ i: Int, _ byteIndex: Int) throws(JSThrow) -> Int {
        guard let v = heap.typedArrayView(i) else {
            throw throwTypeError("Atomics: the typed array is detached or out of bounds")
        }
        if byteIndex >= heap.storeCount(v.store) { throw throwRangeError("Invalid atomic access index") }
        return v.store
    }

    /// The value conversion: ToBigInt for the BigInt arrays (the BigInt is
    /// rooted), else ToIntegerOrInfinity; with the element bits.
    func atomicsConvert(_ t: JSTypedArrayType, _ v: JSValue) throws(JSThrow) -> (value: JSValue, bits: UInt64) {
        if t.isBigInt {
            let b = try toBigInt(v)
            _ = heap.root(b)
            return (b, jsBNLow64(heap.bigintValue(b)))
        }
        let d = jsToIntegerOrInfinity(try toNumber(v))
        return (.number(d), jsElementBits(t, d))
    }

    /// An element's raw bits as its value.
    func atomicsValue(_ t: JSTypedArrayType, _ bits: UInt64) throws(JSThrow) -> JSValue {
        if t.isBigInt { return try makeBigInt(jsBNFromBits64(bits, signed: t == .bigInt64)) }
        return jsElementValue(t, bits)
    }

    /// AtomicReadModifyWrite.
    func atomicsReadModifyWrite(_ args: JSArgs, _ op: JSAtomicOp, _ fn: String) throws(JSThrow) -> JSValue {
        let (i, t) = try atomicsValidate(args[0], waitable: false, write: true, fn)
        let bi = try atomicsAccess(i, t, args[1])
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let v = try atomicsConvert(t, args[2])
        let st = try atomicsRevalidate(i, bi)
        let old = heap.withMutableStoreBytes(st) { p -> UInt64 in
            guard let base = p.baseAddress, bi + t.size <= p.count else { return 0 }
            return jsAtomicRMW(base + bi, t.size, op, v.bits, atomic: st >= JSHeap.sharedStoreBase)
        }
        return try atomicsValue(t, old)
    }

    /// DoWait (Atomics.wait and Atomics.waitAsync).
    func atomicsDoWait(_ args: JSArgs, async: Bool) throws(JSThrow) -> JSValue {
        let fn = async ? "waitAsync" : "wait"
        let (i, t) = try atomicsValidate(args[0], waitable: true, fn)
        let ta = args[0]
        guard let block = heap.sharedBlock(ofBuffer: heap.slot(ta, 0)) else {
            throw throwTypeError("Atomics." + fn + " needs a typed array on a SharedArrayBuffer")
        }
        let bi = try atomicsAccess(i, t, args[1])
        var vbits: UInt64
        if t == .bigInt64 {
            vbits = jsBNLow64(heap.bigintValue(try toBigInt(args[2])))
        } else {
            vbits = UInt64(UInt32(bitPattern: jsToInt32(try toNumber(args[2]))))
        }
        let q = try toNumber(args[3])
        let timeout: Double = q.isNaN || q == .infinity ? .infinity : (q == -.infinity ? 0 : Swift.max(q, 0))
        if !async && !agent.canBlock { throw throwTypeError("Atomics.wait cannot be called in this context") }
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        var promise: JSValue = .undefined
        var result: JSValue = .undefined
        if async {
            promise = newPromise()
            _ = heap.root(promise)
            result = heap.newObject(proto: objectPrototype)
            _ = heap.root(result)
            try jsCheckAlloc()
        }
        func asyncResult(_ isAsync: Bool, _ value: JSValue) throws(JSThrow) -> JSValue {
            _ = heap.root(value)
            _ = heap.createDataProperty(result, heap.key("async"), .bool(isAsync))
            _ = heap.createDataProperty(result, heap.key("value"), value)
            try jsCheckAlloc()
            return result
        }
        let w = JSWaiter(byteIndex: bi, signal: agent.signal, isAsync: async)
        block.lock()
        let cur = bi + t.size <= block.byteLength ? jsAtomicLoad(block.data + bi, t.size) : 0
        if cur != vbits {
            block.unlock()
            return async ? try asyncResult(false, heap.atom("not-equal")) : heap.atom("not-equal")
        }
        if async && timeout == 0 {
            block.unlock()
            return try asyncResult(false, heap.atom("timed-out"))
        }
        block.waiters.append(w)
        block.unlock()
        if !async {
            return heap.atom(try atomicsSuspend(block, w, timeout: timeout) ? "ok" : "timed-out")
        }
        let deadline = timeout.isInfinite ? Double.infinity : agentNow() + timeout
        agent.asyncWaits.append(JSAsyncWait(waiter: w, block: block, promise: heap.retain(promise), deadline: deadline))
        return try asyncResult(true, promise)
    }
}
