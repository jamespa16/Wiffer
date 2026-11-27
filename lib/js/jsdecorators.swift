// T12: decorators, auto-accessors and decorator metadata at run time
// (the `decorate` instruction; jscompiler_decorators.swift says what the
// compiler emits around it).
//
// The decoration record D of one class evaluation is an internal object:
//   slot 0  the metadata object (context.metadata, then F[Symbol.metadata])
//   slot 1  the class decorators (an array, or undefined)
//   slot 2  the elements (a list: an internal object whose slots are the
//           entries, in member order)
//   slot 3  static method addInitializer callbacks (list)
//   slot 4  instance method addInitializer callbacks (list)
//   slot 5  class addInitializer callbacks (list)
//   slot 6  the class F as defined (before class decorators)
// An entry E (internalInt = kind | 8 static | 16 private):
//   slot 0  its decorators (array or undefined)
//   slot 1  the key as a value (string or symbol), or the private record
//   slot 2  the home object (prototype or constructor)
//   slot 3  field/accessor initializers returned by the decorators (list)
//   slot 4  field/accessor addInitializer callbacks (list)
//   slot 5  an auto-accessor's storage (a private record of kind field)
//
// Order (as in the proposal and its reference implementations): element
// decorators are evaluated with the elements, in document order; they are
// called after all elements are defined, static methods and accessors
// first, then instance ones, static fields, instance fields, each
// element's decorators innermost (last) first; each replaces the element
// at once. Then the class decorators, the inner class binding (the
// decorated class), static method initializers, static fields and blocks
// (this = the undecorated class), then the class's addInitializer
// callbacks (this = the decorated class). Instance method initializers
// run when an instance is initialized, before its fields; a field's own
// callbacks run right after it is defined.
//
// Symbol.metadata: every class with at least one decorator gets
// F[Symbol.metadata] (writable false, enumerable false, configurable),
// an object whose prototype is the superclass's Symbol.metadata (or null).
// Classes without decorators are left alone.
//
// Decorators are called from Swift (like any native's callback), with the
// usual native depth limit; no JS-to-JS recursion is added.

enum JSDecoratorNative {
    static let accessorGet = 0, accessorSet = 1, addInitializer = 2
    static let accessGet = 3, accessSet = 4, accessHas = 5
    static let count = 6
}

func jsInstallDecorators(_ realm: JSRealm) {
    let base = realm.registerNative("get", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.decoAccessorGet(args.this, realm.heap.slot(args.callee, 0))
    }
    _ = realm.registerNative("set", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.decoAccessorSet(args.this, realm.heap.slot(args.callee, 0), args[0])
        return .undefined
    }
    _ = realm.registerNative("addInitializer", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let state = h.slot(args.callee, 0)
        if h.internalInt(state) != 0 {
            throw realm.throwTypeError("addInitializer cannot be called after decoration has finished")
        }
        let f = args[0]
        if !h.isCallable(f) { throw realm.throwTypeError("addInitializer: the initializer is not a function") }
        if !h.decoAppend(h.slot(args.callee, 1), f) { throw JSThrow() }
        return .undefined
    }
    _ = realm.registerNative("get", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let k = h.slot(args.callee, 0)
        if h.slot(args.callee, 1).isTrue {
            return try realm.decoAccessorGet(args[0], k)
        }
        return try realm.getV(args[0], try realm.toPropertyKey(k))
    }
    _ = realm.registerNative("set", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let k = h.slot(args.callee, 0)
        if h.slot(args.callee, 1).isTrue {
            try realm.decoAccessorSet(args[0], k, args[1])
        } else {
            try realm.setV(args[0], try realm.toPropertyKey(k), args[1], strict: true)
        }
        return .undefined
    }
    _ = realm.registerNative("has", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let h = realm.heap
        let o = args[0]
        guard o.isObject else { throw realm.throwTypeError("access.has: the argument is not an object") }
        let k = h.slot(args.callee, 0)
        if h.slot(args.callee, 1).isTrue { return .bool(try realm.privateHas(o, k)) }
        return .bool(try realm.objHas(o, try realm.toPropertyKey(k)))
    }
    realm.es.decoratorFnBase = base
}

extension JSValue {
    fileprivate var isTrue: Bool { isBool && boolValue }
}

extension JSHeap {
    /// Append to a list (an internal object's slots); false if refused.
    func decoAppend(_ list: JSValue, _ v: JSValue) -> Bool {
        guard let i = objectIndex(list), noteGrowth(8) else { return false }
        objects[i].slots.append(v)
        return true
    }

    func decoList() -> JSValue {
        newObject(proto: .null, kind: .internalObject)
    }
}

extension JSRealm {
    // MARK: Private-name reads for accessors and access objects

    /// PrivateGet(o, rec), calling a private getter.
    func decoAccessorGet(_ o: JSValue, _ rec: JSValue) throws(JSThrow) -> JSValue {
        switch try privateGet(o, rec) {
        case .value(let v): return v
        case .getter(let g): return try call(g, this: o, args: [])
        case .exotic: throw throwTypeError("invalid private access")
        }
    }

    /// PrivateSet(o, rec, v), calling a private setter.
    func decoAccessorSet(_ o: JSValue, _ rec: JSValue, _ v: JSValue) throws(JSThrow) {
        if let st = try privateSet(o, rec, v) { _ = try call(st, this: o, args: [v]) }
    }

    // MARK: The instruction

    func decorateStep(_ sub: UInt8, _ aux: Int) throws(JSThrow) {
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        switch sub {
        case JSDecorateOp.begin:
            let d = heap.newObject(proto: .null, kind: .internalObject)
            _ = heap.root(d)
            var slots: [JSValue] = [.null, stack[sp - 1]]
            for _ in 0..<4 {
                let l = heap.decoList()
                _ = heap.root(l)
                slots.append(l)
            }
            slots.append(.undefined)
            if !heap.setSlots(d, slots) { throw JSThrow() }
            stack[sp - 1] = d
        case JSDecorateOp.classCreated:
            let ctor = stack[sp - 2], d = stack[sp - 1]
            heap.setSlot(d, 6, ctor)
            var parent: JSValue = .null
            if aux & 1 != 0 {
                let sup = heap.getPrototypeOf(ctor)
                if sup.isObject && sup != functionPrototype {
                    let pm = try getV(sup, .symbol(heap.symbolsWellKnown.metadata.handle))
                    if pm.isObject { parent = pm }
                }
            }
            let md = heap.newObject(proto: parent)
            heap.setSlot(d, 0, md)
            sp -= 2
        case JSDecorateOp.element:
            let d = stack[sp - 4], home = stack[sp - 3], decs = stack[sp - 2], key = stack[sp - 1]
            let isPrivate = aux & 16 != 0
            var name = key
            if !isPrivate {
                let k = try toPropertyKey(key)
                name = heap.keyValue(k)
                _ = heap.root(name)
            }
            let e = heap.newObject(proto: .null, kind: .internalObject)
            _ = heap.root(e)
            let inits = heap.decoList()
            _ = heap.root(inits)
            let extra = heap.decoList()
            _ = heap.root(extra)
            if !heap.setSlots(e, [decs, name, home, inits, extra, .undefined]) { throw JSThrow() }
            heap.setInternalInt(e, Int64(aux))
            if !heap.decoAppend(heap.slot(d, 2), e) { throw JSThrow() }
            if aux & 7 == JSDecoratedKind.accessor { try defineAutoAccessor(e, home: home, name: name, isPrivate: isPrivate) }
            stack[sp - 4] = key
            sp -= 3
        case JSDecorateOp.apply:
            try applyElementDecorators(stack[sp - 1])
            sp -= 1
        case JSDecorateOp.applyClass:
            stack[sp - 3] = try applyClassDecorators(stack[sp - 3], stack[sp - 2], name: stack[sp - 1],
                                                     defineMetadata: aux & 1 != 0)
            sp -= 2
        case JSDecorateOp.getClass:
            stack[sp - 1] = heap.slot(stack[sp - 1], 6)
        case JSDecorateOp.runExtra:
            let receiver = stack[sp - 2], d = stack[sp - 1]
            try runInitializers(heap.slot(d, aux == 0 ? 3 : aux == 1 ? 4 : 5), receiver)
            sp -= 2
        case JSDecorateOp.fieldInit:
            let e = decoEntry(stack[sp - 1], aux)
            let list = heap.slot(e, 3)
            var i = 0
            while i < heap.slotCount(list) {
                stack[sp - 3] = try call(heap.slot(list, i), this: stack[sp - 2], args: [stack[sp - 3]])
                i += 1
            }
            sp -= 2
        case JSDecorateOp.fieldExtra:
            let e = decoEntry(stack[sp - 1], aux)
            try runInitializers(heap.slot(e, 4), stack[sp - 2])
            sp -= 2
        case JSDecorateOp.storage:
            stack[sp - 1] = heap.slot(decoEntry(stack[sp - 1], aux), 5)
        default:
            throw throwTypeError("bad decorate step")
        }
    }

    func decoEntry(_ d: JSValue, _ i: Int) -> JSValue { heap.slot(heap.slot(d, 2), i) }

    func runInitializers(_ list: JSValue, _ receiver: JSValue) throws(JSThrow) {
        var i = 0
        while i < heap.slotCount(list) {
            _ = try call(heap.slot(list, i), this: receiver, args: [])
            i += 1
        }
    }

    /// The display name of an element (a private record's "#x", or the key).
    func decoNameValue(_ name: JSValue, isPrivate: Bool) -> JSValue {
        isPrivate ? string(privateDescription(name)) : name
    }

    /// An auto-accessor: a private storage record and a getter/setter pair
    /// on the home object (public) or in the private record.
    func defineAutoAccessor(_ e: JSValue, home: JSValue, name: JSValue, isPrivate: Bool) throws(JSThrow) {
        let base = es.decoratorFnBase
        let desc = decoNameValue(name, isPrivate: isPrivate)
        _ = heap.root(desc)
        let storage = newPrivateRecord(desc, kind: JSPrivateKind.field)
        _ = heap.root(storage)
        heap.setSlot(e, 5, storage)
        let g = nativeClosure(base + JSDecoratorNative.accessorGet, [storage])
        _ = heap.root(g)
        let s = nativeClosure(base + JSDecoratorNative.accessorSet, [storage])
        _ = heap.root(s)
        if isPrivate {
            let nm = privateDescription(name)
            _ = heap.defineOwnProperty(g, heap.names.name, .data(string("get " + nm), [.configurable]))
            _ = heap.defineOwnProperty(s, heap.names.name, .data(string("set " + nm), [.configurable]))
            heap.setSlot(name, 1, g)
            heap.setSlot(name, 2, s)
        } else {
            let k = try toPropertyKey(name)
            setFunctionKeyName(g, k, prefix: "get ")
            setFunctionKeyName(s, k, prefix: "set ")
            if !(try objDefineOwnProperty(home, k, .accessor(get: g, set: s, [.configurable]))) {
                throw throwTypeError("Cannot redefine property: " + keyDisplay(k))
            }
        }
    }

    // MARK: Element decorators

    func applyElementDecorators(_ d: JSValue) throws(JSThrow) {
        let entries = heap.slot(d, 2)
        let n = heap.slotCount(entries)
        // Static methods/accessors, instance ones, static fields, instance fields.
        for pass in 0..<4 {
            let wantStatic = pass == 0 || pass == 2
            let wantField = pass >= 2
            var i = 0
            while i < n {
                let e = heap.slot(entries, i)
                let aux = Int(heap.internalInt(e))
                let isStatic = aux & 8 != 0, isField = aux & 7 == JSDecoratedKind.field
                if isStatic == wantStatic && isField == wantField { try decorateElement(d, e) }
                i += 1
            }
        }
    }

    func decorateElement(_ d: JSValue, _ e: JSValue) throws(JSThrow) {
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let decs = heap.slot(e, 0)
        guard decs.isObject else { return }
        let aux = Int(heap.internalInt(e))
        let kind = aux & 7, isStatic = aux & 8 != 0, isPrivate = aux & 16 != 0
        let name = heap.slot(e, 1), home = heap.slot(e, 2)
        let k: JSPropertyKey? = isPrivate ? nil : try toPropertyKey(name)
        // The current value(s).
        var value: JSValue = .undefined, getter: JSValue = .undefined, setter: JSValue = .undefined
        switch kind {
        case JSDecoratedKind.method, JSDecoratedKind.getter, JSDecoratedKind.setter, JSDecoratedKind.accessor:
            if isPrivate {
                if kind == JSDecoratedKind.method { value = heap.slot(name, 1) }
                getter = heap.slot(name, 1); setter = heap.slot(name, 2)
            } else if let k = k, let p = try objGetOwnProperty(home, k) {
                value = p.value; getter = p.getter; setter = p.setter
            }
            if kind == JSDecoratedKind.getter { value = getter }
            if kind == JSDecoratedKind.setter { value = setter }
        default: break
        }
        let vr = heap.rootDepth
        _ = heap.root(value); _ = heap.root(getter); _ = heap.root(setter)
        let extraTarget: JSValue
        switch kind {
        case JSDecoratedKind.field, JSDecoratedKind.accessor: extraTarget = heap.slot(e, 4)
        default: extraTarget = heap.slot(d, isStatic ? 3 : 4)
        }
        let count = Int(heap.arrayLength(decs))
        var i = count - 1
        while i >= 0 {
            var dec: JSValue = .undefined
            if case .value(let v) = heap.getProperty(decs, .index(UInt32(i))) { dec = v }
            let state = heap.newObject(proto: .null, kind: .internalObject)
            _ = heap.root(state)
            let ctx = try decoratorContext(kind: kind, name: name, isStatic: isStatic, isPrivate: isPrivate,
                                           state: state, extraTarget: extraTarget, metadata: heap.slot(d, 0))
            _ = heap.root(ctx)
            var arg = value
            if kind == JSDecoratedKind.accessor {
                arg = heap.newObject(proto: objectPrototype)
                _ = heap.root(arg)
                _ = heap.createDataProperty(arg, heap.key("get"), getter)
                _ = heap.createDataProperty(arg, heap.key("set"), setter)
            }
            if !heap.isCallable(dec) { throw throwTypeError("a decorator must be a function") }
            let r = try call(dec, this: .undefined, args: [arg, ctx])
            heap.setInternalInt(state, 1)
            _ = heap.root(r)
            switch kind {
            case JSDecoratedKind.field:
                if !r.isUndefined {
                    if !heap.isCallable(r) { throw throwTypeError("a field decorator must return a function or undefined") }
                    if !heap.decoAppend(heap.slot(e, 3), r) { throw JSThrow() }
                }
            case JSDecoratedKind.accessor:
                if !r.isUndefined {
                    guard r.isObject else { throw throwTypeError("an accessor decorator must return an object or undefined") }
                    let g = try getV(r, heap.key("get"))
                    if !g.isUndefined {
                        if !heap.isCallable(g) { throw throwTypeError("accessor decorator: get is not a function") }
                        getter = g; _ = heap.root(g)
                    }
                    let s = try getV(r, heap.key("set"))
                    if !s.isUndefined {
                        if !heap.isCallable(s) { throw throwTypeError("accessor decorator: set is not a function") }
                        setter = s; _ = heap.root(s)
                    }
                    let ini = try getV(r, heap.key("init"))
                    if !ini.isUndefined {
                        if !heap.isCallable(ini) { throw throwTypeError("accessor decorator: init is not a function") }
                        if !heap.decoAppend(heap.slot(e, 3), ini) { throw JSThrow() }
                    }
                }
            default:
                if !r.isUndefined {
                    if !heap.isCallable(r) { throw throwTypeError("a method decorator must return a function or undefined") }
                    value = r
                }
            }
            i -= 1
        }
        // Replace the element.
        switch kind {
        case JSDecoratedKind.field: return
        case JSDecoratedKind.method:
            if isPrivate { heap.setSlot(name, 1, value); break }
            try decoRedefine(home, k, JSPropertyDescriptor(value: value))
        case JSDecoratedKind.getter:
            if isPrivate { heap.setSlot(name, 1, value); break }
            try decoRedefine(home, k, JSPropertyDescriptor(getter: value))
        case JSDecoratedKind.setter:
            if isPrivate { heap.setSlot(name, 2, value); break }
            try decoRedefine(home, k, JSPropertyDescriptor(setter: value))
        default:
            if isPrivate { heap.setSlot(name, 1, getter); heap.setSlot(name, 2, setter); break }
            try decoRedefine(home, k, JSPropertyDescriptor(getter: getter, setter: setter))
        }
        heap.popRoots(to: vr)
    }

    func decoRedefine(_ home: JSValue, _ k: JSPropertyKey?, _ desc: JSPropertyDescriptor) throws(JSThrow) {
        guard let k = k else { return }
        if !(try objDefineOwnProperty(home, k, desc)) { throw throwTypeError("Cannot redefine property: " + keyDisplay(k)) }
    }

    /// The context object passed to a decorator.
    func decoratorContext(kind: Int, name: JSValue, isStatic: Bool, isPrivate: Bool, state: JSValue,
                          extraTarget: JSValue, metadata: JSValue) throws(JSThrow) -> JSValue {
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let base = es.decoratorFnBase
        let ctx = heap.newObject(proto: objectPrototype)
        _ = heap.root(ctx)
        let kindName: String
        switch kind {
        case JSDecoratedKind.method: kindName = "method"
        case JSDecoratedKind.getter: kindName = "getter"
        case JSDecoratedKind.setter: kindName = "setter"
        case JSDecoratedKind.field: kindName = "field"
        case JSDecoratedKind.accessor: kindName = "accessor"
        default: kindName = "class"
        }
        let kv = string(kindName)
        _ = heap.root(kv)
        _ = heap.createDataProperty(ctx, heap.key("kind"), kv)
        let nm = decoNameValue(name, isPrivate: isPrivate)
        _ = heap.root(nm)
        _ = heap.createDataProperty(ctx, heap.names.name, nm)
        if kind != 0 {
            let access = heap.newObject(proto: objectPrototype)
            _ = heap.root(access)
            let pv: JSValue = .bool(isPrivate)
            if kind != JSDecoratedKind.setter {
                let f = nativeClosure(base + JSDecoratorNative.accessGet, [name, pv])
                _ = heap.root(f)
                _ = heap.createDataProperty(access, heap.key("get"), f)
            }
            if kind != JSDecoratedKind.method && kind != JSDecoratedKind.getter {
                let f = nativeClosure(base + JSDecoratorNative.accessSet, [name, pv])
                _ = heap.root(f)
                _ = heap.createDataProperty(access, heap.key("set"), f)
            }
            let hf = nativeClosure(base + JSDecoratorNative.accessHas, [name, pv])
            _ = heap.root(hf)
            _ = heap.createDataProperty(access, heap.key("has"), hf)
            _ = heap.createDataProperty(ctx, heap.key("access"), access)
            _ = heap.createDataProperty(ctx, heap.key("static"), .bool(isStatic))
            _ = heap.createDataProperty(ctx, heap.key("private"), pv)
        }
        let ai = nativeClosure(base + JSDecoratorNative.addInitializer, [state, extraTarget])
        _ = heap.root(ai)
        _ = heap.createDataProperty(ctx, heap.key("addInitializer"), ai)
        _ = heap.createDataProperty(ctx, heap.key("metadata"), metadata)
        return ctx
    }

    // MARK: Class decorators

    func applyClassDecorators(_ f: JSValue, _ d: JSValue, name: JSValue, defineMetadata: Bool) throws(JSThrow) -> JSValue {
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let md = heap.slot(d, 0)
        if defineMetadata {
            let k = JSPropertyKey.symbol(heap.symbolsWellKnown.metadata.handle)
            if !(try objDefineOwnProperty(f, k, JSPropertyDescriptor(value: md, writable: false, enumerable: false, configurable: true))) {
                throw throwTypeError("Cannot define Symbol.metadata")
            }
        }
        let decs = heap.slot(d, 1)
        guard decs.isObject else { return f }
        var value = f
        var i = Int(heap.arrayLength(decs)) - 1
        while i >= 0 {
            var dec: JSValue = .undefined
            if case .value(let v) = heap.getProperty(decs, .index(UInt32(i))) { dec = v }
            let state = heap.newObject(proto: .null, kind: .internalObject)
            _ = heap.root(state)
            let ctx = try decoratorContext(kind: 0, name: name, isStatic: false, isPrivate: false, state: state,
                                           extraTarget: heap.slot(d, 5), metadata: md)
            _ = heap.root(ctx)
            if !heap.isCallable(dec) { throw throwTypeError("a decorator must be a function") }
            let r = try call(dec, this: .undefined, args: [value, ctx])
            heap.setInternalInt(state, 1)
            if !r.isUndefined {
                if !heap.isCallable(r) { throw throwTypeError("a class decorator must return a function or undefined") }
                value = r
                _ = heap.root(value)
            }
            i -= 1
        }
        return value
    }
}
