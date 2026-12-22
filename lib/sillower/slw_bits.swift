// Bit patterns over a type's storage: spare bits, extra inhabitants, enum tags.

/// `count` bits, bit 0 the lowest of the first byte. Words above the last one that
/// has a set bit are not stored, so a big array of mostly clear bits is small.
struct SlwBits: Equatable {
    private(set) var count: Int
    private(set) var words: [UInt64] = []

    init(count: Int = 0) { self.count = count }

    init(count: Int, _ value: UInt64) {
        self.count = count
        words = [count < 64 ? value & ((1 << UInt64(count)) &- 1) : value]
        trim()
    }

    static func ones(_ n: Int) -> SlwBits {
        var b = SlwBits()
        b.append(n, set: true)
        return b
    }

    private mutating func trim() { while words.last == 0 { words.removeLast() } }

    var isZero: Bool { words.isEmpty }
    var ones: Int { words.reduce(0) { $0 + $1.nonzeroBitCount } }

    subscript(i: Int) -> Bool {
        let w = i >> 6
        return w < words.count && words[w] >> UInt64(i & 63) & 1 != 0
    }

    mutating func set(_ i: Int) {
        let w = i >> 6
        while words.count <= w { words.append(0) }
        words[w] |= 1 << UInt64(i & 63)
        if i >= count { count = i + 1 }
    }

    /// Up to 64 bits from `at`; those beyond the end are clear.
    func extract(_ at: Int, _ width: Int) -> UInt64 {
        let w = at >> 6, s = UInt64(at & 63)
        var v = w < words.count ? words[w] >> s : 0
        if s != 0 && w + 1 < words.count { v |= words[w + 1] << (64 - s) }
        return width < 64 ? v & ((1 << UInt64(width)) &- 1) : v
    }

    /// Clear bits to a length; does nothing if it is that long already.
    mutating func pad(to n: Int) { if n > count { count = n } }
    mutating func truncate(to n: Int) {
        if n >= count { return }
        count = n
        if words.count > (n + 63) >> 6 { words.removeLast(words.count - (n + 63) >> 6) }
        if n & 63 != 0 && words.count == n >> 6 + 1 { words[n >> 6] &= (1 << UInt64(n & 63)) - 1 }
        trim()
    }

    mutating func append(_ n: Int, set on: Bool) {
        if !on || n <= 0 { count += max(n, 0); return }
        let end = count + n
        while words.count < (end + 63) >> 6 { words.append(0) }
        var i = count
        while i < end {
            let s = i & 63, k = min(64 - s, end - i)
            words[i >> 6] |= (k == 64 ? ~0 : (1 << UInt64(k)) - 1) << UInt64(s)
            i += k
        }
        count = end
    }

    mutating func append(_ b: SlwBits) {
        let s = UInt64(count & 63), at = count >> 6
        if !b.words.isEmpty {
            while words.count < at + b.words.count + 1 { words.append(0) }
            for (i, w) in b.words.enumerated() {
                words[at + i] |= w << s
                if s != 0 { words[at + i + 1] |= w >> (64 - s) }
            }
            trim()
        }
        count += b.count
    }

    /// As upstream's applyFixedSpareBitsMask: what is beyond the end of the shorter one
    /// counts as spare in it.
    mutating func intersectSpare(_ b: SlwBits) {
        var b = b
        if b.count < count { b.append(count - b.count, set: true) }
        if count < b.count { append(b.count - count, set: true) }
        if words.count > b.words.count { words.removeLast(words.count - b.words.count) }
        for i in words.indices { words[i] &= b.words[i] }
        trim()
    }

    mutating func subtract(_ b: SlwBits) {
        for i in words.indices where i < b.words.count { words[i] &= ~b.words[i] }
        trim()
    }
    mutating func formUnion(_ b: SlwBits) {
        while words.count < b.words.count { words.append(0) }
        for i in b.words.indices { words[i] |= b.words[i] }
        count = max(count, b.count)
    }

    /// Puts the bits of `value` into the set (`into: true`) or clear positions, from the
    /// lowest; bits for which there is no place are lost.
    func scatter(_ value: UInt64, into on: Bool = true) -> SlwBits {
        var r = SlwBits(count: count), v = value, i = 0
        while v != 0 && i < count {
            if self[i] == on {
                if v & 1 != 0 { r.set(i) }
                v >>= 1
            }
            i += 1
        }
        return r
    }

    /// The positions of the first `n` bits that are set (or clear).
    func positions(_ n: Int, set on: Bool) -> [Int] {
        var r: [Int] = [], i = 0
        while r.count < n && i < count {
            if self[i] == on { r.append(i) }
            i += 1
        }
        return r
    }

    /// Only the `n` highest set bits.
    func highest(_ n: Int) -> SlwBits {
        var r = SlwBits(count: count), left = n
        var w = words.count - 1
        while w >= 0 && left > 0 {
            var x = words[w]
            while x != 0 && left > 0 {
                let b = 63 - x.leadingZeroBitCount
                r.set(w * 64 + b)
                x &= ~(1 << UInt64(b))
                left -= 1
            }
            w -= 1
        }
        return r
    }

    /// Hexadecimal bytes from the first, for messages and comparisons.
    var hex: String {
        let digits = Array("0123456789abcdef".utf8)
        var out: [UInt8] = []
        for i in 0 ..< (count + 7) / 8 {
            let b = Int(extract(i * 8, 8))
            out.append(digits[b >> 4]); out.append(digits[b & 15])
        }
        return String(decoding: out, as: UTF8.self)
    }
}
