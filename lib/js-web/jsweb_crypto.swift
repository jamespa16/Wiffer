// self.crypto (WebCrypto's Crypto interface minus `subtle`): getRandomValues
// and randomUUID. The bytes come from `JSWebNetwork.random`, which the
// embedder points at the OS (the browser: Random.bytes, the kernel DRBG).

final class JSWebCrypto {}

/// Deterministic fallback for `JSWebNetwork.random` (host tests only: the
/// browser program always replaces it with the OS generator).
var jswebFallbackState: UInt64 = 0x9e3779b97f4a7c15

func jswebFallbackRandom(_ n: Int) -> [UInt8] {
    var out: [UInt8] = []
    out.reserveCapacity(n)
    while out.count < n {
        jswebFallbackState = jswebFallbackState &+ 0x9e3779b97f4a7c15
        var z = jswebFallbackState
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        z ^= z >> 31
        var k = 0
        while k < 8 && out.count < n { out.append(UInt8(truncatingIfNeeded: z >> UInt64(k * 8))); k += 1 }
    }
    return out
}

extension JSWeb {
    /// `count` random bytes (exactly; a short or failed source is padded).
    func randomBytes(_ count: Int) -> [UInt8] {
        var r = network.random(count)
        if r.count < count { r += jswebFallbackRandom(count - r.count) }
        if r.count > count { r.removeLast(r.count - count) }
        return r
    }

    func installCrypto() {
        let web = self
        cryptoObject = JSWebCrypto()
        cryptoClass = JSHostClass<JSWebCrypto>(realm: realm, name: "Crypto")
        cryptoClass.define(methods: [
            JSHostMethod("getRandomValues", 1) { (realm: JSRealm, c: JSWebCrypto, args: JSArgs) throws(JSThrow) -> JSValue in
                let a = args[0]
                guard a.isObject, web.heap.kind(a) == .typedArray, let i = web.heap.objectIndex(a) else {
                    throw web.b.throwDOM("TypeMismatchError", "Failed to execute 'getRandomValues' on 'Crypto': The provided value is not an integer-typed ArrayBufferView.")
                }
                switch web.heap.typedArrayType(i) {
                case .float32, .float64, .float16:
                    throw web.b.throwDOM("TypeMismatchError", "Failed to execute 'getRandomValues' on 'Crypto': The provided ArrayBufferView is of type '" + web.heap.typedArrayType(i).name + "', which is not an integer array type.")
                default: break
                }
                guard let view = web.heap.typedArrayView(i) else { return a }
                let bytes = view.length * view.type.size
                if bytes > 65536 {
                    throw web.b.throwDOM("QuotaExceededError", "Failed to execute 'getRandomValues' on 'Crypto': The ArrayBufferView's byte length (" + String(bytes) + ") exceeds the number of bytes of entropy available via this API (65536).")
                }
                web.heap.writeStoreBytes(view.store, at: view.offset, web.randomBytes(bytes))
                return a
            },
            JSHostMethod("randomUUID", 0) { (realm: JSRealm, c: JSWebCrypto, args: JSArgs) throws(JSThrow) -> JSValue in
                var b = web.randomBytes(16)
                b[6] = (b[6] & 0x0f) | 0x40
                b[8] = (b[8] & 0x3f) | 0x80
                let hex = Array("0123456789abcdef".utf8)
                var s: [UInt8] = []
                for (k, x) in b.enumerated() {
                    if k == 4 || k == 6 || k == 8 || k == 10 { s.append(0x2d) }
                    s.append(hex[Int(x >> 4)])
                    s.append(hex[Int(x & 15)])
                }
                return web.js(String(decoding: s, as: UTF8.self))
            },
        ])
        cryptoClass.exposeConstructor(length: 0)
        setToStringTag(cryptoClass.prototype, "Crypto")
        let obj = cryptoObject!
        realm.defineGetter(realm.global, "crypto", setter: nil) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            web.cryptoClass.wrap(obj)
        }
    }
}
