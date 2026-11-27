// Uint8Array to and from base64 and hex (uint8array-base64, ES2026):
// Uint8Array.fromBase64 / fromHex and Uint8Array.prototype.toBase64 /
// toHex / setFromBase64 / setFromHex. FromBase64 and FromHex follow the
// spec's algorithms step for step (whitespace skipping, lastChunkHandling
// "loose" / "strict" / "stop-before-partial", maxLength for the set*
// forms, which report { read, written } and write what decoded before an
// error). No user code runs while bytes are read or written.

private let jsB64Chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)

private func jsB64Value(_ c: UInt16) -> Int {
    switch c {
    case 0x41...0x5A: return Int(c) - 0x41
    case 0x61...0x7A: return Int(c) - 0x61 + 26
    case 0x30...0x39: return Int(c) - 0x30 + 52
    case 0x2B: return 62
    case 0x2F: return 63
    default: return -1
    }
}

private func jsB64SkipWhitespace(_ s: [UInt16], _ i: Int) -> Int {
    var k = i
    while k < s.count {
        let c = s[k]
        if c == 0x09 || c == 0x0A || c == 0x0C || c == 0x0D || c == 0x20 { k += 1 } else { break }
    }
    return k
}

private enum JSB64Chunk { case loose, strict, stopBeforePartial }

/// FromBase64: (read, bytes, failed).
private func jsFromBase64(_ s: [UInt16], url: Bool, _ last: JSB64Chunk, maxLength: Int) -> (Int, [UInt8], Bool) {
    if maxLength == 0 { return (0, [], false) }
    var read = 0
    var bytes: [UInt8] = []
    var chunk: [Int] = []
    var index = 0
    let length = s.count
    func decodeChunk(_ c: [Int]) -> [UInt8] {
        let v = c[0] << 18 | c[1] << 12 | c[2] << 6 | c[3]
        return [UInt8(v >> 16), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
    }
    /// DecodeFinalBase64Chunk; nil when strict and the extra bits are set.
    func decodeFinal(_ c: [Int], extraBitsFail: Bool) -> [UInt8]? {
        var full = c
        while full.count < 4 { full.append(0) }
        let b = decodeChunk(full)
        if c.count == 2 {
            if extraBitsFail && b[1] != 0 { return nil }
            return [b[0]]
        }
        if extraBitsFail && b[2] != 0 { return nil }
        return [b[0], b[1]]
    }
    while true {
        index = jsB64SkipWhitespace(s, index)
        if index == length {
            if !chunk.isEmpty {
                switch last {
                case .stopBeforePartial: return (read, bytes, false)
                case .loose:
                    if chunk.count == 1 { return (read, bytes, true) }
                    bytes += decodeFinal(chunk, extraBitsFail: false) ?? []
                case .strict: return (read, bytes, true)
                }
            }
            return (length, bytes, false)
        }
        var c = s[index]
        index += 1
        if c == 0x3D { // =
            if chunk.count < 2 { return (read, bytes, true) }
            index = jsB64SkipWhitespace(s, index)
            if chunk.count == 2 {
                if index == length {
                    if last == .stopBeforePartial { return (read, bytes, false) }
                    return (read, bytes, true)
                }
                if s[index] == 0x3D { index = jsB64SkipWhitespace(s, index + 1) }
            }
            if index < length { return (read, bytes, true) }
            guard let fin = decodeFinal(chunk, extraBitsFail: last == .strict) else { return (read, bytes, true) }
            bytes += fin
            return (length, bytes, false)
        }
        if url {
            if c == 0x2B || c == 0x2F { return (read, bytes, true) }
            if c == 0x2D { c = 0x2B } else if c == 0x5F { c = 0x2F }
        }
        let v = jsB64Value(c)
        if v < 0 { return (read, bytes, true) }
        let remaining = maxLength - bytes.count
        if (remaining == 1 && chunk.count == 2) || (remaining == 2 && chunk.count == 3) {
            return (read, bytes, false)
        }
        chunk.append(v)
        if chunk.count == 4 {
            bytes += decodeChunk(chunk)
            chunk.removeAll()
            read = index
            if bytes.count == maxLength { return (read, bytes, false) }
        }
    }
}

/// FromHex: (read, bytes, failed).
private func jsFromHex(_ s: [UInt16], maxLength: Int) -> (Int, [UInt8], Bool) {
    if s.count % 2 != 0 { return (0, [], true) }
    var read = 0
    var bytes: [UInt8] = []
    while read < s.count && bytes.count < maxLength {
        let a = jsReHex(s[read]), b = jsReHex(s[read + 1])
        if a < 0 || b < 0 { return (read, bytes, true) }
        read += 2
        bytes.append(UInt8(a * 16 + b))
    }
    return (read, bytes, false)
}

extension JSRealm {
    /// ValidateUint8Array then GetUint8ArrayBytes' bounds check: (store,
    /// byteOffset, length).
    fileprivate func b64Uint8View(_ v: JSValue, _ fn: String) throws(JSThrow) -> (Int, Int, Int) {
        guard let i = heap.objectIndex(v), heap.objects[i].kind == .typedArray, heap.typedArrayType(i) == .uint8 else {
            throw throwTypeError("Uint8Array.prototype." + fn + " called on incompatible receiver " + describeForError(v))
        }
        guard let view = heap.typedArrayView(i) else {
            throw throwTypeError("Uint8Array.prototype." + fn + ": the ArrayBuffer is detached or out of bounds")
        }
        return (view.store, view.offset, view.length)
    }

    fileprivate func b64IsUint8Array(_ v: JSValue) -> Bool {
        guard let i = heap.objectIndex(v), heap.objects[i].kind == .typedArray else { return false }
        return heap.typedArrayType(i) == .uint8
    }

    /// GetOptionsObject.
    fileprivate func b64Options(_ v: JSValue) throws(JSThrow) -> JSValue {
        if v.isUndefined { return .undefined }
        guard v.isObject else { throw throwTypeError("options must be an object") }
        return v
    }

    /// The alphabet option: true for "base64url".
    fileprivate func b64Alphabet(_ opts: JSValue) throws(JSThrow) -> Bool {
        if opts.isUndefined { return false }
        let a = try getV(opts, heap.key("alphabet"))
        if a.isUndefined { return false }
        if a.isString {
            if heap.sameValue(a, heap.atom("base64")) { return false }
            if heap.sameValue(a, heap.atom("base64url")) { return true }
        }
        throw throwTypeError("alphabet must be \"base64\" or \"base64url\"")
    }

    fileprivate func b64LastChunk(_ opts: JSValue) throws(JSThrow) -> JSB64Chunk {
        if opts.isUndefined { return .loose }
        let a = try getV(opts, heap.key("lastChunkHandling"))
        if a.isUndefined { return .loose }
        if a.isString {
            if heap.sameValue(a, heap.atom("loose")) { return .loose }
            if heap.sameValue(a, heap.atom("strict")) { return .strict }
            if heap.sameValue(a, heap.atom("stop-before-partial")) { return .stopBeforePartial }
        }
        throw throwTypeError("lastChunkHandling must be \"loose\", \"strict\" or \"stop-before-partial\"")
    }

    fileprivate func b64NewUint8Array(_ bytes: [UInt8]) throws(JSThrow) -> JSValue {
        let ta = try allocateTypedArray(proto: intrinsic(.uint8ArrayPrototype), type: .uint8, length: bytes.count)
        if let i = heap.objectIndex(ta), let view = heap.typedArrayView(i) {
            for (k, b) in bytes.enumerated() { heap.byteStores[view.store][view.offset + k] = b }
        }
        return ta
    }

    /// The { read, written } result of setFromBase64 / setFromHex.
    fileprivate func b64ReadWritten(_ read: Int, _ written: Int) throws(JSThrow) -> JSValue {
        let o = heap.newObject(proto: objectPrototype)
        let r = heap.root(o)
        defer { heap.popRoots(to: r.slot) }
        _ = heap.createDataProperty(o, heap.key("read"), .number(read))
        _ = heap.createDataProperty(o, heap.key("written"), .number(written))
        try jsCheckAlloc()
        return o
    }

    /// Write decoded bytes into a Uint8Array (after the bounds check).
    fileprivate func b64Write(_ into: JSValue, _ bytes: [UInt8]) throws(JSThrow) {
        guard let i = heap.objectIndex(into), let view = heap.typedArrayView(i) else { return }
        for (k, b) in bytes.enumerated() where k < view.length { heap.byteStores[view.store][view.offset + k] = b }
    }
}

func jsInstallUint8ArrayBase64(_ realm: JSRealm) {
    let ctor = realm.intrinsic(.uint8ArrayConstructor)
    let proto = realm.intrinsic(.uint8ArrayPrototype)
    let maxSafe = 9007199254740991

    realm.defineMethod(ctor, "fromBase64", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        guard args[0].isString else { throw realm.throwTypeError("Uint8Array.fromBase64 requires a string") }
        let opts = try realm.b64Options(args[1])
        let url = try realm.b64Alphabet(opts)
        let last = try realm.b64LastChunk(opts)
        let (_, bytes, failed) = jsFromBase64(realm.heap.stringUnits(args[0]), url: url, last, maxLength: maxSafe)
        if failed { throw realm.throwSyntaxError("Uint8Array.fromBase64: invalid base64 string") }
        return try realm.b64NewUint8Array(bytes)
    }
    realm.defineMethod(ctor, "fromHex", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        guard args[0].isString else { throw realm.throwTypeError("Uint8Array.fromHex requires a string") }
        let (_, bytes, failed) = jsFromHex(realm.heap.stringUnits(args[0]), maxLength: maxSafe)
        if failed { throw realm.throwSyntaxError("Uint8Array.fromHex: invalid hex string") }
        return try realm.b64NewUint8Array(bytes)
    }
    realm.defineMethod(proto, "setFromBase64", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let into = args.this
        guard realm.b64IsUint8Array(into) else {
            throw realm.throwTypeError("Uint8Array.prototype.setFromBase64 called on incompatible receiver " + realm.describeForError(into))
        }
        if realm.heap.isImmutableBuffer(realm.heap.slot(into, 0)) {
            throw realm.throwTypeError("Cannot perform Uint8Array.prototype.setFromBase64 on an immutable ArrayBuffer")
        }
        guard args[0].isString else { throw realm.throwTypeError("Uint8Array.prototype.setFromBase64 requires a string") }
        let opts = try realm.b64Options(args[1])
        let url = try realm.b64Alphabet(opts)
        let last = try realm.b64LastChunk(opts)
        let (_, _, byteLength) = try realm.b64Uint8View(into, "setFromBase64")
        let (read, bytes, failed) = jsFromBase64(realm.heap.stringUnits(args[0]), url: url, last, maxLength: byteLength)
        try realm.b64Write(into, bytes)
        if failed { throw realm.throwSyntaxError("Uint8Array.prototype.setFromBase64: invalid base64 string") }
        return try realm.b64ReadWritten(read, bytes.count)
    }
    realm.defineMethod(proto, "setFromHex", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let into = args.this
        guard realm.b64IsUint8Array(into) else {
            throw realm.throwTypeError("Uint8Array.prototype.setFromHex called on incompatible receiver " + realm.describeForError(into))
        }
        if realm.heap.isImmutableBuffer(realm.heap.slot(into, 0)) {
            throw realm.throwTypeError("Cannot perform Uint8Array.prototype.setFromHex on an immutable ArrayBuffer")
        }
        guard args[0].isString else { throw realm.throwTypeError("Uint8Array.prototype.setFromHex requires a string") }
        let (_, _, byteLength) = try realm.b64Uint8View(into, "setFromHex")
        let (read, bytes, failed) = jsFromHex(realm.heap.stringUnits(args[0]), maxLength: byteLength)
        try realm.b64Write(into, bytes)
        if failed { throw realm.throwSyntaxError("Uint8Array.prototype.setFromHex: invalid hex string") }
        return try realm.b64ReadWritten(read, bytes.count)
    }
    realm.defineMethod(proto, "toBase64", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = args.this
        guard realm.b64IsUint8Array(o) else {
            throw realm.throwTypeError("Uint8Array.prototype.toBase64 called on incompatible receiver " + realm.describeForError(o))
        }
        let opts = try realm.b64Options(args[0])
        let url = try realm.b64Alphabet(opts)
        var omitPadding = false
        if !opts.isUndefined { omitPadding = realm.heap.toBoolean(try realm.getV(opts, realm.heap.key("omitPadding"))) }
        let (st, off, len) = try realm.b64Uint8View(o, "toBase64")
        let outLen = (len + 2) / 3 * 4
        if outLen > realm.heap.limits.maxStringLength { throw realm.throwRangeError("Invalid string length") }
        var out: [UInt8] = []
        out.reserveCapacity(outLen)
        var k = 0
        while k < len {
            let b0 = Int(realm.heap.byteStores[st][off + k])
            let b1 = k + 1 < len ? Int(realm.heap.byteStores[st][off + k + 1]) : 0
            let b2 = k + 2 < len ? Int(realm.heap.byteStores[st][off + k + 2]) : 0
            let v = b0 << 16 | b1 << 8 | b2
            var quad = [jsB64Chars[v >> 18], jsB64Chars[(v >> 12) & 63], jsB64Chars[(v >> 6) & 63], jsB64Chars[v & 63]]
            if url {
                for q in 0..<4 { if quad[q] == 0x2B { quad[q] = 0x2D } else if quad[q] == 0x2F { quad[q] = 0x5F } }
            }
            let n = min(3, len - k)
            out.append(quad[0]); out.append(quad[1])
            if n >= 2 { out.append(quad[2]) } else if !omitPadding { out.append(0x3D) }
            if n >= 3 { out.append(quad[3]) } else if !omitPadding { out.append(0x3D) }
            k += 3
        }
        let r = realm.heap.newString(latin1: out)
        try realm.jsCheckAlloc()
        return r
    }
    realm.defineMethod(proto, "toHex", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = args.this
        guard realm.b64IsUint8Array(o) else {
            throw realm.throwTypeError("Uint8Array.prototype.toHex called on incompatible receiver " + realm.describeForError(o))
        }
        let (st, off, len) = try realm.b64Uint8View(o, "toHex")
        if 2 * len > realm.heap.limits.maxStringLength { throw realm.throwRangeError("Invalid string length") }
        let hex = Array("0123456789abcdef".utf8)
        var out: [UInt8] = []
        out.reserveCapacity(2 * len)
        for k in 0..<len {
            let b = realm.heap.byteStores[st][off + k]
            out.append(hex[Int(b >> 4)])
            out.append(hex[Int(b & 15)])
        }
        let r = realm.heap.newString(latin1: out)
        try realm.jsCheckAlloc()
        return r
    }
}
