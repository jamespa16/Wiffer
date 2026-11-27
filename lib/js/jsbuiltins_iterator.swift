// The Iterator global plus its prototype helpers.
//
// Installed here:
//   Iterator: the built-in constructor function (length 0, name "Iterator",
//   global binding {writable, configurable}, constructor flag set so it may
//   be used as the value of an extends clause). Its [[Prototype]] is the
//   intrinsic %FunctionPrototype% (set by defineConstructor), and its
//   .prototype is the intrinsic %IteratorPrototype% (%ArrayIteratorPrototype%
//   / %StringIteratorPrototype% / generator prototypes all inherit from it).
//   The helper methods (the ES2025 map / filter / take / drop / flatMap /
//   reduce / toArray / forEach / some / every / find, plus the proposals'
//   join / includes / chunks / windows) are installed on
//   %IteratorPrototype% with the correct descriptors — {writable: true,
//   enumerable: false, configurable: true}. Iterator.from, Iterator.concat,
//   Iterator.zip and Iterator.zipKeyed are statics (T5, see the sections
//   at the end of the file).
//
//   %IteratorHelperPrototype% (next / return / @@toStringTag "Iterator
//   Helper"), the prototype of the objects chunks and windows return.
//
// includes semantics:
//   1. the receiver must be an object (TypeError otherwise),
//   2. skippedElements is undefined -> +0F; otherwise it must already be
//      one of +Infinity, -Infinity, or an integral Number (NaN and
//      non-Number values are rejected with TypeError) — no coercion is
//      applied, so no valueOf/toString is called,
//   3. toSkip < -0F or (finite and > 2**53 - 1) -> RangeError,
//   4. on any validation failure the underlying iterator is closed and the
//      original error propagates (closing errors are masked),
//   5. the next method is read exactly once, immediately after
//      validation, before any iteration; a throwing next getter or a
//      non-callable next propagates without closing,
//   6. skip the first toSkip elements (done -> false), then iterate with
//      SameValueZero comparison; on a match the underlying iterator is
//      closed (errors propagate) and true is returned, without any close
//      on exhaustion or on next/done/value abrupt completion,
//   7. on exhaustion, return false (return is never consulted).
//
// join semantics:
//   1. the receiver must be an object (TypeError otherwise),
//   2. the separator argument is undefined -> "," (default; explicit null
//      is coerced to "null"); otherwise it is ToString-coerced exactly as
//      Array.prototype.join does (a Symbol separator throws TypeError);
//      a coercion error closes the underlying iterator (masked) and the
//      original error propagates (the close's own errors are masked and
//      the original is re-raised after the close),
//   3. the next method is read exactly once, after the separator is
//      coerced, and a non-callable next propagates without closing
//      (a throwing next getter propagates without closing),
//   4. iterator values are ToString-coerced (nullish values contribute
//      nothing but the separator field, mirroring Array.prototype.join);
//      a coercion error closes the underlying iterator (masked) and the
//      original error propagates,
//   5. the done bit is read before the value, and the value is read only
//      when not done; iterator exhaustion returns the accumulated string
//      without calling return; on next/done/value abrupt completions the
//      underlying iterator is not closed.
//
// chunks(chunkSize) / windows(windowSize, undersized) semantics:
//   1. the receiver must be an object (TypeError otherwise),
//   2. the size must already be an integral Number (TypeError otherwise, no
//      coercion) in 1 ... 2**32 - 1 (RangeError otherwise),
//   3. windows only: undersized is undefined (-> "only-full"), "only-full"
//      or "allow-partial" (TypeError otherwise, no coercion),
//   4. on any validation failure the underlying iterator is closed (closing
//      errors are masked),
//   5. next is read exactly once, after validation; it is not checked for
//      callability until the helper first calls it,
//   6. the helper behaves like the spec's generator-based iterator helper:
//      next/return while it is running throw TypeError; an abrupt step
//      completes it without closing the underlying iterator; return before
//      completion closes the underlying iterator (errors propagate).
//   chunks yields consecutive arrays of chunkSize values, then any shorter
//   remainder. windows yields each run of windowSize consecutive values; with
//   "allow-partial", an iterator that ends before the first full window
//   yields what it had.
//   A buffer needing more than limits.maxDenseArrayLength values is a
//   RangeError (it closes nothing, like any other failure inside next).
//
// An iterator helper object (kind .iteratorHelper; flags user0 = windows,
// user1 = allow-partial; user2 = one of the ES2025 helpers below, see
// jsIterHelperResumeOp; user3 = a %WrapForValidIteratorPrototype% object):
//   slot 0 underlying iterator   slot 1 its next method
//   slot 2... the buffered values (windows: a ring once full)
//   internalInt  size (bits 0-31) | ring head (bits 32-59) |
//                state (bits 60-61, JSIterHelperState)
//
// No VM or parser changes; the GC traces the helper's slots like any other
// object's.

func jsInstallIterator(_ realm: JSRealm) {
    let itp = realm.intrinsic(.iteratorPrototype)

    // The Iterator constructor. Spec contract: when called directly (NewTarget
    // undefined) or constructed directly (NewTarget === the active function
    // object), throw a TypeError. As a superconstructor of a derived class,
    // return a fresh object whose [[Prototype]] is the derived class's
    // prototype (or %IteratorPrototype% when it is not an object).
    let iteratorCtor = realm.defineConstructor("Iterator", length: 0, prototype: itp) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let nt = args.newTarget
        guard nt.isObject && nt != args.callee else {
            throw realm.throwTypeError("Iterator is not a constructor")
        }
        let proto = try realm.prototype(forNewTarget: nt, default: .iteratorPrototype)
        return realm.heap.newObject(proto: proto)
    }
    realm.setIntrinsic(.iteratorConstructor, iteratorCtor)
    jsInstallIteratorHelpers(realm, itp, iteratorCtor)

    _ = realm.defineMethod(itp, "includes", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let receiver = args.this

        // 1. The receiver must be an object.
        guard receiver.isObject else {
            throw realm.throwTypeError("'Iterator.prototype.includes' this value is not an object")
        }

        // 2. skippedElements validation (undefined -> 0). No coercion: a
        //    value is only a Number if it already is one.
        let searchElement = args[0]
        let skippedEl = args.count > 1 ? args[1] : .undefined
        let toSkip: Double
        if skippedEl.isUndefined {
            toSkip = 0
        } else {
            if !skippedEl.isNumber {
                try jsIteratorCloseUnderlying(realm, receiver, masked: true)
                throw realm.throwTypeError("Iterator.prototype.includes: skippedElements is not a Number")
            }
            let n = skippedEl.numberValue
            let integral = !n.isNaN && !n.isInfinite && n == n.rounded()
            if !(n == .infinity || n == -.infinity || integral) {
                try jsIteratorCloseUnderlying(realm, receiver, masked: true)
                throw realm.throwTypeError("Iterator.prototype.includes: skippedElements must be an integral Number")
            }
            if n < -0.0 {
                try jsIteratorCloseUnderlying(realm, receiver, masked: true)
                throw realm.throwRangeError("Iterator.prototype.includes: skippedElements is out of range")
            }
            if n.isFinite && n > 9007199254740991.0 {
                try jsIteratorCloseUnderlying(realm, receiver, masked: true)
                throw realm.throwRangeError("Iterator.prototype.includes: skippedElements is out of range")
            }
            toSkip = n
        }

        // 3. Read next exactly once (the getter is consulted here) and cache it.
        let nextMethod = try realm.getV(receiver, heap.key("next"))
        guard heap.isCallable(nextMethod) else {
            throw realm.throwTypeError("Iterator.prototype.includes: 'next' must be callable")
        }
        // A getter may have returned a function nothing else references.
        let rootedNext = heap.root(nextMethod)
        defer { heap.popRoots(to: rootedNext.slot) }

        // 4. Skip the first toSkip elements (or until exhaustion).
        var skipped: Double = 0
        while skipped < toSkip {
            let step = try jsIteratorStep(realm, receiver, nextMethod)
            if step.0 { return .false }
            skipped += 1
        }

        // 5. Search: on match close the underlying iterator (and propagate
        //    any close errors), then return true. Exhaustion returns false.
        while true {
            let step = try jsIteratorStep(realm, receiver, nextMethod)
            if step.0 { return .false }
            if heap.sameValueZero(step.1, searchElement) {
                try jsIteratorCloseUnderlying(realm, receiver, masked: false)
                return .true
            }
        }
    }

    // join: interpolate the receiver's values into a single string.
    _ = realm.defineMethod(itp, "join", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let receiver = args.this

        // 1. The receiver must be an object.
        guard receiver.isObject else {
            throw realm.throwTypeError("'Iterator.prototype.join' this value is not an object")
        }

        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }

        // 2. The separator: undefined -> ","; otherwise it is ToString-coerced.
        //    A coercion error closes the underlying iterator (masked) and
        //    the original error propagates. The receiver is consulted only
        //    after the separator is coerced (pinned-test order).
        let separator: JSValue
        let separatorArg = args.count > 0 ? args[0] : .undefined
        if separatorArg.isUndefined {
            separator = heap.atom(",")
        } else {
            do throws(JSThrow) {
                separator = try realm.toStringValue(separatorArg)
            } catch {
                let original = realm.pendingException
                _ = heap.root(original)
                try jsIteratorCloseUnderlying(realm, receiver, masked: true)
                throw realm.throwValue(original)
            }
        }
        _ = heap.root(separator)

        // 3. Read next exactly once.
        let nextMethod = try realm.getV(receiver, heap.key("next"))
        guard heap.isCallable(nextMethod) else {
            throw realm.throwTypeError("Iterator.prototype.join: 'next' must be callable")
        }
        _ = heap.root(nextMethod)

        // 4. Walk the iterator, collecting the coerced contents.
        var builder = JSStringBuilder()
        var first = true
        var k = 0
        let loopDepth = heap.rootDepth
        while true {
            heap.popRoots(to: loopDepth)
            let res = try realm.call(nextMethod, this: receiver, args: [])
            guard res.isObject else {
                throw realm.throwTypeError("Iterator result " + realm.describeForError(res) + " is not an object")
            }
            _ = heap.root(res)
            let doneRaw = try realm.getV(res, heap.names.done)
            if heap.toBoolean(doneRaw) { break }
            let value = try realm.getV(res, heap.names.value)
            _ = heap.root(value)
            if !value.isNullish {
                let s: JSValue
                do throws(JSThrow) {
                    s = try realm.toStringValue(value)
                } catch {
                    let original = realm.pendingException
                    _ = heap.root(original)
                    try jsIteratorCloseUnderlying(realm, receiver, masked: true)
                    throw realm.throwValue(original)
                }
                if !first { realm.jsAppend(&builder, separator) }
                realm.jsAppend(&builder, s)
            } else {
                if !first { realm.jsAppend(&builder, separator) }
            }
            first = false
            try realm.jsTick(k)
            k += 1
        }

        let r = heap.newString(builder)
        try realm.jsCheckAlloc()
        return r
    }
    _ = realm.defineMethod(itp, "chunks", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let receiver = args.this
        guard receiver.isObject else {
            throw realm.throwTypeError("'Iterator.prototype.chunks' this value is not an object")
        }
        let size = try jsIteratorWindowSize(realm, receiver, args[0], "Iterator.prototype.chunks: chunkSize")
        return try jsNewIteratorHelper(realm, receiver, size: size, flags: [])
    }
    _ = realm.defineMethod(itp, "windows", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let receiver = args.this
        guard receiver.isObject else {
            throw realm.throwTypeError("'Iterator.prototype.windows' this value is not an object")
        }
        let size = try jsIteratorWindowSize(realm, receiver, args[0], "Iterator.prototype.windows: windowSize")
        var flags: JSObjectFlags = [.user0]
        let undersized = args[1]
        if !undersized.isUndefined {
            if undersized.isString && heap.sameValue(undersized, heap.atom("allow-partial")) {
                flags.insert(.user1)
            } else if !(undersized.isString && heap.sameValue(undersized, heap.atom("only-full"))) {
                try jsIteratorCloseUnderlying(realm, receiver, masked: true)
                throw realm.throwTypeError("Iterator.prototype.windows: undersized must be 'only-full' or 'allow-partial'")
            }
        }
        return try jsNewIteratorHelper(realm, receiver, size: size, flags: flags)
    }

    jsInstallIteratorHelperPrototype(realm, itp)
    jsInstallIteratorConcatZip(realm, iteratorCtor)
}

// MARK: Iterator helpers (chunks / windows)

private enum JSIterHelperState {
    static let suspendedStart: Int64 = 0
    static let suspendedYield: Int64 = 1
    static let executing: Int64 = 2
    static let completed: Int64 = 3
}

private let jsIterHelperHeader = 2

private func jsInstallIteratorHelperPrototype(_ realm: JSRealm, _ itp: JSValue) {
    let heap = realm.heap
    let p = heap.newObject(proto: itp)
    realm.setIntrinsic(.iteratorHelperPrototype, p)

    _ = realm.defineMethod(p, "next", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let it = args.this
        let state = try jsIterHelperEnter(realm, it, "next")
        if state == JSIterHelperState.completed { return try realm.iterResult(.undefined, done: true) }
        jsIterHelperSetState(realm.heap, it, JSIterHelperState.executing)
        do throws(JSThrow) {
            if realm.heap.flags(it).contains(.user2) { return try jsIterHelperResumeOp(realm, it) }
            return try jsIterHelperResume(realm, it)
        } catch {
            jsIterHelperComplete(realm.heap, it)
            throw error
        }
    }
    _ = realm.defineMethod(p, "return", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let it = args.this
        let state = try jsIterHelperEnter(realm, it, "return")
        if state == JSIterHelperState.completed { return try realm.iterResult(.undefined, done: true) }
        let underlying = heap.slot(it, 0)
        let r = heap.root(underlying)
        defer { heap.popRoots(to: r.slot) }
        let op = heap.flags(it).contains(.user2) ? heap.internalInt(it) & 0xFFFF_FFFF : 0
        if op == JSIterOp.concat || op == JSIterOp.zip {
            // Iterator.concat: the current inner iterator (none before the
            // start); Iterator.zip: IteratorCloseAll of the open iterators.
            if state == JSIterHelperState.suspendedStart {
                jsIterHelperComplete(heap, it)
            } else {
                jsIterHelperSetState(heap, it, JSIterHelperState.executing)
            }
            defer { jsIterHelperComplete(heap, it) }
            if op == JSIterOp.zip {
                try jsIterCloseAll(realm, underlying, error: nil)
            } else if state != JSIterHelperState.suspendedStart && underlying.isObject {
                try jsIteratorCloseUnderlying(realm, underlying, masked: false)
            }
            return try realm.iterResult(.undefined, done: true)
        }
        if state == JSIterHelperState.suspendedStart {
            // Completed before the close: a reentrant call sees a done helper.
            jsIterHelperComplete(heap, it)
            try jsIteratorCloseUnderlying(realm, underlying, masked: false)
        } else {
            // Running during the close: a reentrant call is a TypeError.
            jsIterHelperSetState(heap, it, JSIterHelperState.executing)
            defer { jsIterHelperComplete(heap, it) }
            // flatMap suspended inside an inner iterator closes it first; an
            // error there closes the outer one (masked) and propagates.
            if heap.flags(it).contains(.user2) && heap.slotCount(it) > jsIterOpInner && heap.slot(it, jsIterOpInner).isObject {
                let inner = heap.slot(it, jsIterOpInner)
                _ = heap.root(inner)
                do throws(JSThrow) {
                    try jsIteratorCloseUnderlying(realm, inner, masked: false)
                } catch {
                    try realm.iteratorCloseForThrow(underlying)
                    throw error
                }
            }
            try jsIteratorCloseUnderlying(realm, underlying, masked: false)
        }
        return try realm.iterResult(.undefined, done: true)
    }
    let tagKey = JSPropertyKey.symbol(heap.symbolsWellKnown.toStringTag.handle)
    _ = heap.defineOwnProperty(p, tagKey, .data(realm.string("Iterator Helper"), [.configurable]))
}

/// Validate a chunk/window size (no coercion); closes the underlying iterator
/// (masked) before throwing.
private func jsIteratorWindowSize(_ realm: JSRealm, _ O: JSValue, _ v: JSValue,
                                  _ what: String) throws(JSThrow) -> Int64 {
    let n = v.isNumber ? v.numberValue : .nan
    guard n.isFinite && n == n.rounded() else {
        try jsIteratorCloseUnderlying(realm, O, masked: true)
        throw realm.throwTypeError(what + " must be an integral Number")
    }
    guard n >= 1 && n <= 4294967295.0 else {
        try jsIteratorCloseUnderlying(realm, O, masked: true)
        throw realm.throwRangeError(what + " is out of range")
    }
    return Int64(n)
}

/// Read the underlying next method once and build the helper object.
private func jsNewIteratorHelper(_ realm: JSRealm, _ O: JSValue, size: Int64,
                                 flags: JSObjectFlags) throws(JSThrow) -> JSValue {
    let heap = realm.heap
    let next = try realm.getV(O, heap.key("next"))
    let r = heap.root(next)
    defer { heap.popRoots(to: r.slot) }
    let it = heap.newObject(proto: realm.intrinsic(.iteratorHelperPrototype), kind: .iteratorHelper,
                            flags: flags.union(.extensible))
    heap.setSlots(it, [O, next])
    heap.setInternalInt(it, size)
    try realm.jsCheckAlloc()
    return it
}

/// The helper's state, after the receiver and reentrancy checks.
private func jsIterHelperEnter(_ realm: JSRealm, _ it: JSValue, _ method: String) throws(JSThrow) -> Int64 {
    guard realm.heap.kind(it) == .iteratorHelper && !realm.heap.flags(it).contains(.user3) else {
        throw realm.throwTypeError(method + " method called on an incompatible receiver " + realm.describeForError(it))
    }
    let state = realm.heap.internalInt(it) >> 60
    if state == JSIterHelperState.executing { throw realm.throwTypeError("Iterator helper is already running") }
    return state
}

private func jsIterHelperSetState(_ heap: JSHeap, _ it: JSValue, _ state: Int64) {
    heap.setInternalInt(it, (heap.internalInt(it) & 0x0FFF_FFFF_FFFF_FFFF) | state << 60)
}

/// Mark the helper done and drop everything it holds.
private func jsIterHelperComplete(_ heap: JSHeap, _ it: JSValue) {
    jsIterHelperSetState(heap, it, JSIterHelperState.completed)
    heap.setSlots(it, [.undefined, .undefined])
}

/// Step the underlying iterator until there is an array to yield or it ends.
private func jsIterHelperResume(_ realm: JSRealm, _ it: JSValue) throws(JSThrow) -> JSValue {
    let heap = realm.heap
    let isWindows = heap.flags(it).contains(.user0)
    let allowPartial = heap.flags(it).contains(.user1)
    let size = Int(heap.internalInt(it) & 0xFFFF_FFFF)
    var k = 0
    while true {
        let (done, value) = try jsIteratorStep(realm, heap.slot(it, 0), heap.slot(it, 1))
        let count = heap.slotCount(it) - jsIterHelperHeader
        if done {
            // A remainder: the last short chunk, or the only short window.
            let partial = count > 0 && (isWindows ? allowPartial && count < size : true)
            if !partial {
                jsIterHelperComplete(heap, it)
                return try realm.iterResult(.undefined, done: true)
            }
            let array = jsIterHelperArray(realm, it, head: 0)
            jsIterHelperComplete(heap, it)
            return try realm.iterResult(array, done: false)
        }

        var head = Int((heap.internalInt(it) >> 32) & 0x0FFF_FFFF)
        if isWindows && count == size {
            // Slide: the new value replaces the oldest.
            heap.setSlot(it, jsIterHelperHeader + head, value)
            head = (head + 1) % size
            heap.setInternalInt(it, (heap.internalInt(it) & ~(0x0FFF_FFFF << 32)) | Int64(head) << 32)
        } else {
            if count >= heap.limits.maxDenseArrayLength { throw realm.throwRangeError("Too many elements") }
            if !heap.appendSlotValue(it, value) { throw JSThrow() }
        }

        if heap.slotCount(it) - jsIterHelperHeader == size {
            let array = jsIterHelperArray(realm, it, head: head)
            let r = heap.root(array)
            defer { heap.popRoots(to: r.slot) }
            try realm.jsCheckAlloc()
            // A chunk starts over; a window keeps its values.
            if !isWindows { heap.setSlots(it, [heap.slot(it, 0), heap.slot(it, 1)]) }
            jsIterHelperSetState(heap, it, JSIterHelperState.suspendedYield)
            return try realm.iterResult(array, done: false)
        }
        try realm.jsTick(k)
        k &+= 1
    }
}

/// A new array of the buffered values, oldest (at `head`) first (allocates;
/// the result is unrooted).
private func jsIterHelperArray(_ realm: JSRealm, _ it: JSValue, head: Int) -> JSValue {
    let heap = realm.heap
    let count = heap.slotCount(it) - jsIterHelperHeader
    var values: [JSValue] = []
    values.reserveCapacity(count)
    for i in 0..<count { values.append(heap.slot(it, jsIterHelperHeader + (head + i) % count)) }
    return realm.jsNewArray(values)
}

// MARK: includes helpers (not callable from user JS)

/// One step of an underlying iterator: invoke `next` (this = O) and extract
/// (done, value). Mirrors the VM's `iteratorStep` semantics for the
/// external-iterator case: propagates next/done/value abrupt completions.
func jsIteratorStep(_ realm: JSRealm, _ O: JSValue, _ next: JSValue) throws(JSThrow) -> (Bool, JSValue) {
    let heap = realm.heap
    let res = try realm.call(next, this: O, args: [])
    guard res.isObject else {
        throw realm.throwTypeError("Iterator result " + realm.describeForError(res) + " is not an object")
    }
    let r = heap.root(res)
    defer { heap.popRoots(to: r.slot) }
    if heap.toBoolean(try realm.getV(res, heap.names.done)) { return (true, .undefined) }
    return (false, try realm.getV(res, heap.names.value))
}

/// Close an underlying iterator by calling its `return` method (the getter is
/// consulted). With `masked: true` every error of the close (getter, call,
/// non-callable return, non-object result) is swallowed, so a validation
/// error is preserved; with `masked: false`, close errors propagate. A
/// nullish return method skips the close silently (e.g. array values
/// iterators have no `return`).
func jsIteratorCloseUnderlying(_ realm: JSRealm, _ O: JSValue, masked: Bool) throws(JSThrow) {
    if masked {
        do throws(JSThrow) { try jsIteratorCloseUnderlyingImpl(realm: realm, O: O) } catch {
            // Masked, except termination (interrupt, out of memory).
            if realm.heap.termination != nil { throw error }
            return
        }
        return
    }
    try jsIteratorCloseUnderlyingImpl(realm: realm, O: O)
}

private func jsIteratorCloseUnderlyingImpl(realm: JSRealm, O: JSValue) throws(JSThrow) {
    let heap = realm.heap
    let ret = try realm.getV(O, heap.key("return"))
    if ret.isNullish { return }
    guard heap.isCallable(ret) else {
        throw realm.throwTypeError("iterator.return is not a function")
    }
    let res = try realm.call(ret, this: O, args: [])
    guard res.isObject else {
        throw realm.throwTypeError("Iterator result " + realm.describeForError(res) + " is not an object")
    }
}

// MARK: ES2025 iterator helpers (map / filter / take / drop / flatMap) and
// the eager methods (reduce / toArray / forEach / some / every / find),
// Iterator.from and %WrapForValidIteratorPrototype%.
//
// A lazy helper is a state machine in Swift, equivalent to the spec's
// closure-based generator (no JS frame is suspended):
//   slot 0 underlying iterator   slot 1 its next method
//   slot 2 the callback          slot 3 counter (take/drop: remaining)
//   slot 4/5 flatMap's inner iterator and its next method (undefined when
//            no inner iterator is active)
//   internalInt  op (bits 0-31) | state (bits 60-61)
// A wrapper (flag user3): slot 0 iterator, slot 1 next.

private enum JSIterOp {
    static let map: Int64 = 1
    static let filter: Int64 = 2
    static let take: Int64 = 3
    static let drop: Int64 = 4
    static let flatMap: Int64 = 5
    static let concat: Int64 = 6
    static let zip: Int64 = 7
}

private let jsIterOpFn = 2
private let jsIterOpCounter = 3
let jsIterOpInner = 4

/// SetterThatIgnoresPrototypeProperties(this, home, p, v).
func jsSetterThatIgnoresPrototypeProperties(_ realm: JSRealm, _ this: JSValue, home: JSValue,
                                            _ k: JSPropertyKey, _ v: JSValue) throws(JSThrow) {
    guard this.isObject else { throw realm.throwTypeError("setter called on non-object") }
    if this == home { throw realm.throwTypeError("Cannot assign to read only property of the prototype") }
    if try realm.objGetOwnProperty(this, k) == nil {
        try realm.objCreateDataPropertyOrThrow(this, k, v)
    } else {
        try realm.objSetOrThrow(this, k, v)
    }
}

/// GetIteratorFlattenable(obj, primitiveHandling) followed by
/// GetIteratorDirect: (iterator, next) with next unchecked.
func jsGetIteratorFlattenable(_ realm: JSRealm, _ obj: JSValue, iterateStrings: Bool) throws(JSThrow) -> (JSValue, JSValue) {
    let heap = realm.heap
    if !obj.isObject && !(iterateStrings && obj.isString) {
        throw realm.throwTypeError(realm.describeForError(obj) + " is not an object")
    }
    let sym = JSPropertyKey.symbol(heap.symbolsWellKnown.iterator.handle)
    var iterator = obj
    if let m = try realm.getMethodOrNil(obj, sym) {
        iterator = try realm.call(m, this: obj, args: [])
    }
    guard iterator.isObject else { throw realm.throwTypeError("iterator is not an object") }
    let r = heap.root(iterator)
    defer { heap.popRoots(to: r.slot) }
    let next = try realm.getV(iterator, heap.names.next)
    return (iterator, next)
}

private func jsIterThisObject(_ realm: JSRealm, _ this: JSValue, _ name: String) throws(JSThrow) -> JSValue {
    guard this.isObject else {
        throw realm.throwTypeError("'Iterator.prototype." + name + "' this value is not an object")
    }
    return this
}

/// A callable argument, or close the receiver (masked) and throw TypeError.
private func jsIterRequireCallable(_ realm: JSRealm, _ O: JSValue, _ fn: JSValue, _ name: String) throws(JSThrow) {
    if realm.heap.isCallable(fn) { return }
    try jsIteratorCloseUnderlying(realm, O, masked: true)
    throw realm.throwTypeError("Iterator.prototype." + name + ": argument is not a function")
}

/// take/drop's limit: ToNumber; NaN, negative and finite values above
/// 2^53 - 1 are RangeErrors; any
/// failure closes the receiver.
private func jsIterLimit(_ realm: JSRealm, _ O: JSValue, _ v: JSValue, _ name: String) throws(JSThrow) -> Double {
    let n: Double
    do throws(JSThrow) {
        n = try realm.toNumber(v)
    } catch {
        try realm.iteratorCloseForThrow(O)
        throw error
    }
    let i = n.isNaN || (n.isFinite && n > 9007199254740991.0) ? -1 : jsToIntegerOrInfinity(n)
    if i < 0 {
        try jsIteratorCloseUnderlying(realm, O, masked: true)
        throw realm.throwRangeError("Iterator.prototype." + name + ": limit must be a non-negative number")
    }
    return i
}

private func jsNewOpHelper(_ realm: JSRealm, _ O: JSValue, op: Int64, fn: JSValue, counter: Double) throws(JSThrow) -> JSValue {
    let heap = realm.heap
    let depth = heap.rootDepth
    defer { heap.popRoots(to: depth) }
    _ = heap.root(O)
    _ = heap.root(fn)
    let next = try realm.getV(O, heap.names.next)
    _ = heap.root(next)
    let it = heap.newObject(proto: realm.intrinsic(.iteratorHelperPrototype), kind: .iteratorHelper,
                            flags: [.extensible, .user2])
    heap.setSlots(it, [O, next, fn, .number(counter), .undefined, .undefined])
    heap.setInternalInt(it, op)
    try realm.jsCheckAlloc()
    return it
}

/// Call a callback for the current value; an abrupt completion closes the
/// underlying iterator (IfAbruptCloseIterator).
private func jsIterCallback(_ realm: JSRealm, _ O: JSValue, _ fn: JSValue, _ args: [JSValue]) throws(JSThrow) -> JSValue {
    do throws(JSThrow) {
        return try realm.call(fn, this: .undefined, args: args)
    } catch {
        try realm.iteratorCloseForThrow(O)
        throw error
    }
}

private func jsIterYield(_ realm: JSRealm, _ it: JSValue, _ v: JSValue) throws(JSThrow) -> JSValue {
    jsIterHelperSetState(realm.heap, it, JSIterHelperState.suspendedYield)
    return try realm.iterResult(v, done: false)
}

private func jsIterFinish(_ realm: JSRealm, _ it: JSValue) throws(JSThrow) -> JSValue {
    jsIterHelperComplete(realm.heap, it)
    return try realm.iterResult(.undefined, done: true)
}

/// One `next` of a map/filter/take/drop/flatMap helper.
private func jsIterHelperResumeOp(_ realm: JSRealm, _ it: JSValue) throws(JSThrow) -> JSValue {
    let heap = realm.heap
    let op = heap.internalInt(it) & 0xFFFF_FFFF
    if op == JSIterOp.concat { return try jsIterHelperResumeConcat(realm, it) }
    if op == JSIterOp.zip { return try jsIterHelperResumeZip(realm, it) }
    let O = heap.slot(it, 0)
    let depth = heap.rootDepth
    defer { heap.popRoots(to: depth) }
    _ = heap.root(O)
    var k = 0
    while true {
        try realm.jsTick(k)
        k &+= 1
        heap.popRoots(to: depth + 1)
        if op == JSIterOp.flatMap && heap.slot(it, jsIterOpInner).isObject {
            let inner = heap.slot(it, jsIterOpInner)
            let step: (Bool, JSValue)
            do throws(JSThrow) {
                step = try jsIteratorStep(realm, inner, heap.slot(it, jsIterOpInner + 1))
            } catch {
                try realm.iteratorCloseForThrow(O)
                throw error
            }
            if step.0 {
                heap.setSlot(it, jsIterOpInner, .undefined)
                heap.setSlot(it, jsIterOpInner + 1, .undefined)
                continue
            }
            return try jsIterYield(realm, it, step.1)
        }
        if op == JSIterOp.take {
            var remaining = heap.slot(it, jsIterOpCounter).numberValue
            if remaining == 0 {
                try jsIteratorCloseUnderlying(realm, O, masked: false)
                return try jsIterFinish(realm, it)
            }
            if remaining != .infinity { remaining -= 1 }
            heap.setSlot(it, jsIterOpCounter, .number(remaining))
        } else if op == JSIterOp.drop {
            var remaining = heap.slot(it, jsIterOpCounter).numberValue
            while remaining > 0 {
                try realm.jsTick(k)
                k &+= 1
                if remaining != .infinity { remaining -= 1 }
                heap.setSlot(it, jsIterOpCounter, .number(remaining))
                let (done, _) = try realm.iteratorStep(O, heap.slot(it, 1), readValue: false)
                if done { return try jsIterFinish(realm, it) }
            }
        }
        let (done, value) = try jsIteratorStep(realm, O, heap.slot(it, 1))
        if done { return try jsIterFinish(realm, it) }
        _ = heap.root(value)
        switch op {
        case JSIterOp.take, JSIterOp.drop:
            return try jsIterYield(realm, it, value)
        default:
            break
        }
        let counter = heap.slot(it, jsIterOpCounter)
        heap.setSlot(it, jsIterOpCounter, .number(counter.numberValue + 1))
        let result = try jsIterCallback(realm, O, heap.slot(it, jsIterOpFn), [value, counter])
        switch op {
        case JSIterOp.map:
            return try jsIterYield(realm, it, result)
        case JSIterOp.filter:
            if heap.toBoolean(result) { return try jsIterYield(realm, it, value) }
        default: // flatMap
            _ = heap.root(result)
            let inner: (JSValue, JSValue)
            do throws(JSThrow) {
                inner = try jsGetIteratorFlattenable(realm, result, iterateStrings: false)
            } catch {
                try realm.iteratorCloseForThrow(O)
                throw error
            }
            heap.setSlot(it, jsIterOpInner, inner.0)
            heap.setSlot(it, jsIterOpInner + 1, inner.1)
        }
    }
}

/// The eager methods: walk the receiver with `body` (true = stop).
private func jsIterEach(_ realm: JSRealm, _ O: JSValue, _ next: JSValue,
                        _ body: (JSValue) throws(JSThrow) -> Bool) throws(JSThrow) {
    let heap = realm.heap
    let depth = heap.rootDepth
    defer { heap.popRoots(to: depth) }
    var k = 0
    while true {
        heap.popRoots(to: depth)
        let (done, value) = try jsIteratorStep(realm, O, next)
        if done { return }
        _ = heap.root(value)
        if try body(value) { return }
        try realm.jsTick(k)
        k &+= 1
    }
}

private func jsInstallIteratorHelpers(_ realm: JSRealm, _ itp: JSValue, _ iteratorCtor: JSValue) {
    let heap = realm.heap

    // Iterator.prototype[@@toStringTag] and .constructor are accessors
    // (web compatibility: assignment on a derived object still works).
    let tagKey = JSPropertyKey.symbol(heap.symbolsWellKnown.toStringTag.handle)
    realm.defineGetter(itp, "[Symbol.toStringTag]", key: tagKey, setter: { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let tk = JSPropertyKey.symbol(realm.heap.symbolsWellKnown.toStringTag.handle)
        try jsSetterThatIgnoresPrototypeProperties(realm, args.this, home: realm.intrinsic(.iteratorPrototype), tk, args[0])
        return .undefined
    }) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        realm.string("Iterator")
    }
    realm.defineGetter(itp, "constructor", setter: { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try jsSetterThatIgnoresPrototypeProperties(realm, args.this, home: realm.intrinsic(.iteratorPrototype),
                                                   realm.heap.names.constructor, args[0])
        return .undefined
    }) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        realm.intrinsic(.iteratorConstructor)
    }

    // %WrapForValidIteratorPrototype%
    let wp = heap.newObject(proto: itp)
    realm.setIntrinsic(.wrapForValidIteratorPrototype, wp)
    _ = realm.defineMethod(wp, "next", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = args.this
        guard realm.heap.kind(o) == .iteratorHelper && realm.heap.flags(o).contains(.user3) else {
            throw realm.throwTypeError("next method called on an incompatible receiver " + realm.describeForError(o))
        }
        return try realm.call(realm.heap.slot(o, 1), this: realm.heap.slot(o, 0), args: [])
    }
    _ = realm.defineMethod(wp, "return", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let o = args.this
        guard heap.kind(o) == .iteratorHelper && heap.flags(o).contains(.user3) else {
            throw realm.throwTypeError("return method called on an incompatible receiver " + realm.describeForError(o))
        }
        let iterator = heap.slot(o, 0)
        guard let ret = try realm.getMethodOrNil(iterator, heap.key("return")) else {
            return try realm.iterResult(.undefined, done: true)
        }
        return try realm.call(ret, this: iterator, args: [])
    }

    // Iterator.from(O)
    _ = realm.defineMethod(iteratorCtor, "from", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let (iterator, next) = try jsGetIteratorFlattenable(realm, args[0], iterateStrings: true)
        _ = heap.root(iterator)
        _ = heap.root(next)
        if try realm.ordinaryHasInstance(realm.intrinsic(.iteratorConstructor), iterator) { return iterator }
        let w = heap.newObject(proto: realm.intrinsic(.wrapForValidIteratorPrototype), kind: .iteratorHelper,
                               flags: [.extensible, .user3])
        heap.setSlots(w, [iterator, next])
        try realm.jsCheckAlloc()
        return w
    }

    // The lazy helpers.
    let callbackOps: [(String, Int64)] = [("map", JSIterOp.map), ("filter", JSIterOp.filter), ("flatMap", JSIterOp.flatMap)]
    for (name, op) in callbackOps {
        _ = realm.defineMethod(itp, name, length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let O = try jsIterThisObject(realm, args.this, name)
            try jsIterRequireCallable(realm, O, args[0], name)
            return try jsNewOpHelper(realm, O, op: op, fn: args[0], counter: 0)
        }
    }
    let limitOps: [(String, Int64)] = [("take", JSIterOp.take), ("drop", JSIterOp.drop)]
    for (name, op) in limitOps {
        _ = realm.defineMethod(itp, name, length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let O = try jsIterThisObject(realm, args.this, name)
            let limit = try jsIterLimit(realm, O, args[0], name)
            return try jsNewOpHelper(realm, O, op: op, fn: .undefined, counter: limit)
        }
    }

    // The eager methods.
    _ = realm.defineMethod(itp, "reduce", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let O = try jsIterThisObject(realm, args.this, "reduce")
        let reducer = args[0]
        try jsIterRequireCallable(realm, O, reducer, "reduce")
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let next = try realm.getV(O, heap.names.next)
        _ = heap.root(next)
        // The accumulator lives in a holder object so it stays rooted.
        let holder = heap.newObject(proto: .null, kind: .internalObject)
        _ = heap.root(holder)
        var counter = 0.0
        if args.count < 2 {
            let (done, first) = try jsIteratorStep(realm, O, next)
            if done { throw realm.throwTypeError("Reduce of empty iterator with no initial value") }
            heap.setSlots(holder, [first])
            counter = 1
        } else {
            heap.setSlots(holder, [args[1]])
        }
        try jsIterEach(realm, O, next) { (value: JSValue) throws(JSThrow) -> Bool in
            let acc = try jsIterCallback(realm, O, reducer, [heap.slot(holder, 0), value, .number(counter)])
            heap.setSlot(holder, 0, acc)
            counter += 1
            return false
        }
        return heap.slot(holder, 0)
    }
    _ = realm.defineMethod(itp, "toArray", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let O = try jsIterThisObject(realm, args.this, "toArray")
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let next = try realm.getV(O, heap.names.next)
        _ = heap.root(next)
        let arr = realm.jsNewArray([])
        _ = heap.root(arr)
        try jsIterEach(realm, O, next) { (value: JSValue) throws(JSThrow) -> Bool in
            let n = heap.arrayLength(arr)
            if n >= UInt32(min(heap.limits.maxDenseArrayLength, 0xFFFF_FFFE)) || !heap.createDataProperty(arr, .index(n), value) {
                if heap.termination != nil { throw JSThrow() }
                throw realm.throwRangeError("Invalid array length")
            }
            return false
        }
        return arr
    }
    _ = realm.defineMethod(itp, "forEach", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let O = try jsIterThisObject(realm, args.this, "forEach")
        let fn = args[0]
        try jsIterRequireCallable(realm, O, fn, "forEach")
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let next = try realm.getV(O, heap.names.next)
        _ = heap.root(next)
        var counter = 0.0
        try jsIterEach(realm, O, next) { (value: JSValue) throws(JSThrow) -> Bool in
            _ = try jsIterCallback(realm, O, fn, [value, .number(counter)])
            counter += 1
            return false
        }
        return .undefined
    }
    // some / every / find: 0 = some, 1 = every, 2 = find.
    let searches: [(String, Int)] = [("some", 0), ("every", 1), ("find", 2)]
    for (name, which) in searches {
        _ = realm.defineMethod(itp, name, length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let heap = realm.heap
            let O = try jsIterThisObject(realm, args.this, name)
            let fn = args[0]
            try jsIterRequireCallable(realm, O, fn, name)
            let depth = heap.rootDepth
            defer { heap.popRoots(to: depth) }
            let next = try realm.getV(O, heap.names.next)
            _ = heap.root(next)
            var counter = 0.0
            var found: JSValue? = nil
            try jsIterEach(realm, O, next) { (value: JSValue) throws(JSThrow) -> Bool in
                let r = heap.toBoolean(try jsIterCallback(realm, O, fn, [value, .number(counter)]))
                counter += 1
                if r != (which == 1) {
                    found = which == 2 ? value : .bool(which == 0)
                    return true
                }
                return false
            }
            if let f = found {
                _ = heap.root(f)
                try jsIteratorCloseUnderlying(realm, O, masked: false)
                return f
            }
            return which == 2 ? .undefined : .bool(which == 1)
        }
    }
}

// MARK: Iterator.concat (iterator-sequencing), Iterator.zip / zipKeyed
// (joint-iteration)
//
// concat helper (op concat): slot 0/1 the current inner iterator and its
// next (undefined between iterables), slot 2 a holder of (open method,
// iterable) pairs, slot 3 the index of the next pair.
// zip helper (op zip): slot 0 a holder of (iterator, next) pairs, .null for
// one that is no longer open; slot 1 the padding holder (longest) or
// undefined; slot 2 the keys holder (zipKeyed) or undefined; slot 3 the mode.

private enum JSZipMode {
    static let shortest = 0
    static let longest = 1
    static let strict = 2
}

private func jsIterHolder(_ realm: JSRealm) throws(JSThrow) -> JSValue {
    let h = realm.heap.newObject(proto: .null, kind: .internalObject)
    try realm.jsCheckAlloc()
    return h
}

private func jsIterHolderAppend(_ realm: JSRealm, _ h: JSValue, _ v: JSValue) throws(JSThrow) {
    if !realm.heap.appendSlotValue(h, v) { try realm.jsCheckAlloc(); throw realm.throwRangeError("Too many iterators") }
}

/// IteratorCloseAll(open iterators of a (iterator, next) holder, completion):
/// in reverse order; with `error` (a throw completion) every close is
/// masked and `error` is thrown; otherwise the first close error wins and
/// the later closes are masked.
private func jsIterCloseAll(_ realm: JSRealm, _ holder: JSValue, error: JSValue?) throws(JSThrow) {
    let heap = realm.heap
    guard holder.isObject else { return }
    let depth = heap.rootDepth
    defer { heap.popRoots(to: depth) }
    var err = error
    if let e = err { _ = heap.root(e) }
    var i = heap.slotCount(holder) / 2 - 1
    while i >= 0 {
        let iter = heap.slot(holder, 2 * i)
        i -= 1
        if !iter.isObject { continue }
        if err != nil {
            try jsIteratorCloseUnderlying(realm, iter, masked: true)
        } else {
            do throws(JSThrow) {
                try jsIteratorCloseUnderlying(realm, iter, masked: false)
            } catch {
                if heap.termination != nil { throw error }
                err = realm.pendingException
                _ = heap.root(err!)
            }
        }
    }
    if let e = err { throw realm.throwValue(e) }
}

/// IfAbruptCloseIterators for the pending exception.
private func jsIterCloseAllForThrow(_ realm: JSRealm, _ holder: JSValue) throws(JSThrow) -> JSThrow {
    if realm.heap.termination != nil { return JSThrow() }
    try jsIterCloseAll(realm, holder, error: realm.pendingException)
    return JSThrow()
}

private func jsIterHelperResumeConcat(_ realm: JSRealm, _ it: JSValue) throws(JSThrow) -> JSValue {
    let heap = realm.heap
    let depth = heap.rootDepth
    defer { heap.popRoots(to: depth) }
    var k = 0
    while true {
        try realm.jsTick(k)
        k &+= 1
        heap.popRoots(to: depth)
        let inner = heap.slot(it, 0)
        if inner.isObject {
            let (done, v) = try jsIteratorStep(realm, inner, heap.slot(it, 1))
            if !done { return try jsIterYield(realm, it, v) }
            heap.setSlot(it, 0, .undefined)
            heap.setSlot(it, 1, .undefined)
            continue
        }
        let pairs = heap.slot(it, 2)
        let idx = Int(heap.slot(it, 3).numberValue)
        if 2 * idx >= heap.slotCount(pairs) { return try jsIterFinish(realm, it) }
        heap.setSlot(it, 3, .number(idx + 1))
        let iter = try realm.call(heap.slot(pairs, 2 * idx), this: heap.slot(pairs, 2 * idx + 1), args: [])
        guard iter.isObject else { throw realm.throwTypeError("Iterator.concat: the iterator is not an object") }
        _ = heap.root(iter)
        let next = try realm.getV(iter, heap.names.next)
        heap.setSlot(it, 0, iter)
        heap.setSlot(it, 1, next)
    }
}

private func jsIterHelperResumeZip(_ realm: JSRealm, _ it: JSValue) throws(JSThrow) -> JSValue {
    let heap = realm.heap
    let depth = heap.rootDepth
    defer { heap.popRoots(to: depth) }
    let iters = heap.slot(it, 0), padding = heap.slot(it, 1), keys = heap.slot(it, 2)
    _ = heap.root(iters); _ = heap.root(padding); _ = heap.root(keys)
    let mode = Int(heap.slot(it, 3).numberValue)
    let n = heap.slotCount(iters) / 2
    if n == 0 { return try jsIterFinish(realm, it) }
    let results = try jsIterHolder(realm)
    _ = heap.root(results)
    func anyOpen() -> Bool {
        for j in 0..<n where heap.slot(iters, 2 * j).isObject { return true }
        return false
    }
    var i = 0
    while i < n {
        let iter = heap.slot(iters, 2 * i)
        var result: JSValue
        if !iter.isObject {
            result = heap.slot(padding, i)
        } else {
            let step: (Bool, JSValue)
            do throws(JSThrow) {
                step = try jsIteratorStep(realm, iter, heap.slot(iters, 2 * i + 1))
            } catch {
                heap.setSlot(iters, 2 * i, .null)
                throw try jsIterCloseAllForThrow(realm, iters)
            }
            if step.0 {
                heap.setSlot(iters, 2 * i, .null)
                if mode == JSZipMode.shortest {
                    try jsIterCloseAll(realm, iters, error: nil)
                    return try jsIterFinish(realm, it)
                }
                if mode == JSZipMode.strict {
                    if i != 0 {
                        _ = realm.throwTypeError("Iterator.zip: the iterators have different lengths")
                        throw try jsIterCloseAllForThrow(realm, iters)
                    }
                    for k in 1..<n {
                        let other = heap.slot(iters, 2 * k)
                        let open: (Bool, JSValue)
                        do throws(JSThrow) {
                            open = try realm.iteratorStep(other, heap.slot(iters, 2 * k + 1), readValue: false)
                        } catch {
                            heap.setSlot(iters, 2 * k, .null)
                            throw try jsIterCloseAllForThrow(realm, iters)
                        }
                        if open.0 {
                            heap.setSlot(iters, 2 * k, .null)
                        } else {
                            _ = realm.throwTypeError("Iterator.zip: the iterators have different lengths")
                            throw try jsIterCloseAllForThrow(realm, iters)
                        }
                    }
                    return try jsIterFinish(realm, it)
                }
                // longest
                if !anyOpen() { return try jsIterFinish(realm, it) }
                result = heap.slot(padding, i)
            } else {
                result = step.1
            }
        }
        try jsIterHolderAppend(realm, results, result)
        i += 1
    }
    // finishResults: an array (zip) or a null-prototype object (zipKeyed).
    var out: JSValue
    if keys.isObject {
        out = heap.newObject(proto: .null)
        _ = heap.root(out)
        for j in 0..<n {
            let kv = heap.slot(keys, j)
            guard let key = heap.propertyKey(kv) else { continue }
            _ = heap.createDataProperty(out, key, heap.slot(results, j))
        }
    } else {
        var vals: [JSValue] = []
        for j in 0..<n { vals.append(heap.slot(results, j)) }
        out = realm.jsNewArray(vals)
    }
    try realm.jsCheckAlloc()
    return try jsIterYield(realm, it, out)
}

/// GetOptionsObject, then mode and (longest only) padding.
private func jsZipOptions(_ realm: JSRealm, _ options: JSValue) throws(JSThrow) -> (Int, JSValue) {
    let heap = realm.heap
    if options.isUndefined { return (JSZipMode.shortest, .undefined) }
    guard options.isObject else { throw realm.throwTypeError("Iterator.zip: options must be an object") }
    let m = try realm.getV(options, heap.key("mode"))
    var mode = JSZipMode.shortest
    if !m.isUndefined {
        if m.isString && heap.sameValue(m, heap.atom("shortest")) { mode = JSZipMode.shortest }
        else if m.isString && heap.sameValue(m, heap.atom("longest")) { mode = JSZipMode.longest }
        else if m.isString && heap.sameValue(m, heap.atom("strict")) { mode = JSZipMode.strict }
        else { throw realm.throwTypeError("Iterator.zip: mode must be \"shortest\", \"longest\" or \"strict\"") }
    }
    var padding: JSValue = .undefined
    if mode == JSZipMode.longest {
        padding = try realm.getV(options, heap.key("padding"))
        if !padding.isUndefined && !padding.isObject { throw realm.throwTypeError("Iterator.zip: padding must be an object") }
    }
    return (mode, padding)
}

private func jsNewZipHelper(_ realm: JSRealm, _ iters: JSValue, _ padding: JSValue, _ keys: JSValue, _ mode: Int) throws(JSThrow) -> JSValue {
    let heap = realm.heap
    let it = heap.newObject(proto: realm.intrinsic(.iteratorHelperPrototype), kind: .iteratorHelper,
                            flags: [.extensible, .user2])
    heap.setSlots(it, [iters, padding, keys, .number(mode)])
    heap.setInternalInt(it, JSIterOp.zip)
    try realm.jsCheckAlloc()
    return it
}

private func jsInstallIteratorConcatZip(_ realm: JSRealm, _ iteratorCtor: JSValue) {
    _ = realm.defineMethod(iteratorCtor, "concat", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let pairs = try jsIterHolder(realm)
        _ = heap.root(pairs)
        let sym = JSPropertyKey.symbol(heap.symbolsWellKnown.iterator.handle)
        for i in 0..<args.count {
            let item = args[i]
            guard item.isObject else { throw realm.throwTypeError("Iterator.concat: " + realm.describeForError(item) + " is not an object") }
            guard let m = try realm.getMethodOrNil(item, sym) else {
                throw realm.throwTypeError("Iterator.concat: " + realm.describeForError(item) + " is not iterable")
            }
            try jsIterHolderAppend(realm, pairs, m)
            try jsIterHolderAppend(realm, pairs, item)
        }
        let it = heap.newObject(proto: realm.intrinsic(.iteratorHelperPrototype), kind: .iteratorHelper,
                                flags: [.extensible, .user2])
        heap.setSlots(it, [.undefined, .undefined, pairs, .number(0)])
        heap.setInternalInt(it, JSIterOp.concat)
        try realm.jsCheckAlloc()
        return it
    }

    _ = realm.defineMethod(iteratorCtor, "zip", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let iterables = args[0]
        guard iterables.isObject else { throw realm.throwTypeError("Iterator.zip: iterables is not an object") }
        let (mode, paddingOption) = try jsZipOptions(realm, args[1])
        let iters = try jsIterHolder(realm)
        _ = heap.root(iters)
        let (inputIter, inputNext) = try realm.getIterator(iterables)
        _ = heap.root(inputIter); _ = heap.root(inputNext)
        var k = 0
        while true {
            let step: (Bool, JSValue)
            do throws(JSThrow) {
                step = try realm.iteratorStep(inputIter, inputNext)
            } catch {
                throw try jsIterCloseAllForThrow(realm, iters)
            }
            if step.0 { break }
            let v = step.1
            _ = heap.root(v)
            let pair: (JSValue, JSValue)
            do throws(JSThrow) {
                pair = try jsGetIteratorFlattenable(realm, v, iterateStrings: false)
            } catch {
                // « inputIter » + iters: the iterators first (reverse order), then the input.
                if heap.termination != nil { throw error }
                let e = realm.pendingException
                _ = heap.root(e)
                var j = heap.slotCount(iters) / 2 - 1
                while j >= 0 {
                    try jsIteratorCloseUnderlying(realm, heap.slot(iters, 2 * j), masked: true)
                    j -= 1
                }
                if !inputNext.isHole { try jsIteratorCloseUnderlying(realm, inputIter, masked: true) }
                throw realm.throwValue(e)
            }
            try jsIterHolderAppend(realm, iters, pair.0)
            try jsIterHolderAppend(realm, iters, pair.1)
            try realm.jsTick(k)
            k &+= 1
        }
        let n = heap.slotCount(iters) / 2
        var padding: JSValue = .undefined
        if mode == JSZipMode.longest {
            padding = try jsIterHolder(realm)
            _ = heap.root(padding)
            if paddingOption.isUndefined {
                for _ in 0..<n { try jsIterHolderAppend(realm, padding, .undefined) }
            } else {
                let pit: (JSValue, JSValue)
                do throws(JSThrow) {
                    pit = try realm.getIterator(paddingOption)
                } catch {
                    throw try jsIterCloseAllForThrow(realm, iters)
                }
                _ = heap.root(pit.0); _ = heap.root(pit.1)
                var using = true
                for _ in 0..<n {
                    var v: JSValue = .undefined
                    if using {
                        let st: (Bool, JSValue)
                        do throws(JSThrow) {
                            st = try realm.iteratorStep(pit.0, pit.1)
                        } catch {
                            throw try jsIterCloseAllForThrow(realm, iters)
                        }
                        if st.0 { using = false } else { v = st.1 }
                    }
                    try jsIterHolderAppend(realm, padding, v)
                }
                if using {
                    do throws(JSThrow) {
                        try realm.iteratorClose(pit.0, pit.1)
                    } catch {
                        throw try jsIterCloseAllForThrow(realm, iters)
                    }
                }
            }
        }
        return try jsNewZipHelper(realm, iters, padding, .undefined, mode)
    }

    _ = realm.defineMethod(iteratorCtor, "zipKeyed", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let heap = realm.heap
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let iterables = args[0]
        guard iterables.isObject else { throw realm.throwTypeError("Iterator.zipKeyed: iterables is not an object") }
        let (mode, paddingOption) = try jsZipOptions(realm, args[1])
        let iters = try jsIterHolder(realm)
        _ = heap.root(iters)
        let keys = try jsIterHolder(realm)
        _ = heap.root(keys)
        let allKeys = try realm.objOwnKeys(iterables)
        for key in allKeys { realm.jsRootKey(key) }
        for key in allKeys {
            let value: JSValue
            do throws(JSThrow) {
                guard let desc = try realm.objGetOwnProperty(iterables, key), desc.enumerable else { continue }
                _ = desc
                value = try realm.getV(iterables, key)
            } catch {
                throw try jsIterCloseAllForThrow(realm, iters)
            }
            if value.isUndefined { continue }
            _ = heap.root(value)
            let pair: (JSValue, JSValue)
            do throws(JSThrow) {
                pair = try jsGetIteratorFlattenable(realm, value, iterateStrings: false)
            } catch {
                throw try jsIterCloseAllForThrow(realm, iters)
            }
            try jsIterHolderAppend(realm, keys, heap.keyValue(key))
            try jsIterHolderAppend(realm, iters, pair.0)
            try jsIterHolderAppend(realm, iters, pair.1)
        }
        let n = heap.slotCount(keys)
        var padding: JSValue = .undefined
        if mode == JSZipMode.longest {
            padding = try jsIterHolder(realm)
            _ = heap.root(padding)
            for j in 0..<n {
                var v: JSValue = .undefined
                if !paddingOption.isUndefined {
                    do throws(JSThrow) {
                        guard let key = heap.propertyKey(heap.slot(keys, j)) else { continue }
                        v = try realm.getV(paddingOption, key)
                    } catch {
                        throw try jsIterCloseAllForThrow(realm, iters)
                    }
                }
                try jsIterHolderAppend(realm, padding, v)
            }
        }
        return try jsNewZipHelper(realm, iters, padding, keys, mode)
    }
}
