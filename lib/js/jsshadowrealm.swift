// ShadowRealm (T8, the ShadowRealm proposal as tested by the pinned test262).
//
// `new ShadowRealm()` makes a realm record in the same agent
// (JSRealm.createRealm: fresh intrinsics and global object, same heap). The
// instance is object kind .shadowRealm: internalInt = the realm id, slot 0 =
// its global object.
//
// The callable boundary: only primitives and callables cross. A callable
// becomes a wrapped function exotic object (a native function of the realm
// it is wrapped into, slot 0 = [[WrappedTargetFunction]]) whose [[Call]]
// wraps the arguments into the target's realm, calls the target, and wraps
// the result back; any other object is a TypeError, and an abrupt
// completion on the other side becomes a fresh TypeError of the caller's
// realm (a termination still propagates).
//
//   evaluate(sourceText)      PerformShadowRealmEval: an indirect eval in the
//                             shadow realm. Parse/early errors are a
//                             SyntaxError of the caller's realm.
//   importValue(spec, name)   ShadowRealmImportValue: import() in the shadow
//                             realm (its own module map, JSRealm.moduleMapKey),
//                             then the export, wrapped; a rejection becomes a
//                             TypeError through the caller's %ThrowTypeError%.

extension JSRealm {
    /// GetWrappedValue(realm, value).
    func shadowWrappedValue(_ v: JSValue, realm target: Int) throws(JSThrow) -> JSValue {
        guard v.isObject else { return v }
        guard heap.isCallable(v) else {
            throw throwTypeError("Cannot pass a non-callable object across a ShadowRealm boundary")
        }
        return try wrappedFunctionCreate(v, realm: target)
    }

    /// WrappedFunctionCreate(callerRealm, Target), with CopyNameAndLength.
    func wrappedFunctionCreate(_ target: JSValue, realm id: Int) throws(JSThrow) -> JSValue {
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        _ = heap.root(target)
        let saved = realmID
        switchRealm(id)
        let f = nativeClosure(es.wrappedCallFn, [target])
        switchRealm(saved)
        _ = heap.root(f)
        do throws(JSThrow) {
            var len = 0.0
            if try objGetOwnProperty(target, heap.names.length) != nil {
                let tl = try getV(target, heap.names.length)
                if tl.isNumber {
                    let d = tl.numberValue
                    if d == .infinity { len = .infinity } else if d == -.infinity { len = 0 } else { len = max(jsToIntegerOrInfinity(d), 0) }
                }
            }
            _ = heap.defineOwnProperty(f, heap.names.length, .data(.number(len), [.configurable]))
            var nm = try getV(target, heap.names.name)
            if !nm.isString { nm = .string(0) }
            _ = heap.root(nm)
            _ = heap.defineOwnProperty(f, heap.names.name, .data(nm, [.configurable]))
        } catch {
            if heap.termination != nil { throw error }
            exception = .undefined
            throw throwTypeError("Cannot copy the name and length of a wrapped function")
        }
        return f
    }

    /// ValidateShadowRealmObject: the realm id.
    func shadowRealmID(_ o: JSValue, _ method: String) throws(JSThrow) -> Int {
        guard o.isObject, heap.kind(o) == .shadowRealm else {
            throw throwTypeError("ShadowRealm.prototype." + method + " called on incompatible receiver")
        }
        return Int(heap.internalInt(o))
    }
}

func jsInstallShadowRealm(_ realm: JSRealm) {
    let heap = realm.heap
    let es = realm.es

    // [[Call]] of a wrapped function (OrdinaryWrappedFunctionCall). It runs
    // in its own [[Realm]], the caller's realm.
    es.wrappedCallFn = realm.registerNative("", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let depth = h.rootDepth
        defer { h.popRoots(to: depth) }
        let target = h.slot(args.callee, 0)
        let callerRealm = realm.realmID
        let targetRealm = try realm.functionRealm(target)
        var wrapped: [JSValue] = []
        for i in 0..<args.count {
            let w = try realm.shadowWrappedValue(args[i], realm: targetRealm)
            _ = h.root(w)
            wrapped.append(w)
        }
        let wthis = try realm.shadowWrappedValue(args.this, realm: targetRealm)
        _ = h.root(wthis)
        let r: JSValue
        do throws(JSThrow) {
            r = try realm.call(target, this: wthis, args: wrapped)
        } catch {
            if h.termination != nil { throw error }
            realm.exception = .undefined
            throw realm.throwTypeError("A wrapped function threw across a ShadowRealm boundary")
        }
        return try realm.shadowWrappedValue(r, realm: callerRealm)
    }
    // The fulfilment handler of importValue (slot 0: the export name).
    es.shadowImportFulfillFn = realm.registerNative("", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let ns = args[0]
        let name = h.slot(args.callee, 0)
        guard ns.isObject, let k = h.propertyKey(name), try realm.objGetOwnProperty(ns, k) != nil else {
            throw realm.throwTypeError("The module does not export '" + (name.isString ? h.swiftString(name) : "") + "'")
        }
        let v = try realm.getV(ns, k)
        return try realm.shadowWrappedValue(v, realm: realm.realmID)
    }

    let srp = heap.newObject(proto: realm.objectPrototype)
    realm.setIntrinsic(.shadowRealmPrototype, srp)
    let ctor = realm.defineConstructor("ShadowRealm", length: 0, prototype: srp) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        guard args.isConstruct else { throw realm.throwTypeError("Constructor ShadowRealm requires 'new'") }
        let h = realm.heap
        let proto = try realm.prototype(forNewTarget: args.newTarget, default: .shadowRealmPrototype)
        let r = h.root(proto)
        defer { h.popRoots(to: r.slot) }
        let id = try realm.createRealm()
        let o = h.newObject(proto: proto, kind: .shadowRealm)
        h.setInternalInt(o, Int64(id))
        h.setSlots(o, [realm.global(ofRealm: id)])
        return o
    }
    realm.setIntrinsic(.shadowRealmConstructor, ctor)

    realm.defineMethod(srp, "evaluate", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let id = try realm.shadowRealmID(args.this, "evaluate")
        guard args[0].isString else { throw realm.throwTypeError("ShadowRealm.prototype.evaluate: the source must be a string") }
        let callerRealm = realm.realmID
        let depth = h.rootDepth
        defer { h.popRoots(to: depth) }
        let src = h.wtf8Bytes(args[0])
        // PerformShadowRealmEval: parse (a SyntaxError of the caller's realm).
        let closure: JSValue
        do throws(JSThrow) {
            closure = try realm.inRealm(id) { () throws(JSThrow) -> JSValue in
                try realm.compileScriptClosure(src, name: "<ShadowRealm>", eval: true, strict: false)
            }
        } catch {
            if h.termination != nil { throw error }
            var msg = "Invalid source"
            let e = realm.takeException()
            if case .value(let m) = h.getProperty(e, h.names.message), m.isString { msg = h.swiftString(m) }
            throw realm.throwSyntaxError(msg)
        }
        _ = h.root(closure)
        let result: JSValue
        do throws(JSThrow) {
            result = try realm.inRealm(id) { () throws(JSThrow) -> JSValue in
                try realm.call(closure, this: realm.global, args: [])
            }
        } catch {
            if h.termination != nil { throw error }
            let e = realm.takeException()
            var msg = "ShadowRealm.prototype.evaluate: the code threw"
            if e.isObject && h.kind(e) == .error { msg += " " + realm.safeToString(e) }
            throw realm.throwTypeError(msg)
        }
        return try realm.shadowWrappedValue(result, realm: callerRealm)
    }

    realm.defineMethod(srp, "importValue", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let id = try realm.shadowRealmID(args.this, "importValue")
        let depth = h.rootDepth
        defer { h.popRoots(to: depth) }
        let spec = try realm.toStringValue(args[0])
        _ = h.root(spec)
        let exportName = args[1]
        guard exportName.isString else { throw realm.throwTypeError("ShadowRealm.prototype.importValue: the export name must be a string") }
        // ShadowRealmImportValue: import() in the shadow realm.
        let inner = try realm.inRealm(id) { () throws(JSThrow) -> JSValue in
            try realm.dynamicImport(spec, .undefined, phase: JSImportPhase.evaluation, referrer: "")
        }
        _ = h.root(inner)
        let onF = realm.nativeClosure(realm.es.shadowImportFulfillFn, [exportName])
        _ = h.root(onF)
        let p = realm.newPromise()
        _ = h.root(p)
        realm.performPromiseThen(inner, onF, realm.intrinsic(.throwTypeError),
                                 JSCapability(promise: p, resolve: .undefined, reject: .undefined))
        return p
    }

    let tagKey = JSPropertyKey.symbol(heap.symbolsWellKnown.toStringTag.handle)
    _ = heap.defineOwnProperty(srp, tagKey, .data(realm.string("ShadowRealm"), [.configurable]))
}
