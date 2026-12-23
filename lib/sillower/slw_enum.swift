// How an enum is stored: upstream's EnumImplStrategy.

final class SlwEnum {
    enum Strategy: UInt8 {
        /// At most one case: its payload, no tag.
        case singleton
        /// An integer, the case's number.
        case noPayload
        /// One payload. The other cases are its extra inhabitants, or in extra bits.
        case single
        /// The tag is in bits that no payload uses, and in extra bits.
        case multi
    }

    let strategy: Strategy
    /// By declaration order; nil: a case without payload.
    let payloads: [SlwLayout?]
    /// For each case its number among those with a payload, or among those without.
    let number: [Int]
    let payloadCount: Int, emptyCount: Int
    let payloadSize: Int, align: Int
    /// Bits of the tag behind the payload; for `noPayload` the bits that are used.
    let extraTagBits: Int
    let extraTagBytes: Int
    /// `single`: how many empty cases are extra inhabitants.
    let inhabitantTags: Int
    /// `multi`: spare in all payloads; and those of them that hold the low bits of the tag.
    let commonSpare: SlwBits
    let tagBits: SlwBits
    /// `multi`: how many tags the empty cases take.
    let emptyTags: Int

    var size: Int { payloadSize + extraTagBytes }

    /// `multi`: whether a payload can have bits set that this takes to be clear. Not only
    /// those of the tag: all that are spare are cleared when the payload is taken out.
    var usesHighBits: Bool {
        payloads.contains { p in
            guard var rest = p?.high, !rest.isZero else { return false }
            let all = rest
            rest.subtract(commonSpare)
            return rest != all
        }
    }

    /// Bits needed to tell n values apart: Log2_32(n - 1) + 1.
    static func bits(_ n: Int) -> Int { n <= 1 ? 0 : 64 - (n - 1).leadingZeroBitCount }
    static func bytes(_ bits: Int) -> Int { bits == 0 ? 0 : bits <= 8 ? 1 : bits <= 16 ? 2 : 4 }

    init(_ cases: [SlwLayout?], optimize: Bool) throws(SlwError) {
        payloads = cases
        if cases.count > 1 << 20 { throw SlwError("an enum has too many cases") }
        var number: [Int] = [], p = 0, e = 0
        for c in cases { if c != nil { number.append(p); p += 1 } else { number.append(e); e += 1 } }
        self.number = number
        payloadCount = p; emptyCount = e
        var size = 0, align = 1
        for case let c? in cases { size = max(size, c.size); align = max(align, c.align) }
        self.align = align

        if cases.count <= 1 {
            strategy = .singleton
            payloadSize = size
            extraTagBits = 0; extraTagBytes = 0; inhabitantTags = 0; emptyTags = 0
            commonSpare = SlwBits(); tagBits = SlwBits()
            return
        }
        if p == 0 {
            strategy = .noPayload
            payloadSize = 0
            extraTagBits = SlwEnum.bits(e)
            extraTagBytes = SlwEnum.bytes(extraTagBits)
            inhabitantTags = 0; emptyTags = 0
            commonSpare = SlwBits(); tagBits = SlwBits()
            return
        }
        payloadSize = size
        if p == 1 {
            strategy = .single
            var x = 0
            for case let c? in cases { x = min(e, c.xiCount) }
            inhabitantTags = x
            emptyTags = 0
            commonSpare = SlwBits(); tagBits = SlwBits()
            let rest = e - x
            if rest == 0 { extraTagBits = 0 } else if size >= 4 { extraTagBits = 1 } else {
                let perTag = 1 << (size * 8)
                extraTagBits = SlwEnum.bits((rest + perTag - 1) / perTag + 1)
            }
            extraTagBytes = SlwEnum.bytes(extraTagBits)
            return
        }
        strategy = .multi
        inhabitantTags = 0
        var common = SlwBits()
        if optimize {
            var first = true
            for case let c? in cases {
                if first { common = c.spare; first = false } else { common.intersectSpare(c.spare) }
            }
            if common.count < size * 8 { common.append(size * 8 - common.count, set: true) }
        } else { common = SlwBits(count: size * 8) }
        commonSpare = common
        let spareCount = common.ones, used = size * 8 - spareCount
        if e == 0 { emptyTags = 0 } else if used >= 32 { emptyTags = 1 } else { emptyTags = (e + (1 << used) - 1) >> used }
        let tags = p + emptyTags, need = SlwEnum.bits(tags)
        extraTagBits = max(0, need - spareCount)
        extraTagBytes = SlwEnum.bytes(extraTagBits)
        tagBits = need >= spareCount ? common : common.highest(need)
    }

    func layout() throws(SlwError) -> SlwLayout {
        var spare = SlwBits(), xi = 0
        switch strategy {
        case .singleton:
            if let p = payloads.first ?? nil {
                return SlwLayout(.enumeration(self), size: p.size, align: p.align, spare: p.spare, xiCount: p.xiCount, .field(SlwField(offset: 0, layout: p)))
            }
            return SlwLayout(.enumeration(self), size: 0, align: 1, spare: SlwBits())
        case .noPayload:
            spare.append(extraTagBits, set: false)
            spare.append(extraTagBytes * 8 - extraTagBits, set: true)
            xi = min(1 << (extraTagBytes * 8) - emptyCount, SlwLayout.maxInhabitants)
            return SlwLayout(.enumeration(self), size: extraTagBytes, align: extraTagBytes, spare: spare, xiCount: xi, .enumeration)
        case .single:
            spare.append(payloadSize * 8, set: false)
            for case let c? in payloads { xi = c.xiCount - inhabitantTags }
        case .multi:
            spare = commonSpare
            spare.subtract(tagBits)
            let bits = commonSpare.ones + extraTagBytes * 8
            if bits > 0 { xi = bits >= 32 ? SlwLayout.maxInhabitants : min(1 << bits - payloadCount - emptyTags, SlwLayout.maxInhabitants) }
        }
        if extraTagBits > 0 {
            spare.append(extraTagBits, set: false)
            spare.append(extraTagBytes * 8 - extraTagBits, set: true)
        }
        if size > SlwLayouts.maxSize { throw SlwError("a type is too large") }
        return SlwLayout(.enumeration(self), size: size, align: align, spare: spare, xiCount: xi, .enumeration)
    }

    private var payload: SlwLayout? { for case let c? in payloads { return c }; return nil }

    func inhabitant(_ index: Int) -> SlwBits {
        switch strategy {
        case .singleton: return payload?.inhabitant(index) ?? SlwBits()
        case .noPayload: return SlwBits(count: extraTagBytes * 8, UInt64(index + emptyCount))
        case .single:
            var r = payload!.inhabitant(index + inhabitantTags)
            r.pad(to: size * 8)
            return r
        case .multi:
            // Counted down from all ones, so that they are the tags last used.
            let spare = commonSpare.ones, tag = tagBits.ones
            var v = ~UInt32(truncatingIfNeeded: index)
            if spare != tag && spare - tag < 32 {
                if spare < 32 { v &= 1 << UInt32(spare) - 1 }
                let up = UInt32(spare - tag), down = UInt32(min(spare, 32)) - up
                v = (up >= 32 ? 0 : v << up) | (down >= 32 ? 0 : v >> down)
            }
            var r = commonSpare.scatter(UInt64(v))
            if extraTagBytes > 0 { r.append(SlwBits(count: extraTagBytes * 8, spare >= 32 ? 0 : UInt64(v) >> UInt64(spare))) }
            return r
        }
    }

    var inhabitantMask: SlwBits {
        switch strategy {
        case .singleton: return payload?.inhabitantMask ?? SlwBits()
        case .noPayload: return .ones(extraTagBytes * 8)
        case .single:
            var r = payload!.inhabitantMask
            r.pad(to: payloadSize * 8)
            r.append(extraTagBytes * 8, set: true)
            return r
        case .multi:
            var r = commonSpare
            r.append(extraTagBytes * 8, set: true)
            return r
        }
    }

    /// What storage holds for case `i`: all of it for a case without payload; for one with
    /// a payload the bits that go on top of the payload.
    func pattern(_ i: Int) -> SlwBits {
        let n = number[i]
        var value = SlwBits(count: payloadSize * 8), tag = 0
        switch strategy {
        case .singleton: return value
        case .noPayload: return SlwBits(count: extraTagBytes * 8, UInt64(n))
        case .single:
            if payloads[i] == nil {
                if n < inhabitantTags { value = payload!.inhabitant(n) } else {
                    let k = n - inhabitantTags
                    if payloadSize >= 4 { value = SlwBits(count: payloadSize * 8, UInt64(k)); tag = 1 } else {
                        value = SlwBits(count: payloadSize * 8, UInt64(k))
                        tag = k >> (payloadSize * 8) + 1
                    }
                }
            }
        case .multi:
            tag = n
            if payloads[i] == nil {
                let used = payloadSize * 8 - commonSpare.ones
                var k = n
                tag = payloadCount
                if used < 32 && 1 << used < emptyCount { tag += n >> used; k = n & (1 << used - 1) }
                value = commonSpare.scatter(UInt64(k), into: false)
            }
            let bits = tagBits.ones
            value.formUnion(tagBits.scatter(UInt64(tag)))
            tag = bits >= 63 ? 0 : tag >> bits
        }
        if extraTagBytes > 0 { value.append(SlwBits(count: extraTagBytes * 8, UInt64(tag))) }
        return value
    }

    // MARK: Scalars

    /// The scalars an enum's value falls into; nil: too many.
    lazy var leaves: [SlwLeaf]? = makeLeaves()

    private func makeLeaves() -> [SlwLeaf]? {
        let limit = SlwLayout.maxLeaves
        func int(_ n: Int) -> CgType { n == 1 ? .i8 : n == 2 ? .i16 : n == 4 ? .i32 : .i64 }
        var out: [SlwLeaf] = []
        switch strategy {
        case .singleton:
            return payload.map { $0.leaves } ?? []
        case .noPayload:
            return [SlwLeaf(offset: 0, type: int(extraTagBytes))]
        case .single:
            guard let p = payload!.leaves else { return nil }
            // Which empty case it is, is in the payload's low bits from the second one on.
            let last = emptyCount - inhabitantTags - 1
            let covered = p.first.map { $0.offset == 0 && ($0.type.size * 8 > 62 || last >> ($0.type.size * 8) <= 0) } ?? true
            out = covered ? p : ranges([p], all: true)
        case .multi:
            var all: [[SlwLeaf]] = []
            for case let c? in payloads {
                guard let l = c.leaves else { return nil }
                all.append(l)
            }
            out = ranges(all, all: false)
        }
        for i in out.indices {
            out[i].ref = .none
            // A Bool's other bits say which empty case it is.
            if out[i].type == .i1 { out[i].type = .i8 }
        }
        if extraTagBytes > 0 { out.append(SlwLeaf(offset: payloadSize, type: int(extraTagBytes))) }
        return out.count <= limit ? out : nil
    }

    /// Integers that cover what any of the payloads has, and whatever padding matters.
    private func ranges(_ all: [[SlwLeaf]], all whole: Bool) -> [SlwLeaf] {
        var out: [SlwLeaf] = [], at = 0
        // Bits outside every payload's scalars that hold something.
        var extra = tagBits
        if strategy == .multi {
            for i in payloads.indices where payloads[i] == nil { extra.formUnion(pattern(i)) }
            extra.formUnion(commonSpare)
        }
        // A vector doesn't mix with anything: words then.
        while at < payloadSize {
            let n = min(8, payloadSize - at)
            var odd = false
            // The word at `at`: unit sizes that cover it, by first byte.
            var unit = [Int](repeating: 0, count: 8), type = [CgType](repeating: .void, count: 8)
            for p in all {
                for l in p where l.offset < at + 8 && l.offset + l.type.size > at {
                    let o = max(l.offset, at) - at, s = min(l.type.size, 8)
                    // Packed C structs have scalars across word boundaries.
                    if o & (s - 1) != 0 || o + s > 8 { odd = true; continue }
                    let t: CgType = l.type == .v128 || l.type == .i1 ? (s == 8 ? .i64 : .i8) : l.type
                    if unit[o] < s { unit[o] = s; type[o] = t } else if unit[o] == s && type[o] != t || unit[o] > s { type[o] = SlwEnum.integer(unit[o]) }
                }
            }
            // Bigger ones swallow the smaller ones in them.
            var covered = 0, o = 0
            while o < 8 {
                if unit[o] == 0 { o += 1; continue }
                let s = unit[o]
                var k = o + 1
                while k < o + s && k < 8 { if unit[k] > 0 { unit[k] = 0; type[o] = SlwEnum.integer(s) }; k += 1 }
                covered |= ((1 << s) - 1) << o
                o += s
            }
            var missing = whole || odd
            if odd { covered = 0 }
            for b in 0 ..< n where covered >> b & 1 == 0 && extra.extract((at + b) * 8, 8) != 0 { missing = true }
            if missing && covered != 1 << n - 1 {
                if n == 8 { out.append(SlwLeaf(offset: at, type: .i64)) } else {
                    // A tail: the biggest pieces that fit, none splitting a scalar.
                    var b = 0
                    while b < n {
                        var s = 4
                        while b & (s - 1) != 0 || b + s > n { s /= 2 }
                        out.append(SlwLeaf(offset: at + b, type: SlwEnum.integer(s)))
                        b += s
                    }
                }
            } else {
                for b in 0 ..< 8 where unit[b] > 0 { out.append(SlwLeaf(offset: at + b, type: type[b])) }
            }
            at += 8
        }
        return out
    }

    static func integer(_ size: Int) -> CgType { size == 1 ? .i8 : size == 2 ? .i16 : size == 4 ? .i32 : .i64 }
}
