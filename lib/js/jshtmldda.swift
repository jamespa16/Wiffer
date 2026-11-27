// T12: objects with the [[IsHTMLDDA]] internal slot (ECMA-262 B.3.6), the
// web's `document.all`. Such an object is an ordinary callable object whose
// cell has isHTMLDDA set; three operations look at the bit:
//
//   typeof        "undefined"              (JSHeap.typeOf)
//   ToBoolean     false                    (JSHeap.toBoolean)
//   ==, !=        equal to null/undefined  (JSRealm.looseEquals)
//
// Everything else treats it as the object it is: `??`, `?.`, default
// parameters and destructuring defaults compare with undefined/null
// exactly, GetMethod returns it (and calls it), strict equality and
// SameValue see an object. The checks cost nothing for primitives; for an
// object, ToBoolean and typeof read one byte of the cell they already
// touch.

extension JSHeap {
    /// Whether v is an object with the [[IsHTMLDDA]] slot.
    @inline(__always) public func isHTMLDDA(_ v: JSValue) -> Bool {
        guard let i = objectIndex(v) else { return false }
        return objects[i].isHTMLDDA
    }

    /// Give an object the [[IsHTMLDDA]] slot (the object should be
    /// callable: the spec's only such object is).
    public func setHTMLDDA(_ o: JSValue) {
        guard let i = objectIndex(o) else { return }
        objects[i].isHTMLDDA = true
    }
}

extension JSRealm {
    /// A new [[IsHTMLDDA]] object: callable, and a call returns `result`
    /// (test262's `$262.IsHTMLDDA` returns null for no arguments or "").
    /// proto defaults to %Object.prototype%. A host that wants a different
    /// call behaviour (document.all(name)) passes `call`.
    public func newHTMLDDA(proto: JSValue? = nil, call: JSNativeFunction? = nil) -> JSValue {
        let idx: Int
        if let c = call {
            idx = registerNative("", length: 0, c)
        } else {
            idx = registerNative("", length: 0) { (_: JSRealm, _: JSArgs) throws(JSThrow) -> JSValue in .null }
        }
        let o = heap.newObject(proto: proto ?? objectPrototype, kind: .nativeFunction,
                               flags: [.extensible, .callable])
        heap.setInternalInt(o, Int64(idx))
        heap.setHTMLDDA(o)
        return o
    }
}
